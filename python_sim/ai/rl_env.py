"""Gymnasium environment: one UE's handover decisions as an MDP.

Users are independent in this simulator (no load coupling), so a single
user's trajectory is an exact MDP: each env step = one episode-open
decision of that user; reward = consequences until its next decision.

Works with any Gymnasium-compatible library, e.g. Stable-Baselines3:

    from stable_baselines3 import PPO
    env = HandoverDecisionEnv(seeds=range(10001, 10086))
    PPO("MlpPolicy", env, gamma=0.95).learn(200_000)

For faster training use ai/ppo_shared.py (all 100 users per rollout).
"""
from __future__ import annotations

import gymnasium as gym
import numpy as np
from gymnasium import spaces

from hosim import SimParams, make_scenario, HandoverEngine
from hosim.engine import Decision
from .features import (N_ACTIONS, N_OBS, DH_GRID, RewardWeights, decode_actions,
                       observe)


class HandoverDecisionEnv(gym.Env):
    metadata = {"render_modes": []}

    def __init__(self, seeds=range(10001, 10086), params: SimParams | None = None,
                 episode_time: float = 300.0, reward: RewardWeights | None = None,
                 use_speed: bool = False, scenario_cache: int = 4):
        super().__init__()
        self.p = params or SimParams()
        self.seeds = list(seeds)
        self.T = int(round(episode_time / self.p.time_step))
        self.rw = reward or RewardWeights()
        self.use_speed = use_speed
        self.observation_space = spaces.Box(-np.inf, np.inf, (N_OBS,), np.float32)
        self.action_space = spaces.Discrete(N_ACTIONS)
        self.engine = HandoverEngine(self.p.with_(num_users=1), mode="armed",
                                     h_open=self.p.hysteresis + DH_GRID.min())
        self._cache, self._cache_n = {}, scenario_cache

    def _scenario(self, seed):
        if seed not in self._cache:
            if len(self._cache) >= self._cache_n:
                self._cache.pop(next(iter(self._cache)))
            self._cache[seed] = make_scenario(seed, self.p)
        return self._cache[seed]

    def reset(self, *, seed=None, options=None):
        super().reset(seed=seed)
        sc = self._scenario(int(self.np_random.choice(self.seeds)))
        u = int(self.np_random.integers(sc.sinr.shape[0]))
        t0 = int(self.np_random.integers(0, sc.sinr.shape[2] - self.T + 1))
        sl = slice(t0, t0 + self.T)
        self._sinr = sc.sinr[u:u + 1, :, sl]
        self._best = self._sinr[0].max(axis=0)
        self._out = np.zeros(self.T + 1)
        self._gen = self.engine.run_iter(self._sinr, sc.fail_rand[u:u + 1, sl],
                                         sc.step_speed[u:u + 1, sl])
        self._done = False
        try:
            self._b = next(self._gen)
        except StopIteration:              # no decision in this window
            self._done = True
            return np.zeros(N_OBS, np.float32), {}
        self._t_prev = self._b.t
        return observe(self._b, self.use_speed)[0], {}

    def _reward(self, t_prev, t_now, res):
        ev = res.get("event_log")
        if ev is None:
            ev = np.concatenate(res["events"], 0) if res["events"] else np.zeros((0, 5), int)
        n_steps = ev[:, 1]
        sel = ev[(n_steps >= t_prev) & (n_steps < t_now)]
        o = sel[:, 4]
        serv = res["serving_sinr_log"][0, t_prev - 1:t_now - 1]
        bad = serv < self.rw.entry_thresh
        if self.rw.avoidable_only:
            bad &= self._best[t_prev - 1:t_now - 1] > self.rw.entry_thresh
        out_s = float(bad.sum()) * self.p.time_step
        return -(self.rw.w_ho * np.isin(o, (0, 1)).sum() + self.rw.w_pp * (o == 1).sum()
                 + self.rw.w_hof * np.isin(o, (2, 3)).sum() + self.rw.w_out * out_s)

    def step(self, action):
        if self._done:
            return np.zeros(N_OBS, np.float32), 0.0, True, False, {}
        h, ttt = decode_actions(np.array([action]), self.p.hysteresis)
        try:
            self._b = self._gen.send(Decision(h, ttt))
            r = self._reward(self._t_prev, self._b.t, self._b.live)
            self._t_prev = self._b.t
            return observe(self._b, self.use_speed)[0], float(r), False, False, {}
        except StopIteration as e:
            res = e.value
            self._done = True
            r = self._reward(self._t_prev, self.T + 1, res)
            return np.zeros(N_OBS, np.float32), float(r), True, False, {"results": res}
