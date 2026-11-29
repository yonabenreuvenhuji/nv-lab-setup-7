classdef AwgSimDetector < SpcmPhotodiodeDummy
    %AWGSIMDETECTOR TEST-ONLY photodiode that responds to what the simulated AWG played.
    %
    % Replaces the setup's detector in awgTestSetup. On readFromExperiment it streams the
    % pulse generator's sequence pg.repeats times as the Pulse Streamer does, channel delays
    % included (see readFromExperiment): every rising edge on the 'trigger' channel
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
        lastTriggerEdges = 0            % trigger edges in the last read (repeats, plus any the wrap added)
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
            % Stream pg.repeats repeats back to back as the Pulse Streamer does, with the
            % channel delays applied the way PulseGenerator.fixSequenceDelays applies them
            % (when pg.fixDelays): a channel starts onDelay early, and a pulse that would
            % start before the repeat begins is wrapped to the end of the repeat. Then walk
            % the rising edges in time order: a 'trigger' edge triggers the AWG model, a
            % 'detector' edge reads one window.
            obj.readCalls = obj.readCalls + 1;
            pg = getObjByName(PulseGenerator.NAME);
            S = pg.sequence;
            T = S.duration;
            R = pg.repeats;
            trig = AwgSimDetector.streamEdges(obj.channelIntervals(pg, S, obj.triggerChannel), T, R);
            det  = AwgSimDetector.streamEdges(obj.channelIntervals(pg, S, obj.detectorChannel), T, R);
            ev = sortrows([trig(:), ones(numel(trig), 1); det(:), 2 * ones(numel(det), 1)]);
            obj.lastTriggerEdges = numel(trig);
            v = zeros(numel(det), 1);
            played = repmat(struct('startStep', 0, 'steps', [], 'samples', 0, 'nonzero', 0, ...
                                   'energy', 0, 'zeroCrossings', 0), 1, 2);
            w = 0; k = 0;
            for n = 1:size(ev, 1)
                if ev(n, 2) == 1
                    played = obj.awgModel.trigger();
                    w = 0;
                else
                    w = w + 1; k = k + 1;
                    v(k) = obj.responseFcn(played, w);
                end
            end
            if numel(v) ~= obj.nReadsPrepared
                warning('AwgSimDetector:reads', '%d reads produced, %d prepared.', numel(v), obj.nReadsPrepared);
            end
        end
    end

    methods (Access = private)
        function iv = channelIntervals(~, pg, S, channel)
            % [start end] rows (us) where `channel` is on within one repeat, after the delays.
            pulses = S.getPulses();
            t = 0; iv = zeros(0, 2);
            for p = 1:numel(pulses)
                on = pulses(p).getOnChannels();
                if ischar(on); on = {on}; end
                d = pulses(p).duration;
                if any(strcmp(on, channel))
                    if ~isempty(iv) && abs(iv(end, 2) - t) < 1e-9
                        iv(end, 2) = t + d;
                    else
                        iv(end+1, :) = [t, t + d]; %#ok<AGROW>
                    end
                end
                t = t + d;
            end
            if ~pg.fixDelays || isempty(iv)
                return
            end
            [onDelay, offDelay] = pg.channelName2Delays(channel);
            s = iv(:, 1)' - onDelay;
            e = iv(:, 2)' - offDelay;
            k = find(s < 0 & e > 0);
            for j = fliplr(k)                       % split a pulse that straddles the start
                s = [s(1:j), 0, s(j+1:end)];
                e = [e(1:j-1), 0, e(j:end)];
            end
            s = s + (s < 0) * S.duration;
            e = e + (e <= 0) * S.duration;
            iv = sortrows([s(:), e(:)]);
        end
    end

    methods (Static, Access = private)
        function edges = streamEdges(iv, T, R)
            % Rising-edge times of a channel over R repeats of length T, with the output low
            % before the first repeat and after the last: intervals that touch across a repeat
            % boundary are one pulse.
            if isempty(iv)
                edges = zeros(1, 0);
                return
            end
            off = (0:R-1) * T;
            S = iv(:, 1) + off;  E = iv(:, 2) + off;   % one column per repeat
            [S, order] = sort(S(:));  E = E(:);  E = E(order);
            isEdge = [true; S(2:end) > E(1:end-1) + 1e-9];
            edges = S(isEdge)';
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
