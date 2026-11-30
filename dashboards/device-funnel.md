# Device Funnel (Summary_v2)

What it answers: how many devices exist, how many are usable, and where usable devices are (warehouse / CSP / active customer / churned customer), split ONT vs Router. Point-in-time snapshot.

Grain: one row per finance-invoice device, as of `as_of` (live = now IST; month column = start of next month, exclusive).
Rules: [universe](../definitions/device-universe.md) · [usable](../definitions/usable-unusable.md) · [active/churn](../definitions/customer-active-churn.md) · [location](../definitions/device-location.md).
Original sheet: Google Sheet `Summary_v2` (gid 260309108). The sheet used older rules (25-day churn); see the definitions for the current ones.

## SQL (in `sources/slack/2026-11-19/`)
| File | Use |
|---|---|
| `01_inventory_model_funnel_kpis.sql` | **Run this** for KPI IDs #1–#22 and N1–N13 (output `kpi_id, kpi_name, ont, router, total`). Standalone. |
| `base_device_snapshot.sql` | Device-level `dev` CTE only. Prepend to the next file. |
| `kpi_summary_v2_live.sql` | Reproduces the sheet layout `(kpi_section, kpi_name, device_group, value)`. |

To run as of a past date, replace `as_of_date` in `params` with e.g. `'2026-10-01'::TIMESTAMP_NTZ`.

## KPI definitions
Full table with SQL filters and 19 Nov values: `sources/slack/2026-11-19/KPI_DICTIONARY.md` (§1 Inventory, §2 Unusable, §3 Usable flags, §4 Usable by location and flag, §5 CSP type and carry fee, §6 churn ageing).
KPI IDs: [../kpi-index.md](../kpi-index.md).

## Headline values (19 Nov 2026 live run — for checking only, re-run for current)
System 377,707 · Finance 372,914 · Usable 310,450 · Unusable 67,257 · Warehouse 92,943 · CSP 51,595 · Customer–Active 88,114 · Customer–Churn 77,798 · earning 75,853 · utilization 28.4% · partner efficiency 45.4% · fresh GRN 204,124.
Validation: with `as_of = '2026-09-01'` and the sheet's 25-day rule the SQL matches the Aug'26 column exactly for System, fwo, sub-buckets, RMA and Usable; location splits differ ≤ 31 devices.

## Caveats (from KPI_DICTIONARY)
- System total frozen at 377,707 until the finance table is refreshed.
- Possible double count for accounts with several NASIDs.
- "Before Apr'25 = 1/0" rows of the sheet are broken (always 0) and not reproduced.
- `Finance` comes from a manual sheet tab; `Device_Added as GRN` is hard-coded; neither is derivable.
- Fresh-GRN branch reads only the legacy Pyrops copy (see known-issues).
