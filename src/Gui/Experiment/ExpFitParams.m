classdef ExpFitParams < EventListener
    %EXPFITPARAMS The fit's parameter dialog, opened from the experiment window's Parameters...
    %button. OPT-IN: nothing in it shows, and nothing about the fit changes, until it is opened
    %and something is set. It is for when a fit struggles, and for debugging one:
    %
    %   - the model's formula, as the fitter states it (out.formula)
    %   - every parameter with its value and error -- the nonlinear ones the fitter searches,
    %     the linear ones it solves exactly, and the derived numbers (out.params)
    %   - for the nonlinear ones: Fix, Start, Min and Max. Blank = the fitter's own. They go
    %     into the experiment's fitOptions as start / limits / fixed, so every later fit uses
    %     them -- the window's Fit button, Auto-fit and a.fit in a script alike -- until they
    %     are cleared. "Fit used" shows the start and range the last fit actually used.
    %   - ESR: a Hyperfine tick per NV line (fitOptions.hyperfineLines): fit once, see the
    %     numbered lines, tick the ones that get the 14N/15N multiplet, fit again. The
    %     window's Hyperfine drop-down says whether they are tested or forced.
    %
    %   ExpFitParams.open(expName)        % open, or bring to the front
    %   ExpFitParams.refreshFor(expName)  % after a fit or a view change (the window calls it)
    %   ExpFitParams.closeFor(expName)    % with the experiment window

    properties (Access = private)
        expName
        fig
        txtHead
        txtFormula
        rowTrace
        popupTrace
        tbl
        txtStatus
        rows = struct('name', {}, 'settable', {}, 'value', {}, 'label', {}, 'line', {})
        cols                % column keys, in table order
        traceIdx = 1
    end

    properties (Constant, Access = private)
        TAG_PREFIX = 'ExpFitParams:'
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
            w = 1000; h = 560;
            obj.fig = figure('Name', sprintf('%s - Fit parameters', obj.expName), ...
                'NumberTitle', 'off', 'MenuBar', 'none', 'ToolBar', 'none', ...
                'Color', C.window, 'Position', [max(20, (scr(3) - w)/2), max(40, (scr(4) - h)/2), w, h], ...
                'Tag', [ExpFitParams.TAG_PREFIX obj.expName], 'HandleVisibility', 'callback', ...
                'UserData', obj, 'CloseRequestFcn', @(~, ~) obj.close());
            box = uix.VBox('Parent', obj.fig, 'Padding', 8, 'Spacing', 6, 'BackgroundColor', C.window);

            obj.txtHead = uicontrol('Parent', box, 'Style', 'text', 'FontSize', 10, 'FontWeight', 'bold', ...
                'HorizontalAlignment', 'left', 'ForegroundColor', C.ink, 'BackgroundColor', C.window);
            obj.txtFormula = uicontrol('Parent', box, 'Style', 'edit', 'Max', 2, 'Min', 0, ...
                'Enable', 'inactive', 'HorizontalAlignment', 'left', 'FontName', 'FixedWidth', ...
                'FontSize', 9, 'ForegroundColor', C.ink, 'BackgroundColor', C.surface, ...
                'Tooltip', 'The model, as the fitter states it (out.formula), with the names below');

            obj.rowTrace = uix.HBox('Parent', box, 'Spacing', 6, 'BackgroundColor', C.window);
            uicontrol('Parent', obj.rowTrace, 'Style', 'text', 'String', 'Values of', 'FontSize', 9, ...
                'HorizontalAlignment', 'left', 'ForegroundColor', C.ink2, 'BackgroundColor', C.window);
            obj.popupTrace = uicontrol('Parent', obj.rowTrace, 'Style', 'popup', 'String', {' '}, ...
                'FontSize', 9, 'BackgroundColor', C.field, ...
                'Tooltip', 'This view fits every trace on its own; the settings below apply to all of them', ...
                'Callback', @(src, ~) obj.traceCallback(src));
            uix.Empty('Parent', obj.rowTrace);
            obj.rowTrace.Widths = [60, 220, -1];

            obj.tbl = uitable('Parent', box, 'RowName', [], 'FontSize', 9, ...
                'CellEditCallback', @(~, ev) obj.cellEdit(ev));

            uicontrol('Parent', box, 'Style', 'text', 'FontSize', 8.5, 'HorizontalAlignment', 'left', ...
                'ForegroundColor', C.ink3, 'BackgroundColor', C.window, 'String', ...
                ['Fix / Start / Min / Max work on the white rows (the parameters the fitter searches); ' ...
                 'the grey ones are solved exactly at every step, or derived. Blank = the fitter''s ' ...
                 'own. Set values stay with the experiment (a.fitOptions.start / limits / fixed) and ' ...
                 'every later fit uses them until cleared. Nothing is refitted until you press Fit.']);

            r = uix.HBox('Parent', box, 'Spacing', 8, 'BackgroundColor', C.window);
            bFit = uicontrol('Parent', r, 'Style', 'pushbutton', 'String', 'Fit now', ...
                'Tooltip', 'Fit with these settings (during a run: when the current average ends)', ...
                'Callback', @(~, ~) obj.fitNow());
            bUse = uicontrol('Parent', r, 'Style', 'pushbutton', 'String', 'Fitted values as starts', ...
                'Tooltip', 'Start every free parameter where the last fit put it', ...
                'Callback', @(~, ~) obj.useFitted());
            bClr = uicontrol('Parent', r, 'Style', 'pushbutton', 'String', 'Clear all (back to automatic)', ...
                'Tooltip', 'Remove every start, limit, fixed value (and ESR line tick) set here', ...
                'Callback', @(~, ~) obj.clearAll());
            bCopy = uicontrol('Parent', r, 'Style', 'pushbutton', 'String', 'Copy table', ...
                'Tooltip', 'The formula and every parameter, as text, to the clipboard', ...
                'Callback', @(~, ~) obj.copyTable());
            uix.Empty('Parent', r);
            r.Widths = [110, 170, 200, 100, -1];
            MainGuiStyle.paintButton(bFit, 'pending');
            for b = [bUse, bClr, bCopy]; MainGuiStyle.paintButton(b, 'normal'); end

            obj.txtStatus = uicontrol('Parent', box, 'Style', 'text', 'FontSize', 9, ...
                'HorizontalAlignment', 'left', 'ForegroundColor', C.ink2, 'BackgroundColor', C.window, ...
                'String', '');
            box.Heights = [20, 92, 24, -1, 30, 30, 18];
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

            % which trace's numbers (alternate / raw views fit each trace on its own)
            out = [];
            if ~isempty(rec) && ~isempty(rec.traces)
                names = {rec.traces.name};
                names(cellfun(@isempty, names)) = {'(the fit)'};
                obj.traceIdx = min(max(obj.traceIdx, 1), numel(rec.traces));
                set(obj.popupTrace, 'String', names, 'Value', obj.traceIdx);
                multi = numel(rec.traces) > 1;
                t = rec.traces(obj.traceIdx);
                if t.ok && isstruct(t.out); out = t.out; end
                head = sprintf('%s  -  %s view  -  %d average%s  -  fitted %s', rec.fitter, view, ...
                    rec.averages, ExpFit.plural(rec.averages), rec.time(12:end));
                if ~t.ok; head = sprintf('%s  -  this trace did not fit: %s', head, t.why); end
            else
                multi = false;
                head = sprintf('%s  -  %s view  -  no fit yet: the settable parameters, with what you set', ...
                    spec.fitter, view);
            end
            set(obj.rowTrace.Children, 'Visible', BooleanHelper.boolToOnOff(multi));
            set(obj.txtHead, 'String', head);

            formula = {};
            if isstruct(out) && isfield(out, 'formula') && iscell(out.formula); formula = out.formula; end
            if isempty(formula)
                if isempty(out)
                    formula = {'(the formula comes with the first fit)'};
                else
                    formula = {sprintf('(%s does not state its formula)', spec.fitter)};
                end
            end
            set(obj.txtFormula, 'String', formula);

            P = [];
            if isstruct(out) && isfield(out, 'params') && ~isempty(out.params); P = out.params; end
            if isempty(P); P = ExpFitParams.fromSpec(spec); end
            obj.fillTable(P, opts, spec);
        end
    end

    methods (Access = private)
        function fillTable(obj, P, opts, spec)
            P = ExpFitParams.complete(P);
            % settable first, then the rest, each in the fitter's order
            P = [P([P.settable]), P(~[P.settable])];
            % a name set by the user that this fit does not list (an old setting, another model)
            set1 = [fieldnames(opts.start); fieldnames(opts.limits); fieldnames(opts.fixed)];
            for n = unique(set1)'
                if ~ismember(n{1}, {P.name})
                    q = ExpFitParams.complete(struct('name', n{1}, 'label', n{1}, 'settable', true, ...
                        'note', 'set here, but not a parameter of this fit -- clear it'));
                    P = [q, P]; %#ok<AGROW>
                end
            end

            hf = spec.lineHyperfine;
            obj.cols = {'param', 'value', 'unit', 'fix', 'start', 'min', 'max'};
            names = {'Parameter', 'Value', 'Unit', 'Fix', 'Start', 'Min', 'Max'};
            fmt = {'char', 'char', 'char', 'logical', 'char', 'char', 'char'};
            edt = [false false false true true true true];
            widths = {150, 150, 45, 32, 70, 70, 70};
            if hf
                obj.cols{end+1} = 'hf'; names{end+1} = 'Hyperfine'; fmt{end+1} = 'logical';
                edt(end+1) = true; widths{end+1} = 62;
            end
            obj.cols = [obj.cols, {'used', 'note'}];
            names = [names, {'Fit used', 'Note'}];
            fmt = [fmt, {'char', 'char'}];
            edt = [edt, false, false];
            widths = [widths, {190, 'auto'}];

            hfLines = [];
            if isfield(opts.all, 'hyperfineLines'); hfLines = opts.all.hyperfineLines; end
            n = numel(P);
            D = cell(n, numel(obj.cols));
            bg = zeros(n, 3);
            obj.rows = struct('name', {}, 'settable', {}, 'value', {}, 'label', {}, 'line', {});
            for i = 1:n
                p = P(i);
                lineK = NaN;
                tok = regexp(p.name, '^centre(\d+)$', 'tokens', 'once');
                if ~isempty(tok); lineK = str2double(tok{1}); end
                isFixed = isfield(opts.fixed, p.name);
                lim = [NaN NaN];
                if isfield(opts.limits, p.name); lim = opts.limits.(p.name); end
                st = NaN;
                if isFixed; st = opts.fixed.(p.name); elseif isfield(opts.start, p.name); st = opts.start.(p.name); end
                for c = 1:numel(obj.cols)
                    switch obj.cols{c}
                        case 'param'; v = ExpFitParams.labelOf(p);
                        case 'value'; v = ExpFitParams.valueText(p);
                        case 'unit';  v = ExpFitParams.unitText(p.unit);
                        case 'fix';   v = p.settable && isFixed;
                        case 'start'; v = ExpFitParams.num(st);
                        case 'min';   v = ExpFitParams.num(lim(1));
                        case 'max';   v = ExpFitParams.num(lim(2));
                        case 'hf';    v = isfinite(lineK) && ismember(lineK, hfLines);
                        case 'used';  v = ExpFitParams.usedText(p);
                        case 'note';  v = p.note;
                    end
                    D{i, c} = v;
                end
                if p.settable; bg(i,:) = [1 1 1]; else; bg(i,:) = [0.94 0.94 0.935]; end
                obj.rows(i) = struct('name', p.name, 'settable', p.settable, 'value', p.value, ...
                    'label', ExpFitParams.labelOf(p), 'line', lineK);
            end
            if n == 0; bg = [1 1 1]; end
            set(obj.tbl, 'ColumnName', names, 'ColumnFormat', fmt, 'ColumnEditable', edt, ...
                'ColumnWidth', widths, 'Data', D, 'BackgroundColor', bg, 'RowStriping', 'on');
        end

        function traceCallback(obj, src)
            obj.traceIdx = src.Value;
            obj.refresh();
        end

        function cellEdit(obj, ev)
            r = ev.Indices(1); c = ev.Indices(2);
            if r > numel(obj.rows); return; end
            row = obj.rows(r);
            key = obj.cols{c};
            exp = getObjByName(obj.expName);
            fo = exp.fitOptions;
            u = ExpFitParams.userOpts(fo);
            if strcmp(key, 'hf')
                if ~isfinite(row.line)
                    obj.say('The Hyperfine tick is for the NV lines'' centres (centre1, centre2, ...).');
                    obj.refresh(); return
                end
                lines = [];
                if isfield(fo, 'hyperfineLines'); lines = fo.hyperfineLines; end
                if ev.NewData; lines = unique([lines(:)', row.line]); else; lines = setdiff(lines, row.line); end
                if isempty(lines)
                    if isfield(fo, 'hyperfineLines'); fo = rmfield(fo, 'hyperfineLines'); end
                else
                    fo.hyperfineLines = lines;
                end
                exp.fitOptions = fo;
                obj.say(sprintf(['Hyperfine on line%s %s. The window''s Hyperfine drop-down says ' ...
                    'whether they are tested or forced. Press Fit to use it.'], ...
                    ExpFit.plural(numel(lines)), mat2str(lines)));
                obj.refresh(); return
            end
            if ~row.settable
                obj.say(sprintf(['%s is solved exactly at every step (or derived from the others), so ' ...
                    'it takes no start, limit or fixed value.'], row.label));
                obj.refresh(); return
            end
            nm = row.name;
            switch key
                case 'fix'
                    if ev.NewData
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
                    v = ExpFitParams.parse(ev.NewData);
                    if isnan(v) && ~isempty(strtrim(ev.NewData))
                        obj.say(sprintf('"%s" is not a number.', ev.NewData)); obj.refresh(); return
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
                    v = ExpFitParams.parse(ev.NewData);
                    if isnan(v) && ~isempty(strtrim(ev.NewData))
                        obj.say(sprintf('"%s" is not a number.', ev.NewData)); obj.refresh(); return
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
                    obj.refresh(); return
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
            obj.say('Everything set here is cleared: the fitter chooses again. Press Fit to see it.');
            obj.refresh();
        end

        function copyTable(obj)
            txt = [{get(obj.txtHead, 'String'), ''}, reshape(cellstr(get(obj.txtFormula, 'String')), 1, []), {''}];
            D = obj.tbl.Data;
            iP = find(strcmp(obj.cols, 'param')); iV = find(strcmp(obj.cols, 'value'));
            iU = find(strcmp(obj.cols, 'unit')); iN = find(strcmp(obj.cols, 'note'));
            for i = 1:size(D, 1)
                txt{end+1} = sprintf('%-24s %-26s %-6s %s', D{i, iP}, D{i, iV}, D{i, iU}, D{i, iN}); %#ok<AGROW>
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
            if ~isempty(obj.txtStatus) && isvalid(obj.txtStatus); set(obj.txtStatus, 'String', msg); end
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
            % Every field the table reads, whatever the fitter filled in.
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

        function s = labelOf(p)
            s = strtrim(ExpFit.texToPlain(p.label));
            if ~strcmp(s, p.name); s = sprintf('%s   [%s]', s, p.name); end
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

        function s = usedText(p)
            s = '';
            if ~p.settable; return; end
            if p.fixed; s = 'held fixed'; return; end
            parts = {};
            if isfinite(p.start); parts{end+1} = sprintf('start %.4g', p.start); end
            if isfinite(p.lo) || isfinite(p.hi)
                parts{end+1} = sprintf('range %s to %s', ExpFitParams.num(p.lo, '-inf'), ExpFitParams.num(p.hi, 'inf'));
            end
            s = strjoin(parts, ',  ');
        end

        function s = unitText(u)
            s = strrep(char(u), 'us', [char(181) 's']);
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
