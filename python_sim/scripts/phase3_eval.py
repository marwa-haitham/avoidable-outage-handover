"""Phase 3 evaluation: PPO agents vs the static A3 grid on the SAME seeds.

Use VALIDATION seeds (10086-10100) while developing; the test seeds 601-630
are opened only once, in Phase 6.

    python scripts/phase3_eval.py --seeds 10086-10100 --models models/phase3/*.pt
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import torch
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

torch.set_num_threads(1)
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, run_pure_a3, HandoverEngine, compute_kpis  # noqa: E402
from ai.features import DH_GRID, TTT_GRID, decode_actions  # noqa: E402
from ai.ppo_shared import ActorCritic, RecordingPolicy  # noqa: E402

KPIS = ["HOperUser", "PPcount", "FailCount", "RLFrate_per1000UEh", "Outage_pct", "P05_dB"]


def lower_envelope(pts):
    pts = pts[np.argsort(pts[:, 0])]
    hull = []
    for pt in pts:
        while len(hull) >= 2:
            a, b = hull[-1] - hull[-2], pt - hull[-2]
            if a[0] * b[1] - a[1] * b[0] <= 0:
                hull.pop()
            else:
                break
        hull.append(pt)
    return np.array(hull)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", default="10086-10100")
    ap.add_argument("--models", nargs="+", required=True)
    ap.add_argument("--h-grid", default="2.0,2.5,3.0,3.5,4.0,4.5,5.0")
    ap.add_argument("--ttt-grid", default="0.32,0.64,1.024,1.28")
    ap.add_argument("--outdir", default="results/phase3")
    ap.add_argument("--tag", default="val")
    ap.add_argument("--static-csv", default=None,
                    help="reuse static rows (same seeds/params) from an earlier *_PerSeed.csv instead of re-simulating")
    a = ap.parse_args()
    lo, hi = map(int, a.seeds.split("-"))
    p = SimParams()
    out = Path(a.outdir); out.mkdir(parents=True, exist_ok=True)
    H = [float(x) for x in a.h_grid.split(",")]
    TT = [float(x) for x in a.ttt_grid.split(",")]

    nets = {}
    for m in a.models:
        ck = torch.load(m, weights_only=False)
        net = ActorCritic(); net.load_state_dict(ck["state_dict"]); net.eval()
        nets[Path(m).stem] = (net, ck.get("use_speed", False))
    eng = HandoverEngine(p, mode="armed", h_open=p.hysteresis + DH_GRID.min(), log_episodes=False)

    rows, acts = [], []
    for s in range(lo, hi + 1):
        sc = make_scenario(s, p)
        for h in ([] if a.static_csv else H):
            for tt in TT:
                q = p.with_(hysteresis=h, ttt_duration=tt)
                rows.append({"Arm": f"Static_H{h}_TTT{tt}", "Family": "static", "Seed": s,
                             **compute_kpis(run_pure_a3(sc.sinr, sc.fail_rand, q), q)})
        for name, (net, us) in nets.items():
            pol = RecordingPolicy(net, p.hysteresis, deterministic=True, use_speed=us)
            res = eng.run(sc.sinr, sc.fail_rand, pol, sc.step_speed)
            rows.append({"Arm": name, "Family": "PPO", "Seed": s, **compute_kpis(res, p)})
            a_all = np.concatenate([r[3] for r in pol.rec])
            acts.append(pd.DataFrame({"Arm": name, "Seed": s, "action": a_all}))
        print(f"seed {s} done", flush=True)

    df = pd.DataFrame(rows)
    if a.static_csv:
        old = pd.read_csv(a.static_csv)
        old = old[(old.Family == "static") & old.Seed.between(lo, hi)]
        df = pd.concat([old, df], ignore_index=True)
    df.to_csv(out / f"phase3_{a.tag}_PerSeed.csv", index=False)
    summ = df.groupby(["Arm", "Family"], sort=False)[KPIS].mean().reset_index()
    st = summ[summ.Family == "static"]
    hull = lower_envelope(st[["Outage_pct", "PPcount"]].to_numpy())
    summ["StaticEnvPP_sameOutage"] = np.interp(summ.Outage_pct, hull[:, 0], hull[:, 1])
    summ["PP_gap_vs_env"] = summ.PPcount - summ.StaticEnvPP_sameOutage
    summ.to_csv(out / f"phase3_{a.tag}_summary.csv", index=False)

    # action usage of each agent
    A = pd.concat(acts)
    h, t = decode_actions(A.action.to_numpy())
    A["dH"], A["TTT"] = h - p.hysteresis, t
    use = A.groupby("Arm").agg(mean_dH=("dH", "mean"), mean_TTT=("TTT", "mean"),
                               share_fast_TTT=("TTT", lambda x: np.mean(x < 1.0)),
                               share_neg_dH=("dH", lambda x: np.mean(x < 0)))
    use.to_csv(out / f"phase3_{a.tag}_action_usage.csv")

    # paired diffs vs reference and vs matched static
    ref = df[df.Arm == "Static_H3.0_TTT1.024"].set_index("Seed")
    print(summ[summ.Family == "PPO"][["Arm"] + KPIS + ["StaticEnvPP_sameOutage", "PP_gap_vs_env"]]
          .round(2).to_string(index=False))
    print("\nAction usage:\n", use.round(3).to_string())
    for name in nets:
        d = df[df.Arm == name].set_index("Seed").loc[ref.index]
        print(f"\n{name} - Static(H3,TTT1.024):")
        for c in ["PPcount", "FailCount", "Outage_pct", "P05_dB"]:
            x = (d[c] - ref[c]).to_numpy()
            ci = np.percentile([np.random.default_rng(i).choice(x, x.size).mean() for i in range(4000)],
                               [2.5, 97.5])
            print(f"  {c:<12} {x.mean():+8.3f}  95% CI [{ci[0]:+.3f}, {ci[1]:+.3f}]")

    fig, ax = plt.subplots(figsize=(7.5, 5))
    for tt in TT:
        g = st[st.Arm.str.endswith(f"_TTT{tt}")]
        ax.plot(g.Outage_pct, g.PPcount, "o-", ms=4, alpha=0.8, label=f"Static A3, TTT={tt:g} s")
    ax.plot(hull[:, 0], hull[:, 1], "k:", lw=1, label="Static lower envelope")
    for _, r in summ[summ.Family == "PPO"].iterrows():
        ax.plot(r.Outage_pct, r.PPcount, "*", ms=16, label=r.Arm)
    r0 = st[st.Arm == "Static_H3.0_TTT1.024"].iloc[0]
    ax.plot(r0.Outage_pct, r0.PPcount, "kX", ms=10, label="Optimized Static A3")
    ax.set_yscale("log")
    ax.set_xlabel("Outage (%)"); ax.set_ylabel("Ping-pong count per seed (log)")
    ax.set_title(f"PPO vs static A3 ({a.tag} seeds {lo}-{hi}, paired)")
    ax.grid(alpha=0.3, which="both"); ax.legend(fontsize=7)
    fig.tight_layout(); fig.savefig(out / f"phase3_{a.tag}_pareto.png", dpi=200)


if __name__ == "__main__":
    main()
