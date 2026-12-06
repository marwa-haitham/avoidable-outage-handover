%STAGEA1_TUNE_DELTAHMAX  Step A1c (part 3): select and freeze DeltaH_max,
%   the ONE remaining free parameter of AI-A's control law, per
%   AI_Development_LOCKED_20261110.txt's "CONTROL LAW (CLOSED)" block
%   (SHA-256 eb56da27961ca9ed8ec43349c148442ca8fb21bcfd7f4688158f495d451
%   8123f) and Experiment_Protocol_v2.10.txt Section 4 (the safety-
%   filter/J-score/tie-break machinery this tuning step REUSES BY
%   ANALOGY, with the substitutions the lock itself specifies -- listed
%   explicitly below, not invented here).
%
% WHAT THIS SCRIPT DOES (three stages, in order):
%   (1) RUNS real simulations -- it does NOT read a pre-existing CSV,
%       unlike Stage3_Step0c (which only post-processed an already-run
%       classical grid). DeltaH_max tuning data does not exist yet: it
%       requires the FROZEN trained AI-A model (StageA1_PPRisk_LSTM_
%       Model.mat) driving the FROZEN Design A engine
%       (runHandoverSimulation_v4_AIEventDriven.m), which did not exist
%       before Step A1c parts 1-2 closed.
%   (2) Computes the same seven KPIs Stage3_Step0b computed for the
%       classical grid (HO/user, PP_pooled, Fail_pooled, RLF rate,
%       Outage%, P05), per seed, for FIVE arms: the Optimized-Static-A3
%       comparator, and DeltaH_max in {0,1,2,3} dB.
%   (3) Applies Section 4's Step 1 (safety filter) / Step 2 (J score) /
%       Step 3 (tie-break) machinery -- SAME bootstrap CI code, SAME
%       confirmed margins/alpha/THRESHOLD_RLF_COUNT/B, SAME Analysis-
%       stage RNG seed -- with the SUBSTITUTIONS AI_Development_LOCKED_
%       20261110.txt's CONTROL LAW block itself specifies, verbatim:
%         - Comparator: Optimized Static A3 (NOT Reference Classical A3
%           by name -- though Stage A0.4's own frozen result, hash
%           9c3e546c0bac2b803a4f9748d57921710c9b5eae31a6b9338b46526cfbf
%           74f57, already established Optimized Static A3 IS IDENTICAL
%           to Reference Classical A3, H=3dB/TTT=1.024s, via the
%           no-eligible-cell fallback -- so running params.pureA3=true
%           at H=3dB/TTT=1.024s on THESE seeds is not an approximation
%           of the comparator, it is the comparator, by that already-
%           frozen identity result).
%         - Candidate set: DeltaH_max in {1,2,3} dB ONLY. DeltaH_max=0
%           is run and reported but is NOT a competing candidate ("0 =
%           sanity check only") -- it is used here as a built-in
%           regression check (see Section 4 below).
%         - Safety screen (Step 1): UCB_RLF/UCB_Outage/LCB_P05 vs the
%           comparator, UNCHANGED margins/alpha/THRESHOLD_RLF_COUNT.
%           Fail%_pooled is NEVER part of this screen (Exploratory-only,
%           per the lock).
%         - Score (Step 2): SAME J = 0.5*(PP/PP_comparator) +
%           0.5*(HO/HO_comparator) form, degenerate-denominator rules
%           unchanged, comparator in place of Reference.
%         - Tie-break (Step 3): criteria (a) RLF-proxy, (b) Outage%, (c)
%           P05 CARRIED OVER UNCHANGED from Section 4; criterion (d')
%           "smallest DeltaH_max" REPLACES Section 4's (d)/(e)
%           (normalized distance to Reference / TTT / H), because every
%           candidate here shares the SAME H_base=3dB and TTT=1.024s --
%           those two criteria would be degenerate (identical for every
%           candidate) if reused literally.
%         - DeltaH_max is FROZEN by this script's winner, BEFORE Model-
%           Validation (seeds 500001-500030) is ever opened -- the
%           same no-retroactive-switching principle as Section 4.
%
% SEED-POOL WALL (B1, STILL IN FORCE): this script uses internal-
%   validation seeds 10086-10100 ONLY (n=15) -- the SAME pool the LSTM's
%   early stopping already used (Section 10/B1: "the split itself never
%   crosses into Model-Validation/Pilot/Test"). It does NOT reference
%   500001-500030, 401-425, or 601-700 anywhere, by construction. Using
%   the SAME 15 seeds the model was validated on for DeltaH_max tuning
%   is itself a researcher degree of freedom AI_Development_LOCKED_
%   20261110.txt's B1 entry explicitly pre-authorizes ("per this lock,
%   for DeltaH_max tuning") -- not an assumption made here.
%
%   *** THE ABOVE PARAGRAPH DESCRIBES ATTEMPT 1 (original, uncorrected
%   control law) AND IS KEPT VERBATIM FOR PROVENANCE. THIS RUN OF THE
%   SCRIPT USES A DIFFERENT, NEW SEED POOL -- see AMENDMENT 2026-11-12
%   block below, right before "clear; clc;", for the seed pool actually
%   in force now and why. ***
%
% REQUIRED INPUT FILES (all already FROZEN; this script reads/loads
%   them, never edits them):
%   StageA1_PPRisk_LSTM_Model.mat              SHA-256 b7d455f6db9e1da4
%     2d6e61930837d729f139d101c191ea12a16037628945e5cb (Step A1c part 2)
%   -- CORRECTION 2026-11-15: the two characters above ("2d6e...") were
%   previously mistyped as "2e6d..." in this comment (a documentation-
%   only transcription error -- this comment is never read or checked by
%   the code itself, so it had zero effect on any run or result). Caught
%   by directly re-running certutil on the live model file and cross-
%   checking against StageA1_PPRisk_LSTM_Training_CONFIRMED_20261110.txt's
%   own recorded hash (both agree with the corrected value above). The
%   model file itself was never altered; only this comment's transcription
%   of its hash was wrong.
%   runHandoverSimulation_v4_AIEventDriven.m   SHA-256 8ebe40d691c9179
%     576a303c8b330c21ef763cbbbbdbbd21f0de9d7a49df16584 (Step A1b)
%   deployBaseStations.m    SHA-256 961863d29ba3f115abb55d55302170d559
%     eaa68c300c78092e19daeead19a50c (Stage A0, unchanged)
%   generateUserPaths.m     SHA-256 2414590b12067bb491688c784fffb43776
%     2dbb340d6943bdb22c62dfcb18313b (Stage A0, unchanged)
%   calculateSINR.m         SHA-256 f4a51a18f52ca24b3327bd5ff861c4be40a
%     06e235261336462e449f670d7d8 (Stage A0, unchanged)
%   computeOutagePercent.m  SHA-256 6e767ed081a3c187b927ba0f60d7a202eb
%     1515eaf0bedfeb02ae0a523835722 (Stage A0, unchanged)
%   computeP05SINR.m        SHA-256 a6bb3a18b59747f6587cb1ca57d2c2122b
%     4c064fbd3d55c49424a5be1a5433fe (Stage A0, unchanged)
%   exactPercentile.m       SHA-256 23e798e178503a3d64c6286de7b19ebee7
%     1396716ba3dc07349c29317ae88f65 (Stage A0, unchanged)
%   All must be in the same folder as this script.
%
% OUTPUT: StageA1_DeltaHmax_PerSeed_Results.csv (one row per seed per
%   arm -- all seven KPIs, raw counts too, mirroring Stage3_Grid_
%   PerSeed_Results.csv's own format for auditability); StageA1_
%   DeltaHmax_Selection_<date>.txt (human-readable provenance record --
%   every arm's values, the DeltaH_max=0 regression check, every
%   eligible/excluded candidate's reason, the J values, the tie-break
%   trace if invoked, and the winner); StageA1_DeltaHmax_Selection_
%   Result.mat (all intermediate values, for audit).
%
% ESTIMATED RUNTIME: 5 arms x 15 seeds, but the expensive step (SINR
%   trace generation across 13 base stations, ~31,250 timesteps) is
%   done ONCE PER SEED and REUSED across all 5 arms for that seed
%   (seed-outer / arm-inner loop structure, identical in spirit to
%   Stage3_Step0b's own seed-outer/cell-inner design, and valid for the
%   same reason: the engine draws no additional randomness internally
%   beyond sinrMaster/failureRandomMaster, confirmed in that script's
%   own header). Based on Step A1c part 1's measured rate (~19.9 s/seed
%   for SINR + one engine pass, 15-seed pool), expect roughly
%   15 seeds x (~20s generation + 5 x a few seconds of engine logic)
%   ~= 10-20 minutes total -- far less than if each arm regenerated its
%   own SINR traces (5x redundant cost).
%
% =========================================================================
% AMENDMENT 2026-11-12 -- POSTERIOR CORRECTION FOR CLASS-WEIGHTED TRAINING
%   (Step A1c part 3, ATTEMPT 2. Status: PENDING SUPERVISOR CONFIRMATION --
%   see StageA1_DeltaHmax_Amendment_PosteriorCorrection_20261112.txt for
%   the full record, including explicit provenance of how this correction
%   was arrived at. Do NOT present this run's result as final/approved
%   until the supervisor has confirmed it.)
%
% TRIGGER: ATTEMPT 1 (this script, unmodified, on seeds 10086-10100) ran
%   to completion and correctly found NO ELIGIBLE DeltaH_max candidate --
%   every one of {1,2,3} dB failed Step 1's safety filter against
%   Optimized Static A3, specifically on UCB_Outage (2.159/4.079/5.759,
%   all >> Delta_Outage=0.5) and, for 2-3dB, also LCB_P05. UCB_RLF was
%   negative (improved) for every candidate. That result is NOT deleted
%   or overwritten by this amendment -- it remains the permanent,
%   unmodified record of the ORIGINAL (uncorrected) control law.
%
% ROOT-CAUSE DIAGNOSIS: the control law feeds the LSTM's raw softmax
%   score q_pp directly into H_controlled = H_base + DeltaH_max*q_pp.
%   But StageA1_Train_PPRisk_LSTM.m trained the classificationLayer with
%   'ClassWeights'=classWeights (effective-number-of-samples weighting,
%   Cui et al. 2019, https://arxiv.org/abs/1901.05555, imbalance ratio
%   ~5.89:1 PingPong:Ordinary). Training a softmax/sigmoid classifier
%   with a class-weighted cross-entropy loss is a well-documented way to
%   shift its converged output away from the TRUE posterior P(PingPong|x)
%   -- it does not stay a calibrated probability. Sources (checked to
%   exist and checked against their actual abstract/content before being
%   relied on here, not taken on faith):
%     - Elkan, C. (2001), "The Foundations of Cost-Sensitive Learning,"
%       IJCAI 2001 -- the classical result this correction is built on.
%     - Menon, A.K., Jayasumana, S., Rawat, A.S., Jain, H., Veit, A., &
%       Kumar, S. (2021), "Long-Tail Learning via Logit Adjustment,"
%       ICLR 2021, arXiv:2007.07314 -- modern restatement ("logit
%       adjustment") of the same shift.
%     - Lin, F., Dai, Y., & Liu, Y. (2026), "On Probability Estimation
%       for Unbalanced Classification," Journal of Statistical Theory
%       and Practice, 20(57), https://doi.org/10.1007/s42519-026-00572-5
%       -- confirms the same bias specifically for posterior-probability
%       estimation under class-balancing techniques including class
%       weighting (framed via logistic/sigmoid; mathematically identical
%       to the 2-class softmax case used here).
%
% CORRECTION APPLIED (independently re-derived below, not copied from any
%   single source -- see localPredictPpp for the final formula and its
%   derivation in full): the LSTM itself is NOT retrained and its weights
%   are UNCHANGED (StageA1_PPRisk_LSTM_Model.mat, same frozen hash as
%   before) -- only the POST-HOC INTERPRETATION of its output changes.
%   classWeights is now loaded directly from that same frozen .mat file
%   (not hand-typed from any external source) and used to invert the
%   training-time weighting, recovering an approximately-calibrated
%   P_pp_corrected that is what actually drives H_controlled from here on.
%
% DISCLOSED CAVEAT: the inversion is mathematically EXACT only if
%   training reached the weighted-Bayes-optimal solution (effectively
%   infinite data/capacity). With this model's actual finite training
%   pool (85 seeds) and early stopping at epoch 6/iteration 6580, the
%   corrected value is a theoretically-motivated approximate correction,
%   not a provably-exact calibrated probability. This caveat must be
%   stated alongside any reported DeltaH_max selection made under it.
%
% PROVENANCE DISCLOSURE (explicit, per this project's standing practice):
%   this correction was first proposed as a second opinion Marwa obtained
%   from ChatGPT (not yet her supervisor) before being brought here. The
%   diagnosis and the correction formula were independently re-derived
%   from first principles and checked against real, existing sources
%   (not assumed correct because an AI tool stated them) before being
%   implemented below. The two citations ChatGPT's own answer supplied
%   were independently verified to exist and to say what was claimed
%   (one of them -- the 2026 Journal of Statistical Theory and Practice
%   paper -- was initially suspected of being a fabricated DOI given its
%   unusual format, and was confirmed real only after actually fetching
%   the page). THE SUPERVISOR HAS NOT YET CONFIRMED THIS REVISION.
%
% NEW SEED POOL (seed-pool wall, B1, extended by this amendment): this
%   run uses tuningSeeds=500031-500045 (n=15), a FRESH pool never used by
%   any prior step, reserved specifically for control-law-revision
%   tuning. It deliberately does NOT reuse internal-validation seeds
%   10086-10100 (ATTEMPT 1's pool): re-evaluating a corrected control law
%   on the exact seeds whose failure motivated the correction would be a
%   validation-data-reuse/model-selection risk (Cawley, G.C. & Talbot,
%   N.L.C. (2010), "On Over-Fitting in Model Selection and Subsequent
%   Selection Bias in Performance Evaluation," JMLR 11:2079-2107 --
%   verified real). LSTM Model-Validation (500001-500030), Independent
%   Pilot (401-425), and Confirmatory Test (601-700) remain completely
%   untouched and closed, as always.
% =========================================================================
%
% =========================================================================
% AMENDMENT 2026-11-14 -- FINE-GRID REFINEMENT BELOW 1dB (ATTEMPT 3)
%   Status: PENDING SUPERVISOR CONFIRMATION (same as Attempt 2 -- neither
%   has been confirmed yet; this is now the THIRD and, by explicit prior
%   agreement below, FINAL development attempt before this question goes
%   to the supervisor regardless of outcome).
%
% TRIGGER: ATTEMPT 2 (the posterior-corrected control law above, seeds
%   500031-500045) ran to completion and improved the result substantially
%   but still found NO ELIGIBLE candidate among {1,2,3} dB:
%     1dB: UCB_RLF=2.400 (NEW violation, > Delta_RLF=1.0), UCB_Outage=0.638
%          (> 0.5), LCB_P05=-0.103 (OK)
%     2dB: UCB_RLF=-16.800 (OK), UCB_Outage=1.322 (> 0.5), LCB_P05=-0.135 (OK)
%     3dB: UCB_RLF=-45.600 (OK), UCB_Outage=1.975 (> 0.5), LCB_P05=-0.298 (OK)
%   P05 is now fully resolved for all three. Outage% is still exceeded by
%   all three, but by a much smaller margin than Attempt 1 (roughly a
%   third). RLF shows a NON-MONOTONIC pattern with DeltaH_max (0 at 0dB,
%   worse-than-baseline at 1dB, better at 2-3dB) -- this is NOT a smooth,
%   safely-interpolable trend, and is explicitly NOT resolved by this
%   amendment; it is carried forward as a known, disclosed uncertainty.
%
% DECISION (reached jointly with Marwa after an explicit discussion of
%   the tradeoff between researcher degrees of freedom -- testing more
%   candidates -- and the risk of flying blind through the unexplored,
%   non-monotonic 0-1dB region with only one data point): test a SMALL,
%   two-point grid, DeltaH_max in {0.5, 0.75} dB, rather than either a
%   single point (0.5 alone -- too little information about the RLF
%   hump) or a wider grid (e.g. adding 0.25/0.3 -- more researcher
%   degrees of freedom than this late-stage decision should carry).
%   0.5dB's own partial justification (independent of the observed
%   trend): 3GPP TS 38.331 (ETSI TS 138 331 V18.8.0, "5G; NR; Radio
%   Resource Control (RRC); Protocol specification") specifies RRC
%   measurement-event hysteresis in 0.5dB STEPS -- verified to exist and
%   to say this (fetched directly, not taken on an AI tool's word);
%   disclosed explicitly that this script's continuous control law does
%   NOT literally implement that RRC field, it only borrows its
%   conventional step size as a secondary, supporting rationale for the
%   0.5dB point ONLY.
%   -- CORRECTION 2026-11-15: an earlier draft of this comment wrote
%   "testing near 0.5-0.75dB" in a way that could be read as crediting
%   0.75dB to the 3GPP convention too. That is WRONG and is corrected
%   here: 3GPP TS 38.331's hysteresis field is enumerated in 0.5dB STEPS
%   (0, 0.5, 1.0, 1.5, ... dB), so 0.75dB is NOT one of its values and
%   must NOT be attributed to it, directly or by association. 0.75dB's
%   actual and ONLY justification is: a data-informed exploratory
%   candidate near the estimated intersection between the Outage safety
%   margin and the non-linear (non-monotonic) RLF response observed in
%   Attempt 2 -- specifically, the Attempt-2 Outage% trend across
%   {0,1,2,3}dB is roughly linear and crosses Delta_Outage=0.5 near
%   ~0.75dB by simple linear extrapolation. This is disclosed explicitly
%   as DATA-INFORMED, not independent of the prior results -- correcting
%   a separate, earlier characterization of 0.5dB itself as
%   "convention-only" (0.5dB's selection is ALSO partly data-informed,
%   via the same Outage trend, with 3GPP's step convention as additional,
%   secondary support -- 0.75dB has the data-informed rationale only,
%   with NO 3GPP support of any kind).
%
% NEW SEED POOL: tuningSeeds=500046-500060 (n=15), FRESH, never used by
%   any prior step. Does NOT reuse 500031-500045 (Attempt 2's pool, now
%   closed/historical, same re-use/model-selection-bias reasoning as
%   before, Cawley, G.C. & Talbot, N.L.C. (2010), JMLR 11:2079-2107 --
%   verified real) and does NOT touch Model-Validation (500001-500030).
%
% SELECTION RULE FOR THIS ATTEMPT (agreed explicitly, stated here so the
%   code's behavior matches what was agreed, not a silent re-interpretation):
%     1. A candidate must pass ALL THREE Step-1 safety gates (RLF, Outage,
%        P05) to be eligible -- unchanged from Attempts 1-2.
%     2. If exactly one of {0.5, 0.75} is eligible, it is the winner.
%     3. If both are eligible, the existing Step 2 (J-score) / Step 3
%        (tie-break, criterion (d') smallest DeltaH_max) machinery decides
%        -- this already prefers the smaller intervention on a near-tie,
%        so no code change was needed to satisfy this rule.
%     4. If NEITHER is eligible, this assert fires exactly as it did in
%        Attempts 1 and 2 -- but THIS TIME it is explicitly terminal: no
%        0.25/0.3/0.7 follow-up, no further margin or candidate-set
%        change. Per Marwa's own explicit prior decision, AI-A in its
%        present control-law form is rejected, and this goes to the
%        supervisor as a fully documented negative result across three
%        independent attempts.
%     5. Whichever single candidate wins (by rule 2 or 3), it is frozen
%        and is to be tested EXACTLY ONCE on LSTM Model-Validation
%        (500001-500030) afterward, with NO further modification once
%        that pool is opened -- same no-retroactive-switching principle
%        as Experiment_Protocol_v2.10.txt Section 4. This script itself
%        does NOT open that pool (enforced by the asserts below); rule 5
%        governs the manual next step after this script's winner is known.
% =========================================================================

clear; clc;

%% ---------------- Confirmed constants (SAME as Stage3_Step0c -- Section 13 items 1,4,5,14) ----------------
ALPHA               = 0.05;   % one-sided, Section 13 item 5
DELTA_RLF           = 1.0;    % events / 1000 UE-hours, Section 6
DELTA_OUTAGE        = 0.5;    % percentage points, Section 6
DELTA_P05           = 0.5;    % dB, Section 6
THRESHOLD_RLF_COUNT = 5;      % pooled events, Section 13 item 4
BOOTSTRAP_B         = 10000;  % replicates, Section 9.2

%% ---------------- AI_Development_LOCKED_20261110.txt CONTROL LAW constants ----------------
H_BASE     = 3;            % dB, Optimized Static A3 (= Reference, by Stage A0.4's own frozen identity)
TTT_LOCKED = 1.024;        % s, Optimized Static A3 (same identity)
H_MAX      = 6;            % dB, AI hysteresis ceiling (B10/B12)
WINDOW_LEN = 92;           % samples, B11 lock
TIME_STEP  = 0.032;        % s, B11 lock (native grid, no resampling)
SIM_TIME   = 1000;         % s, unchanged project baseline

% -- AMENDMENT 2026-11-14 (ATTEMPT 3): candidate set narrowed to a fine
% grid below 1dB, {0.5, 0.75}, per the AMENDMENT 2026-11-14 block above.
% Attempt 1's {1,2,3} and Attempt 2's {1,2,3} (posterior-corrected) are
% NOT touched or recomputed by this change -- both remain permanent,
% unmodified historical records.
candidateDeltaHmax = [0, 0.5, 0.75];   % dB; 0 = sanity check only, NOT a competing candidate
competingIdx       = [false, true, true]; % which entries of candidateDeltaHmax compete in Step 2/3

% -- AMENDMENT 2026-11-14: THIRD seed pool for the THIRD development
% attempt. Does NOT reuse Attempt 1's (10086-10100) or Attempt 2's
% (500031-500045) pools -- same model-selection-bias reasoning as
% Attempt 2's own amendment (Cawley & Talbot 2010) -- and does NOT touch
% Model-Validation (500001-500030).
tuningSeeds = 500046:500060;   % NEW pool: fine-grid control-law-revision tuning ONLY
numSeeds = numel(tuningSeeds);
assert(numSeeds == 15, 'StageA1_Tune_DeltaHmax:unexpectedSeedCount', ...
    'Expected 15 fine-grid tuning seeds (500046-500060), found %d.', numSeeds);
assert(isempty(intersect(tuningSeeds, 500001:500030)), ...
    'StageA1_Tune_DeltaHmax:seedPoolCollision', ...
    'tuningSeeds overlaps LSTM Model-Validation (500001-500030) -- seed-pool wall violated.');
assert(isempty(intersect(tuningSeeds, 500031:500045)), ...
    'StageA1_Tune_DeltaHmax:seedPoolCollision', ...
    'tuningSeeds overlaps Attempt 2''s pool (500031-500045) -- would reuse seeds whose observed result motivated this attempt''s candidate choice.');

%% ---------------- Outage% constants (Section 5, unchanged from Stage3_Step0b) ----------------
OUTAGE_ENTRY_THRESH = 0;      % dB
OUTAGE_EXIT_THRESH  = 1;      % dB
OUTAGE_MIN_DURATION = 1;      % s (nominal) -> minSamples computed inside computeOutagePercent.m

fprintf('StageA1_Tune_DeltaHmax -- Step A1c part 3, ATTEMPT 3 (AMENDMENT 2026-11-14: fine grid {0.5,0.75}dB, posterior-corrected control law)\n');
fprintf('STATUS: PENDING SUPERVISOR CONFIRMATION -- do not present this run''s result as final/approved.\n');
fprintf('This is the FINAL development attempt by prior agreement: if neither 0.5 nor 0.75 dB is eligible, STOP -- no further tuning.\n');
% -- Added 2026-11-15 (pure verification convenience, no scientific
% content): print the exact configuration signature so a quick visual
% check of the console/diary output at startup confirms this is really
% the Attempt-3 run (candidates=[0 0.5 0.75], tuningSeeds=500046-500060)
% and not a stale or mismatched copy of the script.
fprintf('candidates DeltaH_max=%s\n', mat2str(candidateDeltaHmax));
fprintf('tuningSeeds=%d-%d (n=%d)\n', tuningSeeds(1), tuningSeeds(end), numSeeds);
fprintf('Confirmed constants: Delta_RLF=%.1f, Delta_Outage=%.1f, Delta_P05=%.1f, alpha=%.2f, THRESHOLD_RLF_COUNT=%d, B=%d\n', ...
    DELTA_RLF, DELTA_OUTAGE, DELTA_P05, ALPHA, THRESHOLD_RLF_COUNT, BOOTSTRAP_B);
fprintf('Control law: H_base=%.1fdB, H_max=%.1fdB, TTT=%.3fs, WINDOW_LEN=%d, candidates DeltaH_max=%s\n\n', ...
    H_BASE, H_MAX, TTT_LOCKED, WINDOW_LEN, mat2str(candidateDeltaHmax));

%% ---------------- Load the FROZEN trained AI-A model (Step A1c part 2) ----------------
modelFile = 'StageA1_PPRisk_LSTM_Model.mat';
assert(exist(modelFile, 'file') == 2, 'StageA1_Tune_DeltaHmax:missingModel', ...
    'Cannot find %s in the current folder.', modelFile);
% -- AMENDMENT 2026-11-12: also load classWeights (saved by
% StageA1_Train_PPRisk_LSTM.m alongside net/CLASS_NAMES into this SAME
% frozen file -- NOT a new file, NOT a retrain). classWeights is indexed
% in the SAME order as CLASS_NAMES, confirmed by that script's own
% save() call and its countcats(Ytrain)/CLASS_NAMES alignment. Needed
% below to invert the class-weighted-training distortion of the raw
% softmax score -- see AMENDMENT block above.
loaded = load(modelFile, 'net', 'CLASS_NAMES', 'classWeights');
net = loaded.net;
CLASS_NAMES = loaded.CLASS_NAMES;
classWeights = loaded.classWeights;
ppIdx = find(strcmp(CLASS_NAMES, 'PingPong'), 1);
ordIdx = find(strcmp(CLASS_NAMES, 'Ordinary'), 1);
assert(~isempty(ppIdx), 'StageA1_Tune_DeltaHmax:noPingPongClass', ...
    'CLASS_NAMES=%s has no ''PingPong'' entry.', strjoin(CLASS_NAMES, ','));
assert(~isempty(ordIdx), 'StageA1_Tune_DeltaHmax:noOrdinaryClass', ...
    'CLASS_NAMES=%s has no ''Ordinary'' entry.', strjoin(CLASS_NAMES, ','));
assert(numel(classWeights) == numel(CLASS_NAMES), ...
    'StageA1_Tune_DeltaHmax:classWeightsSizeMismatch', ...
    'classWeights has %d entries but CLASS_NAMES has %d.', numel(classWeights), numel(CLASS_NAMES));
fprintf('Loaded %s. CLASS_NAMES=%s (PingPong is column %d, Ordinary is column %d of predict()''s score matrix).\n', ...
    modelFile, strjoin(CLASS_NAMES, ','), ppIdx, ordIdx);
fprintf('Training-time class weights (read from the SAME frozen model file, not hardcoded): w_%s=%.4f, w_%s=%.4f\n\n', ...
    CLASS_NAMES{ordIdx}, classWeights(ordIdx), CLASS_NAMES{ppIdx}, classWeights(ppIdx));

% aiPredictFcn: Ppp = f(sWin, cWin), sWin/cWin 1xWINDOW_LEN row vectors,
% per runHandoverSimulation_v4_AIEventDriven.m's documented signature.
% Wrapped in a 1x1 cell before predict() -- the SAME container shape
% (Nx1 cell) StageA1_Train_PPRisk_LSTM.m fed the network during training
% and its own classify(net,Xval) evaluation, so this reuses the trained
% interface exactly rather than relying on predict()'s behavior for a
% bare non-cell numeric array, which was never exercised or verified
% during training.
% -- AMENDMENT 2026-11-12: localPredictPpp now returns a CORRECTED
% posterior (inverting the class-weighted-training distortion), not the
% raw softmax score directly -- see AMENDMENT block above and the
% function's own header for the formula, its derivation, and sources.
aiPredictFcn = @(sWin, cWin) localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin);

%% ---------------- Fixed physical/topology/radio parameters ----------------
% IDENTICAL to StageA1_Generate_PPRisk_Dataset.m's basePhysParams (itself
% identical to Stage3_Step0b's) -- reused, not re-derived.
numUsers      = 100;
numMacroCells = 3;
numSmallCells = 10;
totalBS       = numMacroCells + numSmallCells;

basePhysParams = struct();
basePhysParams.gridSize      = 500;
basePhysParams.numMacroCells = numMacroCells;
basePhysParams.numSmallCells = numSmallCells;
basePhysParams.totalBS       = totalBS;
basePhysParams.numUsers      = numUsers;

basePhysParams.macroPower = 46;
basePhysParams.smallPower = 30;

basePhysParams.carrierFreqGHz = 3.5;
basePhysParams.bandwidth      = 10e6;
basePhysParams.noiseFigure    = 9;
basePhysParams.noiseDensity   = -174;
basePhysParams.ueHeight       = 1.5;

basePhysParams.macroHeight = 25;
basePhysParams.smallHeight = 10;

basePhysParams.shadowingStdMacro   = 6;
basePhysParams.shadowingStdSmall   = 7.82;
basePhysParams.decorrDistanceMacro = 50;
basePhysParams.decorrDistanceSmall = 13;

basePhysParams.simulationTime = SIM_TIME;
basePhysParams.timeStep       = TIME_STEP;
basePhysParams.numSteps       = round(basePhysParams.simulationTime / basePhysParams.timeStep);

basePhysParams.minTimeBetweenHO   = 2;
basePhysParams.sinrThreshold      = -4;
basePhysParams.randomFailureRate  = 0.01;
basePhysParams.failurePenalty     = 3;
basePhysParams.pingPongPenalty    = 3;
basePhysParams.pingPongTimeWindow = 5;
basePhysParams.a3Offset           = 3;

activeUEhours = numUsers * SIM_TIME / 3600;   % per arm, per seed (Section 5/6.1)

% NOTE ON THE ANALYSIS-STAGE RNG SEED (Section 9.2, item 14): it is
% deliberately NOT fixed here, before the simulation loop below --
% doing so would be POINTLESS and WRONG, because the simulation loop
% itself calls rng(seed,'twister') once per internal-validation seed
% (Section 2's own reproducibility requirement, needed for the SINR/
% mobility/failure draws), which would immediately clobber any seed set
% here. The correct point to fix rng(20261002,'twister') is immediately
% BEFORE the bootstrap-consuming Step 1/2 loop, AFTER all simulation is
% done -- see below, right before that loop starts. This ordering
% subtlety is exactly the kind of thing this project's standing practice
% exists to catch rather than silently get wrong (an earlier draft of
% this script did fix it here, before the simulation loop; caught and
% corrected during authoring, not after a run, so no tainted result was
% ever produced from the mistake).

%% ---------------- Per-seed, per-arm simulation (seed-outer, arm-inner) ----------------
numArms = numel(candidateDeltaHmax) + 1;   % +1 for the comparator (index 1)
armLabels = cell(numArms, 1);
armLabels{1} = 'OptimizedStaticA3_Comparator';
for k = 1:numel(candidateDeltaHmax)
    if candidateDeltaHmax(k) == 0
        armLabels{k+1} = 'DeltaHmax_0_SanityCheck';
    else
        % NOTE: %d would misformat a non-integer DeltaH_max (e.g. 0.5) --
        % MATLAB's sprintf silently switches %d to scientific notation for
        % non-integer arguments. Caught before running (not after), per
        % this project's standing practice. %.2f is correct for both
        % integer-valued (1,2,3 -> "1.00") and fractional (0.5 -> "0.50")
        % candidates.
        armLabels{k+1} = sprintf('DeltaHmax_%.2f', candidateDeltaHmax(k));
    end
end

HOperUser_arm   = nan(numArms, numSeeds);
PPcount_arm     = nan(numArms, numSeeds);
HOcount_arm     = nan(numArms, numSeeds);
FailCount_arm   = nan(numArms, numSeeds);
RLF_arm         = nan(numArms, numSeeds);
Outage_arm      = nan(numArms, numSeeds);
P05_arm         = nan(numArms, numSeeds);

% -- ROBUSTNESS ADDITION 2026-11-14 (engineering/execution feature ONLY --
% does NOT change any seed, margin, formula, or scientific result; added
% after a real interruption (laptop power loss) during a ~2-hour run):
% if a checkpoint from a previous, interrupted run of THIS EXACT
% configuration (same tuningSeeds, same candidateDeltaHmax) exists,
% resume from the next unfinished seed instead of restarting from seed 1.
% The checkpoint is validated against this run's own configuration before
% being trusted -- a mismatch (e.g. a leftover checkpoint from a
% different seed pool) is treated as unusable and ignored, never silently
% misapplied.
checkpointFile = 'StageA1_DeltaHmax_Checkpoint_Attempt3_FineGrid.mat';
startSi = 1;
if exist(checkpointFile, 'file') == 2
    fprintf('Found checkpoint file %s -- checking whether it matches this run''s configuration...\n', checkpointFile);
    ckpt = load(checkpointFile);
    if isequal(ckpt.tuningSeeds, tuningSeeds) && isequal(ckpt.candidateDeltaHmax, candidateDeltaHmax)
        HOperUser_arm = ckpt.HOperUser_arm;
        PPcount_arm   = ckpt.PPcount_arm;
        HOcount_arm   = ckpt.HOcount_arm;
        FailCount_arm = ckpt.FailCount_arm;
        RLF_arm       = ckpt.RLF_arm;
        Outage_arm    = ckpt.Outage_arm;
        P05_arm       = ckpt.P05_arm;
        startSi = ckpt.lastCompletedSi + 1;
        fprintf('Checkpoint MATCHES this configuration -- resuming at seed index %d (seed %d) of %d.\n', ...
            startSi, tuningSeeds(min(startSi,numSeeds)), numSeeds);
        fprintf('(Seeds 1-%d were already completed in a previous run and are NOT recomputed.)\n\n', ckpt.lastCompletedSi);
    else
        fprintf(['Checkpoint found but does NOT match this run''s tuningSeeds/candidateDeltaHmax -- ' ...
            'ignoring it and starting this run from seed 1 (the stale checkpoint is left on disk; ' ...
            'delete %s by hand if you want it gone).\n\n'], checkpointFile);
    end
end

tAll = tic;
for si = startSi:numSeeds
    seed = tuningSeeds(si);
    rng(seed, 'twister');
    [bsPositions, bsTypes] = deployBaseStations(basePhysParams);
    trajectories = generateUserPaths(basePhysParams);

    sinrMaster = zeros(numUsers, totalBS, basePhysParams.numSteps);
    shadowState = [];
    prevUserPositions = [];
    for t = 1:basePhysParams.numSteps
        userPositions = squeeze(trajectories(:, t, :));
        if t == 1
            stepDistance = zeros(numUsers, 1);
        else
            stepDistance = sqrt(sum((userPositions - prevUserPositions).^2, 2));
        end
        [sinrMaster(:, :, t), shadowState] = calculateSINR(userPositions, bsPositions, bsTypes, basePhysParams, shadowState, stepDistance);
        prevUserPositions = userPositions;
    end
    failureRandomMaster = rand(numUsers, basePhysParams.numSteps);

    % ---- Arm 1: Optimized Static A3 comparator (pureA3=true, H=3dB, TTT=1.024s) ----
    paramsComp = basePhysParams;
    paramsComp.pureA3     = true;
    paramsComp.hysteresis = H_BASE;
    paramsComp.tttDuration = TTT_LOCKED;
    resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
    [HOperUser_arm(1,si), PPcount_arm(1,si), HOcount_arm(1,si), FailCount_arm(1,si), ...
        RLF_arm(1,si), Outage_arm(1,si), P05_arm(1,si)] = localComputeKPIs( ...
        resultsComp, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, activeUEhours);

    % ---- Arms 2..numArms: Design A, DeltaH_max in candidateDeltaHmax ----
    for k = 1:numel(candidateDeltaHmax)
        paramsAI = basePhysParams;
        paramsAI.hysteresis     = H_BASE;
        paramsAI.tttDuration    = TTT_LOCKED;
        paramsAI.backboneMode   = 'pureStatic';
        paramsAI.aiMode         = 'ppOnly';
        paramsAI.aiPredictFcn   = aiPredictFcn;
        paramsAI.aiWindowLen    = WINDOW_LEN;
        paramsAI.deltaHmax      = candidateDeltaHmax(k);
        paramsAI.aiHystMax      = H_MAX;
        paramsAI.logEpisodes    = false;  % not needed for KPI aggregation here; avoids unnecessary array growth

        resultsAI = runHandoverSimulation_v4_AIEventDriven(paramsAI, sinrMaster, failureRandomMaster);
        armRow = k + 1;
        [HOperUser_arm(armRow,si), PPcount_arm(armRow,si), HOcount_arm(armRow,si), FailCount_arm(armRow,si), ...
            RLF_arm(armRow,si), Outage_arm(armRow,si), P05_arm(armRow,si)] = localComputeKPIs( ...
            resultsAI, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, activeUEhours);
    end

    clear sinrMaster trajectories failureRandomMaster bsPositions bsTypes resultsComp resultsAI;
    fprintf('  seed %5d (%d/%d) done.\n', seed, si, numSeeds);

    % -- ROBUSTNESS ADDITION 2026-11-14: checkpoint after every seed, so
    % an interruption (power loss, crash) loses at most the seed in
    % progress, not the whole run. Pure execution-safety; no scientific
    % content here.
    lastCompletedSi = si; %#ok<NASGU>
    save(checkpointFile, 'HOperUser_arm', 'PPcount_arm', 'HOcount_arm', 'FailCount_arm', ...
        'RLF_arm', 'Outage_arm', 'P05_arm', 'lastCompletedSi', 'tuningSeeds', 'candidateDeltaHmax');
end
totalElapsed = toc(tAll);
fprintf('\nAll %d seeds x %d arms complete in %.1f s (%.2f min).\n\n', numSeeds, numArms, totalElapsed, totalElapsed/60);

% -- ROBUSTNESS ADDITION 2026-11-14: the full seed loop finished cleanly,
% so the checkpoint is no longer needed -- remove it rather than leaving
% a stale file that could be mistakenly resumed from on some future run.
if exist(checkpointFile, 'file') == 2
    delete(checkpointFile);
    fprintf('Checkpoint file %s deleted (run completed; no longer needed).\n\n', checkpointFile);
end

%% ---------------- Regression/sanity check: DeltaH_max=0 MUST equal the comparator ----------------
% Per the control law, frozenHyst = max(min(Hbase+0*Ppp,Hmax),Hbase) = Hbase
% ALWAYS at DeltaH_max=0, regardless of Ppp -- so the AI-adjusted condition
% is identical to backboneCondition at every check, for every episode. This
% is not an approximation: it is an exact algebraic consequence of the
% control law at DeltaH_max=0, so the two arms' raw counts are expected to
% match EXACTLY (same sinrMaster/failureRandomMaster per seed, same engine,
% same effective threshold). A mismatch here would indicate an engine or
% script defect and is surfaced loudly, not silently absorbed, but does
% NOT abort the run (DeltaH_max in {0.5,0.75} is unaffected either way).
sanityRow = find(candidateDeltaHmax == 0) + 1;
mismatchSeeds = tuningSeeds( ...
    HOcount_arm(sanityRow,:) ~= HOcount_arm(1,:) | ...
    PPcount_arm(sanityRow,:) ~= PPcount_arm(1,:) | ...
    FailCount_arm(sanityRow,:) ~= FailCount_arm(1,:));
if isempty(mismatchSeeds)
    fprintf('REGRESSION CHECK PASSED: DeltaH_max=0 arm''s HOcount/PPcount/FailCount match the\n');
    fprintf('Optimized-Static-A3 comparator EXACTLY on all %d seeds, as the control law requires.\n\n', numSeeds);
else
    warning('StageA1_Tune_DeltaHmax:sanityCheckMismatch', ...
        ['DeltaH_max=0 arm does NOT exactly match the comparator on seed(s): %s. ' ...
         'Per the control law this should be algebraically impossible -- investigate ' ...
         'the engine/script before trusting DeltaH_max in {0.5,0.75}''s results.'], mat2str(mismatchSeeds));
end

%% ---------------- Comparator pooled/mean KPIs (for J''s denominators) ----------------
PP_comp_pooled = 100 * sum(PPcount_arm(1,:)) / sum(HOcount_arm(1,:));
HO_comp_mean   = mean(HOperUser_arm(1,:));

%% ---------------- Per-candidate pooled/mean KPIs (for PP_max_grid/HO_max_grid fallback, Step2) ----------------
PPpooledCand = nan(1, numel(candidateDeltaHmax));
HOmeanCand   = nan(1, numel(candidateDeltaHmax));
for k = 1:numel(candidateDeltaHmax)
    armRow = k + 1;
    PPpooledCand(k) = 100 * sum(PPcount_arm(armRow,:)) / sum(HOcount_arm(armRow,:));
    HOmeanCand(k)   = mean(HOperUser_arm(armRow,:));
end
% IMPLEMENTATION DECISION (disclosed, not a protocol requirement): the
% PP_max_grid/HO_max_grid fallback denominators (Section 4 Step 2, used
% only if PP_comp_pooled/HO_comp_mean are degenerately zero) are taken
% over the COMPETING candidates {0.5,0.75} only, excluding the DeltaH_max=0
% sanity-check row, consistent with 0 never being a competing candidate
% anywhere else in this script.
PP_max_grid = max(PPpooledCand(competingIdx));
HO_max_grid = max(HOmeanCand(competingIdx));

%% ---------------- Fix the analysis-stage RNG seed ONCE, HERE (Section 9.2, item 14) ----------------
% Set immediately before the FIRST bootstrap draw and never reset again
% below -- all 2*numel(candidateDeltaHmax) bootstrap calls in the loop
% that follows (RLF, Outage, P05 for each of the 2 competing candidates,
% plus the sanity-check candidate=0 if it reaches this point) draw from
% this single continuously-advancing stream, same documented choice as
% Stage3_Step0c_OptimizedStatic_Selection.m's bootstrapMeanDiff.
rng(20261002, 'twister');
fprintf('Analysis-stage RNG seed fixed: rng(20261002,''twister''), set once, HERE, after all\n');
fprintf('simulation is done and before the first bootstrap draw (Section 9.2, item 14).\n\n');

%% ---------------- Per-candidate evaluation: Step 1 (safety filter) + Step 2 (J) ----------------
results = struct([]);
for k = 1:numel(candidateDeltaHmax)
    armRow = k + 1;
    res = struct();
    res.deltaHmax = candidateDeltaHmax(k);
    res.isCompeting = competingIdx(k);

    % ---- RLF: Section 6.2 rare-event gate, then bootstrap if conditions hold ----
    d_RLF = RLF_arm(armRow,:) - RLF_arm(1,:);
    N_pooled_RLF = sum(FailCount_arm(armRow,:)) + sum(FailCount_arm(1,:));
    SD_RLF = std(d_RLF);
    K_contrast_RLF = sum(d_RLF ~= 0);
    res.N_pooled_RLF = N_pooled_RLF;
    res.SD_RLF = SD_RLF;
    res.K_contrast_RLF = K_contrast_RLF;

    if SD_RLF > 0 && N_pooled_RLF >= THRESHOLD_RLF_COUNT
        res.RLF_inconclusive = false;
        bootMeans = localBootstrapMeanDiff(d_RLF, BOOTSTRAP_B);
        res.UCB_RLF = exactPercentile(bootMeans, 100 * (1 - ALPHA));
    else
        res.RLF_inconclusive = true;
        res.UCB_RLF = NaN;
    end

    % ---- Outage%: plain paired bootstrap ----
    d_Outage = Outage_arm(armRow,:) - Outage_arm(1,:);
    bootMeans = localBootstrapMeanDiff(d_Outage, BOOTSTRAP_B);
    res.UCB_Outage = exactPercentile(bootMeans, 100 * (1 - ALPHA));

    % ---- P05 (dB): plain paired bootstrap, LOWER confidence bound ----
    d_P05 = P05_arm(armRow,:) - P05_arm(1,:);
    bootMeans = localBootstrapMeanDiff(d_P05, BOOTSTRAP_B);
    res.LCB_P05 = exactPercentile(bootMeans, 100 * ALPHA);

    % ---- Step 1 eligibility decision (Fail%_pooled NEVER checked here -- Exploratory-only) ----
    reasons = {};
    if res.RLF_inconclusive
        reasons{end+1} = 'RLF gate inconclusive (SD(d)=0 or N_pooled_RLF<THRESHOLD_RLF_COUNT)'; %#ok<AGROW>
    elseif res.UCB_RLF > DELTA_RLF
        reasons{end+1} = sprintf('UCB_RLF=%.3f > Delta_RLF=%.1f', res.UCB_RLF, DELTA_RLF); %#ok<AGROW>
    end
    if res.UCB_Outage > DELTA_OUTAGE
        reasons{end+1} = sprintf('UCB_Outage=%.3f > Delta_Outage=%.1f', res.UCB_Outage, DELTA_OUTAGE); %#ok<AGROW>
    end
    if res.LCB_P05 < -DELTA_P05
        reasons{end+1} = sprintf('LCB_P05=%.3f < -Delta_P05=%.1f', res.LCB_P05, -DELTA_P05); %#ok<AGROW>
    end
    res.eligible = isempty(reasons);
    res.exclusionReasons = strjoin(reasons, '; ');

    % ---- Step 2: selection score J ----
    PP_cell = PPpooledCand(k);
    HO_cell = HOmeanCand(k);

    if PP_comp_pooled > 0
        ppTerm = PP_cell / PP_comp_pooled;
    elseif PP_max_grid > 0
        ppTerm = PP_cell / PP_max_grid;
    else
        ppTerm = 0;
    end
    if HO_comp_mean > 0
        hoTerm = HO_cell / HO_comp_mean;
    elseif HO_max_grid > 0
        hoTerm = HO_cell / HO_max_grid;
    else
        hoTerm = 0;
        warning('StageA1_Tune_DeltaHmax:sanityCheckFailure', ...
            'HO_comparator=0 AND HO_max_grid=0 -- no arm produced a single handover. Investigate before trusting this run.');
    end
    res.J = 0.5 * ppTerm + 0.5 * hoTerm;
    res.PP_pooled = PP_cell;
    res.HO_mean = HO_cell;
    res.Outage_mean = mean(Outage_arm(armRow,:));
    res.RLF_mean = mean(RLF_arm(armRow,:));
    res.P05_mean = mean(P05_arm(armRow,:));

    if isempty(results)
        results = res;
    else
        results(k) = res; %#ok<AGROW>
    end

    fprintf('DeltaH_max=%.2fdB%s: %s  J=%.4f  UCB_RLF=%s  UCB_Outage=%.3f  LCB_P05=%.3f\n', ...
        res.deltaHmax, localTernaryStr(~res.isCompeting, ' (sanity check, not competing)', ''), ...
        localTernaryStr(res.eligible, 'ELIGIBLE', ['EXCLUDED (' res.exclusionReasons ')']), ...
        res.J, localTernaryNumStr(res.RLF_inconclusive, res.UCB_RLF), res.UCB_Outage, res.LCB_P05);
end

%% ---------------- Step 2: find J_min among ELIGIBLE, COMPETING candidates only ----------------
competingResultsIdx = find([results.isCompeting]);
eligibleIdx = competingResultsIdx([results(competingResultsIdx).eligible]);
assert(~isempty(eligibleIdx), 'StageA1_Tune_DeltaHmax:noEligibleCandidate', ...
    ['NO ELIGIBLE DeltaH_max CANDIDATE among {0.5,0.75}: every competing candidate failed the ' ...
     'Step 1 safety filter against Optimized Static A3. This is ATTEMPT 3 (AMENDMENT 2026-11-14), ' ...
     'and per Marwa''s own explicit prior decision this is THE FINAL development attempt: no ' ...
     '0.25/0.3/0.7 follow-up, no further margin or candidate-set change. AI-A is rejected in its ' ...
     'present control-law form. STOP here and report this outcome in full, across all THREE ' ...
     'attempts (every candidate''s exclusion reason, printed above, plus Attempts 1-2''s already- ' ...
     'documented results), to the supervisor -- this is a genuine open question requiring a ' ...
     'supervisor decision, not something to resolve by silently picking a default or trying a ' ...
     'fourth variant.']);

Jvals = [results(eligibleIdx).J];
[J_min, relIdx] = min(Jvals);
bestIdxAtMin = eligibleIdx(relIdx); %#ok<NASGU>

%% ---------------- Step 3: tie-break among J_cell <= J_min + 0.01 ----------------
candidateMask = Jvals <= (J_min + 0.01);
candidateIdx = eligibleIdx(candidateMask);

tieBreakTrace = {};
if numel(candidateIdx) == 1
    winnerIdx = candidateIdx(1);
    tieBreakTrace{end+1} = sprintf('Single candidate at J_min=%.4f -- no tie-break needed.', J_min); %#ok<AGROW>
else
    tieBreakTrace{end+1} = sprintf('%d candidates within J_min+0.01 (J_min=%.4f) -- applying tie-break (a)-(d'').', ...
        numel(candidateIdx), J_min); %#ok<AGROW>
    cand = results(candidateIdx);
    % sort by (a) RLF_mean asc, (b) Outage_mean asc, (c) P05_mean desc (best=highest dB),
    % (d') smallest DeltaH_max -- REPLACES Section 4's (d)/(e), which would
    % be degenerate here (every candidate shares H_base=3dB, TTT=1.024s).
    sortKeys = [ [cand.RLF_mean]', [cand.Outage_mean]', -[cand.P05_mean]', [cand.deltaHmax]' ];
    [~, order] = sortrows(sortKeys);
    candidateIdx = candidateIdx(order);
    winnerIdx = candidateIdx(1);
    for kk = 1:numel(candidateIdx)
        ck = results(candidateIdx(kk));
        tieBreakTrace{end+1} = sprintf('  #%d: DeltaH_max=%.2fdB RLF=%.2f Outage=%.2f%% P05=%.2fdB', ...
            kk, ck.deltaHmax, ck.RLF_mean, ck.Outage_mean, ck.P05_mean); %#ok<AGROW>
    end
end

winner = results(winnerIdx);
fprintf('\n=== WINNER: DeltaH_max = %.2f dB (J=%.4f) ===\n', winner.deltaHmax, winner.J);

%% ---------------- Write the human-readable provenance record ----------------
dateStr = datestr(now, 'yyyymmdd');
outTxtName = sprintf('StageA1_DeltaHmax_Selection_Attempt3_FineGrid_%s.txt', dateStr);
fid = fopen(outTxtName, 'w');
fprintf(fid, 'STAGE A1c PART 3, ATTEMPT 3 -- DeltaH_max SELECTION RECORD, FINE GRID {0.5,0.75}dB, POSTERIOR-CORRECTED CONTROL LAW\n');
fprintf(fid, '(AMENDMENT 2026-11-14 to AI_Development_LOCKED_20261110.txt CONTROL LAW -- see the companion amendment file)\n');
fprintf(fid, 'Generated: %s\n', datestr(now));
fprintf(fid, 'Fine-grid tuning seeds (AMENDMENT 2026-11-14, NOT internal-validation/B1, NOT Attempt 2''s 500031-500045): %d-%d (n=%d)\n', tuningSeeds(1), tuningSeeds(end), numSeeds);
fprintf(fid, 'STATUS: PENDING SUPERVISOR CONFIRMATION -- this is a proposed revision, not an approved final result.\n');
fprintf(fid, 'THIS IS THE FINAL development attempt by prior agreement -- see StageA1_DeltaHmax_Amendment_PosteriorCorrection_20261112.txt for the full amendment record (both the 2026-11-12 and 2026-11-14 blocks).\n');
fprintf(fid, 'Comparator: Optimized Static A3 (= Reference Classical A3 by Stage A0.4''s frozen identity, hash 9c3e546c0bac2b803a4f9748d57921710c9b5eae31a6b9338b46526cfbf74f57), H=%.1fdB, TTT=%.3fs\n', H_BASE, TTT_LOCKED);
fprintf(fid, 'Constants: Delta_RLF=%.1f, Delta_Outage=%.1f, Delta_P05=%.1f, alpha=%.2f, THRESHOLD_RLF_COUNT=%d, B=%d, RNG seed=rng(20261002,''twister'')\n\n', ...
    DELTA_RLF, DELTA_OUTAGE, DELTA_P05, ALPHA, THRESHOLD_RLF_COUNT, BOOTSTRAP_B);

fprintf(fid, 'COMPARATOR POOLED KPIs: PP_comp_pooled=%.4f%%  HO_comp_mean=%.4f/user\n\n', PP_comp_pooled, HO_comp_mean);

fprintf(fid, 'DeltaH_max=0 REGRESSION CHECK (sanity check only, NOT a competing candidate):\n');
if isempty(mismatchSeeds)
    fprintf(fid, '  PASSED -- exact match to comparator on all %d seeds, as the control law requires.\n\n', numSeeds);
else
    fprintf(fid, '  MISMATCH on seed(s): %s -- see console warning; investigate before trusting results below.\n\n', mat2str(mismatchSeeds));
end

fprintf(fid, 'PER-CANDIDATE RESULTS ({0.5,0.75} dB; 0 dB shown above only):\n');
for i = 1:numel(results)
    if ~results(i).isCompeting
        continue;
    end
    res = results(i);
    if res.eligible
        statusStr = sprintf('ELIGIBLE, J=%.4f', res.J);
    else
        statusStr = sprintf('EXCLUDED (%s)', res.exclusionReasons);
    end
    fprintf(fid, '  DeltaH_max=%.2fdB: %s | UCB_RLF=%s UCB_Outage=%.3f LCB_P05=%.3f | RLF_mean=%.2f Outage_mean=%.2f P05_mean=%.2f | N_pooled_RLF=%d K_contrast_RLF=%d\n', ...
        res.deltaHmax, statusStr, localTernaryNumStr(res.RLF_inconclusive, res.UCB_RLF), res.UCB_Outage, res.LCB_P05, ...
        res.RLF_mean, res.Outage_mean, res.P05_mean, res.N_pooled_RLF, res.K_contrast_RLF);
end

fprintf(fid, '\nSTEP 2: J_min = %.4f (among %d eligible competing candidates)\n', J_min, numel(eligibleIdx));
fprintf(fid, '\nSTEP 3: TIE-BREAK TRACE:\n');
for i = 1:numel(tieBreakTrace)
    fprintf(fid, '%s\n', tieBreakTrace{i});
end

fprintf(fid, '\nWINNER: DeltaH_max = %.2f dB (J=%.4f)\n', winner.deltaHmax, winner.J);
fclose(fid);
fprintf('\nSaved: %s\n', outTxtName);

%% ---------------- Save machine-readable per-seed table + full .mat ----------------
rows = numArms * numSeeds;
Armcol = cell(rows,1); Seedcol = nan(rows,1);
HOcol = nan(rows,1); PPcol = nan(rows,1); Failcol = nan(rows,1);
RLFcol = nan(rows,1); Outagecol = nan(rows,1); P05col = nan(rows,1);
HOcountcol = nan(rows,1); PPcountcol = nan(rows,1); FailCountcol = nan(rows,1);

r = 0;
for a = 1:numArms
    for si = 1:numSeeds
        r = r + 1;
        Armcol{r} = armLabels{a};
        Seedcol(r) = tuningSeeds(si);
        HOcol(r) = HOperUser_arm(a,si);
        if HOcount_arm(a,si) > 0
            PPcol(r) = 100 * PPcount_arm(a,si) / HOcount_arm(a,si);
        end
        totalAttempts = HOcount_arm(a,si) + FailCount_arm(a,si);
        if totalAttempts > 0
            Failcol(r) = 100 * FailCount_arm(a,si) / totalAttempts;
        end
        RLFcol(r) = RLF_arm(a,si);
        Outagecol(r) = Outage_arm(a,si);
        P05col(r) = P05_arm(a,si);
        HOcountcol(r) = HOcount_arm(a,si);
        PPcountcol(r) = PPcount_arm(a,si);
        FailCountcol(r) = FailCount_arm(a,si);
    end
end

perSeedTable = table(Armcol, Seedcol, HOcol, PPcol, Failcol, RLFcol, Outagecol, P05col, ...
    HOcountcol, PPcountcol, FailCountcol, ...
    'VariableNames', {'Arm','Seed','HOperUser','PPrate_pct','FailRate_pct', ...
                       'RLFrate_per1000UEh','Outage_pct','P05_dB', ...
                       'HOcount','PPcount','FailCount'});

writetable(perSeedTable, 'StageA1_DeltaHmax_PerSeed_Results_Attempt3_FineGrid.csv');
fprintf('Saved: StageA1_DeltaHmax_PerSeed_Results_Attempt3_FineGrid.csv\n');

save('StageA1_DeltaHmax_Selection_Result_Attempt3_FineGrid.mat', 'results', 'winner', 'J_min', 'eligibleIdx', ...
    'candidateIdx', 'tieBreakTrace', 'mismatchSeeds', 'PP_comp_pooled', 'HO_comp_mean', ...
    'DELTA_RLF', 'DELTA_OUTAGE', 'DELTA_P05', 'ALPHA', 'THRESHOLD_RLF_COUNT', 'BOOTSTRAP_B', ...
    'tuningSeeds', 'candidateDeltaHmax', 'totalElapsed');
fprintf('Saved: StageA1_DeltaHmax_Selection_Result_Attempt3_FineGrid.mat\n');

fprintf('\nStep A1c part 3, ATTEMPT 3 (fine grid, posterior-corrected) complete. Proposed DeltaH_max = %.2f dB\n', winner.deltaHmax);
fprintf('*** STATUS: PENDING SUPERVISOR CONFIRMATION -- this is NOT yet frozen. ***\n');
fprintf('Do not open Model-Validation (500001-500030) until the supervisor confirms this\n');
fprintf('amendment and this selection, and the Amendment document is hashed/anchored\n');
fprintf('alongside %s (no-retroactive-switching principle, same as Section 4).\n', outTxtName);


%% ================= Local helper functions =================
function Ppp = localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin)
%LOCALPREDICTPPP  Ppp = f(sWin, cWin) per runHandoverSimulation_v4_
%   AIEventDriven.m's required aiPredictFcn signature. Builds the
%   2xWINDOW_LEN sequence in the SAME [serving; candidate] row
%   convention StageA1_Generate_PPRisk_Dataset.m used to build its
%   training examples, wraps it in a 1x1 cell (matching how Xtrain/Xval
%   were fed to trainNetwork/classify during training).
%
% -- AMENDMENT 2026-11-12 (full rationale/sources in the script's header
%   block; status PENDING SUPERVISOR CONFIRMATION): the raw softmax
%   score q_pp the network outputs is NOT a calibrated estimate of
%   P(PingPong|x). StageA1_Train_PPRisk_LSTM.m trained the
%   classificationLayer with 'ClassWeights'=classWeights (effective-
%   number-of-samples weighting, Cui et al. 2019, arXiv:1901.05555).
%   Training a softmax/sigmoid classifier with a class-weighted
%   cross-entropy loss is a well-documented way to shift its converged
%   output away from the TRUE posterior (Elkan, C. (2001), "The
%   Foundations of Cost-Sensitive Learning," IJCAI 2001; Menon, A.K. et
%   al. (2021), "Long-Tail Learning via Logit Adjustment," ICLR 2021,
%   arXiv:2007.07314; Lin, F., Dai, Y., & Liu, Y. (2026), "On
%   Probability Estimation for Unbalanced Classification," J.
%   Statistical Theory and Practice, 20(57) -- all independently
%   verified to exist and to say what is claimed here, not taken on
%   faith from any single source).
%
%   DERIVATION (re-derived independently from first principles; wording
%   corrected 2026-11-14 -- the expression below is the expected LOG-
%   LIKELIHOOD being MAXIMIZED, equivalently minus the weighted cross-
%   entropy LOSS being minimized; the missing minus sign in an earlier
%   draft of this comment was a wording slip only -- the stationary-point
%   equation and the final formula are unaffected either way, since
%   d(-f)/dp=0 and df/dp=0 have the same solution):
%   maximizing the per-example expected weighted log-likelihood
%   E[w_pp*P_true_pp*log(p) + w_ord*P_true_ord*log(1-p) | x] over the
%   network's output p gives, at the stationary point,
%       q_pp = w_pp*P_true_pp / (w_ord*P_true_ord + w_pp*P_true_pp)
%   Inverting this for P_true_pp (using P_true_ord=1-P_true_pp and the
%   network's own q_ord=1-q_pp) gives the correction applied below.
%   Numerically verified: q_pp=0.50, w_ord=0.6673, w_pp=3.9291 ->
%   P_pp_corrected = (0.50/3.9291) / (0.50/0.6673 + 0.50/3.9291)
%                  = 0.1273 / (0.7494 + 0.1273) = 0.1452.
%
%   CAVEAT (disclosed, not hidden): exact only if training reached the
%   weighted-Bayes-optimal solution (effectively infinite data/
%   capacity). With this model's finite training pool (85 seeds) and
%   early stopping at epoch 6, this is a theoretically-motivated
%   approximate correction, not a provably-exact calibrated probability.
    seq = [sWin(:)'; cWin(:)'];
    scores = predict(net, {seq});
    q_pp  = scores(1, ppIdx);
    q_ord = scores(1, ordIdx);
    w_pp  = classWeights(ppIdx);
    w_ord = classWeights(ordIdx);
    Ppp = (q_pp / w_pp) / ((q_ord / w_ord) + (q_pp / w_pp));
end

function [hoPerUser, ppCount, hoCount, failCount, rlfRate, outagePct, p05dB] = localComputeKPIs( ...
    simResults, numUsers, timeStep, entryThresh, exitThresh, minDuration, activeUEhours)
%LOCALCOMPUTEKPIS  The same seven per-seed KPI computations
%   Stage3_Step0b_Classical_HxTTT_Grid.m applies per (cell, seed) --
%   reused here per (arm, seed), via the frozen computeOutagePercent.m /
%   computeP05SINR.m files (not reimplemented).
    hoCount   = simResults.handoverCount;
    ppCount   = simResults.pingPongCount;
    failCount = simResults.failureCount;
    hoPerUser = hoCount / numUsers;
    rlfRate   = 1000 * failCount / activeUEhours;   % RLF-event proxy == failureCount, Section 5
    [outagePct, ~, ~] = computeOutagePercent(simResults.servingSinrLog, timeStep, ...
        entryThresh, exitThresh, minDuration, 'singleband');
    p05dB = computeP05SINR(simResults.servingSinrLog);
end

function bootMeans = localBootstrapMeanDiff(d, B)
%LOCALBOOTSTRAPMEANDIFF  Paired seed-level cluster bootstrap (Section
%   9.2), identical in method to Stage3_Step0c_OptimizedStatic_
%   Selection.m's bootstrapMeanDiff -- resample the n paired differences
%   WITH replacement, B times, return the B means. Assumes the global
%   RNG stream was already fixed once by the caller
%   (rng(20261002,'twister')) -- does NOT reset the RNG itself, so
%   repeated calls draw from the single continuously-advancing stream,
%   same documented choice as Stage3_Step0c.
    n = numel(d);
    bootMeans = zeros(B, 1);
    for b = 1:B
        idx = randi(n, n, 1);
        bootMeans(b) = mean(d(idx));
    end
end

function s = localTernaryStr(cond, a, b)
    if cond, s = a; else, s = b; end
end

function s = localTernaryNumStr(isNaNFlag, v)
    if isNaNFlag
        s = 'inconclusive';
    else
        s = sprintf('%.3f', v);
    end
end
