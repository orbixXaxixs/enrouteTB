// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtPositioning
import akaflieg_freiburg.enroute

Item {
    id: root
    required property FlightMap mapView
    property real transparency: 0.65
    property bool autoRefresh: false
    property real now: Date.now()/1000
    readonly property bool fresh: OperaRadarProvider.observed > 0 &&
        now >= OperaRadarProvider.observed && now-OperaRadarProvider.observed <= 1800
    readonly property bool renderable: fresh && raster.geometryOk && raster.status === Image.Ready
    clip: true
    onVisibleChanged: {
        now=Date.now()/1000
        if (!visible && OperaRadarProvider.busy) OperaRadarProvider.cancel()
        updateProjection()
    }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state !== Qt.ApplicationActive && OperaRadarProvider.busy)
                OperaRadarProvider.cancel()
            else if (Qt.application.state === Qt.ApplicationActive) root.now=Date.now()/1000
        }
    }
    Timer {
        interval: 15*60*1000
        repeat: true
        running: root.visible && root.autoRefresh && Qt.application.state === Qt.ApplicationActive
        onTriggered: OperaRadarProvider.request()
    }
    onWidthChanged: updateProjection()
    onHeightChanged: updateProjection()
    Timer {
        interval: 10000; repeat: true; running: root.visible && Qt.application.state === Qt.ApplicationActive
        onTriggered: root.now=Date.now()/1000
    }
    Connections {
        target: root.mapView
        enabled: root.visible
        function onCenterChanged() { root.updateProjection() }
        function onBearingChanged() { root.updateProjection() }
        function onZoomLevelChanged() { root.updateProjection() }
        function onMapReadyChanged() { root.updateProjection() }
    }
    function updateProjection() {
        raster.geometryOk=false
        if (!mapView || !mapView.mapReady || !visible) return
        const nw=mapView.fromCoordinate(QtPositioning.coordinate(73,-25),false)
        const ne=mapView.fromCoordinate(QtPositioning.coordinate(73,45),false)
        const sw=mapView.fromCoordinate(QtPositioning.coordinate(28,-25),false)
        const se=mapView.fromCoordinate(QtPositioning.coordinate(28,45),false)
        const dx=ne.x-nw.x,dy=ne.y-nw.y, ex=sw.x-nw.x,ey=sw.y-nw.y
        const w=Math.hypot(dx,dy),h=Math.hypot(ex,ey)
        // Reject wrapping/perspective or invalid projection instead of misplacing weather.
        if (!isFinite(w+h) || w<1 || h<1 || w>1000000 || h>1000000 ||
                Math.abs(dx*ex+dy*ey)>0.01*w*h || dx*ey-dy*ex<=0 ||
                Math.hypot(se.x-ne.x-ex,se.y-ne.y-ey)>2) return
        raster.x=nw.x; raster.y=nw.y; raster.width=w; raster.height=h
        raster.rotation=Math.atan2(dy,dx)*180/Math.PI
        raster.geometryOk=true
    }
    Image {
        id: raster
        property bool geometryOk: false
        visible: root.renderable
        source: root.visible && root.fresh ? OperaRadarProvider.imageUrl : ""
        cache: false
        smooth: false
        opacity: root.transparency
        transformOrigin: Item.TopLeft
        fillMode: Image.Stretch
    }
}
