%STAGEA4_ROBUSTNESSSWEEP  Descriptive generalization/robustness sweep of
%   the FROZEN AI-A controller across seven environment/design parameters.
%
% THIS SCRIPT IS NOT A CONFIRMATORY STATISTICAL TEST.
%   It produces DESCRIPTIVE results only (per-grid-point, per-arm means
%   and spread across n=30 paired seeds). No bootstrap confidence
%   interval, no UCB/LCB, no PASS/FAIL/WIN verdict is computed here, and
%   none of this script's output may be cited as having "confirmed",
%   "validated", or "tested" any hypothesis about AI-A. Its only claim is
%   illustrative: does the FROZEN controller continue to behave sensibly
%   (keep adapting, keep separating from the Static comparator) when the
%   surrounding environment or a design constant is varied away from the
%   single fixed configuration used in StageA3_FinalConfirmatoryTest.m?
%
%   The one and only confirmatory result for this thesis remains
%   StageA3_FinalConfirmatoryTest.m / StageA3_FinalConfirmatoryTest_
%   LOCKED_20261116.txt (seeds 601-630). Nothing in this script revisits,
%   recomputes, or can override that result.
%
% SEVEN SWEEPS (one parameter varied at a time; everything else held at
%   the exact Core_Protocol_LOCKED baseline used by StageA3):
%     1) NumUsers          : 50, 75, 100(baseline), 125, 150
%     2) NumMacroCells     : 3(baseline), 7, 12, 19
%          -- grid taken directly from the Stage-8 comment already
%             present in deployBaseStations.m (the same values used in
%             Marwa's earlier, pre-AI-A work), not invented here.
%     3) NumSmallCells     : 5, 10(baseline), 15, 20, 25
%          -- with minSmallToSmallDistance=40m, minMacroToSmallDistance=
%             75m (the "commonly cited 3GPP-style HetNet" defaults
%             already documented in deployBaseStations.m's Stage-6 note)
%     4) SpeedProfile      : pedestrian(baseline), cyclist, mixed,
%                            vehicular, urbanMulti
%          -- the five profiles already implemented in
%             generateUserPaths.m (Stage 4 / Stage 10), used as-is.
%     5) TTT (environment) : 0.512, 1.024(baseline), 1.536, 2.048 s
%     6) H_base (environment): 2.0, 3.0(baseline), 4.0, 5.0 dB
%     7) ShadowingSeverity : 0.5x, 1.0x(baseline), 1.5x, 2.0x the 3GPP
%                            TR 38.901 default std devs (macro=6dB,
%                            small=7.82dB), scaled together.
%
%   In every single grid point of every sweep, the frozen AI-A model and
%   its controller constants (DeltaH_max=0.75, WINDOW_LEN=92, H_max=6.0,
%   and -- except when THAT sweep's own parameter is H_base or TTT --
%   H_base=3.0/TTT=1.024) are UNCHANGED. Only the stated single
%   environment field differs from the StageA3 baseline. No retraining,
%   no retuning, no model reselection occurs anywhere in this script.
%
% DESIGN CHOICES MADE EXPLICIT HERE, NOT GUESSED (flagged for Marwa's
%   confirmation, same convention used in runHandoverSimulation_v4_
%   AIEventDriven.m's own header):
%   (a) For the TTT and H_base sweeps, BOTH arms (Static comparator and
%       AI-A) are given the SAME swept TTT/H_base value at every grid
%       point -- exactly as StageA3 gives both arms the same frozen
%       TTT_LOCKED/H_BASE. This isolates "does AI-A's additive adjustment
%       on top of a changed backbone remain beneficial", not "what if
%       only one arm's backbone changes" (a different, not-requested,
%       question).
%   (b) All seven sweeps reuse the IDENTICAL 30 seed values (800001-
%       800030) at every grid point of every sweep, rather than 930
%       distinct seed numbers. This is a deliberate paired design (the
%       same seed index means "the same underlying stochastic draw slot"
%       across every condition compared), standard for variance
%       reduction across experimental arms/conditions, and is safe here
%       because this entire 800001-800999 block is walled off from every
%       confirmatory/training/validation pool and this script computes
%       no confirmatory statistic that would need seed-level independence
%       across sweeps.
%   (c) ShadowingSeverity scales shadowingStdMacro and shadowingStdSmall
%       by the SAME multiplier together (not independently), so the
%       macro/small relative severity ratio stays physically consistent
%       with the cited TR 38.901 values at every grid point.
%
% REQUIRED LOCKS (same frozen controller/model/engine as StageA3; the
%   Amendment/Addendum hashes are NOT required here since they concern
%   only the n_final=30 sample-size decision for the PRIMARY confirmatory
%   hypothesis test, which this script does not perform):
%   1) AI_ControlLaw_LOCKED_20261115.txt
%   2) AI_ModelValidation_LOCKED_20261115.txt
%   3) Core_Protocol_LOCKED_20261115.txt
% =========================================================================

clear; clc;

fprintf('================================================================\n');
fprintf(' StageA4_RobustnessSweep -- DESCRIPTIVE / NON-CONFIRMATORY ONLY\n');
fprintf(' No CI, no UCB/LCB, no PASS/FAIL is computed by this script.\n');
fprintf(' The only confirmatory result for this thesis is StageA3.\n');
fprintf('================================================================\n\n');

%% ---------------- HARD LOCK GATES ----------------
EXPECTED_CONTROL_LOCK_HASH  = '7a373ffcb7e2663139073b61a3ae1d91e6c04a5c8bbd58d32011f2c1d2a6576b';
EXPECTED_MODELVAL_LOCK_HASH = '8ed754a4b79c97b035ae87ee92fcc99c312ed38715145ba029da8876219314aa';
EXPECTED_MODEL_HASH         = 'b7d455f6db9e1da42d6e61930837d729f139d101c191ea12a16037628945e5cb';
EXPECTED_ENGINE_HASH        = '8ebe40d691c9179576a303c8b330c21ef763cbbbbdbbd21f0de9d7a49df16584';
EXPECTED_CORE_LOCK_HASH     = 'e20021d08b88a3ef8bc585bf2e7b3cd840c9d2962e46339b3e8be13be4981c53';

localRequireHash('AI_ControlLaw_LOCKED_20261115.txt', EXPECTED_CONTROL_LOCK_HASH);
localRequireHash('AI_ModelValidation_LOCKED_20261115.txt', EXPECTED_MODELVAL_LOCK_HASH);
localRequireHash('runHandoverSimulation_v4_AIEventDriven.m', EXPECTED_ENGINE_HASH);
localRequireHash('Core_Protocol_LOCKED_20261115.txt', EXPECTED_CORE_LOCK_HASH);
fprintf('LOCK GATES PASSED (Control-law, Model-Validation, Engine, Core Protocol).\n\n');

%% ---------------- Frozen controller constants (baseline) ----------------
ctrlBase = struct();
ctrlBase.H_BASE      = 3.0;
ctrlBase.TTT_LOCKED  = 1.024;
ctrlBase.H_MAX       = 6.0;
ctrlBase.WINDOW_LEN  = 92;
ctrlBase.TIME_STEP   = 0.032;
ctrlBase.SIM_TIME    = 1000;
ctrlBase.DELTA_H_MAX = 0.75;

%% ---------------- Load frozen model (never retrained/reselected) --------
modelFile = 'StageA1_PPRisk_LSTM_Model.mat';
assert(exist(modelFile, 'file') == 2, 'Missing %s.', modelFile);
localRequireHash(modelFile, EXPECTED_MODEL_HASH);
loaded = load(modelFile, 'net', 'CLASS_NAMES', 'classWeights');
net = loaded.net;
CLASS_NAMES = loaded.CLASS_NAMES;
classWeights = loaded.classWeights;
ppIdx = find(strcmp(CLASS_NAMES, 'PingPong'), 1);
ordIdx = find(strcmp(CLASS_NAMES, 'Ordinary'), 1);
assert(~isempty(ppIdx) && ~isempty(ordIdx), 'CLASS_NAMES missing PingPong/Ordinary.');
aiPredictFcn = @(sWin, cWin) localPredictPpp(net, ppIdx, ordIdx, classWeights, sWin, cWin);

%% ---------------- Sweep seed pool (NEW, non-confirmatory, walled off) ---
sweepSeeds = 800001:800030; % n=30, reused identically at every grid point
assert(isempty(intersect(sweepSeeds, 10001:10100)),  'Overlaps training/internal-validation seeds.');
assert(isempty(intersect(sweepSeeds, 500001:500060)),'Overlaps model-validation/development seeds.');
assert(isempty(intersect(sweepSeeds, 401:425)),       'Overlaps Independent Pilot seeds.');
assert(isempty(intersect(sweepSeeds, 601:700)),       'Overlaps Final Test seeds (601-700) -- FORBIDDEN.');
assert(isempty(intersect(sweepSeeds, 101:130)),       'Overlaps classical grid-selection seeds.');
assert(isempty(intersect(sweepSeeds, 9999)),          'Overlaps feasibility-only seed.');
assert(isempty(intersect(sweepSeeds, 20001:20030)),   'Overlaps withdrawn/permanently-ineligible seeds.');
nSeeds = numel(sweepSeeds);

%% ---------------- Sweep definitions ----------------
sweepDefs = struct('name', {}, 'gridValues', {}, 'gridLabels', {});

sweepDefs(1).name = 'NumUsers';
sweepDefs(1).gridValues = {50, 75, 100, 125, 150};
sweepDefs(1).gridLabels = {'50','75','100 (baseline)','125','150'};

sweepDefs(2).name = 'NumMacroCells';
sweepDefs(2).gridValues = {3, 7, 12, 19};
sweepDefs(2).gridLabels = {'3 (baseline)','7','12','19'};

sweepDefs(3).name = 'NumSmallCells';
sweepDefs(3).gridValues = {5, 10, 15, 20, 25};
sweepDefs(3).gridLabels = {'5','10 (baseline)','15','20','25'};

sweepDefs(4).name = 'SpeedProfile';
sweepDefs(4).gridValues = {'pedestrian','cyclist','mixed','vehicular','urbanMulti'};
sweepDefs(4).gridLabels = {'pedestrian (baseline)','cyclist','mixed','vehicular','urbanMulti'};

sweepDefs(5).name = 'TTT';
sweepDefs(5).gridValues = {0.512, 1.024, 1.536, 2.048};
sweepDefs(5).gridLabels = {'0.512','1.024 (baseline)','1.536','2.048'};

sweepDefs(6).name = 'Hbase';
sweepDefs(6).gridValues = {2.0, 3.0, 4.0, 5.0};
sweepDefs(6).gridLabels = {'2.0','3.0 (baseline)','4.0','5.0'};

sweepDefs(7).name = 'ShadowingSeverity';
sweepDefs(7).gridValues = {0.5, 1.0, 1.5, 2.0};
sweepDefs(7).gridLabels = {'0.5x','1.0x (baseline)','1.5x','2.0x'};

% ---------------- WHICH SWEEPS TO RUN THIS SESSION ----------------
% Edit this list to control which sweep(s) actually execute this run.
% The full set of seven definitions above is left untouched -- an
% unlisted sweep is simply skipped for now and can be turned on later
% (new MATLAB session, same script) without re-deriving anything.
%
% Currently set to the TWO density sweeps Marwa asked to start with:
% network size (macro-cell count) and local small-cell density.
sweepsToRun = {'NumMacroCells', 'NumSmallCells'};
sweepDefs = sweepDefs(ismember({sweepDefs.name}, sweepsToRun));

totalPoints = 0;
for s = 1:numel(sweepDefs)
    totalPoints = totalPoints + numel(sweepDefs(s).gridValues);
end
fprintf('Sweep plan: %d sweeps, %d grid points total, n=%d seeds, 2 arms => %d simulation runs.\n\n', ...
    numel(sweepDefs), totalPoints, nSeeds, totalPoints*nSeeds*2);

%% ---------------- Run every sweep (resumable per-sweep checkpoint) ------
tGrand = tic;
for s = 1:numel(sweepDefs)
    localRunOneSweep(sweepDefs(s), sweepSeeds, ctrlBase, aiPredictFcn);
end
fprintf('\nALL SWEEPS COMPLETE in %.1f min.\n', toc(tGrand)/60);

%% ---------------- Manifest (provenance) ----------------
manifestFile = sprintf('StageA4_RobustnessSweep_Manifest_%s.txt', datestr(now,'yyyymmdd'));
fid = fopen(manifestFile, 'w');
fprintf(fid, 'StageA4 Robustness/Generalization Sweep -- DESCRIPTIVE, NON-CONFIRMATORY\n');
fprintf(fid, 'Generated: %s\n\n', datestr(now,31));
fprintf(fid, 'Lock hashes used (frozen controller/model/engine/core protocol only):\n');
fprintf(fid, '  %s\n  %s\n  %s\n  %s\n\n', EXPECTED_CONTROL_LOCK_HASH, EXPECTED_MODELVAL_LOCK_HASH, ...
    EXPECTED_ENGINE_HASH, EXPECTED_CORE_LOCK_HASH);
fprintf(fid, 'Sweep seed pool: %d-%d (n=%d), reused identically across every sweep/grid point.\n\n', ...
    sweepSeeds(1), sweepSeeds(end), nSeeds);
for s = 1:numel(sweepDefs)
    fprintf(fid, 'Sweep %d: %s\n  Grid: %s\n', s, sweepDefs(s).name, strjoin(sweepDefs(s).gridLabels, ', '));
end
fclose(fid);
fprintf('Saved manifest: %s\n', manifestFile);

%% ================= Local helper functions =================
function localRunOneSweep(sweepDef, sweepSeeds, ctrlBase, aiPredictFcn)
    name = sweepDef.name;
    grid = sweepDef.gridValues;
    nGrid = numel(grid);
    nSeeds = numel(sweepSeeds);
    totalIter = nGrid * nSeeds;

    checkpointFile = sprintf('StageA4_Sweep_%s_Checkpoint.mat', name);
    csvFile = sprintf('StageA4_Sweep_%s_PerSeed_Results.csv', name);

    Arm = strings(0,1); GridIdx = zeros(0,1); GridLabel = strings(0,1);
    Seed = zeros(0,1); HOperUser = zeros(0,1); PPcount = zeros(0,1);
    HOcount = zeros(0,1); FailCount = zeros(0,1); RLFrate = zeros(0,1);
    Outage = zeros(0,1); P05 = zeros(0,1); Exposure = zeros(0,1);

    startLi = 1;
    if exist(checkpointFile, 'file') == 2
        ckpt = load(checkpointFile);
        assert(isequal(ckpt.sweepSeeds, sweepSeeds) && isequal(ckpt.nGrid, nGrid), ...
            'Existing checkpoint for sweep %s does not match current definition. Move it aside.', name);
        Arm = ckpt.Arm; GridIdx = ckpt.GridIdx; GridLabel = ckpt.GridLabel;
        Seed = ckpt.Seed; HOperUser = ckpt.HOperUser; PPcount = ckpt.PPcount;
        HOcount = ckpt.HOcount; FailCount = ckpt.FailCount; RLFrate = ckpt.RLFrate;
        Outage = ckpt.Outage; P05 = ckpt.P05; Exposure = ckpt.Exposure;
        startLi = ckpt.lastCompletedLi + 1;
        fprintf('[%s] Resuming at iteration %d/%d.\n', name, startLi, totalIter);
    else
        fprintf('[%s] Starting fresh: %d grid points x %d seeds = %d iterations.\n', name, nGrid, nSeeds, totalIter);
    end

    for li = startLi:totalIter
        gridIdx = floor((li-1)/nSeeds) + 1;
        seedIdx = mod(li-1, nSeeds) + 1;
        seed = sweepSeeds(seedIdx);
        gridValue = grid{gridIdx};
        gridLabel = sweepDef.gridLabels{gridIdx};

        [physParams, ctrl] = localApplySweepOverride(localBaselinePhysParams(ctrlBase), ctrlBase, name, gridValue);
        [kpiStatic, kpiAI] = localRunPairedSeed(seed, physParams, ctrl, aiPredictFcn);

        Arm(end+1,1) = "OptimizedStaticA3_Comparator"; %#ok<AGROW>
        GridIdx(end+1,1) = gridIdx; GridLabel(end+1,1) = gridLabel; Seed(end+1,1) = seed; %#ok<AGROW>
        HOperUser(end+1,1) = kpiStatic.hoPerUser; PPcount(end+1,1) = kpiStatic.ppCount; %#ok<AGROW>
        HOcount(end+1,1) = kpiStatic.hoCount; FailCount(end+1,1) = kpiStatic.failCount; %#ok<AGROW>
        RLFrate(end+1,1) = kpiStatic.rlfRate; Outage(end+1,1) = kpiStatic.outagePct; %#ok<AGROW>
        P05(end+1,1) = kpiStatic.p05dB; Exposure(end+1,1) = kpiStatic.activeUEhours; %#ok<AGROW>

        Arm(end+1,1) = "AI_A_Frozen_DeltaHmax_0.75"; %#ok<AGROW>
        GridIdx(end+1,1) = gridIdx; GridLabel(end+1,1) = gridLabel; Seed(end+1,1) = seed; %#ok<AGROW>
        HOperUser(end+1,1) = kpiAI.hoPerUser; PPcount(end+1,1) = kpiAI.ppCount; %#ok<AGROW>
        HOcount(end+1,1) = kpiAI.hoCount; FailCount(end+1,1) = kpiAI.failCount; %#ok<AGROW>
        RLFrate(end+1,1) = kpiAI.rlfRate; Outage(end+1,1) = kpiAI.outagePct; %#ok<AGROW>
        P05(end+1,1) = kpiAI.p05dB; Exposure(end+1,1) = kpiAI.activeUEhours; %#ok<AGROW>

        fprintf('  [%s] grid=%s seed=%d (iter %d/%d) done.\n', name, gridLabel, seed, li, totalIter);

        lastCompletedLi = li; %#ok<NASGU>
        save(checkpointFile, 'Arm','GridIdx','GridLabel','Seed','HOperUser','PPcount','HOcount', ...
            'FailCount','RLFrate','Outage','P05','Exposure','lastCompletedLi','sweepSeeds','nGrid');
    end

    SweepName = repmat(string(name), numel(Arm), 1);
    perSeedTable = table(SweepName, GridIdx, GridLabel, Arm, Seed, HOperUser, PPcount, HOcount, ...
        FailCount, RLFrate, Outage, P05, Exposure, 'VariableNames', {'SweepName','GridIndex', ...
        'GridLabel','Arm','Seed','HOperUser','PPcount','HOcount','FailCount', ...
        'RLFrate_per1000UEh','Outage_pct','P05_dB','Exposure_UEhours'});
    writetable(perSeedTable, csvFile);
    fprintf('[%s] COMPLETE. Saved %s.\n\n', name, csvFile);

    if exist(checkpointFile, 'file') == 2
        delete(checkpointFile);
    end
end

function physParams = localBaselinePhysParams(ctrl)
    physParams = struct();
    physParams.gridSize = 500;
    physParams.numMacroCells = 3;
    physParams.numSmallCells = 10;
    physParams.totalBS = physParams.numMacroCells + physParams.numSmallCells;
    physParams.numUsers = 100;
    physParams.macroPower = 46;
    physParams.smallPower = 30;
    physParams.carrierFreqGHz = 3.5;
    physParams.bandwidth = 10e6;
    physParams.noiseFigure = 9;
    physParams.noiseDensity = -174;
    physParams.ueHeight = 1.5;
    physParams.macroHeight = 25;
    physParams.smallHeight = 10;
    physParams.shadowingStdMacro = 6;
    physParams.shadowingStdSmall = 7.82;
    physParams.decorrDistanceMacro = 50;
    physParams.decorrDistanceSmall = 13;
    physParams.simulationTime = ctrl.SIM_TIME;
    physParams.timeStep = ctrl.TIME_STEP;
    physParams.numSteps = round(physParams.simulationTime / physParams.timeStep);
    physParams.minTimeBetweenHO = 2;
    physParams.sinrThreshold = -4;
    physParams.randomFailureRate = 0.01;
    physParams.failurePenalty = 3;
    physParams.pingPongPenalty = 3;
    physParams.pingPongTimeWindow = 5;
    physParams.a3Offset = 3;
end

function [physOut, ctrlOut] = localApplySweepOverride(physIn, ctrlIn, sweepName, gridValue)
    physOut = physIn;
    ctrlOut = ctrlIn;
    switch sweepName
        case 'NumUsers'
            physOut.numUsers = gridValue;
        case 'NumMacroCells'
            physOut.numMacroCells = gridValue;
            physOut.totalBS = physOut.numMacroCells + physOut.numSmallCells;
        case 'NumSmallCells'
            physOut.numSmallCells = gridValue;
            physOut.totalBS = physOut.numMacroCells + physOut.numSmallCells;
            physOut.minSmallToSmallDistance = 40;
            physOut.minMacroToSmallDistance = 75;
        case 'SpeedProfile'
            physOut.speedProfile = gridValue;
        case 'TTT'
            ctrlOut.TTT_LOCKED = gridValue;
        case 'Hbase'
            ctrlOut.H_BASE = gridValue;
        case 'ShadowingSeverity'
            physOut.shadowingStdMacro = 6 * gridValue;
            physOut.shadowingStdSmall = 7.82 * gridValue;
        otherwise
            error('localApplySweepOverride:unknown', 'Unknown sweep name: %s', sweepName);
    end
end

function [kpiStatic, kpiAI] = localRunPairedSeed(seed, physParams, ctrl, aiPredictFcn)
    rng(seed, 'twister');
    [bsPositions, bsTypes] = deployBaseStations(physParams);
    trajectories = generateUserPaths(physParams);

    numSteps = physParams.numSteps;
    numUsers = physParams.numUsers;
    totalBS  = physParams.totalBS;

    sinrMaster = zeros(numUsers, totalBS, numSteps);
    shadowState = [];
    prevUserPositions = [];
    for t = 1:numSteps
        userPositions = squeeze(trajectories(:, t, :));
        if t == 1
            stepDistance = zeros(numUsers, 1);
        else
            stepDistance = sqrt(sum((userPositions - prevUserPositions).^2, 2));
        end
        [sinrMaster(:,:,t), shadowState] = calculateSINR(userPositions, bsPositions, bsTypes, ...
            physParams, shadowState, stepDistance);
        prevUserPositions = userPositions;
    end
    failureRandomMaster = rand(numUsers, numSteps);
    activeUEhours = numUsers * physParams.simulationTime / 3600;

    paramsComp = physParams;
    paramsComp.pureA3      = true;
    paramsComp.hysteresis  = ctrl.H_BASE;
    paramsComp.tttDuration = ctrl.TTT_LOCKED;
    resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
    kpiStatic = localComputeKPIs(resultsComp, numUsers, physParams.timeStep, activeUEhours);

    paramsAI = physParams;
    paramsAI.hysteresis   = ctrl.H_BASE;
    paramsAI.tttDuration  = ctrl.TTT_LOCKED;
    paramsAI.backboneMode = 'pureStatic';
    paramsAI.aiMode       = 'ppOnly';
    paramsAI.aiPredictFcn = aiPredictFcn;
    paramsAI.aiWindowLen  = ctrl.WINDOW_LEN;
    paramsAI.deltaHmax    = ctrl.DELTA_H_MAX;
    paramsAI.aiHystMax    = ctrl.H_MAX;
    paramsAI.logEpisodes  = false;
    resultsAI = runHandoverSimulation_v4_AIEventDriven(paramsAI, sinrMaster, failureRandomMaster);
    kpiAI = localComputeKPIs(resultsAI, numUsers, physParams.timeStep, activeUEhours);
end

function kpi = localComputeKPIs(simResults, numUsers, timeStep, activeUEhours)
    kpi = struct();
    kpi.hoCount = simResults.handoverCount;
    kpi.ppCount = simResults.pingPongCount;
    kpi.failCount = simResults.failureCount;
    kpi.hoPerUser = kpi.hoCount / numUsers;
    kpi.rlfRate = 1000 * kpi.failCount / activeUEhours;
    kpi.outagePct = computeOutagePercent(simResults.servingSinrLog, timeStep, 0, 1, 1, 'singleband');
    kpi.p05dB = computeP05SINR(simResults.servingSinrLog);
    kpi.activeUEhours = activeUEhours;
end

function localRequireHash(file, expectedHash)
    assert(exist(file, 'file') == 2, 'Required lock file missing: %s.', file);
    actualHash = localSHA256File(file);
    assert(strcmpi(actualHash, expectedHash), 'Hash mismatch for %s. Refusing to proceed.', file);
end

function hashHex = localSHA256File(filepath)
    fid = fopen(filepath, 'rb');
    assert(fid >= 0, 'Could not open %s for hashing.', filepath);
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
    q_pp = scores(1, ppIdx); q_ord = scores(1, ordIdx);
    w_pp = classWeights(ppIdx); w_ord = classWeights(ordIdx);
    Ppp = (q_pp / w_pp) / ((q_ord / w_ord) + (q_pp / w_pp));
end
