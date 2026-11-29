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
    end
    if startsWith(name, 'rabi_')                % every class on the engine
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
    ref.ps.durations = [lead, d(1:end-1), d(end) - lead];
    ref.ps.channels = [ref.ps.channels(end), ref.ps.channels];
end
