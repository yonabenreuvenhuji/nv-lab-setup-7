# The layout of the Setup 7 folder

Ids are `C1`, `C2`, … (`notes/README.md`).

---

<a id="C1"></a>
## C1 `functions/` and `experiments/_diagnostics/`: what is there, and a proposed layout (2026-12-10)

**The request** ([`docs/requirements.md` §R8](../docs/requirements.md#R8)): `Setup 7/functions/` (51 files) and
`Setup 7/experiments/_diagnostics/` (15 `.m` and one `.mat`) hold everything in two flat folders. Yona asked for a
structure that makes sense. A proposal only: nothing is moved until Yona chooses (T039).

**What is there, from who calls each file** (a grep of every file's name across `Setup 7/` and `src/`, 10 Dec):

- The two folders do not separate what they claim to. `functions/` holds hardware diagnostics (`walkAudit`,
  `echoGateTest`, `ramseyGateTest`, `t1GateTest`, `ramseySpeedProbe`, ~6 min each), three experiment classes, a
  simulation and 11 offline graders. `_diagnostics/` holds a library that `functions/` calls (`walkCompareMetrics`,
  used by the gate tests and `walkAudit`), analyses of dated runs (`echoXY8Analysis`, `ramseyTauScanAnalysis`), two
  models, two graders and a data file (`scanDebug_20261123_141956.mat`).
- **The engine depends on `functions/`:** `ExperimentAWGWalk` calls `walkUnscramble` and `walkReduce`, and
  `AWGExpESR`/`AWGExpESRPulsed` call `ratioAcrossAverages`, `esrWindowPick` and `pulsedEsrSequencePlot`. Moving them
  changes no code, only where MATLAB finds them, but it is on the AWG path (§1 rule 6 of `CLAUDE.md`).
- **Five files have one caller, a calibration** (and its test): `ExpCalibrateDelaysTrace` (level 1),
  `coilMatrixFit` and `coilCurrentDesign` (level 3, `calibCoilMatrix`; `Helmholtz` only names `coilMatrixFit` in
  comments), `AWGExpMwQuadrature` and `amplitudeDiffAt` (level 4).
- **How the path is built:** `setup7AddPath` adds a fixed list of nine folders, and derives the Setup 7 root from its
  own place ("two levels up"), as `setup7Paths` does. Every run script calls `setup7Session` first, and it lives in
  `functions/`, so the lab PC must already have `functions/` on a saved path (assumed, not checked there).
- **Hard-coded paths to fix with a move:** `tests/awg/awgTestSetup.m` (adds `functions`),
  `calibrations/level 3/helmholtzOfflineRig.m`, `testCoilMatrixFit.m`, `testHelmholtzOffline.m`,
  `_diagnostics/ramseyTauScanAnalysis.m` (relative), `matlabUpgradeCheck`'s own location check, a comment in
  `runScriptBasicExpAWG`, and comments in `src/` (`ExpFit`, `ExpPlotStyle`, `JsonInfoReader` ×2, `Helmholtz`).
  About 20 path citations in the md files (notes, `Setup 7/md/`, one report).

**The proposal.** Group by what a file is for, not by what kind of file it is; a file with one caller lives beside it.

```
Setup 7/
  experiments/          run scripts only (runScript*.m)
  functions/            the library: code that other code calls
    setup7AddPath.m  setup7Paths.m  setup7Session.m     entry points, stay at the top
    session/            mainOffline offlineSetupJson pastRun expPropsWrite expGrab matlabUpgradeCheck
    fits/               esr/rabi/ramsey/echo/t1FitRobust fitStyle describeExp esrPullData esrFieldSolve t1Contrast
    signal/             walkReduce walkUnscramble ratioAcrossAverages            (the engine calls these)
    esr/                esrWindowPick esrSafeInit pulsedEsrSequencePlot
    sensitivity/        ramseySensitivity virtualAcAnalysis
  diagnostics/          hardware probes, run when something looks wrong (was experiments/_diagnostics)
    awg/                awgArmLengthProbe awgDrainErrors
    detection/          detectionNullTest ExpDetectionNullTest detectorMemoryTest laserRiseFall scanDebug (+ its .mat)
    walk/               walkAudit walkAuditDecompose walkCompareMetrics rabiWalkCompare esrPulsedVsCwCompare
                        echoGateTest ramseyGateTest t1GateTest ramseySpeedProbe
  analysis/             the scripts behind a note's numbers, one folder per notes/<topic>.md
    decoupling/         echoXY8Analysis xy8C13Model xy8PulseErrorSim
    sensitivity/        ramseyTauScanAnalysis simVirtualAcPulseErrors
  calibrations/level 1/ + ExpCalibrateDelaysTrace
  calibrations/level 3/ + coilMatrixFit coilCurrentDesign
  calibrations/level 4/ + AWGExpMwQuadrature amplitudeDiffAt
  tests/
    awg/                unchanged (the golden bench)
    fits/               testEsrFit testRamseyFit testEchoFit testT1Fit testFitPlots testFitOverlay
    signal/             testWalkReduce
    sensitivity/        testRamseySensitivity testVirtualAc
    diagnostics/        testWalkAudit testContrastMetric testT1Gate testWalkCompareMetrics
```

All 67 files are placed (51 + 16). The distinction it draws: `diagnostics/` asks the hardware whether something is
wrong; `analysis/` re-derives a note's numbers from saved runs; `functions/` is what experiments, fits and
calibrations call.

**The path, so the layout stays easy to extend:**

- `setup7AddPath` finds the subfolders of `functions/`, `diagnostics/`, `analysis/` and `tests/` itself, so a new
  folder needs no edit; `tests/awg/` stays off (its `legacy/` must never be on the path, `CLAUDE.md` §6.3). It drops
  path entries under Setup 7 that no longer exist, and the shadow check covers every folder it adds.
- `setup7Session` calls `setup7AddPath` (quiet) first, so a lab PC whose saved path holds only `functions/` gets the
  rest in every session. The three entry points stay at the top of `functions/` for the same reason.
- `awgTestSetup` and the level-3 tests call `setup7AddPath` instead of adding `functions/` by hand. `awgTestSetup`
  needs level 4 now too, for `testAwgClasses`' `AWGExpMwQuadrature`.

**How it would be done:** on a branch, with `git mv` (history follows with `git log --follow`). The golden bench and
every grader run before and after, and must give the same results: driver 11/11, engine 11/11, classes 19/19, goldens
11/12 with the known `t1` (T025), the fit graders, `testVirtualAc`, `testRamseySensitivity`, `testWalkAudit`, and a
clean shadow check. Then on the lab PC: `setup7Session`, one short ESR, `pastRun` on a saved run and its fit
(§1 rule 11 of `CLAUDE.md`). `main` gets it only after that. Living docs get the new paths (`CLAUDE.md` §4, the AWG
guide, the notes' links); dated reports and the historical logs in `Setup 7/md/` stay as written, and the tree above
is the map from old to new.

**Choices, for the reviewer's digest:**

- *needs Yona:* the layout and the folder names; the graders under `tests/` rather than beside the code; the `.mat`
  moving with `scanDebug` (data, `CLAUDE.md` §1 rule 4); `CLAUDE.md` §4's map (a protected file).
- *reversible:* `setup7Session` calling `setup7AddPath`; `setup7AddPath` finding subfolders and dropping missing
  entries.

<a id="C2"></a>
## C2 The layout is in, on branch `reorg-layout`; offline the same before and after (2026-12-10)

**Ruling.** Yona, 10 Dec: "Yes, as proposed" ([`docs/decisions.md` §A16](../docs/decisions.md#A16)).

**Done** (branch `reorg-layout`, `da438f7` and `3208078`; the state before is tagged `pre-reorg`, `253b092`):
- 64 files moved with `git mv` into the tree of C1, exactly as listed there; the three entry points stay at the top of
  `functions/`; `experiments/_diagnostics/` is gone.
- `setup7AddPath` builds its list in `setup7Folders`: `functions/` and its subfolders first, then `experiments/`, the
  subfolders of `diagnostics/`, `analysis/` and `tests/` (not `tests/awg/`), then the calibrations. It adds them in one
  call in that order, so `functions/` is first on the path as its comment always said (adding one by one had put the
  last, level 4, first; nothing collides, so nothing ran differently).
- `setup7Session`, `awgTestSetup`, `helmholtzOfflineRig`, `testCoilMatrixFit`, `testHelmholtzOffline` and
  `ramseyTauScanAnalysis` call `setup7AddPath`. `mainOffline`, `matlabUpgradeCheck` and `offlineSetupJson` find the
  root one level further up. `setup7Paths` also gives `p.diagnostics` and `p.analysis`.
- Not done, against C1: no pass dropping path entries that no longer exist. R2026b drops a folder that disappears from
  the path by itself (a warning), and warns about one in a saved path rather than adding it.
- Comments and one message in `src/` ([`notes/upstream.md` §U6](upstream.md#U6)); `CLAUDE.md` §4, the calibration
  plan, the AWG guide and the notes' citations carry the new paths.

**Expected before data:** every check the same before and after, since no code changed, only where MATLAB finds it.

**Result, offline (personal PC), each in a fresh MATLAB, from worktrees of `pre-reorg` and of the branch:**
- **Bench:** driver 11/11, engine 11/11, classes 19/19, goldens 11/12 (the known `t1`, T025), before and after. With
  times masked, the logs are identical but for one new line, `setup7AddPath`'s "No shadowing".
- **Graders:** the same verdict lines before and after, all passing: the five fit graders, `testFitPlots` (42),
  `testFitOverlay`, `testRamseySensitivity`, `testVirtualAc`, `testWalkAudit`, `testContrastMetric`, `testT1Gate`,
  `testWalkReduce`, `testWalkCompareMetrics`, and the nine calibration tests of levels 2 to 4. `matlabUpgradeCheck`
  reports the same as before. Their FAIL lines are the refusals they test for, the same in both.
- **Names:** all 111 `.m` files Setup 7 puts on the path resolve to themselves after `setup7AddPath` alone; no
  shadowing.
- `testFitPlots` crashed once in the after-run, before its first line ("Invalid message - buffer too small", with four
  MATLABs running at once); alone, it passed.

**Not shown offline:** the lab PC. Its saved path is assumed to hold `functions/` (every run script calls
`setup7Session` first); after the move, `setup7Session` adds the rest. A saved entry for `experiments\_diagnostics`
would only warn at startup. The lab check and the merge into `main` are T040.
