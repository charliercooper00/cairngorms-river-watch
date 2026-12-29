# Cairngorms River Watch

Explore how river levels change across the Cairngorms and surrounding glens. A Python pipeline collects 15-minute gauge observations from SEPA, SQLite calculates station trends and an R Shiny app maps the results.

[Explore the archived dashboard](https://01a2bcca-4c43-bf95-4a82-d85064949240.share.connect.posit.cloud/) · Fixed snapshot from 28 December 2026. It does not refresh.

![River Watch showing 26 reporting gauges and 15 days of river levels at Boat of Garten, ending 28 December 2026](docs/dashboard.png)

At Boat of Garten, the level rose from roughly 0.65 m to 1.4 m in late December. Select **Recent changes** to see the shape of the rise, then **Annual context** to compare it with the gauge’s median annual minimum and maximum. Gauge heights are local measurements, so the same height can mean different things at different stations.

## From gauge to chart

- **[Python](python/update.py)** selects river gauges within a [WGS84 bounding box](python/config.py), normalises timestamps to UTC and requests new readings from each station’s last stored time. Station failures are logged so other gauges can still update.
- **[SQLite](sql/schema.sql)** keeps one row per station and timestamp. A view excludes missing levels and isolated reversals of more than 0.3 m on both sides. This heuristic can also hide genuine short peaks. The underlying readings remain available.
- **[Shiny](app/app.R)** opens SQLite read-only. Filter by catchment or select a map marker. The chart and CSV use the same cleaned observations, counting back from the selected gauge’s latest reading. A warning appears after three hours. Gaps can occur within the displayed period.

The trend compares readings exactly three hours apart. A change greater than 20 mm counts as rising or falling. Status bands use the gauge’s median annual minimum, midpoint and median annual maximum as boundaries. These are descriptive categories, not official flood warnings or guidance for crossing rivers.

## Run locally

Use Python 3.12 and R 4.4 or later. From the repository root on macOS or Linux, create a virtual environment and generate synthetic data without contacting SEPA.

```sh
python3.12 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python python/make_demo_data.py
Rscript -e 'install.packages(c("shiny","bslib","leaflet","ggplot2","dplyr","DBI","RSQLite"), repos="https://cloud.r-project.org")'
RIVERS_DB="$PWD/data/demo.sqlite" Rscript -e 'shiny::runApp("app", launch.browser=TRUE)'
```

For real observations, stop Shiny and run the following with the environment active. Map tiles require internet access in both modes.

```sh
python python/update.py --days 30
Rscript -e 'shiny::runApp("app", launch.browser=TRUE)'
```

The app prefers `data/rivers.sqlite` over `data/demo.sqlite`. Set `RIVERS_DB` to an absolute path to override this, and `RIVERS_ARCHIVED=1` for a fixed SEPA snapshot. Databases stay outside Git.

Run `python python/update.py` to fetch newer observations, then reload the dashboard data. Use `--days 30 --backfill` to fill gaps in the last 30 days. Existing keys are skipped, so later SEPA revisions are not incorporated automatically.

## Tests

```sh
python -m pytest -q
Rscript tests/test_dashboard.R
```

[GitHub Actions](.github/workflows/test.yml) runs offline Python pipeline tests and R checks for chart modes, coverage and observation notices.

## Data and attribution

Contains public sector information from the Scottish Environment Protection Agency ([SEPA Time Series Data Service](https://timeseriesdoc.sepa.org.uk/)) licensed under the [Open Government Licence v3.0](https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/). Recent observations are provisional. [Quality code 254 means unchecked](https://timeseriesdoc.sepa.org.uk/api-documentation/before-you-start/how-data-validity-may-change/).

Map data © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), SRTM. Map style © [OpenTopoMap](https://opentopomap.org/) ([CC BY-SA](https://creativecommons.org/licenses/by-sa/3.0/)).
