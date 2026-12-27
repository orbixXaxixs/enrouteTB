# Revision 0.2 — BLE-only FLARM-powered laboratory development
**No aircraft connection or purchase authorization. Prototype check files, not a released avionics product.**
The board is a 33 × 24 mm 2-layer *power daughterboard*, used together
with the existing receive-only carrier and external S7V8F5 / nRF52 Feather.
An integrated one-board production layout remains a later step after testing.

## New firmware
Default PlatformIO environment `feather-nrf52832`: Adafruit nRF52832 Feather,
Nordic BLE radio only (no Wi-Fi hardware); same FFE0/FFE1 notify-only profile.
Existing C++ framing/baud search reused. UART remapped from shared USB bridge
to Feather A0/RX (P0.02), A1/TX (P0.03) must be left physically unconnected.
Existing carrier J4: GND, Feather 3V output, A0; no TX. Feather 3V output feeds
MAX3232 module only (verify input/current). USB programming uses independent PC;
disconnect AUX power harness before plugging PC USB. Never connect two supplies.
ESP32 environment retained solely as USB-powered bench comparison, not FLARM-powered.
No Wi-Fi code used by either firmware.

## Supply topology (bench source only)
Regulated 3.0 V or 5.0 V auxiliary supply simulation -> Q1 AO3401A reverse polarity
MOSFET -> TPS2553DBV-1 latch-off current-limited switch -> external Pololu S7V8F5
buck-boost to 5 V -> power-only USB cable -> Feather onboard regulator -> 3.3 V.
Do not connect 12/24 V or raw battery to J1. The input is not protected against
sustained overvoltage or all single faults. No galvanic isolation. Component
selection and electrical performance are unverified on physical hardware.

- J1: regulated 3–5 V AUX_IN and GND.
- J2: LIMITED and GND connect to S7V8F5 VIN and GND (SHDN left per module manual).
- J3: 5V_BENCH and GND connect to S7V8F5 VOUT and GND.
- J4: 5V_BENCH and GND connect to a power-only USB plug for Feather.
- R1 210 kΩ 1%: TI datasheet gives 110–150 mA threshold at nominal RILIM.
  Verify resistor tolerance and temperature, inrush and peak current; do NOT
  rely on this as an absolute instantaneous current clamp. The MCU board
  may cause latch-off on startup, particularly at 3 V. Cycle the supply
  only after disconnecting and diagnosing any fault.
- Q1 blocks reversed input polarity in the intended topology, U1 reverse
  comparator/latch protects against some backfeed conditions; verify actual
  reverse current, fault response and voltage drops across all power states.
- External converter datasheet input min 2.7 V; source sag and drop across
  protection need testing at 3 V. J1 input must remain in rated range.

## FLARM device gates
Classic hardware revision unknown: manual confirms regulated 3 V auxiliary
output but no reliable current allowance has been established. Explicitly
**not enabled for a real Classic FLARM** until allowable load including shared
display consumption, correct port, actual pin numbering and failure effects
are documented. Old 4800 baud extension port unsuitable for full traffic.
PowerFLARM Core: 3 V 200 mA per documented DE9 port; 5 V 700 mA shared with USB;
exact device/version and remaining budget still required. Portable/Fusion:
separate model documentation, not assumed interchangeable. No passive Y split.
Use unused approved port; never attach to occupied port with existing display.

## Acceptance targets, not measurements
At a current-limited bench source, compare ESP32 BLE-only on USB against nRF52
Feather with same NMEA stream and same connected phone. Measure input current
at 3 V and 5 V, average/peak/inrush, at least 60 minutes sustained traffic.
Provisional goal <40 mA average at 3 V input, <100 mA sustained/peak (verify
high-bandwidth scope, not only a multimeter). No latch on startup. If not
achievable, use a bare approved nRF52 module with low-Iq 3.3 V supply or revisit
the entire power budget, not the protection setting. No radio, GPS or FLARM
interference, no backfeed/short impact on other equipment, no unreliable data.
Record device model, firmware, supply conditions, receiver load, RF and errors.
Professional installation review and applicable authorization before flight.

## Manufacturing review
`sh export-bench.sh` exports Gerbers / drill / placement CSV after ERC, DRC and
netlist checks. Files are for quotation/engineering review only; order after
independent electronics review, load measurements and layout approval.
BOM below is the component list, no manufacturer stock/assembly price verified.
Use one-sided SMT assembly if available, headers can be installed by hand.
Plan 5 boards (4 prototypes plus reserve). PCB fabrication/assembly is not
a flightworthiness assessment or test. No production product ordered.

Sources:
- https://www.flarm.com/wp-content/uploads/2024/04/FLARM_InstallationManual_D.pdf
- https://www.flarm.com/wp-content/uploads/2024/04/FTD-033-PowerFLARM-Core-Installation-Manual.pdf
- https://www.ti.com/lit/ds/symlink/tps2553.pdf
- https://www.pololu.com/product/2123
- https://docs.nordicsemi.com/r/bundle/ps_nrf52832/page/nrf52832_ps.html
- https://docs.platformio.org/en/latest/boards/nordicnrf52/adafruit_feather_nrf52832.html
