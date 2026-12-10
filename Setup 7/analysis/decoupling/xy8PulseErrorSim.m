% xy8PulseErrorSim  XY-N (or CPMG) with finite rectangular pulses on detuned 14N lines, Bloch vectors, no bath.
% F = xy8PulseErrorSim(tau, lines, Om, h, tp, phases, nS, omSpread, seed): tau, h, tp in us; lines, Om in MHz;
% Lorentzian HWHM 0.2 MHz per line (T2* 0.8 us), Rabi spread omSpread. F = 1 for ideal pulses. notes/decoupling.md D4.
function F = xy8PulseErrorSim(tau, lines, Om, h, tp, phases, nS, omSpread, seed)
% XY-N with finite pulses on detuned lines. Returns the coherence (|0>-|1> normalised to 1 if ideal).
% tau, h, tp in us; lines, Om in MHz; ensemble: Lorentzian HWHM 0.2 MHz per line, Rabi spread omSpread.
rng(seed); F = zeros(size(tau));
for s = 1:nS
    L = lines(randi(numel(lines))); D = L + 0.2*tan(pi*(rand-0.5)); D = max(min(D, L+3), L-3);
    O = Om*(1 + omSpread*randn);
    v0 = rot([0 0 1]', O, 0, D, h);                       % pi/2 about X
    for i = 1:numel(tau)
        v = free(v0, D, tau(i) - h/2 - tp/2);             % h/2: the pulse's centre convention is loose here
        for k = 1:numel(phases)
            ph = (phases(k) == 'Y') * pi/2;
            v = rot(v, O, ph, D, tp);
            if k < numel(phases), v = free(v, D, 2*tau(i) - tp); end
        end
        v = free(v, D, tau(i) - tp/2 - h/2);
        a = rot(v, O, 0, D, h); b = rot(v, O, pi, D, h);  % last and lastRef
        F(i) = F(i) + (b(3) - a(3))/2;                     % P0(ref) - P0(last) over the ideal 1
    end
end
F = F/nS;
end
function v = free(v, D, t)
    th = 2*pi*D*t; v = [cos(th) -sin(th) 0; sin(th) cos(th) 0; 0 0 1]*v;
end
function v = rot(v, O, ph, D, t)
    W = 2*pi*[O*cos(ph); O*sin(ph); D]; w = norm(W); n = W/w; th = w*t;
    K = [0 -n(3) n(2); n(3) 0 -n(1); -n(2) n(1) 0];
    v = (eye(3) + sin(th)*K + (1-cos(th))*K*K)*v;
end
