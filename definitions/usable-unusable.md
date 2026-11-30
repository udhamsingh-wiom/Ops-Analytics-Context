# Usable / unusable and usable_flag (F2)

Status: **agreed new logic** (Device Funnel, Movement). Old dbt logic differs (see bottom).
Source: gap analysis §1 F2; `KPI_DICTIONARY.md` §2–3; SQL CTEs `u1`, `u_ranked`, `u`, `tt` in `base_device_snapshot.sql`.

## Rule
**Unusable = `financial_written_off` + `rma_duplicate` only.** Every other bucket is **Usable** and is reported as a `usable_flag`.

## Step 1 — top bucket per device (exclusive, as of the date)
Sources, each dated (`DATE < as_of`):
| Bucket | Source |
|---|---|
| financial_written_off, traded, e_waste, ops_written_off, defective | `UNUSABLE_DEVICE_DATE` (`BUCKET` column) |
| obd | `OLD_BUSINESS_DEVICES` (dated 2001-01-01) |
| retired | `RETIRED_DEVICES WHERE IS_RETIRED = 1` (dated 2001-01-01) |
| rma_duplicate | `RMA_DUPLICATE_DEVICES.OLD_DEVICE_ID` |

Priority (lowest number wins): financial_written_off 1 > traded 2 > e_waste 3 > rma_duplicate 4 > ops_written_off 5 > retired 6 > obd 7 > defective 8.

- `unusable_sub_bucket` = the highest non-fwo bucket, set **only** when the top bucket is fwo.
- Match on `device_id` first, then fall back to MAC (`COALESCE(u, u3)` where `u3` joins on `mac_id`).

## Step 2 — status override
If the latest `T_DEVICE_AUDIT` status is `WRITTEN_OFF` (`SALE_TO_PARTNER` is normalised to `WRITTEN_OFF`):
- **Bucket:** if the top bucket is **not** fwo / traded / e_waste, it becomes `ops_written_off_system`.
- **Sub-bucket:** if the sub-bucket is **not** traded / e_waste, it becomes `ops_written_off_system` — **for any device**, including devices whose top bucket is not fwo (so the "sub-bucket only when fwo" rule in Step 1 no longer holds after the override).
- **Use the sub-bucket only together with `unusable_bucket = 'financial_written_off'`.** Every sub-bucket KPI in the SQL filters on that; a sub-bucket count without it also picks up usable written-off devices.
Consequence: an `rma_duplicate` that was later written off becomes `ops_written_off_system`, i.e. **usable**.

## Step 3 — usable_flag (usable devices)
| Top bucket | usable_flag |
|---|---|
| none | `no flag` |
| ops_written_off | `legacy_ops_written_off` |
| ops_written_off_system | `new_system_ops_written_off` |
| traded / e_waste / retired / obd / defective | same name |

For unusable rows the flag holds `financial_written_off` or `rma_duplicate`. A flag change on a usable device is **not** a movement (Movement dashboard).

## Live check (19 Nov 2026, total)
Usable 310,450 · Unusable 67,257 (fwo 65,880 + RMA 1,377). Usable flags: no flag 255,036 · new_system_ops_wo 44,315 · obd 7,329 · defective 1,472 · legacy_ops_wo 1,021 · e_waste 946 · retired 283 · traded 48. fwo sub-buckets: traded 13,128 · e_waste 4,279 · legacy ops 13,907 · new-system ops 17,049 · other 17,517.
Source: `KPI_DICTIONARY.md` §2–3. Re-run the SQL for current values.

## Old logic (dbt `int_inventory_model_status_flags`, do not use for new answers)
Independent non-exclusive flags; Unusable = obd OR retired OR traded OR e_waste OR fin_wo OR device_type='Invalid'. Gave usable 298,549 / unusable 76,979 on 19 Nov.
The local skill `wiom-device-analytics` still uses this old "usable device filter"; prefer this file.
