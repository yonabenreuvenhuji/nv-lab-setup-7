# [to fill: the project's name]

**This file is read at the start of every session.** It holds what every session needs and nothing more: the goal, the
premise, the rules, the words, the map, the working agreement. The detail lives in the files it points to. Keep it
short: everything here is read every time, so every line costs attention against every other line.

Sections have stable ids: cited as `§3` within this file, and with the file's name from elsewhere
(`notes/README.md` shows the form). **Never renumber**; append, or supersede.

| file | holds | ids | add to it when |
|---|---|---|---|
| **this file** | the rules, the premise, the words, the map, the working agreement | `§1`… | a rule or convention changes |
| `docs/requirements.md` | what the project must do or answer, with its source | `R1`… | someone asks for something |
| `docs/decisions.md` | each choice: context, decision, consequences, status | `A1`… | a choice is made, changed or reversed |
| `notes/<topic>.md` | the trail: evidence, proposals, rulings, results by date | a letter per file | a topic is worked on |
| `notes/workflow.md` | how we work here: lessons about working together, as they happen | `W1`… | the way of working goes wrong, or well |
| `TODO.md` | the single task list | `T###` | anything is left open |
| `reports/<date>.md` | one digest per session, ending with where to pick up | — | a session ends |
| `docs/handbook.md` | why these rules exist: the lessons, and the episodes behind them | cited as "handbook 3.4", with no section marker | a lesson learned here would hold in any project, and the user agrees |

<!-- guide: How to fill this file in. The start-project skill asks about each section and writes it with you. By hand:
write your text in place of each [to fill: …] marker, delete each guide comment like this one once its section is
written, and delete the optional sections that do not apply. `python tools/check_refs.py` fails while a guide comment
is left, and lists the [to fill] markers left. Rule of thumb: anything a new student in your group would need to be
told belongs here; anything they could find by reading the files does not. -->

<a id="1"></a>
## 1 Standing rules: the short list

<!-- guide: Critical. The few rules every session must follow, one line each, with a pointer to where each is argued.
Keep the list short: past about fifteen, a new rule displaces the others; merge or retire instead of appending. Prefer
rules that check a result over rules that restrict what may be tried, and put a rule in code wherever it can be skipped
silently. Keep the five defaults below unless the user drops one, and add the project's own after them, for example:
"Do not interpret a result before its fit is done; flag an open question in one line instead." -->

1. **Record as you go.** A choice goes to `docs/decisions.md`, a request to `docs/requirements.md`, and anything left
   open (a next step, a check, a question) to `TODO.md`, at the moment it comes up.
2. **Lead with the claim and its assumption.** Put the specific, correctable claim first, with what it rests on, and
   mark where the evidence runs out. A wrong specific claim is worth more than a vague safe one.
3. **State the expected result before judging data** (§6.2), and run a positive control before calling an effect
   absent.
4. **Report before deleting or moving** anything a person placed, and any data.
5. **Nothing is downloaded or installed without approval**, and no other environment on the machine is touched (§8).

<a id="2"></a>
## 2 Goal and premise

<a id="2.1"></a>
### 2.1 The goal

<!-- guide: Critical. One short paragraph: the object of study, the approach, and what would count as success.
Example: "Find out whether a second treatment slows the decay of a sensor's signal. Success: the decay rate drops,
with no compensating rise in another channel." -->

[to fill: the goal]

<a id="2.2"></a>
### 2.2 The non-obvious premise

<!-- guide: Critical, and the single most valuable paragraph in this file. Why does the approach make sense when a
competent outsider would assume it does not? Without it, the assistant reasons from the textbook default and reaches
confident, wrong conclusions. Example: "Normally no treatment can slow this decay, because it comes from the material
itself. In thin samples it is dominated by the surface instead, which the treatment can reach. That exception is the
project." -->

[to fill: the premise a competent outsider would get wrong]

<a id="2.3"></a>
### 2.3 Hard constraints

<!-- guide: Optional, usually short and valuable; delete this section if there are none. Limits that shape the design
and are not visible in the files: what the equipment cannot do, what is too slow, what is not allowed. Example: "Only
two of the three controls exist; the third must be built from the other two, which is why that step is a
composite." -->

[to fill: the constraints, or delete this section]

<a id="3"></a>
## 3 Vocabulary

<!-- guide: Critical. Terms, abbreviations and symbols used in a project-specific or non-standard way, and naming
conventions in file and folder names. Example row: "hiRes | in a folder name: a finer sweep of the same
measurement". -->

| term | meaning |
|---|---|
| [to fill] | [to fill] |

<a id="4"></a>
## 4 Map of the folder

<!-- guide: Critical. For each top-level folder: what is in it, what it is for, and whether it is authoritative,
scratch or archive. Flag anything stale, duplicated, or not to be touched. Example, as a code block:
    data/        raw measurement files, never edited; the lab log is in its README files
    analysis/    the scripts that turn data into results
    papers/      references; the three that matter are listed under References
    scratch/     try-outs, not authoritative
-->

[to fill: one line per top-level folder]

<a id="5"></a>
## 5 Data: format and gotchas

<!-- guide: Critical when there is data; delete this section if there is none. The section that pays for itself most
often. Where the signal lives in a file, and how to load it; the shapes, and what each axis means; how "not measured"
is written (NaN, zero, a counter); the units, and any axis that is not what its name suggests; which fields are
primitive and which are derived; files that look alike but follow different conventions. If the acquisition code
exists, say where: it settles conventions faster than inference. Example: "The signal is run.signal, shaped
(2·pairs, points, averages); rows alternate signal and reference. Unused averages are zero-filled, not NaN, so always
slice to the number completed. The x axis is the full wait in one measurement type and half of it in another." -->

[to fill: where the signal lives, its shapes and units, and the gotchas]

<a id="6"></a>
## 6 Method

<a id="6.1"></a>
### 6.1 Procedures already decided

<!-- guide: Critical. Analysis steps, fitting procedures and corrections, each with its reason, so that nothing is
helpfully simplified away. Example: "A three-stage fit: first the reference alone, then the first rate with the
reference fixed, then the second rate with both fixed." -->

[to fill: the procedures, each with its reason]

<a id="6.2"></a>
### 6.2 Expected magnitudes and sanity bounds

<!-- guide: Critical. For every quantity you fit or compute: the value or ratio you expect, and what would be
impossible. Fits converge happily onto nonsense, and a stated expectation is often the only thing that catches it.
Name a model-independent cross-check if one exists. Example: "Rate B should be 10 to 100 times rate A; B below A is
impossible. That one sentence exposed a fitting procedure that had returned B ≈ A on every dataset for weeks,
unnoticed because each fit converged." -->

[to fill: the value expected for each quantity, and what would be impossible]

<a id="6.3"></a>
### 6.3 Deliberate choices that look like mistakes

<!-- guide: Settings or methods an outsider would flag as defects, each with why it is intentional. Example: "The duty
cycle varies across the sweep on purpose: holding it constant would make each run ten times longer, and the reference
subtraction removes the common part anyway." -->

[to fill: the deliberate choices, each with its reason]

<a id="7"></a>
## 7 References

<!-- guide: Optional; delete this section if there are none. Which papers or documents are core and which peripheral,
what to take from each, and what not to carry over. -->

[to fill: the core references, or delete this section]

<a id="8"></a>
## 8 Environment and tools

<!-- guide: Critical when any constraint exists. The interpreter or environment to use, what must not be installed or
changed, how to run things, and the checks. Example: "Use the project's own .venv; never install into a system or
shared environment." -->

- Run the record's checks after editing it: `python tools/check_refs.py` (every section reference resolves, and
  nothing of the template is left) and `python tools/check_todo.py` (every task row is well formed; `--render` after
  editing `TODO.md`).
- [to fill: the environment to use, and what must not be touched]

<a id="9"></a>
## 9 Working agreement

<!-- guide: Critical. How the assistant should behave here. Be explicit: the defaults are generic. Examples: act freely
on the record's files, the analysis scripts and read-only inspection of the data; confirm before anything else that
needs a yes; never edit raw data files; no mechanism before the fits are done. -->

- **Act freely on:** [to fill]
- **Confirm before:** deleting or moving anything a person placed; any download or install.
- **Never:** [to fill]
- **Pacing:** [to fill: which discussions are premature, and what must exist first]
- **Corrections:** a correction goes into the file it concerns, not only into the reply: the file is the memory.
- **Lessons:** a lesson about the way of working goes to `notes/workflow.md` when it happens. Before proposing to change
  a rule, read the part of `docs/handbook.md` behind it; a lesson that would hold in any project is added there, with
  the user's OK.
- **Effort:** match the effort to the task: the most where judgement decides the outcome (design, the science,
  planning), less where the task is well specified.
- **Compaction:** before a long session's context fills, write the state into the record, then compact at a natural
  break, rather than letting automatic compaction cut a task in half.
- **Delegating** to another agent: give the prediction to test, ask for deviations, doubts and every file touched,
  and rerun its checks before relaying its result.

<a id="10"></a>
## 10 For software projects

<!-- guide: Optional; delete this section if the project writes little code. -->

- **One task, one branch;** a review before every merge; merges squashed, with the branch's history tagged.
- **Every check in one command,** run before each commit: tests, lint, types, and the record's checks.
- **Protected paths:** the rules, the checks, the dependencies and the interfaces others build on change only with
  the owner's explicit approval.
- **Parallel agents** each work in their own worktree, with their own scratch folder and ports, and stop only their
  own processes.
- **A reviewer's digest** with every task: one line per choice, marked *needs the owner* (user-facing, a format, an
  interface, hard to undo) or *reversible*; the reversible ones count as accepted unless the owner objects.

## Appendix: failure modes to preempt

Observed in practice; each maps to a section above, and naming it there costs one line.

| | failure mode | preempt in |
|---|---|---|
| F1 | Reasoning from the textbook default and missing why this case is the exception | §2.2 |
| F2 | Treating a deliberate setting as a defect to fix or flag | §6.3 |
| F3 | Interpreting a mechanism before the numbers exist | §9, pacing |
| F4 | Reading a derived quantity as a primitive one, and comparing the two | §5 |
| F5 | Inferring a convention from one file and assuming it holds for all | §5 |
| F6 | Scope creep: doing the "obvious next thing" nobody asked for | `TODO.md` |
| F7 | Silently assuming a property of the sample or system | §2, §3 |
| F8 | Trusting a fit because it converged: two similar terms are degenerate however good the data | §6.2 |
| F9 | Not noticing a fit returned its own initial guess, with a plausible error bar | §6.2 |
| F10 | Fixing the wrong layer (bounds, more starts) when the model is unidentifiable or the measurement mis-designed | §6.2 |
