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

report <- c(
  "# Data-cleaning QA report",
  "",
  "Prepared: 2026-12-28. Scope: clean and date the raw inputs for the Philippine import nowcast (Sprint 1 work item, 30 Dec – 2 Jan). The monthly nowcast panel is built later.",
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
  "| `outputs/fuel_code_map.csv` | Chapter 27 codes seen in each PSCC vintage with row counts and FOB totals |",
  "",
  "## 1. PSA imports (8 CSVs, 2019–Oct 2026)",
  "",
  "Parsing handled BOM headers, embedded-newline headers, the two title rows and `YEAR = 26` in the 2026 file, comma-formatted numbers, and trailing blank rows. Only trade flow `M` was retained; all files already contain imports only.",
  "",
  md_table(import_table),
  "",
  "**Checks:** no duplicate `year × month × commodity code × country code` rows; no negative FOB values; 94 expected months present with no gaps; 2026 covers January–October only (preliminary). Blank rows are trailing CSV padding, not data.",
  "",
  "**Units:** file title for 2026 reads `(VALUE IN US DOLLARS)`; values match published magnitudes in single US dollars. Units noted in `data/raw/MANIFEST.md` for all years.",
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
  "## 4. Open caveats before the panel freeze",
  "",
  "- **Published-total validation:** summed monthly detail has not been checked against official PSA published headline monthly totals (no reference series in repo; OpenStat API blocked). Add one external check if available.",
  "- **2026 is preliminary** through October; expect revisions.",
  "- **2026-12 is partial in PortWatch** (18 days).",
  "- **Balayan per-port files are mis-downloaded** (duplicate of Masao); combined file is canonical.",
  "- **PortWatch revisions** remain a stated exception to the real-time information rule in the brief.",
  "- **Fuel mapping** is chapter 27 only; broader definitions (for example fuel-related chemicals) are intentionally excluded."
)

writeLines(report, "outputs/qa_report.md")
cat("Wrote outputs/qa_report.md\n")
