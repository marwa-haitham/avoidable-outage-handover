function [bsPositions, bsTypes] = deployBaseStations(params)
%DEPLOYBASESTATIONS Places macro cells on a regular tri-sector ring and
%small cells uniformly at random within the simulation area.
%
%   bsTypes: 1 = macro cell, 2 = small cell.
%
%   Part of the shared Stage-0 engine. Fix bugs HERE ONLY -- every
%   experiment script (Stage 1..6) calls this same file, so a fix here
%   propagates everywhere automatically. Do not copy/paste this function
%   into a new script.
%
% ---------------------------------------------------------------------
% >>> STAGE 6 ADDITION -- optional minimum inter-site distance (ISD)
% >>> enforcement for small cells. Found during a code-quality review: the
% >>> original small-cell placement below (rand(1,2)*gridSize, unchanged
% >>> when the new params are absent) allows two small cells -- or a small
% >>> cell and a macro cell -- to land arbitrarily close together, even
% >>> exactly on top of each other, purely by chance. This does not affect
% >>> any PREVIOUS result (Stage 1-4 all leave the new params unset, so
% >>> behavior is byte-for-byte identical to before -- same single rand()
% >>> call per small cell, same order), but it becomes an increasingly
% >>> likely, increasingly consequential source of unrealistic clustering
% >>> as small-cell COUNT/DENSITY increases -- exactly what Stage 6 varies.
% >>> Real deployments always enforce a minimum site spacing.
% >>>
% >>> Set (either or both, independently):
% >>>   params.minSmallToSmallDistance  -- minimum distance (m) between any
% >>>                                      two small cells. Commonly cited
% >>>                                      3GPP-style HetNet simulation
% >>>                                      value: 40 m (see chat/thesis
% >>>                                      notes for the source).
% >>>   params.minMacroToSmallDistance  -- minimum distance (m) between a
% >>>                                      small cell and any macro cell.
% >>>                                      Commonly cited value: 75 m.
% >>> Both default to 0 (constraint off, ORIGINAL unconstrained behavior)
% >>> when absent -- purely additive, opt-in.
% >>>
% >>> Implementation: rejection sampling (redraw a candidate position until
% >>> it satisfies both constraints, up to maxAttempts). If maxAttempts is
% >>> exhausted (only possible if the requested distances are unrealistic
% >>> for the given gridSize/numSmallCells combination -- e.g. trying to
% >>> pack too many cells with too large a minimum spacing into too small
% >>> an area), the last candidate is used anyway and a warning is printed
% >>> loudly rather than silently violating the constraint or looping
% >>> forever.
% ---------------------------------------------------------------------
% >>> STAGE 8 FIX -- macro-cell angles generalized from a HARDCODED
% >>> 3-element list ([0,120,240] deg) to numMacroCells evenly-spaced
% >>> points on the same ring, for any numMacroCells. The hardcoded list
% >>> was never a problem through Stage 1-7/9/10 because numMacroCells
% >>> was always exactly 3 in every one of those scripts -- Stage 8 is the
% >>> FIRST to vary it (3/7/12/19), which is what surfaced
% >>> "Index exceeds the number of array elements" here.
% >>>
% >>> BACKWARD COMPATIBILITY: at numMacroCells=3 this produces the EXACT
% >>> same 3 angles as before (2*pi*[0,1,2]/3 = [0, 120, 240] degrees), so
% >>> every Stage 1-7/9/10 result (all at numMacroCells=3) is completely
% >>> unaffected -- same positions, same downstream rand() call sequence
% >>> for the small cells below.
% >>>
% >>> DISCLOSURE (not a citation, a stated modeling choice): macroDistance
% >>> stays gridSize/3 for every numMacroCells, so all macro cells sit on
% >>> ONE ring of that fixed radius, evenly spaced around it. This is the
% >>> simplest generalization of the existing 3-cell layout and keeps
% >>> Stage 8 isolating "network size" cleanly, but it is a simplified,
% >>> idealized geometry -- a real dense-network plan at numMacroCells=19
% >>> would more likely use multiple rings or a hex grid, not one large
% >>> ring. Worth stating plainly if this figure is discussed with the
% >>> supervisor, not worth a more complex placement model for what Stage 8
% >>> is actually testing (network SIZE/density, not macro-siting realism).
% ---------------------------------------------------------------------

bsPositions = zeros(params.totalBS, 2);
bsTypes     = zeros(params.totalBS, 1);

macroDistance = params.gridSize / 3;
angles = 2*pi*(0:params.numMacroCells-1) / params.numMacroCells;
center = params.gridSize / 2;

for i = 1:params.numMacroCells
    bsPositions(i, :) = center + macroDistance * [cos(angles(i)), sin(angles(i))];
    bsTypes(i) = 1;
end

if isfield(params, 'minSmallToSmallDistance')
    minSmallToSmall = params.minSmallToSmallDistance;
else
    minSmallToSmall = 0;
end
if isfield(params, 'minMacroToSmallDistance')
    minMacroToSmall = params.minMacroToSmallDistance;
else
    minMacroToSmall = 0;
end
enforceISD = (minSmallToSmall > 0) || (minMacroToSmall > 0);

for i = 1:params.numSmallCells
    idx = params.numMacroCells + i;

    if ~enforceISD
        % ORIGINAL, unconstrained behavior -- exactly one rand() call,
        % unchanged from before this addition.
        bsPositions(idx, :) = rand(1, 2) * params.gridSize;
    else
        maxAttempts = 200;
        placed = false;
        candidate = [0, 0];
        for attempt = 1:maxAttempts
            candidate = rand(1, 2) * params.gridSize;

            okMacro = true;
            if minMacroToSmall > 0
                dMacro = sqrt(sum((bsPositions(1:params.numMacroCells, :) - candidate).^2, 2));
                okMacro = all(dMacro >= minMacroToSmall);
            end

            okSmall = true;
            if minSmallToSmall > 0 && i > 1
                dSmall = sqrt(sum((bsPositions(params.numMacroCells+1:idx-1, :) - candidate).^2, 2));
                okSmall = all(dSmall >= minSmallToSmall);
            end

            if okMacro && okSmall
                placed = true;
                break;
            end
        end
        bsPositions(idx, :) = candidate;
        if ~placed
            warning('deployBaseStations:isdNotSatisfied', ...
                ['Could not satisfy minSmallToSmallDistance=%.1fm / minMacroToSmallDistance=%.1fm ' ...
                 'for small cell %d/%d after %d attempts -- placed anyway (area may be too small/dense ' ...
                 'for this constraint combination).'], ...
                minSmallToSmall, minMacroToSmall, i, params.numSmallCells, maxAttempts);
        end
    end

    bsTypes(idx) = 2;
end

end
