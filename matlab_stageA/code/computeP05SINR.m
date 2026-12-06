function p05 = computeP05SINR(servingSinrLog)
%COMPUTEP05SINR  5th-percentile serving-SINR KPI, per
%   Experiment_Protocol_v2.10.txt, Section 5 ("5th-percentile SINR") and
%   the PERCENTILE CONVENTION note in the same entry (RESOLVED 8 Nov 2026,
%   second correction pass). This file, and its self-test below, are part
%   of Step A0.1's hashed Baseline_Configuration_LOCKED content (the
%   protocol requires the two worked test cases to pass as assertions
%   BEFORE the grid is run).
%
% DEFINITION (verbatim from the protocol):
%   Within each seed, each UE's serving SINR is averaged in LINEAR scale
%   across its active time, then converted to dB -- giving one dB value
%   per UE for that seed. The 5th percentile of THOSE per-UE dB values,
%   taken across the UEs active in that seed, gives one P05 value PER
%   SEED.
%
% PERCENTILE CONVENTION (verbatim): for n sorted, non-NaN per-UE dB
%   values x(1)<=...<=x(n), assign x(k) the percentile position
%   p(k) = 100*(k-0.5)/n; the target percentile is obtained by LINEAR
%   INTERPOLATION between the two sorted values whose p(k) positions
%   bracket it; if the target lies below p(1), return x(1); if above
%   p(n), return x(n). This is MATLAB's 'exact'/'midpoint' prctile
%   algorithm (name changed across releases -- see Section 5 -- the
%   formula here does not depend on that naming, so this function never
%   calls prctile() itself).
%
% INPUT
%   servingSinrLog : [numUsers x numSteps] double, dB. Row u, column t is
%                    user u's serving-cell SINR at timestep t. Every user
%                    is assumed active for the full run in this baseline
%                    model (same assumption as computeOutagePercent.m).
%
% OUTPUT
%   p05 : scalar, dB. The seed-level P05 KPI. Call this once per
%         seed/run, exactly like computeOutagePercent.m.

    numUsers = size(servingSinrLog, 1);
    perUserDB = nan(numUsers, 1);
    for u = 1:numUsers
        row = servingSinrLog(u, :);
        row = row(~isnan(row) & ~isinf(row));
        if isempty(row)
            continue; % leave as NaN -- excluded below, per "NaN values removed before sorting"
        end
        linearVals = 10 .^ (row / 10);
        meanLinear = mean(linearVals);
        perUserDB(u) = 10 * log10(meanLinear);
    end

    p05 = exactPercentile(perUserDB, 5);
end
