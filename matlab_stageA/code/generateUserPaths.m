function trajectories = generateUserPaths(params)
%GENERATEUSERPATHS Bounded mobility model with REFLECTING boundaries.
%
%   FIX (replaces the earlier "straight line toward a point that can lie
%   far outside the grid, then hard-clip every sample to the wall" model).
%   That model froze users against a wall for the large majority of the
%   simulation once their straight-line path crossed the boundary -- with
%   speeds of 1-4 m/s and a 500 m grid, most users hit a wall within the
%   first 100-200 s and then sat essentially static for the rest of the
%   run, which silently invalidated most mobility-driven handover
%   statistics (see project notes).
%
%   Here each user instead moves step-by-step at a (roughly) constant
%   speed and direction; whenever a step would cross a wall, the velocity
%   component perpendicular to that wall is reflected (mirror bounce), so
%   the user keeps moving realistically for the ENTIRE simulation instead
%   of freezing. This is the standard reflecting-boundary variant of the
%   Random Direction mobility model used in mobile-network simulation
%   (the bounded/reflecting member of the Random Waypoint family, e.g.
%   Bettstetter et al., "The Random Waypoint Mobility Model").
%
%   trajectories: numUsers x numSteps x 2
%
%   Part of the shared Stage-0 engine -- fix bugs HERE ONLY.
%
% ---------------------------------------------------------------------
% >>> STAGE 4 ADDITION -- optional per-user SPEED PROFILE (mobility
% >>> heterogeneity). Set params.speedProfile to one of:
% >>>
% >>>   (absent / not set)  -- ORIGINAL behavior, byte-for-byte identical
% >>>                          RNG call sequence for position/speed/
% >>>                          direction draws: speed = 1 + rand()*3 m/s
% >>>                          for every user (pedestrian, 1-4 m/s). Every
% >>>                          Stage 1/2/3 result used this path and
% >>>                          remains valid and reproducible under the
% >>>                          SAME seeds.
% >>>   'pedestrian'        -- same as above, explicit.
% >>>   'vehicular'         -- EVERY user drawn from 10-20 m/s
% >>>                          (~36-72 km/h, urban vehicular range) --
% >>>                          a uniformly "harder" scenario than anything
% >>>                          tested in Stage 1-3.
% >>>   'mixed'             -- each user independently drawn as vehicular
% >>>                          with probability params.mixedVehicularFraction
% >>>                          (default 0.4 if that field is absent),
% >>>                          otherwise pedestrian -- a heterogeneous
% >>>                          population within the SAME simulation run,
% >>>                          which a single fixed classical hysteresis/
% >>>                          TTT setting cannot be simultaneously
% >>>                          optimal for.
% >>>
% >>> This is purely additive: the LSTM model used downstream is NOT
% >>> retrained here and NOT touched by this file -- Stage 4's first
% >>> question is whether the EXISTING pedestrian-trained model still
% >>> helps (or how it behaves) when the traffic mix it sees at runtime
% >>> includes speeds it never saw during training.
% ---------------------------------------------------------------------
% >>> STAGE 10 ADDITION -- two more speedProfile values, and a real fix
% >>> to the mobility jitter term that was documented but never actually
% >>> landed in this file (see the two notes below). Both additions below
% >>> are purely additive: 'pedestrian'/'vehicular'/'mixed' are untouched.
% >>>
% >>>   'cyclist'    -- EVERY user drawn from 4.2-6.0 m/s (~15-22 km/h).
% >>>                   Source: Schuhmacher et al., "Comparison of cyclist
% >>>                   speed..." (2025), pooled urban cycling speed data.
% >>>   'urbanMulti' -- a more realistic single population containing all
% >>>                   THREE of pedestrian/cyclist/vehicular at once, each
% >>>                   user independently assigned a category by a
% >>>                   categorical draw with probabilities:
% >>>                     P(pedestrian) = params.urbanMultiPedFraction     (default 0.50)
% >>>                     P(cyclist)    = params.urbanMultiCyclistFraction (default 0.20)
% >>>                     P(vehicular)  = 1 - the two above                (default 0.30)
% >>>                   NOTE ON THE PROPORTIONS: the per-category SPEED
% >>>                   RANGES above are literature-sourced; these
% >>>                   POPULATION PROPORTIONS are not -- there is no
% >>>                   single cited "the" urban mode-share number that
% >>>                   would apply to an arbitrary simulated 500 m grid.
% >>>                   50/20/30 is a stated, disclosed modeling choice
% >>>                   (a busy mixed urban area with a meaningful cyclist
% >>>                   and vehicle presence, not overwhelmingly one mode),
% >>>                   deliberately exposed as three params fields so it
% >>>                   can be changed or justified differently later
% >>>                   without editing this file again.
% >>>
% >>> ALSO FIXED THIS STAGE: the per-step stochastic jitter term was
% >>> supposed to be scaled by sqrt(params.timeStep) starting Stage 1 (see
% >>> Stage1_A3_Baseline_MonteCarlo.m header, fix #9 -- "the mobility
% >>> jitter term in generateUserPaths.m is scaled by sqrt(timeStep) (fixed
% >>> this stage)"). That fix was written into a side copy of this file at
% >>> the time but never actually landed in the copy every stage has
% >>> actually been calling -- this file still had the un-scaled
% >>> `0.5*randn(1,2)` term. Applying it now:
% >>>   - WHY it matters physically: this jitter is a random-walk /
% >>>     Brownian-type perturbation. Its VARIANCE should accumulate
% >>>     linearly with elapsed real time regardless of how finely that
% >>>     time is sliced into steps -- which requires each step's standard
% >>>     deviation to scale as sqrt(dt) (a step's variance is then
% >>>     dt-proportional, so summing numSteps independent steps over a
% >>>     fixed total duration gives the same total variance no matter the
% >>>     step size). Leaving it unscaled means a finer timeStep makes
% >>>     simulated mobility "noisier" purely as a discretization artifact,
% >>>     not real user behavior -- and every stage since Stage 1 has run
% >>>     at timeStep=0.1 s (10,000 steps per 1000 s run), so this was not
% >>>     a no-op: it applies a flat 0.5-m-std kick every 0.1 s regardless
% >>>     of dt, i.e. about sqrt(0.1)/1 =~ 3.16x more jitter std than the
% >>>     physically-correct, resolution-independent value.
% >>>   - WHY it did NOT bias any classical-vs-AI comparison already
% >>>     reported (Stage 1-9): every paired run uses rng(seed+run) BEFORE
% >>>     generating trajectories, and the classical and AI arms of a pair
% >>>     are evaluated on the SAME generated trajectories/SINR history
% >>>     (see e.g. Stage7/Stage9's shared sinrMaster passed into both
% >>>     conditions). The over-large jitter was identical noise seen by
% >>>     both arms of every comparison, so relative differences (the
% >>>     entire basis of every "AI vs Classical" conclusion so far) are
% >>>     unaffected. It only means the ABSOLUTE mobility statistics were
% >>>     not perfectly physically calibrated -- worth fixing cleanly now,
% >>>     but not a reason to distrust any existing significance result.
% ---------------------------------------------------------------------

margin = 10; % stay >= 10 m from the outer wall (matches the small-cell deployment margin)
lo = margin;
hi = params.gridSize - margin;

if isfield(params, 'speedProfile')
    speedProfile = params.speedProfile;
else
    speedProfile = 'pedestrian';
end
if isfield(params, 'mixedVehicularFraction')
    mixedVehicularFraction = params.mixedVehicularFraction;
else
    mixedVehicularFraction = 0.4;
end
if isfield(params, 'urbanMultiPedFraction')
    urbanMultiPedFraction = params.urbanMultiPedFraction;
else
    urbanMultiPedFraction = 0.50;
end
if isfield(params, 'urbanMultiCyclistFraction')
    urbanMultiCyclistFraction = params.urbanMultiCyclistFraction;
else
    urbanMultiCyclistFraction = 0.20;
end
% (remainder, 1 - ped - cyclist, is vehicular -- default 0.30)

trajectories = zeros(params.numUsers, params.numSteps, 2);

for u = 1:params.numUsers
    pos = lo + rand(1, 2) * (hi - lo);   % valid starting position, inside the box

    switch speedProfile
        case 'pedestrian'
            speed = 1 + rand() * 3;              % 1-4 m/s -- UNCHANGED, same single rand() call as the original file
        case 'vehicular'
            speed = 10 + rand() * 10;             % 10-20 m/s (~36-72 km/h)
        case 'mixed'
            if rand() < mixedVehicularFraction
                speed = 10 + rand() * 10;         % this user: vehicular
            else
                speed = 1 + rand() * 3;           % this user: pedestrian
            end
        case 'cyclist'
            speed = 4.2 + rand() * 1.8;           % 4.2-6.0 m/s (Schuhmacher et al. 2025)
        case 'urbanMulti'
            r = rand();
            if r < urbanMultiPedFraction
                speed = 1 + rand() * 3;           % this user: pedestrian
            elseif r < urbanMultiPedFraction + urbanMultiCyclistFraction
                speed = 4.2 + rand() * 1.8;       % this user: cyclist
            else
                speed = 10 + rand() * 10;         % this user: vehicular
            end
        otherwise
            error('generateUserPaths:badSpeedProfile', ...
                'params.speedProfile must be ''pedestrian'', ''vehicular'', ''mixed'', ''cyclist'', or ''urbanMulti'' (got ''%s'').', speedProfile);
    end

    direction = rand() * 2 * pi;
    vel = speed * [cos(direction), sin(direction)];

    for t = 1:params.numSteps
        trajectories(u, t, :) = pos;

        % Jitter scaled by sqrt(timeStep) -- see "STAGE 10 ADDITION" note
        % above for why this is the physically correct discretization.
        step = vel * params.timeStep + 0.5 * sqrt(params.timeStep) * randn(1, 2);
        nextPos = pos + step;

        % Reflect off each wall independently (a small guarded loop
        % handles the (essentially impossible at these speeds) case of
        % overshooting past a second wall in one step).
        for d = 1:2
            guard = 0;
            while (nextPos(d) < lo || nextPos(d) > hi) && guard < 10
                if nextPos(d) < lo
                    nextPos(d) = 2*lo - nextPos(d);
                else
                    nextPos(d) = 2*hi - nextPos(d);
                end
                vel(d) = -vel(d);
                guard = guard + 1;
            end
        end

        pos = nextPos;
    end
end

end
