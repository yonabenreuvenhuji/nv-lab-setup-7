function S = offlineSetupJson(detector)
%OFFLINESETUPJSON The setup's configuration with every device swapped for its dummy.
%
%   S = offlineSetupJson;                 % photodiode (setup 7)
%   S = offlineSetupJson('counter');      % a photon counter instead
%
% The repo's own Setup 7\jsons\setupInfo.json, so nothing is read from C:\lab; saves go to a
% temp folder. mainOffline (the main window on dummy hardware) and pastRun (a saved run's
% window, on a PC without the setup) both start the setup from it:
%
%   setappdata(groot, 'JsonInfoReaderOverride', offlineSetupJson);  Setup.init;

    if ~exist('detector', 'var') || isempty(detector); detector = 'photodiode'; end
    s7 = fileparts(fileparts(fileparts(mfilename('fullpath'))));   % from functions\session
    S = jsondecode(fileread(fullfile(s7, 'jsons', 'setupInfo.json')));
    S.showEvents = false;
    S.daq.dummy = true;
    S.pulseGenerator = struct('type', 'dummy', 'channelNames', {S.pulseGenerator.channelNames}, ...
        'channelValues', S.pulseGenerator.channelValues);
    switch lower(detector)
        case 'photodiode'
            S.spcm = struct('classname', 'photodiodeDummy', 'Switch', S.spcm.Switch);
        otherwise
            S.spcm = struct('classname', 'dummy', 'Switch', S.spcm.Switch);
    end
    S.stages = struct('type', 'Dummy', 'name', 'Stage (dummy)', 'axes', 'xyz', 'tilt_available', false);
    for k = 1:numel(S.lasers)
        S.lasers(k).aomControl.classname = 'dummy';
    end
    sg = S.signalGenerators(1);     % the Tektronix AWG, with its MW and MW2 channels
    sg.type = 'AWGdummy';
    sg.name = 'AWGdummy';
    S.signalGenerators = sg;
    S.savesFolder = fullfile(tempdir, 'nv-lab-offline-saves', filesep);
    if ~exist(S.savesFolder, 'dir'); mkdir(S.savesFolder); end
end
