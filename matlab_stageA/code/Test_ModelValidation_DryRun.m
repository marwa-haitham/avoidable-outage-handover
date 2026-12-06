%TEST_MODELVALIDATION_DRYRUN  Safety dry-run BEFORE Model-Validation is
%   ever opened. Dated 2026-11-15.
%
% PURPOSE: re-run the EXACT SAME engine/model/posterior-correction code
%   path that StageA1_ModelValidation_FrozenAI.m will use, but on a seed
%   we ALREADY have ground-truth results for (seed 500060, the LAST seed
%   of Attempt 3's fine-grid tuning pool 500046-500060, FineGrid CSV
%   SHA-256 fcba7f6ccad5dafaec9014567f6daf1b1db73bc5ecfe50145c7c64eaf7
%   ade6eb). If this script's freshly-computed KPIs for seed 500060 do
%   NOT match the already-recorded, already-hashed CSV values EXACTLY,
%   something is wrong with the engine, the model file, the posterior
%   correction, or this script itself -- and Model-Validation (500001-
%   500030) must NOT be opened until that is found and fixed.
%
% THIS SCRIPT NEVER TOUCHES 500001-500030. It uses ONLY seed 500060,
%   which belongs to the already-closed, already-exhausted tuning pool
%   500046-500060 (Attempt 3) -- re-using it here is NOT a new tuning
%   step and does NOT reopen that pool for any new decision; it is a
%   pure consistency/regression check against a result we already have
%   and have already acted on.
%
% ON PASS: writes StageA1_ModelValidation_DryRun_PASS.flag in the current
%   folder. StageA1_ModelValidation_FrozenAI.m REFUSES to run unless this
%   flag file exists and matches its own expected content -- this is a
%   hard, code-enforced gate, not only a verbal reminder.
% ON FAIL: aborts loudly via assert, writes NOTHING, and explicitly tells
%   you not to proceed.
%
% REQUIRED INPUT FILES (already in your StageA1_DesignA_Run folder, used
%   exactly as-is, never modified by this script):
%   StageA1_PPRisk_LSTM_Model.mat, runHandoverSimulation_v4_AIEventDriven.m,
%   deployBaseStations.m, generateUserPaths.m, calculateSINR.m,
%   computeOutagePercent.m, computeP05SINR.m, exactPercentile.m
% =========================================================================

clear; clc;

fprintf('Test_ModelValidation_DryRun -- pre-flight check BEFORE Model-Validation\n');
fprintf('Uses ONLY seed 500060 (Attempt-3 tuning pool, already closed). Does NOT touch 500001-500030.\n\n');

%% ---------------- Frozen control-law constants (per AI_ControlLaw_LOCKED_20261115.txt) ----------------
H_BASE              = 3;      % dB
TTT_LOCKED          = 1.024;   % s
H_MAX               = 6;       % dB
WINDOW_LEN          = 92;      % samples
TIME_STEP           = 0.032;   % s
SIM_TIME            = 1000;    % s
DELTA_H_MAX_FROZEN  = 0.75;    % dB -- the Attempt-3 winner, per the lock

%% ---------------- Optional hash sanity checks (convenience, non-fatal if files absent) ----------------
EXPECTED_MODEL_HASH = 'b7d455f6db9e1da42d6e61930837d729f139d101c191ea12a16037628945e5cb';
EXPECTED_LOCK_HASH  = '7a373ffcb7e2663139073b61a3ae1d91e6c04a5c8bbd58d32011f2c1d2a6576b';

modelFile = 'StageA1_PPRisk_LSTM_Model.mat';
assert(exist(modelFile, 'file') == 2, 'Test_ModelValidation_DryRun:missingModel', ...
    'Cannot find %s in the current folder.', modelFile);
modelHash = localSHA256File(modelFile);
if strcmpi(modelHash, EXPECTED_MODEL_HASH)
    fprintf('Model hash check: PASSED (%s)\n', modelHash);
else
    fprintf(2, 'Model hash check: MISMATCH!\n  Expected: %s\n  Found:    %s\n', EXPECTED_MODEL_HASH, modelHash);
    error('Test_ModelValidation_DryRun:modelHashMismatch', ...
        'StageA1_PPRisk_LSTM_Model.mat does NOT match the frozen hash. DO NOT PROCEED. Investigate before any further step.');
end

lockFile = 'AI_ControlLaw_LOCKED_20261115.txt';
if exist(lockFile, 'file') == 2
    lockHash = localSHA256File(lockFile);
    if strcmpi(lockHash, EXPECTED_LOCK_HASH)
        fprintf('Lock-record hash check: PASSED (%s)\n\n', lockHash);
    else
        fprintf(2, 'Lock-record hash check: MISMATCH!\n  Expected: %s\n  Found:    %s\n', EXPECTED_LOCK_HASH, lockHash);
        error('Test_ModelValidation_DryRun:lockHashMismatch', ...
            'AI_ControlLaw_LOCKED_20261115.txt does NOT match its recorded hash. DO NOT PROCEED.');
    end
else
    fprintf(2, 'NOTE: %s not found in this folder -- skipping that check (non-fatal, but put it here before the real run).\n\n', lockFile);
end

%% ---------------- Ground truth for seed 500060 (from StageA1_DeltaHmax_PerSeed_Results_Attempt3_FineGrid.csv, SHA-256 fcba7f6c...ade6eb) ----------------
truth = struct();
truth.Comparator.HOcount    = 3361;
truth.Comparator.PPcount    = 333;
truth.Comparator.FailCount  = 33;
truth.Comparator.HOperUser  = 33.61;
truth.Comparator.Outage_pct = 21.8678079999999;
truth.Comparator.P05_dB     = 14.4241201170745;

truth.AI_075.HOcount    = 3308;
truth.AI_075.PPcount    = 306;
truth.AI_075.FailCount  = 30;
truth.AI_075.HOperUser  = 33.08;
truth.AI_075.Outage_pct = 22.0915839999999;
truth.AI_075.P05_dB     = 14.4185445939336;

%% ---------------- Fixed physical/topology/radio parameters (IDENTICAL to StageA1_Tune_DeltaHmax.m) ----------------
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

OUTAGE_ENTRY_THRESH = 0;
OUTAGE_EXIT_THRESH  = 1;
OUTAGE_MIN_DURATION = 1;

%% ---------------- Load the FROZEN model (same interface as StageA1_Tune_DeltaHmax.m) ----------------
loaded = load(modelFile, 'net', 'CLASS_NAMES', 'classWeights');
net = loaded.net;
CLASS_NAMES = loaded.CLASS_NAMES;
classWeights = loaded.classWeights;
ppIdx = find(strcmp(CLASS_NAMES, 'PingPong'), 1);
ordIdx = find(strcmp(CLASS_NAMES, 'Ordinary'), 1);
assert(~isempty(ppIdx) && ~isempty(ordIdx), 'Test_ModelValidation_DryRun:classNameMismatch', ...
    'CLASS_NAMES does not contain both PingPong and Ordinary.');
aiPredictFcn = @(sWin, cWin) localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin);

%% ---------------- Run seed 500060 ----------------
seed = 500060;
fprintf('Running seed %d (dry run only -- NOT Model-Validation) ...\n', seed);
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

% ---- Comparator arm ----
paramsComp = basePhysParams;
paramsComp.pureA3      = true;
paramsComp.hysteresis  = H_BASE;
paramsComp.tttDuration = TTT_LOCKED;
resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
[hoPU_c, pp_c, ho_c, fail_c, ~, outage_c, p05_c] = localComputeKPIs( ...
    resultsComp, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, numUsers*SIM_TIME/3600);

% ---- AI-A arm, DeltaH_max = 0.75 (frozen) ----
paramsAI = basePhysParams;
paramsAI.hysteresis   = H_BASE;
paramsAI.tttDuration  = TTT_LOCKED;
paramsAI.backboneMode = 'pureStatic';
paramsAI.aiMode       = 'ppOnly';
paramsAI.aiPredictFcn = aiPredictFcn;
paramsAI.aiWindowLen  = WINDOW_LEN;
paramsAI.deltaHmax    = DELTA_H_MAX_FROZEN;
paramsAI.aiHystMax    = H_MAX;
paramsAI.logEpisodes  = false;
resultsAI = runHandoverSimulation_v4_AIEventDriven(paramsAI, sinrMaster, failureRandomMaster);
[hoPU_a, pp_a, ho_a, fail_a, ~, outage_a, p05_a] = localComputeKPIs( ...
    resultsAI, numUsers, TIME_STEP, OUTAGE_ENTRY_THRESH, OUTAGE_EXIT_THRESH, OUTAGE_MIN_DURATION, numUsers*SIM_TIME/3600);

%% ---------------- Compare against ground truth ----------------
TOL = 1e-6;  % counts must match EXACTLY; continuous KPIs within this tiny tolerance
fails = {};

fails = localCheck(fails, 'Comparator.HOcount',   ho_c,    truth.Comparator.HOcount,   0);
fails = localCheck(fails, 'Comparator.PPcount',   pp_c,    truth.Comparator.PPcount,   0);
fails = localCheck(fails, 'Comparator.FailCount', fail_c,  truth.Comparator.FailCount, 0);
fails = localCheck(fails, 'Comparator.HOperUser', hoPU_c,  truth.Comparator.HOperUser, TOL);
fails = localCheck(fails, 'Comparator.Outage_pct',outage_c,truth.Comparator.Outage_pct,TOL);
fails = localCheck(fails, 'Comparator.P05_dB',    p05_c,   truth.Comparator.P05_dB,    TOL);

fails = localCheck(fails, 'AI_075.HOcount',   ho_a,    truth.AI_075.HOcount,   0);
fails = localCheck(fails, 'AI_075.PPcount',   pp_a,    truth.AI_075.PPcount,   0);
fails = localCheck(fails, 'AI_075.FailCount', fail_a,  truth.AI_075.FailCount, 0);
fails = localCheck(fails, 'AI_075.HOperUser', hoPU_a,  truth.AI_075.HOperUser, TOL);
fails = localCheck(fails, 'AI_075.Outage_pct',outage_a,truth.AI_075.Outage_pct,TOL);
fails = localCheck(fails, 'AI_075.P05_dB',    p05_a,   truth.AI_075.P05_dB,    TOL);

fprintf('\n');
if isempty(fails)
    fprintf('*** DRY RUN: PASS *** -- all 12 values reproduced the Attempt-3 ground truth exactly.\n');
    fprintf('Safe to proceed to build/run StageA1_ModelValidation_FrozenAI.m.\n');
    flagFile = 'StageA1_ModelValidation_DryRun_PASS.flag';
    fid = fopen(flagFile, 'w');
    fprintf(fid, 'DRY RUN PASS\nDate: %s\nSeed tested: %d\nDeltaH_max tested: %.2f\nModel hash: %s\n', ...
        datestr(now), seed, DELTA_H_MAX_FROZEN, modelHash);
    fclose(fid);
    fprintf('Wrote %s -- StageA1_ModelValidation_FrozenAI.m will check for this before running.\n', flagFile);
else
    fprintf(2, '*** DRY RUN: FAIL *** -- %d of 12 values did NOT match:\n', numel(fails));
    for i = 1:numel(fails)
        fprintf(2, '  %s\n', fails{i});
    end
    error('Test_ModelValidation_DryRun:mismatch', ...
        'DRY RUN FAILED. DO NOT build or run StageA1_ModelValidation_FrozenAI.m until this is understood and fixed.');
end

%% ================= Local helper functions =================
function fails = localCheck(fails, name, actual, expected, tol)
    if tol == 0
        ok = (actual == expected);
    else
        ok = abs(actual - expected) <= tol;
    end
    if ~ok
        fails{end+1} = sprintf('%s: expected %.10g, got %.10g (diff %.3g)', name, expected, actual, actual-expected); %#ok<AGROW>
    end
end

function hashHex = localSHA256File(filepath)
%LOCALSHA256FILE  SHA-256 of a file's raw bytes, via Java (built into
%   MATLAB), so this script can verify provenance without any external
%   tool. Equivalent to certutil -hashfile <file> SHA256.
    fid = fopen(filepath, 'rb');
    bytes = fread(fid, Inf, '*uint8');
    fclose(fid);
    md = java.security.MessageDigest.getInstance('SHA-256');
    md.update(bytes);
    digestBytes = typecast(md.digest(), 'uint8');
    hashHex = sprintf('%02x', digestBytes);
end

function Ppp = localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin)
%LOCALPREDICTPPP  IDENTICAL to StageA1_Tune_DeltaHmax.m's function of the
%   same name (posterior-corrected P_pp, AMENDMENT 2026-11-12). See that
%   script for the full derivation and sources.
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
%LOCALCOMPUTEKPIS  IDENTICAL to StageA1_Tune_DeltaHmax.m's function of
%   the same name.
    hoCount   = simResults.handoverCount;
    ppCount   = simResults.pingPongCount;
    failCount = simResults.failureCount;
    hoPerUser = hoCount / numUsers;
    rlfRate   = 1000 * failCount / activeUEhours;
    [outagePct, ~, ~] = computeOutagePercent(simResults.servingSinrLog, timeStep, ...
        entryThresh, exitThresh, minDuration, 'singleband');
    p05dB = computeP05SINR(simResults.servingSinrLog);
end
