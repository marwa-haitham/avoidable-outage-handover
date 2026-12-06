"""Phase 2: AI-A (Design A LSTM) trade-off curve vs the static A3 curves.

For each DeltaH_max in the grid, AI-A runs on the SAME seeds as Phase 1, so
every comparison is paired. Descriptive curve mapping only: no setting is
selected on these seeds.

    python scripts/phase2_designA_curve.py --model models/ai_a.pt --seeds 601-630
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, HandoverEngine, DesignAPolicy, compute_kpis  # noqa: E402
from ai.lstm_pprisk import load_model, make_predict_fn  # noqa: E402

import torch  # noqa: E402
torch.set_num_threads(1)   # avoid thread oversubscription when running seeds in parallel


class CachedPredict:
    """Exact memoisation: the LSTM input window depends only on
    (user, serving cell, candidate, step), so runs with different DeltaH_max
    on the same seed can reuse predictions without changing any result."""

    def __init__(self, f):
        self.f, self.cache = f, {}

    def reset(self):
        self.cache = {}

    def policy(self, dh):
        outer = self

        class _P(DesignAPolicy):
            def __call__(self, b):
                n = b.users.size
                ppp = np.zeros(n)
                hv = np.flatnonzero(b.hist_avail)
                if hv.size:
                    keys = [(int(b.users[i]), int(b.serving_bs[i]), int(b.cand_bs[i]), b.t) for i in hv]
                    miss = [j for j, k in enumerate(keys) if k not in outer.cache]
                    if miss:
                        win = b.windows()[hv[miss]]
                        for j, v in zip(miss, outer.f(win)):
                            outer.cache[keys[j]] = float(v)
                    ppp[hv] = [outer.cache[k] for k in keys]
                from hosim.engine import Decision
                h = np.clip(self.hb + self.dh * ppp, self.hb, self.hm)
                return Decision(h, np.full(n, self.ttt), ppp)
        return _P(outer.f, 3.0, dh, 6.0, 1.024)


KPIS = ["HOperUser", "PPcount", "FailCount", "RLFrate_per1000UEh", "Outage_pct", "P05_dB"]


def _cross2(a, b):
    return a[0] * b[1] - a[1] * b[0]


def static_envelope(static_summ, x):
    """Lowest PP achievable by ANY static setting at outage <= x
    (piecewise-linear lower envelope of all 36 static points)."""
    pts = static_summ[["Outage_pct", "PPcount"]].to_numpy()
    pts = pts[np.argsort(pts[:, 0])]
    hull = []                                   # lower convex hull (monotone chain)
    for pt in pts:
        while len(hull) >= 2 and _cross2(hull[-1] - hull[-2], pt - hull[-2]) <= 0:
            hull.pop()
        hull.append(pt)
    hull = np.array(hull)
    return np.interp(x, hull[:, 0], hull[:, 1]), hull


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="models/ai_a.pt")
    ap.add_argument("--seeds", default="601-630")
    ap.add_argument("--dh-grid", default="0.25,0.5,0.75,1.0,1.5,2.0,3.0")
    ap.add_argument("--phase1", default="results/phase1/compare_PerSeed.csv")
    ap.add_argument("--outdir", default="results/phase2")
    ap.add_argument("--from-csv", nargs="*", default=None,
                    help="skip simulation; analyse existing phase2_AIA_PerSeed.csv file(s)")
    a = ap.parse_args()
    lo, hi = map(int, a.seeds.split("-"))
    dhs = [float(x) for x in a.dh_grid.split(",")]
    p = SimParams()
    out = Path(a.outdir); out.mkdir(parents=True, exist_ok=True)
    if a.from_csv:
        ai = pd.concat([pd.read_csv(f) for f in a.from_csv], ignore_index=True)
        ai.to_csv(out / "phase2_AIA_PerSeed.csv", index=False)
        return analyse(ai, a, out)
    net, w = load_model(a.model)
    cp = CachedPredict(make_predict_fn(net, w))
    eng = HandoverEngine(p, mode="latch", log_episodes=False)

    rows = []
    for s in range(lo, hi + 1):
        sc = make_scenario(s, p)
        cp.reset()
        for dh in dhs:
            pol = cp.policy(dh)
            res = eng.run(sc.sinr, sc.fail_rand, pol)
            rows.append({"Arm": f"AI-A_dH{dh}", "Family": "AI-A", "DeltaHmax": dh, "Seed": s,
                         **compute_kpis(res, p)})
        print(f"seed {s} done", flush=True)
    ai = pd.DataFrame(rows)
    ai.to_csv(out / "phase2_AIA_PerSeed.csv", index=False)
    analyse(ai, a, out)


def analyse(ai, a, out):

    st = pd.read_csv(a.phase1)
    st = st[(st.Family == "static") & st.Seed.isin(ai.Seed.unique())]
    ssum = st.groupby(["Arm", "H", "TTT"])[KPIS].mean().reset_index()
    asum = ai.groupby(["Arm", "DeltaHmax"])[KPIS].mean().reset_index()
    env_pp, hull = static_envelope(ssum, asum.Outage_pct.to_numpy())
    asum["StaticEnvelopePP_at_sameOutage"] = env_pp
    asum["PP_gap_vs_envelope"] = asum.PPcount - env_pp          # <0 means AI beats static
    asum.to_csv(out / "phase2_AIA_summary.csv", index=False)

    # paired differences vs reference and vs the matched static H (same TTT)
    ref = st[st.Arm == "Static_H3.0_TTT1.024"].set_index("Seed")
    lines = []
    for dh, g in ai.groupby("DeltaHmax"):
        g = g.set_index("Seed").loc[ref.index]
        d = {c: (g[c] - ref[c]).to_numpy() for c in ["PPcount", "Outage_pct", "FailCount"]}
        boot = np.random.default_rng(20261002)
        ci = {c: np.percentile([boot.choice(v, v.size).mean() for _ in range(5000)], [2.5, 97.5])
              for c, v in d.items()}
        lines.append({"DeltaHmax": dh, **{f"d_{c}": v.mean() for c, v in d.items()},
                      **{f"d_{c}_CI": f"[{ci[c][0]:+.2f}, {ci[c][1]:+.2f}]" for c in d}})
    paired = pd.DataFrame(lines)
    paired.to_csv(out / "phase2_AIA_paired_vs_reference.csv", index=False)

    fig, ax = plt.subplots(figsize=(7.5, 5))
    for tt, g in ssum.groupby("TTT"):
        g = g.sort_values("H")
        ax.plot(g.Outage_pct, g.PPcount, "o-", ms=4, alpha=0.8, label=f"Static A3, TTT={tt:g} s")
    ax.plot(hull[:, 0], hull[:, 1], "k:", lw=1, label="Static lower envelope")
    ax.plot(asum.Outage_pct, asum.PPcount, "D-", color="purple", ms=6, label="AI-A (LSTM), varying ΔH_max")
    for _, r in asum.iterrows():
        ax.annotate(f"{r.DeltaHmax:g}", (r.Outage_pct, r.PPcount), fontsize=7, color="purple",
                    xytext=(4, 3), textcoords="offset points")
    r0 = ssum[ssum.Arm == "Static_H3.0_TTT1.024"].iloc[0]
    ax.plot(r0.Outage_pct, r0.PPcount, "k*", ms=15, label="Optimized Static A3")
    ax.set_xlim(22.4, 25.4); ax.set_ylim(100, 500)
    ax.set_xlabel("Outage (%)"); ax.set_ylabel("Ping-pong count per seed")
    ax.set_title(f"AI-A vs static A3, {ai.Seed.nunique()} paired seeds (zoom)")
    ax.grid(alpha=0.3); ax.legend(fontsize=7)
    fig.tight_layout(); fig.savefig(out / "phase2_AIA_vs_static.png", dpi=200)

    print(asum[["Arm", "HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB",
                "StaticEnvelopePP_at_sameOutage", "PP_gap_vs_envelope"]].round(2).to_string(index=False))
    print(); print(paired.round(3).to_string(index=False))


if __name__ == "__main__":
    main()
