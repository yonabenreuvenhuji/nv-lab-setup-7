function ok = testVirtualAc()
%TESTVIRTUALAC Offline grader for the virtual AC field (AWGExpEchoVirtualAC, virtualAcAnalysis).
% No hardware, a few seconds. Run after setup7AddPath:  testVirtualAc
%
% A two-level simulation in the MW's frame, with the AWG's convention: a waveform
% cos(w t + alpha) turns the spin about the axis at alpha, and a line raised by D turns it
% about z by +2*pi*D*t. That convention gives AWGExpRamseyPhase's measured sign (theta0
% rises with the line, notes/sensitivity.md S9); the first check shows it. Then a REAL field,
% integrated numerically, against the class's VIRTUAL phases (pulse k written with alpha - Phi_k):
% the same populations, so the class's times, signs and radPerUT are right.

    fprintf('\n=== testVirtualAc ===\n');
    g = AWGExpEchoVirtualAC.GAMMA;
    ok = true;

    % 1. The convention reproduces S9: the Ramsey readout's theta0 rises with the line
    th = linspace(0, 2*pi, 721); tau = 0.46;
    th0 = @(D) th(find(arrayfun(@(t) ramsey(D, tau, t), th) == max(arrayfun(@(t) ramsey(D, tau, t), th)), 1));
    d = angle(exp(1i * (th0(0.1) - th0(0))));
    ok = check(ok, 'Ramsey sign', abs(d - 2*pi*0.1*tau) < 0.02, ...
        sprintf('theta0 moves by %+.3f rad for +0.1 MHz, 2 pi D tau = %.3f', d, 2*pi*0.1*tau));

    % 2. A real field and the virtual phases give the same populations (instantaneous pulses),
    %    with and without a static detuning (a 14N line), for any frequency and phase
    tau = 24.61; xy8 = 'XYXYYXYX';
    cases = {8, xy8, 1/(4*tau), 0; 8, xy8, 1/(4*tau), pi/2; 8, xy8, 0.007, pi/6; 1, 'Y', 1/(4*tau), 0};
    worst = 0;
    for c = 1:size(cases, 1)
        [N, ph, f, phi] = cases{c, :};
        for D0 = [0, 2.16]
            for B = [-0.15, -0.04, 0.0075, 0.11]
                for half = [0, pi]
                    worst = max(worst, abs(echo(N, ph, tau, B, f, phi, D0, half, 'real') ...
                                          - echo(N, ph, tau, B, f, phi, D0, half, 'virtual')));
                end
            end
        end
    end
    ok = check(ok, 'real = virtual', worst < 1e-9, sprintf('largest population difference %.1e', worst));

    % 3. radPerUT is the echo's phase per uT: 4*gamma*T for the tuned cosine, and the fringe
    %    the simulation gives (fitted with virtualAcAnalysis's fit) for an untuned field
    T = 2 * 8 * tau;
    k8 = AWGExpEchoVirtualAC.radPerUT(tau, 8, 1/(4*tau), 0);
    ok = check(ok, 'tuned kappa', abs(k8 / (4*g*T) - 1) < 1e-12, sprintf('%.4f rad/uT = 4 gamma T', k8));
    Bs = -0.15:0.0075:0.15;
    for c = [1 3]
        [N, ph, f, phi] = cases{c, :};
        S = arrayfun(@(b) echo(N, ph, tau, b, f, phi, 0, 0, 'real'), Bs);
        e = synthRun(Bs, S, tau, N, f, phi);
        o = virtualAcAnalysis(struct('exp', e, 'quiet', true));
        ok = check(ok, sprintf('kappa, case %d', c), abs(o.fit(1).ratio - 1) < 1e-6, ...
            sprintf('simulated %.6f rad/uT, radPerUT %.6f', o.fit(1).kappa, o.kappaPred));
    end

    % 4. The null control: a sine (phase 90 deg) gives no echo phase, so a flat trace
    k0 = AWGExpEchoVirtualAC.radPerUT(tau, 8, 1/(4*tau), pi/2);
    S = arrayfun(@(b) echo(8, xy8, tau, b, 1/(4*tau), pi/2, 0, 0, 'real'), Bs);
    ok = check(ok, 'null control', k0 < 1e-12 && max(S) - min(S) < 1e-12, ...
        sprintf('radPerUT %.1e, trace spread %.1e', k0, max(S) - min(S)));

    % 5. Finite pulses (pi 36.7 ns, pi/2 18 ns). (a) The real field also turns the spins during
    %    them, which the virtual phases leave out: about N*tp/T of kappa. (b) On a detuned line
    %    the pulses themselves lower kappa, for a real field and the virtual one alike; the
    %    three 14N lines (MW on the middle one) give what the lab's fit should find
    tp = 0.0367; h = 0.018;
    kOf = @(D0, how) virtualAcAnalysis(struct('exp', synthRun(Bs, arrayfun(@(b) ...
        echoFinite(8, xy8, tau, b, 1/(4*tau), 0, D0, tp, h, how), Bs), tau, 8, 1/(4*tau), 0), 'quiet', true)).fit(1).kappa;
    kReal = kOf(1.0, 'real'); kVirt = kOf(1.0, 'virtual');
    ok = check(ok, 'finite: emulation', abs(kReal / kVirt - 1) < 2e-3, ...
        sprintf('real %.4f, virtual %.4f rad/uT: %+.1e (1 MHz detuned)', kReal, kVirt, kReal / kVirt - 1));
    S = 0;
    for D0 = [-2.16, 0, 2.16]
        S = S + arrayfun(@(b) echoFinite(8, xy8, tau, b, 1/(4*tau), 0, D0, tp, h, 'virtual'), Bs) / 3;
    end
    k3 = virtualAcAnalysis(struct('exp', synthRun(Bs, S, tau, 8, 1/(4*tau), 0), 'quiet', true)).fit(1).kappa;
    k0 = kOf(0, 'virtual');
    ok = check(ok, 'finite: detuning', abs(k0 / k8 - 1) < 1e-3 && k3 / k8 > 0.95, ...
        sprintf('kappa / radPerUT: %.4f on resonance, %.4f at 1 MHz, %.4f over the 14N lines', ...
        k0 / k8, kVirt / k8, k3 / k8));

    % 6. The analysis: a fringe of 2.5e-3 on |0> - |1> with noise; kappa comes back, and a
    %    field per average of known size comes back in uT through ramseySensitivity
    rng(5);
    nAvg = 200; sigma = 1e-3; A = 1.25e-3;
    kp = 4*g*T;
    wob = 0.02 * randn(1, nAvg);                                    % uT, the field per average
    c = cos(kp * (Bs(:) + wob));                                    % points x averages
    e = synthRun(Bs, [], tau, 8, 1/(4*tau), 0);
    e.currIter = nAvg;
    r1 = 1 - A * c + sigma * randn(numel(Bs), nAvg);
    r0 = 1 + A * c + sigma * randn(numel(Bs), nAvg);
    e.signal = 0.05 * ones(4, numel(Bs), nAvg);
    e.signal(1, :, :) = 0.05 * reshape(r1, 1, [], nAvg);
    e.signal(3, :, :) = 0.05 * reshape(r0, 1, [], nAvg);
    e.sterr = zeros(size(e.signal)); e.sterr([1 3], :, :) = 0.05 * sigma;
    o = virtualAcAnalysis(struct('exp', e, 'quiet', true));
    f3 = o.fit(3);
    ok = check(ok, 'kappa from data', abs(f3.kappa - kp) < 3 * f3.kappaErr && f3.kappaErr < 0.02 * kp, ...
        sprintf('%.3f +- %.3f rad/uT, true %.3f', f3.kappa, f3.kappaErr, kp));
    ok = check(ok, 'even in B', abs(f3.b) < 0.1 * abs(f3.a), sprintf('b/a = %.3f', f3.b / f3.a));
    dB = o.sens.obs(3).dB;                  % signed as theta0's shift: an extra b reads as -b
    err = rms(dB + (wob - mean(wob)));
    ok = check(ok, 'field per average', err < 0.3 * std(wob) && abs(o.sens.obs(3).dBrms / std(wob) - 1) < 0.1, ...
        sprintf('dB rms %.4f uT, true %.4f; error %.4f uT rms', o.sens.obs(3).dBrms, std(wob), err));

    % 6b. A fringe slower than predicted (kappa 0.8 x radPerUT, as XY8-8 on 8 Dec, S15): with the
    %     fitted kappa the field per average comes back in uT; with the predicted one it does not
    c = cos(0.8 * kp * (Bs(:) + wob));
    e.signal(1, :, :) = 0.05 * reshape(1 - A * c + sigma * randn(numel(Bs), nAvg), 1, [], nAvg);
    e.signal(3, :, :) = 0.05 * reshape(1 + A * c + sigma * randn(numel(Bs), nAvg), 1, [], nAvg);
    o = virtualAcAnalysis(struct('exp', e, 'quiet', true));
    s = o.fit(3).sens;
    err = rms(s.dB + (wob - mean(wob)));
    ok = check(ok, 'eta with fitted kappa', abs(o.fit(3).ratio - 0.8) < 0.02 && err < 0.3 * std(wob) ...
        && abs(s.dBrms / std(wob) - 1) < 0.1 && abs(o.sens.obs(3).dBrms / std(wob) - 1) > 0.1, ...
        sprintf('kappa %.3f of radPerUT; dB rms %.4f uT fitted, %.4f predicted, true %.4f', ...
        o.fit(3).ratio, s.dBrms, o.sens.obs(3).dBrms, std(wob)));

    % 7. The null control in the analysis: a flat trace reads as no amplitude
    e0 = synthRun(Bs, [], tau, 8, 1/(4*tau), 0);
    e0.acPhase = 90;
    e0.currIter = 20;
    e0.signal = 0.05 * (1 + sigma * randn(4, numel(Bs), 20)); e0.signal([2 4], :, :) = 0.05;
    e0.sterr = zeros(size(e0.signal));
    o0 = virtualAcAnalysis(struct('exp', e0, 'quiet', true));
    ok = check(ok, 'null analysis', o0.isNull && ~isfield(o0, 'sens') && o0.null(3).amp < 4 * o0.null(3).ampErr, ...
        sprintf('amplitude %.1e +- %.1e', o0.null(3).amp, o0.null(3).ampErr));

    fprintf('testVirtualAc: %s\n', string(ok));
end

%% The two-level simulation: populations of ms = 0 after the sequence
function P = ramsey(D, tau, theta)
    psi = rot(0, pi/2) * [1; 0];
    psi = zrot(2*pi*D*tau) * psi;
    psi = rot(theta, pi/2) * psi;
    P = abs(psi(1))^2;
end

function P = echo(N, ph, tau, B, f, phi, D0, half, how)
    % pi/2 (X), N pi pulses about X/Y at (2k-1)*tau, the last pi/2 at 2N*tau (+ half: |0>)
    % 'real': the field turns the spins between the pulses (integrated numerically);
    % 'virtual': no field, the pulses written with alpha - Phi_k (AWGExpEchoVirtualAC)
    ax = axes(ph, N);
    t = [0, (2*(1:N) - 1) * tau, 2*N*tau];
    psi = rot(0, pi/2) * [1; 0];
    if strcmp(how, 'real')
        g = AWGExpEchoVirtualAC.GAMMA;
        Phi = arrayfun(@(s) integral(@(x) 2*pi*g*B*cos(2*pi*f*x + phi), 0, s, 'AbsTol', 1e-13, 'RelTol', 1e-12), t);
        for k = 1:N
            psi = rot(ax(k), pi) * zrot(Phi(k+1) - Phi(k) + 2*pi*D0*(t(k+1) - t(k))) * psi;
        end
        psi = rot(half, pi/2) * zrot(Phi(end) - Phi(end-1) + 2*pi*D0*(t(end) - t(end-1))) * psi;
    else
        [PhiPi, PhiLast] = AWGExpEchoVirtualAC.virtualPhases(tau, N, B, f, phi);
        for k = 1:N
            psi = rot(ax(k) - PhiPi(k), pi) * zrot(2*pi*D0*(t(k+1) - t(k))) * psi;
        end
        psi = rot(half - PhiLast, pi/2) * zrot(2*pi*D0*(t(end) - t(end-1))) * psi;
    end
    P = abs(psi(1))^2;
end

function P = echoFinite(N, ph, tau, B, f, phi, D0, tp, h, how)
    % As echo, with square pulses of tp (pi) and h (pi/2): the first pi/2 ends at 0, pi pulse
    % k is centred on (2k-1)*tau, the last pi/2 starts at 2N*tau. 'real': the field acts
    % throughout (during a pulse, its value at the pulse's centre: it hardly moves in 37 ns);
    % 'virtual': no field, the pulses shifted as AWGExpEchoVirtualAC writes them
    g = AWGExpEchoVirtualAC.GAMMA;
    ax = axes(ph, N);
    last = 0;
    if strcmp(how, 'virtual')
        [PhiPi, last] = AWGExpEchoVirtualAC.virtualPhases(tau, N, B, f, phi);
        ax = ax - PhiPi;
        last = -last;
        B = 0;
    end
    D = @(x) D0 + g*B*cos(2*pi*f*x + phi);
    Phi = @(a, b) 2*pi*D0*(b - a) + (g*B/f) * (sin(2*pi*f*b + phi) - sin(2*pi*f*a + phi));
    psi = pulse(0, pi/2, h, D(-h/2)) * [1; 0];
    tEnd = 0;
    for k = 1:N
        tc = (2*k - 1) * tau;
        psi = pulse(ax(k), pi, tp, D(tc)) * zrot(Phi(tEnd, tc - tp/2)) * psi;
        tEnd = tc + tp/2;
    end
    psi = pulse(last, pi/2, h, D(2*N*tau + h/2)) * zrot(Phi(tEnd, 2*N*tau)) * psi;
    P = abs(psi(1))^2;
end

function ax = axes(ph, N)
    ph = repmat(ph, 1, ceil(N / numel(ph)));
    ax = (ph(1:N) == 'Y') * pi/2;
end

function U = rot(alpha, theta)
    % about the axis at alpha in the xy plane, by theta
    U = cos(theta/2) * eye(2) - 1i * sin(theta/2) * [0, exp(-1i*alpha); exp(1i*alpha), 0];
end

function U = zrot(a)
    U = diag([exp(-1i*a/2), exp(1i*a/2)]);
end

function U = pulse(alpha, theta, len, D)
    % a square pulse of area theta about alpha, lasting len (us), on a line detuned by D (MHz)
    H = 0.5 * (theta/len * [0, exp(-1i*alpha); exp(1i*alpha), 0] + 2*pi*D * [1, 0; 0, -1]);
    U = expm(-1i * H * len);
end

%% A synthetic run for virtualAcAnalysis: S (ms = 0 population per amplitude) as |1>, one average
function e = synthRun(Bs, S, tau, N, f, phi)
    e = struct('acAmplitudes', Bs, 'tau', tau, 'cycles', N, 'acFrequency', f * 1e3, ...
               'acPhase', rad2deg(phi), 'repeats', 1000, 'repeatUs', 2 * (2*N*tau + 12), 'currIter', 1);
    if isempty(S); return; end
    e.signal = 0.05 * ones(4, numel(Bs), 1);
    e.signal(1, :, 1) = 0.05 * (1 + 0.1 * S);
    e.signal(3, :, 1) = 0.05 * (1 + 0.1 * (1 - S));
    e.sterr = zeros(size(e.signal));
end

function ok = check(ok, name, pass, detail)
    tags = {'FAIL', 'PASS'};
    fprintf('%s  %-18s %s\n', tags{1 + pass}, name, detail);
    ok = ok && pass;
end
