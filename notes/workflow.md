# How we work here

Lessons about working with the assistant on this project, written when they happen: what went wrong, or well, what it
cost, and what changed because of it (a rule in the instruction file, a check in code, a habit). Ids are `W1`, `W2`, …,
as `notes/README.md` describes.

A lesson that would hold in any project is also added to `docs/handbook.md`, with the user's OK, and its entry here
says so. The handbook is the project's copy, and grows with it.

Each entry:

```
<a id="W<n>"></a>
## W<n> <a short name> (<date>)
What happened, what it cost, and what changed.
```

---

<!-- The first lessons go below. -->

<a id="W1"></a>
## W1 An account switch lost the conversation (2026-11-30)
The first Claude account ran out of tokens mid-work on the experiment windows. Claude's memory notes on this PC
survived, but the conversation did not, and the state had to be rebuilt in a hand-written `Setup 7/md/HANDOFF.md`.
What changed: the record moved into the repo ([`docs/decisions.md` §A4](docs/decisions.md#A4)), every session ends
with a report, and the standing preferences moved from this PC's memory into `CLAUDE.md` §1.
