function changes = awgIntendedChanges(name)
%AWGINTENDEDCHANGES The deliberate differences from a golden, for one configuration.
%
%   changes = awgIntendedChanges('rabi_fine')    % struct array: what, apply
%
% Each entry rewrites the GOLDEN the way the rebuild intends to change it, computed from the
% golden's own data, so the new code must produce exactly that, not just anything different.
% compareGoldens applies them before comparing. Every entry is listed in AWG_REBUILD.md
% (section 10) with its reason.

    changes = struct('what', {}, 'apply', {});
    switch name
        case {'rabi_coarse', 'rabi_fine', 'rabi_one_channel'}
            changes(end+1) = struct('what', ...
                'MW gate = longest tau as loaded, up to whole ns (was tau(end) as requested)', ...
                'apply', @rabiGate);
    end
end

function ref = rabiGate(ref)
    % Walk Rabi: event 2 (and its dark copy in the balanced half) is the MW gate.
    oldGate = ref.ps.durations(2);
    newGate = ceil(max(ref.x) * 1e3 - 1e-6) / 1e3;
    ref.ps.durations(abs(ref.ps.durations - oldGate) < 1e-12) = newGate;
end
