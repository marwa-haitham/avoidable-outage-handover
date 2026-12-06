%STAGEA4_SWEEP_NUMSMALLCELLS_MAKEPLOT  Builds the native-MATLAB quick-look
%   chart for the ALREADY-COMPLETED NumSmallCells sweep, reading only its
%   saved CSV (StageA4_Sweep_NumSmallCells_PerSeed_Results.csv). Use this
%   if the auto-chart step inside StageA4_Sweep_NumSmallCells.m did not
%   produce a PNG (e.g. an older MATLAB release without exportgraphics),
%   or any time you want to rebuild the chart without rerunning anything.
%
% DOES NOT RERUN ANY SIMULATION. It reads only the per-seed numbers your
%   completed run already saved. Run this in the same folder as that CSV.
%
% Output: StageA4_Sweep_NumSmallCells_Charts_MATLAB.png
% =========================================================================

clear; clc;

csvFile = 'StageA4_Sweep_NumSmallCells_PerSeed_Results.csv';
assert(exist(csvFile, 'file') == 2, ...
    'Cannot find %s. Run this script in the same folder where the sweep saved its CSV.', csvFile);

perSeedTable = readtable(csvFile);

grid      = [5, 10, 15, 20, 25];
gridLabel = {'5', '10 (baseline)', '15', '20', '25'};

localBuildAndSaveCharts(perSeedTable, grid, gridLabel, 'NumSmallCells', ...
    'StageA4_Sweep_NumSmallCells_Charts_MATLAB.png', 'Number of small cells');

%% ================= Local helper functions =================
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
