# Clean PSA monthly import CSVs into monthly totals and fuel-excluded series.
# Fuel definition: PSCC chapter 27 (Mineral fuels, lubricants and related materials).

suppressPackageStartupMessages(library(data.table))

dir.create("data/processed/ph-import-data", recursive = TRUE, showWarnings = FALSE)
dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

raw_dir <- "data/raw/ph-import-data"
files <- sort(list.files(raw_dir, pattern = "[.]csv$", full.names = TRUE))

parse_num <- function(x) {
  x <- gsub(",", "", trimws(as.character(x)))
  x[!nzchar(x)] <- NA_character_
  as.numeric(x)
}

read_import_csv <- function(f) {
  lines <- readLines(f, n = 10, warn = FALSE)
  hdr <- grep("TRADE FLOW", lines, fixed = TRUE)[1]
  if (is.na(hdr)) stop("No header line found in ", f)

  pscc_version <- regmatches(lines[hdr], regexpr("PSCC[0-9]{4}", lines[hdr]))
  expected_year <- as.integer(regmatches(basename(f), regexpr("20[0-9]{2}", basename(f))))

  d <- fread(
    f,
    skip = hdr - 1,
    select = c(1:5, 7, 10:12),
    colClasses = list(character = c(1, 4, 5, 7, 10, 11, 12)),
    na.strings = c("", "NA"),
    showProgress = FALSE
  )
  setnames(d, c("flow", "year", "month", "code", "description",
                "country_code", "fob", "insurance", "freight"))

  rows_read <- nrow(d)
  d[, `:=`(
    flow = trimws(as.character(flow)),
    code = trimws(as.character(code)),
    description = trimws(as.character(description)),
    country_code = trimws(as.character(country_code)),
    year = suppressWarnings(as.integer(as.character(year))),
    month = suppressWarnings(as.integer(as.character(month)))
  )]
  d[year < 100, year := year + 2000L]
  d[, `:=`(fob = parse_num(fob),
           insurance = parse_num(insurance),
           freight = parse_num(freight))]

  # Drop trailing blank rows and any non-import trade flows.
  non_blank <- d[!is.na(year) & !is.na(month) & nzchar(code) & !is.na(fob)]
  data_rows <- non_blank[flow == "M"]
  blank_rows <- rows_read - nrow(non_blank)
  non_import_rows <- nrow(non_blank) - nrow(data_rows)

  if (any(data_rows$year != expected_year)) {
    stop("Year mismatch in ", basename(f))
  }
  if (any(!data_rows$month %in% 1:12)) {
    stop("Invalid month in ", basename(f))
  }

  spellings <- unique(tolower(data_rows$flow))
  if (!identical(spellings, "m")) {
    stop("Unexpected trade flow values in ", basename(f), ": ",
         paste(spellings, collapse = ", "))
  }

  data_rows[, `:=`(pscc_version = pscc_version, source_file = basename(f),
                   fuel = substr(code, 1, 2) == "27")]
  list(
    data = data_rows,
    qa = data.table(
      source_file = basename(f),
      expected_year = expected_year,
      pscc_version = pscc_version,
      rows_read = rows_read,
      data_rows = nrow(data_rows),
      blank_rows = blank_rows,
      non_import_rows = non_import_rows,
      duplicate_rows = sum(duplicated(data_rows, by = c("year", "month", "code", "country_code"))),
      negative_fob_rows = sum(data_rows$fob < 0, na.rm = TRUE)
    )
  )
}

parts <- lapply(files, read_import_csv)
rows <- rbindlist(lapply(parts, `[[`, "data"))
qa <- rbindlist(lapply(parts, `[[`, "qa"))

# Coverage check per file.
coverage <- rows[, .(months_present = uniqueN(month)), by = .(expected_year = year)]
qa <- merge(qa, coverage, by = "expected_year", all.x = TRUE)
qa[, expected_months := ifelse(expected_year == 2026L, 10L, 12L)]
qa[, missing_months := expected_months - months_present]
qa[, total_fob_usd := rows[, sum(fob), by = year][match(qa$expected_year, year), V1]]

fwrite(qa, "outputs/qa/import_checks.csv")

# Monthly totals (USD; PSA table notes give value in US dollars).
monthly <- rows[, .(
  fob_usd = sum(fob),
  insurance_usd = sum(insurance),
  freight_usd = sum(freight)
), by = .(year, month)][order(year, month)]
monthly[, `:=`(
  month_num = month,
  cif_usd = fob_usd + insurance_usd + freight_usd
)]
monthly[, month := sprintf("%04d-%02d", year, month_num)]
monthly <- monthly[, .(month, year, fob_usd, insurance_usd, freight_usd, cif_usd)]
fwrite(monthly, "data/processed/ph-import-data/imports_monthly.csv")

# Fuel / non-fuel split using chapter 27 only.
fuel_monthly <- rows[, .(
  total_fob_usd = sum(fob),
  fuel_fob_usd = sum(fob[fuel]),
  nonfuel_fob_usd = sum(fob[!fuel])
), by = .(year, month)][order(year, month)]
fuel_monthly[, `:=`(
  month = sprintf("%04d-%02d", year, month),
  fuel_share = fuel_fob_usd / total_fob_usd
)]
fuel_monthly <- fuel_monthly[, .(month, year, total_fob_usd, fuel_fob_usd, nonfuel_fob_usd, fuel_share)]
fwrite(fuel_monthly, "data/processed/ph-import-data/imports_fuel_monthly.csv")

# Chapter 27 code bridge table: shows the codes actually present in each PSCC vintage.
fuel_map <- rows[(fuel), .(
  rows = .N,
  fob_usd = sum(fob),
  description = paste(unique(description), collapse = " / ")
), by = .(pscc_version, year, code)]
setorder(fuel_map, year, code)
fwrite(fuel_map, "outputs/fuel_code_map.csv")

cat("Imports cleaned:", nrow(monthly), "months,",
    format(min(rows$year), nsmall = 0), "to", max(rows$year), "\n")
cat("Fuel code map rows:", nrow(fuel_map), "\n")
print(qa[, .(expected_year, pscc_version, data_rows, blank_rows, missing_months,
             duplicate_rows, negative_fob_rows)])
