# Experimental wind forecast overlay

## Usage

In the moving map, choose **WX**, select ICON-EU or ECMWF IFS 0.25°, choose an
altitude and forecast hour, accept the non-commercial service conditions, and
download the area. Switch between animated stream strokes and static arrows.
Colour indicates approximate wind speed in knots. The area is a coarse 5 × 5
geographic sampling grid, not the native model resolution. Pan outside the
downloaded region and no wind is drawn. Download again for a new area (at most
once per minute). No automatic GPS/route upload.

Ground uses 10 m AGL model wind; other selections use feet MSL and linear
interpolation in the east/north vector components using model geopotential
heights (and model surface elevation + 10 m). Do not extrapolate in space,
above/below the available height range or beyond the forecast time. Model terrain
is not actual terrain, and this calculation is not a terrain clearance tool.
The animation is a stylized depiction, not a physical particle trajectory.

The Wind tab of Route and Wind offers an explicit import of a distance-weighted
mean of winds along the route (samples every 10 km or less). It uses the current
selected UTC forecast hour, not a predicted passage time for each leg, and the
existing Navigator.wind constant-wind computations, including route summary.
The imported values become manual wind and do not update automatically. Review
and re-import when changing departure time, route or altitude. Refuse incomplete
coverage, missing data, ground wind for route planning, downloaded data older
than three hours and winds exceeding Enroute's existing supported range.

## Network and storage

* The provider is a QML singleton, not a replacement for existing
  WeatherDataProvider (METAR/TAF). QNetworkAccessManager handles explicit
  HTTPS requests; never embed an API token or credentials.
* Source adapter: Open-Meteo Forecast API, with explicit model IDs icon_eu
  or ecmwf_ifs025, UTC Unix time, knots, 10 m surface and pressure-level winds
  and geopotential heights. No request until the user chooses Download.
* Cache: one latest response in Qt's application cache directory, atomically
  replaced via QSaveFile. Contains the selected geographic region, forecast
  model and local download timestamp. Can be removed in WX. Failed downloads
  do not replace the previous cache. Display is limited to 12 hours from
  download and available valid times. Download age is NOT model-run age:
  model initialization time is not delivered by this endpoint.
* The free hosted API is permitted for non-commercial use only and has
  rate limits. This is an opt-in experimental adapter, not approval for
  commercial distribution. Obtain an appropriate service agreement or
  self-host before any commercial deployment. Attributions: DWD,
  ECMWF, Open-Meteo; interpolated/modified by EnrouteTB. Data CC BY 4.0,
  software GPL-3.0-or-later. See
  https://open-meteo.com/en/terms and https://open-meteo.com/en/docs/dwd-api,
  https://open-meteo.com/en/docs/ecmwf-api,
  https://www.ecmwf.int/en/forecasts/datasets/open-data.
* A production direct-DWD/ECMWF adapter can replace the JSON transport
  using independently deployed preprocessing of GRIB2 model data, with
  model initialization timestamp, native grids, altitude metadata and
  explicit coverage. Do not equate the hosted API's licence with the model data licence.

## OPERA radar adapter

The experimental OPERA RATE adapter is now implemented via the separately
deployable snapshot bridge at tools/opera-radar. It downloads the public
source S3 cache, validates and reprojects ODIM rain-rate data to EPSG:3857
and encodes a labelled precipitation PNG with an explicit grey missing-data
mask. The Qt singleton uses a user-entered HTTPS endpoint, bounded atomic
cache, source observation time, a 30-minute expiry and a separate opacity
control. It never sends route or position data to the radar endpoint.
One frame is displayed at a time; historical animation is not implemented.
The renderer is a geographic affine image overlay which deliberately refuses
inconsistent map projection/wrapping. Native MapLibre image-source refreshes
are still a future improvement. No server has been deployed or live OPERA
file validated here. See tools/opera-radar/README.md for deployment.

## Time-dependent per-leg planning

The Wind tab now also has a forecast-only planning section with explicit UTC
departure, selected cruise MSL height and override per leg. It interpolates
the wind vectors in time, altitude and space, iterates estimated passage
times at each <=10 km sample and solves the wind triangle. Displays mean
true heading, GS, leg ETE, arrival UTC, cruise fuel and totals. No extrapolation,
negative ground speed, unachievable crosswind or partial route is accepted.
Fuel is cruise-only; climb, descent, taxi, reserves and contingencies are not
included. Results are preview-only and do not silently replace Navigator.wind
or existing route summary/active navigation. Model run age remains unknown.

## Verification

Run the deterministic JavaScript tests from the repository root:
    node tests/tst_WindForecastMath.js

Before release build the app against the project's supported Qt 6 kit and
submodules, run the existing CTest suite and all_qmllint, verify both model
responses against the current API, test stale/offline/partial/no-coverage
behaviour, Android display/rotation, map gestures and frame rate on device.
Neither experimental weather overlays nor these calculations replace official
aviation weather information; do not use for tactical weather avoidance.
