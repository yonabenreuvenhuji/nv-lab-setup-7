function out = labDriverCheck(awg)
%LABDRIVERCHECK Check the rebuilt AWG driver on the real instrument (lab PC, ~1.5 min).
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
%   5. SOURce1:JUMP:FORCe FIRST puts a parked sequencer back on block 1, so walk mode can
%      reset its position with one command instead of re-arming (~100-450 ms) before every
%      pass. SCSTep? reads 0 while waiting (manual p. 2-273), so the test uses blocks with a
%      ~0.3 s step: queried 50 ms after a trigger, SCSTep? names the step that trigger
%      started (2 = block 1, 4 = block 2). A control first checks that the pulse generator's
%      'trigger' pulses reach the AWG and that the query reads steps at all. Then the jump,
%      once with each jump timing (SLISt:SEQuence:EVENt:JTIMing END and IMMediate), checking
%      that after the jump the AWG waits (does not start block 1 on its own) and that the
%      next trigger plays block 1. The overhaul's jump mode (one jump per ESR point) gave
%      scrambled data and never set the jump timing; this checks the mechanism directly.
%   6. upload speed for a Ramsey-sized load (650 waveforms x 2400 samples)
% Prints PASS/FAIL per check; out has the numbers. Takes about 1.5 minutes.

    out = struct();
    if nargin < 1; awg = getObjByName(['TektronixAWG-' 'SN-NA']); end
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
    awg.stepQuerySupported = [];        % re-test: an earlier session may have given up on it
    out.jump = jumpCheck(awg, pg);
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

function r = jumpCheck(awg, pg)
    % Sequence: 1 short (waits) | 2 long | 3 short (waits) | 4 long | back to 1.
    awg.Stop();
    awg.ResetStoredData();
    awg.SampleRate = awg.MAX_SAMPLE_RATE;
    nLong = 240000;                                     % 15 us at 16 GS/s
    R = round(0.3 / (nLong / (awg.SampleRate * 1e6)));  % ~0.3 s per long step
    z = awg.AddWaveformByPoints(zeros(1, 2400));
    zl = awg.AddWaveformByPoints(zeros(1, nLong));
    s = awg.AddSequence([z zl z zl], [1 R 1 R], [1 0 1 0]);
    awg.LoadWaveform();
    awg.LoadSequence();
    awg.workChannels = 1;
    awg.assignSequence(s, 1);
    seq = sprintf('"%d"', s);
    r.defaultTiming = strtrim(awg.queryRaw(sprintf('slist:seq:event:jtiming? %s', seq), 10));
    fprintf('INFO  jump timing on a new sequence: %s\n', r.defaultTiming);

    % Control: trigger -> block 1 plays (2), wait, trigger -> block 2 plays (4), wait, trigger -> block 1 again
    awg.Stop(); awg.Run();
    [r.waitingStep, r.waitingReply] = awg.sequencerStep(1);
    fprintf('INFO  SCSTep? while armed: "%s"\n', r.waitingReply);
    c = zeros(1, 3);
    for k = 1:3
        c(k) = stepAfterTrigger(awg, pg);
        pause(0.4);
    end
    r.control = c;
    r.controlOk = isequal(c, [2 4 2]);
    say(r.controlOk, 'control: each trigger starts the next block, SCSTep? %s (expected [2 4 2])', mat2str(c));
    if ~r.controlOk
        fprintf(['      Without this the jump cannot be judged. [0 0 0]: triggers not reaching the AWG ' ...
                 'or SCSTep? reads 0 while playing too.\n']);
    end

    % The jump: park on block 2, jump FIRST, check it waits, then that a trigger plays block 1
    timings = {'END', 'IMMediate'};
    for t = 1:2
        awg.sendCommand(sprintf('slist:seq:event:jtiming %s, %s', seq, timings{t}));
        awg.Stop(); awg.Run();
        a1 = stepAfterTrigger(awg, pg); pause(0.4);     % block 1 played; now parked on block 2
        tj = tic;
        awg.sendCommand('source1:jump:force FIRST');
        awg.query('*OPC?');
        jumpMs = 1e3 * toc(tj);
        a2 = awg.sequencerStep(1);                      % 0: waiting; 2: started block 1 on its own
        st = awg.runState();
        pause(0.4);
        a3 = stepAfterTrigger(awg, pg); pause(0.4);     % 2: block 1 (jump worked); 4: still block 2
        err = awg.describeInstrumentErrors();
        ok = a1 == 2 && a2 == 0 && st == 1 && a3 == 2;
        r.(['steps' timings{t}(1:3)]) = [a1 a2 a3];
        r.(['ok' timings{t}(1:3)]) = ok;
        r.(['jumpMs' timings{t}(1:3)]) = jumpMs;
        say(ok, ['JUMP:FORCe FIRST, jump timing %s: %s (expected [2 0 2]), run state after jump %g, ' ...
                 'jump %.1f ms; %s'], timings{t}, mat2str([a1 a2 a3]), st, jumpMs, err);
    end
    awg.sendCommand(sprintf('slist:seq:event:jtiming %s, END', seq));
end

function step = stepAfterTrigger(awg, pg)
    % The step the AWG is playing 50 ms after one 1 us pulse on the pulse generator's
    % 'trigger' channel, sent the way the experiments send theirs.
    persistent S
    if isempty(S)
        S = Sequence;
        S.addEvent(1, 'trigger');
        S.addEvent(1, '');
    end
    pg.setSequence(S);
    pg.repeats = 1;
    pg.fixDelays = 0;
    pg.run;
    pause(0.05);
    step = awg.sequencerStep(1);
end

function say(ok, varargin)
    tags = {'FAIL', 'PASS'};
    fprintf('%s  %s\n', tags{1 + logical(ok)}, sprintf(varargin{:}));
end
