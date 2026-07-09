suppressPackageStartupMessages({
  library(data.table)
})

.datatable_scope_conflict_mode <- function(mode = getOption("datatable.warn.scope.conflicts", FALSE)) {
  if (is.null(mode) || isFALSE(mode)) return(NULL)
  if (isTRUE(mode)) return("caller")
  if (is.character(mode) && length(mode) == 1L && mode %in% c("caller", "search")) return(mode)
  warning("datatable.warn.scope.conflicts must be FALSE, TRUE, 'caller', or 'search'; ignoring.", call. = FALSE)
  NULL
}

.datatable_scope_conflict_env_mode <- function(value) {
  value <- tolower(trimws(value))
  if (!nzchar(value)) return(getOption("datatable.warn.scope.conflicts", FALSE))
  if (value %in% c("0", "false", "no", "off")) return(FALSE)
  if (value %in% c("1", "true", "yes", "on")) return("caller")
  value
}

.check_datatable_scope_conflicts <- function(expr, arg, column_names, caller, mode) {
  mode <- .datatable_scope_conflict_mode(mode)
  if (is.null(mode) || is.null(expr)) return(invisible(character()))
  if (identical(arg, "j") && !identical(mode, "search")) return(invisible(character()))

  syms <- intersect(all.vars(expr, functions = FALSE), column_names)
  if (!length(syms)) return(invisible(character()))

  conflicts <- syms[vapply(
    syms,
    exists,
    logical(1),
    envir = caller,
    inherits = identical(mode, "search")
  )]
  if (!length(conflicts)) return(invisible(character()))

  expr_text <- paste(deparse(expr, width.cutoff = 200L), collapse = " ")
  warning(
    sprintf(
      paste0(
        "data.table scope conflict in %s: symbol(s) %s are both column names ",
        "and caller-scope variables in expression [%s]. Bare names inside ",
        "DT[...] resolve to columns; rename caller variables or use env= for programming."
      ),
      arg,
      paste(sprintf("'%s'", conflicts), collapse = ", "),
      expr_text
    ),
    call. = FALSE
  )

  invisible(conflicts)
}

install_datatable_scope_conflict_wrapper <- function() {
  ns <- asNamespace("data.table")

  ## native support means a patched data.table is already installed.
  if (exists(".check_scope_conflicts", envir = ns, inherits = FALSE)) {
    return(invisible("native"))
  }

  current_method <- get("[.data.table", envir = ns)
  if (isTRUE(attr(current_method, "datatable_scope_conflict_wrapper"))) {
    return(invisible("wrapper"))
  }

  original_method <- current_method

  wrapper <- function(x, i, j, by, keyby, with = TRUE, nomatch = NA, mult = "all",
                      roll = FALSE,
                      rollends = if (roll == "nearest") c(TRUE, TRUE) else if (roll >= 0.0) c(FALSE, TRUE) else c(TRUE, FALSE),
                      which = FALSE, .SDcols, verbose = getOption("datatable.verbose"),
                      allow.cartesian = getOption("datatable.allow.cartesian"),
                      drop = NULL, on = NULL, env = NULL,
                      showProgress = getOption("datatable.showProgress", interactive())) {
    mode <- if (is.null(env)) .datatable_scope_conflict_mode() else NULL
    if (!is.null(mode) && is.data.table(x)) {
      caller <- parent.frame()
      column_names <- names(x)

      ## env= is data.table's explicit programming interface; skip warnings there.
      if (!missing(j)) {
        if (!missing(by)) {
          bysub <- substitute(by)
          .check_datatable_scope_conflicts(bysub, "by", column_names, caller, mode)
        } else if (!missing(keyby)) {
          keybysub <- substitute(keyby)
          .check_datatable_scope_conflicts(keybysub, "keyby", column_names, caller, mode)
        }

        jsub <- substitute(j)
        .check_datatable_scope_conflicts(jsub, "j", column_names, caller, mode)
      }

      if (!missing(i)) {
        isub <- substitute(i)
        .check_datatable_scope_conflicts(isub, "i", column_names, caller, mode)
      }
    }

    call <- match.call(expand.dots = FALSE)
    call[[1L]] <- original_method
    eval.parent(call)
  }

  attr(wrapper, "datatable_scope_conflict_wrapper") <- TRUE

  was_locked <- bindingIsLocked("[.data.table", ns)
  if (was_locked) unlockBinding("[.data.table", ns)
  on.exit({
    if (was_locked && !bindingIsLocked("[.data.table", ns)) {
      lockBinding("[.data.table", ns)
    }
  }, add = TRUE)
  assign("[.data.table", wrapper, envir = ns)

  invisible("wrapper")
}

configure_datatable_scope_conflict_warnings <- function(envvar = "DATATABLE_WARN_SCOPE_CONFLICTS") {
  mode <- .datatable_scope_conflict_env_mode(Sys.getenv(envvar, ""))
  mode <- .datatable_scope_conflict_mode(mode)
  if (is.null(mode)) {
    options(datatable.warn.scope.conflicts = FALSE)
    return(invisible(FALSE))
  }

  options(datatable.warn.scope.conflicts = mode)
  install_datatable_scope_conflict_wrapper()
  invisible(TRUE)
}

test_datatable_scope_conflict_diagnostics <- function() {
  old <- options(datatable.warn.scope.conflicts = "caller")
  on.exit(options(old), add = TRUE)
  install_datatable_scope_conflict_wrapper()

  DT <- data.table(a = 1:3, b = 4:6)
  DT_keyed <- copy(DT)
  setkey(DT_keyed, a)
  DT_mixed <- data.table(price = 1:3, fare_code = c(2L, 2L, 3L))
  country_lookup <- data.table(country_id = c("us", "ca"), country_name = c("United States", "Canada"))
  a <- 2L
  fare_code <- 2L
  country_id <- "ca"
  threshold <- 2L

  expect_warning <- function(expr, pattern) {
    msg <- NULL
    withCallingHandlers(expr, warning = function(w) {
      msg <<- conditionMessage(w)
      invokeRestart("muffleWarning")
    })
    stopifnot(!is.null(msg), grepl(pattern, msg))
  }

  expect_no_warning <- function(expr) {
    msg <- NULL
    withCallingHandlers(expr, warning = function(w) {
      msg <<- conditionMessage(w)
      invokeRestart("muffleWarning")
    })
    stopifnot(is.null(msg))
  }

  expect_warning(DT[a == a], "scope conflict in i")
  expect_warning(DT[a %in% a], "scope conflict in i")
  expect_warning(DT_keyed[J(a)], "scope conflict in i")
  expect_warning(DT[, sum(b), by = a], "scope conflict in by")
  expect_warning(DT_mixed[price == fare_code], "scope conflict in i.*fare_code")
  expect_warning(country_lookup[country_lookup[["country_id"]] == country_id, country_name][1], "scope conflict in i.*country_id")
  expect_no_warning(DT[col == val, env = list(col = as.name("a"), val = a)])

  rm(a)
  expect_no_warning(DT[a > threshold])

  a <- 2L
  local({
    old_search <- options(datatable.warn.scope.conflicts = "search")
    on.exit(options(old_search))
    expect_warning(DT[, .(a)], "scope conflict in j")
  })

  TRUE
}
