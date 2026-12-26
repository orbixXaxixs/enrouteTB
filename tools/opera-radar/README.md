# OPERA RATE snapshot bridge (experimental)

EUMETNET OPERA publishes European rain-rate composites as ODIM files in a
public rolling S3 cache. The bridge selects the newest observation no older than
30 minutes, validates the HDF5 product and timestamps, reprojects to EPSG:3857,
and publishes a 960 × 960 transparent PNG in one bounded JSON envelope.
Grey is missing coverage; transparent valid dry pixels are distinct from grey.
The app independently rejects expired, oversized and backwards observations.
Source: EUMETNET OPERA, CC BY 4.0, modified/reprojected by EnrouteTB.
https://eumetnet.github.io/openradardata-documentation/2-ORD-API-discovering-and-accessing-data/

## Run locally

    python -m pip install -r requirements.txt
    python -m unittest -v test_publish.py
    python publish.py --out /tmp/opera.json

The single-file publisher can be scheduled by a club-operated server to write
to a static HTTPS document root. Allow approximately five minutes between
polls; monitor source availability, rate limits and data age. The process never
uploads aircraft/route coordinates. Alternatively run the continuously
refreshing HTTP bridge behind a TLS reverse proxy:

    docker build -t enroute-opera .
    docker run --rm -p 127.0.0.1:8080:8080 enroute-opera

Reverse proxy /opera.json to localhost:8080 with HTTPS; apply request/time
limits and monitoring. The built-in HTTP server is intended for development or
a trusted reverse proxy, not a standalone public Internet endpoint. The app
requires HTTPS, does not follow redirects and downloads only upon request.
In Moving Map > WX enter your full HTTPS /opera.json URL, choose
Download radar observation, enable precipitation, and adjust opacity.
The endpoint is not deployed by this commit; there is no hardcoded server or
secret. Failed refreshes leave the previous cached snapshot until its
observation age exceeds 30 minutes. This is downsampled imagery, not the
native radar resolution or an official aviation weather briefing.

No data or stale data must never be treated as clear weather. Do not use
for tactical weather avoidance. Verify real OPERA files, projection,
resulting imagery, timestamp semantics and map rotation/zoom on actual devices
before release.
