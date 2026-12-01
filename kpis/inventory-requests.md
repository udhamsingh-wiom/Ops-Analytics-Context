# Inventory Request KPIs (CSP device orders)

**Answers:** CSP orders approved for dispatch, boxes actually dispatched, and dispatch → CSP confirmation time.
**Primary source:** SQL `02` (`sql/02_inventory_request_kpis.sql`, updated 2026-12-01; the 19 Nov original in `sources/slack/` is out of date). Output `kpi_id, kpi_name, value`. Runs in about 15–20 s.
**Default window:** orders **created** from the 1st of the month → yesterday (IST). Always set both `start_date` and `end_date` ([../sql/runbook.md](../sql/runbook.md)): the file's `start_date` is hard-coded to 2026-11-01.
With the same window, `#28` = LG `L6` (All zones): same logic, same number. `#32` and LG `L7` count the same boxes, but `#32` counts each box once per window while `L7` counts it once per day and zone, so `L7` ≥ `#32` (1–30 Nov 2026: `#32` 5,795, `L7` 5,855, because some boxes were shipped for orders of more than one day). For a zone split, use `L6` / `L7` in [lg-daily.md](lg-daily.md) and say that `L7` counts per day.
**Breakdowns:** none (no zone, no ONT / Router).
**Fallback** (only if 02 cannot run): the analytics-mcp metric in the last column.

**Always say:** the window is a creation-date cohort, and recent days will still change (orders created recently may not have been approved or dispatched yet).
**Order source (2026-12-01):** `T_INVENTORY_REQUEST` stopped syncing on 2026-11-23 13:37 UTC. Like the LG Daily Log, SQL 02 takes orders created on or after `do_cutover_date` = 22 Nov 2026 from CSP OS `DEVICE_ORDERS` (`approved_at` set, `quantity_approved` > 0): `#28` counts them, `#32` counts their `NETBOX_IDS`; Pyrops-only boxes count only before 22 Nov ([lg-daily.md](lg-daily.md), order source).
**Always say when the window includes 22 Nov 2026 or later:** orders from 22 Nov come from `DEVICE_ORDERS`; `#28-old`, `#32-old`, `#36` and `#37` need IR status / AUDIT, so they cover only orders created before 22 Nov.

Values = orders created 1–19 Nov 2026. They are for checking magnitude only.

| ID | `kpi_name` (exact) | Meaning | Check | analytics-mcp fallback |
|---|---|---|---:|---|
| `#28` | `Orders due for dispatch (STATUS>=30 and router+ONU qty>0)` | Approved orders (`STATUS ≥ 30`) with approved router + ONU quantity > 0 | 388 | `orders_due_for_dispatch` |
| `#28-old` | `warehouse_approved_orders (dbt today: STATUS>=30)` | Old dbt logic, for comparison only | 388 | — |
| `#32` | `Boxes dispatched H03 (distinct boxes shipped)` | Distinct boxes shipped for those orders: `DEVICE_ORDERS.NETBOX_IDS`, plus Pyrops-only dispatches (Normal BAU, both copies) for orders with no DEVICE_ORDERS record | 3,750 | `boxes_dispatched_h03` |
| `#32-old` | `device_dispatch_to_partner (dbt today: SUM approved_router_quantity, STATUS>=50)` | Old dbt logic: approved router **quantity**, not boxes; ignores ONU | 3,800 | — (`device_dispatch_to_partner` is this old metric) |
| `#36` | `Dispatch->confirm TAT median hours (AUDIT 50 -> 100)` | Median hours from AUDIT status 50 (dispatched) to 100 (confirmed by CSP) | 19 | `ir4_dispatch_to_confirm_tat_median` |
| `#37` | `Dispatch->confirm TAT median hours (DEVICE_ORDERS.DISPATCHED_AT -> AUDIT 100)` | Median hours from the box-level dispatch time to AUDIT 100 | 23.5 | — |

Answer `#28`, `#32` and `#36`; show the `-old` rows only when the user asks how dbt differs.
**Always say for `#36`:** also give `#37`. They use different dispatch timestamps. The old dbt dispatch → deliver median is always NULL, because status 90 is never written (bug B3).
`DEVICE_ORDERS` is joined on `ORDER_ID` (`DISPATCH_REF` is NULL since the 2026-11-23 re-sync; [known issue 20](../known-issues.md)). Check, 2026-12-01, orders created 1–19 Nov: `#28` 393 · `#32` 3,815 · `#36` 19 · `#37` 25 (the 19 Nov original gave `#37` = NULL). Orders created 22–30 Nov: due 21 · 22 · 16 · 18 · 17 · 17 · 16 · 21 · 18 per day; the original returned 20 · 15 and then 0. Full file, orders created 1–30 Nov: `#28` 598 (432 IR + 166 DEVICE_ORDERS) · `#32` 5,795 · `#36` 19 · `#37` 23.

## Status codes (`T_INVENTORY_REQUEST.STATUS`)
−10 declined · 10 NEW · ≥ 30 approved · 50 DISPATCHED · 90 DELIVERED (never written; bug B3) · 100 confirmed by CSP. `AUDIT` is a JSON array read with `LATERAL FLATTEN`. `ADDED_TIME` is already IST.
For orders from 22 Nov 2026 the LG Daily Log uses `DEVICE_ORDERS.approved_at` instead of these codes: set = passed the cap check (APPROVED / DISPATCHED / FULFILLED, or REJECTED by TIMEOUT after dispatch).

## Not in the output (use analytics-mcp, unchanged dbt logic)
`partner_orders`, rejection reasons (status −10), approval / reject %, `dispatched_orders_count`, IR-4 new → dispatch and end-to-end medians (#27, #29–#31, #33–#35, #38–#40).

Sources: gap analysis §2.2; header and final SELECT of SQL 02.
