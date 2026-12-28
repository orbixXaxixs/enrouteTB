/***************************************************************************
 *   Copyright (C) 2019-2025 by Stefan Kebekus                             *
 *   stefan.kebekus@gmail.com                                              *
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
import "FlightPlanning.js" as Planning

Page {
    id: aircraftPage
    title: qsTr("Aircraft")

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
        if (!legacySettings.migratedToAircraftLibrary) {
            let migration=Planning.migrateLegacyProfiles(legacySettings.profileJson,p =>
                Librarian.saveAircraftCopy(Navigator.aircraft.fromLegacyPlanningProfile(p),p.name))
            if (migration.ok) {
                legacySettings.migratedToAircraftLibrary=true
                if(migration.count) planningNotice=qsTr("Bisherige Profile in die Luftfahrzeugbibliothek kopiert. Aktives Luftfahrzeug unverändert.")
            } else planningNotice=qsTr("Profilübernahme offen; alte Daten bleiben erhalten: %1").arg(migration.error)
        }
        if (initialProfileDocument.length) {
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
        importAircraftDialog.open()
    }
    function storeImportedAircraft() {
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
        pendingAircraft=[]
        planningNotice=qsTr("%1 Luftfahrzeuge in Bibliothek übernommen. Gleichnamige vorhandene Daten bleiben erhalten; bitte das gewünschte Flugzeug laden.").arg(count)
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
            ["empty",qsTr("Leermasse inkl. nicht ausfliegbarem Kraftstoff (kg)")],["moment",qsTr("Leermoment (kg·m)")],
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

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    Global.stackView.pop()
                }
            }

        Label {
                id: lbl

                anchors.verticalCenter: parent.verticalCenter

                anchors.left: parent.left
                anchors.leftMargin: 72
                anchors.right: headerMenuToolButton.left

                text: (Global.stackView.currentItem as T.Page).title
                elide: Label.ElideRight
                font.pixelSize: 20
                verticalAlignment: Qt.AlignVCenter
            }

        ToolButton {
                id: headerMenuToolButton

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter

                icon.source: "/icons/material/ic_more_vert.svg"
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    headerMenuX.open()
                }

                AutoSizingMenu {
                    id: headerMenuX
                    cascade: true

                    MenuItem {
                        text: qsTr("View Library…")
                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            Global.stackView.push("AircraftLibrary.qml")
                        }
                    }

                    MenuItem {
                        text: qsTr("Save to library…")
                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            dlgLoader.active = false
                            dlgLoader.source = "../dialogs/AircraftSaveDialog.qml"
                            dlgLoader.active = true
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
        anchors.bottomMargin: SafeInsets.bottom

        contentWidth: width
        clip: true

        // If virtual keyboard come up, make sure that the focused element is visible
        onHeightChanged: {
            if (ApplicationWindow.activeFocusControl != null) {
                (contentItem as Flickable).contentY = ApplicationWindow.activeFocusControl.y - font.pixelSize
            }
        }

        GridLayout {
            id: aircraftTab
            anchors.left: parent.left
            anchors.leftMargin: acftTab.font.pixelSize
            anchors.right: parent.right
            anchors.rightMargin: acftTab.font.pixelSize

            columns: 4

            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("Bibliothek öffnen")
                onClicked: Global.stackView.push("AircraftLibrary.qml")
            }
            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("Speichern")
                onClicked: aircraftPage.openSaveDialog()
            }
            Button {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Neues Luftfahrzeug")
                onClicked: newAircraftDialog.open()
            }
            Button {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Luftfahrzeug-Datei importieren")
                onClicked: {
                    if (Qt.platform.os==="ios") aircraftPage.planningNotice=qsTr("Dateien-App oder Zwischenablage verwenden.")
                    else FileExchange.openAircraftProfilePicker()
                }
            }
            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("Aktives exportieren")
                onClicked: FileExchange.exportAircraftProfiles(Navigator.aircraft.toJSONString())
            }
            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("Bibliothek exportieren")
                onClicked: aircraftPage.exportLibrary()
            }
            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("JSON kopieren")
                onClicked: aircraftPage.planningNotice=PlatformAdaptor.setClipboardText(Navigator.aircraft.toJSONString())?qsTr("Kopiert."):qsTr("Zwischenablage nicht verfügbar.")
            }
            Button {
                Layout.columnSpan: 2
                Layout.fillWidth: true
                text: qsTr("JSON einfügen")
                onClicked: aircraftPage.receiveAircraftProfiles(PlatformAdaptor.clipboardText(),true)
            }
            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                visible: aircraftPage.planningNotice.length>0
                text: aircraftPage.planningNotice
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }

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
                KeyNavigation.tab: cruiseSpeed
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
                KeyNavigation.tab: cruiseSpeed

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
                    if ((displayText === "") && Navigator.aircraft.cruiseSpeed.isFinite()) {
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
                    if ((displayText === "") && Navigator.aircraft.descentSpeed.isFinite()) {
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
                KeyNavigation.tab: fuelConsumption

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
                    if ((displayText === "") && Navigator.aircraft.minimumSpeed.isFinite()) {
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

            // Fuel Consumption
            Label {
                text: qsTr("Fuel Consumption")
                Layout.columnSpan: 4
                Layout.topMargin: font.pixelSize
                font.pixelSize: acftTab.font.pixelSize*1.2
                font.bold: true
            }

            Label {
                text: qsTr("Cruise")
                Layout.alignment: Qt.AlignBaseline
            }
            TextInputField {
                id: fuelConsumption
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBaseline
                Layout.minimumWidth: font.pixelSize*5
                KeyNavigation.tab: name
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
                    if ((displayText === "") && Navigator.aircraft.fuelConsumption.isFinite()) {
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
                color: (acceptableInput ? colorGlean.color : "red")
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
                font.bold: true
                font.pixelSize: acftTab.font.pixelSize*1.2
                text: qsTr("Flugplanungsdaten")
            }
            Label {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Reisegeschwindigkeit und Verbrauch oben gelten automatisch auch für die Flugplanung. Leere Felder bleiben unbekannt. Alle Hebelarme müssen denselben Bezugspunkt verwenden.")
                wrapMode: Text.Wrap
            }
            TextField {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                placeholderText: qsTr("Flugzeugmuster")
                maximumLength: 120
                text: aircraftPage.planningData.model || ""
                onEditingFinished: aircraftPage.setPlanningField("model",text.trim())
            }
            Repeater {
                model: aircraftPage.planningGroups
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.columnSpan: 4
                    Layout.fillWidth: true
                    id: group
                    property bool expanded: false
                    Button {
                        Layout.fillWidth: true
                        text: (group.expanded?"▾ ":"▸ ")+group.modelData.title
                        onClicked: group.expanded=!group.expanded
                    }
                    ColumnLayout {
                        visible: group.expanded
                        Layout.fillWidth: true
                        Repeater {
                            model: group.modelData.fields
                            delegate: ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                id: field
                                Label {
                                    Layout.fillWidth: true
                                    text: field.modelData[1]
                                    wrapMode: Text.Wrap
                                }
                                TextField {
                                    Layout.fillWidth: true
                                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                                    placeholderText: qsTr("Nicht angegeben")
                                    text: aircraftPage.planningData[field.modelData[0]]===undefined?"":String(aircraftPage.planningData[field.modelData[0]])
                                    onEditingFinished: {
                                        let value=Planning.number(text)
                                        if(text.trim()==="") aircraftPage.setPlanningField(field.modelData[0],"")
                                        else if(Number.isFinite(value)) aircraftPage.setPlanningField(field.modelData[0],value)
                                        else {
                                            aircraftPage.planningNotice=qsTr("Ungültiger Zahlenwert; bisheriger Wert bleibt erhalten.")
                                            text=aircraftPage.planningData[field.modelData[0]]===undefined?"":String(aircraftPage.planningData[field.modelData[0]])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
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
                    else aircraftPage.planningNotice=qsTr("Quelle darf maximal 1000 Zeichen umfassen.")
                }
            }
            CheckBox {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Eingaben mit aktuellen Unterlagen abgeglichen")
                checked: aircraftPage.planningData.confirmed===true
                onClicked: aircraftPage.setPlanningField("confirmed",checked)
            }
            Button {
                Layout.columnSpan: 4
                Layout.fillWidth: true
                text: qsTr("Luftfahrzeug in Bibliothek speichern")
                onClicked: aircraftPage.openSaveDialog()
            }

            Rectangle {
                Layout.columnSpan: 4
                Layout.preferredHeight: acftTab.font.pixelSize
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
                text: qsTr("Die Daten werden in die Bibliothek kopiert. Vorhandene Einträge und das aktive Luftfahrzeug bleiben unverändert. Importierte Flugplanungsdaten sind ungeprüft.")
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
        onAccepted: aircraftPage.storeImportedAircraft()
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
            pressureCheckBox.checked = false
        }
    }

    LongTextDialog {
        id: helpDialog

        modal: true

        standardButtons: Dialog.Ok
    }

} // Page
