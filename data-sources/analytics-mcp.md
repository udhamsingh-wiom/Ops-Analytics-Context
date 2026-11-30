# analytics-mcp — secondary knowledge source

The dbt semantic layer exposed as an MCP server (`analytics-mcp` in ROS). It holds ~1,980 governed metrics across Wiom, far beyond this repo's scope. It **compiles** SQL only; run the SQL with the Metabase MCP on `database_id = 113`.

Workflow (from the server's own instructions): `list_metrics` (search with `query`) → `describe_metric` → `validate_metric_query` → `query_metric` → run the returned SQL in Metabase. Never invent metric or dimension names.

## Source order
1. **This repo** — definitions (F1–F5), KPI IDs, and SQL for Device Funnel, Device Movement, LG Daily, Inventory Requests.
2. **analytics-mcp** — use only when:
   - the metric is **not in this repo** (e.g. CT-2 pickup recovery, CSP app usage, installs, recharges, tickets), or
   - the repo SQL cannot run in this session **and** the KPI catalog names an aligned metric as its fallback. Say in the answer that it is the fallback (a dbt snapshot, so it can differ slightly from a live repo run).
   Do not use it for a repo KPI just because it is faster: one KPI must always come from the same source, or the same question gets different numbers.
3. If an analytics-mcp metric's definition **conflicts** with a repo definition, the repo wins. Say which source you used and how they differ.

## Alignment with this repo (checked 2026-11-30 from metric descriptions)
| analytics-mcp metric | Repo equivalent | Status |
|---|---|---|
| `total_devices` | #1 System (finance-invoiced universe) | ✅ aligned |
| `usable_devices`, `financial_written_off_devices` | #2, #4 (F2 buckets) | ✅ aligned |
| `customer_active_devices`, `active_vs_churned_devices` (`customer_status`, `churn_age_bucket`) | #11, #12 (F3, 15-day, status_location) | ✅ aligned |
| `earning_device_percentage`, `non_earning_devices`, `device_utilization_rate` | #10, #13–#15 | ✅ aligned |
| `partner_deployed_devices`, `partner_pool_devices`, `partner_device_efficiency` | #16–#18 | ✅ aligned |
| `partner_device_aging`, `customer_device_aging` | #19, #21 | ✅ aligned (usable + finance filter) |
| `fresh_grn_devices` | #22 (both Pyrops copies, GRN date) | ✅ aligned |
| `orders_due_for_dispatch` | #28 / L6 | ✅ aligned |
| `boxes_dispatched_h03` | #32 / L7 H03 | ✅ aligned |
| `ir4_dispatch_to_confirm_tat_median` | #36 (status 50 → 100) | ✅ aligned |
| `device_dispatch_to_partner` | old #32 (approved quantity, STATUS ≥ 50) | ⚠️ different metric — kept as the owner-pinned "devices dispatched" metric. Not boxes; use `boxes_dispatched_h03` for H03 |
| `ir4_dispatch_to_deliver_tat_median` | — | ❌ deprecated (always NULL, bug B3) |
| `device_location_movement`, `device_pickup_from_customer`, `device_return_in_warehouse` (`fct_device_location_movement`) | #41–#43 | ❌ **old logic** (lco/user location rule, not the state model). Use repo `03_movement_kpis.sql` |
| Movement M1–M19, LG L1–L32 | — | ➖ not in analytics-mcp; repo SQL only |
| `recovery_within_sla_percentage`, `total_pickup_tickets`, `device_recovered_within_sla` (CT-2, #44–#49) | not covered in repo | analytics-mcp is the source |

Useful `inventory_model` dimensions: `status_location` (use this, not `current_location`), `location_group`, `usable_flag`, `unusable_bucket`, `unusable_sub_bucket`, `device_group`, `csp_type`, `is_carry_fee_active`, `inv_type`, `churn_age_bucket`, `is_finance_invoiced`.
Note: the `device_type` dimension description still says "Invalid = unusable"; that is outdated text — the usable measures use the bucket rule.

## Spot check (2026-11-30)
Compiled by analytics-mcp, run in Metabase 113 on `DBT_INVENTORY_REQUEST.INVENTORY_MODEL` (snapshot 2026-11-30 16:24 IST): total 377,707 · usable 310,443 · fwo 65,884 · customer-active 88,074 · usable warehouse 92,626 · usable CSP 51,442. Consistent with the repo's 19 Nov run (377,707 / 310,450 / 65,880 / 88,114 / 92,943 / 51,595) given 11 days of data change. Dated check only.
