// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Material
import akaflieg_freiburg.enroute
import "."

// Optional weather layers. Instantiated via a dynamic Loader so a broken
// weather module cannot prevent the moving map and controls from loading.
Item {
    id: weather
    objectName: "weatherMapOverlays"
    required property FlightMap mapView

    function openDialog() { windDialog.open() }

    OperaRadarOverlay {
        id: radarOverlay
        anchors.fill: parent
        mapView: weather.mapView
        visible: OperaRadarProvider.enabled
    }

    WindMapOverlay {
        id: windOverlay
        anchors.fill: parent
        mapView: weather.mapView
        visible: false
    }

    WindForecastDialog {
        id: windDialog
        mapView: weather.mapView
        overlay: windOverlay
        precipitationOverlay: radarOverlay
    }

    Label {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: SafeInsets.top + 4
        width: Math.min(implicitWidth, parent.width * 0.65)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        padding: 5
        visible: windOverlay.visible || radarOverlay.visible
        color: "white"
        background: Rectangle { color: "#cc203040"; radius: 5 }
        text: {
            let radarText = ""
            if (radarOverlay.visible)
                radarText = radarOverlay.renderable ? qsTr("OPERA / EUMETNET · CC BY 4.0 · %1 UTC · Grey: no data")
                    .arg(new Date(OperaRadarProvider.observed*1000).toISOString().slice(11,16)) :
                    qsTr("OPERA: no current observation")
            if (!windOverlay.visible) return radarText
            const data = windOverlay.forecastData
            const prefix = radarText ? radarText + "\n" : ""
            if (ForecastWindProvider.busy)
                return prefix + qsTr("Wind: downloading forecast…")
            if (!data)
                return prefix + ForecastWindProvider.status
            if (windOverlay.values.length !== 25)
                return prefix + qsTr("Wind: cached forecast expired — download again")
            if (windOverlay.validCount === 0)
                return prefix + qsTr("Wind: no valid values at selected altitude or time")
            if (!windOverlay.centerCovered)
                return prefix + qsTr("Wind: map centre outside valid forecast coverage — download this area or change altitude")
            return radarText + (radarText ? "\n" : "") + (data.model === "icon_eu" ? "DWD ICON-EU" : "ECMWF IFS 0.25°")
                + " / Open-Meteo\n" + new Date(windOverlay.forecastTime*1000).toISOString().slice(0,16).replace("T"," ") + " UTC"
                + " · " + (ForecastWindProvider.altitudeFeet === 0 ? qsTr("Ground") : ForecastWindProvider.altitudeFeet + " ft MSL")
                + "\n" + qsTr("Downloaded %1 h ago · model run unknown").arg(Math.floor((windOverlay.now-data.downloaded)/3600))
                + "\n" + qsTr("Blue <10 · teal 10–19 · green 20–29 · amber 30–39 · red ≥40 kt")
        }
    }

}
