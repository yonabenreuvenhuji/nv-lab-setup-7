%% ramseyTauScanAnalysis  --  the tau scan of 2 Dec 2026 from its autosaves (notes/sensitivity.md S4)
% For each sweep/parked pair: the slope and eta (ramseySensitivity), then the two park points of
% |0> - |1> split into what moves them OPPOSITELY (a phase: the line wanders against the MW) and
% what moves them TOGETHER (the light). dB is the line's wander in field units, against the last
% half of the run, signed as the sweep's phase shift: parkAt(1) = theta0(|1>) + 90 = theta0(diff) - 90,
% where a phase delta moves the difference by +A*delta. Which way the line itself moved is not calibrated.
addpath(fullfile(fileparts(mfilename('fullpath')), '..', '..', 'functions')); setup7AddPath(struct('quiet', true));
warning('off', 'all');                  % the saves hold VISA objects that do not load
d = 'C:/lab/Saves/Setup 7/_AutoSave/AWG Ramsey Phase_20261202_';
pairs = {'215318', '220630'; '222331', '222804'; '223409', '223820'; '224338', '224746'};
gamma = 0.028025;                       % MHz/uT
for k = 1:size(pairs, 1)
    m = load([d pairs{k, 1} '.mat']); e = m.myStruct.AWGRamseyPhase;
    m = load([d pairs{k, 2} '.mat']); p = m.myStruct.AWGRamseyPhase;
    o  = ramseySensitivity(struct('exp', e, 'quiet', true));
    o2 = ramseySensitivity(struct('exp', p, 'slope', o, 'quiet', true));
    tauEff = e.tau + 4 * e.halfPiTime / pi;
    a = o.obs(end); b = o2.obs(end);
    fprintf('\n== tau %.3f us (%s, %s): A %.3e, theta0 %.1f, dS/dB %.2e; eta seq %.3g, white %.3g\n', ...
        e.tau, pairs{k, :}, a.A, a.theta0, b.dSdB, b.etaSeq, b.etaSeqWhite);

    n = p.currIter;
    diffOf = @(x, n) squeeze(x.signal(3, :, 1:n) ./ x.signal(4, :, 1:n)) ...
                   - squeeze(x.signal(1, :, 1:n) ./ x.signal(2, :, 1:n));
    R = diffOf(p, n);
    s1 = R(1, :) - mean(R(1, :)); s2 = R(2, :) - mean(R(2, :));
    cc = corrcoef(s1, s2);
    opp = (s1 - s2) / 2; tog = (s1 + s2) / 2;
    dB = opp / b.dSdB; dB = dB - mean(dB(end-49:end));
    fprintf('   park points: corr %.2f; opposite %.2e, together %.2e (lag-1: %.2e, %.2e)\n', cc(1, 2), ...
        std(opp), std(tog), std(diff(opp)) / sqrt(2), std(diff(tog)) / sqrt(2));
    fprintf('   dB (uT), first 15 averages: %s\n', mat2str(round(dB(1:15), 1)));
    tSeq = p.repeats * p.repeatUs * 1e-6;
    for skip = [0 10 20]
        x = R(:, skip+1:end);
        sA = sqrt(mean(var(x, 0, 2)));
        sF = sqrt(mean((std(diff(x, 1, 2), 0, 2) / sqrt(2)).^2));
        fprintf('   skip %2d averages: eta %.3g, from lag-1 differences %.3g; line rms %.2f uT\n', ...
            skip, sA * sqrt(tSeq) / b.dSdB, sF * sqrt(tSeq) / b.dSdB, std(dB(skip+1:end)));
    end
    Rs = diffOf(e, e.currIter);
    th = deg2rad(e.phases(:)); c = [ones(size(th)) cos(th) sin(th)] \ Rs;
    t0 = unwrap(atan2(c(3, :), c(2, :)));
    fprintf('   sweep, theta0 per average as dB (uT): %s\n', ...
        mat2str(round(-(t0 - mean(t0(end-4:end))) / (2 * pi * gamma * tauEff), 1)));
end
