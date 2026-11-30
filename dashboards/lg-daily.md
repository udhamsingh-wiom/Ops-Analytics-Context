# LG Daily Dashboard (logistics)

What it answers: daily logistics flow by zone — supplier receipt and GRN, order → dispatch, CSP acceptance and 3PL delivery, reverse (retrieval) requests and pickups, returns received → QC/GRN, warehouse transfers, damage and RMA, stock.

Grain: one row per IST day × zone (Delhi / Mumbai / Bharat), written to the **LG Daily Log** sheet tab; the Dashboard tab sums it with `SUMIFS(Log column, Date, Zone or *)`. % rows = numerator ÷ denominator for that date, blank when the denominator is 0; "-" = 0.
Rules: [Pyrops](../definitions/pyrops-rules.md) · [zones](../definitions/zones.md) · glossary codes H01–H22.

## SQL
**For answers, run 04a / 04b** (end_date = yesterday IST, KPI window = 1st of that month to end_date). How to run large / slow files: [../CLAUDE.md](../CLAUDE.md) "Running the SQL".

| File | Writes | Use |
|---|---|---|
| `sources/slack/2026-11-19/04a_lg_main_log_kpis.sql` | — | **Answers:** month-to-date KPIs L1, L3, L6–L18, L26–L28 by zone. 118 KB, 110–160 s |
| `sources/slack/2026-11-19/04b_lg_v2_block_kpis.sql` | — | **Answers:** month-to-date KPIs L2, L4, L5, L19–L25, L29–L32 by zone. ~20 s |
| `sources/slack/2026-11-18/lg_daily_log_all.sql` | Log **A:BV** (74 columns) | Reference / sheet refresh only. `end_date` is fixed at 2026-11-17: do not use for current answers; to get the day × zone log, change `end_date` only in the text you send, never in the file |
| `sources/slack/2026-11-18/lg_dashboard_v2_block.sql` | Log **BW:DG** (37 cohort columns) | Same as above; a sheet refresh runs both with the same params |
Not from the database: Log DH:DN (Outbound to CSP, from Google Sheet "Forward Inventory : Dispatch & Rejection Tracker_Delhi WH", built by `outbound_3pl_from_tracker.py` — not in these sources) and Targets.

## Where each KPI is defined
| Need | File (sources/slack/) |
|---|---|
| Dashboard row → logic → source → Log column → query | `2026-11-18/LG_Dashboard_DB_KPIs.md` |
| Every Log column A:BV, what is blank and why | `2026-11-18/LG_DAILY_LOG_COLUMN_LOGIC.md` (column letters predate the 16 Nov insert: shift +6 from old H) |
| Per-column status, last data date, caveats, refresh notes 13–18 Nov, user decisions | `2026-11-18/COLUMN_STATUS.md` |
| KPI IDs L1–L32 with 1–18 Nov values by zone | `2026-11-19/LG_KPI_DICTIONARY.md` |

## Core logic (summary)
- **Order funnel** is a creation-date cohort: orders due = `STATUS ≥ 30` and router + ONU qty > 0 on creation date; H03 = DEVICE_ORDERS `NETBOX_IDS` + Pyrops-only dispatches; within TAT = IR-linked boxes shipped ≤ creation + 1 d; in full = boxes ≥ approved qty.
- **Return receipt** = Pyrops gate entry (+20 min) ∪ ACS `RETURN_EVENT`; same serial within 7 days = one receipt. GRN of a receipt = first return GRN on/after receipt and before next receipt. By RA = Pyrops type 'Return by RA', else RA app pickup in the prior 30 days.
- **Damage (H14 v2)** = return GRN lines with reject qty, by GRN date. Origin from ACS state (RA / Custody / IDLE / customer). The old H14 (one row per DEVICE_SWAP, 429) is **not** the dashboard number (515).
- **Reverse booked (H07)** = runs of RETRIEVAL_PENDING (SOURCE 2); includes bulk system waves (10, 11, 14 Sep; 13 Nov reset). **Successful (H09)** = RETRIEVAL_PENDING → RETURNED, dated by warehouse confirmation.

## Not derivable (always blank)
Pickup attempts (H17, H08), scheduling, pickup dates, customer-address requests/attempts, damage validation, 3PL transit damage/loss, Remarks, "within q". Snowflake has no such records. Masked on purpose: boxes unscanned beyond t, transfer received (old A:BV version), boxes in transit.

## Headline values (1–18 Nov 2026, All zones — for checking only)
Orders due 372 · H03 3,640 · within TAT 3,460 (95.1%) · fulfilment 100% · dispatched by D+1 95.4% · accepted by CSP 3,495 · reverse booked 2,912 · successful 484 · open retrieval 4,603 (3,056 > 5 days) on 18 Nov · return receipts 2,738 (RA 1,569 / Partner 1,169) · return GRN 1,686 · return GRN by D+1 9.4% · damage 515 · RMA 0.

## Caveats
See `LG_KPI_DICTIONARY.md` caveats and [../data-sources/tables.md](../data-sources/tables.md) feed ends. Cohort values change on every run for recent dates.
