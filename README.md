# Ops-Analytics-Context

Context for the Wiom Ops analytics agent (ROS Agent Studio): device funnel, device movement, LG logistics and CSP order KPIs on Snowflake `PROD_DB`.
The agent reads [CLAUDE.md](CLAUDE.md) first.

## Layout
```
CLAUDE.md                 agent entry point: scope, refresh, the fixed 6-step answer procedure, answer template, hard rules
question-map.md           step 1: user wording → KPI ID, source and default; ambiguous words; not derivable
kpis/                     step 2: one catalog per dashboard; every KPI ID with its exact SQL output row, caveats, fallback
sql/runbook.md            steps 3–5: parameter rules and exact lines to change, running large files, sanity checks
definitions/              business rules, written once (F1–F5, zones, glossary)
known-issues.md           inconsistencies and open questions
data-sources/             tables used, grain, feed ends; analytics-mcp alignment
projects/                 in-flight work (dbt alignment) and its open decisions
sources/slack/<date>/     original Slack messages and files, unedited (MESSAGES.md lists them)
evals/questions.md        test questions with expected answers
```

## Connecting it to the ROS agent
The agent can be a multi-purpose worker; this repo is reference knowledge it consults only for Ops device/logistics tasks. The repo is public, so no token is needed.

1. **Repository — choose one:**
   - **On demand (recommended for a multi-purpose agent):** leave "Repo to check out" empty. The agent clones this repo itself when an Ops task needs it, and the node's repo slot stays free for real work (other repos, "Pick the repo from the request").
   - **Pre-checked-out:** set "Repo to check out" to `https://github.com/udhamsingh-wiom/Ops-Analytics-Context.git`. Simpler, but it occupies the node's repo slot.
   Either way, ROS clones once and then skips the clone, so the refresh step below is required.
2. **Extra system prompt** — paste this; it works with both options:
   ```
   You are a multi-purpose agent. Ops-Analytics-Context is your reference knowledge for Wiom Ops
   device and logistics data (device counts, usable/unusable, locations, movements, pickups, CSP orders,
   dispatch, returns, warehouse, damage/RMA, and their KPIs and SQL).
   Only when a task involves that data: find the repo's CLAUDE.md (workspace root, Ops-Analytics-Context/
   or ops-context/); if there is none, run
   `git clone --depth 1 https://github.com/udhamsingh-wiom/Ops-Analytics-Context.git ops-context`.
   In that folder run `git fetch origin main && git checkout -q FETCH_HEAD`
   (if the fetch fails, say the context is as of `git log -1 --format=%cs`), then read CLAUDE.md and follow it.
   Its definitions override Knowledge Hub folders and other skills for that data.
   Secondary source: analytics-mcp (dbt semantic layer) for metrics the repo does not cover;
   CLAUDE.md says which of its metrics match the repo. If they conflict, the repo wins.
   For all other tasks, work normally and do not read the repo.
   ```
3. **Tools:** Metabase MCP (database 113) is required to run SQL. analytics-mcp is the secondary knowledge source (it compiles SQL; Metabase runs it).

## Rules for editing
1. **Never edit files in `sources/`.** Add new material as a new dated folder with a `MESSAGES.md`.
2. **A rule lives in one place** (`definitions/`). KPI catalogs link to it; they do not restate it.
3. **One KPI, one place, one source.** Each KPI ID has exactly one row in `kpis/`, with its exact SQL `kpi_name`, one primary source and at most one fallback. Each user wording maps to one KPI in `question-map.md`.
4. **Parameter rules live only in `sql/runbook.md`.** Catalogs state the default window, but never their own variant of it.
5. **No live numbers as answers.** Numbers in curated files are dated checks; the agent re-runs SQL.
6. **Cite the source** (file and section) for every rule you add.
7. When a decision in `projects/` is made, update the matching definition and mark the decision closed with its date.
8. Adding a KPI: catalog row + question-map wording + eval (see [kpis/README.md](kpis/README.md)).
9. Run `evals/questions.md` against the agent after changes, including the ★ consistency test.
10. Never commit credentials or customer personal data.
