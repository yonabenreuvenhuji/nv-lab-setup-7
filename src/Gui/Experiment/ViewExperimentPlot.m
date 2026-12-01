classdef ViewExperimentPlot < ViewVBox & EventListener
    %VIEWEXPERIMENTPLOT The experiment window: the live plot, its fit, and the run's controls.
    %
    %   +--------------------------------------------+--------------+
    %   |                                            | Fit          |
    %   |   live plot, with the fit's curve and      |  [Fit][Clear]|
    %   |   the fit's numbers as its title           |  options     |
    %   |                                            |  Auto-fit    |
    %   +----------------------+---------------------+  results     |
    %   | residuals (optional) | spectrum / scan     |              |
    %   +----------------------+---------------------+--------------+
    %   | averages: n of N, time per average, left   | this average |
    %   | [Start] [Restart] (View) [Open In Figure] [Save] status   |
    %   | [                  Halt Experiment                       ] |
    %
    % THE FIT is the experiment's robust fitter (esrFitRobust, rabiFitRobust, ...), run on what
    % the plot shows: a.fit from a script does the same thing as the Fit button. The options
    % are the experiment's (ExpFit, fitSpec); an experiment without one shows no panel. The
    % fit's panels (residuals, Ramsey's fringe spectrum, Rabi's frequency scan) are drawn below
    % the plot when their options are ticked.
    %
    % OPEN IN FIGURE is a copy of the plot area as it is: the envelopes picked, a projection
    % hidden, "Show without", the panels. The saved .png and .fig are the same copy. The
    % fitter's own figure is on its right-click menu.
    %
    % SAVE writes the run now -- over the file it was saved to, else where the autosave would
    % put it -- fits included. The status beside it follows the run: not saved, saved, changed
    % since (a new fit, more averages), or what the autosave will do while running.

    properties (Access = private)
        expName

        vAxes
        plotArea            % the plot and, below it, its panels (residuals, spectrum / scan)
        bottomRow
        axPanels            % the two panel axes, filled by drawPanels
        progressbarAverages
        progressbarParameters
        btnStartStop
        btnRestart
        btnOpenInFig
        btnSave
        txtSaveStatus
        menuAutosave        % on the Save button's right-click menu: ticked = autosave when the run ends
        cbxBackground       % "Subtract BG": only for experiments with a backgroundKcps (DAQ_father_class's ExpESR)
        txtViewTitle        % the view selector: a title and one button per view (segmented)
        viewBtns            % gobjects; UserData = 'normal' | 'alternate' | 'raw'
        btnEmergencyStop

        % fit panel
        hasFitPanel = false
        btnFit
        btnClearFit
        txtFitWhat
        fitControls         % struct array: the spec's control, plus its handle (h)
        popupAutoFit
        popupRemove         % "Show without": a part of the model taken out of the fit and the data
        removeKeys = {''}   % its items' keys (plotShow.remove)
        cbShowData          % show: the data points, the fit, its envelopes (exp.plotShow)
        cbShowFit
        cbShowEnv
        btnEnvMenu          % beside Envelopes: which ones (decay, each frequency), a pop-over checklist
        envPanel            % that pop-over: a panel over the window, hidden until the arrow is pressed
        btnFitParams       % the parameter dialog (ExpFitParams): opt-in, nothing shown until asked
        txtFitResult
        btnFitCopy
        btnFitWorkspace

        % timing, for the time left
        resumeTic = []
        resumeIter = 0
    end

    properties (Constant, Access = private)
        AUTOFIT_VALUES = {'off', 'end', 'average'}
        AUTOFIT_ITEMS = {'Off', 'When the run ends', 'After every average'}
        FIT_PANEL_WIDTH = 286
        COLOR_SAVED = [0.86 0.93 0.87]      % (main window palette: pale green)
        COLOR_UNSAVED = [1.00 0.93 0.76]    % pale amber, as a pending target
        COLOR_RUNNING = [0.88 0.92 0.98]    % pale blue
        COLOR_EMPTY = [0.925 0.925 0.915]   % read-only grey
    end

    methods
        function obj = ViewExperimentPlot(expName, parent, controller)
            padding = 8;
            spacing = 6;
            obj@ViewVBox(parent, controller, padding, spacing);
            obj@EventListener({expName, SaveLoadCatExp.NAME});
            obj.expName = expName;
            exp = getExpByName(expName);

            fig = obj.component;    % for brevity

            %%% Plot, and the fit panel beside it
            boxMain = uix.HBox('Parent', fig, 'Spacing', 8);
            % The plot, and below it the fit's panels (residuals, Ramsey's fringe spectrum,
            % Rabi's frequency scan) when their options are on: drawPanels. Open In Figure and
            % the saved .png copy this whole area (ExpFit.copyView).
            obj.plotArea = uix.VBox('Parent', boxMain, 'Spacing', 2);
            obj.vAxes = axes('Parent', uicontainer('Parent', obj.plotArea), ...
                'NextPlot', 'replacechildren', ...
                'OuterPosition', [-0.02 0 1.06 1], ...
                'UserData', 'experiment');     % To be plotted on by the Experiment
            obj.bottomRow = uix.HBox('Parent', obj.plotArea, 'Spacing', 8);
            obj.axPanels = gobjects(1, 2);
            for k = 1:2
                obj.axPanels(k) = axes('Parent', uicontainer('Parent', obj.bottomRow), ...
                    'OuterPosition', [0 0 1 1], 'Visible', 'off', 'HandleVisibility', 'callback');
            end
            obj.bottomRow.Widths = [-1, 0];
            obj.plotArea.Heights = [-1, 0];
            exp.plotArea = obj.plotArea;
            obj.hasFitPanel = ~isempty(exp.fitSpec());
            if obj.hasFitPanel
                exp.ensureFitDefaults();    % this kind of experiment's defaults (fitDefaults\<key>.json)
                obj.buildFitPanel(boxMain, exp);
                boxMain.Widths = [-1, obj.FIT_PANEL_WIDTH];
            end

            %%% Progress: averages, and the current average's points
            boxProgress = uix.HBox('Parent', fig, 'Spacing', 12);
            obj.progressbarAverages = progressbar(boxProgress, 0, 'Averages');
            obj.progressbarParameters = progressbar(boxProgress, 0, 'This average');
            boxProgress.Widths = [-3, -2];
            axes();  % So as not to accidently overwrite on these axes

            %%% Run, view, figure, save
            hboxControls = uix.HBox('Parent', fig, 'Spacing', 8);
            obj.btnStartStop = ButtonStartStop(hboxControls, 'Start', 'Pause');
                obj.btnStartStop.startCallback = @obj.btnStartCallback;
                obj.btnStartStop.stopCallback  = @obj.btnStopCallback;
            if exp.isPastRun
                % A past run (pastRun) does not run: Restart is where another file is loaded
                obj.btnRestart = uicontrol(obj.PROP_BUTTON_BIG_BLUE{:}, ...
                    'Parent', hboxControls, ...
                    'String', 'Load...', ...
                    'Tooltip', sprintf('Open another saved %s run in this window', exp.NAME), ...
                    'Callback', @(~, ~) obj.loadPastCallback());
            else
                obj.btnRestart = uicontrol(obj.PROP_BUTTON_BIG_BLUE{:}, ...
                    'Parent', hboxControls, ...
                    'String', 'Restart', ...
                    'Callback', @obj.btnRestartCallback);
            end
            wView = obj.buildViewSelector(hboxControls, exp);
            if isMATLABReleaseOlderThan('R2025a')
                openLabel = '<html><center>Open In<br />Figure</center></html>';  % Java-based uicontrols render HTML
            else
                openLabel = sprintf('Open In\nFigure');     % R2025a+ uicontrols show HTML as raw text
            end
            obj.btnOpenInFig = uicontrol(obj.PROP_BUTTON{:}, ...
                'Parent', hboxControls, ...
                'String', openLabel, ...
                'Tooltip', ['The plot as it is here, in a figure of its own: the fit, the envelopes ' ...
                            'picked, what is hidden or taken out, the panels below. Right-click: the ' ...
                            'fitter''s own figure.'], ...
                'Callback', @obj.btnOpenInFigureCallback);
            if obj.hasFitPanel
                cmOpen = uicontextmenu(ancestor(hboxControls, 'figure'));
                uimenu(cmOpen, 'Label', sprintf('The fitter''s own figure (%s, refits)', exp.fitSpec().fitter), ...
                    'Callback', @(~, ~) obj.fitterFigureCallback());
                obj.btnOpenInFig.UIContextMenu = cmOpen;
            end
            obj.buildSave(hboxControls);
            hboxControls.Widths = [-1, 90, wView, 80, 230];
            hboxControls.MinimumWidths = [150, 90, wView, 80, 230];
            if isprop(exp, 'backgroundKcps')
                % Background subtraction (ESR): enabled only when the experiment's background
                % is above its threshold -- see refreshControls
                obj.cbxBackground = uicontrol(obj.PROP_CHECKBOX{:}, ...
                    'Parent', hboxControls, ...
                    'String', 'Subtract BG', ...
                    'Callback', @obj.cbxBackgroundCallback);
                hboxControls.Widths(end + 1) = 150;
                hboxControls.MinimumWidths(end + 1) = 150;
            end
            wControls = sum(hboxControls.MinimumWidths) ...
                + (numel(hboxControls.MinimumWidths) - 1)*hboxControls.Spacing + 2*padding;

            obj.btnEmergencyStop = uicontrol(obj.PROP_BUTTON_BIG_RED{:}, ...
                'Parent', fig, ...
                'String', 'Halt Experiment', ...
                'Callback', @obj.btnEmergencyStopCallback);

            fig.Heights = [-1, 42, 50, 36];
            obj.applyMainStyle();

            obj.height = 640 + obj.hasFitPanel * 30;    % the panel's Show row
            obj.width = max([wControls, 760 + obj.hasFitPanel * (obj.FIT_PANEL_WIDTH + 8)]);

            exp.addGraphicAxes(obj.vAxes); % So that experiment could plot on it
            exp.plotResults;
            obj.refresh;
            obj.update;
        end
    end

    %% Building
    methods (Access = private)
        function applyMainStyle(obj)
            % The main window's look (MainGuiStyle) on this window's buttons and text:
            % colours, fonts and weights only -- no size or position changes.
            %   Start / Pause   blue / brick red (was green / red)
            %   Restart, Open In Figure, Save   plain buttons (Restart was bright blue)
            %   Halt Experiment brick red, like the main window's Halt
            %   Fit             blue (the panel's main action); Clear, Copy, To workspace quiet
            %   text            secondary ink, 9 pt; headings bold
            C = MainGuiStyle.col();
            obj.btnStartStop.colors = {C.accent, C.stop};
            obj.btnStartStop.isRunning = obj.btnStartStop.isRunning;    % repaint
            set(obj.btnStartStop.component, 'FontSize', 13, 'ForegroundColor', [1 1 1], 'FontWeight', 'bold');
            MainGuiStyle.paintButton(obj.btnRestart, 'normal');
            set(obj.btnRestart, 'FontWeight', 'bold', 'FontSize', 11);
            MainGuiStyle.paintButton(obj.btnOpenInFig, 'normal');
            MainGuiStyle.paintButton(obj.btnSave, 'normal');
            set(obj.btnSave, 'FontWeight', 'bold');
            MainGuiStyle.paintButton(obj.btnEmergencyStop, 'stop');
            set(obj.btnEmergencyStop, 'FontSize', 12);
            set(obj.txtSaveStatus, 'FontSize', 9, 'ForegroundColor', C.ink);
            if ~isempty(obj.cbxBackground)
                set(obj.cbxBackground, 'FontSize', 9, 'ForegroundColor', C.ink);
            end

            % View selector: a small title over segmented buttons (painted in refreshControls)
            set(obj.txtViewTitle, 'FontSize', 9, 'ForegroundColor', C.ink2);

            % Progress bars: blue fill on white, normal-weight titles
            for ax = [obj.progressbarAverages, obj.progressbarParameters]
                set(ax, 'Color', [1 1 1], 'XColor', C.line, 'YColor', C.line, 'Box', 'on');
                set(findobj(ax, 'Tag', 'ProgressbarFill'), 'FaceColor', C.accent);
                set(ax.Title, 'FontWeight', 'normal', 'FontSize', 9, 'Color', C.ink2);
            end

            if obj.hasFitPanel
                MainGuiStyle.paintButton(obj.btnFit, 'pending');
                MainGuiStyle.paintButton(obj.btnClearFit, 'quiet');
                MainGuiStyle.paintButton(obj.btnFitCopy, 'quiet');
                MainGuiStyle.paintButton(obj.btnFitWorkspace, 'quiet');
                MainGuiStyle.paintButton(obj.btnFitParams, 'quiet');
                set(obj.txtFitWhat, 'FontSize', 9, 'ForegroundColor', C.ink3);
                set(obj.txtFitResult, 'ForegroundColor', C.ink, 'BackgroundColor', C.surface);
                set(obj.popupAutoFit, 'FontSize', 9, 'ForegroundColor', C.ink, 'BackgroundColor', C.field);
                panel = ancestor(obj.btnFit, 'uipanel');
                if ~isempty(panel); MainGuiStyle.borderColor(panel, C.line); end
                % headings and labels in the panel
                texts = findobj(panel, 'Style', 'text');
                set(texts, 'ForegroundColor', C.ink2, 'FontSize', 9);
                set(findobj(texts, 'FontWeight', 'bold'), 'ForegroundColor', C.ink);
                set(obj.txtFitWhat, 'ForegroundColor', C.ink3);
                set(findobj(panel, 'Style', 'checkbox'), 'ForegroundColor', C.ink, 'FontSize', 9);
                set(findobj(panel, 'Style', 'popupmenu'), 'ForegroundColor', C.ink, 'BackgroundColor', C.field);
                set(findobj(panel, 'Style', 'edit', 'Enable', 'on'), 'ForegroundColor', C.ink, 'BackgroundColor', C.field);
                % the panel's heading ("Fit  (esrFitRobust)") a little larger
                for t = findobj(panel, 'Style', 'text')'
                    if startsWith(t.String, 'Fit  ('); set(t, 'FontSize', 10); end
                end
            end
        end

        function wTotal = buildViewSelector(obj, parent, exp)
            % Normal | the experiment's alternate view | the raw detection windows, as a
            % segmented control: one button per view, the one shown filled blue. (It was a
            % radio-button group, whose frame drew a hard black border on R2025a+ figures, and
            % whose round radio marks cannot be styled.)
            strings = {exp.displayType1, Spcm.localiseUnits(exp.displayType2)};   % older experiments say 'kcps'
            tags = {'normal', 'alternate'};
            tips = {'The normalised data (signal / reference)', ...
                    'The experiment''s second view'};
            if strcmp(exp.displayType2, ExpPlotStyle.VIEW_DIFFERENCE)
                tips{2} = 'The difference of the two projections, |0> - |1>, with their errors combined';
            end
            if exp.hasRawView()
                strings{end+1} = exp.displayTypeRaw;
                tags{end+1} = 'raw';
                tips{end+1} = 'Every detection window on its own, in counts, before any ratio';
            end
            box = uix.VBox('Parent', parent, 'Spacing', 1);
            obj.txtViewTitle = uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', box, 'String', 'View', ...
                'HorizontalAlignment', 'left');
            row = uix.HBox('Parent', box, 'Spacing', 2);
            widths = zeros(1, numel(strings));
            obj.viewBtns = gobjects(1, numel(strings));
            for i = 1:numel(strings)
                widths(i) = 26 + 7*numel(strings{i});
                obj.viewBtns(i) = uicontrol('Style', 'pushbutton', 'Parent', row, ...
                    'String', strings{i}, 'FontSize', 9, 'UserData', tags{i}, 'Tooltip', tips{i}, ...
                    'Callback', @(src, ~) obj.viewCallback(src.UserData));
            end
            row.Widths = widths;
            box.Heights = [14, -1];
            wTotal = sum(widths) + 2*(numel(widths) - 1);
        end

        function paintViewButtons(obj, view, canAlternate)
            % The shown view filled in the accent colour, the others plain.
            C = MainGuiStyle.col();
            for b = obj.viewBtns
                if ~isvalid(b); continue; end
                if strcmp(b.UserData, view)
                    set(b, 'BackgroundColor', C.accent, 'ForegroundColor', [1 1 1], 'FontWeight', 'bold');
                else
                    set(b, 'BackgroundColor', C.field, 'ForegroundColor', C.ink, 'FontWeight', 'normal');
                end
                on = ~strcmp(b.UserData, 'alternate') || canAlternate;
                b.Enable = BooleanHelper.boolToOnOff(on);
            end
        end

        function buildSave(obj, parent)
            box = uix.VBox('Parent', parent, 'Spacing', 2);
            obj.btnSave = uicontrol(obj.PROP_BUTTON{:}, ...
                'Parent', box, ...
                'String', 'Save', ...
                'Tooltip', ['Save this run now, fits included: over the file it was saved to, else ' ...
                            'where the autosave puts it. Right-click: Save as, show the file.'], ...
                'Callback', @(~, ~) obj.saveCallback(''));
            obj.txtSaveStatus = uicontrol(obj.PROP_TEXT_NO_BG{:}, ...
                'Parent', box, ...
                'HorizontalAlignment', 'center', ...
                'String', '');
            box.Heights = [-1, 18];

            figHandle = ancestor(parent, 'figure');
            cm = uicontextmenu(figHandle);
            uimenu(cm, 'Label', 'Save as...', 'Callback', @(~, ~) obj.saveAsCallback());
            uimenu(cm, 'Label', 'Show the file in Explorer', 'Callback', @(~, ~) obj.showFileCallback());
            uimenu(cm, 'Label', 'Copy the file''s path', 'Callback', @(~, ~) obj.copyPathCallback());
            % Ticked: the run is saved to _AutoSave when it ends (exp.shouldAutosave). Can be
            % changed during the run: it is read when the run ends.
            obj.menuAutosave = uimenu(cm, 'Label', 'Autosave when the run ends', 'Separator', 'on', ...
                'Callback', @(~, ~) obj.autosaveMenuCallback());
            obj.btnSave.UIContextMenu = cm;
            obj.txtSaveStatus.UIContextMenu = cm;
        end

        function buildFitPanel(obj, parent, exp)
            spec = exp.fitSpec();
            % No panel Title: on R2025a+ figures it is drawn over the panel's content, and the
            % buttons ended up under it. The heading is the box's first row instead.
            panel = uipanel('Parent', parent, 'BorderType', 'line', ...
                'HighlightColor', [0.75 0.75 0.75]);
            box = uix.VBox('Parent', panel, 'Padding', 6, 'Spacing', 4);
            uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', box, 'FontSize', 9, 'FontWeight', 'bold', ...
                'String', sprintf('Fit  (%s)', spec.fitter));
            heights = 18;

            row = uix.HBox('Parent', box, 'Spacing', 6);
            obj.btnFit = uicontrol(obj.PROP_BUTTON{:}, 'Parent', row, 'String', 'Fit', ...
                'Tooltip', ['Fit what the plot shows with the robust fitter and draw it. During a ' ...
                            'run, after the current average. The same as a.fit in a script.'], ...
                'Callback', @(~, ~) obj.fitCallback());
            obj.btnClearFit = uicontrol(obj.PROP_BUTTON{:}, 'Parent', row, 'String', 'Clear', ...
                'Tooltip', 'Remove this view''s fit (a.clearFit)', ...
                'Callback', @(~, ~) obj.clearFitCallback());
            row.Widths = [-2, -1];
            heights(end+1) = 30;

            obj.txtFitWhat = uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', box, 'String', '', ...
                'ForegroundColor', [0.35 0.35 0.35]);
            heights(end+1) = 28;

            % The fitter's options: the ones that change the fit, then the figure's
            ctl = spec.controls;
            ctl = [ctl(~strcmp({ctl.scope}, 'figure')), ctl(strcmp({ctl.scope}, 'figure'))];
            ctlOut = ctl;
            [ctlOut.h] = deal([]);
            shownFigureHeader = false;
            for i = 1:numel(ctl)
                c = ctl(i);
                if strcmp(c.scope, 'figure') && ~shownFigureHeader
                    uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', box, ...
                        'String', 'Panels and axes (here and in Open In Figure):', 'ForegroundColor', [0.35 0.35 0.35]);
                    heights(end+1) = 16; %#ok<AGROW>
                    shownFigureHeader = true;
                end
                cb = @(src, ~) obj.fitOptionCallback(src);
                switch c.style
                    case 'check'
                        h = uicontrol(obj.PROP_CHECKBOX{:}, 'FontSize', 9, 'Parent', box, ...
                            'String', c.label, 'Callback', cb);
                    otherwise
                        r = uix.HBox('Parent', box, 'Spacing', 4);
                        uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', r, 'String', c.label, 'FontSize', 9);
                        if strcmp(c.style, 'popup')
                            h = uicontrol(obj.PROP_POPUP{:}, 'FontSize', 9, 'Parent', r, ...
                                'String', c.items, 'Callback', cb);
                        else
                            h = uicontrol(obj.PROP_EDIT_SMALL{:}, 'FontSize', 9, 'Parent', r, ...
                                'String', '', 'Callback', cb);
                        end
                        r.Widths = [105, -1];
                end
                set(h, 'Tooltip', c.tip, 'UserData', i);
                ctlOut(i).h = h;
                heights(end+1) = 22; %#ok<AGROW>
            end
            obj.fitControls = ctlOut;

            r = uix.HBox('Parent', box, 'Spacing', 4);
            uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', r, 'String', 'Auto-fit', 'FontSize', 9, ...
                'FontWeight', 'bold');
            obj.popupAutoFit = uicontrol(obj.PROP_POPUP{:}, 'FontSize', 9, 'Parent', r, ...
                'String', obj.AUTOFIT_ITEMS, ...
                'Tooltip', ['Fit without pressing Fit. "When the run ends" fits before the ' ...
                            'autosave, so the saved file and its .png have the fit (a.autoFit).'], ...
                'Callback', @(src, ~) obj.autoFitCallback(src));
            r.Widths = [105, -1];
            heights(end+1) = 24;

            % Show without: the fringe as it would be without one part of the model (Ramsey's
            % hyperfine beat or detuning, Echo's revivals, Rabi's second frequency). The choices
            % come from the fit (refreshFit), so it says "nothing" until there is one.
            if spec.canRemove
                r = uix.HBox('Parent', box, 'Spacing', 4);
                uicontrol(obj.PROP_TEXT_NO_BG{:}, 'Parent', r, 'String', 'Show without', 'FontSize', 9);
                obj.popupRemove = uicontrol(obj.PROP_POPUP{:}, 'FontSize', 9, 'Parent', r, ...
                    'String', {'nothing'}, ...
                    'Tooltip', ['Take a part of the model out: the fit is drawn with it switched off, ' ...
                                'and every point minus that part of the fit (subtracted, so each point ' ...
                                'keeps its own noise). The view only: the fit itself is unchanged.'], ...
                    'Callback', @(src, ~) obj.removeCallback(src));
                r.Widths = [105, -1];
                heights(end+1) = 24;
            end

            % Show: data / fit / envelopes (a quick look at the fit alone, say), and the
            % parameter dialog -- start values, limits, fixed values, the formula and every
            % parameter with its error. It is opt-in: nothing of it shows until it is opened.
            r = uix.HBox('Parent', box, 'Spacing', 2);
            showTip = ['What the plot shows. A click on a legend entry hides or shows just that ' ...
                       'trace (with its fit) or that envelope.'];
            obj.cbShowData = uicontrol(obj.PROP_CHECKBOX{:}, 'FontSize', 9, 'Parent', r, ...
                'String', 'Data', 'Value', 1, 'Tooltip', showTip, ...
                'Callback', @(src, ~) obj.showCallback('data', src));
            obj.cbShowFit = uicontrol(obj.PROP_CHECKBOX{:}, 'FontSize', 9, 'Parent', r, ...
                'String', 'Fit', 'Value', 1, 'Tooltip', showTip, ...
                'Callback', @(src, ~) obj.showCallback('fit', src));
            widths = [50, 38];
            if spec.hasEnvelopes
                obj.cbShowEnv = uicontrol(obj.PROP_CHECKBOX{:}, 'FontSize', 9, 'Parent', r, ...
                    'String', 'Envelopes', 'Value', 1, 'Tooltip', ...
                    ['The fit''s envelopes: the decay, and the outline of the slower frequency ' ...
                     '(Ramsey: the detuning or the hyperfine beat). The arrow beside picks which. ' showTip], ...
                    'Callback', @(src, ~) obj.showCallback('envelopes', src));
                obj.btnEnvMenu = uicontrol(obj.PROP_BUTTON_SMALL{:}, 'Parent', r, ...
                    'String', char(9662), 'FontSize', 9, ...
                    'Tooltip', ['Which envelopes: the decay, each frequency''s outline (each in its own ' ...
                                'line style), decay only, frequencies only, all.'], ...
                    'Callback', @(src, ~) obj.envMenuCallback(src));
                widths(end+1:end+2) = [74, 18];
            end
            uix.Empty('Parent', r);
            obj.btnFitParams = uicontrol(obj.PROP_BUTTON_SMALL{:}, 'Parent', r, ...
                'String', 'Parameters...', ...
                'Tooltip', ['Every fitted parameter with its error, the model''s formula, and ' ...
                            'start values, limits and fixed values for when a fit struggles.'], ...
                'Callback', @(~, ~) ExpFitParams.open(obj.expName));
            r.Widths = [widths, -1, 80];
            heights(end+1) = 24;

            obj.txtFitResult = uicontrol('Style', 'edit', 'Parent', box, 'Max', 2, 'Min', 0, ...
                'Enable', 'inactive', 'HorizontalAlignment', 'left', ...
                'FontName', 'FixedWidth', 'FontSize', 8, 'BackgroundColor', [0.985 0.985 0.98], ...
                'String', '');
            heights(end+1) = -1;

            row = uix.HBox('Parent', box, 'Spacing', 6);
            obj.btnFitCopy = uicontrol(obj.PROP_BUTTON_SMALL{:}, 'Parent', row, 'String', 'Copy', ...
                'Tooltip', 'Copy the results above to the clipboard', ...
                'Callback', @(~, ~) obj.copyFitCallback());
            obj.btnFitWorkspace = uicontrol(obj.PROP_BUTTON_SMALL{:}, 'Parent', row, ...
                'String', 'To workspace (o)', ...
                'Tooltip', ['Put the fit''s out struct in the base workspace as o -- the same o as ' ...
                            'o = esrFitRobust(...) in a script. Overwrites any o there.'], ...
                'Callback', @(~, ~) obj.fitToWorkspaceCallback());
            row.Widths = [-1, -2];
            heights(end+1) = 24;

            box.Heights = heights;
        end
    end

    %% Callbacks
    methods (Access = private)
        function btnOpenInFigureCallback(obj, ~, ~)
            exp = getObjByName(obj.expName);
            if isempty(exp)
                EventStation.anonymousWarning('%s Experiment does not exist!', obj.expName)
                return
            end
            % A copy of the window's plot area: exactly what the window shows -- the envelopes
            % picked, a projection hidden, "Show without", the panels below. (It was the
            % fitter's own figure, which redrew the fit its own way and ignored all of that;
            % that one is on the right-click menu now.)
            rec = exp.fitOf(exp.currentView());
            fig = ExpFit.copyView(obj.plotArea, true);
            ExpPlotStyle.styleFigure(fig);
            expNameFixed = strrep(obj.expName, '_', ' ');
            set(fig, 'Name', expNameFixed, 'NumberTitle', 'off');
            if isempty(rec)
                % Without a fit there is no title of numbers: the experiment's name instead
                axs = findobj(fig, 'Type', 'axes');
                if ~isempty(axs)
                    a = arrayfun(@(h) prod(h.Position(3:4)), axs);
                    [~, i] = max(a);
                    ExpPlotStyle.styleTitle(axs(i), expNameFixed);
                end
            end
        end

        function fitterFigureCallback(obj)
            % The robust fitter's own figure (right-click on Open In Figure): the same call as
            % the fit on the plot, with plotIt on. It refits, and draws the fit its own way.
            exp = getObjByName(obj.expName);
            if isempty(exp) || ~exp.canFit() || exp.currIter == 0 || exp.isRunning
                EventStation.anonymousWarning('The fitter''s figure needs data and no run in progress.');
                return
            end
            try
                exp.fit(struct('plotIt', true, 'verbose', false));
            catch err
                EventStation.anonymousWarning('The fitter''s figure failed: %s', err.message);
            end
        end

        function btnStopCallback(obj, ~, ~)
            exp = getExpByName(obj.expName);
            if isempty(exp)
                EventStation.anonymousWarning('%s Experiment does not exist!', obj.expName)
                return
            end
            exp.pause;
            obj.refresh;
            drawnow
        end

        function btnStartCallback(obj, ~, ~)
            exp = getExpByName(obj.expName);
            exp.run;
            obj.refresh;
        end

        function btnRestartCallback(obj, ~, ~)
            strQuestion = sprintf('Do you want to restart the Experiment?');
            strTitle = 'Restart Experiment';
            if QuestionUserYesNo(strTitle, strQuestion)
                exp = getExpByName(obj.expName);
                exp.restart();
                obj.refresh;
            end
        end

        function viewCallback(obj, view)
            exp = getExpByName(obj.expName);
            if strcmp(view, exp.currentView()); return; end
            obj.hideEnvPanel();
            exp.isPlotAlternate = strcmp(view, 'alternate');
            exp.isPlotRaw = strcmp(view, 'raw');
            exp.plotResultsWhenSwitchingViews;
            obj.refreshControls;
            obj.refreshFit;
            drawnow
        end

        function loadPastCallback(obj)
            % Another saved run of this kind, into this past-run window
            exp = getObjByName(obj.expName);
            start = SaveLoad.PATH_DEFAULT_AUTO_SAVE;
            if ~isempty(exp.savedFile); start = fileparts(exp.savedFile); end
            [file, folder] = uigetfile('*.mat', sprintf('Open a saved %s run', exp.NAME), start);
            if isequal(file, 0); return; end
            obj.hideEnvPanel();
            try
                exp.loadPastRun(fullfile(folder, file));
            catch err
                EventStation.anonymousWarning('Could not open %s: %s', file, err.message);
            end
            obj.refresh;
            obj.update;
        end

        function btnEmergencyStopCallback(obj, ~, ~)
            exp = getObjByName(obj.expName);
            if isempty(exp)
                EventStation.anonymousWarning('%s Experiment does not exist!', obj.expName)
                return
            end
            if exp.isRunning
                exp.emergencyStop;
            elseif exp.currParamIter > 0
                exp.clearUncompleteRun;
            end
        end

        %%% Fit %%%
        function fitCallback(obj)
            exp = getObjByName(obj.expName);
            set(obj.btnFit, 'String', 'Fitting...', 'Enable', 'off');
            drawnow
            try
                exp.requestFit();
            catch err
                % Shown in the panel (exp.fitError); the command window gets the stack.
                fprintf(2, '%s fit failed: %s\n', obj.expName, err.message);
            end
            obj.refreshFit;
        end

        function clearFitCallback(obj)
            exp = getObjByName(obj.expName);
            exp.clearFit();
        end

        function fitOptionCallback(obj, src)
            % A control changed: store it in exp.fitOptions, and refit if this view has a fit.
            exp = getObjByName(obj.expName);
            c = obj.fitControls(src.UserData);
            opts = exp.fitOptions;
            switch c.style
                case 'popup'
                    v = c.values{src.Value};
                case 'check'
                    v = logical(src.Value);
                    if isequal(v, c.default); v = []; end     % the fitter's default: pass nothing
                case 'edit'
                    v = sscanf(strrep(src.String, ',', ' '), '%f')';
                    if isempty(strtrim(src.String)); v = []; end
            end
            if isempty(v)
                if isfield(opts, c.key); opts = rmfield(opts, c.key); end
            else
                opts.(c.key) = v;
            end
            exp.fitOptions = opts;      % Projections: also hides the projection left out
            obj.syncFitControls(exp);
            rec = exp.fitOf(exp.currentView());
            if ~isempty(rec) && ~strcmp(c.scope, 'figure') && ~exp.isRunning
                obj.fitCallback();
            end
            if strcmp(c.key, 'useProjection') || strcmp(c.scope, 'figure')
                % what is shown changed (a projection, a panel, the log axis): redraw, no refit
                exp.showChanged(); obj.drawPanels(exp);
            end
        end

        function autoFitCallback(obj, src)
            exp = getObjByName(obj.expName);
            exp.autoFit = obj.AUTOFIT_VALUES{src.Value};
        end

        function removeCallback(obj, src)
            exp = getObjByName(obj.expName);
            show = exp.plotShow;
            show.remove = obj.removeKeys{min(src.Value, numel(obj.removeKeys))};
            exp.plotShow = show;
            exp.showChanged(); obj.drawPanels(exp);      % the fit redrawn without it, the points corrected
            obj.syncEnvPanel(exp);  % (its envelopes may be gone)
        end

        function syncRemove(obj, exp, rec)
            % The choices of this fit; a choice the new fit does not offer goes back to nothing.
            if isempty(obj.popupRemove) || ~isvalid(obj.popupRemove); return; end
            [items, keys] = ExpFit.removeChoices(rec);
            obj.removeKeys = keys;
            show = exp.plotShow;
            cur = ExpFit.fieldOr(show, 'remove', '');
            k = find(strcmp(keys, cur), 1);
            if isempty(k)
                k = 1;
                if ~isempty(cur); show.remove = ''; exp.plotShow = show; end
            end
            set(obj.popupRemove, 'String', items, 'Value', k, ...
                'Enable', BooleanHelper.boolToOnOff(numel(items) > 1));
        end

        function showCallback(obj, what, src)
            % Data / Fit / Envelopes: visibility only, nothing is refitted.
            exp = getObjByName(obj.expName);
            show = exp.plotShow;
            show.(what) = logical(src.Value);
            if strcmp(what, 'envelopes') && show.envelopes
                % the picks stay -- unless they would show nothing, then the defaults again
                L = ExpFit.envelopeList(exp.fitOf(exp.currentView()));
                if ~isempty(L) && ~any(arrayfun(@(e) ExpFit.envWanted(show, e.key, e.default), L))
                    show.hiddenEnv = {}; show.envOn = {};
                end
            end
            if strcmp(what, 'data') && show.data
                % every series back -- except the projection the fit leaves out
                show.hidden = {};
                show = ExpFit.projectionShow(show, ExpFit.projectionOf(exp.fitOptions));
            end
            exp.plotShow = show;
            exp.showChanged(); obj.drawPanels(exp);
            obj.syncEnvPanel(exp);
        end

        function envMenuCallback(obj, ~)
            % The Envelopes arrow: open (or close) a pop-over with a tick per envelope of this
            % fit, each in its own line style and colour, and the presets.
            %
            % It was a context menu opened from the button (open(cm, x, y)). On R2025a+
            % figures that menu never appeared -- the click that ran the callback is the
            % click that dismisses it -- so the arrow seemed to do nothing. A panel over the
            % window stays until it is closed (the arrow again, or its x).
            if obj.envPanelShown()
                obj.hideEnvPanel();
            else
                obj.buildEnvPanel();
            end
        end

        function tf = envPanelShown(obj)
            tf = ~isempty(obj.envPanel) && isvalid(obj.envPanel) && strcmp(obj.envPanel.Visible, 'on');
        end

        function hideEnvPanel(obj)
            if ~isempty(obj.envPanel) && isvalid(obj.envPanel); delete(obj.envPanel); end
            obj.envPanel = [];
        end

        function buildEnvPanel(obj)
            exp = getObjByName(obj.expName);
            obj.hideEnvPanel();
            fig = ancestor(obj.btnEnvMenu, 'figure');
            C = MainGuiStyle.col();
            show = exp.plotShow;
            L = ExpFit.envelopeList(exp.fitOf(exp.currentView()));
            styleWord = struct('decay', 'dashed', 'beat', 'dash-dot', 'carrier', 'dotted');
            rowH = 24;
            nRows = max(numel(L), 1);
            w = 330; h = 30 + nRows*rowH + 36 + 12;
            b = getpixelposition(obj.btnEnvMenu, true);
            x = max(4, b(1) + b(3) - w);
            y = max(4, b(2) - h - 2);
            obj.envPanel = uipanel('Parent', fig, 'Units', 'pixels', 'Position', [x y w h], ...
                'BorderType', 'line', 'BackgroundColor', C.panel, 'Tag', 'ExpEnvPanel');
            MainGuiStyle.borderColor(obj.envPanel, C.accent);
            box = uix.VBox('Parent', obj.envPanel, 'Padding', 6, 'Spacing', 2, 'BackgroundColor', C.panel);
            head = uix.HBox('Parent', box, 'Spacing', 4, 'BackgroundColor', C.panel);
            uicontrol('Style', 'text', 'Parent', head, 'String', 'Envelopes to draw', ...
                'FontSize', 9, 'FontWeight', 'bold', 'HorizontalAlignment', 'left', ...
                'ForegroundColor', C.ink, 'BackgroundColor', C.panel);
            bx = uicontrol('Style', 'pushbutton', 'Parent', head, 'String', char(10005), ...
                'FontSize', 9, 'Tooltip', 'Close', 'Callback', @(~, ~) obj.hideEnvPanel());
            MainGuiStyle.paintButton(bx, 'quiet');
            head.Widths = [-1, 24];
            heights = 24;
            if isempty(L)
                uicontrol('Style', 'text', 'Parent', box, 'FontSize', 9, 'HorizontalAlignment', 'left', ...
                    'ForegroundColor', C.ink3, 'BackgroundColor', C.panel, ...
                    'String', 'No envelopes yet: fit first (an unmeasured fringe has none).');
                heights(end+1) = rowH;
            end
            for j = 1:numel(L)
                on = show.envelopes && ExpFit.envWanted(show, L(j).key, L(j).default);
                word = 'dashed';
                if isfield(styleWord, L(j).style); word = styleWord.(L(j).style); end
                col = C.ink;
                pr = ExpFit.envelopeProps(L(j).style);
                k = find(strcmp(pr(1:2:end), 'Color'), 1);
                if ~isempty(k); col = pr{2*k}; end
                nm = regexprep(L(j).name, '\<delta\>', char(948));             % |delta| -> |δ|
                nm = strrep(nm, 'T2*', ['T' char(8322) '*']);                 % T2* -> T₂*
                uicontrol('Style', 'checkbox', 'Parent', box, 'Value', double(on), 'FontSize', 9, ...
                    'String', sprintf('%s   (%s)', nm, word), 'ForegroundColor', col, ...
                    'BackgroundColor', C.panel, 'Tag', ['env:' L(j).key], ...
                    'Callback', @(src, ~) obj.envPick(L(j), logical(src.Value)));
                heights(end+1) = rowH; %#ok<AGROW>
            end
            uix.Empty('Parent', box);
            heights(end+1) = -1;
            presets = uix.HBox('Parent', box, 'Spacing', 4, 'BackgroundColor', C.panel);
            hasFreq = ~isempty(L) && any(~strcmp({L.style}, 'decay'));
            spec = {'Decay only', 'decay', ~isempty(L); 'Frequencies', 'frequencies', hasFreq; ...
                    'All', 'all', ~isempty(L); 'Defaults', 'default', ~isempty(L)};
            tips = {'Only the decay', 'Only the frequencies'' outlines (the beat, the detuning)', ...
                    'Every envelope', 'As the fit figure draws them'};
            for k = 1:size(spec, 1)
                pb = uicontrol('Style', 'pushbutton', 'Parent', presets, 'String', spec{k, 1}, ...
                    'FontSize', 8, 'Tooltip', tips{k}, 'Enable', BooleanHelper.boolToOnOff(spec{k, 3}), ...
                    'Callback', @(~, ~) obj.envPreset(spec{k, 2}));
                MainGuiStyle.paintButton(pb, 'quiet');
            end
            presets.Widths = [-1.2, -1.3, -0.7, -1];
            heights(end+1) = 26;
            box.Heights = heights;
            try; uistack(obj.envPanel, 'top'); catch; end
        end

        function envPick(obj, e, on)
            exp = getObjByName(obj.expName);
            show = ExpFit.pickEnvelope(exp.plotShow, e.key, e.default, on);
            show.envelopes = true;
            obj.setShow(exp, show);
        end

        function envPreset(obj, mode)
            exp = getObjByName(obj.expName);
            L = ExpFit.envelopeList(exp.fitOf(exp.currentView()));
            obj.setShow(exp, ExpFit.presetEnvelopes(exp.plotShow, L, mode));
        end

        function setShow(obj, exp, show)
            exp.plotShow = show;
            if ~isempty(obj.cbShowEnv) && isvalid(obj.cbShowEnv)
                obj.cbShowEnv.Value = double(show.envelopes);
            end
            exp.showChanged(); obj.drawPanels(exp);
            obj.syncEnvPanel(exp);
        end

        function drawPanels(obj, exp)
            % The fit's panels below the plot -- the residuals, Ramsey's fringe spectrum, Rabi's
            % frequency scan -- for the options that are on (Residuals panel, Fringe spectrum,
            % Frequency scan), drawn by fitStyle from the fit's own data (out.panels). Each
            % series in the colour of its data above; a series hidden above is left out here.
            if isempty(obj.axPanels) || ~all(isgraphics(obj.axPanels)); return; end
            P = {};
            try
                spec = exp.fitSpec();
                rec = exp.fitOf(exp.currentView());
                for key = ExpFit.panelsWanted(spec, exp.fitOptions)
                    p = ExpFit.panelOf(rec, key{1});
                    if ~isempty(p); P{end+1} = p; end %#ok<AGROW>
                end
                P = P(1:min(2, end));
                S = fitStyle();
                show = exp.plotShow;
                xs = ExpFit.xScaleOf(spec, exp.fitOptions, exp.viewTraces(exp.currentView()));
                for i = 1:numel(P)
                    names = cellfun(@ExpFit.plainName, {P{i}.series.name}, 'UniformOutput', false);
                    hide = names(cellfun(@(n) ExpFit.isHidden(show, n), names));
                    opts = struct('hide', {hide}, 'colorOf', @(n, s) obj.seriesColor(n));
                    if strcmp(P{i}.key, 'resid'); opts.xScale = xs; end
                    S.drawPanel(obj.axPanels(i), P{i}, opts);
                    obj.axPanels(i).Visible = 'on';
                    MainGuiStyle.makeInteractive(obj.axPanels(i));
                end
            catch err
                warning('ViewExperimentPlot:panels', 'The panels could not be drawn: %s', err.message);
                P = {};
            end
            for i = numel(P)+1 : 2
                cla(obj.axPanels(i)); title(obj.axPanels(i), '');
                obj.axPanels(i).Visible = 'off';
            end
            if isempty(P)
                obj.plotArea.Heights = [-1, 0];
            else
                obj.plotArea.Heights = [-2.3, -1];
                if numel(P) == 1; obj.bottomRow.Widths = [-1, 0]; else; obj.bottomRow.Widths = [-1, -1]; end
            end
        end

        function c = seriesColor(obj, name)
            % The colour of the plotted data series called name ('' = the lone one), [] if none.
            c = [];
            if isempty(obj.vAxes) || ~isgraphics(obj.vAxes); return; end
            ser = gobjects(0);
            for h = reshape(obj.vAxes.Children, 1, [])
                if ~strcmp(h.Tag, ExpFit.TAG) && any(strcmp(h.Type, {'errorbar', 'line'})); ser(end+1) = h; end %#ok<AGROW>
            end
            if isempty(ser); return; end
            nm = ExpFit.plainName(name);
            k = find(arrayfun(@(h) strcmp(ExpFit.plainName(h.DisplayName), nm), ser), 1);
            if isempty(k) && numel(ser) == 1; k = 1; end
            if ~isempty(k); c = ser(k).Color; end
        end

        function syncEnvPanel(obj, exp)
            % The pop-over's ticks follow plotShow (a preset, the master box, a legend click).
            if ~obj.envPanelShown(); return; end
            show = exp.plotShow;
            L = ExpFit.envelopeList(exp.fitOf(exp.currentView()));
            boxes = findobj(obj.envPanel, 'Style', 'checkbox');
            if numel(boxes) ~= numel(L) || (~isempty(L) && ~all(ismember(cellstr(get(boxes, 'Tag')), strcat('env:', {L.key}))))
                obj.buildEnvPanel();    % another fit, other envelopes
                return
            end
            for j = 1:numel(L)
                cb = findobj(boxes, 'Tag', ['env:' L(j).key]);
                on = show.envelopes && ExpFit.envWanted(show, L(j).key, L(j).default);
                set(cb, 'Value', double(on));
            end
        end

        function copyFitCallback(obj)
            txt = obj.txtFitResult.String;
            if iscell(txt); txt = strjoin(txt, newline); end
            clipboard('copy', txt);
        end

        function fitToWorkspaceCallback(obj)
            exp = getObjByName(obj.expName);
            rec = exp.fitOf(exp.currentView());
            if isempty(rec); return; end
            if numel(rec.traces) == 1
                o = rec.traces(1).out;
            else
                o = {rec.traces.out};
            end
            assignin('base', 'o', o);
            fprintf('o = the %s fit of %s (%s view). The saved copy: no function handles, no experiment.\n', ...
                rec.fitter, obj.expName, rec.view);
        end

        %%% Save %%%
        function saveCallback(obj, path)
            exp = getObjByName(obj.expName);
            try
                exp.saveToFile(path);
            catch err
                EventStation.anonymousWarning('Saving %s failed: %s', obj.expName, err.message);
            end
            obj.refreshSave;
        end

        function saveAsCallback(obj)
            exp = getObjByName(obj.expName);
            if exp.currIter == 0; return; end
            start = exp.savedFile;
            if isempty(start); start = SaveLoad.PATH_DEFAULT_SAVE; end
            [file, folder] = uiputfile('*.mat', sprintf('Save %s as', obj.expName), start);
            if isequal(file, 0); return; end
            obj.saveCallback(fullfile(folder, file));
        end

        function showFileCallback(obj)
            exp = getObjByName(obj.expName);
            if ~isempty(exp.savedFile) && isfile(exp.savedFile)
                system(sprintf('explorer /select,"%s" &', exp.savedFile));
            else
                folder = SaveLoad.PATH_DEFAULT_AUTO_SAVE;
                if isfolder(folder); winopen(folder); end
            end
        end

        function copyPathCallback(obj)
            exp = getObjByName(obj.expName);
            clipboard('copy', exp.savedFile);
        end

        function autosaveMenuCallback(obj)
            exp = getExpByName(obj.expName);
            if isempty(exp); return; end
            exp.shouldAutosave = ~logical(exp.shouldAutosave);
            obj.refreshSave;
        end

        function cbxBackgroundCallback(obj, ~, ~)
            exp = getExpByName(obj.expName);
            if isempty(exp); return; end
            exp.subtractBackground = logical(obj.cbxBackground.Value);   % redraws
            drawnow
        end
    end

    %% Updating display
    methods
        function update(obj)
            exp = getObjByName(obj.expName);
            if isempty(exp) || ~isvalid(obj); return; end

            % Averages, with the time per average and the time left while running
            nDone = exp.currIter;  % The number of the current iteration is also the number of iterations done
            frac = nDone / max(exp.averages, 1);
            str = sprintf('%d of %d averages (%.0f%%)', nDone, exp.averages, frac*100);
            if exp.isRunning && ~isempty(obj.resumeTic) && nDone > obj.resumeIter
                per = toc(obj.resumeTic) / (nDone - obj.resumeIter);
                left = per * (exp.averages - nDone);
                str = sprintf('%s   |   %s per average, %s left', str, ...
                    ViewExperimentPlot.duration(per), ViewExperimentPlot.duration(left));
            end
            if exp.isPastRun
                if isempty(exp.savedFile)
                    str = 'A past run: Load... opens one';
                else
                    [~, f, e] = fileparts(exp.savedFile);
                    str = sprintf('%s   |   %s', strrep([f e], '_', '\_'), str);   % (a TeX title)
                end
            end
            progressbar(obj.progressbarAverages, frac, str);
            updateParameterProgressbar(obj);
        end

        function updateParameterProgressbar(obj)
            exp = getObjByName(obj.expName);
            if isempty(exp) || ~isvalid(obj); return; end
            nDone = exp.currParamIter;
            nAll = exp.getTotalNumberOfParams;
            frac = nDone / max(nAll, 1);
            str = sprintf('this average: %d of %d %s', nDone, nAll, exp.parameterName);
            progressbar(obj.progressbarParameters, frac, str);
        end

        function refresh(obj)
            if ~isvalid(obj); return; end
            obj.refreshControls;
            obj.refreshSave;
            obj.refreshFit;
        end

        function refreshControls(obj)
            % Start/Stop status
            if ~isvalid(obj); return; end
            exp = getExpByName(obj.expName);
            inTheMiddleOfRun = exp.currParamIter > 0 || exp.currIter > 0;

            % Take care of Start/Stop button
            if ~exp.restartFlag && inTheMiddleOfRun
                obj.btnStartStop.startString = 'Resume';
            else
                obj.btnStartStop.startString = 'Start';
            end
            if exp.stopFlag
                obj.btnStartStop.stopString = 'Pausing...';
            else
                obj.btnStartStop.stopString = 'Pause';
            end

            % Take care of Emergency Stop button
            bEnable = exp.isRunning || (exp.currParamIter > 0 && exp.currParamIter < exp.getTotalNumberOfParams);
            obj.btnEmergencyStop.Enable = BooleanHelper.boolToOnOff(bEnable);
            if exp.isRunning || exp.currParamIter == 0
                obj.btnEmergencyStop.String = 'Halt Experiment';
            else
                obj.btnEmergencyStop.String = 'Clear Last Average';
            end

            % Take care of Restart button
            obj.btnStartStop.isRunning = exp.isRunning;
            obj.btnRestart.Enable = BooleanHelper.boolToOnOff(~exp.isRunning && inTheMiddleOfRun);

            if exp.isPastRun
                % A past run: nothing here runs. Load... (in Restart's place) opens another file.
                obj.btnStartStop.startString = 'Start';
                obj.btnStartStop.isRunning = false;
                obj.btnStartStop.Enable = 'off';
                obj.btnRestart.Enable = 'on';
                set(obj.btnEmergencyStop, 'Enable', 'off', 'String', ...
                    'A past run, from its file: fit it and save it here (it does not run)');
            end

            % Background subtraction: offered only when there is a background worth subtracting
            if ~isempty(obj.cbxBackground) && isvalid(obj.cbxBackground)
                hasBg = exp.hasBackground();
                obj.cbxBackground.Enable = BooleanHelper.boolToOnOff(hasBg);
                obj.cbxBackground.Value = hasBg && exp.subtractBackground;
                if hasBg
                    obj.cbxBackground.String = sprintf('Subtract BG (%.2f kcps)', exp.backgroundKcps);
                    obj.cbxBackground.TooltipString = 'Ticked: plots show counts with the background removed. Unticked: as measured.';
                else
                    obj.cbxBackground.String = 'Subtract BG';
                    obj.cbxBackground.TooltipString = 'Set backgroundKcps above 0.5 kcps in the ESR parameters to enable';
                end
            end

            % Display type
            obj.paintViewButtons(exp.currentView(), exp.isPlotAlternateAvailable);
        end

        function refreshSave(obj)
            if ~isvalid(obj) || isempty(obj.txtSaveStatus) || ~isvalid(obj.txtSaveStatus); return; end
            exp = getObjByName(obj.expName);
            if isempty(exp); return; end
            [state, detail] = exp.saveStatus();
            switch state
                case 'saved'
                    [~, f, ext] = fileparts(detail);
                    str = ['Saved: ' f ext];
                    bg = obj.COLOR_SAVED;
                    tip = detail;
                case 'modified'
                    str = 'Changed since saved';
                    bg = obj.COLOR_UNSAVED;
                    tip = detail;
                case 'unsaved'
                    str = 'Not saved';
                    bg = obj.COLOR_UNSAVED;
                    tip = 'This run is not in any file yet. Save writes it to _AutoSave.';
                case 'running'
                    if exp.shouldAutosave
                        str = 'Autosaves at the end';
                        bg = obj.COLOR_RUNNING;
                    else
                        str = 'Autosave OFF: Save after';
                        bg = obj.COLOR_UNSAVED;
                    end
                    tip = detail;
                otherwise
                    str = 'No data';
                    bg = obj.COLOR_EMPTY;
                    tip = detail;
            end
            set(obj.txtSaveStatus, 'String', str, 'BackgroundColor', bg, 'Tooltip', tip);
            if ~isempty(obj.menuAutosave) && isvalid(obj.menuAutosave)
                obj.menuAutosave.Checked = BooleanHelper.boolToOnOff(logical(exp.shouldAutosave));
            end
            canSave = ~exp.isRunning && exp.currIter > 0;
            set(obj.btnSave, 'Enable', BooleanHelper.boolToOnOff(canSave));
            if any(strcmp(state, {'saved'}))
                set(obj.btnSave, 'String', 'Save again');
            else
                set(obj.btnSave, 'String', 'Save');
            end
        end

        function refreshFit(obj)
            if ~obj.hasFitPanel || ~isvalid(obj) || isempty(obj.btnFit) || ~isvalid(obj.btnFit); return; end
            exp = getObjByName(obj.expName);
            if isempty(exp); return; end
            spec = exp.fitSpec();
            view = exp.currentView();
            rec = exp.fitOf(view);
            available = ExpFit.isAvailable(spec);
            % While running, Fit can be pressed before the first average is in: the fit then
            % happens when that average ends (requestFit). It was greyed out until then,
            % because the window refreshes as the run starts, before any average is counted.
            canFit = available && exp.canFit() && (exp.currIter > 0 || exp.isRunning);

            % What a press of Fit will do
            if ~available
                what = sprintf('%s is not on the path: run setup7AddPath.', spec.fitter);
            elseif ~exp.canFit()
                what = 'This experiment draws its own plot: fit it from a script.';
            elseif exp.fitRequested
                what = 'Fit asked for: it runs when this average ends.';
            else
                switch view
                    case 'normal'
                        what = 'Fits the normalised data, as the fitter reads it from the experiment.';
                    case 'alternate'
                        what = sprintf('Fits each trace of "%s" on its own.', Spcm.localiseUnits(exp.displayType2));
                    otherwise
                        what = 'Fits each raw window on its own (counts scaled to ~1).';
                end
            end
            set(obj.txtFitWhat, 'String', what);

            if isempty(rec); fitLabel = 'Fit'; else; fitLabel = 'Refit'; end
            set(obj.btnFit, 'String', fitLabel, 'Enable', BooleanHelper.boolToOnOff(canFit && ~exp.fitRequested));
            set(obj.btnClearFit, 'Enable', BooleanHelper.boolToOnOff(~isempty(rec)));
            set([obj.btnFitCopy, obj.btnFitWorkspace], 'Enable', BooleanHelper.boolToOnOff(~isempty(rec)));

            obj.syncFitControls(exp);
            obj.syncRemove(exp, rec);
            obj.popupAutoFit.Value = max(1, find(strcmp(obj.AUTOFIT_VALUES, exp.autoFit), 1));
            % The dialog's settings stay with the experiment, so a fixed value set last week
            % still steers today's fit: the button says how many are set, in the pending colour.
            [nSet, what] = ViewExperimentPlot.countUserSettings(exp.fitOptions);
            if nSet > 0
                set(obj.btnFitParams, 'String', sprintf('Params: %d set', nSet), ...
                    'BackgroundColor', MainGuiStyle.col().pending, 'ForegroundColor', MainGuiStyle.col().pendingInk, ...
                    'FontWeight', 'bold', 'Tooltip', ['Set in the parameter dialog, used by every fit: ' what]);
            else
                set(obj.btnFitParams, 'String', 'Parameters...', 'Tooltip', ...
                    ['Every fitted parameter with its error, the model''s formula, and start values, ' ...
                     'limits and fixed values for when a fit struggles.']);
                MainGuiStyle.paintButton(obj.btnFitParams, 'quiet');
            end
            show = exp.plotShow;
            obj.cbShowData.Value = double(show.data);
            obj.cbShowFit.Value = double(show.fit);
            if ~isempty(obj.cbShowEnv) && isvalid(obj.cbShowEnv)
                obj.cbShowEnv.Value = double(show.envelopes);
            end
            ExpFitParams.refreshFor(obj.expName);   % the parameter dialog, if it is open

            % The results
            if ~isempty(exp.fitError)
                txt = {'Fit failed:', exp.fitError};
            elseif isempty(rec)
                if exp.currIter == 0
                    txt = {'No data yet.'};
                else
                    txt = {'No fit on this view.'};
                end
            else
                txt = ExpFit.summary(rec, exp.currIter);
            end
            set(obj.txtFitResult, 'String', txt);
            obj.syncEnvPanel(exp);      % a new fit brings new envelope names
            obj.drawPanels(exp);        % and new residuals
        end

        function syncFitControls(obj, exp)
            % The controls show exp.fitOptions, or the fitter's default for an unset option.
            view = exp.currentView();
            opts = exp.fitOptions;
            for i = 1:numel(obj.fitControls)
                c = obj.fitControls(i);
                has = isfield(opts, c.key);
                switch c.style
                    case 'popup'
                        k = 1;
                        if has
                            k = find(cellfun(@(v) isequal(v, opts.(c.key)), c.values), 1);
                            if isempty(k); k = 1; end
                        end
                        c.h.Value = k;
                    case 'check'
                        v = c.default;
                        if has; v = logical(opts.(c.key)); end
                        c.h.Value = double(v);
                    case 'edit'
                        s = '';
                        if has; s = strtrim(sprintf('%g ', opts.(c.key))); end
                        c.h.String = s;
                end
                c.h.Enable = BooleanHelper.boolToOnOff(ExpFit.inScope(c.scope, view));
            end
        end
    end

    methods (Static, Access = private)
        function [n, what] = countUserSettings(fo)
            % start / limits / fixed entries and ESR line ticks set in the parameter dialog
            n = 0; parts = {};
            for k = {'fixed', 'start', 'limits'}
                if isfield(fo, k{1}) && isstruct(fo.(k{1}))
                    f = fieldnames(fo.(k{1}));
                    n = n + numel(f);
                    for j = 1:numel(f)
                        parts{end+1} = sprintf('%s %s = %s', k{1}, f{j}, mat2str(fo.(k{1}).(f{j}), 4)); %#ok<AGROW>
                    end
                end
            end
            if isfield(fo, 'hyperfineLines') && ~isempty(fo.hyperfineLines)
                n = n + numel(fo.hyperfineLines);
                parts{end+1} = sprintf('hyperfine on lines %s', mat2str(fo.hyperfineLines));
            end
            what = strjoin(parts, ';  ');
        end

        function s = duration(sec)
            if ~isfinite(sec); s = '?'; return; end
            sec = round(sec);
            if sec < 60
                s = sprintf('%d s', sec);
            elseif sec < 3600
                s = sprintf('%d:%02d min', floor(sec/60), mod(sec, 60));
            else
                s = sprintf('%d:%02d h', floor(sec/3600), floor(mod(sec, 3600)/60));
            end
        end
    end

    %% overridden from EventListener
    methods
        % When events happen, this function jumps.
        % event is the event sent from the EventSender
        function onEvent(obj, event)
            if ~isvalid(obj); return; end
            info = event.extraInfo;
            if ~isstruct(info); return; end
            if strcmp(event.creator.name, SaveLoadCatExp.NAME)
                obj.refreshSave;    % saved, loaded, deleted
                return
            end
            if isfield(info, Experiment.EVENT_EXP_RESUMED)
                exp = getObjByName(obj.expName);
                obj.resumeTic = tic;
                obj.resumeIter = exp.currIter;
            end
            if isfield(info, Experiment.EVENT_DATA_UPDATED) ...
                    || isfield(info, Experiment.EVENT_EXP_RESUMED) ...
                    || isfield(info, Experiment.EVENT_EXP_PAUSED)
                obj.refresh;
                obj.update;
            elseif isfield(info, Experiment.EVENT_PARAM_ITERATION_DONE)
                obj.refreshControls;
                obj.updateParameterProgressbar;
            end
            if isfield(info, Experiment.EVENT_FIT_UPDATED)
                obj.refreshFit;
            end
            if isfield(info, Experiment.EVENT_SAVE_STATE)
                obj.refreshSave;
            end
            if isfield(info, 'backgroundChanged')    % ExpESR's backgroundKcps / subtractBackground
                obj.refreshControls;
            end
        end
    end
end
