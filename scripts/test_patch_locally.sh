#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SRC_DIR=${DT_SCOPE_SRC:-/tmp/data.table-scope-src}
LIB_DIR=${DT_SCOPE_LIB:-/tmp/dtlib-scope}
PATCH_FILE="$ROOT_DIR/patches/data.table-warn-scope-conflicts.patch"
RUN_FULL_CHECK=${RUN_FULL_CHECK:-0}

echo "repo: $ROOT_DIR"
echo "source checkout: $SRC_DIR"
echo "temporary library: $LIB_DIR"

rm -rf "$SRC_DIR" "$LIB_DIR"
mkdir -p "$LIB_DIR"

git clone --depth 1 https://github.com/Rdatatable/data.table.git "$SRC_DIR"

git -C "$SRC_DIR" apply --check "$PATCH_FILE"
git -C "$SRC_DIR" apply "$PATCH_FILE"

R CMD INSTALL -l "$LIB_DIR" "$SRC_DIR"

R_LIBS_USER="$LIB_DIR" Rscript -e 'library(data.table); cat("path:", find.package("data.table"), "\n"); stopifnot(exists(".check_scope_conflicts", envir=asNamespace("data.table"), inherits=FALSE))'

R_LIBS_USER="$LIB_DIR" Rscript -e 'source("datatable_scope_conflicts.R"); stopifnot(test_datatable_scope_conflict_diagnostics())'
R_LIBS_USER="$LIB_DIR" Rscript examples/scope_collision_examples.R

if [ "$RUN_FULL_CHECK" = "1" ]; then
  (
    cd "$SRC_DIR"
    rm -f data.table_*.tar.gz
    R CMD build .
    R CMD check data.table_*.tar.gz
  )
else
  echo "Skipping full R CMD check. Set RUN_FULL_CHECK=1 to enable it."
fi

echo "patched data.table smoke test passed"
