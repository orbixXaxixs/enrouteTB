// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtPositioning
import akaflieg_freiburg.enroute
import "WindForecastMath.js" as WindMath

Item {
    id: root
    required property FlightMap mapView
    property bool animated: true
    property real now: Date.now()/1000
    readonly property var forecastData: WindMath.decode(ForecastWindProvider.snapshot)
    readonly property double forecastTime: WindMath.validTime(now, ForecastWindProvider.leadHours)
    readonly property var values: WindMath.usable(forecastData, now, 12) ?
                                      WindMath.field(forecastData, forecastTime, ForecastWindProvider.altitudeFeet) : []
    readonly property int validCount: values.filter(w => w !== null).length
    readonly property bool centerCovered: mapView && mapView.mapReady &&
        WindMath.sample(forecastData, values, mapView.center.latitude, mapView.center.longitude) !== null
    clip: true

    onForecastDataChanged: now = Date.now()/1000
    onValuesChanged: fieldCanvas.requestPaint()
    onVisibleChanged: { now = Date.now()/1000; fieldCanvas.requestPaint() }
    onWidthChanged: fieldCanvas.requestPaint()
    onHeightChanged: fieldCanvas.requestPaint()
    Connections {
        target: root.mapView
        function onCenterChanged() { fieldCanvas.requestPaint() }
        function onZoomLevelChanged() { fieldCanvas.requestPaint() }
        function onBearingChanged() { fieldCanvas.requestPaint() }
        function onMapReadyChanged() { fieldCanvas.requestPaint() }
    }
    Timer {
        interval: 30000
        running: root.visible
        repeat: true
        onTriggered: root.now = Date.now()/1000
    }
    Timer {
        interval: 80
        running: root.visible && root.animated && root.validCount > 0
        repeat: true
        onTriggered: fieldCanvas.requestPaint()
    }

    Canvas {
        id: fieldCanvas
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (!root.visible || root.values.length !== 25 || !root.mapView.mapReady)
                return
            // Screen samples are inverse-projected for rotated and zoomed maps.
            // Limit density and use short, transparent strokes to preserve aviation symbols.
            const step = Math.max(50, Math.ceil(Math.sqrt(width*height/320)))
            const phase = Date.now()/1000
            for (let y = step/2; y < height; y += step) {
                for (let x = step/2; x < width; x += step) {
                    const c = root.mapView.toCoordinate(Qt.point(x,y), false)
                    const w = WindMath.sample(root.forecastData, root.values, c.latitude, c.longitude)
                    if (!w) continue
                    const p = WindMath.polar(w)
                    ctx.strokeStyle = WindMath.color(p.speed)
                    ctx.fillStyle = ctx.strokeStyle
                    ctx.globalAlpha = 0.74
                    ctx.lineWidth = 2.4
                    if (p.speed < 0.5) {
                        ctx.beginPath()
                        ctx.arc(x,y,2,0,Math.PI*2)
                        ctx.fill()
                        continue
                    }
                    const end = root.mapView.fromCoordinate(c.atDistanceAndAzimuth(1000,(p.direction+180)%360), false)
                    const length = Math.hypot(end.x-x,end.y-y)
                    if (!(length > 0) || !isFinite(length)) continue
                    const dx = (end.x-x)/length, dy = (end.y-y)/length
                    const motion = root.animated ? ((phase*(0.6+p.speed/25)+x*0.017+y*0.023)%1-0.5)*step*0.6 : 0
                    const sx = x+dx*motion, sy = y+dy*motion
                    const extent = Math.min(step*0.30, 7+p.speed*0.28)
                    const tx = sx+dx*extent, ty = sy+dy*extent
                    ctx.beginPath()
                    ctx.moveTo(sx-dx*extent,sy-dy*extent)
                    ctx.lineTo(tx,ty)
                    if (!root.animated) {
                        ctx.moveTo(tx-dx*6-dy*4,ty-dy*6+dx*4)
                        ctx.lineTo(tx,ty)
                        ctx.lineTo(tx-dx*6+dy*4,ty-dy*6-dx*4)
                    }
                    ctx.stroke()
                }
            }
            ctx.globalAlpha = 1
        }
    }
}
