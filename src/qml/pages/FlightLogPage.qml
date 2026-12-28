/***************************************************************************
 *   Copyright (C) 2026 by Stefan Kebekus                                  *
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

pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts

import akaflieg_freiburg.enroute

import "../dialogs"
import "../items"

Page {
    id: page
    title: qsTr("Flight Log")

    // Receives active focus when the page becomes current (see main.qml), so the
    // list responds to Return/Enter and Home/End navigation, and Escape reaches
    // handleBack() on the desktop.
    property Item defaultFocusItem: flightList

    // Selection mode, keyed by the UUIDs of the flights. The selection
    // follows the list: a flight that leaves the list is deselected, so that
    // the actions in selection mode only operate on flights that are on
    // screen. A flight leaves the list when the filter hides it, or when it
    // is removed from the flight log. Outside selection mode, export and
    // clear operate on the whole flight log, regardless of the filter.
    ListSelection {
        id: rowSelection

        model: flightProxy
        keyRole: FlightLogModel.UuidRole
    }

    // True if the export and remove actions have flights to operate on: the
    // selection in selection mode, the whole flight log otherwise.
    readonly property bool hasActionTarget: rowSelection.active ? rowSelection.count > 0
                                                                : FlightLog.count > 0

    // True while a flight is recorded and can be ended by hand
    readonly property bool inFlight: FlightLog.detectionState === FlightDetector.InFlight
                                     || FlightLog.detectionState === FlightDetector.LandingPhase

    function isCompletedFlight(flight) {
        const start = flight.startTime.getTime()
        const end = flight.landingTime.getTime()
        return Number.isFinite(start) && Number.isFinite(end) && end >= start && end <= Date.now()
               && flight.uuidString !== FlightLog.flightInProgressUuid
    }

    VereinsfliegerClient { id: vfClient }

    function prepareVereinsflieger(flight) {
        if (!GlobalSettings.vereinsfliegerDraftEnabled || !page.isCompletedFlight(flight))
            return
        const unknown = qsTr("Nicht angegeben")
        const time = d => Number.isFinite(d.getTime()) ? d.toISOString().slice(0, 16).replace("T", " ") + " UTC" : unknown
        const minutes = value => value < 0 ? unknown : Math.floor(value / 60) + ":" + String(value % 60).padStart(2, "0")
        const methods = {"winch": qsTr("Winde"), "aerotow": qsTr("F-Schlepp"), "self": qsTr("Eigenstart")}
        const iso = d => Number.isFinite(d.getTime()) ? d.toISOString() : ""
        const startMeter = flight.engineStartMinutes >= 0 ? flight.engineStartMinutes
                           : flight.engineEndMinutes >= 0 && flight.engineMinutes >= 0 ? flight.engineEndMinutes - flight.engineMinutes : -1
        const endMeter = flight.engineEndMinutes >= 0 ? flight.engineEndMinutes
                         : flight.engineStartMinutes >= 0 && flight.engineMinutes >= 0 ? flight.engineStartMinutes + flight.engineMinutes : -1
        vereinsfliegerDialog.selectedDraft = {
            uuid: flight.uuidString, callsign: flight.aircraftCallsign, pilot: flight.pilotName,
            departure: flight.departureICAO, arrival: flight.arrivalICAO, launch: flight.launchMethod,
            start: iso(flight.startTime), end: iso(flight.landingTime),
            offBlock: iso(flight.offBlockTime), onBlock: iso(flight.onBlockTime),
            landings: flight.landingCount, comment: flight.comments,
            engineMinutes: flight.engineMinutes, meterStart: flight.engineStartMinutes, meterEnd: flight.engineEndMinutes
        }
        const lines = [
            qsTr("Flugdatum: %1").arg(flight.startTime.toISOString().slice(0, 10)),
            qsTr("Pilot: %1").arg(flight.pilotName || unknown),
            qsTr("Kennzeichen: %1").arg(flight.aircraftCallsign || unknown),
            qsTr("Startplatz: %1").arg(flight.departureICAO || unknown),
            qsTr("Landeplatz: %1").arg(flight.arrivalICAO || unknown),
            qsTr("Startart: %1").arg(methods[flight.launchMethod] || unknown),
            qsTr("Off-Block: %1").arg(time(flight.offBlockTime)),
            qsTr("Start: %1").arg(time(flight.startTime)),
            qsTr("Landung: %1").arg(time(flight.landingTime)),
            qsTr("On-Block: %1").arg(time(flight.onBlockTime)),
            qsTr("Flugzeit: %1").arg(flight.flightTime() || unknown),
            qsTr("Blockzeit: %1").arg(flight.blockTime() || unknown),
            qsTr("Landungen: %1").arg(flight.landingCount > 0 ? flight.landingCount : unknown),
            qsTr("Motorlaufzeit (h:mm): %1").arg(minutes(flight.engineMinutes)),
            qsTr("Motorzähler vorher (h:mm): %1").arg(minutes(startMeter) + (startMeter >= 0 && flight.engineStartMinutes < 0 ? qsTr(" (berechnet)") : "")),
            qsTr("Motorzähler nachher (h:mm): %1").arg(minutes(endMeter) + (endMeter >= 0 && flight.engineEndMinutes < 0 ? qsTr(" (berechnet)") : "")),
            qsTr("Bemerkungen: %1").arg(flight.comments || unknown)
        ]
        vereinsfliegerDialog.draft = lines.join("\n")
        vereinsfliegerDialog.open()
    }

    function editFlight(flight) {
        PlatformAdaptor.vibrateBrief()
        flightEditor.edit(flight)
    }

    // True from a header "Save as…" until its result arrives. On Android,
    // FileExchange.saveContent() returns at once and reports the result later
    // through saveContentResult(). ImportManager shows the toast or error.
    property bool savePending: false

    Connections {
        target: FileExchange

        function onSaveContentResult(result) {
            if (!page.savePending) {
                return
            }
            page.savePending = false
            if (result === "") {
                rowSelection.clear()
            }
        }
    }

    // Formats for shareData() and saveData(). Qt has no MIME type for IGC;
    // an IGC file is plain ASCII text.
    readonly property var exportFormats: ({
        "csv": { mimeType: "text/csv", suffix: "csv" },
        "json": { mimeType: "application/json", suffix: "json" },
        "igc": { mimeType: "text/plain", suffix: "igc" },
        "gpx": { mimeType: "application/gpx+xml", suffix: "gpx" }
    })

    function showError(title, text) {
        errorDialog.title = title
        errorDialog.text = text
        errorDialog.open()
    }

    // Shares (Android, iOS) or exports (desktop) data in one of the
    // exportFormats, under the file name fileName. Shows "Aborted" or the
    // error dialog itself; emptyText if there is no data. Returns true on
    // success.
    function shareData(data, format, fileName, emptyText) {
        const title = Global.isAndroidOrIos ? qsTr("Error Sharing Data") : qsTr("Error Exporting Data")
        if (data.byteLength === 0) {
            page.showError(title, emptyText)
            return false
        }
        const errorString = FileExchange.shareContent(data, page.exportFormats[format].mimeType,
                                                      page.exportFormats[format].suffix, fileName)
        if (errorString === "abort") {
            Global.toast.doToast(qsTr("Aborted"))
            return false
        }
        if (errorString !== "") {
            page.showError(title, errorString)
            return false
        }
        return true
    }

    // Saves data (Android) in one of the exportFormats. The result arrives
    // later through saveContentResult(); ImportManager shows the toast or
    // error. With exitSelectionOnSuccess, the page leaves selection mode
    // once the save has succeeded, see savePending.
    function saveData(data, format, fileName, emptyText, exitSelectionOnSuccess) {
        if (data.byteLength === 0) {
            page.showError(qsTr("Error Saving Data"), emptyText)
            return
        }
        // Set before saveContent(): on some platforms the result arrives
        // during the call
        if (exitSelectionOnSuccess)
            page.savePending = true
        FileExchange.saveContent(data, page.exportFormats[format].mimeType,
                                 page.exportFormats[format].suffix, fileName)
    }

    // The selected flights, or the whole flight log outside selection mode,
    // as "csv" (ForeFlight) or "json" (Flight Log JSON). In selection mode
    // without a selected flight there is no data.
    function exportFlights(format) {
        if (rowSelection.active)
            return format === "csv" ? FlightLog.exportToForeFlight(rowSelection.keys)
                                    : FlightLog.exportToJSON(rowSelection.keys)
        return format === "csv" ? FlightLog.exportToForeFlight() : FlightLog.exportToJSON()
    }

    // Shares (Android, iOS) or exports (desktop) the selected flights, or the
    // whole flight log outside selection mode, as "csv" (ForeFlight) or
    // "json" (Flight Log JSON). Leaves selection mode on success.
    function shareFlights(format) {
        const data = page.exportFlights(format)
        if (page.shareData(data, format, qsTr("Flight Log"), qsTr("No data to export."))) {
            Global.toast.doToast(Global.isAndroidOrIos ? qsTr("Flight log shared") : qsTr("Flight log exported"))
            rowSelection.clear()
        }
    }

    // Saves (Android) the selected flights, or the whole flight log outside
    // selection mode, as "csv" or "json". Leaves selection mode once the save
    // has succeeded.
    function saveFlights(format) {
        const data = page.exportFlights(format)
        page.saveData(data, format, qsTr("Flight Log"), qsTr("No data to export."), true)
    }

    // A single flight as "csv" (ForeFlight) or "json" (Flight Log JSON), or
    // its track as "igc"
    function exportFlight(flight, format) {
        switch (format) {
        case "csv":
            return FlightLog.exportToForeFlight([flight.uuidString])
        case "json":
            return FlightLog.exportToJSON([flight.uuidString])
        case "igc":
            return FlightLog.exportToIGC(flight.uuidString)
        case "gpx":
            return FlightLog.exportToGPX(flight.uuidString)
        }
        return new ArrayBuffer(0)
    }

    // Shares (Android, iOS) or exports (desktop) a single flight, or its
    // track, in one of the formats of exportFlight()
    function shareFlight(flight, format) {
        const isTrack = (format === "igc" || format === "gpx")
        if (page.shareData(page.exportFlight(flight, format), format, flight.suggestedFilename(),
                           isTrack ? qsTr("Track data could not be read.") : qsTr("No data to export."))) {
            if (isTrack)
                Global.toast.doToast(Global.isAndroidOrIos ? qsTr("Track shared") : qsTr("Track exported"))
            else
                Global.toast.doToast(Global.isAndroidOrIos ? qsTr("Flight shared") : qsTr("Flight exported"))
        }
    }

    // Saves (Android) a single flight, or its track, in one of the formats
    // of exportFlight()
    function saveFlight(flight, format) {
        page.saveData(page.exportFlight(flight, format), format, flight.suggestedFilename(),
                      (format === "igc" || format === "gpx") ? qsTr("Track data could not be read.") : qsTr("No data to export."), false)
    }

    // Called by main.qml for system Back (Android) and Escape (desktop) before
    // it pops the page. In selection mode, Back leaves selection mode, like the
    // X in the header. Returns true if the key was handled.
    function handleBack(): bool {
        return rowSelection.handleBack()
    }

    header: SelectionHeader {
        selection: rowSelection
        title: page.title
        emptySelectionTitle: qsTr("Select flights")

        // Outside selection mode: the ⋮ menu. Its actions operate on the
        // whole flight log.
        normalActions: [
            ToolButton {
                id: headerMenuToolButton

                icon.source: "/icons/material/ic_more_vert.svg"
                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    headerMenuX.open()
                }

                // Menu texts: actions in Title Case ("Clear Flight Log…"), the
                // checkable settings in sentence case ("Record GPS track"). An
                // ellipsis marks an action that opens a dialog, a file picker or
                // a submenu. Submenu entries continue the submenu title, as in
                // the route editor ("Share…" → "… to GPX file"). The menu is
                // only shown outside selection mode, so its actions operate on
                // the whole flight log.
                AutoSizingMenu {
                    id: headerMenuX
                    cascade: true

                    // The 'Save…' submenu applies to Android only. Submenu entries
                    // cannot be hidden declaratively, so remove it on other platforms.
                    Component.onCompleted: if (!Global.isAndroid) headerMenuX.removeMenu(headerSaveMenu)

                    MenuItem {
                        text: qsTr("Flugsimulator (Testbetrieb)")
                        onTriggered: Global.stackView.push(Qt.resolvedUrl("FlightSimulationPage.qml"))
                    }

                    MenuItem {
                        text: qsTr("Automatic flight detection")
                        checkable: true
                        checked: GlobalSettings.autoFlightDetection
                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            GlobalSettings.autoFlightDetection = checked
                        }
                    }

                    MenuItem {
                        text: qsTr("Record GPS track")
                        checkable: true
                        enabled: GlobalSettings.autoFlightDetection
                        checked: GlobalSettings.autoFlightDetection && GlobalSettings.trackRecording
                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            GlobalSettings.trackRecording = checked
                        }
                    }

                    MenuItem {
                        text: qsTr("Show live flight trace on map")
                        checkable: true
                        enabled: GlobalSettings.autoFlightDetection && GlobalSettings.trackRecording
                        checked: GlobalSettings.autoFlightDetection && GlobalSettings.trackRecording && GlobalSettings.showCurrentFlightTrace
                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            GlobalSettings.showCurrentFlightTrace = checked
                        }
                    }

                    MenuItem {
                        text: qsTr("Vereinsflieger-Integration aktivieren")
                        checkable: true
                        checked: GlobalSettings.vereinsfliegerDraftEnabled
                        onTriggered: {
                            GlobalSettings.vereinsfliegerDraftEnabled = checked
                            if (!checked && vfClient.connected && !vfClient.busy) vfClient.logout()
                        }
                    }

                    MenuItem {
                        visible: GlobalSettings.vereinsfliegerDraftEnabled
                        height: visible ? implicitHeight : 0
                        text: qsTr("Vereinsflieger: Meine Flüge importieren…")
                        onTriggered: {
                            vereinsfliegerDialog.selectedDraft = ({})
                            vereinsfliegerDialog.draft = ""
                            vereinsfliegerDialog.open()
                        }
                    }

                    MenuSeparator {}

                    // Formats in submenus, as in the route editor
                    ExportFormatMenu {
                        title: Global.isAndroidOrIos ? qsTr("Share…") : qsTr("Export…")
                        enabled: page.hasActionTarget

                        onChosen: format => {
                            headerMenuX.close()
                            page.shareFlights(format)
                        }
                    }

                    ExportFormatMenu {
                        id: headerSaveMenu

                        title: qsTr("Save…")
                        enabled: page.hasActionTarget

                        onChosen: format => {
                            headerMenuX.close()
                            page.saveFlights(format)
                        }
                    }

                    MenuItem {
                        text: qsTr("Import Flight Log JSON…")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            if (Global.isIos) {
                                Global.dialogLoader.active = false
                                Global.dialogLoader.setSource("../dialogs/LongTextDialog.qml", {
                                                                  title: qsTr("Import files"),
                                                                  text: qsTr("Locate your file in the app 'Files', open the share menu and choose Enroute."),
                                                                  standardButtons: Dialog.Ok})
                                Global.dialogLoader.active = true
                            } else if (Global.isAndroid) {
                                FileExchange.openFilePicker("")
                            } else {
                                importFlightLogDialog.open()
                            }
                        }

                        FileDialog {
                            id: importFlightLogDialog

                            acceptLabel: qsTr("Import")
                            rejectLabel: qsTr("Cancel")

                            fileMode: FileDialog.OpenFile

                            // This dialog is only ever opened on desktop (see onTriggered above),
                            // so a name filter is always safe to set here.
                            nameFilters: [qsTr("Flight Log JSON File (*.json)")]

                            // The ImportManager imports the file, as it does for a file that
                            // another app sends or that is dropped on the window.
                            onAccepted: {
                                PlatformAdaptor.vibrateBrief()
                                FileExchange.processFileOpenRequest(importFlightLogDialog.selectedFile)
                            }
                            onRejected: {
                                PlatformAdaptor.vibrateBrief()
                            }
                        }
                    }

                    MenuItem {
                        text: qsTr("Hide Track from Map")
                        enabled: FlightLog.displayedTrackUuid !== ""

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            FlightLog.hideTrack()
                        }
                    }

                    MenuItem {
                        text: qsTr("Clear Flight Log…")
                        enabled: page.hasActionTarget

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            clearDialog.open()
                        }
                    }
                }
            }
        ]

        // In selection mode: the actions on the selection, as icons. The
        // other entries of the ⋮ menu (settings, import, hide track) do not
        // depend on the selection.
        selectionActions: [
            SelectionActionButton {
                selection: rowSelection
                text: Global.isAndroidOrIos ? qsTr("Share…") : qsTr("Export…")
                icon.source: Global.isAndroidOrIos ? "/icons/material/ic_share.svg" : "/icons/material/ic_file_upload.svg"

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    shareFormatMenu.open()
                }

                ExportFormatMenu {
                    id: shareFormatMenu

                    onChosen: format => page.shareFlights(format)
                }
            },

            SelectionActionButton {
                selection: rowSelection
                visible: Global.isAndroid
                text: qsTr("Save…")
                icon.source: "/icons/material/ic_save.svg"

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    saveFormatMenu.open()
                }

                ExportFormatMenu {
                    id: saveFormatMenu

                    onChosen: format => page.saveFlights(format)
                }
            },

            SelectionActionButton {
                selection: rowSelection
                text: rowSelection.count === 1 ? qsTr("Remove Selected Flight…")
                                               : qsTr("Remove Selected Flights…")
                icon.source: "/icons/material/ic_delete.svg"

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    removeSelectedDialog.open()
                }
            }
        ]
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right
        anchors.bottomMargin: page.footer.visible ? 0 : SafeInsets.bottom

        // Easy opt-in: the location service starts only after the user enables it.
        Switch {
            Layout.fillWidth: true
            Layout.leftMargin: font.pixelSize
            Layout.rightMargin: font.pixelSize
            text: qsTr("Automatic flight detection")
            checked: GlobalSettings.autoFlightDetection
            onToggled: GlobalSettings.autoFlightDetection = checked
        }

        // Completed flights, assigned to the UTC departure date.
        GridLayout {
            id: summary
            Layout.fillWidth: true
            Layout.leftMargin: GlobalSettings.fontSize
            Layout.rightMargin: GlobalSettings.fontSize
            columns: 3
            readonly property var totals: FlightLog.periodTotals

            function hhmm(seconds) {
                const minutes = Math.floor(seconds / 60)
                return Math.floor(minutes / 60) + ":" + ("0" + (minutes % 60)).slice(-2)
            }

            Repeater {
                model: [
                    {label: qsTr("Heute"), seconds: summary.totals.todaySeconds, landings: summary.totals.todayLandings},
                    {label: qsTr("Monat"), seconds: summary.totals.monthSeconds, landings: summary.totals.monthLandings},
                    {label: qsTr("Jahr"), seconds: summary.totals.yearSeconds, landings: summary.totals.yearLandings}
                ]
                delegate: ColumnLayout {
                    id: statColumn
                    required property var modelData
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: statColumn.modelData.label + " (UTC)"
                        opacity: 0.75
                    }
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: summary.hhmm(statColumn.modelData.seconds) + " h"
                        font.bold: true
                        font.pixelSize: GlobalSettings.fontSize * 1.25
                    }
                    Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("Landungen: %1").arg(statColumn.modelData.landings)
                        opacity: 0.75
                    }
                }
            }
        }

        Label {
            Layout.fillWidth: true
            Layout.leftMargin: font.pixelSize
            Layout.rightMargin: font.pixelSize
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: FlightLog.periodTotals.incomplete > 0
            text: qsTr("Nicht in den Summen: %1 laufende oder unvollständige Einträge.")
                    .arg(FlightLog.periodTotals.incomplete)
            opacity: 0.75
        }

        Label {
            Layout.fillWidth: true
            Layout.leftMargin: font.pixelSize
            Layout.rightMargin: font.pixelSize
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: qsTr("GPS-Schätzwerte: Flugzeiten und Landungen nach dem Flug prüfen.")
            opacity: 0.75
        }

        // Detection status indicator
        Label {
            Layout.fillWidth: true
            Layout.leftMargin: font.pixelSize
            Layout.rightMargin: font.pixelSize
            Layout.topMargin: font.pixelSize / 4.0

            visible: FlightLog.detectionState !== FlightDetector.Idle
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap

            // One colour per state, from the Material palette. The shades
            // keep a contrast of at least 4.5:1 to the page background in
            // either theme. Orange is too light on white in every shade, so
            // the light theme uses Deep Orange.
            color: {
                const dark = Material.theme === Material.Dark
                switch (FlightLog.detectionState) {
                case FlightDetector.InFlight:
                    return Material.color(Material.Green, dark ? Material.Shade300 : Material.Shade800)
                case FlightDetector.LandingPhase:
                    return Material.color(Material.Blue, dark ? Material.Shade300 : Material.Shade800)
                default:
                    return dark ? Material.color(Material.Orange, Material.Shade300)
                                : Material.color(Material.DeepOrange, Material.Shade900)
                }
            }
            text: {
                let status = ""
                switch (FlightLog.detectionState) {
                case FlightDetector.TakeoffPhase:
                    status = "✈ " + qsTr("Takeoff detected — confirming altitude…")
                    break
                case FlightDetector.InFlight:
                    status = "✈ " + (GlobalSettings.trackRecording
                        ? qsTr("In flight — recording…")
                        : qsTr("In flight"))
                    break
                case FlightDetector.LandingPhase:
                    status = "✈ " + qsTr("Landing detected — confirming…")
                    break
                case FlightDetector.Idle:
                default:
                    return ""
                }
                // Why the flight in progress has no edit button
                if (FlightLog.flightInProgressUuid !== "")
                    status += "\n" + qsTr("The flight in progress can be edited after landing.")
                return status
            }
        }

        FilterField {
            id: flightFilter

            listView: flightList

            Layout.fillWidth: true
            Layout.leftMargin: font.pixelSize/2.0
            Layout.rightMargin: font.pixelSize/2.0
        }

        DecoratedListView {
            id: flightList

            Layout.fillWidth: true
            Layout.fillHeight: true

            clip: true

            model: NameFilterProxyModel {
                id: flightProxy

                sourceModel: FlightLog.flightsModel
                filterRoleName: "searchKey"
                filterRoleIsSimplified: true
                filter: flightFilter.filter
            }

            delegate: flightDelegate
        }

        Label {
            Layout.fillWidth: true
            Layout.fillHeight: true

            visible: (flightList.count === 0)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            leftPadding: font.pixelSize * 2
            rightPadding: font.pixelSize * 2

            textFormat: Text.RichText
            wrapMode: Text.Wrap
            text: {
                if (flightFilter.filter !== "")
                    return qsTr("<h3>Sorry!</h3><p>No flights match your filter.</p>")
                if (GlobalSettings.autoFlightDetection)
                    return qsTr("<h3>No flights recorded</h3><p>Flights will be automatically recorded when takeoff and landing are detected near airfields. You can also add flights manually using the button below.</p>")
                return qsTr("<h3>No flights recorded</h3><p>Add flights using the button below.</p><p>The app can also record flights by itself, when it detects takeoff and landing near airfields. To use this, turn on \u201CAutomatic flight detection\u201D in the menu at the top right.</p>")
            }
        }
    }

    Component {
        id: flightDelegate

        RowLayout {
            id: flightRow

            required property flight flight

            // The flight in progress cannot be edited, from the confirmed
            // takeoff to the landing. The editor writes back every field,
            // also those that the user did not touch, so it would overwrite
            // a landing that is detected while it is open. Other flights can
            // be edited during a flight, as flights can be added.
            readonly property bool inProgress: flight.uuidString === FlightLog.flightInProgressUuid

            width: flightList.width
            height: iDel.height

            // Return/Enter on the highlighted row triggers its primary action
            // (the trailing buttons stay mouse-only).
            signal clicked()
            onClicked: iDel.clicked()

            SelectionCheckBox {
                selection: rowSelection
                key: flightRow.flight.uuidString
            }

            SwipeToDeleteDelegate {
                id: iDel
                Layout.fillWidth: true

                // No swipe to delete in selection mode
                swipe.enabled: !rowSelection.active

                // Horizontal margins must come from the delegate's padding, not
                // from anchors on the contentItem: a SwipeDelegate moves its
                // contentItem sideways while swiping, so it refuses to lay out a
                // contentItem that carries horizontal anchors.
                leftPadding: font.pixelSize
                rightPadding: font.pixelSize

                contentItem: ColumnLayout {
                    spacing: 2

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Label {
                            Layout.fillWidth: true
                            text: {
                                var dep = flightRow.flight.departureICAO !== "" ? flightRow.flight.departureICAO : "?"
                                var arr = flightRow.flight.arrivalICAO !== "" ? flightRow.flight.arrivalICAO : "?"
                                return dep + "  \u2192  " + arr
                            }
                            font.bold: true
                            font.pixelSize: iDel.font.pixelSize * 1.1
                            elide: Text.ElideRight
                        }

                        // Tinted with the text colour of the theme, so it
                        // reads in night mode as well
                        Icon {
                            visible: flightRow.flight.hasTrack
                            source: "/icons/material/ic_timeline.svg"
                            Layout.preferredWidth: iDel.font.pixelSize * 1.1
                            Layout.preferredHeight: iDel.font.pixelSize * 1.1
                            opacity: 0.6
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        // As in "2026-11-25   23:30 – 00:30⁺¹ UTC"
                        text: {
                            const times = flightRow.flight.timeSummary()
                            return times !== "" ? times : qsTr("No time data")
                        }
                        font.pixelSize: iDel.font.pixelSize * 0.9
                        opacity: 0.7
                        elide: Text.ElideRight
                    }

                    Label {
                        Layout.fillWidth: true
                        visible: text !== ""
                        text: {
                            // Fields separated by " \u2022 ", as elsewhere in the
                            // app. The short fields that the app computes do not
                            // break: their spaces become no-break spaces
                            // (\u00A0), so they wrap only at the space after a
                            // "\u2022". Pilot name and comment are free text and
                            // keep their spaces, so a long text wraps between
                            // words. Line breaks in the free text (possible
                            // through a JSON import) become spaces.
                            const noBreak = function(p) { return p.replace(/ /g, "\u00A0") }
                            const freeText = function(p) { return p.replace(/\s+/g, " ").trim() }
                            var parts = []
                            if (flightRow.flight.aircraftCallsign !== "")
                                parts.push(noBreak(flightRow.flight.aircraftCallsign))
                            if (flightRow.inProgress) {
                                const elapsed = (Clock.time.getTime() - flightRow.flight.startTime.getTime()) / 1000
                                if (Number.isFinite(elapsed) && elapsed >= 0)
                                    parts.push(noBreak(qsTr("Flugzeit (geschätzt): %1 h").arg(summary.hhmm(elapsed))))
                            }
                            parts.push(...flightRow.flight.calculatedValues(Navigator.aircraft).map(noBreak))
                            if (flightRow.flight.landingCount > 1)
                                parts.push(noBreak(qsTr("Landings: %1").arg(flightRow.flight.landingCount)))
                            if (freeText(flightRow.flight.pilotName) !== "")
                                parts.push(freeText(flightRow.flight.pilotName))
                            if (freeText(flightRow.flight.comments) !== "")
                                parts.push(freeText(flightRow.flight.comments))
                            return parts.join("\u00A0\u2022 ")
                        }
                        wrapMode: Text.Wrap
                        // At most three lines; the comment comes last and is
                        // cut off with "…". The editor shows the full text.
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        font.pixelSize: iDel.font.pixelSize * 0.85
                        opacity: 0.6
                    }
                }

                // Primary action: toggle the selection in selection mode, edit
                // the flight otherwise. The flight in progress cannot be
                // edited; a tap says so.
                onClicked: {
                    if (rowSelection.active) {
                        PlatformAdaptor.vibrateBrief()
                        rowSelection.toggle(flightRow.flight.uuidString)
                    } else if (flightRow.inProgress) {
                        Global.toast.doToast(qsTr("The flight in progress can be edited after landing."))
                    } else {
                        page.editFlight(flightRow.flight)
                    }
                }

                // Use the delegate's own signal, not a TapHandler: only a
                // connected pressAndHold makes the delegate suppress the click
                // that would otherwise follow on release and toggle the
                // selection back.
                onPressAndHold: {
                    // Ignore a press that was cancelled, for instance by the
                    // Android back gesture that starts on this row. Qt bug:
                    // QQuickSwipeDelegate::mouseUngrabEvent() only resets
                    // pressed, but does not stop the press-and-hold timer,
                    // so pressAndHold still follows (seen in Qt 6.12.1).
                    if (!iDel.pressed)
                        return
                    PlatformAdaptor.vibrateBrief()
                    rowSelection.startWith(flightRow.flight.uuidString)
                }

                swipe.onCompleted: {
                    PlatformAdaptor.vibrateBrief()
                    removeDialog.flightUuid = flightRow.flight.uuidString
                    removeDialog.open()
                    // The row is removed from the model if the user confirms.
                    // Otherwise it stays, so return it to its normal position.
                    iDel.swipe.close()
                }
            }

            ToolButton {
                visible: !rowSelection.active && !flightRow.inProgress
                icon.source: "/icons/material/ic_mode_edit.svg"
                onClicked: page.editFlight(flightRow.flight)
            }

            MenuToolButton {
                visible: !rowSelection.active

                menu: AutoSizingMenu {
                    id: cptMenu

                    // Cascade, as the header menu. A submenu that replaces its
                    // menu does not take the Android Back key: Back would
                    // close the page instead of the submenu.
                    cascade: true

                    // The 'Save…' submenu applies to Android only. Submenu entries
                    // cannot be hidden declaratively, so remove it on other platforms.
                    Component.onCompleted: if (!Global.isAndroid) cptMenu.removeMenu(rowSaveMenu)

                    Action {
                        text: FlightLog.displayedTrackUuid === flightRow.flight.uuidString ? qsTr("Hide from Map") : qsTr("Show on Map")
                        enabled: flightRow.flight.hasTrack

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            if (FlightLog.displayedTrackUuid === flightRow.flight.uuidString) {
                                FlightLog.hideTrack()
                            } else if (!FlightLog.showTrack(flightRow.flight.uuidString)) {
                                Global.toast.doToast(qsTr("Track data could not be read."))
                            }
                        }
                    }

                    Action {
                        text: qsTr("Flugweg wiedergeben")
                        enabled: flightRow.flight.hasTrack && !flightRow.inProgress
                        onTriggered: {
                            const points = FlightLog.replayTrack(flightRow.flight.uuidString)
                            if (points.length === 0) {
                                Global.toast.doToast(qsTr("Track data could not be read."))
                                return
                            }
                            replayDialog.prepare(points)
                        }
                    }

                    MenuItem {
                        visible: GlobalSettings.vereinsfliegerDraftEnabled
                        height: visible ? implicitHeight : 0
                        enabled: !flightRow.inProgress && page.isCompletedFlight(flightRow.flight)
                        text: vfClient.readOnly ? qsTr("Vereinsflieger: Flugentwurf prüfen…") : qsTr("Vereinsflieger: Flug übertragen…")
                        onTriggered: page.prepareVereinsflieger(flightRow.flight)
                    }

                    ExportFormatMenu {
                        title: Global.isAndroidOrIos ? qsTr("Share…") : qsTr("Export…")
                        formats: ["csv", "json", "igc", "gpx"]
                        igcEnabled: flightRow.flight.hasTrack
                        gpxEnabled: flightRow.flight.hasTrack && !flightRow.inProgress

                        onChosen: format => {
                            cptMenu.close()
                            page.shareFlight(flightRow.flight, format)
                        }
                    }

                    ExportFormatMenu {
                        id: rowSaveMenu

                        title: qsTr("Save…")
                        formats: ["csv", "json", "igc", "gpx"]
                        igcEnabled: flightRow.flight.hasTrack
                        gpxEnabled: flightRow.flight.hasTrack && !flightRow.inProgress

                        onChosen: format => {
                            cptMenu.close()
                            page.saveFlight(flightRow.flight, format)
                        }
                    }

                    Action {
                        text: qsTr("Delete IGC Track…")
                        // The recorder is writing the track of the flight in
                        // progress; FlightLog.removeTrack() refuses it
                        enabled: flightRow.flight.hasTrack && !flightRow.inProgress

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            removeTrackDialog.flightUuid = flightRow.flight.uuidString
                            removeTrackDialog.open()
                        }
                    }

                    Action {
                        text: qsTr("Remove…")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            removeDialog.flightUuid = flightRow.flight.uuidString
                            removeDialog.open()
                        }
                    }
                }
            }
        }
    }

    // In selection mode, "Add Flight" is hidden: the header shows the actions
    // on the selection. "End Flight" stays. Without a button, the footer is
    // hidden as a whole, and the list takes the bottom safe-area inset.
    footer: Footer {
        // Not addFlightButton.visible: a child of a hidden item reads as
        // invisible, so the footer would never show again
        visible: !rowSelection.active || page.inFlight

        ColumnLayout {
            width: parent.width

            // "End Flight" sits here, next to "Add Flight", and not above the
            // list: there it left no room for the list on landscape phones.
            // On narrow screens both buttons shrink and elide their text. The
            // spacers center the buttons; they take the space left over once
            // the buttons have their full width. The layout rounds sizes down
            // to whole pixels, so round the maximum up: with a fractional
            // implicitWidth as maximum, the text was elided by a fraction of
            // a pixel.
            RowLayout {
                Item { Layout.fillWidth: true }

                Button {
                    id: addFlightButton

                    visible: !rowSelection.active
                    flat: true
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    text: qsTr("Add Flight")
                    icon.source: "/icons/material/ic_add_circle.svg"

                    onClicked: {
                        PlatformAdaptor.vibrateBrief()

                        // Prefill aircraft callsign from current aircraft
                        var acName = Navigator.aircraft.name

                        // Prefill arrival with the airfield where the device is
                        // on the ground now: the flight is probably logged right
                        // after landing there. currentAirfield() is invalid in
                        // flight, also while automatic flight detection is off.
                        var nearestAD = ""
                        const wp = FlightLog.currentAirfield()
                        if (wp.isValid)
                            nearestAD = wp.shortName

                        // Prefill departure with last arrival of this aircraft.
                        // Without one, assume a local flight from the airfield
                        // where the device is now.
                        var departure = FlightLog.lastArrivalICAO(acName)
                        if (departure === "")
                            departure = nearestAD

                        flightEditor.addFlight(departure, nearestAD, acName)
                    }
                }

                // Manual "End Flight" button, visible when in flight and
                // auto-detection cannot detect the landing (e.g. no nearby
                // ICAO airport, GPS issues).
                Button {
                    id: endFlightButton

                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)

                    visible: page.inFlight
                    text: qsTr("End Flight")
                    icon.source: "/icons/material/ic_flight_land.svg"
                    highlighted: true

                    onClicked: {
                        PlatformAdaptor.vibrateBrief()
                        endFlightDialog.open()
                    }
                }

                Item { Layout.fillWidth: true }
            }
        }
    }


    //
    // Dialogs
    //

    FlightReplayDialog {
        id: replayDialog
        parent: page
    }

    CenteringDialog {
        id: vereinsfliegerDialog
        title: selectedDraft.uuid ? qsTr("Vereinsflieger – Flug prüfen") : qsTr("Vereinsflieger – Meine Flüge")
        modal: true
        standardButtons: Dialog.Close
        property string draft: ""
        property var selectedDraft: ({})
        property string mappedDeparture: ""
        property string mappedArrival: ""
        function refreshAirfieldNames() {
            const from = vfClient.mappedAirfield(selectedDraft.departure || "")
            const to = vfClient.mappedAirfield(selectedDraft.arrival || "")
            if (from !== mappedDeparture || to !== mappedArrival) {
                mappedDeparture = from
                mappedArrival = to
                if (confirmTransfer) confirmTransfer.checked = false
            }
        }
        Connections {
            target: vfClient
            function onChanged() { vereinsfliegerDialog.refreshAirfieldNames() }
        }
        readonly property bool hasFlight: Boolean(selectedDraft.uuid)
        readonly property bool durationOnly: hasFlight && selectedDraft.engineMinutes >= 0
            && selectedDraft.meterStart < 0 && selectedDraft.meterEnd < 0
        // A re-evaluation after every completed request (including failure)
        // reads the durable local journal again.
        readonly property string transferState: hasFlight && !vfClient.busy
            ? vfClient.transferStatus(selectedDraft.uuid) : ""
        onAboutToShow: {
            refreshAirfieldNames()
            chargeMode.currentIndex = 0
            confirmTransfer.checked = false
            omitMeters.checked = false
        }
        onClosed: {
            draft = ""
            selectedDraft = ({})
            vfPassword.text = ""
            vfAppKey.text = ""
            vfOtp.text = ""
            confirmTransfer.checked = false
        }

        contentItem: ScrollView {
            id: vfScroll
            clip: true
            implicitHeight: Math.min(vereinsfliegerDialog.avHeight * 0.76, vfContent.implicitHeight)
            contentWidth: availableWidth
            ColumnLayout {
                id: vfContent
                width: vfScroll.availableWidth
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Die direkte Anbindung nutzt die Vereinsflieger-REST-Schnittstelle. Kein Zusatzserver. Zugangsdaten bleiben nur für die Anmeldung im Arbeitsspeicher; die Sitzung wird nach 15 Minuten Inaktivität beendet.")
                }

                Label {
                    Layout.fillWidth: true
                    visible: vfClient.readOnly
                    wrapMode: Text.Wrap
                    font.bold: true
                    text: qsTr("Testversion: Anmeldung und Abruf eigener Flüge. Keine Flugübertragung an den Verein möglich.")
                }

                Label {
                    Layout.fillWidth: true
                    visible: !vfClient.readOnly
                    wrapMode: Text.Wrap
                    font.bold: true
                    text: qsTr("Sendetest: Es können echte Vereinseinträge entstehen. Nur einen tatsächlich durchgeführten, noch nicht erfassten Motorflug oder ein freigegebenes Testvereinskonto verwenden. Bei der Vorprüfung wird kein Flug angelegt.")
                }

                ColumnLayout {
                    visible: !vfClient.connected
                    Layout.fillWidth: true
                    Label { text: qsTr("Vereins-ID (CID)") }
                    TextField {
                        id: vfCid
                        Layout.fillWidth: true
                        placeholderText: qsTr("Vereins-ID")
                        inputMethodHints: Qt.ImhDigitsOnly
                        validator: IntValidator { bottom: 1 }
                        enabled: !vfClient.busy
                    }
                    Label { text: qsTr("Benutzername") }
                    TextField {
                        id: vfUser
                        Layout.fillWidth: true
                        enabled: !vfClient.busy
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                    }
                    Label { text: qsTr("Passwort") }
                    TextField {
                        id: vfPassword
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        enabled: !vfClient.busy
                    }
                    Label { text: qsTr("Vereins-AppKey") }
                    TextField {
                        id: vfAppKey
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        enabled: !vfClient.busy
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("AppKey: Vereinsstammdaten → Einstellungen → REST Interface. Nicht veröffentlichen.")
                    }
                    Label { text: vfClient.needsTwoFactor ? qsTr("Zwei-Faktor-Code erforderlich") : qsTr("Zwei-Faktor-Code (optional)") }
                    TextField {
                        id: vfOtp
                        Layout.fillWidth: true
                        echoMode: TextInput.Password
                        enabled: !vfClient.busy
                        inputMethodHints: Qt.ImhDigitsOnly
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Bei Vereinsflieger anmelden")
                        enabled: !vfClient.busy && vfCid.acceptableInput && vfUser.text.trim() !== ""
                                 && vfPassword.text !== "" && vfAppKey.text.trim() !== ""
                        onClicked: {
                            vfClient.login(vfUser.text, vfPassword.text, vfAppKey.text, Number(vfCid.text), vfOtp.text)
                            vfPassword.text = ""
                            vfAppKey.text = ""
                            vfOtp.text = ""
                            confirmTransfer.checked = false
                        }
                    }
                }
                RowLayout {
                    visible: vfClient.connected
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Angemeldet: %1 · Verein %2").arg(vfClient.accountName).arg(vfClient.clubId)
                    }
                    Button {
                        text: qsTr("Abmelden")
                        enabled: !vfClient.busy
                        onClicked: {
                            confirmTransfer.checked = false
                            vfClient.logout()
                        }
                    }
                }

                Button {
                    Layout.fillWidth: true
                    visible: vfClient.connected
                    enabled: !vfClient.busy
                    text: qsTr("Flugplatzzuordnungen für Vereinsflieger…")
                    onClicked: vfAliasDialog.open()
                }

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: vfClient.message !== ""
                    text: vfClient.message
                    font.bold: true
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: vereinsfliegerDialog.hasFlight
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Kontrolliere die gespeicherten Werte. Übertragen wird ein Normalflug als angemeldeter Pilot in das Vereinsflugbuch; die Abrechnung kann ausgelöst werden. Ein möglicher Doppeleintrag blockiert die Übertragung.")
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        font.bold: true
                        text: qsTr("Übertragung an Vereinsflieger: %1 → %2")
                            .arg(vereinsfliegerDialog.mappedDeparture || qsTr("Nicht angegeben"))
                            .arg(vereinsfliegerDialog.mappedArrival || qsTr("Nicht angegeben"))
                    }
                    TextArea {
                        id: draftField
                        Layout.fillWidth: true
                        readOnly: true
                        selectByMouse: true
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        text: vereinsfliegerDialog.draft
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: vereinsfliegerDialog.selectedDraft.launch !== "self"
                        text: qsTr("Direkte Übertragung derzeit nur bei Startart Eigenstart (Motorflug).")
                    }
                    Label { text: qsTr("Abrechnung") }
                    ComboBox {
                        id: chargeMode
                        Layout.fillWidth: true
                        enabled: !vfClient.busy
                        model: [qsTr("Bitte wählen"), qsTr("Keine Abrechnung"), qsTr("Pilot zahlt")]
                        onActivated: confirmTransfer.checked = false
                    }
                    CheckBox {
                        id: omitMeters
                        Layout.fillWidth: true
                        visible: vereinsfliegerDialog.durationOnly
                        enabled: !vfClient.busy
                        text: qsTr("Ohne Zählerstände übertragen (Laufzeit bleibt lokal)")
                        onToggled: confirmTransfer.checked = false
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: vereinsfliegerDialog.durationOnly && !omitMeters.checked
                        wrapMode: Text.Wrap
                        text: qsTr("Vereinsflieger benötigt einen echten Anfangs- oder Endzählerstand. Ergänze einen Zähler oder bestätige ausdrücklich, dass die Motorzeit nur lokal verbleibt.")
                    }
                    CheckBox {
                        id: confirmTransfer
                        Layout.fillWidth: true
                        enabled: vfClient.connected && !vfClient.busy
                        text: qsTr("Flug, Pilot und Abrechnung bestätigt")
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: vereinsfliegerDialog.transferState !== ""
                        text: vereinsfliegerDialog.transferState === "confirmed"
                              ? qsTr("Dieser Flug wurde bereits übertragen oder aus Vereinsflieger importiert.")
                              : qsTr("Übertragung gesperrt: Status unklar oder lokales Journal nicht verfügbar. Bitte vorhandenen Flug prüfen.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Vorprüfung (ohne Übertragung)")
                        enabled: vfClient.connected && !vfClient.busy
                            && vereinsfliegerDialog.transferState === ""
                            && chargeMode.currentIndex > 0
                            && (!vereinsfliegerDialog.durationOnly || omitMeters.checked)
                        onClicked: vfClient.preflightFlight(vereinsfliegerDialog.selectedDraft,
                                                            chargeMode.currentIndex, omitMeters.checked)
                    }
                    Button {
                        Layout.fillWidth: true
                        highlighted: true
                        text: vfClient.readOnly ? qsTr("Übertragung in der Testversion gesperrt") : qsTr("Übertragung vorbereiten…")
                        enabled: !vfClient.readOnly && GlobalSettings.vereinsfliegerDraftEnabled && vfClient.connected
                            && !vfClient.busy && vereinsfliegerDialog.transferState === ""
                            && vereinsfliegerDialog.selectedDraft.launch === "self"
                            && chargeMode.currentIndex > 0 && confirmTransfer.checked
                            && (!vereinsfliegerDialog.durationOnly || omitMeters.checked)
                        onClicked: {
                            vfSendConfirm.flight = Object.assign({}, vereinsfliegerDialog.selectedDraft)
                            vfSendConfirm.departureName = vereinsfliegerDialog.mappedDeparture
                            vfSendConfirm.arrivalName = vereinsfliegerDialog.mappedArrival
                            vfSendConfirm.account = vfClient.accountName
                            vfSendConfirm.club = vfClient.clubId
                            vfSendConfirm.charge = chargeMode.currentIndex
                            vfSendConfirm.chargeLabel = chargeMode.currentText
                            vfSendConfirm.omit = omitMeters.checked
                            vfSendConfirm.open()
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Vorhandenen Flug prüfen (nur lesen)")
                        enabled: vfClient.connected && !vfClient.busy
                        onClicked: vfClient.checkExisting(vereinsfliegerDialog.selectedDraft)
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: vfClient.matchingRemoteId !== "" && vfClient.matchingLocalUuid === vereinsfliegerDialog.selectedDraft.uuid
                        text: qsTr("Flug %1 passt zu Pilot, Kennzeichen, Orten und Flugzeiten. Prüfe Motorzeiten und Abrechnung im Vereinsflieger, bevor du den vorhandenen Eintrag zuordnest.").arg(vfClient.matchingRemoteId)
                    }
                    Button {
                        Layout.fillWidth: true
                        visible: vfClient.matchingRemoteId !== "" && vfClient.matchingLocalUuid === vereinsfliegerDialog.selectedDraft.uuid
                        enabled: vfClient.connected && !vfClient.busy && confirmTransfer.checked
                        text: qsTr("Geprüften vorhandenen Flug zuordnen")
                        onClicked: {
                            vfClient.linkExisting(vereinsfliegerDialog.selectedDraft, confirmTransfer.checked)
                            confirmTransfer.checked = false
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Flugdaten kopieren")
                        onClicked: { draftField.selectAll(); draftField.copy(); draftField.deselect() }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    visible: vfClient.connected && !vereinsfliegerDialog.hasFlight
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Lade die letzten Flüge als Pilot. Bestehende lokale Flüge werden nicht überschrieben; FI-Flüge ohne eigene Pilotenzuordnung werden nicht importiert.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Letzte 100 eigene Flüge abrufen")
                        enabled: !vfClient.busy
                        onClicked: vfClient.fetchOwnFlights(100)
                    }
                    ComboBox {
                        id: vfImportSelection
                        Layout.fillWidth: true
                        visible: count > 0
                        model: vfClient.ownFlights
                        textRole: "label"
                        enabled: !vfClient.busy
                    }
                    Button {
                        Layout.fillWidth: true
                        visible: vfImportSelection.count > 0
                        enabled: !vfClient.busy && vfImportSelection.currentIndex >= 0
                        text: qsTr("Ausgewählten Flug lokal importieren")
                        onClicked: {
                            const index = vfImportSelection.currentIndex
                            const result = FlightLog.importVereinsfliegerFlight(vfClient.ownFlights[index])
                            if (result === "") {
                                const noted = vfClient.noteImported(index)
                                Global.toast.doToast(noted ? qsTr("Flug importiert") : qsTr("Flug importiert; Übertragungsjournal nicht bestätigt"))
                            } else Global.toast.doToast(result)
                        }
                    }
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Vereinsflieger im Browser öffnen")
                    onClicked: {
                        if (!Qt.openUrlExternally("https://www.vereinsflieger.de/"))
                            Global.toast.doToast(qsTr("Vereinsflieger konnte nicht geöffnet werden."))
                    }
                }
                Label {
                    Layout.fillWidth: true
                    visible: vfClient.busy
                    wrapMode: Text.Wrap
                    text: qsTr("Anfrage läuft. Bitte nicht erneut absenden.")
                }
            }
        }
    }

    CenteringDialog {
        id: vfAliasDialog
        title: qsTr("Flugplatzzuordnungen")
        modal: true
        standardButtons: Dialog.Close
        closePolicy: Popup.CloseOnEscape
        onAboutToShow: {
            aliasSource.text = vereinsfliegerDialog.selectedDraft.departure || "MEIERSBERG"
            aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
            aliasMessage.text = ""
        }

        contentItem: ScrollView {
            id: aliasScroll
            clip: true
            implicitHeight: Math.min(vfAliasDialog.avHeight * 0.76, aliasContent.implicitHeight)
            contentWidth: availableWidth
            ColumnLayout {
                id: aliasContent
                width: aliasScroll.availableWidth
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Die exakte Schreibweise wird nur bei der Übertragung an Vereinsflieger verwendet. Lokale Flüge und ICAO-Daten bleiben unverändert. Eigene Zuordnungen gelten für Verein %1 und bleiben auf diesem Gerät gespeichert.").arg(vfClient.clubId)
                }
                Label { text: qsTr("Vorhandene Zuordnungen") }
                ComboBox {
                    id: aliasList
                    Layout.fillWidth: true
                    readonly property var aliases: vfClient.airfieldAliases
                    model: Object.keys(aliases).sort().map(key => ({ source: key, label: key.toUpperCase() + " → " + String(aliases[key]) }))
                    textRole: "label"
                    valueRole: "source"
                    onActivated: {
                        aliasSource.text = String(currentValue)
                        aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
                        aliasMessage.text = ""
                    }
                }
                Label { text: qsTr("Flugplatz in Enroute NBG") }
                TextField {
                    id: aliasSource
                    Layout.fillWidth: true
                    placeholderText: "MEIERSBERG"
                    maximumLength: 120
                    onEditingFinished: aliasTarget.text = vfClient.mappedAirfield(text)
                }
                Label { text: qsTr("Exakter Name in Vereinsflieger") }
                TextField {
                    id: aliasTarget
                    Layout.fillWidth: true
                    placeholderText: "Meiersberg"
                    maximumLength: 120
                    inputMethodHints: Qt.ImhNoAutoUppercase
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Zuordnung speichern")
                    enabled: vfClient.connected && !vfClient.busy && aliasSource.text.trim() !== "" && aliasTarget.text.trim() !== ""
                    onClicked: {
                        const result = vfClient.saveAirfieldAlias(aliasSource.text, aliasTarget.text)
                        aliasMessage.text = result || qsTr("Zuordnung gespeichert.")
                    }
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Eigene Zuordnung entfernen / Standard wiederherstellen")
                    enabled: vfClient.connected && !vfClient.busy && aliasSource.text.trim() !== ""
                    onClicked: {
                        const result = vfClient.removeAirfieldAlias(aliasSource.text)
                        aliasMessage.text = result || qsTr("Eigene Zuordnung entfernt.")
                        if (!result) aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
                    }
                }
                Label {
                    id: aliasMessage
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: text !== ""
                }
            }
        }
    }

    // A second, separate confirmation makes the real server write explicit.
    CenteringDialog {
        id: vfSendConfirm
        modal: true
        closePolicy: Popup.CloseOnEscape
        title: qsTr("Echten Flug an Vereinsflieger senden?")
        standardButtons: Dialog.Yes | Dialog.No
        property var flight: ({})
        property string departureName: ""
        property string arrivalName: ""
        property string account: ""
        property int club: 0
        property int charge: 0
        property string chargeLabel: ""
        property bool omit: false

        contentItem: Label {
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: qsTr("Verein: %1\nAngemeldet als (Pilot): %2\nPilot im lokalen Flugbuch: %3\nKennzeichen: %4\nStartplatz (Vereinsflieger): %5\nLandeplatz (Vereinsflieger): %6\nStart (UTC): %7\nLandung (UTC): %8\nAbrechnung: %9\n\nNur bestätigen, wenn dieser Flug wirklich durchgeführt und noch nicht erfasst wurde. Es wird ein echter Vereinseintrag angelegt; Fluggebühren sind möglich. Die App prüft vor dem Senden erneut auf Doppeleinträge.")
                .arg(vfSendConfirm.club).arg(vfSendConfirm.account)
                .arg(vfSendConfirm.flight.pilot || qsTr("Nicht angegeben"))
                .arg(vfSendConfirm.flight.callsign || "")
                .arg(vfSendConfirm.departureName).arg(vfSendConfirm.arrivalName)
                .arg((vfSendConfirm.flight.start || "").replace("T", " ").slice(0, 16))
                .arg((vfSendConfirm.flight.end || "").replace("T", " ").slice(0, 16))
                .arg(vfSendConfirm.chargeLabel)
        }

        onAccepted: {
            if (vereinsfliegerDialog.opened && confirmTransfer.checked
                    && vereinsfliegerDialog.selectedDraft.uuid === flight.uuid
                    && vfClient.connected && !vfClient.busy && !vfClient.readOnly
                    && GlobalSettings.vereinsfliegerDraftEnabled
                    && vfClient.clubId === club && vfClient.accountName === account
                    && vfClient.mappedAirfield(flight.departure || "") === departureName
                    && vfClient.mappedAirfield(flight.arrival || "") === arrivalName
                    && chargeMode.currentIndex === charge && omitMeters.checked === omit) {
                vfClient.submitFlight(flight, charge, omit, true)
            }
            confirmTransfer.checked = false
            flight = ({})
        }
        onRejected: {
            confirmTransfer.checked = false
            flight = ({})
        }
    }

    // Error of an export, share or save; see showError()
    LongTextDialog {
        id: errorDialog

        standardButtons: Dialog.Ok
    }

    LongTextDialog {
        id: removeTrackDialog

        property string flightUuid: ""

        title: qsTr("Delete Track?")
        text: qsTr("Once deleted, the recorded track data cannot be restored.")
        standardButtons: Dialog.No | Dialog.Yes

        onAccepted: {
            if (FlightLog.removeTrack(removeTrackDialog.flightUuid)) {
                Global.toast.doToast(qsTr("Track deleted"))
            }
        }
    }

    LongTextDialog {
        id: removeDialog

        property string flightUuid: ""

        // Removing the flight in progress stops its recording
        readonly property bool inProgress: (flightUuid !== "") && (flightUuid === FlightLog.flightInProgressUuid)

        title: inProgress ? qsTr("Remove Flight in Progress?") : qsTr("Remove Flight?")
        text: inProgress ? "<p>" + qsTr("This flight is still being recorded. If you remove it, the recording stops.")
                           + "</p><p>" + qsTr("Once removed, this flight record cannot be restored.") + "</p>"
                         : qsTr("Once removed, this flight record cannot be restored.")
        standardButtons: Dialog.No | Dialog.Yes

        onAccepted: {
            if (FlightLog.removeFlight(removeDialog.flightUuid)) {
                Global.toast.doToast(qsTr("Flight removed"))
            }
        }
    }

    LongTextDialog {
        id: clearDialog

        title: qsTr("Clear Flight Log?")
        // Clearing the log also stops the recording of the flight in progress
        text: (FlightLog.flightInProgressUuid !== "")
              ? "<p>" + qsTr("A flight is being recorded. Clearing the flight log stops the recording.")
                + "</p><p>" + qsTr("Once cleared, the flight log cannot be restored.") + "</p>"
              : qsTr("Once cleared, the flight log cannot be restored.")
        standardButtons: Dialog.No | Dialog.Yes

        onAccepted: {
            if (FlightLog.clearFlights()) {
                Global.toast.doToast(qsTr("Flight log cleared"))
            }
        }
    }

    LongTextDialog {
        id: removeSelectedDialog

        // Removing the flight in progress stops its recording
        readonly property bool containsFlightInProgress: (FlightLog.flightInProgressUuid !== "")
                                                         && rowSelection.keys.includes(FlightLog.flightInProgressUuid)
        readonly property string irreversible: rowSelection.count === 1
                                               ? qsTr("Once removed, the selected flight record cannot be restored.")
                                               : qsTr("Once removed, the selected flight records cannot be restored.")

        title: rowSelection.count === 1 ? qsTr("Remove Selected Flight?")
                                        : qsTr("Remove Selected Flights?")
        text: containsFlightInProgress
              ? "<p>" + qsTr("The selection contains the flight in progress. If you remove it, the recording stops.")
                + "</p><p>" + irreversible + "</p>"
              : irreversible
        standardButtons: Dialog.No | Dialog.Yes

        onAccepted: {
            // Take the count first: the selection loses removed flights
            const count = rowSelection.count
            // On failure, keep the selection, so that the user can try again
            if (FlightLog.removeFlights(rowSelection.keys)) {
                Global.toast.doToast(count === 1 ? qsTr("Flight removed") : qsTr("Flights removed"))
                rowSelection.clear()
            }
        }
    }

    LongTextDialog {
        id: endFlightDialog

        title: qsTr("End Flight?")
        text: qsTr("This will set the landing time to the current UTC time. You can edit the flight entry afterwards to correct the details.")
        standardButtons: Dialog.No | Dialog.Yes

        onAccepted: {
            FlightLog.endFlight()
        }
    }

    // The standard shortcut for "New" (Ctrl+N, ⌘N on macOS). The button is
    // invisible, and the shortcut disabled, while another page covers this one.
    Shortcut {
        enabled: addFlightButton.visible
        sequences: [StandardKey.New]
        onActivated: addFlightButton.click()
    }

    // Edits a flight of the log, or a new flight
    FlightLogEntryEditor {
        id: flightEditor

        title: flightEditor.isNewFlight ? qsTr("Add Flight") : qsTr("Edit Flight")

        onPrepareVereinsflieger: {
            const edited = flightEditor.editedFlight
            if (GlobalSettings.vereinsfliegerDraftEnabled && page.isCompletedFlight(edited) && FlightLog.save(edited)) {
                flightEditor.accept()
                page.prepareVereinsflieger(edited)
            }
        }

        onApplied: {
            if (FlightLog.save(flightEditor.editedFlight)) {
                flightEditor.accept()
                Global.toast.doToast(flightEditor.isNewFlight ? qsTr("Flight added") : qsTr("Flight updated"))
            }
        }
    }

} // Page

