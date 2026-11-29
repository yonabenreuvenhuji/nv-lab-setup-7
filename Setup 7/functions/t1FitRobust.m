function out = t1FitRobust(args)
%T1FITROBUST Robust NV T1 fit: the |0> - |1> difference, a stretched exponential decaying to
%zero, with the exponent fitted and a second component only if the data pays for it.
%
%   out = t1FitRobust(struct('exp', t))
%   out = t1FitRobust(struct('exp', t, 'model', 'double'))
%   out = t1FitRobust(struct('t', tau, 'y', Y, 'e', E))        % Y is 2xN: |0> then |1>
%   out = t1FitRobust(struct('t', tau, 'y', y, 'e', e))        % one trace
%
% One struct in, one struct out, as ramseyFitRobust, rabiFitRobust, esrFitRobust and
% echoFitRobust; out.ok says whether to believe it. No toolboxes. The figure comes from fitStyle.
%
% ===================================================================
% THE PHYSICS, AND THE MODEL
% ===================================================================
%
% AWGExpT1 measures two projections after the laser has polarised the NVs into ms = 0 and a
% dark wait tau: |0> (no pulse) and |1> (a pi pulse first, into ms = -1). In the dark both relax
% toward the same thermal mixture of the three states. With p0(tau) the population of ms = 0 and
% D(tau) the relaxation (D(0) = 1, D(inf) = 0):
%
%       |0>:  p0 = 1/3 + 2/3 D        the brighter trace, FALLING by 2/3 of the contrast
%       |1>:  p0 = 1/3 - 1/3 D        the dimmer trace, RISING by 1/3 of it
%
% so neither trace is flat, and their difference is exactly
%
%       |0> - |1>  =  C * D(tau)      decaying to ZERO
%
% with C the optical contrast between ms = 0 and ms = +-1. That difference is what is fitted:
%   - its plateau is zero by physics and is not a free parameter, which removes the plateau-
%     amplitude-T1 ridge that makes a free-plateau fit of a short sweep unreliable;
%   - anything common to both halves cancels in it: the NV charge state changing in the dark,
%     laser power, tracking. On this setup both traces fall together by about 1.5% over 6 ms.
% The mean of the two traces is fitted separately (its own stretched exponential), only to draw
% the traces and to report how much they move together (out.commonChange) and how much of that
% spin relaxation alone explains (C/6 of the decay, out.commonFromSpin).
%
% With one trace only (doubleMeasurement off, or useProjection 'one' / 'zero') nothing can be
% cancelled: that trace is fitted with its own plateau, and the report says so.
%
%       D(t) = exp(-(t/T1)^p)                                   'stretched'  (default)
%       D(t) = w*exp(-t/T1fast) + (1-w)*exp(-t/T1slow)          'double'
%
% p is fitted, bounds 0.3 to 3: p = 1 is one rate; p < 1 a distribution of rates (p = 0.5 the
% classic spin-bath signature); p > 1 is hard to arrange for a T1 and wants explaining.
% Rates add (1/T1 = sum of the channels' rates), so out.ratePerUs is the number to compare
% between runs and the one t1GateTest's leak rate adds to. When p moves between runs, compare
% out.coherenceArea = T1*gamma(1+1/p) rather than T1.
%
% THE SECOND COMPONENT (model 'auto') must beat the stretched fit on all of: the weighted SSR
% drops by more than 9; the two constants differ by more than 2x; the fast weight is more than
% 3 sigma from 0 and from 1. On a short noisy sweep a stretched p < 1 and two exponentials are
% nearly the same curve, so being refused is the normal outcome.
%
% ROBUSTNESS. Tukey bisquare re-weighting (IRLS, 4.685 sigma, up to three passes) on the fitted
% trace; the report names the down-weighted taus.
%
% ===================================================================
% OPTIONS  (defaults in brackets)
% ===================================================================
%
%   exp []                  an AWGExpT1, or
%   t, y, e []              vectors; y may be 2xN (|0>, |1>) or 1xN
%   model ['stretched']     'stretched' | 'double' | 'auto'
%   pFixed []               fix the stretch exponent (1 for a plain exponential)
%   useProjection ['both']  'both' (fit |0> - |1>) | 'one' (|1> alone) | 'zero' (|0> alone)
%   robust [true]           Tukey bisquare re-weighting
%   tMin [], tMax []        window in tau
%   nGridT1 [30]            T1 grid points
%   avgOutlierMad [4]       MAD cut on whole averages, applied ONCE
%   plotIt [true], verbose [true], showResid [false], logX [true], yLabel ['']
%
% ===================================================================
% OUT
% ===================================================================
%
%   ok, why, measured       did it work; is there a decay at all
%   T1, T1Err               microseconds
%   ratePerUs, rateErr      1/T1
%   p, pErr, pMeaning       stretch exponent and what it implies
%   coherenceArea           T1*gamma(1+1/p)
%   contrast, contrastErr   C over the traces' level (two traces), or |a|/plateau (one)
%   joint                   true when |0> - |1> was fitted
%   common                  the mean's fit (P, plateau, amp), two traces only
%   commonChange            how much the mean falls over the sweep, fraction of its level
%   commonFromSpin          the part of that spin relaxation explains (C/6 of the decay)
%   doubleUsed, T1fast, T1slow, weight, doubleTest
%   spanOverT1, plateauSigma, decayErrorBars
%   residAutocorr, chi2Reduced, r2, r2Ceiling, r2Kept, r2CeilingKept   (of the fitted trace)
%   t, y, e, model, resid   per projection (rows |0>, |1>)
%   fit                     the fitted trace: y, e, model, resid
%   nDown, downIdx, downT, traces, labels, gateOpenUs, coeffError [T1Err, contrastErr, pErr]

    DEFAULTS = struct('exp', [], 't', [], 'y', [], 'e', [], ...
        'model', 'stretched', 'pFixed', [], 'useProjection', 'both', 'robust', true, ...
        'tMin', [], 'tMax', [], 'nGridT1', 30, 'avgOutlierMad', 4, ...
        'plotIt', true, 'verbose', true, 'showResid', false, 'logX', true, 'yLabel', '');

    if ~exist('args', 'var') || isempty(args); args = struct(); end
    if ~isstruct(args)
        error(['t1FitRobust takes ONE struct: t1FitRobust(struct(''exp'', t)) or ' ...
               't1FitRobust(struct(''t'', tau, ''y'', y, ''e'', e)).']);
    end
    opts = withDefaults(args, DEFAULTS, 't1FitRobust');
    if ~ismember(lower(opts.model), {'stretched', 'double', 'auto'})
        error('t1FitRobust: model must be ''stretched'', ''double'' or ''auto'', not ''%s''.', opts.model);
    end
    opts.model = lower(opts.model);

    out = struct('ok', false, 'why', '', 'opts', opts);
    Exp = opts.exp; fromVectors = isempty(Exp);
    gateOpenUs = NaN; pullInfo = [];

    if fromVectors
        if isempty(opts.t) || isempty(opts.y)
            out.why = 'nothing to fit: give exp, or t and y.';
            fprintf('\nt1FitRobust FAILED: %s\n', out.why); return
        end
        t = opts.t; Y = opts.y; E = opts.e;
    else
        try
            [t, Y, E, pullInfo] = pullT1(Exp, opts);
            gateOpenUs = pullInfo.gateOpenUs;
        catch err
            describeExp(Exp);
            rethrow(err);
        end
    end

    t = t(:)';
    if isvector(Y); Y = Y(:)'; end
    if isvector(E); E = E(:)'; end
    if size(Y, 2) ~= numel(t)
        if size(Y, 1) == numel(t); Y = Y.'; E = E.'; else
            out.why = sprintf('%d taus against a %dx%d signal', numel(t), size(Y,1), size(Y,2));
            fprintf('\nt1FitRobust FAILED: %s\n', out.why); return
        end
    end
    if isempty(E) || all(~isfinite(E(:))); E = ones(size(Y)); end
    if ~isequal(size(E), size(Y)); E = repmat(median(E(isfinite(E) & E>0)), size(Y)); end

    [Y, E, labels] = pickProjections(Y, E, opts.useProjection);

    tMin = opts.tMin; if isempty(tMin); tMin = 0; end
    tMax = opts.tMax; if isempty(tMax); tMax = Inf; end
    keep = isfinite(t) & t >= tMin & t <= tMax & all(isfinite(Y), 1);
    nDrop = sum(~keep);
    t = t(keep); Y = Y(:, keep); E = E(:, keep);
    n = numel(t); nT = size(Y, 1);
    if n < 6
        out.why = sprintf(['only %d usable points. A T1 needs enough to separate a decay from a ' ...
                           'plateau -- 12 or more, reaching past the decay.'], n);
        fprintf('\nt1FitRobust FAILED: %s\n', out.why); return
    end
    E(~isfinite(E) | E <= 0) = median(E(isfinite(E) & E > 0));
    span = max(t) - min(t);

    % ================================================================
    % THE FITTED TRACE: |0> - |1> (plateau zero), or the one trace given
    % ================================================================
    joint = nT == 2;
    if joint
        Yf = Y(1,:) - Y(2,:);
        Ef = sqrt(E(1,:).^2 + E(2,:).^2);
        zeroPlateau = '0';
    else
        Yf = Y; Ef = E; zeroPlateau = '';
    end
    kindS = ['stretched' zeroPlateau];
    kindD = ['double' zeroPlateau];

    fitP = isempty(opts.pFixed); pFix = opts.pFixed;
    w0 = 1 ./ Ef.^2;

    S = fitStretched(t, Yf, w0, span, opts, fitP, pFix, kindS);
    P = S.P; kind = kindS;
    test = struct('tried', false, 'dSSR', NaN, 'threshold', 9, 'ratio', NaN, ...
                  'wSigma', NaN, 'failed', '', 'accepted', false);

    % ---- the second component, on PLAIN weights ---------------------------
    % Before any robust re-weighting: Tukey weights derived from one of two competing models
    % delete the points that distinguish them.
    if ~strcmp(opts.model, 'stretched')
        test.tried = true;
        [~, ~, ssrS] = chiOf(P, t, Yf, w0, kindS);
        Dbl = fitDouble(t, Yf, w0, span, P, kindD);
        if isempty(Dbl)
            test.failed = 'no two-component fit converged on this span';
        else
            [~, linD, ssrD] = chiOf(Dbl.P, t, Yf, w0, kindD);
            test.dSSR = ssrS - ssrD;
            test.ratio = max(Dbl.P(1), Dbl.P(2)) / max(min(Dbl.P(1), Dbl.P(2)), eps);
            [errD, ~] = paramErrors(Dbl.P, linD, t, Yf, w0, kindD, true, 1);
            test.wSigma = min(abs(Dbl.P(3)), abs(1 - Dbl.P(3))) / max(errD.w, eps);
            fails = {};
            if ~(test.dSSR > test.threshold)
                if test.dSSR <= 0
                    fails{end+1} = sprintf('the two-component fit is WORSE (SSR up by %.1f)', -test.dSSR);
                else
                    fails{end+1} = sprintf('SSR dropped by only %.1f, under the %.0f needed for one extra parameter', ...
                                           test.dSSR, test.threshold);
                end
            end
            if ~(test.ratio > 2)
                fails{end+1} = sprintf(['the two time constants differ by only %.2fx (needs 2) -- ' ...
                                        'that is one component and a fitting artefact'], test.ratio);
            end
            if ~(test.wSigma > 3)
                fails{end+1} = sprintf(['the weight is %.1f sigma from a bound (needs 3) -- one of ' ...
                                        'the two components is not there'], test.wSigma);
            end
            if isempty(fails) || strcmp(opts.model, 'double')
                P = Dbl.P; kind = kindD; test.accepted = true;
                if ~isempty(fails)
                    test.failed = ['FORCED by model = ''double'' despite: ' strjoin(fails, '; ')];
                end
            else
                test.failed = strjoin(fails, '; ');
            end
        end
    end

    % ---- robust re-weighting, iterated, on the model that was chosen -------
    % Up to three passes: the first pass's weights come from the fit the outlier distorted, so
    % they flag too many points; after one refit the residuals are honest.
    w = w0; nDown = 0; downIdx = [];
    if opts.robust
        for pass = 1:3
            [~, lin] = chiOf(P, t, Yf, w, kind);
            R = (Yf - modelOf(P, t, lin, kind)) ./ Ef;
            s = 1.4826 * median(abs(R(:) - median(R(:))));
            if ~(s > 0); break; end
            u = R / (4.685 * s);
            bw = (abs(u) < 1) .* (1 - u.^2).^2;
            newIdx = find(any(bw < 0.25, 1));       % |residual| > 3.31 sigma: named and ringed
            w = w0 .* max(bw, 1e-3);
            if startsWith(kind, 'stretched')
                S = fitStretched(t, Yf, w, span, opts, fitP, pFix, kind);
                P = S.P;
            else
                P = nelderMead(@(Q) chiOf(Q, t, Yf, w, kind), P, boundsFor(kind, span, fitP, pFix));
            end
            converged = isequal(newIdx, downIdx);
            downIdx = newIdx; nDown = numel(downIdx);
            if converged; break; end
        end
    end

    [chi2, lin] = chiOf(P, t, Yf, w, kind);
    Mf = modelOf(P, t, lin, kind);
    residF = Yf - Mf;

    % ================================================================
    % PARAMETERS
    % ================================================================
    o = struct();
    o.kind = kind; o.doubleUsed = startsWith(kind, 'double'); o.doubleTest = test;
    o.joint = joint; o.fitLin = lin;
    o.T1fast = NaN; o.T1slow = NaN; o.weight = NaN;
    if o.doubleUsed
        Tf = min(P(1), P(2)); Ts = max(P(1), P(2));
        wf = P(3); if P(1) > P(2); wf = 1 - P(3); end
        o.T1fast = Tf; o.T1slow = Ts; o.weight = wf;
        % The amplitude-weighted mean lifetime: the integral of D, the one number that
        % reproduces the total area.
        o.T1 = wf*Tf + (1-wf)*Ts;
        o.p = 1;
    else
        o.T1 = P(1); o.p = P(2);
    end

    [err, cov] = paramErrors(P, lin, t, Yf, w, kind, fitP, chi2);
    B = boundsFor(kind, span, fitP, pFix);
    o.T1Err = pickErr(err.T1, profileError(1, P, t, Yf, w, kind, B), 20*span);
    o.pErr  = NaN;
    if ~o.doubleUsed && fitP
        o.pErr = pickErr(err.p, profileError(2, P, t, Yf, w, kind, B), 3);
    end
    o.cov = cov;

    % ---- the two traces: their mean, and each one ----------------------------
    o.common = []; o.commonChange = NaN; o.commonFromSpin = NaN;
    if joint
        m = (Y(1,:) + Y(2,:)) / 2;
        wm = 4 ./ Ef.^2;
        Sm = fitStretched(t, m, wm, span, opts, true, [], 'stretched');
        [~, linM] = chiOf(Sm.P, t, m, wm, 'stretched');
        o.common = struct('P', Sm.P, 'plateau', linM(1), 'amp', linM(2));
        level = linM(1);
        mFit = commonAt(o.common, t);
        M = [mFit + Mf/2; mFit - Mf/2];
        o.contrast = lin(1) / max(abs(level), eps);
        o.contrastErr = err.amp / max(abs(level), eps);
        [~, iFirst] = min(t); [~, iLast] = max(t);
        o.commonChange = (mFit(iFirst) - mFit(iLast)) / max(abs(level), eps);
        o.commonFromSpin = (Mf(iFirst) - Mf(iLast)) / 6 / max(abs(level), eps);
    else
        M = Mf;
        o.contrast = abs(lin(2)) / max(abs(lin(1)), eps);
        o.contrastErr = err.contrast;
    end

    % RATES add when relaxation channels combine.
    o.ratePerUs = 1/max(o.T1, eps);
    o.rateErr   = o.T1Err / max(o.T1^2, eps);
    o.coherenceArea = o.T1 * gamma(1 + 1/max(o.p, 0.05));
    o.pMeaning = pMeaningOf(o.p, o.pErr, fitP, o.doubleUsed);

    % ---- did the sweep reach the plateau ---------------------------------
    o.spanOverT1 = span / max(o.T1, eps);
    % The last quarter of the POINTS (a log sweep puts one or two in the last quarter of the
    % range). Two traces: does |0> - |1> sit at zero there, as both relax to one mixture?
    nLate = max(3, ceil(n/4));
    late = false(1, n); late(max(1, n-nLate+1):n) = true;
    o.plateauSigma = NaN;
    if sum(late) >= 3
        r1 = residF(late); e1 = Ef(late);
        wv = 1./e1.^2;
        mu = sum(wv.*r1)/sum(wv);
        o.plateauSigma = mu / max(sqrt(1/sum(wv)), eps);
    end
    o.decayErrorBars = (max(Mf) - min(Mf)) / max(median(Ef), eps);

    % ---- quality of the fitted trace ---------------------------------------
    o.chi2Reduced = chi2;
    o.r2 = 1 - sum(residF.^2)/max(sum((Yf - mean(Yf)).^2), eps);
    o.r2Ceiling = 1 - sum(Ef.^2)/max(sum((Yf - mean(Yf)).^2), eps);
    o.r2Kept = o.r2; o.r2CeilingKept = o.r2Ceiling;
    if nDown > 0
        k = true(1, n); k(downIdx) = false;
        o.r2Kept = 1 - sum(residF(k).^2)/max(sum((Yf(k) - mean(Yf(k))).^2), eps);
        o.r2CeilingKept = 1 - sum(Ef(k).^2)/max(sum((Yf(k) - mean(Yf(k))).^2), eps);
    end
    o.residAutocorr = lag1(residF ./ max(Ef, eps));

    % IS THERE A MEASUREMENT AT ALL: the decay clears the noise, T1 has an error bar, and the
    % contrast is separable from zero. When not, the report and the figure lead with that.
    o.measured = o.decayErrorBars >= 5 && isfinite(o.T1Err) && ...
                 isfinite(o.contrastErr) && o.contrastErr < 0.5*abs(o.contrast);
    o.errorBarsExceedSpread = o.r2Ceiling < 0;

    o.t = t; o.y = Y; o.e = E; o.model = M; o.resid = Y - M;
    o.fit = struct('y', Yf, 'e', Ef, 'model', Mf, 'resid', residF);
    o.weights = w; o.nDown = nDown; o.downIdx = downIdx; o.downT = t(downIdx);
    o.labels = labels;
    o.traces = nT; o.spanUs = span; o.tMin = tMin; o.tMax = tMax; o.nDropped = nDrop;
    o.gateOpenUs = gateOpenUs;
    o.pFitted = fitP && ~o.doubleUsed;
    o.ok = true; o.why = '';
    o.coeffError = [o.T1Err, o.contrastErr, o.pErr];

    out = o; out.opts = opts;
    if ~isempty(pullInfo); out.pull = pullInfo; end

    % For the experiment window (ExpFit): the curves the figure draws (one row per
    % projection) and the figure's title, so the window shows the same fit as this figure.
    oc = out; oc.opts.exp = [];
    out.curveAt = @(tt) t1CurveAt(oc, tt);
    try; out.titleLines = titleLines(out); catch; out.titleLines = {}; end

    if opts.verbose; report(out); end
    if opts.plotIt;  drawIt(out); end
end

function M = t1CurveAt(o, tt)
% The fitted curves at any tau, one row per projection: with two traces |0> = mean + d/2 and
% |1> = mean - d/2, d the fitted |0> - |1>.
    tt = reshape(tt, 1, []);
    d = modelOf(paramVec(o), tt, o.fitLin, o.kind);
    if o.joint
        m = commonAt(o.common, tt);
        M = [m + d/2; m - d/2];
    else
        M = d;
    end
end

function m = commonAt(c, tt)
    m = c.plateau + c.amp * decayOf(c.P, tt, 'stretched');
end

% ======================================================================
% MODEL
% ======================================================================
% kind: 'stretched' or 'double'; a trailing '0' fixes the plateau at zero (the |0> - |1> fit).

function D = decayOf(P, t, kind)
    tt = max(t, 0);
    if startsWith(kind, 'double')
        Ta = max(P(1), eps); Tb = max(P(2), eps); wf = min(max(P(3), 0), 1);
        D = wf*exp(-tt/Ta) + (1-wf)*exp(-tt/Tb);
    else
        D = exp(-(tt/max(P(1), eps)).^max(P(2), 0.05));
    end
end

function X = designAt(P, t, kind)
% [1, D], or [D] with the plateau fixed at zero. The linear parameters are solved exactly at
% every step of the search.
    D = decayOf(P, t, kind);
    if endsWith(kind, '0')
        X = D(:);
    else
        X = [ones(numel(t),1), D(:)];
    end
end

function [chi2, lin, ssr] = chiOf(P, t, Y, w, kind)
    X = designAt(P, t, kind);
    nT = size(Y, 1);
    lin = zeros(nT, size(X, 2)); s = 0; ndof = 0;
    for i = 1:nT
        wi = w(i,:)';
        [th, nUsed] = wls(X, Y(i,:)', wi);
        lin(i,:) = th';
        r = Y(i,:)' - X*th;
        s = s + sum(wi .* r.^2);
        ndof = ndof + numel(t) - nUsed;
    end
    chi2 = s / max(ndof, 1);
    ssr = s;
end

function M = modelOf(P, t, lin, kind)
    X = designAt(P, t, kind);
    M = zeros(size(lin,1), numel(t));
    for i = 1:size(lin,1)
        M(i,:) = (X * lin(i,:)')';
    end
end

function r = lag1(R)
    r = 0; num = 0; den = 0;
    for i = 1:size(R,1)
        v = R(i,:) - mean(R(i,:));
        if numel(v) < 3; continue; end
        num = num + sum(v(1:end-1).*v(2:end));
        den = den + sum(v.^2);
    end
    if den > 0; r = num/den; end
end

function s = pMeaningOf(p, pErr, fitP, isDouble)
    if isDouble
        s = 'not applicable: a two-component fit was used instead'; return
    end
    if ~fitP
        s = 'held fixed -- an assumption, not a measurement'; return
    end
    if p < 0.35;  s = 'ON ITS LOWER BOUND -- a very wide spread of rates, or the model is wrong'; return; end
    if p > 2.95;  s = 'ON ITS UPPER BOUND -- hard to arrange for a T1; check the pi pulse and the sweep'; return; end
    if ~isfinite(pErr) || pErr <= 0
        s = 'no usable error bar, so it is not distinguishable from anything'; return
    end
    if abs(p - 1) < 2*pErr
        s = 'consistent with 1: a single relaxation rate, the clean case';
    elseif p < 1
        s = sprintf('%.1f sigma BELOW 1: a distribution of rates, not one rate', (1-p)/pErr);
    else
        s = sprintf('%.1f sigma ABOVE 1: slower than exponential early, which for a T1 wants explaining', (p-1)/pErr);
    end
end

% ======================================================================
% SEARCH
% ======================================================================

function S = fitStretched(t, Y, w, span, opts, fitP, pFix, kind)
% Grid then polish over (T1, p). The T1 grid is log spaced across two and a half decades around
% the span: T1 is a scale.
    T1Grid = logspace(log10(0.03*span), log10(10*span), max(opts.nGridT1, 10));
    if fitP; pGrid = [0.4 0.6 0.8 1 1.3 1.7 2.2]; else; pGrid = pFix; end
    best = struct('chi2', Inf, 'P', [T1Grid(1), pGrid(1)]);
    for ip = 1:numel(pGrid)
        for it = 1:numel(T1Grid)
            c = chiOf([T1Grid(it), pGrid(ip)], t, Y, w, kind);
            if c < best.chi2; best.chi2 = c; best.P = [T1Grid(it), pGrid(ip)]; end
        end
    end
    B = boundsFor(kind, span, fitP, pFix);
    S = struct('P', nelderMead(@(Q) chiOf(Q, t, Y, w, kind), best.P, B), 'grid', best);
end

function D = fitDouble(t, Y, w, span, P0, kind) %#ok<INUSL>
% Two time constants and a weight, seeded from a coarse grid over the pair (Ta < Tb) and three
% weights rather than from the stretched fit: starting both constants at the stretched T1 is
% where Nelder-Mead collapses them onto each other.
    D = [];
    g = logspace(log10(0.03*span), log10(10*span), 12);
    wGrid = [0.25 0.5 0.75];
    best = struct('chi2', Inf, 'P', []);
    for ia = 1:numel(g)
        for ib = ia+1:numel(g)
            for iw = 1:numel(wGrid)
                Q = [g(ia), g(ib), wGrid(iw)];
                c = chiOf(Q, t, Y, w, kind);
                if c < best.chi2; best.chi2 = c; best.P = Q; end
            end
        end
    end
    if isempty(best.P); return; end
    B = boundsFor(kind, span, true, []);
    D = struct('P', nelderMead(@(Q) chiOf(Q, t, Y, w, kind), best.P, B), 'grid', best);
end

function B = boundsFor(kind, span, fitP, pFix)
    if startsWith(kind, 'double')
        B = [0.01*span, 20*span; 0.01*span, 20*span; 0.01, 0.99];
    else
        B = [0.01*span, 20*span; 0.3, 3];
        if ~fitP
            if ~exist('pFix', 'var') || isempty(pFix); pFix = 1; end
            B(2,:) = [pFix pFix];
        end
    end
end

function [th, nUsed] = wls(X, y, wi)
%WLS Weighted least squares that survives a degenerate column.
%
% The degeneracy here is specific and common: when T1 wanders far past the sweep, exp(-(t/T1)^p)
% is 1 to working precision at every point, so the decay column becomes a copy of the constant
% column. The normal equations are then singular in that direction and the solve returns an
% enormous amplitude with an equally enormous opposite plateau -- a fit with several hundred per
% cent contrast that reproduces the data perfectly and means nothing. On a T1 that is not an edge
% case, it is what happens whenever the sweep stops early.
    sc = sqrt(sum((X.^2) .* wi, 1));
    keep = sc > 1e-9 * max(sc);
    th = zeros(size(X,2), 1);
    nUsed = sum(keep);
    if nUsed == 0; return; end
    Xk = X(:, keep);
    M = Xk' * (Xk .* wi);
    b = Xk' * (y .* wi);
    if rcond(M) < 1e-14; return; end
    th(keep) = M \ b;
end

function P = nelderMead(fun, P0, B)
% Written out rather than calling fminsearch, so this file behaves identically in Octave, where
% it is parse-checked, and so there is no question about which toolbox anything came from.
    n = numel(P0);
    P0 = clip(P0, B);
    S = repmat(P0, n+1, 1);
    for i = 1:n
        step = 0.08*max(abs(P0(i)), 0.05*(B(i,2) - B(i,1)));
        S(i+1,i) = clipOne(P0(i) + step, B(i,:));
    end
    F = zeros(n+1,1);
    for i = 1:n+1; F(i) = fun(S(i,:)); end
    for iter = 1:500
        [F, ord] = sort(F); S = S(ord,:);
        if abs(F(end) - F(1)) <= 1e-10*(abs(F(1)) + 1e-12); break; end
        m = mean(S(1:n,:), 1);
        xr = clip(m + (m - S(end,:)), B); fr = fun(xr);
        if fr < F(1)
            xe = clip(m + 2*(m - S(end,:)), B); fe = fun(xe);
            if fe < fr; S(end,:) = xe; F(end) = fe; else; S(end,:) = xr; F(end) = fr; end
        elseif fr < F(n)
            S(end,:) = xr; F(end) = fr;
        else
            xc = clip(m + 0.5*(S(end,:) - m), B); fc = fun(xc);
            if fc < F(end)
                S(end,:) = xc; F(end) = fc;
            else
                for i = 2:n+1
                    S(i,:) = clip(S(1,:) + 0.5*(S(i,:) - S(1,:)), B);
                    F(i) = fun(S(i,:));
                end
            end
        end
    end
    [~, k] = min(F);
    P = S(k,:);
end

function x = clip(x, B)
    for i = 1:numel(x); x(i) = clipOne(x(i), B(i,:)); end
end

function v = clipOne(v, b)
    v = min(max(v, b(1)), b(2));
end

% ======================================================================
% ERRORS
% ======================================================================

function [err, C] = paramErrors(P, lin, t, Y, w, kind, fitP, chi2)
% Numerical Jacobian over the nonlinear parameters AND the linear ones, then C = inv(J'WJ),
% Birge scaled where the reduced chi2 exceeds 1. The linear block has to be in: T1 trades
% against the amplitude (and the plateau, when it is free), and an error bar over the nonlinear
% parameters alone comes out too small.
    err = struct('T1', NaN, 'p', NaN, 'w', NaN, 'contrast', NaN, 'amp', NaN);
    C = [];
    nT = size(Y,1); nP = numel(P); nLin = size(lin, 2);
    theta = [P(:); reshape(lin', [], 1)];
    nTot = numel(theta);
    f = @(th) flatModel(th, nP, nT, nLin, t, kind);
    y0 = f(theta);
    J = zeros(numel(y0), nTot);
    for k = 1:nTot
        h = 1e-6*max(abs(theta(k)), 1e-6);
        tp = theta; tp(k) = tp(k) + h;
        J(:,k) = (f(tp) - y0)/h;
    end
    wv = reshape(w', [], 1);
    sc = sqrt(sum((J.^2) .* wv, 1));
    good = sc > 1e-9*max(sc);
    % A FIXED p is not a free direction; leaving it in would hand its variance to T1.
    if startsWith(kind, 'stretched') && ~fitP && nP >= 2; good(2) = false; end
    s = nan(nTot, 1);
    if any(good)
        Jk = J(:, good);
        Mk = Jk' * (Jk .* wv);
        if rcond(Mk) > 1e-14
            Ck = inv(Mk) * max(chi2, 1);
            C = nan(nTot); C(good, good) = Ck;
            s(good) = sqrt(abs(diag(Ck)));
        end
    end
    if startsWith(kind, 'double')
        % The reported T1 is the amplitude-weighted mean w*Ta + (1-w)*Tb: propagate through it.
        if ~isempty(C)
            g = zeros(1, nTot);
            g(1) = P(3); g(2) = 1 - P(3); g(3) = P(1) - P(2);
            Cg = C; Cg(~isfinite(Cg)) = 0;
            err.T1 = sqrt(abs(g * Cg * g'));
        end
        err.w = s(3);
    else
        err.T1 = s(1);
        if fitP; err.p = s(2); end
    end
    i0 = nP + nLin*(nT-1);                  % the last trace's linear block
    err.amp = s(i0 + nLin);
    if nLin == 2
        % contrast = |a|/|c0|
        c0 = lin(nT,1); a = lin(nT,2);
        if abs(c0) > 0 && ~isempty(C)
            g = zeros(1, nTot);
            g(i0+1) = -abs(a)*sign(c0)/c0^2;
            g(i0+2) =  sign(a)/abs(c0);
            Cg = C; Cg(~isfinite(Cg)) = 0;
            err.contrast = sqrt(abs(g * Cg * g'));
        end
    end
end

function v = flatModel(theta, nP, nT, nLin, t, kind)
    P = theta(1:nP)';
    lin = reshape(theta(nP+1:end), nLin, nT)';
    M = modelOf(P, t, lin, kind);
    v = reshape(M', [], 1);
end

function e = pickErr(jac, prof, range)
    cand = [];
    if isfinite(jac)  && jac  > 0 && jac  < 0.5*range; cand(end+1) = jac;  end
    if isfinite(prof) && prof > 0 && prof < 0.5*range; cand(end+1) = prof; end
    if isempty(cand); e = NaN; else; e = max(cand); end
end

function e = profileError(k, P, t, Y, w, kind, B)
%PROFILEERROR 1-sigma from scanning one parameter: where the weighted SSR rises by 1.
%
% EXPAND TO BRACKET, THEN BISECT. The obvious implementation -- step out on a geometric ladder
% and return the first rung past the crossing -- is wrong in one direction only, which is the
% dangerous kind: the answer can only be too big. echoFitRobust shipped with that version and it
% returned the same 0.9431 us for every seed and for one projection and two, because the first
% rung was already past the crossing and the "error bar" was simply 2% of the box width. The true
% scatter was 0.2559. A constant error bar does not shrink with more averages and does not shrink
% when a second trace is added, which destroys the two things it is used for.
%
% ramseyFitRobust, rabiFitRobust and esrFitRobust still carry the ladder version.
    e = NaN;
    if k > numel(P); return; end
    if B(k,1) == B(k,2); return; end
    [~, ~, ssr0] = chiOf(P, t, Y, w, kind);
    if ~isfinite(ssr0); return; end
    lo = B(k,1); hi = B(k,2); p0 = P(k);
    for side = [1 -1]
        if side > 0; reach = hi - p0; else; reach = p0 - lo; end
        if ~(reach > 0); continue; end
        step = max(1e-4*max(abs(p0), eps), 1e-7*(hi - lo));
        below = 0; above = NaN;
        for it = 1:90
            d = min(step, reach);
            Q = P; Q(k) = p0 + side*d;
            [~, ~, ssr] = chiOf(Q, t, Y, w, kind);
            if ssr - ssr0 >= 1; above = d; break; end
            below = d;
            if d >= reach; break; end
            step = step*1.6;
        end
        if ~isfinite(above); continue; end
        a = below; b = above;
        for it = 1:50
            mid = 0.5*(a+b);
            Q = P; Q(k) = p0 + side*mid;
            [~, ~, ssr] = chiOf(Q, t, Y, w, kind);
            if ssr - ssr0 >= 1; b = mid; else; a = mid; end
            if (b - a) <= 1e-4*max(b, eps); break; end
        end
        v = 0.5*(a+b);
        if v > 0
            if isnan(e); e = v; else; e = max(e, v); end
        end
    end
end

% ======================================================================
% DATA
% ======================================================================

function [t, Y, E, info] = pullT1(Exp, opts) %#ok<INUSD>
%PULLT1 tau and both traces out of an AWGExpT1, in a fixed order: |0> first, |1> second.
%
% The order is decided by t1Contrast from the data (|0> is brighter at short tau), so data saved
% with the halves or the labels the other way round fit the same.
%
% Not extract1Ddata: its successive cuts across averages (5, 3, then 1 sigma) discard good data
% and shrink every error bar downstream.
    info = struct('nAvg', NaN, 'repeats', NaN, 'usedScatter', false, 'flipped', false, ...
                  'gateOpenUs', NaN, 'mwGateMode', '', 'confident', false, 'why', '');

    t = tryGet(Exp, 'tau', []);
    ax = tryGet(Exp, 'mCurrentXAxisParam', []);
    if ~isempty(ax)
        v = tryGet(ax, 'value', []);
        if ~isempty(v); t = v; end
    end
    if isempty(t); error('t1FitRobust: the experiment has no tau axis.'); end
    t = t(:)';

    info.repeats = tryGet(Exp, 'repeats', NaN);
    info.nAvg    = tryGet(Exp, 'currIter', tryGet(Exp, 'averages', NaN));
    info.gateOpenUs = tryGet(Exp, 'mwGateOpenUs', NaN);
    info.mwGateMode = tryGet(Exp, 'mwGateMode', '');

    [y1, e1] = paramData(Exp, 'signalParam');
    [y2, e2] = paramData(Exp, 'signalParam2');
    if isempty(y1); error('t1FitRobust: signalParam is empty -- did the run finish?'); end

    if isempty(y2) || numel(y2) ~= numel(y1)
        % One trace: doubleMeasurement off, where AWGExpT1 runs the pi half alone (|1>).
        Y = y1; E = e1;
    else
        c = t1Contrast(struct('value', y1, 'sterr', e1, 'value2', y2, 'sterr2', e2, 'tau', t));
        info.flipped = c.flipped; info.confident = c.confident; info.why = c.why;
        if c.flipped
            Y = [y2; y1]; E = [e2; e1];       % |0> first, |1> second
        else
            Y = [y1; y2]; E = [e1; e2];
        end
        if ~c.confident
            fprintf('t1FitRobust: %s\n', c.why);
        end
    end

    % Widen the error bars to the scatter across averages where that is bigger: photon
    % statistics within an average and drift between them are different questions, and on this
    % setup the second is routinely the bigger.
    S = tryGet(Exp, 'signal', []);
    nIter = tryGet(Exp, 'currIter', NaN);
    if ~isempty(S) && ndims(S) == 3 && isfinite(nIter) && nIter >= 3
        try
            for row = 1:size(Y,1)
                src = row; if info.flipped; src = 3 - row; end
                dS = 2*src - 1; dR = 2*src;
                if size(S,1) >= dR
                    r = squeeze(S(dS,:,1:nIter)) ./ max(squeeze(S(dR,:,1:nIter)), eps);
                    sc = std(r, 0, 2)' / sqrt(nIter);
                    bigger = sc > E(row,:);
                    if any(bigger)
                        E(row, bigger) = sc(bigger);
                        info.usedScatter = true;
                    end
                end
            end
        catch
        end
    end
end

function [v, s] = paramData(e, which)
    v = []; s = [];
    p = tryGet(e, which, []);
    if isempty(p); return; end
    v = tryGet(p, 'value', []); s = tryGet(p, 'sterr', []);
    v = v(:)'; s = s(:)';
end

function v = tryGet(o, name, dflt)
    v = dflt;
    try
        if isobject(o) || isstruct(o); v = o.(name); end
    catch
    end
    if isempty(v) && ~isempty(dflt); v = dflt; end
end

function [Y, E, labels] = pickProjections(Y, E, which)
% Rows arrive as |0> then |1>; a single row is the pi half, |1>.
    if size(Y,1) >= 2
        labels = {'|0\rangle', '|1\rangle'};
    else
        labels = {'|1\rangle'};
    end
    switch lower(which)
        case 'one'
            if size(Y,1) >= 2; Y = Y(2,:); E = E(2,:); end
            labels = {'|1\rangle'};
        case 'zero'
            if size(Y,1) >= 2; Y = Y(1,:); E = E(1,:); end
            labels = {'|0\rangle'};
        otherwise
    end
end

% ======================================================================
% REPORT
% ======================================================================

function report(o)
    fprintf('\n=== t1FitRobust ===\n');
    shape = eitherText(o.doubleUsed, 'two exponentials', 'stretched exponential');
    if o.joint
        fprintf('model: |0> - |1> = C x %s, decaying to zero (both relax to the same mixture)\n', shape);
    else
        fprintf('model: %s with its own plateau, %s alone\n', shape, strrep(o.labels{1}, '\rangle', '>'));
    end

    if ~o.measured
        fprintf('\n*** NO MEASURABLE DECAY IN THIS RUN. ***\n');
        fprintf(['    Read the reasons below and nothing else. T1, p, the rate and the area are\n' ...
                 '    printed because the fit produced them, not because they mean anything.\n']);
        why = {};
        if o.decayErrorBars < 5
            why{end+1} = sprintf('the fitted decay spans %.1f error bars (needs 5)', o.decayErrorBars);
        end
        if ~isfinite(o.T1Err)
            why{end+1} = 'T1 has no computable error bar';
        end
        if ~isfinite(o.contrastErr) || o.contrastErr >= 0.5*abs(o.contrast)
            why{end+1} = 'the contrast is not separable from zero';
        end
        for i = 1:numel(why); fprintf('      - %s\n', why{i}); end
        if o.errorBarsExceedSpread
            fprintf(['    AND THE ERROR BARS ARE BIGGER THAN THE WHOLE TRACE (noise ceiling on R^2\n' ...
                     '    %.3f): nothing can be fitted through that. Raise repeats or averages, or\n' ...
                     '    find the contrast first with a Rabi.\n'], o.r2Ceiling);
        end
    end

    fprintf('\n  T1          %10.1f +/- %.1f us\n', o.T1, o.T1Err);
    if ~isfinite(o.T1Err)
        fprintf(['              *** NO ERROR BAR: both the Jacobian and the profile scan came back wider\n' ...
                 '              than half the search range, a degenerate direction rather than an\n' ...
                 '              uncertainty. Usually the sweep stopped long before the decay.\n']);
    end
    fprintf('  rate        %10.4g +/- %.3g per us    RATES ADD: this is the number to compare,\n', ...
            o.ratePerUs, o.rateErr);
    fprintf('              and the one t1GateTest measures a gate leak in.\n');
    if o.doubleUsed
        fprintf('  components  %.1f us (weight %.2f) and %.1f us -- T1 above is the weighted mean\n', ...
                o.T1fast, o.weight, o.T1slow);
    else
        fprintf('  stretch p   %10.3f +/- %.3f   %s\n', o.p, o.pErr, o.pMeaning);
        fprintf('  area        %10.1f us        T1*gamma(1+1/p): compare THIS when p moves\n', o.coherenceArea);
    end
    if o.joint
        fprintf('  contrast    %10.3f +/- %.3f %%   |0> - |1> before relaxation, over the traces'' level\n', ...
                100*o.contrast, 100*o.contrastErr);
    else
        fprintf('  contrast    %10.3f +/- %.3f %%\n', 100*o.contrast, 100*o.contrastErr);
    end

    % ---- what moves both traces --------------------------------------------
    fprintf('\n  COMMON MODE\n');
    if o.joint
        fprintf('  both traces %+9.2f %%          how much their mean falls over the sweep\n', 100*o.commonChange);
        fprintf('  from spin   %+9.2f %%          of that, spin relaxation alone (C/6 of the decay)\n', 100*o.commonFromSpin);
        fprintf(['              The rest moves both halves alike (the NV charge state in the dark,\n' ...
                 '              laser, tracking) and cancels in |0> - |1>, which is what is fitted.\n']);
    else
        fprintf(['              NOT SEPARATED: one trace was fitted, so anything that moves both halves\n' ...
                 '              alike (charge state, laser) is in this T1. Fit both projections.\n']);
    end

    % ---- did the sweep reach the decay -------------------------------------
    fprintf('\n  REACH\n');
    fprintf('  span/T1     %10.2f            the sweep covers this many T1s\n', o.spanOverT1);
    if o.joint && o.spanOverT1 < 1
        fprintf(['              *** under 1. The plateau is fixed at zero, so T1 is still constrained, but\n' ...
                 '              most of the decay is extrapolated, and p with it. Extend tau to about\n' ...
                 '              %.0f us (3 T1), or fix p.\n'], 3*o.T1);
    elseif ~o.joint && o.spanOverT1 < 2
        fprintf(['              *** under 2. The plateau is an EXTRAPOLATION, so the baseline and the\n' ...
                 '              amplitude trade against T1 along a ridge and the error bar does not\n' ...
                 '              know it. Extend tau to at least %.0f us.\n'], 3*o.T1);
    end
    if isfinite(o.plateauSigma)
        if o.joint
            fprintf('  end         %+10.2f sigma      the last quarter of |0> - |1> from zero\n', o.plateauSigma);
            if abs(o.plateauSigma) > 3
                fprintf(['              *** |0> - |1> is not at zero at the end of the sweep: the decay has not\n' ...
                         '              finished (extend tau) or the shape is wrong (try model = ''auto'').\n']);
            end
        else
            fprintf('  plateau     %+10.2f sigma      how far the last quarter sits from the fitted plateau\n', ...
                    o.plateauSigma);
            if abs(o.plateauSigma) > 3
                fprintf('              *** the end of the sweep is not on the fitted plateau.\n');
            end
        end
    end
    fprintf('  decay span  %10.1f error bars\n', o.decayErrorBars);
    if o.decayErrorBars < 5
        fprintf('              *** barely above the noise. A T1 from this is a number with nothing under it.\n');
    end

    % ---- the second component --------------------------------------------
    if o.doubleTest.tried
        fprintf('\n  SECOND COMPONENT\n');
        if o.doubleUsed
            fprintf('  accepted: dSSR %.1f (needs %.0f), constants differ %.2fx, weight %.1f sigma from a bound\n', ...
                    o.doubleTest.dSSR, o.doubleTest.threshold, o.doubleTest.ratio, o.doubleTest.wSigma);
            if ~isempty(o.doubleTest.failed); fprintf('  NOTE: %s\n', o.doubleTest.failed); end
        else
            fprintf('  refused: %s\n', o.doubleTest.failed);
            fprintf(['              On a short noisy sweep a stretched p < 1 and two exponentials are\n' ...
                     '              nearly the same curve; being refused is the normal outcome. Read p.\n']);
        end
    end

    % ---- the gate dose ---------------------------------------------------
    if isfinite(o.gateOpenUs)
        fprintf('\n  GATE\n');
        fprintf('  the run was taken with the microwave switch open for %.1f us per repeat-half', o.gateOpenUs);
        if isfield(o, 'pull') && ~isempty(o.pull.mwGateMode)
            fprintf(' (mwGateMode = ''%s'')', o.pull.mwGateMode);
        end
        fprintf('.\n');
        if o.gateOpenUs > 100
            fprintf(['              Any leak through it ADDS to the rate above, and cannot be separated\n' ...
                     '              from it inside one run. If t1GateTest has not been run at this dose,\n' ...
                     '              the T1 quoted here is a lower bound on the true one.\n']);
        end
    end

    % ---- fit quality ------------------------------------------------------
    fprintf('\n  QUALITY%s\n', eitherText(o.joint, '  (of |0> - |1>)', ''));
    fprintf('  chi2 (red)  %10.2f\n', o.chi2Reduced);
    fprintf('  R^2         %10.4f   (noise ceiling %.4f)\n', o.r2, o.r2Ceiling);
    if o.nDown > 0
        fprintf('  R^2 kept    %10.4f   (ceiling %.4f)\n', o.r2Kept, o.r2CeilingKept);
    end
    fprintf('  resid acf   %+10.2f\n', o.residAutocorr);
    if abs(o.residAutocorr) > 0.4 && o.chi2Reduced > 0.05
        fprintf(['              *** STRUCTURED. The residual walks rather than scatters: more than one\n' ...
                 '              rate (try model = ''auto''), or a sweep that stopped before the decay.\n']);
    end
    if o.nDown > 0
        fprintf('\n  robust      %d point(s) down-weighted, at tau = %s us\n', o.nDown, numList(o.downT, '%.0f'));
    end
    fprintf('\n');
end

function s = numList(v, fmt)
    if isempty(v); s = '(none)'; return; end
    parts = cell(1, numel(v));
    for i = 1:numel(v); parts{i} = sprintf(fmt, v(i)); end
    s = strjoin(parts, ', ');
end

function s = eitherText(tf, a, b)
    if tf; s = a; else; s = b; end
end

% ======================================================================
% PLOT
% ======================================================================

function drawIt(o)
    S = fitStyle();
    nExtra = double(o.opts.showResid);
    fig = S.newFigure('T1', nExtra > 0);
    if nExtra == 0
        axM = S.axes(fig);
    else
        axM = S.axes(subplot(3,1,1:2));
    end

    % LOG x by default: a T1 sweep spans two or three decades.
    tdLo = min(o.t); if o.opts.logX; tdLo = max(min(o.t), 1e-3); end
    if o.opts.logX
        td = logspace(log10(tdLo), log10(max(o.t)), 1500);
    else
        td = linspace(min(o.t), max(o.t), 1500);
    end
    Md = t1CurveAt(o, td);

    % |1> takes the first colour and |0> the second, as in the Ramsey and Echo figures.
    cols = cell(1, o.traces);
    for i = 1:o.traces
        if strcmp(o.labels{i}, '|0\rangle'); cols{i} = S.col.s2; else; cols{i} = S.col.s1; end
    end

    H = []; L = {};
    for i = 1:o.traces
        H(end+1) = S.data(axM, o.t, o.y(i,:), o.e(i,:), cols{i}, '', true, o.downIdx); %#ok<AGROW>
        L{end+1} = o.labels{i};                                                        %#ok<AGROW>
    end
    for i = 1:o.traces
        h = S.model(axM, td, Md(i,:));
        if i == 1; H(end+1) = h; L{end+1} = 'fit'; end                                  %#ok<AGROW>
    end
    if o.joint
        % The mean of the two: what both traces relax around, and what moves them together.
        H(end+1) = S.envelope(axM, td, commonAt(o.common, td));
        L{end+1} = 'mean of the two';
    elseif isfinite(o.contrastErr) && o.contrastErr < 0.5*o.contrast
        H(end+1) = S.envelope(axM, td, o.fitLin(1) + zeros(size(td)));
        L{end+1} = sprintf('plateau = %.4f', o.fitLin(1));
    end
    if isfinite(o.T1) && o.T1 > min(o.t) && o.T1 < max(o.t)
        yl = ylim(axM);
        hk = plot(axM, [o.T1 o.T1], yl, '--', 'Color', S.col.flag, 'LineWidth', 1.0);
        H(end+1) = hk; L{end+1} = sprintf('T_1 = %.3g \\mus', o.T1);
    end
    if o.nDown > 0
        H(end+1) = S.flag(axM, repmat(o.downT, 1, o.traces), reshape(o.y(:, o.downIdx)', 1, []));
        L{end+1} = sprintf('%d down-weighted', o.nDown);
    end

    if o.opts.logX; set(axM, 'XScale', 'log'); end
    xlabel(axM, '\tau  (\mus)', 'Color', S.col.ink2);
    ylabel(axM, yLabelOf(o, S), 'Color', S.col.ink2);
    keepMask = true(1, numel(o.t)); keepMask(o.downIdx) = false;
    S.focus(axM, [Md(:); reshape(o.y(:, keepMask), [], 1)]);
    if ~o.opts.logX; S.tight(axM, o.t); end
    S.headroom(axM, 0.30);
    S.legend(axM, H, L);
    S.title(axM, titleLines(o));

    if o.opts.showResid
        axR = S.axes(subplot(3,1,3));
        S.zeroLine(axR, [min(o.t) max(o.t)]);
        Rn = o.fit.resid ./ max(o.fit.e, eps);
        S.resid(axR, o.t, Rn, S.col.s1);
        S.focus(axR, Rn(keepMask), 0.15);
        if o.opts.logX; set(axR, 'XScale', 'log'); end
        xlabel(axR, '\tau  (\mus)', 'Color', S.col.ink2);
        ylabel(axR, 'residual / \sigma', 'Color', S.col.ink2);
        S.title(axR, sprintf('%s\\chi^2_\\nu = %.2f     lag-1 autocorr %+.2f%s', ...
                             eitherText(o.joint, '|0\rangle - |1\rangle:   ', ''), ...
                             o.chi2Reduced, o.residAutocorr, ...
                             eitherText(abs(o.residAutocorr) > 0.4, ' (structured)', '')));
    end
end

function P = paramVec(o)
    if o.doubleUsed
        P = [o.T1fast, o.T1slow, o.weight];
    else
        P = [o.T1, o.p];
    end
end

function s = yLabelOf(o, S)
    s = S.yLabel;
    if isfield(o.opts, 'yLabel') && ~isempty(o.opts.yLabel); s = o.opts.yLabel; end
end

function T = titleLines(o)
    if o.joint
        bc = sprintf('common mode %.2f %%', 100*o.commonChange);
    else
        bc = 'one trace: common mode not separated';
    end
    if ~o.measured
        % Lead with the verdict; the numbers follow, labelled as unquotable.
        bits = {};
        if o.decayErrorBars < 5
            bits{end+1} = sprintf('decay spans %.1f error bars', o.decayErrorBars);
        end
        if o.errorBarsExceedSpread
            bits{end+1} = 'error bars exceed the whole trace';
        end
        if ~isfinite(o.T1Err); bits{end+1} = 'no error bar on T_1'; end
        L1 = ['NO MEASURABLE DECAY  --  ' strjoin(bits, ', ')];
        L2 = sprintf(['unquotable: T_1 = %.3g \\mus, p = %.2f, contrast = %.2f %% -- where the ' ...
                      'optimiser stopped, not a measurement'], o.T1, o.p, 100*o.contrast);
        b3 = {sprintf('\\chi^2_\\nu = %.2f', o.chi2Reduced), ...
              sprintf('R^2 = %.3f of %.3f', rKept(o), rCeil(o)), bc, ...
              sprintf('sweep = %.2f T_1', o.spanOverT1)};
        if isfinite(o.gateOpenUs); b3{end+1} = sprintf('gate %.0f \\mus', o.gateOpenUs); end
        if o.nDown > 0; b3{end+1} = sprintf('%d down-weighted', o.nDown); end
        T = {L1, L2, strjoin(b3, '     |     ')};
        return
    end
    if o.doubleUsed
        L1 = sprintf('T_1 = %.4g \\pm %.3g \\mus (weighted mean of %.3g and %.3g)     contrast = %.3f \\pm %.3f %%', ...
                     o.T1, o.T1Err, o.T1fast, o.T1slow, 100*o.contrast, 100*o.contrastErr);
    else
        L1 = sprintf('T_1 = %.4g \\pm %.3g \\mus     p = %.2f \\pm %.2f     contrast = %.3f \\pm %.3f %%', ...
                     o.T1, o.T1Err, o.p, o.pErr, 100*o.contrast, 100*o.contrastErr);
    end
    b2 = {sprintf('rate = %.3g /\\mus', o.ratePerUs)};
    if ~o.doubleUsed; b2{end+1} = sprintf('area = %.3g \\mus', o.coherenceArea); end
    b2{end+1} = sprintf('sweep = %.1f T_1', o.spanOverT1);
    b2{end+1} = sprintf('decay spans %.0f error bars', o.decayErrorBars);
    if isfinite(o.gateOpenUs); b2{end+1} = sprintf('gate %.0f \\mus', o.gateOpenUs); end

    b3 = {bc};
    b3{end+1} = sprintf('\\chi^2_\\nu = %.2f', o.chi2Reduced);
    b3{end+1} = sprintf('R^2 = %.3f of %.3f', rKept(o), rCeil(o));
    b3{end+1} = sprintf('resid acf %+.2f', o.residAutocorr);
    if isfinite(o.plateauSigma)
        b3{end+1} = sprintf('%s %+.1f\\sigma', eitherText(o.joint, 'end', 'plateau'), o.plateauSigma);
    end
    if o.nDown > 0; b3{end+1} = sprintf('%d down-weighted', o.nDown); end

    T = {L1, strjoin(b2, '     |     '), strjoin(b3, '     |     ')};
end

function r = rKept(o)
    r = o.r2; if o.nDown > 0; r = o.r2Kept; end
end

function r = rCeil(o)
    r = o.r2Ceiling; if o.nDown > 0; r = o.r2CeilingKept; end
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
        if ~isfield(o, known{i}); o.(known{i}) = d.(known{i}); end
    end
end
