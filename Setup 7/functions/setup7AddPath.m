function added = setup7AddPath(opts)
%SETUP7ADDPATH Put every Setup 7 folder on the MATLAB path. Run once per session.
%
%   setup7AddPath                                  % add them, report what happened
%   setup7AddPath(struct('save', true))            % and make it permanent (savepath)
%   setup7AddPath(struct('check', true))           % report only, change nothing
%
% A calibration in `calibrations\level 3\` calls `esrFitRobust` in `functions\fits\`, and
% the experiment classes call `walkReduce` in `functions\signal\`, so folders have to be
% added rather than just cd'd into. What goes where (notes/code-layout.md C1):
%
%   functions\     the library: setup7AddPath, setup7Paths, setup7Session at the top,
%                  the rest by area (session, fits, signal, esr, sensitivity)
%   experiments\   run scripts         diagnostics\   hardware probes, by what they probe
%   analysis\      the scripts behind a note's numbers, one folder per notes topic
%   tests\         offline graders, one folder per area (tests\awg\ is the bench, off the path)
%   calibrations\  level 0 to 4
%
% Same derivation as setup7Paths: this file lives in Setup 7\functions\, so two levels up
% is the root and no drive letter is written down anywhere. setup7Session calls this, so a
% session always has every folder.
%
% ===================================================================
% WHY THIS ALSO CHECKS FOR SHADOWING
% ===================================================================
%
% Adding folders to the path is easy; the failure mode is that a name already exists
% somewhere else on it. MATLAB then silently runs whichever copy comes first, and the
% symptom is not an error -- it is an edit that appears to have no effect, or a fixed bug
% that comes back. Two live examples in this tree:
%
%   ratioAcrossAverages.m   was byte-identical in prod\Util\ and
%                           prod\Experiment\Experiments\
%   extractESRdata.m        differs from extractESRData.m only in one letter's case, and
%                           Windows does not distinguish them
%
% So after adding, this looks up every function Setup 7 owns and reports any that resolve
% to more than one file. A clean run prints nothing about shadowing.
%
% ===================================================================
% OPTIONS
% ===================================================================
%
%   save    call savepath so it survives restarting MATLAB (default false). Off by default
%           because savepath writes to a shared pathdef.m, which on a lab machine other
%           people also use.
%   check   report only, add nothing (default false)
%   quiet   suppress the folder list, keep the warnings (default false)

    if ~exist('opts', 'var'); opts = struct(); end
    opts = withDefaults(opts, struct('save', false, 'check', false, 'quiet', false), ...
                        'setup7AddPath');

    here = fileparts(mfilename('fullpath'));
    root = fileparts(here);
    if ~isfolder(fullfile(root, 'calibrations'))
        error(['setup7AddPath: no calibrations folder under\n    %s\n' ...
               'This file derives the Setup 7 root from its own location, so it has to ' ...
               'live in Setup 7\\functions\\. It is currently in\n    %s'], root, here);
    end

    wanted = setup7Folders(root);

    % Entries under Setup 7 that no longer exist (a folder that was moved or removed) are
    % dropped, so a saved path from before a move does not keep warning about them.
    p = strsplit(path, pathsep);
    stale = p(startsWith(lower(p), lower([root filesep])) & ~cellfun(@isfolder, p));
    for i = 1:numel(stale)
        if opts.check
            fprintf('  WOULD DROP %s (no longer exists)\n', shortName(stale{i}, root));
        else
            rmpath(stale{i});
            fprintf('  dropped  %s (no longer exists)\n', shortName(stale{i}, root));
        end
    end

    % 'calibrations\results' and 'tests\awg' are deliberately NOT on the path (see
    % setup7Folders). Missing folders are added in one call, in the listed order, so
    % functions\ comes first: if a name in it ever collides with a level folder, the library
    % copy wins. Nothing should collide, and the shadow check below says so.
    p = strsplit(path, pathsep);
    toAdd = {};
    for i = 1:numel(wanted)
        w = wanted{i};
        if any(strcmpi(p, w))
            if ~opts.quiet; fprintf('  already  %s\n', shortName(w, root)); end
        elseif opts.check
            fprintf('  WOULD ADD  %s\n', shortName(w, root));
        else
            toAdd{end+1} = w;                                               %#ok<AGROW>
            if ~opts.quiet; fprintf('  added    %s\n', shortName(w, root)); end
        end
    end
    if ~isempty(toAdd); addpath(toAdd{:}); end
    added = toAdd;

    if opts.save && ~opts.check && ~isempty(added)
        try
            savepath;
            fprintf('  path saved (savepath). It will survive restarting MATLAB.\n');
        catch err
            fprintf(['  savepath FAILED (%s). The folders are on the path for THIS session\n' ...
                     '  only. That usually means pathdef.m is read-only or shared.\n'], ...
                    err.message);
        end
    end

    checkShadows(root);
end

% ======================================================================

function checkShadows(root)
% Every function name Setup 7 owns, looked up to see whether more than one file answers.
    names = {};
    folders = setup7Folders(root);
    for i = 1:numel(folders)
        d = dir(fullfile(folders{i}, '*.m'));
        for k = 1:numel(d)
            [~, n] = fileparts(d(k).name);
            names{end+1} = n;                                               %#ok<AGROW>
        end
    end

    % which(...,'-all') is MATLAB only -- Octave implements which but not the flag, and
    % returns just the first hit, which would make this report "no shadowing" without having
    % looked. Detected and said out loud rather than passing silently.
    canCheck = true;
    try
        w = which('setup7Paths', '-all');
        canCheck = iscell(w);
    catch
        canCheck = false;
    end
    if ~canCheck
        fprintf(['\nShadow check SKIPPED: this MATLAB/Octave does not support ' ...
                 'which(...,''-all''),\nso duplicate function names cannot be detected here.\n']);
        return
    end

    shadowed = {};
    for i = 1:numel(names)
        try
            w = which(names{i}, '-all');
        catch
            continue
        end
        if ~iscell(w); w = {w}; end
        % Drop MATLAB's own "method of class" and "built-in" entries -- those are not file
        % shadows, and reporting them would bury the ones that are.
        w = w(cellfun(@(s) ischar(s) && endsWith(lower(s), '.m'), w));
        if numel(w) > 1
            shadowed{end+1} = struct('name', names{i}, 'where', {w});       %#ok<AGROW>
        end
    end

    if isempty(shadowed)
        fprintf('\nNo shadowing: every Setup 7 function name resolves to exactly one file.\n');
        return
    end

    fprintf(['\n*** %d SETUP 7 NAME(S) RESOLVE TO MORE THAN ONE FILE. MATLAB runs whichever\n' ...
             'comes first on the path, so an edit to the other copy has no effect and a\n' ...
             'fixed bug can come back. Delete or rename all but one of each.\n'], ...
            numel(shadowed));
    for i = 1:numel(shadowed)
        fprintf('\n  %s\n', shadowed{i}.name);
        for k = 1:numel(shadowed{i}.where)
            marker = '   ';
            if k == 1; marker = ' ->'; end     % the one that actually runs
            fprintf('  %s %s\n', marker, shadowed{i}.where{k});
        end
    end
end

function folders = setup7Folders(root)
% Every Setup 7 folder that belongs on the path, library first. functions\, diagnostics\,
% analysis\ and tests\ contribute each of their subfolders, found here rather than listed,
% so a new subfolder needs no edit. tests\awg\ is left out: it is the golden bench, run from
% its own folder, and its legacy\ shadows the dummy AWG driver and `range`.
    folders = [{fullfile(root, 'functions')}, subfolders(fullfile(root, 'functions')), ...
               {fullfile(root, 'experiments')}, ...
               subfolders(fullfile(root, 'diagnostics')), ...
               subfolders(fullfile(root, 'analysis')), ...
               setdiff(subfolders(fullfile(root, 'tests')), {fullfile(root, 'tests', 'awg')}, 'stable'), ...
               {fullfile(root, 'calibrations')}];
    for lev = 0:4
        folders{end+1} = fullfile(root, 'calibrations', sprintf('level %d', lev)); %#ok<AGROW>
    end
    folders = folders(cellfun(@isfolder, folders));
end

function c = subfolders(p)
% The immediate subfolders of p, by name; none of MATLAB's special folders (private, class
% and namespace folders), which addpath refuses or which must not be added directly.
    c = {};
    if ~isfolder(p); return; end
    d = dir(p);
    d = d([d.isdir] & ~startsWith({d.name}, {'.', '+', '@'}) & ~strcmpi({d.name}, 'private'));
    c = sort(fullfile(p, {d.name}));
end

function s = shortName(full, root)
    s = strrep(full, root, '<Setup 7>');
end

function o = withDefaults(o, d, who)
    if isempty(o); o = struct(); end
    if ~isstruct(o); error('%s: options must be a struct.', who); end
    known = fieldnames(d); given = fieldnames(o);
    bad = given(~ismember(given, known));
    if ~isempty(bad)
        error('%s: unknown option "%s". Valid: %s.', who, bad{1}, strjoin(known', ', '));
    end
    for i = 1:numel(known)
        if ~isfield(o, known{i}) || isempty(o.(known{i}))
            o.(known{i}) = d.(known{i});
        end
    end
end
