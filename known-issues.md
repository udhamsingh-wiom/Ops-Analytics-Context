# Known issues and inconsistencies

Found while organising the sources (2026-11-30). Each needs an owner decision. Mention the relevant one when it affects an answer; the KPI catalogs say which ones to always state.

| # | Issue | Evidence | Impact |
|---|---|---|---|
| 1 | Funnel and Movement base SQL do not fully apply F5 | `fd` in `base_device_snapshot.sql` / `01` and `grn_rows` in `movement_base.sql` read only `PUBLIC.PYROPS_INBOUND_DATA__INWARD` with `DESCRIPTION2`/`NO2`, and map only `001-SAKET` → Delhi. F5 and the LG / 02 SQL read both copies and map `WIOM-HQ-GGN` → Delhi | Fresh-GRN devices only in the new copy are missed; Gurgaon fresh stock gets area Bharat. Size not measured. The `#22 fresh_grn` KPI in `01` uses a separate `grn_first` CTE that does read both copies |
| 2 | Three different zone/area mappings | [definitions/zones.md](definitions/zones.md) | "Delhi" numbers differ across dashboards |
| 3 | Open dbt decisions 1–4 not answered in the sources, though the semantic layer already implements choices for all four (observed 2026-11-30) | [projects/dbt-inventory-request.md](projects/dbt-inventory-request.md) | Funnel/order metrics in analytics-mcp now use the new rules; movement metrics still old. Confirm the decisions with Saumya |
| 4 | Finance universe frozen | No invoices after 2026-04-10 | New purchases missing from all funnel / movement totals |
| 5 | Churn ageing anchor not confirmed | KPI_DICTIONARY caveat 3: reconstructed from `agg_raw`, measured from churn_date | Confirm against the production script |
| 6 | Possible double count per account with several NASIDs | KPI_DICTIONARY caveat 6 | Active / churn counts slightly inflated (kept to match sheet) |
| 7 | Two H14 damage definitions | LG main log col (DEVICE_SWAP proxy, 429) vs dashboard v2 (return GRN rejects, 515) | Always use v2 (`L30`) |
| 8 | `lg_daily_log_all.sql` / `lg_dashboard_v2_block.sql` have `end_date` hard-coded to 2026-11-17 | 04a / 04b use yesterday IST | Do not use the 18 Nov files for answers; set `end_date` in the sent text if you need the day × zone log |
| 9 | Customer–Active varies between runs | 88,111 (thread) vs 88,114 (dictionary) vs 88,061 (movement closing, state at 20 Nov start) | Live data / different as-of instants, not logic |
| 10 | Local skill `wiom-device-analytics` uses the old usable filter and INVENTORY_MODEL active rule | Its SKILL.md rules 2 and 4 | Conflicts with F2 / F3; prefer this repo |
| 11 | `T_INVENTORY_REQUEST` read from two schemas | `PUBLIC` (02, LG) and `POSTGRES_RDS_INVENTORY_INVENTORY` (LG main query) | Not checked whether they are identical |
| 12 | LG main query body not reviewed line by line | ~1,400 lines of CTEs in `lg_daily_log_all.sql`; logic documented in LG_DAILY_LOG_COLUMN_LOGIC.md / COLUMN_STATUS.md | Column logic relies on those docs |
| 13 | `outbound_3pl_from_tracker.py` and `queries/pyrops_warehouse.sql`, `csp_3pl.sql`, `stock_qc_loss.sql`, `h10_custody_alt.sql` are referenced but not in the sources | COLUMN_STATUS.md, LG_DAILY_LOG_COLUMN_LOGIC.md | Log DH:DN cannot be reproduced from this repo |
| 14 | Location fallback for WRITTEN_OFF / LOST uses the current row's `SOURCE` when evaluating the earlier row | `tt` in `base_device_snapshot.sql` (`t.source`), `wo_prev` in `movement_base.sql` (`h.source`) | Possibly intended to be `pv.source`; confirm before porting to dbt. Docs describe the SQL as written |
| 15 | Funnel ageing and fresh GRN are not point-in-time | In `01`, `snapshot_date` (line 230) is today, not `as_of_date`; ageing anchors and `first_dispatched_date` come from the current `DBT_INVENTORY_REQUEST.INVENTORY_MODEL`; `grn_first` has no as-of filter | `#19`–`#22` with a past as-of are measured against today's data. Found 2026-11-30 |
| 16 | `02` default window starts on a fixed date | `params.start_date = DATE '2026-11-01'` | Run as-is in a later month, it silently covers several months. The runbook always sets both dates. Found 2026-11-30 |
| 17 | No zone / area split in funnel, movement or order outputs | KPI layers of `01`, `02`, `03` group by device group only (or nothing); `area` exists inside 01 / 03 but is not output | "Delhi" questions on these KPIs cannot be answered from the repo SQL; only LG KPIs have zones. Found 2026-11-30 |
| 18 | SQL `03` not validated end to end | MOVEMENT_KPI_DICTIONARY caveat 6: values came from the grouped `raw` output; the KPI SQL was syntax-checked only | Run the runbook sanity checks on every 03 result |
