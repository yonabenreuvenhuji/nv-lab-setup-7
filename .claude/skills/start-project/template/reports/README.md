# Reports

One file per working session, `reports/<YYYY-MM-DD>.md`, written at its end. It is the digest between the conversation,
which will be compacted and forgotten, and the record, which is not. The next session starts from the instruction file,
`TODO.md` and the latest report.

A report must stand alone. Three parts:

```
# <date>: <what the session was about, in a line>

## Done
- <each result, with where it now lives: a commit, a section, a file>

**Seen on the way:**
- <what surprised, what went wrong, what was learned; one line each>

## Where to pick up
**State:** <what is finished, what is in progress, and where>
**Next, in order:** <the first steps of the next session, each a row of TODO.md>
```

A second person on the same day writes `reports/<date>-<initials>.md`.
