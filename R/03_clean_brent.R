# Clean Brent crude price control.
# Primary series: FRED MCOILBRENTEU monthly Europe Brent Spot Price FOB (USD/barrel).
# EIA annual Europe Brent Spot Price FOB is used as an annual cross-check.

suppressPackageStartupMessages(library(data.table))

dir.create("data/processed/brent-crude-history", recursive = TRUE, showWarnings = FALSE)
dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

# --- FRED monthly primary ----------------------------------------------------
fred <- fread("data/raw/brent-crude-history/fred_MCOILBRENTEU.csv")
setnames(fred, c("observation_date", "MCOILBRENTEU"), c("date", "brent_usd"))
fred[, date := as.IDate(date)]
fred[, month := sprintf("%04d-%02d", year(date), month(date))]
fred[, brent_usd := as.numeric(brent_usd)]

fred_dup <- sum(duplicated(fred$month))
expected <- seq(as.Date(paste0(min(fred$month), "-01")),
                as.Date(paste0(max(fred$month), "-01")), by = "month")
expected_months <- format(expected, "%Y-%m")
fred_missing <- setdiff(expected_months, fred$month)

brent_monthly <- fred[, .(month, brent_usd, source = "FRED MCOILBRENTEU")]
setorder(brent_monthly, month)
fwrite(brent_monthly, "data/processed/brent-crude-history/brent_monthly.csv")

# --- EIA annual cross-check --------------------------------------------------
eia_file <- "data/raw/brent-crude-history/eia_Europe_Brent_Spot_Price_FOB.csv"
eia_lines <- readLines(eia_file, n = 20, warn = FALSE)
eia_hdr <- grep("^Year,", eia_lines)[1]
eia <- fread(eia_file, skip = eia_hdr - 1)
setnames(eia, 1:2, c("year", "eia_brent_usd"))
eia[, `:=`(year = as.integer(year), eia_brent_usd = as.numeric(eia_brent_usd))]

fred_annual <- fred[, .(fred_monthly_mean_usd = mean(brent_usd, na.rm = TRUE)),
                    by = .(year = year(date))]
annual_check <- merge(fred_annual, eia, by = "year")
annual_check[, diff_usd := fred_monthly_mean_usd - eia_brent_usd]
fwrite(annual_check, "outputs/qa/brent_annual_crosscheck.csv")

checks <- data.table(
  metric = c(
    "fred_rows", "fred_first_month", "fred_last_month", "fred_expected_months",
    "fred_missing_months", "fred_duplicate_months", "fred_na_values",
    "eia_annual_rows", "eia_first_year", "eia_last_year",
    "overlap_years", "max_abs_annual_diff_usd", "mean_abs_annual_diff_usd"
  ),
  value = c(
    nrow(fred), min(fred$month), max(fred$month), length(expected_months),
    length(fred_missing), fred_dup, sum(is.na(fred$brent_usd)),
    nrow(eia), min(eia$year), max(eia$year),
    nrow(annual_check),
    round(max(abs(annual_check$diff_usd)), 4),
    round(mean(abs(annual_check$diff_usd)), 4)
  )
)
fwrite(checks, "outputs/qa/brent_checks.csv")

cat("Brent monthly rows:", nrow(brent_monthly),
    "from", min(brent_monthly$month), "to", max(brent_monthly$month), "\n")
cat("Missing months:", length(fred_missing), "\n")
cat("EIA annual overlap years:", nrow(annual_check),
    "max abs diff:", round(max(abs(annual_check$diff_usd)), 3), "\n")
