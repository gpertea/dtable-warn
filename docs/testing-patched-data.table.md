# r-stats-club: Testing a Local data.table Patch

Audience: intermediate R users who use packages every day but have not often
patched, built, and temporarily tested a package from source.

Session goal: by the end, everyone should understand how to:

- keep their normal R package library unchanged
- clone an upstream R package source tree into scratch space
- apply a patch file
- install the patched package into a temporary library
- start R so it loads the patched package only for that session
- test the behavior by hand
- automate the same checks
- clean up and return to the official installed package
- understand where to submit a patch for `data.table`

## 0. Meeting Setup

Start in this repository:

```bash
cd ~/work/dtable-warn
```

This repository does not contain a `data.table` source clone. It contains the
patch and supporting notes:

```text
patches/data.table-warn-scope-conflicts.patch
```

We keep the upstream source checkout and temporary install outside this
repository so we do not accidentally commit a full package source tree.

For this meeting we will use:

```text
/tmp/data.table-scope-src
/tmp/dtlib-scope
```

The first path is the scratch source checkout. The second path is the temporary
R package library that will hold the patched package.

## 1. What Problem Are We Testing?

`data.table` normally lets bare names inside `DT[...]` mean table columns. That
is useful and concise:

```r
library(data.table)

DT <- data.table(a = 1:3, b = 4:6)
DT[a > 1L]
```

But a silent mistake can happen when the same bare name is also a variable in
the calling scope:

```r
a <- 2L
DT[a == a]
```

Many users read that as "column `a` equals scalar `a`". In `data.table`, both
bare `a` symbols can resolve as the column, so the expression is effectively
"column `a` equals itself". That returns all rows.

The patch adds an opt-in warning:

```r
options(datatable.warn.scope.conflicts = "caller")
```

It should warn when symbols in `i`, `by`, or `keyby` are both column names and
caller-scope variables. Strict mode also checks `j`:

```r
options(datatable.warn.scope.conflicts = "search")
```

The default remains off:

```r
options(datatable.warn.scope.conflicts = FALSE)
```

## 2. Check Your Current Official Package

Before changing anything, print the package that ordinary R sessions load:

```bash
Rscript -e 'cat("version:", as.character(packageVersion("data.table")), "\n"); cat("path:", find.package("data.table"), "\n")'
```

Discussion point: this is your official installed package. We will not overwrite
it.

## 3. Clone Upstream data.table Source

For a manual demo, use a fresh scratch directory:

```bash
rm -rf /tmp/data.table-scope-src /tmp/dtlib-scope
git clone --depth 1 https://github.com/Rdatatable/data.table.git /tmp/data.table-scope-src
```

Open the source tree if you want to see what a package source checkout looks
like:

```bash
find /tmp/data.table-scope-src -maxdepth 2 -type f | head
```

Important files for this patch:

```text
R/data.table.R
R/onLoad.R
inst/tests/tests.Rraw
man/data.table-options.Rd
NEWS.md
```

## 4. Check the Patch Before Applying It

First ask git whether the patch can apply cleanly:

```bash
git -C /tmp/data.table-scope-src apply --check ~/work/dtable-warn/patches/data.table-warn-scope-conflicts.patch
```

No output means success.

If this fails, common reasons are:

- upstream changed nearby lines
- the patch was created against an older source tree
- the patch was already applied

Now apply it:

```bash
git -C /tmp/data.table-scope-src apply ~/work/dtable-warn/patches/data.table-warn-scope-conflicts.patch
```

Inspect what changed:

```bash
git -C /tmp/data.table-scope-src diff -- R/data.table.R R/onLoad.R inst/tests/tests.Rraw man/data.table-options.Rd NEWS.md
```

In the meeting, pause here and identify:

- the new option
- the helper that scans expression symbols
- the call sites in `[.data.table`
- the package tests
- the documentation entry
- the NEWS item

## 5. Build and Install Into a Temporary Library

Create the temporary library:

```bash
mkdir -p /tmp/dtlib-scope
```

Install the patched package there:

```bash
R CMD INSTALL -l /tmp/dtlib-scope /tmp/data.table-scope-src
```

This does not replace your normal `data.table`. It only installs a patched copy
under `/tmp/dtlib-scope`.

## 6. Confirm R Can Load the Patched Copy

Run one command with the temporary library first:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript -e 'library(data.table); cat("path:", find.package("data.table"), "\n"); stopifnot(exists(".check_scope_conflicts", envir=asNamespace("data.table"), inherits=FALSE))'
```

Expected path:

```text
/tmp/dtlib-scope
```

The `stopifnot()` checks that the patched helper exists inside the package
namespace.

## 7. Manual Interactive Testing

Start an R session that uses the temporary library:

```bash
R_LIBS_USER=/tmp/dtlib-scope R --vanilla
```

Inside R:

```r
library(data.table)
find.package("data.table")
exists(".check_scope_conflicts", envir = asNamespace("data.table"), inherits = FALSE)
```

Confirm that the path points to `/tmp/dtlib-scope` and the helper exists.

### 7.1 The Basic Collision

```r
options(datatable.warn.scope.conflicts = "caller")

DT <- data.table(a = 1:3, b = 4:6)
a <- 2L

DT[a == a]
```

Expected result:

- it returns all rows, preserving normal `data.table` behavior
- it warns about `a` being both a column and a caller variable

Try a related case:

```r
DT[a %in% a]
```

Again, expect a warning.

### 7.2 Keyed Join Syntax

```r
setkey(DT, a)
DT[J(a)]
```

Expected result: warning in `i`.

### 7.3 Mixed-Symbol Filter

This example is useful because the column and caller variable do not have to be
the same symbol on both sides of `==`.

```r
flights <- data.table(price = 1:3, fare_code = c(2L, 2L, 3L))
fare_code <- 2L

flights[price == fare_code]
```

Expected result: warning about `fare_code`.

### 7.4 Lookup Table Example

```r
countries <- data.table(
  country_id = c("us", "ca"),
  country_name = c("United States", "Canada")
)

country_id <- "ca"
countries[countries[["country_id"]] == country_id, country_name][1]
```

Expected result:

- it returns `"United States"` because the comparison becomes column-to-column
- it warns about `country_id`

Now fix the caller variable name:

```r
lookup_country_id <- "ca"
countries[country_id == lookup_country_id, country_name][1]
```

Expected result: `"Canada"` and no warning.

### 7.5 Non-Warning Cases

This should not warn because `threshold` is not a column:

```r
threshold <- 2L
DT[a > threshold]
```

This should not warn because `env=` is the explicit programming interface:

```r
DT[col == val, env = list(col = as.name("a"), val = a)]
```

### 7.6 Strict Mode

By default, `"caller"` mode avoids warning on many `j` expressions. Strict mode
also checks `j` and inherited scopes:

```r
options(datatable.warn.scope.conflicts = "search")
a <- 2L
DT[, .(a)]
```

Expected result: warning in `j`.

Turn the diagnostic off:

```r
options(datatable.warn.scope.conflicts = FALSE)
DT[a == a]
```

Expected result: no new warning.

Exit R:

```r
q()
```

## 8. What Did We Learn From Manual Testing?

Manual testing helps us answer questions that automated tests can hide:

- Did R really load our patched package?
- Did the warning text make sense?
- Did normal return values stay unchanged?
- Did safe code avoid warnings?
- Did `env=` still behave as expected?
- Is strict mode too noisy for everyday use?

For a meeting demo, this is the most important section. It builds trust before
we automate.

## 9. Automating the Same Checks

The repository includes a local self-test:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
```

It checks:

- `DT[a == a]`
- `DT[a %in% a]`
- `DT[J(a)]`
- `by = a`
- `flights[price == fare_code]`
- lookup-table collision with `country_id`
- a safe caller variable
- `env=`
- strict `j` mode

Run the small interactive-style example as a script:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript examples/scope_collision_examples.R
```

Run the static precheck:

```bash
Rscript ./check_datatable_scoping.R
```

The static precheck is only a heuristic. Runtime tests are stronger because only
the live table knows its column names.

## 10. Optional: Run data.table's Test File

The upstream contribution guide asks contributors to add tests in:

```text
inst/tests/tests.Rraw
```

The patch already adds focused tests there. To run that file:

```bash
R_LIBS_USER=/tmp/dtlib-scope Rscript /tmp/data.table-scope-src/inst/tests/tests.Rraw
```

For full upstream checks, the contribution guide recommends:

```bash
cd /tmp/data.table-scope-src
R CMD build .
R CMD check data.table_*.tar.gz
```

This can take longer and may require more local system dependencies. For a club
meeting, the focused manual and scripted checks above are usually enough to
teach the workflow.

## 11. Returning to the Official Package

If you used `R_LIBS_USER=/tmp/dtlib-scope`, cleanup is simple.

Exit any R session that loaded the patched package, then start R normally:

```bash
Rscript -e 'library(data.table); cat("path:", find.package("data.table"), "\n"); cat("version:", as.character(packageVersion("data.table")), "\n")'
```

The path should no longer point to `/tmp/dtlib-scope`.

To remove the scratch build:

```bash
rm -rf /tmp/dtlib-scope /tmp/data.table-scope-src
```

That removes only the scratch source checkout and temporary package library. It
does not remove or modify your official installed `data.table`.

Important rule: do not try to switch between official and patched `data.table`
inside the same R session after `data.table` has already loaded. Start a fresh
R session.

## 12. Where Would We Submit This?

Submit a `data.table` patch to the official GitHub repository:

```text
https://github.com/Rdatatable/data.table
```

Not directly to CRAN.

CRAN is the distribution channel for released R packages. Package maintainers
submit releases to CRAN after they review, test, and merge changes. As outside
contributors, we normally submit an issue or pull request on GitHub.

The `data.table` contribution guide says, in summary:

- search existing issues and NEWS first
- use one issue or PR for one purpose
- a self-contained PR can be acceptable without a prior issue, but an issue is
  useful if the idea needs discussion
- new features or bug fixes need tests in `inst/tests/tests.Rraw`
- non-trivial changes need a NEWS entry
- PRs should target the `master` branch
- first-time contributors usually work from a fork
- run `test.data.table()` after installing the branch
- `R CMD check --as-cran` is preferred for a fuller check

There is one important process note: the upstream guide asks contributors not to
use code assistants unless they can evaluate licensing and cite assistance
properly. For a real submission, a human contributor should review, understand,
own, and cite the patch according to the upstream rules.

## 13. Suggested Pull Request Workflow

For a real PR, use your own fork:

```bash
cd /tmp
git clone https://github.com/YOUR_GITHUB_NAME/data.table.git data.table-pr
cd data.table-pr
git remote add upstream https://github.com/Rdatatable/data.table.git
git fetch upstream
git checkout -b warn-scope-conflicts upstream/master
git apply ~/work/dtable-warn/patches/data.table-warn-scope-conflicts.patch
```

Build and test:

```bash
mkdir -p /tmp/dtlib-scope-pr
R CMD INSTALL -l /tmp/dtlib-scope-pr .
R_LIBS_USER=/tmp/dtlib-scope-pr Rscript -e 'library(data.table); test.data.table()'
R CMD build .
R CMD check data.table_*.tar.gz
```

Commit and push:

```bash
git status
git add NEWS.md R/data.table.R R/onLoad.R inst/tests/tests.Rraw man/data.table-options.Rd
git commit -m "Add opt-in scope conflict warnings"
git push -u origin warn-scope-conflicts
```

Then open a pull request from your fork branch to:

```text
Rdatatable/data.table:master
```

The PR description should explain:

- the silent scope-collision problem
- why the option is off by default
- how `"caller"` differs from `"search"`
- why `env=` suppresses the warning
- what manual checks you ran
- what automated checks you ran

## 14. Meeting Wrap-Up

Key takeaways:

- A patch file is just a portable diff.
- `git apply --check` is the safe first step.
- `R CMD INSTALL -l /tmp/some-library` lets you test without touching your
  normal package library.
- `R_LIBS_USER=/tmp/some-library R --vanilla` starts a clean temporary test
  session.
- Manual interactive tests help confirm behavior and warning text.
- Automated tests make the behavior repeatable.
- For `data.table`, submit through GitHub PRs; CRAN releases come later through
  maintainers.
