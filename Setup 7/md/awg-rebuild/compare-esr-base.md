> **Reference notes for the AWG rebuild** (see `../AWG_REBUILD.md`): a method-by-method comparison of ExperimentAWG, AWGExpESR, AWGExpESRPulsed and the walk helpers,
> original (`ac2b08f`) vs current (`cab337c`), written on 2026-11-28 by a review agent. The key
> claims were checked against the code and are summarised in AWG_REBUILD.md; treat the rest as a map
> to verify against the code before acting on it. Line numbers refer to `cab337c`.

# ESR / ESRPulsed / ExperimentAWG: original vs current (read-only analysis)

Repo `C:\Users\yonab\projects\nv-lab-setup-7`, branch `awg-rebuild` (working tree = `cab337c`).
ORIGINAL = `ac2b08f`. Line numbers: `Lnnn` = current working tree unless marked `orig:Lnnn`.

Provenance (git): every overhaul change to AWGExpESR / ExperimentAWG / AWGExpESRPulsed / helpers
arrived in ONE commit, `ddc1b29` (2026-11-25, "Sync setup 7 from the lab Drive"). After that, this
repo's own commits (Yona + Claude) changed:
- `f57b89b` (2026-11-26): `useSequenceWalk` and `newOrderEveryAverage` defaults false -> **true**
  (ESR, ESRPulsed, Rabi, Ramsey, Echo); added `AWGExpESR.loadJsonParams` + `setCwWindow`; added the
  `esrSafeInit` cap in `AWGExpESR.prepare`.
- `0de3995`, `6022c2c`, `95847b2`, `abef1ed` (2026-11-26/27): display only (displayType2, units,
  plotX/YLabel, `isPlotRawAvailable = false`, `fitSpec`), plus Experiment.m fit/raw-view/save plumbing.
So on the Drive (what the lab actually ran during the overhaul) walk mode was OPT-IN; it has been the
default only since 2026-11-26.

---------------------------------------------------------------------------------------------------

## 1. How the ORIGINAL ESR worked (`ac2b08f:src/Experiment/Experiments/AWGExpESR.m`, 401 lines)

Defaults (constructor orig:L29-66): repeats 100, averages 1000, frequency 2868:2:2872, amplitude
-25+[6 0], detectionDuration = referenceDetectionDuration = 500 us, laserInitializationDuration 10 us
(used ONLY as MW padding, see below), delayBetweenDetections 10 us for the NiDaq photodiode else 0,
mirrorSweepAround [] (off).

**Per run (`prepare`, orig:L119-169)**
- Pulse Streamer sequence, one repeat = 2*(det+gap):
  `[0.1 us: laser + AWG trigger + MW switch(es) (+'AWG' switch if AWGorSRSswitch)]`
  `[det-0.1: laser + MW switch + detector]  [gap: laser]  [0.1: laser]  [det-0.1: laser + detector]  [gap: laser]`.
  Laser on throughout (CW); MW gated by the PG switch channel during the signal window only.
- If `changeFlag`: `LoadAWG` (orig:L171-234):
  - `ResetStoredData`, `workChannels = 1:nChannels`, `setAmplitude(amplitude)`.
  - Per frequency per channel ONE waveform: `cos(w t)` scaled by `MaxNormPowerAllowed`, length
    `round(f)/f` us (~1 us, ~16000 samples at 16 GS/s). Looped `numSegments = round((det+laserInit)/segmentTime)`
    times => MW burst ~ det + laserInit. (Mirror: a second set, `round(det/segmentTime)` loops.)
  - Zero pads: per channel `firstZero` = minWF (+timeDelay on one channel), one shared `lastZero` = minWF.
  - `LoadWaveform`; then per frequency per channel one 3-step sequence
    `[firstZero (waits for trigger), burst x numSegments, lastZero]` (6 steps with mirror); `LoadSequence`.
- `prepareInternal(S)`: `pg.setSequence`, `pg.repeats = repeats`, fg.connect (AWG output NOT enabled
  there), `spcm.prepareExperimentCount(2*repeats, ...)`.

**Per average (`perform`, orig:L236-344)**: random permutation `f1 = randperm(N)`; for each frequency
(skip if already measured in this average), up to 5 trials:
`AWG.assignSequence(indexSeq(1,i),1)` [+ch2] -> `AWG.Run` (arm, ~0.5 s after an asset change) ->
`getRawData` (`spcm.startExperimentCount; pg.run` = `repeats` triggers at ONE frequency;
`readFromExperiment`) -> `processData` -> `signal(1:2, i, currIter)`; mirror: a second `getRawData`
into rows 3:4. Tracking per point on the reference. Failure x5 -> emergencyStop.

**Reduction**: `Experiment.processData`: reshape to repeats x 2, drop repeat 1 if repeats > 10,
photodiode: per-repeat signal/ref normalisation (Yachel 03/25), mean/ste ("omitnan", Yachel 23.07.23),
kcps or GI scaling. End of average: `getRatioDistributionValues(S1,S2,...)` (inherited; combines S1 and
S2 across averages separately via `getCombinedSterr`, then ratio). So per average the AWG was
re-assigned and re-armed N times and the PG was run N (2N with mirror) times.

---------------------------------------------------------------------------------------------------

## 2. How the CURRENT ESR works (`AWGExpESR.m`, 1791 lines)

Common to every mode (prepare L653-769):
- `esrSafeInit` cap on laserInit (L666-670, repo commit f57b89b).
- Same 6-event PG sequence as the original (L704-709); 2-channel gate is now hard-coded `{'MW','MW2'}`
  (L682; needed because the json's MWChannel is the cell {'MW','MW2'}); `driveMWSwitches=false` empties
  the gate list (L689-695, diagnostic).
- `if changeFlag -> LoadAWG; elseif useFgen -> SetupFgen` (L711-718). NOTE: still gated by changeFlag.
- `AWG.workChannels = 1:nChannels` every run (L736) because the fixed driver `disconnect` now really
  turns outputs off at wrapUp and `prepareInternal` never turns the AWG on (L720-735).
- Window: `loadJsonParams` (L431-444) -> `setCwWindow` (L446-468) -> `esrWindowPick` (10*tauPol, or
  1.5*(laserInit-2*gap), rounded up to a "nice" value; with the 2026-11-23 json tauPol 12.76 -> 150 us)
  and `esrSafeInit` (laserInit <= 0.75*repeat - det; json 46 us survives).

### 2a. WALK (default since 2026-11-26; used by the run script, calibFieldSurvey/Align, calibCoilMatrix, esrPulsedVsCwCompare)
- **Per run**: `LoadAWG` (L996) -> fingerprint/cache check (L1017-1061; on a hit: assign + `Run`) else
  `LoadAWGConcatenated(false)` (L1164-1272): waveforms exactly as classic but with a SHORT seamless burst
  (`burstSegmentTime` L936-962 via `ExperimentAWG.seamlessCycles`: ~2520-4000 samples instead of 16000)
  and phase `channelPhase` written into the cosine; then `uploadWalkSequence(drawWalkOrder())`
  (L1286-1343): ONE sequence per channel, blocks in random order, each block
  `[firstZero (waits for trigger), burst x numSegments]` (walkCompactSteps, 2 steps) preceded by
  `walkWarmupTriggers`(=1) copies of the first block; last step falls back to step 1; `assign` + `Run`
  once. Cache stamped with walkOrder + walkParts (`markWalkLoaded` L1345).
  Then prepare overrides the PG/digitizer sizing (L743-765): `pg.repeats = (N+warm)*passesPerRun`,
  `spcm.prepareExperimentCount(2*that, ...)`.
- **Per average** (`performWalk` L1380-1536): if `newOrderEveryAverage` and the loaded order was
  already used -> stop, rebuild + re-upload the sequence in a new random order, assign, arm (L1421-1432).
  `nRuns = ceil(repeats / passesPerRun)` = **repeats** pg.runs (passesPerRun = 1, L82).
- **Per pg.run**: `resyncEveryPass` -> `awgcontrol:stop:immediate` + `AWG.Run` (L1443-1449), else
  `EnsureRunning`; `getRawData`; reshape `[2 x (N+warm) x P]`, drop warm-up, file under frequency by
  `raw(:, walkOrder, ...) = ...` (L1458-1463); `walkReduce` on ALL passes so far (L1488) ->
  `signal(:,:,currIter)`; `updateSignalParam` (ratioAcrossAverages); progress event every 5 runs;
  tracking once per run on the sweep-mean reference.
- **Reduction**: `walkReduce` = per-frequency transcription of processData with passes in the role of
  repeats (drops pass 1 when > 10 passes), then `ratioAcrossAverages` (per-average ratio, inverse-variance
  combine, Birge scaling at >= 3 averages).
- Run-script numbers (CW cell L60-70: 201 points, repeats 300, window 150 us, gap 10): pass =
  202 x 320 us = 64.6 ms of sequence; 300 pg.runs per average, each with a stop+arm (~97 ms measured,
  L1445-1447), plus digitizer commit/transfer of 2*202 segments x 150 us x 100 MS/s = 6.06 MS per pass
  (Digitizer.prepareAcquisition always uses MAX_SAMPLE_RATE = 100 MS/s, Digitizer.m:172-184).
  Plus one sequence re-upload + first arm per average (newOrderEveryAverage).

### 2b. CLASSIC (`useSequenceWalk = false`) — used by AWGExpHelmholtzAlignment (sets it false, AWGExpHelmholtzAlignment.m:49) and as reference in diagnostics (esrWalkValidate, esrWalkCacheCheck, esrJumpValidate, esrRefDipScan 'classic')
- Per run: original 3-step-per-(frequency,channel) upload with the short seamless burst + channelPhase
  (L1073-1161), fingerprint cache (L1017-1061, `markLoaded` L1160).
- Per point: as original BUT the unconditional `AWG.Run` became `EnsureRunning` gated by
  `armCheckEvery` (L1591-1596, L1640-1643): queries RSTate? and arms only if it reads "stopped".
  ESRPulsed's own header (AWGExpESRPulsed.m:91-95, 1037-1042) says that query can be answered before
  the asset switch has stopped the AWG -> point measured at the previous frequency / no MW. See §6.
- Reduction: processData per point; `updateSignalParam` -> `ratioAcrossAverages` (override L1697).
- Visit order: `randomizeFrequencyOrder` (L1578-1583), recorded in `lastVisitOrder`.

### 2c. JUMP (`useSequenceJump`) — diagnostics only (esrJumpValidate, esrJumpUnscramble)
`LoadAWGConcatenated(true)`: 3-step blocks whose last step GOTOs its own first step; per point
`AWG.jumpToStep` (SOURce:JUMP:FORCe) + `EnsureRunning` every 25 points. Documented result: frequency-
scrambled data (r = +0.04 vs classic, L69-72, L1564-1577). Dead.

### 2d. FGEN (`useFgen`) — diagnostics only (esrFgenValidate, awgFgenBringUp)
`SetupFgen` (L786-852) switches the instrument to FGEN mode; per point `selectFgenFrequency`
(L874-922) writes FREQ/PHAS (optionally full restart). Documented: a bare frequency write gives no
stable tone for ~5 s; full restart 4.5 s/point; measured contrast 0.039% vs 3.9% (L177-189, L224-238,
L880-896). Dead. Also forces `ensureInstrumentMode` (L771-784) and the FGEN restore in `wrapUp`
(L1730-1742) on every run.

### 2e. mirrorSweepAround (classic only; walk/jump/FGEN reject it, L1176-1178, L788-790)
Unchanged from original apart from waveform shape. Only user: AWGExpHelmholtzAlignment (GUI;
no Setup 7 script uses it). See §6 for a likely original bug in this mode.

### 2f. CW window helpers
`esrWindowPick` + `esrSafeInit` are called from loadJsonParams/setCwWindow and prepare. Also
`driveMWSwitches=false` (diagnostic, esrRefDipScan, run-script comment L372).

Defaults actually in force for `runScriptBasicExpAWG` ESR cells: walk, CW, no mirror, passesPerRun 1,
resyncEveryPass true, newOrderEveryAverage true, walkWarmupTriggers 1, walkCompactSteps true,
burstTargetDuration [] (auto), randomizeFrequencyOrder true, channelPhase from json [0 31.26],
timeDelay 0, laserInit 46 (json), window 150 us (esrWindowPick).

---------------------------------------------------------------------------------------------------

## 3. Method-by-method tables

Verdicts: KEEP / KEEP-SIMPLIFY / DROP / SUSPECT.

### 3.1 `src/Experiment/ExperimentAWG.m` (orig 254 -> 265; changes only in `ddc1b29`)

| Name | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| property `balancedSequence` | removed here | moved to `Experiment.m:66` (lab, Drive-era) | used by Rabi/Ramsey/Echo/... | KEEP (where it is) | orig:L18 |
| `set.amplitude` | modified (comment only) | added `%%A2=10.7117*sin(0.048*A1-4.6333)+1.0252*sin(0.2927)` | unsigned lab note (looks like a ch2-vs-ch1 amplitude fit) | KEEP code; ask lab re comment. Design trap: adds amplitudeDiff on EVERY call and `set.nChannels` re-calls it (L54) -> diff applied twice if nChannels set after amplitude (original; the run script works around it, runScript L83-84) | L38-46 |
| `set.nChannels`, other setters, `get.activeChannels`, `channelsDifference`, ctor, `pulseToDurations`, `angleToDuration`, `durationToAngle`, `rotm2eul_XYX` | unchanged | — | used by other AWG classes (AWGExpDynamicalBase etc.) | KEEP | L48-231 |
| `checkPhases` | whitespace | — | — | KEEP | L153 |
| `RoundDurationByFrequencies` | modified | `gcd(round(commonFrequency)*1000, ...)` | **Yarden 26.8.26** (gcd needs integers when freq(1) is non-integer) | KEEP | L242 |
| `seamlessCycles` | new (overhaul) | whole MW cycles whose rounded sample count has the smallest loop seam | original `round(f)/f` loop has a phase jump per loop for non-integer-MHz f (e.g. run script's 2762+(-10:0.1:10)) | KEEP (errors on empty range for f < ~4 MHz; irrelevant for ESR) | L255-264 |
| walk machinery | ABSENT | nothing shared was added; every class carries its own copy | "neither should reach into the other" (AWGExpRabi.m:919-921) | belongs here, see §4/§7 | — |

### 3.2 `src/Experiment/Experiments/AWGExpESR.m` (401 -> 1791)

Properties (L10-380):

| Property | Status | Users outside AWGExpESR (grep src + Setup 7) | Verdict | Line |
|---|---|---|---|---|
| mirrorSweepAround, freqMirrored, isSingleMeasurement | unchanged | AWGExpHelmholtzAlignment only (non-AWG ExpESR* have their own) | DROP mirror from the rebuilt ESR (no Setup 7 user; see §6 bug); keep isSingleMeasurement only if mirror kept | L15-21 |
| mode | unchanged | none (only 'CW'; pulsed is its own class) | DROP | L17 |
| delayBetweenDetections | unchanged | esrWindowPick/esrSafeInit | KEEP | L22 |
| temp | unchanged | none (`obj.temp = []` L1604 only) | DROP | L24 |
| useSequenceJump (+doc) | new | diagnostics + ESR copies + driver jumpToStep | DROP (scrambled data) | L26-51 |
| useSequenceWalk | new | many (calibrations, diagnostics) | KEEP -> ExperimentAWG | L53-80 |
| passesPerRun = 1 | new | many | KEEP-SIMPLIFY -> ExperimentAWG, [] = auto (as ESRPulsed/Rabi/Ramsey/Echo) | L82-88 |
| resyncEveryPass | new | many | KEEP-SIMPLIFY -> ExperimentAWG, cheaper policy (§7) | L90-95 |
| driveMWSwitches | new | esrRefDipScan, ESRPulsed, calibFieldSurvey comment, ESR copies | DROP from class (diagnostic; one-off script can empty the gate) or move to ExperimentAWG if kept | L97-127 |
| useFgen, fgenRunTimeout, fgenSettleTime, fgenFullRestart | new | esrFgenValidate, ESR copies | DROP (FGEN measured unusable) | L129-189, L224-238 |
| randomizeFrequencyOrder | new | diagnostics, ESRPulsed, copies | KEEP -> ExperimentAWG (`randomizeOrder`) | L191-205 |
| newOrderEveryAverage = true | new | calibrations, run script, others | KEEP-SIMPLIFY -> ExperimentAWG; default decided by measured cost (§7) | L207-215 |
| lastVisitOrder | new | esrJumpUnscramble, ESRPulsed | KEEP (cheap record) in ExperimentAWG | L217-222 |
| channelPhase | new | all AWG exps + json + preflight | KEEP -> ExperimentAWG (shared by ESR, ESRPulsed, Rabi, Ramsey, Echo, T1) | L240-267 |
| walkWarmupTriggers = 1 | new | many | KEEP -> ExperimentAWG | L269-291 |
| walkCompactSteps = true | new | esrWalkFindCeiling, copies | DROP option, hard-code 2-step block | L293-317 |
| burstTargetDuration = [] | new | ESR copies only | DROP option, hard-code auto (seamlessCycles) | L319-347 |
| armCheckEvery | new | esrJumpValidate, copies | DROP (only meaningful for jump; classic must always Run) | L349-365 |
| seqAssetIndex, walkOrder, walkParts, walkOrderFresh (protected) | new | — | KEEP -> ExperimentAWG; stop overloading `indexSeq` with step numbers (L1302) | L368-380 |

Methods:

| Method | Status | What changed | Why (comments) | Verdict | Line |
|---|---|---|---|---|---|
| fitSpec | new (repo abef1ed) | `ExpFit.esr(obj)` | window Fit button | KEEP | L383-386 |
| AWGExpESR (ctor) | modified | displayType2 'Raw signal (kcps)', isPlotRawAvailable=false, plotX/YLabel | display rehaul (repo) | KEEP | L388-429 |
| loadJsonParams | new (repo f57b89b) | calls setCwWindow after base load | json det/laserInit are the PULSED values | KEEP-SIMPLIFY (§7: give the MW padding its own property) | L431-444 |
| setCwWindow | new (repo f57b89b), public | esrWindowPick + esrSafeInit, fallback 150 us | CW window derived not scanned | KEEP-SIMPLIFY; used by calibFieldSurvey:886, calibCoilMatrix:446 | L446-468 |
| set.mode / set.mirrorSweepAround | unchanged | — | — | DROP with the properties | L473, L612 |
| set.useSequenceWalk, set.passesPerRun, set.resyncEveryPass, set.channelPhase, set.walkWarmupTriggers, set.randomizeFrequencyOrder, set.newOrderEveryAverage | new | validation + changeFlag | — | KEEP -> ExperimentAWG (one copy; ValidationHelper.isTrueOrFalse) | L480-577 |
| set.driveMWSwitches, set.useFgen, set.fgenRunTimeout, set.fgenSettleTime, set.fgenFullRestart, set.burstTargetDuration, set.walkCompactSteps, set.useSequenceJump | new | — | — | DROP | L522-610 |
| getTotalNumberOfParams | unchanged | — | — | KEEP | L625 |
| mirrorFrequency | unchanged | — | — | DROP with mirror | L632 |
| calculatePhase | unchanged | — | no caller in AWGExpESR (other users are their own copies in ExpESR*) | DROP | L646 |
| prepare | modified | esrSafeInit cap; gate `{'MW','MW2'}`; driveMWSwitches; FGEN branch; outputs on every run; walk PG/digitizer override | see §2 | KEEP-SIMPLIFY; **SUSPECT** LoadAWG gated by changeFlag (§6.1) | L653-769 |
| ensureInstrumentMode | new | INST:MODE? check, switch, invalidate cache | only FGEN can leave AWG in FGEN mode | DROP with FGEN (or one cheap check in ExperimentAWG) | L771-784 |
| SetupFgen, waitForFgenRunning, selectFgenFrequency, fgenPhaseFor | new | FGEN mode | — | DROP | L786-934 |
| burstSegmentTime | new | short seamless looped burst | ~6x less waveform data; seamless at non-integer MHz | KEEP-SIMPLIFY (auto only) | L936-962 |
| awgLoadFingerprint | new | DataHash of a cell | skip re-upload (17.8 s on 191 pts) | KEEP-SIMPLIFY -> ExperimentAWG; use ESRPulsed/Rabi "named parts + cls + reportCacheMiss" form | L964-984 |
| expectedSequenceCount | new | SLISt:SIZE? cross-check | catch a stale cache | KEEP -> ExperimentAWG | L986-994 |
| LoadAWG | modified | FGEN/jump/walk dispatch, cache, short burst, channelPhase, progress output, markLoaded | speed | KEEP-SIMPLIFY (classic + walk from one block definition) | L996-1162 |
| LoadAWGConcatenated | new | walk/jump upload, timings | walk | KEEP-SIMPLIFY -> base `uploadWaveforms` + `uploadWalkSequence`; drop perBlockGoto/3-step/jump | L1164-1272 |
| drawWalkOrder | new | randperm unless jump | — | KEEP -> ExperimentAWG | L1274-1284 |
| uploadWalkSequence | new | build/upload/assign/arm one sequence per channel | re-order without re-uploading waveforms | KEEP -> ExperimentAWG (identical idea in ESRPulsed L934, Rabi L702, Ramsey L474, Echo L604) | L1286-1343 |
| markWalkLoaded | new | stamp cache incl. walkOrder/walkParts | — | KEEP -> ExperimentAWG (`stampLoaded`) | L1345-1351 |
| updateSignalParam | new (extracted from orig perform tail orig:L323-343) | shared classic/walk | — | KEEP -> ExperimentAWG | L1353-1378 |
| performWalk | new | the walk loop | — | KEEP -> ExperimentAWG (≈ identical in ESRPulsed L1080, Rabi L786, Ramsey L573, Echo L832) | L1380-1536 |
| walkReduceOptions | new | spcm flags for walkReduce | — | KEEP -> ExperimentAWG (5 copies) | L1538-1551 |
| perform | modified | walk dispatch, FGEN/jump branches, armCheckEvery/EnsureRunning, visit-order record | speed + jump diagnosis | KEEP-SIMPLIFY; **SUSPECT** EnsureRunning instead of Run (§6.2) | L1553-1695 |
| getRatioDistributionValues | new override | ratioAcrossAverages | error bar inflated by level drift (up to ~10x) | KEEP -> ExperimentAWG (Rabi etc. need it too) | L1697-1720 |
| wrapUp | modified | FGEN -> AWG mode restore | — | KEEP original body; DROP FGEN part | L1722-1743 |
| alternateSignal | modified | units via Spcm.signalUnits | display (repo 0de3995) | KEEP | L1745-1790 |

### 3.3 `src/Experiment/Experiments/AWGExpESRPulsed.m` (new, 1490 lines)

Rough composition: header doc L1-99 (99), properties L100-184 (85), setters L217-311 (95),
plotting `plotPulsedSequence` + `sequenceSummary` + `seqColors/seqRowStyle/seqDur` L355-653 + L1357-1392
(~335), walk/cache/classic skeleton copied from ESR/Rabi (~470, list below), genuinely pulsed logic (~300).

| Method | Duplicated from | Genuinely different? | Verdict | Line |
|---|---|---|---|---|
| fitSpec, ctor | ESR pattern | defaults (repeats 1e4, piTime 0.055, det 2, init 30) | KEEP | L188-215 |
| set.mwPulseDuration/darkBeforeMW/detectionStartDelay/referenceMode/referenceStartDelay/mwSwitchLead/mwSwitchTail/minDetectionGap | — | pulsed timing | KEEP | L217-269 |
| set.randomizeFrequencyOrder/channelPhase/driveMWSwitches/useSequenceWalk/newOrderEveryAverage/passesPerRun/maxDigitizerSegments/maxRunSeconds/walkWarmupTriggers/resyncEveryPass | ESR / Echo | no | -> ExperimentAWG | L248-311 |
| getTotalNumberOfParams | ESR | no | KEEP | L315 |
| loadJsonParams | — | records `piTimeAmplitude` | KEEP | L319-330 |
| amplitudeForPulse, rotationDegrees, expectedLinewidth, refAmplitude, pulseLength | — | yes | KEEP | L332-353, L1226-1237 |
| plotPulsedSequence, sequenceSummary, seqColors, seqRowStyle, seqDur | — | yes (no hardware) | KEEP-SIMPLIFY: move to a separate function file (~335 lines of plotting inside the class) | L355-653, L1357-1392 |
| prepare | ESR/Rabi walk override block | builds PG sequence from `buildTimeline`; LoadAWG every run (cache-checked) | KEEP; **SUSPECT** sets referenceDetectionDuration every prepare (§6.3) | L658-705 |
| choosePassesPerRun | Echo/Ramsey/Rabi | no (segment ceiling scaled by 1.5/det) | -> ExperimentAWG, in samples | L707-730 |
| LoadAWG | Rabi structure | waveform = one pulse per freq; whole-sample delay in pad + sub-sample remainder in phase (correct, unlike ESR) | KEEP pulsed waveform build; cache/dispatch -> base | L732-820 |
| tryLoadFromCache, reportCacheMiss, stampLoaded | Rabi L450-560 | no | -> ExperimentAWG | L822-908 |
| ensureInstrumentMode | ESR (+try/catch) | no | DROP/-> base | L910-923 |
| drawWalkOrder, uploadWalkSequence, newWalkOrderIfAsked | ESR/Rabi | no (2-step block [pad, pulse]) | -> ExperimentAWG | L925-1004 |
| perform (classic) | ESR skeleton | uses `AWG.Run` every point (correct) | -> ExperimentAWG `performClassic` | L1006-1078 |
| performWalk | ESR L1380 / Rabi L786 | no | -> ExperimentAWG | L1080-1179 |
| walkReduceOptions | ESR verbatim | no | -> ExperimentAWG | L1181-1194 |
| wrapUp, alternateSignal | ESR | ref label text only | KEEP thin | L1196-1221 |
| timelineParams, buildTimeline | — | yes; static, hardware-free, ns-exact | KEEP | L1239-1263, L1395-1488 |
| awgFingerprint | Rabi form | parts specific | KEEP parts; hashing -> base | L1265-1287 |
| updateSignalParam | ESR | `exist('ratioAcrossAverages','file')` fallback | -> base; DROP fallback (setup7AddPath always adds it) | L1289-1303 |
| reportTiming, checkNonNegScalar | — | yes | KEEP (trim) | L1305-1355 |

### 3.4 Helpers in `Setup 7/functions/`

| File | Callers (grep src + Setup 7) | Verdict |
|---|---|---|
| `walkReduce.m` (129) | ESR, ESRPulsed, Rabi, Ramsey, Echo, ESR_gapAom + 3 ESR copies, ramseyGateTest, ramseyWalkDiag, walkAudit, esrPulsedVsCwCompare, testWalkReduce | KEEP. Faithful to processData (checked) except `checkGlitchInData` and `digitizerFullDataAcquisition` branches; glitch check is SPCM-only so a no-op on setup 7's photodiode (json has checkGlitchInData true). `nanMeanCol` exists for Octave tests; fine. Double discard (warm-up block AND pass 1) is harmless, could drop one. |
| `walkUnscramble.m` (55) | Ramsey, Echo, testRamseyWalk, testEchoWalk | KEEP and use it in ESR/ESRPulsed/Rabi too (they inline the same 3 lines: ESR L1458-1463, ESRPulsed L1128-1130, Rabi ~L843-849). |
| `esrWindowPick.m` (386) | ESR.setCwWindow, level2.m, calibDetectionWindow, calibB1Rabi, calibFieldAlign, calibFieldSurvey, esrPulsedVsCwCompare | KEEP-SIMPLIFY: core is ~10 lines; ~250 lines of printed explanation. `awgBurst` (L288-294) claims "Exactly AWGExpESR's arithmetic" but ESR uses seamlessCycles (any n up to 4000 samples), not `ceil(1.05*minWf*f/S)`; error <= one segment (~0.25 us), negligible. Hard-limit term is circular with esrSafeInit (window chosen to fit the json padding, then padding capped to fit the window). |
| `esrSafeInit.m` (46) | ESR only | KEEP-SIMPLIFY into an assert in ESR.prepare once padding is its own property (§6.5, §7). |
| `awgExpPreflight.m` (422) | NONE (only `.git/index` matches) | DROP from ESR scope: tau-only checks (errors "tau is empty" on an ESR); may survive as a Ramsey/Echo/T1 script tool. |
| `ratioAcrossAverages.m` (138) | ESR, ESRPulsed, ESR_gapAom + 3 copies; setup7AddPath | KEEP (comment points at a stale `prod/Util/` path). |

### 3.5 Experiment.m changes that these classes rely on (ac2b08f -> now)
Drive-era (`ddc1b29`, all lab-side, none AWG-specific): ArduinoDaq timetagger branches; balancedMeas/
inputConfig removed and the inputConfiguration block commented out (L2073-2086); processData
`tauProbe` / `changeDetectionDuration` (L1633-1635); Ittai's commented `processDataCorrelation`;
`balancedSequence` moved in (L66); Yarden & Matityahu 1/2026 output-enable condition (L2033-2034).
processData's parts that walkReduce transcribes (L1651-1672) are UNCHANGED from the original.
Repo commits 2026-11-25..27 (not the overhaul): fit plumbing (`fitSpec` L838, `fit`, `clearFit`,
`requestFit`, `canFit`, `fitDuringRun` called after every average and at run end, `autoFit`,
`fitOptions`, `fits`); raw view (`rawSignal`, `rawWindowNames`, `isPlotRaw/isPlotRawAvailable`,
`currentView`, `viewTraces`) — ESR/ESRPulsed opt out with `isPlotRawAvailable = false`; save state
(`saveToFile`, `saveStatus`, `dataVersion`/`savedVersion`, onEvent hooks, `syncSaveStruct`, restart
takes its own param snapshot, `makeValidName` fix L2330), `rawSignal` L1009, `saveToFile` L1051, `fitDuringRun` L1121; plot labels (`plotXLabel/plotYLabel`,
`plotLabels`, `ExpPlotStyle.apply`); `PATH_ALL_EXPERIMENTS` now in-repo. The ESR/ESRPulsed classes rely
on: `fitSpec`, `plotXLabel/plotYLabel`, `isPlotRawAvailable`, `Spcm.signalUnits()`, and unchanged
`processData`/`getRawData`/`prepareInternal`/`getCombinedSterr`. `esrFitRobust` reads
`pulseDurationActual`/`mwPulseDuration` from pulsed ESR (esrFitRobust.m:2183-2192) — keep those names.

---------------------------------------------------------------------------------------------------

## 4. Walk-mode machinery: what it is, where it lives, what is duplicated

| Piece | ESR | ESRPulsed | Rabi / Ramsey / Echo (quick grep) |
|---|---|---|---|
| Sequence layout: one sequence per channel; block = [zero pad, waits for trigger][payload]; no GOTO, last step falls to step 1 | uploadWalkSequence L1286-1343 (payload = burst x numSegments; 3-step option) | L934-983 (payload = pulse waveform) | Rabi L702, Ramsey L474, Echo L604 |
| Warm-up blocks: `walkWarmupTriggers` copies of the first block at the start of each pass; their reads discarded | L1293, L1401-1403, L1462-1463 | L945, L1103-1130 | all three |
| Passes per pg.run: `pg.repeats = (N+warm)*P`, digitizer `2*(N+warm)*P` segments, override after prepareInternal | prepare L743-765; P = 1 fixed (L82) | prepare L683-701; P auto `choosePassesPerRun` L707-730 (digitizer + run-time caps) | Rabi L340 (maxDigitizerSegments 5000), Ramsey L356, Echo L392 (32000) |
| `repeats` reinterpreted as passes per average | L1394 | L1096 | all |
| Resync: stop + Run before every pg.run (else EnsureRunning) | L1443-1452 | L1117-1123 | Rabi L832, Ramsey L618, Echo L875 |
| Retry x5 per pg.run, count + report failed passes | L1436-1535 | L1112-1178 | all |
| Visit order: randperm per load, `walkOrder`, `lastVisitOrder`, data filed by `raw(:,walkOrder,:)=...` | L1274-1284, L1458-1463 | L925-932, L1128-1130 | Rabi inline; Ramsey/Echo via walkUnscramble |
| newOrderEveryAverage: re-upload ONLY the sequence (waveforms stay), assign, arm, re-stamp cache; `walkOrderFresh` skips the first average after a load | L1415-1434 | newWalkOrderIfAsked L985-1004 | Rabi L765, Ramsey L555, Echo L814 |
| Load cache / fingerprint on the AWG object (`isAlreadyLoaded`, `markLoaded`, `getLoadedCache`, `invalidateLoaded`; ResetStoredData invalidates) + SLISt:SIZE? check; cache holds indexSeq, seqAssetIndex, walkOrder, walkParts | awgLoadFingerprint L964 (anonymous cell), LoadAWG L1017-1061, markWalkLoaded L1345 | awgFingerprint L1265 (named parts + cls), tryLoadFromCache L822, reportCacheMiss L874, stampLoaded L899 | Rabi L393-560 (same as ESRPulsed); Ramsey/Echo: no DataHash cache (grep) |
| Reduction: walkReduce on all passes so far, every pg.run (live plot), then ratioAcrossAverages | L1488-1492 | L1148-1151 | Rabi L869 (getRatioDistributionValues inherited, NOT ratioAcrossAverages), Ramsey L652, Echo L909 |
| walkReduceOptions (spcm photodiode/GI flags + windows) | L1538 | L1181 | Rabi `walkReduceOptionsRabi` L918, Ramsey L717, Echo L797 |
| Tracking once per pg.run on the sweep-mean reference, then `obj.prepare` | L1502-1513 | L1159-1166 | Rabi same |

Also duplicated wholesale: `src/.../AWGExpESR_gapAom.m` (2051 lines, used by esrGapPowerScan/esrRefDipScan)
and `Setup 7/functions/classes/AWGExpESR_darkGap.m` (1741), `AWGExpESR_shiftedMW.m` (1860),
`AWGExpESR_shiftedMW_new.m` (1868) are full forks of AWGExpESR with the same walk/jump/FGEN code; the
last three have no callers. And `AWGExpHelmholtzAlignment < AWGExpESR` depends on ESR's interface
(mirrorSweepAround, run/restart, classic path).

**Belongs in ExperimentAWG (shared)**: the properties above; `drawOrder`, `uploadWalkSequence`
(from a per-point block definition), `prepareWalk` (PG/digitizer override), `choosePassesPerRun`,
`performWalk` (loop/retry/resync/unscramble/reduce/live update/tracking), `performClassic` (assign +
Run per point), `walkReduceOptions`, load cache (`fingerprint` with named parts + cls,
`tryLoadFromCache`, `reportCacheMiss`, `stampLoaded`, SLISt:SIZE? check), `updateSignalParam` /
`getRatioDistributionValues` via ratioAcrossAverages, outputs-on-every-run. Each subclass then supplies
only: its PG sequence, its waveforms and per-point step block, its fingerprint parts, its sweep vector.

---------------------------------------------------------------------------------------------------

## 5. Lab-member edits (not from the overhaul)

- `ExperimentAWG.m:242` — **Yarden, 26.8.26**: `round(commonFrequency)` inside gcd. KEEP.
- `ExperimentAWG.m:41` — unsigned comment `%%A2=10.7117*sin(0.048*A1-4.6333)+1.0252*sin(0.2927)`
  (Drive-era; looks like a lab amplitude fit). Harmless; ask who wrote it.
- `ExperimentAWG.m` `balancedSequence` -> `Experiment.m:66` (unsigned, Drive-era). KEEP.
- `Experiment.m:2033-2034` — **Yarden & Matityahu, 1/2026**: skip `fg.output=true` for
  'synthhd-2-SN-NA' as well as TektronixAWG; commented `obj.nChannels=numChannels`. (This is why ESR
  must turn the AWG outputs on itself, ESR L720-736.) KEEP.
- `Experiment.m` other Drive-era lab edits (unsigned except as noted): ArduinoDaq timetagger branches
  (copied "added by rotem"/"yachel" comments), `tauProbe`/`changeDetectionDuration` in processData,
  **Ittai 05.05.2025** commented `processDataCorrelation`, inputConfiguration block commented out,
  balancedMeas removed. Not AWG-ESR relevant; KEEP.
- AWGExpESR / AWGExpESRPulsed / helpers: no signed lab edits. `AWGExpESR.m:682` `{'MW','MW2'}` is
  unsigned (Drive sync) — attribution unknown; it is required because json `MWChannel` is a cell.
- Note: processData's photodiode normalisation (Yachel 03/25), omitnan (Yachel 23.07.23) and
  drop-first-repeat (Yachel 08.05.22) were already in ac2b08f; walkReduce transcribes them.

---------------------------------------------------------------------------------------------------

## 6. Bugs, inconsistencies, risky behaviour

1. **ESR `prepare` only calls LoadAWG when `changeFlag`** (L711-718, inherited from orig:L162).
   Walk never assigns per point, so a run with changeFlag false (a.restart, GUI Start again,
   AWGExpHelmholtzAlignment's `restart` loop) after ANOTHER experiment reloaded the AWG plays the
   other experiment's sequence (resync = stop + Run of whatever is assigned). Worse with
   newOrderEveryAverage: `uploadWalkSequence` rebuilds from stale `walkParts` waveform indices that now
   name the other experiment's waveforms, then `markWalkLoaded` stamps ESR's fingerprint on it
   (L1427-1428) — a false "loaded" state. ESRPulsed avoids this by calling LoadAWG on every prepare
   (cache makes it cheap, L681). Confidence: medium-high on the mechanism; run script and calibrations
   construct fresh objects (changeFlag true), so mostly hits GUI/restart use. Fix: always call LoadAWG.
2. **ESR classic path uses `EnsureRunning` instead of `Run`** after `assignSequence` (L1640-1643,
   default armCheckEvery -> 1). The overhaul's own later note (ESRPulsed L91-95, L1037-1042): the
   RSTate? answer can come back before the asset switch has stopped the AWG, so the point is measured
   with no/old MW. The original always called `Run` (orig:L273). Medium confidence. Matters for
   AWGExpHelmholtzAlignment and every "classic reference" diagnostic.
3. **ESRPulsed `prepare` sets `referenceDetectionDuration` every run** (L662) — Experiment's setter
   raises changeFlag unconditionally (Experiment.m:442), so resuming/continuing a run with
   currIter > 0 always pops "Critical parameters have been changed! restart?" (Experiment.m:563-576),
   and tracking's `obj.prepare` leaves changeFlag set. Medium-high confidence. Fix: assign only if
   different. (Same pattern: ESR's esrSafeInit cap only writes when smaller — fine.)
4. **timeDelay sign in ESR pads is wrong** (L1130-1134, L1245-1249; original orig:L210-214): for
   timeDelay < 0 it ADDS a negative delay to channel 2's pad (shorter than minWF), so both signs end
   up delaying channel 1 relative to channel 2, and the negative case may undercut the minimum
   waveform length. `fgenPhaseFor` (L924-934) documents the intended convention (negative delays ch2)
   and misreads LoadAWG. ESRPulsed does it right (abs + later channel + sub-sample remainder as phase,
   L758-781). High confidence on the arithmetic; dormant (json timeDelay = 0, channelPhase used).
5. **CW-ESR MW burst overhangs into the reference window.** Burst = det + laserInit (+~1 us trigger
   latency + minWF pad); reference window starts at det + gap + 0.1. With the json laserInit 46 us and
   gap 10 us (esrSafeInit allows up to 0.75*repeat - det = 90 us), the AWG plays ~36 us into the
   reference window and only the MW switch's off-isolation keeps it out — which the code itself doubts
   (driveMWSwitches note L101-125; esrRefDipScan investigates a reference dip ~10% of the signal dip).
   The original had laserInit 10 = gap (burst ends at the reference). esrRefDipScan sets padding 5 us
   to exclude overhang, i.e. its "baseline" is NOT the default run. Medium confidence that this
   contaminates the reference; high that the overhang exists. Fix: padding <= gap.
6. **Mirror mode (original, likely wrong)**: per-frequency sequence = two 3-step blocks [f][f_mirror]
   with no GOTO (L1151-1153 / orig:L227-229); each trigger advances one block, so consecutive repeats
   alternate f, f_mirror within each pg.run and both "normal" and "mirrored" rows average the mix.
   Medium-low confidence (depends on run mode); only AWGExpHelmholtzAlignment uses it. Suggest dropping.
7. **Walk per-run cost structure (speed, not correctness)**: walkReduce re-reduces all passes every
   pg.run (L1488): O(nRuns^2) work per average; small at P large, ~1-2 s/avg at P = 1, 300 runs.
8. `throwBaseObjException(Tracker.Name)` (L1392, L1589; orig:L245) — wrong case (`NAME`), only bites
   when the tracker is missing. ESRPulsed uses `Tracker.NAME`. High confidence, low impact.
9. Channel mapping differs: ESR drives AWG outputs `1:nChannels` (L736, L1054, L1074, L1186), ESRPulsed
   `activeChannels` (L679, L748, L866). With nChannels = 1 and MWChannel 'MW2', ESR plays output 1 but
   gates MW2. Also `get.activeChannels` (ExperimentAWG L101-111) does `if strcmp(MWChannel,'MW')` on
   the json's CELL {'MW','MW2'} -> array condition -> false -> activeChannels = 2. nChannels = 1 paths
   are fragile in both classes (preflight warns against nChannels = 1 anyway). Low priority.
10. ESR fingerprint is an anonymous cell hash without class name or MaxNormPowerAllowed (L976-983);
    ESR_gapAom and the 3 copies use the same recipe, so they share fingerprints (probably identical AWG
    content, so harmless). ESRPulsed/Rabi `parts.cls` form is better. Low.
11. `esrWindowPick.awgBurst` (L288-294) is not ESR's arithmetic (see §3.4). Negligible.
12. Walk discards twice (warm-up block + pass 1 when > 10 passes; walkReduce L70). Harmless, -1/300 data.
13. Comments narrate history (e.g. L26-365 is ~340 lines of property essays; ESRPulsed header 99 lines);
    `ratioAcrossAverages` header points at `prod/Util/`. Clutter.

---------------------------------------------------------------------------------------------------

## 7. Lean rebuild: proposed structure and where the speed items land

**ExperimentAWG (shared walk API, ~350-400 lines added)**
- Properties: `useSequenceWalk=true`, `passesPerRun=[]` (auto), `maxRunSeconds=10`,
  `maxDigitizerSamples` (per pg.run, one measured number in SAMPLES, replacing Rabi's 5000-segment and
  Ramsey/Echo/ESRPulsed's 32000-segment-scaled constants), `walkWarmupTriggers=1`,
  `randomizeOrder=true`, `newOrderEveryAverage`, `resync` policy, `channelPhase`; protected
  `walkParts, walkOrder, walkOrderFresh, seqAssetIndex, passesPerRunUsed, lastVisitOrder`.
- Subclass hooks: `x = sweepValues(obj)`; `S = pulseSequence(obj)`; `parts = fingerprintParts(obj)`;
  `blocks = uploadWaveforms(obj)` returning, per point and channel, the step list
  `{wf, rcount, trig}` of ONE block (ESR: [pad(wait), burst x n]; pulsed: [pad(wait), pulse]).
- Base methods: `prepareAWG(S)` (prepareInternal, outputs on via activeChannels, ALWAYS `loadAWG`,
  walk PG/digitizer sizing), `loadAWG` (cache: named parts + cls hash, SLISt:SIZE? check, miss reason,
  stamp), `buildClassicSequences(blocks)` / `uploadWalkSequence(order)` from the same blocks,
  `choosePassesPerRun`, `perform` -> `performWalk` / `performClassic` (assign + `Run`, never
  EnsureRunning), `walkUnscramble` + `walkReduce` + `ratioAcrossAverages`, `walkReduceOptions`,
  tracking hook. No FGEN, no jump, no armCheckEvery, no compact/burst options.

**AWGExpESR (~250-350 lines)**: frequency sweep; CW PG sequence (original 6 events); burst =
seamlessCycles short waveform looped to `det + mwPadding` with `mwPadding` its OWN property
(default = delayBetweenDetections, i.e. burst ends at the reference window; fixes §6.5 and removes the
laserInit/json collision so esrSafeInit becomes a one-line assert); window from tauPol (esrWindowPick
core) in loadJsonParams; channelPhase only (timeDelay, if nonzero, converted to per-frequency phase
360*f*td); no mirror (or mirror re-done as a second pass if Helmholtz alignment needs it); fitSpec,
alternateSignal.

**AWGExpESRPulsed (~400 lines + separate `plotPulsedSequence.m`)**: timeline (buildTimeline,
timelineParams), pulse waveform with ESRPulsed's correct inter-channel delay, piTimeAmplitude helpers,
reportTiming trimmed; everything walk/cache/classic from the base.

**Speed-review items**
1. *CW ESR passesPerRun = 1 (L82) -> ~300 pg.runs/average with repeats = 300.* Lands in the base
   `choosePassesPerRun` (auto, as the other four classes already do). BUT for CW ESR the binding
   constraint is digitizer data: 2*(N+1) segments x 150 us x 100 MS/s = 6.06 MS per pass, above the
   4.8e6-sample working figure (esrPulsedVsCwCompare L143) at P = 1 already. So auto-P alone leaves CW ESR
   near P = 1; the real lever is the digitizer sample rate for long CW windows (always MAX 100 MS/s,
   Digitizer.m:172-184; 10 MS/s or lower would cut per-pass data 10x+ and allow P ~ 10-150 under the
   10 s run cap) — that is in the digitizer read path (out of this scope) — plus a measurement of where a
   CW pg.run's time actually goes (resync vs pg.run vs digitizer transfer). Uncertain until timed.
2. *resyncEveryPass stops + re-arms before every pg.run (ESR L1443-1449, same in 4 classes).* Lands in
   base `performWalk`. With P auto it is once per pg.run (negligible when P is large). Cheaper policy:
   resync at the start of each average and after any failed/retried pg.run (the case it exists for,
   L1516-1532); per-run resync optional. A missed AWG trigger is silent, so if per-run resync is dropped
   consider a cheap sequencer-position check after each pg.run (needs verifying that the AWG70002A
   step query exists and is fast — unverified).
3. *newOrderEveryAverage re-uploads the sequence every average (ESR L1421-1432, ESRPulsed L985-1004).*
   Lands in base. Its cost is sequence build + FIRST arm after a load, which the driver documents as
   ~0.16 s/step (FrequencyGeneratorTektronixAWG.m:74-82; ESR walk = 2*(N+1) = 404 steps/channel at 201
   points) — possibly much less now with short bursts/visadev; the run prints it ("Average %d: new visit
   order -- sequence %.1f s + arm %.1f s"). Options: measure first; if material, pre-upload K
   differently-ordered sequences once and rotate with `assignSequence` per average (~0.5 s asset-change
   arm), or default it off (warm-up block already removes the start-of-pass bias it targets).
