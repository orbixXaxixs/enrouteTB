# Enroute NBG – one-shot obstacle catalogue prototype

This is a non-authoritative supplementary planning dataset, not an obstacle
chart or proof of obstacle clearance. No automatic download, background update,
live alert or change to the application is included; use the existing
`enroute-obstacles-v1` local import. The output's review deadline is an
internal review convention (90 days), not a provider validity guarantee.

## Sources and inputs

* Bundesnetzagentur MaStR public XML export, `EinheitenWind.xml` only. Source:
  https://www.marktstammdatenregister.de/MaStR/Datendownload
  and https://www.marktstammdatenregister.de/MaStR/Startseite/Impressum .
  Data licence Germany attribution 2.0; only operating and temporarily stopped
  wind units, coordinates and technical heights; no operator or address data.
* OpenStreetMap PBF public Geofabrik extracts:
  https://download.geofabrik.de/europe/germany/ .
  © OpenStreetMap contributors https://www.openstreetmap.org/copyright,
  ODbL 1.0. No user metadata. Treat output as adapted OSM data, comply with
  applicable attribution and share-alike requirements before redistribution.
* BKG DGM200: https://gdz.bkg.bund.de/index.php/default/digitales-gelandemodell-gitterweite-200-m-dgm200.html .
  © GeoBasis-DE / BKG (year of source data), dl-de/by-2-0
  https://www.govdata.de/dl-de/by-2-0 . Terrain raster is processed.
* Optional higher-resolution NRW DGM: https://www.wcs.nrw.de/geobasis/wcs_nw_dgm .
  Geobasis NRW, dl-de/zero-2-0. WCS resampling must be recorded.

## Build locally

Install Python packages `osmium rasterio pyproj` and provide local licensed
raw files. Run:

```sh
python tools/build_obstacle_catalog.py \
  --mastr /local/EinheitenWind.xml \
  --osm /local/region.osm.pbf \
  --terrain /local/dgm.tif \
  --output /local/output --date YYYY-MM-DD \
  --source 'source names, editions, terrain estimation' \
  --coverage 'precise area and types' \
  --license 'applicable attribution and licences'
```

All inputs are files; no network access occurs during generation. Multiple
OSM and terrain files can be specified. Finer terrain takes priority.
Results: `obstacles.json` (app import), `catalogue.csv` (provenance and missing
heights), `quality.json` (counts). The developer test is
`python -m unittest discover -s tools/tests -p test_obstacle_catalog.py`.

## Method and limitations

Only explicit heights are used: all wind turbines with known rotor-tip height,
other towers/masts/chimneys >=50 m, buildings >=100 m, transmission towers >=60 m.
MaStR rotor tip = hub height + half rotor diameter. Generic OSM wind height is
not interpreted as rotor tip. Unknown heights are not filled with defaults.
Land surface is the maximum of a local 3×3 raster neighbourhood, not a validated
upper bound; points are approximate and the actual obstacle height can exceed
the estimate. Building ways are represented by a centre point, no footprint
or span analysis. Relations, line geometries and temporary obstacles are not
included. No obstacle clearance conclusions from missing results.
The app has 60000 point / 8 MiB limits; use smaller regional extracts if needed.
Sources have different licences; do not redistribute a combined output without
checking obligations. Keep private user deliverables separate from source code.
