# Requirements

What the project must do, deliver or answer, each with its source and a priority. A requirement is written when
someone asks for something, at once, before it is designed; how it will be met goes to `decisions.md`.

Ids are stable anchors: **never renumber**. Append a new id; mark one that no longer holds as superseded rather than
deleting it.

Each entry:

```
<a id="R<n>"></a>
### R<n> <a short name>
<what is needed, in a sentence or two, and why>. — *<who asked, date>* · <P1 must | P2 should | P3 could>
```

---

<!-- The first requirements go below, written during onboarding. -->

<a id="R1"></a>
### R1 Other setups keep working where it is cheap
This repo only runs setup 7, but shared `src/` code should not break other setups when avoiding it costs little. — *Yona,
1 Dec 2026* · P2 should

<a id="R2"></a>
### R2 The merge log stays current
`Setup 7/md/DAQ_MERGE_LOG.md` is kept up to date, to be shown to the lab and to Lion. — *Yona, 1 Dec 2026* · P1 must

<a id="R3"></a>
### R3 The experiment windows stay uncluttered
Yona likes how the windows work by default; advanced fit features (starts, limits, fixing parameters) are opt-in.
— *Yona, 30 Nov 2026* · P1 must

<a id="R4"></a>
### R4 Units in parentheses on every graph
`frequency (MHz)`, never `[MHz]`, on every axis and colorbar label. — *Yona, 26 Nov 2026* · P1 must

<a id="R5"></a>
### R5 Any Claude account can pick up the work
Yona uses several Claude accounts; whichever is used, on whichever machine, must start from the same state without a
hand-written handoff, while still running MATLAB on this PC. — *Yona, 2 Dec 2026* · P1 must

<a id="R6"></a>
### R6 New pulse sequences are quick to build on the AWG
Setup 7's work is dynamical decoupling in dense NV diamonds, so new pulse sequences and experiments will keep coming;
each is built on the walk engine following `Setup 7/md/AWG_EXPERIMENT_GUIDE.md`. — *Yona, 2 Dec 2026* · P1 must

<a id="R7"></a>
### R7 The DC magnetic sensitivity of DNVB1
Measure the magnetic sensitivity (T/√Hz) of the diamond in the setup now, by Ramsey off resonance as in
`papers/Linh_thesis_compact_pqprint.pdf` §2.3 and App. A.2; the experiment is built only after Yona's go-ahead on the
method ([`notes/sensitivity.md` §S1](../notes/sensitivity.md#S1)). — *Yona, 2 Dec 2026* · P1 must

<a id="R8"></a>
### R8 A file's folder says what it is for
`Setup 7/functions/` and `Setup 7/experiments/_diagnostics/` are reorganized into a structure that makes sense, instead
of everything in two flat folders ([`notes/code-layout.md` §C1](../notes/code-layout.md#C1)). — *Yona, 10 Dec 2026* ·
P2 should
