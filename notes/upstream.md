# Setup 7's changes to shared code

Every change setup 7 makes to code it shares with the lab's repo (`upstream`, BarGillNVLab/NV_LAB): mostly `src/`.
A later merge from `upstream` starts here, so it knows which conflicts are ours and why. One entry per change, newest
last, with the commit, the files, and what other setups would notice. Ids are `U1`, `U2`, … (`notes/README.md`).

---

<a id="U1"></a>
## U1 Baseline, up to `3668059` (2026-12-02)
Everything setup 7 changed in shared code before this file existed is listed file by file in
`Setup 7/md/DAQ_MERGE_LOG.md`, sections 3 ("Ours", "Both, combined by hand") and 7 (the port onto `SignalGenerator`).
New entries go below.

<a id="U2"></a>
## U2 AOM units passed in the right slot (2026-12-02)
`src/Physical/Laser/Aom/AomNiDaqControlled.m`, `AomDoubleNiDaqControlled.m`: the constructors passed `NiDaq.UNITS` as
`LaserPartAbstract`'s 4th argument (the calibration function), so every NI-DAQ AOM showed its voltage labelled `%`.
They now pass `[]` 4th and the units 5th. Other setups would see their AOM slider and laser readouts say ` V` instead of
`%`; the numbers and what is written to the DAQ are unchanged. Why: [`notes/laser.md` §L1](notes/laser.md#L1).

<a id="U3"></a>
## U3 A new experiment class: AWGExpRamseyPhase (2026-12-02)
`src/Experiment/Experiments/AWGExpRamseyPhase.m`, new: Ramsey at one τ sweeping the second π/2 pulse's phase, on the
walk engine. Only added; no shared file changed, so other setups see nothing unless they construct it. Why:
[`notes/sensitivity.md` §S2](notes/sensitivity.md#S2).

<a id="U4"></a>
## U4 The fit overlay: envelopes around every trace, and vertical marks (2026-12-07)
`src/Experiment/ExpFit.m`, two additions to the experiment window's fit overlay:
- An envelope the fitter marks `everyTrace` is drawn around every projection shown. Envelopes without it keep the
  one-trace rule of 29 Nov (the Ramsey figure's).
- A fitter's `out.markers` (x, name, key) are drawn as dashed vertical lines (`xline`). They follow the envelopes
  switch and their own legend entry, and "Show without" takes them away when the removable part lists their key in
  `envKeys`.

Records saved before either field still draw: the fields default to off and empty. Other setups see no change unless
a fitter of theirs gives `everyTrace` or `markers`; setup 7's `echoFitRobust` gives both. Checked by
`Setup 7/tests/fits/testFitOverlay.m`. Why: [`notes/decoupling.md` §D5](decoupling.md#D5).

<a id="U5"></a>
## U5 A new experiment class, `AWGExpEchoVirtualAC` (2026-12-07)
`src/Experiment/Experiments/AWGExpEchoVirtualAC.m`, new. It is an echo at one τ under a virtual AC field (per-pulse
carrier phases), on the walk engine. It is a copy of `AWGExpEcho`'s physics, not a subclass, and changes no other
file in `src/`. Other setups see it only as one more entry in the experiment list. Why:
[`notes/sensitivity.md` §S13](sensitivity.md#S13), [`notes/sensitivity.md` §S14](sensitivity.md#S14).

<a id="U6"></a>
## U6 Comments point at setup 7's new folders (2026-12-10)
Commit `da438f7`, comments and one message's text, no behaviour: `src/Experiment/ExpFit.m`,
`src/Helper/ExpPlotStyle.m`, `src/Helper/JsonInfoReader.m`, `src/Setup/JsonInfoReader.m` and
`src/Physical/MagneticStage/Helmholtz.m` (the error `Helmholtz.save` gives without `expPropsWrite`) name setup 7's
files at their new places (`functions/fits/`, `functions/session/`). A merge from `upstream` that touches these lines
keeps setup 7's wording. Why: [`docs/decisions.md` §A16](../docs/decisions.md#A16).
