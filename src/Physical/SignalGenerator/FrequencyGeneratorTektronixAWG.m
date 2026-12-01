classdef FrequencyGeneratorTektronixAWG < FrequencyGeneratorTektronixAWGBase
    %FREQUENCYGENERATORTEKTRONIXAWG Tektronix AWG70002A over VISA (visadev).
    %
    % All behaviour is in FrequencyGeneratorTektronixAWGBase; this class is the transport.
    % Created from setupInfo.json ("signalGenerators", "type": "TektronixAWG") by
    % SignalGenerator.create, through FrequencyGenerator.getFG.
    % Needs the Instrument Control Toolbox (visadev).

    properties (Constant, Hidden)
        TYPE = 'TektronixAWG'
    end

    properties (Access = private)
        v                           % visadev session
    end

    methods (Access = private)
        function obj = FrequencyGeneratorTektronixAWG(name, address, frequencyLimits, amplitudeLimits, triggersNames, channels, delays)
            obj@FrequencyGeneratorTektronixAWGBase(name, address, frequencyLimits, amplitudeLimits, triggersNames, channels, delays);
        end
    end

    methods (Access = protected)
        function ioOpen(obj)
            try
                obj.v = visadev(obj.address);
            catch err
                error('FrequencyGeneratorTektronixAWG:open', ...
                    'Could not open the AWG at "%s": %s\nvisadevlist shows the resources MATLAB can see.', ...
                    obj.address, err.message);
            end
            obj.v.ByteOrder = "little-endian";      % float32 samples, as the instrument expects
        end

        function tf = ioIsOpen(obj)
            tf = ~isempty(obj.v) && isvalid(obj.v);
        end

        function ioClose(obj)
            if obj.ioIsOpen()
                delete(obj.v);
            end
            obj.v = [];
        end

        function ioWrite(obj, text)
            write(obj.v, text, 'char');
        end

        function ioWriteBinary(obj, prefix, data)
            % prefix, then the IEEE 488.2 definite-length block header, then the samples,
            % as ONE write (one message on the bus).
            bytes = typecast(single(data(:)'), 'uint8');
            lenStr = num2str(numel(bytes));
            write(obj.v, [uint8(prefix), uint8(['#' num2str(numel(lenStr)) lenStr]), bytes], 'uint8');
        end

        function reply = ioQuery(obj, text)
            % A query that times out leaves its late reply in the input buffer, where the next
            % query would read it as its own. So flush before reporting the timeout.
            try
                reply = char(writeread(obj.v, text));
            catch err
                obj.ioFlush();
                error('FrequencyGeneratorTektronixAWG:query', ...
                    'AWG query "%s" failed (%s). The input buffer was flushed.', text, err.message);
            end
        end

        function reply = ioRead(obj)
            reply = char(readline(obj.v));
        end

        function ioFlush(obj)
            try
                flush(obj.v);
            catch
            end
        end

        function ioSetTimeout(obj, seconds)
            obj.v.Timeout = seconds;
        end

        function seconds = ioGetTimeout(obj)
            seconds = obj.v.Timeout;
        end
    end

    methods (Static)
        function obj = getInstance(s)
            missingField = FactoryHelper.usualChecks(s, FrequencyGeneratorTektronixAWG.NEEDED_FIELDS);
            if ~isnan(missingField)
                EventStation.anonymousError(...
                    'Trying to create a Tektronix AWG, encountered missing field - "%s". Aborting', missingField);
            end
            s = FactoryHelper.supplementStruct(s, FrequencyGeneratorTektronixAWG.OPTIONAL_FIELDS);
            name = [FrequencyGeneratorTektronixAWG.TYPE, '-', s.serialNumber];
            [triggersNames, channels, delays] = FrequencyGeneratorTektronixAWGBase.triggersFromJson(s);
            obj = FrequencyGeneratorTektronixAWG(name, s.address, [s.minFrequency, s.maxFrequency], ...
                [s.minAmplitude, s.maxAmplitude], triggersNames, channels, delays);
            addBaseObject(obj);
        end
    end
end
