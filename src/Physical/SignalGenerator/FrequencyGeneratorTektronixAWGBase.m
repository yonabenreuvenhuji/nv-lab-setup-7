classdef (Abstract) FrequencyGeneratorTektronixAWGBase < FrequencyGenerator
    %FREQUENCYGENERATORTEKTRONIXAWGBASE Tektronix AWG70002A (two channels): everything but the I/O.
    %
    % FrequencyGeneratorTektronixAWG talks to the instrument over VISA;
    % FrequencyGeneratorTektronixAWGDummy talks to an in-memory model (AwgScpiModel). Both
    % only supply the protected io* methods; all behaviour lives here.
    %
    % AWG MODE (what the experiments use)
    %   Build in MATLAB:  AddWaveformByFunction / AddWaveformByPoints, AddSequence
    %   Upload:           LoadWaveform, LoadSequence (each replaces everything on the instrument)
    %   Play:             assignSequence (stops playback), Run (arms; waits for the run state)
    %   A sequence is a list of steps: waveform, repeat count, whether it waits for a trigger,
    %   and an optional goto target. Without targets the last step goes back to the first.
    %   A sequence of blocks that each start with a trigger wait therefore plays one block
    %   per trigger and loops forever: walk mode.
    %
    % FGEN MODE (the level-4 calibrations): setValue('mode', 'FGEN') and FGEN:* commands.
    %
    % LOAD CACHE: an experiment can stamp what it uploaded (markLoaded) and skip an identical
    % upload later (isAlreadyLoaded). Any upload, stored-data reset, sample-rate change or mode
    % change clears the stamp, so a stale hit cannot survive any of them.
    %
    % The VISA session stays open between runs; disconnect only switches the outputs off
    % (unless keepOn). A write that fails reopens the session once and retries.

    properties (Constant, Hidden)
        MODE_FG = 'FGEN'
        MODE_AWG = 'AWG'
        NEEDED_FIELDS = {'address', 'serialNumber', 'minFrequency', 'maxFrequency', 'minAmplitude', 'maxAmplitude', ...
                         'trigger1Channel', 'trigger1ChannelName', 'onDelay1', 'offDelay1'}
        OPTIONAL_FIELDS = {'trigger2Channel', 'trigger2ChannelName', 'onDelay2', 'offDelay2'}
        MAX_SAMPLE_RATE = 16e3          % MHz
        MIN_SAMPLE_RATE = 8e3           % MHz. Recommended, not physical
        MAX_VPP = 0.50                  % V. The output amplitude is fixed; power is set by scaling the samples
        TIME_CONVERT = 1e6              % MHz -> Hz
        MAX_REPEATS = 1e6               % per sequence step
        MIN_WAVEFORM_LENGTH = 2400      % samples
        MAX_SEQUENCE_STEPS = 16384      % per sequence
        MAX_BATCH_COMMANDS = 40         % commands joined with ';:' into one message
        TRIG_DURATION = 0.1             % us. Length of the pulse generator's trigger pulse
        IO_TIMEOUT = 100                % s. Read timeout of the session
        OPC_TIMEOUT = 2                 % s. Wait for pending commands before arming
        LOAD_SETTLE_TIMEOUT = 600       % s. Wait for the instrument to digest an upload
        RUN_TIMEOUT = 120               % s. Wait for the run state after arming
        STEP_QUERY_TIMEOUT = 2          % s. For SOURce:SCSTep?, which may not answer
        POLL_INTERVAL = 0.001           % s. Between status polls
        RSTATE_STOPPED = 0              % AWGControl:RSTate?: 0 stopped, 1 waiting for trigger, 2 running
    end

    properties (Access = protected)
        address
        mode                            % 'AWG' or 'FGEN'
    end

    properties
        MaxNormPowerAllowed             % per channel: sample scale for the requested power
        workChannels                    % outputs that are on
        SampleRate                      % MHz
    end

    properties (Dependent)
        waveforms                       % cell of sample vectors in [-1, 1]; waveform k is named "k" on the instrument
        sequences                       % struct of cells: waveforms, repeats, trigger, goto; sequence k is named "k"
        minWaveformDuration             % us
    end

    properties (SetAccess = private)
        loadedFingerprint = ''          % the stamp of what is on the instrument ('' = unknown)
        loadedCache = []                % whatever the experiment stored with the stamp
    end

    properties (Hidden)
        stepQuerySupported = []         % [] untested, true/false once SOURce:SCSTep? was tried; [] re-tests
        commandCount = 0                % commands sent since resetCommandCount
        timing = FrequencyGeneratorTektronixAWGBase.emptyTiming()
        progressStyle = 'inplace'       % 'inplace' | 'milestone' | 'quiet'
        prog = FrequencyGeneratorTektronixAWGBase.emptyProgress()
    end

    properties (Access = private)
        wfStore = {}
        seqStore = struct('waveforms', {{}}, 'repeats', {{}}, 'trigger', {{}}, 'goto', {{}})
    end

    %% The instrument I/O, supplied by the subclass
    methods (Abstract, Access = protected)
        ioOpen(obj)                         % open the session if it is not open
        tf = ioIsOpen(obj)
        ioClose(obj)
        ioWrite(obj, text)                  % one message, no reply expected
        ioWriteBinary(obj, prefix, data)    % prefix + IEEE 488.2 block of float32 samples
        reply = ioQuery(obj, text)          % write, then read one line
        reply = ioRead(obj)                 % read one line
        ioFlush(obj)                        % discard unread input
        ioSetTimeout(obj, seconds)
        seconds = ioGetTimeout(obj)
    end

    %% Construction and session
    methods (Access = protected)
        function obj = FrequencyGeneratorTektronixAWGBase(name, address, frequencyLimits, amplitudeLimits, triggersNames, channels, delays)
            obj@FrequencyGenerator(name, frequencyLimits, amplitudeLimits, 2);     % two outputs; keepOn false
            obj.address = address;
            obj.connect();
            obj.mode = upper(strtrim(obj.query('INST:MODE?')));
            obj.RegisterPgChannels(triggersNames, channels, delays);
            obj.Reset();
            obj.initialize();
        end

        function initialize(obj)
            % Read the FGEN settings and output states, then clear the waveform and sequence
            % lists, as at startup before SignalGenerator. FrequencyGenerator's initialize
            % writes each value it reads back to the instrument, which here would mean FGEN
            % commands and output switching at startup.
            for what = {'frequency', 'amplitude', 'enableOutput', 'phase'}
                obj.queryValue(what{1});
            end
            obj.ResetStoredData();
        end
    end

    methods
        function connect(obj)
            if ~obj.ioIsOpen()
                obj.ioOpen();
                obj.ioSetTimeout(obj.IO_TIMEOUT);
            end
        end

        function disconnect(obj)
            % End of an experiment. Switches the outputs off unless keepOn. The session
            % stays open for the next run.
            if obj.ioIsOpen() && ~obj.keepOn
                obj.setValue('enableOutput', '0', 1);
                obj.setValue('enableOutput', '0', 2);
            end
        end

        function delete(obj)
            try
                if obj.ioIsOpen(); obj.ioClose(); end
            catch
            end
        end

        function sendCommand(obj, command)
            % One message to the instrument. A failed write reopens the session and retries
            % once, so an instrument restarted between runs does not need a new object.
            obj.connect();
            try
                obj.ioWrite(command);
            catch firstErr
                try
                    obj.ioClose();
                    obj.connect();
                    obj.ioWrite(command);
                catch
                    error('FrequencyGeneratorTektronixAWG:write', ...
                        'AWG write failed, and failed again after reconnecting: %s\nCommand: %s', ...
                        firstErr.message, command(1:min(end, 200)));
                end
            end
            obj.commandCount = obj.commandCount + 1;
        end

        function sendCommandBatch(obj, commands)
            % Several commands as few messages: joined with ';:' (the colon returns the SCPI
            % parser to the root, so each command keeps its full header).
            if isempty(commands); return; end
            if ~iscell(commands); commands = {commands}; end
            for first = 1:obj.MAX_BATCH_COMMANDS:numel(commands)
                last = min(first + obj.MAX_BATCH_COMMANDS - 1, numel(commands));
                obj.sendCommand(strjoin(commands(first:last), ';:'));
            end
        end

        function reply = query(obj, command)
            obj.connect();
            reply = char(obj.ioQuery(command));
            obj.commandCount = obj.commandCount + 1;
        end

        function reply = queryRaw(obj, command, timeoutSeconds)
            % A query with its own timeout, for checks that may get no answer.
            if nargin < 3 || isempty(timeoutSeconds); timeoutSeconds = obj.IO_TIMEOUT; end
            obj.connect();
            old = obj.ioGetTimeout();
            obj.ioSetTimeout(timeoutSeconds);
            restore = onCleanup(@() obj.ioSetTimeout(old));
            reply = obj.query(command);
        end

        function value = readOutput(obj, what)
            % The reply to a query sent with sendCommand (FrequencyGenerator.queryValue).
            value = char(obj.ioRead());
            switch what
                case {'frequency', 'freq', 'f'}
                    value = num2str(str2double(value)/1e6);     % Hz -> MHz
                case {'enableoutput', 'output', 'enabled', 'enable'}
                    value = num2str(strcmp(value, '1;FGEN'));
            end
        end

        function setTimeOut(obj, seconds)
            obj.connect();
            obj.ioSetTimeout(seconds);
        end

        function resetCommandCount(obj)
            obj.commandCount = 0;
            obj.timing = obj.emptyTiming();
        end
    end

    %% Instrument settings
    methods
        function setAmplitude(obj, Power)
            % Power in dBm per channel. The instrument stays at MAX_VPP; the waveforms built
            % after this are scaled by MaxNormPowerAllowed.
            if nargin == 1
                obj.MaxNormPowerAllowed = 1;
                Power = [];
            else
                if max(Power) > obj.maxAmpl
                    error('max value for power is %d dBm, the current is %d.', obj.maxAmpl, max(Power))
                end
                obj.MaxNormPowerAllowed = obj.dBmToVpp(Power) / obj.MAX_VPP;
            end
            cmds = arrayfun(@(i) sprintf('SOURCE%d:VOLTAGE:AMPLITUDE %g', i, obj.MAX_VPP), ...
                            1:numel(Power), 'UniformOutput', false);
            obj.sendCommandBatch(cmds);
        end

        function set.SampleRate(obj, newSampleRate)
            if newSampleRate < obj.MIN_SAMPLE_RATE || newSampleRate > obj.MAX_SAMPLE_RATE
                error('Sample rate must be between %d and %d MHz, the current is %d', ...
                      obj.MIN_SAMPLE_RATE, obj.MAX_SAMPLE_RATE, newSampleRate);
            end
            if ~isequal(obj.SampleRate, newSampleRate)
                obj.invalidateLoaded();     % waveforms built at another rate play at the wrong frequency
            end
            obj.SampleRate = newSampleRate;
            obj.sendCommand(sprintf('clock:srate %f', newSampleRate * obj.TIME_CONVERT));
        end

        function set.workChannels(obj, n)
            obj.workChannels = n;
            state = {'off', 'on'};
            obj.sendCommandBatch({sprintf('output1:state %s', state{1 + ismember(1, n)}), ...
                                  sprintf('output2:state %s', state{1 + ismember(2, n)})});
        end

        function t = get.minWaveformDuration(obj)
            % As in the original driver, rounding included: (1/SR*2400)*SR is 2400 give or
            % take one ulp, so the ceil makes this 2400 or 2401 samples depending on the rate.
            % Kept bit-for-bit so the uploads do not change (AWG_REBUILD.md, section 10).
            minTime = 1/obj.SampleRate * obj.MIN_WAVEFORM_LENGTH;
            t = ceil(minTime * obj.SampleRate) / obj.SampleRate;
        end

        function ChangeSampleRate(obj, durations)
            % The highest rate, at most MAX_SAMPLE_RATE, at which every duration (us) is a
            % whole number of samples. The original search, kept bit-for-bit: 1 Hz steps down
            % from MAX_SAMPLE_RATE (a few million steps, ~50 ms). Past MAX_SEARCH_STEPS it
            % switches to the exact answer instead of running for minutes.
            MAX_ERROR = 1e-10;
            MAX_SEARCH_STEPS = 2e7;
            f = obj.MAX_SAMPLE_RATE;
            k = 0;
            while sum(mod(durations, 1/f)) > MAX_ERROR
                f = f - 1e-6;
                k = k + 1;
                if k > MAX_SEARCH_STEPS
                    f = obj.sampleRateFor(durations);
                    break
                end
            end
            if isempty(f) || f < obj.MIN_SAMPLE_RATE
                error('AWG sample rate not found: no rate between %g and %g MHz makes %s us whole numbers of samples.', ...
                      obj.MIN_SAMPLE_RATE, obj.MAX_SAMPLE_RATE, mat2str(durations));
            end
            obj.SampleRate = round(f, 6);
        end

        function Reset(obj)
            % The instrument as at startup: *RST, full sample rate, channel 1 on, nothing stored.
            obj.sendCommand('*RST');
            obj.setTimeOut(obj.IO_TIMEOUT);
            obj.SampleRate = obj.MAX_SAMPLE_RATE;
            obj.workChannels = 1;
            obj.ResetStoredData();
        end
    end

    %% Building waveforms and sequences (MATLAB side)
    methods
        function index = AddWaveformByPoints(obj, newWaveform, initPadding, finalPadding, ~)
            % Append a waveform (samples in [-1, 1]), optionally padded with zeros (samples).
            % Returns its index; it is named "index" on the instrument after LoadWaveform.
            if nargin < 3 || isempty(initPadding); initPadding = 0; end
            if nargin < 4 || isempty(finalPadding); finalPadding = 0; end
            if ~isnumeric(newWaveform)
                error('A waveform must be numeric.');
            end
            wf = [zeros(1, initPadding), reshape(newWaveform, 1, []), zeros(1, finalPadding)];
            if numel(wf) < obj.MIN_WAVEFORM_LENGTH
                error('The minimum length of a waveform is %d samples, this one has %d.', ...
                      obj.MIN_WAVEFORM_LENGTH, numel(wf));
            end
            if max(abs(wf)) > 1
                error('Waveform samples must be within [-1, 1]; the maximum here is %g.', max(abs(wf)));
            end
            obj.wfStore{end+1} = wf;
            index = numel(obj.wfStore);
            obj.progressStep(numel(wf));
        end

        function [index, wf, t] = AddWaveformByFunction(obj, f, duration, shift, toRound, toReverse)
            % Append f(t - shift) sampled on t = 0, 1/SampleRate, ... up to duration (us).
            % toRound: round duration to whole samples first. toReverse: time-reverse it.
            if nargin < 5 || isempty(toRound); toRound = 0; end
            if nargin < 6 || isempty(toReverse); toReverse = 0; end
            tSample = 1/obj.SampleRate;
            if toRound
                duration = round(duration/tSample) * tSample;
            end
            if sign(duration) == 1
                t = 0 : tSample : duration - tSample;
            else
                t = -tSample : -tSample : duration;
            end
            tol = 1e-9;
            if mod(duration, tSample) > tol && tSample - mod(duration, tSample) > tol
                error(['The duration %g us is not a whole number of AWG samples. Fix it, or ' ...
                       'pass toRound = true.'], duration);
            end
            wf = f(t - shift);
            if toReverse
                wf = flip(wf);
            end
            index = obj.AddWaveformByPoints(wf);
        end

        function index = AddSequence(obj, WaveformsIndeces, Repeats, Triggers, ~, GotoTargets)
            % Append a sequence: step k plays waveform WaveformsIndeces(k) Repeats(k) times,
            % waiting for a trigger first if Triggers(k). GotoTargets(k) > 0 jumps to that step
            % afterwards; with no targets the last step goes back to the first. (The fifth
            % argument, a debug plot in older code, is accepted and ignored.)
            nSteps = numel(WaveformsIndeces);
            if nargin < 6 || isempty(GotoTargets); GotoTargets = zeros(1, nSteps); end
            if numel(Repeats) ~= nSteps || numel(Triggers) ~= nSteps || numel(GotoTargets) ~= nSteps
                error('A sequence needs one waveform, repeat count, trigger flag and goto target per step.');
            end
            if nSteps > obj.MAX_SEQUENCE_STEPS
                error('A sequence may have at most %d steps, this one has %d.', obj.MAX_SEQUENCE_STEPS, nSteps);
            end
            if any(Repeats < 0) || any(Repeats > obj.MAX_REPEATS)
                error('Repeat counts must be between 0 and %d.', obj.MAX_REPEATS);
            end
            if any(Triggers(:) == 1 & Repeats(:) ~= 1)
                error('A step that waits for a trigger must play once (repeat count 1).');
            end
            s = obj.seqStore;
            s.waveforms{end+1} = reshape(WaveformsIndeces, 1, []);
            s.repeats{end+1}   = reshape(Repeats, 1, []);
            s.trigger{end+1}   = reshape(Triggers, 1, []);
            s.goto{end+1}      = reshape(GotoTargets, 1, []);
            obj.seqStore = s;
            index = numel(s.waveforms);
        end

        function ResetStoredData(obj)
            % Forget the stored waveforms and sequences (and the load cache with them).
            obj.invalidateLoaded();
            obj.wfStore = {};
            obj.ResetSequences();
        end

        function ResetSequences(obj)
            % Forget the stored sequences only; the waveforms stay (a new walk order).
            obj.seqStore = struct('waveforms', {{}}, 'repeats', {{}}, 'trigger', {{}}, 'goto', {{}});
        end

        function w = get.waveforms(obj)
            w = obj.wfStore;
        end

        function set.waveforms(obj, w)
            % Replacing the whole list: every waveform is checked once.
            if ~iscell(w); error('waveforms must be a cell array'); end
            for k = 1:numel(w)
                if ~isnumeric(w{k}) || numel(w{k}) < obj.MIN_WAVEFORM_LENGTH || max(abs(w{k})) > 1
                    error('waveform %d: must be numeric, at least %d samples, within [-1, 1].', k, obj.MIN_WAVEFORM_LENGTH);
                end
            end
            obj.wfStore = w;
        end

        function s = get.sequences(obj)
            s = obj.seqStore;
        end

        function set.sequences(obj, s)
            % Replacing the whole list (e.g. emptying it before a new walk sequence).
            if ~all(isfield(s, {'waveforms', 'repeats', 'trigger'}))
                error('sequences must have the fields waveforms, repeats and trigger');
            end
            if ~isfield(s, 'goto') || numel(s.goto) ~= numel(s.waveforms)
                s.goto = cellfun(@(x) zeros(1, numel(x)), s.waveforms, 'UniformOutput', false);
            end
            n = numel(s.waveforms);
            if numel(s.repeats) ~= n || numel(s.trigger) ~= n
                error('sequences: waveforms, repeats and trigger must have one entry per sequence');
            end
            obj.seqStore = struct('waveforms', {s.waveforms}, 'repeats', {s.repeats}, ...
                                  'trigger', {s.trigger}, 'goto', {s.goto});
        end
    end

    %% Uploading
    methods
        function LoadWaveform(obj)
            % Replace every waveform (and therefore every sequence) on the instrument with
            % the stored ones.
            w = obj.wfStore;
            nWf = numel(w);
            nSamp = sum(cellfun(@numel, w));
            mb = 4 * nSamp / 2^20;
            obj.invalidateLoaded();
            tSend = tic;
            % Sequences reference waveforms, so they go first, and nothing may be playing.
            obj.sendCommandBatch({'awgcontrol:stop:immediate', 'slist:sequence:delete ALL', ...
                                  'wlist:waveform:delete ALL'});
            obj.sendCommandBatch(arrayfun(@(k) sprintf('wlist:waveform:new "%d", %d', k, numel(w{k})), ...
                                          1:nWf, 'UniformOutput', false));
            for k = 1:nWf
                obj.ioWriteBinary(sprintf('wlist:waveform:data "%d",', k), single(w{k}));
                obj.commandCount = obj.commandCount + 1;
            end
            sendSeconds = toc(tSend);
            tSettle = tic;
            obj.waitForOperationComplete(obj.LOAD_SETTLE_TIMEOUT);
            settleSeconds = toc(tSettle);
            obj.timing.upload = obj.timing.upload + sendSeconds + settleSeconds;
            if ~strcmp(obj.progressStyle, 'quiet')
                fprintf('AWG: %d waveforms, %.1f MB uploaded in %s (send %s, settle %s)\n', nWf, mb, ...
                        obj.humanTime(sendSeconds + settleSeconds), obj.humanTime(sendSeconds), obj.humanTime(settleSeconds));
            end
            obj.checkErrors('after LoadWaveform');
        end

        function LoadSequence(obj)
            % Replace every sequence on the instrument with the stored ones. The waveforms
            % they name must already be loaded.
            s = obj.seqStore;
            nSeq = numel(s.waveforms);
            nStep = sum(cellfun(@numel, s.waveforms));
            obj.invalidateLoaded();
            tSend = tic;
            cmds = {'awgcontrol:stop:immediate', 'slist:sequence:delete ALL'};
            for k = 1:nSeq
                cmds = [cmds, obj.sequenceCommands(k, s.waveforms{k}, s.repeats{k}, s.trigger{k}, s.goto{k})]; %#ok<AGROW>
            end
            obj.sendCommandBatch(cmds);
            sendSeconds = toc(tSend);
            tSettle = tic;
            obj.waitForOperationComplete(obj.LOAD_SETTLE_TIMEOUT);
            settleSeconds = toc(tSettle);
            obj.timing.upload = obj.timing.upload + sendSeconds + settleSeconds;
            if ~strcmp(obj.progressStyle, 'quiet')
                fprintf('AWG: %d sequences, %d steps uploaded in %s (send %s, settle %s)\n', nSeq, nStep, ...
                        obj.humanTime(sendSeconds + settleSeconds), obj.humanTime(sendSeconds), obj.humanTime(settleSeconds));
            end
            obj.checkErrors('after LoadSequence');
        end
    end

    %% Running
    methods
        function Run(obj)
            % Arm: wait for pending commands, run, and wait until the instrument reports it
            % is waiting for a trigger (or running).
            tRun = tic;
            obj.waitForOperationComplete(obj.OPC_TIMEOUT);
            obj.sendCommand('awgcontrol:run:immediate');
            obj.waitForRunning();
            obj.timing.run = obj.timing.run + toc(tRun);
            obj.timing.runCalls = obj.timing.runCalls + 1;
        end

        function Stop(obj)
            obj.sendCommand('awgcontrol:stop:immediate');
        end

        function EnsureRunning(obj)
            % Arm only if the instrument is stopped.
            if obj.runState() == obj.RSTATE_STOPPED
                obj.Run();
            end
        end

        function state = runState(obj)
            % 0 stopped, 1 waiting for a trigger, 2 running; NaN if the reply is not a number.
            state = str2double(obj.query('AWGControl:RSTate?'));
        end

        function [step, reply] = sequencerStep(obj, channel)
            % The step channel's sequencer is on (SOURce:SCSTep?, ~13 ms), with the raw reply.
            % Measured on the lab's AWG70002A: while parked it is the step waiting for the
            % trigger, as a quoted string; the manual (p. 2-273) says 0 there, which the
            % instrument does not do. Inf at END, NaN if there is no usable answer. Tried
            % once; remembered ([] re-tests).
            if nargin < 2; channel = 1; end
            step = NaN; reply = '';
            if isequal(obj.stepQuerySupported, false); return; end
            try
                reply = strtrim(obj.queryRaw(sprintf('SOURce%d:SCSTep?', channel), obj.STEP_QUERY_TIMEOUT));
                r = strrep(reply, '"', '');
                if strcmpi(r, 'END')
                    step = Inf;
                else
                    parts = strsplit(r, ',');           % '<subsequence>,<step>' in a subsequence
                    step = str2double(parts{end});
                end
            catch
                obj.ioFlush();
            end
            if isempty(obj.stepQuerySupported)
                obj.stepQuerySupported = ~isnan(step);
                if ~obj.stepQuerySupported
                    obj.drainErrors();      % the -113 the unknown query left behind
                end
            end
        end

        function assignSequence(obj, sequenceNum, channel)
            % Put sequence "sequenceNum" on an output (track 1). Stops playback.
            if nargin < 3; channel = 1; end
            obj.sendCommand(sprintf('source%d:casset:sequence "%d", 1', channel, sequenceNum));
        end

        function assignWaveform(obj, waveformNum, channel)
            % Put waveform "waveformNum" on an output. Stops playback.
            if nargin < 3; channel = 1; end
            obj.sendCommand(sprintf('source%d:casset:waveform "%d"', channel, waveformNum));
        end
    end

    %% Load cache
    methods
        function tf = isAlreadyLoaded(obj, fingerprint)
            % True when the instrument holds what fingerprint describes. A stamp may name
            % several fingerprints that all describe the same upload (markLoaded).
            tf = ~isempty(obj.loadedFingerprint) && ~isempty(fingerprint) && ...
                 any(strcmp(cellstr(obj.loadedFingerprint), fingerprint));
        end

        function cache = getLoadedCache(obj)
            cache = obj.loadedCache;
        end

        function markLoaded(obj, fingerprint, cache)
            % fingerprint: a char, or a cellstr of fingerprints that all describe this upload
            % (e.g. the requested settings and the same settings after the load snapped them).
            if nargin < 3; cache = []; end
            obj.loadedFingerprint = fingerprint;
            obj.loadedCache = cache;
        end

        function invalidateLoaded(obj)
            obj.loadedFingerprint = '';
            obj.loadedCache = [];
        end
    end

    %% Progress of long waveform builds
    methods
        function progressBegin(obj, label, total, unit)
            if nargin < 4; unit = 'waveform'; end
            p = obj.emptyProgress();
            p.active = true; p.label = label; p.total = max(total, 0); p.unit = unit; p.tic = tic;
            obj.prog = p;
            if ~strcmp(obj.progressStyle, 'quiet')
                fprintf('%s\n', label);
            end
        end

        function progressStep(obj, nSamples)
            p = obj.prog;
            if ~p.active; return; end
            if nargin < 2; nSamples = 0; end
            p.n = p.n + 1;
            p.samples = p.samples + nSamples;
            el = toc(p.tic);
            switch obj.progressStyle
                case 'milestone'
                    if p.total > 0 && (p.n/p.total >= (p.mile + 1)/4 - 1e-9)
                        p.mile = floor(4*p.n/p.total);
                        fprintf('  %3.0f%%  %d/%d  %s elapsed\n', 100*p.n/p.total, p.n, p.total, obj.humanTime(el));
                    end
                case 'inplace'
                    if p.total > 0 && (el - p.lastAt > 0.2 || p.n == p.total)
                        txt = sprintf('  %d/%d %ss', p.n, p.total, p.unit);
                        fprintf('%s%s', repmat(sprintf('\b'), 1, p.lastLen), txt);
                        p.lastLen = numel(txt);
                        p.lastAt = el;
                    end
            end
            obj.prog = p;
        end

        function progressEnd(obj)
            p = obj.prog;
            if ~p.active; return; end
            el = toc(p.tic);
            if strcmp(obj.progressStyle, 'inplace') && p.lastLen > 0
                fprintf('%s', repmat(sprintf('\b'), 1, p.lastLen));
            end
            if ~strcmp(obj.progressStyle, 'quiet')
                fprintf('  %d %ss built in %s\n', p.n, p.unit, obj.humanTime(el));
            end
            p.active = false;
            p.buildSeconds = el; p.buildSamples = p.samples; p.buildCount = p.n;
            obj.prog = p;
        end
    end

    %% FGEN mode and the FrequencyGenerator interface
    methods
        function value = queryValue(obj, what, channel)
            % Send the query, then read and parse its reply (readOutput), one channel at a time.
            % FrequencyGenerator.queryValue passes the query to readOutput instead of sending it.
            if nargin < 3 || isempty(channel)
                channel = 1:obj.numChannels;
            end
            value = zeros(1, numel(channel));
            for i = 1:numel(channel)
                obj.sendCommand(obj.createCommand(what, '?', channel(i)));
                value(i) = str2double(obj.readOutput(what));
            end
        end

        function command = createCommand(obj, what, value, channel)
            space = repmat(' ', 1, ~strcmp(value, '?'));
            chan = num2str(channel);
            switch lower(what)
                case {'enableoutput', 'output', 'enabled', 'enable'}
                    switch value
                        case {'1', 'ON'}
                            obj.setValue('mode', obj.MODE_FG);
                            command = ['OUTP', chan, ' ON;:AWGCONTROL:RUN:IMMEDIATE'];
                        case {'0', 'OFF'}
                            command = ['AWGCONTROL:STOP:IMMEDIATE;:OUTP', chan, ' OFF'];
                        case '?'
                            command = ['OUTP', chan, '?;:INST:MODE?'];
                        otherwise
                            error('no type of OUTPUT syntax "%s"', value)
                    end
                case {'frequency', 'freq'}
                    if ~strcmp(value, '?'); value = value*1e6; end     % MHz -> Hz
                    command = ['FGEN:CHAN', chan, ':FREQ', space, num2str(value)];
                case {'amplitude', 'ampl', 'amp'}
                    command = ['FGEN:CHAN', chan, ':AMPL:POW', space, num2str(value)];
                case {'phase'}
                    command = ['FGEN:CHAN', chan, ':PHAS', space, num2str(value)];
                case {'mode'}
                    if ~any(strcmp(value, {obj.MODE_FG, obj.MODE_AWG, '?'}))
                        error('no type of mode %s', value)
                    end
                    command = ['INST:MODE', space, value];
                    if ~strcmp(value, '?')
                        if ~strcmp(value, obj.mode); obj.invalidateLoaded(); end
                        obj.mode = value;
                    end
                otherwise
                    error('Unknown command type %s', what)
            end
        end
    end

    %% Status and errors
    methods
        function txt = describeInstrumentErrors(obj, maxEntries)
            % Empty the SCPI error queue (up to maxEntries) into one line.
            if nargin < 2; maxEntries = 10; end
            lines = obj.drainErrors(maxEntries);
            if isempty(lines)
                txt = 'The instrument error queue is empty.';
            else
                txt = ['The instrument reports: ' strjoin(lines, ' | ')];
            end
        end
    end

    methods (Access = protected)
        function waitForOperationComplete(obj, timeoutSeconds)
            % *OPC? answers once everything queued before it has been executed.
            old = obj.ioGetTimeout();
            obj.ioSetTimeout(max(old, timeoutSeconds));
            restore = onCleanup(@() obj.ioSetTimeout(old));
            reply = obj.query('*OPC?');
            if ~contains(reply, '1')
                error('AWG: *OPC? replied "%s" instead of 1.', reply);
            end
        end

        function waitForRunning(obj)
            % In triggered mode the instrument arms into "waiting for trigger" (1), not
            % "running" (2); both mean armed. Anything else after RUN_TIMEOUT is a failure.
            timer = tic;
            state = obj.runState();
            while ~(state == 1 || state == 2)
                if toc(timer) > obj.RUN_TIMEOUT
                    obj.timing.armWait = obj.timing.armWait + toc(timer);
                    error('AWG did not arm within %.0f s (run state %g). %s', ...
                          toc(timer), state, obj.describeInstrumentErrors());
                end
                pause(obj.POLL_INTERVAL);
                state = obj.runState();
            end
            obj.timing.armWait = obj.timing.armWait + toc(timer);
        end

        function checkErrors(obj, context)
            lines = obj.drainErrors();
            if ~isempty(lines)
                warning('NVLab:awgInstrumentError', '%s', ...
                        sprintf('AWG %s: %s', context, strjoin(lines, ' | ')));
            end
        end

        function lines = drainErrors(obj, maxEntries)
            if nargin < 2; maxEntries = 10; end
            lines = {};
            for k = 1:maxEntries
                try
                    r = strtrim(obj.query('SYSTem:ERRor?'));
                catch
                    lines{end+1} = '(could not read the error queue)'; %#ok<AGROW>
                    return
                end
                if isempty(r) || startsWith(r, '0,') || startsWith(r, '+0,')
                    return
                end
                lines{end+1} = r; %#ok<AGROW>
            end
        end

        function cmds = sequenceCommands(~, k, wav, rpt, trg, gto)
            % The commands that create sequence "k" (one track).
            name = sprintf('%d', k);
            n = numel(wav);
            cmds = cell(1, 3*n + 2);
            cmds{1} = sprintf('slist:seq:new "%s", %d, 1', name, n);
            winput = {'off', 'atrigger'};
            c = 1;
            for r = 1:n
                cmds{c+1} = sprintf('slist:seq:step%d:tasset1:wav "%s", "%d"', r, name, wav(r));
                cmds{c+2} = sprintf('slist:seq:step%d:rcount "%s", %d', r, name, rpt(r));
                cmds{c+3} = sprintf('slist:seq:step%d:winput "%s", %s', r, name, winput{1 + (trg(r) ~= 0)});
                c = c + 3;
            end
            if all(gto == 0)
                cmds{end} = sprintf('slist:seq:step%d:goto "%s", first', n, name);
            else
                cmds(end) = [];
                for r = find(gto > 0)
                    cmds{end+1} = sprintf('slist:seq:step%d:goto "%s", %d', r, name, gto(r)); %#ok<AGROW>
                end
            end
        end

        function f = sampleRateFor(obj, durations)
            % Largest f <= MAX_SAMPLE_RATE (MHz, 1 Hz resolution) with every durations(i)*f a
            % whole number: f = n/d1 for the largest suitable integer n.
            d = abs(durations(:)');
            d = d(d > 0);
            if isempty(d)
                f = obj.MAX_SAMPLE_RATE;
                return
            end
            d1 = d(1);
            nMax = floor(obj.MAX_SAMPLE_RATE * d1 + 1e-9);
            nMin = ceil(obj.MIN_SAMPLE_RATE * d1 - 1e-9);
            n = (nMax:-1:nMin)';
            cand = n / d1;
            prod = cand * d;
            ok = all(abs(prod - round(prod)) < 1e-6, 2);
            k = find(ok, 1);
            if isempty(k)
                f = [];
            else
                f = round(cand(k), 6);
            end
        end
    end

    methods (Static, Hidden)
        function t = emptyTiming()
            t = struct('run', 0, 'runCalls', 0, 'armWait', 0, 'upload', 0);
        end

        function p = emptyProgress()
            p = struct('active', false, 'label', '', 'unit', 'waveform', 'total', 0, 'n', 0, ...
                       'samples', 0, 'lastLen', 0, 'lastAt', 0, 'mile', 0, 'tic', [], ...
                       'buildSeconds', NaN, 'buildSamples', 0, 'buildCount', 0);
        end
    end

    methods (Static)
        function s = humanTime(x)
            if x < 1
                s = sprintf('%.0f ms', 1e3*x);
            elseif x < 120
                s = sprintf('%.1f s', x);
            else
                s = sprintf('%d min %02.0f s', floor(x/60), mod(x, 60));
            end
        end

        function RegisterPgChannels(names, channels, delays)
            PG = getObjByName(PulseGenerator.NAME);
            if isempty(PG); throwBaseObjException(PulseGenerator.NAME); end
            for i = 1:length(names)
                PG.registerChannel(Channel.Digital(names{i}, channels(i), delays(2*i-1), delays(2*i)));
            end
        end

        function [triggersNames, channels, delays] = triggersFromJson(s)
            if ~isempty(s.trigger2ChannelName)
                triggersNames = {s.trigger1ChannelName, s.trigger2ChannelName};
                channels = [s.trigger1Channel, s.trigger2Channel];
                delays = [s.onDelay1, s.offDelay1, s.onDelay2, s.offDelay2];
            else
                triggersNames = {s.trigger1ChannelName};
                channels = s.trigger1Channel;
                delays = [s.onDelay1, s.offDelay1];
            end
        end

        function Vpp = dBmToVpp(P_dBm)
            P_Watt = 1e-3 * 10.^(P_dBm/10);
            Vpp = 2 * sqrt(P_Watt * 50 * 2);
        end
    end
end
