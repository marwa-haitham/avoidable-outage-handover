"""Phase 4: robustness of the trained PPO agents (no retraining) vs static A3
in scenarios never seen in training (training = pedestrian, 3 macro + 10 small).

For each scenario the static curve is re-measured on the SAME seeds, so every
comparison is paired. Validation seeds only.

    python scripts/phase4_robustness.py --seeds 10086-10093 --scenarios vehicular urbanMulti
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import torch

torch.set_num_threads(1)
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, run_pure_a3, HandoverEngine, compute_kpis  # noqa: E402
from ai.features import DH_GRID  # noqa: E402
from ai.ppo_shared import ActorCritic, RecordingPolicy  # noqa: E402
from scripts.phase3_eval import lower_envelope  # noqa: E402

SCENARIOS = {
    "baseline":    {},
    "cyclist":     {"speed_profile": "cyclist"},
    "vehicular":   {"speed_profile": "vehicular"},
    "urbanMulti":  {"speed_profile": "urbanMulti"},
    "mixed":       {"speed_profile": "mixed"},
    "small5":      {"num_small_cells": 5},
    "small20":     {"num_small_cells": 20},
    "small30":     {"num_small_cells": 30},
}
KPIS = ["HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", default="10086-10093")
    ap.add_argument("--scenarios", nargs="+", default=list(SCENARIOS))
    ap.add_argument("--models", nargs="+", default=["models/phase3/ppo_avoid_wout0.25.pt",
                                                    "models/phase3/ppo_avoid_wout0.6.pt"])
    ap.add_argument("--h-grid", default="3.0,3.5,4.0,4.5,5.0,5.5,6.0,6.5")
    ap.add_argument("--ttt-grid", default="0.64,1.024,1.28")
    ap.add_argument("--out", default="results/phase4/phase4_PerSeed.csv")
    a = ap.parse_args()
    lo, hi = map(int, a.seeds.split("-"))
    H = [float(x) for x in a.h_grid.split(",")]
    TT = [float(x) for x in a.ttt_grid.split(",")]
    nets = {}
    for m in a.models:
        ck = torch.load(m, weights_only=False)
        n = ActorCritic(); n.load_state_dict(ck["state_dict"]); n.eval()
        nets[Path(m).stem.replace("ppo_avoid_", "PPO_")] = n

    rows = []
    for name in a.scenarios:
        p = SimParams().with_(**SCENARIOS[name])
        eng = HandoverEngine(p, mode="armed", h_open=p.hysteresis + DH_GRID.min(), log_episodes=False)
        for s in range(lo, hi + 1):
            sc = make_scenario(s, p)
            for h in H:
                for tt in TT:
                    q = p.with_(hysteresis=h, ttt_duration=tt)
                    rows.append({"Scenario": name, "Arm": f"Static_H{h}_TTT{tt}", "Family": "static",
                                 "Seed": s, **compute_kpis(run_pure_a3(sc.sinr, sc.fail_rand, q), q)})
            for arm, net in nets.items():
                res = eng.run(sc.sinr, sc.fail_rand, RecordingPolicy(net, p.hysteresis, True), sc.step_speed)
                rows.append({"Scenario": name, "Arm": arm, "Family": "PPO", "Seed": s,
                             **compute_kpis(res, p)})
            print(f"{name} seed {s} done", flush=True)
            Path(a.out).parent.mkdir(parents=True, exist_ok=True)
            pd.DataFrame(rows).to_csv(a.out, index=False)


def analyse(csvs, out_dir):
    df = pd.concat([pd.read_csv(c) for c in csvs], ignore_index=True)
    out = Path(out_dir); out.mkdir(parents=True, exist_ok=True)
    df.to_csv(out / "phase4_PerSeed.csv", index=False)
    res = []
    for scn, g in df.groupby("Scenario", sort=False):
        summ = g.groupby(["Arm", "Family"])[KPIS].mean().reset_index()
        st = summ[summ.Family == "static"]
        hull = lower_envelope(st[["Outage_pct", "PPcount"]].to_numpy())
        hullF = lower_envelope(st[["Outage_pct", "FailCount"]].to_numpy())
        ref = summ[summ.Arm == "Static_H3.0_TTT1.024"].iloc[0]
        for _, r in summ[summ.Family == "PPO"].iterrows():
            in_rng = st.Outage_pct.min() <= r.Outage_pct <= st.Outage_pct.max()
            env = np.interp(r.Outage_pct, hull[:, 0], hull[:, 1])
            envF = np.interp(r.Outage_pct, hullF[:, 0], hullF[:, 1])
            # paired vs the static setting closest in outage
            near = st.iloc[(st.Outage_pct - r.Outage_pct).abs().argsort().iloc[0]]
            d = g[g.Arm == r.Arm].set_index("Seed")
            sn = g[g.Arm == near.Arm].set_index("Seed").loc[d.index]
            dpp, dout, dfail = (d.PPcount - sn.PPcount), (d.Outage_pct - sn.Outage_pct), (d.FailCount - sn.FailCount)
            res.append({
                "Scenario": scn, "Agent": r.Arm, "n_seeds": len(d),
                "Ref_PP": ref.PPcount, "Ref_Outage": ref.Outage_pct,
                "PPO_PP": r.PPcount, "PPO_Fail": r.FailCount, "PPO_Outage": r.Outage_pct,
                "EnvPP_sameOutage": env, "PP_gap_vs_envelope_pct": 100 * (r.PPcount - env) / env,
                "Fail_gap_vs_envelope_pct": 100 * (r.FailCount - envF) / envF,
                "outage_within_static_range": in_rng,
                "Nearest_static": near.Arm, "dPP_vs_nearest": dpp.mean(),
                "dPP_wins": int((dpp < 0).sum()), "dOutage_vs_nearest": dout.mean(),
                "dFail_vs_nearest": dfail.mean()})
    R = pd.DataFrame(res)
    R.to_csv(out / "phase4_summary.csv", index=False)
    return R


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "analyse":
        R = analyse(sys.argv[3:], sys.argv[2])
        print(R[["Scenario", "Agent", "PPO_PP", "PPO_Outage", "EnvPP_sameOutage", "PP_gap_vs_envelope_pct",
                 "Fail_gap_vs_envelope_pct", "outage_within_static_range", "Nearest_static",
                 "dPP_vs_nearest", "dPP_wins", "dOutage_vs_nearest", "dFail_vs_nearest"]].round(2).to_string(index=False))
    else:
        main()
