# Helper functions for the dashboard. Shiny loads everything in app/R/
# automatically, so app.R can use these directly.

STATUS_LEVELS <- c("Low", "Normal", "High", "Very high", "Unknown")

STATUS_COLOURS <- c(
  "Low"       = "#8c96a8",
  "Normal"    = "#2a9d8f",
  "High"      = "#e9a23b",
  "Very high" = "#d1495b",
  "Unknown"   = "#bbbbbb"
)

TREND_ARROWS <- c(Rising = "↑", Falling = "↓", Steady = "→", Unknown = "")

find_database <- function() {
  path <- Sys.getenv("RIVERS_DB")
  if (nzchar(path)) return(path)
  paths <- file.path("..", "data", c("rivers.sqlite", "demo.sqlite"))
  paths[file.exists(paths)][1]
}

source_notice <- function(path, archived = Sys.getenv("RIVERS_ARCHIVED") == "1") {
  if (basename(path) == "demo.sqlite") return("Synthetic demonstration · Simulated readings")
  if (archived || basename(path) == "snapshot.sqlite") return("Archived SEPA snapshot · No live updates")
  "SEPA observations · Stored locally"
}

with_db <- function(path, f) {
  con <- DBI::dbConnect(RSQLite::SQLite(), path, flags = RSQLite::SQLITE_RO)
  on.exit(DBI::dbDisconnect(con))
  f(con)
}

get_latest_status <- function(path) {
  with_db(path, function(con) {
    DBI::dbGetQuery(con, "SELECT * FROM latest_status ORDER BY catchment_name, station_name")
  }) |>
    dplyr::mutate(
      status = factor(status, levels = STATUS_LEVELS),
      time   = as.POSIXct(timestamp_utc, tz = "UTC"),
      arrow  = unname(TREND_ARROWS[trend])
    )
}

get_readings <- function(path, station_no, days) {
  with_db(path, function(con) {
    DBI::dbGetQuery(
      con,
      "SELECT r.timestamp_utc, r.level, r.quality_code
         FROM readings_clean r
        WHERE r.station_no = ?
          AND r.timestamp_utc >= datetime(
                (SELECT MAX(timestamp_utc) FROM readings_clean WHERE station_no = ?),
                '-' || ? || ' days')
        ORDER BY r.timestamp_utc",
      params = list(station_no, station_no, as.integer(days))
    )
  }) |>
    dplyr::mutate(time = as.POSIXct(timestamp_utc, tz = "UTC"))
}

get_last_run <- function(path) {
  with_db(path, function(con) {
    DBI::dbGetQuery(con, "SELECT run_at, status FROM fetch_log ORDER BY run_id DESC LIMIT 1")
  })
}

get_station_count <- function(path, catchment = "All") {
  with_db(path, function(con) {
    if (is.null(catchment) || catchment == "All") {
      DBI::dbGetQuery(con, "SELECT count(*) AS n FROM stations")$n[[1]]
    } else {
      DBI::dbGetQuery(con, "SELECT count(*) AS n FROM stations WHERE catchment_name = ?", params = list(catchment))$n[[1]]
    }
  })
}

coverage_message <- function(readings, days) {
  if (nrow(readings) == 0) return("No readings available for this station.")
  span <- as.numeric(difftime(max(readings$time), min(readings$time), units = "hours"))
  paste0(sprintf("Available: %s to %s UTC (%.1f hours). ",
                 format(min(readings$time), "%d %b %Y %H:%M", tz = "UTC"),
                 format(max(readings$time), "%d %b %Y %H:%M", tz = "UTC"), span),
         if (span < days * 24 - 0.5) "Coverage is shorter than requested; gaps may also occur." else "")
}

freshness_message <- function(time, now = Sys.time()) {
  if (length(time) == 0 || is.na(time)) return("No observation available.")
  age <- as.numeric(difftime(now, time, units = "hours"))
  if (age > 3) sprintf("Warning: this station's latest observation is %.1f hours old.", age)
  else "Observation is at most 3 hours old."
}

# Plain-English summary for the selected station
describe_station <- function(row) {
  if (nrow(row) == 0) return("")
  pct <- if (is.na(row$pct_typical_range)) "" else
    sprintf(" (%s%% of its typical annual range)", row$pct_typical_range)
  movement <- if (is.na(row$change_3h)) "without a 3-hour comparison" else
    sprintf("%s (%+d mm in 3 h)", tolower(row$trend), round(1000 * row$change_3h))
  sprintf(
    "%s is at %.2f m%s and is %s. Status: %s. Median annual minimum: %s m; maximum: %s m.",
    row$station_name, row$level, pct, movement, row$status,
    ifelse(is.na(row$median_annual_min), "unavailable", sprintf("%.2f", row$median_annual_min)),
    ifelse(is.na(row$median_annual_max), "unavailable", sprintf("%.2f", row$median_annual_max))
  )
}

plot_levels <- function(readings, station, mode = "annual") {
  p <- ggplot2::ggplot(readings, ggplot2::aes(time, level)) +
    ggplot2::geom_line(colour = "#264653", linewidth = 0.6) +
    ggplot2::labs(x = NULL, y = "River level (m)") +
    ggplot2::theme_minimal(base_size = 13)

  if (nrow(readings) == 1) p <- p + ggplot2::geom_point(colour = "#264653", size = 2)
  refs <- c("Median annual min" = station$median_annual_min,
            "Median annual max" = station$median_annual_max)
  if (nrow(readings) == 1) p <- p + ggplot2::geom_point(colour = "#264653", size = 2)
  refs <- refs[!is.na(refs)]
  if (mode == "annual" && length(refs) > 0) {
    p <- p +
      ggplot2::scale_y_continuous(expand = ggplot2::expansion(mult = c(.05, .10))) +
      ggplot2::geom_hline(yintercept = refs, linetype = "dashed", colour = "grey50") +
      ggplot2::annotate("text", x = min(readings$time), y = refs, label = names(refs),
                        hjust = 0, vjust = -0.4, size = 3.2, colour = "grey40")
  }
  if (mode == "recent") {
    range <- range(readings$level, na.rm = TRUE)
    padding <- max(diff(range) * 0.1, 0.01)
    p <- p + ggplot2::coord_cartesian(ylim = c(range[1] - padding, range[2] + padding))
  }
  p
}
