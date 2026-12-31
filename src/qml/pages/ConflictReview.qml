// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "../items"
import "RouteProfile.js" as RP
import "RouteConflicts.js" as RC

ColumnLayout {
    id: review
    required property bool pageActive
    required property bool profileLoaded
    required property real sampledWidth
    required property var routeData
    required property var samples
    required property var plan
    required property var manualObstacles
    required property var qnh
    property var groundEndpoints: []
    readonly property var dataset: Global.liveObstacleDataset
    property string importStatus: ""
    property var prepared: null
    property var hitBuffer: []
    property var counts: ({terrain:0,airspace:0,obstacle:0,unknown:0,ground:0})
    property var result: null
    property bool running: false
    property int cursor: 0
    property string checkStatus: ""
    readonly property bool requested: enableCheck.checked
    readonly property real widthNM: RP.number(widthField.text)
    readonly property real margin: RP.number(marginField.text)
    readonly property bool widthValid: Number.isFinite(widthNM)&&widthNM>=0.1&&widthNM<=5
    readonly property bool marginValid: Number.isFinite(margin)&&margin>=0&&margin<=5000
    readonly property real requestedWidth: requested&&widthValid?widthNM:0
    readonly property real flightDay: RC.day(dayField.text)
    readonly property string dateStatus: RC.validity(dataset,flightDay)
    readonly property bool ready: pageActive&&requested&&profileLoaded&&widthValid&&marginValid&&
        Math.abs(sampledWidth-widthNM)<1e-8&&plan.length>0&&Number.isFinite(flightDay)

    function invalidate(){
        running=false;result=null;hitBuffer=[];prepared=null;cursor=0
        checkStatus=""
    }
    onProfileLoadedChanged: invalidate()
    onPlanChanged: invalidate()
    onGroundEndpointsChanged: invalidate()
    onRouteDataChanged: invalidate()
    onManualObstaclesChanged: invalidate()
    onMarginChanged: invalidate()
    onRequestedWidthChanged: invalidate()
    onFlightDayChanged: invalidate()
    onDatasetChanged: invalidate()
    onPageActiveChanged: if(!pageActive&&running)invalidate()

    function append(hits){
        for(let h of hits){
            counts[h.kind]++
            if(h.kind==="ground")continue
            if(hitBuffer.length<10000)hitBuffer.push(h)
        }
    }
    function finish(){
        let summary=RC.summarize(hitBuffer,40)
        result={items:summary.items,count:summary.count,observations:Object.assign({},counts),
            truncated:counts.terrain+counts.airspace+counts.obstacle+counts.unknown>10000||summary.count>40}
        running=false;prepared=null;hitBuffer=[]
        checkStatus=""
    }
    function start(){
        invalidate()
        if(!ready)return
        prepared=RC.prepareRoute(routeData)
        if(!prepared){checkStatus=qsTr("Routengeometrie nicht auswertbar; keine Konfliktprüfung möglich.");return}
        counts={terrain:0,airspace:0,obstacle:0,unknown:0,ground:0}
        for(let s of samples){
            let points=s.checks||[]
            if(points.length!==5)append([{kind:"unknown",name:qsTr("Korridorstichproben fehlen"),start:s.distance,end:s.distance}])
            for(let i=0;i<points.length;i++){
                let c=points[i]
                let spaces=c.spaces.map(a=>({name:a.name+" · "+a.category,band:RP.band(a,c.terrain,qnh)}))
                append(RC.stationHits(s.distance,c.terrain,spaces,c.known,plan,margin,i===0?groundEndpoints:[]))
            }
        }
        append(RC.manualHits(manualObstacles,plan,margin))
        if(dataset&&dataset.points.length){running=true;checkStatus=qsTr("Importierte Hindernispunkte werden geprüft …")}
        else finish()
    }
    Timer {
        interval: 16
        repeat: true
        running: review.running && review.pageActive
        onTriggered: {
            // Bound synchronous work even on long routes. Retain all counters.
            let stop=Math.min(review.dataset.points.length,review.cursor+Math.max(1,Math.floor(8000/review.prepared.length)))
            while(review.cursor<stop){
                review.append(RC.obstacleHits(review.dataset.points[review.cursor++],review.prepared,
                    review.widthNM,review.plan,review.margin))
            }
            if(review.cursor>=review.dataset.points.length)review.finish()
        }
    }
    ObstacleFile { id: reader }
    Dialogs.FileDialog {
        id: picker
        title: qsTr("Lokale Hindernisdatei wählen")
        nameFilters: [qsTr("Enroute-Hindernisse (*.json)"),qsTr("Alle Dateien (*)")]
        fileMode: Dialogs.FileDialog.OpenFile
        onAccepted: {
            Global.liveObstacleDataset=null
            let loaded=reader.read(selectedFile)
            if(loaded.error){review.importStatus=loaded.error;return}
            let parsed=RC.parseDataset(loaded.text)
            if(parsed.error){review.importStatus=parsed.error;return}
            Global.liveObstacleDataset=parsed
            review.importStatus=qsTr("Datei eingelesen (Herkunft nicht authentifiziert).")
        }
    }

    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; font.bold: true; font.pixelSize: 20; text: qsTr("Vorausschauende Streckenprüfung (Beta)") }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: qsTr("Nur Flugplanung entlang der berechneten Route, keine Live-Warnung oder Freigabe. Gelände und Lufträume werden an fünf seitlichen Punkten je Station abgetastet; schmale Objekte und Lufträume können zwischen Stichproben liegen. Die ersten/letzten 100 m der Mittellinie am erkannten Start-/Zielflugplatz sind von der Geländefreiheitsprüfung ausgenommen; Hindernisse, Lufträume und seitliche Stichproben bleiben geprüft.")
    }
    CheckBox { id: enableCheck; Layout.fillWidth: true; text: qsTr("Korridorprüfung aktivieren") }
    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested; text: qsTr("Seitlicher Abstand je Seite (NM) und eigener vertikaler Prüfabstand (ft). Keine rechtlichen oder empfohlenen Mindestabstände.") }
    RowLayout {
        Layout.fillWidth: true; visible: review.requested
        TextField { id: widthField; text: "1"; Layout.fillWidth: true; placeholderText: qsTr("Halbbreite NM"); inputMethodHints: Qt.ImhFormattedNumbersOnly }
        TextField { id: marginField; Layout.fillWidth: true; placeholderText: qsTr("Prüfabstand ft"); inputMethodHints: Qt.ImhFormattedNumbersOnly }
    }
    TextField { id: dayField; Layout.fillWidth: true; visible: review.requested; text: new Date().toISOString().slice(0,10); placeholderText: qsTr("Flugdatum UTC JJJJ-MM-TT") }
    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested; text: qsTr("Flugdatum UTC: für den angegebenen Gültigkeitszeitraum der Hindernisdatei.") }
    CheckBox {
        id: licenseCheck
        checked: !!Global.liveObstacleDataset
        Layout.fillWidth: true; visible: review.requested
        text: qsTr("Lokale Nutzung erlaubt")
        onCheckedChanged: if(!checked){Global.liveObstacleDataset=null;review.importStatus=""}
    }
    Button {
        Layout.fillWidth: true; visible: review.requested
        enabled: licenseCheck.checked&&!review.running
        text: qsTr("Hindernisdatei importieren (JSON)")
        onClicked: picker.open()
    }
    Button { Layout.fillWidth: true; visible: review.requested&&!!review.dataset; text: qsTr("Datei aus Sitzung entfernen"); onClicked: {Global.liveObstacleDataset=null;review.importStatus=""} }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested&&review.importStatus.length>0
        text: review.importStatus
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested
        text: review.dataset
          ? qsTr("%1 · %2 Punkte · %3 ausgeschlossen\nAusgabe: %4 · Gebiet: %5\nGültig: %6 bis %7 (UTC) · %8\nLizenzangabe: %9").arg(review.dataset.source).arg(review.dataset.points.length).arg(review.dataset.excluded).arg(review.dataset.edition).arg(review.dataset.coverage).arg(review.dataset.validFrom).arg(review.dataset.validThrough).arg(review.dateStatus==="inDates"?qsTr("Flugdatum im angegebenen Zeitraum"):qsTr("Flugdatum außerhalb des angegebenen Zeitraums!")).arg(review.dataset.license)
          : qsTr("Keine importierte Hindernisdatei. Hindernisabdeckung unbekannt.")
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested
        text: qsTr("Nur Punktgeometrien mit Oberkante ft MSL. Leitungen, Seilbahnen, Flächen und unbekannte Höhen fehlen gegebenenfalls. Auch in der Gültigkeitszeit keine bestätigte Vollständigkeit; NOTAM und amtliche Unterlagen separat prüfen.")
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested&&!review.ready
        text: qsTr("Für die Prüfung: gültige Halbbreite (0,1–5 NM), Prüfabstand (0–5000 ft), Flugdatum, QNH und bestätigte Höhenfluglinie. Nach Änderung der Halbbreite Streckenprofil neu laden.")
    }
    Button {
        Layout.fillWidth: true; visible: review.requested
        enabled: review.ready&&!review.running
        text: review.running?qsTr("Hindernisse prüfen: %1/%2").arg(review.cursor).arg(review.dataset.points.length):qsTr("Geometrische Konflikte prüfen")
        onClicked: review.start()
    }
    Button { Layout.fillWidth: true; visible: review.running; text: qsTr("Prüfung abbrechen"); onClicked: review.invalidate() }
    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.checkStatus.length>0; text: review.checkStatus }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested&&!!review.result
        text: review.result?qsTr("Beobachtungen: Gelände %1 · Hindernisse %2 · Luftraum %3 · unbekannt %4. Geländestichproben im 100-m-Flugplatzbereich ausgenommen: %5. Mehrfachzählungen möglich. Null Beobachtungen ist keine Entwarnung.").arg(review.result.observations.terrain).arg(review.result.observations.obstacle).arg(review.result.observations.airspace).arg(review.result.observations.unknown).arg(review.result.observations.ground):""
        font.bold: true
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: review.requested&&!!review.result&&review.result.truncated
        text: qsTr("Liste begrenzt; weitere Beobachtungen vorhanden.")
    }
    Repeater {
        model: review.requested&&review.result?review.result.items:[]
        delegate: Label {
            required property var modelData
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: (modelData.kind==="terrain"?qsTr("Gelände"):modelData.kind==="obstacle"?qsTr("Hindernis"):modelData.kind==="airspace"?qsTr("Luftraum (inklusive E/G, Aktivierung/Freigabe ungeprüft)"):qsTr("Unbekannt"))+
                " · "+modelData.name+" · "+modelData.start.toFixed(2)+"–"+modelData.end.toFixed(2)+" NM"+
                (Number.isFinite(modelData.separation)?qsTr(" · rechnerischer Abstand %1 ft").arg(Math.round(modelData.separation)):"")
        }
    }
}

