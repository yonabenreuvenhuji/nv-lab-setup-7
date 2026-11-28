classdef AwgSimDetector < SpcmPhotodiodeDummy
    %AWGSIMDETECTOR TEST-ONLY photodiode that responds to what the simulated AWG played.
    %
    % Replaces the setup's detector in awgTestSetup. On readFromExperiment it replays the
    % pulse generator's sequence pg.repeats times: every pulse on the 'trigger' channel
    % triggers the AwgScpiModel (which plays one block), and every detection window (a rising
    % edge on 'detector') returns one value from responseFcn:
    %
    %   v = responseFcn(played, w)
    %     played  what the AWG played on the last trigger (AwgScpiModel.trigger output)
    %     w       1 for the first window after that trigger, 2 for the second, ...
    %
    % The default response makes the first window after a trigger depend on the MW the AWG
    % actually played, and later windows constant, so a test can check that walk-mode data
    % come back filed under the right sweep point.
    %
    % Implements the experiment-facing interface of PhotoDiodeDigitizerNiDaqControlled
    % (properties set by Experiment.prepareInternal, prepare/start/read/stop).

    properties
        segmentDuration
        fullDataAcquisition = 0
        recordVoltageSpan = 0
        daqVolatgeOffset = []
        detectionWithGI = 0
        GIgain = 1
        voltageHistogram
        inputConfiguration = 'referenced'
        awgModel                        % AwgScpiModel the trigger channel drives
        responseFcn = @AwgSimDetector.defaultResponse
        triggerChannel = 'trigger'
        detectorChannel = 'detector'
        nReadsPrepared = 0
        readCalls = 0
    end

    methods
        function obj = AwgSimDetector()
            obj@SpcmPhotodiodeDummy;
        end

        function setSPCMEnable(obj, newBooleanValue)
            obj.isEnabled = newBooleanValue;
        end

        function prepareExperimentCount(obj, nReads, timeout, nParameters) %#ok<INUSD>
            obj.nReadsPrepared = nReads;
            obj.timesToRead = nReads;
        end

        function startExperimentCount(obj)
            obj.calledExperimentStart = true;
        end

        function stopExperimentCount(obj)
            obj.calledExperimentStart = false;
        end

        function clearExperimentRead(obj) %#ok<MANU>
        end

        function v = readFromExperiment(obj)
            obj.readCalls = obj.readCalls + 1;
            pg = getObjByName(PulseGenerator.NAME);
            events = obj.sequenceEvents(pg.sequence);
            nWin = sum([events.window]);
            v = zeros(nWin * pg.repeats, 1);
            k = 0;
            empty = repmat(struct('startStep', 0, 'steps', [], 'samples', 0, 'nonzero', 0, ...
                                  'energy', 0, 'zeroCrossings', 0), 1, 2);
            for r = 1:pg.repeats
                played = empty; w = 0;
                for e = 1:numel(events)
                    if events(e).trigger
                        played = obj.awgModel.trigger();
                        w = 0;
                    end
                    if events(e).window
                        w = w + 1; k = k + 1;
                        v(k) = obj.responseFcn(played, w);
                    end
                end
            end
            if numel(v) ~= obj.nReadsPrepared
                warning('AwgSimDetector:reads', '%d reads produced, %d prepared.', numel(v), obj.nReadsPrepared);
            end
        end
    end

    methods (Access = private)
        function events = sequenceEvents(obj, S)
            % One entry per pulse: does it fire a trigger (rising edge), does a detection
            % window start in it (rising edge).
            pulses = S.getPulses();
            events = struct('trigger', {}, 'window', {});
            prevTrig = false; prevDet = false;
            for p = 1:numel(pulses)
                on = pulses(p).getOnChannels();
                if ischar(on); on = {on}; end
                trig = any(strcmp(on, obj.triggerChannel));
                det  = any(strcmp(on, obj.detectorChannel));
                events(end+1) = struct('trigger', trig && ~prevTrig, 'window', det && ~prevDet); %#ok<AGROW>
                prevTrig = trig; prevDet = det;
            end
        end
    end

    methods (Static)
        function v = defaultResponse(played, w)
            % Reference windows (w > 1) read 50 mV. The first window after a trigger dips by
            % an amount that depends on what channel 1 played: its MW-on time and its
            % zero-crossing count, so two different sweep points almost never read the same.
            v = 0.05;
            if w == 1 && ~isempty(played) && played(1).samples > 0
                x = played(1).nonzero * 1e-3 + played(1).zeroCrossings * 1e-2;
                v = 0.05 * (1 - 0.1 * (0.5 + 0.5 * sin(x)));
            end
        end
    end
end
