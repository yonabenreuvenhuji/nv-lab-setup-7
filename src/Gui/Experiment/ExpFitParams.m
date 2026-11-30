classdef ExpFitParams < EventListener
    %EXPFITPARAMS The fit's parameter window, opened from the experiment window's Parameters...
    %button. OPT-IN: nothing in it shows, and nothing about the fit changes, until it is opened
    %and something is set. It is for when a fit struggles, for debugging one, and for the
    %defaults of this kind of experiment:
    %
    %   SEARCHED BY THE FIT   the nonlinear parameters, one row each: the fitted value and its
    %                         error, then Fix, Start, Min and Max. Blank = the fitter's own.
    %                         They go into the experiment's fitOptions as start / limits /
    %                         fixed, so every later fit uses them -- the window's Fit button,
    %                         Auto-fit and a.fit in a script alike -- until cleared. The value's
    %                         tooltip says what start and range the last fit actually used.
    %                         ESR: a Hyperfine tick on each line centre (fitOptions.hyperfineLines).
    %   SOLVED AT EVERY STEP  the linear parameters (amplitudes, phases, baselines, slopes),
    %   AND DERIVED           solved exactly for every trial of the searched ones, so they take
    %                         no start or limit; and the numbers derived from the fit.
    %   THE MODEL             the formula, as the fitter states it (out.formula).
    %   DEFAULTS              Save as defaults writes the window's settings (the panel's
    %                         options, Auto-fit, and the starts / limits / fixed set here) as
    %                         what every new experiment of this kind starts with
    %                         (Setup 7\jsons\fitDefaults\<kind>.json, see ExpFit.loadDefaults).
    %
    % Labels are the fitters' TeX labels drawn with real sub- and superscripts (T2* as T, sub 2,
    % sup *), so it is a uifigure: uicontrols can only show plain text.
    %
    %   ExpFitParams.open(expName)        % open, or bring to the front
    %   ExpFitParams.refreshFor(expName)  % after a fit or a view change (the window calls it)
    %   ExpFitParams.closeFor(expName)    % with the experiment window

    properties (Access = private)
        expName
        fig
        lblHead
        txtFormula
        rowTrace
        ddTrace
        gridFit             % the searched parameters (scrollable)
        gridSolved          % the solved and derived ones (scrollable)
        lblStatus
        rows = struct('name', {}, 'settable', {}, 'value', {}, 'label', {}, 'line', {})
        hRows = struct('name', {}, 'val', {}, 'fix', {}, 'start', {}, 'min', {}, 'max', {}, 'hf', {})
        sigFit = '?'        % which rows the searched grid has; rebuilt only when it changes
        sigSolved = '?'
        traceIdx = 1
    end

    properties (Constant, Access = private)
        TAG_PREFIX = 'ExpFitParams:'
        ROW_H = 26
    end

    %% Opening and closing
    methods (Static)
        function open(expName)
            fig = ExpFitParams.findFig(expName);
            if ~isempty(fig)
                figure(fig);
                fig.UserData.refresh();
                return
            end
            ExpFitParams(expName);
        end

        function refreshFor(expName)
            fig = ExpFitParams.findFig(expName);
            if ~isempty(fig); fig.UserData.refresh(); end
        end

        function closeFor(expName)
            fig = ExpFitParams.findFig(expName);
            if ~isempty(fig); fig.UserData.close(); end
        end
    end

    methods (Static, Access = private)
        function fig = findFig(expName)
            fig = findall(groot, 'Type', 'figure', 'Tag', [ExpFitParams.TAG_PREFIX expName]);
            if numel(fig) > 1; fig = fig(1); end
            if ~isempty(fig) && ~isa(fig.UserData, 'ExpFitParams'); fig = []; end
        end
    end

    methods
        function obj = ExpFitParams(expName)
            obj@EventListener(expName);
            obj.expName = expName;
            obj.build();
            obj.refresh();
        end

        function close(obj)
            if ~isempty(obj.fig) && isvalid(obj.fig); delete(obj.fig); end
            if isvalid(obj); delete(obj); end
        end

        function onEvent(obj, event)
            if ~isvalid(obj) || isempty(obj.fig) || ~isvalid(obj.fig); return; end
            info = event.extraInfo;
            if isstruct(info) && isfield(info, Experiment.EVENT_FIT_UPDATED)
                obj.refresh();
            end
        end
    end

    %% Building
    methods (Access = private)
        function build(obj)
            C = MainGuiStyle.col();
            scr = get(groot, 'ScreenSize');
            w = 860; h = 660;
            obj.fig = uifigure('Name', sprintf('%s - Fit parameters', obj.expName), ...
                'Color', C.window, 'Position', [max(20, (scr(3) - w)/2), max(40, (scr(4) - h)/2), w, h], ...
                'Tag', [ExpFitParams.TAG_PREFIX obj.expName], 'HandleVisibility', 'callback', ...
                'UserData', obj, 'CloseRequestFcn', @(~, ~) obj.close());
            main = uigridlayout(obj.fig, [7 1], 'BackgroundColor', C.window, ...
                'RowHeight', {'fit', 'fit', 'fit', 240, '1x', 'fit', 'fit'}, ...
                'Padding', [14 12 14 10], 'RowSpacing', 10);

            % 1. what this is, and which fit
            obj.lblHead = uilabel(main, 'Interpreter', 'html', 'WordWrap', 'on', 'FontSize', 12);

            % 2. the model
            pm = ExpFitParams.card(main, 'The model', C, '', 62);
            obj.txtFormula = uitextarea(pm, 'Editable', 'off', 'FontName', 'Consolas', ...
                'FontSize', 11, 'BackgroundColor', C.surface, 'FontColor', C.ink, ...
                'Tooltip', 'The model as the fitter states it (out.formula), with the names below');

            % 3. which trace (the alternate and raw views fit each trace on its own)
            obj.rowTrace = uigridlayout(main, [1 3], 'ColumnWidth', {'fit', 240, '1x'}, ...
                'Padding', 0, 'BackgroundColor', C.window);
            uilabel(obj.rowTrace, 'Text', 'Values of', 'FontColor', C.ink2);
            obj.ddTrace = uidropdown(obj.rowTrace, 'Items', {' '}, 'BackgroundColor', C.field, ...
                'Tooltip', 'This view fits every trace on its own; what you set applies to all of them', ...
                'ValueChangedFcn', @(src, ~) obj.traceCallback(src));

            % 4. searched by the fit
            obj.gridFit = ExpFitParams.card(main, 'Searched by the fit', C, ...
                ['Fix holds a parameter at its Start value. Start, Min, Max: blank = the fitter''s own. ' ...
                 'They stay with the experiment (a.fitOptions) and every later fit uses them.']);
            obj.gridFit.Scrollable = 'on';

            % 5. solved and derived
            obj.gridSolved = ExpFitParams.card(main, 'Solved at every step, and derived', C, ...
                ['Linear parameters (amplitudes, phases, baselines, slopes) are solved exactly for ' ...
                 'every trial of the searched ones, so they take no start or limit. Derived numbers ' ...
                 'come from the fit.']);
            obj.gridSolved.Scrollable = 'on';

            % 6. actions
            r = uigridlayout(main, [1 8], 'Padding', 0, 'BackgroundColor', C.window, 'ColumnSpacing', 8, ...
                'ColumnWidth', {90, 'fit', 'fit', '1x', 'fit', 'fit', 'fit', 'fit'});
            b = ExpFitParams.button(r, 'Fit now', @() obj.fitNow(), ...
                'Fit with these settings (during a run: when the current average ends)', C);
            set(b, 'BackgroundColor', C.accent, 'FontColor', [1 1 1], 'FontWeight', 'bold');
            ExpFitParams.button(r, 'Fitted values as starts', @() obj.useFitted(), ...
                'Start every free parameter where the last fit put it', C);
            ExpFitParams.button(r, 'Clear all', @() obj.clearAll(), ...
                'Remove every start, limit, fixed value (and ESR line tick) set here', C);
            uilabel(r, 'Text', '');
            ExpFitParams.button(r, 'Save as defaults', @() obj.saveDefaults(), ...
                ['Every new experiment of this kind starts with the window''s settings as they are now: ' ...
                 'the panel''s options, Auto-fit, and the starts / limits / fixed values set here'], C);
            ExpFitParams.button(r, 'Reset to defaults', @() obj.resetDefaults(), ...
                'Replace this experiment''s fit settings with the saved defaults', C);
            ExpFitParams.button(r, 'Defaults file', @() obj.openDefaults(), ...
                'Open the defaults file (JSON) in the editor: every option is listed in it', C);
            ExpFitParams.button(r, 'Copy', @() obj.copyTable(), ...
                'The formula and every parameter, as text, to the clipboard', C);

            % 7. what just happened
            obj.lblStatus = uilabel(main, 'Text', '', 'FontColor', C.ink2, 'WordWrap', 'on');
        end
    end

    methods (Static, Access = private)
        function [inner, g] = card(parent, title, C, tip, contentHeight)
            % A white card: a title (with a hint) over its content grid. inner: the content
            % grid; g: the card's own grid (title row, content row).
            if ~exist('contentHeight', 'var'); contentHeight = '1x'; end
            panel = uipanel(parent, 'BackgroundColor', C.surface, 'BorderType', 'line', ...
                'BorderColor', C.line);
            g = uigridlayout(panel, [2 1], 'RowHeight', {'fit', contentHeight}, 'Padding', [10 6 10 8], ...
                'RowSpacing', 4, 'BackgroundColor', C.surface);
            t = sprintf('<b>%s</b>', title);
            if exist('tip', 'var') && ~isempty(tip)
                t = sprintf('%s<br><font color="#6f6f6b">%s</font>', t, tip);
            end
            uilabel(g, 'Interpreter', 'html', 'Text', t, 'WordWrap', 'on', 'FontColor', C.ink);
            inner = uigridlayout(g, [1 1], 'Padding', 0, 'BackgroundColor', C.surface);
        end

        function b = button(parent, text, fn, tip, C)
            b = uibutton(parent, 'Text', text, 'Tooltip', tip, 'FontSize', 12, ...
                'BackgroundColor', C.field, 'FontColor', C.ink, ...
                'ButtonPushedFcn', @(~, ~) fn());
        end
    end

    %% Showing
    methods
        function refresh(obj)
            if ~isvalid(obj) || isempty(obj.fig) || ~isvalid(obj.fig); return; end
            exp = getObjByName(obj.expName);
            if isempty(exp); return; end
            spec = exp.fitSpec();
            if isempty(spec); return; end
            view = exp.currentView();
            rec = exp.fitOf(view);
            opts = ExpFitParams.userOpts(exp.fitOptions);
            C = MainGuiStyle.col();

            % which trace's numbers (alternate / raw views fit each trace on its own)
            out = [];
            grey = @(s) sprintf('<font color="#6f6f6b">%s</font>', s);
            if ~isempty(rec) && ~isempty(rec.traces)
                names = {rec.traces.name};
                names(cellfun(@isempty, names)) = {'(the fit)'};
                obj.traceIdx = min(max(obj.traceIdx, 1), numel(rec.traces));
                set(obj.ddTrace, 'Items', names, 'ItemsData', 1:numel(names), 'Value', obj.traceIdx);
                multi = numel(rec.traces) > 1;
                t = rec.traces(obj.traceIdx);
                if t.ok && isstruct(t.out); out = t.out; end
                sub = sprintf('%s &middot; %s view &middot; %d average%s &middot; fitted %s', rec.fitter, ...
                    view, rec.averages, ExpFit.plural(rec.averages), rec.time(12:end));
                if ~t.ok
                    sub = sprintf('%s &middot; <font color="#b0302a">this trace did not fit: %s</font>', ...
                        sub, ExpFitParams.html(t.why));
                end
            else
                multi = false;
                sub = sprintf('%s &middot; %s view &middot; no fit yet: the parameters you can set', ...
                    spec.fitter, view);
            end
            obj.rowTrace.Visible = BooleanHelper.boolToOnOff(multi);
            main = obj.rowTrace.Parent;
            if multi; main.RowHeight{3} = 'fit'; else; main.RowHeight{3} = 0; end
            obj.lblHead.Text = sprintf('<b>Fit parameters</b> &nbsp; %s', grey(sub));

            formula = {};
            if isstruct(out) && isfield(out, 'formula') && iscell(out.formula); formula = out.formula; end
            if isempty(formula)
                if isempty(out)
                    formula = {'(the formula comes with the first fit)'};
                else
                    formula = {sprintf('(%s does not state its formula)', spec.fitter)};
                end
            end
            obj.txtFormula.Value = formula;

            P = [];
            if isstruct(out) && isfield(out, 'params') && ~isempty(out.params); P = out.params; end
            if isempty(P); P = ExpFitParams.fromSpec(spec); end
            obj.fill(P, opts, spec, C);
        end
    end

    methods (Access = private)
        function fill(obj, P, opts, spec, C)
            P = ExpFitParams.complete(P);
            % a name set by the user that this fit does not list (an old setting, another model)
            set1 = [fieldnames(opts.start); fieldnames(opts.limits); fieldnames(opts.fixed)];
            for n = unique(set1)'
                if ~ismember(n{1}, {P.name})
                    q = ExpFitParams.complete(struct('name', n{1}, 'label', n{1}, 'settable', true, ...
                        'note', 'set here, but not a parameter of this fit: clear it'));
                    P = [q, P]; %#ok<AGROW>
                end
            end
            Pf = P([P.settable]);
            Ps = P(~[P.settable]);

            obj.rows = struct('name', {}, 'settable', {}, 'value', {}, 'label', {}, 'line', {});
            for p = [Pf, Ps]
                lineK = NaN;
                tok = regexp(p.name, '^centre(\d+)$', 'tokens', 'once');
                if ~isempty(tok); lineK = str2double(tok{1}); end
                obj.rows(end+1) = struct('name', p.name, 'settable', p.settable, 'value', p.value, ...
                    'label', strtrim(ExpFit.texToPlain(p.label)), 'line', lineK);
            end

            hfLines = [];
            if isfield(opts.all, 'hyperfineLines'); hfLines = opts.all.hyperfineLines; end
            hasHf = spec.lineHyperfine && any(isfinite([obj.rows([obj.rows.settable]).line]));

            % --- searched: rebuilt only when the list of rows changes (a value change keeps
            % the fields, so nothing jumps while typing)
            sig = sprintf('%s|', Pf.name);
            sig = sprintf('%s%d', sig, hasHf);
            if ~strcmp(sig, obj.sigFit)
                obj.buildFitRows(Pf, hasHf, C);
                obj.sigFit = sig;
                % the card as tall as its rows (up to ~10 of them, then it scrolls); the
                % solved and derived card below takes the rest
                main = obj.gridFit.Parent.Parent.Parent;
                nShown = min(max(numel(Pf), 1), 10);
                main.RowHeight{4} = 92 + 18 + nShown*(ExpFitParams.ROW_H + 4);
            end
            for i = 1:numel(Pf)
                p = Pf(i); hr = obj.hRows(i);
                isFixed = isfield(opts.fixed, p.name);
                lim = [NaN NaN];
                if isfield(opts.limits, p.name); lim = opts.limits.(p.name); end
                st = NaN;
                if isFixed; st = opts.fixed.(p.name); elseif isfield(opts.start, p.name); st = opts.start.(p.name); end
                hr.val.Text = ExpFitParams.valueHtml(p);
                hr.val.Tooltip = ExpFitParams.usedText(p);
                hr.fix.Value = isFixed;
                hr.start.Value = ExpFitParams.num(st);
                hr.min.Value = ExpFitParams.num(lim(1));
                hr.max.Value = ExpFitParams.num(lim(2));
                set([hr.min, hr.max], 'Enable', BooleanHelper.boolToOnOff(~isFixed));
                if isFixed
                    hr.start.Tooltip = sprintf('Fixed at this value. Untick Fix to free %s.', p.name);
                else
                    hr.start.Tooltip = 'Where the search starts. Blank: the fitter''s own guess.';
                end
                if ~isempty(hr.hf)
                    k = obj.rows(i).line;
                    hr.hf.Value = isfinite(k) && ismember(k, hfLines);
                end
            end

            % --- solved and derived: label and value, two to a row
            sig = sprintf('%s|', Ps.name);
            if ~strcmp(sig, obj.sigSolved)
                delete(obj.gridSolved.Children);
                nr = max(1, ceil(numel(Ps)/2));
                obj.gridSolved.RowHeight = repmat({22}, 1, nr);
                obj.gridSolved.ColumnWidth = {'1x', '1.3x', '1x', '1.3x'};
                obj.gridSolved.ColumnSpacing = 10; obj.gridSolved.RowSpacing = 2;
                for i = 1:numel(Ps)
                    uilabel(obj.gridSolved, 'Interpreter', 'html', 'Text', ExpFitParams.labelHtml(Ps(i)), ...
                        'Tooltip', Ps(i).name, 'Tag', ['sl:' Ps(i).name]);
                    uilabel(obj.gridSolved, 'Interpreter', 'html', 'Text', '', 'Tag', ['sv:' Ps(i).name]);
                end
                if isempty(Ps)
                    uilabel(obj.gridSolved, 'Text', '(after the first fit)', 'FontColor', C.ink3);
                end
                obj.sigSolved = sig;
            end
            for i = 1:numel(Ps)
                v = findobj(obj.gridSolved, 'Tag', ['sv:' Ps(i).name]);
                if ~isempty(v); set(v(1), 'Text', ExpFitParams.valueHtml(Ps(i)), 'Tooltip', Ps(i).note); end
            end
        end

        function buildFitRows(obj, Pf, hasHf, C)
            g = obj.gridFit;
            delete(g.Children);
            cols = {'1.1x', '1.8x', 34, 84, 84, 84};
            heads = {'Parameter', 'Fitted value', 'Fix', 'Start', 'Min', 'Max'};
            if hasHf; cols{end+1} = 70; heads{end+1} = 'Hyperfine'; end
            g.ColumnWidth = cols;
            g.RowHeight = repmat({ExpFitParams.ROW_H}, 1, numel(Pf) + 1);
            g.RowHeight{1} = 18;
            g.ColumnSpacing = 8; g.RowSpacing = 4;
            for c = 1:numel(heads)
                hl = uilabel(g, 'Text', heads{c}, 'FontSize', 11, 'FontColor', C.ink3);
                hl.Layout.Row = 1; hl.Layout.Column = c;
            end
            if hasHf
                hl.Tooltip = ['Tick the lines that get the 14N / 15N multiplet. The window''s ' ...
                    'Hyperfine drop-down says whether they are tested or forced.'];
            end
            obj.hRows = struct('name', {}, 'val', {}, 'fix', {}, 'start', {}, 'min', {}, 'max', {}, 'hf', {});
            for i = 1:numel(Pf)
                p = Pf(i); r = i + 1;
                lb = uilabel(g, 'Interpreter', 'html', 'Text', ExpFitParams.labelHtml(p), 'Tooltip', p.name);
                lb.Layout.Row = r; lb.Layout.Column = 1;
                hr.name = p.name;
                hr.val = uilabel(g, 'Interpreter', 'html', 'Text', '');
                hr.val.Layout.Row = r; hr.val.Layout.Column = 2;
                hr.fix = uicheckbox(g, 'Text', '', 'Tooltip', 'Hold it at the Start value', ...
                    'ValueChangedFcn', @(src, ~) obj.setValue(p.name, 'fix', src.Value));
                hr.fix.Layout.Row = r; hr.fix.Layout.Column = 3;
                keys = {'start', 'min', 'max'};
                for k = 1:3
                    e = uieditfield(g, 'text', 'Placeholder', 'auto', 'BackgroundColor', C.field, ...
                        'HorizontalAlignment', 'right', ...
                        'ValueChangedFcn', @(src, ~) obj.setValue(p.name, keys{k}, src.Value));
                    e.Layout.Row = r; e.Layout.Column = 3 + k;
                    hr.(keys{k}) = e;
                end
                hr.hf = [];
                tok = regexp(p.name, '^centre(\d+)$', 'tokens', 'once');
                if hasHf && ~isempty(tok)
                    hr.hf = uicheckbox(g, 'Text', '', 'Tooltip', ...
                        sprintf('The multiplet on line %s', tok{1}), ...
                        'ValueChangedFcn', @(src, ~) obj.setHyperfine(str2double(tok{1}), src.Value));
                    hr.hf.Layout.Row = r; hr.hf.Layout.Column = 7;
                end
                obj.hRows(i) = hr;
            end
            if isempty(Pf)
                l = uilabel(g, 'Text', 'This fitter has no parameters to set.', 'FontColor', C.ink3);
                l.Layout.Row = 1; l.Layout.Column = [1 numel(cols)];
            end
        end

        function traceCallback(obj, src)
            obj.traceIdx = src.Value;
            obj.refresh();
        end

        function setHyperfine(obj, line, on)
            exp = getObjByName(obj.expName);
            fo = exp.fitOptions;
            lines = [];
            if isfield(fo, 'hyperfineLines'); lines = fo.hyperfineLines; end
            if on; lines = unique([lines(:)', line]); else; lines = setdiff(lines, line); end
            if isempty(lines)
                if isfield(fo, 'hyperfineLines'); fo = rmfield(fo, 'hyperfineLines'); end
            else
                fo.hyperfineLines = lines;
            end
            exp.fitOptions = fo;
            obj.say(sprintf(['Hyperfine on line%s %s. The window''s Hyperfine drop-down says ' ...
                'whether they are tested or forced. Press Fit now to use it.'], ...
                ExpFit.plural(numel(lines)), mat2str(lines)));
            obj.refresh();
        end

        function setValue(obj, nm, key, newData)
            % Fix / Start / Min / Max of a searched parameter, into fitOptions.
            r = find(strcmp({obj.rows.name}, nm), 1);
            if isempty(r); return; end
            row = obj.rows(r);
            exp = getObjByName(obj.expName);
            u = ExpFitParams.userOpts(exp.fitOptions);
            switch key
                case 'fix'
                    if newData
                        v = NaN;
                        if isfield(u.start, nm); v = u.start.(nm); end
                        if ~isfinite(v); v = row.value; end
                        if ~isfinite(v)
                            obj.say(sprintf('Type a Start value for %s first: that is what it is fixed at.', row.label));
                            obj.refresh(); return
                        end
                        u.fixed.(nm) = v;
                        if isfield(u.start, nm); u.start = rmfield(u.start, nm); end
                        msg = sprintf('%s fixed at %g.', row.label, v);
                    else
                        if isfield(u.fixed, nm)
                            u.start.(nm) = u.fixed.(nm);    % keep the number, as a start
                            u.fixed = rmfield(u.fixed, nm);
                        end
                        msg = sprintf('%s is free again (starting where it was fixed).', row.label);
                    end
                case 'start'
                    v = ExpFitParams.parse(newData);
                    if isnan(v) && ~isempty(strtrim(newData))
                        obj.say(sprintf('"%s" is not a number.', newData)); obj.refresh(); return
                    end
                    if isfield(u.fixed, nm)
                        if isnan(v)
                            obj.say(sprintf('%s is fixed: untick Fix to free it.', row.label)); obj.refresh(); return
                        end
                        u.fixed.(nm) = v;
                        msg = sprintf('%s fixed at %g.', row.label, v);
                    elseif isnan(v)
                        if isfield(u.start, nm); u.start = rmfield(u.start, nm); end
                        msg = sprintf('%s starts where the fitter chooses.', row.label);
                    else
                        u.start.(nm) = v;
                        msg = sprintf('%s starts at %g.', row.label, v);
                    end
                case {'min', 'max'}
                    v = ExpFitParams.parse(newData);
                    if isnan(v) && ~isempty(strtrim(newData))
                        obj.say(sprintf('"%s" is not a number.', newData)); obj.refresh(); return
                    end
                    lim = [NaN NaN];
                    if isfield(u.limits, nm); lim = u.limits.(nm); end
                    lim(1 + strcmp(key, 'max')) = v;
                    if all(isfinite(lim)) && lim(1) >= lim(2)
                        obj.say(sprintf('Min must be below Max (%g, %g).', lim(1), lim(2)));
                        obj.refresh(); return
                    end
                    if all(isnan(lim))
                        if isfield(u.limits, nm); u.limits = rmfield(u.limits, nm); end
                        msg = sprintf('%s: the fitter''s own range.', row.label);
                    else
                        u.limits.(nm) = lim;
                        msg = sprintf('%s kept within %s to %s.', row.label, ExpFitParams.num(lim(1), '-inf'), ...
                            ExpFitParams.num(lim(2), 'inf'));
                    end
                otherwise
                    return
            end
            obj.store(exp, u);
            obj.say([msg '  Press Fit now (or Refit in the window) to use it.']);
            obj.refresh();
        end

        function fitNow(obj)
            exp = getObjByName(obj.expName);
            if exp.currIter == 0 && ~exp.isRunning
                obj.say('No data to fit yet.'); return
            end
            obj.say('Fitting...'); drawnow
            try
                exp.requestFit();
                if exp.isRunning
                    obj.say('The fit runs when this average ends.');
                else
                    obj.say('Fitted.');
                end
            catch err
                obj.say(['The fit failed: ' err.message]);
            end
            obj.refresh();
        end

        function useFitted(obj)
            exp = getObjByName(obj.expName);
            u = ExpFitParams.userOpts(exp.fitOptions);
            k = 0;
            for r = obj.rows
                if r.settable && isfinite(r.value) && ~isfield(u.fixed, r.name)
                    u.start.(r.name) = r.value; k = k + 1;
                end
            end
            obj.store(exp, u);
            obj.say(sprintf('%d start value%s taken from the last fit.', k, ExpFit.plural(k)));
            obj.refresh();
        end

        function clearAll(obj)
            exp = getObjByName(obj.expName);
            fo = exp.fitOptions;
            f = intersect(fieldnames(fo), {'start', 'limits', 'fixed', 'hyperfineLines'});
            fo = rmfield(fo, f);
            exp.fitOptions = fo;
            obj.say('Everything set here is cleared: the fitter chooses again. Press Fit now to see it.');
            obj.refresh();
        end

        function saveDefaults(obj)
            exp = getObjByName(obj.expName);
            try
                file = ExpFit.saveDefaults(exp.fitSpec(), exp.fitOptions, exp.autoFit);
                obj.say(sprintf('Saved: every new %s starts with these settings (%s).', exp.name, file));
            catch err
                obj.say(['Not saved: ' err.message]);
            end
        end

        function resetDefaults(obj)
            exp = getObjByName(obj.expName);
            exp.ensureFitDefaults(true);
            [~, ~, file] = ExpFit.loadDefaults(exp.fitSpec());
            if isfile(file)
                obj.say(sprintf('Back to the defaults (%s). Press Fit now to use them.', file));
            else
                obj.say('No defaults file yet: everything is back to the fitter''s own. Press Fit now.');
            end
            obj.refresh();
        end

        function openDefaults(obj)
            try
                ExpFit.editDefaults(getObjByName(obj.expName));
            catch err
                obj.say(err.message);
            end
        end

        function copyTable(obj)
            exp = getObjByName(obj.expName);
            rec = exp.fitOf(exp.currentView());
            txt = {regexprep(obj.lblHead.Text, '<[^>]*>|&[a-z]+;', ' '), ''};
            txt = [txt, reshape(cellstr(obj.txtFormula.Value), 1, []), {''}];
            P = [];
            if ~isempty(rec) && ~isempty(rec.traces)
                t = rec.traces(min(obj.traceIdx, numel(rec.traces)));
                if isstruct(t.out) && isfield(t.out, 'params'); P = ExpFitParams.complete(t.out.params); end
            end
            for p = P
                txt{end+1} = sprintf('%-22s %-28s %-6s %s', strtrim(ExpFit.texToPlain(p.label)), ...
                    ExpFitParams.valueText(p), ExpFitParams.unitText(p.unit), p.note); %#ok<AGROW>
            end
            clipboard('copy', strjoin(txt, newline));
            obj.say('Copied.');
        end

        function store(~, exp, u)
            fo = exp.fitOptions;
            for k = {'start', 'limits', 'fixed'}
                if isempty(fieldnames(u.(k{1})))
                    if isfield(fo, k{1}); fo = rmfield(fo, k{1}); end
                else
                    fo.(k{1}) = u.(k{1});
                end
            end
            exp.fitOptions = fo;
        end

        function say(obj, msg)
            if ~isempty(obj.lblStatus) && isvalid(obj.lblStatus); obj.lblStatus.Text = msg; end
        end
    end

    %% Helpers
    methods (Static, Access = private)
        function u = userOpts(fo)
            % fitOptions' start / limits / fixed, always as structs
            u = struct('start', struct(), 'limits', struct(), 'fixed', struct(), 'all', fo);
            for k = {'start', 'limits', 'fixed'}
                if isfield(fo, k{1}) && isstruct(fo.(k{1})); u.(k{1}) = fo.(k{1}); end
            end
        end

        function P = fromSpec(spec)
            % Before the first fit: the spec's settable parameters, values unknown.
            P = ExpFitParams.complete(struct('name', {}, 'label', {}, 'unit', {}));
            for p = spec.params
                P(end+1) = ExpFitParams.complete(struct('name', p.name, 'label', p.label, ...
                    'unit', p.unit, 'settable', true, 'kind', 'nonlinear')); %#ok<AGROW>
            end
        end

        function P = complete(P)
            % Every field the window reads, whatever the fitter filled in.
            dflt = struct('name', '', 'label', '', 'unit', '', 'value', NaN, 'err', NaN, ...
                'lo', NaN, 'hi', NaN, 'start', NaN, 'fixed', false, 'settable', false, ...
                'kind', '', 'note', '');
            Q = repmat(dflt, 1, numel(P));
            for i = 1:numel(P)
                for f = fieldnames(dflt)'
                    if isfield(P, f{1}) && ~isempty(P(i).(f{1})); Q(i).(f{1}) = P(i).(f{1}); end
                end
                Q(i).settable = logical(Q(i).settable);
                Q(i).fixed = logical(Q(i).fixed);
                if isempty(Q(i).label); Q(i).label = Q(i).name; end
            end
            P = Q;
        end

        function s = labelHtml(p)
            % The fitter's TeX label with real sub/superscripts; the code name beside it, small,
            % when the label alone does not say it (c_{1,1} is slope1).
            s = sprintf('<b>%s</b>', ExpFit.texToHtml(p.label));
            plain = regexprep(ExpFit.texToPlain(p.label), '[^a-zA-Z0-9]', '');
            if ~strcmpi(plain, regexprep(p.name, '[^a-zA-Z0-9]', ''))
                s = sprintf('%s <font color="#8a8a86"><small>%s</small></font>', s, p.name);
            end
        end

        function s = valueHtml(p)
            u = ExpFitParams.unitText(p.unit);
            if ~isfinite(p.value)
                s = '<font color="#9a9a96">&ndash;</font>';
            elseif p.fixed
                s = sprintf('%s %s <font color="#a06a00">(fixed)</font>', ExpFitParams.fmt(p.value), u);
            elseif isfinite(p.err)
                s = sprintf('%s <font color="#7a7a76">&plusmn; %s</font> %s', ...
                    ExpFitParams.fmt(p.value), ExpFitParams.fmt(p.err, 2), u);
            else
                s = sprintf('%s %s', ExpFitParams.fmt(p.value), u);
            end
            note = strtrim(char(p.note));
            if strcmp(note, 'fixed'); note = ''; end
            if ~isempty(note)
                col = '#8a8a86';
                if contains(note, 'bound') || contains(note, 'clear it'); col = '#a06a00'; end
                s = sprintf('%s &nbsp; <font color="%s"><small>%s</small></font>', s, col, ...
                    ExpFitParams.html(note));
            end
        end

        function s = valueText(p)
            if ~isfinite(p.value); s = ''; return; end
            if p.fixed
                s = sprintf('%.6g  (fixed)', p.value);
            elseif isfinite(p.err)
                s = sprintf('%.6g %s %.2g', p.value, char(177), p.err);
            else
                s = sprintf('%.6g', p.value);
            end
        end

        function s = fmt(v, sig)
            if ~exist('sig', 'var'); sig = 6; end
            s = sprintf(sprintf('%%.%dg', sig), v);
        end

        function s = usedText(p)
            s = '';
            if ~p.settable; return; end
            if p.fixed; s = 'The last fit held it fixed.'; return; end
            parts = {};
            if isfinite(p.start); parts{end+1} = sprintf('started at %.4g', p.start); end
            if isfinite(p.lo) || isfinite(p.hi)
                parts{end+1} = sprintf('searched %s to %s', ExpFitParams.num(p.lo, '-inf'), ExpFitParams.num(p.hi, 'inf'));
            end
            if isempty(parts); return; end
            s = ['The last fit ' strjoin(parts, ', ') '.'];
        end

        function s = unitText(u)
            s = char(u);
            if strcmp(s, 'us'); s = [char(181) 's']; end
            if strcmp(s, '1/us'); s = ['1/' char(181) 's']; end
        end

        function s = html(s)
            s = strrep(strrep(strrep(char(s), '&', '&amp;'), '<', '&lt;'), '>', '&gt;');
        end

        function s = num(v, blank)
            if ~exist('blank', 'var'); blank = ''; end
            if isempty(v) || ~isfinite(v); s = blank; else; s = sprintf('%.6g', v); end
        end

        function v = parse(s)
            if isnumeric(s); v = s; return; end
            s = strtrim(char(s));
            if isempty(s); v = NaN; return; end
            v = str2double(s);
        end
    end
end
