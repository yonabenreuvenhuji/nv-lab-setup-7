function main()
% A MATLAB that already holds the dummy setup (pastRun or mainOffline started it) cannot run the
% real one: the setup's devices are made once per session, and they would stay the dummies.
if ~isempty(getappdata(groot, 'JsonInfoReaderOverride'))
    error('main:dummySetup', ['This MATLAB runs a dummy setup (no hardware), started by pastRun ' ...
        'or mainOffline. Start the real setup in a fresh MATLAB.']);
end
Setup.init;
GuiControllerImage().start;
end
