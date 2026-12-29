/***************************************************************************
 *   Copyright (C) 2019-2025 by Stefan Kebekus                             *
 *                                                                         *
 *   This program is free software; you can redistribute it and/or modify  *
 *   it under the terms of the GNU General Public License as published by  *
 *   the Free Software Foundation; either version 3 of the License, or     *
 *   (at your option) any later version.                                   *
 *                                                                         *
 *   This program is distributed in the hope that it will be useful,       *
 *   but WITHOUT ANY WARRANTY; without even the implied warranty of        *
 *   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the         *
 *   GNU General Public License for more details.                          *
 *                                                                         *
 *   You should have received a copy of the GNU General Public License     *
 *   along with this program; if not, write to the                         *
 *   Free Software Foundation, Inc.,                                       *
 *   59 Temple Place - Suite 330, Boston, MA  02111-1307, USA.             *
 ***************************************************************************/

import QtQml
import QtCore
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Templates as T
import QtQuick.Layouts

import akaflieg_freiburg.enroute
import "../dialogs"
import "../items"
import "AircraftProfileData.js" as Planning

Page {
    id: aircraftPage
    title: section === 0 ? qsTr("Aircraft") : sectionTitles[section]
    // A real application stack entry for every detail screen, including Android Back.
    property int section: 0
    readonly property var sectionTitles: [qsTr("Aircraft"), qsTr("Allgemein"),
        qsTr("Flugleistung"), qsTr("Kraftstoff"), qsTr("Masse und Schwerpunkt"),
        qsTr("Start- und Landeleistung"), qsTr("Dokumentation"),
        qsTr("Hebelarme und Zuladung"), qsTr("Schwerpunktgrenzen")]
    readonly property color tileColor: Material.theme === Material.Dark ? "#273a3b" : "#ffffff"
    readonly property color softColor: Material.theme === Material.Dark ? "#34494a" : "#eaf3f2"
    readonly property color edgeColor: Material.theme === Material.Dark ? "#496061" : "#dce6e5"
    readonly property color actionColor: Material.theme === Material.Dark ? "#b3dfdb" : "#236064"
    function openSection(index) {
        PlatformAdaptor.vibrateBrief()
        Global.stackView.push("AircraftPage.qml", {section:index})
    }
    function handleBack() {
        goBack()
        return true
    }
    function goBack() {
        aircraftPage.forceActiveFocus()
        PlatformAdaptor.vibrateBrief()
        Global.stackView.pop()
    }
    function openLibrary() {
        Global.stackView.push("AircraftLibrary.qml")
    }
    function openImport() {
        if (Qt.platform.os === "ios")
            planningNotice=qsTr("Dateien-App oder Zwischenablage verwenden.")
        else FileExchange.openAircraftProfilePicker()
    }
    function openRunwayPlanning() {
        // If the aircraft menu was opened from an existing flight plan, reuse
        // that page instead of creating a second instance with its own settings.
        const existing=Global.stackView.find(item => item.objectName === "nbgFlightPlanning")
        if (existing) {
            existing.showRunwayTab()
            Global.stackView.pop(existing)
        } else {
            Global.stackView.push("FlightPlanningPage.qml", {initialTab:2})
        }
    }

    // Required Properties

    // Static objects, used to call static functions
    property speed staticSpeed
    property volumeFlow staticVolumeFlow

    property string initialProfileDocument: ""
    property string planningNotice: ""
    property var pendingAircraft: []
    readonly property var planningData: Navigator.aircraft.planningData
    Settings {
        id: legacySettings
        category: "NiederbergFlightPlanningV1"
        property string profileJson: ""
        property bool migratedToAircraftLibrary: false
    }
    Component.onCompleted: {
        if (section === 0 && !legacySettings.migratedToAircraftLibrary) {
            let migration=Planning.migrateLegacyProfiles(legacySettings.profileJson,p =>
                Librarian.saveAircraftCopy(Navigator.aircraft.fromLegacyPlanningProfile(p),p.name))
            if (migration.ok) {
                legacySettings.migratedToAircraftLibrary=true
                if(migration.count) planningNotice=qsTr("Bisherige Profile in die Luftfahrzeugbibliothek kopiert. Aktives Luftfahrzeug unverändert.")
            } else planningNotice=qsTr("Profilübernahme offen; alte Daten bleiben erhalten: %1").arg(migration.error)
        }
        if (section === 0 && initialProfileDocument.length) {
            let document=initialProfileDocument
            initialProfileDocument=""
            receiveAircraftProfiles(document,false)
        }
    }
    function setPlanningField(key,value) {
        let data=Object.assign({},Navigator.aircraft.planningData)
        if (data[key]===value) return
        data[key]=value
        if(key!=="confirmed") data.confirmed=false
        Navigator.aircraft.planningData=data
    }
    function receiveAircraftProfiles(document,allowLegacy) {
        let entries=Planning.importAircraftEntries(document,allowLegacy)
        if (!entries) {
            planningNotice=qsTr("Ungültige oder nicht unterstützte Luftfahrzeugdatei.")
            return
        }
        let prepared=[]
        for (let entry of entries) {
            let aircraft=Navigator.aircraft.clone()
            if (entry.legacy) aircraft=Navigator.aircraft.fromLegacyPlanningProfile(entry.legacy)
            else {
                let error=aircraft.loadFromJSONString(JSON.stringify(entry.aircraft))
                if (error.length) {
                    planningNotice=error
                    return
                }
            }
            let data=Object.assign({},aircraft.planningData)
            data.confirmed=false
            aircraft.planningData=data
            prepared.push({name:entry.libraryName,aircraft:aircraft})
        }
        pendingAircraft=prepared
        activateImported.checked=prepared.length===1
        importAircraftDialog.open()
    }
    function storeImportedAircraft(activate) {
        let count=0
        for(let entry of pendingAircraft) {
            let error=Librarian.saveAircraftCopy(entry.aircraft,entry.name)
            if(error.length) {
                planningNotice=qsTr("Import nach %1 Einträgen unterbrochen: %2. Erneut importieren möglich.").arg(count).arg(error)
                pendingAircraft=[]
                return
            }
            count++
        }
        // Change the active aircraft only after all requested files were saved.
        // Leave the previous aircraft active if the user opted out or imported a library.
        const active=activate&&pendingAircraft.length===1?pendingAircraft[0].aircraft:null
        if(active)Navigator.aircraft=active
        pendingAircraft=[]
        planningNotice=active?qsTr("Flugzeug importiert und aktiviert: %1. Profildaten prüfen.").arg(Navigator.aircraft.name):
            qsTr("%1 Luftfahrzeuge gespeichert. Aktives Flugzeug unverändert; gewünschtes Flugzeug in der Bibliothek laden.").arg(count)
    }
    function exportLibrary() {
        let document=Librarian.aircraftLibraryDocument()
        if(document.length) FileExchange.exportAircraftProfiles(document)
        else planningNotice=qsTr("Bibliothek leer, zu groß oder enthält eine nicht lesbare Datei.")
    }
    function openSaveDialog() {
        dlgLoader.active=false
        dlgLoader.source="../dialogs/AircraftSaveDialog.qml"
        dlgLoader.active=true
    }
    readonly property var planningGroups: [
        {title:qsTr("Masse und Zuladung"),fields:[
            ["empty",qsTr("Leermasse (kg)")],["moment",qsTr("Leermoment (kg·m)")],
            ["maxTakeoff",qsTr("Max. Startmasse (kg)")],["maxLanding",qsTr("Max. Landemasse (kg)")],
            ["frontArm",qsTr("Hebelarm vordere Sitzgruppe (m)")],["rearArm",qsTr("Hebelarm hintere Sitzgruppe (m)")],
            ["bagArm",qsTr("Hebelarm Gepäck (m)")],["frontMax",qsTr("Max. vordere Sitzgruppe (kg)")],
            ["rearMax",qsTr("Max. hintere Sitzgruppe (kg)")],["frontMin",qsTr("Min. vordere Sitzgruppe (kg)")],
            ["bagMax",qsTr("Max. Gepäck (kg)")]]},
        {title:qsTr("Kraftstoff und Verbrauch"),fields:[
            ["density",qsTr("Kraftstoffdichte (kg/l)")],["tank1Capacity",qsTr("Tank 1 ausfliegbar (l)")],
            ["tank1Arm",qsTr("Hebelarm Tank 1 (m)")],["tank2Capacity",qsTr("Tank 2 ausfliegbar (l; 0 wenn nicht vorhanden)")],
            ["tank2Arm",qsTr("Hebelarm Tank 2 (m)")],["climb",qsTr("Steigflugverbrauch (l/h)")],
            ["descent",qsTr("Sinkflugverbrauch (l/h)")],["taxi",qsTr("Anlassen und Rollen (l)")]]},
        {title:qsTr("Schwerpunktgrenzen"),fields:[
            ["minMass",qsTr("Untere Masse des CG-Diagramms (kg)")],["knee",qsTr("Knickpunkt CG-Grenzlinien (kg)")],
            ["frontLow",qsTr("Vordere CG-Grenze bis Knickpunkt (m)")],["frontHigh",qsTr("Vordere CG-Grenze bei MTOM (m)")],
            ["aftLow",qsTr("Hintere CG-Grenze bis Knickpunkt (m)")],["aftHigh",qsTr("Hintere CG-Grenze bei MTOM (m)")]]}
    ]

    header: PageHeader {
        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right
        topPadding: SafeInsets.top
        ToolButton {
            id: backButton
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            icon.source: "/icons/material/ic_arrow_back.svg"
            onClicked: aircraftPage.goBack()
        }
        Label {
            anchors.left: backButton.right
            anchors.leftMargin: 12
            anchors.right: aircraftPage.section === 0 ? headerMenuToolButton.left : parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: aircraftPage.title
            elide: Label.ElideRight
            font.pixelSize: 20
        }
        ToolButton {
            id: headerMenuToolButton
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: aircraftPage.section === 0
            icon.source: "/icons/material/ic_more_vert.svg"
            onClicked: headerMenu.open()
            AutoSizingMenu {
                id: headerMenu
                MenuItem { text: qsTr("Neues Luftfahrzeug"); onTriggered: newAircraftDialog.open() }
                MenuItem { text: qsTr("View Library…"); onTriggered: aircraftPage.openLibrary() }
                MenuItem { text: qsTr("Save to library…"); onTriggered: aircraftPage.openSaveDialog() }
                MenuItem { text: qsTr("JSON kopieren"); onTriggered:
                    aircraftPage.planningNotice=PlatformAdaptor.setClipboardText(Navigator.aircraft.toJSONString())?qsTr("Kopiert."):qsTr("Zwischenablage nicht verfügbar.") }
                MenuItem { text: qsTr("JSON einfügen"); onTriggered: aircraftPage.receiveAircraftProfiles(PlatformAdaptor.clipboardText(),true) }
            }
        }
    }

    footer: Pane {
        leftPadding: 16 + SafeInsets.left
        rightPadding: 16 + SafeInsets.right
        topPadding: 8
        bottomPadding: 8 + SafeInsets.bottom
        // When the keyboard is displayed, the form gets the full available height.
        visible: !Qt.inputMethod.visible
        height: visible ? implicitHeight : 0
        ColumnLayout {
            anchors.fill: parent
            spacing: 2
            Button {
                Layout.fillWidth: true
                Layout.minimumHeight: 48
                highlighted: aircraftPage.section === 0
                Material.accent: "#246466"
                icon.source: aircraftPage.section === 0 ? "/icons/material/ic_save.svg" : "/icons/material/ic_arrow_back.svg"
                text: aircraftPage.section === 0 ? qsTr("In Bibliothek speichern") : (aircraftPage.section > 6 ? qsTr("Zurück zu Masse und Schwerpunkt") : qsTr("Zurück zur Übersicht"))
                onClicked: {
                    if (aircraftPage.section === 0) aircraftPage.openSaveDialog()
                    else aircraftPage.goBack()
                }
            }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 12
                wrapMode: Text.Wrap
                opacity: 0.8
                text: aircraftPage.section === 0 ? qsTr("Das aktive Luftfahrzeug wird lokal gespeichert.") : qsTr("Änderungen werden lokal gespeichert.")
            }
        }
    }

    // Large, keyboard-accessible navigation rows; icon art uses bundled resources.
    component NavigationRow: ItemDelegate {
        id: tile
        property string description: ""
        property string symbol: ""
        property string artwork: ""
        Layout.fillWidth: true
        padding: 10
        implicitHeight: Math.max(66, contentItem.implicitHeight + 20)
        background: Rectangle {
            radius: 10
            color: tile.down ? aircraftPage.softColor : aircraftPage.tileColor
            border.color: aircraftPage.edgeColor
            border.width: 1
        }
        contentItem: RowLayout {
            spacing: 12
            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: 9
                color: "#eaf3f2"
                Image {
                    anchors.centerIn: parent
                    width: 24; height: 24
                    source: tile.artwork
                    visible: tile.artwork.length > 0
                    fillMode: Image.PreserveAspectFit
                }
                Label {
                    anchors.centerIn: parent
                    text: tile.symbol
                    visible: tile.artwork.length === 0
                    color: "#236064"
                    font.pixelSize: 23
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Label {
                    Layout.fillWidth: true
                    text: tile.text
                    font.bold: true
                    wrapMode: Text.Wrap
                }
                Label {
                    Layout.fillWidth: true
                    text: tile.description
                    font.pixelSize: 12
                    opacity: 0.8
                    wrapMode: Text.Wrap
                }
            }
            Label { text: "›"; font.pixelSize: 25; color: aircraftPage.actionColor }
        }
        Accessible.description: description
    }

    component PlanningFields: ColumnLayout {
        id: fields
        property var entries: []
        Layout.fillWidth: true
        spacing: 0
        Repeater {
            model: fields.entries
            delegate: Rectangle {
                required property var modelData
                id: field
                Layout.fillWidth: true
                implicitHeight: Math.max(58, row.implicitHeight+12)
                color: aircraftPage.tileColor
                border.color: aircraftPage.edgeColor
                radius: 5
                RowLayout {
                    id: row
                    anchors.fill: parent
                    anchors.margins: 10
                    Label {
                        Layout.fillWidth: true
                        text: field.modelData[1]
                        wrapMode: Text.Wrap
                    }
                    TextField {
                        id: entry
                        Layout.preferredWidth: Math.min(125, field.width*0.38)
                        Layout.minimumWidth: 70
                        horizontalAlignment: Text.AlignRight
                        inputMethodHints: Qt.ImhFormattedNumbersOnly
                        placeholderText: "—"
                        Accessible.name: field.modelData[1]
                        text: aircraftPage.planningData[field.modelData[0]]===undefined?"":String(aircraftPage.planningData[field.modelData[0]])
                        onEditingFinished: {
                            const value=Planning.number(text)
                            if(text.trim()==="") aircraftPage.setPlanningField(field.modelData[0],"")
                            else if(Number.isFinite(value)) aircraftPage.setPlanningField(field.modelData[0],value)
                            else {
                                aircraftPage.planningNotice=qsTr("Ungültiger Zahlenwert; bisheriger Wert bleibt erhalten.")
                                text=Qt.binding(()=>aircraftPage.planningData[field.modelData[0]]===undefined?"":String(aircraftPage.planningData[field.modelData[0]]))
                            }
                        }
                    }
                }
            }
        }
    }

    DecoratedScrollView {
        id: acftTab
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right
        contentWidth: width
        clip: true
        onHeightChanged: {
            const focused=ApplicationWindow.activeFocusControl
            const flick=contentItem as Flickable
            if (focused && flick && Qt.inputMethod.visible) {
                const pos=focused.mapToItem(flick.contentItem,0,0)
                if (pos.y+focused.height>flick.contentY+height)
                    flick.contentY=Math.max(0,pos.y+focused.height-height+16)
            }
        }
        ColumnLayout {
            width: acftTab.width - 32
            x: 16
            spacing: 10
            Item { Layout.preferredHeight: 4 }
            Rectangle {
                visible: aircraftPage.section === 0
                Layout.fillWidth: true
                implicitHeight: activeRow.implicitHeight+24
                radius: 12
                color: aircraftPage.softColor
                border.color: aircraftPage.edgeColor
                RowLayout {
                    id: activeRow
                    anchors.fill: parent
                    anchors.margins: 12
                    Image {
                        Layout.preferredWidth: 36
                        Layout.preferredHeight: 36
                        source: "/icons/material/ic_airplanemode_active.svg"
                        fillMode: Image.PreserveAspectFit
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Label {
                            Layout.fillWidth: true
                            font.pixelSize: 21
                            font.bold: true
                            text: Navigator.aircraft.name || qsTr("Unbenannt")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                        Label {
                            Layout.fillWidth: true
                            text: aircraftPage.planningData.model || qsTr("Aktives Luftfahrzeug")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                        }
                    }
                    Button {
                        text: qsTr("Wechseln")
                        Material.foreground: aircraftPage.actionColor
                        flat: true
                        onClicked: aircraftPage.openLibrary()
                    }
                }
            }
            Label {
                visible: aircraftPage.section !== 0
                Layout.fillWidth: true
                font.bold: true
                text: (Navigator.aircraft.name || qsTr("Unbenannt")) +
                      (aircraftPage.planningData.model ? " · "+aircraftPage.planningData.model : "")
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                color: aircraftPage.actionColor
            }
            Label {
                Layout.fillWidth: true
                visible: aircraftPage.planningNotice.length>0
                text: aircraftPage.planningNotice
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            Loader {
                Layout.fillWidth: true
                Layout.preferredHeight: item ? item.implicitHeight : 0
                sourceComponent: [overview, generalForm, performanceForm, fuelForm,
                    massForm, runwayForm, documentationForm, armsForm, envelopeForm][aircraftPage.section]
            }
            Item { Layout.preferredHeight: 8 }
        }
    }

    Component {
        id: overview
        ColumnLayout {
            spacing: 4
            NavigationRow {
                text: qsTr("Allgemein"); description: qsTr("Kennzeichen, Muster, Transponder, Einheiten")
                artwork: "/icons/material/ic_settings.svg"; onClicked: aircraftPage.openSection(1)
            }
            NavigationRow {
                text: qsTr("Flugleistung"); description: qsTr("Reise-, Sink- und Mindestgeschwindigkeit")
                artwork: "/icons/material/ic_speed.svg"; onClicked: aircraftPage.openSection(2)
            }
            NavigationRow {
                text: qsTr("Kraftstoff"); description: qsTr("Tankkapazität, Verbrauch und Dichte")
                symbol: "⛽"; onClicked: aircraftPage.openSection(3)
            }
            NavigationRow {
                text: qsTr("Masse und Schwerpunkt"); description: qsTr("Wägung, Beladung und Schwerpunktgrenzen")
                symbol: "⚖"; onClicked: aircraftPage.openSection(4)
            }
            NavigationRow {
                text: qsTr("Start- und Landeleistung"); description: qsTr("Pistenberechnung und Leistungsdaten")
                artwork: "/icons/material/ic_flight_land.svg"; onClicked: aircraftPage.openSection(5)
            }
            NavigationRow {
                text: qsTr("Dokumentation"); description: qsTr("Datenquellen, Wägung und Prüfstatus")
                artwork: "/icons/material/ic_book.svg"; onClicked: aircraftPage.openSection(6)
            }
            RowLayout {
                Layout.topMargin: 8
                Layout.fillWidth: true
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Importieren")
                    icon.source: "/icons/material/ic_file_download.svg"
                    onClicked: aircraftPage.openImport()
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Exportieren")
                    icon.source: "/icons/material/ic_file_upload.svg"
                    onClicked: exportMenu.open()
                    AutoSizingMenu {
                        id: exportMenu
                        MenuItem {
                            text: qsTr("Aktives Luftfahrzeug exportieren")
                            onTriggered: FileExchange.exportAircraftProfiles(Navigator.aircraft.toJSONString())
                        }
                        MenuItem { text: qsTr("Bibliothek exportieren"); onTriggered: aircraftPage.exportLibrary() }
                    }
                }
            }
        }
    }

    Component {
        id: generalForm
        GridLayout {
            columns: 4
            // Aircraft
            Label {
                text: qsTr("Aircraft")
                Layout.columnSpan: 4
                Layout.topMargin: font.pixelSize/2
                font.pixelSize: acftTab.font.pixelSize*1.2
                font.bold: true
            }

            Label {
                text: qsTr("Name")
                Layout.alignment: Qt.AlignBaseline
                Layout.topMargin: font.pixelSize/2
            }
            TextInputField {
                id: name
                inputMethodHints: Qt.ImhNoPredictiveText
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                Layout.topMargin: font.pixelSize/2
                KeyNavigation.tab: transponderCode
                placeholderText: qsTr("Callsign")

                onEditingFinished: Navigator.aircraft.name = text
                text: Navigator.aircraft.name
            }
            ToolButton {
                icon.source: "/icons/material/ic_info_outline.svg"
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    helpDialog.title = qsTr("Name")
                    helpDialog.text = "<p>"
                            + qsTr("Enter the callsign of your aircraft. Together with the Hex ID, the name is used to filter out your own aircraft when receiving traffic data from the Open Glider Network, preventing it from being displayed twice on the map.")
                            + "</p>"
                    helpDialog.open()
                }
            }

            Label {
                text: qsTr("Hex ID")
                Layout.alignment: Qt.AlignBaseline
                Layout.topMargin: font.pixelSize/2
            }
            TextInputField {
                id: transponderCode
                inputMethodHints: Qt.ImhNoPredictiveText
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.topMargin: font.pixelSize/2
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                placeholderText: qsTr("Transponder/FLARM ID")

                onEditingFinished: Navigator.aircraft.transponderCode = text.toUpperCase()
                text: Navigator.aircraft.transponderCode
            }
            ToolButton {
                icon.source: "/icons/material/ic_info_outline.svg"
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    helpDialog.title = qsTr("Hex ID")
                    helpDialog.text = "<p>"
                            + qsTr("Enter the “ICAO 24-bit address” of your transponder (e.g., “3D1C11”), the “FLARM Radio ID” of your FLARM device (e.g., “3EDE26”) or the “Open Glider Network Source ID” of your aircraft (e.g., “ICA3D1C11”, “FLR123456”). Together with the name, this identifier is used to filter out your own aircraft when receiving traffic data from the Open Glider Network, preventing it from being displayed twice on the map. If you do not use Open Glider Network traffic data, you can leave this field empty.")
                            + "</p><p>"
                            + qsTr("You can enter multiple codes separated by spaces if your aircraft has multiple identifiers. The comparison is case-insensitive.")
                            + "</p>"
                    helpDialog.open()
                }
            }

            CheckBox {
                id: pressureCheckBox

                Layout.columnSpan: 3
                Layout.fillWidth: true

                enabled: checked || Sensors.pressureAltitude.isFinite()
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    if (checked)
                        pressureWarning.open()
                    else
                        Navigator.aircraft.cabinPressureEqualsStaticPressure = false
                }
                checked: Navigator.aircraft.cabinPressureEqualsStaticPressure
                text: qsTr("Use cabin pressure instead of static pressure for pressure altitude calculation.") + "\n" + qsTr("Smartphone-Barometer · nur wenn keine externe Druckhöhe verfügbar ist.")
                Component.onCompleted: (contentItem as Text).wrapMode = Text.WordWrap
            }
            ToolButton {
                icon.source: "/icons/material/ic_info_outline.svg"
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    helpDialog.title = qsTr("Cabin/Altitude Pressure")
                    helpDialog.text = "<p>"
                            + qsTr("If this option is checked, Enroute Flight Navigation will use the pressure sensor of your mobile device to measure the pressure altitude and determine vertical distances to airspaces. This option is only available if your device has a pressure sensor.")
                            + "</p><p>"
                            + qsTr("If available, Enroute Flight Navigation will always use the pressure altitude provided by an external traffic data receiver instead of the pressure altitude calculated from the pressure sensor of your mobile device.")
                            + "</p>"
                    helpDialog.open()
                }
            }

            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Flugzeugmuster")
            }
            TextField {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                placeholderText: qsTr("Flugzeugmuster")
                maximumLength: 120
                text: aircraftPage.planningData.model || ""
                onEditingFinished: aircraftPage.setPlanningField("model",text.trim())
            }

            // Units
            Label {
                text: qsTr("Units")
                Layout.columnSpan: 4
                Layout.topMargin: font.pixelSize/2
                font.pixelSize: acftTab.font.pixelSize*1.2
                font.bold: true
            }

            Label {
                text: qsTr("Horizontal")
                Layout.alignment: Qt.AlignBaseline
            }
            ComboBox {
                id: horizontalUOM
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                KeyNavigation.tab: verticalUOM

                currentIndex: {
                    if (Navigator.aircraft.horizontalDistanceUnit === Aircraft.Kilometer) {
                        return 1
                    }
                    if (Navigator.aircraft.horizontalDistanceUnit === Aircraft.StatuteMile) {
                        return 2
                    }
                    return 0
                }
                onActivated: {
                    PlatformAdaptor.vibrateBrief()
                    Navigator.aircraft.horizontalDistanceUnit = currentIndex
                }

                model: [ qsTr("Nautical Miles"), qsTr("Kilometers"), qsTr("Statute Miles") ]
            }
            Item { }

            Label {
                text: qsTr("Vertical")
                Layout.alignment: Qt.AlignBaseline
            }
            ComboBox {
                id: verticalUOM
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                KeyNavigation.tab: volumeUOM

                currentIndex: {
                    if (Navigator.aircraft.verticalDistanceUnit === Aircraft.Meters) {
                        return 1
                    }
                    return 0
                }
                onActivated: {
                    PlatformAdaptor.vibrateBrief()
                    Navigator.aircraft.verticalDistanceUnit = currentIndex
                }

                model: [ qsTr("Feet"), qsTr("Meters") ]
            }
            Item { }

            Label {
                text: qsTr("Volume")
                Layout.alignment: Qt.AlignBaseline
            }
            ComboBox {
                id: volumeUOM
                Layout.columnSpan: 2
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline

                currentIndex: {
                    if (Navigator.aircraft.fuelConsumptionUnit === Aircraft.GallonPerHour) {
                        return 1
                    }
                    return 0
                }
                onActivated: {
                    PlatformAdaptor.vibrateBrief()
                    Navigator.aircraft.fuelConsumptionUnit = currentIndex
                }

                model: [ qsTr("Liters"), qsTr("U.S. Gallons") ]
            }
            Item { }


            LongTextDialog {
        id: pressureWarning

        modal: true
        title: qsTr("Flight Safety Warning!")
        text: "<p>"
              + "<strong>" + qsTr("Know what you are doing!") + " </strong>"
              + qsTr("If you enable this option, Enroute Flight Navigation will use the pressure sensor of your mobile device to determine pressure altitude and vertical distances to airspaces.") + " "
              + qsTr("This is safety critical.") + " "
              + "</p>"
              + "<p><ul style='margin-left:-25px;'>"
              + "<li>" + qsTr("The pressure sensor of your device is probably not certified for use in aviation.") + "</li>"
              + "<li>" + qsTr("In typical GA aircraft, cabin pressure is not equal to static pressure.") + " "
              + qsTr("The precise difference depends on factors such as airspeed and configuration of ventilation and heating.") + "</li>"
              + "</ul></p><p>"
              + qsTr("Do not enable this option unless you convinced yourself that the data provided by your sensor is good enough for the intended use.") + " "
              + qsTr("Do not rely on data shown in this app.") + " "
              + qsTr("Always use an approved altimeter to judge vertical distance to airspaces.") + " "
              + "</p>"
              + "<p>"
              + qsTr("We strongly recommend connecting Enroute Flight Navigation to a proper traffic data receiver, such as a FLARM or ADS-B device, that provides static pressure data.")
              + "</p>"
        standardButtons: Dialog.Ok | Dialog.Cancel

        onAccepted: {
            Navigator.aircraft.cabinPressureEqualsStaticPressure = true
        }

        onRejected: {
            pressureCheckBox.checked = Qt.binding(()=>Navigator.aircraft.cabinPressureEqualsStaticPressure)
        }
    }


        }
    }

    Component {
        id: performanceForm
        GridLayout {
            columns: 4
            // True Airspeed
            Label {
                text: qsTr("True Airspeed")
                Layout.columnSpan: 4
                Layout.topMargin: font.pixelSize
                font.pixelSize: acftTab.font.pixelSize*1.2
                font.bold: true
            }

            Label {
                id: colorGlean
                text: qsTr("Cruise")
                Layout.alignment: Qt.AlignBaseline
            }
            TextInputField {
                id: cruiseSpeed
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                KeyNavigation.tab: descentSpeed

                validator: DoubleValidator {
                    bottom: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.minValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.minValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.minValidSpeed.toMPH()
                        }
                    }
                    top: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.maxValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.maxValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.maxValidSpeed.toMPH()
                        }
                    }
                    notation: DoubleValidator.StandardNotation
                }
                inputMethodHints: Global.digitsInputHint | Qt.ImhNoPredictiveText
                // TextField does not emit editingFinished for an empty text, because
                // the validator rejects it. Remove the stored value right away.
                onDisplayTextChanged: {
                    if (aircraftPage.StackView.status === StackView.Active && (displayText === "") && Navigator.aircraft.cruiseSpeed.isFinite()) {
                        Navigator.aircraft.cruiseSpeed = aircraftPage.staticSpeed.fromKN(NaN)
                    }
                }
                onEditingFinished: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        Navigator.aircraft.cruiseSpeed = aircraftPage.staticSpeed.fromKN(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.Kilometer:
                        Navigator.aircraft.cruiseSpeed = aircraftPage.staticSpeed.fromKMH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.StatuteMile :
                        Navigator.aircraft.cruiseSpeed = aircraftPage.staticSpeed.fromMPH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    }
                }
                color: (acceptableInput ? colorGlean.color : "red")
                text: {
                    if (!Navigator.aircraft.cruiseSpeed.isFinite()) {
                        return ""
                    }
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return Math.round(Navigator.aircraft.cruiseSpeed.toKN()).toString()
                    case Aircraft.Kilometer:
                        return Math.round(Navigator.aircraft.cruiseSpeed.toKMH()).toString()
                    case Aircraft.StatuteMile :
                        return Math.round(Navigator.aircraft.cruiseSpeed.toMPH()).toString()
                    }

                }
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return "kn";
                    case Aircraft.Kilometer:
                        return "km/h";
                    case Aircraft.StatuteMile :
                        return "mph";
                    }
                }
            }
            Item { }

            Label {
                text: qsTr("Descent")
                Layout.alignment: Qt.AlignBaseline
            }
            TextInputField {
                id: descentSpeed
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                KeyNavigation.tab: minimumSpeed

                validator: DoubleValidator {
                    bottom: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.minValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.minValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.minValidSpeed.toMPH()
                        }
                    }
                    top: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.maxValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.maxValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.maxValidSpeed.toMPH()
                        }
                    }
                    notation: DoubleValidator.StandardNotation

                }
                inputMethodHints: Global.digitsInputHint | Qt.ImhNoPredictiveText
                onDisplayTextChanged: {
                    if (aircraftPage.StackView.status === StackView.Active && (displayText === "") && Navigator.aircraft.descentSpeed.isFinite()) {
                        Navigator.aircraft.descentSpeed = aircraftPage.staticSpeed.fromKN(NaN)
                    }
                }
                onEditingFinished: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        Navigator.aircraft.descentSpeed = aircraftPage.staticSpeed.fromKN(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.Kilometer:
                        Navigator.aircraft.descentSpeed = aircraftPage.staticSpeed.fromKMH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.StatuteMile :
                        Navigator.aircraft.descentSpeed = aircraftPage.staticSpeed.fromMPH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    }
                }
                color: (acceptableInput ? colorGlean.color : "red")
                text: {
                    if (!Navigator.aircraft.descentSpeed.isFinite()) {
                        return ""
                    }
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return Math.round(Navigator.aircraft.descentSpeed.toKN()).toString()
                    case Aircraft.Kilometer:
                        return Math.round(Navigator.aircraft.descentSpeed.toKMH()).toString()
                    case Aircraft.StatuteMile :
                        return Math.round(Navigator.aircraft.descentSpeed.toMPH()).toString()
                    }
                }
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return "kn";
                    case Aircraft.Kilometer:
                        return "km/h";
                    case Aircraft.StatuteMile :
                        return "mph";
                    }
                }
            }
            Item { }

            Label {
                text: qsTr("Minimum")
                Layout.alignment: Qt.AlignBaseline
            }
            TextInputField {
                id: minimumSpeed
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5

                validator: DoubleValidator {
                    bottom: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.minValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.minValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.minValidSpeed.toMPH()
                        }
                    }
                    top: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Navigator.aircraft.maxValidSpeed.toKN()
                        case Aircraft.Kilometer:
                            return Navigator.aircraft.maxValidSpeed.toKMH()
                        case Aircraft.StatuteMile :
                            return Navigator.aircraft.maxValidSpeed.toMPH()
                        }
                    }
                    notation: DoubleValidator.StandardNotation
                }
                inputMethodHints: Global.digitsInputHint | Qt.ImhNoPredictiveText
                onDisplayTextChanged: {
                    if (aircraftPage.StackView.status === StackView.Active && (displayText === "") && Navigator.aircraft.minimumSpeed.isFinite()) {
                        Navigator.aircraft.minimumSpeed = aircraftPage.staticSpeed.fromKN(NaN)
                    }
                }
                onEditingFinished: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        Navigator.aircraft.minimumSpeed = aircraftPage.staticSpeed.fromKN(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.Kilometer:
                        Navigator.aircraft.minimumSpeed = aircraftPage.staticSpeed.fromKMH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.StatuteMile :
                        Navigator.aircraft.minimumSpeed = aircraftPage.staticSpeed.fromMPH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    }
                }
                color: (acceptableInput ? colorGlean.color : "red")
                text: {
                    if (!Navigator.aircraft.minimumSpeed.isFinite()) {
                        return ""
                    }
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return Math.round(Navigator.aircraft.minimumSpeed.toKN()).toString()
                    case Aircraft.Kilometer:
                        return Math.round(Navigator.aircraft.minimumSpeed.toKMH()).toString()
                    case Aircraft.StatuteMile :
                        return Math.round(Navigator.aircraft.minimumSpeed.toMPH()).toString()
                    }
                }
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: {
                    switch(Navigator.aircraft.horizontalDistanceUnit) {
                    case Aircraft.NauticalMile:
                        return "kn";
                    case Aircraft.Kilometer:
                        return "km/h";
                    case Aircraft.StatuteMile :
                        return "mph";
                    }
                }
            }
            Item { }


            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Die Reisegeschwindigkeit gilt auch für die Flugplanung.")
            }
            Label {
                Layout.columnSpan:4; Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true
                text:qsTr("Höhenabhängige Leistungsdaten (Flughandbuch)")
            }
            TextField {
                Layout.columnSpan:4; Layout.fillWidth:true
                placeholderText:qsTr("Quelle, Handbuchseite und Bedingungen")
                text:aircraftPage.planningData.perfSource||""
                onEditingFinished:aircraftPage.setPlanningField("perfSource",text.trim())
            }
            ComboBox {
                Layout.columnSpan:4; Layout.fillWidth:true
                model:[qsTr("Höhenbezug nicht angegeben"),qsTr("Druckhöhe"),qsTr("Dichtehöhe")]
                currentIndex:aircraftPage.planningData.perfBasis==="pressure"?1:aircraftPage.planningData.perfBasis==="density"?2:0
                onActivated:index=>aircraftPage.setPlanningField("perfBasis",["","pressure","density"][index])
            }
            PlanningFields {
                Layout.columnSpan:4
                entries:[
                    ["maxHeight",qsTr("Max. Planungsdruckhöhe (ft)")],
                    ["cLow",qsTr("Reise: untere Stützhöhe (ft)")],["cTasLow",qsTr("Reise-TAS unten (kt)")],["cFuelLow",qsTr("Verbrauch unten (l/h)")],
                    ["cHigh",qsTr("Reise: obere Stützhöhe (ft)")],["cTasHigh",qsTr("Reise-TAS oben (kt)")],["cFuelHigh",qsTr("Verbrauch oben (l/h)")],
                    ["sLow",qsTr("Steigen: untere Stützhöhe (ft)")],["sRateLow",qsTr("Steigrate unten (ft/min)")],["sFuelLow",qsTr("Steigverbrauch unten (l/h)")],
                    ["sHigh",qsTr("Steigen: obere Stützhöhe (ft)")],["sRateHigh",qsTr("Steigrate oben (ft/min)")],["sFuelHigh",qsTr("Steigverbrauch oben (l/h)")],
                    ["dRate",qsTr("Sinkrate (ft/min)")],["dFuel",qsTr("Sinkverbrauch (l/h)")],
                    ["climbTas",qsTr("Steigflug-TAS (kt)")],["descentTas",qsTr("Sinkflug-TAS (kt)")],["vyIAS",qsTr("Vy (kt IAS)")],["approachIAS",qsTr("Anflug (kt IAS)")],["vneIAS",qsTr("VNE (kt IAS)")],["demonstratedCrosswind",qsTr("Nachgewiesener Seitenwind (kt)")],["grassRollMinPct",qsTr("Dokumentierter Mindest-Graszuschlag Rollstrecke (%)")]
                ]
            }


        }
    }

    Component {
        id: fuelForm
        GridLayout {
            columns: 4
            Label { Layout.columnSpan:4; Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true; text:qsTr("Separate Planungsannahmen (keine Handbuchwerte)") }
            TextField { Layout.columnSpan:4; Layout.fillWidth:true; placeholderText:qsTr("Quelle der Planungsannahmen"); text:aircraftPage.planningData.planSource||""; onEditingFinished:aircraftPage.setPlanningField("planSource",text.trim()) }
            PlanningFields {
                Layout.columnSpan:4
                entries:[["planClimbMin",qsTr("Zusatzzeit Steigen (min)")],["planDescMin",qsTr("Zusatzzeit Sinken (min)")],
                    ["planClimbFlow",qsTr("Steigverbrauch (l/h)")],["planDescFlow",qsTr("Sinkverbrauch (l/h)")],
                    ["planReserveMin",qsTr("Vorschlag Endreserve (min)")],["planTakeoffSafety",qsTr("Vorschlag Startzuschlag (%)")],["planLandingSafety",qsTr("Vorschlag Landezuschlag (%)")]]
            }
            Label { Layout.columnSpan:4; Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Optionale lokale Leistungskurve als JSON, mit Höhenbezug und CAS. Nur je Flug ausdrücklich als Schätzung verwenden.") }
            TextArea { Layout.columnSpan:4; Layout.fillWidth:true; Layout.preferredHeight:100; wrapMode:Text.Wrap; text:aircraftPage.planningData.planningCurveJson||""; onActiveFocusChanged: if(!activeFocus){
                    if(text.length<=24000)aircraftPage.setPlanningField("planningCurveJson",text.trim())
                } }
            Label { Layout.columnSpan:4; Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true; text:qsTr("Alternative Reiseflugreferenz") }
            PlanningFields { Layout.columnSpan:4; entries:[["economyTas",qsTr("Alternative TAS (kt)")],["economyFuel",qsTr("Alternativer Verbrauch (l/h)")]] }
            TextField { Layout.columnSpan:4; Layout.fillWidth:true; placeholderText:qsTr("Quelle und Leistungsbedingungen"); text:aircraftPage.planningData.economySource||""; onEditingFinished:aircraftPage.setPlanningField("economySource",text.trim()) }
            Button { Layout.columnSpan:4; Layout.fillWidth:true; text:qsTr("Alternative als Basiswert übernehmen")
                enabled:Planning.positive(Planning.number(aircraftPage.planningData.economyTas))&&Planning.positive(Planning.number(aircraftPage.planningData.economyFuel))&&!!aircraftPage.planningData.economySource
                onClicked:{
                    Navigator.aircraft.cruiseSpeed=aircraftPage.staticSpeed.fromKN(Planning.number(aircraftPage.planningData.economyTas))
                    Navigator.aircraft.fuelConsumption=aircraftPage.staticVolumeFlow.fromLPH(Planning.number(aircraftPage.planningData.economyFuel))
                }
            }
            Button { Layout.columnSpan:4; Layout.fillWidth:true; text:qsTr("Primäre FHB-Referenz als Basiswert")
                enabled:Planning.positive(Planning.number(aircraftPage.planningData.cTasLow))&&Planning.positive(Planning.number(aircraftPage.planningData.cFuelLow))&&!!aircraftPage.planningData.perfSource
                onClicked:{
                    Navigator.aircraft.cruiseSpeed=aircraftPage.staticSpeed.fromKN(Planning.number(aircraftPage.planningData.cTasLow))
                    Navigator.aircraft.fuelConsumption=aircraftPage.staticVolumeFlow.fromLPH(Planning.number(aircraftPage.planningData.cFuelLow))
                }
            }
            // Fuel Consumption
            Label {
                text: qsTr("Fuel Consumption")
                Layout.columnSpan: 4
                Layout.topMargin: font.pixelSize
                font.pixelSize: acftTab.font.pixelSize*1.2
                font.bold: true
            }

            Label {
                id: fuelColor
                text: qsTr("Cruise")
                Layout.alignment: Qt.AlignBaseline
            }
            TextInputField {
                id: fuelConsumption
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                rightPadding: 30

                validator: DoubleValidator {
                    bottom: {
                        switch(Navigator.aircraft.fuelConsumptionUnit) {
                        case Aircraft.LiterPerHour:
                            return Navigator.aircraft.minValidFuelConsumption.toLPH()
                        case Aircraft.GallonPerHour:
                            return Navigator.aircraft.minValidFuelConsumption.toGPH()
                        }
                    }
                    top: {
                        switch(Navigator.aircraft.fuelConsumptionUnit) {
                        case Aircraft.LiterPerHour:
                            return Navigator.aircraft.maxValidFuelConsumption.toLPH()
                        case Aircraft.GallonPerHour:
                            return Navigator.aircraft.maxValidFuelConsumption.toGPH()
                        }
                    }
                    notation: DoubleValidator.StandardNotation
                }
                // Not Global.digitsInputHint: on Android, ImhDigitsOnly gives a
                // keypad without decimal separator, but values like 7.5 are common
                inputMethodHints: ((Qt.platform.os === "ios") ? Qt.ImhPreferNumbers : Qt.ImhFormattedNumbersOnly) | Qt.ImhNoPredictiveText
                onDisplayTextChanged: {
                    if (aircraftPage.StackView.status === StackView.Active && (displayText === "") && Navigator.aircraft.fuelConsumption.isFinite()) {
                        Navigator.aircraft.fuelConsumption = aircraftPage.staticVolumeFlow.fromLPH(NaN)
                    }
                }
                onEditingFinished: {
                    switch(Navigator.aircraft.fuelConsumptionUnit) {
                    case Aircraft.LiterPerHour:
                        Navigator.aircraft.fuelConsumption = aircraftPage.staticVolumeFlow.fromLPH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    case Aircraft.GallonPerHour:
                        Navigator.aircraft.fuelConsumption = aircraftPage.staticVolumeFlow.fromGPH(Number.fromLocaleString(Qt.locale(), text))
                        return
                    }
                }
                color: (acceptableInput ? fuelColor.color : "red")
                text: {
                    if (!Navigator.aircraft.fuelConsumption.isFinite()) {
                        return ""
                    }
                    switch(Navigator.aircraft.fuelConsumptionUnit) {
                    case Aircraft.LiterPerHour:
                        return Navigator.aircraft.fuelConsumption.toLPH().toLocaleString(Qt.locale(), 'f', 1)
                    case Aircraft.GallonPerHour:
                        return Navigator.aircraft.fuelConsumption.toGPH().toLocaleString(Qt.locale(), 'f', 1)
                    }
                }
            }
            Label {
                Layout.alignment: Qt.AlignBaseline
                text: {
                    switch(Navigator.aircraft.fuelConsumptionUnit) {
                    case Aircraft.LiterPerHour:
                        return "l/h";
                    case Aircraft.GallonPerHour:
                        return "gal/h";
                    }
                }
            }
            Item { }


            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Reiseverbrauch gilt auch für die Flugplanung. Ausfliegbare Kraftstoffmenge und Hebelarme aus dem Flughandbuch eintragen.")
            }
            PlanningFields {
                Layout.columnSpan: 4
                entries: aircraftPage.planningGroups[1].fields
            }

        }
    }

    Component {
        id: massForm
        ColumnLayout {
            spacing: 10
            Label { text: qsTr("Wägung und Massengrenzen"); font.bold: true; font.pixelSize: 18; Layout.fillWidth: true; wrapMode: Text.Wrap }
            Label { text: qsTr("Werte aus dem gültigen Wägebericht und Flughandbuch eintragen. Leermasse inklusive nicht ausfliegbarem Kraftstoff."); Layout.fillWidth: true; wrapMode: Text.Wrap }
            PlanningFields { entries: aircraftPage.planningGroups[0].fields.slice(0,4) }
            Label { text: qsTr("Beladung und Schwerpunkt"); font.bold: true; font.pixelSize: 18; Layout.fillWidth: true; wrapMode: Text.Wrap }
            NavigationRow {
                text: qsTr("Hebelarme und Zuladung"); description: qsTr("Sitze, Gepäck und Stationslasten")
                symbol: "⚖"; onClicked: aircraftPage.openSection(7)
            }
            NavigationRow {
                text: qsTr("Schwerpunktgrenzen"); description: qsTr("Vordere und hintere Begrenzung")
                artwork: "/icons/material/ic_timeline.svg"; onClicked: aircraftPage.openSection(8)
            }
            Rectangle {
                Layout.fillWidth: true
                color: Material.theme === Material.Dark ? "#453923" : "#fff7e2"
                radius: 8
                implicitHeight: hint.implicitHeight + 20
                Label {
                    id: hint
                    anchors.fill: parent
                    anchors.margins: 10
                    color: Material.theme === Material.Dark ? "#ffe0a6" : "#805c16"
                    wrapMode: Text.Wrap
                    text: qsTr("Fehlende Pflichtwerte sind unbekannt. Berechnung erst bei vollständigen Daten.")
                }
            }
        }
    }
    Component {
        id: armsForm
        ColumnLayout {
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Alle Hebelarme müssen denselben Bezugspunkt verwenden.") }
            PlanningFields { entries: aircraftPage.planningGroups[0].fields.slice(4) }
        }
    }
    Component {
        id: envelopeForm
        ColumnLayout {
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Schwerpunktgrenzen aus dem gültigen Flughandbuch übernehmen. Alle Hebelarme müssen denselben Bezugspunkt verwenden.") }
            PlanningFields { entries: aircraftPage.planningGroups[2].fields }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true; text:qsTr("Individuelles Diagramm (optional)") }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Alternativ bestätigte Eckpunkte aus dem Flughandbuch als Liste in kg / m hinter Bezugsebene importieren. Werden diese angegeben, ersetzen sie die vereinfachten Grenzen.") }
            TextArea {
                Layout.fillWidth:true; Layout.preferredHeight:100; wrapMode:Text.Wrap
                placeholderText:'[{"mass": ..., "front": ..., "aft": ...}]'
                text:aircraftPage.planningData.cgEnvelopeJson||""
                onActiveFocusChanged:if(!activeFocus){
                    if(!text.trim()||Planning.parseEnvelope(text))aircraftPage.setPlanningField("cgEnvelopeJson",text.trim())
                    else {aircraftPage.planningNotice=qsTr("Ungültige Schwerpunkt-Eckpunkte.");text=aircraftPage.planningData.cgEnvelopeJson||""}
                }
            }

        }
    }
    Component {
        id: runwayForm
        ColumnLayout {
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Start- und Landestrecken werden mit den aktuellen Bedingungen im Bereich Piste der Flugplanung berechnet. Muster, AFM/STC und Eingaben dort prüfen.") }

            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Optional veröffentlichte AFM-Tabellenwerte lokal im Profil hinterlegen. Exakte Handbuchpunkte oder ausdrücklich gekennzeichnete Höchstmassen-Referenztabellen (reference: true). Keine Interpolation oder Extrapolation; Anwendbarkeit prüfen.") }
            TextArea {
                Layout.fillWidth:true; Layout.preferredHeight:110; wrapMode:Text.Wrap
                placeholderText:'[{"stage":"takeoff","mass":...,"height":...,"temp":...,"head":...,"surface":...,"slope":...,"roll":...,"total":...,"source":"..."}]'
                text:aircraftPage.planningData.runwayTableJson||""
                onActiveFocusChanged:if(!activeFocus){
                    if(!text.trim()||Planning.validRunwayTable(text))aircraftPage.setPlanningField("runwayTableJson",text.trim())
                    else {aircraftPage.planningNotice=qsTr("Ungültige Leistungsdatentabelle.");text=aircraftPage.planningData.runwayTableJson||""}
                }
            }
            Button {
                Layout.fillWidth: true
                text: qsTr("Pistenberechnung öffnen")
                icon.source: "/icons/material/ic_flight_land.svg"
                onClicked: aircraftPage.openRunwayPlanning()
            }
        }
    }

    Component {
        id: documentationForm
        GridLayout {
            columns: 4
            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Quelle / Wägung / Prüfhinweise")
            }
            TextArea {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                Layout.preferredHeight: 100
                wrapMode: Text.Wrap
                placeholderText: qsTr("Flughandbuch und Wägebericht")
                text: aircraftPage.planningData.source || ""
                onActiveFocusChanged: if(!activeFocus) {
                    if(text.length<=1000) aircraftPage.setPlanningField("source",text)
                    else {
                        aircraftPage.planningNotice=qsTr("Quelle darf maximal 1000 Zeichen umfassen.")
                        text=Qt.binding(()=>aircraftPage.planningData.source || "")
                    }
                }
            }
            Label {
                Layout.columnSpan: 4; Layout.fillWidth: true; wrapMode: Text.Wrap
                text: qsTr("Zusatzquellen und historische Planungswerte (nur Dokumentation, keine Berechnung)")
            }
            TextArea {
                Layout.columnSpan: 4; Layout.fillWidth: true; Layout.preferredHeight: 160; wrapMode: Text.Wrap
                text: aircraftPage.planningData.referenceNotes || ""
                onActiveFocusChanged: if(!activeFocus) {
                    if(text.length<=24000) aircraftPage.setPlanningField("referenceNotes",text)
                    else { aircraftPage.planningNotice=qsTr("Maximal 24000 Zeichen."); text=Qt.binding(()=>aircraftPage.planningData.referenceNotes || "") }
                }
            }
            CheckBox {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Eingaben mit aktuellen Unterlagen abgeglichen")
                checked: aircraftPage.planningData.confirmed===true
                onClicked: aircraftPage.setPlanningField("confirmed",checked)
            }

        }
    }
    Dialog {
        id: newAircraftDialog
        anchors.centerIn: parent
        width: Math.min(aircraftPage.width-24,520)
        modal: true
        title: qsTr("Neues Luftfahrzeug anlegen?")
        standardButtons: Dialog.Yes | Dialog.No
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            text: qsTr("Das aktive Luftfahrzeug wird zurückgesetzt. Nicht in der Bibliothek gespeicherte Änderungen gehen verloren. Gespeicherte Einträge bleiben unverändert.")
        }
        onAccepted: Navigator.aircraft=Navigator.aircraft.fromLegacyPlanningProfile(Planning.blankProfile())
    }

    Dialog {
        id: importAircraftDialog
        anchors.centerIn: parent
        width: Math.min(aircraftPage.width-24,520)
        modal: true
        title: qsTr("Luftfahrzeuge importieren?")
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Die Daten werden in die Bibliothek kopiert. Gespeicherte Einträge bleiben erhalten. Importierte Flugplanungsdaten sind ungeprüft.")
            }
            CheckBox {
                id: activateImported
                Layout.fillWidth: true
                visible: aircraftPage.pendingAircraft.length===1
                text: qsTr("Importiertes Flugzeug sofort aktivieren")
            }
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap
                visible:activateImported.visible&&activateImported.checked
                text:qsTr("Das bisher aktive Flugzeug wird ersetzt. Nicht gespeicherte Änderungen gehen verloren.")
            }
            ScrollView {
                id: previewScroll
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(180,preview.implicitHeight+12)
                contentWidth: availableWidth
                clip: true
                Label {
                    id: preview
                    width: previewScroll.availableWidth
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: aircraftPage.pendingAircraft.map(p=>p.name).join("\n")
                }
            }
        }
        onAccepted: aircraftPage.storeImportedAircraft(activateImported.checked)
        onRejected: aircraftPage.pendingAircraft=[]
    }

    Loader {
        id: dlgLoader
        anchors.fill: parent

        onLoaded: {
            var dialog = item as T.Popup
            dialog.modal = true
            dialog.open()
        }
    }

    LongTextDialog {
        id: helpDialog

        modal: true

        standardButtons: Dialog.Ok
    }

} // Page

