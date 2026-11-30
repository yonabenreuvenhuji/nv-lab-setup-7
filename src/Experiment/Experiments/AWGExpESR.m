classdef AWGExpESR < ExperimentAWGWalk
    %AWGEXPESR CW ESR (electron spin resonance): laser and microwave on together, swept over
    %frequency; the fluorescence with MW over the fluorescence without.
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. This class only describes the physics.
    %
    % Pulse generator, per repeat: the laser is on throughout. Signal window with the MW
    % switch open (the AWG trigger at its start), delayBetweenDetections of laser, the
    % reference window with the switch closed, delayBetweenDetections of laser.
    %
    % AWG, per frequency and output: a zero pad that waits for the trigger (the output's share
    % of timeDelay), then a short cosine of whole MW cycles (seamlessCycles: the fewest cycles
    % over 2520 samples whose loop seam is smallest) looped to last detectionDuration +
    % mwPadding. The MW switch decides when the MW reaches the NVs; the burst only has to
    % outlast the signal window and stop before the reference window. So the padding is capped
    % at delayBetweenDetections - 2 us (never below 1 us).
    %
    % loadJsonParams sets the window from the json's tauPol (setCwWindow): the json's
    % detectionDuration and laserInitializationDuration are the pulsed values.

    properties (Constant)
        NAME = 'AWG ESR'
        ZERO_FIELD_SPLITTING = 2.87e3   % MHz
    end

    properties
        delayBetweenDetections          % (us) laser only, after each window
        mwPadding = 5                   % (us) the AWG burst lasts detectionDuration + this
    end

    properties (SetAccess = protected)
        mwPaddingUsed = []              % (us) the padding the last run used (capped by the gap)
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: esrFitRobust (see ExpFit)
            spec = ExpFit.esr(obj);
        end

        function obj = AWGExpESR(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpESR.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'frequencies';
            obj.repeats = 100;
            obj.averages = 1000;
            obj.frequency = obj.ZERO_FIELD_SPLITTING + (-2 : 2 : 2);     % MHz
            obj.amplitude = -25 + [6 0];            % dBm
            obj.detectionDuration = 500;            % us
            obj.referenceDetectionDuration = 500;   % us
            obj.laserInitializationDuration = 10;   % us; not used by CW ESR
            spcm = getObjByName(Spcm.NAME);
            if isa(spcm, 'PhotoDiodeDigitizerNiDaqControlled')
                obj.delayBetweenDetections = 10;
            else
                obj.delayBetweenDetections = 0;
            end
            obj.detectionPeriodsPerRepeat = 2;

            obj.displayType2 = 'Raw signal (kcps)';   % the window shows 'Raw signal (V)' with the photodiode (Spcm.localiseUnits)
            obj.isPlotAlternateAvailable = true;
            obj.isPlotRawAvailable = false;           % the alternate view already is the raw one
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Frequency', [], [], 'MHz', obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_FREQUENCY;
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, 'Normal');
        end

        function set.mwPadding(obj, v)
            if ~isnumeric(v) || ~isscalar(v) || ~(v >= 1)
                obj.sendError(['mwPadding must be at least 1 us: the burst has to outlast the ' ...
                    'signal window by the loop rounding (up to ~0.25 us) and the trigger timing']);
            end
            obj.mwPadding = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = length(obj.frequency);
        end

        function loadJsonParams(obj, params, jsonLocation)
            % As Experiment.loadJsonParams, then replaces the json's detectionDuration (the
            % PULSED value) with the CW window. Set detectionDuration after this call to
            % override it.
            if ~exist('params', 'var'); params = 'all'; end
            if ~exist('jsonLocation', 'var'); jsonLocation = ''; end
            loadJsonParams@ExperimentAWGWalk(obj, params, jsonLocation);
            if ~iscell(params); params = {params}; end
            if any(ismember(lower(params), lower({'all', 'detectionDuration', ...
                    'referenceDetectionDuration', 'laserInitializationDuration'})))
                obj.setCwWindow(jsonLocation);
            end
        end

        function setCwWindow(obj, jsonLocation)
            % Both windows from esrWindowPick: 10 x tauPol from the json, rounded up to a round
            % value (150 us with the 2026-11-23 json); 150 us if that fails.
            if ~exist('jsonLocation', 'var'); jsonLocation = ''; end
            try
                w = esrWindowPick(struct('quiet', true, 'jsonLocation', jsonLocation, ...
                    'laserInit', obj.effectiveMwPadding(), ...      % esrWindowPick's name for the padding
                    'delayBetweenDetections', obj.delayBetweenDetections, ...
                    'frequency', mean(obj.frequency))).detectionDuration;
            catch err
                w = 150;
                obj.sendWarning(sprintf('esrWindowPick failed (%s). CW window set to %g us.', ...
                    err.message, w));
            end
            obj.detectionDuration = w;
            obj.referenceDetectionDuration = w;
            fprintf('CW ESR window: detectionDuration %g us, MW padding %g us\n', w, obj.effectiveMwPadding());
        end
    end

    methods (Access = protected)
        function pad = effectiveMwPadding(obj)
            % mwPadding, but ending at least 2 us before the reference window opens (more
            % than the 1.4 us trigger lead plus the loop rounding), and never under 1 us.
            pad = max(1, min(obj.mwPadding, obj.delayBetweenDetections - 2));
        end

        function parts = awgLoadParts(obj)
            parts = struct();
            parts.frequency = obj.frequency;
            parts.detectionDuration = obj.detectionDuration;
            parts.mwPadding = obj.effectiveMwPadding();
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;   % fixed, so the upload never depends on what ran before
            A = awg.MaxNormPowerAllowed;
            f = obj.frequency;
            N = numel(f);
            nCh = obj.nChannels;
            [padTime, delayPhase] = obj.delayPads(f);
            phase = delayPhase + obj.channelPhaseRadians()';
            burstTime = obj.detectionDuration + obj.effectiveMwPadding();
            minSamples = 1.05 * awg.MIN_WAVEFORM_LENGTH;

            plan = struct();
            plan.pad = zeros(1, nCh);
            for c = 1:nCh
                plan.pad(c) = awg.AddWaveformByFunction(@(t) 0*t, padTime(c), 0, 1);
            end
            plan.burst = zeros(nCh, N);
            plan.nSegments = zeros(1, N);
            for i = 1:N
                segment = obj.seamlessCycles(f(i), minSamples, 4000) / f(i);
                plan.nSegments(i) = round(burstTime / segment);
                w = 2*pi*f(i);
                for c = 1:nCh
                    wave = @(t) A(c) * (0 <= t & t < segment) .* cos(w*t - phase(c, i));
                    plan.burst(c, i) = awg.AddWaveformByFunction(wave, segment, 0, 1);
                end
            end
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % [zero pad (trigger), burst segment x nSegments]
            wav = [plan.pad(c), plan.burst(c, i)];
            rpt = [1, plan.nSegments(i)];
            trg = [1, 0];
        end

        function S = pulseSequence(obj)
            obj.detectionPeriodsPerRepeat = 2;
            obj.mwPaddingUsed = obj.effectiveMwPadding();
            if obj.mwPaddingUsed ~= obj.mwPadding
                fprintf(['CW ESR: MW padding %g us, not mwPadding = %g us: delayBetweenDetections ' ...
                    '= %g us leaves no more.\n'], obj.mwPaddingUsed, obj.mwPadding, obj.delayBetweenDetections);
            end
            MW = obj.mwGateChannels();
            if obj.seperatedTrigger
                triggers = {'trigger', 'trigger2'};
            else
                triggers = {'trigger'};
            end
            trig = obj.AWG.TRIG_DURATION;
            gap = obj.delayBetweenDetections;

            S = Sequence;
            S.addEvent(trig,                           [{'greenLaser'}, triggers, MW]);       % AWG trigger
            S.addEvent(obj.detectionDuration - trig,   [{'greenLaser'}, MW, {'detector'}]);   % signal
            S.addEvent(gap,                            {'greenLaser'});
            S.addEvent(trig,                           {'greenLaser'});
            S.addEvent(obj.detectionDuration - trig,   {'greenLaser', 'detector'});           % reference
            S.addEvent(gap,                            {'greenLaser'});
        end

        function x = sweepAxis(obj)
            x = obj.frequency;
        end

        function [value, sterr] = getRatioDistributionValues(obj, S1, S2, S1sterr, S2sterr)
            % The ratio per average first, where slow drift of the light level cancels, then
            % combined across averages (ratioAcrossAverages). Experiment's version combines
            % S1 and S2 first and charges level drift to the error bars.
            [value, sterr] = ratioAcrossAverages(S1, S2, S1sterr, S2sterr, obj.getTotalNumberOfParams());
        end

        function params = alternateSignal(obj)
            % The signal and reference windows themselves.
            if obj.currIter == 0
                params = ExpResultDoubleVector('fluorescence', [], [], Spcm.signalUnits(), obj.NAME);
                return
            end
            S1 = squeeze(obj.signal(1, :, 1:obj.currIter));
            S1sterr = squeeze(obj.sterr(1, :, 1:obj.currIter));
            S2 = squeeze(obj.signal(2, :, 1:obj.currIter));
            S2sterr = squeeze(obj.sterr(2, :, 1:obj.currIter));
            if obj.currIter ~= 1
                S1sterr = obj.getCombinedSterr(S1, S1sterr);
                S2sterr = obj.getCombinedSterr(S2, S2sterr);
                S1 = mean(S1, 2);
                S2 = mean(S2, 2);
            end
            dataParam = ExpResultDoubleVector('fluorescence', S1, S1sterr, Spcm.signalUnits(), obj.NAME, 'With MW');
            dataParam2 = ExpResultDoubleVector('fluorescence', S2, S2sterr, Spcm.signalUnits(), obj.NAME, 'Without MW');
            params = {dataParam, dataParam2, {'yParam', 'yParam2'}};
        end
    end
end
