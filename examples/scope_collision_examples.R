source("datatable_scope_conflicts.R")

options(datatable.warn.scope.conflicts = "caller")
install_datatable_scope_conflict_wrapper()

orders <- data.table(
  order_id = 1:3,
  city = c("Paris", "Berlin", "Rome"),
  fare_code = c(2L, 2L, 3L)
)

fare_code <- 2L

## this warns because fare_code is both a column and a caller variable.
orders[order_id == fare_code]

lookup_fare_code <- 2L

## this is clear: order_id is a column and lookup_fare_code is a caller value.
orders[order_id == lookup_fare_code]
