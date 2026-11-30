classdef AWGExpEcho < ExperimentAWGWalk
    %AWGEXPECHO Spin echo (Hahn, or a CPMG/XY train): pi/2, cycles x (tau, pi, tau), pi/2.
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. This class only describes the physics.
    %
    % AWG, per output: a few fixed waveforms, and tau as the repeat count of a zero step.
    %   base      the zero step: min(0.5 us, tau(1), the smallest tau step), at least 2400
    %             samples at full rate, rounded up to whole MW periods. The sample rate is
    %             set so `base` is whole samples, and tau is snapped up to whole `base`
    %             (obj.tau holds the snapped list after a run; equal neighbours are dropped).
    %   first     the output's zero pad, then the first pi/2, phased to end on the carrier's
    %             phase at its end, so the steps after it stay coherent
    %   pi        2*base long with a pi pulse (piTime) in the middle, about X or Y
    %             (pulsePhase, repeated over the cycles)
    %   last      the second pi/2, then zeros; `lastRef` has it shifted by pi
    % Block per tau: [first, (zero x n, pi, zero x n) x cycles, last] with n = tau/base - 1,
    % so pi pulses are 2*tau apart; with doubleMeasurement the same again ending on lastRef,
    % each half waiting for its trigger.
    %
    % Pulse generator, per half: AWG trigger, the MW gate open for the LONGEST tau's pulse
    % train (in walk mode it cannot change between points; the AWG waveform defines the
    % pulses, zeros after them), lastDelay, detection, initialisation, then the reference
    % (balancedSequence: after a dark copy of trigger, gate and lastDelay). Classic mode
    % shortens the gate to each tau (and pads lastDelay when constantTime).
    %
    % The x axis is the total evolution 2*tau*cycles; tau is on the top axis. Detection rows:
    % 1-2 |1> (signal, reference), 3-4 |0>. signalParam is |1>, signalParam2 |0>; the
    % alternate view is |0> - |1>.

    properties (Constant)
        NAME = 'AWG Echo';
        MAX_BASE = 0.5          % us, the longest zero step
        GATE_TESTED = 240       % us of excess gate echoGateTest found harmless
    end

    properties
        tau                     % (us) half the spacing between pi pulses
        pulsePhase              % 'X'/'Y' per pi pulse, repeated over the cycles ('XYXYYXYX' = XY8)
        cycles                  % number of pi pulses; 1 = Hahn echo
        doubleMeasurement       % logical. Also measure the |0> projection (second half)
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: echoFitRobust (see ExpFit)
            spec = ExpFit.echo(obj);
        end

        function names = rawWindowNames(~, ~)
            % Rows of obj.signal, for the window's raw view
            names = {'|1> signal', '|1> reference', '|0> signal', '|0> reference'};
        end

        function obj = AWGExpEcho(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpEcho.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'taus';
            obj.repeats = 5000;
            obj.averages = 10;
            obj.frequency = 2766;                   % MHz
            obj.amplitude = -15;                    % dBm
            obj.tau = 0.2:1:300;                    % us
            obj.halfPiTime = 0.0180;                % us
            obj.piTime = 0.0367;                    % us
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.pulsePhase = 'Y';
            obj.cycles = 1;
            obj.constantTime = false;
            obj.doubleMeasurement = true;
            obj.detectionDuration = 0.5;            % us
            obj.referenceDetectionDuration = 0.5;   % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Time', [], [], StringHelper.MICROSEC, obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_ECHO;     % the x axis is 2*tau*cycles
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.plotYLabelAlternate = ExpPlotStyle.Y_CONTRAST;   % alternateSignal = |0> - |1>
            obj.displayType2 = ExpPlotStyle.VIEW_DIFFERENCE;   % the view's button: what it shows
            obj.topParam = ExpParamDoubleVector(StringHelper.TAU, [], [], StringHelper.MICROSEC, obj.NAME);
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|1>');
            obj.signalParam2 = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|0>');
        end

        function set.tau(obj, v)
            checkTimeVector(obj, v);
            obj.tau = v;
            obj.changeFlag = true;
        end

        function set.pulsePhase(obj, v)
            checkPhases(obj, v);
            obj.pulsePhase = v;
            obj.changeFlag = true;
        end

        function set.cycles(obj, v)
            if ~ValidationHelper.isValuePositiveInteger(v)
                obj.sendError('cycles must be a positive integer (the number of pi pulses)');
            end
            obj.cycles = v;
            obj.changeFlag = true;
        end

        function set.doubleMeasurement(obj, v)
            checkBoolean(obj, v);
            obj.doubleMeasurement = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = length(obj.tau);
        end
    end

    methods (Access = protected)
        function parts = awgLoadParts(obj)
            parts = struct();
            parts.tau = obj.tau;
            parts.frequency = obj.frequency;
            parts.halfPiTime = obj.halfPiTime;
            parts.piTime = obj.piTime;
            parts.pulsePhase = obj.pulsePhase;
            parts.cycles = obj.cycles;
            parts.doubleMeasurement = logical(obj.doubleMeasurement);
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            f0 = obj.frequency;
            tau = obj.tau;

            % The zero step, and the sample rate that makes it whole samples. The 1e-9 keeps
            % both roundings idempotent: an already snapped value must not move up a step.
            base = min([obj.MAX_BASE, tau(1), diff(tau)]);
            base = max(base, awg.MIN_WAVEFORM_LENGTH / awg.MAX_SAMPLE_RATE);
            base = ceil(base * f0 - 1e-9) / f0;                 % whole MW periods
            awg.ChangeSampleRate(base);
            minWave = awg.minWaveformDuration;
            obj.halfPiTime = obj.RoundDurationByFrequencies(obj.halfPiTime, awg.SampleRate);  % whole samples
            h = obj.halfPiTime;
            tp = obj.piTime;

            tau = ceil(tau / base - 1e-9) * base;               % whole zero steps, rounded up
            while any(diff(tau) == 0)
                tau(find(diff(tau) == 0, 1)) = [];
            end
            obj.tau = tau;
            fprintf('Echo: tau snapped up to whole %.6f us steps (%d points).\n', base, numel(tau));

            A = awg.MaxNormPowerAllowed;
            w = 2*pi*f0;
            [pre, phase] = obj.channelsDifference();          % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            nCh = obj.nChannels;
            isX = obj.pulsePhase == 'X';
            isX = repmat(isX, 1, ceil(obj.cycles / numel(isX)));
            isX = isX(1:obj.cycles);
            cpt = 2*base;                                       % the pi waveform's length

            plan = struct();
            plan.tau = tau;
            plan.halfPiTime = h;
            plan.double = logical(obj.doubleMeasurement);
            plan.nZero = round(tau / base) - 1;                 % round: tau/base is k +- 1e-15
            plan.zero = awg.AddWaveformByFunction(@(t) 0*t, base, 0);
            plan.first = zeros(1, nCh);
            plan.last = zeros(1, nCh);
            plan.lastRef = zeros(1, nCh);
            plan.pi = zeros(nCh, obj.cycles);
            for c = 1:nCh
                p0 = pre(c);
                phaseEnd = w * (p0 + h) + phase(c);
                f = @(t) A(c) * (p0 <= t & t < p0 + h) .* cos(w*t - phaseEnd);
                plan.first(c) = awg.AddWaveformByFunction(f, p0 + h, 0, 0);
                f = @(t) A(c) * (0 <= t & t < h) .* cos(w*t - phase(c));
                plan.last(c) = awg.AddWaveformByFunction(f, minWave + h, 0, 1);
                if plan.double
                    f = @(t) A(c) * (0 <= t & t < h) .* cos(w*t - phase(c) + pi);
                    plan.lastRef(c) = awg.AddWaveformByFunction(f, minWave + h, 0, 1);
                end
                inPulse = @(t) (cpt/2 - tp/2) <= t & t < (cpt/2 + tp/2);
                if any(isX)
                    f = @(t) A(c) * inPulse(t) .* cos(w*t - phase(c));
                    plan.pi(c, isX) = awg.AddWaveformByFunction(f, cpt, 0, 0);
                end
                if any(~isX)
                    f = @(t) A(c) * inPulse(t) .* cos(w*t - phase(c) + pi/2);
                    plan.pi(c, ~isX) = awg.AddWaveformByFunction(f, cpt, 0, 0);
                end
            end
        end

        function applyPlan(obj, plan)
            obj.tau = plan.tau;
            obj.halfPiTime = plan.halfPiTime;
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % Per half: [first, (zero x n, pi, zero x n) x cycles, last]; the engine merges the
            % two zero steps between pi pulses into one
            n = plan.nZero(i);
            k = size(plan.pi, 2);
            body = [repmat(plan.zero, 1, k); plan.pi(c, :); repmat(plan.zero, 1, k)];
            bodyRpt = repmat([n; 1; n], 1, k);
            wav = [plan.first(c), body(:)', plan.last(c)];
            rpt = [1, bodyRpt(:)', 1];
            trg = [1, zeros(1, numel(rpt) - 1)];
            if plan.double
                wav = [wav, plan.first(c), body(:)', plan.lastRef(c)];
                rpt = [rpt, rpt];
                trg = [trg, trg];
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
            % The longest tau's pulse train, up to whole PulseStreamer ns
            train = @(t) 2*t*obj.cycles + 2*obj.halfPiTime;
            gate = ceil(train(max(obj.tau)) * 1e3 - 1e-6) / 1e3;
            if obj.useSequenceWalk && gate - train(min(obj.tau)) > obj.GATE_TESTED
                fprintf(['Echo walk: the MW gate stays open up to %.0f us after the pulses (shortest ' ...
                    'tau); echoGateTest found up to %d us harmless.\n'], gate - train(min(obj.tau)), obj.GATE_TESTED);
            end

            S = Sequence;
            for k = 1:1 + obj.doubleMeasurement
                S.addEvent(obj.smallDelay,              '');
                S.addEvent(obj.AWG.TRIG_DURATION,       [triggers, MW]);                % AWG trigger
                S.addEvent(gate,                        MW,             '2tau');        % the pulse train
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
                    S.addEvent(gate,                    '',             '2tau');
                    S.addEvent(obj.smallDelay,          '');
                    S.addEvent(obj.lastDelay,           '',             'lastDelay');
                    S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                    S.addEvent(initDuration,            'greenLaser');
                end
            end
        end

        function x = sweepAxis(obj)
            % The total evolution; tau itself goes on the top axis
            obj.topParam.value = obj.tau;
            x = 2*obj.tau*obj.cycles;
        end

        function classicPointSetup(obj, pg, i)
            % Classic: the gate follows this tau; constantTime keeps the repeat length fixed
            train = 2*obj.tau(i)*obj.cycles + 2*obj.halfPiTime;
            pg.changeSequence('2tau', 'duration', train);
            if obj.constantTime
                maxTrain = 2*max(obj.tau)*obj.cycles + 2*obj.halfPiTime;
                pg.changeSequence('lastDelay', 'duration', obj.lastDelay + maxTrain - train);
            end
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
