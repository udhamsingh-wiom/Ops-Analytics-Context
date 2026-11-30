# Device Funnel KPIs (Summary_v2)

**Answers:** how many devices exist, how many are usable, and where the usable ones are (warehouse / CSP / active customer / churned customer). A point-in-time snapshot.
**Primary source:** SQL `01` (`sources/slack/2026-11-19/01_inventory_model_funnel_kpis.sql`). Output `kpi_id, kpi_name, ont, router, total`. Parameters: [../sql/runbook.md](../sql/runbook.md).
**Default as-of:** now (IST). **Breakdowns:** ONT / Router only. There is no zone or area split in the output.
**Fallback** (only if 01 cannot run): the analytics-mcp metric in the last column, where one is listed. Label the answer "analytics-mcp (dbt `inventory_model` snapshot)".
**Rules:** [universe F1](../definitions/device-universe.md) · [usable F2](../definitions/usable-unusable.md) · [active / churn F3](../definitions/customer-active-churn.md) · [location F4](../definitions/device-location.md).

**Always say, for every funnel number:** the universe is finance-invoiced devices, and it has been frozen since the last invoice on 2026-04-10, so new purchases are missing ([known-issues](../known-issues.md) #4).

Values = 19 Nov 2026 live run (total). They are for checking magnitude only, never an answer.
Groups: ONT = ONT + PNM; Router = Router + Invalid + blank.

## Totals and usable / unusable
| ID | `kpi_name` (exact) | Meaning | Check 19 Nov | analytics-mcp fallback |
|---|---|---|---:|---|
| `#1` | `total_devices (finance-invoice universe)` | All devices in `FINANCE_DEVICE_INVOICE_V1` with invoice_date < as-of | 377,707 | `total_devices` |
| `N1` | `Finance devices` | Universe rows flagged `'finance'` (excludes the 4,793 seeded opening-stock rows) | 372,914 | — |
| `N2` | `System devices` | Same as `#1` | 377,707 | — |
| `#2` | `usable_devices` | Top bucket is not fwo or rma_duplicate | 310,450 | `usable_devices` |
| `#3` | `unusable_devices (fwo + rma_duplicate)` | fwo + rma_duplicate | 67,257 | — |
| `#4/N3` | `financial_written_off (top bucket)` | Top bucket = financial_written_off | 65,880 | `financial_written_off_devices` |
| `N5` | `rma_duplicate (top bucket)` | Old device id replaced in RMA | 1,377 | — |
| `N4` | `fwo sub-bucket: traded` · `…: e_waste` · `…: ops_written_off` · `…: ops_written_off_system` · `…: other` | Split of fwo devices by their next bucket | 13,128 · 4,279 · 13,907 · 17,049 · 17,517 | — |

## Buckets reported as usable flags (and as fwo sub-buckets)
For `#5`–`#7`, give **both** rows: the device is usable when the bucket is its top bucket ("usable flag"), and unusable when it sits under fwo ("under fwo").
| ID | `kpi_name` (exact) | Check 19 Nov |
|---|---|---:|
| `#5` | `traded: usable flag` · `traded: under fwo` | 48 · 13,128 |
| `#6` | `e_waste: usable flag` · `e_waste: under fwo` | 946 · 4,279 |
| `#7` | `legacy_ops_written_off: usable flag` · `new_system_ops_written_off: usable flag` · `legacy_ops_written_off: under fwo` · `new_system_ops_written_off: under fwo` | 1,021 · 44,315 · 13,907 · 17,049 |
| `#8` | `obd: usable flag` | 7,329 |
| `#9` | `retired: usable flag` | 283 |
| `N6` | `Usable - <flag>`; flag ∈ `no flag`, `new_system_ops_written_off`, `legacy_ops_written_off`, `obd`, `defective`, `e_waste`, `retired`, `traded` | 255,036 · 44,315 · 1,021 · 7,329 · 1,472 · 946 · 283 · 48 |

## Where usable devices are
| ID | `kpi_name` (exact) | Meaning | Check 19 Nov | analytics-mcp fallback |
|---|---|---|---:|---|
| `N7` | `Usable at Warehouse` · `Usable at CSP` · `Usable at Customer - Active` · `Usable at Customer - Churn` | Location group F4; Warehouse = location wiom **or blank** (finance device not found in the system) | 92,943 · 51,595 · 88,114 · 77,798 | `usable_devices` by `location_group` / `status_location`: confirm the dimension values with `describe_metric` first |
| `N8` | `<location group> x <flag>` (e.g. `CSP x no flag`) | N7 × N6 matrix | see `sources/slack/2026-11-19/KPI_DICTIONARY.md` §4 | — |
| `N9` | `CSP - migrated_csp` · `CSP - old_csp` · `CSP - Unspecified CSP` | Usable at CSP by CSP type | 35,790 · 15,810 · 0 | — |
| `N10` | `CSP carry fee applicable` | Usable at CSP with carry fee active | 9,869 | — |

## Customers: active, churned, earning
**Always say for this section:** active = the account's last recharge expiry + 15 days ≥ as-of (not 25). These are device counts, not customer counts.
| ID | `kpi_name` (exact) | Meaning | Check 19 Nov | analytics-mcp fallback |
|---|---|---|---:|---|
| `#10` | `earning_devices (usable, customer, expiry >= as_of)` | Paying: last expiry ≥ as-of (0-day) | 75,853 | — |
| `#11` | `customer_active_devices (usable, customer, expiry + 15d >= as_of)` | Customer – Active | 88,114 | `customer_active_devices` |
| `#12` | `active_vs_churned: Active` · `active_vs_churned: Churned` | Usable devices at customers, split by F3 | 88,114 · 77,798 | `active_vs_churned_devices` by `customer_status` |
| `#13` | `non_earning_devices` | Usable − earning | 234,597 | `non_earning_devices` |
| `#14` | `device_utilization_rate % (active ÷ usable)` | `#11 ÷ #2`, % | 28.4 | `device_utilization_rate` |
| `#15` | `earning_device_percentage % (earning ÷ usable)` | `#10 ÷ #2`, % | 24.4 | `earning_device_percentage` |
| `N11` | `Active CX - <csp_type>` · `Churned CX - <csp_type>`; csp_type ∈ `migrated_csp`, `old_csp`, `Unspecified CSP` | Customer devices by the CSP type | Active 88,042 · 72; Churned 56,580 · 21,218 | — |
| `N12` | `Customer churn age <bucket>`; bucket ∈ `0-1`, `1-3`, `3-6`, `6-12`, `12-100`, `blank` (months since churn_date) | Churned usable devices at customers, by time since churn | 6,451 · 6,029 · 15,438 · 27,503 · 22,265 · 112 | `active_vs_churned_devices` by `churn_age_bucket` (bucket values not verified against the repo) |
| `N13` | `New-system ops WO churn age <bucket>` | Same, for top bucket ops_written_off_system | 28,309 total | — |
Note for `N12` / `N13`: churn ageing is measured from churn_date (last expiry + 15 d); this is not yet confirmed against the production script ([known-issues](../known-issues.md) #5).

## Partner pool
| ID | `kpi_name` (exact) | Meaning | Check 19 Nov | analytics-mcp fallback |
|---|---|---|---:|---|
| `#16` | `partner_deployed_devices (usable, customer, DEPLOYED / CUSTOMER_RECOVERY_PENDING)` | Usable at customer with status DEPLOYED or CUSTOMER_RECOVERY_PENDING | 98,848 | `partner_deployed_devices` |
| `#17` | `partner_pool_devices (usable, partner or customer)` | Usable at partner or customer | 217,512 | `partner_pool_devices` |
| `#18` | `partner_device_efficiency % (deployed ÷ pool)` | `#16 ÷ #17`, % | 45.4 | `partner_device_efficiency` |

## Ageing and fresh GRN
**Always say for this section:** ages are measured to **today** using current dbt dates (`DBT_INVENTORY_REQUEST.INVENTORY_MODEL`), whatever the as-of. With a past as-of these rows are not point-in-time: say so, or use only the live run ([known-issues](../known-issues.md) #15). Devices with no anchor date fall into `90+ days`.
| ID | `kpi_name` (exact) | Meaning | analytics-mcp fallback |
|---|---|---|---|
| `#19` | `partner_device_aging <bucket>`; bucket ∈ `0-30 days`, `31-60 days`, `61-90 days`, `90+ days` | Usable **IDLE** devices at partner, days since last received by the partner | `partner_device_aging` |
| `#20` | `warehouse_device_aging <bucket>` | Usable devices at Warehouse, days since last warehouse receipt (else first GRN if never dispatched) | — |
| `#21` | `customer_device_aging <bucket>` | Usable devices at customer, days since last install | `customer_device_aging` |
| `#22` | `fresh_grn_devices (Normal BAU, both copies, GRN date)` | Devices whose first Normal BAU supplier GRN is on or before their first dispatch (or which were never dispatched). Cumulative, not a period count. Check 19 Nov: 204,124 | `fresh_grn_devices` |

## Not in the output
- Any zone / area split (the `area` column exists inside the query but is not in the KPI layer).
- "Before Apr'25 = 1/0" rows of the sheet (broken in the sheet: always 0).
- `Device_Added as GRN` (hard-coded in the sheet).
- dbt metrics #23–#26 (reuse rate, hidden sums): analytics-mcp, not aligned or checked against the repo.

Sources: `sources/slack/2026-11-19/KPI_DICTIONARY.md`; gap analysis §2.1 and §4.1; the KPI layer at the end of SQL 01.
