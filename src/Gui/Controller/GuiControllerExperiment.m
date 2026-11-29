classdef GuiControllerExperiment < GuiController
    %GUICONTROLLEREXPERIMENT Gui Controller for an experiment 
    
    properties
        expName
    end
    
    methods
        function obj = GuiControllerExperiment(expName)
            shouldConfirmOnExit = true;
            openOnlyOne = true;
            windowName = sprintf('%s - Plot', expName);
            
            obj = obj@GuiController(windowName, shouldConfirmOnExit, openOnlyOne);
            obj.expName = expName;
        end
        
        function view = getMainView(obj, figureWindowParent)
            % This function should get the main View of this GUI.
            % can call any view constructor with the params:
            % parent=figureWindowParent, controller=obj
            view = ViewExperimentPlot(obj.expName, figureWindowParent, obj);   % to be changed in the future
        end
        
        function onAboutToStart(obj)
            % Callback. Things to run right before the window will be drawn
            % to the screen.
            % Child classes can override this method
            obj.moveToMiddleOfScreen();
            % No datacursormode here: it switched the window's data-cursor MODE on, and while
            % any mode is on MATLAB turns zoom and pan off, so nothing in the plot could be
            % moved. The plot has its own interactions now -- drag, scroll, hover tips and a
            % toolbar (ExpPlotStyle.ensureInteractive).
        end
        
        function onClose(obj)
            % Callback. Things to run when need to close the GUI.
            
            exp = getObjByName(obj.expName);
            ExpFitParams.closeFor(obj.expName);     % its parameter dialog, if open

            if ~isempty(exp)
                exp.checkGraphicAxes;   % Tell the Experiment that vAxes are no longer available for plotting
                
                if exp.isRunning
                    % this requires informing the user
                    EventStation.anonymousWarning('The window closed, force closing %s', obj.expName);
                    exp.emergencyStop();
                end
            end
        end
    end
    
end

