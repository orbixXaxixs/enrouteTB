# Flight simulation and live observations (experimental)

## Android entry points
Flight log → menu → Flugsimulator (Testbetrieb), or Live-Hinweise → Flugsimulator.
This is a ground-test screen, not an alternate live GPS source. It creates a separate
FlightDetector using configurable test-airfield references, and never writes to the
real FlightLog, position provider, traffic receiver, acknowledgments, or flight tracks.

* Select an IGC file locally (maximum 8 MiB / 100,000 fixes / 48 hours), or the
  constructed motor-flight scenario, including one touch-and-go, a go-around,
  and a final 75-second stop. Replay 1×/10×/50×/100×, step one fix, pause or reset.
* The replay uses the original UTC timestamps even at accelerated speed; speed,
  course and vertical speed in IGC replay are derived from consecutive valid fixes
  no more than ten seconds apart. No validity/signature claim is made. V records
  are skipped, and duplicate or malformed records are reported. Missing speed
  remains unknown. Data gaps can affect the real detector's timing; do not score
  a gapped replay as a successful validation. End-of-file never forces a landing.
* GPS altitude and pressure altitude remain separate. The IGC GNSS altitude may be
  WGS84 ellipsoidal (FAI IGC FR technical specification, A4.1); the operator must
  supply a known MSL correction and confirm the first and last valid fix as
  test-airfield references, with elevations in ft MSL. For a long route a single
  correction may be inadequate. No automatic geoid conversion. The synthetic
  scenario uses a flat fictional terrain at 500 ft, not surveyed terrain.
* The production powered-aircraft detector is used without changing its 60-second
  full-stop threshold or touchdown heuristic. Touch-and-go and go-around detection
  still cannot prove physical wheel contact from GPS alone. The pending powered
  aircraft IGC recordings remain necessary for real trace validation.
* Current-fix conflict dry run uses the same forecast and height/obstacle/airspace
  calculations with the currently installed maps/settings; no speech, no live
  confirmations, no historic sector activation or coverage guarantee. Unknown
  data are not an all-clear. Historical weather and map reconstruction are excluded.

## Live observation changes
A stable recent turn rate derived from at least three tracks can add a second
path: limited 30 seconds of turn then straight continuation. The existing straight
hypothesis is retained, and both are sampled at five-second intervals with lateral
offsets. Exact spherical point-obstacle corridor intersections use both piecewise
paths. Five-second sampling does not guarantee discovery of small terrain/airspace
features. No turn-radius, aircraft performance, or traffic separation guarantee.
Sector suppression is still evaluated independently at each overlapping sample;
no cross-path suppression is inferred.

Visual/audio urgency: within 30 seconds, terrain > obstacle > airspace; then
longer-horizon observations in the same class order, then unresolved airspace
height. These are engineering heuristics, not certified warning thresholds.
The live voice scheduler retains pending observations until accepted by the
shared native Qt speech engine, suppresses persistent repeats, allows higher
priority to interrupt a lower-priority supplemental message, and retries interrupted
messages. Native notifications preempt supplemental ones; this does not control
external FLARM-device audio. No competing supplemental TTS instance.
Airspace switches, one-time/24h acknowledgment and explicit sector activation
remain available.

## Verification
- Node regression suite: parser edge cases, synthetic phases, turn/wrap/stale
  observations, audio queue/cooldown/escalation, previous planning tests.
- Qt test adapter added to tst_FlightDetector: one takeoff, one touch-and-go,
  go-around not counted, final stop gives two landings, reset empties test events.
- Local Qt toolchain unavailable: Android CI and physical device validation
  required, especially audio interruption, map queries, Android file picker and
  app performance. Experimental non-certified feature; not primary navigation
  or an airspace/terrain/traffic clearance or avoidance system.
