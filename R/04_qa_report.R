# Assemble the data-cleaning QA report from processed outputs and check tables.

suppressPackageStartupMessages({
  library(data.table)
  library(knitr)
})

dir.create("outputs", showWarnings = FALSE)

import_checks <- fread("outputs/qa/import_checks.csv")
port_checks <- fread("outputs/qa/port_checks.csv")
port_crosscheck <- fread("outputs/qa/port_crosscheck.csv")
port_dups <- fread("outputs/qa/port_duplicate_files.csv")
port_list <- fread("outputs/qa/port_list.csv")
brent_checks <- fread("outputs/qa/brent_checks.csv")
brent_annual <- fread("outputs/qa/brent_annual_crosscheck.csv")
fuel_map <- fread("outputs/fuel_code_map.csv")
fuel_monthly <- fread("data/processed/ph-import-data/imports_fuel_monthly.csv")
imports_monthly <- fread("data/processed/ph-import-data/imports_monthly.csv")
port_monthly <- fread("data/processed/port-activity/port_monthly.csv")
brent_monthly <- fread("data/processed/brent-crude-history/brent_monthly.csv")
release_events <- fread("data/processed/ph-import-data/psa-monthly-releases/release_events.csv")
release_monthly <- fread("data/processed/ph-import-data/psa-monthly-releases/release_dates_monthly.csv")
panel_checks <- fread("outputs/qa/panel_checks.csv")
panel_vals <- setNames(panel_checks$value, panel_checks$metric)
recon_summary <- fread("outputs/qa/target_reconciliation_summary.csv")
recon <- fread("outputs/qa/target_reconciliation.csv")
recon_latest_summary <- fread("outputs/qa/target_reconciliation_latest_summary.csv")
recon_latest <- fread("outputs/qa/target_reconciliation_latest.csv")
recon_vals <- setNames(recon_summary$value, recon_summary$metric)
recon_latest_vals <- setNames(recon_latest_summary$value, recon_latest_summary$metric)

recon_by_year <- function(d) {
  if (nrow(d) == 0L) return(data.table(
    year = character(), months = integer(), passing = integer(),
    failing = integer(), max_abs_relative_diff_pct = numeric(),
    median_relative_diff_pct = numeric()
  ))
  d[, year := substr(month, 1, 4)]
  d[, .(
    months = .N,
    passing = sum(passes),
    failing = sum(!passes),
    max_abs_relative_diff_pct = round(max(abs_relative_diff_pct), 4),
    median_relative_diff_pct = round(median(relative_diff_pct), 4)
  ), by = year][order(year)]
}

md_table <- function(x) {
  paste(knitr::kable(x, format = "pipe"), collapse = "\n")
}

# Yearly import and fuel summary.
annual <- fuel_monthly[, .(
  months = .N,
  fob_billions = sum(total_fob_usd) / 1e9,
  fuel_billions = sum(fuel_fob_usd) / 1e9,
  nonfuel_billions = sum(nonfuel_fob_usd) / 1e9,
  fuel_share_pct = 100 * sum(fuel_fob_usd) / sum(total_fob_usd)
), by = year][order(year)]
annual[, `:=`(
  fob_billions = round(fob_billions, 2),
  fuel_billions = round(fuel_billions, 2),
  nonfuel_billions = round(nonfuel_billions, 2),
  fuel_share_pct = round(fuel_share_pct, 1)
)]

# Fuel-map codes per PSCC vintage.
fuel_codes <- fuel_map[, .(
  years = paste(sort(unique(year)), collapse = ", "),
  fuel_codes = uniqueN(code),
  fuel_rows = sum(rows)
), by = .(pscc_version, year)][, .(
  years = paste(unique(years), collapse = "; "),
  fuel_codes_max_annual = max(fuel_codes),
  fuel_detail_rows = sum(fuel_rows)
), by = pscc_version][order(pscc_version)]

# Import validation table.
import_table <- import_checks[, .(
  year = expected_year,
  pscc = pscc_version,
  data_rows,
  blank_rows,
  missing_months,
  duplicate_rows,
  negative_fob_rows
)]

# Port checks as a wide-ish metric table.
port_check_table <- port_checks
port_check_table[, value := as.character(value)]

crosscheck_bad <- port_crosscheck[mismatched_rows > 0]
crosscheck_summary <- data.table(
  direction = c("arrivals", "incoming"),
  files_checked = port_crosscheck[, .N, by = direction][match(c("arrivals", "incoming"), direction), N],
  exact_matching_files = port_crosscheck[matched_rows == merged_rows, .N, by = direction][match(c("arrivals", "incoming"), direction), N],
  mismatched_files = port_crosscheck[mismatched_rows > 0, .N, by = direction][match(c("arrivals", "incoming"), direction), N]
)

# Brent checks as a simple table.
brent_table <- brent_checks

# PSA monthly release-date checks.
release_series_table <- release_events[, .(
  events = .N,
  first_release_date = min(release_date),
  last_release_date = max(release_date)
), by = release_series][order(release_series)]
release_lag <- summary(as.integer(release_events$lag_days))
release_checks <- data.table(
  metric = c(
    "events",
    "monthly_target_rows",
    "monthly_target_first",
    "monthly_target_last",
    "unique_reference_months",
    "weekday_mismatches",
    "listing_detail_disagreements",
    "releases_on_or_before_month_end",
    "duplicate_reference_months",
    "min_lag_days",
    "median_lag_days",
    "max_lag_days"
  ),
  value = c(
    nrow(release_events),
    nrow(release_monthly),
    min(release_monthly$reference_month),
    max(release_monthly$reference_month),
    uniqueN(release_events$reference_month),
    sum(!release_events$weekday_matches),
    sum(!release_events$listing_detail_agree),
    sum(release_events$release_date <= release_events$reference_month_end),
    sum(duplicated(release_events$reference_month)),
    as.integer(release_lag[["Min."]]),
    as.integer(release_lag[["Median"]]),
    as.integer(release_lag[["Max."]])
  )
)

report <- c(
  "# Data-cleaning QA report",
  "",
  "Prepared: 2026-12-28; updated 2027-01-01 after target reconciliation review fixes. Scope: clean and date the raw inputs for the Philippine import nowcast (Sprint 1 work item, 30 Dec – 2 Jan), then build and check `data/processed/panel.csv`.",
  "",
  "## Locked decisions",
  "",
  "- **Imports target:** PSA monthly merchandise import value in USD FOB. Insurance and freight retained separately, so CIF can be constructed if needed.",
  "- **Fuel-excluded target:** PSCC chapter 27 only (Mineral fuels, lubricants and related materials), applied to every classification vintage.",
  "- **Port activity:** all 26 Philippines ports in the IMF PortWatch combined file; primary series is the monthly sum of daily incoming shipment estimate (`import`, metric tons). No container-type split.",
  "- **Price control:** FRED `MCOILBRENTEU` (Europe Brent Spot Price FOB, monthly average, USD/barrel) as primary; EIA annual series used as a cross-check only.",
  "- **Raw source of record for ports:** the combined HDX PortWatch file. Per-port downloads are a cross-check.",
  "",
  "## Processed outputs",
  "",
  "| File | Contents |",
  "|---|---|",
  "| `data/processed/ph-import-data/imports_monthly.csv` | 94 months, 2019-01 to 2026-10: FOB, insurance, freight, CIF (USD) |",
  "| `data/processed/ph-import-data/imports_fuel_monthly.csv` | 94 months: total FOB, fuel (chapter 27) FOB, nonfuel FOB, fuel share |",
  "| `data/processed/port-activity/port_daily_clean.csv` | 75,634 port × day rows: port calls, incoming shipment tons, and import category components |",
  "| `data/processed/port-activity/port_monthly.csv` | 96 months: all-port import tons, port calls, coverage flags |",
  "| `data/processed/brent-crude-history/brent_monthly.csv` | 475 months, 1987-05 to 2026-11: Brent USD/barrel |",
  "| `data/processed/ph-import-data/psa-monthly-releases/release_events.csv` | 97 PSA monthly trade release events, 2019-01-10 to 2026-12-29 |",
  "| `data/processed/ph-import-data/psa-monthly-releases/release_dates_monthly.csv` | 94 reference months, 2019-01 to 2026-10: first release disclosing monthly total imports |",
  "| `data/processed/ph-import-data/psa-monthly-releases/headline_imports_monthly.csv` | 94 months, 2019-01 to 2026-10: first-release headline total imports in USD |",
  "| `data/processed/ph-import-data/psa-monthly-releases/headline_imports_latest_monthly.csv` | 94 months, 2019-01 to 2026-10: latest captured published total imports in USD (diagnostic reference) |",
  "| `outputs/fuel_code_map.csv` | Chapter 27 codes seen in each PSCC vintage with row counts and FOB totals |",
  "| `data/processed/panel.csv` | 82 target months, 2020-01 to 2026-10: keys, targets, lagged imports, Brent, port activity, and flags |",
  "",
  "## 1. PSA imports (8 CSVs, 2019–Oct 2026)",
  "",
  "Parsing handled BOM headers, embedded-newline headers, the two title rows and `YEAR = 26` in the 2026 file, comma-formatted numbers, and trailing blank rows. Only trade flow `M` was retained; all files already contain imports only.",
  "",
  md_table(import_table),
  "",
  "**Checks:** no duplicate `year × month × commodity code × country code` rows; no negative FOB values; 94 expected months present with no gaps; 2026 covers January–October only (preliminary). Blank rows are trailing CSV padding, not data.",
  "",
  "**Units:** file title for 2026 reads `(VALUE IN US DOLLARS)`; values match published magnitudes in single US dollars. Units noted in `data/MANIFEST.md` for all years.",
  "",
  "### Fuel mapping (chapter 27 only)",
  "",
  "PSCC classification changes across files (2015, 2019, 2022), but chapter 27 is the same top-level category in all three. Fuel is flagged by commodity code prefix `27`, so no cross-vintage numeric crosswalk is needed. Every chapter 27 code actually present, its description, row count and FOB total is recorded in `outputs/fuel_code_map.csv`.",
  "",
  md_table(fuel_codes),
  "",
  "### Annual import totals and fuel share",
  "",
  md_table(annual),
  "",
  "Fuel share moves plausibly with oil prices: dip in 2020, rise in 2022–2024, easing in 2025. Classification switch years (2020→2021, 2023→2024) do not show an implausible discrete jump.",
  "",
  "## 2. IMF PortWatch port activity",
  "",
  "### Combined file checks",
  "",
  md_table(port_check_table),
  "",
  "The combined file is balanced: 26 ports × 2,909 days from 2019-01-01 to 2026-12-18, no missing dates, no duplicates, no negative or NA values. `import` differs from the sum of its category components by at most 4 tons on some days, consistent with independent rounding; the clean total uses `import`.",
  "",
  "### Per-port file cross-check",
  "",
  md_table(crosscheck_summary),
  "",
  "**Issue found:** the two Balayan per-port files (`arrivals-of-ships/balayan-arrivals-of-ships.csv` and `incoming-shipment/balayan-incoming-shipment.csv`) are byte-identical to the Masao files (same MD5) and contain Masao's values, not Balayan's. Details:",
  "",
  md_table(port_dups),
  "",
  "Affected rows from the per-port cross-check:",
  "",
  md_table(crosscheck_bad),
  "",
  "The other 25 per-port file pairs match the combined file exactly for all 2,909 days. **Resolution:** use the combined HDX file for all 26 ports, including Balayan. Re-download Balayan's per-port files only if per-port detail is needed; the primary aggregate is unaffected because it comes from the combined file.",
  "",
  "### Port list (all 26 ports included)",
  "",
  md_table(port_list),
  "",
  "### Monthly coverage",
  "",
  sprintf("`port_monthly.csv` has %d months (%s to %s). Only %s is partial: %d of %d days observed (data ends 2026-12-18). Mark or exclude this partial month when building the nowcast panel.",
          nrow(port_monthly), min(port_monthly$month), max(port_monthly$month),
          paste(port_monthly[complete_month == FALSE, month], collapse = ", "),
          port_monthly[complete_month == FALSE, days_observed][1],
          port_monthly[complete_month == FALSE, days_in_month][1]),
  "",
  "## 3. Brent price control",
  "",
  md_table(brent_table),
  "",
  "FRED `MCOILBRENTEU` is complete from 1987-05 to 2026-11 with no gaps or duplicates. It ends in November 2026, so no partial-month observation enters the cleaned series. EIA annual values are within 0.28 USD of the annual mean of the FRED monthly series (mean absolute difference 0.07 USD across 39 overlapping years), confirming the series align. Macrotrends files remain raw provenance only; their partial 2026-12 value is not used.",
  "",
  "## 4. PSA monthly trade release dates",
  "",
  "Captured 10 listing pages and 97 detail pages from the PSA monthly export-import listing with a headful Chrome session. Listing and detail dates agree for every event; the detail page `<time datetime>` date part is used after cross-checking displayed date and weekday.",
  "",
  md_table(release_checks),
  "",
  "Release series:",
  "",
  md_table(release_series_table),
  "",
  "All 97 releases disclose monthly total imports, exports, and total external trade. Title variants are `Highlights of the Philippine Export and Import Statistics` (2019–2024) and `International Merchandise Trade Statistics of the Philippines` (2025–2026). Each reference month has exactly one combined release; `release_dates_monthly.csv` selects it as the earliest import-disclosing release. Every release falls after its reference month end; lag ranges from 24 to 43 days. The reference-date window also captures releases for November 2018–December 2018 and November 2026, which lie outside the 94-month target panel.",
  "",
  "A separate seasonally adjusted IMTS release stream exists at `/statistics/seasonally-adjusted-export-and-import`. It publishes adjusted values, not the unadjusted monthly total imports target, and is not included in `release_events.csv`.",
  "",
  "Rerun check on 2026-12-29: a second full capture to a temporary directory parsed to 97 events with 0 changed release dates, titles, reference numbers, flags, or monthly first-release dates. Accepted snapshot unchanged.",
  "",
  "## 5. Monthly nowcast panel",
  "",
  "`R/05_build_panel.R` builds `data/processed/panel.csv` from processed imports, fuel totals, the PSA monthly release calendar, port monthly activity, and Brent. One row per target month `m` covers `2020-01` to `2026-10` (82 rows). Keys are `target_month`, `release_date`, `nowcast_date = release_date(m) - 1 day`, and `release_lag_days`. Timing checks join on actual release dates and assert that the last month published by each nowcast date equals `m-1`; leakage and ordering violations are zero.",
  "",
  md_table(panel_checks),
  "",
  sprintf("`complete_inputs` is true for %s of %s target months; incomplete month(s): %s. The test window has %s months; excluded test months under `is_test_window & complete_inputs`: %s, leaving %s common evaluation months.",
          panel_vals[["complete_inputs_true"]], panel_vals[["panel_rows"]],
          panel_vals[["incomplete_target_months"]],
          panel_vals[["test_window_months"]],
          panel_vals[["excluded_test_window_months"]],
          panel_vals[["common_evaluation_months"]]),
  "",
  "The `2020-01` row has `complete_inputs = FALSE` because lagged log and simple YoY growth for `2019-12` require `2018-12`, outside imports and port coverage starting `2019-01`. Missing values are not imputed or zero-filled. The test window is unaffected.",
  "",
  "## 6. Target reconciliation",
  "",
  "`R/07_reconcile_target.R` compares latest-vintage summed monthly import detail (`imports_monthly.csv`) against two PSA total-import references. The locked gate uses first-release headline totals (`headline_imports_monthly.csv`) and a fixed 0.5% absolute relative tolerance with identical month coverage. The separate diagnostic uses the latest captured published total imports per month (`headline_imports_latest_monthly.csv`); it does not replace the locked gate.",
  "",
  sprintf("**Locked first-release gate:** `%s` (%s of %s overlapping months pass; gate reason: %s). `difference_usd = headline_fob_usd - summed_detail_fob_usd`, so a negative value means summed detail exceeds the published headline; `relative_diff_pct` divides by summed detail. At least one gate status other than `pass` exits non-zero after writing outputs.",
          recon_vals[["gate_status"]], recon_vals[["passing_months"]],
          recon_vals[["overlapping_months"]], recon_vals[["gate_reason"]]),
  "",
  md_table(recon_summary),
  "",
  "Month-level gate results by year:",
  "",
  md_table(recon_by_year(copy(recon))),
  "",
  sprintf("**Latest-total diagnostic:** `%s` (%s of %s overlapping months pass; reason: %s). This mixed-vintage check is diagnostic only and does not close the locked gate.",
          recon_latest_vals[["diagnostic_status"]], recon_latest_vals[["passing_months"]],
          recon_latest_vals[["overlapping_months"]], recon_latest_vals[["diagnostic_reason"]]),
  "",
  md_table(recon_latest_summary),
  "",
  "Month-level diagnostic results by year:",
  "",
  md_table(recon_by_year(copy(recon_latest))),
  "",
  "The comparison basis is mixed vintage: detail comes from the latest downloaded OpenStat yearly files, while the gate reference comes from first-release release pages. Revision and scope differences can exceed 0.5%, so a `fail_flagged` gate result can reflect vintage mismatch rather than an invalid target series. The latest-total diagnostic partly isolates this by using revised total-import levels restated in later captured releases, but older releases do not restate prior-year levels and recent months are not fully re-published in captured pages.",
  "",
  "## 7. Open caveats before the panel freeze",
  "",
  sprintf("- **Target validation:** the locked first-release reconciliation gate is `%s`, so the summed-detail target remains unvalidated and the panel is not frozen. The latest-total diagnostic is `%s` (%s of %s months pass) and is diagnostic only; it cannot by itself close the gate.",
          recon_vals[["gate_status"]], recon_latest_vals[["diagnostic_status"]],
          recon_latest_vals[["passing_months"]], recon_latest_vals[["overlapping_months"]]),
  "- **First panel month incomplete:** `2020-01` lacks lagged YoY growth inputs because source coverage starts `2019-01`; training rows start `2020-02` without imputation.",
  "- **2026 is preliminary** through October; expect revisions.",
  "- **2026-12 is partial in PortWatch** (18 days).",
  "- **Balayan per-port files are mis-downloaded** (duplicate of Masao); combined file is canonical.",
  "- **PortWatch revisions** remain a stated exception to the real-time information rule in the brief.",
  "- **Fuel mapping** is chapter 27 only; broader definitions (for example fuel-related chemicals) are intentionally excluded."
)

writeLines(report, "outputs/qa_report.md")
cat("Wrote outputs/qa_report.md\n")
