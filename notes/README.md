# Notes: the trail

The instruction file holds what every session needs; the notes hold the rest, read only when their topic comes back:
evidence, proposals and the answers to them, results by date, what was tried and dropped, what was built and how.

**One file per topic**, named for it (`notes/fitting.md`, `notes/instrument.md`), each with **one capital letter** for
its section ids: `## F1 …`, `## F2 …` in `fitting.md`. The checker reads each file's letter from its own headings, so a
new notes file needs no configuration; only no two files may share a letter. Keep a file **flat** (`F3`, never `F3.2`),
and give a section an id only when something cites it.

**Cite with the file's name before the id**, which the checker requires:
`` [`notes/fitting.md` §F3](notes/fitting.md#F3) ``, and the same for requirements and decisions
(`` [`docs/decisions.md` §A4](docs/decisions.md#A4) ``). Within the instruction file's own sections, a bare `§3` is
enough. A citation that names only the id breaks silently when a section moves.

**Append, do not rewrite.** A finding that turns out wrong is corrected below it, with the date, so the trail shows what
was believed when. Superseded is not deleted.

**A section has an anchor line** before its heading, so links land on it:

```
<a id="F3"></a>
## F3 <title> (<date>)
```
