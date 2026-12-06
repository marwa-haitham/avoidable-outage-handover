"""Port of generateUserPaths.m -- reflecting-boundary Random Direction model.

Vectorised over users (the MATLAB loop is per user); the per-step update,
the sqrt(dt)-scaled jitter and the mirror reflection are identical.
"""
from __future__ import annotations

import numpy as np

from .config import SimParams


def _draw_speeds(p: SimParams, rng: np.random.Generator) -> np.ndarray:
    n = p.num_users
    ped = lambda k: 1.0 + rng.random(k) * 3.0          # 1-4 m/s
    cyc = lambda k: 4.2 + rng.random(k) * 1.8          # 4.2-6.0 m/s
    veh = lambda k: 10.0 + rng.random(k) * 10.0        # 10-20 m/s
    prof = p.speed_profile
    if prof == "pedestrian":
        return ped(n)
    if prof == "vehicular":
        return veh(n)
    if prof == "cyclist":
        return cyc(n)
    if prof == "mixed":
        is_veh = rng.random(n) < p.mixed_vehicular_fraction
        return np.where(is_veh, veh(n), ped(n))
    if prof == "urbanMulti":
        r = rng.random(n)
        s = veh(n)
        s = np.where(r < p.urban_multi_ped_fraction + p.urban_multi_cyclist_fraction, cyc(n), s)
        s = np.where(r < p.urban_multi_ped_fraction, ped(n), s)
        return s
    raise ValueError(f"bad speed_profile '{prof}'")


def generate_user_paths(p: SimParams, rng: np.random.Generator):
    """Returns:
        traj: (numUsers, numSteps, 2) float32 positions [m].
        speeds: (numUsers,) nominal speed [m/s] (ground truth, for analysis).
    """
    lo, hi = 10.0, p.grid_size - 10.0
    n, T, dt = p.num_users, p.num_steps, p.time_step

    pos = lo + rng.random((n, 2)) * (hi - lo)
    speeds = _draw_speeds(p, rng)
    direction = rng.random(n) * 2 * np.pi
    vel = speeds[:, None] * np.stack([np.cos(direction), np.sin(direction)], axis=1)

    traj = np.empty((n, T, 2), dtype=np.float32)
    jit = 0.5 * np.sqrt(dt)
    for t in range(T):
        traj[:, t, :] = pos
        nxt = pos + vel * dt + jit * rng.standard_normal((n, 2))
        for _ in range(10):  # guarded reflection, as in MATLAB
            below, above = nxt < lo, nxt > hi
            if not (below.any() or above.any()):
                break
            nxt = np.where(below, 2 * lo - nxt, nxt)
            nxt = np.where(above, 2 * hi - nxt, nxt)
            vel = np.where(below | above, -vel, vel)
        pos = nxt
    return traj, speeds
