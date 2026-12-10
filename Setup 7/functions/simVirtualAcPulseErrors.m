function T = simVirtualAcPulseErrors(cases)
%SIMVIRTUALACPULSEERRORS What pulse errors do to the echo's virtual-AC fringe (notes/sensitivity.md S15).
% A two-level simulation in the MW's frame (testVirtualAc's convention): square pulses as measured
% on 8 Dec (pi 34.9 ns, pi/2 18.3 ns), tau 24.6187 us, the tuned cosine; the three 14N lines at
% Delta + {-2.16, 0, 2.16} MHz; the Rabi frequency scaled by 1 + eps, eps ~ N(eps0, sEps) (11
% points over +-2.5 sigma). The pulse phases are the class's virtual ones (virtualPhases), so a
% real field would give the same to ~1e-4 (S14). Returns kappa / kappaPred, b/a and the fringe
% amplitude of |0> - |1>, fitted as virtualAcAnalysis does. A few minutes; run after setup7AddPath.
%
%   T = simVirtualAcPulseErrors          % the cases of S15's table
%   T = simVirtualAcPulseErrors(cases)   % cases: rows {cycles, pulsePhase, Delta, eps0, sEps}
%
% S15 (8 Dec): measured XY8-8 0.821 and b/a -0.37, Hahn 1.0003. The model gives XY8-8 0.85-0.98
% with b/a down to -0.13, and Hahn within 1.6 % of 1: the kappa loss, but not the lopsidedness.

    if nargin < 1
        cases = {};
        for D = [0 0.5 1]; for s = [0 0.05 0.1 0.2]
            cases(end+1, :) = {8, 'XYXYYXYX', D, 0, s}; %#ok<AGROW>
        end; end
        for D = [0 1]; for e0 = [-0.15 -0.08 0.08 0.15]
            cases(end+1, :) = {8, 'XYXYYXYX', D, e0, 0.1}; %#ok<AGROW>
        end; end
        for D = [0 0.5 1]; for s = [0 0.05 0.1 0.2]
            cases(end+1, :) = {1, 'Y', D, 0, s}; %#ok<AGROW>
        end; end
    end
    tau = 24.6187; f = 1 / (4 * tau); tp = 0.0349; h = 0.0183;
    n = size(cases, 1);
    [ratio, bOverA, amp] = deal(zeros(n, 1));
    for c = 1:n
        [N, ph, Delta, eps0, sEps] = cases{c, :};
        Bs = (-0.15:0.0075:0.15) * 8 / N;                  % the same phase span as cell 1
        kPred = AWGExpEchoVirtualAC.radPerUT(tau, N, f, 0);
        ax0 = (repmat(ph, 1, ceil(N / numel(ph))) == 'Y') * pi/2; ax0 = ax0(1:N);
        if sEps == 0; ep = 0; w = 1; else
            ep = linspace(-2.5, 2.5, 11) * sEps; w = exp(-ep.^2 / (2 * sEps^2)); w = w / sum(w);
        end
        ep = ep + eps0;
        y = zeros(numel(Bs), 1);
        for ib = 1:numel(Bs)
            [PhiPi, PhiLast] = AWGExpEchoVirtualAC.virtualPhases(tau, N, Bs(ib), f, 0);
            for D0 = Delta + [-2.16 0 2.16]
                for ie = 1:numel(ep)
                    P = @(half) run(N, ax0 - PhiPi, half - PhiLast, tau, tp, h, D0, 1 + ep(ie));
                    y(ib) = y(ib) + w(ie) * (P(pi) - P(0)) / 3;     % |0> - |1>
                end
            end
        end
        [k, a, b] = fitK(Bs(:), y, kPred);
        ratio(c) = k / kPred; bOverA(c) = b / a; amp(c) = hypot(a, b);
    end
    T = table(cell2mat(cases(:, 1)), string(cases(:, 2)), cell2mat(cases(:, 3)), cell2mat(cases(:, 4)), ...
        cell2mat(cases(:, 5)), ratio, bOverA, amp, 'VariableNames', ...
        {'cycles', 'pulsePhase', 'Delta_MHz', 'eps0', 'sEps', 'kappaRatio', 'bOverA', 'amplitude'});
    if nargout == 0; disp(T); end
end

function P = run(N, ax, last, tau, tp, h, D0, scale)
    % first pi/2 (X) ends at 0; pi pulse k centred on (2k-1) tau; the last pi/2 starts at 2N tau
    psi = pulse(0, scale * pi/2, h, D0) * [1; 0];
    tEnd = 0;
    for k = 1:N
        tc = (2*k - 1) * tau;
        psi = pulse(ax(k), scale * pi, tp, D0) * zrot(2*pi*D0 * (tc - tp/2 - tEnd)) * psi;
        tEnd = tc + tp/2;
    end
    psi = pulse(last, scale * pi/2, h, D0) * zrot(2*pi*D0 * (2*N*tau - tEnd)) * psi;
    P = abs(psi(1))^2;
end

function U = zrot(a); U = diag([exp(-1i*a/2), exp(1i*a/2)]); end

function U = pulse(alpha, theta, len, D)
    % a square pulse of area theta about the axis at alpha, lasting len (us), on a line detuned by D (MHz)
    H = 0.5 * (theta/len * [0, exp(-1i*alpha); exp(1i*alpha), 0] + 2*pi*D * [1, 0; 0, -1]);
    U = expm(-1i * H * len);
end

function [k, a, b] = fitK(B, y, kScale)
    % m + a cos(kB) + b sin(kB), k free: a grid, then fminbnd (as virtualAcAnalysis)
    X = @(k) [ones(size(B)), cos(k*B), sin(k*B)];
    rss = @(k) sum((y - X(k) * (X(k) \ y)).^2);
    grid = 0.3 * kScale : 0.1 / max(abs(B)) : 1.5 * kScale;
    [~, i] = min(arrayfun(rss, grid));
    k = fminbnd(rss, grid(max(i-1, 1)), grid(min(i+1, end)));
    c = X(k) \ y; a = c(2); b = c(3);
end
