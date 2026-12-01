# Merging DAQ_father_class into setup 7

A log of moving this repo (setup 7's code) onto the design of the lab repo's newest branch,
`DAQ_father_class`, while keeping setup 7's own work. Written to be shown to the lab and to
Lion. Newest step last.

| | |
|---|---|
| Lab repo | `https://github.com/BarGillNVLab/NV_LAB.git`, remote `upstream` here |
| Merged from | `upstream/DAQ_father_class` at `74f3549` (27 Nov 2026), 53 commits after `main` |
| Work branch | `daq-father-merge`, cut from `setup-7` at `6637c20` |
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
| `Sequence/Pulse.m`, `PulseGenerator.m`, `PulseStreamer/old/PH.m`, `Trackables/TrackablePosition.m` | the Drive never changed these since the snapshot |
| `ExpEcho`, `ExpEchoNpulse`, `ExpExtendedT1`, `ExpT1` (their `buildSequence`) | same |
| `ExpESR`, `ExpRabi`, `ExpRamsey`, `ExpMagneticFieldAlignment`, `Calibrations/ExpCalibrateDelays` | their `MWChannel` / SignalGenerator code. The Drive's small edits ride along: ESR default -35 dBm, Ramsey 10000 repeats, field alignment's width plot, calibrate delays without tracking. |
| `PulseStreamerNewClass`, `SwitchPgControlled`, `LaserGate`, `ViewLaserPart`, laser sources | outputs to 0 when cleared, the AOM switch checkbox follows the PG, Laser Quantum laser is never switched off automatically |
| Everything new in their branch | mainExp, sequence builder, ScanLoop, Kinesis, E3631A, waveplates, Arduino DAC, `src/.claude/skills` (see 6) |

### Ours (setup 7's)

| Files | Note |
|---|---|
| `Setup 7/` (all of it), `Gui/Helmholtz`, main window, `ExpFit`, `ExpFitParams`, AWG experiments, `ExperimentAWG`, `ExperimentAWGWalk` | their branch never touched these |
| Tektronix driver: `FrequencyGeneratorTektronixAWG`, `...Base`, `...Dummy`, `AwgScpiModel` | moved into `Physical/SignalGenerator/`, next to their copy's place. Still written for the old base class: adapting it is the port (section 7). |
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
   end time, with the end time saved as "start". Here the paused-event autosave is the only one. Their printout
   of why and where it saved (`[ESR] Autosaved (run completed, 20 averages)`) is kept. A
   manual Save keeps the run's own file name (setup 7's save-state fix), instead of their
   "regenerate the file name on every save".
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

**Not run yet:** setup 7 itself. It cannot start in this state: the json is still in the old
format, and the Tektronix driver still expects the old base class. That is the next step.

## 6. Worth knowing

- `src/.claude/skills/ponytail*` came with their branch (Lion installed them: instruction
  files for Claude Code, no code). Claude Code sessions in this repo now offer them as skills.
- `src/helperFunctions/fits/ESRsensitivity.asv` is a MATLAB editor autosave that is tracked in
  their branch, though their `.gitignore` now ignores `*.asv`.
- Upstream leftovers kept as they are: `Experiment.checkAmplitude`, `checkPhase` and
  `getFgName` still call `FrequencyGenerator.nChannelsAvailable` / `getDefaultFgName`, which
  their `FrequencyGenerator` no longer has. 65 older experiment files here (78 in their
  branch) still set `freqGenName` or call `getFgName`, which their `Experiment` no longer
  supports, so they would stop when constructed, in their branch as well. Setup 7 does not
  run them; setup 7's own `ExperimentAWG` is ported in the next step.

## 7. What is left

1. **Port setup 7 onto `SignalGenerator`** (the plan from `SETUP7_SYNC_NOTES.md` section 5):
   - setup 7's json: `niDaq` becomes `daq` with `"type": "nidaq"`; `frequencyGenerators` and
     `microwave` become one `signalGenerators` entry for the Tektronix, with MW (PS ch 5) and
     MW2 (ch 6) as its channels.
   - Tektronix driver on their `FrequencyGenerator` base: `numChannels` in the constructor,
     their `createCommand`, `queryValue`, and no FGEN switch from the base's startup queries.
   - `ExperimentAWG` / `ExperimentAWGWalk`: find the AWG through `SignalGenerator`, and keep
     the base's `validateCellInput` / `setFGparams` from turning frequency and amplitude into
     cells or switching the AWG to FGEN mode.
   - the `FrequencyGenerator.getFG()` calls in `Setup 7/` tools.
2. **Test here without hardware** (dummy setup, the fit and window suites).
3. **Lab PC:** run setup 7, then the calibration ladder (levels 0 to 4). Their
   `PulseGenerator.changeSequence` edits the running sequence in place, and the AWG
   experiments call it at every tau point.
4. **Merge `daq-father-merge` into `setup-7`.** Same day, update `C:\lab\setupInfo.json` on
   the lab PC to the new json format.
