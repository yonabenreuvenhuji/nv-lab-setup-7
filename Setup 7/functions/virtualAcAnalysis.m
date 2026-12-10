function out = virtualAcAnalysis(args)
%VIRTUALACANALYSIS An AWGExpEchoVirtualAC run: the conversion kappa it shows (the check), and
% the AC sensitivity (notes/sensitivity.md S13).
%
%   o = virtualAcAnalysis(struct('exp', e))       % e: the experiment object, or a struct of its
%                                                 % fields (a saved run's myStruct entry)
%   ... struct(..., 'quiet', true)                % no printout, no figure
%   ... struct(..., 'plot', false)                % no figure (default: ~quiet)
% exp needs signal, sterr, currIter, repeats, repeatUs, acAmplitudes, tau, cycles, acPhase,
% acFrequency (walkStats optional).
%
% KAPPA, per observable (|1>, |0>, |0> - |1>; out.fit): the mean over averages is fitted with
%   S(B) = m + a cos(kappa B) + b sin(kappa B), kappa free (a grid, then fminbnd; the error
%   from the linearised fit). kappaPred is the class's radPerUT: 4*gamma*T for the tuned
%   cosine, T = 2*cycles*tau. kappa/kappaPred must be 1 within its error, and the trace even
%   in B (|b| << |a|) for the tuned cosine.
% NULL CONTROL (kappaPred below 5% of the tuned cosine's, e.g. acPhase = 90): the trace must be
%   flat. out.null per observable: the amplitude at the tuned kappa, hypot(a, b), and its error.
% ETA (not for the null control; out.sens): ramseySensitivity on theta = kappaPred*B with
%   radPerUT = kappaPred, and tau = T for its thesis column. Each average's theta0 is one reading
%   of the virtual field; dB per average, dBrms and eta (uT/sqrt(Hz)) mean what they mean there.
% ETA WITH THE FITTED KAPPA (out.fit(k).sens, ramseySensitivity's obs for observable k): the same
%   on theta = kappa_k*B with radPerUT = kappa_k, kappa_k that observable's fit. When the fit gives
%   less than kappaPred (XY8-8: 0.82, notes/sensitivity.md S15) a real field sees the measured
%   kappa, and each average's fringe is fitted with the period it has: this is the honest eta.

    if ~isfield(args, 'quiet'); args.quiet = false; end
    if ~isfield(args, 'plot'); args.plot = ~args.quiet; end
    e = args.exp;
    gamma = AWGExpEchoVirtualAC.GAMMA;
    B = e.acAmplitudes(:);
    nAvg = e.currIter;
    T = 2 * e.cycles * e.tau;
    if isempty(e.acFrequency); fMHz = 1 / (4 * e.tau); else; fMHz = e.acFrequency / 1e3; end
    out = struct('kappaPred', AWGExpEchoVirtualAC.radPerUT(e.tau, e.cycles, fMHz, deg2rad(e.acPhase)), ...
                 'kappaTuned', 4 * gamma * T, 'T', T, 'fKHz', fMHz * 1e3, 'B', B', 'averages', nAvg);
    out.isNull = out.kappaPred < 0.05 * out.kappaTuned;

    sig = e.signal(:, :, 1:nAvg);
    R = squeeze(mean(sig(1:2:end, :, :) ./ sig(2:2:end, :, :), 3));   % halves x points
    R = reshape(R, [], numel(B));
    names = {'|1>', '|0>'};
    Y = R;
    if size(R, 1) == 2; Y(3, :) = R(2, :) - R(1, :); names{3} = '|0> - |1>'; end
    for k = 1:size(Y, 1)
        [amp, ampErr] = ampAt(B, Y(k, :)', out.kappaTuned);
        out.null(k) = struct('name', names{k}, 'amp', amp, 'ampErr', ampErr); %#ok<AGROW>
        if out.isNull; continue; end                    % no kappa to fit on a flat trace
        f = fitKappa(B, Y(k, :)', out.kappaTuned);
        f.name = names{k};
        f.ratio = f.kappa / out.kappaPred;
        out.fit(k) = f; %#ok<AGROW>
    end

    if ~out.isNull
        es = struct('signal', e.signal, 'sterr', e.sterr, 'currIter', nAvg, 'repeats', e.repeats, ...
                    'repeatUs', e.repeatUs, 'phases', rad2deg(out.kappaPred * B'), 'tau', T, 'halfPiTime', 0);
        if isfield(e, 'walkStats') || isprop(e, 'walkStats'); es.walkStats = e.walkStats; end
        out.sens = ramseySensitivity(struct('exp', es, 'radPerUT', out.kappaPred, 'quiet', true, 'plot', false));
        for k = 1:numel(out.fit)
            es.phases = rad2deg(out.fit(k).kappa * B');
            s = ramseySensitivity(struct('exp', es, 'radPerUT', out.fit(k).kappa, 'quiet', true, 'plot', false));
            out.fit(k).sens = s.obs(k);
        end
    end

    if args.plot; plotRun(out, Y); end
    if args.quiet; return; end
    fprintf('\nEcho, virtual AC: T = %.1f us, f = %.3f kHz, %d amplitudes, %d averages x %d repeats\n', ...
        T, out.fKHz, numel(B), nAvg, e.repeats);
    fprintf('kappa predicted %.3f rad/uT (the tuned cosine''s %.3f)\n', out.kappaPred, out.kappaTuned);
    if out.isNull
        fprintf('NULL CONTROL: the trace must be flat. Amplitude at the tuned kappa:\n');
        for k = 1:numel(out.null)
            fprintf('  %-10s %9.2e +- %8.2e\n', out.null(k).name, out.null(k).amp, out.null(k).ampErr);
        end
        return
    end
    fprintf('%-10s %16s %8s %10s %8s | %-28s | %s\n', 'observable', 'kappa (rad/uT)', 'fit/pred', ...
        'amplitude', 'b/a', 'kappa predicted', 'kappa fitted');
    fprintf('%57s | %9s %9s %8s | %9s %9s %8s\n', '', 'dB rms nT', 'eta', 'white', 'dB rms nT', 'eta', 'white');
    for k = 1:numel(out.fit)
        f = out.fit(k); o = out.sens.obs(k); s = f.sens;
        fprintf('%-10s %8.3f +- %5.3f %8.4f %10.2e %8.3f | %9.3f %9.3g %8.3g | %9.3f %9.3g %8.3g\n', f.name, ...
            f.kappa, f.kappaErr, f.ratio, f.amp, f.b / f.a, o.dBrms * 1e3, o.etaSeq * 1e3, o.etaSeqWhite * 1e3, ...
            s.dBrms * 1e3, s.etaSeq * 1e3, s.etaSeqWhite * 1e3);
    end
    fprintf('eta in nT/sqrt(Hz). With the fitted kappa: what a real field would see (S15).\n');
end

function f = fitKappa(B, y, kScale)
    % m + a cos(kB) + b sin(kB), k free: the best of a grid (steps of 0.1 rad at the largest
    % |B|), then fminbnd around it
    rss = @(k) sum((y - basis(B, k) * (basis(B, k) \ y)).^2);
    dk = 0.1 / max(abs(B));
    grid = 0.05 * kScale : dk : 3 * kScale;
    [~, i] = min(arrayfun(rss, grid));
    k = fminbnd(rss, grid(max(i - 1, 1)), grid(min(i + 1, end)), optimset('TolX', 1e-9 * kScale));
    c = basis(B, k) \ y;
    res = y - basis(B, k) * c;
    J = [basis(B, k), B .* (-c(2) * sin(k * B) + c(3) * cos(k * B))];
    C = sum(res.^2) / max(numel(y) - 4, 1) * inv(J' * J); %#ok<MINV>
    f = struct('name', '', 'kappa', k, 'kappaErr', sqrt(C(4, 4)), 'm', c(1), 'a', c(2), 'b', c(3), ...
               'amp', hypot(c(2), c(3)), 'ratio', NaN);
end

function [amp, ampErr] = ampAt(B, y, k)
    % The fringe's amplitude at a fixed kappa, and its error (linear fit)
    X = basis(B, k);
    c = X \ y;
    C = sum((y - X * c).^2) / max(numel(y) - 3, 1) * inv(X' * X); %#ok<MINV>
    amp = hypot(c(2), c(3));
    g = c(2:3)' / max(amp, eps);
    ampErr = sqrt(g * C(2:3, 2:3) * g');
end

function X = basis(B, k)
    X = [ones(size(B)), cos(k * B), sin(k * B)];
end

function plotRun(out, Y)
    % The mean trace of |0> - |1> (or |1>) against B with its fit, and the field read per average
    k = size(Y, 1);
    name = out.null(k).name;
    figure('Name', sprintf('Echo virtual AC, T %.1f us', out.T));
    tl = tiledlayout(1 + ~out.isNull, 1, 'TileSpacing', 'compact');
    title(tl, sprintf('Echo, virtual AC: T = %.1f \\mus, f = %.3f kHz, %d averages', out.T, out.fKHz, out.averages));
    nexttile; hold on; box on
    plot(out.B, Y(k, :), 'o', 'DisplayName', [name ', mean over averages']);
    xlabel('virtual AC amplitude B  (\muT)'); ylabel(sprintf('%s  (normalized)', name));
    if out.isNull
        title(sprintf('null control: amplitude %.2g \\pm %.2g at the tuned \\kappa', out.null(k).amp, out.null(k).ampErr));
        return
    end
    f = out.fit(k);
    Bf = linspace(min(out.B), max(out.B), 1000);
    plot(Bf, f.m + f.a * cos(f.kappa * Bf) + f.b * sin(f.kappa * Bf), '-', 'LineWidth', 1.2, 'DisplayName', ...
        sprintf('fit: \\kappa = %.2f \\pm %.2f rad/\\muT (predicted %.2f)', f.kappa, f.kappaErr, out.kappaPred));
    legend('Location', 'best');
    o = out.sens.obs(k); s = f.sens;
    nexttile; hold on; box on
    plot(1:numel(o.dB), o.dB * 1e3, 'o-', 'DisplayName', '\kappa predicted');
    plot(1:numel(s.dB), s.dB * 1e3, 's-', 'DisplayName', '\kappa fitted');
    yline(0, ':', 'HandleVisibility', 'off');
    legend('Location', 'best');
    xlabel('average'); ylabel('field read per average, dB  (nT)');
    title(sprintf(['\\eta (nT/\\surdHz), \\kappa predicted: %.3g (white %.3g);  \\kappa fitted: %.3g (white %.3g)'], ...
        o.etaSeq * 1e3, o.etaSeqWhite * 1e3, s.etaSeq * 1e3, s.etaSeqWhite * 1e3));
end
