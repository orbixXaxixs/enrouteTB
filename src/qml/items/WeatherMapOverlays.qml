// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "."
import "WindForecastMath.js" as WindMath

// Optional weather layers. Instantiated via a dynamic Loader so a broken
// weather module cannot prevent the moving map and controls from loading.
Item {
    id: weather
    objectName: "weatherMapOverlays"
    required property FlightMap mapView

    property Component radarControls: radarControlsComponent
    function openDialog() { windDialog.open() }
    function toggleRadar() {
        if (!OperaRadarProvider.enabled) radarOverlay.updateSource()
        OperaRadarProvider.enabled = !OperaRadarProvider.enabled
        if (OperaRadarProvider.enabled && !radarOverlay.fresh)
            OperaRadarProvider.request()
    }

    Component {
        id: radarControlsComponent
        Pane {
            id: radarPanel
            padding: 6
            Material.elevation: 1
            contentItem: ColumnLayout {
                spacing: 2
                Label {
                    Layout.fillWidth: true
                    font.bold: true
                    wrapMode: Text.WordWrap
                    text: !radarOverlay.renderable ? (weather.mapView.rasterActive ? qsTr("Radar hidden on raster chart") : qsTr("Radar: no current observation"))
                        : qsTr("%1 UTC · %2 min old%3").arg(radarOverlay.utc(radarOverlay.selected))
                            .arg(Math.floor((radarOverlay.now-radarOverlay.selected)/60))
                            .arg(radarOverlay.selected === OperaRadarProvider.observed ? qsTr(" · latest") : qsTr(" · archive"))
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Button {
                        text: radarOverlay.playing ? "Ⅱ" : "▶"
                        Accessible.name: radarOverlay.playing ? qsTr("Pause radar") : qsTr("Play radar")
                        enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                        onClicked: radarOverlay.togglePlayback()
                    }
                    Slider {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        from: 0
                        to: Math.max(1, radarOverlay.frameTimes.length-1)
                        stepSize: 1
                        snapMode: Slider.SnapAlways
                        value: radarOverlay.frameIndex
                        enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                        Accessible.name: qsTr("Radar observation time")
                        onMoved: { radarOverlay.playing=false; radarOverlay.select(Math.round(value)) }
                    }
                    ToolButton {
                        text: qsTr("Latest")
                        enabled: radarOverlay.renderable
                        onClicked: { radarOverlay.playing=false; OperaRadarProvider.selectFrame(0) }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        font.pixelSize: 11
                        text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[0]) : "—"
                    }
                    Label { font.pixelSize: 11; text: qsTr("UTC") }
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignRight
                        font.pixelSize: 11
                        text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[radarOverlay.frameTimes.length-1]) : "—"
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    height: 8
                    color: "transparent"
                    Row {
                        anchors.fill: parent
                        Repeater {
                            model: ["#69bdeb","#329ad5","#59b86d","#efd44d","#ef913d","#d94b55","#9639a5"]
                            Rectangle { required property string modelData; width: radarPanel.availableWidth/7; height: 8; color: modelData }
                        }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    text: qsTr("0.1 / 0.5 / 2 / 5 / 10 / 25 / 50 mm/h · grey: no data")
                }
                Button {
                    Layout.fillWidth: true
                    text: OperaRadarProvider.busy ? qsTr("Downloading radar…") : qsTr("Load radar history")
                    enabled: !OperaRadarProvider.busy
                    onClicked: OperaRadarProvider.requestHistory()
                }
                Label {
                    Layout.fillWidth: true
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    text: radarOverlay.sourceLabel + " · " + OperaRadarProvider.status + "\n" + (OperaRadarProvider.source === "DWD RY" ? qsTr("DWD / Deutscher Wetterdienst · CC BY 4.0 · observations only") : qsTr("OPERA / EUMETNET · CC BY 4.0 · observations only"))
                }
            }
        }
    }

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
        visible: windOverlay.visible
        color: "white"
        background: Rectangle { color: "#cc203040"; radius: 5 }
        text: {
            let radarText = ""
            if (radarOverlay.visible)
                radarText = radarOverlay.sourceLabel + qsTr(" radar · see timeline")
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
            return radarText + (radarText ? "\n" : "") + WindMath.modelName(data)
                + " / Open-Meteo\n" + new Date(windOverlay.forecastTime*1000).toISOString().slice(0,16).replace("T"," ") + " UTC"
                + " · " + (ForecastWindProvider.altitudeFeet === 0 ? qsTr("Ground") : ForecastWindProvider.altitudeFeet + " ft MSL")
                + "\n" + qsTr("Downloaded %1 h ago · model run unknown").arg(Math.floor((windOverlay.now-data.downloaded)/3600))
                + "\n" + qsTr("Blue <10 · teal 10–19 · green 20–29 · amber 30–39 · red ≥40 kt")
        }
    }

}
