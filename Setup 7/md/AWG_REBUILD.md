# AWG rebuild (setup 7)

Running record of the clean rebuild of setup 7's AWG code: why it is being done, how, what the
original code did, what the current code does, and every change made against the original with
the reason for it. Kept up to date as the work goes; the newest state is always here.

Branch: `awg-rebuild`, cut from `setup-7` at `cab337c` (2026-11-28).

Detailed method-by-method comparisons (reference, see their headers): `awg-rebuild/compare-driver.md`,
`awg-rebuild/compare-esr-base.md`, `awg-rebuild/compare-pulsed.md`.

---

## 1. Why

The AWG code was overhauled for speed earlier, in a long conversation (and in Cowork) that is not
available here, while the lab ran MATLAB R2023b and the code lived on Google Drive. The overhaul
introduced **walk mode**, which made the AWG experiments much faster and is the reason they are
usable today. But a long, incremental overhaul accumulates things: workarounds on top of
workarounds, dead paths, comments that narrate the debugging history instead of documenting the
code, and possibly plain mistakes. It also contains R2023b-era code that R2026b no longer needs.

So instead of patching the current code again, the plan is a clean rebuild: start from the
original code, bring over what the overhaul got right (walk mode first of all), drop what is
clutter, fold in the speed findings of the 2026-11-27 review, and end with a version that is
lean, robust, and documented.

## 2. Ground rules

1. **Walk mode stays.** Every walk-capable experiment keeps it, and it stays the default.
2. **R2026b only.** No compatibility code for R2023b or older (legacy `visa` interface, Java
   paths, and so on) unless something still needs it on R2026b.
3. **Every change is justified against the original code**, in section 7: what changed, why, and
   what would break or slow down without it.
4. **Same physics unless stated.** A change that can alter the data (sequence timing, gates,
   ordering, averaging) is listed as such and needs a lab check before it is trusted.
5. **Verified twice where possible:** offline here (dummy AWG, synthetic data, identical-output
   tests), then on the lab PC. Section 9 says which level each change has reached.
6. Comments explain the code as it is. History and measurements go here, not in the code.

## 3. Sources

| What | Where |
|---|---|
| Original AWG experiment classes and `ExperimentAWG` | `main` = first commit `ac2b08f` (2025-04-08, Drive snapshot). Untouched on `main` since. |
| Original Tektronix driver | `ac2b08f:src/Physical/FrequencyGenerator/FrequencyGeneratorTektronixAWG.m`. `main`'s copy (moved to `src/Physical/SignalGenerator/` in `3ed0bb2`) is byte-identical; what `3ed0bb2` changed is the **base class** (`SignalGenerator`, 5-argument constructor), so on `main` the driver most likely does not construct. |
| Current code | `setup-7` at `cab337c` = this branch's starting point. |

How the current code got here (git):
- The whole overhaul arrived as **one commit**, `ddc1b29` (2026-11-25, the Drive sync). Git cannot
  separate overhaul edits from lab-member edits inside it; comments and the lab-only class
  `AWGPulsedDynamicalDecoupling` help attribute them (see the compare files).
- After that, on this repo: `64898a4` (R2026b: `useVisadev = true` by default), `8155b47` (Pulse
  Streamer without Java), `f57b89b` (2026-11-26: **`useSequenceWalk` and `newOrderEveryAverage`
  made the default** in ESR, pulsed ESR, Rabi, Ramsey, Echo; on the Drive, walk was opt-in), and
  plot/fit-window commits (`0de3995`, `abef1ed`).

Caveats:
- `main`'s shared architecture (SignalGenerator) differs from the Drive's, which this branch runs.
  The original AWG classes are a reference for how the code worked, read against the Drive-era
  core they were written for.
- Lab-member edits found so far: Yarden's `RoundDurationByFrequencies` gcd fix in `ExperimentAWG`
  (26.8.26), Yarden and Matityahu's base-class edits (01/2026, "use only channel 2 of the
  synthHD") which also reach the AWG because it reports two channels, rotem's 18.4.21 time-tagger
  lines (already in the original). Likely lab edits, unsigned: `smallDelay`, the
  `balancedSequence` branches, `{'MW','MW2'}` for two channels, the Echo gate
  `2*tau*cycles + 2*halfPi`. All are kept unless section 7 says otherwise.

## 4. Scope

In scope (what setup 7 runs, per `Setup 7/experiments/runScriptBasicExpAWG.m`):

| File | Original lines | Current lines (code / comment) |
|---|---|---|
| `src/Physical/FrequencyGenerator/FrequencyGeneratorTektronixAWG.m` | 834 | 2095 (1381 / 566) |
| `src/Physical/FrequencyGenerator/FrequencyGeneratorTektronixAWGDummy.m` | 589 | 589 (unchanged) |
| `src/Experiment/ExperimentAWG.m` | 254 | 265 |
| `src/Experiment/Experiments/AWGExpESR.m` | 401 | 1791 (990 / 660) |
| `src/Experiment/Experiments/AWGExpESRPulsed.m` | (new) | 1490 |
| `src/Experiment/Experiments/AWGExpRabi.m` | 326 | 1227 (736 / 400) |
| `src/Experiment/Experiments/AWGExpRamsey.m` | 304 | 841 |
| `src/Experiment/Experiments/AWGExpEcho.m` | 377 | 971 |
| `src/Experiment/Experiments/AWGExpT1.m` | 294 | 871 |
| Walk helpers in `Setup 7/functions/` (`walkReduce`, `walkUnscramble`, `ratioAcrossAverages`, `esrWindowPick`, `esrSafeInit`) | (new) | |

Out of scope for now (from the 2026-11-27 speed review, handled later): Pulse Streamer transport,
digitizer read path, stage, Helmholtz coils, GUI, fits.

Must keep working without being rebuilt: the other AWG classes (SpinLock, sensing, Ico, NAME,
GIA and digitizer calibrations) use the original driver API: `AddWaveformByFunction`,
`AddSequence` (3 args), `LoadWaveform`, `LoadSequence`, `ResetStoredData`, `assignSequence`,
`assignWaveform`, `Run`, `setAmplitude`, `ChangeSampleRate`, `MaxNormPowerAllowed`,
`workChannels`, `SampleRate`, `minWaveformDuration`, `TRIG_DURATION`, `MIN_WAVEFORM_LENGTH`,
`MAX_SAMPLE_RATE`. The level-4 calibrations (`awgFgenTone`, `calibResonator`, `scopeProbe`) use the
driver's FGEN mode through `setValue('mode', ...)`, raw commands and `invalidateLoaded`.

## 5. Original vs current

### 5.1 The original design (`ac2b08f`), read first-hand

**Driver** (`FrequencyGeneratorTektronixAWG`, 834 lines):
- Transport: the legacy `visa('ni', ...)` object with 50 MB buffers. Every `sendCommand` is an
  `fwrite`, then a 5 ms busy-wait (`COMM_DELAY`), then a wait for `TransferStatus = 'idle'`.
- Waveforms are kept in MATLAB (`obj.waveforms`, a cell of float vectors in [-1, 1]) and uploaded
  by `LoadWaveform`: delete all, then per waveform `delete` + `new` + header + float32 data + `*WAI`.
- Sequences are kept as `obj.sequences` (cells of waveform indices, repeats, trigger flags) and
  uploaded by `LoadSequence`: delete all, then per sequence `delete` + `new`, three commands per
  step (`tasset`, `rcount`, `winput`), and a final `goto first`. So every uploaded sequence already
  loops back to its first step.
- `Run`: `*OPC?`, `pause(0.3)`, `run:immediate`, `*OPC?`, `pause(0.5)`, then `waitForRunning`,
  which never actually waited (`~query(...)` on a text reply is always false).
- Function-generator (FGEN) mode is a separate path (`createCommand`): frequency, amplitude, phase,
  output, mode.
- `Reset` at construction: `*RST`, sample rate 16 GS/s, channel 1 on, stored data cleared.

**`ExperimentAWG`** (254 lines): shared properties (`nChannels`, `amplitude` with
`amplitudeDiff`, `timeDelay`, `frequency`, pi times), `channelsDifference` (the two-channel delay
split into whole samples plus a sub-sample phase), `RoundDurationByFrequencies`, Euler-angle
helpers. No acquisition logic: every experiment class does its own.

**Experiments, original Rabi as the pattern** (`AWGExpRabi`, 326 lines):
- Pulse Streamer sequence per repeat: AWG trigger, MW gate (length tau), last delay, detection,
  laser initialisation, and a reference half (balanced or not).
- `LoadAWG` builds the MW pulse from reusable pieces: a zero lead-in (`initZero`, carries the
  inter-channel delay), a 0.2 us cosine (`constStep`) repeated `floor(tau/0.2)` times, and a
  residue waveform for the remainder. Taus whose residue is within 1% of an existing residue
  waveform are snapped onto it, and duplicates are removed. Then **one AWG sequence per tau per
  channel**: `[initZero, constStep x n, residue]` with the trigger wait on the first step.
- `perform`, for every tau in a fresh random order each average: `pg.changeSequence` (MW gate,
  and last delay if `constantTime`), `assignSequence` per channel (this **stops** playback), `Run`
  (0.8 s of pauses + arm), `pause(1)`, then `getRawData` (one `pg.run` of `repeats` shots) and
  `processData`. Up to 10 retries per point.
- Original ESR: per frequency, assign that frequency's 3-step sequence (a ~1 us seamless burst
  looped through detection + initialisation), `Run`, one `pg.run`, `processData`.
- So the per-point cost was dominated by fixed waits and the re-arm, and the load cost by the
  per-step SCPI commands (three per step, 5 ms delay each).

### 5.2 The current design (`cab337c`)

**Driver** (2095 lines):
- An `io*` layer that switches between `visadev` (default since `64898a4`) and legacy `visa`.
- Uploads: one binary-block message per waveform, sequence steps batched with `;:`, a single
  `*WAI` with up to 600 s settle per load, the SCPI error queue read after each load, timed-out
  queries flush the input buffer.
- `Run`: `*OPC?`, `run:immediate`, then a real `RSTate?` wait (up to 120 s). `EnsureRunning`
  (query, re-arm only if stopped), `jumpToStep` (forced jump), knobs (`commDelayTime`,
  `armWithoutChecking`, `jumpSettleTime`, `skipRedundantDeletes`), a load cache
  (`isAlreadyLoaded`/`markLoaded`/`getLoadedCache`/`invalidateLoaded`), a progress reporter, timing
  counters.
- No original method was removed. Several original methods have no callers at all (section 6.3).

**Walk mode** (the essential invention), as implemented in each class:
- **One AWG sequence per channel.** Every sweep point is a consecutive block built from the same
  waveform pieces as the classic path. The first step of each block waits for a trigger, the rest
  play straight through, and the last step of the sequence goes back to the first. One trigger
  plays one point and leaves the sequencer on the next block.
- The block order is a random permutation (`walkOrder`), so slow drift does not turn into a trend
  along the sweep; the data are mapped back with it. One or more **warm-up blocks** start each pass
  and their reads are discarded.
- **Passes per `pg.run`**: one `pg.run` fires `(points + warm-up) x passes` triggers and the digitizer
  returns all the windows at once. The number of passes is limited by the digitizer
  (`maxDigitizerSegments`).
- **`resyncEveryPass`**: stop + `Run` before every `pg.run`, so each one is known to start on block 1.
- **`newOrderEveryAverage`**: before every average after the first, a new random order is drawn
  and only the sequence is re-uploaded (waveforms stay) and re-armed.
- **Reduction**: `walkReduce` reproduces `processData` on the whole average; `ratioAcrossAverages`
  publishes the ratio.
- **Load cache** (Rabi, pulsed ESR, ESR): a fingerprint of the settings that decide the upload;
  on a hit the upload is skipped and the sequence re-assigned and armed.
- Physics decision walk makes: the Pulse Streamer cannot change between blocks, so the **MW gate is
  fixed** at the longest point; the AWG waveform defines the pulse. Validated in the lab: Rabi
  `walkAudit` 98% +- 1.7% of classic contrast; Ramsey `ramseyGateTest` 106% +- 5% and
  `walkAuditDecompose` 102% +- 4.1%; Echo `echoGateTest` harmless to 240 us of excess gate (at the
  17% level). T1 has no walk (it arms once per average, which is fine).

**Where it lives**: `ExperimentAWG` gained almost nothing (`seamlessCycles` and Yarden's fix).
Every piece of walk machinery is **copied into each class**: walk properties and setters,
`choosePassesPerRun`, the walk block of `prepare`, `uploadWalkSequence`, `newWalkOrderIfAsked`,
`performWalk`, `walkReduceOptions*`, `channelPhaseRadians` (identical in four classes), the ratio
publishing, and the cache (Rabi and pulsed ESR). The copies have drifted (section 6.2). Pulsed ESR
is about 470 lines of copied walk/cache code, 335 of plotting and only about 300 genuinely pulsed.
ESR also carries modes that its own comments record as failures: jump mode and FGEN mode
(diagnostics only). Four full forks of ESR exist (`AWGExpESR_gapAom` in `src`, and `darkGap`,
`shiftedMW`, `shiftedMW_new` in `Setup 7/functions/classes`), each with its own copy of all of it.

## 6. What the comparison found

Checked against the code by me unless marked *(reviewer, unchecked)*.

### 6.1 Bugs and risks

Data-affecting:
1. **Echo truncates zero-step counts** (`fix()` at `AWGExpEcho.m:572` classic, `:662` walk; also in
   the original). After `tau = ceil(tau/base)*base` the count comes out as k - 1e-15 and `fix` makes
   it k - 1, so the free evolution is `2*cycles*base` short while the x axis shows the requested
   tau. Re-run here: run-script XY8 list at 2820.6 MHz, 7 of 94 taus short by 2.4 us; at 2766 MHz,
   16 of 94. Fix: `round()`.
2. **Echo's walk gate is built before `LoadAWG` rounds tau up** (gate at `:309` from `max(tau)`,
   rounding at `:473`), so the longest point's gate can be short by up to `2*cycles*base`.
3. **Ramsey, Echo, T1 have no `set.tau`**, so changing only tau does not raise `changeFlag`, and the
   AWG is only reloaded on `changeFlag`: a new list of the same length can play the old taus under
   the new labels.
4. **ESR reloads only on `changeFlag`** (`AWGExpESR.m:711`, from the original), and walk never
   re-assigns its sequence: after another experiment has used the AWG, a re-run plays whatever is
   loaded. Same family as 3.
5. **Rabi and Ramsey build the gate from `tau(end)`, not `max(tau)`** (`AWGExpRabi.m:243`): an unsorted
   list truncates pulses silently in walk.
6. **Ramsey/Echo walk with `doubleMeasurement = false`**: each block carries two triggers but a
   repeat fires one, so taus get scrambled *(reviewer, unchecked)*.
7. **T1 `alternateSignal` has the opposite sign from the original** while its comment says the
   orientation was kept *(reviewer, unchecked)*.
8. **CW ESR burst overhangs the reference window** by about 36 us (burst = detection + json laser
   init, gap 10 us), so the reference relies on MW-switch isolation *(reviewer; overhang certain,
   contamination unknown)*. **Decided:** `mwPadding` = 5 µs, phase 4 (section 9).
9. **ESR `timeDelay` sign**: both signs delay channel 1 (original too; dormant at `timeDelay = 0`)
   *(reviewer, unchecked)*.

Robustness:
10. Only Rabi turns the AWG outputs back on every run; the others rely on `setup7Session` setting
    `awg.keepOn = true` (a declared stopgap).
11. Classic ESR calls `EnsureRunning` after re-assigning (the original called `Run`); the overhaul's
    own later note says the state query can answer before the switch has stopped the AWG.
12. Pulsed ESR sets `referenceDetectionDuration` on every prepare (`AWGExpESRPulsed.m:662`), which
    can raise `changeFlag` and pop a spurious "parameters changed" dialog on resume.
13. Driver: `sendCommand`'s error path calls `sendError`, which the `FrequencyGenerator` hierarchy
    does not have (only `EventSender` does), so the real error is replaced by "unrecognized method".
14. Driver: `set.waveforms` builds its error message from an undefined `t` (`:1195`, original too).
15. Driver: the load cache is not invalidated at the start of an upload, on a sample-rate change or
    on a mode change; `LoadSequence` deletes all sequences without stopping first; `waitForRunning`
    treats a NaN reply as armed *(reviewer, partly unchecked)*.

### 6.2 Drift between the copies

- Digitizer ceiling: Rabi 5000, Ramsey/Echo 32000, pulsed ESR 32000 scaled by window length, ESR
  `passesPerRun = 1` fixed.
- Only Echo and pulsed ESR clamp `passesPerRun` to repeats and cap the run length; Rabi and ESR have
  no sequence-step limit check.
- ESR assigns walk sequences to output `chan` instead of `activeChannels(chan)` (`:1054`, `:1336`).

### 6.3 Dead or superseded code

- Driver methods with no callers (grep-proven): `CheckMinTimeFotReapets` (needs the Symbolic Math
  Toolbox), `AddWaveformByDuration`, `AddWaveformByDurationPhaseModulationSpinLock`, `getWaveform`,
  `getSequence`, `setRunMode` and its constants, `TRIG_SOURCE`, the `Vpp` and private `mode`
  properties. Everything behind legacy `visa` is dead on R2026b.
- ESR: jump mode and FGEN mode (diagnostics only, recorded as failures), unused options
  (`armCheckEvery`, `walkCompactSteps`, `burstTargetDuration`, `temp`, `mode`, `calculatePhase`),
  about 340 lines of property essays.
- Rabi: `expectedSequenceCount`, `totalZero`, `smallOnDelay`/`smallOffDelay` (only in the
  fingerprint), `dontLoadAWG` (superseded by the cache, breaks walk), the time-tagger block.
- `awgExpPreflight` has no callers and assumes the classic path.
- `FrequencyGeneratorTektronixAWGDummy` is a copy of the original driver: it supports neither walk
  mode nor anything added since, so nothing AWG-related can be run offline today.

## 7. Target design (proposal, awaiting approval)

Three layers, each with one job.

**Driver** (`FrequencyGeneratorTektronixAWG`), visadev only:
- Session opened once and kept across runs; `disconnect` switches outputs off unless `keepOn`, but
  does not delete the session.
- Four protected I/O primitives (write text, write binary block, query, set timeout). Everything
  else is built on them, so the dummy can replace only these.
- Building API unchanged (names and arguments the other AWG classes use), validating only the
  newly added item (removes the O(n^2) re-check: about 5 s per Ramsey load).
- Uploads batched as now; the load cache invalidated automatically at the start of every upload
  and on sample-rate or mode changes; `LoadSequence` stops the AWG first.
- Run control: `Run`, `Stop`, `runState`, `sequencerStep` (`SCSTep?`: the step a parked
  sequencer waits on, 13 ms; measured, the manual says otherwise, see 11.1), `assignSequence`,
  `assignWaveform`. No forced jumps (11.1: ~0.6 s each).
- FGEN mode kept (`setValue('mode', ...)`, raw commands) for the level-4 calibrations.
- Instrumentation: command count and a small timing struct. No commDelay, jump knobs or legacy
  transport.

**Dummy**: a subclass of the driver that overrides only the I/O primitives with an in-memory SCPI
model: it validates uploads, tracks run state and sequencer step, and records which block played on
each trigger. With a dummy detector that returns a signal depending on the block played, walk
ordering, unscrambling, retries and the cache can be tested end to end here, without the lab.

**`ExperimentAWG`: one shared walk engine.** Each experiment supplies only its physics:
- its Pulse Streamer sequence for one repeat (with the gate fixed for walk);
- its waveform pieces and, for each sweep point, its AWG block (steps, repeats, trigger flags),
  used by both walk and classic;
- the settings that decide the upload (for the cache fingerprint);
- detection windows per repeat and triggers per block (asserted to match).

The base class provides, once: an `ensureAwgLoaded` called on **every** prepare (fingerprint
including the class name, a cheap instrument check, load or re-assign, outputs and amplitude always
set; this fixes bugs 3, 4 and 10); the walk sequence builder (warm-up, loop back, step-limit check,
merging adjacent identical zero steps); passes per run from one digitizer budget; `performWalk`
(resync policy, retries, unscramble, reduce, publish, tracking); `performClassic` (always `Run`
after an assign); `channelPhase`.

**Experiment classes**: ESR (CW), pulsed ESR, Rabi, Ramsey, Echo on the walk engine, each a few
hundred lines; T1 keeps its arm-once-per-average path. Plotting that is specific to a class moves
out of the class file.

**Speed items folded in** (from the 2026-11-27 review): session kept open; O(n) validation; one
digitizer budget (Rabi gets the 32000 the others already use); a load cache for every walk class
(Ramsey re-uploads ~650 waveforms per run today); Echo zero-step merging (XY8 block 52 -> 38
steps) together with the `round()` fix; a per-pass position check instead of a blind re-arm:
after each `pg.run`, `SCSTep?` (13 ms) must read block 1's first step. If it does, the next
pass starts without re-arming; if not, the pass is discarded, the AWG stopped and re-armed, and
the pass redone. This replaces stop + `Run` before every pass (100-450 ms measured) and also
checks that each pass got exactly its triggers (11.1).

## 8. Work plan

1. Driver + dummy, with offline tests (uploads, cache, run state, sequencer model).
   **Done offline 2026-11-28** (section 10). `labDriverCheck` on the lab PC, two runs on
   2026-11-28: transport, upload, arm and `EnsureRunning` pass. `SCSTep?` names the parked step,
   and a forced jump works but takes ~0.6 s (11.1). A third run measures the step-query timeline
   and the jump's landing time.
2. `ExperimentAWG` walk engine.
3. Rabi on the engine first (simplest blocks). **Golden test**: for the same settings, the new
   class must upload the same waveform samples and sequence steps and build the same Pulse
   Streamer sequence as the current class, except where section 7 lists an intended change.
4. ESR and pulsed ESR, same golden test.
5. Ramsey, Echo, T1.
6. Call sites: run scripts, `setup7Session`, calibrations, diagnostics that still apply.
7. Lab: the run script cell by cell against earlier results, with a per-`pg.run` time breakdown.

## 9. Decisions and open questions

Decisions (user, 2026-11-28):
- Rebuild from the original code on `awg-rebuild`; walk mode mandatory. Design in section 7
  approved; phase 1 started.
- Documents live in `Setup 7/md/` (one folder for all such records).
- ESR jump mode and FGEN-inside-ESR: **dropped**. (FGEN mode stays in the driver for the level-4
  calibrations.)
- `AWGExpHelmholtzAlignment`: **delete** (no calibration in `Setup 7/` uses it; checked: no `.m`
  file references it). With it go ESR's `mirrorSweepAround` and the classic-only paths it needed.
- ESR forks `AWGExpESR_gapAom`, `AWGExpESR_darkGap`, `AWGExpESR_shiftedMW`,
  `AWGExpESR_shiftedMW_new`: **delete**.
- Visit order: the requirement is **a new random order every average**; whichever implementation
  is faster. Plan: measure both on the lab PC (re-upload + arm per average, against K orders
  pre-loaded in one sequence) and keep the faster.
- Diagnostics: **keep only those that still apply** to the new code.
- A guide for writing new AWG experiment classes is wanted (`Setup 7/md/AWG_EXPERIMENT_GUIDE.md`):
  what a new class must contain to work on the walk engine, so a separate session can build one
  from the guide plus an experiment idea. Written once the engine exists (phase 3), with Rabi as
  the worked example.
- Jump mode: the user is open to it again if rebuilt from scratch and done right. Assessment in
  11.1: correct is possible, but at the measured ~0.6 s per jump it is far slower than walk.
  Walk stays the only fast mode unless lab run 3 shows the jump itself is fast.
- CW ESR padding (6.1 item 8), decided 2026-11-28 (user: "pick the setting you think is good"),
  to be built in phase 4:
  - A new ESR property `mwPadding`, in µs, **default 5**. The AWG burst becomes
    `detectionDuration + mwPadding`, rounded to whole looped segments as now.
    `laserInitializationDuration` no longer affects CW ESR.
  - `prepare` uses `min(mwPadding, delayBetweenDetections - 2)`, never below 1 µs, and prints it
    when it differs from the setting. That keeps at least 2 µs between the burst's end and the
    reference window, more than the 1.40 µs trigger lead (`onDelay1` of the AWG's trigger in
    `setupInfo.json`, which `fixDelays` applies) plus the segment rounding. With Setup 7's 10 µs
    gap, the 5 µs default is unchanged.
  - The burst is then at most `detectionDuration + gap - 2`, shorter than one repeat
    (`2*(detectionDuration + gap)`), so the AWG can never miss a trigger. `esrSafeInit`'s cap is
    not needed for CW ESR any more.
  - Golden diffs this causes, which are intended: the burst repeat counts in `esr_zero_field`,
    `esr_with_field` and `esr_narrow`. Pulsed ESR keeps its real laser initialisation.
  - Lab check: one CW ESR before and after. The signal trace should not change, since the switch
    sets the MW at the NVs. The reference may lose part of its small dip if switch leakage
    contributed.

Open questions: none at the moment.

CW ESR padding, background to the decision above:

   *Asked: does it need a calibration like the pulsed one?* No. The pulsed value is physics (how
   long the laser takes to repolarise the NVs, measured by `calibDetectionWindow`). The CW
   padding is a timing margin. The MW switch sets when MW reaches the NVs: open exactly for the
   signal window (`awgFgenBringUp` showed the switches gate: with them never driven the spectrum
   is flat). The AWG burst only has to (a) still be playing when the switch closes, and (b) stop
   before the reference window opens one gap later and before the next trigger. The trigger is
   sent 1.40 µs early to cover the AWG's own delay (`onDelay1`), so the burst starts at the
   window, and it is rounded to whole looped segments of ~0.16-0.25 µs. So anything from ~1 µs
   up to (gap − 2 µs) works. With the 10 µs gap, 5 µs sits in the middle, and it is what
   `esrRefDipScan` already used.
   The lab check is one ESR before and after: the signal trace should not change.

   *History:* the burst length `detectionDuration + laserInitializationDuration` comes from an
   older CW sequence, still commented out in the original (`ac2b08f`, `AWGExpESR` lines 149-153),
   where the MW was on for `laserInitializationDuration` before the detection window. The active
   sequence in the original already opens MW and detector together, but kept the burst formula,
   so the field became padding there. It was harmless while it held 10 us (= the gap);
   `loadJsonParams('all')` now copies the pulsed 46 us into it.

## 10. Change log (against the original code)

### Phase 1: driver, dummy, offline test bench (2026-11-28)

**New layout of the driver** (`src/Physical/FrequencyGenerator/`):

| File | What |
|---|---|
| `FrequencyGeneratorTektronixAWGBase.m` (new, abstract) | All behaviour: building, uploading, running, cache, FGEN commands, progress. Talks to the instrument only through ten protected `io*` methods. |
| `FrequencyGeneratorTektronixAWG.m` (rewritten) | The real instrument: `TYPE`, the `io*` methods on `visadev`, `getInstance`. |
| `FrequencyGeneratorTektronixAWGDummy.m` (rewritten) | Offline: the same base, `io*` methods on `AwgScpiModel`. Was a 2025 copy of the original driver that supported nothing added since. |
| `AwgScpiModel.m` (new) | In-memory AWG70002A: the SCPI subset used here, waveform and sequence lists, assignment, run state, sequencer position, error queue; `trigger()` plays one block. |

**Changes against the original driver, and why:**

| # | Change | Why | Data impact |
|---|---|---|---|
| D1 | `visadev` only; legacy `visa()`, `fwrite`, `EOIMode`, `TransferStatus` waits gone | R2026b; the overhaul had already made visadev the default (`64898a4`) | none |
| D2 | No delay after each write (original: 5 ms busy-wait, `COMM_DELAY`) | it existed for the legacy interface; the overhaul already ran with 0 | none |
| D3 | `Run` without the original's 0.8 s of `pause`; waits on `*OPC?` then on the run state, which the original never actually waited for (`~query(...)` on text is always false) | speed; correctness | none |
| D4 | Uploads batched: one message per 40 commands (`;:`), one binary block per waveform, all `wlist:waveform:new` before the data, stop + delete sequences + delete waveforms first, one `*OPC?` wait per load, error queue read after each load | speed (the overhaul's batching, plus the `new` commands batched too) | none (identical instrument state, checked offline) |
| D5 | The VISA session stays open between runs; `disconnect` only switches outputs off (unless `keepOn`); a failed write reopens once and retries | the session used to be deleted at every run's end and rebuilt at the next | none |
| D6 | Adding a waveform checks only the new one (O(n), was O(n^2): every stored waveform re-checked on every append) | ~5 s per Ramsey load -> 12 ms for 650 appends (measured offline) | none |
| D7 | Load cache cleared by every upload, `ResetStoredData`, a sample-rate change and a mode change | the overhaul's cache could survive all of these (a stale hit plays the wrong sequence) | prevents wrong data |
| D8 | New: `Stop`, `runState`, `sequencerStep` (`SOURce:SCSTep?`, probed once, remembered), `query` | the walk engine's per-pass position check (phase 2; works as measured in 11.1, D15) | none |
| D9 | Trigger-wait steps must have repeat count 1: checked in `AddSequence` (was in the upload) | fail at build time, not mid-upload | none |
| D10 | `waitForRunning` treats a non-numeric reply as not armed (was: armed) | correctness | none |
| D11 | Error paths: no call to the non-existent `sendError`; the error message no longer uses an undefined variable; `range()` (Statistics Toolbox) no longer needed | the original driver could not even construct on a PC without that toolbox | none |
| D12 | Removed, no callers (grep): `CheckMinTimeFotReapets`, `AddWaveformByDuration`, `AddWaveformByDurationPhaseModulationSpinLock`, `getWaveform`, `getSequence`, `setRunMode`, `TRIG_SOURCE`, `Vpp`; overhaul knobs `commDelayTime`, `useVisadev`, `skipRedundantDeletes`, `armWithoutChecking`, `jumpSettleTime`, `jumpToStep`, `getResource`/`setResource`, `printInstrumentation`, the long load report; `AddSequence`'s debug plot (argument still accepted) | clutter | none |
| D13 | Kept as they were, deliberately: `minWaveformDuration` = `ceil((1/SR*2400)*SR)/SR`, which is 2400 or 2401 samples depending on floating-point rounding, and `ChangeSampleRate`'s 1 Hz downward search (which lands a few Hz above the exact rate) | an exact version changed Rabi and Echo uploads by 1-4 samples (Echo pulse areas by up to ~0.5%); phase 1 must not change uploads. To revisit in phase 3/5 with the experiments, where it can be judged | none |

After the first lab run (2026-11-28), from the programmer manual (AWG70000, 077-1452-00):

| # | Change | Why | Data impact |
|---|---|---|---|
| D14 | `sequencerStep` reads the reply as a string (a step, `END`, or `<subsequence>,<step>`; quotes stripped) and returns it with the raw reply; `stepQuerySupported` can be reset. The model accepts `JUMP:FORCe FIRSt/CURRent/LAST/END/<n>` (p. 2-265; all channels on the same sequence jump) and stores `SLISt:SEQuence:EVENt:JTIMing` (p. 2-225) | the first lab run read `SCSTep?` as unanswered (a quoted `"1"` reads as NaN) | none |
| D15 | After the second lab run, the model does what the instrument did, not what the manual says: `SCSTep?` answers the parked step as a quoted string (`"1"`; `"0"` when stopped), a new sequence's jump timing is `IMM`, and a jump with timing `END` does not land while parked. `labDriverCheck` check 5 reads only parked steps and adds a step-query timeline and jump landing times | the model must match the instrument the engine will rely on | none |

**Removed with the user's decision:** `AWGExpESR_gapAom`, `AWGExpHelmholtzAlignment`, and
`Setup 7/functions/classes/` (`AWGExpESR_darkGap`, `AWGExpESR_shiftedMW`, `AWGExpESR_shiftedMW_new`).

**Other files:** `setup7Session` no longer sets the removed knobs (only `keepOn`).

**Broken until phase 6 (diagnostics that use removed knobs or deleted classes):**
`awgTransportBench`, `awgSpeedCheck`, `rabiStageTimer`, `rabiTimingProbe`, `esrJumpValidate`,
`esrGapPowerScan`, `esrRefDipScan`. Phase 6 keeps only the diagnostics that still apply.

**Found along the way (not changed yet):**
- The calibration json sets `MWChannel = ["MW", "MW2"]`, so `nChannels = 1` fails in
  `prepare` (a pulse with a cell for a channel name) unless `MWChannel` is set to one name.
- Rabi's walk gate comes from `tau(end)` before `LoadAWG` snaps the taus: on the run script's
  fine Rabi the gate is 0.372 us and the longest pulse 0.374 us. The 0.05 us `lastDelay`, which
  keeps the MW switch open, covers it (6.1 item 5).

### Offline test bench (`Setup 7/tests/awg/`)

| File | What |
|---|---|
| `awgTestSetup.m` | The setup's objects on dummy hardware (as `mainOffline`, no GUI, no coils) with `AwgSimDetector`. |
| `AwgSimDetector.m` | Photodiode stand-in: replays the pulse generator's sequence, triggers the AWG model on every `trigger` pulse, returns one value per detection window that depends on what the AWG just played. |
| `awgGoldenConfigs.m` | 12 configurations from the run script: 3 CW ESR, pulsed ESR, 4 Rabi (coarse, fine, one channel on MW2, classic), Ramsey, Echo Hahn and XY8, T1. |
| `awgRunConfig.m` | Construct, `loadJsonParams`, apply settings, run. |
| `awgGoldenRecord.m` | What a run set up, independent of how the class is written: sweep values, pulse-generator sequence, instrument settings, and per sweep point and channel the AWG content (steps and sample statistics). |
| `golden/*.mat` | The records of the **pre-rebuild** code (cab337c driver + classes), 236 KB. |
| `captureGoldens.m` + `legacy/` | How the goldens were made: the cab337c driver with its transport replaced by `AwgScpiModel`, and a `range()` stand-in. Run once; kept until the rebuild is done. `legacy/` must never be on the path outside `captureGoldens` (it shadows the real dummy driver and `range`); `matlabUpgradeCheck` skips it. |
| `compareGoldens.m`, `awgCompareRecords.m` | Run every configuration on the current code and list the differences from its golden. |
| `testAwgDriver.m` | 11 unit tests of the driver on the dummy. |
| `labDriverCheck.m` | For the lab PC (see section 11). |

How to run (fresh MATLAB each; this PC has R2026b without toolboxes, which is enough):

    cd 'Setup 7/tests/awg'
    matlab -batch "testAwgDriver"
    matlab -batch "compareGoldens"

## 11. Verification status

| What | Offline (this PC) | Lab PC |
|---|---|---|
| Phase 1 driver: unit tests | 11/11 pass | - |
| Phase 1 driver with today's classes: identical uploads, pulse-generator sequences and settings for all 12 golden configurations | 12/12 identical | - |
| Real transport (`visadev` I/O methods) | cannot be tested here | **`labDriverCheck` 2026-11-28: pass** (driver class, upload arrives, empty error queue, arms to state 1, `EnsureRunning` does not re-arm). Numbers in 11.1 |
| Sequencer position and forced jumps (`labDriverCheck` check 5) | runs end to end on the model (the dummy pulse generator does not trigger the model, so its checks fail offline by design) | **run 2: `SCSTep?` names the parked step; the jump lands with timing IMM, not END, ~0.6 s to `*OPC?`** (11.1). Run 3 pending: step-query timeline, jump landing time |
| A real run on the new driver | - | the run script's cells, compared with earlier results |

### 11.1 Lab results: position, jumps, and why the overhaul's jump mode failed

`labDriverCheck` on the lab PC, 2026-11-28, two runs:

| Measure | Run 1 | Run 2 |
|---|---|---|
| Small upload (2 waveforms + 1 sequence of 4 steps) | 58 ms | 59 ms |
| Arm (`Run` after `Stop`), 5 tries | 437, 227, 175, 97, 97 ms | 297, 98, 95, 107, 105 ms |
| `EnsureRunning` on an armed AWG | 6 ms | 6 ms |
| 650 x 2400-sample upload (Ramsey-sized, 6 MB) | 0.86 s | 0.94 s |
| `SOURce1:SCSTep?` while armed | not a number (raw not printed) | `"1"`: a quoted step |
| Jump timing of a new sequence | - | `IMM` |
| `JUMP:FORCe FIRST` + `*OPC?` | - | 614 ms (IMM), 631 ms (END) |

Run 2's step readings, taken 50 ms after each trigger on blocks of a short trigger step and a
0.3 s step:

| | Read | Means |
|---|---|---|
| Control: three triggers | [1 3 1] | triggers walk the blocks 1, 2, 1 |
| IMM: trigger, (park), jump, trigger | [1 1 1] | after the jump: on step 1, waiting (run state 1) |
| END: trigger, (park), jump, trigger | [1 3 3] | after the jump: still on step 3; it never landed |

**`SCSTep?` names the parked step.** The manual (p. 2-273) says it reads 0 while waiting for
a trigger. This instrument instead answers with the step it is parked on, as a quoted string
(`"1"`), which is why run 1's `str2double` read NaN. Fifty ms after a trigger it read the
block's first step (1, 3), never the 0.3 s step being played (2, 4). Either it names the
block's waiting step even while playing, or a trigger takes more than 50 ms to show. Run 3's
timeline probe tells which. Read once the AWG is parked, it is unambiguous either way: armed
gives 1, parked on block 2 gives 3. That gives walk mode a per-pass position check for 13 ms.

**`JUMP:FORCe FIRST` works with jump timing `IMMediate`, the default for a new sequence.** A
parked sequencer goes to step 1 and waits for its trigger instead of starting block 1 by itself.
With `END` it never lands while parked: it waits for the end of a step that has not started.
But the jump takes about 0.6 s until `*OPC?` reports it done, against about 0.1 s for stop +
`Run`. As a reset before each pass it loses to stop + `Run`.

**Why the overhaul's jump mode gave scrambled spectra (very likely).** It jumped before every
ESR point and then triggered after `jumpSettleTime`: 10 ms by default. `esrJumpValidate` swept
0, 2, 5, 10, 20 and 50 ms, and all failed. The overhaul's measured "~3 ms" per jump timed only
the write, not the jump. Its own notes say the earlier runs that looked fine had a ~1.2 s
`RSTate?` query sitting after the jump, and that "every settle time would pass" with the
per-point arm check on, which costs the same ~1.2 s. Everything fits a jump that needs about
0.6 s. Every wait it tried was shorter, so most points were measured on the previous point's
frequency. In a random order that scrambles the spectrum (correlation +0.04). Jump timing was
not the cause: a new sequence jumps `IMMediate` by default. (The 0.6 s could be a slow `*OPC?`
rather than a slow jump; run 3 polls `SCSTep?` to tell when the jump actually lands.)

**What walk mode takes from this (phase 2).**
- After every pass (`pg.run`), read `SCSTep?`. Parked on block 1's first step means the pass
  received exactly the triggers it should, so it is aligned, and the next pass needs no re-arm.
  Anywhere else means a trigger was lost or extra: discard the pass, stop + `Run`, redo it. This
  replaces today's blind stop + `Run` before every pass (100-450 ms) with a 13 ms check that
  also verifies the data.
- Stop + `Run` stays at the start of every average, where the new random order is uploaded
  anyway.
- Jumps are not used.

**Jump mode, if rebuilt.** The user is open to it if it is done properly (2026-11-28). Done right
means: one sequence holding every point's block, with both channels as two tracks of the same
sequence so they jump together (the overhaul jumped each channel separately). Each point then
needs one `JUMP:FORCe <block>` with jump timing `IMMediate`, a wait until `SCSTep?` reads that
block (a measured landing, not a guessed settle time), and then the point's `pg.run`, with
`SCSTep?` read after it as above. That is correct by construction. Its cost per point is the jump
(~0.6 s if run 3 confirms, against 0 in walk mode, where one `pg.run` covers every point) plus
one `pg.run` per point. Its gain over walk is a free new order every average (no sequence
re-upload, ~0.1-0.2 s per average). At ~0.6 s per jump it loses badly: a 50-point Rabi pays
about 30 s per average against a fraction of a second. **Recommendation: walk stays the only
fast mode.** Revisit only if run 3 shows the jump lands within a few ms and the slowness is
`*OPC?`. Even then, a jump mode that runs one `pg.run` per point only beats walk where one pass
cannot hold every point (the sequence-step or digitizer limit). Walk can split those into
sub-passes too.

**Run 3 (pending)** prints the instrument's firmware, the `SCSTep?` timeline after a trigger,
when a jump lands against when `*OPC?` returns (on long and on short steps), and `*OPC?` on an
idle instrument. Its control and jump checks read only parked steps (expected [1 3 1 3], and
[1 3] after the jump).
