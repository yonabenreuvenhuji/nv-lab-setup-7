# Decisions

Every design or method choice that someone might later question: what forced it, what was chosen, what it costs. A
decision is written when it is made, changed or reversed, and the code, the analysis and the other files cite it by its
id.

Ids are stable anchors: **never renumber**. A reversed decision keeps its id, with its status changed and a pointer to
the one that replaced it.

Each entry:

```
<a id="A<n>"></a>
### A<n> <a short name> · <proposed | accepted | superseded by A<m>>
**Context.** What forced a choice, and the options.
**Decision.** What was chosen, by whom, and when.
**Consequences.** What it makes easy, what it makes hard, and what would make us revisit it.
```

---

<!-- The first decisions go below. -->
