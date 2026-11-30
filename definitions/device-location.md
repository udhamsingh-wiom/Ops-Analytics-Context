# Device location (F4)

Status: **agreed new logic** for Device Funnel and Movement. Open decision 2: replace dbt `current_location` or add `status_location` alongside.
Source: gap analysis §1 F4; `tt` CTE in `base_device_snapshot.sql`; `state_daily` CTE in `movement_base.sql`.

## Input
Latest `T_DEVICE_AUDIT` row per device (by `id`) with `MODIFIED_TIME + 5:30 < as_of`. `T_DEVICE_AUDIT.MODIFIED_TIME` is UTC.

## Status normalisation (status1)
| Raw status | Normalised |
|---|---|
| SALE_TO_PARTNER | WRITTEN_OFF |
| IN_WAREHOUSE | RETURNED |
| INSTALLED | DEPLOYED |
| TO_BE_PICKED_UP | CUSTOMER_RECOVERY_PENDING |
| IN_TRANSIT | PENDING_CSP_RECEIPT |

## Location rule (first match wins)
1. `LCO_ACCOUNT_ID IS NULL AND SOURCE <> 2` → **wiom**
2. RETURNED, PENDING_CSP_RECEIPT → **wiom**
3. CUSTODIED, IDLE, RETRIEVAL_PENDING → **partner**
4. CUSTOMER_RECOVERY_PENDING, DEPLOYED → **customer**
5. WRITTEN_OFF / LOST → location of the latest earlier row `pv` that is not (WRITTEN_OFF / LOST / SALE_TO_PARTNER with SOURCE = 2). That row is evaluated with its **raw** (un-normalised) status, in this order:
   - `pv.LCO_ACCOUNT_ID IS NULL AND <current row>.SOURCE <> 2` → wiom (note: uses the **current** row's SOURCE, not `pv`'s — as written in the SQL)
   - `pv.STATUS` IN (RETURNED, IN_WAREHOUSE, PENDING_CSP_RECEIPT, IN_TRANSIT) → wiom
   - `pv.STATUS` IN (CUSTODIED, IDLE, RETRIEVAL_PENDING) → partner
   - `pv.STATUS` IN (CUSTOMER_RECOVERY_PENDING, TO_BE_PICKED_UP, DEPLOYED, INSTALLED) → customer
   - `pv.USER_ACCOUNT_ID` not null → customer; `pv.LCO_ACCOUNT_ID` not null → partner

   If there is no such earlier row: current `USER_ACCOUNT_ID` not null → customer, else partner.
   Source: `tt` CTE in `base_device_snapshot.sql`, `wo_prev` CTE in `movement_base.sql` (`h.source` = current row). Whether `<current row>.SOURCE` was intended is not confirmed — see [../known-issues.md](../known-issues.md) #14.
6. else `USER_ACCOUNT_ID` not null → **customer**; `LCO_ACCOUNT_ID` not null → **partner**

Finance devices with no audit row → **wiom** (fresh GRN / invoice-only).

## Location groups used in reports
| Group | Rule |
|---|---|
| Warehouse | location `wiom` or blank |
| CSP | `partner` |
| Customer – Active | `customer` and `is_active = 1` |
| Customer – Churn | `customer` and `is_active = 0` |

## Why it matters
`RETRIEVAL_PENDING` devices still carry a user id, so the old dbt rule (customer = lco & user not null) keeps them at customer. That is why dbt showed 481 customer→partner moves (1–18 Nov) vs 1,759 pickups to partner with this rule, and why dbt's warehouse count was ~11k lower (81,902 vs 92,943).

## csp_type (partner devices)
- `migrated_csp`: device LCO is a `PARTNER_ID` in `CSP_GATEWAY_SERVICE_CSP_GATEWAY_SERVICE.CSP_ACCOUNT` with `_FIVETRAN_ACTIVE`.
- `old_csp`: LCO not null and not migrated; also when the device's `csp_id` maps only to inactive CSP accounts.
- NULL = Unspecified.
- `is_carry_fee_active` = `CARRY_FEE_ACTIVE` of the latest audit row.
