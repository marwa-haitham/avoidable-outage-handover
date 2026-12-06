%STAGEA1_MODELVALIDATION_FROZENAI  THE single, final confirmatory test of
%   AI-A's frozen control law (DeltaH_max=0.75dB) on LSTM Model-Validation
%   (seeds 500001-500030). Dated 2026-11-15.
%
% STATUS BEFORE THIS RUN: PENDING SUPERVISOR CONFIRMATION of the full
%   three-attempt record (StageA1_DeltaHmax_Amendment_PosteriorCorrection_
%   20261112.txt, Sections 1-17) and of AI_ControlLaw_LOCKED_20261115.txt.
%   Running this script does NOT substitute for that confirmation -- it
%   produces the evidence the supervisor will review, consistent with
%   this project's standing "no silent amendment, always disclose before
%   relying on anything" practice.
%
% WHAT THIS SCRIPT IS, AND IS NOT:
%   - It is THE single, pre-registered confirmatory test of ONE already-
%     frozen candidate (DeltaH_max=0.75dB), decided BEFORE this pool was
%     ever opened (StageA1_DeltaHmax_Amendment_PosteriorCorrection_
%     20261112.txt Section 13 rule 5 / Section 15; AI_ControlLaw_LOCKED_
%     20261115.txt).
%   - It is NOT a tuning step. There is no candidate set, no J-score, no
%     tie-break. Exactly ONE AI-A configuration is tested against the
%     comparator, Step 1 (the safety filter) ONLY.
%   - It does NOT retrain the model, does NOT modify the posterior
%     correction, does NOT change any safety margin, and -- per the
%     explicit, repeatedly-confirmed termination rule -- does NOT fall
%     back to DeltaH_max=0.50dB or any other value if 0.75dB fails here.
%     A failure on any gate means AI-A in its present control-law form is
%     REJECTED, full stop; the only legitimate next step at that point is
%     reporting this outcome to the supervisor alongside all prior
%     attempts, never a new candidate or a fourth tuning round.
%
% HARD GATE (code-enforced, not just a comment): this script REFUSES to
%   run unless StageA1_ModelValidation_DryRun_PASS.flag exists in the
%   current folder and records DeltaH_max=0.75 -- i.e. Test_
%   ModelValidation_DryRun.m must have been run and PASSED first, on
%   seed 500060 (NOT on 500001-500030), proving the engine/model/
%   posterior-correction code path reproduces already-known results
%   before it is ever pointed at the one-shot confirmatory pool.
%
% REQUIRED INPUT FILES (already in your StageA1_DesignA_Run folder,
%   unchanged, never modified by this script): StageA1_PPRisk_LSTM_
%   Model.mat, runHandoverSimulation_v4_AIEventDriven.m, deployBaseStations.m,
%   generateUserPaths.m, calculateSINR.m, computeOutagePercent.m,
%   computeP05SINR.m, exactPercentile.m, StageA1_ModelValidation_DryRun_
%   PASS.flag (produced by Test_ModelValidation_DryRun.m).
% =========================================================================

clear; clc;

%% ---------------- HARD GATE: dry run must have passed first ----------------
dryRunFlag = 'StageA1_ModelValidation_DryRun_PASS.flag';
assert(exist(dryRunFlag, 'file') == 2, 'StageA1_ModelValidation_FrozenAI:dryRunNotDone', ...
    ['%s not found. Test_ModelValidation_DryRun.m must be run and must PASS ' ...
     'BEFORE this script is allowed to run. Refusing to proceed.'], dryRunFlag);
flagText = fileread(dryRunFlag);
assert(contains(flagText, 'DRY RUN PASS'), 'StageA1_ModelValidation_FrozenAI:dryRunFlagInvalid', ...
    '%s exists but does not record a PASS. Refusing to proceed.', dryRunFlag);
assert(contains(flagText, 'DeltaH_max tested: 0.75'), 'StageA1_ModelValidation_FrozenAI:dryRunFlagWrongConfig', ...
    '%s does not record DeltaH_max=0.75 as the tested value. Refusing to proceed.', dryRunFlag);
fprintf('Pre-flight gate PASSED: %s confirms the dry run succeeded for DeltaH_max=0.75.\n\n', dryRunFlag);

%% ---------------- Confirmed constants (SAME as every prior stage) ----------------
ALPHA               = 0.05;
DELTA_RLF           = 1.0;
DELTA_OUTAGE        = 0.5;
DELTA_P05           = 0.5;
THRESHOLD_RLF_COUNT = 5;
BOOTSTRAP_B         = 10000;

%% ---------------- Frozen control law (per AI_ControlLaw_LOCKED_20261115.txt -- NOT re-decided here) ----------------
H_BASE      = 3;
TTT_LOCKED  = 1.024;
H_MAX       = 6;
WINDOW_LEN  = 92;
TIME_STEP   = 0.032;
SIM_TIME    = 1000;
DELTA_H_MAX = 0.75;   % FROZEN winner of Attempt 3. NOT a parameter to search. NOT to be changed if this run fails.

EXPECTED_LOCK_HASH = '7a373ffcb7e2663139073b61a3ae1d91e6c04a5c8bbd58d32011f2c1d2a6576b';
lockFile = 'AI_ControlLaw_LOCKED_20261115.txt';
if exist(lockFile, 'file') == 2
    lockHash = localSHA256File(lockFile);
    assert(strcmpi(lockHash, EXPECTED_LOCK_HASH), 'StageA1_ModelValidation_FrozenAI:lockHashMismatch', ...
        'AI_ControlLaw_LOCKED_20261115.txt hash does not match the recorded value. Refusing to proceed.');
    fprintf('Lock-record hash check: PASSED (%s)\n\n', lockHash);
else
    fprintf(2, 'NOTE: %s not found in this folder -- proceeding without that check (put it here for next time).\n\n', lockFile);
end

%% ---------------- THE confirmatory seed pool (opened for the FIRST and ONLY time by this run) ----------------
validationSeeds = 500001:500030;
numSeeds = numel(validationSeeds);
assert(numSeeds == 30, 'StageA1_ModelValidation_FrozenAI:unexpectedSeedCount', ...
    'Expected 30 Model-Validation seeds, found %d.', numSeeds);
assert(isempty(intersect(validationSeeds, 10086:10100)), 'seed pool overlaps Attempt-1 internal-validation pool.');
assert(isempty(intersect(validationSeeds, 500031:500045)), 'seed pool overlaps Attempt-2 tuning pool.');
assert(isempty(intersect(validationSeeds, 500046:500060)), 'seed pool overlaps Attempt-3 tuning pool.');
assert(isempty(intersect(validationSeeds, 401:425)),        'seed pool overlaps Independent Pilot (401-425).');
assert(isempty(intersect(validationSeeds, 601:700)),        'seed pool overlaps Confirmatory Test (601-700).');

OUTAGE_ENTRY_THRESH = 0;
OUTAGE_EXIT_THRESH  = 1;
OUTAGE_MIN_DURATION = 1;

fprintf('StageA1_ModelValidation_FrozenAI -- THE single confirmatory test, DeltaH_max=%.2fdB (FROZEN)\n', DELTA_H_MAX);
fprintf('STATUS: PENDING SUPERVISOR CONFIRMATION of the full record this run will produce.\n');
fprintf('Seeds: %d-%d (n=%d). Arms: Optimized Static A3 comparator, AI-A frozen. NO candidate selection in this script.\n', ...
    validationSeeds(1), validationSeeds(end), numSeeds);
fprintf('If AI-A fails any gate below, it is REJECTED -- no fallback to 0.50dB, no retuning, no new candidate.\n\n');

%% ---------------- Fixed physical/topology/radio parameters (IDENTICAL to all prior stages) ----------------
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

activeUEhours = numUsers * SIM_TIME / 3600;

%% ---------------- Load the FROZEN model (same interface as all prior stages) ----------------
modelFile = 'StageA1_PPRisk_LSTM_Model.mat';
assert(exist(modelFile, 'file') == 2, 'StageA1_ModelValidation_FrozenAI:missingModel', ...
    'Cannot find %s in the current folder.', modelFile);
loaded = load(modelFile, 'net', 'CLASS_NAMES', 'classWeights');
net = loaded.net;
CLASS_NAMES = loaded.CLASS_NAMES;
classWeights = loaded.classWeights;
ppIdx = find(strcmp(CLASS_NAMES, 'PingPong'), 1);
ordIdx = find(strcmp(CLASS_NAMES, 'Ordinary'), 1);
assert(~isempty(ppIdx) && ~isempty(ordIdx), 'CLASS_NAMES missing PingPong/Ordinary.');
aiPredictFcn = @(sWin, cWin) localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin);

%% ---------------- Per-seed, 2-arm simulation, with checkpoint/resume ----------------
armLabels = {'OptimizedStaticA3_Comparator', 'AI_A_Frozen_DeltaHmax_0.75'};
numArms = 2;

HOperUser_arm = nan(numArms, numSeeds);
PPcount_arm   = nan(numArms, numSeeds);
HOcount_arm   = nan(numArms, numSeeds);
FailCount_arm = nan(numArms, numSeeds);
RLF_arm       = nan(numArms, numSeeds);
Outage_arm    = nan(numArms, numSeeds);
P05_arm       = nan(numArms, numSeeds);

checkpointFile = 'StageA1_ModelValidation_Checkpoint.mat';
startSi = 1;
if exist(checkpointFile, 'file') == 2
    fprintf('Found checkpoint %s -- checking it matches this run...\n', checkpointFile);
    ckpt = load(checkpointFile);
    if isequal(ckpt.validationSeeds, validationSeeds) && isequal(ckpt.DELTA_H_MAX, DELTA_H_MAX)
        HOperUser_arm = ckpt.HOperUser_arm; PPcount_arm = ckpt.PPcount_arm;
        HOcount_arm = ckpt.HOcount_arm; FailCount_arm = ckpt.FailCount_arm;
        RLF_arm = ckpt.RLF_arm; Outage_arm = ckpt.Outage_arm; P05_arm = ckpt.P05_arm;
        startSi = ckpt.lastCompletedSi + 1;
        fprintf('Checkpoint MATCHES -- resuming at seed index %d of %d.\n\n', startSi, numSeeds);
    else
        fprintf('Checkpoint does NOT match this run''s config -- ignoring it, starting from seed 1.\n\n');
    end
end

tAll = tic;
for si = startSi:numSeeds
    seed = validationSeeds(si);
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

    % ---- Arm 1: comparator ----
    paramsComp = basePhysParams;
    paramsComp.pureA3      = true;
    paramsComp.hysteresis  = H_BASE;
    paramsComp.tttDuration = TTT_LOCKED;
    resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
    [HOperUser_arm(1,si), PPcount_arm(1,si), HOcount_arm(1,si), FailCount_arm(1,si), ...
        RLF_arm(1,si), Outage_arm(1,si), P05_arm(1,si)] = localComputeKPIs( ...
        resultsComp, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, activeUEhours);

    % ---- Arm 2: AI-A frozen, DeltaH_max=0.75 ----
    paramsAI = basePhysParams;
    paramsAI.hysteresis   = H_BASE;
    paramsAI.tttDuration  = TTT_LOCKED;
    paramsAI.backboneMode = 'pureStatic';
    paramsAI.aiMode       = 'ppOnly';
    paramsAI.aiPredictFcn = aiPredictFcn;
    paramsAI.aiWindowLen  = WINDOW_LEN;
    paramsAI.deltaHmax    = DELTA_H_MAX;
    paramsAI.aiHystMax    = H_MAX;
    paramsAI.logEpisodes  = false;
    resultsAI = runHandoverSimulation_v4_AIEventDriven(paramsAI, sinrMaster, failureRandomMaster);
    [HOperUser_arm(2,si), PPcount_arm(2,si), HOcount_arm(2,si), FailCount_arm(2,si), ...
        RLF_arm(2,si), Outage_arm(2,si), P05_arm(2,si)] = localComputeKPIs( ...
        resultsAI, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, activeUEhours);

    clear sinrMaster trajectories failureRandomMaster bsPositions bsTypes resultsComp resultsAI;
    fprintf('  seed %5d (%d/%d) done.\n', seed, si, numSeeds);

    lastCompletedSi = si; %#ok<NASGU>
    save(checkpointFile, 'HOperUser_arm', 'PPcount_arm', 'HOcount_arm', 'FailCount_arm', ...
        'RLF_arm', 'Outage_arm', 'P05_arm', 'lastCompletedSi', 'validationSeeds', 'DELTA_H_MAX');
end
totalElapsed = toc(tAll);
fprintf('\nAll %d seeds x %d arms complete in %.1f s (%.2f min).\n\n', numSeeds, numArms, totalElapsed, totalElapsed/60);

if exist(checkpointFile, 'file') == 2
    delete(checkpointFile);
    fprintf('Checkpoint deleted (run completed).\n\n');
end

%% ---------------- Comparator pooled/mean KPIs ----------------
PP_comp_pooled = 100 * sum(PPcount_arm(1,:)) / sum(HOcount_arm(1,:));
HO_comp_mean   = mean(HOperUser_arm(1,:));
fprintf('Comparator pooled KPIs: PP_comp_pooled=%.4f%%  HO_comp_mean=%.4f/user\n\n', PP_comp_pooled, HO_comp_mean);

%% ---------------- Fix analysis-stage RNG ONCE, here, before the first bootstrap draw ----------------
rng(20261002, 'twister');
fprintf('Analysis-stage RNG fixed: rng(20261002,''twister'').\n\n');

%% ---------------- STEP 1 ONLY: safety filter, AI-A vs comparator (NO Step 2, NO Step 3 -- nothing to select) ----------------
d_RLF = RLF_arm(2,:) - RLF_arm(1,:);
N_pooled_RLF = sum(FailCount_arm(2,:)) + sum(FailCount_arm(1,:));
SD_RLF = std(d_RLF);
if SD_RLF > 0 && N_pooled_RLF >= THRESHOLD_RLF_COUNT
    RLF_inconclusive = false;
    bootMeans = localBootstrapMeanDiff(d_RLF, BOOTSTRAP_B);
    UCB_RLF = exactPercentile(bootMeans, 100 * (1 - ALPHA));
else
    RLF_inconclusive = true;
    UCB_RLF = NaN;
end

d_Outage = Outage_arm(2,:) - Outage_arm(1,:);
bootMeans = localBootstrapMeanDiff(d_Outage, BOOTSTRAP_B);
UCB_Outage = exactPercentile(bootMeans, 100 * (1 - ALPHA));

d_P05 = P05_arm(2,:) - P05_arm(1,:);
bootMeans = localBootstrapMeanDiff(d_P05, BOOTSTRAP_B);
LCB_P05 = exactPercentile(bootMeans, 100 * ALPHA);

reasons = {};
if RLF_inconclusive
    reasons{end+1} = 'RLF gate inconclusive (SD(d)=0 or N_pooled_RLF<THRESHOLD_RLF_COUNT)'; %#ok<AGROW>
elseif UCB_RLF > DELTA_RLF
    reasons{end+1} = sprintf('UCB_RLF=%.3f > Delta_RLF=%.1f', UCB_RLF, DELTA_RLF); %#ok<AGROW>
end
if UCB_Outage > DELTA_OUTAGE
    reasons{end+1} = sprintf('UCB_Outage=%.3f > Delta_Outage=%.1f', UCB_Outage, DELTA_OUTAGE); %#ok<AGROW>
end
if LCB_P05 < -DELTA_P05
    reasons{end+1} = sprintf('LCB_P05=%.3f < -Delta_P05=%.1f', LCB_P05, -DELTA_P05); %#ok<AGROW>
end
passed = isempty(reasons);

fprintf('AI-A (DeltaH_max=0.75dB) vs comparator on Model-Validation (500001-500030):\n');
fprintf('  UCB_RLF=%s (limit %.1f)\n', localTernaryNumStr(RLF_inconclusive, UCB_RLF), DELTA_RLF);
fprintf('  UCB_Outage=%.3f (limit %.1f)\n', UCB_Outage, DELTA_OUTAGE);
fprintf('  LCB_P05=%.3f (limit %.1f)\n\n', LCB_P05, -DELTA_P05);

if passed
    fprintf('*** VERDICT: PASS *** -- AI-A (DeltaH_max=0.75dB) passes all three safety gates on Model-Validation.\n');
else
    fprintf(2, '*** VERDICT: FAIL *** -- %s\n', strjoin(reasons, '; '));
    fprintf(2, 'Per the pre-registered termination rule: AI-A in its present control-law form is REJECTED.\n');
    fprintf(2, 'DO NOT fall back to DeltaH_max=0.50dB. DO NOT retune. Report this outcome to the supervisor.\n');
end

%% ---------------- Write human-readable record ----------------
dateStr = datestr(now, 'yyyymmdd');
outTxtName = sprintf('StageA1_ModelValidation_Result_%s.txt', dateStr);
fid = fopen(outTxtName, 'w');
fprintf(fid, 'STAGE A1c -- MODEL-VALIDATION CONFIRMATORY RESULT (SINGLE, FINAL TEST)\n');
fprintf(fid, 'Generated: %s\n', datestr(now));
fprintf(fid, 'Seeds: %d-%d (n=%d). DeltaH_max=%.2fdB (FROZEN, per AI_ControlLaw_LOCKED_20261115.txt).\n', ...
    validationSeeds(1), validationSeeds(end), numSeeds, DELTA_H_MAX);
fprintf(fid, 'Constants: Delta_RLF=%.1f, Delta_Outage=%.1f, Delta_P05=%.1f, alpha=%.2f, THRESHOLD_RLF_COUNT=%d, B=%d\n\n', ...
    DELTA_RLF, DELTA_OUTAGE, DELTA_P05, ALPHA, THRESHOLD_RLF_COUNT, BOOTSTRAP_B);
fprintf(fid, 'Comparator pooled KPIs: PP_comp_pooled=%.4f%%  HO_comp_mean=%.4f/user\n\n', PP_comp_pooled, HO_comp_mean);
fprintf(fid, 'UCB_RLF=%s (limit %.1f)\nUCB_Outage=%.3f (limit %.1f)\nLCB_P05=%.3f (limit %.1f)\n\n', ...
    localTernaryNumStr(RLF_inconclusive, UCB_RLF), DELTA_RLF, UCB_Outage, DELTA_OUTAGE, LCB_P05, -DELTA_P05);
if passed
    fprintf(fid, 'VERDICT: PASS\n');
else
    fprintf(fid, 'VERDICT: FAIL (%s)\n', strjoin(reasons, '; '));
    fprintf(fid, 'Per the pre-registered termination rule: AI-A rejected. No fallback to 0.50dB. No retuning.\n');
end
fclose(fid);
fprintf('\nSaved: %s\n', outTxtName);

%% ---------------- Save per-seed CSV + full .mat ----------------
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
        Seedcol(r) = validationSeeds(si);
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
writetable(perSeedTable, 'StageA1_ModelValidation_PerSeed_Results.csv');
fprintf('Saved: StageA1_ModelValidation_PerSeed_Results.csv\n');

save('StageA1_ModelValidation_Result.mat', 'passed', 'reasons', 'UCB_RLF', 'UCB_Outage', 'LCB_P05', ...
    'PP_comp_pooled', 'HO_comp_mean', 'validationSeeds', 'DELTA_H_MAX', 'totalElapsed', ...
    'DELTA_RLF', 'DELTA_OUTAGE', 'DELTA_P05', 'ALPHA', 'THRESHOLD_RLF_COUNT', 'BOOTSTRAP_B');
fprintf('Saved: StageA1_ModelValidation_Result.mat\n');

fprintf('\nModel-Validation run complete. VERDICT: %s\n', localTernaryStr(passed, 'PASS', 'FAIL'));
fprintf('*** This result, like everything before it, is PENDING SUPERVISOR REVIEW. ***\n');

%% ================= Local helper functions =================
function hashHex = localSHA256File(filepath)
    fid = fopen(filepath, 'rb');
    bytes = fread(fid, Inf, '*uint8');
    fclose(fid);
    md = java.security.MessageDigest.getInstance('SHA-256');
    md.update(bytes);
    digestBytes = typecast(md.digest(), 'uint8');
    hashHex = sprintf('%02x', digestBytes);
end

function Ppp = localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin)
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
    hoCount   = simResults.handoverCount;
    ppCount   = simResults.pingPongCount;
    failCount = simResults.failureCount;
    hoPerUser = hoCount / numUsers;
    rlfRate   = 1000 * failCount / activeUEhours;
    [outagePct, ~, ~] = computeOutagePercent(simResults.servingSinrLog, timeStep, ...
        entryThresh, exitThresh, minDuration, 'singleband');
    p05dB = computeP05SINR(simResults.servingSinrLog);
end

function bootMeans = localBootstrapMeanDiff(d, B)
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
