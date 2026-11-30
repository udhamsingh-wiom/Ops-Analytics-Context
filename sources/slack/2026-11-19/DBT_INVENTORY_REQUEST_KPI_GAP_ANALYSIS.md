# dbt `models/inventory_request` — KPI gap analysis against the new Device Funnel / Movement / LG logic

**For:** Saumya Kumar (dbt implementation) · **From:** Udham Singh · **Date:** 19 Nov 2026
**Scope:** `dbt-transformations/models/inventory_request` at commit `8a727ae` (19 Nov 2026). This is a read-only review: nothing in the dbt repo was edited.
**Compared against:**
1. **Device Funnel (Summary_v2)**: [KPI_DICTIONARY.md](KPI_DICTIONARY.md), with SQL in [base_device_snapshot.sql](base_device_snapshot.sql) and [kpi_summary_v2_live.sql](kpi_summary_v2_live.sql).
2. **Movement Overview V1**: [MOVEMENT_KPI_DICTIONARY.md](MOVEMENT_KPI_DICTIONARY.md), with SQL in [movement_base.sql](movement_base.sql) and [movement_kpi_live.sql](movement_kpi_live.sql).
3. **LG Daily Dashboard**: [lg_dashboard/LG_KPI_DICTIONARY.md](lg_dashboard/LG_KPI_DICTIONARY.md), with SQL in `lg_daily_log_all.sql` and `lg_dashboard_v2_block.sql`.

All "dbt today" numbers below were queried live from `PROD_DB.DBT_INVENTORY_REQUEST.*` (built 19 Nov 2026, 18:2x IST). All "new logic" numbers come from the live runs on 19 Nov 2026.

---

## 0. Summary

| Verdict | Count | What it means |
|---|---:|---|
| 🔴 **CHANGE REQUIRED** | 18 of 49 metrics + 1 model (`location_summary_at_day_start`) + 5 foundation items (F1–F5) | The dbt logic differs from the agreed logic and the numbers differ materially |
| 🟡 **IMPACTED (no logic change)** | 11 metrics | The metric's own logic stays, but it inherits the new Usable / location definition, so its value moves |
| 🟢 **NO CHANGE REQUIRED** | 20 metrics | Not covered by the new logic, or already matches it |
| 🆕 **NEW KPI TO ADD** | 68 KPIs: 13 funnel (N), 23 movement (M), 32 LG (L) | Exists in the new dashboards, not in dbt |
| 🐞 **Bugs in current code** | 8 (B1–B8) | Independent of the new logic |

**Biggest gaps**

| Area | dbt today | New logic (live) | Gap |
|---|---:|---:|---|
| Device universe (`total_devices`) | 375,528 | 377,707 | 8,851 invoiced devices are missing from dbt; 6,672 dbt devices are not invoiced |
| `usable_devices` | 298,549 | **310,450** | +11,901 |
| `unusable_devices` | 76,979 | **67,257** (fwo 65,880 + RMA dup 1,377) | −9,722 |
| `financial_written_off_devices` | 57,084 | **65,880** | +8,796 (different source table) |
| `traded_devices` | 5,714 | 13,176 (13,128 under fwo + 48) | different source table |
| `e_waste_devices` | 2,855 | 5,225 (4,279 under fwo + 946) | different source table |
| Invalid device type | 6,540 counted **unusable** | counted as Router group, usable | rule change |
| `grace_active_devices` (15 d) | 88,352 | Customer–Active 88,114 | ~matches (−238) ✅ |
| Warehouse (usable at `wiom`) | 81,902 | 92,943 | +11,041 |
| Customer → partner moves, 1–18/19 Nov | 481 | 1,759 pickups to partner | location rule differs (§1.4) |
| `customer_to_customer`, 1–18/19 Nov | 844 | 58 | dbt counts every account change |
| IR-4 dispatch→deliver / deliver→confirm median, Nov | **NULL** | n/a | status 90 never appears in AUDIT (§3, B3) |

---

## 1. Foundation changes (apply first; most metric changes depend on these)

### F1 🔴 Device universe = finance-invoice devices
- **Old (dbt):** `inventory_model_devices_base` = union of five sources (t_device, t_wg_customer_audit, pyrops inward, physical_audit_march24, warehouse_physical_tracking), minus marketplace. Result: 375,528 rows.
- **New:** the device universe is `PROD_DB.PUBLIC.FINANCE_DEVICE_INVOICE_V1` (`device_id`, `invoice_date`, `device_type_1`, `is_in_finance_invoice_date`). It has 377,707 devices and grows as of `invoice_date < as_of`.
  - **Finance** = rows where `is_in_finance_invoice_date = 'finance'`: 372,914.
  - The other 4,793 rows are seeded opening stock.
- **Device type:** use `COALESCE(NULLIF(device_type_1,''), system_type)`.
  - **ONT group** = ONT + PNM.
  - **Router group** = Router + Invalid + blank.
  - Invalid is **no longer unusable** on its own.
- **Implement:** add `is_finance_invoiced`, `invoice_date`, `finance_device_type` to `inventory_model`, and a `device_group` dimension. Either keep the five-source union and expose `is_finance_invoiced` as the filter for the funnel metrics, or switch the universe. **Decision needed:** recommend the filter column, which is non-breaking.
- **Gap:** 368,856 devices overlap; 8,851 invoiced devices are not in `inventory_model` today.

### F2 🔴 Unusable bucket: exclusive priority, new source tables, RMA duplicate, MAC fallback
- **Old (`int_inventory_model_status_flags`):** independent non-exclusive flags from different tables.

  | Flag | dbt source |
  |---|---|
  | obd | `old_business_devices` ∪ t_device lco `274877950645` |
  | retired | `retired_devices` |
  | traded | `traded_device_all` |
  | e_waste | `warehouse_physical_tracking.dispatch_status IN ('Will Dispose','Dispatched For Dispose Off')` |
  | ops_written_off | `written_off_devices`, overridden by `t_device.status='WRITTEN_OFF'` |
  | financial_write_off | `financial_write_off_devices` |

  Unusable = obd OR retired OR traded OR e_waste OR fin_wo OR device_type='Invalid'.
- **New:** one **exclusive top bucket** per device, as of the date, from:
  - `UNUSABLE_DEVICE_DATE` (`BUCKET IN ('e_waste','traded','financial_written_off','ops_written_off','defective')`, dated `"DATE" < as_of`)
  - `OLD_BUSINESS_DEVICES` (obd)
  - `RETIRED_DEVICES WHERE IS_RETIRED = 1`
  - `RMA_DUPLICATE_DEVICES.OLD_DEVICE_ID` (`rma_duplicate`, dated)

  **Priority:** financial_written_off(1) > traded(2) > e_waste(3) > rma_duplicate(4) > ops_written_off(5) > retired(6) > obd(7) > defective(8).
  - `unusable_sub_bucket` = the highest non-fwo bucket, set only when the top bucket is fwo.
  - **Match on device_id first, then fall back to MAC** (`LEFT JOIN u ON device_id`, `LEFT JOIN u u3 ON mac_id`, `COALESCE(u, u3)`).
  - **Status override:** if the latest audit status is `WRITTEN_OFF` (including SALE_TO_PARTNER) and the top bucket is not fwo / traded / e_waste, then bucket = `ops_written_off_system`. The same applies to the sub-bucket.
- **New rule for Usable:** **Unusable = `financial_written_off` + `rma_duplicate` only.** Every other bucket stays **Usable** and is exposed as `usable_flag`:
  - no flag
  - new_system_ops_written_off
  - legacy_ops_written_off
  - obd
  - defective
  - e_waste
  - retired
  - traded
- **Implement:** add `unusable_bucket`, `unusable_sub_bucket`, `usable_flag`, `is_usable` to `inventory_model`. Rebuild `int_inventory_model_status_flags` from the four new sources. Keep the old per-flag columns as derived `IFF(bucket=…)` for backward compatibility, or deprecate them.
- **SQL reference:** [base_device_snapshot.sql](base_device_snapshot.sql), CTEs `u1`, `u_ranked`, `u` and the `unusable_bucket` CASE in `tt`.

### F3 🔴 Active / churned = last recharge expiry + 15 days, account-based
- **Old (`int_inventory_model_last_recharge`):** driven by `t_device.long_nas_id → t_wg_customer.nasid → t_router_user_mapping` (OTP='DONE', DEVICE_LIMIT=10). Picks the **latest `created_on` row**, not the max expiry. Metrics: earning = IST(expiry) ≥ snapshot; grace_active = +15 d; churned = +15 d < snapshot.
- **New:** `T_ROUTER_USER_MAPPING ⋈ T_WG_CUSTOMER ON trum.ROUTER_NAS_ID = twc.NASID`, `OTP='DONE' AND DEVICE_LIMIT=10`, `CREATED_ON+5:30 < as_of`.
  - Per **ACCOUNT_ID (customer)**: `last_expiry = MAX(OTP_EXPIRY_TIME+5:30)`, `churn_date = last_expiry + 15 days`.
  - Join on the device's `USER_ACCOUNT_ID`.
  - `is_active = churn_date >= as_of`; `is_paying = last_expiry >= as_of` (0-day, same as dbt earning).
  - Churn ageing = days since churn_date: 0-1 / 1-3 / 3-6 / 6-12 / 12-100 months (≤30 / 90 / 180 / 360 d / more).
- **Implement:** keep the dbt 0-day and 15-day concepts. Add `churn_date`, `is_active_15d` and `churn_age_bucket`, and align the recharge selection to `MAX(expiry)` per account. Optionally keep the `long_nas_id` path as a fallback.
- The window already matches (15 d). The numbers are close: 88,352 vs 88,114.

### F4 🔴 Device location: status-driven, not "lco / user not null"
- **Old (`int_inventory_model_current_location`, `t_device_audit_lead_lag_locations`):** customer = lco & user not null; partner = lco not null & user null; wiom = both null; test = test lco.
- **New:** location from the latest T_DEVICE_AUDIT row as of the date (`MODIFIED_TIME + 5:30 < as_of`, latest by id). Status is first normalised:
  - SALE_TO_PARTNER→WRITTEN_OFF
  - IN_WAREHOUSE→RETURNED
  - INSTALLED→DEPLOYED
  - TO_BE_PICKED_UP→CUSTOMER_RECOVERY_PENDING
  - IN_TRANSIT→PENDING_CSP_RECEIPT

  Then the location rule, in order:
  1. lco IS NULL AND source<>2 → wiom
  2. RETURNED, PENDING_CSP_RECEIPT → wiom
  3. CUSTODIED, IDLE, RETRIEVAL_PENDING → partner
  4. CUSTOMER_RECOVERY_PENDING, DEPLOYED → customer
  5. WRITTEN_OFF / LOST → the location of the latest earlier row that is not WRITTEN_OFF / LOST / SALE_TO_PARTNER with SOURCE=2 (same CASE on that row)
  6. else user not null → customer; else lco not null → partner
  - Finance devices with no audit row = **wiom** (fresh GRN / invoice-only).
- **Why it matters:** RETRIEVAL_PENDING devices still carry a user id, so dbt keeps them at "customer". That is the main reason dbt shows customer→partner = 481 vs 1,759 pickups to partner in the new logic, and why warehouse is short by ~11k.
- **Implement:** add `status_location` (new rule) to the lead-lag model and to `inventory_model`. Keep `current_location` for the old consumers, or replace it (decision).

### F5 🔴 Pyrops: read both copies, Normal BAU only, add WIOM-HQ-GGN
- **Old:** `pyrops_*` read only from `prod_db_public` (legacy).
  - `stg_inventory_model_pyrops_grn` has **no `description2='Normal BAU'` filter** and maps only SAKET / MUMBAI.
  - `int_inventory_model_first_grn` uses **`invoice_date`** as `first_grn_date`; it should be `grnregistereddate` (B1).
- **New:** `PROD_DB.PUBLIC.PYROPS_*` UNION `PROD_DB.PYROPS.PYROPS_*`. The new copy has columns `description_2` / `no_2` and needs `NOT COALESCE(_fivetran_deleted,FALSE)`.
  - Netbox filter: `description2='Normal BAU' AND no2 IN ('ONT','Router')`.
  - Warehouse zone: 001-SAKET & **WIOM-HQ-GGN** → Delhi; 002-MUMBAI → Mumbai; others → Bharat.
  - Gurgaon is only in the new copy (sale detail from 2 Nov, sales return from 6 Nov).
- **Affects:** `stg_inventory_model_pyrops_grn`, `int_inventory_model_first_grn`, `int_inventory_model_pyrops_state`, `int_inventory_model_last_warehouse_received`, `inventory_model_devices_base` (inward branch).
- **Implement:** add `sources.yml` entries for `prod_db.pyrops` (inbound_data_inward, inbound_data_sales_return, inbound_data_transfer_receipt, sale_detail, sale_detail_transfer, sale_detail_purchase_return, gate_pass_report, putaway_detail), plus one staging union view per table.

### Other new dimensions needed on `inventory_model` (used by the new KPIs)

| Column | Logic |
|---|---|
| `csp_type` | `migrated_csp` if lco in `CSP_GATEWAY_SERVICE…CSP_ACCOUNT` (`_FIVETRAN_ACTIVE`); else `old_csp` if lco not null. Also `old_csp` when the device's csp_id maps to a CSP account that is no longer active. NULL = Unspecified |
| `is_carry_fee_active` | `T_DEVICE_AUDIT.CARRY_FEE_ACTIVE` of the latest row |
| `inv_type` | `ssot` (in audit) / `fresh_grn` (Pyrops inward, not yet in audit) / `invoice_only` |

---

## 2. Existing dbt metrics — KPI by KPI

The SQL for every 🔴 / 🟡 / 🆕 KPI is in [kpi_queries/](kpi_queries/) (index in §7). Each output row carries the KPI ID used in this doc.

### 2.1 Semantic model `inventory_model` (26 metrics)

| # | dbt metric | Current dbt logic | New logic | Verdict | dbt today → new |
|---|---|---|---|---|---|
| 1 | `total_devices` | COUNT(device_id), 5-source union minus marketplace | COUNT of finance-invoice devices (F1) | 🔴 CHANGE | 375,528 → 377,707 |
| 2 | `usable_devices` | NOT (obd/retired/traded/e_waste/fin_wo/Invalid) | `unusable_bucket NOT IN ('financial_written_off','rma_duplicate')` (F2) | 🔴 CHANGE | 298,549 → 310,450 |
| 3 | `unusable_devices` | obd/retired/traded/e_waste/fin_wo/Invalid | fwo + rma_duplicate only | 🔴 CHANGE | 76,979 → 67,257 |
| 4 | `financial_written_off_devices` | `financial_write_off_devices` table | `UNUSABLE_DEVICE_DATE` bucket = financial_written_off (top bucket), dated | 🔴 CHANGE (source) | 57,084 → 65,880 |
| 5 | `traded_devices` | `traded_device_all` | `UNUSABLE_DEVICE_DATE` bucket traded; report as usable flag + fwo sub-bucket | 🔴 CHANGE (source + meaning) | 5,714 → 48 flag + 13,128 under fwo |
| 6 | `e_waste_devices` | warehouse_physical_tracking dispatch_status | `UNUSABLE_DEVICE_DATE` bucket e_waste | 🔴 CHANGE (source + meaning) | 2,855 → 946 flag + 4,279 under fwo |
| 7 | `operations_written_off_devices` | `written_off_devices` OR t_device.status='WRITTEN_OFF' | Split into **legacy_ops_written_off** (UNUSABLE_DEVICE_DATE ops_written_off) and **new_system_ops_written_off** (audit status WRITTEN_OFF); usable flag + fwo sub-bucket | 🔴 CHANGE | 82,101 → 1,021 + 44,315 usable flags; 13,907 + 17,049 under fwo |
| 8 | `old_business_devices` | old_business_devices ∪ t_device lco 274877950645 | OLD_BUSINESS_DEVICES only; usable flag `obd` (priority 7) | 🔴 CHANGE (drop lco rule, priority) | 7,946 → 7,329 (usable flag) |
| 9 | `retired_devices` | `retired_devices.is_retired` (first row) | `RETIRED_DEVICES WHERE IS_RETIRED=1`; usable flag (priority 6) | 🟡 small change (exclusive priority) | 5,493 → 283 as top flag (others sit under higher buckets) |
| 10 | `earning_devices` | usable & at customer & IST(expiry) ≥ snapshot (0 d) | same concept = `is_paying`; uses new usable (F2), location (F4), account recharge (F3) | 🟡 IMPACTED | 77,770 → 75,853 |
| 11 | `grace_active_devices` | usable & customer & expiry+15 d ≥ snapshot | = **Customer – Active** (15 d) with F2 / F3 / F4 | 🔴 CHANGE (inputs) + rename/alias to `customer_active_devices` | 88,352 → 88,114 |
| 12 | `active_vs_churned_devices` | usable customer split by customer_status (Active 0 d / Grace / Churned / Never) | Active (15 d) / Churn; plus churn ageing buckets (F3) | 🔴 CHANGE | churn 74,822 → 77,798 (15 d) |
| 13 | `non_earning_devices` | usable and not (customer & expiry ≥ snapshot) | inherits F2 / F4 | 🟡 IMPACTED | — → 234,597 |
| 14 | `device_utilization_rate` | grace_active ÷ usable | Active (15 d) ÷ Usable | 🟡 IMPACTED | 29.6% → 28.4% |
| 15 | `earning_device_percentage` | earning ÷ usable | inherits | 🟡 IMPACTED | 26.0% → 24.4% |
| 16 | `partner_deployed_devices` | usable & customer & status IN (INSTALLED, TO_BE_PICKED_UP) | inherits F2 / F4 | 🟡 IMPACTED | — → 98,848 |
| 17 | `partner_pool_devices` | usable & location IN (partner, customer) | inherits F2 / F4 | 🟡 IMPACTED | — → 217,512 |
| 18 | `partner_device_efficiency` | deployed ÷ pool | inherits | 🟡 IMPACTED | — → 45.4% |
| 19 | `partner_device_aging` | usable IDLE at partner, by last_partner_received_at | inherits F2 / F4 | 🟡 IMPACTED | — |
| 20 | `warehouse_device_aging` | usable at wiom, by last_warehouse_received_at / first GRN | inherits F2 / F4 / F5 | 🟡 IMPACTED | wiom 81,902 → 92,943 |
| 21 | `customer_device_aging` | usable at customer, by last_installed_date | inherits | 🟡 IMPACTED | — |
| 22 | `fresh_grn_devices` | first GRN (stg pyrops grn, **no Normal BAU filter, legacy copy only, date = invoice_date**) ≤ first dispatch | Normal BAU, both copies, GRN date = `grnregistereddate` (F5) | 🔴 CHANGE | 209,187 → 204,124 |
| 23 | `device_reuse_rate` | AVG(total_installed_customers) | not in new scope | 🟢 NO CHANGE | — |
| 24 | `inventory_total_installed_customers_sum` (hidden) | SUM | not in scope | 🟢 NO CHANGE | — |
| 25 | `inventory_total_dispatches_sum` (hidden) | SUM | not in scope | 🟢 NO CHANGE | — |
| 26 | `inventory_is_lost_sum` (hidden) | t_device is_lost / status LOST | not in scope | 🟢 NO CHANGE | — |

Dimensions in the same semantic model:

| Dimension | Change |
|---|---|
| `usable_status` | 🔴 CHANGE to the F2 rule |
| `customer_status` | 🔴 CHANGE: add 15-day Active / Churn plus the churn ageing bucket |
| `non_earning_reason` | 🟡 IMPACTED |
| `partner_aging_bucket` / `customer_aging_bucket` / `warehouse_aging_bucket` | 🟢 no change |
| `grn_type` | 🟡 IMPACTED by F1 / F5 |

### 2.2 Semantic model `fct_inventory_request` (14 metrics)

dbt and the new logic agree on November orders: 372 approved orders both ways.

| # | dbt metric | Current dbt logic | New logic | Verdict | Nov 1–18 dbt → new |
|---|---|---|---|---|---|
| 27 | `partner_orders` | COUNT(id) by order_date_ist | not changed | 🟢 NO CHANGE | 372 |
| 28 | `warehouse_approved_orders` | status ≥ 30 | **Orders due for dispatch** = status ≥ 30 **AND (approved_router_quantity + onu_quantity) > 0**, by creation date IST | 🔴 CHANGE (add qty filter; consider ONU) | 372 → 372 |
| 29 | `partner_order_rejection_reasons` | status = −10 | not changed | 🟢 NO CHANGE | 0 |
| 30 | `partner_order_approval_percentage` | approved ÷ orders | not changed | 🟢 NO CHANGE | — |
| 31 | `partner_order_reject_percentage` | declined ÷ orders | not changed | 🟢 NO CHANGE | — |
| 32 | `device_dispatch_to_partner` | SUM(approved_router_quantity) where status ≥ 50, by order_date_ist (**ignores onu_quantity**; quantity, not boxes) | **Boxes dispatched (H03)** = distinct boxes actually shipped: DEVICE_ORDERS.NETBOX_IDS (FLATTEN) for the order, plus Pyrops-only dispatches (orders with no DEVICE_ORDERS record), counted on the order-creation-date cohort | 🔴 CHANGE (or keep and add H03 as a new metric; recommend keep plus add) | 3,610 → 3,640 |
| 33 | `dispatched_orders_count` (hidden) | status ≥ 50 | not changed | 🟢 NO CHANGE | 372 |
| 34 | `ir4_orders_with_tat` | count with AUDIT | not changed | 🟢 NO CHANGE | 372 |
| 35 | `ir4_new_to_dispatch_tat_median` | median hours NEW(10)→DISPATCHED(50) from AUDIT | not changed (new logic adds day buckets, §4.2) | 🟢 NO CHANGE | 6 h |
| 36 | `ir4_dispatch_to_deliver_tat_median` | median hours 50→90 | Status 90 is **never present** in AUDIT for Nov orders, so the metric is NULL. New logic uses DEVICE_ORDERS.DISPATCHED_AT → AUDIT status 100 | 🔴 CHANGE (B3) | NULL → use 50/DISPATCHED_AT→100 |
| 37 | `ir4_deliver_to_confirm_tat_median` | 90→100 | same problem | 🔴 CHANGE (B3) | NULL |
| 38 | `ir4_end_to_end_tat_median` | 10→100 | not changed | 🟢 NO CHANGE | — |
| 39 | `total_approved_router_quantity_sum` (hidden) | SUM(approved_router_quantity) | add `onu_quantity` companion | 🟢 NO CHANGE (+ optional ONU) | — |
| 40 | `per_router_price_avg` (hidden) | AVG(price) | not in scope | 🟢 NO CHANGE | — |

### 2.3 Semantic model `fct_device_location_movement` (3 metrics)

| # | dbt metric | Current dbt logic | New logic | Verdict | Nov 1–18 dbt vs new (1–19 Nov MTD) |
|---|---|---|---|---|---|
| 41 | `device_location_movement` | transitions where partner or customer id changed, location by lco/user null-ness, by audit date | **State movement**: 5 states (partner / wiom / active / inactive / unusable) per device per day plus intra-day audit steps, finance-invoiced devices only, F2 / F3 / F4 rules, `customer_to_customer` only when the account changes and the device stays at a customer | 🔴 CHANGE (new model) | e.g. wiom→partner 3,730 vs 3,639; partner→customer 3,356 vs 4,322; c2c 844 vs 58 |
| 42 | `device_pickup_from_customer` | customer → partner / wiom | `customer_move_type='customer_to_other'` (prev_location=customer, location≠customer), split by swap / non-swap and destination | 🔴 CHANGE | 481 + 2,194 = 2,675 vs 3,688 |
| 43 | `device_return_in_warehouse` | customer / partner → wiom | received-at-Wiom by source state (partner → wiom, active → wiom, inactive → wiom, unusable → wiom) | 🔴 CHANGE | 2,194 + 781 = 2,975 vs 3,025 |

### 2.4 Semantic model `fct_ct2_pickup_recovery` (6 metrics)

| # | dbt metric | Verdict |
|---|---|---|
| 44 | `total_pickup_tickets` | 🟢 NO CHANGE (not in the new scope) |
| 45 | `total_device_recovered_within_sla` | 🟢 NO CHANGE |
| 46 | `customer_recovered_within_sla` | 🟢 NO CHANGE |
| 47 | `device_recovered_within_sla` | 🟢 NO CHANGE |
| 48 | `ct2_unrecovered` | 🟢 NO CHANGE |
| 49 | `recovery_within_sla_percentage` | 🟢 NO CHANGE |

Note: CT-2 uses `store_group_id = 0` and HIERARCHY_BASE.cluster. This is consistent within CT-2, and the new logic does not touch it.

### 2.5 Non-semantic model

| Model | Verdict | Note |
|---|---|---|
| `location_summary_at_day_start` (DA-2) | 🔴 CHANGE | It excludes obd / retired / traded / e_waste / fwo / Invalid; switch to the F2 rule. It also has bug B2. |

---

## 3. Bugs found in the current dbt code (independent of the new logic)

| ID | File | Problem | Fix |
|---|---|---|---|
| B1 | `int/int_inventory_model_first_grn.sql` | `first_grn_date = CAST(invoice_date AS TIMESTAMP)`. That is the **invoice date**, not the GRN date, while `rn` orders by `grnregistereddate` | Use `grn_registered_date` and keep `invoice_date` in the JSON |
| B2 | `location_summary_at_day_start.sql` | `JOIN im ON dl.MAC_ID=im.MAC_ID AND dl.MAC_ID NOT IN ('Router','Invalid')` compares a **MAC id to device-type strings**, which is always true, so the filter is a no-op. The join is also on MAC only | Intended: `im.device_type NOT IN ('Invalid')`. Join on device_id with MAC fallback |
| B3 | `int/int_t_inventory_request_tat.sql` | Status **90 (DELIVERED) never appears** in AUDIT for Nov 2026 orders, so `hours_dispatch_to_deliver` and `hours_deliver_to_confirm` are NULL | Measure dispatch→confirm (50 → 100) or DEVICE_ORDERS.DISPATCHED_AT → 100. The new 3PL-delivered buckets use the latter |
| B4 | `stg/stg_inventory_model_pyrops_grn.sql` | No `description2 = 'Normal BAU'` filter, so non-BAU stock is counted as fresh GRN | Add the filter (F5) |
| B5 | `int/int_inventory_model_status_flags.sql` | `retired` takes `is_retired` from an arbitrary row (`ORDER BY device_id` inside a device_id partition) | `WHERE is_retired = 1` |
| B6 | `int/int_inventory_model_status_flags.sql` | e_waste is matched on **mac_id from stg_inventory_model_devices only**, so devices not in t_device can never be e_waste | Use UNUSABLE_DEVICE_DATE (F2) |
| B7 | `int/int_inventory_model_last_recharge.sql` | Picks the latest `created_on` row, which is not necessarily the max `otp_expiry_time` | Use `MAX(otp_expiry_time)` per account (F3) |
| B8 | All Pyrops-based models | Legacy `PUBLIC.PYROPS_*` only. WIOM-HQ-GGN (Gurgaon) data from Nov 2026 exists only in `PROD_DB.PYROPS.*` | F5 |

---

## 4. New KPIs to add

### 4.1 Device funnel (Summary_v2), on `inventory_model` with F1–F5 in place

Grain: device × as-of date. Today this is a snapshot; a monthly history would need a daily or monthly snapshot model (see §5).

| # | New KPI | Definition / logic | Live value (19 Nov) |
|---|---|---|---:|
| N1 | Finance devices | `COUNT_IF(is_in_finance_invoice_date='finance')`, invoice_date < as_of | 372,914 |
| N2 | System devices | COUNT(finance-invoice universe) | 377,707 |
| N3 | Unusable – financial_written_off | top bucket = fwo | 65,880 |
| N4 | fwo sub-bucket: traded / e_waste / legacy ops / new-system ops / other | `unusable_sub_bucket` | 13,128 / 4,279 / 13,907 / 17,049 / 17,517 |
| N5 | Unusable – rma_duplicate | top bucket = rma_duplicate (`RMA_DUPLICATE_DEVICES.OLD_DEVICE_ID`) | 1,377 |
| N6 | Usable by flag | usable × `usable_flag`: no flag, new_system_ops_wo, obd, defective, legacy_ops_wo, e_waste, retired, traded | 255,036 / 44,315 / 7,329 / 1,472 / 1,021 / 946 / 283 / 48 |
| N7 | Usable by location | Warehouse (wiom or blank) / CSP / Customer–Active / Customer–Churn (F3 / F4) | 92,943 / 51,595 / 88,114 / 77,798 |
| N8 | Usable location × flag | N6 × N7 matrix | see KPI_DICTIONARY §4 |
| N9 | CSP by csp_type | usable at partner × migrated / old / unspecified | 35,790 / 15,810 / 0 |
| N10 | CSP carry fee applicable | usable at partner, `is_carry_fee_active=1` | 9,869 |
| N11 | Active / Churned CX by csp_type | customer × is_active × csp_type | see dictionary |
| N12 | Customer churn ageing | usable, at customer, churned; bucket on days since churn_date | 0-1: 6,451 · 1-3: 6,029 · 3-6: 15,438 · 6-12: 27,503 · 12+: 22,265 · blank: 112 |
| N13 | New-system ops WO churn ageing | same, `unusable_bucket='ops_written_off_system'` | ONT 25,516 · Router 2,793 |

All funnel KPIs need the **ONT / Router device group** dimension (F1).

### 4.2 Device movement (Movement Overview V1): new model `fct_device_state_movement`

Grain: one row per device per record (OPENING / CLOSING / MOVEMENT) per month. Aggregated grain: month × record_type × movement × prev_state × state × prev_location × location × customer_move_type × is_swap × device_group × usable_flag.

**Key logic**
- **Daily state:** `state` = unusable (F2) > active / inactive (customer + 15 d) > location (F4).
- **Intra-day events:** every audit row in the month whose id exceeds every earlier visible id is a step.
- **movement:**
  - `customer_to_customer` (active/inactive both sides, USER_ACCOUNT_ID changed)
  - `<prev>_to_<state>`
  - `partner_to_partner` (LCO changed)
  - `unusable_to_unusable` (bucket changed)
  - `_to_removed`
- **Swap:** COMMITTED `CSP_ASSET_CUSTODY…DEVICE_SWAP` (priority 1), `INVENTORY.DEVICE_SWAP_AUDIT` (2), or an inferred same-account replacement ≤ 24 h (3), within ±1 day.

**Full SQL:** [movement_base.sql](movement_base.sql), ending in `raw`; KPI conditions are in [movement_kpi_live.sql](movement_kpi_live.sql). Per-ID query (#41–#43, M1–M19): [kpi_queries/03_movement_kpis.sql](kpi_queries/03_movement_kpis.sql).

| # | New KPI | Condition (on the aggregated `raw`) | Live 1–19 Nov |
|---|---|---|---:|
| M1–M5 | Closing balance: Partner / Wiom / Active / Churned / Unusable | `CLOSING`, state = x | 51,459 / 93,011 / 88,061 / 77,919 / 67,257 |
| M6 | Opening balance per state | `OPENING`, state = x | see dictionary |
| M7 | Total received per state | `MOVEMENT`, state = x, prev_state ≠ x | Partner 5,398 · Wiom 3,025 · Active 7,600 · Churned 6,648 |
| M8 | Total sent out per state | `MOVEMENT`, prev_state = x, state ≠ x | 5,418 · 3,639 · 7,300 · 6,314 |
| M9 | Received from / sent to each state (5×5 matrix) | prev_state, state | see dictionary §2 |
| M10 | Pickups from customer (swap / non-swap) | `cmt='customer_to_other'`, is_swap | 450 / 3,238 |
| M11 | Pickup destination × swap | + location partner / wiom | partner 1,309 non-swap, 450 swap · wiom 1,929 |
| M12 | Deliveries to customer (swap / non-swap) | `cmt='other_to_customer'` | 448 / 3,874 |
| M13 | Delivery source × swap | + prev_location | partner 3,874 / 448 |
| M14 | customer_to_customer (redeployed) | mv = customer_to_customer | 58 |
| M15 | active_to_inactive / inactive_to_active | movement buckets | 6,630 / 3,239 |
| M16 | CSP Picked / RA Picked / Total pickup excl. swap | sheet rows 349–351 | 1,366 / 1,929 / 3,295 |
| M17 | Gross churn device excl. swap | Active opening − Active closing + non-swap receipts into active | 3,613 |
| M18 | Closing balance by usable_flag | CLOSING × state × usable_flag | see dictionary §7 |
| M19 | Movement buckets (all 20+) | GROUP BY movement | see dictionary §6 |

### 4.3 LG Daily Dashboard (logistics): new model `fct_lg_daily_log`

Grain: IST day × zone (Delhi / Mumbai / Bharat). **Full SQL:** `lg_daily_log_all.sql` (Log A:BV) and `lg_dashboard_v2_block.sql` (Log BW:DG). These are already single-statement SQL, so they port directly into dbt as two models joined on (date, zone), or as one model with two CTE blocks. Replace the date params with an incremental window. Per-ID month-to-date rollups: [kpi_queries/04a_lg_main_log_kpis.sql](kpi_queries/04a_lg_main_log_kpis.sql) (L1, L3, L6–L18, L26–L28) and [kpi_queries/04b_lg_v2_block_kpis.sql](kpi_queries/04b_lg_v2_block_kpis.sql) (L2, L4, L5, L19–L25, L29–L32).

| # | New KPI | Logic (short) | Live 1–18 Nov (All) |
|---|---|---|---:|
| L1 | Boxes received from supplier | Σ TOTALGATEPASSQTY, Normal BAU gate passes | 0 (no BAU gate pass since 30 Jul) |
| L2 | New GRN from supplier (H01), gate-date cohort | distinct GRN serials of the invoice+item of the day's first gate pass | 0 |
| L3 | Fresh GRN passed / failed QC | OKQUANTITY > 0 / REJECTQUANTITY > 0 | 0 / 0 |
| L4 | Fresh pending for QC | gate qty − GRN'd serials (floor 0) | 0 |
| L5 | Supplier TAT D / D+1 / D+2 / D+3+ (%) + GRN by D+1 | days gate → GRN | n/a |
| L6 | Orders due for dispatch | IR status ≥ 30 & qty > 0, creation-date cohort | 372 |
| L7 | Boxes dispatched (H03) | DEVICE_ORDERS NETBOX_IDS + Pyrops-only, creation-date cohort | 3,640 |
| L8 | Dispatched within dispatch TAT (1 d) | IR-linked boxes shipped ≤ creation + 1 d | 3,460 (95.1%) |
| L9 | Orders dispatched in full / fulfilment rate | boxes ≥ approved qty | 372 / 100% |
| L10 | Order-to-dispatch TAT D / D+1 / D+2 / D+3+ and by D+1 | days creation → last box shipped | 52.4% / 43.0% / 4.3% / 0.3%; 95.4% |
| L11 | Accepted by CSP (H04) | audit PENDING_CSP_RECEIPT → CUSTODIED | 3,495 |
| L12 | Accepted within delivery TAT (3 d) | DEVICE_ORDERS dispatched → IR AUDIT status 100 ≤ 3 d | 3,050 |
| L13 | 3PL delivered D / D+1 / D+2 / D+3–5 / > D+5 | boxes by confirmation date | 41.4% / 32.0% / 10.4% / 10.5% / 5.7% |
| L14 | Rejected on delivery | PENDING_CSP_RECEIPT → RETURNED | 50 |
| L15 | Reverse boxes booked (H07) | RETRIEVAL_PENDING runs (SOURCE=2) from CUSTODIED / IDLE / LOST, or DEPLOYED+DEVICE_SWAP | 2,912 |
| L16 | Successful attempts (H09) | RETRIEVAL_PENDING → RETURNED (confirmation date) | 484 |
| L17 | Open retrieval requests / past 5 days (EOD) | RETRIEVAL_PENDING at end of day | 4,603 / 3,056 (18 Nov) |
| L18 | Customer-address collections (H22) | 3PL RETURN_EVENT from customer states, excluding RA | 18 |
| L19 | Return boxes received (Pyrops gate + ACS RETURN_EVENT, 7-day dedup) | receipt cycles | 2,738 |
| L20 | … by RA / by Partner | Pyrops RETURN_TYPE or RA app pickup ≤ 30 d before | 1,569 / 1,169 |
| L21 | Return QC and GRN done (H02), receipt cohort | first SALES_RETURN GRN after the receipt | 1,686 |
| L22 | Return TAT D / D+1 / D+2 / D+3+ and by D+1 | days receipt → GRN | 0.9% / 8.5% / 4.9% / 85.6%; 9.4% |
| L23 | Returns passed / failed QC | OK / REJECT on the matched GRN | 1,212 / 474 |
| L24 | Return pending for QC (cohort) | receipts without GRN | 1,052 |
| L25 | QC-tested within 3 days (%) / QC pass rate on returns (%) | ÷ received | 25.3% / 44.3% |
| L26 | Return received (H10), GRN date | return GRN serials by GRN date | 2,040 (6–18 Nov) |
| L27 | Return pending ≤ 30 d / > 30 d (EOD) | gate-entered, no GRN | 857 / 14,861 (17 Nov) |
| L28 | Boxes sent to other warehouses | STN serials by ship date | 120 |
| L29 | Boxes received from other warehouses (ship cohort) + TAT buckets | transfer receipt GRN after ship | 120 (100% D/D+1) |
| L30 | Damage reports (H14 v2) | return GRN lines with REJECTQUANTITY > 0 | 515 |
| L31 | Damage origin: RA / Custody / IDLE / Customer location | ACS RETURNED_FROM_STATE (+ RP previous status) | 260 / 13 / 47 / 122 |
| L32 | RMA done / RMA TAT buckets / Received from RMA | PURCHASE_RETURN (RTV) after the damage GRN | 0 (last RTV 12 Jun) |

**Not DB-derivable, so do not build:** pickup attempts (H17 / H08), scheduling, pickup dates, the 3PL forward tracker (Google Sheet) and targets.

---

## 5. Proposed implementation plan

1. **Sources:** add `prod_db.pyrops.*` (8 tables), `finance_device_invoice_v1`, `unusable_device_date`, `rma_duplicate_devices`, `csp_gateway_service…csp_account`, `csp_asset_custody…device_orders`, `return_event`, `device_swap`, `inventory.device_swap_audit`, `ra_app_pickup_done_by_ra`, `pyrops_wiom_sale_return_report`.
2. **Staging:** one `stg_pyrops_<table>` per Pyrops table, as a UNION of the legacy and new copies, Normal BAU filtered, with column names normalised (`description_2 → description2`, `no_2 → no2`, `_fivetran_deleted` filter).
3. **Intermediate:**
   - `int_device_unusable_bucket`: F2, dated intervals (`visible_from` / `visible_to`) so it serves both snapshot and daily state.
   - `int_customer_recharge_state`: F3, per account, `last_expiry` / `churn_date` as intervals.
   - `int_device_status_location`: F4, on the lead-lag model.
4. **`inventory_model`:** add the columns below; keep the old columns until consumers migrate.
   - `is_finance_invoiced`, `invoice_date`, `device_group`
   - `unusable_bucket`, `unusable_sub_bucket`, `usable_flag`, `is_usable`
   - `status_location`, `is_active_15d`, `churn_date`, `churn_age_bucket`
   - `csp_type`, `is_carry_fee_active`, `inv_type`
5. **New fact models:**
   - `fct_device_funnel_monthly` (device × month-end; the Summary_v2 grain)
   - `fct_device_state_movement` (port of `movement_base.sql`)
   - `fct_lg_daily_log` (port of the two LG SQL files)
6. **schema.yml:**
   - Update the metric `expr`s in §2 marked 🔴.
   - Add the §4 metrics. Ratios are numerator ÷ denominator; LG % rows are blank when the denominator is 0.
   - Rename `grace_active_devices` → `customer_active_devices`, keeping the old name as an alias for one release.
7. **Fix bugs B1–B8.**

**Acceptance tests (use the numbers above):**

| Model | Must reproduce |
|---|---|
| `fct_device_funnel_monthly` | Summary_v2 Aug'26 with `as_of = 2026-09-01` under the *sheet* rules (25 d, all-bucket unusable): System 377,707, fwo 65,880, Usable 310,450 |
| `fct_device_state_movement` | Movement Overview V1 Oct'26 under the sheet rules: Partner 33,958, Wiom 85,117, Unusable 122,563, c2c 103 |
| `fct_lg_daily_log` | 16 Nov All: due 18, H03 210, in full 18 · 17 Nov: return received 190 (RA 96 / Partner 94), damage 92, H10 238 |

---

## 6. Open decisions for Udham / Saumya
1. **Universe (F1):** switch `inventory_model` to finance-invoiced devices, or add `is_finance_invoiced` as a filter? (Recommended: the filter.)
2. **Location (F4):** replace `current_location` with the status-based rule, or add `status_location` alongside? This affects CT-2 consumers and the IM-5 / IM-6 metrics.
3. **Dispatch metric:** keep `device_dispatch_to_partner` (approved qty) and add `boxes_dispatched_h03`, or replace it? (Recommended: keep both, and add `onu_quantity`.)
4. **Paid-plan basis:** both sides use `OTP='DONE' AND DEVICE_LIMIT=10` without `store_group_id=0`. Confirm this stays.

---

## 7. Query index (actual SQL per KPI)

All files are standalone, read-only Snowflake SQL (PROD_DB, Metabase database 113). Each returns one row per KPI, labelled with the IDs used above.

| File | KPIs | Window | Output | Checked on 19 Nov |
|---|---|---|---|---|
| [01_inventory_model_funnel_kpis.sql](kpi_queries/01_inventory_model_funnel_kpis.sql) | #1–#22 (🔴 / 🟡 `inventory_model` metrics), N1–N13 | snapshot, as of now (IST) | kpi_id, kpi_name, ont, router, total | Ran in Snowflake: #1 377,707 · #2 310,450 · #3 67,257 · #4 65,880 · #10 75,853 · #11 88,111 · #13 234,597 · #14 28.4% · #15 24.4% · #16 98,848 · #17 217,512 · #18 45.4% · #22 204,124 · N1 372,914 |
| [02_inventory_request_kpis.sql](kpi_queries/02_inventory_request_kpis.sql) | #28, #32, #36, #37 (plus the current dbt logic as #28-old / #32-old) | orders created 1 Nov to today (IST) | kpi_id, kpi_name, value | Ran: #28 388 (old 388) · #32 3,750 boxes (old 3,800 approved qty) · #36 19 h · #37 23.5 h (1–19 Nov, today partial) |
| [03_movement_kpis.sql](kpi_queries/03_movement_kpis.sql) | #41, #42, #43, M1–M19 | month to date (IST) | kpi_id, kpi_name, total, ont, router | KPI conditions evaluated on the live 1–19 Nov movement rows: #41 22,671 · #42 3,688 (swap 450) · #43 3,025 · M1–M5 51,459 / 93,011 / 88,061 / 77,919 / 67,257 · M16 1,366 / 1,929 / 3,295 · M17 3,613 |
| [04a_lg_main_log_kpis.sql](kpi_queries/04a_lg_main_log_kpis.sql) | L1, L3, L6–L18, L26–L28 | 1st of month to yesterday (IST); stocks = latest day | kpi_id, kpi_name, all_zones, delhi, mumbai, bharat | Ran 19 Nov (1–18 Nov window), as two pruned runs (Pyrops block 40 s, CSP/3PL block 8 s) using the same CTE logic. Every value matches the LG dictionary: L6 372 · L7 3,640 · L8 3,460 (95.1%) · L9 100% · L10 195 / 160 / 16 / 1 (95.4% by D+1) · L11 3,495 · L12 3,050 · L15 2,912 · L16 484 · L17 4,603 / 3,056 · L26 2,040 · L27 857 / 14,861 (17 Nov) · L28 120. |
| [04b_lg_v2_block_kpis.sql](kpi_queries/04b_lg_v2_block_kpis.sql) | L2, L4, L5, L19–L25, L29–L32 | same | same | Ran in full 19 Nov (22 s, 1–18 Nov window). Every value matches the LG dictionary: L19 2,738 · L20 1,569 / 1,169 · L21 1,686 · L22 9.4% by D+1 · L23 1,212 / 474 · L24 1,052 · L25 25.3% / 44.3% · L29 120 · L30 515 · L31 260 / 13 / 47 / 122 · L32 0. |

**dbt mapping:** 01 → `inventory_model` plus its metrics in `schema.yml`; 02 → `fct_inventory_request` (#28 / #32 filters, #36 / #37 status 100); 03 → new `fct_device_state_movement` (the `raw` CTE is the model, and the KPI conditions become metric filters); 04a / 04b → new `fct_lg_daily_log` (the day × zone SELECT is the model, and the rollup is the metric layer).
`location_summary_at_day_start` (§2.5) uses the same usable / location rule as the `k` CTE in 01 (`is_usable`, `loc_group`).

