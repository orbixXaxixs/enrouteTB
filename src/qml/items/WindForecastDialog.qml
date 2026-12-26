// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "WindForecastMath.js" as WindMath

Dialog {
    id: root
    required property FlightMap mapView
    required property WindMapOverlay overlay
    title: qsTr("Wind forecast · experimental")
    modal: true
    standardButtons: Dialog.Close
    width: Math.min(parent.width - 24, 460)
    anchors.centerIn: parent

    height: Math.min(parent.height - 24, windControls.implicitHeight + 120)

    contentItem: ScrollView {
        clip: true
        contentWidth: availableWidth
        ColumnLayout {
        id: windControls
        width: parent.width
        spacing: 6
        CheckBox {
            text: qsTr("Show wind on map")
            checked: root.overlay.visible
            onToggled: root.overlay.visible = checked
        }
        CheckBox {
            text: qsTr("Animated flow (off = arrows)")
            checked: root.overlay.animated
            onToggled: root.overlay.animated = checked
        }
        Label { text: qsTr("Forecast model") }
        ComboBox {
            id: modelChoice
            Layout.fillWidth: true
            model: ["DWD ICON-EU", "ECMWF IFS 0.25° (Open Data)"]
        }
        Label { text: qsTr("Altitude (MSL; ground = 10 m AGL)") }
        ComboBox {
            id: altitude
            Layout.fillWidth: true
            model: [0,1000,2000,3000,5000,7000,10000,15000]
            currentIndex: model.indexOf(ForecastWindProvider.altitudeFeet)
            displayText: currentValue === 0 ? qsTr("Ground") : currentValue + " ft"
            onActivated: ForecastWindProvider.altitudeFeet = currentValue
            delegate: ItemDelegate {
                required property int modelData
                text: modelData === 0 ? qsTr("Ground") : modelData + " ft"
                width: altitude.width
            }
        }
        Label {
            text: qsTr("Forecast time: +%1 h (UTC)").arg(ForecastWindProvider.leadHours)
        }
        Slider {
            Layout.fillWidth: true
            from: 0
            to: 72
            stepSize: 1
            value: ForecastWindProvider.leadHours
            onMoved: ForecastWindProvider.leadHours = Math.round(value)
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Download sends a 25-point grid around the map centre to Open-Meteo. Free service only for non-commercial use; consult its terms. No continuous location tracking.")
        }
        CheckBox {
            id: consent
            Layout.fillWidth: true
            text: qsTr("I accept the service terms for this download")
        }
        RowLayout {
            Button {
                text: qsTr("Download area")
                enabled: consent.checked && !ForecastWindProvider.busy && root.mapView.mapReady
                onClicked: {
                    const spacing = Math.max(0.1, Math.min(4, Math.max(root.mapView.width,root.mapView.height) /
                                          Math.max(1,root.mapView.pixelPer10km) * 10 / 300))
                    const center = root.mapView.center
                    ForecastWindProvider.request(center.latitude, center.longitude, spacing,
                                                 modelChoice.currentIndex === 0 ? "icon_eu" : "ecmwf_ifs025")
                    root.overlay.visible = true
                }
            }
            Button {
                text: qsTr("Clear cache")
                enabled: !ForecastWindProvider.busy
                onClicked: ForecastWindProvider.clearCache()
            }
        }
        BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            running: ForecastWindProvider.busy
            visible: running
        }
        Label {
            Layout.fillWidth: true
            text: ForecastWindProvider.status
            wrapMode: Text.WordWrap
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Interpolated model forecast, not observed wind or an official aviation briefing. Missing / out-of-area values are blank. Source: Open-Meteo; DWD / ECMWF (CC BY 4.0).")
        }
        Button {
            text: qsTr("Service terms")
            onClicked: Qt.openUrlExternally("https://open-meteo.com/en/terms")
        }
        }
    }
}
