"""Validate the Python port against the MATLAB Stage A CSVs.

Runs Optimized Static A3 (H=3 dB, TTT=1.024 s) on seeds 601-630 and compares
the seed-mean KPIs with the MATLAB comparator arm in
  StageA3_FinalConfirmatoryTest_PerSeed_Results.csv  (seeds 601-630)
  StageA1_ModelValidation_PerSeed_Results.csv        (seeds 500001-500030)

The two RNGs differ, so this is a STATISTICAL equivalence check: a Welch
t-test on the per-seed values plus the relative difference of the means.

Usage:  python scripts/validate_baseline.py --csv-dir "../نتائج_CSV"
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
from scipy import stats

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, run_pure_a3, compute_kpis  # noqa: E402

KPIS = ["HOperUser", "PPcount", "FailCount", "RLFrate_per1000UEh", "Outage_pct", "P05_dB"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--csv-dir", default=str(Path(__file__).resolve().parents[2] / "نتائج_CSV"))
    ap.add_argument("--seeds", default="601-630")
    ap.add_argument("--out", default="results/Python_Baseline_StaticA3_PerSeed.csv")
    a = ap.parse_args()
    lo, hi = map(int, a.seeds.split("-"))
    p = SimParams()

    rows = []
    for s in range(lo, hi + 1):
        sc = make_scenario(s, p)
        k = compute_kpis(run_pure_a3(sc.sinr, sc.fail_rand, p), p)
        rows.append({"Arm": "Python_OptimizedStaticA3", "Seed": s, **k})
        print(f"seed {s}: HO/user={k['HOperUser']:.2f} PP={k['PPcount']} "
              f"Fail={k['FailCount']} Outage={k['Outage_pct']:.2f}% P05={k['P05_dB']:.2f} dB",
              flush=True)
    py = pd.DataFrame(rows)
    Path(a.out).parent.mkdir(parents=True, exist_ok=True)
    py.to_csv(a.out, index=False)

    for fname in ["StageA3_FinalConfirmatoryTest_PerSeed_Results.csv",
                  "StageA1_ModelValidation_PerSeed_Results.csv"]:
        f = Path(a.csv_dir) / fname
        if not f.exists():
            print(f"(skip: {f} not found)")
            continue
        m = pd.read_csv(f)
        m = m[m.Arm == "OptimizedStaticA3_Comparator"]
        print(f"\n=== Python (seeds {lo}-{hi}) vs MATLAB comparator in {fname} ===")
        print(f"{'KPI':<20}{'MATLAB mean':>13}{'Python mean':>13}{'rel.diff':>10}{'Welch p':>10}")
        for c in KPIS:
            mv, pv = m[c].to_numpy(float), py[c].to_numpy(float)
            pval = stats.ttest_ind(mv, pv, equal_var=False).pvalue
            print(f"{c:<20}{mv.mean():>13.3f}{pv.mean():>13.3f}"
                  f"{100 * (pv.mean() - mv.mean()) / abs(mv.mean()):>9.1f}%{pval:>10.3f}")
    print(f"\nSaved per-seed Python results -> {a.out}")


if __name__ == "__main__":
    main()
