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
% out the drift (a quadratic in time, fitted to every average after the start transient,
% tau1 ~12.5 s, notes/sensitivity.md S7). The figure shows both fits.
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
th = cell(size(steps)); tt = th; A = zeros(size(steps));
clock0 = tic;
for k = 1:numel(steps)
    s.frequency = f0 + steps(k);
    tStart = toc(clock0);
    s.run;
    tEnd = toc(clock0);
    b = ramseySensitivity(struct('exp', s, 'quiet', true)).obs(end);    % |0> - |1>
    th{k} = b.theta0 + rad2deg(b.dB * b.dSdB / b.A);                    % deg: theta0 of each average
    tt{k} = (tStart + ((1:s.averages) - 0.5) / s.averages * (tEnd - tStart)) / 60;   % min
    A(k)  = mean(b.APerAvg(skip+1:end));
end
s.frequency = f0;

% theta0 of every average after the transient = drift(t) + k*df, the drift a quadratic in t
% (it slows down: a straight line left +-9 deg, notes/sensitivity.md S9)
n   = s.averages;
t   = [tt{:}]';
y   = [th{:}]';
y   = mod(y - y(skip+1) + 180, 360) - 180;  % deg, against run 1 (fine while it moves < 180)
dfA = repelem(steps, n)';
use = repmat((1:n)' > skip, numel(steps), 1);
X   = [t.^[0 1 2], dfA];
c   = X(use, :) \ y(use);
res = y(use) - X(use, :) * c;
C   = sum(res.^2) / (nnz(use) - 4) * inv(X(use, :)' * X(use, :)); %#ok<MINV>
tauEff = s.tau + 4 * s.halfPiTime / pi;
yStep = y - X(:, 1:3) * c(1:3);             % drift removed
run = repelem(1:numel(steps), n)';
fprintf('\nDetuning step, |0> - |1>, averages %d-%d of each run\n%12s %8s %22s %10s\n', skip + 1, n, ...
    'MW df (MHz)', 't (min)', 'theta0 - drift (deg)', 'A');
for k = 1:numel(steps)
    i = use & run == k;
    fprintf('%12.3f %8.1f %16.1f +- %3.1f %10.3e\n', steps(k), mean(t(i)), mean(yStep(i)), ...
        std(yStep(i)) / sqrt(nnz(i)), A(k));
end
fprintf('theta0 moves %+.0f +- %.0f deg per MHz of MW up (expected +-%.0f = 360 x tauEff); residual %.1f deg rms\n', ...
    c(4), sqrt(C(4, 4)), 360 * tauEff, std(res));
if c(4) < 0; way = 'falls'; else; way = 'rises'; end
fprintf('MW up = line down, so theta0 %s when the line falls (D falls, or |B| grows on this ms = -1 line)\n', way);

figure('Name', 'Detuning step');
tl = tiledlayout(2, 1, 'TileSpacing', 'compact');
title(tl, sprintf('Detuning step at \\tau = %.3f \\mus: %+.0f \\pm %.0f deg/MHz (expected \\pm%.0f)', ...
    s.tau, c(4), sqrt(C(4, 4)), 360 * tauEff));
col = [0 0.45 0.74; 0.2 0.2 0.2; 0.85 0.33 0.1];   % MW -df, f0, +df
nexttile; hold on; box on
for k = 1:numel(steps)
    ck = col(2 + sign(steps(k)), :);
    i = run == k;
    plot(t(i & ~use), y(i & ~use), 'o', 'Color', ck, 'HandleVisibility', 'off');     % transient: dropped
    h = plot(t(i & use), y(i & use), 'o', 'Color', ck, 'MarkerFaceColor', ck, ...
        'DisplayName', sprintf('MW %+.0f kHz', 1e3 * steps(k)));
    if k > find(steps == steps(k), 1); h.HandleVisibility = 'off'; end
    tf = linspace(min(t(i & use)), max(t(i & use)), 30)';
    plot(tf, [tf.^[0 1 2], steps(k) * ones(size(tf))] * c, '-', 'Color', ck, 'LineWidth', 1.5, ...
        'HandleVisibility', 'off');
end
tf = linspace(min(t), max(t), 200)';
plot(tf, tf.^[0 1 2] * c(1:3), 'k:', 'DisplayName', 'fitted drift');
xlabel('time (min)'); ylabel('\theta_0 - run 1 (deg)');
legend('Location', 'best');
nexttile; hold on; box on
plot(1e3 * dfA(use), yStep(use), '.', 'Color', [0.6 0.6 0.6], 'DisplayName', 'averages, drift removed');
fx = 1.3 * df * [-1 1];
plot(1e3 * fx, c(4) * fx, 'k-', 'LineWidth', 1.5, 'DisplayName', sprintf('fit: %+.0f deg/MHz', c(4)));
plot(1e3 * fx, -360 * tauEff * fx, 'r--', 'DisplayName', sprintf('expected: \\pm%.0f deg/MHz', 360 * tauEff));
plot(1e3 * fx, 360 * tauEff * fx, 'r--', 'HandleVisibility', 'off');
xlabel('MW frequency step (kHz)'); ylabel('\theta_0 - drift (deg)');
legend('Location', 'best');
