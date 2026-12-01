# Handoff — Setup 7 experiment windows

Picked up from the previous Claude Code session "Setup 7 performance optimization" (f2d743d2…, 27–30 Nov 2026), after the old account ran out of tokens. Read this file first, then continue from "Where things stand".

## Repo and environment
- Repo: `C:\Users\yonab\projects\nv-lab-setup-7`, branch `setup-7`. MATLAB R2026b and GUI Layout Toolbox are installed on this PC, so MATLAB can run here (`matlab -batch ...`).
- The lab PC is on **R2026b** now, so R2023b compatibility is no longer needed.
- Settings file on the lab PC: `C:\lab\setupInfo.json`.
- **Git:** Yona reviews and commits changes himself. Only commit or push when he explicitly asks.

## Standing preferences (from the old session's memory)
- Graph axis labels put units in **parentheses**, e.g. `frequency (MHz)` and `pulse duration \tau (\mus)`, never `[MHz]`. This covers ExpParameter.label and the ExpPlotStyle label constants.
- The MW resonator dip in Setup 7 ESR sweeps **moves**. It was at ~2820 MHz in older code and was measured at ~2763 MHz on 26 Nov. Never hardcode its position. Detect it from the data, report it as a separate component, and keep it out of the field solve.
- Advanced fit features (starts, limits, fixing parameters, etc.) must stay **opt-in**. Yona likes how the windows work by default, so don't clutter them.

## What was built (already committed and pushed on setup-7)
1. **abef1ed: Experiment window rehaul**
   - New `src/Experiment/ExpFit.m`: per-experiment fit specs for ESR, Rabi, Ramsey, Echo and T1, a fit runner, and the overlay drawing.
   - `Experiment.m` additions:
     - methods `fit(opts, view)`, `clearFit`, `fitOf`, `saveToFile`, `saveStatus`
     - an `autoFit` property ('off' | 'end' | 'average')
     - a raw view, and the events `fitUpdated` and `saveStateChanged`
   - `src/Gui/Experiment/ViewExperimentPlot.m` was rewritten:
     - a fit panel with option controls
     - a Save button with a status pill and a right-click menu
     - a View radio group (normal / alternate / raw)
     - Open In Figure, which calls the robust fitter's own figure
   - New palette in `Setup 7/functions/fitStyle.m`: blue `#3a6fd8`, amber `#e69a1c`, and the fit in brick `#b0302a`.
   - Calibration files (calibB1Rabi, calibAmplitudeDiff, calibMwPair, Helmholtz.m) still hard-code the old colours. Yona knows and hasn't asked to change them.
2. **a9135ff: Parameter dialog, envelopes, interactive plot**
   - Every `*FitRobust.m` accepts the options `start`, `limits` and `fixed`, and returns `out.params`, `out.formula` and `out.envelopesAt`.
   - New `src/Gui/Experiment/ExpFitParams.m`, opened from the "Parameters…" button. It has a table with Value, Fix, Start, Min and Max columns, plus a Hyperfine column for ESR.
   - Show row: Data / Fit / Envelopes checkboxes. Fit works while the experiment is running.
   - The plot is interactive (pan, zoom, data tips, and a custom auto-scale button). Data points have proper labels.
   - ESR hyperfine offers auto / test / force / skip, and `hyperfineLines` picks which lines get the hyperfine fit.
   - Ramsey:
     - Fixed the matrix-multiplication crash with `safeCov`.
     - Added the nested δ = 0 test.
     - Envelopes are drawn as outlines of the slower factor.

## Where things stand: UNCOMMITTED work (30 Nov)
These changes are in the working tree and **not committed**. Yona will review them.

Files: `Setup 7/functions/ramseyFitRobust.m`, `Setup 7/functions/fitStyle.m`, `src/Experiment/ExpFit.m`, `src/Experiment/Experiment.m`, `src/Helper/ExpPlotStyle.m`, `src/Gui/Experiment/ViewExperimentPlot.m`, `Setup 7/experiments/runScriptBasicExpAWG.m`. `src/Experiment/Experiments/AWGExpRamsey.m` was restored to its 57d8e90 version, so it should show no diff against that commit.

What changed:
- **Projection picker hides data too.** Choosing "|1> only" now hides the |0> points as well, and the y axis rescales to what is still visible. A legend click brings the hidden one back.
- **Envelope picker.** A ▾ button next to the Envelopes checkbox opens a ticked list of envelopes, each with its own style:
  - decay: slate, dashed
  - hyperfine beat: brick, dash-dot
  - detuning: violet, dotted, off by default

  The menu also has Decay only, Frequencies only, All and Defaults. Choices survive refits and new averages. Envelopes have stable keys and defaults in ExpFit.
- **Missing envelopes near zero detuning: fixed.** Envelopes now depend on whether a fringe is clearly there.
  - Behaviour change: a detuning now needs 3σ evidence to count. Detunings below about 0.2 MHz (with T2* ≈ 1 µs) come out as 0, because they look the same as a slightly shorter T2*.
- **Home after zooming mid-run: fixed.** Auto-fit was saving the user's zoom as the "home" limits. Home now always returns to the full sweep (ExpPlotStyle limits logic).
- **Virtual detuning (phase ramp): removed entirely, at Yona's request.**
  - `virtualDetuning`, `rampSense` and the signed `o.detuning` output are all gone.
  - Ramsey reports `|detuning|` as it did originally.
  - The ramp lines were removed from ExpFit and from the run script.

Tests at the end of the session (dummy setup, not real hardware):
- testRamseyFit passes. The window test passes.
- Earlier this round, all five fit graders passed (Ramsey, Echo, T1, ESR, fit plots), along with window suites t4–t8.
- The test harness was in the old session's temp scratchpad: `C:\Users\yonab\AppData\Local\Temp\claude\000aabb7cbe25a25\f2d743d2-537a-47f7-97eb-a4346d365894\scratchpad\harness`. It contains setupDummy.m, the Synth*.m classes and t1–t8, and may have been cleaned up.
  - t7_ramp.m and SynthRamseyVDProbe.m test the removed ramp feature, so they're obsolete now.
  - The graders need `setup7AddPath` first.

## Open items / next steps
- Yona to review and commit the uncommitted changes above.
- Nothing has been tested on the **real hardware** yet.
- Earlier unrequested ideas (only if Yona asks):
  - push fit results to the json
  - a drift-per-average view
  - a residuals strip or a log-x toggle
  - a run-parameters line or a notes box
  - saving the fit figure as `_fit.png`
  - a ghost of the previous run
- Older related sessions in this project, for context if needed: "Setup GUI overhaul" (1d4fab16…) and "Experiment windows redesign" (905e5127…).
