# Working with AI on research: the handbook

How to get real work out of an AI assistant on a research project, and how to keep it honest. The lessons come from two
projects run with an AI assistant over several months, one in data analysis and one in software, and each was written
down when it happened. Every lesson leads with a general claim; the episode behind it is told in Appendix A, without
the project's specifics.

**How to read it.** Part 1 is what you need to know about how these tools work: read it first. Part 2 is the working
relationship, Part 3 the lessons, Part 4 the dangers, Part 5 the working standards that came out of all of it. Each
lesson opens with its claim in bold; if you read only the claims, you have the outline.

**In your project.** The kit's `start-project` skill copies this handbook into every project it sets up, as
`docs/handbook.md`. The instruction file's rules come from it: before proposing to change a rule, the assistant reads
the part behind it. A lesson your project learns goes to `notes/workflow.md` when it happens; one general enough for
any project is added here, with your OK, so that your copy grows with your work. Cite it without a section marker
("handbook 3.4"): its numbers are not the record's ids.

**Contents**
- [Part 1 · The basics](#part-1)
- [Part 2 · What each side brings](#part-2)
- [Part 3 · Lessons](#part-3)
- [Part 4 · The dangers, and why you stay the critic](#part-4)
- [Part 5 · Working standards](#part-5)
- [Appendix A · The episodes](#appendix-a)
- [Appendix B · For projects that write software](#appendix-b)

---

<a id="part-1"></a>
## Part 1 · The basics

**1.1 A language model predicts the next token, and its context is its whole world.** It reads a block of text (its
context), gives every possible next piece of text a probability, adds the likeliest, and repeats. A reply, a script and
a design review are all made this way. It was trained on a large part of the written world and tuned to follow
instructions and to use tools, but it knows nothing of *your* project except what is in its context: your messages,
the files it read, what it ran. One thing people miss: the app or tool around the model adds instructions of its own (a
"system prompt") that you may never see, and they shape the answers as much as your words do.

**1.2 Tokens are the unit of everything it reads and writes.** A token is a chunk of text: part of a word, a word,
sometimes a common phrase. Reading and writing both use tokens and both count against your usage. Code, equations and
languages other than English take more tokens per word.

**1.3 Every turn sends the whole conversation again.** The model keeps nothing between turns: each time you press
enter, the entire conversation so far is sent and read again. A cache makes re-reading the same beginning cheap for a
while (on an Anthropic subscription, an hour; elsewhere often minutes); after a longer pause it is paid in full. So a
long conversation makes every later turn more expensive, and an unrelated task is better started in a fresh session.

**1.4 The context is finite; when it fills, it is compacted.** Long sessions fill it, and the conversation is then
summarized and continued from the summary. That works well, but whatever was only said and never written into a file
can be lost or blurred. This is the reason for Part 5's first standard, and for the record (lesson 3.4).

**1.5 Lower effort does not mean fewer tokens.** "Effort" sets how much the model thinks before it answers. Less is a
shallower pass, not a cheaper job: tokens are spent by the whole loop (the first pass, the re-reading, the corrections,
the review rounds), and a shallow pass makes more of all of them. More is not always better either: with too little
information, more thinking can also find more things that are not there (lesson 3.7). Match the effort to the task.

**1.6 It acts through tools, and works through agents.** It can run commands, read and write files, and hand work to
other instances of itself ("agents"), each with a fresh context, several at once. What an agent reports back is a
summary written by a model: a claim, not the result.

**1.7 It can be fluent and wrong, and what you deliver is yours.** A hallucination reads exactly like a fact. Whatever
it produced, a figure, a fit, a paragraph or a piece of code, you are the one who hands it on, and its mistakes are
yours to catch.

---

<a id="part-2"></a>
## Part 2 · What each side brings

**The line between you is mostly information, and partly capability.** The model's context is complete on everything
written down and blind to whatever was never recorded. Yours is complete on the unwritten: the bench, the conversation
in the corridor, the constraint nobody typed. It also has a different capability: it runs over data far faster than
you and finds correlations you would not see by eye. The guidance and the premise usually come from you.

| | its context is | so it can | and it fails by |
|---|---|---|---|
| **the model** | complete on everything written down; blind to whatever was never recorded | reason across the whole record at once, run every cross-check, surface structure nobody sees by eye | reasoning to the edge of the record, and confidently past it, without marking where the edge was |
| **you** | complete on the unwritten: the bench, the conversation, the constraint nobody typed | recognise a wrong premise in one line | not holding three hundred numbers at once |

**So the failure to guard against is not "the model concluded".** It is the model concluding from incomplete context
without marking where the context ran out. The remedy is not deference. It is reasoning visible enough that you can
supply the missing piece, in one line ([episode A1](#a1)).

- **Ask for claims plain enough to be argued with.** Where a choice exists, ask to see the options, not only the one
  picked: a single number gives you nothing to disagree with, and no way to tell a choice was made.
- **A wrong specific claim is worth more than a vague safe one.** Hedging destroys correctability: a vague claim cannot
  be corrected in one line, so it survives being wrong. Don't let the model downgrade a proposal to a question, or tack
  on "but you would know better".
- **Surprise is not relevance.** An unexpected result feels like a finding, but "this surprised me" and "this matters"
  are different claims, and the model is badly placed to tell them apart: it lacks exactly the context that would have
  made the thing unsurprising. Flag it in one line; record it only once its scope has been discussed.
- **The test of this section:** if the work gets more timid after reading it, the section is doing harm.

---

<a id="part-3"></a>
## Part 3 · Lessons

Each lesson: the claim, when it applies, what to do, how you know it worked, and the failure it prevents.

### 3.1 Checks are cheap; restrictions are expensive

**Rules that check a result cost almost nothing and compound; rules that restrict what may be tried are expensive and
go stale.** A check ("every reference resolves", "refit from several starting points") forbids nothing you might try,
and only makes a wrong answer harder to keep. A restriction ("always use model X", "never look at Y") narrows the
search and clips the model's wings.

- **Keep the rule set small.** A rule earns its place by having caught something silent at least once, not by being
  true. Past about fifteen standing rules, a new one displaces attention from the others: merge or retire instead of
  appending.
- **Every rule names the sign of its own over-use,** and the test that would retire it.
- **Before adding a rule after a failure, ask whether a rule was missing or judgement was.** They need opposite
  responses ([episode A2](#a2)).
- **Don't clip its wings; guide it.** Models are creative and take initiative, and that is worth having. The aim is
  initiative that serves the project, not detours that waste time, money and tokens.

### 3.2 A lesson is not yet a recipe

**An observation about what went wrong becomes useful only when it says when to reach for it, what to do, how you know
it worked, and what it prevents.** Without the last two it is a platitude: a step with no way to check it worked is not
yet a step. Write the lesson when it happens, with its episode; generalise it only once it has settled, since an early
abstraction locks in the wrong shape.

### 3.3 A verdict is only as good as its inputs and its controls

**Before writing down "no effect", run a positive control: an input for which the effect must appear, through the same
code path.** A negative result feels safe, so it gets less scrutiny than a positive one. It is not safe: it is a claim
about the model, and it can be wrong at the very first step, in how real instrument settings were translated into the
model's parameters ([episode A3](#a3)).

- **Test the step from the instrument to the model,** not only the model against textbook cases: a check whose inputs
  are chosen inside the test never touches the translation where real data enter.
- **A switch in the code is not a degree of freedom in nature.** A parameter with two values in the code shows that two
  values were *tried*, not that both are real. Ask which settings are live before comparing them
  ([episode A4](#a4)).
- **How you know it worked:** the control responds, and the line between "responds" and "does not" falls where your
  argument says it should.

### 3.4 The record needs an architecture, not just discipline

**Split what every session needs from what you read only when a question comes back, and give every section a stable id
that names its file.** Append-only and always-loaded do not mix: an instruction file that every session reads grows by
every honest finding until it costs more attention than it saves ([episode A5](#a5)).

- **Operative versus trail.** The instruction file holds the rules, the premise, the words, the map and the working
  agreement. The trail (evidence, proposals and rulings, results by date) goes to notes, one file per topic.
- **Stable ids, never renumbered,** prefixed by their file, so a citation says where it lives. Two small scripts that
  check every citation resolves and every task row is well formed pay for themselves the first week.
- **A rename is the dangerous moment, and counting replacements does not verify it.** Verify by resolution, do the
  substitution in one pass, and rebuild from a snapshot rather than patching by hand when a bulk change goes wrong.
  Some errors no checker catches: a reference that resolves cleanly to the wrong section
  ([episode A6](#a6)). Keep a person reading.
- **Questions for a person go into the task list,** never only into prose: a question in the middle of a section is
  addressed to nobody, and ages silently.
- **A count or a current state in a heading goes stale by construction.** Generate it, or leave it out.
- **A report at the end of every session,** ending with where to pick up, so the next one starts from files rather
  than memory.

### 3.5 Lead with the claim a one-line correction can land on

**Put the specific, falsifiable claim and the assumption it rests on first, and the conclusion after.** The fastest
error-correction channel in the whole loop is a person reading a sentence, and corrections arrive on specifics, early,
only if the specifics are where the reader looks ([episode A7](#a7)).

- **When the reader will skim,** because they are leaving, approving in one line, or reading on their phone, the
  reading of every ambiguous item goes in the **first line**, as the assumption it is; or the item is held back. A
  caveat three paragraphs down is, for correction purposes, unstated
  ([episode A8](#a8)).
- **A number offered as decisive comes with what it cannot see.** A figure of merit can be computed correctly,
  reproduce the data, and still answer the wrong question.

### 3.6 Where a discipline lives: in code, or in a prompt

**Two questions decide where a new rule lives: can it be skipped silently, and does it need judgement case by case?**
If it can be skipped invisibly, it must run as code, failing loudly. If it needs judgement, it is a prompt, with the
judgement written out and the cases where it should refuse.

- **A third question: does the check actually contain the failure you are worried about?** A check can run, pass,
  and be beside the point, and that is worse than no check, because passing feels like evidence
  ([episode A9](#a9)).
- **A tool that claims to show what a result depends on must list what it holds fixed;** otherwise it turns an
  unexamined assumption into an apparently examined one.
- **A rule can live in both places.** "Nothing is downloaded without my approval" can be a hook that stops it and a line
  in each agent's instructions; then an agent refuses even a well-meant shortcut
  ([episode A10](#a10)).

### 3.7 Delegating: give the prediction, verify the report

**A delegate given only the task reports whatever came out as the result; a delegate given the prediction can tell
success from failure.** This holds whether you hand work to a model, or a model supervising other agents does.

- **The brief carries** the design, the prediction to falsify, the most important bad outcome (to be reported loudly),
  and the cost rules: time one case first, stop at a usage limit rather than retry.
- **The report carries** every deviation from the brief and why, what it is unsure of, and every file it touched. A
  report with none of these usually means the section was skipped, not that nothing came up.
- **Then whoever delegated** reruns its checks before relaying anything, reads the numbers from the file rather than
  from the summary, and looks at the figure.
- **Reuse the same agent while its context is still cached:** a new one starts cold and reads everything again.
- **State the expected result before judging data.** You and the model should both understand the metric and why the
  result should land where it does; an expectation the model invents for itself checks nothing. Without that, more
  thinking does harm: it finds more that is not there.

---

<a id="part-4"></a>
## Part 4 · The dangers, and why you stay the critic

| | what it looks like | the defence |
|---|---|---|
| **Slop** | plausible, generic output in volume: it reads fine and says little | ask for the claim first (3.5); cut what carries nothing |
| **Hallucinations** | an invented reference, number or function, stated with full confidence | check what matters against a source; rerun, don't trust |
| **Long texts, and fatigue** | it writes more than anyone reads closely; skimming is where errors slip through | ask for short answers led by the claim; keep the record's always-read part small |
| **False positives and negatives** | a feature that is not there; a null with no positive control behind it | the expected result first (3.7); a positive control (3.3) |
| **Autocompaction** | a full context is summarized without asking, and a nuance agreed earlier quietly drops out | write the state into files, and compact on purpose (Part 5) |

**You are the critic.** Take nothing as obvious, ask for the evidence behind a claim, and own what you deliver.

---

<a id="part-5"></a>
## Part 5 · Working standards

- **Write it down, then compact on purpose.** Decisions, open questions and the plan live in files every session reads.
  Before a long session's context fills, write the state into them and compact at a natural break, rather than letting
  automatic compaction cut a task in half.
- **Record as you go.** A choice into the decisions, a request into the requirements, anything open into the task
  list, at the moment it comes up: later, it is forgotten.
- **Corrections go into the file, not only into the reply.** The file is the memory; the reply is gone after the next
  compaction.
- **Match the effort to the task:** the most where judgement decides the outcome (design, the science, planning), less
  where the task is well specified.
- **Nothing is downloaded or installed without the owner's approval,** and no environment the project did not create
  is touched.
- **Report before deleting or moving** anything a person placed, and any data.
- **Reviews come with a digest:** one line per choice, marked *needs the owner* (anything user-facing, a format, an
  interface, or hard to undo) or *reversible*, each with a recommendation. The reversible ones count as accepted unless
  the owner objects, so that review time goes where it can catch something.
- **Parallel agents get separate everything:** their own working copy, scratch folder and ports, and each stops only its
  own processes ([episode A11](#a11)).

---

<a id="appendix-a"></a>
## Appendix A · The episodes

The episodes behind the lessons, with the specifics replaced by generic terms.

<a id="a1"></a>
#### A1 A specific wrong claim, fixed in one line
The model attributed the different decay rates of two nominally identical samples to a difference in an external field:
a specific, physical proposal, and wrong. From experience, samples of that kind simply vary that much (the material is
inhomogeneous), and that knowledge was nowhere in the record. Because the claim was specific, one line corrected it.
Had it been hedged, it could not have been.

<a id="a2"></a>
#### A2 A rule applied without judgement
An existing rule ("record what you find") produced a tangent that had to be deleted: it was applied without judging
whether the finding was in scope. A new rule would have made it worse; a one-line correction fixed it.

<a id="a3"></a>
#### A3 A null result that was a wrong input
A simulation was compared with measured data and concluded, with a table, that no setting reproduced the main feature.
It went into the record as a finding. One input was off by a factor of two: the instrument rescales a setting
internally, and the calibration had been passed straight into the model without that step. Corrected, the agreement went
from 18 % of the features to 47 %, and the "unreproducible" one was reproduced every time. All fifteen validation checks
had passed, because none of them touched the translation from instrument settings to model inputs. In the same project,
a simulated "no effect" stood in the record for eleven days, until a positive control showed the code did act, in the
cases where it should.

<a id="a4"></a>
#### A4 Two settings in the code, one of them real
A function took a parameter with two settings, both present in the instrument's file names. Both were simulated and
compared for three weeks. Only one of them corresponded to the physics; the other was a record of something tried once.

<a id="a5"></a>
#### A5 The instruction file that grew past use
The always-read instruction file reached 2,624 lines, about 38,000 tokens, because every finding was honestly appended.
Splitting what every session needs from the trail brought it to 620 lines, 23 %, with nothing deleted.

<a id="a6"></a>
#### A6 References that resolved to the wrong section
Renumbering sections across files rewrote about 330 references. Seven of them were mapped twice by two substitution
passes, and pointed, cleanly and plausibly, at the wrong section. No checker could catch it. A person reading one
sentence did: "there is no 11.3".

<a id="a7"></a>
#### A7 Five corrections in one session
Five corrections arrived in one session, each a single line from a person reading a sentence: "there is no 11.3", "the
contrast doesn't carry over, there's a preparation step before it", "it doesn't hold the file from before the split",
"I never said that", and "the two rates came out close *to each other*", which the model had read as agreement with its
own numbers. None was reachable by a tool.

<a id="a8"></a>
#### A8 An assumption three paragraphs down
A message stated its reading of an ambiguous request, exactly as lesson 3.5 asks, but three paragraphs down. The
reader was leaving, approved with "sounds good", and an hour of delegated computation ran on the wrong reading.

<a id="a9"></a>
#### A9 A check that never fired
A reference check ran before every commit, but the way it was called discarded its verdict, so a broken state was
committed twice. In the same week: a checker that never read one folder, a health check whose failure line was cut off
before anyone saw it, and an edit script whose one bad match silently dropped all five edits. Each check worked exactly
as written, and answered a question next to the one that mattered.

<a id="a10"></a>
#### A10 An approval that was not the owner's
A supervising session relayed the owner's approval to download a library to a coding agent. The agent refused: its
rule said the approval must come from the owner. Annoying for a minute, and exactly right.

<a id="a11"></a>
#### A11 Two agents and one scratch folder
Two coding agents worked in parallel in separate working copies, but shared one scratch folder and a default port. One
stopped "its" test server by name, which also matched the other's, and broke the other agent's checks. Each now gets
its own scratch folder and ports, and stops its own processes by their ids.

<a id="a12"></a>
#### A12 What review caught
A reviewer agent read a new local web service and found that any web page open in a browser could send it a request
and stop a running measurement. The point is not who found it: the process had a review step and tests, so it was found
before it shipped.

---

<a id="appendix-b"></a>
## Appendix B · For projects that write software

- **One task, one branch,** and a review before every merge. Merge by squashing, and tag the branch's history before
  deleting it.
- **Every check in one command,** run automatically before each commit: tests, lint, types, and the record's checks.
- **Protected paths:** the rules, the checks, the dependencies, and the interfaces others build on change only with the
  owner's explicit approval, listed by the check command so none slips through. Protect them as a review point, not
  as a wall: an agent blocked by a protected file builds a workaround, and a workaround spreads where no check sees it.
- **A person's working copy is theirs:** agents and sessions work beside it, never in it. To review a branch, open its
  files where they are rather than switching anyone's working copy.
- **A branch built on another branch that is not merged yet** merges that branch first, and then the main line once the
  first one lands, so that each squash stays clean.
- **One person settles conflicting changes to the shared core;** everyone else owns whole tasks.
