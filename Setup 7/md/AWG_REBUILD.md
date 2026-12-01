# AWG rebuild (setup 7)

Running record of the clean rebuild of setup 7's AWG code: why it is being done, how, what the
original code did, what the current code does, and every change made against the original with
the reason for it. Kept up to date as the work goes; the newest state is always here.

Branch: `awg-rebuild`, cut from `setup-7` at `cab337c` (2026-11-28).

Detailed method-by-method comparisons (reference, see their headers): `awg-rebuild/compare-driver.md`,
`awg-rebuild/compare-esr-base.md`, `awg-rebuild/compare-pulsed.md`.

> **1 Dec 2026, branch `daq-father-merge`:** the code below now runs on the lab repo's
> `DAQ_father_class` design. The driver files moved from `src/Physical/FrequencyGenerator/` to
> `src/Physical/SignalGenerator/`, the Tektronix sits on that design's `FrequencyGenerator` base,
> and the setup json lists it under `signalGenerators`. Nothing the AWG or the Pulse Streamer is
> sent changed: all twelve golden configurations give the same SCPI commands, uploads and data
> as before the move. See `DAQ_MERGE_LOG.md` (same folder).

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
   16 of 94. Fix: `round()`. **Fixed in phase 5 (RE3).**
2. **Echo's walk gate is built before `LoadAWG` rounds tau up** (gate at `:309` from `max(tau)`,
   rounding at `:473`), so the longest point's gate can be short by up to `2*cycles*base`.
   **Fixed in phase 5 (RE2).**
3. **Ramsey, Echo, T1 have no `set.tau`**, so changing only tau does not raise `changeFlag`, and the
   AWG is only reloaded on `changeFlag`: a new list of the same length can play the old taus under
   the new labels. **Fixed in phase 5 (RE5).**
4. **ESR reloads only on `changeFlag`** (`AWGExpESR.m:711`, from the original), and walk never
   re-assigns its sequence: after another experiment has used the AWG, a re-run plays whatever is
   loaded. Same family as 3.
5. **Rabi and Ramsey build the gate from `tau(end)`, not `max(tau)`** (`AWGExpRabi.m:243`): an unsorted
   list truncates pulses silently in walk. **Fixed in phases 3 (R1) and 5 (RE2).**
6. **Ramsey/Echo walk with `doubleMeasurement = false`**: each block carries two triggers but a
   repeat fires one, so taus get scrambled *(reviewer, unchecked)*. **Fixed in phase 5 (RE6).**
7. **T1 `alternateSignal` has the opposite sign from the original** while its comment says the
   orientation was kept *(reviewer, unchecked)*. Checked in phase 5: true; cab337c's sign is
   kept (T1-2).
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
- `awgExpPreflight` has no callers and assumes the classic path (deleted in phase 6).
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

**`ExperimentAWG`: one shared walk engine** (built in phase 2 as `ExperimentAWGWalk`, a subclass
of `ExperimentAWG`; why in section 10, phase 2, E1). Each experiment supplies only its physics:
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
hundred lines; T1 keeps its arm-once-per-average path (built in phase 5 on the engine's classic
path instead, re-arming every point: T1-1). Plotting that is specific to a class moves
out of the class file.

**Speed items folded in** (from the 2026-11-27 review): session kept open; O(n) validation; one
digitizer budget (Rabi gets the 32000 the others already use); a load cache for every walk class
(Ramsey re-uploads ~650 waveforms per run today); Echo zero-step merging (XY8 block 52 -> 38
steps) together with the `round()` fix; a position check instead of a blind re-arm: after each
`pg.run`, before its data are stored, `SCSTep?` (13 ms) must name step 1 on every output (polled
up to 0.5 s, as the reading can trail `pg.run` by ~150 ms). If it does, the next run starts
without re-arming. If not, that run's data are discarded, the AWG stopped and re-armed, and the
run redone. This replaces stop + `Run` before every run (100-450 ms measured) and also checks that
each run got exactly its triggers (11.1).

## 8. Work plan

1. Driver + dummy, with offline tests (uploads, cache, run state, sequencer model).
   **Done 2026-11-28**: offline (section 10) and on the lab PC (`labDriverCheck`, three runs):
   transport, upload, arm and `EnsureRunning` pass; `SCSTep?` names the parked step; a forced
   jump works but takes ~0.6 s, so it is not used (11.1).
2. `ExperimentAWG` walk engine. **Done offline 2026-11-28** as `ExperimentAWGWalk` (section 10,
   phase 2): 10 engine tests on a test experiment, the 12 goldens unchanged. Tested in the lab
   with the first class on it (phase 3).
3. Rabi on the engine first (simplest blocks). **Golden test**: for the same settings, the new
   class must upload the same waveform samples and sequence steps and build the same Pulse
   Streamer sequence as the current class, except where section 7 lists an intended change.
   **Done offline 2026-11-29** (section 10, phase 3): the 4 Rabi goldens match (3 with the
   intended gate change), walk equals classic point for point; `AWGExpMwQuadrature` ported.
   Lab check pending: the run script's Rabi cells and `rabiWalkCompare`.
4. ESR and pulsed ESR, same golden test. **Done offline 2026-11-29** (section 10, phase 4): the 4
   ESR goldens match (the CW ones with the intended burst change), walk equals classic point for
   point. **Lab 2026-11-29: works** (section 10, phase 4).
5. Ramsey, Echo, T1. **Done offline 2026-11-29** (section 10, phase 5): the 4 goldens match with
   the intended changes (Echo's zero steps and gates, Ramsey's gate, the lead-in); walk equals
   classic point for point; T1's half swap reproduced on the old class and gone on the new one.
   **Lab 2026-11-29: works** (section 10, phase 5; the T1 fit fixed outside the AWG code).
6. Call sites: run scripts, `setup7Session`, calibrations, diagnostics that still apply.
   **Done offline 2026-11-29** (section 10, phase 6): `resyncEveryPass` gone from the engine
   and its 11 callers; 24 obsolete diagnostics deleted; the four Rabi-based level-4
   calibrations dry-run on the bench.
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
  is faster. **Built: re-upload the sequence (not the waveforms) before every average.** It costs
  one sequence upload plus the first arm after it, about 0.1-0.5 s per average from the lab numbers
  (a 4-step sequence uploads in 5-8 ms, the first arm after an upload takes ~0.3 s). The
  alternative, K orders in one sequence (a new order every pass at no cost per average), makes the
  sequence K times longer: a longer first upload, closer to the 16384-step limit, and a position
  check that must know which order comes next. Over a run of tens of averages the two cost about
  the same, so the simpler one was built. The per-average summary prints the cost (`new order`), so
  the lab can say whether it ever matters.
- Diagnostics: **keep only those that still apply** to the new code.
- A guide for writing new AWG experiment classes is wanted (`Setup 7/md/AWG_EXPERIMENT_GUIDE.md`):
  what a new class must contain to work on the walk engine, so a separate session can build one
  from the guide plus an experiment idea. Written once the engine exists (phase 3), with Rabi as
  the worked example.
- Jump mode: the user is open to it again if rebuilt from scratch and done right. Recommendation
  after lab run 3: **not rebuilt**. It can be made correct, but a jump takes ~0.6 s to land (measured
  by polling, not just `*OPC?`), so per point it is far slower than walk (11.1).
- CW ESR padding (6.1 item 8), decided 2026-11-28 (user: "pick the setting you think is good"),
  **built in phase 4** (ES1):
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
| D15 | After the second lab run, the model does what the instrument did, not what the manual says: `SCSTep?` answers the parked step as a quoted string (`"1"`; `"0"` when stopped), a new sequence's jump timing is `IMM`, and a jump with timing `END` (set before `Run`) does not land while parked. `labDriverCheck` check 5 reads only parked steps and adds a step-query timeline and jump landing times | the model must match the instrument the engine will rely on | none |

**Removed with the user's decision:** `AWGExpESR_gapAom`, `AWGExpHelmholtzAlignment`, and
`Setup 7/functions/classes/` (`AWGExpESR_darkGap`, `AWGExpESR_shiftedMW`, `AWGExpESR_shiftedMW_new`).

**Other files:** `setup7Session` no longer sets the removed knobs (only `keepOn`).

**Broken until phase 6 (diagnostics that use removed knobs or deleted classes):**
`awgTransportBench`, `awgSpeedCheck`, `rabiStageTimer`, `rabiTimingProbe`, `esrJumpValidate`,
`esrGapPowerScan`, `esrRefDipScan`. Phase 6 keeps only the diagnostics that still apply
(phase 6: all seven deleted).

**Found along the way (not changed yet):**
- The calibration json sets `MWChannel = ["MW", "MW2"]`, so `nChannels = 1` fails in
  `prepare` (a pulse with a cell for a channel name) unless `MWChannel` is set to one name.
- Rabi's walk gate comes from `tau(end)` before `LoadAWG` snaps the taus: on the run script's
  fine Rabi the gate is 0.372 us and the longest pulse 0.374 us. The 0.05 us `lastDelay`, which
  keeps the MW switch open, covers it (6.1 item 5).

### Phase 2: the shared walk engine (2026-11-28)

**New:** `src/Experiment/ExperimentAWGWalk.m` (abstract, about 620 lines with comments). Nothing uses it yet;
the classes move onto it in phases 3-5. A subclass implements five protected methods
(`awgLoadParts`, `buildWaveforms`, `awgBlock`, `pulseSequence`, `sweepAxis`) plus
`getTotalNumberOfParams`; optional hooks `applyPlan`, `classicPointSetup`, `publishSignal`,
`alternateSignal`. `AWG_EXPERIMENT_GUIDE.md` has the contract.

| # | Change | Why | Data impact |
|---|---|---|---|
| E1 | The engine is a subclass, `ExperimentAWGWalk < ExperimentAWG`, not code inside `ExperimentAWG` | Rabi, ESR, pulsed ESR, Ramsey and Echo each declare the walk properties under these names; MATLAB refuses a subclass that re-declares a superclass property, so putting them in `ExperimentAWG` breaks all five until migrated. As a subclass, each class moves over in its own phase, and the ~20 other AWG classes (dynamical decoupling, sensing, ...) are untouched | none |
| E2 | `ensureAwgLoaded` on **every** prepare: outputs and amplitude set every time; the load cache checked (fingerprint of the class's upload settings plus class name, outputs, amplitude, channel phase, time delay, walk, warm-up) and confirmed against the instrument (`WLISt:SIZE?`, `SLISt:SIZE?`); a hit sends nothing else (walk: assign + arm); a miss builds and uploads | bugs 3, 4, 10 and R5: reruns, restarts and runs after another experiment played whatever was loaded, or had the outputs off | prevents wrong data |
| E3 | The cache stamp accepts both fingerprints: the requested settings and the same settings after the load adjusted them (snapped sweep values). `applyPlan` restores the adjusted values on a hit | R9: Rabi's snapped taus made every second run (and every tracking re-prepare, once loads happen every prepare) miss the cache | none |
| E4 | `changeFlag` is restored after the load or cache restore adjusts the sweep values | the adjustment is not a user change; otherwise a tracking re-prepare would raise the "parameters changed" dialog at the next resume | none |
| E5 | The pulse sequence is built **after** the load | a class builds its MW gate from the sweep values as loaded: fixes R2 (Echo's gate built before the taus were rounded up) once Echo is on the engine | gate always covers the longest point |
| E6 | Position check after every `pg.run` (`SCSTep?` must name step 1 on every output, polled up to 0.5 s) **before** the run's data are stored; a failed check or any error: data discarded, `spcm.stopExperimentCount`, stop + `Run`, run redone; 5 tries, then emergency stop. `resyncEveryPass` is gone. Without a step query the engine re-arms before every run instead | 11.1: verifies alignment instead of resetting blindly, for 13 ms instead of 100-450 ms | misaligned runs can no longer enter the data |
| E7 | Every average starts on block 1: a new order (sequence re-upload + arm) when `newOrderEveryAverage`, else stop + `Run`; skipped right after a load, which just armed | a known starting point per average, also after a pause | none |
| E8 | Passes per `pg.run` from one budget: at most `repeats`, `maxDigitizerSegments` windows (32000), `maxDigitizerSamples` per input (6.1e6, photodiode only), `maxRunSeconds` (30); then spread evenly over the same number of runs (e.g. 31 repeats in 2 runs of 16, not 30 + 30) | 6.2: the copies used 5000 / 32000 / 32000 scaled / 1; the last run used to play passes nobody used | Rabi: more passes per run (5000 -> 32000 windows), fewer re-arms |
| E9 | `Experiment.prepareInternal` sizes the pulse generator and digitizer from a new protected method `pulseRepeatsPerRun` (default `repeats`; the engine returns a run of passes) | R13: walk classes committed the digitizer twice per prepare | none for every other experiment (same default) |
| E10 | The block builder checks every block (first step waits for a trigger; every block waits for the same number of triggers; repeats whole and 1 on trigger steps), drops steps that repeat 0 times, merges a step into the previous one when both play the same waveform and neither waits for a trigger, and refuses more than 16384 steps; `prepare` refuses a pulse sequence whose triggers per repeat differ from the block's | R3 (Ramsey/Echo with `doubleMeasurement` off), R10 (no step check in Rabi/ESR), R14 (zero-repeat steps); the merge is the Echo zero-step merging (XY8 52 -> 38 steps) for every class | none (same playback in fewer steps) |
| E11 | Classic mode: always `Run` after an assign; `classicPointSetup` for per-point pulse-generator changes; a point measured before a pause is not repeated | bug 11 (`EnsureRunning` could answer before the assign had stopped the AWG) | prevents wrong data |
| E12 | One `publishSignal` (ratio per window pair to `signalParam` / `signalParam2`), one `walkReduceOptions`, one `channelPhaseRadians`, and `mwGateChannels` (the switch channels from the outputs in use, so a json `MWChannel` cell no longer matters) | 5 copies each in the old classes | none |
| E13 | A one-line summary per average (runs x passes, time in `pg.run` + read, position checks, new order, retries, re-arms), kept in `walkStats` | phase 7's per-run time breakdown, and the lab measure of the position-check delay | none |
| E14 | Driver: `ResetSequences` (keep the waveforms); `markLoaded` takes several fingerprints. Model: `dropTriggers` (tests make the AWG miss chosen triggers) | E3, E7, tests | none |

**Not caught by the position check:** losing exactly a whole number of passes' worth of triggers
(for example a dead trigger line) leaves the sequencer on step 1. The data then show no contrast,
which the user sees; the check cannot.

### Phase 3: Rabi on the engine (2026-11-29)

`AWGExpRabi` is now a subclass of `ExperimentAWGWalk`: 188 lines, from 1227. It keeps the
physics (waveforms, block, pulse sequence) and drops every copy of the walk, cache, upload and
publishing code. The run-script cells and the calibrations use it unchanged (checked: every
property they set or read exists).

| # | Change | Why | Data impact |
|---|---|---|---|
| R1 | Walk MW gate = the longest tau **as loaded** (after snapping), rounded **up** to whole ns; was `tau(end)` of the requested list | 6.1 item 5 / R8: an unsorted list truncated pulses, and the snapped longest tau can exceed the requested last one (fine Rabi: 0.374 us pulse in a 0.372 us gate; `lastDelay` covered it) | gate never shorter than the longest pulse. Goldens: the only difference (`awgIntendedChanges`) |
| R2 | Passes per `pg.run` from the engine budget instead of 5000 windows | E8 | run script, coarse (100 taus, 300 repeats, 3.15 us windows): 13 runs of 24 passes (312 played) -> 4 runs of 75. Fine (33 taus, 3000 repeats): 42 runs of 73 (3066 played) -> 11 runs of 273; each old run began with a 100-450 ms re-arm |
| R3 | A reused residue is decided once per tau for all outputs | the old loop re-tested each output against the already snapped tau, so the outputs could disagree in an edge case | none in the goldens |
| R4 | Removed: `smallOnDelay`, `smallOffDelay`, `totalZero` (never used), `dontLoadAWG` (the cache does its job; it broke walk), the time-tagger end-of-average block (never true with the digitizer), the per-class cache, walk and publishing code (now the engine's) | 6.3, E1-E14 | none |
| R5 | `resyncEveryPass` is still accepted (hidden, ignored) by the engine | five calibrations and several diagnostics set it on Rabi; removed when phase 6 updates them (done: P6-1) | none |
| R6 | `AWGExpMwQuadrature` (level-4 calibration class, a Rabi subclass) overrides only `buildWaveforms`, `awgLoadParts` and `sweepAxis` | it used Rabi's internal walk methods, which no longer exist | none (walk equals classic offline) |
| R7 | Engine fix: its two internal state properties are hidden instead of protected | Experiment saves every visible property it can read; a protected one made **every save fail** ("Could not save data"). Found by dry-running `rabiWalkCompare`; the test suites now fail on it | autosave works |
| R8 | `rabiWalkCompare` fixed: its "classic" run now sets `useSequenceWalk = false`. It never did, and walk has been the default since 2026-11-26 (`f57b89b`), so since then it compared walk with walk. Also: passes per run left to the engine, the old re-arm arithmetic replaced by the engine's numbers | a lab comparison must compare the two paths | comparisons made with it after 2026-11-26 did not test anything. `walkAudit`, `ramseyGateTest` and `echoGateTest` set the mode explicitly, so their recorded results stand |
| R9 | `compareGoldens` applies registered intended changes (`awgIntendedChanges`) to the golden first. Each is computed from the golden's own data (here: the gate from the golden's loaded taus), so the new code must produce exactly that | a remaining difference is then a regression | none |

**Lab check.** On the lab PC after `git pull` and `setup7Session`:
1. The run script's coarse and fine Rabi cells as usual. Each average prints one `Walk average`
   line; retries should be 0 or rare. The fits should agree with earlier runs.
2. `out = rabiWalkCompare;` (99 taus, 300 repeats, 2 averages, both paths, a few minutes, emits
   MW): pi time and contrast must agree within 2 sigma, and it prints where the time went.

**First lab run (2026-11-29): every walk run failed the position check, the same way each time:
"parked on step 4 after the run, not step 1"** (5 tries, then emergency stop; coarse cell and
`rabiWalkCompare`). Classic ran (pi 35.7 ns, contrast 1.25%, R^2 0.99).

*Cause: the pulse generator's delay correction adds one trigger per `pg.run`.* The AWG trigger
channel has `onDelay` 1.4029 us (`setupInfo.json`), so `PulseGenerator.fixSequenceDelays` starts
it 1.40 us early. A pulse that would then start before the repeat begins is split and its early
part wrapped to the end of the same repeat ("fold the sequence"). In a stream of repeats, the end
piece of repeat k joins the start piece of repeat k+1 into one pulse whose edge is 1.40 us before
repeat k+1: correct. But a `pg.run` is finite:
- its first repeat has only the start piece: its trigger edge is at t = 0, 1.40 us late (that
  repeat plays the warm-up block, whose data are discarded);
- its last repeat ends with an end piece: one more rising edge, the trigger of a repeat that never
  comes. The AWG plays block 1 once more after the run and parks on block 2. Rabi block 1 has 3
  steps, so block 2 starts on step 4.
It never touched data: the extra edge comes after the last window. The old walk re-armed before
every run (`resyncEveryPass`), which reset it every time; classic re-assigns every point. The
position check is what exposed it. The simulator missed it because it replayed the sequence
without delays; it now streams it as the Pulse Streamer does (below).

*Probably also T1's problem (to check in phase 5).* T1 arms the AWG once per average and runs one
`pg.run` per point on a sequence that alternates a no-pi and a pi half, one per trigger. One extra
trigger per point would swap the two halves on every other point: in random order, half the
points with |0> and |1> exchanged. The run script's T1 cell says "doesn't work yet".

| # | Change | Why | Data impact |
|---|---|---|---|
| R10 | Engine: `withLeadIn` puts a lead-in of `lead` us at the front of every repeat with the channels of its final event, `lead` = the largest on/off delay among the sequence's pulse-generator channels, up to whole 10 ns (1.41 us here, from the trigger), and takes the same time off the final event when it is long enough (every class ends on a long initialisation; balanced Rabi: 42.85 us), so the repeat keeps its length; otherwise the repeat grows by `lead` (Rabi with `balancedSequence` off ends on 1 us). Nothing then starts before the repeat, so nothing wraps: exactly one trigger per repeat, and the first repeat's trigger is early like the others. The final event may not carry a nickname, a trigger or the detector. It is added when the experiment's `fixDelays` is on (the experiment's flag since 1 Dec 2026: the pulse generator's still held what ran last, and after `labDriverCheck` the walk lost its lead-in; DAQ_MERGE_LOG.md). Only channels the pulse generator has are asked for their delay: asking about another (the `AWG` switch when `AWGorSRSswitch` is on, which the json turns off) makes it warn, and a switch object answers the warning with another query, endlessly (it hung the offline tests at 5 GB) | the cause above | none in steady state (the stream is the same); the first repeat is now timed correctly |
| R11 | Test bench: `AwgSimDetector` streams the repeats with the channel delays and the wrap, as the hardware does, and counts edges across repeat boundaries. It reproduced the lab failure (390 repeats -> 391 trigger edges) before the fix | the tests must see what the hardware does | none |
| R12 | Tests: a comparison now first requires every average to have completed (a failed average had left the two-output test comparing nothing and passing) | weak test | none |

**Also seen (not changed):** classic retried 10 of 198 points on "pulse streamer time out".
`PulseStreamerNewClass.run` gives up after 20 x the sequence time, 0.6 s for a 300-repeat Rabi
point, which a slow network reply can exceed. The retry worked every time. A floor (e.g. 2 s)
would stop it; that is outside the AWG code. (Done in phase 4: ES13, 3 s.)

**Second lab run, with the lead-in (2026-11-29): walk works.** The user had changed the run
script's coarse cell to -16 dBm and 0 to 1 us (100 taus, 300 repeats, 2 averages, the json's
3.15 us windows), so that it covers the fine cell's drive.

| Run | Walk numbers | Fit |
|---|---|---|
| Coarse cell | 4 runs x 75 passes per average; 5.9 and 7.2 s per average; 0 retries, 0 re-arms; position checks 0.03-0.06 s per average | f 14.926 +- 0.004 MHz, contrast 0.800 +- 0.004 %, pi 35.6 ns, R^2 0.998 |
| Fine cell (33 taus, 3000 repeats) | 11 runs x 273 passes; 15.3 and 16.4 s per average; 0 retries | f 14.842 +- 0.006 MHz, contrast 0.820 +- 0.002 %, pi 35.1 ns, R^2 0.9997 |
| `rabiWalkCompare` classic (99 taus 0.02-1 us, 300 repeats, 2 averages, 0.3 us windows) | 125.3 s, 35768 commands; 13 Pulse Streamer timeouts, all retried | f 14.878, contrast 1.260 %, pi 35.58 ns, chi2 1.79 |
| `rabiWalkCompare` walk, same settings | 15.9 s (7.9x faster), 589 commands; 2 runs x 150 passes; 0 retries | f 14.926, contrast 1.232 %, pi 35.79 ns, chi2 1.29 |

*Walk against classic.* Contrast within 2.4 sigma (-2%) and pi time within 2.1 sigma (+0.2 ns).
The frequency differs by 0.048 MHz (0.3%), which the script calls 6.4 sigma. That sigma uses each
fit's statistical error only (photon noise inside one run, 0.005 MHz, i.e. 0.03%); it says
nothing about what changes from run to run. Two facts bear on it:
- the two walk runs at -16 dBm over 0-1 us (coarse cell, `rabiWalkCompare` walk), minutes apart
  and with different windows, agree to 0.001 MHz; classic, run between them, is the odd one out;
- walk and classic upload the same waveforms and are proven offline to file every point
  identically, and with `constantTime` the MW switch is open for the same time in both. What
  differs physically is only the order of the repeats (classic: one tau 300 times in a row, then
  a re-arm; walk: interleaved) and the classic run taking 2 minutes instead of 16 s.
So it is either drift during the classic run or a real ordering effect of ~0.3% in the drive. One
classic-then-walk pair cannot tell the two apart. Interleaving (classic, walk, classic, walk) and
measuring the scatter between runs of the same kind would. In practice a 0.3% drive difference is a
0.1 ns pi-time difference: under two AWG samples (62.5 ps each), and a rotation error of
~0.003 pi, which costs a pi pulse ~2e-5 in fidelity.

*Cost of a new order every average, measured.* 1.3-1.6 s per average (the sequence uploads in
0.14 s; the rest is the first arm after assigning the new sequence). The estimate in section 9 was
0.1-0.5 s. On the coarse cell (6 s averages) that is ~20%; on longer averages it shrinks. The
alternative (several orders preloaded in one sequence, no re-arm per average) would remove it.

*Also:* the AWG took 6 s to settle a 564-step upload right after classic had loaded 198 sequences
(deleting many sequences is slow on the instrument).

### Phase 4: CW ESR and pulsed ESR on the engine (2026-11-29)

`AWGExpESR` (CW) and `AWGExpESRPulsed` are now subclasses of `ExperimentAWGWalk`: 224 lines (from
1791) and 468 lines (from 1490, of which 309 lines of plotting moved to
`Setup 7/functions/pulsedEsrSequencePlot.m`). They keep the physics: the CW burst and its
6-event sequence, the pulsed timeline (`buildTimeline`, unchanged) and pulse waveform, the
pulsed helpers (`amplitudeForPulse`, `rotationDegrees`, `expectedLinewidth`, `reportTiming`). The
run script's cells, `calibFieldSurvey` and `calibCoilMatrix` use them unchanged (checked: every
property they set or read exists).

| # | Change | Why | Data impact |
|---|---|---|---|
| ES1 | CW burst = `detectionDuration + mwPadding`, a new property (default 5 us), capped at `delayBetweenDetections - 2` and never under 1 us; `prepare` prints it when the cap applies and records it in `mwPaddingUsed`. `laserInitializationDuration` no longer affects CW ESR: `setCwWindow` leaves it alone, `esrSafeInit` is not called, and `esrWindowPick` is given the padding as its `laserInit` (its hard limit is then 0 or less, so the window is 10 x tauPol as before: 150 us) | 6.1 item 8; the decision in section 9 | **lab check needed.** Lab (gap 10 us): the burst ends 5 us after the signal window instead of 46 us (36 us into the reference window). Goldens: the burst repeat counts (`awgIntendedChanges`, computed from the golden's own segments; 1 us of padding there, as the simulated detector has no gap) |
| ES2 | Both classes set the AWG to its full rate (16 GS/s) before building | they built at whatever rate the previous experiment left (Rabi's `ChangeSampleRate` moves it), so the upload depended on what ran before, and the cache key needed the rate | none in the goldens (run at 16 GS/s). The MW frequency was always exact; only the segment lengths depended on it |
| ES3 | `timeDelay`: the later output's zero pad gets the whole samples of `|timeDelay|` and the remainder becomes a phase per frequency (`delayPads`, the pulsed class's arithmetic, now in the engine for both) | CW ESR delayed output 1 for both signs (6.1 item 9) and had no sub-sample part | none at `timeDelay = 0` (json) |
| ES4 | CW block `[pad (trigger), segment x n]` in both modes: the old walk layout. Classic had a third step, a trailing zero that played nothing useful (the sequence goes back to the pad, which waits for the trigger); that waveform is no longer uploaded (405 -> 404 waveforms on the zero-field cell) | one block for both modes (E10) | none |
| ES5 | Removed from CW ESR, by decision (section 9) or unused (6.3): jump mode, FGEN mode and `ensureInstrumentMode`, `mirrorSweepAround` (with `freqMirrored`, `isSingleMeasurement`, the mirrored `signalParam2`), `mode`, `temp`, `calculatePhase`, `randomizeFrequencyOrder` (walk always draws a random order), `burstTargetDuration`, `walkCompactSteps`, `armCheckEvery`, the constructor's name argument (used only by the deleted forks), ~340 lines of property essays | clutter | none |
| ES6 | Pulsed ESR: the walk, cache and classic code is the engine's; removed `randomizeFrequencyOrder`, `lastVisitOrder`, `ensureInstrumentMode` and the `exist('ratioAcrossAverages')` fallback. `passesPerRun`, `maxDigitizerSegments`, `maxRunSeconds`, `walkWarmupTriggers`, `newOrderEveryAverage`, `channelPhase` and `driveMWSwitches` keep their names (now the engine's). The plot moved out: `p.plotPulsedSequence` stays and calls `pulsedEsrSequencePlot(p, p.sequenceView())`; `sequenceView` computes what it draws as `prepare` would, without hardware | 6.2, plan in section 7 | none |
| ES7 | Passes per `pg.run` from the engine budget (E8) for both | 6.2: CW used 1 by hand, pulsed 32000 x 1.5/window segments and 10 s | run script, pulsed cell (201 points, 300 passes, 3.15 us windows): 9 runs of 37 (333 played) -> 7 runs of 43 (301). CW cells: still 1 pass per run (one pass of 201 points with 150 us windows is 6.06 M samples, at the digitizer budget), but the stop + `Run` before every run (~0.1 s, `resyncEveryPass`) is now a position check (~10-15 ms): about 25 s less per average on the narrow cell (300 runs) |
| ES8 | Pulsed ESR sets `referenceDetectionDuration` only when it differs from `detectionDuration` | 6.1 item 12: the spurious "parameters changed" dialog on resume and after tracking | none |
| ES9 | From the engine, for CW ESR: loaded (or found in the cache) on every prepare, outputs `activeChannels`, classic re-arms with `Run` | 6.1 items 4 and 11, 6.2 | prevents wrong data |
| ES10 | Engine: `driveMWSwitches` (both ESR classes had it; `mwGateChannels` returns no switch when false), `delayPads`, `choosePassesPerRun(repeatUs)` (the plot's estimate without the pulse generator) | shared | none |
| ES11 | Both ESR classes keep their ratio across averages (per average first, then combined: `ratioAcrossAverages`) by overriding `getRatioDistributionValues`, as before; Rabi keeps Experiment's | unchanged behaviour | none |
| ES12 | `walkAudit` no longer sets `useSequenceJump`; `esrPulsedVsCwCompare` no longer sets the removed flags, and its CW arm no longer sets the old 46 us padding through `laserInitializationDuration` (it runs CW ESR with `mwPadding`, as the run script does) | they would fail on the removed properties | the comparison's CW arm uses the new padding |

**Broken by phase 4, until phase 6** (they set removed properties): `esrFgenValidate`,
`esrJumpUnscramble`, `esrJumpValidate` (FGEN and jump modes are gone), `esrWalkCacheCheck`,
`esrWalkFindCeiling`, `esrWalkValidate` (`useSequenceJump`, `walkCompactSteps`). Phase 6: deleted.

**Lab check.** On the lab PC after `git pull` and `setup7Session`:
1. The run script's three CW ESR cells and the pulsed ESR cell. Each average prints one
   `Walk average` line; retries should be 0 or rare. The fits (`esrFitRobust`) should agree with
   earlier runs; CW ESR should be faster (no re-arm per run).
2. The padding (ES1): the narrow CW cell as it is, then again with `a.mwPadding = 1;`. The signal
   (`With MW` in the alternate view) must not change. If the reference (`Without MW`) changes,
   MW leaks through the closed switch while the burst still plays, and the shorter padding is
   the better one.

**First lab run (2026-11-29): all four cells work in walk mode.**

| Cell | Walk numbers per average | Fit |
|---|---|---|
| CW zero field (201 points, 50 passes, 3 averages) | 50 runs x 1 pass, 25-31 s (pg.run + read 0.45-0.51 s per run, position check ~25 ms per run, new order 3.3-4.1 s); 0 retries | D = 2870.331 +- 0.042 MHz, FWHM 12.09 MHz, depth 4.19 % |
| CW with field (126 points, 100 passes, 3 averages) | 100 runs x 1 pass, 38-45 s (0.25-0.27 s per run); **29 Pulse Streamer timeouts in 300 runs**, all retried | 3 lines, \|B\| = 38.5 G, tilt 1.0 deg |
| Pulsed (201 points, 300 passes, 4 averages) | 7 runs x 43 passes, 10-13 s (1.2-1.4 s per run for 0.83 s of sequence, new order 3.2-3.5 s); 0 retries | 14N triplet, A = 2.173 +- 0.007 MHz, FWHM 1.67 MHz |
| CW narrow (201 points, 300 passes, 4 averages), `mwPadding` 5 | 300 runs x 1 pass, 148-169 s (0.45-0.52 s per run, new order 3.2-3.8 s); 1 timeout in 1200 runs | 2764.208 +- 0.033 MHz, FWHM 7.83 +- 0.17 MHz, depth 0.455 +- 0.005 %; A = 2.191 +- 0.012 |
| Same, `mwPadding = 1` | 159-161 s; 2 retries on "java.net.SocketTimeoutException: connect timed out" | 2764.215 +- 0.040 MHz, FWHM 8.06 +- 0.19 MHz, depth 0.449 +- 0.006 %; A = 2.232 +- 0.010 |

*The timeouts are the Pulse Streamer's, and depend on the run length, not on the mode.*
`PulseStreamerNewClass.run` polls `hasFinished` over the network and gives up after 20 x the
run's sequence time. A CW run is one pass (the digitizer budget allows no more): 127 x 320 us =
41 ms with field, so a 0.81 s limit; 202 x 320 us = 65 ms for the other two, a 1.29 s limit. A
pulsed run is 43 passes, 0.83 s, a 16.5 s limit. The timeout rate follows the limit: 29 in 300
runs at 0.81 s, 1 in 1350 at 1.29 s, none at 16.5 s; the classic Rabi's 10-13 per run had a
0.6 s limit. So the poll occasionally takes 0.8-1.3 s to answer. The "connect timed out" in the
last run is the same stall, long enough that the HTTP connection itself gave up first. The
engine discards such a run and redoes it, so the data are not affected; each costs about a
second.

| # | Change | Why | Data impact |
|---|---|---|---|
| ES13 | `PulseStreamerNewClass.run` gives up after `max(20 x sequence time, MIN_RUN_TIMEOUT)`, `MIN_RUN_TIMEOUT` = 3 s (was 20 x sequence time alone), timed with its own timer (`toc(t0)`, was the shared `tic`), and the error says how long it waited | the timeouts above: 0.8-1.3 s limits on short runs. 3 s is more than twice the 1.29 s limit that only 1 run in 1350 exceeded. A Pulse Streamer that really hangs is now noticed after 3 s instead of 0.8 s | none (a timed-out run was always redone); fewer retries on short runs. Applies to every experiment, not only the AWG ones |

*The padding.* With 5 or 1 us the normalised narrow spectrum agrees: depth, width and centre
within 1 sigma. (The hyperfine fit's f0 and A differ by 2.6-4.4 statistical sigma; the
single-line centre agrees to 0.007 MHz, and the triplet is barely resolved in CW.) Both
paddings end before the reference window (gap 10 us), so this shows that the padding's length
inside the gap does not matter, which is what 5 us needs. It cannot show what the old 46 us
burst, 36 us into the reference window, did; a pre-rebuild narrow ESR at the same settings
would.

*Where CW ESR's time goes.* About 0.4 s per run beyond the 65 ms of sequence, roughly in
proportion to the digitizer samples per run (6.06 M for 404 windows of 150 us at 100 MS/s;
0.2 s for the with-field cell's 3.8 M). 300 runs make ~130 s of a 160 s average. The digitizer
always samples at 100 MS/s (`Digitizer.prepareAcquisition`), although each 150 us window is
reduced to one number; at 10 MS/s one run could hold ~10 passes. That is in the digitizer
path, outside the AWG code (section 4), and the largest speed gain left for CW ESR.

*New order per average* costs 3.2-4.1 s with these 808-step sequences (upload 0.25 s, the rest
the first arm), against 1.3-1.6 s for Rabi's 564 steps: the arm after a new sequence grows with
its steps. That is 2% of a narrow CW average but ~25% of a pulsed one.

### Phase 5: Ramsey, Echo and T1 on the engine (2026-11-29)

`AWGExpRamsey`, `AWGExpEcho` and `AWGExpT1` are now subclasses of `ExperimentAWGWalk`: 215 lines
(from 841), 290 (from 971) and 266 (from 871). They keep the physics: the waveforms (written
with the same expressions, so the samples are identical), the blocks, the pulse sequences with
their `smallDelay`, `balancedSequence` and `constantTime` branches, T1's three `mwGateMode`s,
the projection labels and the alternate views. Ramsey and Echo walk by default; T1 runs on the
engine's classic path. The run script's cells, `calibPulseTimes` and the gate tests
(`ramseyGateTest`, `echoGateTest`, `t1GateTest`) use them unchanged (checked: every property
they set or read exists; `resyncEveryPass` is still accepted, R5).

**T1's half swap, confirmed offline before the rewrite.** The pre-rebuild `AWGExpT1` run on the
simulator (which streams the delay wrap as the Pulse Streamer does, R11) with the golden `t1`
settings: every 3-repeat `pg.run` delivered 7 trigger edges, not 6, and 6 of the 12 points read
the pulse half in the first window and the no-pulse half in the second. The extra trigger of
each run (phase 3) left the AWG on the other half for the next point; T1 armed once per
average, so nothing put it back. In a random order that swaps |0> and |1> on half the points,
which is why the run script's T1 cell "doesn't work yet". Both fixes below remove it on their
own: the lead-in (R10) gives exactly one trigger per half, and the engine's classic path
re-arms every point.

| # | Change | Why | Data impact |
|---|---|---|---|
| RE1 | Ramsey and Echo: the walk, cache, upload, classic and publishing code is the engine's | 6.2, plan in section 7 | none |
| RE2 | Ramsey and Echo: the MW gate is built after the load, from the loaded values (max tau, halfPiTime on the sample grid, Echo's snapped taus), rounded up to whole ns. Was built before the load from `tau(end)` (Ramsey) or `max(tau)` (Echo) of the requested list and the requested halfPiTime | 6.1 items 2 and 5 | **Echo's longest point's pulse train ran past the gate**: golden XY8 gate 240.054 -> 240.571 us (0.52 us longer), Hahn 120.054 -> 120.114 us. Ramsey 2.5537 -> 2.554 us (sub-ns only, its taus are sorted). Goldens: these durations only (`awgIntendedChanges`) |
| RE3 | Echo: zero-step count `round(tau/base) - 1` (was `fix`) | 6.1 item 1: after snapping, `tau/base` is k - 1e-15 on some points and `fix` lost a whole step per zero gap | golden XY8: **7 of 94 points played 2.4 us of free evolution short per half** while the x axis showed the requested tau; Hahn: none. Goldens: those repeat counts (`awgIntendedChanges`, computed from the golden's zero step and taus) |
| RE4 | Echo: snapping is idempotent: the zero step rounds up to whole MW periods and tau up to whole zero steps with `ceil(x - 1e-9)`; the snapped taus and halfPiTime go into the plan and `applyPlan` restores them on a cache hit | rebuilding from already snapped values (a cache miss after another experiment) must not move them; a bare `ceil` of k + 1e-15 moved a value up one step | none in the goldens; `echoSnapIsIdempotent` |
| RE5 | `set.tau` raises `changeFlag` in all three | 6.1 item 3 (the AWG was reloaded only on `changeFlag`; now it is checked every prepare anyway, E2) | prevents wrong data |
| RE6 | Ramsey and Echo with `doubleMeasurement = false`: the block is the first half only (one trigger), the second waveform is not built, `signalParam2` is empty | 6.1 item 6: each block waited for two triggers while a repeat fired one, so walk filed every point under the wrong tau (the engine now refuses the mismatch, E10) | prevents wrong data |
| RE7 | Ramsey: full sample rate (16 GS/s) set before building; Echo sets its own (`ChangeSampleRate(base)`) as before | as ES2: Ramsey built at whatever rate the previous experiment left (Echo's or Rabi's) | none in the goldens (run at 16 GS/s) |
| RE8 | Echo: the engine merges the two zero steps between pi pulses into one | E10, the speed item from section 7 | none: XY8 block 52 -> 38 steps, the same playback |
| RE9 | Echo: only the pi waveforms the phases use are built (Hahn 'Y': no X pulse) | fewer uploads | none |
| RE10 | Echo: one line when the walk gate's excess passes the 240 us `echoGateTest` validated (was a paragraph from 10 us) | comments and prints describe the code | none |
| RE11 | Ramsey and Echo: the load cache (engine). Ramsey uploads one waveform per tau, half, and output (650 for the run-script cell) | the speed item in section 7 | a re-run or restart with the same settings sends nothing |
| T1-1 | T1 on the engine's classic path: per point the wait is set (`classicPointSetup`), the AWG assigned and armed, one `pg.run`. Was: armed once per average. Walk is refused (`canWalk`, E15): its sweep is in the pulse sequence | the half swap above; T1's points are long (36 s at tau = 6 ms with 3000 repeats), so a re-arm per point (~0.1-0.4 s, 11.1) costs nothing | **fixes the swap**: offline every point reads the no-pulse half first (`t1HalvesStayInPlace`) |
| T1-2 | Alternate view `\|0> - \|1>` (rows 1-2 minus rows 3-4), as in cab337c. The original computed rows 3-4 minus rows 1-2, its labels saying rows 1-2 were \|1>, which is backwards (the first half has no pulse). Kept: it means the same as Ramsey's and Echo's view, positive after the pulse | 6.1 item 7 (reviewer): cab337c changed the sign deliberately while its comment said the orientation was kept; the run script marks the AWG T1 as not working, so there is no trusted earlier T1 to stay consistent with | none against cab337c; opposite sign from the original |
| T1-3 | Removed: `mwChannelNames` (the engine's `mwGateChannels` reads `activeChannels`, so a json `MWChannel` cell cannot break it), `checkProjectionLabels` (a run-time guess at the swap, which is fixed and tested offline), `usePulseGate`, the long dose prints (one line now) | E12; comments describe the code | none |
| T1-4 | piTime on the sample grid goes into the plan; `applyPlan` restores it on a cache hit | E3 | none |
| E15 | Engine: optional hook `canWalk` (default true); `prepare` refuses walk mode when it is false | T1-1 | none |

Also from the engine for all three, with no data change in the goldens: the lead-in (R10),
outputs `activeChannels` (6.2), passes per `pg.run` from the one budget (E8), the position
check (E6), every prepare checked against the load cache (E2).

**Kept as they were, deliberately:** Ramsey's balanced dark copy of the gate lasts `max(tau)`,
without the two pulses, and its nickname differs from the gate's (`MW`, not `tau`), so classic
mode does not shorten it; Echo's dark copy is the full gate and does. Both are lab edits, and
the reference half is dark either way. `smallDelay` events are dark (in the original Ramsey they
were 1 us with the MW switch open). Echo's `base` = min(0.5 us, `tau(1)`, the smallest tau step)
can pick a short base for a list with one close pair.

**Broken by phase 5:** nothing. The diagnostics that name removed internals do so only in
comments (`t1Contrast`, `echoFitRobust`, `ramseyGateTest`, `expGrab`), or test a copy of the old
code without the class (`testEchoWalk` copies `blockFor` with its `fix`, `testRamseyWalk`,
`testT1Gate`); phase 6 decides which stay (it deleted the first two and kept `testT1Gate`, whose
statistics checks grade `t1GateTest`).

**Lab check.** On the lab PC after `git pull` and `setup7Session`:
1. The run script's Ramsey, Echo and XY8 cells as usual. Each average prints one
   `Walk average` line; retries should be 0 or rare. The fits should agree with earlier runs.
   Echo prints its snapped tau grid; XY8's longest points now have their full pulse train
   inside the gate (RE2), and 7 of its points their full free evolution (RE3, at 2820.6 MHz).
2. The AWG T1 cell. Expected: the no-pulse trace (rows 1-2) brighter at short tau and
   falling, the pi trace (rows 3-4) dimmer and rising, the two meeting at long tau (both may
   also drift together, which the difference cancels). Not "|0> flat": after a dark wait the
   ms=0 population relaxes toward the mixture too.
3. Optionally `AWGExpRamsey` with `useSequenceWalk = false` at the same settings, to compare
   walk with classic, as `rabiWalkCompare` did for Rabi.

**First lab run (2026-11-29).** The run script's new cells (section 10's json values).

| Cell | Walk numbers | Fit |
|---|---|---|
| Ramsey (167 taus, 3000 passes, 2 averages) | 108 runs x 28 passes, 159-165 s per average; 0 retries | T2* 0.668 +- 0.044 us; detuning 1.694 MHz (the json frequency is not the central hyperfine line); A freed to 2.219 MHz; \|0>/\|1> amplitude -1.056 |
| Echo, Hahn (60 taus, base 0.500339 us) | 26 runs x 77 passes, 101-103 s; 1 Pulse Streamer connect timeout, retried | T2 224 us (extrapolated: the sweep is 118 us); 13C revival period 49.2 us (B = 38.0 G) |
| Echo, XY8 (94 taus, base 0.150247 us) | 40 runs x 50 passes, 244-266 s; 1 connect timeout and 1 digitizer timeout on the retry, both retried | stretched decay 36.5 us, p = 2.27; likely the 13C resonances XY8 picks up, not T2 |
| T1 (12 taus, 3000 repeats, 6 averages, classic) | 769 s; AWG parked on step 1 afterwards | `t1FitRobust`: "no measurable decay" (see below) |

*T1: the data are consistent with T1 of about 5-7 ms, the fit is not.* At 100 us the two traces
differ by 0.9% (the Rabi contrast); by 6 ms by 0.3%; both also fall by about 1.5% together
(a dark-time effect such as the NV charge state, common to both halves). The brighter trace
falls more, as the no-pulse trace must (it moves by 2/3 of the contrast, the pi trace by 1/3
the other way). `t1FitRobust` decides which trace is \|0> with `t1Contrast`'s rule "the trace
that varies more is \|1>, \|0> is the flat control", which is backwards for this physics, so it
labelled the traces the other way round and found no T1. The class's rows are as documented:
`SCSTep?` = 1 after the run (no odd extra trigger), and on the data `signalParam.value(1)` =
0.9944 > `signalParam2.value(1)` = 0.9855.

*Ramsey, Echo and XY8 show |0> brighter at short tau too, and that is right.* Their \|1>
projection ends with a pi/2 in phase with the first: two pi/2 in phase make a pi (Ramsey), and
X90-Y180-X90 or X90-XY8-X90 also end in ms = -1 (Echo), so \|1> is dim while the coherence
lasts, \|0> bright, and both meet at the mixture. Their fitters take the order from the class's
fields, and the fitted amplitude ratios (-1.056, -0.978, -1.015) are the -1 that says so.

**T1 fit fixed (2026-11-29, outside the AWG code).**

| File | Change | Why |
|---|---|---|
| `t1Contrast.m` | \|0> is the trace brighter over the first quarter of the taus (> 3 sigma; otherwise the field order, signalParam = \|0>, and `confident` false). Was: the trace that varies less | the old rule is backwards: \|0> moves by 2/3 of the contrast, \|1> by 1/3 |
| `t1FitRobust.m` | With both traces it fits \|0> - \|1> = C exp(-(tau/T1)^p) with the plateau fixed at zero; the mean of the two is fitted on its own (for the curves, and `commonChange` / `commonFromSpin` in the report). One trace: as before, its own plateau. The "flat \|0> control" (`flatnessSigma`) is gone | the difference relaxes to zero by physics and cancels whatever moves both halves (charge state, laser); the free plateau was what made short sweeps unreliable |
| `testT1Fit.m` | synthetic data from the physics above, with a common drift; 11 checks, including lab-shaped data | the old data had a flat \|0>, so they tested the wrong model |

Offline: `testT1Fit` 11/11 (lab-shaped data, T1 5500 us injected: 5159 +- 249 us back; a 1.5%
common drift moves T1 by 0.3 sigma; the error bar now tracks the scatter at 0.8 T1 of reach,
0.73x, where the free-plateau fit understated it 3x), `testT1Gate` and `testFitPlots` pass. A
drift that multiplies both traces also scales their difference, so it does not cancel
exactly: 5% of it moved T1 by 2.6%.

*The lab run refitted:* **T1 = 5755 +- 74 us**, p = 1.21 +- 0.04, area T1*gamma(1+1/p) = 5398 us,
contrast 0.941 +- 0.006 %; the mean of the traces falls 1.72% over the sweep, of which spin
relaxation explains 0.10%; the sweep reaches 1.03 T1; chi2 2.95, resid acf +0.39. The gate was
open 6 ms per half (`mwGateMode` 'tau'), so until `t1GateTest` is run this T1 is a lower bound.

*p > 1 is in the data, not from the fit or the drift.* Offline, lab-shaped data with p = 1 at
the same 12 taus come back with p = 0.97 +- 0.03, also with a 1.6% drift multiplying both
traces (time constant 2, 4 or 8 ms; T1 then 1-2% low). Its cause is open. Next: a sweep to
about 20 ms (3.5 T1) shows whether the late decay keeps steepening; `constantTime = true`
removes the laser duty cycle's dependence on tau (it is 4.6x lower at the longest tau, so the
sample may be cooler there); `pFixed = 1` shows how much T1 depends on p (compare the area,
which does not).

### Phase 6: call sites and cleanup (2026-11-29)

**How the call sites were found.** For each rebuilt class (and `AWGExpMwQuadrature`, the driver
and `ExperimentAWG`), the public properties and the methods of the cab337c version were listed
and compared with the current class (`meta.class`); every file in the repository was then
searched for each name that is gone. Most hits were in classes that declare a property of the
same name themselves (`totalZero`, `smallOnDelay`, `freqMirrored` in the other AWG and ESR
classes), which are unaffected. The rest are below.

| # | Change | Why | Data impact |
|---|---|---|---|
| P6-1 | `resyncEveryPass` removed: from the engine (it was hidden and ignored, R5), from `calibB1Rabi`, `calibAmplitudeDiff`, `calibMwPair`, `calibMwQuadrature` and `calibPulseTimes` (options, defaults and help text), from `esrPulsedVsCwCompare`, `echoGateTest`, `ramseyGateTest`, `walkAudit`, and from `expGrab`'s list of settings | the position check after every run replaced it (E6) | none |
| P6-2 | Deleted, for modes that are gone: `esrJumpValidate`, `esrJumpUnscramble`, `rabiStageTimer`, `rabiTimingProbe` (jump mode, `jumpToStep`); `esrFgenValidate`, `awgFgenBringUp`, `awgFgenLevelProbe`, `awgFgenProbe`, `fgenStepTime` (FGEN mode for ESR, `SetupFgen`); `awgTwoChannelArmProbe` (`LoadAWGConcatenated`) | they test modes recorded as failures (11.1); the classes no longer have them. The driver's FGEN mode stays for `awgFgenTone`, `calibResonator` and `scopeProbe` | none |
| P6-3 | Deleted, for removed properties or classes: `esrWalkCacheCheck`, `esrWalkFindCeiling`, `esrWalkValidate` (`useSequenceJump`, `walkCompactSteps`); `esrGapPowerScan` and `esrRefDipScan` (`AWGExpESR_gapAom`, deleted in phase 1; `useFgen`); `awgTransportBench`, `awgSpeedCheck` (the old driver's `getResource`, `printInstrumentation`) | the engine tests (cache, budget, walk vs classic) cover what the ESR walk checks did; the padding question `esrRefDipScan` asked was answered in the lab with `mwPadding` (ES1) | none |
| P6-4 | Deleted, copies of old code: `testEchoWalk`, `testRamseyWalk` (graders of copies of the old walk code, including the `fix` that dropped XY8 points), `testBinblockEquivalence`, `testSequenceBatching` (compare two local copies of the old transport, not the driver); `ramseyStageTimer`, `ramseyWalkDiag` (old Ramsey timing and the retracted walk-contrast diagnosis); `awgExpPreflight` (no callers, classic path only, 6.3) | they pass or fail whatever the code does; `testAwgClasses`, `testAwgDriver` and the engine's per-average summary (E13) test or report the real code | none |
| P6-5 | `testT1Gate`: t15 removed (a reference copy of `AWGExpT1.mwChannelNames`, which is gone; the engine's `mwGateChannels` reads the outputs in use). The statistics checks (t9-t14) stay: they grade `t1GateTest`, which is kept | T1-3 | none |
| P6-6 | Comments and messages that named deleted files or methods: the run script's diagnostics list, `calibFieldSurvey`, `awgFgenTone` (its error told you to run `awgFgenBringUp`), `echoFitRobust` and `ramseyGateTest` (`publishEcho`, `publishRamsey` are now the engine's `publishSignal`), `setup7Session` (why `keepOn` stays: the classes off the engine do not switch their outputs on), `matlabUpgradeCheck` (allowlist entries for the old driver's `visa()` branch and `range()`, and for `ramseyWalkDiag`), `CALIBRATION_PLAN.md` item 5 | comments describe the code | none |

**Kept** (they run on the rebuilt classes): `rabiWalkCompare`, `walkAudit` (+
`walkAuditDecompose`, `testWalkAudit`), `esrPulsedVsCwCompare`, `ramseyGateTest`,
`echoGateTest`, `t1GateTest` (+ `testT1Gate`), `expGrab`, `walkReduce` / `walkUnscramble` (the
engine uses them) with `testWalkReduce`, `walkCompareMetrics` with its test,
`testContrastMetric`, `awgDrainErrors`, `awgArmLengthProbe` (driver only), and the detector
diagnostics (`detectionNullTest`, `detectorMemoryTest`, `laserRiseFall`, `scanDebug`).

**Offline checks.** Suites: driver 11/11, engine 10/10, classes 15/15, goldens 12/12. Graders:
`testT1Gate`, `testWalkReduce` (34/34), `testWalkCompareMetrics` (10/10), `testWalkAudit`,
`testContrastMetric`, `testT1Fit`, `testEchoFit`, and the self-tests of `echoGateTest` and
`ramseyGateTest` pass. Every edited file parses (`checkcode`). The four Rabi-based level-4
calibrations were run on the bench with a copy of the json (left unchanged):
`calibPulseTimes` and `calibMwQuadrature` run to the end; `calibAmplitudeDiff` and
`calibMwPair` stop at their own data checks after their Rabi runs, because the simulated
detector responds to channel 1 only, so a channel-2 Rabi shows no contrast. `calibB1Rabi`
needs the coils and ESR lines, so the lab run (phase 7) is its first check.

**Lab check (phase 7).** On the lab PC after `git pull` and `setup7Session`, each calibration
that runs these classes once: `level3.m`'s `calibB1Rabi` cell, and `level4.m`'s
`calibMwPair`, `calibMwQuadrature` and `calibPulseTimes` cells. `calibAmplitudeDiff` is called
from no level script; run it only if you use it.
Nothing to compare against: each should run to its usual verdict, with one `Walk average`
line per average and retries 0 or rare.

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
| `awgIntendedChanges.m` | The deliberate differences per configuration, applied to the golden before comparing (phase 3: the Rabi gate and the lead-in; phase 4: the CW burst; phase 5: the Ramsey and Echo gates, Echo's zero-step counts, the lead-in for all). |
| `testAwgClasses.m` | Per class on the engine: walk equals classic point for point, the second run hits the cache, the data save. Rabi, `AWGExpMwQuadrature`, CW ESR (also: the padding follows the gap, a new gap reloads), pulsed ESR (also: the sequence plot draws), Ramsey (also: one half), Echo Hahn and XY8 (also: the zero steps, 38 steps per XY8 block, snapping idempotent), T1 (the halves stay in place, walk refused). |
| `testAwgDriver.m` | 11 unit tests of the driver on the dummy. |
| `AwgTestSweep.m` | Test-only experiment on the engine: point i plays x(i) repeats of a short cosine, so every point reads differently on the simulated detector. Options switch on snapping, split blocks, extra triggers, long blocks. |
| `testWalkEngine.m` | 10 engine tests against a classic run of the same experiment (each point measured on its own, so it cannot be misfiled): walk data per point, two outputs, a lost trigger caught and the run redone, repeated failures stop the run, cache hit with the outputs switched back on, snapped values hit the cache, split blocks upload the same steps, passes per run within budget, a trigger-count mismatch refused, the step limit refused. |
| `labDriverCheck.m` | For the lab PC (see section 11). |

How to run (fresh MATLAB each; this PC has R2026b without toolboxes, which is enough):

    cd 'Setup 7/tests/awg'
    matlab -batch "testAwgDriver"
    matlab -batch "testWalkEngine"
    matlab -batch "testAwgClasses"
    matlab -batch "compareGoldens"

## 11. Verification status

| What | Offline (this PC) | Lab PC |
|---|---|---|
| Phase 1 driver: unit tests | 11/11 pass | - |
| Phase 1 driver with today's classes: identical uploads, pulse-generator sequences and settings for all 12 golden configurations | 12/12 identical (re-run after phase 2: still 12/12) | - |
| Phase 2 engine (`testWalkEngine`) | 10/10 pass. The tests catch breakage: data unscrambled the wrong way round differ from the reference by 4e-3, and without the position check a lost trigger goes unnoticed and leaves 1.6e-3 in the data (threshold 1e-12) | with Rabi on it (phase 3) |
| Real transport (`visadev` I/O methods) | cannot be tested here | **`labDriverCheck` 2026-11-28, three runs: pass** (driver class, upload arrives, empty error queue, arms to state 1, `EnsureRunning` does not re-arm). Numbers in 11.1 |
| Sequencer position and forced jumps (`labDriverCheck` check 5) | runs end to end on the model (the dummy pulse generator does not trigger the model, so its checks fail offline by design) | **run 3: pass.** `SCSTep?` names the parked step ([1 3 1 3]); an IMM jump lands on step 1 and waits, but takes ~0.6 s (11.1) |
| Phase 3 Rabi on the engine | goldens: 12/12 (the 4 Rabis with the intended changes only); `testAwgClasses` 3/3; `testWalkEngine` 10/10 with the save check | **2026-11-29: works** after the lead-in fix: 0 retries, fits R^2 0.998-0.9997, 7.9x faster than classic. Walk vs classic: contrast 2.4 sigma, pi 2.1 sigma, f 0.3% (6.4 statistical sigma; drift or an ordering effect, unresolved) |
| Phase 5 Ramsey, Echo, T1 on the engine | goldens 12/12 (the 4 with their intended changes; without the zero-step change 7 XY8 points differ); `testAwgClasses` 15/15; `testWalkEngine` 10/10. The pre-rebuild T1 swaps its halves on 6 of 12 points on the simulator, the new one on none | **2026-11-29: works.** Ramsey, Echo and XY8 in walk mode, T1 classic; T1 = 5755 +- 74 us after the fit fix (section 10, phase 5) |
| Phase 4 CW and pulsed ESR on the engine | goldens 12/12 (the 3 CW ESRs with the intended burst change only; without it all 402 point-channels differ, so the test sees it); `testAwgClasses` 8/8; `testWalkEngine` 10/10 | **2026-11-29: works.** All four cells in walk mode, fits as expected; 5 vs 1 us padding agree within 1 sigma. Pulse Streamer timeouts on short CW runs (its 20 x sequence-time limit), all retried |
| Phase 6 call sites | driver 11/11, engine 10/10, classes 15/15, goldens 12/12; the kept graders pass; `calibPulseTimes`, `calibAmplitudeDiff`, `calibMwQuadrature`, `calibMwPair` run on the bench (their verdicts on simulated data mean nothing) | phase 7: each calibration once |
| A real run on the new driver | - | **the run script's cells, 2026-11-29** (phases 3-5 above) |

### 11.1 Lab results: position, jumps, and why the overhaul's jump mode failed

`labDriverCheck` on the lab PC, 2026-11-28, three runs (instrument: AWG70002A, firmware FV:8.0.0262.0):

| Measure | Run 1 | Run 2 | Run 3 |
|---|---|---|---|
| Small upload (2 waveforms + 1 sequence of 4 steps) | 58 ms | 59 ms | 58 ms |
| Arm (`Run` after `Stop`), 5 tries | 437, 227, 175, 97, 97 ms | 297, 98, 95, 107, 105 ms | 293, 100, 113, 94, 99 ms |
| `EnsureRunning` on an armed AWG | 6 ms | 6 ms | 6 ms |
| 650 x 2400-sample upload (Ramsey-sized, 6 MB) | 0.86 s | 0.94 s | 1.01 s |
| `SOURce1:SCSTep?` while armed | not a number (raw not printed) | `"1"`: a quoted step | `"1"` |
| Jump timing of a new sequence | - | `IMM` | `IMM` |
| `JUMP:FORCe FIRST` + `*OPC?` | - | 614 ms (IMM), 631 ms (END) | lands 617 ms, `*OPC?` 621 ms; short steps only: 618 / 625 ms |
| `*OPC?` on an idle instrument | - | - | 3 ms |

Run 2's step readings, taken 50 ms after each trigger on blocks of a short trigger step and a
0.3 s step:

| | Read | Means |
|---|---|---|
| Control: three triggers | [1 3 1] | triggers walk the blocks 1, 2, 1 |
| IMM: trigger, (park), jump, trigger | [1 1 1] | after the jump: on step 1, waiting (run state 1) |
| END: trigger, (park), jump, trigger | [1 3 3] | after the jump: still on step 3; it never landed |

Run 3's checks read the step only once the AWG is parked (0.45 s after a trigger), plus
timelines:

| | Read | Means |
|---|---|---|
| Control: parked step, trigger by trigger | [1 3 1 3] | **pass**: triggers walk the blocks, and `SCSTep?` names where it is parked |
| `SCSTep?` sampled every ~13 ms for 0.6 s after a trigger (block 1 holds a 0.3 s step) | 1 from 5 to 450 ms, then 3 | never 2: while a block plays, it still names that block's waiting step |
| IMM jump: parked on block 2, jump, then 0.45 s later; trigger, then 0.45 s later | 1, then 3 | **pass**: lands on step 1, waits for its trigger, and the trigger plays block 1 |
| Jump time, polling `SCSTep?` | lands at 617 ms, `*OPC?` at 621 ms; short steps only: 618 / 625 ms | the jump itself takes ~0.6 s, whatever is playing. The instrument does not answer while it jumps |
| END jump (timing set while armed) | 1 | landed, unlike run 2. Run 3 changed the timing after `Run`, run 2 before it; most likely the setting only applies from the next `Run`. Moot: no jumps are used |

**`SCSTep?` names the step the sequencer last waited on.** The manual (p. 2-273) says it reads
0 while waiting for a trigger. This instrument instead answers with the waiting step, as a
quoted string (`"1"`), which is why run 1's `str2double` read NaN. It keeps naming that step
while the block plays, and moves on when the block ends and the sequencer parks on the next
waiting step. So once a pass has finished, it names exactly where the walk is parked: armed
gives 1, parked on block 2 gives 3. That gives walk mode a per-pass position check for 13 ms.

**When the reading moves.** In the timeline the reading moved to 3 at ~450 ms after `pg.run`
returned, although block 1 plays for 0.3 s. About 150 ms is unaccounted for: either the trigger
leaves the Pulse Streamer that long after `pg.run` returns, or `SCSTep?` lags the sequencer.
For the per-pass check the cause does not matter, only that the parked step can take up to
~150 ms to show after `pg.run`. In a real walk the digitizer readout and processing come
between `pg.run` and the next pass and take about that long anyway. So the check runs just
before the next pass, and polls for up to 0.5 s if the step is not there yet. The engine logs
that wait per pass, which measures the delay on real runs without another dedicated probe.

**Forced jumps work, but take ~0.6 s.** With jump timing `IMMediate`, the default for a new
sequence, `JUMP:FORCe FIRST` sends a parked sequencer to step 1, where it waits for its
trigger instead of starting block 1 by itself. The jump takes ~0.6 s whatever the steps hold,
and the instrument does not answer queries meanwhile. Stop + `Run` takes ~0.1 s.

**Why the overhaul's jump mode gave scrambled spectra.** It jumped before every ESR point and
then triggered after `jumpSettleTime`: 10 ms by default. `esrJumpValidate` swept 0, 2, 5, 10,
20 and 50 ms, and all failed. The overhaul's "~3 ms" per jump timed only the write, not the
jump. Its own notes say the earlier runs that looked fine had a ~1.2 s `RSTate?` query sitting
after the jump, and that "every settle time would pass" with the per-point arm check on, which
costs the same ~1.2 s. All of it fits the measured ~0.6 s jump. Every wait it tried was
shorter, so most points were measured on the previous point's frequency, which in a random
order scrambles the spectrum (correlation +0.04). Jump timing was not the cause: a new sequence
jumps `IMMediate` by default.

**What walk mode takes from this (phase 2).**
- Before every pass after the first, check the position: `SCSTep?` must name block 1's first
  step. Poll for up to 0.5 s, since the reading can trail `pg.run` by ~150 ms. If it does, the
  previous pass received exactly the triggers it should, so its data are aligned, and the pass
  starts without re-arming. If it does not, a trigger was lost or extra: discard the previous
  pass, stop + `Run`, redo it. This replaces today's blind stop + `Run` before every pass
  (100-450 ms) with a check that usually costs 13 ms and also verifies the data.
- Stop + `Run` stays at the start of every average, where the new random order is uploaded
  anyway.
- Jumps are not used.

**Jump mode: not rebuilt (recommendation, 2026-11-28).** The user is open to it if done
properly. Done properly would mean:
- one sequence holding every point's block, with both channels as two tracks of it, so they
  jump together (the overhaul jumped each channel separately, paying twice);
- jump timing `IMMediate`, set before `Run`;
- per point: `JUMP:FORCe <block>`, wait until `SCSTep?` names that block (a measured landing,
  not a guessed settle time), the point's `pg.run`, then the position check.

That is correct by construction, and it costs the measured ~0.6 s per point plus one `pg.run`
per point. Walk costs nothing per point, because one `pg.run` covers every point. A 50-point
Rabi would pay ~30 s per average more in jump mode. Its only gain is a new random order every
average without re-uploading the sequence (~0.1-0.2 s per average in walk). Run 3 measured the
landing itself, not just `*OPC?`, so the 0.6 s is the jump's real cost. Where one pass cannot
hold every point (the sequence-step or digitizer limit), walk splits the sweep into sub-passes,
which is still faster.
