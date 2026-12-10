# nv-lab-setup-7: control software for setup 7

**This file is read at the start of every session.** It holds what every session needs and nothing more: the goal, the
premise, the rules, the words, the map, the working agreement. The detail lives in the files it points to. Keep it
short: everything here is read every time, so every line costs attention against every other line.

**Every session starts** by reading this file, `TODO.md` and the latest `reports/<date>.md`, and **ends** by writing
`reports/<today>.md`. This record is what carries the work between sessions, Claude accounts and machines: nothing
important may live only in a conversation or in `~/.claude` on one PC. **Do not use Claude's auto-memory for this
repo:** what would go there goes into this file or the record instead.

Sections have stable ids: cited as `§3` within this file, and with the file's name from elsewhere
(`notes/README.md` shows the form). **Never renumber**; append, or supersede.

| file | holds | ids | add to it when |
|---|---|---|---|
| **this file** | the rules, the premise, the words, the map, the working agreement | `§1`… | a rule or convention changes |
| `docs/requirements.md` | what the project must do or answer, with its source | `R1`… | someone asks for something |
| `docs/decisions.md` | each choice: context, decision, consequences, status | `A1`… | a choice is made, changed or reversed |
| `notes/<topic>.md` | the trail: evidence, proposals, rulings, results by date | a letter per file | a topic is worked on |
| `notes/workflow.md` | how we work here: lessons about working together, as they happen | `W1`… | the way of working goes wrong, or well |
| `Setup 7/md/*.md` | the long technical logs written before this record existed (§7) | their own numbering | their topic comes back; new topics go to `notes/` |
| `TODO.md` | the single task list | `T###` | anything is left open |
| `reports/<date>.md` | one digest per session, ending with where to pick up | — | a session ends |
| `docs/handbook.md` | why these rules exist: the lessons, and the episodes behind them | cited as "handbook 3.4", with no section marker | a lesson learned here would hold in any project, and Yona agrees |

<a id="1"></a>
## 1 Standing rules: the short list

1. **Record as you go.** A choice goes to `docs/decisions.md`, a request to `docs/requirements.md`, and anything left
   open (a next step, a check, a question) to `TODO.md`, at the moment it comes up.
2. **Lead with the claim and its assumption.** Put the specific, correctable claim first, with what it rests on, and
   mark where the evidence runs out. A wrong specific claim is worth more than a vague safe one.
3. **State the expected result before judging data** (§6.2), and run a positive control before calling an effect
   absent.
4. **Report before deleting or moving** anything a person placed, and any data.
5. **Nothing is downloaded or installed without approval**, and no other environment on the machine is touched (§8).
6. **The AWG overhaul is the basis of setup 7: never change its behaviour.** Change only the glue around it. Before
   and after any change on its path, run the golden bench (§6.1) and report every difference
   ([`docs/decisions.md` §A3](docs/decisions.md#A3)).
7. **Git on this repo is free; `upstream` is not.** Any git command on this repo and `origin` may run without asking,
   commit and push included; say in the reply what was committed and pushed. Anything that touches `upstream` (fetch,
   pull, merge, push) needs Yona's OK first, every time.
8. **Axis labels put units in parentheses**: `frequency (MHz)`, `pulse duration \tau (\mus)`, never `[MHz]`. This
   covers every xlabel/ylabel/colorbar, `ExpParameter.label` and `ExpPlotStyle`'s label constants.
9. **Never hardcode the MW resonator dip.** It moves (~2820 MHz in old code, ~2763 MHz on 26 Nov 2026). Detect it from
   the data, report it as its own component, keep it out of the field solve.
10. **Fit extras stay opt-in.** Starts, limits, fixed parameters and similar must not clutter the experiment windows
    by default.
11. **Offline is not the lab.** A pass on the personal PC's dummy hardware is a claim about the code, not the setup; say which
    one a result comes from.

<a id="2"></a>
## 2 Goal and premise

<a id="2.1"></a>
### 2.1 The goal

Setup 7 measures **ensembles of NV centres in dense NV diamonds**, and its point is **dynamical decoupling and noise
reduction** in them: the AWG lets it apply very specific pulse sequences, and new sequences and experiments will keep
being added. This repo is the MATLAB code that runs it: CW and pulsed ESR, Rabi, Ramsey, Echo/XY8 and T1, a five-level
calibration ladder, and the main and experiment windows with their fits. Success: these run reliably and fast on the
lab PC, the fits are ones Yona trusts, new pulse sequences are quick to build (§6.1), and upstream fixes still arrive
by plain merges.

<a id="2.2"></a>
### 2.2 The non-obvious premise

**Setup 7 is built unlike the lab's other setups**, and reasoning from a confocal single-NV setup gets it wrong:

- **Not confocal.** A wide, high-power green beam lights the whole diamond: up to 10 W; about 3 W before the AOM at present (2 Dec 2026), and what reaches the diamond is not measured.
- **A photodiode, not an SPCM** (Thorlabs DET100A2), read by a digitizer: it takes the angles and the power. Its cost
  is a lowish bandwidth. The signal is a voltage, not counts.
- **Dense NV diamonds** (now DNVB1), measured as an ensemble.
- **A Tektronix AWG** shapes the MW pulses, and **both AWG channels drive one resonator**, for a more homogeneous MW
  area. The resonator has its own dip in ESR sweeps (§1 rule 9).
- **A Pulse Streamer** does the timing, and Helmholtz coils set the field.

The AWG runs in **walk mode** (one sequence per MW output, a block per sweep point, stepped by triggers; §3). It is
simple, but one extra or missing trigger edge spoils a run, so pulse timing, delays and the lead-in are never cosmetic.

<a id="2.3"></a>
### 2.3 Hard constraints

- **Two machines.** Yona's personal PC (`LAPTOP-TDMTI6OF`): MATLAB R2026b, no toolboxes, no instruments, so
  everything runs on dummy drivers and a simulated detector. The lab PC (`DESKTOP-32M8U82`, R2026b, repo at
  `C:\Users\Owner\nv-lab-setup-7`; `C:\lab\setupInfoLocation.json` points at the repo's `Setup 7/jsons/setupInfo.json`):
  the instruments, where results are real. Claude may run on either; on the lab PC it can run the setup and see it
  work. Check `hostname` at the start of a session to know which one this is (§8 says what each allows).
- **R2026b only:** no compatibility code for R2023b or older.
- **The Pulse Streamer times out** at 20× the sequence time, so short CW runs hit it; the walk retries them.
- **`SCSTep?` trails** the AWG's real position by up to ~0.45 s after a trigger.
- **This repo is a fork** of `BarGillNVLab/NV_LAB` (remote `upstream`) and will not go back upstream, but other setups'
  code should keep working where that is cheap.

<a id="3"></a>
## 3 Vocabulary

| term | meaning |
|---|---|
| walk / classic / jump / FGEN | AWG modes. Walk: one sequence per MW output with a block per sweep point, in a new random order every average, stepped by Pulse Streamer triggers, its position checked after every run; the default for every walk-capable experiment. Classic: one point at a time, for comparison. Jump and FGEN: diagnostics only (jump failed in the lab, an IMM jump takes ~0.6 s) |
| DNVB1 | the dense NV diamond in the setup now |
| the resonator | the MW resonator both AWG channels drive |
| the engine | `src/Experiment/ExperimentAWGWalk.m`, which every AWG experiment on walk subclasses |
| the overhaul / AWG rebuild | the driver rebuild and walk engine of 28–29 Nov 2026 (`Setup 7/md/AWG_REBUILD.md`) |
| goldens, the golden bench | records of the pre-rebuild code's runs in `Setup 7/tests/awg/golden`, and `compareGoldens`, which diffs the current code against them |
| lead-in, gate, burst, padding | parts of the walk's Pulse Streamer sequence; see `AWG_EXPERIMENT_GUIDE.md` |
| MW1, MW2 | the two AWG MW outputs (`fgChannels`) |
| level 0–4 | the calibration ladder in `Setup 7/calibrations/level N` |
| `upstream`, DAQ_father_class | the lab's repo and its branch that is in practice its master; its `main` is old |
| `ac2b08f`, "the Drive" | the initial upload: the Google Drive snapshot both lines grew from; the base for three-way merges |
| lab PC / personal PC | the PC at the setup / Yona's laptop, no instruments (§2.3) |
| `setup7Session` | how setup 7 starts: runs `main`, loads the Helmholtz state, finds the AWG |
| \|0>, \|1> projections | the two readout halves in pulsed experiments; the window's projection picker shows one or both |

<a id="4"></a>
## 4 Map of the folder

```
Setup 7/           everything specific to setup 7
  experiments/     the run scripts (runScriptBasicExpAWG is the everyday one)
  functions/       the library: setup7AddPath, setup7Paths, setup7Session at the top; then session/, fits/
                   (*FitRobust.m, fitStyle), signal/ (walkReduce: the engine calls it), esr/, sensitivity/
  diagnostics/     hardware probes, for when something looks wrong: awg/, detection/, walk/
  analysis/        the scripts behind a note's numbers, one folder per notes/<topic>.md
  calibrations/    the level 0–4 ladder, with the code only one calibration uses; results/<date>/ are measured
                   outputs, never edited
  jsons/           setupInfo.json, setupState.json, fitDefaults/
  tests/awg/       the AWG offline bench (§6.1); golden/ is the reference, never regenerated without Yona's OK
  tests/<area>/    the offline graders, one folder per area of functions/ or diagnostics/
  md/              the technical logs (§7)
src/               the lab's shared code (from upstream); setup 7's changes live here too
  Physical/        instrument drivers (AWG, Pulse Streamer, NI-DAQ, digitizer, stages, ...)
  Experiment/      Experiment base, ExperimentAWGWalk, Experiments/AWGExp*.m
  Gui/             main window and experiment windows
  .claude/skills/  the ponytail skills, from upstream (Lion)
.claude/skills/    start-project, the skill that set up this record
docs/ notes/ reports/ TODO.md tools/   the record (§ table at the top)
```

A new file goes in the folder of what it is for, and code with one caller lives beside it; `setup7AddPath` finds new
subfolders itself ([`notes/code-layout.md` §C1](notes/code-layout.md#C1)).

<a id="5"></a>
## 5 Data: format and gotchas

- The settings json is found through `C:\lab\setupInfoLocation.json`; the repo's copy is `Setup 7/jsons/setupInfo.json`.
  Since 1 Dec 2026 it must be in the converted form (with a `daq` block) or `setup7Session` will not start.
- The AWG ESR save holds the AWG object (`myStruct.AWGESR.AWG`); on the real driver that gives "Saving VISA resource
  objects to a MAT-file is not supported". Known, predates the merge.
- **A saved run** is a `.mat` holding `myStruct`, one field per saved object (the experiment's own under its name, e.g.
  `myStruct.AWGESR`), with the window's plot saved beside it as `.png` and `.fig`. Autosaves go to
  `SaveLoad.PATH_DEFAULT_AUTO_SAVE` (`...Setup <n>\_AutoSave\`).
- **`obj.signal`** is (detection windows × sweep points × averages); the windows alternate signal and reference. The
  next average is zero-filled before it runs, so slice to `currIter`, never to `averages`.
- **Units follow the code:** the photodiode gives volts. Each repeat's signal is divided by its own reference before
  averaging (laser drift cancels), and the plotted `FL` is that normalized ratio. Read a field's units from the code
  that fills it rather than assuming.

<a id="6"></a>
## 6 Method

<a id="6.1"></a>
### 6.1 Procedures already decided

- **The golden bench** for any change on the AWG path, each in a fresh MATLAB, from `Setup 7/tests/awg`:
  `matlab -batch "testAwgDriver"`, `"testWalkEngine"`, `"testAwgClasses"`, `"compareGoldens"`. Deliberate differences
  go into `awgIntendedChanges.m`, never into the goldens. For a port or merge, also capture every SCPI command, upload
  and data point before and after (against a tag of the previous state).
- **New AWG experiments and pulse sequences** are built on the engine, following
  `Setup 7/md/AWG_EXPERIMENT_GUIDE.md` (copy from `AWGExpRabi`); never from the older AWG classes that predate it.
- **Shared `src/` code** may be changed without asking, but tell Yona, and note each change in `notes/upstream.md`, so
  a later merge from `upstream` knows what setup 7 changed.
- **Upstream merges** (only with Yona's OK, §1 rule 7): shared core files merge three-way against `ac2b08f`, not
  against `main`; review every upstream change on setup 7's call path, not only the conflicts. Log it in
  `Setup 7/md/DAQ_MERGE_LOG.md`, which Yona shows to the lab and Lion.
- **Verified twice:** offline here, then on the lab PC; every log says which level each change reached.
- **Comments explain the code as it is;** history and measurements go to the notes.

<a id="6.2"></a>
### 6.2 Expected magnitudes and sanity bounds

- **Triggers:** exactly one edge per repeat (e.g. 202 per run for the zero-field CW ESR cell); 203 means a lost lead-in.
- **Walk retries:** 0 in a healthy run; a few on short CW runs (Pulse Streamer timeouts) are normal.
- **Bench:** goldens 12/12 identical (13/13 runs with the port); driver 11/11, engine 11/11, classes 19/19 (17 before `AWGExpEchoVirtualAC`, 15 before `AWGExpRamseyPhase`).
- **Zero field:** NV lines at D ≈ 2870 MHz; the resonator dip is broader (~30 MHz FWHM) and not where the field solve
  puts a line.
- **Rabi:** about 15 MHz on resonance on DNVB1; it depends on what is being driven.
- **T2\*, T2: not known on DNVB1.** Lengthening them by decoupling is the work, so there is no expected value to hold a
  fit to, and textbook single-NV values do not apply to a dense ensemble.
- **Ramsey:** a detuning needs 3σ evidence, so with T2* ≈ 1 µs one below ~0.2 MHz comes out as 0.
- **T1:** 5755 ± 74 µs on 29 Nov 2026.

<a id="6.3"></a>
### 6.3 Deliberate choices that look like mistakes

- **T1 runs classic, not walk;** walk refuses it (its halves must stay in place).
- **Ramsey reports |detuning|;** the signed virtual-detuning ramp was removed at Yona's request (30 Nov 2026).
- **The calibration scripts still hard-code the old colours;** Yona knows and has not asked to change them.
- **65 upstream experiment files** still call `freqGenName`/`getFgName` and would fail if constructed; setup 7 does not
  run them, and they fail in upstream too.
- **`pgDelayAudit` finds a negative duration at every gap** in its model of the level-2 scan, on every branch; the scan
  already skips unsafe gaps.
- **`Setup 7/tests/awg/legacy/` must never be on the path** outside `captureGoldens`: it shadows the dummy driver and
  `range`.

<a id="7"></a>
## 7 References

The technical logs in `Setup 7/md/`, read when their topic comes back:

| file | what to take from it |
|---|---|
| `AWG_EXPERIMENT_GUIDE.md` | how to write a new AWG experiment on the engine; copy from `AWGExpRabi` |
| `AWG_REBUILD.md` | why the overhaul is built as it is, its ground rules, change log and verification status |
| `awg-rebuild/compare-*.md` | original vs pre-rebuild code, method by method (history) |
| `DAQ_MERGE_LOG.md` | the move onto DAQ_father_class, the 1 Dec lab run and the lead-in fix; kept current for the lab |
| `MATLAB_R2026B_UPGRADE.md` | what changed for R2026b (its "lab PC is R2023b" is outdated) |
| `SETUP7_SYNC_NOTES.md` | how the Drive code came into the repo (history) |
| `HANDOFF.md` | the hand-written handoff of 30 Nov 2026, superseded by `reports/` |

<a id="8"></a>
## 8 Environment and tools

- Run the record's checks after editing it: `py tools/check_refs.py` (every section reference resolves, and nothing of
  the template is left) and `py tools/check_todo.py` (every task row is well formed; `--render` after editing
  `TODO.md`). Python 3.15, standard library only.
- MATLAB R2026b on both PCs: `matlab -batch "<script>"`, a fresh MATLAB per test. The fit graders need
  `setup7AddPath` first.
- **On the personal PC, touch only this repo.** Nothing else on the machine, and no installs without asking.
- **On the lab PC, anything may be touched except the Google Drive folder**: people still run code from it.
- **A hardware run in the background is watched, not waited on.** A `matlab -batch` after `setup7Session` can hang on
  exit and end up unkillable, holding an instrument. Read its log once it should be done; the moment the results are
  saved, stop the run (switch the AWG outputs off first: `setup7Session` sets `keepOn`); report only with nothing of
  it left running ([`notes/workflow.md` §W2](notes/workflow.md#W2)).

<a id="9"></a>
## 9 Working agreement

- **Act freely on:** the record's files; setup 7's code and tests; reading anything in the repo; running MATLAB and the
  offline bench here.
- **Tell Yona, no need to ask:** a change to shared `src/` code (and note it, §6.1).
- **Confirm before:** deleting or moving anything a person placed; any download or install; a change on the AWG
  overhaul's path (say what the bench will compare); anything touching `upstream`.
- **Never:** touch `upstream` unasked; change the goldens; edit `Setup 7/calibrations/results/`; touch the
  lab PC's Google Drive folder, or anything outside this repo on the personal PC.
- **Pacing:** propose the unrequested ideas (a residuals strip, a drift view, …) only if Yona asks.
  [to fill: which discussions are premature, and what must exist first]
- **Corrections:** a correction goes into the file it concerns, not only into the reply: the file is the memory.
- **Lessons:** a lesson about the way of working goes to `notes/workflow.md` when it happens. Before proposing to change
  a rule, read the part of `docs/handbook.md` behind it; a lesson that would hold in any project is added there, with
  Yona's OK.
- **Effort:** match the effort to the task: the most where judgement decides the outcome (design, the physics,
  planning), less where the task is well specified.
- **Compaction:** before a long session's context fills, write the state into the record, then compact at a natural
  break, rather than letting automatic compaction cut a task in half.
- **Delegating** to another agent: give the prediction to test, ask for deviations, doubts and every file touched,
  and rerun its checks before relaying its result.

<a id="10"></a>
## 10 For software projects

- **One larger task, one branch** (as `daq-father-merge`); `main` is the lab PC's branch, so what lands there should
  run. Claude commits and pushes (§1 rule 7); Yona reviews from the history.
- **The checks before each commit:** the golden bench (§6.1) when the AWG path is touched, the fit graders when fits
  are, and the record's checks. [to fill: whether to gather them into one command]
- **Protected paths:** the engine and the AWG driver, `Setup 7/tests/awg/golden`, and the rules and checks here change
  only with Yona's explicit approval.
- **Parallel agents** each work in their own worktree, with their own scratch folder, and stop only their own MATLAB
  processes.
- **A reviewer's digest** with every task: one line per choice, marked *needs Yona* (user-facing, a format, an
  interface, hard to undo) or *reversible*; the reversible ones count as accepted unless Yona objects.

## Appendix: failure modes to preempt

| | failure mode | preempt in |
|---|---|---|
| F1 | Reasoning from the textbook default and missing why this case is the exception | §2.2 |
| F2 | Treating a deliberate setting as a defect to fix or flag | §6.3 |
| F3 | Interpreting a mechanism before the numbers exist | §9, pacing |
| F5 | Inferring a convention from one file and assuming it holds for all | §5 |
| F6 | Scope creep: doing the "obvious next thing" nobody asked for | `TODO.md` |
| F11 | Calling a change safe because it passed offline, when only the lab can show it | §1 rule 11 |
| F12 | Touching pulse timing as if it were cosmetic, when one trigger edge breaks a walk | §2.2 |
