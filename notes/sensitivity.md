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
- `Setup 7/functions/sensitivity/ramseySensitivity.m`: from a run (the object, or a struct with its fields), per observable (|1>,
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

<a id="S4"></a>
## S4 The τ scan: best τ = 0.927 µs, η ≈ 0.7 µT/√Hz; the noise is the line wandering, not the light (2026-12-03)

Lab PC, cell 4 of `runScriptRamseySensitivity` on the evening of 2 Dec, same settings as §S3. Autosaves
`AWG Ramsey Phase_20261202_{222331,222804}` (τ 0.463), `{223409,223820}` (0.927), `{224338,224746}` (1.390),
sweep then parked. Reanalysed (with §S3's pair) by `Setup 7/analysis/sensitivity/ramseyTauScanAnalysis.m`.
All walk, 0 retries. Results are from the lab; the analysis ran offline on those saves.

**By τ, |0>−|1>** (η in µT/√Hz; σ per average):

| τ (µs) | τ_eff | A (per rad) | R² | dS/dB (per µT) | σ | η seq | η white | line rms (µT) |
|---|---|---|---|---|---|---|---|---|
| 0.460 (§S3) | 0.483 | 2.35e-3 | 1.000 | 2.00e-4 | 3.9e-4 | 1.46 | 0.128 | 1.95 |
| 0.463 | 0.486 | 2.21e-3 | 1.000 | 1.89e-4 | 3.5e-4 | 1.39 | 0.123 | 1.86 |
| **0.927** | 0.950 | 1.22e-3 | 1.000 | **2.05e-4** | 1.9e-4 | **0.72** | **0.105** | 0.95 |
| 1.390 | 1.413 | 0.72e-3 | 0.999 | 1.79e-4 | 2.0e-4 | 0.85 | 0.115 | 1.12 |

**The slope is flat in τ, so the prediction's test does not work.** The fringe amplitude falls by 0.554 and then
0.589 per revival: an exponential decay with T2* ≈ 0.8 µs (0.79 and 0.88 from the two steps; a Gaussian would need
1.06 and 1.44, so it fits worse). Under exp(−τ/T2*) the slope ∝ τ·e^(−τ/T2*) peaks at τ = T2*, and the three
revivals straddle it: A·τ_eff = 1.07, 1.16, 1.02 (×1e-3). So noise in the light and a wander of the line would both
give a flat η here, and §S3's "falling against flat" cannot discriminate. That prediction assumed T2* ≫ 1 µs; it
is the first measurement of T2* on DNVB1 (at the revivals, so the ¹⁴N beat is out of it).

**What does discriminate: the two park points move in opposite directions.** A phase shift (the line moving
against the MW) moves the two steepest points oppositely; a change in the light moves them together. Correlation
of the two parked |0>−|1> series: −0.99, −1.00, −0.98, −0.98. The part that moves them together is 1.5–3.5e-5,
at the white floor; the opposite part is 1.9–3.9e-4. So **all the excess noise is a wander of the line**, field
along the NV axis or D (temperature), at every time scale the run sees, down to average-to-average (~3.5 s): the
lag-1 differences give η ≈ 0.39–0.54 at every τ, still 4× the white floor.

**Every run starts with the line displaced, the same way, and it relaxes in ~10–20 s.** In field units, the first
average against the end of the run: parked −11.4, −5.9, −3.3, −4.6 µT; sweeps (θ0 per average) −3.2, −4.4, −3.7,
−2.1 µT. All eight on the same side. The largest (−11.4) followed the longest idle, ~2.5 min after cell 2. A
transient tied to the start of a run, larger after a pause, looks like the diamond warming once the laser and MW
duty resume, through D (−74 kHz/K: 11 µT ≈ 310 kHz ≈ 4 K). That is a hypothesis: the sign of dB is not calibrated,
so which way the line moved is not known, and heating predicts a fall of D. Dropping the first 10 averages takes
η from 1.46 to 0.84 (§S3's run) and 0.72 to 0.66 (τ 0.927).

**Walk against classic (T024): not the transient.** θ0 per average in §S3's runs: walk sits at −46…−55°, classic at
−35…−40°, a steady 11° offset across all ten averages, not a start effect. The line moved ~3–5 µT within single
parked runs, and 11° at τ_eff 0.483 is 2.3 µT, so drift between the two runs (5 min apart) still explains it. Still
not settled; settling it needs the two interleaved (walk, classic, walk).

**So, today:** best τ = 0.927 µs (steepest slope, of the revivals). η ≈ 0.7 µT/√Hz there against the sequence
time, with a white floor of 0.105: the line's wander costs a factor ~7. Three layers: the white floor (0.11), a
fast wander (average to average, ~0.45), and the start transient plus a slow drift (to 0.7–1.5).

**Next, for T026 (not run):**
- A known field step during a parked run (the coils, a few µT): the positive control the method lacks. It checks
  dS/dB directly and fixes the sign, which then says whether the start transient is D falling (heating).
- A warm-up: run the sequence ~30 s before recording. If the transient goes, it is the run's own heating.
- Field against D: a field moves the ms = +1 line opposite to ms = −1, D moves both the same way. The +1 line of
  this orientation is near 2976 MHz, far from the resonator (~2763 MHz), so Rabi there may be much weaker.

<a id="S5"></a>
## S5 Yona's questions on the explainer: the park step, units, resonance, the τ sweep (2026-12-03)

Personal PC, reasoning and reading the code only; nothing run.

- **dS/dB is the fit's largest slope**, A·2πγτ_eff, from the sinusoid fitted to the phase sweep (`ramseySensitivity`).
  The parked run is not needed for the slope. It was there for the noise: one point sampled every average, at the
  phase where the noise converts to field best.
- **The sweep alone can give η, and the alternative is to fit θ0 per average** (A and m too). Each average's θ0 is
  one field reading, using every phase point. Cost: for white noise in the light, an N-point uniform sweep gives
  var(θ0) = 2σ²/(N·A²) in time N·t, so η is √2 worse than parking at ±90° (σ²/(2A²) in time 2t); for a wander of the
  line it costs nothing (every point sees the same δθ). Gain: the fringe is checked at every average, and light
  (m, A) and line (θ0) are separated per average directly, which the park-point correlation of §S4 did only
  indirectly. Loss: one reading per sweep average (24 points ≈ 13 s of sequence) against one per ~3.5 s parked, and
  §S4's fast wander lives at the shorter scale; fewer phases (8–12) narrow that gap. Proposal, not decided: T027.
- **A flaw found in `ramseySensitivity` on a sweep:** `sigmaAcross` is the RMS over all phases of the
  across-average spread, divided by the largest slope. A line wander gives σ(θ) ∝ |sin(θ − θ0)|, so on a sweep this
  understates η by up to √2. The parked runs (every η reported in §S3, §S4) are unaffected: both points sit at the
  largest slope. The same σ(θ) shape is a test of its own: flat means the light, ∝ |sin| the line.
- **S is dimensionless:** signal window / reference window per repeat (V/V), and |0> − |1> a difference of two such
  ratios. A is per rad, dS/dB per µT, σ dimensionless; η takes µT·√s from the slope and the time.
- **On or off resonance, the θ sweep gives the same slope.** φ = 2π(Δ + γB)τ, so dφ/dB = 2πγτ for any Δ, and the
  ¹⁴N factor [1 + 2cos(2πaτ)] does not contain Δ. Δ only moves θ0 (by 2πΔτ), so each τ needs its own sweep. The
  limit is pulse fidelity: halfPiTime 18.3 ns is Ω ≈ 13.7 MHz, and a detuned π/2 loses roughly (Δ/Ω)² of the
  fringe (a few % at Δ = 2–3 MHz; the outer ¹⁴N lines are already at ±2.16 MHz). τ_eff was simulated on resonance
  only (§S2).
- **Fixed θ, sweep τ is `AWGExpRamsey`** (second π/2 at 0 for |1>, π for |0>). `ramseyFitRobust` fits three ¹⁴N
  cosines at |Δ|, |Δ ± a| under a decay: T2*, |Δ|, contrast. It plays no part in η. It is the thesis's read-out 1
  (field from the fringe frequency), and on resonance it is blind to first order: S ∝ cos(2πΔτ) is flat in Δ at
  Δ = 0 (CLAUDE.md §6.2: below ~0.2 MHz the fit gives 0), and the sign of Δ is lost. That is why the thesis
  detunes, and why the θ sweep, which picks its own working point, does not need to.

<a id="S6"></a>
## S6 Built: η from θ0 per average of a sweep, in place of the park (2026-12-03)

Yona approved T027 ("Yes, build it"); the choice is [`docs/decisions.md` §A11](../docs/decisions.md#A11). Personal
PC, offline only.

**What changed.**
- `ramseySensitivity` on a sweep (no `slope`) fits each average alone: θ0, m and A per average. θ0 minus the mean
  fit's, in µT, is `dB` (signed as the phase shift; the sign of the field is not calibrated); its spread `dBrms` is
  one average's field scatter. η = dBrms·√(N·repeats·T_rep). `etaSeqWhite` is the θ0 scatter that `sigmaWithin`
  alone would give, through the same fit. `mRms` and `ARel` are the light's spread per average. `dBVsN` replaces
  `sigmaVsN` on a sweep, in µT. The flaw of §S5 is gone: `sigmaAcross` is still reported, but η on a sweep no longer
  uses it. A parked run (`slope` given) is analysed as before, so the saves of §S3 and §S4 and
  `ramseyTauScanAnalysis` still work.
- `runScriptRamseySensitivity`: cell 1 is the measurement, at τ = 0.927 µs (§S4), 12 phases × 1000 repeats ×
  100 averages (~2.3 s of sequence per average, about the parked run's time per reading); cell 2 (walk against
  classic) runs 10 averages; cell 3 is the τ scan, one long sweep per τ. The parked cell is gone.

**Checked offline, not in the lab.**
- `testRamseySensitivity` 17/17 (11 before). New: a white-noise sweep's η is √2 × the parked η (1.00 ± 0.11 over
  200 runs of 40 averages, 1.00 ± 0.04 at 400, unbiased); a line wander of 1.5 µT rms comes back per average to
  0.03 µT rms, with the light quiet, and gives the same η as a parked run of the same wander; a light offset shows
  in `mRms`, not in `dB`.
- The three cells ran on the AWG bench's dummy setup (`awgTestSetup`, a response that depends on the waveform, few
  repeats): every print works, 0 retries. Not run through `setup7Session` (on this PC it refuses: no `C:\lab`), so
  the session cell and the json load are untested here; they did not change. The η values there mean nothing.

**Expected in the lab, stated before the data** (cell 1, τ = 0.927 µs): the line's wander dominates (§S4), and it
costs a sweep nothing, so η seq ≈ the parked 0.7 µT/√Hz (0.66 without the start transient); somewhat more if the
wander's slow part grows over the longer reading. The white floor goes up by √2, to ≈ 0.15. `dBrms` ≈ 0.5 µT per
average; the first ~5 averages (the 10–20 s start transient) displaced the same way as in §S4; `ARel` and `mRms`
near their white levels. If `mRms` comes out large, the light is moving after all, against §S4.

<a id="S7"></a>
## S7 First lab run of the per-average θ0 sweep: η 2.6, not 0.7; the line has a ~0.5 µT floor and drifts one way (2026-12-06)

Lab PC, cell 1 of `runScriptRamseySensitivity` as of §S6: τ = 0.927 µs (τ_eff 0.950), 12 phases × 1000 repeats ×
100 averages, walk, 0 retries, 2762.127 MHz. Autosave `AWG Ramsey Phase_20261206_195121.mat` (19:51–19:59, ~4.8 s
wall per average, 2.26 s of sequence). Yona saw the fringe move left through the whole run.

**`ramseySensitivity`, |0>−|1>:** A = 1.24e-3 per rad (R² 1.000), dS/dB 2.08e-4 per µT (as in §S4), dB rms
1.75 µT per average, **η seq 2.63 µT/√Hz**, white 0.12, wall 3.38. The light is quiet: A rel 0.014 (white ≈ 0.013),
m rms 2.1e-5 (white ≈ 1.2e-5; the excess is a slow trend). |1>, |0> and the difference give the same dB, to 0.1 µT.

**Against §S6's prediction:** white 0.12 (predicted ≈ 0.15) ✓; the start transient ✓; the light quiet ✓; but
dB rms 1.75 µT (predicted ≈ 0.5) and η 2.63 (predicted ≈ 0.7) ✗, ×3.7.

**The line in time** (dB = θ0 per average minus the run's, in µT; 9.59° per µT):
- θ0 at averages 1–8: +90, +57, +37, +33, +17, +26, +24, +27°. A fit of a·e^(−t/τ1) + b + c·t: a = 7.5 µT,
  **τ1 ≈ 12.5 s** (the start transient), then **c = −0.36 µT/min** (−3.5°/min): θ0 falls for the whole run, as Yona
  saw. Transient and drift go the same way, and the same way as in every run of §S4 (positive Δθ0 at the start).
- What is left (0.82 µT rms) has an Allan deviation of 0.52, 0.44, 0.42 µT at 1, 4 and 16 averages (5–80 s): flat.
  **A flicker floor of ~0.45 µT**, 6× the white level per average (0.08 µT). Without detrending, the Allan deviation
  of dB is 0.59, 0.65, 0.76, 1.2 µT at 1, 4, 16, 32 averages: it gets worse with averaging.

**Why the prediction failed** (it assumed the line's noise averages down, white, below the averaging time):
- With a flat Allan deviation, η = rms·√t grows as √t with the time per reading. §S4's parked η used t = 0.565 s
  per point; here an average is 2.26 s, 4× longer, so the same line noise gives ×2. §S6 equated the two times
  wrongly: the parked run's 1.13 s per average was two points of 0.565 s.
- The fast part per reading is the same in µT at 0.565 s (§S4 lag-1, 0.62 µT) and at 2.26 s (0.59 µT): it does not
  average from 0.5 to 2.3 s, so the noise is not white even below the averaging time.
- The rest is the transient and the trend over a longer run (8 min against 6).

**So η in µT/√Hz is not a property of this sensor today**: it depends on the time per reading, because the noise is
not white. The numbers that are: **white floor η = 0.12 µT/√Hz** (what the photodiode and the NVs could do with a
still line); **the line's floor ~0.45 µT** (Allan, 5–80 s), reached already at one average, which is the smallest
field change resolvable now; **a drift of ~0.4 µT/min** one way; **a start transient of ~7.5 µT, τ1 ≈ 12.5 s**.

**Expected? The drift, yes; its effect on η, not.** §S4 showed every run relaxing one way after its start, 0.6–5
µT from the first ten to the last ten averages; this is the same, seen directly as θ0. §S6's η prediction missed the
√t scaling. A transient and a drift that go one way, a fast step and a slow tail, look like warming with two time
constants (the diamond, then its mount), through D; still a hypothesis: the sign of dB against the field is not
calibrated (T026).

Analysis: `ramseySensitivity` on the save, plus a fit of transient + drift and the Allan deviation of dB, done in a
scratch script (not kept: the numbers above are all it gave).

<a id="S8"></a>
## S8 A detuning step as the positive control (2026-12-06)

Yona's proposal, in place of the coil step of §S4/§S7 ([`docs/decisions.md` §A12](../docs/decisions.md#A12)): step
the MW frequency instead. The coil calibration rests on fitted NV line positions; the AWG frequency is exact.

**Why it works.** The waveform is cos(2πf·t) with the second pulse's carrier shifted by θ, so the phase between the
pulses is 2π(f_line − f_MW)·τ_eff + θ (with a sign convention not yet known). Raising f_MW by δ is, for the Ramsey,
the line falling by δ: θ0 must move by 360·δ·τ_eff degrees. It also tests τ_eff = τ + 4t_π/2/π, though the 2.5 %
correction at τ = 0.927 µs is below this run's precision. At 200 kHz the pulses barely notice: δ/Ω_Rabi ≈ 0.013,
and the resonator (~30 MHz FWHM) does not change. The ¹⁴N revival does not depend on the detuning.

**Design: cell 4 of `runScriptRamseySensitivity`.** Five runs of 30 averages (~2.5 min each, ~15 min in all) at
f0, f0 + 0.2, f0, f0 − 0.2, f0 MHz, τ = 0.927 µs, 12 phases × 1000 repeats. Each run's θ0 is the mean fit's plus the
mean dB of averages 11–30 (the start transient, 7.5 µT with τ1 ≈ 12.5 s, is under 0.2 µT by then). The fit is
θ0 = a + b·t + k·δ over the five runs, so the three runs at f0 take out a linear drift. ±200 kHz moves θ0 by ±68°,
inside ±180° for either sign, so the sign is unambiguous.

**Dry run only:** cell 4 ran on the AWG bench's dummy setup (13 averages of 50 repeats): five uploads at the stepped
frequencies, the frequency restored to f0 afterwards, 0 retries, the table printed. The dummy has no Ramsey physics,
so its θ0 values mean nothing. A run script only: the engine, the driver and `AWGExpRamseyPhase` are unchanged, so
the golden bench does not apply.

**Expected before the data:**
- |k| = 342 °/MHz (360 × τ_eff), to about ±10 % (the line's ~0.45 µT floor ≈ 4° per run, against 68°).
- A the same in all five runs, to ~2 %.
- Drift b of a few °/min, as in §S7 (−3.5 °/min).
- The sign of k is not predicted: it depends on the conventions in the chain (and on any sideband in the AWG
  output). It is what the run is for. With it, §S7's θ0 falling means:
  - **k < 0:** the line fell through every run. That fits warming (D falls, −74 kHz/K; 7.5 µT ≈ 210 kHz ≈ 2.8 K), or
    a field that grows.
  - **k > 0:** the line rose. Warming would be ruled out as the cause.

**Does it assume the json frequency sits on the line? No** (Yona's question, same day; a static detuning of
~1 MHz is likely). With a static Δ0, every ¹⁴N line's phase is 2π(Δ0 + m·a + δ)·τ_eff, so the step δ turns all
three phasors by the same 360·δ·τ_eff degrees, and their sum turns by that too, at any Δ0 and whether or not τ sits
exactly on a revival. Δ0 only sets θ0's starting value. "MW up = line down" holds at any Δ0, since dΔ/df_MW = −1.
What Δ0 does change is second order: the detuned π/2 pulses (Ω ≈ 13.7 MHz) lose about (Δ/Ω)² of the fringe,
~0.5 % at 1 MHz, and the ±200 kHz step changes that by ~0.2 %. τ_eff was simulated on resonance only (§S5), but its
correction is itself 2.5 % here, so an off-resonance change to it is far below this run's ±10 %.

**The data already say Δ0 ≈ 1 MHz.** In §S4, θ0 (|0>−|1>) moved by −153° and −187° (mod 360) per revival step of
1/a = 0.4634 µs: Δ0 ≈ −1.02 MHz, or equally +1.14 MHz (the same mod a = 2.158 MHz), in the θ sign convention,
± ~0.1 MHz from the drift between runs. Once cell 4 gives the sign of k, this becomes a signed detuning of the MW
from the line (still mod 2.158 MHz: which ¹⁴N line is the centre needs an ESR or a τ-sweep Ramsey).

<a id="S9"></a>
## S9 The detuning step: −361 °/MHz, as predicted in size; the line falls during every run (2026-12-06)

Lab PC, cell 4 of `runScriptRamseySensitivity` (§S8 design), 20:17–20:29, ~18 min after §S7's run ended. Autosaves
`AWG Ramsey Phase_20261206_{201719,202001,202221,202437,202658}` (f0, +200 kHz, f0, −200 kHz, f0; f0 = 2762.127
MHz), 30 averages each, one walk retry in the fourth (normal). Reanalysed offline from the saves, with the cell's
new analysis (below).

**The step.** With the drift fitted as a quadratic in time over every average after the first ten:
**k = −361 ± 7 °/MHz**, against an expected magnitude of 360·τ_eff = 342. θ0 minus the drift, per run: −0.6, −71.7,
−0.8, +72.5, +0.5° (±1.3–2.0). The drift model matters more than the formal error:

| drift model | k (°/MHz) | residual (°) |
|---|---|---|
| line, per-run means (the cell as first written) | −360 ± 46 | ±9 |
| quadratic, per average (the cell now) | −361 ± 7 | 7.5 |
| cubic, per average | −313 ± 11 | 6.6 |
| a + b·e^(−t/T), T = 2.25 min | −337 ± 6 | 6.8 |

So |k| = 340 ± 25 °/MHz, 0.92–1.06 of the prediction: **the phase-to-frequency conversion holds** to within the
±10 % predicted, and so the field scale through γ. The bracketed steps alone (each run against its two f0 neighbours)
give −76° for +200 kHz and +68° for −200 kHz.

**A is unchanged by the step** (per-average A, averages 11–30: 1.28–1.31e-3, within 2.5 %), as predicted. The
mean-fit A rises from 1.21e-3 to 1.30e-3 over the five runs; that is the line's wander smearing the mean fringe
(largest in run 1), not the light.

**The sign: k < 0, so θ0 falls when the line falls.** Robust to the drift model. Read back:
- **Every start transient is the line starting high and falling.** First average against the run: +187 kHz after
  the 18 min pause (+6.7 µT equivalent), +45 to +98 kHz after the ~20 s gaps between runs. §S7's +7.5 µT (+210 kHz)
  also followed a long pause.
- **The slow drift is the line falling too**, fast after the pause and slowing: about 300 kHz (~100°) over these
  12 min, an exponential with T ≈ 2.25 min fitting best; §S7's −0.36 µT/min is −10 kHz/min.
- **Warming fits all of it**: D falls with temperature (−74 kHz/K), so 187 kHz ≈ 2.5 K and 300 kHz ≈ 4 K. The diamond
  cools while idle and warms when the sequence runs, more after a longer pause. A field that grows whenever a run
  starts would also fit, but nothing known does that. Still a hypothesis: the ms = +1 line (T026) separates the two,
  and a warm-up should remove the start transient.

**The static detuning, now signed.** With dθ0/dΔ > 0 (Δ = f_line − f_MW), §S8's −170° per revival gives
f_line − f_MW ≡ −1.02 ≡ +1.14 MHz (mod 2.158 MHz), ± ~0.1. So the nearest ¹⁴N lines sit 1.02 MHz below and 1.14 MHz
above the json frequency: the MW is between two hyperfine lines. Which one is the centre still needs an ESR.

**Plots added** (Yona asked to see what is fitted). The checks ran offline: the figures were drawn from these saves
and from §S7's, `testRamseySensitivity` 17/17, and cell 4 ran end to end on the dummy bench.
- **`ramseySensitivity` on a sweep** draws one figure (option `plot`, default on unless `quiet`) for |0>−|1>:
  - the mean fringe with its fit m + A·cos(θ − θ0);
  - θ0 of each average as dB (µT, and degrees on the right axis);
  - A and m of each average.
- **Cell 4** fits every average after the transient, with a quadratic drift (a straight line through the run means
  left ±9° of curvature). Its figure has two panels:
  - θ0 against time, coloured by the step, with the averages it drops shown hollow and the fitted model drawn;
  - θ0 minus the drift against the step, with the fit and the expected ±342 °/MHz.

<a id="S10"></a>
## S10 Where the DC thread stops: field against D is not separated (2026-12-07)

**Yona, 7 Dec: the ms = +1 line will not be measured.** It sits ~210 MHz from the resonator, so it is not worth the
effort ([`docs/decisions.md` §A13](../docs/decisions.md#A13)). The DC result therefore stands as §S7 and §S9 left it:
- **The white floor:** η = 0.12 µT/√Hz.
- **The limit is the line wandering against the MW:** a floor of ~0.45 µT (Allan deviation, 5–80 s), a fall of
  ~10 kHz/min, and start transients of 45–210 kHz.
- **Its sign fits warming through D,** but a field is not excluded.

**On the warm-up that T026 still lists.** §S9 already holds most of the answer:
- The ~20 s gaps between cell 4's runs brought back transients of 45–98 kHz, against 187 kHz after 18 min.
- So a warm-up run before the recording run would shrink the transient but leave half of it or more.
- The warm-up that works is inside the run. This is what dropping the first averages already does: cell 4's
  `skip` = 10, ~50 s, about 4 τ1.
- The slow part (T ≈ 2.25 min) outlasts that.

<a id="S11"></a>
## S11 Would an echo make a sensitivity measurement? A rough estimate (2026-12-07)

Yona's question, to decide after the decoupling work ([`notes/decoupling.md` §D4](decoupling.md#D4)). My reading;
none of it is measured.

**What it measures is different.** An echo refocuses anything static or slow over its evolution. That covers a DC
field, and also the line's wander that limits the Ramsey (§S7, §S9). So it measures an AC field at a frequency set
by the sequence:
- a Hahn echo near f = 1/(2τ);
- XY8 near f = 1/(4τ).

It does not answer [`docs/requirements.md` §R7](../docs/requirements.md#R7) (DC). It would be a new requirement: the
AC sensitivity, and how it improves with the pulse count, which is the project's own figure of merit (Pham's thesis,
ch. 6, sensitivity against the number of pulses).

**τ is tied to the ¹³C revivals:** τ = k/f_L = 24.6, 49.2 µs at 38 G.
- A Hahn echo at τ = 24.6 µs senses ~20 kHz.
- XY8-8 at the same τ senses ~10 kHz.
- Changing B moves both.

**A rough white floor**, scaled from the Ramsey's measured 0.12 µT/√Hz:
- **Phase per µT:** 4γ·T for a sine field locked to the sequence (T the total evolution), against 2πγ·τ_eff for the
  Ramsey. That is ×33 for a Hahn echo (T = 49.2 µs) and ×264 for XY8-8 (T = 394 µs).
- **Signal amplitude:** the 7 Dec data's coherence, against the Ramsey's A = 1.24e-3. That is ×3.6 at the Hahn first
  revival and ×1.9 at the XY8 first revival.
- **Repeat time:** the extra evolution in both halves lengthens it from ~188 µs to ~284 and ~974 µs, a cost of ×1.23
  and ×2.28.
- **Result:** about **1.2 nT/√Hz (Hahn, 20 kHz)** and **0.55 nT/√Hz (XY8-8, 10 kHz)**. That is ~100–200× the DC
  white floor.
- **Assumed:** the same light, readout and walk overhead; a field optimally phased.

**What would make it worth doing:**
- **The question it answers:** whether the θ0 noise per average reaches that floor once the wander is refocused.
- **Expected before data:** within ~×2, unless the MW or AWG phase, or something fast on the line, limits it.
- **Cost:** a class like `AWGExpRamseyPhase` on `AWGExpEcho`, sweeping the last π/2's phase. `ramseySensitivity`
  could analyse it with the AC conversion.
- **A null control comes for free:** a detuning step must NOT move the echo's θ0, since a static shift is refocused.
  This is the opposite of §S9.
- **The positive control needs hardware:** a known AC field, from a coil driven in step with the sequence. Yona's
  call.

<a id="S12"></a>
## S12 The Ramsey thread closed with a findings report; what an AC test would need (2026-12-07)

**Yona asked whether the Ramsey work is finished, and for a report of the findings.** The report is
`notes/sensitivity-report.md`, a copy of a Claude Doc (private until Yona shares it). My answer: the DC number needs
no further run. Three optional runs settle the open questions; none changes the number:
- **A lower heat load,** cell 1 at about half the green power, for warming against a field. If warming, the start
  transient and the drift shrink about in proportion; a field would not care. New, filed under T026.
- **Walk, classic, walk** (T024).
- **A coil step** (T026, [`docs/decisions.md` §A12](../docs/decisions.md#A12)).

**Can setup 7 make an AC field?** Yona thought not, for T032. The code agrees for the coils:
- **The coils run on three Keysight E3632A supplies** (`setupInfo.json`, Helmholtz X, Y, Z on COM7, COM9, COM5),
  driven by `powerSupply_E3632A` with `APPL` over RS-232. There is no list or waveform mode: DC steps only, at best a
  few per second (an estimate), slower with the coils' inductance.
- **Upstream's AC experiments** (`ExpEchoNpulseWithACMagnetic`, `AWGsensingACfield`) use a separate Rigol generator
  in burst mode, on another setup. Setup 7 has none, and those classes predate the engine.
- **The AWG cannot drive the coils:** both its channels feed the resonator.

**Two routes remain:**
- **A virtual AC field, in software.** The AWG70002A writes each pulse as cos(ωt − φ). A field B(t) can be emulated by
  adding Φ(t_k) = 2πγ∫B dt to pulse k's phase: exact for short pulses, since the free evolution's z rotations pass
  through each pulse as a phase shift. It tests the sequence's filter and the readout scale, not that a real field
  reaches the spins. It would be a new opt-in experiment on the engine. It is not the Ramsey's virtual-detuning
  ramp that was removed (CLAUDE.md §6.3).
- **A small coil on a free Pulse Streamer channel** (1 or 3, unassigned in `setupInfo.json`). It gives a square wave
  locked to the sequence; 20 mA in one turn of 2 mm radius is ~6 µT at its centre. The resonator's metal may screen
  10–20 kHz. Hardware, so Yona's call.

<a id="S13"></a>
## S13 A virtual AC field for the echo: design and expected results (2026-12-07)

Yona, 7 Dec: "Yes, build it" (the virtual AC field of §S12). Design below; nothing is measured yet.

**The idea.** In the frame of the MW, a field B(t) along the NV axis shifts the line by δ(t) = γ·B(t), and the spin
gains a phase Φ(t) = 2π∫δ dt between pulses. For pulses short against the free evolution this is exactly the same as
shifting the carrier phase of each pulse k by Φ(t_k): the free evolution's z rotations pass through every pulse as
a phase shift, and the one left after the last pulse does not change the populations. The AWG writes every pulse's
carrier itself, so the field costs no hardware.

**The sign,** from §S9. `AWGExpRamseyPhase` writes its readout pulse as cos(ωt − phase + θ), and θ0 rises when the
line rises (dθ0/dΔ > 0). So a line raised by δ(t) is emulated by cos(ωt − phase − Φ(t_k)) on pulse k. A positive
virtual B raises the line by γB; which real field direction that is was not needed and is not claimed.

**The experiment: `AWGExpEchoVirtualAC`,** a subclass of `AWGExpEcho` (same pulse sequence, gate and readout halves;
built as a copy instead, §S14):
- **Fixed τ** (one value, at a ¹³C revival), and a sweep of the virtual amplitude `acAmplitudes` (µT).
- The field is B·cos(2πf·t + φ), with t = 0 at the end of the first π/2 pulse:
  - `acFrequency` in kHz, empty by default, which means matched: f = 1/(4τ);
  - `acPhase` in degrees, 0 by default.
- **Pulse times:** the π pulses at (2k − 1)τ, the last π/2 at 2Nτ, from the block as the echo builds it.
- **Per point:** its own π pulses and last π/2, shifted by Φ(t_k); identical waveforms are built once. With the
  matched cosine only ±Φ0 occur, so at most four π waveforms per point and output.
- **τ snapping:** τ is snapped up to whole MW periods divisible into steps of at most 0.5 µs, by under 20 ns. The
  echo's own snap would move a single τ by up to 0.5 µs.

**The conversion.** The echo's phase is ϕ = 2πγ·B·∫ s(t) cos(2πft + φ) dt, where s(t) = ±1 flips at each π pulse.
For the matched cosine that is κ = 4γT radians per µT, with T = 2Nτ. The class computes κ for any f and φ
(`radPerUT`).

**Expected before data, XY8-8 at τ = 24.61 µs** (T = 393.8 µs, f = 10.16 kHz):
- **Conversion:** κ = 44.2 rad/µT, so the fringe repeats every 0.142 µT. A fit with κ free must find it within a
  few %; the finite pulses (36 ns against 49 µs) change it by ~1e-3.
- **Fringe amplitude:** on |0>−|1>, the echo's coherence at the revival, ~2.5e-3 (7 Dec: 0.46 of ~5.5e-3).
- **Symmetry:** S(B) even in B, with its extremum at B = 0 (θ0 ≈ 0 or 180°).
- **Null control:** with `acPhase` = 90° (a sine), κ = 0 for any number of pulses, so the trace must be flat.
- **Noise:** the line's slow wander (the Ramsey's limit) is refocused, so θ0 per average should scatter near its
  white level. η_AC ≈ 0.55 nT/√Hz (§S11) within ×2, unless something fast on the line or in the MW phase limits it.
- **Hahn at the same τ:** κ = 5.52 rad/µT (period 1.14 µT), and η ≈ 1.2 nT/√Hz.

**Its limits.** It tests the sequence's filter, its timing and the readout scale, and gives an AC sensitivity
against a known signal. It does not show that a real field reaches the spins, nor what the resonator's metal does
to one.

<a id="S14"></a>
## S14 The virtual AC field built and checked offline; what the lab run should show (2026-12-07)

Built as §S13 designed it, except in two points. Everything below is offline on the lab PC, on the simulated AWG and
detector: a claim about the code, not the setup.

**What differs from S13:**
- **Not a subclass.** MATLAB will not let a subclass give itself its own `NAME` (a constant `AWGExpEcho` defines),
  and the window, the saves and the experiment list find experiments by `NAME`. So `AWGExpEchoVirtualAC` subclasses
  the engine, as `AWGExpRamseyPhase` does, and copies the echo's pulse sequence for one τ. `AWGExpEcho` is unchanged.
- **The finite pulses:** S13 expected them to move κ by ~1e-3. The emulation error is smaller still, 1e-4: the real
  field also turns the spins during the π pulses, the virtual one does not. But the pulses on a detuned line lower κ,
  for a real field and the virtual one alike:

  | the line | κ / radPerUT (simulated) |
  |---|---|
  | on resonance | 1.000 |
  | 1 MHz off | 0.992 |
  | averaged over the three ¹⁴N lines, MW on the middle one | 0.973 |

  So the lab's fit should give 0.97–1.00 of the prediction. This simulation has square pulses, a Rabi of 13.6 MHz, and
  no spread of Rabi frequencies across the ensemble.

**The class** (`src/Experiment/Experiments/AWGExpEchoVirtualAC.m`):
- **τ snapping:** τ becomes k zero steps of m MW periods each, with m at most 0.5 µs. That moves τ up by under k
  periods: 24.61 µs moves by under 18 ns.
- **Static methods,** which need no hardware:
  - `virtualPhases` gives Φ at each pulse;
  - `radPerUT` gives κ.
- **The top axis** shows κB in degrees.

**The analysis** (`Setup 7/functions/sensitivity/virtualAcAnalysis.m`):
- κ is fitted free on each projection.
- The null control reports the amplitude at the tuned κ.
- η comes from `ramseySensitivity` on θ = κB, which now takes an optional `radPerUT`.
- `dB` is signed as the fringe phase's shift, so an extra field b reads as −b.

**Checks, offline on the lab PC.** `testVirtualAc` 12/12 (new), a two-level simulation:
- **Its convention** gives §S9's sign: θ0 rises by 2πDτ.
- **A real field, integrated numerically, against the class's virtual phases:** the same populations to 5e-14
  (instantaneous pulses), with and without a 2.16 MHz detuning, tuned, a sine and an untuned field.
- **`radPerUT`** equals the simulated fringe to 1e-6; 4γT exactly for the tuned cosine.
- **The null control:** the sine is flat.
- **On synthetic data,** κ comes back within its error (0.3 %), and a known field per average comes back in µT.

On the simulated AWG (`testAwgClasses` 19/19, two new tests):
- **Walk equals classic** to 1e-12.
- **A rebuild** keeps the snapped τ.
- **At B = 0 it uploads `AWGExpEcho`'s own waveforms.** Its repeat is the echo's, apart from the gate.
- **Read back from the upload,** each π pulse's and the last π/2's carrier sits at −Φ_k to 1e-4 rad.

**A dry run** of the script's cells 1 and 2 on the simulated AWG:
- τ became 24.620390 µs.
- The repeat is 1616.7 µs: ~66 s of sequence per average.
- 175 waveforms for 41 amplitudes on two outputs.
- The top axis spans ±380°.
- Cell 2 is recognised as the null control.
- `virtualAcAnalysis` runs on the live object. The simulated detector has no spins, so it shows no fringe.

**The bench, before and after:** driver 11/11, engine 11/11; classes 17/17, then 19/19 with the two new tests.
Goldens are 11/12 both times, with identical output: `t1` differs from its golden already on `main` (T025).

**Seen on the way:** `AWGExpEcho` cannot run a single τ. Its top axis (`ExpParamDoubleVector`) refuses a scalar, so
the run fails in `sweepAxis`. This was already the case and was not changed; a single τ has never been asked of it.

**The lab run** (T035) is `Setup 7/experiments/runScriptEchoVirtualAC.m`.

| cell | what it runs | what it should show |
|---|---|---|
| 1 | XY8-8 at τ = 24.61 µs, 41 amplitudes over ±0.15 µT, 10 averages × 1000 repeats (~15 min) | κ 0.97–1.00 of 44.1 rad/µT; a fringe of ~2.5e-3 on \|0>−\|1>, even in B; η ≈ 0.55 nT/√Hz within ×2 |
| 2 | the same with `acPhase` = 90° | a flat trace |
| 3 (optional) | Hahn | κ 5.52 rad/µT, η ≈ 1.2 nT/√Hz |

<a id="S15"></a>
## S15 The virtual AC run: Hahn κ exact, XY8-8 κ 0.82 and lopsided; η ≈ 0.5 nT/√Hz short-term (2026-12-10)

**The runs** (lab PC, 8 Dec, `runScriptEchoVirtualAC` in a fresh MATLAB; autosaves `AWG Echo Virtual AC_20261208_*`):
- **Cell 1** (`_135151`): XY8-8, 10 averages × 1000 repeats.
- **Cell 2** (`_140906`): the null control, 5 averages.
- **Cell 3** (`_151033`): Hahn, 10 averages, started an hour after cell 2.

The settings for all three: τ snapped to 24.6187 µs, MW 2762.13 MHz, π 34.9 ns, π/2 18.3 ns. Walk retries: 0, except
2 in cell 1's last average (a socket timeout, then a digitizer timeout), both recovered.

**Against §S14's expectations** (|0>−|1>; `virtualAcAnalysis`):

| | expected | measured |
|---|---|---|
| Hahn κ | 5.52 rad/µT | 5.521: **ratio 1.0003 ± 0.0003**, a clean sinusoid, b/a 0.10 |
| null control | flat | amplitude 1.5e-5 ± 0.9e-5 at the tuned κ, against fringes of 2e-3 ✓ |
| XY8-8 κ | 0.97–1.00 of 44.16 rad/µT | 36.26 ± 0.45: **ratio 0.821 ± 0.010** ✗ |
| XY8-8 fringe | ~2.5e-3, even in B | 2.1e-3, **b/a −0.37** (−20° of fringe phase) ✗ |
| XY8-8 η | 0.55 nT/√Hz within ×2 | white 0.37, short-term (lag-1) 0.54, over the run 1.62 (with the fitted κ) |
| Hahn η | 1.2 nT/√Hz | white 0.44, short-term 0.90, over the run 2.31 |

**The Hahn run is the positive control, and it passes.** The class's phases, the AWG upload and the analysis carry
κ to 3e-4.

**XY8-8's fringe is not a sinusoid.** This is systematic: averages 1–5 and 6–10 give κ 0.818 and 0.824, b/a −0.38
and −0.37. The fit's residuals are 3.7e-4 against a point error of 1e-5. The half-periods are 0.073, 0.091 and
0.086 µT against an ideal 0.071, so the response is slowest near B = 0. The amplitude is lopsided: the minimum is
−1.3e-3 at B < 0 and −2.3e-3 at B > 0.

**Why, as far as it goes:**
- **A real field would do the same.** Moving a field into the pulse phases is exact for any pulse angle and detuning;
  only the field during the 35 ns pulses is left out (1e-4, §S14). So this is how XY8-8 with these pulses responds
  to a 10 kHz field, not an artefact of the emulation.
- **What the tuned field does to the pulses:** the π pulses alternate +δ, −δ about their axes (δ = γB/f, 24° at
  0.15 µT), so neighbouring X and Y axes sit 90° − 2δ apart instead of 90°. That breaks the error compensation XY8
  relies on, differently for +B and −B. With ideal pulses κ is exact for any axes, so a deficit needs pulse errors.
- **A two-level simulation** (`Setup 7/analysis/sensitivity/simVirtualAcPulseErrors.m`, which regenerates this table in a few
  minutes) used square pulses as measured, the three ¹⁴N lines at Δ + {−2.16, 0, 2.16} MHz, and a Rabi factor
  1 + ε, ε ~ N(ε0, σ):

  | Δ (MHz) | ε0 | σ | XY8-8 κ/κpred | b/a |
  |---|---|---|---|---|
  | 0 | 0 | 0–0.2 | 0.97–0.89 | 0 to −0.04 |
  | 0.5–1 | 0 | 0–0.2 | 0.98–0.87 | −0.07 to −0.13 |
  | 0–1 | ±0.08–0.15 | 0.1 | 0.93–0.85 | −0.01 to −0.10 |

  Hahn stays within 1.6 % of 1 in every case (measured: 3e-4). So pulse errors give the direction and most of the κ
  deficit, with errors of 10–20 %. They do not give the lopsidedness: b/a −0.37 is 3× the largest simulated. Something
  odd in the phase is missing from the model, for example phase transients from the resonator (the MW sits near its
  dip) or an amplitude that depends on the carrier's phase. Not tested.

**The light: a quiet day, not a gain from the echo.**
- **Per-shot noise on one half** was 2.7–3.5e-4 in these runs, at the same reference (0.031–0.033 V) and the same
  windows (3.15 µs) as the 6 Dec Ramsey runs, which had 0.9–1.0e-3.
- **It is not field noise:** in the Ramsey runs it is flat across the fringe (±4 %, no correlation with the slope).
- **The Ramsey runs themselves switch between levels** at identical settings: 4.0e-4 on 2 Dec at 21:53 and 21:58,
  then 1.05–1.3e-3 from 22:06; 0.7–1.0e-3 on 6 Dec.
- So the light or detector noise has a quiet and a noisy state. §S11 scaled from the noisy one, which is why Hahn
  beat its 1.2 nT/√Hz by 2.7×. What switches is not known (T037).

**The repeat is longer than §S11 assumed:** 1760 µs (XY8-8) and 382 µs (Hahn), against ~974 and ~284. With
`balancedSequence = 1` the reference half also waits the whole pulse train in the dark, so a repeat holds four gates
of T, not two. That costs √1.8 in η for XY8-8. It is a setting, not a fault.

**Over the run, a slow phase drift dominates:** θ0 moves by 1.2° (XY8-8) and 0.6° (Hahn) over the run, mostly
monotonically. Hahn also has a start transient in its first three averages. Its source is not known: the line's
wander is refocused, so a slow change in the pulses (heating of the resonator or amplifier) is a candidate.
Detrended, the per-average scatter is 1.4× (XY8-8) and 2.8× (Hahn) the white level.

**η needs the fitted κ** (T038, done the same day). `virtualAcAnalysis` now also runs `ramseySensitivity` on
θ = κfit·B with radPerUT = κfit, so each average's fringe is fitted with the period it has (`out.fit(k).sens`).
- **Scaling the predicted-κ η by κpred/κfit is wrong.** A first version of this section did that and gave XY8-8
  white 0.50, short-term 0.64 and 1.81 over the run. With the predicted κ, each average's fringe is fitted with the
  wrong period, which biases both its amplitude and its phase.
- **`testVirtualAc` 6b** (13/13) shows the size of it: on a fringe at 0.8 κpred, the field per average reads 0.876 of
  the truth with the predicted κ, not 0.8, and 1.02 with the fitted κ.
- **For Hahn the two agree** (κfit = κpred).

**Where this leaves T032's question:**
- **XY8-8 at 10 kHz:** η ≈ 0.37 nT/√Hz white and ≈ 0.5 short-term (lag-1 0.54, detrended 0.51), ~300× better
  than the DC white floor (0.12 µT/√Hz).
- **Over ~15 min** the slow drift raises it to ~1.6.
- **The calibration of a real field** needs the measured κ, not 4γT, and the response is not linear across
  ±0.15 µT.
