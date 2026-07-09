# data.table Scope-Conflict Diagnostic Upstream Note

## Issue Title

Opt-in warning for data.table column names that also exist as caller-scope variables

## Issue Body

I hit a silent data.table scoping failure where a symbol inside `DT[...]` was both
a data.table column name and a caller-scope scalar. The code completed without
error, but a filter expression used the data.table column where a caller scalar
was intended.

Minimal examples:

```r
library(data.table)

DT <- data.table(a = 1:3, b = 4:6)
a <- 2L

DT[a == a]     ## returns all rows; easy to miss if the result is plausible
DT[a %in% a]   ## same collision pattern

setkey(DT, a)
DT[J(a)]       ## uses column `a`, not caller scalar `a`

flights <- data.table(price = 1:3, fare_code = c(2L, 2L, 3L))
fare_code <- 2L
flights[price == fare_code]  ## uses column `fare_code`, not caller scalar `fare_code`

countries <- data.table(country_id = c("us", "ca"), country_name = c("United States", "Canada"))
country_id <- "ca"
countries[countries[["country_id"]] == country_id, country_name][1]
## returns "United States", because the RHS `country_id` resolves to the column
```

In the real failure, numeric values were selected from the intended column, but
labels came from the wrong lookup row because a caller scalar had the same name
as a column in the table being queried. The output looked valid enough to miss
without targeted validation.

I found related discussion in issue #7709 for `dt[a %in% a]`. The existing
`env=` programming interface is the right explicit solution, but it does not
help users detect accidental caller/column name reuse in ordinary interactive or
analysis code. Static code scans cannot catch the mixed-symbol case reliably
because table column names often come only from loaded runtime data.

Request: add an opt-in diagnostic option, default off, for development/debugging:

```r
options(datatable.warn.scope.conflicts = TRUE)
```

Suggested behavior:

- `FALSE`: current behavior, default.
- `TRUE` or `"caller"`: warn when symbols in `i` or `by`/`keyby` are both column
  names and variables in the immediate caller scope.
- `"search"`: also check inherited caller scopes and `j`, for stricter debugging.
- `env=` should suppress this diagnostic, since it is the explicit programming
  interface.

The warning should not change evaluation semantics.

## PR Summary

The attached patch `patches/data.table-warn-scope-conflicts.patch` implements:

- internal `.scope_conflict_mode()`
- internal `.check_scope_conflicts()`
- option registration in `.onLoad`
- checks in `[.data.table` after `names_x <- names(x)` and after expressions are
  captured/substituted
- Rd documentation in `man/data.table-options.Rd`
- tests for `i`, `%in%`, `J()`, mixed-symbol filters, `by`, strict `j`,
  non-column caller variables, and `env=`
- NEWS entry

Local validation:

```bash
git clone --depth 1 https://github.com/Rdatatable/data.table.git /tmp/data.table-scope-pr
git -C /tmp/data.table-scope-pr apply /path/to/patches/data.table-warn-scope-conflicts.patch
R CMD INSTALL -l /tmp/dtlib-scope /tmp/data.table-scope-pr
R_LIBS=/tmp/dtlib-scope Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
```
