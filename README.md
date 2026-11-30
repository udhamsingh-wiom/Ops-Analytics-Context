# Ops-Analytics-Context

Context for the Wiom Ops analytics agent (ROS Agent Studio): device funnel, device movement, LG logistics and CSP order KPIs on Snowflake `PROD_DB`.
The agent reads [CLAUDE.md](CLAUDE.md) first.

## Layout
```
CLAUDE.md                 agent entry point: role, routing, answer rules
kpi-index.md              every KPI ID → definition → SQL file
known-issues.md           inconsistencies and open questions
definitions/              business rules, written once (F1–F5, zones, glossary)
dashboards/               one guide per dashboard: what it answers, which SQL to run, caveats
data-sources/tables.md    tables used, grain, feed ends
projects/                 in-flight work (dbt alignment) and its open decisions
sources/slack/<date>/     original Slack messages and files, unedited (MESSAGES.md lists them)
evals/questions.md        test questions with expected answers
```

## Rules for editing
1. **Never edit files in `sources/`.** Add new material as a new dated folder with a `MESSAGES.md`.
2. **A rule lives in one place** (`definitions/`). Dashboards link to it; they do not restate it.
3. **No live numbers as answers.** Numbers in curated files are dated checks; the agent re-runs SQL.
4. **Cite the source** (file and section) for every rule you add.
5. When a decision in `projects/` is made, update the matching definition and mark the decision closed with its date.
6. Run `evals/questions.md` against the agent after changes.
7. Never commit credentials or customer personal data.
