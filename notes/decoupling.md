# Dynamical decoupling on DNVB1

Ids are `D1`, `D2`, … (`notes/README.md`).

---

<a id="D1"></a>
## D1 XY8 decayed six times sooner than the Hahn echo: the question, and a proposal (2026-12-07)

**The numbers.** These come from the lab PC on 29 Nov, in the first lab run of the rebuilt engine
(`Setup 7/md/AWG_REBUILD.md`, "First lab run"). They used the cells of `runScriptBasicExpAWG`, whose τ counts match the
log's 60 and 94.
- **Hahn echo** (`cycles` 1, τ 1–60 µs): T2 ≈ 224 µs, extrapolated (the sweep ends at 118 µs of evolution). The ¹³C
  revivals come every 49.2 µs of evolution, so B = 38.0 G.
- **XY8** (`cycles` 8, `XYXYYXYX`, τ 1–15 µs, so 16–240 µs of evolution): a stretched decay of 36.5 µs of
  evolution, p = 2.27.

Decoupling should lengthen the coherence as pulses are added. Pham's thesis
(`papers/Linh_thesis_compact_pqprint.pdf`, chs. 6–7) has T2 growing as n^0.54 on one sample. Here 8 pulses shortened
it six-fold, and nothing since has looked at it.

**The 29 Nov log reads it as ¹³C. On the numbers that does not fit** (my reading, from the log, not yet from the
saves):
- At 38 G the ¹³C Larmor frequency is 1.0708 kHz/G × 38 = 40.7 kHz, a period of 24.6 µs. The Hahn revivals at twice
  that, 49.2 µs of evolution, agree.
- XY8, with π pulses 2τ apart, filters at 1/(4τ). It meets ¹³C first at τ = 1/(4 × 40.7 kHz) = 6.1 µs, which is
  98 µs of evolution, and its harmonics fall at longer τ.
- The decay sits at τ ≈ 2.3 µs (36.5/16), before any of them.
- Assumed: the 36.5 µs is on the class's x axis, the evolution 2τ·`cycles`.

**Two candidates that predict different things:**
- **The pulses.** Each π pulse is a little wrong for part of the ensemble, for two reasons:
  - The MW is ~1 MHz from the nearest ¹⁴N line, between two ([`notes/sensitivity.md` §S9](sensitivity.md#S9)), so the
    three lines sit at about −1.0, +1.1 and ±3.2 MHz against Ω ≈ 13.7 MHz.
  - The MW amplitude varies over the volume the wide beam lights.

  Beyond T2* (0.8 µs) the phases between pulses are random across the ensemble. So pulse errors cost contrast with
  the pulse count, about equally at every τ.
- **A noise spectrum.** This could be the spin bath of a dense diamond, or a technical field near 1/(4τ) ≈ 100 kHz.
  The decay depends on τ through the filter. Pham's thesis ch. 7 gives χ(t) ≈ t·S(ω0)/π at ω0 = π/(2τ). Read against
  1/(4τ), −ln C / t is then the spectrum, the same for any pulse count.

**Proposed, in order** (none run yet; Yona chooses, T030):
0. **Reread the 29 Nov Hahn and XY8 saves** (offline, no lab time): the shape of the XY8 decay, any dips, and its
   contrast at τ = 1 µs against the Hahn echo's. Pulse errors would already show there.
1. **CPMG-8 against XY8-8 at the same τ list.** The setting is `pulsePhase` 'Y' against 'XYXYYXYX', with `cycles` 8.
   In `AWGExpEcho` the 'Y' π pulses are 90° from the π/2, which is CPMG. The two have the same filter, but different
   pulse-error compensation: CPMG is the more robust for a known initial state (thesis ch. 6).
   **Expected before data:**
   - the same decay → a noise spectrum;
   - CPMG lasting longer → the pulses.
2. **Then, depending on the answer:**
   - If it is a noise spectrum: XY8 with 8, 16 and 32 pulses, read as a spectrum against 1/(4τ). The ¹³C line at
     τ ≈ 6.1 µs (40.7 kHz) is the positive control, if the signal lasts that long.
   - If it is the pulses: move the MW onto the middle ¹⁴N line and repeat step 1.
3. **The Hahn echo out to its decay** (τ to ~250 µs), for a measured T2.

Steps 1–3 are cells on `AWGExpEcho` as it is: run scripts only, so the golden bench does not apply. Do a dry run on
the dummy bench first, since 32 pulses make long blocks.

<a id="D2"></a>
## D2 Yona's questions: the π pulse about X or Y, and where XY8 sees ¹³C (2026-12-07)

**The pulse axes in `AWGExpEcho`.**
- Both π/2 pulses are about X. `lastRef` is the last one shifted by π, which gives the other projection.
- `pulsePhase` sets the axis of the π pulses only.
- With π/2 about X, the spin lies along ∓Y before the π pulses:
  - a π about Y leaves it there;
  - a π about X turns it to the opposite side.
- So the first readout ends on |1> when the number of X pulses is even. That holds for Hahn 'Y', for CPMG ('Y'
  repeated) and for XY8 (4 X pulses).
- With an odd number of X pulses it ends on |0>, so the class's labels (rows 1–2 |1>, rows 3–4 |0>) are swapped.
- This holds whichever way the rotations turn.

**Yona tried a Hahn echo with 'X'** and saw the same curve with |0> and |1> exchanged, which is this. For a single π
pulse the echo has the same size about either axis; only the pole it returns to changes. `echoFitRobust` takes the
contrast as a magnitude, so the fit is unaffected. For trains the axis matters:
- 'Y' repeated is CPMG: errors do not build up for this starting state.
- 'X' repeated is CP: errors build up from pulse to pulse.
- XY8 alternates the axes, which compensates for any starting state.

**Where XY8 meets ¹³C** (B ≈ 38 G, so f_L ≈ 40.7 kHz; τ is the class's, half the π spacing):
- XY8 gives no Hahn-style revivals. It gives dips where an odd harmonic of its filter, (2k+1)/(4τ), meets f_L:
  τ = (2k+1)/(4 f_L) ≈ 6.1 µs, then 18.4 µs.
- Between them the coherence comes back, fully at τ = 1/(2 f_L) ≈ 12.3 µs, where the spacing 2τ holds one whole
  Larmor period.
- In terms of the Hahn echo's revival τ_H (≈ 24.6 µs, the class's τ): the dip is at τ_H/4 and the refocus at τ_H/2.
- With 8 pulses a dip spans about Δτ/τ ≈ 2/N, so ±0.8 µs at 6.1 µs; steps of 0.15 µs resolve it.
- The run script's τ = 1:0.15:15 covers the first dip and the refocus.
- Past τ ≈ 16 µs the walk's MW gate (16·τ_max with 8 pulses) exceeds the 240 µs that `echoGateTest` checked.
- If the 29 Nov decay repeats (gone by τ ≈ 3–4 µs), nothing will be left at 6.1 µs. That is §D1's question.

<a id="D3"></a>
## D3 Correction to D1 and D2: at 38 G the ¹³C bath alone kills XY8 by τ ≈ 3 µs (2026-12-07)

**What was wrong.** D1 said the 29 Nov ¹³C reading "does not fit", and D2 said XY8 sees ¹³C only as dips at
τ = (2k+1)/(4 f_L), recovering at 12.3 µs. Both used the weak-coupling picture, where every nucleus has hyperfine
A ≪ f_L. At 38 G that is false: f_L is only 40.7 kHz, and an NV has several ¹³C within ~1 nm with A of tens of kHz
or more.

**The model.** `Setup 7/experiments/_diagnostics/xy8C13Model.m` computes the signal per nucleus with the formula of
Taminiau et al. (PRL 109, 137602, 2012; quoted from memory, not checked against the paper):
- a random bath of 1.1 % ¹³C, 0.3–3 nm from the NV, B along the NV axis;
- averaged over 300 NVs;
- no other decoherence.

**Its positive control.** The same model with the Hahn formula (Childress 2006) collapses at τ = 12.3 µs and revives
fully at 24.6 µs, which is what the 29 Nov Hahn run showed (revivals every 49.2 µs of evolution).

**For XY8-8 it gives:**
- **A collapse:** 1/e at τ ≈ 3.1 µs (3.1–3.7 µs as the inner cutoff goes from 0.3 to 0.8 nm), zero by τ ≈ 5 µs.
- **No recovery at 12.3 µs** and no isolated dip at 6.1 µs. Strongly coupled nuclei refocus only when ω_L·τ = 2πk.
- **Full revivals at τ = k/f_L ≈ 24.6 µs** (above half height from 23.8 to 25.4 µs), the same τ as the Hahn revival.

**So.** 29 Nov's 1/e at τ ≈ 2.3 µs (36.5 µs of evolution) is close to the ¹³C collapse alone, and the 29 Nov log's
¹³C reading is the likely one. The rest of the bath would make up the gap.

D1's comparison with the Hahn T2 was unfair. The Hahn T2 is fitted through its revivals, while XY8's sweep stopped
at τ = 15 µs, before its first revival.

**What changes in the plan:**
- **The test is the XY8 revival at τ ≈ 24.6 µs, not CPMG against XY8.** Its height against the Hahn echo's at the
  same evolution says whether the pulses help.
- **Run it as two runs:**
  - τ ≈ 1:0.1:5 for the collapse;
  - τ ≈ 21:0.15:28 for the revival.

  Each keeps the walk's excess gate within the 240 µs that `echoGateTest` checked (16·(28 − 21) = 112 µs). One run
  from 1 to 28 µs would hold the gate open 416 µs past the shortest train; the class only warns about that.
- **CPMG against XY8 is still useful,** but at the revival, not in the collapse.

<a id="D4"></a>
## D4 The 7 Dec runs: XY8 doubles T2; the fit needed a separate collapse width (2026-12-07)

**What ran.** Lab PC, 7 Dec, 13:42–14:32. All runs are `AWG Echo_20261207_*`, at 2762.127 MHz, with 2 averages each:
- **Hahn echo,** τ 1:1:120: once with 'Y' (`134251`) and once with 'X' (`134645`).
- **XY8-8 runs:**
  - 1:0.15:15 (`135644`);
  - 1:0.15:5, at 200 repeats (`135928`) and at 2000 (`140030`);
  - 21:0.15:28, at 2000 (`140319`);
  - 1:0.15:28 (`141148`);
  - the same with a gap between the revivals, up to 52 (`142009`);
  - 1.2:0.3:52 (`142758`).

  200 repeats unless marked. Analysis: `Setup 7/experiments/_diagnostics/echoXY8Analysis.m`.

**Every XY8 run lies on the same curve** (normalised to the Hahn echo at τ = 1 µs). That includes the 1–52 µs run,
whose MW gate stays open 816 µs past its shortest train. So the gate is harmless far beyond the 240 µs `echoGateTest`
checked. §D3's advice to split the sweep into two runs was unnecessary, as Yona found by running it in one.

**The results:**

| | Hahn | XY8-8 |
|---|---|---|
| T2 (µs) | 220 (p = 0.90) | 486 ± 52 (p = 1.06 ± 0.18) |
| coherence at 394 µs of evolution | 0.18 (from its fit) | 0.46 (first revival) |
| coherence at 787 µs | 0.04 | 0.20 (second revival) |
| amplitude at t = 0, against the Hahn echo | 1 | 0.98 |
| ¹³C period, and the field | 49.2 µs of evolution, 38.0 G | 394 µs of evolution (τ = 24.6 µs), 38.0 G |

- **Decoupling works.** Eight pulses double T2: 486 against 220 µs, so T2 ∝ n^0.38. Pham's thesis has n^0.54 on one
  sample.
- **No contrast is lost to the pulses.** The amplitude at t = 0 is 0.98 of the Hahn echo's.
- **A Bloch simulation agrees** (`xy8PulseErrorSim`): XY8 with finite 36 ns π pulses on the three ¹⁴N lines (−1.02,
  +1.14, −3.18 MHz), with a 5 % Rabi spread, keeps 0.99 and varies by under 0.1 % across τ.
- **§D1's question is answered.** The 29 Nov "fast decay" was the first collapse.

**Why the fit missed, and the change** ([`docs/decisions.md` §A14](../docs/decisions.md#A14)).
- `echoFitRobust` drew the collapse at t = 0 and every revival with one Gaussian width. That is right for a Hahn echo,
  whose ¹³C signal is periodic in τ. Under XY8 the collapse is wider than the revivals: 36 against 21 µs of
  evolution.
- With one width the fit gave revivals that were too wide (30 µs) and too low. With p started at 1 it gave
  T2 = 257 µs, p = 0.74; without the start, p went to its bound of 4.
- **The change:** the collapse now has its own width (`wcFrac`), free whenever `cycles` > 1 (`collapseWidth` 'auto').
  Then the fit gives 486 ± 52 µs and p = 1.06 with no start, and the revivals have the right height and width.
- **Checks:** `testEchoFit` 31/31, with t1–t12 printing exactly what they printed before. The new t13 plants this
  shape and catches the single-width miss. `testFitPlots` passes 42/42.
- **Also fixed in passing:** `echoPanels` built the residual panel's title with `'\chi'` and `'\sigma'` in `sprintf`,
  which garbled it.

**Two limits that no model fixes:**
- **One revival does not fix both T2 and p** (the fit header's t12): `141148` sends p to the bound of 4.
- **Revivals with nothing measured between them are ambiguous to a factor of two.** On `142009` a revival could sit
  at τ = 12.3 or 36.9 µs, where no data were taken. The fit then finds Trev = 197 µs ("B = 75.9 G") unless p starts
  at 1. Either sample between the revivals, as `142758` does, or hold the period:
  - `fixed.Trev` = 8 × the Hahn period (49.2 → 394 µs) for XY8-8;
  - 2·cycles·τ_rev in general.

  The revival-only run (`140319`) has no t = 0 and no collapse, so it cannot give an envelope.

**The bumps on the collapse** (Yona's question). Between τ = 1.4 and 3.7 µs the data sit ±3 % (of the t = 0
amplitude) off a smooth Gaussian collapse: up near τ = 1.85 and 3.2 µs, down near 1.4, 2.3 and 3.7 µs.
- **They are spin signal.** The same in all five runs that cover the collapse. Equal and opposite in |0> and |1>
  (correlation −0.96). The sum of the projections is flat to 1e-5 against 9e-5 in the difference.
- **Not pulse errors:** the simulation above gives under 0.1 %.
- **Not the ¹³C continuum model either.** Its collapse is slower than the data's (1/e at τ ≈ 3.1 against ≈ 2.2 µs)
  and shaped differently.
- **Likely:** ¹³C at particular lattice sites near the NV, whose MHz hyperfine couplings give ESEEM-like modulation.
  I have not checked this.
- **Aliasing is possible.** Every run used the same 0.15 µs grid, so a MHz modulation aliased onto that grid would
  repeat exactly too.
- **Predictable in principle,** from the lattice's known hyperfine tensors and B, but not by any model here.
- **Not worth fitting.** The bumps are ±3 % of the amplitude, confined to τ < 4 µs, and T2 rests on the revivals.
  They show up only as a structured residual (lag-1 autocorrelation +0.8).
- **A fine-τ run of the collapse would show whether they are aliased** (T033).

<a id="D5"></a>
## D5 The window draws the echo fit as its figure does; the 2000-repeat XY8 run agrees (2026-12-07)

**Yona's two notes on the experiment window,** after the 2000-repeat run: it drew the envelope around |1> only, and
no revival lines, while `echoFitRobust`'s own figure draws both.
- **The envelope:** `ExpFit.applyShow` drew envelopes around the first visible trace only, a rule of 29 Nov that
  matches the Ramsey figure. The echo's envelopes now carry `everyTrace`, and the window draws those around every
  projection. Ramsey's are unchanged.
- **The revival lines:** the window had no way to draw them. `echoFitRobust` now returns `out.markers` (the revival
  positions inside the sweep) and `ExpFit` draws them as dashed vertical lines. They go with the envelopes switch,
  with their legend entry, and with "Show without the ¹³C revivals".
- Shared code: [`notes/upstream.md` §U4](upstream.md#U4).
- **Checked** on the lab PC with synthetic data in a hidden figure, not yet in the live window:
  `testFitOverlay` 8/8 (new), `testEchoFit` 31/31, `testFitPlots` 42/42.

**The 2000-repeat XY8-8 run** (`AWG Echo_20261207_145846`, τ = 1.2:0.3:52.2 µs, 2000 repeats). One average of two
was saved; the log shows an emergency stop in the second.
- **Fit:** T2 = 472 ± 32 µs, p = 1.02 ± 0.11, period 393.8 µs (B = 37.95 G), revival width 20.8 µs, collapse width
  36.2 µs. The same with and without a start for p.
- **Against the 200-repeat run** (486 ± 52 µs, p 1.06): the same, within the errors.
- **χ²ν = 0.23 and a residual acf of +0.80:** a single average's error bars are generous, and the structure is the
  collapse bumps of D4.
