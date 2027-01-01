// SPDX-License-Identifier: GPL-3.0-or-later
import QtPositioning
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "."
import "LiveConflictMath.js" as LC
import "../pages/RouteConflicts.js" as RC
import "../pages/RouteProfile.js" as RP

ColumnLayout {
    id: panel
    required property bool monitorActive
    spacing: 2
    function openSettings() { advancedButton.checked = !!first; settingsDialog.open() }
    readonly property string shortStatus: !Global.liveConflictEnabled ? qsTr("Aus – keine Live-Prüfung") :
        first ? qsTr("Offene Hinweise") : !checksEnabled ? qsTr("Keine Prüfarten aktiv") :
        status || qsTr("Prüfung wartet")
    readonly property color statusColor: first ? "#c43131" :
        !Global.liveConflictEnabled || !checksEnabled || truncated || gaps > 0 || !resultTime ? "#d99a22" : "#446d83"
    // Keep visual banner allocation independent of the monitor and its popups.
    // The moving map must receive all remaining height when there is no banner.
    readonly property bool showAlertBanner: Global.liveConflictEnabled && !!first
    readonly property bool showStatusBanner: Global.liveConflictEnabled &&
        (!!first || !checksEnabled || truncated || gaps > 0 || !resultTime ||
         !Navigator.hasAviationMapForCurrentLocation ||
         (Global.liveObstaclesEnabled && RC.validity(Global.liveObstacleDataset,clock)!=="inDates"))
    readonly property bool showAcknowledgmentBanner: showAlertBanner && first.kind==="airspace"
    readonly property bool bannerRequired: showAlertBanner || showStatusBanner || showAcknowledgmentBanner
    property var observations: []
    property var zones: []
    property var activationZones: []
    property bool initialized: false
    Component.onCompleted: initialized=true
    property var snapshot: null
    property var times: []
    property var routes: []
    property var trackHistory: []
    property int station: 0
    property int obstacleCursor: 0
    property var seenZones: ({})
    property var hits: []
    property int gaps: 0
    property int masked: 0
    property int lastMasked: 0
    property bool mapFailed: false
    property bool working: false
    property bool truncated: false
    property string status: ""
    property double clock: Date.now()
    property var pending: null
    property var spoken: ({})
    property var lastSpoken: null
    property double resultTime: 0
    property string activationStatus: ""
    readonly property var timed: LC.clean24(Global.liveTimedAcknowledgments,clock)
    readonly property var activations: LC.validActivations(Global.liveSectorActivations,clock)
    readonly property var selectedCategories: {
        try {
            let a=JSON.parse(Global.liveCategoriesJson)
            return Array.isArray(a)?a.filter(c=>LC.categories.includes(c)):LC.defaultCategories
        } catch(e) { return LC.defaultCategories }
    }
    readonly property var outstanding: LC.rankAlerts(observations.filter(a=>!LC.mode(a,Global.liveOnceAcknowledgments,timed,clock)))
    readonly property var muted: observations.filter(a=>!!LC.mode(a,Global.liveOnceAcknowledgments,timed,clock))
    readonly property var first: outstanding.length?outstanding[0]:null
    readonly property string baroSourceLabel: PositionProvider.pressureAltitudeImplausible ? qsTr("Druckhöhe unplausibel") :
        PositionProvider.pressureAltitudeSource==="receiver" ? qsTr("Druckhöhe: externer Empfänger") :
        PositionProvider.pressureAltitudeSource==="device" ? qsTr("Druckhöhe: Smartphone (Näherung)") : qsTr("Keine gültige Druckhöhe")
    readonly property bool checksEnabled: Global.liveTerrainEnabled||Global.liveObstaclesEnabled||Global.liveAirspaceEnabled
    readonly property bool enabledMonitor: initialized&&monitorActive&&Global.liveConflictEnabled&&checksEnabled
    function cleanup(){
        clock=Date.now()
        let raw=JSON.stringify(LC.clean24(Global.liveTimedAcknowledgments,clock))
        if(raw!==Global.liveTimedAcknowledgments)Global.liveTimedAcknowledgments=raw
        if(activations.length!==Global.liveSectorActivations.length)Global.liveSectorActivations=activations
    }
    function reset(message, rearm){
        working=false;snapshot=null;observations=[];hits=[];routes=[];times=[];lastMasked=0
        status=message||"";truncated=false;spoken={};lastSpoken=null;trackHistory=[];resultTime=0
        if(rearm)Global.liveOnceAcknowledgments={}
        NotificationManager.cancelAdvisory()
    }
    onEnabledMonitorChanged: {
        if(!enabledMonitor)reset("",true)
        else begin()
    }
    function restartCategory(kind,rearm){
        working=false;snapshot=null;hits=[];routes=[];times=[]
        observations=observations.filter(a=>a.kind!==kind)
        NotificationManager.cancelAdvisory()
        if(rearm)Global.liveOnceAcknowledgments={}
        if(kind==="airspace")lastMasked=0
        if(enabledMonitor)begin()
    }
    Connections {
        target: Global
        function onLiveTerrainEnabledChanged(){panel.restartCategory("terrain",false)}
        function onLiveObstaclesEnabledChanged(){panel.restartCategory("obstacle",false)}
        function onLiveAirspaceEnabledChanged(){panel.restartCategory("airspace",true)}
        function onLiveCategoriesJsonChanged(){panel.restartCategory("airspace",true)}
        function onLiveHorizonSecondsChanged(){panel.reset("",false)}
        function onLiveHorizontalNMChanged(){panel.reset("",false)}
        function onLiveVerticalFeetChanged(){panel.reset("",false)}
        function onLiveQnhTextChanged(){panel.reset("",false)}
        function onLiveObstacleDatasetChanged(){panel.restartCategory("obstacle",false)}
        function onLiveSectorActivationsChanged(){panel.restartCategory("airspace",false)}
        function onLiveVoiceEnabledChanged(){if(!Global.liveVoiceEnabled)NotificationManager.cancelAdvisory()}
    }
    Connections {
        target: GeoMapProvider
        function onGeoJSONChanged(){panel.zones=[];panel.activationZones=[];verifiedSector.checked=false;panel.reset(qsTr("Kartendaten geändert"),true)}
        function onTerrainMapTilesChanged(){panel.reset(qsTr("Geländedaten geändert"),true)}
    }
    Connections {
        target: PositionProvider
        function onPressureAltitudeSourceChanged(){
            if(panel.enabledMonitor)panel.restartCategory("airspace",true)
        }
        function onPressureAltitudeImplausibleChanged(){
            if(panel.enabledMonitor)panel.restartCategory("airspace",true)
        }
        function onPositionInfoChanged(){
            if(!panel.enabledMonitor)return
            let f=panel.currentFix()
            if(!f){panel.trackHistory=[];return}
            let h=panel.trackHistory.filter(p=>f.timestamp-p.t<=15000&&p.t<f.timestamp)
            h.push({t:f.timestamp,track:f.track})
            panel.trackHistory=h.slice(-16)
        }
    }
    function currentFix(){
        let p=PositionProvider.positionInfo
        if(!PositionProvider.receivingPositionInfo||!p.isValid())return null
        let now=Date.now(),timestamp=new Date(p.timestamp()).getTime(),
            speed=p.groundSpeed().toKN(),track=p.trueTrack().toDEG(),pos=p.coordinate()
        if(!pos.isValid||!LC.fixValid(now,timestamp,speed,track))return null
        let pe=p.positionErrorEstimate().toM(),ve=p.trueAltitudeErrorEstimate().toFeet()
        if(Number.isFinite(pe)&&pe>1852)return null
        let baro=PositionProvider.pressureAltitudeImplausible?NaN:PositionProvider.pressureAltitude.toFeet()
        return {position:pos,timestamp:timestamp,now:now,speed:speed,track:track,vs:p.verticalSpeed().toFPM(),
            gpsAlt:p.trueAltitudeAMSL().toFeet(),baroAlt:baro,baroSource:PositionProvider.pressureAltitudeSource,verticalError:ve,positionError:pe,
            width:Global.liveHorizontalNM+(Number.isFinite(pe)&&pe>=0?pe/1852:0),qnh:RP.number(Global.liveQnhText),
            margin:Global.liveVerticalFeet,horizon:Global.liveHorizonSeconds}
    }
    function begin(){
        if(!enabledMonitor||working)return
        cleanup()
        let f=currentFix()
        if(!f){reset(qsTr("GPS / Kurs / Geschwindigkeit nicht ausreichend aktuell"),true);return}
        if(!Number.isFinite(f.width)||f.width<0.1||f.width>3||!Number.isFinite(f.margin)||f.margin<0||f.margin>5000){
            reset(qsTr("Prüfabstände ungültig"),true);return
        }
        let paths=LC.forecast(f,trackHistory)
        if(!paths.length){reset(qsTr("Vorhersagezeit ungültig"),true);return}
        snapshot=f;times=[].concat.apply([],paths);station=0;obstacleCursor=0;hits=[];gaps=0;masked=0;mapFailed=false;seenZones=({})
        if(!Number.isFinite(f.positionError)||!Number.isFinite(f.verticalError)||!Number.isFinite(f.vs))gaps++
        routes=paths.map((path,i)=>{
            let vertices=i===0?[path[0],path[path.length-1]]:path.filter(p=>p.t<=30||p.t===f.horizon)
            let legs=[]
            for(let j=1;j<vertices.length;j++){
                let a=QtPositioning.coordinate(vertices[j-1].latitude,vertices[j-1].longitude)
                let b=QtPositioning.coordinate(vertices[j].latitude,vertices[j].longitude)
                legs.push({a:a,b:b,distance:a.distanceTo(b)/1852})
            }
            return RC.prepareRoute(legs)
        }).filter(r=>!!r)
        if(routes.length!==paths.length)gaps++
        if(Global.liveAirspaceEnabled&&!Number.isFinite(f.baroAlt))gaps++
        if((Global.liveTerrainEnabled||Global.liveObstaclesEnabled)&&!Number.isFinite(f.gpsAlt))gaps++
        working=true
    }
    function addHit(a){
        if(!a)return
        if(hits.length<12000)hits.push(a)
        else mapFailed=true
    }
    function zoneObject(a){
        return {id:String(a.conflictID),name:String(a.name),category:String(a.CAT),lower:String(a.lowerBound),
            upper:String(a.upperBound),min:String(a.lowerBoundMin),max:String(a.upperBoundMax)}
    }
    function sample(c,t){
        let f=snapshot,ground=NaN
        if(!c.isValid){gaps++;mapFailed=true;return}
        try{ground=GeoMapProvider.terrainElevationAMSL(c).toFeet()}catch(e){}
        if(Global.liveTerrainEnabled){
            let h=LC.altitude(f.gpsAlt,f.vs,t)
            if(!Number.isFinite(ground)||!Number.isFinite(h))gaps++
            else addHit(LC.terrain(ground,h,f.verticalError,f.margin,t))
        }
        if(Global.liveAirspaceEnabled){
            let spaces=[]
            try{
                for(let a of GeoMapProvider.airspacesAtPosition(c)){
                    if(!a.isValid)continue
                    let z=zoneObject(a)
                    if(!LC.idValid(z.id)){gaps++;mapFailed=true;continue}
                    spaces.push(z)
                    if(Object.keys(seenZones).length<500)seenZones[z.id]=z
                }
            }catch(e){gaps++;mapFailed=true;return}
            let h=LC.altitude(f.baroAlt,f.vs,t)
            for(let z of spaces){
                if(!LC.categoryEnabled(z.category,selectedCategories))continue
                let a=LC.airspace(z,ground,f.qnh,h,f.margin,t)
                if(!a)continue
                if(LC.sectorSourceAllowed(f.baroSource)&&!a.unknown&&LC.sectorMask(z,spaces,activations,ground,f.qnh,h,f.margin,Date.now(),t)){masked++;continue}
                addHit(a)
            }
        }
    }
    function testObstacle(p){
        let f=snapshot
        for(let route of routes)for(let e of RC.encounters(p,route,f.width)){
            let t0=e.start/f.speed*3600,t1=e.end/f.speed*3600
            let a=LC.altitude(f.gpsAlt,f.vs,t0),b=LC.altitude(f.gpsAlt,f.vs,t1)
            if(!Number.isFinite(a)||!Number.isFinite(b)){gaps++;continue}
            // Conservative altitude over the entire corridor interval.
            addHit(LC.obstacle(p.id,p.topFtMSL,Math.min(a,b),f.verticalError,f.margin,t0))
        }
    }
    function finish(){
        let current=currentFix()
        if(!snapshot||!current||Date.now()-snapshot.timestamp>10000||
           snapshot.position.distanceTo(current.position)>1852||
           Math.abs(LC.courseDelta(snapshot.track,current.track))>60){
            reset(qsTr("GPS / Flugrichtung während Prüfung verändert"),true);return
        }
        if(Global.liveAirspaceEnabled&&(snapshot.baroSource!==current.baroSource||
            Number.isFinite(snapshot.baroAlt)!==Number.isFinite(current.baroAlt))){
            reset(qsTr("Druckhöhenquelle geändert – erneute Prüfung"),true);return
        }
        let all=LC.mergeAlerts(hits,2000)
        // Do not lose an acknowledged airspace just because a list was truncated.
        if(Global.liveAirspaceEnabled)Global.liveOnceAcknowledgments=LC.advanceOnce(Global.liveOnceAcknowledgments,
            all.items.filter(a=>a.kind==="airspace").map(a=>a.id),!mapFailed&&all.total<=2000&&Navigator.hasAviationMapForCurrentLocation)
        resultTime=Date.now()
        observations=all.items
        truncated=mapFailed||all.total>2000
        zones=Object.keys(seenZones).map(k=>seenZones[k]).sort((a,b)=>a.name.localeCompare(b.name))
        lastMasked=masked
        status=qsTr("%1 Pfadannahmen · %2 s · %3 offene Datenhinweise").arg(routes.length).arg(snapshot.horizon).arg(gaps)
        if(!Navigator.hasAviationMapForCurrentLocation)status+=" · "+qsTr("Luftfahrtkartenabdeckung unbestätigt")
        if(Global.liveObstaclesEnabled&&RC.validity(Global.liveObstacleDataset,Date.now())!=="inDates")
            status+=" · "+qsTr("Hindernisdaten fehlen/außerhalb Gültigkeit")
        working=false;snapshot=null;hits=[];routes=[]
        speakNew()
    }
    Timer {
        interval: 5000; repeat: true; running: panel.enabledMonitor
        triggeredOnStart: true
        onTriggered: panel.begin()
    }
    Timer {
        interval: 25; repeat: true; running: panel.working&&panel.enabledMonitor
        onTriggered: {
            let f=panel.snapshot
            if(!f||Date.now()-f.timestamp>10000){panel.reset(qsTr("GPS während Prüfung veraltet"),true);return}
            if(panel.station<panel.times.length){
                let p=panel.times[panel.station++]
                let c=QtPositioning.coordinate(p.latitude,p.longitude)
                panel.sample(c,p.t)
                for(let d of [-1,1])panel.sample(c.atDistanceAndAzimuth(f.width*1852,(p.track+(d<0?270:90))%360),p.t)
                return
            }
            let d=Global.liveObstacleDataset
            if(Global.liveObstaclesEnabled&&d&&panel.routes.length){
                let end=Math.min(d.points.length,panel.obstacleCursor+1000)
                while(panel.obstacleCursor<end)panel.testObstacle(d.points[panel.obstacleCursor++])
                if(panel.obstacleCursor<d.points.length)return
            }
            panel.finish()
        }
    }
    Timer {
        interval: 1000; repeat: true; running: panel.enabledMonitor||settingsDialog.opened||confirm24.opened
        onTriggered: {
            panel.cleanup()
            panel.speakNew()
            if(panel.enabledMonitor&&!panel.currentFix())panel.reset(qsTr("GPS / Kurs / Geschwindigkeit nicht ausreichend aktuell"),true)
        }
    }
    Connections {
        target: NotificationManager
        function onAdvisoryInterrupted(){
            if(!panel.lastSpoken)return
            let next=Object.assign({},panel.spoken)
            delete next[panel.lastSpoken.id]
            panel.spoken=next;panel.lastSpoken=null
        }
    }
    function speakNew(){
        if(!Global.liveVoiceEnabled||!enabledMonitor||!currentFix()||Date.now()-resultTime>10000)return
        spoken=LC.retainSpoken(spoken,outstanding)
        let a=LC.voiceCandidate(outstanding,spoken,Date.now(),lastSpoken)
        if(!a)return
        let priority=LC.urgency(a)
        let message=a.kind==="airspace"?(a.unknown?qsTr("Luftraum, Höhe ungeklärt."):qsTr("Hinweis Luftraum.")):
            a.kind==="terrain"?qsTr("Hinweis Gelände."):qsTr("Hinweis Hindernis.")
        if(NotificationManager.speakAdvisory(message,priority)){
            let next=Object.assign({},spoken);next[a.id]={priority:priority};spoken=next
            lastSpoken={time:Date.now(),priority:priority,id:a.id}
        }
    }
    onOutstandingChanged: if(lastSpoken&&!outstanding.some(a=>a.id===lastSpoken.id))NotificationManager.cancelAdvisory()
    function ackOnce(a){
        if(a&&a.kind==="airspace"&&outstanding.some(v=>v.id===a.id)){
            Global.liveOnceAcknowledgments=LC.addOnce(Global.liveOnceAcknowledgments,a.id)

        }
    }
    function ask24(a){
        if(a&&a.kind==="airspace"&&outstanding.some(v=>v.id===a.id)){pending=a;confirm24.open()}
    }
    function unmute(id){
        let t=LC.clean24(Global.liveTimedAcknowledgments,Date.now());delete t[id]
        Global.liveTimedAcknowledgments=JSON.stringify(t)
        let o=Object.assign({},Global.liveOnceAcknowledgments);delete o[id];Global.liveOnceAcknowledgments=o
        let next=Object.assign({},spoken);delete next[id];spoken=next
    }
    function describe(a){
        if(!a)return ""
        let kind=a.kind==="airspace"?qsTr("Luftraum"):a.kind==="terrain"?qsTr("Gelände"):qsTr("Hindernis")
        return kind+" · "+a.name+" · "+qsTr("ca. %1 s").arg(Math.round(a.sec))+
            (a.unknown?" · "+qsTr("Höhe/Genauigkeit ungeklärt"):"")+
            (Number.isFinite(a.separation)?" · "+qsTr("rechn. Abstand %1 ft").arg(Math.round(a.separation)):"")
    }
    function collectHere(){
        let p=PositionProvider.positionInfo
        if(!p.isValid()){activationStatus=qsTr("Keine aktuelle Position.");return}
        let result=zones.slice()
        try{
            for(let a of GeoMapProvider.airspacesAtPosition(p.coordinate())){
                let z=zoneObject(a)
                if(a.isValid&&LC.idValid(z.id)&&!result.some(v=>v.id===z.id))result.push(z)
            }
            activationZones=result.map(z=>Object.assign({},z,{label:z.name+" · "+z.category+" · "+z.lower+"–"+z.upper}))
                .sort((a,b)=>a.label.localeCompare(b.label))
            verifiedSector.checked=false
            activationStatus=qsTr("Lufträume an aktueller Position/aus letzter Vorhersage geladen.")
        }catch(e){activationStatus=qsTr("Luftraumabfrage fehlgeschlagen.")}
    }
    function activateSector(){
        let s=sectorChoice.currentIndex>=0?sectorChoice.model[sectorChoice.currentIndex]:null
        let t=targetChoice.currentIndex>=0?targetChoice.model[targetChoice.currentIndex]:null
        let a=LC.makeActivation(s,t,sectorLower.text,sectorUpper.text,RP.number(sectorMinutes.text),sectorSource.text,Date.now())
        if(!verifiedSector.checked||!a){activationStatus=qsTr("Aktivierung, Luftraum, Grenzen, Dauer und Quelle bestätigen.");return}
        let records=LC.validActivations(Global.liveSectorActivations,Date.now()).filter(v=>v.sectorId!==a.sectorId||v.targetId!==a.targetId)
        if(records.length>=50){activationStatus=qsTr("Maximal 50 Zuordnungen.");return}
        Global.liveSectorActivations=records.concat([a])
        verifiedSector.checked=false
        activationStatus=qsTr("Aktivierung gespeichert bis %1. Nur die bestätigte Überdeckung wird ausgeblendet.").arg(new Date(a.until).toLocaleTimeString())
    }

    RowLayout {
        Layout.fillWidth: true
        visible: panel.showAlertBanner
        Button {
            Layout.fillWidth: true
            text: !Global.liveConflictEnabled?qsTr("Live-Hinweise AUS · Einstellungen"):
                  panel.first?panel.describe(panel.first):
                  qsTr("Live-Hinweise · %1 bestätigt · %2").arg(panel.muted.length).arg(Global.liveAirspaceEnabled?qsTr("Luftraum AN"):qsTr("Luftraum AUS"))
            highlighted: !!panel.first
            Layout.minimumWidth: 0
            contentItem: Label {
                text: parent.text; elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            }
            onClicked: panel.openSettings()
        }
    }
    Label {
        Layout.fillWidth: true; visible: panel.showStatusBanner
        wrapMode: Text.Wrap
        text: panel.shortStatus+" · "+qsTr("Beta, keine Entwarnung")+
              (Global.liveAirspaceEnabled?" · "+panel.baroSourceLabel:" · "+qsTr("Luftraum AUS"))+
              (panel.lastMasked?" · "+qsTr("Sektor: %1 Stichproben unterdrückt").arg(panel.lastMasked):"")
        font.pixelSize: 11
    }
    RowLayout {
        Layout.fillWidth: true; visible: panel.showAcknowledgmentBanner
        Button { Layout.fillWidth: true; text: qsTr("Einmal bestätigen"); onClicked: panel.ackOnce(panel.first) }
        Button { Layout.fillWidth: true; text: qsTr("24 h bestätigen …"); onClicked: panel.ask24(panel.first) }
    }
    Dialog {
        id: confirm24
        parent: Overlay.overlay
        x: parent?Math.max(0,(parent.width-width)/2):0
        y: parent?Math.max(0,(parent.height-height)/2):0
        width: parent?Math.min(parent.width-24,450):320
        modal: true; title: qsTr("24 Stunden bestätigen?")
        standardButtons: Dialog.Ok|Dialog.Cancel
        Label {
            width: parent.width; wrapMode: Text.Wrap
            text: panel.pending?qsTr("Nur %1 bis morgen um diese Uhrzeit (24 Stunden). Keine Luftraumfreigabe. Andere Warnungen bleiben aktiv.").arg(panel.pending.name):""
        }
        onAccepted: {
            let a=panel.pending
            if(a&&panel.outstanding.some(v=>v.id===a.id)&&Global.liveAirspaceEnabled){
                Global.liveTimedAcknowledgments=JSON.stringify(LC.add24(Global.liveTimedAcknowledgments,a.id,a.name,Date.now()))
                let o=Object.assign({},Global.liveOnceAcknowledgments);delete o[a.id];Global.liveOnceAcknowledgments=o
            }
            panel.pending=null
        }
        onRejected: panel.pending=null
    }
    Dialog {
        id: settingsDialog
        parent: Overlay.overlay
        x: parent?Math.max(0,(parent.width-width)/2):0
        y: parent?Math.max(0,(parent.height-height)/2):0
        width: parent?Math.min(parent.width-20,560):320
        height: parent?Math.min(parent.height-28,780):500
        modal: true
        title: qsTr("Live-Hinweise")
        background: Rectangle {
            radius: 18
            color: GlobalSettings.nightMode ? "#263036" : "#ffffff"
        }
        footer: Pane {
            padding: 8
            background: Rectangle { radius: 8; color: GlobalSettings.nightMode ? "#263036" : "#ffffff" }
            contentItem: Button {
                text: qsTr("Fertig")
                background: Rectangle { color: "#007d82"; radius: 8 }
                contentItem: Label { text: parent.text; color: "white"; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.bold: true }
                onClicked: settingsDialog.close()
            }
        }
        contentItem: ScrollView {
            id: liveScroll
            clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                width: liveScroll.availableWidth
                spacing: 6
                Pane {
                    Layout.fillWidth: true
                    padding: 8
                    contentItem: ColumnLayout {
                        RowLayout {
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Live-Hinweise aktiv") }
                            Switch { Accessible.name: qsTr("Live-Hinweise aktiv"); checked: Global.liveConflictEnabled; onToggled: Global.liveConflictEnabled=checked }
                        }
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; color: panel.statusColor; text: panel.shortStatus }
                    }
                }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Überwachen") }
                RowLayout {
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Gelände") }
                            Switch { Accessible.name: qsTr("Gelände"); checked: Global.liveTerrainEnabled; onToggled: Global.liveTerrainEnabled=checked }
                        }
                RowLayout {
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Hindernisse") }
                            Switch { Accessible.name: qsTr("Hindernisse"); checked: Global.liveObstaclesEnabled; onToggled: Global.liveObstaclesEnabled=checked }
                        }
                RowLayout {
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Lufträume") }
                            Switch { Accessible.name: qsTr("Lufträume"); checked: Global.liveAirspaceEnabled; onToggled: Global.liveAirspaceEnabled=checked }
                        }
                RowLayout {
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Sprachausgabe") }
                            Switch { Accessible.name: qsTr("Sprachausgabe"); checked: Global.liveVoiceEnabled; onToggled: Global.liveVoiceEnabled=checked }
                        }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Prüfbereich") }
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Vorausschau (s)") }
                    SpinBox { Layout.preferredWidth: Math.min(165,liveScroll.availableWidth*0.57); editable: true; from: 30; to: 120; stepSize: 10; value: Global.liveHorizonSeconds; onValueModified: Global.liveHorizonSeconds=value }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Seitlich (NM)") }
                    SpinBox {
                        Layout.preferredWidth: Math.min(165,liveScroll.availableWidth*0.57)
                        editable: true; from: 1; to: 20; value: Math.round(Global.liveHorizontalNM*10)
                        textFromValue: function(v, locale) { return Number(v/10).toLocaleString(locale,"f",2) }
                        valueFromText: function(t, locale) { return Math.round(Number.fromLocaleString(locale,t)*10) }
                        validator: DoubleValidator { bottom: 0.1; top: 2.0; decimals: 2; locale: Qt.locale().name }
                        onValueModified: Global.liveHorizontalNM=value/10
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Vertikal (ft)") }
                    SpinBox { Layout.preferredWidth: Math.min(165,liveScroll.availableWidth*0.57); editable: true; from: 0; to: 5000; stepSize: 100; value: Global.liveVerticalFeet; onValueModified: Global.liveVerticalFeet=value }
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Prüfbereiche, keine Sicherheitsabstände. Nur aktuelle GPS-Daten und begrenzte Projektion. Keine Kollisionsschutzfunktion oder Flugfreigabe; Karten, NOTAM, Funk und Höhen unabhängig prüfen.") }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Testbetrieb") }
                Button { Layout.fillWidth: true; text: qsTr("Flugsimulator öffnen"); onClicked: {settingsDialog.close(); Global.stackView.push(Qt.resolvedUrl("../pages/FlightSimulationPage.qml"))} }
                Button {
                    id: advancedButton
                    Layout.fillWidth: true
                    checkable: true
                    text: checked ? qsTr("Erweiterte Einstellungen einklappen") : qsTr("Erweiterte Einstellungen")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: advancedButton.checked
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.baroSourceLabel }
                Button { Layout.fillWidth: true; text: qsTr("Smartphone-Barometer / Flugzeug"); onClicked: {settingsDialog.close(); Global.stackView.push(Qt.resolvedUrl("../pages/AircraftPage.qml"))} }
                TextField {
                    Layout.fillWidth: true; placeholderText: qsTr("Aktuelles QNH (hPa, manuell)")
                    text: Global.liveQnhText; inputMethodHints: Qt.ImhFormattedNumbersOnly
                    onTextEdited: Global.liveQnhText=text
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("FL: Druckhöhe. MSL/AGL-Grenzen: Druckhöhe und QNH-Näherung; GPS-Höhe ist kein Ersatz. Ohne passende Daten horizontale Annäherung als ungeklärt. Smartphone: nur nach Freigabe im Flugzeugprofil; Kabinendruck ist nicht statischer Druck. Bei Smartphone-Druckhöhe keine automatische Sektorunterdrückung.") }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Luftraumklassen / Typen") }
                Flow {
                    Layout.fillWidth: true; spacing: 2
                    Repeater {
                        model: LC.categories
                        delegate: CheckBox {
                            required property string modelData
                            text: modelData==="OTHER"?qsTr("Sonstige"):modelData
                            checked: panel.selectedCategories.includes(modelData)
                            onToggled: {
                                let a=panel.selectedCategories.filter(x=>x!==modelData)
                                if(checked)a.push(modelData)
                                Global.liveCategoriesJson=JSON.stringify(a)
                            }
                        }
                    }
                }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Aktuelle Hinweise") }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("%1 offen · %2 bestätigt. %3").arg(panel.outstanding.length).arg(panel.muted.length).arg(panel.truncated?qsTr("Liste begrenzt/Abfrage unvollständig."):"") }
                Repeater {
                    model: panel.observations.slice(0,40)
                    delegate: ColumnLayout {
                        id: alertRow
                        required property var modelData
                        Layout.fillWidth: true
                        readonly property string mode: LC.mode(modelData,Global.liveOnceAcknowledgments,panel.timed,panel.clock)
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.describe(modelData)+(alertRow.mode?" · "+qsTr("Bestätigt")+" "+alertRow.mode:"") }
                        RowLayout {
                            Layout.fillWidth: true; visible: modelData.kind==="airspace"&&!alertRow.mode
                            Button { Layout.fillWidth: true; text: qsTr("Einmal"); onClicked: panel.ackOnce(modelData) }
                            Button { Layout.fillWidth: true; text: qsTr("24 h …"); onClicked: panel.ask24(modelData) }
                        }
                        Button { Layout.fillWidth: true; visible: !!alertRow.mode; text: qsTr("Reaktivieren"); onClicked: panel.unmute(modelData.id) }
                    }
                }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("24-h-Bestätigungen") }
                Repeater {
                    model: Object.keys(panel.timed).map(k=>({id:k,entry:panel.timed[k]}))
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: modelData.entry.name+" · "+qsTr("bis %1").arg(new Date(modelData.entry.until).toLocaleString()) }
                        Button { text: qsTr("Reset"); onClicked: panel.unmute(modelData.id) }
                    }
                }
                Button { Layout.fillWidth: true; text: qsTr("Alle Bestätigungen zurücksetzen"); onClicked: {Global.liveTimedAcknowledgments="{}";Global.liveOnceAcknowledgments={}} }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Aktivierte Segelflugsektoren") }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Keine automatische Aktivierungsquelle. Nur nach bestätigter aktueller Betriebsabsprache/Freigabe den GLD-Sektor, den konkret betroffenen A–D/CTR-Luftraum, genehmigte Höhengrenzen und Dauer auswählen. Andere Lufträume/Restriktionen bleiben aktiv. Im Zweifel nicht aktivieren.") }
                Button { Layout.fillWidth: true; text: qsTr("Sektoren/Lufträume an GPS-Position laden"); onClicked: panel.collectHere() }
                ComboBox {
                    id: sectorChoice; Layout.fillWidth: true; textRole: "label"
                    model: panel.activationZones.filter(z=>z.category==="GLD")
                    onCurrentIndexChanged: if(verifiedSector)verifiedSector.checked=false
                    displayText: count?currentText:qsTr("Kein GLD-Sektor gefunden")
                }
                ComboBox {
                    id: targetChoice; Layout.fillWidth: true; textRole: "label"
                    model: panel.activationZones.filter(z=>LC.targetClass(z.category))
                    onCurrentIndexChanged: if(verifiedSector)verifiedSector.checked=false
                    displayText: count?currentText:qsTr("Kein A–D/CTR-Luftraum gefunden")
                }
                TextField { id: sectorLower; onTextEdited: verifiedSector.checked=false; Layout.fillWidth: true; placeholderText: qsTr("Freigegebene Untergrenze (z. B. GND)") }
                TextField { id: sectorUpper; onTextEdited: verifiedSector.checked=false; Layout.fillWidth: true; placeholderText: qsTr("Freigegebene Obergrenze (ft MSL / FL / AGL)") }
                TextField { id: sectorMinutes; onTextEdited: verifiedSector.checked=false; Layout.fillWidth: true; placeholderText: qsTr("Bestätigte Restgültigkeit in Minuten (1–720)"); inputMethodHints: Qt.ImhDigitsOnly }
                TextField { id: sectorSource; onTextEdited: verifiedSector.checked=false; Layout.fillWidth: true; placeholderText: qsTr("Quelle der bestätigten Aktivierung") }
                CheckBox { id: verifiedSector; text: qsTr("Aktivierung und Zuordnung bestätigt") }
                Button { Layout.fillWidth: true; enabled: verifiedSector.checked; text: qsTr("Sektor befristet aktivieren"); onClicked: panel.activateSector() }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.activationStatus }
                Repeater {
                    model: panel.activations
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: modelData.sectorName+" → "+modelData.targetName+" · "+modelData.lower+" – "+modelData.upper+" · "+qsTr("bis %1").arg(new Date(modelData.until).toLocaleString())+" · "+modelData.source }
                        Button { Layout.fillWidth: true; text: qsTr("Sektor-Zuordnung deaktivieren"); onClicked: Global.liveSectorActivations=panel.activations.filter(a=>a.sectorId!==modelData.sectorId||a.targetId!==modelData.targetId) }
                    }
                }
                Label { Layout.fillWidth: true; font.bold: true; text: qsTr("Hindernisdaten") }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Global.liveObstacleDataset?Global.liveObstacleDataset.source+" · "+Global.liveObstacleDataset.points.length+" · "+Global.liveObstacleDataset.coverage+" · "+qsTr("gültig bis %1").arg(Global.liveObstacleDataset.validThrough):qsTr("Keine Datei. Hindernisabdeckung unbekannt.") }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Import und Entfernen: Karten- und Datenbibliothek → Daten.") }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: Global.obstacleStoreStatus }
                }
            }
        }
    }
}
