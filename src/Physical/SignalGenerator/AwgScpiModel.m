classdef AwgScpiModel < handle
    %AWGSCPIMODEL In-memory model of a Tektronix AWG70002A, for running the AWG code offline.
    %
    %   m = AwgScpiModel;
    %   m.write('wlist:waveform:new "1", 2400;:slist:sequence:delete ALL');
    %   m.writeWaveformData('1', samples);          % the payload of wlist:waveform:data
    %   reply = m.query('AWGControl:RSTate?');
    %   played = m.trigger();                        % one external trigger
    %
    % Understands the SCPI subset the driver and the setup-7 calibrations send: waveform and
    % sequence lists, asset assignment, run/stop, run state, sequencer step, outputs, sample
    % rate, amplitude, instrument mode, the FGEN settings and the error queue. Unknown commands
    % go to the error queue as -113, like the instrument.
    %
    % trigger() plays what the instrument would play on one external trigger: on each channel
    % with an assigned sequence, from the current step through every step that does not wait
    % for a trigger. It returns, per channel, the steps played and summary statistics of the
    % samples (length, non-zero samples, energy, zero crossings), which is what the simulated
    % detector in the tests responds to.

    properties (Constant)
        NUM_CHANNELS = 2
        MAX_SEQUENCE_STEPS = 16384
        MIN_WAVEFORM_LENGTH = 2400
    end

    properties (SetAccess = private)
        mode = 'AWG'                % 'AWG' or 'FGEN'
        sampleRateHz = 16e9
        outputOn = [false false]
        amplitudeV = [0.5 0.5]
        waveforms                   % containers.Map: name -> struct (data, stats)
        sequences                   % containers.Map: name -> struct (wav, rcount, trig, goto)
        assigned = {'', ''}         % per channel: sequence name, or waveform name
        assignedKind = {'', ''}     % 'sequence' | 'waveform' | ''
        runState = 0                % 0 stopped, 1 waiting for trigger, 2 running
        currentStep = [0 0]         % per channel, the step that waits for the next trigger
        errorQueue = {}
        fgen                        % struct array, one per channel
        commandCount = 0
        triggerCount = 0
    end

    properties
        logCommands = false         % keep every command in commandLog (debugging)
        commandLog = {}
        dropTriggers = []           % TESTS: trigger numbers (triggerCount values) the AWG misses
    end

    properties (Access = private)
        replies = {}
    end

    methods
        function obj = AwgScpiModel()
            obj.reset();
        end

        function reset(obj)
            obj.mode = 'AWG';
            obj.sampleRateHz = 16e9;
            obj.outputOn = [false false];
            obj.amplitudeV = [0.5 0.5];
            obj.waveforms = containers.Map('KeyType', 'char', 'ValueType', 'any');
            obj.sequences = containers.Map('KeyType', 'char', 'ValueType', 'any');
            obj.assigned = {'', ''};
            obj.assignedKind = {'', ''};
            obj.runState = 0;
            obj.currentStep = [0 0];
            obj.errorQueue = {};
            obj.replies = {};
            f = struct('freq', 2.87e9, 'power', -10, 'amplitude', 0.5, 'phase', 0, 'type', 'SINE');
            obj.fgen = [f f];
        end

        %% Transport-level entry points (what the driver's I/O primitives call)
        function write(obj, message)
            % One message may hold several commands. The replies to all the queries in it
            % come back as ONE line joined by ';', as the instrument sends them.
            message = char(message);
            nBefore = numel(obj.replies);
            for cmd = AwgScpiModel.splitCommands(message)
                obj.execute(cmd{1});
            end
            if numel(obj.replies) > nBefore + 1
                obj.replies = [obj.replies(1:nBefore), {strjoin(obj.replies(nBefore+1:end), ';')}];
            end
        end

        function writeWaveformData(obj, name, data)
            % The payload of 'wlist:waveform:data "name",#<binblock>'.
            obj.countCommand(sprintf('wlist:waveform:data "%s" (%d samples)', name, numel(data)));
            if ~obj.waveforms.isKey(name)
                obj.pushError(-224, sprintf('waveform "%s" does not exist', name));
                return
            end
            w = obj.waveforms(name);
            if numel(data) ~= w.length
                obj.pushError(-224, sprintf('waveform "%s": %d samples sent, %d declared', ...
                    name, numel(data), w.length));
                return
            end
            data = single(data(:)');
            if any(abs(data) > 1)
                obj.pushError(-222, sprintf('waveform "%s": sample outside [-1, 1]', name));
                return
            end
            w.data = data;
            w.stats = AwgScpiModel.waveformStats(data);
            obj.waveforms(name) = w;
        end

        function reply = read(obj)
            if isempty(obj.replies)
                error('AwgScpiModel:timeout', 'VISA: timeout expired before a reply was received.');
            end
            reply = obj.replies{1};
            obj.replies(1) = [];
        end

        function reply = query(obj, message)
            obj.write(message);
            reply = obj.read();
        end

        function n = pendingReplies(obj)
            n = numel(obj.replies);
        end

        function flush(obj)
            obj.replies = {};
        end

        %% Simulation
        function played = trigger(obj)
            % One external trigger. played(ch) has fields: steps (struct array with wav and
            % rcount), samples, nonzero, energy, zeroCrossings, startStep.
            obj.triggerCount = obj.triggerCount + 1;
            empty = struct('startStep', 0, 'steps', struct('wav', {}, 'rcount', {}), ...
                           'samples', 0, 'nonzero', 0, 'energy', 0, 'zeroCrossings', 0);
            played = repmat(empty, 1, obj.NUM_CHANNELS);
            if obj.runState == 0 || ~strcmp(obj.mode, 'AWG') || ismember(obj.triggerCount, obj.dropTriggers)
                return
            end
            for ch = 1:obj.NUM_CHANNELS
                if ~strcmp(obj.assignedKind{ch}, 'sequence') || ~obj.outputOn(ch)
                    continue
                end
                s = obj.sequences(obj.assigned{ch});
                nSteps = numel(s.wav);
                k = obj.currentStep(ch);
                if k == 0
                    continue                    % forced to END: plays 0 V until stopped
                end
                p = empty;
                p.startStep = k;
                guard = 0;
                while true
                    w = obj.waveforms(s.wav{k});
                    p.steps(end+1) = struct('wav', s.wav{k}, 'rcount', s.rcount(k));
                    p.samples = p.samples + s.rcount(k) * w.stats.samples;
                    p.nonzero = p.nonzero + s.rcount(k) * w.stats.nonzero;
                    p.energy = p.energy + s.rcount(k) * w.stats.energy;
                    p.zeroCrossings = p.zeroCrossings + s.rcount(k) * w.stats.zeroCrossings;
                    k = AwgScpiModel.nextStep(s, k, nSteps);
                    guard = guard + 1;
                    if k == 0
                        obj.runState = 0;       % ran off the end with no goto
                        break
                    end
                    if s.trig(k) || guard > nSteps
                        break
                    end
                end
                obj.currentStep(ch) = k;
                played(ch) = p;
            end
            if obj.runState ~= 0
                obj.runState = 1;
            end
        end

        function s = sequenceSteps(obj, name)
            s = obj.sequences(name);
        end

        function w = waveformData(obj, name)
            w = obj.waveforms(name);
        end
    end

    methods (Access = private)
        function execute(obj, cmd)
            cmd = strtrim(cmd);
            if isempty(cmd); return; end
            obj.countCommand(cmd);
            [header, args] = AwgScpiModel.splitHeader(cmd);
            h = lower(header);
            a = AwgScpiModel.splitArgs(args);
            tok = @(re) regexp(h, re, 'tokens', 'once');

            if strcmp(h, '*rst')
                obj.reset();
            elseif any(strcmp(h, {'*wai', '*cls'}))
                if strcmp(h, '*cls'); obj.errorQueue = {}; end
            elseif strcmp(h, '*opc?')
                obj.reply('1');
            elseif strcmp(h, '*idn?')
                obj.reply('TEKTRONIX,AWG70002A,MODEL,FV:8.0.0262.0');
            elseif ~isempty(regexp(h, '^inst(rument)?:mode$', 'once'))
                m = upper(a{1});
                if any(strcmp(m, {'AWG', 'FGEN'}))
                    obj.mode = m;
                    obj.runState = 0;
                else
                    obj.pushError(-224, ['illegal mode ' m]);
                end
            elseif ~isempty(regexp(h, '^inst(rument)?:mode\?$', 'once'))
                obj.reply(obj.mode);
            elseif ~isempty(regexp(h, '^clock:srate$', 'once'))
                obj.sampleRateHz = str2double(a{1});
            elseif ~isempty(regexp(h, '^clock:srate\?$', 'once'))
                obj.reply(sprintf('%.12g', obj.sampleRateHz));
            elseif ~isempty(tok('^output(\d):state$'))
                t = tok('^output(\d):state$');
                obj.setOutput(str2double(t{1}), a{1});
            elseif ~isempty(tok('^output(\d):state\?$'))
                t = tok('^output(\d):state\?$');
                obj.reply(num2str(obj.outputOn(str2double(t{1}))));
            elseif ~isempty(tok('^outp(?:ut)?(\d)$'))
                t = tok('^outp(?:ut)?(\d)$');
                obj.setOutput(str2double(t{1}), a{1});
            elseif ~isempty(tok('^outp(?:ut)?(\d)\?$'))
                t = tok('^outp(?:ut)?(\d)\?$');
                obj.reply(num2str(obj.outputOn(str2double(t{1}))));
            elseif ~isempty(tok('^sour(?:ce)?(\d):volt(?:age)?:ampl(?:itude)?$'))
                t = tok('^sour(?:ce)?(\d):volt(?:age)?:ampl(?:itude)?$');
                obj.amplitudeV(str2double(t{1})) = str2double(a{1});
            elseif ~isempty(regexp(h, '^wlist:waveform:delete$', 'once'))
                obj.deleteWaveform(a{1});
            elseif ~isempty(regexp(h, '^wlist:waveform:new$', 'once'))
                name = a{1}; n = str2double(a{2});
                if n < obj.MIN_WAVEFORM_LENGTH
                    obj.pushError(-224, sprintf('waveform "%s": %d samples is below the minimum', name, n));
                end
                obj.waveforms(name) = struct('length', n, 'data', [], 'stats', AwgScpiModel.waveformStats(zeros(1, n, 'single')));
            elseif ~isempty(regexp(h, '^wlist:size\?$', 'once'))
                obj.reply(num2str(obj.waveforms.Count));
            elseif ~isempty(regexp(h, '^slist:seq(uence)?:delete$', 'once'))
                obj.deleteSequence(a{1});
            elseif ~isempty(regexp(h, '^slist:seq(uence)?:new$', 'once'))
                name = a{1}; n = str2double(a{2});
                if n > obj.MAX_SEQUENCE_STEPS
                    obj.pushError(-224, sprintf('sequence "%s": %d steps is above the maximum', name, n));
                    return
                end
                obj.sequences(name) = struct('wav', {repmat({''}, 1, n)}, 'rcount', ones(1, n), ...
                    'trig', false(1, n), 'goto', zeros(1, n), 'jtiming', 'IMM');   % IMM: measured default
            elseif ~isempty(tok('^slist:seq(?:uence)?:step(\d+):tasset1?:wav(?:eform)?$'))
                t = tok('^slist:seq(?:uence)?:step(\d+):tasset1?:wav(?:eform)?$');
                obj.setStep(a{1}, str2double(t{1}), 'wav', a{2});
            elseif ~isempty(tok('^slist:seq(?:uence)?:step(\d+):rcount$'))
                t = tok('^slist:seq(?:uence)?:step(\d+):rcount$');
                obj.setStep(a{1}, str2double(t{1}), 'rcount', str2double(a{2}));
            elseif ~isempty(tok('^slist:seq(?:uence)?:step(\d+):winput$'))
                t = tok('^slist:seq(?:uence)?:step(\d+):winput$');
                obj.setStep(a{1}, str2double(t{1}), 'trig', ~strcmpi(a{2}, 'off'));
            elseif ~isempty(tok('^slist:seq(?:uence)?:step(\d+):goto$'))
                t = tok('^slist:seq(?:uence)?:step(\d+):goto$');
                g = a{2};
                if strcmpi(g, 'first'); g = 1; elseif strcmpi(g, 'next'); g = 0; else; g = str2double(g); end
                obj.setStep(a{1}, str2double(t{1}), 'goto', g);
            elseif ~isempty(regexp(h, '^slist:size\?$', 'once'))
                obj.reply(num2str(obj.sequences.Count));
            elseif ~isempty(tok('^sour(?:ce)?(\d):casset:sequence$'))
                t = tok('^sour(?:ce)?(\d):casset:sequence$');
                obj.assign(str2double(t{1}), 'sequence', a{1});
            elseif ~isempty(tok('^sour(?:ce)?(\d):casset:waveform$'))
                t = tok('^sour(?:ce)?(\d):casset:waveform$');
                obj.assign(str2double(t{1}), 'waveform', a{1});
            elseif ~isempty(regexp(h, '^awgc(ontrol)?:run(:imm(ediate)?)?$', 'once'))
                obj.run();
            elseif ~isempty(regexp(h, '^awgc(ontrol)?:stop(:imm(ediate)?)?$', 'once'))
                obj.runState = 0;
            elseif ~isempty(regexp(h, '^awgc(ontrol)?:rst(ate)?\?$', 'once'))
                obj.reply(num2str(obj.runState));
            elseif ~isempty(tok('^sour(?:ce)?(\d):scst(?:ep)?\?$'))
                % As measured on the lab's AWG70002A (labDriverCheck, 2026-11-28): the step the
                % sequencer is parked on, as a quoted string ("1" when armed). The manual
                % (p. 2-273) says 0 while waiting; the instrument does not do that. Playback
                % here is instantaneous, so the sequencer is always parked.
                t = tok('^sour(?:ce)?(\d):scst(?:ep)?\?$');
                ch = str2double(t{1});
                if obj.runState == 0 || ~strcmp(obj.assignedKind{ch}, 'sequence')
                    obj.reply('"0"');
                elseif obj.currentStep(ch) == 0
                    obj.reply('"END"');
                else
                    obj.reply(sprintf('"%d"', obj.currentStep(ch)));
                end
            elseif ~isempty(tok('^sour(?:ce)?(\d):jump:force$'))
                t = tok('^sour(?:ce)?(\d):jump:force$');
                obj.forceJump(str2double(t{1}), a{1});
            elseif ~isempty(regexp(h, '^slist:seq(uence)?:even(t)?:jtim(ing)?$', 'once'))
                obj.setJumpTiming(a{1}, a{2});
            elseif ~isempty(regexp(h, '^slist:seq(uence)?:even(t)?:jtim(ing)?\?$', 'once'))
                if obj.sequences.isKey(a{1})
                    obj.reply(obj.sequences(a{1}).jtiming);
                else
                    obj.pushError(-224, sprintf('sequence "%s" does not exist', a{1}));
                end
            elseif ~isempty(regexp(h, '^syst(em)?:err(or)?\??$', 'once'))
                if isempty(obj.errorQueue)
                    obj.reply('0,"No error"');
                else
                    obj.reply(obj.errorQueue{1});
                    obj.errorQueue(1) = [];
                end
            elseif ~isempty(tok('^fgen:chan(\d):(.+)$'))
                t = tok('^fgen:chan(\d):(.+)$');
                obj.fgenCommand(str2double(t{1}), t{2}, a);
            else
                obj.pushError(-113, sprintf('Undefined header;Command not found - %s', cmd));
            end
        end

        function fgenCommand(obj, ch, what, a)
            isQuery = endsWith(what, '?');
            what = erase(what, '?');
            switch what
                case {'freq', 'frequency'};             field = 'freq';
                case {'ampl:pow', 'amplitude:power'};   field = 'power';
                case {'ampl', 'amplitude'};             field = 'amplitude';
                case {'phas', 'phase'};                 field = 'phase';
                case 'type';                            field = 'type';
                otherwise
                    obj.pushError(-113, ['Undefined header - FGEN:CHAN:' what]);
                    return
            end
            if isQuery
                v = obj.fgen(ch).(field);
                if ischar(v); obj.reply(v); else; obj.reply(sprintf('%.12g', v)); end
            elseif strcmp(field, 'type')
                obj.fgen(ch).type = upper(a{1});
            else
                obj.fgen(ch).(field) = str2double(a{1});
            end
        end

        function setOutput(obj, ch, value)
            obj.outputOn(ch) = any(strcmpi(value, {'on', '1'}));
        end

        function assign(obj, ch, kind, name)
            if strcmp(kind, 'sequence') && ~obj.sequences.isKey(name)
                obj.pushError(-224, sprintf('sequence "%s" does not exist', name));
                return
            end
            if strcmp(kind, 'waveform') && ~obj.waveforms.isKey(name)
                obj.pushError(-224, sprintf('waveform "%s" does not exist', name));
                return
            end
            obj.assigned{ch} = name;
            obj.assignedKind{ch} = kind;
            obj.runState = 0;              % assigning an asset stops playback
            obj.currentStep(ch) = 1;
        end

        function forceJump(obj, ch, target)
            % SOURce<ch>:JUMP:FORCe {FIRSt|CURRent|LAST|END|<NR1>} (manual p. 2-265). Every
            % channel playing the same sequence jumps with it. As measured on the lab's
            % instrument with the sequencer parked on a waiting step: with jump timing IMM the
            % jump lands and the target step waits for its trigger; with END set before Run it
            % did not land (run 2; set while armed it did, run 3). The instrument takes ~0.6 s to land
            % a jump; the model is instantaneous.
            if ~strcmp(obj.assignedKind{ch}, 'sequence')
                obj.pushError(-221, sprintf('channel %d has no sequence to jump in', ch));
                return
            end
            s = obj.sequences(obj.assigned{ch});
            if strcmp(s.jtiming, 'END')
                return
            end
            nSteps = numel(s.wav);
            switch upper(target)
                case {'FIRS', 'FIRST'};     k = 1;
                case {'CURR', 'CURRENT'};   k = obj.currentStep(ch);
                case 'LAST';                k = nSteps;
                case 'END';                 k = 0;
                otherwise
                    k = str2double(target);
                    if ~(k >= 1 && k <= nSteps && k == round(k))
                        obj.pushError(-222, sprintf('jump target %s is outside 1..%d', target, nSteps));
                        return
                    end
            end
            same = strcmp(obj.assignedKind, 'sequence') & strcmp(obj.assigned, obj.assigned{ch});
            obj.currentStep(same) = k;
        end

        function setJumpTiming(obj, seqName, timing)
            if ~obj.sequences.isKey(seqName)
                obj.pushError(-224, sprintf('sequence "%s" does not exist', seqName));
                return
            end
            switch upper(timing)
                case 'END';                     t = 'END';
                case {'IMM', 'IMMEDIATE'};      t = 'IMM';
                otherwise
                    obj.pushError(-224, ['illegal jump timing ' timing]);
                    return
            end
            s = obj.sequences(seqName);
            s.jtiming = t;
            obj.sequences(seqName) = s;
        end

        function run(obj)
            if strcmp(obj.mode, 'FGEN')
                obj.runState = 2;
                return
            end
            hasAsset = false;
            waits = false;
            for ch = 1:obj.NUM_CHANNELS
                switch obj.assignedKind{ch}
                    case 'sequence'
                        s = obj.sequences(obj.assigned{ch});
                        missing = s.wav(~cellfun(@(n) obj.waveforms.isKey(n), s.wav));
                        if ~isempty(missing)
                            obj.pushError(-300, sprintf('sequence "%s" references missing waveform "%s"', ...
                                obj.assigned{ch}, missing{1}));
                            obj.runState = 0;
                            return
                        end
                        hasAsset = true;
                        waits = waits || s.trig(1);
                        obj.currentStep(ch) = 1;
                    case 'waveform'
                        hasAsset = true;
                end
            end
            if ~hasAsset
                obj.pushError(-300, 'nothing assigned to run');
                obj.runState = 0;
                return
            end
            obj.runState = 1 + ~waits;
        end

        function setStep(obj, seqName, step, field, value)
            if ~obj.sequences.isKey(seqName)
                obj.pushError(-224, sprintf('sequence "%s" does not exist', seqName));
                return
            end
            s = obj.sequences(seqName);
            if step < 1 || step > numel(s.wav)
                obj.pushError(-222, sprintf('sequence "%s": step %d out of range', seqName, step));
                return
            end
            if strcmp(field, 'wav')
                s.wav{step} = value;
            else
                s.(field)(step) = value;
            end
            if strcmp(field, 'rcount') && value < 1
                obj.pushError(-222, sprintf('sequence "%s": step %d repeat count %g', seqName, step, value));
            end
            obj.sequences(seqName) = s;
        end

        function deleteWaveform(obj, name)
            if strcmpi(name, 'all')
                if obj.runState ~= 0 && any(strcmp(obj.assignedKind, 'sequence'))
                    obj.pushError(-300, 'waveforms deleted while a sequence is playing');
                end
                obj.waveforms = containers.Map('KeyType', 'char', 'ValueType', 'any');
            elseif obj.waveforms.isKey(name)
                obj.waveforms.remove(name);
            end
        end

        function deleteSequence(obj, name)
            if strcmpi(name, 'all')
                names = obj.sequences.keys;
            elseif obj.sequences.isKey(name)
                names = {name};
            else
                names = {};
            end
            for k = 1:numel(names)
                for ch = 1:obj.NUM_CHANNELS
                    if strcmp(obj.assignedKind{ch}, 'sequence') && strcmp(obj.assigned{ch}, names{k})
                        if obj.runState ~= 0
                            obj.pushError(-300, sprintf('sequence "%s" deleted while playing', names{k}));
                            obj.runState = 0;
                        end
                        obj.assigned{ch} = '';
                        obj.assignedKind{ch} = '';
                    end
                end
                obj.sequences.remove(names{k});
            end
        end

        function reply(obj, text)
            obj.replies{end+1} = text;
        end

        function pushError(obj, code, text)
            obj.errorQueue{end+1} = sprintf('%d,"%s"', code, text);
        end

        function countCommand(obj, cmd)
            obj.commandCount = obj.commandCount + 1;
            if obj.logCommands
                obj.commandLog{end+1} = cmd;
            end
        end
    end

    methods (Static)
        function cmds = splitCommands(message)
            % Split on ';' outside double quotes; a leading ':' resets to the root, which is
            % what the driver means by ';:'. 'OUTP1?; INST:MODE?' is two commands.
            inQuote = false; start = 1; cmds = {};
            for k = 1:numel(message)
                c = message(k);
                if c == '"'
                    inQuote = ~inQuote;
                elseif c == ';' && ~inQuote
                    cmds{end+1} = message(start:k-1); %#ok<AGROW>
                    start = k + 1;
                end
            end
            cmds{end+1} = message(start:end);
            cmds = cellfun(@(c) regexprep(strtrim(c), '^:', ''), cmds, 'UniformOutput', false);
        end

        function [header, args] = splitHeader(cmd)
            k = find(isspace(cmd), 1);
            if isempty(k)
                header = cmd; args = '';
            else
                header = cmd(1:k-1); args = strtrim(cmd(k+1:end));
            end
        end

        function a = splitArgs(args)
            % Comma-separated, quotes removed. Always at least two cells, so a{1}/a{2} exist.
            a = {};
            if ~isempty(args)
                parts = regexp(args, '("[^"]*"|[^,]+)', 'match');
                a = cellfun(@(p) strtrim(strrep(strtrim(p), '"', '')), parts, 'UniformOutput', false);
            end
            a(end+1:2) = {''};
        end

        function k = nextStep(s, k, nSteps)
            if s.goto(k) > 0
                k = s.goto(k);
            elseif k < nSteps
                k = k + 1;
            else
                k = 0;      % end of the sequence, no goto
            end
        end

        function st = waveformStats(x)
            x = double(x(:)');
            nz = abs(x) > 1e-7;
            sx = sign(x(nz));
            st = struct('samples', numel(x), 'nonzero', nnz(nz), 'energy', sum(x.^2), ...
                        'zeroCrossings', nnz(diff(sx) ~= 0), ...
                        'signature', [numel(x), sum(x), sum(x.^2), sum(x .* linspace(0, 1, numel(x)))]);
        end
    end
end
