# Plot total imports and port tonnage over the panel period.
# Outputs: outputs/figures/imports_port_levels.png and imports_port_yoy.png.
# Uses total imports and primary port tonnage only; port calls stay QA/secondary.
# Shaded 2020-21 marks the pandemic break; shaded blue marks the test window.

suppressPackageStartupMessages({
  library(data.table)
  library(ggplot2)
})

dir.create("outputs/figures", recursive = TRUE, showWarnings = FALSE)

panel <- fread("data/processed/panel.csv")
required_cols <- c(
  "target_month", "total_fob_usd", "port_tons",
  "total_log_yoy_x100", "port_log_yoy_x100",
  "is_test_window", "is_pandemic", "complete_inputs"
)
missing_cols <- base::setdiff(required_cols, names(panel))
if (length(missing_cols)) {
  stop("panel.csv missing columns: ", paste(missing_cols, collapse = ", "))
}

expected_months <- format(seq(as.Date("2020-01-01"), as.Date("2026-10-01"),
                              by = "month"), "%Y-%m")
setorder(panel, target_month)
if (anyDuplicated(panel$target_month) ||
    !identical(panel$target_month, expected_months)) {
  stop("panel.csv must cover 2020-01 to 2026-10 with no gaps or duplicates")
}
if (sum(panel$is_test_window) != 24L ||
    min(panel$target_month[panel$is_test_window]) != "2024-11" ||
    max(panel$target_month[panel$is_test_window]) != "2026-10") {
  stop("Test window must be 2024-11 to 2026-10 (24 months)")
}
if (any(!is.finite(panel$total_fob_usd) | panel$total_fob_usd <= 0 |
        !is.finite(panel$port_tons) | panel$port_tons < 0 |
        !is.finite(panel$total_log_yoy_x100) |
        !is.finite(panel$port_log_yoy_x100))) {
  stop("panel.csv has missing or invalid plot inputs")
}

panel[, date := as.Date(paste0(target_month, "-01"))]

# Shading periods: exact monthly boundaries.
periods <- data.frame(
  xmin = as.Date(c("2020-01-01", "2024-11-01")),
  xmax = as.Date(c("2022-01-01", "2026-11-01")),
  period = factor(c("Pandemic (2020-21)", "Test window"),
                  levels = c("Pandemic (2020-21)", "Test window"))
)

period_fill <- c("Pandemic (2020-21)" = "#f2b6b6", "Test window" = "#bcd7f0")

base_theme <- theme_minimal(base_size = 11) +
  theme(
    panel.grid.minor = element_blank(),
    plot.caption = element_text(hjust = 0, colour = "grey35"),
    legend.position = "top",
    legend.justification = "left",
    strip.text = element_text(face = "bold", hjust = 0)
  )

shade_layer <- list(
  geom_rect(
    data = periods,
    aes(xmin = xmin, xmax = xmax, ymin = -Inf, ymax = Inf, fill = period),
    inherit.aes = FALSE, alpha = 0.45
  ),
  scale_fill_manual(values = period_fill, name = NULL)
)

# --- Levels: aligned panels, same months, separate y axes -------------------
levels <- rbindlist(list(
  data.table(
    date = panel$date,
    series = "Total imports (USD bn, FOB)",
    value = panel$total_fob_usd / 1e9
  ),
  data.table(
    date = panel$date,
    series = "Port activity (Mt, incoming shipments)",
    value = panel$port_tons / 1e6
  )
))
levels[, series := factor(series, levels = c(
  "Total imports (USD bn, FOB)",
  "Port activity (Mt, incoming shipments)"
))]

p_levels <- ggplot(levels, aes(date, value)) +
  shade_layer +
  geom_line(colour = "#1f4e79", linewidth = 0.6) +
  facet_wrap(~ series, ncol = 1, scales = "free_y") +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y",
               expand = expansion(mult = 0.01)) +
  labs(
    title = "Philippine merchandise imports and port activity, 2020-2026",
    x = NULL,
    y = NULL,
    caption = paste0(
      "Sources: PSA monthly merchandise imports (USD FOB); IMF PortWatch combined ",
      "26-port incoming shipment estimate (metric tons).\n",
      "Pink: 2020-21 pandemic period. Blue: test window (2024-11 to 2026-10). ",
      "All 82 panel months are plotted."
    )
  ) +
  base_theme

ggsave("outputs/figures/imports_port_levels.png", p_levels,
       width = 9, height = 6, dpi = 300)

# --- YoY: both series on shared percent axis --------------------------------
yoy <- rbindlist(list(
  data.table(
    date = panel$date,
    series = "Total imports",
    value = panel$total_log_yoy_x100
  ),
  data.table(
    date = panel$date,
    series = "Port activity",
    value = panel$port_log_yoy_x100
  )
))
yoy[, series := factor(series, levels = c("Total imports", "Port activity"))]

p_yoy <- ggplot(yoy, aes(date, value, colour = series)) +
  shade_layer +
  geom_hline(yintercept = 0, colour = "grey45", linewidth = 0.35) +
  geom_line(linewidth = 0.55) +
  scale_colour_manual(
    values = c("Total imports" = "#1f4e79", "Port activity" = "#c55a11"),
    name = NULL
  ) +
  scale_x_date(date_breaks = "1 year", date_labels = "%Y",
               expand = expansion(mult = 0.01)) +
  labs(
    title = "Log year-on-year growth: imports and port activity",
    subtitle = "Both series on a shared percentage-point axis (100 x log change from 12 months earlier)",
    x = NULL,
    y = "Log YoY growth, percentage points",
    caption = paste0(
      "Sources: PSA monthly merchandise imports (USD FOB); IMF PortWatch combined ",
      "26-port incoming shipment estimate (metric tons).\n",
      "Pink: 2020-21 pandemic period. Blue: test window (2024-11 to 2026-10). ",
      "Extreme 2020-21 values are base effects and are retained."
    )
  ) +
  base_theme +
  theme(panel.grid.minor = element_blank())

ggsave("outputs/figures/imports_port_yoy.png", p_yoy,
       width = 9, height = 5.5, dpi = 300)

cat("Wrote outputs/figures/imports_port_levels.png\n")
cat("Wrote outputs/figures/imports_port_yoy.png\n")
