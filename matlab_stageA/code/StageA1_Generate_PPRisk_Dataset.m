%STAGEA1_GENERATE_PPRISK_DATASET  Step A1c (part 1): generate labeled
%   training data for the P_pp-only LSTM, per AI_Development_LOCKED_
%   20261110.txt (SHA-256 eb56da27961ca9ed8ec43349c148442ca8fb21bcfd7f4
%   688158f495d4518123f) and StageA1_Decision_Revision_20261110.txt.
%
% WHY BACKBONE-ONLY, NOT THE TRAINED MODEL: the P_pp LSTM does not exist
% yet -- its training data must come from how episodes naturally unfold
% under Optimized Static A3's own backbone (H_base=3dB, TTT=1.024s,
% backboneMode='pureStatic'), using the SAME episode state machine and
% six-state taxonomy Design A uses at inference time (so training labels
% match deployment-time episode semantics exactly). Implemented via
% runHandoverSimulation_v4_AIEventDriven.m's params.aiDataGenerationMode
% = true (NOT a supervisor-decided design item -- an engineering
% necessity, documented in that file's own header comments).
%
% SEED-POOL WALL (B1, GATES STAGE A1 -- AI_Development_LOCKED_20261110.txt):
%   Training            : seeds 10001-10085  -> StageA1_PPRisk_Training.mat
%   Internal validation : seeds 10086-10100  -> StageA1_PPRisk_InternalVal.mat
%   NEITHER pool may ever include 500001-500030 (Model-Validation),
%   401-425 (Independent pilot), or 601-700 (confirmatory Test) --
%   this script does not even reference those ranges, by construction.
%
% P_pp LABEL RULE (AI_Development_LOCKED_20261110.txt / Experiment_
%   Protocol_v2.10.txt Section 7's P_pp labeling definition): among
%   "completed" episodes (episodeLog end-reason=1) WITH sufficient
%   history (historyAvailable=1) ONLY:
%     eventLog outcome 0 (ordinary successful HO) -> label 'Ordinary' (0)
%     eventLog outcome 1 (ping-pong successful HO) -> label 'PingPong' (1)
%     eventLog outcome 2 or 3 (SINR-/random-driven HOF)  -> EXCLUDED
%   Every other episode end-reason (2 A3-broken, 3 candidate-changed,
%   4 ttt-expired-revalidation-failed, 5 simulation-ended-censored,
%   6 AI-screened-out) -> EXCLUDED. Never coded as 0.
%
% OUTPUT per pool: X (Nx1 cell, each 2xWINDOW_LEN double: row1=serving
%   SINR, row2=candidate SINR, dB, ending at the episode's OPEN step --
%   the SAME window convention the engine itself uses at inference time)
%   and Y (Nx1 categorical, {'Ordinary','PingPong'}), plus a provenance
%   struct (seeds used, class counts, generation date).

clear; clc;

WINDOW_LEN = 92;          % B11 lock
H_BASE     = 3;           % dB, Optimized Static A3 (Stage A0)
TTT_LOCKED = 1.024;       % s, Optimized Static A3 (Stage A0)
TIME_STEP  = 0.032;       % s, B11 lock (native grid, no resampling)
SIM_TIME   = 1000;        % s, unchanged project baseline

trainingSeeds  = 10001:10085;   % B1 -- LSTM training pool
internalValSeeds = 10086:10100; % B1 -- internal validation (early stopping/DeltaHmax tuning)

%% ---------------- Fixed physical/topology/radio parameters ----------------
% IDENTICAL to Stage3_Step0b_Classical_HxTTT_Grid.m's basePhysParams --
% reused, not re-derived, so this script's provenance rests on the same
% already-confirmed values (Stage A0).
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

%% ---------------- Design A / data-generation params (fixed for this run) ----------------
runParams = basePhysParams;
runParams.hysteresis          = H_BASE;
runParams.tttDuration         = TTT_LOCKED;
runParams.backboneMode        = 'pureStatic';
runParams.aiMode               = 'ppOnly';
runParams.aiDataGenerationMode = true;
runParams.aiWindowLen          = WINDOW_LEN;
runParams.aiHystMax            = 6;      % H_max, locked
runParams.logEvents            = true;
runParams.logEpisodes          = true;

%% ---------------- Generate both pools ----------------
[Xtrain, Ytrain, provTrain] = generatePool(trainingSeeds, 'Training (10001-10085)', ...
    runParams, numUsers, totalBS, WINDOW_LEN);
save('StageA1_PPRisk_Training.mat', 'Xtrain', 'Ytrain', 'provTrain');
fprintf('Saved: StageA1_PPRisk_Training.mat (%d labeled episodes: %d Ordinary, %d PingPong)\n', ...
    numel(Ytrain), sum(Ytrain=='Ordinary'), sum(Ytrain=='PingPong'));

[Xval, Yval, provVal] = generatePool(internalValSeeds, 'Internal-validation (10086-10100)', ...
    runParams, numUsers, totalBS, WINDOW_LEN);
save('StageA1_PPRisk_InternalVal.mat', 'Xval', 'Yval', 'provVal');
fprintf('Saved: StageA1_PPRisk_InternalVal.mat (%d labeled episodes: %d Ordinary, %d PingPong)\n', ...
    numel(Yval), sum(Yval=='Ordinary'), sum(Yval=='PingPong'));

fprintf('\nDone. Seed-pool wall respected: training/internal-val drawn ONLY from\n');
fprintf('10001-10100 (B1); 500001-500030 / 401-425 / 601-700 never referenced.\n');
fprintf('Next (Step A1c, part 2): StageA1_Train_PPRisk_LSTM.m.\n');

%% ===================== helper function =====================
function [X, Y, prov] = generatePool(seeds, label, runParams, numUsers, totalBS, WINDOW_LEN)
    fprintf('\n=== Generating pool: %s (%d seeds) ===\n', label, numel(seeds));
    X = {};
    Y = categorical.empty(0,1);
    countOrdinary = 0; countPingPong = 0; countExcluded = 0;

    tPool = tic;
    for si = 1:numel(seeds)
        seed = seeds(si);
        rng(seed, 'twister');
        [bsPositions, bsTypes] = deployBaseStations(runParams);
        trajectories = generateUserPaths(runParams);

        sinrMaster = zeros(numUsers, totalBS, runParams.numSteps);
        shadowState = [];
        prevUserPositions = [];
        for t = 1:runParams.numSteps
            userPositions = squeeze(trajectories(:, t, :));
            if t == 1
                stepDistance = zeros(numUsers, 1);
            else
                stepDistance = sqrt(sum((userPositions - prevUserPositions).^2, 2));
            end
            [sinrMaster(:, :, t), shadowState] = calculateSINR(userPositions, bsPositions, bsTypes, runParams, shadowState, stepDistance);
            prevUserPositions = userPositions;
        end
        failureRandomMaster = rand(numUsers, runParams.numSteps);

        results = runHandoverSimulation_v4_AIEventDriven(runParams, sinrMaster, failureRandomMaster);

        epLog = results.episodeLog;     % [user, candBs, openStep, closeStep, endReason, Ppp, historyAvail]
        evLog = results.eventLog;       % [user, time, servingBs, candidateBs, outcome]

        completed = epLog(epLog(:,5) == 1 & epLog(:,7) == 1, :); % completed AND historyAvailable
        for r = 1:size(completed, 1)
            u        = completed(r, 1);
            candBs   = completed(r, 2);
            openStep = completed(r, 3);
            closeStep= completed(r, 4);

            evMatch = evLog(evLog(:,1)==u & evLog(:,2)==closeStep, :);
            if isempty(evMatch)
                continue; % defensive -- should not happen if engine logging is consistent
            end
            outcome = evMatch(1, 5);
            servingBs = evMatch(1, 3);

            if outcome == 0 || outcome == 1
                sWin = sinrMaster(u, servingBs, openStep-WINDOW_LEN+1:openStep);
                cWin = sinrMaster(u, candBs,     openStep-WINDOW_LEN+1:openStep);
                seq  = [sWin(:)'; cWin(:)'];
                X{end+1, 1} = seq; %#ok<AGROW>
                if outcome == 0
                    Y(end+1, 1) = categorical({'Ordinary'}); %#ok<AGROW>
                    countOrdinary = countOrdinary + 1;
                else
                    Y(end+1, 1) = categorical({'PingPong'}); %#ok<AGROW>
                    countPingPong = countPingPong + 1;
                end
            else
                countExcluded = countExcluded + 1; % HOF -- excluded, never labeled 0
            end
        end

        excludedNonCompleted = size(epLog,1) - size(completed,1);
        countExcluded = countExcluded + excludedNonCompleted;

        clear sinrMaster trajectories failureRandomMaster bsPositions bsTypes results;
        if mod(si, 10) == 0 || si == numel(seeds)
            fprintf('  seed %5d (%d/%d) done -- running totals: Ordinary=%d PingPong=%d Excluded=%d\n', ...
                seed, si, numel(seeds), countOrdinary, countPingPong, countExcluded);
        end
    end
    elapsed = toc(tPool);

    prov = struct('seeds', seeds, 'label', label, 'windowLen', WINDOW_LEN, ...
        'countOrdinary', countOrdinary, 'countPingPong', countPingPong, ...
        'countExcluded', countExcluded, 'generatedDate', datestr(now), ...
        'elapsedSeconds', elapsed);
    fprintf('Pool "%s" complete in %.1f s: %d Ordinary, %d PingPong, %d excluded.\n', ...
        label, elapsed, countOrdinary, countPingPong, countExcluded);
end
