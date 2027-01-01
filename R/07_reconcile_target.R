# Reconcile summed monthly import detail against official PSA total imports.
#
# Locked gate reference: PSA first-release headline monthly total imports.
# Diagnostic reference: latest available published total imports per month
# across captured PSA releases (does not replace the locked gate).
#
# Gate tolerance: absolute relative difference <= 0.5% in every overlapping
# month, with identical detail and reference month coverage.
#
# Terms: PSA = Philippine Statistics Authority; FOB = free on board import
# value in USD. Detail = summed monthly import detail from imports_monthly.csv;
# headline = first-release monthly total imports parsed from PSA release pages.
# difference_usd = headline_fob_usd - summed_detail_fob_usd; negative means
# detail exceeds headline. relative_diff_pct divides by summed_detail_fob_usd.
# headline_extraction_method: imports_section_sentence or
# trade_summary_sentence (first-release parser rules from
# scripts/psa_release_dates/parse.py); latest reference may also use
# same_month_prior_year_sentence or since_month_level_sentence.
# worst_month = month with maximum abs_relative_diff_pct;
# median_relative_diff_pct = median signed relative diff over all overlaps.
# summed_detail_fob_usd carries the upstream monthly sum of detail rows.
# panel_* metrics are the subset of overlapping months inside the analysis panel
# window 2020-01 to 2026-10, matching R/05_build_panel.R and panel.csv.
#
# Comparison basis: latest-vintage summed monthly detail vs first-release PSA
# headline monthly totals. Revision and scope differences can exceed the 0.5%
# tolerance; a fail_flagged result can therefore reflect vintage mismatch rather
# than an invalid target series. Alternatives considered: matched-vintage
# first-release detail, and a latest-vintage published total; the latter is
# emitted separately as a diagnostic, not used to close the locked gate.
#
# Inputs:
#   data/processed/ph-import-data/imports_monthly.csv
#   data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv
#   data/processed/ph-import-data/psa-monthly-releases/headline_imports_latest_monthly.csv
# Outputs:
#   outputs/qa/target_reconciliation.csv
#   outputs/qa/target_reconciliation_summary.csv
#   outputs/qa/target_reconciliation_latest.csv
#   outputs/qa/target_reconciliation_latest_summary.csv
#
# Gate status is one of:
#   pass: detail and reference cover identical month sets and every
#         overlapping month passes tolerance
#   fail_flagged: reference exists but month sets differ or at least one
#                 overlapping month fails tolerance
#   open_unvalidated: reference file missing or no overlapping months
# Exit contract: every gate status other than pass writes outputs and exits
# non-zero. The latest-total diagnostic never changes the gate exit status.

suppressPackageStartupMessages(library(data.table))

dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

detail_file <- "data/processed/ph-import-data/imports_monthly.csv"
reference_file <- "data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv"
latest_reference_file <- "data/processed/ph-import-data/psa-monthly-releases/headline_imports_latest_monthly.csv"

comparison_file <- "outputs/qa/target_reconciliation.csv"
summary_file <- "outputs/qa/target_reconciliation_summary.csv"
latest_comparison_file <- "outputs/qa/target_reconciliation_latest.csv"
latest_summary_file <- "outputs/qa/target_reconciliation_latest_summary.csv"

tol_pct <- 0.5
source_start <- "2019-01"
source_end <- "2026-10"
# Analysis panel window, matching R/05_build_panel.R and data/processed/panel.csv.
panel_start <- "2020-01"
panel_end <- "2026-10"

# Remove stale reconciliation outputs before validation so an aborted run
# cannot leave previous results looking current.
for (f in c(comparison_file, summary_file, latest_comparison_file, latest_summary_file)) {
  if (file.exists(f)) file.remove(f)
}

require_cols <- function(d, cols, label) {
  missing <- base::setdiff(cols, names(d))
  if (length(missing)) {
    stop(label, " missing columns: ", paste(missing, collapse = ", "))
  }
}

validate_numeric_positive <- function(x, label, col) {
  if (!(is.numeric(x) || inherits(x, "integer64"))) {
    stop(label, " column ", col, " must be numeric")
  }
  vals <- as.numeric(x)
  if (any(!is.finite(vals) | vals <= 0)) {
    stop(label, " column ", col, " must be positive and finite")
  }
}

validate_text_nonempty <- function(x, label, col) {
  x_chr <- as.character(x)
  if (any(is.na(x_chr) | !nzchar(trimws(x_chr)))) {
    stop(label, " column ", col, " must be non-empty")
  }
}

validate_iso_date <- function(x, label, col) {
  x_chr <- as.character(x)
  validate_text_nonempty(x_chr, label, col)
  bad_format <- !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x_chr)
  parsed <- as.Date(x_chr, optional = TRUE)
  if (any(bad_format | is.na(parsed))) {
    stop(label, " column ", col, " must contain ISO YYYY-MM-DD dates")
  }
}

validate_month_values <- function(x, label, col) {
  if (!is.character(x)) {
    stop(label, " column ", col, " must be character ISO YYYY-MM")
  }
  if (length(x) && any(!grepl("^[0-9]{4}-(0[1-9]|1[0-2])$", x))) {
    stop(label, " column ", col, " must use ISO YYYY-MM months")
  }
}

validate_month_format <- function(x, label, col) {
  validate_month_values(x, label, col)
  if (anyDuplicated(x)) {
    stop(label, " column ", col, " must not contain duplicate months")
  }
}

validate_contiguous_months <- function(x, label, col) {
  if (length(x) > 1L) {
    dates <- as.Date(paste0(x, "-01"))
    expected <- format(seq(min(dates), max(dates), by = "month"), "%Y-%m")
    if (!identical(sort(x), expected)) {
      stop(label, " column ", col, " must cover a contiguous monthly sequence")
    }
  }
}

validate_extraction_method <- function(x, allowed, label) {
  if (!is.character(x) || any(is.na(x) | !x %in% allowed)) {
    stop(label, " extraction_method must be one of: ", paste(allowed, collapse = ", "))
  }
}

empty_comparison <- data.table(
  month = character(),
  summed_detail_fob_usd = numeric(),
  headline_fob_usd = numeric(),
  difference_usd = numeric(),
  relative_diff_pct = numeric(),
  abs_relative_diff_pct = numeric(),
  tolerance_pct = numeric(),
  passes = logical(),
  headline_release_date = character(),
  headline_extraction_method = character(),
  headline_release_title = character()
)

summary_tail_names <- c(
  "detail_file",
  "reference_file",
  "detail_vintage",
  "reference_vintage",
  "comparison_basis",
  "detail_months",
  "reference_months",
  "overlapping_months",
  "detail_months_without_reference",
  "reference_months_without_detail",
  "passing_months",
  "failing_months",
  "max_abs_relative_diff_pct",
  "worst_month",
  "median_relative_diff_pct",
  "panel_overlapping_months",
  "panel_failing_months",
  "panel_max_abs_relative_diff_pct"
)

build_summary <- function(comparison, detail, reference, detail_without_reference,
                          reference_without_detail, status, reason, status_metric,
                          tolerance_metric, reason_metric, reference_file_path,
                          detail_vintage, reference_vintage, comparison_basis) {
  panel_comp <- comparison[month >= panel_start & month <= panel_end]
  worst <- if (nrow(comparison)) comparison[which.max(abs_relative_diff_pct)] else NULL
  metric_names <- c(status_metric, tolerance_metric, reason_metric, summary_tail_names)
  values <- c(
    status,
    tol_pct,
    reason,
    detail_file,
    reference_file_path,
    detail_vintage,
    reference_vintage,
    comparison_basis,
    nrow(detail),
    if (is.null(reference)) 0L else nrow(reference),
    nrow(comparison),
    length(detail_without_reference),
    length(reference_without_detail),
    sum(comparison$passes),
    sum(!comparison$passes),
    if (nrow(comparison)) round(max(comparison$abs_relative_diff_pct), 4) else NA_real_,
    if (nrow(comparison)) worst$month else "none",
    if (nrow(comparison)) round(median(comparison$relative_diff_pct), 4) else NA_real_,
    nrow(panel_comp),
    sum(!panel_comp$passes),
    if (nrow(panel_comp)) round(max(panel_comp$abs_relative_diff_pct), 4) else NA_real_
  )
  data.table(metric = metric_names, value = as.character(values))
}

compare_reference <- function(detail, ref, tolerance) {
  comparison <- merge(
    detail[, .(month, summed_detail_fob_usd = fob_usd)],
    ref,
    by = "month",
    all = FALSE
  )
  setorder(comparison, month)
  detail_without_reference <- base::setdiff(detail$month, ref$month)
  reference_without_detail <- base::setdiff(ref$month, detail$month)
  if (nrow(comparison) == 0L) {
    return(list(
      comparison = empty_comparison,
      status = "open_unvalidated",
      reason = "no overlapping months between detail and reference",
      detail_without_reference = detail_without_reference,
      reference_without_detail = reference_without_detail
    ))
  }
  comparison[, difference_usd := headline_fob_usd - summed_detail_fob_usd]
  comparison[, relative_diff_pct :=
               100 * (headline_fob_usd - summed_detail_fob_usd) /
                 summed_detail_fob_usd]
  comparison[, abs_relative_diff_pct := abs(relative_diff_pct)]
  comparison[, tolerance_pct := ..tolerance]
  comparison[, passes := abs_relative_diff_pct <= ..tolerance]
  setcolorder(comparison, names(empty_comparison))
  coverage_ok <- length(detail_without_reference) == 0L &&
    length(reference_without_detail) == 0L
  if (all(comparison$passes) && coverage_ok) {
    return(list(
      comparison = comparison,
      status = "pass",
      reason = "all overlapping months within tolerance and full coverage",
      detail_without_reference = detail_without_reference,
      reference_without_detail = reference_without_detail
    ))
  }
  coverage_reason <- paste0(
    length(detail_without_reference), " detail month(s) without reference; ",
    length(reference_without_detail), " reference month(s) without detail"
  )
  tolerance_reason <- paste0(
    sum(!comparison$passes), " of ", nrow(comparison),
    " overlapping months exceed ", tolerance, "% tolerance"
  )
  reason <- paste(
    c(
      if (!coverage_ok) paste0("coverage differs: ", coverage_reason),
      if (!all(comparison$passes)) tolerance_reason
    ),
    collapse = "; "
  )
  list(
    comparison = comparison,
    status = "fail_flagged",
    reason = reason,
    detail_without_reference = detail_without_reference,
    reference_without_detail = reference_without_detail
  )
}

# Validate detail input.
if (!file.exists(detail_file)) stop("detail file not found: ", detail_file)
detail <- fread(detail_file)
require_cols(detail, c("month", "fob_usd"), "imports_monthly.csv")
validate_month_format(detail$month, "imports_monthly.csv", "month")
validate_contiguous_months(detail$month, "imports_monthly.csv", "month")
expected_detail_months <- format(
  seq(as.Date(paste0(source_start, "-01")), as.Date(paste0(source_end, "-01")), by = "month"),
  "%Y-%m"
)
if (!identical(sort(detail$month), expected_detail_months)) {
  stop("imports_monthly.csv must cover ", source_start, " to ", source_end, " with no gaps")
}
validate_numeric_positive(detail$fob_usd, "imports_monthly.csv", "fob_usd")
detail[, fob_usd := as.numeric(fob_usd)]
setorder(detail, month)

# Validate first-release reference if present.
gate_ref <- NULL
if (file.exists(reference_file)) {
  reference <- fread(reference_file)
  require_cols(
    reference,
    c("reference_month", "headline_fob_usd", "release_date",
      "extraction_method", "release_title"),
    "headline_imports_monthly.csv"
  )
  validate_month_format(reference$reference_month,
                        "headline_imports_monthly.csv", "reference_month")
  validate_contiguous_months(reference$reference_month,
                             "headline_imports_monthly.csv", "reference_month")
  validate_numeric_positive(reference$headline_fob_usd,
                            "headline_imports_monthly.csv", "headline_fob_usd")
  validate_iso_date(reference$release_date,
                    "headline_imports_monthly.csv", "release_date")
  validate_text_nonempty(reference$release_title,
                         "headline_imports_monthly.csv", "release_title")
  validate_extraction_method(
    reference$extraction_method,
    c("imports_section_sentence", "trade_summary_sentence"),
    "headline_imports_monthly.csv"
  )
  gate_ref <- reference[, .(
    month = reference_month,
    headline_fob_usd = as.numeric(headline_fob_usd),
    headline_release_date = as.character(release_date),
    headline_extraction_method = extraction_method,
    headline_release_title = release_title
  )]
  setorder(gate_ref, month)
}

# Validate latest-total diagnostic reference if present.
latest_ref <- NULL
if (file.exists(latest_reference_file)) {
  latest_reference <- fread(latest_reference_file)
  require_cols(
    latest_reference,
    c("reference_month", "latest_fob_usd", "extraction_method",
      "source_reference_month", "source_release_date",
      "source_release_title", "source_url", "source_detail_file"),
    "headline_imports_latest_monthly.csv"
  )
  validate_month_format(latest_reference$reference_month,
                        "headline_imports_latest_monthly.csv", "reference_month")
  validate_contiguous_months(latest_reference$reference_month,
                             "headline_imports_latest_monthly.csv", "reference_month")
  validate_numeric_positive(latest_reference$latest_fob_usd,
                            "headline_imports_latest_monthly.csv", "latest_fob_usd")
  validate_month_values(latest_reference$source_reference_month,
                        "headline_imports_latest_monthly.csv", "source_reference_month")
  validate_iso_date(latest_reference$source_release_date,
                    "headline_imports_latest_monthly.csv", "source_release_date")
  validate_text_nonempty(latest_reference$source_release_title,
                         "headline_imports_latest_monthly.csv", "source_release_title")
  validate_text_nonempty(latest_reference$source_url,
                         "headline_imports_latest_monthly.csv", "source_url")
  validate_text_nonempty(latest_reference$source_detail_file,
                         "headline_imports_latest_monthly.csv", "source_detail_file")
  validate_extraction_method(
    latest_reference$extraction_method,
    c("imports_section_sentence", "trade_summary_sentence",
      "same_month_prior_year_sentence", "since_month_level_sentence"),
    "headline_imports_latest_monthly.csv"
  )
  latest_ref <- latest_reference[, .(
    month = reference_month,
    headline_fob_usd = as.numeric(latest_fob_usd),
    headline_release_date = as.character(source_release_date),
    headline_extraction_method = extraction_method,
    headline_release_title = source_release_title
  )]
  setorder(latest_ref, month)
}

# Locked first-release gate.
if (is.null(gate_ref)) {
  gate_comparison <- empty_comparison
  gate_status <- "open_unvalidated"
  gate_reason <- "reference headline series file not found"
  gate_detail_without <- detail$month
  gate_reference_without <- character()
} else {
  gate_result <- compare_reference(detail, gate_ref, tol_pct)
  gate_comparison <- gate_result$comparison
  gate_status <- gate_result$status
  gate_reason <- gate_result$reason
  gate_detail_without <- gate_result$detail_without_reference
  gate_reference_without <- gate_result$reference_without_detail
}
gate_summary <- build_summary(
  gate_comparison, detail, gate_ref, gate_detail_without, gate_reference_without,
  gate_status, gate_reason,
  "gate_status", "gate_tolerance_pct", "gate_reason", reference_file,
  "latest-vintage processed PSA detail (imports_monthly.csv)",
  "first-release headline totals from captured release HTML",
  "latest-vintage detail vs first-release headline; mixed vintage"
)

# Matched-vintage latest-total diagnostic, separate from the locked gate.
if (is.null(latest_ref)) {
  latest_comparison <- empty_comparison
  latest_status <- "open_unvalidated"
  latest_reason <- "latest total reference file not found"
  latest_detail_without <- detail$month
  latest_reference_without <- character()
} else {
  latest_result <- compare_reference(detail, latest_ref, tol_pct)
  latest_comparison <- latest_result$comparison
  latest_status <- latest_result$status
  latest_reason <- latest_result$reason
  latest_detail_without <- latest_result$detail_without_reference
  latest_reference_without <- latest_result$reference_without_detail
}
latest_summary <- build_summary(
  latest_comparison, detail, latest_ref, latest_detail_without,
  latest_reference_without, latest_status, latest_reason,
  "diagnostic_status", "diagnostic_tolerance_pct", "diagnostic_reason",
  latest_reference_file,
  "latest-vintage processed PSA detail (imports_monthly.csv)",
  "latest captured published total imports across release HTML",
  "latest-vintage detail vs latest captured published total; diagnostic only, not the locked gate"
)

fwrite(gate_comparison, comparison_file)
fwrite(gate_summary, summary_file)
fwrite(latest_comparison, latest_comparison_file)
fwrite(latest_summary, latest_summary_file)

print_summary <- function(label, status, reason, comparison, summary) {
  worst_month <- summary[metric == "worst_month", value]
  max_abs <- summary[metric == "max_abs_relative_diff_pct", value]
  cat(label, ":", toupper(status), "\n")
  cat("  Reason:", reason, "\n")
  cat("  Overlapping months:", nrow(comparison),
      "| passing:", sum(comparison$passes),
      "| failing:", sum(!comparison$passes), "\n")
  if (nrow(comparison)) {
    cat("  Max abs relative difference:", max_abs, "% at", worst_month, "\n")
  }
}

print_summary("Target reconciliation gate", gate_status, gate_reason,
              gate_comparison, gate_summary)
print_summary("Latest-total diagnostic", latest_status, latest_reason,
              latest_comparison, latest_summary)
cat("Wrote", comparison_file, "and", summary_file, "\n")
cat("Wrote", latest_comparison_file, "and", latest_summary_file, "\n")

if (gate_status != "pass") {
  stop("Target reconciliation gate not passed: ", gate_status, " - ", gate_reason)
}
