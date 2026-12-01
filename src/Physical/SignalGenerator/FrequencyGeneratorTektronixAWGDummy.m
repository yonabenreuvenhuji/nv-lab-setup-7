classdef FrequencyGeneratorTektronixAWGDummy < FrequencyGeneratorTektronixAWGBase
    %FREQUENCYGENERATORTEKTRONIXAWGDUMMY The Tektronix AWG on no hardware.
    %
    %   "signalGenerators": [{"type": "AWGdummy", "name": "AWGdummy", "isFreqGen": true, ...}]
    %
    % Same code as FrequencyGeneratorTektronixAWG (both are FrequencyGeneratorTektronixAWGBase);
    % only the transport differs: every command goes to an in-memory instrument, obj.model
    % (AwgScpiModel), which keeps the uploaded waveforms and sequences, the run state and the
    % sequencer position, and plays one block per obj.model.trigger(). Used by mainOffline and
    % by the offline tests in Setup 7/tests/awg.

    properties (Constant, Hidden)
        TYPE = 'AWGdummy'
    end

    properties (SetAccess = private)
        model                       % AwgScpiModel
    end

    properties (Access = private)
        timeoutSeconds = 100
    end

    methods (Access = private)
        function obj = FrequencyGeneratorTektronixAWGDummy(name, address, frequencyLimits, amplitudeLimits, triggersNames, channels, delays)
            obj@FrequencyGeneratorTektronixAWGBase(name, address, frequencyLimits, amplitudeLimits, triggersNames, channels, delays);
        end
    end

    methods (Access = protected)
        function ioOpen(obj)
            if isempty(obj.model) || ~isvalid(obj.model)
                obj.model = AwgScpiModel();
            end
        end

        function tf = ioIsOpen(obj)
            tf = ~isempty(obj.model) && isvalid(obj.model);
        end

        function ioClose(obj) %#ok<MANU>
            % The instrument model outlives the session, as a real instrument would.
        end

        function ioWrite(obj, text)
            obj.model.write(text);
        end

        function ioWriteBinary(obj, prefix, data)
            name = regexp(prefix, '"([^"]*)"', 'tokens', 'once');
            obj.model.writeWaveformData(name{1}, single(data));
        end

        function reply = ioQuery(obj, text)
            reply = obj.model.query(text);
        end

        function reply = ioRead(obj)
            reply = obj.model.read();
        end

        function ioFlush(obj)
            obj.model.flush();
        end

        function ioSetTimeout(obj, seconds)
            obj.timeoutSeconds = seconds;
        end

        function seconds = ioGetTimeout(obj)
            seconds = obj.timeoutSeconds;
        end
    end

    methods (Static)
        function obj = getInstance(s)
            s = FactoryHelper.supplementStruct(s, [FrequencyGeneratorTektronixAWGDummy.OPTIONAL_FIELDS, ...
                {'name', 'address', 'minFrequency', 'maxFrequency', 'minAmplitude', 'maxAmplitude'}]);
            if isempty(s.name); s.name = FrequencyGeneratorTektronixAWGDummy.TYPE; end
            if isempty(s.minFrequency); s.minFrequency = 0; end
            if isempty(s.maxFrequency); s.maxFrequency = 10e3; end
            if isempty(s.minAmplitude); s.minAmplitude = -70; end
            if isempty(s.maxAmplitude); s.maxAmplitude = 10; end
            [triggersNames, channels, delays] = FrequencyGeneratorTektronixAWGBase.triggersFromJson(s);
            obj = FrequencyGeneratorTektronixAWGDummy(s.name, 'dummy', [s.minFrequency, s.maxFrequency], ...
                [s.minAmplitude, s.maxAmplitude], triggersNames, channels, delays);
            replaceBaseObject(obj);
        end
    end
end
