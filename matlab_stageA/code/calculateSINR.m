function [sinrMatrix, shadowStateOut] = calculateSINR(userPositions, bsPositions, bsTypes, params, shadowStateIn, stepDistance)
%CALCULATESINR Vectorized downlink SINR computation (no inner for-loops
%over users/BS -- this matters once this function is called thousands of
%times inside a Monte Carlo sweep).
%
% ---- REVISION NOTE ----
% This replaces the previous version, which mixed two different-generation
% 3GPP documents (an old ETSI macro model + a separate LTE 3D small-cell
% model) at 2 GHz. Everything below now comes from ONE single, current
% document -- 3GPP TR 38.901 ("Study on channel model for frequencies
% from 0.5 to 100 GHz", the standard NR/5G channel model) -- at 3.5 GHz
% (a real deployed 5G NR mid-band, n77/n78), which is the physically
% consistent and citation-consistent choice for a "5G-like network" thesis.
%
% ---- Path-loss models (3GPP TR 38.901, Table 7.4.1-1, NLOS) ----
%   Macro / UMa (bsTypes==1):
%       PL[dB] = 13.54 + 39.08*log10(d3D[m]) + 20*log10(fc[GHz]) - 0.6*(hUT-1.5)
%   Small cell / UMi Street Canyon (bsTypes==2):
%       PL[dB] = 22.4 + 35.3*log10(d3D[m]) + 21.3*log10(fc[GHz]) - 0.3*(hUT-1.5)
%   Both valid for 10 m <= d2D <= 5000 m (hence the 10 m floor on d2D below).
%   d3D = sqrt(d2D^2 + (hBS - hUT)^2), i.e. the true 3D distance, using the
%   TR 38.901 Table 7.2-1 default antenna heights: hBS = 25 m (UMa),
%   hBS = 10 m (UMi Street Canyon).
%
% ---- Shadow fading (3GPP TR 38.901, Table 7.4.1-1 / Table 7.5-6) ----
%   Std dev:               UMa NLOS = 6 dB      UMi NLOS = 7.82 dB
%   Correlation distance:  UMa NLOS = 50 m      UMi NLOS = 13 m
%   Modeled as a spatially correlated (Gudmundson-type) AR(1) process:
%       alpha = exp(-stepDistance / correlationDistance)
%   i.e. correlation decays with the DISTANCE the user actually moved
%   since the last call, not with elapsed time. This is the physically
%   correct form -- shadow fading is a spatial phenomenon (it correlates
%   over meters travelled), so a user standing still should keep
%   (almost) the same shadowing indefinitely, which only a
%   distance-driven model captures. A time-based alpha (the previous
%   version of this file) would incorrectly decorrelate a STATIONARY
%   user just because time passed.
%
% ---- Thermal noise ----
%   kTB via noiseDensity = -174 dBm/Hz (Johnson-Nyquist thermal noise
%   floor at room temperature) -- standard physical constant, not an
%   assumption.
%
% shadowStateIn/Out: EXPLICIT numUsers x numBS shadowing state, threaded
% through by the caller (pass [] on a run's very first call to get a
% fresh, uncorrelated draw). stepDistance: numUsers x 1, the physical
% distance each user moved since the previous call this run (ignored
% when shadowStateIn is []). No persistent/global state is used, so
% training data, test scenarios, and independent Monte Carlo runs never
% leak state into one another, and this function is safe to parallelize
% (parfor) if needed.
%
% Part of the shared Stage-0 engine -- fix bugs HERE ONLY.

dx = userPositions(:,1) - bsPositions(:,1)';
dy = userPositions(:,2) - bsPositions(:,2)';
d2D = max(sqrt(dx.^2 + dy.^2), 10); % numUsers x numBS; 10 m floor matches the TR 38.901 stated validity range (10 m <= d2D <= 5000 m)

isMacro = (bsTypes == 1)'; % 1 x numBS, broadcasts against numUsers x numBS below

bsHeight   = params.macroHeight * isMacro + params.smallHeight * (~isMacro);  % 1 x numBS
heightDiff = bsHeight - params.ueHeight;                                       % 1 x numBS
d3D = sqrt(d2D.^2 + heightDiff.^2);                                            % numUsers x numBS

plUMa = 13.54 + 39.08*log10(d3D) + 20*log10(params.carrierFreqGHz) - 0.6*(params.ueHeight - 1.5);
plUMi = 22.4  + 35.3*log10(d3D)  + 21.3*log10(params.carrierFreqGHz) - 0.3*(params.ueHeight - 1.5);
pl = plUMa .* isMacro + plUMi .* (~isMacro);

txPower    = params.macroPower * isMacro + params.smallPower * (~isMacro);
shadowStd  = params.shadowingStdMacro * isMacro + params.shadowingStdSmall * (~isMacro);
decorrDist = params.decorrDistanceMacro * isMacro + params.decorrDistanceSmall * (~isMacro);

if isempty(shadowStateIn)
    % First call of a run: no prior correlated state exists yet, so draw
    % a fresh, uncorrelated shadowing sample instead of running the AR(1)
    % recursion against an arbitrary "zero" starting state.
    shadowStateOut = shadowStd .* randn(size(pl));
else
    alpha = exp(-stepDistance ./ decorrDist); % numUsers x 1 broadcast against 1 x numBS -> numUsers x numBS
    shadowStateOut = alpha .* shadowStateIn + sqrt(1 - alpha.^2) .* shadowStd .* randn(size(pl));
end

rxPower_dBm = txPower - pl - shadowStateOut;

noisePower_W = 10^((params.noiseDensity + 10*log10(params.bandwidth) + params.noiseFigure - 30)/10);

rxPower_W      = 10.^((rxPower_dBm - 30)/10);
totalRxPower_W = sum(rxPower_W, 2);
interference_W = totalRxPower_W - rxPower_W; % "everyone else" per row, vectorized

sinrLinear = rxPower_W ./ (interference_W + noisePower_W + eps);
sinrMatrix = 10*log10(sinrLinear + eps);

end
