suppressPackageStartupMessages({
  library(data.table)
})

repo_root <- system2("git", c("rev-parse", "--show-toplevel"), stdout = TRUE)
if (length(repo_root) != 1L || !nzchar(repo_root)) {
  stop("Cannot find git repository root.")
}

code_dir <- file.path(repo_root, "code")
if (!dir.exists(code_dir)) code_dir <- repo_root

files <- list.files(code_dir, pattern = "\\.(R|Rmd)$", recursive = TRUE, full.names = TRUE)
files <- files[!grepl("\\.nb\\.html$", files)]
files <- files[basename(files) != "datatable_scope_conflicts.R"]
files <- files[startsWith(normalizePath(files, mustWork = FALSE), normalizePath(code_dir))]

## static scanning is heuristic because column names often exist only at runtime.
bare_symbol <- "[A-Za-z.][A-Za-z0-9._]*"
safe_prefix <- "^(lookup|target|query|current|this|value)_"

patterns <- data.table(
  check = c("bare_J_join", "bare_dot_i_join"),
  pattern = c(
    sprintf("\\bJ\\s*\\(\\s*(%s)\\s*[,)]", bare_symbol),
    sprintf("\\[\\s*!?\\s*\\.\\s*\\(\\s*(%s)\\s*[,)]", bare_symbol)
  )
)

hits <- rbindlist(lapply(files, function(path) {
  lines <- readLines(path, warn = FALSE)
  rbindlist(lapply(seq_len(nrow(patterns)), function(i) {
    matches <- regexec(patterns$pattern[i], lines, perl = TRUE)
    parts <- regmatches(lines, matches)
    idx <- which(lengths(parts) > 1L)
    if (length(idx) == 0L) return(NULL)
    symbols <- vapply(parts[idx], `[`, character(1), 2L)
    keep <- !grepl(safe_prefix, symbols) & !symbols %chin% c("NA", "NULL", "TRUE", "FALSE")
    if (!any(keep)) return(NULL)
    idx <- idx[keep]
    symbols <- symbols[keep]
    data.table(
      file = normalizePath(path, mustWork = FALSE),
      line = idx,
      check = patterns$check[i],
      symbol = symbols,
      text = trimws(lines[idx])
    )
  }), use.names = TRUE, fill = TRUE)
}), use.names = TRUE, fill = TRUE)

if (nrow(hits) > 0L) {
  hits[, file := sub(paste0("^", normalizePath(repo_root), "/"), "", file)]
  print(hits)
  stop(
    "Risky bare-symbol data.table join(s) found. ",
    "Use caller variables whose names cannot be data.table columns, ",
    "or use an explicit input table such as dt[data.table(id = lookup_id), on = \"id\"]."
  )
}

cat("No risky bare-symbol data.table joins found.\n")
cat("Static scan is heuristic; use DATATABLE_WARN_SCOPE_CONFLICTS=caller for runtime validation.\n")
