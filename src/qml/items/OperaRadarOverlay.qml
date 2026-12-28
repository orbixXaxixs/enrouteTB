// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import akaflieg_freiburg.enroute

// Controller only: the actual image is a native MapLibre layer in FlightMap,
// below the aviation data. No screen-space image above navigation symbols.
Item {
    id: root
    required property FlightMap mapView
    property real transparency: 0.65
    property bool autoRefresh: false
    property bool playing: false
    property real now: Date.now()/1000
    readonly property bool fresh: OperaRadarProvider.observed > 0 &&
        now >= OperaRadarProvider.observed && now-OperaRadarProvider.observed <= 1800
    readonly property real selected: OperaRadarProvider.selectedObserved
    readonly property var frameTimes: root.fresh ? OperaRadarProvider.frames.filter(t => t <= root.now && root.now-t <= 3600) : []
    readonly property int frameIndex: Math.max(0, frameTimes.indexOf(selected))
    readonly property bool renderable: visible && fresh && mapView.mapReady && !mapView.rasterActive &&
        selected > 0 && selected <= now && now-selected <= 3600 && OperaRadarProvider.imageUrl.toString() !== ""
    function select(index) {
        if (index >= 0 && index < frameTimes.length)
            OperaRadarProvider.selectFrame(frameTimes[index])
    }
    function utc(stamp) {
        return stamp > 0 ? new Date(stamp * 1000).toISOString().slice(11,16) : "—"
    }
    function togglePlayback() {
        if (frameTimes.length < 2) return
        playing = !playing
        if (playing && frameIndex === frameTimes.length-1) select(0)
    }
    Binding { target: root.mapView; property: "radarImageUrl"; value: root.renderable ? OperaRadarProvider.imageUrl : "" }
    Binding { target: root.mapView; property: "radarVisible"; value: root.renderable }
    Binding { target: root.mapView; property: "radarOpacity"; value: root.transparency }
    onVisibleChanged: {
        now=Date.now()/1000
        if (!visible) {
            playing=false
            if (OperaRadarProvider.busy) OperaRadarProvider.cancel()
        }
    }
    onFrameTimesChanged: {
        if (frameTimes.length < 2) playing=false
    }
    onNowChanged: {
        if (fresh && frameTimes.length && frameTimes.indexOf(selected) === -1)
            OperaRadarProvider.selectFrame(0)
    }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive) {
                root.playing=false
                if (OperaRadarProvider.busy) OperaRadarProvider.cancel()
            } else root.now=Date.now()/1000
        }
    }
    Timer {
        interval: 15*60*1000
        repeat: true
        running: root.visible && root.autoRefresh && Qt.application.state === Qt.ApplicationActive
        onTriggered: OperaRadarProvider.request()
    }
    Timer {
        interval: 1000; repeat: true
        running: root.visible && Qt.application.state === Qt.ApplicationActive
        onTriggered: root.now=Date.now()/1000
    }
    Timer {
        interval: 900; repeat: true
        running: root.playing && root.renderable && root.frameTimes.length > 1 &&
            Qt.application.state === Qt.ApplicationActive
        onTriggered: root.select((root.frameIndex+1)%root.frameTimes.length)
    }
}
