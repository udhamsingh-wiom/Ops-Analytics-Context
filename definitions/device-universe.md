# Device universe and device group (F1)

Status: **agreed new logic** (used by Device Funnel and Movement). dbt `inventory_model` still uses the old universe; see [../projects/dbt-inventory-request.md](../projects/dbt-inventory-request.md) open decision 1.
Source: gap analysis §1 F1, `KPI_DICTIONARY.md` "How the dashboard is built" (sources/slack/2026-11-19).

## Universe
- Table: `PROD_DB.PUBLIC.FINANCE_DEVICE_INVOICE_V1` (`device_id`, `invoice_date`, `device_type_1`, `is_in_finance_invoice_date`).
- A device is in the universe as of a date when `invoice_date < as_of`. One row per device.
- **Finance** = rows with `is_in_finance_invoice_date = 'finance'`. The other rows are seeded opening stock (4,793 rows dated 2022-01-01 / 2024-04-01).
- A device that exists in the system but has no invoice row is **not counted**. A finance device with no system record is counted at location `wiom` (blank location).
- **Freshness warning:** the table has no invoices after **2026-04-10**, so the universe is frozen at 377,707 until it is refreshed.

Old dbt universe (for comparison only): union of t_device, t_wg_customer_audit, pyrops inward, physical_audit_march24, warehouse_physical_tracking, minus marketplace = 375,528 (19 Nov). 8,851 invoiced devices are missing from it; 6,672 dbt devices are not invoiced.

## Device type and group
- `device_type = COALESCE(NULLIF(device_type_1,''), system_type)`.
- System type, when needed, is derived from the device id (base SQL `tt` CTE): numeric > 9999 → Router; other numeric → Invalid; `sy%` / `gx%` → ONT; `pnm%` → PNM; else Invalid.
- **ONT group** = ONT + PNM. **Router group** = Router + Invalid + blank.
- `Invalid` is **not** unusable on its own any more (it was in old dbt).

## inv_type (how the device entered the snapshot)
| Value | Meaning |
|---|---|
| `ssot` | Device has a `T_DEVICE_AUDIT` row |
| `fresh_grn` | Pyrops supplier GRN (Normal BAU), no audit row yet |
| `invoice_only` | Only in the finance table |

PNM duplicates: devices that share a MAC with a `PNM%` device are excluded from the fresh-GRN branch (`pnm` CTE).
