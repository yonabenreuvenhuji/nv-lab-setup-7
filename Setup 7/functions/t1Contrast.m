function c = t1Contrast(args)
%T1CONTRAST The |0> minus |1> contrast of a T1 run, oriented from the DATA rather than the labels.
%
%   c = t1Contrast(struct('exp', t))
%   c = t1Contrast(struct('value', y0, 'sterr', e0, 'value2', y1, 'sterr2', e1, 'tau', tau))
%   c = t1Contrast(struct('grab', g))          % an expGrab struct
%
% Returns a struct: tau, contrast (|0> - |1> per tau), cerr, flipped (true when value2 is |0>),
% confident, why, earlySigma, n.
%
% WHICH TRACE IS |0>. AWGExpT1's first half has no pulse (|0>), its second a pi pulse (|1>), so
% signalParam is |0>. Data saved before the class's labels were fixed, or taken with the halves
% misaligned, may have them the other way round, so the orientation is read from the data: at
% the SHORT end of the sweep, before the spin has relaxed, |0> is brighter than |1> by the full
% optical contrast. That holds whatever else the traces do: both relax toward the same mixture
% (|0> falls by 2/3 of the contrast, |1> rises by 1/3), and anything common to both halves (the
% NV charge state in the dark, the laser) shifts both alike.
%
% The comparison is over the first quarter of the points (at least 3), in sigma of that mean
% difference. Under 3 sigma there is no honest basis for choosing (the pi pulse missed, or the
% run is too noisy): c.confident comes back false, the field order is kept (signalParam = |0>),
% and c.why says so.

    DEF = struct('exp', [], 'grab', [], 'value', [], 'sterr', [], ...
                 'value2', [], 'sterr2', [], 'tau', []);
    if ~exist('args', 'var') || isempty(args); args = struct(); end
    if ~isstruct(args); error('t1Contrast takes ONE struct.'); end
    o = DEF;
    fn = fieldnames(args);
    for i = 1:numel(fn)
        if ~isfield(DEF, fn{i})
            error('t1Contrast: unknown field "%s". Valid: %s.', fn{i}, strjoin(fieldnames(DEF)', ', '));
        end
        o.(fn{i}) = args.(fn{i});
    end

    c = struct('tau', [], 'contrast', [], 'cerr', [], 'flipped', false, 'n', 0, ...
               'confident', false, 'why', '', 'earlySigma', NaN);

    % ---- where the numbers come from -------------------------------------
    src = o;
    if ~isempty(o.grab)
        src.value  = o.grab.value;  src.sterr  = o.grab.sterr;
        src.value2 = o.grab.value2; src.sterr2 = o.grab.sterr2;
        if isempty(src.tau); src.tau = o.grab.x; end
    elseif ~isempty(o.exp)
        [src.value,  src.sterr]  = paramData(o.exp, 'signalParam');
        [src.value2, src.sterr2] = paramData(o.exp, 'signalParam2');
        if isempty(src.tau); src.tau = tryGet(o.exp, 'tau', []); end
    end

    a = src.value(:)';  ea = src.sterr(:)';
    b = src.value2(:)'; eb = src.sterr2(:)';
    tau = src.tau(:)';
    if isempty(a) || isempty(b)
        c.why = ['only one projection is present. A T1 contrast needs both -- and note that with ' ...
                 'doubleMeasurement off, AWGExpT1 runs only the pi half, so there is nothing to ' ...
                 'take a difference against.'];
        return
    end
    n = min([numel(a), numel(b), numel(tau)]);
    if n < 4
        c.why = sprintf('only %d overlapping points between the two projections and tau.', n);
        return
    end
    a = a(1:n); b = b(1:n); tau = tau(1:n);
    if numel(ea) < n; ea = zeros(1, n); else; ea = ea(1:n); end
    if numel(eb) < n; eb = zeros(1, n); else; eb = eb(1:n); end

    % ---- which trace is |0>: the brighter one at short tau -----------------
    [~, order] = sort(tau);
    early = order(1:max(3, ceil(n/4)));
    d = a(early) - b(early);
    e = sqrt(ea(early).^2 + eb(early).^2);
    good = isfinite(d) & isfinite(e);
    dMean = mean(d(good));
    dErr = sqrt(sum(e(good).^2)) / max(nnz(good), 1);
    if ~(dErr > 0)
        dErr = std(d(good)) / sqrt(max(nnz(good), 1));      % no error bars given: their scatter
    end
    c.earlySigma = dMean / max(dErr, eps);
    c.confident = abs(c.earlySigma) > 3;
    c.flipped = c.confident && c.earlySigma < 0;
    if ~c.confident
        c.why = sprintf(['at short tau the two traces differ by only %.1f sigma, so which one is |0> ' ...
                         'cannot be told from the data (did the pi pulse work?). Using the field ' ...
                         'order, signalParam = |0>; do not trust the sign.'], c.earlySigma);
    end

    c.tau = tau;
    if c.flipped
        c.contrast = b - a;
    else
        c.contrast = a - b;
    end
    c.cerr = sqrt(ea.^2 + eb.^2);
    c.n = n;
end

% ======================================================================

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
