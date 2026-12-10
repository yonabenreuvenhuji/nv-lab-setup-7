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

<a id="W2"></a>
## W2 A finished hardware run left waiting in the background (2026-12-02)
`labWalkProbe` ran as a background `matlab -batch` on the lab PC. It finished and saved in about 2 minutes, but MATLAB
then hung on exit after `setup7Session`'s devices disconnected, and Claude kept waiting for the exit notice instead of
reading the log. Yona had to ask what was taking so long. By then the process could not be killed (stuck in a driver
call), which could have held an instrument until a reboot; this time `setup7Session` still connected. What changed:
`CLAUDE.md` §8 now says to read the log of a hardware run as soon as it should be done, stop the run the moment its
results are saved, and leave nothing of it running when reporting.

<a id="W3"></a>
## W3 A failing record check piped into `tail` did not stop the commit (2026-12-10)
Putting the layout's record on `main`, Claude ran `py tools/check_refs.py | tail -1 && ... && git commit && git push`.
The check failed (the report cited `notes/upstream.md` U6, which was only on the branch), but a pipeline's exit code
is `tail`'s, so the chain went on and pushed a dangling reference; it was fixed in the next commit (`e3a03b6`). What
changed: the record checks run on their own, unpiped, before any commit that depends on them.
