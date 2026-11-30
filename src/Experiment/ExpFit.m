classdef ExpFit
    %EXPFIT The robust fits, in the experiment window.
    %
    % An experiment opts in by returning a spec from fitSpec:
    %
    %     function spec = fitSpec(obj)
    %         spec = ExpFit.esr(obj);
    %     end
    %
    % and then a.fit, the window's Fit button and Auto-fit all come here. Each is ONE call to
    % the experiment's robust fitter (esrFitRobust, rabiFitRobust, ...), made exactly as a
    % script makes it, and the window draws that call's curve and title. Open In Figure makes
    % the same call with plotIt = true, so the figure is the fitter's own.
    %
    % WHAT IS FITTED follows the view the window shows:
    %   normal      the fitter's own data path, struct('exp', a): error bars rebuilt from the
    %               averages, both projections where there are two. The same numbers as
    %               o = esrFitRobust(struct('exp', a)) in a script.
    %   alternate,  every displayed trace on its own, as vectors (f or t, y, e): ESR's With MW
    %   raw         and Without MW, the raw detection windows, Ramsey's |0> - |1>. The fitters
    %               expect a ratio near 1 (their contrast is amplitude over baseline), so raw
    %               counts are divided by their median, and a difference centred on 0 is
    %               fitted as 1 + difference; the curve is mapped back for the window. A
    %               reference window that should be flat comes back "no line" or with a
    %               contrast consistent with zero -- which is the point of fitting it.
    %
    % THE SPEC (what fitSpec returns):
    %   fitter      the fitter's name
    %   xField      what the fitter calls the x vector: 'f' (ESR) or 't'
    %   controls    the window's option widgets, from ExpFit.popup / check / edit
    %
    % THE RECORD (a.fits.normal / .alternate / .raw; saved with the experiment):
    %   view, fitter, options, time, averages (how many the fit saw),
    %   traces(k): name, ok, why, x, y (the curve; one row per projection), scale,
    %              titleLines (the fitter's figure title), out (the fitter's out, without
    %              function handles or the experiment object, so it saves cleanly)

    properties (Constant)
        TAG = 'ExpFitOverlay'       % the fit curves on the window's axes
        VIEWS = {'normal', 'alternate', 'raw'}
    end

    %% Specs: one per kind of experiment. Options are the fitter's own (see its help).
    % spec.params lists the settable parameters the parameter dialog (ExpFitParams, opt-in
    % behind the panel's Parameters button) shows before the first fit; afterwards it shows
    % the fit's own out.params, which has them all.
    methods (Static)
        function s = esr(~)
            s = ExpFit.newSpec('esrFitRobust', 'f');
            s.controls = [ ...
                ExpFit.popup('nLines', 'NV lines', {'auto', '1', '2', '3', '4', '5', '6', '7', '8'}, ...
                    {[], 1, 2, 3, 4, 5, 6, 7, 8}, ...
                    'Force the number of NV lines. The resonator''s dip is not counted.'), ...
                ExpFit.popup('hyperfine', 'Hyperfine', {'auto', 'test', 'force', 'skip'}, ...
                    {[], true, 'force', false}, ...
                    ['14N / 15N multiplet. auto: tested on a lone line with a step of 0.6 MHz or less. ' ...
                     'test: tested, kept only if it wins. force: fitted and drawn whatever the test ' ...
                     'says. Which lines: tick them in Parameters (after a fit); none ticked = a lone line.']), ...
                ExpFit.popup('resonance', 'Resonator dip', {'auto', 'look for it', 'none'}, {[], true, false}, ...
                    'The resonator''s broad dip, fitted as its own component and kept out of the field.'), ...
                ExpFit.popup('field', 'Field solve', {'auto', 'off'}, {[], false}, ...
                    '|B|, the tilt from the aligned axis and D, from the lines.'), ...
                ExpFit.popup('baselineOrder', 'Baseline', {'auto', 'order 0', 'order 1', 'order 2', 'order 3'}, ...
                    {[], 0, 1, 2, 3}, 'Polynomial baseline. auto: 2 for spans of 60 MHz or more, else 1.'), ...
                ExpFit.edit('range', 'Range (MHz)', 'fmin fmax: fit only this part of the sweep. Empty: all of it.'), ...
                ExpFit.check('showResid', 'Residuals panel', false, 'In the fit figure (Open In Figure).', 'figure')];
            s.params = ExpFit.paramList({'hfA', 'A_{hf}', 'MHz'});
            s.lineHyperfine = true;
        end

        function s = rabi(~)
            s = ExpFit.newSpec('rabiFitRobust', 't');
            s.controls = [ ...
                ExpFit.popup('nFreq', 'Frequencies', {'1', '2'}, {1, 2}, ...
                    ['2 when the residual autocorrelation is over 0.4: a second orientation driven ' ...
                     'off resonance, or the hyperfine.']), ...
                ExpFit.popup('q', 'Decay', {'search', 'exp (q = 1)', 'gauss (q = 2)'}, {[], 1, 2}, ...
                    'Decay exponent q of exp(-(t/T)^q). search: tries 1 and 2.'), ...
                ExpFit.check('linearDrift', 'Linear drift', true, ...
                    'A sloped baseline, so slow laser drift is not taken for a decay.'), ...
                ExpFit.check('robust', 'Outlier pass', true, 'One 4-sigma outlier pass after the fit, then refit.'), ...
                ExpFit.check('showResid', 'Residuals panel', false, 'In the fit figure (Open In Figure).', 'figure'), ...
                ExpFit.check('showScan', 'Frequency scan', false, ...
                    'The periodogram, as a second figure (Open In Figure).', 'figure')];
            s.params = ExpFit.paramList({'f1', 'f_1', 'MHz'}, {'T', 'T', 'us'}, {'q', 'q', ''});
            s.hasEnvelopes = true;
        end

        function s = ramsey(~)
            s = ExpFit.newSpec('ramseyFitRobust', 't');
            s.controls = [ ...
                ExpFit.popup('nHyperfine', 'Hyperfine lines', {'3 (14N)', '2 (15N)', '1 (none)'}, {3, 2, 1}, ...
                    '3 for 14N, 2 for 15N, 1 for a plain damped cosine.'), ...
                ExpFit.projection(), ...
                ExpFit.check('autoHyperfine', 'Free A if it wins', true, ...
                    'Also fit the hyperfine splitting A, and keep it only if it wins by 3 sigma.'), ...
                ExpFit.check('fitHyperfine', 'Always fit A', false, ...
                    'Free the hyperfine splitting A unconditionally (or give A limits in Parameters).'), ...
                ExpFit.check('robust', 'Robust (Tukey)', true, 'Tukey bisquare re-weighting after the first pass.'), ...
                ExpFit.edit('tMin', 't min (us)', 'Drop taus below this. Empty: 2 x halfPiTime from the experiment.'), ...
                ExpFit.check('showResid', 'Residuals panel', false, 'In the fit figure (Open In Figure).', 'figure'), ...
                ExpFit.check('showSpectrum', 'Fringe spectrum', false, 'In the fit figure (Open In Figure).', 'figure')];
            s.params = ExpFit.paramList({'delta', '|\delta|', 'MHz'}, {'T2star', 'T_2^*', 'us'}, ...
                {'p', 'p', ''}, {'A', 'A', 'MHz'});
            s.hasEnvelopes = true;
            % the phase ramp, for the fits of single traces (the fitter reads it itself from
            % the experiment in the normal view): without it the alternate view's |0> - |1>
            % would report the fringe and no sign
            s.fromExp = struct('virtualDetuningMHz', 'virtualDetuning', 'rampSense', 'rampSense');
        end

        function s = echo(~)
            s = ExpFit.newSpec('echoFitRobust', 't');
            s.controls = [ ...
                ExpFit.popup('revivals', '13C revivals', {'auto', 'on', 'off'}, {[], 'on', 'off'}, ...
                    'The 13C revival comb. auto: kept only when the data asks for it.'), ...
                ExpFit.popup('pFixed', 'Stretch p', {'fit', '1', '2', '3'}, {[], 1, 2, 3}, ...
                    'Fix the stretch exponent (3: a dipolar 13C bath). fit: free, 0.5 to 4.'), ...
                ExpFit.projection(), ...
                ExpFit.check('fitDrift', 'Linear drift', false, ...
                    'Free the linear drift. It trades off against T2: read echoFitRobust''s note first.'), ...
                ExpFit.check('robust', 'Robust (Tukey)', true, 'Tukey bisquare re-weighting after the first pass.'), ...
                ExpFit.edit('tMin', 't min (us)', 'Drop points below this t (the window''s x axis). Empty: from the pulse times.'), ...
                ExpFit.edit('tMax', 't max (us)', 'Drop points above this t. Empty: keep them all.'), ...
                ExpFit.check('showResid', 'Residuals panel', false, 'In the fit figure (Open In Figure).', 'figure')];
            s.params = ExpFit.paramList({'T2', 'T_2', 'us'}, {'p', 'p', ''});
            s.hasEnvelopes = true;
        end

        function s = t1(~)
            s = ExpFit.newSpec('t1FitRobust', 't');
            s.controls = [ ...
                ExpFit.popup('model', 'Model', {'stretched', 'double', 'auto'}, {'stretched', 'double', 'auto'}, ...
                    'One stretched exponential, two exponentials, or let the data choose.'), ...
                ExpFit.popup('pFixed', 'Stretch p', {'fit', '1 (exp)'}, {[], 1}, ...
                    'Fix the stretch exponent. 1: a plain exponential.'), ...
                ExpFit.projection(), ...
                ExpFit.check('robust', 'Robust (Tukey)', true, 'Tukey bisquare re-weighting after the first pass.'), ...
                ExpFit.edit('tMin', 'tau min (us)', 'Drop taus below this. Empty: keep them all.'), ...
                ExpFit.edit('tMax', 'tau max (us)', 'Drop taus above this. Empty: keep them all.'), ...
                ExpFit.check('logX', 'Log tau axis', true, 'In the fit figure (Open In Figure).', 'figure'), ...
                ExpFit.check('showResid', 'Residuals panel', false, 'In the fit figure (Open In Figure).', 'figure')];
            s.params = ExpFit.paramList({'T1', 'T_1', 'us'}, {'p', 'p', ''});
        end
    end

    %% Building specs
    methods (Static)
        function s = newSpec(fitter, xField)
            % params: the settable parameters (see paramList); hasEnvelopes: the fitter returns
            % envelopesAt; lineHyperfine: the parameter dialog can tick lines for the multiplet
            % fromExp: fitter option -> experiment property, passed when fitting single traces
            s = struct('fitter', fitter, 'xField', xField, 'controls', ExpFit.emptyControls(), ...
                'params', ExpFit.paramList(), 'hasEnvelopes', false, 'lineHyperfine', false, ...
                'fromExp', struct());
        end

        function p = paramList(varargin)
            % paramList({name, label, unit}, ...): the settable parameters, as the fitter's
            % out.params would list them, for the parameter dialog before the first fit.
            p = struct('name', {}, 'label', {}, 'unit', {});
            for i = 1:numel(varargin)
                p(end+1) = struct('name', varargin{i}{1}, 'label', varargin{i}{2}, ...
                    'unit', varargin{i}{3}); %#ok<AGROW>
            end
        end

        function c = popup(key, label, items, values, tip, scope)
            % A drop-down. values{k} is what items{k} passes to the fitter; [] passes nothing,
            % so the fitter's own default applies.
            if ~exist('scope', 'var'); scope = 'all'; end
            c = ExpFit.control(key, label, 'popup', items, values, [], tip, scope);
        end

        function c = check(key, label, default, tip, scope)
            % A check box. default is the fitter's own default, shown until it is changed.
            if ~exist('scope', 'var'); scope = 'all'; end
            c = ExpFit.control(key, label, 'check', {}, {}, logical(default), tip, scope);
        end

        function c = edit(key, label, tip, scope)
            % Numbers, separated by spaces or commas. Empty passes nothing.
            if ~exist('scope', 'var'); scope = 'all'; end
            c = ExpFit.control(key, label, 'edit', {}, {}, [], tip, scope);
        end

        function c = projection()
            % useProjection: only meaningful on the experiment's own data (the normal view),
            % where the fitter reads both projections.
            c = ExpFit.popup('useProjection', 'Projections', {'both', '|1> only', '|0> only'}, ...
                {'both', 'one', 'zero'}, 'Which projections the fit uses (the normal view only).', 'normal');
        end
    end

    methods (Static, Access = private)
        function c = control(key, label, style, items, values, default, tip, scope)
            c = struct('key', key, 'label', label, 'style', style, 'items', {items}, ...
                'values', {values}, 'default', default, 'tip', tip, 'scope', scope);
        end

        function c = emptyControls()
            c = ExpFit.control('', '', '', {}, {}, [], '', '');
            c = c([]);
        end
    end

    %% Running a fit
    methods (Static)
        function tf = isAvailable(spec)
            % The fitters live in Setup 7\functions (setup7AddPath puts them on the path).
            tf = ~isempty(spec) && exist(spec.fitter, 'file') == 2;
        end

        function [rec, outs] = run(exp, spec, view, userOpts, plotIt, verbose)
            % One fit of one view. outs{k} is the fitter's out for trace k, untouched.
            if ~ExpFit.isAvailable(spec)
                error('ExpFit:noFitter', '%s is not on the path. Run setup7AddPath first.', spec.fitter);
            end
            o = userOpts;
            if isempty(o); o = struct(); end
            o.plotIt = logical(plotIt);
            o.verbose = logical(verbose);
            fn = spec.fitter;

            if strcmp(view, 'normal')
                o.exp = exp;
                outs = {feval(fn, o)};
                names = {''};
                scales = 1;
                passed = rmfield(o, 'exp');
            else
                o = ExpFit.dropScope(o, spec, 'normal');
                if isfield(spec, 'fromExp')
                    for f = fieldnames(spec.fromExp)'
                        prop = spec.fromExp.(f{1});
                        if ~isfield(o, f{1}) && isprop(exp, prop); o.(f{1}) = exp.(prop); end
                    end
                end
                passed = o;
                [x, tr] = exp.viewTraces(view);
                if isempty(tr)
                    error('ExpFit:noData', 'Nothing to fit in this view yet.');
                end
                n = numel(tr);
                outs = cell(1, n); names = {tr.name}; scales = ones(1, n); shifts = zeros(1, n);
                for k = 1:n
                    [ok, scales(k), shifts(k)] = ExpFit.vectorArgs(o, spec, x, tr(k));
                    try
                        outs{k} = feval(fn, ok);
                    catch err
                        outs{k} = struct('ok', false, 'why', err.message);
                    end
                end
            end
            if ~exist('shifts', 'var'); shifts = 0; end
            rec = ExpFit.record(exp, spec, view, passed, outs, names, scales, shifts);
        end

        function rec = record(exp, spec, view, passed, outs, names, scales, shifts)
            % What the window draws and the file keeps.
            passed = rmfield(passed, intersect(fieldnames(passed), {'plotIt', 'verbose'}));
            rec = struct('view', view, 'fitter', spec.fitter, ...
                'options', ExpFit.sanitize(passed), ...
                'time', datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...    %#ok<TNOW1,DATST>
                'averages', exp.currIter, 'traces', []);
            tr = struct('name', {}, 'ok', {}, 'why', {}, 'x', {}, 'y', {}, 'scale', {}, 'shift', {}, ...
                'titleLines', {}, 'out', {}, 'rows', {}, 'env', {});
            for k = 1:numel(outs)
                out = outs{k};
                t = struct('name', names{k}, 'ok', isstruct(out) && isfield(out, 'ok') && isequal(out.ok, true), ...
                    'why', '', 'x', [], 'y', [], 'scale', scales(k), 'shift', shifts(k), ...
                    'titleLines', {{}}, 'out', [], 'rows', {{}}, 'env', ExpFit.emptyEnv());
                if isfield(out, 'why') && ischar(out.why); t.why = out.why; end
                if t.ok
                    try
                        [t.x, t.y] = ExpFit.curveOf(out, spec);
                        t.y = (t.y - shifts(k)) * scales(k);    % back to what the window plots
                    catch err
                        t.why = sprintf('fitted, but the curve could not be drawn: %s', err.message);
                    end
                    if isfield(out, 'titleLines') && iscell(out.titleLines)
                        t.titleLines = out.titleLines;
                    end
                    t.rows = ExpFit.rowNames(out, names{k}, size(t.y, 1));
                    t.env = ExpFit.envelopesOf(out, t.x, shifts(k), scales(k));
                end
                t.out = ExpFit.sanitize(out);
                tr(k) = t;
            end
            rec.traces = tr;
        end

        function names = rowNames(out, traceName, nRows)
            % Which plotted series each curve row belongs to, so hiding a series (a legend
            % click) hides its fit too. The normal view's rows are the fitter's projections
            % (out.labels, '|1\rangle' ...); a fit of one trace is that trace.
            names = repmat({traceName}, 1, nRows);
            if isempty(traceName) && isfield(out, 'labels') && iscell(out.labels) ...
                    && numel(out.labels) == nRows
                names = out.labels;
            end
            names = cellfun(@ExpFit.plainName, names, 'UniformOutput', false);
        end

        function E = envelopesOf(out, x, shift, scale)
            % The fitter's envelopes at the curve's x, mapped back like the curve.
            E = ExpFit.emptyEnv();
            if isempty(x) || ~isfield(out, 'envelopesAt') || ~isa(out.envelopesAt, 'function_handle')
                return
            end
            try
                En = out.envelopesAt(x);
            catch
                return      % a cosmetic extra: never let it cost the fit
            end
            for j = 1:numel(En)
                style = 'decay';
                if isfield(En, 'style') && ~isempty(En(j).style); style = En(j).style; end
                % key: stable across refits (the name carries the fitted numbers); default:
                % shown until the user picks otherwise. Fitters that give neither: the name up
                % to its numbers, and shown.
                key = ExpFit.envKey(En(j).name);
                if isfield(En, 'key') && ~isempty(En(j).key); key = En(j).key; end
                dflt = true;
                if isfield(En, 'default') && ~isempty(En(j).default); dflt = logical(En(j).default); end
                E(end+1) = struct('name', En(j).name, 'style', style, ...
                    'hi', (En(j).hi - shift) * scale, 'lo', (En(j).lo - shift) * scale, ...
                    'key', key, 'default', dflt); %#ok<AGROW>
            end
        end

        function E = emptyEnv()
            E = struct('name', {}, 'style', {}, 'hi', {}, 'lo', {}, 'key', {}, 'default', {});
        end

        function k = envKey(name)
            % An envelope's name up to its first number: 'decay, T_2^* = 1.02 \mus' -> 'decay'
            k = strtrim(regexp(char(name), '^[^,=]*', 'match', 'once'));
            if isempty(k); k = char(name); end
        end

        function [x, y] = curveOf(out, spec)
            % The fitted curve over the span the fit used, dense enough to look smooth.
            xd = out.(spec.xField);
            xd = xd(isfinite(xd));
            lo = min(xd); hi = max(xd);
            if lo > 0 && hi/lo > 20
                x = logspace(log10(lo), log10(hi), 1500);   % log-spaced sweeps (T1)
            else
                x = linspace(lo, hi, 1500);
            end
            if isfield(out, 'curveAt') && isa(out.curveAt, 'function_handle')
                y = out.curveAt(x);
            elseif isfield(out, 'modelAt') && isa(out.modelAt, 'function_handle')
                y = reshape(out.modelAt(x(:)), 1, []);
            else
                % A fitter without a curve function: its model at the data points.
                x = reshape(out.(spec.xField), 1, []);
                y = out.model;
                if size(y, 2) ~= numel(x); y = y.'; end
            end
        end
    end

    %% Drawing
    methods (Static)
        function show = defaultShow()
            % What the window shows (Experiment.plotShow): the data points, the fit, its
            % envelopes, and the series hidden by a legend click or by the Projections choice
            % (plain names). Envelopes by key: hiddenEnv are hidden although on by default,
            % envOn shown although off by default (see envWanted).
            show = struct('data', true, 'fit', true, 'envelopes', true, ...
                'hidden', {{}}, 'hiddenEnv', {{}}, 'envOn', {{}});
        end

        function tf = envWanted(show, key, dflt)
            % Is this envelope picked? Its default, unless the user said otherwise.
            if ~isfield(show, 'hiddenEnv'); show.hiddenEnv = {}; end
            if ~isfield(show, 'envOn'); show.envOn = {}; end
            tf = (dflt && ~ismember(key, show.hiddenEnv)) || ismember(key, show.envOn);
        end

        function show = pickEnvelope(show, key, dflt, on)
            % Set one envelope on or off (the menu, a legend click), keeping the lists minimal.
            if ~isfield(show, 'hiddenEnv'); show.hiddenEnv = {}; end
            if ~isfield(show, 'envOn'); show.envOn = {}; end
            show.hiddenEnv = setdiff(show.hiddenEnv, {key}, 'stable');
            show.envOn = setdiff(show.envOn, {key}, 'stable');
            if on && ~dflt; show.envOn{end+1} = key; end
            if ~on && dflt; show.hiddenEnv{end+1} = key; end
        end

        function L = envelopeList(rec)
            % The envelopes a fit record offers, once each, in drawing order: key, name (plain
            % text), style, default. For the window's Envelopes menu.
            L = struct('key', {}, 'name', {}, 'style', {}, 'default', {});
            if isempty(rec) || ~isfield(rec, 'traces'); return; end
            for k = 1:numel(rec.traces)
                env = ExpFit.envFields(ExpFit.fieldOr(rec.traces(k), 'env', ExpFit.emptyEnv()));
                for j = 1:numel(env)
                    if ismember(env(j).key, {L.key}); continue; end
                    L(end+1) = struct('key', env(j).key, 'name', ExpFit.texToPlain(env(j).name), ...
                        'style', env(j).style, 'default', env(j).default); %#ok<AGROW>
                end
            end
        end

        function show = presetEnvelopes(show, L, mode)
            % The Envelopes menu's presets over the offered list L: 'all', 'decay' (only),
            % 'frequencies' (only: every envelope that is not a decay), 'default'.
            show.envelopes = true;
            show.hiddenEnv = {}; show.envOn = {};
            if strcmp(mode, 'default'); return; end
            for j = 1:numel(L)
                switch mode
                    case 'all';         on = true;
                    case 'decay';       on = strcmp(L(j).style, 'decay');
                    case 'frequencies'; on = ~strcmp(L(j).style, 'decay');
                    otherwise;          on = L(j).default;
                end
                show = ExpFit.pickEnvelope(show, L(j).key, L(j).default, on);
            end
        end

        function p = projectionOf(fitOptions)
            % The Projections choice in a fitOptions struct: 'both' (or unset), 'one', 'zero'
            p = 'both';
            if isstruct(fitOptions) && isfield(fitOptions, 'useProjection') ...
                    && ischar(fitOptions.useProjection) && ~isempty(fitOptions.useProjection)
                p = fitOptions.useProjection;
            end
        end

        function show = projectionShow(show, proj)
            % Hide the projection the fit leaves out ('one' = |1> only, 'zero' = |0> only);
            % 'both' shows both again. A legend click can still bring the other one back.
            if ~isfield(show, 'hidden'); show.hidden = {}; end
            show.hidden = setdiff(show.hidden, {'|0>', '|1>'}, 'stable');
            switch proj
                case 'one';  show.hidden{end+1} = '|0>';
                case 'zero'; show.hidden{end+1} = '|1>';
            end
        end

        function env = envFields(env)
            % key / default for a record saved before envelopes had them
            if isempty(env); env = ExpFit.emptyEnv(); return; end
            if ~isfield(env, 'key')
                for j = 1:numel(env); env(j).key = ExpFit.envKey(env(j).name); end
            end
            if ~isfield(env, 'default')
                for j = 1:numel(env); env(j).default = true; end
            end
            if ~isfield(env, 'style')
                for j = 1:numel(env); env(j).style = 'decay'; end
            end
        end

        function drawOverlay(gAxes, rec, nowAverages, show)
            % The fit curves, their envelopes and the fit's title on the experiment axes. A
            % fit that saw fewer averages than the plot now shows is drawn dashed and says so.
            % show (Experiment.plotShow) says what is visible; everything is drawn either way,
            % so a toggle is instant.
            if ~exist('show', 'var') || isempty(show); show = ExpFit.defaultShow(); end
            delete(findobj(gAxes, 'Tag', ExpFit.TAG));
            if isempty(rec)
                title(gAxes, '');
                return
            end
            C = ExpPlotStyle.col();
            stale = rec.averages ~= nowAverages;
            [xName, ~] = ExpFit.axisNames(gAxes);
            inLegend = gobjects(0);
            firstFit = true;
            envShown = {};
            for k = 1:numel(rec.traces)
                t = rec.traces(k);
                if ~t.ok || isempty(t.y); continue; end
                rows = ExpFit.fieldOr(t, 'rows', {});
                if numel(rows) ~= size(t.y, 1); rows = repmat({ExpFit.plainName(t.name)}, 1, size(t.y, 1)); end
                for r = 1:size(t.y, 1)
                    h = line('Parent', gAxes, 'XData', t.x, 'YData', t.y(r, :), ...
                        'Color', C.fit, 'LineWidth', 2.2, 'LineStyle', '-', ...
                        'Tag', ExpFit.TAG, 'DisplayName', 'fit', ...
                        'UserData', struct('kind', 'fit', 'trace', rows{r}, 'name', 'fit'));
                    if stale
                        set(h, 'LineStyle', '--', 'LineWidth', 1.5, 'Color', 0.55*C.fit + 0.45*C.surface);
                    end
                    ExpFit.tipRows(h, xName, ExpFit.joinName('fit', rows{r}));
                    if firstFit; inLegend(end+1) = h; else; ExpFit.noLegend(h); end %#ok<AGROW>
                    firstFit = false;
                end
                env = ExpFit.envFields(ExpFit.fieldOr(t, 'env', ExpFit.emptyEnv()));
                for j = 1:numel(env)
                    pr = ExpFit.envelopeProps(env(j).style);
                    for r = 1:min(size(env(j).hi, 1), numel(rows))
                        ud = struct('kind', 'env', 'trace', rows{r}, 'name', env(j).name, ...
                            'key', env(j).key, 'default', env(j).default);
                        hh = line('Parent', gAxes, 'XData', t.x, 'YData', env(j).hi(r, :), pr{:}, ...
                            'Tag', ExpFit.TAG, 'DisplayName', env(j).name, 'UserData', ud);
                        hl = line('Parent', gAxes, 'XData', t.x, 'YData', env(j).lo(r, :), pr{:}, ...
                            'Tag', ExpFit.TAG, 'DisplayName', env(j).name, 'UserData', ud);
                        ExpFit.tipRows(hh, xName, ExpFit.joinName(env(j).name, rows{r}));
                        ExpFit.tipRows(hl, xName, ExpFit.joinName(env(j).name, rows{r}));
                        ExpFit.noLegend(hl);
                        % In the legend: what is shown by default or was picked. One the user
                        % hid stays there faded, so a click brings it back.
                        listed = env(j).default || ExpFit.envWanted(show, env(j).key, env(j).default);
                        if listed && ~ismember(env(j).key, envShown)
                            inLegend(end+1) = hh; envShown{end+1} = env(j).key; %#ok<AGROW>
                        else
                            ExpFit.noLegend(hh);
                        end
                    end
                end
            end
            ExpFit.legendWith(gAxes, inLegend, ~isempty(envShown));
            ExpFit.applyShow(gAxes, show);
            lines = ExpFit.wrapTitle(ExpFit.titleOf(rec), gAxes);
            if stale
                lines{end+1} = sprintf('{\\color[rgb]{0.55 0.35 0.05}fit of %d average%s, the plot now shows %d -- refit}', ...
                    rec.averages, ExpFit.plural(rec.averages), nowAverages);
            end
            title(gAxes, lines, 'FontWeight', 'normal', 'FontSize', 8.5, 'Color', C.ink, ...
                'Interpreter', 'tex');
        end

        function applyShow(gAxes, show)
            % Visibility from show (Experiment.plotShow): data points, fit, envelopes, and
            % what a legend click hid. A hidden series takes its fit and envelopes with it.
            if isempty(gAxes) || ~isgraphics(gAxes); return; end
            if ~isfield(show, 'hiddenEnv'); show.hiddenEnv = {}; end
            hidden = cellfun(@ExpFit.plainName, show.hidden, 'UniformOutput', false);
            % Envelopes around ONE trace only -- the first one not hidden -- as the fit figure
            % does: |0> and |1> mirror each other, and two sets of outlines bury the data.
            % Hide |1> with a legend click and the outlines move to |0>.
            envOf = '';
            kids = flipud(gAxes.Children(:))';              % drawing order
            for h = kids
                if strcmp(h.Tag, ExpFit.TAG) && isstruct(h.UserData) && strcmp(h.UserData.kind, 'env') ...
                        && ~ismember(h.UserData.trace, hidden)
                    envOf = h.UserData.trace; break
                end
            end
            for h = kids
                if strcmp(h.Tag, ExpFit.TAG)
                    ud = h.UserData;
                    if ~isstruct(ud); continue; end
                    switch ud.kind
                        case 'fit'; on = show.fit;
                        otherwise;  on = show.envelopes && ExpFit.envWanted(show, ExpFit.udKey(ud), ...
                                ExpFit.fieldOr(ud, 'default', true)) && strcmp(ud.trace, envOf);
                    end
                    on = on && ~(~isempty(ud.trace) && ismember(ud.trace, hidden));
                elseif any(strcmp(h.Type, {'errorbar', 'line'}))
                    on = show.data && ~ismember(ExpFit.plainName(h.DisplayName), hidden);
                else
                    continue
                end
                h.Visible = BooleanHelper.boolToOnOff(on);
            end
            ExpFit.legendStandIns(gAxes, show);
        end

        function k = udKey(ud)
            % an envelope line's key (lines drawn before keys existed: from the name)
            if isfield(ud, 'key') && ~isempty(ud.key); k = ud.key; else; k = ExpFit.envKey(ud.name); end
        end

        function legendStandIns(gAxes, show)
            % The legend's "fit" and envelope entries each stand for one line of the group; keep
            % that a VISIBLE one, or hiding |1> fades the entries while |0>'s fit is still drawn.
            % An envelope that is off by default and not picked has no entry at all.
            if ~exist('show', 'var') || isempty(show); show = ExpFit.defaultShow(); end
            lg = gAxes.Legend;
            if isempty(lg) || ~isvalid(lg) || ~strcmp(lg.AutoUpdate, 'on'); return; end
            ov = findobj(gAxes, 'Tag', ExpFit.TAG);
            if isempty(ov); return; end
            ov = flipud(ov(:));                             % drawing order
            keys = cell(size(ov));
            listed = true(size(ov));
            for i = 1:numel(ov)
                ud = ov(i).UserData;
                if strcmp(ud.kind, 'fit')
                    keys{i} = 'fit';
                else
                    keys{i} = ['env:' ExpFit.udKey(ud)];
                    dflt = ExpFit.fieldOr(ud, 'default', true);
                    listed(i) = dflt || ExpFit.envWanted(show, ExpFit.udKey(ud), dflt);
                end
            end
            for k = unique(keys, 'stable')'
                g = ov(strcmp(keys, k{1}));
                rep = find(strcmp({g.Visible}, 'on'), 1);
                if isempty(rep); rep = 1; end
                if ~any(listed(strcmp(keys, k{1}))); rep = 0; end
                for i = 1:numel(g)
                    want = 'off'; if i == rep; want = 'on'; end
                    try
                        if ~strcmp(g(i).Annotation.LegendInformation.IconDisplayStyle, want)
                            g(i).Annotation.LegendInformation.IconDisplayStyle = want;
                        end
                    catch
                    end
                end
            end
        end

        function legendClick(gAxes, peer, exp)
            % A click on a legend entry: hide or show that series (with its fit), the fit, or
            % that envelope. Kept in exp.plotShow, so it survives the next average's redraw.
            show = exp.plotShow;
            if strcmp(peer.Tag, ExpFit.TAG) && isstruct(peer.UserData)
                ud = peer.UserData;
                if strcmp(ud.kind, 'fit')
                    show.fit = ~show.fit;
                else
                    key = ExpFit.udKey(ud); dflt = ExpFit.fieldOr(ud, 'default', true);
                    on = show.envelopes && ExpFit.envWanted(show, key, dflt);
                    show = ExpFit.pickEnvelope(show, key, dflt, ~on);
                    show.envelopes = true;
                end
            else
                show.hidden = ExpFit.toggle(show.hidden, ExpFit.plainName(peer.DisplayName));
            end
            exp.plotShow = show;
            ExpFit.applyShow(gAxes, show);
            ExpPlotStyle.refitVisible(gAxes);   % y to what is left (a held zoom stays)
        end

        function tipDataSeries(gAxes, xName, yLabel, extraRows)
            % Data tips that say what a point is: the x axis, the series' name and the y
            % axis, its error bar, and which point of the sweep it is. extraRows: {label,
            % values} pairs of the same length (the top axis, say).
            if ~exist('extraRows', 'var'); extraRows = {}; end
            for h = reshape(gAxes.Children, 1, [])
                if strcmp(h.Tag, ExpFit.TAG) || ~any(strcmp(h.Type, {'errorbar', 'line'})); continue; end
                try
                    n = numel(h.XData);
                    yName = strtrim(h.DisplayName);     % the series ('|1\rangle'); the axis says the rest
                    if isempty(yName); yName = yLabel; end
                    rows = [dataTipTextRow(xName, 'XData'), dataTipTextRow(yName, 'YData', '%.6g')];
                    if strcmp(h.Type, 'errorbar') && numel(h.YPositiveDelta) == n
                        rows(end+1) = dataTipTextRow('\pm \sigma', 'YPositiveDelta', '%.3g'); %#ok<AGROW>
                    end
                    for k = 1:2:numel(extraRows)
                        if numel(extraRows{k+1}) == n
                            rows(end+1) = dataTipTextRow(extraRows{k}, extraRows{k+1}); %#ok<AGROW>
                        end
                    end
                    rows(end+1) = dataTipTextRow(sprintf('point (of %d)', n), 1:n); %#ok<AGROW>
                    h.DataTipTemplate.DataTipRows = rows;
                catch
                    % a series type without data tips: nothing to label
                end
            end
        end

        function [xName, yName] = axisNames(gAxes)
            xName = 'x'; yName = 'y';
            try
                xs = gAxes.XLabel.String; ys = gAxes.YLabel.String;
                if iscell(xs); xs = strjoin(xs, ' '); end
                if iscell(ys); ys = strjoin(ys, ' '); end
                if ~isempty(strtrim(xs)); xName = strtrim(regexprep(xs, '\s+', ' ')); end
                if ~isempty(strtrim(ys)); yName = strtrim(regexprep(ys, '\s+', ' ')); end
            catch
            end
        end

        function out = wrapTitle(lines, gAxes)
            % The fitters' titles are made for a 1000-px figure; the window's axes are narrower,
            % and a long line was cut off at both ends. Break such a line at its ' | '
            % separators, as many quantities to a line as fit (~6 px a character at 8.5 pt).
            maxChars = 95;
            try
                u = gAxes.Units; gAxes.Units = 'pixels'; w = gAxes.Position(3); gAxes.Units = u;
                if w > 100; maxChars = max(50, floor(w / 6.2)); end
            catch
            end
            out = {};
            for i = 1:numel(lines)
                L = lines{i};
                if numel(ExpFit.texToPlain(L)) <= maxChars
                    out{end+1} = L; continue %#ok<AGROW>
                end
                parts = strtrim(regexp(L, '\s+\|\s+', 'split'));
                cur = '';
                for j = 1:numel(parts)
                    trial = parts{j};
                    if ~isempty(cur); trial = [cur '     |     ' parts{j}]; end
                    if ~isempty(cur) && numel(ExpFit.texToPlain(trial)) > maxChars
                        out{end+1} = cur; cur = parts{j}; %#ok<AGROW>
                    else
                        cur = trial;
                    end
                end
                if ~isempty(cur); out{end+1} = cur; end %#ok<AGROW>
            end
        end

        function lines = titleOf(rec)
            % The fitter's own title. With several traces (alternate and raw views), the first
            % line of each, named.
            lines = {};
            tr = rec.traces;
            if numel(tr) == 1
                t = tr(1);
                if t.ok && ~isempty(t.titleLines)
                    lines = reshape(t.titleLines, 1, []);
                elseif ~t.ok
                    lines = {['fit failed: ' ExpFit.texEscape(t.why)]};
                end
                return
            end
            for k = 1:numel(tr)
                name = ExpFit.texEscape(tr(k).name);
                if tr(k).ok && ~isempty(tr(k).titleLines)
                    lines{end+1} = sprintf('%s:   %s', name, tr(k).titleLines{1}); %#ok<AGROW>
                elseif tr(k).ok
                    lines{end+1} = sprintf('%s:   fitted', name); %#ok<AGROW>
                else
                    lines{end+1} = sprintf('%s:   no fit (%s)', name, ExpFit.texEscape(ExpFit.shorten(tr(k).why, 70))); %#ok<AGROW>
                end
            end
        end

        function txt = summary(rec, nowAverages)
            % The fit as plain text, for the window's readout and the clipboard.
            if isempty(rec); txt = {}; return; end
            txt = {sprintf('%s, %s view, %d average%s, %s', rec.fitter, rec.view, rec.averages, ...
                ExpFit.plural(rec.averages), rec.time(12:end))};
            if exist('nowAverages', 'var') && rec.averages ~= nowAverages
                txt{end+1} = sprintf('STALE: the plot now shows %d averages. Refit.', nowAverages);
            end
            for k = 1:numel(rec.traces)
                t = rec.traces(k);
                if ~isempty(t.name); txt{end+1} = ''; txt{end+1} = [t.name ':']; end %#ok<AGROW>
                if t.ok
                    for j = 1:numel(t.titleLines)
                        txt = [txt, ExpFit.plainLines(t.titleLines{j})]; %#ok<AGROW>
                    end
                    if isempty(t.titleLines); txt{end+1} = 'fitted'; end %#ok<AGROW>
                else
                    txt{end+1} = ['no fit: ' t.why]; %#ok<AGROW>
                end
            end
        end
    end

    %% Helpers
    methods (Static)
        function v = sanitize(v, depth)
            % Strip what must not go into a .mat: function handles (they would carry their
            % workspace, the experiment included) and handle objects (the experiment itself,
            % in opts.exp). Values and structs are kept.
            if ~exist('depth', 'var'); depth = 0; end
            if depth > 20; v = []; return; end
            if isa(v, 'function_handle')
                v = [];
            elseif isstruct(v)
                f = fieldnames(v);
                for i = 1:numel(v)
                    for j = 1:numel(f)
                        v(i).(f{j}) = ExpFit.sanitize(v(i).(f{j}), depth + 1);
                    end
                end
            elseif iscell(v)
                for i = 1:numel(v)
                    v{i} = ExpFit.sanitize(v{i}, depth + 1);
                end
            elseif isobject(v) && ~(isstring(v) || isdatetime(v) || isduration(v) || iscategorical(v))
                v = sprintf('<%s>', class(v));
            end
        end

        function o = dropScope(o, spec, scope)
            % Remove the options a control marks as belonging to another view.
            for c = spec.controls
                if strcmp(c.scope, scope) && isfield(o, c.key)
                    o = rmfield(o, c.key);
                end
            end
        end

        function s = plainLines(texStr)
            % A tex title line as plain text, one quantity per line: the titles separate
            % quantities by ' | ' or by a run of spaces. A '|' with no space on one side is
            % part of a quantity: |detuning|, |0>/|1>.
            s = ExpFit.texToPlain(texStr);
            s = strtrim(regexp(s, '(\s+\|\s+)|(\s{3,})', 'split'));
            s = s(~cellfun(@isempty, s));
            s = regexprep(s, '\s+', ' ');
        end

        function s = texToPlain(s)
            pairs = { ...
                '\pm', char(177);  '\mus', [char(181) 's'];  '\mu', char(181);  '^\circ', char(176); ...
                '\chi^2_\nu', 'chi2_nu';  '\tau', 'tau';  '\pi', 'pi';  '\Delta', 'Delta'; ...
                '\delta', 'delta';  '\gamma', 'gamma';  '\Omega', 'Omega';  '\langle', '<'; ...
                '\rangle', '>';  '_{||}', '_par';  'T_2^*', 'T2*';  'T_2', 'T2';  'T_1', 'T1'; ...
                'R^2', 'R2';  '\times', 'x';  '\color', ''};
            for i = 1:size(pairs, 1)
                s = strrep(s, pairs{i, 1}, pairs{i, 2});
            end
            s = regexprep(s, '\[rgb\]\{[^}]*\}', '');
            s = regexprep(s, '\\([a-zA-Z]+)', '$1');
            s = strrep(strrep(s, '{', ''), '}', '');
        end

        function s = plainName(s)
            % A series name as a key: '|1\rangle' and '|1>' are the same series.
            if isempty(s); s = ''; return; end
            if iscell(s); s = strjoin(s, ' '); end
            s = strtrim(strrep(strrep(char(s), '\rangle', '>'), '\langle', '<'));
        end

        function v = fieldOr(s, f, dflt)
            % s.f, or dflt for a record saved before the field existed
            v = dflt;
            if isstruct(s) && isfield(s, f) && ~isempty(s.(f)); v = s.(f); end
        end

        function pr = envelopeProps(style)
            % fitStyle's envelope styles, so the window draws what the fit figure draws.
            try
                S = fitStyle();
                pr = S.envelopeProps(style);
            catch
                C = ExpPlotStyle.col();
                pr = {'LineStyle', '--', 'LineWidth', 1.2, 'Color', C.ink2};
            end
            pr = [pr, {'HitTest', 'on', 'PickableParts', 'visible'}];
        end

        function noLegend(h)
            try
                h.Annotation.LegendInformation.IconDisplayStyle = 'off';
            catch
            end
        end

        function legendWith(gAxes, items, force)
            % The fit and each envelope in the legend, once. With a legend already there
            % (several series) they join it; with none (one series), one is made when there are
            % envelopes to tell apart. A click on an entry hides / shows it (see legendClick).
            lg = gAxes.Legend;
            hasLegend = ~isempty(lg) && isvalid(lg) && strcmp(lg.Visible, 'on');
            if hasLegend
                return      % AutoUpdate added them; the IconDisplayStyle above keeps duplicates out
            end
            for h = items; ExpFit.noLegend(h); end
            if ~force; return; end
            series = gobjects(0);
            for h = flipud(gAxes.Children(:))'
                if ~strcmp(h.Tag, ExpFit.TAG) && any(strcmp(h.Type, {'errorbar', 'line'}))
                    if isempty(h.DisplayName); h.DisplayName = 'data'; end
                    series(end+1) = h; %#ok<AGROW>
                end
            end
            for h = items
                try; h.Annotation.LegendInformation.IconDisplayStyle = 'on'; catch; end
            end
            C = ExpPlotStyle.col();
            legend(gAxes, [series, items], 'Location', 'northeast', 'Box', 'off', ...
                'TextColor', C.ink2, 'FontSize', 8, 'AutoUpdate', 'off');
        end

        function tipRows(h, xName, yName)
            try
                h.DataTipTemplate.DataTipRows = [dataTipTextRow(xName, 'XData'), ...
                    dataTipTextRow(yName, 'YData', '%.6g')];
            catch
            end
        end

        function s = joinName(a, b)
            a = strtrim(char(a)); b = strtrim(char(b));
            if isempty(a); s = b; elseif isempty(b); s = a; else; s = [a '  (' b ')']; end
            if isempty(s); s = 'y'; end
        end

        function c = toggle(c, name)
            if ismember(name, c); c = setdiff(c, {name}, 'stable'); else; c{end+1} = name; end
        end

        function s = texEscape(s)
            % Text from outside (trace names, failure messages) shown under the tex interpreter.
            s = regexprep(s, '([_^\\{}])', '\\$1');
        end

        function s = shorten(s, n)
            if numel(s) > n; s = [s(1:n-3) '...']; end
        end

        function s = plural(n)
            if n == 1; s = ''; else; s = 's'; end
        end
    end

    methods (Static, Access = private)
        function [o, scale, shift] = vectorArgs(o, spec, x, tr)
            % One trace as the fitter's vector input, which the fitters expect to be a ratio
            % near 1 (their contrast is the amplitude over the baseline). Raw counts are
            % divided by their median. A difference trace centred on 0 (|0> - |1>) is fitted
            % as 1 + trace: on 0 the contrast is amplitude/~0 and comes out as nonsense.
            x = reshape(x, 1, []); y = reshape(tr.y, 1, []); e = reshape(tr.e, 1, []);
            if numel(x) ~= numel(y)
                error('ExpFit:size', '%s: %d x values for %d points.', tr.name, numel(x), numel(y));
            end
            keep = isfinite(x) & isfinite(y);
            x = x(keep); y = y(keep);
            if numel(e) == numel(keep); e = e(keep); else; e = []; end
            scale = 1;
            shift = 0;
            if tr.raw
                s = median(abs(y));
                if isfinite(s) && s > 0; scale = s; end
            elseif median(abs(y)) < 0.5
                shift = 1;
            end
            y = y / scale + shift;
            e = e / scale;
            % The y label of the fitter's figure, if it draws one (Open In Figure)
            if scale ~= 1
                o.yLabel = sprintf('%s / %.4g', tr.label, scale);
            elseif shift ~= 0
                o.yLabel = sprintf('1 + %s', tr.label);
            elseif ~isempty(tr.label)
                o.yLabel = tr.label;
            end
            if isempty(e) || ~all(isfinite(e)) || any(e <= 0)
                % No usable error bars (one average): the point-to-point scatter, the same for
                % every point. The fitters Birge-scale their errors anyway.
                e = max(std(diff(y))/sqrt(2), eps) * ones(size(y));
            end
            o.(spec.xField) = x;
            o.y = y;
            o.e = e;
        end
    end
end
