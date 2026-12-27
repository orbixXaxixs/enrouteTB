// SPDX-License-Identifier: GPL-3.0-or-later
#include <Arduino.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLE2902.h>
#include <atomic>
#include "FlarmStream.h"

// GPIO4 receives 3.3 V logic from the RS232 RECEIVER only.
// No TX pin is wired to the carrier or to the FLARM.
constexpr int rxPin=4;
HardwareSerial flarmUart(1);
flarm::Stream input;
flarm::BaudSearch search;
BLECharacteristic* tx=nullptr;
BLE2902* cccd=nullptr;
std::atomic<bool> connected{false}, restartAdvertising{false};
class ServerCallbacks : public BLEServerCallbacks {
    void onConnect(BLEServer*) override { connected=true; }
    void onDisconnect(BLEServer*) override {
        connected=false;
        restartAdvertising=true;
    }
};
void configureUart() {
    flarmUart.end();
    input.reset();
    flarmUart.setRxBufferSize(2048);
    flarmUart.begin(search.baud(), SERIAL_8N1, rxPin, -1);
}
void setup() {
    char name[32];
    snprintf(name,sizeof(name),"enrouteTB-FLARM-%06lX",
             static_cast<unsigned long>(ESP.getEfuseMac() & 0xFFFFFF));
    BLEDevice::init(name);
    auto* server=BLEDevice::createServer();
    server->setCallbacks(new ServerCallbacks);
    auto* service=server->createService("0000ffe0-0000-1000-8000-00805f9b34fb");
    tx=service->createCharacteristic("0000ffe1-0000-1000-8000-00805f9b34fb",
                                     BLECharacteristic::PROPERTY_NOTIFY);
    cccd=new BLE2902();
    tx->addDescriptor(cccd);
    service->start();
    auto* advertising=BLEDevice::getAdvertising();
    advertising->addServiceUUID(service->getUUID());
    advertising->setScanResponse(true);
    advertising->start();
    search.start(millis());
    configureUart();
}
void loop() {
    if (restartAdvertising.exchange(false)) {
        cccd->setNotifications(false);
        BLEDevice::startAdvertising();
    }
    if (search.tick(millis())) configureUart();
    // Bound the work per loop so silence/connection state is checked regularly.
    for (unsigned i=0;i<512 && flarmUart.available();++i) {
        input.feed(static_cast<char>(flarmUart.read()), [](const char* data,size_t n) {
            if (flarm::known(data,n)) search.observe(millis());
            if (!search.locked() || !connected || !cccd->getNotifications()) return;
            // Default ATT MTU is 23, so 20 bytes is safe without negotiation.
            // Never queue sentences for later replay after reconnection.
            for (size_t p=0;p<n && connected && cccd->getNotifications();p+=20) {
                tx->setValue(reinterpret_cast<uint8_t*>(const_cast<char*>(data+p)), min(size_t(20),n-p));
                tx->notify();
                delay(1);
            }
        });
    }
    delay(1);
}
