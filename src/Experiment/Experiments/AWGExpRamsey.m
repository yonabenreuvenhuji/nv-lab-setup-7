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
    %
    % THE SIGN OF THE DETUNING (virtualDetuning). A plain Ramsey cannot tell +delta from
    % -delta: the fringe is cos(2*pi*delta*tau + phi), and flipping delta's sign is absorbed by
    % phi. With virtualDetuning = fv (MHz) the second pulse's phase advances by 2*pi*fv*tau,
    % so the fringe runs at |delta + s*fv| instead, s = rampSense = +1 or -1 (below). With |fv|
    % bigger than any detuning you expect, delta + s*fv has s*fv's sign, so
    %       delta = sign(s*fv)*|fringe| - s*fv,   sign included.
    % ramseyFitRobust reads virtualDetuning and rampSense from the experiment and reports that
    % signed detuning (out.detuning); the hyperfine components move with it.
    %
    %   +fv and -fv measure the SAME detuning, so they must agree, sign and all. The plots do
    %   not look alike -- the fringe is at |delta + fv| for one and |delta - fv| for the other
    %   (delta = 1.69: 4.69 and 1.31 MHz) -- and that is all the difference is.
    %
    %   Choosing fv: a few MHz (3 is a good start) -- above the detunings you expect plus a
    %   few of their error bars, and with the tau step fine enough for the fastest component,
    %   |fv| + |delta| + A, at 4 or more points per period (step <= 0.04 us for fv = 3).
    %   0 (the default) is the plain Ramsey, exactly as before.
    %
    %   ONE-TIME CHECK OF THE SIGN CONVENTION (rampSense): whether the ramp adds to delta or
    %   subtracts depends on which transition is driven (ms = 0 -> -1 or 0 -> +1 precess in
    %   opposite senses) and on the AWG's phase sense -- not on the sign of fv. So once, with
    %   fv set: run, note the detuning, step frequency UP by 0.5 MHz, run again. The detuning
    %   (MW minus resonance) should go UP by 0.5. If it goes DOWN by 0.5, set rampSense = -1
    %   below, for good on this setup and transition. (Flipping the sign of fv does NOT fix
    %   it: both signs give the same answer.)

    properties (Constant)
        NAME = 'AWG Ramsey';
    end

    properties
        tau                     % (us) free evolution between the two pi/2 pulses
        doubleMeasurement       % logical. Also measure the |0> projection (second half)
        virtualDetuning = 0     % (MHz) second pulse's phase ramp, 2*pi*virtualDetuning*tau: shows the detuning's sign (see above). 0 = plain Ramsey
        rampSense = 1           % +1 or -1: which way the ramp moves the fringe on this setup and transition (the one-time check above). Only the fit reads it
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

        function obj = AWGExpRamsey()
            obj@ExperimentAWGWalk(AWGExpRamsey.NAME);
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

        function set.virtualDetuning(obj, v)
            if ~isnumeric(v) || ~isscalar(v) || ~isfinite(v)
                obj.sendError('virtualDetuning must be one number of MHz (0 = plain Ramsey)');
            end
            obj.virtualDetuning = double(v);
            obj.changeFlag = true;
        end

        function set.rampSense(obj, v)
            % no changeFlag: the waveforms do not depend on it, only the fit's sign does
            if ~isnumeric(v) || ~isscalar(v) || ~ismember(v, [1 -1])
                obj.sendError('rampSense must be +1 or -1 (see the one-time check in AWGExpRamsey''s header)');
            end
            obj.rampSense = double(v);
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
            parts.virtualDetuning = obj.virtualDetuning;    % the waveforms carry the ramp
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
            fv = obj.virtualDetuning;
            if fv ~= 0 && N > 1
                % the fastest component, |fv| + A (+ the detuning), wants 4+ points per period
                step = median(diff(sort(obj.tau)));
                fFast = abs(fv) + 2.16 + 0.5;
                if step > 1/(4*fFast)
                    fprintf(['Ramsey: virtualDetuning %.3g MHz puts components near %.1f MHz, and the tau ' ...
                             'step (%.4f us) gives %.1f points per period there. Use a step <= %.4f us ' ...
                             'or a smaller virtualDetuning.\n'], fv, fFast, step, 1/(step*fFast), 1/(4*fFast));
                end
            end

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
                    ramp = 2*pi*fv*ti;          % the second pulse's extra phase (0 = plain Ramsey)
                    % (sums written as in the original: a pulse edge can fall exactly on a sample)
                    f = @(t) A(c) * ((p0 <= t & t < p0 + h) .* cos(w*t - phase(c)) + ...
                                     (p0 + h + ti <= t & t < p0 + 2*h + ti) .* cos(w*t - phase(c) - ramp));
                    plan.signal(c, i) = awg.AddWaveformByFunction(f, len, 0, 1);
                    if plan.double
                        f = @(t) A(c) * ((p0 <= t & t < p0 + h) .* cos(w*t - phase(c)) + ...
                                         (p0 + h + ti <= t & t < p0 + 2*h + ti) .* cos(w*t - phase(c) - ramp + pi));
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
