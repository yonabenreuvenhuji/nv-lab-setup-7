%% runScriptRamseySensitivity  --  Setup 7: DC magnetic sensitivity by Ramsey (notes/sensitivity.md)
% Ramsey at one tau, sweeping the phase of the second pi/2. The sinusoid's amplitude gives the
% slope dS/dB without moving the field; a run parked at the two steepest phases gives the noise.
% eta = sigma * sqrt(t) / |dS/dB|, in uT/sqrt(Hz). 'eta seq' (t = the whole pulse sequence) is
% the headline; help ramseySensitivity says what each column assumes.
% Frequency, amplitude, halfPiTime and the windows come from the json. On resonance is fine:
% at fixed tau the phase sweep is one sinusoid whatever the detuning.
% Run the cells in order. Cell 2 is the check of walk against classic: needed until they have
% been seen to agree in the lab (TODO T024).

%% Start of session
[jsonLocation, h, awg] = setup7Session;


%% 1. Phase sweep  --  the slope, and the phases to park at
h.control('auto');

s = AWGExpRamseyPhase;
s.askQuestions = false;             % cells 2 and 3 change parameters: restart without the dialog
s.loadJsonParams('all', jsonLocation);
s.tau              = 0.46;          % us: near T2*, on a 14N revival (k x 0.463 us)
s.phases           = 0:15:345;      % deg
s.repeats          = 3000;
s.averages         = 10;
s.balancedSequence = 1;
s.run;
o = ramseySensitivity(struct('exp', s));


%% 2. Walk against classic  --  the same sweep, one point at a time: A and theta0 must agree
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


%% 3. Parked  --  the noise at the two steepest phases, and eta
s.phases   = o.obs(1).parkAt;       % from cell 1
s.averages = 100;
s.run;
o2 = ramseySensitivity(struct('exp', s, 'slope', o));

b = o2.obs(strcmp({o2.obs.name}, o2.best));
fprintf('\n%s, by number of averages: where the two columns part, drift takes over\n', b.name);
fprintf('%9s %16s %16s\n', 'averages', 'sigma measured', 'white noise');
fprintf('%9d %16.2e %16.2e\n', b.sigmaVsN');


%% 4. tau scan  --  cells 1 and 3 at each 14N revival; the best tau has the lowest eta (~30 min)
% Each tau gets its own sweep (theta0 moves with tau) and its own parked run. 0.463 repeats
% cell 1's tau, so the drift of the day is compared at the same time.
taus = round((1:3) / 2.158, 3);     % us: 0.463, 0.927, 1.390
scan = struct('tau', {}, 'sweep', {}, 'parked', {});
for t = taus
    s.useSequenceWalk = true;
    s.tau      = t;
    s.phases   = 0:15:345;
    s.averages = 10;
    s.run;
    o = ramseySensitivity(struct('exp', s));
    s.phases   = o.obs(1).parkAt;
    s.averages = 100;
    s.run;
    o2 = ramseySensitivity(struct('exp', s, 'slope', o));
    scan(end+1) = struct('tau', t, 'sweep', o, 'parked', o2); %#ok<SAGROW>
end

fprintf('\n|0> - |1> by tau (eta in uT/sqrt(Hz))\n%7s %9s %6s %9s %9s %8s %8s %8s\n', ...
    'tau', 'A', 'R^2', 'dS/dB', 'sigma', 'eta seq', 'white', 'wall');
for k = 1:numel(scan)
    a = scan(k).sweep.obs(end);
    b = scan(k).parked.obs(end);
    fprintf('%7.3f %9.2e %6.3f %9.2e %9.2e %8.3g %8.3g %8.3g\n', scan(k).tau, a.A, a.r2, ...
        b.dSdB, b.sigmaAcross, b.etaSeq, b.etaSeqWhite, b.etaWall);
end
