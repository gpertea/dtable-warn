# Potential data.table Scope-Collision Audit

Date: 2026-06-11

Scope: direct `*.R` and `*.Rmd` files in the original working directory.

## Method

- Parsed R code and executable Rmd chunks.
- Tracked local assignments, function parameters, loop variables, and inferred
  data.table-like objects.
- Inferred columns from `data.table()`, `copy()`, simple `[` projections, and
  `fread()` where the input path/header could be resolved.
- Checked `i`, `by`, and `keyby` expressions for symbols that are both caller
  names and known data.table columns.
- Manually reviewed each remaining candidate. Static analysis is intentionally
  conservative and cannot replace `DATATABLE_WARN_SCOPE_CONFLICTS=caller`.

## Summary

One active data.table scope-collision bug was found after manual follow-up:
a lookup table used `table[table[["country_id"]] == country_id, country_name][1]`.
Inside `table[...]`, the bare RHS `country_id` can resolve as the table column
instead of the caller scalar, so the comparison becomes column-to-column and
returns the first lookup row.

The safe fix is to rename the caller value by role:
`table[country_id == lookup_country_id, country_name][1]`.

The runtime diagnostic examples intentionally produce warnings for regression
tests. The remaining workflow hits were manually reviewed and appeared to be
normal column references, grouping columns, or false positives from conservative
static tracking.

## Reviewed Candidate Patterns

| Pattern | Disposition |
|---|---|
| `lookup[lookup[["country_id"]] == country_id, country_name][1]` | Confirmed bug. The bare RHS can resolve to the lookup column. Fixed by renaming the caller scalar to `lookup_country_id`. |
| `orders[, .SD[1], by = order_id]` | Intentional grouping by column when no caller scalar named `order_id` is present. |
| `flights[route == "sfo-lax" & day == "mon"]` | Intentional column filter with literal values. |
| `prices[price <= max_price & !is.na(item_id)]` | Safe mixed expression when `max_price` is a caller scalar and not a column. |
| `out[!duplicated(order_id), ..out_cols]` | Safe when `order_id` is a column and `out_cols` uses explicit `..` caller lookup. |
| `DT[a == a]`, `DT_mixed[price == fare_code]` | Intentional regression tests; expected positives. |

## Residual Risk

- Static analysis can miss dynamically built expressions, tables returned
  from helper functions with runtime-dependent columns, and paths that cannot be
  resolved without executing larger workflow steps.
- Continue running important scripts with:

```bash
DATATABLE_WARN_SCOPE_CONFLICTS=caller Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
```

- For code review, treat any new expression like `DT[col == var]`, `DT[J(var)]`,
  or `DT[, ..., by = var]` as needing runtime-aware inspection when `var` could
  also be a column in `DT`.
