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
%   start, limits, fixed [struct()]   the caller's say over the SEARCHED parameters, for the
%                           experiment window's parameter dialog; empty, the fit is exactly what it
%                           was without them. Each is a struct of name -> value. Settable names
%                           depend on the model (anything else is an error naming them):
%                             'stretched'  T1 (us), p
%                             'double'     T1fast (us), T1slow (us), weight (of the fast one)
%                             'auto'       all five. T1 and p act on the stretched fit, the other
%                                          three on the two-component one; whichever the
%                                          acceptance test chooses is reported, so settings for
%                                          the model NOT chosen have no visible effect.
%                           The amplitude (and the plateau, one trace) is LINEAR -- solved exactly
%                           at every trial, never searched -- and so is the common-mode fit of the
%                           traces' mean, which is not settable either.
%     start   name -> seed, replacing the automatic one for that parameter only: the value replaces
%             that parameter's grid axis (T1's log grid, p's list, either constant of the
%             two-component pair grid, the weight list). Clipped into the box.
%     limits  name -> [lo hi], replacing the default box (T1 and both constants 0.01..20 x span,
%             p 0.3..3, weight 0.01..0.99); NaN in a slot keeps that side's default. lo > hi is an
%             error.
%     fixed   name -> value, HELD: out of the Nelder-Mead vector (the simplex is built in the free
%             coordinates only), its Jacobian column out of the covariance so it does not inflate
%             the others' errors, error NaN, and the report and title say "fixed". pFixed is the
%             same request as fixed.p; given both and disagreeing, fixed wins with a printed
%             note. fixed beats start and limits for the same name. Holding one of the two
%             constants keeps the other on its own side of it, so "T1fast" stays the fast one; with
%             limits only, the two may still cross, and then each row shows the box its constant
%             was actually searched in. A held weight skips the "weight 3 sigma from a bound" test.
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
%   T1fastErr, T1slowErr, weightErr   the two-component fit's own errors (NaN when held or unused)
%   ampErr, plateauErr      the fitted trace's amplitude (C for |0> - |1>) and plateau (one trace)
%   search                  the searched vector as the optimiser saw it -- [T1 p], or the
%                           two-component [Ta Tb w] in its own slot order -- names, box lo/hi, seed
%                           (the grid point the final polish started from), held, by
%   params                  struct array, one row per reported parameter, headline first: name,
%                           label (TeX), unit, value, err, lo, hi, start, fixed, settable, kind
%                           ('nonlinear'|'linear'|'derived'), note. value == the out field it
%                           mirrors (contrast is the FRACTION, as out.contrast). Built by t1Params;
%                           the window's dialog reads this. No envelopes: a T1 does not oscillate.
%   formula                 cell of plain-text lines: the model in the params' names
%   curveAt, titleLines     the curves and the title the figure draws, for the experiment window

    DEFAULTS = struct('exp', [], 't', [], 'y', [], 'e', [], ...
        'model', 'stretched', 'pFixed', [], 'useProjection', 'both', 'robust', true, ...
        'tMin', [], 'tMax', [], 'nGridT1', 30, 'avgOutlierMad', 4, ...
        'plotIt', true, 'verbose', true, 'showResid', false, 'logX', true, 'yLabel', '', ...
        'start', struct(), 'limits', struct(), 'fixed', struct());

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

    % ---- start, limits, fixed: checked HERE, before any data is touched -----
    % The settable names follow the model; a misspelled or wrong-model name is an error on the
    % first line. pFixed is folded into fixed.p and the effective value written back into the
    % fit's PRIVATE copy of the options, so every path that reads opts.pFixed sees one answer
    % while out.opts stays exactly what the caller passed.
    switch opts.model
        case 'stretched'; names = {'T1', 'p'};
        case 'double';    names = {'T1fast', 'T1slow', 'weight'};
        otherwise;        names = {'T1', 'p', 'T1fast', 'T1slow', 'weight'};
    end
    spec = paramSpec(opts, names, t1Valid(), 't1FitRobust');
    spec = mergeExisting(spec, 'p', opts.pFixed, 'pFixed', 't1FitRobust');
    specNotes(spec, 't1FitRobust', opts.verbose);
    optsUser = opts;
    if isfield(spec, 'p'); opts.pFixed = heldValue(spec.p); end
    opts.spec_ = spec;

    out = struct('ok', false, 'why', '', 'opts', optsUser);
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

    sp = opts.spec_;
    S = fitStretched(t, Yf, w0, span, opts, fitP, pFix, kindS, sp);
    P = S.P; kind = kindS;
    seedP = S.grid.P;                    % the grid point the final polish chain started from
    test = struct('tried', false, 'dSSR', NaN, 'threshold', 9, 'ratio', NaN, ...
                  'wSigma', NaN, 'failed', '', 'accepted', false);

    % ---- the second component, on PLAIN weights ---------------------------
    % Before any robust re-weighting: Tukey weights derived from one of two competing models
    % delete the points that distinguish them.
    if ~strcmp(opts.model, 'stretched')
        test.tried = true;
        [~, ~, ssrS] = chiOf(P, t, Yf, w0, kindS);
        Dbl = fitDouble(t, Yf, w0, span, P, kindD, sp);
        if isempty(Dbl)
            test.failed = 'no two-component fit converged on this span';
        else
            [~, linD, ssrD] = chiOf(Dbl.P, t, Yf, w0, kindD);
            test.dSSR = ssrS - ssrD;
            test.ratio = max(Dbl.P(1), Dbl.P(2)) / max(min(Dbl.P(1), Dbl.P(2)), eps);
            BD = doubleBox(span, sp);
            heldD = (BD(:,1) == BD(:,2))';
            [errD, ~] = paramErrors(Dbl.P, linD, t, Yf, w0, kindD, heldD, 1);
            test.wSigma = min(abs(Dbl.P(3)), abs(1 - Dbl.P(3))) / max(errD.w, eps);
            % A weight the caller HELD has no error to be 3 sigma from anything with; that test
            % is the caller's assertion, not the data's, and is skipped rather than failed.
            if heldD(3); test.wSigma = NaN; end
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
            if ~(test.wSigma > 3) && ~heldD(3)
                fails{end+1} = sprintf(['the weight is %.1f sigma from a bound (needs 3) -- one of ' ...
                                        'the two components is not there'], test.wSigma);
            end
            if isempty(fails) || strcmp(opts.model, 'double')
                P = Dbl.P; kind = kindD; test.accepted = true; seedP = Dbl.grid.P;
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
                S = fitStretched(t, Yf, w, span, opts, fitP, pFix, kind, sp);
                P = S.P; seedP = S.grid.P;
            else
                P = nelderMeadFree(@(Q) chiOf(Q, t, Yf, w, kind), P, t1Box(kind, span, fitP, pFix, sp));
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

    % B is the box the final polish searched, the caller's limits and held values included, so a
    % held parameter is a zero-width row: dropped from the covariance, NaN from the profile.
    B = t1Box(kind, span, fitP, pFix, sp);
    held = (B(:,1) == B(:,2))';
    [err, cov] = paramErrors(P, lin, t, Yf, w, kind, held, chi2);
    o.T1Err = pickErr(err.T1, profileError(1, P, t, Yf, w, kind, B), 20*span);
    o.pErr  = NaN;
    if ~o.doubleUsed && fitP
        o.pErr = pickErr(err.p, profileError(2, P, t, Yf, w, kind, B), 3);
    end
    o.cov = cov;
    % The two-component fit's own errors, sorted with the constants (slot 1 may have come out slow).
    o.T1fastErr = NaN; o.T1slowErr = NaN; o.weightErr = NaN;
    if o.doubleUsed
        if P(1) > P(2); o.T1fastErr = err.Tb; o.T1slowErr = err.Ta;
        else;           o.T1fastErr = err.Ta; o.T1slowErr = err.Tb; end
        o.weightErr = err.w;
    end
    o.ampErr = err.amp; o.plateauErr = err.plateau;
    if startsWith(kind, 'double'); nmK = {'T1fast', 'T1slow', 'weight'}; else; nmK = {'T1', 'p'}; end
    by = cell(1, numel(P));
    for k = 1:numel(P)
        by{k} = ''; if isfield(sp, nmK{k}); by{k} = sp.(nmK{k}).by; end
    end
    % swapped: the two-component slots came out in the other order (slot a slower than b). The
    % rows are reported sorted -- T1fast is always the faster -- and each carries its own slot's box.
    o.search = struct('names', {nmK}, 'lo', B(:,1)', 'hi', B(:,2)', 'seed', clip(seedP, B), ...
                      'held', held, 'by', {by}, 'swapped', o.doubleUsed && P(1) > P(2));
    if o.search.swapped && opts.verbose && isfield(sp, 'T1fast') && ...
            (sp.T1fast.hasStart || sp.T1fast.hasLimits || sp.T1slow.hasStart || sp.T1slow.hasLimits)
        fprintf(['t1FitRobust: the two time constants crossed (the T1fast slot came out slower); ' ...
                 'they are reported sorted, each with the box it was searched in.\n']);
    end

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
    % A T1 the caller HELD has no error bar by construction; that is not the data failing to
    % measure a decay, so it does not count against `measured` -- the decay and the contrast still do.
    T1held = ~o.doubleUsed && held(1);
    o.measured = o.decayErrorBars >= 5 && (isfinite(o.T1Err) || T1held) && ...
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

    out = o; out.opts = optsUser;
    if ~isempty(pullInfo); out.pull = pullInfo; end

    % For the experiment window (ExpFit): the curves the figure draws (one row per
    % projection) and the figure's title, so the window shows the same fit as this figure.
    oc = out; oc.opts.exp = [];
    out.curveAt = @(tt) t1CurveAt(oc, tt);
    % The parameter table and the model in words, for the window's dialog. Wrapped like the
    % title: a bug here must not cost the fit, but it must not be silent either. (No
    % envelopesAt: a T1 has no oscillation to outline.)
    try
        out.params = t1Params(out);
        out.formula = t1Formula(out);
    catch err
        fprintf('t1FitRobust: could not build out.params / out.formula (%s)\n', err.message);
        out.params = noParams(); out.formula = {};
    end
    try; out.panels = t1Panels(out); catch; out.panels = []; end   % the residuals, as data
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

function S = fitStretched(t, Y, w, span, opts, fitP, pFix, kind, sp)
% Grid then polish over (T1, p). The T1 grid is log spaced across two and a half decades around
% the span: T1 is a scale.
%
% sp is the caller's start/limits/fixed for T1 and p -- or struct() for the common-mode fit of the
% traces' mean, which is a drawing aid with its own T1 and p and is NOT what the caller set. A
% start or a held value replaces that axis by the one value, limits keep the axis inside the box,
% and the polish searches the same box with held coordinates taken out.
    if nargin < 9; sp = struct(); end
    T1Grid = logspace(log10(0.03*span), log10(10*span), max(opts.nGridT1, 10));
    if fitP; pGrid = [0.4 0.6 0.8 1 1.3 1.7 2.2]; else; pGrid = pFix; end
    B = userBox(boundsFor(kind, span, fitP, pFix), sp, {'T1', 'p'}, 't1FitRobust');
    if isfield(sp, 'T1'); T1Grid = gridFor(T1Grid, sp.T1, B(1,1), B(1,2), true); end
    if fitP && isfield(sp, 'p'); pGrid = gridFor(pGrid, sp.p, B(2,1), B(2,2), false); end
    best = struct('chi2', Inf, 'P', [T1Grid(1), pGrid(1)]);
    for ip = 1:numel(pGrid)
        for it = 1:numel(T1Grid)
            c = chiOf([T1Grid(it), pGrid(ip)], t, Y, w, kind);
            if c < best.chi2; best.chi2 = c; best.P = [T1Grid(it), pGrid(ip)]; end
        end
    end
    S = struct('P', nelderMeadFree(@(Q) chiOf(Q, t, Y, w, kind), best.P, B), 'grid', best);
end

function D = fitDouble(t, Y, w, span, P0, kind, sp) %#ok<INUSL>
% Two time constants and a weight, seeded from a coarse grid over the pair (Ta < Tb) and three
% weights rather than from the stretched fit: starting both constants at the stretched T1 is
% where Nelder-Mead collapses them onto each other.
%
% The caller's settings (sp: T1fast is slot a, T1slow slot b, weight the weight of slot a): a
% start or held value replaces that axis by the one value. The pair is kept ordered, a < b, only
% while BOTH axes are grids -- with one of them a single value the caller has said where it is,
% and the other is searched on both sides of it.
    if nargin < 7; sp = struct(); end
    D = [];
    g = logspace(log10(0.03*span), log10(10*span), 12);
    wGrid = [0.25 0.5 0.75];
    B = doubleBox(span, sp);
    ga = g; gb = g;
    if isfield(sp, 'T1fast'); ga = gridFor(g, sp.T1fast, B(1,1), B(1,2), true); end
    if isfield(sp, 'T1slow'); gb = gridFor(g, sp.T1slow, B(2,1), B(2,2), true); end
    if isfield(sp, 'weight'); wGrid = gridFor(wGrid, sp.weight, B(3,1), B(3,2), false); end
    ordered = numel(ga) > 1 && numel(gb) > 1;
    best = struct('chi2', Inf, 'P', []);
    for ia = 1:numel(ga)
        for ib = 1:numel(gb)
            if ordered && ~(gb(ib) > ga(ia)); continue; end
            for iw = 1:numel(wGrid)
                Q = [ga(ia), gb(ib), wGrid(iw)];
                c = chiOf(Q, t, Y, w, kind);
                if c < best.chi2; best.chi2 = c; best.P = Q; end
            end
        end
    end
    if isempty(best.P); return; end
    D = struct('P', nelderMeadFree(@(Q) chiOf(Q, t, Y, w, kind), best.P, B), 'grid', best);
end

function B = t1Box(kind, span, fitP, pFix, sp)
% The box the fitted trace's polish searches: boundsFor, with the caller's limits and held values.
    if startsWith(kind, 'double')
        B = doubleBox(span, sp);
    else
        B = userBox(boundsFor(kind, span, fitP, pFix), sp, {'T1', 'p'}, 't1FitRobust');
    end
end

function B = doubleBox(span, sp)
% The two-component box with the caller's settings. HOLDING ONE CONSTANT KEEPS THE OTHER ON ITS OWN
% SIDE: without that, "fixed T1fast = 300" could let slot b converge below 300, and the report --
% which always calls the faster one T1fast -- would then show the HELD value under T1slow.
    B = userBox(boundsFor('double', span, true, []), sp, {'T1fast', 'T1slow', 'weight'}, 't1FitRobust');
    fa = isfield(sp, 'T1fast') && sp.T1fast.isFixed;
    fb = isfield(sp, 'T1slow') && sp.T1slow.isFixed;
    if fa && ~fb; B(2,1) = max(B(2,1), B(1,1)); end
    if fb && ~fa; B(1,2) = min(B(1,2), B(2,1)); end
    if B(1,1) > B(1,2) || B(2,1) > B(2,2)
        error('t1FitRobust: the held time constant leaves the other no room in its box.');
    end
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

function [err, C] = paramErrors(P, lin, t, Y, w, kind, held, chi2)
% Numerical Jacobian over the nonlinear parameters AND the linear ones, then C = inv(J'WJ),
% Birge scaled where the reduced chi2 exceeds 1. The linear block has to be in: T1 trades
% against the amplitude (and the plateau, when it is free), and an error bar over the nonlinear
% parameters alone comes out too small.
%
% `held` marks the nonlinear parameters the caller held (a zero-width box: pFixed, or anything in
% opts.fixed). They are dropped from the inversion and carry NO variance in the propagation.
    err = struct('T1', NaN, 'p', NaN, 'w', NaN, 'contrast', NaN, 'amp', NaN, ...
                 'Ta', NaN, 'Tb', NaN, 'plateau', NaN);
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
    % A HELD parameter is not a free direction; leaving it in would hand its variance to T1.
    % (This was `~fitP -> drop p`, for the stretched model only; it is now any held parameter.)
    heldTheta = [reshape(logical(held), 1, []), false(1, nTot - nP)];
    good = good & ~heldTheta;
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
        % gCg: NaN, not a crash, when the inversion failed; a held constant or weight carries no
        % variance; a dropped direction that enters the mean makes it unknown.
        if ~isempty(C)
            g = zeros(1, nTot);
            g(1) = P(3); g(2) = 1 - P(3); g(3) = P(1) - P(2);
            err.T1 = sqrt(abs(gCg(g, C, heldTheta)));
        end
        err.w = s(3); err.Ta = s(1); err.Tb = s(2);
    else
        err.T1 = s(1);
        if ~held(2); err.p = s(2); end
    end
    i0 = nP + nLin*(nT-1);                  % the last trace's linear block
    err.amp = s(i0 + nLin);
    if nLin == 2
        err.plateau = s(i0 + 1);
        % contrast = |a|/|c0|
        c0 = lin(nT,1); a = lin(nT,2);
        if abs(c0) > 0 && ~isempty(C)
            g = zeros(1, nTot);
            g(i0+1) = -abs(a)*sign(c0)/c0^2;
            g(i0+2) =  sign(a)/abs(c0);
            err.contrast = sqrt(abs(gCg(g, C, heldTheta)));
        end
    end
end

function v = gCg(g, C, held)
%GCG g*C*g' for an error propagation, honest about a partially dropped covariance.
%
% C comes back with NaN rows and columns for every direction paramErrors dropped: a held
% parameter, or one the data does not constrain. The propagation used to zero every non-finite
% entry, which is right for a direction g does not touch and wrong for one it does -- an
% unconstrained direction that enters the derived quantity makes its error UNKNOWN, not zero. So:
%   held directions carry no variance (zeroed: the caller fixed them, they are not uncertain);
%   dropped directions outside g's support are irrelevant (zeroed, as before);
%   a dropped direction INSIDE the support makes the answer NaN.
% An empty C -- the inversion failed -- is NaN as well: `g * C * g'` with C = [] is the
% "Incorrect dimensions for matrix multiplication" crash ramseyFitRobust had near zero detuning.
% With nothing held and nothing dropped this is the old arithmetic exactly.
    v = NaN;
    if isempty(C) || size(C, 1) ~= numel(g) || size(C, 2) ~= numel(g); return; end
    Cg = C;
    if nargin >= 3 && any(held)
        Cg(held, :) = 0; Cg(:, held) = 0;
    end
    sup = g ~= 0;
    if any(reshape(~isfinite(Cg(sup, sup)), [], 1)); return; end
    Cg(~isfinite(Cg)) = 0;
    v = g * Cg * g';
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

    if heldIn(o, 'T1')
        fprintf('\n  T1          %10.1f us            FIXED by the caller, not fitted\n', o.T1);
    else
        fprintf('\n  T1          %10.1f +/- %.1f us\n', o.T1, o.T1Err);
    end
    if ~isfinite(o.T1Err) && ~heldIn(o, 'T1')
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
    % The caller's held values, and anything resting on a side of its box: neither is a
    % measurement, and a value on its own bound is the box talking.
    if isfield(o, 'params') && any([o.params.fixed] | ~cellfun(@isempty, strfind({o.params.note}, 'bound')))
        fprintf('\n');
        reportHeld(o.params);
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

% ======================================================================
% THE PARAMETER TABLE AND THE FORMULA, for the experiment window
% ======================================================================

function P = t1Params(o)
%T1PARAMS One row per reported parameter, headline first, every row with every field.
%
% The searched parameters carry the box the final polish searched, the grid point it started
% from, and whether they were held; linear and derived rows carry NaN there and settable = false.
% Every value is the out field it mirrors, unchanged. Only the CHOSEN model's searched parameters
% are listed: with model 'auto' and the stretched fit chosen, there are no T1fast/T1slow rows.
%
% The two-component rows are reported SORTED, as out.T1fast and out.T1slow are: if the slots came
% out in the other order (search.swapped), each row takes its own slot's box, seed and held flag,
% and the weight's box is mirrored (the reported weight is 1 - the slot weight).
    s = o.search;
    P = noParams();
    if ~o.doubleUsed
        P(end+1) = prow('T1', 'T_1', 'us', o.T1, o.T1Err, s.lo(1), s.hi(1), s.seed(1), s.held(1), ...
                        true, 'nonlinear', nlNote(o.T1, s.lo(1), s.hi(1), s.held(1), s.by{1}));
        P(end+1) = prow('p', 'p', '', o.p, o.pErr, s.lo(2), s.hi(2), s.seed(2), s.held(2), ...
                        true, 'nonlinear', nlNote(o.p, s.lo(2), s.hi(2), s.held(2), s.by{2}));
    else
        P(end+1) = prow('T1', 'T_1', 'us', o.T1, o.T1Err, NaN, NaN, NaN, false, false, 'derived', ...
                        'weight*T1fast + (1-weight)*T1slow: the integral of the decay');
        iF = 1; iS = 2;
        if s.swapped; iF = 2; iS = 1; end
        P(end+1) = prow('T1fast', 'T_{1,fast}', 'us', o.T1fast, o.T1fastErr, s.lo(iF), s.hi(iF), ...
                        s.seed(iF), s.held(iF), true, 'nonlinear', ...
                        nlNote(o.T1fast, s.lo(iF), s.hi(iF), s.held(iF), s.by{iF}));
        P(end+1) = prow('T1slow', 'T_{1,slow}', 'us', o.T1slow, o.T1slowErr, s.lo(iS), s.hi(iS), ...
                        s.seed(iS), s.held(iS), true, 'nonlinear', ...
                        nlNote(o.T1slow, s.lo(iS), s.hi(iS), s.held(iS), s.by{iS}));
        wLo = s.lo(3); wHi = s.hi(3); wSeed = s.seed(3);
        if s.swapped; wLo = 1 - s.hi(3); wHi = 1 - s.lo(3); wSeed = 1 - s.seed(3); end
        P(end+1) = prow('weight', 'w_{fast}', '', o.weight, o.weightErr, wLo, wHi, wSeed, ...
                        s.held(3), true, 'nonlinear', nlNote(o.weight, wLo, wHi, s.held(3), s.by{3}));
    end
    P(end+1) = prow('rate', '1/T_1', '1/us', o.ratePerUs, o.rateErr, NaN, NaN, NaN, false, false, ...
                    'derived', '1/T1: rates add, so this is the number to compare between runs');
    P(end+1) = prow('contrast', 'contrast', '', o.contrast, o.contrastErr, NaN, NaN, NaN, false, ...
                    false, 'derived', eitherText(o.joint, ...
                    'C = amp/|commonLevel|: |0> - |1> before relaxation over the traces'' level, a fraction', ...
                    '|amp|/|plateau|, a fraction'));
    if ~o.doubleUsed
        P(end+1) = prow('coherenceArea', 'T_1\Gamma(1+1/p)', 'us', o.coherenceArea, NaN, NaN, NaN, ...
                        NaN, false, false, 'derived', 'T1*gamma(1+1/p): compare this when p moves');
    end
    if o.joint
        P(end+1) = prow('amp', 'C', '', o.fitLin(1), o.ampErr, NaN, NaN, NaN, false, false, ...
                        'linear', '|0> - |1> at tau = 0 (the plateau of the difference is 0 by physics)');
        P(end+1) = prow('commonLevel', 'c_{mean}', '', o.common.plateau, NaN, NaN, NaN, NaN, false, ...
                        false, 'linear', 'plateau of the mean of the two traces (its own fit, not settable)');
        P(end+1) = prow('commonChange', '\Delta mean', '', o.commonChange, NaN, NaN, NaN, NaN, false, ...
                        false, 'derived', 'how much the mean of the two traces falls over the sweep, a fraction of its level');
        P(end+1) = prow('commonFromSpin', '\Delta mean_{spin}', '', o.commonFromSpin, NaN, NaN, NaN, ...
                        NaN, false, false, 'derived', 'the part of that spin relaxation explains (C/6 of the decay)');
    else
        who = sprintf('%s alone', strrep(o.labels{1}, '\rangle', '>'));
        P(end+1) = prow('plateau', 'c_0', '', o.fitLin(1), o.plateauErr, NaN, NaN, NaN, false, ...
                        false, 'linear', who);
        P(end+1) = prow('amp', 'a', '', o.fitLin(2), o.ampErr, NaN, NaN, NaN, false, false, ...
                        'linear', who);
    end
end

function F = t1Formula(o)
%T1FORMULA The model in plain text, in the parameter table's names.
    if o.doubleUsed
        D = '[weight*exp(-t/T1fast) + (1-weight)*exp(-t/T1slow)]';
        searched = 'T1fast, T1slow, weight';
    else
        D = 'exp(-(t/T1)^p)';
        searched = 'T1, p';
    end
    if o.joint
        F = {['d(t) = y0(t) - y1(t) = amp * ' D '    (|0> minus |1>, decaying to zero: no plateau)'], ...
             ['drawn: y0 = m(t) + d(t)/2 and y1 = m(t) - d(t)/2, where m(t) = commonLevel + ' ...
              'commonAmp*exp(-(t/Tc)^pc) is fitted to the mean of the two traces (not settable)'], ...
             'contrast = amp/|commonLevel|;  rate = 1/T1'};
        lin = 'amp';
    else
        F = {['y(t) = plateau + amp * ' D], 'contrast = |amp|/|plateau|;  rate = 1/T1'};
        lin = 'plateau, amp';
    end
    if o.doubleUsed
        F{end+1} = 'T1 = weight*T1fast + (1-weight)*T1slow (the integral of the decay)';
    else
        F{end+1} = 'coherenceArea = T1*gamma(1 + 1/p)';
    end
    F{end+1} = sprintf('t = tau in us.  searched: %s.  Solved by weighted least squares at every trial: %s', ...
                       searched, lin);
end

% ======================================================================
% START, LIMITS, FIXED
% ======================================================================
% The same block sits in rabiFitRobust and echoFitRobust (each file is self-contained on purpose).

function v = t1Valid()
% [smallest, largest, Inf allowed] for a value. The constants and p are positive and finite; the
% weight is a fraction.
    v = struct('T1', [0 Inf 0], 'p', [0 Inf 0], 'T1fast', [0 Inf 0], 'T1slow', [0 Inf 0], ...
               'weight', [0 1 0]);
end

function v = heldValue(s)
% The held value as the older option spells it: the number, or [] for "not held".
    if s.isFixed; v = s.fixed; else; v = []; end
end

function B = userBox(B, spec, names, who)
% Lay the caller's limits and held values over a default box, row i <-> names{i}. A held value is
% a zero-width row, which nelderMeadFree takes out of the search and paramErrors out of the
% covariance.
    for i = 1:min(numel(names), size(B, 1))
        if ~isfield(spec, names{i}); continue; end
        s = spec.(names{i});
        if s.isFixed; B(i,:) = s.fixed * [1 1]; continue; end
        if ~isnan(s.lo); B(i,1) = s.lo; end
        if ~isnan(s.hi); B(i,2) = s.hi; end
        if B(i,1) > B(i,2)
            error('%s: limits.%s leaves an empty box once the default fills its NaN side (%g to %g).', ...
                  who, names{i}, B(i,1), B(i,2));
        end
    end
end

function P = nelderMeadFree(fun, P0, B)
%NELDERMEADFREE nelderMead over the FREE coordinates only; a zero-width box is held, not searched.
%
% A held parameter used to be expressed only as a degenerate box, [pFix pFix], with the simplex
% step for it clipped back onto the wall: the simplex then starts with two coincident vertices and
% works in a space with one dimension missing. Taking the held coordinates out of the vector is
% the clean version -- the simplex is built in the space that is actually searched, and the held
% values are put back afterwards exactly as given.
%
% With nothing held this calls nelderMead unchanged, so a default fit is bit for bit what it was.
    P0 = P0(:)';
    held = (B(:,1) == B(:,2))';
    if ~any(held); P = nelderMead(fun, P0, B); return; end
    P0(held) = B(held, 1)';
    if all(held); P = P0; return; end
    free = ~held;
    Pf = nelderMead(@(q) fun(putFree(P0, free, q)), P0(free), B(free, :));
    P = putFree(P0, free, Pf);
end

function P = putFree(P, free, q)
    P(free) = q;
end

function spec = paramSpec(opts, names, valid, who)
%PARAMSPEC Check opts.start / opts.limits / opts.fixed against the settable names.
%
% One element per settable name, every field always present, so the code that applies them never
% has to ask whether a field exists:
%   start, hasStart        the seed to use instead of the automatic one
%   lo, hi, hasLimits      the box sides to use instead of the defaults (NaN keeps a default)
%   fixed, isFixed, by     the value to hold, and which option asked for it
%
% AN UNKNOWN NAME IS AN ERROR naming the settable ones, for the reason withDefaults refuses an
% unknown option: struct('t1', 40) quietly ignored gives a plausible fit from the automatic seed
% and makes the dialog look broken. So is a value that is not one real number, limits that are
% not [lo hi], and lo > hi.
    spec = struct();
    for i = 1:numel(names)
        spec.(names{i}) = struct('start', NaN, 'hasStart', false, 'lo', NaN, 'hi', NaN, ...
                                 'hasLimits', false, 'fixed', NaN, 'isFixed', false, 'by', '');
    end
    kinds = {'start', 'limits', 'fixed'};
    for k = 1:numel(kinds)
        s = opts.(kinds{k});
        if isempty(s); continue; end
        if ~isstruct(s) || ~isscalar(s)
            error('%s: %s must be a struct of parameter name -> value, e.g. struct(''%s'', ...).', ...
                  who, kinds{k}, names{1});
        end
        given = fieldnames(s);
        for j = 1:numel(given)
            nm = given{j};
            if ~ismember(nm, names)
                error('%s: unknown parameter "%s" in %s. Settable here: %s.', ...
                      who, nm, kinds{k}, strjoin(names, ', '));
            end
            v = s.(nm);
            rng = [-Inf Inf 1]; if isfield(valid, nm); rng = valid.(nm); end
            if strcmp(kinds{k}, 'limits')
                if ~isnumeric(v) || numel(v) ~= 2 || ~isreal(v)
                    error('%s: limits.%s must be [lo hi], with NaN to keep a side''s default.', who, nm);
                end
                v = double(v(:)');
                if ~isnan(v(1)) && ~isnan(v(2)) && v(1) > v(2)
                    error('%s: limits.%s = [%g %g] has lo > hi.', who, nm, v(1), v(2));
                end
                given2 = v(~isnan(v));
                if any(given2 < rng(1)) || any(given2 > rng(2)) || (~rng(3) && any(isinf(given2)))
                    error('%s: limits.%s = [%g %g] is outside what %s can be (%g to %g).', ...
                          who, nm, v(1), v(2), nm, rng(1), rng(2));
                end
                spec.(nm).lo = v(1); spec.(nm).hi = v(2);
                spec.(nm).hasLimits = ~isempty(given2);
            else
                if ~isnumeric(v) || ~isscalar(v) || ~isreal(v) || isnan(v)
                    error('%s: %s.%s must be one real number.', who, kinds{k}, nm);
                end
                v = double(v);
                if v < rng(1) || v > rng(2) || (rng(1) == 0 && v <= 0) || (~rng(3) && isinf(v))
                    error('%s: %s.%s = %g is outside what %s can be.', who, kinds{k}, nm, v, nm);
                end
                if strcmp(kinds{k}, 'start')
                    spec.(nm).start = v; spec.(nm).hasStart = true;
                else
                    spec.(nm).fixed = v; spec.(nm).isFixed = true; spec.(nm).by = 'fixed';
                end
            end
        end
    end
end

function spec = mergeExisting(spec, name, val, optName, who)
% An older option that already holds a parameter (pFixed here) is the SAME request as
% fixed.<name>, and is folded into it so that one place decides what is held. Both given and
% disagreeing: fixed wins, and says so -- always printed, verbose or not, because two settings
% that contradict each other are a mistake somebody wants to hear about.
    if isempty(val) || ~isfield(spec, name); return; end
    s = spec.(name);
    if s.isFixed
        if s.fixed ~= val
            fprintf('%s: fixed.%s = %g overrides %s = %g.\n', who, name, s.fixed, optName, val);
        end
        return
    end
    s.fixed = val; s.isFixed = true; s.by = optName;
    spec.(name) = s;
end

function specNotes(spec, who, verbose)
% fixed beats start and limits for the same name; say so rather than ignore them silently.
    if ~verbose; return; end
    nm = fieldnames(spec);
    for i = 1:numel(nm)
        s = spec.(nm{i});
        if s.isFixed && (s.hasStart || s.hasLimits)
            fprintf('%s: %s is held at %g, so its start/limits are not used.\n', who, nm{i}, s.fixed);
        end
    end
end

function g = gridFor(g, s, lo, hi, isLog)
%GRIDFOR One grid axis with the caller's settings applied.
%
% A held value or a start REPLACES the axis by that one value (clipped into the box), so the grid
% searches only the other parameters. Limits keep the part of the axis inside the box, with the
% box ends added by the clip; if that leaves fewer than three points the box sits off the default
% axis, and the axis's point count is spread across the box instead. Nothing given: the axis comes
% back untouched, which is what keeps a default fit bit for bit what it was.
    if s.isFixed; g = s.fixed; return; end
    if s.hasStart; g = min(max(s.start, lo), hi); return; end
    if ~s.hasLimits; return; end
    n0 = numel(g);
    g = unique(min(max(g, lo), hi));
    if numel(g) < 3 && isfinite(lo) && isfinite(hi) && hi > lo
        if isLog && lo > 0
            g = logspace(log10(lo), log10(hi), max(n0, 3));
        else
            g = linspace(lo, hi, max(n0, 3));
        end
    end
end

function tf = heldIn(o, name)
% Was this searched parameter held by the caller? Two-component names follow the REPORTED order:
% if the slots crossed, T1fast lives in slot 2.
    tf = false;
    if ~isfield(o, 'search'); return; end
    nm = o.search.names;
    if isfield(o.search, 'swapped') && o.search.swapped
        nm = strrep(strrep(strrep(nm, 'T1fast', '#'), 'T1slow', 'T1fast'), '#', 'T1slow');
    end
    k = find(strcmp(nm, name), 1);
    if ~isempty(k); tf = o.search.held(k); end
end

function s = pmTex(name, v, e, fv, fe, unit, held)
% "name = v \pm e unit", or "name = v unit (fixed)" for a held value.
    if held
        s = sprintf(['%s = ' fv '%s (fixed)'], name, v, unit);
    else
        s = sprintf(['%s = ' fv ' \\pm ' fe '%s'], name, v, e, unit);
    end
end

function r = prow(name, label, unit, value, err, lo, hi, start, fixed, settable, kind, note)
% One row of out.params. Every row has every field, in this order.
    r = struct('name', name, 'label', label, 'unit', unit, 'value', value, 'err', err, ...
               'lo', lo, 'hi', hi, 'start', start, 'fixed', logical(fixed), ...
               'settable', logical(settable), 'kind', kind, 'note', note);
end

function P = noParams()
    P = struct('name', {}, 'label', {}, 'unit', {}, 'value', {}, 'err', {}, 'lo', {}, ...
               'hi', {}, 'start', {}, 'fixed', {}, 'settable', {}, 'kind', {}, 'note', {});
end

function s = boundNote(v, lo, hi)
% 'at lower bound' / 'at upper bound' when a fitted value sits within 1e-6, relative, of a side of
% its box -- the box talking, not the data. A side at zero is judged against a thousandth of the
% box width.
    s = '';
    if ~isfinite(v); return; end
    if isfinite(lo) && abs(v - lo) <= 1e-6*boundScale(lo, lo, hi)
        s = 'at lower bound';
    elseif isfinite(hi) && abs(v - hi) <= 1e-6*boundScale(hi, lo, hi)
        s = 'at upper bound';
    end
end

function sc = boundScale(b, lo, hi)
    sc = abs(b);
    if sc == 0 && isfinite(hi - lo); sc = 1e-3*(hi - lo); end
end

function s = nlNote(v, lo, hi, held, by)
% The note for a searched parameter: held (and by which option), or resting on a bound, or ''.
    if held
        s = 'fixed';
        if ~isempty(by) && ~strcmp(by, 'fixed'); s = sprintf('fixed (%s)', by); end
        return
    end
    s = boundNote(v, lo, hi);
end

function reportHeld(P)
% The rows a reader must not mistake for measurements: the caller's held values, and fitted
% values resting on a side of their box.
    for i = 1:numel(P)
        r = P(i);
        if r.fixed
            fprintf('  held        %s = %.6g %s  (%s: not fitted, no error bar)\n', ...
                    r.name, r.value, r.unit, r.note);
        elseif ~isempty(strfind(r.note, 'bound'))                         %#ok<STREMP>
            fprintf('  *** %s = %.6g %s is %s of [%.4g, %.4g]: the box set it, not the data.\n', ...
                    r.name, r.value, r.unit, r.note, r.lo, r.hi);
        end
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
    % A parameter the caller HELD says "(fixed)" where its error bar would be.
    if o.doubleUsed
        fF = ''; fS = '';
        if heldIn(o, 'T1fast'); fF = ' (fixed)'; end
        if heldIn(o, 'T1slow'); fS = ' (fixed)'; end
        L1 = sprintf('T_1 = %.4g \\pm %.3g \\mus (weighted mean of %.3g%s and %.3g%s)     contrast = %.3f \\pm %.3f %%', ...
                     o.T1, o.T1Err, o.T1fast, fF, o.T1slow, fS, 100*o.contrast, 100*o.contrastErr);
        if heldIn(o, 'weight'); L1 = [L1 sprintf('     w = %.2f (fixed)', o.weight)]; end
    else
        L1 = [pmTex('T_1', o.T1, o.T1Err, '%.4g', '%.3g', ' \mus', heldIn(o, 'T1')) '     ' ...
              pmTex('p', o.p, o.pErr, '%.2f', '%.2f', '', heldIn(o, 'p')) '     ' ...
              sprintf('contrast = %.3f \\pm %.3f %%', 100*o.contrast, 100*o.contrastErr)];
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

function P = t1Panels(o)
% The residual panel as data (fitStyle PANELS), the same as drawIt's showResid panel: of the
% trace the fit is made on (|0> - |1> when both projections are there). The window draws it.
    S = fitStyle();
    keepMask = true(1, numel(o.t)); keepMask(o.downIdx) = false;
    Rn = o.fit.resid ./ max(o.fit.e, eps);
    names = {''};
    if ~o.joint && size(Rn, 1) == numel(o.labels); names = o.labels; end
    P = S.residPanel(o.t, Rn, names, keepMask, ...
        sprintf('%s\chi^2_\nu = %.2f     lag-1 autocorr %+.2f%s', ...
            eitherText(o.joint, '|0\rangle - |1\rangle:   ', ''), o.chi2Reduced, o.residAutocorr, ...
            eitherText(abs(o.residAutocorr) > 0.4, ' (structured)', '')), ...
        '\tau  (\mus)');
    if o.opts.logX; P.xScale = 'log'; end
end
