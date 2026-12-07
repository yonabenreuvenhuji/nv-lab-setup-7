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
