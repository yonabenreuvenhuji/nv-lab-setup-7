function exp = pastRun(what)
%PASTRUN Open a saved run in its experiment window: look at it, fit it, save it with the fit.
%
%   pastRun                                   % pick a saved run (.mat) in a file dialog
%   pastRun('AWG Ramsey')                     % an empty Ramsey window; its Load... picks the file
%   pastRun('G:\...\_AutoSave\AWG Ramsey_20261130_171200.mat')
%   b = pastRun(...);                         % the past run's experiment, for scripts:
%   b.fit(struct('nHyperfine', 2)); b.saveToFile;
%
% THE WINDOW is the experiment's own -- Fit and its options, Parameters, Show without, the
% views, Open In Figure -- with the run's data, fits and fit options as they were saved. What
% runs is off: Start and Halt are disabled, and Restart's place has Load..., which opens
% another saved run of the same kind in the same window. Save writes the fits back into the
% file the run came from (its data untouched), and refreshes the .png and .fig beside it;
% right-click Save for Save as.
%
% IT IS A COPY. The window belongs to 'AWG Ramsey (past run)', a second object of the
% experiment's class, so the live AWG Ramsey -- its parameters, its data, a run in progress --
% is never touched, and the setup's own saves never include the past run.
%
% NO SETUP NEEDED. In a MATLAB where the setup is not running, a dummy one (no hardware,
% offlineSetupJson) is started for the window. That MATLAB then cannot run the real setup:
% start the setup in a fresh MATLAB, or run main BEFORE pastRun.
%
% Experiments with a past-run window: the ones with a fit (AWG ESR, AWG ESR Pulsed, AWG
% Rabi, AWG Ramsey, AWG Echo, AWG T1) -- their classes take the copy's name.

    if nargin < 1 || isempty(what)
        start = '';
        try; start = SaveLoad.PATH_DEFAULT_AUTO_SAVE; catch; end
        [f, folder] = uigetfile('*.mat', 'Open a saved run', start);
        if isequal(f, 0); exp = []; return; end
        what = fullfile(folder, f);
    end
    what = char(what);

    ensureSetup();

    % which experiment, and which file
    file = '';
    if endsWith(lower(what), '.mat') || isfile(what)
        file = what;
        if ~isfile(file); error('pastRun: no file %s', file); end
        S = load(file, 'myStruct');
        if ~isfield(S, 'myStruct'); error('pastRun: %s is not a saved run (no myStruct in it).', file); end
        expName = Experiment.savedExpName(S.myStruct);
        if isempty(expName); error('pastRun: %s holds no experiment run.', file); end
    else
        expName = what;
    end
    [names, classes] = Experiment.getExperimentNames();
    k = find(strcmp(names, expName), 1);
    if isempty(k)
        error('pastRun: no experiment called "%s". Known: %s.', expName, strjoin(names, ', '));
    end

    % the copy: made once, reused
    viewName = sprintf('%s (past run)', expName);
    exp = getObjByName(viewName);
    if isempty(exp) || ~isvalid(exp)
        try
            exp = feval(classes{k}, viewName);
        catch err
            error('pastRun: %s has no past-run window (%s). Experiments with one: the AWG ones with a fit.', ...
                expName, err.message);
        end
        if ~strcmp(exp.name, viewName)
            error('pastRun: the %s class does not take a name, so a copy beside the live one cannot be made.', classes{k});
        end
        exp.makePastRun();
    end

    GuiControllerExperiment(viewName).start;
    if ~isempty(file)
        exp.loadPastRun(file);
    end
    if nargout == 0; clear exp; end
end

function ensureSetup()
    % The setup's objects, which every experiment needs: the live ones if this MATLAB runs the
    % setup, else a dummy setup (no hardware).
    live = false;
    try; live = ~isempty(getObjByName(Spcm.NAME)); catch; end
    if live; return; end
    if isempty(getappdata(groot, 'JsonInfoReaderOverride')) && isempty(getappdata(groot, 'JsonInfoReaderStub'))
        setappdata(groot, 'JsonInfoReaderOverride', offlineSetupJson());
        setappdata(groot, 'pastRunOffline', true);
        fprintf(['pastRun: the setup is not running in this MATLAB, so a dummy one (no hardware) ' ...
                 'is started for the window.\n         This MATLAB cannot run the real setup now: ' ...
                 'use a fresh MATLAB for that.\n']);
    end
    Setup.init;
end
