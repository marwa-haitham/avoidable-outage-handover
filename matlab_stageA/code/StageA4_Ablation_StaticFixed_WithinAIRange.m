%STAGEA4_ABLATION_STATICFIXED_WITHINAIRANGE  Ablation check: does a
%   SIMPLE fixed (non-adaptive) hysteresis value, picked from WITHIN the
%   exact range the FROZEN AI-A controller can itself reach, match or
%   beat AI-A's own performance? If yes, AI-A's dynamic LSTM adjustment
%   is not adding value beyond "just pick a slightly higher fixed
%   number." If no -- AI-A beats every fixed point in its own reachable
%   range -- that is real evidence the DYNAMIC, context-dependent
%   adjustment itself is what helps, not merely a higher average
%   operating point.
%
% WHY "WITHIN AI RANGE" MATTERS (DISCLOSED, NOT HIDDEN): the frozen AI-A
%   controller's hysteresis at any instant is H_BASE + delta, where delta
%   is bounded by DELTA_H_MAX = +/-0.75 dB and H_BASE = 3.0 dB. So AI-A
%   can NEVER produce an instantaneous hysteresis above 3.75 dB (or, if
%   delta can also go negative, below 2.25 dB). A fixed comparator value
%   OUTSIDE [2.25, 3.75] -- e.g. Static@Hbase=4.0, already run in
%   StageA4_Sweep_Hbase.m -- is NOT a fair ablation baseline, because
%   AI-A could never reach that operating point even in principle. This
%   script tests ONLY fixed values strictly inside AI-A's own reachable
%   envelope: 3.25, 3.50, 3.75 dB (the top of the range).
%
% THIS SCRIPT RUNS STATIC ONLY (pureA3=true) -- no AI-A arm. AI-A@Hbase=3
%   data for the comparison already exists in
%   StageA4_Sweep_Hbase_PerSeed_Results.csv (same 30 seeds); it is not
%   rerun here, and this script does not touch that file, the frozen
%   LSTM model, or any locked file. The final comparison (this script's
%   output merged against the existing AI-A@Hbase=3 rows) is done in a
%   separate, clearly-labeled follow-up step once this CSV exists --
%   never silently inside this script.
%
% THIS SCRIPT IS NOT A CONFIRMATORY STATISTICAL TEST.
%   Descriptive results only: per-grid-point means across the same n=30
%   paired seeds already used throughout StageA4. No bootstrap CI here
%   either -- that is computed afterward, against the merged data, with
%   the same B=10000 paired-seed-index methodology used everywhere else
%   in this project. The one confirmatory result for this thesis remains
%   StageA3_FinalConfirmatoryTest.m (seeds 601-630); nothing here revisits it.
%
% GRID CHOICE, DISCLOSED NOT HIDDEN: Hbase = [3.25, 3.50, 3.75] dB.
%   Reasoning: these three points evenly subdivide AI-A's own reachable
%   upward range [3.00, 3.75] into quarters (3.00 -> 3.25 -> 3.50 -> 3.75
%   -> implicitly 4.00, though 4.00 itself is already covered by the
%   existing Hbase sweep and is OUTSIDE AI-A's range, kept separate).
%   3.00 and 4.00 are NOT rerun here -- they already exist in
%   StageA4_Sweep_Hbase_PerSeed_Results.csv.
%
% REQUIRED LOCKS: this script runs ONLY the Static comparator, so it does
%   NOT load or touch the frozen LSTM model (StageA1_PPRisk_LSTM_Model.mat)
%   or the AI control-law lock at all. It still gates on the engine and
%   core-protocol locks, since it reuses the same simulation engine and
%   seed-pool rules:
%   1) Core_Protocol_LOCKED_20261115.txt
%   2) runHandoverSimulation_v4_AIEventDriven.m (engine hash)
%
% SEED POOL: 800001-800030 (n=30) -- the EXACT same seed pool/order as
%   every other StageA4 script, so that rng(seed,'twister') regenerates
%   byte-identical trajectories/SINR/failure draws to the ones already
%   used for AI-A@Hbase=3 in the existing Hbase sweep -- making this a
%   genuinely paired comparison against that existing data, with no need
%   to rerun AI-A.
% =========================================================================

clear; clc;

fprintf('================================================================\n');
fprintf(' StageA4_Ablation_StaticFixed_WithinAIRange -- DESCRIPTIVE / NON-CONFIRMATORY\n');
fprintf(' Static-only runs at Hbase = 3.25, 3.50, 3.75 dB -- strictly INSIDE\n');
fprintf(' the frozen AI-A controller''s own reachable range [3.00, 3.75] dB.\n');
fprintf(' No AI-A arm run here -- AI-A@Hbase=3 data already exists in\n');
fprintf(' StageA4_Sweep_Hbase_PerSeed_Results.csv (same seeds). Comparison\n');
fprintf(' against that file is done afterward, as a separate labeled step.\n');
fprintf('================================================================\n\n');

%% ---------------- HARD LOCK GATES (engine + core protocol only) --------
EXPECTED_ENGINE_HASH    = '8ebe40d691c9179576a303c8b330c21ef763cbbbbdbbd21f0de9d7a49df16584';
EXPECTED_CORE_LOCK_HASH = 'e20021d08b88a3ef8bc585bf2e7b3cd840c9d2962e46339b3e8be13be4981c53';

localRequireHash('runHandoverSimulation_v4_AIEventDriven.m', EXPECTED_ENGINE_HASH);
localRequireHash('Core_Protocol_LOCKED_20261115.txt', EXPECTED_CORE_LOCK_HASH);
fprintf('LOCK GATES PASSED (Engine, Core Protocol). No AI model loaded -- Static-only run.\n\n');

%% ---------------- Frozen constants referenced (not fed to AI here) -----
TTT_LOCKED = 1.024;  % shared TTT, held at baseline exactly as in Hbase sweep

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
grid      = [3.25, 3.50, 3.75];
gridLabel = {'3.25', '3.50', '3.75 (top of AI-A range)'};
nGrid = numel(grid);

fprintf('Sweep: fixed Static hysteresis (Hbase, dB) = %s\n', mat2str(grid));
fprintf('(numMacroCells=3, numSmallCells=10, numUsers=100, speedProfile=pedestrian,\n');
fprintf(' TTT=1.024s all fixed at baseline, matching the Hbase sweep exactly.)\n');
fprintf('n=%d seeds x %d grid points x 1 arm (Static only) = %d simulation runs.\n\n', nSeeds, nGrid, nSeeds*nGrid);

%% ---------------- Baseline physical/topology/radio parameters ----------
basePhysParams = struct();
basePhysParams.gridSize      = 500;
basePhysParams.numMacroCells = 3;
basePhysParams.numSmallCells = 10;
basePhysParams.totalBS       = 3 + 10;
basePhysParams.numUsers      = 100;
basePhysParams.speedProfile   = "pedestrian";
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
basePhysParams.simulationTime = 1000;
basePhysParams.timeStep       = 0.032;
basePhysParams.numSteps       = round(basePhysParams.simulationTime / basePhysParams.timeStep);
basePhysParams.minTimeBetweenHO   = 2;
basePhysParams.sinrThreshold      = -4;
basePhysParams.randomFailureRate  = 0.01;
basePhysParams.failurePenalty     = 3;
basePhysParams.pingPongPenalty    = 3;
basePhysParams.pingPongTimeWindow = 5;
basePhysParams.a3Offset           = 3;

activeUEhours = basePhysParams.numUsers * basePhysParams.simulationTime / 3600;

%% ---------------- Resumable sweep (Static only) ----------------
checkpointFile = 'StageA4_AblationStaticFixed_Checkpoint.mat';
csvFile        = 'StageA4_Ablation_StaticFixed_PerSeed_Results.csv';
totalIter = nGrid * nSeeds;

GridValue = zeros(0,1); GridLabelCol = strings(0,1); Seed = zeros(0,1);
HOperUser = zeros(0,1); PPcount = zeros(0,1); HOcount = zeros(0,1);
FailCount = zeros(0,1); RLFrate = zeros(0,1); Outage = zeros(0,1);
P05 = zeros(0,1); Exposure = zeros(0,1);

startLi = 1;
if exist(checkpointFile, 'file') == 2
    ckpt = load(checkpointFile);
    assert(isequal(ckpt.sweepSeeds, sweepSeeds) && isequal(ckpt.grid, grid), ...
        'Existing checkpoint does not match this sweep''s definition. Move it aside; do not overwrite silently.');
    GridValue = ckpt.GridValue; GridLabelCol = ckpt.GridLabelCol; Seed = ckpt.Seed;
    HOperUser = ckpt.HOperUser; PPcount = ckpt.PPcount; HOcount = ckpt.HOcount;
    FailCount = ckpt.FailCount; RLFrate = ckpt.RLFrate; Outage = ckpt.Outage;
    P05 = ckpt.P05; Exposure = ckpt.Exposure;
    startLi = ckpt.lastCompletedLi + 1;
    fprintf('Matching checkpoint found; resuming at iteration %d/%d.\n\n', startLi, totalIter);
end

tAll = tic;
for li = startLi:totalIter
    gridIdx = floor((li-1)/nSeeds) + 1;
    seedIdx = mod(li-1, nSeeds) + 1;
    seed = sweepSeeds(seedIdx);
    hVal = grid(gridIdx);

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
    paramsComp.hysteresis  = hVal;
    paramsComp.tttDuration = TTT_LOCKED;
    resultsComp = runHandoverSimulation_v4_AIEventDriven(paramsComp, sinrMaster, failureRandomMaster);
    kpi = localComputeKPIs(resultsComp, numUsers, physParams.timeStep, activeUEhours);

    GridValue(end+1,1) = hVal; GridLabelCol(end+1,1) = gridLabel{gridIdx}; Seed(end+1,1) = seed; %#ok<AGROW>
    HOperUser(end+1,1) = kpi.hoPerUser; PPcount(end+1,1) = kpi.ppCount; %#ok<AGROW>
    HOcount(end+1,1) = kpi.hoCount; FailCount(end+1,1) = kpi.failCount; %#ok<AGROW>
    RLFrate(end+1,1) = kpi.rlfRate; Outage(end+1,1) = kpi.outagePct; %#ok<AGROW>
    P05(end+1,1) = kpi.p05dB; Exposure(end+1,1) = kpi.activeUEhours; %#ok<AGROW>

    fprintf('  Static Hbase=%.2fdB, seed=%d (iter %d/%d) done.\n', hVal, seed, li, totalIter);

    lastCompletedLi = li; %#ok<NASGU>
    save(checkpointFile, 'GridValue','GridLabelCol','Seed','HOperUser','PPcount','HOcount', ...
        'FailCount','RLFrate','Outage','P05','Exposure','lastCompletedLi','sweepSeeds','grid');
end
totalElapsed = toc(tAll);
fprintf('\nAll %d iterations complete in %.1f min.\n', totalIter, totalElapsed/60);

%% ---------------- Output CSV ----------------
Arm = repmat("OptimizedStaticA3_FixedAblation", numel(GridValue), 1);
perSeedTable = table(GridValue, GridLabelCol, Arm, Seed, HOperUser, PPcount, HOcount, ...
    FailCount, RLFrate, Outage, P05, Exposure, 'VariableNames', {'Hbase', ...
    'GridLabel','Arm','Seed','HOperUser','PPcount','HOcount','FailCount', ...
    'RLFrate_per1000UEh','Outage_pct','P05_dB','Exposure_UEhours'});
writetable(perSeedTable, csvFile);
fprintf('Saved: %s\n', csvFile);
fprintf('\nNEXT STEP (not done by this script): merge this CSV with the\n');
fprintf('existing StageA4_Sweep_Hbase_PerSeed_Results.csv (Hbase==3 AI-A rows)\n');
fprintf('to compare AI-A@3 against Static@3.25/3.50/3.75 -- all within AI-A''s\n');
fprintf('own reachable range. Send both CSVs back for that comparison.\n');

if exist(checkpointFile, 'file') == 2
    delete(checkpointFile);
end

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
