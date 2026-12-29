// SPDX-License-Identifier: GPL-3.0-or-later
// Native planner; the shared workspace never falls back to synthetic content.
import QtCore
import QtQml
import QtQml.Models
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtPositioning
import QtLocation
import akaflieg_freiburg.enroute
import "../../items"
import "../../dialogs"
import "../RouteProfile.js" as RP
import "../../items/WindForecastMath.js" as WindMath
import "../AircraftProfileData.js" as AircraftData
import "SimpleFlightPlan.js" as Engine
import "NbgProfileAdapter.js" as Profile
import "NbgRouteAdapter.js" as Route
import "NbgTrialBridge.js" as Bridge
import "PlanningState.js" as State
import "TrialPresentation.js" as Trial
import "RunwayReference.js" as Reference

Page {
    id: page
    title: qsTr("Flugplanung")
    Material.accent:"#23686b"
    Material.primary:"#1f474a"
    Material.theme:Material.Light
    property angle staticAngle
    property speed staticSpeed
    property string adoptedRoute: ""
    property string adoptedAircraft: ""
    property bool syncingNative: false
    property var initialPlan: ({})
    property int initialTab: 0
    property string notice: ""
    property var planningCamera:null
    property var undoEdit: null
    signal focusLegRequested(int index)
    property real profileQnh: NaN
    property var profileSamples: []
    property var sampleQueue: []
    property int sampleCursor: 0
    property string sampledRoute: ""
    property bool profileLoaded: false
    property string profileStatus: ""
    Settings {
        id: previousSettings
        // Read old defaults on the isolated app, never migrate/delete old records.
        category:"NiederbergFlightPlanningV1"
        property string rememberedJson:""
        property string planJson:""
        property string planAircraftSignature:""
    }
    Settings {
        id: draftSettings
        category:"NbgTrialPlanningV2"
        property string draftJson:""
        property string flightInputsJson:""
    }
    FlightPlanningReport{id:pdfReport}
    property bool initialized: false
    property int revision: 0
    property double nowEpoch: Date.now()/1000
    property var session: Bridge.sessionForRoute(State.demo(),[],null,{},"",0)
    property var template: Bridge.blankTemplate(Profile.adapt({},{}),{},null,null,null)
    readonly property var nativeProfile: AircraftData.fromAircraft(Navigator.aircraft)
    readonly property string aircraftSnapshot: JSON.stringify(nativeProfile)
    readonly property var nativePath: Navigator.flightRoute.geoPath
    readonly property string routeIdentity: WindMath.routeKey(nativePath)
    readonly property string nativeWaypointKey: waypointToken()
    readonly property string aircraftKey: AircraftData.aircraftPreferenceKey(nativeProfile)
    readonly property var routeBriefingLocations: briefingLocations()
    readonly property var departureWeather: routeBriefingLocations.length&&routeBriefingLocations[0].index===0?routeBriefingLocations[0]:({})
    readonly property real effectiveProfileQnh: State.finite(profileQnh)?profileQnh:State.finite(departureWeather.qnh)?departureWeather.qnh:NaN
    readonly property var displayTrajectory: Engine.visualTrajectory(calculationInput,calculation,departureWeather.oat)
    readonly property bool hasDraft: !!Bridge.matchingDraft(draftSettings.draftJson,nativeWaypointKey,aircraftSnapshot)
    function airfieldForStage(stage){
        const pts=Navigator.flightRoute.waypoints
        const index=Bridge.runwayWaypointIndex(stage,pts.length)
        return index>=0?pts[index]:null
    }
    function runwayOptionsForStage(stage){
        const wp=airfieldForStage(stage)
        if(!wp||!wp.isValid)return []
        return Bridge.runwayOptions(wp.tabularDescription)
    }
    function openRunwayReference(stage){
        if(stage!=="takeoff"&&stage!=="landing")return
        const wp=airfieldForStage(stage)
        // The dialog captures the requested stage and the exact route-specific
        // choices together. Changing the route invalidates the planKey.
        runwayDialog.init(stage,runwayOptionsForStage(stage),wp&&wp.isValid?wp.shortName:"Kein Routenendpunkt",!!wp&&wp.isValid,wp&&wp.isValid?wp.coordinate.altitude:NaN,effectiveProfileQnh,stage==="takeoff"?departureWeather:({}))
    }
    function requestRunwayWeather(stage){
        const wp=airfieldForStage(stage)
        if(wp&&wp.isValid)WeatherDataProvider.requestPlanningWeather(wp)
    }
    readonly property var profileSummary: Bridge.profileSummary(sampledRoute===nativeWaypointKey?profileSamples:[],route.legs,calculation.route.phases,effectiveProfileQnh,
        (a,t,q)=>RP.band(a,t,q))
    function waypointToken(){
        return JSON.stringify(Array.from(Navigator.flightRoute.waypoints).map(w=>[w.shortName,w.coordinate.latitude,w.coordinate.longitude,w.coordinate.altitude]))
    }
    readonly property var nativeRows: {
        const legs=Navigator.flightRoute.legs
        return Array.from(legs).map(l=>({name:l.startPoint.shortName+" → "+l.endPoint.shortName,
            distance:l.distance.toNM(),track:l.TC.toDEG(),a:l.startPoint.coordinate,b:l.endPoint.coordinate,startName:l.startPoint.shortName,endName:l.endPoint.shortName}))
    }
    readonly property var nativeNames: Array.from(Navigator.flightRoute.waypoints).map(w=>w.shortName)
    readonly property var cachedWeather: WindMath.decode(ForecastWindProvider.planningSnapshot)
    readonly property var route: Route.fromSnapshot(nativeRows,session.altitudeFt,session.legAltitudes,
        template.route.departureElevationFtMSL,template.route.arrivalElevationFtMSL,template.route.mode,routeIdentity)
    readonly property var wx: forecastForPlan()
    readonly property var calculationInput: Bridge.flightInput(session,template,route,routeIdentity,wx.wind,wx.key,nowEpoch,effectiveProfileQnh)
    readonly property var calculation: Engine.calculate(calculationInput)
    readonly property var viewSnapshot: {
        try {
        const view=Trial.project(session,calculation,calculationInput)
        if(wx.reason){view.windSummary=wx.reason;view.briefing.weather=wx.reason}
        view.routeKey=nativeWaypointKey
        view.phaseTrajectory=displayTrajectory.phases
        view.phaseTrajectoryKind=displayTrajectory.kind
        view.phaseTrajectoryLabel=displayTrajectory.label
        view.profileQnhSource=State.finite(profileQnh)?"QNH manuell":departureWeather.station?"QNH "+departureWeather.station:"QNH fehlt"
        view.canUndo=!!undoEdit&&undoEdit.after===nativeWaypointKey
        view.profileStatus=profileStatus;view.profileDataGaps=profileSummary.gaps;view.profileUnknownBounds=profileSummary.unknownBands
        view.briefing.terrain=profileLoaded&&sampledRoute===nativeWaypointKey?profileSummary.count+" Stichproben · "+profileSummary.gaps+" Geländelücken · "+
            profileSummary.unknownBands+" Luftraumgrenzen unaufgelöst":profileStatus||"Noch nicht geladen"
        view.briefing.notam=(Qt.formatDateTime(NOTAMProvider.lastUpdate,"dd.MM.yyyy HH:mm")||"Stand unbekannt")+" · Originaltexte einzeln prüfen"
        view.briefing.airfields="Lokale Kartendaten · Originalunterlagen prüfen"
        view.issues=view.issues.concat(profileSummary.issues)
        if(profileLoaded&&sampledRoute===nativeWaypointKey&&(profileSummary.gaps||profileSummary.unknown||profileSummary.unknownBands))
            view.issues=view.issues.concat([{id:"map-coverage",category:"Datenqualität",severity:"unknown",leg:null,text:"Kartengrundlage teilweise ungeprüft",
                detail:profileSummary.gaps+" Geländelücken · "+profileSummary.unknown+" Abtastungen ohne Luftraumdaten · "+profileSummary.unknownBands+" nicht aufgelöste Höhenbegrenzungen"}])
        view.rawIssues=(view.rawIssues||[]).concat(profileSummary.issues)
        view.briefingLocations=routeBriefingLocations
        view.aircraft=nativeProfile.name||view.aircraft
        if(AircraftData.validRunwayTable(nativeProfile.runwayTableJson)){
            const refs=JSON.parse(nativeProfile.runwayTableJson)
            for(const stage of ["takeoff","landing","alternate"])
                view.runway[stage].profileReferenceCount=refs.filter(r=>r.stage===stage).length
        }
        view.notice=notice
        view.hasSavedDraft=hasDraft
        return view
        } catch(e) {
            console.error("NBG_PLANNER_SNAPSHOT: "+e)
            return State.unavailableNative(nativeNames||[],nativeProfile?nativeProfile.name:"")
        }
    }
    Timer{interval:30000;running:page.visible&&page.initialized;repeat:true;onTriggered:page.nowEpoch=Date.now()/1000}

    Timer{
        interval:30;repeat:true;running:page.visible&&page.sampleQueue.length>0&&page.sampledRoute===page.nativeWaypointKey
        onTriggered:page.sampleChunk()
    }
    Connections {
        target:GeoMapProvider
        function onTerrainMapTilesChanged(){if(page.initialized)page.queueProfile()}
        function onGeoJSONChanged(){if(page.initialized){page.queueProfile();workspace.reloadMap()}}
        function onStyleFileURLChanged(){if(page.initialized)workspace.reloadMap()}
    }
    function queueProfile(){
        profileSamples=[];sampleCursor=0;profileLoaded=false
        sampledRoute=nativeWaypointKey
        sampleQueue=RP.positions(nativeRows,500)
        profileStatus=sampleQueue.length?"Lokale Karten werden abgetastet …":"Route für Geländeprofil anlegen"
    }
    function sampleChunk(){
        if(sampledRoute!==nativeWaypointKey){queueProfile();return}
        let chunk=[]
        for(let i=0;i<4&&sampleCursor<sampleQueue.length;i++,sampleCursor++){
            const p=sampleQueue[sampleCursor],l=nativeRows[p.index]
            const c=l&&l.a.isValid&&l.b.isValid?l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)*p.fraction,l.a.azimuthTo(l.b)):QtPositioning.coordinate()
            let terrain=NaN,spaces=[],known=false
            if(c.isValid){
                try{terrain=GeoMapProvider.terrainElevationAMSL(c).toFeet()}catch(e){}
                try{
                    for(const a of GeoMapProvider.airspacesAtPosition(c))if(a.isValid)spaces.push({name:String(a.name),category:String(a.CAT),
                        lower:String(a.lowerBound),upper:String(a.upperBound),min:String(a.lowerBoundMin),max:String(a.upperBoundMax)})
                    known=true
                }catch(e){}
            }
            chunk.push({distance:p.distance,leg:p.index,terrain:State.finite(terrain)?terrain:null,spaces:spaces,known:known})
        }
        profileSamples=profileSamples.concat(chunk)
        if(sampleCursor>=sampleQueue.length){sampleQueue=[];profileLoaded=true;profileStatus="Lokale Routenmittellinie · Stichproben"}
    }
    function briefingLocations(){
        // Only local cached station data; no implicit network request.
        const tick=nowEpoch,downloading=WeatherDataProvider.downloading,reports=WeatherDataProvider.METARs
        const wp=Array.from(Navigator.flightRoute.waypoints),out=[]
        for(let i=0;i<wp.length;i++){
            const w=wp[i]
            if(i!==0&&i!==wp.length-1&&w.category!=="AD")continue
            let m={}
            try{m=WeatherDataProvider.planningMetar(w)||{}}catch(e){}
            const decoded=Bridge.decodeMetar(m.raw)
            out.push({index:i,name:w.shortName,role:i===0?"Start":i===wp.length-1?"Ziel":"Zwischenplatz",
                metar:m.raw||"",station:m.station||"",exact:m.exact===true,time:m.time||"",distance:m.distance,
                decoded:decoded.lines,oat:decoded.oat,qnh:State.finite(m.qnh)?m.qnh:decoded.qnh})
        }
        return out
    }
    function coordinateAtDistance(distance){
        if(!State.finite(distance)||distance<0)return QtPositioning.coordinate()
        let left=distance
        for(const l of nativeRows){
            if(!State.finite(l.distance)||l.distance<=0)return QtPositioning.coordinate()
            if(left<=l.distance+1e-8)return l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)*Math.min(1,left/l.distance),l.a.azimuthTo(l.b))
            left-=l.distance
        }
        return QtPositioning.coordinate()
    }
    readonly property var phaseMarkers:{
        const phases=displayTrajectory.kind==="schematic"?[]:displayTrajectory.phases,out=[]
        for(let i=0;i<phases.length-1;i++){
            const p=phases[i],next=phases[i+1]
            const name=p.name==="Steigen"&&next.name==="Reise"?"TOC":p.name==="Reise"&&next.name==="Sinken"?"TOD":""
            if(name){const c=coordinateAtDistance(p.endNM);if(c.isValid)out.push({name:name,coordinate:c})}
        }
        return out
    }
    function localInputDefaults(){
        // Read old local preferences as unconfirmed inputs only. No old
        // planner module, computation, settings migration or file write.
        return Bridge.initialLoadPreferences(nativeProfile,aircraftKey,
            previousSettings.rememberedJson,previousSettings.planJson,
            previousSettings.planAircraftSignature,initialPlan)
    }
    function invalidateConditions(){
        const t=JSON.parse(JSON.stringify(template))
        t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1;template=t
    }
    function saveDraft(){
        if(!routeIdentity){notice="Zuerst Route mit mindestens zwei Wegpunkten anlegen.";return}
        draftSettings.draftJson=JSON.stringify(Bridge.savedDraft(nativeWaypointKey,aircraftSnapshot,session,template,profileQnh))
        draftSettings.sync()
        notice="Planungsentwurf lokal gespeichert; Handbuchreferenzen bleiben neu zu prüfen."
    }
    function restoreDraft(){
        const d=Bridge.matchingDraft(draftSettings.draftJson,nativeWaypointKey,aircraftSnapshot)
        if(!d){notice="Kein passender Entwurf für diese Route und dieses Flugzeug.";return}
        const h=Bridge.nativeHeights(routeIdentity,routeIdentity,d.heights.commonFt,d.heights.legAltitudes,nativeRows.length)
        const restored=d.template
        const current=Profile.adapt(nativeProfile,{nativeProfile:true})
        restored.profile=current
        if(!Object.prototype.hasOwnProperty.call(restored.plan,"performanceOatC")){
            restored.plan.performanceOatC=null
            restored.route.mode=Bridge.blankTemplate(current,{},null,null,null).route.mode
        }
        if(!current.cruiseProfiles.some(p=>p.id===restored.plan.cruiseProfileId))restored.plan.cruiseProfileId="normal"
        if(restored.route.mode==="curve"&&!current.planningCurve||restored.route.mode==="nativeCurve"&&!current.nativeCurve||restored.route.mode==="allowances"&&!current.phaseAllowance)restored.route.mode="phased"
        template=restored;rememberCurrentInputs()
        session=Bridge.sessionForRoute(State.demo(),nativeNames,h.commonFt,h.legAltitudes,dateLabel(template.plan.departureUtcSec),session.revision+1)
        profileQnh=State.finite(d.qnh)?d.qnh:NaN
        writeNativeHeights();ForecastWindProvider.planningDepartureEpoch=State.finite(template.plan.departureUtcSec)?template.plan.departureUtcSec:NaN
        writeNativeWind();invalidateConditions()
        notice="Lokaler Entwurf geladen; Anwendbarkeit und aktuelle Wetter-/Pistenbedingungen prüfen."
    }
    function savePdf(){
        if(viewSnapshot.presentationError){notice="PDF nicht verfügbar: Planungsberechnung fehlgeschlagen.";return}
        const t=Trial.reportText(viewSnapshot,new Date().toISOString())
        const bytes=pdfReport.render(t)
        if(bytes.byteLength===0||bytes.length===0){notice="PDF konnte nicht erzeugt werden.";return}
        FileExchange.saveContent(bytes,"application/pdf","pdf","Enroute-NBG-Testplanung")
    }
    function routeEdited(){
        // A geometry change invalidates leg-specific altitude mappings. Never
        // use the previous route's manual wind; cached forecast is re-sampled.
        ForecastWindProvider.bindPlanningRoute(routeIdentity)
        initFromNative(false);queueProfile()
        notice="Route geändert · individuelle Abschnittshöhen und Pistenreferenzen erneut prüfen."
    }
    function commitRouteEdit(action){
        const fr=Navigator.flightRoute,n=fr.size,i=action.index
        let undo=null
        if(action.type==="route.append"){
            if(!action.wp||!action.wp.isValid||n>=100||!fr.canAppend(action.wp))return
            fr.append(action.wp);undo={kind:"remove",index:n}
        }else if(action.type==="route.insert"){
            if(!Number.isInteger(i)||i<0||i>=n-1||n>=100||!action.wp||!action.wp.isValid||!fr.canInsert(action.wp))return
            fr.append(action.wp);fr.move(n,i+1);undo={kind:"remove",index:i+1}
        }else if(action.type==="route.movePoint"){
            if(!Number.isInteger(i)||i<=0||i>=n-1||!action.wp||!action.wp.isValid||fr.contains(action.wp))return
            undo={kind:"replace",index:i,wp:fr.waypoints[i].copy()};fr.replaceWaypoint(i,action.wp)
        }else if(action.type==="route.remove"){
            if(!Number.isInteger(i)||i<0||i>=n)return
            undo={kind:"insert",index:i,wp:fr.waypoints[i].copy()};fr.removeWaypoint(i)
        }else if(action.type==="route.reorder"){
            if(!Number.isInteger(i)||!Number.isInteger(action.to)||i<0||i>=n||action.to<0||action.to>=n||i===action.to)return
            fr.move(i,action.to);undo={kind:"move",index:action.to,to:i}
        }else return
        undo.after=waypointToken();undoEdit=undo
        routeEdited()
    }
    function undoRoute(){
        const f=Navigator.flightRoute,u=undoEdit
        if(!u||u.after!==waypointToken())return
        if(u.kind==="remove")f.removeWaypoint(u.index)
        else if(u.kind==="replace")f.replaceWaypoint(u.index,u.wp)
        else if(u.kind==="move")f.move(u.index,u.to)
        else if(u.kind==="insert"){let n=f.size;f.append(u.wp);f.move(n,u.index)}
        undoEdit=null;routeEdited()
    }
    function compareHeights(){
        const selected=template.profile.cruiseProfiles.find(p=>p.id===template.plan.cruiseProfileId)
        const h=session.altitudeFt,d=cachedWeather,epoch=template.plan.departureUtcSec
        if(!State.finite(h))return []
        return [-500,0,500].map(delta=>{
            const ft=h+delta
            if(ft<500||ft>15000)return null
            let r=null
            if(template.wind.mode==="forecast"&&d&&WindMath.usable(d,nowEpoch,3)&&State.finite(epoch)&&selected&&selected.speed&&selected.speed.basis==="TAS")
                r=WindMath.planRoute(d,nativePath,epoch,ft,{},selected.speed.kt,selected.fuelLph,d.downloaded)
            return {ft:ft,min:r&&r.ok?r.minutes:null,fuel:r&&r.ok?r.fuelL:null}
        }).filter(x=>x!==null)
    }
    function dateLabel(epoch) {
        if(!Number.isFinite(epoch)||epoch<=0)return ""
        const d=new Date(epoch*1000)
        return Qt.formatDateTime(d,"dd.MM.yyyy HH:mm")
    }
    function initFromNative(resetProfile) {
        const pts=Navigator.flightRoute.waypoints
        const hasEnds=pts.length>=2
        // Native coordinate altitude is MSL metres as used by the existing page;
        // review before applying the fixed performance model.
        ForecastWindProvider.bindPlanningRoute(routeIdentity)
        const ep=ForecastWindProvider.planningDepartureEpoch
        const heights=Bridge.nativeHeights(routeIdentity,ForecastWindProvider.planningRouteKey,
            ForecastWindProvider.planningAltitudeFeet,JSON.parse(ForecastWindProvider.planningLegAltitudesJson),Math.max(0,pts.length-1))
        const dep=hasEnds&&Number.isFinite(pts[0].coordinate.altitude)?pts[0].coordinate.altitude/0.3048:null
        const dest=hasEnds&&Number.isFinite(pts[pts.length-1].coordinate.altitude)?pts[pts.length-1].coordinate.altitude/0.3048:null
        const epoch=Number.isFinite(ep)&&ep>0?ep:null
        const routeChanged=adoptedRoute!==nativeWaypointKey
        // Reset profile inputs only for a newly selected/changed aircraft, not
        // for route signals or regeneration of the same native aircraft.
        resetProfile=resetProfile&&adoptedAircraft!==aircraftSnapshot
        const wind=Bridge.nativeWind(routeIdentity,ForecastWindProvider.planningRouteKey,
            ForecastWindProvider.planningWindMode,Navigator.wind.directionFrom.toDEG(),Navigator.wind.speed.toKN(),
            routeChanged?null:template.wind)
        let t=resetProfile?Bridge.blankTemplate(Profile.adapt(nativeProfile,{nativeProfile:true}),localInputDefaults(),epoch,dep,dest):JSON.parse(JSON.stringify(template))
        if(resetProfile)t=Bridge.restoreFlightInputs(t,draftSettings.flightInputsJson,aircraftKey)
        // Preserve the fields required by the input dialog even in forecast mode.
        t.wind=Object.assign({},t.wind,wind)
        if(!t.wind.manual)t.wind.manual={fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}
        const changed=resetProfile||routeChanged||!Bridge.sameHeights(session,heights)||
            t.plan.departureUtcSec!==epoch||JSON.stringify(t.wind)!==JSON.stringify(template.wind)
        if(changed){
            if(resetProfile||routeChanged){t.route.departureElevationFtMSL=dep;t.route.arrivalElevationFtMSL=dest}
            t.plan.departureUtcSec=epoch;t.profile.phaseConditionsReviewed=false
            t.inputRevision=(t.inputRevision||0)+1;template=t
            let next=Bridge.sessionForRoute(State.demo(),nativeNames,heights.commonFt,
                heights.legAltitudes,dateLabel(ep),session.revision+1)
            if(!routeChanged){next.selectedLeg=session.selectedLeg;next.runway.stage=session.runway.stage}
            session=next;adoptedRoute=nativeWaypointKey;adoptedAircraft=aircraftSnapshot
        }
    }
    function writeNativeHeights(){
        syncingNative=true
        try{
            if(State.finite(session.altitudeFt))
                ForecastWindProvider.setPlanningHeights(routeIdentity,Math.round(session.altitudeFt),JSON.stringify(session.legAltitudes))
            else if(State.finite(session.legAltitudes[String(session.selectedLeg)]))
                ForecastWindProvider.setPlanningLegAltitude(routeIdentity,session.selectedLeg,Math.round(session.legAltitudes[String(session.selectedLeg)]))
        }finally{syncingNative=false}
    }
    function writeNativeWind(){
        ForecastWindProvider.bindPlanningRoute(routeIdentity)
        const w=template.wind
        syncingNative=true
        try{
            if(w.mode==="forecast"||w.mode==="none"){
                ForecastWindProvider.planningWindMode=w.mode
            }else if(w.mode==="stillAir"||(w.mode==="manual"&&State.finite(w.manual.fromDeg)&&State.finite(w.manual.speedKt)&&w.manual.speedKt<=Navigator.wind.maxWindSpeed.toKN())){
                const calm=w.mode==="stillAir"
                let native=Navigator.wind
                native.directionFrom=staticAngle.fromDEG(calm?0:w.manual.fromDeg)
                native.speed=staticSpeed.fromKN(calm?0:w.manual.speedKt)
                Navigator.wind=native
                ForecastWindProvider.planningWindMode="manual"
            }else{
                ForecastWindProvider.planningWindMode="none"
            }
        }finally{syncingNative=false}
    }
    function adoptSharedSession(){
        if(initialized&&!syncingNative)initFromNative(false)
    }
    Connections {
        target:ForecastWindProvider
        function onPlanningSessionChanged(){if(!page.syncingNative)Qt.callLater(page.adoptSharedSession)}
    }
    StackView.onActivated: if(initialized){nowEpoch=Date.now()/1000;adoptSharedSession()}
    onNativeWaypointKeyChanged: if(initialized)Qt.callLater(function(){
        if(!syncingNative&&adoptedRoute!==nativeWaypointKey){initFromNative(false);queueProfile()}
    })
    onAircraftSnapshotChanged: if(initialized)initFromNative(true)
    onCachedWeatherChanged: if(initialized&&template.wind.mode==="forecast"){
        let t=JSON.parse(JSON.stringify(template))
        t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1;template=t
    }
    // If the user goes back from the real route editor, adopt the current
    // selected planning date, route heights and the route again.
    onVisibleChanged: if(visible&&initialized)Qt.callLater(function(){if(visible&&!syncingNative)initFromNative(false)})
    Component.onCompleted:{
        initFromNative(true);initialized=true;queueProfile()
        if(initialTab===2)showRunwayTab()
        else workspace.selectSection(Math.max(0,Math.min(3,initialTab)))
    }
    function showRunwayTab(){workspace.showRunway()}
    function handleBack(){if(workspace.section!==0){workspace.selectSection(0);return true}return false}

    function forecastForPlan(){
        if(template.wind.mode!=="forecast")return {key:"",wind:template.wind}
        const d=cachedWeather, epoch=template.plan.departureUtcSec
        const selected=template.profile.cruiseProfiles.find(p=>p.id===template.plan.cruiseProfileId)
        const key=JSON.stringify([routeIdentity,d?d.downloaded:null,d?d.model:null,epoch,session.altitudeFt,
            session.legAltitudes,selected?selected.id:null,selected?selected.speed:null])
        // Existing provider performs geographic/time/height coverage checks.
        // Use the actually selected true speed. All samples must exist and
        // cached data must be fresh. No network request from this test page.
        function missing(reason){return {key:key,wind:{mode:"forecast",validated:false},reason:reason}}
        if(!Number.isFinite(epoch)||epoch<=0)return missing("Abflugzeit im Winddialog aktualisieren")
        if(!d||!WindMath.usable(d,nowEpoch,3))return missing("Winddaten fehlen oder sind veraltet – im Winddialog abrufen")
        if(!selected||!selected.speed||selected.speed.basis!=="TAS"||!Number.isFinite(selected.speed.kt))return missing("Reisegeschwindigkeit (TAS) fehlt")
        if(route.legs.length!==nativePath.length-1)return missing("Route unvollständig")
        const wp=WindMath.planRoute(d,nativePath,epoch,session.altitudeFt,session.legAltitudes,
            selected.speed.kt,selected.fuelLph,d.downloaded)
        if(!wp||!wp.ok||wp.rows.length!==route.legs.length)return missing("Wind nicht berechenbar – Route, Höhe, Zeit und Wetterabdeckung prüfen")
        const samples=wp.rows.map((w,i)=>({legId:route.legs[i].id,fromDeg:w.wind.direction,speedKt:w.wind.speed}))
        // Average forecast along cruise and estimated cruise time is an
        // approximation; changing the route, altitude, departure or profile
        // resamples. The flight phases assume this same section wind.
        return {key:key,reason:epoch<nowEpoch-60?WindMath.planningWarningText("past"):"",wind:Route.forecastFromSamples(route.legs,samples,
            {validated:true,weatherKey:key,validUntilEpochSec:d.downloaded+10800,
                source:d.model+" · vorhandener Cache / Reiseflug-Stichproben (Schätzung)"})}
    }

    function rememberCurrentInputs(){
        if(!initialized)return
        draftSettings.flightInputsJson=Bridge.rememberFlightInputs(draftSettings.flightInputsJson,aircraftKey,template)
        draftSettings.sync()
    }
    function dispatch(action){
        if(action.type==="draft.save"){saveDraft();return}
        if(action.type==="draft.load"){loadDraftDialog.open();return}
        if(action.type==="pdf.save"){savePdf();return}
        if(action.type==="aircraft.select"){Global.stackView.push(Qt.resolvedUrl("../AircraftLibrary.qml"));return}
        if(action.type==="departure.open"){departureDialog.init();return}
        if(action.type==="profile.qnh"){qnhDialog.open();return}
        if(action.type==="altitude.compare"){heightCompare.open();return}
        if(action.type==="route.search"){searchDialog.open();return}
        if(action.type==="route.undo"){undoRoute();return}
        if(["route.append","route.insert","route.movePoint","route.reorder","route.remove"].includes(action.type)){commitRouteEdit(action);return}
        if(action.type==="map.full"){Global.stackView.pop(null);return}
        if(action.type==="briefing.weatherFetch"){
            const w=Navigator.flightRoute.waypoints[action.index]
            if(w&&w.isValid)WeatherDataProvider.requestPlanningWeather(w)
            return
        }
        if(action.type==="briefing.field"||action.type==="briefing.notam"||action.type==="briefing.weather"){
            const w=Navigator.flightRoute.waypoints[action.index]
            if(!w||!w.isValid)return
            // The original dialogs preserve raw reports and their existing age indications.
            if(action.type==="briefing.notam"){
                nativeDialog.active=false;nativeDialog.setSource(Qt.resolvedUrl("../../dialogs/NotamListDialog.qml"),
                    {waypoint:w,notamList:NOTAMProvider.notams(w)});nativeDialog.active=true
            }else{
                nativeDialog.active=false;nativeDialog.setSource(Qt.resolvedUrl("../../dialogs/WaypointDescription.qml"),{waypoint:w});nativeDialog.active=true
            }
            return
        }
        if(action.type==="briefing.select"){
            const issue=viewSnapshot.issues.find(i=>i.id===action.id)
            if(!issue)return
            let next=JSON.parse(JSON.stringify(session));next.selectedIssue=issue.id
            if(Number.isInteger(issue.leg)&&issue.leg>=0&&issue.leg<nativeRows.length){next.selectedLeg=issue.leg;focusLegRequested(issue.leg)}
            session=next;return
        }
        if(action.type==="native.routeEdit"||action.type==="native.windEdit"){
            // Never overwrite the shared session with a stale page snapshot.
            adoptSharedSession()
            Global.stackView.push(Qt.resolvedUrl("../FlightRouteEditor.qml"),{initialWindTab:action.type==="native.windEdit",planningAccessory:true});return
        }
        if(action.type==="input.open"){inputDialog.open();return}
        if(action.type==="input.set"){
            const next=Trial.applyInput(template,action.path,action.value)
            if(next===template)return
            template=next
            if(action.path.indexOf("plan.loadsKg.")===0||action.path.indexOf("plan.fuel")===0||action.path==="plan.burnOrder"||action.path==="plan.cruiseProfileId")rememberCurrentInputs()
            if(action.path.indexOf("wind.")===0)writeNativeWind()
            return
        }
        if(action.type==="runway.open"){openRunwayReference(action.stage);return}
        if(action.type==="runway.apply"){template=Reference.install(template,calculationInput,calculation,action.stage,action.draft,true).template;return}
        if(["altitude.common","altitude.leg","altitude.clearOverrides","route.selectLeg","runway.stage","briefing.select"].includes(action.type)){
            if(action.type.indexOf("altitude.")===0)adoptSharedSession()
            const prev=session
            session=State.transition(session,action).state
            if(action.type==="route.selectLeg"&&action.focus===true)focusLegRequested(session.selectedLeg)
            if(action.type.indexOf("altitude.")===0&&session.revision!==prev.revision){
                writeNativeHeights()
                let t=JSON.parse(JSON.stringify(template))
                t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1
                template=t
            }
        }
        // No profile persistence or mutation of native aircraft data.
    }
    header: PageHeader {
        height:56+SafeInsets.top
        leftPadding:SafeInsets.left;rightPadding:SafeInsets.right;topPadding:SafeInsets.top
        background:Rectangle{color:"#1f474a"}
        contentItem: RowLayout{
            ToolButton{text:"‹";Accessible.name:"Zurück";onClicked:if(!page.handleBack())Global.stackView.pop()}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:page.width>=900?"enroute NBG  |  Flugplanung":"enroute NBG";font.pixelSize:19;font.bold:true;elide:Text.ElideRight;color:"white"}
            ToolButton{text:"Flugdaten";onClicked:page.dispatch({type:"input.open"})}
            ToolButton {
                text:"⋮";Accessible.name:"Planungsmenü";onClicked:planMenu.open()
                Menu {
                    id:planMenu
                    MenuItem{text:"Entwurf speichern";onTriggered:page.saveDraft()}
                    MenuItem{text:"Entwurf laden";enabled:page.viewSnapshot.hasSavedDraft;onTriggered:loadDraftDialog.open()}
                    MenuItem{text:"Routen öffnen / speichern";onTriggered:page.dispatch({type:"native.routeEdit"})}
                }
            }
        }
    }
    PlanningWorkspace {
        id:workspace
        anchors.fill:parent;anchors.leftMargin:SafeInsets.left;anchors.rightMargin:SafeInsets.right;anchors.bottomMargin:SafeInsets.bottom
        snapshot:page.viewSnapshot;experimentalInputButton:false
        mapComponent: Component {
            Item {
                id: mapPane
                property bool editMode:false
                property var hit:null
                property point dragStart:Qt.point(0,0)
                property point dragEnd:Qt.point(0,0)
                property string dragRoute:""
                property bool initialFitDone:false
                property int lastPointCount:page.nativePath.length
                readonly property bool gestureActive:mapContact.active||mapDrag.active||mapPinch.active||mapMouse.pressed
                function hitAt(point){
                    if(!flightMap.mapReady||width<=0||height<=0)return null
                    const pts=Array.from(page.nativePath).map(c=>{
                        const p=flightMap.fromCoordinate(c,false)
                        return {x:p.x/width,y:p.y/height}
                    })
                    return State.hitTest(pts,point.x,point.y,width,height,20)
                }
                function focusLeg(index){
                    if(index<0||index>=page.nativePath.length-1||!flightMap.mapReady)return
                    const a=page.nativePath[index],b=page.nativePath[index+1]
                    flightMap.center=a.atDistanceAndAzimuth(a.distanceTo(b)/2,a.azimuthTo(b))
                }
                Plugin {
                    id: mapPlugin
                    name: "maplibre"
                    PluginParameter { name: "maplibre.map.styles"; value: GeoMapProvider.styleFileURL }
                }
                function rememberCamera(){
                    if(initialFitDone&&flightMap.mapReady&&flightMap.center.isValid)
                        page.planningCamera={center:flightMap.center,zoom:flightMap.zoomLevel,bearing:flightMap.bearing}
                }
                function fitRoute(){
                    if(!flightMap.mapReady||page.nativePath.length===0||width<1||height<1)return
                    const points=Array.from(page.nativePath)
                    if(points.length<2){flightMap.center=points[0];flightMap.zoomLevel=10;return}
                    let lat=0,sinLon=0,cosLon=0
                    points.forEach(p=>{lat+=p.latitude;sinLon+=Math.sin(p.longitude*Math.PI/180);cosLon+=Math.cos(p.longitude*Math.PI/180)})
                    const middle=QtPositioning.coordinate(lat/points.length,Math.atan2(sinLon,cosLon)*180/Math.PI)
                    flightMap.center=middle
                    let maxDistance=0
                    points.forEach(p=>{maxDistance=Math.max(maxDistance,middle.distanceTo(p))})
                    // Fit conservative route radius about the centre, not just a fixed zoom.
                    flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,Math.min(flightMap.maximumZoomLevel,
                        Math.log2(Math.max(1,Math.min(width,height))*40075016*Math.max(0.1,Math.cos(middle.latitude*Math.PI/180))/(512*Math.max(1000,maxDistance)*2.5))))
                }
                FlightMap {
                    id: flightMap
                    anchors.fill: parent
                    center: page.nativePath.length?page.nativePath[0]:PositionProvider.lastValidCoordinate.isValid?
                        PositionProvider.lastValidCoordinate:QtPositioning.coordinate(0,0)
                    zoomLevel:page.nativePath.length||PositionProvider.lastValidCoordinate.isValid?9:2
                    Component.onCompleted: plugin=mapPlugin
                    Connections {
                        target: flightMap
                        function onMapReadyChanged(){if(flightMap.mapReady&&!mapPane.initialFitDone){
                            const camera=page.planningCamera
                            if(camera&&camera.center.isValid){flightMap.center=camera.center;flightMap.zoomLevel=camera.zoom;flightMap.bearing=camera.bearing}
                            else mapPane.fitRoute()
                            mapPane.initialFitDone=true
                        }}
                        function onCenterChanged(){mapPane.rememberCamera()}
                        function onZoomLevelChanged(){mapPane.rememberCamera()}
                        function onBearingChanged(){mapPane.rememberCamera()}
                    }
                    PointHandler {id:mapContact;target:null}
                    DragHandler {
                        id: mapDrag
                        target:null;minimumPointCount:1;maximumPointCount:1
                        enabled:!mapMouse.pressed&&!mapPinch.active
                        grabPermissions:PointerHandler.CanTakeOverFromItems|PointerHandler.ApprovesTakeOverByHandlersOfDifferentType
                        // Qt's translationChanged signal supplies the incremental
                        // delta, whereas activeTranslation is cumulative.
                        onTranslationChanged:function(delta){
                            if(active&&!mapPinch.active&&flightMap.mapReady)flightMap.pan(-delta.x,-delta.y)
                        }
                    }
                    PinchHandler {
                        id:mapPinch
                        target:null;enabled:!mapMouse.pressed
                        minimumPointCount:2;maximumPointCount:2
                        grabPermissions:PointerHandler.CanTakeOverFromAnything
                        property real startZoom
                        property geoCoordinate anchor
                        function alignAnchor(){
                            if(active&&flightMap.mapReady&&anchor.isValid)
                                flightMap.alignCoordinateToPoint(anchor,centroid.position)
                        }
                        onActiveChanged:if(active){
                            startZoom=flightMap.zoomLevel
                            anchor=flightMap.toCoordinate(centroid.position,false)
                        }
                        onScaleChanged:if(active){
                            flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,Math.min(flightMap.maximumZoomLevel,startZoom+Math.log2(activeScale)))
                            alignAnchor()
                        }
                        onTranslationChanged:if(active)alignAnchor()
                    }
                    TapHandler{
                        enabled:!mapPane.editMode
                        onTapped:function(eventPoint,button){
                            const h=mapPane.hitAt(eventPoint.position)
                            if(h&&h.kind==="leg")page.dispatch({type:"route.selectLeg",index:h.index})
                        }
                    }
                    MapPolyline{
                        line.width:7;line.color:"#bd922d"
                        path:{
                            const i=page.session.selectedLeg
                            return i>=0&&i<page.nativePath.length-1?[page.nativePath[i],page.nativePath[i+1]]:[]
                        }
                    }
                    MapPolyline{
                        line.width:3;line.color:"#ff00ff"
                        path:{
                            const i=page.session.selectedLeg
                            return i>=0&&i<page.nativePath.length-1?[page.nativePath[i],page.nativePath[i+1]]:[]
                        }
                    }
                    MapItemView{
                        model:page.phaseMarkers
                        delegate:MapQuickItem{
                            id:phaseMarker
                            required property var modelData
                            coordinate:modelData.coordinate;anchorPoint.x:5;anchorPoint.y:5
                            sourceItem:Row{
                                spacing:3
                                Rectangle{width:10;height:10;radius:5;color:"#23686b";border.color:"white"}
                                Label{text:phaseMarker.modelData.name+(page.displayTrajectory.kind==="calculated"?" · Plan":" · Schätzung");font.pixelSize:10;color:"#203638";padding:2;background:Rectangle{color:"white";radius:3}}
                            }
                        }
                    }
                    MapItemView {
                        model:page.nativeNames
                        delegate:MapQuickItem{
                            id:wpMarker
                            required property int index
                            required property string modelData
                            coordinate:page.nativePath[index]||QtPositioning.coordinate()
                            anchorPoint.x:8;anchorPoint.y:8
                            sourceItem:Row{
                                spacing:3
                                Rectangle{width:16;height:16;radius:8;color:"white";border.color:"#c42bbb";border.width:2
                                    Label{anchors.centerIn:parent;font.pixelSize:9;font.bold:true;color:"#c42bbb";text:wpMarker.index===0?"A":wpMarker.index===page.nativeNames.length-1?"B":wpMarker.index}}
                                Label{text:wpMarker.modelData;font.pixelSize:10;font.bold:true;color:"#203638";padding:2;background:Rectangle{color:"white";radius:3}}
                            }
                        }
                    }
                }
                Connections {
                    target:page
                    function onNativeWaypointKeyChanged(){
                        if(mapPane.lastPointCount<2&&page.nativePath.length>=2)Qt.callLater(mapPane.fitRoute)
                        mapPane.lastPointCount=page.nativePath.length;mapPane.hit=null;dragCanvas.requestPaint()
                    }
                    function onFocusLegRequested(index){mapPane.focusLeg(index)}
                }
                Canvas{
                    id:dragCanvas;anchors.fill:parent
                    visible:mapPane.hit!==null
                    onPaint:{
                        const c=getContext("2d");c.reset()
                        if(!mapPane.hit)return
                        const h=mapPane.hit,i=h.index,start=h.kind==="leg"?i:i-1,end=h.kind==="leg"?i+1:i+1
                        if(start<0||end>=page.nativePath.length)return
                        const a=flightMap.fromCoordinate(page.nativePath[start],false),b=flightMap.fromCoordinate(page.nativePath[end],false),d=mapPane.dragEnd
                        c.strokeStyle="#c42bbb";c.lineWidth=3;c.beginPath();c.moveTo(a.x,a.y);c.lineTo(d.x,d.y);c.lineTo(b.x,b.y);c.stroke()
                        c.fillStyle="white";c.beginPath();c.arc(d.x,d.y,7,0,Math.PI*2);c.fill();c.stroke()
                    }
                }
                MouseArea{
                    id:mapMouse;anchors.fill:parent;enabled:mapPane.editMode&&flightMap.mapReady
                    preventStealing:true
                    onPressed:function(mouse){
                        mapPane.hit=mapPane.hitAt(Qt.point(mouse.x,mouse.y))
                        if(!mapPane.hit){mouse.accepted=false;return}
                        mapPane.dragRoute=page.nativeWaypointKey
                        mapPane.dragStart=Qt.point(mouse.x,mouse.y);mapPane.dragEnd=mapPane.dragStart;dragCanvas.requestPaint()
                    }
                    onPositionChanged:function(mouse){if(pressed&&mapPane.hit){mapPane.dragEnd=Qt.point(mouse.x,mouse.y);dragCanvas.requestPaint()}}
                    onReleased:function(mouse){
                        const h=mapPane.hit
                        if(h&&mapPane.dragRoute===page.nativeWaypointKey&&Math.hypot(mouse.x-mapPane.dragStart.x,mouse.y-mapPane.dragStart.y)>=12){
                            const c=flightMap.toCoordinate(Qt.point(mouse.x,mouse.y),false)
                            const c2=flightMap.toCoordinate(Qt.point(mouse.x+12,mouse.y),false)
                            if(c.isValid&&c2.isValid){
                                const w=GeoMapProvider.closestWaypoint(c,c2)
                                if(w.isValid)page.dispatch({type:h.kind==="leg"?"route.insert":"route.movePoint",index:h.index,wp:w})
                            }
                        }else if(h&&h.kind==="leg")page.dispatch({type:"route.selectLeg",index:h.index})
                        mapPane.hit=null;dragCanvas.requestPaint()
                    }
                    onCanceled:{mapPane.hit=null;dragCanvas.requestPaint()}
                }
                Label {
                    anchors.centerIn:parent;width:parent.width-24;horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap
                    visible:!flightMap.mapReady
                    text:flightMap.error!==Map.NoError?"Karte nicht verfügbar: "+flightMap.errorString:"Enroute-Karte wird geladen…"
                }
                Row{
                    anchors.left:parent.left;anchors.top:parent.top;anchors.margins:4;spacing:4
                    ToolButton{
                        icon.source:"/icons/material/ic_layers.svg";Accessible.name:"Kartenebenen";onClicked:layerMenu.open()
                        Menu{
                            id:layerMenu
                            MenuItem{text:"Enroute-Karte";onTriggered:{GeoMapProvider.currentRasterMap="";flightMap.clearData()}}
                            Instantiator{
                                model:GeoMapProvider.availableRasterMaps
                                delegate:MenuItem{
                                    required property string modelData
                                    text:modelData;checkable:true;checked:GeoMapProvider.currentRasterMap===modelData
                                    onTriggered:{GeoMapProvider.currentRasterMap=modelData;flightMap.clearData()}
                                }
                                onObjectAdded:(index,object)=>layerMenu.insertItem(index+1,object)
                                onObjectRemoved:(index,object)=>layerMenu.removeItem(object)
                            }
                        }
                    }
                }
                Column{
                    anchors.right:parent.right;anchors.top:parent.top;anchors.margins:4;spacing:3
                    ToolButton{text:"+";Accessible.name:"Vergrößern";onClicked:flightMap.zoomLevel=Math.min(flightMap.maximumZoomLevel,flightMap.zoomLevel+1)}
                    ToolButton{text:"−";Accessible.name:"Verkleinern";onClicked:flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,flightMap.zoomLevel-1)}
                    ToolButton{text:"N";Accessible.name:"Nord / Route zentrieren";onClicked:{flightMap.bearing=0;mapPane.fitRoute()}}
                }
                Row{
                    anchors.left:parent.left;anchors.bottom:parent.bottom;anchors.margins:4;spacing:3
                    Button{
                        text:mapPane.editMode?"Ziehen beenden":"Route ziehen";font.pixelSize:11;checkable:true;checked:mapPane.editMode
                        onClicked:mapPane.editMode=!mapPane.editMode
                    }
                }
                Label{
                    visible:mapPane.editMode;anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.bottomMargin:48
                    text:"Linie oder Zwischenpunkt ziehen · Start/Ziel über Liste";font.pixelSize:10;wrapMode:Text.Wrap;padding:4
                    background:Rectangle{color:"#edffffff";radius:4}
                }
            }
        }
        profileComponent: Component {
            DemoProfile{snapshot:page.viewSnapshot;samples:page.sampledRoute===page.nativeWaypointKey?page.profileSamples:[];qnh:page.effectiveProfileQnh;loaded:page.profileLoaded&&page.sampledRoute===page.nativeWaypointKey;sampleStatus:page.profileStatus;onIntent:action=>page.dispatch(action)}
        }
        onIntent:action=>page.dispatch(action)
    }
    Loader{
        id:nativeDialog
        active:false
        onLoaded:if(item)item.open()
    }
    Dialog {
        id:loadDraftDialog;modal:true;title:"Lokalen Entwurf laden?"
        anchors.centerIn:Overlay.overlay;standardButtons:Dialog.Ok|Dialog.Cancel
        width:Math.min(420,Overlay.overlay.width-24)
        Label{width:parent.width;wrapMode:Text.Wrap;text:"Aktuelle Eingaben werden durch den gespeicherten Entwurf ersetzt. Handbuchreferenzen und Bestätigungen werden nicht wiederhergestellt."}
        onAccepted:page.restoreDraft()
    }
    Dialog{
        id:departureDialog;modal:true;title:"Abflug (Ortszeit)";standardButtons:Dialog.Ok|Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(360,Overlay.overlay.width-24)
        function init(){
            const d=State.finite(page.template.plan.departureUtcSec)?new Date(page.template.plan.departureUtcSec*1000):new Date()
            dateInput.text=Qt.formatDate(d,"dd.MM.yyyy");timeInput.text=Qt.formatTime(d,"HH:mm");open()
        }
        ColumnLayout{
            anchors.left:parent.left;anchors.right:parent.right
            TextField{id:dateInput;Layout.fillWidth:true;placeholderText:"TT.MM.JJJJ"}
            TextField{id:timeInput;Layout.fillWidth:true;placeholderText:"HH:mm"}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";text:"Lokalzeit des Geräts. Windvorhersage wird für die gewählte UTC-Zeit ausgewertet."}
        }
        onAccepted:{
            const epoch=WindMath.localDeparture(dateInput.text,timeInput.text)
            if(!State.finite(epoch)){page.notice="Datum oder Uhrzeit ungültig.";return}
            ForecastWindProvider.planningDepartureEpoch=epoch;page.initFromNative(false)
        }
    }
    Dialog{
        id:qnhDialog;modal:true;title:"QNH für Streckenprofil";standardButtons:Dialog.Ok|Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(380,Overlay.overlay.width-24)
        onOpened:qnhInput.text=State.finite(page.profileQnh)?String(page.profileQnh):""
        ColumnLayout {
            anchors.left:parent.left;anchors.right:parent.right
            TextField{id:qnhInput;Layout.fillWidth:true;placeholderText:"QNH hPa (optional)";inputMethodHints:Qt.ImhFormattedNumbersOnly}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"FL-Grenzen werden nur mit gültigem QNH näherungsweise in MSL dargestellt. Leeres Feld: FL-Grenzen bleiben offen."}
        }
        onAccepted:{
            const q=RP.number(qnhInput.text)
            page.profileQnh=State.finite(q)&&q>=800&&q<=1100?q:NaN;page.invalidateConditions()
        }
    }
    Dialog{
        id:heightCompare;modal:true;title:"Höhenvergleich";standardButtons:Dialog.Close
        anchors.centerIn:Overlay.overlay;width:Math.min(440,Overlay.overlay.width-24)
        ColumnLayout {
            anchors.left:parent.left;anchors.right:parent.right
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Einheitliche Reiseflughöhen · nur Reisezeit und Reiseverbrauch aus vorhandenen gültigen Winddaten. Keine Höhenempfehlung oder Geländefreiheitsprüfung."}
            Repeater{
                model:heightCompare.visible?page.compareHeights():[]
                delegate:RowLayout{
                    required property var modelData
                    Layout.fillWidth:true
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:State.fmt(modelData.ft,0,"ft")+" · "+State.fmt(modelData.min,0,"min")+" · "+State.fmt(modelData.fuel,1,"l")}
                    Button{text:"Übernehmen";onClicked:{
                        page.dispatch({type:"altitude.common",ft:modelData.ft});page.dispatch({type:"altitude.clearOverrides"});heightCompare.close()
                    }}
                }
            }
        }
    }
    Dialog{
        id:searchDialog;modal:true;title:"Wegpunkt suchen / hinzufügen";standardButtons:Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(560,Overlay.overlay.width-20);height:Math.min(560,Overlay.overlay.height-40)
        onOpened:searchInput.clear()
        ColumnLayout{
            anchors.fill:parent
            FilterField{id:searchInput;Layout.fillWidth:true;listView:resultList;focus:true;inputMethodHints:Qt.ImhNoPredictiveText}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Wegpunkt ans Routenende anhängen. Zwischenpunkte direkt auf der Karte im Bearbeitungsmodus ziehen."}
            DecoratedListView{
                id:resultList;Layout.fillWidth:true;Layout.fillHeight:true;clip:true
                model: NameFilterProxyModel {
                    sourceModel: WaypointSearchModel {}
                    filterRoleName: "searchKey"
                    filterRoleIsSimplified: true
                    filter: searchInput.filter
                }
                delegate:WordWrappingItemDelegate{
                    required property waypoint waypoint
                    width:resultList.width;text:waypoint.twoLineTitle;icon.source:waypoint.icon
                    onClicked:{page.dispatch({type:"route.append",wp:waypoint});searchDialog.close()}
                }
            }
        }
    }
    TrialInputDialog{
        id:inputDialog;template:page.template;snapshot:page.viewSnapshot
        onIntent:action=>page.dispatch(action)
        onEdit:function(path,value){page.dispatch({type:"input.set",path:path,value:value})}
    }
    TrialRunwayDialog{
        id:runwayDialog;input:page.calculationInput;calculation:page.calculation;synthetic:false
        profileRows:AircraftData.validRunwayTable(page.nativeProfile.runwayTableJson)?JSON.parse(page.nativeProfile.runwayTableJson):[]
        onRequestWeather:stage=>page.requestRunwayWeather(stage)
        onApplyReference:function(stage,draft){page.dispatch({type:"runway.apply",stage:stage,draft:draft})}
    }
}
