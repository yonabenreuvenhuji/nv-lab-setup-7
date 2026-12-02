# Merging DAQ_father_class into setup 7

A log of moving this repo (setup 7's code) onto the design of the lab repo's newest branch,
`DAQ_father_class`, while keeping setup 7's own work. Written to be shown to the lab and to
Lion. Newest step last.

| | |
|---|---|
| Lab repo | `https://github.com/BarGillNVLab/NV_LAB.git`, remote `upstream` here |
| Merged from | `upstream/DAQ_father_class` at `74f3549` (27 Nov 2026): 53 commits on top of `main`'s add_AWG merge (`593f616`) |
| Work branch | `daq-father-merge`, cut from `setup-7` at `6637c20`; the merge is commit `bca19c7` |
| Safety tag | `setup-7-before-daq-merge` = `6637c20`, the last setup-7 before this work (local tag) |
| Goes back into | `setup-7`, once the lab PC has run it |

---

## 1. Why

The lab repo has two lines:

- `main`: the original Google Drive code plus the `add_AWG` refactor, which replaced the
  `FrequencyGenerator` objects with a `SignalGenerator` that owns every frequency generator and
  AWG channel (json `signalGenerators`). `main` has not moved since 19 Nov 2025.
- `DAQ_father_class`: `main` plus a year of work, mostly by Lion. It is in practice the lab
  repo's master branch. It adds a `Daq` parent class (NI-DAQ and Arduino DAC, json `daq`),
  `buildSequence()` split out of `prepare()`, a second main window (`mainExp`) with a sequence
  builder, a scan loop, new hardware (Kinesis stages, E3631A supply, Laser Quantum power,
  waveplates), and many bug fixes.

This repo was forked from `main`. On 25 Nov 2026 setup 7's code was copied in from the Drive,
and the Drive's older core came with it: `FrequencyGenerator` back, `SignalGenerator` deleted.
Since then setup 7 gained a lot here: the R2026b upgrade, the Pulse Streamer without Java, the
main-window and experiment-window rehaul (fits, save status, past runs), the Helmholtz coil
calibration, and the AWG rebuild (walk engine).

**Decision (1 Dec 2026):** adopt `DAQ_father_class`'s design fully, keep setup 7's work on
top, and keep other setups' code working where it costs nothing, even though this repo only
runs setup 7. `main` is treated as old.

## 2. How the merge is done

A real `git merge` of `upstream/DAQ_father_class` into `daq-father-merge`, so git records the
branch as merged: merging it again later only brings its new commits.

A plain merge would not have moved us to their design. Git compares both sides with their
common ancestor, `main`. Seen from `main`, setup-7's "restore the Drive core" commit is a
deliberate undo of the refactor, so git would keep the undo everywhere the two sides did not
edit the same lines. The result would be a mix in which their new code calls a
`SignalGenerator` that no longer exists.

So the shared core files were merged by hand, three-way, against the right ancestor: the
**initial upload** (`ac2b08f`, 8 Apr 2025, a snapshot of the Drive). Both the Drive's copy
and the repo's refactor grew from that snapshot. Merging against it keeps both the Drive's
edits and the refactor, instead of one undoing the other.

Every change `DAQ_father_class` made to code setup 7 runs was also read, not only the
conflicts. Where the Drive never touched a region, git takes their version without a
conflict, and one such case would have changed setup 7's measurements (section 4).

## 3. Decisions, file by file

### Their version (the design we are adopting)

| Files | Note |
|---|---|
| `Physical/SignalGenerator/` (whole tree: `SignalGenerator`, `AWG/`, `FrequencyGenerator/`, SRS, SGT100A, Rigol) | `Physical/FrequencyGenerator/` is gone. SRS: their tcpclient version; our R2026b port of the old one is not needed. |
| `Setup/Setup.m` | json needs `daq` (with `type`) and `signalGenerators` |
| `Physical/NiDaq/` (`NiDaq` now a `Daq` subclass; `Daq`, `ArduinoDaq`, `ArduinoGP8413Dac`, `MyRioDaq`) | |
| `Sequence/Pulse.m`, `PulseGenerator.m`, `PulseStreamer/old/PH.m`, `Trackables/TrackablePosition.m` | the Drive never changed these since the snapshot (the port reopens one method of `Pulse`, section 7) |
| `ExpEcho`, `ExpEchoNpulse`, `ExpExtendedT1`, `ExpT1` (their `buildSequence`) | same |
| `ExpESR`, `ExpRabi`, `ExpRamsey`, `ExpMagneticFieldAlignment`, `Calibrations/ExpCalibrateDelays` | their `MWChannel` / SignalGenerator code. The Drive's small edits ride along: ESR default -35 dBm, Ramsey 10000 repeats, field alignment's width plot, calibrate delays without tracking. |
| `PulseStreamerNewClass`, `SwitchPgControlled`, `LaserGate`, `ViewLaserPart`, laser sources | outputs to 0 when cleared, the AOM switch checkbox follows the PG, Laser Quantum laser is never switched off automatically |
| Everything new in their branch | mainExp, sequence builder, ScanLoop, Kinesis, E3631A, waveplates, Arduino DAC, `src/.claude/skills` (see 6) |

### Ours (setup 7's)

| Files | Note |
|---|---|
| `Setup 7/` (all of it), `Gui/Helmholtz`, main window, `ExpFit`, `ExpFitParams`, AWG experiments, `ExperimentAWG`, `ExperimentAWGWalk` | their branch never touched these |
| Tektronix driver: `FrequencyGeneratorTektronixAWG`, `...Base`, `...Dummy`, `AwgScpiModel` | moved into `Physical/SignalGenerator/`, where their copy was. Put on their base class in the port (section 7). |
| `Physical/Spcm/Spcm.m` | setup 7's photodiode "dual input" (`hasDualInput`), `photodiodedummy`, `signalUnits`, plus their new json switch and Arduino types |

### Both, combined by hand

| File | What was combined |
|---|---|
| `Experiment/Experiment.m` | Their properties, SignalGenerator `prepareInternal`, `prepareExperimentCounter` (DAQ-error recovery), `validateCellInput`, `setFGparams`, `loadAWG`, `buildSequence`, `guiParameterSpec`, `askQuestions`, `normSig`, robust experiment discovery. Ours: fits (`fit`, `autoFit`, `fitOf`), save state (`saveToFile`, `saveStatus`), past runs, plot style, `pulseRepeatsPerRun` (walk engine), the photodiode in volts. Details in section 4. |
| `Experiment/Sequence/Sequence.m` | their plotting fix (draws into the given axes) with our label `t (\mus)` |
| `Helper/PathHelper.m` | both sets of helpers (ours: `getPathToSrc`, `getPathToRepo`, `getPathToSaves`; theirs: `getSourceSubfolder`, `addSourceFoldersToPath`); setups 9 and 10 both listed |
| `Gui/Laser/ViewLaser.m` | our restyled laser section, plus their "Measured" power row for lasers that report power |
| `Gui/Experiment/ViewExperimentPlot.m` | our window, plus their two controls. Autosave on/off is a ticked item on the Save button's right-click menu (the status beside Save already shows it). "Subtract BG" is a checkbox that appears only for experiments with `backgroundKcps` (their ExpESR). |
| `FrequencyGenerator/FrequencyGeneratorWindfreak.m` | theirs, plus Lion's SynthHD PLL-enable fix, which was on the Drive but not in his branch |

### Drive-only edits not carried over

- Yarden's SynthHD "channel 2 only" edits (Jan 2026) in `FrequencyGenerator.m` and in
  `Experiment.prepareInternal` (`synthhd-2-SN-NA`). They are workarounds for another setup's
  generator, they live in code their design replaces, and setup 7 has no SynthHD.
- The Drive's frequency-generator handling in `Experiment.prepareInternal` and `wrapUp`,
  replaced by their `SignalGenerator` flow.

## 4. Behaviour kept or fixed on purpose

1. **Photodiode normalisation kept (setup 7's measurements).** In `processData`, the Drive
   divides each repeat's signal by its own reference before averaging, which cancels laser
   drift between repeats (Yachel, Mar 2025). `DAQ_father_class` commented that out (it had
   been applied to photon counters too) and reports the ratio separately as `normSig`. Since
   the Drive never edited those lines, git took their version silently. Restored for the
   photodiode only; `normSig` is still computed, and for the photodiode it equals the
   per-repeat ratio.
2. **One autosave per run, not two.** Their `run()` calls `obj.save` at the end, but
   `SaveLoadCatExp` already autosaves on the "paused" event a moment earlier. Reading the
   code, every run then leaves two files: one named by the start time and one named by the
   end time, with the end time saved as "start". Here the paused-event autosave is the only
   one. Their printout of why and where it saved (`[ESR] Autosaved (run completed, 20
   averages)`) is kept. A manual Save keeps the run's own file name (setup 7's save-state
   fix), instead of their "regenerate the file name on every save".
3. **`checkState` fixed.** Their rewrite inverted the test: it rejected 0, +1 and -1, the
   only valid values. Nothing calls it today.
4. **Setup 7's input configuration.** Their `prepareInternal` sets the differential input
   through `spcm.hasDiffInput` / `hasLaserRef`. The only detector with that input is setup
   7's photodiode, whose Drive version replaced it with "dual input" and removed those
   methods. That block stays out, as on the Drive.

## 5. Checks

Run on 1 Dec 2026, in MATLAB R2026b on the dev PC, with no hardware. Three trees were
compared: setup-7 before the merge, `DAQ_father_class` as it is, and the merge.

**Every class loads as it did before.** Each classdef file in `src/` and `Setup 7/` was
loaded through its metaclass. That parses the file and its superclasses, so a property
declared twice, an override with the wrong access, or a syntax error all show up.

| Tree | Classes | Do not load |
|---|---|---|
| setup-7 before the merge | 380 | 32 |
| `DAQ_father_class` | 397 | 36 |
| the merge | 421 | 39 |

- The 32 that fail on setup-7 still fail after the merge, and nothing that loaded before
  fails now. Setup 7's AWG experiments, `ExperimentAWG`, `ExperimentAWGWalk`, the
  experiment window and the Helmholtz GUI all load. (The 32 are old: the GIA calibration
  set, ANC stages, TimeTagger, and `SaveLoad`, which needs `C:\lab\setupInfoLocation.json`
  and that file is not on the dev PC.)
- The 7 others come with their branch and fail there too: five experiments that still
  declare `phase` (their commit `093992c` fixed fourteen others the same way), `MyRioDaq`
  (`checkError` access), and a syntax error in `WavePlateStage/ClassK10CR1.m`. They are
  left for a follow-up commit, so this merge stays a merge.

**No new duplicate names.** Nine `.m` names exist twice, the same nine as before the merge.

**Code analyser on the hand-merged files** (`Experiment`, `ViewExperimentPlot`,
`ViewLaser`, `Spcm`, `PathHelper`, `Sequence`): every new message is in code taken unchanged
from their branch. Most are style notes; one is their `buildSequence`, which errors on
purpose in the base class. None is in a merged region.

**Not run at this step:** setup 7 itself. It could not start yet: the json was still in the old
format, and the Tektronix driver still expected the old base class. Section 7 does that.

## 6. Worth knowing

- `src/.claude/skills/ponytail*` came with their branch (Lion installed them: instruction
  files for Claude Code, no code). Claude Code sessions in this repo now offer them as skills.
- `src/helperFunctions/fits/ESRsensitivity.asv` is a MATLAB editor autosave that is tracked in
  their branch, though their `.gitignore` now ignores `*.asv`.
- `Experiment.checkAmplitude` and `checkPhase` call `FrequencyGenerator.nChannelsAvailable`,
  which in their branch ends in `SignalGenerator.getFG`, called but never defined. So setting
  a two-element amplitude (setup 7's `-16 + [0 0]`) errors there. The port defines it
  (section 7).
- Upstream leftovers kept as they are: 65 older experiment files here (78 in their branch)
  still set `freqGenName` or call `getFgName`, which their `Experiment` no longer supports, so
  they would stop when constructed, in their branch as well. Setup 7 does not run them.

## 7. The port: setup 7 on `SignalGenerator` (1 Dec 2026)

The rule for this step: the AWG overhaul (the rebuilt Tektronix driver, the walk engine and the
experiments on it) is how setup 7 works, so it must not change. Only what connects it to the
rest changed, and the commands the AWG and the Pulse Streamer receive were checked to be the
same as before.

### What changed

| File | Change |
|---|---|
| `Setup 7/jsons/setupInfo.json` | `niDaq` → `daq` with `"type": "nidaq"`. `frequencyGenerators` + `microwave` → one `signalGenerators` entry: the Tektronix (same address, limits and trigger) with `"isFreqGen": true` and two `fgChannels`, MW (PS channel 5, delays 0.1738 / 0) and MW2 (channel 6, 0.1791 / 0), which carry the old `microwave` settings. |
| `FrequencyGeneratorTektronixAWGBase.m` | Constructor passes two outputs to their base. Overrides `initialize` and `queryValue` so startup does what it did before: read the FGEN settings and output states, write nothing. (Their base's `initialize` writes each value back, and its `queryValue` never sends the query.) Nothing else in the driver changed. |
| `ExperimentAWG.m` | Finds the AWG through `SignalGenerator`. Their `Experiment` runs its own generator steps for every experiment; for the AWG experiments these now do what the old base did: at prepare, connect, set each output's FGEN power, check the frequency against the AWG's limits; at the end, the driver's disconnect (stop, both outputs off, unless keepOn). It no longer turns frequency/amplitude into cells or switches outputs (on the Tektronix that would mean FGEN mode). `MWChannel` stays as the experiment set it ('MW' by default, as before). |
| `SignalGenerator.m` (theirs) | Adds `getFG`, which their `nChannelsAvailable` and `getDefaultFgName` call but which did not exist. Startup stores what the generators report instead of writing it back: on the Tektronix the write-back meant stopping the AWG or putting it in FGEN mode. On other generators it re-sent the values just read, except that an output whose state could not be read was switched off; now it is left as it is. |
| `FrequencyGenerator.m` (theirs) | `getFG()` with no argument returns the generators, as before `SignalGenerator` (setup 7's tools and many older experiments call it that way). Knows the dummy AWG type. |
| `Sequence/Pulse.m` (theirs) | `getOnChannels` is public again. Their branch had restricted it to `Pulse`, `Sequence` and `PulseGenerator`, but the walk engine reads its sequence with it. Changing a pulse stays restricted. |
| `calibChannelDelays`, `calibLastDelay`, `pgDelayAudit` | Read the MW / MW2 gate delays and the trigger delay from `signalGenerators` (and print those json paths). |
| `offlineSetupJson`, `tests/awg/awgTestSetup` | Build the dummy setup from the new json keys. |
| `NiDaq/MyRioDaq.m` (theirs) | `checkError` / `reset` public, as in `Daq`, so the class loads. |

Unchanged on purpose: the walk engine, every AWG experiment, the driver's waveform, sequence,
run and FGEN code, the run scripts. Setup 7's tools still find the AWG with
`FrequencyGenerator.getFG()`.

### Checks

**The AWG overhaul's offline bench, before and after.** The twelve golden configurations
(CW ESR ×3, pulsed ESR, Rabi ×4, Ramsey, Hahn echo, XY8, T1) were run on setup-7 as it was
before the merge and on the port, on the dummy AWG and simulated detector, with every SCPI
command recorded. 13 of 13 runs are identical (the twelve, plus Rabi with keepOn = false to
check the end of a run):
- the same SCPI commands, in the same order, 44,693 in all;
- the same AWG content for every point and channel, and the same pulse-generator sequence;
- (correction, 1 Dec evening: this line first said the sequence sent to the Pulse Streamer was
  compared too. It was not: the bench's dummy pulse generator never applies the channel delays,
  so both sides of that comparison were empty. It was then checked separately, see "First lab
  run" below);
- the same measured data, bit for bit;
- all twelve still match the goldens recorded before the AWG rebuild.

Startup ends with the instrument and the pulse-generator channels (names, numbers, delays) as
before. Its command log (also recorded) starts with the same 13 commands in the same order,
then 12 more, all queries: the two outputs' FGEN phase (the old code read these on the real
instrument too, but not on the dummy, by a name check), then `SignalGenerator` reading both
channels' frequency, power, output and phase.

**Experiment-window tests** (the window rehaul's harness, t1-t6 and t8, on the dummy setup),
both trees: the same checks pass on both, 33 in all, and each test stops at the same place on
both. Those stops are in parts of the tests that predate the 30 Nov window changes (the old view
radio buttons, the parameter table now in its own window, a probe class for the removed virtual
detuning). The one difference is t4, which builds the non-AWG `ExpT1`: that class still sets
`freqGenName`, so it fails on the port as it does in their branch. Setup 7 does not use it (the
run script uses `AWGExpT1`). The same check with a setup 7 AWG experiment without a fit
(`AWGsensingSingleDriveCont`) passes on both: no fit panel, Save off, "No data".

**Main windows, dummy hardware:** setup 7's main window (`mainOffline`) and their `mainExp`
both open on the port. An AWG Rabi window opens in each, and `mainExp`'s parameter table lists
its 68 parameters. (Running an AWG experiment on `mainOffline`'s photodiode dummy stops at
`segmentDuration`, a property the dummy lacks; it stops the same way on setup-7 before the
merge.)

**Class loading** (as in section 5): 38 of 421 classes do not load, one fewer than at the
merge (`MyRioDaq` now loads); nothing newly fails.

**Autosave:** one AWG Rabi run with autosave on leaves exactly one file, on both trees, and the
window's save status names it. The port also prints why and where it saved
(`[AWG Rabi] Autosaved (run completed, 2 averages)` and the path).

**Setup 7's offline tests**, 22 suites, each in a fresh MATLAB, both trees: all pass on both,
with the same lines. The AWG overhaul's own suites: driver (11 checks), walk engine (10), AWG
classes (15: walk data equal classic data point by point, and a second run hits the load
cache), walk reduce (34), walk audit (11), walk compare metrics (10). The fits: ESR (52),
Ramsey (20), Echo (28), T1 (23), T1 gate (26), fit plots (42), contrast metric (4). The
calibrations: level 2 fits, B1 predict, B1/Rabi chain, coil matrix, field pipeline, Helmholtz
limits, the Helmholtz offline rig, MW pair chain, MW quadrature.

### Behaviour that differs, and why

- **MW contrast scans** (a scan option, `isMWContrastScan`): the scan sets the default
  generator's frequency, amplitude and output. In the old code the AWG's output was never
  switched on: an edit for another setup's SynthHD ("channel 2 only") together with an output
  state the driver could not parse made every output command a no-op. Now it does what the
  option says: an FGEN tone on both outputs during the scan, output off at the end.
- **Their `changeSequence`** edits the running sequence in place. Setup 7's current code never
  calls it (the pre-rebuild AWG experiments did), so it does not touch setup 7's runs.

### Not changed, from their branch

The five experiments that still declare `phase` (`ExpACsensing`,
`ExpEchoNpulseWithACMagnetic`, `ExpEchoNpulseWithACMagnetic1Tau`,
`Exp2DEchoNpulseWithACMagnetic1Tau`, `Exp2DRabiPhaseMatch`) need their own `phase` renamed, not
deleted; Lion's commit `093992c` says the same. `WavePlateStage/ClassK10CR1.m` has a second,
unfinished class pasted after its end. All six fail to load in their branch too.

### First lab run (1 Dec 2026): CW ESR walk loses position

`setup7Session` started (the warnings are the five upstream experiments above, plus two that
were there before the merge). `labDriverCheck`: all checks pass except the parked-step control,
`[1 3 1 2]` instead of `[1 3 1 3]`; its timeline shows `SCSTep?` moving to step 3 about 450 ms
after a trigger, where the 28 Nov run saw about 300 ms. The run script's zero-field ESR cell:
every walk run failed its position check, "parked on step 5" on the first try (two extra
blocks) and on step 3 or fine on retries (68 retries in 50 runs). On 29 Nov the same cell ran
with 0 retries.

Checked offline since:
- the sequence the Pulse Streamer is sent for that cell (the real delay correction, then the
  Pulse Streamer's conversion to whole ns), on setup-7 before the merge and on the port, for
  `delayBetweenDetections` from 2 to 20 µs: identical to the nanosecond, with exactly one trigger
  edge per repeat (202 per run). Their single-precision delay subtraction moves edges by at most
  9 ps, which the rounding to whole ns removes;
- `getRawData` and the walk's per-run steps are unchanged, and no listener of the pulse
  generator's new "outputs zeroed" event sends the Pulse Streamer a command;
- "Saving VISA resource objects to a MAT-file is not supported": the AWG ESR save holds the
  AWG object on both trees (`myStruct.AWGESR.AWG`), so it predates the merge; only the real
  driver holds a VISA session. The '\c' escape warning does not occur offline on either tree,
  so it comes from a lab-only path.

So far nothing in the port explains extra triggers. Next: the same three steps on the old code
(`setup-7`) on the lab PC, to tell the port from the hardware.

**A/B on the lab PC, same evening:** on `setup-7` (before the merge) `labDriverCheck` passed every
check and the ESR cell ran without a retry. Back on `daq-father-merge`, the ESR retries came back
the same way; `labDriverCheck`'s control failure did not (its `SCSTep?` timeline read about 445 ms
on both branches, at the edge of the check's 0.45 s wait: a timing flake, not the port). This
pointed at the port. It was not the port (below): what ran before the ESR decides it, not the
branch.

**Lab probe:** `Setup 7\tests\awg\labWalkProbe.m`. Run after `setup7Session` on each branch:
1. triggers per `pg.run`, counted by the AWG itself: a chain of 1000 zero steps (no microwave),
   streamed with the ESR's own Pulse Streamer sequence, three ways (re-armed, uploaded again
   before each run, and with the digitizer as the walk uses it);
2. one ESR average under the MATLAB profiler: how often each pulse-generator, Pulse Streamer,
   switch, DAQ, digitizer, AWG and event method ran, and the walk's retries.
The difference between the branches should point at what the port adds.

**Probe results (both branches, same evening):** part 1, exactly 202 triggers per `pg.run` in
all three ways on both branches. Part 2, one ESR average: 0 retries on both, the port included.
The probe ran straight after `setup7Session`; the failing ESRs had run after `labDriverCheck`.

**Cause.** `labDriverCheck` sends its test triggers with `pg.fixDelays = 0` and leaves it at 0.
The walk decides whether to add its lead-in (`withLeadIn`, the 29 Nov fix) from
`pg.fixDelays`, before `prepareInternal` copies the experiment's `fixDelays` (1) into the pulse
generator. So the first walk prepared after `labDriverCheck` streams without the lead-in. The
trigger is then delay-corrected and wrapped, giving 203 edges per run instead of 202, and the AWG
ends on block 2.
- **The bench reproduces it** on setup-7 before the merge and on the port alike (`labDriverCheck`'s
  pulse, then the run script's ESR): 203 triggers per run, "parked on step 3". It is not the
  port.
- **The lab pattern fits.** A run that starts on step 1 ends on step 3. `SCSTep?` can still read 1
  just after a run (it trails by up to about 0.45 s), so now and then such a run passes. The next
  run then starts on step 3 and ends on step 5.
- **Other triggers.** Anything else that leaves `pg.fixDelays` at 0 does the same, e.g. the
  level-1 `calibChannelDelays`.
- **Open question.** Why the setup-7 ESR in the A/B above ran clean is not known. Its code does
  the same thing (same bench result), so something in that session must have set the flag back
  to 1 first. Any experiment's prepare does that.

**Fix (uncommitted):** `ExperimentAWGWalk.withLeadIn` now reads the experiment's `fixDelays`,
the value `prepareInternal` gives the pulse generator, not the pulse generator's leftover one.
- **The lab order on the bench:** before the fix, 203 triggers per run and 5 retries on run 1, on
  both trees. After it, 202 triggers and 0 retries. A fresh session is unchanged.
- **Golden bench:** 13 of 13 runs identical to setup-7 before the merge (commands, uploads, data).
- **New test in `testWalkEngine`:** `leadInDespiteStaleFixDelays` (pg.fixDelays left at 0, then
  a walk) fails on the pre-merge code (5 retries) and passes with the fix. All 11 engine tests
  and 15 class tests pass.

**Also seen in the probe, not the cause.** The port's Pulse Streamer calls were slower in that
session:
- `rearm`: 44 ms per call against 2.8 ms;
- the upload: 243 ms against 21 ms;
- `pg.run` + read, per 50 runs: 29 s against 24 s.

`PulseStreamer.m` and `PulseStreamerNewClass.run` are unchanged by the merge. To check on the
next probe run.

**Checked, 2 Dec 2026: it was that session, not the code.** `labWalkProbe` on `main` (`5a33bb1`,
the merged code), lab PC, fresh batch MATLAB after `setup7Session`:

| | setup-7, 1 Dec | port, 1 Dec | main, 2 Dec |
|---|---|---|---|
| `rearm` per call | 2.8 ms | 44 ms | 3.5 ms |
| upload (`streamEncodedSequence`) | 21 ms | 243 ms | 20 ms |
| `hasFinished` poll per call | 9.5 ms | 11.5 ms | 4.6 ms |
| `pg.run` + read, 50 runs | 24.0 s | 29.2 s | 18.7 s |

Triggers: 202 per run in all twelve part-1 runs (A, B, C); the ESR average had 0 retries, 0
re-arms. The batch MATLAB hung on exit after the stages disconnected (AWG outputs had been switched
off first) and was stopped by hand.

**Lab, with the fix (`941be60`, 1 Dec 2026):** `setup7Session`, then `labDriverCheck`, then every
cell of the run script. Everything ran and looked right, including the ESR right after
`labDriverCheck` (Yona).

## 8. What is left

1. **Lab PC, switch-over:** done on 1 Dec (section 7). The json question settled itself:
   `setup7Session` starts only with the converted json (`Daq.create` reads its `daq` block).
   `pgDelayAudit` gave the same verdict as before the merge: its model of the level-2 scan
   finds a negative duration at every gap, on both branches, with the same numbers. It runs
   no hardware, and the scan itself already skips unsafe gaps. Its table had lost MW2. The
   port's json reader looped over the two `fgChannels` as a column, and a MATLAB `for` loop
   over a column runs once. `calibLastDelay`'s safe-gap floor had the same bug, but there it
   made no difference (MW2's off - on is negative). Both are fixed.
   - `git fetch`, check out `daq-father-merge`.
   - Find where `C:\lab\setupInfoLocation.json` points. If it is the repo's
     `Setup 7\jsons\setupInfo.json`, the json is already converted. If it is another file,
     make the same change there (section 7, first row).
   - Start setup 7 the usual way, `[jsonLocation, h, awg] = setup7Session;` (as in
     runScriptBasicExpAWG; it runs `main`, loads the Helmholtz state and finds the AWG; no
     change needed). Then `labDriverCheck(awg)` (Setup 7\tests\awg; emits no microwave).
   - Run the run script's cells once each: CW ESR, Rabi, Ramsey, Echo, T1.
   - `pgDelayAudit` (level 2) to confirm the pulse-generator delays.
   The full calibration ladder is not needed for this change: the bench shows the AWG and
   the Pulse Streamer receive what they did before. Run it if the lab results say otherwise.
2. **Merged, 1 Dec 2026.** `setup-7` and then `main` fast-forwarded to `daq-father-merge`. Both
   were ancestors of it, so the merge needed no merge commit. **`main` is now the lab PC's
   branch.** The lab's repo stays configured as the remote `upstream`: later `DAQ_father_class`
   changes come in as plain merges (section 2). The tag `setup-7-before-daq-merge` marks
   setup 7 before all this. It exists only on Yona's PC, not on GitHub.
