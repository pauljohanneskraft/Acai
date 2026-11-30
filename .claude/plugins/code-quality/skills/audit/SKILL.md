---
name: audit
description: Use the Açaí tool to deterministically surface code-quality and architecture issues in a codebase (its own or any supported language) — coupling / fan-in-out, dependency cycles, responsibility bloat (god classes), layering/boundary violations, and visual structure — then drive and verify fixes. Use when asked to audit code quality, find architectural debt, prepare or de-risk a refactor, or gate architecture in CI.
---

# Code-quality audit (dogfood the Açaí tool)

The tool is a **deterministic sensor**: it sees what reading files one at a time cannot — global
coupling (fan-in/out), whole-graph facts (dependency cycles, layering breaches), and visual gestalt
(hairballs, lopsided layouts). You are interpretation + actuation: turn a metric into a judgment,
open the *specific* files it flags, fix, then re-run to confirm the metric moved. Measurement
narrows; reading confirms; editing fixes; re-running verifies. Nothing in the tool calls an LLM.

## Front door: the MCP tools

When the `acai` plugin's MCP server is connected, the engine is available as read-only tools — this is
the default path for the interactive audit. Call **`acai_analyze <path>` with `health: true` first**
(parse-health trust score: a low score means the rest is built on an incomplete parse), then
**`acai_analyze <path>`** to index the project once; every other tool reuses that in-process snapshot
(pass `refresh: true` after you edit). All return JSON with `file:line` jump targets.

- **`acai_analyze`** — index the project (languages, type/relationship counts). Pass `health: true` for
  the full parse-health trust report; gate the whole audit on it.
- **`acai_metrics`** — the full metric set (the single home for the raw numbers): per-module
  coupling/instability, per-type fan-in/out, weighted methods (WMC), inheritance depth, cohesion
  (LCOM), data-class score. High `fanOut` = too many collaborators (SRP risk); high `fanIn` =
  hub/change-magnet; high `weightedMethods` = god class. Pass `top` for the worst N by `fanOut`;
  rank client-side for any other order.
- **`acai_quality`** — the code-quality gate and the single home for verdicts. Omit `rules` for the
  built-in curated smell budgets (long parameter lists, data classes, low cohesion, feature envy, deep
  nesting, god classes) — each finding carries a `file:line` and a fix hint. Pass a `rules:` path to
  gate a `quality.yml` (forbidden deps, layering, cycles, budgets, stereotype contracts). Set
  `explore: true` (with `scope: modules|types|all`) to also list dependency cycles and never fail.
  Pass `baseline:` (a `.json` snapshot written before the edit, or a different checkout's source dir —
  a directory is analyzed as it is now) to
  evaluate the rules' `movements` and add the structural `drift` since that snapshot — this is the
  **verify** step of the loop below.
- **`acai_inspect`** — enumerate types **and** members filtered by a type selector (`kind`, `module`,
  `minMembers`, `stereotype`, …) plus member facets (`memberKind`, `minParameters`, `publicVars`,
  `overrides`). The highest-leverage lookup: "which public classes have a 4+-parameter method?" Set
  `enums: true` for the enum-case inventory (raw + associated values).
- **`acai_callgraph`** — three cuts of the call graph via `mode`: `metrics` (per-method fan-in/out,
  recursion, hot methods, coverage; `scope: type:Name|module:Name`), `cycles` (method-level SCCs /
  mutual recursion), `deadcode` (uncalled non-entry-point candidates — always read the reported
  **coverage**, since low coverage means more false positives).
- **`acai_dependents <type>`** — the blast radius (transitive dependents) of a type — "is this safe to
  change?" before you touch it.
- **`acai_diff` (`pathOld`, `pathNew`)** — the structural delta between two revisions (added/removed
  types, changed relationships, metric movement). Each side is a source dir or a `.json` baseline —
  the drift check, "what did this change alter?".
- **`acai_diagram`** (`kind: class|package|sequence|state|callgraph`, `notation: dot|mermaid`) — the
  diagram source as text you can embed; **`acai_image`** (macOS) returns a PNG you can *see*. Read the
  package/class diagram for hairballs, lopsided layouts, edges pointing "up" the layer stack, orphans;
  `focus` a type to zoom its neighbourhood.
- **`acai_atlas`** (`output`, macOS) — the only tool that writes: one PDF carrying the diagrams, the
  statistics and every finding. Reach for it at the *end* of an audit, when a person wants the whole
  picture as a document — never as a way to read the numbers, which the tools above answer directly.

## When to drop to the CLI

The MCP now covers sensing, diagrams, images, and drift. Reach for the `acai` CLI (build first:
`swift build`, binary at `.build/debug/AcaiCLI`) only for the things that are inherently process- or
file-shaped:

1. **Gate quality in CI** — `acai quality --source . --rules quality.yml` **fails the build**
   (non-zero exit); the MCP's `acai_quality` only returns a verdict. Omit `--rules` to gate on the
   built-in smell budgets. Gate module cycles as a hard invariant. Also `acai diff --format json` /
   `acai quality --baseline <name>` in a CI step to fail on adverse drift — `--baseline` additionally
   resolves a stored analysis *name*, which `acai_quality`'s `baseline` does not.
2. **Author rules** — `acai rules` generates a candidate `quality.yml` seeded from the current
   worst-case metrics (no MCP tool).
3. **One-shot file audit** — `Scripts/audit.sh [SOURCE_DIR] [OUTPUT_DIR] [RULES_YAML]` analyzes once
   and fans every command out against that snapshot, writing `metrics.json`, `quality-explore.json`,
   `deadcode.json`, `callgraph.json`, `call-cycles.json`, `health.json`, `inspect.json`, `enums.json`,
   `package.dot`, `quality.json`, PNGs.
4. **Persisted baselines** — `acai store` / `acai list` keep named snapshots across sessions (the MCP's
   cache is in-process; for cross-session drift, pass `acai_diff` a stored `.json` baseline instead).

## The loop

Capture a baseline → read the *specific* files the tool flags → make a bounded fix → re-run the
audit and assert the metric moved the right way (and no new cycles / budget breaches). Cross-check
metric outliers against the diagrams before acting.

**Verify deterministically, don't eyeball two reports.** Before editing, write a snapshot outside
the analyzed tree: `acai analyze --source . --include-generated --output <tmp>/baseline.json`.
Pass that `.json` as `baseline:` — not the project directory, which is analyzed as it is *now* and
so is rejected as its own baseline, and not an `acai store` entry, which `baseline:` can't resolve
and the next MCP re-analysis overwrites. Then state the movement you intend in the rules file and
let the tool judge it:

```yaml
movements:
  - target: { typeGlob: "Service" }
    metric: fanOut
    minImprovement: 2
```

After the fix, call `acai_quality` with `rules:` and `baseline:` set to that `.json`. A movement
that fell short — or an outright regression, including a *hidden* one on another metric of the same
target — comes back in `quality.violations` with `ruleKind: "movement"` and a `detail` of
`metric` / `before` / `after`, so you branch on structured fields rather than on prose. `drift`
alongside it says what the change altered structurally. `acai_quality` declaring a movement with no
`baseline` is an error, not a silent pass.

## Interpretation cautions

The tool measures; you judge — not every outlier is a defect (a data-model core legitimately has
high fan-in; per-grammar parsers are legitimately complex). Type identity flows as bare names, so
results depend on the producer's conventions; module attribution is provenance-aware
(`Relationship.origin` / `ModuleAttribution`). When a question isn't expressible, extend the engine —
add a `MetricBudget.Metric`, a `Selector` facet, or a CLI command — keeping it language-agnostic
(no `switch` over `SourceLanguage`; see `CLAUDE.md` and the `add-language` skill).
