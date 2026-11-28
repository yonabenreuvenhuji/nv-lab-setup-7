function captureGoldens(names)
%CAPTUREGOLDENS Record what the PRE-REBUILD AWG code uploads, as the reference for the rebuild.
%
%   matlab -batch "cd('<repo>/Setup 7/tests/awg'); captureGoldens"
%   captureGoldens({'rabi_fine'})          % only some configurations
%
% Runs each configuration of awgGoldenConfigs on dummy hardware with the pre-rebuild driver
% (legacy/FrequencyGeneratorTektronixAWGDummy.m, the cab337c driver on an in-memory
% instrument) and the experiment classes as they are in the working tree, and saves
% golden/<name>.mat (awgGoldenRecord). Meant to be run once, at cab337c, before the classes
% change. Needs a fresh MATLAB.

    env = awgTestSetup(struct('legacy', true));
    here = fileparts(mfilename('fullpath'));
    outDir = fullfile(here, 'golden');
    if ~exist(outDir, 'dir'); mkdir(outDir); end

    cfgs = awgGoldenConfigs();
    if nargin >= 1 && ~isempty(names)
        cfgs = cfgs(cellfun(@(c) any(strcmp(c.name, names)), cfgs));
    end
    for k = 1:numel(cfgs)
        c = cfgs{k};
        fprintf('\n=== %s (%s) ===\n', c.name, c.className);
        try
            rng(1);
            [exp, log] = awgRunConfig(c, env);
            golden = awgGoldenRecord(exp, env);
            golden.config = c;
            golden.source = 'cab337c (pre-rebuild driver and classes)';
            golden.log = log;
            save(fullfile(outDir, [c.name '.mat']), 'golden', '-v7');
            fprintf('saved: %d points, %d waveforms, %d sequences, AWG errors: %d\n', ...
                numel(golden.x), golden.awg.nWaveforms, golden.awg.nSequences, numel(golden.awg.errors));
        catch err
            fprintf(2, 'FAILED %s: %s\n', c.name, err.message);
            for s = 1:min(5, numel(err.stack))
                fprintf(2, '   at %s:%d\n', err.stack(s).name, err.stack(s).line);
            end
        end
    end
end
