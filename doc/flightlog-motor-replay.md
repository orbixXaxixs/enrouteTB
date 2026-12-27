# Powered flight log: landing replay and loss of fixes

## Finding and limitations

Both contributed IGC recordings contain a plausible final landing; neither supplies a verified touch-and-go label. The shorter terminal trace stops at low taxi speed before the detector's 60 s confirmation; the longer one continues while stationary. A GPS height or ENL alone cannot prove wheel contact. Ground speed is not IAS. Do not treat ENL as a calibrated engine state or touchdown sensor.

The public repository receives only two short, quantized, relative-height/speed/time landing templates in FlightReplayProfiles.h. No original IGC, recorder IDs, pilot, call sign, dates, real coordinates, route or ENL is committed. A synthetic takeoff precedes the replay, using an arbitrary caller-selected origin. The templates are useful for regression, not evidence that a specific flight had a particular landing count.

## Rules

- Retain the usual 60 s low-speed full-stop timer, and retain one flight for short stop-and-go operations.
- A touchdown speed below the configured minimum airspeed (50 km/h fallback) must occur within 35 ft of the charted surface, and within 35 ft terrain AGL if available. A high-speed touch-and-go without this evidence remains uncertain and is not automatically counted.
- Missing ground speed does not confirm landing. Duplicate/non-increasing timestamps are ignored.
- If the stream ends, finalization is allowed only after at least 8 s of consecutive near-surface samples under 20 km/h, gaps at most 12 s, and a final speed under 10 km/h. The application session waits 20 s without a new position timestamp before using this evidence. Normal position fallback continues the flight. No extrapolation of position, speed, or time is performed. Loss while airborne or before sufficient taxi evidence leaves the flight open for pilot review. This does not cover destruction of the app process immediately after touch-down.
- Near-surface tests rely on valid altitude and a charted nearby airfield. Field elevation differs from the runway locally; thresholds are provisional. Not a safety-critical sensor or an automatic certified logbook.

## Replay

The Qt regression uses the same quantized profile arrays as the simulator. The test scenario uses a synthetic departure and checks a single flight/landing in both terminal patterns; for the truncated profile it explicitly invokes finishRecordingIfStopped. Additional tests cover short touch-and-go, stop-and-go, slow go-around and no speed / airborne loss.

Run `ctest --test-dir <build-directory> -R 'FlightDetector|FlightSession' --output-on-failure`, or `tst_FlightDetector replayLandingProfiles recordingEndsDuringTaxi slowGoAroundAboveSurface`.

For the existing C++ traffic simulator, call `setLandingReplay(origin, truncated)` with a synthetic airfield coordinate including elevation, then `connectToTrafficReceiver()`. The simulator sends timed synthetic fixes, stops at EOF, and can be reset using `clearLandingReplay()`. There is no new QML menu in this change. Use only in isolated test/simulation environments, never during a real flight or with a live logbook.

## Validation

Local IGC parsing and profile extraction completed; a standalone C++20 check compiled the profile arrays and checked the threshold predicates for the long (normal confirmation) and truncated (loss-only confirmation) samples. This is not a test of the actual Qt detector. Qt 6.9 development kit and CMake are unavailable in the analysis environment; the newly added Qt regression and existing tests still need to be executed in CI or on a Qt-equipped host. No APK or flight-ready release is produced.
