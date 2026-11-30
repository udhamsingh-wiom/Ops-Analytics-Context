# LG Daily Log: what is filled, what is blank, and how each column is calculated


> **Update 2026-11-16: the sheet now has 74 columns.** Six QC columns were inserted after G (H: Return failed QC, I: Return pending for QC up to 30 days, J: Return pending for QC over 30 days, K: Fresh GRN passed QC, L: Fresh GRN failed QC, M: Fresh pending for QC; pending columns are end of day), and D / E were renamed to "Return received (H10)" / "Return QC and GRN done (H02)". Every column letter below from H onwards is now 6 letters further right (e.g. H -> N, AL -> AR, BP -> BV). Logic of the new columns: see `COLUMN_STATUS.md`.

Written 2026-11-12 from `queries/lg_daily_log_all.sql` and `queries/COLUMN_STATUS.md`, and from what was actually written to the sheet (rows 2 to 232, 1 Sep to 16 Nov 2026; refreshed 2026-11-17, zones Delhi / Mumbai / Bharat).

How to read it
- Blank in the Log = no value written. A "-" on the Dashboard = zero (the sheet's number format shows 0 as "-").
- "Blank always" = nothing in Snowflake records this. "Blank (masked)" = a value exists but would mislead, so it was left empty. "Blank after / before <date>" = the source feed stops or starts on that date.

Zone rule
- CSP-linked columns: the CSP's city in SUPPLY_MODEL.CITY. Delhi = Delhi, Mumbai = Mumbai, anything else or unknown = Bharat.
- Warehouse-only columns: 001-SAKET and WIOM-HQ-GGN = Delhi, 002-MUMBAI = Mumbai, every other warehouse = Bharat.

Parameters used
- Dispatch TAT 1 day (LG Targets T02, placeholder). Delivery TAT 3 days (T03, placeholder). Retrieval TAT s = 5 days.
- Pyrops tables are read from both copies (legacy `PROD_DB.PUBLIC.PYROPS_*` and new `PROD_DB.PYROPS.PYROPS_*`), Netbox devices only (Normal BAU, ONT / Router), with the Fivetran deleted filter on the new copy.
- Order funnel columns (orders due, dispatched H03, within TAT, in full, D / D+1 / D+2 / D+3+) count each order on the day it was CREATED.

## 1. Blank always (18 columns)

| # | Col | Log column | Why blank |
|---|---|---|---|
| 6 | F | Returns QC-tested within q | QC result is recorded at GRN registration, so GRN to QC lag is 0 and a within-q % would be 100% by construction |
| 15 | O | First pickup attempts, CSP point (H17) | No attempt records in Snowflake |
| 16 | P | First attempts within s | Needs attempt time |
| 17 | Q | Requests breached today | Needs attempt records |
| 18 | R | All pickup attempts, CSP point | No attempt records |
| 20 | T | Failed attempts (H08) | No failed-attempt event (a CSP cancelling is not a failed attempt) |
| 21 | U | Customer-address requests raised, non-RA | No request record with a channel |
| 22 | V | Customer-address attempts, non-RA | Same |
| 23 | W | Customer-address attempts within sc | Same |
| 26 | Z | Damage reports validated within f | No X-side validation event |
| 48 | AV | 3PL return pickups scheduled | Logistic log has no return pickups |
| 49 | AW | Returns reached warehouse: picked up same day (D) | Pickup date is not stored |
| 50 | AX | Returns reached warehouse: D+1 | Same |
| 51 | AY | Returns reached warehouse: D+2 | Same |
| 52 | AZ | Returns reached warehouse: D+3 or later | Same |
| 66 | BN | Boxes damaged in 3PL transit | No transit-damage tag |
| 67 | BO | Boxes lost in 3PL transit | No transit-loss tag |
| 68 | BP | Remarks | Manual column |

## 2. Blank because the value would mislead (6 columns, left empty on purpose)

| # | Col | Log column | Why masked |
|---|---|---|---|
| 31 | AE | Boxes unscanned beyond t | No scan log. The proxy ("no event for 30 days") flags about all stock (about 59,000 boxes) |
| 59 | BG | Boxes received from other warehouse | No Netbox transfer receipts in Pyrops since 3 Aug, and Gurgaon (WIOM-HQ-GGN) transfer receipts exist only for 2 Nov in Pyrops. Zeros would be false |
| 60 | BH | Transfer received: dispatched D or D+1 | Same |
| 61 | BI | Transfer received: D+2 | Same |
| 62 | BJ | Transfer received: D+3 or later | Same |
| 63 | BK | Boxes in transit between warehouses, end of day | Receipts missing, so sent boxes never close (about 10,000 by October). Do not use |

## 3. Blank for part of the period (16 columns)

| # | Col | Log column | Filled | Blank |
|---|---|---|---|---|
| 3 | C | New GRN from supplier (H01) | 1 Sep to 12 Nov (all zero) | none (feed end now 12 Nov) |
| 4 | D | Return GRN (H10) | 1 Sep to 15 Oct, 23 Oct, 6 Nov to 12 Nov | 16 Oct to 5 Nov except days with a non-zero value (feed gap, SQL params sr_gap_start/end; WIOM-HQ-GGN returns start 6 Nov) |
| 5 | E | Returns QC-tested (H02 result) | 1 Sep to 15 Oct, 6 Nov to 12 Nov | 16 Oct to 5 Nov (feed gap) |
| 7 | G | Returns passed QC | 1 Sep to 15 Oct, 6 Nov to 12 Nov | 16 Oct to 5 Nov (feed gap) |
| 27 | AA | Open retrieval requests, end of day | from 16 Sep | 1 to 15 Sep (custody history starts mid-state) |
| 28 | AB | Open requests past s, end of day | from 16 Sep | 1 to 15 Sep |
| 38 | AL | Supplier boxes received at warehouse (physical) | 1 Sep to 12 Nov (all zero) | none (feed end now 12 Nov) |
| 39 | AM | Supplier GRN done: received same day (D) | 1 Sep to 12 Nov (all zero) | none (feed end now 12 Nov) |
| 40 | AN | Supplier GRN done: D+1 | same | none |
| 41 | AO | Supplier GRN done: D+2 | same | none |
| 42 | AP | Supplier GRN done: D+3 or later | same | none |
| 54 | BB | Return GRN done: received same day (D) | 1 Sep to 15 Oct, 6 Nov to 12 Nov | 16 Oct to 5 Nov (feed gap) |
| 55 | BC | Return GRN done: D+1 | same | 16 Oct to 5 Nov (feed gap) |
| 56 | BD | Return GRN done: D+2 | same | 16 Oct to 5 Nov (feed gap) |
| 57 | BE | Return GRN done: D+3 or later | same | 16 Oct to 5 Nov (feed gap) |
| 58 | BF | Boxes sent to other warehouse | 1 Sep to 2 Nov | from 3 Nov (STN feed end 2 Nov) |

The other 28 columns are filled for every day from 1 Sep to 12 Nov.

## 4. How every column is calculated

| # | Col | Log column | In the sheet | Logic and source |
|---|---|---|---|---|
| 1 | A | Date | Filled | Day spine, IST calendar days 1 Sep to 12 Nov (complete days only) |
| 2 | B | Zone | Filled | Delhi, Mumbai, Bharat; all three present every day |
| 3 | C | New GRN from supplier (H01) | Zeros, then blank from 30 Oct | Count of vendor GRN lines on the GRN date, Pyrops INWARD (both copies); zone = receiving warehouse. No Netbox supplier GRN since 30 Jul |
| 4 | D | Return GRN (H10) | Filled to 15 Oct | Distinct serials on Pyrops SALES_RETURN GRN lines (both copies, deduped on GRN number + serial) on the GRN date; zone = CSP city of the CSP the box came from (last T_DEVICE_AUDIT CSP before the GRN). Almost all Mumbai, because Delhi returns land at Gurgaon, which Pyrops does not record |
| 5 | E | Returns QC-tested (H02 result) | Filled to 15 Oct | Return GRN lines with a recorded OK / REJECT / HOLD quantity, on the GRN date. Equals H10 on every day and zone |
| 6 | F | Returns QC-tested within q | Blank always | See section 1 |
| 7 | G | Returns passed QC | Filled to 15 Oct | Return GRN lines with OKQUANTITY > 0 |
| 8 | H | Orders due for dispatch | Filled | Funnel. Approved orders (T_INVENTORY_REQUEST status 30 or above, quantity above 0) counted on the order creation date (IST); zone = CSP city of the ordering CSP |
| 9 | I | Dispatched (H03) | Filled | Funnel. Boxes of the orders created that day that have been dispatched (DEVICE_ORDERS serial lists, all warehouses including Gurgaon), plus Pyrops-only dispatches (Sales Pilot and system orders with no order record) on their Pyrops order date; zone = CSP city |
| 10 | J | Dispatched within dispatch TAT | Filled | Of the same boxes, those shipped on or before creation date + 1 day. Boxes with no order record are not counted |
| 11 | K | Accepted by CSP (H04) | Filled | Device-level T_DEVICE_AUDIT moves PENDING_CSP_RECEIPT to CUSTODIED, on the event date; zone = CSP city |
| 12 | L | Accepted within delivery TAT | Filled | Order-level boxes where the CSP confirmation (inventory-request audit status 100) minus DISPATCHED_AT is 3 days or less; dated by confirmation |
| 13 | M | Rejected on delivery | Filled (proxy) | T_DEVICE_AUDIT PENDING_CSP_RECEIPT to RETURNED. Cannot separate a CSP rejection from a courier return |
| 14 | N | Retrieval requests raised, CSP point (H07, incl. damage) | Filled | Runs of T_DEVICE_AUDIT status RETRIEVAL_PENDING that begin that day. September is inflated by bulk system waves on 10, 11 and 14 Sep (about 17,700 boxes) |
| 15 | O | First pickup attempts (H17) | Blank always | See section 1 |
| 16 | P | First attempts within s | Blank always | See section 1 |
| 17 | Q | Requests breached today | Blank always | See section 1 |
| 18 | R | All pickup attempts | Blank always | See section 1 |
| 19 | S | Successful pickups (H09) | Filled (proxy) | Date of the RETRIEVAL_PENDING to RETURNED confirmation (warehouse return), not the pickup visit |
| 20 | T | Failed attempts (H08) | Blank always | See section 1 |
| 21 | U | Customer-address requests raised, non-RA | Blank always | See section 1 |
| 22 | V | Customer-address attempts, non-RA | Blank always | See section 1 |
| 23 | W | Customer-address attempts within sc | Blank always | See section 1 |
| 24 | X | Customer-address collections (H22), non-RA | Filled (proxy) | RETURN_EVENT (3PL) from CUSTOMER_RECOVERY_PENDING or DEPLOYED, minus RA pickups; dated by the warehouse return, not the collection scan |
| 25 | Y | Damage reports received (H14) | Filled (proxy) | One row per DEVICE_SWAP; no symptom or warranty flag |
| 26 | Z | Damage reports validated within f | Blank always | See section 1 |
| 27 | AA | Open retrieval requests, end of day | Filled from 16 Sep | Rebuilt from T_DEVICE_AUDIT status history: boxes in RETRIEVAL_PENDING at the end of the day |
| 28 | AB | Open requests past s, end of day | Filled from 16 Sep | Of those, requests older than 5 days with no handover (age-based, not "no attempt") |
| 29 | AC | Ready stock, end of day (S02) | Filled | Boxes whose latest event is a Pyrops putaway with result "Ok", reconstructed from event history. Bharat is always 0 |
| 30 | AD | Untested stock, end of day (S01) | Filled | Boxes received (GRN, return GRN or gate entry) with no putaway result yet. About 10,000 of it sits in Bharat (system RETURNED, no Pyrops warehouse) |
| 31 | AE | Boxes unscanned beyond t | Blank (masked) | See section 2 |
| 32 | AF | Lost on Netbox Supply (H12) | Filled (mostly 0) | T_DEVICE_AUDIT LOST moves from a warehouse state. 6 boxes on 29 to 30 Sep, 0 since. The sheet's trigger (no scan for 30 days) is not recorded |
| 33 | AG | Orders dispatched in full | Filled | Funnel. Of the orders created that day, those dispatched in full as of the run (boxes at least the approved quantity). Never above orders due |
| 34 | AH | Orders dispatched: ordered same day (D) | Filled | Funnel. Of those, last box shipped the same calendar day |
| 35 | AI | Orders dispatched: D+1 | Filled | Last box shipped 1 day after creation |
| 36 | AJ | Orders dispatched: D+2 | Filled | Last box shipped 2 days after creation |
| 37 | AK | Orders dispatched: D+3 or later | Filled | Last box shipped 3 or more days after creation |
| 38 | AL | Supplier boxes received at warehouse (physical, before GRN) | Zeros, then blank from 30 Oct | Gate-pass quantity (proxy), Pyrops gate pass report |
| 39 | AM | Supplier GRN done: received same day (D) | Zeros, then blank from 30 Oct | GRN date minus first gate pass for the invoice and item |
| 40 | AN | Supplier GRN done: D+1 | Zeros, then blank from 30 Oct | Same |
| 41 | AO | Supplier GRN done: D+2 | Zeros, then blank from 30 Oct | Same |
| 42 | AP | Supplier GRN done: D+3 or later | Zeros, then blank from 30 Oct | Same |
| 43 | AQ | 3PL delivered to CSP: dispatched same day (D) | Filled | Boxes by CSP confirmation date; bucket = days from DISPATCHED_AT. Confirmation in the partner app, not the carrier's delivery time |
| 44 | AR | 3PL delivered: D+1 | Filled | Same |
| 45 | AS | 3PL delivered: D+2 | Filled | Same |
| 46 | AT | 3PL delivered: D+3 to D+5 | Filled | Same |
| 47 | AU | 3PL delivered: after D+5 | Filled | Same |
| 48 | AV | 3PL return pickups scheduled | Blank always | See section 1 |
| 49 | AW | Returns reached warehouse: D | Blank always | See section 1 |
| 50 | AX | Returns reached warehouse: D+1 | Blank always | See section 1 |
| 51 | AY | Returns reached warehouse: D+2 | Blank always | See section 1 |
| 52 | AZ | Returns reached warehouse: D+3 or later | Blank always | See section 1 |
| 53 | BA | Return boxes received at warehouse (physical, before GRN) | Filled | Pyrops return gate-entry report (+20 minutes), all return types; zone = last audit CSP |
| 54 | BB | Return GRN done: received same day (D) | Filled to 15 Oct | Return GRN date minus the box's latest gate entry; unmatched boxes are not bucketed |
| 55 | BC | Return GRN done: D+1 | Filled to 15 Oct | Same |
| 56 | BD | Return GRN done: D+2 | Filled to 15 Oct | Same |
| 57 | BE | Return GRN done: D+3 or later | Filled to 15 Oct | Same. 2,404 of 2,541 return GRN boxes in Sep to 15 Oct are D+3 or later |
| 58 | BF | Boxes sent to other warehouse | Filled to 2 Nov | Pyrops transfer dispatch lines by ship date; zone = source warehouse |
| 59 | BG | Boxes received from other warehouse | Blank (masked) | See section 2 |
| 60 | BH | Transfer received: dispatched D or D+1 | Blank (masked) | See section 2 |
| 61 | BI | Transfer received: D+2 | Blank (masked) | See section 2 |
| 62 | BJ | Transfer received: D+3 or later | Blank (masked) | See section 2 |
| 63 | BK | Boxes in transit between warehouses, end of day | Blank (masked) | See section 2 |
| 64 | BL | Boxes damaged at warehouse | Filled (mostly 0) | Receipt lines with REJECTQUANTITY above 0 (damaged on receipt, not damage in storage). 2 boxes on 5 Oct |
| 65 | BM | Boxes lost at warehouse | Filled (all 0) | T_DEVICE_AUDIT LOST from a warehouse state; last such move 30 Jul |
| 66 | BN | Boxes damaged in 3PL transit | Blank always | See section 1 |
| 67 | BO | Boxes lost in 3PL transit | Blank always | See section 1 |
| 68 | BP | Remarks | Blank always | Manual column |

Source files: `queries/lg_daily_log_all.sql` (merged query), `queries/pyrops_warehouse.sql`, `queries/csp_3pl.sql`, `queries/stock_qc_loss.sql`. Detailed caveats per column: `queries/COLUMN_STATUS.md`.

## Cohort block v2 (BW:DG), added 2026-11-17
Written by `queries/lg_dashboard_v2_block.sql`, drives the LG Daily Dashboard rows that the "logics" column defines as cohorts of boxes received (gate-entry date). Column list and decisions: `queries/COLUMN_STATUS.md`, section "2026-11-17 cohort block v2".
