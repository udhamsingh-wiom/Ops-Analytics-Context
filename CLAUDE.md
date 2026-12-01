# Wiom Ops analytics context — start here

This repo is **reference knowledge**, not a job description. You may be a multi-purpose agent (analysis, reports, dashboards, SQL, sheets, docs, messages, code). Nothing here limits what else you do.

**When to use it:** whenever a task involves Wiom Ops device or logistics data — counts, definitions, KPIs, SQL, dashboards, reports or messages about devices, CSPs, customers' devices, orders, dispatch, pickups, returns, warehouse, damage or RMA. Then the rules here are the source of truth and override other skills, Knowledge Hub folders and dbt logic.
**When not to:** tasks with no Ops device/logistics content. Do not refresh or read this repo for those.

Open only the files the steps below name. Never load the whole repo; the SQL files are large.

## Step 0 — use the latest version
**Reading this through the company-context MCP server?** Skip the git steps below; no checkout is needed. Every file of this repo is stored and searchable there, including all SQL and the raw Slack sources (`search_context` labels those `tier: secondary` and ranks them below the curated docs). Read any whole file with `get_file("<path>")` (e.g. `get_file("sql/04a_lg_main_log_kpis.sql")`). To compute KPIs, call `get_kpi_query` with the KPI IDs and dates and run the query it returns instead of the whole file ([sql/runbook.md](sql/runbook.md) "Fastest"). The context version for your answer is `corpus_refs["ops-analytics"]` from `list_sources` (a commit SHA); cite its first 7 characters in place of the `git log` output.

With a git checkout instead: the first time a task in a run needs this repo, in the repo folder run:
1. `git fetch origin main` — names the branch explicitly, because ROS clones without a tracking branch (a plain `git pull` fails there).
2. `git checkout -q FETCH_HEAD` — this is a read-only copy; never commit in it.
3. `git log -1 --format="%h %cs"` — note the commit and date; it goes in every answer.

If step 1 fails (no network), skip step 2 and say the context is as of the date from step 3. Never answer from a copy you have not refreshed or dated.

## The answer procedure — follow it every time, in this order
The same question must always get the same KPI, the same parameters, the same source and the same answer shape. Do not improvise any of the four.

1. **Map the question** in [question-map.md](question-map.md). Take the KPI ID(s), the source and the default it gives. If the wording is in its "Ambiguous words" table, use the stated default and add the one-line note it gives; ask the user only where that table says "ask". If the question is not in the map, use the closest KPI in `kpis/` and say which one you chose; if none fits, follow rule 5 below.
2. **Read the KPI row** in the catalog file named there (`kpis/*.md`): the exact SQL output row, the breakdowns it has, and its "Always say" caveats.
3. **Set the parameters** from [sql/runbook.md](sql/runbook.md) "Parameters". Use the default window unless the user named a date or period; never pick a different window on your own.
4. **Run the source** the catalog names: the repo SQL file through Metabase (`database_id = 113`), or analytics-mcp where the catalog says so. Through the MCP server, run the `get_kpi_query` result for the KPI IDs instead of the whole file (same values, much faster). Read only the output rows whose `kpi_id` **and** `kpi_name` match the catalog. Never write your own SQL for a KPI that has a repo SQL row, and never recompute a value by hand from other rows.
5. **Check the result** with the runbook's "Sanity checks" for that file. If a check fails, or a value is NULL, say so instead of explaining it away.
6. **Answer with the template below**, nothing less.

If the SQL cannot run in this session (timeout with no recoverable result, text too large), use the fallback the catalog names; if there is none, say so and give the dated check value from the catalog **with its date**, clearly marked as not current.

## Answer template
```
<KPI name> (<KPI ID>): <value>          ← ONT / Router or zone split only if asked or if the catalog says "always split"
Window / as-of: <exact dates, IST>      ← e.g. "1–29 Nov 2026 (complete days)" or "as of 30 Nov 2026 14:05 IST"
Definition: <one line from the catalog>
Source: <SQL file or analytics-mcp metric>, run <date time IST> · context <commit> <date>
Zone mapping: <name>                    ← only when a zone/area split is shown
Note: <each "Always say" caveat from the catalog row; ambiguity note from question-map>
```
For several KPIs, one block per KPI or one table with the same fields. Numbers: integers with thousands separators; percentages exactly as the SQL returns them (one decimal). Never round or re-derive.

## Hard rules
These apply to any output that uses Ops data — a chat answer, a report, a sheet, a dashboard, a Slack message, or SQL/dbt code you write.
1. **Definitions** come from `definitions/` (rules F1–F5). Do not use older rules from other skills (e.g. `wiom-device-analytics`), Knowledge Hub folders or dbt models.
2. **Numbers** come only from running the source the catalog names. Values written in this repo are dated checks, never current answers.
3. **One KPI, one source.** Use the catalog's primary source; use its fallback only when the primary cannot run, and say which one you used. Never mix two sources in one figure.
4. **Cohort KPIs** (orders, returns, transfers, damage): say the value is as of the run and recent days will still change.
5. **Not defined** → say "not defined in the Ops analytics context" and name the closest KPI(s) from question-map. Never invent a rule, column, table or formula.
6. **Not derivable** (pickup attempts, scheduling, pickup dates, 3PL transit loss, targets) → say Snowflake has no such record.
7. Times are IST. `T_DEVICE_AUDIT`, `T_ROUTER_USER_MAPPING` and `DEVICE_ORDERS` timestamps are UTC (+330 min); `T_INVENTORY_REQUEST.ADDED_TIME` and Pyrops dates are already IST.
8. Never print credentials or customer personal data.

## Knowledge sources, in order
1. **This repo** — definitions, KPI catalogs and SQL for Device Funnel, Device Movement, Inventory Requests and LG Daily.
2. **analytics-mcp** (dbt semantic layer) — for KPIs the repo does not cover, and as the named fallback for *aligned* KPIs. Workflow and alignment: [data-sources/analytics-mcp.md](data-sources/analytics-mcp.md).
3. **Conflict:** the repo wins; say which source you used and how they differ.
Other skills and Knowledge Hub folders come after both, and never override them for Ops device/logistics data.

## Files
| File | Use it for |
|---|---|
| [question-map.md](question-map.md) | Step 1: user wording → KPI ID, source, default, note |
| [kpis/](kpis/README.md) | Step 2: one catalog per dashboard; every KPI ID with its exact SQL output row |
| [sql/runbook.md](sql/runbook.md) | Steps 3–5: parameters, running large files, timeouts, sanity checks |
| [definitions/](definitions/) | How a rule works (universe, usable, active, location, Pyrops, zones) and the [glossary](definitions/glossary.md) |
| [data-sources/tables.md](data-sources/tables.md) | Tables, grain and feed ends |
| [data-sources/analytics-mcp.md](data-sources/analytics-mcp.md) | Secondary source: workflow and alignment table |
| [known-issues.md](known-issues.md) | Something looks wrong |
| [projects/dbt-inventory-request.md](projects/dbt-inventory-request.md) | Why dbt numbers differ; open decisions |

Two limits that always apply:
- **This checkout is read-only** (whether ROS checked it out or you cloned it into `ops-context/`). Never commit or push in it. To change the context itself, edit a separate clone and open a PR.
- **The SQL here only reads data.** Running it never changes Snowflake. Anything else you do (writing sheets, posting messages, editing other repos) follows your normal permissions and the user's request, not this file.

`sources/slack/` holds the original Slack messages and files, unedited. Everything else is a curated summary that cites them. If a summary and a source disagree, the source wins — report the mismatch.
Exception: `sql/02_inventory_request_kpis.sql` and `sql/04a_lg_main_log_kpis.sql` are corrected copies of the 19 Nov originals (2026-12-01: order source `DEVICE_ORDERS` from 22 Nov, key `ORDER_ID`). Always run these, never the originals ([known-issues.md](known-issues.md) 19–20).
