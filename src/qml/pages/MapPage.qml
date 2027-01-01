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

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

import akaflieg_freiburg.enroute
import "../items"

Page {
    id: page

    title: qsTr("Moving Map")

    header: PageHeader {

        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right
        topPadding: SafeInsets.top
        visible: Global.currentVAC.isValid

        ToolButton {
            id: backButton

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            icon.source: "/icons/material/ic_arrow_back.svg"

            onClicked: {
                PlatformAdaptor.vibrateBrief()
                Global.currentVAC = Global.defaultVAC
            }
        }

        Label {
            id: lbl

            anchors.verticalCenter: parent.verticalCenter

            anchors.left: parent.left
            anchors.leftMargin: 72
            anchors.right: parent.right

            text: qsTr("Approach Chart") + ": " + Global.currentVAC.name
            elide: Label.ElideRight
            font.pixelSize: 20
            verticalAlignment: Qt.AlignVCenter
        }
    }

    Loader {
        id: mapLoader

        objectName: "movingMapLoader"
        anchors.fill: parent

        onStatusChanged: {
            if (status === Loader.Error)
                console.error("Moving map failed to load; check QML engine diagnostics")
        }

        function reload() {
            rateLimitingTimer.start()
        }

        Timer {
            id: rateLimitingTimer

            interval: 200
            onTriggered: {
                mapLoader.active = false
                mapLoader.source = "../items/MFM.qml"
                mapLoader.active = true
            }
        }
    }

    // The map is loaded dynamically. A component error must not strand the
    // user on an empty page or make map management/settings inaccessible.
    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 32, 480)
        spacing: 12
        visible: mapLoader.status === Loader.Error || mapLoader.status === Loader.Loading

        BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            running: mapLoader.status === Loader.Loading
            visible: running
        }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: mapLoader.status === Loader.Error
                  ? qsTr("The moving map could not be loaded. Navigation is unavailable.")
                  : qsTr("Loading moving map…")
        }

        Button {
            Layout.fillWidth: true
            text: qsTr("Retry")
            visible: mapLoader.status === Loader.Error
            onClicked: mapLoader.reload()
        }

        Button {
            Layout.fillWidth: true
            text: qsTr("Maps and Data")
            visible: mapLoader.status === Loader.Error
            onClicked: Global.stackView.push(Qt.resolvedUrl("DataManagerPage.qml"))
        }

        Button {
            Layout.fillWidth: true
            text: qsTr("Main Menu")
            visible: mapLoader.status === Loader.Error
            onClicked: Global.drawer.open()
        }
    }

    Component.onCompleted: {
        mapLoader.source = "../items/MFM.qml"
    }

    Connections {
        target: GlobalSettings

        function onAirspaceAltitudeLimitChanged() {
            mapLoader.reload()
        }
    }

    Connections {
        target: Global
        // The existing altitude filter reloads MapLibre; use the same path
        // for categorised filters to account for static style parameters.
        function onMapHiddenAirspaceCategoriesJsonChanged() { mapLoader.reload() }
        function onMapNotamSymbolsVisibleChanged() { mapLoader.reload() }
    }

    Connections {
        target: GeoMapProvider

        function onStyleFileURLChanged() {
            mapLoader.reload()
        }
        function onGeoJSONChanged() {
            mapLoader.reload()
        }
    }

    Connections {
        target: VACLibrary

        // When the VAC library changes (e.g. because a VAC collection was
        // updated or uninstalled), the chart that is currently displayed might
        // have disappeared, or its raster image might have moved to a new
        // file. Reset or refresh the current chart accordingly.
        function onVacsChanged() {
            if (Global.currentVAC.name === "")
                return
            var freshVAC = VACLibrary.get(Global.currentVAC.name)
            if (!freshVAC.isValid) {
                Global.currentVAC = Global.defaultVAC
                mapLoader.reload()
            } else if (freshVAC.fileName !== Global.currentVAC.fileName) {
                Global.currentVAC = freshVAC
                mapLoader.reload()
            }
        }
    }

}
