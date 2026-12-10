# Setup 7: DC magnetic sensitivity of DNVB1 by Ramsey — findings

7 Dec 2026. Repo copy of the Claude Doc https://claude.ai/artifact/DEVpaPDGPHCt4HCXuMx59j (the doc is the one to
comment on; this copy is what the record keeps). The dated trail behind every number is `notes/sensitivity.md`.

## Summary

The DC sensitivity of DNVB1 by Ramsey is measured: the white-noise floor is **0.12 µT/√Hz**, but the real limit is the NV line itself wandering against the MW. All numbers come from lab runs on 2–6 Dec 2026, analysed offline from the saved data.

- **White floor:** η = 0.12 µT/√Hz at τ = 0.927 µs. This is what the photodiode and the NVs could do with a still line.
- **Achieved:** η = 0.7 to 2.6 µT/√Hz. It depends on the time per reading, because the noise is not white.
- **Smallest field change resolvable today:** about 0.45 µT, the line's flicker floor (5–80 s).
- **Positive control:** an MW detuning step moved the Ramsey phase by −361 ± 7 °/MHz against 342 expected. The phase-to-field conversion holds to within 10 %.
- **The line falls during every run:** start transients of 45–210 kHz relaxing in ~12.5 s, then ~10 kHz/min. This fits the diamond warming (D shifts by −74 kHz/K); a changing field is not excluded.

No further run is needed for the DC number. The runs that remain are optional and are listed under "What is left to run".

## Setup and method

The sensor is an ensemble: a wide green beam (~3 W before the AOM) lights the whole DNVB1 diamond, and a photodiode read by a digitizer gives a voltage, not photon counts. A Tektronix AWG70002A drives one MW resonator from both channels; a Pulse Streamer times the sequence. The bias field is 37.9 G from Helmholtz coils, and the MW sits at 2762.127 MHz, within ~1 MHz of the ms = −1 hyperfine lines.

The measurement is a Ramsey at fixed τ with the phase of the second π/2 pulse swept (`AWGExpRamseyPhase`, run by `runScriptRamseySensitivity`):

1. Each repeat reads two halves, |0> and |1>; each is divided by its own reference, and the observable is their difference |0>−|1>.
2. Each average sweeps 12 phases θ at 1000 repeats each, and is fitted with S(θ) = m + A·cos(θ − θ0).
3. A field change δB along the NV axis moves θ0 by 360·γ·δB·τ_eff degrees (γ = 28 kHz/µT; τ_eff = τ + 4t_π/2/π = 0.950 µs at τ = 0.927 µs), so θ0 per average gives δB per average.
4. Sensitivity: η = (rms of δB per average) × √(sequence time per average). The white floor uses the repeat-to-repeat scatter instead.

The slope is dS/dB = A·2π·γ·τ_eff, 2.05e-4 per µT on |0>−|1> at the best τ. A run of 100 averages takes ~8 min (2.26 s of sequence, 4.8 s wall per average). Every run used walk mode.

## Results

Every figure is from the |0>−|1> observable at τ = 0.927 µs unless the row says otherwise. Run names are the autosaves `AWG Ramsey Phase_<stamp>`.

| Quantity | Value | Run (stamp) |
| --- | --- | --- |
| White floor η | 0.12 µT/√Hz (0.105 in the τ scan) | 20261206_195121; 20261202_223409 and _223820 |
| η, parked point, 0.565 s per reading | 0.72 µT/√Hz | 20261202_223820 |
| η, θ0 per average, 2.26 s per reading | 2.63 µT/√Hz | 20261206_195121 |
| Line flicker floor | ~0.45 µT (Allan deviation flat from 5 to 80 s) | 20261206_195121 |
| Slow drift of the line | −0.36 µT/min, i.e. −10 kHz/min | 20261206_195121 |
| Start transient | 7.5 µT (210 kHz) after a long pause, τ1 ≈ 12.5 s; 45–98 kHz after 20 s gaps | 20261206_195121; 20261206_2017–2027 |
| Fringe amplitude A | 1.24e-3 per rad | 20261206_195121 |
| Light noise | A varies 1.4 % per average against 1.3 % expected from white noise: quiet | 20261206_195121 |
| T2\* | ≈ 0.8 µs (exponential), from the fringe at three ¹⁴N revivals | 20261202, τ scan |
| Best τ | 0.927 µs, the second ¹⁴N revival | 20261202, τ scan |
| Phase per MHz of MW detuning | −361 ± 7 °/MHz (expected magnitude 342) | 20261206_201719 to _202658 |
| Static detuning | the nearest ¹⁴N lines sit 1.02 MHz below and 1.14 MHz above the MW (mod 2.158 MHz) | τ scan and detuning step |

The three η rows differ because the line's noise does not average down; the section on the noise explains this.

## The τ scan: the second ¹⁴N revival is best

On 2 Dec the sweep and a parked run were repeated at the first three ¹⁴N revivals (1/a = 0.463 µs). τ = 0.927 µs has the steepest slope and the lowest η, by a small margin:

| τ (µs) | τ_eff (µs) | A (per rad) | dS/dB (per µT) | η, parked (µT/√Hz) | η white (µT/√Hz) | line rms (µT) |
| --- | --- | --- | --- | --- | --- | --- |
| 0.463 | 0.486 | 2.21e-3 | 1.89e-4 | 1.39 | 0.123 | 1.86 |
| **0.927** | 0.950 | 1.22e-3 | **2.05e-4** | **0.72** | **0.105** | 0.95 |
| 1.390 | 1.413 | 0.72e-3 | 1.79e-4 | 0.85 | 0.115 | 1.12 |

The fringe falls by 0.55 and then 0.59 per revival: an exponential decay with **T2\* ≈ 0.8 µs**, the first measurement of T2\* on DNVB1. Because the slope ∝ τ·e^(−τ/T2\*) peaks at τ = T2\*, the three revivals give nearly the same slope, so the scan alone cannot tell noise in the light from noise in the line. The park points can (next section).

## The noise is the line wandering, not the light

All the excess noise is a shift of the NV line against the MW. The light is quiet to within white noise.

- **The two park points move oppositely.** A phase shift moves the two steepest points of the fringe in opposite directions; a change in the light moves them together. The two parked series correlate at −0.98 to −1.00. Their common part (1.5–3.5e-5) sits at the white floor; the opposite part (1.9–3.9e-4) is ten times larger.
- **The fringe's size and offset barely move.** A and m per average scatter at their white-noise level, while θ0 wanders.
- **Three layers of line noise.** A start transient (the line starts high and relaxes in ~12.5 s, larger after a longer pause), a slow fall of ~10 kHz/min, and under both a flicker floor of ~0.45 µT. The floor is reached at a single average and does not average down from 5 to 80 s.

**Why η is not one number.** With a flat Allan deviation, η = rms × √t grows as √t with the time per reading. A parked point of 0.565 s gives 0.72 µT/√Hz; an average of 2.26 s gives 2.63 µT/√Hz with the same line noise. The numbers that describe the sensor are the white floor (0.12 µT/√Hz) and the line's floor (~0.45 µT), not η alone.

## Positive control: an MW detuning step

Stepping the MW frequency moved θ0 by **−361 ± 7 °/MHz**, against an expected magnitude of 360·τ_eff = 342 °/MHz. Raising the MW by δ is, for a Ramsey, the line falling by δ, and the AWG frequency is exact, so this checks the phase-to-field scale without relying on the coil calibration.

- **Design:** five runs of 30 averages at f0, f0 + 200 kHz, f0, f0 − 200 kHz, f0 (~15 min in all). θ0 = a + drift + k·δ was fitted to every average after the first ten, the drift as a quadratic in time.
- **Size:** across drift models |k| = 340 ± 25 °/MHz, 0.92–1.06 of the prediction. The bracketed steps alone give −76° for +200 kHz and +68° for −200 kHz.
- **Fringe:** A per average stayed within 2.5 % across the steps, as predicted.
- **Sign:** k < 0, so θ0 falls when the line falls. Read back, every start transient is the line starting high and falling: +187 kHz after an 18 min pause, +45 to +98 kHz after 20 s gaps. The slow drift is the line falling too.

**Warming fits all of it.** D falls by 74 kHz per kelvin, so 187 kHz is ~2.5 K and the ~300 kHz fall over 12 min is ~4 K: the diamond cools while idle and warms while the sequence runs. A field that grows whenever a run starts would fit too, but nothing known does that.

**The static detuning, now signed:** the nearest ¹⁴N lines sit 1.02 MHz below and 1.14 MHz above the MW (± ~0.1 MHz, mod the hyperfine 2.158 MHz). The MW is between two hyperfine lines; which one is the centre needs an ESR.

## What is not settled

- **Field or temperature.** A Ramsey phase at a fixed MW moves equally with the field along the NV axis and with D. The ms = +1 line would separate them, since a field moves it opposite to ms = −1 and D moves both the same way. It sits ~210 MHz from the resonator, so it will not be measured (decided 7 Dec). Warming remains a hypothesis that fits the sign and the timing.
- **Walk against classic.** The one comparison (2 Dec) put classic 11° from walk, i.e. 2.3 µT, the size of the drift between the two runs, so it neither shows a difference nor rules one out. Walk is trusted (classic looked messier), and every number here comes from walk runs.

## What is left to run

None of these changes the DC numbers above; each settles one open question, and all are optional.

| Run | What it settles | Expected before data | Cost |
| --- | --- | --- | --- |
| Lower heat load: cell 1 again at about half the green power | Warming or field | If warming, the start transient and the drift shrink about in proportion; a field would not care | ~10 min, plus a run at full power the same day |
| Walk, classic, walk, interleaved | Whether walk and classic agree | Classic's θ0 between the two walks if the 11° was drift | ~25 min |
| Coil step of a few µT during a run | The coil calibration against the detuning step's scale | θ0 moves by 9.6° per µT along the NV axis | ~10 min |

A separate warm-up run is not on the list: after 20 s gaps the transient was still 45–98 kHz, so only a warm-up inside the run works, and dropping the first 10 averages (~50 s) already does that.

## Beyond DC: echo, XY8 and AC fields

Decoupling more than doubles the coherence time: XY8-8 gives T2 = 472 ± 32 µs against the Hahn echo's 220 µs (7 Dec, lab).

- **Hahn echo:** T2 = 220 µs, p = 0.90.
- **XY8-8:** T2 = 486 ± 52 µs (200 repeats) and 472 ± 32 µs (2000 repeats), p ≈ 1.0. The fit gives the collapse at t = 0 its own width, since under a pulse train it is wider than the revivals.
- **¹³C revivals** every 394 µs of evolution (τ = 24.6 µs), i.e. a ¹³C Larmor frequency of 40.7 kHz and B = 38.0 G. At the same evolution, XY8-8 revives to 0.46 and 0.20 against the Hahn echo's 0.18 and 0.04.

**An echo measures an AC field, not DC.** It refocuses static fields and the line's slow wander, and senses near 1/(2τ) for a Hahn echo and 1/(4τ) for XY8. With τ tied to the revivals, that is ~20 kHz and ~10 kHz. A rough white floor, scaled from the Ramsey's 0.12 µT/√Hz and not measured: **~1.2 nT/√Hz (Hahn) and ~0.55 nT/√Hz (XY8-8)**.

**The Helmholtz coils cannot make an AC field.** They are driven by three Keysight E3632A DC supplies over RS-232, set by `APPL` commands; the driver has no list or waveform mode. They can step between DC values at best a few times a second (approximate: command time over RS-232 plus the supply's settling), and the coils' inductance slows them further. The AWG cannot drive them either: both its channels feed the resonator.

**Two ways to an AC test on setup 7:**

1. **A virtual AC field, software only.** The AWG synthesises the MW carrier itself. A field B(t) adds a phase Φ(t) = 2πγ∫B dt to the spins, and for short pulses that is exactly equivalent to shifting the carrier phase of pulse k by Φ(t_k). So any sine (frequency, amplitude, phase) can be emulated per pulse. It tests the sequence's filter response and the readout scale; it does not show that a real field reaches the spins.
2. **A real AC field from a small coil.** Pulse Streamer channels 1 and 3 are unassigned. One of them, through a series resistor into a few turns of wire near the diamond, gives a square-wave field locked to the sequence by construction; 20 mA in one 2 mm-radius turn is ~6 µT at its centre, far above the nT floor. The resonator's metal may screen a 10–20 kHz field (skin depth in copper ~0.5 mm at 20 kHz), so the coupling would need its own calibration.

The lab's other setups make AC fields with a separate Rigol generator in burst mode; setup 7 has none configured.

## Where the data, code and notes are

All paths are in the `nv-lab-setup-7` repository unless they start with `C:\lab`.

| What | Where |
| --- | --- |
| Raw data (lab PC) | `C:\lab\Saves\Setup 7\_AutoSave\AWG Ramsey Phase_20261202_*` and `_20261206_*`; echo and XY8: `AWG Echo_20261207_*` |
| Run script | `Setup 7/experiments/runScriptRamseySensitivity.m` (1 sweep, 2 walk against classic, 3 τ scan, 4 detuning step) |
| Experiment | `src/Experiment/Experiments/AWGExpRamseyPhase.m` |
| Analysis | `Setup 7/functions/sensitivity/ramseySensitivity.m`; `Setup 7/analysis/sensitivity/ramseyTauScanAnalysis.m` |
| Full trail, dated | `notes/sensitivity.md` S1–S11; decoupling in `notes/decoupling.md` D1–D4 |
| Decisions | `docs/decisions.md` A11–A14 |
| Requirement | `docs/requirements.md` R7 |
| Theory explainer | `notes/sensitivity-explainer.html` |
