Results by phase (all CSV columns: HOperUser = handovers per UE, PPcount = ping-pongs per seed,
FailCount = handover failures per seed, Outage_pct = outage %, P05_dB = 5th-percentile SINR;
*_PerSeed.csv = one row per (arm, seed); *_summary.csv = seed means; PP_gap_pct = gap to the best
static setting at equal outage (negative = better than static)).

Phase0_Port_Validation         Python vs MATLAB baseline and mobility-profile checks
Phase1_Static_Frontier         36 static (H, TTT) settings, test seeds 601-630
Phase2_AI-A_LSTM               AI-A (LSTM) curve, paired CIs, latch diagnostic
Phase3_PPO_Reward_Design       Attempt1 (total-outage reward) / Attempt2 (avoidable-outage reward), outage decomposition
Phase4_Robustness_Transfer     8 conditions x 8 validation seeds, no retraining
Phase4b_MultiSeed_Training     4 independently trained agents (validation)
Phase5_Ablation                hysteresis-only, TTT-only, no-history-features agents
Phase6_Confirmatory_Test       PREREGISTRATION.md + final test on seeds 601-630
Phase7_Learned_Behaviour       459,344 recorded decisions (features + actions)
