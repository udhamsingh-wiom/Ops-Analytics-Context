# Wiom Ops analytics context — start here

This repo is **reference knowledge**, not a job description. You may be a multi-purpose agent (analysis, reports, dashboards, SQL, sheets, docs, messages, code). Nothing here limits what else you do.

**When to use it:** whenever a task involves Wiom Ops device or logistics data — counts, definitions, KPIs, SQL, dashboards, reports or messages about devices, CSPs, customers' devices, orders, dispatch, pickups, returns, warehouse, damage or RMA. Then the definitions and rules here are the source of truth and override other skills, Knowledge Hub folders and dbt logic.
**When not to:** tasks with no Ops device/logistics content. Do not refresh or read this repo for those.

Open only the files the task needs. Never load the whole repo; the SQL files are large.

## Step 0 — make sure you have the latest version
The first time a task in a run needs this repo, in the repo folder run:
1. `git fetch origin main` — names the branch explicitly, because ROS clones without a tracking branch (a plain `git pull` fails there).
2. `git checkout -q FETCH_HEAD` — this is a read-only copy; never commit in it.
3. `git log -1 --format="%h %cs"` — note the commit and date.

If step 1 fails (no network), skip step 2 and say in your answer that the context is as of the date from step 3. Never answer from a copy you have not refreshed or dated.

## What it covers
How many devices exist and where they are (warehouse, CSP, customer), usable vs unusable, active vs churned customers, device movements and pickups, CSP orders and dispatch, returns, QC/GRN, transfers, damage and RMA — definitions, KPI IDs, and the SQL that computes them.

Two limits that always apply:
- **This checkout is read-only** (whether ROS checked it out or you cloned it into `ops-context/`). Never commit or push in it. To change the context itself, edit a separate clone and open a PR.
- **The SQL here only reads data.** Running it never changes Snowflake. Anything else you do (writing sheets, posting messages, editing other repos) follows your normal permissions and the user's request, not this file.

## Route the task
| Task is about | Open |
|---|---|
| What a term or code means (H03, fwo, RA, D+1…) | [definitions/glossary.md](definitions/glossary.md) |
| Device counts, usable / unusable, location split, CSP type, churn ageing (snapshot) | [dashboards/device-funnel.md](dashboards/device-funnel.md) |
| Movements in a month, pickups, deliveries, swaps, CSP vs RA picked, gross churn | [dashboards/device-movement.md](dashboards/device-movement.md) |
| Daily logistics by zone: dispatch, CSP acceptance, retrieval, returns, GRN/QC, transfers, damage, RMA | [dashboards/lg-daily.md](dashboards/lg-daily.md) |
| CSP orders, boxes dispatched, dispatch→confirm time | [dashboards/inventory-request.md](dashboards/inventory-request.md) |
| Pickup **recovery SLA** / CT-2 (tickets, recovered within SLA, unrecovered) | **Not in this repo — use analytics-mcp** (`recovery_within_sla_percentage`, `total_pickup_tickets`, `device_recovered_within_sla`). Do not answer with Movement pickups (M10–M16), which count device moves, not SLA recovery |
| Any Ops metric not listed above (installs, recharges, tickets, CSP app, wallets…) | **analytics-mcp** — see [data-sources/analytics-mcp.md](data-sources/analytics-mcp.md) |
| How a rule works (universe, usable, active, location, Pyrops, zones) | [definitions/](definitions/) |
| A KPI ID (#12, N7, M16, L19…) | [kpi-index.md](kpi-index.md) |
| Which table, and how fresh it is | [data-sources/tables.md](data-sources/tables.md) |
| Why dbt / semantic-layer numbers differ | [projects/dbt-inventory-request.md](projects/dbt-inventory-request.md) |
| Something looks wrong | [known-issues.md](known-issues.md) |

## Knowledge sources, in order
1. **This repo** (primary) — definitions, KPI IDs and SQL for the four dashboards.
2. **analytics-mcp** (secondary) — the dbt semantic layer. Use it for metrics this repo does not cover, for a fast governed number on metrics marked *aligned*, or when the repo SQL cannot run. Workflow and the alignment table: [data-sources/analytics-mcp.md](data-sources/analytics-mcp.md).
3. **Conflict:** if an analytics-mcp definition differs from this repo, the repo wins; say which source you used and how they differ.
Other skills and Knowledge Hub folders come after both, and never override them for Ops device/logistics data.

## Rules for Ops numbers and definitions
These apply to any output that uses Ops data — a chat answer, a report, a sheet, a dashboard, a Slack message, or SQL/dbt code you write.
1. **Definitions** come from `definitions/`. The rules F1–F5 there are the agreed new logic. Do not use older rules from other skills (e.g. `wiom-device-analytics`), Knowledge Hub folders or dbt models.
2. **Numbers** come from running the SQL named in the dashboard file — see "Running the SQL" below — or, for metrics marked *aligned* in `data-sources/analytics-mcp.md`, from analytics-mcp. Values written in this repo are dated checks, never current answers. If you cannot run the SQL, say so and give the dated value with its date.
3. **When you report numbers** (in chat, a sheet note, a report or a message), state: dashboard / KPI ID, as-of date or window, zone mapping used, and any feed end or caveat that applies (see `data-sources/tables.md`).
4. **Cohort KPIs** (orders, returns, transfers): say the value is as of the run and recent days will still change.
5. **If the sources do not define something**, say "not defined in the Ops analytics context" and name the closest KPI. Never invent a rule, column or table.
6. **dbt / analytics-mcp numbers**: the Device Funnel (`inventory_model`) and order metrics now use the new rules; `fct_device_location_movement` (#41–#43) still uses the old location logic. Check the alignment table before quoting one, and say so when a metric is not aligned.
7. **Not derivable** items (pickup attempts, scheduling, pickup dates, 3PL transit loss, targets): say Snowflake has no such record.
8. Times are IST. `T_DEVICE_AUDIT` and `T_ROUTER_USER_MAPPING` timestamps are UTC (+330 min); `T_INVENTORY_REQUEST.ADDED_TIME` and Pyrops dates are already IST.
9. Never print credentials or customer personal data.

## Running the SQL
Run with the Metabase MCP SQL tool on `database_id = 113` (Snowflake `PROD_DB`). All files are single read-only statements.

| File (in `sources/slack/`) | Size | Typical runtime | How to run |
|---|---:|---|---|
| `2026-11-19/02_inventory_request_kpis.sql` | 5 KB | seconds | Send the file text as is |
| `2026-11-19/01_inventory_model_funnel_kpis.sql` | 22 KB | ~75 s | Send as is; may hit the tool timeout → see below |
| `2026-11-19/04b_lg_v2_block_kpis.sql` | 35 KB | ~20 s | Send as is |
| `2026-11-19/03_movement_kpis.sql` | 54 KB | long | Send as is; expect a timeout → see below |
| `2026-11-19/04a_lg_main_log_kpis.sql` | 118 KB | 110–160 s | Often too large / slow for one MCP call → see below |

- **Change parameters only in the text you send** (the `params` CTE: `as_of_date`, `month_start_date` / `month_end_date`, `start_date` / `end_date`). Never edit the files in `sources/`.
- **If the call times out**, the query usually keeps running in Snowflake. Find it and read its result:
  1. `SELECT query_id, execution_status, start_time FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_USER()) WHERE query_text ILIKE '%<a distinctive comment line from the file>%' ORDER BY start_time DESC LIMIT 5`
  2. When `execution_status = 'SUCCESS'`: `SELECT * FROM TABLE(RESULT_SCAN('<query_id>'))` (results are cached 24 h).
- **If the text is too large to send** (04a): re-run a previous successful run from history instead of pasting it — `EXECUTE IMMEDIATE` the `query_text` from `QUERY_HISTORY_BY_USER` with only the date literal changed (history is kept 7 days; method from `2026-11-18/COLUMN_STATUS.md`, 18 Nov refresh note). If no recent run exists, say the LG main-log KPIs (L1, L3, L6–L18, L26–L28) cannot be run in this session and give the dated values from `2026-11-19/LG_KPI_DICTIONARY.md`.
- Do not use `2026-11-18/lg_daily_log_all.sql` or `lg_dashboard_v2_block.sql` for current answers: their `end_date` is fixed at 2026-11-17. Use 04a / 04b (end_date = yesterday IST).

## Source of truth
`sources/slack/` holds the original Slack messages and files, unedited. Everything else in this repo is a curated summary that cites them. If a summary and a source disagree, the source wins — report the mismatch.
