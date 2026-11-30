function out = rabiFitRobust(args)
%RABIFITROBUST Robust Rabi fit. ONE STRUCT IN, ONE STRUCT OUT.
%
%   out = rabiFitRobust(struct('exp', b))
%   out = rabiFitRobust(struct('exp', b, 'nFreq', 2, 'showResid', true))
%   out = rabiFitRobust(struct('t', t, 'y', y, 'e', e))       % plain vectors
%
% The data goes in the same struct as the options -- `exp` for an experiment object, or
% `t`/`y`/`e` for vectors -- and everything comes back in `out`, with out.ok saying whether
% to believe it. The old six positional outputs are gone: the struct was the SIXTH, and
% asking for one output bound `pulses`, a 1x3 double, so `o.ok` raised "Dot indexing is not
% supported for variables of this type". That error was blamed on the data extraction for
% three rounds before anyone read the signature.
%
% The old positional values are all still there as NAMED fields, so nothing that read them
% has to change: out.pulses, out.f, out.T, out.coeff, out.coeffError.
%
%RABIFITROBUST Rabi fit with no start point to get wrong, and honest error bars.
%
%   (see the usage block at the top -- one struct in, one struct out)
%
% THE DIAGNOSTICS STRUCT IS THE SIXTH OUTPUT. `out = rabiFitRobust(b)` binds `pulses`,
% a 1x3 double, and any out.field then raises "Dot indexing is not supported for
% variables of this type". The order is fixed at rabiFit's for drop-in compatibility,
% so the struct has to come last.
%
% ONE OPTIONS STRUCT, not positional flags. Everything optional lives in opts and gets
% filled in by withDefaults, the same convention as calibFieldSurvey, calibFieldAlign
% and esrFitRobust. That is deliberate and it is not only taste: rabiFit's signature
% is (Exp, toSave, path, toPlot, expDecayOrder, varargin), so the common call reads
%
%       rabiFit(b, 0, 0, 1, '', 'f', 9)
%
% in which the two zeros mean different things, the empty string is a decay order, and
% the last pair is the start point that pinned the frequency at its bound. Named fields
% cannot be silently transposed, and a typo in a field name is caught by withDefaults
% rather than becoming a value for whatever argument happens to sit in that slot.
%
% NOTE this therefore does NOT accept rabiFit's positional arguments. Calls have to be
% updated -- see the mapping at the bottom of this help.
%
% SELF-CONTAINED. It calls nothing from the lab codebase -- not extract1Ddata, not
% fitStd, not findpeaks, not the Curve Fitting Toolbox. Base MATLAB only. The data
% extraction, the averaging, the error propagation, the search and the covariance are
% all in this file, so there is one place to read and one place to fix.
%
% Same first five outputs as rabiFit, same meanings and units, so it is a drop-in.
% The sixth is a diagnostics struct rather than a cfit object.
%
% ===================================================================
% WHY A NEW ONE. THE OLD FIT DID NOT FAIL BY BAD LUCK.
% ===================================================================
%
% On the 13.5 MHz / T = 0.19 us result: the data oscillates at full contrast all the
% way to 0.5 us, with peaks near 0.07, 0.14, 0.20, 0.27, 0.33, 0.40 and 0.46 us. That
% is a period of 0.0655 us -- 15.3 MHz -- and no measurable decay. Four structural
% causes, not bad luck:
%
% 1. THE FREQUENCY WAS PINNED AT A BOUND. rabiFit sets lower and upper to 0.5x and
%    1.5x the start point. The call passed 'f', 9, so the fit could not leave
%    [4.5, 13.5] MHz, and it returned 13.50000 -- exactly 1.5x9. The true value was
%    outside the box. Any fitter that reports a parameter resting on its own bound as
%    a measurement will do this every time.
%
% 2. THE AUTOMATIC GUESS IS BROKEN ANYWAY. It calls findpeaks with
%    'MinPeakDistance', 3 -- three SAMPLES, not microseconds -- and then does
%       pks = [signal(1); pks];   locs = [1; locs];
%    injecting the first data point as a peak whether or not it is one. A first point
%    near a minimum inflates the mean peak spacing and guesses the frequency low.
%
% 3. THE AMPLITUDE START IS 2x TOO BIG AND BOUNDED BELOW BY THE TRUTH. contrast is
%    max - min, peak to peak, but the model's 'a' is the half-amplitude -- hence the
%    2*a in the printed contrast. So the start point is 2x the true value and
%    lower = 0.5*contrast is exactly the true value: 'a' is pinned at its lower bound
%    even when everything else goes right.
%
% 4. THE DECAY GUESS DIVIDES BY THAT FAKE PEAK. find(pks/pks(1) < exp(-1), 1) is
%    meaningless when pks(1) - centreLine is negative, which it is whenever the first
%    point sits below the centre line.
%
% With the frequency wrong, the decay is the parameter that absorbs the phase error.
% That is the flat line through the second half of the data.
%
% ===================================================================
% THE METHOD: VARIABLE PROJECTION, SO THERE IS NO FREQUENCY GUESS
% ===================================================================
%
%   y(t) = c + m*(t - tbar) + E(t) * SUM_k [ a_k cos(2 pi f_k t) + b_k sin(2 pi f_k t) ]
%   E(t) = exp(-(t/T)^q)
%
% The model is LINEAR in c, m and every a_k, b_k once (f_k, T, q) are fixed. So those
% are never searched: at each trial (f, T, q) they are solved in closed form by
% weighted least squares, leaving a two or three parameter problem. The frequency is
% therefore found by SCANNING every frequency the sampling can resolve -- there is no
% start point to be wrong and no bound to be pinned against. In order:
%
%   (a) a weighted periodogram over f with the linear block solved exactly at each
%       point. A Lomb-Scargle in all but name, and it copes with the uneven tau grid
%       that AWGExpRabi's LoadAWG leaves behind when it snaps taus onto existing
%       residue waveforms.
%   (b) the best few minima become candidates; each is gridded over decay rate 1/T,
%       INCLUDING zero, and over q.
%   (c) Levenberg-Marquardt polish with a numerical Jacobian, weights 1/sterr^2, and
%       the covariance matrix retained.
%
% Step (a) on its own gets the 15.3 MHz dataset right.
%
% ===================================================================
% WHAT IT REPORTS THAT THE OLD ONE COULD NOT
% ===================================================================
%
% A DECAY LOWER BOUND WHEN THE DECAY IS NOT RESOLVED. If the fitted rate is not at
% least two sigma above zero, a number for T is invented information. The honest
% output is "T > x", with decayResolved = false.
%
% ERRORS ON THE PULSE TIMES. piTime = 0.5/f + x0 depends on the frequency and the
% phase, which are correlated, so its variance needs the cross term. Errors are
% Birge-scaled in both directions and floored at 0.05, the same convention as
% esrFitRobust and for the same measured reason: sterr on this setup is
% drift-dominated and carries the right shape with the wrong scale.
%
% A RESIDUAL AUTOCORRELATION. The number that says "one frequency is the wrong
% model". A single frequency fitted to a beating pair leaves strongly correlated
% residuals while chi2 can still look survivable. 14N hyperfine sits 2.16 MHz away,
% and a field off the <111> axis drives more than one orientation, so this is not a
% theoretical concern. opts.nFreq = 2 then fits both.
%
% ===================================================================
% OPTIONS (opts struct, all optional)
%   nFreq        1 or 2 (default 1)
%   q            decay exponent: [] searches {1, 2}, or fix it (default [])
%   linearDrift  allow a sloped baseline (default true). One parameter, and it stops
%                slow laser drift being absorbed by the decay -- over half a
%                microsecond the two look alike.
%   fMax, fMin   MHz, ends of the frequency scan (defaults: just under Nyquist, and
%                half an oscillation across the sweep)
%   nGrid        periodogram resolution (default 4000)
%   robust       one 4-sigma outlier pass AFTER a fit that is already right, then
%                refit (default true). rabiFit's version runs against a model that
%                may be wrong, which removes data rather than glitches.
%   avgOutlierMad  reject a single average's point if it sits this many MAD from the
%                median across averages, and only when there are at least 5 averages
%                (default 4). See pullData for why the existing 1-sigma cut is worse.
%   plotIt       draw the data and the fit, one axes, nothing else (default true)
%   showResid    add a residuals panel below it (default false)
%   showScan     add the frequency-scan figure (default false). Worth turning on when a
%                fit looks wrong: a single sharp minimum means the frequency is not in
%                doubt, several comparable ones mean the sampling cannot separate the
%                aliases and the tau grid needs changing.
%
%   start, limits, fixed   the caller's say over the SEARCHED parameters, for the experiment
%                window's parameter dialog. Each is a struct of parameter name -> value and
%                defaults to struct(), and then the fit is exactly what it was without them.
%                Settable names (and only these -- anything else is an error naming them):
%                  f1   MHz    the Rabi frequency
%                  f2   MHz    the second frequency, nFreq = 2 only
%                  T    us     the decay TIME. The optimiser searches the RATE lam = 1/T, because
%                              lam = 0 (no decay) has to be inside the box and T = Inf cannot be;
%                              the conversion is done here, so T = Inf means "no decay", and a box
%                              [Tlo Thi] becomes [1/Thi, 1/Tlo] in the rate.
%                  q           the decay exponent
%                The baseline, drift, amplitudes and phases are LINEAR: solved exactly at every
%                trial, never searched, so there is nothing to start them from or hold.
%     start      name -> seed. Replaces the automatic seed for that parameter only: f1 replaces
%                the periodogram's candidates, T and q replace their grid axes by the one value,
%                f2 replaces the residual scan. Clipped into the box. The way to send the polish
%                to a sub-harmonic or an alias the periodogram ranked second.
%     limits     name -> [lo hi], replacing the default box for that parameter; NaN in a slot
%                keeps that side's default (fMin/fMax for f1 and f2, which limits override for
%                that parameter). The periodogram and the grids search inside it. lo > hi is an
%                error.
%     fixed      name -> value, HELD there: taken out of the optimiser's vector, its Jacobian
%                column out of the covariance (so it does not inflate the others' errors), its
%                error NaN, and the report and title say "fixed". opts.q is the same request as
%                fixed.q; given both and disagreeing, fixed wins with a printed note. fixed beats
%                start and limits for the same name. ONE exception, kept from the old q option: if
%                the seed finds no decay at all, q does not exist and is pinned to 1 whatever was
%                asked, with a note (see the polish step).
%
% OUTPUT (out) -- f, fErr, T, TErr, Tlower, decayResolved, q, contrast, contrastErr,
%   x0, x0Err, pulses, pulsesErr, centre, slope, chi2Reduced, birge, residAutocorr,
%   pointsPerPeriod, periodsSpanned, fNyquist, periodogram, SNR, B1equiv, t, y, e,
%   model, resid, ok, why, and
%   qErr, slopeErr          errors on q and on the drift (NaN when held or pinned)
%   phase, phaseErr         phase1 of amp1*cos(2 pi f1 t - phase1), rad
%   amplitude2Err, phase2, phase2Err    the same for the second frequency (nFreq = 2)
%   tbar                    the t the drift is measured from (the mean fitted t)
%   TFixed                  true when T was held (then TErr and Tlower are NaN)
%   search                  the searched vector [f1 (f2) lam q] as the optimiser saw it: names,
%                           box lo/hi, seed, held, and which option held it (by)
%   params                  struct array, one row per reported parameter, headline first:
%                           name, label (TeX), unit, value, err, lo, hi, start, fixed, settable,
%                           kind ('nonlinear'|'linear'|'derived'), note. value == the out field it
%                           mirrors (contrast is the FRACTION, as out.contrast, unit ''). Built by
%                           rabiParams; the dialog reads this.
%   formula                 cell of plain-text lines: the model, in the params' names
%   envelopesAt             E = out.envelopesAt(tt): struct array name/hi/lo/style, one row each
%                           (the row out.curveAt returns). The decay envelope, and with nFreq = 2
%                           the beat envelope, only when the amplitude is measured. See
%                           rabiEnvelopesAt.
%   curveAt, titleLines     the curve and the title the figure draws, for the experiment window
%
% MIGRATING A rabiFit CALL
%   rabiFit(b, 0, 0, 1, '', 'f', 9)      ->  rabiFitRobust(struct('exp', b))
%   rabiFit(b, 1, path, 1)               ->  rabiFitRobust(struct('exp', b, 'save', true, 'path', path))
%   rabiFit(b, 0, 0, 1, 2)               ->  rabiFitRobust(struct('exp', b, 'q', 2))
%   rabiFit(..., 'f', 9)                 ->  no equivalent, and none needed: the
%                                            frequency is scanned, not started from

    % ---- one options struct, filled in by withDefaults --------------------
    % Two accepted call shapes and nothing else: (Exp, opts) or (t, y, e, opts). An
    % unrecognised field raises rather than being ignored, because a silently dropped
    % 'nfreq' would produce a perfectly plausible single-frequency fit.
    DEFAULTS = struct('nFreq', 1, 'q', [], 'linearDrift', true, ...
        'fMax', [], 'fMin', [], 'nGrid', 4000, 'robust', true, ...
        'avgOutlierMad', 4, 'plotIt', true, 'save', false, 'path', '', 'verbose', true, ...
        'showResid', false, 'showScan', false, ...
        'start', struct(), 'limits', struct(), 'fixed', struct());

    if ~exist('args', 'var') || isempty(args); args = struct(); end
    if ~isstruct(args)
        error(['rabiFitRobust takes ONE struct: rabiFitRobust(struct(''exp'', b)) or ' ...
               'rabiFitRobust(struct(''t'', t, ''y'', y, ''e'', e)). The positional forms ' ...
               '(Exp, opts) and (t, y, e, opts) are gone, and so are the six outputs.']);
    end
    DEFAULTS.exp = []; DEFAULTS.t = []; DEFAULTS.y = []; DEFAULTS.e = [];
    DEFAULTS.yLabel = '';
    opts = args;
    reps = 1; nAvg = 1;
    opts = withDefaults(opts, DEFAULTS, 'rabiFitRobust');
    if isempty(opts.path); opts.path = pwd; end

    % ---- start, limits, fixed: checked HERE, before any data is touched -----
    % A misspelled parameter name is an error on the first line, not a plausible fit from the
    % automatic seed that makes the dialog look broken. The existing q option is the same
    % request as fixed.q and is folded in, so there is one place that decides what is held.
    spec = paramSpec(opts, rabiSettable(opts.nFreq), rabiValid(), 'rabiFitRobust');
    spec = mergeExisting(spec, 'q', opts.q, 'opts.q', 'rabiFitRobust');
    specNotes(spec, 'rabiFitRobust', opts.verbose);
    optsFit = opts; optsFit.spec_ = spec;     % the fit's private copy; out.opts stays the caller's

    Exp = opts.exp;
    fromVectors = isempty(Exp);
    if fromVectors
        if isempty(opts.t) || isempty(opts.y)
            out = struct('ok', false, 'why', ['nothing to fit: give exp, or t and y. ' ...
                         'rabiFitRobust(struct(''exp'', b)).'], 'opts', opts);
            fprintf('\nrabiFitRobust FAILED: %s\n', out.why); return
        end
        t = opts.t; y = opts.y; e = opts.e;
    end
    if ~fromVectors
        try
            [t, y, e, reps, nAvg] = pullData(Exp, opts.avgOutlierMad, opts.verbose);
        catch err
            % SAY WHICH ACCESS FAILED. "Dot indexing is not supported for variables of
            % this type" names neither the variable nor the field, so on an unfamiliar
            % experiment class it is nearly useless -- it cost two runs on the setup
            % before this diagnostic existed. Walk the properties the fitter needs and
            % report the class of each, so one run identifies the problem.
            describeExp(Exp);
            rethrow(err);
        end
    end

    % ANY failure past this point reports WHERE. Three rounds of guessing at a
    % "Dot indexing is not supported for variables of this type" have cost more of your
    % time than the fit is worth: MATLAB names neither the variable nor the field, and
    % without the stack there is nothing to go on. err.stack has the file, the function
    % and the line, so one run pins it.
    try
        out = fitCore(t, y, e, optsFit);
    catch err
        fprintf('\n--- rabiFitRobust failed INSIDE the fit ---\n');
        fprintf('  %s\n  %s\n', err.identifier, err.message);
        for k = 1:numel(err.stack)
            fprintf('    at %s > %s, line %d\n', err.stack(k).file, ...
                    err.stack(k).name, err.stack(k).line);
        end
        fprintf('  sizes handed in: t %s, y %s, e %s\n', ...
                mat2str(size(t)), mat2str(size(y)), mat2str(size(e)));
        fprintf('  classes: t %s, y %s, e %s\n', class(t), class(y), class(e));
        rethrow(err);
    end
    out.repeats = reps; out.averages = nAvg;
    if ~out.ok
        fprintf('\nrabiFitRobust FAILED: %s\n', out.why);
        out.pulses = nan(1,3); out.f = NaN; out.T = NaN;
        out.coeff = nan(1,5); out.coeffError = nan(1,5);
        out.opts = opts; return
    end

    % Same definition as the old function's printed SNR, so the two are comparable.
    out.SNR = 2*out.amplitude / (mean(out.e)*sqrt(max(nAvg,1)*max(reps,1)));

    % The five-element coeff vectors the old positional outputs carried, kept as named
    % fields so nothing that read them has to change.
    out.coeff      = [out.amplitude,    out.x0,    out.T,    out.f,    out.centre];
    out.coeffError = [out.amplitudeErr, out.x0Err, out.TErr, out.fErr, out.centreErr];
    out.opts = opts;

    % For the experiment window (ExpFit): the curve the figure draws and the figure's title,
    % so the window shows the same fit as this figure. The handle keeps a copy of out without
    % the experiment object in it.
    oc = out; oc.opts.exp = [];
    out.curveAt = @(tt) rabiCurveAt(oc, tt);
    % The envelopes the figure draws, as data, built the same way and from the same copy, so the
    % window draws the lines this figure draws and not its own idea of them.
    out.envelopesAt = @(tt) rabiEnvelopesAt(oc, tt);
    % What the window can take out of the data: with two frequencies, the second one (the
    % hyperfine or an off-resonant orientation), leaving the main line's oscillation. The
    % window shows data - (fit - fit without it).
    out.removable = struct('key', {}, 'name', {}, 'envKeys', {});
    if numel(out.fAll) >= 2
        out.removable(1) = struct('key', 'freq2', 'name', ...
            sprintf('second frequency (f_2 = %.3f MHz)', out.fAll(2)), 'envKeys', {{'beat'}});
    end
    out.withoutAt = @(tt, keys) rabiWithoutAt(oc, tt, keys);
    try; out.panels = rabiPanels(out); catch; out.panels = []; end   % residuals, frequency scan
    % The parameter table and the model in words, for the window's dialog. Wrapped like the
    % title: a bug here must not cost the fit, but it must not be silent either.
    try
        out.params = rabiParams(out);
        out.formula = rabiFormula(out);
    catch err
        fprintf('rabiFitRobust: could not build out.params / out.formula (%s)\n', err.message);
        out.params = noParams(); out.formula = {};
    end
    try; out.titleLines = rabiTitle(out); catch; out.titleLines = {}; end

    if opts.verbose; showReport(out); end
    if opts.plotIt; showPlots(out); end
    if opts.save
        stamp = datestr(now, 'yyyymmdd_HHMMSS');                          %#ok<TNOW1,DATST>
        fileName = fullfile(opts.path, ['RabiFitRobust_' stamp]);
        if opts.plotIt
            try; savefig([fileName '.fig']); saveas(gcf, [fileName '.png']); catch; end
        end
        save([fileName '.mat'], 'out');
    end
end

% ======================================================================
%  DATA
% ======================================================================

function [t, y, e, reps, nAvg] = pullData(Exp, madCut, verbose)
% Signal, error and tau off the experiment object, in TWO layers.
%
% PRIMARY: Exp.signalParam.value and .sterr, which perform() has already filled in, and
% Exp.mCurrentXAxisParam.value for the tau axis. These always exist after a run and
% cannot be got wrong.
%
% ENHANCEMENT, attempted second: rebuild the point errors from the individual averages,
% because the reduced sterr understates them. Per-average, the error is taken as the
% LARGER of two estimates -- propagated from each average's own sterr, and the observed
% scatter of the averages about their mean. Those answer different questions: photon
% statistics within an average, versus everything that drifts between them. On this
% setup the second is routinely an order of magnitude larger, which is the same drift
% that made AWGExpESR's sterr read 42x the point-to-point scatter. Taking the larger is
% the only choice that does not understate the uncertainty.
%
% If the enhancement fails for any reason the primary numbers are used and a line says
% so. An earlier version had only the enhanced path and died with "Dot indexing is not
% supported for variables of this type" -- a fitter that cannot fit because of how it
% reached for the data is worse than one with slightly optimistic error bars.
%
% NOT extract1Ddata, and not only for independence: that function applies three
% successive cuts to the ratio across averages, at 5, then 3, then ONE standard
% deviation --
%       s(abs(s - mean(s,2)) > 1*mean(std(s,1,2))) = NaN;
% A one-sigma cut discards about a third of perfectly good Gaussian data, after two
% harsher passes have already shrunk the spread it measures against, and it biases the
% survivors toward the mean so the scatter looks smaller than it is. Here nothing is cut
% unless there are at least 5 averages to judge with, and then on a median-absolute-
% deviation rule.
    reps = 1; nAvg = 1;

    % ---- tau axis --------------------------------------------------------
    t = [];
    try
        ax = Exp.mCurrentXAxisParam;
        if ~isempty(ax); t = ax.value(:); end
    catch
    end
    if isempty(t)
        try; t = Exp.tau(:); catch; end
    end

    % ---- primary: the reduced result -------------------------------------
    y = []; e = [];
    try
        y = Exp.signalParam.value(:);
        e = Exp.signalParam.sterr(:);
    catch err
        error(['rabiFitRobust: could not read Exp.signalParam (%s). Has the experiment ' ...
               'actually run?'], err.message);
    end
    if isempty(y)
        error('rabiFitRobust: Exp.signalParam.value is empty -- the experiment has not run.');
    end
    try; reps = Exp.repeats; catch; reps = 1; end
    usedEnhanced = false;

    % ---- enhancement: rebuild the errors from the averages ---------------
    try
        sig = Exp.signal; ste = Exp.sterr;
        if ~isempty(sig) && size(sig, 1) >= 2 && numel(size(sig)) == 3
            filled = squeeze(all(all(sig ~= 0, 1), 2));
            nA = find(~filled(:)', 1) - 1;
            if isempty(nA); nA = size(sig, 3); end
            nAvg = max(nA, 1);

            s1 = reshape(sig(1, :, 1:nAvg), [], nAvg);
            s2 = reshape(sig(2, :, 1:nAvg), [], nAvg);
            d1 = reshape(ste(1, :, 1:nAvg), [], nAvg);
            d2 = reshape(ste(2, :, 1:nAvg), [], nAvg);

            r  = s1 ./ s2;
            dr = abs(r) .* sqrt((d1./max(abs(s1), eps)).^2 + (d2./max(abs(s2), eps)).^2);

            bad = ~isfinite(r);
            if nAvg >= 5
                med = median(r, 2);
                mad = 1.4826 * median(abs(r - med), 2);
                mad(mad <= 0) = inf;
                bad = bad | (abs(r - med) > madCut * mad);
            end
            r(bad) = NaN; dr(bad) = NaN;

            nPt = size(r, 1);
            yE = nan(nPt, 1); eP = nan(nPt, 1); eS = nan(nPt, 1);
            for k = 1:nPt
                v = r(k, ~isnan(r(k,:)));
                d = dr(k, ~isnan(dr(k,:)));
                if isempty(v); continue; end
                yE(k) = mean(v);
                eP(k) = sqrt(sum(d.^2))/numel(v);
                if numel(v) >= 2; eS(k) = std(v)/sqrt(numel(v)); end
            end
            eBoth = max(eP, eS);
            eBoth(~isfinite(eBoth)) = eP(~isfinite(eBoth));
            if numel(yE) == numel(y) && any(isfinite(eBoth))
                cmp = eS > eP;
                scatterWon = sum(cmp(isfinite(eS) & isfinite(eP)));
                y = yE; e = eBoth; usedEnhanced = true;
                if verbose
                    fprintf(['rabiFitRobust: %d taus, %d averages, %d repeats. Error bars ' ...
                             'from the scatter\n               between averages on %d of %d ' ...
                             'points, from photon statistics on the rest.\n'], ...
                            numel(y), nAvg, reps, scatterWon, numel(y));
                end
            end
        end
    catch err
        if verbose
            fprintf(['rabiFitRobust: using the reduced signalParam errors -- could not ' ...
                     'rebuild them\n               from the individual averages (%s). The fit ' ...
                     'is unaffected; the\n               error bars may be optimistic.\n'], ...
                    err.message);
        end
    end
    if ~usedEnhanced && verbose
        fprintf('rabiFitRobust: %d taus, %d repeats, errors from signalParam.sterr.\n', ...
                numel(y), reps);
    end

    % ---- match up --------------------------------------------------------
    if isempty(t) || numel(t) ~= numel(y)
        error(['rabiFitRobust: a tau axis of %d points does not match %d data points. ' ...
               'AWGExpRabi rewrites tau inside LoadAWG, so read it from ' ...
               'mCurrentXAxisParam rather than the vector you assigned.'], numel(t), numel(y));
    end
    keep = isfinite(t) & isfinite(y);
    t = t(keep); y = y(keep); e = e(keep);
end

% ======================================================================
%  THE FIT
% ======================================================================

function o = fitCore(t, y, e, opts)
    [t, y, e] = tidy(t, y, e);
    o = struct('ok', false, 'why', '', 't', t, 'y', y, 'e', e, 'opts', opts);
    n = numel(t);
    if n < 12
        o.why = sprintf('only %d usable points; a frequency and a decay need more', n);
        return
    end
    w = 1./e.^2;
    dt = median(diff(t));
    fNyq = 1/(2*dt);
    fMax = opts.fMax; if isempty(fMax); fMax = 0.9*fNyq; end
    fMin = opts.fMin; if isempty(fMin); fMin = 0.5/(max(t) - min(t)); end
    lamMax = 6/(max(t) - min(t));

    % ---- the box each searched parameter lives in ------------------------
    % [f1, (f2), lam, q]. The defaults are the scan range for the frequencies, [0, 4*lamMax]
    % for the decay RATE and [0.3, 3] for q. The caller's limits and fixed values are laid over
    % them HERE, once, so that the periodogram, the grid and the polish all search the same box
    % -- a limit applied to the polish alone would let the scan hand it a seed outside the box,
    % which the polish then clips onto the wall and reports as a result. A fixed value gets a
    % zero-width box here AND is taken out of the optimiser's vector below.
    sp = opts.spec_;
    [f1Lo, f1Hi] = boxOf(sp.f1, fMin, fMax, 'f1', 'rabiFitRobust');
    f2Lo = fMin; f2Hi = fMax;
    if opts.nFreq == 2; [f2Lo, f2Hi] = boxOf(sp.f2, fMin, fMax, 'f2', 'rabiFitRobust'); end
    spLam = rateSpec(sp.T);
    [lamLo, lamHi] = boxOf(spLam, 0, 4*lamMax, 'T', 'rabiFitRobust');
    [qLo, qHi] = boxOf(sp.q, 0.3, 3, 'q', 'rabiFitRobust');

    % ---- (a) frequency scan ----------------------------------------------
    % Over f1's box: [fMin, fMax] unless limits.f1 says otherwise.
    fGrid = linspace(f1Lo, f1Hi, opts.nGrid);
    sse = inf(size(fGrid));
    for k = 1:numel(fGrid)
        sse(k) = sseOf(t, y, w, fGrid(k), 0, 1, opts);
    end
    o.periodogram = struct('f', fGrid, 'sse', sse);

    isMin = [false, sse(2:end-1) < sse(1:end-2) & sse(2:end-1) < sse(3:end), false];
    cand = find(isMin);
    if isempty(cand); [~, cand] = min(sse); end
    [~, ord] = sort(sse(cand));
    fCand = fGrid(cand(ord(1:min(5, numel(cand)))));
    % A START or a FIXED f1 replaces the candidates by that one value. This is the dialog's way
    % of saying "the periodogram ranked the wrong minimum first" -- a sub-harmonic, or an alias
    % when the tau step is too coarse -- and the polish then settles in the minimum nearest it.
    if sp.f1.isFixed || sp.f1.hasStart
        fCand = gridFor(NaN, sp.f1, f1Lo, f1Hi, false);
    end

    % ---- (b) decay rate and exponent -------------------------------------
    % opts.q has been folded into fixed.q, so gridFor returns it as the one-value axis.
    if isempty(opts.q); qList = [1 2]; else; qList = opts.q; end
    qList = gridFor(qList, sp.q, qLo, qHi, false);
    lamGrid = [0, logspace(log10(0.05*lamMax), log10(lamMax), 40)];
    lamGrid = gridFor(lamGrid, spLam, lamLo, lamHi, false);
    best = struct('sse', inf);
    for f0 = fCand
        for q0 = qList
            for lam = lamGrid
                s = sseOf(t, y, w, f0, lam, q0, opts);
                if s < best.sse
                    best = struct('sse', s, 'f', f0, 'lam', lam, 'q', q0);
                end
            end
        end
    end
    if ~isfinite(best.sse)
        o.why = 'no trial model produced a finite residual'; return
    end

    % second frequency, found the same way the first was: from the residual scan
    % (over f2's own box, which is fMin..fMax unless limits.f2 moves it; a start or fixed f2
    % replaces the scan)
    fs = best.f;
    if opts.nFreq == 2
        if sp.f2.isFixed || sp.f2.hasStart
            fs = [best.f, gridFor(NaN, sp.f2, f2Lo, f2Hi, false)];
        else
            fGrid2 = linspace(f2Lo, f2Hi, opts.nGrid);
            r = y - modelAt(t, y, w, best.f, best.lam, best.q, opts);
            sse2 = inf(size(fGrid2));
            for k = 1:numel(fGrid2)
                sse2(k) = sseOf(t, r, w, fGrid2(k), 0, 1, opts);
            end
            sse2(abs(fGrid2 - best.f) <= 0.15*best.f) = inf;
            [~, i2] = min(sse2);
            fs = [best.f, fGrid2(i2)];
        end
    end

    % ---- (c) polish -------------------------------------------------------
    % WHEN THERE IS NO DECAY, q DOES NOT EXIST. exp(-(0*t)^q) = 1 for every q, so the
    % derivative with respect to q is identically zero; and with q = 2 the derivative
    % with respect to lam also vanishes at lam = 0, since it goes as 2*lam*t^2. Both
    % parameters disappear together and the covariance is singular. So pin q = 1,
    % where d/dlam = -t is well behaved, and report q as undetermined.
    qFixed = false;
    if best.lam <= 1e-6*lamMax
        best.q = 1; qFixed = true;
    end
    nF = numel(fs);
    p0 = [fs, best.lam, best.q];
    if nF == 2
        lb = [f1Lo, f2Lo, lamLo, qLo];  ub = [f1Hi, f2Hi, lamHi, qHi];
        names = {'f1', 'f2', 'T', 'q'};
    else
        lb = [f1Lo, lamLo, qLo];        ub = [f1Hi, lamHi, qHi];
        names = {'f1', 'T', 'q'};
    end
    % HELD = the caller's fixed values (opts.q among them), and any limits drawn to zero width.
    % They come OUT of the optimiser's vector rather than sitting in a zero-width box: lmFit
    % clips its steps into the box but takes its Jacobian from unclipped probes, so a parameter
    % pinned only by its box keeps a live column in J'J and hands its variance to the others --
    % the old opts.q did exactly that. Taken out, it has no column and no variance.
    %
    % The no-decay pin below stays a BOX, as it always was: its column is zero there anyway, and
    % changing its mechanism would change every default fit whose seed found no decay.
    held = lb == ub;
    if qFixed && held(end) && p0(end) ~= sp.q.fixed && opts.verbose
        fprintf(['rabiFitRobust: q is pinned to 1, not the %g asked for: the seed found no decay, ' ...
                 'and with no decay q does not exist.\n'], sp.q.fixed);
    end
    if qFixed;            lb(end) = 1;     ub(end) = 1;     end
    opts.nFreq = nF;
    free = ~held;
    by = cell(1, numel(names));
    for k = 1:numel(names); by{k} = sp.(names{k}).by; end

    res = @(pf) sqrt(w) .* (y - modelFromP(t, y, w, withHeld(p0, free, pf), opts));
    [pf, Cf, chi2r, birge, ok, why] = lmFit(res, p0(free), lb(free), ub(free), n);
    if ~ok; o.why = why; return; end
    p = withHeld(p0, free, pf);

    % ---- one outlier pass, against a model that is already right ----------
    if opts.robust
        rr = (y - modelFromP(t, y, w, p, opts)) ./ e;
        cut = 4 * 1.4826 * median(abs(rr - median(rr)));
        keep = abs(rr - median(rr)) < max(cut, 3);
        if any(~keep) && sum(keep) > numel(p) + 8
            o.dropped = t(~keep);
            t = t(keep); y = y(keep); e = e(keep); w = w(keep);
            res = @(pf) sqrt(w) .* (y - modelFromP(t, y, w, withHeld(p0, free, pf), opts));
            [p2, C2, chi2r2, birge2, ok2] = lmFit(res, p(free), lb(free), ub(free), numel(y));
            if ok2; p = withHeld(p0, free, p2); Cf = C2; chi2r = chi2r2; birge = birge2; end
        end
    end
    % Back to the full vector. A held parameter carries NO variance: zero, not NaN, because these
    % entries are what the pulse times propagate through, and a held f must contribute nothing to
    % them rather than poison them. Its own reported error is set to NaN below.
    C = zeros(numel(p)); C(free, free) = Cf;

    % ---- assemble ---------------------------------------------------------
    [yhat, lin, X] = modelFromP(t, y, w, p, opts);
    fFit = p(1:nF); lam = p(nF+1); q = p(nF+2);

    Clin = pinv(X' * (w .* X)) * birge^2;
    if opts.linearDrift; iC = 1; iM = 2; iA = 3; else; iC = 1; iM = 0; iA = 2; end
    [A, phi, AErr, phiErr] = ampPhase(lin, Clin, iA);   % y ~ A cos(2 pi f t - phi)

    f1 = fFit(1);
    fErr = sqrt(max(C(1,1), 0));
    x0 = phi/(2*pi*f1);
    x0Err = sqrt((phiErr/(2*pi*f1))^2 + (phi*fErr/(2*pi*f1^2))^2);

    kFrac = [0.25 0.5 0.75];
    pulses = kFrac/f1 + x0;
    pulsesErr = zeros(1,3);
    for k = 1:3
        dfd = -kFrac(k)/f1^2 - phi/(2*pi*f1^2);
        dpd = 1/(2*pi*f1);
        pulsesErr(k) = sqrt((dfd*fErr)^2 + (dpd*phiErr)^2);
    end

    lamErr = sqrt(max(C(nF+1, nF+1), 0));
    resolved = isfinite(lamErr) && lam > 2*lamErr && lam > 0;
    o.Tlower = 1/max(lam + 2*max(lamErr, 0), eps);

    o.ok = true;
    o.f = f1; o.fErr = fErr;
    o.decayResolved = resolved;
    if resolved
        o.T = 1/lam; o.TErr = lamErr/lam^2;
    else
        o.T = o.Tlower; o.TErr = Inf;
    end
    o.lambda = lam; o.lambdaErr = lamErr;
    o.q = q; o.qFixed = qFixed;
    o.amplitude = A;   o.amplitudeErr = AErr;
    o.contrast = 2*A;  o.contrastErr = 2*AErr;
    o.x0 = x0;         o.x0Err = x0Err;
    o.centre = lin(iC); o.centreErr = sqrt(max(Clin(iC,iC), 0));
    o.slope = 0; if iM; o.slope = lin(iM); end
    o.pulses = pulses; o.pulsesErr = pulsesErr;
    o.chi2Reduced = chi2r; o.birge = birge;
    o.linCoeffs = lin; o.fAll = fFit;
    o.model = yhat; o.resid = y - yhat;
    o.t = t; o.y = y; o.e = e;
    if nF == 2
        o.f2 = fFit(2); o.f2Err = sqrt(max(C(2,2), 0));
        o.amplitude2 = hypot(lin(iA+2), lin(iA+3));
        [~, o.phase2, o.amplitude2Err, o.phase2Err] = ampPhase(lin, Clin, iA+2);
    end

    % ---- the rest of the parameter table ----------------------------------
    % The drift is measured from tbar, the mean of the FITTED t, and curveAt has to use the same
    % tbar: designMatrix used to take the mean of whatever t it was handed, so the curve drawn on
    % a grid whose mean differs from the data's (a non-uniform tau, or the window evaluating
    % beyond the sweep) was shifted by drift*(the difference).
    o.tbar = mean(t);
    o.phase = phi; o.phaseErr = phiErr;
    o.slopeErr = NaN; if iM; o.slopeErr = sqrt(max(Clin(iM,iM), 0)); end
    o.qErr = sqrt(max(C(nF+2, nF+2), 0));
    if qFixed; o.qErr = NaN; end
    % HELD parameters are the caller's values, exactly, with no error bar. Their zero variance
    % has already done its job in the propagation above.
    o.TFixed = held(nF+1);
    if held(1); o.fErr = NaN; end
    if nF == 2 && held(2); o.f2Err = NaN; end
    if held(nF+2); o.qErr = NaN; end
    if o.TFixed
        if sp.T.isFixed; o.T = sp.T.fixed; else; o.T = 1/lam; end
        o.TErr = NaN; o.Tlower = NaN; o.lambdaErr = NaN; o.decayResolved = false;
    end
    o.search = struct('names', {names}, 'lo', lb, 'hi', ub, 'seed', p0, 'held', held, ...
                      'by', {by});

    o.pointsPerPeriod = (1/f1)/median(diff(t));
    o.periodsSpanned  = (max(t) - min(t))*f1;
    o.fNyquist = fNyq;
    rw = o.resid ./ e;
    o.residAutocorr = sum(rw(1:end-1).*rw(2:end)) / max(sum(rw.^2), eps);

    % R^2, the plain coefficient of determination, because it is the number people read
    % at a glance. It is reported alongside reduced chi2 rather than instead of it: R^2
    % says how much of the variation the model captures, chi2 says whether the residuals
    % are consistent with the error bars. A Rabi with good contrast lands at R^2 > 0.99
    % while a model that is the wrong SHAPE can still score well there -- so the title
    % carries both, and residAutocorr is the one that catches a wrong shape.
    ssRes = sum(o.resid.^2);
    ssTot = sum((y - mean(y)).^2);
    o.r2 = 1 - ssRes/max(ssTot, eps);
    wR = 1./e.^2;
    o.r2Weighted = 1 - sum(wR.*o.resid.^2) / max(sum(wR.*(y - sum(wR.*y)/sum(wR)).^2), eps);
    o.B1equiv = f1/2.8025;
end

function [X, E] = designMatrix(t, f, lam, q, opts, tbar)
% tbar is where the drift is measured from. The fit passes nothing and gets the mean of the t it
% is fitting; curveAt and the envelopes pass the FIT's tbar, so a curve evaluated on any other
% grid is the same curve.
    t = t(:);
    if nargin < 6 || isempty(tbar); tbar = mean(t); end
    E = exp(-(max(lam, 0)*max(t, 0)).^q);
    X = ones(numel(t), 1);
    if opts.linearDrift; X = [X, t - tbar]; end
    for k = 1:numel(f)
        X = [X, E.*cos(2*pi*f(k)*t), E.*sin(2*pi*f(k)*t)];                  %#ok<AGROW>
    end
end

function s = sseOf(t, y, w, f, lam, q, opts)
% Weighted residual with the linear block PROFILED OUT -- solved, not searched. This
% is what makes an exhaustive frequency scan affordable.
    X = designMatrix(t, f, lam, q, opts);
    sw = sqrt(w(:));
    A = X .* sw; b = y(:) .* sw;
    M = A'*A;
    if ~all(isfinite(M(:))) || rcond(M) < 1e-14; s = inf; return; end
    r = b - A*(M \ (A'*b));
    s = sum(r.^2);
end

function [yhat, lin, X] = modelAt(t, y, w, f, lam, q, opts)
    X = designMatrix(t, f, lam, q, opts);
    sw = sqrt(w(:));
    lin = (X .* sw) \ (y(:) .* sw);
    yhat = X*lin;
end

function [yhat, lin, X] = modelFromP(t, y, w, p, opts)
    nF = opts.nFreq;
    [yhat, lin, X] = modelAt(t, y, w, p(1:nF), p(nF+1), p(nF+2), opts);
end

function [p, C, chi2r, birge, ok, why] = lmFit(resFun, p0, lb, ub, nData)
% Levenberg-Marquardt, numerical Jacobian, column-scaled, with the covariance kept.
% Hand-rolled for the same reason as esrFitRobust: the covariance is the output
% that matters and neither confint nor the Optimization Toolbox provides it here.
    ok = false; why = ''; chi2r = NaN; birge = 1;
    p = p0(:)';  nP = numel(p);
    C = inf(nP);
    r = resFun(p);
    if any(~isfinite(r)); why = 'the initial model is not finite'; return; end
    cost = sum(r.^2);
    lambda = 1e-3; step = zeros(nP, 1); J = zeros(numel(r), nP);
    for iter = 1:200
        for j = 1:nP
            h = max(1e-6*abs(p(j)), 1e-9);
            pp = p; pp(j) = pp(j) + h;
            rj = resFun(pp);
            if any(~isfinite(rj)); rj = r; end
            J(:, j) = (rj(:) - r(:))/h;
        end
        H = J'*J; g = J'*r(:);
        % A parameter the model does not depend on gives a ZERO Jacobian column, and
        % then the step solve fails. That is not a numerical accident, it is the data
        % saying the parameter is not measurable -- so step only in the subspace that
        % IS constrained and let the rest keep their values and infinite errors.
        dh = sqrt(diag(H))';
        act = dh > 1e-10*max(dh);
        if ~any(act); break; end
        sc = sqrt(max(diag(H), eps));
        Ds = diag(1./sc);
        improved = false;
        for tryLambda = 1:12
            Hs = Ds(act,act)*H(act,act)*Ds(act,act) + lambda*eye(sum(act));
            stepA = -Ds(act,act)*(Hs \ (Ds(act,act)*g(act)));
            step = zeros(nP, 1); step(act) = stepA;
            pTry = min(max(p + step(:)', lb), ub);
            rTry = resFun(pTry);
            if all(isfinite(rTry)) && sum(rTry.^2) < cost
                p = pTry; r = rTry; cost = sum(r.^2);
                lambda = max(lambda/3, 1e-9); improved = true; break
            end
            lambda = lambda*4;
        end
        if ~improved || norm(step) < 1e-12; break; end
    end
    dof = max(nData - nP, 1);
    chi2r = cost/dof;
    birge = max(sqrt(chi2r), 0.05);         % two-sided, floored: refusing to scale
                                            % DOWN is not conservative, it is useless
    H = J'*J;
    dh = sqrt(diag(H))';
    act = dh > 1e-10*max(dh);
    if any(act)
        Ha = H(act, act);
        if rcond(Ha + 1e-14*eye(sum(act))) < 1e-14
            why = 'the covariance is singular on the constrained subspace -- two parameters are doing one job';
            return
        end
        C(act, act) = inv(Ha) * birge^2;
    end
    ok = true;
end

function [t, y, e] = tidy(t, y, e)
    t = t(:); y = y(:);
    if isempty(e); e = ones(size(y)); else; e = e(:); end
    if numel(e) ~= numel(y); e = ones(size(y)); end
    good = isfinite(t) & isfinite(y);
    t = t(good); y = y(good); e = e(good);
    ok = isfinite(e) & e > 0;
    if any(ok); e(~ok) = median(e(ok)); else; e = ones(size(y)); end
    [t, i] = sort(t); y = y(i); e = e(i);
end

% ======================================================================
%  REPORTING
% ======================================================================

function showReport(o)
    fprintf('\n=== rabiFitRobust ===\n');
    if heldIn(o, 'f1')
        fprintf('  Rabi frequency   %.4f MHz  (FIXED by the caller, not fitted)\n', o.f);
    else
        fprintf('  Rabi frequency   %.4f +/- %.4f MHz\n', o.f, o.fErr);
    end
    fprintf('  contrast         %.3f +/- %.3f %%\n', 100*o.contrast, 100*o.contrastErr);
    fprintf('  x0 (RabiX0)      %+.2f +/- %.2f ns\n', 1e3*o.x0, 1e3*o.x0Err);
    fprintf('  pi/2, pi, 3pi/2  [%.1f %.1f %.1f] +/- [%.1f %.1f %.1f] ns\n', ...
            1e3*o.pulses, 1e3*o.pulsesErr);
    if isfield(o, 'TFixed') && o.TFixed
        fprintf('  decay T          %.3f us  (FIXED by the caller, not fitted),  exponent q = %.2f\n', ...
                o.T, o.q);
    elseif o.decayResolved
        fprintf('  decay T          %.3f +/- %.3f us,  exponent q = %.2f\n', o.T, o.TErr, o.q);
    else
        fprintf('  decay T          NOT RESOLVED. T > %.2f us at 2 sigma.\n', o.Tlower);
        fprintf('                   The oscillation does not measurably decay across this\n');
        fprintf('                   sweep, so any single value of T would be invented. The\n');
        fprintf('                   envelope needs a longer tau to be seen at all.\n');
        if o.qFixed
            fprintf('                   q was pinned to 1: with no decay the envelope shape is\n');
            fprintf('                   unmeasurable, so q is not a parameter here.\n');
        end
    end
    fprintf('  R^2              %.5f   (weighted %.5f)\n', o.r2, o.r2Weighted);
    fprintf('  reduced chi2     %.2f  (parameter errors scaled %.2fx)\n', o.chi2Reduced, o.birge);
    fprintf('  sampling         %.1f points/period, %.1f periods spanned, Nyquist %.1f MHz\n', ...
            o.pointsPerPeriod, o.periodsSpanned, o.fNyquist);
    if o.pointsPerPeriod < 5
        fprintf('  *** fewer than 5 points per period -- the frequency may be an alias.\n');
    end
    if o.periodsSpanned < 2
        fprintf('  *** fewer than 2 periods spanned -- a frequency is not really measured here.\n');
    end
    if o.f > 0.7*o.fNyquist
        fprintf('  *** within 30%% of Nyquist. Halve the tau step before believing this.\n');
    end
    fprintf('  resid autocorr   %+.2f  ', o.residAutocorr);
    if abs(o.residAutocorr) > 0.4
        fprintf('<- STRUCTURED, one frequency is the wrong model.\n');
        fprintf('                   Try opts.nFreq = 2. 14N hyperfine sits 2.16 MHz away, and\n');
        fprintf('                   a field off the <111> axis drives more than one orientation.\n');
    else
        fprintf('(structureless, so one frequency describes the data)\n');
    end
    if isfield(o, 'f2')
        fprintf('  second frequency %.4f +/- %.4f MHz, amplitude ratio %.2f\n', ...
                o.f2, o.f2Err, o.amplitude2/o.amplitude);
    end
    % The caller's held values, and anything resting on a side of its box: neither is a
    % measurement, and the second is how this file came to exist (13.50000 MHz = 1.5 x 9).
    if isfield(o, 'params'); reportHeld(o.params); end
    if isfield(o, 'dropped') && ~isempty(o.dropped)
        fprintf('  dropped %d point(s) at 4 sigma from the fitted curve: %s us\n', ...
                numel(o.dropped), num2str(o.dropped(:)', '%.3f '));
    end
    if isfield(o, 'SNR')
        fprintf('  SNR/sqrt(n)      %.3f\n', o.SNR);
    end
    fprintf('  B1 equivalent    %.3f G  (f/gamma; a convention factor of order 1 applies\n', o.B1equiv);
    fprintf('                   and cancels when B1 is compared across frequencies)\n');
end

function showPlots(o)
% ONE axes by default. showResid and showScan add panels, both off unless asked. The look
% comes from fitStyle, shared with esrFitRobust and ramseyFitRobust, so the three figures
% cannot drift apart -- which they had: this file drew its fit in ORANGE and Ramsey drew its
% in black, and orange is needed for a second data series the moment there is one.
    S = fitStyle();
    tf = linspace(min(o.t), max(o.t), 2000)';
    yf = rabiCurveAt(o, tf)';

    fig = S.newFigure('Rabi', o.opts.showResid);
    if o.opts.showResid
        axM = S.axes(subplot(4, 1, 1:3));
    else
        axM = S.axes(fig);
    end

    H = []; L = {};
    bad = [];
    if isfield(o, 'dropped') && ~isempty(o.dropped)
        [~, bad] = min(abs(o.t(:) - o.dropped(:)'), [], 1);   % nearest index per dropped tau
    end
    H(end+1) = S.data(axM, o.t, o.y, o.e, S.col.s1, '', true, bad);
    L{end+1} = 'measured';
    % THE ENVELOPES, from the same function the experiment window calls, so the two cannot
    % disagree about which lines exist. Drawn before the fit so the fit sits on top of them;
    % listed after it in the legend. Each is there only when the amplitude it outlines is
    % measured -- see rabiEnvelopesAt.
    Env = rabiEnvelopesAt(o, tf');
    hEnv = zeros(1, numel(Env)); envVals = [];
    for k = 1:numel(Env)
        hEnv(k) = S.envelope(axM, tf', Env(k).hi, Env(k).lo, Env(k).style);
        envVals = [envVals; Env(k).hi(:); Env(k).lo(:)];                    %#ok<AGROW>
    end
    H(end+1) = S.model(axM, tf, yf);                   L{end+1} = 'fit';
    for k = 1:numel(Env)
        H(end+1) = hEnv(k); L{end+1} = Env(k).name;                        %#ok<AGROW>
    end
    if isfield(o, 'dropped') && ~isempty(o.dropped)
        yd = interp1(o.t, o.y, o.dropped, 'nearest', 'extrap');
        H(end+1) = S.flag(axM, o.dropped, yd);
        L{end+1} = sprintf('%d dropped', numel(o.dropped));
    end

    ylabel(axM, yLabelOf(o, S), 'Color', S.col.ink2);
    if ~o.opts.showResid
        xlabel(axM, 'pulse duration \tau  (\mus)', 'Color', S.col.ink2);
    end
    keepMask = true(1, numel(o.t)); keepMask(bad) = false;
    S.focus(axM, [yf(:); reshape(o.y(keepMask), [], 1); envVals]);
    S.tight(axM, o.t); S.headroom(axM, 0.28);
    S.legend(axM, H, L);
    S.title(axM, rabiTitle(o));

    if o.opts.showResid
        axR = S.axes(subplot(4, 1, 4));
        S.zeroLine(axR, [min(o.t) max(o.t)]);
        S.resid(axR, o.t, o.resid ./ max(o.e, eps), S.col.s1);
        xlabel(axR, 'pulse duration \tau  (\mus)', 'Color', S.col.ink2);
        ylabel(axR, 'residual / \sigma', 'Color', S.col.ink2);
        S.tight(axR, o.t);
        S.title(axR, sprintf('\\chi^2_\\nu = %.2f, lag-1 autocorr %+.2f', ...
                             o.chi2Reduced, o.residAutocorr));
    end

    if o.opts.showScan
        f2 = S.newFigure('Rabi: frequency scan');
        ax2 = S.axes(f2);
        % o.periodogram is a STRUCT with .f and .sse, not a two-column matrix. Indexing it
        % as o.periodogram(:,1) raised "out of bound 1 (dimensions are 1x1)" -- caught by the
        % stubbed-graphics smoke test rather than on the setup, which is the point of having
        % one: showScan is off by default, so this would have sat here until the first time
        % somebody turned it on to debug something else.
        plot(ax2, o.periodogram.f, o.periodogram.sse, '-', 'LineWidth', 1.4, ...
             'Color', S.col.s1);
        for k = 1:numel(o.fAll)
            plot(ax2, [o.fAll(k) o.fAll(k)], ylim(ax2), '--', 'Color', S.col.flag, ...
                 'LineWidth', 1.2);
        end
        xlabel(ax2, 'trial frequency  (MHz)', 'Color', S.col.ink2);
        ylabel(ax2, 'weighted residual', 'Color', S.col.ink2);
        S.title(ax2, sprintf('dashed = fitted %s MHz', ...
                             strjoin(cellstr(num2str(o.fAll(:), '%.3f'))', ', ')));
    end
end

function yf = rabiCurveAt(o, tt)
% The fitted curve at any tau, as one row -- what showPlots draws. The drift is measured from the
% FIT's tbar, not from the mean of tt; see designMatrix.
    op = o.opts; op.nFreq = numel(o.fAll);
    tb = []; if isfield(o, 'tbar'); tb = o.tbar; end
    Xf = designMatrix(tt(:), o.fAll, o.lambda, o.q, op, tb);
    yf = reshape(Xf*o.linCoeffs, 1, []);
end

function yf = rabiWithoutAt(o, tt, keys)
% The fitted curve with the second frequency's terms set to zero ('freq2'). The model is linear
% in each frequency's (a_k, b_k), so this is exact: the rest of the fit is untouched.
    if ischar(keys); keys = {keys}; end
    op = o.opts; op.nFreq = numel(o.fAll);
    tb = []; if isfield(o, 'tbar'); tb = o.tbar; end
    Xf = designMatrix(tt(:), o.fAll, o.lambda, o.q, op, tb);
    lin = o.linCoeffs(:);
    if any(strcmp(keys, 'freq2')) && numel(o.fAll) >= 2
        iA = 2 + double(logical(op.linearDrift));      % first column of the first frequency
        lin(iA + 2 : iA + 3) = 0;                       % (a_2, b_2)
    end
    yf = reshape(Xf*lin, 1, []);
end

function E = rabiEnvelopesAt(o, tt)
%RABIENVELOPESAT The envelope lines, as data: E(k).name, .hi, .lo (one row each, numel(tt)
%columns -- the row rabiCurveAt returns) and .style for fitStyle's S.envelope.
%
% The model is  base(t) + D(t) * SUM_k A_k cos(2 pi f_k t - phi_k),  with base the baseline and
% drift and D = exp(-(lam t)^q). Two outlines follow from it, and they answer different
% questions:
%
%   'decay'  base +/- D * SUM_k A_k. The decay of the whole fringe: the most the oscillation can
%            reach at each t. With one frequency it touches every extremum of the curve.
%
%   'beat'   base +/- D * |SUM_k A_k exp(i(2 pi f_k t - phi_k))|, nFreq = 2 only. The magnitude
%            of the ANALYTIC signal, so the slow beat of the two lines -- 14N hyperfine sits 2.16
%            MHz away, and an off-axis field drives two orientations. It touches the curve at
%            the extrema of the fast oscillation and pinches where the two lines are out of
%            phase, and it touches the decay envelope where they are in phase.
%
% The amplitudes and phases come from the linear block, a_k cos + b_k sin, as A_k = hypot(a_k,
% b_k) and phi_k = atan2(b_k, a_k) -- the same convention as out.phase.
%
% AN ENVELOPE IS DRAWN ONLY WHEN ITS AMPLITUDE IS MEASURED: contrastErr < 0.5*contrast for the
% decay, and the same test on the second amplitude for the beat. Otherwise the outline is a
% confident-looking curve drawn from a number the noise chose -- the drawIt comments in the echo
% fit make the same call for the same reason.
    E = struct('name', {}, 'hi', {}, 'lo', {}, 'style', {});
    if ~(isfinite(o.contrastErr) && o.contrastErr < 0.5*o.contrast); return; end
    tt = reshape(tt, 1, []);
    lin = o.linCoeffs(:);
    nF = numel(o.fAll);
    if o.opts.linearDrift
        iA = 3; base = lin(1) + lin(2)*(tt - o.tbar);
    else
        iA = 2; base = lin(1) + zeros(size(tt));
    end
    D = exp(-(max(o.lambda, 0)*max(tt, 0)).^o.q);
    A = zeros(1, nF); ph = zeros(1, nF);
    for k = 1:nF
        a = lin(iA + 2*k - 2); b = lin(iA + 2*k - 1);
        A(k) = hypot(a, b); ph(k) = atan2(b, a);
    end

    if isfield(o, 'TFixed') && o.TFixed
        what = sprintf('T = %.3g \\mus (fixed)', o.T);
    elseif o.lambda <= 0
        what = 'no decay';
    elseif o.decayResolved
        what = sprintf('T = %.3g \\mus', o.T);
    else
        what = sprintf('T > %.3g \\mus', o.Tlower);
    end
    m = sum(A) * D;
    E(end+1) = struct('name', ['decay envelope, ' what], 'hi', base + m, 'lo', base - m, ...
                      'style', 'decay');

    if nF == 2 && isfield(o, 'amplitude2Err') && isfinite(o.amplitude2Err) && ...
            o.amplitude2Err < 0.5*o.amplitude2
        Z = A(1)*exp(1i*(2*pi*o.fAll(1)*tt - ph(1))) + A(2)*exp(1i*(2*pi*o.fAll(2)*tt - ph(2)));
        m = abs(Z) .* D;
        E(end+1) = struct('name', sprintf('beat envelope, |f_1 - f_2| = %.3g MHz', ...
                                          abs(o.fAll(1) - o.fAll(2))), ...
                          'hi', base + m, 'lo', base - m, 'style', 'beat');
    end
end

function s = yLabelOf(o, S)
    s = S.yLabel;
    if isfield(o.opts, 'yLabel') && ~isempty(o.opts.yLabel); s = o.opts.yLabel; end
end

function T = rabiTitle(o)
% A held parameter says "(fixed)" where its error bar would be -- a value the caller chose must
% not be read as one the data chose. Held parameters the title does not otherwise show (q, f2)
% get one "fixed:" entry at the end.
    if heldIn(o, 'f1')
        fs = sprintf('f = %.3f MHz (fixed)', o.f);
    else
        fs = sprintf('f = %.3f \\pm %.3f MHz', o.f, o.fErr);
    end
    a = sprintf(['\\pi = %.1f \\pm %.1f ns     %s     ' ...
                 'contrast = %.2f \\pm %.2f %%'], ...
                1e3*o.pulses(2), 1e3*o.pulsesErr(2), fs, ...
                100*o.contrast, 100*o.contrastErr);
    ceil0 = 1 - sum(o.e.^2)/max(sum((o.y - mean(o.y)).^2), eps);
    if isfield(o, 'TFixed') && o.TFixed
        ts = sprintf('T = %.2f \\mus (fixed)', o.T);
    else
        ts = sprintf('T = %.2f \\mus', o.T);
    end
    bits = {ts, ...
            sprintf('\\chi^2_\\nu = %.2f', o.chi2Reduced), ...
            sprintf('R^2 = %.3f of %.3f', o.r2, ceil0), ...
            sprintf('resid acf %+.2f', o.residAutocorr)};
    more = {};
    if isfield(o, 'f2') && heldIn(o, 'f2'); more{end+1} = sprintf('f_2 = %.3f MHz', o.f2); end
    if heldIn(o, 'q');                      more{end+1} = sprintf('q = %.3g', o.q);       end
    if ~isempty(more); bits{end+1} = ['fixed: ' strjoin(more, ', ')]; end
    T = {a, strjoin(bits, '     |     ')};
end

% ======================================================================
%  THE PARAMETER TABLE AND THE FORMULA, for the experiment window
% ======================================================================

function P = rabiParams(o)
%RABIPARAMS One row per reported parameter, headline first, every row with every field.
%
% The searched parameters (f1, f2, T, q) carry their box, their seed and whether they were held;
% the linear ones (baseline, drift, amplitudes, phases) and the derived ones (the pulse times,
% the contrast, x0, the rate) carry NaN there and settable = false. Every value is the out field
% it mirrors, unchanged -- the dialog and the struct must never disagree about a number.
%
% T is the one with a wrinkle: the optimiser searched the RATE lam = 1/T, so its box and seed are
% converted here, with the sides swapped (the slowest rate is the longest time) and lam = 0
% shown as T = Inf. A rate resting on 0 is a T at its UPPER bound: no decay within the box.
    s = o.search; nF = numel(o.fAll);
    iL = nF + 1; iQ = nF + 2;
    P = noParams();

    P(end+1) = prow('f1', 'f_1', 'MHz', o.f, o.fErr, s.lo(1), s.hi(1), s.seed(1), ...
                    s.held(1), true, 'nonlinear', nlNote(o.f, s.lo(1), s.hi(1), s.held(1), s.by{1}));
    P(end+1) = prow('piTime', 't_\pi', 'us', o.pulses(2), o.pulsesErr(2), NaN, NaN, NaN, ...
                    false, false, 'derived', '0.5/f1 + x0');
    P(end+1) = prow('contrast', 'contrast', '', o.contrast, o.contrastErr, NaN, NaN, NaN, ...
                    false, false, 'derived', 'peak to peak of the f1 term (2*amp1), a fraction');

    % T, from the rate
    if s.held(iL)
        Tlo = o.T; Thi = o.T; Tseed = o.T;
        note = nlNote(NaN, NaN, NaN, true, s.by{iL});
    else
        Tlo = 1/s.hi(iL); Thi = 1/s.lo(iL); Tseed = 1/s.seed(iL);
        switch boundNote(o.lambda, s.lo(iL), s.hi(iL))      % the rate's side is T's other side
            case 'at lower bound'; note = 'at upper bound';
            case 'at upper bound'; note = 'at lower bound';
            otherwise;             note = '';
        end
        if ~o.decayResolved
            note = joinNotes(note, sprintf('not resolved: T > %.3g us at 2 sigma', o.Tlower));
        end
    end
    P(end+1) = prow('T', 'T', 'us', o.T, o.TErr, Tlo, Thi, Tseed, s.held(iL), true, ...
                    'nonlinear', note);

    if nF == 2
        P(end+1) = prow('f2', 'f_2', 'MHz', o.f2, o.f2Err, s.lo(2), s.hi(2), s.seed(2), ...
                        s.held(2), true, 'nonlinear', nlNote(o.f2, s.lo(2), s.hi(2), s.held(2), s.by{2}));
    end
    if o.qFixed
        qNote = 'pinned to 1: no decay, so q does not exist';
    else
        qNote = nlNote(o.q, s.lo(iQ), s.hi(iQ), s.held(iQ), s.by{iQ});
    end
    P(end+1) = prow('q', 'q', '', o.q, o.qErr, s.lo(iQ), s.hi(iQ), s.seed(iQ), ...
                    s.held(iQ) || o.qFixed, true, 'nonlinear', qNote);

    P(end+1) = prow('piHalfTime', 't_{\pi/2}', 'us', o.pulses(1), o.pulsesErr(1), NaN, NaN, NaN, ...
                    false, false, 'derived', '0.25/f1 + x0');
    P(end+1) = prow('threePiHalfTime', 't_{3\pi/2}', 'us', o.pulses(3), o.pulsesErr(3), ...
                    NaN, NaN, NaN, false, false, 'derived', '0.75/f1 + x0');
    P(end+1) = prow('x0', 'x_0', 'us', o.x0, o.x0Err, NaN, NaN, NaN, false, false, 'derived', ...
                    'phase1/(2*pi*f1)');

    P(end+1) = prow('baseline', 'c', '', o.centre, o.centreErr, NaN, NaN, NaN, false, false, ...
                    'linear', '');
    if o.opts.linearDrift
        P(end+1) = prow('drift', 'm', '1/us', o.slope, o.slopeErr, NaN, NaN, NaN, false, false, ...
                        'linear', sprintf('slope about tbar = %.4g us', o.tbar));
    end
    P(end+1) = prow('amp1', 'A_1', '', o.amplitude, o.amplitudeErr, NaN, NaN, NaN, false, false, ...
                    'linear', 'half-amplitude of the f1 term at t = 0');
    P(end+1) = prow('phase1', '\phi_1', 'rad', o.phase, o.phaseErr, NaN, NaN, NaN, false, false, ...
                    'linear', '');
    if nF == 2
        P(end+1) = prow('amp2', 'A_2', '', o.amplitude2, o.amplitude2Err, NaN, NaN, NaN, ...
                        false, false, 'linear', 'half-amplitude of the f2 term at t = 0');
        P(end+1) = prow('phase2', '\phi_2', 'rad', o.phase2, o.phase2Err, NaN, NaN, NaN, ...
                        false, false, 'linear', '');
    end
    P(end+1) = prow('lam', '\lambda', '1/us', o.lambda, o.lambdaErr, NaN, NaN, NaN, false, ...
                    false, 'derived', 'the decay rate the optimiser searched, 1/T');
end

function F = rabiFormula(o)
%RABIFORMULA The model in plain text, in the parameter table's names.
    nF = numel(o.fAll);
    osc = 'amp1*cos(2*pi*f1*t - phase1)';
    if nF == 2; osc = ['[' osc ' + amp2*cos(2*pi*f2*t - phase2)]']; end
    base = 'baseline';
    if o.opts.linearDrift; base = 'baseline + drift*(t - tbar)'; end
    searched = 'f1, T (as the rate lam = 1/T), q';
    if nF == 2; searched = 'f1, f2, T (as the rate lam = 1/T), q'; end
    F = {['y(t) = ' base ' + exp(-(t/T)^q) * ' osc], ...
         sprintf('t in us, f in MHz; tbar = %.6g us, the mean fitted t', o.tbar), ...
         ['searched: ' searched '. Solved by weighted least squares at every trial: ' ...
          'baseline, drift, amp_k, phase_k (as a_k*cos + b_k*sin)'], ...
         'contrast = 2*amp1;  x0 = phase1/(2*pi*f1);  piHalfTime, piTime, threePiHalfTime = (0.25, 0.5, 0.75)/f1 + x0', ...
         'lam = 1/T; lam = 0 is no decay (T = Inf), and then q does not exist and is pinned to 1'};
    if ~o.opts.linearDrift; F{2} = 't in us, f in MHz'; end
end

% ======================================================================
%  START, LIMITS, FIXED
% ======================================================================
% The same block sits in echoFitRobust and t1FitRobust (each file is self-contained on purpose).

function names = rabiSettable(nFreq)
% Only the NONLINEAR parameters an optimiser searches. f2 exists only with two frequencies.
    if isequal(nFreq, 2); names = {'f1', 'f2', 'T', 'q'}; else; names = {'f1', 'T', 'q'}; end
end

function v = rabiValid()
% [smallest, largest, Inf allowed] for a start or fixed value; all four are positive. T = Inf is
% "no decay" and is a legitimate thing to hold.
    v = struct('f1', [0 Inf 0], 'f2', [0 Inf 0], 'T', [0 Inf 1], 'q', [0 Inf 0]);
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
% unknown option: struct('t2', 40) quietly ignored gives a plausible fit from the automatic seed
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
% An older option that already holds a parameter (opts.q here, pFixed and the revival options
% elsewhere) is the SAME request as fixed.<name>, and is folded into it so that one place decides
% what is held. Both given and disagreeing: fixed wins, and says so -- always printed, verbose or
% not, because two settings that contradict each other are a mistake somebody wants to hear about.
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

function [lo, hi] = boxOf(s, lo0, hi0, name, who)
% One parameter's box: the default sides, with the caller's limits laid over them, or a
% zero-width box at a held value.
    if s.isFixed; lo = s.fixed; hi = s.fixed; return; end
    lo = lo0; hi = hi0;
    if ~isnan(s.lo); lo = s.lo; end
    if ~isnan(s.hi); hi = s.hi; end
    if lo > hi
        error(['%s: limits.%s leaves an empty box once the default fills its NaN side ' ...
               '(%g to %g in the searched coordinate).'], who, name, lo, hi);
    end
end

function s = rateSpec(sT)
% The decay TIME the caller thinks in, as the RATE the optimiser searches: lam = 1/T. Reciprocals
% swap the sides of a box -- the longest T is the slowest rate -- and T = Inf is lam = 0, no decay
% at all, which the rate grid has always contained and the T axis never could. NaN stays NaN
% ("keep the default"), 1/Inf = 0 and 1/0 = Inf, so every case falls out of the arithmetic.
    s = sT;
    s.start = 1/sT.start; s.fixed = 1/sT.fixed;
    s.lo = 1/sT.hi;       s.hi = 1/sT.lo;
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

function p = withHeld(p, free, pf)
% The full parameter vector from the optimiser's free coordinates; held ones keep their values.
    p(free) = pf;
end

function [A, phi, AErr, phiErr] = ampPhase(lin, Clin, iA)
% Amplitude and phase of a_k cos + b_k sin, with errors from the linear block's covariance:
% a cos(x) + b sin(x) = A cos(x - phi), A = hypot(a, b), phi = atan2(b, a). A non-finite
% covariance gives NaN errors rather than a product that throws.
    a1 = lin(iA); b1 = lin(iA+1);
    A = hypot(a1, b1);
    phi = mod(atan2(b1, a1) + pi, 2*pi) - pi;
    Cab = Clin(iA:iA+1, iA:iA+1);
    if ~all(isfinite(Cab(:))); AErr = NaN; phiErr = NaN; return; end
    dA   = [a1, b1] / max(A, eps);
    dphi = [-b1, a1] / max(A^2, eps);
    AErr   = sqrt(max(dA*Cab*dA', 0));
    phiErr = sqrt(max(dphi*Cab*dphi', 0));
end

function tf = heldIn(o, name)
% Was this searched parameter held by the caller?
    tf = false;
    if ~isfield(o, 'search'); return; end
    k = find(strcmp(o.search.names, name), 1);
    if ~isempty(k); tf = o.search.held(k); end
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
% its box. A value resting on its own bound is the box talking, not the data -- the failure this
% file was written against. A side at zero is judged against a thousandth of the box width.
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

function s = joinNotes(a, b)
    if isempty(a); s = b; elseif isempty(b); s = a; else; s = [a '; ' b]; end
end

function reportHeld(P)
% The rows a reader must not mistake for measurements: the caller's held values, and fitted
% values resting on a side of their box.
    for i = 1:numel(P)
        r = P(i);
        if r.fixed
            fprintf('  held             %s = %.6g %s  (%s: not fitted, no error bar)\n', ...
                    r.name, r.value, r.unit, r.note);
        elseif ~isempty(strfind(r.note, 'bound'))                         %#ok<STREMP>
            fprintf('  *** %s = %.6g %s is %s of [%.4g, %.4g]: the box set it, not the data.\n', ...
                    r.name, r.value, r.unit, r.note, r.lo, r.hi);
        end
    end
end

function o = withDefaults(o, d, who)
% Fill in the defaults, and REFUSE an unknown field name.
%
% The usual version silently ignores anything it does not recognise, which turns
% struct('nfreq', 2) into a single-frequency fit that looks entirely reasonable and is
% answering a different question. A misspelled option should be an error, not a
% surprise, so this one lists the valid names when it finds a stray.
%
% A field present but EMPTY takes the default, so struct('q', []) means "search q"
% rather than "q is nothing".
    if ~exist('who', 'var'); who = 'options'; end
    if isempty(o); o = struct(); end
    known = fieldnames(d);
    given = fieldnames(o);
    bad = given(~ismember(given, known));
    if ~isempty(bad)
        error('%s: unknown option "%s". Valid options are: %s.', ...
              who, bad{1}, strjoin(known', ', '));
    end
    for i = 1:numel(known)
        if ~isfield(o, known{i}) || isempty(o.(known{i}))
            o.(known{i}) = d.(known{i});
        end
    end
end

function P = rabiPanels(o)
% The panels under the fit, as data (fitStyle PANELS): the residuals and the frequency scan,
% the same as showPlots' showResid panel and showScan figure. The experiment window draws them.
    S = fitStyle();
    P = S.residPanel(o.t, reshape(o.resid ./ max(o.e, eps), 1, []), {''}, [], ...
        sprintf('\chi^2_\nu = %.2f, lag-1 autocorr %+.2f', o.chi2Reduced, o.residAutocorr), ...
        'pulse duration \tau  (\mus)');
    if isfield(o, 'periodogram') && isstruct(o.periodogram) && ~isempty(o.periodogram.f)
        Q = S.panel('scan', sprintf('dashed = fitted %s MHz', ...
                strjoin(cellstr(num2str(o.fAll(:), '%.3f'))', ', ')), ...
            'trial frequency  (MHz)', 'weighted residual');
        Q.series(1) = struct('x', reshape(o.periodogram.f, 1, []), 'y', reshape(o.periodogram.sse, 1, []), ...
            'name', '', 'kind', 'line', 'slot', 1);
        Q.marks = o.fAll;
        P(end+1) = Q;
    end
end
