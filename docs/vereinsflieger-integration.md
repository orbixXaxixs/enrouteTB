# Vereinsflieger integration – phase 1 (local draft)

## Working functionality

The Niederberg flight log already supports automatic detection and recording.
The entry editor now supports an optional launch method and distinct engine
running time in minutes: either enter duration (h:mm or whole minutes), or
both meter readings (hhhh:mm, difference), or both if they agree. Blank is
unknown, zero is deliberately zero. There is no estimation from GPS or flight
time. Meter values are elapsed hour-counter readings, **not UTC times**.
The flight log uses UTC for actual event timestamps. Schema 2 migrates existing
SQLite rows transactionally; JSON v2 exports and imports the new fields; v1
files remain readable. JSON retains the independent manual value in addition
to both meter readings. Older builds cannot read schema/format v2. Do not
downgrade without a backup. ForeFlight CSV does not assume these counters are
Hobbs or tachometer readings; use the Enroute JSON for lossless exchange of these flight-entry fields (GPS tracks are not included).

Enable the optional Vereinsflieger preparation in the flight log menu.
For completed flights the row action or editor's "save and prepare" button
opens a local read-only review with copyable data. It opens only the fixed
Vereinsflieger homepage when explicitly requested. There are no network
requests from Enroute, no credentials stored, no automatic uploads, and no
status claiming the flight was sent. The locally saved flight serves as the
offline draft. Manually check the existing flight book/start list before
entering the flight, in particular when the flight was entered by the operator.

## API investigation and release gate

- [Official product description](https://vereinsflieger.de/mainpage/Flugerfassung)
  confirms engine running time is a recorded flight field.
- [Official REST documentation link](https://www.vereinsflieger.de/member/help/download.php?file=VereinsfliegerRestInterface.pdf)
  was not publicly retrievable during development.
- [Community OpenAPI specification](https://github.com/diginize/vereinsflieger-api/blob/master/openapi.yaml)
  describes authentication (appkey, username, password hash, optional CID/2FA)
  and member lookup only; it does not document flight write/read endpoints.
- [B4Takeoff](https://www.b4takeoff.net/vflanding) confirms bidirectional
  interoperability is possible; it does not publish the wire contract.
- [Clubfridge's 2026 integration guidance](https://clubfridge.com/vereinsflieger-und-clubfridge-tipps-zur-datenintegration/)
  describes club-specific AppKeys in Administration > Verein > Einstellungen >
  REST Interface. Verify this against the current official documentation.
- [Flight-entry instructions from a club](https://www.fliegeninaachen.de/upload/Anleitungen_Vereinsflieger.pdf)
  explain input of both engine counter readings.

Before enabling **any** flight write: obtain current official API contract;
confirm authorized personal-flight endpoint, read/list endpoint, club-specific
appkey and rights including personal flightbook vs billing-relevant master
log, login/2FA, aircraft and pilot IDs, launch codes, meter unit and format,
response IDs, limits, and error semantics. Do not infer fields/endpoints from
the website or repeat a write after an ambiguous timeout. Add HTTPS-only
client with platform secure credential storage; keep sensitive fields out of
logs. Per-club/pilot queue with immutable per-submission flight UUID+payload,
manual confirmation, read-before-write duplicate check including remotely
entered flights, persist confirmed remote ID, reconcile ambiguous response
before any retry, never auto-retry a POST without documented idempotency.
Account/club changes must not send another account's queued flights.
Import should be read-only and deduplicate by remote ID/account.
Test with a mock and an authorized sandbox only, never real billable flights.

## Tests

Standalone C++ engine data/format tests, SQLite schema regression test, Qt editor and JSON regression tests.
The complete Qt6.9+ build and device UI must still be verified.
