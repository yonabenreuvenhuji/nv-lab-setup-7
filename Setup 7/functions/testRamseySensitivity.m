function ok = testRamseySensitivity()
%TESTRAMSEYSENSITIVITY Offline grader for ramseySensitivity. No hardware, a second or two.
%
%   testRamseySensitivity
%
% Synthetic AWGExpRamseyPhase runs with a KNOWN amplitude, phase and noise, built the way
% walkReduce leaves the photodiode data (the ratio in the signal row, the reference row
% constant): the slope, the noise and the sensitivity must come back.

    fprintf('\n=== testRamseySensitivity ===\n');
    rng(7);
    gamma = 0.028025;
    ok = true;

    % A sweep: amplitude 0.01, theta0 = 40 deg, white noise 2e-3 per average and point
    A = 0.01; th0 = 40; sigma = 2e-3;
    e = synth(0:15:345, A, th0, sigma, 40, 0);
    o = ramseySensitivity(struct('exp', e, 'quiet', true));
    o1 = o.obs(1);
    ok = check(ok, 'amplitude', abs(o1.A - A) < 3 * o1.Aerr && o1.Aerr < A / 20, ...
        sprintf('A = %.5f +- %.5f, true %.5f', o1.A, o1.Aerr, A));
    ok = check(ok, 'theta0', abs(mod(o1.theta0 - th0 + 180, 360) - 180) < 2, sprintf('%.2f deg', o1.theta0));
    tauEff = e.tau + 4 * e.halfPiTime / pi;
    ok = check(ok, 'dS/dB', abs(o1.dSdB / (2 * pi * gamma * tauEff * o1.A) - 1) < 1e-12, '');
    ok = check(ok, 'sigma', abs(o1.sigmaAcross / sigma - 1) < 0.1 && abs(o1.sigmaWithin / sigma - 1) < 1e-9, ...
        sprintf('across %.3g, within %.3g, true %.3g', o1.sigmaAcross, o1.sigmaWithin, sigma));
    etaTrue = sigma * sqrt(e.repeats * e.repeatUs * 1e-6) / (2 * pi * gamma * tauEff * A);
    ok = check(ok, 'eta', abs(o1.etaSeq / etaTrue - 1) < 0.15, sprintf('%.3g against %.3g uT/sqrt(Hz)', o1.etaSeq, etaTrue));
    ok = check(ok, '|0> - |1>', abs(o.obs(3).A / (2 * A) - 1) < 0.1, sprintf('A = %.4f, true %.4f', o.obs(3).A, 2 * A));
    ok = check(ok, 'park', all(abs(sort(o1.parkAt) - sort(mod(th0 + [90 -90], 360))) < 2), num2str(o1.parkAt));

    % A parked run: the slope from the sweep; white noise falls as 1/sqrt(k)
    p = synth(o1.parkAt, A, th0, sigma, 400, 0);
    q = ramseySensitivity(struct('exp', p, 'slope', o, 'quiet', true));
    v = q.obs(1).sigmaVsN;
    v = v(v(:, 1) <= 32, :);                            % >= 12 groups: a usable spread
    ok = check(ok, 'parked slope', q.obs(1).dSdB == o1.dSdB, '');
    ok = check(ok, 'white 1/sqrt(k)', all(abs(v(:, 2) ./ v(:, 3) - 1) < 0.4), mat2str(round(v(:, 2) ./ v(:, 3), 2)'));

    % The same with a slow drift: at long times it no longer falls
    d = synth(o1.parkAt, A, th0, sigma, 400, 3e-4);
    v = ramseySensitivity(struct('exp', d, 'slope', o, 'quiet', true)).obs(1).sigmaVsN;
    ok = check(ok, 'drift shows', v(end, 2) / v(end, 3) > 2, mat2str(round(v(:, 2) ./ v(:, 3), 2)'));

    % Two phases and no slope cannot work
    try
        ramseySensitivity(struct('exp', p, 'quiet', true));
        ok = check(ok, 'refuses', false, 'no error');
    catch
        ok = check(ok, 'refuses', true, '');
    end
    fprintf('testRamseySensitivity: %s\n', string(ok));
end

function e = synth(phases, A, th0, sigma, nAvg, drift)
    % rows: |1> signal, reference, |0> signal, reference; reference 0.05 V
    N = numel(phases);
    c = cosd(phases(:) - th0);
    walk = cumsum(drift * randn(1, nAvg));              % drift: a random walk over averages
    r1 = 1 + A * c + walk + sigma * randn(N, nAvg);
    r0 = 1 - A * c + walk + sigma * randn(N, nAvg);
    ref = 0.05;
    e = struct('phases', phases, 'currIter', nAvg, 'repeats', 1000, 'repeatUs', 26, ...
               'tau', 0.46, 'halfPiTime', 0.02, 'walkStats', struct('seconds', 1.5 * N));
    e.signal = ref * ones(4, N, nAvg);
    e.signal(1, :, :) = ref * reshape(r1, 1, N, nAvg);
    e.signal(3, :, :) = ref * reshape(r0, 1, N, nAvg);
    e.sterr = zeros(4, N, nAvg);
    e.sterr([1 3], :, :) = ref * sigma;
end

function ok = check(ok, name, pass, detail)
    tags = {'FAIL', 'PASS'};
    fprintf('%s  %-16s %s\n', tags{1 + pass}, name, detail);
    ok = ok && pass;
end
