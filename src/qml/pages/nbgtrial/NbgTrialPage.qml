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
import "../RouteConflicts.js" as RC
import ".." as Native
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
    property string heightRouteKey: ""
    property var lastLegHeights: ({})
    property string adoptedAircraft: ""
    property string frozenWindRaw: ""
    property var frozenMetars: []
    property bool waitingWind: false
    property int waitingMetar: -1
    property bool mapFull: false
    property bool mapHintsVisible: true
    property bool profileFull: false
    property var initialPlan: ({})
    property int initialTab: 0
    property string notice: ""
    property var planningCamera:null
    property var undoEdit: null
    signal focusLegRequested(int index)
    property real profileQnh: NaN
    property var profileSamples: []
    property bool cloudsEnabled: false
    property var frozenCloudStations: []
    property real cloudSnapshotEpoch: 0
    property real cloudClock: Date.now()/1000
    Timer{interval:60000;repeat:true;running:page.visible&&page.cloudsEnabled;onTriggered:page.cloudClock=Date.now()/1000}
    function refreshClouds(){
        cloudSnapshotEpoch=Date.now()/1000;cloudClock=cloudSnapshotEpoch
        frozenCloudStations=Bridge.cloudStations(Array.from(WeatherDataProvider.planningCloudStations()),cloudSnapshotEpoch)
    }
    readonly property var cloudProfile: {
        if(!cloudsEnabled||!nativeRows.length)return []
        const stations=frozenCloudStations.filter(s=>cloudClock<s.expires&&cloudClock-s.epoch<=5400)
        return RP.positions(nativeRows,250).map(p=>{
            const l=nativeRows[p.index],c=l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)*p.fraction,l.a.azimuthTo(l.b))
            return Object.assign({distance:p.distance},Bridge.cloudAt(c.isValid?{lat:c.latitude,lon:c.longitude}:null,stations))
        })
    }
    readonly property string cloudStatus: {
        const used=Array.from(new Set(cloudProfile.reduce((a,p)=>a.concat(p.sources),[])))
        const missing=cloudProfile.filter(p=>p.status==="unknown"||p.incomplete).length
        return !cloudsEnabled?"Wolken aus":!cloudProfile.length?"Keine Route":!used.length?"Keine aktuellen METARs im 30-NM-Umkreis":
            "METAR, keine Prognose · "+used.join(", ")+" · "+missing+" Stichproben offen"
    }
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
        property string activeJson:""
        property string runwayInputsJson:""
        property string windSnapshotJson:""
        property string acknowledgementsJson:""
    }
    FlightPlanningReport{id:pdfReport}
    property bool initialized: false
    property int revision: 0
    property double nowEpoch: Date.now()/1000
    property double acknowledgementClock: Date.now()/1000
    Timer{interval:60000;repeat:true;running:page.visible;onTriggered:page.acknowledgementClock=Date.now()/1000}
    readonly property string acknowledgementScope: JSON.stringify([nativeWaypointKey,aircraftSnapshot,
        route.legs.map(l=>l.altitudeFtMSL),template.plan,template.wind,template.legWeather,template.route.mode,
        cachedWeather?cachedWeather.downloaded:null,frozenMetars,effectiveProfileQnh,
        Qt.formatDateTime(NOTAMProvider.lastUpdate,"yyyy-MM-dd HH:mm:ss"),wx.reason||""])
    onAcknowledgementScopeChanged: if(initialized){
        // No old confirmations revive after editing and then undoing the plan.
        clearAcknowledgements()
    }
    function clearAcknowledgements(){draftSettings.acknowledgementsJson=""}
    property var session: Bridge.sessionForRoute(State.demo(),[],null,{},"",0)
    property var template: Bridge.blankTemplate(Profile.adapt({},{}),{},null,null,null)
    readonly property var nativeProfile: AircraftData.fromAircraft(Navigator.aircraft)
    readonly property string aircraftSnapshot: JSON.stringify(nativeProfile)
    readonly property var nativePath: Navigator.flightRoute.geoPath
    readonly property string routeIdentity: WindMath.routeKey(nativePath)
    readonly property string nativeWaypointKey: waypointToken()
    readonly property string aircraftKey: AircraftData.aircraftPreferenceKey(nativeProfile)
    readonly property var routeBriefingLocations: frozenMetars
    readonly property var departureWeather: {
        const wp=airfieldForStage("takeoff")
        const key=wp&&wp.isValid?JSON.stringify([wp.shortName,wp.coordinate.latitude,wp.coordinate.longitude]):""
        return Bridge.takeoffWeather(routeBriefingLocations.find(r=>r.key===key)||({}))
    }
    readonly property real effectiveProfileQnh: State.finite(profileQnh)?profileQnh:State.finite(departureWeather.qnh)?departureWeather.qnh:NaN
    readonly property var displayTrajectory: {
        if(calculation.route.phases.length)return Engine.visualTrajectory(calculationInput,calculation,departureWeather.oat)
        // Do not display a different curve than the one used by fuel and log.
        // An allowance-only profile can show a clearly dashed schematic.
        if(calculationInput.route.mode==="allowances"){
            const input=Object.assign({},calculationInput,{profile:Object.assign({},calculationInput.profile,{planningCurve:null,nativeCurve:null})})
            return Engine.visualTrajectory(input,calculation,departureWeather.oat)
        }
        return {phases:[],kind:"targets",label:"Sollhöhen · Flugphasen nicht berechnet"}
    }
    readonly property bool hasDraft: !!Bridge.matchingDraft(draftSettings.draftJson,nativeWaypointKey,aircraftSnapshot)
    function airfieldForStage(stage){
        const pts=Navigator.flightRoute.waypoints
        const index=Bridge.runwayWaypointIndex(stage,pts.length)
        return index>=0?pts[index]:null
    }
    function runwayOptionsForStage(stage){
        const wp=airfieldForStage(stage)
        if(!wp||!wp.isValid)return []
        return Bridge.runwayOptions(wp.tabularDescription,wp.mapRunwayOrientation)
    }
    function runwayFieldKey(stage){
        const wp=airfieldForStage(stage)
        return wp&&wp.isValid?JSON.stringify([aircraftKey,stage,wp.shortName,wp.coordinate.latitude,wp.coordinate.longitude]):""
    }
    function openRunwayReference(stage){
        if(stage!=="takeoff")return
        const wp=airfieldForStage(stage),key=runwayFieldKey(stage)
        const saved=Bridge.runwayDraft(draftSettings.runwayInputsJson,key)
        runwayDialog.fieldKey=key
        runwayDialog.init(stage,runwayOptionsForStage(stage),wp&&wp.isValid?wp.shortName:"Kein Routenendpunkt",!!wp&&wp.isValid,
            wp&&wp.isValid?wp.coordinate.altitude:NaN,departureWeather.qnh,departureWeather,saved)
    }
    function requestRunwayWeather(stage){
        if(stage==="takeoff")requestMetar(0)
    }
    function requestMetar(index){
        const wp=Navigator.flightRoute.waypoints[index]
        if(wp&&wp.isValid){
            waitingMetar=index;WeatherDataProvider.requestPlanningWeather(wp)
            if(!WeatherDataProvider.downloading)Qt.callLater(function(){
                if(page.waitingMetar===index&&!WeatherDataProvider.downloading){page.waitingMetar=-1;page.refreshMetars(index)}
            })
        }
    }
    function refreshMetars(index){
        frozenMetars=Bridge.mergeMetars(frozenMetars,briefingLocations(),index)
        if(cloudsEnabled)refreshClouds()
        rememberActive()
        if(runwayDialog.visible&&runwayDialog.fieldKey===runwayFieldKey("takeoff")){
            runwayDialog.updateWeather(departureWeather)
            runwayDialog.persist()
        }else if(index===0){
            const key=runwayFieldKey("takeoff"),saved=Bridge.runwayDraft(draftSettings.runwayInputsJson,key)
            const wp=airfieldForStage("takeoff")
            if(saved)setRunwayDraft(key,Reference.currentTakeoffDraft(saved,calculation.mass.takeoff,calculationInput.context.planKey,
                wp&&wp.isValid?wp.coordinate.altitude:NaN,departureWeather))
        }
    }
    Connections {
        target:WeatherDataProvider
        function onDownloadingChanged(){if(!WeatherDataProvider.downloading&&page.waitingMetar>=0){
            const index=page.waitingMetar;page.waitingMetar=-1;page.refreshMetars(index)
        }}
    }
    function setRunwayDraft(key,draft){
        if(!key)return
        draftSettings.runwayInputsJson=Bridge.rememberRunway(draftSettings.runwayInputsJson,key,draft)
        draftSettings.sync()
    }
    function takeoffCalculation(input){
        const base=Engine.calculate(input),wp=airfieldForStage("takeoff")
        const saved=Bridge.runwayDraft(draftSettings.runwayInputsJson,runwayFieldKey("takeoff"))
        const options=runwayOptionsForStage("takeoff")
        const selected=saved?options.find(r=>r.id===saved.runwayId):options.length===1?options[0]:null
        const data=Reference.currentTakeoffDraft(Reference.runwayDraftWithMetadata(saved|| (selected?{runwayId:selected.id}:null),selected),
            base.mass.takeoff,input.context.planKey,wp&&wp.isValid?wp.coordinate.altitude:NaN,departureWeather)
        const ref=Reference.recalculateTakeoff(data,input,base,wp&&wp.isValid?wp.coordinate.altitude:NaN,departureWeather)
        // Declared distances are independent of whether takeoff performance
        // is calculable. Manual values and their origin remain visible.
        if(data){
            const declared=Reference.declaredDistances(data,input.context.planKey)
            const runway=ref||{declared:declared}
            base.runways.takeoff=Engine.runwayPlan("takeoff",runway,base.mass.takeoff,input.context)
            base.issues=base.issues.filter(i=>i.stage!=="takeoff").concat(base.runways.takeoff.issues.map(i=>Object.assign({},i,{stage:"takeoff"})))
        }
        base.runways.takeoff.piste=Reference.runwayMetadata(data)
        base.runways.takeoff.windExperiment=Reference.experimentalWindTakeoff(data,input.profile,!!saved)
        return base
    }
    // Use the very same displayed trajectory, including a labelled schematic
    // estimate. The advanced corridor review still requires calculated phases.
    readonly property var groundEndpoints: {
        const dep=airfieldForStage("takeoff"),dest=airfieldForStage("landing")
        const total=nativeRows.reduce((sum,l)=>sum+l.distance,0)
        return RC.groundEndpointRanges(dep&&dep.isValid?dep.category:"",dest&&dest.isValid?dest.category:"",
            template.route.departureElevationFtMSL,template.route.arrivalElevationFtMSL,displayTrajectory.phases,total)
    }
    readonly property var profileSummary: Bridge.profileSummary(sampledRoute===nativeWaypointKey?profileSamples:[],route.legs,displayTrajectory.phases,effectiveProfileQnh,
        (a,t,q)=>RP.band(a,t,q),(d,t,h)=>RC.expectedGroundEndpoint(d,t,h,groundEndpoints))
    function waypointToken(){
        return JSON.stringify(Array.from(Navigator.flightRoute.waypoints).map(w=>[w.shortName,w.coordinate.latitude,w.coordinate.longitude,w.coordinate.altitude]))
    }
    readonly property var nativeRows: {
        const legs=Navigator.flightRoute.legs
        return Array.from(legs).map(l=>({name:l.startPoint.shortName+" → "+l.endPoint.shortName,
            distance:l.distance.toNM(),track:l.TC.toDEG(),a:l.startPoint.coordinate,b:l.endPoint.coordinate,startName:l.startPoint.shortName,endName:l.endPoint.shortName}))
    }
    // Central obstacle catalogue projected into the current route's 1-NM corridor.
    // Yield between batches; discard the previous result on any route/catalogue change.
    readonly property var obstacleCatalogue: Global.liveObstacleDataset
    property var obstacleProjection: []
    property var obstacleWork: []
    property var obstacleLegs: null
    property int obstacleCursor: 0
    property bool obstacleScanRunning: false
    onObstacleCatalogueChanged: if(initialized){clearAcknowledgements();queueObstacleScan()}
    onNativeRowsChanged: if(initialized)queueObstacleScan()
    function queueObstacleScan(){
        obstacleScanRunning=false;obstacleProjection=[];obstacleWork=[];obstacleCursor=0
        obstacleLegs=RC.prepareRoute(nativeRows)
        if(obstacleCatalogue&&obstacleLegs&&obstacleCatalogue.points.length)obstacleScanRunning=true
    }
    Timer{
        interval:16;repeat:true;running:page.obstacleScanRunning
        onTriggered:{
            const points=page.obstacleCatalogue.points
            const stop=Math.min(points.length,page.obstacleCursor+Math.max(1,Math.floor(6000/page.obstacleLegs.length)))
            while(page.obstacleCursor<stop){
                for(const p of RC.profilePoints(points[page.obstacleCursor++],page.obstacleLegs,1))page.obstacleWork.push(p)
            }
            if(page.obstacleCursor>=points.length){
                page.obstacleProjection=page.obstacleWork
                page.obstacleWork=[];page.obstacleScanRunning=false
            }
        }
    }
    readonly property var obstaclePlan: displayTrajectory.kind==="calculated"?RC.phasePlan(displayTrajectory.phases):[]
    readonly property var obstacleIssues: RC.profileObstacleIssues(obstacleProjection,obstaclePlan)
    readonly property string obstacleSummary: !obstacleCatalogue?"Keine zentrale Hindernisdatei · Abdeckung unbekannt":
        obstacleScanRunning?"Zentrale Hindernisse werden geprüft …":
        !obstacleLegs?"Hindernisroute nicht auswertbar":
        obstacleProjection.length+" Punktbegegnungen im 1-NM-Korridor · "+
        (obstaclePlan.length?obstacleIssues.length+" Oberkantenhinweise": "Fluglinie nicht berechnet")+
        (RC.validity(obstacleCatalogue,State.finite(template.plan.departureUtcSec)?template.plan.departureUtcSec*1000:NaN)==="inDates"?"":" · Datum außerhalb Prüfhorizont/ungeklärt")
    readonly property var nativeNames: Array.from(Navigator.flightRoute.waypoints).map(w=>w.shortName)
    readonly property var cachedWeather: WindMath.decode(frozenWindRaw)
    readonly property var route: Route.fromSnapshot(nativeRows,session.altitudeFt,session.legAltitudes,
        template.route.departureElevationFtMSL,template.route.arrivalElevationFtMSL,template.route.mode,routeIdentity)
    readonly property var sectionWeather: Bridge.sectionWeatherFor(template.legWeather,nativeWaypointKey,route.legs)
    readonly property var wx: {
        const base=forecastForPlan()
        const wind=Bridge.overlaySectionWind(base.wind,sectionWeather,route.legs)
        return {key:base.key,wind:wind,reason:wind.mode==="manual"&&route.legs.every(l=>wind.manualByLeg[l.id])?"":base.reason}
    }
    readonly property var calculationInput: {
        const selected=template.profile.cruiseProfiles.find(p=>p.id===template.plan.cruiseProfileId)
        const temperatures=Bridge.legTemperatures(route.legs,template.plan.departureUtcSec,selected&&selected.speed&&selected.speed.basis==="TAS"?selected.speed.kt:null,
            l=>Engine.windFor(l,wx.wind,{weatherKey:wx.key,nowEpochSec:cachedWeather?cachedWeather.downloaded:nowEpoch}),
            (i,time,ft)=>{
                const d=cachedWeather,row=nativeRows[i]
                if(!d||!row||!WindMath.usable(d,d.downloaded,3))return NaN
                const a=row.a,b=row.b
                const mid=a.atDistanceAndAzimuth(a.distanceTo(b)/2,a.azimuthTo(b))
                return WindMath.temperatureAt(d,time,ft,mid.latitude,mid.longitude)
            },template.plan.performanceOatC,departureWeather.oat,sectionWeather)
        const input=Bridge.flightInput(session,template,route,routeIdentity,wx.wind,wx.key,cachedWeather?cachedWeather.downloaded:nowEpoch,effectiveProfileQnh,temperatures)
        // Missing atmospheric data or a cruise profile without a matching
        // curve: retain the documented allowance estimate, never invent rates.
        if(["curve","nativeCurve"].includes(input.route.mode)&&input.profile.phaseAllowance&&
            (!State.finite(input.route.performanceQnh)||!temperatures.complete||input.plan.cruiseProfileId!=="normal"))
            input.route.mode="allowances"
        // Geometric arrival already includes descent to the field; the
        // allowance profile is not added again as a separate fuel item.
        if(["curve","nativeCurve","phased"].includes(input.route.mode)&&input.profile.phaseAllowance&&input.profile.landingAllowanceL===null&&!(input.flightOverrides&&Object.prototype.hasOwnProperty.call(input.flightOverrides,"profile.landingAllowanceL")))
            input.profile.landingAllowanceL=0
        return input
    }
    readonly property var calculation: takeoffCalculation(calculationInput)
    readonly property var viewSnapshot: {
        try {
        const view=Trial.project(session,calculation,calculationInput)
        if(wx.reason){view.windSummary=wx.reason;view.briefing.weather=wx.reason}
        const manualCount=Object.keys(sectionWeather).length
        if(manualCount){view.windSummary+=(view.windSummary?" · ":"")+manualCount+" Abschnitt(e) manuell ergänzt";view.briefing.weather=view.windSummary}
        view.routeKey=nativeWaypointKey
        view.phaseTrajectory=displayTrajectory.phases
        view.phaseTrajectoryKind=displayTrajectory.kind
        view.phaseTrajectoryLabel=displayTrajectory.label
        // Show the actually calculated descending phases, not guessed speed.
        if(displayTrajectory.kind==="calculated"){
            const desc=displayTrajectory.phases.filter(p=>p.name==="Sinken"&&State.finite(p.minutes)&&p.minutes>0&&State.finite(p.fromFtMSL)&&State.finite(p.toFtMSL))
            if(desc.length){
                const minutes=desc.reduce((a,p)=>a+p.minutes,0)
                const rate=desc.reduce((a,p)=>a+Math.max(0,p.fromFtMSL-p.toFtMSL),0)/minutes
                const mode=calculationInput.route.mode,profile=calculationInput.profile
                const curve=mode==="curve"?profile.planningCurve:mode==="nativeCurve"?profile.nativeCurve:null
                const speed=curve?curve.descentSpeed:profile.descent&&profile.descent.speed
                view.descentSummary="Sinken "+Math.round(rate)+" ft/min"+
                    (speed&&State.finite(speed.kt)?" · "+Math.round(speed.kt)+" kt "+speed.basis:"")
            }
        }
        view.profileQnhSource=State.finite(effectiveProfileQnh)?"QNH "+Math.round(effectiveProfileQnh)+(State.finite(profileQnh)?" manuell":departureWeather.station?" "+departureWeather.station:""):"QNH fehlt"
        view.effectiveOatC=calculationInput.route.performanceOatC
        view.oatSource=State.finite(template.plan.performanceOatC)?"manuell":departureWeather.station?"METAR "+departureWeather.station:"keine Rückfallebene"
        view.canUndo=!!undoEdit&&undoEdit.after===nativeWaypointKey
        view.profileStatus=profileStatus;view.profileDataGaps=profileSummary.gaps;view.profileUnknownBounds=profileSummary.unknownBands
        view.briefing.terrain=profileLoaded&&sampledRoute===nativeWaypointKey?profileSummary.count+" Stichproben · "+profileSummary.gaps+" Geländelücken · "+
            profileSummary.unknownBands+" Luftraumgrenzen unaufgelöst"+(profileSummary.ground?" · "+profileSummary.ground+" Stichproben im 100-m-Flugplatzbereich ausgenommen":""):profileStatus||"Noch nicht geladen"
        view.briefing.notam=(Qt.formatDateTime(NOTAMProvider.lastUpdate,"dd.MM.yyyy HH:mm")||"Stand unbekannt")+" · Originaltexte einzeln prüfen"
        view.briefing.airfields="Lokale Kartendaten · Originalunterlagen prüfen"
        view.obstaclePoints=obstacleProjection
        view.obstacleSummary=obstacleSummary
        view.briefing.terrain+=" · "+obstacleSummary
        view.issues=view.issues.concat(profileSummary.issues,obstacleIssues.slice(0,200))
        if(displayTrajectory.kind!=="calculated")view.briefing.terrain+=" · "+(displayTrajectory.phases.length?"Profil-Schätzung":"Nur Sollhöhen, keine berechnete Fluglinie")
        if(obstacleIssues.length>200)view.issues.push({id:"obstacle-list-limit",category:"Datenqualität",severity:"unknown",leg:null,
            text:"Hindernishinweise begrenzt",detail:obstacleIssues.length+" Beobachtungen; 200 angezeigt. Erweiterte Streckenprüfung nutzen."})
        if(profileLoaded&&sampledRoute===nativeWaypointKey&&(profileSummary.gaps||profileSummary.unknown||profileSummary.unknownBands))
            view.issues=view.issues.concat([{id:"map-coverage",category:"Datenqualität",severity:"unknown",leg:null,text:"Kartengrundlage teilweise ungeprüft",
                detail:profileSummary.gaps+" Geländelücken · "+profileSummary.unknown+" Abtastungen ohne Luftraumdaten · "+profileSummary.unknownBands+" nicht aufgelöste Höhenbegrenzungen"}])
        view.rawIssues=(view.rawIssues||[]).concat(profileSummary.issues,obstacleIssues.slice(0,200))
        view.issues=view.issues.map(i=>Object.assign({},i,{acknowledgedAt:Bridge.acknowledgementEntry(
            draftSettings.acknowledgementsJson,acknowledgementScope,i,acknowledgementClock)}))
        view.briefingLocations=routeBriefingLocations
        view.aircraft=nativeProfile.name||view.aircraft
        if(AircraftData.validRunwayTable(nativeProfile.runwayTableJson)){
            const refs=JSON.parse(nativeProfile.runwayTableJson)
            for(const stage of ["takeoff","landing","alternate"])
                {const rows=refs.filter(r=>r.stage===stage);view.runway[stage].profileReferenceCount=rows.length;view.runway[stage].profileReferenceRows=rows}
        }
        view.notice=notice
        view.hasSavedDraft=hasDraft
        return view
        } catch(e) {
            console.error("NBG_PLANNER_SNAPSHOT: "+e)
            return State.unavailableNative(nativeNames||[],nativeProfile?nativeProfile.name:"")
        }
    }

    Timer{
        interval:30;repeat:true;running:page.visible&&page.sampleQueue.length>0&&page.sampledRoute===page.nativeWaypointKey
        onTriggered:page.sampleChunk()
    }
    Connections {
        target:GeoMapProvider
        function onTerrainMapTilesChanged(){if(page.initialized){page.clearAcknowledgements();page.queueProfile()}}
        function onGeoJSONChanged(){if(page.initialized){page.clearAcknowledgements();page.queueProfile();workspace.reloadMap()}}
        function onStyleFileURLChanged(){if(page.initialized)workspace.reloadMap()}
    }
    function queueProfile(){
        profileSamples=[];sampleCursor=0;profileLoaded=false
        sampledRoute=nativeWaypointKey
        sampleQueue=RP.terrainPositions(nativeRows,500)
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
        const wp=Array.from(Navigator.flightRoute.waypoints),out=[]
        for(let i=0;i<wp.length;i++){
            const w=wp[i]
            if(i!==0&&i!==wp.length-1&&!RC.isAerodromeCategory(w.category))continue
            let m={}
            try{m=WeatherDataProvider.planningMetar(w)||{}}catch(e){}
            const decoded=Bridge.decodeMetar(m.raw)
            out.push({key:JSON.stringify([w.shortName,w.coordinate.latitude,w.coordinate.longitude]),index:i,name:w.shortName,role:i===0?"Start":i===wp.length-1?"Ziel":"Zwischenplatz",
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
    function issueCoordinate(issue){
        if(!issue)return QtPositioning.coordinate()
        if(issue.category==="Hindernis"&&State.finite(issue.lat)&&State.finite(issue.lon))
            return QtPositioning.coordinate(issue.lat,issue.lon)
        return coordinateAtDistance(State.finite(issue.worstNM)?issue.worstNM:issue.firstNM)
    }
    readonly property var phaseMarkers:{
        const phases=displayTrajectory.kind==="calculated"?displayTrajectory.phases:[],out=[]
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
    function publishNativeHeights(){
        const h=Bridge.nativeHeightPayload(session,routeIdentity,nativeRows.length)
        if(h)ForecastWindProvider.setPlanningHeights(h.routeKey,h.commonFt,JSON.stringify(h.overrides))
    }
    function resetRouteOnly(){
        // Keep aircraft, loading, fuel, departure, weather cache and runway inputs.
        waitingWind=false;waitingMetar=-1;undoEdit=null;clearAcknowledgements()
        const common=session.altitudeFt
        heightRouteKey="";lastLegHeights={}
        Navigator.flightRoute.clear()
        const t=JSON.parse(JSON.stringify(template))
        t.route.departureElevationFtMSL=null;t.route.arrivalElevationFtMSL=null;t.legWeather={}
        t.inputRevision=(t.inputRevision||0)+1;template=t
        session=Bridge.sessionForRoute(State.demo(),[],common,{},dateLabel(t.plan.departureUtcSec),session.revision+1)
        adoptedRoute=nativeWaypointKey;adoptedAircraft=aircraftSnapshot
        ForecastWindProvider.bindPlanningRoute("")
        rememberActive();queueProfile()
        notice="Route zurückgesetzt. Übrige Planungseingaben bleiben erhalten."
    }
    function deleteDraft(){
        // Explicit new flight: remove only the planner's draft/flight state.
        // Saved aircraft profiles and externally saved route files are untouched.
        waitingWind=false;waitingMetar=-1;undoEdit=null;profileQnh=NaN;draftSettings.acknowledgementsJson=""
        frozenWindRaw="";frozenMetars=[];heightRouteKey="";lastLegHeights={}
        draftSettings.draftJson="";draftSettings.windSnapshotJson="";draftSettings.runwayInputsJson=""
        Navigator.flightRoute.clear()
        const p=Profile.adapt(nativeProfile,{nativeProfile:true})
        const fresh=Bridge.blankTemplate(p,{},null,null,null)
        fresh.route.mode=Bridge.preferredPhaseMode(p)
        template=fresh;session=Bridge.sessionForRoute(State.demo(),[],null,{},"",session.revision+1)
        adoptedRoute=nativeWaypointKey;adoptedAircraft=aircraftSnapshot
        // Explicit empty record prevents migration from reloading old flight inputs.
        rememberCurrentInputs();rememberActive()
        mapFull=false;workspace.fullMap=false;profileFull=false;workspace.fullProfile=false
        workspace.profileOpen=false;workspace.selectSection(0);queueProfile()
        notice=""
    }
    function restoreDraft(){
        const d=Bridge.matchingDraft(draftSettings.draftJson,nativeWaypointKey,aircraftSnapshot)
        if(!d){notice="Kein passender Entwurf für diese Route und dieses Flugzeug.";return}
        const h=Bridge.nativeHeights(routeIdentity,routeIdentity,d.heights.commonFt,d.heights.legAltitudes,nativeRows.length)
        let restored=d.template
        const current=Profile.adapt(nativeProfile,{nativeProfile:true})
        restored.profile=Bridge.blankTemplate(current,{},null,null,null).profile
        restored=Bridge.restoreOverrides(restored,restored.flightOverrides)
        if(!Object.prototype.hasOwnProperty.call(restored.plan,"performanceOatC")){
            restored.plan.performanceOatC=null
            restored.route.mode=Bridge.blankTemplate(current,{},null,null,null).route.mode
        }
        if(!current.cruiseProfiles.some(p=>p.id===restored.plan.cruiseProfileId))restored.plan.cruiseProfileId="normal"
        if(restored.route.mode==="curve"&&!current.planningCurve||restored.route.mode==="nativeCurve"&&!current.nativeCurve||restored.route.mode==="allowances"&&!current.phaseAllowance)restored.route.mode="phased"
        template=restored;rememberCurrentInputs()
        session=Bridge.sessionForRoute(State.demo(),nativeNames,h.commonFt,h.legAltitudes,dateLabel(template.plan.departureUtcSec),session.revision+1)
        profileQnh=State.finite(d.qnh)?d.qnh:NaN
        publishNativeHeights();if(State.finite(template.plan.departureUtcSec))ForecastWindProvider.planningDepartureEpoch=template.plan.departureUtcSec
        rememberActive()
        notice="Lokaler Entwurf geladen; Anwendbarkeit und aktuelle Wetter-/Pistenbedingungen prüfen."
    }
    function showFlightStartError(title, message){
        flightStartErrorDialog.title=title
        flightStartErrorDialog.message=message
        flightStartErrorDialog.open()
    }
    function startPlannedFlight(){
        // Planning requires no live position; the transition to live navigation does.
        // Accept valid position data from any supported source, including FLARM.
        if(!PositionProvider.receivingPositionInfo){
            showFlightStartError(qsTr("Keine aktuelle Position"),
                qsTr("Flugstart nicht möglich. GPS bzw. Standortfreigabe einschalten oder externe Positionsquelle prüfen. Sobald eine gültige Position verfügbar ist, erneut auf „Flug starten“ tippen. Deine Flugplanung bleibt erhalten."))
            return
        }
        const transfer=Bridge.navigationSnapshot(calculation,calculationInput,Date.now()/1000)
        if(!transfer){
            showFlightStartError(qsTr("Flugplanung unvollständig"),
                qsTr("Flugplanung nicht übernommen: vollständige Abschnittshöhen, gültige Winddaten und Reisezeiten prüfen."))
            return
        }
        publishNativeHeights()
        if(State.finite(template.plan.departureUtcSec))ForecastWindProvider.planningDepartureEpoch=template.plan.departureUtcSec
        if(!Navigator.activateFlightPlan(JSON.stringify(transfer))){
            showFlightStartError(qsTr("Flugstart nicht möglich"),
                qsTr("Flugplanung konnte nicht sicher übernommen werden. Route und Winddaten prüfen und erneut versuchen."))
            return
        }
        Global.stackView.pop(null)
    }
    function savePdf(){
        if(viewSnapshot.presentationError){notice="PDF nicht verfügbar: Planungsberechnung fehlgeschlagen.";return}
        const snapshot=viewSnapshot,input=calculationInput
        const samples=sampledRoute===nativeWaypointKey?profileSamples:[]
        const extras={departure:input.plan.departureUtcSec,coords:[],samples:samples.map(s=>({distance:s.distance,terrain:s.terrain})),
            legDistances:nativeRows.map(r=>r.distance),profileRegions:RP.paintOrder(RP.visualRegions(samples,effectiveProfileQnh)).map(r=>({name:RP.regionLabel(r),category:r.category,lower:r.lower,upper:r.upper,color:r.style.line,echo:!!r.clippedEcho,priority:RP.regionPriority(r),
                parts:r.parts.map(p=>({left:p.left,right:p.right,lo:p.lo,hi:Number.isFinite(p.hi)?p.hi:60000,drawLo:p.drawLo!==false,drawHi:p.drawHi!==false}))})),
            cloudProfile:cloudsEnabled?cloudProfile:[],
            loads:[],tanks:[],notams:[],clouds:[]}
        const wp=Array.from(Navigator.flightRoute.waypoints),seen={}
        for(const w of wp){
            extras.coords.push([w.coordinate.latitude,w.coordinate.longitude])
            try{
                const list=NOTAMProvider.notams(w)
                if(list.isValid)for(const n of Array.from(list.notams)){
                    if(!n.isValid||seen[n.identifier])continue
                    seen[n.identifier]=true
                    extras.notams.push({place:w.shortName,id:n.identifier,text:n.text,
                        start:Qt.formatDateTime(n.effectiveStart,"yyyy-MM-dd HH:mm t"),end:Qt.formatDateTime(n.effectiveEnd,"yyyy-MM-dd HH:mm t")})
                }
            }catch(err){}
        }
        for(const st of input.profile.weight.stations||[])extras.loads.push([st.label||st.name||st.id,State.fmt(input.plan.loadsKg[st.id],1,"")])
        extras.loads.unshift(["Leermasse",State.fmt(input.profile.weight.emptyKg,1,"")])
        for(const tank of input.profile.tanks||[])extras.tanks.push([tank.label||tank.name||tank.id,State.fmt(input.plan.fuelUsableL[tank.id],1,"")])
        if(cloudsEnabled){
            const used=new Set(cloudProfile.reduce((a,p)=>a.concat(p.sources),[]))
            extras.clouds=frozenCloudStations.filter(c=>used.has(c.station)&&Date.now()/1000<c.expires&&Date.now()/1000-c.epoch<=5400)
        }
        const raster=GeoMapProvider.planningRasterMap(wp.map(w=>({name:w.shortName,lat:w.coordinate.latitude,lon:w.coordinate.longitude})))
        extras.mapSource=raster.source||"";extras.mapAttribution=raster.attribution||""
        const plots=Trial.reportPlots(snapshot,extras)
        extras.plotKeys=Object.keys(plots)
        if(extras.mapSource&&!extras.plotKeys.includes("route"))extras.plotKeys.push("route")
        const t=Trial.reportHtml(snapshot,new Date().toISOString(),extras)
        const bytes=pdfReport.renderHtml(t,JSON.stringify(plots),raster.image||null)
        if(bytes.byteLength===0||bytes.length===0){notice="PDF konnte nicht erzeugt werden.";return}
        FileExchange.saveContent(bytes,"application/pdf","pdf","Enroute-NBG-Testplanung")
    }
    function routeEdited(){
        initFromNative(false);queueProfile()
        notice=""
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
        }else if(action.type==="route.destination"){
            if(!action.wp||!action.wp.isValid||fr.contains(action.wp))return
            if(n<2){if(!fr.canAppend(action.wp))return;fr.append(action.wp);undo={kind:"remove",index:n}}
            else{undo={kind:"replace",index:n-1,wp:fr.waypoints[n-1].copy()};fr.replaceWaypoint(n-1,action.wp)}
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
            if(template.wind.mode==="forecast"&&d&&WindMath.usable(d,d.downloaded,3)&&State.finite(epoch)&&selected&&selected.speed&&selected.speed.basis==="TAS")
                r=WindMath.planRoute(d,nativePath,epoch,ft,{},selected.speed.kt,selected.fuelLph,d.downloaded)
            return {ft:ft,min:r&&r.ok?r.minutes:null,fuel:r&&r.ok?r.fuelL:null}
        }).filter(x=>x!==null)
    }
    function dateLabel(epoch) {
        if(!Number.isFinite(epoch)||epoch<=0)return ""
        const d=new Date(epoch*1000)
        return Qt.formatDateTime(d,"dd.MM.yyyy HH:mm")
    }
    // The old Enroute session supplies defaults once on migration only.
    // No shared planningSessionChanged subscription or automatic re-adoption.
    // Explicit planner edits publish route-scoped heights to the legacy editor.
    function initFromNative(resetProfile){
        const pts=Navigator.flightRoute.waypoints,hasEnds=pts.length>=2
        const dep=hasEnds&&Number.isFinite(pts[0].coordinate.altitude)?pts[0].coordinate.altitude/0.3048:null
        const dest=hasEnds&&Number.isFinite(pts[pts.length-1].coordinate.altitude)?pts[pts.length-1].coordinate.altitude/0.3048:null
        const first=!initialized,routeChanged=adoptedRoute!==nativeWaypointKey
        const aircraftChanged=first||adoptedAircraft!==aircraftSnapshot
        if(!first&&!routeChanged&&!aircraftChanged)return
        const saved=first?Bridge.readActive(draftSettings.activeJson):null
        let common=session.altitudeFt, overrides=heightRouteKey?lastLegHeights:session.legAltitudes,oldKey=heightRouteKey||adoptedRoute
        let epoch=template.plan.departureUtcSec,wind=template.wind
        if(first){
            if(saved){
                common=saved.commonFt;overrides=saved.legAltitudes;oldKey=saved.routeKey
                epoch=saved.departureUtcSec;wind=saved.wind;profileQnh=State.finite(saved.qnh)?saved.qnh:NaN
                frozenMetars=Array.isArray(saved.metars)?saved.metars:[]
            }else{
                const h=Bridge.nativeHeights(routeIdentity,ForecastWindProvider.planningRouteKey,
                    ForecastWindProvider.planningAltitudeFeet,JSON.parse(ForecastWindProvider.planningLegAltitudesJson),nativeRows.length)
                common=h.commonFt;overrides=h.legAltitudes;oldKey=nativeWaypointKey
                epoch=ForecastWindProvider.planningDepartureEpoch
                wind=Bridge.nativeWind(routeIdentity,ForecastWindProvider.planningRouteKey,
                    ForecastWindProvider.planningWindMode,Navigator.wind.directionFrom.toDEG(),Navigator.wind.speed.toKN(),null)
            }
            frozenWindRaw=saved?draftSettings.windSnapshotJson:(draftSettings.windSnapshotJson||ForecastWindProvider.planningSnapshot)
            if(frozenWindRaw&&!draftSettings.windSnapshotJson)draftSettings.windSnapshotJson=frozenWindRaw
        }
        let t=aircraftChanged?Bridge.blankTemplate(Profile.adapt(nativeProfile,{nativeProfile:true}),localInputDefaults(),epoch,dep,dest):JSON.parse(JSON.stringify(template))
        if(aircraftChanged){
            t=Bridge.restoreFlightInputs(t,draftSettings.flightInputsJson,aircraftKey)
            t.route.mode=Bridge.preferredPhaseMode(t.profile)
            if(saved&&saved.aircraftKey===aircraftKey&&["phased","allowances","curve","nativeCurve","cruiseOnly"].includes(saved.mode)){
                if(saved.mode==="phased"||saved.mode==="cruiseOnly"||saved.mode==="allowances"&&t.profile.phaseAllowance||saved.mode==="curve"&&t.profile.planningCurve||saved.mode==="nativeCurve"&&t.profile.nativeCurve)
                    t.route.mode=saved.mode
                t.plan.performanceOatC=State.finite(saved.performanceOatC)?saved.performanceOatC:t.plan.performanceOatC
            }
        }
        t.legWeather=first&&saved&&saved.routeKey===nativeWaypointKey?saved.legWeather||{}:!routeChanged?template.legWeather||{}:{}
        t.wind=Object.assign({},t.wind,wind)
        if(!t.wind.manual)t.wind.manual={fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}
        t.route.departureElevationFtMSL=dep;t.route.arrivalElevationFtMSL=dest
        t.plan.departureUtcSec=State.finite(epoch)&&epoch>0?epoch:null
        const heights=Bridge.explicitHeights(oldKey,nativeWaypointKey,common,overrides)
        const next=Bridge.sessionForRoute(State.demo(),nativeNames,common,heights,dateLabel(t.plan.departureUtcSec),session.revision+1)
        if(!routeChanged&&session.selectedLeg>=0&&session.selectedLeg<nativeRows.length)next.selectedLeg=session.selectedLeg
        template=t;session=next;adoptedRoute=nativeWaypointKey;adoptedAircraft=aircraftSnapshot
        if(nativeRows.length){heightRouteKey=nativeWaypointKey;lastLegHeights=heights}
        else if(oldKey){heightRouteKey=oldKey;lastLegHeights=overrides}
        if(pts.length)frozenMetars=Bridge.mergeMetars(frozenMetars,briefingLocations(),-1)
        if(!first||saved)publishNativeHeights()
        rememberActive()
    }
    function rememberActive(){
        if(!initialized)return
        // Native route restoration can be asynchronous. Do not overwrite
        // the saved leg identities with an empty/one-point startup route.
        if(nativeRows.length){heightRouteKey=nativeWaypointKey;lastLegHeights=session.legAltitudes}
        const persistedSession=nativeRows.length?session:Object.assign({},session,{legAltitudes:lastLegHeights})
        draftSettings.activeJson=Bridge.activeDraft(heightRouteKey||nativeWaypointKey,persistedSession,template,profileQnh,frozenMetars,aircraftKey)
        draftSettings.sync()
    }
    function acceptWindSnapshot(){
        if(!waitingWind)return
        const raw=ForecastWindProvider.planningSnapshot
        if(WindMath.decode(raw)){
            frozenWindRaw=raw;draftSettings.windSnapshotJson=raw;draftSettings.sync()
        }
        waitingWind=false
    }
    Connections {
        target:ForecastWindProvider
        function onPlanningSnapshotChanged(){page.acceptWindSnapshot()}
        function onBusyChanged(){if(!ForecastWindProvider.busy&&page.waitingWind)Qt.callLater(function(){
            if(page.waitingWind){page.waitingWind=false;page.notice="Windabruf beendet; vorhandener Stand bleibt erhalten."}
        })}
    }
    function requestWind(){
        const area=WindMath.requestArea(nativePath)
        if(!area||ForecastWindProvider.busy){notice="Windabruf momentan nicht möglich.";return}
        dispatch({type:"input.set",path:"wind.mode",value:"forecast"})
        waitingWind=true;ForecastWindProvider.requestPlanning(area.lat,area.lon,area.spacing,"icon_eu")
        if(!ForecastWindProvider.busy)Qt.callLater(function(){
            if(page.waitingWind&&!ForecastWindProvider.busy){page.waitingWind=false;page.notice="Windabruf nicht gestartet; gespeicherte Daten bleiben erhalten."}
        })
    }
    function useCachedWind(){
        const raw=ForecastWindProvider.snapshot
        if(!WindMath.decode(raw))return
        frozenWindRaw=raw;draftSettings.windSnapshotJson=raw
        dispatch({type:"input.set",path:"wind.mode",value:"forecast"});draftSettings.sync()
    }
    StackView.onActivated: if(initialized){nowEpoch=Date.now()/1000;initFromNative(false)}
    onNativeWaypointKeyChanged: if(initialized)Qt.callLater(function(){
        if(adoptedRoute!==nativeWaypointKey){initFromNative(false);queueProfile()}
    })
    onAircraftSnapshotChanged: if(initialized)Qt.callLater(function(){initFromNative(true)})
    Component.onCompleted:{
        initFromNative(true);initialized=true;rememberActive();queueProfile();queueObstacleScan()
        if(initialTab===2)showRunwayTab()
        else workspace.selectSection(Math.max(0,Math.min(3,initialTab)))
    }
    function showRunwayTab(){workspace.showRunway()}
    function handleBack(){if(profileFull){profileFull=false;workspace.fullProfile=false;return true}if(mapFull){mapFull=false;workspace.fullMap=false;return true}if(workspace.section!==0){workspace.selectSection(0);return true}return false}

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
        if(!d||!WindMath.usable(d,d.downloaded,3))return missing("Winddaten fehlen – im Winddialog abrufen")
        if(!selected||!selected.speed||selected.speed.basis!=="TAS"||!Number.isFinite(selected.speed.kt))return missing("Reisegeschwindigkeit (TAS) fehlt")
        if(route.legs.length!==nativePath.length-1)return missing("Route unvollständig")
        const wp=WindMath.planRoute(d,nativePath,epoch,session.altitudeFt,session.legAltitudes,
            selected.speed.kt,selected.fuelLph,d.downloaded)
        if(!wp||!wp.ok||wp.rows.length!==route.legs.length)return missing("Wind nicht berechenbar – Route, Höhe, Zeit und Wetterabdeckung prüfen")
        const samples=wp.rows.map((w,i)=>({legId:route.legs[i].id,fromDeg:w.wind.direction,speedKt:w.wind.speed}))
        // Average forecast along cruise and estimated cruise time is an
        // approximation; changing the route, altitude, departure or profile
        // resamples. The flight phases assume this same section wind.
        return {key:key,reason:!WindMath.usable(d,Date.now()/1000,3)?"Winddaten älter als 3 h · gespeicherte Schätzung":epoch<nowEpoch-60?WindMath.planningWarningText("past"):"",wind:Route.forecastFromSamples(route.legs,samples,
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
        if(action.type==="draft.delete"){deleteDraftDialog.open();return}
        if(action.type==="pdf.save"){savePdf();return}
        if(action.type==="aircraft.select"){Global.stackView.push(Qt.resolvedUrl("../AircraftLibrary.qml"));return}
        if(action.type==="departure.open"){departureDialog.init();return}
        if(action.type==="profile.qnh"){qnhDialog.open();return}
        if(action.type==="profile.clouds"){cloudsEnabled=!cloudsEnabled;if(cloudsEnabled)refreshClouds();return}
        if(action.type==="profile.cloudRefresh"){refreshClouds();return}
        if(action.type==="altitude.compare"){heightCompare.open();return}
        if(action.type==="route.search"){searchDialog.open();return}
        if(action.type==="route.undo"){undoRoute();return}
        if(action.type==="route.reset"){resetRouteDialog.open();return}
        if(["route.append","route.insert","route.movePoint","route.reorder","route.remove","route.destination"].includes(action.type)){commitRouteEdit(action);return}
        if(action.type==="map.full"){mapFull=!mapFull;workspace.fullMap=mapFull;return}
        if(action.type==="profile.full"){profileFull=!profileFull;workspace.fullProfile=profileFull;return}
        if(action.type==="briefing.weatherFetch"){
            requestMetar(action.index);return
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
        if(action.type==="briefing.acknowledge"||action.type==="briefing.reopen"){
            const issue=viewSnapshot.issues.find(i=>i.id===action.id)
            if(!issue)return
            acknowledgementClock=Date.now()/1000
            draftSettings.acknowledgementsJson=Bridge.setAcknowledgement(draftSettings.acknowledgementsJson,
                acknowledgementScope,issue,acknowledgementClock,action.type==="briefing.acknowledge")
            draftSettings.sync()
            return
        }
        if(action.type==="briefing.conflicts"){conflictDialog.open();return}
        if(action.type==="briefing.clear"){const next=JSON.parse(JSON.stringify(session));next.selectedIssue="";session=next;return}
        if(action.type==="briefing.select"){
            const issue=viewSnapshot.issues.find(i=>i.id===action.id)
            if(!issue)return
            let next=JSON.parse(JSON.stringify(session));next.selectedIssue=issue.id
            if(Number.isInteger(issue.leg)&&issue.leg>=0&&issue.leg<nativeRows.length){next.selectedLeg=issue.leg}
            if(action.target==="map")mapHintsVisible=true
            session=next;if(Number.isInteger(issue.leg))focusLegRequested(issue.leg);return
        }
        if(action.type==="native.routeEdit"){
            Global.stackView.push(Qt.resolvedUrl("../FlightRouteEditor.qml"),{initialWindTab:false,planningAccessory:true});return
        }
        if(action.type==="native.windEdit"){windDialog.open();return}
        if(action.type==="weather.section"){sectionDialog.open();return}
        if(action.type==="weather.section.set"){
            const next=Bridge.sectionWeatherEdit(template.legWeather,nativeWaypointKey,route.legs.length,action.index,action.from,action.speed,action.oat)
            if(!next){sectionDialog.error="Windrichtung und Geschwindigkeit gemeinsam eingeben; Wertebereich prüfen.";return}
            const t=JSON.parse(JSON.stringify(template));t.legWeather=next;t.inputRevision=(t.inputRevision||0)+1
            template=t;rememberActive();sectionDialog.error="";sectionDialog.close();return
        }
        if(action.type==="input.open"){inputDialog.open();return}
        if(action.type==="input.set"){
            const next=Trial.applyInput(template,action.path,action.value)
            if(next===template)return
            if(/^(profile\.(climb\.|descent\.|taxiL$|landingAllowanceL$|reserveFuelLph$)|plan\.performanceOatC$)/.test(action.path)){
                const value=action.path.split(".").reduce((o,k)=>o[k],next)
                next.flightOverrides=Object.assign({},next.flightOverrides||{})
                next.flightOverrides[action.path]=value
            }
            template=next
            if(action.path.indexOf("plan.")===0||action.path.indexOf("profile.")===0)rememberCurrentInputs()
            rememberActive()
            return
        }
        if(action.type==="runway.windExperiment"){
            const key=runwayFieldKey("takeoff"),saved=Bridge.runwayDraft(draftSettings.runwayInputsJson,key)
            if(saved)setRunwayDraft(key,Object.assign({},saved,{windExperiment:action.enabled===true}))
            return
        }
        if(action.type==="runway.open"){openRunwayReference(action.stage);return}
        if(action.type==="runway.apply"){setRunwayDraft(runwayDialog.fieldKey,action.draft);return}
        if(["altitude.common","altitude.leg","altitude.clearOverrides","route.selectLeg","runway.stage","briefing.select"].includes(action.type)){
            const prev=session
            session=State.transition(session,action).state
            if(action.type==="route.selectLeg"&&action.focus===true)focusLegRequested(session.selectedLeg)
            if(action.type.indexOf("altitude.")===0&&session.revision!==prev.revision){
                let t=JSON.parse(JSON.stringify(template))
                t.inputRevision=(t.inputRevision||0)+1
                template=t
                // Materialize the individual heights; commonFt is only a
                // default for newly introduced legs.
                let next=JSON.parse(JSON.stringify(session))
                next.legAltitudes=Bridge.explicitHeights(nativeWaypointKey,nativeWaypointKey,next.altitudeFt,next.legAltitudes)
                session=next;publishNativeHeights();rememberActive()
            }
        }
        // No profile persistence or mutation of native aircraft data.
    }
    header: PageHeader {
        height:page.profileFull?0:56+SafeInsets.top
        visible:!page.profileFull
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
                    MenuItem{text:"Flug starten";enabled:page.nativeRows.length>0;onTriggered:page.startPlannedFlight()}
                    MenuSeparator{}
                    MenuItem{text:"Entwurf speichern";onTriggered:page.saveDraft()}
                    MenuItem{text:"Entwurf laden";enabled:page.viewSnapshot.hasSavedDraft;onTriggered:loadDraftDialog.open()}
                    MenuItem{text:"Entwurf löschen";onTriggered:deleteDraftDialog.open()}
                    MenuSeparator{}
                    MenuItem{text:"Routen öffnen / speichern";onTriggered:page.dispatch({type:"native.routeEdit"})}
                    Menu {
                        title:"Erweiterte Funktionen"
                        MenuItem{text:"Abschnittswetter manuell";enabled:page.nativeRows.length>0;onTriggered:sectionDialog.open()}
                        MenuItem{text:"Höhenvergleich";enabled:page.nativeRows.length>0&&State.finite(page.session.altitudeFt);onTriggered:heightCompare.open()}
                    }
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
                readonly property var activeIssue:page.viewSnapshot.issues.find(i=>i.id===page.session.selectedIssue)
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
                            const issue=mapPane.activeIssue
                            if(issue&&State.finite(issue.worstNM)){
                                const point=page.issueCoordinate(issue)
                                if(point.isValid){flightMap.center=point;flightMap.zoomLevel=Math.max(flightMap.zoomLevel,Math.min(14,flightMap.maximumZoomLevel))}
                            }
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
                        enabled:!mapPane.editMode&&!mapMouse.pressed&&!mapPinch.active
                        grabPermissions:PointerHandler.CanTakeOverFromItems|PointerHandler.ApprovesTakeOverByHandlersOfDifferentType
                        // Qt's translationChanged signal supplies the incremental
                        // delta, whereas activeTranslation is cumulative.
                        onTranslationChanged:function(delta){
                            if(active&&!mapPinch.active&&flightMap.mapReady)flightMap.pan(-delta.x,-delta.y)
                        }
                    }
                    PinchHandler {
                        id:mapPinch
                        target:null;enabled:!mapPane.editMode&&!mapMouse.pressed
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
                        model:page.mapHintsVisible?page.phaseMarkers:[]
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
                    // Highlight sampled flight-line encounters, not an invented airspace boundary.
                    MapPolyline{
                        line.width:11;line.color:"#80d29a37"
                        path:{
                            const i=mapPane.activeIssue
                            if(!i||!page.mapHintsVisible||!State.finite(i.firstNM)||!State.finite(i.lastNM))return []
                            const start=State.finite(i.searchStartNM)?i.searchStartNM:i.firstNM
                            const end=State.finite(i.searchEndNM)?i.searchEndNM:i.lastNM
                            if(start===end)return []
                            const a=page.coordinateAtDistance(start),b=page.coordinateAtDistance(end)
                            return a.isValid&&b.isValid?[a,b]:[]
                        }
                    }
                    // Red ring at the worst actual terrain sample; ochre band
                    // is only the interval between neighbouring samples.
                    MapPolyline{
                        line.width:5;line.color:"#bd352c"
                        path:{
                            const i=mapPane.activeIssue
                            if(!page.mapHintsVisible||!i||i.category!=="Gelände"||!State.finite(i.firstNM)||!State.finite(i.lastNM)||i.firstNM===i.lastNM)return []
                            const a=page.coordinateAtDistance(i.firstNM),b=page.coordinateAtDistance(i.lastNM)
                            return a.isValid&&b.isValid?[a,b]:[]
                        }
                    }
                    MapQuickItem{
                        id:terrainProblemMarker
                        coordinate:{
                            const i=mapPane.activeIssue
                            return i&&State.finite(i.worstNM)?page.issueCoordinate(i):QtPositioning.coordinate()
                        }
                        visible:page.mapHintsVisible&&coordinate.isValid
                        anchorPoint.x:16;anchorPoint.y:16;z:21
                        sourceItem:Rectangle{
                            width:32;height:32;radius:16
                            color:"#20bd352c";border.color:"#bd352c";border.width:3
                        }
                    }
                    MapItemView{
                        model:page.mapHintsVisible?page.viewSnapshot.issues.filter(i=>Number.isInteger(i.leg)&&i.leg>=0&&i.leg<page.nativeRows.length).map((i,index,all)=>{
                            const l=page.nativeRows[i.leg]
                            const coordinate=State.finite(i.worstNM)||State.finite(i.firstNM)?page.issueCoordinate(i):l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)/2,l.a.azimuthTo(l.b))
                            const offset=all.slice(0,index).filter(j=>j.leg===i.leg&&j.firstNM===i.firstNM).length
                            return {issue:i,coordinate:coordinate,offset:offset}
                        }).filter(i=>i.coordinate.isValid):[]
                        delegate:MapQuickItem{
                            id:hintMarker
                            required property var modelData
                            coordinate:modelData.coordinate;anchorPoint.x:14;anchorPoint.y:32+modelData.offset*28
                            z:20
                            sourceItem:AbstractButton{
                                width:28;height:28
                                Accessible.name:hintMarker.modelData.issue.text
                                background:Rectangle{
                                    radius:14;color:hintMarker.modelData.issue.id===page.session.selectedIssue?"#ffe4a8":"#fffaf0"
                                    border.color:"#a8782d";border.width:hintMarker.modelData.issue.id===page.session.selectedIssue?2:1
                                }
                                contentItem:Label{
                                    text:"⚠";font.pixelSize:17;font.bold:true;color:"#a8782d"
                                    horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
                                }
                                Rectangle{
                                    visible:!!hintMarker.modelData.issue.acknowledgedAt
                                    anchors.right:parent.right;anchors.bottom:parent.bottom;width:12;height:12;radius:6;color:"#34834e"
                                    Label{anchors.centerIn:parent;text:"✓";font.pixelSize:9;color:"white"}
                                }
                                onClicked:{
                                    const next=JSON.parse(JSON.stringify(page.session))
                                    next.selectedIssue=hintMarker.modelData.issue.id
                                    next.selectedLeg=hintMarker.modelData.issue.leg
                                    page.session=next
                                    if(hintMarker.modelData.issue.category==="Gelände"||hintMarker.modelData.issue.category==="Hindernis")page.focusLegRequested(hintMarker.modelData.issue.leg)
                                }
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
                    function onFocusLegRequested(index){
                        const issue=page.viewSnapshot.issues.find(i=>i.id===page.session.selectedIssue)
                        const c=page.issueCoordinate(issue)
                        if(c.isValid&&flightMap.mapReady){
                            flightMap.center=c
                            if(issue&&(issue.category==="Gelände"||issue.category==="Hindernis"))flightMap.zoomLevel=Math.max(flightMap.zoomLevel,Math.min(14,flightMap.maximumZoomLevel))
                        }else mapPane.focusLeg(index)
                    }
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
                        }else if(Math.hypot(mouse.x-mapPane.dragStart.x,mouse.y-mapPane.dragStart.y)<12){
                            const c=flightMap.toCoordinate(Qt.point(mouse.x,mouse.y),false)
                            const c2=flightMap.toCoordinate(Qt.point(mouse.x+18,mouse.y),false)
                            if(c.isValid&&c2.isValid){
                                const wp=GeoMapProvider.closestWaypoint(c,c2)
                                if(wp.isValid){
                                    mapPointDialog.wp=wp
                                    mapPointDialog.leg=h&&h.kind==="leg"?h.index:page.session.selectedLeg
                                    mapPointDialog.open()
                                }
                            }
                        }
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
                Rectangle{
                    visible:page.mapHintsVisible&&!mapPane.editMode
                    anchors.left:parent.left;anchors.leftMargin:56;anchors.top:parent.top;anchors.topMargin:8
                    height:30;width:Math.min(countLabel.implicitWidth+16,Math.max(0,mapPane.width-114))
                    radius:7;color:"#efffffff";border.color:"#9aa9a5"
                    Label{id:countLabel;anchors.centerIn:parent;width:parent.width-12;elide:Text.ElideRight;horizontalAlignment:Text.AlignHCenter
                        text:page.viewSnapshot.issues.filter(i=>!i.acknowledgedAt).length+" offene Hinweise";font.pixelSize:12;color:"#344b48"}
                    TapHandler{onTapped:{if(page.mapFull)page.dispatch({type:"map.full"});workspace.selectSection(1)}}
                }
                Rectangle{
                    id:mapIssueCard
                    visible:page.mapHintsVisible&&!mapPane.editMode&&!!mapPane.activeIssue
                    anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom
                    anchors.leftMargin:6;anchors.rightMargin:6;anchors.bottomMargin:6
                    height:hintBody.implicitHeight+12;radius:8;color:"#fafffdf8";border.color:"#cdb986";z:30
                    Rectangle{width:3;anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;color:"#c18a2b";radius:2}
                    ColumnLayout{
                        id:hintBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:2
                        RowLayout{
                            Layout.fillWidth:true
                            Label{Layout.fillWidth:true;text:mapPane.activeIssue?mapPane.activeIssue.text:"";font.bold:true;font.pixelSize:12;wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight}
                            ToolButton{text:"×";implicitHeight:30;Accessible.name:"Hinweis schließen";onClicked:page.dispatch({type:"briefing.clear"})}
                        }
                        Label{Layout.fillWidth:true;text:mapPane.activeIssue?(mapPane.activeIssue.acknowledgedAt?"Gelesen · weiterhin prüfen · ":"")+mapPane.activeIssue.detail:"";font.pixelSize:11;wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight}
                        ToolButton{text:"Details im Briefing →";font.pixelSize:11;implicitHeight:30;onClicked:{if(page.mapFull)page.dispatch({type:"map.full"});workspace.selectSection(1)}}
                    }
                }
                Rectangle{
                    anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6
                    width:mapTools.implicitWidth+8;height:mapTools.implicitHeight+8
                    color:"#dffafafa";border.color:"#60809393";radius:8
                    Rectangle{anchors.fill:parent;anchors.topMargin:3;anchors.leftMargin:2;z:-1;radius:8;color:"#30000000"}
                    Column{
                    id:mapTools;anchors.centerIn:parent;spacing:1
                    ToolButton{text:"+";Accessible.name:"Vergrößern";onClicked:flightMap.zoomLevel=Math.min(flightMap.maximumZoomLevel,flightMap.zoomLevel+1)}
                    ToolButton{text:"−";Accessible.name:"Verkleinern";onClicked:flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,flightMap.zoomLevel-1)}
                    ToolButton{text:"N";Accessible.name:"Nord / Route zentrieren";onClicked:{flightMap.bearing=0;mapPane.fitRoute()}}
                    ToolButton{text:page.mapFull?"↙":"⛶";Accessible.name:page.mapFull?"Karten-Vollbild beenden":"Karte im Vollbild";onClicked:page.dispatch({type:"map.full"})}
                    ToolButton{text:page.mapHintsVisible?"!":"!̸";checkable:true;checked:page.mapHintsVisible;Accessible.name:page.mapHintsVisible?"Planungshinweise ausblenden":"Planungshinweise einblenden";onClicked:{page.mapHintsVisible=!page.mapHintsVisible;if(!page.mapHintsVisible)page.dispatch({type:"briefing.clear"})}}
                    ToolButton{
                        text:"SYM";Accessible.name:"Kartensymbole ein-/ausblenden"
                        onClicked:symbolMenu.open()
                        Menu{
                            id:symbolMenu
                            MenuItem{text:"Hindernissymbole";checkable:true;checked:Global.mapObstacleSymbolsVisible;onTriggered:Global.mapObstacleSymbolsVisible=!Global.mapObstacleSymbolsVisible}
                            MenuItem{text:"Eigene Wegpunkte";checkable:true;checked:Global.mapUserWaypointsVisible;onTriggered:Global.mapUserWaypointsVisible=!Global.mapUserWaypointsVisible}
                        }
                    }
                    }
                }
                Row{
                    anchors.left:parent.left;anchors.bottom:parent.bottom;anchors.margins:4;spacing:3
                    visible:!mapIssueCard.visible
                    Button{
                        text:mapPane.editMode?"Ziehen beenden":"Route ziehen";font.pixelSize:11;checkable:true;checked:mapPane.editMode
                        onClicked:mapPane.editMode=!mapPane.editMode
                    }
                }
                Label{
                    visible:mapPane.editMode;anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.bottomMargin:48
                    text:"Linie ziehen oder Punkt antippen · zum Zoomen Bearbeitung beenden";font.pixelSize:10;wrapMode:Text.Wrap;padding:4
                    background:Rectangle{color:"#edffffff";radius:4}
                }
            }
        }
        profileComponent: Component {
            DemoProfile{snapshot:page.viewSnapshot;fullScreen:page.profileFull;cloudsEnabled:page.cloudsEnabled;cloudProfile:page.cloudProfile;cloudStatus:page.cloudStatus;samples:page.sampledRoute===page.nativeWaypointKey?page.profileSamples:[];qnh:page.effectiveProfileQnh;loaded:page.profileLoaded&&page.sampledRoute===page.nativeWaypointKey;sampleStatus:page.profileStatus;onIntent:action=>page.dispatch(action)}
        }
        onIntent:action=>page.dispatch(action)
    }
    Loader{
        id:nativeDialog
        active:false
        onLoaded:if(item)item.open()
    }
    Dialog {
        id:flightStartErrorDialog;modal:true;standardButtons:Dialog.Ok
        property string message:""
        anchors.centerIn:Overlay.overlay;width:Math.min(420,Overlay.overlay.width-24)
        Label{width:parent.width;wrapMode:Text.Wrap;text:flightStartErrorDialog.message}
    }
    Dialog {
        id:loadDraftDialog;modal:true;title:"Lokalen Entwurf laden?"
        anchors.centerIn:Overlay.overlay;standardButtons:Dialog.Ok|Dialog.Cancel
        width:Math.min(420,Overlay.overlay.width-24)
        Label{width:parent.width;wrapMode:Text.Wrap;text:"Aktuelle Eingaben werden durch den gespeicherten Entwurf ersetzt. Handbuchreferenzen und Bestätigungen werden nicht wiederhergestellt."}
        onAccepted:page.restoreDraft()
    }
    Dialog{
        id:deleteDraftDialog;modal:true;title:"Entwurf löschen?"
        anchors.centerIn:Overlay.overlay;standardButtons:Dialog.Ok|Dialog.Cancel
        width:Math.min(420,Overlay.overlay.width-24)
        Label{width:parent.width;wrapMode:Text.Wrap;text:"Route, Flugdaten des gewählten Flugzeugs, Höhen, gespeichertes Wetter und Pistenentwürfe zurücksetzen? Flugzeugprofile und separat gespeicherte Routen bleiben erhalten."}
        onAccepted:page.deleteDraft()
    }
    Dialog{
        id:resetRouteDialog;modal:true;title:"Nur Route zurücksetzen?"
        anchors.centerIn:Overlay.overlay;standardButtons:Dialog.Ok|Dialog.Cancel
        width:Math.min(420,Overlay.overlay.width-24)
        Label{width:parent.width;wrapMode:Text.Wrap;text:"Wegpunkte und zugehörige Abschnittshöhen entfernen? Flugzeug, Beladung, Kraftstoff, Abflugzeit und übrige Eingaben bleiben erhalten."}
        onAccepted:page.resetRouteOnly()
    }
    Dialog{
        id:departureDialog;modal:true;title:"Abflug (Ortszeit)";standardButtons:Dialog.Ok|Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(360,Overlay.overlay.width-24)
        function setDate(d){
            dateInput.text=Qt.formatDate(d,"dd.MM.yyyy")
        }
        function init(){
            const d=State.finite(page.template.plan.departureUtcSec)?new Date(page.template.plan.departureUtcSec*1000):new Date()
            setDate(d);hourInput.value=d.getHours();minuteInput.value=d.getMinutes();open()
        }
        function applyEpoch(epoch){
            if(!State.finite(epoch)){page.notice="Datum oder Uhrzeit ungültig.";return}
            page.dispatch({type:"input.set",path:"plan.departureUtcSec",value:epoch})
            let next=JSON.parse(JSON.stringify(page.session));next.departureLocal=page.dateLabel(epoch);page.session=next
            ForecastWindProvider.planningDepartureEpoch=epoch
            page.rememberActive()
        }
        ColumnLayout{
            anchors.left:parent.left;anchors.right:parent.right
            Button{Layout.fillWidth:true;text:"Jetzt";onClicked:{departureDialog.applyEpoch(Math.floor(Date.now()/60000)*60);departureDialog.close()}}
            Label{text:"Datum"}
            TextField{id:dateInput;Layout.fillWidth:true;placeholderText:"TT.MM.JJJJ";inputMethodHints:Qt.ImhFormattedNumbersOnly}
            RowLayout{
                Layout.fillWidth:true
                Button{Layout.fillWidth:true;text:"Heute";onClicked:departureDialog.setDate(new Date())}
                Button{Layout.fillWidth:true;text:"Morgen";onClicked:{const d=new Date();d.setDate(d.getDate()+1);departureDialog.setDate(d)}}
            }
            RowLayout{
                Layout.fillWidth:true
                ColumnLayout{
                    Layout.fillWidth:true
                    Label{text:"Stunden"}
                    SpinBox{id:hourInput;Layout.fillWidth:true;from:0;to:23;editable:true}
                }
                ColumnLayout{
                    Layout.fillWidth:true
                    Label{text:"Minuten"}
                    SpinBox{id:minuteInput;Layout.fillWidth:true;from:0;to:59;editable:true}
                }
            }
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";text:"Lokalzeit des Geräts. Windvorhersage wird für die gewählte UTC-Zeit ausgewertet."}
        }
        onAccepted:applyEpoch(WindMath.localDeparture(dateInput.text,("0"+hourInput.value).slice(-2)+":"+("0"+minuteInput.value).slice(-2)))
    }
    Dialog{
        id:windDialog;modal:true;title:"Wind";standardButtons:Dialog.Close
        anchors.centerIn:Overlay.overlay;width:Math.min(420,Overlay.overlay.width-24)
        ColumnLayout{
            anchors.left:parent.left;anchors.right:parent.right
            ComboBox{Layout.fillWidth:true;model:["Vorhersage","Manuell","Windstille (Annahme)","Keine Daten"]
                currentIndex:["forecast","manual","stillAir","none"].indexOf(page.template.wind.mode)
                onActivated:page.dispatch({type:"input.set",path:"wind.mode",value:["forecast","manual","stillAir","none"][index]})}
            Repeater{
                model:[["Wind aus (° wahr)","wind.manual.fromDeg"],["Wind (kt)","wind.manual.speedKt"]]
                delegate:RowLayout{
                    required property var modelData
                    visible:page.template.wind.mode==="manual";Layout.fillWidth:true
                    Label{Layout.fillWidth:true;text:modelData[0];wrapMode:Text.Wrap}
                    TextField{Layout.preferredWidth:100;inputMethodHints:Qt.ImhFormattedNumbersOnly
                        text: {const v=page.template.wind.manual[modelData[1].split(".")[2]];return State.finite(v)?String(v):""}
                        onEditingFinished:page.dispatch({type:"input.set",path:modelData[1],value:text})}
                }
            }
            Button{Layout.fillWidth:true;text:page.waitingWind?"Winddaten werden geladen…":"Winddaten abrufen / aktualisieren"
                enabled:!ForecastWindProvider.busy&&page.nativePath.length>=2;onClicked:page.requestWind()}
            Button{Layout.fillWidth:true;visible:!!WindMath.decode(ForecastWindProvider.snapshot);text:"Vorhandene Kartendaten übernehmen";onClicked:page.useCachedWind()}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:page.cachedWeather?"Stand: "+new Date(page.cachedWeather.downloaded*1000).toISOString().slice(0,16).replace("T"," ")+" UTC":"Noch keine gespeicherte Vorhersage"}
            ScrollView{
                id:windScroll
                Layout.fillWidth:true;Layout.preferredHeight:Math.min(160,windRows.implicitHeight);visible:!!windRows.text
                clip:true;contentWidth:availableWidth;contentHeight:windRows.implicitHeight;ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                Label{id:windRows;width:windScroll.availableWidth;wrapMode:Text.Wrap;text:page.viewSnapshot.windDetail||""}
            }
            Label{visible:!!page.wx.reason;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";text:page.wx.reason||""}
        }
    }
    Dialog{
        id:conflictDialog;modal:true;title:"Streckenprüfung (Beta)";standardButtons:Dialog.Close
        anchors.centerIn:Overlay.overlay;width:Math.min(620,Overlay.overlay.width-24);height:Math.min(760,Overlay.overlay.height-24)
        property var queue:[]
        property var samples:[]
        property int cursor:0
        property real sampledWidth:0
        property bool loaded:false
        readonly property string routeKey:page.nativeWaypointKey
        readonly property var plan:page.displayTrajectory.kind==="calculated"?RC.phasePlan(page.displayTrajectory.phases):[]
        function clear(){queue=[];samples=[];cursor=0;loaded=false;review.invalidate()}
        function start(){
            clear();sampledWidth=review.requestedWidth
            if(sampledWidth>0&&plan.length)queue=RP.terrainPositions(page.nativeRows,500)
        }
        function readPoint(c){
            let terrain=NaN,spaces=[],known=false
            if(c.isValid){
                try{terrain=GeoMapProvider.terrainElevationAMSL(c).toFeet()}catch(e){}
                try{
                    for(const a of GeoMapProvider.airspacesAtPosition(c))if(a.isValid)spaces.push({name:String(a.name),category:String(a.CAT),lower:String(a.lowerBound),upper:String(a.upperBound),min:String(a.lowerBoundMin),max:String(a.upperBoundMax)})
                    known=true
                }catch(e){}
            }
            return {terrain:terrain,spaces:spaces,known:known}
        }
        onRouteKeyChanged:if(opened)clear()
        onPlanChanged:if(opened)clear()
        onClosed:clear()
        Connections{target:GeoMapProvider
            function onTerrainMapTilesChanged(){if(conflictDialog.opened)conflictDialog.clear()}
            function onGeoJSONChanged(){if(conflictDialog.opened)conflictDialog.clear()}
        }
        Timer{
            interval:25;repeat:true;running:conflictDialog.opened&&conflictDialog.queue.length>0
            onTriggered:{
                const d=conflictDialog,p=d.queue[d.cursor],l=page.nativeRows[p.index]
                if(!l){d.clear();return}
                const c=l.a.atDistanceAndAzimuth(l.a.distanceTo(l.b)*p.fraction,l.a.azimuthTo(l.b))
                const bearing=c.isValid?(p.fraction<1-1e-8?c.azimuthTo(l.b):(c.azimuthTo(l.a)+180)%360):NaN
                const checks=[d.readPoint(c)]
                for(const offset of [-1,-0.5,0.5,1]){
                    const side=c.isValid&&Number.isFinite(bearing)?c.atDistanceAndAzimuth(Math.abs(offset)*d.sampledWidth*1852,(bearing+(offset<0?270:90))%360):QtPositioning.coordinate()
                    checks.push(d.readPoint(side))
                }
                d.samples=d.samples.concat([{distance:p.distance,checks:checks}]);d.cursor++
                if(d.cursor>=d.queue.length){d.queue=[];d.loaded=true}
            }
        }
        ScrollView{
            id:conflictScroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:conflictBody.implicitHeight
            ColumnLayout{
                id:conflictBody;width:conflictScroll.availableWidth;spacing:8
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";text:conflictDialog.plan.length?"Stichprobenprüfung mit der tatsächlich berechneten Fluglinie. Keine Freigabe.":"Vollständig berechnete Flugphasen erforderlich; keine Prüfung mit gestrichelter Schätzung."}
                Native.ConflictReview{
                    id:review;Layout.fillWidth:true;pageActive:conflictDialog.opened
                    profileLoaded:conflictDialog.loaded;sampledWidth:conflictDialog.sampledWidth
                    routeData:page.nativeRows;samples:conflictDialog.samples;plan:conflictDialog.plan;manualObstacles:[]
                    groundEndpoints:page.groundEndpoints
                    qnh:page.effectiveProfileQnh
                    onRequestedWidthChanged:if(conflictDialog.opened)conflictDialog.clear()
                }
                Button{Layout.fillWidth:true;enabled:review.requested&&review.widthValid&&conflictDialog.plan.length>0&&conflictDialog.queue.length===0
                    text:conflictDialog.queue.length?"Korridor wird geladen…":"Korridor-Stichproben laden";onClicked:conflictDialog.start()}
            }
        }
    }
    Dialog{
        id:sectionDialog;modal:true;title:"Abschnittswetter";standardButtons:Dialog.Close
        anchors.centerIn:Overlay.overlay;width:Math.min(420,Overlay.overlay.width-24)
        property string error:""
        function loadSection(){
            const l=page.route.legs[legChoice.currentIndex],r=l?page.sectionWeather[l.id]:null
            fromField.text=r&&State.finite(r.fromDeg)?String(r.fromDeg):""
            speedField.text=r&&State.finite(r.speedKt)?String(r.speedKt):""
            oatField.text=r&&State.finite(r.oat)?String(r.oat):"";error=""
        }
        onOpened:{legChoice.currentIndex=Math.max(0,Math.min(page.session.selectedLeg,page.nativeRows.length-1));loadSection()}
        ColumnLayout{
            anchors.left:parent.left;anchors.right:parent.right
            ComboBox{id:legChoice;Layout.fillWidth:true;model:page.nativeRows.map(l=>l.name);onActivated:sectionDialog.loadSection()}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Manuelle Werte haben Vorrang. Leere Felder verwenden wieder die Vorhersage bzw. die Rückfallebene. Nach Änderungen von Höhe und Abflugzeit prüfen."}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Wind aus (° wahr)"}TextField{id:fromField;Layout.preferredWidth:100;placeholderText:"Auto";inputMethodHints:Qt.ImhFormattedNumbersOnly}}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Wind (kt)"}TextField{id:speedField;Layout.preferredWidth:100;placeholderText:"Auto";inputMethodHints:Qt.ImhFormattedNumbersOnly}}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"OAT (°C)"}TextField{id:oatField;Layout.preferredWidth:100;placeholderText:"Auto";inputMethodHints:Qt.ImhFormattedNumbersOnly}}
            Label{visible:!!sectionDialog.error;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:sectionDialog.error}
            Button{Layout.fillWidth:true;text:"Abschnitt übernehmen";enabled:legChoice.currentIndex>=0;onClicked:page.dispatch({type:"weather.section.set",index:legChoice.currentIndex,from:fromField.text,speed:speedField.text,oat:oatField.text})}
            ToolButton{Layout.fillWidth:true;text:"Abschnitt zurück auf automatisch";onClicked:page.dispatch({type:"weather.section.set",index:legChoice.currentIndex,from:"",speed:"",oat:""})}
        }
    }
    Dialog{
        id:qnhDialog;modal:true;title:"QNH für Streckenprofil";standardButtons:Dialog.Ok|Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(380,Overlay.overlay.width-24)
        onOpened:qnhInput.text=State.finite(page.profileQnh)?String(Number(page.profileQnh.toFixed(1))):""
        ColumnLayout {
            anchors.left:parent.left;anchors.right:parent.right
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:State.finite(page.effectiveProfileQnh)?"Verwendet: "+Math.round(page.effectiveProfileQnh)+" hPa · "+(State.finite(page.profileQnh)?"manuell":"METAR "+(page.departureWeather.station||"")):"QNH fehlt"}
            TextField{id:qnhInput;Layout.fillWidth:true;placeholderText:State.finite(page.departureWeather.qnh)?String(Math.round(page.departureWeather.qnh)):"QNH hPa";inputMethodHints:Qt.ImhFormattedNumbersOnly}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Manueller Wert in hPa. Leeres Feld: automatisch aus dem gespeicherten Start-METAR."}
        }
        onAccepted:{
            const q=RP.number(qnhInput.text)
            page.profileQnh=State.finite(q)&&q>=800&&q<=1100?q:NaN;page.rememberActive()
        }
    }
    Dialog{
        id:heightCompare;modal:true;title:"Höhenvergleich";standardButtons:Dialog.Close
        anchors.centerIn:Overlay.overlay;width:Math.min(440,Overlay.overlay.width-24)
        ColumnLayout {
            anchors.left:parent.left;anchors.right:parent.right
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Nur Reisezeit / Reiseverbrauch aus gespeicherten Winddaten. Übernehmen ersetzt alle Schenkelhöhen; Luftraum und Gelände separat prüfen."}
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
        id:mapPointDialog;modal:true;title:"Kartenpunkt";standardButtons:Dialog.Cancel
        anchors.centerIn:Overlay.overlay;width:Math.min(380,Overlay.overlay.width-24)
        property var wp:null
        property int leg:-1
        ColumnLayout {
            anchors.left:parent.left;anchors.right:parent.right
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:mapPointDialog.wp?mapPointDialog.wp.shortName:""}
            Button{Layout.fillWidth:true;text:page.nativeRows.length?"Als Zwischenpunkt einsetzen":"Als Wegpunkt hinzufügen"
                enabled:!!mapPointDialog.wp
                onClicked:{
                    page.dispatch({type:page.nativeRows.length?"route.insert":"route.append",index:Math.max(0,mapPointDialog.leg),wp:mapPointDialog.wp})
                    mapPointDialog.close()
                }}
            Button{Layout.fillWidth:true;text:"Als Ziel setzen";enabled:!!mapPointDialog.wp
                onClicked:{page.dispatch({type:"route.destination",wp:mapPointDialog.wp});mapPointDialog.close()}}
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
        onDraftEdited:function(key,draft){page.setRunwayDraft(key,draft)}
        loadRunway:function(key,id){return Bridge.runwayDraft(draftSettings.runwayInputsJson,key,id)}
    }
}




