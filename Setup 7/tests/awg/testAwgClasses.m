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
        @ramseyWalkMatchesClassic
        @ramseySingleMeasurement
        @ramseyPhaseWalkMatchesClassic
        @ramseyPhaseMatchesRamsey
        @echoWalkMatchesClassic
        @xy8WalkMatchesClassic
        @echoSnapIsIdempotent
        @echoVirtualAcWalkMatchesClassic
        @echoVirtualAcMatchesEcho
        @t1HalvesStayInPlace
        @t1RefusesWalk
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

function restore = lengthResponse(env)
    % Ramsey's and Echo's pulses are the same at every tau, so the default response (MW-on
    % time, zero crossings) would read every point alike. This one also depends on how long
    % the block played, which tau sets.
    old = env.spcm.responseFcn;
    env.spcm.responseFcn = @lengthDependent;
    restore = onCleanup(@() setResponse(env.spcm, old));
end

function setResponse(detector, f)
    detector.responseFcn = f;
end

function v = lengthDependent(played, w)
    v = 0.05;
    if w == 1 && ~isempty(played) && played(1).samples > 0
        x = played(1).samples * 1e-3 + played(1).nonzero * 1e-3 + played(1).zeroCrossings * 1e-2;
        v = 0.05 * (1 - 0.1 * (0.5 + 0.5 * sin(x)));
    end
end

function s = coherenceSettings(extra)
    % As the run script's Ramsey and Echo cells, few repeats
    s = [{'nChannels', 2, 'amplitude', -16 + [0 0], 'timeDelay', 0, 'repeats', 4, 'averages', 2, ...
          'balancedSequence', 1, 'constantTime', 1, 'smallDelay', 0.5, 'isTracking', 0, ...
          'shouldAutosave', false, 'laserInitializationDuration', 16, 'frequency', 2820.6, ...
          'halfPiTime', 0.0539/2}, extra];
end

function ramseyWalkMatchesClassic(env)
    r = lengthResponse(env); %#ok<NASGU>
    walkMatchesClassic(env, 'AWGExpRamsey', coherenceSettings({'tau', round(0.005 : 0.031 : 1, 4)}));
end

function ramseySingleMeasurement(env)
    % One half, one trigger per repeat (with two the blocks and repeats drift apart)
    r = lengthResponse(env); %#ok<NASGU>
    s = coherenceSettings({'tau', round(0.005 : 0.031 : 1, 4), 'doubleMeasurement', false});
    walkMatchesClassic(env, 'AWGExpRamsey', s);
    e = getObjByName(AWGExpRamsey.NAME);
    assert(size(e.signal, 1) == 2 && isempty(e.signalParam2.value), 'one half: two windows, no |0> trace');
end

function ramseyPhaseWalkMatchesClassic(env)
    % The phases differ only in the second pulse's phase, which no length or count shows, so
    % each waveform reads its own value
    old = env.spcm.responseFcn;
    env.spcm.responseFcn = @waveformDependent;
    r = onCleanup(@() setResponse(env.spcm, old)); %#ok<NASGU>
    walkMatchesClassic(env, 'AWGExpRamseyPhase', coherenceSettings({'tau', 0.46, 'phases', 0:30:330}));
end

function v = waveformDependent(played, w)
    v = 0.05;
    if w == 1 && ~isempty(played) && ~isempty(played(1).steps)
        v = 0.05 * (1 - 0.001 * mod(str2double(played(1).steps(1).wav), 97));
    end
end

function ramseyPhaseMatchesRamsey(env)
    % The copy of AWGExpRamsey is faithful: at 0 and 180 deg it uploads Ramsey's waveforms for
    % the same tau (|1> and |0> halves), and plays the same repeat, which repeatUs reports
    s = coherenceSettings({'repeats', 2, 'averages', 1});
    ram = runClass(env, 'AWGExpRamsey', [s, {'tau', [0.2 0.46]}]);
    R = waveSignatures(env, ram.awgPlan, 2);                % tau = 0.46
    durR = env.pg.sequenceDuration();
    ph = runClass(env, 'AWGExpRamseyPhase', [s, {'tau', 0.46, 'phases', [0 180]}]);
    P0 = waveSignatures(env, ph.awgPlan, 1);
    P180 = waveSignatures(env, ph.awgPlan, 2);
    same = @(a, b) max(abs(a - b) ./ max(abs(b), 1)) < 1e-9;
    for c = 1:size(R, 1)
        assert(same(P0{c, 1}, R{c, 1}) && same(P0{c, 2}, R{c, 2}), 'output %d: 0 deg must be Ramsey''s waveforms', c);
        assert(same(P180{c, 1}, R{c, 2}), 'output %d: 180 deg must be Ramsey''s |0> waveform', c);
    end
    assert(abs(env.pg.sequenceDuration() - durR) < 1e-9, 'the repeat must be Ramsey''s');
    assert(abs(ph.repeatUs - durR) < 1e-9, 'repeatUs %.4f us, the pulse generator plays %.4f us', ph.repeatUs, durR);
end

function S = waveSignatures(env, plan, i)
    % Per output, the signatures of point i's waveforms: {signal half, second half}
    S = cell(size(plan.signal, 1), 2);
    for c = 1:size(plan.signal, 1)
        S{c, 1} = env.model.waveformData(sprintf('%d', plan.signal(c, i))).stats.signature;
        S{c, 2} = env.model.waveformData(sprintf('%d', plan.second(c, i))).stats.signature;
    end
end

function echoWalkMatchesClassic(env)
    r = lengthResponse(env); %#ok<NASGU>
    walkMatchesClassic(env, 'AWGExpEcho', coherenceSettings({'piTime', 0.0539, 'cycles', 1, ...
        'pulsePhase', 'Y', 'tau', 1:2:30}));
end

function xy8WalkMatchesClassic(env)
    r = lengthResponse(env); %#ok<NASGU>
    walkMatchesClassic(env, 'AWGExpEcho', coherenceSettings({'piTime', 0.0539, 'cycles', 8, ...
        'pulsePhase', 'XYXYYXYX', 'tau', unique(round(linspace(1, 4, 25), 3))}));
    e = getObjByName(AWGExpEcho.NAME);
    base = env.model.waveformData(sprintf('%d', e.awgPlan.zero)).stats.samples / e.AWG.SampleRate;
    assert(isequal(e.awgPlan.nZero, round(e.tau / base) - 1), 'zero steps must be tau/base - 1, rounded');
    s = env.model.sequenceSteps(env.model.assigned{1});
    stepsPerBlock = numel(s.wav) / (numel(e.tau) + e.walkWarmupTriggers);
    assert(stepsPerBlock == 38, 'XY8 block: %g steps, expected 38 (two zero steps merged between pi pulses)', stepsPerBlock);
end

function echoSnapIsIdempotent(env)
    % A run snaps tau and halfPiTime; a rebuild from the snapped values (cache miss, e.g. after
    % another experiment) must keep them, and the cache must restore them on a hit
    s = coherenceSettings({'piTime', 0.0539, 'cycles', 8, 'pulsePhase', 'XYXYYXYX', 'averages', 1, ...
        'tau', unique(round(linspace(1, 4, 25), 3))});
    e = runClass(env, 'AWGExpEcho', s);
    snapped = e.tau; h = e.halfPiTime; n = e.awgPlan.nZero;
    assert(~isequal(snapped, unique(round(linspace(1, 4, 25), 3))), 'the taus should have been snapped');
    evalc('e.restart;');
    assert(strcmp(e.awgLoadSource, 'cache') && isequal(e.tau, snapped), 'a restart must hit the cache and keep the taus');
    env.awg.invalidateLoaded();
    evalc('e.restart;');
    assert(strcmp(e.awgLoadSource, 'upload'), 'must rebuild after invalidating the cache');
    assert(isequal(e.tau, snapped) && e.halfPiTime == h && isequal(e.awgPlan.nZero, n), ...
        'rebuilding from the snapped values moved them');
end

function echoVirtualAcWalkMatchesClassic(env)
    % The points differ only in the pi pulses' phases: each point reads the waveforms it played.
    % Then tau is snapped by under one MW period per zero step, and a rebuild keeps it
    old = env.spcm.responseFcn;
    env.spcm.responseFcn = @stepsDependent;
    r = onCleanup(@() setResponse(env.spcm, old)); %#ok<NASGU>
    s = coherenceSettings({'piTime', 0.0539, 'cycles', 8, 'pulsePhase', 'XYXYYXYX', 'tau', 4.37, ...
        'acAmplitudes', -0.6:0.1:0.6});
    walkMatchesClassic(env, 'AWGExpEchoVirtualAC', s);
    e = getObjByName(AWGExpEchoVirtualAC.NAME);
    snapped = e.tau;
    assert(snapped >= 4.37 && snapped - 4.37 < (e.awgPlan.nZero + 1) / e.frequency, 'tau snapped to %.6f us', snapped);
    env.awg.invalidateLoaded();
    evalc('e.restart;');
    assert(strcmp(e.awgLoadSource, 'upload') && e.tau == snapped, 'rebuilding from the snapped tau moved it');
end

function v = stepsDependent(played, w)
    v = 0.05;
    if w == 1 && ~isempty(played) && ~isempty(played(1).steps)
        n = str2double({played(1).steps.wav});
        v = 0.05 * (1 - 0.001 * mod(sum(n .* (1:numel(n))), 97));
    end
end

function echoVirtualAcMatchesEcho(env)
    % At B = 0 it uploads AWGExpEcho's waveforms for the same tau, and plays AWGExpEcho's repeat
    % but for the gate (AWGExpEcho cannot run one tau: its top axis refuses a scalar, so it
    % runs two, and its gate is the longer one's); at B = 0.4 uT each pi pulse's and the last
    % pi/2's carrier, read back from the upload, is shifted by -Phi_k (virtualPhases;
    % testVirtualAc checks those against the physics)
    s = coherenceSettings({'repeats', 2, 'averages', 1, 'piTime', 0.0539, 'cycles', 8, ...
        'pulsePhase', 'XYXYYXYX'});
    tau0 = 10 * 1411 / 2820.6;                  % 10 of AWGExpEcho's 0.5 us steps at 2820.6 MHz
    ec = runClass(env, 'AWGExpEcho', [s, {'tau', [tau0, 2*tau0]}]);
    E = ec.awgPlan; tauE = ec.tau;
    sig = @(idx) env.model.waveformData(sprintf('%d', idx)).stats.signature;
    sigE = cell(size(E.pi, 1), 1);
    for c = 1:size(E.pi, 1)
        sigE{c} = arrayfun(@(i) {sig(i)}, [E.first(c), E.zero, E.pi(c, :), E.last(c), E.lastRef(c)]);
    end
    durE = env.pg.sequenceDuration();
    v = runClass(env, 'AWGExpEchoVirtualAC', [s, {'tau', tau0, 'acAmplitudes', [0 0.4], ...
        'acFrequency', 7, 'acPhase', 30}]);
    V = v.awgPlan;
    assert(abs(v.tau - tauE(1)) < 1e-12 && V.nZero == E.nZero(1), 'tau %.6f us, AWGExpEcho''s %.6f', v.tau, tauE(1));
    same = @(a, b) max(abs(a - b) ./ max(abs(b), 1)) < 1e-9;
    for c = 1:size(V.pi, 1)
        sigV = arrayfun(@(i) {sig(i)}, [V.first(c), V.zero, V.pi(c, :, 1), V.last(c, 1), V.lastRef(c, 1)]);
        assert(all(cellfun(same, sigV, sigE{c})), 'output %d: B = 0 must upload AWGExpEcho''s waveforms', c);
    end
    gate = @(t) ceil((2*t*8 + 2*v.halfPiTime) * 1e3 - 1e-6) / 1e3;
    durV = env.pg.sequenceDuration();
    assert(abs(durE - durV - 4 * (gate(tauE(2)) - gate(v.tau))) < 1e-9 && abs(v.repeatUs - durV) < 1e-9, ...
        'the repeat must be AWGExpEcho''s with its own gate (4 per repeat), and repeatUs what it plays');

    [PhiPi, PhiLast] = AWGExpEchoVirtualAC.virtualPhases(v.tau, 8, 0.4, 0.007, deg2rad(30));
    carrier = @(idx) carrierPhase(env, idx, v.AWG.SampleRate, v.frequency);
    for c = 1:size(V.pi, 1)
        d = [arrayfun(carrier, V.pi(c, :, 2)) - arrayfun(carrier, V.pi(c, :, 1)), ...
             carrier(V.last(c, 2)) - carrier(V.last(c, 1))];
        err = angle(exp(1i * (d + [PhiPi, PhiLast])));
        assert(max(abs(err)) < 1e-4, 'output %d: the carriers are off -Phi by up to %.2g rad', c, max(abs(err)));
    end
end

function a = carrierPhase(env, idx, sampleRate, f0)
    % alpha of A cos(w t + alpha) over a waveform's nonzero samples (least squares: exact for
    % any number of periods)
    x = double(env.model.waveformData(sprintf('%d', idx)).data(:));
    t = (0:numel(x) - 1)' / sampleRate;
    on = x ~= 0;
    c = [cos(2*pi*f0*t(on)), sin(2*pi*f0*t(on))] \ x(on);
    a = atan2(-c(2), c(1));
end

function s = t1Settings(extra)
    s = [{'nChannels', 2, 'amplitude', -16 + [0 0], 'isTracking', 0, 'AWGorSRSswitch', 0, ...
          'lastDelay', 1, 'repeats', 3, 'averages', 1, 'shouldAutosave', false, ...
          'tau', unique(round(logspace(log10(100), log10(6000), 12))), ...
          'detectionDuration', 0.5, 'referenceDetectionDuration', 0.5}, extra];
end

function t1HalvesStayInPlace(env)
    % The first half has no pulse, the second the pi pulse, at every point. (Before the
    % lead-in each pg.run fired one extra trigger and every other point had them swapped.)
    t = runClass(env, 'AWGExpT1', t1Settings({}));
    sig = t.signal(:, :, 1);
    assert(numel(unique(round(sig(1, :), 9))) == 1 && numel(unique(round(sig(3, :), 9))) == 1, ...
        'each half must read the same at every point: halves swapped on some');
    assert(abs(sig(1, 1) - 0.0475) < 1e-9 && abs(sig(3, 1) - 0.0475) > 1e-4, ...
        'the first half must be the one without the pulse');
    assert(env.spcm.lastTriggerEdges == 2 * t.repeats, 'one trigger per half, none extra');
end

function t1RefusesWalk(env)
    try
        runClass(env, 'AWGExpT1', t1Settings({'useSequenceWalk', true}));
        refused = false;
    catch err
        refused = contains(err.message, 'cannot run in walk mode');
    end
    assert(refused, 'T1 in walk mode must be refused');
end
