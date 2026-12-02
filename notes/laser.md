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
