# Pyrops (warehouse system) rules (F5)

Source: gap analysis §1 F5; `LG_Dashboard_DB_KPIs.md` "Common rules"; `COLUMN_STATUS.md`.

## Read both copies
| Copy | Schema | Column names | Filter |
|---|---|---|---|
| Legacy | `PROD_DB.PUBLIC.PYROPS_*` (double underscore, e.g. `PYROPS_INBOUND_DATA__INWARD`) | `description2`, `no2`, dates as TEXT → `TRY_TO_TIMESTAMP` | — |
| New | `PROD_DB.PYROPS.PYROPS_*` (single underscore, e.g. `PYROPS_INBOUND_DATA_INWARD`) | `description_2`, `no_2`, dates typed | `NOT COALESCE(_fivetran_deleted, FALSE)` |

`UNION` both. Gurgaon warehouse **WIOM-HQ-GGN exists only in the new copy** (sale detail from 2 Nov 2026, sales return from 6 Nov, transfer receipt 2 Nov).
`PYROPS_WIOM_SALE_RETURN_REPORT` (return gate entry) is read from `PUBLIC` only; the `_DUMP` table is not used (no `CREATED_ON`).

## Netbox only
`description2 = 'Normal BAU' AND no2 IN ('ONT','Router')` (new copy: `description_2` / `no_2`).

## Device key
`UPPER(TRIM(SERIALNO))`. Return gate entry uses `REGEXP_REPLACE(UPPER(TRIM(device_id)), '[.]0$', '')`.

## Tables
| Flow | Table (legacy name) |
|---|---|
| Supplier GRN (inward) | `PYROPS_INBOUND_DATA__INWARD` |
| Return GRN (sales return) | `PYROPS_INBOUND_DATA__SALES_RETURN` |
| Transfer receipt (STN in) | `PYROPS_INBOUND_DATA__TRANSFER_RECEIPT` |
| Dispatch to CSP | `PYROPS_SALE_DETAIL` |
| Transfer dispatch (STN out) | `PYROPS_SALE_DETAIL__TRANSFER` |
| Return to vendor (RTV / RMA) | `PYROPS_SALE_DETAIL__PURCHASE_RETURN` |
| Supplier gate pass | `PYROPS_GATE_PASS_REPORT` |
| Return gate entry | `PYROPS_WIOM_SALE_RETURN_REPORT` (`CREATED_ON` + 20 min) |
| Putaway | `PYROPS_PUTAWAY_DETAIL` (stock columns) |

## Quantities on GRN lines
Good = `OKQUANTITY`, bad = `REJECTQUANTITY`. `HOLDQUANTITY` is 0 on every line. The QC result is recorded at GRN registration, so "GRN to QC" lag is always 0.

## Dates
GRN date = `GRNREGISTEREDDATE` (not `invoice_date`; dbt bug B1). Pyrops timestamps are IST wall-clock.

## Known gaps in the base funnel / movement SQL
`base_device_snapshot.sql` (`fd`) and `movement_base.sql` (`grn_rows`) read only the **legacy** inward table and map only `001-SAKET` → Delhi. They do not yet apply this file fully. See [../known-issues.md](../known-issues.md).
