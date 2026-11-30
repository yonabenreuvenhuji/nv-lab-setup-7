%% runScriptBasicExpAWG  --  Setup 7
% Run the session cell first, and again after re-running main.
% Walk mode, newOrderEveryAverage and the CW-ESR window are class defaults: no need to set them.
% Fits take one struct and return one struct: o = rabiFitRobust(struct('exp', b)).
% o = b.fit is the same call, and also draws the fit on the experiment window and saves it
% with the run (b.fit(struct('nFreq', 2)) for options; b.autoFit = 'end' fits every run).
% When a fit struggles: b.fit(struct('start', struct('delta', 0.4), 'limits', struct('T2star',
% [0.5 5]), 'fixed', struct('p', 2))) -- the same as the window's Parameters... dialog, which
% lists every parameter by name with its error and the model's formula.
% b.saveToFile saves a run that was not autosaved (shouldAutosave = false), fits included.

%% Start of session
[jsonLocation, h, awg] = setup7Session;     % setup7Session('2026-08-14') pins an older calibration


%% ESR, zero field  --  the single dip at D
h.control('off');

a = AWGExpESR;
a.loadJsonParams('all', jsonLocation);      % also sets the CW window (esrWindowPick)
a.frequency  = 2870 + (-100:1:100);
a.repeats    = 50;
a.averages   = 3;                           % never 1: sterr is not a standard error at 1
a.amplitude  = -16;
a.isTracking = 0;

tId = tic; a.run;
fprintf('ESR: %.1f s, %d SCPI commands\n', toc(tId), a.AWG.commandCount);
o = esrFitRobust(struct('exp', a, 'nLines', 1));    % the resonator's dip is fitted separately


%% ESR, with field  --  the four-orientation spectrum
h.control('auto');

a = AWGExpESR;
a.loadJsonParams('all', jsonLocation);
a.frequency  = 2750 : 2 : 3000;
a.repeats    = 100;
a.averages   = 3;
a.amplitude  = -35;
a.isTracking = 0;

tId = tic; a.run;
fprintf('ESR: %.1f s, %d SCPI commands\n', toc(tId), a.AWG.commandCount);
o = esrFitRobust(struct('exp', a));     % lines, resonator dip, and the field: o.B, o.tiltDeg, o.D


%% Pulsed ESR
h.control('auto');

p = AWGExpESRPulsed;
p.loadJsonParams('all', jsonLocation);
p.frequency       = 2762 + (-10:0.1:10);
p.repeats         = 300;
p.averages        = 4;
p.amplitude       = -44;
p.mwPulseDuration = 0.572;
p.run;
o = esrFitRobust(struct('exp', p));     % also tests for the 14N triplet (o.hyperfine)
%% 
h.control('auto');

a = AWGExpESR;
a.loadJsonParams('all', jsonLocation);
a.frequency       = 2762 + (-10:0.1:10);
a.repeats         = 300;
a.averages        = 4;
a.amplitude       = -44;
a.isTracking = 0;

tId = tic; a.run;
fprintf('ESR: %.1f s, %d SCPI commands\n', toc(tId), a.AWG.commandCount);
o = esrFitRobust(struct('exp', a));     % lines, resonator dip, and the field: o.B, o.tiltDeg, o.D



%% Pulsed vs CW ESR comparison
out = esrPulsedVsCwCompare;


%% Rabi, COARSE  --  find the period
h.control('auto');

b = AWGExpRabi;
b.loadJsonParams('all', jsonLocation);
b.nChannels = 2;                    % BEFORE amplitude: set.nChannels re-enters
b.amplitude = -20 + [0 0];          % set.amplitude, which would add amplitudeDiff twice
b.timeDelay = 0;                    % channelPhase is the phase knob; they are additive
b.repeats          = 300;
b.averages         = 2;
b.isTracking       = 0;
b.balancedSequence = 1;
b.shouldAutosave   = true;
b.tau = round(0.02 : 0.06 : 6, 10);

b.AWG.resetCommandCount; tId = tic;
b.run;
fprintf('coarse Rabi: %.1f s, %d SCPI commands\n', toc(tId), b.AWG.commandCount);

o = rabiFitRobust(struct('exp', b));
fprintf('pi = %.1f +/- %.1f ns at %.3f +/- %.3f MHz\n', ...
        1e3*o.pulses(2), 1e3*o.pulsesErr(2), o.f, o.fErr);


%% Rabi, FINE  --  the measurement, tau range from the coarse fit
t_pi = o.pulses(2);                 % o.pulses is already in us
if ~isfinite(t_pi) || t_pi <= 0
    error(['Fine Rabi: the coarse fit did not return a usable pi time (%g us). Re-run the ' ...
           'coarse cell and check its R^2 against the noise ceiling before continuing.'], t_pi);
end
tauMax = 7 * t_pi;                              % about 3.5 periods
dtau   = max(round((2*t_pi)/10, 3), 0.005);     % 10 points per period, floored at one AWG step

h.control('auto');
b = AWGExpRabi;
b.loadJsonParams('all', jsonLocation);
b.nChannels = 2;
b.amplitude = -16 + [0 0];
b.timeDelay = 0;
b.repeats          = 3000;
b.averages         = 2;
b.isTracking       = 0;
b.balancedSequence = 1;
b.shouldAutosave   = false;
tauList = round(max(0.02, dtau) : dtau : tauMax, 3);
if numel(tauList) < 12
    error(['Fine Rabi: the tau list came out with %d points (%g to %g us in steps of %g), ' ...
           'which is not a sweep. t_pi = %g us from the coarse fit -- if that looks wrong, ' ...
           'the coarse fit is the problem, not this cell.'], ...
          numel(tauList), max(0.02, dtau), tauMax, dtau, t_pi);
end
fprintf('fine tau: %d points, %.3f to %.3f us, %.1f points per period, %.1f periods\n', ...
        numel(tauList), min(tauList), max(tauList), (2*t_pi)/dtau, ...
        (max(tauList) - min(tauList))/(2*t_pi));
b.tau = tauList;

b.AWG.resetCommandCount; tId = tic;
b.run;
fprintf('fine Rabi: %.1f s, %d SCPI commands\n', toc(tId), b.AWG.commandCount);

o = rabiFitRobust(struct('exp', b));
fprintf('pi = %.1f +/- %.1f ns at %.3f +/- %.3f MHz\n', ...
        1e3*o.pulses(2), 1e3*o.pulsesErr(2), o.f, o.fErr);


%% Rabi, sanity check  --  on whichever Rabi you just ran
% R^2 means little alone: compare it with the noise ceiling, the best any fit could reach.
fprintf('\ncontrast          %.2f %%\n', 100*o.contrast);
fprintf('R^2               %.4f   (noise ceiling %.4f)\n', ...
        o.r2, 1 - sum(o.e.^2)/sum((o.y - mean(o.y)).^2));
fprintf('points per period %.1f     (below 8 the plot looks worse, the fit does not)\n', ...
        o.pointsPerPeriod);
fprintf('periods spanned   %.1f     (>= 3 for a frequency, >= 6 for a decay)\n', ...
        o.periodsSpanned);
fprintf('resid autocorr    %+.2f     (|.| > 0.4 means one frequency is the wrong model)\n', ...
        o.residAutocorr);
if o.contrast < 0.01
    fprintf(['\nContrast under 1%%: check the MW is reaching the sample. If workChannels\n' ...
             'is missing from prepare AND keepOn is false, the outputs are OFF and every\n' ...
             'point returns ratio ~= 1 with no error at all.\n']);
end
if abs(o.residAutocorr) > 0.4
    fprintf(['\nTry rabiFitRobust(struct(''exp'', b, ''nFreq'', 2)): a second orientation may be\n' ...
             'driven off resonance, adding a component at sqrt(Omega^2 + Delta^2).\n']);
end


%% Ramsey  --  T2*, on resonance
% Frequency, halfPiTime, amplitude and windows from the json. No detuning needed: the 14N
% hyperfine splitting (2.158 MHz) gives the fringes.
h.control('auto');

r = AWGExpRamsey;
r.loadJsonParams('all', jsonLocation);
r.tau              = round(0.01 : 0.015 : 2.5, 3);  % us; ~30 points per hyperfine beat
r.repeats          = 3000;
r.averages         = 2;
r.balancedSequence = 1;
% r.virtualDetuning = 3;   % MHz: phase ramp on the 2nd pulse, so o.detuning has its SIGN.
%                          % +3 and -3 give the same detuning (different-looking fringes).
%                          % Check the sign convention once (AWGExpRamsey header): step the
%                          % frequency up 0.5 MHz, o.detuning should rise 0.5; if it falls,
%                          % set rampSense = -1 in AWGExpRamsey (or r.rampSense = -1 here)

r.AWG.resetCommandCount; tId = tic;
r.run;
fprintf('Ramsey: %.1f s, %d SCPI commands\n', toc(tId), r.AWG.commandCount);

o = ramseyFitRobust(struct('exp', r));
fprintf('T2* = %.3f +/- %.3f us, detuning %.3f +/- %.3f MHz, contrast %.2f %%\n', ...
        o.T2star, o.T2starErr, o.delta, o.deltaErr, 100*o.contrast);


%% Ramsey, sanity check  --  on the fit you just ran
fprintf('\nT2*               %.3f +/- %.3f us\n', o.T2star, o.T2starErr);
fprintf('detuning          %.3f +/- %.3f MHz\n', o.delta, o.deltaErr);
fprintf('contrast          %.3f +/- %.3f %%\n', 100*o.contrast, 100*o.contrastErr);
fprintf('stretch p         %.2f +/- %.2f    (2 = Gaussian bath, 1 = Lorentzian)\n', o.p, o.pErr);
fprintf('components        %s MHz\n', mat2str(round(o.freqs*1000)/1000));
fprintf('R^2               %.4f   (noise ceiling %.4f)\n', o.r2, o.r2Ceiling);
fprintf('reduced chi2      %.2f\n', o.chi2Reduced);
fprintf('resid acf         %+.2f    (|.| > 0.4 = the residual walks, model is missing\n', ...
        o.residAutocorr);
fprintf('                          something. Phase IS fitted, freely and per projection,\n');
fprintf('                          so a residual that LOOKS phase-shifted is a FREQUENCY\n');
fprintf('                          error -- try showResid = true, then fitHyperfine)\n');
if o.hyperfineFreed
    fprintf('hyperfine A       FREED by autoHyperfine: %.3f -> %.3f MHz\n', o.AFixed, o.A);
end
fprintf('span              %.2f us = %.1f beats, %.1f points per beat\n', ...
        o.spanUs, o.beatsSpanned, o.pointsPerBeat);
if o.traces == 2
    fprintf('|0>/|1> amplitude %+.3f     (should be -1; anything else and the two readout\n', ...
            o.ampRatio);
    fprintf('                            windows are not what the class documents)\n');
end
if o.T2star > 0.9*o.spanUs
    fprintf(['\nT2* is at or past the end of the tau list, so it is an extrapolation rather\n' ...
             'than a measurement. Raise tauMax to about %.1f us and re-run.\n'], 3*o.T2star);
end
if o.nDown > 0
    fprintf(['\n%d point(s) were down-weighted, at tau = %s us. On the CLASSIC path those are\n' ...
             'usually the per-point re-arm: repeats that fire before the AWG resumes see no\n' ...
             'microwave, so the point is diluted toward ratio = 1. Walk mode does not produce\n' ...
             'them, so on this cell they are worth a look rather than a shrug.\n'], ...
            o.nDown, mat2str(round(o.downTau*1000)/1000));
end
if o.contrast < 0.002
    fprintf(['\nContrast under 0.2%%: check halfPiTime in the json before blaming the sample.\n' ...
             'A wrong pi/2 costs contrast on every path at once and looks exactly like this.\n']);
end


%% Echo  --  T2
% Frequency, halfPiTime, piTime, amplitude and windows from the json. x axis: the total
% evolution 2*tau*cycles. Walk holds the MW gate at the longest tau; echoGateTest found up to
% 240 us of excess harmless.
h.control('auto');

e = AWGExpEcho;
e.loadJsonParams('all', jsonLocation);
e.cycles           = 1;                 % Hahn echo
e.pulsePhase       = 'Y';
e.tau              = 1 : 1 : 60;        % us; linear, so the 13C revivals are sampled
e.repeats          = 2000;
e.averages         = 2;
e.balancedSequence = 1;

e.AWG.resetCommandCount; tId = tic;
e.run;
fprintf('Echo: %.1f s, %d SCPI commands\n', toc(tId), e.AWG.commandCount);

o = echoFitRobust(struct('exp', e));
fprintf('Echo: T2 = %.3f +/- %.3f us, p = %.2f, contrast = %.3f%%\n', ...
        o.T2, o.T2Err, o.p, 100*o.contrast);


%% Echo, XY8  --  T2 under decoupling
% As the Echo cell, with 8 pi pulses. The gate reaches 2*15*8 = 240 us.
h.control('auto');

e = AWGExpEcho;
e.loadJsonParams('all', jsonLocation);
e.cycles           = 8;
e.pulsePhase       = 'XYXYYXYX';        % XY8; cycles = 16 repeats it: XY16
e.tau              = 1 : 0.15 : 15;     % us, half the pi-pulse spacing
e.repeats          = 2000;
e.averages         = 2;
e.balancedSequence = 1;

e.AWG.resetCommandCount; tId = tic;
e.run;
fprintf('XY8: %.1f s, %d SCPI commands\n', toc(tId), e.AWG.commandCount);

o = echoFitRobust(struct('exp', e));    % T2 and the revival period (not the 13C field: Hahn mapping)


%% T1  --  AWGExpT1
% Frequency, piTime, amplitude and windows from the json. Classic mode only (tau is a wait in
% the pulse sequence): the AWG is re-armed at every point. The MW switch stays open through
% the wait (mwGateMode 'tau'); t1GateTest says whether that leaks.
h.control('auto');

t = AWGExpT1;
t.loadJsonParams('all', jsonLocation);
t.tau      = unique(round(logspace(log10(100), log10(6000), 12)));   % us
t.repeats  = 3000;
t.averages = 6;                         % ~0.4% contrast needs ~18000 shots per point

t.AWG.resetCommandCount; tId = tic;
t.run;
fprintf('T1: %.1f s, %d SCPI commands\n', toc(tId), t.AWG.commandCount);

o = t1FitRobust(struct('exp', t));      % if o.measured is false, it prints why
fprintf('T1 = %.0f +/- %.0f us, p = %.2f, contrast %.3f%%\n', o.T1, o.T1Err, o.p, 100*o.contrast);


%% ---- diagnostics ------------------------------------------------------
% Only when something looks wrong (experiments\_diagnostics\ and functions\):
%   rabiWalkCompare   walkAudit   esrPulsedVsCwCompare   ramseyGateTest   echoGateTest
%   t1GateTest   awgDrainErrors(awg)   scopeProbe   esrWindowPick
% Are the MW switches gating? A flat spectrum here means yes:
%   a.driveMWSwitches = false; a.restart; a.driveMWSwitches = true;
