# Customer active / churned / paying (F3)

Status: **agreed new logic** (Device Funnel, Movement). Open point: paid-plan basis (gap analysis §6 decision 4).
Source: gap analysis §1 F3; `KPI_DICTIONARY.md`; SQL CTEs `trums`, `trumss` in `base_device_snapshot.sql`, `trum_vis` / `trum_int` in `movement_base.sql`.

## Inputs
`T_ROUTER_USER_MAPPING trum JOIN T_WG_CUSTOMER twc ON trum.ROUTER_NAS_ID = twc.NASID`
Filters: `OTP = 'DONE' AND DEVICE_LIMIT = 10 AND trum.CREATED_ON + 5:30 < as_of`. No `store_group_id = 0` filter (decision 4 asks to confirm this).

## Per customer account (`twc.ACCOUNT_ID`)
- `last_expiry = MAX(OTP_EXPIRY_TIME + 5:30)` (IST)
- `churn_date = last_expiry + 15 days`
- Joined to the device on the device's latest audit `USER_ACCOUNT_ID`.

## Flags (only for devices at location `customer`; 0 elsewhere)
| Flag | Rule |
|---|---|
| `is_active` | `churn_date >= as_of` (15-day grace) |
| `is_paying` (= "earning") | `last_expiry >= as_of` (0-day) |
| Churned | at customer and `is_active = 0` |

**15 days, not 25.** The Google Sheets (Summary_v2, Movement Overview V1) originally used 25 days; numbers built with 25 days will not match.

## Churn ageing (`last_recharge_bucket`, days since `churn_date`)
`0-1` ≤ 30 · `1-3` ≤ 90 · `3-6` ≤ 180 · `6-12` ≤ 360 · `12-100` > 360 · blank = no recharge record.
Measured from **churn_date**, not last_expiry (this reproduces the sheet's Aug'26 Router ageing exactly). Confirm against the production script (KPI_DICTIONARY caveat 3).

## Known issues
- `trums` groups by (ACCOUNT_ID, NASID): an account with several NASIDs joins more than once → possible double counting. Kept to match the sheet (KPI_DICTIONARY caveat 6).
- NAS_IDs are reused across devices; any device ↔ recharge join over time must be time-bounded.

## Old logic (dbt `int_inventory_model_last_recharge`)
Path `t_device.long_nas_id → t_wg_customer.nasid → t_router_user_mapping`; picks the latest `created_on` row instead of max expiry (bug B7). 19 Nov: dbt grace_active 88,352 vs new Customer–Active 88,111–88,114 (run-to-run drift).
