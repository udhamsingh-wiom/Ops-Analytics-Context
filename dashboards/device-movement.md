# Device Movement (Movement Overview V1)

What it answers: for a month, how devices moved between partner, wiom, active customer, churned customer and unusable — opening, received, sent, closing; pickups and deliveries (swap vs non-swap); CSP vs RA pickups; gross churn.

Grain (`raw` CTE): one row per device per record — `OPENING` (state at month start), `MOVEMENT` (each state change in the month, incl. intra-day audit steps), `CLOSING` (state at month end + 1 day).
States: `unusable` per [usable-unusable](../definitions/usable-unusable.md); `active` / `inactive` per [customer-active-churn](../definitions/customer-active-churn.md); `partner` / `wiom` per [device-location](../definitions/device-location.md); `new` / `removed` = the device enters or leaves the [universe](../definitions/device-universe.md) during the month.
Original sheet: `Movement Overview V1` (gid 382224694). Sheet used 25 days and all-bucket unusable.

## SQL (in `sources/slack/2026-11-19/`)
| File | Use |
|---|---|
| `03_movement_kpis.sql` | **Run this** for KPI IDs #41–#43, M1–M19 (`kpi_id, kpi_name, total, ont, router`). Standalone = `movement_base.sql` + KPI layer. |
| `movement_base.sql` | CTE chain ending in `raw`. Prepend to the next file. |
| `movement_kpi_live.sql` | Reproduces the sheet layout `(section, kpi, total, ont, router)`. |

Window: month-to-date IST by default. For a full month set `params` to e.g. `'2026-10-01'::DATE` / `'2026-10-31'::DATE`.

## Movement types
- `movement`: `customer_to_customer` (account changed, both sides active/inactive) · `<prev>_to_<state>` · `partner_to_partner` (LCO changed) · `unusable_to_unusable` (bucket changed) · `<state>_to_removed`.
- `customer_move_type`: `customer_to_other` = pickup, `other_to_customer` = delivery.
- `is_swap`: see glossary "Swap".

## Key derived KPIs
- **CSP Picked** = customer (active/inactive) → partner, excluding swap pickups, **plus** customer_to_customer moves that flip active/inactive.
- **RA Picked** = customer → wiom, excluding swap pickups.
- **Gross churn device excl. swap** = Active opening − Active closing + non-swap receipts into active.

## KPI definitions
All SQL filters and 1–19 Nov values: `sources/slack/2026-11-19/MOVEMENT_KPI_DICTIONARY.md`.

## Headline values (1–19 Nov 2026 — for checking only)
Closing Partner 51,459 · Wiom 93,011 · Active 88,061 · Churned 77,919 · Unusable 67,257 · pickups 3,688 (450 swap) · deliveries 4,322 · CSP picked 1,366 · RA picked 1,929 · gross churn excl. swap 3,613.
Checks: opening + received − sent = closing for every state; Usable 310,450 and Unusable 67,257 tie to the funnel.

## Caveats
- The full KPI SQL was syntax-checked but values came from the grouped `raw` output (MOVEMENT dictionary caveat 6).
- Churned is much larger than on the sheet (77,919 vs ~46k): ~28,300 new-system ops write-offs at customers now count as churned.
- Rows typed into the sheet (row 94, row 150, DELTA_2) are not computable.
- Fresh-GRN branch reads only the legacy Pyrops copy (see known-issues).
