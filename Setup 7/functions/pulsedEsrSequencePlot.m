function fig = pulsedEsrSequencePlot(p, v, fig)
%PULSEDESRSEQUENCEPLOT One repeat of an AWGExpESRPulsed as the NVs see it.
%
%   p.plotPulsedSequence                     % calls this
%   fig = pulsedEsrSequencePlot(p, p.sequenceView(), fig)
%
% Drawn from the same timeline the experiment runs (AWGExpESRPulsed.buildTimeline); nothing
% is prepared or uploaded, so it is safe while another experiment holds the AWG.
% Panels:
%   top      the whole repeat, every pulse-generator channel, both windows, durations on the bars
%   middle   zoom on the MW pulse: dark, switch gate, trigger, the RF each AWG output plays
%            (with its phase), lastDelay, laser on, the readout window; in ns from the pulse
%   bottom   the pulse's spectral response with the sweep points on it, and the visit order
%   right    the numbers: rotation, expected width, duty cycle, window gap, time per average,
%            warnings
% Times are at the sample (fixDelays shifts each channel by its own delay).

    if nargin < 3 || isempty(fig)
        fig = figure('Color', 'w', 'Position', [70 50 1300 820], 'Name', 'AWG ESR Pulsed - sequence');
    else
        clf(fig); set(fig, 'Color', 'w');
    end
    S_rate = v.sampleRate;      % samples per us
    tp = v.tp;
    P = v.params;
    iv = v.iv;
    T = v.T;
    rot = v.rot;

    % rows, top to bottom: triggers, MW switches, detector, laser
    present = {};
    for k = 1:numel(iv); present = [present, iv(k).ch]; end %#ok<AGROW>
    want = [{'greenLaser', 'detector'}, P.gate, P.trig];
    rows = want(ismember(want, present));
    rows = [rows, setdiff(unique(present), rows, 'stable')];
    nR = numel(rows);
    C = seqColors();
    rowName = cell(1, nR); rowCol = zeros(nR, 3);
    for r = 1:nR
        [rowName{r}, rowCol(r, :)] = seqRowStyle(rows{r}, C);
    end

    % ================= top: the whole repeat =================
    ax1 = axes('Parent', fig, 'Position', [0.07 0.67 0.90 0.26]);
    hold(ax1, 'on');
    span = T.repeatDuration;
    yTop = nR + 0.75;
    if strcmp(p.referenceMode, 'noMW')
        patch(ax1, [T.halfDuration span span T.halfDuration], [0.4 0.4 yTop yTop], ...
              C.refShade, 'EdgeColor', 'none');
        text(ax1, T.halfDuration/2, yTop + 0.3, 'SIGNAL half: dark, MW pulse, readout', ...
             'HorizontalAlignment', 'center', 'FontWeight', 'bold', 'FontSize', 9);
        text(ax1, 1.5*T.halfDuration, yTop + 0.3, 'REFERENCE half: identical, no MW', ...
             'HorizontalAlignment', 'center', 'FontWeight', 'bold', 'FontSize', 9, 'Color', C.dim);
    else
        text(ax1, span/2, yTop + 0.3, 'signal and reference windows in the same laser pulse (laserTail)', ...
             'HorizontalAlignment', 'center', 'FontWeight', 'bold', 'FontSize', 9);
    end
    minW = 0.004 * span;
    for k = 1:numel(iv)
        for c = 1:numel(iv(k).ch)
            r = find(strcmp(rows, iv(k).ch{c}));
            t = iv(k).t; d = iv(k).d;
            if d >= minW
                patch(ax1, [t t+d t+d t], r + [-0.32 -0.32 0.32 0.32], rowCol(r, :), 'EdgeColor', 'none');
                if d >= 0.07 * span
                    text(ax1, t + d/2, r, seqDur(d), 'Color', 'w', ...
                         'HorizontalAlignment', 'center', 'FontSize', 8, 'FontWeight', 'bold');
                end
            else
                % too short to see at this scale: a tick and a marker (see the zoom)
                plot(ax1, [t t], r + [-0.32 0.32], '-', 'Color', rowCol(r, :), 'LineWidth', 2);
                plot(ax1, t, r + 0.47, 'v', 'Color', rowCol(r, :), 'MarkerFaceColor', rowCol(r, :), 'MarkerSize', 5);
            end
        end
    end
    rD = find(strcmp(rows, 'detector'));
    if ~isempty(rD)
        text(ax1, T.sigWindow, rD + 0.55, 'signal', 'FontSize', 8, 'Color', C.det);
        text(ax1, T.refWindow, rD + 0.55, 'reference', 'FontSize', 8, 'Color', C.det);
    end
    set(ax1, 'YTick', 1:nR, 'YTickLabel', rowName, 'YLim', [0.4 yTop + 0.6], ...
        'XLim', [0 span], 'TickDir', 'out', 'Box', 'off', 'FontSize', 9);
    xlabel(ax1, 'time in the repeat (\mus, at the sample)');
    title(ax1, sprintf('AWG ESR Pulsed: one repeat = %.3f \\mus   (%s path, %d frequencies, %d %s, %d averages)', ...
        span, BooleanHelper.ifTrueElse(p.useSequenceWalk, 'walk', 'classic'), numel(p.frequency), p.repeats, ...
        BooleanHelper.ifTrueElse(p.useSequenceWalk, 'passes', 'repeats per point'), p.averages), 'FontSize', 11);

    % ================= middle: zoom on the pulse =================
    ax2 = axes('Parent', fig, 'Position', [0.07 0.35 0.56 0.24]);
    hold(ax2, 'on');
    before = min(p.darkBeforeMW, max(0.12, 3*p.mwSwitchLead));
    tA = T.pulseStart - before;
    tB = T.laserOn + p.detectionStartDelay + min(p.detectionDuration, max(0.15, 1.5*(tp + p.lastDelay)));
    ns = @(t) (t - T.pulseStart) * 1e3;
    nCh = p.nChannels;
    rfRows = nR + (1:nCh);
    for k = 1:numel(iv)
        a = max(iv(k).t, tA); b = min(iv(k).t + iv(k).d, tB);
        if b <= a; continue; end
        for c = 1:numel(iv(k).ch)
            r = find(strcmp(rows, iv(k).ch{c}));
            patch(ax2, ns([a b b a]), r + [-0.32 -0.32 0.32 0.32], rowCol(r, :), 'EdgeColor', 'none');
            if iv(k).t >= tA && iv(k).t + iv(k).d <= tB && iv(k).d*1e3 >= 0.06*(tB - tA)*1e3
                text(ax2, ns(iv(k).t + iv(k).d/2), r, sprintf('%.0f ns', iv(k).d*1e3), ...
                     'Color', 'w', 'HorizontalAlignment', 'center', 'FontSize', 8, 'FontWeight', 'bold');
            end
        end
    end
    % the RF each output plays (phase and inter-channel delay included)
    fC = mean([min(p.frequency), max(p.frequency)]);
    cp = zeros(1, nCh);
    cp(1:min(numel(p.channelPhase), nCh)) = p.channelPhase(1:min(numel(p.channelPhase), nCh));
    later = BooleanHelper.ifTrueElse(p.timeDelay > 0, 1, 2);
    nS = min(60000, max(400, ceil(tp * fC * 14)));
    tt = linspace(0, tp, nS);
    rfName = cell(1, nCh);
    for c = 1:nCh
        sh = 0; if c == later && nCh == 2; sh = abs(p.timeDelay); end
        x = (tt + sh) * 1e3;
        y = rfRows(c) + 0.36 * cos(2*pi*fC*tt - deg2rad(cp(c)));
        patch(ax2, [x(1) x(end) x(end) x(1)], rfRows(c) + [-0.36 -0.36 0.36 0.36], C.rfShade(c, :), 'EdgeColor', 'none');
        plot(ax2, x, y, '-', 'Color', C.rf(c, :), 'LineWidth', 0.5);
        if nCh == 2
            rfName{c} = sprintf('AWG ch%d  (%.0f deg)', p.activeChannels(c), cp(c));
        else
            rfName{c} = sprintf('AWG ch%d', p.activeChannels(c));
        end
    end
    yTop2 = rfRows(end) + 0.75;
    text(ax2, mean(ns([tA tB])), yTop2, sprintf(['MW pulse %.1f ns = %d samples, %.1f dBm -> %.0f deg ' ...
         'on resonance  (drawn at %.1f MHz)'], tp*1e3, round(tp*S_rate), p.amplitude(1), rot, fC), ...
         'HorizontalAlignment', 'center', 'FontSize', 8.5, 'FontWeight', 'bold', 'Color', C.rf(1, :));
    % the gaps that are physics: dark (singlet empties), lastDelay (pulse -> laser)
    yG = 1.5;
    text(ax2, ns(tA), yG, sprintf(' \\leftarrow dark %.2f \\mus before the pulse (laser off)', p.darkBeforeMW), ...
         'FontSize', 8, 'Color', C.dim);
    text(ax2, ns(T.laserOn), yG, sprintf('lastDelay %.0f ns \\rightarrow ', p.lastDelay*1e3), ...
         'FontSize', 8, 'Color', C.dim, 'HorizontalAlignment', 'right');
    plot(ax2, ns(T.laserOn)*[1 1], [0.4 yTop2 - 0.25], ':', 'Color', C.laser);
    plot(ax2, ns(T.sigWindow)*[1 1], [0.4 yTop2 - 0.25], ':', 'Color', C.det);
    set(ax2, 'YTick', 1:(nR + nCh), 'YTickLabel', [rowName, rfName], 'YLim', [0.3 yTop2 + 0.45], ...
        'XLim', ns([tA tB]), 'TickDir', 'out', 'Box', 'off', 'FontSize', 9);
    xlabel(ax2, 'time from the MW pulse start (ns)');
    title(ax2, 'zoom on the pulse', 'FontSize', 10);

    % ================= bottom left: the pulse's spectral response =================
    ax3 = axes('Parent', fig, 'Position', [0.07 0.07 0.25 0.19]);
    hold(ax3, 'on');
    fr = p.frequency(:)';
    Om = deg2rad(rot) / tp;                          % rad/us on resonance
    resp = @(dMHz) (Om^2 ./ (Om^2 + (2*pi*dMHz).^2)) .* sin(sqrt(Om^2 + (2*pi*dMHz).^2) * tp/2).^2;
    halfW = max([2.5*0.8/tp, 1.05*(max(fr) - min(fr))/2, 2]);
    dd = linspace(-halfW, halfW, 2000);
    pr = resp(dd);
    hm = find(pr >= max(pr)/2);
    fwhm = dd(hm(end)) - dd(hm(1));
    for hf = [-2.16 0 2.16]
        plot(ax3, [hf hf], [0 1.05], ':', 'Color', C.dim);
    end
    plot(ax3, dd, pr, '-', 'Color', C.rf(1, :), 'LineWidth', 1.5);
    plot(ax3, fr - fC, resp(fr - fC), '.', 'Color', [0.1 0.1 0.1], 'MarkerSize', 9);
    step = NaN; if numel(fr) > 1; step = median(diff(sort(fr))); end
    set(ax3, 'XLim', [-halfW halfW], 'YLim', [0 1.08], 'TickDir', 'out', 'Box', 'off', 'FontSize', 8);
    xlabel(ax3, 'detuning from sweep centre (MHz)');
    ylabel(ax3, 'flip probability');
    title(ax3, sprintf('pulse response: FWHM %.2f MHz, %.1f points per FWHM', fwhm, fwhm/step), 'FontSize', 9);
    text(ax3, 2.16, 1.04, ' 14N', 'FontSize', 7, 'Color', C.dim);

    % ================= bottom middle: visit order =================
    ax4 = axes('Parent', fig, 'Position', [0.39 0.07 0.24 0.19]);
    hold(ax4, 'on');
    N = numel(fr);
    if numel(p.walkOrder) == N
        order = p.walkOrder; src = 'as loaded';
    else
        order = randperm(N); src = 'example';
    end
    if p.useSequenceWalk
        nW = p.walkWarmupTriggers;
        blk = [repmat(order(1), 1, nW), order];
        plot(ax4, 1:numel(blk), fr(blk), '-', 'Color', [0.8 0.8 0.8]);
        plot(ax4, nW + (1:N), fr(order), '.', 'Color', C.rf(1, :), 'MarkerSize', 8);
        if nW > 0
            plot(ax4, 1:nW, fr(blk(1:nW)), 'x', 'Color', C.dim, 'MarkerSize', 7);
        end
        xlabel(ax4, 'block in the walk sequence (x = warm-up, discarded)');
        ttl = sprintf('walk order (%s): %s', src, ...
            BooleanHelper.ifTrueElse(p.newOrderEveryAverage, 'new every average', 'same all run'));
    else
        plot(ax4, 1:N, fr(order), '.-', 'Color', C.rf(1, :), 'MarkerSize', 8);
        xlabel(ax4, 'point in the average');
        ttl = 'classic order (example): new every average';
    end
    ylabel(ax4, 'Frequency (MHz)');
    set(ax4, 'TickDir', 'out', 'Box', 'off', 'FontSize', 8);
    title(ax4, ttl, 'FontSize', 9);

    % ================= right: the numbers =================
    ax5 = axes('Parent', fig, 'Position', [0.665 0.04 0.33 0.56], 'Visible', 'off');
    L = sequenceSummary(p, v, fwhm, step);
    text(ax5, 0, 1, sprintf('%s\n', L{:}), 'Units', 'normalized', 'VerticalAlignment', 'top', ...
         'FontName', 'Courier New', 'FontSize', 8.5, 'Interpreter', 'none');
end

function L = sequenceSummary(p, v, fwhm, step)
    % The text panel, as a cell of lines.
    tp = v.tp; T = v.T; rot = v.rot;
    fr = p.frequency; N = numel(fr);
    L = {};
    L{end+1} = 'PULSE';
    L{end+1} = sprintf('  %.2f ns asked -> %.2f ns played (%d samples, %.0f GS/s)', ...
                       v.tReq*1e3, tp*1e3, round(tp*v.sampleRate), v.sampleRate/1e3);
    if ~isempty(p.piTime)
        L{end+1} = sprintf('  %.1f dBm; pi = %.2f ns at %.1f dBm (json)', p.amplitude(1), ...
                           p.piTime*1e3, v.refAmplitude);
    end
    L{end+1} = sprintf('  rotation on resonance: %.0f deg', rot);
    L{end+1} = sprintf('  line from the pulse alone: FWHM %.2f MHz', fwhm);
    L{end+1} = '';
    L{end+1} = 'SWEEP';
    if N > 1
        L{end+1} = sprintf('  %d points, %.2f - %.2f MHz, step %.3f MHz', N, min(fr), max(fr), step);
        L{end+1} = sprintf('  %.1f points per pulse FWHM', fwhm/step);
    else
        L{end+1} = sprintf('  1 point at %.3f MHz', fr);
    end
    L{end+1} = '';
    L{end+1} = 'REPEAT';
    nHalves = BooleanHelper.ifTrueElse(strcmp(p.referenceMode, 'noMW'), 2, 1);
    laserFrac = nHalves * p.laserInitializationDuration / T.repeatDuration;
    winFrac = 2 * p.detectionDuration / T.repeatDuration;
    L{end+1} = sprintf('  %.3f us = %s', T.repeatDuration, ...
        BooleanHelper.ifTrueElse(nHalves == 2, '2 halves (signal, reference)', '1 half (laserTail)'));
    L{end+1} = sprintf('  laser on %.0f%% of the time, windows %.1f%%', 100*laserFrac, 100*winFrac);
    L{end+1} = sprintf('  windows 2 x %.2f us, closest gap %.2f us', p.detectionDuration, T.minWindowGap);
    L{end+1} = sprintf('  reference: %s', p.referenceMode);
    L{end+1} = '';
    L{end+1} = 'TIME PER AVERAGE (estimate)';
    tData = N * p.repeats * T.repeatDuration * 1e-6;
    L{end+1} = sprintf('  sequence time      %.1f s', tData);
    L{end+1} = sprintf('  classic: + %d re-arms (~0.6 s) = ~%.1f s', N, tData + 0.6*N);
    newOrder = 1.5 * p.newOrderEveryAverage;        % measured 1.3-1.6 s (AWG_REBUILD.md)
    L{end+1} = sprintf('  walk:    %d pg.run(s) of %d passes, + new order = ~%.1f s', v.runs, v.passes, ...
                       tData * (N + p.walkWarmupTriggers) / max(N, 1) + 0.2*v.runs + newOrder);
    L{end+1} = sprintf('  -> walk is %s', BooleanHelper.ifTrueElse(p.useSequenceWalk, 'ON', ...
                       'OFF (p.useSequenceWalk = true)'));
    L{end+1} = '';
    L{end+1} = 'CHANNELS';
    L{end+1} = sprintf('  nChannels %d, AWG outputs %s, phase %s deg', p.nChannels, ...
                       mat2str(p.activeChannels), mat2str(round(p.channelPhase)));
    L{end+1} = sprintf('  timeDelay %.4g us, MW switches %s', p.timeDelay, ...
                       BooleanHelper.ifTrueElse(p.driveMWSwitches, 'driven', 'NOT driven'));
    W = {};
    if abs(rot/180 - 1) > 0.05
        W{end+1} = sprintf('  not a pi pulse: amplitude for pi = %.1f dBm', v.amplitudeForPi);
    end
    if N > 1 && step > fwhm/3
        W{end+1} = sprintf('  step %.2f MHz > FWHM/3: line under-sampled', step);
    end
    if p.darkBeforeMW < 0.5
        W{end+1} = sprintf('  darkBeforeMW %.2f us < 0.5: singlet may not be empty', p.darkBeforeMW);
    end
    if T.minWindowGap < p.minDetectionGap
        W{end+1} = sprintf('  window gap %.2f us < %g us (digitizer re-arm)', T.minWindowGap, p.minDetectionGap);
    end
    if round(tp*v.sampleRate) < 8
        W{end+1} = '  pulse under 8 samples: its edges are a big part of it';
    end
    if ~isempty(W)
        L{end+1} = '';
        L{end+1} = 'WARNINGS';
        L = [L, W];
    end
end

function C = seqColors()
    C = struct();
    C.laser    = [0.18 0.62 0.29];
    C.det      = [0.42 0.27 0.72];
    C.gate     = [0.93 0.55 0.13];
    C.trig     = [0.35 0.35 0.38];
    C.other    = [0.55 0.55 0.55];
    C.dim      = [0.45 0.45 0.45];
    C.refShade = [0.94 0.94 0.95];
    C.rf       = [0.80 0.15 0.15; 0.12 0.38 0.75];
    C.rfShade  = [1.00 0.90 0.90; 0.88 0.93 1.00];
end

function [name, col] = seqRowStyle(ch, C)
    switch ch
        case 'greenLaser'; name = 'laser';        col = C.laser;
        case 'detector';   name = 'detector';     col = C.det;
        case 'MW';         name = 'MW switch';    col = C.gate;
        case 'MW2';        name = 'MW2 switch';   col = C.gate*0.85;
        case 'AWG';        name = 'AWG switch';   col = C.gate*0.7;
        case 'trigger';    name = 'AWG trigger';  col = C.trig;
        case 'trigger2';   name = 'AWG trigger2'; col = C.trig;
        otherwise;         name = ch;             col = C.other;
    end
end

function s = seqDur(d)
    if d >= 1
        s = sprintf('%.2f \\mus', d);
    else
        s = sprintf('%.0f ns', d*1e3);
    end
end
