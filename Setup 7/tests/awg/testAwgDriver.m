function results = testAwgDriver()
%TESTAWGDRIVER Offline tests of the rebuilt Tektronix AWG driver, on its dummy.
%
%   matlab -batch "cd('<repo>/Setup 7/tests/awg'); testAwgDriver"
%
% Needs a fresh MATLAB (awgTestSetup builds the setup's objects). Prints one line per test
% and errors at the end if any failed.

    env = awgTestSetup();
    awg = env.awg; m = env.model;
    assert(isa(awg, 'FrequencyGeneratorTektronixAWGDummy'), 'expected the rebuilt dummy, got %s', class(awg));

    tests = {
        @construction
        @uploadArrivesIntact
        @gotoTargets
        @cacheInvalidation
        @armAndTrigger
        @ensureRunningOnlyWhenStopped
        @sequencerStepAndJump
        @sampleRate
        @appendIsLinear
        @instrumentErrorsWarn
        @disconnectKeepsSession
    };
    results = struct('name', {}, 'ok', {}, 'msg', {});
    for k = 1:numel(tests)
        name = func2str(tests{k});
        awg.Reset();
        try
            tests{k}(awg, m);
            results(end+1) = struct('name', name, 'ok', true, 'msg', ''); %#ok<AGROW>
            fprintf('PASS  %s\n', name);
        catch err
            results(end+1) = struct('name', name, 'ok', false, 'msg', err.message); %#ok<AGROW>
            fprintf('FAIL  %s: %s\n', name, err.message);
        end
    end
    nFail = sum(~[results.ok]);
    fprintf('\n%d of %d driver tests passed.\n', numel(results) - nFail, numel(results));
    if nFail > 0
        error('testAwgDriver: %d test(s) failed.', nFail);
    end
end

function construction(awg, m)
    assert(strcmp(m.mode, 'AWG'));
    assert(awg.SampleRate == awg.MAX_SAMPLE_RATE);
    assert(abs(m.sampleRateHz - 16e9) < 1);
    assert(isequal(m.outputOn, [true false]), 'Reset turns channel 1 on only');
    assert(isempty(awg.waveforms) && isempty(awg.sequences.waveforms));
end

function uploadArrivesIntact(awg, m)
    rng(3);
    w1 = 0.9 * (2*rand(1, 2400) - 1);
    w2 = 0.5 * sin(linspace(0, 40*pi, 4800));
    i1 = awg.AddWaveformByPoints(w1);
    i2 = awg.AddWaveformByPoints(w2, 16, 32);          % padding
    assert(i1 == 1 && i2 == 2);
    s1 = awg.AddSequence([1 2 1], [1 7 1], [1 0 0]);
    s2 = awg.AddSequence([2 1], [1 3], [1 0]);
    awg.LoadWaveform();
    awg.LoadSequence();
    assert(m.waveforms.Count == 2 && m.sequences.Count == 2);
    assert(isequal(m.waveformData('1').data, single(w1)), 'waveform 1 samples differ');
    assert(isequal(m.waveformData('2').data, single([zeros(1,16) w2 zeros(1,32)])), 'waveform 2 samples (with padding) differ');
    q = m.sequenceSteps(sprintf('%d', s1));
    assert(isequal(q.wav, {'1','2','1'}) && isequal(q.rcount, [1 7 1]) && isequal(q.trig, logical([1 0 0])));
    assert(isequal(q.goto, [0 0 1]), 'without targets the last step goes back to the first');
    q = m.sequenceSteps(sprintf('%d', s2));
    assert(isequal(q.wav, {'2','1'}) && isequal(q.rcount, [1 3]));
    assert(isempty(m.errorQueue), 'instrument errors: %s', strjoin(m.errorQueue, ' | '));
end

function gotoTargets(awg, m)
    awg.AddWaveformByPoints(zeros(1, 2400));
    awg.AddWaveformByPoints(0.5*ones(1, 2400));
    s = awg.AddSequence([1 2 1 2], [1 1 1 1], [1 0 1 0], 0, [0 0 0 1]);
    awg.LoadWaveform(); awg.LoadSequence();
    q = m.sequenceSteps(sprintf('%d', s));
    assert(isequal(q.goto, [0 0 0 1]));
end

function cacheInvalidation(awg, ~)
    awg.markLoaded('abc', struct('x', 1));
    assert(awg.isAlreadyLoaded('abc'));
    awg.AddWaveformByPoints(zeros(1, 2400));
    awg.LoadWaveform();
    assert(~awg.isAlreadyLoaded('abc'), 'LoadWaveform must clear the cache');
    awg.markLoaded('abc');
    awg.AddSequence(1, 1, 1);
    awg.LoadSequence();
    assert(~awg.isAlreadyLoaded('abc'), 'LoadSequence must clear the cache');
    awg.markLoaded('abc');
    awg.SampleRate = 12000;
    assert(~awg.isAlreadyLoaded('abc'), 'a sample-rate change must clear the cache');
    awg.markLoaded('abc');
    awg.SampleRate = 12000;
    assert(awg.isAlreadyLoaded('abc'), 'setting the same sample rate keeps the cache');
    awg.setValue('mode', 'FGEN');
    assert(~awg.isAlreadyLoaded('abc'), 'a mode change must clear the cache');
    awg.setValue('mode', 'AWG');
    awg.markLoaded('abc');
    awg.ResetStoredData();
    assert(~awg.isAlreadyLoaded('abc'), 'ResetStoredData must clear the cache');
end

function armAndTrigger(awg, m)
    z = awg.AddWaveformByPoints(zeros(1, 2400));
    a = awg.AddWaveformByPoints(0.5*ones(1, 2400));
    b = awg.AddWaveformByPoints(-0.5*ones(1, 4800));
    % two blocks: [z (trig), a x2] and [z (trig), b]
    s = awg.AddSequence([z a z b], [1 2 1 1], [1 0 1 0]);
    awg.LoadWaveform(); awg.LoadSequence();
    awg.workChannels = 1;
    awg.assignSequence(s, 1);
    assert(awg.runState() == 0, 'assigning stops playback');
    awg.Run();
    assert(awg.runState() == 1, 'armed = waiting for trigger');
    p = m.trigger();
    assert(p(1).nonzero == 2*2400, 'first trigger plays block 1');
    p = m.trigger();
    assert(p(1).nonzero == 4800, 'second trigger plays block 2');
    p = m.trigger();
    assert(p(1).nonzero == 2*2400, 'the sequence loops back to block 1');
end

function ensureRunningOnlyWhenStopped(awg, ~)
    awg.AddWaveformByPoints(zeros(1, 2400));
    s = awg.AddSequence(1, 1, 1);
    awg.LoadWaveform(); awg.LoadSequence();
    awg.assignSequence(s, 1);
    awg.Run();
    awg.resetCommandCount();
    awg.EnsureRunning();
    assert(awg.timing.runCalls == 0, 'armed: EnsureRunning must not re-arm');
    awg.Stop();
    awg.EnsureRunning();
    assert(awg.timing.runCalls == 1 && awg.runState() == 1, 'stopped: EnsureRunning must arm');
end

function sequencerStepAndJump(awg, m)
    % As measured on the lab's instrument: SCSTep? names the parked step (quoted), a new
    % sequence jumps IMMediately, JUMP:FORCe FIRST then returns a parked sequencer to step 1,
    % and with jump timing END the jump does not land while parked.
    z = awg.AddWaveformByPoints(zeros(1, 2400));
    s = awg.AddSequence([z z z z], [1 1 1 1], [1 0 1 0]);
    awg.LoadWaveform(); awg.LoadSequence();
    awg.assignSequence(s, 1); awg.Run();
    [step, reply] = awg.sequencerStep(1);
    assert(step == 1 && strcmp(reply, '"1"') && isequal(awg.stepQuerySupported, true), 'armed: parked on step 1');
    m.trigger();
    assert(awg.sequencerStep(1) == 3, 'after one trigger the sequencer waits at block 2 (step 3)');
    m.trigger();
    assert(awg.sequencerStep(1) == 1, 'and after two, back at step 1');
    m.trigger();
    seq = sprintf('"%d"', s);
    assert(strcmp(strtrim(awg.query(['slist:seq:event:jtiming? ' seq])), 'IMM'), 'new sequences jump immediately');
    awg.sendCommand('source1:jump:force FIRST');
    assert(awg.sequencerStep(1) == 1, 'JUMP:FORCe FIRST returns a parked sequencer to step 1');
    played = m.trigger();
    assert(played(1).startStep == 1 && awg.sequencerStep(1) == 3, 'and the next trigger plays block 1');
    awg.sendCommand(['slist:seq:event:jtiming ' seq ', END']);
    awg.sendCommand('source1:jump:force FIRST');
    assert(awg.sequencerStep(1) == 3, 'with jump timing END the jump does not land while parked');
    assert(isempty(m.errorQueue), 'no instrument errors');
end

function sampleRate(awg, ~)
    % Against the pre-rebuild search (1 Hz steps down from 16 GS/s, accept when the
    % durations are whole numbers of samples to 1e-10 us), for the durations the
    % experiments use.
    cases = {0.2, 0.2*2870/2870, round(0.2*2870)/2870, round(0.2*2766)/2766, ...
             round(0.2*2820.6)/2820.6, ceil(0.5*2820.6)/2820.6, [0.2 0.05], 1/2870*574};
    for k = 1:numel(cases)
        d = cases{k};
        awg.ChangeSampleRate(d);
        fNew = awg.SampleRate;
        x = d * fNew;
        assert(all(abs(x - round(x)) < 1e-4), 'durations %s are not whole samples at %.6f MHz', mat2str(d), fNew);
        fOld = oldSampleRate(d);
        assert(abs(fNew - fOld) < 1e-4, 'durations %s: %.6f MHz now, %.6f MHz before (%.1f Hz apart)', ...
               mat2str(d), fNew, fOld, 1e6*abs(fNew - fOld));
    end
end

function f = oldSampleRate(d)
    % The pre-rebuild ChangeSampleRate, verbatim (minus the property write).
    MAX_ERROR = 1e-10;
    f = 16e3;
    while sum(mod(d, 1/f)) > MAX_ERROR
        f = f - 1e-6;
        if f < 8e3; error('AWG sample rate not found'); end
    end
    f = round(f, 6);
end

function appendIsLinear(awg, ~)
    % 650 waveforms (a Ramsey load). The pre-rebuild driver re-checked every stored
    % waveform on every append: ~5 s here. Linear: well under a second.
    w = 0.5 * ones(1, 2400);
    t0 = tic;
    for k = 1:650
        awg.AddWaveformByPoints(w);
    end
    el = toc(t0);
    assert(numel(awg.waveforms) == 650);
    assert(el < 1, '650 appends took %.2f s', el);
    fprintf('      650 appends: %.0f ms\n', 1e3*el);
end

function instrumentErrorsWarn(awg, ~)
    lastwarn('');
    awg.sendCommand('NOT:A:COMMAND');
    txt = awg.describeInstrumentErrors();
    assert(contains(txt, '-113'), 'the error queue should report -113, got: %s', txt);
    assert(contains(awg.describeInstrumentErrors(), 'empty'), 'reading drains the queue');
end

function disconnectKeepsSession(awg, m)
    awg.keepOn = false;
    awg.workChannels = [1 2];
    awg.disconnect();
    assert(isequal(m.outputOn, [false false]), 'keepOn = false: outputs off');
    n = m.commandCount;
    awg.sendCommand('*OPC?'); m.flush();
    assert(m.commandCount == n + 1, 'the session is still usable after disconnect');
    awg.keepOn = true;
    awg.workChannels = [1 2];
    awg.disconnect();
    assert(isequal(m.outputOn, [true true]), 'keepOn = true: outputs untouched');
end
