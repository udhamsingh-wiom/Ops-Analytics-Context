# SQL runbook — parameters, running, checks

Runnable SQL: `01`, `03` and `04b` are in `sources/slack/2026-11-19/`; `02` and `04a` are the corrected copies in this folder (`sql/`, updated 2026-12-01 for the order-source change). Run it with the Metabase MCP SQL tool on `database_id = 113` (Snowflake `PROD_DB`). Every file is one read-only statement.
**Never edit the files.** Change parameters only in the text you send, and only the lines listed below.
No checkout? Read each file through the company-context MCP server with `get_file`, using the paths below (e.g. `get_file("sources/slack/2026-11-19/04b_lg_v2_block_kpis.sql")`, `get_file("sql/02_inventory_request_kpis.sql")`); it returns the exact file text.

## Fastest: run only the KPIs you need (`get_kpi_query`)
Through the company-context MCP server, do not run a whole file for a few KPIs. Call `get_kpi_query(kpi_ids=[...], start_date=..., end_date=..., as_of=...)` and run the `sql` it returns with the Metabase SQL tool. It is the same file with everything those KPIs do not need removed (other KPI rows, unused CTEs, columns and joins), so the values are the same as the full file's. `list_kpis` lists the IDs and the file each comes from.
- **Dates:** pass literal `YYYY-MM-DD` dates from Step B below instead of editing lines (Step C). The tool sets the same lines: 02 `start_date` / `end_date`; 03 `month_start_date` / `month_end_date`; 04a / 04b `kpi_from` (= `start_date`) / `end_date`, leaving the look-back `params.start_date` alone; 01 `as_of_date` = `as_of` (`'YYYY-MM-DD'::TIMESTAMP_NTZ`, so for "end of D" pass D+1). Always pass `start_date` and `end_date` for 02, 03, 04a and 04b, and `as_of` for 01 unless the as-of is now. The result's `parameters` shows the dates the query uses: quote them in the answer.
- **One file per call:** IDs from different files need separate calls (the tool says which file each ID is in).
- **Sanity checks:** include the IDs the check below needs in the same call (e.g. 04b `L19`, `L20`, `L21`, `L23`, `L24`; 01 `#1`, `#2`, `#3`). Rows a requested KPI is computed from (ratio inputs) come back too and are listed in `added_ids`.
- **Speed (1–30 Nov 2026):** 04a `L6` + `L7` ran in 38 s (8 KB of SQL instead of 120 KB); 02 `#28` + `#32` in 16 s.
- **Optimized specs (03):** most 03 KPIs share one large base (about 2 minutes for a month). For two groups, `get_kpi_query` returns an optimized query proven equal to SQL 03 (`optimized: true`, `spec_uri` explains the logic, tables and columns): pickups, deliveries and CSP / RA pickups (`#42`, `#42a`, `#42b`, `M10`–`M13`, `M16`), and balances (`M1`–`M6`, `M18`). Each runs in about 20–25 s; ask for one group per call. Other 03 KPIs (`#41`, `#43`, `M7`–`M9`, `M14`, `M15`, `M17`, `M19`) still use the full base: expect a timeout and use "Running large files". See [../kpis/specs/README.md](../kpis/specs/README.md).
- Read the output and run the checks exactly as below; the row layout is the file's.

## Files
| Code | File | Output columns | Size · runtime |
|---|---|---|---|
| 01 | `01_inventory_model_funnel_kpis.sql` | `kpi_id, kpi_name, ont, router, total` | 22 KB · ~75 s (may hit the tool timeout) |
| 02 | `sql/02_inventory_request_kpis.sql` | `kpi_id, kpi_name, value` | 8 KB · ~15–20 s |
| 03 | `03_movement_kpis.sql` | `kpi_id, kpi_name, total, ont, router` | 54 KB · long; expect a timeout |
| 04a | `sql/04a_lg_main_log_kpis.sql` | `kpi_id, kpi_name, all_zones, delhi, mumbai, bharat` | 120 KB · 110–160 s; often too large for one call |
| 04b | `04b_lg_v2_block_kpis.sql` | `kpi_id, kpi_name, all_zones, delhi, mumbai, bharat` | 35 KB · ~20 s |

Do not use `2026-11-18/lg_daily_log_all.sql` or `lg_dashboard_v2_block.sql` for answers: their `end_date` is fixed at 2026-11-17. 04a / 04b contain them with a live `end_date`.
Do not use `sources/slack/2026-11-19/02_…` or `04a_…` for answers: they predate the 2026-12-01 order-source change (orders from 22 Nov undercount or are blank; `#37` NULL). Known issues 19–20.
Breakdowns: 01 and 03 split by device group only (ONT / Router); 04a / 04b split by zone only; 02 has neither. No file splits a KPI any other way — see question-map "Dimensions".

## Parameters

### Step A — get today's IST date first
Run `SELECT CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS today_ist`. Use it to compute the literal dates below and to label the answer. Always substitute **literal dates** so the answer can state them exactly.

### Step B — pick the window (same rule for every question)
| User says | Snapshot KPIs (01) `as_of_date` | Flow KPIs (02, 03, 04a, 04b) window |
|---|---|---|
| nothing / "now" / "current" / "this month" / "MTD" | now (leave the file default) | **1st of the month of yesterday → yesterday** (complete IST days). On the 1st of a month this is the whole previous month |
| "today" | now | Flow KPIs use complete days only: give 1st → yesterday and say today is not complete |
| "yesterday" / a single day D | start of D+1 (`'D+1'::TIMESTAMP_NTZ`) | D → D |
| "last month" / a named month M | start of the next month (e.g. Oct → `'2026-11-01'`) | 1st of M → last day of M |
| "as of <date> D" / "end of D" | start of D+1 | 1st of D's month → D |
| a range A → B | start of B+1 (and say a snapshot has no range) | A → B (03 is built for one calendar month: run a longer range month by month and add flows, never balances) |
LG files (04a / 04b) have data from 2026-09-01 only (`params.start_date`, do not change it). A window starting earlier → say so.

### Step C — replace exactly these lines
| File | Find (as written in the file) | Replace with |
|---|---|---|
| 01 | `CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::TIMESTAMP_NTZ AS as_of_date` (line 7) | `'YYYY-MM-DD'::TIMESTAMP_NTZ AS as_of_date` — only when the as-of is not "now". Leave line 230 (`snapshot_date`) alone |
| 02 | `DATE '2026-11-01' AS start_date` | `DATE 'YYYY-MM-DD' AS start_date` — **always**; the file's start date is hard-coded |
| 02 | `CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE AS end_date` | `DATE 'YYYY-MM-DD' AS end_date` — **always** (default = yesterday) |
| 03 | the expression before `AS month_start_date` (line 18) | `DATE 'YYYY-MM-DD'` — **always** |
| 03 | the expression before `AS month_end_date` (line 19) | `DATE 'YYYY-MM-DD'` — **always** (default = yesterday). CLOSING = state at the start of the day after |
| 04a, 04b | `DATEADD('day', -1, CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())::DATE) AS end_date` | `DATE 'YYYY-MM-DD' AS end_date` — only when the window does not end yesterday |
| 04a, 04b | `DATE_TRUNC('month', p.end_date) AS kpi_from` (in the `kp` CTE near the end) | `DATE 'YYYY-MM-DD' AS kpi_from` — only when the window does not start on the 1st of end_date's month |
Run 04a and 04b with the same dates when an answer uses both.

## Running large files
- Through the MCP server, use `get_kpi_query` first (above): it avoids most timeouts and the "too large to send" problem.
- **If a call times out**, the query usually keeps running in Snowflake. Find it and read its result:
  1. `SELECT query_id, execution_status, start_time FROM TABLE(INFORMATION_SCHEMA.QUERY_HISTORY_BY_USER()) WHERE query_text ILIKE '%<a distinctive comment line from the file>%' ORDER BY start_time DESC LIMIT 5`
  2. When `execution_status = 'SUCCESS'`: `SELECT * FROM TABLE(RESULT_SCAN('<query_id>'))` (results are cached 24 h).
  Check that the run you read used the dates you need (look at `query_text`). Never reuse a run with other dates.
- **If the text is too large to send** (04a): re-run a previous successful run from history instead of pasting it — `EXECUTE IMMEDIATE` the `query_text` from `QUERY_HISTORY_BY_USER` with only the date literal changed (history is kept 7 days; method from `sources/slack/2026-11-18/COLUMN_STATUS.md`, 18 Nov refresh note). If no recent run exists, use the fallback in [../kpis/lg-daily.md](../kpis/lg-daily.md).

## Reading the output
- Take only rows whose `kpi_id` **and** `kpi_name` match the catalog row. Several KPI IDs have several rows (e.g. `#7`, `M16`, `L10`).
- `kpi_name` values that end in a variable part (`'Usable at ' || loc_group`, `'Matrix ' || ps || ' -> ' || st`, …) are listed in the catalogs with their possible values.
- Percent rows are already in % with one decimal; ratio rows in 04a / 04b are ratios of window sums, not averages of daily ratios.
- 04a / 04b rows marked "(latest day)" are end-of-day stocks on the last day in the window that has a value — say which day.
- NULL in an LG zone or ratio row means the denominator was 0 or the feed had ended (see [../data-sources/tables.md](../data-sources/tables.md) feed ends). Say which; never report NULL as 0.

## Sanity checks (run on every result before answering)
| File | Check |
|---|---|
| 01 | `#2 + #3 = #1`; the four `N7` rows add up to `#2`; `#12 Active = #11` |
| 02 | `#28 ≤ #28-old`; `#36` and `#37` not NULL |
| 03 | For each state, `M6 + M7 − M8 = closing` (M1–M5); `M17 = M17h1 − M17h2 + M17h3`; `M16 Total = CSP Picked + RA Picked` |
| 04b | `L19 = L20 RA + L20 Partner`; `L19 = L21 + L24`; `L23 passed + L23 failed = L21` |
| 04a / 04b | `all_zones = delhi + mumbai + bharat` on flow count rows (not on % rows; "(latest day)" rows only when all zones share the same last day) |
If a check fails, report the numbers and the failed check; do not adjust anything.
