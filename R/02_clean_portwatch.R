# Clean IMF PortWatch Philippines port activity.
# Primary series: monthly sum of incoming shipment estimate (`import`, metric tons)
# across all 26 Philippine ports. Port calls kept as a secondary series.

suppressPackageStartupMessages(library(data.table))

dir.create("data/processed/port-activity", recursive = TRUE, showWarnings = FALSE)
dir.create("outputs/qa", recursive = TRUE, showWarnings = FALSE)

combined_path <- "data/raw/port-activity/philippines-daily-port-activity-data-and-shipment-estimates.csv"
p <- fread(combined_path)
p[, date := as.IDate(format(date, "%Y-%m-%d", tz = "UTC"))]

# --- Combined-file checks ----------------------------------------------------
n_ports <- uniqueN(p$portid)
n_dates <- uniqueN(p$date)
port_dates <- p[, .N, by = portid]

checks <- data.table(
  metric = c(
    "combined_rows", "n_ports", "n_dates", "min_date", "max_date",
    "duplicate_port_date_rows", "duplicate_port_date_ge1",
    "unbalanced_port_dates", "negative_value_cells", "na_value_cells",
    "import_component_mismatch_rows", "import_component_max_abs_diff_tons"
  ),
  value = c(
    nrow(p), n_ports, n_dates, as.character(min(p$date)), as.character(max(p$date)),
    sum(duplicated(p[, .(portid, date)])), sum(duplicated(p[, .(portid, date)])),
    sum(port_dates$N != n_dates),
    sum(as.matrix(p[, .(portcalls, import, import_container, import_dry_bulk,
                        import_general_cargo, import_roro, import_tanker,
                        export, export_container, export_dry_bulk,
                        export_general_cargo, export_roro, export_tanker)]) < 0,
        na.rm = TRUE),
    sum(is.na(as.matrix(p[, .(portcalls, import, import_container, import_dry_bulk,
                              import_general_cargo, import_roro, import_tanker,
                              export, export_container, export_dry_bulk,
                              export_general_cargo, export_roro, export_tanker)]))),
    sum(p$import != p$import_container + p$import_dry_bulk + p$import_general_cargo +
          p$import_roro + p$import_tanker),
    max(abs(p$import - (p$import_container + p$import_dry_bulk +
                          p$import_general_cargo + p$import_roro + p$import_tanker)))
  )
)
fwrite(checks, "outputs/qa/port_checks.csv")

# --- Per-port file cross-check against the combined file ---------------------
slug_map <- c(
  amlan = "Amlan", bacolod = "Bacolod", balayan = "Balayan",
  batangas = "Batangas City", buco = "Buco", butuan = "Butuan City",
  `cagayan-de-oro` = "Cagayan de Oro", calaca = "Calaca", cebu = "Cebu",
  davao = "Davao", `general-santos` = "General Santos", iligan = "Iligan",
  iloilo = "Iloilo", isabela = "Isabel", `jimenez-osamis` = "Jimenez, Ozamis",
  manila = "Manila", masao = "Masao", `nasipit-port` = "Nasipit Port",
  ormoc = "Ormoc", pagbilao = "Pagbilao",
  `ph-offshore-oil-terminal-1` = "Philippines - Offshore Oil Terminal 1",
  `puerto-princesa` = "Puerto Princesa", `subic-bay` = "Subic Bay",
  surigao = "Surigao City", villanueva = "Villanueva", zamboanga = "Zamboanga"
)

dirs <- c(arrivals = "arrivals-of-ships", incoming = "incoming-shipment")
crosscheck <- list()

for (direction in names(dirs)) {
  dir_path <- file.path("data/raw/port-activity", dirs[[direction]])
  files <- sort(list.files(dir_path, pattern = "[.]csv$", full.names = TRUE))
  slugs <- sub(paste0("-", dirs[[direction]], "[.]csv$"), "", basename(files))

  if (!setequal(slugs, names(slug_map))) {
    stop("Per-port slug set does not match crosswalk in ", direction)
  }

  for (i in seq_along(files)) {
    slug <- slugs[i]
    portname <- unname(slug_map[[slug]])
    pid <- unique(p$portid[p$portname == portname])
    if (length(pid) != 1L) stop("Port lookup failed for ", portname)

    d <- fread(files[i], select = c(1:6))
    setnames(d, c("datetime", "Container", "DryBulk", "GeneralCargo", "Roro", "Tanker"))
    d[, date := as.IDate(substr(datetime, 1, 10))]

    if (direction == "incoming") {
      ref <- p[portid == pid, .(date, Container = import_container,
                                DryBulk = import_dry_bulk,
                                GeneralCargo = import_general_cargo,
                                Roro = import_roro, Tanker = import_tanker)]
    } else {
      ref <- p[portid == pid, .(date, Container = portcalls_container,
                                DryBulk = portcalls_dry_bulk,
                                GeneralCargo = portcalls_general_cargo,
                                Roro = portcalls_roro, Tanker = portcalls_tanker)]
    }

    m <- merge(d, ref, by = "date", suffixes = c(".file", ".combined"), all = TRUE)
    matched <- m$Container.file == m$Container.combined &
      m$DryBulk.file == m$DryBulk.combined &
      m$GeneralCargo.file == m$GeneralCargo.combined &
      m$Roro.file == m$Roro.combined &
      m$Tanker.file == m$Tanker.combined
    matched[is.na(matched)] <- FALSE

    crosscheck[[length(crosscheck) + 1L]] <- data.table(
      direction = direction,
      slug = slug,
      portid = pid,
      portname = portname,
      file_rows = nrow(d),
      combined_rows = nrow(ref),
      merged_rows = nrow(m),
      matched_rows = sum(matched),
      mismatched_rows = sum(!matched)
    )
  }
}

crosscheck <- rbindlist(crosscheck)
fwrite(crosscheck, "outputs/qa/port_crosscheck.csv")

# Exact duplicate per-port files (same MD5), likely a download mix-up.
all_port_files <- list.files("data/raw/port-activity", pattern = "[.]csv$",
                             recursive = TRUE, full.names = TRUE)
md5 <- tools::md5sum(all_port_files)
md5_dt <- data.table(
  file = sub("^data/raw/port-activity/", "", all_port_files),
  md5 = as.character(md5)
)
dup_files <- md5_dt[md5 %in% md5[duplicated(md5)]][order(md5, file)]
fwrite(dup_files, "outputs/qa/port_duplicate_files.csv")

# --- Cleaned daily and monthly outputs --------------------------------------
daily <- p[, .(
  date, year, month, portid, portname,
  portcalls = as.integer(portcalls),
  import_tons = as.numeric(import),
  import_container = as.numeric(import_container),
  import_dry_bulk = as.numeric(import_dry_bulk),
  import_general_cargo = as.numeric(import_general_cargo),
  import_roro = as.numeric(import_roro),
  import_tanker = as.numeric(import_tanker)
)]
setorder(daily, date, portid)
fwrite(daily, "data/processed/port-activity/port_daily_clean.csv")

monthly <- daily[, .(
  import_tons = sum(import_tons),
  portcalls = sum(portcalls),
  n_ports = uniqueN(portid),
  days_observed = uniqueN(date)
), by = .(year, month)][order(year, month)]
monthly[, month := sprintf("%04d-%02d", year, month)]
monthly[, days_in_month := as.integer(lubridate::days_in_month(
  as.Date(paste0(month, "-01"))))]
monthly[, complete_month := days_observed == days_in_month]
monthly <- monthly[, .(month, year, import_tons, portcalls, n_ports,
                       days_observed, days_in_month, complete_month)]
fwrite(monthly, "data/processed/port-activity/port_monthly.csv")

port_list <- daily[, .(
  total_import_tons = sum(import_tons),
  total_portcalls = sum(portcalls),
  zero_import_days = sum(import_tons == 0),
  zero_calls_days = sum(portcalls == 0)
), by = .(portid, portname)][order(-total_import_tons)]
fwrite(port_list, "outputs/qa/port_list.csv")

cat("Port activity cleaned:", nrow(daily), "daily rows;",
    nrow(monthly), "months;", nrow(port_list), "ports\n")
cat("Partial months:", paste(monthly[(complete_month == FALSE), month], collapse = ", "), "\n")
cat("Cross-check mismatched files:\n")
print(crosscheck[mismatched_rows > 0])
cat("Exact duplicate per-port files:\n")
print(dup_files)
