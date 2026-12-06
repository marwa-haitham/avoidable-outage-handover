%STAGEA1_TRAIN_PPRISK_LSTM  Step A1c (part 2): train AI-A, the ONE
%   confirmatory P_pp LSTM (Experiment_Protocol_v2.10.txt Section 7's
%   "AI-A/AI-B TRAINING PLAN", fields (i)-(x)), per AI_Development_
%   LOCKED_20261110.txt (SHA-256 eb56da27961ca9ed8ec43349c148442ca8fb2
%   1bcfd7f4688158f495d4518123f) and StageA1_Decision_Revision_20261110
%   .txt (AI-B/P_sinrFail withdrawn from confirmatory scope -- this
%   script builds AI-A ONLY; no second model, no joint softmax, no
%   P_sinrFail anywhere in this file).
%
% PROVENANCE: every hyperparameter below is independently VERIFIED
% against the actual historical script, Stage3_Step2c_LSTM_Retraining_
% CleanFailure_v4.m (SHA-256
% b04bb99a8f27344400dd8db211a6d2a1f8df85de75ba6c0adafaeda151c378b1,
% re-checked directly against the file on disk before writing this
% script -- not asserted from memory), and Experiment_Protocol_v2.10
% .txt Section 7's TRAINING PLAN fields (i)-(x), NOT invented here.
%
% THREE DELIBERATE, DISCLOSED DEVIATIONS FROM THE HISTORICAL SCRIPT /
% FROM A LITERAL READING OF SECTION 7 -- flagged explicitly, not
% silently decided, per this project's standing practice:
%
%   (1) NO oversampling/Gaussian-jitter augmentation is applied here.
%       The historical script's OVERSAMPLE_FACTOR=20/JITTER_STD_DB=0.3/
%       rng(123) augmentation was applied ONLY to its "Failure" class
%       (confirmed by re-reading that script directly: PingPong was
%       NEVER oversampled in V2, V3, or V4 -- only class-weighted).
%       "Failure" in that sense is now P_sinrFail, which Field (i)'s
%       architecture correction made a SEPARATE model from AI-A -- and
%       StageA1_Decision_Revision_20261110.txt withdrew P_sinrFail/AI-B
%       from confirmatory scope entirely. So the ONE model this script
%       trains (AI-A, P_pp, classes {Ordinary, PingPong}) has no
%       historical or protocol basis for ANY oversampling step: its
%       minority class (PingPong) was always handled by class
%       weighting alone. rng(123) is therefore never invoked in this
%       file -- there is nothing for it to seed.
%   (2) rng(42) (historical: seeds the scenario-level 85/15 split's
%       random tie-break) is likewise never invoked here. B1 (Section
%       13 item 13, AI_Development_LOCKED) already fixes the run-level
%       85/15 split by EXPLICIT SEED RANGE -- training=10001-10085
%       (85 seeds), internal-validation=10086-10100 (15 seeds), the
%       exact same 85/15 proportion Section 7 field (v)'s positive-
%       count-ranked algorithm targets -- and names the two output
%       files this script loads below. This is a later, CLOSED,
%       supervisor-confirmed decision that supersedes/specializes
%       field (v)'s generic ranking algorithm for this implementation;
%       it still satisfies "whole runs never split across train/
%       validation" by construction (each seed's episodes land
%       entirely in one file). There is no tie-break left to draw, so
%       rng(42) has nothing to seed either.
%   (3) The data is loaded directly from StageA1_PPRisk_Training.mat /
%       StageA1_PPRisk_InternalVal.mat (produced by StageA1_Generate_
%       PPRisk_Dataset.m, already respecting the seed-pool wall) rather
%       than re-deriving a split from a combined pool.
%
% Everything else below (architecture, optimizer, epochs/batch,
% normalization=none, checkpoint metric, early stopping, calibration=
% none, the ONE still-applicable training RNG seed, one-shot training,
% NaN/non-convergence handling) is UNCHANGED from the historical script
% / Section 7's fields, carried over deliberately, not by default.

clear; clc;
fprintf('=== StageA1_Train_PPRisk_LSTM.m (AI-A, P_pp, Step A1c part 2) ===\n\n');

%% ---------------- Release pinning (Section 7 field (v)/(vi)) ----------------
vMatlab = ver('MATLAB');
% FIXED 10-Nov-2026: ver() matches by the toolbox's installation FOLDER
% name, not its display Name string (confirmed directly against
% MathWorks' own ver() reference page: "product is the name of the
% folder that contains the Contents.m file" -- NOT the Name column).
% Deep Learning Toolbox's folder is the historical 'nnet' (kept for
% backward compatibility since its Neural Network Toolbox days), so
% ver('Deep Learning Toolbox') can return empty even when the product IS
% installed -- a false negative in the PREVIOUS version of this check,
% independently verified against MATLAB Answers before being fixed here
% (not applied on request alone).
vDLT = ver('nnet');
fprintf('MATLAB release : %s (version %s)\n', vMatlab.Release, vMatlab.Version);
if ~isempty(vDLT)
    fprintf('Deep Learning Toolbox version: %s (%s)\n', vDLT.Version, vDLT.Name);
else
    error('StageA1_Train_PPRisk_LSTM:noDLT', 'Deep Learning Toolbox (folder ''nnet'') not found.');
end
fprintf(['NOTE: this protocol is pinned to MATLAB R2023b Update 7, per ' ...
    'Experiment_Protocol_v2.10.txt Section 7 field (v). Record the release ' ...
    'printed above in Baseline_Configuration_LOCKED if it differs from what ' ...
    'is already on file.\n\n']);

% Cheap pre-flight check (no data needed) that THIS release accepts the
% exact OutputNetwork spelling the protocol requires, per field (v)'s own
% "assertion must confirm... before trainingOptions is called" rule --
% fails LOUDLY here rather than silently picking a different network
% selection behavior later.
OUTPUT_NETWORK_VALUE = 'best-validation-loss';
try
    trainingOptions('adam', 'OutputNetwork', OUTPUT_NETWORK_VALUE); %#ok<NASGU>
    fprintf('Pre-flight check OK: this release accepts OutputNetwork=''%s''.\n\n', OUTPUT_NETWORK_VALUE);
catch ME
    error('StageA1_Train_PPRisk_LSTM:outputNetworkRejected', [...
        'trainingOptions rejected OutputNetwork=''%s'' on this release (%s). ' ...
        'Per Section 7 field (v), this is a KNOWN release-dependent spelling ' ...
        '(older releases: ''best-validation-loss''; newer: ''best-validation''). ' ...
        'STOP -- resolve this as a disclosed amendment (confirm which spelling ' ...
        'this exact installed release expects), not a silent substitution. ' ...
        'Original error: %s'], OUTPUT_NETWORK_VALUE, vMatlab.Release, ME.message);
end

%% ---------------- Load Stage A1 data (seed-pool wall already respected) ----------------
fprintf('Loading StageA1_PPRisk_Training.mat / StageA1_PPRisk_InternalVal.mat...\n');
S_train = load('StageA1_PPRisk_Training.mat',   'Xtrain', 'Ytrain', 'provTrain');
S_val   = load('StageA1_PPRisk_InternalVal.mat', 'Xval',   'Yval',   'provVal');

Xtrain = S_train.Xtrain;  Ytrain = S_train.Ytrain;
Xval   = S_val.Xval;      Yval   = S_val.Yval;

% Fixed canonical category order -- do NOT rely on categorical's
% first-appearance default order, which could differ between the
% training and validation files and would silently misalign
% classWeights against classificationLayer's 'Classes'.
% FIXED (independent-review catch, verified directly against MathWorks'
% categorical() doc page before adopting): "the data type of valueset
% and the data type of the input array must be the same" -- Ytrain/Yval
% are ALREADY categorical here, and the doc page never states what
% "same type" means when the input itself is categorical (it is only
% unambiguous for the string-array exception). Converting through
% string() first sidesteps that ambiguity entirely and is unconditionally
% documented-safe (string input + cell-array-of-char valueset is the
% explicit exception case), rather than relying on an untested corner
% case of categorical-input re-categorization.
CLASS_NAMES = {'Ordinary', 'PingPong'};
Ytrain = categorical(string(Ytrain), string(CLASS_NAMES), CLASS_NAMES);
Yval   = categorical(string(Yval),   string(CLASS_NAMES), CLASS_NAMES);

assert(~any(isundefined(Ytrain)), 'Ytrain contains a category outside {Ordinary,PingPong} -- check StageA1_PPRisk_Training.mat.');
assert(~any(isundefined(Yval)),   'Yval contains a category outside {Ordinary,PingPong} -- check StageA1_PPRisk_InternalVal.mat.');

fprintf('Training pool  : %d examples (seeds %d-%d)\n', numel(Ytrain), min(S_train.provTrain.seeds), max(S_train.provTrain.seeds));
fprintf('Validation pool: %d examples (seeds %d-%d)\n\n', numel(Yval), min(S_val.provVal.seeds), max(S_val.provVal.seeds));

%% ---------------- Defensive data-integrity checks (independent-review addition) ----------------
% Catches a malformed/transposed sequence shape, a stray NaN/Inf, or a
% seed-pool-wall violation BEFORE spending training time on bad data --
% cheap to run once, and consistent with this project's standing
% practice of verifying rather than assuming an upstream file is correct.
assert(iscell(Xtrain) && iscell(Xval), 'Xtrain and Xval must be cell arrays.');
assert(numel(Xtrain) == numel(Ytrain), 'Xtrain/Ytrain example-count mismatch.');
assert(numel(Xval)   == numel(Yval),   'Xval/Yval example-count mismatch.');

isValidTrain = cellfun(@(x) isnumeric(x) && isequal(size(x), [2 92]) && all(isfinite(x(:))), Xtrain);
isValidVal   = cellfun(@(x) isnumeric(x) && isequal(size(x), [2 92]) && all(isfinite(x(:))), Xval);
assert(all(isValidTrain), 'Training data contains malformed, NaN/Inf, or non-2x92 sequences.');
assert(all(isValidVal),   'Validation data contains malformed, NaN/Inf, or non-2x92 sequences.');

assert(isequal(sort(S_train.provTrain.seeds(:))', 10001:10085), 'Unexpected Training seed pool (expected 10001-10085).');
assert(isequal(sort(S_val.provVal.seeds(:))',     10086:10100), 'Unexpected internal-validation seed pool (expected 10086-10100).');
assert(isempty(intersect(S_train.provTrain.seeds, S_val.provVal.seeds)), 'Training/internal-validation seed overlap detected.');
fprintf('Data-integrity checks passed: shapes, finiteness, and seed-pool wall all confirmed.\n\n');

%% ---------------- Class weights: effective-number-of-samples, beta_m=1-1/N_max (field (i)) ----------------
% Cui, Y., Jia, M., Lin, T.-Y., Song, Y., & Belongie, S. (2019),
% "Class-Balanced Loss Based on Effective Number of Samples," CVPR 2019,
% https://arxiv.org/abs/1901.05555 -- SAME functional form as the
% historical script (effectiveNum = 1-beta^n; weight = (1-beta)/
% effectiveNum; renormalized so the count-weighted average weight is 1),
% with beta recalibrated per AI_Development_LOCKED's deterministic
% formula for THIS model's own (non-augmented -- see header deviation
% (1)) training population, instead of the historical script's hand-
% tuned 0.99999 (which was calibrated for a different, 3-class,
% differently-sized, oversampled population).
trainClassCounts = countcats(Ytrain); % order matches CLASS_NAMES / categories(Ytrain)
Nmax = max(trainClassCounts);
Nmin = min(trainClassCounts);
BETA_REWEIGHT = 1 - 1/Nmax;

effectiveNum = 1 - BETA_REWEIGHT .^ double(trainClassCounts);
classWeights = (1 - BETA_REWEIGHT) ./ effectiveNum;
classWeights = classWeights / (sum(classWeights .* trainClassCounts) / numel(Ytrain));

fprintf('Class weights -- effective-number-of-samples (beta=%.8f = 1-1/%d):\n', BETA_REWEIGHT, Nmax);
fprintf('  %-10s | %-8s | %-9s\n', 'Class', 'count', 'weight');
for c = 1:numel(CLASS_NAMES)
    fprintf('  %-10s | %8d | %9.4f\n', CLASS_NAMES{c}, trainClassCounts(c), classWeights(c));
end
fprintf('  (imbalance ratio %s:%s = %.2f:1)\n\n', CLASS_NAMES{trainClassCounts==Nmax}, CLASS_NAMES{trainClassCounts==Nmin}, Nmax/Nmin);

%% ---------------- Architecture (field (i), AI-A -- UNCHANGED from historical script) ----------------
numFeatures = 2;
numClasses  = numel(CLASS_NAMES);

layers = [
    sequenceInputLayer(numFeatures, 'Name', 'input')
    lstmLayer(64, 'OutputMode', 'last', 'Name', 'lstm1')
    fullyConnectedLayer(32, 'Name', 'fc1')
    reluLayer('Name', 'relu1')
    dropoutLayer(0.3, 'Name', 'drop1')
    fullyConnectedLayer(numClasses, 'Name', 'fc2')
    softmaxLayer('Name', 'softmax')
    classificationLayer('Name', 'output', 'Classes', CLASS_NAMES, 'ClassWeights', classWeights)
];

%% ---------------- Training options (fields (ii),(iii),(v),(vi) -- UNCHANGED from historical script) ----------------
options = trainingOptions('adam', ...
    'MaxEpochs', 12, ...
    'MiniBatchSize', 256, ...
    'InitialLearnRate', 1e-3, ...
    'GradientThreshold', 1, ...
    'Shuffle', 'every-epoch', ...
    'ValidationData', {Xval, Yval}, ...
    'ValidationFrequency', max(1, floor(numel(Xtrain)/256/5)), ...
    'ValidationPatience', 5, ...
    'OutputNetwork', OUTPUT_NETWORK_VALUE, ...
    'Plots', 'training-progress', ...
    'Verbose', true, ...
    'ExecutionEnvironment', 'auto');
% Field (vi): ObjectiveMetricName left at its default (validation loss)
% -- never overridden, stated explicitly rather than silently assumed.
% Field (iv): no normalization of any kind is applied -- raw dB values
% go straight into sequenceInputLayer, exactly as the historical script
% and field (iv) both specify.
% Field (vii): no post-hoc calibration -- raw softmax outputs are used
% directly as P_pp.

%% ---------------- Training RNG (field (viii) -- ONLY the applicable seed; see header deviations (1)/(2)) ----------------
rng(777001, 'twister'); % weight initialization + minibatch-shuffling randomness

%% ---------------- Train (field (ix): exactly ONE pre-specified run) ----------------
fprintf('Starting training (AI-A, P_pp, %d examples, %d epochs max)...\n\n', numel(Ytrain), options.MaxEpochs);
[net, trainInfo] = trainNetwork(Xtrain, Ytrain, layers, options);

%% ---------------- Field (x): training failure/tie handling ----------------
trainLossHasNaN = any(isnan(trainInfo.TrainingLoss));
valLossField = trainInfo.ValidationLoss;
valLossVals = valLossField(~isnan(valLossField)); % keep only the steps where validation actually ran
if trainLossHasNaN || isempty(valLossVals)
    error('StageA1_Train_PPRisk_LSTM:nonConvergence', [...
        'Training produced NaN training loss or no recorded validation loss. ' ...
        'Per Section 7 field (x), this run is ABORTED and must be logged in full ' ...
        '(loss curve, last valid epoch) and treated as a STAGE A1 BLOCKING event ' ...
        'requiring a new, disclosed configuration revision -- never a silent retry ' ...
        'of the identical configuration.']);
end
bestValLoss = min(valLossVals);
fprintf('Training finished. Min validation loss = %.6f.\n', bestValLoss);

% FIXED (independent-review catch): the previous draft of this script
% ASSERTED, in a comment, that OutputNetwork='best-validation-loss'
% resolves an exact tie by picking the earliest epoch -- but MathWorks'
% own trainingOptions/trainNetwork documentation does not actually state
% this anywhere; it was an unverified claim, exactly the kind of
% unchecked assertion this project's standing practice exists to catch.
% Field (v)'s "earliest epoch on tie" text is this PROTOCOL's own
% pre-registered convention, not a documented guarantee about what
% MATLAB's internal OutputNetwork selection does -- so if an exact tie
% actually occurs, this script does not silently assume which checkpoint
% MATLAB returned; it stops and requires the tie to be inspected and
% documented by hand.
tiedIdx = find(valLossField == bestValLoss);
if numel(tiedIdx) > 1
    error('StageA1_Train_PPRisk_LSTM:exactValidationTie', [...
        'Multiple checkpoints (iterations: %s) have EXACTLY identical ' ...
        'minimum validation loss (%.6f). MATLAB''s documented behavior ' ...
        'for which one OutputNetwork=''best-validation-loss'' returns in ' ...
        'this case is not stated in the official documentation. Per this ' ...
        'protocol''s own pre-registered tie-break convention (Section 7 ' ...
        'field (v): earliest epoch), STOP and document this tie by hand ' ...
        '(inspect trainInfo.ValidationLoss) rather than assuming which ' ...
        'checkpoint was actually selected.'], mat2str(tiedIdx), bestValLoss);
end

%% ---------------- Evaluate on the internal-validation pool (diagnostic, NOT DeltaH_max selection) ----------------
YPred = classify(net, Xval);
confMat = confusionmat(Yval, YPred, 'Order', CLASS_NAMES);

fprintf('================ Per-class internal-validation metrics (diagnostic only) ================\n');
fprintf(' Class      | Precision | Recall  | F1-score | Support\n');
fprintf('----------------------------------------------------------------\n');
for c = 1:numClasses
    tp = confMat(c,c);
    fp = sum(confMat(:,c)) - tp;
    fn = sum(confMat(c,:)) - tp;
    precision = tp / max(tp+fp, 1);
    recall    = tp / max(tp+fn, 1);
    f1        = 2*precision*recall / max(precision+recall, eps);
    fprintf(' %-10s |   %.3f   |  %.3f  |   %.3f  |  %6d\n', ...
        CLASS_NAMES{c}, precision, recall, f1, sum(confMat(c,:)));
end
overallAcc = sum(diag(confMat)) / sum(confMat(:));
fprintf('\nOverall internal-validation accuracy: %.2f%%\n', 100*overallAcc);
fprintf(['(This is a DIAGNOSTIC sanity check only -- it is NOT the DeltaH_max ' ...
    'selection step, which has its own pre-specified safety-screen/J-score ' ...
    'procedure in StageA1_Tune_DeltaHmax.m, and it is NOT Model-Validation.)\n\n']);

try
    figure('Name', 'Stage A1 -- AI-A (P_pp) internal-validation confusion matrix', 'Position', [100 100 600 500]);
    cm = confusionchart(Yval, YPred, 'RowSummary', 'row-normalized', 'ColumnSummary', 'column-normalized');
    cm.Title = 'AI-A (P_pp LSTM) -- internal-validation confusion matrix (diagnostic)';
    saveas(gcf, 'StageA1_PPRisk_LSTM_ConfusionMatrix.png');
    fprintf('Saved: StageA1_PPRisk_LSTM_ConfusionMatrix.png\n');
catch ME
    fprintf('(Confusion-matrix plot skipped -- no graphical display available: %s)\n', ME.message);
end

%% ---------------- Save the trained model + full provenance ----------------
trainingReleaseInfo = struct('matlabRelease', vMatlab.Release, 'matlabVersion', vMatlab.Version, ...
    'deepLearningToolboxVersion', vDLT.Version, 'outputNetworkValueUsed', OUTPUT_NETWORK_VALUE);

save('StageA1_PPRisk_LSTM_Model.mat', 'net', 'trainInfo', 'CLASS_NAMES', 'BETA_REWEIGHT', ...
     'classWeights', 'trainClassCounts', 'trainingReleaseInfo', 'confMat');
fprintf('\nSaved: StageA1_PPRisk_LSTM_Model.mat\n');
fprintf('Next (Step A1c, part 3): StageA1_Tune_DeltaHmax.m -- DeltaH_max\n');
fprintf('selection on internal-validation seeds (10086-10100) ONLY, per the\n');
fprintf('safety screen + J-score procedure in AI_Development_LOCKED_20261110.txt.\n');
fprintf('DeltaH_max must be frozen BEFORE Model-Validation (500001-500030) is opened.\n');
