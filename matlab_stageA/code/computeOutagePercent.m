function [outagePct, outageSeconds, activeSeconds] = computeOutagePercent(...
    servingSinrLog, timeStep, entryThresh, exitThresh, minDuration, prequalRule)
%COMPUTEOUTAGEPERCENT  SINR-based outage-time proxy (Experiment_Protocol_v2.9,
%   Section 5 / Section 13 item 7), implementing Marwa's exact episode rule:
%
%     "An outage candidate begins at the first sample with serving SINR
%      < entryThresh dB. It becomes a QUALIFIED outage only if this
%      condition persists continuously for at least minDuration seconds.
%      Once qualified, the ENTIRE episode is counted retroactively from
%      its first below-threshold sample. The episode ends at the first
%      sample with serving SINR > exitThresh dB. Episodes shorter than
%      minDuration contribute ZERO outage UE-seconds."
%
%   This is a PROXY, not standard 3GPP RLF detection (which uses the
%   N310/N311 counters and the T310 timer, TS 38.331) -- it operates
%   purely on serving-cell SINR, per the protocol's own framing.
%
% INPUTS
%   servingSinrLog : [numUsers x numSteps] double, dB. Row u, column t is
%                    user u's SERVING-CELL SINR at timestep t.
%                    *** MUST be logged unconditionally, every timestep,
%                    for every user -- including users that are inside a
%                    penalty/cooldown window or otherwise skipped by the
%                    handover state machine that timestep. If you log it
%                    only on the branch that also evaluates handovers,
%                    you will silently miss timesteps and bias Outage%
%                    downward. ***
%   timeStep       : scalar, seconds per sample (params.timeStep).
%   entryThresh    : scalar, dB. Default 0   (protocol default).
%   exitThresh     : scalar, dB. Default 1   (protocol default).
%   minDuration    : scalar, seconds. Default 1 (protocol default).
%   prequalRule    : 'singleband' (default) or 'entryband' -- see
%                    "DISPUTED DESIGN QUESTION" note below. NOT silently
%                    decided: default preserves the original literal
%                    reading, 'entryband' is the alternative a methodology
%                    review proposed. Marwa must pick explicitly before
%                    this matters for any real run with minDuration >
%                    timeStep (see that note for why it currently makes
%                    NO difference at all at her present settings).
%
% OUTPUTS
%   outagePct      : 100 * outageSeconds / activeSeconds  -- one number,
%                    POOLED across every user/row passed in. Call this
%                    once per seed/run (one Outage%_i per seed, as the
%                    protocol's estimand requires), not once for the
%                    whole pool of seeds at once.
%   outageSeconds  : total qualified outage UE-seconds, summed over users.
%   activeSeconds  : numUsers * numSteps * timeStep (every user is
%                    assumed active for the full run in this baseline
%                    model -- adjust this if/when users can join or leave
%                    mid-run).
%
% KNOWN RESOLUTION CAVEAT (flag this explicitly to the supervisor):
%   With params.timeStep = 1 s (Stage1/Stage7's current setting),
%   minSamples = round(minDuration/timeStep) = 1. That means the SHORTEST
%   possible candidate episode (exactly 1 sample) already meets the
%   ">= 1 second" qualification threshold exactly -- so at this time
%   resolution, the minimum-duration rule does NOT filter out any
%   momentary dip; every candidate episode qualifies by construction.
%   If the intent is to exclude genuinely brief, sub-second fades, the
%   simulation's timeStep needs to be finer than 1 s (e.g. 0.1 s), or
%   this limitation should be stated explicitly as a methodological
%   caveat in the thesis.
%
% v2.1 FIX -- RIGHT-CENSORED EPISODE AT THE END OF THE RUN (methodology-
%   review finding, agreed and applied): an episode still open at the
%   final timestep (SINR never climbs back above exitThresh before the
%   run ends) used to be DROPPED entirely -- contributing 0 outage
%   seconds, even if its OBSERVED duration (candStart..numSteps) already
%   exceeded minDuration. That discarded real, known information: the
%   TOTAL duration is uncertain (right-censored -- we don't know how much
%   LONGER it would have lasted), but the OBSERVED portion is not in
%   doubt and already qualifies. Standard survival-analysis practice is
%   to count the observed duration of a right-censored event, not zero
%   it out. FIXED: an episode still open when the loop ends now counts
%   (numSteps - candStart + 1) seconds IF that already meets minSamples.
%   This DOES change Outage% numbers relative to the old (buggy)
%   behavior whenever any user's trace ends mid-dip -- unlike the
%   round->ceil fix below, which is inert at Marwa's current timeStep=1s.
%
% DISPUTED DESIGN QUESTION (prequalRule) -- genuinely ambiguous in
%   Marwa's own original wording, NOT a bug either reading would "fix":
%   while a candidate episode has NOT YET reached minDuration (i.e. not
%   yet "qualified"), should a rise back above exitThresh be required to
%   cancel it (prequalRule='singleband', the ORIGINAL/default behavior,
%   and the literal reading of "this condition persists ... the episode
%   ends at SINR > exitThresh" as ONE hysteresis band governing the whole
%   episode) -- or should a smaller rise, back above entryThresh only, be
%   enough to cancel a not-yet-qualified candidate (prequalRule=
%   'entryband', the alternative a methodology review proposed, reading
%   "this condition" as specifically "SINR < entryThresh" and treating
%   qualification as a real state transition)? Both are implemented
%   below, selected by the prequalRule argument; the default preserves
%   old behavior exactly. IMPORTANT: at Marwa's actual current settings
%   (timeStep=1s, minDuration=1s), minSamples=1, so a candidate is
%   ALREADY "qualified" at its very first sample -- there is NO window in
%   which the two rules can disagree, so this choice currently changes
%   NOTHING for any run she has done or is about to do. It only starts to
%   matter if minDuration is later set strictly greater than timeStep
%   (e.g. a future refinement to timeStep=0.1s with minDuration=1s still,
%   or any minDuration spanning more than one sample). Decide this
%   explicitly before that happens -- do not let it default silently once
%   it can actually bite.

    if nargin < 3 || isempty(entryThresh), entryThresh = 0; end
    if nargin < 4 || isempty(exitThresh),  exitThresh  = 1; end
    if nargin < 5 || isempty(minDuration), minDuration = 1; end
    if nargin < 6 || isempty(prequalRule), prequalRule = 'singleband'; end

    if exitThresh <= entryThresh
        error('computeOutagePercent:badThresholds', ...
            'exitThresh (%.3g dB) must be > entryThresh (%.3g dB) -- the gap is the hysteresis band.', ...
            exitThresh, entryThresh);
    end
    if ~(strcmp(prequalRule, 'singleband') || strcmp(prequalRule, 'entryband'))
        error('computeOutagePercent:badPrequalRule', ...
            'prequalRule must be ''singleband'' or ''entryband'', got ''%s''.', prequalRule);
    end

    [numUsers, numSteps] = size(servingSinrLog);
    minSamples = ceil(minDuration / timeStep);  % v2.1 fix: ceil, not round --
                                                 % "at least minDuration seconds"
                                                 % must never under-qualify.

    outageSeconds = 0;
    for u = 1:numUsers
        inCandidate = false;
        qualified   = false;   % has this candidate episode already met minSamples?
        candStart   = 0;
        for t = 1:numSteps
            sinrNow = servingSinrLog(u, t);
            if ~inCandidate
                if sinrNow < entryThresh
                    inCandidate = true;
                    qualified   = false;
                    candStart   = t;
                end
            else
                if ~qualified && (t - candStart + 1) >= minSamples
                    qualified = true;
                end

                if ~qualified && strcmp(prequalRule, 'entryband')
                    recovered = sinrNow > entryThresh;
                else
                    recovered = sinrNow > exitThresh;
                end

                if recovered
                    episodeLen = t - candStart;  % samples strictly before recovery
                    if episodeLen >= minSamples
                        outageSeconds = outageSeconds + episodeLen * timeStep;
                    end
                    inCandidate = false;
                    qualified   = false;
                end
            end
        end
        % v2.1 fix: episode still open when t reaches numSteps --
        % right-censored, but its OBSERVED duration is real, known
        % information. Count it if that observed duration already meets
        % minSamples (see "RIGHT-CENSORED EPISODE" note above).
        if inCandidate
            episodeLenOpen = numSteps - candStart + 1;
            if episodeLenOpen >= minSamples
                outageSeconds = outageSeconds + episodeLenOpen * timeStep;
            end
        end
    end

    activeSeconds = numUsers * numSteps * timeStep;
    outagePct = 100 * outageSeconds / activeSeconds;
end

% ------------------------------------------------------------------------
% WORKED EXAMPLE (hand-verified, timeStep = 1 s, defaults 0/1/1):
%   One user, SINR trace (dB) at t=1..6: [2, -1, -2, 0.5, 2, 3]
%     t=2: SINR=-1 < 0  -> candidate starts (candStart=2)
%     t=3: SINR=-2       -> still candidate (below entry, no exit yet)
%     t=4: SINR=0.5       -> still candidate (0 < 0.5 <= 1: dead zone, no exit)
%     t=5: SINR=2 > 1    -> episode ends; episodeLen = 5-2 = 3 samples = 3 s
%                            3 >= minSamples(1) -> QUALIFIES, retroactively
%                            counted from t=2 -> outageSeconds = 3
%     t=6: SINR=3        -> idle, nothing happens
%   activeSeconds = 1*6*1 = 6  ->  outagePct = 100*3/6 = 50%
%
%   >> computeOutagePercent([2 -1 -2 0.5 2 3], 1)
%   ans = 50.0000   (run it yourself to confirm against this by-hand trace)
%
% WORKED EXAMPLE #2 -- right-censored episode still open at run end
% (demonstrates the v2.1 fix; timeStep=1s, defaults 0/1/1):
%   One user, SINR trace at t=1..3: [2, -1, -2]  (run ends mid-dip)
%     t=2: candidate starts. t=3: still below entry, never recovers.
%     Old (buggy) behavior: episode dropped -> outagePct = 0.
%     Fixed behavior: open episode counted with its OBSERVED duration
%     (t=2..3, 2 samples >= minSamples=1) -> outageSeconds=2,
%     activeSeconds=3 -> outagePct = 100*2/3 = 66.6667%.
%
% WORKED EXAMPLE #3 -- prequalRule only matters when minDuration>timeStep
% (timeStep=1s, entry=0, exit=1, minDuration=3s -> minSamples=3):
%   One user, SINR trace at t=1..5: [2, -1, 0.5, -2, 2]
%     'singleband' (default): t=3's SINR=0.5 is above entry but NOT above
%     exit(1), so it does NOT cancel the candidate -- the episode runs
%     t=2..4 (3 samples, meets minSamples=3), ends at t=5 -> counts 3s.
%     'entryband': t=3's SINR=0.5 IS above entry, and the episode is not
%     yet "qualified" (only 2 samples so far, <3) -- this CANCELS the
%     candidate early. The cancelled fragment (t=2..3, 1 sample) never
%     reaches minSamples=3, so it contributes 0. The two rules disagree:
%     3s ('singleband') vs 0s ('entryband') for the IDENTICAL trace.
%     This is exactly why Marwa must pick one explicitly once minDuration
%     is ever set above timeStep -- at her CURRENT timeStep=1s,
%     minDuration=1s (minSamples=1), this disagreement cannot occur.
% ------------------------------------------------------------------------
