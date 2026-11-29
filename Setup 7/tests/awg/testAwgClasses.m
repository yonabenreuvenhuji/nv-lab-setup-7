function results = testAwgClasses()
%TESTAWGCLASSES Offline checks of the AWG experiment classes that run on the walk engine.
%
%   matlab -batch "cd('<repo>/Setup 7/tests/awg'); testAwgClasses"
%
% For each class: walk data must equal classic data point by point (classic measures every
% point on its own, so it cannot misfile anything), and a second run must hit the load cache.
% Settings as in the run script, with few repeats. Needs a fresh MATLAB.

    env = awgTestSetup();
    tests = {
        @rabiWalkMatchesClassic
        @rabiSecondRunHitsTheCache
        @mwQuadratureWalkMatchesClassic
        @esrWalkMatchesClassic
        @esrPaddingFollowsTheGap
        @esrCacheFollowsTheGap
        @pulsedWalkMatchesClassic
        @pulsedSequencePlotDraws
    };
    results = struct('name', {}, 'ok', {}, 'msg', {});
    for k = 1:numel(tests)
        name = func2str(tests{k});
        env.awg.Reset();
        try
            tests{k}(env);
            results(end+1) = struct('name', name, 'ok', true, 'msg', ''); %#ok<AGROW>
            fprintf('PASS  %s\n', name);
        catch err
            results(end+1) = struct('name', name, 'ok', false, 'msg', err.message); %#ok<AGROW>
            fprintf('FAIL  %s: %s (%s:%d)\n', name, err.message, err.stack(1).name, err.stack(1).line);
        end
    end
    nFail = sum(~[results.ok]);
    fprintf('\n%d of %d class tests passed.\n', numel(results) - nFail, numel(results));
end

function exp = runClass(env, className, settings)
    c = struct('name', className, 'className', className, 'settings', {settings});
    [exp, log] = awgRunConfig(c, env);
    assert(~contains(log, 'Could not save'), '%s could not save its data', className);
end

function rabi = rabiSettings(extra)
    rabi = [{'nChannels', 2, 'amplitude', -16 + [0 0], 'timeDelay', 0, 'repeats', 12, ...
             'averages', 2, 'isTracking', 0, 'balancedSequence', 1, 'shouldAutosave', false, ...
             'tau', round(0.02 : 0.037 : 1.2, 3)}, extra];
end

function rabiWalkMatchesClassic(env)
    classic = runClass(env, 'AWGExpRabi', rabiSettings({'useSequenceWalk', false}));
    sigC = classic.signal; xC = classic.tau;
    doneC = classic.currIter == classic.averages;   % read now: the next object deletes this one
    walk = runClass(env, 'AWGExpRabi', rabiSettings({}));
    assert(doneC && walk.currIter == walk.averages, 'not every average completed (walk %d)', walk.currIter);
    assert(isequal(walk.tau, xC), 'walk and classic swept different taus');
    for a = 1:walk.currIter
        d = max(abs(walk.signal(:, :, a) - sigC(:, :, a)), [], 'all');
        assert(d < 1e-12, 'Rabi average %d: walk differs from classic by %g', a, d);
    end
    assert(numel(unique(round(sigC(1, :, 1), 9))) > numel(xC) / 2, 'the points must read differently');
    assert(walk.walkStats.retries == 0, 'no retries expected');
end

function rabiSecondRunHitsTheCache(env)
    b = runClass(env, 'AWGExpRabi', rabiSettings({'averages', 1}));
    assert(strcmp(b.awgLoadSource, 'upload'), 'first run must upload');
    snapped = b.tau;
    evalc('b.restart;');
    assert(strcmp(b.awgLoadSource, 'cache'), 'second run must hit the cache');
    assert(isequal(b.tau, snapped), 'the snapped taus must stay');
end

function mwQuadratureWalkMatchesClassic(env)
    q = {'nChannels', 2, 'amplitudeDiff', [0 0], 'amplitude', -16 + [0 0], 'timeDelay', 0, ...
         'channelPhase', [0 30], 'repeats', 12, 'averages', 1, 'isTracking', 0, ...
         'balancedSequence', 1};
    classic = runClass(env, 'AWGExpMwQuadrature', [q, {'useSequenceWalk', false}]);
    sigC = classic.signal; n = numel(classic.configs);
    doneC = classic.currIter == 1;                  % read now: the next object deletes this one
    walk = runClass(env, 'AWGExpMwQuadrature', q);
    assert(doneC && walk.currIter == 1, 'not every average completed');
    assert(n == 14 && isequal(walk.mCurrentXAxisParam.value, 1:n), 'x axis must be the 14 configurations');
    d = max(abs(walk.signal(:, :, 1) - sigC(:, :, 1)), [], 'all');
    assert(d < 1e-12, 'quadrature: walk differs from classic by %g', d);
end

function walkMatchesClassic(env, className, settings)
    % Walk data must equal classic data point by point, every average.
    classic = runClass(env, className, [settings, {'useSequenceWalk', false}]);
    sigC = classic.signal;
    doneC = classic.currIter == classic.averages;   % read now: the next object deletes this one
    walk = runClass(env, className, settings);
    assert(doneC && walk.currIter == walk.averages, 'not every average completed (walk %d)', walk.currIter);
    for a = 1:walk.currIter
        d = max(abs(walk.signal(:, :, a) - sigC(:, :, a)), [], 'all');
        assert(d < 1e-12, '%s average %d: walk differs from classic by %g', className, a, d);
    end
    N = walk.getTotalNumberOfParams();
    assert(numel(unique(round(sigC(1, :, 1), 9))) > N / 2, 'the points must read differently');
    assert(walk.walkStats.retries == 0, 'no retries expected');
end

function esr = esrSettings(extra)
    esr = [{'frequency', 2860:2:2880, 'repeats', 4, 'averages', 2, 'amplitude', -16, ...
            'isTracking', 0, 'shouldAutosave', false}, extra];
end

function esrWalkMatchesClassic(env)
    walkMatchesClassic(env, 'AWGExpESR', esrSettings({}));
end

function esrPaddingFollowsTheGap(env)
    % mwPadding (5 us) ends at least 2 us before the reference window, never under 1 us,
    % and the burst on the AWG is detectionDuration + that, in whole segments.
    for gw = [0 1; 4 2; 10 5; 20 5]'
        e = runClass(env, 'AWGExpESR', esrSettings({'averages', 1, 'delayBetweenDetections', gw(1)}));
        assert(e.mwPaddingUsed == gw(2), 'gap %g: padding %g, expected %g', gw(1), e.mwPaddingUsed, gw(2));
        s = env.model.sequenceSteps(env.model.assigned{1});
        burst = s.rcount(2) * env.model.waveformData(s.wav{2}).stats.samples / e.AWG.SampleRate;
        want = e.detectionDuration + gw(2);
        assert(abs(burst - want) < 0.3, 'gap %g: burst %.3f us, expected %.3f', gw(1), burst, want);
    end
end

function esrCacheFollowsTheGap(env)
    b = runClass(env, 'AWGExpESR', esrSettings({'averages', 1}));
    assert(strcmp(b.awgLoadSource, 'upload'), 'first run must upload');
    evalc('b.restart;');
    assert(strcmp(b.awgLoadSource, 'cache'), 'second run must hit the cache');
    b.delayBetweenDetections = 10;      % padding 1 -> 5 us: a different burst
    evalc('b.restart;');
    assert(strcmp(b.awgLoadSource, 'upload'), 'a new gap must reload');
end

function pulsedWalkMatchesClassic(env)
    walkMatchesClassic(env, 'AWGExpESRPulsed', {'frequency', 2752:1:2772, 'repeats', 4, ...
        'averages', 2, 'amplitude', -44, 'mwPulseDuration', 0.572, 'isTracking', 0, ...
        'shouldAutosave', false});
end

function pulsedSequencePlotDraws(env)
    p = runClass(env, 'AWGExpESRPulsed', {'frequency', 2752:1:2772, 'repeats', 2, ...
        'averages', 1, 'amplitude', -44, 'mwPulseDuration', 0.572, 'isTracking', 0, ...
        'shouldAutosave', false});
    fig = figure('Visible', 'off');
    cleanup = onCleanup(@() close(fig)); %#ok<NASGU>     % closes the figure on exit
    evalc('p.plotPulsedSequence(fig);');
    assert(numel(findobj(fig, 'Type', 'axes')) == 5, 'the plot must draw its five panels');
end
