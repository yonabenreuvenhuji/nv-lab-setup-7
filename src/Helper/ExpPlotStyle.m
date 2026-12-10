classdef ExpPlotStyle
    %EXPPLOTSTYLE The look of the live plot in an experiment window (ESR, Rabi, Ramsey, ...).
    %
    %   ExpPlotStyle.apply(gAxes, nDim, xVector)
    %
    % It is the robust fits' look (Setup 7/functions/fits/fitStyle.m) without the fit, so the plot
    % that fills in while a run is going and the fit figure drawn at the end read as the same
    % measurement: same palette, same markers, same grid, same labels.
    %
    % THE PALETTE COMES FROM fitStyle WHEN IT IS ON THE PATH (setup 7 adds it with
    % setup7AddPath). That keeps one source for the colours. Other setups do not have
    % fitStyle, so a copy of the same values is kept below as a fallback -- if you change the
    % palette in fitStyle, change it here too.
    %
    % It restyles the axes after Experiment.plotResults has drawn them, rather than drawing
    % anything itself. The experiment axes keep NextPlot = 'replacechildren', so every live
    % update throws the old lines away and draws plain new ones; apply() is called after each
    % update and puts the look back. AxesHelper is untouched, so the scan, counter and tracker
    % plots, which share it, keep their own look.

    properties (Constant)
        % Labels in the robust fits' wording. The y label is DIMENSIONLESS (signal photons over
        % reference photons, 1 = no contrast) -- see the y-label note in fitStyle for why it is
        % neither 'ratio' nor 'a.u.'.
        Y_NORMALISED = 'normalised fluorescence   (signal / reference)'
        Y_CONTRAST   = 'contrast   |0\rangle - |1\rangle   (normalised)'
        X_FREQUENCY  = 'frequency  (MHz)'
        X_RABI       = 'pulse duration \tau  (\mus)'
        X_RAMSEY     = 'free evolution \tau  (\mus)'
        X_ECHO       = 'total evolution time  2\tau\timescycles  (\mus)'
        X_T1         = '\tau  (\mus)'

        VIEW_DIFFERENCE = ['|0' char(10217) ' ' char(8722) ' |1' char(10217)]   % the view button of |0> - |1> (was 'Referenced')

        AUTOSCALE_TIP = 'Auto-scale: let go of the zoom and follow the data'
    end

    methods (Static)
        function C = col()
            % The palette, as a struct: surface, ink, ink2, s1, s2, s3 (+ fitStyle's others).
            persistent cached
            if isempty(cached)
                cached = ExpPlotStyle.fallbackCol();
                try
                    if exist('fitStyle', 'file') == 2
                        S = fitStyle();
                        cached = S.col;
                    end
                catch
                    % fitStyle exists but failed: the copy below is the same palette.
                end
            end
            C = cached;
        end

        function apply(gAxes, nDim, xVector)
            % Restyle the experiment axes and everything drawn on them.
            if isempty(gAxes) || ~isgraphics(gAxes)
                return
            end
            if ~exist('xVector', 'var'); xVector = []; end
            C = ExpPlotStyle.col();

            % --- axes: secondary ink, ticks out, no box, solid 12% grid behind the data
            set(gAxes, 'FontSize', 9, 'XColor', C.ink2, 'YColor', C.ink2, ...
                'TickDir', 'out', 'Color', C.surface, 'Box', 'off');
            gAxes.XLabel.Color = C.ink2;
            gAxes.YLabel.Color = C.ink2;
            if nDim == 1
                grid(gAxes, 'on');
                set(gAxes, 'GridLineStyle', '-', 'GridAlpha', 0.12, 'Layer', 'bottom');
            else
                % An image fills the axes: a grid would only draw over it.
                grid(gAxes, 'off');
                set(gAxes, 'Layer', 'top');
                cb = ExpPlotStyle.findColorbar(gAxes);
                if ~isempty(cb)
                    set(cb, 'Color', C.ink2, 'FontSize', 9, 'TickDirection', 'out', 'Box', 'off');
                end
                return
            end

            % --- the series. Children are newest-first, so flip to drawing order: the first
            % signal gets blue (s1), the second amber (s2), the third slate (s3).
            kids = flipud(gAxes.Children(:));
            k = 0;
            for i = 1:numel(kids)
                h = kids(i);
                if strcmp(h.Tag, 'ExpFitOverlay')   % ExpFit.TAG: a fit curve, not a series
                    continue
                end
                if any(strcmp(h.Type, {'errorbar', 'line'}))
                    k = k + 1;
                    ExpPlotStyle.styleSeries(h, k, C);
                end
            end

            % --- x held to the sweep, with a 2% pad. Auto-limits round outward to a tick and
            % leave an empty strip that reads as "the sweep stopped early".
            x = xVector(isfinite(xVector));
            if numel(x) >= 2 && max(x) > min(x)
                pad = 0.02*(max(x) - min(x));
                xlim(gAxes, [min(x) - pad, max(x) + pad]);
            end

            % --- legend: fixed corner, no box, with headroom reserved so it never sits on
            % the data ('best' is only as good as MATLAB's collision search).
            lg = gAxes.Legend;
            ylim(gAxes, 'auto');
            if ~isempty(lg) && isvalid(lg) && strcmp(lg.Visible, 'on')
                set(lg, 'Location', 'northeast', 'Box', 'off', 'TextColor', C.ink2, 'FontSize', 8);
                lg.String = ExpPlotStyle.ketify(lg.String);
                yl = ylim(gAxes);
                span = yl(2) - yl(1);
                if all(isfinite(yl)) && span > 0
                    ylim(gAxes, [yl(1), yl(2) + 0.28*span]);
                end
            end
        end

        %% ---- interacting with the live plot
        % Drag = pan, scroll = zoom, hover = data tip (click pins it), and a toolbar (top right,
        % on hover) with export, pinned data tips, pan, zoom and AUTO-SCALE. No figure-wide mode:
        % the window used to switch data-cursor mode on, and while any mode is on MATLAB turns
        % zoom and pan off -- which is why nothing in the plot could be moved.
        %
        % A ZOOM SURVIVES THE NEXT AVERAGE. Every update redraws the series and puts the
        % limits back to the sweep, so a zoom used to last until the average ended. Now
        % noteUserLimits (before the redraw) compares the limits with the ones settleLimits
        % set last time: different means the user moved them, and they are HELD until the
        % auto-scale button lets go. Comparing is enough -- nothing else changes the limits
        % between two updates -- and needs no callback on every pan step. Double-click
        % restore is left out of the interactions: it restored MATLAB's idea of the original
        % view, which is a stale one here, and it would then be held.

        function noteUserLimits(gAxes)
            if isempty(gAxes) || ~isgraphics(gAxes) || isempty(gAxes.Children); return; end
            last = getappdata(gAxes, 'ExpLastLimits');
            if numel(last) ~= 4; return; end
            cur = [xlim(gAxes), ylim(gAxes)];
            tol = 1e-9 * max([abs(last), abs(cur), 1]);
            if any(abs(cur - last) > tol)
                setappdata(gAxes, 'ExpHeldLimits', cur);
            end
        end

        function settleLimits(gAxes, fresh)
            % After a redraw: the held limits if the user zoomed, else the automatic ones,
            % frozen either way (so the next noteUserLimits has something to compare with).
            %
            % fresh: the redraw put the limits back to automatic (plotResults does, every
            % update), so they are the ones the auto-scale button returns to. A redraw of the
            % fit alone (Auto-fit after an average) is NOT fresh: the limits on the axes then
            % are whatever was there -- a zoom, say -- and taking them as "automatic" made
            % Home return to that zoom.
            if ~exist('fresh', 'var'); fresh = true; end
            if isempty(gAxes) || ~isgraphics(gAxes); return; end
            ExpPlotStyle.ensureInteractive(gAxes);
            if fresh
                ExpPlotStyle.autoY(gAxes);      % y to what is VISIBLE (a hidden |0> is out)
                setappdata(gAxes, 'ExpAutoLimits', [xlim(gAxes), ylim(gAxes)]);
            end
            held = getappdata(gAxes, 'ExpHeldLimits');
            lim = [xlim(gAxes), ylim(gAxes)];
            if ExpPlotStyle.validLim(held); lim = held; end
            if ExpPlotStyle.validLim(lim)
                xlim(gAxes, lim(1:2)); ylim(gAxes, lim(3:4));
            end
            setappdata(gAxes, 'ExpLastLimits', [xlim(gAxes), ylim(gAxes)]);
        end

        function refitVisible(gAxes)
            % Something was hidden or shown: fit y to what is visible now. A held zoom stays.
            if isempty(gAxes) || ~isgraphics(gAxes); return; end
            if ExpPlotStyle.validLim(getappdata(gAxes, 'ExpHeldLimits')); return; end
            ExpPlotStyle.autoY(gAxes);
            auto = getappdata(gAxes, 'ExpAutoLimits');
            if ExpPlotStyle.validLim(auto); auto(3:4) = ylim(gAxes); else; auto = [xlim(gAxes), ylim(gAxes)]; end
            setappdata(gAxes, 'ExpAutoLimits', auto);
            setappdata(gAxes, 'ExpLastLimits', [xlim(gAxes), ylim(gAxes)]);
        end

        function autoY(gAxes)
            % y from what is VISIBLE -- MATLAB's automatic limits leave hidden lines out, so a
            % hidden |0> (Projections: |1> only) no longer sets the scale -- with the legend's
            % headroom on top: what apply does, once visibility is known.
            ylim(gAxes, 'auto');
            yl = ylim(gAxes);
            lg = gAxes.Legend;
            span = yl(2) - yl(1);
            if ~isempty(lg) && isvalid(lg) && strcmp(lg.Visible, 'on') && all(isfinite(yl)) && span > 0
                yl(2) = yl(2) + 0.28*span;
            end
            if all(isfinite(yl)) && yl(2) > yl(1); ylim(gAxes, yl); end
        end

        function tf = validLim(L)
            tf = numel(L) == 4 && all(isfinite(L)) && L(2) > L(1) && L(4) > L(3);
        end

        function releaseLimits(gAxes)
            % Forget a held zoom (a new view, a new run).
            if isempty(gAxes) || ~isgraphics(gAxes); return; end
            if isappdata(gAxes, 'ExpHeldLimits'); rmappdata(gAxes, 'ExpHeldLimits'); end
            if isappdata(gAxes, 'ExpLastLimits'); rmappdata(gAxes, 'ExpLastLimits'); end
        end

        function autoScale(gAxes)
            % The toolbar's auto-scale: let go of the zoom and follow the data again.
            if isempty(gAxes) || ~isgraphics(gAxes); return; end
            if isappdata(gAxes, 'ExpHeldLimits'); rmappdata(gAxes, 'ExpHeldLimits'); end
            auto = getappdata(gAxes, 'ExpAutoLimits');
            if ExpPlotStyle.validLim(auto)
                xlim(gAxes, auto(1:2));         % the sweep, as the last full redraw set it
            else
                xlim(gAxes, 'auto');
            end
            ExpPlotStyle.autoY(gAxes);          % y recomputed, not remembered
            setappdata(gAxes, 'ExpAutoLimits', [xlim(gAxes), ylim(gAxes)]);
            setappdata(gAxes, 'ExpLastLimits', [xlim(gAxes), ylim(gAxes)]);
        end

        function ensureInteractive(gAxes)
            % The toolbar and interactions, put back if a redraw reset the axes.
            try
                tb = gAxes.Toolbar;
                if ~isempty(tb) && isvalid(tb) && ...
                        ~isempty(findobj(tb.Children, 'Tooltip', ExpPlotStyle.AUTOSCALE_TIP))
                    return
                end
                tb = axtoolbar(gAxes, {'export', 'datacursor', 'pan', 'zoomin', 'zoomout'});
                axtoolbarbtn(tb, 'push', 'Icon', 'restoreview', 'Tooltip', ExpPlotStyle.AUTOSCALE_TIP, ...
                    'ButtonPushedFcn', @(~, ~) ExpPlotStyle.autoScale(gAxes));
                enableDefaultInteractivity(gAxes);
                gAxes.Interactions = [panInteraction, zoomInteraction, dataTipInteraction];
            catch
                % older releases: no axes toolbar; the figure's own tools still work
            end
        end

        function styleFigure(fig)
            % For the copies: 'Open In Figure' and the saved .png/.fig.
            if ~isempty(fig) && isgraphics(fig)
                set(fig, 'Color', ExpPlotStyle.col().surface);
            end
        end

        function styleTitle(gAxes, str)
            % fitStyle's title: normal weight, 9 pt, ink.
            title(gAxes, str, 'FontWeight', 'normal', 'FontSize', 9, ...
                'Color', ExpPlotStyle.col().ink, 'Interpreter', 'none');
        end
    end

    methods (Static, Access = private)
        function styleSeries(h, k, C)
            % fitStyle.data: filled markers with a white edge, a thin connecting line, error
            % bars at full opacity in the marker's own hue and no caps.
            slots = {C.s1, C.s2, C.s3};
            c = slots{mod(k - 1, numel(slots)) + 1};
            set(h, 'Color', c, 'LineWidth', 1.1, 'LineStyle', '-', 'Marker', 'o', ...
                'MarkerSize', 6, 'MarkerFaceColor', c, 'MarkerEdgeColor', C.surface);
            if k > numel(slots)
                % Only ESR's raw view with a mirrored sweep has four series. The 4th repeats a
                % hue, so it changes mark too: dashed, hollow.
                set(h, 'LineStyle', '--', 'MarkerFaceColor', C.surface, 'MarkerEdgeColor', c);
            end
            if isprop(h, 'CapSize')
                h.CapSize = 0;
            end
        end

        function cb = findColorbar(gAxes)
            cb = [];
            try
                cb = gAxes.Colorbar;    % R2018b+
            catch
            end
        end

        function s = ketify(s)
            % '|1>' -> '|1\rangle' so the legend shows a ket, not a "greater than".
            s = regexprep(s, '\|(\w+)>', '|$1\\rangle');
        end

        function C = fallbackCol()
            % A copy of fitStyle's palette, for setups without Setup 7/functions/fits on the path.
            C = struct( ...
                'surface', [252 252 251]/255, ...
                'ink',     [ 20  20  20]/255, ...
                'ink2',    [ 82  81  78]/255, ...
                's1',      [ 58 111 216]/255, ...   % blue, default
                's2',      [230 154  28]/255, ...   % amber
                's3',      [107 120 133]/255, ...   % slate
                'fit',     [176  48  42]/255, ...   % brick red
                'env',     [107 120 133]/255, ...
                'flag',    [ 20  20  20]/255, ...
                'band',    [219 224 232]/255);
        end
    end
end
