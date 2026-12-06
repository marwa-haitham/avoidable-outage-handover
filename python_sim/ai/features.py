"""Shared observation / action / reward definitions for the DRL layer.

Decision point = the moment a (user, candidate) episode opens (same event as
Design A). The agent picks the episode's hysteresis AND TTT:

    hysteresis = H_base + DH,   DH  in DH_GRID  (negative allowed -> faster HO)
    TTT                          in TTT_GRID  (3GPP TS 38.331 values)

so the action space is the Cartesian grid DH_GRID x TTT_GRID (Discrete).
The engine must run in mode='armed' with h_open = H_base + min(DH_GRID).
"""
from __future__ import annotations

from dataclasses import dataclass

import numpy as np

from hosim.engine import DecisionBatch, Decision

DH_GRID = np.array([-1.0, -0.5, 0.0, 0.5, 1.0, 1.5, 2.0, 3.0])
TTT_GRID = np.array([0.160, 0.320, 0.640, 1.024, 1.280])   # s (3GPP TTT values)
N_ACTIONS = DH_GRID.size * TTT_GRID.size


def decode_actions(a, h_base: float = 3.0):
    a = np.asarray(a)
    return h_base + DH_GRID[a // TTT_GRID.size], TTT_GRID[a % TTT_GRID.size]


def static_action(dh: float = 0.0, ttt: float = 1.024) -> int:
    """Action index that reproduces a static setting (default: Optimized Static A3)."""
    return int(np.argmin(abs(DH_GRID - dh)) * TTT_GRID.size + np.argmin(abs(TTT_GRID - ttt)))


def observe(b: DecisionBatch, use_speed: bool = False) -> np.ndarray:
    """(n, N_OBS) float32 observation, roughly unit-scaled.

    Only UE-measurable quantities by default (SINR history, HO history);
    true speed is optional (use_speed=True) for an oracle/upper-bound study.
    """
    w = b.windows(94)                      # last ~3 s
    diff = w[:, 1] - w[:, 0]               # candidate - serving [dB]
    tsh = np.minimum(np.nan_to_num(b.time_since_ho, posinf=30.0), 30.0)
    feats = [
        b.serving_sinr / 10, b.cand_sinr / 10, (b.cand_sinr - b.serving_sinr) / 10,
        b.cand_is_prev.astype(float), tsh / 30, b.ho_rate / 10,
        (diff[:, -1] - diff[:, -32]) / 5,  # 1 s trend of the A3 margin
        (diff[:, -1] - diff[:, 0]) / 15,   # 3 s trend
        diff.std(axis=1) / 5,              # fluctuation (ping-pong signature)
        w[:, 0].min(axis=1) / 10,          # worst serving SINR in last 3 s
        b.hist_avail.astype(float),
        (b.speed / 20) if (use_speed and b.speed is not None) else np.zeros(b.users.size),
    ]
    return np.stack(feats, axis=1).astype(np.float32)


N_OBS = 12


@dataclass
class RewardWeights:
    """r = -(w_ho*HO + w_pp*PP + w_hof*HOF + w_out*outage_seconds).

    avoidable_only=True (default) counts only AVOIDABLE outage time: serving
    SINR < entry while the best available cell is > entry. Unavoidable
    outage (every cell below threshold) does not depend on the policy and is
    ~60 % of SINR<0 time in this scenario; leaving it in the reward only adds
    variance (verified: identical across static settings on the same seed).
    Evaluation still uses the exact protocol Outage% metric."""
    w_ho: float = 0.1
    w_pp: float = 1.0
    w_hof: float = 2.0
    w_out: float = 0.25
    entry_thresh: float = 0.0
    avoidable_only: bool = True


def interval_rewards(dec_t, user_events, out_cum, T, rw: RewardWeights):
    """Rewards for one user's decision sequence.

    dec_t      : (K,) sorted 1-based decision steps
    user_events: (E, 5) event rows of that user [u, t, serv, cand, outcome]
    out_cum    : (T+1,) cumulative outage-step count, out_cum[0] = 0
    Interval k = steps [dec_t[k], dec_t[k+1]), last interval runs to T.
    """
    edges = np.append(dec_t, T + 1)
    r = np.zeros(len(dec_t))
    if len(user_events):
        k = np.searchsorted(edges, user_events[:, 1], side="right") - 1
        valid = (k >= 0) & (k < len(dec_t))
        o = user_events[valid, 4]
        k = k[valid]
        np.add.at(r, k, -rw.w_ho * ((o == 0) | (o == 1)))
        np.add.at(r, k, -rw.w_pp * (o == 1))
        np.add.at(r, k, -rw.w_hof * ((o == 2) | (o == 3)))
    outage_steps = out_cum[edges[1:] - 1] - out_cum[edges[:-1] - 1]
    return r, outage_steps


class ActionPolicy:
    """Wrap any obs -> action-index function as an engine policy."""

    def __init__(self, act_fn, h_base: float = 3.0, use_speed: bool = False):
        self.act_fn, self.hb, self.use_speed = act_fn, h_base, use_speed

    def __call__(self, b: DecisionBatch) -> Decision:
        a = self.act_fn(observe(b, self.use_speed))
        h, t = decode_actions(a, self.hb)
        return Decision(h, t, np.asarray(a, float))
