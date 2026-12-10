function env = awgTestSetup(opts)
%AWGTESTSETUP The setup's objects on dummy hardware, for testing the AWG code offline.
%
%   env = awgTestSetup;                                  % the rebuilt driver's dummy
%   env = awgTestSetup(struct('legacy', true));          % the pre-rebuild driver (captures)
%
% Run in a fresh MATLAB (e.g. matlab -batch): the setup's devices are created once per
% session, and the legacy driver shadows the real dummy for the whole session.
%
% Builds Setup 7's configuration from Setup 7/jsons/setupInfo.json with every device swapped
% for its dummy (as mainOffline does, without the GUI and without the coils), then replaces
% the detector by AwgSimDetector wired to the dummy AWG's instrument model.
%
% env.awg     the AWG object (FrequencyGeneratorTektronixAWGDummy)
% env.model   its AwgScpiModel
% env.pg      the dummy pulse generator
% env.spcm    the AwgSimDetector
% env.json    the calibration json the run script would use (setup7Paths().json)

    if nargin < 1 || isempty(opts); opts = struct(); end
    if ~isfield(opts, 'legacy'); opts.legacy = false; end

    here = fileparts(mfilename('fullpath'));
    s7 = fileparts(fileparts(here));
    repo = fileparts(s7);
    addpath(genpath(fullfile(repo, 'src')));
    addpath(fullfile(s7, 'functions'));
    setup7AddPath(struct('quiet', true));   % the engine calls functions\signal\; testAwgClasses
                                            % runs AWGExpMwQuadrature (calibrations\level 4\)
    addpath(here);
    if opts.legacy
        addpath(fullfile(here, 'legacy'));      % prepended: shadows the real dummy
    end

    S = jsondecode(fileread(fullfile(s7, 'jsons', 'setupInfo.json')));
    S.showEvents = false;
    S.debugMode = false;
    S.daq.dummy = true;
    S.pulseGenerator = struct('type', 'dummy', 'channelNames', {S.pulseGenerator.channelNames}, ...
        'channelValues', S.pulseGenerator.channelValues);
    S.spcm = struct('classname', 'photodiodeDummy', 'Switch', S.spcm.Switch);
    S.stages = struct('type', 'Dummy', 'name', 'Stage (dummy)', 'axes', 'xyz', 'tilt_available', false);
    for k = 1:numel(S.lasers); S.lasers(k).aomControl.classname = 'dummy'; end
    sg = S.signalGenerators(1);     % the Tektronix AWG, with its MW and MW2 channels
    sg.type = 'AWGdummy';
    sg.name = 'AWGdummy';
    S.signalGenerators = sg;
    if isfield(S, 'Helmholtz'); S = rmfield(S, 'Helmholtz'); end
    S.savesFolder = fullfile(tempdir, 'nv-lab-awg-tests', filesep);
    if ~exist(S.savesFolder, 'dir'); mkdir(S.savesFolder); end
    setappdata(groot, 'JsonInfoReaderOverride', S);
    setappdata(groot, 'mainOfflineActive', true);

    warning('off', 'MATLAB:class:AbstractDefaultValue');    % Experiment.getExperimentNames noise
    if isfield(opts, 'verbose') && opts.verbose; Setup.init; else; evalc('Setup.init'); end

    fgs = FrequencyGenerator.getFG();
    env.awg = fgs{1};
    env.awg.keepOn = true;
    if isprop(env.awg, 'commDelayTime'); env.awg.commDelayTime = 0; end   % legacy knob
    env.model = env.awg.model;
    env.pg = getObjByName(PulseGenerator.NAME);

    det = AwgSimDetector();
    det.awgModel = env.model;
    replaceBaseObject(det);
    env.spcm = det;

    P = setup7Paths();
    env.json = P.json;
    env.legacy = opts.legacy;
end
