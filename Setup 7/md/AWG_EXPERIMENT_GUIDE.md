# Writing a new AWG experiment class (setup 7)

For a session building a new AWG experiment (an Echo variant, a new pulse train, ...) from this
guide plus an experiment idea. Background and the reasons behind each rule: `AWG_REBUILD.md`.

**Status (2026-11-29).** The engine (`src/Experiment/ExperimentAWGWalk.m`) and its contract below
exist, are tested offline, and run Rabi, both ESRs, Ramsey, Echo, XY8 and T1 in the lab. Every class named here is on
the engine. Worked examples: `AWGExpRabi` (section 8, the one to copy from), `AWGExpESR` and
`AWGExpESRPulsed` (section 9), `AWGExpRamsey`, `AWGExpEcho` and `AWGExpT1` (section 10), and
`Setup 7/tests/awg/AwgTestSweep.m` (minimal, test-only). The other AWG classes in
`src/Experiment/Experiments/` (spin lock, sensing, ...) predate the engine: do not copy from them.

## 1. What the engine does for you

Subclass `ExperimentAWGWalk`. It provides, and you must not re-implement:
- `prepare` and `perform` (do not override them);
- loading the AWG: the load cache, uploading waveforms and sequences, assigning, arming, switching
  the outputs on and setting the amplitude on every run;
- walk mode: one sequence per AWG output with one block per sweep point in a random order (a new
  order every average), warm-up blocks, passes per `pg.run` within the digitizer and time
  budgets, a position check after every run with retries, putting the data back in sweep order,
  the reduction (`walkReduce`) and the plotted ratio;
- classic mode (`useSequenceWalk = false`): one point at a time, for comparison and diagnosis;
- tracking, the per-average timing line, `channelPhase`.

You supply the physics: what the AWG plays for one sweep point, and what the pulse generator does
in one repeat.

## 2. Skeleton

```matlab
classdef AWGExpMyThing < ExperimentAWGWalk
    properties (Constant)
        NAME = 'AWG My Thing';
    end
    properties
        tau             % (us) the sweep values
        % ... the experiment's own settings
    end
    methods
        function obj = AWGExpMyThing()
            obj@ExperimentAWGWalk(AWGExpMyThing.NAME);
            obj.parameterName = 'tau';
            % defaults: repeats, averages, frequency, amplitude, tau, detection windows ...
            obj.mCurrentXAxisParam = ExpParamDoubleVector('Time', [], [], StringHelper.MICROSEC, obj.NAME);
            obj.signalParam = ExpResultDoubleVector('FL', [], [], 'Normalized', obj.NAME);
        end
        function set.tau(obj, v)
            checkTimeVector(obj, v);
            obj.tau = v;
            obj.changeFlag = true;              % every setting that changes the upload
        end
        function n = getTotalNumberOfParams(obj)
            n = numel(obj.tau);
        end
    end
    methods (Access = protected)
        function parts = awgLoadParts(obj), ... end
        function plan = buildWaveforms(obj), ... end
        function [wav, rpt, trg] = awgBlock(obj, plan, c, i), ... end
        function S = pulseSequence(obj), ... end
        function x = sweepAxis(obj), x = obj.tau; end
    end
end
```

All five methods are `protected`. Assign struct fields one at a time (`p = struct(); p.a = ...`):
`struct('a', someCell)` silently makes a struct array.

## 3. The five methods

### `parts = awgLoadParts(obj)`
A struct of **every setting that changes what is uploaded**: the sweep values and everything the
waveforms or blocks depend on (frequency, pi times, phases, cycles, ...). The engine hashes it,
adds the class name, outputs, amplitude, channel phase, time delay and walk settings, and skips the
upload when the AWG already holds exactly this. A setting missing here means a stale upload is
reused: wrong data with no error. When in doubt, include it; the cost is an unnecessary reload.

### `plan = buildWaveforms(obj)`
Called only when the AWG must be loaded, right after `AWG.ResetStoredData()`, with the amplitude
already set. It must:
1. set the sample rate (`obj.AWG.ChangeSampleRate(duration)` for one whose sample grid fits a
   duration, or `obj.AWG.SampleRate = obj.AWG.MAX_SAMPLE_RATE`) before building any waveform;
2. add the waveforms with `obj.AWG.AddWaveformByPoints(samples)` or
   `obj.AWG.AddWaveformByFunction(f, duration, ...)`, keeping the returned indices. Scale by
   `obj.AWG.MaxNormPowerAllowed(c)`; write the relative phase of the outputs into the waveform
   with `obj.channelPhaseRadians()`; for `timeDelay`, `obj.channelsDifference()` (one frequency)
   or `obj.delayPads(f)` (a frequency sweep) give each output's zero pad and the remaining phase;
   every waveform is at least `obj.AWG.MIN_WAVEFORM_LENGTH`
   (2400) samples (`obj.AWG.minWaveformDuration` in us). Reuse one waveform with a repeat count
   rather than building one per point wherever the physics allows: uploads are the slow part;
3. return `plan`, a struct with whatever `awgBlock` needs (waveform indices, repeat counts per
   point). The engine uploads the waveforms (`LoadWaveform`) after it returns.

If what can be built differs from what was asked (sweep values snapped to the sample grid or to a
base step), set the property to what was built here and put it in the plan too, and implement
`applyPlan(obj, plan)` to restore it on a cache hit. Snapping must be idempotent: snapping already
snapped values must return them unchanged. `k*base/base` comes out as k +- 1e-15, so `ceil` of it
can give k+1 and `fix` k-1 (the old Echo's `fix()` lost one step on some points for this reason).
Snap up with `ceil(x/base - 1e-9)*base` and count steps with `round(x/base)`, as `AWGExpEcho` does.

### `[wav, rpt, trg] = awgBlock(obj, plan, c, i)`
What AWG output `c` (1..`nChannels`) plays for sweep point `i`: row vectors of waveform indices,
repeat counts and trigger flags, one entry per step.
- The first step waits for a trigger (`trg(1) = 1`) and plays once; trigger steps always repeat once.
- Every block waits for the same number of triggers, equal to the triggers one pulse-generator
  repeat fires (`prepare` checks this).
- Repeat counts are whole numbers (computed with `round`, never `fix` or `floor` of a quotient that
  should be whole). Steps with 0 repeats are dropped, and a step that plays the same waveform as
  the step before it is merged into it, so write blocks in whatever form is clearest.
- The same block is used by walk and classic mode.
- After the pulse, the AWG must play zeros (the gate stays open; see section 4).

### `S = pulseSequence(obj)`
The pulse generator's `Sequence` for **one repeat**. Called after the load, so build it from the
sweep values as loaded. It must:
- set `obj.detectionPeriodsPerRepeat` (an even number: windows come in (signal, reference) pairs);
- start each AWG block with `S.addEvent(obj.AWG.TRIG_DURATION, [{'trigger'}, gate])`, where
  `gate = obj.mwGateChannels()` (the MW switch channels of the outputs in use; none when
  `driveMWSwitches` is false);
- hold the MW gate open long enough for the **longest** point: `max(obj.tau)`, never `tau(end)`;
- with the photodiode digitizer, keep `detectionDuration == referenceDetectionDuration`;
- **end on a plain event**: no nickname, no trigger, no detector (normally the last laser
  initialisation). The engine moves the last ~1.4 us of it to the front of the repeat, so that
  the pulse generator's delay correction never wraps a pulse around the repeat; a wrapped trigger
  gives each `pg.run` one extra trigger (AWG_REBUILD.md, phase 3, R10).

### `x = sweepAxis(obj)` and `getTotalNumberOfParams(obj)`
The sweep values for the plot's x axis, and their number.

### Optional hooks
- `applyPlan(obj, plan)`: restore snapped values on a cache hit (see `buildWaveforms`).
- `classicPointSetup(obj, pg, i)`: classic mode only, pulse-generator changes before point `i`
  (e.g. `pg.changeSequence('MW', 'duration', obj.tau(i))`).
- `canWalk(obj)`: return false when the sweep is in the pulse sequence (T1's wait); walk mode is
  then refused, and the constructor should set `useSequenceWalk = false`.
- `publishSignal(obj)`: the default plots, per window pair, signal over reference combined across
  averages (pair 1 to `signalParam`, pair 2 to `signalParam2`). Override for another observable.
- `alternateSignal(obj)`: the alternate view, `[]` for none (the default).
- `fitSpec(obj)`, `rawWindowNames(obj, n)`: the experiment window's fit and raw-view labels.

## 4. What walk mode demands of the physics

- **The pulse generator cannot change between blocks.** One repeat's sequence serves every point,
  so the MW gate is as long as the longest point, and the AWG waveform itself defines each pulse:
  zeros after it while the gate is still open. This was checked in the lab for Rabi (98% +- 1.7%
  of classic contrast), Ramsey (106% +- 5% at 4 us of excess gate) and Echo (harmless to 240 us of
  excess gate at the 17% level). A new pulse scheme deserves the same check (section 6).
- **In walk mode `repeats` counts passes.** Each point's repeats are spread over the run rather
  than back to back, which is better for drift.
- **One trigger, one block.** If the pulse sequence fires two triggers per repeat (signal and
  reference halves), every block waits for two.
- **Warm-up blocks** (`walkWarmupTriggers`, default 1) start each pass and are discarded.

## 5. Settings and setters

- A setting that changes the upload: setter sets `obj.changeFlag = true`, and it is in
  `awgLoadParts`.
- A setting that changes only the pulse sequence: setter sets `changeFlag` if it changes the data
  layout (number of points or windows); otherwise nothing (`prepare` rebuilds the sequence every run).
- Validate in the setter (`checkTimeVector`, `ValidationHelper.isTrueOrFalse`, ...).
- Plot labels put units in parentheses: `Frequency (MHz)`, never `[MHz]`.

## 6. Testing

Offline, on this PC (no hardware):
1. Run it on the simulated AWG and detector: `env = awgTestSetup();` then construct, set, `run`.
   `AwgSimDetector`'s default response makes the first window after each trigger depend on what
   output 1 played, so every point reads differently.
2. Compare walk with classic (`useSequenceWalk = false`) on the same settings: the signal per point
   must agree to 1e-12. Classic measures each point on its own, so it cannot misfile data.
   `testWalkEngine.m` shows the pattern.
3. Once the class is trusted, add a configuration to `awgGoldenConfigs.m` and save its record with
   the current code (`captureGoldens` uses the pre-rebuild driver and is only for the old classes):
   `env = awgTestSetup(); rng(1); exp = awgRunConfig(c, env); golden = awgGoldenRecord(exp, env);`
   then `save(fullfile('golden', [c.name '.mat']), 'golden')`. `compareGoldens` then catches any
   later change to what the class uploads.

In the lab:
1. Walk against classic on the same settings, a few averages each: same contrast and line shape
   within errors.
2. Watch the per-average line (`Walk average n: ... retries, re-arms`): retries should be rare.

## 7. Checklist before taking data

- [ ] Every upload setting is in `awgLoadParts` and its setter sets `changeFlag`.
- [ ] The MW gate is built from `max` of the sweep values after the load.
- [ ] The AWG plays zeros after each pulse; triggers per repeat equal trigger steps per block.
- [ ] Repeat counts use `round`; snapping is idempotent and restored by `applyPlan`.
- [ ] Walk equals classic offline; walk equals classic in the lab within errors.
- [ ] No copied walk, cache, upload or `Run` code in the class.

## 8. Worked example: `AWGExpRabi`

`src/Experiment/Experiments/AWGExpRabi.m`, about 200 lines. Read it next to this section.

- **Sweep value and setter.** `tau` (us); `set.tau` validates and sets `changeFlag`;
  `getTotalNumberOfParams` is `length(obj.tau)`.
- **`awgLoadParts`**: `tau`, `frequency` and the base step. Nothing else decides the waveforms
  (amplitude, outputs, channel phase and time delay are added by the engine).
- **`buildWaveforms`**:
  1. `ChangeSampleRate(base)`, where `base` is 0.2 us rounded to whole MW periods, so a cosine
     `base` long repeats seamlessly.
  2. Per output: a zero pad (`channelsDifference` gives the whole-sample part of `timeDelay` and the
     remainder as a phase) and one cosine step `base` long.
  3. Per tau: `floor(tau/base)` repeats of the cosine plus a residue waveform for `mod(tau, base)`.
     A residue within 1% of one already built is reused, and that tau is snapped to it. Taus that
     become equal are dropped.
  4. Sets `obj.tau` to the snapped list and returns it in the plan with the waveform indices.
     `applyPlan` restores `obj.tau` from the plan on a cache hit.
- **`awgBlock`**: `[zero pad, cosine x nBase, residue]` with repeats `[1, nBase, 1]` and triggers
  `[1 0 0]`. When `nBase` is 0 the engine drops that step.
- **`pulseSequence`**: two windows per repeat; trigger, the MW gate for `max(tau)` rounded up to whole
  ns, `lastDelay` with the gate still open, detection, initialisation, and the reference
  (balanced: after a dark copy of trigger, gate and `lastDelay`).
- **`classicPointSetup`**: classic mode only; shortens the gate to `tau(i)` and, with `constantTime`,
  lengthens `lastDelay` to keep the repeat length.
- **A subclass that only changes the waveforms**: `Setup 7/calibrations/level 4/AWGExpMwQuadrature.m` (a level-4
  calibration). It keeps Rabi's pulse sequence and block, and overrides `buildWaveforms` (one pulse
  pair per configuration, in the `residue` slot with `nBase = 0`), `awgLoadParts` (Rabi's parts plus
  its own) and `sweepAxis` (the configuration index).

## 9. Two more examples: `AWGExpESR` and `AWGExpESRPulsed`

Both sweep frequency, so each point needs its own waveform; read them for these patterns.

- **A frequency sweep** (both): `buildWaveforms` sets `SampleRate = MAX_SAMPLE_RATE` (no duration
  has to fit the sample grid), takes the pads and per-frequency phases from `delayPads(f)`, and
  builds one waveform per frequency and output. No snapping, so no `applyPlan`.
- **A long burst from a short waveform** (CW ESR): one segment of whole MW cycles
  (`seamlessCycles`: the loop seam is smallest) repeated `round(burst / segment)` times in the
  block, `[pad, segment x n]`. Uploads stay small whatever the window.
- **A setting limited by another** (CW ESR): `mwPadding` is capped by `delayBetweenDetections`.
  `awgLoadParts` holds the value actually used (`effectiveMwPadding`), so changing either setting
  reloads; `pulseSequence` prints it when the cap applies.
- **A sequence laid out in absolute time** (pulsed ESR): `buildTimeline` (static, no hardware)
  returns intervals; `pulseSequence` lays them on an empty `Sequence` with
  `addEventAtGivenTime` and calls `repairSequence`. The repeat ends on laser only, as the lead-in
  needs.
- **A view without hardware** (pulsed ESR): `sequenceView` computes what a plot needs the way
  `prepare` would (including `choosePassesPerRun(repeatUs)`), and the plot itself lives in
  `Setup 7/functions/esr/pulsedEsrSequencePlot.m`, not in the class.
- **A different reduction across averages** (both): they override `getRatioDistributionValues`
  with `ratioAcrossAverages` (the ratio per average first, then combined), which the engine's
  `publishSignal` calls.

## 10. Three more: `AWGExpRamsey`, `AWGExpEcho` and `AWGExpT1`

- **Two halves per repeat** (all three, `doubleMeasurement`): the pulse sequence repeats its
  half (trigger, pulses, readout, reference) twice, so it fires two triggers per repeat and has
  four windows (`detectionPeriodsPerRepeat = 4`); every block has two trigger steps, one per
  half. The engine's `publishSignal` puts pair 1 in `signalParam` and pair 2 in
  `signalParam2`. With one half, the block has one trigger step and `publishSignal` is
  overridden to empty `signalParam2`.
- **One waveform per point** (Ramsey): both pi/2 pulses tau apart in one waveform, built with
  one function so the second pulse continues the first one's phase. Simple, but one upload per
  point and half; the load cache makes re-runs free.
- **The sweep value as a repeat count** (Echo): a fixed set of waveforms, and tau as the
  repeats of a zero step `base` long. `base` is a whole number of MW periods, so the carrier
  stays coherent across steps, and the sample rate is set to make it whole samples
  (`ChangeSampleRate(base)`). tau is snapped up to whole `base` (idempotently, section 3) and
  restored by `applyPlan`, together with halfPiTime on the sample grid. The engine merges the
  two zero steps between pi pulses.
- **The gate from the loaded values** (Ramsey, Echo): `pulseSequence` runs after the load, so
  the gate is built from the snapped taus and the rounded halfPiTime, rounded up to whole ns.
- **A second x axis** (Echo): `sweepAxis` returns the total evolution `2*tau*cycles` and sets
  `topParam.value = tau`.
- **The sweep in the pulse sequence** (T1): the wait tau is a pulse-generator event, so one
  repeat cannot suit every point and walk is impossible. `canWalk` returns false and the
  constructor sets `useSequenceWalk = false`; `classicPointSetup` sets the wait per point;
  `awgBlock` is the same for every point. `awgLoadParts` still holds tau, because classic
  uploads one sequence per point.
