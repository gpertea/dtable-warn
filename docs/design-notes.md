# Design Notes

## Goal

Detect silent `data.table` scope collisions during development without changing
default evaluation semantics.

## Diagnostic Option

- `FALSE`: current behavior, default.
- `TRUE` or `"caller"`: warn when symbols in `i` or `by`/`keyby` are both column
  names and variables in the immediate caller scope.
- `"search"`: also check inherited caller scopes and `j`.
- `env=` suppresses the diagnostic because it is the explicit programming
  interface.

## Implementation

- Collect symbols with `all.vars(expr, functions = FALSE)`.
- Intersect them with `names(x)`.
- Warn if any intersecting symbol also exists in the selected caller scope.
- Include argument name and expression text in the warning.

## Test Cases

- `DT[a == a]` warns when caller has `a`.
- `DT[a %in% a]` warns when caller has `a`.
- `DT[J(a)]` warns when caller has `a`.
- `DT_mixed[price == fare_code]` warns when caller has `fare_code`.
- `countries[countries[["country_id"]] == country_id, country_name][1]` warns
  when caller has `country_id`.
- `DT[, .(a)]` warns only in strict `"search"` mode.
- `DT[a > threshold]` does not warn when `threshold` is not a column.
- `env=` examples continue to work without warning.

## Static Scan

The static scanner is a heuristic precheck. Runtime introspection is still
needed because table columns often come from loaded data.
