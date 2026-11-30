# Zones and areas

Three different geographic mappings are in use. Always say which one an answer uses.

| Mapping | Values | Rule | Used by |
|---|---|---|---|
| **Warehouse zone** | Delhi / Mumbai / Bharat | `001-SAKET`, `WIOM-HQ-GGN` → Delhi; `002-MUMBAI` → Mumbai; any other warehouse → Bharat | LG: supplier/fresh GRN, transfers (source WH), RMA done |
| **CSP-city zone** | Delhi / Mumbai / Bharat | `PUBLIC.SUPPLY_MODEL.CITY`: Delhi → Delhi, Mumbai → Mumbai, else or NULL → Bharat | LG: orders, dispatch (ordering CSP), CSP acceptance, retrieval. Returns and damage use the box's **last CSP in `T_DEVICE_AUDIT` before the event** |
| **Area** (2 values) | Delhi / Bharat | `HIERARCHY_BASE.MIS_CITY` (`DEDUP_FLAG = 1`) of the device's latest LCO: Delhi or NULL → Delhi, else Bharat. Fresh GRN devices: `001-SAKET` → Delhi, else Bharat | Device Funnel, Movement (`area` column) |

Sources: `LG_Dashboard_DB_KPIs.md`, `COLUMN_STATUS.md`, `area_map` in `base_device_snapshot.sql`, `hb_area` in `movement_base.sql`.

Notes
- The Area mapping has no Mumbai and maps unknown cities to Delhi; the LG zone maps unknown to Bharat. Numbers by "Delhi" are therefore not comparable across dashboards.
- In the LG main query, the city CASE is repeated in `csp_zone` and `partner_zone`; change both together (lg_daily_log_all.sql header).
- Area for fresh GRN devices does not map `WIOM-HQ-GGN` (see known-issues).
