function changes = awgIntendedChanges(name)
%AWGINTENDEDCHANGES The deliberate differences from a golden, for one configuration.
%
%   changes = awgIntendedChanges('rabi_fine')    % struct array: what, apply (in order)
%
% Each entry rewrites the GOLDEN the way the rebuild intends to change it, computed from the
% golden's own data, so the new code must produce exactly that, not just anything different.
% compareGoldens applies them in order before comparing. Every entry is listed in
% AWG_REBUILD.md (section 10) with its reason.

    changes = struct('what', {}, 'apply', {});
    switch name
        case {'rabi_coarse', 'rabi_fine', 'rabi_one_channel'}
            changes(end+1) = struct('what', ...
                'MW gate = longest tau as loaded, up to whole ns (was tau(end) as requested)', ...
                'apply', @rabiGate);
        case {'esr_zero_field', 'esr_with_field', 'esr_narrow'}
            changes(end+1) = struct('what', ...
                'CW burst = detectionDuration + mwPadding (was + laserInitializationDuration)', ...
                'apply', @esrBurst);
    end
    if startsWith(name, 'rabi_') || startsWith(name, 'esr_')     % every class on the engine
        changes(end+1) = struct('what', ...
            'lead-in: the last part of the final event moved to the front of the repeat', ...
            'apply', @leadIn);
    end
end

function ref = rabiGate(ref)
    % Walk Rabi: event 2 (and its dark copy in the balanced half) is the MW gate.
    oldGate = ref.ps.durations(2);
    newGate = ceil(max(ref.x) * 1e3 - 1e-6) / 1e3;
    ref.ps.durations(abs(ref.ps.durations - oldGate) < 1e-12) = newGate;
end

function ref = leadIn(ref)
    % ExperimentAWGWalk.withLeadIn: lead = the largest delay of the sequence's channels, up
    % to whole 10 ns; that much of the last event moves to the front.
    pg = getObjByName(PulseGenerator.NAME);
    chans = unique(strsplit(strjoin(ref.ps.channels, '+'), '+'));
    chans = chans(~cellfun(@isempty, chans) & ismember(chans, pg.channelNames));
    lead = 0;
    for k = 1:numel(chans)
        [onDelay, offDelay] = pg.channelName2Delays(chans{k});
        lead = max([lead, onDelay, offDelay]);
    end
    lead = ceil(lead * 100 - 1e-9) / 100;
    d = ref.ps.durations;
    if d(end) > lead
        ref.ps.durations = [lead, d(1:end-1), d(end) - lead];
    else
        ref.ps.durations = [lead, d];           % too short to give up the lead: the repeat grows
    end
    ref.ps.channels = [ref.ps.channels(end), ref.ps.channels];
end

function ref = esrBurst(ref)
    % AWGExpESR: the burst loops a segment of nCycles/f (nCycles from the golden's segment
    % length) round((detectionDuration + mwPadding) / segment) times, mwPadding =
    % max(1, min(5, gap - 2)). The repeat's first two events are the signal window, the
    % third the gap. Sample statistics scale with the repeat count (the pad is zeros).
    d = ref.ps.durations;
    burst = d(1) + d(2) + max(1, min(5, d(3) - 2));
    SR = ref.awg.sampleRateHz / 1e6;            % samples per us
    for i = 1:numel(ref.x)
        f = ref.x(i);
        for c = 1:numel(ref.points(i).steps)
            s = ref.points(i).steps{c};
            st = ref.points(i).stats{c};
            nCycles = round(s.signature(2, 1) * f / SR);
            rOld = s.rcount(2);
            rNew = round(burst / (nCycles / f));
            pad = s.signature(1, 1);
            st.samples = pad + (st.samples - pad) / rOld * rNew;
            st.nonzero = st.nonzero / rOld * rNew;
            st.zeroCrossings = st.zeroCrossings / rOld * rNew;
            st.energy = st.energy / rOld * rNew;
            s.rcount(2) = rNew;
            ref.points(i).steps{c} = s;
            ref.points(i).stats{c} = st;
        end
    end
end
