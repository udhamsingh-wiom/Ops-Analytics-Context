# LG Daily Dashboard: KPIs driven from the database

Scope: only the LG Daily Dashboard KPIs whose numbers come from Snowflake (PROD_DB, run through Metabase, database 113).
Not included:
- **Outbound to CSP (3PL forward)** rows. They come from the Google Sheet "Forward Inventory : Dispatch & Rejection Tracker_Delhi WH" (Orders tab).
- **Targets**, which come from the LG Targets tab.
- **Reverse rows with no data source.** Tickets raised, Unique CSPs, Net tickets, Boxes in net tickets, Share of net tickets, Open, Closed (full / partial / no retrieval), D+2 / D+5 / D+7 / D+8 attempt buckets, Pickup attempt rate, Pickups done, Pickup success rate, Retrieval TAT adherence and Pickup to warehouse TAT. Each of these is either not filled at all or points at a Log column that is always blank, because Snowflake has no pickup-attempt, scheduling or pickup-date records.

## How the numbers flow
1. Two SQL queries write one row per IST day x zone (Delhi / Mumbai / Bharat) into the **LG Daily Log** tab:
   - `lg_daily_log_all.sql` writes columns A:BV.
   - `lg_dashboard_v2_block.sql` writes columns BW:DG.
   - Both use the same parameters (start_date 2026-09-01, end_date = last complete day).
2. The Dashboard reads the Log with `SUMIFS(Log column, Date = column date, Zone = selected zone, or * for All)`.
   - A % row is numerator / denominator for that date.
   - It is left blank when the denominator is 0.
   - A "-" means 0.

**Common rules**
- **Netbox only:**
  - Pyrops lines: `description2 = 'Normal BAU'` and `no2 IN ('ONT','Router')`.
  - New-copy columns are named `description_2` / `no_2` and use `_fivetran_deleted = FALSE`.
- **Both Pyrops copies are read:** `PROD_DB.PUBLIC.PYROPS_*` (legacy) UNION `PROD_DB.PYROPS.PYROPS_*` (new).
- **Zone:**
  - Warehouse-side KPIs use the warehouse: 001-SAKET and WIOM-HQ-GGN = Delhi, 002-MUMBAI = Mumbai, anything else = Bharat.
  - CSP-side KPIs use the CSP's city in `PUBLIC.SUPPLY_MODEL`: Delhi / Mumbai / else Bharat. Returns use the last CSP of the box in `PUBLIC.T_DEVICE_AUDIT` before the event.
- **Cohort KPIs** ("... of boxes received") are counted on the **gate-entry / receipt date**, as of the run time. Recent days keep changing as GRNs arrive.

---

## 1. Receive and GRN from supplier

| KPI | Dashboard logic | How it is computed | Source tables | Log col | Query |
|---|---|---|---|---|---|
| Boxes received from supplier (physical) | Quantity of netbox at gate entry that day, Normal BAU | Sum of `TOTALGATEPASSQTY` on gate-pass lines created that day (Normal BAU items that appear in Netbox inward) | PYROPS_GATE_PASS_REPORT (both) | AR | lg_daily_log_all.sql |
| New GRN from supplier (H01) | GRN of boxes received from supplier | Distinct serials GRN'd against the invoice + item of gate passes first created that day (cohort on gate date) | PYROPS_INBOUND_DATA__INWARD (both), PYROPS_GATE_PASS_REPORT | BW | lg_dashboard_v2_block.sql |
| Fresh GRN passed QC | OK quantity of H01 | Distinct GRN'd serials with `OKQUANTITY > 0`, dated by the first gate pass of the invoice + item | PYROPS_INBOUND_DATA__INWARD (both) | K | lg_daily_log_all.sql |
| Fresh GRN failed QC | Reject quantity of H01 | Distinct GRN'd serials with `REJECTQUANTITY > 0`, same dating | same | L | lg_daily_log_all.sql |
| Fresh pending for QC | GRN still pending of H01 | Gate-pass quantity of the day minus distinct serials GRN'd so far (per invoice + item, floor 0) | GATE_PASS_REPORT, INWARD | BX | lg_dashboard_v2_block.sql |
| Supplier TAT D / D+1 / D+2 / D+3+ (%) | Same day / D+1 / D+2 / D+3+ GRN of gate entry | Days from first gate pass to GRN date, bucketed; each bucket / sum of buckets | same | BY / BZ / CA / CB | lg_dashboard_v2_block.sql |
| GRN done by D+1 (%) | Till D+1 GRN of gate entry | (D + D+1) / all buckets | same | BY+BZ | lg_dashboard_v2_block.sql |

Note: there has been no Normal BAU supplier gate entry since 1 Sep, so this section shows 0. The supplier feed in Snowflake currently ends 12 Nov.

## 2. Order to dispatch (logic kept as before)

| KPI | How it is computed | Source tables | Log col | Query |
|---|---|---|---|---|
| Orders due for dispatch | Approved inventory requests (`STATUS >= 30`, approved router + ONU qty > 0) counted on the order **creation** date (IST); zone = ordering CSP city | PUBLIC.T_INVENTORY_REQUEST, SUPPLY_MODEL | N | lg_daily_log_all.sql |
| Boxes dispatched (H03) | Boxes of the orders created that day that have been dispatched: DEVICE_ORDERS `NETBOX_IDS`. Also counts Pyrops-only dispatches (orders with no DEVICE_ORDERS record), dated by the Pyrops order date | CSP_ASSET_CUSTODY_SERVICE...DEVICE_ORDERS, PYROPS_SALE_DETAIL (both) | O | lg_daily_log_all.sql |
| Order fulfilment rate (%) | Orders dispatched in full (boxes >= approved quantity) / orders due, same creation-date cohort | as above | AM / N | lg_daily_log_all.sql |
| Order to dispatch TAT D / D+1 / D+2 / D+3+ (%) | Of orders dispatched in full, days from creation to the last box shipped; each bucket / sum | as above | AN / AO / AP / AQ | lg_daily_log_all.sql |
| Dispatched by D+1 (%) | (D + D+1) / all buckets | as above | AN+AO | lg_daily_log_all.sql |

## 3. Reverse from CSP point (only the rows with data)

| KPI | How it is computed | Source tables | Log col | Query |
|---|---|---|---|---|
| Reverse boxes booked | Retrieval requests raised: runs of T_DEVICE_AUDIT status `RETRIEVAL_PENDING` (SOURCE = 2) that start that day, from CUSTODIED / IDLE / LOST, or DEPLOYED with reason DEVICE_SWAP. Includes bulk system waves | PUBLIC.T_DEVICE_AUDIT | T | lg_daily_log_all.sql |
| Successful attempts | `RETRIEVAL_PENDING -> RETURNED` moves, dated by the confirmation (warehouse return), not the pickup visit | PUBLIC.T_DEVICE_AUDIT | Y | lg_daily_log_all.sql |

## 4. Return to GRN (cohort on return receipt date)

**Return receipt** is the union of two sources:
- Pyrops return gate entry: `PYROPS_WIOM_SALE_RETURN_REPORT`, `CREATED_ON` + 20 min.
- Custody OS returns: `CSP_ASSET_CUSTODY_SERVICE...RETURN_EVENT`, `RETURNED_AT`. This includes returns from LOST / WRITTEN_OFF.

Scans of the same serial within 7 days count as **one receipt**, dated by the earliest scan.

The **GRN of a receipt** is the first `PYROPS_INBOUND_DATA__SALES_RETURN` GRN (both copies) on or after the receipt date and before the next receipt.

| KPI | Dashboard logic | How it is computed | Log col | Query |
|---|---|---|---|---|
| Return boxes received (physical) | Netbox entries in the sale return report | Distinct receipts that day (Pyrops gate + ACS RETURN_EVENT) | CC | lg_dashboard_v2_block.sql |
| By RA | Return by RA | Pyrops `RETURN_TYPE = 'Return by RA'`. If there is no Pyrops type: RA if `PUBLIC.RA_APP_PICKUP_DONE_BY_RA` has a pickup in the 30 days before the receipt | CD | lg_dashboard_v2_block.sql |
| By Partner | Return by partner or null | Everything else (CC - CD) | CE | lg_dashboard_v2_block.sql |
| Return QC and GRN done (H02) | Sale return GRN done of boxes received | Receipts with a matched return GRN | CF | lg_dashboard_v2_block.sql |
| Return TAT D / D+1 / D+2 / D+3+ (%) | GRN done of boxes received | Days from receipt to GRN; each bucket / sum | CG / CH / CI / CJ | lg_dashboard_v2_block.sql |
| Return GRN done by D+1 (%) | | (D + D+1) / all buckets | CG+CH | lg_dashboard_v2_block.sql |
| Returns passed QC | OK quantity of boxes received | Matched GRN line with `OKQUANTITY > 0` | CK | lg_dashboard_v2_block.sql |
| Returns failed QC | Reject quantity of boxes received | Matched GRN line with `REJECTQUANTITY > 0` | CL | lg_dashboard_v2_block.sql |
| Return pending for QC | GRN still pending of boxes received | Receipts with no GRN yet (as of the run) | CM | lg_dashboard_v2_block.sql |
| Returns QC-tested within 3 days (%) | GRN till D+3 of boxes received | Receipts with GRN within 3 days / boxes received | CN / CC | lg_dashboard_v2_block.sql |
| QC pass rate on returns (%) | OK quantity of boxes received % | Passed QC / boxes received (over received, as specified) | CK / CC | lg_dashboard_v2_block.sql |

Identity checks:
- received = By RA + By Partner
- received = GRN done + pending
- the TAT buckets add up to GRN done

## 5. Stock transfer to other warehouses

| KPI | How it is computed | Source tables | Log col | Query |
|---|---|---|---|---|
| Boxes sent to other warehouses | Distinct serials on transfer dispatch (STN) lines by ship date; zone = source warehouse | PYROPS_SALE_DETAIL__TRANSFER (both) | BL | lg_daily_log_all.sql |
| Boxes received from other warehouses | Of the boxes sent that day, those with a transfer receipt GRN on/after the ship date and before the box's next dispatch (cohort on ship date) | PYROPS_INBOUND_DATA__TRANSFER_RECEIPT (both) | CO | lg_dashboard_v2_block.sql |
| Transfer TAT D or D+1 / D+2 / D+3+ (%) | Days from ship to receipt; each bucket / sum | same | CP / CQ / CR | lg_dashboard_v2_block.sql |
| Received by D+2 (%) | (D/D+1 + D+2) / all buckets | same | CP+CQ | lg_dashboard_v2_block.sql |
| Boxes in transit | Left blank on purpose: receipts were missing for most of the period, so sent boxes never close | n/a | BQ | n/a |

## 6. Damage and RMA

| KPI | Dashboard logic | How it is computed | Log col | Query |
|---|---|---|---|---|
| Damage reports received (H14) | Sale return GRN lines marked reject quantity | Return GRN lines with `REJECTQUANTITY > 0`, dated by GRN date | CS | lg_dashboard_v2_block.sql |
| By RA | Return by RA | The return receipt behind that GRN was by RA (rule as in section 4) | CT | lg_dashboard_v2_block.sql |
| By Partner from Custody / Retrieval pending from Custody | Uses ACS | ACS `RETURNED_FROM_STATE` = CUSTODIED, or RETRIEVAL_PENDING whose previous status (T_DEVICE_AUDIT) was CUSTODIED | CU | lg_dashboard_v2_block.sql |
| By Partner from IDLE / Retrieval pending from IDLE | Uses ACS | Same, with IDLE | CV | lg_dashboard_v2_block.sql |
| By Partner from Retrieval pending (customer location) | Uses ACS | ACS state DEPLOYED / CUSTOMER_RECOVERY_PENDING, or RETRIEVAL_PENDING whose previous status was one of those. Damage not matching any origin ("other") is in H14 only | CW | lg_dashboard_v2_block.sql |
| RMA Done TAT (%) | Purchase return entry of damage | Damaged serials with a later RTV (purchase return) line / damage reports | CX / CS | lg_dashboard_v2_block.sql |
| RMA D+7 / D+15 / D+30 / D+45+ (%) | | Days from damage GRN to RTV. The buckets are 0-7 / 8-15 / 16-30 / over 30 days, each / damage reports | CY / CZ / DA / DB | lg_dashboard_v2_block.sql |
| RMA DONE | Purchase return entry on the date | Distinct serials on RTV lines that day | DC | lg_dashboard_v2_block.sql |
| Received From RMA TAT (%) | Inward of RMA done | RTV serials that come back through supplier inward after the RTV / RMA done | DD / DC | lg_dashboard_v2_block.sql |
| Received from RMA D+15 / D+30 / D+45+ (%) | | Buckets are 0-15 / 16-30 / over 30 days, each / RMA done | DE / DF / DG | lg_dashboard_v2_block.sql |

RTV source: PYROPS_SALE_DETAIL__PURCHASE_RETURN (both copies). The last Netbox RTV is 12 Jun 2026, so the RMA rows show 0 for now.

---

## Known caveats
- **The ACS RETURN_EVENT merge raises return-received counts** well above what the Pyrops gate shows on its own.
- **Return-GRN feed gap from 16 Oct to 5 Nov.** Mumbai has no return GRN rows after 15 Oct, and Delhi has only 23 Oct, so cohort pending for receipts in that window is inflated.
- **A return GRN with no matching receipt is not counted** in the cohort KPIs.
- **Successful attempts** is the warehouse-return confirmation date, not the pickup visit.
- **Reverse boxes booked** includes system bulk waves (e.g. 10–14 Sep, 13 Nov).

## Files
- `lg_daily_log_all.sql`: Log columns A:BV (main query)
- `lg_dashboard_v2_block.sql`: Log columns BW:DG (cohort block: fresh GRN cohort, returns, transfers, damage, RMA)
- `LG_DAILY_LOG_COLUMN_LOGIC.md`: column-by-column logic of the Log. Its letters predate the 16 Nov insert, so shift +6 from old column H onwards.
- `COLUMN_STATUS.md`: per-column status, feed ends, refresh notes and decisions
