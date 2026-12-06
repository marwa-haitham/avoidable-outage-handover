function v = exactPercentile(x, pct)
%EXACTPERCENTILE  Version-independent percentile, per
%   Experiment_Protocol_v2.10.txt, Section 5, PERCENTILE CONVENTION note
%   (RESOLVED 8 Nov 2026, second correction pass). Used by
%   computeP05SINR.m, and standalone-testable here (Step A0.1 requires
%   the two worked test cases below to pass as assertions before the
%   grid runs -- see Stage3_Step0a_P05_SelfTest.m).
%
%   For n sorted, non-NaN values x(1)<=...<=x(n), x(k) is assigned
%   percentile position p(k) = 100*(k-0.5)/n. The target percentile is
%   obtained by LINEAR INTERPOLATION between the two sorted values whose
%   p(k) positions bracket it; below p(1) returns x(1); above p(n)
%   returns x(n). This is MATLAB's 'exact' prctile algorithm (named
%   'midpoint' from R2025a onward) -- implemented directly here so this
%   protocol's P05 estimand never depends on release-specific prctile
%   naming or on which prctile() method a given MATLAB release treats as
%   its default.
%
% INPUTS
%   x   : numeric vector. NaN values are removed before sorting.
%   pct : scalar in [0, 100], the target percentile.
%
% OUTPUT
%   v   : scalar, the interpolated (or clamped) percentile value. NaN if
%         x contains no non-NaN values.

    x = x(~isnan(x));
    x = sort(x(:));
    n = numel(x);
    if n == 0
        v = NaN;
        return;
    end
    if n == 1
        v = x(1);
        return;
    end
    k = (1:n)';
    p = 100 * (k - 0.5) / n;
    if pct <= p(1)
        v = x(1);
        return;
    end
    if pct >= p(n)
        v = x(n);
        return;
    end
    hiIdx = find(p >= pct, 1, 'first');
    loIdx = hiIdx - 1;
    frac = (pct - p(loIdx)) / (p(hiIdx) - p(loIdx));
    v = x(loIdx) + frac * (x(hiIdx) - x(loIdx));
end
