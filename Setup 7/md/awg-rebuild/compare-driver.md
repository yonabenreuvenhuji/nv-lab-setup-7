> **Reference notes for the AWG rebuild** (see `../AWG_REBUILD.md`): a method-by-method comparison of the Tektronix driver,
> original (`ac2b08f`) vs current (`cab337c`), written on 2026-11-28 by a review agent. The key
> claims were checked against the code and are summarised in AWG_REBUILD.md; treat the rest as a map
> to verify against the code before acting on it. Line numbers refer to `cab337c`.

# FrequencyGeneratorTektronixAWG: original vs current, for the rebuild

Read-only analysis. Repo `C:\Users\yonab\projects\nv-lab-setup-7`, branch `awg-rebuild` (HEAD `cab337c`).
Nothing in the repo was edited. Line numbers: "orig N" = `ac2b08f:src/Physical/FrequencyGenerator/FrequencyGeneratorTektronixAWG.m`
(834 lines); a bare number = current working tree (2095 lines).

## 0. History in one paragraph

- `ac2b08f` (2025-04-08) original Drive snapshot, 834 lines.
- `47e58b8`, `a06b139`, `3ed0bb2` ("Owner", 2025): base-class / SignalGenerator work. On this branch they were
  overwritten by `ddc1b29`.
- `ddc1b29` (2026-11-25) "Sync setup 7 from the lab Drive and restore the Drive core": brings in the whole
  overhauled driver in one commit (+2090 lines). So **git cannot separate the overhaul from lab edits inside
  the driver**; attribution below is by comment style and signatures.
- `64898a4` (2026-11-26, Yona + Claude) R2026b: `useVisadev` default false -> true (8 lines, comment only otherwise).
- `main`: `3ed0bb2` only **renamed** the driver to `src/Physical/SignalGenerator/FrequencyGeneratorTektronixAWG.m`;
  its content is byte-identical to the original (both blob `338ba06`; the Dummy is also identical, blob `e900bf7`).
  What `3ed0bb2` changed is the **base class**: `FrequencyGenerator` now derives from a new `SignalGenerator`,
  its constructor is `(name, freqLimits, amplLimits, numChannels, keepOn)` and assigns `numChannels`
  unconditionally, `numChannels` became a plain property, and `initialize` no longer calls `ResetStoredData` for
  the Tektronix. The unchanged driver still calls the 3-argument super constructor, so on `main` it most likely
  fails at construction ("Not enough input arguments") - not run, ~85% sure. (Note: `Setup 7/md/AWG_REBUILD.md`
  section 3 says main "changed it in 3ed0bb2"; strictly, it moved it and changed its base class.)

---

## 1. How the ORIGINAL driver worked (ac2b08f)

**Transport.** Legacy `visa('ni', address, 'InputBufferSize', 5e7, 'OutputBufferSize', 5e7)` (orig 74), `fopen`
on demand. `connect()` is called at the top of every `sendCommand` (orig 96). `disconnect` switches both outputs
off then `fclose` (orig 81-87); `delete` also deletes the object.

**Per-command delay.** Every `sendCommand` = `fwrite` -> `commDelay` (5 ms **busy-wait**, `COMM_DELAY`, orig 782-787)
-> `verifyOperationComplete` (unbounded spin on `TransferStatus ~= 'idle'`, orig 776-780).

**Waveform upload** (`LoadWaveform`, orig 423-440): `wlist:waveform:delete ALL`, then for each stored waveform
`WriteWaveformToAWG` (orig 683-712): `delete "k"`, `new "k", N`, `EOIMode off`, header
`wlist:waveform:data "k",#<n><bytes>`, `EOIMode on`, `fwrite(data,'single')`, `*WAI`. Five writes per waveform,
each followed by 5 ms. Waveforms live in MATLAB as `obj.waveforms` (cell of vectors in [-1,1], min 2400 samples),
named "1", "2", ... on the instrument.

**Sequence upload** (`LoadSequence`, orig 442-450): `slist:sequence:delete ALL`, then per sequence
(`WriteSequenceToAWG`, orig 714-753): `delete`, `new "k", steps, 1` (one track), three writes per step
(`tasset1:wav`, `rcount`, `winput off|atrigger`), `goto "k", first` on the last step (so every sequence loops),
`*WAI`. A step that waits for a trigger must have repeat 1.

**Arming.** `assignSequence(k, ch)` = `source<ch>:casset:sequence "k", 1`; `Run` (orig 520-527) =
`deviceReady` (`*OPC?` poll), `pause(0.3)`, `awgcontrol:run:immediate`, `deviceReady`, `pause(0.5)`,
`waitForRunning`. Both status loops time out after `COMM_DELAY*10` = **50 ms**. `waitForRunning`
(orig 755-763) is `while ~query(v,'AWGControl:RSTate?')`: `query` returns a char array, `~'1\n'` is all-false,
so **the loop body never ran - the original never actually waited for the run state** (high confidence).

**Construction** (orig 51-65): connect, read `INST:MODE?`, register PG trigger channels, `Reset`
(`*RST`, timeout 100 s, 16 GS/s, output 1 on, clear stored data), `initialize` (base class queries
frequency/amplitude/output/phase for 2 channels and calls `ResetStoredData`).

**FGEN mode** via the base-class `setValue/queryValue` -> `createCommand` (orig 630-667).

**Error handling.** Only the text path of `sendCommand` has a try/catch: `disconnect; connect; sendError(err)`
(orig 98-104) - `sendError` does not exist on this class hierarchy (see 6.1). Binary writes unguarded.
SCPI execution errors were never read. `setRunMode` had `srtcmpi` typos (always threw). The output-off
command `'AWGC:STOP; OUTP1 OFF'` was rejected by the instrument with -113 (measured by the overhaul).

---

## 2. How the CURRENT driver works

**Transport.** All instrument I/O goes through a private `io*` layer (1762-2023) that branches on
`useVisadev` (default `true` since `64898a4`): `visadev(address)` with `ByteOrder` little-endian, or the legacy
`visa()` object. `connect()` (496-510) = `ioOpen` + raise the read timeout to `NOMINAL_TIMEOUT` = 100 s
(visadev's default is 10 s). `connect()` is still called at the top of every `sendCommand` (539).
`disconnect()` (512-528) switches both outputs off **unless `keepOn`**, then `ioClose`, which for visadev
**deletes the visadev object** (1805-1807). `Experiment.wrapUpInternal` calls `fg.disconnect` at the end of
every run (`src/Experiment/Experiment.m:1941,1951`), and the next run's first command re-creates the session.

**Writes.** `ioWriteText` = `write(v, cmd, 'char')`, no terminator (VISA END terminates; 1836-1844).
Binary block = one `uint8` message `prefix + #<n><bytes> + float32 LE` (1857-1881; legacy path keeps the EOIMode
juggling). After each write: `commandCount++`, `commDelay` (busy-wait `commDelayTime`, default 0.005 s; setup 7
sets 0 in `setup7Session`), `verifyOperationComplete` (no-op on visadev; bounded 5 s on legacy).

**Queries.** `ioQuery` = `char(writeread(v, cmd))` (1883-1934); on an error whose message/identifier contains
"timeout" it flushes the input buffer, drains `SYSTEM:ERROR?` with a 30 s timeout, and throws
`NVLab:awgQueryTimeout` (to stop later replies being shifted by one). `queryRaw(cmd, timeout)` (364-386) is the
public wrapper with temporary timeout. The base-class `queryValue` path still uses `sendCommand` + `readline`
(`readOutput` -> `ioReadLine`, 584-593, 1982-1989), which bypasses that protection.

**Waveform upload** (`LoadWaveform`, 1045-1113): if `skipRedundantDeletes` (default true) first
`awgcontrol:stop:immediate` + `slist:sequence:delete ALL` (so the bulk waveform delete is authoritative), then
`wlist:waveform:delete ALL`; per waveform `new` + one binary-block message (2 writes, 1545); then one `*WAI` and
`deviceReady(LOAD_SETTLE_TIMEOUT = 600 s)` (raises the VISA read timeout to match, 1714-1719); prints a
build/send/settle breakdown (`reportLoad`, 1116-1152); drains the SCPI error queue and warns
(`warnOnInstrumentErrors`, 1655-1674).

**Sequence upload** (`LoadSequence`, 1154-1181): `slist:sequence:delete ALL` (no stop), per sequence `new` + all
step commands joined with `';:'` into compound messages of at most 40 (`sendCommandBatch`, 560-582; 1587-1616).
Optional per-step `goto` targets (`AddSequence` 6th argument / `sequences.goto`); if all zero, the last step goes
to `first` exactly as before. One `*WAI` + `deviceReady(600 s)` + error-queue check.

**Arming / run control.**
- `Run` (1258-1265): `deviceReady` (`*OPC?`), `run:immediate`, `waitForRunning` (1623-1653): poll
  `AWGControl:RSTate?` every ~1 ms until it is not 0 (1 = waiting for trigger counts as armed), up to
  `RUN_TIMEOUT` = 120 s (first arm after a load scales ~0.16 s per step, comment 74-87); on timeout the error
  message includes the drained error queue. Fixed pauses (0.8 s) removed.
- `EnsureRunning` (1267-1297): one `RSTate?`, `Run` only if 0; or `Run` unconditionally if `armWithoutChecking`.
- `jumpToStep` (1330-1356): `source<n>:jump:force <step>` + busy-wait `jumpSettleTime` (default 10 ms) - for
  "jump mode" (default off, called unreliable in `AWGExpESR.m:1065`).
- No `Stop` method: experiments send `awgcontrol:stop:immediate` themselves (17 calls in 9 experiment files).
- **Walk mode** needs very little from the driver: the experiment builds ONE sequence per channel holding every
  sweep point (all `goto` = 0, so the last step loops to the first), `LoadSequence`, `assignSequence` + `Run` once,
  then before every pass `sendCommand('awgcontrol:stop:immediate'); Run` (`resyncEveryPass = true` by default,
  e.g. `AWGExpESR.m:1443-1451`, ~97 ms per pass per the comment there). Experiments replace only the sequence list
  by assigning `obj.AWG.sequences = struct(..., 'goto', {{}})` directly (8 files).

**Load cache.** `loadedFingerprint`/`loadedCache` (207-215) with `isAlreadyLoaded`, `markLoaded`,
`getLoadedCache`, `invalidateLoaded` (388-414). The fingerprint is computed by the experiment (ESR, ESRPulsed,
ESR_gapAom, Rabi + 3 setup-7 class copies). Invalidated by `Reset`, `ResetStoredData`, transport/resource switch.
Callers verify a hit with `queryRaw('SLISt:SIZE?', 10)`.

**Instrumentation/UI.** `commandCount`, `timing` struct accumulated in `Run`/`assignSequence`/`jumpToStep`/
`EnsureRunning`/`deviceReady`/`waitForRunning`, `printInstrumentation`; progress reporter
(`prog`, `progressStyle`, `progressBegin/Step/End`, `humanTime/humanCount`, 650-776).

**Error handling.** Error queue read after loads and on arm timeout; query timeouts flush; `deviceReady`
restores the timeout on error; the `sendCommand` catch path is unchanged from the original (still broken, 6.1).

---

## 3. Method-by-method table

Status vs `ac2b08f`. Verdicts: KEEP / KEEP-SIMPLIFY / DROP / SUSPECT. "No external callers" = proven by
`grep -rIlw <name> src "Setup 7"` (whole word, `.m` files) returning only the driver and its Dummy, unless listed.
**No original method was removed**; every original method still exists.

### 3.1 Construction, factory, base-class contract

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| constructor (private) | unchanged | - | - | KEEP-SIMPLIFY: make `protected` so a dummy can subclass; decide whether `*RST` at construction is wanted (comment 292-293: *RST "slow enough to look like a hang") | 475 |
| `getInstance` (static) | unchanged | - | - | KEEP (called by `FrequencyGenerator.getFG`) | 2063 |
| `RegisterPgChannels` (static) | unchanged | - | - | KEEP, private static (only the constructor; Rigol has its own) | 2054 |
| `dBmToVpp` (static) | unchanged | - | - | KEEP, private static. Only internal use (`setAmplitude`); the 2 Setup-7 hits are comments (`calibAmplitudeDiff.m:50`, `awgFgenLevelProbe.m:19`) | 2090 |
| `createCommand` | modified | output on/off strings now `'OUTP1 ON;:AWGCONTROL:RUN:IMMEDIATE'` / `'AWGCONTROL:STOP:IMMEDIATE;:OUTP1 OFF'` | measured -113 "Undefined header" for `'AWGC:STOP; OUTP1 OFF'` (20 queued errors); bare `;` stays in the AWGC subtree | KEEP; but see 6.5 (enableOutput '1' switches the instrument to FGEN) | 1439 |
| `readOutput` | modified | `fscanf` -> `ioReadLine` (readline) | transport layer | KEEP-SIMPLIFY: route base `queryValue` through the flushed query path (override `queryValue`) | 584 |
| `setTimeOut` | modified | -> `ioSetTimeout` | transport layer | KEEP-SIMPLIFY (only internal: `Reset`). External `.setTimeOut` hits are other objects (`obj.ACsource.setTimeOut` in AWGsensingACfield, ExpACsensing, ExpEcho*; Rigol's own) | 595 |
| `connect` | modified | `ioOpen` + assert 100 s read timeout | visadev default 10 s killed legitimate waits ("INST:MODE? timed out after 10 s") | KEEP-SIMPLIFY: open once, idempotent, no per-command call | 496 |
| `disconnect` | modified | honours `keepOn`; `ioClose` deletes the visadev object | outputs-off command started working after the `;:` fix, so `keepOn` had to be respected | KEEP-SIMPLIFY: outputs off per `keepOn`, **leave the session open** (speed review) | 512 |
| `delete` | modified | guards `isvalid` | - | KEEP (closes the session) | 530 |

### 3.2 Writing and querying

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| `sendCommand` | modified | io layer, `commandCount++`; `precision='single'` path kept for legacy binary; removed the `wq = 0` debug leftover | transport + instrumentation | KEEP-SIMPLIFY + SUSPECT: catch path recursion + nonexistent `sendError` (6.1); drop `precision`, per-command `connect`, `commDelay`, `verifyOperationComplete` | 537 |
| `sendCommandBatch` | new | joins SET commands with `';:'`, chunks of 40 | 573-step sequence: ~44 writes instead of 1912 | KEEP (also used by ESR FGEN setup, calibrations, diagnostics) | 560 |
| `queryRaw` | new | public query with temporary timeout | diagnostics; experiments use it (`INST:MODE?`, `SLISt:SIZE?`, readbacks) | KEEP (15 files) | 364 |
| `commDelay` | modified | tunable `commDelayTime`, skip if 0 | 5 ms x ~2200 commands = ~11 s per 120-pt ESR | DROP (setup7Session sets 0; legacy-era precaution) | 2025 |
| `pollDelay` | new | 1 ms busy-wait between status polls | keep polls from spinning when commDelay = 0 | KEEP-SIMPLIFY (a visadev query is ~2 ms anyway) | 2041 |
| `verifyOperationComplete` | modified | no-op on visadev; bounded 5 s on legacy | `TransferStatus` polling cost 5.8 s/sweep on legacy | DROP (legacy only) | 1738 |
| `deviceReady` | modified | `*OPC?` with real timeout; raises the VISA read timeout to match; accumulates `timing.opcWait` | 50 ms original deadline; 15.7 s measured settle after a 24.6 MB upload | KEEP | 1702 |
| `ioOpen` | new | visadev or legacy | transport switch | KEEP-SIMPLIFY (visadev only) | 1767 |
| `ioIsOpen` | new | | | KEEP-SIMPLIFY | 1794 |
| `ioClose` | new | deletes visadev | | KEEP-SIMPLIFY (only from `delete`) | 1801 |
| `ioDiscard` | new | close+destroy for transport switch | "original hang" when switching | DROP (only `set.useVisadev`/`setResource`) | 1815 |
| `ioWriteText` | new | `write(...,'char')` | | KEEP-SIMPLIFY (consider `writeline`, see 6.12) | 1836 |
| `ioWriteSingles` | new | legacy binary payload | | DROP (legacy only) | 1846 |
| `ioWriteBinaryBlock` | new | one uint8 message on visadev; EOIMode juggling on legacy | visadev has no EOIMode for TCPIP | KEEP (visadev branch only) | 1857 |
| `ioQuery` | new | `writeread` -> char; flush + error drain on timeout | stale reply shifted every later read ("FGEN while playing in AWG mode") | KEEP-SIMPLIFY (see 6.9 on detection) | 1883 |
| `ioFlushInput` | new | flush + drain error queue | | KEEP-SIMPLIFY | 1936 |
| `ioQueryRawNoFlush` | new | plain query for the drain | avoid recursion | KEEP-SIMPLIFY (merge into one private query with a flag) | 1972 |
| `ioReadLine` | new | `readline`/`fscanf` | | KEEP-SIMPLIFY or DROP (if `queryValue` is overridden) | 1982 |
| `ioSetTimeout` | new | forwards to Raw (comment claims 30..1000 validation it does not do) | | DROP (duplicate of `ioSetTimeoutRaw`) | 1991 |
| `ioSetTimeoutRaw` | new | `Timeout`/`timeout` | | KEEP-SIMPLIFY | 1997 |
| `ioGetTimeout` | new | returns NOMINAL when no handle | save/restore must not downgrade the ambient timeout | KEEP-SIMPLIFY | 2008 |

### 3.3 Knobs, transport selection, instrumentation

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| `set.commDelayTime` | new | validation | | DROP | 261 |
| `set.useVisadev` | new | discard handle, reopen, re-send SampleRate/workChannels, invalidate cache | legacy `visa` cost ~11 s + 5.7 s + 5.8 s per 191-pt ESR | DROP (R2026b: `visa()` errors) | 268 |
| `set.armWithoutChecking` | new | | `RSTate?` cost ~1.2 s on legacy visa | DROP (setup7Session: "the check costs ~2 ms with visadev"; only setter call there sets the default `false`) | 305 |
| `set.jumpSettleTime` | new | | jump mode measured wrong frequencies without a settle | DROP with jump mode (only `esrJumpValidate.m`) | 312 |
| `set.skipRedundantDeletes` | new | | | DROP the knob, keep the behaviour (setup7Session sets the default `true`) | 319 |
| `getResource` / `setResource` | new | swap VISA resource at runtime | VXI-11 vs USBTMC vs SOCKET latency | DROP (only `_diagnostics/awgTransportBench.m`; address comes from setupInfo.json) | 326 / 331 |
| `isAlreadyLoaded` / `getLoadedCache` / `markLoaded` / `invalidateLoaded` | new | load cache | 17.8 s upload skipped on an unchanged 191-pt ESR | KEEP (plus driver-side auto-invalidation, 6.3) | 388-414 |
| `resetCommandCount` | new | zero counter + `timing` | measurement | KEEP-SIMPLIFY (`setup7Session`, `runScriptBasicExpAWG`, diagnostics use it) | 416 |
| `printInstrumentation` | new | | | DROP from the driver (only `awgSpeedCheck.m`, `rabiStageTimer.m`; move into those diagnostics if kept) | 432 |
| `progressBegin` / `progressStep` / `progressEnd` | new | progress line with rate/ETA | 668 waveforms printed as 668 integers | KEEP-SIMPLIFY (used by ESR, ESRPulsed, Rabi, Ramsey, Echo, T1, gapAom, 3 setup-7 class copies, `ramseySpeedProbe`); `prog.buildCount` read by `AWGExpRabi.m:1032` | 657 / 673 / 731 |
| `humanTime` / `humanCount` (static) | new | | | KEEP-SIMPLIFY: private (no external callers) or drop with simpler printing | 761 / 769 |
| `reportLoad` | new | build/send/settle block | | KEEP-SIMPLIFY: private one-line summary (no external callers; public by accident) | 1116 |

### 3.4 Building waveforms and sequences (MATLAB side)

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| `AddWaveformByPoints` | modified | progress step instead of `fprintf('%d ')` when a progress session is active | readable output | KEEP-SIMPLIFY + SUSPECT: O(n^2) via `set.waveforms` (8.2) | 781 |
| `AddWaveformByFunction` | unchanged | | | KEEP (190+ calls) | 816 |
| `AddWaveformByDuration` | unchanged | | | DROP: no callers. The only other hits define a *different* method of the same name in `src/Physical/IQ/AgilentAWGclass.m:107` and `src/Physical/MW/AWG/AgilentAWGclass.m` | 853 |
| `AddWaveformByDurationPhaseModulationSpinLock` | unchanged | | | DROP: no callers anywhere | 899 |
| `AddSequence` | modified | 6th arg `GotoTargets`; `MAX_SEQUENCE_STEPS` check; stores `goto` | jump mode blocks; walk passes zeros | KEEP (keep accepting the 6th arg; >0 only matters for jump mode) | 955 |
| `getWaveform` | unchanged | | | DROP: no callers | 1025 |
| `getSequence` | unchanged | ignores `goto` | | DROP: no callers (the `Experiment.m:740` hit is the experiment's own `getSequence`) | 1033 |
| `set.waveforms` | unchanged | | | SUSPECT/KEEP-SIMPLIFY: revalidates every stored waveform on every append (8.2); error message references undefined `t` (6.4) | 1183 |
| `set.sequences` | modified | optional `goto` field, synthesised as zeros if missing **or length-mismatched** | backward compatible structs | KEEP-SIMPLIFY (validate only the new entry; do not silently replace a mismatched `goto`) | 1204 |
| `ResetStoredData` | modified | `invalidateLoaded` + `goto` field | avoid false cache hits | KEEP | 1423 |
| `set.SampleRate` | unchanged | | | KEEP (+ invalidate cache on change, 6.3) | 621 |
| `set.workChannels` | unchanged | | | KEEP (experiments re-apply it every run) | 630 |
| `get.minWaveformDuration` | unchanged | | | KEEP | 644 |
| `setAmplitude` | unchanged | | | KEEP (note: `nargin==1` branch then uses undefined `Power`; no caller uses it) | 603 |
| `ChangeSampleRate` | unchanged | | | KEEP + SUSPECT (unbounded 1 Hz search, 6.10) | 1367 |
| `CheckMinTimeFotReapets` | unchanged | | | DROP: no callers anywhere; needs Symbolic Math Toolbox | 1380 |

### 3.5 Upload to the instrument

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| `LoadWaveform` | modified | stop + delete sequences first (if skipRedundantDeletes), 2 writes per waveform, one `*WAI` + 600 s settle, report, error-queue check | ~240 fewer commands per 120-pt ESR; settle cost was smeared over the sweep | KEEP-SIMPLIFY (+ invalidate cache at start, 6.3) | 1045 |
| `LoadSequence` | modified | batched steps, one `*WAI` + settle, report, error check | 1912 -> ~44 writes for 573 steps | KEEP-SIMPLIFY (+ stop before delete, invalidate at start, 6.6) | 1154 |
| `WriteWaveformToAWG` (private) | modified | optional skip of per-waveform delete; deferred `*WAI`; single-message binblock | | KEEP-SIMPLIFY (no re-validation; no optional flags) | 1510 |
| `WriteSequenceToAWG` (private) | modified | batched; `goto` targets | | KEEP | 1551 |
| `deleteWaveforms` / `deleteSequences` (private) | unchanged | | | KEEP, fold into one `clearLists` (stop + both deletes) | 1500 / 1505 |
| `warnOnInstrumentErrors` (private) | new | drain + warn | SCPI errors are invisible to write() | KEEP | 1655 |
| `describeInstrumentErrors` (private) | new | drain up to 5 entries | | KEEP | 1676 |

### 3.6 Run control

| Method | Status | What changed | Why | Verdict | Line |
|---|---|---|---|---|---|
| `Run` | modified | removed `pause(0.3)` + `pause(0.5)` and the second `*OPC?`; timing | 0.8 s fixed cost per arm | KEEP | 1258 |
| `waitForRunning` (private) | modified | real numeric `RSTate?` check, 120 s timeout, error queue in the message, prints arms > 2 s | original never waited (and 50 ms deadline); first arm ~0.16 s/step | KEEP (treat NaN as not-armed, 6.8) | 1623 |
| `EnsureRunning` | new | one `RSTate?`, `Run` if stopped | classic sweep per-point check | KEEP-SIMPLIFY: drop `armWithoutChecking`, fix stale comment (6.11) | 1267 |
| `assignSequence` | modified | timing only | | KEEP | 1318 |
| `assignWaveform` | unchanged | | | KEEP (`AWGExpRabiCont`, `AWGExpRabiHyperfineCont`, `AWGsensing*DriveCont`, 2 GIA calibrations) | 1358 |
| `jumpToStep` | new | `jump:force` + settle | jump mode: avoid the ~500 ms re-arm after an asset change | DROP if jump mode is retired (default `useSequenceJump = false`; only diagnostics `esrJumpValidate`/`esrJumpUnscramble` turn it on; called from ESR, ESR_gapAom, and the 3 `Setup 7/functions/classes/AWGExpESR_*` copies) - lab decision | 1330 |
| `setRunMode` | modified | `srtcmpi` -> `strcmpi` | always threw before | DROP: no callers (only commented-out `obj.AWGprivate.setRunMode` in `src/Physical/IQ/AWGExpClass.m:54-55`, a different class) | 1299 |
| `Reset` | unchanged | | | KEEP (constructor; `awgArmLengthProbe.m:43`, `awgTwoChannelArmProbe.m:39`) | 1415 |

### 3.7 Properties and constants

| Member | Status | Verdict | Evidence |
|---|---|---|---|
| `MaxNormPowerAllowed`, `workChannels`, `SampleRate`, `minWaveformDuration`, `waveforms` (read), `sequences` (read+write) | orig | KEEP | used by 50+ files |
| `Vpp` | orig | DROP | never set or read in the driver; `.Vpp` hits are Agilent/Rigol classes only |
| `mode` (private) | orig | DROP | write-only (set at 482/484 and in `createCommand`, never read) |
| `address`, `v` (private) | orig | KEEP | |
| `prog`, `progressStyle` | new | KEEP-SIMPLIFY | Rabi reads `prog.buildCount`; 7 setup-7 scripts set `progressStyle` |
| `commDelayTime`, `useVisadev`, `armWithoutChecking`, `jumpSettleTime`, `skipRedundantDeletes` | new | DROP | only `setup7Session.m` (sets defaults / 0), diagnostics (`awgSpeedCheck`, `rabiStageTimer` wraps reads in try, `awgTransportBench`, `esrJumpValidate`) |
| `loadedFingerprint`, `loadedCache` | new | KEEP (SetAccess private) | via the 4 cache methods |
| `commandCount` | new | KEEP | `runScriptBasicExpAWG`, `walkAudit`, diagnostics |
| `timing` | new | DROP or diagnostics-only | `awgSpeedCheck`, `esrWalkValidate` (the `AWGExpESRPulsed.timing` hits are the experiment's own property) |
| `TRIG_DURATION` | orig | KEEP | 80+ uses as `obj.AWG.TRIG_DURATION` in PG sequences |
| `MIN_WAVEFORM_LENGTH`, `MAX_SAMPLE_RATE`, `MAX_SEQUENCE_STEPS`(new), `MAX_VPP` | | KEEP | experiments + `awgFgenLevelProbe` |
| `MIN_SAMPLE_RATE`, `TIME_CONVERT`, `MAX_REAPETS`, `MODE_FG`, `MODE_AWG`, `NEEDED_FIELDS`, `OPTIONAL_FIELDS`, `TYPE` | orig | KEEP (internal) | |
| `TRIG_SOURCE` | orig | DROP | no reference anywhere |
| `RUN_MODE_CONT`, `RUM_MODE_TRIG`, `RUN_MODE_TCON` | orig | DROP with `setRunMode` | |
| `COMM_DELAY`, `VISA_BRAND`, `BUFFER` | orig | DROP | legacy; other hits are Scope/Stage classes' own constants |
| `POLL_DELAY`, `TRANSFER_TIMEOUT`, `NOMINAL_TIMEOUT`, `OPC_TIMEOUT`, `LOAD_SETTLE_TIMEOUT`, `RUN_TIMEOUT`, `RSTATE_STOPPED`, `MAX_BATCH_COMMANDS` | new | KEEP except `TRANSFER_TIMEOUT` (legacy) | the timeouts carry measured values |

---

## 4. Driver API used by other files (must survive the rebuild, or the callers change)

Grep of `\.(member)\b` over `src/` and `Setup 7/` excluding the driver/Dummy, then checked by hand.

**Every AWG experiment, including non-setup-7 ones** (AWGExpSpinLock, AWGExpPiSpinLock*, AWGsensing*,
AWGExpIco*, AWGExpDynamicalBase, AWGEXPDRDOIDS/*, AWGExp2DRabi, AWGExpWeakMeasCorr, AWGPulsedDynamicalDecoupling,
AWGExpNAMECool*, Calibrations/AWG*, GIA calibration/*, digitizer calibration/*):
`AddWaveformByFunction(f, duration, shift[, toRound])` (no caller passes `toReverse`), `AddSequence(wf, rpt, trg)`,
`LoadWaveform`, `LoadSequence`, `ResetStoredData`, `assignSequence(k, ch)`, `Run`, `setAmplitude(P)`,
`MaxNormPowerAllowed`, `workChannels` (set), `SampleRate` (get/set), `minWaveformDuration`, `ChangeSampleRate`,
`TRIG_DURATION`, `MIN_WAVEFORM_LENGTH`, `MAX_SAMPLE_RATE`.
Plus: `assignWaveform` (Cont experiments, GIA), `AddWaveformByPoints(wf, initPadding)` (AWGExpNAMECooling,
AWGExpNAMECooledRabi). Pre-existing bug there: `AWGExpNAMECooling.m:82` sets `obj.AWG.sampleRate` (lower case,
no such property).

**Setup-7 walk/cache experiments** (`AWGExpESR`, `AWGExpESRPulsed`, `AWGExpRabi`, `AWGExpRamsey`, `AWGExpEcho`,
`AWGExpT1`, `AWGExpESR_gapAom`, and the copies `Setup 7/functions/classes/AWGExpESR_darkGap.m`,
`AWGExpESR_shiftedMW.m`, `AWGExpESR_shiftedMW_new.m`, plus `Setup 7/functions/AWGExpMwQuadrature.m`):
all of the above plus `AddSequence(wf, rpt, trg, 0, gotoList)` (5 args), direct
`obj.AWG.sequences = struct('waveforms',{{}},'repeats',{{}},'trigger',{{}},'goto',{{}})` (8 files),
`sendCommand('awgcontrol:stop:immediate' | 'awgcontrol:run:immediate')`, `sendCommandBatch` (FGEN setup),
`queryRaw` (`INST:MODE?`, `SLISt:SIZE?`, `OUTPUT1:STATE?`, `FGEN:CHAN1:FREQ?`, `FGEN:CHAN1:AMPL:POW?`,
`AWGCONTROL:RSTATE?`), `setValue('mode', ...)`, `EnsureRunning`, `jumpToStep` (ESR family only),
`isAlreadyLoaded`, `markLoaded`, `getLoadedCache`, `invalidateLoaded`, `progressBegin/Step/End`, `prog.buildCount`
(Rabi), `MAX_SEQUENCE_STEPS`, `MIN_WAVEFORM_LENGTH`.

**Inherited members used on the AWG object**: `name` (lookup by `contains(name,'TektronixAWG'|'AWGdummy')` in
`ExperimentAWG.m:135`, `setup7Session.m`), `keepOn` (`setup7Session.m` sets true; `Experiment.m` reads it),
`connect` (`Experiment.m:2031`), `disconnect` (`Experiment.m:1951`), `output = false` (`Experiment.m:1949` when
`~keepOn`), `numChannels`, `frequency`/`amplitude` (only when `~keepOn`, `Experiment.m:2132-2146`), `setValue('mode')`.

**Session script** `Setup 7/functions/setup7Session.m`: `useVisadev`, `commDelayTime`, `skipRedundantDeletes`,
`armWithoutChecking`, `keepOn`, `resetCommandCount` (and `getObjByName('TektronixAWG')` with a name fallback).

**Calibrations** (`Setup 7/calibrations/level 4/awgFgenTone.m`, `calibResonator.m`, `scopeProbe.m`,
level 2 `pgDelayAudit.m`): `queryRaw`, `setValue('mode')`, `invalidateLoaded`, `workChannels`, `sendCommand`,
`sendCommandBatch`, `keepOn`, `name`.

**Diagnostics/scripts only** (could be adapted rather than kept in the API): `getResource`, `setResource`,
`printInstrumentation`, `timing`, `jumpSettleTime`, `armWithoutChecking`, `commDelayTime`, `skipRedundantDeletes`,
`useVisadev`, `waveforms`/`sequences` reads, `Reset`, `commandCount`, `resetCommandCount`, `progressStyle`,
`MAX_VPP`.

---

## 5. Lab-member edits (not from the overhaul)

- **In the driver itself: none found.** No signed or dated comments; every change reads as the overhaul (measured
  numbers, "Measured on the AWG70002A" voice) or as `64898a4` (Yona + Claude, R2026b default `useVisadev = true`).
  Caveat: `ddc1b29` imported the Drive copy in one commit, so this is by style, not by history.
- **Base class `src/Physical/FrequencyGenerator/FrequencyGenerator.m`** (diff vs `ac2b08f` is only these two):
  - `set.output` 113-139, "added by Yarden 01/2026": if `numChannels == 2`, act only when `output(1) == 0`, and
    always on **channel 2**.
  - `set.frequency` 169-191, "added by Yarden and matityahu 1/26 ... using only channel 2 of the synthHD": same
    pattern for frequency.
  - Intended for the Windfreak SynthHD, but `numChannels` is 2 for **any** name containing `TektronixAWG` or
    `AWGdummy` (99-105), so it applies to the AWG too. See 6.5.
- **`src/Experiment/Experiment.m:2033-2034`** "edited by Yarde[n] and Matityahu 1/2026": the prepare condition
  that skips `fg.output = true` became `(~contains(name,'TektronixAWG') + ~contains(name,'synthhd-2-SN-NA')) == 2`.
  For the AWG it is still skipped (0 + 1), as in the original; `AWGExpESR.m:721-736` relies on that and re-enables
  outputs through `workChannels` every run.
- `src/Experiment/ExperimentAWG.m:242` "round added for commonfrequency by Yarden 26.8.26" (affects AWG experiments'
  duration rounding, not the driver).

---

## 6. Bugs, inconsistencies and risky behaviour in the CURRENT code

**6.1 `sendCommand` error path is broken (high confidence) and can recurse (~75%).** 541-547: on a write error it
calls `disconnect`, `connect`, `obj.sendError(err)`. `sendError` exists only on `EventSender`
(`src/_BaseClasses/EventSender.m:57`); `FrequencyGenerator < BaseObject` does not inherit it, so the catch throws
"Unrecognized method ... sendError" (the comment at 1659-1661 claiming "FrequencyGenerator supplies sendError" is
wrong). Worse, with `keepOn = false`, `disconnect` (522-524) sends `enableOutput 0` through `setValue` ->
`sendCommand`, which fails again -> `disconnect` -> ... until MATLAB's recursion limit, because `ioIsOpen` for
visadev only checks `isvalid` (1795), which stays true on a dead link. Same pattern existed in the original.
`setup7Session` sets `keepOn = true`, which happens to avoid the recursion. The binary path
(`ioWriteBinaryBlock`) has no handler at all.

**6.2 VISA session is destroyed after every run (certain).** `Experiment.wrapUpInternal` -> `disconnect` ->
`ioClose` -> `delete(obj.v); obj.v = []` (1805-1807). The next run's first `sendCommand` re-creates it via
`connect` (539). Costs one session open per run (not measured here; `awgTransportBench` reports `openTime`) and
re-asserts the timeout. Nothing needs the session closed between runs.

**6.3 Load-cache invalidation gaps (medium confidence, low probability, but the failure is silently wrong data).**
The driver only invalidates in `Reset`/`ResetStoredData`/transport switch. Not on:
- start of `LoadWaveform`/`LoadSequence`, nor on `obj.AWG.sequences = ...`. In walk mode with
  `newOrderEveryAverage`, `uploadWalkSequence` (`AWGExpESR.m:1297-1330`) replaces only the sequences and keeps the
  old fingerprint and old `walkOrder` in the cache until `markWalkLoaded` runs afterwards. If the upload throws
  after the new sequence is on the instrument (e.g. `deviceReady(600 s)` times out, 1173), the next run's
  `SLISt:SIZE?` check passes (count = nChannels) and the run files data under the **old** visit order.
- `set.SampleRate` (621-628): Rabi deliberately leaves `SampleRate` out of its key (`AWGExpRabi.m:406-409`). Safe
  only while every rate change is preceded by `ResetStoredData`; a script setting `awg.SampleRate` alone
  (e.g. diagnostics) would leave a Rabi cache valid at the wrong rate.
- `setValue('mode', ...)` / `INST:MODE` switch: callers invalidate by hand (`AWGExpESR.m:783`, diagnostics); a
  forgotten call gives a hit on an instrument in the wrong mode (ESR and ESRPulsed assert `INST:MODE?` before
  the cache check; Rabi only checks `SLISt:SIZE?`, `AWGExpRabi.m:472`).
- The key is opaque and per caller; nothing namespaces it by experiment class (collision unlikely).
Fix: invalidate at the start of every upload and on any rate/mode change; re-mark only after success.

**6.4 `set.waveforms` error message uses undefined `t` (certain).** 1195 (orig 464, Dummy 355):
`length(t)` -> "Unrecognized function or variable 't'" instead of the intended message. Only reachable by setting
`waveforms` directly with a short vector.

**6.5 Base-class "channel 2" edits act on the AWG (high confidence on the code path, intent unclear).**
`numChannels == 2` for the AWG, so `fg.output = x` (wrap-up when `~keepOn`) only acts if `output(1) == 0`, and only
on channel 2 (`'AWGCONTROL:STOP:IMMEDIATE;:OUTP2 OFF'`), while storing `outputPrivate(1)`. Separately,
`createCommand('enableOutput','1')` calls `setValue('mode','FGEN')` (1464): any `awg.output = true` silently
switches the instrument to FGEN mode and does not invalidate the load cache. Today prepare skips `output = true`
for the AWG, so this is latent. `readOutput` reports output "on" only for `'1;FGEN'` (591), so in AWG mode
`output` always reads 0 - two inconsistent notions of "output on" (`output` vs `workChannels`).

**6.6 `LoadSequence` deletes without stopping (medium).** 1164: `slist:sequence:delete ALL` with no stop. The
overhaul's own note (1073-1077) says referenced assets can survive a bulk delete. All current callers stop first
(LoadWaveform with skipRedundantDeletes, or `uploadWalkSequence`), so latent; with `skipRedundantDeletes = false`
nothing stops. Also `LoadWaveform` deletes the instrument's sequences (1084) without clearing `obj.sequences`, so
MATLAB-side state and instrument state disagree until `LoadSequence` runs.

**6.7 Progress state is shared and can go stale (low, cosmetic).** `prog.active` stays true if a build throws
between `progressBegin` and `progressEnd`; a later non-progress experiment's `AddWaveformByPoints` then steps the
stale session (806-809). `prog.buildCount`/`buildSeconds` survive across experiments and are compared to the
current upload size in `LoadWaveform` (1063) and `reportLoad` (1119).

**6.8 `waitForRunning` treats a garbled reply as armed (low-medium).** 1629-1630: `str2double` of an unexpected
reply is NaN, `NaN == 0` is false, so the loop exits as success. Prefer `state ~= 1 && state ~= 2` -> keep waiting.

**6.9 Timeout detection by message text (medium, verify on R2026b).** 1916-1917 recognises a timeout only if the
message/identifier contains "timeout". `queryValue`'s path (`readOutput` -> `readline`, 1984) bypasses it
entirely; for the R2021a+ interfaces a `readline` timeout may return empty with a warning rather than throw, which
would give NaN without flushing. The error text also tells the user to use `ioSetTimeout`, which is private (1928,
1991).

**6.10 `ChangeSampleRate` can spin for minutes (original code, medium).** 1371-1376 steps down from 16000 MHz in
1 Hz (1e-6 MHz) steps to 8000 MHz: up to 8e9 iterations before "sample rate not found", and `mod` on
non-representable periods (1/16000) can miss exact fits. Bound it (search integer sample counts instead).

**6.11 Stale or contradictory comments (certain).** `EnsureRunning` (1268-1273) says re-assigning on an armed
channel takes effect without a new RUN, contradicted by the measurements at 165-166 and 1334-1336 (assign STOPS
playback). Class help (222) recommends `tic; exp.run; toc`, contradicted at 426-429. `ioSetTimeout` claims
30..1000 validation it does not do (1992-1993). `set.useVisadev`/`setResource` hard-code `100` instead of
`NOMINAL_TIMEOUT` (290, 353). `printInstrumentation` advises an experiment property (`AWGExpESR.armCheckEvery`,
461).

**6.12 SOCKET resources would hang (medium, only if someone switches resource).** `ioWriteText` sends no
terminator (1840), relying on VISA END; a raw `::SOCKET` resource has no END, so the instrument would wait for LF.
`awgTransportBench` offers SOCKET. Use `writeline` (LF is harmless on VXI-11).

**6.13 Global tic/toc: not an issue in the driver.** Every timer is handle-form (`t = tic; toc(t)`); there is no
bare `tic`/`toc` (grep of the file). The lab hit a bare-`tic` problem elsewhere (`calibB1Rabi.m:1361` comment), and
the driver's own help text at 222 suggests the bare form - fix the text.

**6.14 Minor.** `MAX_SEQUENCE_STEPS = 16384` (42): the AWG70000 manual figure is probably 16,383 steps - unsure,
check the programmer manual. `set.sequences` silently replaces a length-mismatched `goto` with zeros (1217-1220).
`range()` (1221, 1239, 1569) pulls in the Statistics and Machine Learning Toolbox (listed as such in
`MATLAB_R2026B_UPGRADE.md`); `max-min` would do. Constructor reads `INST:MODE?` and then `*RST`s, so the stored
`mode` is stale immediately (unused anyway).

---

## 7. R2023b-specific or legacy-`visa`-only code that can go on R2026b

On R2026b `visa()` and its `fopen/fwrite/fscanf/query` throw (`64898a4`), so everything gated on
`~useVisadev` is dead:
- `useVisadev` property + `set.useVisadev` (128-158, 268-303); `ioDiscard` (1815-1834).
- Legacy branches of `ioOpen` (1783-1791), `ioIsOpen` (1796-1798), `ioClose` (1809-1811), `ioWriteText` (1842),
  `ioWriteBinaryBlock` (1873-1880, EOIMode juggling), `ioQuery` (1913), `ioFlushInput` (1945), `ioQueryRawNoFlush`
  (1978), `ioReadLine` (1987), `ioSetTimeoutRaw`/`ioGetTimeout` lower-case `timeout` (2004, 2021).
- `ioWriteSingles` (1846-1855) and `sendCommand(..., 'single')` (548-553).
- `verifyOperationComplete` (1738-1760) and `TRANSFER_TIMEOUT`.
- `VISA_BRAND`, `BUFFER`, `COMM_DELAY`.
- Knobs whose rationale was the legacy interface's per-call overhead: `commDelayTime`/`commDelay` (5 ms busy-wait),
  `armWithoutChecking` (1.2 s `RSTate?` on legacy vs ~2 ms on visadev).
- `getResource`/`setResource` (diagnostic transport experiments).
- Comments that narrate R2023b/legacy costs (128-158, 1743-1748, 1860-1864).
- Not version-specific but removable dependencies: `CheckMinTimeFotReapets` (Symbolic Math), `range()`
  (Statistics).

---

## 8. What a lean rebuilt driver should contain

Target: one visadev session, four private I/O primitives, the original building API unchanged, the overhaul's
measured fixes kept, ~500-600 lines.

**A. Construction** - `getInstance` (static), constructor (`protected`), `RegisterPgChannels`, `dBmToVpp`
(private static). Constants as in 3.7 KEEP rows.

**B. Session and I/O** - `connect` (open visadev once; `Timeout = NOMINAL_TIMEOUT`; idempotent), `disconnect`
(outputs off unless `keepOn`; **keep the session open**), `delete` (close). Private: `write(cmd)` (writeline,
counted), `writeBinaryBlock(prefix, single data)`, `query(cmd)` (flush + error drain on timeout, also used by an
overridden `queryValue`), `drainErrors()`. Public: `sendCommand(cmd)`, `sendCommandBatch(cmds)`,
`queryRaw(cmd, timeout)`. No per-command `connect`, no `commDelay`, no `verifyOperationComplete`; reconnect once on
an I/O error, then throw a plain `error` (fixes 6.1).

**C. Base-class contract** - `createCommand` (fix 6.5: `enableOutput` should not switch modes as a side effect, or
at least invalidate the cache), `readOutput`/`queryValue`, `setTimeOut`. Decide with the lab whether the base-class
channel-2 edits (section 5) should apply to the AWG at all (e.g. key on Windfreak class, not `numChannels == 2`).

**D. MATLAB-side building** - `AddWaveformByPoints`, `AddWaveformByFunction`, `AddSequence` (accept the 6th
`GotoTargets` argument), `ResetStoredData`, `clearSequences()` (new; replaces the 8 direct
`obj.AWG.sequences = struct(...)` assignments), `setAmplitude`, `ChangeSampleRate` (bounded), `set.SampleRate`
(invalidate on change), `set.workChannels`, `minWaveformDuration`, `MaxNormPowerAllowed`.

**E. Upload** - `LoadWaveform`, `LoadSequence`: invalidate cache first; one private `clearLists` (stop + delete
sequences + delete waveforms); waveforms as `new` + one binary block; sequence steps as `;:`-batched compound
messages; one `*WAI` + `deviceReady(LOAD_SETTLE_TIMEOUT)`; `warnOnInstrumentErrors`; one summary line.

**F. Run control** - `assignSequence`, `assignWaveform`, `Run` (`*OPC?`, `run:immediate`, poll `RSTate?` up to
`RUN_TIMEOUT`, error queue in the message), new `Stop()` (replaces the 17 raw `awgcontrol:stop:immediate`
sends), `runState()` (`RSTate?`), new `sequencerStep(ch)` (see 8.3), `EnsureRunning` (one query, `Run` if
stopped). Optional, only if jump mode is kept: `jumpToStep` with a settle time.

**G. Load cache** - `isAlreadyLoaded`, `markLoaded`, `getLoadedCache`, `invalidateLoaded`, plus automatic
invalidation (6.3).

**H. Reporting** - `commandCount`, `resetCommandCount`, `progressBegin/Step/End` with a much smaller state struct
(keep `prog.buildCount` or change `AWGExpRabi.m:1032`), `progressStyle`. Move `timing`/`printInstrumentation`
into the diagnostics that use them, or keep a minimal `timing` if `awgSpeedCheck`/`esrWalkValidate` stay.

**Drop**: everything in section 7, `AddWaveformByDuration`, `AddWaveformByDurationPhaseModulationSpinLock`,
`getWaveform`, `getSequence`, `CheckMinTimeFotReapets`, `setRunMode` + `RUN_MODE_*`, `Vpp`, `mode`,
`TRIG_SOURCE`, `skipRedundantDeletes` (keep behaviour), `jumpSettleTime`/`jumpToStep` if jump mode goes.

### 8.1 Speed review: keep the VISA session open
Verified: the session is deleted at every wrap-up and recreated at the next run (6.2). Make `disconnect` leave it
open, open it in the constructor, and drop the `connect()` call from the write hot path (539). `delete` (e.g. when
`main` is re-run) closes it. Optional: one automatic reopen-and-retry on an I/O error.

### 8.2 Speed review: O(n^2) waveform validation
Verified. `AddWaveformByPoints` copies the cell and reassigns `obj.waveforms = s` (801-803), which runs
`set.waveforms` (1183-1202) over **every** stored waveform: `isnumeric`, `length`, and `max(abs(WF))` (allocates a
temporary the size of each waveform). n appends cost O(n^2 * L) sample reads: a 668-waveform Ramsey build is
~223k waveform scans. The new waveform was already checked at 795-800, and `LoadWaveform` (1089) and
`WriteWaveformToAWG` (1525-1530) check each one twice more at upload. Fix: validate only the appended element in
`AddWaveformByPoints`, store with `obj.waveforms{end+1} = w` under `SetAccess = private` (no external code writes
`waveforms`; only `awgSpeedCheck.m:49-52` and `ramseySpeedProbe.m:178-218` read it), and drop the upload re-checks.
`set.sequences` has the same O(n^2) shape over sequences (cheap per entry, but classic ESR has 2 x N sequences);
validate only the new entry.

### 8.3 Speed review: cheap sequencer-position query
**Nothing in `src/` or `Setup 7/` queries the sequencer position.** Grep for `SCSTep`, `SCST`, `STEP?`,
`SEQuence:CURRent`, "current step" finds nothing; the only state query used is `AWGControl:RSTate?` (0/1/2 run
state) in `waitForRunning`, `EnsureRunning` and the diagnostics' `queryRaw('AWGCONTROL:RSTATE?')`.
Proposal: add `sequencerStep(ch)` = `query('SOURce<ch>:SCSTep?')`. I believe the AWG70000 programmer manual has
`[SOURce[n]]:SCSTep?` ("returns the current step of the sequence"), **not verified** - check first with
`awg.queryRaw('SOURce1:SCSTep?', 5)` followed by `awg.queryRaw('SYSTem:ERRor?', 5)` (short timeout: an unknown
query otherwise hangs for the 100 s ambient timeout). Then replace the unconditional `Stop + Run` before every walk
pass (`resyncEveryPass`, ~97 ms per pass per `AWGExpESR.m:1443-1446`) with: `RSTate? == 1` and `SCSTep? == 1` ->
pass starts on block 1, no re-arm; otherwise `Stop + Run`. Two ~2 ms queries instead of ~97 ms, and it still
detects a trigger miscount. Keep the warm-up blocks until this is validated against `resyncEveryPass` on the
instrument (e.g. with `esrWalkValidate`).

### 8.4 Other findings worth folding in
- Replace raw stop/run strings in experiments with `Stop()`/`Run()`.
- Treat a NaN run state as not armed (6.8); bound `ChangeSampleRate` (6.10); `writeline` for text (6.12).
- Two-channel walk uses two single-track sequences (`slist:seq:new "k", steps, 1`, assigned per channel).
  `awgTwoChannelArmProbe.m` tested one two-track sequence as the alternative; no recorded verdict in the file -
  open question for the lab.
- The offline tests `testBinblockEquivalence.m` and `testSequenceBatching.m` re-implement the byte/command streams
  instead of exercising the driver; a capturing fake transport (section 9) would test the real code.

---

## 9. The Dummy (`FrequencyGeneratorTektronixAWGDummy.m`, unchanged since ac2b08f)

It is a copy of the **original** driver's MATLAB-side code with no-op I/O. Against the current API it is missing
(each item is used by walk-capable experiments or `setup7Session`):
- Methods: `progressBegin/Step/End`, `isAlreadyLoaded`, `getLoadedCache`, `markLoaded`, `invalidateLoaded`,
  `queryRaw`, `sendCommandBatch`, `EnsureRunning`, `jumpToStep`, `resetCommandCount`.
- `AddSequence` takes at most 4 user arguments, but walk mode calls it with 5 (`..., 0, gotoList`) -> "Too many
  input arguments" (e.g. `AWGExpRabi.m:752`, `AWGExpRamsey.m:540`, `AWGExpEcho.m:670`, `AWGExpESR.m:1328`).
- `set.sequences` drops the `goto` field; `ResetStoredData` does not create it.
- Properties/constants: `prog`, `progressStyle`, `commandCount`, `timing`, `MAX_SEQUENCE_STEPS`, and the setup7
  knobs (`useVisadev`, `commDelayTime`, `skipRedundantDeletes`, `armWithoutChecking`).
- `queryRaw` answers the experiments need: `INST:MODE?` -> `AWG` (ESR `ensureInstrumentMode`, `AWGExpESR.m:777`),
  `SLISt:SIZE?` -> number of stored sequences (cache-hit check), `AWGCONTROL:RSTATE?` -> `1`, `SYSTem:ERRor?` ->
  `0,"No error"`, FGEN readbacks for the FGEN path.
- Name: `mainOffline.m:54-55` names it `AWGdummy`, which `ExperimentAWG` accepts, but `setup7Session` only looks
  for `TektronixAWG` and errors offline.
- Small original bugs: `lenght` typo (Dummy 300), undefined `t` (Dummy 355); `readOutput` returns 0 so
  `queryValue` gives NaN (harmless).

**What offline walk-mode testing needs.** Best: make the rebuilt driver's constructor `protected` and write the
dummy as a **subclass that overrides only the four private I/O primitives** with an in-memory SCPI model, so the
dummy can never drift from the API again (it drifted completely this time). The model should:
1. record every write (for golden-stream tests replacing `testSequenceBatching`/`testBinblockEquivalence`);
2. keep waveform and sequence lists as uploaded (`wlist:waveform:new/data`, `slist:seq:new`, `step:tasset1:wav`,
   `rcount`, `winput`, `goto`), and validate them: lengths >= 2400, step count <= MAX_SEQUENCE_STEPS, referenced
   waveforms exist, trigger steps have repeat 1;
3. model run state and sequencer position: `run:immediate` -> RSTate 1 at step 1; each simulated trigger advances
   through the walk blocks; `stop:immediate` -> 0; answer `RSTate?`, `SCSTep?`, `SLISt:SIZE?`, `INST:MODE?`,
   `*OPC?`, `SYSTem:ERRor?`;
4. expose "which block/waveform played on trigger k", so a dummy detector (SpcmDummy / the dummy pulse generator,
   which `mainOffline` already selects) can return data that depends on the played frequency (e.g. a Lorentzian
   dip). That is what tests the walk-order bookkeeping (`walkOrder` -> frequency filing, warm-up block dropping,
   `newOrderEveryAverage`) end to end, which is where a silent mistake would hide.
The detector side must return `readsPerRun` values per walk pass (`AWGExpESR.m:1455-1458`); that is SpcmDummy's
job, not the AWG's (its `prepareExperimentCount` signature was fixed in `64898a4`).

---

## Appendix: proof greps (run from the repo root, `.m` files, excluding the driver and its Dummy)

- No callers: `CheckMinTimeFotReapets`, `AddWaveformByDurationPhaseModulationSpinLock`, `getWaveform`,
  `humanTime`, `humanCount`, `reportLoad`, `TRIG_SOURCE`, `RUN_MODE_CONT`, `RUM_MODE_TRIG`, `RUN_MODE_TCON`,
  `MODE_FG`, `MODE_AWG`, `MIN_SAMPLE_RATE` (`grep -rIlw <name> src "Setup 7"` -> nothing).
- Hits that are other classes' own members: `AddWaveformByDuration` (AgilentAWGclass x2), `getSequence`
  (`Experiment.m:740`), `setTimeOut` (ACsource objects, Rigol), `setRunMode` (commented, `AWGprivate` in
  `AWGExpClass.m`), `.Vpp` (Agilent), `COMM_DELAY`/`VISA_BRAND`/`BUFFER` (Scope/Stage), `.timing` in
  `AWGExpESRPulsed`/`esrPulsedVsCwCompare` (experiment's own).
- Diagnostics-only: `getResource`/`setResource` (`awgTransportBench.m`), `printInstrumentation`
  (`awgSpeedCheck.m`, `rabiStageTimer.m`), `jumpSettleTime` (`esrJumpValidate.m`), `armWithoutChecking`
  (`setup7Session.m`, sets the default).
- `dBmToVpp`, `MAX_VPP` outside the driver: comments plus one read of `awg.MAX_VPP` in `awgFgenLevelProbe.m:45-47`.
