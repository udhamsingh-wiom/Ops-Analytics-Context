# Device Inventory Funnel — KPI dictionary (Summary_v2)

Source sheet: `Summary_v2` (gid 260309108) of spreadsheet `169yTgTOUSZhT6KuUaEMcZSHDyPtVuNUq1P25XFZbr3M`.
Live run: **2026-11-19 17:59 IST** (Snowflake PROD_DB via Metabase db 113, 75 s).

## How the dashboard is built

```
finance_device_invoice_v1 (invoice_date < as_of)  ──LEFT JOIN on device_id──►  device snapshot query (as_of)
        │                                                                              │
        └──────────── Python groupby → agg_raw tab (13 dims + device count) ◄──────────┘
                                         │
                       Summary_v2 = SUMIFS over agg_raw (month = EOMONTH)
```

- **Grain**: one row per finance-invoice device. The universe is `finance_device_invoice_v1`. A device that is in the system but has no invoice row is not counted.
- **Snapshot**: each month column = state at `next_month_start_date` (exclusive). For live, `as_of = CONVERT_TIMEZONE('Asia/Kolkata', CURRENT_TIMESTAMP())`.
- **Device group**: `device_type` comes from the finance table (`device_type_1`), with the system type as fallback. **ONT** = `ONT` + `PNM`. **Router** = `Router` + `Invalid` + blank.
- **Location group**: `wiom` (warehouse) = `location IN ('wiom', blank)`. Blank means the finance device was not found in the system. `partner` = CSP. `active_customer` = `customer` with `is_active = 1`. `churn_customer` = `customer` with `is_active = 0`.
- **is_active**: `churn_date >= as_of`, where `churn_date = MAX(otp_expiry_time + 5:30) + 15 days` (T_ROUTER_USER_MAPPING, OTP='DONE', DEVICE_LIMIT=10). **Changed from the sheet's 25 days to 15 days**, so Active/Churn figures will not match Summary_v2 columns built with 25 days.
- **Unusable bucket priority**: financial_written_off > traded > e_waste > rma_duplicate > ops_written_off > retired > obd > defective. A latest audit status of `WRITTEN_OFF` (including SALE_TO_PARTNER) becomes `ops_written_off_system`, unless the device is already fwo, traded or e_waste.

SQL files:
- [base_device_snapshot.sql](base_device_snapshot.sql) builds the device-level `dev` CTE (live `as_of`).
- [kpi_summary_v2_live.sql](kpi_summary_v2_live.sql) appends to the base and returns every KPI below as `(kpi_section, kpi_name, device_group, value)`.

Every KPI below is `COUNT(*)` over the `k` CTE with the filter shown. `b` is the unusable bucket, `sb` the sub-bucket and `loc` the location, all with blanks as `''`. `usable = b NOT IN ('financial_written_off','rma_duplicate')`.

---

## 1. Inventory

| KPI | Definition | Sheet logic | SQL filter | Live ONT | Live Router | Live Total | Sheet Aug'26 |
|---|---|---|---|---:|---:|---:|---:|
| Finance | Devices on purchase invoices up to the month end | `SUMIFS(finance_data!C, invoice_date <= EOMONTH)` (manual tab) | `is_in_finance_invoice_date = 'finance'` | 260,301 | 112,613 | 372,914 | 372,914 |
| System | All devices in the finance-invoice universe, with or without a system record | `SUM(agg_raw.N)` | *(none)* | 262,561 | 115,146 | 377,707 | 377,707 |
| Delta Finance − System | Universe rows not marked as finance invoices (seeded opening stock: 4,793 rows dated 2022-01-01 / 2024-04-01) | `Finance − System` | finance − system | (2,260) | (2,533) | (4,793) | (4,793) |
| Device_Added as GRN | — | Hard-coded values in early months; blank now | not reproducible | — | — | — | — |

## 2. Unusable = financial write-off + RMA duplicate

Only these two buckets are unusable. Every other bucket (traded, e_waste, ops write-offs, retired, obd, defective) counts as **Usable** and is shown as a flag in section 3.

| KPI | Definition | SQL filter | Live ONT | Live Router | Live Total | Sheet Aug'26 |
|---|---|---|---:|---:|---:|---:|
| **Unusable (total)** | System − Usable | `b IN ('financial_written_off','rma_duplicate')` | 17,158 | 50,099 | 67,257 | 67,257 |
| rma_duplicate | Old device ID replaced in RMA (RMA_DUPLICATE_DEVICES) | `b='rma_duplicate'` | 543 | 834 | 1,377 | 1,377 |
| financial_written_off | Written off in the books (UNUSABLE_DEVICE_DATE) | `b='financial_written_off'` | 16,615 | 49,265 | 65,880 | 65,880 |
| ↳ traded | fwo that are also traded | `+ sb='traded'` | 258 | 12,870 | 13,128 | 13,128 |
| ↳ e_waste | fwo that are also e-waste | `+ sb='e_waste'` | 2,393 | 1,886 | 4,279 | 4,279 |
| ↳ legacy_ops_written_off | fwo + legacy ops write-off list | `+ sb='ops_written_off'` | 2,659 | 11,248 | 13,907 | 13,906 |
| ↳ new_system_ops_written_off | fwo + latest audit status WRITTEN_OFF | `+ sb='ops_written_off_system'` | 6,157 | 10,892 | 17,049 | 16,961 |
| ↳ other | fwo − (traded + e_waste + ops_wo) | `+ sb NOT IN (above)` | 5,148 | 12,369 | 17,517 | 17,606 |

Each fwo row is also split by location (`wiom` / `partner` / `active_customer` / `churn_customer`). Add `AND loc_group = '<x>'`.

## 3. Usable (everything that is not fwo or RMA duplicate), with flags

`usable_flag` = the device's top unusable bucket: `no flag` when the device has none, `legacy_ops_written_off` for `ops_written_off`, `new_system_ops_written_off` for `ops_written_off_system`, and otherwise the bucket name. A device carries only one flag, chosen by priority: traded > e_waste > ops_written_off > retired > obd > defective. A latest audit status of WRITTEN_OFF overrides every bucket below e_waste (rma_duplicate, ops_written_off, retired, obd, defective) with new_system_ops_written_off. So an RMA duplicate that was later written off counts as Usable with that flag, which is the same as the sheet's current logic.

| KPI | SQL filter | Live ONT | Live Router | Live Total | Sheet Aug'26 |
|---|---|---:|---:|---:|---:|
| **Usable (total)** | `usable=1` | 245,403 | 65,047 | **310,450** | 310,450 |
| ↳ no flag (clean) | `usable_flag='no flag'` | 203,813 | 51,223 | 255,036 | — |
| ↳ new_system_ops_written_off | `usable_flag='new_system_ops_written_off'` | 39,406 | 4,909 | 44,315 | 44,280 |
| ↳ obd (old business device) | `usable_flag='obd'` | 114 | 7,215 | 7,329 | — |
| ↳ defective | `usable_flag='defective'` | 1,136 | 336 | 1,472 | — |
| ↳ legacy_ops_written_off | `usable_flag='legacy_ops_written_off'` | 866 | 155 | 1,021 | 1,019 |
| ↳ e_waste | `usable_flag='e_waste'` | 55 | 891 | 946 | 946 |
| ↳ retired | `usable_flag='retired'` | 13 | 270 | 283 | — |
| ↳ traded | `usable_flag='traded'` | 0 | 48 | 48 | 48 |

## 4. Usable by location, with flags

| KPI | SQL filter | Live ONT | Live Router | Live Total | Sheet Aug'26 (25-day) |
|---|---|---:|---:|---:|---:|
| Warehouse | `usable=1 AND loc IN ('wiom','')` | 51,454 | 41,489 | 92,943 | 93,512 |
| CSP | `usable=1 AND loc='partner'` | 44,681 | 6,914 | 51,595 | 54,104 |
| Customer | `usable=1 AND loc='customer'` | 149,268 | 16,644 | 165,912 | 162,834 |
| Customer – Active (15-day) | `+ is_active=1` | 80,213 | 7,901 | 88,114 | 90,298 |
| Customer – Churn (15-day) | `+ is_active=0` | 69,055 | 8,743 | 77,798 | 72,536 |

Location × flag (live total devices, ONT + Router). SQL: `usable=1 AND loc_group='<location>' AND usable_flag='<flag>'`.

| Flag | Warehouse | CSP | Customer – Active | Customer – Churn | Total |
|---|---:|---:|---:|---:|---:|
| no flag | 84,418 | 33,659 | 87,770 | 49,190 | 255,037 |
| new_system_ops_written_off | 7 | 15,931 | 67 | 28,309 | 44,314 |
| obd | 7,263 | 22 | 24 | 20 | 7,329 |
| defective | 64 | 1,073 | 219 | 116 | 1,472 |
| legacy_ops_written_off | 3 | 888 | 0 | 130 | 1,021 |
| e_waste | 938 | 1 | 2 | 5 | 946 |
| retired | 202 | 21 | 32 | 28 | 283 |
| traded | 48 | 0 | 0 | 0 | 48 |
| **Total** | **92,943** | **51,595** | **88,114** | **77,798** | **310,450** |

Warehouse/CSP from the 18:10 IST run; Active/Churn re-run 18:15 IST with the 15-day window. A one-device shift between runs (live data) explains the ±1 in the flag totals.

## 5. CSP / Customer by CSP type

`csp_type`: `migrated_csp` = partner exists in CSP_ACCOUNT (Fivetran active). `old_csp` = legacy LCO partner. Blank = "Unspecified CSP".

| KPI | SQL filter | Live ONT | Live Router | Live Total |
|---|---|---:|---:|---:|
| CSP – migrated_csp | `usable=1 AND loc='partner' AND csp_type='migrated_csp'` | 31,824 | 3,966 | 35,790 |
| CSP – old_csp (Legacy Partner) | `… csp_type='old_csp'` | 12,862 | 2,948 | 15,810 |
| CSP – Unspecified | `… csp_type IS NULL` | 0 | 0 | 0 |
| CSP – carry fee applicable | `usable=1 AND loc='partner' AND is_carry_fee_active=1` | 8,710 | 1,159 | 9,869 |
| Active CX – migrated_csp (15-day) | `usable=1 AND loc='customer' AND is_active=1 AND csp_type='migrated_csp'` | 80,146 | 7,896 | 88,042 |
| Active CX – old_csp (15-day) | `… csp_type='old_csp'` | 67 | 5 | 72 |
| Churned CX – migrated_csp (15-day) | `… is_active=0 AND csp_type='migrated_csp'` | 50,466 | 6,114 | 56,580 |
| Churned CX – old_csp (15-day) | `… is_active=0 AND csp_type='old_csp'` | 18,589 | 2,629 | 21,218 |

## 6. Churn ageing (months since churn_date = last expiry + 15 days)

| Bucket | SQL filter (`usable=1 AND loc='customer' AND is_active=0 AND last_recharge_bucket=…`) | Live ONT | Live Router | Live Total |
|---|---|---:|---:|---:|
| <1 month | `'0-1'` | 5,964 | 487 | 6,451 |
| 1-3 month | `'1-3'` | 5,442 | 587 | 6,029 |
| 3-6 month | `'3-6'` | 13,921 | 1,517 | 15,438 |
| 6-12 month | `'6-12'` | 24,740 | 2,763 | 27,503 |
| 12+ month | `'12-100'` | 18,921 | 3,344 | 22,265 |
| blank | `IS NULL` (no recharge record) | 67 | 45 | 112 |
| **Total churn** | | **69,055** | **8,743** | **77,798** |

New-system ops-written-off churn ageing uses the same buckets with `b='ops_written_off_system' AND loc='customer' AND is_active=0`. Live total: ONT 25,516, Router 2,793.

---

## Validation and caveats

1. **Reproduces the sheet.** With `as_of = '2026-09-01'` the SQL matches the Aug'26 column exactly for System, fwo and its sub-buckets, RMA and Usable. Location splits differ by ≤ 31 devices out of ~80k. This is source data drift since the snapshot was taken (late audit and recharge rows), not a logic gap.
2. **The churn window is 15 days, not 25.** Validation item 1 and the "Sheet Aug'26" column refer to the sheet's 25-day logic. With 15 days, about 3,000 devices move from Active to Churn (88,114 vs 91,093 at 25 days).
3. **The ageing logic differs from your pasted script.** The script buckets `Active / 0-6 / 6-12 / 12+ Months`. `agg_raw` actually holds `0-1 / 1-3 / 3-6 / 6-12 / 12-100`, so a newer script version feeds the sheet. Measuring from **churn_date** reproduces Aug'26 Router churn ageing exactly (ONT within ±8). Measuring from last_expiry does not. Please confirm against the production script.
4. **"Before Apr'25 = 1 / 0" rows (CSP detailed breakdown) are always 0.** Their SUMIFS filter `last_recharge_bucket` = 1/0, but that column now holds ageing strings. Those rows are broken in the sheet, so I left them out.
5. **The System total is frozen at 377,707.** `finance_device_invoice_v1` has no invoices after 2026-04-10, so new purchases will not appear until that table is refreshed.
6. **Possible double counting.** `trums` groups by (ACCOUNT_ID, NASID). A customer account with more than one NASID joins several times. The sheet has the same behaviour, and the SQL keeps it so the numbers match.
7. **Not derivable from data:** `Finance` comes from the manual `finance_data` tab. It currently equals the `'finance'` flag count in `finance_device_invoice_v1`. `Device_Added as GRN` is hard-coded.
