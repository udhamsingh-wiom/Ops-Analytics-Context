# KPI catalogs — index by KPI ID

Each catalog lists every KPI ID with its **exact SQL output row** (`kpi_id` + `kpi_name`), its meaning, the breakdowns it has, the caveats to always state, its fallback, and a dated check value.
IDs come from the gap analysis (`sources/slack/2026-11-19/DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md`).

| KPI ID | Catalog | SQL |
|---|---|---|
| `#1`–`#22`, `N1`–`N13` | [device-funnel.md](device-funnel.md) | 01 |
| `#28`, `#32`, `#36`, `#37` (and `#28-old`, `#32-old`) | [inventory-requests.md](inventory-requests.md) | 02 |
| `#41`–`#43` (and `a`–`d` sub-rows), `M1`–`M19`, `M17h1`–`M17h3` | [device-movement.md](device-movement.md) | 03 |
| `L1`, `L3`, `L6`–`L18`, `L26`–`L28` | [lg-daily.md](lg-daily.md) | 04a |
| `L2`, `L4`, `L5`, `L19`–`L25`, `L29`–`L32` | [lg-daily.md](lg-daily.md) | 04b |
| `#23`–`#27`, `#29`–`#31`, `#33`–`#35`, `#38`–`#40` | not in repo SQL: analytics-mcp, unchanged dbt logic | — |
| `#44`–`#49` (CT-2 pickup recovery) | not in repo SQL: analytics-mcp | — |
| `DA-2` (`location_summary_at_day_start`) | not a KPI to answer with: dbt model with bug B2 ([projects/dbt-inventory-request.md](../projects/dbt-inventory-request.md)) | — |

Optimized queries for some KPIs (same values as the SQL file, much faster), with their logic, tables, columns and validation: [specs/](specs/README.md).

There is no `#4` row on its own: SQL 01 outputs it as `#4/N3`.
dbt status of each existing metric (🔴 change / 🟡 impacted / 🟢 no change): [projects/dbt-inventory-request.md](../projects/dbt-inventory-request.md) and gap analysis §2.

## Adding or changing a KPI
1. Add the row to the catalog with its exact `kpi_name` from the SQL, the meaning, a check value with its date, and any caveat to always state.
2. Add the user wording to [question-map.md](../question-map.md).
3. Add an eval to [evals/questions.md](../evals/questions.md).
