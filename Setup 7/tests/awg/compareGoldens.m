function report = compareGoldens(names)
%COMPAREGOLDENS Run every golden configuration on the current code and compare with the golden.
%
%   matlab -batch "cd('<repo>/Setup 7/tests/awg'); compareGoldens"
%   compareGoldens({'rabi_fine', 'echo_xy8'})
%
% Uses the rebuilt dummy AWG (awgTestSetup) and whatever experiment classes are in the
% working tree. Intended changes (awgIntendedChanges) are applied to the golden first, so a
% remaining difference is a regression. Each is listed in Setup 7/md/AWG_REBUILD.md. Needs a fresh MATLAB.

    env = awgTestSetup();
    here = fileparts(mfilename('fullpath'));
    cfgs = awgGoldenConfigs();
    if nargin >= 1 && ~isempty(names)
        cfgs = cfgs(cellfun(@(c) any(strcmp(c.name, names)), cfgs));
    end
    report = struct('name', {}, 'ok', {}, 'diffs', {}, 'seconds', {});
    for k = 1:numel(cfgs)
        c = cfgs{k};
        t0 = tic;
        intended = awgIntendedChanges(c.name);
        try
            gfile = fullfile(here, 'golden', [c.name '.mat']);
            ref = load(gfile); ref = ref.golden;
            for j = 1:numel(intended)
                ref = intended(j).apply(ref);
            end
            rng(1);
            exp = awgRunConfig(c, env);
            rec = awgGoldenRecord(exp, env);
            d = awgCompareRecords(ref, rec);
        catch err
            d = {sprintf('ERROR: %s (%s:%d)', err.message, err.stack(1).name, err.stack(1).line)};
        end
        report(end+1) = struct('name', c.name, 'ok', isempty(d), 'diffs', {d}, 'seconds', toc(t0)); %#ok<AGROW>
        if isempty(d) && ~isempty(intended)
            fprintf('SAME  %-18s (%.1f s), with intended changes:\n', c.name, toc(t0));
            fprintf('        %s\n', intended.what);
        elseif isempty(d)
            fprintf('SAME  %-18s (%.1f s)\n', c.name, toc(t0));
        else
            fprintf('DIFF  %-18s (%.1f s)\n', c.name, toc(t0));
            fprintf('        %s\n', d{:});
        end
    end
    fprintf('\n%d of %d configurations match their golden.\n', sum([report.ok]), numel(report));
end
