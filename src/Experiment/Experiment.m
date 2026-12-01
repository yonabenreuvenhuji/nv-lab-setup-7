classdef (Abstract) Experiment < EventSender & EventListener & Savable
    %EXPERIMENT A generic experiment in the lab.
    % Abstract class for creating all other experiments.
    
    properties (Abstract, Constant)
        NAME
    end
    
    properties (Constant, Hidden)
        MAX_VECTOR_LENGTH = 100000;
        
        MIN_TAU = 1e-3;     % in \mus (== 1 ns)
        MAX_TAU = 1e6;      % in \mus
        
        DEFAULT_LAST_DELAY = 10e-2; % in \mus (== 100 ns)
       
    end
    
    properties (Hidden, SetAccess = protected)
        mCategory                   % string. For loading (might change in subclasses)
       
        changeFlag = false;         % logical. True if changes have been made 
                                    % in Experiment parameters, that require
                                    % restarting the experiment
        
        detectionPeriodsPerRepeat   % Int. Indicates the number pf detection periods per repeat
        runsPerPerform              % Int. Indicates the number of times a seqeunce is started per parameter. % Need to change name to runsPerParameter!!!
    end
    
    properties (SetAccess = protected)
        mCurrentXAxisParam          % ExpParameter in charge of axis x (which has name and value)
        topParam                    % Optional ExpParameter, parallel to the x axis parameter
        mCurrentYAxisParam          % ExpParameter in charge of axis y - maybe needed, but usually empty.
        rightParam                  % Optional ExpParameter, parallel to the y axis parameter
        
        signalParam                 % ExpParameter in charge of Experiment (raw) result (which has name and value)
        signalParam2                % ditto, for second optional raw result
        averagesTimeStamp           % matrix of size ('averages'*6), time stamp for each end of an average, format(row): [year,month,day,hour,minute,second] 
    end
    
    properties
        % All of the parameters must have a set function, and when they are
        % changed, the parameter obj.changeFlag needs to be set to true
        % (unless the change is minor and the experiment can continue
        % running);
        averages                    % int. Number of measurements to average fromfre
        repeats                     % int. Number of repeats per measurement
        isTracking                  % logical. initialize tracking
        trackThreshhold             % double (between 0 and 1). Change in signal that will start the tracker
        checkGlitchInData = false;  % logical. if true, under processData, we will check for glitches and send an error if needed
        TrackWithIR = 0;            % logical. Track With IR on (created for experiments with singlet readout)
        laserInitializationDuration % laser initialization in pulsed experiments
        shouldAutosave
        detectionDuration           % detection windows, in us
        referenceDetectionDuration	% in us. Detection duration of the reference read
        fixDelays = true;           % logical. Flag for whether the PG should automatically fix delays.
                                    % Default is true.
        lastDelay                   % In part ot the sequences we have delay between the MW segment to the laser and readout.
        summaryData                 % struct with the summary of the data contains in the sequence
        MWChannel   = 'MW';         % The name of the default MW channel, can be changed.
        WindFreakChannels = [1, 0]  % logical. Channel on/off, by default only channel 1 is on.
        countWithLifeTime = false;  % If the setup has lifetime measurement, sum the lifetime counts as the way to count.
        smallDelay = 0;
        
        restartAverageFlag = false; % if true, delete last average and restart the experiment
        balancedSequence = 0;       % true to define the reference detection after dark widow equal to the measurement. Not implemanted in all the experiments.

        % photodiode parameters:
        inputConfiguration = 'defult';  % When using photodiode and not SPCM, to define the input configuration. options: 'norm', 'diff', 'ref', or 'defult'.
        GIMeas = false;             % logical. true if detection by photodiode and gated integrator. defult is detection by SPCM
        digitizerFullDataAcquisition = false;    % logical. To get full data points from digitizer.
        recordVoltageSpan = false;  % logical. When true the experiment saves the measured voltage histogram
        voltageHistogram            % struct with the measured voltage histogram
        voltageOffset = [];         % voltage offset point to generate from the DAQ to differential port.   
        acquisitionDuration = 0.3;  % when using gated integrator - acquisition time of the ADC
        GIresetDuration = 3;        % when using gated integrator - reset time of the Gated integrator
        stabilizationDuration = 1.1;% when using gated integrator - the time between the Gated integrator closed to the acquisition

        % AWG parameters:
        IQ = struct('IQ_arrays', [], 'clock', 1e9, 'switchWF', true, 'duration', 0.1, 'wfRepeats', -1, 'filename', '', 'function', '', 'useIQ', 0);
        useAWG = false              % logical. When true, the signal generator will use AWG(s)
        create_triggers
        envelope                    % function or vector (?)
        phase                       % in radians
        sequencesList               % cell array containing all experiment sequences. Used (mainly) for AWG preloading
        userWaveform                % cell array containing the user waveform if specified. If the user inputs only for a 
                                    % pulse, it needs to be wrapped around for the other pulses, e.g. userWaveform = {{[],[data],[]},{}} 
                                    % defines a waveform for pulse #2 only for the AWGs of the first MWChannel
        appendBlank = 0             % double. in us. the duration of zero I,Q to append to the waveform.
        baseband = [];              % double, MHz. user defined baseband for the AWG
        frequencyInternal           % double, MHz. populated automatically if needed to save obj.frequency parameters before they are changed
        
        autosaveReason = '';

        
        % clearAWG = true             % logical. Whether to clear the sequences from the awg or not. Default is true.
%         IQ.wv_path;             % string array
%         IQ.IQ_arrays; % creating a 2x1x3 matrix. [2,i,j] - 2: I&Q, i: IQ vector length, j: number of segments. if IQ vector length = 1, we will create a constant I&Q with that value.
%         IQ.switchWF; % trigger switching between segments at the end of a segment (1 - switch, 0 - don't switch)
%         IQ.wf_duration = [0.1 0.1 0.1]; % duration can be exact or longer than needed (if duration is shorter, wfRepeats needs to be desired_duration/WF_duration
%         IQ.wfRepeats = [-1 -1 -1]; % number of times to repeat the segment, when -1 run continuesly (CW)
%         IQ.function; % not supported yet, hopefully in the future one can input a function for I and Q to be calculated automatically
    end
    
    properties (SetAccess = protected)
        signal              % double. Measured signal in the experiment (basically, unprocessed)
        sterr               % double. Measured sterr of the signal.
        currIter = 0;       % int. number of current iteration (average)
        currParamIter = 0;  % Counts the current parameters' iteration

        % The fits drawn on the experiment window, one per view (see fit and ExpFit). Saved
        % with the data; a new run clears them.
        fits = struct('normal', [], 'alternate', [], 'raw', [])
    end

    properties
        fitOptions = struct()   % struct. Options for this experiment's robust fit (see fit). Kept between fits.
        autoFit = 'off'         % 'off' | 'end' (fit when a run ends, before the autosave) | 'average' (after every average)
    end

    properties (Hidden, SetAccess = protected)
        % Save state of this run (see saveStatus). Not saved: they describe the files.
        savedFile = ''          % string. The file this run was last saved to; '' = not saved
        dataVersion = 0         % int. Counts changes to what a save would write: averages, fits
        savedVersion = -1       % int. dataVersion when savedFile was written
        fitRequested = false    % logical. A fit was asked for during a run: done after the average
        fitError = ''           % string. Why the last fit failed ('' = it did not)
        fitDefaultsApplied = false  % logical. The fit defaults file was read into fitOptions (ensureFitDefaults)

        % A past run opened from its file (pastRun): a copy of the class under its own name
        isPastRun = false       % logical. Never runs; Save writes back to its file (savePastRun)
        pastFileStruct = []     % struct. The file's whole myStruct, written back with the fits
        pastField = ''          % string. Its field that holds this experiment
    end

    properties (Hidden)
        % What the window shows (ExpFit.applyShow): data points, fit, envelopes, the series a
        % legend click or the Projections choice hid, and the envelopes picked (ExpFit.defaultShow).
        % A view preference: not saved, kept across averages.
        plotShow = ExpFit.defaultShow()
        removalShown = false    % the plotted points are the data minus a part of the fit (plotShow.remove)
        plotArea = []           % the window's plot and its panels (ViewExperimentPlot): what the saved .png copies
    end
    
    % properties (Hidden, SetAccess = protected)
    %     freqGenName = [];   % The name of the FG used in the experiment. Default is empty. Can be a cell array of names.
    %     givenFG     = [];   % The FG given during initilization.
    % end
    
    properties (Hidden, SetAccess = {?Trackable, ?SpcmCounter})
        isRunning = false;          % boolean, used to check if currently running.
        stopFlag = true;
        emergencyStopFlag = false;  % if true, we stop the experiment as soon as possible
        restartFlag = true;         % if true, then starting now the experiment will delete old data
        pausedAverage = false;
        clearAWG = true;            % if true, clear all waveforms and sequences from memory
    end

    properties (Hidden)
        % false while an unattended loop (ScanLoop) runs this experiment: no
        % dialogs at start - parameter changes restart it, and tracking
        % carries on with its current reference instead of asking.
        askQuestions = true;
        lastSavedFile = '';     % full path of the last file this experiment was saved to
    end
    
    properties (Dependent, Access = {?Experiment, ?ViewExperimentPlot, ?ViewExperimentRunControl}) % Inclusion of ?Experiment gives access to its subclasses
        totalNumberOfParams
    end
    
    % For plotting
    properties (Hidden, Access = {?Experiment, ?ViewExperimentPlot, ?ViewExperimentRunControl}) % Inclusion of ?Experiment gives access to its subclasses
        gAxes
        isPlotAlternate = false;
        isPlotAlternateAvailable = false;
        parameterName = 'parameters';
        
        % Default values, may be overridden by subclasses
        displayType1 = 'Normal';
        displayType2 = 'Referenced';

        % Axis labels for the experiment window. Empty = built from the parameters
        % ('Time (us)', 'FL (Normalized)'). Setup 7's experiments set them to the labels
        % their robust fits use (ExpPlotStyle), so the live plot reads like the fit figure.
        plotXLabel = '';            % bottom axis, normal and alternate views
        plotYLabel = '';            % left axis (colorbar in 2D), normal view
        plotYLabelAlternate = '';   % left axis, alternate view

        % The raw view: every detection window on its own, before any ratio (rawSignal).
        % Off where the alternate view already is the raw one (ESR).
        isPlotRaw = false;
        isPlotRawAvailable = true;
        displayTypeRaw = 'Raw windows';
    end
    
    properties (Constant)
        % Resolved from the location of the source tree this code is running
        % from, so that experiment discovery works in any checkout. It used
        % to be hardcoded to 'C:\lab\NV_LAB\src\...', which silently made
        % getExperimentNames() return nothing anywhere else.
        PATH_ALL_EXPERIMENTS = PathHelper.getSourceSubfolder('Experiment', 'Experiments');
        PATH_CALIBRATIONS = [Experiment.PATH_ALL_EXPERIMENTS, 'Calibrations\']
        
        EVENT_DATA_UPDATED = 'dataUpdated'                  % when something changed regarding the plot (new data, change in x\y axis, change in x\y labels)
        EVENT_PARAM_ITERATION_DONE = 'paramIterationDone'   % when a small parameter iteration is done (update progress bar)
        EVENT_EXP_RESUMED = 'experimentResumed'             % when the experiment is starting to run
        EVENT_EXP_PAUSED = 'experimentPaused'               % when the experiment stops from running
        EVENT_PLOT_ANALYZE_FIT = 'plot_analyzie_fit'        % when the experiment wants the plot to draw the fitting-function-analysis
        EVENT_PARAM_CHANGED = 'experimentParameterChanged'  % when one of the sequence params \ general params is changed
        EVENT_FIT_UPDATED = 'fitUpdated'                    % a fit was added to or cleared from the window
        EVENT_SAVE_STATE = 'saveStateChanged'               % this run was saved, or changed since

        % Exception handling
        EXCEPTION_ID_NO_EXPERIMENT = 'getExp:noExp';
        EXCEPTION_ID_NOT_CURRENT = 'getExp:notCurrExp';
        EXCEPTION_ID_NO_SEQUENCE_PREVIEW = 'exp:noSequencePreview';
    end
    
    %% General
    methods
        function sendEventDataUpdated(obj); obj.sendEvent(struct(obj.EVENT_DATA_UPDATED, true)); end
        function sendEventParamIterationDone(obj); obj.sendEvent(struct(obj.EVENT_PARAM_ITERATION_DONE, true)); end
        function sendEventExpResumed(obj); obj.sendEvent(struct(obj.EVENT_EXP_RESUMED, true)); end
        function sendEventExpPaused(obj); obj.sendEvent(struct(obj.EVENT_EXP_PAUSED, true)); end
        function sendEventPlotAnalyzeFit(obj); obj.sendEvent(struct(obj.EVENT_PLOT_ANALYZE_FIT, true)); end
        function sendEventParamChanged(obj); obj.sendEvent(struct(obj.EVENT_PARAM_CHANGED, true)); end
        
        function obj = Experiment(name)
            Setup.init();       % In case no one has done this before
            
            % If we explicitly called the constructor, and did not get it
            % by its name, the old Experiment of this kind will be deleted
            oldObjOrNan = removeObjIfExists(name);
            if isa(oldObjOrNan, 'Experiment')
                oldAxes = oldObjOrNan.gAxes;
                oldObjOrNan.delete();
                fprintf('Creating a new %s Experiment. All of its parameters were reset to default.\n', name)
            end
            
            obj@EventSender(name);
            obj@Savable(name);
            obj@EventListener({Tracker.NAME, StageScanner.NAME, SaveLoadCatExp.NAME});
            
            addBaseObject(obj);
            if exist('oldAxes', 'var')
                obj.gAxes = oldAxes;
            end
            
%             emptyValue = [];
%             emptyUnits = '';
%             obj.mCurrentXAxisParam = ExpParamDoubleVector('X axis', emptyValue, emptyValue, emptyUnits, obj.name);
%             obj.mCurrentYAxisParam = ExpParamDoubleVector('Y axis', emptyValue, emptyValue, emptyUnits, obj.name);
%             obj.signalParam = ExpResultDoubleVector('', emptyValue, emptyValue, emptyUnits, obj.name);
            
            obj.mCategory = Savable.CATEGORY_EXPERIMENTS; % will be overridden in Trackable
            
            obj.isTracking = true;   % Initialize tracking
            obj.trackThreshhold = 0.7;
            obj.shouldAutosave = true;

            % set the default FG in the MWChannel property
            % fgCell = FrequencyGenerator.getFG();
            % obj.MWChannel = fgCell{1}.switchMW.switchChannelName;
            sg = getObjByName(SignalGenerator.NAME);
            fgCell = sg.FGchannels;
            obj.MWChannel = {fgCell{1}.pgChannelName}; % this is temp, it should be chosen based on the default fg in signalGenerator
        end
        
        function S = buildSequence(obj)
            % Build this Experiment's pulse Sequence, WITHOUT touching any
            % hardware.
            %
            % This exists so that a GUI can show what the sequence looks
            % like while the user edits parameters, which it cannot do by
            % calling prepare(): prepare() configures the frequency
            % generator, pulse generator and SPCM as a side effect.
            %
            % An Experiment opts in by moving the sequence construction out
            % of prepare() into here, and having prepare() call it:
            %
            %   function prepare(obj)
            %       ... set up hardware ...
            %       S = obj.buildSequence();
            %       pg.setSequence(S);
            %       ...
            %   end
            %
            % The default implementation declines, and the GUI falls back to
            % offering an explicit (hardware-touching) preview instead.
            error(Experiment.EXCEPTION_ID_NO_SEQUENCE_PREVIEW, ...
                '%s does not support building its sequence without hardware.', class(obj));
        end

        function tf = hasSequencePreview(obj)
            % True when buildSequence() is implemented by this Experiment,
            % and so a live (hardware-free) sequence preview is available.
            mc = metaclass(obj);
            idx = strcmp({mc.MethodList.Name}, 'buildSequence');
            tf = any(idx) && ~strcmp(mc.MethodList(find(idx, 1)).DefiningClass.Name, 'Experiment');
        end

        function spec = guiParameterSpec(obj)
            % Which properties the experiment sidebar should offer for
            % editing, and how to present them.
            %
            % The default is built by reflection over the public properties,
            % which works for every Experiment without any per-class effort.
            % Override this to curate the list - order, labels, units and
            % closed sets of values - for an Experiment people use often.
            %
            % See also EXPGUIPARAM
            spec = ExpGuiParam.fromReflection(obj);
        end

        function cellOfStrings = getAllExpParameterProperties(obj)
            % Get all the property-names of properties from the
            % Experiment object that are from type "ExpParameter"
            allVariableProperties = obj.getAllNonConstProperties();
            isPropExpParam = cellfun(@(x) isa(obj.(x), 'ExpParameter'), allVariableProperties);
            cellOfStrings = allVariableProperties(isPropExpParam);
        end
        
        function robAndPausePrevious(obj, prevExp)
            % Copy parameters from previous experiment
            if isa(prevExp, 'Experiment') && isvalid(prevExp)
                prevExp.pause;
                
                % Get all the ExpParameter's from the previous experiment
                for paramNameCell = prevExp.getAllExpParameterProperties()
                    paramName = paramNameCell{:};
                    if isprop(obj, paramName)
                        % If the current experiment has this property also
                        obj.(paramName) = prevExp.(paramName);
                        obj.(paramName).expName = obj.name;  % expParam, I am (now) your parent!
                    end
                end
                
            else
                obj.sendError('Could not rob previous experiment - since it was not an experiment to begin with')
            end
        end

        function delete(obj)
            % We don't want to accidently save over current file
            if obj.isPastRun; return; end   % a past run's copy holds nothing of the live run's
            sl = SaveLoad.getInstance(Savable.CATEGORY_EXPERIMENTS);
            sl.clearLocal;
        end
    end

    %% Past runs: a run's file opened in its experiment window (pastRun)
    % A COPY of the experiment's class under its own name ('AWG Ramsey (past run)'), so the live
    % experiment is never touched. It is fitted, viewed and saved like a run that just ended,
    % and it never runs: run, restart and the setup's saves leave it alone (isPastRun), and its
    % Save writes the fits back into the file it came from (savePastRun), next to the data,
    % with the window's .png and .fig refreshed.
    methods
        function makePastRun(obj)
            % Turn a freshly made copy into a past-run viewer (pastRun does this).
            obj.isPastRun = true;
            obj.shouldAutosave = false;
            obj.isTracking = false;
            obj.adoptParams();
        end

        function loadPastRun(obj, file)
            % Load a saved run (a SaveLoad .mat) into this past-run copy and draw it.
            if ~obj.isPastRun
                obj.sendError(sprintf(['%s is the live experiment: a past run opens in its own ' ...
                    'window, pastRun(file).'], obj.name));
            end
            S = load(file, 'myStruct');
            if ~isfield(S, 'myStruct') || ~isstruct(S.myStruct)
                obj.sendError(sprintf('%s is not a saved run (no myStruct in it).', file));
            end
            M = S.myStruct;
            field = Experiment.findInSaved(M, obj.NAME);
            if isempty(field)
                found = Experiment.savedExpName(M);
                obj.sendError(sprintf('%s holds no %s run (it holds: %s).', file, obj.NAME, found));
            end
            obj.copySavedState(M.(field));
            obj.pastFileStruct = M;
            obj.pastField = field;
            obj.fitError = '';
            obj.fitDefaultsApplied = false;     % the file's fit options, then defaults under them
            if ~isempty(obj.fitSpec()); obj.ensureFitDefaults(); end
            try
                obj.isPlotAlternateAvailable = ~isempty(obj.alternateSignal());
            catch
                obj.isPlotAlternateAvailable = false;
            end
            if ~obj.isPlotAlternateAvailable && obj.isPlotAlternate; obj.isPlotAlternate = false; end
            obj.dataVersion = obj.dataVersion + 1;
            obj.savedFile = file;
            obj.savedVersion = obj.dataVersion;
            obj.checkGraphicAxes();
            if ~isempty(obj.gAxes)
                obj.plotResultsWhenSwitchingViews();
            end
            obj.sendEvent(struct(obj.EVENT_DATA_UPDATED, true, obj.EVENT_FIT_UPDATED, true, ...
                obj.EVENT_SAVE_STATE, true));
            fprintf('%s: %s, %d average%s\n', obj.name, file, obj.currIter, ExpFit.plural(obj.currIter));
        end

        function path = savePastRun(obj, path)
            % Save a past run's fits into its file (or path): the file's own struct, with this
            % experiment's fits, fitOptions and autoFit replaced. Its data are not touched.
            if isempty(obj.pastFileStruct)
                obj.sendError(sprintf('%s has no run loaded: nothing to save.', obj.name));
            end
            if ~exist('path', 'var') || isempty(path); path = obj.savedFile; end
            if ~endsWith(path, SaveLoad.SAVE_FILE_SUFFIX); path = [path, SaveLoad.SAVE_FILE_SUFFIX]; end
            myStruct = obj.pastFileStruct;
            es = myStruct.(obj.pastField);
            es.fits = obj.fits;
            es.fitOptions = obj.fitOptions;
            es.autoFit = obj.autoFit;
            myStruct.(obj.pastField) = es;
            save(path, 'myStruct');
            obj.pastFileStruct = myStruct;
            [folder, nm] = fileparts(path);
            obj.writePlot(folder, nm);
            obj.savedFile = path;
            obj.savedVersion = obj.dataVersion;
            obj.sendEvent(struct(obj.EVENT_SAVE_STATE, true));
            fprintf('%s saved to %s\n', obj.name, path);
        end
    end

    methods (Static)
        function field = findInSaved(M, expName)
            % The field of a saved run's struct that holds the experiment called expName.
            field = '';
            f = matlab.lang.makeValidName(expName);
            if isfield(M, f) && isstruct(M.(f)); field = f; return; end
            for g = fieldnames(M)'
                v = M.(g{1});
                if isstruct(v) && isscalar(v) && isfield(v, 'expName') && strcmp(v.expName, expName)
                    field = g{1}; return
                end
            end
        end

        function name = savedExpName(M)
            % The experiment a saved run's struct holds ('' if none): the one with expName and
            % data (signal), the way SaveLoad wrote it.
            name = '';
            for g = fieldnames(M)'
                v = M.(g{1});
                if isstruct(v) && isscalar(v) && isfield(v, 'expName') && isfield(v, 'signal')
                    name = v.expName; return
                end
            end
        end
    end

    methods (Access = protected)
        function copySavedState(obj, es)
            % A saved run's properties into this object: data, sweep, parameters, fits. Not
            % its links to devices (handle objects other than ExpParameters), which a file can
            % only hold as dead copies.
            mc = metaclass(obj);
            for f = fieldnames(es)'
                p = findobj(mc.PropertyList, 'Name', f{1});
                if isempty(p) || p(1).Constant || p(1).Dependent || any(strcmp(f{1}, {'name', 'expName'}))
                    continue
                end
                v = es.(f{1});
                if isa(v, 'handle') && ~isa(v, 'ExpParameter'); continue; end
                try
                    obj.(f{1}) = v;
                catch
                    % a property this version no longer takes that way: leave it
                end
            end
            obj.adoptParams();
            obj.restartFlag = false;
            obj.changeFlag = false;
            obj.currParamIter = obj.getTotalNumberOfParams();     % the run's last average was whole
        end

        function adoptParams(obj)
            % This object's ExpParameters name it as theirs, not the live experiment: a value
            % set on them must not reach the live one.
            for pn = obj.getAllExpParameterProperties()
                v = obj.(pn{1});
                if isa(v, 'ExpParameter'); v.expName = obj.name; end
            end
            for pn = {'mCurrentXAxisParam', 'topParam', 'mCurrentYAxisParam', 'rightParam', 'signalParam', 'signalParam2'}
                if isprop(obj, pn{1}) && isa(obj.(pn{1}), 'ExpParameter'); obj.(pn{1}).expName = obj.name; end
            end
        end
    end
       
    %% Setters
    methods
        function checkDetectionDuration(obj, newVal)
            % Returns an error if property is invalid.
            if ~isnumeric(newVal)
                obj.sendError('detectionDuration must be a number or a vector of numbers')
            end
            if ~all(newVal > 0)
                obj.sendError('DetectionDurations must be strictly positive! Ignoring.')
            end
        end
        
        function checkTimeScalar(obj, newVal)
            if ~isscalar(newVal)
                obj.sendError('Parameter must be a scalar! Ignoring.')
            end
            if ~ValidationHelper.isInBorders(newVal, obj.MIN_TAU, obj.MAX_TAU)
                errMsg = sprintf(...
                    'Parameter must be between %d and %d!', obj.MIN_TAU, obj.MAX_TAU);
                obj.sendError(errMsg);
            end
        end
        function checkPositive(obj, newVal)
            if newVal < 0
                obj.sendError('Parameter must be a positive! Ignoring.')
            end
        end
        
        function checkTimeVector(obj, newVal)
            if ~ValidationHelper.isValidVector(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Parameter must be a valid vector, and not too long! Ignoring.')
            end
            if ~ValidationHelper.isInBorders(newVal, obj.MIN_TAU, obj.MAX_TAU)
                errMsg = sprintf(...
                    'All values of the parameter must be between %d and %d!', obj.MIN_TAU, obj.MAX_TAU);
                obj.sendError(errMsg);
            end
        end
        
        function checkTimeVectorWithZero(obj, newVal)
            if ~ValidationHelper.isValidVector(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Parameter must be a valid vector, and not too long! Ignoring.')
            end
            if ~ValidationHelper.isInBorders(newVal, 0, obj.MAX_TAU)
                errMsg = sprintf(...
                    'All values of the parameter must be between %d and %d!', 0, obj.MAX_TAU);
                obj.sendError(errMsg);
            end
        end
        
        function checkTimeVectorOrMatrix(obj, newVal)
            if ~ValidationHelper.isValidVectorOrMatrix(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Parameter must be a valid vector, and not too long! Ignoring.')
            end
            if ~ValidationHelper.isInBorders(newVal, obj.MIN_TAU, obj.MAX_TAU)
                errMsg = sprintf(...
                    'All values of the parameter must be between %d and %d!', obj.MIN_TAU, obj.MAX_TAU);
                obj.sendError(errMsg);
            end
        end
        
        function checkMaxTime(obj, newVal)
            if ~ValidationHelper.isInBorders(newVal, 0, obj.MAX_TAU)
                errMsg = sprintf(...
                    'Parameter must be between %d and %d!', 0, obj.MAX_TAU);
                obj.sendError(errMsg);
            end
        end
        
        function checkChannels(obj, newVal)
            pg = getObjByName(PulseGenerator.NAME);
            if isempty(pg); throwBaseObjException(PulseGenerator.Name); end
            listOfAvailableChannels = pg.channelNames;
            if ~iscell(newVal)
                newVal = {newVal};
            end
            for i = 1:length(newVal)
                chan = newVal{i};
                if ~contains(chan, listOfAvailableChannels)
                    errMsg = sprintf('Channel %s could not be found! Aborting.', chan);
                    obj.sendError(errMsg)
                end
            end
        end
        
        function checkFrequencyVector(obj, newVal)
            if ~ValidationHelper.isValidVector(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Frequency must be a valid vector, and not too long! Ignoring.')
            end
        end
        
        function checkFrequencyScalar(obj, newVal)
            if ~isscalar(newVal)
                obj.sendError('Frequency must be scalar')
            end
        end
        
        function checkAmplitude(obj, newVal)
            if ~isscalar(newVal) && length(newVal) > FrequencyGenerator.nChannelsAvailable
                obj.sendError('Invalid number of amplitudes for Experiment! Ignoring.')
            end
        end
        
        function checkAmplitudeVector(obj, newVal)
            if ~ValidationHelper.isValidVector(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Amplitudes must be a valid vector, and not too long! Ignoring.')
            end
        end

        function checkPhase(obj, newVal)
            if ~isscalar(newVal) && length(newVal) > FrequencyGenerator.nChannelsAvailable
                obj.sendError('Invalid number of amplitudes for Experiment! Ignoring.')
            end
        end
        
        function checkPhaseVector(obj, newVal)
             if ~ValidationHelper.isValidVector(newVal, obj.MAX_VECTOR_LENGTH)
                obj.sendError('Invalid number of amplitudes for Experiment! Ignoring.')
            end
        end

        function checkNumberOfChannels(obj, newVal)
            if ~isscalar(newVal)
                obj.sendError('Number of channels must be scalar!')
            end
            if ~ValidationHelper.isValuePositiveInteger(newVal)
                obj.sendError('Number of channels must be a positive integer!')
            end
            % if ~ValidationHelper.isInBorders(newVal, 1, FrequencyGenerator.nChannelsAvailable)
            %     obj.sendError('Number of channels cannot exceed the number of available channels!')
            % end
        end
        
        function checkBoolean(obj, newVal)
            if ~isscalar(newVal)
                obj.sendError('Parameter must be scalar!')
            end
            if ~ValidationHelper.isTrueOrFalse(newVal)
                errMsg = sprintf(...
                    'Parameter must be true or false!');
                obj.sendError(errMsg);
            end
        end
        
        function checkState(obj, newVal)
            % if ~all(newVal == 1 || newVal == 0 || newVal == -1)
            if ~all(ismember(newVal, [-1, 0, 1]))   % (DAQ_father_class had this inverted: it rejected the valid values)
                errMsg = sprintf(...
                    'Parameter must be 0, +1 or -1!');
                obj.sendError(errMsg);
            end
        end
        
        function checkGreenLaserPower(obj, newVal)
            laser = getObjByName('Green Laser');
            [~, laserParts] = laser.getContollableParts();
            % Now assumes laser changing the first laser part:
            laserPart = laserParts{1};
            if ~ValidationHelper.isInBorders(newVal, laserPart.minValue, laserPart.maxValue)
                obj.sendError('Laser power is out of range!')
            end
        end
        
        function checkMode(obj, newVal)
            switch newVal
                case 'CW'
                case 'pulsed'
                otherwise
                    obj.sendError('Unknown mode! Ignoring.')
            end
        end
        
       
        function set.detectionDuration(obj, newVal)
            % MATLAB setter, that cannot be overridden in subclasses, per
            % MathWorks design. We therefore use checkDetectionDuration(),
            % which can be overridden.
            checkDetectionDuration(obj, newVal);
            % If we got here, then newVal is OK.
            obj.detectionDuration = newVal;
            obj.changeFlag = true;  %#ok<MCSUP> % We need to update the PG
        end
        
        function set.referenceDetectionDuration(obj, newVal)
            % MATLAB setter, that cannot be overridden in subclasses, per
            % MathWorks design. We therefore use checkDetectionDuration(),
            % which can be overridden.
            checkDetectionDuration(obj, newVal);
            % If we got here, then newVal is OK.
            obj.referenceDetectionDuration = newVal;
            obj.changeFlag = true;  %#ok<MCSUP> % We need to update the PG
        end
        
        function set.averages(obj, newVal)
            if ~isscalar(newVal) || ~ValidationHelper.isValuePositiveInteger(newVal)
                obj.sendError('averages must be a positive integer!')
            end
            obj.averages = newVal;
        end
        
        function set.repeats(obj, newVal)
            if ~isscalar(newVal) || ~ValidationHelper.isValuePositiveInteger(newVal)
                obj.sendError('repeats must be a positive integer!')
            end
            obj.repeats = newVal;
            obj.changeFlag = true;  %#ok<MCSUP> % We need to update the PG
        end
        
        function set.laserInitializationDuration(obj ,newVal)	% newVal in microsec
            checkTimeScalar(obj, newVal)
            % If we got here, then newVal is OK.
            obj.laserInitializationDuration = newVal;
            obj.changeFlag = true; %#ok<MCSUP> % We need to update the PG
        end
        
        function set.shouldAutosave(obj, newVal)
            checkBoolean(obj, newVal)
            % If we got here, then newVal is OK.
            obj.shouldAutosave = newVal;
        end
        
        function set.autoFit(obj, newVal)
            if islogical(newVal) || isnumeric(newVal)   % true = fit when the run ends
                newVal = BooleanHelper.ifTrueElse(isscalar(newVal) && logical(newVal), 'end', 'off');
            end
            newVal = lower(char(newVal));
            if ~ismember(newVal, {'off', 'end', 'average'})
                obj.sendError('autoFit must be ''off'', ''end'' (when a run ends) or ''average'' (after every average)');
            end
            obj.autoFit = newVal;
        end

        function set.fitOptions(obj, newVal)
            if isempty(newVal); newVal = struct(); end
            if ~isstruct(newVal) || ~isscalar(newVal)
                obj.sendError('fitOptions must be a struct of options for the robust fit, e.g. struct(''nLines'', 1)');
            end
            changed = ~isequaln(obj.fitOptions, newVal);
            oldProj = ExpFit.projectionOf(obj.fitOptions);
            obj.fitOptions = newVal;
            newProj = ExpFit.projectionOf(newVal);
            if ~strcmp(oldProj, newProj)
                % "|1> only" fits |1> alone, and the plot then shows |1> alone too
                obj.plotShow = ExpFit.projectionShow(obj.plotShow, newProj); %#ok<MCSUP>
            end
            if changed
                % the window's controls and its parameter dialog show these: tell them
                obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true));
            end
        end

        function set.isTracking(obj, newVal)
            checkBoolean(obj, newVal)
            % If we got here, then newVal is OK.
            obj.isTracking = newVal;
        end
        
        function set.trackThreshhold(obj ,newVal)	% newVal between 0 and 1
            if ~isscalar(newVal)
                obj.sendError('trackThreshhold must be a scalar! Ignoring.')
            end
            if ~ValidationHelper.isInBorders(newVal, 0, 1)
                errMsg = sprintf(...
                    'trackThreshhold must be between %d and %d!', 0, 1);
                obj.sendError(errMsg);
            end
            % If we got here, then newVal is OK.
            obj.trackThreshhold = newVal;
        end
        
        function set.TrackWithIR(obj, newVal)
            checkBoolean(obj, newVal)
            % If we got here, then newVal is OK.
            obj.TrackWithIR = newVal;
        end

        function set.fixDelays(obj, newVal)
            checkBoolean(obj, newVal)
            % If we got here, then newVal is OK.
            obj.fixDelays = newVal;
            obj.changeFlag = true;  %#ok<MCSUP> % We need to update the PG
        end
        
        function set.countWithLifeTime(obj, newVal)
            % allows to measure counts from spcm histogram and to access
            % lifetime data or sort counts according to time bins.
            checkBoolean(obj, newVal)
            % If we got here, then newVal is OK.
            obj.countWithLifeTime = newVal;
            spcm = getObjByName(Spcm.NAME);
            if isa(spcm, 'SpcmTimeTaggerControlledNiDaqEnabled') %currently available only with the timetagger
                spcm.countWithLifeTime = obj.countWithLifeTime;
            elseif isa(spcm, 'SpcmTimeTaggerControlledArduinoDaqEnabled')
                spcm.countWithLifeTime = obj.countWithLifeTime;
            end
            obj.changeFlag = true; %use different method to compute counts
        end
        
        function totalParamNum = get.totalNumberOfParams(obj)
            totalParamNum = getTotalNumberOfParams(obj);
        end
    end
    
    %% Running
    methods
        function run(obj)
            %%% Primary function of class. Runs the Experiment.
            if obj.isPastRun
                obj.sendWarning(sprintf(['%s is a past run, opened from its file: it can be fitted and ' ...
                    'saved, not run. Run the live %s instead.'], obj.name, obj.NAME));
                return
            end

            % This Experiment is running and is therefore the current one.
            obj.getSetCurrentExp(obj.NAME);
            
            % Before we start, we want to initialize all devices
            obj.prepare;

            paramsSnapshotTaken = false;
            if obj.changeFlag && obj.currIter == 0
                % Since there is no data, we can just restart without
                % asking.
                obj.sendEventParamChanged;
                paramsSnapshotTaken = true;
                obj.changeFlag = false;
                obj.restartFlag = true;
            elseif obj.changeFlag
                % We might not be able to continue with the old Experiment,
                % since something critical has changed
                obj.sendEventParamChanged;
                paramsSnapshotTaken = true;
                obj.changeFlag = false;

                % Dialog box
                strQuestion = sprintf('Critical parameters have been changed!\n Do you want to restart the Experiment?');
                strTitle = 'Parameters changed';
                if ~obj.askQuestions || QuestionUserYesNo(strTitle, strQuestion)
                    obj.restartFlag = true;
                end
            end
            if obj.restartFlag
                % A new run gets its own parameter snapshot, and with it its own file name.
                % Without this, Restart with unchanged parameters autosaved over the previous
                % run's file, under the previous run's start time.
                if ~paramsSnapshotTaken
                    obj.sendEventParamChanged;
                end
                % Resetting data
                obj.reset;
                obj.restartFlag = false;    % If we pause now, it will already be the middle of an experiment, and we want to be able to resume it.
                
                if obj.isTracking
                    tracker = getObjByName(Tracker.NAME);
                    if isempty(tracker); throwBaseObjException(Tracker.Name); end
                    trackablePos = tracker.getTrackable(TrackablePosition.NAME);
                    if obj.askQuestions && ~trackablePos.isHistoryEmpty ...
                            && QuestionUserYesNo('Restart tracking?', 'Do you want to restart tracking?')
                        trackablePos.resetTrack
                    end
                end
            end
            
            % Turn on helmholtz if exist
            h = getObjByName('Helmholtz');
            if ~isempty(h)
                if strcmp(h.helmControl, h.CONTROL_STATE{2})
                    h.output('on');
                    pause(0.5);
                end
            end
            
            % Starting
            GuiControllerExperiment(obj.name).start;
            
            obj.stopFlag = false;
            obj.emergencyStopFlag = false;  % In case we stopped the experiment abruptly
            obj.isRunning = true;
            if obj.currParamIter == obj.totalNumberOfParams
                obj.currParamIter = 0;
            end
            sendEventExpResumed(obj);
            
            first = obj.currIter + 1;	% If we paused and did not restart, this is not 1
            
            for i = first : obj.averages
                obj.currIter = i;
                if obj.currParamIter >= obj.totalNumberOfParams
                    obj.currParamIter = 0;
                end
                try

                    perform(obj);
                    if obj.checkEmergencyStop() && obj.currParamIter < obj.totalNumberOfParams
                        obj.currIter = obj.currIter - 1; % This iteration did not succeed
                        obj.sendWarning('Experiment emergency stop!')
                        break;
                    end
                    if obj.restartAverageFlag
                        obj.currIter = obj.currIter - 1; % This iteration did not succeed
                        obj.clearUncompleteRun;
                        break;
                    end
                    obj.dataVersion = obj.dataVersion + 1;  % one more average than the last save
                    plotResults(obj);
                    obj.fitDuringRun(false);    % Auto-fit, or a fit asked for during the average
                    obj.averagesTimeStamp(i,:) = clock;
                    sendEventDataUpdated(obj)   % Saves, and maybe other things
                    percentage = i/obj.averages*100;
                    percision = log10(obj.averages);    % Enough percision, according to division result
                    fprintf('%.*f%%\n', percision, percentage)
                    
                    if obj.stopFlag
                        break
                    end

                catch err
                    obj.currIter = obj.currIter - 1; % This iteration did not succeed
                    err2warning(err)
                    break
                end
            end

            if obj.restartAverageFlag
                obj.restartAverageFlag = false;
                obj.run;
            end

            obj.isRunning = false;
            obj.stopFlag = true;
            obj.wrapUp;
            obj.fitDuringRun(true);     % Auto-fit 'end': before the autosave, so the file has it

            % Autosave when the run stops -- completed, paused, or halted. The save itself is
            % SaveLoadCatExp's, on the paused event just below (when shouldAutosave), so the
            % run has one file. Saying why here lets onEvent print it with the file's path.
            % currIter >= first: at least one average completed in THIS invocation.
            % (DAQ_father_class also called obj.save here, which wrote a second file, named
            % by the end time, next to the one the paused event writes.)
            if obj.shouldAutosave && obj.currIter >= first
                if obj.currIter >= obj.averages
                    obj.autosaveReason = sprintf('run completed, %d averages', obj.currIter);
                else
                    obj.autosaveReason = sprintf('run stopped after %d of %d averages', ...
                        obj.currIter, obj.averages);
                end
            end
            sendEventExpPaused(obj);    % SaveLoadCatExp autosaves on this
            if ~isempty(obj.autosaveReason)
                % No success event arrived -- the save did not complete
                obj.autosaveReason = '';
                obj.sendWarning('Autosave was requested, but no file was written.')
            end
            % Turn off helmholtz if exist
            if ~isempty(h)
                if strcmp(h.helmControl, h.CONTROL_STATE{2})
                    h.output('off');
                end
            end
        end
        
        function pause(obj)
            obj.stopFlag = true;
        end
        
        function emergencyStop(obj)
            obj.emergencyStopFlag = true;
            obj.pause;
        end
        
        function stop = checkEmergencyStop(obj)
            drawnow     % Oddly, this causes us to change the value of obj.emergencyStopFlag RIGHT NOW, and not wait for the queue
            stop = obj.emergencyStopFlag;
        end
        
        function restart(obj)
            obj.restartFlag = true;
            obj.changeFlag = false;     % It doesn't matter, since we are restarting anyway
            obj.run;
        end
        
        function clearUncompleteRun(obj)
            if obj.isPastRun; return; end   % a past run's data are its file's
            switch length(size(obj.signal)) % 1st is meas/ref, last is averages
                case 3 % one parameter
                    obj.signal(:, :, obj.currIter + 1) = 0;
                case 4 % two parameters
                    obj.signal(:, :, :, obj.currIter + 1) = 0;
                case 5 % three parameters
                    obj.signal(:, :, :, :, obj.currIter + 1) = 0;
                otherwise % wtf?
                    obj.sendError('Cannot clear last run');
            end
            obj.currParamIter = 0;
            obj.sendEventParamIterationDone();
        end
        
        function data = getData(obj)
            data = {obj.mCurrentXAxisParam, obj.signalParam, obj.signalParam2};
        end
        
        function data = getAltData(obj)
            altData = obj.alternateSignal();
            data = [{obj.mCurrentXAxisParam}, altData];
        end
        
        function plotSequence(obj, varargin)
            % Plots the sequence, can input an optional axis handle
            obj.prepare();
            pg = getObjByName(PulseGenerator.NAME);
            if isempty(pg); throwBaseObjException(PulseGenerator.Name); end
            axisHandle = pg.plotSequence(varargin{:});
            title(axisHandle, obj.NAME)
            obj.wrapUp(); % we called obj.prepare(); so we should also turn everything off.
        end
        
        function plotDelayedSequence(obj, varargin)
            % Plots the sequence, can input an optional axis handle
            obj.prepare();
            pg = getObjByName(PulseGenerator.NAME);
            if isempty(pg); throwBaseObjException(PulseGenerator.Name); end
            axisHandle = pg.plotDelayedSequence(varargin{:});
            title(axisHandle, sprintf('%s - with delays fixed', obj.NAME));
        end

        function S = getSequence(obj)
            obj.prepare();
            pg = getObjByName(PulseGenerator.NAME);
            S = pg.sequence;
        end

        function loadJsonParams(obj, params, jsonLocation)
            % Loading properties to the experiment from Json file
            % 'params': Cell array of properties to load ({'frequency', 'amplitude'}). 'all' for load all avaliable properties
            % 'jsonLocation': Full address of the json file. With no input, using the file from the address in the 'setupParamsLocation' at 'c\lab'
            if ~exist('params', 'var')
                params = 'all';
            end
            if ~exist('jsonLocation', 'var')
                jsonLocation = '';
            end
            if ~iscell(params); params = {params}; end
            loadedParams = JsonInfoReader.getParams(jsonLocation);
            if ~any(strcmpi(params, 'all'))
                fields = fieldnames(loadedParams);
                for i = 1:length(fields)
                    if ~any(strcmp(fields{i}, params))
                        loadedParams = rmfield(loadedParams, fields{i});
                    end
                end
            end
            obj.loadStateFromStruct(loadedParams);
        end
        
        function saveJsonParams(obj, params, jsonLocation)
            % Write parameters to Json file
            % 'params': Cell array of properties to save ({'frequency', 'amplitude'}). 'all' for save all avaliable properties
            % 'jsonLocation': Full address of the json file. With no input, using the file from the address in the 'setupParamsLocation' at 'c\lab'
            if ~exist('params', 'var')
                params = 'all';
            end
            if ~exist('jsonLocation', 'var')
                jsonLocation = '';
            end
            if ~iscell(params); params = {params}; end
            if any(strcmpi(params, 'all'))
                params = properties(obj);
            end
            paramsStruct = struct;
            for i = 1:length(params)
                if isprop(obj, params{i})
                    paramsStruct.(params{i}) = obj.(params{i});
                end
            end
            JsonInfoReader.setParams(paramsStruct, jsonLocation);
        end
        
    end
    
    %% Defining the Experiment; to be overridden
    methods (Abstract, Access = protected)
        % Specifics of each of the experiments
        
        prepare(obj) 
        % Initialize devices (SPCM, PulseGenerator, etc.)
        
        perform(obj)
        % Perform the main part of the experiment.
        
        wrapUp(obj)
        % Closes everything
        
        alternateSignal(obj)
        % Returns alternate view of the data, ExpParam (yParam), if 
        % possible. If not, it returns an empty variable.
        % Can return a cell array ExpParams. If it is a cell array, then
        % the last cell is a cell of strings which indiciates what are the
        % ExpParams - Options: {'yParam', 'yParam2', 'yParam2+', 'xParam'}
        % Do not use both 'yParam2' and 'yParam2+'.
        % More can be added as needed.
    end
        
    %% Plotting
    methods
        function addGraphicAxes(obj, gAxes)
            % "Setter" for the axes, when they are created in the GUI
            if ~(isgraphics(gAxes) && isvalid(gAxes))
                obj.sendWarning('Graphic Axes were not created. Plotting is unavailable');
                return
            end
            obj.gAxes = gAxes;
        end

        function checkGraphicAxes(obj)
            if  ~isempty(obj.gAxes) && ~(isgraphics(obj.gAxes) && isvalid(obj.gAxes))
                % gAxes are no longer available, so we discard them
                obj.gAxes = [];
            end
        end
    end

    %% Fitting and saving: what the experiment window's Fit and Save buttons call
    methods
        function spec = fitSpec(obj) %#ok<MANU>
            % FITSPEC Which robust fitter this experiment uses, and the window's options for
            % it (see ExpFit). [] = no fit. A class with a fit overrides this in one line:
            %     function spec = fitSpec(obj); spec = ExpFit.esr(obj); end
            spec = [];
        end

        function varargout = fit(obj, opts, view)
            %FIT Fit what the window shows with this experiment's robust fitter, and draw it there.
            %
            %   o = a.fit;                         % the same as the window's Fit button
            %   o = a.fit(struct('nLines', 1));    % options for the fitter. They stay (a.fitOptions);
            %                                      % an empty value puts one back to the default
            %   o = a.fit([], 'raw');              % a view: 'normal' | 'alternate' | 'raw'
            %   a.fit(struct('plotIt', true));     % and the fitter's own figure (Open In Figure)
            %
            % In the normal view this IS o = esrFitRobust(struct('exp', a, ...)) -- or rabi,
            % ramsey, echo, t1: the same call and the same out. In the alternate and raw views
            % every trace is fitted on its own and o is a cell, one out per trace. plotIt and
            % verbose (default true) apply to this call only.
            %
            % The fit is kept in a.fits, drawn on the window and saved with the data (save
            % again if the run was already saved: the window's Save button, or a.saveToFile).
            % a.clearFit removes it; a new run clears it.
            spec = obj.fitSpec();
            if isempty(spec)
                obj.sendError(sprintf('%s has no fit. Its class can add one by overriding fitSpec.', obj.name));
            end
            obj.ensureFitDefaults();
            if ~exist('opts', 'var') || isempty(opts); opts = struct(); end
            if ~exist('view', 'var') || isempty(view); view = obj.currentView(); end
            view = obj.checkView(view);
            if obj.currIter == 0
                obj.sendError(sprintf('%s has no data to fit yet.', obj.name));
            end

            % plotIt and verbose are for this call. The rest are the fitter's options, and stay
            % for the next fit and the window's controls.
            plotIt = false; verbose = true;
            if isfield(opts, 'plotIt'); plotIt = logical(opts.plotIt); opts = rmfield(opts, 'plotIt'); end
            if isfield(opts, 'verbose'); verbose = logical(opts.verbose); opts = rmfield(opts, 'verbose'); end
            merged = obj.fitOptions;
            for f = fieldnames(opts)'
                if isempty(opts.(f{1}))
                    if isfield(merged, f{1}); merged = rmfield(merged, f{1}); end
                else
                    merged.(f{1}) = opts.(f{1});
                end
            end
            obj.fitOptions = merged;

            try
                [rec, outs] = ExpFit.run(obj, spec, view, merged, plotIt, verbose);
            catch err
                obj.fitError = err.message;
                obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true));
                rethrow(err);
            end
            obj.fitError = '';
            obj.fits.(view) = rec;
            obj.dataVersion = obj.dataVersion + 1;
            obj.syncSaveStruct();
            obj.redrawFit(view);
            obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true, obj.EVENT_SAVE_STATE, true));
            if nargout > 0
                if numel(outs) == 1; varargout{1} = outs{1}; else; varargout{1} = outs; end
            end
        end

        function clearFit(obj, view)
            %CLEARFIT Remove the fit from the window, and from what a save writes.
            %   a.clearFit          % the view the window shows
            %   a.clearFit('all')
            if ~exist('view', 'var') || isempty(view); view = obj.currentView(); end
            if strcmpi(view, 'all')
                views = ExpFit.VIEWS;
            else
                views = {obj.checkView(view)};
            end
            for v = views
                obj.fits.(v{1}) = [];
            end
            obj.fitError = '';
            obj.dataVersion = obj.dataVersion + 1;
            obj.syncSaveStruct();
            obj.redrawFit(obj.currentView());
            obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true, obj.EVENT_SAVE_STATE, true));
        end

        function requestFit(obj)
            % The window's Fit button. During a run the fit waits for the current average to
            % end: fitting mid-average would hold the acquisition up at an arbitrary point.
            if obj.isRunning
                obj.fitRequested = true;
                obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true));
            else
                obj.fit();
            end
        end

        function ensureFitDefaults(obj, force)
            % Read this kind of experiment's fit defaults (ExpFit.loadDefaults: the JSON in
            % Setup 7\jsons\fitDefaults) into fitOptions and autoFit -- once per experiment
            % object, filling in only what is not set already. force: read them again, and
            % let them replace what is set (the parameter dialog's Reset to defaults).
            if ~exist('force', 'var'); force = false; end
            if obj.fitDefaultsApplied && ~force; return; end
            obj.fitDefaultsApplied = true;
            spec = obj.fitSpec();
            if isempty(spec); return; end
            [d, af] = ExpFit.loadDefaults(spec);
            if force
                obj.fitOptions = d;
                if isempty(af); af = 'off'; end
                obj.autoFit = af;
                return
            end
            if ~isempty(fieldnames(d))
                obj.fitOptions = ExpFit.mergeOptions(d, obj.fitOptions);
            end
            if ~isempty(af) && strcmp(obj.autoFit, 'off'); obj.autoFit = af; end
        end

        function rec = fitOf(obj, view)
            % The fit record of a view (see ExpFit), [] if there is none.
            rec = [];
            if isstruct(obj.fits) && isfield(obj.fits, view)
                rec = obj.fits.(view);
            end
        end

        function tf = canFit(obj)
            % Whether the window can offer a fit: a spec, its fitter on the path, and a 1D plot
            % drawn by Experiment.plotResults (a class that draws its own would not show it).
            spec = obj.fitSpec();
            tf = ~isempty(spec) && ExpFit.isAvailable(spec) && obj.usesBasePlot() && obj.nDim == 1;
        end

        function view = currentView(obj)
            % What the window shows: 'normal', 'alternate' (displayType2) or 'raw' (the
            % detection windows themselves).
            if obj.isPlotRaw && obj.hasRawView()
                view = 'raw';
            elseif obj.isPlotAlternate
                view = 'alternate';
            else
                view = 'normal';
            end
        end

        function tf = hasRawView(obj)
            tf = obj.isPlotRawAvailable && obj.usesBasePlot() && obj.nDim == 1;
        end

        function [x, traces] = viewTraces(obj, view)
            % The traces a view shows, as plain vectors. traces(k): name, y, e, and raw (true
            % for counts -- kcps or V -- rather than a ratio).
            switch obj.checkView(view)
                case 'raw'
                    params = obj.rawSignal();
                case 'alternate'
                    params = obj.alternateSignal();
                otherwise
                    params = {obj.signalParam, obj.signalParam2, {'yParam', 'yParam2'}};
            end
            x = obj.mCurrentXAxisParam.value;
            ps = {};
            if iscell(params)
                keys = params{end};
                for i = 1:numel(keys)
                    switch keys{i}
                        case 'yParam'
                            ps{end+1} = params{i}; %#ok<AGROW>
                        case {'yParam2', 'yParam2+'}
                            if iscell(params{i}); ps = [ps, params{i}]; else; ps{end+1} = params{i}; end %#ok<AGROW>
                        case 'xParam'
                            x = params{i}.value;
                    end
                end
            elseif ~isempty(params)
                ps = {params};
            end
            traces = struct('name', {}, 'y', {}, 'e', {}, 'raw', {}, 'label', {});
            for i = 1:numel(ps)
                p = ps{i};
                if ~isa(p, 'ExpParameter') || isempty(p.value); continue; end
                name = p.desc;      % the legend's name; '' for a lone unnamed trace
                if isempty(name) && numel(ps) > 1; name = sprintf('trace %d', i); end
                [~, label] = obj.plotLabels(obj.mCurrentXAxisParam, p, ~strcmp(view, 'normal'), strcmp(view, 'raw'));
                traces(end+1) = struct('name', name, 'y', reshape(p.value, 1, []), ...
                    'e', reshape(p.sterr, 1, []), 'raw', ~strcmpi(p.units, 'Normalized'), ...
                    'label', label); %#ok<AGROW>
            end
        end

        function params = rawSignal(obj)
            % RAWSIGNAL The raw view: every detection window on its own, averaged, before any
            % ratio, in the detector's units. Same format as alternateSignal; the names come
            % from rawWindowNames.
            units = Spcm.signalUnits();
            n = min(obj.currIter, size(obj.signal, 3));
            if n == 0 || isempty(obj.signal) || ndims(obj.signal) ~= 3
                params = ExpResultDoubleVector('fluorescence', [], [], units, obj.NAME);
                return
            end
            nWin = size(obj.signal, 1);
            names = obj.rawWindowNames(nWin);
            for k = numel(names)+1 : nWin
                names{k} = sprintf('window %d', k);
            end
            p = cell(1, nWin);
            for k = 1:nWin
                S = reshape(obj.signal(k, :, 1:n), [], n);
                E = reshape(obj.sterr(k, :, 1:n), [], n);
                if n > 1
                    E = obj.getCombinedSterr(S, E);
                    S = mean(S, 2);
                end
                p{k} = ExpResultDoubleVector('fluorescence', S, E, units, obj.NAME, names{k});
            end
            if nWin == 1
                params = p{1};
            else
                params = {p{1}, p(2:end), {'yParam', 'yParam2+'}};
            end
        end

        function names = rawWindowNames(obj, nWin) %#ok<INUSL>
            % What each detection window measures, for the raw view's legend. Subclasses
            % override this with their own (rows of obj.signal, in order).
            if nWin == 2
                names = {'signal', 'reference'};
            else
                names = arrayfun(@(k) sprintf('window %d', k), 1:nWin, 'UniformOutput', false);
            end
        end

        function varargout = saveToFile(obj, path)
            %SAVETOFILE Save this run now: data, parameters and fits.
            %
            %   a.saveToFile             % over the file this run was saved to; if none, where
            %                            % the autosave would have put it (_AutoSave)
            %   a.saveToFile(fullPath)   % somewhere else
            %
            % For runs with shouldAutosave = false, and for fits added after the autosave. The
            % window's plot (.png and .fig, fit included) is saved next to it, as always.
            % A past run (pastRun) saves into its own file: savePastRun.
            if obj.isPastRun && obj.currIter > 0
                if ~exist('path', 'var'); path = ''; end
                p = obj.savePastRun(path);
                if nargout > 0; varargout{1} = p; end
                return
            end
            if obj.currIter == 0
                obj.sendWarning(sprintf('%s has no data: nothing to save.', obj.name));
                if nargout > 0; varargout{1} = ''; end
                return
            end
            sl = SaveLoad.getInstance(Savable.CATEGORY_EXPERIMENTS);
            key = matlab.lang.makeValidName(obj.name);
            haveSnapshot = strcmp(obj.current, obj.NAME) && isstruct(sl.mLocalSaveStruct) ...
                && isfield(sl.mLocalSaveStruct, key) && ischar(sl.mLoadedFileName);
            if ~haveSnapshot
                % Another experiment ran after this one, and SaveLoad holds its snapshot.
                Experiment.getSetCurrentExp(obj.NAME);
                sl.saveParamsToLocalStruct();
                warning('Experiment:saveSnapshot', ['%s: another experiment ran after this one, so ' ...
                    'the setup''s parameters saved with it (lasers, stage, ...) are as they are now, not ' ...
                    'as they were during the run. Its own parameters, data and fits are its own.'], obj.name);
            end
            sl.saveResultsToLocalStruct();
            if ~exist('path', 'var') || isempty(path)
                if ~isempty(obj.savedFile)
                    path = obj.savedFile;
                else
                    path = [SaveLoad.PATH_DEFAULT_AUTO_SAVE, sl.mLoadedFileName];
                end
            end
            if ~endsWith(path, SaveLoad.SAVE_FILE_SUFFIX)
                path = [path, SaveLoad.SAVE_FILE_SUFFIX];
            end
            sl.saveLocalStructToFile(path);     % its event saves the plot and marks this run saved
            fprintf('%s saved to %s\n', obj.name, path);
            if nargout > 0; varargout{1} = path; end
        end

        function [state, detail] = saveStatus(obj)
            %SAVESTATUS Whether this run is saved, for the window.
            %   state: 'empty' | 'running' | 'unsaved' | 'saved' | 'modified'
            %   detail: a line saying more (for 'saved', the file)
            if obj.isRunning
                state = 'running';
                if obj.shouldAutosave
                    detail = 'autosaves when the run ends';
                else
                    detail = 'autosave is OFF for this run';
                end
            elseif obj.currIter == 0
                state = 'empty';
                detail = 'no data yet';
            elseif isempty(obj.savedFile)
                state = 'unsaved';
                detail = 'not saved';
            elseif obj.savedVersion == obj.dataVersion
                state = 'saved';
                detail = obj.savedFile;
            else
                state = 'modified';
                detail = sprintf('changed since it was saved to %s', obj.savedFile);
            end
        end
    end

    methods (Access = protected)
        function fitDuringRun(obj, atEnd)
            % Called by run: after each average (atEnd = false) and when the run ends. Fits if
            % Auto-fit asks for it here, or the window's Fit button was pressed during the run.
            if ~isempty(obj.fitSpec()); obj.ensureFitDefaults(); end    % a default Auto-fit
            want = obj.fitRequested || strcmp(obj.autoFit, 'average') ...
                || (atEnd && strcmp(obj.autoFit, 'end'));
            if ~want || obj.currIter == 0 || ~obj.canFit()
                if atEnd; obj.fitRequested = false; end
                return
            end
            verbose = obj.fitRequested || atEnd;    % not a report after every average
            obj.fitRequested = false;
            try
                obj.fit(struct('verbose', verbose));
            catch err
                warning('Experiment:autoFit', '%s: the fit failed: %s', obj.name, err.message);
            end
        end

        function syncSaveStruct(obj)
            % Bring SaveLoad's copy of this run up to date after a fit changed, so the autosave
            % at the end of a run writes the fit made just before it. During a run there is no
            % need: the data-updated event after every average does it.
            if obj.isRunning || obj.isPastRun || ~strcmp(obj.NAME, obj.current); return; end
            sl = SaveLoad.getInstance(Savable.CATEGORY_EXPERIMENTS);
            if isstruct(sl.mLocalSaveStruct) ...
                    && isfield(sl.mLocalSaveStruct, matlab.lang.makeValidName(obj.name))
                sl.saveResultsToLocalStruct();
            end
        end

        function redrawFit(obj, view)
            % Draw a view's fit on the window, if the window shows that view.
            obj.checkGraphicAxes();
            if isempty(obj.gAxes) || obj.nDim ~= 1 || ~obj.usesBasePlot() ...
                    || ~strcmp(view, obj.currentView())
                return
            end
            % A zoom since the last draw is the user's: held. Then drawn WITHOUT taking the
            % limits as the automatic ones -- nothing reset them, so they may be that zoom, and
            % the auto-scale (Home) button would then "restore" to it.
            ExpPlotStyle.noteUserLimits(obj.gAxes);
            ExpFit.drawOverlay(obj.gAxes, obj.fitOf(view), obj.currIter, obj.plotShow);
            obj.finishPlot(false);
        end

        function finishPlot(obj, fresh)
            % After every draw of the window's plot: data tips that say what a point is, a
            % legend click that hides / shows a series, what plotShow hides, and the limits
            % (a user's zoom is held across averages; see ExpPlotStyle.noteUserLimits).
            % fresh: the limits were just put back to automatic (plotResults), so they are
            % what the auto-scale button returns to.
            if ~exist('fresh', 'var'); fresh = true; end
            ax = obj.gAxes;
            if isempty(ax) || ~isgraphics(ax) || obj.nDim ~= 1; return; end
            try
                [xName, yName] = ExpFit.axisNames(ax);
                extra = {};
                if ~isempty(obj.topParam) && isa(obj.topParam, 'ExpParameter') && ~isempty(obj.topParam.value)
                    extra = {obj.topParam.label, reshape(obj.topParam.value, 1, [])};
                end
                ExpFit.tipDataSeries(ax, xName, yName, extra);
                lg = ax.Legend;
                if ~isempty(lg) && isvalid(lg)
                    lg.ItemHitFcn = @(~, ev) ExpFit.legendClick(ax, ev.Peer, obj);
                end
                ExpFit.applyShow(ax, obj.plotShow);
            catch err
                warning('Experiment:plotTips', 'Labelling the plot failed: %s', err.message);
            end
            % A log x axis where the fit's options ask for one (T1's "Log tau axis")
            try
                spec = obj.fitSpec();
                if ~isempty(spec)
                    set(ax, 'XScale', ExpFit.xScaleOf(spec, obj.fitOptions, obj.mCurrentXAxisParam.value));
                end
            catch
            end
            % "Show without": the points minus that part of the fit -- and, once it is turned
            % off, the points themselves again (a redraw of the fit alone does not replot them)
            removing = ~isempty(ExpFit.fieldOr(obj.plotShow, 'remove', ''));
            if (removing || obj.removalShown) && obj.usesBasePlot()
                try
                    view = obj.currentView();
                    [x, tr] = obj.viewTraces(view);
                    obj.removalShown = ExpFit.applyRemoval(ax, obj.fitOf(view), obj.plotShow, x, tr);
                catch err
                    warning('Experiment:plotWithout', 'Showing the data without a part of the fit failed: %s', err.message);
                end
            end
            ExpPlotStyle.settleLimits(ax, fresh);
        end

        function tf = usesBasePlot(obj)
            % True if this class plots with Experiment.plotResults, which draws the fit.
            mc = metaclass(obj);
            m = findobj(mc.MethodList, 'Name', 'plotResults');
            tf = ~isempty(m) && strcmp(m(1).DefiningClass.Name, 'Experiment');
        end

        function view = checkView(obj, view)
            view = lower(char(view));
            if ~ismember(view, ExpFit.VIEWS)
                obj.sendError(sprintf('Unknown view ''%s''. Views: %s.', view, strjoin(ExpFit.VIEWS, ', ')));
            end
        end
    end

    methods (Access = private)
        function savePlot(obj, folder, filename)
            % Saves the plot from the Experiment as .png and .fig files
            
            if ~strcmp(obj.NAME, obj.current) || obj.isPastRun
                % We only save the current Experiment (a past run's copy saves its own)
                return
            end
            obj.writePlot(folder, filename);
        end

        function writePlot(obj, folder, filename)
            % The window's plot, as filename.png and filename.fig in folder
            obj.checkGraphicAxes();
            if isempty(obj.gAxes)
                return % Nothing to do here
                % todo: Maybe we want to plot and then save, whatever happens?
            end

            % Only save non empty experiments
            if obj.currIter == 0
                return
            end

            %%% Copy the window's plot to an invisible figure: everything it shows, panels
            %%% included (ExpFit.copyView), or the axes alone without a window to copy
            if ~isempty(obj.plotArea) && isgraphics(obj.plotArea)
                figureInvis = ExpFit.copyView(obj.plotArea, false);
            else
                figureInvis = AxesHelper.copyToNewFigure(obj.gAxes);
            end
            ExpPlotStyle.styleFigure(figureInvis);

            %%% Get name for saving
            filename = PathHelper.removeDotSuffix(filename);
            fullpath = PathHelper.joinToFullPath(folder, filename);
            
            %%% Save image (.png)
            fullPathImage = [fullpath '.' ImageScanResult.IMAGE_FILE_SUFFIX];
            saveas(figureInvis, fullPathImage);
            
            %%% Save figure (.fig)
            % The figure is saved as invisible, but we set its creation
            % function to set it as visible
            set(figureInvis, 'CreateFcn', 'set(gcbo, ''Visible'', ''on'')'); % No other methods of specifying the function seemed to work...
            savefig(figureInvis, fullpath)
            
            %%% close the figure
            close(figureInvis);
        end
        
        function n = nDim(obj)
            % Helper function, to tell whether the experiment is 1D or 2D
            yAxisExists = ~isempty(obj.mCurrentYAxisParam) && ~isempty(obj.mCurrentYAxisParam.value);
            n = BooleanHelper.ifTrueElse(yAxisExists, 2, 1);
        end
    end
    
    methods (Access = {?Experiment, ?ViewExperimentPlot}) % Inclusion of ?Experiment gives access to its subclasses
        function showChanged(obj)
            % plotShow changed (the window's Show row, its Envelopes menu, the Projections
            % choice): redraw the fit so the legend lists what is picked, then fit the y axis to
            % what is visible -- unless the user zoomed, which stays.
            obj.checkGraphicAxes();
            ax = obj.gAxes;
            if isempty(ax) || ~isgraphics(ax) || obj.nDim ~= 1; return; end
            if isempty(obj.fitOf(obj.currentView())) || ~obj.usesBasePlot()
                ExpFit.applyShow(ax, obj.plotShow);
            else
                obj.redrawFit(obj.currentView());
            end
            ExpPlotStyle.refitVisible(ax);
        end

        function plotResultsWhenSwitchingViews(obj)
            delete(obj.gAxes.Children); % Need to delete old plot incase axes changed
            ExpPlotStyle.releaseLimits(obj.gAxes);  % a zoom on one view means nothing on another
            
            % If in the middle of run, and in the middle of average, then
            % look at previous index because current one is not finished.
            if obj.currParamIter > 0 && obj.currParamIter < obj.totalNumberOfParams && obj.isRunning
                obj.currIter = obj.currIter - 1;
            end
            plotResults(obj)
            if obj.currParamIter > 0 && obj.currParamIter < obj.totalNumberOfParams && obj.isRunning
                obj.currIter = obj.currIter + 1; % And change it back
            end
        end
        
        function [xLabel, yLabel] = plotLabels(obj, xAxisParam, dataParam, isAlternate, isRaw)
            % Axis labels for the experiment window: the plotXLabel / plotYLabel /
            % plotYLabelAlternate a subclass set, else the ones built from the parameters.
            if ~exist('isRaw', 'var'); isRaw = false; end
            xLabel = xAxisParam.label;
            if ~isempty(obj.plotXLabel) && isequal(xAxisParam, obj.mCurrentXAxisParam)
                xLabel = obj.plotXLabel;    % not when an alternate view brings its own x axis
            end

            % 'kcps' in a parameter's units is wrong when the detector is the photodiode
            % (it reads volts), and many experiments still say it. Fix it here for all of them.
            yLabel = Spcm.localiseUnits(dataParam.label);
            if isRaw
                % the raw windows' own label: fluorescence, in the detector's units
            elseif isAlternate
                if ~isempty(obj.plotYLabelAlternate); yLabel = obj.plotYLabelAlternate; end
            elseif ~isempty(obj.plotYLabel)
                yLabel = obj.plotYLabel;
            end
        end

        function plotResults(obj)
            % Plots the data in axes inside ViewExperimentPlot. Can be
            % overridden to allow for special kinds of plots, when an
            % Experiment requires that.
            
            obj.checkGraphicAxes();
            if isempty(obj.gAxes)
                return
            end
            % Did the user zoom or pan since the last draw? Then those limits are held.
            if obj.nDim == 1; ExpPlotStyle.noteUserLimits(obj.gAxes); end

            % Check whether we have an alternate plot (or the raw windows)
            view = obj.currentView();
            isAlternate = ~strcmp(view, 'normal') && obj.currIter > 0;
            isRaw = isAlternate && strcmp(view, 'raw');
            if isAlternate
                if isRaw
                    params = obj.rawSignal();
                else
                    params = obj.alternateSignal();
                end
                if iscell(params) % Check if there are multiple params
                    paramsLegend = params{end};
                    if length(paramsLegend) ~= length(params) - 1
                        obj.sendError('Incorrect alternate plot format');
                    end
                    for i = 1:length(paramsLegend) % If so, then load them according to the legend
                        switch paramsLegend{i}
                            case 'yParam'
                                dataParam = params{i};
                            case 'yParam2'
                                dataParam2Plus = params{i};
                            case 'yParam2+'
                                dataParam2Plus = params{i};
                            case 'xParam'
                                xAxisParam = params{i};
                            otherwise
                                obj.sendError('Incorrect alternate plot format');
                        end
                        if ~exist('xAxisParam', 'var')
                            xAxisParam = obj.mCurrentXAxisParam;
                        end
                    end
                else % If there is only one param, then it is data param and the x axis is normal
                    dataParam = params;
                    xAxisParam = obj.mCurrentXAxisParam;
                end
            else % We are not in alternate plot, but there is something to plot
%                 obj.signalParam.value = mean(obj.normSig,2);
%                 obj.signalParam.sterr = mean(obj.normSterr,2);
                dataParam = obj.signalParam;
                if isa(obj.signalParam2, 'ExpParameter') && ~isempty(obj.signalParam2.value) % Check if we have a second signal to plot over the first
                    dataParam2Plus = obj.signalParam2;
                end
                xAxisParam = obj.mCurrentXAxisParam;
            end
            
            if isempty(dataParam)
                % Default plot
                dataParam = ExpResultDoubleVector('', [], [], '', obj.NAME);
            end
            data = dataParam.value;
            err = dataParam.sterr;
            
            if isempty(data) || all(all(isnan(data)))
                % Default plot
                data = AxesHelper.DEFAULT_Y;
                err = [];
            end
            
            d = obj.nDim;
            
            firstAxisVector = xAxisParam.value;
            if d == 2
                secondAxisVector = obj.mCurrentYAxisParam.value; % Just in case we need it
            else
                secondAxisVector = [];
            end
            
            if isempty(obj.gAxes.Children)
                % Nothing is plotted yet
                [bottomLabel, dataLabel] = obj.plotLabels(xAxisParam, dataParam, isAlternate, isRaw);
                switch d
                    case 1
                        leftLabel = dataLabel;
                        AxesHelper.fill(obj.gAxes, data, d, ...
                            firstAxisVector, [], bottomLabel, leftLabel, err);
                    case 2
                        leftLabel = obj.mCurrentYAxisParam.label;
                        datalabel = dataLabel;
                        AxesHelper.fill(obj.gAxes, data, d, ...
                            firstAxisVector, secondAxisVector, bottomLabel, leftLabel, err, datalabel);
                    otherwise
                        error('This shouldn''t have happenned!')
                end
                
                % Maybe this experiment shows more than one x/y-axis
                if ~isempty(obj.topParam)
                    AxesHelper.addAxisAcross(obj.gAxes, 'x', ...
                        obj.topParam.value, ...
                        obj.topParam.label);
                end
                if ~isempty(obj.rightParam)
                    AxesHelper.addAxisAcross(obj.gAxes, 'y', ...
                        obj.rightParam.value, ...
                        obj.rightParam.label);
                end
            else
                switch d
                    case 1
                        AxesHelper.update(obj.gAxes, data, d, firstAxisVector, [], err)
                    case 2
                        AxesHelper.update(obj.gAxes, data, d, firstAxisVector, secondAxisVector, err)
                end
            end
            
            if exist('dataParam2Plus', 'var') && ~isempty(dataParam2Plus)
                % If there is more than one signal (Y) parameter, we want
                % to plot it above the first one.
                
                legendForPlot = cell(1, length(dataParam2Plus) + 1);
                legendForPlot{1} = dataParam.desc; % 
                
                if iscell(dataParam2Plus)
                    % There is more then one extra parameter
                    for i = 1:length(dataParam2Plus)
                        data = dataParam2Plus{i}.value;
                        err = dataParam2Plus{i}.sterr;
                        AxesHelper.add(obj.gAxes, data, firstAxisVector, err)
                        legendForPlot{i+1} = dataParam2Plus{i}.desc;
                    end
                else
                    data = dataParam2Plus.value;
                    err = dataParam2Plus.sterr;
                    AxesHelper.add(obj.gAxes, data, firstAxisVector, err)
                    legendForPlot{2} = dataParam2Plus.desc;
                end
            end
            if exist('legendForPlot', 'var') && ~all(cellfun(@(x) isempty(x), legendForPlot)) % Only add legend if there is something to add.
                legend(obj.gAxes, legendForPlot);
            else
                legend(obj.gAxes, 'off')
            end

            % The robust fits' look (fitStyle), redone after every update because each
            % update replaces the lines. Never allowed to stop a run over a cosmetic problem.
            try
                ExpPlotStyle.apply(obj.gAxes, d, firstAxisVector);
            catch styleErr  % not 'err': that holds the error bars, used just below
                warning('Experiment:plotStyle', 'Experiment plot styling failed: %s', styleErr.message);
            end

            % The fit of this view, if there is one. Every update replaced the lines, so it is
            % drawn again; it says so when it saw fewer averages than the plot now shows.
            try
                if d == 1
                    ExpFit.drawOverlay(obj.gAxes, obj.fitOf(view), obj.currIter, obj.plotShow);
                end
            catch fitErr
                warning('Experiment:plotFit', 'Drawing the fit failed: %s', fitErr.message);
            end
            obj.finishPlot();

            obj.summaryData.x = xAxisParam.value;
            obj.summaryData.y = data';
            obj.summaryData.err = err';
            
        end
    end
    
    %% Overridden from EventListener
    methods
        % When events happen, this function jumps.
        % Event is the event sent from the EventSender
        function onEvent(obj, event)
            if obj.isPastRun; return; end   % the setup's saves, loads and scans are the live run's
            if strcmp(event.creator.name, SaveLoadCatExp.NAME) ...
                    && isfield(event.extraInfo, SaveLoad.EVENT_SAVE_SUCCESS_LOCAL_TO_FILE) ...

                folder = event.extraInfo.(SaveLoad.EVENT_FOLDER);
                filename = event.extraInfo.(SaveLoad.EVENT_FILENAME);
                obj.lastSavedFile = PathHelper.joinToFullPath(folder, filename);
                obj.savePlot(folder, filename);
                if strcmp(obj.NAME, obj.current)    % SaveLoad saves the current experiment
                    obj.savedFile = PathHelper.joinToFullPath(folder, filename);
                    obj.savedVersion = obj.dataVersion;
                    obj.sendEvent(struct(obj.EVENT_SAVE_STATE, true));
                end
                if ~isempty(obj.autosaveReason)
                    fprintf('[%s] Autosaved (%s)\n       %s\n', ...
                        obj.NAME, obj.autosaveReason, PathHelper.joinToFullPath(folder, filename));
                    obj.autosaveReason = '';
                end
                return
            end

            if strcmp(event.creator.name, SaveLoadCatExp.NAME) ...
                    && isfield(event.extraInfo, SaveLoad.EVENT_LOAD_SUCCESS_LOCAL_TO_SYSTEM)
                % A file was loaded into the experiments. If this one was in it, it now
                % matches that file.
                sl = event.creator;
                if isstruct(sl.mLocalSaveStruct) ...
                        && isfield(sl.mLocalSaveStruct, matlab.lang.makeValidName(obj.name)) ...
                        && ischar(sl.mLoadedFileFullPath)
                    obj.savedFile = sl.mLoadedFileFullPath;
                    obj.savedVersion = obj.dataVersion;
                    obj.sendEvent(struct(obj.EVENT_SAVE_STATE, true, obj.EVENT_FIT_UPDATED, true));
                end
                return
            end
            
            if isfield(event.extraInfo, StageScanner.EVENT_SCAN_STARTED)
                obj.pause;
            end
        end
    end
    
    
    %% Overridden from Savable
    methods (Access = protected)
        function outStruct = saveStateAsStruct(obj, category, type)
            % Saves the state as struct. If you want to save stuff, make
            % (outStruct = struct;) and put stuff inside. If you don't
            % want to save now, make (outStruct = NaN;)
            %
            % category - string. Some objects saves themself only with
            %                    specific category (image/experiments/etc.)
            % type - string.     Whether the objects saves at the beginning
            %                    of the run (parameter) or at its end (result)
            
            % We should save if either:
            %   @ This is the current Experiment
            %   @ This is a trackable
            shouldSave = (strcmp(category, Savable.CATEGORY_EXPERIMENTS) && strcmp(obj.NAME, obj.current)) ...
                || strcmp(category, Savable.CATEGORY_TRACKER);
            if obj.isPastRun; shouldSave = false; end    % never in the live run's files
            
            if shouldSave
                     % We only save the current Experiment
                if strcmp(type, Savable.TYPE_PARAMS)
                    outStruct = obj.saveParamsToStruct;     % Has default implementation. Might be overidden by subclasses.
                    outStruct.expName = obj.name;
                else
                    outStruct = obj.saveResultsToStruct;    % Has default implementation. Might be overidden by subclasses.
                end
            else
                outStruct = NaN;
            end
            
        end
        
        function loadStateFromStruct(obj, savedStruct, category, subCategory) %#ok<INUSD>
            % loads the state from a struct.
            % to support older versoins, always check for a value in the
            % struct before using it. view example in the first line.
            % category - a string, some savable objects will load stuff
            %            only for the 'image_lasers' category and not for
            %            'image_stages' category, for example
            % subCategory - string. could be empty string
            if ~exist('category', 'var')
                category = 'experiments';
            end

            % mCategory is overrided by Tracker, and we need to check it
            if ~strcmp(category, obj.mCategory); return; end
                
            for paramNameCell = obj.getAllNonConstProperties()
                paramName = paramNameCell{:};
                if isfield(savedStruct, paramName)
                    % If the current experiment has this property also
                    try
                        obj.(paramName) = savedStruct.(paramName);
                    catch
                    end
                end
            end
            obj.changeFlag = true;
        end
        
        function string = returnReadableString(obj, savedStruct) %#ok<INUSD>
            % return a readable string to be shown. if this object
            % doesn't need a readable string, make (string = NaN;) or
            % (string = '');
            
            string = NaN;
        end
    end
    
    %% Default saving options for Experiment. Might be overridden by subclasses
    methods
        function outStruct = saveParamsToStruct(obj)
            for paramNameCell = obj.getAllNonConstProperties()
                paramName = paramNameCell{:};
                outStruct.(paramName) = obj.(paramName);
            end
        end
        
        function outStruct = saveResultsToStruct(obj)
            outStruct = obj.saveParamsToStruct;
        end
    end
    
    %% Helper functions
    methods (Static, Access = protected)
        function s = getRawData(pg, spcm)
            if spcm.hasPhotodiode; spcm.startExperimentCount; end
            pg.run;
            s = spcm.readFromExperiment;
            if spcm.hasPhotodiode; spcm.stopExperimentCount; end
            if isa(spcm, 'SpcmTimeTaggerControlledNiDaqEnabled'); spcm.stopExperimentCount; end
            if isa(spcm, 'SpcmTimeTaggerControlledArduinoDaqEnabled'); spcm.stopExperimentCount; end

        end
        
        function name = getFgName(FG)
            % Get name of relevant frequency generator.
            
            if nargin == 0 || isempty(FG)
                % No input -- we take the default FG
                name = FrequencyGenerator.getDefaultFgName;
            elseif iscell(FG) % If it is a cell, works recursivly and return a cell array of names
                name = cell(1, length(FG));
                for i = 1:length(FG)
                    name{i} = obj.getFgName(FG{i});
                end
            elseif ischar(FG)
                FgObj = getObjByName(FG);
                if isempty(FgObj)
                    throwBaseObjException(FG)
                else
                    name = FG;
                end
            elseif isa(FG, 'FrequencyGenerator')
                name = FG.name;
            else
                EventStation.anonymousError('Sorry, but a %s is not a Frequency Generator...', class(FG))
            end
        end
    end
    
    methods (Access = protected)
        function n = pulseRepeatsPerRun(obj)
            % Pulse-generator repeats in one pg.run; prepareInternal sizes the digitizer as
            % detectionPeriodsPerRepeat times this. One point's repeats by default. The AWG
            % walk engine (ExperimentAWGWalk) returns a whole run of passes over the sweep.
            n = obj.repeats;
        end

        function [signal, sterr, normSig, normSterr] = processData(obj, rawData)
            kc = 1e3;     % kilocounts
            musec = 1e-6;   % microseconds
            
            n = obj.repeats;
            
%             spcm = getObjByName(Spcm.NAME);
%             if isa(spcm, 'SpcmTimeTaggerControlledNiDaqEnabled') %added by rotem 29.1.21
%                 %n = obj.repeats*obj.getTotalNumberOfParams;
%                 start_index = obj.detectionPeriodsPerRepeat*obj.repeats*obj.currParamIter+1;
%                 end_index = obj.detectionPeriodsPerRepeat*obj.repeats*obj.currParamIter+obj.detectionPeriodsPerRepeat*obj.repeats;
%                 rawData = rawData(start_index:end_index);
%                 if sum(all(rawData,1)) ~= length(rawData)
%                     disp('bad')
%                 else
%                     disp('good')
%                 end
%                 
%                 signal = -1;
%                 sterr = -1;
%                 return;
%             end
            
%             if length(rawData) == obj.detectionPeriodsPerRepeat*obj.repeats*obj.getTotalNumberOfParams %skip proccessing and delay to the end of the average 
%                 signal = -1;
%                 sterr = -1;
%                 return;
%             end
            
            m = length(rawData)/n;  % Number of reads each repeat
            
            % added by rotem 18.4.21 %
            spcm = getObjByName(Spcm.NAME);
            if mod(10,m)
                if ~obj.digitizerFullDataAcquisition
                    m = obj.detectionPeriodsPerRepeat;
                    n = floor(length(rawData)/m);
                    rawData = rawData(1:m*n);
                end
            end
            
            s = (reshape(rawData, m, n))';
            
            timeNormalization = [obj.detectionDuration obj.referenceDetectionDuration]*musec;
%             if isprop(obj, 'weakDetectionDuration'), timeNormalization = [obj.weakDetectionDuration(obj.param_idx) obj.detectionDuration obj.referenceDetectionDuration]*musec; end
            if isprop(obj, 'weakDetectionDuration'), timeNormalization = [obj.tauProbe obj.detectionDuration obj.referenceDetectionDuration]*musec; end
            if isprop(obj, 'changeDetectionDuration') && obj.changeDetectionDuration, timeNormalization = [obj.tau(obj.param_idx) obj.referenceDetectionDuration]*musec; end

            if length(timeNormalization) ~= m &&  length(timeNormalization) > 1
                if length(timeNormalization) == m/2
                    timeNormalization = [timeNormalization timeNormalization]; % There are two copies of the data, happens when there is double measurement!
                elseif mod(m, 2) == 0 % There are multiple copies! Even more than double measurement
                    timeNormalization = repmat(timeNormalization, 1, m/2);
                else
                    error('Incomptiable data structure');
                end
            end

            if obj.checkGlitchInData
                s = obj.checkGlitchInRawData(rawData, s);
            end

%             start = BooleanHelper.ifTrueElse(size(s,1) > 10, 2, 1);     % removing the first repeat because the first detection is not after init sequence. Yachel 08.05.22
% %             if spcm.hasPhotodiode
%                 % normalization of the signal before avarage, to reduce low frequency noise. Yachel 03/25
%                 refSignal = s(:, 1:2:end) ./ s(:, 2:2:end);
%                 ref = mean(s(start:end, 2:2:end), "omitnan");
%                 s(:, 1:2:end) = ref .* refSignal;
%                 s(:, 2:2:end) = ref +  refSignal * 0;
% %             end
% 
%             signal = mean(s(start:end, :), "omitnan");                  % "omitnan" to ignore bad repeat and not throw all this point. added by yachel 23.07.23
%             sterr = ste(s(start:end, :));
%             normSig = mean(s(start:end, 1)./s(start:end, 2), "omitnan");
%             normSterr = ste(s(start:end, 1)./s(start:end, 2));



            % lion - fix for inf or NaN in the SPCM readout 25/08/2026
            start = BooleanHelper.ifTrueElse(size(s,1) > 10, 2, 1);     % removing the first repeat because the first detection is not after init sequence. Yachel 08.05.22

            % Guard against empty detection windows. A reference gate with
            % zero counts makes the ratio Inf, and "omitnan" does NOT filter
            % Inf -- a single bad repeat would poison the whole average.
            % Map zero-count and non-finite entries to NaN so omitnan can
            % actually drop them.
%             sRef = s(:, 2:2:end);
%             sRef(sRef <= 0 | ~isfinite(sRef)) = NaN;
% 
%             % normalization of the signal before avarage, to reduce low frequency noise. Yachel 03/25
%             refSignal = s(:, 1:2:end) ./ sRef;
%             refSignal(~isfinite(refSignal)) = NaN;
% 
%             ref = mean(sRef(start:end, :), "omitnan");
%             ref(~isfinite(ref)) = 1;        % no counts at all: keep sizes valid
% 
%             s(:, 1:2:end) = ref .* refSignal;
%             s(:, 2:2:end) = ref + refSignal * 0;

            if spcm.hasPhotodiode
                % normalization of the signal before avarage, to reduce low frequency noise. Yachel 03/25
                % Kept for the photodiode (setup 7): each repeat's signal is divided by its own
                % reference before averaging, so laser-power drift between repeats cancels.
                % DAQ_father_class dropped this for photon counters and reports normSig instead;
                % for the photodiode normSig below then equals the per-repeat ratio as well.
                refSignal = s(:, 1:2:end) ./ s(:, 2:2:end);
                ref = mean(s(start:end, 2:2:end), "omitnan");
                s(:, 1:2:end) = ref .* refSignal;
                s(:, 2:2:end) = ref +  refSignal * 0;
            end

            signal = mean(s(start:end, :), "omitnan");                  % "omitnan" to ignore bad repeat and not throw all this point. added by yachel 23.07.23
            sterr = ste(s(start:end, :));

            ratio = s(start:end, 1) ./ s(start:end, 2);
            ratio(~isfinite(ratio)) = NaN;
            nValid = sum(~isnan(ratio));
            if nValid == 0
                normSig   = NaN;            % nothing usable at this point
                normSterr = NaN;
            else
                normSig   = mean(ratio, "omitnan");
                normSterr = ste(ratio);
            end
            if ~isfinite(normSig);   normSig   = NaN; end
            if ~isfinite(normSterr); normSterr = NaN; end
            
            if ~spcm.hasPhotodiode
                % added by Ittai for weak measurement without normalization
                if isprop(obj, 'weakDetectionDuration')
                    signal = signal./timeNormalization/kc;
                    sterr = sterr./timeNormalization/kc;
%                     normSig = normSig./timeNormalization/kc;
%                     normSterr = normSterr./timeNormalization/kc;
                else
                    signal = signal./timeNormalization/kc;      %kcounts per second
                    sterr = sterr./timeNormalization/kc;        % convert to kcps
%                     normSig = normSig./timeNormalization/kc;
%                     normSterr = normSterr./timeNormalization/kc;
                end
            else
                if spcm.detectionWithGI
                    timeNormalization = timeNormalization / musec;
                    signal = signal./timeNormalization./spcm.GIgain; %kcounts per second
                    sterr = sterr./timeNormalization./spcm.GIgain; % convert to kcps
%                     normSig = normSig./timeNormalization./spcm.GIgain;
%                     normSterr = normSterr./timeNormalization./spcm.GIgain;
                end
            end

            if obj.digitizerFullDataAcquisition
                d =  obj.detectionPeriodsPerRepeat;
                signal = reshape(signal, d, m/d);
                sterr = reshape(sterr, d, m/d);
                normSig = reshape(normSig, d, m/d);
                normSterr = reshape(normSterr, d, m/d);
            end
        end

%         function [signal, sterr, corr] = processDataCorrelation(obj, rawData)  % Added by Ittai 05.05.2025
%             % Adding correlation read between weak and strong measurement
%             % Assuming that the first row of signal is S1, the second row
%             % is S2 and third row is REF.
%             kc = 1e3;     % kilocounts
%             musec = 1e-6;   % microseconds
%             
%             n = obj.repeats;
%             m = length(rawData)/n;  % Number of reads each repeat
%             
%             % added by rotem 18.4.21 %
%             spcm = getObjByName(Spcm.NAME);
%             if mod(10,m)
%                 if ~obj.digitizerFullDataAcquisition
%                     m = obj.detectionPeriodsPerRepeat;
%                     n = floor(length(rawData)/m);
%                     rawData = rawData(1:m*n);
%                 end
%             end
%             
%             s = (reshape(rawData, m, n))';
%             
%             timeNormalization = [obj.detectionDuration obj.referenceDetectionDuration]*musec;
%             if isprop(obj, 'weakDetectionDuration') timeNormalization = [obj.weakDetectionDuration(obj.param_idx) obj.detectionDuration obj.referenceDetectionDuration]*musec; end;
%             if isprop(obj, 'changeDetectionDuration') if obj.changeDetectionDuration timeNormalization = [obj.tau(obj.param_idx) obj.referenceDetectionDuration]*musec; end; end;
% 
%             if length(timeNormalization) ~= m &&  length(timeNormalization) > 1
%                 if length(timeNormalization) == m/2
%                     timeNormalization = [timeNormalization timeNormalization]; % There are two copies of the data, happens when there is double measurement!
%                 elseif mod(m, 2) == 0 % There are multiple copies! Even more than double measurement
%                     timeNormalization = repmat(timeNormalization, 1, m/2);
%                 else
%                     error('Incomptiable data structure');
%                 end
%             end
% 
%             if obj.checkGlitchInData
%                 s = obj.checkGlitchInRawData(rawData, s);
%             end
% 
%             start = BooleanHelper.ifTrueElse(size(s,1) > 10, 2, 1);     % removing the first repeat because the first detection is not after init sequence. Yachel 08.05.22
%             if spcm.hasPhotodiode
%                 % normalization of the signal before avarage, to reduce low frequency noise. Yachel 03/25
%                 refSignal = s(:, 1:2:end) ./ s(:, 2:2:end);
%                 ref = mean(s(start:end, 2:2:end), "omitnan");
%                 s(:, 1:2:end) = ref .* refSignal;
%                 s(:, 2:2:end) = ref +  refSignal * 0;
%             end
% 
%             signal = mean(s(start:end, :), "omitnan");                  % "omitnan" to ignore bad repeat and not throw all this point. added by yachel 23.07.23
%             sterr = ste(s(start:end, :));
%             
%             sig1 = s(start:end, 1) ./ timeNormalization(1);
%             sig2 = s(start:end, 2) ./ timeNormalization(2);
%             corr = mean(sig1.*sig2, "omtinan");  % Correlation addition
%             corr_normalization = mean(s(start:end, 1), "omtinan").* mean(s(start:end, 1), "omtinan");
%             corr = corr ./ corr_normalization;
% 
%             if ~spcm.hasPhotodiode
%                 signal = signal./timeNormalization/kc;      %kcounts per second
%                 sterr = sterr./timeNormalization/kc;        % convert to kcps
%                 corr = corr./timeNormalization/kc;
%             else
%                 if spcm.detectionWithGI
%                     timeNormalization = timeNormalization / musec;
%                     signal = signal./timeNormalization./spcm.GIgain; %kcounts per second
%                     sterr = sterr./timeNormalization./spcm.GIgain; % convert to kcps
%                 end
%             end
% 
%             if obj.digitizerFullDataAcquisition
%                 d =  obj.detectionPeriodsPerRepeat;
%                 signal = reshape(signal, d, m/d);
%                 sterr = reshape(sterr, d, m/d);
%             end
%         end        

        function s = checkGlitchInRawData(obj, rawData, s)
            spcm = getObjByName(Spcm.NAME);
            if ~spcm.hasPhotodiode
                if obj.referenceDetectionDuration > 2*obj.detectionDuration % Makes sure that the reference is much longer than the detection duration. Also checks that there is a reference.
                    sTwoColumns = reshape(rawData, 2, length(rawData)/2)';
                    % We want to average enough of S & Ref such that they will
                    % be 3 sigma apart: k*R - 4*sqrt(k*R) > k*S + 4*sqrt(k*S).
                    % k is the number os terms we are averaging and R * S are
                    % the means for the reference and signal.
                    % We assume that at least k*R is normally distrubuted,
                    % which means k*R > 20.
                    % This leads to a quadrtic equation with the solution
                    % k = 16 * (sqrt(R) + sqrt(S))^2 ./ (R-S)^2.
                    %                 if any(sTwoColumns(:,1) > sTwoColumns(:,2));
                    %                     any(sTwoColumns(:,1) > sTwoColumns(:,2))
                    %                 end
                    meanS = mean(sTwoColumns(:,1));
                    meanRef = mean(sTwoColumns(:,2));
                    k = ceil(16 * (sqrt(meanRef) + sqrt(meanS))^2 / (meanRef-meanS)^2);

                    % If there was a glitch, then the meanS and meanRef are
                    % wrong! This gives a bound for 4 sigma.
                    sumBoth = (meanS+meanRef);
                    MeanSTheory = sumBoth * obj.detectionDuration / (obj.detectionDuration + obj.referenceDetectionDuration);
                    MeanRefTheory = sumBoth * obj.referenceDetectionDuration / (obj.detectionDuration + obj.referenceDetectionDuration);
                    maxK = ceil(25 * (sqrt(MeanRefTheory) + sqrt(MeanSTheory))^2 / (MeanRefTheory-MeanSTheory)^2);

                    k = min(k, maxK);
                    smoothedS = movmean(sTwoColumns, k, 1);
                    if any(smoothedS(:, 1) > smoothedS(:, 2))
                        glitchesIndices = smoothedS(:, 1) > smoothedS(:, 2);
                        numOfGlitches = sum(abs(diff(glitchesIndices)));
                        if k > 5
                            %                         obj.sendWarning(sprintf('Voodoo ground glitch detected %.2f%% of the times, total of %d :o', 100*numOfGlitches/length(sTwoColumns), numOfGlitches));
                            obj.sendError(sprintf('Voodoo ground glitch detected %.2f%% of the times, total of %d :o', 100*numOfGlitches/length(sTwoColumns), numOfGlitches));
                        else
                            sTwoColumns(glitchesIndices, :) = fliplr(sTwoColumns(glitchesIndices, :));
                            s = (reshape(sTwoColumns', m, n))';
                            obj.sendWarning(sprintf('Voodoo ground glitch detected (and fixed!) %.2f%% of the times, total of %d :o', 100*numOfGlitches/length(sTwoColumns), numOfGlitches));
                        end
                    end
                end
            else
                start = BooleanHelper.ifTrueElse(size(s,1) > 10, 2, 1);
                sig = mean(s(start:end, :), "omitnan");           
                sigma = std(s(start:end, :), "omitnan");
                glitchesIndices = abs(s - sig) > 4*sigma;
                glitchesIndices = any(glitchesIndices, 2);
                s(glitchesIndices, :) = nan;
            end
        end
        
        function [value, sterr] = getRatioDistributionValues(obj, S1, S2, S1sterr, S2sterr)
            % Calculates the mean and standard error of the ratio of two
            % normal disributions. This is an approximation of the Ratio
            % Distribution to a Normal Distribution. See wikipedia, or
            % lablog:
            % https://en.wikipedia.org/wiki/Ratio_distribution#Uncorrelated_noncentral_normal_ratio
            % http://www.bargilllab.com/lablog/2017/05/14/attempting-to-better-extract-coherence-curves/
            
            if obj.currIter == 1
                % Nothing to calculate the mean over
                value = S1./S2;
                S1mean = S1;
                S2mean = S2;
            else
                dataSize = size(S1);
                dim = length(dataSize);
                if dim > 2
                    S1 = reshape(S1, [], dataSize(end));
                    S2 = reshape(S2, [], dataSize(end));
                    S1sterr = reshape(S1sterr, [], dataSize(end));
                    S2sterr = reshape(S2sterr, [], dataSize(end));
                end
                value = mean(S1./S2, 2);
                S1mean = mean(S1, 2);
                S2mean = mean(S2, 2);
                S1sterr = obj.getCombinedSterr(S1, S1sterr);
                S2sterr = obj.getCombinedSterr(S2, S2sterr);
                if dim > 2
                    dataSize = dataSize(1:end-1);
                    value = reshape(value, dataSize);
                    S1mean = reshape(S1mean, dataSize);
                    S2mean = reshape(S2mean, dataSize);
                    S1sterr = reshape(S1sterr, dataSize);
                    S2sterr = reshape(S2sterr, dataSize);
                end
            end
            sterr = (S1mean./S2mean).*sqrt(S1sterr.^2./S1mean.^2 + S2sterr.^2./S2mean.^2);
        end
        
        function sterr = getCombinedSterr(obj, means, sterrs)
            % Calculate the combined standard error when combining the data
            % coming from several normal distribution. Formula taken from:
            % https://math.stackexchange.com/questions/2971315/how-do-i-combine-standard-deviations-of-two-groups
            % Note that it was adjusted for standard error (and not
            % deviation), and runs iteratively.
            m = obj.repeats;
            meanSoFar = means(:,1);
            sterrSoFar = sterrs(:,1);
            for i = 2:size(means, 2)
                n = m * (i-1);
                meanSoFar = ((i-2)*meanSoFar+means(:,i-1))/(i-1);
                sterrSoFar = sqrt(((n*(n-1)*sterrSoFar.^2)+(m*(m-1)*sterrs(:,i).^2))./((n+m)*(n+m-1)) + n*m*(meanSoFar-means(:,i)).^2 ./ ((n+m)^2*(n+m-1)));
            end
            sterr = sterrSoFar;
        end
        
        function reset(obj)
            % All Experiments need this.
            
            obj.signal = zeros(obj.detectionPeriodsPerRepeat * obj.runsPerPerform, obj.getTotalNumberOfParams, obj.averages);
            obj.sterr = zeros(obj.detectionPeriodsPerRepeat * obj.runsPerPerform, obj.getTotalNumberOfParams, obj.averages);
            if isprop(obj, 'normSig')
                obj.normSig = squeeze(zeros(obj.detectionPeriodsPerRepeat * obj.runsPerPerform / 2, obj.getTotalNumberOfParams, obj.averages));
                obj.normSterr = squeeze(zeros(obj.detectionPeriodsPerRepeat * obj.runsPerPerform / 2, obj.getTotalNumberOfParams, obj.averages));
            end
            
            obj.signalParam.value = [];
            obj.signalParam2.value = [];
            obj.signalParam.sterr = [];
            obj.signalParam2.sterr = [];
            obj.currIter = 0;
            obj.currParamIter = 0;
            obj.averagesTimeStamp = zeros(obj.averages, 6);

            % A new run: no fits, not saved yet
            obj.fits = struct('normal', [], 'alternate', [], 'raw', []);
            obj.fitRequested = false;
            obj.savedFile = '';
            obj.dataVersion = obj.dataVersion + 1;
            obj.sendEvent(struct(obj.EVENT_FIT_UPDATED, true, obj.EVENT_SAVE_STATE, true));

            obj.checkGraphicAxes();
            if ~isempty(obj.gAxes); ExpPlotStyle.releaseLimits(obj.gAxes); end   % new data, new limits
            obj.plotResults;     % Update the plot
            
            % clear the timetagger measurement if it exists - added by rotem 18.4.21
            spcm = getObjByName(Spcm.NAME);
            if isa(spcm, 'SpcmTimeTaggerControlledNiDaqEnabled')
               spcm.clearExperimentRead();
            elseif isa(spcm, 'SpcmTimeTaggerControlledArduinoDaqEnabled') %currently available only with the timetagger
                spcm.clearExperimentRead();
            end

            % clear all sequences from the experiment object and AWG instrument
            if obj.clearAWG
                % obj.sequencesList = {};
                % need to write function to clear the AWG
            end
            
            % Inform user
            pg = getObjByName(PulseGenerator.NAME);
            if isempty(pg); throwBaseObjException(PulseGenerator.Name); end
            seqTime = pg.sequenceDuration() * 1e-6; % Multiplication in 1e-6 is for converting usecs to secs.
            
            nRepeatsRuns = obj.getTotalNumberOfParams * obj.runsPerPerform;
            averageTime = obj.repeats * seqTime * nRepeatsRuns;
            if averageTime < 60 % Less than a minute
                fprintf('Starting %d averages with each average taking %.1f seconds, on average.\n', ...
                    obj.averages, averageTime);
            elseif averageTime < 3600 % Less than an hour
                fprintf('Starting %d averages with each average taking %d minutes & %d seconds, on average.\n', ...
                    obj.averages, floor(averageTime/60), round(mod(averageTime, 60)));
            else % More than an hour
                fprintf('Starting %d averages with each average taking %d hours & %d minutes, on average.\n', ...
                    obj.averages, floor(averageTime/3600), round(mod(averageTime, 3600)/60));
            end
        end
        
        function wrapUpInternal(obj)
            % Things that need to happen when the experiment is done (that
            % all experiments need):
            % Stops the SPCM, disconnects the FG
            
            spcm = getObjByName(Spcm.NAME);
            spcm.setSPCMEnable(false);
            spcm.stopExperimentCount;
            if spcm.hasGatedIntegrator()
                spcm.detectionWithGI = 0;
            end
            if spcm.hasPhotodiode
                if obj.recordVoltageSpan 
                    obj.voltageHistogram = spcm.voltageHistogram;
                end
            end

            % Disconnect FrequencyGenerator
            % let's make sure all of the MWChannels are listed as their channel number
            % if obj.useAWG
            %         % disconnect AWG
            %     end
            obj.setFGparams('disconnect', {'output', 0})
            if ~isempty(obj.baseband)
                obj.frequency = obj.frequencyInternal;
            end
            if obj.useAWG && obj.clearAWG
                obj.sequencesList = [];
                sg = getObjByName(SignalGenerator.NAME);
                fgIdx = sg.findOrderedFGindex(sg.FGchannelMap(obj.MWChannel));
                for i = fgIdx
                    fg = sg.FGchannels{i};
                    for j = 1:length(fg.linkedAWG)
                        awg = sg.AWGchannels{sg.AWGchannelMap({fg.linkedAWG{j}})}.device;
                        awg.disconnectIQ(awg);
                        awg.waveforms = [];
                    end
                end
            end
            % sg = getObjByName(SignalGenerator.NAME);
            % % convertFunction = @(x) ischar(x) * sg.channelMap(x) + isnumeric(x) * x;
            % fgChannels = cellfun(@(c) sg.FGchannelMap(c), obj.MWChannel);
            % idx = sg.findOrderedFGindex(fgChannels);
            % for i = idx
            %     fg = getObjByName(sg.FGchannels{i}.device.name);
            %     if ~fg.keepOn
            %         % fg.output = 0 % there's an issue here because we can't pass the device channel.
            %         % fg.setvalue('enableOutput', '0', obj.FGchannels{i}.deviceChannel); % workaround
            %     end
            %     if obj.useAWG
            %         % disconnect AWG
            %     end
            %     fg.disconnect;
            % end


            % if ~isempty(obj.freqGenName)
            %     if iscell(obj.freqGenName)
            %         for i = 1:length(obj.freqGenName)
            %             fg = getObjByName(obj.freqGenName{i});
            %             if ~fg.keepOn
            %                 fg.output = false(1,fg.numChannels);
            %             end
            %             fg.disconnect;
            %             if isa(fg, 'FrequencyGeneratorSGT100A')
            %                 fg.disconnectIQ(fg);
            %             end
            %         end
            %     else
            %         fg = getObjByName(obj.freqGenName);
            %         if ~fg.keepOn
            %             fg.output = false;
            %         end
            %         fg.disconnect;
            %         if isa(fg, 'FrequencyGeneratorSGT100A')
            %             fg.disconnectIQ(fg);
            %         end
            %     end
            % end
        end
        
        function prepareInternal(obj, S)
            % Things to do when experiment is starting (that all
            % experiments need):
            % Prepare the SPCM, FG and PG
            % S is the sequence which is loaded into the PG
            
            % Send to PulseGenerator
            pg = getObjByName(PulseGenerator.NAME);
            if isempty(pg); throwBaseObjException(PulseGenerator.Name); end
           
            try
                pg.setSequence(S);
            catch err
                if (strcmp(err.message, 'Channel I could not be found! Aborting.') || ...
                        strcmp(err.message, 'Channel Q could not be found! Aborting.')) && ...
                        isprop(obj, 'useIQ')
                    obj.sendWarning('IQ channels not found, changing "useIQ" to false');
                    obj.useIQ = false;
                    obj.prepare();
                    obj.changeFlag = false; % To counter the change from useIQ
                    return
                end
                rethrow(err);
            end
            pulseRepeats = obj.pulseRepeatsPerRun();    % obj.repeats unless a subclass walks
            pg.repeats = pulseRepeats;
            pg.fixDelays = obj.fixDelays;
            
            % Set Signal Generator
            sg = getObjByName(SignalGenerator.NAME);

            % make sure that the data set in the experiment is in a cell
            % validate the frequency generator channel list
            if ~iscell(obj.MWChannel)
                obj.MWChannel = {obj.MWChannel};
            end
            for i = 1:length(obj.MWChannel)
                if ischar(obj.MWChannel{i})
                    tf = any(cellfun(@(s) strcmp(s.pgChannelName, obj.MWChannel{i}), sg.FGchannels));
                else
                    tf = any(cellfun(@(s) s.pgChannelNumber == obj.MWChannel{i}, sg.FGchannels));
                end
                if tf == 0
                    error('No frequency generator found for');
                end
            end
            obj.validateCellInput('frequency', 'amplitude', 'phase');

            % Load AWG if needed. 
            % We first set the FG because if we're using AWG we might change
            % the FG parameters, but if we don't need AWG, we don't need to do anything more.
            if obj.useAWG && ~obj.isRunning % If we're already running we don't need to inizialize the AWG again
                tf = zeros(size(obj.MWChannel));
                for i = 1:length(obj.MWChannel) % we need to iterate only through the FGs used in the specific experiment
                    idx = find(cellfun(@(c) strcmp(c.pgChannelName, obj.MWChannel{i}) , sg.FGchannels));
                    fg = sg.FGchannels{idx};
                    tf(i) = ~isempty(fg.linkedAWG);
                end
                if ~any(tf)
                    error('no AWG found for FG')
                end
                if isempty(obj.sequencesList) % if it's not empty that means that the flag clearAWG is set to false
                    obj.loadAWG(S, pg);
                end
            end

            % set the frequency generators' parameters
            obj.setFGparams('connect', 'amplitude', 'frequency', 'phase', {'output', 1})

            % if ~isempty(obj.freqGenName)
            %     numChannels = 0;
            %     if iscell(obj.freqGenName)
            %         % There are multiple FG, and they might have multiple
            %         % channels. For each FG, check the number of channels,
            %         % and set them.
            %         for i = 1:length(obj.freqGenName)
            %             fg = getObjByName(obj.freqGenName{i});
            %             if isempty(fg); throwBaseObjException(obj.freqGenName{i}); end
            %             fg.connect;
            %             numChannels = numChannels + fg.numChannels;
            %             if fg.numChannels > 1
            %                 fg.output = obj.WindFreakChannels;
            %             else
            %                 fg.output = true(1, fg.numChannels);
            %             end
            %             try
            %                 if obj.IQ.useIQ
            %                     fg.IQ.output = true;
            %                     fg.LoadAWGInternal(fg);
            %                 end
            %             catch err
            %                 warning('No internal IQ')
            %             end
            %         end
            %     else
            %         fg = getObjByName(obj.freqGenName);
            %         if isempty(fg); throwBaseObjException(obj.freqGenName); end
            %         fg.connect;
            %         numChannels = numChannels + fg.numChannels;
            %         if ~contains(fg.name, 'TektronixAWG')
            %             fg.output = true(1, fg.numChannels);
            %             try
            %                 if obj.IQ.useIQ
            %                     fg.IQ.output = true;
            %                     fg.LoadAWGInternal(fg);
            %                 end
            %             catch
            %                 warning('No internal IQ')
            %             end
            %         end
            %     end
            % 
            %     if length(obj.amplitude) <= numChannels
            %         obj.setMultipleFGAmplitudes(obj.amplitude);
            %     end
            % 
            %     if length(obj.frequency) <= numChannels
            %         obj.setMultipleFGFrequencies(obj.frequency);
            %     end
            % end
            
            % Initialize SPCM
            spcm = getObjByName(Spcm.NAME);
            if isempty(spcm); throwBaseObjException(Spcm.Name); end
            if spcm.hasGatedIntegrator() && any(strcmp(S.activeChannelNames,'GIgate'))
                spcm.detectionWithGI = 1;
            end
            if spcm.hasPhotodiode
                if obj.detectionDuration ~= obj.referenceDetectionDuration
                    error('Currently, with digitizer detection duration should be equal to the reference detection duration')
                end
                spcm.segmentDuration = obj.detectionDuration;
                spcm.fullDataAcquisition = obj.digitizerFullDataAcquisition;
                spcm.recordVoltageSpan = obj.recordVoltageSpan;
                spcm.daqVolatgeOffset = obj.voltageOffset;
            end

            
            % Setup 7's photodiode sets its input configuration itself (dual input: PhotoDiodeDigitizerNiDaqControlled.inputConfiguration).
            % The older differential-input block (spcm.hasDiffInput / hasLaserRef) was for that same detector only.
            % if spcm.hasDualInput()
            %     switch obj.inputConfiguration
            %         case 'norm'
            %             spcm.inputConfiguration = spcm.INPUT_CONFIGURATIONS{1};
            %         case 'diff'
            %             spcm.inputConfiguration = spcm.INPUT_CONFIGURATIONS{2};
            %         case 'ref'
            %             spcm.inputConfiguration = spcm.INPUT_CONFIGURATIONS{3};
            %         case 'defult'
            %             spcm.inputConfiguration = spcm.defultInputConfiguration;
            %         otherwise
            %             obj.sendError('"inputConfiguration" property can get just "norm", "diff", "ref", or "auto" values')
            %     end
            % end
            obj.prepareExperimentCounter(spcm, pg);
            if isempty(obj.averagesTimeStamp)
                obj.averagesTimeStamp = zeros(obj.averages, 6);
            end
        end

        function prepareExperimentCounter(obj, spcm, pg)
            % Create (and start) the SPCM counting task for this sequence.
            % Also used to rebuild it in the middle of a run: any NI-DAQ
            % error resets the whole card (NiDaq.checkError), which kills
            % the task, so a retry must start from a fresh one.
            pulseRepeats = obj.pulseRepeatsPerRun();    % obj.repeats unless a subclass walks (ExperimentAWGWalk)
            spcm.setSPCMEnable(true);
            numScans = obj.detectionPeriodsPerRepeat*pulseRepeats;
            
            if isa(spcm, 'SpcmTimeTaggerControlledNiDaqEnabled')   %just checking. added by rotem 29.1.21
                 numScans = obj.detectionPeriodsPerRepeat*obj.repeats*obj.getTotalNumberOfParams*obj.runsPerPerform; %obj.runsPerPerform added by yachel 29.6.21
            elseif isa(spcm, 'SpcmTimeTaggerControlledArduinoDaqEnabled')
                numScans = obj.detectionPeriodsPerRepeat*obj.repeats*obj.getTotalNumberOfParams*obj.runsPerPerform; %obj.runsPerPerform added by yachel 29.6.21
            end

            seqTime = pg.sequenceDuration() * 1e-6; % Multiplication in 1e-6 is for converting usecs to secs.
            timeout = 2 * seqTime * pulseRepeats;  % some multiple of the actual duration
            spcm.prepareExperimentCount(numScans, timeout, obj.getTotalNumberOfParams*obj.runsPerPerform); % obj.getTotalNumberOfParams added by rotem 18.4.21 %obj.runsPerPerform added by yachel 29.6.21
        end

        function validateCellInput(obj, varargin)
            for i=1:length(varargin)
                try
                    tf = exist('obj.(varargin{i})', 'var'); % not good
                catch
                    error('parameter %s doesn''t exist')
                end

                if isempty(obj.(varargin{i}))
                    continue % we don't always need to define all the parameters, namely phase.
                end
                if ~iscell(obj.(varargin{i}))
                    obj.(varargin{i}) = {obj.(varargin{i})};
                end

                if (length(obj.(varargin{i})) > 1) && any(size(obj.(varargin{i})) ~= size(obj.MWChannel))

                    error('%s  must be set as a cell array, each cell consisting the %s for a signal generator', varargin{i}, varargin{i});
                end

                if (length(obj.(varargin{i})) == 1) && any(size(obj.(varargin{i})) ~= size(obj.MWChannel))
                    obj.(varargin{i}) = repmat(obj.(varargin{i}), size(obj.MWChannel)); % so we can initialize all signal generators to the same value.
                end

            end
        end

        function setFGparams(obj, varargin)
            sg = getObjByName(SignalGenerator.NAME);
            pgChannels = sg.FGchannelMap(obj.MWChannel);

            connect = find(strcmp(varargin, 'connect'));
            try varargin(connect) = []; end % in 'try' so we don't get an error if the string 'connect' wasn't found.
            disconnect = find(strcmp(varargin, 'disconnect'));
            try varargin(disconnect) = []; end % in 'try' so we don't get an error if the string 'disconnect' wasn't found.
            
            for i = 1:length(pgChannels)
                newVal = zeros(1,2);
                newVal(2) = pgChannels(i);
                idx = sg.findOrderedFGindex(pgChannels(i));
                fg = sg.FGchannels{idx};

                % if connect
                %     fg.device.connect;
                % end

                for j = 1:length(varargin)
                    if iscellstr(varargin(j)) % we only have a parameter name
                        paramName = varargin{j};
                    else % we have both a parameter name and its value
                        paramName = varargin{j}{1};
                        if ( length(varargin{j})-1 ) == length(pgChannels) % the first cell is the paramName, so we need to subtract 1
                        paramValue = varargin{j}{i+1};
                        else % we assume there's only one value
                            paramValue = varargin{j}{2};
                        end
                    end

                    switch paramName
                        case 'frequency'
                            currFreq = obj.frequency{i};
                            if iscell(currFreq)
                                currFreq = cell2mat(currFreq);
                            end
                            if length(currFreq) > 1
                                currFreq = (max(currFreq) + min(currFreq)) / 2;
                            end
                            newVal(1) = currFreq;
                            if ~isempty(obj.baseband)
                                newVal(1) = obj.baseband;
                            end
                        case 'amplitude'
                            currAmplitude = obj.amplitude{i};
                            if iscell(currAmplitude)
                                currAmplitude = cell2mat(currAmplitude);
                            end
                            if length(currAmplitude) > 1
                                currAmplitude = max(currAmplitude);
                            end
                            newVal(1) = currAmplitude;
                        case 'output'
                            % currState = fg.queryValue(varargin{j}, sg.FGchannels{fgChannel}.pgChannelNumber);
                            % newOutput = ~currState;
                            newOutput = paramValue;
                            newVal(1) = newOutput;
                        case 'phase'
                            if isempty(obj.phase) || length(obj.phase{i}) > 1
                                continue;
                            end
                            if ~iscell(obj.phase{i})
                                newVal(1) = obj.phase{i};
                            else
                                if all(obj.phase{i}{1} == obj.phase{i}{1}(1))
                                    newVal(1) = obj.phase{i}{1}(1);
                                else
                                    newVal(1) = 0;
                                end
                            end
                    end

                    fg.device.(paramName) = newVal;
                end
                % if disconnect
                %     fg.device.disconnect;
                % end
            end
        end
        
        % function setMultipleFGAmplitudes(obj, amplitudes)
        %     % There are multiple FGs, and each has a different number of
        %     % channels. Sets the FGs' channels amplitude according to their
        %     % order.
        %     if iscell(obj.freqGenName) % Multiple FGs
        %         J = 1;
        %         for i = 1:length(obj.freqGenName)
        %             fg = getObjByName(obj.freqGenName{i});
        %             if isempty(fg); throwBaseObjException(obj.freqGenName{i}); end
        %             endJ = min(J + fg.numChannels - 1, length(amplitudes));
        %             fg.amplitude = amplitudes(J:endJ);
        %             J = J + fg.numChannels;
        %         end
        %     else % Single FG
        %         fg = getObjByName(obj.freqGenName);
        %         if isempty(fg); throwBaseObjException(obj.freqGenName); end
        %         fg.amplitude = amplitudes;
        %     end
        % end
        % 
        % function setMultipleFGFrequencies(obj, frequencies)
        %     % There are multiple FGs, and each has a different number of
        %     % channels. Sets the FGs' channels frequencies according to
        %     % their order.
        %     if iscell(obj.freqGenName) % Multiple FGs
        %         J = 1;
        %         for i = 1:length(obj.freqGenName)
        %             fg = getObjByName(obj.freqGenName{i});
        %             if ~fg.keepOn || isa(fg, 'FrequencyGeneratorSGT100A')
        %                 if isempty(fg); throwBaseObjException(obj.freqGenName{i}); end
        %                 endJ = min(J + fg.numChannels - 1, length(frequencies));
        %                 fg.frequency = frequencies(J:endJ);
        %             end
        %             J = J + fg.numChannels;
        %         end
        %     else % Signle FG
        %         fg = getObjByName(obj.freqGenName);
        %         if ~fg.keepOn || isa(fg, 'FrequencyGeneratorSGT100A')
        %             if isempty(fg); throwBaseObjException(obj.freqGenName); end
        %             fg.frequency = frequencies;
        %         end
        %     end
        % end

        function waveform = generateWaveform(exp, sequence, fg, idx) %signalGen, FGidx) % (obj, I_vec, Q_vec, varargin) % varargin = [clock, startPlayback, KeepLocalFile, path, filename, comment, copyright, no_scaling]
            % we first need to get some constants
            % fg = signalGen.device;
            % fg = signalGen.FGchannels{FGidx}.device;
            % if ischar(signalGen.FGchannels{FGidx}.linkedAWG)
            %     AWGidx = find(cellfun(@(s) strcmp(s.pgChannelName, signalGen.FGchannels{FGidx}.linkedAWG), signalGen.AWGchannels));
            % else
            %     AWGidx = find(cellfun(@(s) s.pgChannelNumber == signalGen.FGchannels{FGidx}.linkedAWG, signalGen.AWGchannels));
            % end
            % pgChannelName = signalGen.FGchannels{FGidx}.pgChannelName;
            % awg = signalGen.AWGchannels{AWGidx}.device;
            % [pulses, ~, pulseTimes] = getPulsesByChannel(sequence, signalGen.pgChannelName);
            % [pulses, ~, pulseTimes] = getPulsesByChannel(sequence, signalGen.FGchannels{FGidx}.pgChannelName);
            % [pulses, ~, pulseTimes] = getPulsesByChannel(sequence, fg.pgChannelName);
            [pulses, ~, pulseTimes] = getPulsesByChannel(sequence, fg);
            signalGen_duration = sum([pulses.duration]);
            % signalGen_duration = sum(sequence.pulses.duration(sequence.pulses.getOnChannels == signalGen.channelName))+exp.permutable_parameter*number_of_pulses; % won't work but that's the gist. It'll be resolved in debugging
            % waveformLength = (signalGen_duration + exp.laserInitializationDuration); % we're using laserInitializationDuration but any other experiment constant time can be used. This is only to make sure that the waveform is long enough for the instrument
            % waveformLength = min(waveformLengh, signalGen.awg.MIN_WAVEFORM_LENGTH);
            % signal = ones(1, waveformLength/dt);
            % dt = 1/(awg.sampleRate*1e-6);
            % t = [0:dt:waveformLength];
            % waveform = zeros(size(t));

            % inizialize our variables and make sure they're the right size
            % idx = find(cellfun(@(c) strcmp(fg.pgChannelName, c), exp.MWChannel));

            [pulses, ~, pulseTimes] = getPulsesByChannel(sequence, fg);
            
            % if exists(exp.startReadPairs)
            %     frequency = repmat(exp.frequency{idx}, size(cell2mat(exp.startReadPairs))./size(exp.frequency{idx}));
            %     deleteCells = find(cell2mat(exp.startReadPairs) == 0);
            %     frequency(deleteCells) = [];
            % end

            
            frequency = repmat(exp.frequency{idx}, size(pulses)./size(exp.frequency{idx})); %{exp.frequency{1}.*ones(size(pulses))};
            if ~iscell(frequency)
                frequency = num2cell(frequency);
            end

            amplitude = repmat(exp.amplitude{idx}, size(pulses)./size(exp.amplitude{idx}));
            if ~iscell(amplitude)
                amplitude = num2cell(amplitude);
            end

            if ~isempty(exp.phase)
                phase = repmat(exp.phase{idx}, size(pulses)./size(exp.phase{idx}));
                if ~iscell(phase)
                    phase = num2cell(phase);
                end
            else
                phase = cell(size(pulses));
            end

            if ~isempty(exp.envelope)
                envelope = repmat(exp.envelope{idx}, size(pulses)./size(exp.envelope{idx}));
            else % there's no exp.envelope so we'll create envelope using the amplitude parameter
                linear_amplitudes = cellfun(@(x) 10.^(x ./ 20), amplitude, 'UniformOutput', false);
                max_amplitude = max(unique(cell2mat(linear_amplitudes)));
                envelope = cellfun(@(x) string(abs(x / max_amplitude)), linear_amplitudes, 'UniformOutput', false);
                % envelope = cellfun(@(x) convertStringsToChars(x), envelope, 'UniformOutput', false);                
            end
            
            baseband = ( max(cell2mat(frequency)) + min(cell2mat(frequency)) ) / 2;
            % awg.baseband = baseband;

            %%% for testing %%%
            dt = 1/(10*baseband);
            waveformLength = pulses(end).duration + (pulseTimes(end)-pulseTimes(1));
            pulseTimes = pulseTimes - pulseTimes(1); % all pulses relevant to the first pulse.
            t1 = [0:dt:waveformLength];
            waveform = zeros(size(t1));


            for i = 1:length(pulses)
                freq = frequency{i};
                if ~exist('phase', 'var')
                    phase = {0};
                end
                if any(size(phase{i}) ~= size(freq))
                    pha = phase{i}*ones(size(freq));
                else
                    pha = phase{i};
                end
                env = repmat(envelope{i}, size(freq));
                startIdx = round(pulseTimes(i) / dt) + 1; % +1 for indexing
                endIdx = startIdx + round(pulses(i).duration / dt) - 1; % -1 for indexing?
                startTime = pulseTimes(i);
                endTime = (startTime + pulses(i).duration);


                % Ensure endIdx does not exceed the length of the waveform. Shouldn't happen because we make sure that the waveform is longer than the rf sequence
                if endIdx > length(waveform)
                    endIdx = length(waveform);
                end

                for j = 1:length(freq)
                    f = freq(j);
                    a = @(x) eval(env(j));
                    timeShift = pulses(i).duration/2;
                    sine = a(t1-(startTime+timeShift)).*cos(2*pi*f*t1 + pha(j)) .* (startTime <= t1) .* (t1 < endTime);
                    waveform = waveform + sine;

                end
                waveform(startIdx:endIdx) = waveform(startIdx:endIdx)/(length(freq));
            end
            waveform1 = waveform;

            dt = 1 / (20 * baseband);
            waveformLength = pulses(end).duration + (pulseTimes(end) - pulseTimes(1));
            pulseTimes = pulseTimes - pulseTimes(1);  % Shift all pulses to be relative to the first one.
            t = [0:dt:waveformLength];  % Time vector for the entire waveform adding dt to make sure that we get the full down conversion later.
            waveform = zeros(size(t));  % Pre-allocate waveform

            waveformObj = struct();
            waveformObj.emptyWaveform = zeros(size(t));  % Pre-allocate empty waveform
            waveformObj.pulseTimes = pulseTimes;  % Store normalized pulse times
            waveformObj.pulseIndices = zeros(length(pulses), 2);  % Store start and end indices for each pulse
            waveformObj.pulseWaveform = cell(length(pulses), 1);  % Cell array to store pulse waveforms
            waveformObj.t = t;

            % Iterate over pulses and build waveform
            for i = 1:length(pulses)
                freq = frequency{i};
                if any(size(phase{i}) ~= size(freq))
                    pha = phase{i}*ones(size(freq)); % Phase for each frequency
                else
                    pha = phase{i};
                end
                env = repmat(envelope{i}, size(freq));  % Envelope for each frequency

                % Determine the indices for the current pulse
                startIdx = round(pulseTimes(i) / dt) + 1;  % Convert time to index
                endIdx = startIdx + round(pulses(i).duration / dt) - 1;  % Duration to indices. -1 for overlap between adjancent pulses.
                endIdx = min(endIdx, length(waveform)); % Ensure the end index does not exceed the length of the waveform

                % Store pulse indices
                waveformObj.pulseIndices(i, :) = [startIdx, endIdx];

                % Define time vector for the current pulse only
                tPulse = t(startIdx:endIdx);  % Extract the time slice for the current pulse

                for j = 1:length(freq)
                    % Calculate the time-shifted sine wave for the pulse
                    % a = @(x) eval(env(j));  % Envelope function for the j-th frequency
                    a = str2func("@(t) " + env(j));  % Envelope function for the j-th frequency
                    timeShift = pulses(i).duration / 2;  % Time shift for the pulse center
                    sineWave = a(tPulse - timeShift) .* cos(2 * pi * freq(j) * tPulse + pha(j));

                    % Add the current sine wave to the waveform at the relevant indices
                    waveform(startIdx:endIdx) = waveform(startIdx:endIdx) + sineWave;
                end

                % Normalize the segment if there are multiple frequencies
                waveform(startIdx:endIdx) = waveform(startIdx:endIdx) / length(freq);
                waveformObj.pulseWaveform{i} = waveform(startIdx:endIdx);
            end
            waveformObj.emptyWaveform = waveform;
            waveform = waveformObj;
        end

        function loadAWG(obj, S, pg)

            % get a list of all frequency generators
            % fgCell = FrequencyGenerator.getFG();
            sg = getObjByName(SignalGenerator.NAME);


            % initialize empty cells for temporary data
            % changed permutable_parameter to tau for now
            totalParamNum = getTotalNumberOfParams(obj);
            sequences = cell(totalParamNum,1);
            if isprop(obj, 'privateSequences')
                sequences = obj.privateSequences';
                if isempty(obj.sequencesList)
                    obj.sequencesList = sequences;
                end
            end
            for i = 1:totalParamNum
                obj.changeSequence(i);
                S = pg.sequence;
                sequences{i} = S.copySequence;
                seqName = [obj.NAME, '_', num2str(i)];
                sequences{i}.name = seqName;
            end

            waveforms = cell(size(obj.MWChannel,1), size(sequences,1));
            waveforms1 = cell(size(obj.MWChannel,1), size(sequences,1));
            a=tic;
            % create all sequences from the base sequence and permutated
            % parameter
            % update the sequence if the signal generator is using AWG
            for i = 1:length(obj.MWChannel) % we need to iterate only through the FGs used in the specific experiment
                idx = sg.findOrderedFGindex(sg.FGchannelMap({obj.MWChannel{i}}));
                fg = sg.FGchannels{idx};
                if ~isempty(fg.linkedAWG)
                    FGchannel = fg.pgChannelName; % need to get channel name for the fg
                    % waveforms = cell(size(obj.MWChannel,1), size(sequences,1));
                    for j = 1:length(fg.linkedAWG) % multiple AWGs connected to a single FG isn't supported yet
                        % AWGchannel = fg.linkedAWG{k};
                        awg = sg.AWGchannels{sg.AWGchannelMap({fg.linkedAWG{j}})};
                        pgChannelName = fg.pgChannelName;
                     
                        for k = 1:totalParamNum
                            if isprop(obj, 'privateSequencesFreq') % all the sequences were created in the specific experiment, so we need to load the parameters
                                obj.frequency = obj.privateSequencesFreq{k};
                                obj.amplitude = obj.privateSequencesAmp{k};
                                obj.phase = obj.privateSequencesPhase{k};
                            end
                            if isempty(waveforms{i,k})
                                % waveforms{i,k} = obj.generateWaveform(sequences{k}, fg);
                                % waveforms{i,k} = obj.generateWaveform(sequences{k}, pgChannelName, i);
                                waveforms1{i,k} = Waveform(obj, sequences{k}, pgChannelName, awg.device, i, obj.baseband);
                            end

                            % now we can update the sequence that is sent to the pulse generator
                            if strcmp(class(fg.device), class(awg.device))
                                opMode = 'internal';
                            else
                                opMode = 'external';
                            end
                            opMode = fg.opMode;
                            sequences{k}.updateInternal(FGchannel, awg.pgChannelName, awg.device.triggerDuration, fg.keepPGchannelOn, opMode);
                        end
                        % We have all the waveforms, now we can load them into the AWG.
                        awg.device.loadAWGInternal(awg.device, {waveforms1{i,:}})
                        % if ~isempty(obj.baseband)
                        %     if isempty(obj.frequencyInternal)
                        %         obj.frequencyInternal = obj.frequency;
                        %     end
                        %     obj.frequency{i} = obj.baseband;
                        % end
                    end
                end
            end
            toc(a)

            % we need to store somewhere all of the sequences (we already computed them, it's a shame to do so on the fly again)
            if isempty(obj.sequencesList)
                obj.sequencesList = sequences;
            end

            

            % create the IQ data and load all waveforms to instrument
            % for i = 1:length(sgCell)
            %     if ~isempty(waveforms{i})
            %         names = params = cellfun(@(x) x.name, sequences); %, 'UniformOutput', false);
            %         loadAWGInernal(sgCell{i}, waveforms(i,:), names)
            %     end
            % end

            
% 
% 
%             % fgCell = FrequencyGenerator.getFG();
%             fg_names = cellfun(@(c) c.name, fgCell, 'UniformOutput', false);
%             fg = fgCell{contains(fg_names, 'SGT')};
%             fg.IQ.segment_names = []; % temporarly here, needs to be moved to experiment wrapup (not necessarily the function, but the operation)
% %             fg.IQ.repeats = []; % temporarly here, needs to be moved to experiment wrapup (not necessarily the function, but the operation)
%             if size(obj.IQ.wfRepeats) == 1
%                 fg.IQ.repeats = obj.IQ.wfRepeats*ones(1,size(obj.IQ.IQ_arrays, 3));
%             else
%                 fg.IQ.repeats = obj.IQ.wfRepeats;
%             end
% 
% 
%             opt_params = [fieldnames(obj.IQ), struct2cell(obj.IQ)];
%             opt_params = opt_params(2:end,:)';
%             opt_params = opt_params(:);
%             for i = 1:size(obj.IQ.IQ_arrays, 3)
%                 if length(obj.IQ.duration) > 1
%                     idx = cellfun(@(c) contains(char(c), 'duration') , opt_params, 'UniformOutput', true);
%                     opt_params{find(idx)+1} = obj.IQ.duration(i);
%                 end
%                 if length(obj.IQ.switchWF) > 1
%                     idx = cellfun(@(c) contains(char(c), 'switchWF') , opt_params, 'UniformOutput', true);
%                     opt_params{find(idx)+1} = obj.IQ.switchWF(i);
%                 end
%                 if length(obj.IQ.wfRepeats) > 1
%                     idx = cellfun(@(c) contains(char(c), 'wfRepeats') , opt_params, 'UniformOutput', true);
%                     opt_params{find(idx)+1} = obj.IQ.wfRepeats(i);
% %                     fg.IQ.repeats = [fg.IQ.repeats, obj.IQ.wfRepeats(i)];
%                 end
%                 if ~exist(obj.IQ.filename)
%                     idx = cellfun(@(c) contains(char(c), 'filename') , opt_params, 'UniformOutput', true);
%                     opt_params{find(idx)+1} = ['untitled', num2str(i), '.wv'];
%                     fg.IQ.segment_names = [fg.IQ.segment_names; convertCharsToStrings(opt_params{find(idx)+1})];
% %                     fgCell = FrequencyGenerator.getFG();
% %                     fn_name = cellfun(@(c) c.name, opt_params, 'UniformOutput', false);
% %                     fn_idx = find(contains(fn_name, 'SGT'));
% %                     opt_params(fn_idx) = ['untitled', num2str(i), '.wv'];
%                     % sgt100 = fgCell{sgt_idx};
% %                     sgt100 = fgCell{contains(fg_names, 'SGT')};
% %                     obj.IQ.filename = ['untitled', num2str(i), '.wv'];
%                 end
%                 obj.generateIQ(obj.IQ.IQ_arrays(1,:,i), obj.IQ.IQ_arrays(2,:,i), opt_params);
%             end
        end
    end
    
    methods (Static, Access = {?Experiment, ?ExperimentAWG, ?SpcmCounter})
        function expName = getSetCurrentExp(newExperimentName)
            % "Static property" which stores the name of the experiment
            % currently running.
            % If given input, it will be saved as the new current
            % experiment name.
            persistent eName
            
            if exist('newExperimentName', 'var')
                if isa(newExperimentName, 'Experiment')
                    newExperimentName = newExperimentName.name;
                else
                    assert(ischar(newExperimentName))
                end
                
                eName = newExperimentName;
            elseif isempty(eName)
                eName = '';
            end
            
            expName = eName;
        end
    end

    methods (Static)
        function [expNamesCell, expClassNamesCell] = getExperimentNames()
            %GETEXPERIMENTSNAMES returns cell of char arrays with names of
            %valid Experiments.
            % Algorithm: scan '\Experiments' folder, and get the Constant
            % property 'EXP_NAME' from each file (if exists). Add also
            % 'SpcmCounter', whatever be in the folder
            
            persistent expNames expClassNames
            if isempty(expNames)
                % Each folder is scanned independently: one unreachable
                % folder (e.g. Trackables, which resolves against the Google
                % Drive "NV Lab" folder and errors when it is not mounted)
                % must not take the whole experiment list down with it.
                expFileNames = [ ...
                    Experiment.filesInFolderOrEmpty(Experiment.PATH_ALL_EXPERIMENTS, 'Experiments'), ...
                    Experiment.filesInFolderOrEmpty(Experiment.PATH_CALIBRATIONS, 'Calibrations'), ...
                    Experiment.trackableFilesOrEmpty()];
                
                % Extract names
                expClassNames = PathHelper.removeDotSuffix(expFileNames);
                expNames = cell(size(expFileNames));
                for i = 1:length(expFileNames)
                    % We extract the NAME property using an in-house
                    % function (which avoids using eval)
                    try
                        expNames{i} = getConstPropertyfromString(expClassNames{i}, 'NAME');
                    catch err
                        warning(err.message)
                    end
                end
                % Both lists are appended to, so that index i always refers
                % to the same experiment in each. Previously only expNames
                % grew here, which left the two lists a different length and
                % made getExpByName index past the end of expClassNames.
                expNames{end+1} = SpcmCounter.NAME;     % todo: think about this
                expClassNames{end+1} = 'SpcmCounter';
            end

            expNamesCell = expNames;
            expClassNamesCell = expClassNames;
        end

        function fileNames = filesInFolderOrEmpty(folder, description)
            % All .m files in a folder, or {} (with a warning) if the folder
            % cannot be read. Used so that experiment discovery degrades
            % gracefully instead of failing outright.
            fileNames = {};
            try
                if ~PathHelper.isFolderExists(folder)
                    warning('Could not find the %s folder at "%s". Skipping it.', description, folder);
                    return
                end
                [~, fileNames] = PathHelper.getAllFilesInFolder(folder, 'm');
            catch err
                warning('Could not read the %s folder at "%s": %s', description, folder, err.message);
            end
        end

        function fileNames = trackableFilesOrEmpty()
            % Trackable.PATH_ALL_TRACKABLES resolves against the Google Drive
            % "NV Lab" folder, and errors outright when that is not mounted.
            % Reading the constant is therefore wrapped as well.
            fileNames = {};
            try
                folder = Trackable.PATH_ALL_TRACKABLES;
            catch err
                warning('Could not resolve the Trackables folder: %s', err.message);
                return
            end
            fileNames = Experiment.filesInFolderOrEmpty(folder, 'Trackables');
        end

        function expName = current()
            % Public getter to private static property
            expName = Experiment.getSetCurrentExp();
        end
        
        function outputList = strList(inputList)
            s = inputList';
            outputList = cat(2,s{:});
        end
        
    end
        
    %% Saving, loading and extracting data
    methods
        function save(obj, path)
            % Saves the experiment.
            % Three use cases - 
            % 1. no input argument (except obj): saves the file in the
            %    default folder, under a default name (e.g.
            %    'Echo_20180917_113506.mat')
            % 2. one extra argument - full path: saves the file as the path
            %    requested.
            % 3. one extra argument - folder name: saves the file at the
            %    specified folder, with the default name.
            
            
            % In order to save the Experiment which invoked this method, we
            % need to set it as The Current Experiment
            Experiment.getSetCurrentExp(obj.NAME);
            
%             sl = SaveLoad.getInstance(Savable.CATEGORY_EXPERIMENTS);
%             if ~isfield(sl.mLocalSaveStruct, obj.NAME)
%                 sl.saveParamsToLocalStruct();
%             end
%             sl.saveResultsToLocalStruct();
            sl = SaveLoad.getInstance(Savable.CATEGORY_EXPERIMENTS);
            % The struct's field is the name made valid ('AWG ESR' -> 'AWG_ESR'). Testing the
            % name itself always failed, so every save re-took the parameter snapshot.
            if ~isstruct(sl.mLocalSaveStruct) ...
                    || ~isfield(sl.mLocalSaveStruct, matlab.lang.makeValidName(obj.name))
                sl.saveParamsToLocalStruct();
            end
            sl.saveResultsToLocalStruct();
            switch nargin
                case 1
                    % Use case 1
                    if obj.shouldAutosave
                        sl.autoSave
                    else
                        sl.save;
                    end
                case 2
                    filename = PathHelper.getFileNameFromFullPathFile(path);
                    if isempty(filename)
                        % Use case 3
                        path = PathHelper.joinToFullPath(path, sl.mLoadedFileName);
                    end
                    path = [PathHelper.removeDotSuffix(path), SaveLoad.SAVE_FILE_SUFFIX];  % Making sure there is proper suffix
                    sl.saveAs(path)
            end
        end
        
        function load(obj, savedStruct)
            % Load a previously saved experiment.
            if isfield(savedStruct, 'Name') && strcmp(obj.NAME, savedStruct.Name)
                loadStateFromStruct(obj, savedStruct, Savable.CATEGORY_EXPERIMENTS, '')
                obj.restartFlag = false;
            elseif isfield(savedStruct, obj.NAME)
                loadStateFromStruct(obj, savedStruct.(obj.NAME), Savable.CATEGORY_EXPERIMENTS, '')
                obj.restartFlag = false;
            else
                obj.sendWarning('Experiment is of the wrong kind')
            end
        end
    end
end
