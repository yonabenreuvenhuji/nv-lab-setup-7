# DC magnetic sensitivity of DNVB1 by Ramsey

Ids are `S1`, `S2`, … (`notes/README.md`).

---

<a id="S1"></a>
## S1 The method in the reference, and what changes for setup 7 (2026-12-02)

**Source.** `papers/Linh_thesis_compact_pqprint.pdf`: L. M. Pham, *Magnetic Field Sensing with Nitrogen-Vacancy Color
Centers in Diamond*, PhD thesis, Harvard, 2013. Chapter 2, §2.3 "DC magnetometry: Ramsey sequence" (thesis pp. 26–27),
with the derivation in Appendix A.2 (pp. 99–100). The equations below were rebuilt from `pdftotext` output, which
garbles the symbols (no page renderer on the lab PC); the structure is unambiguous, but check them against the PDF.

**The sequence (§2.3.1).** A known bias field B0 splits the four NV orientation classes and the ±1 states. Laser
polarises to |0>; π/2 makes a |0>,|+1> superposition; free precession for τ accumulates φ = 2π γ B τ, with
γ = gμB/h ≈ 2.8 MHz/G (28 GHz/T) and B the unknown extra field's projection on the chosen class's axis; a second π/2
maps the phase onto population, read optically. Two read-outs:

1. **Sweep τ and Fourier-transform the fringes.** A shift δν of the fringe frequency from what B0 predicts gives
   B = δν/γ.
2. **Fix τ and read the signal.** With a and b the photons per shot at φ = 0 and φ = π,
   S = (a+b)/2 + (a−b)/2 · cos(2π γ B τ)   (Eq. 2.3). It is periodic in B with period 1/(γτ), so it measures relative
   fields and fluctuations.

The fringes in the thesis's Fig. 2.2(a) oscillate because the MW is **off resonance**: with a detuning Δ the phase is
2π(Δ + γB)τ, so Δ acts as a known field and sets the working point of read-out 2.

**The sensitivity (App. A.2).**
- δB_min = δS / max|∂S/∂B|   (A.8); max|∂S/∂B| = 2πγτ (a−b)/2 = 2πγτ · C · α   (A.9–A.10), with α = (a+b)/2 photons
  per shot and C = (a−b)/(a+b) the contrast. The slope is largest where the cosine crosses its mean (φ = π/2 mod π).
- Photon shot noise, δS ≈ √α, gives δB_min ≈ (ħ/gμB) · 1/(C √α τ)   (A.11).
- η_ramsey = δB_min √t_m ≈ (ħ/gμB) · 1/(C √(α τ))   (A.12, Eq. 2.4), taking the measurement time t_m ≈ τ.
- C decays with T2*, so the optimum is at τ ≈ T2*: η ≈ (ħ/gμB) · 1/(C √(α T2*))   (A.13, Eq. 2.5). ħ/gμB = 1/(2πγ)
  = 5.7 × 10⁻¹² T·s.
- The thesis notes that spin-projection noise and "other noise sources, such as electronic noise" can dominate
  instead of shot noise.

**What does not carry over to setup 7 (CLAUDE.md §2.2), and what replaces it** (my reading, not the thesis's):

- **No photon count.** The photodiode gives volts, and the plotted signal is the per-repeat ratio signal/reference
  (CLAUDE.md §5). So α and δS = √α cannot be used: the noise σ_S is measured instead, and the slope is measured on
  the same normalised signal. The measured form is η = σ_S(N) · √(N · T_rep) / max|∂S/∂B|, where σ_S(N) is the
  spread of the normalised signal averaged over N repeats.
- **t_m ≈ τ does not hold.** One repeat with the defaults (10 µs initialisation, 0.5 µs detections, a reference,
  both projections) lasts about 26 µs at τ = 1 µs (estimated from `AWGExpRamsey`'s defaults, not measured). The
  honest figure uses T_rep, and the wall-clock figure (walk overhead included) is worth reporting beside it.
- **Ensemble.** The three other orientation classes add fluorescence but no signal, lowering C; B is the projection
  on the driven class's axis.
- **Hyperfine.** The ¹⁴N splitting (2.16 MHz) makes the signal a sum of three cosines (what `ramseyFitRobust`
  fits). At fixed τ the slope is full only near a hyperfine revival, τ ≈ k/2.16 MHz = k · 0.46 µs. (The thesis's
  example τ = 0.49 µs is close to the first one; whether that is why is not said.)
- **Calibrating the slope without moving the field.** Since Δ and γB enter φ the same way, stepping the MW
  frequency (or the AWG phase θ of the second π/2, φ → φ + θ) at fixed τ traces S(B) with ∂S/∂B = γ ∂S/∂Δ
  = 2πγτ ∂S/∂θ. A known Helmholtz step is the positive control (CLAUDE.md §1 rule 3), once the coils are calibrated.

**The proposed measurement** (not started; waits for Yona's go-ahead to build, TODO T023):

1. Bias field on, pick one line by pulsed ESR, away from the resonator dip (CLAUDE.md §1 rule 9); π/2 time from
   Rabi.
2. Ramsey τ-sweep at a deliberate detuning of a few MHz (the existing `AWGExpRamsey`, frequency set off the line):
   T2*, C and the fringe frequency on DNVB1, none of which is known (CLAUDE.md §6.2).
3. Fix τ near T2* on a hyperfine revival; sweep the second pulse's phase (or the detuning) over a few fringes; fit
   the sinusoid; max slope → ∂S/∂B. **This is the new experiment.**
4. Park at the max-slope point and repeat: σ_S versus N, checking that it falls as 1/√N (where it stops, drift
   takes over), with a MW-off run beside it to separate the optical and electronic noise.
5. η from the formula above, for a few τ, to find the optimum.

**Expected result, stated before any data** (CLAUDE.md §6.2): of order 1 µT/√Hz, within 0.1–10 µT/√Hz. This rests on
nothing measured here: only on dense ensembles read by a photodiode, a contrast of about 1 %, and the AOM and its
optics in their present state (TODO T021, T022), which would make it worse.

<a id="S2"></a>
## S2 Built: AWGExpRamseyPhase and ramseySensitivity, offline only (2026-12-02)

Yona approved the design of §S1 ("do your design"); the choices are in
[`docs/decisions.md` §A10](../docs/decisions.md#A10).

**What exists.**
- `src/Experiment/Experiments/AWGExpRamseyPhase.m`: Ramsey at one `tau`, sweeping `phases` (deg), the carrier phase of
  the second π/2 pulse; the |0> half shifts it by a further π. On the walk engine, a copy of `AWGExpRamsey`'s
  waveforms and pulse sequence with its own `NAME` ('AWG Ramsey Phase'). `repeatUs` records one repeat as built. At
  least two phases (one breaks the plotted average across averages); to park, give the two max-slope phases.
- `Setup 7/functions/ramseySensitivity.m`: from a run (the object, or a struct with its fields), per observable (|1>,
  |0>, |0> − |1>): the fit S(θ) = m + A cos(θ − θ0) by linear least squares, dS/dB = 2πγ·τ_eff·A, the noise of one
  average at one point (within an average and across averages), η against the sequence time (headline), the white
  floor, the wall clock and the thesis's t_m ≈ τ, the phases to park at, and σ against the number of averages
  grouped. Its help says what each number assumes.

**Checked offline (dummy AWG, simulated detector), not in the lab.**
- τ_eff = τ + 4·halfPiTime/π: a two-level simulation of square π/2 pulses gives the same slope to 5 digits for
  τ = 0.2–1 µs and halfPiTime = 20–50 ns (scratch script, not kept).
- `testAwgClasses` 17/17, with two new: walk equals classic point by point for the phase sweep, and at 0° and 180° the
  class uploads exactly `AWGExpRamsey`'s |1> and |0> waveforms for the same τ and plays the same repeat (positive
  control: 90° differs).
- `testRamseySensitivity` 11/11 on synthetic runs: amplitude, phase, slope, noise and η come back; a parked run
  follows 1/√k with white noise and departs from it with drift.
- An end-to-end run on dummy hardware with the json loaded: the object path works. The simulated detector has no
  noise, so its η is 0 and means nothing.

**Correction to §S1.** "About 26 µs at τ = 1 µs" used the class defaults. With the 2026-11-23 calibration json
(46 µs initialisation, 3.15 µs detections) one repeat is **190.5 µs** at τ = 0.46 µs, ~400 τ: η against the sequence
time will be about √(190.5/0.46) ≈ 20× the thesis's t_m ≈ τ figure. The prediction of §S1 is left as it was made.

**Running it in the lab:** `Setup 7/experiments/runScriptRamseySensitivity.m`, after its session cell: (1) the
phase sweep, giving the slope and the phases to park at; (2) the same sweep in classic, printing how far apart walk and
classic come out (needed until they have been seen to agree, T024); (3) the parked run, giving η and σ against the
number of averages. It sets `askQuestions = false`, so cells 2 and 3 restart without the "parameters changed" dialog.
Ran all three cells offline on the dummy setup (fewer repeats, no autosave): walk and classic agree exactly, and the
parked run takes the sweep's slope. The η values are meaningless there, as the dummy has no noise.

<a id="S3"></a>
## S3 First lab run: η ≈ 1.5 µT/√Hz, limited by a slow drift of ~2 µT (2026-12-02)

Lab PC, `runScriptRamseySensitivity` as committed: json 2026-11-23 (2762.13 MHz, halfPiTime 18.3 ns, MW1/MW2 phase
0/31.26°, amplitudeDiff +1.30 dB), |B| = 37.9 G, τ = 0.46 µs (τ_eff 0.483), 3000 repeats, repeat 186.5 µs. Autosaves
`C:\lab\Saves\Setup 7\_AutoSave\AWG Ramsey Phase_20261202_{215318,215826,220630}.mat` (sweep, classic, parked).
Expected (§S1, before data): ~1 µT/√Hz, range 0.1–10.

**Sweep, 24 phases × 10 averages (walk).** A clean sinusoid, R² = 1.000 on every observable: A = 1.17e-3 per rad on
|1> and |0>, 2.35e-3 on |0>−|1>; dS/dB = 2.0e-4 per µT for the difference. θ0 = 131.9° (|1>); park at 41.9° and 221.9°.

**Walk against classic (cell 2), 5 min later: not identical.** θ0 131.9° against 143.3° (±0.3°), and A 1.6 % lower
in walk (3.5–5.4σ). An 11.4° phase at τ_eff = 0.483 µs is a field of 2.3 µT (or a detuning of 66 kHz). That is
the size of the drift the parked run shows (below), so this is consistent with drift between the two runs and is
**not** evidence of a walk/classic difference; it is not evidence of their agreement either. T024 stays open.

**Parked, 2 phases × 100 averages (walk), with the sweep's slope.**

| observable | σ per average | η seq | η white | η wall | η thesis (t = τ) |
|---|---|---|---|---|---|
| \|1> | 1.26e-3 | 9.5 | 0.18 | 16 | 0.009 |
| \|0> | 1.29e-3 | 9.7 | 0.18 | 17 | 0.009 |
| **\|0>−\|1>** | **3.9e-4** | **1.46** | **0.13** | **2.5** | **0.009** |

(η in µT/√Hz.) The headline is **η ≈ 1.5 µT/√Hz** on |0>−|1>, against the sequence time; 2.5 against the wall
clock. Within the predicted range.

**The noise is not white.** σ of the |0>−|1> mean over k averages: 3.9, 3.9, 3.8, 3.6, 3.5, 3.3 (×1e-4) for k = 1…32,
against 3.9/√k for white noise: it barely averages down over ~100 s. With the slope, 3.9e-4 is ~2 µT rms per
average. The white floor (repeat-to-repeat scatter) is 11× lower, η = 0.13 µT/√Hz: that is what removing the drift
would gain. The single projections are 3× noisier than their difference: a common-mode part the per-repeat
reference does not remove and the |0>−|1> difference does.

**What the drift is, not known.** A Ramsey phase at a fixed MW frequency moves with the field along the NV axis and
equally with D (−74 kHz/K): 2 µT ≈ 56 kHz ≈ 0.75 K. Coil current or ambient field, and heating from the ~3 W
green, are both candidates; this run cannot tell them apart. Open as T026.

One walk retry (Pulse Streamer socket timeout, parked average 32), normal per CLAUDE.md §6.2.

**Ruling (Yona, same evening): trust walk.** Classic looked messier. Checked from the saves, |0>−|1>: about the
sinusoid fit, the classic residual is 2.4e-5 rms (worst 7.9e-5) and walk's is 9.0e-6 (worst 3.2e-5). The worst
point's spread across averages is 4.2e-4 for classic and 2.5e-4 for walk. So classic is messier, but the mess is
~20× smaller than what an 11° shift moves (A·0.2 rad ≈ 4.7e-4), and both θ0 are fitted to ±0.3°. The mess does
not explain the shift; drift between the runs still can. Every number of this section comes from walk runs alone.

**Next, at Yona's choice: a τ scan.** Cell 4 of `runScriptRamseySensitivity` repeats cells 1 and 3 at the first three
¹⁴N revivals, τ = 0.463, 0.927, 1.390 µs (about 10 min each), and prints η by τ for |0>−|1>. Expected before data:
the slope grows about as τ_eff × contrast. If the ~2 µT drift sets σ, η then falls about as 1/τ_eff until T2* takes
the contrast; at 0.463 µs it should repeat §S3's 1.5 µT/√Hz. Dry run on the dummy setup only.

**Correction to that prediction, still before the data.** It holds only if the noise enters in the light (detector,
laser). A wander of the line itself (field along the axis, or temperature through D) enters as a phase 2πγ·δB·τ,
which grows with τ just as the slope does: converted to field it is the same δB at every τ, so η stays **flat**
(~1.5 µT/√Hz). So the scan's shape tells the two apart: η falling about as 1/τ_eff means noise in the light; η flat
means the line wanders (T026), and the 11° walk/classic shift points that way. The theory, step by step, is in
`notes/sensitivity-explainer.html` (published as a private artifact).
