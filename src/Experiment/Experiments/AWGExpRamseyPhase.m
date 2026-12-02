classdef AWGExpRamseyPhase < ExperimentAWGWalk
    %AWGEXPRAMSEYPHASE Ramsey at ONE tau, sweeping the phase of the second pi/2 pulse.
    %
    % For DC magnetometry (notes/sensitivity.md): at fixed tau the signal is
    %       S(theta) = m + A cos(theta - theta0)
    % whatever the detuning and the 14N hyperfine lines, and a static field B along the NV axis
    % enters exactly as theta + 2*pi*gamma*B*tauEff, tauEff = tau + 4*halfPiTime/pi (square
    % pi/2 pulses). So the sweep's amplitude A is the largest slope dS/dtheta, and
    % dS/dB = 2*pi*gamma*tauEff*A, measured without moving the field. ramseySensitivity
    % turns a run into a sensitivity.
    %
    % Two uses: a sweep over the circle (the slope), and a parked run at the two max-slope
    % phases, theta0 +- 90 deg, with many averages (the noise). At least two phases: with one,
    % the plotted average across averages comes out wrong (getRatioDistributionValues).
    %
    % On the shared engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. A copy of AWGExpRamsey's physics, not a subclass, so that it
    % saves and reopens under its own NAME.
    %
    % AWG, per output and phase: one waveform holding both pi/2 pulses (halfPiTime each, tau
    % apart, after the output's zero pad), then zeros; the second pulse's carrier is shifted
    % by theta. With doubleMeasurement a second waveform shifts it by theta + pi (the |0>
    % half); each half waits for its own trigger.
    %
    % Pulse generator, per half: as AWGExpRamsey (trigger, MW gate for tau plus both pulses,
    % lastDelay, detection, initialisation, then the reference). The same at every phase, so
    % classic mode changes nothing between points.
    %
    % Detection rows: 1-2 |1> (signal, reference), 3-4 |0>. signalParam is |1>,
    % signalParam2 |0>; the alternate view is |0> - |1>.

    properties (Constant)
        NAME = 'AWG Ramsey Phase';
    end

    properties
        tau                     % (us) free evolution between the two pi/2 pulses, one value
        phases                  % (deg) the second pi/2 pulse's carrier phase, one per point
        doubleMeasurement       % logical. Also measure the |0> projection (second half)
    end

    properties (SetAccess = protected)
        repeatUs = []           % (us) one repeat of the pulse sequence, as last built
    end

    methods
        function names = rawWindowNames(~, ~)
            names = {'|1> signal', '|1> reference', '|0> signal', '|0> reference'};
        end

        function obj = AWGExpRamseyPhase(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpRamseyPhase.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'phases';
            obj.repeats = 5000;
            obj.averages = 10;
            obj.frequency = 2687;                   % MHz
            obj.amplitude = -15;                    % dBm
            obj.tau = 0.46;                         % us: the first 14N hyperfine revival (1/2.16 MHz)
            obj.phases = 0:15:345;                  % deg
            obj.halfPiTime = 0.0198;                % us
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.AWGorSRSswitch = 0;
            obj.constantTime = false;
            obj.doubleMeasurement = true;
            obj.detectionDuration = 0.5;            % us
            obj.referenceDetectionDuration = 0.5;   % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Phase', [], [], 'deg', obj.NAME);
            obj.plotXLabel = 'phase of the second \pi/2  (deg)';
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.plotYLabelAlternate = ExpPlotStyle.Y_CONTRAST;   % alternateSignal = |0> - |1>
            obj.displayType2 = ExpPlotStyle.VIEW_DIFFERENCE;
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|1>');
            obj.signalParam2 = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|0>');
        end

        function set.tau(obj, v)
            if ~(isnumeric(v) && isscalar(v) && isfinite(v) && v > 0)
                error('AWGExpRamseyPhase: tau is one free evolution time in us, > 0.');
            end
            obj.tau = v;
            obj.changeFlag = true;
        end

        function set.phases(obj, v)
            if ~(isnumeric(v) && isvector(v) && numel(v) >= 2 && all(isfinite(v)))
                error(['AWGExpRamseyPhase: phases is a vector of at least two phases in deg ' ...
                       '(to park, give the two max-slope phases, theta0 +- 90).']);
            end
            obj.phases = v(:)';
            obj.changeFlag = true;
        end

        function set.doubleMeasurement(obj, v)
            checkBoolean(obj, v);
            obj.doubleMeasurement = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = numel(obj.phases);
        end
    end

    methods (Access = protected)
        function parts = awgLoadParts(obj)
            parts = struct();
            parts.tau = obj.tau;
            parts.phases = obj.phases;
            parts.frequency = obj.frequency;
            parts.halfPiTime = obj.halfPiTime;
            parts.doubleMeasurement = logical(obj.doubleMeasurement);
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;
            obj.halfPiTime = obj.RoundDurationByFrequencies(obj.halfPiTime, awg.SampleRate);  % whole samples
            h = obj.halfPiTime;
            t2 = obj.tau;
            A = awg.MaxNormPowerAllowed;
            w = 2*pi*obj.frequency;
            [pre, phase] = obj.channelsDifference();      % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            theta = deg2rad(obj.phases);
            nCh = obj.nChannels;
            N = numel(theta);

            plan = struct();
            plan.halfPiTime = h;
            plan.double = logical(obj.doubleMeasurement);
            plan.signal = zeros(nCh, N);
            plan.second = zeros(nCh, N);
            for c = 1:nCh
                p0 = pre(c);
                len = p0 + 2*h + t2 + awg.minWaveformDuration;
                for i = 1:N
                    plan.signal(c, i) = awg.AddWaveformByFunction(pulsePair(theta(i)), len, 0, 1);
                    if plan.double
                        plan.second(c, i) = awg.AddWaveformByFunction(pulsePair(theta(i) + pi), len, 0, 1);
                    end
                end
            end

            function f = pulsePair(th)
                % Both pi/2 pulses of output c, the second with its carrier shifted by th
                f = @(t) A(c) * ((p0 <= t & t < p0 + h) .* cos(w*t - phase(c)) + ...
                                 (p0 + h + t2 <= t & t < p0 + 2*h + t2) .* cos(w*t - phase(c) + th));
            end
        end

        function applyPlan(obj, plan)
            obj.halfPiTime = plan.halfPiTime;
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % One step per half, each waiting for its trigger
            if plan.double
                wav = [plan.signal(c, i), plan.second(c, i)];
                rpt = [1 1];
                trg = [1 1];
            else
                wav = plan.signal(c, i);
                rpt = 1;
                trg = 1;
            end
        end

        function S = pulseSequence(obj)
            obj.detectionPeriodsPerRepeat = 2 * (1 + double(obj.doubleMeasurement));
            obj.isPlotAlternateAvailable = logical(obj.doubleMeasurement);
            initDuration = obj.laserInitializationDuration - obj.detectionDuration;
            MW = obj.mwGateChannels();
            if obj.seperatedTrigger
                triggers = {'trigger', 'trigger2'};
            else
                triggers = {'trigger'};
            end
            % tau plus both pulses, up to whole PulseStreamer ns
            gate = ceil((obj.tau + 2*obj.halfPiTime) * 1e3 - 1e-6) / 1e3;

            S = Sequence;
            for k = 1:1 + obj.doubleMeasurement
                S.addEvent(obj.smallDelay,              '');
                S.addEvent(obj.AWG.TRIG_DURATION,       [triggers, MW]);                % AWG trigger
                S.addEvent(gate,                        MW,             'tau');         % both pi/2 pulses
                S.addEvent(obj.smallDelay,              '');
                S.addEvent(obj.lastDelay,               '',             'lastDelay');
                S.addEvent(obj.detectionDuration,       {'greenLaser', 'detector'});    % detection
                S.addEvent(initDuration,                'greenLaser');                  % initialisation
                if ~obj.balancedSequence
                    S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                    S.addEvent(1,                       'greenLaser');
                else
                    S.addEvent(obj.smallDelay,          '');
                    S.addEvent(obj.AWG.TRIG_DURATION,   '');
                    S.addEvent(obj.tau,                 '',             'MW');
                    S.addEvent(obj.smallDelay,          '');
                    S.addEvent(obj.lastDelay,           '',             'lastDelay');
                    S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                    S.addEvent(initDuration,            'greenLaser');
                end
            end
            obj.repeatUs = S.duration();
        end

        function x = sweepAxis(obj)
            x = obj.phases;
        end

        function publishSignal(obj)
            publishSignal@ExperimentAWGWalk(obj);
            if ~obj.doubleMeasurement
                obj.signalParam2.value = [];
            end
        end

        function dataParam = alternateSignal(obj)
            % |0> - |1>
            if isempty(obj.signalParam2.value)
                dataParam = [];
                return
            end
            N1 = obj.signalParam.value;
            N0 = obj.signalParam2.value;
            sterr = sqrt(obj.signalParam.sterr.^2 + obj.signalParam2.sterr.^2);
            dataParam = ExpResultDoubleVector('FL', N0 - N1, sterr, 'Normalized', obj.NAME);
        end
    end
end
