# NBG branch integration audit — 2026-12-28

Baseline: NBG Build #25, commit 377fec81a6dc658cdcf06c5b5b5024a226746bec.
Backup: backup/nbg-build25-20261228.
Source: test/vereinsflieger-upload, commit de2705f2a688f130892e42813e817b7a81805020.

## Branch comparison relative to baseline

| Branch | Ahead / behind | Findings and decision |
|---|---:|---|
| test/vereinsflieger-upload | 2 / 2 | Tested Vereinsflieger client, protocol, import/export, engine time, editor, SQLite migration, alias mapping, and tests. Integrate functional changes; exclude temporary package/signing configuration. |
| test/vereinsflieger-android | 3 / 3 | Earlier test branch plus divergent build/signing, forecast/planning and flight-log files. Do not copy its pipeline; use latest upload branch as feature source. |
| feature/vereinsflieger-flightlog | 4 / 14 | Earlier integration plus divergent planning, forecast, manifest and workflow changes; review separately if needed, not blanket-merge. |
| feature/flarm-ble-adapter | 2 / 27 | Firmware, ESP32/nRF52, KiCad schematic/PCB, BOM, power revision, enclosure, simulator and app BLE/FLARM modifications remain separate. Bench and compatibility validation required. Not merged. |
| flightlog-motor-igc-replay | 1 / 27 | Motor replay profiles, detector/session and simulated traffic changes, tests. Not merged; review against existing NBG flight detection and replay. |
| feature/wind-forecast-overlay | 0 / 24 | Ancestor; no unique commits. |
| niederberg | 0 / 2 | Ancestor; no unique commits. |
| main | 0 / 27 | Ancestor; no unique commits. |

Counts are the GitHub compare results against the baseline, not a feature-completeness measure.
The two earlier Vereinsflieger branches may have overlapping/equivalent changes; only the tested upload branch is selected. No other branch was merged.

## Integration choices

Three-way merge against the shared ancestor; keep both OperaRadarHistory and new engine/schema/Vereinsflieger tests in tests/CMakeLists.txt.
Retain existing stable Android package, Gradle and signed workflow; do not promote test APK identifiers. Enable the already-tested upload implementation explicitly for normal NBG Android builds, not the temporary test app.
Enable standalone mocked REST CI for nbg. No real API calls, credentials or flight writes during development.
Local engine-time C++ static assertions and SQLite migration tests passed. Full Qt build and mocked REST tests require GitHub CI; device update and live authorized flight check remain outstanding.
