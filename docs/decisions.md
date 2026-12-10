# Decisions

Every design or method choice that someone might later question: what forced it, what was chosen, what it costs. A
decision is written when it is made, changed or reversed, and the code, the analysis and the other files cite it by its
id.

Ids are stable anchors: **never renumber**. A reversed decision keeps its id, with its status changed and a pointer to
the one that replaced it.

Each entry:

```
<a id="A<n>"></a>
### A<n> <a short name> · <proposed | accepted | superseded by A<m>>
**Context.** What forced a choice, and the options.
**Decision.** What was chosen, by whom, and when.
**Consequences.** What it makes easy, what it makes hard, and what would make us revisit it.
```

---

<!-- The first decisions go below. -->

<a id="A1"></a>
### A1 Adopt upstream's DAQ_father_class design · accepted
**Context.** The repo was forked from upstream's old `main`; setup 7's Drive code then brought back the older core
(`FrequencyGenerator`, no `SignalGenerator`). Upstream's real line, `DAQ_father_class`, has a year of fixes on top.
**Decision.** Setup 7 moves fully onto `DAQ_father_class` (`SignalGenerator`, the `Daq` parent class,
`buildSequence`), keeping setup 7's own work on top. Yona, 1 Dec 2026. The record of it is `Setup 7/md/DAQ_MERGE_LOG.md`.
**Consequences.** Upstream fixes arrive by plain merges, three-way against `ac2b08f`. Other setups' code is kept working
where that is cheap. Revisit if upstream's line stops moving or diverges from setup 7's needs.

<a id="A2"></a>
### A2 `main` is the lab PC's branch · accepted
**Context.** After the lab run on 1 Dec 2026, `daq-father-merge` was fast-forwarded into `setup-7` and `main`.
**Decision.** The lab PC runs `main`; larger work goes on its own branch first. Yona, 1 Dec 2026. The tag
`setup-7-before-daq-merge` (local only) marks setup 7 before the merge.
**Consequences.** Anything on `main` is what the lab runs, so larger work goes on its own branch before it lands there.

<a id="A3"></a>
### A3 The AWG overhaul is kept exactly · accepted
**Context.** The driver rebuild and walk engine (28–29 Nov 2026) were validated on the hardware; Yona called them "the
basis of how setup 7 works now" and asked for this to be confirmed before nearby work.
**Decision.** Its behaviour does not change. Only the glue around it does, and each such change is proven with the
golden bench and a before/after capture. Yona, 1 Dec 2026.
**Consequences.** Every change on its path costs a bench run. A deliberate change of behaviour needs Yona's explicit OK
and an entry in `awgIntendedChanges.m`.

<a id="A4"></a>
### A4 The working record lives in the repo · accepted
**Context.** Session transcripts and Claude's memory are files in `~/.claude` on one PC, and a session belongs to one
Claude account. When the first account ran out of tokens (30 Nov 2026), the work was carried over by a hand-written
`HANDOFF.md`.
**Decision.** Adopt the start-project record (`CLAUDE.md`, `TODO.md`, `docs/`, `notes/`, `reports/`, the two checkers),
committed with the code, so any Claude account on any machine starts from the same files. The standing preferences
that were in this PC's Claude memory move into `CLAUDE.md` §1. Yona, 2 Dec 2026.
**Consequences.** Every session ends with a report. Session transcripts themselves are not shared; the reports replace
them. Revisit if Claude gets shared sessions across accounts.

<a id="A5"></a>
### A5 The existing technical logs stay in `Setup 7/md` · accepted
**Context.** `Setup 7/md/` holds ~2000 lines of logs with their own numbering, cited from commits and from each other.
**Decision.** Leave them where they are, listed in `CLAUDE.md` §7; new topics go to `notes/`. Yona, 2 Dec 2026.
**Consequences.** Two places for the trail; the checkers do not scan `Setup 7/md`. Revisit if a log is rewritten anyway.

<a id="A6"></a>
### A6 Git and shared code: act and tell; `upstream` needs a yes · accepted
**Context.** Claude asked before changing shared `src/` code or touching `upstream`; that slowed small work for no gain,
since this repo is a fork that will not go back upstream.
**Decision.** Any git command on this repo and `origin` runs freely, commit and push included ("to your heart's
desire"). Shared `src/` code may be changed without asking, but Yona is told, and each change is noted in
`notes/upstream.md`. Anything touching `upstream` needs his OK. Yona, 2 Dec 2026.
**Consequences.** A later upstream merge has a list of what setup 7 changed. Yona reviews from the history rather than
before each commit; this replaces his earlier "Claude does not commit" rule.

<a id="A7"></a>
### A7 Claude runs on the lab PC too · accepted
**Context.** Work so far ran on Yona's personal PC, which has no instruments, so every lab result came second hand.
**Decision.** Sessions may run on the lab PC, where Claude can run the setup and see it work. On the personal PC only
this repo is touched; on the lab PC anything but the Google Drive folder, which people still run code from. Yona,
2 Dec 2026.
**Consequences.** The record must work on both machines (it does: it is in the repo). A session checks which machine
it is on first.

<a id="A8"></a>
### A8 The QRF241 drives the green AOM directly · superseded by A9
**Context.** The AOM (MQ180-A0,25-VIS, 4 W max) was driven QRF → 20 dB attenuator → ZHL-03-5WF+: nominally ~8 W at the
AOM with the QRF at 23.7 dBm, and no way to tell the AOM's peak from the amplifier saturating
([`notes/laser.md` §L5](../notes/laser.md#L5)). The QRF241 has its own 2 W amplifier per channel.
**Decision.** The attenuator and the external amplifier are removed; the QRF's output goes straight to the AOM. The
user, 2 Dec 2026.
**Consequences.** The QRF's display is the AOM's power, less the cable, and its `LIMIT` protects the AOM. The unit
caps `LIMIT` at 29.7 dBm (0.93 W), below the manual's +33 dBm; whether that reaches the AOM's peak is to be seen
([`notes/laser.md` §L9](../notes/laser.md#L9)). The slider's scale against the light changes with the QRF power.

<a id="A9"></a>
### A9 The green AOM back on the old RF chain, as a stopgap · accepted
**Context.** Driven directly (§A8), the QRF241 tops out at 29.7 dBm (0.93 W) and the AOM gave about a third of the
light it gave through the old chain ([`notes/laser.md` §L10](../notes/laser.md#L10)). The low efficiency points at the
optics: a 0.10 mm focus at ~725 W/mm² against a 100 W/mm² limit ([`notes/laser.md` §L14](../notes/laser.md#L14)).
**Decision.** The wiring returns to QRF → 20 dB attenuator → ZHL-03-5WF+ → AOM, with the QRF at its earlier setting,
until the optics are redone. The terminator on the DAQ line's splitter stays off (no measured difference). The user,
2 Dec 2026, knowing it is not a good state to leave.
**Consequences.** The setup runs as it did, with the old calibration valid. It keeps the known risks: nominally ~8 W of
RF at a 4 W AOM (not measured) and the over-tight focus. Revisit with T021 (optics) and T022 (RF set to the AOM's
measured peak, with `LIMIT` protecting it) ([`notes/laser.md` §L17](../notes/laser.md#L17)).

<a id="A10"></a>
### A10 How the DC sensitivity is measured: a phase sweep at fixed τ · accepted
**Context.** The Ramsey sensitivity of [`docs/requirements.md` §R7](requirements.md#R7) needs dS/dB at a fixed τ and
the noise there ([`notes/sensitivity.md` §S1](../notes/sensitivity.md#S1)). The slope can come from stepping a field,
the MW detuning, or the AWG phase of the second π/2; the class could subclass `AWGExpRamsey` or copy it; η can be
quoted against τ (the thesis) or against the time actually spent.
**Decision.** Yona, 2 Dec 2026 ("do your design"): sweep the **AWG phase** of the second π/2 (the MW frequency, and so
the resonator's response, stays fixed), with dS/dB = 2πγ·τ_eff·dS/dθ and τ_eff = τ + 4·halfPiTime/π; a **standalone
class** `AWGExpRamseyPhase` with its own `NAME` (a subclass would inherit 'AWG Ramsey': its runs would save and reopen
as Ramsey runs, and constructing one would delete a live Ramsey); **η against the full repeat**, with the wall-clock
and the thesis's τ-based figures beside it.
**Consequences.** The slope needs no field calibration, but it is not a measured field response: a Helmholtz step is
the positive control once the coils are calibrated. The class duplicates Ramsey's pulse sequence (≈ 40 lines), so a
change to Ramsey's timing must be copied by hand; a test checks the two still match.

<a id="A11"></a>
### A11 η from θ0 per average of a phase sweep, not from a parked run · accepted
**Context.** A10's method took the slope from a sweep and the noise from a run parked at the two steepest phases.
Yona does not trust runs of a few points: they cannot show whether the fringe still holds. A sweep fitted average by
average gives one reading of the line per average from every phase ([`notes/sensitivity.md` §S5](../notes/sensitivity.md#S5)).
**Decision.** Yona, 3 Dec 2026 ("Yes, build it"): η comes from the spread of θ0 fitted per average of a sweep;
the run script no longer parks. `ramseySensitivity` keeps the parked analysis for old saves.
**Consequences.** For white noise in the light η is √2 worse than parking; for a wander of the line, today's
limit, it is the same. Every average checks the fringe and separates the line (θ0) from the light (m, A). One
reading per sweep average: 12 phases × 1000 repeats keep it near the parked run's ~2.3 s. Built offline
([`notes/sensitivity.md` §S6](../notes/sensitivity.md#S6)); the lab run is T028.

<a id="A12"></a>
### A12 The positive control is a step of the MW frequency, not of the coils · accepted
**Context.** The Ramsey sensitivity has no positive control, and the sign of dB is not known, so the start transient
and the drift of [`notes/sensitivity.md` §S7](../notes/sensitivity.md#S7) cannot yet be read as the line rising or
falling. The proposal was a known coil step.
**Decision.** Yona, 6 Dec 2026: a detuning step instead, since the coil calibration rests on fitted NV line positions
while the AWG frequency is exact. A coil step may follow, to compare. Cell 4 of `runScriptRamseySensitivity`: f0,
f0 + 200 kHz, f0, f0 − 200 kHz, f0.
**Consequences.** It checks the phase-to-frequency conversion (360·τ_eff per MHz) and fixes the sign of the line's
motion; the field follows through γ, a constant, so the coils are not tested. It cannot tell a field from D: both
move this ms = −1 line, so that still needs the ms = +1 line (T026).

<a id="A13"></a>
### A13 Field and D are not separated by the ms = +1 line · accepted
**Context.** The Ramsey line falls during every run ([`notes/sensitivity.md` §S9](../notes/sensitivity.md#S9)). That
fits warming through D, but a growing field would move this ms = −1 line the same way. The ms = +1 line (~2976 MHz)
moves the other way for a field and the same way for D, so T026 proposed it.
**Decision.** Yona, 7 Dec 2026: not done. The line is ~210 MHz from the resonator, which is not worth exploring.
**Consequences.** The DC limit stays "the line wandering against the MW". Its sign fits warming, but that is not
proven. A12's "still needs the ms = +1 line" is superseded. The coil step stays optional, only to compare (A12).

<a id="A14"></a>
### A14 Under a pulse train the echo fit gives the collapse its own width · accepted (reversible)
**Context.** `echoFitRobust` drew the collapse at t = 0 and the ¹³C revivals with one Gaussian width. On the 7 Dec
XY8-8 runs the collapse is wider than the revivals (36 against 21 µs of evolution). One width gave revivals too wide
and too low, and T2 and p followed them ([`notes/decoupling.md` §D4](../notes/decoupling.md#D4)).
**Decision.** Claude, 7 Dec 2026, on Yona's report that the revivals needed to be "thinner and taller":
- A new searched parameter `wcFrac` (the collapse width / Trev), free when `cycles` > 1 (`collapseWidth` = 'auto',
  the default; also 'free' or 'tied').
- The comb's acceptance threshold rises to 14.16 for the third parameter.
- At the found period, the grid also tries p in {0.75, 1, 1.5, 2, 3}, so no start for p is needed.
**Consequences.**
- Hahn fits are unchanged (`testEchoFit` t1–t12 identical).
- XY8 on 7 Dec: T2 486 ± 52 µs, p 1.06, against 257 µs and p 0.74 with one width and p started at 1.
- The experiment window's parameter dialog gains a `wcFrac` row for XY8 fits. It has not been seen in the window yet.

<a id="A15"></a>
### A15 A virtual AC field by per-pulse carrier phases · accepted (reversible)
**Context.** Setup 7's coils cannot make an AC field: three E3632A DC supplies with no waveform mode
([`notes/sensitivity.md` §S12](../notes/sensitivity.md#S12)). An echo AC sensitivity (T032) needs a known AC signal.
**Decision.** Yona, 7 Dec 2026 ("Yes, build it"): emulate the field by shifting each pulse's carrier phase by the
phase the field would have given the spins ([`notes/sensitivity.md` §S13](../notes/sensitivity.md#S13)).
- A new class, `AWGExpEchoVirtualAC`, on the engine: a copy of `AWGExpEcho`'s physics at one τ, not a subclass
  (a subclass cannot have its own `NAME`; [`notes/sensitivity.md` §S14](../notes/sensitivity.md#S14)). It sweeps
  the virtual amplitude.
- `AWGExpEcho`, the engine and the driver are not changed.
- `ramseySensitivity` gains an optional `radPerUT`, so the same per-average analysis gives an AC η.
**Consequences.**
- No hardware, and a calibration known exactly.
- It tests the sequence and the readout, not the coupling of a real field to the diamond.
- One upload per amplitude point (a few π waveforms each); the load cache makes re-runs free.

<a id="A16"></a>
### A16 Setup 7's code is laid out by what each file is for · accepted
**Context.** `Setup 7/functions/` (51 files) and `experiments/_diagnostics/` (16) were flat and did not separate what
they claimed: diagnostics, classes and graders in the library, a library and dated-run analyses among the diagnostics
([`notes/code-layout.md` §C1](../notes/code-layout.md#C1)).
**Decision.** Yona, 10 Dec 2026 ("Yes, as proposed"): the layout of C1. `functions/` keeps `setup7AddPath`,
`setup7Paths` and `setup7Session` at its top and the rest by area (`session/ fits/ signal/ esr/ sensitivity/`);
`diagnostics/` (by what is probed) and `analysis/` (by notes topic) sit beside `experiments/`; code one calibration
uses lives in that level's folder; graders go to `tests/<area>/`. A new file goes where what it is for says.
- `setup7AddPath` finds the subfolders itself (`tests/awg/` stays off); `setup7Session`, `awgTestSetup` and the
  level-3 tests call it.
**Consequences.**
- MATLAB finds every file as before; no code's behaviour changes. The bench and graders are the check (C2).
- A session started without `setup7Session` needs `setup7AddPath` for the fitters, as before.
- Old path citations in reports and in `Setup 7/md/`'s historical logs stay as written; C1's tree maps them.
