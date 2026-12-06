"""Handover engines -- port of runHandoverSimulation_v4_AIEventDriven.m.

Two engines, both vectorised over users (users are independent in this
model, so per-step masking is exactly equivalent to MATLAB's `for u` loop):

1. `run_pure_a3`  -- verbatim port of the `params.pureA3 = true` branch
   (Optimized Static A3 comparator). Kept as the frozen reference.

2. `HandoverEngine` -- port of the Design A event-driven branch, generalised
   with a POLICY HOOK. Whenever a (user, candidate) episode opens, the policy
   is called once (batched over all users opening an episode at that step)
   and returns the episode's frozen hysteresis and TTT:

       StaticPolicy(H=3, TTT=1.024)          == pure A3  (tested bit-exact)
       DesignAPolicy(LSTM, dHmax=0.75)       == your AI-A (latch mode)
       any RL / bandit agent                 == new AI work

   mode='latch'  : exact Design A rules (screen-out + re-arm latch).
   mode='armed'  : for bidirectional control. Episodes open at the lower
                   threshold `h_open` (e.g. H_base - 1 dB), so the policy can
                   choose a hysteresis BELOW H_base. If the chosen condition is
                   not yet met the episode waits (TTT not running) instead of
                   being latched out; it closes when the h_open condition
                   breaks. With h_open = H and a static policy returning H,
                   both modes reduce exactly to pure A3.

Time index convention: MATLAB t = 1..numSteps is kept as `t` (1-based) for
all logged step numbers and stay-time arithmetic; arrays use ti = t - 1.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Callable, Optional

import numpy as np

from .config import SimParams

# event outcome codes (eventLog col 5, MATLAB)
EV_SUCCESS, EV_PINGPONG, EV_HOF_SINR, EV_HOF_RANDOM = 0, 1, 2, 3
# episode end-reason codes (episodeLog col 5, MATLAB six-state taxonomy)
EP_COMPLETED, EP_A3_BROKEN, EP_CAND_CHANGED, EP_REVAL_FAILED, EP_CENSORED, EP_SCREENED = 1, 2, 3, 4, 5, 6


def _new_results(U: int, T: int) -> dict:
    return dict(successful_ho_count=0, ho_failure_count=0, sinr_driven_hof=0,
                random_driven_hof=0, ho_attempt_count=0, ping_pong_count=0,
                post_ttt_revalidation_cancel=0,
                serving_sinr_log=np.empty((U, T), dtype=np.float32),
                serving_bs_log=None, events=[], episodes=[])


def _finish(res: dict) -> dict:
    res["handover_count"] = res["successful_ho_count"]
    res["failure_count"] = res["ho_failure_count"]
    ev = res.pop("events")
    res["event_log"] = (np.concatenate(ev, axis=0) if ev else np.zeros((0, 5), int))
    ep = res.pop("episodes")
    res["episode_log"] = (np.concatenate(ep, axis=0) if ep else np.zeros((0, 7)))
    return res


def _execute_attempts(res, ok, t, ti, S_ar_cand, fail_rand, p, cur, prev, cand,
                      last_ho, has_ho, pen, extra_pp_penalty=False):
    """Shared HOF-proxy / success / ping-pong block (identical in all paths)."""
    dt = p.time_step
    res["ho_attempt_count"] += int(ok.sum())
    if p.enable_ho_failure_proxy:
        sfail = ok & (S_ar_cand < p.sinr_threshold)
        rfail = ok & ~sfail & (fail_rand[:, ti] < p.random_failure_rate)
    else:
        sfail = rfail = np.zeros_like(ok)
    failm = sfail | rfail
    if failm.any():
        res["ho_failure_count"] += int(failm.sum())
        res["sinr_driven_hof"] += int(sfail.sum())
        res["random_driven_hof"] += int(rfail.sum())
        pen[failm] = p.failure_penalty
        u = np.flatnonzero(failm)
        res["events"].append(np.stack([u, np.full_like(u, t), cur[u], cand[u],
                                       np.where(sfail[u], EV_HOF_SINR, EV_HOF_RANDOM)], 1))
    succ = ok & ~failm
    if succ.any():
        stay = (t - last_ho) * dt
        pp = succ & (cand == prev) & (stay < p.ping_pong_time_window)
        res["successful_ho_count"] += int(succ.sum())
        res["ping_pong_count"] += int(pp.sum())
        if extra_pp_penalty:
            pen[pp] = p.ping_pong_penalty
        u = np.flatnonzero(succ)
        res["events"].append(np.stack([u, np.full_like(u, t), cur[u], cand[u],
                                       pp[u].astype(int)], 1))
        last_ho[succ] = t
        has_ho[succ] = True
        prev[succ] = cur[succ]
        cur[succ] = cand[succ]
    return succ


# ---------------------------------------------------------------------------
# 1) PURE A3 reference (verbatim semantics of the v3/v4 pureA3 branch)
# ---------------------------------------------------------------------------
def run_pure_a3(sinr: np.ndarray, fail_rand: np.ndarray, p: SimParams) -> dict:
    U, B, T = sinr.shape
    dt, H, off, TTT = p.time_step, p.hysteresis, p.a3_offset, p.ttt_duration
    ar = np.arange(U)
    cur = np.argmax(sinr[:, :, 0], axis=1)
    prev = cur.copy()
    last_ho = np.zeros(U, dtype=np.int64)
    has_ho = np.zeros(U, bool)
    pen = np.zeros(U)
    timer = np.zeros(U)
    active = np.zeros(U, bool)
    cand = np.zeros(U, dtype=np.int64)
    res = _new_results(U, T)
    serv_bs = np.empty((U, T), dtype=np.int16)

    for ti in range(T):
        t = ti + 1
        S = sinr[:, :, ti].astype(np.float64)
        serving = S[ar, cur]
        res["serving_sinr_log"][:, ti] = serving
        serv_bs[:, ti] = cur
        in_pen = pen > 0
        pen[in_pen] -= dt
        cool = ~in_pen & has_ho & ((t - last_ho) * dt < p.min_time_between_ho)
        act = ~in_pen & ~cool
        if not act.any():
            continue
        Sn = S.copy()
        Sn[ar, cur] = -np.inf
        best = np.argmax(Sn, axis=1)
        bestv = Sn[ar, best]
        a3 = act & (bestv > serving + H + off)
        start = a3 & ~active
        same = a3 & active & (cand == best)
        chg = a3 & active & (cand != best)
        active[start] = True
        timer[start] = TTT
        cand[start] = best[start]
        timer[same] -= dt
        cand[chg] = best[chg]
        timer[chg] = TTT
        offm = act & ~a3
        active[offm] = False
        timer[offm] = 0.0
        fire = act & active & (timer <= 0)
        if fire.any():
            active[fire] = False
            tgt = S[ar, cand]
            ok = fire & (tgt > serving + H + off)
            res["post_ttt_revalidation_cancel"] += int((fire & ~ok).sum())
            _execute_attempts(res, ok, t, ti, tgt, fail_rand, p, cur, prev, cand,
                              last_ho, has_ho, pen)
    res["serving_bs_log"] = serv_bs
    return _finish(res)


# ---------------------------------------------------------------------------
# 2) Generic event-driven engine with a policy hook (Design A generalised)
# ---------------------------------------------------------------------------
@dataclass
class DecisionBatch:
    """Everything a policy may look at when an episode opens (one row/user)."""
    t: int                      # 1-based step
    users: np.ndarray           # (n,)
    serving_bs: np.ndarray
    cand_bs: np.ndarray
    serving_sinr: np.ndarray    # dB at t
    cand_sinr: np.ndarray       # dB at t
    cand_is_prev: np.ndarray    # bool: handing back to the previous cell?
    time_since_ho: np.ndarray   # s (inf if never handed over)
    ho_rate: np.ndarray         # EMA handovers / min (3GPP-style mobility-state proxy)
    speed: Optional[np.ndarray]  # m/s if the engine was given ue_speed, else None
    hist_avail: np.ndarray      # bool: t >= window_len
    _sinr: np.ndarray = field(repr=False, default=None)
    window_len: int = 92
    live: Optional[dict] = field(repr=False, default=None)  # engine results so far (read-only)

    def windows(self, W: Optional[int] = None) -> np.ndarray:
        """(n, 2, W) serving/candidate SINR windows ending at step t
        (row0 = serving, row1 = candidate -- MATLAB's [sWin; cWin]).
        Left-padded with the first sample when t < W."""
        W = W or self.window_len
        ti = self.t - 1
        idx = np.clip(np.arange(ti - W + 1, ti + 1), 0, None)
        s = self._sinr[self.users, self.serving_bs][:, idx]
        c = self._sinr[self.users, self.cand_bs][:, idx]
        return np.stack([s, c], axis=1).astype(np.float32)


@dataclass
class Decision:
    hyst: np.ndarray            # (n,) frozen hysteresis for the episode [dB]
    ttt: np.ndarray             # (n,) TTT for the episode [s]
    score: Optional[np.ndarray] = None  # e.g. P_pp, logged in episode_log col 6


Policy = Callable[[DecisionBatch], Decision]


class HandoverEngine:
    def __init__(self, p: SimParams, mode: str = "latch", h_open: Optional[float] = None,
                 window_len: int = 92, log_episodes: bool = True, ho_rate_tau: float = 60.0):
        assert mode in ("latch", "armed")
        self.p, self.mode, self.W = p, mode, window_len
        self.h_open = p.hysteresis if h_open is None else h_open
        self.log_episodes = log_episodes
        self.tau = ho_rate_tau

    def run(self, sinr: np.ndarray, fail_rand: np.ndarray, policy: Policy,
            ue_speed: Optional[np.ndarray] = None) -> dict:
        """Run a whole scenario, calling `policy` at every episode open."""
        gen = self.run_iter(sinr, fail_rand, ue_speed)
        try:
            b = next(gen)
            while True:
                b = gen.send(policy(b))
        except StopIteration as e:
            return e.value

    def run_iter(self, sinr: np.ndarray, fail_rand: np.ndarray,
                 ue_speed: Optional[np.ndarray] = None):
        """Generator form (for Gymnasium envs): yields a DecisionBatch, expects
        a Decision via .send(); the final results dict is the StopIteration value."""
        p, W = self.p, self.W
        U, B, T = sinr.shape
        dt, off = p.time_step, p.a3_offset
        h_open, latch_mode = self.h_open, self.mode == "latch"
        ar = np.arange(U)

        cur = np.argmax(sinr[:, :, 0], axis=1)
        prev = cur.copy()
        last_ho = np.zeros(U, dtype=np.int64)
        has_ho = np.zeros(U, bool)
        pen = np.zeros(U)
        timer = np.zeros(U)
        running = np.zeros(U, bool)          # TTT counting?
        ep_open = np.zeros(U, bool)
        ep_cand = np.zeros(U, dtype=np.int64)
        ep_open_step = np.zeros(U, dtype=np.int64)
        ep_hyst = np.zeros(U)
        ep_ttt = np.zeros(U)
        ep_score = np.full(U, np.nan)
        ep_hist = np.zeros(U, bool)
        latch = np.zeros(U, bool)
        screened = np.full(U, -1, dtype=np.int64)
        ho_rate = np.zeros(U)                # EMA [HO/min]
        ho_rate_t = np.zeros(U, dtype=np.int64)

        res = _new_results(U, T)
        serv_bs = np.empty((U, T), dtype=np.int16)
        decisions = []                        # (u, t, hyst, ttt, score)

        def log_ep(mask, t, reason):
            if self.log_episodes and mask.any():
                u = np.flatnonzero(mask)
                res["episodes"].append(np.stack([u, ep_cand[u], ep_open_step[u],
                                                 np.full(u.size, t), np.full(u.size, reason),
                                                 ep_score[u], ep_hist[u]], 1).astype(float))

        for ti in range(T):
            t = ti + 1
            S = sinr[:, :, ti].astype(np.float64)
            serving = S[ar, cur]
            res["serving_sinr_log"][:, ti] = serving
            serv_bs[:, ti] = cur
            in_pen = pen > 0
            pen[in_pen] -= dt
            cool = ~in_pen & has_ho & ((t - last_ho) * dt < p.min_time_between_ho)
            act = ~in_pen & ~cool
            if not act.any():
                continue
            Sn = S.copy()
            Sn[ar, cur] = -np.inf
            best = np.argmax(Sn, axis=1)
            bestv = Sn[ar, best]
            backbone = bestv > serving + h_open + off

            # ---- re-arm / latch (Design A) ----
            if latch_mode:
                L = act & latch
                rel = L & (~backbone | (best != screened))
                latch[rel] = False
                screened[rel] = -1
                act = act & ~(L & ~rel)

            new_open = act & ~ep_open & backbone
            openm = act & ep_open
            ai_cond = bestv > serving + ep_hyst + off
            if latch_mode:
                cont = openm & ai_cond & (best == ep_cand)
                chg = openm & ai_cond & (best != ep_cand)
                brk = openm & ~ai_cond
                wait = np.zeros(U, bool)
            else:
                same = openm & (best == ep_cand)
                cont = same & ai_cond
                wait = same & ~ai_cond & backbone
                chg = openm & backbone & (best != ep_cand)
                brk = openm & ~backbone

            # broken episodes
            log_ep(brk, t, EP_A3_BROKEN)
            ep_open[brk] = False
            running[brk] = False
            timer[brk] = 0.0
            # waiting (armed only): TTT not running
            running[wait] = False
            timer[wait] = 0.0
            # continuing: decrement (or (re)start TTT in armed mode)
            dec = cont & running
            timer[dec] -= dt
            restart = cont & ~running
            running[restart] = True
            timer[restart] = ep_ttt[restart]

            # ---- episode (re)open -> one batched policy call ----
            log_ep(chg, t, EP_CAND_CHANGED)
            dmask = new_open | chg
            if dmask.any():
                u = np.flatnonzero(dmask)
                ep_open[u] = True
                ep_cand[u] = best[u]
                ep_open_step[u] = t
                ep_hist[u] = t >= W
                rate_now = ho_rate[u] * np.exp(-(t - ho_rate_t[u]) * dt / self.tau)
                batch = DecisionBatch(
                    t=t, users=u, serving_bs=cur[u].copy(), cand_bs=best[u].copy(),
                    serving_sinr=serving[u].astype(float), cand_sinr=bestv[u],
                    cand_is_prev=best[u] == prev[u],
                    time_since_ho=np.where(has_ho[u], (t - last_ho[u]) * dt, np.inf),
                    ho_rate=rate_now, speed=None if ue_speed is None else ue_speed[u, ti],
                    hist_avail=ep_hist[u].copy(), _sinr=sinr, window_len=W, live=res)
                d = yield batch
                h = np.maximum(np.asarray(d.hyst, float), h_open)
                tt = np.asarray(d.ttt, float) * np.ones(u.size)
                ep_hyst[u] = h
                ep_ttt[u] = tt
                ep_score[u] = np.nan if d.score is None else d.score
                decisions.append(np.stack([u, np.full(u.size, t), h, tt, ep_score[u]], 1))
                ok_open = bestv[u] > serving[u] + h + off
                if latch_mode:
                    scr = u[~ok_open]
                    sm = np.zeros(U, bool); sm[scr] = True
                    log_ep(sm, t, EP_SCREENED)
                    ep_open[scr] = False
                    latch[scr] = True
                    screened[scr] = ep_cand[scr]
                    running[scr] = False
                    timer[scr] = 0.0
                    go = u[ok_open]
                else:
                    wt = u[~ok_open]
                    running[wt] = False
                    timer[wt] = 0.0
                    go = u[ok_open]
                running[go] = True
                timer[go] = ep_ttt[go]

            # ---- TTT expiry: post-TTT revalidation + execution ----
            fire = dec & (timer <= 0)
            if fire.any():
                running[fire] = False
                tgt = S[ar, ep_cand]
                ok = fire & (tgt > serving + ep_hyst + off)
                bad = fire & ~ok
                res["post_ttt_revalidation_cancel"] += int(bad.sum())
                log_ep(bad, t, EP_REVAL_FAILED)
                log_ep(ok, t, EP_COMPLETED)
                ep_open[fire] = False
                succ = _execute_attempts(res, ok, t, ti, tgt, fail_rand, p, cur, prev,
                                         ep_cand, last_ho, has_ho, pen)
                if succ.any():
                    us = np.flatnonzero(succ)
                    ho_rate[us] = ho_rate[us] * np.exp(-(t - ho_rate_t[us]) * dt / self.tau) + 60.0 / self.tau
                    ho_rate_t[us] = t

        log_ep(ep_open, T, EP_CENSORED)
        res["serving_bs_log"] = serv_bs
        res["decision_log"] = (np.concatenate(decisions, 0) if decisions else np.zeros((0, 5)))
        return _finish(res)


# ---------------------------------------------------------------------------
# Ready-made policies
# ---------------------------------------------------------------------------
class StaticPolicy:
    """Fixed hysteresis / TTT -- the Optimized Static A3 when H=3, TTT=1.024."""

    def __init__(self, hyst: float = 3.0, ttt: float = 1.024):
        self.hyst, self.ttt = hyst, ttt

    def __call__(self, b: DecisionBatch) -> Decision:
        n = b.users.size
        return Decision(np.full(n, self.hyst), np.full(n, self.ttt))


class DesignAPolicy:
    """Your AI-A control law: H = clip(H_base + dHmax * P_pp, H_base, H_max),
    P_pp from a window predictor; P_pp = 0 when history is not available.

    predict_fn: (n, 2, W) float32 array -> (n,) P_pp in [0, 1].
    data_generation=True reproduces aiDataGenerationMode (H = H_base, P_pp = NaN).
    """

    def __init__(self, predict_fn=None, h_base=3.0, delta_hmax=0.75, h_max=6.0,
                 ttt=1.024, data_generation=False):
        assert data_generation or predict_fn is not None
        assert 0 <= delta_hmax <= h_max - h_base
        self.f, self.hb, self.dh, self.hm, self.ttt = predict_fn, h_base, delta_hmax, h_max, ttt
        self.gen = data_generation

    def __call__(self, b: DecisionBatch) -> Decision:
        n = b.users.size
        if self.gen:
            return Decision(np.full(n, self.hb), np.full(n, self.ttt), np.full(n, np.nan))
        ppp = np.zeros(n)
        if b.hist_avail.any():
            ppp[b.hist_avail] = self.f(b.windows()[b.hist_avail])
        h = np.clip(self.hb + self.dh * ppp, self.hb, self.hm)
        return Decision(h, np.full(n, self.ttt), ppp)
