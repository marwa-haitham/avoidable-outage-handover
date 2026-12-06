"""Phase 1 analysis: merge per-seed static-grid CSVs, find the Pareto front,
and plot the trade-off curves the AI has to beat.

    python scripts/pareto_analysis.py results/phase1/compare_PerSeed.csv
"""
import sys
from pathlib import Path

import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

KPIS = ["HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB"]
REF = "Static_H3.0_TTT1.024"


def pareto_front(df, minimise=("PPcount", "Outage_pct", "FailCount"), maximise=("P05_dB",)):
    X = np.column_stack([df[c] for c in minimise] + [-df[c] for c in maximise])
    keep = []
    for i in range(len(X)):
        dom = np.all(X <= X[i], 1) & np.any(X < X[i], 1)
        keep.append(not dom.any())
    return np.array(keep)


def main(paths):
    df = pd.concat([pd.read_csv(p) for p in paths], ignore_index=True)
    out = Path(paths[0]).parent
    n_seeds = df.Seed.nunique()
    st = df[df.Family == "static"]
    summ = st.groupby(["Arm", "H", "TTT"])[KPIS].mean().reset_index()
    sd = st.groupby("Arm")[KPIS].std().add_suffix("_sd").reset_index()
    summ = summ.merge(sd, on="Arm")
    summ["ParetoFront"] = pareto_front(summ)
    summ = summ.sort_values(["TTT", "H"])
    summ.to_csv(out / "phase1_static_grid_summary.csv", index=False)

    ref = df[df.Arm == REF].set_index("Seed")
    rows = []
    for arm, g in st.groupby("Arm"):
        g = g.set_index("Seed").loc[ref.index]
        r = {"Arm": arm}
        for c in ["PPcount", "Outage_pct", "FailCount", "P05_dB"]:
            d = (g[c] - ref[c]).to_numpy()
            r[f"d_{c}"] = d.mean()
            r[f"d_{c}_win"] = int((d < 0).sum() if c != "P05_dB" else (d > 0).sum())
        rows.append(r)
    paired = pd.DataFrame(rows).merge(summ[["Arm", "H", "TTT", "ParetoFront"]], on="Arm")
    paired.sort_values(["TTT", "H"]).to_csv(out / "phase1_paired_vs_reference.csv", index=False)

    # ---- plots ----
    fig, axs = plt.subplots(1, 2, figsize=(11, 4.3))
    for tt, g in summ.groupby("TTT"):
        for ax, y in zip(axs, ["PPcount", "FailCount"]):
            ax.plot(g.Outage_pct, g[y], "o-", label=f"TTT = {tt:g} s")
            for _, r in g.iterrows():
                ax.annotate(f"{r.H:g}", (r.Outage_pct, r[y]), fontsize=6,
                            xytext=(3, 2), textcoords="offset points")
    r0 = summ[summ.Arm == REF].iloc[0]
    for ax, y, lab in zip(axs, ["PPcount", "FailCount"], ["Ping-pong count", "HO failure count"]):
        ax.plot(r0.Outage_pct, r0[y], "k*", ms=15, label="Optimized Static A3 (H=3, TTT=1.024)")
        ax.set_xlabel("Outage (%)")
        ax.set_ylabel(f"{lab} per seed (100 UEs, 1000 s)")
        ax.grid(alpha=0.3)
    axs[0].legend(fontsize=7)
    fig.suptitle(f"Static A3 trade-off curves, mean of {n_seeds} paired seeds (labels = H in dB)")
    fig.tight_layout()
    fig.savefig(out / "phase1_static_pareto.png", dpi=200)

    show = summ[["Arm", "HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB", "ParetoFront"]]
    print(show.round(3).to_string(index=False))
    print(f"\nPareto-optimal static settings: {int(summ.ParetoFront.sum())}/{len(summ)}")
    print(f"Saved -> {out}")


if __name__ == "__main__":
    main(sys.argv[1:])
