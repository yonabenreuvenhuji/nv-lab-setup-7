# Writing a new AWG experiment class (setup 7)

**Status: placeholder.** This guide is written once the shared walk engine in `ExperimentAWG`
exists (phase 3 of the AWG rebuild, see `AWG_REBUILD.md`), with `AWGExpRabi` as the worked
example. Until then, do not build new AWG experiment classes against the current code: its walk
machinery is copied into each class and is being replaced.

What it will cover:
- what a new class must supply (its Pulse Streamer sequence for one repeat, its AWG waveform
  pieces, its per-point AWG block, the settings that decide the upload, detection windows and
  triggers per repeat, the sweep parameter and its setter);
- what the base class provides and must not be re-implemented (walk sequence, passes per run,
  resync, retries, data unscrambling and reduction, load cache, outputs and amplitude);
- the physics decisions walk mode forces (a fixed MW gate, triggers per block) and how to check
  them;
- how to test the new class offline (dummy AWG, simulated detector) and then on the lab PC;
- a checklist to go through before the class is used for data.
