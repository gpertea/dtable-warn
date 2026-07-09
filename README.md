# dtable-warn

Opt-in runtime diagnostics and review notes for silent `data.table` scope
collisions, where a bare symbol inside `DT[...]` is both a column name and a
caller-scope variable.

## Files

- `datatable_scope_conflicts.R`: local wrapper for `[.data.table` that warns on
  column/caller name collisions.
- `check_datatable_scoping.R`: lightweight static precheck for risky bare-symbol
  `J(...)` and `.(...)` joins.
- `data_table_scope_conflict_upstream_note.md`: upstream issue/PR note.
- `flagged-potential-data.table-issues.md`: neutralized audit note and example
  review outcomes.
- `patches/data.table-warn-scope-conflicts.patch`: proposed source patch for
  `Rdatatable/data.table`.

## Local Validation

```bash
Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
Rscript ./check_datatable_scoping.R
```

For stricter development runs:

```bash
DATATABLE_WARN_SCOPE_CONFLICTS=caller Rscript -e 'options(warn=2); source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
```

## Upstream Patch Check

```bash
git clone --depth 1 https://github.com/Rdatatable/data.table.git /tmp/data.table-scope-pr
git -C /tmp/data.table-scope-pr apply --check "$(pwd)/patches/data.table-warn-scope-conflicts.patch"
```

For a full manual build and temporary load workflow, see
`docs/testing-patched-data.table.md`.
