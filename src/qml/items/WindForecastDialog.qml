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
    property string section: "wind"
    title: section === "radar" ? qsTr("Radar · Einstellungen") : qsTr("Wind · Datenabruf")
    modal: true
    standardButtons: Dialog.Close
    width: Math.min(parent.width - 24, 460)
    anchors.centerIn: parent

    height: Math.min(parent.height - 24, windControls.implicitHeight + 120)

    contentItem: ScrollView {
        id: advancedScroll
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        contentWidth: availableWidth
        ColumnLayout {
        id: windControls
        width: advancedScroll.availableWidth
        spacing: 6
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.section === "wind"
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.bold: true; text: qsTr("Wind · Gebiet laden") }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: ["DWD ICON-EU", "DWD ICON-D2", "ECMWF IFS 0.25°"][Math.max(0,Math.min(2,Global.mapWindModelIndex))] }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: qsTr("Beim Abruf werden 25 gerundete Koordinaten um die Kartenmitte (0,01°) an Open-Meteo gesendet. Kostenloser Dienst nur für nichtkommerzielle Nutzung; Nutzungsbedingungen beachten. Keine kontinuierliche Positionsübertragung.")
        }
        RowLayout {
            Layout.fillWidth: true
            CheckBox { id: consent; Accessible.name: qsTr("Übermittlung erlauben") }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Ich erlaube die Übermittlung und akzeptiere die Nutzungsbedingungen") }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Button {
                Layout.fillWidth: true
                text: qsTr("Gebiet laden")
                enabled: consent.checked && !ForecastWindProvider.busy && root.mapView.mapReady
                onClicked: {
                    const spacing = Math.max(0.1, Math.min(4, Math.max(root.mapView.width,root.mapView.height) /
                                          Math.max(1,root.mapView.pixelPer10km) * 10 / 300))
                    const center = root.mapView.center
                    ForecastWindProvider.request(Math.round(center.latitude*100)/100, Math.round(center.longitude*100)/100, Math.round(spacing*100)/100,
                                                 ["icon_eu", "dwd_icon_d2", "ecmwf_ifs025"][Math.max(0,Math.min(2,Global.mapWindModelIndex))])
                    root.overlay.visible = true
                    consent.checked = false
                }
            }
            Button {
                Layout.fillWidth: true
                text: qsTr("Windcache löschen")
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
            text: qsTr("Interpolierte Modellvorhersage, keine Windmessung oder amtliches Flugwetterbriefing. Fehlende Werte bleiben leer. Quelle: Open-Meteo; DWD / ECMWF (CC BY 4.0).")
        }

        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.section === "radar"
        Label { text: qsTr("Niederschlagsradar"); font.bold: true }
        ComboBox {
            Layout.fillWidth: true
            model: [qsTr("Automatisch: DWD regional / OPERA Europa"), qsTr("Nur DWD RY"), qsTr("Nur OPERA")]
            currentIndex: OperaRadarProvider.sourceMode
            onActivated: OperaRadarProvider.sourceMode = currentIndex
        }
        RowLayout {
            Layout.fillWidth: true
        CheckBox {
            Accessible.name: qsTr("Radar-Sparmodus (1536 × 1536; aus: 2560 × 2560)")
            enabled: OperaRadarProvider.enabled && !OperaRadarProvider.busy
            checked: OperaRadarProvider.ecoMode
            onToggled: OperaRadarProvider.ecoMode=checked
        }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Radar-Sparmodus (1536 × 1536; aus: 2560 × 2560)") }
        }
        RowLayout {
            Layout.fillWidth: true
        CheckBox {
            Accessible.name: qsTr("Automatisch aktualisieren (DWD 5 / OPERA 15 min)")
            enabled: OperaRadarProvider.enabled
            checked: root.precipitationOverlay.autoRefresh
            onToggled: Global.mapRadarAutoRefresh=checked
        }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Automatisch aktualisieren (DWD 5 / OPERA 15 min)") }
        }
        Button {
            text: qsTr("Radar jetzt aktualisieren")
            enabled: OperaRadarProvider.enabled && !OperaRadarProvider.busy
            onClicked: OperaRadarProvider.request()
        }
        Button {
            text: qsTr("Radarcache löschen")
            enabled: !OperaRadarProvider.busy
            onClicked: OperaRadarProvider.clearCache()
        }
        Label { text: qsTr("Radardeckkraft: %1%").arg(Math.round(root.precipitationOverlay.transparency*100)) }
        Slider {
            Layout.fillWidth: true
            enabled: OperaRadarProvider.enabled
            from: 0.2; to: 0.8; value: root.precipitationOverlay.transparency
            onMoved: Global.mapRadarOpacity=value
        }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            text: (OperaRadarProvider.available ? OperaRadarProvider.status : qsTr("Radar-Decoder in diesem Build nicht verfügbar")) + "\n" +
                qsTr("Öffentliche DWD RY / EUMETNET OPERA RATE Messdaten, CC BY 4.0, lokal verarbeitet. Grau: keine Daten; transparente Bereiche sind keine Entwarnung. Aktuelle Aufnahme verfällt nach 15 min (DWD) bzw. 30 min (OPERA). Archiv bis 60 min, keine Vorhersage. Nicht zur taktischen Wetterumfliegung.")
        }
        }
        Button {
            visible: root.section === "wind"
            text: qsTr("Nutzungsbedingungen")
            onClicked: Global.openExternally("https://open-meteo.com/en/terms")
        }
        }
    }
}

