"""Simulation parameters -- Python port of `basePhysParams` (StageA1_*.m).

Every default below is copied from StageA1_ModelValidation_FrozenAI.m /
StageA1_Generate_PPRisk_Dataset.m (Stage A0 locked baseline).
"""
from __future__ import annotations

from dataclasses import dataclass, field, replace


@dataclass
class SimParams:
    # ---- topology ----
    grid_size: float = 500.0
    num_macro_cells: int = 3
    num_small_cells: int = 10
    num_users: int = 100
    min_small_to_small_distance: float = 0.0   # 0 = off (MATLAB default)
    min_macro_to_small_distance: float = 0.0   # 0 = off (MATLAB default)

    # ---- radio (3GPP TR 38.901, UMa/UMi NLOS @ 3.5 GHz) ----
    macro_power_dbm: float = 46.0
    small_power_dbm: float = 30.0
    carrier_freq_ghz: float = 3.5
    bandwidth_hz: float = 10e6
    noise_figure_db: float = 9.0
    noise_density_dbm_hz: float = -174.0
    ue_height: float = 1.5
    macro_height: float = 25.0
    small_height: float = 10.0
    shadowing_std_macro: float = 6.0
    shadowing_std_small: float = 7.82
    decorr_distance_macro: float = 50.0
    decorr_distance_small: float = 13.0

    # ---- time ----
    simulation_time: float = 1000.0
    time_step: float = 0.032

    # ---- mobility ----
    speed_profile: str = "pedestrian"   # pedestrian|vehicular|mixed|cyclist|urbanMulti
    mixed_vehicular_fraction: float = 0.4
    urban_multi_ped_fraction: float = 0.50
    urban_multi_cyclist_fraction: float = 0.20

    # ---- handover (Optimized Static A3, Stage A0) ----
    hysteresis: float = 3.0          # H_base [dB]
    ttt_duration: float = 1.024      # [s]
    a3_offset: float = 3.0           # [dB]
    min_time_between_ho: float = 2.0  # [s]
    sinr_threshold: float = -4.0     # HOF proxy threshold [dB]
    random_failure_rate: float = 0.01
    failure_penalty: float = 3.0     # [s]
    ping_pong_penalty: float = 3.0   # [s] (rule-based path only)
    ping_pong_time_window: float = 5.0  # [s]
    enable_ho_failure_proxy: bool = True

    # ---- outage proxy (Experiment_Protocol Section 5) ----
    outage_entry_thresh: float = 0.0
    outage_exit_thresh: float = 1.0
    outage_min_duration: float = 1.0

    @property
    def total_bs(self) -> int:
        return self.num_macro_cells + self.num_small_cells

    @property
    def num_steps(self) -> int:
        return int(round(self.simulation_time / self.time_step))

    @property
    def active_ue_hours(self) -> float:
        return self.num_users * self.simulation_time / 3600.0

    def with_(self, **kw) -> "SimParams":
        """Return a modified copy (like `paramsComp = basePhysParams; ...`)."""
        return replace(self, **kw)
