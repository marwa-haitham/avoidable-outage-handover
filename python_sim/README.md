# python_sim — AI-based handover optimization in ultra-dense 5G (Python)

Python port of the Stage A MATLAB simulator, plus all AI work (LSTM AI-A, PPO agents) and
every evaluation script used in the project report and the paper.

## 1. Install (Windows, once)

```bat
cd "<package folder>\02_Code\python_sim"
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
python -m pytest -q tests        :: 6 tests must pass
```

## 2. Folder layout

| Folder | Contents |
|---|---|
| `hosim/` | Simulator. `config.py` (all parameters), `topology.py`, `mobility.py`, `channel.py` (TR 38.901 + AR(1) shadowing), `engine.py` (pure A3 reference engine + event-driven engine with policy hook), `metrics.py` (Outage / P05 / KPIs), `scenario.py` (one seed = one scenario) |
| `ai/` | `lstm_pprisk.py` (AI-A LSTM: dataset, training, prediction), `features.py` (DRL observation / action / reward), `ppo_shared.py` (parameter-shared PPO training), `rl_env.py` (Gymnasium environment) |
| `scripts/` | One script per project phase (see Section 4) |
| `tests/` | Regression tests (worked outage examples, engine equivalence) |
| `models/` | All trained models used in the report (see Section 5) |

## 3. MATLAB → Python map

| MATLAB (Stage A) | Python |
|---|---|
| `deployBaseStations.m` | `hosim.topology.deploy_base_stations` |
| `generateUserPaths.m` | `hosim.mobility.generate_user_paths` |
| `calculateSINR.m` + sinrMaster loop | `hosim.channel.compute_sinr_master` |
| `runHandoverSimulation_v4` (pureA3 branch) | `hosim.engine.run_pure_a3` |
| `runHandoverSimulation_v4` (Design A branch) | `HandoverEngine(mode="latch")` + `DesignAPolicy` |
| `computeOutagePercent.m`, `computeP05SINR.m`, `exactPercentile.m` | `hosim.metrics.*` |
| `StageA1_Generate_PPRisk_Dataset.m` / `StageA1_Train_PPRisk_LSTM.m` | `python -m ai.lstm_pprisk gen` / `train` |

Note: numpy's RNG differs from MATLAB's, so seed 601 in Python is a different realisation of the same
model. Compare Python and MATLAB by means over seeds. All Python comparisons are paired (same seeds).

## 4. Reproducing every phase

```bat
:: Phase 0 — port validation vs MATLAB CSVs (Optimized Static A3, seeds 601-630)
python scripts\validate_baseline.py --csv-dir "..\..\06_Original_MATLAB_StageA\نتائج_CSV"

:: Phase 1 — static A3 frontier (36 settings, test seeds)
python scripts\compare_arms.py --seeds 601-630 --h-grid 2.0,2.5,3.0,3.25,3.5,3.75,4.0,4.5,5.0 --ttt-grid 0.32,0.64,1.024,1.28 --outdir results\phase1
python scripts\pareto_analysis.py results\phase1\compare_PerSeed.csv

:: Phase 2 — AI-A (LSTM) in Python
python -m ai.lstm_pprisk gen   --out data\pprisk.npz            :: seeds 10001-10100 (~10 min)
python -m ai.lstm_pprisk train --data data\pprisk.npz --model models\ai_a.pt
python scripts\phase2_designA_curve.py --model models\ai_a.pt --seeds 601-630

:: Phase 3 — PPO (avoidable-outage reward); one run per weight (~50 min each)
python -m ai.ppo_shared --iters 100 --seeds-per-iter 1 --w-out 0.25 --seed 1 --out models\phase3\ppo_avoid_wout0.25.pt --no-final-eval
python scripts\phase3_eval.py --seeds 10086-10100 --models models\phase3\*.pt --outdir results\phase3
::   attempt 1 (total-outage reward) = add  --all-outage  to the training command

:: Phase 4 — robustness / transfer (no retraining)
python scripts\phase4_robustness.py --seeds 10086-10093 --out results\phase4\phase4_PerSeed.csv
python scripts\phase4_robustness.py analyse results\phase4 results\phase4\phase4_PerSeed.csv

:: Multi-seed training (seeds 2-4) and Phase 5 ablations
python -m ai.ppo_shared --iters 100 --seeds-per-iter 1 --w-out 0.25 --seed 2 --out models\multiseed\ppo_w0.25_s2.pt --no-final-eval
python -m ai.ppo_shared --iters 100 --seeds-per-iter 1 --w-out 0.25 --seed 1 --actions hyst_only --out models\ablation\ppo_hyst_only.pt --no-final-eval
python -m ai.ppo_shared --iters 100 --seeds-per-iter 1 --w-out 0.25 --seed 1 --actions ttt_only  --out models\ablation\ppo_ttt_only.pt --no-final-eval
python -m ai.ppo_shared --iters 100 --seeds-per-iter 1 --w-out 0.25 --seed 1 --drop-features 3,4,5 --out models\ablation\ppo_no_ho_history.pt --no-final-eval

:: Phase 6 — confirmatory test (4 frozen agents, seeds 601-630)
python scripts\phase3_eval.py --seeds 601-630 --models models\multiseed\ppo_w0.25_s1.pt models\multiseed\ppo_w0.25_s2.pt models\multiseed\ppo_w0.25_s3.pt models\multiseed\ppo_w0.25_s4.pt --h-grid 5.5,6.0 --ttt-grid 0.64,1.024,1.28 --outdir results\phase6 --tag test
```

`scripts\phase3_merge.py` merges evaluation runs that were split across processes.

## 5. Trained models (`models/`)

| File | What it is |
|---|---|
| `ai_a.pt` | AI-A LSTM (P_pp predictor), 85 train + 15 validation seeds; val. AUC 0.84 |
| `phase3_old/ppo_wout{0.1,0.25,0.6}.pt` | PPO attempt 1 — total-outage reward (collapsed to a static corner) |
| `phase3/ppo_avoid_wout{0.25,0.6,1.5}.pt` | PPO attempt 2 — avoidable-outage reward |
| `multiseed/ppo_w0.25_s{1..4}.pt` | **Final agents** (pre-registered, tested on seeds 601-630). s1 = phase3 w_out 0.25 agent |
| `ablation/ppo_{hyst_only,ttt_only,no_ho_history}.pt` | Ablation agents |

## 6. Seed pools

Train 10001–10085 · validation 10086–10100 · confirmatory test 601–630.
