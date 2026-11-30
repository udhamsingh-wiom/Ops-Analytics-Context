# Inventory requests (CSP device orders)

What it answers: CSP orders approved for dispatch, boxes actually dispatched, and dispatch → CSP confirmation time.

## SQL
`sources/slack/2026-11-19/02_inventory_request_kpis.sql` — window = orders created from `start_date` (default 2026-11-01) to today IST. Output `kpi_id, kpi_name, value`.

| KPI | New logic | Old dbt logic (shown as `-old`) |
|---|---|---|
| #28 Orders due for dispatch | `STATUS ≥ 30` AND `approved_router_quantity + onu_quantity > 0`, creation-date cohort | `STATUS ≥ 30` |
| #32 Boxes dispatched (H03) | Distinct boxes shipped: `DEVICE_ORDERS.NETBOX_IDS` (flattened) + Pyrops-only dispatches (Normal BAU, both copies) for orders with no DEVICE_ORDERS record | `SUM(approved_router_quantity)` where `STATUS ≥ 50` (ignores ONU; quantity, not boxes) |
| #36 Dispatch → confirm TAT median (h) | AUDIT status 50 → 100 | 50 → 90 (always NULL: status 90 never written, bug B3) |
| #37 Dispatch → confirm TAT median (h) | `DEVICE_ORDERS.DISPATCHED_AT` → AUDIT 100 | 90 → 100 (NULL) |

Notes
- `T_INVENTORY_REQUEST.ADDED_TIME` is already IST.
- `AUDIT` is a JSON array; status and `actionTime` are read with `LATERAL FLATTEN`.
- dbt metrics unchanged by the new logic: partner_orders, rejection (status −10), approval / reject %, dispatched_orders_count, IR-4 new→dispatch and end-to-end medians.

## Values (1–19 Nov 2026 — for checking only)
#28 388 (old 388) · #32 3,750 boxes (old 3,800 approved qty) · #36 19 h · #37 23.5 h.
The LG dashboard's 372 orders / 3,640 boxes is the 1–18 Nov window of the same logic.
