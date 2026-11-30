classdef AWGExpRamsey < ExperimentAWGWalk
    %AWGEXPRAMSEY Ramsey: two pi/2 pulses tau apart, then readout, for every tau.
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. This class only describes the physics.
    %
    % AWG, per output and tau: one waveform holding both pi/2 pulses (halfPiTime each, tau
    % apart, after the output's zero pad), then zeros. The second pulse continues the first
    % one's phase, so it rotates the spin back to |1> (signal half). With doubleMeasurement a
    % second waveform, its second pulse shifted by pi, rotates it to |0> (second half); each
    % half waits for its own trigger.
    %
    % Pulse generator, per half: AWG trigger, the MW gate open for the LONGEST tau plus both
    % pulses (in walk mode it cannot change between points; the AWG waveform defines the
    % pulses, zeros after them), lastDelay, detection, initialisation, then the reference
    % (balancedSequence: after a dark copy of the trigger, gate and lastDelay timing). Classic
    % mode shortens the gate to each tau (and pads lastDelay when constantTime).
    %
    % Detection rows: 1-2 |1> (signal, reference), 3-4 |0>. signalParam is |1>,
    % signalParam2 |0>; the alternate view is |0> - |1>.

    properties (Constant)
        NAME = 'AWG Ramsey';
    end

    properties
        tau                     % (us) free evolution between the two pi/2 pulses
        doubleMeasurement       % logical. Also measure the |0> projection (second half)
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: ramseyFitRobust (see ExpFit)
            spec = ExpFit.ramsey(obj);
        end

        function names = rawWindowNames(~, ~)
            % Rows of obj.signal, for the window's raw view
            names = {'|1> signal', '|1> reference', '|0> signal', '|0> reference'};
        end

        function obj = AWGExpRamsey(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpRamsey.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'taus';
            obj.repeats = 5000;
            obj.averages = 10;
            obj.frequency = 2687;                   % MHz
            obj.amplitude = -15;                    % dBm
            obj.tau = 0.001:0.01:2;                 % us
            obj.halfPiTime = 0.0198;                % us
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.AWGorSRSswitch = 0;
            obj.constantTime = false;
            obj.doubleMeasurement = true;
            obj.detectionDuration = 0.5;            % us
            obj.referenceDetectionDuration = 0.5;   % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Time', [], [], StringHelper.MICROSEC, obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_RAMSEY;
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
            parts.doubleMeasurement = logical(obj.doubleMeasurement);
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;
            minWave = awg.minWaveformDuration;
            obj.halfPiTime = obj.RoundDurationByFrequencies(obj.halfPiTime, awg.SampleRate);  % whole samples
            h = obj.halfPiTime;
            A = awg.MaxNormPowerAllowed;
            w = 2*pi*obj.frequency;
            [pre, phase] = obj.channelsDifference();      % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            nCh = obj.nChannels;
            N = numel(obj.tau);

            plan = struct();
            plan.halfPiTime = h;
            plan.double = logical(obj.doubleMeasurement);
            plan.signal = zeros(nCh, N);
            plan.second = zeros(nCh, N);
            for c = 1:nCh
                p0 = pre(c);
                for i = 1:N
                    ti = obj.tau(i);
                    len = p0 + 2*h + ti + minWave;
                    % (sums written as in the original: a pulse edge can fall exactly on a sample)
                    f = @(t) A(c) * ((p0 <= t & t < p0 + h) .* cos(w*t - phase(c)) + ...
                                     (p0 + h + ti <= t & t < p0 + 2*h + ti) .* cos(w*t - phase(c)));
                    plan.signal(c, i) = awg.AddWaveformByFunction(f, len, 0, 1);
                    if plan.double
                        f = @(t) A(c) * ((p0 <= t & t < p0 + h) .* cos(w*t - phase(c)) + ...
                                         (p0 + h + ti <= t & t < p0 + 2*h + ti) .* cos(w*t - phase(c) + pi));
                        plan.second(c, i) = awg.AddWaveformByFunction(f, len, 0, 1);
                    end
                end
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
            % The longest tau plus both pulses, up to whole PulseStreamer ns
            gate = ceil((max(obj.tau) + 2*obj.halfPiTime) * 1e3 - 1e-6) / 1e3;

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
                    S.addEvent(max(obj.tau),            '',             'MW');
                    S.addEvent(obj.smallDelay,          '');
                    S.addEvent(obj.lastDelay,           '',             'lastDelay');
                    S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                    S.addEvent(initDuration,            'greenLaser');
                end
            end
        end

        function x = sweepAxis(obj)
            x = obj.tau;
        end

        function classicPointSetup(obj, pg, i)
            % Classic: the gate follows this tau; constantTime keeps the repeat length fixed
            pg.changeSequence('tau', 'duration', obj.tau(i) + 2*obj.halfPiTime);
            if obj.constantTime
                maxLastDelay = obj.lastDelay + max(obj.tau) + 2*obj.halfPiTime;
                pg.changeSequence('lastDelay', 'duration', maxLastDelay - obj.tau(i));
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
