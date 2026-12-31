# Reconcile summed monthly import detail against official PSA first-release
# headline monthly total imports. Gate tolerance: absolute relative difference
# <= 0.5% in every overlapping month.
#
# Inputs:
#   data/processed/ph-import-data/imports_monthly.csv
#   data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv
# Outputs:
#   outputs/qa/target_reconciliation.csv
#   outputs/qa/target_reconciliation_summary.csv
#
# Gate status is one of:
#   pass: reference covers all detail months and every overlap passes tolerance
#   fail_flagged: reference exists but at least one month fails tolerance or
#                 reference does not cover all detail months
#   open_unvalidated: reference file missing or no overlapping months

suppressPackageStartupMessages(library(data.table))

dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

detail_file <- "data/processed/ph-import-data/imports_monthly.csv"
reference_file <- "data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv"
tolerance_pct <- 0.5

detail <- fread(detail_file)
required_detail <- c("month", "fob_usd")
missing_detail <- base::setdiff(required_detail, names(detail))
if (length(missing_detail)) {
  stop("imports_monthly.csv missing columns: ", paste(missing_detail, collapse = ", "))
}
if (anyDuplicated(detail$month) ||
    any(!is.finite(detail$fob_usd) | detail$fob_usd <= 0)) {
  stop("imports_monthly.csv must have unique months and positive finite fob_usd")
}
setorder(detail, month)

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

if (!file.exists(reference_file)) {
  comparison <- empty_comparison
  summary_metrics <- data.table(
    metric = c(
      "gate_status",
      "gate_tolerance_pct",
      "gate_reason",
      "detail_file",
      "reference_file",
      "reference_vintage",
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
    ),
    value = c(
      "open_unvalidated",
      as.character(tolerance_pct),
      "reference headline series file not found",
      detail_file,
      reference_file,
      "none",
      as.character(nrow(detail)),
      "0",
      "0",
      as.character(nrow(detail)),
      "0",
      "0",
      "0",
      "NA",
      "none",
      "NA",
      "0",
      "0",
      "NA"
    )
  )
  fwrite(comparison, "outputs/qa/target_reconciliation.csv")
  fwrite(summary_metrics, "outputs/qa/target_reconciliation_summary.csv")
  cat("Target reconciliation gate: OPEN / UNVALIDATED (reference series missing)\n")
  cat("Wrote outputs/qa/target_reconciliation.csv and target_reconciliation_summary.csv\n")
} else {
  reference <- fread(reference_file)
  required_reference <- c("reference_month", "headline_fob_usd")
  missing_reference <- base::setdiff(required_reference, names(reference))
  if (length(missing_reference)) {
    stop("headline_imports_monthly.csv missing columns: ",
         paste(missing_reference, collapse = ", "))
  }
  if (anyDuplicated(reference$reference_month) ||
      any(!is.finite(reference$headline_fob_usd) |
          reference$headline_fob_usd <= 0)) {
    stop("headline_imports_monthly.csv must have unique months and positive finite headline_fob_usd")
  }

  ref <- reference[, .(
    month = reference_month,
    headline_fob_usd,
    headline_release_date = release_date,
    headline_extraction_method = extraction_method,
    headline_release_title = release_title
  )]
  setorder(ref, month)

  comparison <- merge(
    detail[, .(month, summed_detail_fob_usd = fob_usd)],
    ref,
    by = "month",
    all = FALSE
  )
  setorder(comparison, month)

  detail_without_reference <- base::setdiff(detail$month, reference$reference_month)
  reference_without_detail <- base::setdiff(reference$reference_month, detail$month)

  if (nrow(comparison) == 0L) {
    gate_status <- "open_unvalidated"
    gate_reason <- "no overlapping months between detail and reference"
    comparison <- empty_comparison
  } else {
    comparison[, difference_usd := headline_fob_usd - summed_detail_fob_usd]
    comparison[, relative_diff_pct :=
                 100 * (headline_fob_usd - summed_detail_fob_usd) / summed_detail_fob_usd]
    comparison[, abs_relative_diff_pct := abs(relative_diff_pct)]
    comparison[, tolerance_pct := tolerance_pct]
    comparison[, passes := abs_relative_diff_pct <= tolerance_pct]
    setcolorder(comparison, names(empty_comparison))

    coverage_ok <- length(detail_without_reference) == 0L &&
      length(reference_without_detail) == 0L
    if (all(comparison$passes) && coverage_ok) {
      gate_status <- "pass"
      gate_reason <- "all overlapping months within tolerance and full coverage"
    } else if (!coverage_ok && all(comparison$passes)) {
      gate_status <- "fail_flagged"
      gate_reason <- "reference and detail coverage differ"
    } else {
      gate_status <- "fail_flagged"
      gate_reason <- paste0(
        sum(!comparison$passes), " of ", nrow(comparison),
        " overlapping months exceed ", tolerance_pct, "% tolerance"
      )
    }
  }

  panel_comp <- comparison[month >= "2020-01" & month <= "2026-10"]
  worst <- comparison[which.max(abs_relative_diff_pct)]

  summary_metrics <- data.table(
    metric = c(
      "gate_status",
      "gate_tolerance_pct",
      "gate_reason",
      "detail_file",
      "reference_file",
      "reference_vintage",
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
    ),
    value = as.character(c(
      gate_status,
      tolerance_pct,
      gate_reason,
      detail_file,
      reference_file,
      "first-release headline values parsed from captured PSA detail HTML",
      nrow(detail),
      nrow(reference),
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
    ))
  )

  fwrite(comparison, "outputs/qa/target_reconciliation.csv")
  fwrite(summary_metrics, "outputs/qa/target_reconciliation_summary.csv")

  cat("Target reconciliation gate:", toupper(gate_status), "\n")
  cat("Overlapping months:", nrow(comparison),
      "| passing:", sum(comparison$passes),
      "| failing:", sum(!comparison$passes), "\n")
  if (nrow(comparison)) {
    cat("Max abs relative difference:",
        round(max(comparison$abs_relative_diff_pct), 2), "% at", worst$month, "\n")
  }
  cat("Wrote outputs/qa/target_reconciliation.csv and target_reconciliation_summary.csv\n")

  if (gate_status == "fail_flagged") {
    stop("Target reconciliation gate failed: ", gate_reason)
  }
}
