"""Port of calculateSINR.m (3GPP TR 38.901 UMa/UMi NLOS, distance-driven
AR(1) shadowing) plus the per-seed SINR-master loop of the StageA scripts.
"""
from __future__ import annotations

import numpy as np

from .config import SimParams


class SinrModel:
    """Pre-computes the per-BS constants once, then evaluates SINR per step."""

    def __init__(self, p: SimParams, bs_pos: np.ndarray, bs_type: np.ndarray):
        self.p = p
        self.bs_pos = bs_pos
        is_macro = bs_type == 1
        self.h_diff2 = (np.where(is_macro, p.macro_height, p.small_height) - p.ue_height) ** 2
        fc = np.log10(p.carrier_freq_ghz)
        self.a = np.where(is_macro, 13.54 + 20 * fc - 0.6 * (p.ue_height - 1.5),
                          22.4 + 21.3 * fc - 0.3 * (p.ue_height - 1.5))
        self.b = np.where(is_macro, 39.08, 35.3)
        self.tx = np.where(is_macro, p.macro_power_dbm, p.small_power_dbm)
        self.sh_std = np.where(is_macro, p.shadowing_std_macro, p.shadowing_std_small)
        self.decorr = np.where(is_macro, p.decorr_distance_macro, p.decorr_distance_small)
        self.noise_w = 10 ** ((p.noise_density_dbm_hz + 10 * np.log10(p.bandwidth_hz)
                               + p.noise_figure_db - 30) / 10)

    def step(self, ue_pos, shadow, step_dist, rng):
        """One call of calculateSINR. shadow=None on the first call."""
        d2 = np.maximum(np.hypot(ue_pos[:, None, 0] - self.bs_pos[None, :, 0],
                                 ue_pos[:, None, 1] - self.bs_pos[None, :, 1]), 10.0)
        d3 = np.sqrt(d2 ** 2 + self.h_diff2)
        pl = self.a + self.b * np.log10(d3)
        z = rng.standard_normal(pl.shape)
        if shadow is None:
            shadow = self.sh_std * z
        else:
            alpha = np.exp(-step_dist[:, None] / self.decorr)
            shadow = alpha * shadow + np.sqrt(1 - alpha ** 2) * self.sh_std * z
        rx_w = 10 ** ((self.tx - pl - shadow - 30) / 10)
        tot = rx_w.sum(axis=1, keepdims=True)
        eps = np.finfo(float).eps
        sinr = 10 * np.log10(rx_w / (tot - rx_w + self.noise_w + eps) + eps)
        return sinr, shadow


def compute_sinr_master(p: SimParams, bs_pos, bs_type, traj, rng) -> np.ndarray:
    """Returns sinr_master with shape (numUsers, numBS, numSteps), float32,
    the same layout as MATLAB's sinrMaster."""
    model = SinrModel(p, bs_pos, bs_type)
    n, T = traj.shape[0], traj.shape[1]
    out = np.empty((n, p.total_bs, T), dtype=np.float32)
    shadow, prev = None, None
    for t in range(T):
        pos = traj[:, t, :].astype(np.float64)
        step_dist = np.zeros(n) if prev is None else np.hypot(*(pos - prev).T)
        out[:, :, t], shadow = model.step(pos, shadow, step_dist, rng)
        prev = pos
    return out
