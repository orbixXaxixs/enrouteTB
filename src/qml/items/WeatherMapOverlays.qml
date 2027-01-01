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
    // The map's RAD/WX buttons are the only layer on/off controls.
    // Header chevrons change panel visibility, never the active map layer.
    function openPanel(name) {
        if (name === "radar" && !OperaRadarProvider.enabled || name === "wind" && !windEnabled) return
        currentPanel = currentPanel === name ? "" : name
    }
    function toggleLayer(name) {
        if (name === "radar") {
            if (!OperaRadarProvider.available) return
            setRadar(!OperaRadarProvider.enabled)
            if (OperaRadarProvider.enabled) currentPanel = name
            else if (currentPanel === name) currentPanel = ""
        } else if (name === "wind") {
            windOverlay.visible = !windOverlay.visible
            if (windEnabled) currentPanel = name
            else if (currentPanel === name) currentPanel = ""
        }
    }
    onWindEnabledChanged: if (!windEnabled && currentPanel === "wind") currentPanel = ""
    Connections {
        target: OperaRadarProvider
        function onEnabledChanged() {
            if (!OperaRadarProvider.enabled && weather.currentPanel === "radar") weather.currentPanel = ""
        }
    }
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

    readonly property string windSelection: windAltitude + " · +" + ForecastWindProvider.leadHours + " h"
    readonly property bool windDataReady: !!windOverlay.forecastData && windOverlay.values.length === 25 &&
        windOverlay.validCount > 0 && windOverlay.centerCovered && !ForecastWindProvider.busy
    readonly property string windAge: windOverlay.forecastData ? qsTr("vor %1 h geladen").arg(
        Math.max(0, Math.floor((windOverlay.now-windOverlay.forecastData.downloaded)/3600))) : ""
    readonly property string radarCredit: radarOverlay.sourceLabel + " · " +
        (OperaRadarProvider.source === "DWD RY" ? "DWD" : "EUMETNET") + " · CC BY 4.0"

    component CompactButton: Button {
        Layout.preferredHeight: 38
        Layout.minimumHeight: 38
        topInset: 0; bottomInset: 0
        padding: 5
        font.pixelSize: 13
        background: Rectangle {
            radius: 5
            color: parent.down ? "#d4e4e6" : (GlobalSettings.nightMode ? "#39474c" : "#eef2f2")
            border.color: GlobalSettings.nightMode ? "#6d787c" : "#c2cdce"
        }
        contentItem: Label {
            text: parent.text; font: parent.font
            color: parent.enabled ? (GlobalSettings.nightMode ? "#f5f5f5" : "#263436") : "#829091"
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    component CompactTool: ToolButton {
        Layout.preferredWidth: 38; Layout.minimumWidth: 38
        Layout.preferredHeight: 38; Layout.minimumHeight: 38
        topInset: 0; bottomInset: 0; padding: 4
        font.pixelSize: 16
    }
    component PanelChevron: CompactTool {
        id: chevronButton
        required property bool expanded
        onExpandedChanged: if (chevronCanvas) chevronCanvas.requestPaint()
        contentItem: Item {
            Canvas {
                id: chevronCanvas
                anchors.centerIn: parent
                width: 20; height: 20
                onPaint: {
                    let c = getContext("2d")
                    c.clearRect(0,0,width,height)
                    c.strokeStyle = GlobalSettings.nightMode ? "#e8eeee" : "#303b3c"
                    c.lineWidth = 2.5
                    c.lineCap = "round"
                    c.lineJoin = "round"
                    c.beginPath()
                    c.moveTo(4,chevronButton.expanded ? 7 : 13)
                    c.lineTo(10,chevronButton.expanded ? 13 : 7)
                    c.lineTo(16,chevronButton.expanded ? 7 : 13)
                    c.stroke()
                }
                Connections { target: GlobalSettings; function onNightModeChanged(){ chevronCanvas.requestPaint() } }
            }
        }
    }
    component CompactChoice: ComboBox {
        Layout.fillWidth: true; Layout.minimumWidth: 0
        Layout.preferredHeight: 38; Layout.minimumHeight: 38
        topInset: 0; bottomInset: 0; padding: 5
        font.pixelSize: 13
    }
    component ColourScale: ColumnLayout {
        id: scaleRoot
        required property var entries
        required property string units
        Layout.fillWidth: true
        spacing: 1
        RowLayout {
            Layout.fillWidth: true; spacing: 0
            Repeater {
                model: scaleRoot.entries
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true; Layout.minimumWidth: 0
                    spacing: 1
                    Rectangle { Layout.fillWidth: true; implicitHeight: 6; color: modelData[0] }
                    Label {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        horizontalAlignment: Text.AlignHCenter; font.pixelSize: 10
                        text: modelData[1]
                    }
                }
            }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 10; text: scaleRoot.units }
    }
    Component {
        id: weatherControlsComponent
        ScrollView {
            id: weatherScroll
            readonly property bool hasContent: OperaRadarProvider.enabled || weather.windEnabled
            contentWidth: availableWidth
            implicitHeight: weatherCards.implicitHeight
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ScrollBar.vertical.policy: ScrollBar.AsNeeded
            ColumnLayout {
                id: weatherCards
                width: weatherScroll.availableWidth
                spacing: 4
                Pane {
                    Layout.fillWidth: true
                    visible: OperaRadarProvider.enabled
                    padding: 6
                    Material.elevation: 1
                    background: Rectangle {
                        color: GlobalSettings.nightMode ? "#f5263036" : "#f7ffffff"
                        radius: 8
                        border.color: GlobalSettings.nightMode ? "#657078" : "#b9c3c4"
                    }
                    contentItem: ColumnLayout {
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                                font.bold: true; font.pixelSize: 14
                                text: weather.currentPanel === "radar" ? qsTr("Niederschlagsradar") : qsTr("RAD · ") + weather.radarStatus
                            }
                            PanelChevron {
                                expanded: weather.currentPanel === "radar"
                                Accessible.name: qsTr("Radar-Menü ein-/ausklappen")
                                onClicked: weather.openPanel("radar")
                            }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap
                            visible: weather.currentPanel === "radar"
                            text: weather.radarStatus; font.pixelSize: 12
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: weather.currentPanel === "radar"
                            spacing: 2
                            CompactTool {
                                Accessible.name: radarOverlay.playing ? qsTr("Radar pausieren") : qsTr("Radar abspielen")
                                enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                                contentItem: Item {
                                    Canvas {
                                        id: playbackIcon
                                        anchors.centerIn: parent; width: 18; height: 18
                                        onPaint: {
                                            let c=getContext("2d"); c.clearRect(0,0,width,height)
                                            c.fillStyle=GlobalSettings.nightMode ? "#eeeeee" : "#303b3c"
                                            if (radarOverlay.playing) { c.fillRect(4,3,4,12); c.fillRect(10,3,4,12) }
                                            else { c.beginPath(); c.moveTo(5,2); c.lineTo(15,9); c.lineTo(5,16); c.closePath(); c.fill() }
                                        }
                                        Connections { target: radarOverlay; function onPlayingChanged(){ playbackIcon.requestPaint() } }
                                    }
                                }
                                onClicked: radarOverlay.togglePlayback()
                            }
                            Slider {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                Layout.preferredHeight: 32
                                from: 0; to: Math.max(1, radarOverlay.frameTimes.length-1); stepSize: 1
                                snapMode: Slider.SnapAlways; value: radarOverlay.frameIndex
                                enabled: radarOverlay.renderable && radarOverlay.frameTimes.length > 1
                                Accessible.name: qsTr("Radarzeit")
                                onMoved: { radarOverlay.playing=false; radarOverlay.select(Math.round(value)) }
                            }
                            CompactButton {
                                text: qsTr("Aktuell")
                                enabled: radarOverlay.renderable
                                onClicked: { radarOverlay.playing=false; OperaRadarProvider.selectFrame(0) }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            visible: weather.currentPanel === "radar"
                            Label { Layout.fillWidth: true; font.pixelSize: 10; text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[0]) : "—" }
                            Label { font.pixelSize: 10; text: "UTC" }
                            Label { Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; font.pixelSize: 10; text: radarOverlay.frameTimes.length ? radarOverlay.utc(radarOverlay.frameTimes[radarOverlay.frameTimes.length-1]) : "—" }
                        }
                        ColourScale {
                            visible: weather.currentPanel !== "wind"
                            entries: [["#69bdeb","0,1"],["#329ad5","0,5"],["#59b86d","2"],["#efd44d","5"],["#ef913d","10"],["#d94b55","25"],["#9639a5","50"]]
                            units: qsTr("mm/h · Grau: keine Daten")
                        }
                        RowLayout {
                            Layout.fillWidth: true; spacing: 4
                            visible: weather.currentPanel === "radar"
                            CompactButton {
                                Layout.fillWidth: true
                                text: OperaRadarProvider.busy ? qsTr("Lädt …") : qsTr("Verlauf laden")
                                enabled: !OperaRadarProvider.busy
                                onClicked: OperaRadarProvider.requestHistory()
                            }
                            CompactButton {
                                Layout.fillWidth: true
                                text: qsTr("Einstellungen")
                                Accessible.name: qsTr("Weitere Radar-Einstellungen")
                                onClicked: { windDialog.section = "radar"; windDialog.open() }
                            }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 10
                            text: weather.radarCredit + " · " + qsTr("Messdaten")
                        }
                    }
                }
                Pane {
                    Layout.fillWidth: true
                    visible: weather.windEnabled
                    padding: 6
                    Material.elevation: 1
                    background: Rectangle {
                        color: GlobalSettings.nightMode ? "#f5263036" : "#f7ffffff"
                        radius: 8
                        border.color: GlobalSettings.nightMode ? "#657078" : "#b9c3c4"
                    }
                    contentItem: ColumnLayout {
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; wrapMode: Text.Wrap
                                font.bold: true; font.pixelSize: 14
                                text: weather.currentPanel === "wind" ? qsTr("Wind") : qsTr("Wind · ") + weather.windSelection
                            }
                            PanelChevron { expanded: weather.currentPanel === "wind"; Accessible.name: qsTr("Wind-Menü ein-/ausklappen"); onClicked: weather.openPanel("wind") }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 11
                            visible: !weather.windDataReady
                            color: GlobalSettings.nightMode ? "#ffcc80" : "#99620b"
                            text: weather.windStatus + (weather.windAge ? " · " + weather.windAge : "")
                        }
                        ColumnLayout {
                            Layout.fillWidth: true; visible: weather.currentPanel === "wind"; spacing: 3
                            RowLayout {
                                Layout.fillWidth: true; spacing: 4
                                Label { text: qsTr("Modell"); font.pixelSize: 12; Accessible.name: qsTr("Modell für nächsten Abruf") }
                                CompactChoice {
                                    model: ["DWD ICON-EU", "DWD ICON-D2", "ECMWF IFS 0.25°"]
                                    currentIndex: Math.max(0, Math.min(2,Global.mapWindModelIndex))
                                    onActivated: {
                                        Global.mapWindModelIndex = currentIndex
                                        if (currentIndex === 1 && ForecastWindProvider.leadHours > 47) ForecastWindProvider.leadHours = 47
                                    }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 2
                                Label { text: qsTr("Höhe"); font.pixelSize: 12 }
                                CompactTool { text: "−"; enabled: ForecastWindProvider.altitudeFeet > 0; onClicked: weather.changeAltitude(-1) }
                                CompactChoice {
                                    id: altitude
                                    model: weather.altitudes; currentIndex: model.indexOf(ForecastWindProvider.altitudeFeet)
                                    displayText: currentValue === 0 ? qsTr("Boden") : currentValue + " ft MSL"
                                    onActivated: ForecastWindProvider.altitudeFeet = currentValue
                                    delegate: ItemDelegate { required property int modelData; text: modelData === 0 ? qsTr("Boden (10 m AGL)") : modelData + " ft MSL"; width: altitude.width }
                                }
                                CompactTool { text: "+"; enabled: ForecastWindProvider.altitudeFeet < 15000; onClicked: weather.changeAltitude(1) }
                            }
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 12; text: qsTr("Vorhersage: +%1 h · %2 UTC").arg(ForecastWindProvider.leadHours).arg(new Date(windOverlay.forecastTime*1000).toISOString().slice(11,16)) }
                            Slider {
                                Layout.fillWidth: true; Layout.preferredHeight: 30
                                from: 0; to: Global.mapWindModelIndex === 1 ? 47 : 72; stepSize: 1
                                value: ForecastWindProvider.leadHours; onMoved: ForecastWindProvider.leadHours = Math.round(value)
                            }
                            RowLayout {
                                Layout.fillWidth: true; spacing: 3
                                CompactButton {
                                    Layout.fillWidth: true; text: qsTr("Pfeile")
                                    background: Rectangle { radius: 5; border.color: "#b9c3c4"; color: !windOverlay.animated ? "#f5d6e3" : (GlobalSettings.nightMode ? "#354047" : "#eeeeee") }
                                    contentItem: Label { text: parent.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: !windOverlay.animated ? "#a00042" : Material.foreground; font.pixelSize: 13 }
                                    onClicked: Global.mapWindAnimated=false
                                }
                                CompactButton {
                                    Layout.fillWidth: true; text: qsTr("Animation")
                                    background: Rectangle { radius: 5; border.color: "#b9c3c4"; color: windOverlay.animated ? "#f5d6e3" : (GlobalSettings.nightMode ? "#354047" : "#eeeeee") }
                                    contentItem: Label { text: parent.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; color: windOverlay.animated ? "#a00042" : Material.foreground; font.pixelSize: 13 }
                                    onClicked: Global.mapWindAnimated=true
                                }
                            }
                            CompactButton { Layout.fillWidth: true; text: qsTr("Gebiet laden / Einstellungen"); onClicked: { windDialog.section = "wind"; windDialog.open() } }
                            ColourScale {
                                entries: [["#2476cf","<10"],["#138d81","10–19"],["#7a9d24","20–29"],["#c58a16","30–39"],["#cf3c59","≥40"]]
                                units: qsTr("Wind · kt")
                            }
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 10; text: weather.windDetails + " · " + qsTr("Modellvorhersage") }
                        }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.Wrap; font.pixelSize: 10
                            visible: weather.currentPanel !== "wind" && weather.windDataReady
                            text: WindMath.modelName(windOverlay.forecastData) + " / Open-Meteo · " +
                                new Date(windOverlay.forecastTime*1000).toISOString().slice(11,16) + " UTC"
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

