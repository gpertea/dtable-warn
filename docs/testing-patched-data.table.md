# Testing the Patched data.table Build

This repository does not contain a `data.table` source clone. It only contains
the proposed patch:

```text
patches/data.table-warn-scope-conflicts.patch
```

Keep the upstream source checkout and temporary package library outside this
repository. That keeps this repository small and avoids accidentally committing
the full upstream package tree.

## 1. Check Your Current data.table

From any shell:

```bash
Rscript -e 'cat("version:", as.character(packageVersion("data.table")), "\n"); cat("path:", find.package("data.table"), "\n")'
```

This reports the currently installed package that normal R sessions will load.
The steps below do not overwrite it.

## 2. Clone data.table Source

From this repository:

```bash
cd ~/work/dtable-warn
rm -rf /tmp/data.table-scope-src /tmp/dtlib-scope
git clone --depth 1 https://github.com/Rdatatable/data.table.git /tmp/data.table-scope-src
```

Use `/tmp` or another scratch location. Do not clone into `~/work/dtable-warn`
unless you also keep it untracked.

## 3. Check and Apply the Patch

First check that the patch applies cleanly:

```bash
git -C /tmp/data.table-scope-src apply --check ~/work/dtable-warn/patches/data.table-warn-scope-conflicts.patch
```

Then apply it:

```bash
git -C /tmp/data.table-scope-src apply ~/work/dtable-warn/patches/data.table-warn-scope-conflicts.patch
```

Inspect the patched source if desired:

```bash
git -C /tmp/data.table-scope-src diff -- R/data.table.R R/onLoad.R inst/tests/tests.Rraw man/data.table-options.Rd NEWS.md
```

The key source additions are:

- `.scope_conflict_mode()`
- `.check_scope_conflicts()`
- `datatable.warn.scope.conflicts`
- calls from `[.data.table` for `i`, `j`, `by`, and `keyby`

## 4. Build Into a Temporary Library

Create a temporary library and install the patched package there:

```bash
mkdir -p /tmp/dtlib-scope
R CMD INSTALL -l /tmp/dtlib-scope /tmp/data.table-scope-src
```

This does not replace your normal `data.table` install. It installs a patched
copy under `/tmp/dtlib-scope`.

## 5. Confirm R Loads the Patched Copy

Run a fresh R process with the temporary library first in the library path:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript -e 'library(data.table); cat("path:", find.package("data.table"), "\n"); stopifnot(exists(".check_scope_conflicts", envir=asNamespace("data.table"), inherits=FALSE))'
```

The printed path should start with:

```text
/tmp/dtlib-scope
```

The `stopifnot()` confirms that the patched helper exists.

## 6. Run Manual Warning Examples

Run these examples against the patched package:

```bash
R_LIBS_USER=/tmp/dtlib-scope R --vanilla
```

Inside R:

```r
library(data.table)

options(datatable.warn.scope.conflicts = "caller")

DT <- data.table(a = 1:3, b = 4:6)
a <- 2L

DT[a == a]
DT[a %in% a]

setkey(DT, a)
DT[J(a)]

flights <- data.table(price = 1:3, fare_code = c(2L, 2L, 3L))
fare_code <- 2L
flights[price == fare_code]

countries <- data.table(
  country_id = c("us", "ca"),
  country_name = c("United States", "Canada")
)
country_id <- "ca"
countries[countries[["country_id"]] == country_id, country_name][1]
```

Each risky expression should warn that a symbol is both a column name and a
caller-scope variable.

Now check non-warning cases:

```r
threshold <- 2L
DT[a > threshold]

DT[col == val, env = list(col = as.name("a"), val = a)]
```

These should not warn. The first uses a caller variable that is not a column.
The second uses `env=`, which is data.table's explicit programming interface.

Strict mode also checks `j`:

```r
options(datatable.warn.scope.conflicts = "search")
a <- 2L
DT[, .(a)]
```

This should warn in strict mode.

Turn the diagnostic off:

```r
options(datatable.warn.scope.conflicts = FALSE)
DT[a == a]
```

This should return to normal data.table behavior without the new warning.

Exit R:

```r
q()
```

## 7. Run the Repository Self-Test Against the Patched Build

From `~/work/dtable-warn`:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
```

Because the patched package has native support, the local wrapper should detect
that and avoid replacing `[.data.table`.

You can also run the small neutral example:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript examples/scope_collision_examples.R
```

## 8. Optional: Run data.table's Own Test File

The full upstream test suite may take longer and can require local tools used by
the upstream project. A focused check is usually enough for this patch, but you
can run data.table's test script from the patched source:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript /tmp/data.table-scope-src/inst/tests/tests.Rraw
```

If that is too broad, rely on the examples above plus the repository self-test.

## 9. Restore the Official data.table Package

If you used `R_LIBS_USER=/tmp/dtlib-scope`, restoration is simple:

1. Exit the R session that loaded the patched package.
2. Start R normally, without `R_LIBS_USER=/tmp/dtlib-scope`.

Check the loaded path:

```bash
Rscript -e 'library(data.table); cat("path:", find.package("data.table"), "\n"); cat("version:", as.character(packageVersion("data.table")), "\n")'
```

It should no longer point to `/tmp/dtlib-scope`.

To remove the temporary patched package completely:

```bash
rm -rf /tmp/dtlib-scope /tmp/data.table-scope-src
```

This removes only the scratch clone and temporary library. It does not remove or
modify your official installed `data.table`.

## Notes

- Do not try to switch between official and patched `data.table` inside the same
  R session after `data.table` has already been loaded. Start a fresh R session.
- Prefer `R_LIBS_USER=/tmp/dtlib-scope` for temporary tests because it is local
  to one command or shell session.
- Avoid installing the patched build into your default user library unless you
  intentionally want to replace your normal package.
