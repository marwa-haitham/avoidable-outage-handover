"""One seed = one scenario: topology + mobility + SINR master + HOF randoms.

Mirrors the per-seed block of the StageA scripts:
    rng(seed); deployBaseStations; generateUserPaths; sinrMaster loop;
    failureRandomMaster = rand(numUsers, numSteps)

Note: numpy's PCG64 stream != MATLAB's Mersenne Twister + ziggurat randn, so
seed 601 in Python is a *different realisation* of the same random model.
Compare Python and MATLAB statistically (means over seeds), not seed-by-seed.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np

from .channel import compute_sinr_master
from .config import SimParams
from .mobility import generate_user_paths
from .topology import deploy_base_stations


@dataclass
class Scenario:
    seed: int
    params: SimParams
    bs_pos: np.ndarray
    bs_type: np.ndarray
    traj: np.ndarray          # (U, T, 2) float32
    speeds: np.ndarray        # (U,)
    sinr: np.ndarray          # (U, BS, T) float32
    fail_rand: np.ndarray     # (U, T) float32

    @property
    def step_speed(self) -> np.ndarray:
        """Instantaneous speed estimate per user/step [m/s], shape (U, T)."""
        d = np.hypot(*np.diff(self.traj, axis=1).transpose(2, 0, 1))
        d = np.concatenate([d[:, :1], d], axis=1)
        return (d / self.params.time_step).astype(np.float32)


def make_scenario(seed: int, p: SimParams, cache_dir: str | None = None) -> Scenario:
    """Build (or load from an .npz cache) the scenario for one seed."""
    if cache_dir is not None:
        f = Path(cache_dir) / f"scen_{p.speed_profile}_{p.num_users}u_{p.num_macro_cells}m{p.num_small_cells}s_{seed}.npz"
        if f.exists():
            z = np.load(f)
            return Scenario(seed, p, z["bs_pos"], z["bs_type"], z["traj"], z["speeds"],
                            z["sinr"], z["fail_rand"])
    rng = np.random.default_rng(seed)
    bs_pos, bs_type = deploy_base_stations(p, rng)
    traj, speeds = generate_user_paths(p, rng)
    sinr = compute_sinr_master(p, bs_pos, bs_type, traj, rng)
    fail_rand = rng.random((p.num_users, p.num_steps)).astype(np.float32)
    sc = Scenario(seed, p, bs_pos, bs_type, traj, speeds, sinr, fail_rand)
    if cache_dir is not None:
        Path(cache_dir).mkdir(parents=True, exist_ok=True)
        np.savez(f, bs_pos=bs_pos, bs_type=bs_type, traj=traj, speeds=speeds,
                 sinr=sinr, fail_rand=fail_rand)
    return sc
