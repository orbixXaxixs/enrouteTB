/***************************************************************************
 *   Copyright (C) 2019-2026 by Stefan Kebekus                             *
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

import QtLocation
import QtPositioning
import QtQml
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Templates as T
import QtQuick.Layouts

import akaflieg_freiburg.enroute

import "."
import "../dialogs"

Item {
    id: root
    property bool extraMapControlsOpen: false

    // Height below which the sideview is considered too small to be usable.
    // Dragging below this collapses it, and the open/close buttons toggle here.
    readonly property int sideViewMinUsableHeight: 100

    // True while a dialog in one of the global loaders is open above the map
    readonly property bool dialogOpened: ((Global.dialogLoader.item) && (Global.dialogLoader.item as T.Popup).opened)
                                         || ((Global.privacyWarningLoader.item) && (Global.privacyWarningLoader.item as T.Popup).opened)

    enum MapBearingPolicies { NUp=0, TTUp=1, UserDefinedBearingUp=2 }


    Connections {
        target: DemoRunner

        function onRequestMapBearing(bearing) {
            // Switch to a user-defined bearing first, so the `Binding on bearing` (active in
            // N-up/track-up) deactivates and the imperative write below actually sticks.
            Global.mapBearingPolicy = MFM.UserDefinedBearingUp
            flightMap.bearing = bearing
        }

        function onRequestShowSideView(show) {
            if (show)
                Global.sideViewHeight = root.height/3
            else
                Global.sideViewHeight = 0
        }
        function onRequestZoomLevel(lvl) {
            flightMap.zoomLevel = lvl
        }
        function onRequestOpenWaypointDescription(wp) {
            waypointDescription.waypoint = wp
            waypointDescription.open()
        }
        function onRequestCloseWaypointDescription() {
            waypointDescription.close()
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RemainingRouteBar {
            id: routeBar

            Layout.fillWidth: true

            visible: !Global.currentVAC.isValid
        }

        LiveConflictPanel {
            id: livePanel
            Layout.fillWidth: true
            // A nested ColumnLayout fills its parent's surplus height by default.
            // Cap this monitor's visual area explicitly; zero when no alert/status
            // is shown. Do not hide or unload the monitor or its settings dialog.
            Layout.fillHeight: false
            Layout.minimumHeight: 0
            Layout.preferredHeight: bannerRequired ? implicitHeight : 0
            Layout.maximumHeight: Layout.preferredHeight
            monitorActive: root.visible && Qt.application.state === Qt.ApplicationActive
        }

        SplitView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            orientation: Qt.Vertical

            Item {
                SplitView.fillHeight: true
                // WARNING: The following line is a workaround against a bug in Qt 6.10.1:
                // as soon as a page header is shown, the implicitHeight of gridView does
                // not update anymore :-(
                SplitView.minimumHeight: followGPSButton.height*5

                Plugin {
                    id: mapPlugin
                    name: "maplibre"

                    PluginParameter {
                        name: "maplibre.map.styles"
                        value: GeoMapProvider.styleFileURL
                    }
                }

                FlightMap {
                    id: flightMap
                    objectName: "flightMap"

                    anchors.fill: parent

                    copyrightsVisible: false // We have our own copyrights notice

                    property bool defaultValuesSet: false

                    // GESTURES

                    PinchHandler {
                        id: pinch
                        target: null

                        property geoCoordinate startCentroid
                        property real rawBearing: 0
                        property real startBearing: 0
                        property bool aboveRotationThreshold: false
                        property real startZoomLevel
                        property point lastCentroidPos

                        // Re-anchor the map so that the geo-coordinate captured at the start of the
                        // gesture stays under the finger centroid. When a finger is lifted at the end of
                        // a pinch, the centroid jumps from the midpoint of the two fingers to the single
                        // remaining finger; re-anchoring to that jumped position would lurch the map
                        // center by ~half the finger distance, so skip such large single-step jumps.
                        function anchorToCentroid() {
                            const c = pinch.centroid.position
                            if (Math.hypot(c.x - pinch.lastCentroidPos.x, c.y - pinch.lastCentroidPos.y) < 50) {
                                flightMap.alignCoordinateToPoint(pinch.startCentroid, c)
                            }
                            pinch.lastCentroidPos = c
                        }

                        onActiveChanged: {
                            if (active) {
                                // Note: a pinch only zooms/rotates; it does not move where the map is
                                // centered, so it deliberately does NOT switch off "Follow GPS". Only an
                                // actual pan (the DragHandler below) does that.
                                startCentroid = flightMap.toCoordinate(pinch.centroid.position, false)
                                lastCentroidPos = pinch.centroid.position
                                startZoomLevel = flightMap.zoomLevel
                                rawBearing = flightMap.bearing
                                startBearing = flightMap.bearing
                                return
                            }

                            drag.afterPinch = true
                            if (flightMap.bearing === 0.0)
                            {
                                Global.mapBearingPolicy = MFM.NUp
                            }
                        }

                        onScaleChanged: function(delta) {
                            let newZoom = startZoomLevel+Math.log2(activeScale)
                            if (newZoom < flightMap.minimumZoomLevel) {
                                newZoom = flightMap.minimumZoomLevel
                            }
                            if (newZoom > flightMap.maximumZoomLevel) {
                                newZoom = flightMap.maximumZoomLevel
                            }
                            zoomLevelBehavior.enabled = false
                            try {
                                flightMap.zoomLevel = newZoom
                                // Anchor the zoom to the finger only when the user has manual control. While
                                // following the aircraft, leave the centering to the Follow-GPS binding, so
                                // the zoom happens around the aircraft and following is preserved.
                                if (!Global.followGPS) {
                                    pinch.anchorToCentroid()
                                }
                            } finally {
                                zoomLevelBehavior.enabled = true
                            }
                        }

                        onRotationChanged: function(delta) {
                            pinch.rawBearing -= delta

                            if (Global.mapBearingPolicyRect === MFM.UserDefinedBearingUp)
                            {
                                // snap to 0° if we're close enough
                                flightMap.bearing = (Math.abs(pinch.rawBearing) < 5) ? 0 : pinch.rawBearing
                                // As in onScaleChanged: keep the aircraft centered while following.
                                if (!Global.followGPS) {
                                    pinch.anchorToCentroid()
                                }
                                return
                            }

                            if (Math.abs(pinch.rawBearing-pinch.startBearing) > 20)
                            {
                                Global.mapBearingPolicy = MFM.UserDefinedBearingUp
                            }
                        }
                    }

                    WheelHandler {
                        id: wheelHandler
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function(event) {
                            const loc = flightMap.toCoordinate(wheelHandler.point.position)
                            // Like the pinch gesture, wheel zoom/rotate does not move the map center,
                            // so it does not switch off "Follow GPS".
                            if (event.modifiers === Qt.NoModifier)
                            {
                                zoomLevelBehavior.enabled = false
                                try {
                                    let newZoom = flightMap.zoomLevel + event.angleDelta.y / 240
                                    if (newZoom < flightMap.minimumZoomLevel) {
                                        newZoom = flightMap.minimumZoomLevel
                                    }
                                    if (newZoom > flightMap.maximumZoomLevel) {
                                        newZoom = flightMap.maximumZoomLevel
                                    }
                                    flightMap.zoomLevel = newZoom
                                } finally {
                                    zoomLevelBehavior.enabled = true
                                }
                            }
                            else
                            {
                                Global.mapBearingPolicy = MFM.UserDefinedBearingUp
                                flightMap.bearing += event.angleDelta.y / 10
                            }
                            // Anchor to the cursor only when not following; otherwise keep the
                            // aircraft centered (see the PinchHandler above).
                            if (!Global.followGPS) {
                                flightMap.alignCoordinateToPoint(loc, wheelHandler.point.position)
                            }
                        }
                    }

                    DragHandler {
                        id: drag
                        target: null

                        // Work around https://bugreports.qt.io/browse/QTBUG-87815
                        enabled: !waypointDescription.visible && !Global.drawer.opened && !root.dialogOpened

                        // When one finger of a pinch is lifted, the drag takes over the remaining
                        // finger. Qt measures its translation from where that finger first touched
                        // down, so the first step contains its entire travel during the pinch and
                        // would make the map jump.
                        property bool afterPinch: false

                        onActiveTranslationChanged: function(delta) {
                            // The first step after activation equals the whole translation
                            const firstStep = (delta.x === drag.activeTranslation.x) && (delta.y === drag.activeTranslation.y)
                            if (firstStep) {
                                // A genuine pan starts with about one drag threshold of travel
                                const skip = drag.afterPinch && (Math.hypot(delta.x, delta.y) > 2*drag.dragThreshold)
                                drag.afterPinch = false
                                if (skip)
                                    return
                            }

                            // Switching "Follow GPS" off is deliberately NOT done in onActiveChanged:
                            // the first finger of a two-finger pinch can be mistaken for a one-finger
                            // pan for a few milliseconds before the second finger is registered.
                            if (Global.followGPS)
                            {
                                // Still deciding whether this is a genuine one-finger pan. Do NOT pan
                                // yet: while "Follow GPS" is on, the center binding snaps the map back to
                                // the aircraft every frame, so panning here would only cause flicker. And
                                // do NOT switch "Follow GPS" off yet either: a pinch may still be forming.
                                // Once the finger has travelled a bit, arm a short grace timer; it only
                                // commits to a pan if no pinch has appeared by the time it fires (see
                                // panCommitTimer). A pinch becoming active cancels it.
                                if (pinch.active)
                                {
                                    panCommitTimer.stop()
                                    return
                                }
                                if ((Math.hypot(drag.activeTranslation.x, drag.activeTranslation.y) >= 20) && !panCommitTimer.running)
                                    panCommitTimer.start()
                                return
                            }
                            // Do not use Map.pan(): it takes integer arguments and computes the
                            // viewport center with integer division. On a viewport of odd height
                            // that reference point is half a pixel off, so every pan event (even a
                            // purely horizontal one) shifts the map by half a pixel vertically, and
                            // fractional deltas are truncated. Move the center through the map's own
                            // projection instead; this is exact and keeps the point under the
                            // finger/mouse fixed (issue #397).
                            const centerPx = flightMap.fromCoordinate(flightMap.center, false)
                            const newCenter = flightMap.toCoordinate(Qt.point(centerPx.x - delta.x, centerPx.y - delta.y), false)
                            if (newCenter.isValid)
                                flightMap.center = newCenter
                        }

                        onActiveChanged: {
                            if (!active)
                                panCommitTimer.stop()
                        }
                    }

                    Timer {
                        id: panCommitTimer

                        // Grace period that lets a forming pinch (its second finger) register before a
                        // one-finger drag is allowed to switch "Follow GPS" off. Long enough to cover the
                        // gap between the two fingers touching down, short enough not to feel laggy.
                        interval: 100

                        onTriggered: {
                            // Only commit if this is still a lone finger panning while following.
                            if (!drag.active || pinch.active || !Global.followGPS)
                                return
                            Global.followGPS = false
                            if (Global.mapBearingPolicyRect === MFM.TTUp)
                            {
                                Global.mapBearingPolicy = MFM.UserDefinedBearingUp
                            }
                        }
                    }

                    TapHandler {
                        // We used to use a MouseArea instead of a tap handler, but that
                        // triggered a host of bugs in Qt 6.4.2…
                        onDoubleTapped: {
                            if (!gridView.contains(point.position))
                                return

                            PlatformAdaptor.vibrateBrief()
                            const pos = point.position
                            const posTr = Qt.point(pos.x+25,pos.y)

                            const wp = GeoMapProvider.closestWaypoint(flightMap.toCoordinate(pos),
                                                                    flightMap.toCoordinate(posTr))
                            if (!wp.isValid)
                                return
                            waypointDescription.waypoint = wp
                            waypointDescription.open()
                        }

                        onLongPressed: {
                            if (!gridView.contains(point.position))
                                return

                            PlatformAdaptor.vibrateBrief()
                            const pos = point.position
                            const posTr = Qt.point(pos.x+25,pos.y)

                            const wp = GeoMapProvider.closestWaypoint(flightMap.toCoordinate(pos),
                                                                    flightMap.toCoordinate(posTr))
                            if (!wp.isValid)
                                return

                            waypointDescription.waypoint = wp
                            waypointDescription.open()
                        }
                    }

                    TapHandler {
                        // Touch has no buttons, so acceptedButtons alone would let any tap through
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        acceptedButtons: Qt.RightButton

                        onTapped: {
                            if (!gridView.contains(point.position))
                                return

                            const pos = point.position
                            const posTr = Qt.point(pos.x+25,pos.y)

                            const wp = GeoMapProvider.closestWaypoint(
                                        flightMap.toCoordinate(pos),
                                        flightMap.toCoordinate(posTr)
                            )
                            if (!wp.isValid)
                                return

                            routeMenu.waypoint = wp
                            routeMenu.popup()
                        }
                    }

                    Shortcut {
                        enabled: flightMap.zoomLevel < flightMap.maximumZoomLevel
                        sequences: [StandardKey.ZoomIn]
                        onActivated: flightMap.zoomLevel = Math.round(flightMap.zoomLevel + 1)
                    }

                    Shortcut {
                        enabled: flightMap.zoomLevel > flightMap.minimumZoomLevel
                        sequences: [StandardKey.ZoomOut]
                        onActivated: flightMap.zoomLevel = Math.round(flightMap.zoomLevel - 1)
                    }


                    //
                    // PROPERTY "bearing"
                    //

                    onBearingChanged: {
                        if (defaultValuesSet)
                            Global.mapBearing = flightMap.bearing
                    }
                    Binding on bearing {
                        id: bearingBinding

                        restoreMode: Binding.RestoreNone
                        when: Global.mapBearingPolicyRect !== MFM.UserDefinedBearingUp
                        value: Global.mapBearingPolicyRect === MFM.TTUp ? flightMap.animatedTT : 0
                    }


                    //
                    // PROPERTY "center"
                    //

                    onCenterChanged: {
                        if (defaultValuesSet) {
                            Global.mapCenter = center
                        }
                        if (flightMap.center.isValid) {
                            PositionProvider.mapCenter = flightMap.center
                        }
                    }
                    Binding on center {
                        id: centerBinding

                        restoreMode: Binding.RestoreNone
                        when: Global.followGPS
                        value: {
                            let coordinate = flightMap.animatedCoordinate

                            // In in flight, we position the aircraft someplace on a circle around the
                            // center, so that the map shows a larger portion of the airspace ahead
                            // of the aircraft. The following lines find a good radius for that
                            // circle, which ensures that the circle does not collide with any of the
                            // GUI elements.
                            if (Navigator.flightStatus === Navigator.Flight)
                            {
                                const radiusInPixel = Math.min(centerItem.width/2.0, centerItem.height/2.0 - 2*GlobalSettings.fontSize)
                                const radiusInM = 10000.0*radiusInPixel/flightMap.pixelPer10km
                                if (isFinite(radiusInM))
                                    coordinate = coordinate.atDistanceAndAzimuth(radiusInM, flightMap.animatedTT)
                            }

                            // Handle the offset between the center of the map and the center of the region that is
                            // not covered by buttons
                            const deltaYInPixel = col2.y + centerItem.y + centerItem.height/2.0 - flightMap.height/2.0
                            const deltaYInM     = 10000.0*deltaYInPixel/flightMap.pixelPer10km
                            if (isFinite(deltaYInM))
                                coordinate = coordinate.atDistanceAndAzimuth(deltaYInM, flightMap.bearing)
                            return coordinate
                        }
                    }


                    //
                    // PROPERTY "zoomLevel"
                    //

                    onZoomLevelChanged: {
                        // The airspaces under the cursor are for the old view
                        airspaceTooltip.visible = false
                        if (defaultValuesSet)
                            Global.mapZoomLevel = flightMap.zoomLevel
                    }
                    Behavior on zoomLevel {
                        id: zoomLevelBehavior
                        NumberAnimation { duration: 400 }
                    }


                    //
                    // Once the map is ready, set default values if necessary
                    //
                    onMapReadyChanged: {
                        if (!mapReady)
                            return
                        if (defaultValuesSet)
                            return
                        if (!bearingBinding.when)
                            bearing = Global.mapBearingRect
                        if (!centerBinding.when)
                            center = Global.mapCenterRect
                        zoomLevelBehavior.enabled = false
                        try {
                            zoomLevel = Global.mapZoomLevelRect
                        } finally {
                            zoomLevelBehavior.enabled = true
                        }
                        defaultValuesSet = true;
                    }
                    Component.onCompleted: {                        
                        // Oddly, this is necessary, or else the system will try to reset
                        // the write-once property 'plugin' on language changes
                        plugin = mapPlugin
                    }

                    Connections {
                        // False positive of the QML linter, see ImportManager.qml
                        target: FileExchange // qmllint disable incompatible-type

                        function onOpenWaypointRequest(waypoint) {
                            Global.followGPS = false
                            flightMap.center = waypoint.coordinate
                        }
                    }
                }

                Loader {
                    id: weatherLoader
                    objectName: "weatherOverlayLoader"
                    anchors.fill: flightMap
                    Component.onCompleted: setSource(Qt.resolvedUrl("WeatherMapOverlays.qml"),
                                                     { "mapView": flightMap })
                    onStatusChanged: {
                        if (status === Loader.Error)
                            console.error("Weather overlays failed to load; moving map remains available")
                    }
                }

                Pane {
                    Material.elevation: 1
                    anchors.centerIn: parent
                    width: parent.width*0.6
                    height: noMapWarning.height+20
                    visible: !Navigator.hasAviationMapForCurrentLocation
                    Label {
                        id: noMapWarning
                        anchors.centerIn: parent
                        width: parent.width-20
                        wrapMode: Text.WordWrap

                        text: {
                            const t = "<p><strong>" + qsTr("No aviation map installed for your present location.") + "</strong></p>"
                            if (DataManager.aviationMaps.downloading)
                                return t + "<p>" + qsTr("Please wait for the download to complete.") + "</p>"
                            return Global.withLinkColor(t + "<p>" + qsTr("In order to install a map, please open the menu using the menu button in the upper left corner of this screen.") + " " +
                                    qsTr("Choose <a href='xx'>Library/Maps and Data</a> to open the map management page.") + "</p>")
                        }
                        textFormat: Text.RichText
                        onLinkActivated: {
                            PlatformAdaptor.vibrateBrief()
                            Global.stackView.push("../pages/DataManagerPage.qml")
                        }
                    }
                }

                // The map has no hover signal of its own. Show the airspaces once the
                // mouse rests; any movement hides them again. The handler sits here and
                // not in flightMap, because gridView covers the map and takes its hover.
                HoverHandler {
                    id: hover

                    // Desktop only: on iPad, Apple Pencil input is turned into mouse events
                    // that occasionally trigger the tooltip after the Pencil is lifted
                    enabled: (Qt.platform.os !== "ios") && (Qt.platform.os !== "android")
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                    // Position of the last actual mouse movement
                    property point lastPosition: Qt.point(-1000, -1000)

                    onPointChanged: {
                        // While the scene animates, Qt re-delivers hover events every 100 ms
                        // with the unchanged position; so does showing the tooltip. Only
                        // actual movement may restart the timer or hide the tooltip.
                        if (Math.hypot(point.position.x - lastPosition.x, point.position.y - lastPosition.y) < 2)
                            return
                        lastPosition = point.position
                        airspaceTooltip.visible = false
                        if (hovered)
                            hoverTimer.restart()
                    }
                    onHoveredChanged: {
                        if (hovered)
                            return
                        lastPosition = Qt.point(-1000, -1000)
                        hoverTimer.stop()
                        airspaceTooltip.visible = false
                    }
                }

                Timer {
                    id: hoverTimer

                    interval: 750

                    onTriggered: {
                        if (drag.active || pinch.active || routeMenu.opened || waypointDescription.visible || Global.drawer.opened)
                            return
                        const pos = hover.point.position

                        // Not over the buttons and panels of gridView
                        let item = gridView
                        let p = gridView.mapFromItem(flightMap, pos)
                        for (let child = item.childAt(p.x, p.y); child; child = item.childAt(p.x, p.y)) {
                            if (child instanceof T.Control)
                                return
                            p = child.mapFromItem(item, p)
                            item = child
                        }

                        airspaceTooltip.showAt(pos, GeoMapProvider.airspacesAtPosition(flightMap.toCoordinate(pos)))
                    }
                }

                AirspaceTooltip {
                    id: airspaceTooltip

                    z: 1
                }

                GridLayout {
                    id: gridView

                    anchors.fill: parent
                    // Keep the overlay clear of the status bar while the route
                    // bar is collapsed (Android only, see RemainingRouteBar).
                    // Tracks the bar's height animation; zero whenever the bar
                    // or the approach-chart header covers the top inset.
                    anchors.topMargin: routeBar.visible ? Math.max(0, SafeInsets.top - routeBar.height) : 0

                    columns: 3

                    // Column 1: Main Menu / Vertical Scale / ...
                    ColumnLayout {
                        Layout.fillHeight: true
                        Layout.leftMargin: SafeInsets.left

                        MapButton {
                            id: menuButton

                            icon.source: "/icons/material/ic_menu.svg"
                            visible: !Global.currentVAC.isValid

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                Global.drawer.open()
                            }
                        }

                        Control {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.fillHeight: true
                            Layout.preferredWidth: 26

                            Pane {
                                Material.elevation: 1
                                anchors {
                                    fill: parent
                                    bottomMargin: menuButton.bottomInset
                                    topMargin: menuButton.topInset
                                }

                                opacity: GlobalSettings.nightMode ? 0.3 : 1.0
                                visible: (!Global.currentVAC.isValid) && !horizontalScale.visible

                                contentItem: Scale {
                                    anchors.fill: parent

                                    color: Material.foreground
                                    pixelPer10km: flightMap.pixelPer10km
                                    vertical: true
                                }
                            }
                        }

                        MapButton {
                            id: followGPSButton

                            icon.source: "/icons/material/ic_my_location.svg"

                            enabled: !Global.followGPS
                            visible: enabled

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                Global.followGPS = true
                            }
                        }

                        MapButton {
                            id: trafficDataReceiverButton

                            icon.source: {
                                if (TrafficDataProvider.currentSourceIsInternetService)
                                    return "/icons/material/ic_airplanemode_outline.svg"
                                return "/icons/material/ic_airplanemode_active.svg"
                            }
                            icon.color: "red"

                            enabled: !TrafficDataProvider.receivingHeartbeat || TrafficDataProvider.currentSourceIsInternetService
                            visible: enabled

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                Global.stackView.pop()
                                Global.stackView.push("../pages/TrafficReceiver.qml")
                            }
                        }
                    }

                    // Colmnn 2: Info Label / Center Item / Copyright / Horizontal Scale
                    ColumnLayout {
                        id: col2

                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0

                        // Show only the compact map-filter summary by default.
                        // Data-provider messages stay separate and never get hidden
                        // when the user collapses the display-filter details.
                        Button {
                            id: mapFilterSummary
                            readonly property bool vectorMap: !Global.currentVAC.isValid && GeoMapProvider.currentRasterMap === ""
                            readonly property bool hasHeightLimit: vectorMap && GlobalSettings.airspaceAltitudeLimit.isFinite()
                            readonly property var hiddenTypes: vectorMap ? Global.mapHiddenAirspaceCategories : []
                            readonly property bool notamsHidden: !Global.mapNotamSymbolsVisible
                            readonly property bool hasDetails: hiddenTypes.length > 0 || notamsHidden
                            property bool expanded: false

                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: col2.width
                            Layout.topMargin: 10
                            Layout.minimumWidth: 0

                            visible: hasHeightLimit || hasDetails
                            enabled: hasDetails
                            onHasDetailsChanged: if (!hasDetails) expanded = false
                            onVisibleChanged: if (!visible) expanded = false
                            onClicked: expanded = !expanded
                            readonly property string summaryText: hasHeightLimit
                                ? qsTr("Airspaces up to %1").arg(Navigator.aircraft.verticalDistanceToString(GlobalSettings.airspaceAltitudeLimit))
                                : qsTr("Kartenfilter aktiv")
                            Accessible.name: summaryText
                            Accessible.description: hasDetails ? (expanded ? qsTr("Filterdetails einklappen") : qsTr("Filterdetails ausklappen")) : ""
                            padding: 6
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0

                            background: Pane { Material.elevation: 1; padding: 0 }
                            contentItem: ColumnLayout {
                                spacing: 3
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 5
                                    Label {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        wrapMode: Text.Wrap
                                        textFormat: Text.PlainText
                                        text: mapFilterSummary.summaryText
                                        color: GlobalSettings.nightMode ? "#eeeeee" : "#202020"
                                    }
                                    Canvas {
                                        id: filterChevron
                                        visible: mapFilterSummary.hasDetails
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 16
                                        onPaint: {
                                            const c = getContext("2d")
                                            c.clearRect(0,0,width,height)
                                            c.strokeStyle = GlobalSettings.nightMode ? "#eeeeee" : "#303030"
                                            c.lineWidth = 2
                                            c.lineCap = "round"
                                            c.lineJoin = "round"
                                            const expanded = mapFilterSummary.expanded
                                            c.beginPath()
                                            c.moveTo(3,expanded ? 11 : 5)
                                            c.lineTo(8,expanded ? 5 : 11)
                                            c.lineTo(13,expanded ? 11 : 5)
                                            c.stroke()
                                        }
                                        Connections {
                                            target: mapFilterSummary
                                            function onExpandedChanged() { filterChevron.requestPaint() }
                                        }
                                        Connections {
                                            target: GlobalSettings
                                            function onNightModeChanged() { filterChevron.requestPaint() }
                                        }
                                    }
                                }
                                Label {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    visible: mapFilterSummary.expanded && mapFilterSummary.hasDetails
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                    color: GlobalSettings.nightMode ? "#eeeeee" : "#202020"
                                    font.pixelSize: Math.max(12, mapFilterSummary.font.pixelSize - 2)
                                    text: {
                                        const messages = []
                                        if (mapFilterSummary.hiddenTypes.length)
                                            messages.push(qsTr("Ausgeblendete Luftraumtypen: %1").arg(mapFilterSummary.hiddenTypes.join(", ")))
                                        if (mapFilterSummary.notamsHidden)
                                            messages.push(qsTr("NOTAM-Symbole ausgeblendet"))
                                        return messages.join("\\n")
                                    }
                                }
                            }
                        }

                        Label {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: col2.width
                            Layout.topMargin: mapFilterSummary.visible ? 0 : 14
                            visible: text !== ""
                            wrapMode: Text.WordWrap
                            textFormat: Text.PlainText
                            text: {
                                const resultList = []
                                if (DataManager.items.downloading)
                                    resultList.push(qsTr("Downloading Maps and Data"))
                                if (NOTAMProvider.status !== "")
                                    resultList.push(NOTAMProvider.status)
                                return resultList.join(" • ")
                            }
                            leftPadding: font.pixelSize/2.0
                            rightPadding: font.pixelSize/2.0
                            bottomPadding: font.pixelSize/4.0
                            topPadding: font.pixelSize/4.0
                            background: Pane { Material.elevation: 1 }
                        }

                        Item {
                            id: centerItem

                            Layout.fillHeight: true
                            Layout.fillWidth: true
                        }

                        Loader {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            Layout.minimumHeight: 0
                            Layout.preferredHeight: visible && item ? Math.min(item.implicitHeight, Layout.maximumHeight) : 0
                            Layout.maximumHeight: Math.max(0, gridView.height * (weatherLoader.item && weatherLoader.item.currentPanel !== "" ? 0.70 : 0.25))
                            active: weatherLoader.status === Loader.Ready && !Global.currentVAC.isValid
                            visible: active && status === Loader.Ready && item && item.hasContent
                            sourceComponent: weatherLoader.item ? weatherLoader.item.weatherControls : null
                        }

                        Label {
                            Layout.alignment: Qt.AlignRight

                            visible: (!Global.currentVAC.isValid)
                            text: "<font size='2'><a href='xx'>&nbsp;"+qsTr("ⓒ Map Data")+"&nbsp;</a></font>"
                            textFormat: Text.StyledText // uses <font>/<a>; StyledText is enough and cheaper than RichText
                            opacity: 0.8

                            //style: Text.Outline
                            //styleColor: GlobalSettings.nightMode ? "black" : "white"
                            background: Pane { opacity: GlobalSettings.nightMode ? 0.3 : 0.8 }
                            onLinkActivated: {
                                PlatformAdaptor.vibrateBrief()
                                Global.dialogLoader.active = false
                                Global.dialogLoader.setSource("../dialogs/LongTextDialog.qml", {title: qsTr("Map Data Copyright Information"),
                                                                  text: GeoMapProvider.copyrightNotice,
                                                                  standardButtons: Dialog.Ok})
                                Global.dialogLoader.active = true
                            }
                        }

                        Pane {
                            id: horizontalScale

                            Material.elevation: 1
                            Layout.bottomMargin: 14
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredHeight: 24

                            opacity: GlobalSettings.nightMode ? 0.3 : 1.0
                            visible: (!Global.currentVAC.isValid) && (gridView.height > gridView.width)

                            contentItem: Scale
                            {
                                anchors.fill: parent

                                color: Material.foreground
                                pixelPer10km: flightMap.pixelPer10km
                                vertical: false
                            }
                        }
                    }

                    // Column 3: North Button / Spacer / Zoom In / Zoom Out / Show Sideview
                    ColumnLayout {
                        id: rightControls
                        Layout.fillHeight: true
                        Layout.rightMargin: SafeInsets.right
                        spacing: 4
                        // Keep all ten portrait controls visible when possible;
                        // on short maps the optional group remains scrollable.
                        readonly property int controlExtent: Math.max(44, Math.min(56,
                            Math.floor((height-9*spacing)/10)))


                        MapButton {
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: rightControls.controlExtent
                            Layout.minimumWidth: rightControls.controlExtent
                            Layout.minimumHeight: rightControls.controlExtent
                            Layout.maximumWidth: rightControls.controlExtent
                            Layout.maximumHeight: rightControls.controlExtent
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                            id: northButton

                            rotation: -flightMap.bearing

                            icon.source: "/icons/NorthArrow.svg"

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                if (Global.mapBearingPolicyRect === MFM.NUp) {
                                    Global.mapBearingPolicy = MFM.TTUp
                                } else if (Global.mapBearingPolicyRect === MFM.TTUp) {
                                    Global.mapBearingPolicy = MFM.NUp
                                } else
                                    Global.mapBearingPolicy = Global.mapBearingRevertPolicyRect
                            }
                        }

                        MapButton {
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: rightControls.controlExtent
                            Layout.minimumWidth: rightControls.controlExtent
                            Layout.minimumHeight: rightControls.controlExtent
                            Layout.maximumWidth: rightControls.controlExtent
                            Layout.maximumHeight: rightControls.controlExtent
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                            id: extrasToggle
                            objectName: "mapExtrasToggle"
                            text: root.extraMapControlsOpen ? "›" : "‹"
                            contentItem: Label {
                                text: extrasToggle.text
                                font.pixelSize: Math.round(extrasToggle.font.pixelSize * 2)
                                font.bold: true
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            Accessible.name: root.extraMapControlsOpen ? qsTr("Zusatzfunktionen einklappen") : qsTr("Zusatzfunktionen ausklappen")
                            onClicked: root.extraMapControlsOpen = !root.extraMapControlsOpen
                            Rectangle {
                                visible: !root.extraMapControlsOpen
                                width: 10; height: 10; radius: 5
                                anchors.right: parent.right; anchors.bottom: parent.bottom
                                anchors.margins: 6; color: livePanel.statusColor
                                border.color: "white"; border.width: 1
                            }
                        }

                        Flickable {
                            id: extraButtonsScroll
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: Math.min(extraButtons.implicitHeight,
                                Math.max(0, rightControls.height -
                                    (showSideView.visible ? 5 : 4)*rightControls.controlExtent -
                                    (showSideView.visible ? 6 : 5)*rightControls.spacing))
                            Layout.maximumHeight: Layout.preferredHeight
                            Layout.minimumHeight: 0
                            visible: root.extraMapControlsOpen
                            clip: true
                            contentWidth: width
                            contentHeight: extraButtons.implicitHeight
                            interactive: contentHeight > height
                            boundsBehavior: Flickable.StopAtBounds
                            ColumnLayout {
                                id: extraButtons
                                width: extraButtonsScroll.width
                                spacing: rightControls.spacing
                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    text: "RAD"
                                    visible: !Global.currentVAC.isValid
                                    enabled: weatherLoader.status === Loader.Ready && OperaRadarProvider.available
                                    id: radarButton
                                    checkable: false
                                    readonly property bool layerActive: OperaRadarProvider.enabled
                                    background: Rectangle {
                                        radius: width/2
                                        color: radarButton.layerActive ? "#dcefed" : (GlobalSettings.nightMode ? "#39474c" : "#ffffff")
                                        border.color: radarButton.layerActive ? "#287d7e" : "#c2cdce"
                                        border.width: radarButton.layerActive ? 2 : 1
                                    }
                                    contentItem: Label {
                                        text: radarButton.text; font.bold: true
                                        color: radarButton.layerActive ? "#075b62" : (GlobalSettings.nightMode ? "#ffffff" : "#202020")
                                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    }
                                    Accessible.name: radarButton.layerActive ? qsTr("Radar ausschalten") : qsTr("Radar einschalten")
                                    onClicked: weatherLoader.item.toggleLayer("radar")
                                }

                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    text: "WX"
                                    visible: !Global.currentVAC.isValid
                                    enabled: weatherLoader.status === Loader.Ready
                                    id: windButton
                                    readonly property bool layerActive: weatherLoader.status === Loader.Ready && weatherLoader.item.windEnabled
                                    background: Rectangle {
                                        radius: width/2
                                        color: windButton.layerActive ? "#dcefed" : (GlobalSettings.nightMode ? "#39474c" : "#ffffff")
                                        border.color: windButton.layerActive ? "#287d7e" : "#c2cdce"
                                        border.width: windButton.layerActive ? 2 : 1
                                    }
                                    contentItem: Label {
                                        text: windButton.text; font.bold: true
                                        color: windButton.layerActive ? "#075b62" : (GlobalSettings.nightMode ? "#ffffff" : "#202020")
                                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    }
                                    Accessible.name: windButton.layerActive ? qsTr("Wind ausschalten") : qsTr("Wind einschalten")
                                    onClicked: weatherLoader.item.toggleLayer("wind")
                                }

                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    text: Global.mapObstacleSymbolsVisible ? "▲" : "△"
                                    visible: !Global.currentVAC.isValid
                                    enabled: !!Global.liveObstacleDataset
                                    checkable: true
                                    checked: Global.mapObstacleSymbolsVisible
                                    Accessible.name: qsTr("Hindernissymbole ein-/ausblenden")
                                    onClicked: Global.mapObstacleSymbolsVisible = !Global.mapObstacleSymbolsVisible
                                }

                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    text: "WP"
                                    visible: !Global.currentVAC.isValid
                                    checkable: true
                                    checked: Global.mapUserWaypointsVisible
                                    Accessible.name: qsTr("Eigene Wegpunkte ein-/ausblenden")
                                    onClicked: Global.mapUserWaypointsVisible = !Global.mapUserWaypointsVisible
                                }

                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    id: liveButton
                                    text: "!"
                                    contentItem: Item {
                                        Canvas {
                                            anchors.centerIn: parent
                                            width: Math.min(parent.width, 30)
                                            height: width
                                            onPaint: {
                                                let c = getContext("2d")
                                                c.clearRect(0,0,width,height)
                                                c.save()
                                                c.scale(width/30,height/30)
                                                c.strokeStyle = GlobalSettings.nightMode ? "#dddddd" : "#303030"
                                                c.lineWidth = 2
                                                c.lineJoin = "round"
                                                c.beginPath(); c.moveTo(15,2); c.lineTo(26,7); c.lineTo(25,17)
                                                c.quadraticCurveTo(23,24,15,28); c.quadraticCurveTo(7,24,5,17)
                                                c.lineTo(4,7); c.closePath(); c.stroke()
                                                c.beginPath(); c.moveTo(15,8); c.lineTo(15,17); c.stroke()
                                                c.fillStyle=c.strokeStyle; c.beginPath(); c.arc(15,21,1.3,0,Math.PI*2); c.fill()
                                                c.restore()
                                            }
                                        }
                                    }
                                    highlighted: Global.liveConflictEnabled
                                    Accessible.name: qsTr("Live-Hinweise") + " · " + livePanel.shortStatus
                                    onClicked: livePanel.openSettings()
                                    Rectangle {
                                        width: 10; height: 10; radius: 5
                                        anchors.right: parent.right; anchors.bottom: parent.bottom
                                        anchors.margins: 6; color: livePanel.statusColor
                                        border.color: "white"; border.width: 1
                                    }
                                }

                                MapButton {
                                    Layout.preferredWidth: rightControls.controlExtent
                                    Layout.preferredHeight: rightControls.controlExtent
                                    Layout.minimumWidth: rightControls.controlExtent
                                    Layout.minimumHeight: rightControls.controlExtent
                                    Layout.maximumWidth: rightControls.controlExtent
                                    Layout.maximumHeight: rightControls.controlExtent
                                    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                                    id: rasterMapButton

                                    icon.source: "/icons/material/ic_layers.svg"
                                    visible: GeoMapProvider.availableRasterMaps.length !== 0

                                    onClicked: {
                                        PlatformAdaptor.vibrateBrief()
                                        rasterMenu.popup()

                                    }

                                    AutoSizingMenu {
                                        id: rasterMenu
                                        cascade: true

                                        Instantiator {
                                            model: GeoMapProvider.availableRasterMaps
                                            delegate: CheckDelegate {
                                                required property string modelData

                                                checked: modelData === GeoMapProvider.currentRasterMap
                                                text: modelData

                                                onClicked: {
                                                    PlatformAdaptor.vibrateBrief()
                                                    rasterMenu.close()
                                                    GeoMapProvider.currentRasterMap = checked ? modelData : ""
                                                    flightMap.clearData()
                                                }

                                            }

                                            onObjectAdded: (index, object) => rasterMenu.insertItem(index, object)
                                            onObjectRemoved: (index, object) => rasterMenu.removeItem(object)
                                        }

                                    }
                                }

                            }
                        }

                        Item {
                            Layout.fillHeight: true
                        }

                        MapButton {
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: rightControls.controlExtent
                            Layout.minimumWidth: rightControls.controlExtent
                            Layout.minimumHeight: rightControls.controlExtent
                            Layout.maximumWidth: rightControls.controlExtent
                            Layout.maximumHeight: rightControls.controlExtent
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                            id: zoomIn

                            icon.source: "/icons/material/ic_add.svg"
                            enabled: flightMap.zoomLevel < flightMap.maximumZoomLevel
                            autoRepeat: true

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                flightMap.zoomLevel += 1
                            }
                        }

                        MapButton {
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: rightControls.controlExtent
                            Layout.minimumWidth: rightControls.controlExtent
                            Layout.minimumHeight: rightControls.controlExtent
                            Layout.maximumWidth: rightControls.controlExtent
                            Layout.maximumHeight: rightControls.controlExtent
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                            id: zoomOut

                            icon.source: "/icons/material/ic_remove.svg"
                            enabled: flightMap.zoomLevel > flightMap.minimumZoomLevel
                            autoRepeat: true

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                const newZoomLevel = Math.max(flightMap.zoomLevel - 1, flightMap.minimumZoomLevel)
                                flightMap.zoomLevel = newZoomLevel
                            }
                        }

                        MapButton {
                            Layout.preferredWidth: rightControls.controlExtent
                            Layout.preferredHeight: rightControls.controlExtent
                            Layout.minimumWidth: rightControls.controlExtent
                            Layout.minimumHeight: rightControls.controlExtent
                            Layout.maximumWidth: rightControls.controlExtent
                            Layout.maximumHeight: rightControls.controlExtent
                            topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                            id: showSideView

                            icon.source: "/icons/material/ic_keyboard_arrow_up.svg"
                            visible: Global.sideViewHeight < root.sideViewMinUsableHeight
                            autoRepeat: true

                            onClicked: {
                                PlatformAdaptor.vibrateBrief()
                                openSideViewAnimation.running = true
                            }

                            NumberAnimation {
                                id: openSideViewAnimation
                                target: Global
                                property: "sideViewHeight"
                                to: 200
                                duration: 200
                            }

                        }
                    }
                }
            }

            ColumnLayout {
                id: cl

                SplitView.minimumHeight: navBar.implicitHeight

                // Kept in Global, because MapPage reloads this item when settings change.
                // The SplitView handle sets preferredHeight directly, hence the write-back.
                SplitView.preferredHeight: Global.sideViewHeight
                SplitView.onPreferredHeightChanged: Global.sideViewHeight = SplitView.preferredHeight

                DragHandler {
                    target: null

                    // Work around https://bugreports.qt.io/browse/QTBUG-87815
                    enabled: !waypointDescription.visible && !Global.drawer.opened && !root.dialogOpened

                    onActiveTranslationChanged: (delta) => Global.sideViewHeight -= delta.y

                    // Auto-close the sideview when the user drags it below the
                    // usable threshold and releases, so it cannot be left in a
                    // tiny, unusable state that still consumes CPU cycles.
                    onActiveChanged: {
                        if (!active && Global.sideViewHeight < root.sideViewMinUsableHeight) {
                            closeSideViewAnimation.running = true
                        }
                    }
                }

                spacing: 0  // Set the spacing between children to 0

                Sideview {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    pixelPer10km: flightMap.pixelPer10km

                    MapButton {
                        id: closeSideView

                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 4
                        anchors.rightMargin: SafeInsets.right

                        height: northButton.height
                        width: northButton.width
                        icon.height: northButton.icon.height
                        icon.width: northButton.icon.width

                        icon.source: "/icons/material/ic_keyboard_arrow_down.svg"
                        visible: Global.sideViewHeight >= root.sideViewMinUsableHeight

                        onClicked: {
                            PlatformAdaptor.vibrateBrief()
                            closeSideViewAnimation.running = true
                        }

                        NumberAnimation {
                            id: closeSideViewAnimation
                            target: Global
                            property: "sideViewHeight"
                            to: cl.SplitView.minimumHeight
                            duration: 200
                        }
                    }
                }

                NavBar {
                    id: navBar

                    Layout.fillWidth: true
                }
            }
        }
    }

    WaypointDescription {
        id: waypointDescription
        objectName: "waypointDescription"
    }

    RouteMenu {
        id: routeMenu
    }
}



