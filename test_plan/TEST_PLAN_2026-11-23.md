# Phase 6 — confirmatory test plan (written before any test-seed run)

Date: 2026-11-23T14:57Z

## Frozen agents (no changes after this point)
| SHA-256 | file |
|---|---|
| 6b5f53720292f5a18f5d6aeb20bf887c4f8ac8d362672e6a49273cf85b98e297 | models/multiseed/ppo_w0.25_s1.pt |
| 5c5221ee1b29efc41b661cf3972cb99d7082fbc75a2b48da3d046ea4d12bd5bd | models/multiseed/ppo_w0.25_s2.pt |
| fdee98b91d69f32888cf95adfe372074f8b880c37daffa18419035cedeb09d41 | models/multiseed/ppo_w0.25_s3.pt |
| 8995e86edd8013cb3be7f122cc9a9965845829e48071011648e6aaa7a8b53ca0 | models/multiseed/ppo_w0.25_s4.pt |

All 4 agents: PPO, w_out = 0.25 (avoidable outage), w_pp = 1, w_ho = 0.1, w_hof = 2,
100 iterations, training seeds 1-4, trained on seeds 10001-10085 only.

## Test seeds
601-630 (never used for training, tuning, checkpoint or agent selection).

## Comparators (same seeds, paired)
- Static A3 grid: H in {2.0, 2.5, 3.0, 3.25, 3.5, 3.75, 4.0, 4.5, 5.0, 5.5, 6.0} dB x TTT in {0.32, 0.64, 1.024, 1.28} s
  (Phase 1 rows reused; H 5.5/6.0 added now for TTT 0.64/1.024/1.28).
- Optimized Static A3 (H 3, TTT 1.024) and AI-A (LSTM, dHmax 0.75) as named baselines.

## Primary endpoint
PP_gap = ping-pong count of each agent minus the static lower envelope (lower convex hull of all
static points in the outage-PP plane) at the agent's own outage, in %. Reported as mean +- SD across
the 4 agents. Claim succeeds if all 4 agents have PP_gap < 0.

## Secondary endpoints
- Paired difference (and bootstrap 95% CI, 5000 resamples) vs the 3 static settings closest in outage:
  PP count, HO failures, outage, P05 SINR; seeds won out of 30.
- Failure gap vs the static failure envelope at the same outage.

No agent, weight or setting will be chosen or changed after the test results are seen.
