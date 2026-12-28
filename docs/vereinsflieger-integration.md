# Vereinsflieger integration – documented REST implementation

## Isolated live-account Android trial

Branch `test/vereinsflieger-android` combines the current NBG
base with the feature and builds a temporary separate app
(`de.akaflieg_freiburg.enroute.niederberg.vereinsflieger.test`). For this test APK
the backend rejects all flight writes, even if the UI is bypassed.
Login, account display, logout, reading own flights and explicit import
into the test app's local flight log are available. No credentials
are embedded. Neither the normal APK nor the general NBG test APK is replaced. Do not use
the test APK for operational navigation.

## Scope and usage

Enable Vereinsflieger in the flight-log menu (off by default). In the
NBG flight editor, enter the launch method, optional motor running time
in h:mm or whole minutes, optional meter readings in hhhh:mm, pilot, UTC times,
and landing count. Blank is unknown, zero is explicitly zero. One actual
counter plus a manual duration derives the other; two actual counters derive
duration. If all three are present they must agree. Neither GPS, flight time
nor an invented zero reading is used. Values are persisted in the existing
schema 2/JSON v2, including which counter was actually supplied. Schema 0/1
data are migrated transactionally; JSON v1 reads remain supported. JSON files
contain flight-entry data but no track; keep a full app backup before updating.

Open a completed flight (row action or save-and-prepare in editor), review the
draft, enter the club's explicit CID, username, password, club AppKey and OTP
if required. Login authenticates the user and gets their UID and name. The
account must be the pilot (not an FI-only entry); explicitly check account,
flight, and billing, choose charge mode (none or pilot), then send. This phase
supports normal powered flights (self launch/E, standard ftid 10); no
schooling, towing, winch, guest/other-member charges, custom flight codes,
flight updates/deletes or automatic server-side billing changes. Use website
for unsupported cases. Flight and block events are UTC. Explicit landing
count (incl. touch-and-go corrections) is transmitted. The route distance is
not sent because straight-line distance is not flown distance. The server
determines flight and block duration from timestamps.

The authenticated UID is sent as uidpilot, not a local free-text name.
The integration writes the club flight record, which can be billing relevant;
there is no separate personal-only add endpoint. The club-specific appkey is
created by authorized club staff under Settings > REST Interface. API use is
non-commercial only and limited to 500 calls/appkey/day; no polling or automatic
retries. Do not share the appkey or password in code, logs, or chat. There is
no auxiliary server.

## API contract and remaining uncertainty

Source: user-provided official REST API specification dated 14 December 2026,
sections 2.1–2.4 (pp. 6–7), 3.1 & 3.5–3.9 (pp. 8, 10–12).
The PDF itself is not copied into the repository.

- GET auth/accesstoken; POST auth/signin (appkey, explicit CID, username,
  provider-required MD5(password), optional auth_secret, accesstoken);
  POST auth/getuser; DELETE auth/signout/{accesstoken}.
- POST flight/list/date (dateparam) before POST flight/add, also check arrival
  UTC date if different. POST flight/get/{flid} is a readback if the creation response supplies an ID but lacks matching details. POST flight/list/myflights (count) for own-flight import.
- HTTPS fixed origin, form encoding, no redirects, OS TLS validation, no
  credentials in URLs except the documented signout path token. Password hash
  and appkey exist transiently during login; the token is kept in memory only.
  No persisted credentials (no platform credential-vault dependency); reenter
  after page/app closes or session expires. Logout/15-minute idle timeout
  call signout; forced termination may leave the server session until expiry.
- Motor values sent as industrial hours with five decimals under motorstart/
  motorend. Duration-only values are intentionally not mapped to fake meter
  readings; user may explicitly omit both while retaining the duration locally.
- List responses have no example envelope in the PDF. Parser accepts validated
  JSON arrays, numeric-keyed objects, or clearly named flights/data arrays.
  Unrecognized or incomplete responses fail closed; an empty arbitrary object
  is not treated as an empty list. No API payloads were sent to a live account.
- Positive flid and matching returned UID, aircraft, UTC times, locations,
  landing count, charge mode, start/flight type and supplied engine/block values
  are required to mark a write confirmed. Formatting/normalization differences
  may require manual verification. A fresh server read after an ambiguous result
  is read-only and can link a unique matching existing flight after explicit
  confirmation; linking does not write or edit the server record.
- Off/on-block times with dates other than their corresponding start/end UTC
  dates are not sent automatically; the API takes HH:mm only. Correct the
  draft or manually handle such cases.

## Duplicate / offline and import behavior

The saved local flight is the offline draft. No flight is auto-submitted
when connectivity returns. Every explicit upload checks the club's daily
list for the same aircraft and overlapping times (or start within 10 min),
independent of UID. A partially recorded flight of the aircraft also blocks.
Read permission is mandatory; failed/unknown list responses block the write.
The preflight check cannot prevent simultaneous entry by another device;
the API has no documented atomic deduplication token. Coordinate with the
operator/start list.

A durable local journal keyed by flight UUID records pending **before** the
POST; remote ID and club/pilot scope are stored on confirmed response. A
device-local QLockFile serializes checks/writes. No personal credentials or
flight payload are journaled. 400/401 explicit complete rejection permits
a fresh user-confirmed attempt, with a new duplicate check; network timeout,
unrecognized/mismatching success, or crash stays locked. A read-only
reconciliation can link a unique existing matching pilot/callsign/places/
times/landing count on user confirmation; if none can be matched, manually
verify with club support, never blindly retry. Different account/club cannot
reconcile the original account's ambiguous transfer. Imported remote flights
get deterministic UUIDs scoped to club, UID and flid; local UUID and temporal
overlap checks avoid replacing GPS flights.

Own-flight import is explicit: fetch up to 1000 (UI 100), select one and
import. Exclude FI-only, incomplete or malformed rows and incompatible
declared durations, round returned industrial-hour counters to nearest
minute consistent with local storage. No automatic import or overwrite.
Imported entries do not contain GPS tracks.

## Verification

Standalone engine-time C++ tests and SQLite schema checks; Qt regression
test with injected mock transport checks auth/2FA, encoding, exact documented
methods/fields, meter derivation, omitted counters, consent, duplicate check,
restart after ambiguous write, confirmed reconciliation, explicit rejection,
import, and response validation. No real billable flight is written.
Full Qt 6.9+ build, QML/device tests and contract validation against an
authorized test club/account are required before merging for operational use.

Standalone host test runner:

```sh
cmake -S tests/vereinsflieger -B build-vf
cmake --build build-vf
ctest --test-dir build-vf --output-on-failure
```
