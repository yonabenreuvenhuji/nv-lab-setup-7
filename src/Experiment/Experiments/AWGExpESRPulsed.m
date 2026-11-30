classdef AWGExpESRPulsed < ExperimentAWGWalk
    %AWGEXPESRPULSED Pulsed ESR (pulsed ODMR): polarise, wait in the dark, ONE microwave pulse
    %at frequency f, read out; swept over f.
    %
    %   p = AWGExpESRPulsed;
    %   p.loadJsonParams('all', jsonLocation);      % piTime, amplitude, windows, delays
    %   p.frequency = 2870 + (-20:0.5:20);
    %   p.run;
    %   p.plotPulsedSequence                        % the repeat as built; touches no hardware
    %
    % Runs on the shared AWG engine (ExperimentAWGWalk): walk mode by default, classic with
    % useSequenceWalk = false. This class only describes the physics.
    %
    % Why pulsed: laser and MW act at different times, so the line is the pulse's own spectral
    % response, FWHM ~ 0.8/tau (MHz, tau in us), plus the inhomogeneous width. A longer, weaker
    % pi pulse gives a narrower line at full contrast: 55 ns gives ~15 MHz; resolving the 14N
    % triplet (2.16 MHz) takes tau ~ 0.5-1 us, about 20-25 dB below a 55 ns pi pulse
    % (amplitudeForPulse gives the amplitude).
    %
    % One repeat, times at the sample (the pulse generator applies the channel delays):
    %   signal half    darkBeforeMW with the laser off (the metastable singlet empties), the
    %                  MW pulse (mwPulseDuration; [] = piTime), lastDelay, then the readout
    %                  laser (laserInitializationDuration) with the signal window
    %                  detectionStartDelay after it comes on. That laser also polarises the
    %                  next half.
    %   reference      referenceMode 'noMW' (default): the same half again with neither
    %                  trigger nor MW switch. 'laserTail': no second half; the reference window
    %                  sits near the end of the readout laser (referenceStartDelay after it
    %                  comes on, [] = as late as it fits). Half the time, but the two windows
    %                  see different parts of the laser pulse.
    %   The MW switch opens mwSwitchLead before the pulse and closes mwSwitchTail after it;
    %   the AWG trigger rises at the pulse start. Nothing changes between frequencies but
    %   the AWG waveform.
    % AWG, per frequency and output: a zero pad that waits for the trigger (the output's share
    % of timeDelay), then the pulse in whole samples at the full sample rate, zeros after it.

    properties (Constant)
        NAME = 'AWG ESR Pulsed'
    end

    properties
        mwPulseDuration = []    % (us) the MW pulse; [] = piTime (from the json)
        darkBeforeMW = 1        % (us) laser off -> MW pulse start
        detectionStartDelay = 0 % (us) readout laser on -> signal window opens
        referenceMode = 'noMW'  % 'noMW' | 'laserTail'
        referenceStartDelay = []% (us) laserTail only: readout laser on -> reference window; [] = latest
        mwSwitchLead = 0.05     % (us) the MW switch opens this long before the pulse
        mwSwitchTail = 0.05     % (us) ... and closes this long after it
        minDetectionGap = 5     % (us) warn when two windows are closer (the digitizer re-arms between them)
        piTimeAmplitude = []    % (dBm, output 1) at which piTime is a pi pulse; loadJsonParams
                                % sets it. [] = the current amplitude
        % Inherited and used: piTime, amplitude, lastDelay, detectionDuration (both windows),
        % laserInitializationDuration (the readout laser per half), frequency (the sweep).
    end

    properties (SetAccess = protected)
        pulseDurationActual = []    % (us) the pulse played: mwPulseDuration in whole AWG samples
        timing = struct()           % the repeat as built (buildTimeline)
    end

    methods
        function spec = fitSpec(obj)
            % The experiment window's fit: esrFitRobust (see ExpFit)
            spec = ExpFit.esr(obj);
        end

        function obj = AWGExpESRPulsed(name)
            % name: only for a past run's copy (pastRun), which lives beside the live one
            if nargin < 1 || isempty(name); name = AWGExpESRPulsed.NAME; end
            obj@ExperimentAWGWalk(name);
            obj.parameterName = 'frequencies';
            obj.repeats = 10000;
            obj.averages = 10;
            obj.frequency = 2870 + (-20:0.5:20);     % MHz
            obj.amplitude = -16 + [0 0];             % dBm
            obj.piTime = 0.055;                      % us; the json overrides both
            obj.lastDelay = 0.5;                     % us
            obj.detectionDuration = 2;               % us
            obj.referenceDetectionDuration = 2;
            obj.laserInitializationDuration = 30;    % us
            obj.detectionPeriodsPerRepeat = 2;

            obj.isPlotAlternateAvailable = true;
            obj.isPlotRawAvailable = false;           % the alternate view already is the raw one
            obj.displayType2 = 'Raw signal (kcps)';   % the window shows 'Raw signal (V)' with the photodiode (Spcm.localiseUnits)
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Frequency', [], [], 'MHz', obj.NAME);
            obj.plotXLabel = ExpPlotStyle.X_FREQUENCY;
            obj.plotYLabel = ExpPlotStyle.Y_NORMALISED;
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME);
        end

        function set.mwPulseDuration(obj, v)
            if ~isempty(v); obj.checkTimeScalar(v); end
            obj.mwPulseDuration = v;  obj.changeFlag = true;
        end
        function set.darkBeforeMW(obj, v)
            obj.checkNonNegScalar(v, 'darkBeforeMW');
            obj.darkBeforeMW = v;  obj.changeFlag = true;
        end
        function set.detectionStartDelay(obj, v)
            obj.checkNonNegScalar(v, 'detectionStartDelay');
            obj.detectionStartDelay = v;  obj.changeFlag = true;
        end
        function set.referenceMode(obj, v)
            if ~(ischar(v) || isstring(v)) || ~any(strcmpi(v, {'noMW', 'laserTail'}))
                obj.sendError('referenceMode must be ''noMW'' or ''laserTail''');
            end
            if strcmpi(v, 'noMW'); v = 'noMW'; else; v = 'laserTail'; end
            obj.referenceMode = v;  obj.changeFlag = true;
        end
        function set.referenceStartDelay(obj, v)
            if ~isempty(v); obj.checkNonNegScalar(v, 'referenceStartDelay'); end
            obj.referenceStartDelay = v;  obj.changeFlag = true;
        end
        function set.mwSwitchLead(obj, v)
            obj.checkNonNegScalar(v, 'mwSwitchLead');
            obj.mwSwitchLead = v;  obj.changeFlag = true;
        end
        function set.mwSwitchTail(obj, v)
            obj.checkNonNegScalar(v, 'mwSwitchTail');
            obj.mwSwitchTail = v;  obj.changeFlag = true;
        end
        function set.minDetectionGap(obj, v)
            obj.checkNonNegScalar(v, 'minDetectionGap');
            obj.minDetectionGap = v;
        end

        function n = getTotalNumberOfParams(obj)
            n = length(obj.frequency);
        end

        function loadJsonParams(obj, params, jsonLocation)
            % As Experiment.loadJsonParams, then remembers which amplitude the json's piTime
            % belongs to (piTimeAmplitude), so changing amplitude later does not silently
            % change what "pi" means.
            if ~exist('params', 'var'); params = 'all'; end
            if ~exist('jsonLocation', 'var'); jsonLocation = ''; end
            loadJsonParams@ExperimentAWGWalk(obj, params, jsonLocation);
            p = params; if ~iscell(p); p = {p}; end
            if any(strcmpi(p, 'all')) || any(strcmp(p, 'piTime'))
                obj.piTimeAmplitude = obj.amplitude(1);
            end
        end

        function dBm = amplitudeForPulse(obj, tau)
            % Amplitude (dBm) that makes a pulse of tau us a pi pulse, scaled from the
            % calibrated (piTime, piTimeAmplitude): the Rabi frequency goes as the field
            % amplitude, so tau_pi ~ 10^(-dBm/20). Assumes a linear MW chain over the range:
            % check with a Rabi at the new amplitude.
            if isempty(obj.piTime)
                obj.sendError('piTime is empty: load the json or set it first');
            end
            dBm = obj.refAmplitude() + 20*log10(obj.piTime / tau);
        end

        function deg = rotationDegrees(obj, tau)
            % On-resonance rotation (degrees) of a pulse of tau us at the current amplitude.
            if ~exist('tau', 'var') || isempty(tau); tau = obj.pulseLength(); end
            deg = 180 * (tau / obj.piTime) * 10^((obj.amplitude(1) - obj.refAmplitude()) / 20);
        end

        function w = expectedLinewidth(obj)
            % FWHM (MHz) of a pi-pulse line from the pulse alone, 0.8/tau. The real line is at
            % least this wide.
            w = 0.8 / obj.pulseLength();
        end

        function fig = plotPulsedSequence(obj, fig)
            % One repeat as the NVs see it, from the same timeline the experiment runs; nothing
            % is prepared or uploaded (pulsedEsrSequencePlot draws it).
            %   p.plotPulsedSequence          new figure
            %   p.plotPulsedSequence(fig)     redraw into this figure
            if ~exist('fig', 'var'); fig = []; end
            fig = pulsedEsrSequencePlot(obj, obj.sequenceView(), fig);
        end
    end

    methods (Hidden)
        function v = sequenceView(obj)
            % What plotPulsedSequence draws, computed as prepare would, without hardware.
            v = struct();
            v.tReq = obj.pulseLength();
            v.sampleRate = obj.AWG.MAX_SAMPLE_RATE;
            v.tp = obj.playedPulse();
            v.params = obj.timelineParams();
            v.params.pulse = v.tp;
            [v.iv, v.T] = AWGExpESRPulsed.buildTimeline(v.params);
            v.refAmplitude = obj.refAmplitude();
            v.rot = 180;
            v.amplitudeForPi = obj.amplitude(1);
            if ~isempty(obj.piTime)
                v.rot = obj.rotationDegrees(v.tp);
                v.amplitudeForPi = obj.amplitudeForPulse(v.tp);
            end
            [v.passes, v.runs] = obj.choosePassesPerRun(v.T.repeatDuration);
        end
    end

    methods (Access = protected)
        function parts = awgLoadParts(obj)
            parts = struct();
            parts.frequency = obj.frequency;
            parts.pulse = obj.playedPulse();
        end

        function plan = buildWaveforms(obj)
            awg = obj.AWG;
            awg.SampleRate = awg.MAX_SAMPLE_RATE;   % fixed, so the upload never depends on what ran before
            A = awg.MaxNormPowerAllowed;
            minWave = awg.minWaveformDuration;
            tp = obj.playedPulse();
            f = obj.frequency;
            nCh = obj.nChannels;
            [padTime, delayPhase] = obj.delayPads(f);
            phase = delayPhase + obj.channelPhaseRadians()';

            plan = struct();
            plan.pad = zeros(1, nCh);
            for c = 1:nCh
                plan.pad(c) = awg.AddWaveformByFunction(@(t) 0*t, padTime(c), 0, 1);
            end
            plan.pulse = zeros(nCh, numel(f));
            for i = 1:numel(f)
                w = 2*pi*f(i);
                for c = 1:nCh
                    wave = @(t) A(c) * (0 <= t & t < tp) .* cos(w*t - phase(c, i));
                    plan.pulse(c, i) = awg.AddWaveformByFunction(wave, tp + minWave, 0, 1);
                end
            end
        end

        function [wav, rpt, trg] = awgBlock(~, plan, c, i)
            % [zero pad (trigger), pulse then zeros]
            wav = [plan.pad(c), plan.pulse(c, i)];
            rpt = [1, 1];
            trg = [1, 0];
        end

        function S = pulseSequence(obj)
            obj.detectionPeriodsPerRepeat = 2;
            if obj.referenceDetectionDuration ~= obj.detectionDuration
                obj.referenceDetectionDuration = obj.detectionDuration;     % the digitizer needs them equal
            end
            obj.pulseDurationActual = obj.playedPulse();
            [iv, T] = AWGExpESRPulsed.buildTimeline(obj.timelineParams());
            obj.timing = T;
            S = Sequence(Pulse(T.repeatDuration, '', ''));
            for k = 1:numel(iv)
                S.addEventAtGivenTime(iv(k).t, iv(k).d, iv(k).ch);
            end
            S.repairSequence();
            obj.reportTiming();
        end

        function x = sweepAxis(obj)
            x = obj.frequency;
        end

        function [value, sterr] = getRatioDistributionValues(obj, S1, S2, S1sterr, S2sterr)
            % The ratio per average first, where slow drift of the light level cancels, then
            % combined across averages (ratioAcrossAverages), as in AWGExpESR.
            [value, sterr] = ratioAcrossAverages(S1, S2, S1sterr, S2sterr, obj.getTotalNumberOfParams());
        end

        function params = alternateSignal(obj)
            % The signal and reference windows themselves.
            if obj.currIter == 0
                params = ExpResultDoubleVector('fluorescence', [], [], Spcm.signalUnits(), obj.NAME);
                return
            end
            S1 = squeeze(obj.signal(1, :, 1:obj.currIter));
            S1e = squeeze(obj.sterr(1, :, 1:obj.currIter));
            S2 = squeeze(obj.signal(2, :, 1:obj.currIter));
            S2e = squeeze(obj.sterr(2, :, 1:obj.currIter));
            if obj.currIter ~= 1
                S1e = obj.getCombinedSterr(S1, S1e);
                S2e = obj.getCombinedSterr(S2, S2e);
                S1 = mean(S1, 2);
                S2 = mean(S2, 2);
            end
            refName = BooleanHelper.ifTrueElse(strcmp(obj.referenceMode, 'noMW'), ...
                                               'Reference (no MW)', 'Reference (laser tail)');
            p1 = ExpResultDoubleVector('fluorescence', S1, S1e, Spcm.signalUnits(), obj.NAME, 'After MW pulse');
            p2 = ExpResultDoubleVector('fluorescence', S2, S2e, Spcm.signalUnits(), obj.NAME, refName);
            params = {p1, p2, {'yParam', 'yParam2'}};
        end

        function a = refAmplitude(obj)
            a = obj.piTimeAmplitude;
            if isempty(a); a = obj.amplitude(1); end
        end

        function tp = pulseLength(obj)
            tp = obj.mwPulseDuration;
            if isempty(tp); tp = obj.piTime; end
            if isempty(tp)
                obj.sendError('No MW pulse length: set mwPulseDuration, or piTime (loadJsonParams sets it)');
            end
        end

        function tp = playedPulse(obj)
            % The pulse in whole samples at the rate buildWaveforms uses.
            S = obj.AWG.MAX_SAMPLE_RATE;
            tp = round(obj.pulseLength() * S) / S;
        end

        function p = timelineParams(obj)
            if obj.seperatedTrigger
                trig = {'trigger', 'trigger2'};
            else
                trig = {'trigger'};
            end
            p = struct('darkBeforeMW', obj.darkBeforeMW, ...
                       'pulse', obj.pulseDurationActual, ...
                       'lastDelay', obj.lastDelay, ...
                       'detectionStartDelay', obj.detectionStartDelay, ...
                       'detectionDuration', obj.detectionDuration, ...
                       'laser', obj.laserInitializationDuration, ...
                       'lead', obj.mwSwitchLead, 'tail', obj.mwSwitchTail, ...
                       'trigDuration', obj.AWG.TRIG_DURATION, ...
                       'referenceMode', obj.referenceMode, ...
                       'referenceStartDelay', obj.referenceStartDelay, ...
                       'gate', {obj.mwGateChannels()}, 'trig', {trig});
        end

        function reportTiming(obj)
            T  = obj.timing;
            tp = obj.pulseDurationActual;
            fprintf('\n--- %s ---\n', obj.NAME);
            fprintf(['repeat %.3f us: [dark %.3f][MW pulse %.4f][wait %.3f][laser %.3f: ' ...
                     'signal window %.3f-%.3f'], T.repeatDuration, obj.darkBeforeMW, tp, ...
                    obj.lastDelay, obj.laserInitializationDuration, T.sigWindow - T.laserOn, ...
                    T.sigWindow - T.laserOn + obj.detectionDuration);
            if strcmp(obj.referenceMode, 'noMW')
                fprintf('] x2, the second half without MW (reference)\n');
            else
                fprintf(', reference window %.3f-%.3f]\n', T.refWindow - T.laserOn, ...
                        T.refWindow - T.laserOn + obj.detectionDuration);
            end
            % A pi pulse? The rotation scales with the pulse length and the field amplitude,
            % relative to the (piTime, piTimeAmplitude) pair from the json.
            if ~isempty(obj.piTime)
                rot = obj.rotationDegrees(tp);
                if abs(rot / 180 - 1) > 0.05
                    fprintf(['NOTE: %.4f us at %.1f dBm is a ~%.0f-degree rotation on resonance, ' ...
                             'not pi.\n     For a pi pulse of %.4f us use amplitude ~%.1f dBm ' ...
                             '(amplitudeForPulse; check with a Rabi).\n'], tp, obj.amplitude(1), ...
                            rot, tp, obj.amplitudeForPulse(tp));
                end
            end
            fw = 0.8 / tp;
            df = median(abs(diff(sort(obj.frequency))));
            fprintf('line FWHM from the pulse alone ~%.2f MHz (0.8/tau); frequency step %.3g MHz', fw, df);
            if ~isempty(df) && df > fw / 3
                fprintf('  <-- coarse: fewer than 3 points across the line');
            end
            fprintf('\n');
            if obj.darkBeforeMW < 0.5
                fprintf(['NOTE darkBeforeMW = %.2f us: the metastable singlet (~0.2-0.3 us) may ' ...
                         'not have emptied, which costs contrast.\n'], obj.darkBeforeMW);
            end
            if T.minWindowGap < obj.minDetectionGap
                obj.sendWarning(sprintf(['Two detection windows are only %.2f us apart (minDetectionGap ' ...
                    '= %g us). The digitizer may miss a trigger re-arming: lengthen ' ...
                    'laserInitializationDuration or use referenceMode ''noMW''.'], ...
                    T.minWindowGap, obj.minDetectionGap));
            end
        end

        function checkNonNegScalar(obj, v, name)
            if ~(isnumeric(v) && isscalar(v) && isfinite(v) && v >= 0)
                obj.sendError(sprintf('%s must be a non-negative number of us', name));
            end
        end
    end

    methods (Static)
        function [iv, T] = buildTimeline(p)
            % The repeat as absolute-time intervals [t, d, channels], to be laid onto an empty
            % sequence with addEventAtGivenTime (which unions the channels where they overlap,
            % as PulseGenerator.fixSequenceDelays does). Static and free of hardware.
            %
            % Computed in whole nanoseconds (the pulse generator's resolution) and converted
            % to us at the end, so edges that should coincide do, instead of leaving 1e-16 us
            % slivers.
            ns = @(x) round(x * 1e3);
            dark = ns(p.darkBeforeMW);  tp = ns(p.pulse);      lastD = ns(p.lastDelay);
            las  = ns(p.laser);         dStart = ns(p.detectionStartDelay);
            det  = ns(p.detectionDuration);
            lead = ns(p.lead);          tail = ns(p.tail);     trigD = ns(p.trigDuration);
            if tp < 1
                error('AWGExpESRPulsed:timing', 'The MW pulse rounds to 0 ns.');
            end
            if lead > dark
                error('AWGExpESRPulsed:timing', ['mwSwitchLead (%.3f us) is longer than ' ...
                      'darkBeforeMW (%.3f us): the switch would open while the laser is on.'], ...
                      lead/1e3, dark/1e3);
            end
            if dStart + det > las
                error('AWGExpESRPulsed:timing', ['The signal window ends %.3f us after the ' ...
                      'readout laser comes on, but the laser is only %.3f us long.'], ...
                      (dStart + det)/1e3, las/1e3);
            end

            half     = dark + tp + lastD + las;
            tPulse   = dark;
            laserOn  = dark + tp + lastD;                      % within a half
            sigStart = laserOn + dStart;

            iv = struct('t', {}, 'd', {}, 'ch', {});
            add = @(iv, t, d, ch) [iv, struct('t', t, 'd', d, 'ch', {ch})];

            % signal half: MW gate, trigger, readout
            if ~isempty(p.gate)
                iv = add(iv, tPulse - lead, lead + tp + tail, p.gate);
            end
            iv = add(iv, tPulse, trigD, p.trig);
            iv = add(iv, laserOn, las, {'greenLaser'});
            iv = add(iv, sigStart, det, {'detector'});

            switch p.referenceMode
                case 'noMW'
                    iv = add(iv, half + laserOn, las, {'greenLaser'});      % the same half, no MW
                    refStart = half + sigStart;
                    iv = add(iv, refStart, det, {'detector'});
                    repeatDuration = 2 * half;
                case 'laserTail'
                    if isempty(p.referenceStartDelay)
                        rs = las - det - 50;                    % 50 ns before the laser goes off
                    else
                        rs = ns(p.referenceStartDelay);
                    end
                    if rs < dStart + det
                        error('AWGExpESRPulsed:timing', ['The reference window (from %.3f us) ' ...
                              'overlaps the signal window (until %.3f us).'], rs/1e3, ...
                              (dStart + det)/1e3);
                    end
                    if rs + det > las
                        error('AWGExpESRPulsed:timing', ['The reference window ends after the ' ...
                              'readout laser (%.3f > %.3f us).'], (rs + det)/1e3, las/1e3);
                    end
                    refStart = laserOn + rs;
                    iv = add(iv, refStart, det, {'detector'});
                    repeatDuration = half;
                otherwise
                    error('AWGExpESRPulsed:timing', 'Unknown referenceMode %s', p.referenceMode);
            end

            % Nothing may run past the end of the repeat (the trigger or the switch tail
            % could, in a very short repeat): clip it.
            for k = 1:numel(iv)
                iv(k).d = min(iv(k).d, repeatDuration - iv(k).t);
            end
            iv = iv([iv.d] > 0);

            % Gaps between consecutive windows, including signal after reference across the
            % repeat boundary
            g1 = refStart - (sigStart + det);
            g2 = repeatDuration - (refStart + det) + sigStart;

            for k = 1:numel(iv)
                iv(k).t = iv(k).t / 1e3;  iv(k).d = iv(k).d / 1e3;
            end
            T = struct('repeatDuration', repeatDuration/1e3, 'halfDuration', half/1e3, ...
                       'pulseStart', tPulse/1e3, 'laserOn', laserOn/1e3, ...
                       'sigWindow', sigStart/1e3, 'refWindow', refStart/1e3, ...
                       'minWindowGap', min(g1, g2)/1e3);
        end
    end
end
