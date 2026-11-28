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
%   5. Sequencer position and forced jumps, on two blocks that each start with a step waiting
%      for a trigger and then hold a ~0.3 s step. Triggers are 1 us pulses on the pulse
%      generator's 'trigger' channel. Steps are read only once the AWG is parked, which is
%      unambiguous whatever SCSTep? reports while a block plays.
%        control  SCSTep? names the parked step, trigger by trigger ([1 3 1 3]): the walk
%                 engine's per-pass position check rests on this
%        timeline what SCSTep? reads during the 0.6 s after a trigger: whether it names the
%                 playing step, and how soon a trigger shows
%        jump     SOURce1:JUMP:FORCe FIRST with jump timing IMMediate: when it lands (SCSTep?
%                 polled), when *OPC? reports it done, that the AWG then waits for its trigger,
%                 and that the next trigger plays block 1. The same jump on a sequence of short
%                 steps only, and once with jump timing END (which did not land in run 2).
%      Jump times decide whether a rebuilt jump mode could pay: the second lab run measured
%      ~0.6 s per jump (to *OPC?), against ~0.1 s for stop + Run.
%   6. upload speed for a Ramsey-sized load (650 waveforms x 2400 samples)
% Prints PASS/FAIL per check (INFO for measurements); out has the numbers.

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
    out.position = positionCheck(awg, pg);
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

function r = positionCheck(awg, pg)
    % Sequence "long":  1 short (waits) | 2 ~0.3 s | 3 short (waits) | 4 ~0.3 s | back to 1.
    % Sequence "short": the same with short steps only (jump time without a long waveform).
    awg.Stop();
    awg.ResetStoredData();
    awg.SampleRate = awg.MAX_SAMPLE_RATE;
    nLong = 240000;                                     % 15 us at 16 GS/s
    R = round(0.3 / (nLong / (awg.SampleRate * 1e6)));  % ~0.3 s per long step
    z = awg.AddWaveformByPoints(zeros(1, 2400));
    zl = awg.AddWaveformByPoints(zeros(1, nLong));
    sLong = awg.AddSequence([z zl z zl], [1 R 1 R], [1 0 1 0]);
    sShort = awg.AddSequence([z z z z], [1 1 1 1], [1 0 1 0]);
    awg.LoadWaveform();
    awg.LoadSequence();
    awg.workChannels = 1;
    seqL = sprintf('"%d"', sLong);
    r.idn = strtrim(awg.queryRaw('*IDN?', 10));
    fprintf('INFO  instrument: %s\n', r.idn);
    t = tic; awg.query('*OPC?'); r.opcIdleMs = 1e3 * toc(t);
    r.defaultTiming = strtrim(awg.queryRaw(['slist:seq:event:jtiming? ' seqL], 10));
    fprintf('INFO  *OPC? on an idle instrument: %.0f ms; jump timing of a new sequence: %s\n', ...
        r.opcIdleMs, r.defaultTiming);

    % Control: the parked step, trigger by trigger
    awg.assignSequence(sLong, 1);
    awg.Stop(); awg.Run();
    p = zeros(1, 4);
    [p(1), raw] = awg.sequencerStep(1);
    for k = 2:4
        pulseTrigger(pg); pause(0.45);
        p(k) = awg.sequencerStep(1);
    end
    r.parked = p;
    r.controlOk = isequal(p, [1 3 1 3]);
    say(r.controlOk, 'control: SCSTep? names the parked step, trigger by trigger: %s (expected [1 3 1 3]; raw reply %s)', ...
        mat2str(p), raw);

    % Timeline: what SCSTep? reads during the 0.6 s after a trigger
    awg.Stop(); awg.Run();
    pulseTrigger(pg);
    [tt, ss] = sampleSteps(awg, 0.6);
    r.timeline = struct('ms', tt, 'step', ss);
    fprintf('INFO  SCSTep? after a trigger (block 1 holds a 0.3 s step): %s\n', describeRuns(tt, ss));
    fprintf('      1 until ~300 ms, then 3: it names the block''s waiting step even while playing. A 2: it names the playing step.\n');

    % Jump, timing IMMediate, parked on block 2 (the timeline left it there)
    awg.sendCommand(sprintf('slist:seq:event:jtiming %s, IMMediate', seqL));
    [r.jumpLandMs, r.jumpOpcMs] = timedJump(awg);
    st = awg.runState();
    pause(0.45);
    still = awg.sequencerStep(1);           % 1: waited for its trigger; 3: started block 1 by itself
    pulseTrigger(pg); pause(0.45);
    after = awg.sequencerStep(1);           % 3: that trigger played block 1
    r.jumpSteps = [still after];
    r.jumpOk = isfinite(r.jumpLandMs) && st == 1 && still == 1 && after == 3;
    say(r.jumpOk, ['JUMP:FORCe FIRST (jump timing IMM): lands after %.0f ms, *OPC? after %.0f ms; then ' ...
        'waits (run state %g, step %g; expected 1, 1) and the next trigger plays block 1 (step %g, expected 3)'], ...
        r.jumpLandMs, r.jumpOpcMs, st, still, after);

    % The same jump on a sequence of short steps only
    awg.assignSequence(sShort, 1);
    awg.Stop(); awg.Run();
    pulseTrigger(pg); pause(0.05);          % short blocks: parked on step 3 at once
    pre = awg.sequencerStep(1);
    [r.shortLandMs, r.shortOpcMs] = timedJump(awg);
    fprintf('INFO  same jump, short steps only: parked on %g, lands after %.0f ms, *OPC? after %.0f ms\n', ...
        pre, r.shortLandMs, r.shortOpcMs);

    % Jump timing END, parked on block 2
    awg.assignSequence(sLong, 1);
    awg.Stop(); awg.Run();
    awg.sendCommand(sprintf('slist:seq:event:jtiming %s, END', seqL));
    pulseTrigger(pg); pause(0.45);
    awg.sendCommand('source1:jump:force FIRST');
    awg.query('*OPC?');
    pause(0.2);
    r.endStep = awg.sequencerStep(1);
    fprintf('INFO  jump timing END, parked on block 2: SCSTep? after the jump %g (3 = it did not land, as in run 2)\n', ...
        r.endStep);
    fprintf('INFO  error queue: %s\n', awg.describeInstrumentErrors());
end

function [landMs, opcMs] = timedJump(awg)
    % Jump to step 1; poll SCSTep? until it reads 1 (when the jump lands, or when the
    % instrument answers again if it holds queries until the jump is done), then *OPC?.
    t = tic;
    awg.sendCommand('source1:jump:force FIRST');
    landMs = NaN;
    while toc(t) < 3
        if awg.sequencerStep(1) == 1
            landMs = 1e3 * toc(t);
            break
        end
    end
    awg.query('*OPC?');
    opcMs = 1e3 * toc(t);
end

function [ms, steps] = sampleSteps(awg, seconds)
    ms = []; steps = [];
    t = tic;
    while toc(t) < seconds
        s = awg.sequencerStep(1);
        ms(end+1) = 1e3 * toc(t); %#ok<AGROW>
        steps(end+1) = s; %#ok<AGROW>
    end
end

function txt = describeRuns(ms, steps)
    % '1 (12-290 ms), 3 (302-600 ms)'
    parts = {};
    k = 1;
    while k <= numel(steps)
        j = k;
        while j < numel(steps) && isequaln(steps(j+1), steps(k)); j = j + 1; end
        parts{end+1} = sprintf('%g (%.0f-%.0f ms)', steps(k), ms(k), ms(j)); %#ok<AGROW>
        k = j + 1;
    end
    txt = strjoin(parts, ', ');
end

function pulseTrigger(pg)
    % One 1 us pulse on the pulse generator's 'trigger' channel, sent the way the
    % experiments send theirs.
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
end

function say(ok, varargin)
    tags = {'FAIL', 'PASS'};
    fprintf('%s  %s\n', tags{1 + logical(ok)}, sprintf(varargin{:}));
end
