// SPDX-License-Identifier: GPL-3.0-or-later
#include <Arduino.h>
#include <bluefruit.h>
#include "FlarmStream.h"

// Feather nRF52832: the default UART is shared with the onboard USB bridge.
// Move it to A0 (P0.02) RX and A1 (P0.03) TX. Only A0 is physically connected.
// A1 must remain unconnected, including on any future production PCB.
BLEService service(0xFFE0);
BLECharacteristic stream(0xFFE1);
flarm::Stream input;
flarm::BaudSearch search;

void configureUart() {
    if (Serial) Serial.end();
    input.reset();
    Serial.setPins(A0, A1);
    Serial.begin(search.baud(), SERIAL_8N1);
}

void setup() {
    char name[32];
    snprintf(name, sizeof(name), "enrouteTB-FLARM-%06lX",
             static_cast<unsigned long>(NRF_FICR->DEVICEID[0] & 0xFFFFFFu));

    // No Wi-Fi hardware or software. One BLE central, no write characteristic.
    Bluefruit.begin(1, 0);
    Bluefruit.autoConnLed(false);
    Bluefruit.setTxPower(0);
    Bluefruit.setName(name);
    service.begin();
    stream.setProperties(CHR_PROPS_NOTIFY);
    stream.setPermission(SECMODE_OPEN, SECMODE_NO_ACCESS);
    stream.setMaxLen(20);
    stream.begin();
    Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
    Bluefruit.Advertising.addService(service);
    Bluefruit.ScanResponse.addName();
    Bluefruit.Advertising.restartOnDisconnect(true);
    Bluefruit.Advertising.setInterval(160, 800);
    Bluefruit.Advertising.setFastTimeout(30);
    Bluefruit.Advertising.start(0);

    search.start(millis());
    configureUart();
}

void loop() {
    if (search.tick(millis())) configureUart();
    for (unsigned i=0; i<512 && Serial.available(); ++i) {
        input.feed(static_cast<char>(Serial.read()), [](const char* data, size_t n) {
            if (flarm::known(data,n)) search.observe(millis());
            if (!search.locked() || !Bluefruit.connected() || !stream.notifyEnabled()) return;
            for (size_t p=0; p<n && Bluefruit.connected() && stream.notifyEnabled(); p+=20) {
                size_t count = n-p < 20 ? n-p : 20;
                // Do not retry paused or dropped packets; the following '$'
                // resynchronizes the app's parser. Never generate a heartbeat.
                if (!stream.notify(data+p, static_cast<uint16_t>(count))) break;
            }
        });
    }
    delay(1);
}
