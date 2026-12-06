"""Regression tests. Run:  python -m pytest -q tests   (or python tests/test_core.py)"""
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import (SimParams, make_scenario, run_pure_a3, HandoverEngine, StaticPolicy,
                   compute_outage_percent, exact_percentile)


def test_outage_worked_examples():
    # computeOutagePercent.m worked examples #1-#3 (timeStep = 1 s)
    assert abs(compute_outage_percent([[2, -1, -2, 0.5, 2, 3]], 1)[0] - 50.0) < 1e-12
    assert abs(compute_outage_percent([[2, -1, -2]], 1)[0] - 200 / 3) < 1e-9
    single = compute_outage_percent([[2, -1, 0.5, -2, 2]], 1, 0, 1, 3, "singleband")[1]
    entry = compute_outage_percent([[2, -1, 0.5, -2, 2]], 1, 0, 1, 3, "entryband")[1]
    assert single == 3 and entry == 0


def test_outage_fast_equals_loop():
    from hosim.metrics import _outage_singleband_fast
    import math
    rng = np.random.default_rng(0)
    for trial in range(30):
        x = np.cumsum(rng.normal(0, 0.8, (5, 400)), axis=1) * 0.3 + rng.normal(0, 2, (5, 1))
        md = [0.032, 1.0, 0.3][trial % 3]
        slow = compute_outage_percent(x, 0.032, 0, 1, md, "slow")[1] if False else None
        # reference: original per-sample loop (prequal 'singleband' semantics)
        T = x.shape[1]; ms = math.ceil(md / 0.032); ref = 0
        for row in x:
            inc, st = False, 0
            for k in range(T):
                if not inc:
                    if row[k] < 0: inc, st = True, k
                elif row[k] > 1:
                    if k - st >= ms: ref += k - st
                    inc = False
            if inc and T - st >= ms: ref += T - st
        fast = _outage_singleband_fast(x, 0.032, 0, 1, ms)[1]
        assert abs(fast - ref * 0.032) < 1e-9, (trial, fast, ref * 0.032)


def test_exact_percentile():
    x = [1, 2, 3, 4]               # p = 12.5, 37.5, 62.5, 87.5
    assert exact_percentile(x, 5) == 1
    assert exact_percentile(x, 50) == 2.5
    assert exact_percentile(x, 95) == 4


def _small_scenario(profile="pedestrian"):
    p = SimParams(num_users=30, simulation_time=200.0, speed_profile=profile)
    return p, make_scenario(123, p)


def test_engine_static_equals_pure_a3():
    """Generic engine + StaticPolicy must reproduce pure A3 exactly (both modes)."""
    for profile in ("pedestrian", "vehicular"):
        p, sc = _small_scenario(profile)
        ref = run_pure_a3(sc.sinr, sc.fail_rand, p)
        for mode in ("latch", "armed"):
            out = HandoverEngine(p, mode=mode).run(sc.sinr, sc.fail_rand, StaticPolicy(3.0, 1.024))
            for k in ("handover_count", "ping_pong_count", "failure_count",
                      "ho_attempt_count", "post_ttt_revalidation_cancel"):
                assert ref[k] == out[k], (profile, mode, k, ref[k], out[k])
            assert np.array_equal(ref["serving_sinr_log"], out["serving_sinr_log"])
            assert np.array_equal(ref["event_log"], out["event_log"])


def test_engine_static_other_settings():
    p, sc = _small_scenario("mixed")
    for H, TTT in [(1.0, 0.16), (4.5, 0.48), (6.0, 2.56)]:
        q = p.with_(hysteresis=H, ttt_duration=TTT)
        ref = run_pure_a3(sc.sinr, sc.fail_rand, q)
        out = HandoverEngine(q).run(sc.sinr, sc.fail_rand, StaticPolicy(H, TTT))
        assert np.array_equal(ref["event_log"], out["event_log"]), (H, TTT)


def test_bidirectional_armed_reduces_to_static():
    """armed mode with h_open < H and a policy always returning H must equal
    pure A3 at H for HO events -- the wait state replaces the latch."""
    p, sc = _small_scenario()
    ref = run_pure_a3(sc.sinr, sc.fail_rand, p)
    out = HandoverEngine(p, mode="armed", h_open=2.0).run(sc.sinr, sc.fail_rand, StaticPolicy(3.0, 1.024))
    assert np.array_equal(ref["event_log"], out["event_log"])


if __name__ == "__main__":
    for name, fn in list(globals().items()):
        if name.startswith("test_"):
            fn()
            print("PASS", name)
