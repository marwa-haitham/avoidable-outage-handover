# Avoidable-Outage-Aware Deep Reinforcement Learning for Joint Hysteresis and Time-to-Trigger Control in Ultra-Dense 5G Networks

Code, trained models and per-seed results for the paper:

> F. A. Sabir and M. H. Ali, "Avoidable-Outage-Aware Deep Reinforcement Learning for Joint Hysteresis and Time-to-Trigger Control in Ultra-Dense 5G Networks," submitted, 2026.

Corresponding author: Marwa Haitham Ali (marwa.ali2406m@coeng.uobaghdad.edu.iq), College of Engineering, University of Baghdad.

## Repository structure

| Folder | Content |
|---|---|
| `python_sim/` | Python simulator (`hosim/`), LSTM and PPO controllers (`ai/`), experiment scripts (`scripts/`), unit tests (`tests/`) and all trained models (`models/`). See `python_sim/README.md`. |
| `results_python/` | Per-seed and summary results of every experiment (Phase 0 to Phase 7), one folder per phase. |
| `matlab_stageA/` | Original MATLAB simulator and LSTM controller (Stage A) and its per-seed result CSVs. |
| `test_plan/` | Time-stamped confirmatory test plan (23 November 2026) with the SHA-256 hashes of the four frozen agents. |

## Quick start (Python 3.10+)

```bash
cd python_sim
python -m venv .venv
source .venv/bin/activate        # Windows: .venv\Scripts\activate
pip install -r requirements.txt
python -m pytest -q tests
```

The commands that reproduce each experiment are listed in `python_sim/README.md`, Section 4.
Training uses 100 iterations with one scenario seed per iteration (`--seeds-per-iter 1`).

## Mapping between the paper and the result files

| Paper | Result folder |
|---|---|
| Table III (MATLAB vs Python) | `results_python/Phase0_Port_Validation/`, `matlab_stageA/results_csv/StageA3_FinalConfirmatoryTest_PerSeed_Results.csv` |
| Fig. 2, static frontier | `results_python/Phase6_Confirmatory_Test/phase3_test_summary.csv` |
| Table IV, Fig. 3 (AI-A) | `results_python/Phase2_AI-A_LSTM/` |
| Table V, Fig. 4 (reward design) | `results_python/Phase3_PPO_Reward_Design/` |
| Tables VI–VIII, Fig. 5 (confirmatory test) | `results_python/Phase6_Confirmatory_Test/` |
| Fig. 6 (ablation) | `results_python/Phase5_Ablation/` |
| Table IX, Fig. 7 (transfer) | `results_python/Phase4_Robustness_Transfer/` |
| Fig. 8 (learned behaviour) | `results_python/Phase7_Learned_Behaviour/` |

## License

MIT License (see `LICENSE`).
