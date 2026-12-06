"""Ports of computeOutagePercent.m, computeP05SINR.m, exactPercentile.m and
localComputeKPIs (StageA1_ModelValidation_FrozenAI.m)."""
from __future__ import annotations

import math

import numpy as np


def exact_percentile(x, pct: float) -> float:
    """MATLAB 'exact'/midpoint percentile: p(k)=100(k-0.5)/n, linear interp."""
    x = np.sort(np.asarray(x, dtype=float).ravel())
    x = x[~np.isnan(x)]
    n = x.size
    if n == 0:
        return float("nan")
    if n == 1:
        return float(x[0])
    p = 100 * (np.arange(1, n + 1) - 0.5) / n
    if pct <= p[0]:
        return float(x[0])
    if pct >= p[-1]:
        return float(x[-1])
    hi = int(np.argmax(p >= pct))
    lo = hi - 1
    frac = (pct - p[lo]) / (p[hi] - p[lo])
    return float(x[lo] + frac * (x[hi] - x[lo]))


def compute_outage_percent(serv_log, dt, entry=0.0, exit_=1.0, min_dur=1.0,
                           prequal_rule="singleband"):
    """Episode-based outage proxy (singleband default, right-censored fix).

    Returns (outage_pct, outage_seconds, active_seconds).
    """
    serv_log = np.atleast_2d(np.asarray(serv_log, dtype=float))
    if exit_ <= entry:
        raise ValueError("exit threshold must be > entry threshold")
    n_users, T = serv_log.shape
    min_samples = math.ceil(min_dur / dt)  # MATLAB: ceil(minDuration/timeStep)
    if prequal_rule == "singleband":
        return _outage_singleband_fast(serv_log, dt, entry, exit_, min_samples)
    out_sec = 0.0
    for u in range(n_users):
        row = serv_log[u]
        in_c, qual, start = False, False, 0
        # Only rows that ever drop below entry need the loop.
        if not (row < entry).any():
            continue
        for t in range(T):
            s = row[t]
            if not in_c:
                if s < entry:
                    in_c, qual, start = True, False, t
            else:
                if not qual and (t - start + 1) >= min_samples:
                    qual = True
                rec = (s > entry) if (not qual and prequal_rule == "entryband") else (s > exit_)
                if rec:
                    L = t - start
                    if L >= min_samples:
                        out_sec += L * dt
                    in_c, qual = False, False
        if in_c:
            L = T - start
            if L >= min_samples:
                out_sec += L * dt
    active = n_users * T * dt
    return 100 * out_sec / active, out_sec, active


def _outage_singleband_fast(serv_log, dt, entry, exit_, min_samples):
    """Exact equivalent of the singleband loop, jumping between threshold
    crossings instead of visiting every sample (tested in tests/test_core.py)."""
    n_users, T = serv_log.shape
    out_steps = 0
    for row in serv_log:
        below = np.flatnonzero(row < entry)
        if below.size == 0:
            continue
        above = np.flatnonzero(row > exit_)
        i = 0
        while i < below.size:
            start = below[i]
            j = np.searchsorted(above, start + 1)      # recovery checked from start+1 on
            if j >= above.size:                        # right-censored episode
                if T - start >= min_samples:
                    out_steps += T - start
                break
            end = above[j]
            if end - start >= min_samples:
                out_steps += end - start
            i = np.searchsorted(below, end + 1)
    out_sec = out_steps * dt
    active = n_users * T * dt
    return 100 * out_sec / active, out_sec, active


def compute_p05_sinr(serv_log) -> float:
    """Per-UE linear-mean SINR -> dB, then 5th percentile across UEs."""
    serv_log = np.atleast_2d(np.asarray(serv_log, dtype=float))
    per_ue = np.full(serv_log.shape[0], np.nan)
    for u, row in enumerate(serv_log):
        row = row[np.isfinite(row)]
        if row.size:
            per_ue[u] = 10 * np.log10(np.mean(10 ** (row / 10)))
    return exact_percentile(per_ue, 5)


def compute_kpis(res, p) -> dict:
    """Same KPI set and column names as the StageA per-seed CSV files."""
    ho, pp, fail = res["handover_count"], res["ping_pong_count"], res["failure_count"]
    outage, _, _ = compute_outage_percent(res["serving_sinr_log"], p.time_step,
                                          p.outage_entry_thresh, p.outage_exit_thresh,
                                          p.outage_min_duration)
    att = ho + fail
    return {
        "HOperUser": ho / p.num_users,
        "PPcount": pp,
        "HOcount": ho,
        "FailCount": fail,
        "PPrate_pct": 100 * pp / ho if ho else float("nan"),
        "FailRate_pct": 100 * fail / att if att else float("nan"),
        "RLFrate_per1000UEh": 1000 * fail / p.active_ue_hours,
        "Outage_pct": outage,
        "P05_dB": compute_p05_sinr(res["serving_sinr_log"]),
        "Exposure_UEhours": p.active_ue_hours,
    }
