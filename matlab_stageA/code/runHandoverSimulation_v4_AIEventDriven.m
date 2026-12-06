function results = runHandoverSimulation_v4_AIEventDriven(params, sinrMaster, failureRandomMaster)
%RUNHANDOVERSIMULATION_V4_AIEVENTDRIVEN Classical 3GPP-style A3 engine
% (Design A, event-driven per-episode-frozen AI hysteresis) built ON TOP
% OF runHandoverSimulation_v3.m WITHOUT EDITING IT.
%
% >>> PROVENANCE / NON-NEGOTIABLE RULE (Stage A1, Step A1b --
% >>> AI_Development_LOCKED_20261110.txt, SHA-256
% >>> eb56da27961ca9ed8ec43349c148442ca8fb21bcfd7f4688158f495d4518123f):
% >>> runHandoverSimulation_v3.m is FROZEN with its Stage A0 hash
% >>> (1dbbb2b376f4e6f1ebdf45eb56a31d1e3acf30cc2220e30c90d9b78a0d0ab500)
% >>> and is NEVER edited. This file is a SEPARATE, NEW file. Its first
% >>> three branches below (pureA3 / rule-based / legacy periodic-AI) are
% >>> copied VERBATIM, line-for-line, from v3 -- not reimplemented from
% >>> memory -- specifically so that params.aiMode='off' (or the new
% >>> Design A path simply not being selected, see dispatch logic below)
% >>> reproduces v3's output byte-for-byte. See
% >>> Test_v4_vs_v3_Regression.m for the automated check of this claim --
% >>> do not trust this comment alone.
%
% >>> DISPATCH (NEW, additive only -- nothing below changes how v3's own
% >>> three modes are selected):
% >>>   params.pureA3 = true                        -> PURE A3 PATH (v3, unchanged)
% >>>   params.backboneMode='pureStatic' AND
% >>>     params.aiMode='ppOnly'                     -> NEW DESIGN A PATH (this file)
% >>>   params.aiMode absent/'off'                   -> RULE-BASED PATH (v3, unchanged)
% >>>   params.aiMode in {'ppOnly','ppAndFail'}
% >>>     WITHOUT params.backboneMode set             -> LEGACY PERIODIC AI PATH (v3, unchanged)
% >>> The new Design A path requires params.backboneMode to be explicitly
% >>> set -- this is deliberate: no existing call site (Stage 1-12, or any
% >>> v3 call) ever sets params.backboneMode, so no existing call can ever
% >>> be silently rerouted into the new path. This is the "two independent
% >>> fields" split required by Section 13 item 12 / B12 (backboneMode /
% >>> aiMode), AI_Development_LOCKED_20261110.txt.
%
% ---------------------------------------------------------------------
% >>> NEW DESIGN A PATH -- SPECIFICATION SOURCE: AI_Development_LOCKED_
% >>> 20261110.txt (B10 final model, B11 temporal design, B12 Design A,
% >>> control law), itself built on Experiment_Protocol_v2.10.txt
% >>> Section 4 (safety filter / J-score machinery, reused by analogy)
% >>> and StageA1_Decision_Revision_20261110.txt (SHA-256
% >>> 399a32fcabbc75d2ebbc8893ddc10bbebe7847b15473810fb411f803069860c1).
% >>>
% >>> Required params for this path:
% >>>   params.backboneMode = 'pureStatic'   (only value defined so far)
% >>>   params.aiMode       = 'ppOnly'
% >>>   params.aiPredictFcn          -- function handle, Ppp=f(sWin,cWin),
% >>>                                    NOT required when
% >>>                                    params.aiDataGenerationMode=true
% >>>                                    (REFACTORED 10-Nov-2026: the
% >>>                                    engine no longer calls predict()
% >>>                                    or references aiClassNames
% >>>                                    directly -- production callers
% >>>                                    wrap their trained net in this
% >>>                                    handle once; see
% >>>                                    StageA1_Train_PPRisk_LSTM.m)
% >>>   params.aiWindowLen           -- WINDOW_LEN, locked = 92 (B11)
% >>>   params.deltaHmax             -- frozen DeltaH_max in {1,2,3} dB
% >>>                                    (0 permitted only as the explicit
% >>>                                    sanity-check candidate, never as
% >>>                                    the final frozen value)
% >>>   params.aiHystMax             -- H_max, locked = 6 dB
% >>>   params.hysteresis            -- reused as H_base = 3 dB (the SAME
% >>>                                    flat backbone value as pureA3)
% >>>
% >>> EPISODE = a (user, candidate) pair for which the FLAT backbone A3
% >>> condition (backboneCondition, H_base, no previousBs-based term --
% >>> i.e. EXACTLY pureA3's hyst formula) holds. One frozen AI decision
% >>> per episode, taken once at episode-open, held (zero-order hold) for
% >>> the episode's duration -- see "DESIGN CHOICES MADE EXPLICIT BELOW,
% >>> NOT GUESSED" for the two points this file had to resolve itself
% >>> because the supervisor-approved text specifies them at the policy
% >>> level, not the line-by-line mechanics level.
% >>>
% >>> SIX-STATE EPISODE END-REASON TAXONOMY (results.episodeLog column 5):
% >>>   1 completed                     (reached post-TTT execution --
% >>>                                     success/ping-pong/HOF all land
% >>>                                     here; see eventLog for which)
% >>>   2 A3-broken                     (frozen/AI-adjusted condition
% >>>                                     stopped holding for this candidate)
% >>>   3 candidate-changed             (a DIFFERENT best-neighbor started
% >>>                                     satisfying backboneCondition
% >>>                                     while this episode was open)
% >>>   4 ttt-expired-revalidation-failed
% >>>   5 simulation-ended-censored     (still open at the last timestep)
% >>>   6 AI-screened-out               (AI's frozen, higher threshold
% >>>                                     invalidated the candidate BEFORE
% >>>                                     TTT ever started -- triggers the
% >>>                                     re-arm/latch below)
% >>>
% >>> P_pp TRAINING-LABEL RULE (for the separate data-generation script,
% >>> NOT computed in this file): among "completed" episodes ONLY, an
% >>> ordinary successful HO -> P_pp=0, a ping-pong successful HO ->
% >>> P_pp=1; HOF and every other end-reason -> excluded/censored (never
% >>> coded as 0). This file logs enough (episodeLog + eventLog, joined
% >>> on [user, closeStep]) for that script to apply this rule without
% >>> re-deriving it differently.
% >>>
% >>> RE-ARM / LATCH RULE: once a (user,candidate) pair ends an episode as
% >>> AI-screened-out, AI is not re-invoked for that same pair until
% >>> EITHER backboneCondition (the FLAT, non-AI-adjusted condition) first
% >>> turns false, OR the best-neighbor candidate changes away from the
% >>> screened one. Implemented as aiScreenLatch(u)/screenedCandidate(u)
% >>> below, checked BEFORE any episode-open logic each step.
% ---------------------------------------------------------------------
% >>> DESIGN CHOICES MADE EXPLICIT BELOW, NOT GUESSED (AI_Development_
% >>> LOCKED_20261110.txt specifies these at the policy level; this file
% >>> had to pick a specific mechanics-level implementation to make that
% >>> policy executable -- flagged here, and in the message to Marwa, so
% >>> they can be confirmed or amended rather than silently assumed):
% >>>
% >>> (1) WHICH threshold governs "is the A3 condition re-checked every
% >>>     step" for an OPEN episode (end-reason 2, A3-broken): this file
% >>>     uses the FROZEN/AI-adjusted threshold (episodeFrozenHyst), the
% >>>     SAME value that governs the TTT countdown and post-TTT
% >>>     revalidation for that episode -- never a different threshold
% >>>     mid-episode. backboneCondition (flat H_base) is used ONLY to
% >>>     decide (a) whether a NEW episode may open at all, and (b) the
% >>>     re-arm/latch release condition above -- exactly the two roles
% >>>     the protocol text names "backboneCondition" for explicitly.
% >>>
% >>> (2) WHAT "completed" means for the end-reason taxonomy: this file
% >>>     codes end-reason=1 (completed) at the point an attempt PASSES
% >>>     post-TTT re-validation and proceeds to execution -- success,
% >>>     ping-pong, and HOF (SINR- or random-driven) ALL set end-
% >>>     reason=1; which of those three it was is read from eventLog
% >>>     (unchanged outcome codes 0/1/2/3), not re-encoded here. This
% >>>     matches the P_pp labeling rule's own wording ("HOF ... -> ...
% >>>     excluded" implies HOF episodes DID complete/attempt, they are
% >>>     just excluded from the P_pp label specifically, not from the
% >>>     taxonomy's "completed" bucket).
% ---------------------------------------------------------------------

numUsers = params.numUsers;
numSteps = size(sinrMaster, 3);

results = struct( ...
    'successfulHOCount',          0, ...
    'hoFailureCount',             0, ...
    'sinrDrivenHOFailureCount',   0, ...
    'randomDrivenHOFailureCount', 0, ...
    'hoAttemptCount',             0, ...
    'pingPongCount',              0, ...
    'postTTTRevalidationCancelCount', 0, ...
    'handoverTimes',              [], ...
    'handoverCount',              0, ...
    'failureCount',               0);

results.servingSinrLog = zeros(numUsers, numSteps);

logEvents = isfield(params, 'logEvents') && params.logEvents;
if logEvents
    results.eventLog = zeros(0, 5); % [user, time, servingBs, candidateBs, outcome]
end

currentBs = zeros(numUsers, 1);
for u = 1:numUsers
    [~, currentBs(u)] = max(sinrMaster(u, :, 1));
end
previousBs = currentBs;

lastHandoverTime = zeros(numUsers, 1);
hasCompletedHO = false(numUsers, 1);
penaltyTimer     = zeros(numUsers, 1);
tttTimer         = zeros(numUsers, 1);
tttActive        = false(numUsers, 1);
candidateBs      = zeros(numUsers, 1);

pureA3 = isfield(params, 'pureA3') && params.pureA3;

useDesignA = isfield(params, 'backboneMode') && strcmp(params.backboneMode, 'pureStatic') && ...
             isfield(params, 'aiMode') && strcmp(params.aiMode, 'ppOnly');

useAI = ~useDesignA && isfield(params, 'aiMode') && ~strcmp(params.aiMode, 'off');

assert(~(pureA3 && (useAI || useDesignA)), ...
    'runHandoverSimulation_v4_AIEventDriven:modeConflict', ...
    'params.pureA3=true cannot be combined with any AI mode (legacy or Design A). Pick one.');

enableHOFailureProxy = ~isfield(params, 'enableHOFailureProxy') || params.enableHOFailureProxy;

if pureA3
    % =====================================================================
    % ============ PURE / REFERENCE CLASSICAL A3 PATH (v3, VERBATIM) =====
    % =====================================================================
    for t = 1:numSteps
        sinrMatrix = sinrMaster(:, :, t);

        for u = 1:numUsers
            results.servingSinrLog(u, t) = sinrMatrix(u, currentBs(u));

            if penaltyTimer(u) > 0
                penaltyTimer(u) = penaltyTimer(u) - params.timeStep;
                continue;
            end
            if hasCompletedHO(u) && (t - lastHandoverTime(u)) * params.timeStep < params.minTimeBetweenHO
                continue;
            end

            servingSinr = sinrMatrix(u, currentBs(u));
            neighborSinrs = sinrMatrix(u, :);
            neighborSinrs(currentBs(u)) = -Inf;
            [bestNeighborSinr, bestNeighborIdx] = max(neighborSinrs);

            hyst = params.hysteresis;

            a3Condition = bestNeighborSinr > servingSinr + hyst + params.a3Offset;

            if a3Condition && bestNeighborIdx ~= currentBs(u)
                if ~tttActive(u)
                    tttActive(u) = true;
                    tttTimer(u) = params.tttDuration;
                    candidateBs(u) = bestNeighborIdx;
                elseif candidateBs(u) == bestNeighborIdx
                    tttTimer(u) = tttTimer(u) - params.timeStep;
                else
                    candidateBs(u) = bestNeighborIdx;
                    tttTimer(u) = params.tttDuration;
                end
            else
                tttActive(u) = false;
                tttTimer(u) = 0;
            end

            if tttActive(u) && tttTimer(u) <= 0
                tttActive(u) = false;
                servingSinr = sinrMatrix(u, currentBs(u));
                targetSinr  = sinrMatrix(u, candidateBs(u));

                if targetSinr > servingSinr + params.hysteresis + params.a3Offset
                    results.hoAttemptCount = results.hoAttemptCount + 1;

                    if enableHOFailureProxy
                        isSinrDrivenFailure = targetSinr < params.sinrThreshold;
                        isRandomDrivenFailure = failureRandomMaster(u, t) < params.randomFailureRate;
                    else
                        isSinrDrivenFailure = false;
                        isRandomDrivenFailure = false;
                    end
                    if isSinrDrivenFailure || isRandomDrivenFailure
                        results.hoFailureCount = results.hoFailureCount + 1;
                        if isSinrDrivenFailure
                            results.sinrDrivenHOFailureCount = results.sinrDrivenHOFailureCount + 1;
                            outcomeCode = 2;
                        else
                            results.randomDrivenHOFailureCount = results.randomDrivenHOFailureCount + 1;
                            outcomeCode = 3;
                        end
                        penaltyTimer(u) = params.failurePenalty;
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), outcomeCode]; %#ok<AGROW>
                        end
                    else
                        timeOfStay = (t - lastHandoverTime(u)) * params.timeStep;

                        results.successfulHOCount = results.successfulHOCount + 1;
                        lastHandoverTime(u) = t;
                        hasCompletedHO(u) = true;
                        results.handoverTimes(end+1, 1) = t; %#ok<AGROW>

                        isPP = (candidateBs(u) == previousBs(u)) && (timeOfStay < params.pingPongTimeWindow);
                        if isPP
                            results.pingPongCount = results.pingPongCount + 1;
                        end
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), double(isPP)]; %#ok<AGROW>
                        end

                        previousBs(u) = currentBs(u);
                        currentBs(u) = candidateBs(u);
                    end
                else
                    results.postTTTRevalidationCancelCount = results.postTTTRevalidationCancelCount + 1;
                end
            end
        end
    end

elseif useDesignA
    % =====================================================================
    % ============ NEW: DESIGN A -- EVENT-DRIVEN, PER-EPISODE AI =========
    % =====================================================================
    % >>> aiDataGenerationMode (NEW, ADDITIVE ONLY -- for
    % >>> StageA1_Generate_PPRisk_Dataset.m, NOT a supervisor-decided
    % >>> design item, a bootstrapping necessity: training data for the
    % >>> P_pp LSTM must exist BEFORE any such model can be trained, so it
    % >>> has to be generated under the BACKBONE alone, using the exact
    % >>> same episode state machine and six-state taxonomy Design A uses
    % >>> at inference time -- otherwise the generated labels would not
    % >>> match what the trained model will actually be deployed against.
    % >>> When true: params.aiNet/aiClassNames/deltaHmax are NOT required
    % >>> and are never touched; every episode is frozen at
    % >>> frozenHyst=Hbase (equivalent to the ΔH_max=0 sanity-check
    % >>> candidate -- NOT a competing design choice, just "no model
    % >>> exists yet"), episodeLog/eventLog are populated exactly as in
    % >>> normal Design A operation, and episodePpp(u) is recorded as
    % >>> NaN (never 0) so it is never mistaken for an actual AI
    % >>> prediction of zero.
    dataGenMode = isfield(params, 'aiDataGenerationMode') && params.aiDataGenerationMode;

    if ~dataGenMode
        % >>> aiPredictFcn (REFACTORED 10-Nov-2026, same date as
        % >>> aiDataGenerationMode -- for testability: Test_v4_
        % >>> DesignA_Conformance.m needs to inject an instrumented
        % >>> function in place of a real trained LSTM, to verify
        % >>> invocation count/timing/freezing WITHOUT needing a trained
        % >>> model to exist yet. The engine itself no longer needs to
        % >>> know anything about predict()/aiClassNames/score columns --
        % >>> that wiring moves to whoever builds the handle (production
        % >>> training/validation scripts wrap their trained net in
        % >>> @(sWin,cWin) ... once; this test wraps a counter instead).
        % >>> Signature: Ppp = aiPredictFcn(sWin, cWin), sWin/cWin are
        % >>> 1xWINDOW_LEN row vectors (serving/candidate SINR, dB),
        % >>> returning one scalar P_pp in [0,1].
        assert(isfield(params, 'aiPredictFcn') && isa(params.aiPredictFcn, 'function_handle'), ...
            'runHandoverSimulation_v4_AIEventDriven:missingPredictFcn', ...
            'params.aiPredictFcn (function handle, Ppp=f(sWin,cWin)) is required when backboneMode=''pureStatic''/aiMode=''ppOnly'' and aiDataGenerationMode is not set.');
        aiPredictFcn = params.aiPredictFcn;
        deltaHmax  = params.deltaHmax;
    else
        deltaHmax = 0; % unused in this mode -- Ppp is never computed
    end
    WINDOW_LEN = params.aiWindowLen;
    Hbase      = params.hysteresis;
    Hmax       = params.aiHystMax;
    if ~dataGenMode
        assert(deltaHmax >= 0 && deltaHmax <= (Hmax - Hbase), ...
            'runHandoverSimulation_v4_AIEventDriven:deltaHmaxRange', ...
            'params.deltaHmax must be in [0, Hmax-Hbase].');
    end

    logEpisodes = ~isfield(params, 'logEpisodes') || params.logEpisodes; % default ON for this path
    if logEpisodes
        % [user, candidateBs, openStep, closeStep, endReasonCode, PppAtOpen, historyAvailable]
        results.episodeLog = zeros(0, 7);
    end

    episodeOpen         = false(numUsers, 1);
    episodeCandidate     = zeros(numUsers, 1);
    episodeOpenStep       = zeros(numUsers, 1);
    episodeFrozenHyst     = zeros(numUsers, 1);
    episodePpp            = zeros(numUsers, 1);
    episodeHistoryAvail   = false(numUsers, 1);
    aiScreenLatch         = false(numUsers, 1);
    screenedCandidate     = zeros(numUsers, 1);

    for t = 1:numSteps
        sinrMatrix = sinrMaster(:, :, t);

        for u = 1:numUsers
            results.servingSinrLog(u, t) = sinrMatrix(u, currentBs(u));

            if penaltyTimer(u) > 0
                penaltyTimer(u) = penaltyTimer(u) - params.timeStep;
                continue;
            end
            if hasCompletedHO(u) && (t - lastHandoverTime(u)) * params.timeStep < params.minTimeBetweenHO
                continue;
            end

            servingSinr = sinrMatrix(u, currentBs(u));
            neighborSinrs = sinrMatrix(u, :);
            neighborSinrs(currentBs(u)) = -Inf;
            [bestNeighborSinr, bestNeighborIdx] = max(neighborSinrs);

            % backboneCondition: FLAT H_base, no previousBs term -- the
            % SAME formula as pureA3's hyst, by definition of
            % backboneMode='pureStatic'.
            backboneCondition = bestNeighborSinr > servingSinr + Hbase + params.a3Offset;

            % ---- Re-arm / latch check (BEFORE any episode-open logic) ----
            if aiScreenLatch(u)
                if ~backboneCondition || bestNeighborIdx ~= screenedCandidate(u)
                    aiScreenLatch(u) = false;
                    screenedCandidate(u) = 0;
                else
                    % Still latched for this exact candidate -- AI is not
                    % re-invoked; no episode activity for u this step.
                    continue;
                end
            end

            % ---- No episode currently open: maybe open one ----
            if ~episodeOpen(u)
                if backboneCondition && bestNeighborIdx ~= currentBs(u)
                    episodeOpen(u)       = true;
                    episodeCandidate(u)   = bestNeighborIdx;
                    episodeOpenStep(u)    = t;

                    historyAvailable = (t >= WINDOW_LEN);
                    episodeHistoryAvail(u) = historyAvailable;
                    if dataGenMode
                        Ppp = NaN; % no model exists yet -- never a real prediction
                        frozenHyst = Hbase;
                    elseif historyAvailable
                        sWin = sinrMaster(u, currentBs(u),   t-WINDOW_LEN+1:t);
                        cWin = sinrMaster(u, bestNeighborIdx, t-WINDOW_LEN+1:t);
                        Ppp = aiPredictFcn(sWin(:)', cWin(:)');
                        frozenHyst = min(Hbase + deltaHmax * Ppp, Hmax);
                        frozenHyst = max(frozenHyst, Hbase);
                    else
                        Ppp = 0;
                        frozenHyst = Hbase;
                    end
                    episodePpp(u) = Ppp;
                    episodeFrozenHyst(u) = frozenHyst;

                    aiConditionAtOpen = bestNeighborSinr > servingSinr + frozenHyst + params.a3Offset;
                    if ~aiConditionAtOpen
                        % AI-screened-out: episode never reaches TTT.
                        if logEpisodes
                            results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 6, episodePpp(u), double(historyAvailable)]; %#ok<AGROW>
                        end
                        episodeOpen(u) = false;
                        aiScreenLatch(u) = true;
                        screenedCandidate(u) = episodeCandidate(u);
                    else
                        tttActive(u)   = true;
                        tttTimer(u)    = params.tttDuration;
                        candidateBs(u) = episodeCandidate(u);
                    end
                end
                % else: no backbone opportunity this step -- nothing to do.
                continue;
            end

            % ---- Episode currently open: re-check every step ----
            frozenHyst = episodeFrozenHyst(u);
            aiCondition = bestNeighborSinr > servingSinr + frozenHyst + params.a3Offset;

            if aiCondition && bestNeighborIdx == episodeCandidate(u)
                tttTimer(u) = tttTimer(u) - params.timeStep;
            elseif aiCondition && bestNeighborIdx ~= episodeCandidate(u)
                % Candidate-changed: close this episode, open a new one for
                % the new best-neighbor, same timestep (fresh AI decision).
                if logEpisodes
                    results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 3, episodePpp(u), double(episodeHistoryAvail(u))]; %#ok<AGROW>
                end
                episodeOpen(u)     = true; % reopened below
                episodeCandidate(u) = bestNeighborIdx;
                episodeOpenStep(u)  = t;

                historyAvailable = (t >= WINDOW_LEN);
                episodeHistoryAvail(u) = historyAvailable;
                if dataGenMode
                    Ppp = NaN;
                    newFrozenHyst = Hbase;
                elseif historyAvailable
                    sWin = sinrMaster(u, currentBs(u),   t-WINDOW_LEN+1:t);
                    cWin = sinrMaster(u, bestNeighborIdx, t-WINDOW_LEN+1:t);
                    Ppp = aiPredictFcn(sWin(:)', cWin(:)');
                    newFrozenHyst = min(Hbase + deltaHmax * Ppp, Hmax);
                    newFrozenHyst = max(newFrozenHyst, Hbase);
                else
                    Ppp = 0;
                    newFrozenHyst = Hbase;
                end
                episodePpp(u) = Ppp;
                episodeFrozenHyst(u) = newFrozenHyst;

                aiConditionAtOpen = bestNeighborSinr > servingSinr + newFrozenHyst + params.a3Offset;
                if ~aiConditionAtOpen
                    if logEpisodes
                        results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 6, episodePpp(u), double(historyAvailable)]; %#ok<AGROW>
                    end
                    episodeOpen(u) = false;
                    aiScreenLatch(u) = true;
                    screenedCandidate(u) = episodeCandidate(u);
                    tttActive(u) = false;
                    tttTimer(u) = 0;
                else
                    tttActive(u)   = true;
                    tttTimer(u)    = params.tttDuration;
                    candidateBs(u) = episodeCandidate(u);
                end
                continue;
            else
                % A3-broken: frozen/AI-adjusted condition no longer holds.
                if logEpisodes
                    results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 2, episodePpp(u), double(episodeHistoryAvail(u))]; %#ok<AGROW>
                end
                episodeOpen(u) = false;
                tttActive(u) = false;
                tttTimer(u) = 0;
                continue;
            end

            if tttTimer(u) <= 0
                tttActive(u) = false;
                servingSinr = sinrMatrix(u, currentBs(u));
                targetSinr  = sinrMatrix(u, candidateBs(u));

                if targetSinr > servingSinr + frozenHyst + params.a3Offset
                    results.hoAttemptCount = results.hoAttemptCount + 1;
                    if logEpisodes
                        results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 1, episodePpp(u), double(episodeHistoryAvail(u))]; %#ok<AGROW>
                    end
                    episodeOpen(u) = false;

                    if enableHOFailureProxy
                        isSinrDrivenFailure = targetSinr < params.sinrThreshold;
                        isRandomDrivenFailure = failureRandomMaster(u, t) < params.randomFailureRate;
                    else
                        isSinrDrivenFailure = false;
                        isRandomDrivenFailure = false;
                    end
                    if isSinrDrivenFailure || isRandomDrivenFailure
                        results.hoFailureCount = results.hoFailureCount + 1;
                        if isSinrDrivenFailure
                            results.sinrDrivenHOFailureCount = results.sinrDrivenHOFailureCount + 1;
                            outcomeCode = 2;
                        else
                            results.randomDrivenHOFailureCount = results.randomDrivenHOFailureCount + 1;
                            outcomeCode = 3;
                        end
                        penaltyTimer(u) = params.failurePenalty;
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), outcomeCode]; %#ok<AGROW>
                        end
                    else
                        timeOfStay = (t - lastHandoverTime(u)) * params.timeStep;

                        results.successfulHOCount = results.successfulHOCount + 1;
                        lastHandoverTime(u) = t;
                        hasCompletedHO(u) = true;
                        results.handoverTimes(end+1, 1) = t; %#ok<AGROW>

                        isPP = (candidateBs(u) == previousBs(u)) && (timeOfStay < params.pingPongTimeWindow);
                        if isPP
                            results.pingPongCount = results.pingPongCount + 1;
                        end
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), double(isPP)]; %#ok<AGROW>
                        end

                        previousBs(u) = currentBs(u);
                        currentBs(u) = candidateBs(u);
                    end
                else
                    results.postTTTRevalidationCancelCount = results.postTTTRevalidationCancelCount + 1;
                    if logEpisodes
                        results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), t, 4, episodePpp(u), double(episodeHistoryAvail(u))]; %#ok<AGROW>
                    end
                    episodeOpen(u) = false;
                end
            end
        end
    end

    % ---- End of simulation: close any still-open episodes as censored ----
    if logEpisodes
        for u = 1:numUsers
            if episodeOpen(u)
                results.episodeLog(end+1, :) = [u, episodeCandidate(u), episodeOpenStep(u), numSteps, 5, episodePpp(u), double(episodeHistoryAvail(u))]; %#ok<AGROW>
            end
        end
    end

elseif ~useAI
    % =====================================================================
    % ============ RULE-BASED STATIC CLASSICAL PATH (v3, VERBATIM) =======
    % =====================================================================
    for t = 1:numSteps
        sinrMatrix = sinrMaster(:, :, t);

        for u = 1:numUsers
            results.servingSinrLog(u, t) = sinrMatrix(u, currentBs(u));

            if penaltyTimer(u) > 0
                penaltyTimer(u) = penaltyTimer(u) - params.timeStep;
                continue;
            end
            if hasCompletedHO(u) && (t - lastHandoverTime(u)) * params.timeStep < params.minTimeBetweenHO
                continue;
            end

            servingSinr = sinrMatrix(u, currentBs(u));
            neighborSinrs = sinrMatrix(u, :);
            neighborSinrs(currentBs(u)) = -Inf;
            [bestNeighborSinr, bestNeighborIdx] = max(neighborSinrs);

            isPingPongRisk = (bestNeighborIdx == previousBs(u));
            hyst = params.hysteresis * (1 + isPingPongRisk); % double margin required to hand back to the previous cell

            a3Condition = bestNeighborSinr > servingSinr + hyst + params.a3Offset;

            if a3Condition && bestNeighborIdx ~= currentBs(u)
                if ~tttActive(u)
                    tttActive(u) = true;
                    tttTimer(u) = params.tttDuration;
                    candidateBs(u) = bestNeighborIdx;
                elseif candidateBs(u) == bestNeighborIdx
                    tttTimer(u) = tttTimer(u) - params.timeStep;
                else
                    candidateBs(u) = bestNeighborIdx;
                    tttTimer(u) = params.tttDuration;
                end
            else
                tttActive(u) = false;
                tttTimer(u) = 0;
            end

            if tttActive(u) && tttTimer(u) <= 0
                tttActive(u) = false;
                servingSinr = sinrMatrix(u, currentBs(u));
                targetSinr  = sinrMatrix(u, candidateBs(u));

                if targetSinr > servingSinr + params.hysteresis + params.a3Offset
                    results.hoAttemptCount = results.hoAttemptCount + 1;

                    if enableHOFailureProxy
                        isSinrDrivenFailure = targetSinr < params.sinrThreshold;
                        isRandomDrivenFailure = failureRandomMaster(u, t) < params.randomFailureRate;
                    else
                        isSinrDrivenFailure = false;
                        isRandomDrivenFailure = false;
                    end
                    if isSinrDrivenFailure || isRandomDrivenFailure
                        results.hoFailureCount = results.hoFailureCount + 1;
                        if isSinrDrivenFailure
                            results.sinrDrivenHOFailureCount = results.sinrDrivenHOFailureCount + 1;
                            outcomeCode = 2;
                        else
                            results.randomDrivenHOFailureCount = results.randomDrivenHOFailureCount + 1;
                            outcomeCode = 3;
                        end
                        penaltyTimer(u) = params.failurePenalty;
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), outcomeCode]; %#ok<AGROW>
                        end
                    else
                        timeOfStay = (t - lastHandoverTime(u)) * params.timeStep;

                        results.successfulHOCount = results.successfulHOCount + 1;
                        lastHandoverTime(u) = t;
                        hasCompletedHO(u) = true;
                        results.handoverTimes(end+1, 1) = t; %#ok<AGROW>

                        isPP = (candidateBs(u) == previousBs(u)) && (timeOfStay < params.pingPongTimeWindow);
                        if isPP
                            results.pingPongCount = results.pingPongCount + 1;
                            penaltyTimer(u) = params.pingPongPenalty;
                        end
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), double(isPP)]; %#ok<AGROW>
                        end

                        previousBs(u) = currentBs(u);
                        currentBs(u) = candidateBs(u);
                    end
                else
                    results.postTTTRevalidationCancelCount = results.postTTTRevalidationCancelCount + 1;
                end
            end
        end
    end

else
    % =====================================================================
    % ========== LEGACY PERIODIC AI-DRIVEN HYSTERESIS PATH (v3, =========
    % ========== VERBATIM -- only reachable if backboneMode is NOT set) =
    % =====================================================================
    aiNet       = params.aiNet;
    WINDOW_LEN  = params.aiWindowLen;
    wpp         = params.aiWeightPP;
    if strcmp(params.aiMode, 'ppAndFail')
        wfail = params.aiWeightFail;
    else
        wfail = 0; % 'ppOnly' -- P_fail computed (cheap, already batched) but not used
    end
    hystMin = params.aiHystMin;
    hystMax = params.aiHystMax;

    ppColIdx   = find(strcmp(params.aiClassNames, 'PingPong'));
    failColIdx = find(strcmp(params.aiClassNames, 'Failure'));
    assert(~isempty(ppColIdx) && ~isempty(failColIdx), ...
        'params.aiClassNames must contain ''PingPong'' and ''Failure''.');

    for t = 1:numSteps
        sinrMatrix = sinrMaster(:, :, t);

        activeUsers          = false(numUsers, 1);
        bestNeighborIdxAll   = zeros(numUsers, 1);
        bestNeighborSinrAll  = zeros(numUsers, 1);
        servingSinrAll       = zeros(numUsers, 1);

        for u = 1:numUsers
            results.servingSinrLog(u, t) = sinrMatrix(u, currentBs(u));

            if penaltyTimer(u) > 0
                penaltyTimer(u) = penaltyTimer(u) - params.timeStep;
                continue;
            end
            if hasCompletedHO(u) && (t - lastHandoverTime(u)) * params.timeStep < params.minTimeBetweenHO
                continue;
            end

            servingSinr = sinrMatrix(u, currentBs(u));
            neighborSinrs = sinrMatrix(u, :);
            neighborSinrs(currentBs(u)) = -Inf;
            [bestNeighborSinr, bestNeighborIdx] = max(neighborSinrs);

            activeUsers(u)         = true;
            bestNeighborIdxAll(u)  = bestNeighborIdx;
            bestNeighborSinrAll(u) = bestNeighborSinr;
            servingSinrAll(u)      = servingSinr;
        end

        Ppp   = zeros(numUsers, 1);
        Pfail = zeros(numUsers, 1);
        haveHistory = (t >= WINDOW_LEN);
        if haveHistory
            idxActive = find(activeUsers);
            if ~isempty(idxActive)
                seqBatch = cell(numel(idxActive), 1);
                for i = 1:numel(idxActive)
                    u = idxActive(i);
                    sWin = sinrMaster(u, currentBs(u),        t-WINDOW_LEN+1:t);
                    cWin = sinrMaster(u, bestNeighborIdxAll(u), t-WINDOW_LEN+1:t);
                    seqBatch{i} = [sWin(:)'; cWin(:)'];
                end
                scores = predict(aiNet, seqBatch);
                Ppp(idxActive)   = scores(:, ppColIdx);
                Pfail(idxActive) = scores(:, failColIdx);
            end
        end

        for u = 1:numUsers
            if ~activeUsers(u)
                continue;
            end

            servingSinr      = servingSinrAll(u);
            bestNeighborSinr = bestNeighborSinrAll(u);
            bestNeighborIdx  = bestNeighborIdxAll(u);

            isPingPongRisk = (bestNeighborIdx == previousBs(u));
            classicalHyst = params.hysteresis * (1 + isPingPongRisk);
            if haveHistory
                aiAddOnBudget = max(0, hystMax - classicalHyst);
                aiAddOn = wpp*Ppp(u) + wfail*Pfail(u);
                aiAddOn = max(0, min(aiAddOnBudget, aiAddOn));
                hyst = classicalHyst + aiAddOn;
                hyst = max(hyst, hystMin);
            else
                hyst = classicalHyst;
            end

            a3Condition = bestNeighborSinr > servingSinr + hyst + params.a3Offset;

            if a3Condition && bestNeighborIdx ~= currentBs(u)
                if ~tttActive(u)
                    tttActive(u) = true;
                    tttTimer(u) = params.tttDuration;
                    candidateBs(u) = bestNeighborIdx;
                elseif candidateBs(u) == bestNeighborIdx
                    tttTimer(u) = tttTimer(u) - params.timeStep;
                else
                    candidateBs(u) = bestNeighborIdx;
                    tttTimer(u) = params.tttDuration;
                end
            else
                tttActive(u) = false;
                tttTimer(u) = 0;
            end

            if tttActive(u) && tttTimer(u) <= 0
                tttActive(u) = false;
                servingSinr = sinrMatrix(u, currentBs(u));
                targetSinr  = sinrMatrix(u, candidateBs(u));

                if targetSinr > servingSinr + params.hysteresis + params.a3Offset
                    results.hoAttemptCount = results.hoAttemptCount + 1;

                    if enableHOFailureProxy
                        isSinrDrivenFailure = targetSinr < params.sinrThreshold;
                        isRandomDrivenFailure = failureRandomMaster(u, t) < params.randomFailureRate;
                    else
                        isSinrDrivenFailure = false;
                        isRandomDrivenFailure = false;
                    end
                    if isSinrDrivenFailure || isRandomDrivenFailure
                        results.hoFailureCount = results.hoFailureCount + 1;
                        if isSinrDrivenFailure
                            results.sinrDrivenHOFailureCount = results.sinrDrivenHOFailureCount + 1;
                            outcomeCode = 2;
                        else
                            results.randomDrivenHOFailureCount = results.randomDrivenHOFailureCount + 1;
                            outcomeCode = 3;
                        end
                        penaltyTimer(u) = params.failurePenalty;
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), outcomeCode]; %#ok<AGROW>
                        end
                    else
                        timeOfStay = (t - lastHandoverTime(u)) * params.timeStep;

                        results.successfulHOCount = results.successfulHOCount + 1;
                        lastHandoverTime(u) = t;
                        hasCompletedHO(u) = true;
                        results.handoverTimes(end+1, 1) = t; %#ok<AGROW>

                        isPP = (candidateBs(u) == previousBs(u)) && (timeOfStay < params.pingPongTimeWindow);
                        if isPP
                            results.pingPongCount = results.pingPongCount + 1;
                            penaltyTimer(u) = params.pingPongPenalty;
                        end
                        if logEvents
                            results.eventLog(end+1, :) = [u, t, currentBs(u), candidateBs(u), double(isPP)]; %#ok<AGROW>
                        end

                        previousBs(u) = currentBs(u);
                        currentBs(u) = candidateBs(u);
                    end
                else
                    results.postTTTRevalidationCancelCount = results.postTTTRevalidationCancelCount + 1;
                end
            end
        end
    end
end

results.handoverCount = results.successfulHOCount;
results.failureCount  = results.hoFailureCount;

end
