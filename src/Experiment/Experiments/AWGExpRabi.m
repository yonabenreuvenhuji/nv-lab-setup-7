classdef AWGExpRabi < ExperimentAWGWalk
    %AWGEXPRABI Rabi oscillation: an MW pulse of length tau, then readout, for every tau.
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. This class only describes the physics.
    %
    % AWG, per output and tau: a zero pad that waits for the trigger (the output's share of
    % timeDelay), then floor(tau/base) repeats of a cosine `base` long (BASE_STEP rounded to
    % whole MW periods) and a residue waveform holding the rest of the pulse, then zeros.
    % A residue within 1% of one already built is reused, which snaps that tau to the reused
    % length; taus that become equal are dropped. obj.tau holds the snapped list after a run.
    %
    % Pulse generator, per repeat: AWG trigger, the MW gate open for the LONGEST tau (in walk
    % mode it cannot change between points; the AWG waveform defines the pulse, zeros after
    % it), lastDelay with the gate still open, detection, initialisation, then the reference
    % (balancedSequence: after a dark copy of the trigger, gate and lastDelay timing).
    % Classic mode shortens the gate to each tau (and pads lastDelay when constantTime).

    properties (Constant)
        NAME = 'AWG Rabi';
        BASE_STEP = 0.2         % us, the repeated cosine step before rounding to whole MW periods
    end

    properties
        tau                     % (us) pulse lengths
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: rabiFitRobust (see ExpFit)
            spec = ExpFit.rabi(obj);
        end

        function names = rawWindowNames(~, ~)
            % Rows of obj.signal, for the window's raw view
            names = {'signal (after the MW pulse)', 'reference'};
        end

        function obj = AWGExpRabi(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpRabi.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'taus';
            obj.repeats = 10000;
            obj.averages = 100;
            obj.frequency = 2760;                   % MHz
            obj.amplitude = -10 + [0 0];            % dBm
            obj.tau = 0.005:0.02:1;                 % us
            obj.constantTime = true;
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.detectionDuration = 0.25;           % us
            obj.referenceDetectionDuration = 5;     % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Time', [], [], StringHelper.MICROSEC, obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_RABI;
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME);
        end

        function set.tau(obj, v)
            checkTimeVector(obj, v);
            obj.tau = v;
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
            parts.baseStep = obj.BASE_STEP;
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            base = obj.RoundDurationByFrequencies(obj.BASE_STEP, obj.frequency);
            awg.ChangeSampleRate(base);
            minWave = awg.minWaveformDuration;
            A = awg.MaxNormPowerAllowed;
            w = 2*pi*obj.frequency;
            [prePulseTime, phase] = obj.channelsDifference();   % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            nCh = obj.nChannels;

            plan = struct();
            plan.initZero = zeros(1, nCh);
            plan.constStep = zeros(1, nCh);
            for c = 1:nCh
                plan.initZero(c) = awg.AddWaveformByFunction(@(t) 0*t, prePulseTime(c), 0);
                plan.constStep(c) = awg.AddWaveformByFunction(@(t) A(c)*cos(w*t - phase(c)), base, 0);
            end

            tau = obj.tau;
            N = numel(tau);
            plan.nBase = zeros(1, N);
            plan.residue = zeros(nCh, N);
            resTime = zeros(1, 0);
            resIndex = zeros(nCh, 0);
            for i = 1:N
                plan.nBase(i) = floor(tau(i) / base);
                residue = mod(tau(i), base);
                if isempty(resTime)
                    d = inf; k = 1;
                else
                    [d, k] = min(abs(residue - resTime));
                end
                if d < 0.01 * tau(i)
                    plan.residue(:, i) = resIndex(:, k);            % reuse: tau snaps to it
                    tau(i) = plan.nBase(i) * base + resTime(k);
                else
                    resTime(end+1) = residue; %#ok<AGROW>
                    col = numel(resTime);
                    for c = 1:nCh
                        f = @(t) A(c) * (0 <= t & t < residue) .* cos(w*t - phase(c));
                        resIndex(c, col) = awg.AddWaveformByFunction(f, residue + minWave, 0, 1);
                    end
                    plan.residue(:, i) = resIndex(:, col);
                end
            end

            % Snapping can make neighbouring taus equal: drop the repeats
            while any(diff(tau) == 0)
                j = find(diff(tau) == 0, 1);
                tau(j) = [];
                plan.nBase(j) = [];
                plan.residue(:, j) = [];
            end
            obj.tau = tau;
            plan.tau = tau;
        end

        function applyPlan(obj, plan)
            obj.tau = plan.tau;
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % [zero pad (trigger), base step x nBase, residue]; nBase = 0 drops the middle step
            wav = [plan.initZero(c), plan.constStep(c), plan.residue(c, i)];
            rpt = [1, plan.nBase(i), 1];
            trg = [1, 0, 0];
        end

        function S = pulseSequence(obj)
            obj.detectionPeriodsPerRepeat = 2;
            checkDetectionDuration(obj, obj.detectionDuration);
            initDuration = obj.laserInitializationDuration - obj.detectionDuration;
            MW = obj.mwGateChannels();
            if obj.seperatedTrigger
                triggers = {'trigger', 'trigger2'};
            else
                triggers = {'trigger'};
            end
            gate = ceil(max(obj.tau) * 1e3 - 1e-6) / 1e3;   % the longest tau, up to whole PulseStreamer ns

            S = Sequence;
            S.addEvent(obj.AWG.TRIG_DURATION, [triggers, MW]);              % AWG trigger
            S.addEvent(gate, MW, 'MW');                                     % MW
            S.addEvent(obj.lastDelay, MW, 'lastDelay');                     % last delay
            S.addEvent(obj.detectionDuration, {'greenLaser', 'detector'});  % detection
            S.addEvent(initDuration, 'greenLaser');                         % initialisation
            if ~obj.balancedSequence
                S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                S.addEvent(1, 'greenLaser');
            else
                S.addEvent(obj.AWG.TRIG_DURATION, '');
                S.addEvent(gate, '', 'MW');
                S.addEvent(obj.lastDelay, '', 'lastDelay');
                S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
                S.addEvent(initDuration, 'greenLaser');
            end
        end

        function x = sweepAxis(obj)
            x = obj.tau;
        end

        function classicPointSetup(obj, pg, i)
            % Classic: the gate follows this tau; constantTime keeps the repeat length fixed
            pg.changeSequence('MW', 'duration', obj.tau(i));
            if obj.constantTime
                pg.changeSequence('lastDelay', 'duration', obj.lastDelay + max(obj.tau) - obj.tau(i));
            end
        end
    end
end
