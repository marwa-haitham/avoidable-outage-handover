"""Paired comparison of every arm on the SAME seeds + Pareto plot.

Arms:
  * static grid  H x TTT                     (the curve the AI must beat)
  * Design A (AI-A LSTM), if --lstm is given  (your MATLAB AI, ported)
  * PPO agent,          if --ppo is given    (new DRL work)

    python scripts/compare_arms.py --seeds 601-630 --lstm models/ai_a.pt --ppo models/ppo.pt

Outputs: results/compare_PerSeed.csv, results/compare_summary.csv,
         results/pareto_pp_vs_outage.png
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import (SimParams, make_scenario, run_pure_a3, HandoverEngine, DesignAPolicy,  # noqa: E402
                   compute_kpis)

KPIS = ["HOperUser", "PPcount", "FailCount", "RLFrate_per1000UEh", "Outage_pct", "P05_dB"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", default="601-630")
    ap.add_argument("--h-grid", default="2.5,3.0,3.25,3.5,3.75,4.0,4.5")
    ap.add_argument("--ttt-grid", default="0.64,1.024,1.28")
    ap.add_argument("--lstm", default=None)
    ap.add_argument("--delta-hmax", type=float, default=0.75)
    ap.add_argument("--ppo", default=None)
    ap.add_argument("--outdir", default="results")
    a = ap.parse_args()
    lo, hi = map(int, a.seeds.split("-"))
    p = SimParams()
    H = [float(x) for x in a.h_grid.split(",")]
    TT = [float(x) for x in a.ttt_grid.split(",")]

    lstm_pol = ppo_net = None
    if a.lstm:
        from ai.lstm_pprisk import load_model, make_predict_fn
        net, w = load_model(a.lstm)
        lstm_pol = DesignAPolicy(make_predict_fn(net, w), 3.0, a.delta_hmax, 6.0, 1.024)
    if a.ppo:
        import torch
        from ai.ppo_shared import ActorCritic, RecordingPolicy
        from ai.features import DH_GRID
        ck = torch.load(a.ppo, weights_only=False)
        ppo_net = ActorCritic(); ppo_net.load_state_dict(ck["state_dict"])

    rows = []
    for s in range(lo, hi + 1):
        sc = make_scenario(s, p)
        for h in H:
            for tt in TT:
                q = p.with_(hysteresis=h, ttt_duration=tt)
                rows.append({"Arm": f"Static_H{h}_TTT{tt}", "Family": "static", "H": h, "TTT": tt,
                             "Seed": s, **compute_kpis(run_pure_a3(sc.sinr, sc.fail_rand, q), q)})
        if lstm_pol:
            res = HandoverEngine(p, mode="latch").run(sc.sinr, sc.fail_rand, lstm_pol)
            rows.append({"Arm": f"DesignA_LSTM_dH{a.delta_hmax}", "Family": "AI", "Seed": s,
                         **compute_kpis(res, p)})
        if ppo_net is not None:
            eng = HandoverEngine(p, mode="armed", h_open=p.hysteresis + DH_GRID.min())
            pol = RecordingPolicy(ppo_net, p.hysteresis, True, ck.get("use_speed", False))
            res = eng.run(sc.sinr, sc.fail_rand, pol, sc.step_speed)
            rows.append({"Arm": "PPO", "Family": "AI", "Seed": s, **compute_kpis(res, p)})
        print(f"seed {s} done", flush=True)

    df = pd.DataFrame(rows)
    out = Path(a.outdir); out.mkdir(parents=True, exist_ok=True)
    df.to_csv(out / "compare_PerSeed.csv", index=False)
    summ = df.groupby(["Arm", "Family"], sort=False)[KPIS].mean()
    summ.to_csv(out / "compare_summary.csv")
    print(summ.round(3).to_string())

    # paired differences of every AI arm vs the Optimized Static A3 (H3, TTT1.024)
    ref = df[df.Arm == "Static_H3.0_TTT1.024"].set_index("Seed")
    for arm in df[df.Family == "AI"].Arm.unique():
        d = df[df.Arm == arm].set_index("Seed")
        print(f"\n{arm} - Static(H3,TTT1.024), paired over {len(d)} seeds:")
        for c in KPIS:
            diff = (d[c] - ref[c]).to_numpy()
            ci = np.percentile([np.mean(np.random.default_rng(i).choice(diff, diff.size))
                                for i in range(5000)], [2.5, 97.5])
            print(f"  {c:<20} mean {diff.mean():+9.3f}  95% boot CI [{ci[0]:+.3f}, {ci[1]:+.3f}]")

    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(6, 4.5))
        st = summ.reset_index()
        for tt in TT:
            sub = st[st.Arm.str.endswith(f"_TTT{tt}") & (st.Family == "static")]
            ax.plot(sub.Outage_pct, sub.PPcount, "o-", label=f"Static A3, TTT={tt}s")
        for _, r in st[st.Family == "AI"].iterrows():
            ax.plot(r.Outage_pct, r.PPcount, "*", ms=14, label=r.Arm)
        ax.set_xlabel("Outage (%)")
        ax.set_ylabel("Ping-pong count per seed")
        ax.set_title("AI must lie below/left of every static curve")
        ax.grid(alpha=0.3); ax.legend(fontsize=8)
        fig.tight_layout(); fig.savefig(out / "pareto_pp_vs_outage.png", dpi=200)
        print(f"\nSaved {out / 'pareto_pp_vs_outage.png'}")
    except ImportError:
        print("(matplotlib not installed -- skipped plot)")


if __name__ == "__main__":
    main()
