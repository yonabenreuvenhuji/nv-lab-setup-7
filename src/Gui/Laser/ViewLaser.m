classdef ViewLaser < GuiComponent
    %VIEWLASER The section for one laser:
    %   [x] Light on (fast AOM switch)    [x] Source on      (what the laser supports)
    %   Source  [x]  [ 50 % ]  [=====|=====]
    %   Measured: 49.8 %                                    (lasers that report their power)
    %   AOM     [x]  [ 80 % ]  [=======|===]

    methods
        function obj = ViewLaser(parent, controller, laserGate)
            obj@GuiComponent(parent, controller);
            sourceAvailBool = laserGate.isSourceAvail();
            aomAvailBool = laserGate.isAomAvail();
            S = MainGuiStyle;
            C = MainGuiStyle.col();

            [panel, inner] = MainGuiStyle.section(parent.component, sprintf('Laser %s %s', char(183), laserGate.name));
            obj.component = panel;
            innerView = struct('component', inner);

            switchRow = ViewBox(innerView, controller, @uix.HBox, 'Spacing', 10, 'BackgroundColor', C.panel);
            cbxFastOn = ViewBooleanSwitch(switchRow, controller, laserGate.aomSwitch, 'Light on (fast AOM switch)');
            set(cbxFastOn.cbxEnabled, 'BackgroundColor', C.panel, 'FontSize', S.FONT, 'ForegroundColor', C.ink, ...
                'TooltipString', 'The pulse generator''s gate on the AOM. Off: no light reaches the sample.');
            widths = -1;
            if sourceAvailBool && laserGate.source.canSetEnabled && ~laserGate.source.canSetValue
                % only an on/off switch for the source
                cbxSourceOn = ViewBooleanSwitch(switchRow, controller, laserGate.source, 'Source on');
                set(cbxSourceOn.cbxEnabled, 'BackgroundColor', C.panel, 'FontSize', S.FONT, 'ForegroundColor', C.ink);
                widths = [-1 -1];
            end
            switchRow.component.Widths = widths;
            heights = S.ROW_H;

            if sourceAvailBool
                sourceView = ViewLaserPart(innerView, controller, laserGate.source, 'Source');
                heights(end + 1) = sourceView.height;
                if ismethod(laserGate.source, 'measuredPower')
                    heights(end + 1) = ViewLaser.addMeasuredRow(inner, laserGate.source);
                end
            end
            if aomAvailBool
                aom = laserGate.aom;
                if isa(aom, 'AomDoubleNiDaqControlled')
                    aomView = ViewDoubleAom(innerView, controller, aom);
                else
                    aomView = ViewLaserPart(innerView, controller, aom, 'AOM power');
                end
                heights(end + 1) = aomView.height;
            end
            inner.Heights = heights;
            obj.height = MainGuiStyle.sectionHeight(MainGuiStyle.rowsHeight(heights));
            obj.width = 420;
        end % constructor
    end  % methods

    methods (Static)
        function tf = timingSensitiveRunIsOn()
            % The SPCM counter or an experiment is running: background
            % instrument polling should wait.
            tf = false;
            try
                c = getObjByName(SpcmCounter.NAME);
                tf = ~isempty(c) && isvalid(c) && c.isRunning;
                if ~tf
                    name = Experiment.current();
                    if ~isempty(name)
                        e = getObjByName(name);
                        tf = ~isempty(e) && isvalid(e) && e.isRunning;
                    end
                end
            catch
            end
        end
    end

    methods (Static, Access = private)
        function h = addMeasuredRow(box, source)
            % Live power reported by the laser head, under the set point slider
            S = MainGuiStyle;
            C = MainGuiStyle.col();
            h = S.ROW_H;
            row = uix.HBox('Parent', box, 'Spacing', 5, 'BackgroundColor', C.panel);
            uicontrol('Style', 'text', 'Parent', row, 'String', 'Measured', ...
                'HorizontalAlignment', 'left', 'FontSize', S.FONT, ...
                'ForegroundColor', C.ink3, 'BackgroundColor', C.panel);
            lbl = uicontrol('Style', 'text', 'Parent', row, 'String', '', ...
                'HorizontalAlignment', 'left', 'FontSize', S.FONT, 'FontWeight', 'bold', ...
                'ForegroundColor', C.ink, 'BackgroundColor', C.panel);
            row.Widths = [70, -1];
            % Every 5 s, and never while the SPCM counter or an experiment
            % runs: each reading is a serial round trip on MATLAB's main
            % thread, which those loops share - it showed as stalls in the
            % SPCM counter.
            t = timer('ExecutionMode', 'fixedSpacing', 'Period', 5, 'ErrorFcn', @(~, ~) [], ...
                'TimerFcn', @(~, ~) update());
            row.DeleteFcn = @(~, ~) stopTimer();
            update();
            start(t);

            function update()
                if ~isvalid(lbl); return; end
                if ViewLaser.timingSensitiveRunIsOn()
                    lbl.String = 'paused while counting';
                    return
                end
                try
                    p = source.measuredPower();
                    if ~isnan(p); lbl.String = sprintf('%.1f %s', p, source.units); end
                catch
                    lbl.String = 'no reply';
                end
            end
            function stopTimer()
                if isvalid(t); stop(t); delete(t); end
            end
        end
    end
end
