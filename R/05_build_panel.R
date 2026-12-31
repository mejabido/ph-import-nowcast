# Build the monthly nowcast panel: one row per target month m, 2020-01 to 2026-10.
# Keys: target_month, release_date, nowcast_date, release_lag_days.
# Availability joins use the captured PSA release calendar; the build asserts
# that the last month published by nowcast_date is m-1 and hard-fails on leakage.

suppressPackageStartupMessages(library(data.table))

dir.create("data/processed", recursive = TRUE, showWarnings = FALSE)
dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

imports <- fread("data/processed/ph-import-data/imports_fuel_monthly.csv")
imports_levels <- fread("data/processed/ph-import-data/imports_monthly.csv")
port <- fread("data/processed/port-activity/port_monthly.csv")
brent <- fread("data/processed/brent-crude-history/brent_monthly.csv")
release <- fread("data/processed/ph-import-data/psa-monthly-releases/release_dates_monthly.csv")

require_cols <- function(d, cols, label) {
  missing <- base::setdiff(cols, names(d))
  if (length(missing)) {
    stop(label, " missing columns: ", paste(missing, collapse = ", "))
  }
}

require_cols(imports, c("month", "total_fob_usd", "nonfuel_fob_usd"),
             "imports_fuel_monthly.csv")
require_cols(imports_levels, c("month", "fob_usd"), "imports_monthly.csv")
require_cols(port, c("month", "import_tons", "portcalls", "n_ports",
                     "days_observed", "days_in_month", "complete_month"),
             "port_monthly.csv")
require_cols(brent, c("month", "brent_usd"), "brent_monthly.csv")
require_cols(release, c("reference_month", "release_date", "lag_days"),
             "release_dates_monthly.csv")

# --- Coverage and schema guards ---------------------------------------------
target_months <- format(seq(as.Date("2020-01-01"), as.Date("2026-10-01"),
                            by = "month"), "%Y-%m")
if (length(target_months) != 82L) {
  stop("Target month grid must be 2020-01 to 2026-10 (82 months)")
}

setorder(imports, month)
expected_import_months <- format(seq(as.Date("2019-01-01"), as.Date("2026-10-01"),
                                     by = "month"), "%Y-%m")
if (anyDuplicated(imports$month) || !identical(imports$month, expected_import_months)) {
  stop("imports_fuel_monthly.csv must cover 2019-01 to 2026-10 with no gaps or duplicates")
}
if (any(!is.finite(imports$total_fob_usd) | imports$total_fob_usd <= 0 |
        !is.finite(imports$nonfuel_fob_usd) | imports$nonfuel_fob_usd <= 0)) {
  stop("imports_fuel_monthly.csv has missing, non-finite, or non-positive FOB values")
}

setorder(imports_levels, month)
if (anyDuplicated(imports_levels$month) ||
    !identical(imports_levels$month, expected_import_months)) {
  stop("imports_monthly.csv must cover 2019-01 to 2026-10 with no gaps or duplicates")
}
imp_cross <- merge(imports_levels[, .(month, fob_usd)],
                   imports[, .(month, total_fob_usd)], by = "month", all = TRUE)
if (anyNA(imp_cross) ||
    max(abs(imp_cross$fob_usd - imp_cross$total_fob_usd)) > 1e-6) {
  stop("Total FOB in imports_monthly.csv does not match imports_fuel_monthly.csv")
}

setorder(port, month)
full_port_months <- format(seq(as.Date(paste0(min(port$month), "-01")),
                               as.Date(paste0(max(port$month), "-01")),
                               by = "month"), "%Y-%m")
if (anyDuplicated(port$month) || !identical(port$month, full_port_months)) {
  stop("port_monthly.csv has missing months, gaps, or duplicates")
}
needed_port_months <- format(seq(as.Date("2019-01-01"), as.Date("2026-10-01"),
                                 by = "month"), "%Y-%m")
if (!all(needed_port_months %in% port$month)) {
  stop("port_monthly.csv is missing months needed for panel levels or YoY")
}
port_needed <- port[month %in% needed_port_months]
if (any(!port_needed$complete_month) || any(port_needed$days_observed != port_needed$days_in_month)) {
  bad <- port_needed[complete_month == FALSE | days_observed != days_in_month, month]
  stop("Incomplete port month(s) in panel input range: ", paste(bad, collapse = ", "))
}
if (any(port_needed$n_ports != 26L)) {
  bad <- port_needed[n_ports != 26L, month]
  stop("Non-26-port coverage in panel input months: ", paste(bad, collapse = ", "))
}
if (any(!is.finite(port_needed$import_tons) | port_needed$import_tons < 0 |
        !is.finite(port_needed$portcalls) | port_needed$portcalls < 0)) {
  stop("port_monthly.csv has missing, non-finite, or negative values in panel input months")
}

setorder(brent, month)
if (anyDuplicated(brent$month)) stop("brent_monthly.csv has duplicate months")
full_brent_months <- format(seq(as.Date(paste0(min(brent$month), "-01")),
                                as.Date(paste0(max(brent$month), "-01")),
                                by = "month"), "%Y-%m")
if (!identical(brent$month, full_brent_months)) {
  stop("brent_monthly.csv has missing months or gaps")
}
needed_brent_months <- format(seq(as.Date("2019-01-01"), as.Date("2026-10-01"),
                                  by = "month"), "%Y-%m")
if (!all(needed_brent_months %in% brent$month)) {
  stop("brent_monthly.csv is missing months needed for panel levels or YoY")
}
if (any(!is.finite(brent$brent_usd) | brent$brent_usd <= 0)) {
  stop("brent_monthly.csv has missing, non-finite, or non-positive values")
}

if (anyDuplicated(release$reference_month)) {
  stop("release_dates_monthly.csv has duplicate reference months")
}
release[, release_date := as.IDate(release_date)]
if (anyNA(release$release_date)) stop("release_dates_monthly.csv has missing release dates")
if (!all(target_months %in% release$reference_month)) {
  missing <- base::setdiff(target_months, release$reference_month)
  stop("Release calendar missing target month(s): ", paste(missing, collapse = ", "))
}

# --- Source transforms (ordered monthly series, 12-month lags) --------------
imports[, `:=`(
  total_log_yoy_x100 = 100 * (log(total_fob_usd) - log(shift(total_fob_usd, 12L))),
  nonfuel_log_yoy_x100 = 100 * (log(nonfuel_fob_usd) - log(shift(nonfuel_fob_usd, 12L))),
  total_yoy_pct = 100 * (total_fob_usd / shift(total_fob_usd, 12L) - 1),
  nonfuel_yoy_pct = 100 * (nonfuel_fob_usd / shift(nonfuel_fob_usd, 12L) - 1)
)]

brent[, brent_log_yoy_x100 :=
        100 * (log(brent_usd) - log(shift(brent_usd, 12L)))]

port[, `:=`(
  port_log_yoy_x100 =
    100 * (log(import_tons) - log(shift(import_tons, 12L))),
  port_calls_log_yoy_x100 =
    100 * (log(portcalls) - log(shift(portcalls, 12L)))
)]

# --- Panel keys and release-calendar timing ---------------------------------
calendar <- release[, .(
  target_month = reference_month,
  release_date,
  calendar_lag_days = as.integer(lag_days)
)]
panel <- calendar[data.table(target_month = target_months), on = "target_month"]
setorder(panel, target_month)
if (anyNA(panel$release_date)) stop("Panel is missing a release date")

panel[, target_start := as.Date(paste0(target_month, "-01"))]
panel[, month_end := target_start + lubridate::days_in_month(target_start) - 1L]
panel[, `:=`(
  release_date = as.IDate(release_date),
  nowcast_date = as.IDate(release_date - 1L),
  release_lag_days = as.integer(release_date - month_end)
)]
panel[, target_start := NULL]

if (any(is.na(panel$nowcast_date))) stop("Panel is missing a nowcast date")
if (any(panel$release_lag_days != panel$calendar_lag_days)) {
  stop("Computed release_lag_days does not match release calendar lag_days")
}
if (any(panel$release_lag_days <= 0L)) {
  stop("Release date must fall after target month end")
}
if (any(panel$nowcast_date <= panel$month_end)) {
  bad <- panel[nowcast_date <= month_end, target_month]
  stop("Leakage guard: nowcast_date <= month_end(m) for: ", paste(bad, collapse = ", "))
}
if (any(panel$nowcast_date >= panel$release_date)) {
  bad <- panel[nowcast_date >= release_date, target_month]
  stop("Leakage guard: nowcast_date >= release_date(m) for: ", paste(bad, collapse = ", "))
}
release_order_violations <- sum(diff(panel$release_date) <= 0)
if (release_order_violations > 0L) {
  bad <- panel$target_month[which(diff(panel$release_date) <= 0) + 1L]
  stop("Release dates are not strictly increasing at target month(s): ",
       paste(bad, collapse = ", "))
}

shift_month <- function(month, k) {
  vapply(month, function(m) {
    d <- as.Date(paste0(m, "-01"))
    format(seq(d, by = paste0(k, " months"), length.out = 2L)[2], "%Y-%m")
  }, character(1), USE.NAMES = FALSE)
}
panel[, prev_month := shift_month(target_month, -1L)]
panel[, prev12_month := shift_month(target_month, -12L)]

all_calendar <- release[, .(reference_month, release_date)]
last_published <- character(nrow(panel))
for (i in seq_len(nrow(panel))) {
  published <- all_calendar$reference_month[
    all_calendar$release_date <= panel$nowcast_date[i]
  ]
  last_published[i] <- if (length(published)) max(published) else NA_character_
}
last_published_violations <- which(is.na(last_published) |
                                     last_published != panel$prev_month)
if (length(last_published_violations)) {
  stop("Last published month by nowcast_date does not equal m-1 for target month(s): ",
       paste(sprintf("%s (got %s, expected %s)",
                     panel$target_month[last_published_violations],
                     last_published[last_published_violations],
                     panel$prev_month[last_published_violations]), collapse = "; "))
}

prev_release <- all_calendar$release_date[
  match(panel$prev_month, all_calendar$reference_month)
]
if (anyNA(prev_release)) {
  stop("Release calendar missing previous-month release date(s) for: ",
       paste(panel$target_month[is.na(prev_release)], collapse = ", "))
}
if (any(prev_release > panel$nowcast_date)) {
  bad <- panel$target_month[prev_release > panel$nowcast_date]
  stop("Leakage guard: PSA input release after nowcast_date for: ",
       paste(bad, collapse = ", "))
}

# --- Join panel inputs -------------------------------------------------------
m_target <- panel$target_month
m_prev <- panel$prev_month
m_prev12 <- panel$prev12_month

panel[, `:=`(
  total_fob_usd = imports$total_fob_usd[match(m_target, imports$month)],
  nonfuel_fob_usd = imports$nonfuel_fob_usd[match(m_target, imports$month)],
  total_log_yoy_x100 = imports$total_log_yoy_x100[match(m_target, imports$month)],
  nonfuel_log_yoy_x100 = imports$nonfuel_log_yoy_x100[match(m_target, imports$month)],
  total_yoy_pct = imports$total_yoy_pct[match(m_target, imports$month)],
  nonfuel_yoy_pct = imports$nonfuel_yoy_pct[match(m_target, imports$month)],
  lag_total_fob_usd = imports$total_fob_usd[match(m_prev, imports$month)],
  lag_total_log_yoy_x100 = imports$total_log_yoy_x100[match(m_prev, imports$month)],
  lag_nonfuel_log_yoy_x100 = imports$nonfuel_log_yoy_x100[match(m_prev, imports$month)],
  lag_total_yoy_pct = imports$total_yoy_pct[match(m_prev, imports$month)],
  lag_nonfuel_yoy_pct = imports$nonfuel_yoy_pct[match(m_prev, imports$month)],
  brent_usd = brent$brent_usd[match(m_target, brent$month)],
  brent_log_yoy_x100 = brent$brent_log_yoy_x100[match(m_target, brent$month)],
  lag_brent_usd = brent$brent_usd[match(m_prev, brent$month)],
  port_tons = port$import_tons[match(m_target, port$month)],
  port_log_yoy_x100 = port$port_log_yoy_x100[match(m_target, port$month)],
  port_calls = port$portcalls[match(m_target, port$month)],
  port_calls_log_yoy_x100 = port$port_calls_log_yoy_x100[match(m_target, port$month)],
  lag_port_log_yoy_x100 = port$port_log_yoy_x100[match(m_prev, port$month)],
  lag_port_calls_log_yoy_x100 = port$port_calls_log_yoy_x100[match(m_prev, port$month)]
)]

# Missing values are never treated as zero. The only expected missing panel
# inputs are lagged 2019-12 growth terms for target 2020-01: their 12-month
# base is 2018-12, outside imports/port coverage starting 2019-01.
core_cols <- c(
  "total_fob_usd", "nonfuel_fob_usd",
  "total_log_yoy_x100", "nonfuel_log_yoy_x100",
  "total_yoy_pct", "nonfuel_yoy_pct",
  "lag_total_fob_usd",
  "brent_usd", "brent_log_yoy_x100", "lag_brent_usd",
  "port_tons", "port_log_yoy_x100", "port_calls", "port_calls_log_yoy_x100"
)
for (col in core_cols) {
  if (any(!is.finite(panel[[col]]))) {
    bad <- panel$target_month[!is.finite(panel[[col]])]
    stop("Missing or non-finite panel input in ", col, ": ",
         paste(bad, collapse = ", "))
  }
}
lag_growth_cols <- c("lag_total_log_yoy_x100", "lag_nonfuel_log_yoy_x100",
                     "lag_total_yoy_pct", "lag_nonfuel_yoy_pct",
                     "lag_port_log_yoy_x100", "lag_port_calls_log_yoy_x100")
for (col in lag_growth_cols) {
  miss <- is.na(panel[[col]])
  unexpected <- miss & panel$target_month != "2020-01"
  if (any(unexpected)) {
    stop("Unexpected missing ", col, " for: ",
         paste(panel$target_month[unexpected], collapse = ", "))
  }
}

valid_port_month <- port[complete_month == TRUE & n_ports == 26L &
                           days_observed == days_in_month, month]
prev12_port_ok <- panel$prev12_month %in% valid_port_month

required_inputs <- c(
  "total_fob_usd", "nonfuel_fob_usd",
  "total_log_yoy_x100", "nonfuel_log_yoy_x100",
  "lag_total_fob_usd", "lag_total_log_yoy_x100", "lag_nonfuel_log_yoy_x100",
  "brent_usd", "brent_log_yoy_x100", "lag_brent_usd",
  "port_tons", "port_log_yoy_x100"
)
complete_inputs <- !is.na(panel$release_date) & !is.na(panel$nowcast_date) &
  panel$target_month %in% valid_port_month & prev12_port_ok
for (col in required_inputs) {
  complete_inputs <- complete_inputs & is.finite(panel[[col]])
}
complete_inputs <- complete_inputs &
  panel$total_fob_usd > 0 & panel$nonfuel_fob_usd > 0 &
  panel$lag_total_fob_usd > 0 &
  panel$brent_usd > 0 & panel$lag_brent_usd > 0 &
  panel$port_tons >= 0

panel[, `:=`(
  is_test_window = target_month >= "2024-11" & target_month <= "2026-10",
  is_pandemic = target_month >= "2020-01" & target_month <= "2021-12",
  complete_inputs = complete_inputs
)]

# --- Panel checks -----------------------------------------------------------
if (nrow(panel) != 82L || anyDuplicated(panel$target_month) ||
    !identical(panel$target_month, target_months)) {
  stop("Panel must have 82 unique target months from 2020-01 to 2026-10")
}
if (sum(panel$is_test_window) != 24L) {
  stop("Test window must contain exactly 24 months")
}
if (min(panel$target_month[panel$is_test_window]) != "2024-11" ||
    max(panel$target_month[panel$is_test_window]) != "2026-10") {
  stop("Test window must be 2024-11 to 2026-10")
}

panel_checks <- data.table(
  metric = c(
    "panel_rows",
    "first_target_month",
    "last_target_month",
    "missing_months",
    "duplicate_target_months",
    "duplicate_panel_rows",
    "min_release_date",
    "max_release_date",
    "min_nowcast_date",
    "max_nowcast_date",
    "release_date_order_violations",
    "timing_violations_nowcast_on_or_before_month_end",
    "timing_violations_nowcast_on_or_after_release",
    "timing_violations_lagged_release_after_nowcast",
    "last_published_month_violations",
    "test_window_months",
    "test_window_first",
    "test_window_last",
    "complete_inputs_true",
    "complete_inputs_false",
    "incomplete_target_months",
    "common_evaluation_months",
    "excluded_test_window_months",
    "min_port_coverage_ports",
    "incomplete_port_months_in_panel",
    "non_26_port_months_in_panel",
    "core_input_na_cells"
  ),
  value = as.character(c(
    nrow(panel),
    min(panel$target_month),
    max(panel$target_month),
    length(base::setdiff(target_months, panel$target_month)),
    sum(duplicated(panel$target_month)),
    sum(duplicated(panel)),
    as.character(min(panel$release_date)),
    as.character(max(panel$release_date)),
    as.character(min(panel$nowcast_date)),
    as.character(max(panel$nowcast_date)),
    release_order_violations,
    sum(panel$nowcast_date <= panel$month_end),
    sum(panel$nowcast_date >= panel$release_date),
    sum(prev_release > panel$nowcast_date),
    length(last_published_violations),
    sum(panel$is_test_window),
    min(panel$target_month[panel$is_test_window]),
    max(panel$target_month[panel$is_test_window]),
    sum(panel$complete_inputs),
    sum(!panel$complete_inputs),
    if (any(!panel$complete_inputs)) {
      paste(panel$target_month[!panel$complete_inputs], collapse = ", ")
    } else "none",
    sum(panel$is_test_window & panel$complete_inputs),
    if (any(panel$is_test_window & !panel$complete_inputs)) {
      paste(panel$target_month[panel$is_test_window & !panel$complete_inputs],
            collapse = ", ")
    } else "none",
    min(port[month %in% target_months, n_ports]),
    sum(!port[month %in% target_months, complete_month]),
    sum(port[month %in% target_months, n_ports != 26L]),
    sum(!is.finite(as.matrix(panel[, ..core_cols])))
  ))
)
fwrite(panel_checks, "outputs/qa/panel_checks.csv")

panel[, c("calendar_lag_days", "month_end", "prev_month", "prev12_month") := NULL]
setcolorder(panel, c(
  "target_month", "release_date", "nowcast_date", "release_lag_days",
  "total_fob_usd", "nonfuel_fob_usd",
  "total_log_yoy_x100", "nonfuel_log_yoy_x100",
  "total_yoy_pct", "nonfuel_yoy_pct",
  "lag_total_fob_usd", "lag_total_log_yoy_x100", "lag_nonfuel_log_yoy_x100",
  "lag_total_yoy_pct", "lag_nonfuel_yoy_pct",
  "brent_usd", "brent_log_yoy_x100", "lag_brent_usd",
  "port_tons", "port_log_yoy_x100", "port_calls",
  "port_calls_log_yoy_x100", "lag_port_log_yoy_x100",
  "lag_port_calls_log_yoy_x100",
  "is_test_window", "is_pandemic", "complete_inputs"
))

fwrite(panel, "data/processed/panel.csv")

cat("Panel built:", nrow(panel), "months,",
    min(panel$target_month), "to", max(panel$target_month), "\n")
cat("Test window months:", sum(panel$is_test_window), "\n")
cat("Complete inputs:", sum(panel$complete_inputs), "of", nrow(panel), "\n")
if (any(!panel$complete_inputs)) {
  cat("Incomplete target months:",
      paste(panel$target_month[!panel$complete_inputs], collapse = ", "), "\n")
}
