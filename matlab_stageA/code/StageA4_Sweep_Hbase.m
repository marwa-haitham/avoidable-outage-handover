%STAGEA4_SWEEP_HBASE  Descriptive stability check of the FROZEN AI-A
%   controller's RELATIVE improvement over the Static comparator, as the
%   shared hysteresis starting point (Hbase) that BOTH arms are built on
%   top of is varied. Topology, user count, and speed profile are all
%   held fixed at the exact Core_Protocol_LOCKED/StageA3 baseline.
%
% WHY THIS SWEEP IS A DIFFERENT KIND FROM THE OTHER FOUR (DISCLOSED, NOT
%   HIDDEN): NumMacroCells/NumSmallCells/NumUsers/SpeedProfile all varied
%   an ENVIRONMENT condition while the controller itself stayed identical.
%   Hbase is not an environment condition -- it is the shared hysteresis
%   starting point that is handed to BOTH arms:
%     paramsComp.hysteresis = <swept value>   (pure-A3 Static comparator)
%     paramsAI.hysteresis   = <swept value>   (AI-A: same starting point,
%                                               then the FROZEN LSTM adds
%                                               its own bounded delta on
%                                               top, exactly as always)
%   So this script does NOT retrain, reselect, or in any way touch the
%   frozen LSTM weights, DELTA_H_MAX (0.75), H_MAX (6.0), TTT_LOCKED
%   (1.024), or WINDOW_LEN (92) -- every one of those stays byte-identical
%   and hash-gated exactly as in every other locked script. Only the
%   shared numeric input "hysteresis" (previously the fixed constant
%   H_BASE=3.0 for both arms) becomes the swept grid variable. This is
%   mechanically the same kind of operation as sweeping numMacroCells:
%   one field of physParams-like input changes, nothing frozen is edited.
%
% PURPOSE: answer "does the AI-A controller's improvement over the Static
%   comparator stay in the SAME direction and roughly the SAME size if
%   the common hysteresis starting point they both share had been picked
%   differently?" -- i.e. a stability/robustness check on the conclusion
%   itself, not a search for a 'better' Hbase value. This script makes
%   NO claim about which Hbase is best and does NOT change which value
%   (3.0 dB) the officially frozen/locked AI-A controller uses anywhere
%   else in this project.
%
% THIS SCRIPT IS NOT A CONFIRMATORY STATISTICAL TEST.
%   Descriptive results only: per-grid-point, per-arm means across n=30
%   paired seeds. No bootstrap CI, no UCB/LCB, no PASS/FAIL/WIN verdict.
%   The one confirmatory result for this thesis remains
%   StageA3_FinalConfirmatoryTest.m (seeds 601-630); nothing here revisits it.
%
% GRID CHOICE, DISCLOSED NOT HIDDEN: Hbase = [1.0, 2.0, 3.0 (baseline),
%   4.0, 5.0] dB. Reasoning:
%     (a) symmetric around the official baseline value (3.0 dB), same
%         "baseline sits in the middle of the grid" convention used by
%         the NumSmallCells/NumUsers sweeps;
%     (b) stays within the range of hysteresis/A3-offset values commonly
%         tested in the handover self-optimization literature (typically
%         0-10 dB, e.g. Jansen et al., "Handover Parameter Optimization
%         in LTE Self-Organizing Networks");
%     (c) the top of the grid (5.0 dB) leaves at least 1.0 dB of headroom
%         below H_MAX=6.0 dB, so the AI-A controller's own upward
%         adjustment (bounded by DELTA_H_MAX=+0.75 dB) is NEVER clipped
%         by the H_MAX ceiling at any grid point (worst case 5.0+0.75=
%         5.75 < 6.0). This keeps the AI's adjustment mechanism behaving
%         in-kind across the whole grid, so the comparison is not
%         confounded by ceiling-clipping artifacts at the high end.
%   If a wider or different grid is wanted, change the `grid` line below
%   and re-run -- nothing else in this script depends on these exact
%   values.
%
% REQUIRED LOCKS (frozen controller/model/engine/core protocol; the
%   Amendment/Addendum are NOT required -- they concern only the
%   n_final=30 sample-size decision for the PRIMARY confirmatory test):
%   1) AI_ControlLaw_LOCKED_20261115.txt
%   2) AI_ModelValidation_LOCKED_20261115.txt
%   3) Core_Protocol_LOCKED_20261115.txt
%
% SEED POOL: 800001-800030 (n=30), new, non-confirmatory, walled off
%   from every training/validation/pilot/test/classical-grid pool.
%   (Same 30 seed VALUES as the other StageA4 sweeps -- a deliberate
%   paired design, not an accidental reuse.)
%
% AUTO-CHART: this script also produces its own quick-look PNG directly
%   (localBuildAndSaveCharts, below) -- mean +/- SD across the n=30 seeds
%   per grid point per arm, for all 5 KPIs plus the headline relative
%   PP% reduction. This keeps the figure's origin as this script's own
%   output, not a separately AI-built image.
% =========================================================================

clear; clc;

fprintf('================================================================\n');
fprintf(' StageA4_Sweep_Hbase -- DESCRIPTIVE / NON-CONFIRMATORY\n');
fprintf(' No CI, no UCB/LCB, no PASS/FAIL. One confirmatory result exists:\n');
fprintf(' StageA3_FinalConfirmatoryTest (seeds 601-630). Not revisited here.\n');
fprintf(' This sweep varies the SHARED hysteresis starting point handed to\n');
fprintf(' BOTH arms -- the frozen LSTM weights/DeltaHmax/Hmax/TTT/Window\n');
fprintf(' are untouched and still hash-gated below.\n');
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

%% ---------------- Frozen controller constants (never changed here) -----
%   NOTE: H_BASE below is kept ONLY as the labeled reference point for the
%   grid (it is not fed into the simulation calls in this script -- the
%   swept grid value is used instead, for BOTH arms, in its place). All
%   other constants are frozen and used exactly as in every other script.
H_BASE_OFFICIAL_BASELINE = 3.0;  % reference label only, see note above
TTT_LOCKED  = 1.024;
H_MAX       = 6.0;
WINDOW_LEN  = 92;
TIME_STEP   = 0.032;
SIM_TIME    = 1000;
DELTA_H_MAX = 0.75;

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

%% ---------------- Sweep seed pool (new, non-confirmatory) ---------------
sweepSeeds = 800001:800030;
assert(isempty(intersect(sweepSeeds, 10001:10100)),  'Overlaps training/internal-validation seeds.');
assert(isempty(intersect(sweepSeeds, 500001:500060)),'Overlaps model-validation/development seeds.');
assert(isempty(intersect(sweepSeeds, 401:425)),       'Overlaps Independent Pilot seeds.');
assert(isempty(intersect(sweepSeeds, 601:700)),       'Overlaps Final Test seeds (601-700) -- FORBIDDEN.');
assert(isempty(intersect(sweepSeeds, 101:130)),       'Overlaps classical grid-selection seeds.');
assert(isempty(intersect(sweepSeeds, 9999)),          'Overlaps feasibility-only seed.');
assert(isempty(intersect(sweepSeeds, 20001:20030)),   'Overlaps withdrawn/permanently-ineligible seeds.');
nSeeds = numel(sweepSeeds);

%% ---------------- The ONE swept parameter (numeric, dB) ----------------
grid      = [1.0, 2.0, 3.0, 4.0, 5.0];
gridLabel = {'1.0', '2.0', '3.0 (baseline)', '4.0', '5.0'};
nGrid = numel(grid);

fprintf('Sweep: shared hysteresis starting point (Hbase, dB) = %s\n', mat2str(grid));
fprintf('(numMacroCells=3, numSmallCells=10, numUsers=100, speedProfile=pedestrian all fixed at baseline.)\n');
fprintf('n=%d seeds x %d grid points x 2 arms = %d simulation runs.\n\n', nSeeds, nGrid, nSeeds*nGrid*2);

%% ---------------- Baseline physical/topology/radio parameters ----------
numMacroCellsBase = 3;   % HELD FIXED throughout this sweep
numSmallCellsBase = 10;  % HELD FIXED throughout this sweep
numUsersBase      = 100; % HELD FIXED throughout this sweep

basePhysParams = struct();
basePhysParams.gridSize      = 500;
basePhysParams.numMacroCells = numMacroCellsBase;
basePhysParams.numSmallCells = numSmallCellsBase;
basePhysParams.totalBS       = numMacroCellsBase + numSmallCellsBase;
basePhysParams.numUsers      = numUsersBase;
basePhysParams.speedProfile   = "pedestrian"; % HELD FIXED (baseline), explicit not implicit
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

activeUEhours = numUsersBase * SIM_TIME / 3600; % numUsers fixed in this sweep

%% ---------------- Resumable paired sweep ----------------
checkpointFile = 'StageA4_Hbase_Checkpoint.mat';
csvFile        = 'StageA4_Sweep_Hbase_PerSeed_Results.csv';
totalIter = nGrid * nSeeds;

Arm = strings(0,1); GridValue = zeros(0,1); GridLabelCol = strings(0,1);
Seed = zeros(0,1); HOperUser = zeros(0,1); PPcount = zeros(0,1);
HOcount = zeros(0,1); FailCount = zeros(0,1); RLFrate = zeros(0,1);
Outage = zeros(0,1); P05 = zeros(0,1); Exposure = zeros(0,1);

startLi = 1;
if exist(checkpointFile, 'file') == 2
    ckpt = load(checkpointFile);
    assert(isequal(ckpt.sweepSeeds, sweepSeeds) && isequal(ckpt.grid, grid), ...
        'Existing checkpoint does not match this sweep''s definition. Move it aside; do not overwrite silently.');
    Arm = ckpt.Arm; GridValue = ckpt.GridValue; GridLabelCol = ckpt.GridLabelCol;
    Seed = ckpt.Seed; HOperUser = ckpt.HOperUser; PPcount = ckpt.PPcount;
    HOcount = ckpt.HOcount; FailCount = ckpt.FailCount; RLFrate = ckpt.RLFrate;
    Outage = ckpt.Outage; P05 = ckpt.P05; Exposure = ckpt.Exposure;
    startLi = ckpt.lastCompletedLi + 1;
    fprintf('Matching checkpoint found; resuming at iteration %d/%d.\n\n', startLi, totalIter);
end

tAll = tic;
for li = startLi:totalIter
    gridIdx = floor((li-1)/nSeeds) + 1;
    seedIdx = mod(li-1, nSeeds) + 1;
    seed = sweepSeeds(seedIdx);
    hBaseVal = grid(gridIdx); % the ONE swept parameter here, shared by both arms

    physParams = basePhysParams;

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

    paramsComp = physParams;
    paramsComp.pureA3      = true;
    paramsComp.hysteresis  = hBaseVal;   % <-- swept value, Static arm
    paramsComp.tttDuration = TTT_LOCKED;
    resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
    kpiStatic = localComputeKPIs(resultsComp, numUsers, TIME_STEP, activeUEhours);

    paramsAI = physParams;
    paramsAI.hysteresis   = hBaseVal;    % <-- same swept value, AI-A arm's shared starting point
    paramsAI.tttDuration  = TTT_LOCKED;
    paramsAI.backboneMode = 'pureStatic';
    paramsAI.aiMode       = 'ppOnly';
    paramsAI.aiPredictFcn = aiPredictFcn;
    paramsAI.aiWindowLen  = WINDOW_LEN;
    paramsAI.deltaHmax    = DELTA_H_MAX; % frozen, unchanged
    paramsAI.aiHystMax    = H_MAX;       % frozen, unchanged
    paramsAI.logEpisodes  = false;
    resultsAI = runHandoverSimulation_v4_AIEventDriven(paramsAI, sinrMaster, failureRandomMaster);
    kpiAI = localComputeKPIs(resultsAI, numUsers, TIME_STEP, activeUEhours);

    Arm(end+1,1) = "OptimizedStaticA3_Comparator"; %#ok<AGROW>
    GridValue(end+1,1) = hBaseVal; GridLabelCol(end+1,1) = gridLabel{gridIdx}; Seed(end+1,1) = seed; %#ok<AGROW>
    HOperUser(end+1,1) = kpiStatic.hoPerUser; PPcount(end+1,1) = kpiStatic.ppCount; %#ok<AGROW>
    HOcount(end+1,1) = kpiStatic.hoCount; FailCount(end+1,1) = kpiStatic.failCount; %#ok<AGROW>
    RLFrate(end+1,1) = kpiStatic.rlfRate; Outage(end+1,1) = kpiStatic.outagePct; %#ok<AGROW>
    P05(end+1,1) = kpiStatic.p05dB; Exposure(end+1,1) = kpiStatic.activeUEhours; %#ok<AGROW>

    Arm(end+1,1) = "AI_A_Frozen_DeltaHmax_0.75"; %#ok<AGROW>
    GridValue(end+1,1) = hBaseVal; GridLabelCol(end+1,1) = gridLabel{gridIdx}; Seed(end+1,1) = seed; %#ok<AGROW>
    HOperUser(end+1,1) = kpiAI.hoPerUser; PPcount(end+1,1) = kpiAI.ppCount; %#ok<AGROW>
    HOcount(end+1,1) = kpiAI.hoCount; FailCount(end+1,1) = kpiAI.failCount; %#ok<AGROW>
    RLFrate(end+1,1) = kpiAI.rlfRate; Outage(end+1,1) = kpiAI.outagePct; %#ok<AGROW>
    P05(end+1,1) = kpiAI.p05dB; Exposure(end+1,1) = kpiAI.activeUEhours; %#ok<AGROW>

    fprintf('  Hbase=%.1fdB, seed=%d (iter %d/%d) done.\n', hBaseVal, seed, li, totalIter);

    lastCompletedLi = li; %#ok<NASGU>
    save(checkpointFile, 'Arm','GridValue','GridLabelCol','Seed','HOperUser','PPcount','HOcount', ...
        'FailCount','RLFrate','Outage','P05','Exposure','lastCompletedLi','sweepSeeds','grid');
end
totalElapsed = toc(tAll);
fprintf('\nAll %d iterations complete in %.1f min.\n', totalIter, totalElapsed/60);

%% ---------------- Output CSV (all KPIs, long format) ----------------
perSeedTable = table(GridValue, GridLabelCol, Arm, Seed, HOperUser, PPcount, HOcount, ...
    FailCount, RLFrate, Outage, P05, Exposure, 'VariableNames', {'Hbase', ...
    'GridLabel','Arm','Seed','HOperUser','PPcount','HOcount','FailCount', ...
    'RLFrate_per1000UEh','Outage_pct','P05_dB','Exposure_UEhours'});
writetable(perSeedTable, csvFile);
fprintf('Saved: %s\n', csvFile);

if exist(checkpointFile, 'file') == 2
    delete(checkpointFile);
end

%% ---------------- Auto-generated quick-look chart (native MATLAB) -------
localBuildAndSaveCharts(perSeedTable, grid, gridLabel, 'Hbase', ...
    'StageA4_Sweep_Hbase_Charts_MATLAB.png', 'Shared hysteresis starting point, Hbase (dB)');

%% ================= Local helper functions =================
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

function localBuildAndSaveCharts(perSeedTable, gridVals, gridLabel, sweepColName, pngFile, xAxisLabelStr)
%LOCALBUILDANDSAVECHARTS  Native-MATLAB quick-look figure: mean +/- SD
%   across the n=30 seeds, per grid point, per arm, for 5 KPIs plus the
%   headline relative Ping-Pong-rate reduction. Colors match the
%   accessibility-validated categorical palette already used in this
%   project's other charts (#2a78d6 Static, #eb6834 AI-A).
    perSeedTable.Arm = string(perSeedTable.Arm);
    nGrid = numel(gridVals);
    staticMask = perSeedTable.Arm == "OptimizedStaticA3_Comparator";
    aiMask     = perSeedTable.Arm == "AI_A_Frozen_DeltaHmax_0.75";
    nSeedsActual = sum(perSeedTable.(sweepColName) == gridVals(1) & staticMask);

    ppPctAll = 100 * perSeedTable.PPcount ./ perSeedTable.HOcount;
    kpiTitles = {'Ping-Pong rate (%)', 'Handovers per user', ...
        'RLF-event-proxy rate (/1000 UE-h)', 'Outage (%)', '5th-pct serving SINR (dB)'};

    meanStatic = zeros(nGrid,5); sdStatic = zeros(nGrid,5);
    meanAI     = zeros(nGrid,5); sdAI     = zeros(nGrid,5);

    for g = 1:nGrid
        rowsG = (perSeedTable.(sweepColName) == gridVals(g));
        sMask = rowsG & staticMask; aMask = rowsG & aiMask;

        valsStatic = [ppPctAll(sMask), perSeedTable.HOperUser(sMask), ...
            perSeedTable.RLFrate_per1000UEh(sMask), perSeedTable.Outage_pct(sMask), perSeedTable.P05_dB(sMask)];
        valsAI = [ppPctAll(aMask), perSeedTable.HOperUser(aMask), ...
            perSeedTable.RLFrate_per1000UEh(aMask), perSeedTable.Outage_pct(aMask), perSeedTable.P05_dB(aMask)];

        meanStatic(g,:) = mean(valsStatic, 1); sdStatic(g,:) = std(valsStatic, 0, 1);
        meanAI(g,:)     = mean(valsAI, 1);     sdAI(g,:)     = std(valsAI, 0, 1);
    end

    colStatic  = [0.164706 0.470588 0.839216]; % #2a78d6
    colAI      = [0.921569 0.407843 0.203922]; % #eb6834
    surfaceCol = [0.988235 0.988235 0.984314]; % #fcfcfb
    axisInk    = [0.764706 0.760784 0.717647]; % #c3c2b7

    fig = figure('Color', surfaceCol, 'Position', [100 100 1500 850]);
    x = 1:nGrid;

    for k = 1:5
        subplot(2,3,k);
        hold on;
        localShadedBand(x, meanStatic(:,k)', sdStatic(:,k)', colStatic);
        localShadedBand(x, meanAI(:,k)', sdAI(:,k)', colAI);
        plot(x, meanStatic(:,k), '-o', 'Color', colStatic, 'LineWidth', 2, ...
            'MarkerFaceColor', colStatic, 'MarkerSize', 8, 'DisplayName', 'Optimized Static A3');
        plot(x, meanAI(:,k), '-o', 'Color', colAI, 'LineWidth', 2, ...
            'MarkerFaceColor', colAI, 'MarkerSize', 8, 'DisplayName', 'Frozen AI-A');
        set(gca, 'XTick', x, 'XTickLabel', gridLabel, 'Box', 'off', 'XColor', axisInk, 'YColor', axisInk);
        grid on;
        title(kpiTitles{k}, 'FontWeight', 'normal');
        xlabel(xAxisLabelStr);
        if k == 1
            legend('Location', 'best');
        end
        hold off;
    end

    subplot(2,3,6);
    relReduction = 100 * (meanStatic(:,1) - meanAI(:,1)) ./ meanStatic(:,1);
    bar(x, relReduction, 'FaceColor', colAI, 'EdgeColor', 'none');
    set(gca, 'XTick', x, 'XTickLabel', gridLabel, 'Box', 'off', 'XColor', axisInk, 'YColor', axisInk);
    grid on;
    title('Relative PP% reduction, AI-A vs Static', 'FontWeight', 'normal');
    xlabel(xAxisLabelStr);
    ylabel('Reduction (%)');

    sgtitle(sprintf('%s sweep -- mean +/- SD across n=%d seeds (descriptive, non-confirmatory)', ...
        sweepColName, nSeedsActual), 'FontWeight', 'bold');

    try
        exportgraphics(fig, pngFile, 'Resolution', 200); % needs R2020a+
    catch
        saveas(fig, pngFile); % fallback for older MATLAB releases
    end
    fprintf('Saved auto-generated chart: %s\n', pngFile);
end

function localShadedBand(x, yMean, ySD, colorRGB)
    xBand = [x, fliplr(x)];
    yBand = [yMean - ySD, fliplr(yMean + ySD)];
    fill(xBand, yBand, colorRGB, 'FaceAlpha', 0.15, 'EdgeColor', 'none', 'HandleVisibility', 'off');
end
