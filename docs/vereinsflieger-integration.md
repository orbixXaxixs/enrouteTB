# Vereinsflieger integration – documented REST implementation

## Integrated NBG Android build

The user confirmed login, own-flight retrieval and upload in the separate
test version. The stable signed NBG Android package now includes that
implementation, retaining its existing application ID and signing pipeline.
The normal Android build explicitly enables writes; temporary test builds
and other platforms remain read-only by default. No credentials are embedded.
Set up the profile once under Settings → Vereinsflieger (or via the flight log). The separate test app's
local data/journal is not copied automatically.

Preflight checks validation and the club day list without posting or creating
a journal record. Upload repeats the duplicate check immediately before a
single POST, after two explicit UI confirmations showing authenticated pilot,
club and charge mode. Do not invent flights or bypass real club charges.
The combined build requires a new live-device check using a genuine authorized
flight, and checking its assignment in the club account. The automated tests
use a mock transport, not real uploads.

## Exact airfield names

The live club trial showed that the exact transmitted spelling
`Meiersberg` (not `MEIERSBERG`) is necessary for assignment.
Both departurelocation and arrivallocation now use a case-insensitive
local lookup and preserve the configured target spelling exactly.
A built-in mapping handles Meiersberg. Unknown names, coordinates and ICAO
codes are unchanged unless the user explicitly adds an alias.
After signing in, use "Flugplatzzuordnungen für Vereinsflieger" to add,
replace or remove mappings for the authenticated club CID. Only the
local QSettings map of names is stored, never credentials. The preview
and final confirmation show the resolved outgoing names. Duplicate
checking and readback use the same mapped draft; existing remote records
are not automatically edited or resent. The API response checks place
text, not an independently verified club airfield association identifier.
The final association must still be checked in the live club account.

## Scope and usage

Configure Vereinsflieger once in Settings (off by default). In the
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
draft, use the saved profile and enter an OTP only if required. Login authenticates the user and gets their UID and name. The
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
  and appkey are supplied only for authentication; the token is kept in memory only.
  On Android the profile is encrypted with AES-GCM using a non-exportable AndroidKeyStore key; ciphertext is written atomically in the no-backup directory. A fresh login is performed on demand after session expiry; OTP is requested when required. Logout/15-minute idle timeout
  call signout; forced termination may leave the server session until expiry.
- Motor values sent as industrial hours with five decimals under motorstart/
  motorend. Duration-only values are intentionally not mapped to fake meter
  readings; user may explicitly omit both while retaining the duration locally.
- List responses have no example envelope in the PDF. Parser accepts validated
  JSON arrays, numeric-keyed objects, or clearly named flights/data collections
  (arrays or numeric-keyed objects). An explicitly named empty collection is
  accepted; a bare empty object or status-only response is not.
  If a successful day-list HTTP reply cannot be parsed, one documented
  club-wide date-range read (section 3.12) covers that date with surrounding
  bounds. Only a valid complete response allows the duplicate check to proceed.
  Both failures block upload, with structural diagnostics only, no raw data,
  identifiers or credentials. No actual write is retried or tested live.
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

## Daily workflow and credentials

Settings → Vereinsflieger: enter CID, username, password and app key once, then connect and save. Only a verified login is saved. The Android Keystore encrypts the credential profile (including CID and username); no secrets are stored in QSettings or embedded in the APK. OTPs and session tokens are never persisted. Editing preserves unchanged fields only for the same club/account. Disconnect deletes the key and ciphertext without deleting the local flight log or duplicate-prevention journal. On unsupported platforms login remains session-only. An invalidated or unavailable key requires setup again.
Opening the flight log or transfer/import dialog renews an expired session on demand; no background polling or automatic upload retry. If offline, the account remains configured and the flight log is still available. If two-factor authentication is required, request a fresh code. The separate test/preflight controls are removed from daily UI, but the client still checks for duplicate records immediately before each confirmed upload, and uncertain writes remain locked.
Regression tests simulate persistence, restart, offline authentication, successful reconnect, duplicate protection and credential-store failure through injected storage/REST. Android Keystore, real update and layout require on-device verification.
