function ok = testFitOverlay()
%TESTFITOVERLAY The experiment window's fit overlay (ExpFit.drawOverlay) for an XY8-8 echo.
%
% It must draw what echoFitRobust's own figure draws: the envelope around BOTH projections (the
% echo marks it everyTrace), and the revival positions as vertical lines (out.markers). The lines
% go with the envelopes switch, with their legend entry, and with "Show without" the revivals. An
% envelope without everyTrace (Ramsey's, or a record saved before the field) stays on one trace.
% Synthetic data; a hidden figure. Run after setup7AddPath:  testFitOverlay
    T2 = 480; Trev = 394; w = 20.5; wc = 36;
    t = linspace(19, 840, 171); n = numel(t);
    R = exp(-(t/wc).^2); R0 = 1;
    for k = 1:4; R = R + exp(-((t - k*Trev)/w).^2); R0 = R0 + exp(-((k*Trev)/w).^2); end
    D = exp(-(t/T2)) .* R / R0;
    a = -0.0025*0.99; rs = RandStream('mt19937ar', 'Seed', 3);
    Y = [0.99 + a*D; 0.991 - a*D] + 1e-4*randn(rs, 2, n); E = 1e-4*ones(2, n);
    out = echoFitRobust(struct('t', t, 'y', Y, 'e', E, 'cycles', 8, 'plotIt', false, 'verbose', false));
    rec = ExpFit.record(struct('currIter', 10), ExpFit.echo(), 'normal', struct(), {out}, {''}, 1, 0, t);

    f = figure('Visible', 'off'); cleanup = onCleanup(@() close(f));
    ax = axes(f); hold(ax, 'on');
    errorbar(ax, t, Y(1,:), E(1,:), 'DisplayName', '|1>');
    errorbar(ax, t, Y(2,:), E(2,:), 'DisplayName', '|0>');
    legend(ax);
    show = ExpFit.defaultShow();
    ok = true;

    ExpFit.drawOverlay(ax, rec, 10, show);
    ok = check(ok, count(ax, 'env', '|1>') > 0 && count(ax, 'env', '|0>') > 0, ...
        sprintf('envelope around |1> (%d lines) and |0> (%d lines)', count(ax, 'env', '|1>'), count(ax, 'env', '|0>')));
    nRev = floor(max(t)/out.revivalPeriodUs);
    ok = check(ok, count(ax, 'mark', '') == nRev, sprintf('%d revival lines shown (want %d)', count(ax, 'mark', ''), nRev));
    ok = check(ok, nnz(contains(ax.Legend.String, 'revivals')) == 1, 'the revival lines have one legend entry');

    ExpFit.applyShow(ax, ExpFit.pickEnvelope(show, 'revivalLines', true, false));
    ok = check(ok, count(ax, 'mark', '') == 0, 'their legend entry hides them');
    s = show; s.envelopes = false; ExpFit.applyShow(ax, s);
    ok = check(ok, count(ax, 'mark', '') == 0, 'the envelopes switch hides them');
    s = show; s.remove = 'revivals'; ExpFit.drawOverlay(ax, rec, 10, s);
    ok = check(ok, count(ax, 'mark', '', true) == 0, '"Show without" the revivals takes them away');
    s = show; s.hidden = {'|1>'}; ExpFit.drawOverlay(ax, rec, 10, s);
    ok = check(ok, count(ax, 'env', '|0>') > 0 && count(ax, 'env', '|1>') == 0, '|1> hidden: its envelope goes, |0>''s stays');

    old = rec; old.traces(1).env = rmfield(old.traces(1).env, 'everyTrace');
    old.traces = rmfield(old.traces, 'marks');
    ExpFit.drawOverlay(ax, old, 10, show);
    ok = check(ok, count(ax, 'env', '|1>') > 0 && count(ax, 'env', '|0>') == 0 && count(ax, 'mark', '', true) == 0, ...
        'a record without everyTrace or marks: envelope on one trace, no lines, no error');

    if ok; fprintf('\nALL TESTS PASS -- the window draws the echo fit as its figure does.\n\n');
    else;  fprintf('\n*** FAILURES ABOVE ***\n\n'); end
end

function n = count(ax, kind, trace, all)
% Overlay objects of one kind (and trace), visible ones unless all. A loop, not arrayfun: the
% overlay mixes line and xline handles, and arrayfun over that mixed array loses UserData.
    if nargin < 4; all = false; end
    ov = findobj(ax, 'Tag', ExpFit.TAG); n = 0;
    for i = 1:numel(ov)
        ud = ov(i).UserData;
        n = n + (strcmp(ud.kind, kind) && (all || strcmp(ov(i).Visible, 'on')) && (isempty(trace) || strcmp(ud.trace, trace)));
    end
end

function ok = check(ok, cond, msg)
    if cond; fprintf('  PASS  %s\n', msg); else; fprintf('  FAIL  %s\n', msg); end
    ok = ok && cond;
end
