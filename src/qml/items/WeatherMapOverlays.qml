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

    property Component weatherControls: weatherControlsComponent
    property string currentPanel: ""
    readonly property bool windEnabled: windOverlay.visible
    readonly property var altitudes: [0,1000,2000,3000,5000,7000,10000,15000]
    Component.onCompleted: {
        if (altitudes.includes(Global.mapWindAltitude)) ForecastWindProvider.altitudeFeet = Global.mapWindAltitude
        ForecastWindProvider.leadHours = Math.max(0, Math.min(Global.mapWindModelIndex === 1 ? 47 : 72, Global.mapWindLeadHours))
    }
    Connections {
        target: ForecastWindProvider
        function onAltitudeFeetChanged() { Global.mapWindAltitude = ForecastWindProvider.altitudeFeet }
        function onLeadHoursChanged() { Global.mapWindLeadHours = ForecastWindProvider.leadHours }
    }
    function openPanel(name) { currentPanel = currentPanel === name ? "" : name }
    function setRadar(enabled) {
        if (enabled === OperaRadarProvider.enabled) return
        if (enabled) radarOverlay.updateSource()
        OperaRadarProvider.enabled = enabled
        if (enabled && !radarOverlay.fresh) OperaRadarProvider.request()
    }
    function changeAltitude(delta) {
        let i = altitudes.indexOf(ForecastWindProvider.altitudeFeet)
        ForecastWindProvider.altitudeFeet = altitudes[Math.max(0, Math.min(altitudes.length-1, i+delta))]
    }
    readonly property string radarStatus: !OperaRadarProvider.enabled ? qsTr("Aus") :
        !radarOverlay.renderable ? (mapView.rasterActive ? qsTr("Auf Rasterkarte ausgeblendet") :
        OperaRadarProvider.busy ? qsTr("Radar wird geladen …") : qsTr("Keine aktuellen Radardaten")) :
        qsTr("%1 UTC · vor %2 min%3").arg(radarOverlay.utc(radarOverlay.selected))
            .arg(Math.floor((radarOverlay.now-radarOverlay.selected)/60))
            .arg(radarOverlay.selected === OperaRadarProvider.observed ? qsTr(" · Aktuell") : qsTr(" · Archiv"))
    readonly property string windAltitude: ForecastWindProvider.altitudeFeet === 0 ? qsTr("Boden (10 m AGL)") : ForecastWindProvider.altitudeFeet + " ft MSL"
    readonly property string windStatus: !windEnabled ? qsTr("Aus") :
        ForecastWindProvider.busy ? qsTr("Vorhersage wird geladen …") :
        !windOverlay.forecastData ? qsTr("Keine Winddaten · Gebiet laden") :
        windOverlay.values.length !== 25 ? qsTr("Vorhersage veraltet") :
        windOverlay.validCount === 0 || !windOverlay.centerCovered ? qsTr("Keine gültigen Winddaten hier") :
        windAltitude + " · +" + ForecastWindProvider.leadHours + " h"
    readonly property string windDetails: windOverlay.forecastData ? WindMath.modelName(windOverlay.forecastData) +
        " / Open-Meteo · " + new Date(windOverlay.forecastTime*1000).toISOString().slice(0,16).replace("T"," ") +
        " UTC · " + qsTr("Vor %1 h geladen · Modelllauf unbekannt").arg(Math.floor((windOverlay.now-windOverlay.forecastData.downloaded)/3600)) : ForecastWindProvider.status

    Component {
        id: weatherControlsComponent
        ScrollView {
            id: weatherScroll
            readonly property bool hasContent: OperaRadarProvider.enabled || weather.windEnabled || weather.currentPanel !== ""
            contentWidth: availableWidth
            implicitHeight: weatherCards.implicitHeight
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                id: weatherCards
                width: weatherScroll.availableWidth
                spacing: 4
                Pane {
                    id: radarPanel
                    Layout.fillWidth: true
                    visible: OperaRadarProvider.enabled || weather.currentPanel === "radar"
                    padding: 6
                    Material.elevation: 1
                    background: Rectangle {
                        color: GlobalSettings.nightMode ? "#ed263036" : "#f7ffffff"
                        radius: 8
                        border.color: GlobalSettings.nightMode ? "#657078" : "#b9c3c4"
                    }
                    contentItem: ColumnLayout {
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            Switch {
                                visible: weather.currentPanel === "radar"
                                checked: OperaRadarProvider.enabled
                                enabled: OperaRadarProvider.available
                                Accessible.name: qsTr("Radar ein/aus")
                                onToggled: weather.setRadar(checked)
                            }
                            Label {
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                                font.bold: true
                                text: weather.currentPanel === "radar" ? qsTr("Niederschlagsradar") : weather.radarStatus
                            }
                            ToolButton {
                                text: weather.currentPanel === "radar" ? "⌄" : "⌃"
                                Accessible.name: qsTr("Radar-Menü ein-/ausklappen")
                                onClicked: weather.openPanel("radar")
                            }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap
                            visible: weather.currentPanel === "radar"
                            text: weather.radarStatus
                            font.pixelSize: 12
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: weather.currentPanel === "radar"
                            spacing: 0
                            ToolButton {
                                text: radarOverlay.playing ? "Ⅱ" : "▷"
                                Accessible.name: radarOverlay.playing ? qsTr("Radar pausieren") : qsTr("Radar abspielen")
                                enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                                onClicked: radarOverlay.togglePlayback()
                            }
                            Slider {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                from: 0; to: Math.max(1, radarOverlay.frameTimes.length-1); stepSize: 1
                                snapMode: Slider.SnapAlways; value: radarOverlay.frameIndex
                                enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                                Accessible.name: qsTr("Radarzeit")
                                onMoved: { radarOverlay.playing=false; radarOverlay.select(Math.round(value)) }
                            }
                            ToolButton {
                                text: qsTr("Aktuell")
                                enabled: radarOverlay.renderable
                                onClicked: { radarOverlay.playing=false; OperaRadarProvider.selectFrame(0) }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: weather.currentPanel === "radar"
                            Label { Layout.fillWidth: true; font.pixelSize: 11; text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[0]) : "—" }
                            Label { font.pixelSize: 11; text: "UTC" }
                            Label { Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; font.pixelSize: 11; text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[radarOverlay.frameTimes.length-1]) : "—" }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 8
                            visible: OperaRadarProvider.enabled && weather.currentPanel !== "wind"
                            Row {
                                anchors.fill: parent
                                Repeater {
                                    model: ["#69bdeb","#329ad5","#59b86d","#efd44d","#ef913d","#d94b55","#9639a5"]
                                    Rectangle { required property string modelData; width: radarPanel.availableWidth/7; height: 8; color: modelData }
                                }
                            }
                        }
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 11; visible: OperaRadarProvider.enabled && weather.currentPanel !== "wind"; text: qsTr("0,1 / 0,5 / 2 / 5 / 10 / 25 / 50 mm/h · Grau: keine Daten") }
                        Button {
                            Layout.fillWidth: true; visible: weather.currentPanel === "radar"
                            text: OperaRadarProvider.busy ? qsTr("Lädt …") : qsTr("Verlauf laden")
                            enabled: OperaRadarProvider.enabled && !OperaRadarProvider.busy
                            onClicked: OperaRadarProvider.requestHistory()
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 11
                            visible: OperaRadarProvider.enabled && weather.currentPanel !== "wind"
                            text: radarOverlay.sourceLabel + " · " + (OperaRadarProvider.source === "DWD RY" ? "DWD" : "EUMETNET") + " · CC BY 4.0 · " + qsTr("Messdaten")
                        }
                        Button { Layout.fillWidth: true; visible: weather.currentPanel === "radar"; text: qsTr("Weitere Einstellungen"); onClicked: { windDialog.section = "radar"; windDialog.open() } }
                    }
                }
                Pane {
                    Layout.fillWidth: true
                    visible: weather.windEnabled || weather.currentPanel === "wind"
                    padding: 6
                    Material.elevation: 1
                    background: Rectangle {
                        color: GlobalSettings.nightMode ? "#ed263036" : "#f7ffffff"
                        radius: 8
                        border.color: GlobalSettings.nightMode ? "#657078" : "#b9c3c4"
                    }
                    contentItem: ColumnLayout {
                        spacing: 3
                        RowLayout {
                            Layout.fillWidth: true
                            Switch {
                                visible: weather.currentPanel === "wind"
                                checked: weather.windEnabled; Accessible.name: qsTr("Wind ein/aus")
                                onToggled: windOverlay.visible = checked
                            }
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.bold: true; text: weather.currentPanel === "wind" ? qsTr("Wind") : qsTr("Wind · ") + weather.windStatus }
                            ToolButton { text: weather.currentPanel === "wind" ? "⌄" : "⌃"; Accessible.name: qsTr("Wind-Menü ein-/ausklappen"); onClicked: weather.openPanel("wind") }
                        }
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 12; visible: weather.currentPanel === "wind"; text: weather.windStatus }
                        ColumnLayout {
                            Layout.fillWidth: true; visible: weather.currentPanel === "wind"; spacing: 2
                            RowLayout {
                            Layout.fillWidth: true
                            Label { text: qsTr("Modell"); Accessible.name: qsTr("Modell für nächsten Abruf") }
                            ComboBox {
                                Layout.fillWidth: true
                                model: ["DWD ICON-EU", "DWD ICON-D2", "ECMWF IFS 0.25°"]
                                currentIndex: Math.max(0, Math.min(2,Global.mapWindModelIndex))
                                onActivated: {
                                    Global.mapWindModelIndex = currentIndex
                                    if (currentIndex === 1 && ForecastWindProvider.leadHours > 47) ForecastWindProvider.leadHours = 47
                                }
                            }
                            }
                            Label { Layout.fillWidth: true; text: qsTr("Höhe MSL") }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 0
                                ToolButton { text: "−"; enabled: ForecastWindProvider.altitudeFeet > 0; onClicked: weather.changeAltitude(-1) }
                                ComboBox {
                                    id: altitude
                                    Layout.fillWidth: true; Layout.minimumWidth: 0
                                    model: weather.altitudes; currentIndex: model.indexOf(ForecastWindProvider.altitudeFeet)
                                    displayText: currentValue === 0 ? qsTr("Boden") : currentValue + " ft"
                                    onActivated: ForecastWindProvider.altitudeFeet = currentValue
                                    delegate: ItemDelegate { required property int modelData; text: modelData === 0 ? qsTr("Boden (10 m AGL)") : modelData + " ft"; width: altitude.width }
                                }
                                ToolButton { text: "+"; enabled: ForecastWindProvider.altitudeFeet < 15000; onClicked: weather.changeAltitude(1) }
                            }
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Vorhersage: +%1 h · %2 UTC").arg(ForecastWindProvider.leadHours).arg(new Date(windOverlay.forecastTime*1000).toISOString().slice(11,16)) }
                            Slider { Layout.fillWidth: true; from: 0; to: Global.mapWindModelIndex === 1 ? 47 : 72; stepSize: 1; value: ForecastWindProvider.leadHours; onMoved: ForecastWindProvider.leadHours = Math.round(value) }
                            RowLayout {
                                Layout.fillWidth: true
                                Button {
                                    Layout.fillWidth: true; text: qsTr("Pfeile")
                                    background: Rectangle { radius: 5; border.color: "#b9c3c4"; color: !windOverlay.animated ? "#f5d6e3" : (GlobalSettings.nightMode ? "#354047" : "#eeeeee") }
                                    contentItem: Label { text: parent.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: !windOverlay.animated ? "#a00042" : Material.foreground }
                                    onClicked: Global.mapWindAnimated=false
                                }
                                Button {
                                    Layout.fillWidth: true; text: qsTr("Animation")
                                    background: Rectangle { radius: 5; border.color: "#b9c3c4"; color: windOverlay.animated ? "#f5d6e3" : (GlobalSettings.nightMode ? "#354047" : "#eeeeee") }
                                    contentItem: Label { text: parent.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: windOverlay.animated ? "#a00042" : Material.foreground }
                                    onClicked: Global.mapWindAnimated=true
                                }
                            }
                            Button { Layout.fillWidth: true; text: qsTr("Gebiet laden / Einstellungen"); onClicked: { windDialog.section = "wind"; windDialog.open() } }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: weather.windEnabled && weather.currentPanel === "wind"
                            spacing: 0
                            Repeater {
                                model: ["#2476cf","#138d81","#7a9d24","#c58a16","#cf3c59"]
                                Rectangle { required property string modelData; Layout.fillWidth: true; implicitHeight: 8; color: modelData }
                            }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 11
                            visible: weather.windEnabled && weather.currentPanel !== "radar"
                            text: weather.windDetails + "\n" + qsTr("Blau <10 · Türkis 10–19 · Grün 20–29 · Amber 30–39 · Rot ≥40 kt · Modellvorhersage")
                        }
                    }
                }
            }
        }
    }

    OperaRadarOverlay {
        id: radarOverlay
        anchors.fill: parent
        mapView: weather.mapView
        visible: OperaRadarProvider.enabled
        transparency: Global.mapRadarOpacity
        autoRefresh: Global.mapRadarAutoRefresh
    }

    WindMapOverlay {
        id: windOverlay
        anchors.fill: parent
        mapView: weather.mapView
        visible: false
        animated: Global.mapWindAnimated
    }

    WindForecastDialog {
        id: windDialog
        mapView: weather.mapView
        overlay: windOverlay
        precipitationOverlay: radarOverlay
        parent: Overlay.overlay
    }

}
