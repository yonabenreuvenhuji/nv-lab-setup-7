function out = ramseySensitivity(args)
%RAMSEYSENSITIVITY DC magnetic sensitivity from AWGExpRamseyPhase runs (notes/sensitivity.md).
%
%   o  = ramseySensitivity(struct('exp', e))              % a phase sweep: slope and noise
%   o2 = ramseySensitivity(struct('exp', p, 'slope', o))  % a parked run: its noise, o's slope
%   ... struct(..., 'quiet', true)                        % no printout
%
% exp is the experiment object, or a struct with its fields signal, sterr, currIter, repeats,
% tau, halfPiTime, phases, repeatUs (walkStats optional). A parked run must have the sweep's
% tau and halfPiTime.
%
% PER OBSERVABLE (|1>, and with doubleMeasurement |0> and |0> - |1>), in out.obs:
%   S(theta) = m + A cos(theta - theta0), a linear least-squares fit to the mean over
%   averages. A (per rad) is the largest slope dS/dtheta, at theta0 +- 90 deg (parkAt). A
%   field B along the NV axis shifts theta by 2*pi*gamma*B*tauEff, tauEff = tau +
%   4*halfPiTime/pi (square pi/2 pulses; a two-level simulation agrees to 1e-5), so
%   dSdB = 2*pi*gamma*tauEff*A (per uT).
%   Noise of ONE average at ONE point (its `repeats` repeats):
%     sigmaWithin  from the repeat-to-repeat scatter inside each average (white noise)
%     sigmaAcross  from the scatter of the averages at each point (drift included)
%   eta = sigma * sqrt(t) / |dSdB| (uT/sqrt(Hz)), t the time one average spends on one point:
%     etaSeq       sigmaAcross, t = repeats * repeatUs: the pulse sequence. The headline.
%     etaSeqWhite  sigmaWithin, the same t: the white-noise floor
%     etaWall      sigmaAcross, t = the last average's wall clock / points (walk overhead too)
%     etaThesis    sigmaWithin, t = repeats * tau * halves: the thesis's t_m ~ tau, for
%                  comparison only (it ignores initialisation and readout)
%   sigmaVsN: [k, sigma of means of k averages, sigma1/sqrt(k)]; where the second column
%   stops following the third, drift takes over. Worth reading on a parked run.
%
% sigmaWithin assumes the photodiode reduction (walkReduce puts all the noise in the signal
% row and makes the reference row constant); for |0> - |1> it adds the halves' errors as if
% independent. sigmaAcross assumes neither.

    if ~isfield(args, 'quiet'); args.quiet = false; end
    e = args.exp;
    gamma = 0.028025;                   % MHz/uT: the NV electron spin, g = 2.0028
    nAvg = e.currIter;
    theta = deg2rad(e.phases(:));
    N = numel(theta);
    sig = e.signal(:, :, 1:nAvg);
    ste = e.sterr(:, :, 1:nAvg);
    tauEff = e.tau + 4 * e.halfPiTime / pi;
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
                   'A', NaN, 'Aerr', NaN, 'theta0', NaN, 'r2', NaN, 'parkAt', [NaN NaN]);
        if haveSlope
            o.dSdB = args.slope.obs(strcmp({args.slope.obs.name}, o.name)).dSdB;
        else
            c = X \ y;
            res = y - X * c;
            o.A = hypot(c(2), c(3));
            C = sum(res.^2) / max(N - 3, 1) * inv(X' * X); %#ok<MINV>
            o.Aerr = sqrt(c(2:3)' * C(2:3, 2:3) * c(2:3)) / o.A;
            o.theta0 = mod(atan2d(c(3), c(2)), 360);
            o.r2 = 1 - sum(res.^2) / sum((y - mean(y)).^2);
            o.parkAt = mod(o.theta0 + [90, -90], 360);
            o.dSdB = 2 * pi * gamma * tauEff * o.A;
        end
        o.sigmaWithin = sqrt(mean(obs(k).E(:).^2));
        o.sigmaAcross = NaN;
        if nAvg >= 2; o.sigmaAcross = sqrt(mean(var(R, 0, 2))); end
        o.etaSeq      = o.sigmaAcross * sqrt(tSeq) / o.dSdB;
        o.etaSeqWhite = o.sigmaWithin * sqrt(tSeq) / o.dSdB;
        o.etaWall     = o.sigmaAcross * sqrt(tWall) / o.dSdB;
        o.etaThesis   = o.sigmaWithin * sqrt(e.repeats * e.tau * obs(k).halves * 1e-6) / o.dSdB;
        o.sigmaVsN = zeros(0, 3);
        for g = 2.^(0:floor(log2(nAvg / 3)))                % at least 3 groups of g averages
            nG = floor(nAvg / g);
            M = squeeze(mean(reshape(R(:, 1:nG*g), N, g, nG), 2));
            o.sigmaVsN(end+1, :) = [g, sqrt(mean(var(reshape(M, N, nG), 0, 2))), o.sigmaAcross / sqrt(g)];
        end
        out.obs(k) = o;
    end
    out.tau = e.tau;
    out.tauEff = tauEff;
    out.repeats = e.repeats;
    out.averages = nAvg;
    out.repeatUs = e.repeatUs;
    out.tWall = tWall;
    [~, best] = min([out.obs.etaSeq]);
    out.best = out.obs(best).name;

    if args.quiet; return; end
    fprintf('\nRamsey sensitivity: tau %.3f us (tauEff %.3f), %d phases, %d averages x %d repeats, repeat %.2f us\n', ...
        e.tau, tauEff, N, nAvg, e.repeats, e.repeatUs);
    fprintf('A per rad, dS/dB per uT, eta in uT/sqrt(Hz)\n');
    fmt = '%-10s %9s %9s %6s %10s %10s %8s %8s %8s %8s\n';
    fprintf(fmt, 'observable', 'A', 'dS/dB', 'R^2', 'sig within', 'sig across', ...
        'eta seq', 'white', 'wall', 'thesis');
    for k = 1:numel(out.obs)
        o = out.obs(k);
        fprintf('%-10s %9.2e %9.2e %6.3f %10.2e %10.2e %8.3g %8.3g %8.3g %8.3g\n', ...
            o.name, o.A, o.dSdB, o.r2, o.sigmaWithin, o.sigmaAcross, o.etaSeq, o.etaSeqWhite, ...
            o.etaWall, o.etaThesis);
    end
    if ~haveSlope
        fprintf('Park at phases [%s] deg (largest slope, from |1>)\n', num2str(round(out.obs(1).parkAt, 1)));
    end
end
