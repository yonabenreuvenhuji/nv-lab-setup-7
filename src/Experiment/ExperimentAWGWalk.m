classdef (Abstract) ExperimentAWGWalk < ExperimentAWG
    %EXPERIMENTAWGWALK AWG experiments that sweep one parameter, run by one shared engine.
    %
    % A subclass describes its physics; this class loads the AWG, runs the sweep and reduces
    % the data. Setup 7/md/AWG_EXPERIMENT_GUIDE.md explains how to write a subclass, and
    % Setup 7/md/AWG_REBUILD.md why the engine works the way it does.
    %
    % WALK MODE (default). Every sweep point is one block of ONE AWG sequence per channel.
    % The first step of each block waits for a trigger, the last step of the sequence goes
    % back to the first, and the blocks are in a random order (walkOrder). One trigger plays
    % one point and leaves the sequencer on the next block, so one pg.run plays whole passes
    % over the sweep with no AWG traffic. Each pass starts with walkWarmupTriggers blocks
    % whose reads are discarded. In walk mode `repeats` counts passes.
    %   - After every pg.run the sequencer must be parked on step 1 (SOURce:SCSTep?). Then
    %     the run delivered exactly its triggers and its data are filed under the right
    %     points. If not, the run's data are discarded, the AWG re-armed and the run redone.
    %   - Every average starts on block 1: a new random order (only the sequence is
    %     re-uploaded) when newOrderEveryAverage, otherwise a re-arm.
    %   - The pulse generator cannot change between blocks, so the subclass's pulse sequence
    %     must suit every point at once (an MW gate as long as the longest point; the AWG
    %     waveform defines the pulse).
    % CLASSIC MODE. One sequence per point and channel; per point: assign, arm, pg.run.
    %
    % EVERY PREPARE (every run, and after tracking) the AWG is checked against the load
    % cache: if it holds this experiment's upload nothing is sent, otherwise it is loaded.
    % The outputs and amplitude are set every time.
    %
    % A SUBCLASS IMPLEMENTS (protected):
    %   parts = awgLoadParts(obj)             struct of every setting that decides the upload,
    %                                         including the sweep values
    %   plan  = buildWaveforms(obj)           set the sample rate and add the waveforms (the
    %                                         engine uploads them); may adjust the sweep values
    %                                         to what was built. Returns what awgBlock needs.
    %   [wav, rpt, trg] = awgBlock(obj, plan, c, i)   point i's steps on channel c (1..nChannels):
    %                                         waveform indices, repeat counts, trigger flags.
    %                                         The first step waits for a trigger.
    %   S = pulseSequence(obj)                the pulse generator's sequence for one repeat;
    %                                         sets detectionPeriodsPerRepeat
    %   x = sweepAxis(obj)                    the sweep values, for the x axis
    % and getTotalNumberOfParams (public). Optional: applyPlan, classicPointSetup, canWalk,
    % publishSignal, alternateSignal. Helpers: mwGateChannels, channelPhaseRadians,
    % delayPads (timeDelay for waveforms at several frequencies).

    properties
        useSequenceWalk = true          % false: classic, one point at a time
        passesPerRun = []               % passes per pg.run; [] = the largest that fits (choosePassesPerRun)
        walkWarmupTriggers = 1          % blocks at the start of every pass whose reads are discarded
        newOrderEveryAverage = true     % a new random visit order before every average (re-uploads only the sequence)
        channelPhase = [0 0]            % degrees, per AWG channel, written into the waveforms
        maxDigitizerSegments = 32000    % detection windows per pg.run (accepted in the Ramsey walk)
        maxDigitizerSamples = 6.1e6     % samples per input per pg.run (CW ESR runs 404 x 150 us = 6.06e6)
        maxRunSeconds = 30              % longest pg.run
        driveMWSwitches = true          % false: never open the MW switches (diagnostic: does the switch gate?)
    end

    properties (SetAccess = protected)
        walkOrder = []                  % walkOrder(k): the point that block k of a pass plays
        seqAssetIndex = []              % walk: the sequence on each channel
        passesPerRunUsed = []           % passes in each pg.run
        runsPerAverage = []             % pg.runs per average
        awgPlan = []                    % what buildWaveforms returned (awgBlock's input)
        awgLoadSource = ''              % last prepare: 'upload' or 'cache'
        walkStats = struct()            % last average: runs, passes, retries, re-arms, timings
    end

    properties (Hidden)
        resyncEveryPass = true          % REMOVED (the position check after every run replaced it).
                                        % Accepted and ignored so calibrations written for the
                                        % old classes still run; goes when they are updated (phase 6).
    end

    properties (SetAccess = protected, Hidden)
        % Hidden, not protected: Experiment saves every visible property it can read, and
        % a protected one makes the whole save fail.
        walkOrderFresh = false          % the loaded order has not been used by an average yet
        loadKeys = {}                   % fingerprints the AWG's upload is stamped with
    end

    properties (Constant, Hidden)
        POSITION_TIMEOUT = 0.5          % s to wait for the sequencer to show step 1 after a pg.run
        MAX_TRIALS = 5                  % tries per pg.run (walk) or per point (classic)
    end

    methods (Abstract, Access = protected)
        parts = awgLoadParts(obj)
        plan = buildWaveforms(obj)
        [wav, rpt, trg] = awgBlock(obj, plan, c, i)
        S = pulseSequence(obj)
        x = sweepAxis(obj)
    end

    methods
        function obj = ExperimentAWGWalk(name)
            obj@ExperimentAWG(name);
        end

        function set.useSequenceWalk(obj, v)
            if ~ValidationHelper.isTrueOrFalse(v); obj.sendError('useSequenceWalk must be true or false'); end
            obj.useSequenceWalk = logical(v);
            obj.changeFlag = true;              % the upload and the data layout change
        end

        function set.passesPerRun(obj, v)
            if ~isempty(v) && ~ValidationHelper.isValuePositiveInteger(v)
                obj.sendError('passesPerRun must be a positive integer, or [] to choose it automatically');
            end
            obj.passesPerRun = v;               % prepare recomputes the pulse-generator size
        end

        function set.walkWarmupTriggers(obj, v)
            if ~ValidationHelper.isValueInteger(v) || v < 0
                obj.sendError('walkWarmupTriggers must be a non-negative integer');
            end
            obj.walkWarmupTriggers = v;
            obj.changeFlag = true;              % the sequence changes
        end

        function set.newOrderEveryAverage(obj, v)
            if ~ValidationHelper.isTrueOrFalse(v); obj.sendError('newOrderEveryAverage must be true or false'); end
            obj.newOrderEveryAverage = logical(v);
        end

        function set.channelPhase(obj, v)
            if ~isnumeric(v) || ~isvector(v); obj.sendError('channelPhase must be a numeric vector, in degrees'); end
            obj.channelPhase = mod(v(:)', 360);
            obj.changeFlag = true;              % the waveform samples change
        end

        function set.maxDigitizerSegments(obj, v)
            if ~ValidationHelper.isValuePositiveInteger(v); obj.sendError('maxDigitizerSegments must be a positive integer'); end
            obj.maxDigitizerSegments = v;
        end

        function set.maxDigitizerSamples(obj, v)
            if ~isnumeric(v) || ~isscalar(v) || v <= 0; obj.sendError('maxDigitizerSamples must be a positive number'); end
            obj.maxDigitizerSamples = v;
        end

        function set.maxRunSeconds(obj, v)
            if ~isnumeric(v) || ~isscalar(v) || v <= 0; obj.sendError('maxRunSeconds must be a positive number of seconds'); end
            obj.maxRunSeconds = v;
        end

        function set.driveMWSwitches(obj, v)
            if ~ValidationHelper.isTrueOrFalse(v); obj.sendError('driveMWSwitches must be true or false'); end
            obj.driveMWSwitches = logical(v);
            obj.changeFlag = true;              % the data mean something else
        end
    end

    %% Hooks a subclass may override
    methods (Access = protected)
        function applyPlan(obj, plan) %#ok<INUSD>
            % On a cache hit: restore whatever buildWaveforms adjusted (e.g. snapped sweep
            % values) from the plan the cached upload was built with.
        end

        function classicPointSetup(obj, pg, i) %#ok<INUSD>
            % Classic mode, before point i: pulse-generator changes for this point.
        end

        function tf = canWalk(obj) %#ok<MANU>
            % false when the sweep is in the pulse sequence (it cannot change between
            % blocks): walk mode is then refused.
            tf = true;
        end

        function dataParam = alternateSignal(obj) %#ok<MANU>
            % The alternate view as an ExpParam, or [] for none (Experiment's hook).
            dataParam = [];
        end

        function publishSignal(obj)
            % The plotted signal: per (signal, reference) pair of windows, the ratio across
            % averages. Pair 1 goes to signalParam, pair 2 (if any) to signalParam2.
            nPair = floor(size(obj.signal, 1) / 2);
            for q = 1:min(nPair, 2)
                S1  = squeeze(obj.signal(2*q-1, :, 1:obj.currIter));
                S1e = squeeze(obj.sterr(2*q-1, :, 1:obj.currIter));
                S2  = squeeze(obj.signal(2*q, :, 1:obj.currIter));
                S2e = squeeze(obj.sterr(2*q, :, 1:obj.currIter));
                [value, sterrOut] = getRatioDistributionValues(obj, S1, S2, S1e, S2e);
                if q == 1
                    obj.signalParam.value = value;
                    obj.signalParam.sterr = sterrOut;
                else
                    obj.signalParam2.value = value;
                    obj.signalParam2.sterr = sterrOut;
                end
            end
        end
    end

    %% Helpers for subclasses
    methods (Access = protected)
        function names = mwGateChannels(obj)
            % The pulse generator's MW switch channels for the outputs in use (plus 'AWG' when
            % AWGorSRSswitch). From activeChannels, so it always matches the AWG output.
            % None when driveMWSwitches is false.
            switches = {'MW', 'MW2'};
            names = switches(obj.activeChannels);
            if obj.AWGorSRSswitch
                names{end+1} = 'AWG';
            end
            if ~obj.driveMWSwitches
                names = {};
                fprintf('MW switches NOT driven (driveMWSwitches = false): only the AWG''s zeros gate the MW.\n');
            end
        end

        function [pad, phase] = delayPads(obj, freqMHz)
            % timeDelay for waveforms at several frequencies, at the current sample rate. The
            % later output (1 when timeDelay > 0, else 2) gets a zero pad longer by the
            % whole-sample part of |timeDelay| and the remainder as a phase per frequency.
            %   pad     1 x nChannels, us (at least minWaveformDuration)
            %   phase   nChannels x numel(freqMHz), rad (subtract it: cos(w*t - phase))
            % channelsDifference does the same for one frequency.
            awg = obj.AWG;
            S = awg.SampleRate;
            nCh = obj.nChannels;
            minWave = awg.minWaveformDuration;
            dAbs = abs(obj.timeDelay);
            dWhole = floor(dAbs * S) / S;
            later = 1 + (obj.timeDelay <= 0);
            pad = minWave * ones(1, nCh);
            phase = zeros(nCh, numel(freqMHz));
            if dAbs > 0 && later <= nCh
                pad(later) = minWave + dWhole;
                phase(later, :) = 2*pi*freqMHz(:)' * (dAbs - dWhole);
            end
        end

        function phi = channelPhaseRadians(obj)
            % channelPhase for each of nChannels, in radians (missing entries are 0).
            phi = zeros(1, obj.nChannels);
            cp = obj.channelPhase(:)';
            k = min(numel(cp), obj.nChannels);
            phi(1:k) = deg2rad(cp(1:k));
        end
    end

    %% The engine
    methods (Access = protected)
        function prepare(obj)
            obj.runsPerPerform = 1;
            if obj.useSequenceWalk && ~obj.canWalk()
                obj.sendError(sprintf(['%s cannot run in walk mode: its sweep is in the pulse ' ...
                    'sequence, which cannot change between blocks. Set useSequenceWalk = false.'], class(obj)));
            end
            obj.ensureAwgLoaded();
            S = obj.withLeadIn(obj.pulseSequence());
            obj.checkTriggersPerRepeat(S);
            obj.prepareInternal(S);
            if obj.useSequenceWalk
                fprintf(['Walk: %d points + %d warm-up per pass, %d passes per pg.run, %d runs ' ...
                    'per average, %d detection windows per run.\n'], obj.getTotalNumberOfParams(), ...
                    obj.walkWarmupTriggers, obj.passesPerRunUsed, obj.runsPerAverage, ...
                    obj.detectionPeriodsPerRepeat * (obj.getTotalNumberOfParams() + obj.walkWarmupTriggers) ...
                    * obj.passesPerRunUsed);
            end
            obj.mCurrentXAxisParam.value = obj.sweepAxis();
        end

        function n = pulseRepeatsPerRun(obj)
            % Walk: one pg.run is passesPerRunUsed passes of (points + warm-up) repeats.
            if ~obj.useSequenceWalk
                n = obj.repeats;
                return
            end
            [obj.passesPerRunUsed, obj.runsPerAverage] = obj.choosePassesPerRun();
            n = (obj.getTotalNumberOfParams() + obj.walkWarmupTriggers) * obj.passesPerRunUsed;
        end

        function [P, nRuns] = choosePassesPerRun(obj, repeatUs)
            % The largest number of passes one pg.run can hold: no more than repeats, the
            % digitizer's windows and samples, and maxRunSeconds. Then the same number of runs
            % with the passes spread evenly, so the last run does not play passes nobody uses.
            % repeatUs: one repeat's length (default: the pulse generator's sequence).
            spcm = getObjByName(Spcm.NAME);
            if nargin < 2
                pg = getObjByName(PulseGenerator.NAME);
                repeatUs = pg.sequenceDuration();
            end
            blocks = obj.getTotalNumberOfParams() + obj.walkWarmupTriggers;
            windowsPerPass = obj.detectionPeriodsPerRepeat * blocks;
            passSeconds = blocks * repeatUs * 1e-6;
            if ~isempty(obj.passesPerRun)
                P = min(obj.passesPerRun, obj.repeats);
            else
                limits = [obj.repeats, floor(obj.maxDigitizerSegments / windowsPerPass), ...
                          floor(obj.maxRunSeconds / passSeconds)];
                if spcm.hasPhotodiode
                    samplesPerWindow = obj.detectionDuration * Digitizer.MAX_SAMPLE_RATE;
                    limits(end+1) = floor(obj.maxDigitizerSamples / (windowsPerPass * samplesPerWindow));
                end
                P = max(1, min(limits));
            end
            nRuns = ceil(obj.repeats / P);
            P = ceil(obj.repeats / nRuns);
        end

        function ensureAwgLoaded(obj)
            % Make sure the AWG holds this experiment's upload. A cache hit sends nothing but
            % the outputs, amplitude and (walk) assign + arm; a miss builds and uploads.
            awg = obj.AWG;
            awg.workChannels = obj.activeChannels;
            awg.setAmplitude(obj.amplitude);
            changed = obj.changeFlag;           % adjusting the sweep values below is not a user change
            restoreFlag = onCleanup(@() obj.setChangeFlag(changed));
            key = obj.loadKey();
            if awg.isAlreadyLoaded(key) && obj.instrumentHoldsUpload()
                c = awg.getLoadedCache();
                obj.awgPlan = c.plan;
                obj.applyPlan(c.plan);
                obj.walkOrder = c.walkOrder;
                obj.seqAssetIndex = c.seqAssetIndex;
                obj.indexSeq = c.indexSeq;
                obj.loadKeys = cellstr(awg.loadedFingerprint);
                obj.walkOrderFresh = false;
                if obj.useSequenceWalk
                    obj.assignAndArm();
                end
                obj.awgLoadSource = 'cache';
                fprintf('AWG already holds this experiment''s upload: nothing sent.\n');
                return
            end
            tLoad = tic;
            awg.ResetStoredData();
            obj.awgPlan = obj.buildWaveforms();
            awg.LoadWaveform();
            if obj.useSequenceWalk
                obj.uploadWalkSequence(randperm(obj.getTotalNumberOfParams()));
            else
                obj.uploadClassicSequences();
            end
            obj.loadKeys = unique({key, obj.loadKey()});
            obj.stampLoad();
            obj.awgLoadSource = 'upload';
            fprintf('AWG load: %s.\n', awg.humanTime(toc(tLoad)));
        end

        function key = loadKey(obj)
            % Fingerprint of everything that decides the upload. Built field by field:
            % struct('f', cellValue) would make a struct array.
            parts = obj.awgLoadParts();
            parts.engineClass = class(obj);
            parts.engineChannels = obj.activeChannels;
            parts.engineAmplitude = obj.amplitude;
            parts.engineChannelPhase = obj.channelPhase;
            parts.engineTimeDelay = obj.timeDelay;
            parts.engineWalk = obj.useSequenceWalk;
            parts.engineWarmup = obj.walkWarmupTriggers;
            key = DataHash(parts);
        end

        function ok = instrumentHoldsUpload(obj)
            % The cache says so; check the instrument's list sizes too (two short queries).
            c = obj.AWG.getLoadedCache();
            nW = str2double(obj.AWG.queryRaw('WLISt:SIZE?', 10));
            nS = str2double(obj.AWG.queryRaw('SLISt:SIZE?', 10));
            ok = isstruct(c) && nW == c.nWaveforms && nS == c.nSequences;
            if ~ok
                fprintf('AWG holds %g waveforms and %g sequences, not the cached upload: reloading.\n', nW, nS);
                obj.AWG.invalidateLoaded();
            end
        end

        function stampLoad(obj)
            c = struct();
            c.plan = obj.awgPlan;
            c.walkOrder = obj.walkOrder;
            c.seqAssetIndex = obj.seqAssetIndex;
            c.indexSeq = obj.indexSeq;
            c.nWaveforms = numel(obj.AWG.waveforms);
            c.nSequences = numel(obj.AWG.sequences.waveforms);
            obj.AWG.markLoaded(obj.loadKeys, c);
        end

        function setChangeFlag(obj, v)
            obj.changeFlag = v;
        end

        function uploadWalkSequence(obj, order)
            % One sequence per channel playing the points in `order` (order(k) = the point of
            % block k), after walkWarmupTriggers copies of block 1. Replaces only the
            % sequences; the waveforms stay. Assigns and arms.
            awg = obj.AWG;
            blocks = [repmat(order(1), 1, obj.walkWarmupTriggers), order(:)'];
            awg.Stop();
            awg.ResetSequences();
            obj.seqAssetIndex = zeros(1, obj.nChannels);
            for c = 1:obj.nChannels
                [wav, rpt, trg] = obj.concatBlocks(c, blocks);
                if numel(wav) > awg.MAX_SEQUENCE_STEPS
                    obj.sendError(sprintf(['The walk sequence needs %d steps, more than the AWG''s %d. ' ...
                        'Use fewer points or warm-up blocks, or classic mode.'], numel(wav), awg.MAX_SEQUENCE_STEPS));
                end
                obj.seqAssetIndex(c) = awg.AddSequence(wav, rpt, trg);
            end
            awg.LoadSequence();
            obj.indexSeq = [];
            obj.walkOrder = order(:)';
            obj.walkOrderFresh = true;
            obj.assignAndArm();
        end

        function uploadClassicSequences(obj)
            awg = obj.AWG;
            N = obj.getTotalNumberOfParams();
            obj.indexSeq = zeros(obj.nChannels, N);
            for i = 1:N
                for c = 1:obj.nChannels
                    [wav, rpt, trg] = obj.concatBlocks(c, i);
                    obj.indexSeq(c, i) = awg.AddSequence(wav, rpt, trg);
                end
            end
            awg.LoadSequence();
            obj.walkOrder = [];
            obj.seqAssetIndex = [];
        end

        function [wav, rpt, trg] = concatBlocks(obj, c, points)
            % The blocks of `points` on channel c, back to back. Checks every block, drops
            % steps that repeat 0 times and merges a step into the one before it when both
            % play the same waveform and it does not wait for a trigger (the same playback in
            % fewer steps).
            wav = zeros(1, 0); rpt = zeros(1, 0); trg = zeros(1, 0);
            nTrig = [];
            for k = 1:numel(points)
                i = points(k);
                [w, r, t] = obj.awgBlock(obj.awgPlan, c, i);
                w = w(:)'; r = r(:)'; t = double(t(:)' ~= 0);
                if isempty(w) || numel(r) ~= numel(w) || numel(t) ~= numel(w)
                    obj.sendError(sprintf('awgBlock(%d, %d): waveforms, repeats and triggers must have the same length', c, i));
                end
                if t(1) ~= 1
                    obj.sendError(sprintf('awgBlock(%d, %d): the first step must wait for a trigger', c, i));
                end
                if any(r < 0 | r ~= round(r)) || any(r(t == 1) ~= 1)
                    obj.sendError(sprintf('awgBlock(%d, %d): repeats must be whole numbers, and 1 on trigger steps', c, i));
                end
                if isempty(nTrig)
                    nTrig = nnz(t);
                elseif nnz(t) ~= nTrig
                    obj.sendError(sprintf('awgBlock: point %d waits for %d triggers, point %d for %d; every block needs the same number', ...
                        points(1), nTrig, i, nnz(t)));
                end
                keep = r > 0;
                w = w(keep); r = r(keep); t = t(keep);
                for s = 1:numel(w)
                    if t(s) == 0 && ~isempty(wav) && trg(end) == 0 && wav(end) == w(s) ...
                            && rpt(end) + r(s) <= obj.AWG.MAX_REPEATS
                        rpt(end) = rpt(end) + r(s);
                    else
                        wav(end+1) = w(s); rpt(end+1) = r(s); trg(end+1) = t(s); %#ok<AGROW>
                    end
                end
            end
        end

        function S = withLeadIn(obj, S)
            % The pulse generator corrects channel delays by starting each channel early, and a
            % pulse that would then start before the repeat begins is wrapped to the end of the
            % repeat (PulseGenerator.fixSequenceDelays). In an endless stream that is right. A
            % pg.run is finite, so its last repeat ends with the trigger of a repeat that never
            % comes: one extra AWG trigger per run, which leaves a walk one block ahead (seen
            % in the lab: parked on block 2 after every run). The first repeat's trigger also
            % comes late. So the repeat is rotated: the last `lead` us of its final event move
            % to the front, `lead` covering the largest delay of its channels. The stream is
            % the same and nothing wraps any more.
            pg = getObjByName(PulseGenerator.NAME);
            if ~pg.fixDelays
                return
            end
            chans = S.activeChannelNames();
            chans = chans(ismember(chans, pg.channelNames));    % asking about others warns, and a
            lead = 0;                                           % switch object echoes the warning back
            for k = 1:numel(chans)
                [onDelay, offDelay] = pg.channelName2Delays(chans{k});
                lead = max([lead, onDelay, offDelay]);
            end
            if lead <= 0
                return
            end
            lead = ceil(lead * 100 - 1e-9) / 100;           % whole 10 ns
            pulses = S.getPulses();
            last = pulses(end);
            lastCh = last.getOnChannels();
            if ~isempty(last.nickname) || any(ismember({'trigger', 'trigger2', 'detector'}, lastCh))
                obj.sendError(['The pulse sequence must end with an event that has no nickname and ' ...
                    'neither a trigger nor the detector: the engine copies its channels to the front of ' ...
                    'the repeat so no delay-corrected pulse wraps around it.']);
            end
            R = Sequence;
            R.addEvent(lead, lastCh);
            for p = 1:numel(pulses) - 1
                R.addEvent(pulses(p).duration, pulses(p).getOnChannels(), pulses(p).nickname);
            end
            if last.duration > lead
                R.addEvent(last.duration - lead, lastCh);   % rotated: the repeat keeps its length
            else
                R.addEvent(last.duration, lastCh);          % too short to give up `lead`: 1 lead longer
            end
            S = R;
        end

        function checkTriggersPerRepeat(obj, S)
            % One repeat of the pulse sequence must fire exactly as many triggers as a block
            % waits for, or the blocks and the repeats drift apart.
            pulses = S.getPulses();
            on = false(1, numel(pulses));
            for p = 1:numel(pulses)
                on(p) = any(strcmp(cellstr(pulses(p).getOnChannels()), 'trigger'));
            end
            nSeq = sum(diff([0, on]) == 1);
            [~, ~, trg] = obj.awgBlock(obj.awgPlan, 1, 1);
            nBlock = nnz(trg);
            if nSeq ~= nBlock
                obj.sendError(sprintf(['One repeat of the pulse sequence fires %d AWG trigger(s), but a ' ...
                    'block waits for %d. They must match.'], nSeq, nBlock));
            end
        end

        function assignAndArm(obj)
            for c = 1:obj.nChannels
                obj.AWG.assignSequence(obj.seqAssetIndex(c), obj.activeChannels(c));
            end
            obj.AWG.Run();
        end

        function perform(obj)
            if obj.useSequenceWalk
                obj.performWalk();
            else
                obj.performClassic();
            end
        end

        function performWalk(obj)
            % One average as runsPerAverage pg.runs of passesPerRunUsed passes.
            pg = getObjByName(PulseGenerator.NAME);
            spcm = getObjByName(Spcm.NAME);
            tracker = getObjByName(Tracker.NAME);
            if isempty(tracker); throwBaseObjException(Tracker.NAME); end
            awg = obj.AWG;
            N = obj.getTotalNumberOfParams();
            nDet = obj.detectionPeriodsPerRepeat;
            P = obj.passesPerRunUsed;
            nRuns = obj.runsPerAverage;
            st = struct('runs', nRuns, 'passes', P, 'retries', 0, 'rearms', 0, 'newOrderSeconds', 0, ...
                        'runSeconds', 0, 'positionSeconds', 0, 'seconds', 0);
            tAvg = tic;

            % Start on block 1. Right after a load the AWG is already armed there.
            if ~obj.walkOrderFresh
                t = tic;
                if obj.newOrderEveryAverage
                    obj.uploadWalkSequence(randperm(N));
                    obj.stampLoad();
                    st.newOrderSeconds = toc(t);
                else
                    awg.Stop(); awg.Run();
                    st.rearms = st.rearms + 1;
                end
            end
            obj.walkOrderFresh = false;

            raw = nan(nDet, N, nRuns * P);
            passesDone = 0;
            opts = obj.walkReduceOptions(spcm);
            for r = 1:nRuns
                if obj.checkEmergencyStop(); return; end
                ok = false;
                for trial = 1:obj.MAX_TRIALS
                    try
                        if r > 1 && isequal(awg.stepQuerySupported, false)
                            awg.Stop(); awg.Run();          % no position query: re-arm every run
                            st.rearms = st.rearms + 1;
                        end
                        t = tic;
                        data = obj.getRawData(pg, spcm);
                        st.runSeconds = st.runSeconds + toc(t);
                        t = tic;
                        obj.checkWalkPosition();
                        st.positionSeconds = st.positionSeconds + toc(t);
                        raw(:, :, passesDone + (1:P)) = walkUnscramble(data, nDet, obj.walkWarmupTriggers, N, P, obj.walkOrder);
                        passesDone = passesDone + P;
                        ok = true;
                        break
                    catch err
                        st.retries = st.retries + 1;
                        fprintf('Walk run %d of %d failed (try %d): %s\n', r, nRuns, trial, obj.shortMessage(err));
                        try spcm.stopExperimentCount; catch; end
                        try
                            awg.Stop(); awg.Run();          % the next try starts on block 1
                            st.rearms = st.rearms + 1;
                        catch err2
                            fprintf('  re-arming failed too: %s\n', obj.shortMessage(err2));
                        end
                    end
                end
                if ~ok
                    obj.walkStats = st;
                    obj.emergencyStop;
                    return
                end

                usable = min(passesDone, obj.repeats);
                [sig, err] = walkReduce(raw(:, :, 1:usable), nDet, N, opts);
                obj.signal(:, :, obj.currIter) = sig;
                obj.sterr(:, :, obj.currIter) = err;
                obj.publishSignal();
                obj.currParamIter = min(N, round(N * usable / obj.repeats));
                if r == 1 || mod(r, 5) == 0 || r == nRuns
                    obj.sendEventParamIterationDone();
                end

                % Tracking once per run, on the sweep's mean reference
                if obj.isTracking && r < nRuns
                    if obj.checkEmergencyStop(); return; end
                    if tracker.compareReference(mean(sig(2, :)), mean(err(2, :)), ...
                            Tracker.REFERENCE_TYPE_KCPS, obj.trackThreshhold)
                        tracker.trackUsing(TrackablePosition.NAME, obj);
                        obj.prepare();                      % re-arms on block 1
                    end
                end
            end
            st.seconds = toc(tAvg);
            obj.walkStats = st;
            fprintf(['Walk average %d: %d run(s) x %d passes in %.1f s (pg.run + read %.1f s, position ' ...
                'checks %.2f s, new order %.2f s); %d retries, %d re-arms.\n'], obj.currIter, nRuns, P, ...
                st.seconds, st.runSeconds, st.positionSeconds, st.newOrderSeconds, st.retries, st.rearms);
        end

        function msg = shortMessage(~, err)
            % The error's message without a stack trace (a Java exception's message carries
            % its whole trace)
            lines = strtrim(splitlines(string(err.message)));
            lines = lines(lines ~= "" & ~startsWith(lines, "at "));
            msg = char(strjoin(lines(1:min(2, end)), ' '));
        end

        function checkWalkPosition(obj)
            % After a pg.run every active channel must be parked on step 1: the run then
            % received exactly its triggers (walk, and classic, whose blocks with two halves
            % would otherwise swap them unnoticed). The reading can trail pg.run by ~150 ms, so
            % it is polled for up to POSITION_TIMEOUT. Without a step query the check is
            % skipped (and performWalk re-arms before every run instead).
            awg = obj.AWG;
            t = tic;
            for ch = obj.activeChannels
                step = awg.sequencerStep(ch);
                while step ~= 1 && ~isnan(step) && toc(t) < obj.POSITION_TIMEOUT
                    pause(0.01);
                    step = awg.sequencerStep(ch);
                end
                if isnan(step) && isequal(awg.stepQuerySupported, false)
                    return
                end
                if step ~= 1
                    error('NVLab:walkMisaligned', ['AWG output %d is parked on step %g after the run, ' ...
                        'not step 1: a trigger was lost or extra'], ch, step);
                end
            end
        end

        function performClassic(obj)
            % One average, one point at a time in random order.
            pg = getObjByName(PulseGenerator.NAME);
            spcm = getObjByName(Spcm.NAME);
            tracker = getObjByName(Tracker.NAME);
            if isempty(tracker); throwBaseObjException(Tracker.NAME); end
            N = obj.getTotalNumberOfParams();
            for i = randperm(N)
                if obj.currIter <= size(obj.signal, 3) && any(obj.signal(:, i, obj.currIter) ~= 0)
                    continue                                % measured before a pause
                end
                ok = false;
                for trial = 1:obj.MAX_TRIALS
                    if obj.checkEmergencyStop(); return; end
                    try
                        obj.classicPointSetup(pg, i);
                        for c = 1:obj.nChannels
                            obj.AWG.assignSequence(obj.indexSeq(c, i), obj.activeChannels(c));
                        end
                        obj.AWG.Run();                      % an assign stops the AWG
                        data = obj.getRawData(pg, spcm);
                        obj.checkWalkPosition();            % exactly its triggers (two per repeat with two halves)
                        [sig, err] = obj.processData(data);
                        obj.signal(:, i, obj.currIter) = sig;
                        obj.sterr(:, i, obj.currIter) = err;
                        ok = true;
                        obj.currParamIter = obj.currParamIter + 1;
                        if obj.currParamIter == 1 || mod(obj.currParamIter, 5) == 0 || obj.currParamIter == N
                            obj.sendEventParamIterationDone();
                        end
                        if obj.isTracking && tracker.compareReference(sig(2), err(2), ...
                                Tracker.REFERENCE_TYPE_KCPS, obj.trackThreshhold)
                            tracker.trackUsing(TrackablePosition.NAME);
                            obj.prepare();
                        end
                        break
                    catch e
                        fprintf('Point %d failed (try %d): %s\n', i, trial, obj.shortMessage(e));
                        try spcm.stopExperimentCount; catch; end
                    end
                end
                if ~ok
                    obj.emergencyStop;
                    return
                end
            end
            obj.publishSignal();
        end

        function opts = walkReduceOptions(obj, spcm)
            % What walkReduce needs to reduce exactly as processData does.
            opts.hasPhotodiode = spcm.hasPhotodiode;
            opts.detectionWithGI = false;
            opts.GIgain = 1;
            if opts.hasPhotodiode && isprop(spcm, 'detectionWithGI')
                opts.detectionWithGI = logical(spcm.detectionWithGI);
                if opts.detectionWithGI && isprop(spcm, 'GIgain')
                    opts.GIgain = spcm.GIgain;
                end
            end
            opts.detectionDuration = obj.detectionDuration;
            opts.referenceDetectionDuration = obj.referenceDetectionDuration;
        end

        function wrapUp(obj)
            obj.wrapUpInternal();
        end
    end
end
