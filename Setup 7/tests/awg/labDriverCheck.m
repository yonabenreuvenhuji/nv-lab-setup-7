function out = labDriverCheck()
%LABDRIVERCHECK Check the rebuilt AWG driver on the real instrument (lab PC, ~1 min).
%
%   [jsonLocation, h, awg] = setup7Session;     % or just: main
%   out = labDriverCheck;
%
% EMITS NO MICROWAVE: every waveform it uploads is all zeros, and the MW switches are never
% opened. It does replace what is on the AWG, so the next experiment reloads (the load
% cache is cleared by the upload).
%
% Checks, in order:
%   1. the driver is the rebuilt one and the session is open
%   2. an upload arrives (WLISt:SIZE?, SLISt:SIZE?) with an empty error queue
%   3. Run arms (run state 1 = waiting for trigger) and how long an arm takes
%   4. EnsureRunning does not re-arm an armed instrument
%   5. SOURce1:SCSTep? exists and follows the trigger: pulses on the pulse generator's
%      'trigger' channel must move it 1 -> 3 -> 1 on a two-block sequence. This decides
%      whether walk mode can check its position instead of re-arming before every pass.
%   6. upload speed for a Ramsey-sized load (650 waveforms x 2400 samples)
% Prints PASS/FAIL per check; out has the numbers.

    out = struct();
    awg = getObjByName(['TektronixAWG-' 'SN-NA']);
    if isempty(awg)
        fgs = FrequencyGenerator.getFG();
        awg = fgs{cellfun(@(f) contains(f.name, 'TektronixAWG'), fgs)};
    end
    pg = getObjByName(PulseGenerator.NAME);

    % 1
    say(isa(awg, 'FrequencyGeneratorTektronixAWGBase'), 'driver class: %s', class(awg));
    awg.resetCommandCount();

    % 2: two blocks of zeros, each waiting for a trigger: [z (trig), z x3] [z (trig), z]
    awg.ResetStoredData();
    awg.SampleRate = awg.MAX_SAMPLE_RATE;
    z1 = awg.AddWaveformByPoints(zeros(1, 2400));
    z2 = awg.AddWaveformByPoints(zeros(1, 4800));
    s = awg.AddSequence([z1 z2 z1 z2], [1 3 1 1], [1 0 1 0]);
    tUp = tic;
    awg.LoadWaveform();
    awg.LoadSequence();
    out.smallUploadSeconds = toc(tUp);
    nW = str2double(awg.queryRaw('WLISt:SIZE?', 10));
    nS = str2double(awg.queryRaw('SLISt:SIZE?', 10));
    err = awg.describeInstrumentErrors();
    say(nW == 2 && nS == 1, 'upload: %d waveforms, %d sequence on the instrument (expected 2, 1)', nW, nS);
    say(contains(err, 'empty'), 'error queue after upload: %s', err);

    % 3
    awg.workChannels = 1;
    awg.assignSequence(s, 1);
    armTimes = zeros(1, 5);
    for k = 1:5
        awg.Stop();
        t = tic; awg.Run(); armTimes(k) = toc(t);
    end
    out.armSeconds = armTimes;
    st = awg.runState();
    say(st == 1, 'armed: run state %g (1 = waiting for trigger); arm %.0f ms median (%s)', ...
        st, 1e3*median(armTimes), mat2str(round(1e3*armTimes)));

    % 4
    n0 = awg.timing.runCalls;
    t = tic; awg.EnsureRunning(); out.ensureSeconds = toc(t);
    say(awg.timing.runCalls == n0, 'EnsureRunning on an armed AWG: no re-arm (%.1f ms)', 1e3*out.ensureSeconds);

    % 5
    t = tic; s0 = awg.sequencerStep(1); out.stepQuerySeconds = toc(t);
    out.stepQuerySupported = awg.stepQuerySupported;
    if ~awg.stepQuerySupported
        say(false, 'SOURce1:SCSTep? not answered: walk mode keeps re-arming before every pass');
    else
        steps = s0;
        for k = 1:2
            pg.On('trigger'); pause(0.005); pg.Off('trigger'); pause(0.02);
            steps(end+1) = awg.sequencerStep(1); %#ok<AGROW>
        end
        out.stepsSeen = steps;
        say(isequal(steps, [1 3 1]), 'SCSTep? follows the trigger: %s (expected [1 3 1]); query %.1f ms', ...
            mat2str(steps), 1e3*out.stepQuerySeconds);
    end
    awg.Stop();

    % 6
    awg.ResetStoredData();
    awg.progressStyle = 'quiet';
    for k = 1:650; awg.AddWaveformByPoints(zeros(1, 2400)); end
    awg.progressStyle = 'inplace';
    t = tic; awg.LoadWaveform(); out.ramseySizedUploadSeconds = toc(t);
    fprintf('INFO  650 x 2400-sample upload: %.1f s (%.1f MB)\n', out.ramseySizedUploadSeconds, 650*2400*4/2^20);
    awg.ResetStoredData();
    out.commands = awg.commandCount;
    fprintf('\nDone. The AWG holds no experiment now; the next run reloads.\n');
end

function say(ok, varargin)
    tags = {'FAIL', 'PASS'};
    fprintf('%s  %s\n', tags{1 + logical(ok)}, sprintf(varargin{:}));
end
