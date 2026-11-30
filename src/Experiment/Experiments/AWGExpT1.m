classdef AWGExpT1 < ExperimentAWGWalk
    %AWGEXPT1 T1 relaxation: (optionally) a pi pulse, a wait tau, then readout, for every tau.
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk) in classic mode only: tau is a wait in
    % the pulse generator's sequence, which cannot change between walk blocks. Per point the
    % engine sets the wait (classicPointSetup), assigns, arms and runs.
    %
    % AWG, per output, the same for every tau: the zero pad (the output's share of
    % timeDelay), then piTime of MW and zeros. With doubleMeasurement the block is two
    % halves, each waiting for its trigger: [pad, no pulse] then [pad, pi].
    %
    % Pulse generator, per half: AWG trigger, the wait tau (mwGateMode: when the MW switch is
    % open), lastDelay, detection, initialisation, reference detection, 1 us of laser.
    %   mwGateMode 'tau'    open for the whole wait (the historical sequence)
    %              'pulse'  open for mwHoldUs only (default: covers what the AWG plays),
    %                       then closed for the rest of the wait
    %              'all'    open through the wait and lastDelay; with constantTime the open
    %                       time is the same at every tau (t1GateTest's third arm)
    %
    % Detection rows: 1-2 |0> (the half without the pulse: signal, reference), 3-4 |1>.
    % signalParam is |0>, signalParam2 |1>; the alternate view is |0> - |1>. Without
    % doubleMeasurement the only half is the pi one, so signalParam then holds |1>.

    properties (Constant)
        NAME = 'AWG T1';
    end

    properties
        tau                     % (us) wait after the pi pulse
        doubleMeasurement       % logical. Also measure without the pulse (first half)
        mwGateMode = 'tau'      % 'tau' | 'pulse' | 'all': when the MW switch is open (see above)
        mwHoldUs = []           % (us) switch open time in 'pulse' mode; [] = what the AWG plays + 0.1
    end

    properties (SetAccess = protected)
        mwGateOpenUs            % (us) switch open time per half at the longest tau, last run
        mwHoldUsed              % (us) the hold the last run used ('pulse' mode)
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: t1FitRobust (see ExpFit)
            spec = ExpFit.t1(obj);
        end

        function names = rawWindowNames(~, ~)
            % Rows of obj.signal, for the window's raw view
            names = {'|0> signal', '|0> reference', '|1> signal', '|1> reference'};
        end

        function obj = AWGExpT1(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpT1.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'taus';
            obj.useSequenceWalk = false;            % see the class comment
            obj.repeats = 100;
            obj.averages = 10;
            obj.frequency = 2687;                   % MHz
            obj.amplitude = -15;                    % dBm
            obj.tau = 10:100:3000;                  % us
            obj.piTime = 0.035;                     % us
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.AWGorSRSswitch = 0;
            obj.constantTime = false;
            obj.doubleMeasurement = true;
            obj.detectionDuration = 0.5;            % us
            obj.referenceDetectionDuration = 0.5;   % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Time', [], [], StringHelper.MICROSEC, obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_T1;
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.plotYLabelAlternate = ExpPlotStyle.Y_CONTRAST;   % alternateSignal = |0> - |1>
            obj.displayType2 = ExpPlotStyle.VIEW_DIFFERENCE;   % the view's button: what it shows
            obj.topParam = ExpParamDoubleVector(StringHelper.TAU, [], [], StringHelper.MICROSEC, obj.NAME);
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|0>');
            obj.signalParam2 = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|1>');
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

        function set.mwGateMode(obj, v)
            v = lower(char(v));
            if ~ismember(v, {'tau', 'pulse', 'all'})
                obj.sendError(sprintf('mwGateMode must be ''tau'', ''pulse'' or ''all'', not ''%s''', v));
            end
            obj.mwGateMode = v;
            obj.changeFlag = true;
        end

        function set.mwHoldUs(obj, v)
            if ~isempty(v) && (~isnumeric(v) || ~isscalar(v) || v <= 0)
                obj.sendError('mwHoldUs must be a positive number of us, or [] for the default');
            end
            obj.mwHoldUs = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = length(obj.tau);
        end
    end

    methods (Access = protected)
        function tf = canWalk(~)
            tf = false;                             % tau is in the pulse generator's sequence
        end

        function parts = awgLoadParts(obj)
            parts = struct();
            parts.tau = obj.tau;                    % classic: one sequence per point
            parts.frequency = obj.frequency;
            parts.piTime = obj.piTime;
            parts.doubleMeasurement = logical(obj.doubleMeasurement);
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;
            minWave = awg.minWaveformDuration;
            piOnGrid = obj.RoundDurationByFrequencies(obj.piTime, awg.SampleRate);   % whole samples
            if abs(piOnGrid - obj.piTime) > 1e-12
                fprintf('T1: piTime %.6f -> %.6f us (whole AWG samples).\n', obj.piTime, piOnGrid);
                obj.piTime = piOnGrid;
            end
            tp = obj.piTime;
            A = awg.MaxNormPowerAllowed;
            w = 2*pi*obj.frequency;
            [pre, phase] = obj.channelsDifference();      % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            nCh = obj.nChannels;

            plan = struct();
            plan.piTime = tp;
            plan.double = logical(obj.doubleMeasurement);
            plan.pad = zeros(1, nCh);
            plan.pi = zeros(1, nCh);
            plan.noPi = zeros(1, nCh);
            for c = 1:nCh
                plan.pad(c) = awg.AddWaveformByFunction(@(t) 0*t, pre(c), 0, 1);
                f = @(t) A(c) * cos(w*t - phase(c)) .* (t < tp);
                plan.pi(c) = awg.AddWaveformByFunction(f, tp + minWave, 0, 1);
                if plan.double
                    plan.noPi(c) = awg.AddWaveformByFunction(@(t) 0*t, tp + minWave, 0, 1);
                end
            end
        end

        function applyPlan(obj, plan)
            obj.piTime = plan.piTime;
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, ~)
            % The same for every tau
            if plan.double
                wav = [plan.pad(c), plan.noPi(c), plan.pad(c), plan.pi(c)];
                rpt = [1 1 1 1];
                trg = [1 0 1 0];
            else
                wav = [plan.pad(c), plan.pi(c)];
                rpt = [1 1];
                trg = [1 0];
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
            tauMax = max(obj.tau);

            % 'pulse': open for what the AWG plays (pad, pulse, pad) + 0.1 us, up to whole ns
            holdUs = obj.mwHoldUs;
            if isempty(holdUs)
                holdUs = ceil((2*obj.AWG.minWaveformDuration + obj.piTime + 0.1) * 1e3) / 1e3;
            end
            obj.mwHoldUsed = holdUs;
            if strcmp(obj.mwGateMode, 'pulse') && holdUs >= min(obj.tau)
                obj.sendError(sprintf(['mwGateMode ''pulse'' needs every tau longer than the hold ' ...
                    '(%.4f us); the shortest is %.4f us'], holdUs, min(obj.tau)));
            end

            S = Sequence;
            for k = 1:1 + obj.doubleMeasurement
                S.addEvent(obj.AWG.TRIG_DURATION, [triggers, MW]);                  % AWG trigger
                switch obj.mwGateMode
                    case 'pulse'
                        S.addEvent(holdUs,          MW,     'mwHold');
                        S.addEvent(tauMax - holdUs, '',     'tau');
                        S.addEvent(obj.lastDelay,   '',     'lastDelay');
                    case 'all'
                        S.addEvent(tauMax,          MW,     'tau');
                        S.addEvent(obj.lastDelay,   MW,     'lastDelay');
                    otherwise   % 'tau'
                        S.addEvent(tauMax,          MW,     'tau');
                        S.addEvent(obj.lastDelay,   '',     'lastDelay');
                end
                S.addEvent(obj.detectionDuration,           {'greenLaser', 'detector'});    % detection
                S.addEvent(initDuration,                    'greenLaser');                  % initialisation
                S.addEvent(obj.referenceDetectionDuration,  {'greenLaser', 'detector'});    % reference
                S.addEvent(1,                               'greenLaser');
            end

            switch obj.mwGateMode
                case 'pulse'; obj.mwGateOpenUs = obj.AWG.TRIG_DURATION + holdUs;
                case 'all';   obj.mwGateOpenUs = obj.AWG.TRIG_DURATION + tauMax + obj.lastDelay;
                otherwise;    obj.mwGateOpenUs = obj.AWG.TRIG_DURATION + tauMax;
            end
            fprintf('T1: MW switch open %.3f us per half at the longest tau (mwGateMode ''%s'').\n', ...
                obj.mwGateOpenUs, obj.mwGateMode);
            if ~obj.doubleMeasurement
                fprintf('T1: doubleMeasurement off: the only half has the pi pulse, so signalParam holds |1>.\n');
            end
        end

        function x = sweepAxis(obj)
            obj.topParam.value = obj.tau;
            x = obj.tau;
        end

        function classicPointSetup(obj, pg, i)
            % The wait for this tau ('pulse': what is left after the hold); constantTime
            % keeps the repeat length fixed
            if strcmp(obj.mwGateMode, 'pulse')
                pg.changeSequence('tau', 'duration', obj.tau(i) - obj.mwHoldUsed);
            else
                pg.changeSequence('tau', 'duration', obj.tau(i));
            end
            if obj.constantTime
                pg.changeSequence('lastDelay', 'duration', obj.lastDelay + max(obj.tau) - obj.tau(i));
            end
        end

        function publishSignal(obj)
            publishSignal@ExperimentAWGWalk(obj);
            if ~obj.doubleMeasurement
                obj.signalParam2.value = [];
            end
        end

        function dataParam = alternateSignal(obj)
            % |0> - |1>: positive after the pi pulse, decaying to zero
            if isempty(obj.signalParam2.value)
                dataParam = [];
                return
            end
            N0 = obj.signalParam.value;
            N1 = obj.signalParam2.value;
            sterr = sqrt(obj.signalParam.sterr.^2 + obj.signalParam2.sterr.^2);
            dataParam = ExpResultDoubleVector('FL', N0 - N1, sterr, 'Normalized', obj.NAME);
        end
    end
end
