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

## Direct OPERA radar (no private server)

Native on-device OPERA RATE support replaces the former optional HTTPS bridge.
The app accesses the documented public rolling S3 cache directly, selects
a recent RATE ODIM HDF5 product, validates its observation timestamp and metadata,
then uses a native static HDF5 library and the ellipsoidal Lambert azimuthal
equal-area transform to create a Web Mercator overlay. Input coordinates and
all four corners are validated; unsupported projections, missing data and
invalid sizes are rejected. No position or route is sent. No credentials or
private server are needed. Source: EUMETNET OPERA CC BY 4.0, modified by EnrouteTB.
https://eumetnet.github.io/openradardata-documentation/2-ORD-API-discovering-and-accessing-data/
https://eumetnet.github.io/openradardata-documentation/1-ORD-API-overview/

Radar starts disabled. Use RAD directly on the moving map, or WX > Enable radar, to request the latest frame (or use the fresh local cache). Disable it to hide the raster, stop timers and downloads, cancel processing between rows and release the image. No background refresh. The native MapLibre image layer is inserted below all existing aviation layers; no base map or airspace styles are edited. Radar is hidden on raster or approach charts.
Manual refresh is rate limited; optional automatic refresh every 15 minutes
is off by default and runs only on the visible moving map while the app is
active. Detailed rendering defaults to 2560 × 2560; optional battery saver uses 1536 × 1536. The raster is resampled from the original measured grid using cell-centre interpolation for display only, preserving the containing cell's measured intensity as a lower bound. Missing coverage remains missing; interpolation requires four valid neighbours. MapLibre uses linear texture filtering to soften enlarged pixels. This is not a higher-resolution measurement or a forecast. Switching modes invalidates the displayed/cached frames and refreshes the latest observation. Up to five validated PNG observations (each bounded to 12 MiB) are cached in a new v3 cache directory, and pruned after 60 minutes. Old low-resolution caches are never reused. The legend uses light blue ≥0.1, blue ≥0.5, green ≥2, yellow ≥5, orange ≥10, red ≥25 and purple ≥50 mm/h. Grey marks missing coverage; valid dry pixels are transparent. The latest observation expires after 30 minutes, hiding the whole overlay. Archive frames (up to 60 minutes old) are explicitly timestamped and labelled archive, with age in minutes. "Load radar history" explicitly downloads up to five recent catalogue observations, newest first, skipping cached timestamps. Animation and slider use only validated actual observation frames, with gaps possible; there is no extrapolated radar forecast or synthetic motion. History may consume up to five 64 MiB source downloads. Playback is stopped when the map/app is hidden. Manual current and history requests have independent two-minute rate limits. The opacity can be set under WX. MapLibre image source load/transition, real ODIM decoding and device layout must be checked before operational use.

Native HDF5 2.0.0 is fetched from a fixed upstream release commit at build time
and linked statically, reusing zlib. CMake >=3.26 is needed for this option.
Build with -DENROUTE_DIRECT_OPERA=OFF to omit the dependency entirely; the radar
toggle is then disabled. Previous server bridge scripts remain optional
development tools only, not referenced by the app. No hosted service or
live OPERA file validation has been performed in this workspace. The projection
test checks coordinates against independent PROJ values; full native build and
real ODIM decoding, georeferencing, battery/performance and Android testing
are required before release. Not for tactical weather avoidance.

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
    c++ -std=c++17 -Isrc tests/tst_OperaRadarHistory.cpp -o /tmp/tst_OperaRadarHistory && /tmp/tst_OperaRadarHistory

Before release build the app against the project's supported Qt 6 kit and
submodules, run the existing CTest suite and all_qmllint, verify both model
responses against the current API, test stale/offline/partial/no-coverage
behaviour, Android display/rotation, map gestures and frame rate on device.
Neither experimental weather overlays nor these calculations replace official
aviation weather information; do not use for tactical weather avoidance.

## NBG integration

The shared Android build includes the WX map wind overlay and direct OPERA radar,
the automatic flight log, and the separate Flight Planning (Flugplanung) page
with AFM-based runway performance, mass/CG, fuel, vertical phases, TOC/TOD and
its optional DWD ICON pressure-altitude winds. See FLIGHT-PLANNING.md.
The two wind tools have different roles: WX uses an explicitly downloaded
geographic grid and time-dependent MSL cruise preview; Flugplanung uses a
separate per-leg pressure-altitude forecast and manual start/destination winds.
The WX preview does not automatically feed its time-dependent forecast into the
TOC/TOD calculations. Neither preview is a flight release.
The Android workflow runs deterministic calculations and the independent
projection check before building with FLIGHTLOG and ENROUTE_DIRECT_OPERA enabled.
Live radar decoding, real model responses and device performance still need validation.

## NBG regional weather update

The optional ICON-D2 model is accessed via Open-Meteo (`dwd_icon_d2`), not a direct GRIB2 decoder. Its native model grid is approximately 2.1 km, compared with ICON-EU's approximately 6.5 km, but the client still samples 25 points and interpolates wind components and geopotential heights. This is not a guarantee of higher forecast accuracy. The client deliberately limits the D2 request grid to 46.8–55.1°N / 5.6–15.6°E and two forecast days; use ICON-EU or ECMWF for wider areas. The existing consent, cache validation and no-data behaviour remain. No account is needed. Sources: https://open-meteo.com/en/docs/dwd-api and https://opendata.dwd.de/weather/nwp/icon-d2/ .

## Regional precipitation radar

Auto mode chooses DWD RY for regional map views (centre within the above limits and view diameter up to 1200 km), OPERA for wider views and as fallback if no fresh DWD observation is available. Manual DWD-only and OPERA-only modes are also available. Sources never blend: the active source is labelled. RY is the public five-minute ODIM HDF5 1 km precipitation-rate composite, fetched directly from https://opendata.dwd.de/weather/radar/radolan/ry/ . The decoder validates projection, grid, corners, product, source and timestamps; it projects to distinct local Mercator bounds for finer detail than the European texture. No additional precision is invented; missing data remains distinguishable. DWD expires after 15 minutes; OPERA after 30. Optional auto-refresh is 5/15 minutes. No forecasts, tactical weather avoidance or official aviation briefing. Verify live downloads, Android map alignment and actual visual quality on device before flight use.
