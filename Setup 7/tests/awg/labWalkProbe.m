function out = labWalkProbe(opts)
%LABWALKPROBE Lab-PC probe for the CW ESR walk: triggers per pg.run, and what runs around it.
%
%   [jsonLocation, h, awg] = setup7Session;
%   out = labWalkProbe;                              % both parts, about 3 minutes
%   out = labWalkProbe(struct('profile', false))     % part 1 only (no microwave at all)
%
% Run it on both branches (setup-7 and daq-father-merge), each in a fresh MATLAB after
% setup7Session, and compare what they print. It works from any folder (it finds the repo
% from the path), so a copy outside the repo, e.g. C:\lab\labWalkProbe.m plus addpath('C:\lab'),
% runs the same probe on both branches. Results are also saved next to it, in
% lab-probes\labWalkProbe_<branch>_<time>.mat.
%
% PART 1, triggers per pg.run (EMITS NO MICROWAVE: the AWG plays zeros). Prepares the run
%   script's zero-field ESR, so the pulse generator holds exactly the sequence and repeats the
%   walk streams, then replaces the AWG's content with a chain of 1000 zero steps, each waiting
%   for one trigger, on both outputs. Every pg.run then moves the AWG on by the number of
%   trigger edges it received; one per repeat (pg.repeats) is expected. Three ways:
%     A  pg.run alone (the sequence stays in the Pulse Streamer: re-armed each time)
%     B  the sequence uploaded again before each pg.run
%     C  as the walk does it: digitizer started, pg.run, data read, digitizer stopped
% PART 2, one average of that ESR under the MATLAB profiler: how many times each pulse
%   generator, Pulse Streamer, switch, laser, DAQ, digitizer, AWG and event method ran, and the
%   walk's own summary (retries, re-arms). This part plays the ESR, so it emits microwave as
%   the run script's cell does.

    if nargin < 1 || isempty(opts); opts = struct(); end
    if ~isfield(opts, 'profile'); opts.profile = true; end
    if ~isfield(opts, 'runs'); opts.runs = 4; end
    K = 1000;                                       % zero steps in the counting chain

    here = fileparts(mfilename('fullpath'));
    repo = fileparts(fileparts(fileparts(which('Setup'))));     % <repo>\src\Setup\Setup.m
    out = struct();
    out.env = environment(repo);
    fprintf('\n=== labWalkProbe on %s (%s), MATLAB %s\n', out.env.branch, out.env.commit, out.env.matlab);
    fprintf('    PH: %s\n    P:  %s\n', strjoin(out.env.whichPH, ' | '), strjoin(out.env.whichP, ' | '));

    awg = findAwg();
    pg = getObjByName(PulseGenerator.NAME);
    spcm = getObjByName(Spcm.NAME);
    if isempty(awg) || isempty(pg) || isempty(spcm)
        error('labWalkProbe: run setup7Session first (no AWG, pulse generator or detector found).');
    end
    h = getObjByName('Helmholtz');
    if ~isempty(h) && isvalid(h)
        h.control('off');                           % as the run script's zero-field cell
    end

    %% Part 1: triggers per pg.run
    fprintf('\n--- part 1: triggers per pg.run (the AWG plays zeros)\n');
    a = esrCell();
    figsBefore = findall(groot, 'Type', 'figure');
    evalc('a.plotSequence();');                     % prepare: the walk's pulse sequence and repeats
    close(setdiff(findall(groot, 'Type', 'figure'), figsBefore));
    spcm.setSPCMEnable(false);                      % the same detector state on both branches
    try spcm.stopExperimentCount; catch; end
    nRep = pg.repeats;
    S = pg.sequence;
    fprintf('    ESR walk sequence: %.3f us per repeat, pg.repeats = %d, pg.fixDelays = %d\n', ...
        S.duration, nRep, pg.fixDelays);

    awg.Stop();
    awg.ResetStoredData();
    awg.SampleRate = awg.MAX_SAMPLE_RATE;
    z = awg.AddWaveformByPoints(zeros(1, awg.MIN_WAVEFORM_LENGTH));
    chain = awg.AddSequence(repmat(z, 1, K), ones(1, K), ones(1, K));
    awg.LoadWaveform();
    awg.LoadSequence();
    awg.assignSequence(chain, 1);
    awg.assignSequence(chain, 2);

    out.part1 = struct();
    out.part1.A = countRuns(awg, K, opts.runs, @() pg.run);
    report('A  pg.run alone', out.part1.A, nRep);
    out.part1.B = countRuns(awg, K, opts.runs, @() reuploadAndRun(pg, S, nRep));
    report('B  uploaded again before each run', out.part1.B, nRep);
    nDet = a.detectionPeriodsPerRepeat;
    timeout = 2 * S.duration * 1e-6 * nRep;
    spcm.setSPCMEnable(true);                       % as prepareInternal: enable and prepare once
    spcm.prepareExperimentCount(nDet * nRep, timeout, 1);
    out.part1.C = countRuns(awg, K, opts.runs, @() walkStyleRun(pg, spcm));
    report('C  digitizer started, pg.run, read, stopped', out.part1.C, nRep);
    spcm.setSPCMEnable(false);
    out.part1.expectedPerRun = nRep;
    fprintf('    The AWG now holds no experiment; the next run reloads.\n');

    %% Part 2: one ESR average under the profiler
    if opts.profile
        fprintf('\n--- part 2: one ESR average under the profiler (plays microwave)\n');
        a = esrCell();
        awg.resetCommandCount();
        profile('clear');
        profile('on');
        try
            a.run;
        catch err
            fprintf('    the run stopped: %s\n', err.message);
        end
        profile('off');
        p = profile('info');
        out.part2 = profileSummary(p, repo);
        if isprop(a, 'walkStats'); out.part2.walkStats = a.walkStats; end
        out.part2.awgCommands = awg.commandCount;
        st = out.part2.walkStats;
        fprintf('    walk: %d runs, %d retries, %d re-arms; %d AWG commands\n', ...
            st.runs, st.retries, st.rearms, out.part2.awgCommands);
        fprintf('    calls  time (s)  function (the hardware-side ones; all of this repo''s are saved)\n');
        T = out.part2.table;
        show = ~cellfun(@isempty, regexp(T.name, out.part2.printPattern, 'once'));
        for k = find(show)
            fprintf('    %5d  %8.3f  %s\n', T.calls(k), T.seconds(k), T.name{k});
        end
    end

    %% Save
    folder = fullfile(here, 'lab-probes');
    if ~exist(folder, 'dir'); mkdir(folder); end
    file = fullfile(folder, sprintf('labWalkProbe_%s_%s.mat', ...
        regexprep(out.env.branch, '\W', '-'), datestr(now, 'yyyymmdd_HHMMSS')));
    save(file, 'out');
    fprintf('\nSaved %s\n', file);
end

function a = esrCell()
    % The run script's zero-field ESR cell, one average, no tracking, no autosave
    P = setup7Paths();
    a = AWGExpESR;
    a.loadJsonParams('all', P.json);
    a.frequency = 2870 + (-100:1:100);
    a.repeats = 50;
    a.averages = 1;
    a.amplitude = -16;
    a.isTracking = 0;
    a.shouldAutosave = false;
end

function r = countRuns(awg, K, nRuns, runFcn)
    % Arm on step 1, then per run: run, wait for the AWG, read both outputs' steps.
    awg.Stop();
    awg.Run();
    pause(0.3);
    s0 = [step(awg, 1), step(awg, 2)];
    r = struct('start', s0, 'steps', nan(nRuns, 2), 'triggers', nan(nRuns, 2), 'err', {cell(nRuns, 1)});
    prev = s0;
    for k = 1:nRuns
        try
            runFcn();
        catch err
            r.err{k} = err.message;
        end
        pause(0.6);                                 % SCSTep? settles up to ~0.45 s after a trigger
        now2 = [step(awg, 1), step(awg, 2)];
        r.steps(k, :) = now2;
        r.triggers(k, :) = mod(now2 - prev, K);
        prev = now2;
    end
end

function s = step(awg, ch)
    s = awg.sequencerStep(ch);
end

function reuploadAndRun(pg, S, nRep)
    pg.setSequence(S);
    pg.repeats = nRep;
    pg.run;
end

function walkStyleRun(pg, spcm)
    % Experiment.getRawData, run by run
    spcm.startExperimentCount;
    pg.run;
    spcm.readFromExperiment;
    spcm.stopExperimentCount;
end

function report(label, r, expected)
    fprintf('    %s: started on steps %s\n', label, mat2str(r.start));
    for k = 1:size(r.triggers, 1)
        msg = '';
        if ~isempty(r.err{k}); msg = ['  ERROR: ' r.err{k}]; end
        flag = '';
        if any(r.triggers(k, :) ~= expected); flag = '   <-- not one per repeat'; end
        fprintf('       run %d: triggers out1 %g, out2 %g (expected %d)%s%s\n', ...
            k, r.triggers(k, 1), r.triggers(k, 2), expected, flag, msg);
    end
end

function S = profileSummary(p, repo)
    % Every function of this repo that ran (saved), and the pattern of the ones to print
    ft = p.FunctionTable;
    inRepo = startsWith({ft.FileName}, repo, 'IgnoreCase', true);
    ft = ft(inRepo);
    [names, order] = sort({ft.FunctionName});
    ft = ft(order);
    S.table = struct('name', {names}, 'calls', [ft.NumCalls], 'seconds', [ft.TotalTime]);
    S.printPattern = ['PulseStreamer|PulseGenerator|PSSequence|convert_PPH|^P[>.]|^PH[>.]|' ...
        'Switch|LaserGate|LaserSource|Aom|NiDaq|Daq|Digitizer|PhotoDiode|TektronixAWG|' ...
        'SignalGenerator|FrequencyGenerator|getRawData|prepareInternal|prepareExperimentCounter|' ...
        'wrapUpInternal|setFGparams|validateCellInput|checkWalkPosition|performWalk|' ...
        'EventSender|EventListener|Helmholtz|Tracker|SaveLoad'];
end

function env = environment(repo)
    env.repo = repo;
    [~, b] = system(sprintf('git -C "%s" rev-parse --abbrev-ref HEAD', repo));
    [~, c] = system(sprintf('git -C "%s" rev-parse --short HEAD', repo));
    env.branch = strtrim(b);
    env.commit = strtrim(c);
    env.matlab = version;
    env.whichPH = cellstr(which('PH', '-all'));
    env.whichP = cellstr(which('P', '-all'));
end

function awg = findAwg()
    awg = getObjByName('TektronixAWG-SN-NA');
    if isempty(awg)
        fgs = FrequencyGenerator.getFG();
        for k = 1:numel(fgs)
            if contains(fgs{k}.name, 'TektronixAWG') || contains(fgs{k}.name, 'AWGdummy')
                awg = fgs{k};
                break
            end
        end
    end
end
