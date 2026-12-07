%% runScriptEchoVirtualAC  --  Setup 7: AC sensitivity by an echo under a virtual AC field
% The coils are DC only, so the AC field is emulated: each pulse's carrier phase is shifted by
% the phase a field B cos(2*pi*f*t + phi) would have given the spins (AWGExpEchoVirtualAC,
% notes/sensitivity.md S13). Sweeping B at one tau gives a fringe S(B) = m + A cos(kappa B):
% kappa is known exactly (4*gamma*T for the tuned field, T = 2*cycles*tau), so a fit with kappa
% free is the positive control, and each average's fringe phase is one reading of the field,
% as in runScriptRamseySensitivity. It tests the sequence and the readout, not that a real
% field reaches the spins. Frequency, amplitude, halfPiTime, piTime and the windows come from
% the json. Run the cells in order; 3 is optional.

%% Start of session
[jsonLocation, h, awg] = setup7Session;


%% 1. XY8-8 at the first 13C revival, the tuned field  --  kappa and eta (~15 min)
% Expected before data (S13, testVirtualAc):
%   kappa: predicted 44.1 rad/uT (a fringe every 0.142 uT); the fit 0.97-1.00 of it (detuned
%          pulses on the 14N lines lower it, for a real field too)
%   the fringe: ~2.5e-3 on |0> - |1>, even in B (|b/a| small)
%   eta: ~0.55 nT/sqrt(Hz) within x2 (S11), unless something fast limits it
h.control('auto');

v = AWGExpEchoVirtualAC;
v.askQuestions = false;             % the later cells change parameters: no dialog
v.loadJsonParams('all', jsonLocation);
v.cycles           = 8;
v.pulsePhase       = 'XYXYYXYX';
v.tau              = 24.61;         % us: the first 13C revival at 37.95 G (notes/decoupling.md D4)
v.acAmplitudes     = -0.15:0.0075:0.15;   % uT: two fringes each side of 0
v.acFrequency      = [];            % tuned: 1/(4 tau) = 10.16 kHz
v.acPhase          = 0;
v.repeats          = 1000;          % an average is ~70 s of sequence
v.averages         = 10;
v.balancedSequence = 1;
v.run;
o = virtualAcAnalysis(struct('exp', v));


%% 2. Null control  --  a sine (acPhase 90) gives kappa = 0: the trace must be flat (~8 min)
v.acPhase  = 90;
v.averages = 5;
v.run;
o0 = virtualAcAnalysis(struct('exp', v));
v.acPhase  = 0;


%% 3. Hahn at the same tau (optional)  --  kappa 5.52 rad/uT (period 1.14 uT), eta ~1.2 nT/sqrt(Hz) (~3 min)
v.cycles       = 1;
v.pulsePhase   = 'Y';
v.acAmplitudes = -1.2:0.06:1.2;     % uT
v.averages     = 10;
v.run;
oH = virtualAcAnalysis(struct('exp', v));
