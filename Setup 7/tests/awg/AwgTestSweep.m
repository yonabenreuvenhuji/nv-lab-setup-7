classdef AwgTestSweep < ExperimentAWGWalk
    %AWGTESTSWEEP TEST-ONLY experiment for the walk engine (testWalkEngine).
    %
    % Point i plays a zero step that waits for the trigger, then x(i) repeats of a
    % 2400-sample cosine, so every point's AWG content differs and AwgSimDetector reads a
    % different signal for each. The options exercise the engine's checks:
    %   snap         buildWaveforms rounds x (like Rabi's snapped taus), applyPlan restores it
    %   splitBlocks  each block written as [zero, base x a, base x b, zero x 0]; the engine
    %                must upload the same steps as without
    %   pgTriggers   trigger pulses per pulse-generator repeat (the engine must refuse 2)
    %   extraSteps   per block, extra (base, zero) step pairs that cannot be merged

    properties (Constant)
        NAME = 'AWG Test Sweep';
    end

    properties
        x = 1:12
        snap = false
        splitBlocks = false
        pgTriggers = 1
        extraSteps = 0
        classicSetupCalls = 0
    end

    methods
        function obj = AwgTestSweep()
            obj@ExperimentAWGWalk(AwgTestSweep.NAME);
            obj.parameterName = 'x';
            obj.repeats = 30;
            obj.averages = 2;
            obj.frequency = 100;
            obj.amplitude = -10 + [0 0];
            obj.detectionDuration = 1;
            obj.referenceDetectionDuration = 1;
            obj.laserInitializationDuration = 3;
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Cycles', [], [], 'cycles', obj.NAME);
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME);
        end

        function set.x(obj, v)
            obj.x = v;
            obj.changeFlag = true;
        end

        function n = getTotalNumberOfParams(obj)
            n = numel(obj.x);
        end
    end

    methods (Access = protected)
        function parts = awgLoadParts(obj)
            parts = struct();
            parts.x = obj.x;
            parts.snap = obj.snap;
            parts.splitBlocks = obj.splitBlocks;
            parts.extraSteps = obj.extraSteps;
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;
            n = awg.MIN_WAVEFORM_LENGTH;
            t = (0:n-1) / n;
            A = awg.MaxNormPowerAllowed;
            phi = obj.channelPhaseRadians();
            plan = struct();
            plan.zero = zeros(1, obj.nChannels);
            plan.base = zeros(1, obj.nChannels);
            for c = 1:obj.nChannels
                plan.zero(c) = awg.AddWaveformByPoints(zeros(1, n));
                plan.base(c) = awg.AddWaveformByPoints(A(c) * cos(2*pi*7*t - phi(c)));
            end
            if obj.snap
                obj.x = round(obj.x);
            end
            plan.x = obj.x;
        end

        function applyPlan(obj, plan)
            obj.x = plan.x;
        end

        function [wav, rpt, trg] = awgBlock(obj, plan, c, i)
            k = plan.x(i);
            if obj.splitBlocks
                a = floor(k / 2);
                wav = [plan.zero(c), plan.base(c), plan.base(c), plan.zero(c)];
                rpt = [1, a, k - a, 0];
                trg = [1, 0, 0, 0];
            else
                wav = [plan.zero(c), plan.base(c)];
                rpt = [1, k];
                trg = [1, 0];
            end
            if obj.extraSteps > 0
                wav = [wav, repmat([plan.base(c), plan.zero(c)], 1, obj.extraSteps)];
                rpt = [rpt, ones(1, 2 * obj.extraSteps)];
                trg = [trg, zeros(1, 2 * obj.extraSteps)];
            end
        end

        function S = pulseSequence(obj)
            obj.detectionPeriodsPerRepeat = 2;
            gate = obj.mwGateChannels();
            longest = max(obj.x) * obj.AWG.MIN_WAVEFORM_LENGTH / obj.AWG.SampleRate;   % us
            S = Sequence;
            for k = 1:obj.pgTriggers
                S.addEvent(obj.AWG.TRIG_DURATION, [{'trigger'}, gate]);
                S.addEvent(longest + 0.05, gate, 'MW');
                if k < obj.pgTriggers
                    S.addEvent(0.1, '');
                end
            end
            S.addEvent(obj.detectionDuration, {'greenLaser', 'detector'});
            S.addEvent(obj.laserInitializationDuration - obj.detectionDuration, 'greenLaser');
            S.addEvent(obj.referenceDetectionDuration, {'greenLaser', 'detector'});
            S.addEvent(1, 'greenLaser');
        end

        function x = sweepAxis(obj)
            x = obj.x;
        end

        function classicPointSetup(obj, ~, ~)
            obj.classicSetupCalls = obj.classicSetupCalls + 1;
        end
    end
end
