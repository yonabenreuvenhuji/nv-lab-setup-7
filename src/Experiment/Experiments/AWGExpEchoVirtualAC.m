classdef AWGExpEchoVirtualAC < ExperimentAWGWalk
    %AWGEXPECHOVIRTUALAC An echo (Hahn or an XY train) at ONE tau under a virtual AC field,
    % swept in amplitude: the AC magnetometry calibration without a coil.
    %
    % A field B(t) along the NV axis raises the line by gamma*B(t) and turns the spins by
    % Phi(t) = 2*pi*gamma * int_0^t B dt' about z. For short pulses that is exactly the same
    % as shifting each pulse's carrier phase by -Phi at its time (the z turns pass through
    % the pulses; the one left after the last pulse changes no population). The sign is
    % AWGExpRamseyPhase's: there the readout's phase theta0 rises with the line.
    %   field   B(t) = B cos(2*pi*f*t + phi), t = 0 at the end of the first pi/2
    %           B = acAmplitudes (the sweep, uT), f = acFrequency (kHz; [] = 1/(4 tau), the
    %           frequency the train is tuned to), phi = acPhase (deg)
    %   pulses  pi pulse k at (2k-1)*tau, the last pi/2 at 2*cycles*tau (virtualPhases)
    % The echo's phase is kappa*B, kappa = radPerUT (rad/uT): 4*gamma*T for the tuned
    % cosine, T = 2*cycles*tau; 0 for a sine (acPhase = 90), the null control.
    %
    % On the shared engine (ExperimentAWGWalk); a copy of AWGExpEcho's physics at one tau,
    % not a subclass, so that it saves and reopens under its own NAME.
    %
    % AWG, per output: AWGExpEcho's block, [first, (zero x n, pi, zero x n) x cycles, last],
    % with the pi and last waveforms of each point shifted by the virtual phases (equal ones
    % are built once). tau is snapped up to whole MW periods split into n + 1 equal zero
    % steps of at most MAX_BASE: under n + 1 periods (AWGExpEcho's own snap would move a
    % single tau by up to MAX_BASE). With doubleMeasurement the |0> half ends on the last
    % pi/2 shifted by pi.
    %
    % Pulse generator, per half: AWGExpEcho's (trigger, MW gate for the pulse train,
    % lastDelay, detection, initialisation, the reference), the same at every point.
    %
    % Detection rows: 1-2 |1> (signal, reference), 3-4 |0>. signalParam is |1>,
    % signalParam2 |0>; the alternate view is |0> - |1>. virtualAcAnalysis turns a run into
    % a fitted kappa (the check) and an AC sensitivity.

    properties (Constant)
        NAME = 'AWG Echo Virtual AC';
        MAX_BASE = 0.5          % us, the longest zero step (AWGExpEcho's)
        GAMMA = 0.028025        % MHz/uT, the NV electron spin
    end

    properties
        tau                     % (us) half the spacing between pi pulses, one value
        pulsePhase              % 'X'/'Y' per pi pulse, repeated over the cycles ('XYXYYXYX' = XY8)
        cycles                  % number of pi pulses; 1 = Hahn echo
        doubleMeasurement       % logical. Also measure the |0> projection (second half)
        acAmplitudes            % (uT) the virtual field's amplitude: the sweep
        acFrequency             % (kHz) the virtual field's frequency; [] = 1/(4 tau)
        acPhase                 % (deg) the virtual field's phase at t = 0
    end

    properties (SetAccess = protected)
        repeatUs = []           % (us) one repeat of the pulse sequence, as last built
    end

    methods
        function obj = AWGExpEchoVirtualAC()
            obj@ExperimentAWGWalk(AWGExpEchoVirtualAC.NAME);
            obj.parameterName = 'acAmplitudes';
            obj.repeats = 1000;
            obj.averages = 10;
            obj.frequency = 2766;                   % MHz
            obj.amplitude = -15;                    % dBm
            obj.tau = 24.61;                        % us: the first 13C revival at 38 G
            obj.pulsePhase = 'XYXYYXYX';
            obj.cycles = 8;
            obj.acAmplitudes = -0.15:0.0075:0.15;   % uT
            obj.acFrequency = [];
            obj.acPhase = 0;
            obj.halfPiTime = 0.0180;                % us
            obj.piTime = 0.0367;                    % us
            obj.lastDelay = Experiment.DEFAULT_LAST_DELAY;
            obj.constantTime = false;
            obj.doubleMeasurement = true;
            obj.detectionDuration = 0.5;            % us
            obj.referenceDetectionDuration = 0.5;   % us
            obj.laserInitializationDuration = 10;   % us
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Field', [], [], [char(956) 'T'], obj.NAME);
            obj.plotXLabel = 'virtual AC amplitude B  (\muT)';
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.plotYLabelAlternate = ExpPlotStyle.Y_CONTRAST;   % alternateSignal = |0> - |1>
            obj.displayType2 = ExpPlotStyle.VIEW_DIFFERENCE;
            obj.topParam = ExpParamDoubleVector('echo phase \kappaB', [], [], 'deg', obj.NAME);
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|1>');
            obj.signalParam2 = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME, '|0>');
        end

        function set.tau(obj, v)
            if ~(isnumeric(v) && isscalar(v) && isfinite(v) && v > 0)
                obj.sendError('tau must be one positive number (us)');
            end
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

        function set.acAmplitudes(obj, v)
            if ~(isnumeric(v) && isreal(v) && all(isfinite(v)) && ValidationHelper.isValidVector(v, obj.MAX_VECTOR_LENGTH))
                obj.sendError('acAmplitudes must be a vector of field amplitudes (uT)');
            end
            obj.acAmplitudes = v;
            obj.changeFlag = true;
        end

        function set.acFrequency(obj, v)
            if ~(isempty(v) || (isnumeric(v) && isscalar(v) && isfinite(v) && v > 0))
                obj.sendError('acFrequency must be [] (tuned to tau) or one positive frequency (kHz)');
            end
            obj.acFrequency = v;
            obj.changeFlag = true;
        end

        function set.acPhase(obj, v)
            if ~(isnumeric(v) && isscalar(v) && isfinite(v))
                obj.sendError('acPhase must be one phase (deg)');
            end
            obj.acPhase = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = numel(obj.acAmplitudes);
        end

        function f = fieldFrequencyMHz(obj)
            % The virtual field's frequency (MHz): acFrequency, or 1/(4 tau) when empty
            if isempty(obj.acFrequency); f = 1 / (4 * obj.tau); else; f = obj.acFrequency / 1e3; end
        end

        function k = kappa(obj)
            % The echo's phase per uT of virtual amplitude (rad/uT), at tau as it is now
            k = AWGExpEchoVirtualAC.radPerUT(obj.tau, obj.cycles, obj.fieldFrequencyMHz(), deg2rad(obj.acPhase));
        end

        function names = rawWindowNames(~, ~)
            % Rows of obj.signal, for the window's raw view
            names = {'|1> signal', '|1> reference', '|0> signal', '|0> reference'};
        end
    end

    methods (Static)
        function [PhiPi, PhiLast] = virtualPhases(tau, cycles, B, fMHz, phi)
            % The virtual field's phase Phi(t) = 2*pi*gamma * int_0^t B cos(2*pi*f*t' + phi) dt'
            % (rad) at each pi pulse, t = (2k-1)*tau (PhiPi, numel(B) x cycles), and at the
            % last pi/2, t = 2*cycles*tau (PhiLast, numel(B) x 1). tau in us, B in uT, f in
            % MHz, phi in rad; t = 0 at the end of the first pi/2.
            t = [(2 * (1:cycles) - 1) * tau, 2 * cycles * tau];
            Phi = (AWGExpEchoVirtualAC.GAMMA * B(:) / fMHz) .* (sin(2*pi*fMHz*t + phi) - sin(phi));
            PhiPi = Phi(:, 1:end-1);
            PhiLast = Phi(:, end);
        end

        function k = radPerUT(tau, cycles, fMHz, phi)
            % The echo's phase per uT of amplitude (rad/uT): |sum_j s_j dPhi_j| over the free
            % evolutions between the pulses, s = +1, -1, +1, ... flipping at each pi pulse;
            % i.e. 2*pi*gamma*|int s(t) cos(2*pi*f*t + phi) dt|
            [PhiPi, PhiLast] = AWGExpEchoVirtualAC.virtualPhases(tau, cycles, 1, fMHz, phi);
            s = (-1) .^ (0:cycles);
            k = abs(sum(s .* diff([0, PhiPi, PhiLast])));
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
            parts.acAmplitudes = obj.acAmplitudes;
            parts.acFrequency = obj.acFrequency;
            parts.acPhase = obj.acPhase;
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            f0 = obj.frequency;

            % tau as k zero steps of m MW periods each, m at most MAX_BASE and at least the
            % shortest waveform: snapped up by under k periods. The 1e-9 keeps it idempotent
            % (k*m periods give k and m back).
            P = ceil(obj.tau * f0 - 1e-9);
            k = ceil(P / ceil(obj.MAX_BASE * f0 - 1e-9) - 1e-9);
            m = max(ceil(P / k - 1e-9), ceil(awg.MIN_WAVEFORM_LENGTH / awg.MAX_SAMPLE_RATE * f0 - 1e-9));
            base = m / f0;
            tau = k * base;
            awg.ChangeSampleRate(base);
            minWave = awg.minWaveformDuration;
            obj.halfPiTime = obj.RoundDurationByFrequencies(obj.halfPiTime, awg.SampleRate);  % whole samples
            h = obj.halfPiTime;
            tp = obj.piTime;
            obj.tau = tau;
            fprintf('Echo virtual AC: tau snapped up to %.6f us (%d steps of %.6f us).\n', tau, k, base);

            N = obj.cycles;
            B = obj.acAmplitudes;
            [PhiPi, PhiLast] = obj.virtualPhases(tau, N, B, obj.fieldFrequencyMHz(), deg2rad(obj.acPhase));
            isX = obj.pulsePhase == 'X';
            isX = repmat(isX, 1, ceil(N / numel(isX)));
            axisPhase = (~isX(1:N)) * pi/2;                     % Y = X + 90 deg
            A = awg.MaxNormPowerAllowed;
            w = 2*pi*f0;
            [pre, phase] = obj.channelsDifference();          % timeDelay: whole samples + remainder phase
            phase = phase + obj.channelPhaseRadians();
            nCh = obj.nChannels;
            cpt = 2*base;                                       % the pi waveform's length
            inPulse = @(t) (cpt/2 - tp/2) <= t & t < (cpt/2 + tp/2);

            plan = struct();
            plan.tau = tau;
            plan.halfPiTime = h;
            plan.double = logical(obj.doubleMeasurement);
            plan.nZero = k - 1;
            plan.zero = awg.AddWaveformByFunction(@(t) 0*t, base, 0);
            plan.first = zeros(1, nCh);
            plan.pi = zeros(nCh, N, numel(B));
            plan.last = zeros(nCh, numel(B));
            plan.lastRef = zeros(nCh, numel(B));
            for c = 1:nCh
                p0 = pre(c);
                phaseEnd = w * (p0 + h) + phase(c);
                f = @(t) A(c) * (p0 <= t & t < p0 + h) .* cos(w*t - phaseEnd);
                plan.first(c) = awg.AddWaveformByFunction(f, p0 + h, 0, 0);
                made = containers.Map();                        % equal waveforms are built once
                for i = 1:numel(B)
                    for j = 1:N
                        a = axisPhase(j) - PhiPi(i, j);
                        key = sprintf('pi %.10f', mod(a, 2*pi));
                        if ~isKey(made, key)
                            f = @(t) A(c) * inPulse(t) .* cos(w*t - phase(c) + a);
                            made(key) = awg.AddWaveformByFunction(f, cpt, 0, 0);
                        end
                        plan.pi(c, j, i) = made(key);
                    end
                    a = -PhiLast(i);
                    key = sprintf('last %.10f', mod(a, 2*pi));
                    if ~isKey(made, key)
                        f = @(t) A(c) * (0 <= t & t < h) .* cos(w*t - phase(c) + a);
                        made(key) = awg.AddWaveformByFunction(f, minWave + h, 0, 1);
                    end
                    plan.last(c, i) = made(key);
                    if plan.double
                        key = sprintf('lastRef %.10f', mod(a, 2*pi));
                        if ~isKey(made, key)
                            f = @(t) A(c) * (0 <= t & t < h) .* cos(w*t - phase(c) + a + pi);
                            made(key) = awg.AddWaveformByFunction(f, minWave + h, 0, 1);
                        end
                        plan.lastRef(c, i) = made(key);
                    end
                end
            end
        end

        function applyPlan(obj, plan)
            obj.tau = plan.tau;
            obj.halfPiTime = plan.halfPiTime;
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % Per half: [first, (zero x n, pi, zero x n) x cycles, last], this point's pi and
            % last waveforms; the engine merges the two zero steps between pi pulses into one
            n = plan.nZero;
            k = size(plan.pi, 2);
            body = [repmat(plan.zero, 1, k); plan.pi(c, :, i); repmat(plan.zero, 1, k)];
            bodyRpt = repmat([n; 1; n], 1, k);
            wav = [plan.first(c), body(:)', plan.last(c, i)];
            rpt = [1, bodyRpt(:)', 1];
            trg = [1, zeros(1, numel(rpt) - 1)];
            if plan.double
                wav = [wav, plan.first(c), body(:)', plan.lastRef(c, i)];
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
            % The pulse train, up to whole PulseStreamer ns: the same at every point
            gate = ceil((2*obj.tau*obj.cycles + 2*obj.halfPiTime) * 1e3 - 1e-6) / 1e3;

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
            obj.repeatUs = S.duration();
        end

        function x = sweepAxis(obj)
            % The amplitude; the echo phase kappa*B it gives goes on the top axis
            x = obj.acAmplitudes;
            obj.topParam.value = rad2deg(obj.kappa() * x);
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
