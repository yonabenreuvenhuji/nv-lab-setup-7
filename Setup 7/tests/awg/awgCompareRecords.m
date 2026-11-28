function diffs = awgCompareRecords(ref, now, opts)
%AWGCOMPARERECORDS Differences between two awgGoldenRecord results, in words.
%
%   diffs = awgCompareRecords(golden, record)            % {} when they agree
%   diffs = awgCompareRecords(golden, record, struct('sampleRateHz', 100))
%
% Agree means: the same sweep values, the same pulse-generator sequence, the same instrument
% settings, and for every sweep point and channel the same AWG content (step list and sample
% statistics). Waveform statistics are compared to a relative 1e-4 by default, so a sample
% rate a few Hz different (which shifts the samples by ~1e-6) still agrees.

    if nargin < 3; opts = struct(); end
    tolRate = getOpt(opts, 'sampleRateHz', 100);
    tolRel = getOpt(opts, 'relative', 1e-4);
    diffs = {};
    add = @(varargin) sprintf(varargin{:});

    if numel(ref.x) ~= numel(now.x) || any(abs(ref.x(:) - now.x(:)) > 1e-9)
        diffs{end+1} = add('sweep values differ (%d vs %d points; max diff %g)', numel(ref.x), numel(now.x), ...
            maxDiff(ref.x, now.x));
        return
    end

    % pulse generator
    if numel(ref.ps.durations) ~= numel(now.ps.durations) || any(abs(ref.ps.durations - now.ps.durations) > 1e-9)
        diffs{end+1} = add('pulse-generator durations differ: %s vs %s', mat2str(ref.ps.durations, 6), mat2str(now.ps.durations, 6));
    end
    if ~isequal(ref.ps.channels, now.ps.channels)
        diffs{end+1} = add('pulse-generator channels differ');
    end
    if ref.ps.repeats ~= now.ps.repeats
        diffs{end+1} = add('pg.repeats %d vs %d', ref.ps.repeats, now.ps.repeats);
    end

    % instrument
    if abs(ref.awg.sampleRateHz - now.awg.sampleRateHz) > tolRate
        diffs{end+1} = add('sample rate %.3f vs %.3f MHz', ref.awg.sampleRateHz/1e6, now.awg.sampleRateHz/1e6);
    end
    if ~isequal(ref.awg.outputOn, now.awg.outputOn); diffs{end+1} = add('outputs %s vs %s', mat2str(ref.awg.outputOn), mat2str(now.awg.outputOn)); end
    if any(abs(ref.awg.amplitudeV - now.awg.amplitudeV) > 1e-9); diffs{end+1} = 'amplitude settings differ'; end
    if ~strcmp(ref.awg.mode, now.awg.mode); diffs{end+1} = add('mode %s vs %s', ref.awg.mode, now.awg.mode); end
    if ~isempty(now.awg.errors); diffs{end+1} = add('instrument errors: %s', strjoin(now.awg.errors, ' | ')); end

    % per point
    nBad = 0; first = '';
    for i = 1:numel(ref.x)
        for c = 1:numel(ref.points(i).steps)
            a = ref.points(i).steps{c}; b = now.points(i).steps{c};
            sa = ref.points(i).stats{c}; sb = now.points(i).stats{c};
            same = isequal(size(a.signature), size(b.signature)) && isequal(a.rcount, b.rcount) && ...
                   all(abs(a.signature(:) - b.signature(:)) <= tolRel * max(1, abs(a.signature(:)))) && ...
                   sa.samples == sb.samples && sa.nonzero == sb.nonzero && sa.zeroCrossings == sb.zeroCrossings && ...
                   abs(sa.energy - sb.energy) <= tolRel * max(1, sa.energy);
            if ~same
                nBad = nBad + 1;
                if isempty(first)
                    first = add('point %d (x = %g), channel %d: %d steps / %d samples / %d nonzero vs %d / %d / %d', ...
                        i, ref.x(i), c, numel(a.rcount), sa.samples, sa.nonzero, numel(b.rcount), sb.samples, sb.nonzero);
                end
            end
        end
    end
    if nBad > 0
        diffs{end+1} = add('%d point-channel(s) play different AWG content; first: %s', nBad, first);
    end
end

function v = getOpt(s, f, d)
    if isfield(s, f); v = s.(f); else; v = d; end
end

function d = maxDiff(a, b)
    n = min(numel(a), numel(b));
    d = max(abs(a(1:n) - b(1:n)));
end
