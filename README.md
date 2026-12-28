# Cairngorms River Watch

An environmental data pipeline and R Shiny dashboard for recent river-stage observations around the Cairngorms. It demonstrates API ingestion, validation, SQLite/SQL, automated tests and an interactive interface.

I ran and validated the pipeline, carried out data-quality checks and am extending it myself.

> Gauge levels are contextual planning information, not a river-crossing, navigation or safety decision tool. The app reports SEPA observations; it does not forecast or validate measurements.

## Architecture

```text
SEPA KiWIS API -> Python ingestion -> SQLite -> R Shiny dashboard
```

The pipeline discovers river-level stations in a WGS84 bounding box, fetches readings incrementally and records every run. SQLite retains raw readings plus cleaned/latest-status views; Shiny opens its database read-only.

## Data quality and verification

Data use SEPA's open [Time Series Data Service](https://timeseriesdoc.sepa.org.uk/api-documentation/) 15-minute stage series. Timestamps are converted to UTC, `(station_no, timestamp_utc)` is the readings primary key, and missing readings are retained raw but omitted from status views. A transparent single-point spike heuristic is used only in `readings_clean`.

Local verification: **12 Python tests passed**, alongside R dashboard helper and real-database server checks. A 30-day backfill on 28 December 2026 added 70,164 readings from 26 stations; Littlemill returned no readings. Existing rows were retained without duplicates.

SEPA describes quality code **254 as unchecked**: recent hydrometric observations normally have this code until manual quality control. It does not mean a reading has passed quality assurance. See [SEPA's data-validity guidance](https://timeseriesdoc.sepa.org.uk/api-documentation/before-you-start/how-data-validity-may-change/).

## Setup

```sh
uv venv .venv --python 3.12
uv pip install -r requirements.txt
./.venv/bin/python -m pytest -q
./.venv/bin/python python/update.py --days 30
```

`data/rivers.sqlite` is local and ignored by Git. To make clearly labelled synthetic demonstration data, run `./.venv/bin/python python/make_demo_data.py`.

To fetch older observations for stations that already have readings, run `./.venv/bin/python python/update.py --days 30 --backfill`. Without `--backfill`, `--days` applies only to stations with no existing readings; other stations update forward from their newest stored timestamp. Repeated backfills skip existing keys and do not update revised historical values.

The chart and CSV use the same selected readings, counting backwards from each station's latest available observation. The displayed start/end coverage is not a guarantee of continuous data. Annual context shows annual reference lines; Recent changes zooms to the measurements. A warning appears when the selected station's newest observation is more than three hours old. The pipeline run time is an update attempt, not the observation time; the station count distinguishes monitored gauges from those with usable readings.

Install the R packages once:

```r
install.packages(c("shiny", "bslib", "leaflet", "ggplot2", "dplyr", "DBI", "RSQLite"))
```

Run the dashboard against the real local database:

```sh
RIVERS_DB="$PWD/data/rivers.sqlite" Rscript -e 'shiny::runApp("app", host = "127.0.0.1", port = 8765, launch.browser = TRUE)'
```

Visit <http://127.0.0.1:8765>. The dashboard gives an explicit no-usable-readings state and last pipeline status if an upstream API failure occurs.

## Public demonstration

Posit Connect Cloud offers a free public portfolio tier with limited usage credits and GitHub deployment; scheduled publishing is a paid feature. A simple free demonstration can bundle a time-stamped SQLite snapshot with the app and be manually redeployed after refreshing it. SQLite and app dependencies must be packaged inside the deployed app directory and tested on the host; this is not yet configured or deployed. For automatic updates, use a separate scheduled ingestion job and persistent externally hosted data, or investigate a scheduled publishing plan. See [Connect Cloud plans](https://connect.posit.cloud/plans?feature=scheduling) and [storage guidance](https://docs.posit.co/shinyapps.io/guide/storage/index.html).

A real-data screenshot remains pending the next manual browser launch; it should show the visible “Last pipeline run” time and have descriptive alt text.
