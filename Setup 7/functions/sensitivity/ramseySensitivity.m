function out = ramseySensitivity(args)
%RAMSEYSENSITIVITY DC magnetic sensitivity from AWGExpRamseyPhase runs (notes/sensitivity.md).
%
%   o  = ramseySensitivity(struct('exp', e))              % a phase sweep: slope, noise and eta
%   o2 = ramseySensitivity(struct('exp', p, 'slope', o))  % a parked run: its noise, o's slope
%   ... struct(..., 'quiet', true)                        % no printout, and no figure
%   ... struct(..., 'plot', false)                        % no figure (default: ~quiet)
%   ... struct(..., 'radPerUT', k)                        % theta per uT, in place of
%                                                         % 2*pi*gamma*tauEff (virtualAcAnalysis)
% On a sweep the figure shows the fits: the mean fringe with m + A cos(theta - theta0), then
% theta0 (as dB) and A, m of each average, for |0> - |1> (out.obs(end)).
%
% exp is the experiment object, or a struct with its fields signal, sterr, currIter, repeats,
% tau, halfPiTime, phases, repeatUs (walkStats optional). A parked run must have the sweep's
% tau and halfPiTime.
%
% PER OBSERVABLE (|1>, and with doubleMeasurement |0> and |0> - |1>), in out.obs:
%   S(theta) = m + A cos(theta - theta0), a linear least-squares fit to the mean over
%   averages. S is dimensionless (signal window / reference window). A (per rad) is the
%   largest slope dS/dtheta, at theta0 +- 90 deg (parkAt). A field B along the NV axis
%   shifts theta0 by 2*pi*gamma*B*tauEff, tauEff = tau + 4*halfPiTime/pi (square pi/2
%   pulses; a two-level simulation agrees to 1e-5), so dSdB = 2*pi*gamma*tauEff*A (per uT).
%   Noise of ONE average at ONE point (its `repeats` repeats), in S:
%     sigmaWithin  from the repeat-to-repeat scatter inside each average (white noise)
%     sigmaAcross  from the scatter of the averages at each point (drift included), RMS
%                  over the points. On a sweep it mixes phases of every slope: not used for eta
%
% ETA ON A SWEEP (no 'slope'): the fit is repeated on each average alone, giving theta0, m
% and A per average. Each average's theta0 is one reading of the line against the MW:
%     dB           theta0 per average minus the mean fit's, in uT (signed as the phase shift;
%                  which way the line moved is not calibrated)
%     dBrms        its spread: the field scatter of one average (all N phases)
%     mRms, ARel   spread of m per average (S) and of A per average / A: the light
%   eta = dBrms * sqrt(t), t the time of one average (all N points):
%     etaSeq       t = N * repeats * repeatUs: the pulse sequence. The headline.
%     etaSeqWhite  the theta0 scatter sigmaWithin alone would give, the same t: the floor
%     etaWall      t = the last average's wall clock (walk overhead too)
%     etaThesis    the floor's theta0 scatter, t = N * repeats * tau * halves: the thesis's
%                  t_m ~ tau, for comparison only (it ignores initialisation and readout)
%   dBVsN: [k, rms of dB averaged over k averages, dBrms/sqrt(k)], in uT.
%   For white noise in the light a uniform sweep's eta is sqrt(2) above a parked run's
%   (half its points sit off the steepest slope); for a wander of the line it is the same.
%
% ETA ON A PARKED RUN ('slope' given): eta = sigma * sqrt(t) / |dSdB|, t per point:
%     etaSeq       sigmaAcross, t = repeats * repeatUs.   etaSeqWhite  sigmaWithin, same t
%     etaWall      sigmaAcross, t = wall clock / points.  etaThesis    sigmaWithin, t = repeats*tau*halves
%   sigmaVsN: [k, sigma of means of k averages, sigma1/sqrt(k)], in S.
%   Where the measured column stops following the white one, drift takes over.
%
% sigmaWithin assumes the photodiode reduction (walkReduce puts all the noise in the signal
% row and makes the reference row constant); for |0> - |1> it adds the halves' errors as if
% independent. sigmaAcross and dB assume neither.

    if ~isfield(args, 'quiet'); args.quiet = false; end
    if ~isfield(args, 'plot'); args.plot = ~args.quiet; end
    e = args.exp;
    gamma = 0.028025;                   % MHz/uT: the NV electron spin, g = 2.0028
    nAvg = e.currIter;
    theta = deg2rad(e.phases(:));
    N = numel(theta);
    sig = e.signal(:, :, 1:nAvg);
    ste = e.sterr(:, :, 1:nAvg);
    tauEff = e.tau + 4 * e.halfPiTime / pi;
    radPerUT = 2 * pi * gamma * tauEff;
    if isfield(args, 'radPerUT') && ~isempty(args.radPerUT); radPerUT = args.radPerUT; end
    tSeq = e.repeats * e.repeatUs * 1e-6;                   % s, per average and point
    tWall = NaN;
    if isfield(e, 'walkStats') || isprop(e, 'walkStats')
        ws = e.walkStats;
        if isfield(ws, 'seconds') && ws.seconds > 0; tWall = ws.seconds / N; end
    end

    ratio = @(row) reshape(sig(row, :, :) ./ sig(row + 1, :, :), N, nAvg);
    err   = @(row) reshape(ste(row, :, :) ./ sig(row + 1, :, :), N, nAvg);
    obs = struct('name', '|1>', 'R', ratio(1), 'E', err(1), 'halves', 1);
    if size(sig, 1) >= 4
        obs(2) = struct('name', '|0>', 'R', ratio(3), 'E', err(3), 'halves', 1);
        obs(3) = struct('name', '|0> - |1>', 'R', obs(2).R - obs(1).R, ...
                        'E', sqrt(obs(1).E.^2 + obs(2).E.^2), 'halves', 2);
    end

    haveSlope = isfield(args, 'slope') && ~isempty(args.slope);
    if haveSlope
        assert(abs(args.slope.tauEff - tauEff) < 1e-9, ['ramseySensitivity: the slope is from ' ...
            'tauEff = %.4f us, this run has %.4f us'], args.slope.tauEff, tauEff);
    else
        assert(N >= 4, ['ramseySensitivity: %d phases cannot give a slope; pass the sweep''s ' ...
            'result as ''slope'''], N);
    end

    X = [ones(N, 1), cos(theta), sin(theta)];
    for k = 1:numel(obs)
        R = obs(k).R;
        y = mean(R, 2);
        o = struct('name', obs(k).name, 'phases', e.phases(:)', 'y', y', ...
                   'yErr', std(R, 0, 2)' / sqrt(nAvg), 'm', NaN, ...
                   'A', NaN, 'Aerr', NaN, 'theta0', NaN, 'r2', NaN, 'parkAt', [NaN NaN]);
        o.sigmaWithin = sqrt(mean(obs(k).E(:).^2));
        o.sigmaAcross = NaN;
        if nAvg >= 2; o.sigmaAcross = sqrt(mean(var(R, 0, 2))); end
        if haveSlope
            o.dSdB = args.slope.obs(strcmp({args.slope.obs.name}, o.name)).dSdB;
            o.etaSeq      = o.sigmaAcross * sqrt(tSeq) / o.dSdB;
            o.etaSeqWhite = o.sigmaWithin * sqrt(tSeq) / o.dSdB;
            o.etaWall     = o.sigmaAcross * sqrt(tWall) / o.dSdB;
            o.etaThesis   = o.sigmaWithin * sqrt(e.repeats * e.tau * obs(k).halves * 1e-6) / o.dSdB;
            o.sigmaVsN = groupSpread(R, o.sigmaAcross);
        else
            c = X \ y;
            res = y - X * c;
            o.m = c(1);
            o.A = hypot(c(2), c(3));
            C = sum(res.^2) / max(N - 3, 1) * inv(X' * X); %#ok<MINV>
            o.Aerr = sqrt(c(2:3)' * C(2:3, 2:3) * c(2:3)) / o.A;
            th0 = atan2(c(3), c(2));
            o.theta0 = mod(rad2deg(th0), 360);
            o.r2 = 1 - sum(res.^2) / sum((y - mean(y)).^2);
            o.parkAt = mod(o.theta0 + [90, -90], 360);
            o.dSdB = radPerUT * o.A;

            % the same fit on each average alone: the line (theta0) and the light (m, A)
            ck = X \ R;                                         % 3 x nAvg
            dTh = angle(exp(1i * (atan2(ck(3, :), ck(2, :)) - th0)));
            o.dB    = dTh / radPerUT;
            o.mPerAvg = ck(1, :);
            o.APerAvg = hypot(ck(2, :), ck(3, :));
            o.dBrms = NaN; o.mRms = NaN; o.ARel = NaN;
            if nAvg >= 2
                o.dBrms = std(o.dB);
                o.mRms  = std(o.mPerAvg);
                o.ARel  = std(o.APerAvg) / o.A;
            end
            % the theta0 scatter white noise alone would give: sigmaWithin through the fit
            g = [0, -sin(th0), cos(th0)] / o.A;                 % d theta0 / d c
            thWhite = o.sigmaWithin * sqrt(g * inv(X' * X) * g'); %#ok<MINV>
            tAvg = N * tSeq;
            o.etaSeq      = o.dBrms * sqrt(tAvg);
            o.etaSeqWhite = thWhite / radPerUT * sqrt(tAvg);
            o.etaWall     = o.dBrms * sqrt(N * tWall);
            o.etaThesis   = thWhite / radPerUT * sqrt(N * e.repeats * e.tau * obs(k).halves * 1e-6);
            o.dBVsN = groupSpread(o.dB, o.dBrms);
        end
        out.obs(k) = o; %#ok<AGROW>
    end
    out.tau = e.tau;
    out.tauEff = tauEff;
    out.repeats = e.repeats;
    out.averages = nAvg;
    out.repeatUs = e.repeatUs;
    out.tWall = tWall;
    out.mode = 'sweep';
    if haveSlope; out.mode = 'parked'; end
    [~, best] = min([out.obs.etaSeq]);
    out.best = out.obs(best).name;

    if args.plot && ~haveSlope; plotSweep(out); end
    if args.quiet; return; end
    fprintf('\nRamsey sensitivity (%s): tau %.3f us (tauEff %.3f), %d phases, %d averages x %d repeats, repeat %.2f us\n', ...
        out.mode, e.tau, tauEff, N, nAvg, e.repeats, e.repeatUs);
    if haveSlope
        fprintf('A per rad, dS/dB per uT, eta in uT/sqrt(Hz); sigma per average and point (S)\n');
        fmt = '%-10s %9s %9s %10s %10s %8s %8s %8s %8s\n';
        fprintf(fmt, 'observable', 'dS/dB', '', 'sig within', 'sig across', ...
            'eta seq', 'white', 'wall', 'thesis');
        for k = 1:numel(out.obs)
            o = out.obs(k);
            fprintf('%-10s %9.2e %9s %10.2e %10.2e %8.3g %8.3g %8.3g %8.3g\n', ...
                o.name, o.dSdB, '', o.sigmaWithin, o.sigmaAcross, o.etaSeq, o.etaSeqWhite, ...
                o.etaWall, o.etaThesis);
        end
    else
        fprintf(['A per rad, dS/dB per uT, eta in uT/sqrt(Hz); dB rms: the line per average (uT); ' ...
                 'm rms, A rel: the light per average\n']);
        fmt = '%-10s %9s %9s %6s %8s %9s %7s %8s %8s %8s %8s\n';
        fprintf(fmt, 'observable', 'A', 'dS/dB', 'R^2', 'dB rms', 'm rms', 'A rel', ...
            'eta seq', 'white', 'wall', 'thesis');
        for k = 1:numel(out.obs)
            o = out.obs(k);
            fprintf('%-10s %9.2e %9.2e %6.3f %8.3g %9.2e %7.3f %8.3g %8.3g %8.3g %8.3g\n', ...
                o.name, o.A, o.dSdB, o.r2, o.dBrms, o.mRms, o.ARel, o.etaSeq, o.etaSeqWhite, ...
                o.etaWall, o.etaThesis);
        end
        fprintf('Park at phases [%s] deg (largest slope, from |1>)\n', num2str(round(out.obs(1).parkAt, 1)));
    end
end

function plotSweep(out)
    % What the numbers come from, for |0> - |1> (|1> without doubleMeasurement): the mean
    % fringe and its fit, then the per-average fits: theta0 (the line) and m, A (the light)
    o = out.obs(end);
    n = numel(o.dB);
    figure('Name', sprintf('Ramsey sensitivity, tau %.3f us', out.tau));
    tl = tiledlayout(3, 1, 'TileSpacing', 'compact');
    title(tl, sprintf('%s, \\tau = %.3f \\mus, %d averages: \\eta = %.3g \\muT/\\surdHz (white %.3g)', ...
        o.name, out.tau, n, o.etaSeq, o.etaSeqWhite));

    nexttile; hold on; box on
    errorbar(o.phases, o.y, o.yErr, 'o', 'DisplayName', 'mean over averages (\pm s.e.)');
    ph = 0:360;
    plot(ph, o.m + o.A * cosd(ph - o.theta0), '-', 'LineWidth', 1.2, 'DisplayName', ...
        sprintf('m + A cos(\\theta - \\theta_0): A = %.3g, \\theta_0 = %.1f deg, R^2 = %.4f', o.A, o.theta0, o.r2));
    xlim([0 360]); xticks(0:90:360);
    xlabel('phase of the second \pi/2, \theta (deg)');
    ylabel(sprintf('S, %s (normalized)', o.name));
    legend('Location', 'best');

    nexttile; hold on; box on
    plot(1:n, o.dB, 'o-', 'DisplayName', sprintf('\\theta_0 of each average: rms %.2f \\muT', o.dBrms));
    yline(0, ':', 'HandleVisibility', 'off');
    xlabel('average'); ylabel('line shift, dB (\muT)');
    legend('Location', 'best');
    yl = ylim;
    yyaxis right                                    % the same points in degrees of theta0
    ylim(yl * rad2deg(o.dSdB / o.A));
    ylabel('\theta_0 shift (deg)');

    nexttile; hold on; box on
    yyaxis left;  plot(1:n, o.APerAvg / o.A, 'o-'); ylabel('A per average / A (relative)');
    yyaxis right; plot(1:n, o.mPerAvg, 's-');       ylabel('m per average (normalized)');
    xlabel('average');
end

function v = groupSpread(R, sigma1)
    % [k, spread of the means of k consecutive averages, sigma1/sqrt(k)]; R is points x averages
    if isvector(R); R = R(:)'; end
    [N, nAvg] = size(R);
    v = zeros(0, 3);
    for g = 2.^(0:floor(log2(nAvg / 3)))                % at least 3 groups of g averages
        nG = floor(nAvg / g);
        M = reshape(mean(reshape(R(:, 1:nG*g), N, g, nG), 2), N, nG);
        v(end+1, :) = [g, sqrt(mean(var(M, 0, 2))), sigma1 / sqrt(g)]; %#ok<AGROW>
    end
end
