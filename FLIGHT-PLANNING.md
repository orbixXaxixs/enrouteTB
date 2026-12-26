# EnrouteTB Flight planning — first prototype

This is an experimental, offline planning page for the Niederberg fork. Open
**Flugplanung** from the main drawer or the Route and Wind menu. The current
route is read from Navigator; the existing aircraft settings and flight log are
not modified. Wind can be copied explicitly from Navigator, and must be checked
for time, altitude and applicability.

## Scope and limitations

- Four editable, locally saved aircraft templates based on the provided FL95
  screenshots and flight manuals. Unknown or inconsistent values remain blank.
  No manual PDF or personal documents are embedded in the app.
- Source/verification notes, copy/import a profile as JSON, and create/delete
  locally stored profiles. A confirmation resets when a profile is modified or
  reloaded; it is not an approval of the aircraft or flight.
- True headings and ground speeds for route legs using one manually entered
  true wind and one TAS. No magnetic variation or altitude-specific forecast.
- Fuel: taxi, full-distance cruise estimate, extra climb/descent durations,
  contingency, alternate minutes and a user-entered final reserve. This
  intentionally does not subtract climb/descent distance from cruise distance.
  It is not a regulatory fuel-policy calculator.
- Mass/moment and CG for ramp, takeoff, destination, alternate and zero usable
  fuel. A simple CG envelope with two mass bands is supported; all fuel-burn
  segments and their interior extrema are checked. The empty-fuel point is
  intentionally conservative and may lie outside limits even if a planned
  flight ends with reserve. Tank sequence is explicit when both tanks contain
  fuel. No automatic tank switching simulation.
- CG plots use manually entered limits only. The D-KGTI STC long-range-tank
  diagram is **not** encoded; its CG envelope is deliberately blank, and
  the FL95 values for its loading arms require verification.
- Individual seating restrictions, non-lifting parts limits, optional tank
  installations and takeoff/landing performance charts are not independently
  checked. These require additional aircraft-specific logic and validation.
- PDF/text output is explicitly marked as a planning draft; no dispatch
  release is generated. PDF uses QtGui, does not require Qt PrintSupport.
- German prototype UI; no other translations supplied.

## Sources of prototype profile data

D-KGTC: FL95 screenshot, HK36 R handbook; current weighing report missing.
D-KGTI: FL95 screenshot, HK36 TTC handbook and STC 10075706, serial 36.689;
AFM-240-01 (date discrepancy 09/19 Dec 2020); confirmation of embodiment and
current weighing report outstanding. D-ECJB: DR400/180 handbook, PDF p.28–30,
69 (2018 weighing, category N only). D-KOEA: SF28 A handbook p.4,6,18,19 and
operating handbook p.15,17; fuel capacity conflict (40/44 L) and other serial
number on p.18. None of the presets is verified for operational use.

## Tests

Run `node --test tests/flight-planning.test.cjs` (Node 18+). The tests execute
the same JS calculation library that QML imports, with only the QML-specific
pragma removed. Tests cover wind, fuel arithmetic, tank sequencing, station
and total mass limits, missing/invalid inputs and a CG interior violation.
This is not a substitute for Android compilation, device tests, AFM examples,
and independent operational validation of the four aircraft profiles.
