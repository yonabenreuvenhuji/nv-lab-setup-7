function [exp, log] = awgRunConfig(c, env)
%AWGRUNCONFIG Build an experiment from an awgGoldenConfigs entry and run it offline.
%
%   [exp, log] = awgRunConfig(cfg, env)    % env from awgTestSetup
%
% Same steps as a run-script cell: construct, loadJsonParams('all', json), apply the settings
% in order, run. log is everything the run printed.

    env.awg.Reset();                         % the instrument as at startup, for every configuration
    exp = feval(c.className);
    exp.loadJsonParams('all', env.json);
    s = c.settings;
    for k = 1:2:numel(s)
        exp.(s{k}) = s{k+1};
    end
    log = evalc('exp.run;');
end
