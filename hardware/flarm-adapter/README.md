# enrouteTB FLARM receive-only adapter — revision 0.2 (bench prototype)

**New default: Nordic nRF52832 BLE-only firmware and protected auxiliary-power daughterboard.** See [revision 0.2](power-rev02/README.md). The historic ESP32 notes below describe revision 0.1 USB-only comparison. Neither revision is released for flight.
**NOT APPROVED FOR FLIGHT. Do not connect this prototype to installed avionics
or aircraft power.** This is an experimental accessory, not a collision warning
device, and does not replace the primary FLARM display or lookout.

## Architecture
The app already uses Qt 6.9 Bluetooth, ConnectionScanner_Bluetooth,
TrafficDataSource_BluetoothLowEnergy (NUS and FFE0/FFE1),
TrafficDataSource_Abstract_FLARM (PFLAA/PFLAU, RMC/GGA, PGRMZ, PFLAE/PFLAV),
TrafficDataProvider and existing map/warning UI. The adapter exposes the existing
Simple UART service (FFE0, notify-only FFE1); no separate QML traffic model is
necessary. On supported platforms select the uniquely named enrouteTB-FLARM
source in the existing traffic receiver settings. iOS scanner remains disabled
in current upstream code; this prototype does not enable it. No cloud required.

Firmware: ESP32-C3-DevKitM-1, UART1 RX GPIO4, 8N1, no flow control; automatic
search 19200/38400/57600/115200/9600/4800, 3.5 s per candidate, two checksummed
recognized sentences to lock, 5 s silence before rescan. Only checksum-valid
sentences are sent after lock, segmented into at most 20-byte notifications.
The adapter never manufactures heartbeats, fixes, alarms or traffic; no write
characteristic or replay queue. BLE is not authenticated in this prototype;
unique name/identity selection is not cryptographic security. Test with only
one central at a time; congestion, loss, multi-central contention, throughput,
latency and recovery still require hardware measurement. ESP32 UART default TX
routing may exist internally; **no TX conductor or driver is routed to FLARM**.
No USB logging of received traffic.

Existing app displays targets, vertical separation and warnings, with a 5 s
PFLAU timeout. The accompanying Qt changes select by device identity instead
of name, retry stalled connections, clear partial frames on disconnect and
reject incomplete checksum fields. Existing traffic object expiry applies;
the BLE link itself does not imply fresh traffic. App-wide stale target
behavior, GPS source priority, warning display, duplicates and reconnect
behavior must be verified on a real device before any operational use.

## Build and bench test
- Install PlatformIO Core 6.1.18, then from firmware/: `pio run -e feather-nrf52832` (new default) or `pio run -e esp32-c3-devkitm-1` (legacy).
- With the correct board connected by USB only: `pio run -e feather-nrf52832 -t upload` (or explicitly select the legacy ESP32 environment).
- From this directory: `sh tests/run.sh` (C++17 compiler and Python 3).
- `python3 tests/simulator.py --seconds 30 --alarm` writes synthetic NMEA to
  stdout. Use `--port /dev/ttyUSB0 --baud 38400 --seconds 30 --drop-after 10`
  with pyserial and a separate USB-to-RS232 output connected only to J1 on a
  bench. Never attach the simulator to an aircraft FLARM or fly with it.
- Verify on app: report targets, alarm and GPS; remove cable, observe stale
  heartbeat and target timeout; change baud; reconnect; compare exact frames.
  Repeat with two identically named peripherals, wrong checksums, power cycling,
  high target counts, poor RF, app background/resume, denied permissions.
  Record results before merging and deployment.

## Carrier wiring (NOT a universal RJ cable)
The small routed KiCad carrier is a passive wiring board for external modules,
not an integrated avionics PCB. It deliberately omits aircraft power and RJ45,
so model-specific cables cannot be mistaken for network cables. Use independently
regulated USB bench power for ESP32. Verify MAX3232 receiver module operates from
3.3 V, has exposed R1IN/R1OUT and no backfeed paths (module-dependent).
Only the following harness conductors are populated:
- J1: 1 = RS232 signal from simulator; 2 = signal GND.
- J2: 1 = receiver R1IN; 2 = GND.
- J3: 1 = GND; 2 = module VCC (3.3 V); 3 = R1OUT (3.3 V logic).
- J4: 1 = ESP32 GND; 2 = ESP32 3V3; 3 = GPIO4 (UART RX).
Never connect RS232 directly to ESP32; leave all module driver outputs and
inputs disconnected from source cable. The board is not galvanically isolated.
No connection to 12/24 V or FLARM supply pins. Do not splice into an occupied port.

## Device-dependent connection options (reference only, not installation instructions)
- PowerFLARM Core: FTD-033 v1.1 §§5.3.6–7 documents independent RJ45 and DE9
  data ports. DE9: source TX pin 2, signal GND pin 5; RJ45: output to portable
  pin 3, GND pin 5 (international numbering). Older manuals use reversed
  numbering: verify connector orientation, actual revision and continuity first.
  Use an unused port only and keep the original display intact. No supply pins.
- Classic FLARM F4/F5 and similar: use full Power/Data port only if the
  actual hardware/manual permits an independent application; some extension
  ports output only PFLAU. Older RJ numbering varies; do not infer from Core.
- PowerFLARM Fusion: native Wi-Fi or Bluetooth Classic may already suffice.
- PowerFLARM Flex: native BLE FFE0/FFE1 may already suffice.
- LXNAV, LX Navigation, other OEM units: manufacturer-specific connectors and
  electrical levels. Obtain exact model, harness document and port settings.
- Verify NMEAOUT enables PFLAA, PFLAU and own-position sentences on the selected
  port. PFLAA requires at least 19.2 kbaud per FTD-012. No commands from adapter.

References:
- https://www.flarm.com/wp-content/uploads/2024/04/FTD-012-Data-Port-Interface-Control-Document-ICD.pdf
- https://www.flarm.com/wp-content/uploads/2024/04/FTD-033-PowerFLARM-Core-Installation-Manual.pdf
- https://www.flarm.com/wp-content/uploads/2025/09/FTD-115-FLARM-Hub-EFB-Guide-v1.01.pdf
- https://www.flarm.com/en/support/downloads/ (check current revision before work)

## Remaining engineering / gates
1. Electrical review: exact unit and available port, receiver loading while
   powered/unpowered, shorts/open circuit, backfeed, ground loops and isolation,
   connector keying, harness strain relief and continuity; verify no TX path.
2. Design a dedicated protected power stage for actual aircraft voltage and
   qualification requirements (fusing, reverse battery, transients, ESD,
   conducted/radiated emission and susceptibility); no generic DC/DC directly
   on aircraft bus. Review effects on FLARM, radio, transponder and GPS.
3. Hardware tests: current, thermal, startup/brownout, watchdog/reset behavior,
   BLE RSSI/range, antenna placement, sustained data rate and packet loss;
   record malformed data, delayed data and reconnect times.
4. Mechanical: confirm modules measured, enclosure clearance and mounting,
   material/fire performance, vibration and retention.
5. Ground operational test with approved test plan and independent FLARM display;
   obtain appropriate installation/airworthiness assessment and authorization
   before any installed or flight use. No flight release implied by DRC/ERC.
