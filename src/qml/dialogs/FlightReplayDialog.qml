// SPDX-License-Identifier: GPL-3.0-or-later
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts

Dialog {
    id: replay
    title: qsTr("Flugweg-Wiedergabe")
    modal: true
    anchors.centerIn: parent
    width: Math.min(parent.width - 24, 680)
    standardButtons: Dialog.Close

    property var points: []
    property real elapsed: 0
    property bool playing: false
    readonly property real duration: points.length > 1 ? points[points.length - 1].seconds : 0
    readonly property int index: indexAt(elapsed)
    readonly property var point: index >= 0 ? points[index] : null
    readonly property bool inGap: index >= 0 && index + 1 < points.length
                                 && points[index + 1].gap && elapsed > points[index].seconds
    property var projection: ({minX: 0, maxX: 0, minY: 0, maxY: 0, cosLat: 1})

    function indexAt(seconds) {
        if (points.length === 0)
            return -1
        let lo = 0
        let hi = points.length - 1
        while (lo < hi) {
            const mid = Math.floor((lo + hi + 1) / 2)
            if (points[mid].seconds <= seconds)
                lo = mid
            else
                hi = mid - 1
        }
        return lo
    }

    function prepare(newPoints) {
        playing = false
        points = newPoints
        elapsed = 0
        let minX = points[0].x
        let maxX = minX
        let minY = points[0].latitude
        let maxY = minY
        for (const p of points) {
            minX = Math.min(minX, p.x)
            maxX = Math.max(maxX, p.x)
            minY = Math.min(minY, p.latitude)
            maxY = Math.max(maxY, p.latitude)
        }
        projection = {minX: minX, maxX: maxX, minY: minY, maxY: maxY,
                      cosLat: Math.max(0.001, Math.cos((minY + maxY) * Math.PI / 360))}
        open()
        trace.requestPaint()
    }

    function timeText(value) {
        const sec = Math.max(0, Math.floor(value))
        const h = Math.floor(sec / 3600)
        const m = Math.floor(sec / 60) % 60
        const s = sec % 60
        return h + ":" + ("0" + m).slice(-2) + ":" + ("0" + s).slice(-2)
    }

    onClosed: {
        playing = false
        points = []
    }
    onIndexChanged: trace.requestPaint()
    onInGapChanged: trace.requestPaint()

    Timer {
        interval: 200
        repeat: true
        running: replay.playing && replay.visible
        onTriggered: {
            replay.elapsed = Math.min(replay.duration,
                                      replay.elapsed + Number(rate.currentValue) * interval / 1000)
            if (replay.elapsed >= replay.duration)
                replay.playing = false
        }
    }

    contentItem: ColumnLayout {
        spacing: 8

        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Schematischer GPS-Verlauf (keine Navigationskarte).")
        }

        Canvas {
            id: trace
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(280, Math.max(110, replay.parent.height * 0.26))
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                if (replay.points.length === 0)
                    return
                const pr = replay.projection
                const dx = (pr.maxX - pr.minX) * pr.cosLat
                const dy = pr.maxY - pr.minY
                const pad = 14
                const scale = Math.min(Math.max(1, width - 2*pad) / Math.max(0.000001, dx),
                                       Math.max(1, height - 2*pad) / Math.max(0.000001, dy))
                const x = p => width/2 + (p.x - (pr.minX + pr.maxX)/2) * pr.cosLat * scale
                const y = p => height/2 - (p.latitude - (pr.minY + pr.maxY)/2) * scale
                ctx.lineWidth = 2
                ctx.strokeStyle = "#2196f3"
                ctx.beginPath()
                for (let i = 0; i < replay.points.length; ++i) {
                    const p = replay.points[i]
                    if (i === 0 || p.gap)
                        ctx.moveTo(x(p), y(p))
                    else
                        ctx.lineTo(x(p), y(p))
                }
                ctx.stroke()
                if (replay.point && !replay.inGap) {
                    ctx.beginPath()
                    ctx.arc(x(replay.point), y(replay.point), 6, 0, 2*Math.PI)
                    ctx.fillStyle = "#ef5350"
                    ctx.fill()
                }
            }
        }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: replay.timeText(replay.elapsed) + " / " + replay.timeText(replay.duration)
            font.bold: true
        }

        Slider {
            Layout.fillWidth: true
            from: 0
            to: Math.max(1, replay.duration)
            value: replay.elapsed
            enabled: replay.duration > 0
            onMoved: replay.elapsed = Math.min(value, replay.duration)
        }

        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: replay.inGap ? qsTr("GPS-Aufzeichnung unterbrochen")
                  : replay.point ? (replay.point.utc.replace("T", " ").replace("Z", " UTC")
                                    + "\n" + (typeof replay.point.altitude === "number"
                                            ? qsTr("Höhe: %1 m MSL").arg(Math.round(replay.point.altitude))
                                            : qsTr("Höhe unbekannt")))
                                 : ""
        }

        RowLayout {
            Layout.fillWidth: true
            Button {
                text: replay.playing ? qsTr("Pause") : qsTr("Start")
                enabled: replay.duration > 0
                onClicked: {
                    if (replay.elapsed >= replay.duration)
                        replay.elapsed = 0
                    replay.playing = !replay.playing
                }
            }
            Button {
                text: qsTr("Neustart")
                onClicked: {
                    replay.playing = false
                    replay.elapsed = 0
                }
            }
            ComboBox {
                id: rate
                Layout.fillWidth: true
                model: [1, 5, 15, 60]
                currentIndex: 2
                delegate: ItemDelegate {
                    required property var modelData
                    width: rate.width
                    text: modelData + "×"
                }
                displayText: currentValue + "×"
            }
        }
    }
}
