# KPI index

Every KPI ID used in the sources → where it is defined → which SQL returns it. IDs come from the gap analysis (`sources/slack/2026-11-19/DBT_INVENTORY_REQUEST_KPI_GAP_ANALYSIS.md`).
dbt status: 🔴 change required · 🟡 impacted (inherits new rules) · 🟢 no change · 🆕 new.

## Existing dbt metrics #1–#49
| IDs | Metrics | dbt model | Status | SQL |
|---|---|---|---|---|
| #1–#3 | total, usable, unusable devices | inventory_model | 🔴 | 01 |
| #4–#8 | financial_written_off, traded, e_waste, operations_written_off, old_business devices | inventory_model | 🔴 (source / meaning) | 01 |
| #9 | retired_devices | inventory_model | 🟡 | 01 |
| #10 | earning_devices (= is_paying) | inventory_model | 🟡 | 01 |
| #11 | grace_active_devices → rename `customer_active_devices` | inventory_model | 🔴 (inputs) | 01 |
| #12 | active_vs_churned_devices | inventory_model | 🔴 | 01 |
| #13–#21 | non_earning, utilization %, earning %, partner deployed / pool / efficiency %, partner / warehouse / customer ageing | inventory_model | 🟡 | 01 |
| #22 | fresh_grn_devices | inventory_model | 🔴 | 01 |
| #23–#26 | reuse rate, hidden sums (installed customers, dispatches, is_lost) | inventory_model | 🟢 | — |
| #27, #29–#31, #33–#35, #38–#40 | partner_orders, rejections, approval / reject %, dispatched count, IR-4 count / new→dispatch / end-to-end, approved qty, price | fct_inventory_request | 🟢 | — |
| #28 | warehouse_approved_orders → orders due for dispatch | fct_inventory_request | 🔴 | 02 |
| #32 | device_dispatch_to_partner → boxes dispatched H03 | fct_inventory_request | 🔴 | 02 |
| #36, #37 | dispatch→deliver, deliver→confirm medians | fct_inventory_request | 🔴 (bug B3) | 02 |
| #41–#43 | location movement, pickup from customer, return in warehouse | fct_device_location_movement | 🔴 → new `fct_device_state_movement` | 03 |
| #44–#49 | CT-2 pickup recovery (tickets, within SLA, unrecovered, %) | fct_ct2_pickup_recovery | 🟢 | — |
| DA-2 | location_summary_at_day_start | non-semantic | 🔴 (+ bug B2) | — |

## New KPIs
| IDs | Area | Defined in | SQL |
|---|---|---|---|
| N1–N13 | Device funnel: finance / system, fwo sub-buckets, RMA, usable by flag / location, CSP type, carry fee, churn ageing | gap §4.1, KPI_DICTIONARY | 01 |
| M1–M5 | Closing balance Partner / Wiom / Active / Churned / Unusable | gap §4.2, MOVEMENT dictionary §1 | 03 |
| M6–M9 | Opening, received, sent per state; 5×5 matrix | MOVEMENT §2 | 03 |
| M10–M14 | Pickups / deliveries (swap, destination, source), customer_to_customer | MOVEMENT §3 | 03 |
| M15 | active↔inactive status changes | MOVEMENT §6 | 03 |
| M16 | CSP picked / RA picked / total pickup excl. swap | MOVEMENT §4 | 03 |
| M17 | Gross churn device excl. swap | MOVEMENT §5 | 03 |
| M18, M19 | Closing by usable_flag; all movement buckets | MOVEMENT §6–7 | 03 |
| L1–L5 | Supplier receipt, fresh GRN, QC, supplier TAT | LG dictionary §1 | 04a (L1, L3), 04b (L2, L4, L5) |
| L6–L10 | Orders due, H03, within TAT, in full / fulfilment, order→dispatch TAT | LG §2 | 04a |
| L11–L14 | Accepted by CSP, within delivery TAT, 3PL delivered buckets, rejected on delivery | LG §7 | 04a |
| L15–L18 | Reverse booked, successful attempts, open retrieval (EOD), customer-address collections | LG §3, §7 | 04a |
| L19–L25 | Return receipts (RA / Partner), return GRN, TAT, passed / failed, pending, within 3 d, pass rate | LG §4 | 04b |
| L26–L27 | Return received H10 (GRN date), return pending ≤ / > 30 d | LG §7 | 04a |
| L28–L29 | Boxes sent to / received from other warehouses, transfer TAT | LG §5 | 04a (L28), 04b (L29) |
| L30–L32 | Damage reports, damage origin, RMA | LG §6 | 04b |

SQL files: 01 = `01_inventory_model_funnel_kpis.sql`, 02 = `02_inventory_request_kpis.sql`, 03 = `03_movement_kpis.sql`, 04a / 04b = `04a_lg_main_log_kpis.sql` / `04b_lg_v2_block_kpis.sql`, all in `sources/slack/2026-11-19/`.
