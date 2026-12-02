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
