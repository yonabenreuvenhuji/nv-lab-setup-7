%% runScriptRamseySensitivity  --  Setup 7: DC magnetic sensitivity by Ramsey (notes/sensitivity.md)
% Ramsey at one tau, sweeping the phase of the second pi/2. The sinusoid's amplitude gives the
% slope dS/dB without moving the field. Each average is fitted on its own: its theta0 is one
% reading of the line (in uT), its mean and amplitude are the light. eta = (rms of the
% readings) * sqrt(time of one average), in uT/sqrt(Hz); 'eta seq' (the pulse sequence) is the
% headline. help ramseySensitivity says what each column assumes (notes/sensitivity.md S6).
% Frequency, amplitude, halfPiTime and the windows come from the json. On resonance is fine:
% at fixed tau the phase sweep is one sinusoid whatever the detuning.
% Run the cells in order. Cell 2 is the check of walk against classic: needed until they have
% been seen to agree in the lab (TODO T024).

%% Start of session
[jsonLocation, h, awg] = setup7Session;


%% 1. Phase sweep  --  the slope, and eta from theta0 per average (~10 min)
h.control('auto');

s = AWGExpRamseyPhase;
s.askQuestions = false;             % cell 2 changes parameters: restart without the dialog
s.loadJsonParams('all', jsonLocation);
s.tau              = 0.927;         % us: the best of the 14N revivals (notes/sensitivity.md S4)
s.phases           = 0:30:330;      % deg: 12 phases, one reading of the line per average
s.repeats          = 1000;          % per phase: an average is ~2.2 s of sequence
s.averages         = 100;
s.balancedSequence = 1;
s.run;
o = ramseySensitivity(struct('exp', s));

b = o.obs(strcmp({o.obs.name}, o.best));
fprintf('\n%s, the line by number of averages (uT): where the two columns part, drift takes over\n', b.name);
fprintf('%9s %16s %16s\n', 'averages', 'dB rms measured', 'white noise');
fprintf('%9d %16.3f %16.3f\n', b.dBVsN');


%% 2. Walk against classic  --  the same sweep, one point at a time: A and theta0 must agree
s.averages = 10;
s.useSequenceWalk = false;
s.run;
s.useSequenceWalk = true;
oc = ramseySensitivity(struct('exp', s, 'quiet', true));
for k = 1:numel(o.obs)
    w = o.obs(k);
    c = oc.obs(k);
    fprintf('%-10s A: walk %.3e, classic %.3e, %.1f sigma apart;  theta0: %.1f vs %.1f deg (+- %.1f)\n', ...
        w.name, w.A, c.A, abs(w.A - c.A) / hypot(w.Aerr, c.Aerr), w.theta0, c.theta0, ...
        rad2deg(hypot(w.Aerr / w.A, c.Aerr / c.A)));
end


%% 3. tau scan  --  cell 1 at each 14N revival; the best tau has the lowest eta (~30 min)
% Each tau gets its own sweep (theta0 moves with tau).
taus = round((1:3) / 2.158, 3);     % us: 0.463, 0.927, 1.390
scan = struct('tau', {}, 'sweep', {});
s.useSequenceWalk = true;
s.phases   = 0:30:330;
s.repeats  = 1000;
s.averages = 100;
for t = taus
    s.tau = t;
    s.run;
    scan(end+1) = struct('tau', t, 'sweep', ramseySensitivity(struct('exp', s))); %#ok<SAGROW>
end

fprintf('\n|0> - |1> by tau (eta in uT/sqrt(Hz))\n%7s %9s %6s %9s %8s %8s %8s %8s\n', ...
    'tau', 'A', 'R^2', 'dS/dB', 'dB rms', 'eta seq', 'white', 'wall');
for k = 1:numel(scan)
    a = scan(k).sweep.obs(end);
    fprintf('%7.3f %9.2e %6.3f %9.2e %8.3g %8.3g %8.3g %8.3g\n', scan(k).tau, a.A, a.r2, ...
        a.dSdB, a.dBrms, a.etaSeq, a.etaSeqWhite, a.etaWall);
end


%% 4. Detuning step  --  the positive control, and which way the line moves (~15 min)
% Needs only the session cell. Stepping the MW up by df is, for the Ramsey phase, the line
% stepping down by df: theta0 must move by 360*df*tauEff degrees (68 deg for 200 kHz at
% tau = 0.927 us), with a sign this cell measures. The AWG frequency is exact, so this checks
% the phase-to-frequency conversion and gives the sign of dB, without the coil calibration;
% the field follows through gamma. Five runs, f0, f0+df, f0, f0-df, f0: the runs at f0 take
% out the drift (fitted as a line in time). Each run's theta0 comes from its averages after
% the start transient (tau1 ~12.5 s, notes/sensitivity.md S7).
s = AWGExpRamseyPhase;
s.askQuestions = false;
s.loadJsonParams('all', jsonLocation);  % f0 from the json, whatever earlier cells left
f0 = s.frequency;
df = 0.2;                           % MHz: 68 deg, well inside +-180 for either sign
s.tau              = 0.927;
s.phases           = 0:30:330;
s.repeats          = 1000;
s.averages         = 30;            % ~2.5 min a run
s.balancedSequence = 1;
skip  = 10;                         % averages dropped (~48 s): the transient is then < 0.2 uT
steps = [0 1 0 -1 0] * df;          % MHz
th = zeros(size(steps)); tMid = th; A = th;
clock0 = tic;
for k = 1:numel(steps)
    s.frequency = f0 + steps(k);
    tStart = toc(clock0);
    s.run;
    tEnd = toc(clock0);
    b = ramseySensitivity(struct('exp', s, 'quiet', true)).obs(end);    % |0> - |1>
    th(k)   = b.theta0 + rad2deg(mean(b.dB(skip+1:end)) * b.dSdB / b.A);
    tMid(k) = tStart + (tEnd - tStart) * (skip + s.averages) / (2 * s.averages);
    A(k)    = b.A;
end
s.frequency = f0;

d = mod(th - th(1) + 180, 360) - 180;   % deg, against the first run
X = [ones(numel(d), 1), tMid(:) / 60, steps(:)];
c = X \ d(:);
res = d(:) - X * c;
tauEff = s.tau + 4 * s.halfPiTime / pi;
fprintf('\nDetuning step, |0> - |1>\n%12s %8s %18s %10s\n', 'MW df (MHz)', 't (min)', 'theta0 - run 1 (deg)', 'A');
fprintf('%12.3f %8.1f %18.1f %10.3e\n', [steps; tMid / 60; d; A]);
fprintf('theta0 moves %+.0f deg per MHz of MW up (expected +-%.0f = 360 x tauEff), drift %+.1f deg/min, residual %.1f deg\n', ...
    c(3), 360 * tauEff, c(2), sqrt(sum(res.^2) / max(numel(d) - 3, 1)));
if c(3) < 0; way = 'falls'; else; way = 'rises'; end
fprintf('MW up = line down, so theta0 %s when the line falls (D falls, or |B| grows on this ms = -1 line)\n', way);
