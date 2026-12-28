// SPDX-License-Identifier: GPL-3.0-or-later
import QtPositioning
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "RouteProfile.js" as RP

ColumnLayout {
    id: view
    required property var routeData
    required property var verticalResult
    property real commonHeight: NaN
    property var legHeights: ({})
    property real suggestedQnh: NaN
    property string manualQnh: ""
    property bool manualQnhEdited: false
    property bool active: false
    property var samples: []
    property var queue: []
    property var obstacles: []
    property var notices: []
    property int cursor: 0
    property bool loaded: false
    property bool showInfoSpaces: true
    property real sampledWidth: 0
    readonly property real requestWidth: conflict.requestedWidth
    onRequestWidthChanged: if(loaded||queue.length)clear(qsTr("Korridor geändert – Profil neu laden."))
    property string status: ""
    readonly property real total: routeData ? routeData.reduce((a,l)=>a+l.distance,0) : 0
    readonly property var qnh: manualQnhEdited?RP.number(manualQnh):suggestedQnh
    readonly property bool qnhValid: Number.isFinite(qnh)&&qnh>=800&&qnh<=1100
    readonly property var planned: {
        if(!verticalResult||!verticalResult.ready||!qnhValid)return []
        return verticalResult.profile.map(p=>({start:p.startNM,end:p.endNM,
            a:RP.pressureToMSL(p.startPressure,qnh),b:RP.pressureToMSL(p.endPressure,qnh)}))
    }
    readonly property var levelDraft: planned.length?[]:RP.planningLevels(routeData,commonHeight,legHeights)
    readonly property var airspaceList: {
        let map={}
        for(let s of samples)for(let a of s.spaces){
            let k=JSON.stringify([a.name,a.category,a.lower,a.upper,a.min,a.max])
            if(!map[k])map[k]={category:a.category,label:a.name+" · "+a.lower+(a.min?" / min "+a.min:"")+" – "+a.upper+(a.max?" / max "+a.max:""),unknown:false}
            if(!RP.band(a,s.terrain,qnh))map[k].unknown=true
        }
        return Object.keys(map).map(k=>map[k])
    }
    function clear(message) {
        queue=[];cursor=0;samples=[];notices=[];loaded=false;status=message||""
    }
    onRouteDataChanged: { clear(qsTr("Route geändert – Profil neu laden."));obstacles=[] }
    onActiveChanged: if(!active&&queue.length)clear(qsTr("Laden unterbrochen."))
    Connections {
        target: GeoMapProvider
        function onTerrainMapTilesChanged(){view.clear(qsTr("Geländedaten geändert – Profil neu laden."))}
        function onGeoJSONChanged(){view.clear(qsTr("Kartendaten geändert – Profil neu laden."))}
    }
    Connections {
        target: NOTAMProvider
        function onLastUpdateChanged(){view.notices=[];if(view.loaded)view.collectNotams()}
    }
    function loadProfile(){
        clear("")
        sampledWidth=requestWidth
        queue=RP.positions(routeData,500)
        if(!queue.length){status=qsTr("Gültige Route mit weniger als 500 Abschnitten erforderlich.");return}
        status=qsTr("Lokale Karten werden abgetastet …")
    }
    function collectNotams(){
        // Only local map reference points; NOTAM text/geometry and elevation are not inferred.
        let result=[]
        try {
            let raw=String(NOTAMProvider.geoJSON)
            if(raw.length>10000000)throw Error("size")
            let features=JSON.parse(raw).features
            if(!Array.isArray(features))throw Error("features")
            for(let f of features){
                if(!f.properties||f.properties.CAT!=="NOTAM-OBST"||!f.geometry||f.geometry.type!=="Point")continue
                let c=f.geometry.coordinates
                if(!Array.isArray(c)||!Number.isFinite(c[0])||!Number.isFinite(c[1]))continue
                let pos=QtPositioning.coordinate(c[1],c[0]),nearest=null,best=3704
                if(!pos.isValid)continue
                for(let s of samples){if(!s.coordinate.isValid)continue;let d=pos.distanceTo(s.coordinate);if(d<best){best=d;nearest=s}}
                if(nearest)result.push(nearest.distance)
                if(result.length>=100)break
            }
        } catch(e) { result=[] }
        notices=result
    }
    function readPoint(c){
        let terrain=NaN,spaces=[],known=false
        if(c.isValid){
            try{terrain=GeoMapProvider.terrainElevationAMSL(c).toFeet()}catch(e){}
            try{
                for(let a of GeoMapProvider.airspacesAtPosition(c)){
                    if(a.isValid)spaces.push({name:String(a.name),category:String(a.CAT),lower:String(a.lowerBound),
                        upper:String(a.upperBound),min:String(a.lowerBoundMin),max:String(a.upperBoundMax)})
                }
                known=true
            }catch(e){}
        }
        return {terrain:terrain,spaces:spaces,known:known}
    }
    Timer {
        interval: 16
        repeat: true
        running: view.active && view.queue.length>0
        onTriggered: {
            let chunk=[]
            for(let i=0;i<(view.sampledWidth>0?1:4)&&view.cursor<view.queue.length;i++,view.cursor++){
                let p=view.queue[view.cursor],l=view.routeData[p.index]
                let c=l.a.isValid&&l.b.isValid?l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)*p.fraction,l.a.azimuthTo(l.b)):QtPositioning.coordinate()
                let center=view.readPoint(c),checks=[]
                if(view.sampledWidth>0){
                    checks.push(center)
                    // Local forward bearing on the great-circle leg, reverse at destination.
                    let bearing=c.isValid?(p.fraction<1-1e-8?c.azimuthTo(l.b): (c.azimuthTo(l.a)+180)%360):NaN
                    for(let offset of [-1,-0.5,0.5,1]){
                        let side=c.isValid&&Number.isFinite(bearing)
                           ?c.atDistanceAndAzimuth(Math.abs(offset)*view.sampledWidth*1852,(bearing+(offset<0?270:90))%360)
                           :QtPositioning.coordinate()
                        checks.push(view.readPoint(side))
                    }
                }
                chunk.push({distance:p.distance,coordinate:c,terrain:center.terrain,spaces:center.spaces,known:center.known,checks:checks})
            }
            view.samples=view.samples.concat(chunk)
            if(view.cursor>=view.queue.length){
                view.queue=[];view.loaded=true;view.collectNotams()
                let gaps=view.samples.filter(s=>!Number.isFinite(s.terrain)).length
                let maxGap=0
                for(let j=1;j<view.samples.length;j++)maxGap=Math.max(maxGap,view.samples[j].distance-view.samples[j-1].distance)
                view.status=qsTr("%1 Stützpunkte, Abstand max. %2 NM, %3 ohne Geländehöhe.").arg(view.samples.length).arg(maxGap.toFixed(2)).arg(gaps)
                if(view.samples.some(s=>!s.known))view.status+=" "+qsTr("Luftraumabfrage teilweise fehlgeschlagen.")
            }
        }
    }

    Label { Layout.fillWidth: true; text: qsTr("Vertikales Streckenprofil"); font.pixelSize: 20; font.bold: true; topPadding: 12 }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: qsTr("Orientierung aus installierten Karten. Nur Stichproben auf der Routenmittellinie; keine Hindernisfreiheit, Luftraumfreigabe oder garantierte Geländefreiheit.")
    }
    TextField {
        id: qnhField
        Layout.fillWidth: true
        placeholderText: qsTr("QNH für Route (hPa, optional)")
        text: view.manualQnhEdited?view.manualQnh:(Number.isFinite(view.suggestedQnh)?String(Math.round(view.suggestedQnh)):"")
        onTextEdited:{const value=text;view.manualQnh=value;view.manualQnhEdited=true}
        inputMethodHints: Qt.ImhFormattedNumbersOnly
    }
    Button {
        visible:view.manualQnhEdited&&Number.isFinite(view.suggestedQnh)
        Layout.fillWidth:true
        text:qsTr("Planungs-QNH übernehmen")
        onClicked:{view.manualQnhEdited=false;view.manualQnh=""}
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: !view.qnhValid ? qsTr("Ohne gültiges QNH keine Druckhöhen- oder FL-Darstellung.")
              : qsTr("Fluglinie und FL-Grenzen: ISA/QNH-Näherung, keine wahre geometrische Höhe. Temperatur- und Druckänderungen nicht berücksichtigt.")
    }
    ConflictReview {
        id: conflict
        Layout.fillWidth: true
        pageActive: view.active
        profileLoaded: view.loaded
        sampledWidth: view.sampledWidth
        routeData: view.routeData
        samples: view.samples
        plan: view.planned
        manualObstacles: view.obstacles
        qnh: view.qnh
    }
    Button {
        Layout.fillWidth: true
        text: view.queue.length?qsTr("Profil laden (%1/%2)").arg(view.cursor).arg(view.queue.length):qsTr("Streckenprofil laden / aktualisieren")
        enabled: view.active&&view.queue.length===0&&view.routeData.length>0
        onClicked: view.loadProfile()
    }
    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: view.status; visible: text.length>0 }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: view.planned.length?qsTr("Fluglinie: Steig-, Reise- und Sinkflug aus der Höhenleistungsplanung.")
             : view.levelDraft.length?qsTr("Gestrichelt: gewählte Reiseflughöhen MSL, keine berechnete Flugbahn. Korridorprüfung benötigt vollständige Flugphasen."):qsTr("Fluglinie fehlt: Reiseflughöhe wählen oder Höhenflugphasen und QNH ergänzen.")
    }
    CheckBox { Layout.fillWidth:true; visible:view.loaded; text:qsTr("FIR/FIS im Diagramm anzeigen"); checked:view.showInfoSpaces; onToggled:view.showInfoSpaces=checked }
    Canvas {
        id: chart
        Layout.fillWidth: true
        Layout.preferredHeight: 340
        visible: view.loaded
        property var sampleData: view.samples
        property bool showInfoSpaces: view.showInfoSpaces
        onShowInfoSpacesChanged: requestPaint()
        onHeightChanged: requestPaint()
        onAvailableChanged: if(available)requestPaint()
        property var planData: view.planned
        property var draftData: view.levelDraft
        onDraftDataChanged: requestPaint()
        property var obstacleData: view.obstacles
        property var notamData: view.notices
        property var conflictResult: conflict.result
        onConflictResultChanged: requestPaint()
        property var markers: view.verticalResult&&view.verticalResult.ready?view.verticalResult.markers:[]
        property real pressure: view.qnh
        onSampleDataChanged: requestPaint()
        onPlanDataChanged: requestPaint()
        onObstacleDataChanged: requestPaint()
        onNotamDataChanged: requestPaint()
        onMarkersChanged: requestPaint()
        onPressureChanged: requestPaint()
        onWidthChanged: requestPaint()
        onVisibleChanged: requestPaint()
        onPaint: {
            let ctx=getContext("2d");ctx.reset()
            ctx.fillStyle="#f8fafc";ctx.fillRect(0,0,width,height)
            if(!view.loaded||width<100||view.total<=0)return
            let L=52,R=width-12,T=26,B=height-60,low=0,high=2000
            for(let s of sampleData)if(Number.isFinite(s.terrain)){low=Math.min(low,s.terrain);high=Math.max(high,s.terrain+1000)}
            for(let p of planData.concat(draftData))if(Number.isFinite(p.a)&&Number.isFinite(p.b)){low=Math.min(low,p.a,p.b);high=Math.max(high,p.a+1000,p.b+1000)}
            for(let o of obstacleData){low=Math.min(low,o.height);high=Math.max(high,o.height+500)}
            low=Math.floor(low/1000)*1000;high=Math.ceil(high/1000)*1000
            let x=d=>L+d/view.total*(R-L), y=h=>B-(h-low)/(high-low)*(B-T)
            ctx.font="11px sans-serif";ctx.textAlign="right"
            for(let j=0;j<=4;j++){
                let h=low+(high-low)*j/4,yy=y(h)
                ctx.fillStyle="#334155";ctx.fillText(Math.round(h),L-5,yy+4)
                ctx.strokeStyle="#cbd5e1";ctx.beginPath();ctx.moveTo(L,yy);ctx.lineTo(R,yy);ctx.stroke()
            }
            ctx.textAlign="left";ctx.fillStyle="#334155";ctx.fillText("ft MSL*",4,13)
            ctx.save();ctx.beginPath();ctx.rect(L,T,R-L,B-T);ctx.clip()
            let placed=[], seen={}
            for(let i=0;i<sampleData.length;i++){
                let s=sampleData[i],a=i===0?s.distance:(s.distance+sampleData[i-1].distance)/2,
                    b=i===sampleData.length-1?s.distance:(s.distance+sampleData[i+1].distance)/2
                for(let air of s.spaces){
                    let band=RP.band(air,s.terrain,pressure)
                    if(!band)continue
                    let upper=Math.min(high,band.hi),lower=Math.max(low,band.lo)
                    if(upper<=lower)continue
                    const style=RP.displayStyle(air.category)
                    if(style.info&&!showInfoSpaces)continue
                    ctx.fillStyle=style.fill
                    ctx.fillRect(x(a),y(upper),x(b)-x(a),y(lower)-y(upper))
                    ctx.strokeStyle=style.line;ctx.lineWidth=.8
                    ctx.beginPath();ctx.moveTo(x(a),y(lower));ctx.lineTo(x(b),y(lower));ctx.stroke()
                    if(band.hi<=high){ctx.beginPath();ctx.moveTo(x(a),y(upper));ctx.lineTo(x(b),y(upper));ctx.stroke()}
                    const key=JSON.stringify([air.name,air.category,air.lower,air.upper])
                    if(!seen[key]){
                        const label=String(air.name).slice(0,22)+" · "+air.lower
                        const tx=x(a)+3,ty=Math.max(T+12,y(lower)-4),tw=ctx.measureText(label).width+5
                        if(tx+tw<R&&!placed.some(p=>tx<p.x+p.w&&tx+tw>p.x&&Math.abs(ty-p.y)<13)){
                            placed.push({x:tx,y:ty,w:tw,label:label,line:style.line});seen[key]=true
                        }
                    }
                }
                if(!Number.isFinite(s.terrain)){
                    ctx.fillStyle="#94a3b8";ctx.fillRect(x(a),B-8,x(b)-x(a),8)
                }
                if(i>0&&Number.isFinite(s.terrain)&&Number.isFinite(sampleData[i-1].terrain)){
                    let prev=sampleData[i-1]
                    ctx.fillStyle="#a17c50";ctx.beginPath();ctx.moveTo(x(prev.distance),B);ctx.lineTo(x(prev.distance),y(prev.terrain))
                    ctx.lineTo(x(s.distance),y(s.terrain));ctx.lineTo(x(s.distance),B);ctx.closePath();ctx.fill()
                }
            }
            ctx.font="10px sans-serif"
            for(let p of placed){ctx.fillStyle="rgba(248,250,252,0.90)";ctx.fillRect(p.x,p.y-10,p.w,13);ctx.fillStyle=p.line;ctx.fillText(p.label,p.x+2,p.y)}
            ctx.strokeStyle="#0e7490";ctx.lineWidth=2.5
            for(let p of planData)if(Number.isFinite(p.a)&&Number.isFinite(p.b)){
                ctx.beginPath();ctx.moveTo(x(p.start),y(p.a));ctx.lineTo(x(p.end),y(p.b));ctx.stroke()
            }
            // Dashed segments separately show selected MSL levels; do not
            // pass them to ConflictReview as a calculated trajectory.
            ctx.strokeStyle="#0e7490";ctx.lineWidth=2
            for(let p of draftData){
                const x0=x(p.start),x1=x(p.end),yy=y(p.a)
                for(let pos=x0;pos<x1;pos+=10){
                    ctx.beginPath();ctx.moveTo(pos,yy);ctx.lineTo(Math.min(pos+6,x1),yy);ctx.stroke()
                }
            }
            ctx.strokeStyle="#b91c1c";ctx.fillStyle="#b91c1c";ctx.lineWidth=2
            for(let o of obstacleData){
                ctx.beginPath();ctx.moveTo(x(o.distance)-4,y(o.height)+4);ctx.lineTo(x(o.distance),y(o.height)-4);ctx.lineTo(x(o.distance)+4,y(o.height)+4);ctx.closePath();ctx.fill()
            }
            ctx.strokeStyle="#475569";ctx.lineWidth=1;ctx.font="10px sans-serif"
            for(let m of markers){
                ctx.beginPath();ctx.moveTo(x(m.distance),T);ctx.lineTo(x(m.distance),B);ctx.stroke()
                ctx.fillStyle="#334155";ctx.fillText(m.name,Math.min(x(m.distance)+2,R-22),T+10)
            }
            ctx.restore()
            if(conflictResult)for(let h of conflictResult.items){
                ctx.fillStyle=h.kind==="unknown"?"#a16207":"#b91c1c"
                ctx.fillRect(x(h.start)-1,T,Math.max(3,x(h.end)-x(h.start)),4)
            }
            ctx.fillStyle="#c2410c"
            for(let d of notamData)ctx.fillRect(x(d)-1,B+2,3,7)
            ctx.textAlign="center";ctx.fillStyle="#334155"
            for(let j=0;j<=4;j++)ctx.fillText((view.total*j/4).toFixed(1),x(view.total*j/4),B+22)
            let last=-100
            for(let wp of RP.waypointStations(view.routeData)){
                const xx=x(wp.distance),label=String(wp.name).slice(0,16),w=ctx.measureText(label).width
                ctx.strokeStyle="#334155";ctx.beginPath();ctx.moveTo(xx,B);ctx.lineTo(xx,B+6);ctx.stroke()
                const tx=Math.max(L+w/2,Math.min(R-w/2,xx))
                if(tx-w/2>last+4){ctx.fillText(label,tx,B+39);last=tx+w/2}
            }
            ctx.textAlign="right";ctx.fillText("NM",R,height-4)
        }
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: view.loaded
        text: qsTr("Braun Gelände · Luftraumkategorien: farbige Grenzlinien (Liste unten) · Türkis Fluglinie · Rot Dreieck manuelles Hindernis · Grau am Fuß fehlende Geländedaten · Orange am Fuß Hindernis-NOTAM-Bezugspunkt · Am oberen Rand Stichproben-Konflikthinweise (sichtbare Listeneinträge). *Fluglinie/FL nur QNH-Näherung.")
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: view.loaded
        text: qsTr("Luftraumgrenzen (aus Stichproben; Aktivierung nicht geprüft, obere Grenzen eventuell abgeschnitten):")
        font.bold: true
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap
        visible: view.loaded&&view.airspaceList.length===0
        text: qsTr("Keine Lufträume in den Stichproben gefunden; Kartenabdeckung und Vollständigkeit nicht nachgewiesen.")
    }
    Repeater {
        model: view.loaded?view.airspaceList:[]
        delegate: Label {
            required property var modelData
            Layout.fillWidth: true; wrapMode: Text.Wrap
            color:RP.displayStyle(modelData.category).line
            text: modelData.label+(modelData.unknown?qsTr(" – teilweise nicht darstellbar"):"")
        }
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: view.loaded
        text: qsTr("%1 lokale Hindernis-NOTAM-Bezugspunkte (max. 100, innerhalb ca. 2 NM einer Stichprobe); Höhe unbekannt. Keine vollständige Hindernisdatenbank. NOTAM-Text separat prüfen.").arg(view.notices.length)
    }
    Label {
        Layout.fillWidth: true; wrapMode: Text.Wrap; visible: view.loaded
        text: qsTr("Geprüftes Hindernis manuell ergänzen (nur für diese Route/Sitzung)")
        font.bold: true
    }
    TextField { id: obstacleName; Layout.fillWidth: true; visible: view.loaded; placeholderText: qsTr("Name / Quelle") }
    RowLayout {
        Layout.fillWidth: true; visible: view.loaded
        TextField { id: obstacleNM; Layout.fillWidth: true; placeholderText: qsTr("NM ab Start"); inputMethodHints: Qt.ImhFormattedNumbersOnly }
        TextField { id: obstacleFT; Layout.fillWidth: true; placeholderText: qsTr("Oberkante ft MSL"); inputMethodHints: Qt.ImhFormattedNumbersOnly }
    }
    Button {
        Layout.fillWidth: true; visible: view.loaded; text: qsTr("Hindernis hinzufügen")
        enabled: view.obstacles.length<100&&!!RP.obstacle(obstacleNM.text,obstacleFT.text,view.total,obstacleName.text)
        onClicked: {
            view.obstacles=view.obstacles.concat([RP.obstacle(obstacleNM.text,obstacleFT.text,view.total,obstacleName.text)])
            obstacleName.clear();obstacleNM.clear();obstacleFT.clear()
        }
    }
    Repeater {
        model: view.loaded?view.obstacles:[]
        delegate: RowLayout {
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: modelData.name+" · "+modelData.distance+" NM · "+modelData.height+" ft MSL" }
            Button { text: qsTr("Entfernen"); onClicked: view.obstacles=view.obstacles.filter((o,i)=>i!==index) }
        }
    }
}


