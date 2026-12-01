# Tables

Database: Snowflake `PROD_DB`, queried through Metabase **database_id 113**. All tables below are referenced by the SQL in `sources/slack/`.
"Last data" values are as reported in the source docs (dates in brackets); re-check with `MAX(<date>)` before reporting numbers.

## Device master and state
| Table | Used for | Key / notes |
|---|---|---|
| `PUBLIC.FINANCE_DEVICE_INVOICE_V1` | Device universe (F1) | `device_id`, `invoice_date`. **No invoices after 2026-04-10** [KPI_DICTIONARY caveat 5] |
| `PUBLIC.T_DEVICE_AUDIT` | Device location / status history (F4), CSP for zone, LG H04/H07/H09 | `id` orders events; `MODIFIED_TIME` UTC (+330 min = IST); `SOURCE = 2` = Custody OS; custody history starts mid-state before ~16 Sep 2026 |
| `PUBLIC.UNUSABLE_DEVICE_DATE` | Unusable buckets (F2) | `DEVICE_ID`, `BUCKET`, `"DATE"` |
| `PUBLIC.OLD_BUSINESS_DEVICES` | obd flag | |
| `PUBLIC.RETIRED_DEVICES` | retired flag | `IS_RETIRED = 1` |
| `PUBLIC.RMA_DUPLICATE_DEVICES` | rma_duplicate | `OLD_DEVICE_ID`, `"DATE"` |
| `INVENTORY_MODEL` (unqualified in the SQL) | PNM-duplicate exclusion (`pnm` CTE) | built with the old rules |
| `PROD_DB.DBT_INVENTORY_REQUEST.INVENTORY_MODEL` | dbt ageing anchors in 01 SQL | old rules |

## Customer / recharge
| Table | Used for | Notes |
|---|---|---|
| `PUBLIC.T_ROUTER_USER_MAPPING` | Recharge expiry (F3) | `OTP = 'DONE' AND DEVICE_LIMIT = 10`; `OTP_EXPIRY_TIME`, `CREATED_ON` UTC |
| `PUBLIC.T_WG_CUSTOMER` | NASID → ACCOUNT_ID | |

## Partner / geography
| Table | Used for | Notes |
|---|---|---|
| `CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT` | migrated_csp | `_FIVETRAN_ACTIVE` |
| `PUBLIC.HIERARCHY_BASE` | Area Delhi/Bharat | `DEDUP_FLAG = 1`, `MIS_CITY` |
| `PUBLIC.SUPPLY_MODEL` | LG CSP-city zone | `PARTNER_ACCOUNT_ID`, `CITY` |

## Orders and dispatch
| Table | Used for | Notes |
|---|---|---|
| `PUBLIC.T_INVENTORY_REQUEST` | CSP device orders, status, AUDIT JSON. Order funnel source for orders created **before** 22 Nov 2026 | `ADDED_TIME` already IST (`ir_ts_to_ist_min = 0`); `_fivetran_deleted`. The LG main query also references `POSTGRES_RDS_INVENTORY_INVENTORY.T_INVENTORY_REQUEST`. **Feed stalled:** both copies stopped syncing on 2026-11-23 13:37 UTC; newest order 23 Nov 17:20 IST (checked 2026-12-01) |
| `CSP_ASSET_CUSTODY_SERVICE_CSP_ASSET_CUSTODY_SERVICE.DEVICE_ORDERS` | Boxes per order (`NETBOX_IDS`), `DISPATCHED_AT`. Since 2026-12-01 also the LG order funnel source for orders created **on or after** 22 Nov 2026: `approved_at`, `quantity_approved`, `created_at`, `csp_id` | Order key = **`ORDER_ID`** (matches `T_INVENTORY_REQUEST.ORDER_ID`). `DISPATCH_REF` is NULL on every row since the 2026-11-23 re-sync (0 of 1,969 active rows on 2026-12-01); the `sql/` copies of 02 / 04a join on `ORDER_ID` ([known issue 20](../known-issues.md)). `_fivetran_active`. `CREATED_AT` / `DISPATCHED_AT` are UTC: convert to IST |
| `PYROPS_SALE_DETAIL` (both copies) | Pyrops-only dispatches | `ORDERID`, `SHIP_DATE`, `ORDERCREATIONDATE` |

## Returns, swaps, pickups
| Table | Used for | Notes |
|---|---|---|
| `CSP_ASSET_CUSTODY_SERVICE_...RETURN_EVENT` | Return receipts (ACS), damage origin | `RETURNED_AT`, `RETURNED_FROM_STATE`, `RETURNED_BY_TYPE` |
| `CSP_ASSET_CUSTODY_SERVICE_...DEVICE_SWAP` | Swap detection; old H14 proxy | `STATE = 'COMMITTED'` |
| `POSTGRES_RDS_INVENTORY_INVENTORY.DEVICE_SWAP_AUDIT` | Legacy swaps | |
| `PUBLIC.RA_APP_PICKUP_DONE_BY_RA` | RA pickups (By RA rule) | `device_id`, `action_at` |
| `PUBLIC.PYROPS_WIOM_SALE_RETURN_REPORT` | Return gate entry | `CREATED_ON` + 20 min; `RETURN_TYPE` |
| `LOGISTIC_LOG` | 3PL return pickups | `is_return` is 0 on every row → not usable |

## Pyrops (warehouse)
See [../definitions/pyrops-rules.md](../definitions/pyrops-rules.md) for both copies and filters. Tables: INWARD, SALES_RETURN, TRANSFER_RECEIPT, SALE_DETAIL, SALE_DETAIL__TRANSFER, SALE_DETAIL__PURCHASE_RETURN, GATE_PASS_REPORT, PUTAWAY_DETAIL.

## Feed ends reported in the sources
| Feed | Last data | As of |
|---|---|---|
| Finance invoices | 2026-04-10 | 19 Nov |
| Netbox supplier GRN (Normal BAU) | 2026-07-30 (no BAU gate pass since 30 Jul) | 18–19 Nov |
| Supplier inward / gate pass (any item) | 2026-11-12 | 19 Nov |
| Return gate entry | 2026-11-17 | 19 Nov |
| Return GRN | 2026-11-18 | 19 Nov |
| Inventory requests (`T_INVENTORY_REQUEST`) | 2026-11-23 17:20 IST — **stalled** (last sync 2026-11-23 13:37 UTC) | 1 Dec |
| CSP OS device orders (`DEVICE_ORDERS`) | current (orders created 2026-12-01) | 1 Dec |
| STN dispatch | 2026-11-02 | 19 Nov |
| Netbox transfer receipt | none since 2026-08-03 except GGN backfill | 18 Nov |
| RTV / RMA | 2026-06-12 | 19 Nov |
| Return-GRN gap | 2026-10-16 – 2026-11-05 (Mumbai none after 15 Oct, Delhi only 23 Oct) | 18 Nov |
Sources: `LG_KPI_DICTIONARY.md` caveat 6, `COLUMN_STATUS.md` refresh notes, `LG_Dashboard_DB_KPIs.md` caveats; the two order rows were checked in Snowflake on 2026-12-01.
