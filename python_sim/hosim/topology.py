"""Port of deployBaseStations.m."""
from __future__ import annotations

import warnings

import numpy as np

from .config import SimParams


def deploy_base_stations(p: SimParams, rng: np.random.Generator):
    """Macro cells on one ring (radius grid/3), small cells uniform at random.

    Returns:
        bs_pos: (totalBS, 2) positions [m].
        bs_type: (totalBS,) int, 1 = macro, 2 = small (same coding as MATLAB).
    """
    n_m, n_s = p.num_macro_cells, p.num_small_cells
    bs_pos = np.zeros((p.total_bs, 2))
    bs_type = np.zeros(p.total_bs, dtype=int)

    center = p.grid_size / 2.0
    radius = p.grid_size / 3.0
    ang = 2 * np.pi * np.arange(n_m) / n_m
    bs_pos[:n_m, 0] = center + radius * np.cos(ang)
    bs_pos[:n_m, 1] = center + radius * np.sin(ang)
    bs_type[:n_m] = 1

    d_ss, d_ms = p.min_small_to_small_distance, p.min_macro_to_small_distance
    enforce = d_ss > 0 or d_ms > 0
    for i in range(n_s):
        idx = n_m + i
        if not enforce:
            bs_pos[idx] = rng.random(2) * p.grid_size
        else:
            placed = False
            cand = np.zeros(2)
            for _ in range(200):
                cand = rng.random(2) * p.grid_size
                ok_m = d_ms <= 0 or np.all(np.linalg.norm(bs_pos[:n_m] - cand, axis=1) >= d_ms)
                ok_s = d_ss <= 0 or i == 0 or np.all(
                    np.linalg.norm(bs_pos[n_m:idx] - cand, axis=1) >= d_ss)
                if ok_m and ok_s:
                    placed = True
                    break
            bs_pos[idx] = cand
            if not placed:
                warnings.warn(f"ISD constraint not satisfied for small cell {i + 1}/{n_s}")
        bs_type[idx] = 2
    return bs_pos, bs_type
