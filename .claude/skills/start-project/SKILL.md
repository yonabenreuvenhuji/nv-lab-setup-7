---
name: start-project
description: Set up a project for working with an AI assistant. Read the folder (with the user's leave), interview the user section by section, write the project's instruction file (CLAUDE.md, or AGENTS.md for other assistants) from the template, and create the record beside it (a task list, requirements, decisions, notes, reports, the handbook, and two checkers). Use when starting a new research project, or when bringing an existing one under this way of working.
---

# start-project

You are setting up a project so that every future session, by any assistant, starts from a written record instead of
from memory. The result is an instruction file that the assistant reads first, filled in with the user through
conversation; the skeleton of the record beside it; and the handbook the rules come from, which the project keeps and
adds to. Everything to copy is in the `template/` folder next to this file.

## Principles

- **The user holds what is not written down; draw it out and write it plainly.** For each section: ask, offer a draft
  from what you found in the folder, and let the user correct it. Never invent a fact: where nothing is known yet, keep
  the section's `[to fill: …]` marker.
- **One section at a time,** in the template's order, with at most three short questions at once. The interview is
  the work: a good one takes 20 to 40 minutes, and saves days later.
- **Keep the instruction file short.** It is read at the start of every session, so it holds only what every session
  needs. Evidence and history belong in `notes/`.
- **Ask before you search, then read before you ask.** Search the folder only as far as the user allows, then draft
  from what you found, so that the user corrects rather than dictates. Change nothing until the user agrees: never
  move, delete or edit the user's files, and never open what looks private (credentials, personal data) without asking.
- **Nothing is installed without the user's approval,** Python included.

## Steps

1. **Ask before searching the folder.** Say what a search involves, and let the user choose:
   - **a full search** (recommended): list every folder and file, with their kinds and sizes, and read the READMEs,
     notes and documents. Never raw data in bulk, and never what looks private;
   - **the top level only:** list the top-level folders and files, and read only the READMEs there;
   - **none:** the user describes the folder, and the drafts start from that.

   Search as far as allowed, then tell the user in a few lines what you found, and ask what is authoritative, what is
   scratch, and what must not be touched. A narrower search means more questions later, about the map (§4) and the
   data (§5) above all.
2. **Ask about Python.** The record's two checkers are small Python scripts: Python 3.8 or later, the standard library
   only. Ask whether you may check for Python and use it to run them. If so, check with `python3 --version`,
   `python --version` or, on Windows, `py --version`, and note the command that works. A `python` that opens the
   Microsoft Store is not an installation.
   - **Not installed:** recommend installing it, from python.org or the system's package manager, and say what it is
     for. Install it only if the user asks you to and approves the download; otherwise they install it, and you check
     again.
   - **Declined, to use or to install:** tell the user what that costs, then go on without it. Nothing will check that
     every reference resolves, that every task row is well formed, or that no template text is left in the
     instruction file, and `TODO.md`'s counts are kept by hand. Everything else works, and the checks can be switched
     on later by installing Python.

   Write the outcome into the instruction file's §8: the command that runs the checks, or that Python is not used here.
3. **Ask which assistants will work on the project,** and name the instruction file accordingly:
   - Claude Code only: `CLAUDE.md`;
   - another assistant (Codex, Gemini, Cursor, …): `AGENTS.md`;
   - several: the content goes in `AGENTS.md`, and `CLAUDE.md` holds the single line `@AGENTS.md`, which makes
     Claude Code read it too.

   If an instruction file exists already, merge into it rather than replace it, and show the user the result before
   writing it.
4. **Interview, section by section,** through the template's §1 to §10, starting the instruction file from
   `template/CLAUDE.md`. Each section has a `<!-- guide: … -->` comment, which says what it is for and gives an
   example, and a `[to fill: …]` marker where the user's text goes. For each section: ask, offer your draft, and once
   the user agrees, write the text in place of the marker and **delete the guide comment**. Delete an optional section
   the project does not need, and keep the marker where the user has nothing yet. The ones that matter most:
   - the goal and **the non-obvious premise** (§2);
   - the words (§3) and the map (§4);
   - **the data's gotchas** (§5);
   - **the expected magnitudes** (§6.2);
   - the working agreement (§9).

   §10 is only for projects that write code. Keep the template's default rules in §1 unless the user drops them, and
   add theirs.
5. **Set up the task list.** Ask who can own a task (the user, the assistant, colleagues) and which areas the work
   falls into. Write both into the settings at the top of `tools/check_todo.py`, and make `TODO.md`'s area blocks
   match: one block per area, in the same order. Then add the first tasks as rows: what the user wants done first, and
   one row for each `[to fill]` left in the instruction file.
6. **Create the rest of the skeleton** by copying from `template/`:
   - `TODO.md`;
   - `docs/requirements.md` and `docs/decisions.md`, with the first requirements and decisions that came up in the
     interview;
   - `docs/handbook.md`, as it is: the lessons the rules come from. The assistant reads the part behind a rule before
     proposing to change it, and adds the project's general lessons to it, with the user's OK;
   - `notes/README.md`, `notes/workflow.md` (where lessons about the way of working go, when they happen) and
     `reports/README.md`;
   - `tools/check_refs.py` and `tools/check_todo.py`, even without Python: they are ready for when it is installed.
7. **Check it.**
   - **With Python:** with the command from step 2, run `tools/check_todo.py --render`, then `tools/check_todo.py`
     and `tools/check_refs.py`. `check_refs.py` fails while any guide comment is left in the instruction file, and
     lists each `[to fill]` marker: each must have its row in `TODO.md`. Fix what they report.
   - **Without:** check by hand. Search the instruction file for `<!-- guide`, where nothing may be left; list its
     `[to fill]` markers, each with its row in `TODO.md`; and set `TODO.md`'s counts.
8. **Write the first report,** `reports/<today>.md`: what was set up, what is `[to fill]`, and where to pick up.
9. **Offer version control.** If the folder is not a git repository, offer `git init` and a first commit of the record.
   Ask first, and never push.
10. **Close in a few lines:**
    - the files written;
    - the `[to fill]` items left;
    - whether the checks run, and if not, what that leaves to care;
    - how every session should start: "read the instruction file, `TODO.md` and the latest report";
    - that `docs/handbook.md` explains the rules, and that lessons learned here go to `notes/workflow.md`, the general
      ones into the handbook too.

## What not to do

- Do not search, install or run anything the user has not allowed.
- Do not fill a section with generic advice. If the user has nothing for it yet, keep its `[to fill: …]` marker.
- Do not copy a guide comment's example into the project: it is an illustration.
- Do not leave a guide comment behind: it is read every session, and the checker refuses it.
- Do not decide the rules, the priorities or the premise for the user. Propose, and let them choose.
