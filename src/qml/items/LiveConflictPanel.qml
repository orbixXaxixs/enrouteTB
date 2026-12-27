// SPDX-License-Identifier: GPL-3.0-or-later
import QtPositioning
import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import QtTextToSpeech
import akaflieg_freiburg.enroute
import "."
import "LiveConflictMath.js" as LC
import "../pages/RouteConflicts.js" as RC
import "../pages/RouteProfile.js" as RP

ColumnLayout {
    id: panel
    required property bool monitorActive
    spacing: 2
    property var observations: []
    property var zones: []
    property var activationZones: []
    property bool initialized: false
    Component.onCompleted: initialized=true
    property var snapshot: null
    property var times: []
    property var route: null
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
    property var previousSpoken: []
    property double lastSpoken: 0
    property string importStatus: ""
    property string activationStatus: ""
    readonly property var timed: LC.clean24(Global.liveTimedAcknowledgments,clock)
    readonly property var activations: LC.validActivations(Global.liveSectorActivations,clock)
    readonly property var selectedCategories: {
        try {
            let a=JSON.parse(Global.liveCategoriesJson)
            return Array.isArray(a)?a.filter(c=>LC.categories.includes(c)):LC.defaultCategories
        } catch(e) { return LC.defaultCategories }
    }
    readonly property var outstanding: observations.filter(a=>!LC.mode(a,Global.liveOnceAcknowledgments,timed,clock))
    readonly property var muted: observations.filter(a=>!!LC.mode(a,Global.liveOnceAcknowledgments,timed,clock))
    readonly property var first: outstanding.length?outstanding[0]:null
    readonly property bool checksEnabled: Global.liveTerrainEnabled||Global.liveObstaclesEnabled||Global.liveAirspaceEnabled
    readonly property bool enabledMonitor: initialized&&monitorActive&&Global.liveConflictEnabled&&checksEnabled
    function cleanup(){
        clock=Date.now()
        let raw=JSON.stringify(LC.clean24(Global.liveTimedAcknowledgments,clock))
        if(raw!==Global.liveTimedAcknowledgments)Global.liveTimedAcknowledgments=raw
        if(activations.length!==Global.liveSectorActivations.length)Global.liveSectorActivations=activations
    }
    function reset(message, rearm){
        working=false;snapshot=null;observations=[];hits=[];route=null;times=[];lastMasked=0
        status=message||"";truncated=false;previousSpoken=[]
        if(rearm)Global.liveOnceAcknowledgments={}
        if(voice&&voice.state===TextToSpeech.Speaking)voice.stop()
    }
    onEnabledMonitorChanged: {
        if(!enabledMonitor)reset("",true)
        else begin()
    }
    function restartCategory(kind,rearm){
        working=false;snapshot=null;hits=[];route=null;times=[]
        observations=observations.filter(a=>a.kind!==kind)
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
        function onLiveVoiceEnabledChanged(){if(!Global.liveVoiceEnabled&&voice)voice.stop()}
    }
    Connections {
        target: GeoMapProvider
        function onGeoJSONChanged(){panel.zones=[];panel.activationZones=[];verifiedSector.checked=false;panel.reset(qsTr("Kartendaten geändert"),true)}
        function onTerrainMapTilesChanged(){panel.reset(qsTr("Geländedaten geändert"),true)}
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
            gpsAlt:p.trueAltitudeAMSL().toFeet(),baroAlt:baro,verticalError:ve,positionError:pe,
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
        let schedule=LC.schedule(f.horizon)
        if(!schedule.length){reset(qsTr("Vorhersagezeit ungültig"),true);return}
        snapshot=f;times=schedule;station=0;obstacleCursor=0;hits=[];gaps=0;masked=0;mapFailed=false;seenZones=({})
        if(!Number.isFinite(f.positionError)||!Number.isFinite(f.verticalError)||!Number.isFinite(f.vs))gaps++
        let end=f.position.atDistanceAndAzimuth(f.speed*f.horizon/3600*1852,f.track)
        route=RC.prepareRoute([{a:f.position,b:end,distance:f.position.distanceTo(end)/1852}])
        if(!route)gaps++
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
                if(!a.unknown&&LC.sectorMask(z,spaces,activations,ground,f.qnh,h,f.margin,Date.now(),t)){masked++;continue}
                addHit(a)
            }
        }
    }
    function testObstacle(p){
        let f=snapshot
        if(!route)return
        for(let e of RC.encounters(p,route,f.width)){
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
           Math.abs(((current.track-snapshot.track+540)%360)-180)>30){
            reset(qsTr("GPS / Flugrichtung während Prüfung verändert"),true);return
        }
        let all=LC.mergeAlerts(hits,2000)
        // Do not lose an acknowledged airspace just because a list was truncated.
        if(Global.liveAirspaceEnabled)Global.liveOnceAcknowledgments=LC.advanceOnce(Global.liveOnceAcknowledgments,
            all.items.filter(a=>a.kind==="airspace").map(a=>a.id),!mapFailed&&all.total<=2000&&Navigator.hasAviationMapForCurrentLocation)
        observations=all.items
        truncated=mapFailed||all.total>2000
        zones=Object.keys(seenZones).map(k=>seenZones[k]).sort((a,b)=>a.name.localeCompare(b.name))
        lastMasked=masked
        status=qsTr("Stichproben · %1 s · %2 offene Datenhinweise").arg(snapshot.horizon).arg(gaps)
        if(!Navigator.hasAviationMapForCurrentLocation)status+=" · "+qsTr("Luftfahrtkartenabdeckung unbestätigt")
        if(Global.liveObstaclesEnabled&&RC.validity(Global.liveObstacleDataset,Date.now())!=="inDates")
            status+=" · "+qsTr("Hindernisdaten fehlen/außerhalb Gültigkeit")
        working=false;snapshot=null;hits=[];route=null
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
                let t=panel.times[panel.station++]
                let c=f.position.atDistanceAndAzimuth(f.speed*t/3600*1852,f.track)
                panel.sample(c,t)
                for(let d of [-1,1])panel.sample(c.atDistanceAndAzimuth(f.width*1852,(f.track+(d<0?270:90))%360),t)
                return
            }
            let d=Global.liveObstacleDataset
            if(Global.liveObstaclesEnabled&&d&&panel.route){
                let end=Math.min(d.points.length,panel.obstacleCursor+1500)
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
            if(panel.enabledMonitor&&!panel.currentFix())panel.reset(qsTr("GPS / Kurs / Geschwindigkeit nicht ausreichend aktuell"),true)
        }
    }
    TextToSpeech { id: voice }
    function speakNew(){
        if(!Global.liveVoiceEnabled||!enabledMonitor||voice.state!==TextToSpeech.Ready)return
        let a=outstanding.filter(a=>!previousSpoken.includes(a.id))
        previousSpoken=outstanding.map(a=>a.id)
        if(!a.length||clock-lastSpoken<15000||NotificationManager.currentVisualNotification)return
        let first=a[0]
        voice.say(first.kind==="airspace"?qsTr("Hinweis Luftraum."):first.kind==="terrain"?qsTr("Hinweis Gelände."):qsTr("Hinweis Hindernis."))
        lastSpoken=clock
    }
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
        previousSpoken=previousSpoken.filter(k=>k!==id)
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
            onClicked: settingsDialog.open()
        }
    }
    Label {
        Layout.fillWidth: true; visible: Global.liveConflictEnabled
        wrapMode: Text.Wrap
        text: (panel.status||qsTr("Prüfung wartet"))+" · "+qsTr("Beta, keine Entwarnung")+
              (Global.liveAirspaceEnabled?"":" · "+qsTr("Luftraum AUS"))+
              (panel.lastMasked?" · "+qsTr("Sektor: %1 Stichproben unterdrückt").arg(panel.lastMasked):"")
        font.pixelSize: 11
    }
    RowLayout {
        Layout.fillWidth: true; visible: !!panel.first&&panel.first.kind==="airspace"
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
    ObstacleFile { id: reader }
    Dialogs.FileDialog {
        id: picker
        title: qsTr("Lokale Hindernisdatei wählen")
        nameFilters: [qsTr("Enroute-Hindernisse (*.json)"),qsTr("Alle Dateien (*)")]
        fileMode: Dialogs.FileDialog.OpenFile
        onAccepted: {
            if(!licenseCheck.checked)return
            let r=reader.read(selectedFile)
            if(r.error){panel.importStatus=r.error;return}
            let d=RC.parseDataset(r.text)
            if(d.error){panel.importStatus=d.error;return}
            Global.liveObstacleDataset=d
            panel.importStatus=qsTr("Datei geladen; Herkunft und Vollständigkeit nicht authentifiziert.")
        }
    }
    Dialog {
        id: settingsDialog
        parent: Overlay.overlay
        x: parent?Math.max(0,(parent.width-width)/2):0
        y: parent?Math.max(0,(parent.height-height)/2):0
        width: parent?Math.min(parent.width-20,560):320
        height: parent?Math.min(parent.height-24,700):500
        modal: true
        title: qsTr("Live-Konflikthinweise (Beta)")
        standardButtons: Dialog.Close
        contentItem: ScrollView {
            clip: true
            ColumnLayout {
                width: settingsDialog.availableWidth
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Nur sichtbare Karte, aktuelle GPS-Daten, gerade Kurs-/Vertikalgeschwindigkeitsprojektion. Keine Luftraumfreigabe oder Kollisionsschutzfunktion; Karten, NOTAM, Funk und Höhen unabhängig prüfen.") }
                Switch { text: qsTr("Live-Hinweise aktiv"); checked: Global.liveConflictEnabled; onToggled: Global.liveConflictEnabled=checked }
                Switch { text: qsTr("Gelände"); checked: Global.liveTerrainEnabled; onToggled: Global.liveTerrainEnabled=checked }
                Switch { text: qsTr("Hindernisse"); checked: Global.liveObstaclesEnabled; onToggled: Global.liveObstaclesEnabled=checked }
                Switch { text: qsTr("Lufträume"); checked: Global.liveAirspaceEnabled; onToggled: Global.liveAirspaceEnabled=checked }
                Switch { text: qsTr("Akustische Hinweise (Sprache)"); checked: Global.liveVoiceEnabled; onToggled: Global.liveVoiceEnabled=checked }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("Vorhersage %1 s · seitlicher Prüfabstand %2 NM · vertikaler Prüfabstand %3 ft. Keine Mindestabstände.").arg(Global.liveHorizonSeconds).arg(Global.liveHorizontalNM.toFixed(2)).arg(Global.liveVerticalFeet) }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: qsTr("Sekunden") }
                    SpinBox { from: 30; to: 120; stepSize: 10; value: Global.liveHorizonSeconds; onValueModified: Global.liveHorizonSeconds=value }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: qsTr("Seitlich (0,1 NM)") }
                    SpinBox { from: 1; to: 20; value: Math.round(Global.liveHorizontalNM*10); onValueModified: Global.liveHorizontalNM=value/10 }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: qsTr("Vertikal (ft)") }
                    SpinBox { from: 0; to: 5000; stepSize: 100; value: Global.liveVerticalFeet; onValueModified: Global.liveVerticalFeet=value }
                }
                TextField {
                    Layout.fillWidth: true; placeholderText: qsTr("Aktuelles QNH (hPa, manuell)")
                    text: Global.liveQnhText; inputMethodHints: Qt.ImhFormattedNumbersOnly
                    onTextEdited: Global.liveQnhText=text
                }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: qsTr("FL: Druckhöhe. MSL/AGL-Grenzen: Druckhöhe und QNH-Näherung; GPS-Höhe ist kein Ersatz. Ohne passende Daten horizontale Annäherung als ungeklärt. Druckhöhenquelle nicht separat zeitlich prüfbar.") }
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
                CheckBox { id: licenseCheck; text: qsTr("Lokale Nutzung erlaubt") }
                Button { Layout.fillWidth: true; enabled: licenseCheck.checked; text: qsTr("Hindernisdatei importieren"); onClicked: picker.open() }
                Button { Layout.fillWidth: true; visible: !!Global.liveObstacleDataset; text: qsTr("Hindernisdatei entfernen"); onClicked: Global.liveObstacleDataset=null }
                Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: panel.importStatus }
            }
        }
    }
}
