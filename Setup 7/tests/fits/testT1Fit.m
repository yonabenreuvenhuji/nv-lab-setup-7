function ok = testT1Fit()
%TESTT1FIT Offline grader for t1FitRobust. No hardware, about a minute.
%
%   testT1Fit
%
% Every check injects a known T1, stretch exponent and contrast into synthetic data built from
% the physics (written out here, not taken from the fitter) and asks whether it comes back.
%
% The physics (t1FitRobust's header): after polarisation into ms = 0 and a dark wait, both
% projections relax to the same mixture. |0> (no pulse) falls by 2/3 of the contrast, |1> (pi
% pulse) rises by 1/3; |0> - |1> = C*D(tau) decays to zero. On the lab setup both traces also
% fall together (about 1.5% over 6 ms, the NV charge state in the dark), which is common-mode
% and cancels in the difference.
%
% The checks that matter most:
%   t3   a common drift of both traces must not move T1 (it did with the old "flat |0> control"
%        model, which also called the brighter, more-varying |0> trace |1>);
%   t4   the error bar on a short sweep: with the plateau of |0> - |1> fixed at zero by physics,
%        it should track the real scatter even below 2 T1 of reach;
%   t11  lab-shaped data (both traces falling, |0> above |1>): the traces are told apart from the
%        brightness at short tau and T1 comes back.

    fprintf('\n=== testT1Fit ===\n');
    ok = true;
    ok = ok & t1_recoversSingleExponential();
    ok = ok & t2_recoversStretch();
    ok = ok & t3_commonDriftCancels();
    ok = ok & t4_shortSweepIsHonest();
    ok = ok & t5_secondComponent();
    ok = ok & t6_survivesOutliers();
    ok = ok & t7_errorsAreHonest();
    ok = ok & t8_ratesAndArea();
    ok = ok & t9_refusesJunk();
    ok = ok & t10_readsAnExperiment();
    ok = ok & t11_labShapedData();
    fprintf('\n');
    if ok
        fprintf('ALL TESTS PASS -- the numbers t1FitRobust prints mean what they say.\n\n');
    else
        fprintf('*** FAILURES ABOVE -- do not quote a T1 until they are fixed ***\n\n');
    end
end

% ======================================================================
% SYNTHETIC DATA
% ======================================================================

function [t, Y, E, T] = makeT1(varargin)
% Rows: |0> then |1> (or the pi half alone with 'two', false).
%   p0 (ms = 0 population):  |0>: 1/3 + 2/3 D     |1>: 1/3 - 1/3 D
%   fluorescence:            base * (1 - C*(1 - p0)) * (1 - drift*(1 - exp(-t/tDrift)))
    P = struct('T1', 2500, 'p', 1, 'nPts', 20, 'tMin', 20, 'tMax', 9000, ...
               'contrast', 0.03, 'base', 1.0, 'noise', 4e-4, 'seed', 1, ...
               'drift', 0, 'tDrift', 3000, 'two', true, 'Tfast', [], 'weight', 0.4, 'swap', false);
    for i = 1:2:numel(varargin); P.(varargin{i}) = varargin{i+1}; end

    t = unique(round(logspace(log10(P.tMin), log10(P.tMax), P.nPts)));
    n = numel(t);
    if isempty(P.Tfast)
        D = exp(-(t/P.T1).^P.p);
    else
        D = P.weight*exp(-t/P.Tfast) + (1-P.weight)*exp(-t/P.T1);
    end
    common = 1 - P.drift*(1 - exp(-t/P.tDrift));
    y0 = P.base * (1 - P.contrast*(1 - (1/3 + 2/3*D))) .* common + P.noise*lcgNormal(n, 7*P.seed + 1);
    y1 = P.base * (1 - P.contrast*(1 - (1/3 - 1/3*D))) .* common + P.noise*lcgNormal(n, 7*P.seed + 2);
    if P.two
        if P.swap; Y = [y1; y0]; else; Y = [y0; y1]; end
        E = P.noise*ones(2, n);
    else
        Y = y1; E = P.noise*ones(1, n);
    end
    T = P; T.t = t; T.D = D;
    % What t1FitRobust calls the contrast: |0> - |1> at tau = 0 over the traces' long-tau level
    T.contrastSeen = P.contrast / (1 - 2/3*P.contrast);
end

function r = lcgNormal(n, seed)
% Written-out LCG plus Box-Muller, so a failure is reproducible anywhere.
    m = 2^31 - 1;
    x = mod(1103515245*(seed + 12345) + 12345, m);
    u = zeros(1, 2*n);
    for i = 1:2*n
        x = mod(1103515245*x + 12345, m);
        u(i) = (x + 0.5)/m;
    end
    r = sqrt(-2*log(u(1:n))) .* cos(2*pi*u(n+1:2*n));
end

function o = fitQuiet(t, Y, E, varargin)
    op = struct('plotIt', false, 'verbose', false, 't', t, 'y', Y, 'e', E);
    for i = 1:2:numel(varargin); op.(varargin{i}) = varargin{i+1}; end
    o = t1FitRobust(op);
end

% ======================================================================

function ok = t1_recoversSingleExponential()
    [t, Y, E, T] = makeT1('T1', 2500, 'p', 1, 'seed', 7);
    o = fitQuiet(t, Y, E);
    dT = abs(o.T1 - T.T1)/max(o.T1Err, eps);
    dC = abs(o.contrast - T.contrastSeen)/max(o.contrastErr, eps);
    ok = o.ok && o.joint && dT < 3 && dC < 3 && ~o.doubleUsed;
    report(ok, sprintf('t1  T1 = %.0f +/- %.0f vs %.0f us (%.1f sigma), contrast %.3f%% vs %.3f%% (%.1f sigma)', ...
                       o.T1, o.T1Err, T.T1, dT, 100*o.contrast, 100*T.contrastSeen, dC));
end

function ok = t2_recoversStretch()
    ok = true;
    for pTrue = [0.5 1 1.5]
        [t, Y, E] = makeT1('T1', 2500, 'p', pTrue, 'nPts', 24, 'tMax', 20000, 'seed', 10+round(10*pTrue));
        o = fitQuiet(t, Y, E);
        d = abs(o.p - pTrue)/max(o.pErr, eps);
        good = o.ok && d < 3;
        ok = ok & good;
        report(good, sprintf('t2  p = %.1f recovered as %.3f +/- %.3f (%.1f sigma)   "%s"', ...
                             pTrue, o.p, o.pErr, d, o.pMeaning));
    end
end

function ok = t3_commonDriftCancels()
%T3 Both traces falling together (charge state, laser) must not move T1, and is reported.
    [t, Y, E, T] = makeT1('seed', 31);
    clean = fitQuiet(t, Y, E);
    ok = true;
    for d = [0.015 0.05]
        [t, Y, E] = makeT1('drift', d, 'seed', 31);
        o = fitQuiet(t, Y, E);
        moved = abs(o.T1 - clean.T1) / max(clean.T1Err, eps);
        % The drift multiplies the difference too, so it cannot cancel exactly: allow its own size.
        good = o.ok && abs(o.T1 - T.T1) / T.T1 < max(3*o.T1Err/T.T1, 1.5*d) && o.commonChange > d/2;
        ok = ok & good;
        report(good, sprintf(['t3  %.1f%% common drift: T1 %.0f us (clean %.0f, moved %.1f sigma), ' ...
                              'reported common change %.2f%% of which spin %.2f%%'], ...
                             100*d, o.T1, clean.T1, moved, 100*o.commonChange, 100*o.commonFromSpin));
    end
    % One trace only: nothing can cancel, and the fit says so
    [t, Y, E] = makeT1('two', false, 'drift', 0.015, 'seed', 35);
    o = fitQuiet(t, Y, E);
    good = o.ok && ~o.joint && ~isfinite(o.commonChange);
    ok = ok & good;
    report(good, sprintf('t3  one trace with 1.5%% drift: fitted alone (T1 %.0f vs %.0f), common mode reported as not separated', ...
                         o.T1, T.T1));
end

function ok = t4_shortSweepIsHonest()
%T4 Does the error bar know how uncertain T1 is when the sweep stops early? Scatter of T1 over
% ten noise realisations against the median quoted error, at 0.8 and 3.6 T1 of reach.
    rows = {{2000, 0.8}, {9000, 3.6}};
    ratios = zeros(1, 2); bias = zeros(1, 2);
    for i = 1:2
        Ts = []; Es = [];
        for sd = 1:10
            [t, Y, E] = makeT1('T1', 2500, 'p', 1, 'tMax', rows{i}{1}, 'nPts', 18, 'seed', 40+sd);
            o = fitQuiet(t, Y, E);
            Ts(end+1) = o.T1; Es(end+1) = o.T1Err;                    %#ok<AGROW>
        end
        ratios(i) = std(Ts) / max(median(Es), eps);
        bias(i) = median(Ts) / 2500 - 1;
        fprintf('      reach %.1f T1: median T1 %6.0f (%+.0f%%), quoted err %5.0f, scatter %6.0f, ratio %.2f\n', ...
                rows{i}{2}, median(Ts), 100*bias(i), median(Es), std(Ts), ratios(i));
    end
    ok = all(ratios < 2) && all(abs(bias) < 0.1);
    report(ok, sprintf('t4  error bar against the real scatter: %.2fx at 0.8 T1, %.2fx at 3.6 T1 (want < 2)', ...
                       ratios(1), ratios(2)));
end

function ok = t5_secondComponent()
%T5 Accepted when it is there, refused when it is not.
    ok = true;
    for sd = [21 23 25]
        [t, Y, E] = makeT1('T1', 2500, 'p', 1, 'nPts', 24, 'tMax', 20000, 'seed', sd);
        o = fitQuiet(t, Y, E, 'model', 'auto');
        good = o.ok && ~o.doubleUsed && ~isempty(o.doubleTest.failed);
        ok = ok & good;
        report(good, sprintf('t5  seed %d single exponential: second component refused (dSSR %.1f)', ...
                             sd, o.doubleTest.dSSR));
    end
    [t, Y, E, T] = makeT1('T1', 4000, 'Tfast', 300, 'weight', 0.4, 'nPts', 26, ...
                          'tMax', 20000, 'contrast', 0.04, 'noise', 2e-4, 'seed', 19);
    a = fitQuiet(t, Y, E);
    b = fitQuiet(t, Y, E, 'model', 'auto');
    dF = abs(b.T1fast - T.Tfast)/max(T.Tfast, eps);
    dS = abs(b.T1slow - T.T1)/max(T.T1, eps);
    good = b.doubleUsed && dF < 0.3 && dS < 0.3 && b.chi2Reduced < a.chi2Reduced;
    ok = ok & good;
    report(good, sprintf(['t5  genuine two components accepted: %.0f and %.0f us vs %.0f and %.0f, ' ...
                          'w = %.2f vs %.2f, chi2 %.2f against the stretched fit''s %.2f'], ...
                         b.T1fast, b.T1slow, T.Tfast, T.T1, b.weight, T.weight, ...
                         b.chi2Reduced, a.chi2Reduced));
end

function ok = t6_survivesOutliers()
% Points where the pi half read like the no-pulse half (the pulse missed): |0> - |1> = 0 there.
    [t, Y, E] = makeT1('seed', 61);
    clean = fitQuiet(t, Y, E);
    bad = [3 6];
    Yd = Y;
    Yd(2, bad) = Yd(1, bad);
    o  = fitQuiet(t, Yd, E);
    nr = fitQuiet(t, Yd, E, 'robust', false);
    moved   = abs(o.T1  - clean.T1)/max(clean.T1Err, eps);
    movedNR = abs(nr.T1 - clean.T1)/max(clean.T1Err, eps);
    found = all(ismember(bad, o.downIdx));
    ok = o.ok && found && moved < 2 && movedNR > moved;
    report(ok, sprintf(['t6  2 points without the pulse: found %d of 2, T1 moved %.2f sigma with robust on ' ...
                        'and %.2f sigma with it off'], numel(intersect(bad, o.downIdx)), moved, movedNR));
end

function ok = t7_errorsAreHonest()
% The scatter of T1 over many noise realisations against the quoted error bar.
    N = 14; v = zeros(1, N); s = zeros(1, N);
    for i = 1:N
        [t, Y, E] = makeT1('seed', 200+i);
        o = fitQuiet(t, Y, E);
        v(i) = o.T1; s(i) = o.T1Err;
    end
    ratio = std(v)/max(median(s), eps);
    ok = ratio > 0.4 && ratio < 2.5;
    report(ok, sprintf('t7  scatter of T1 over %d seeds is %.0f us against a quoted %.0f -- ratio %.2f (want 0.4 to 2.5)', ...
                       N, std(v), median(s), ratio));
end

function ok = t8_ratesAndArea()
    [t, Y, E] = makeT1('T1', 2500, 'p', 0.6, 'nPts', 24, 'tMax', 20000, 'seed', 81);
    o = fitQuiet(t, Y, E);
    dRate = abs(o.ratePerUs - 1/o.T1) / max(1/o.T1, eps);
    dArea = abs(o.coherenceArea - o.T1*gamma(1 + 1/o.p)) / max(o.coherenceArea, eps);
    % A spread of rates (p < 1) has a long tail: the area exceeds T1.
    ok = dRate < 1e-9 && dArea < 1e-9 && o.coherenceArea > o.T1;
    report(ok, sprintf('t8  rate = 1/T1 exactly, area = T1*gamma(1+1/p) exactly, and at p = %.2f the area (%.0f) exceeds T1 (%.0f)', ...
                       o.p, o.coherenceArea, o.T1));
end

function ok = t9_refusesJunk()
    ok = true;
    ok = ok & mustFail(@() t1FitRobust(struct('nonsense', 1)), 'an unknown option');
    ok = ok & mustFail(@() t1FitRobust(42), 'a non-struct argument');
    ok = ok & mustFail(@() t1FitRobust(struct('model', 'quadruple')), 'an unknown model name');

    o = t1FitRobust(struct('plotIt', false, 'verbose', false));
    good = ~o.ok && ~isempty(o.why);
    ok = ok & good;
    report(good, sprintf('t9  empty input refused: "%s"', o.why));

    o = t1FitRobust(struct('t', 1:4, 'y', [1 1 1 1], 'plotIt', false, 'verbose', false));
    good = ~o.ok && ~isempty(o.why);
    ok = ok & good;
    report(good, sprintf('t9  four points refused: "%s"', o.why));

    [t, Y, E] = makeT1('seed', 91);
    o = fitQuiet(t, Y, E, 'pFixed', 1);
    good = o.ok && abs(o.p - 1) < 1e-9 && ~isfinite(o.pErr) && ~o.pFitted;
    ok = ok & good;
    report(good, sprintf('t9  pFixed = 1 held exactly, no error bar invented: "%s"', o.pMeaning));
end

function ok = t10_readsAnExperiment()
%T10 From an AWGExpT1-shaped object: the same T1 whichever field |0> arrives in.
    [t, Y, E, T] = makeT1('T1', 2500, 'seed', 95);
    Exp = struct();
    Exp.tau = t; Exp.repeats = 500; Exp.currIter = 3; Exp.signal = [];
    Exp.mCurrentXAxisParam = struct('value', t);
    Exp.mwGateOpenUs = 4900.1; Exp.mwGateMode = 'tau';
    Exp.signalParam  = struct('value', Y(1,:), 'sterr', E(1,:));   % |0>, as AWGExpT1 files it
    Exp.signalParam2 = struct('value', Y(2,:), 'sterr', E(2,:));   % |1>
    a = t1FitRobust(struct('exp', Exp, 'plotIt', false, 'verbose', false));

    Swap = Exp;
    Swap.signalParam  = struct('value', Y(2,:), 'sterr', E(2,:));
    Swap.signalParam2 = struct('value', Y(1,:), 'sterr', E(1,:));
    b = t1FitRobust(struct('exp', Swap, 'plotIt', false, 'verbose', false));

    same = abs(a.T1 - b.T1) < 1e-6*max(a.T1, 1);
    dT = abs(a.T1 - T.T1)/max(a.T1Err, eps);
    ok = a.ok && b.ok && same && dT < 3 && isfinite(a.gateOpenUs) && ...
         a.pull.flipped == false && b.pull.flipped == true && a.pull.confident;
    report(ok, sprintf(['t10 read from an experiment: T1 = %.0f +/- %.0f vs %.0f (%.1f sigma), and ' ...
                        'the SAME T1 with the fields swapped (%.0f), flipped %d then %d'], ...
                       a.T1, a.T1Err, T.T1, dT, b.T1, a.pull.flipped, b.pull.flipped));
end

function ok = t11_labShapedData()
%T11 The 2026-11-29 lab run's shape: 12 log-spaced taus to 6 ms, |0> 0.9% above |1> at 100 us,
% both falling about 1.5% together, T1 of a few ms. The old fit called the brighter trace |1>
% (it varies more) and found no decay.
    [t, Y, E, T] = makeT1('T1', 5500, 'p', 1, 'contrast', 0.0091, 'base', 0.9945/(1 - 0.0091*(1 - 1/3 - 2/3*exp(-100/5500))), ...
                          'drift', 0.016, 'tDrift', 3000, 'noise', 1.5e-4, 'tMin', 100, 'tMax', 6000, ...
                          'nPts', 12, 'seed', 111);
    Exp = struct('tau', t, 'repeats', 3000, 'currIter', 6, 'signal', [], ...
                 'mCurrentXAxisParam', struct('value', t), 'mwGateOpenUs', 6000.1, 'mwGateMode', 'tau');
    Exp.signalParam  = struct('value', Y(1,:), 'sterr', E(1,:));
    Exp.signalParam2 = struct('value', Y(2,:), 'sterr', E(2,:));
    o = t1FitRobust(struct('exp', Exp, 'plotIt', false, 'verbose', false));
    dT = abs(o.T1 - T.T1)/max(o.T1Err, eps);
    ok = o.ok && o.measured && ~o.pull.flipped && o.pull.confident && dT < 3;
    report(ok, sprintf(['t11 lab-shaped run: |0> told apart (flipped %d, confident %d), T1 = %.0f +/- %.0f vs %.0f us ' ...
                        '(%.1f sigma), contrast %.2f%%, common change %.2f%%'], o.pull.flipped, o.pull.confident, ...
                       o.T1, o.T1Err, T.T1, dT, 100*o.contrast, 100*o.commonChange));
end

% ======================================================================

function ok = mustFail(fn, what)
    ok = false;
    try
        fn();
    catch
        ok = true;
    end
    report(ok, sprintf('t9  %s raises rather than guessing', what));
end

function report(ok, what)
    if ok
        fprintf('  PASS  %s\n', what);
    else
        fprintf('  FAIL  %s\n', what);
    end
end
