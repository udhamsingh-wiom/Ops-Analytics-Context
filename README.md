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

## Connecting it to the ROS agent
`CLAUDE.md` is only auto-loaded when this repo is the agent's working directory, and ROS clones a repo once and then skips the clone. So set up the agent node like this:
1. **Repository:** check this repo out as the node's single repo ("Repo to check out"), not under "Additional repositories" (those land in a subfolder and `CLAUDE.md` is not loaded). Use a read-only token.
2. **Extra system prompt** — paste this, so the entry file is read however the repo is checked out:
   ```
   Your primary context is the Ops-Analytics-Context repo checked out in your workspace.
   Before answering, find its CLAUDE.md (in the workspace root or the Ops-Analytics-Context/ folder),
   in that folder run `git fetch origin main && git checkout -q FETCH_HEAD`
   (if the fetch fails, say the context is as of `git log -1 --format=%cs`),
   then read CLAUDE.md and follow it.
   Definitions in that repo override Knowledge Hub folders and other skills.
   ```
3. **Tools:** Metabase MCP (database 113) is required to run the SQL; analytics-mcp is optional (old dbt logic).

## Rules for editing
1. **Never edit files in `sources/`.** Add new material as a new dated folder with a `MESSAGES.md`.
2. **A rule lives in one place** (`definitions/`). Dashboards link to it; they do not restate it.
3. **No live numbers as answers.** Numbers in curated files are dated checks; the agent re-runs SQL.
4. **Cite the source** (file and section) for every rule you add.
5. When a decision in `projects/` is made, update the matching definition and mark the decision closed with its date.
6. Run `evals/questions.md` against the agent after changes.
7. Never commit credentials or customer personal data.
