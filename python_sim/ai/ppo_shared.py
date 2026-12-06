"""Parameter-sharing PPO for per-UE handover control (hysteresis + TTT).

One rollout = one scenario seed with ALL users (fast, vectorised engine);
every user contributes its own decision trajectory to one shared policy.
Because users do not interact, this is exact multi-agent independent
learning with shared parameters.

    python -m ai.ppo_shared --iters 60 --seeds-per-iter 2 --out models/ppo.pt
"""
from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import numpy as np
import pandas as pd
import torch
import torch.nn as nn

torch.set_num_threads(1)

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from hosim import SimParams, make_scenario, HandoverEngine, StaticPolicy, compute_kpis  # noqa: E402
from hosim.engine import DecisionBatch, Decision  # noqa: E402
from ai.features import (N_ACTIONS, N_OBS, DH_GRID, RewardWeights, decode_actions,  # noqa: E402
                         interval_rewards, observe, static_action)


def action_mask(kind: str) -> np.ndarray:
    """Ablations: which (dH, TTT) actions the agent may use."""
    from ai.features import TTT_GRID
    dh = np.repeat(DH_GRID, TTT_GRID.size)
    tt = np.tile(TTT_GRID, DH_GRID.size)
    if kind == "all":
        return np.ones(N_ACTIONS, bool)
    if kind == "hyst_only":
        return np.isclose(tt, 1.024)
    if kind == "ttt_only":
        return np.isclose(dh, 0.0)
    raise ValueError(kind)


class ActorCritic(nn.Module):
    """MLP actor-critic. Buffers `act_mask` / `obs_keep` implement ablations
    (restricted action set, removed features) and are saved with the model."""

    def __init__(self, n_obs=N_OBS, n_act=N_ACTIONS, hidden=128):
        super().__init__()
        self.body = nn.Sequential(nn.Linear(n_obs, hidden), nn.Tanh(), nn.Linear(hidden, hidden), nn.Tanh())
        self.pi = nn.Linear(hidden, n_act)
        self.v = nn.Linear(hidden, 1)
        self.register_buffer("act_mask", torch.ones(n_act, dtype=torch.bool))
        self.register_buffer("obs_keep", torch.ones(n_obs))

    def forward(self, x):
        h = self.body(x * self.obs_keep)
        logits = self.pi(h).masked_fill(~self.act_mask, -1e9)
        return logits, self.v(h).squeeze(-1)

    def load_state_dict(self, sd, strict=True):
        sd = dict(sd)
        sd.setdefault("act_mask", torch.ones_like(self.act_mask))   # older checkpoints
        sd.setdefault("obs_keep", torch.ones_like(self.obs_keep))
        return super().load_state_dict(sd, strict)


def init_bias_to_static(net: ActorCritic, a_static: int, logit=3.0):
    """Start the policy near Optimized Static A3 (safe initialisation)."""
    with torch.no_grad():
        net.pi.weight.mul_(0.01)
        net.pi.bias.zero_()
        net.pi.bias[a_static] = logit


class RecordingPolicy:
    def __init__(self, net, h_base=3.0, deterministic=False, use_speed=False):
        self.net, self.hb, self.det, self.use_speed = net, h_base, deterministic, use_speed
        self.rec = []

    def __call__(self, b: DecisionBatch) -> Decision:
        obs = observe(b, self.use_speed)
        with torch.no_grad():
            logits, v = self.net(torch.from_numpy(obs))
            dist = torch.distributions.Categorical(logits=logits)
            a = logits.argmax(-1) if self.det else dist.sample()
            lp = dist.log_prob(a)
        a = a.numpy()
        self.rec.append((b.users.copy(), np.full(b.users.size, b.t), obs, a, lp.numpy(), v.numpy()))
        h, t = decode_actions(a, self.hb)
        return Decision(h, t, a.astype(float))


def rollout(net, seeds, p: SimParams, rw: RewardWeights, gamma=0.95, lam=0.9, use_speed=False):
    eng = HandoverEngine(p, mode="armed", h_open=p.hysteresis + DH_GRID.min())
    buf = {k: [] for k in ("obs", "act", "logp", "adv", "ret")}
    ep_rewards = []
    for s in seeds:
        sc = make_scenario(s, p)
        pol = RecordingPolicy(net, p.hysteresis, use_speed=use_speed)
        res = eng.run(sc.sinr, sc.fail_rand, pol, sc.step_speed)
        U, T = sc.sinr.shape[0], sc.sinr.shape[2]
        users = np.concatenate([r[0] for r in pol.rec])
        tt = np.concatenate([r[1] for r in pol.rec])
        obs = np.concatenate([r[2] for r in pol.rec])
        act = np.concatenate([r[3] for r in pol.rec])
        lp = np.concatenate([r[4] for r in pol.rec])
        val = np.concatenate([r[5] for r in pol.rec])
        ev = res["event_log"]
        below = (res["serving_sinr_log"] < rw.entry_thresh)
        if rw.avoidable_only:
            below &= sc.sinr.max(axis=1) > rw.entry_thresh
        out_cum = np.concatenate([np.zeros((U, 1)), np.cumsum(below, 1)], 1)
        for u in range(U):
            idx = np.flatnonzero(users == u)
            if idx.size == 0:
                continue
            idx = idx[np.argsort(tt[idx], kind="stable")]
            r, out_steps = interval_rewards(tt[idx], ev[ev[:, 0] == u], out_cum[u], T, rw)
            r = r - rw.w_out * out_steps * p.time_step
            v = val[idx]
            adv = np.zeros_like(r)
            last = 0.0
            for k in range(len(r) - 1, -1, -1):          # GAE, terminal at last decision
                nv = v[k + 1] if k + 1 < len(r) else 0.0
                delta = r[k] + gamma * nv - v[k]
                last = delta + gamma * lam * last
                adv[k] = last
            buf["obs"].append(obs[idx]); buf["act"].append(act[idx]); buf["logp"].append(lp[idx])
            buf["adv"].append(adv); buf["ret"].append(adv + v)
            ep_rewards.append(r.sum())
    return {k: np.concatenate(v) for k, v in buf.items()}, float(np.mean(ep_rewards))


def ppo_update(net, opt, data, epochs=4, mb=2048, clip=0.2, ent=0.01, vf=0.5):
    obs = torch.from_numpy(data["obs"]); act = torch.from_numpy(data["act"]).long()
    old = torch.from_numpy(data["logp"]); ret = torch.from_numpy(data["ret"]).float()
    adv = torch.from_numpy(data["adv"]).float()
    adv = (adv - adv.mean()) / (adv.std() + 1e-8)
    n = len(act)
    for _ in range(epochs):
        perm = torch.randperm(n)
        for i in range(0, n, mb):
            j = perm[i:i + mb]
            logits, v = net(obs[j])
            dist = torch.distributions.Categorical(logits=logits)
            ratio = torch.exp(dist.log_prob(act[j]) - old[j])
            pg = -torch.min(ratio * adv[j], torch.clamp(ratio, 1 - clip, 1 + clip) * adv[j]).mean()
            loss = pg + vf * ((v - ret[j]) ** 2).mean() - ent * dist.entropy().mean()
            opt.zero_grad(); loss.backward()
            nn.utils.clip_grad_norm_(net.parameters(), 0.5); opt.step()


def evaluate(policy_or_net, seeds, p: SimParams, label: str, use_speed=False):
    """Deterministic evaluation; returns per-seed KPI rows (CSV-compatible)."""
    eng = HandoverEngine(p, mode="armed", h_open=p.hysteresis + DH_GRID.min())
    rows = []
    for s in seeds:
        sc = make_scenario(s, p)
        pol = (RecordingPolicy(policy_or_net, p.hysteresis, True, use_speed)
               if isinstance(policy_or_net, nn.Module) else policy_or_net)
        res = eng.run(sc.sinr, sc.fail_rand, pol, sc.step_speed)
        rows.append({"Arm": label, "Seed": s, **compute_kpis(res, p)})
    return pd.DataFrame(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--iters", type=int, default=60)
    ap.add_argument("--seeds-per-iter", type=int, default=2)
    ap.add_argument("--train-seeds", default="10001-10085")
    ap.add_argument("--eval-seeds", default="10086-10090")
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--use-speed", action="store_true")
    ap.add_argument("--out", default="models/ppo_handover.pt")
    ap.add_argument("--sim-time", type=float, default=1000.0)
    ap.add_argument("--w-ho", type=float, default=0.1)
    ap.add_argument("--w-pp", type=float, default=1.0)
    ap.add_argument("--w-hof", type=float, default=2.0)
    ap.add_argument("--w-out", type=float, default=0.25, help="penalty per (avoidable) outage-second")
    ap.add_argument("--all-outage", action="store_true", help="penalise total, not avoidable, outage")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--no-final-eval", action="store_true")
    ap.add_argument("--actions", default="all", choices=["all", "hyst_only", "ttt_only"])
    ap.add_argument("--drop-features", default="", help="comma-separated obs indices to zero (ablation)")
    a = ap.parse_args()
    torch.manual_seed(a.seed); rng = np.random.default_rng(a.seed)
    p = SimParams(simulation_time=a.sim_time)
    rw = RewardWeights(w_ho=a.w_ho, w_pp=a.w_pp, w_hof=a.w_hof, w_out=a.w_out,
                        avoidable_only=not a.all_outage)
    log = []
    lo, hi = map(int, a.train_seeds.split("-")); train_pool = np.arange(lo, hi + 1)
    elo, ehi = map(int, a.eval_seeds.split("-")); eval_seeds = range(elo, ehi + 1)

    net = ActorCritic()
    net.act_mask.copy_(torch.from_numpy(action_mask(a.actions)))
    for i in [int(x) for x in a.drop_features.split(",") if x.strip()]:
        net.obs_keep[i] = 0.0
    init_bias_to_static(net, static_action(0.0, 1.024))
    opt = torch.optim.Adam(net.parameters(), lr=a.lr)
    for it in range(a.iters):
        t0 = time.time()
        data, mean_r = rollout(net, rng.choice(train_pool, a.seeds_per_iter, replace=False), p, rw,
                               use_speed=a.use_speed)
        ppo_update(net, opt, data)
        frac_static = float(np.mean(data["act"] == static_action(0.0, 1.024)))
        print(f"iter {it + 1:3d}: {len(data['act'])} decisions, mean user return {mean_r:8.3f}, "
              f"static-action share {frac_static:.2f} ({time.time() - t0:.1f}s)", flush=True)
        log.append({"iter": it + 1, "mean_user_return": mean_r, "static_share": frac_static})
        if (it + 1) % 10 == 0 or it + 1 == a.iters:
            Path(a.out).parent.mkdir(parents=True, exist_ok=True)
            torch.save({"state_dict": net.state_dict(), "use_speed": a.use_speed,
                        "reward": vars(rw), "iters": it + 1, "actions": a.actions,
                        "drop_features": a.drop_features, "seed": a.seed}, a.out)
            pd.DataFrame(log).to_csv(Path(a.out).with_suffix(".log.csv"), index=False)
    if a.no_final_eval:
        return

    print("\nValidation (deterministic) vs Optimized Static A3:")
    df = pd.concat([evaluate(StaticPolicy(3.0, 1.024), eval_seeds, p, "Static_H3_TTT1.024"),
                    evaluate(net, eval_seeds, p, "PPO", a.use_speed)])
    print(df.groupby("Arm")[["HOperUser", "PPcount", "FailCount", "Outage_pct", "P05_dB"]].mean().round(3))


if __name__ == "__main__":
    main()
