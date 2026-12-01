# Optimized KPI queries (specs)

A spec is a faster query for some KPIs of a KPI SQL file, **proven to return the same rows and values** as that file. The company-context MCP server's `get_kpi_query` returns a spec's query automatically when one covers all the requested KPIs; otherwise it returns the cut-down full-file query. `list_kpis` shows `spec_uri` for every KPI that has one.

| Spec | KPIs | Source file | Month run time (spec / full file) |
|---|---|---|---|
| [03-customer-moves.md](03-customer-moves.md) | `#42`, `#42a`, `#42b`, `M10`, `M11`, `M12`, `M13`, `M16` | SQL 03 | 19–25 s / 95–128 s |
| [03-balances.md](03-balances.md) | `M1`–`M6`, `M18` | SQL 03 | 21–25 s / 95–128 s |

## What a spec contains
- What it serves, why it is faster, and the **logic in plain words** (the same rules as the source file).
- The **tables and columns** it reads.
- A `json` block that the server reads:

  | Field | Meaning |
  |---|---|
  | `source_file` | The KPI file it replaces |
  | `source_sha256` | Hash of that file's text when the spec was validated |
  | `kpis` | The KPI ids it serves |
  | `validated` | One entry per window compared with the full file: rows and numbers compared, mismatches, run times, reference query ids |

- A `sql` block: the query. It uses the same `params` CTE aliases as the source file, so `get_kpi_query` sets the dates the same way, and it emits the same `kpi_id` / `kpi_name` rows.

## Rules that keep results consistent
1. **Exact match or nothing.** A spec is served only if every validation window has 0 mismatches. One differing number blocks it.
2. **Stale guard.** If the source file changes, its hash no longer matches `source_sha256`, and the server stops using the spec and falls back to the full-file query until the spec is validated again.
3. **Same output.** A spec emits exactly the source file's rows for its KPIs, so the catalogs, sanity checks and answer template apply unchanged.

## How to validate (or re-validate) a spec
1. Run the source file for the spec's KPIs (`get_kpi_query` without a spec, or the file) and the spec query (`uv run kpi-spec sql <spec.md> --start … --end …` in the context-mcp repo) for at least two full months, at about the same time. The full file usually exceeds the Metabase tool's 60 s limit: read its result with `RESULT_SCAN` from `INFORMATION_SCHEMA.QUERY_HISTORY_BY_USER` (see [../../sql/runbook.md](../../sql/runbook.md) "Running large files").
2. Save both outputs as `{"rows": [[kpi_id, kpi_name, total, ont, router], …]}` and compare them: `uv run kpi-spec compare --reference full.json --result spec.json`. It must report 0 mismatches and 0 missing rows.
3. Record each window in `validated` and set `source_sha256` to `uv run kpi-spec hash <source file>`. `uv run kpi-spec check <spec.md> --source <source file>` must print `OK`.

Reference rows for the current specs: [references/](references/).
