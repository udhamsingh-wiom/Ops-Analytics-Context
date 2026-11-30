# Project: align dbt `models/inventory_request` with the new KPI logic

Owner: Udham Singh (analysis) · dbt implementation: Saumya Kumar · Status: sent for review 19 Nov.

## Progress observed in the semantic layer (2026-11-30)
Read from analytics-mcp metric and dimension descriptions, plus one spot check (see [../data-sources/analytics-mcp.md](../data-sources/analytics-mcp.md)). Not confirmed by Saumya in the sources.
- **Landed:** `inventory_model` funnel metrics (F1–F4, `status_location`, `is_finance_invoiced`, buckets, 15-day account churn, `fresh_grn_devices`); `orders_due_for_dispatch`, `boxes_dispatched_h03`, `ir4_dispatch_to_confirm_tat_median`; `ir4_dispatch_to_deliver_tat_median` marked deprecated.
- **Not landed:** `fct_device_state_movement` (movement metrics are still `fct_device_location_movement`, old logic); `fct_lg_daily_log` (no LG metrics found).
- Decisions as implemented: 1 → `is_finance_invoiced` filter column; 2 → `status_location` added alongside `current_location`; 3 → `device_dispatch_to_partner` kept, `boxes_dispatched_h03` added; 4 → `store_group_id` not filtered (per the `last_recharge_expiry` description).
Full doc: `sources/slack/2026-11-19/DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md` (dbt commit `8a727ae`, read-only review).

## Summary (49 existing metrics)
🔴 18 change + `location_summary_at_day_start` + foundation F1–F5 · 🟡 11 impacted · 🟢 20 no change · 🆕 68 new (13 N, 23 M, 32 L) · 🐞 8 bugs.

## Open decisions (§6) — as written on 19 Nov (see progress above for what was implemented)
1. **Universe:** switch `inventory_model` to finance-invoiced devices, or add `is_finance_invoiced` as a filter? (Recommended: filter.)
2. **Location:** replace `current_location` with the status rule, or add `status_location` alongside? Affects CT-2 and IM-5 / IM-6.
3. **Dispatch metric:** keep `device_dispatch_to_partner` and add `boxes_dispatched_h03`, or replace? (Recommended: keep both, add `onu_quantity`.)
4. **Paid-plan basis:** keep `OTP='DONE' AND DEVICE_LIMIT=10` without `store_group_id=0`?

## Bugs in current dbt code (§3)
| ID | Where | Problem |
|---|---|---|
| B1 | int_inventory_model_first_grn | `first_grn_date` = invoice_date, not GRN date |
| B2 | location_summary_at_day_start | compares MAC to 'Router'/'Invalid' (no-op filter); MAC-only join |
| B3 | int_t_inventory_request_tat | status 90 never in AUDIT → dispatch→deliver / deliver→confirm NULL |
| B4 | stg_inventory_model_pyrops_grn | no Normal BAU filter |
| B5 | int_inventory_model_status_flags | retired taken from an arbitrary row |
| B6 | int_inventory_model_status_flags | e_waste matched by MAC from t_device only |
| B7 | int_inventory_model_last_recharge | latest created_on row, not max expiry |
| B8 | all Pyrops models | legacy copy only; Gurgaon missing |

## Plan (§5)
Sources → staging union views per Pyrops table → intermediates (`int_device_unusable_bucket`, `int_customer_recharge_state`, `int_device_status_location`) → new columns on `inventory_model` → new facts `fct_device_funnel_monthly`, `fct_device_state_movement`, `fct_lg_daily_log` → schema.yml metric updates → fix B1–B8.
Acceptance tests: funnel Aug'26 (as_of 2026-09-01, sheet rules) System 377,707 / fwo 65,880 / Usable 310,450; movement Oct'26 Partner 33,958 / Wiom 85,117 / Unusable 122,563 / c2c 103; LG 16 Nov All due 18 / H03 210 / in full 18, 17 Nov return received 190 (RA 96 / Partner 94), damage 92, H10 238.

## What this means for answers
Funnel and order metrics from `DBT_INVENTORY_REQUEST.*` / analytics-mcp now follow the new rules; movement metrics do not yet. Check the alignment table in [../data-sources/analytics-mcp.md](../data-sources/analytics-mcp.md) before quoting one.
