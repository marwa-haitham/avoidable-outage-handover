"""Merge split phase3_eval runs and redo the analysis/plot on all seeds.
    python scripts/phase3_merge.py out_dir tag run_dir1 run_dir2 ...
"""
import sys
from pathlib import Path
import numpy as np, pandas as pd
import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from scripts.phase3_eval import lower_envelope, KPIS  # noqa: E402

out, tag, dirs = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
out.mkdir(parents=True, exist_ok=True)
df = pd.concat([pd.read_csv(Path(d) / f"phase3_{tag}_PerSeed.csv") for d in dirs], ignore_index=True)
df.to_csv(out / f"phase3_{tag}_PerSeed.csv", index=False)
use = pd.concat([pd.read_csv(Path(d) / f"phase3_{tag}_action_usage.csv") for d in dirs]).groupby("Arm").mean()
use.to_csv(out / f"phase3_{tag}_action_usage.csv")
summ = df.groupby(["Arm", "Family"], sort=False)[KPIS].mean().reset_index()
st = summ[summ.Family == "static"]
hull = lower_envelope(st[["Outage_pct", "PPcount"]].to_numpy())
hullF = lower_envelope(st[["Outage_pct", "FailCount"]].to_numpy())
summ["EnvPP_sameOutage"] = np.interp(summ.Outage_pct, hull[:, 0], hull[:, 1])
summ["PP_gap_pct"] = 100 * (summ.PPcount - summ.EnvPP_sameOutage) / summ.EnvPP_sameOutage
summ["EnvFail_sameOutage"] = np.interp(summ.Outage_pct, hullF[:, 0], hullF[:, 1])
summ["Fail_gap_pct"] = 100 * (summ.FailCount - summ.EnvFail_sameOutage) / summ.EnvFail_sameOutage
summ.to_csv(out / f"phase3_{tag}_summary.csv", index=False)
n = df.Seed.nunique()
print(f"{n} seeds\n")
print(summ[["Arm", "HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB", "EnvPP_sameOutage",
            "PP_gap_pct", "Fail_gap_pct"]].round(2).to_string(index=False))
print("\nAction usage:\n", use.round(3).to_string())

# paired: each PPO agent vs the two static settings that bracket its outage (same TTT family envelope)
static_arms = st.Arm.tolist()
rows = []
for name in summ[summ.Family == "PPO"].Arm:
    d = df[df.Arm == name].set_index("Seed")
    o = d.Outage_pct.mean()
    # the 3 static settings closest in outage (paired, same seeds)
    cands = st.assign(dist=(st.Outage_pct - o).abs()).sort_values("dist")
    for arm in cands.Arm.head(3):
        s_ = df[df.Arm == arm].set_index("Seed").loc[d.index]
        r = {"PPO": name, "vs_static": arm}
        for c in ["PPcount", "FailCount", "Outage_pct", "P05_dB", "HOperUser"]:
            x = (d[c] - s_[c]).to_numpy()
            ci = np.percentile([np.random.default_rng(i).choice(x, x.size).mean() for i in range(4000)], [2.5, 97.5])
            r[f"d_{c}"] = round(x.mean(), 3); r[f"CI_{c}"] = f"[{ci[0]:+.2f},{ci[1]:+.2f}]"
            r[f"wins_{c}"] = int((x > 0).sum() if c == "P05_dB" else (x < 0).sum())
        rows.append(r)
pw = pd.DataFrame(rows)
pw.to_csv(out / f"phase3_{tag}_paired_vs_nearest_static.csv", index=False)
print("\nPaired vs the 3 static settings closest in outage:")
print(pw[["PPO", "vs_static", "d_PPcount", "CI_PPcount", "wins_PPcount", "d_FailCount", "CI_FailCount",
          "d_Outage_pct", "CI_Outage_pct"]].to_string(index=False))

fig, ax = plt.subplots(figsize=(7.5, 5))
for tt in sorted({float(a.split("TTT")[1]) for a in static_arms}):
    g = st[st.Arm.str.endswith(f"_TTT{tt}")]
    ax.plot(g.Outage_pct, g.PPcount, "o-", ms=4, alpha=0.8, label=f"Static A3, TTT={tt:g} s")
ax.plot(hull[:, 0], hull[:, 1], "k:", lw=1, label="Static lower envelope")
for _, r in summ[summ.Family == "PPO"].iterrows():
    ax.plot(r.Outage_pct, r.PPcount, "*", ms=16, label=r.Arm.replace("ppo_wout", "PPO, w_out="))
r0 = st[st.Arm == "Static_H3.0_TTT1.024"].iloc[0]
ax.plot(r0.Outage_pct, r0.PPcount, "kX", ms=10, label="Optimized Static A3")
ax.set_yscale("log"); ax.set_xlabel("Outage (%)"); ax.set_ylabel("Ping-pong count per seed (log)")
ax.set_title(f"PPO vs static A3 — {tag} seeds, {n} paired")
ax.grid(alpha=0.3, which="both"); ax.legend(fontsize=7)
fig.tight_layout(); fig.savefig(out / f"phase3_{tag}_pareto.png", dpi=200)
