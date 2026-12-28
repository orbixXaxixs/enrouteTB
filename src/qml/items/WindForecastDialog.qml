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
    required property OperaRadarOverlay precipitationOverlay
    title: qsTr("Weather · experimental")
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
            model: ["DWD ICON-EU", "DWD ICON-D2 (regional)", "ECMWF IFS 0.25° (Open Data)"]
            onActivated: if (currentIndex === 1 && ForecastWindProvider.leadHours > 47) ForecastWindProvider.leadHours = 47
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
            to: modelChoice.currentIndex === 1 ? 47 : 72
            stepSize: 1
            value: ForecastWindProvider.leadHours
            onMoved: ForecastWindProvider.leadHours = Math.round(value)
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Download sends a 25-point grid around the map centre (rounded to 0.01°) to Open-Meteo. Free service only for non-commercial use; consult its terms. No continuous location tracking.")
        }
        CheckBox {
            id: consent
            Layout.fillWidth: true
            text: qsTr("I allow sending the map grid to Open-Meteo and accept its terms")
        }
        RowLayout {
            Button {
                text: qsTr("Download area")
                enabled: consent.checked && !ForecastWindProvider.busy && root.mapView.mapReady
                onClicked: {
                    const spacing = Math.max(0.1, Math.min(4, Math.max(root.mapView.width,root.mapView.height) /
                                          Math.max(1,root.mapView.pixelPer10km) * 10 / 300))
                    const center = root.mapView.center
                    ForecastWindProvider.request(Math.round(center.latitude*100)/100, Math.round(center.longitude*100)/100, Math.round(spacing*100)/100,
                                                 ["icon_eu", "dwd_icon_d2", "ecmwf_ifs025"][modelChoice.currentIndex])
                    root.overlay.visible = true
                    consent.checked = false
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

        Label { text: qsTr("Precipitation radar"); font.bold: true }
        ComboBox {
            Layout.fillWidth: true
            model: [qsTr("Automatic: DWD regional / OPERA Europe"), qsTr("DWD RY only"), qsTr("OPERA only")]
            currentIndex: OperaRadarProvider.sourceMode
            onActivated: OperaRadarProvider.sourceMode = currentIndex
        }
        CheckBox {
            text: qsTr("Enable radar (direct public data)")
            enabled: OperaRadarProvider.available
            checked: OperaRadarProvider.enabled
            onToggled: {
                if (checked) root.precipitationOverlay.updateSource()
                OperaRadarProvider.enabled=checked
                if(checked && OperaRadarProvider.enabled && OperaRadarProvider.observed===0)
                    OperaRadarProvider.request()
            }
        }
        CheckBox {
            text: qsTr("Radar battery saver (1536 × 1536; off = detailed 2560 × 2560)")
            enabled: OperaRadarProvider.enabled && !OperaRadarProvider.busy
            checked: OperaRadarProvider.ecoMode
            onToggled: OperaRadarProvider.ecoMode=checked
        }
        CheckBox {
            text: qsTr("Automatic refresh (DWD 5 / OPERA 15 min)")
            enabled: OperaRadarProvider.enabled
            checked: root.precipitationOverlay.autoRefresh
            onToggled: root.precipitationOverlay.autoRefresh=checked
        }
        Button {
            text: qsTr("Refresh radar now")
            enabled: OperaRadarProvider.enabled && !OperaRadarProvider.busy
            onClicked: OperaRadarProvider.request()
        }
        Button {
            text: qsTr("Clear radar cache")
            enabled: !OperaRadarProvider.busy
            onClicked: OperaRadarProvider.clearCache()
        }
        Label { text: qsTr("Radar opacity: %1%").arg(Math.round(root.precipitationOverlay.transparency*100)) }
        Slider {
            Layout.fillWidth: true
            enabled: OperaRadarProvider.enabled
            from: 0.2; to: 0.8; value: root.precipitationOverlay.transparency
            onMoved: root.precipitationOverlay.transparency=value
        }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            text: (OperaRadarProvider.available ? OperaRadarProvider.status : qsTr("Native radar decoder unavailable in this build")) + "\n" +
                qsTr("Direct public DWD RY / EUMETNET OPERA RATE data, CC BY 4.0, processed on this device. Radar and automatic refresh are off by default. Light blue ≥0.1, blue ≥0.5, green ≥2, yellow ≥5, orange ≥10, red ≥25, purple ≥50 mm/h. Grey: no data; transparent dry pixels are not proof of safe weather. Latest observation expires after 15 min (DWD) or 30 min (OPERA). Archive up to 60 minutes; no forecast from this product. Not for tactical weather avoidance.")
        }
        Button {
            text: qsTr("Service terms")
            onClicked: Global.openExternally("https://open-meteo.com/en/terms")
        }
        }
    }
}
