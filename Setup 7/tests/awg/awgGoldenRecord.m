function g = awgGoldenRecord(exp, env)
%AWGGOLDENRECORD What an AWG experiment set up on the instrument and the pulse generator.
%
%   g = awgGoldenRecord(exp, env)      % after exp.run, env from awgTestSetup
%
% Records, independently of how the class is written:
%   g.x            the sweep values after prepare (tau or frequency, as snapped by LoadAWG)
%   g.points(i)    per sweep point and channel, what the AWG plays for it: the step list
%                  (waveform signature, repeat count; zero-repeat steps dropped, consecutive
%                  identical waveforms merged) and its sample statistics
%   g.ps           the pulse generator's sequence for one repeat (durations, channels) and
%                  repeats per pg.run
%   g.awg          sample rate, output and amplitude settings, list sizes
%
% Walk mode: the blocks are read off the assigned sequence in sequence order and mapped to
% sweep points with exp.walkOrder, after exp.walkWarmupTriggers warm-up blocks. Classic
% mode: exp.indexSeq(chan, i) names point i's sequence.

    m = env.model;
    g = struct();
    g.class = class(exp);
    g.x = sweepValues(exp);
    g.nChannels = exp.nChannels;

    % ---- pulse generator ----
    pg = env.pg;
    pulses = pg.sequence.getPulses();
    g.ps.durations = arrayfun(@(p) p.duration, pulses);
    g.ps.channels = arrayfun(@(p) strjoin(sort(cellstr(p.getOnChannels())), '+'), pulses, 'UniformOutput', false);
    g.ps.repeats = pg.repeats;
    g.ps.triggersPerRepeat = sum(diff([0, contains(g.ps.channels, 'trigger')]) == 1);

    % ---- instrument settings ----
    g.awg.sampleRateHz = m.sampleRateHz;
    g.awg.outputOn = m.outputOn;
    g.awg.amplitudeV = m.amplitudeV;
    g.awg.mode = m.mode;
    g.awg.nWaveforms = m.waveforms.Count;
    g.awg.nSequences = m.sequences.Count;
    g.awg.assigned = m.assigned;
    g.awg.errors = m.errorQueue;

    % ---- per point, per channel ----
    nPts = numel(g.x);
    tpp = max(1, g.ps.triggersPerRepeat);
    isWalk = isprop(exp, 'useSequenceWalk') && exp.useSequenceWalk;
    g.walk = isWalk;
    chans = activeChannelsOf(exp);
    g.points = repmat(struct('steps', {cell(1, numel(chans))}, 'stats', {cell(1, numel(chans))}), 1, nPts);
    for c = 1:numel(chans)
        ch = chans(c);
        if isWalk
            blocks = triggerBlocks(m, m.assigned{ch});
            nWarm = exp.walkWarmupTriggers;
            order = exp.walkOrder;
            g.walkBlocks(c) = numel(blocks);
            for k = 1:numel(order)
                b = (nWarm + k - 1) * tpp + (1:tpp);
                g.points(order(k)) = setPoint(g.points(order(k)), c, [blocks{b}], m);
            end
        elseif size(exp.indexSeq, 2) == nPts && size(exp.indexSeq, 1) >= c
            for i = 1:nPts
                name = sprintf('%g', exp.indexSeq(c, i));
                blocks = triggerBlocks(m, name);
                g.points(i) = setPoint(g.points(i), c, [blocks{:}], m);
            end
        else
            % One sequence for every point (T1: the sweep is in the pulse generator's wait)
            name = sprintf('%g', exp.indexSeq(c));
            blocks = triggerBlocks(m, name);
            for i = 1:nPts
                g.points(i) = setPoint(g.points(i), c, [blocks{:}], m);
            end
        end
    end
end

function x = sweepValues(exp)
    if isprop(exp, 'tau') && ~isempty(exp.tau)
        x = exp.tau;
    else
        x = exp.frequency;
    end
end

function chans = activeChannelsOf(exp)
    if exp.nChannels == 2
        chans = [1 2];
    else
        chans = exp.activeChannels;
    end
end

function blocks = triggerBlocks(m, seqName)
    % The sequence cut at every step that waits for a trigger: blocks{b} is a struct array
    % of steps (wav, rcount) played on the b-th trigger, in sequence order.
    s = m.sequenceSteps(seqName);
    starts = find(s.trig);
    if isempty(starts) || starts(1) ~= 1
        starts = [1, starts(starts ~= 1)];
    end
    ends = [starts(2:end) - 1, numel(s.wav)];
    blocks = cell(1, numel(starts));
    for b = 1:numel(starts)
        idx = starts(b):ends(b);
        blocks{b} = struct('wav', s.wav(idx), 'rcount', num2cell(s.rcount(idx)));
    end
end

function pt = setPoint(pt, c, steps, m)
    sig = zeros(0, 4); rc = zeros(0, 1);
    st = struct('samples', 0, 'nonzero', 0, 'energy', 0, 'zeroCrossings', 0);
    for k = 1:numel(steps)
        r = steps(k).rcount;
        if r < 1; continue; end
        w = m.waveformData(steps(k).wav);
        s = round(w.stats.signature, 6);
        st.samples = st.samples + r * w.stats.samples;
        st.nonzero = st.nonzero + r * w.stats.nonzero;
        st.energy = st.energy + r * w.stats.energy;
        st.zeroCrossings = st.zeroCrossings + r * w.stats.zeroCrossings;
        if ~isempty(rc) && isequal(sig(end, :), s)
            rc(end) = rc(end) + r;
        else
            sig(end+1, :) = s; %#ok<AGROW>
            rc(end+1, 1) = r; %#ok<AGROW>
        end
    end
    pt.steps{c} = struct('signature', sig, 'rcount', rc);
    pt.stats{c} = st;
end
