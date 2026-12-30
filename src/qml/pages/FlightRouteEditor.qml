/***************************************************************************
 *   Copyright (C) 2019-2026 by Stefan Kebekus                             *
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

import QtPositioning
import QtQml
import QtQml.Models
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Templates as T
import QtQuick.Dialogs
import QtQuick.Effects
import QtQuick.Layouts

import akaflieg_freiburg.enroute
import "../dialogs"
import "../items"
import "../items/WindForecastMath.js" as WindMath

Page {
    id: flightRoutePage
    property bool initialWindTab: false
    // When opened by the sole NBG planner, return instead of stacking a second plan.
    property bool planningAccessory: false

    title: qsTr("Route and Wind")

    property angle staticAngle
    property speed staticSpeed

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

            visible: (sv.currentIndex === 0)
            icon.source: "/icons/material/ic_more_vert.svg"
            onClicked: {
                PlatformAdaptor.vibrateBrief()
                headerMenuX.open()
            }

            Menu {}

            AutoSizingMenu {
                id: headerMenuX
                cascade: true

                topMargin: SafeInsets.top

                // The 'Save…' submenu applies to Android only. Submenu entries
                // cannot be hidden declaratively, so remove it on other platforms.
                Component.onCompleted: if (!Global.isAndroid) headerMenuX.removeMenu(saveMenu)

                MenuItem {
                    text: flightRoutePage.planningAccessory ? qsTr("Zurück zur Flugplanung") : qsTr("Flugplanung")
                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        if (flightRoutePage.planningAccessory) Global.stackView.pop()
                        else Global.stackView.push("FlightPlanningPage.qml")
                    }
                }

                MenuItem {
                    text: qsTr("View Library…")
                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        highlighted = false
                        Global.stackView.push("FlightRouteLibrary.qml")
                    }
                }

                MenuItem {
                    text: qsTr("Save to library…")
                    enabled: (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)
                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        highlighted = false
                        dlgLoader.active = false
                        dlgLoader.source = "../dialogs/FlightRouteSaveDialog.qml"
                        dlgLoader.active = true
                    }
                }

                MenuSeparator { }

                MenuItem {
                    id: menuImport

                    text: qsTr("Import…")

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
                            importFileDialog.open()
                        }
                    }
                    FileDialog {
                        id: importFileDialog

                        acceptLabel: qsTr("Import")
                        rejectLabel: qsTr("Cancel")

                        fileMode: FileDialog.OpenFile

                        // Setting a non-trivial name filter on Android means we cannot select any
                        // files at all.
                        nameFilters: Qt.platform.os === "android" ? undefined :
                                                                    [qsTr("FPL File (*.fpl)"),
                                                                     qsTr("GeoJSON File (*.geojson *.json)"),
                                                                     qsTr("GPX File (*.gpx)"),
                                                                     qsTr("PLN File (*.pln)")]

                        onAccepted: {
                            PlatformAdaptor.vibrateBrief()
                            importFileDialog.close()
                            FileExchange.processFileOpenRequest(importFileDialog.selectedFile)
                        }
                        onRejected: {
                            PlatformAdaptor.vibrateBrief()
                            importFileDialog.close()
                        }
                    }
                }

                AutoSizingMenu {
                    title: Global.isAndroidOrIos ? qsTr("Share…") : qsTr("Export…")
                    enabled: (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)

                    MenuItem {
                        text: qsTr("… to GeoJSON file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            var errorString = FileExchange.shareContent(Navigator.flightRoute.toGeoJSON(), "application/geo+json", "geojson", Navigator.flightRoute.suggestedFilename())
                            if (errorString === "abort") {
                                Global.toast.doToast(qsTr("Aborted"))
                                return
                            }
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                                return
                            }
                            if (Global.isAndroid)
                                Global.toast.doToast(qsTr("Flight route shared"))
                            else if (!Global.isIos)
                                Global.toast.doToast(qsTr("Flight route exported"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… to GPX file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            var errorString = FileExchange.shareContent(Navigator.flightRoute.toGpx(), "application/gpx+xml", "gpx", Navigator.flightRoute.suggestedFilename())
                            if (errorString === "abort") {
                                Global.toast.doToast(qsTr("Aborted"))
                                return
                            }
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                                return
                            }
                            if (Global.isAndroid)
                                Global.toast.doToast(qsTr("Flight route shared"))
                            else
                                Global.toast.doToast(qsTr("Flight route exported"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… to Garmin FPL file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            var errorString = FileExchange.shareContent(Navigator.flightRoute.toFpl(), "application/xml", "fpl", Navigator.flightRoute.suggestedFilename())
                            if (errorString === "abort") {
                                Global.toast.doToast(qsTr("Aborted"))
                                return
                            }
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                                return
                            }
                            if (Global.isAndroid)
                                Global.toast.doToast(qsTr("Flight route shared"))
                            else
                                Global.toast.doToast(qsTr("Flight route exported"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… to MSFS PLN file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            var errorString = FileExchange.shareContent(Navigator.flightRoute.toPln(), "application/xml", "pln", Navigator.flightRoute.suggestedFilename())
                            if (errorString === "abort") {
                                Global.toast.doToast(qsTr("Aborted"))
                                return
                            }
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                                return
                            }
                            if (Global.isAndroid)
                                Global.toast.doToast(qsTr("Flight route shared"))
                            else
                                Global.toast.doToast(qsTr("Flight route exported"))
                        }
                    }
                }

                AutoSizingMenu {
                    id: saveMenu
                    title: qsTr("Save…")
                    enabled: (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)

                    MenuItem {
                        text: qsTr("… to GeoJSON file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            FileExchange.saveContent(Navigator.flightRoute.toGeoJSON(), "application/geo+json", "geojson", Navigator.flightRoute.suggestedFilename())
                        }
                    }

                    MenuItem {
                        text: qsTr("… to GPX file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            FileExchange.saveContent(Navigator.flightRoute.toGpx(), "application/gpx+xml", "gpx", Navigator.flightRoute.suggestedFilename())
                        }
                    }

                    MenuItem {
                        text: qsTr("… to Garmin FPL file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            FileExchange.saveContent(Navigator.flightRoute.toFpl(), "application/xml", "fpl", Navigator.flightRoute.suggestedFilename())
                        }
                    }

                    MenuItem {
                        text: qsTr("… to MSFS PLN file")
                        onTriggered: {
                            headerMenuX.close()
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false
                            FileExchange.saveContent(Navigator.flightRoute.toPln(), "application/xml", "pln", Navigator.flightRoute.suggestedFilename())
                        }
                    }
                }

                AutoSizingMenu {
                    title: qsTr("Open in Other App…")
                    enabled: (Qt.platform.os !== "ios") && (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)

                    MenuItem {
                        text: qsTr("… in GeoJSON format")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false

                            var errorString = FileExchange.viewContent(Navigator.flightRoute.toGeoJSON(), "application/geo+json", "geojson", "FlightRoute")
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                            } else
                                Global.toast.doToast(qsTr("Flight route opened in other app"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… in GPX format")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false

                            var errorString = FileExchange.viewContent(Navigator.flightRoute.toGpx(), "application/gpx+xml", "gpx", "FlightRoute")
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                            } else
                                Global.toast.doToast(qsTr("Flight route opened in other app"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… in Garmin FPL format")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false

                            var errorString = FileExchange.viewContent(Navigator.flightRoute.toFpl(), "application/xml", "fpl", "FlightRoute")
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                            } else
                                Global.toast.doToast(qsTr("Flight route opened in other app"))
                        }
                    }

                    MenuItem {
                        text: qsTr("… in MSFS PLN format")

                        onTriggered: {
                            PlatformAdaptor.vibrateBrief()
                            highlighted = false

                            var errorString = FileExchange.viewContent(Navigator.flightRoute.toPln(), "application/xml", "pln", "FlightRoute")
                            if (errorString !== "") {
                                shareErrorDialogLabel.text = errorString
                                shareErrorDialog.open()
                            } else
                                Global.toast.doToast(qsTr("Flight route opened in other app"))
                        }
                    }

                }

                MenuItem {
                    text: qsTr("Copy as Flight Plan")
                    enabled: (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)

                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        highlighted = false

                        var flightPlanText = Navigator.flightRoute.toVfrFlightPlan()
                        if (flightPlanText !== "") {
                            const success = PlatformAdaptor.setClipboardText(flightPlanText)
                            if (success) {
                                Global.toast.doToast(qsTr("Flight plan copied to clipboard"))
                            } else {
                                Global.toast.doToast(qsTr("Failed to copy flight plan"))
                            }
                        } else {
                            Global.toast.doToast(qsTr("No flight route to copy"))
                        }
                    }
                }

                MenuSeparator { }

                MenuItem {
                    text: qsTr("Clear")
                    enabled: (Navigator.flightRoute.size > 0) && (sv.currentIndex === 0)

                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        highlighted = false
                        if (Librarian.contains(Navigator.flightRoute)) {
                            Navigator.flightRoute.clear()
                            Global.toast.doToast(qsTr("Flight route cleared"))
                        } else
                            clearDialog.open()
                    }
                }

                MenuItem {
                    text: qsTr("Reverse")
                    enabled: (Navigator.flightRoute.size > 1) && (sv.currentIndex === 0)

                    onTriggered: {
                        PlatformAdaptor.vibrateBrief()
                        highlighted = false
                        Navigator.flightRoute.reverse()
                        Global.toast.doToast(qsTr("Flight route reversed"))
                    }
                }

            }
        }
    }


    TabBar {
        id: bar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right

        currentIndex: sv.currentIndex
        TabButton { text: qsTr("Route"); onClicked: PlatformAdaptor.vibrateBrief() }
        TabButton { text: qsTr("Wind"); onClicked: PlatformAdaptor.vibrateBrief() }
    }

    SwipeView{
        id: sv
        Component.onCompleted: if(flightRoutePage.initialWindTab) currentIndex=1

        anchors.top: bar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right

        clip: true
        currentIndex: bar.currentIndex

        Item {
            id: flightRouteTab

            Label {
                anchors.fill: parent

                visible: Navigator.flightRoute.size === 0

                horizontalAlignment: Text.AlignHCenter
                verticalAlignment : Text.AlignVCenter
                textFormat: Text.RichText
                wrapMode: Text.Wrap

                leftPadding: font.pixelSize*2
                rightPadding: font.pixelSize*2

                text: qsTr("<h3>Empty Route</h3><p>Use the button <strong>Add Waypoint</strong> below or double click on any point in the moving map.</p>")
            }

            DecoratedListView {
                id: routeView

                anchors.fill: parent

                clip: true

                // Index of the waypoint currently picked up for dragging, or -1
                // while idle. Doubles as a guard that stops the list from flicking
                // while a drag is in progress.
                property int draggedIndex: -1
                interactive: draggedIndex === -1

                // Runs 'action' (a change to Navigator.flightRoute) and keeps the
                // row at the top of the viewport where it is. The flight route is
                // a plain list property, so every change replaces the whole model
                // and the ListView rebuilds all delegates, anchoring row 0 at the
                // position of the previously first cached row. Without this the
                // view jumps to the top of the route after a drop, a move, a
                // removal or a rename.
                function keepingScrollPosition(action) {
                    let top = indexAt(0, contentY)
                    let topItem = (top >= 0) ? itemAtIndex(top) : null
                    let offset = topItem ? (contentY - topItem.y) : 0
                    action()
                    if (!topItem || (count === 0)) {
                        return
                    }
                    forceLayout()
                    positionViewAtIndex(Math.min(top, count-1), ListView.Beginning)
                    contentY += offset
                    returnToBounds()
                }

                displaced: Transition {
                    NumberAnimation { properties: "y"; duration: 150; easing.type: Easing.OutQuad }
                }

                model: DelegateModel {
                    id: routeDelegateModel

                    model: Navigator.flightRoute.waypoints

                    delegate: Item {
                        id: dragItem

                        required property int index
                        required property waypoint modelData

                        width: routeView.width
                        height: content.height

                        // Should the ListView release this delegate while its row is
                        // being dragged (the slot left the cache window), the
                        // DragHandler dies with it and never reports the release:
                        // unlock the list instead of leaving it non-interactive.
                        Component.onDestruction: {
                            if (dragHandler.active) {
                                routeView.draggedIndex = -1
                            }
                        }

                        // While a row is being dragged, slide it into whatever slot its
                        // centre currently overlaps, so the other rows open a gap. Driven
                        // by geometry (indexAt) rather than a DropArea: in this delegate the
                        // DropArea does not reliably receive the drag-move events.
                        function updateDrag() {
                            if (!dragHandler.active) {
                                return
                            }
                            let c = content.mapToItem(routeView.contentItem, content.width/2, content.height/2)
                            let idx = routeView.indexAt(c.x, c.y)
                            if (idx < 0) {
                                // Over no row: above the first row, below the last row, or
                                // in a gap that a displaced row is still animating out of.
                                // The content does not start at y = 0 (originY moves as the
                                // ListView re-estimates), so compare with the real rows and
                                // keep the current slot in the transient case.
                                let first = routeView.itemAtIndex(0)
                                let last = routeView.itemAtIndex(routeView.count-1)
                                if (first && (c.y < first.y)) {
                                    idx = 0
                                } else if (last && (c.y > last.y + last.height)) {
                                    idx = routeView.count-1
                                } else {
                                    return
                                }
                            }
                            let cur = dragItem.DelegateModel.itemsIndex
                            if (idx !== cur) {
                                routeDelegateModel.items.move(cur, idx)
                            }
                        }

                        // While dragging near the top or bottom edge of the viewport,
                        // scroll the list so a waypoint can be moved across a route that is
                        // longer than the screen. Speed ramps up towards the very edge.
                        function autoScrollStep() {
                            if (!dragHandler.active) {
                                return
                            }
                            let margin = routeView.height*0.15
                            let center = content.y + content.height/2
                            // Scrollable range of contentY. The content does not start at
                            // y = 0: originY moves as the ListView re-estimates its origin,
                            // and contentHeight is an estimate that can run past the real
                            // last row. Prefer the bounds of the real first and last rows.
                            let minY = routeView.originY
                            let maxY = routeView.originY + routeView.contentHeight - routeView.height
                            let first = routeView.itemAtIndex(0)
                            if (first) {
                                minY = first.y
                            }
                            let last = routeView.itemAtIndex(routeView.count-1)
                            if (last) {
                                maxY = Math.min(maxY, last.y + last.height - routeView.height)
                            }
                            maxY = Math.max(minY, maxY)
                            let step = 0
                            if ((center < margin) && (routeView.contentY > minY)) {
                                let pUp = Math.max(0, Math.min(1, (margin-center)/margin))
                                step = -(3 + 12*pUp)
                            } else if ((center > routeView.height-margin) && (routeView.contentY < maxY)) {
                                let pDown = Math.max(0, Math.min(1, (center-(routeView.height-margin))/margin))
                                step = 3 + 12*pDown
                            }
                            if (step !== 0) {
                                routeView.contentY = Math.max(minY, Math.min(maxY, routeView.contentY + step))
                                dragItem.updateDrag()
                            }
                        }

                        Rectangle {
                            id: content

                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.verticalCenter: parent.verticalCenter
                            width: dragItem.width
                            height: itemColumn.implicitHeight
                            color: Global.pageBackgroundColor

                            onYChanged: dragItem.updateDrag()

                            // Drives edge auto-scrolling for the whole duration of a drag.
                            Timer {
                                running: dragHandler.active
                                repeat: true
                                interval: 16
                                onTriggered: dragItem.autoScrollStep()
                            }

                            // While dragging, lift the row above the others with a drop
                            // shadow and a slight shrink, so the sliding rows stay visible
                            // at the left and right edges. Both are only active mid-drag.
                            Behavior on scale { NumberAnimation { duration: 100 } }
                            layer.enabled: dragHandler.active
                            layer.effect: MultiEffect {
                                shadowEnabled: true
                                shadowColor: "#000000"
                                shadowOpacity: 0.35
                                shadowBlur: 0.7
                                shadowVerticalOffset: 4
                                blurMax: 24
                            }

                            // While dragging, detach the row from its slot and lift it
                            // above the other delegates so it can float under the finger.
                            states: State {
                                when: dragHandler.active
                                ParentChange { target: content; parent: routeView }
                                AnchorChanges {
                                    target: content
                                    anchors.horizontalCenter: undefined
                                    anchors.verticalCenter: undefined
                                }
                                PropertyChanges { content.scale: 0.95 }
                            }

                            Column {
                                id: itemColumn

                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                spacing: 0

                                RowLayout {
                                    width: itemColumn.width

                                    WaypointDelegate {
                                        Layout.fillWidth: true
                                        waypoint: dragItem.modelData
                                    }

                                    ToolButton {
                                        id: editButton

                                        visible: dragItem.modelData.icon.indexOf("WP") !== -1
                                        icon.source: "/icons/material/ic_mode_edit.svg"
                                        onClicked: {
                                            PlatformAdaptor.vibrateBrief()
                                            wpEditor.waypoint = dragItem.modelData
                                            wpEditor.index = dragItem.index
                                            wpEditor.open()
                                        }
                                    }

                                    // A drag handle. This must NOT be a Button: an
                                    // AbstractButton grabs the pointer and the DragHandler
                                    // inside it would never activate. A plain Item works.
                                    Item {
                                        id: dragHandle

                                        implicitWidth: editButton.implicitWidth
                                        implicitHeight: editButton.implicitHeight
                                        Layout.alignment: Qt.AlignVCenter

                                        Icon {
                                            anchors.centerIn: parent
                                            width: 24
                                            height: 24
                                            source: "/icons/material/ic_drag_handle.svg"
                                        }

                                        DragHandler {
                                            id: dragHandler

                                            target: content
                                            xAxis.enabled: false
                                            yAxis.enabled: true

                                            onActiveChanged: {
                                                if (active) {
                                                    routeView.draggedIndex = dragItem.DelegateModel.itemsIndex
                                                } else {
                                                    let from = routeView.draggedIndex
                                                    let to = dragItem.DelegateModel.itemsIndex
                                                    routeView.draggedIndex = -1
                                                    if ((from >= 0) && (from !== to)) {
                                                        PlatformAdaptor.vibrateBrief()
                                                        routeView.keepingScrollPosition(() => Navigator.flightRoute.move(from, to))
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    MenuToolButton {
                                        id: wpMenuTB

                                        menu: AutoSizingMenu {
                                            id: wpMenu

                                            // The library changes while this delegate exists. The
                                            // state only matters while the menu is open, so evaluate
                                            // it on opening rather than tracking every change.
                                            onAboutToShow: addToLibraryAction.enabled = (dragItem.modelData.category === "WP") && !WaypointLibrary.hasNearbyEntry(dragItem.modelData)

                                            Action {
                                                text: qsTr("Move Up")

                                                enabled: dragItem.index > 0
                                                onTriggered: {
                                                    PlatformAdaptor.vibrateBrief()
                                                    wpMenu.close() // Necessary on some devices, or else menu will stay open

                                                    routeView.keepingScrollPosition(() => Navigator.flightRoute.moveUp(dragItem.index))
                                                }
                                            }

                                            Action {
                                                text: qsTr("Move Down")

                                                enabled: dragItem.index < Navigator.flightRoute.size-1
                                                onTriggered: {
                                                    PlatformAdaptor.vibrateBrief()
                                                    wpMenu.close() // Necessary on some devices, or else menu will stay open

                                                    routeView.keepingScrollPosition(() => Navigator.flightRoute.moveDown(dragItem.index))
                                                }
                                            }

                                            Action {
                                                text: qsTr("Remove")

                                                onTriggered: {
                                                    PlatformAdaptor.vibrateBrief()
                                                    wpMenu.close() // Necessary on some devices, or else menu will stay open

                                                    routeView.keepingScrollPosition(() => Navigator.flightRoute.removeWaypoint(dragItem.index))
                                                }
                                            }

                                            Rectangle {
                                                height: 1
                                                Layout.fillWidth: true
                                                color: Global.dividerColor
                                            }

                                            Action {
                                                id: addToLibraryAction

                                                text: qsTr("Add to waypoint library")

                                                onTriggered: {
                                                    PlatformAdaptor.vibrateBrief()
                                                    wpMenu.close() // Necessary on some devices, or else menu will stay open

                                                    WaypointLibrary.add(dragItem.modelData)
                                                    Global.toast.doToast(qsTr("Added %1 to waypoint library.").arg(dragItem.modelData.extendedName))
                                                }
                                            }

                                        }
                                    }
                                }

                                ItemDelegate {
                                    width: itemColumn.width

                                    visible: dragItem.index < Navigator.flightRoute.size-1
                                    icon.source: "/icons/vertLine.svg"
                                    enabled: false
                                    text: {
                                        // dragItem.index is transiently -1 while a delegate is
                                        // being torn down, so guard against a missing leg.
                                        let leg = Navigator.flightRoute.legs[dragItem.index]
                                        if (leg === undefined)
                                            return ""
                                        const p=Navigator.activeFlightPlanLegs[dragItem.index]
                                         if(p)return qsTr("%1 NM · %2 ft MSL · Wind %3°/%4 kt · %5 min").arg(p.nm.toFixed(1)).arg(p.altitudeFt).arg(Math.round(p.windFrom)%360).arg(Math.round(p.windKt)).arg(p.minutes.toFixed(1))
                                         return leg.description(Navigator.wind, Navigator.aircraft)
                                    }
                                }
                            }
                        }

                    }
                }
            }

        }

        DecoratedScrollView {
            id: windTab

            property real now: Date.now()/1000
            onVisibleChanged: now = Date.now()/1000
            readonly property var forecast: WindMath.decode(ForecastWindProvider.planningSnapshot)
            readonly property string routeKey: WindMath.routeKey(Navigator.flightRoute.geoPath)
            readonly property var legAltitudes: JSON.parse(ForecastWindProvider.planningLegAltitudesJson)
            readonly property bool automatic: ForecastWindProvider.planningWindMode!=="manual"
            readonly property var forecastPlan: WindMath.planRoute(forecast,Navigator.flightRoute.geoPath,
                ForecastWindProvider.planningDepartureEpoch,ForecastWindProvider.planningAltitudeFeet,legAltitudes,
                Navigator.aircraft.cruiseSpeed.toKN(),Navigator.aircraft.fuelConsumption.toLPH(),forecast?forecast.downloaded:0)
            property string errorNotice: ""
            function setDeparture() {
                ForecastWindProvider.planningDepartureEpoch=WindMath.localDeparture(departureDate.text,departureTime.text)
            }
            function refreshDepartureFields(){
                const epoch=ForecastWindProvider.planningDepartureEpoch
                if(Number.isFinite(epoch)&&epoch>0){const d=new Date(epoch*1000);departureDate.text=Qt.formatDate(d,"dd.MM.yyyy");departureTime.text=Qt.formatTime(d,"HH:mm")}
            }
            Connections { target:ForecastWindProvider; function onPlanningSessionChanged(){windTab.refreshDepartureFields()} }
            function useNow() {
                let d=new Date(Math.ceil(Date.now()/300000)*300000)
                departureDate.text=Qt.formatDate(d,"dd.MM.yyyy")
                departureTime.text=Qt.formatTime(d,"HH:mm")
                setDeparture()
            }
            function selectAutomatic() {
                ForecastWindProvider.bindPlanningRoute(routeKey)
                ForecastWindProvider.planningWindMode="forecast"
                applyForecast()
            }
            function applyForecast() {
                if(Navigator.activeFlightPlanLegs.length>0)return
                if(ForecastWindProvider.planningWindMode!=="forecast"||ForecastWindProvider.planningRouteKey!==routeKey||!forecastPlan.ok||!WindMath.usable(forecast,Date.now()/1000,3))return
                // The original navigation display uses one representative wind.
                // The full planner uses the time-dependent per-leg data directly.
                let n=0,e=0,total=0
                for(let row of forecastPlan.rows){
                    const a=row.wind.direction*Math.PI/180
                    n+=Math.cos(a)*row.wind.speed*row.distanceNM;e+=Math.sin(a)*row.wind.speed*row.distanceNM;total+=row.distanceNM
                }
                if(total<=0)return
                let speed=Math.hypot(n,e)/total
                if(speed>Navigator.wind.maxWindSpeed.toKN())return
                let newWind=Navigator.wind
                newWind.directionFrom=flightRoutePage.staticAngle.fromDEG((Math.atan2(e,n)*180/Math.PI+360)%360)
                newWind.speed=flightRoutePage.staticSpeed.fromKN(speed)
                Navigator.wind=newWind
            }
            onForecastPlanChanged: applyForecast()
            onForecastChanged: now=Date.now()/1000
            function bindCurrentRoute(){ForecastWindProvider.bindPlanningRoute(routeKey)}
            onRouteKeyChanged: Qt.callLater(bindCurrentRoute)
            Component.onCompleted: Qt.callLater(bindCurrentRoute)
            Timer { interval:30000; running:windTab.visible; repeat:true; onTriggered:windTab.now=Date.now()/1000 }

            contentWidth: width
            clip: true

            GridLayout {
                anchors.left: parent.left
                anchors.leftMargin: flightRoutePage.font.pixelSize
                anchors.right: parent.right
                anchors.rightMargin: flightRoutePage.font.pixelSize

                columns: 3

                Label { Layout.columnSpan:3; Layout.fillWidth:true; font.bold:true; text:qsTr("Winddaten") }
                Label { Layout.columnSpan:3; Layout.fillWidth:true; wrapMode:Text.Wrap; visible:Navigator.activeFlightPlanLegs.length>0; text:qsTr("Übernommene Flugplanung · experimentelle Schätzung. Änderungen im Entwurf mit „Flug starten“ übernehmen. Wetterdaten vor dem Flug prüfen.") }
                Repeater {
                    model:Navigator.activeFlightPlanLegs
                    delegate:Label {
                        required property var modelData
                        required property int index
                        Layout.columnSpan:3; Layout.fillWidth:true; wrapMode:Text.Wrap
                        text:qsTr("Abschnitt %1 · %2 ft MSL · Wind %3°/%4 kt · GS %5 kt · %6 min").arg(index+1).arg(modelData.altitudeFt).arg(Math.round(modelData.windFrom)%360).arg(Math.round(modelData.windKt)).arg(modelData.gs.toFixed(1)).arg(modelData.minutes.toFixed(1))
                    }
                }
                Button { Layout.columnSpan:3; Layout.fillWidth:true; visible:Navigator.activeFlightPlanLegs.length>0; text:qsTr("Quick Start – Flugplanung deaktivieren"); onClicked:Navigator.clearActiveFlightPlan() }
                ComboBox {
                    Layout.columnSpan:3; Layout.fillWidth:true
                    model:[qsTr("Automatische Windvorhersage"),qsTr("Wind manuell eingeben")]
                    enabled:Navigator.activeFlightPlanLegs.length===0
                    currentIndex:windTab.automatic?0:1
                    onActivated:index=>{
                        if(index===0)windTab.selectAutomatic()
                        else {ForecastWindProvider.bindPlanningRoute(windTab.routeKey);ForecastWindProvider.planningWindMode="manual"}
                    }
                }
                ColumnLayout {
                    Layout.columnSpan:3; Layout.fillWidth:true
                    visible:windTab.automatic&&Navigator.activeFlightPlanLegs.length===0
                    Label { text:qsTr("Geplanter Abflug (Ortszeit)"); Layout.fillWidth:true; wrapMode:Text.Wrap }
                    RowLayout {
                        Layout.fillWidth:true
                        Button { id:departureDate; Layout.fillWidth:true; text:qsTr("Datum wählen"); onClicked:departureCalendar.open() }
                        Button { id:departureTime; Layout.preferredWidth:110; text:qsTr("Uhrzeit"); onClicked:departureClock.open() }
                    }
                    Dialog {
                        id:departureCalendar
                        parent:Overlay.overlay; anchors.centerIn:parent
                        title:qsTr("Abflugdatum"); modal:true; standardButtons:Dialog.Cancel
                        width:Math.min(flightRoutePage.width-24,390)
                        property int year:new Date().getFullYear()
                        property int month:0
                        function changeMonth(delta){const d=new Date(year,month+delta,1);year=d.getFullYear();month=d.getMonth()}
                        onOpened:{
                            const d=Number.isFinite(ForecastWindProvider.planningDepartureEpoch)&&ForecastWindProvider.planningDepartureEpoch>0?new Date(ForecastWindProvider.planningDepartureEpoch*1000):new Date()
                            year=d.getFullYear();month=d.getMonth()
                        }
                        ColumnLayout {
                            anchors.fill:parent
                            RowLayout {
                                Layout.fillWidth:true
                                ToolButton { text:"‹"; onClicked:departureCalendar.changeMonth(-1) }
                                Label { Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter; font.bold:true; text:Qt.formatDate(new Date(departureCalendar.year,departureCalendar.month,1),"MMMM yyyy") }
                                ToolButton { text:"›"; onClicked:departureCalendar.changeMonth(1) }
                            }
                            GridLayout {
                                columns:7; Layout.fillWidth:true; columnSpacing:1; rowSpacing:1
                                Repeater { model:[qsTr("Mo"),qsTr("Di"),qsTr("Mi"),qsTr("Do"),qsTr("Fr"),qsTr("Sa"),qsTr("So")]
                                    delegate:Label { required property string modelData; Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter; text:modelData }
                                }
                                Repeater {
                                    model:42
                                    delegate:Button {
                                        required property int index
                                        readonly property int firstDay:(new Date(departureCalendar.year,departureCalendar.month,1).getDay()+6)%7
                                        readonly property int day:index-firstDay+1
                                        readonly property int numberOfDays:new Date(departureCalendar.year,departureCalendar.month+1,0).getDate()
                                        Layout.fillWidth:true; Layout.minimumWidth:0; Layout.preferredWidth:32; leftPadding:0;rightPadding:0
                                        flat:true; enabled:day>=1&&day<=numberOfDays
                                        text:enabled?String(day):""
                                        onClicked:{departureDate.text=Qt.formatDate(new Date(departureCalendar.year,departureCalendar.month,day),"dd.MM.yyyy");windTab.setDeparture();departureCalendar.close()}
                                    }
                                }
                            }
                        }
                    }
                    Dialog {
                        id:departureClock
                        title:qsTr("Abflugzeit (Ortszeit)"); parent:Overlay.overlay; anchors.centerIn:parent;modal:true
                        standardButtons:Dialog.Ok|Dialog.Cancel
                        width:Math.min(flightRoutePage.width-24,360)
                        onOpened: {
                            const d=Number.isFinite(ForecastWindProvider.planningDepartureEpoch)&&ForecastWindProvider.planningDepartureEpoch>0?new Date(ForecastWindProvider.planningDepartureEpoch*1000):new Date()
                            depHour.value=d.getHours();depMinute.value=d.getMinutes()
                        }
                        onAccepted:{departureTime.text=("0"+depHour.value).slice(-2)+":"+("0"+depMinute.value).slice(-2);windTab.setDeparture()}
                        ColumnLayout {
                            anchors.fill:parent
                            Label { text:qsTr("Stunden") }
                            SpinBox { id:depHour; from:0;to:23;editable:true; Layout.fillWidth:true }
                            Label { text:qsTr("Minuten") }
                            SpinBox { id:depMinute; from:0;to:59;editable:true; Layout.fillWidth:true }
                        }
                    }
                    Component.onCompleted:{
                        if(Number.isFinite(ForecastWindProvider.planningDepartureEpoch)&&ForecastWindProvider.planningDepartureEpoch>0){
                            let d=new Date(ForecastWindProvider.planningDepartureEpoch*1000)
                            departureDate.text=Qt.formatDate(d,"dd.MM.yyyy");departureTime.text=Qt.formatTime(d,"HH:mm")
                        }else windTab.useNow()
                    }
                    Button { Layout.fillWidth:true; text:qsTr("Abflug jetzt"); onClicked:windTab.useNow() }
                    Label { Layout.fillWidth:true; text:Number.isFinite(ForecastWindProvider.planningDepartureEpoch)&&ForecastWindProvider.planningDepartureEpoch>0?new Date(ForecastWindProvider.planningDepartureEpoch*1000).toISOString().slice(0,16).replace("T"," ")+" UTC":qsTr("Abflugzeit ungültig"); wrapMode:Text.Wrap }
                    Label { text:qsTr("Reiseflughöhe (ft MSL)") }
                    SpinBox { Layout.fillWidth:true; from:500; to:15000; stepSize:100; editable:true; value:ForecastWindProvider.planningAltitudeFeet; onValueModified:ForecastWindProvider.setPlanningCommonAltitude(windTab.routeKey,value) }
                    Button {
                        Layout.fillWidth:true
                        enabled:!ForecastWindProvider.busy
                        text:ForecastWindProvider.busy?qsTr("Winddaten werden geladen…"):qsTr("Winddaten für Route abrufen")
                        onClicked:{
                            windTab.setDeparture()
                            const area=WindMath.requestArea(Navigator.flightRoute.geoPath)
                            if(!area){windTab.errorNotice=qsTr("Route zu groß oder ungültig. Wind manuell eingeben.");return}
                            windTab.errorNotice=""
                            windTab.selectAutomatic()
                            ForecastWindProvider.requestPlanning(area.lat,area.lon,area.spacing,"icon_eu")
                        }
                    }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("DWD ICON-EU / Open-Meteo: Abruf sendet ein gerundetes Routengebiet an den Anbieter. Keine Flugzeug- oder Anmeldedaten.") }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:windTab.errorNotice||WindMath.germanProviderStatus(ForecastWindProvider.status) }
                    Button {
                        Layout.fillWidth:true
                        visible:ForecastWindProvider.snapshot.length>0&&ForecastWindProvider.snapshot!==ForecastWindProvider.planningSnapshot
                        enabled:!ForecastWindProvider.busy
                        text:qsTr("Vorhandene Karten-Winddaten übernehmen")
                        onClicked:{windTab.selectAutomatic();ForecastWindProvider.useCachedPlanningForecast()}
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap
                        visible:!!windTab.forecast
                        text:windTab.forecast?qsTr("Planungsdaten vom %1 UTC").arg(new Date(windTab.forecast.downloaded*1000).toISOString().slice(0,16).replace("T"," ")):""
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true
                        text:WindMath.planningWarnings(windTab.forecast,ForecastWindProvider.planningDepartureEpoch,windTab.now).map(WindMath.planningWarningText).join("\n")
                        visible:text.length>0
                    }
                    Rectangle { visible:Navigator.flightRoute.geoPath.length>2; Layout.fillWidth:true; implicitHeight:1; color:flightRoutePage.palette.mid }
                    Label { visible:Navigator.flightRoute.geoPath.length>2; Layout.fillWidth:true; font.bold:true; text:qsTr("Abschnittshöhen") }
                    Repeater {
                        model:Navigator.flightRoute.geoPath.length>2?Navigator.flightRoute.geoPath.length-1:0
                        delegate:RowLayout {
                            required property int index
                            Layout.fillWidth:true
                            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:Navigator.flightRoute.waypoints[index].shortName+" – "+Navigator.flightRoute.waypoints[index+1].shortName }
                            SpinBox {
                                from:500;to:15000;stepSize:100;editable:true
                                value:typeof windTab.legAltitudes[index]==="number"?windTab.legAltitudes[index]:ForecastWindProvider.planningAltitudeFeet
                                onValueModified:{ForecastWindProvider.setPlanningLegAltitude(windTab.routeKey,index,value);windTab.selectAutomatic()}
                            }
                        }
                    }
                    Button { visible:Navigator.flightRoute.geoPath.length>2; Layout.fillWidth:true; text:qsTr("Gleiche Höhe für alle Abschnitte"); onClicked:ForecastWindProvider.setPlanningHeights(windTab.routeKey,ForecastWindProvider.planningAltitudeFeet,"{}") }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true
                        text:windTab.forecastPlan.ok?qsTr("Reiseflug %1 min · %2 l").arg(windTab.forecastPlan.minutes.toLocaleString(Qt.locale(),"f",1)).arg(windTab.forecastPlan.fuelL===null?"—":windTab.forecastPlan.fuelL.toLocaleString(Qt.locale(),"f",1)):WindMath.errorText(windTab.forecastPlan.reason)
                    }
                    Repeater {
                        model:windTab.forecastPlan.ok?windTab.forecastPlan.rows:[]
                        delegate:Label {
                            required property var modelData
                            Layout.fillWidth:true;wrapMode:Text.Wrap
                            text:qsTr("Abschnitt %1 · %2 ft · Wind %3°/%4 kt · GS %5 kt · %6 min").arg(modelData.leg).arg(modelData.altitude).arg(Math.round(modelData.wind.direction)%360).arg(modelData.wind.speed.toLocaleString(Qt.locale(),"f",1)).arg(modelData.gs.toLocaleString(Qt.locale(),"f",1)).arg(modelData.minutes.toLocaleString(Qt.locale(),"f",1))
                        }
                    }
                }
                Label {
                    Layout.columnSpan: 3
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    visible:Navigator.activeFlightPlanLegs.length===0
                    text: qsTr("Reiseflug-Schätzung ohne Steigen, Sinken und Reserven. Kartenübersicht verwendet den mittleren Routenwind; Flugplanung verwendet Abschnittswinde. Wetterbriefing separat prüfen.")
                }

                GridLayout {
                    Layout.columnSpan:3; Layout.fillWidth:true
                    columns:3; visible:!windTab.automatic&&Navigator.activeFlightPlanLegs.length===0
                Label {
                    id: colorGlean

                    Layout.alignment: Qt.AlignBaseline
                    text: qsTr("Direction from")
                }
                TextInputField {
                    id: windDirection
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBaseline
                    Layout.minimumWidth: font.pixelSize*5
                    validator: IntValidator {
                        bottom: 0
                        top: 360
                    }
                    inputMethodHints: Global.digitsInputHint
                    property angle myAngle; // Dummy. I do not know how to create an angle otherwise
                    onEditingFinished: {                        
                        Navigator.wind.directionFrom = text === "" ? myAngle.fromDEG(NaN) : myAngle.fromDEG(text)
                        windSpeed.focus = true
                    }
                    // Qt emits editingFinished only for acceptable input, which
                    // an empty field never is. Delete the direction as soon as
                    // the field is cleared, by the clear button or the keyboard.
                    onTextChanged: {
                        if (text === "" && Navigator.wind.directionFrom.isFinite())
                            Navigator.wind.directionFrom = myAngle.fromDEG(NaN)
                    }
                    color: (acceptableInput ? colorGlean.color : "red")
                    KeyNavigation.tab: windSpeed
                    text: {
                        if (!Navigator.wind.directionFrom.isFinite()) {
                            return ""
                        }
                        return Math.round( Navigator.wind.directionFrom.toDEG() )
                    }
                }
                Label {
                    text: "°"
                    Layout.alignment: Qt.AlignBaseline
                }

                Label {
                    text: qsTr("Speed")
                    Layout.alignment: Qt.AlignBaseline
                }
                TextInputField {
                    id: windSpeed
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignBaseline
                    Layout.minimumWidth: font.pixelSize*5
                    validator: DoubleValidator {
                        bottom: {
                            switch(Navigator.aircraft.horizontalDistanceUnit) {
                            case Aircraft.NauticalMile:
                                return Navigator.wind.minWindSpeed.toKN()
                            case Aircraft.Kilometer:
                                return Navigator.wind.minWindSpeed.toKMH()
                            case Aircraft.StatuteMile :
                                return Navigator.wind.minWindSpeed.toMPH()
                            }
                            return NaN
                        }
                        top: {
                            switch(Navigator.aircraft.horizontalDistanceUnit) {
                            case Aircraft.NauticalMile:
                                return Navigator.wind.maxWindSpeed.toKN()
                            case Aircraft.Kilometer:
                                return Navigator.wind.maxWindSpeed.toKMH()
                            case Aircraft.StatuteMile :
                                return Navigator.wind.maxWindSpeed.toMPH()
                            }
                            return NaN
                        }
                        notation: DoubleValidator.StandardNotation
                    }
                    inputMethodHints: Global.digitsInputHint
                    onEditingFinished: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            Navigator.wind.speed = flightRoutePage.staticSpeed.fromKN(text)
                            break;
                        case Aircraft.Kilometer:
                            Navigator.wind.speed = flightRoutePage.staticSpeed.fromKMH(text)
                            break;
                        case Aircraft.StatuteMile :
                            Navigator.wind.speed = flightRoutePage.staticSpeed.fromMPH(text)
                            break;
                        }
                        focus = false
                    }
                    // See windDirection: delete the speed as soon as the field
                    // is cleared.
                    onTextChanged: {
                        if (text === "" && Navigator.wind.speed.isFinite())
                            Navigator.wind.speed = flightRoutePage.staticSpeed.fromKN(NaN)
                    }
                    color: (acceptableInput ? colorGlean.color : "red")
                    text: {
                        if (!Navigator.wind.speed.isFinite()) {
                            return ""
                        }
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return Math.round( Navigator.wind.speed.toKN() )
                        case Aircraft.Kilometer:
                            return Math.round( Navigator.wind.speed.toKMH() )
                        case Aircraft.StatuteMile :
                            return Math.round( Navigator.wind.speed.toMPH() )
                        }
                        return NaN
                    }
                }
                Label {
                    text: {
                        switch(Navigator.aircraft.horizontalDistanceUnit) {
                        case Aircraft.NauticalMile:
                            return "kn"
                        case Aircraft.Kilometer:
                            return "km/h"
                        case Aircraft.StatuteMile:
                            return "mph"
                        }
                        return ""

                    }
                    Layout.alignment: Qt.AlignBaseline
                }

                }

            }

        }

    }

    // Lets the DemoRunner switch to the "Wind" tab when generating screenshots.
    Connections {
        target: DemoRunner

        function onRequestShowWindTab() {
            sv.currentIndex = 1
        }
    }


    footer: Footer {
        ColumnLayout {
            width: parent.width

            Label {
                Layout.fillWidth: true
                text: qsTr("One waypoint: direct route from ownship position")

                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
                visible: (Navigator.flightRoute.size === 1)&&(sv.currentIndex === 0)
            }

            Label {
                id: summary

                Layout.fillWidth: true
                text: sv.currentIndex===1&&windTab.automatic&&Navigator.activeFlightPlanLegs.length===0 ?
                    (windTab.forecastPlan.ok?qsTr("Insgesamt: %1 nm · Reise %2 min · %3 l").arg(windTab.forecastPlan.rows.reduce((sum,row)=>sum+row.distanceNM,0).toLocaleString(Qt.locale(),"f",1)).arg(windTab.forecastPlan.minutes.toLocaleString(Qt.locale(),"f",1)).arg(windTab.forecastPlan.fuelL===null?"—":windTab.forecastPlan.fuelL.toLocaleString(Qt.locale(),"f",1)):qsTr("Reiseflug-Schätzung nicht verfügbar")) : Navigator.flightRoute.summary
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
                visible: text !== ""
            }

            Button {
                id: addWPButton

                visible: (sv.currentIndex === 0)
                flat: true

                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Add Waypoint")
                icon.source: "/icons/material/ic_add_circle.svg"

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    flightRouteAddWPDialog.open()
                }
            }
        }
    }


    CenteringDialog {
        id: flightRouteAddWPDialog

        title: qsTr("Add Waypoint to Route")
        modal: true

        standardButtons: DialogButtonBox.Cancel

        // Focus the filter field on open so the user can type immediately.
        defaultFocusItem: textInput

        Component {
            id: waypointDelegate

            WordWrappingItemDelegate {
                id: wpRow

                required property waypoint waypoint

                text: wpRow.waypoint.twoLineTitle
                icon.source: wpRow.waypoint.icon

                width: wpList.width

                onClicked: {
                    PlatformAdaptor.vibrateBrief()
                    Navigator.flightRoute.append(wpRow.waypoint)
                    flightRouteAddWPDialog.close()
                }
            }

        }

        ColumnLayout {
            anchors.fill: parent

            Label {
                Layout.fillWidth: true

                text: qsTr("Choose a waypoint from the list below or <a href='xx'>enter coordinates manually</a>.")
                wrapMode: Text.Wrap
                textFormat: Text.StyledText
                visible: textInput.displayText === ""
                onLinkActivated: {
                    PlatformAdaptor.vibrateBrief()
                    flightRouteAddWPDialog.close()
                    addbyCoordinates.open()
                }
            }

            Item {
                Layout.preferredHeight: textInput.font.pixelSize
                visible: textInput.displayText === ""
            }

            FilterField {
                id: textInput

                Layout.fillWidth: true

                focus: true

                inputMethodHints: Qt.ImhNoPredictiveText

                // Return adds the top hit: activateFirstItem() clicks the first
                // delegate, which appends the waypoint and closes the dialog.
                listView: wpList
            }

            DecoratedListView {
                id: wpList

                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight

                clip: true

                model: NameFilterProxyModel {
                    sourceModel: WaypointSearchModel {}
                    filterRoleName: "searchKey"
                    filterRoleIsSimplified: true
                    filter: textInput.filter
                }
                delegate: waypointDelegate

                Label {
                    anchors.fill: wpList
                    anchors.topMargin: font.pixelSize*2

                    visible: (wpList.count === 0)
                    horizontalAlignment: Text.AlignHCenter
                    textFormat: Text.StyledText
                    wrapMode: Text.Wrap
                    text: (textInput.filter === "")
                          ? qsTr("<h3>Sorry!</h3><p>No waypoints available. Please make sure that an aviation map is installed.</p>")
                          : qsTr("<h3>Sorry!</h3><p>No waypoints match your filter criteria.</p>")
                    onLinkActivated: (link) => {
                        PlatformAdaptor.vibrateBrief()
                        Global.openExternally(link)
                    }
                }

            }

        }

        onOpened: textInput.clear()

        Connections {
            target: DemoRunner

            function onRequestOpenFlightRouteAddWPDialog() {
                flightRouteAddWPDialog.open()
            }
        }

    }

    WaypointEditor {
        id: addbyCoordinates

        title: qsTr("Add Waypoint to Route")
        modal: true

        onAccepted: {
            let newWP = waypoint.copy()
            newWP.name = newName
            newWP.notes = newNotes
            newWP.coordinate = QtPositioning.coordinate(newLatitude, newLongitude, newAltitudeMeter)
            Navigator.flightRoute.append(newWP)
            addbyCoordinates.close()
        }

    }

    LongTextDialog {
        id: clearDialog

        title: qsTr("Clear Route?")
        standardButtons: Dialog.No | Dialog.Yes

        text: qsTr("Once erased, the current flight route cannot be restored.")

        onAccepted: {
            Navigator.flightRoute.clear()
            Global.toast.doToast(qsTr("Flight route cleared"))
        }

        onRejected: {
            clearDialog.close()
        }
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

    CenteringDialog {
        id: shareErrorDialog

        title: qsTr("Error Exporting Data…")
        standardButtons: Dialog.Ok
        modal: true

        Label {
            id: shareErrorDialogLabel
            width: shareErrorDialog.availableWidth
            wrapMode: Text.Wrap
            textFormat: Text.StyledText
        }
    }

    // The standard shortcut for "New" (Ctrl+N, ⌘N on macOS). The button is
    // invisible, and the shortcut disabled, while another page covers this one.
    Shortcut {
        enabled: addWPButton.visible
        sequences: [StandardKey.New]
        onActivated: addWPButton.click()
    }

    WaypointEditor {
        id: wpEditor

        property int index: -1 // Index of waypoint in flight route

        onAccepted: {
            var newWP = waypoint.copy()
            newWP.name = newName
            newWP.notes = newNotes
            newWP.coordinate = QtPositioning.coordinate(newLatitude, newLongitude, newAltitudeMeter)
            routeView.keepingScrollPosition(() => Navigator.flightRoute.replaceWaypoint(wpEditor.index, newWP))
            wpEditor.close()
        }
    }
} // Page


