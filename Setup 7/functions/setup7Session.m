function [jsonLocation, h, awg, P] = setup7Session(resultsFolder)
%SETUP7SESSION Start a Setup 7 session: main, calibration paths, Helmholtz (state and coil
% calibration from expProperties.json), AWG settings.
%
%   [jsonLocation, h, awg, P] = setup7Session;                % newest calibration folder
%   [jsonLocation, h, awg, P] = setup7Session('2026-08-14');  % pin an older one
%
% Re-run it whenever you re-run main: main rebuilds the device objects, which drops the
% AWG settings below. setup7Paths('list') shows the available calibration folders.
%
% awg.keepOn = true leaves the MW outputs on at disconnect, so an experiment that re-runs
% without reloading the AWG still emits MW. The walk-engine classes (Rabi, both ESRs,
% Ramsey, Echo, T1) switch their outputs on at every prepare; the other AWG classes do
% not, which is why it stays on.

    if nargin < 1; resultsFolder = ''; end

    main;

    if isempty(resultsFolder); P = setup7Paths; else; P = setup7Paths(resultsFolder); end
    jsonLocation = P.json;

    h = Helmholtz;
    h.load(P.json);     % "Helmholtz" block of expProperties.json: currents + coil calibration
    h.control('auto');

    awg = getObjByName('TektronixAWG');
    if isempty(awg)
        fgs = FrequencyGenerator.getFG();
        for iFg = 1:numel(fgs)
            if contains(fgs{iFg}.name, 'TektronixAWG'); awg = fgs{iFg}; break; end
        end
    end
    if isempty(awg)
        error('setup7Session: no TektronixAWG found after main.');
    end

    awg.keepOn = true;
    awg.resetCommandCount;

    fprintf('AWG session: keepOn %d\n', awg.keepOn);
end
