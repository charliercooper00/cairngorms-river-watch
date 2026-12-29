# Cairngorms River Watch - Shiny dashboard
# Run from the project folder:  shiny::runApp("app")

library(shiny)
library(bslib)
library(leaflet)
library(ggplot2)
library(dplyr)

db_path <- find_database()

ui <- if (!file.exists(db_path)) {
  page_fluid(
    h2("Cairngorms River Watch"), h4("No database found"),
    p("Check RIVERS_DB or run python python/update.py from the project folder, then restart Shiny.")
  )
} else page_sidebar(
  title = "Cairngorms River Watch",
  fillable = FALSE,
  theme = bs_theme(bootswatch = "flatly", secondary = "#365665", info = "#176987"),

  sidebar = sidebar(
    width = 300,
    strong(source_notice(db_path)),
    selectInput("catchment", "Catchment", choices = "All"),
    selectInput("station", "Station", choices = NULL),
    sliderInput("days", "Days to show", min = 1, max = 30, value = 7),
    radioButtons("chart_mode", "Chart mode", choices = c("Annual context" = "annual", "Recent changes" = "recent"), selected = "annual"),
    uiOutput("download_ui"),
    hr(),
    uiOutput("last_updated"),
    actionButton("refresh", "Reload dashboard data", icon = icon("rotate")),
    p(class = "small text-muted mt-3",
      "Status compares the latest level with SEPA's median annual minimum and",
      "maximum at each gauge. A rough guide only: burns you cross on the hill",
      "can rise much faster than the gauged rivers. Data: SEPA.")
  ),

  tags$head(tags$style(HTML("
    .bslib-grid { padding-bottom: 1rem; }
    .bslib-page-sidebar > .navbar { background-color: #264653 !important; }
    #high_box > div, #rising_box > div { height: 100%; }
    #table { overflow-x: auto; }
    #freshness { font-weight: 600; }
  "))),
  layout_columns(
    col_widths = c(3, 3, 3, 3),
    value_box("Stations with readings", textOutput("n_stations"), textOutput("n_monitored"), theme = "secondary"),
    uiOutput("high_box"),
    uiOutput("rising_box"),
    value_box("Latest reading (UTC)", textOutput("latest_time"), textOutput("latest_date"), theme = "light")
  ),
  layout_columns(
    col_widths = c(6, 6),
    card(card_header("Latest levels"), leafletOutput("map", height = 450)),
    card(card_header(textOutput("plot_title")),
         plotOutput("plot", height = 340),
         textOutput("summary"), div(class = "small", textOutput("coverage")),
         div(class = "small", role = "status", textOutput("freshness")))
  ),
  card(card_header("Stations with readings"), tableOutput("table"))
)

server <- function(input, output, session) {

  if (!file.exists(db_path)) return()
  reload <- reactiveVal(0)
  observeEvent(input$refresh, reload(reload() + 1))

  latest <- reactive({
    reload()
    get_latest_status(db_path)
  })

  observe({
    updateSelectInput(session, "catchment",
                      choices = c("All", sort(unique(latest()$catchment_name))),
                      selected = isolate(input$catchment))
  })

  filtered <- reactive({
    d <- latest()
    if (!is.null(input$catchment) && input$catchment != "All") {
      d <- filter(d, catchment_name == input$catchment)
    }
    d
  })

  observe({
    d <- filtered()
    current <- isolate(input$station)
    updateSelectInput(session, "station",
                      choices = setNames(d$station_no, d$station_name),
                      selected = if (!is.null(current) && current %in% d$station_no) current
                                 else if (nrow(d) > 0) d$station_no[1] else character(0))
  })

  # Clicking a map marker selects that station
  observeEvent(input$map_marker_click, {
    updateSelectInput(session, "station", selected = input$map_marker_click$id)
  })

  selected <- reactive({
    req(input$station)
    filter(filtered(), station_no == input$station)
  })

  readings <- reactive({
    req(nrow(selected()) > 0)
    reload()
    get_readings(db_path, input$station, input$days)
  })

  # ---- value boxes ----
  output$n_stations  <- renderText(nrow(filtered()))
  output$n_monitored <- renderText({
    reload()
    paste("of", get_station_count(db_path, input$catchment), "monitored stations")
  })
  output$high_box <- renderUI({ n <- sum(filtered()$status %in% c("High", "Very high")); value_box("High / very high", n, theme = if (n == 0) "secondary" else "warning") })
  output$rising_box <- renderUI({ n <- sum(filtered()$trend == "Rising"); value_box("Rising", n, theme = if (n == 0) "secondary" else "info") })
  output$latest_time <- renderText({ d <- filtered(); if (nrow(d) == 0) "—" else format(max(d$time), "%H:%M") })
  output$latest_date <- renderText({ d <- filtered(); if (nrow(d) == 0) "No usable readings" else format(max(d$time), "%d %b %Y") })

  output$last_updated <- renderUI({
    reload()
    run <- get_last_run(db_path)
    if (nrow(run) == 0) return(NULL)
    p(class = "small", strong("Last database update attempt: "), run$run_at, " UTC (", run$status, "). Observation times are shown separately.")
  })

  # ---- map ----
  output$map <- renderLeaflet({
    d <- filtered()
    validate(need(nrow(d) > 0, "No usable readings yet. Check the latest pipeline run, then reload."))
    pal <- colorFactor(unname(STATUS_COLOURS), levels = names(STATUS_COLOURS))
    map <- leaflet(d) |>
      addProviderTiles(providers$OpenTopoMap) |>
      addCircleMarkers(
        lng = ~longitude, lat = ~latitude, layerId = ~station_no,
        radius = 11, stroke = TRUE, color = "#182b35", weight = 3,
        fillColor = ~pal(status), fillOpacity = 0.9,
        label = ~sprintf("%s: %.2f m %s (%s)", station_name, level, arrow, status)
      ) |>
      addLegend("bottomright", pal = pal, values = ~status, title = "Status", opacity = 0.9)
    if (nrow(d) == 1) return(setView(map, d$longitude, d$latitude, zoom = 11))
    fitBounds(map, min(d$longitude), min(d$latitude), max(d$longitude), max(d$latitude))
  })

  # ---- time series ----
  output$plot_title <- renderText({
    s <- selected()
    if (nrow(s) == 0) "Select a station" else s$station_name
  })

  output$plot <- renderPlot({
    validate(need(nrow(filtered()) > 0, "No observations to plot."))
    r <- readings()
    validate(need(nrow(r) > 0, "No readings for this station yet."))
    plot_levels(r, selected(), input$chart_mode %||% "annual")
  })

  output$summary <- renderText(describe_station(selected()))
  output$coverage <- renderText(coverage_message(readings(), input$days))
  output$freshness <- renderText({
    if (basename(db_path) == "demo.sqlite") return("Simulated observations for demonstration only.")
    invalidateLater(60000, session)
    freshness_message(selected()$time)
  })

  # ---- table ----
  output$table <- renderTable({
    filtered() |>
      transmute(
        Station   = station_name,
        Catchment = catchment_name,
        `Level (m)` = sprintf("%.2f", level),
        Trend     = paste(arrow, trend),
        `% typical range` = ifelse(is.na(pct_typical_range), "-", paste0(pct_typical_range, "%")),
        Status    = as.character(status),
        `Time (UTC)` = format(time, "%d %b %H:%M")
      )
  })

  # ---- download ----
  output$download_ui <- renderUI({
    if (nrow(filtered())) downloadButton("download", "Download readings (CSV)")
  })
  output$download <- downloadHandler(
    filename = function() {
      sprintf("%s_last_%sd_levels.csv", gsub("[^A-Za-z0-9]+", "_", selected()$station_name), input$days)
    },
    content = function(file) {
      readings() |>
        mutate(station_no = input$station, station_name = selected()$station_name) |>
        select(station_no, station_name, timestamp_utc, level, quality_code) |>
        write.csv(file, row.names = FALSE)
    }
  )
}

shinyApp(ui, server)
