# The green laser's AOM and its RF chain

Ids are `L1`, `L2`, … (`notes/README.md`).

---

<a id="L1"></a>
## L1 What the AOM gets, and whether it is at full efficiency (2026-12-02)

**The chain.** NI-DAQ `dev1/ao0` (`setupInfo.json`: `lasers[0].aomControl`, `minVal` −0.6, `maxVal` 0 V) → the
analogue modulation input of one channel of a MOGLabs/Santec QRF, in AM mode → QRF RF output → Mini-Circuits
ZHL-03-5WF+ → AOM, AA Opto-Electronic MQ180-A0,25-VIS. The Pulse Streamer's `greenLaser` line gates the QRF's TTL input.

**The slider was volts all along, labelled `%`.** `AomNiDaqControlled` (and `AomDoubleNiDaqControlled`) passed
`NiDaq.UNITS` as the 4th argument of `LaserPartAbstract`, which is the calibration-function slot, so `units` fell back
to `'%'`. Nothing converts the number: the slider value is the voltage written to `ao0`. Fixed by passing it 5th
(uncommitted at the time of writing, see the report of this date).

**How the QRF uses the voltage** (QRF manual v1.0.0, Rev5 hardware, sections 4.1 and 4.2): the 12-bit, ±1 V input is multiplied by
the AM gain (`GAIN,ch,AM,<%>`, percent of full-scale *amplitude* per +1 V, may be negative) and **added to the
amplitude set by `POW`**, then clipped to [0, `LIMIT`]. So at 0 V the QRF outputs exactly its set `POW`; the DAQ only
ever turns it down. AM is linear in RF amplitude, not in power.

**Datasheet numbers** (read 2 Dec 2026):

| part | figure |
|---|---|
| ZHL-03-5WF+ (rev G) | gain 35.56 dB typ at 180 MHz (30 dB min); P1dB +39.79 dBm typ at 180 MHz (+36 min); **input +10 dBm max, no damage**; do not run into an open load |
| MQ180-A0,25-VIS (AA datasheet d324) | 180 MHz, 440–670 nm, efficiency >80 %, **max RF power 4 W (+36 dBm)**, 50 Ω, VSWR <1.2. AA's web listing says "RF power < 2W"; the datasheet's 4 W is taken as the rating. The power for peak efficiency is not given |
| QRF (Santec datasheet 2026) | output 0 to +36 dBm per channel (with the optional amplifiers), 10–200 MHz, analogue input ±1 V, 100 kHz |

So **power at the AOM at 0 V = QRF set `POW` + 35.6 dB − cable loss.** For example −3 dBm on the QRF gives about
+32.5 dBm, 1.8 W; 0 dBm gives about 3.6 W, near the AOM's 4 W maximum. The QRF's own `POW` was not read: the QRF has
no USB link to the lab PC (the FTDI quad there serves the three E3632A supplies and a spare COM4) and is not on its
network. Its front panel shows each channel's frequency and dBm.

**Is the AOM at its peak? Yes, as of 23 Nov 2026.** The level-0 `calibLaserSaturation` curves (fluorescence over
reference, against AOM volts), read by eye off the saved SVGs and fitted with the model the two facts above give,
`F = Fmax · sin²(π/2 · (V − Vc)/W)`:

| run | cutoff Vc | AOM peak | at 0 V | light at 0 V |
|---|---|---|---|---|
| 2026-08-16 | −0.53 V | −0.117 V | 2.2 dB over the optimum | 81 % of max |
| 2026-11-03 | −0.52 V | +0.001 V | at the optimum | 100 % |
| 2026-11-23 | −0.51 V | −0.001 V | at the optimum (±0.4 dB) | ≥99 % |

The fit's rms is 0.01 on the November runs; forcing the peak 0.025 V either side of 0 triples it, so the peak is at
0 V to about ±0.025 V, ±0.4 dB. In August the AOM was overdriven and lost 19 % at 0 V; between 16 Aug and 3 Nov the
RF chain's gain at 0 V dropped by about 2.2 dB (most likely the QRF `POW` was turned down; not known). Points were read
off the plots to about ±0.03, and the NV response is linear over this range (the top panels), so fluorescence tracks
the light.

**Open:** the absolute power (needs the QRF's `POW`, `GAIN AM` and `LIMIT` for that channel, from its display or
remote interface); whether `LIMIT` is set low enough to protect the amplifier's +10 dBm input.

<a id="L2"></a>
## L2 The QRF says 23.7 dBm, which the curve rules out at the amplifier's input (2026-12-02)

The user read the AOM's QRF channel: **180.0 MHz, 23.7 dBm**, and does not trust it. Taken at face value, it is
13.7 dB over the ZHL-03-5WF+'s +10 dBm no-damage input, and 23.7 + 35.6 dB would saturate the amplifier
(P1dB ≈ +39.8 dBm) for every slider value above about −0.46 V, so the light would be flat from there on. The level-0
curves instead rise steadily from −0.45 V to 0 V (§L1). So 23.7 dBm does not reach the amplifier as a linear input:
either there is attenuation between them (not known), the QRF does not output what it shows, or the amplifier no
longer amplifies normally (it might be damaged, and the 2.2 dB drop between 16 Aug and 3 Nov would fit, but nothing
shows it). Not known which one; only a measurement of the RF tells.

**Planned test, prediction stated first.** Run `calibLaserSaturation(-0.6:0.05:0, 0.1, 4)` in the MATLAB that holds the
main window: it steps the AOM voltage in random order and reads the fluorescence and the laser monitor, with a
reference point between steps. Then lower the QRF by 3.0 dB (to 20.7 dBm) and run it again. Expected, if the QRF's
dBm reading scales its real output and the chain is linear up to the AOM: the curve moves right without changing
shape, with the cutoff at −0.51 × 10^(−3/20) ≈ **−0.36 V** and the light at 0 V at about **80 %** of the first run
(the first run's value at −0.15 V). A cutoff that does not move by that ratio means the QRF's power setting does not
change its output as displayed. Lowering the power is safe; raising it is not (the amplifier's input, the AOM's 4 W).

<a id="L3"></a>
## L3 Result: the QRF's 3 dB step is a real 3 dB, and the chain is linear (lab, 2026-12-02)

Two `calibLaserSaturation(-0.6:0.05:0, 0.1, 4)` runs on the lab PC, saved as `C:\lab\aomTest_23p7dBm.mat` and
`C:\lab\aomTest_20p7dBm.mat` (not in the repo). Raw dark-subtracted fluorescence (mV):

| AOM (V) | −0.45 | −0.40 | −0.35 | −0.30 | −0.25 | −0.20 | −0.15 | −0.10 | −0.05 | 0 |
|---|---|---|---|---|---|---|---|---|---|---|
| 23.7 dBm | 1.00 | 3.60 | 7.15 | 11.61 | 16.34 | 20.79 | 24.86 | 28.04 | 30.31 | 31.14 |
| 20.7 dBm | −0.15 | −0.25 | −0.25 | 0.74 | 3.42 | 7.12 | 11.26 | 15.94 | 20.50 | 24.53 |

**As predicted in §L2.** The second curve is the first moved right by 0.15 V. The sin² fit puts the cutoff at −0.515 V
and −0.362 V (rms 0.10 and 0.19 mV), an amplitude ratio of 0.703, **−3.06 dB for a −3.00 dB step on the display**. The
light at 0 V fell to 78.8 % (predicted 80 %). So the QRF's output follows its displayed power in relative terms, and
nothing between it and the AOM compresses at 23.7 dBm. At 23.7 dBm, 0 V is at the AOM's peak (−0.02 dB, 100 %).

**What it does not say:** the absolute power. A linear chain at 23.7 dBm rules out 23.7 dBm reaching a ZHL-03-5WF+
that has 35.6 dB of gain (it would be compressed hard, §L2), so there is attenuation between them, the QRF's absolute
calibration is off by a constant, or the amplifier's gain is far below its specification. Only an RF measurement or a
look at the cabling separates these.

**Seen on the way:**
- The `fl/ref` column looks wildly different between the runs (2.7 vs 32 at 0 V): an artefact. The reference point
  is fixed at mid-range, −0.3 V, which in the 20.7 dBm run sits at the cutoff, so the reference fell from 11.5 to
  0.8 mV and the ratio was inflated 14×. The raw fluorescence is the comparison to use.
- The laser monitor (digitizer input 2) clips at 199.7 mV: in the 23.7 dBm run it reads the same from −0.1 to 0 V. It
  cannot measure the green near full power at its present range; the 23 Nov top panel stops at 0.2 V for the same
  reason.

<a id="L4"></a>
## L4 What the QRF would be set to with no loss before the amplifier (2026-12-02)

QRF setting = power wanted at the AOM − 35.6 dB (ZHL-03-5WF+ gain at 180 MHz), assuming lossless cables. The AOM's
datasheet gives no drive power for peak efficiency, only the 4 W maximum; AA's web listing says "RF power < 2W". So:
2 W (+33.0 dBm) → **−2.6 dBm**; 1 W (+30.0 dBm) → −5.6 dBm; the 4 W maximum (+36.0 dBm) → **+0.4 dBm**, which is
therefore the ceiling for the QRF's `LIMIT` in that case. The amplifier's own +10 dBm input limit is never the binding
one. The 23.7 dBm on the QRF is 21–29 dB above these, which is the size of the loss or discrepancy §L3 cannot place.
The exact optimum is on AA's test sheet for the unit, if it came with one.

<a id="L5"></a>
## L5 The missing loss is a 20 dB attenuator; nominally the AOM gets about 8 W (2026-12-02)

**Found by the user:** a Mini-Circuits VAT-20W2+ (20 dB, 2 W, DC–6 GHz; "1346" on it, read as a lot or date code)
between the QRF and the ZHL-03-5WF+. So the chain at slider 0 V, by the displays and datasheets, cable losses ignored:

| point | power |
|---|---|
| QRF output (display) | +23.7 dBm, 0.23 W (attenuator rated 2 W: fine) |
| amplifier input | +3.7 dBm (limit +10 dBm: fine) |
| amplifier output = AOM input | +39.3 dBm, **8.4 W** |

That is about 3.3 dB over the AOM's 4 W maximum, and 0.5 dB under the amplifier's typical 1 dB compression point
(+39.8 dBm; the guaranteed minimum is +36 dBm, 4 W), so the real output is somewhat lower: about +39 dBm, near 8 W, for
a typical unit, or as little as +36–37 dBm, 4–5 W, for one at the minimum. Not measured.

**Correction to §L3** (same day). The 3 dB step does **not** show that the chain is linear. The cutoff voltage is
where the QRF's own amplitude reaches zero, `−POW amplitude / AM gain`, set inside the QRF; and the light depends
on that amplitude alone whether or not the amplifier compresses, so a pure shift of the curve is expected either way.
What §L3 shows is only that the QRF's amplitude changes by the displayed 3 dB against its own AM gain. Likewise the
flat top at 0 V (§L1) can be the AOM's efficiency peak, the amplifier saturating, or both: the light data cannot tell
them apart. The August curve, which fell past its maximum, shows the AOM's own peak was within reach then.

**What would settle it:** measure the RF. At the amplifier input (after the attenuator, +3.7 dBm expected, safe for a
50 Ω scope input), and at the amplifier output through a high-power attenuator rated for at least 10 W (the VAT-20W2+
is 2 W: not usable there) into a power meter or scope. For the AOM's 4 W at most, with a healthy amplifier and this
attenuator, the QRF would be at or below +20.4 dBm (1 W: +14.4 dBm, 2 W: +17.4 dBm).

<a id="L6"></a>
## L6 Option: drive the AOM from the QRF directly, without the amplifier (2026-12-02)

Asked by the user. The QRF manual (v1.0.0, for the QRF241) says each channel has its own 2 W amplifier, "direct
output of up to 2W per channel", default power `LIMIT` +30 dBm; the output tolerates an open circuit but must never be
shorted, and a channel with no load should not be enabled. The datasheet's "0 to +36 dBm" is for the amplified
version; the 041 appears to be the version without (not confirmed: check the model on the unit).

If the unit is a 241: QRF → AOM directly gives up to about 2 W (+33 dBm), the displayed power is the AOM's power less
a cable's fraction of a dB, and `LIMIT` protects the AOM itself. AA's listing ("RF power < 2W") suggests 2 W is
enough for this AOM, but whether its peak lies within 2 W is not known until a slider sweep shows the curve flatten or
turn over before the top. Reflections are not a reason for the amplifier: the AOM's VSWR <1.2 reflects under 1 % of the
power, the QRF tolerates mismatch, and an amplifier does not absorb what comes back at its output. The 20 dB
attenuator is most likely there to keep the QRF's output under the amplifier's +10 dBm input (a guess about the
history, not known).

**Update (2026-12-02):** the label on the back reads **QRF241**, so each channel has its own 2 W amplifier and the
direct connection of §L6 is possible. The front panel's "A02002" is not the model; most likely a serial number.

<a id="L7"></a>
## L7 Could the high drive have damaged anything, and is 0 V really the most power? (2026-12-02)

**Damage, part by part,** at the 23.7 dBm setting (§L5): the QRF works at 0.23 W of its 2 W; the attenuator at 0.23 W
of its 2 W; the amplifier's input at +3.7 dBm of its +10 dBm, and running near compression does not harm a class A
amplifier that has a thermal cut-off. None of these was stressed. **The AOM is the one at risk:** nominally up to
~8 W against its 4 W maximum, which can heat or degrade the transducer and lower the efficiency. The data neither show
nor rule it out. The AOM's peak moved from −0.117 V (16 Aug) to 0 V (3 Nov) in slider terms: that is either the QRF's
power turned down by ~2.2 dB in between, or the AOM needing more drive for the same efficiency, which is what a
degrading transducer or a changed alignment would do. Which one is not known; whoever ran the setup may remember a
change to the QRF.

**Checks for the AOM:** (1) diffraction efficiency with an optical power meter: first-order power at the peak drive
over the transmitted power with the RF off; the datasheet says >80 % for this model; well below that with the Bragg
angle optimised points at damage. (2) Whether the housing runs hot at the present drive (rated +10 to +40 °C).
(3) The diffracted spot's shape: a distorted spot that worsens with drive points at thermal effects.

**Is 0 V the most power?** Within the slider's range, yes, by three independent pieces: the code writes the slider
value to `ao0` unchanged (no calibration function, §L1); the QRF adds gain × V to the set amplitude (manual section
4.1), so 0 V adds nothing and negative volts take away; and both sweeps of §L3, in random order, gave the most
fluorescence and laser-monitor signal at 0 V and none below −0.51 V. But 0 V is not the QRF's absolute maximum: it
gives exactly the set `POW`. A positive voltage would add more, up to `LIMIT`; the DAQ range just stops at 0. Expected
RF power against the slider, from the cutoff: P(V) = P(0 V) · ((V − Vc)/(−Vc))², Vc ≈ −0.515 V at 23.7 dBm; e.g. −0.25 V
gives −5.8 dB.

**Direct checks of the mapping:** a voltmeter on `ao0` at three slider values (the DAQ writes what the slider says);
the QRF's AM gain from its menu (`GAIN,ch,AM`: positive, about (set amplitude / full scale) / 0.515 V); and, once the
AOM is driven straight from the QRF, its RF output through the VAT-20W2+ (2 W rating, enough for the QRF alone) into a
power meter or a 50 Ω scope while the slider steps, against the formula above.

<a id="L8"></a>
## L8 The splitter and terminator on the DAQ's AOM line (2026-12-02)

Found by the user: `ao0` reaches the QRF's modulation input through a splitter whose other port carries a terminator.
The QRF's analogue input is **5 kΩ**, ±1 V (manual, appendix A), so nothing on this line needs a 50 Ω match: at
these frequencies (DC to 100 kHz) a terminator does no RF job. Possible reasons, none known: a leftover from a scope
that once watched the control voltage; a 50 Ω load to cut pickup on the cable; RF habit. Its effect depends on what
the parts are: a plain tee with 50 Ω asks the DAQ for 12 mA at −0.6 V, more than many NI outputs supply (the device
model behind `dev1` is not in the repo); a resistive splitter divides the voltage. Either way the QRF may see less
than the slider says. Removing them is safe for the QRF (5 kΩ, ±1 V against a −0.6 to 0 V range) and changes
nothing at 0 V, but it can stretch the slider scale: the cutoff, −0.515 V now, would move toward 0 by the same factor.
To see first: a voltmeter at the QRF's input at −0.6, −0.3 and 0 V on the slider; after any change, one sweep
(§L3) to re-find the cutoff, since saved AOM voltages (setup state, calibration outputs) assume the present scale.

<a id="L9"></a>
## L9 Rewired: QRF241 straight to the AOM; its limit stops at 29.7 dBm (2026-12-02)

The user removed the attenuator and the amplifier ([`docs/decisions.md` §A8](../docs/decisions.md#A8)). The QRF lets
`LIMIT` go no higher than **29.7 dBm (0.93 W)** on this channel, although the manual's specification is +33 dBm max.
Not known why: perhaps this unit's calibrated maximum at 180 MHz (DDS output falls toward the 200 MHz top), perhaps an
older hardware revision than the manual's Rev5; the test report shipped with the unit would say.

**Is 0.93 W enough? Prediction before the sweep**, with the QRF at 29.7 dBm and the same optics as the §L3 runs
(31.1 mV fluorescence at 0 V through the old chain at 23.7 dBm):
- AOM peak at or below 0.93 W: the curve flattens or turns over before 0 V, and the fluorescence at 0 V is about
  31 mV.
- AOM peak at 2 W: 0.93 W is 47 % of it, so about 78 % of the light: ~24 mV at 0 V, still rising.
- Clearly above 31 mV: the old chain was driving the AOM past its peak.
Drift between the runs was about 1 %; compare raw fluorescence, not `fl/ref`.

**The slider's range.** The AM gain is a percentage of the full-scale amplitude per volt, so it does not follow `POW`.
At 29.7 dBm the set amplitude is 2.0× that at 23.7 dBm (if the QRF's dBm are right, §L3), and the cutoff moves from
−0.515 V to about **−1.03 V**, past the DAQ's −0.6 V. The slider's bottom then leaves about 22 dBm on, 17 % of the
power, instead of turning the RF off. Doubling the AM gain on the QRF would put the cutoff back at about −0.515 V
(if the splitter of §L8 is still in the line; the factor is in commanded volts either way).

<a id="L10"></a>
## L10 Direct drive at 29.7 dBm gives about a third of the light; the QRF's AM settings (2026-12-02)

**Reading (user, live, not a sweep):** about **10 mV** of fluorescence with the QRF at 29.7 dBm straight into the AOM,
against 31.1 mV through the old chain (§L3). Not yet known: the slider value at the time, and whether the live readout
matches the sweep's dark-subtracted value (the dark is ~0.6 mV, small either way).

**The QRF's settings on that channel:** modulation AM, AM gain **+100 % FS**, FM gain 0 Hz, PM gain 0°, primary
modulation selectable (none / amplitude / frequency / phase). None of them sets the power at 0 V: that is `POW` alone
(§L1). The AM gain sets only the slope. FM must stay at 0, or the slider would shift the frequency and the Bragg
condition with it.

**A cross-check that comes out right:** with +100 % FS per volt, the cutoff at 23.7 dBm, −0.515 V, puts 23.7 dBm at
0.515 of full scale, so full scale is ≈ **29.5 dBm**: the 29.7 dBm cap the QRF imposes (§L9). So the 29.7 dBm cap is
the DDS's full-scale amplitude, and the DAQ's commanded volts reach the QRF nearly undivided (within ~3 %), whatever
the splitter of §L8 is. At 29.7 dBm the cutoff is at −1.0 V, out of the slider's range.

**If the 10 mV holds at 0 V:** 10/31.1 of the light at 0.93 W means, on the sin² curve, 15 % of the AOM's peak power,
so a peak near **6.3 W**, and the old chain at its peak (or below it, if it was the amplifier saturating, and then
higher still). A healthy MQ180-A0,25-VIS is rated to 4 W, so it should not need 6 W. Three explanations, none
checked: the QRF puts out less than it shows; the AOM has degraded (it ran nominally over its rating for months, §L7);
or the two readings are not comparable.

**Checks, in order:** (1) a sweep at 29.7 dBm, `aomTest_direct29p7dBm.mat` (§L9), for a comparable number;
(2) the QRF's real output: through the VAT-20W2+ (fine for ≤2 W) into a 50 Ω scope, expected +9.7 dBm, **≈1.9 V
peak to peak** at 0 V on the slider; (3) the AOM's diffraction efficiency with an optical power meter (§L7).

<a id="L11"></a>
## L11 Diffraction efficiency: 53 % through the old chain (2026-12-02)

**Measured by the user, before rewiring:** first-order power at most **53 %** of the laser power entering the AOM,
with the old chain (QRF 23.7 dBm → 20 dB → ZHL-03-5WF+), slider at its best (0 V). The datasheet says >80 %. The
10 mV read after rewiring (§L10, at 0 V, confirmed) is 0.32 of the 31.1 mV before, and the NV response is linear in
the light (§L1), so direct drive at 0.93 W gives about **17 %** efficiency.

53 % at the best drive does not by itself mean damage. Efficiency below the datasheet's, together with a peak that
needs more RF than expected (§L10: ~6 W), is also what a Bragg angle off its optimum or a beam that is too large or
too divergent for the 0.25 mm aperture would give: both lower the maximum and push the peak to higher RF power. The
datasheet's figure assumes an aligned beam of the right size (its rise time is quoted for a 0.09 mm beam).

**Order of checks:** (1) at direct drive, 0.93 W, slider at 0 V, tilt the AOM for the most first-order power and
measure the efficiency again; check the beam's size at the AOM against the 0.25 mm aperture. If it climbs well above
17 %, alignment or beam size was the limit, and the QRF alone may do. (2) The QRF's output on a scope through the
20 dB attenuator, ≈1.9 Vpp (§L10). (3) If neither explains it, the AOM may have degraded; the old chain with the QRF at
no more than ~20 dBm (≤ 4 W at the AOM) gives the light back in the meantime.

<a id="L12"></a>
## L12 Should 29.7 dBm be enough for a healthy, aligned AOM? (2026-12-02)

Not certainly, but 17 % is far below what it should give. The drive for the peak is not on the datasheet; AA's listing
("RF power < 2W") and the 4 W rating suggest 1–3 W at 532 nm. On the sin² curve, 0.93 W against a peak at 1, 2, 3 or
4 W gives 100, 77, 59 or 47 % of the maximum, so 80, 62, 47 or 38 % efficiency for an AOM that reaches 80 %. Getting
17 % from an 80 % AOM would need its peak at ~10 W, which no 4 W-rated AOM needs. So 0.93 W may fall somewhat short of
the peak, but the shortfall to 17 % is the alignment, the beam, the AOM's health or the QRF's real output (§L11).

<a id="L13"></a>
## L13 About 3 W of green into the AOM: the RF drive and the power-density limit (2026-12-02)

The user: about **3 W of laser** goes into the AOM now. (`CLAUDE.md` §2.2 says about 0.5 W at present; that may be a
different point in the beam, or out of date. Not changed.) The optical power does not change the RF needed for the
peak (the "peak at" of §L12 is RF power); efficiency is independent of the light's power to first order.

**But the density limit matters at 3 W.** The datasheet's maximum is 100 W/mm², read here as peak intensity. For a
round Gaussian beam of 1/e² diameter d, the peak is 8P/(πd²): at 3 W, 191 W/mm² at d = 0.2 mm, 122 at 0.25 mm; it
takes d ≥ 0.28 mm to stay under 100, which no longer fits the 0.25 mm aperture. An elliptical beam fitted to the
0.25 × 1 mm aperture (0.2 × 1 mm: 38 W/mm²) satisfies both. So the beam's size and shape at the AOM decide both the
efficiency and whether it is within the rating; check it (T021).

<a id="L14"></a>
## L14 The focus at the AOM: ~7× over the density limit, and a divergence that costs efficiency (2026-12-02)

**Optics (user):** ~3 W, collimated Gaussian, ~3.3 mm diameter (taken as 1/e²), f = 500 mm lens, AOM at the focus.
Wavelength taken as 532 nm (not stated in the repo).

| quantity | value |
|---|---|
| waist at the AOM | 1/e² diameter **0.10 mm** (radius 51 µm); Rayleigh range 15.6 mm |
| peak intensity | **~725 W/mm²**; mean over the 1/e² disc ~310 W/mm² (datasheet max 100 W/mm²) |
| full beam divergence | **6.6 mrad** (= 3.3 mm / 500 mm) |
| Bragg angle; 0–1 separation | 8.0 mrad; 16.1 mrad (datasheet >13 mrad: consistent) |
| rise time 0.66·d/V | 11 ns (0.20 mm: 22 ns; 0.25 mm: 28 ns) |

**Reading.** The intensity at the focus is 3–7× the datasheet's limit, whichever way it is meant (peak or mean): a
plausible cause of damage to the AOM's coatings or crystal over months. And a tight focus gives a wide spread of
angles, 6.6 mrad, which the sound column can only partly match: that lowers the best efficiency and raises the RF it
takes, which is what §L11 and §L10 saw (53 %; a peak needing ~6 W). This setting suits fast switching (11 ns), which a
photodiode experiment with µs laser pulses does not need.

**What would fit both limits** at 3 W: a beam about 0.2 mm across in the aperture's narrow direction and up to ~1 mm in
the other (elliptical, cylindrical optics; ~38 W/mm² peak at 0.2 × 1 mm), with a 22 ns rise. A round beam cannot do
both at 3 W: it needs d ≥ 0.28 mm for 100 W/mm² peak, larger than the 0.25 mm aperture (with a 1.46 m lens: 0.30 mm;
1.22 m: 0.25 mm, 122 W/mm² peak, 61 mean). Which way the 0.25 mm runs (along the sound, presumably) is to be confirmed
on the drawing or with AA. Look at the AOM's faces (laser off) for marks.

<a id="L15"></a>
## L15 How far to lower the green while the focus stays as it is (2026-12-02)

With the 0.103 mm focus (§L14) the limit of 100 W/mm² is reached at **0.41 W** if the datasheet means peak intensity
(P = 100 · πw0²/2), and at 0.83 W if it means the mean over the 1/e² spot. If the 3.3 mm is a FWHM rather than a 1/e²
diameter, the focus is 0.06 mm and those become 0.14 W and 0.29 W. The conservative figure, **≤ ~0.4 W, better ~0.3 W
for margin**, holds only if the 3.3 mm is 1/e². It must be lowered at the source (or with a waveplate and polarizer
before the lens): the AOM slider sets the RF, not the light that crosses the AOM.

<a id="L16"></a>
## L16 Optics for 5 W through the AOM at full efficiency: a proposal (2026-12-02)

Asked by the user: 5 W, the same collimated 3.3 mm beam (taken as 1/e², 532 nm). Target at the AOM: an elliptical
waist, ~0.2 mm along the sound (the aperture's 0.25 mm, presumably) and ~0.8 mm across (the 1 mm), collimated in the
long axis. Proposal, standard catalogue focal lengths, not built or checked in the lab:

1. **Galilean telescope ×4:** +200 mm then −50 mm spherical, 150 mm apart. 3.3 → 0.83 mm, collimated, no internal
   focus (wanted at 5 W).
2. **Cylindrical f = +250 mm**, focusing only the sound direction, the AOM at its focus: waist 0.205 × 0.83 mm.
3. After the AOM: an iris or D-mirror on the first order (16 mrad separation: 4 mm apart 250 mm on), then the mirror
   image (cylindrical +250 mm, then −50/+200) if the beam must be 3.3 mm again.

| at the AOM | value | now (§L14) |
|---|---|---|
| peak intensity at 5 W | **75 W/mm²** (limit 100) | 725 W/mm² at 3 W |
| spread of angles, sound direction | 3.3 mrad | 6.6 mrad |
| clipping by the 0.25 × 1 mm aperture | ~1.5 % per axis | — |
| Rayleigh range (narrow axis) | 62 mm, longer than the crystal | 15.6 mm |
| rise time | 23 ns | 11 ns |

The cylindrical lens's focusing axis must lie in the Bragg plane (the plane the AOM is tilted in). Fused silica lenses
with 532 nm AR coatings at these powers. **Not known:** how large the sound column's own spread is (the transducer's
length is not on the datasheet), so the best beam size along the sound direction, and with it whether 80 % is
reachable, is AA's to say; ask them for the recommended beam at 532 nm. After building: tilt for the most first-order
power, then raise the QRF in steps to find the RF peak.

<a id="L17"></a>
## L17 Back to the old chain, as a stopgap (2026-12-02)

The user returned the AOM's wiring to how it was at the start of the day: QRF241 → VAT-20W2+ (20 dB) → ZHL-03-5WF+ →
AOM, the QRF back at its earlier setting (23.7 dBm, AM gain +100 % FS, as in §L3 and §L10), the optics unchanged
(about 3 W green, the 0.10 mm focus of §L14). One change stays: the **terminator on the splitter of the DAQ's `ao0`
line (§L8) is off**; the user measured before and after and saw no difference, which fits §L10 (the QRF already saw
the commanded volts within ~3 %). Reverses [`docs/decisions.md` §A8](../docs/decisions.md#A8) for now
([§A9](../docs/decisions.md#A9)).

**What this leaves running, known and not fixed:** nominally ~8 W of RF at the AOM against its 4 W rating (§L5), not
measured; and ~725 W/mm² at the focus against 100 W/mm² (§L14). The level-0 curve, the slider's scale and saved AOM
voltages are those of before the rewiring (§L3: cutoff −0.515 V, 53 % efficiency, §L11), so nothing needs
recalibrating for the stopgap itself. Dealing with it properly: the optics first (T021), then the RF drive set to the
AOM's measured peak (T022).

<a id="L18"></a>
## L18 Measuring the green's rise and fall past the photodiode's bandwidth (2026-12-07)

Asked by Yona: the photodiode is too slow to show the laser's edges; can the Pulse Streamer's 1 ns timing get around
it? Nothing was run; this is the reasoning and a plan (T034).

**What is known.**
- **The AOM's expected edge:** 10–90 % ≈ 0.66·d/V ≈ **11 ns** at the present 0.10 mm focus (§L14); about 23 ns with
  the optics T021 proposes (§L16).
- **The photodiode:** DET100A2, junction capacitance ~150 pF and rise time 35 ns at 632 nm (a third-party listing,
  GoPhotonics; Thorlabs' own sheet not read, load not stated). On the digitizer's 50 Ω (inputs 1 and 2 are 50 Ω,
  ±0.2 V in `setupInfo.json`) the RC alone is 7.5 ns, about 17 ns 10–90 %. The digitizer samples every 10 ns; its
  analogue bandwidth is not in the repo.
- **Measured:** level 1 fitted τ = 27 ns on both laser edges (quoted in `detectorMemoryTest`; not in the saved SVGs'
  text). That is the fluorescence photodiode, so it also holds the NVs' ~12 ns fluorescence lifetime. If purely
  exponential it is about 60 ns 10–90 %, slower than both the AOM's and the photodiode's RC expectation: something in
  the chain is slower than expected, and one measurement cannot say what (the QRF's TTL gate, a diffusion tail in the
  photodiode, the digitizer, the NVs, or σ and τ trading off in the fit).
- **`laserRiseFall`** (`Setup 7/experiments/_diagnostics`) already samples the edge every 1 ns by equivalent-time
  sampling (the laser command shifted by k ns against the digitizer trigger), reads the reference photodiode only, and
  fits an erf (σ, the AOM's shape) smoothed into an exponential (τ, an RC's shape). No run of it is recorded.

**What the 1 ns timing buys, and what it does not.** Equivalent-time sampling beats the digitizer's 10 ns sample
spacing, not the photodiode's bandwidth: the photodiode is a low-pass filter, and finer sampling and more averaging
only give its filtered output more exactly. A scan of the laser pulse's length read as integrated signal does not
help either: with a linear detector and an AOM that is linear in its switching, the area grows linearly with the
commanded length whatever the edges look like, so it gives only the difference between the on and off delays.

**Three ways past the bandwidth**, cheapest first:
1. **Change the filter, not the light** (no new equipment). The DET100A2's RC is its junction capacitance times the
   external load. A BNC tee with a 50 Ω terminator **at the photodiode** gives it 25 Ω (terminator ‖ cable) while the
   cable stays matched at the digitizer; two terminators give 16.7 Ω. Run `laserRiseFall` at each load. Prediction: if
   the photodiode's RC dominates, the edge time halves from 50 to 25 Ω; if it barely moves, the photodiode is not the
   limit. With t² ≈ t_rest² + (2.2·R·C)², the intercept of t² against R² is the rest of the chain (AOM, QRF gate,
   digitizer): an upper bound on the AOM. The terminator goes at the photodiode end: at the digitizer end the cable is
   mismatched at both ends and rings with a period of the round trip (~10 ns per metre of cable), the size of the edge.
   The signal halves with the load; there is light to spare.
2. **Fit through a known filter.** The recorded edge is the laser's edge convolved with the detector's response. Once
   that response is pinned (from 1, or from a source known to be faster), fitting erf ⊗ response recovers an edge
   somewhat shorter than the response, as far as the averaged noise allows. `laserRiseFall` has the model; its σ and τ
   separate well only when one of them is pinned.
3. **A faster detector:** a small-area Si photodiode (≲1 mm², ~1 ns) on a pick-off or scattered light. The digitizer's
   analogue bandwidth then becomes the limit. Needs Yona to borrow or buy one.

**The NVs as the detector** (a π pulse stepped across the laser's off edge; light still there repolarizes the flipped
spins and costs contrast, however slow the photodiode) is valid but far too weak here: the cost is about the light
left after the pulse, in full-power nanoseconds, over the repolarization time, `tauPol` = 12.8 µs (level 2,
23 Nov). A few ns over 12.8 µs is ~0.03 % of the contrast. It suits delays, not the shape of an 11 ns edge.
