function results = testWalkEngine()
%TESTWALKENGINE Offline tests of the shared AWG walk engine (ExperimentAWGWalk).
%
%   matlab -batch "cd('<repo>/Setup 7/tests/awg'); testWalkEngine"
%
% Runs AwgTestSweep end to end on the simulated AWG and detector. The reference is a classic
% run: every point measured on its own, so its data cannot be misfiled. Needs a fresh MATLAB.

    env = awgTestSetup();
    ref = classicReference(env);
    tests = {
        @walkFilesDataUnderTheRightPoints
        @twoChannelsWalkTogether
        @lostTriggerIsCaughtAndRedone
        @repeatedFailuresStopTheRun
        @cacheSkipsTheUploadAndOutputsComeBack
        @snappedSweepValuesHitTheCache
        @splitBlocksUploadTheSameSteps
        @passesPerRunFitTheBudgets
        @triggerCountMismatchIsRefused
        @tooManyStepsIsRefused
        @leadInDespiteStaleFixDelays
    };
    results = struct('name', {}, 'ok', {}, 'msg', {});
    for k = 1:numel(tests)
        name = func2str(tests{k});
        env.awg.Reset();
        env.model.dropTriggers = [];
        try
            tests{k}(env, ref);
            results(end+1) = struct('name', name, 'ok', true, 'msg', ''); %#ok<AGROW>
            fprintf('PASS  %s\n', name);
        catch err
            results(end+1) = struct('name', name, 'ok', false, 'msg', err.message); %#ok<AGROW>
            fprintf('FAIL  %s: %s (%s:%d)\n', name, err.message, err.stack(1).name, err.stack(1).line);
        end
    end
    nFail = sum(~[results.ok]);
    fprintf('\n%d of %d engine tests passed.\n', numel(results) - nFail, numel(results));
end

%% Helpers
function exp = newSweep(varargin)
    exp = AwgTestSweep();
    for k = 1:2:numel(varargin)
        exp.(varargin{k}) = varargin{k+1};
    end
end

function log = runQuietly(exp, how) %#ok<INUSL>
    if nargin < 2; how = 'run'; end
    log = evalc(['exp.' how ';']);
    assert(~contains(log, 'Could not save'), 'the experiment could not save its data:\n%s', log);
end

function ref = classicReference(env)
    % Every point on its own (classic): signal per point for one average.
    env.awg.Reset();
    exp = newSweep('useSequenceWalk', false, 'averages', 1);
    runQuietly(exp);
    ref.signal = exp.signal(:, :, 1);
    ref.N = numel(exp.x);
    assert(exp.classicSetupCalls == ref.N, 'classicPointSetup was called %d times for %d points', ...
        exp.classicSetupCalls, ref.N);
    assert(numel(unique(round(ref.signal(1, :), 9))) == ref.N, 'the reference must tell every point apart');
end

function assertMatches(exp, ref, what)
    assert(exp.currIter == exp.averages, '%s: completed %d of %d averages', what, exp.currIter, exp.averages);
    for a = 1:exp.currIter
        d = max(abs(exp.signal(:, :, a) - ref.signal), [], 'all');
        assert(d < 1e-12, '%s: average %d differs from the classic reference by %g', what, a, d);
    end
end

%% Tests
function walkFilesDataUnderTheRightPoints(~, ref)
    exp = newSweep('averages', 3);
    runQuietly(exp);
    assert(exp.currIter == 3, 'ran %d averages, expected 3', exp.currIter);
    assertMatches(exp, ref, 'walk');
    assert(isequal(sort(exp.walkOrder), 1:ref.N), 'walkOrder must be a permutation');
    assert(exp.walkStats.newOrderSeconds > 0, 'the last average must have drawn a new order');
    assert(exp.walkStats.retries == 0, 'no retries expected, got %d', exp.walkStats.retries);
    assert(numel(exp.signalParam.value) == ref.N, 'signalParam must have one value per point');
end

function twoChannelsWalkTogether(env, ref)
    exp = newSweep('averages', 2, 'nChannels', 2);
    runQuietly(exp);
    assertMatches(exp, ref, 'two channels');
    s1 =env.model.sequenceSteps(env.model.assigned{1});
    s2 = env.model.sequenceSteps(env.model.assigned{2});
    assert(~strcmp(env.model.assigned{1}, env.model.assigned{2}), 'each output plays its own sequence');
    assert(isequal(s1.rcount, s2.rcount) && isequal(s1.trig, s2.trig), 'both sequences must walk in step');
end

function lostTriggerIsCaughtAndRedone(env, ref)
    exp = newSweep('averages', 1, 'passesPerRun', 10);      % 3 runs of 10 passes
    blocksPerRun = (ref.N + exp.walkWarmupTriggers) * 10;
    env.model.dropTriggers = env.model.triggerCount + blocksPerRun + 5;   % in run 2
    runQuietly(exp);
    assert(exp.walkStats.retries == 1, 'expected 1 retry, got %d', exp.walkStats.retries);
    assert(exp.walkStats.runs == 3, 'expected 3 runs, got %d', exp.walkStats.runs);
    assertMatches(exp, ref, 'after a lost trigger');
end

function repeatedFailuresStopTheRun(env, ~)
    exp = newSweep('averages', 1, 'passesPerRun', 10);
    env.model.dropTriggers = env.model.triggerCount + (7:7:20000);   % every run misaligned
    runQuietly(exp);
    assert(exp.walkStats.retries == exp.MAX_TRIALS, 'expected %d retries, got %d', exp.MAX_TRIALS, exp.walkStats.retries);
    assert(exp.currIter == 0, 'the failed average must not count (currIter %d)', exp.currIter);
end

function cacheSkipsTheUploadAndOutputsComeBack(env, ref)
    keep = env.awg.keepOn;
    restore = onCleanup(@() setKeepOn(env.awg, keep));
    env.awg.keepOn = false;                                  % wrapUp switches the outputs off
    exp = newSweep('averages', 1);
    runQuietly(exp);
    assert(strcmp(exp.awgLoadSource, 'upload'), 'first run must upload');
    assert(~any(env.model.outputOn), 'outputs must be off after the run (keepOn = false)');
    nCmd = env.awg.commandCount;
    runQuietly(exp, 'restart');
    assert(strcmp(exp.awgLoadSource, 'cache'), 'second run must hit the cache, got %s', exp.awgLoadSource);
    assertMatches(exp, ref, 'cache hit with outputs switched back on');
    assert(env.awg.commandCount - nCmd < 200, 'a cache hit sent %d commands', env.awg.commandCount - nCmd);
end

function setKeepOn(awg, v)
    awg.keepOn = v;
end

function snappedSweepValuesHitTheCache(~, ~)
    requested = [1.2 2.4 3.1 4.4 5.2 6.3];
    exp = newSweep('averages', 1, 'snap', true, 'x', requested);
    runQuietly(exp);
    assert(isequal(exp.x, round(requested)), 'x must be snapped');
    assert(strcmp(exp.awgLoadSource, 'upload'), 'first run must upload');
    runQuietly(exp, 'restart');
    assert(strcmp(exp.awgLoadSource, 'cache'), 'the snapped values must hit the cache');
    exp2 = newSweep('averages', 1, 'snap', true, 'x', requested);
    runQuietly(exp2);
    assert(strcmp(exp2.awgLoadSource, 'cache'), 'the requested values must hit the cache too');
    assert(isequal(exp2.x, round(requested)), 'a cache hit must restore the snapped values');
end

function splitBlocksUploadTheSameSteps(env, ~)
    steps = cell(1, 2);
    for k = 1:2
        env.awg.Reset();
        exp = newSweep('averages', 1, 'newOrderEveryAverage', false, 'splitBlocks', k == 2);
        rng(7);
        runQuietly(exp);
        s = env.model.sequenceSteps(env.model.assigned{1});
        steps{k} = {s.wav, s.rcount, s.trig};
    end
    assert(isequal(steps{1}, steps{2}), 'split blocks must merge into the same steps');
end

function passesPerRunFitTheBudgets(env, ref)
    blocks = ref.N + 1;
    exp = newSweep('averages', 1, 'maxDigitizerSegments', 100, 'repeats', 31);
    runQuietly(exp);
    P = floor(100 / (2 * blocks));
    nRuns = ceil(31 / P);
    assert(exp.runsPerAverage == nRuns && exp.passesPerRunUsed == ceil(31 / nRuns), ...
        'segment budget: %d runs x %d passes', exp.runsPerAverage, exp.passesPerRunUsed);
    assert(env.pg.repeats == blocks * exp.passesPerRunUsed, 'pg.repeats %d', env.pg.repeats);
    assert(env.spcm.nReadsPrepared == 2 * env.pg.repeats, 'digitizer prepared for %d reads', env.spcm.nReadsPrepared);
    exp = newSweep('averages', 1, 'repeats', 30);
    runQuietly(exp);
    assert(exp.runsPerAverage == 1 && exp.passesPerRunUsed == 30, 'no budget bound: one run of 30 passes');
end

function triggerCountMismatchIsRefused(~, ~)
    exp = newSweep('averages', 1, 'pgTriggers', 2);
    try
        runQuietly(exp);
    catch err
        assert(contains(err.message, 'fires 2 AWG trigger'), 'wrong error: %s', err.message);
        return
    end
    error('a pulse sequence with 2 triggers per repeat for 1-trigger blocks must be refused');
end

function tooManyStepsIsRefused(~, ~)
    exp = newSweep('averages', 1, 'x', 1:10, 'extraSteps', 900);
    try
        runQuietly(exp);
    catch err
        assert(contains(err.message, 'more than the AWG'), 'wrong error: %s', err.message);
        return
    end
    error('a walk sequence over the step limit must be refused');
end

function leadInDespiteStaleFixDelays(env, ref)
    % labDriverCheck and the delay calibrations leave pg.fixDelays = 0 behind
    env.pg.fixDelays = 0;
    exp = newSweep('averages', 1);
    runQuietly(exp);
    assert(exp.walkStats.retries == 0, '%d retries: the walk lost its lead-in', exp.walkStats.retries);
    assertMatches(exp, ref, 'after pg.fixDelays was left 0');
end
