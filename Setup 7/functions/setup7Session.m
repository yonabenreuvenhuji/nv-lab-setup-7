function [jsonLocation, h, awg, P] = setup7Session(resultsFolder, mode)
%SETUP7SESSION Start a Setup 7 session: every Setup 7 folder on the path (setup7AddPath),
% main, calibration paths, Helmholtz (state and coil calibration from expProperties.json), AWG
% settings.
%
%   [jsonLocation, h, awg, P] = setup7Session;                % newest calibration folder
%   [jsonLocation, h, awg, P] = setup7Session('2026-08-14');  % pin an older one
%   [jsonLocation, h, awg, P] = setup7Session('', 'force');   % redo it all, even if set up
%
% ONCE PER MATLAB SESSION: a second call finds the session it set up -- the same AWG, still
% with keepOn, the same Helmholtz object, the same calibration folder -- and only hands its
% outputs back, so the first cell of a run script can be run again without restarting
% anything. It sets up again by itself when that session is gone: main was re-run (which
% rebuilds the device objects and drops the AWG settings below), the Helmholtz window was
% closed, or another calibration folder is asked for. setup7Paths('list') shows the folders.
%
% awg.keepOn = true leaves the MW outputs on at disconnect, so an experiment that re-runs
% without reloading the AWG still emits MW. The walk-engine classes (Rabi, both ESRs,
% Ramsey, Echo, T1) switch their outputs on at every prepare; the other AWG classes do
% not, which is why it stays on.

    if nargin < 1; resultsFolder = ''; end
    if nargin < 2; mode = ''; end
    resultsFolder = char(resultsFolder);
    force = strcmpi(mode, 'force') || strcmpi(resultsFolder, 'force');
    if strcmpi(resultsFolder, 'force'); resultsFolder = ''; end

    KEY = 'setup7Session';
    prev = getappdata(groot, KEY);
    if ~force && isstruct(prev) && sessionAlive(prev, resultsFolder)
        jsonLocation = prev.P.json; h = prev.h; awg = prev.awg; P = prev.P;
        fprintf(['setup7Session: already set up in this MATLAB session (%s), nothing done. ' ...
                 'setup7Session(''%s'', ''force'') sets up again.\n'], prev.when, resultsFolder);
        return
    end

    setup7AddPath(struct('quiet', true));   % the subfolders of functions\ and the rest

    main;

    if isempty(resultsFolder); P = setup7Paths; else; P = setup7Paths(resultsFolder); end
    jsonLocation = P.json;

    % The Helmholtz object outlives main (and a second one is refused: "Another object named
    % Helmholtz already exists"), so one still open is reused; closing its window removes it.
    h = getObjByName('Helmholtz');
    if isempty(h) || ~isvalid(h)
        h = Helmholtz;
    end
    h.load(P.json);     % "Helmholtz" block of expProperties.json: currents + coil calibration
    h.control('auto');

    awg = findAwg();
    if isempty(awg)
        error('setup7Session: no TektronixAWG found after main.');
    end

    awg.keepOn = true;
    awg.resetCommandCount;

    setappdata(groot, KEY, struct('P', P, 'h', h, 'awg', awg, 'folder', resultsFolder, ...
        'when', char(datetime('now', 'Format', 'HH:mm'))));
    fprintf('AWG session: keepOn %d\n', awg.keepOn);
end

function tf = sessionAlive(prev, resultsFolder)
    % The session set up last time is still the one in use.
    tf = false;
    try
        if ~strcmp(prev.folder, resultsFolder); return; end
        if isempty(prev.awg) || ~isvalid(prev.awg) || ~prev.awg.keepOn; return; end
        if ~isequal(findAwg(), prev.awg); return; end              % main was re-run
        hNow = getObjByName('Helmholtz');
        if isempty(prev.h) || ~isvalid(prev.h) || isempty(hNow) || ~isequal(hNow, prev.h); return; end
        tf = true;
    catch
        tf = false;     % anything odd: set up again
    end
end

function awg = findAwg()
    awg = getObjByName('TektronixAWG');
    if isempty(awg)
        fgs = FrequencyGenerator.getFG();
        for iFg = 1:numel(fgs)
            if contains(fgs{iFg}.name, 'TektronixAWG'); awg = fgs{iFg}; break; end
        end
    end
end
