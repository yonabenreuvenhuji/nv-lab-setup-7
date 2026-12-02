#!/usr/bin/env python3
"""Check that every section cross-reference in the project resolves, and that no template text is left.

The project's record is split across the instruction file (CLAUDE.md or AGENTS.md),
docs/requirements.md, docs/decisions.md and notes/*.md, and sections are cited by a
stable id (`§1`, `§A3`, `§R12`, `§E7`) from the other files, TODO.md, the reports and
the code. A rename or a move silently breaks those citations: nothing executes them,
so nothing complains. This is the check that does. Ids from another project are
foreign here: cite them without a section marker ("the handbook's H9").

    python tools/check_refs.py [-v]

Exit status is 1 if anything is broken, so it can gate a commit.

What it verifies:
  1. every `§<id>` resolves to a heading defined in the record's files
  2. no id is defined twice
  3. notes files are flat (no nested ids); gaps are fine, ids are sparse anchors
  4. no doubled path prefix, and no half-converted range like `§D3-11.3`: both are
     what a rename pass leaves behind when it keys on `§`
  5. a citation to a section that lives in a notes file names that file
  6. nothing of the template is left in the instruction file: a `<!-- guide: ... -->`
     comment fails the check, and each `[to fill]` marker left is listed, since each
     should have its row in TODO.md

`-v` also lists headings that nothing cites: not an error, but a section nobody
references is often one that was superseded and left behind.
"""
from __future__ import annotations
import argparse, pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

# ── Settings: edit these for your project ──────────────────────────────────────
# The instruction file the assistant reads first: CLAUDE.md (Claude Code), AGENTS.md
# (other assistants), or both when CLAUDE.md imports AGENTS.md.
INSTRUCTION_FILES = [f for f in ("CLAUDE.md", "AGENTS.md") if (ROOT / f).exists()]
# Files that define sections. notes/archive/ holds raw output and is not scanned.
DOC_FILES = (INSTRUCTION_FILES + [f for f in ("docs/requirements.md", "docs/decisions.md") if (ROOT / f).exists()]
             + sorted(str(p.relative_to(ROOT)) for p in (ROOT/"notes").glob("*.md") if p.name != "README.md"))
# Files that cite sections but do not define them.
CITERS = [f for f in ("TODO.md", "README.md") if (ROOT / f).exists()]
# Folders whose *.py files cite sections in comments, e.g. ("src", "analysis").
CODE_DIRS: tuple[str, ...] = ()
# Files that number their own sections and cite them bare; aliases are how the
# file is named in prose. Usually empty.
SELF_NUMBERED: dict[str, tuple[str, ...]] = {}
EXTERNAL: set[str] = set()   # ids from other projects; cite those without a section marker
# The letter each file's ids start with. requirements and decisions are fixed; a notes
# file's letter is read from its own headings (a notes file uses one letter).
PREFIX_OF = {"R": "docs/requirements.md", "A": "docs/decisions.md"}
for _f in DOC_FILES:
    if _f.startswith("notes/"):
        for _m in re.finditer(r"(?m)^#{2,3} ([A-Z])\d", (ROOT / _f).read_text(encoding="utf-8")):
            PREFIX_OF.setdefault(_m.group(1), _f)

HEADING = re.compile(r"(?m)^(#{2,3}) ([A-Z]?\d+(?:\.\d+)?)\s+(.*)$")
GUIDE   = re.compile(r"<!--\s*guide:")
TO_FILL = re.compile(r"\[to fill(?::[^\]\n]*)?\]")
REF     = re.compile(r"§([A-Z]?\d+(?:\.\d+)?[a-z]?)")
DOUBLED = re.compile(r"`?(?:CLAUDE|AGENTS)\.md`?[ \t]+((?:CLAUDE|AGENTS)\.md|`notes/)")
# A half-converted range or list: "§D3-11.3", "§D7, 11.4". The second id carries no
# section marker, so a rename pass driven by "§" silently skips it and the plain
# reference check cannot see it either. Units are excluded so "§D14, 2.5 MHz" is fine.
UNIT = r"(?!\s*(?:MHz|kHz|Hz|GHz|us|\u00b5s|ns|ms|dBm|G\b|%|x\b|\u00d7|counts|averages|pts|points))"
HALFRANGE = re.compile(
    r"\u00a7[A-Z]?\d+(?:\.\d+)?[a-z]?\s*(?:[\u2013\u2014-]|,\s*(?:and\s+)?|\s+and\s+)\s*"
    r"(\d+(?:\.\d+)?[a-z]?)\b" + UNIT)


def sources() -> dict[str, str]:
    files = list(DOC_FILES) + list(CITERS)
    files += sorted(str(p.relative_to(ROOT)) for d in CODE_DIRS
                    for p in (ROOT/d).rglob("*.py"))
    files += sorted(str(p.relative_to(ROOT)) for p in (ROOT/"reports").glob("*.md"))
    # Skills cite sections too, and rot silently when a doc is renamed: cookbook-harvest
    # still pointed at WORKFLOW_WIP.md and sections that no longer existed (2026-08-27).
    files += sorted(str(p.relative_to(ROOT)) for p in (ROOT/".claude"/"skills").glob("*/SKILL.md"))
    out = {}
    for f in files:
        p = ROOT / f
        if p.exists():
            out[f] = p.read_text(encoding="utf-8")
    return out


def line_of(text: str, pos: int) -> int:
    return text.count("\n", 0, pos) + 1


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-v", "--verbose", action="store_true",
                    help="also list headings that nothing cites")
    args = ap.parse_args()

    text = sources()
    problems: list[str] = []

    # --- 1/2. collect definitions
    home: dict[str, str] = {}
    for f in DOC_FILES:
        for m in HEADING.finditer(text[f]):
            sec = m.group(2)
            if sec in home:
                problems.append(f"duplicate id §{sec}: {home[sec]} and {f}:{line_of(text[f], m.start())}")
            home[sec] = f

    # --- 3. notes files flat and contiguous
    for pre, f in PREFIX_OF.items():
        # Ids are sparse ANCHORS, not a numbering scheme: a section gets one only
        # when something cites it, and it keeps that number for good. So gaps and
        # out-of-document order are expected and are NOT errors. Duplicates are.
        if any(s.startswith(pre) and "." in s for s in home):
            problems.append(f"{f}: notes files must be flat, found a nested id")

    # --- self-numbered files: the ids they define for themselves, read from the
    # file so that adding a section can never break the check.
    own: dict[str, set[str]] = {}
    for f in SELF_NUMBERED:
        if f in text:
            own[f] = {m.group(1) for m in
                      re.finditer(r"#{2,3} (\d+[a-z]?)\.?\s", text[f])}

    # --- 4/5. references
    cited: set[str] = set()
    for f, t in text.items():
        for m in REF.finditer(t):
            sec = m.group(1)
            if sec in EXTERNAL or sec in own.get(f, ()):
                continue           # self-reference inside a self-numbered file
            # a cross-file citation into a self-numbered file, e.g. "template §5a".
            # The window is the whole line: in a table the filename sits in an
            # earlier column, well beyond any fixed character lookback.
            bol = t.rfind("\n", 0, m.start()) + 1
            window = t[bol:m.start()]
            if any(sec in ids and any(a in window for a in SELF_NUMBERED[g])
                   for g, ids in own.items()):
                continue
            if sec not in home:
                problems.append(f"{f}:{line_of(t, m.start())}: §{sec} -> no such heading")
                continue
            cited.add(sec)
            owner = home[sec]
            if owner != f and owner not in INSTRUCTION_FILES:
                # citing a notes section from elsewhere: the filename must be nearby
                window = t[max(0, m.start() - 90):m.start()]
                if pathlib.Path(owner).name not in window:
                    problems.append(f"{f}:{line_of(t, m.start())}: §{sec} lives in {owner}"
                                    f" but the citation does not name it")
        for m in HALFRANGE.finditer(t):
            problems.append(f"{f}:{line_of(t, m.start())}: half-converted range or list "
                            f"{t[m.start():m.end()]!r} - the second id has no § marker")
        for m in DOUBLED.finditer(t):
            problems.append(f"{f}:{line_of(t, m.start())}: doubled path prefix "
                            f"{t[m.start():m.start()+34]!r}")

    # --- 6. the template's text, left in the instruction file
    to_fill: list[str] = []
    for f in INSTRUCTION_FILES:
        for m in GUIDE.finditer(text[f]):
            problems.append(f"{f}:{line_of(text[f], m.start())}: the template's guide comment is still here: "
                            f"write the section, then delete the comment")
        to_fill += [f"{f}:{line_of(text[f], m.start())}" for m in TO_FILL.finditer(text[f])]

    n_refs = sum(len(REF.findall(t)) for t in text.values())
    print(f"{len(text)} files | {len(home)} sections defined | {n_refs} references")
    if args.verbose:
        orphan = sorted(set(home) - cited)
        if orphan:
            print(f"\nnot cited anywhere ({len(orphan)}): " + ", ".join("§" + s for s in orphan))

    if to_fill:
        print(f"\n[to fill] left ({len(to_fill)}), each with its row in TODO.md: " + ", ".join(to_fill))

    if problems:
        print(f"\n{len(problems)} PROBLEM(S):")
        for p in problems:
            print("  " + p)
        return 1
    print("\nOK - every reference resolves.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
