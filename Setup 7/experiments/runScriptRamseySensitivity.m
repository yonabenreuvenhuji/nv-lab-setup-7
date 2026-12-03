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
