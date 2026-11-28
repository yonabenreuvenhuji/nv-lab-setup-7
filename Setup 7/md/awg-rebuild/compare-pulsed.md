> **Reference notes for the AWG rebuild** (see `../AWG_REBUILD.md`): a method-by-method comparison of AWGExpRabi, AWGExpRamsey, AWGExpEcho and AWGExpT1,
> original (`ac2b08f`) vs current (`cab337c`), written on 2026-11-28 by a review agent. The key
> claims were checked against the code and are summarised in AWG_REBUILD.md; treat the rest as a map
> to verify against the code before acting on it. Line numbers refer to `cab337c`.

# Pulsed AWG experiments: Rabi, Ramsey, Echo, T1 -- original vs current

Read-only review. Repo `C:\Users\yonab\projects\nv-lab-setup-7`, branch `awg-rebuild` (= `setup-7` @ `cab337c`).
ORIGINAL = `ac2b08f` (2025-04-08). CURRENT = working tree. Line numbers are CURRENT unless written `orig:NN`.
Copies of the originals used for this review: `...\scratchpad\awg\orig\*.m`.

Confidence tags: **[sure]** read and traced; **[likely]** inferred from code + context; **[unsure]** needs a lab check.

---

## 0. Facts that apply to all four classes

- **Git history is not granular.** Everything between `ac2b08f` and the Drive sync `ddc1b29` (2026-11-25) arrived in one
  commit. After that only three small commits touched these files, all by the user:
  `0de3995` (plot labels `plotXLabel/plotYLabel`), `f57b89b` (2026-11-26: **flipped `useSequenceWalk` and
  `newOrderEveryAverage` defaults from false to true** in Rabi/Ramsey/Echo), `abef1ed` (`fitSpec`, `rawWindowNames`
  for the experiment window). So: walk was opt-in in the Drive code; it became the default two days ago.
- **Lifecycle** (`Experiment.run`, Experiment.m:546-676): `prepare` runs first; then if `changeFlag` it is cleared and
  (at `currIter==0`) `reset` allocates `signal` with `getTotalNumberOfParams` -- i.e. AFTER `LoadAWG` has snapped/rounded
  `tau`, so array sizes match the post-load tau. `restart()` sets `restartFlag` only (not `changeFlag`).
- **Outputs off at end of run**: `wrapUpInternal` sets `fg.output=false` and `fg.disconnect` (Experiment.m:1947-1951);
  the driver's `disconnect` sends `AWGCONTROL:STOP:IMMEDIATE;:OUTP1 OFF` unless `keepOn` (driver 512-527).
  `prepareInternal` never turns a TektronixAWG back on (Experiment.m:2034, Yarden/Matityahu 1/2026 condition).
  Only `workChannels = ...` turns outputs on (driver 630-642). `setup7Session.m:11-13,41` sets `awg.keepOn = true`
  **as a declared stopgap** "until every class re-enables its outputs on every run". Only Rabi does (288).
- **Driver cache**: `ResetStoredData` calls `invalidateLoaded` (driver 1423-1426), so any class that does a fresh load
  invalidates another class's stamp. No cross-class false hit through a normal load. [sure]
- **Driver goto**: `LoadSequence` appends `goto first` on the last step when all goto targets are 0 (driver 1612-1615),
  so the explicit `gotoList(nSteps)=1` in Rabi/Ramsey/Echo walk uploads is redundant (ESRPulsed omits it).
- **Digitizer**: `PhotoDiodeDigitizerNiDaqControlled.readFromExperiment` errors on a wrong read count, so a short read
  cannot pass silently; the 3rd argument of `prepareExperimentCount` is ignored on this digitizer.
- **No R2023b-only code** found in these four classes (no legacy `visa`, Java, etc.). The R2023b-era items live in the
  driver/diagnostics, not here.

---

## 1. AWGExpRabi (326 -> 1227)

### 1.1 Original (`ac2b08f`)
- **PG sequence per repeat** (orig:93-111): `TRIG_DURATION` [trigger(s)+MW], gate `MW` nickname `'MW'` = `tau(end)`,
  `lastDelay` **with MW on**, detection, init, then either a reference detection (+1 us) or (balanced) a dark copy of
  trigger/`'MW'`/`lastDelay` with no channels, then reference detection + init. 2 detections per repeat.
- **AWG** (`LoadAWG`, orig:122-206), only if `(changeFlag||restartFlag) && ~dontLoadAWG`: `ChangeSampleRate(0.2 us base
  rounded to MW period)`; per channel `initZero` (zero pad = channel delay) + `constStep` (0.2 us cosine); per tau a
  residue waveform (`tau mod base`, + minWaveformTime zeros), residues within 1% of an existing one are **snapped**
  (obj.tau rewritten), adjacent duplicates deleted. One AWG sequence **per tau per channel**:
  `[initZero, constStep x floor(tau/base), residue]`, trigger flags `[1 0 0]`.
- **Per average** (`perform`, orig:208-309): `randperm` over taus; per point: `pg.changeSequence('MW', tau)` (+`lastDelay`
  = max-tau if `constantTime`), `assignSequence` per active channel, `AWG.Run`, **`pause(1)`**, `getRawData`,
  `processData`, store, tracking per point, up to 10 retries. Time-tagger end-of-average reprocessing block (rotem 18.4.21).
- **Reduction**: `getRatioDistributionValues(S1,S2)` across averages -> `signalParam`.

### 1.2 Current
Modes: **walk (default since f57b89b)** and **classic**. Run script (`runScriptBasicExpAWG.m:78-141`): coarse and fine
Rabi, both walk (defaults), `nChannels=2`, `balancedSequence=1`, `timeDelay=0`, coarse `repeats=300`, ~100 taus;
fine `repeats=3000`, ~33 taus (7 x t_pi in steps of t_pi/5).

- **prepare** (212-338): same PG sequence as original (gate still `tau(end)`, 243/254). New: `AWG.workChannels =
  obj.activeChannels` on **every** prepare (288, outputs back on). LoadAWG still gated by `changeFlag||restartFlag`.
  Walk branch (295-334): `pg.repeats = (nTau+warm)*P`, second `spcm.prepareExperimentCount(2*(N+warm)*P, 2*seqT*reps, 1)`
  (prepareInternal already called it once with classic numbers -> **two digitizer commits per prepare**), prints.
- **LoadAWG** (935-1080): first `tryLoadFromCache` (fingerprint of the *requested* state; hit restores snapped tau,
  indexSeq, walk state, re-applies workChannels/amplitude, and in walk re-assigns + `Run`). Miss -> walk: `LoadAWGWalk`;
  classic: original body + progress reporting + `stampLoaded`.
- **LoadAWGWalk** (569-700): same waveforms as classic (copied code), then `walkParts` + `uploadWalkSequence(randperm)`.
- **uploadWalkSequence** (702-763): ONE sequence per channel, blocks `[initZero, constStep x n, residue]` `[1 0 0]` (or
  2-step when n=0), `walkWarmupTriggers` copies of block `order(1)` in front, explicit goto 1 on last step, stop,
  replace `AWG.sequences`, `LoadSequence`, assign to `activeChannels`, `Run`.
- **performWalk** (786-916): `newWalkOrderIfAsked` (re-upload sequence only, re-stamp cache under the *entry* key);
  `nRuns = ceil(repeats/P)`; per pg.run: `resyncEveryPass` -> `stop:immediate` + `Run` (else `EnsureRunning`);
  `getRawData`; inline reshape `[nDet, N+warm, P]`, drop warm-up, `raw(:, walkOrder, pass) = ...`; `walkReduce` over
  passes so far; ratios; tracking once per pg.run (mean reference over the sweep) then `prepare`; 5 retries.
  `repeats` means **passes**.
- **classic perform** (1082-1210): original minus `pause(1)` (comment 1123-1147).

**Physics decision**: the MW gate is fixed for the whole walk at the value the PG sequence was built with; the AWG
waveform defines the pulse and idles at zero for the rest of the gate. The gate is `tau(end)` (243), **not** `max(tau)`
although the comment (296) and the print (333) say max. Plus `lastDelay` keeps MW on (244), which gives slack.
`constantTime` is moot in walk (sequence length is constant).
**Validated**: `walkAudit` / `walkAuditDecompose`: Rabi walk = 98% +/- 1.7% of classic contrast, gate-tail tilt
+0.0003 +/- 0.0002 on a 1.0 us excess gate (quoted in `ramseyGateTest.m:22-26`, `testContrastMetric.m:53-54`);
`rabiWalkCompare`, `rabiStageTimer`, `rabiTimingProbe` were the timing/agreement tools. The tested excess (1 us) is
smaller than the coarse run's (up to ~6 us); the Echo gate test (240 us, populations) covers that indirectly.

### 1.3 Method table (AWGExpRabi)

| name | status | what changed | why | verdict | line |
|---|---|---|---|---|---|
| props `totalZero` | unchanged | never read | - | DROP (only declared here and in RabiCont/NAMECooled copies; not used by Rabi) | 11 |
| props `smallOnDelay/smallOffDelay` | unchanged | set in ctor, never used in the sequence; only fed to the fingerprint (435-436) | - | DROP | 12-13, 125-126 |
| prop `dontLoadAWG` | unchanged | only gates LoadAWG (291) | manual skip of upload | DROP (superseded by the load cache; with walk it leaves `walkOrder` empty -> walk errors) | 14, 291 |
| walk props `useSequenceWalk, passesPerRun, passesPerRunUsed, walkWarmupTriggers, resyncEveryPass, seqAssetIndex, walkOrder, newOrderEveryAverage` | new | walk mode | speed | KEEP (move to base) | 27-92 |
| `maxDigitizerSegments = 5000` | new | no setter, no validation | "largest measured to work" | KEEP-SIMPLIFY: one shared ceiling (32000 elsewhere, see §7) | 58 |
| `channelPhase` + setter + `channelPhaseRadians` | new | relative phase written into the cosine | `timeDelay` only has sample-grid resolution | KEEP, move to ExperimentAWG (4 identical copies) | 52, 167-176, 383-391 |
| protected `walkParts, walkOrderFresh, walkCacheKey` | new | per-average re-order state | newOrderEveryAverage | KEEP (base) | 95-102 |
| `fitSpec`, `rawWindowNames` | new (abef1ed, GUI) | experiment-window hooks | GUI rehaul | KEEP | 105-113 |
| ctor | modified | plot labels (0de3995) | GUI | KEEP | 115-139 |
| `set.tau` | unchanged | - | - | KEEP | 144 |
| walk setters (`useSequenceWalk`, `passesPerRun`, `walkWarmupTriggers`, `resyncEveryPass`, `newOrderEveryAverage`) | new | validation; `passesPerRun` raises `changeFlag` | - | KEEP-SIMPLIFY (base; `passesPerRun` does not need `changeFlag`: prepare recomputes pg.repeats every time) | 151-200 |
| `prepare` | modified | workChannels every run (288); walk branch (295-334) | outputs-off bug after the driver's stop fix; walk PG/digitizer sizing | KEEP; SUSPECT gate `tau(end)` vs `max(tau)` (243, 254); KEEP-SIMPLIFY the double `prepareExperimentCount` | 212-338 |
| `choosePassesPerRun` | new | P = min(repeats, floor(maxSeg/(2*(N+warm)))); explicit P **not clamped** to repeats | auto P | KEEP-SIMPLIFY (one shared version with clock cap, like Echo/ESRPulsed) | 340-381 |
| `awgLoadFingerprint` | new | hash of requested state | load cache | KEEP-SIMPLIFY (hash the *snapped* plan, see §6 R9) | 393-438 |
| `expectedSequenceCount` | new | never called (tryLoadFromCache computes inline, 473-479) | - | DROP (dead) | 440-448 |
| `tryLoadFromCache` | new | hit restores state, verifies `SLISt:SIZE?`, re-arms in walk | skip 249 s upload | KEEP (base) | 450-516 |
| `reportCacheMiss` | new | names changed fields | diagnosability | KEEP-SIMPLIFY (base; or one line) | 518-542 |
| `stampLoaded` | new | stamps entry key, payload = snapped state | cache | KEEP (base) | 544-567 |
| `LoadAWGWalk` | new | duplicate of classic waveform build + walk upload | walk | KEEP-SIMPLIFY: one waveform builder shared with classic (lines 589-675 duplicate 947-1044 incl. a 20-line comment twice) | 569-700 |
| `uploadWalkSequence` | new | one sequence/channel | walk | KEEP (base, generic over a per-point block); add MAX_SEQUENCE_STEPS check (Ramsey/Echo have it); drop redundant goto (751) | 702-763 |
| `newWalkOrderIfAsked` | new | re-upload sequence per average, re-stamp cache | drift decorrelation | KEEP (base) | 765-784 |
| `performWalk` | new | pass acquisition, inline unscramble | walk | KEEP (base; use `walkUnscramble` like Ramsey/Echo) | 786-916 |
| `walkReduceOptionsRabi` | new | identical to 4 other copies | - | KEEP-SIMPLIFY (one copy in base) | 918-933 |
| `LoadAWG` (classic body) | modified | cache, walk dispatch, progress reporting incl. `AWG.prog.buildCount` (1032) | speed/UX | KEEP-SIMPLIFY (progress text and reuse statistics are clutter; `min([])` guard only in walk copy, 645-649) | 935-1080 |
| `perform` (classic) | modified | `pause(1)` removed (1123-1147 comment) | 1 s/point waste; `Run` already waits for armed | KEEP (classic as fallback) | 1082-1210 |
| rotem `k`, `f1` + time-tagger block | unchanged | end-of-average reprocessing when `length(data)==2*repeats*N` | time tagger | DROP for setup 7 (never true with the digitizer; `data` undefined if all points skipped) | 1098-1109, 1194-1199 |
| `wrapUp`, `alternateSignal` | unchanged | - | - | KEEP | 1212-1224 |

---

## 2. AWGExpRamsey (304 -> 841)

### 2.1 Original
- **PG** (orig:97-123), per k = 1..1+doubleMeasurement: 1 us pad **MW on**, trigger(+MW), gate `'tau'` =
  `tau(end)+2*halfPi` MW, 1 us MW pad, `lastDelay` dark, detection, init, reference detection (or GI variant).
  `detectionPeriodsPerRepeat = 2*(1+doubleMeasurement)`.
- **AWG** (orig:137-178), only if `changeFlag`, **before** `prepareInternal`: no sample-rate change (inherits whatever
  the previous experiment left), `halfPiTime` rounded to the sample grid; per tau per channel TWO waveforms each
  holding both pi/2 pulses (`[pi/2, tau, pi/2]`, reference with the 2nd pi/2 phase +pi); one sequence per tau per
  channel `[wf, wfRef]`, both trigger-gated. **orig:158 uses undefined `minWaveformTime`** -> the original LoadAWG could
  not have run as committed. [sure]
- **perform** (orig:181-280): randperm; per point `changeSequence('tau', tau+2hp)` (+lastDelay), `assignSequence(…,1)`
  and `(…,2)` hard-coded, `Run`, `getRawData`, `processData`; 5 retries; reduction: ratios rows (1,2) = |1>, (3,4) = |0>.

### 2.2 Current
Modes: **walk (default)**, classic. Run script (165-201): `nChannels=2`, `balancedSequence=1`, `constantTime=1`,
`smallDelay=0.5`, `repeats=3000`, `averages=2`, tau `0.005:0.0154:2.5` (~162 points), `laserInit=16`.

- **prepare** (242-354): pads now `smallDelay` with **MW off** (273/276; orig used 1 us with MW on), GIMeas branch
  removed, balanced branch added (281-294), two-channel list `{'MW','MW2'}` (263). LoadAWG only on `changeFlag` (297),
  before `prepareInternal`. Walk branch (303-349): `pg.repeats=(N+warm)*P`, second digitizer prepare, print.
- **LoadAWG** (397-471): waveforms as original (+`channelPhase`, `workChannels=activeChannels`, `minWaveformTime`
  defined); walk -> `walkParts` + `uploadWalkSequence(randperm)`; classic -> original sequences. **No load cache.**
- **uploadWalkSequence** (474-553): one sequence/channel, block = `[wf_i, wfRef_i]` both trigger-gated -> **one block =
  one PG repeat only if doubleMeasurement** (2 triggers/repeat). MAX_SEQUENCE_STEPS check (508).
- **performWalk** (573-690): as Rabi but uses `walkUnscramble` and `publishRamsey`.
- **classic perform** (734-817): assign loop over `activeChannels` (768-770), `publishRamsey`.

**Physics decision**: gate fixed at `tau(end)+2*halfPi` (275; comment 304-329 says max). After the second pi/2 the state
is a population, so the tau-dependent wait before readout decays at T1, not T2*. **Validated**: `ramseyGateTest`
(4 runs A classic / B walk short gate / C walk long gate / D classic): 4.05 us of excess gate = 106% +/- 5% of classic
contrast (quoted in `echoGateTest.m:15`); `walkAuditDecompose`: Ramsey 102% +/- 4.1%. The famous "walk = 0.45 of
classic" (`ramseyWalkDiag`) was retracted as a bad statistic (`testContrastMetric.m:9-52`). `testRamseyWalk` grades the
unscramble offline; `ramseySpeedProbe`/`ramseyStageTimer` measured 0.588 s overhead per tau in classic.

### 2.3 Method table (AWGExpRamsey)

| name | status | what changed | why | verdict | line |
|---|---|---|---|---|---|
| walk props + `maxDigitizerSegments=32000` + `channelPhase` | new | as Rabi; 32000 from `ramseySpeedProbe` (allocation accepted, correctness via walk-vs-classic) | walk | KEEP (base) | 17-91 |
| protected `walkParts, walkOrderFresh, seqAssetIndex` | new | `seqAssetIndex` protected here, public in Rabi | - | KEEP (base) | 140-146 |
| `fitSpec`, `rawWindowNames` | new (abef1ed) | GUI | - | KEEP | 97-105 |
| ctor | modified | plot labels | GUI | KEEP | 107-137 |
| walk setters | new | `passesPerRun`, `walkWarmupTriggers`, `maxDigitizerSegments` raise `changeFlag` -> **full waveform re-upload** (no cache) for PG-only knobs | - | KEEP-SIMPLIFY (no changeFlag for PG-only knobs) | 151-208 |
| `set.doubleMeasurement` | unchanged | - | - | KEEP | 209 |
| (missing) `set.tau` | unchanged (absent in orig too) | changing only `tau` never sets `changeFlag` | - | SUSPECT, add setter (§6 R4) | - |
| `channelPhaseRadians` | new | copy of Rabi's | - | KEEP (base) | 226-238 |
| `prepare` | modified | smallDelay pads MW-off, balanced branch, GIMeas removed, `{'MW','MW2'}`, walk branch | lab edits + walk | KEEP; SUSPECT `tau(end)` gate (275), balanced half uses nickname `'MW'` / `tau(end)` (288) so classic `changeSequence('tau')` doesn't follow it (§6 R7); `detectionSequnceDuration` unused (248) | 242-354 |
| `choosePassesPerRun` | new | nDet-aware digitizer cap, explicit P not clamped | - | KEEP-SIMPLIFY (base) | 356-394 |
| `LoadAWG` | modified | `minWaveformTime` defined (orig bug), activeChannels, channelPhase, progress, walk branch | - | KEEP; add cache; set a defined sample rate (inherits today) | 397-471 |
| `uploadWalkSequence` | new | | walk | KEEP (base); assert doubleMeasurement (§6 R3) | 474-553 |
| `newWalkOrderIfAsked` | new | no cache re-stamp (no cache) | - | KEEP (base) | 555-571 |
| `performWalk` | new | uses walkUnscramble | - | KEEP (base) | 573-690 |
| `publishRamsey` | new | ratios factored out; same as `publishEcho` | walk/classic parity | KEEP (base `publishRatios`) | 692-715 |
| `walkReduceOptionsRamsey` | new | copy | - | KEEP-SIMPLIFY (base) | 717-732 |
| `perform` (classic) | modified | activeChannels assign loop, publishRamsey | lab edit + refactor | KEEP | 734-817 |
| `wrapUp`, `alternateSignal` | unchanged | | | KEEP | 819-838 |

---

## 3. AWGExpEcho (377 -> 971)

### 3.1 Original
- **PG** (orig:116-142): as Ramsey (1 us MW-on pads), gate `'2tau'` = **`2*tau(end)`** (ignores `cycles` and `halfPi`!),
  `x = 2*tau`.
- **AWG** (orig:158-251), on `changeFlag`: `baseWFtime = min(0.5, tau(1), diff(tau))` clamped to the min waveform,
  ceil'd to the MW period, `ChangeSampleRate(base)`, `halfPi` rounded, **`tau = ceil(tau/base)*base`** + adjacent
  duplicates removed. Fixed waveform set: one zero step (`base`), per channel first pi/2 (phase-referenced to its end),
  last pi/2, last pi/2 ref (+pi), pi about X / about Y (`centerPulseTime = 2*base`). Per tau per channel one sequence:
  `[firstHalf, (zero x zs, pi, zero x zs) x cycles, lastHalf]` twice (signal, reference), trigger on each half's first
  step; `zs = (tau - base)/base` passed through **`fix()`** (orig:245).
- **perform** (orig:254-353): randperm; `changeSequence('2tau', 2*tau)`; assign 1 (and 2); `Run`; `getRawData`.

### 3.2 Current
Modes: **walk (default)**, classic. Run script: Hahn (244-282) `cycles=1`, `tau = 1:60` (60), `repeats=2000`,
`constantTime=1`, `smallDelay=1`, `f=2820.6`; XY8 (285-315) `cycles=8`, `tau = linspace(1,15,120)` (becomes **94** after
LoadAWG rounding), frequency from json.

- **prepare** (278-389): smallDelay MW-off pads, balanced branch (316-329, nickname `'2tau'` mirrored), gate
  **`2*max(tau)*cycles + 2*halfPi`** (310/323), `x = 2*tau*cycles` (385). LoadAWG on `changeFlag` (332) before
  `prepareInternal`. Walk branch (347-383) prints the excess gate and a ">10 us UNTESTED" warning (373-382).
- **LoadAWG** (458-578): original waveforms + `channelPhase` + activeChannels; per-tau block now built by `blockFor`
  (580-602), used by both classic (568-575) and walk (`uploadWalkSequence`, 604-682). **No load cache** (upload is
  small: 1+5*nCh waveforms).
- **choosePassesPerRun** (392-456): digitizer AND clock (`maxRunSeconds=30`) caps, explicit P clamped to repeats.
- **performWalk** (832-947): as Ramsey (`walkUnscramble`, `publishEcho`).
- **classic perform** (685-767): `changeSequence('2tau', 2*tau*cycles + 2*halfPi)` (715) and matching `lastDelay` (717).

**Physics decision**: gate held at `max(tau)` for every block; tau lives in AWG zero-step repeat counts, so the NV sees
the right sequence; excess gate = `2*cycles*(max-min tau)`. **Validated**: `echoGateTest` (same A/B/C/D design):
"harmless out to 240 us of excess **at the 17% level**" (`echoFitRobust.m:231-233`, run script 287); error-bar factor
2.63 (`t1GateTest.m:84`). `testEchoWalk` grades trigger count per block, repeat counts, step ceiling offline. The
`prepare` warning still cites only the 4.05 us Ramsey result -> stale.

### 3.3 Method table (AWGExpEcho)

| name | status | what changed | why | verdict | line |
|---|---|---|---|---|---|
| walk props + `maxDigitizerSegments`, `maxRunSeconds`, `channelPhase` | new | clock cap Echo-only (plus ESRPulsed) | long blocks | KEEP (base) | 19-98 |
| protected walk state | new | | | KEEP (base) | 102-112 |
| `fitSpec`, `rawWindowNames` | new (abef1ed) | | GUI | KEEP | 116-124 |
| ctor | modified | plot labels | GUI | KEEP | 126-159 |
| `set.pulsePhase`, `set.cycles`, `set.doubleMeasurement` | unchanged | | | KEEP | 164-176, 245 |
| (missing) `set.tau` | absent in orig too | tau-only change does not reload | | SUSPECT (§6 R4) | - |
| walk setters | new | `maxRunSeconds`, `maxDigitizerSegments`, `passesPerRun` raise changeFlag (needless reload) | | KEEP-SIMPLIFY (base) | 189-243 |
| `channelPhaseRadians` | new | copy | | KEEP (base) | 262-274 |
| `prepare` | modified | gate `2*max*cycles+2hp`, smallDelay, balanced, x axis, walk branch | correct gate for cycles>1 (lab) + unsorted lists (overhaul) | KEEP; SUSPECT gate built **before** LoadAWG rounds tau up (§6 R2); stale warning text (373-382) -> SIMPLIFY; misplaced comment 339-345 | 278-389 |
| `choosePassesPerRun` | new | two ceilings, fallback arithmetic if pg duration unknown | | KEEP-SIMPLIFY (base; drop the fallback) | 392-456 |
| `LoadAWG` | modified | channelPhase, activeChannels, progress, walk branch, `blockFor` | | KEEP; `%d` of a float + no newline at 475 (cosmetic) | 458-578 |
| `blockFor` | new | factored per-tau block | one block for both paths | KEEP; **SUSPECT `fix()` of float repeat count** (572, 662) and adjacent zero steps (594-595) (§6 R1, §7) | 580-602 |
| `uploadWalkSequence` | new | | walk | KEEP (base) | 604-682 |
| `perform` (classic) | modified | `2*tau*cycles+2hp` gate, activeChannels loop, publishEcho | lab edit | KEEP | 685-767 |
| `publishEcho` | new | = publishRamsey | | KEEP (base) | 769-795 |
| `walkReduceOptionsEcho` | new | copy | | KEEP-SIMPLIFY | 797-812 |
| `newWalkOrderIfAsked`, `performWalk` | new | copies of Ramsey's | | KEEP (base) | 814-947 |
| `wrapUp`, `alternateSignal` | unchanged | | | KEEP | 949-968 |

---

## 4. AWGExpT1 (294 -> 871)

### 4.1 Original
- Constructor registered under **`AWGExpRamsey.NAME`** (orig:21) -> constructing a T1 deleted a live Ramsey, routed
  events/autosave under 'AWG Ramsey'. [sure]
- **PG** (orig:96-107): trigger(+MW), `'tau'` gate **MW on for the whole tau**, `lastDelay` dark, detection, init,
  reference, 1 us. Two-channel list `{MWChannel,'MW2'}` (orig:88).
- **AWG** (orig:121-167), on `changeFlag`: `SampleRate = MAX`, per channel `initZero`, `pi` (piTime + minWF),
  `noPi` (same, zeroed); ONE sequence per channel `[zero, noPi, zero, pi]` triggers `[1 0 1 0]` -> half 1 = no pi (|0>),
  half 2 = pi (|1>). `piTime` not rounded and `toRound` not passed -> AddWaveformByFunction refuses an off-grid pi.
- **perform** (orig:170-270): assign + `Run` ONCE per average (tau-independent AWG); per point
  `changeSequence('tau', tau)` (+lastDelay), `getRawData`. Labels `|1>` for rows 1-2 (wrong), alternateSignal =
  `signalParam2 - signalParam` = rows(3,4) - rows(1,2).

### 4.2 Current
Only **classic** (no walk). Run script cell "AWGExpT1. Doesn't work yet." (328-364): `nChannels=2`, `repeats=3000`,
`averages=6`, `constantTime=false`, `mwGateMode='tau'`, 12 log-spaced taus 100..6000 us.

- **mwGateMode** `'tau'` (default, historical: MW open through tau), `'pulse'` (open `mwHoldUs` only, then closed;
  `tau` event = tau - hold), `'all'` (open through tau AND lastDelay: constant dose with constantTime). For
  `t1GateTest`'s three-arm leak measurement. **Validation: offline only** (`testT1Gate`, t1-t14); `t1GateTest` (~25 min)
  has not been run per the run-script comment; 'pulse' is "the mode nobody has run yet" (417).
- Other changes: NAME fix (168), |0>/|1> labels swapped to match the sequence (195-212), `mwChannelNames` (290-376),
  `piTime` rounded to the sample grid + `toRound=1` (569-577, 629-635), prePulse guard (604-612), doubleMeasurement=false
  builds `[zero, pi]` (659-676), assign to `activeChannels` (708-711), `checkProjectionLabels` (808-839),
  alternateSignal variable names swapped (850-868).

### 4.3 Method table (AWGExpT1)

| name | status | what changed | why | verdict | line |
|---|---|---|---|---|---|
| `channelPhase` + setter + radians | new | copy | | KEEP (base) | 15-29, 219-228, 273-285 |
| `mwGateMode`, `mwHoldUs` (+setters), protected `mwGateOpenUs, mwHoldUsed, usePulseGate` | new | gate modes | T1 leak test | KEEP `'tau'`/`'pulse'`; `'all'` is a test arm only -> KEEP only if t1GateTest is kept; compress the 80-line comment | 31-130, 236-261 |
| `fitSpec`, `rawWindowNames` | new (abef1ed) | | GUI | KEEP | 135-144 |
| ctor | modified | NAME fix; labels swapped | real bug | KEEP | 146-213 |
| `set.doubleMeasurement` | unchanged | | | KEEP | 229 |
| `mwChannelNames` | new | robust MW channel list (cell `MWChannel` from json) | every T1 run crashed with `{MWChannel,'MW2'}` | KEEP-SIMPLIFY: move to base, use in all four (Rabi/Ramsey/Echo still do `{MWChannel}` at nChannels=1) | 290-376 |
| `prepare` | modified | mwChannelNames, gate modes, hold calc (ceil to ns), max(tau), dose print | | KEEP-SIMPLIFY (print block 477-513 is clutter); `detectionSequnceDuration` unused (386) | 380-530 |
| `LoadAWG` | modified | activeChannels, piTime rounding, prePulse guard, toRound, single-measurement branch, progress | real bugs (off-grid pi, wrong output at 1 channel) | KEEP; use `channelsDifference` instead of the inline copy (583-612) | 533-681 |
| `perform` | modified | activeChannels assign, pulse-gate tau-hold, checkProjectionLabels | | KEEP | 684-806 |
| `checkProjectionLabels` | new | data-driven label sanity print | | DROP or KEEP-SIMPLIFY (a heuristic print; the label fix is settled) | 808-839 |
| `wrapUp` | unchanged | | | KEEP | 841-848 |
| `alternateSignal` | modified | N0/N1 names swapped | | **SUSPECT**: sign flipped vs original despite the comment (§6 R6) | 850-868 |

---

## 5. Duplication across Rabi, Ramsey, Echo (+ AWGExpESR, AWGExpESRPulsed)

| piece | Rabi | Ramsey | Echo | ESRPulsed | ESR | differences (drift unless noted) |
|---|---|---|---|---|---|---|
| walk props + setters | 27-92, 151-200 | 17-91, 151-208 | 19-98, 189-243 | 122-160, 270-312 | 53-269, 480-612 | `maxDigitizerSegments` 5000 / 32000 / 32000 / 32000 scaled by `min(1,1.5/detectionDuration)` / none (ESR default `passesPerRun = 1`!). Setter only in Ramsey/Echo/ESRPulsed. `seqAssetIndex` public (Rabi) vs protected. |
| `choosePassesPerRun` | 340 (digitizer, nDet fixed 2) | 356 (digitizer, nDet) | 392 (digitizer + clock) | 707 (digitizer scaled + clock) | none | explicit P clamped to `repeats` only in Echo/ESRPulsed; Echo has a fallback for unknown pg duration. |
| walk prepare block | 295-334 | 303-349 | 347-383 | ~680-702 | - | identical logic, different prints; all call `prepareExperimentCount` a 2nd time. |
| `LoadAWGWalk` / walk branch of LoadAWG | separate method, copied waveform code | branch in LoadAWG | branch in LoadAWG via `blockFor` | branch in LoadAWG | `LoadAWGConcatenated` | Echo's `blockFor` is the right pattern: one per-point block function for both paths. |
| `uploadWalkSequence` | 702 | 474 | 604 | 934 | 1286 | MAX_SEQUENCE_STEPS check: Ramsey/Echo/ESRPulsed yes, **Rabi/ESR no**. Explicit `goto 1`: Rabi/Ramsey/Echo (redundant); ESRPulsed none. `indexSeq` = last step (Rabi/Ramsey/Echo), first step (ESR/ESRPulsed); unused in walk anyway except ESR jump mode. Assign target: `activeChannels(chan)` everywhere **except AWGExpESR (`chan`, lines 1054 and 1336)** -> wrong output at nChannels=1 on MW2. Progress bars only Ramsey/Echo. |
| `newWalkOrderIfAsked` | 765 (re-stamps cache with stored entry key) | 555 (no cache) | 814 (no cache) | 985 (re-stamps with recomputed fp; also gated on `randomizeFrequencyOrder`) | inline in performWalk | intentional differences follow cache presence; otherwise drift. |
| `performWalk` | 786 (inline reshape, inline ratios) | 573 (`walkUnscramble`, `publishRamsey`) | 832 (`walkUnscramble`, `publishEcho`) | 1080 (inline, `updateSignalParam`) | 1380 (inline) | otherwise line-for-line identical: resync, 5 retries, `walkReduce`, progress, tracking per pg.run, retry report. |
| `walkReduceOptions*` | 918 | 717 | 797 | 1181 | 1538 | byte-identical bodies under 3 names. |
| `tryLoadFromCache`/`stampLoaded`/fingerprint/`reportCacheMiss` | 393-567 | - | - | 822-908, 1265 | 964-996, 1345 | ESRPulsed passes `fp,parts` in and checks `parts.cls` to recognise another class's cache; Rabi computes fp inside and hashes the pre-snap request; ESR uses `markWalkLoaded` + `expectedSequenceCount`. |
| `channelPhaseRadians` | 383 | 226 | 262 | inline 763-765 | inline | four identical copies + two inline. Comments say it is kept out of ExperimentAWG "because that file is loaded by every setup" -- harmless to add with default `[0 0]`. |
| `publishRamsey`/`publishEcho` | inline | 692 | 769 | `updateSignalParam` | `updateSignalParam` | identical. |

**Proposed shared API (ExperimentAWG, or an `ExperimentAWGWalk` subclass of it):**

```
properties: useSequenceWalk=true, passesPerRun=[], walkWarmupTriggers=1, resyncEveryPass=true,
            newOrderEveryAverage=true, maxRunSeconds=30, channelPhase=[0 0]
            (digitizer ceiling: one value, ideally read from the Spcm/digitizer and scaled by segment length)
protected:  walkOrder, walkParts, walkOrderFresh, seqAssetIndex, passesPerRunUsed, loadKey

% subclass supplies
[wf, rpt, trg] = walkBlock(obj, chan, i)      % one point's steps; used by classic (AddSequence per point) AND walk
parts          = awgLoadParts(obj)            % struct of everything that decides the upload (+ class name)
buildWaveforms(obj)                            % uploads waveforms, fills walkParts, may snap the swept axis
triggersPerRepeat(obj)                         % 1 (Rabi/ESR) or 1+doubleMeasurement; assert == triggers per block
publishSignal(obj)                             % default: ratio pairs (1,2),(3,4)

% base provides
ensureAwgLoaded(obj)            % called on EVERY prepare: fingerprint -> verify (SLISt:SIZE?) -> load or re-arm;
                                %   also workChannels/amplitude every time (fixes outputs-off, stale-AWG reruns)
P = walkPassesPerRun(obj, nPoints, nDet, repeatUs)   % digitizer + clock caps, clamp to repeats, announce once
walkPreparePg(obj, nPoints)     % pg.repeats + ONE prepareExperimentCount
uploadWalkSequence(obj, order)  % concatenates walkBlock, checks MAX_SEQUENCE_STEPS and trigger counts, assigns
                                %   to activeChannels, Run
newWalkOrderIfAsked(obj)        % re-upload sequence, re-stamp cache
performWalk(obj)                % resync policy, getRawData, walkUnscramble, walkReduce, publishSignal, tracking
opts = walkReduceOptions(obj, spcm)
names = mwChannelNames(obj); phi = channelPhaseRadians(obj)
```

---

## 6. Bugs, inconsistencies, risky behaviour (current code)

**R1 Echo: `fix()` truncates the zero-step repeat count -> some taus play one base step short.** [sure, verified in
MATLAB R2026b] `zs = (tau - base)/base` (590-591) after `tau = ceil(tau/base)*base` (474) often comes out as
`k - 1e-15`; `fix(rpt)` (572 classic, 662 walk) gives `k-1`, so every free-evolution segment of that tau is `base`
short (total evolution short by `2*cycles*base`), while the x axis keeps the intended tau. MATLAB check
(`scratchpad\echofix_check.m`): run-script XY8 list at f = 2820.6 MHz -> 7 of 94 taus truncated (base 0.150 us ->
2.4 us short each); at 2766 MHz 16 of 94; Hahn list `1:60` at 2687 MHz 14 of 60 (1 us short each); constructor default
47 of 300. Inherited from the original (orig:245); affects classic and walk equally. Fix: `round()`. Also some lists give
`zs = 0` (constructor default first tau) -> `rcount 0` steps, which the instrument may reject silently.

**R2 Echo walk gate is built before LoadAWG rounds tau UP.** [likely] `prepare` builds `2*max(tau)*cycles+2hp` (310)
from the requested list, then `LoadAWG` (332) does `tau = ceil(tau/base)*base` (474). The PG gate can be short by up to
`2*cycles*base` for the longest tau (run-script XY8: ~0.9 us), and in walk it is never rewritten, so the end of the
longest tau's pulse train (last pi/2) can fall outside the gate. The walk print (365) uses the post-round tau, so it
reports a gate the PG does not have. Only on the first prepare after a load; classic rewrites per point. Rabi avoids
the equivalent through MW-on `lastDelay` slack; Echo's post-gate events are MW-off.

**R3 Ramsey/Echo walk with `doubleMeasurement = false` scrambles taus.** [sure on mechanism] Each walk block carries two
trigger-gated halves (Ramsey 528-533, Echo 600-601) but a PG repeat then fires one trigger, while the mapping assumes
one block per repeat. Classic is also wrong (consecutive repeats alternate signal/reference waveforms -> mixed
projections), as in the original. T1 fixed its own version (659-676). Fix: assert `doubleMeasurement` in walk, or build
one-trigger blocks.

**R4 Ramsey/Echo/T1 have no `set.tau`.** [sure] A tau-only change does not raise `changeFlag` (no reload, no reset).
Followed by `restart`, Ramsey/Echo reload only on `changeFlag` (297/332), so walk re-uploads a sequence from the OLD
`walkParts` with the NEW length: longer list -> index error; same/shorter -> silently plays old taus under new labels.
Pre-existing (originals lack the setter too); the run script always builds a new object, the GUI does not.

**R5 Ramsey/Echo/T1 never turn the outputs back on unless they reload.** [sure on code path] Only LoadAWG sets
`workChannels`; Rabi does it every prepare (288). With `keepOn=false`, a rerun/restart of the same object plays with
outputs off (ratio ~1, no error). Masked today by `setup7Session` `keepOn = true` (a declared stopgap). Same for "rerun
after another experiment loaded the AWG": Ramsey/Echo/T1 (and Rabi on plain resume) do not verify the AWG still holds
their set. Fix: `ensureAwgLoaded` every prepare (§5).

**R6 T1 `alternateSignal` sign flipped vs the original, contrary to its comment.** [sure] orig:285-290 computed
`signalParam2 - signalParam` = rows(3,4) - rows(1,2); current 862-865 computes `signalParam - signalParam2` = rows(1,2)
- rows(3,4). The comment (858-861) says the orientation was kept so old saved views keep their sign. The new sign
(|0>-|1>, positive) is physically nicer; just do not carry the comment, and note old T1 alternate views have the other sign.
Also the comment at 662-668 ("never reached the pi pulse") is inaccurate: with `goto first` the original alternated
no-pi/pi across repeats. [likely]

**R7 Ramsey classic + `balancedSequence` + `constantTime`: the balanced half is not balanced.** [sure] The dark copy
uses nickname `'MW'` with `tau(end)` (288), which `changeSequence('tau',...)` never touches, while both `'lastDelay'`
events are rewritten -> repeat length varies with tau and the reference dark gap differs from the signal's. Rabi
(nickname shared) and Echo (`'2tau'` shared) do mirror. Walk is unaffected (nothing rewritten). Likely lab edit copied
from Rabi.

**R8 Gate from `tau(end)` in Rabi (243, 254) and Ramsey (275, 288, print 348); comments/prints say max.** [sure] Silent
pulse truncation in walk for an unsorted list whose last element is not the max. Echo/T1 already use `max`. The run
script's lists are ascending, and `ramseyGateTest` relies on "appended long tau" which still works with `max`.

**R9 Rabi cache key = requested tau.** [likely] After a run `obj.tau` holds the snapped list; a GUI restart of the same
object hashes the snapped list -> always misses -> full reload. Cleaner: compute the snap plan (pure arithmetic) first
and key on it.

**R10 Rabi walk without a MAX_SEQUENCE_STEPS check** (702-763). [sure] Low risk (2-3 steps per tau, 16384 limit).

**R11 Ramsey LoadAWG never sets the sample rate** (397-441) [sure]: waveforms are sampled at whatever the previous
experiment left (Rabi/Echo call `ChangeSampleRate`, T1 forces MAX). `halfPiTime` is then rounded to that grid. Pre-existing.

**R12 PG-only knobs raise `changeFlag`** (`passesPerRun`, `maxDigitizerSegments`, `maxRunSeconds`, `walkWarmupTriggers`
is AWG-relevant): in Ramsey/Echo (no cache) that is a full re-upload, and mid-run it triggers the "restart?" dialog. [sure]

**R13 Double digitizer setup per prepare in walk** (Rabi 329, Ramsey 344, Echo 363 after `prepareInternal`'s own call
at Experiment.m:2098). Two `digi.prepareAcquisition` commits + two DAQ offset writes per prepare (and per tracking
prepare). [sure] Cost unmeasured.

**R14 Echo default constructor list (`0.2:1:300`) gives a `zs = 0` first tau** (rcount 0). [sure]

Data mapping on retries is sound: a failed trial writes nothing, the next trial re-arms from block 1 when
`resyncEveryPass` (on by default), `readFromExperiment` errors on a short read, `walkUnscramble` checks the permutation.
Without resync, a failed pass can shift later passes (each class prints a warning).

---

## 7. Speed-review items

- **Rabi `maxDigitizerSegments = 5000` vs 32000 elsewhere** (Rabi 58; Ramsey 39; Echo 56; ESRPulsed 142 scaled by
  `1.5/detectionDuration`). Concrete effect on the run script: fine Rabi (~33 taus, repeats 3000):
  P = floor(5000/68) = 73 -> **42 re-arms/average vs 33 classic arms** (walk is slower on arms; `choosePassesPerRun`
  prints the warning); at 32000: P = 470 -> 7. Coarse Rabi (~100 taus, 300 repeats): 13 -> 2 runs. Recommend one
  shared ceiling owned by the digitizer side (measured by `esrWalkFindCeiling`/`ramseySpeedProbe`), scaled by segment
  length, and a walk-vs-classic comparison at the new ceiling (acceptance != correctness, Ramsey comment 57-63).
- **Ramsey and Echo have no load cache.** Ramsey is the one that matters: 2 x nCh x N waveforms holding the whole
  pulse pair (648 waveforms for the run-script list; `ramseySpeedProbe` estimated ~60 s upload for 167 taus), re-paid
  on every new object/any setter. Echo's set is 1 + 5*nCh waveforms -> cache gain small but free with the shared API.
  Bigger lever for Ramsey: build it like Echo/Rabi (zero-step repeats for tau + residue waveform carrying the second
  pi/2) so the waveform count stops scaling with N (needs a walk-vs-classic check).
- **Echo adjacent zero steps** (`blockFor` 594-595): `[zero x zs, pi, zero x zs]` per cycle puts two zero steps
  back-to-back between pi pulses. Merging gives `[firstHalf, zero zs, pi, (zero 2zs, pi) x (cycles-1), zero zs, lastHalf]`:
  per half 3*cycles+2 -> 2*cycles+3 steps; XY8 block 52 -> 38 (-27%), cycles=1 no change. Cuts walk upload and
  newOrderEveryAverage re-upload time and raises the tau-count ceiling. Do it together with `round()` (R1) and dropping
  zero-count steps (R14).
- **`resyncEveryPass` stop + re-arm before every pg.run.** Cost = `nRuns` arms per average (Run = *OPC? +
  run:immediate + poll; ~0.1-0.6 s measured in different places). With P at the digitizer ceiling nRuns is small
  (2-16 in the run script), so the cost is modest; it is what bounds a miscount to one pass. Option: resync at the
  start of each average and after any failed trial only (the goto wrap leaves the sequencer on block 1 after a clean
  run), saving nRuns-1 arms per average. Keep the current behaviour until a run with resync off agrees with one on.
- **`newOrderEveryAverage` re-upload per average** (Rabi 765, Ramsey 555, Echo 814): one sequence rebuild + assign +
  arm per average, printed. With averages=2 that is one extra upload. Keep (it decorrelates position-in-pass effects);
  cheaper alternatives if it shows up: re-draw every M averages, or pre-load several orders in one sequence and select
  one by jump (ESR's `perBlockGoto` idea), which needs no re-upload.
- **AWGExpT1 has no walk mode** -- correct as is. The AWG is already armed once per average (tau-independent). Per point
  the overhead is pg.changeSequence + digitizer arm + pg.run/read (~0.35 s, from `ramseyStageTimer`'s 0.588 s minus the
  AWG share). Run-script T1: 72 points x ~0.35 s ~ 25 s against ~650 s of photons (ms-long taus) -> ~4%. A T1 "walk"
  would be a pulse-generator sweep (all taus in one PG sequence; AWG unchanged), not an AWG walk; low priority.
- Also: the double `prepareExperimentCount` per prepare (R13), and PG-only setters forcing re-uploads (R12).

---

## 8. Lab-member edits (not from the overhaul)

Signed in these four files: only `% added by rotem 18.4.21` (Rabi 1098-1109, already in the original). Unsigned edits
in lab style (terse, no essay comments) that match `AWGPulsedDynamicalDecoupling.m` -- a lab-only class added in the
same period with no walk code -- line for line (its 106-138, 160, 256-262), so attributed to lab members [likely]:

- Ramsey/Echo: `smallDelay` MW-off pads replacing the 1 us MW-on pads (Ramsey 273/276, Echo 308/311); the
  `balancedSequence` branch (Ramsey 281-294, Echo 316-329); removal of the `GIMeas` branch; `MW = {'MW','MW2'}` at
  two channels (Ramsey 263, Echo 298); assign loops over `activeChannels` in classic perform (Ramsey 768-770, Echo
  720-722); `workChannels = activeChannels` in LoadAWG (Ramsey 400, Echo 468).
- Echo: `cycles` and `halfPiTime` in the gate/`changeSequence`/`maxLastDelay` (`2*tau*cycles + 2*halfPi`, 700, 715,
  717; prepare gate originally `tau(end)` -> the overhaul made it `max` per its comment at 339-345); x axis
  `2*tau*cycles` (385) [unsure who].
- Experiment.m (context): Yarden & Matityahu 1/2026 (prepareInternal FG-output condition, 2033-2034), lion, rotem,
  yachel (time tagger / runsPerPerform).

Everything with long CAPS explanatory comments (walk, cache, channelPhase "level 4.2/4.3", T1 gate modes, NAME fix,
label swap, mwChannelNames, piTime rounding, pause(1) removal, outputs-on in Rabi) is the overhaul.

---

## 9. Validation inventory (what exists, what it showed)

| tool | where | what | result recorded |
|---|---|---|---|
| `walkAudit` + `walkAuditDecompose` (+`testWalkAudit`) | functions | walk/classic contrast scale with Birge-scaled error | Rabi 98% +/- 1.7%, ESR 99% +/- 1.9%, Ramsey 102% +/- 4.1%; Rabi gate-tail tilt +0.0003 +/- 0.0002 at 1.0 us excess |
| `ramseyGateTest` | functions | A classic / B walk / C walk long gate / D classic | 4.05 us excess: 106% +/- 5% |
| `echoGateTest` | functions | same design for Echo | harmless to 240 us excess at the 17% level; error-bar factor 2.63 |
| `t1GateTest`, `testT1Gate` | functions | three-arm leak rate via mwGateMode | offline only; hardware run pending |
| `ramseyWalkDiag` / `testContrastMetric` | functions | contrast vs P | the 0.45 "loss" retracted as a bad statistic |
| `testRamseyWalk`, `testEchoWalk`, `testWalkReduce`, `walkUnscramble` | functions / _diagnostics | offline mapping/reduction graders | pass (per their own headers) |
| `rabiWalkCompare`, `rabiStageTimer`, `rabiTimingProbe` | _diagnostics | Rabi timing and agreement | 88 s walk vs 69 s classic at P=1 (Rabi comment 41-44); 249 s of 265 s was per-tau AddSequence (Rabi 23-25) |
| `ramseySpeedProbe`, `ramseyStageTimer` | functions | upload rate, arm cost, digitizer ceiling, per-tau cost | 0.588 s per tau in classic; digitizer accepted 32000 scans |
| `walkCompareMetrics` (+test) | _diagnostics | noise-aware agreement test | replaced a flat r > 0.9 test |
