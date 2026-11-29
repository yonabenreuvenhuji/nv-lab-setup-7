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
        case 'ramsey'
            changes(end+1) = struct('what', ...
                'MW gate = longest tau + both pulses as loaded, up to whole ns (was tau(end) + the requested halfPiTime)', ...
                'apply', @(ref) trainGate(ref, name, false));
        case {'echo_hahn', 'echo_xy8'}
            changes(end+1) = struct('what', ...
                'zero-step counts round(tau/base) - 1 (fix() lost one step on some points)', ...
                'apply', @echoZeroSteps);
            changes(end+1) = struct('what', ...
                'MW gate = longest pulse train as loaded, up to whole ns (was from the requested taus and halfPiTime)', ...
                'apply', @(ref) trainGate(ref, name, true));
    end
    % every class is on the engine
    changes(end+1) = struct('what', ...
        'lead-in: the last part of the final event moved to the front of the repeat', ...
        'apply', @leadIn);
end

function v = setting(name, key)
    % A setting of golden configuration `name`, as requested (awgGoldenConfigs)
    cfgs = awgGoldenConfigs();
    s = cfgs{cellfun(@(c) strcmp(c.name, name), cfgs)}.settings;
    k = find(strcmp(s(1:2:end), key), 1, 'last');
    v = s{2*k};
end

function ref = trainGate(ref, name, isEcho)
    % Ramsey: gate = tau + 2 halfPiTime; Echo: 2 tau cycles + 2 halfPiTime. The old classes
    % built it before the load, from the requested taus and halfPiTime (Ramsey from tau(end));
    % the new from the loaded ones: halfPiTime on the sample grid, Echo's taus snapped.
    SR = ref.awg.sampleRateHz / 1e6;                    % samples per us
    halfPi = setting(name, 'halfPiTime');
    halfPiLoaded = round(halfPi * SR) / SR;
    tauReq = setting(name, 'tau');
    if isEcho
        cyc = setting(name, 'cycles');
        oldGate = 2*max(tauReq)*cyc + 2*halfPi;
        newGate = 2*max(ref.x)*cyc + 2*halfPiLoaded;
    else
        oldGate = tauReq(end) + 2*halfPi;
        newGate = max(ref.x) + 2*halfPiLoaded;
    end
    newGate = ceil(newGate * 1e3 - 1e-6) / 1e3;
    isGate = abs(ref.ps.durations - oldGate) < 1e-9;
    assert(any(isGate), 'trainGate: no event of the old gate length %g in %s', oldGate, name);
    ref.ps.durations(isGate) = newGate;
end

function ref = echoZeroSteps(ref)
    % AWGExpEcho: per half [first, (zero x n, pi, zero x n) x cycles, last]; the record merges
    % neighbouring zero steps, so zero rows hold n or 2n. n becomes round(tau/base) - 1, with
    % base the zero step's length. Zeros add only samples to the statistics.
    SR = ref.awg.sampleRateHz / 1e6;
    for i = 1:numel(ref.x)
        for c = 1:numel(ref.points(i).steps)
            s = ref.points(i).steps{c};
            st = ref.points(i).stats{c};
            isZero = all(s.signature(:, 2:4) == 0, 2);
            assert(any(isZero), 'echoZeroSteps: point %d has no zero step (n = 0); not handled', i);
            zeroSamples = s.signature(find(isZero, 1), 1);
            nOld = s.rcount(find(isZero, 1));            % the first zero row follows `first`: n
            nNew = round(ref.x(i) / (zeroSamples / SR)) - 1;
            if nNew == nOld
                continue
            end
            units = sum(s.rcount(isZero)) / nOld;
            s.rcount(isZero) = s.rcount(isZero) / nOld * nNew;
            st.samples = st.samples + units * (nNew - nOld) * zeroSamples;
            ref.points(i).steps{c} = s;
            ref.points(i).stats{c} = st;
        end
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
