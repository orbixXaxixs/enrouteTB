// SPDX-License-Identifier: GPL-3.0-or-later
import QtPositioning
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import akaflieg_freiburg.enroute
import "../items"
import "FlightSimulationMath.js" as SIM
import "../items/LiveConflictMath.js" as LC
import "RouteProfile.js" as RP
import "RouteConflicts.js" as RC

Page {
    id: page
    title: qsTr("Flugsimulator")
    property var recording: null
    property int cursor: 0
    property bool playing: false
    property bool started: false
    property bool synthetic: false
    property double elapsed: 0
    property double wall: 0
    property var fix: null
    property var tracks: []
    property string message: ""
    property string conflictText: ""
    property var conflictJob: null
    property int gaps: 0
    property double minGps: 0
    property double maxGps: 0
    readonly property var fixes: recording ? recording.fixes : []
    readonly property bool configured: !!recording && Number.isFinite(RP.number(dep.text)) &&
        Number.isFinite(RP.number(arr.text)) && Number.isFinite(RP.number(offset.text)) &&
        RP.number(minSpeed.text)>0 && RP.number(minSpeed.text)<=200 && confirmed.checked
    onVisibleChanged: if(!visible){playing=false;conflictJob=null}

    FlightSimulation { id: detector }
    ObstacleFile { id: reader }
    Dialogs.FileDialog {
        id: picker
        title: qsTr("IGC-Datei lokal wählen")
        nameFilters: [qsTr("IGC-Flugaufzeichnung (*.igc *.IGC)"), qsTr("Alle Dateien (*)")]
        onAccepted: {
            let r=reader.read(selectedFile)
            if(r.error){page.message=r.error;return}
            let d=SIM.parse(r.text)
            if(d.error){page.message=d.error;return}
            page.loadData(d,false)
        }
    }
    function loadData(d,isSynthetic){
        reset()
        recording=d;synthetic=isSynthetic;confirmed.checked=false
        minGps=Infinity;maxGps=-Infinity
        for(let f of d.fixes)if(f.valid){minGps=Math.min(minGps,f.gps);maxGps=Math.max(maxGps,f.gps)}
        dep.text=isSynthetic?"500":""
        arr.text=isSynthetic?"500":""
        offset.text=isSynthetic?"0":""
        groundMap.checked=!isSynthetic
        message=qsTr("%1 Fixes · %2 ungültig · %3 übersprungen · GPS-Höhenreferenz: %4")
            .arg(d.fixes.length).arg(d.invalid).arg(d.malformed).arg(d.datum)
        if(isSynthetic)confirmed.checked=true
        graph.requestPaint()
    }
    function reset(){
        playing=false;started=false;cursor=0;elapsed=0;fix=null;tracks=[];gaps=0
        conflictJob=null;conflictText="";detector.reset()
        graph.requestPaint()
    }
    function start(){
        if(!configured||!fixes.length)return
        if(!started){
            let first=fixes.find(f=>f.valid),last=fixes[fixes.length-1]
            for(let i=fixes.length-1;i>=0;i--)if(fixes[i].valid){last=fixes[i];break}
            detector.configure(QtPositioning.coordinate(first.lat,first.lon,RP.number(dep.text)*0.3048),
                QtPositioning.coordinate(last.lat,last.lon,RP.number(arr.text)*0.3048))
            started=true
        }
        wall=Date.now();playing=true
    }
    function terrainAt(pos){
        if(synthetic)return 500
        if(!groundMap.checked)return NaN
        try{return GeoMapProvider.terrainElevationAMSL(pos).toFeet()}catch(e){return NaN}
    }
    function processOne(){
        let f=fixes[cursor++]
        fix=f
        if(!f.valid){tracks=[];gaps++;return}
        let pos=QtPositioning.coordinate(f.lat,f.lon), altitude=f.gps+RP.number(offset.text)
        if(!Number.isFinite(f.speed))gaps++
        let h=tracks.filter(p=>f.t-p.t<=15000&&p.t<f.t)
        if(Number.isFinite(f.track)&&Number.isFinite(f.speed)&&f.speed>=4)h.push({t:f.t,track:f.track})
        else h=[]
        tracks=h.slice(-16)
        detector.process(new Date(f.t),pos,Number.isFinite(f.speed)?f.speed:NaN,altitude,terrainAt(pos),RP.number(minSpeed.text))
    }
    Timer {
        interval: 30; repeat: true; running: page.playing
        onTriggered: {
            let now=Date.now(),dt=Math.max(0,Math.min(250,now-page.wall))
            page.wall=now;page.elapsed+=dt*Number(rate.currentText.replace("×",""))
            let stop=page.fixes[0].t+page.elapsed,n=0
            while(page.cursor<page.fixes.length&&page.fixes[page.cursor].t<=stop&&n++<100)page.processOne()
            graph.requestPaint()
            if(page.cursor>=page.fixes.length)page.playing=false
        }
    }
    function checkConflict(){
        if(!fix||!fix.valid||!Number.isFinite(fix.speed)||!Number.isFinite(fix.track)||fix.speed<4){
            conflictText=qsTr("Keine gültige bewegte GPS-Position.");return
        }
        playing=false
        let f={position:{latitude:fix.lat,longitude:fix.lon},timestamp:fix.t,speed:fix.speed,track:fix.track,vs:fix.vs,
            gpsAlt:fix.gps+RP.number(offset.text),baroAlt:fix.baro,horizon:Global.liveHorizonSeconds,
            width:Global.liveHorizontalNM,margin:Global.liveVerticalFeet,qnh:RP.number(Global.liveQnhText)}
        let paths=LC.forecast(f,tracks)
        let cats
        try{cats=JSON.parse(Global.liveCategoriesJson)}catch(e){cats=LC.defaultCategories}
        if(!Array.isArray(cats))cats=LC.defaultCategories
        let hits=[],missing=0
        for(let path of paths)for(let p of path){
            let center=QtPositioning.coordinate(p.latitude,p.longitude)
            for(let c of [center,center.atDistanceAndAzimuth(f.width*1852,(p.track+90)%360),
                center.atDistanceAndAzimuth(f.width*1852,(p.track+270)%360)]){
                let ground=terrainAt(c),alt=LC.altitude(f.gpsAlt,f.vs,p.t)
                if(!Number.isFinite(ground)||!Number.isFinite(alt))missing++
                if(Global.liveTerrainEnabled){let a=LC.terrain(ground,alt,NaN,f.margin,p.t);if(a)hits.push(a)}
                if(Global.liveAirspaceEnabled){
                    try{
                        for(let z of GeoMapProvider.airspacesAtPosition(c)){
                            if(!z.isValid||!LC.categoryEnabled(String(z.CAT),cats))continue
                            let a=LC.airspace({id:String(z.conflictID),name:String(z.name),category:String(z.CAT),
                                lower:String(z.lowerBound),upper:String(z.upperBound),min:String(z.lowerBoundMin),max:String(z.upperBoundMax)},
                                ground,f.qnh,LC.altitude(f.baroAlt,f.vs,p.t),f.margin,p.t)
                            if(a)hits.push(a)
                        }
                    }catch(e){missing++}
                }
            }
        }
        let routes=paths.map((path,i)=>{
            let v=i===0?[path[0],path[path.length-1]]:path.filter(p=>p.t<=30||p.t===f.horizon)
            let legs=[]
            for(let j=1;j<v.length;j++){
                let a=QtPositioning.coordinate(v[j-1].latitude,v[j-1].longitude),b=QtPositioning.coordinate(v[j].latitude,v[j].longitude)
                legs.push({a:a,b:b,distance:a.distanceTo(b)/1852})
            }
            return RC.prepareRoute(legs)
        }).filter(r=>!!r)
        conflictJob={f:f,routes:routes,hits:hits,missing:missing,paths:paths.length,at:0,
            dataset:Global.liveObstaclesEnabled?Global.liveObstacleDataset:null,requested:Global.liveObstaclesEnabled}
        conflictText=qsTr("Testprüfung läuft …")
    }
    Timer {
        interval: 25;repeat:true;running: !!page.conflictJob
        onTriggered: {
            let j=page.conflictJob
            if(!j)return
            if(j.dataset){
                let end=Math.min(j.dataset.points.length,j.at+500)
                while(j.at<end){
                    let p=j.dataset.points[j.at++]
                    for(let route of j.routes)for(let e of RC.encounters(p,route,j.f.width)){
                        let t=e.start/j.f.speed*3600
                        let h=Math.min(LC.altitude(j.f.gpsAlt,j.f.vs,t),LC.altitude(j.f.gpsAlt,j.f.vs,e.end/j.f.speed*3600))
                        let a=LC.obstacle(p.id,p.topFtMSL,h,NaN,j.f.margin,t)
                        if(a&&j.hits.length<12000)j.hits.push(a)
                    }
                }
                if(j.at<j.dataset.points.length)return
            }
            let hits=LC.rankAlerts(LC.mergeAlerts(j.hits,2000).items)
            page.conflictText=qsTr("%1 Pfadannahmen · %2 Datenlücken · %3 Hinweise").arg(j.paths).arg(j.missing).arg(hits.length)
                + (j.requested&&!j.dataset?qsTr(" · Hindernisdaten fehlen"):"")
                + "\n"+hits.slice(0,15).map(a=>a.kind+" · "+a.name+" · "+Math.round(a.sec)+" s"+(a.unknown?" · ?":"")).join("\n")
                + "\n"+qsTr("Nur Test; aktuelle Karten, keine historischen Aktivierungen/Bestätigungen. Keine Entwarnung.")
            page.conflictJob=null
        }
    }
    header: PageHeader {
        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left; rightPadding: SafeInsets.right; topPadding: SafeInsets.top
        ToolButton { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; icon.source: "/icons/material/ic_arrow_back.svg"; onClicked: Global.stackView.pop() }
        Label { anchors.left: parent.left; anchors.leftMargin:72; anchors.verticalCenter:parent.verticalCenter; text:page.title; font.pixelSize:20 }
    }
    ScrollView {
        anchors.fill: parent; clip: true
        ColumnLayout {
            width: page.width-24
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true
                text: qsTr("SIMULATION — ausschließlich Test am Boden. Echtes GPS, FLARM, Flugbuch und Warnbestätigungen bleiben unverändert. Keine Test-Sprachausgabe.")
            }
            RowLayout {
                Button { Layout.fillWidth:true; text:qsTr("IGC wählen"); onClicked:picker.open() }
                Button { Layout.fillWidth:true; text:qsTr("Motorflug-Test"); onClicked:page.loadData(SIM.synthetic(),true) }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.message }
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.recording
                text:qsTr("Testreferenzen sind erster und letzter gültiger Fix (keine verifizierten Flugplätze). Flugplatzhöhen in ft MSL eingeben. GPS-Höhenkorrektur: MSL = IGC-GPS-Höhe + Korrektur. Bei Ellipsoidhöhe geeignete bekannte Korrektur verwenden; unbekannte Korrektur nicht raten.")
            }
            RowLayout {
                enabled:!page.started
                TextField { id:dep; Layout.fillWidth:true; placeholderText:qsTr("DEP ft MSL"); inputMethodHints:Qt.ImhFormattedNumbersOnly; onTextEdited:confirmed.checked=false }
                TextField { id:arr; Layout.fillWidth:true; placeholderText:qsTr("ARR ft MSL"); inputMethodHints:Qt.ImhFormattedNumbersOnly; onTextEdited:confirmed.checked=false }
            }
            RowLayout {
                enabled:!page.started
                TextField { id:offset; Layout.fillWidth:true; placeholderText:qsTr("GPS-Korrektur ft"); inputMethodHints:Qt.ImhFormattedNumbersOnly; onTextEdited:confirmed.checked=false }
                TextField { id:minSpeed; Layout.fillWidth:true; text:"50"; placeholderText:qsTr("Min. kt"); inputMethodHints:Qt.ImhFormattedNumbersOnly; onTextEdited:confirmed.checked=false }
            }
            CheckBox { id:groundMap; enabled:!page.started&&!page.synthetic; text:qsTr("Lokales Geländemodell abfragen") }
            CheckBox { id:confirmed; enabled:!page.started; text:qsTr("Testreferenzen geprüft") }
            RowLayout {
                ComboBox { id:rate; model:["1×","10×","50×","100×"]; currentIndex:2 }
                Button { text:page.playing?qsTr("Pause"):qsTr("Start"); enabled:page.configured&&page.cursor<page.fixes.length&&!page.conflictJob; onClicked:page.playing?page.playing=false:page.start() }
                Button { text:qsTr("Ein Fix"); enabled:page.configured&&!page.playing&&page.cursor<page.fixes.length&&!page.conflictJob; onClicked:{if(!page.started)page.start();page.playing=false;page.processOne();page.elapsed=page.fix.t-page.fixes[0].t;graph.requestPaint()} }
                Button { text:qsTr("Reset"); onClicked:page.reset() }
            }
            ProgressBar { Layout.fillWidth:true; from:0; to:Math.max(1,page.fixes.length); value:page.cursor }
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap
                text:page.fix ? qsTr("Fix %1/%2 · %3 UTC · %4 kt · %5 ft GPS (roh) · %6 Datenlücken")
                    .arg(page.cursor).arg(page.fixes.length).arg(new Date(page.fix.t).toISOString().slice(11,19))
                    .arg(Number.isFinite(page.fix.speed)?page.fix.speed.toFixed(1):"—").arg(Number.isFinite(page.fix.gps)?Math.round(page.fix.gps):"—").arg(page.gaps) : ""
            }
            Canvas {
                id:graph
                Layout.fillWidth:true; Layout.preferredHeight:140
                onPaint: {
                    let ctx=getContext("2d");ctx.clearRect(0,0,width,height)
                    let f=page.fixes;if(!f.length)return
                    let lo=page.minGps,hi=page.maxGps
                    if(!Number.isFinite(lo))return
                    let t0=f[0].t,dt=Math.max(1,f[f.length-1].t-t0)
                    ctx.strokeStyle="#31a6ec";ctx.lineWidth=2;ctx.beginPath()
                    let connected=false
                    for(let i=0;i<f.length;i+=Math.max(1,Math.floor(f.length/2000))){
                        if(!f[i].valid){connected=false;continue}
                        let x=4+(width-8)*(f[i].t-t0)/dt,y=height-4-(height-8)*(f[i].gps-lo)/Math.max(1,hi-lo)
                        if(connected)ctx.lineTo(x,y);else ctx.moveTo(x,y)
                        connected=true
                    }
                    ctx.stroke()
                    if(page.fix){let x=4+(width-8)*(page.fix.t-t0)/dt;ctx.strokeStyle="#df831e";ctx.beginPath();ctx.moveTo(x,0);ctx.lineTo(x,height);ctx.stroke()}
                }
            }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Flugdetektor: %1 · Touch-and-go im laufenden Flug: %2").arg([qsTr("Boden"),qsTr("Startphase"),qsTr("Flug"),qsTr("Landephase")][detector.state]).arg(detector.touchAndGoes) }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Erkannte Ereignisse (Test, keine Speicherung):") }
            Repeater {
                model:detector.events
                delegate:Label {
                    required property var modelData
                    Layout.fillWidth:true; wrapMode:Text.Wrap
                    text:new Date(modelData.time).toISOString().slice(11,19)+" UTC · "+(modelData.kind==="takeoff"?qsTr("Start"):qsTr("Landung, Anzahl %1").arg(modelData.count))+" · "+modelData.airfield
                }
            }
            Label {
                Layout.fillWidth:true; wrapMode:Text.Wrap
                visible:page.started&&page.cursor===page.fixes.length
                text:qsTr("Dateiende: kein künstlicher Flugabschluss. Datenlücken, unbekannte Höhenreferenzen und fehlende Bodenphase können das Ergebnis verfälschen.")
            }
            Button { Layout.fillWidth:true; enabled:!!page.fix&&!page.playing&&!page.conflictJob; text:qsTr("Konflikt am aktuellen Fix testen"); onClicked:page.checkConflict() }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.conflictText }
        }
    }
}
