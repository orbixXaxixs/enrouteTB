// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtPositioning
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "../items"
import "FlightPlanning.js" as Planning
import "RunwayPerformance.js" as Runway
import "AltitudePerformance.js" as Altitude
import "VerticalRoute.js" as Vertical
import "IconWind.js" as IconWind
import "../items/WindForecastMath.js" as WindMath

Page {
    id: page
    title: sectionTitles[section]
    objectName: "nbgFlightPlanning"
    property int initialTab: 0
    property int section: 0
    property var sectionTrail: []
    readonly property var sectionTitles: [qsTr("Flugplanung"), qsTr("Planungsergebnis"),
        qsTr("Start- und Landestrecken"), qsTr("Höhenprofil und Leistung"),
        qsTr("Route und Wind"), qsTr("Beladung und Kraftstoff"),
        qsTr("Masse und Schwerpunkt"), qsTr("Kraftstoffberechnung"), qsTr("Navigationslog"),
        qsTr("Leistungsdaten"), qsTr("Flugphasen und Wind")]
    readonly property color tileColor: Material.theme === Material.Dark ? "#273a3b" : "#ffffff"
    readonly property color softColor: Material.theme === Material.Dark ? "#34494a" : "#eaf3f2"
    readonly property color edgeColor: Material.theme === Material.Dark ? "#496061" : "#dce6e5"
    readonly property color actionColor: Material.theme === Material.Dark ? "#b3dfdb" : "#236064"
    function openSection(index) {
        if(section===index)return
        sectionTrail=sectionTrail.concat([section])
        section=index
        if(index===2){runwayNotice="";applyRunwayData()}
        if(index===3){if(sharedForecast||sharedManual)preferredMslHeight=ForecastWindProvider.planningAltitudeFeet;applyAltitudeWeather()}
    }
    function showRunwayTab() { openSection(2) }
    function handleBack() {
        if(section===0 && !sectionTrail.length)return false
        const trail=sectionTrail.slice()
        section=trail.length?trail.pop():0
        sectionTrail=trail
        return true
    }
    function back() {
        page.forceActiveFocus()
        if(!handleBack())Global.stackView.pop()
    }
    onSectionChanged: if(scroller && scroller.contentItem)scroller.contentItem.contentY=0
    readonly property bool loadValuesComplete: Planning.positive(Planning.number(planData.front)) &&
        Planning.nonnegative(Planning.number(planData.fuel1)) && Planning.positive(Planning.number(planData.reserveMin))
    property angle staticAngle
    property speed staticSpeed
    readonly property string windRouteKey: WindMath.routeKey(Navigator.flightRoute.geoPath)
    readonly property bool sharedForecast: windRouteKey.length>0&&(ForecastWindProvider.planningWindMode==="forecast"||(ForecastWindProvider.planningWindMode==="none"&&!!planningWeatherSnapshot&&ForecastWindProvider.planningDepartureEpoch>0))
    readonly property var planningWeatherSnapshot: WindMath.decode(ForecastWindProvider.planningSnapshot)
    readonly property var sharedForecastPlan: sharedForecast ? WindMath.planRoute(planningWeatherSnapshot,
        Navigator.flightRoute.geoPath,ForecastWindProvider.planningDepartureEpoch,ForecastWindProvider.planningAltitudeFeet,ForecastWindProvider.planningLegAltitudes,
        activeProfile.tas,activeProfile.cruise,planningWeatherSnapshot?planningWeatherSnapshot.downloaded:0) : null
    readonly property string planningWindNotice: sharedForecast?WindMath.planningWarnings(planningWeatherSnapshot,ForecastWindProvider.planningDepartureEpoch,forecastClock/1000).map(WindMath.planningWarningText).join("\n"):""
    readonly property string staleWindNotice: sharedForecast&&WindMath.planningWarnings(planningWeatherSnapshot,ForecastWindProvider.planningDepartureEpoch,forecastClock/1000).includes("stale")?WindMath.planningWarningText("stale"):""
    function effectiveInputs() {
        let p=Object.assign({},effectivePlan.plan)
        if(altitudeEnabled&&!baseCruiseFallback){p.climbFlow="";p.descFlow="";p.phaseConfirmed=false}
        if(ForecastWindProvider.planningWindMode==="manual"&&ForecastWindProvider.planningRouteKey===windRouteKey){
            const d=Navigator.wind.directionFrom.toDEG(),v=Navigator.wind.speed.toKN()
            p.windFrom=Number.isFinite(d)?d:"";p.windSpeed=Number.isFinite(v)?v:""
        }
        return p
    }
    onPlanningWeatherSnapshotChanged: {forecastClock=Date.now(); if(initialized&&section===3)applyAltitudeWeather()}
    onVisibleChanged: if(visible&&initialized&&section===3)applyAltitudeWeather()
    Timer { interval:30000; running:page.visible; repeat:true; onTriggered:page.forecastClock=Date.now() }
    property bool restoring: false
    property bool reusedInputs: false
    property var remembered: Planning.blankRemembered()
    property string loadedAircraftKey: ""
    readonly property string aircraftKey: Planning.aircraftPreferenceKey(activeProfile)
    readonly property real routeDistance: routeData.reduce((total,leg)=>total+leg.distance,0)
    readonly property string routeLabel: {
        const points=Navigator.flightRoute.waypoints
        return points.length>=2?points[0].shortName+" – "+points[points.length-1].shortName:qsTr("Noch keine Route")
    }
    property var planData: Planning.blankPlan()
    property bool initialized: false
    property string notice: ""
    property string runwayNotice: ""
    property var aipRows: []
    readonly property string aipDay: new Date(Math.max(forecastClock, sharedForecast&&Number.isFinite(ForecastWindProvider.planningDepartureEpoch)?ForecastWindProvider.planningDepartureEpoch*1000:0)).toISOString().slice(0,10)
    readonly property var activeProfile: Planning.fromAircraft(Navigator.aircraft)
    readonly property var routeData: {
        const legs = Navigator.flightRoute.legs
        let result = []
        for (let k=0; k<legs.length; k++) {
            const l = legs[k]
            result.push({name: l.startPoint.shortName + " → " + l.endPoint.shortName,
                         startName:l.startPoint.shortName,endName:l.endPoint.shortName, distance: l.distance.toNM(), track: l.TC.toDEG(), a: l.startPoint.coordinate, b: l.endPoint.coordinate})
        }
        return result
    }
    property bool altitudeEnabled: false
    property bool advancedPerformance: false
    property bool usePlanningCurve: false
    property string altitudeWeatherSource: ""
    property var manualAltitudeValues: ({})
    readonly property var planningCurve: Altitude.planningCurve(activeProfile)
    function selectPlanningCurve(enabled) {
        const a=Altitude.fromProfile(activeProfile)
        for(let key of ["departure","cruiseHeight","destination","depTemp","cruiseTemp","destTemp"])a[key]=altitudeInput[key]
        if(enabled&&planningCurve)Object.assign(a,planningCurve,{confirmed:true})
        usePlanningCurve=enabled&&!!planningCurve
        altitudeInput=a
        altitudeEnabled=usePlanningCurve
        applyAltitudeWeather()
    }
    function applyProfilePlanningDefaults() {
        planData=Planning.planningDefaults(activeProfile,planData)
        persistPreferences()
    }
    property var preferredMslHeight: ""
    property var sectionTemperatures: ({})
    readonly property bool sharedManual: ForecastWindProvider.planningWindMode==="manual" && ForecastWindProvider.planningRouteKey===windRouteKey
    readonly property bool separateHeights: Object.keys(ForecastWindProvider.planningLegAltitudes).length>0
    function applyAltitudeWeather() {
        const points=Navigator.flightRoute.waypoints
        if(points.length<2)return
        const start=points[0],end=points[points.length-1],sm=weatherAt(start),em=weatherAt(end)
        let a=Planning.copy(altitudeInput)
        // Refresh derived values together; do not retain stale temperatures from another forecast.
        for(let key of ["departure","cruiseHeight","destination","depTemp","cruiseTemp","destTemp"])a[key]=""
        if(sm && Number.isFinite(start.coordinate.altitude)){
            const h=Altitude.pressureFromMsl(start.coordinate.altitude/0.3048,sm.qnh)
            if(Number.isFinite(h))a.departure=h
            if(Number.isFinite(sm.temp))a.depTemp=sm.temp
        }
        if(em && Number.isFinite(end.coordinate.altitude)){
            const h=Altitude.pressureFromMsl(end.coordinate.altitude/0.3048,em.qnh)
            if(Number.isFinite(h))a.destination=h
            if(Number.isFinite(em.temp))a.destTemp=em.temp
        }
        const msl=Planning.number(preferredMslHeight===""&&sharedForecast?ForecastWindProvider.planningAltitudeFeet:preferredMslHeight)
        if(Number.isFinite(msl)&&sm){const h=Altitude.pressureFromMsl(msl,sm.qnh);if(Number.isFinite(h))a.cruiseHeight=h}
        const epoch=ForecastWindProvider.planningDepartureEpoch
        const plan=sharedForecastPlan
        const arrival=plan&&plan.ok?plan.arrival:epoch
        const snap=planningWeatherSnapshot
        if(sharedForecast&&snap&&plan&&plan.ok&&Number.isFinite(epoch)){
            const first=start.coordinate,last=end.coordinate
            const t1=WindMath.temperatureAt(snap,epoch,0,first.latitude,first.longitude)
            const t2=WindMath.temperatureAt(snap,arrival,0,last.latitude,last.longitude)
            const middle=first.atDistanceAndAzimuth(first.distanceTo(last)/2,first.azimuthTo(last))
            const tc=WindMath.temperatureAt(snap,(epoch+arrival)/2,msl,middle.latitude,middle.longitude)
            if(!(sm&&sm.exact)&&Number.isFinite(t1))a.depTemp=t1
            if(!(em&&em.exact)&&Number.isFinite(t2))a.destTemp=t2
            if(Number.isFinite(tc))a.cruiseTemp=tc
        }
        altitudeWeatherSource=qsTr("Druckhöhe: QNH aus METAR; Temperatur: lokale METAR, sonst Modell oder benachbarte Station (Schätzung). Vor Flug prüfen.")
        for(let key of Object.keys(manualAltitudeValues))a[key]=manualAltitudeValues[key]
        a.confirmed=usePlanningCurve?altitudeInput.confirmed===true:activeProfile.confirmed===true&&!!a.source
        altitudeInput=a
    }
    function setPreferredHeight(v){
        preferredMslHeight=v
        let next=Object.assign({},manualAltitudeValues);delete next.cruiseHeight;delete next.cruiseTemp;manualAltitudeValues=next
        if(Planning.positive(Planning.number(v)))ForecastWindProvider.planningAltitudeFeet=Number(v)
        applyAltitudeWeather();persistPreferences()
    }
    property var altitudeInput: Altitude.fromProfile(activeProfile)
    readonly property var altitudeResult: Altitude.calculate(altitudeInput, activeProfile.name)
    readonly property bool detailedPhasesReady: !!verticalResult&&verticalResult.ready
    readonly property bool baseCruiseFallback: altitudeEnabled&&(verticalEnabled?!detailedPhasesReady:!altitudeResult.ready)
    readonly property var effectivePlan: Altitude.effective(activeProfile, planData, altitudeResult, altitudeEnabled&&!baseCruiseFallback&&!sharedVertical)
    property bool verticalEnabled: true
    property var verticalInput: Vertical.blank()
    property bool onlineConsent: false
    property int forecastHour: 0
    property var forecast: null
    property var windRequest: null
    property int forecastGeneration: 0
    property string forecastStatus: ""
    property double forecastClock: Date.now()
    Timer {
        interval: 30000
        running: page.windRequest!==null
        onTriggered: page.cancelWind(qsTr("Zeitüberschreitung beim Höhenwindabruf. Erneut versuchen."))
    }
    Timer {
        interval: 10000
        repeat: true
        running: page.forecast!==null
        onTriggered: if(Date.now()>=page.forecast.expires) {
            page.forecastClock=Date.now()
            page.cancelWind(qsTr("Höhenwinddaten abgelaufen. Erneut abrufen."))
        }
    }
    readonly property var usableForecast: onlineConsent && IconWind.usable(forecast,routeData.length,
        Vertical.number(altitudeInput.cruiseHeight),forecastClock) ? forecast : null
    readonly property bool sharedVertical: sharedForecast || sharedManual || separateHeights
    readonly property var verticalResult: altitudeEnabled && verticalEnabled
        ? (sharedVertical ? sectionsResult() : Vertical.calculate(routeData,altitudeResult,verticalInput,usableForecast)) : null
    function sectionsResult(){
        const points=Navigator.flightRoute.waypoints
        const metar=points.length?weatherAt(points[0]):null
        const q=metar?metar.qnh:NaN
        let sections=[],winds=[],prev=Planning.number(altitudeInput.departure),prevTemp=Planning.number(altitudeInput.depTemp)
        const common=Planning.number(preferredMslHeight)
        const commonPressure=Planning.number(altitudeInput.cruiseHeight)
        for(let k=0;k<routeData.length;k++){
            const override=ForecastWindProvider.planningLegAltitudes[k]
            const height=override===undefined?commonPressure:Altitude.pressureFromMsl(override,q)
            const forecastRow=sharedForecastPlan&&sharedForecastPlan.ok?sharedForecastPlan.rows[k]:null
            const mid=routeData[k].a.atDistanceAndAzimuth(routeData[k].a.distanceTo(routeData[k].b)/2,routeData[k].a.azimuthTo(routeData[k].b))
            const modeled=forecastRow?WindMath.temperatureAt(planningWeatherSnapshot,(forecastRow.departure+forecastRow.arrival)/2,forecastRow.altitude,mid.latitude,mid.longitude):NaN
            const temp=override===undefined||override===common?Planning.number(altitudeInput.cruiseTemp):(sectionTemperatures[k]!==undefined?Planning.number(sectionTemperatures[k]):modeled)
            const final=k===routeData.length-1
            const end=final?Planning.number(altitudeInput.destination):height
            const endTemp=final?Planning.number(altitudeInput.destTemp):temp
            sections.push(Altitude.section(altitudeInput,prev,height,end,prevTemp,temp,endTemp))
            prev=height;prevTemp=temp
            if(sharedForecastPlan&&sharedForecastPlan.ok){const w=sharedForecastPlan.rows[k].wind;winds.push(Vertical.vector(w.direction,w.speed))}
            else if(sharedManual){winds.push(Vertical.vector(Navigator.wind.directionFrom.toDEG(),Navigator.wind.speed.toKN()))}
        }
        const cas=usePlanningCurve&&planningCurve
        const ct=cas?Altitude.estimatedTas(cas.climbCas,(Planning.number(altitudeInput.departure)+commonPressure)/2,(Planning.number(altitudeInput.depTemp)+Planning.number(altitudeInput.cruiseTemp))/2):Planning.number(activeProfile.climbTas)
        const dt=cas?Altitude.estimatedTas(cas.descentCas,(Planning.number(altitudeInput.destination)+commonPressure)/2,(Planning.number(altitudeInput.destTemp)+Planning.number(altitudeInput.cruiseTemp))/2):Planning.number(activeProfile.descentTas)
        return Vertical.calculateSections(routeData,sections,winds,ct,dt)
    }
    function abortWind(){
        forecastGeneration++
        if(windRequest!==null){
            let x=windRequest
            windRequest=null
            x.onreadystatechange=null
            x.abort()
        }
    }
    function cancelWind(message){
        abortWind()
        forecast=null
        forecastStatus=message||""
        if(verticalInput.mode==="forecast")changeVertical("confirmed",false)
        clearMarkers()
    }
    function chooseWindMode(mode){
        cancelWind("")
        onlineConsent=false
        changeVertical("mode",mode)
        changeVertical("source","")
    }
    function loadWind(){
        // No background requests. Each request requires explicit in-app consent and a button press.
        if(!onlineConsent||verticalInput.mode!=="forecast"||!altitudeEnabled||!verticalEnabled)return
        cancelWind("")
        let coords=routeData.map(l=>{
            let c=positionAt(l,0.5)
            return {lat:c.latitude,lon:c.longitude}
        })
        let t=Date.now(), valid=Math.ceil(t/3600000)*3600000+forecastHour*3600000
        let request=IconWind.request(coords,Vertical.number(altitudeInput.cruiseHeight),valid,t)
        if(!request){forecastStatus=qsTr("Keine abgedeckte Reiseflugdruckhöhe oder ungültige Route (1–30 Abschnitte). Manuelle Winde eingeben.");return}
        let generation=forecastGeneration, xhr=new XMLHttpRequest()
        windRequest=xhr
        forecastStatus=qsTr("DWD ICON wird abgerufen …")
        xhr.onreadystatechange=function(){
            if(xhr.readyState!==XMLHttpRequest.DONE||generation!==page.forecastGeneration)return
            page.windRequest=null
            try {
                if(xhr.status!==200)throw Error("HTTP")
                let now=Date.now()
                let result=IconWind.parse(JSON.parse(xhr.responseText),request,now)
                if(!result)throw Error("coverage")
                page.forecastClock=now
                page.forecast=result
                page.changeVertical("source","DWD ICON / Open-Meteo (CC BY 4.0); Start-/Zielwind manuell")
                page.forecastStatus=qsTr("Prognose gültig: %1 UTC; Quelle prüfen und Daten bestätigen.").arg(new Date(result.valid).toISOString().slice(0,16).replace("T"," "))
            }catch(e){page.forecastStatus=qsTr("Keine vollständigen Höhenwinddaten. Druckniveau, Modellabdeckung und Netz prüfen oder manuell planen.")}
        }
        try {xhr.open("GET",request.url);xhr.send()}
        catch(e){abortWind();forecastStatus=qsTr("Höhenwindabruf fehlgeschlagen.")}
    }
    function changeVertical(key,value) {
        let v=Planning.copy(verticalInput)
        v[key]=value
        if(key!=="confirmed")v.confirmed=false
        verticalInput=v
    }
    function resetLegWinds(){
        let v=Planning.copy(verticalInput)
        v.legWinds=routeData.map(()=>({from:"",speed:""}))
        v.confirmed=false
        verticalInput=v
    }
    function editLegWind(index,key,value){
        let v=Planning.copy(verticalInput)
        if(v.legWinds.length!==routeData.length)v.legWinds=routeData.map(()=>({from:"",speed:""}))
        v.legWinds[index][key]=value
        v.confirmed=false
        verticalInput=v
    }
    function positionAt(leg,fraction) {
        if(!leg.a.isValid||!leg.b.isValid)return QtPositioning.coordinate()
        return leg.a.atDistanceAndAzimuth(leg.a.distanceTo(leg.b)*fraction,leg.a.azimuthTo(leg.b))
    }
    function publishMarkers(){
        let r=verticalResult
        if(!r||!r.ready||(sharedForecast&&(!sharedForecastPlan||!sharedForecastPlan.ok||planningWindNotice.length>0))||(!sharedVertical&&verticalInput.mode==="forecast"&&!IconWind.usable(forecast,routeData.length,Vertical.number(altitudeInput.cruiseHeight),Date.now())))return
        let items=[]
        for(let m of r.markers){
            let c=positionAt(routeData[m.index],m.fraction)
            if(!c.isValid)return
            items.push({name:m.name,latitude:c.latitude,longitude:c.longitude})
        }
        Global.planningMarkers=items
        Global.planningMarkerExpiry=sharedForecast?Date.now()+30000:verticalInput.mode==="forecast"&&forecast?forecast.expires:0
        notice=qsTr("TOC/TOD als Planungsmarkierungen auf der Navigationskarte angezeigt. Zur Karte zurückkehren.")
    }
    function clearMarkers(){Global.planningMarkers=[];Global.planningMarkerExpiry=0}
    onVerticalEnabledChanged: if(initialized) {clearMarkers();if(!verticalEnabled){onlineConsent=false;cancelWind("")}}
    onAltitudeEnabledChanged: if(initialized) {clearMarkers();if(!altitudeEnabled){onlineConsent=false;cancelWind("")}}
    onOnlineConsentChanged: if(initialized&&!onlineConsent)cancelWind("")
    onVerticalInputChanged: if(initialized) clearMarkers()
    onAltitudeInputChanged: if(initialized) clearMarkers()
    readonly property var calculation: {
        // Preserve the known base cruise data when the optional detailed
        // model is incomplete. Never silently substitute missing forecast wind.
        const detailed=detailedPhasesReady?verticalResult:null
        const baseForecast=sharedForecastPlan
        let c=Planning.calculate(sharedVertical&&detailed?activeProfile:effectivePlan.profile, effectiveInputs(), routeData, detailed, baseForecast)
        if(usePlanningCurve)c.issues.unshift(qsTr("Höhenleistung aus ausdrücklich gewählten lokalen Planungsannahmen; keine Handbuchleistung."))
        if(baseCruiseFallback)c.issues.unshift(qsTr("Nur Basis-Reiseflug-Schätzung: Höhenleistungsmodell unvollständig. Steig-/Sinkzuschläge separat prüfen."))
        if(planningWindNotice)c.issues.unshift(planningWindNotice)
        if(!loadValuesComplete)c.issues=c.issues.concat([qsTr("Pilotengewicht, Kraftstoffmenge und positive Endreserve prüfen.")])
        if(altitudeEnabled && !sharedVertical && !altitudeResult.ready)
            c.issues=c.issues.concat(altitudeResult.issues.map(x=>"Höhenleistung: "+x))
        return c
    }
    function editAltitude(key,value) {
        let a=Planning.copy(altitudeInput)
        if(["departure","cruiseHeight","destination","depTemp","cruiseTemp","destTemp"].includes(key)){let next=Object.assign({},manualAltitudeValues);next[key]=value;manualAltitudeValues=next}
        a[key]=value
        if(key!=="confirmed"&&!usePlanningCurve)a.confirmed=activeProfile.confirmed===true && !!a.source
        if(key==="cruiseHeight"&&initialized){cancelWind("");changeVertical("confirmed",false)}
        altitudeInput=a
        if(key==="cruiseHeight")persistPreferences()
    }
    function invalidateAltitude() { clearMarkers() }
    readonly property string routePlanningIdentity: {
        const points=Navigator.flightRoute.waypoints
        let identity=[]
        for(let wp of points)identity.push([wp.type,wp.ICAOCode,wp.shortName,wp.coordinate.latitude,wp.coordinate.longitude])
        return JSON.stringify(identity)
    }
    onRoutePlanningIdentityChanged: if(initialized && !restoring) {
        if(ForecastWindProvider.planningRouteKey!==windRouteKey)ForecastWindProvider.planningLegAltitudes=({})
        resetRouteConditions()
        applyRunwayData()
        notice=qsTr("Route geändert. Wetter, Pistenbedingungen und Beladung erneut prüfen.")
    }
    function verticalText(){
        let r=verticalResult
        if(!r)return ""
        if(!r.ready)return r.issues.join("\n")
        let t=qsTr("Gesamt %1 min, %2 l Flugbedarf; Reise %3 min").arg(fmt(r.minutes,1)).arg(fmt(r.fuel,2)).arg(fmt(r.cruiseMinutes,1))+"\n"
        for(let m of r.markers){
            let c=positionAt(routeData[m.index],m.fraction)
            t+=m.name+" · "+fmt(m.distance,1)+" NM ab Start · "+fmt(c.latitude,5)+" / "+fmt(c.longitude,5)+"\n"
        }
        return t
    }
    function altitudeText() {
        let r=altitudeResult
        let t=""
        for(let j=0;j<r.atmospheres.length;j++){
            let a=r.atmospheres[j]
            t += [qsTr("Start"),qsTr("Reise"),qsTr("Ziel")][j]+": "+fmt(a.density,0)+" ft DA; ISA "+fmt(a.isa,1)+" °C\n"
        }
        if(r.cruise)t+=qsTr("Reise: %1 kt TAS, %2 l/h").arg(fmt(r.cruise.tas,1)).arg(fmt(r.cruise.flow,1))+"\n"
        if(r.climb)t+=qsTr("Steigen: %1 min, %2 l").arg(fmt(r.climb.minutes,1)).arg(fmt(r.climb.fuel,2))+"\n"
        if(r.descent)t+=qsTr("Sinken: %1 min, %2 l").arg(fmt(r.descent.minutes,1)).arg(fmt(r.descent.fuel,2))+"\n"
        return t+r.issues.join("\n")
    }

    property int runwayStage: 0
    property bool runwayDetailsExpanded: false
    property bool runwayTableExpanded: false
    property string runwayModel: Runway.defaultModel(activeProfile.name)
    property var runwayInputs: [Runway.blank(),Runway.blank(),Runway.blank()]
    readonly property var runwayStages: ["takeoff","landing","alternate"]
    readonly property var currentRunway: runwayInputs[runwayStage]
    readonly property var runwayConditions: [
        {key:"height",label:qsTr("Druckhöhe (m)")},
        {key:"temp",label:qsTr("Außentemperatur (°C)")},
        {key:"runway",label:qsTr("Pistenrichtung (° wahr, 0–359)")},
        {key:"windFrom",label:qsTr("Wind aus (° wahr, 0–359)")},
        {key:"wind",label:qsTr("Windgeschwindigkeit (kt)")},
        {key:"gust",label:qsTr("Böen (kt, ohne Böen gleiche Stärke)")},
        {key:"slope",label:qsTr("Pistengefälle (%, 0 wenn eben)")}
    ]
    property var alternateWaypoint: null
    property int weatherTick: 0
    function airfieldForStage(index) {
        const points=Navigator.flightRoute.waypoints
        if(index===2)return alternateWaypoint
        if(points.length<2)return null
        const wp=points[index===0?0:points.length-1]
        return wp.type==="AD" ? wp : null
    }
    function airfieldIdentity(wp) {
        if(!wp||!wp.coordinate.isValid)return null
        const c=wp.coordinate
        return {key:JSON.stringify([wp.ICAOCode,wp.shortName,c.latitude,c.longitude]),
            name:wp.shortName,elevation:c.altitude}
    }
    readonly property var routeAirfield: airfieldForStage(runwayStage)
    function weatherAt(wp) {
        if(!wp||!wp.coordinate.isValid)return null
        // Native provider handles QMap iteration, expiry and station selection.
        const m=WeatherDataProvider.planningMetar(wp)
        if(!m||!m.station)return null
        return Object.assign(Planning.metarFields(m.raw),m)
    }
    function runwayMetar(){return weatherAt(airfieldForStage(runwayStage))}
    readonly property var runwayWeather: {
        const tick=weatherTick, downloading=WeatherDataProvider.downloading
        return runwayMetar()
    }
    readonly property var publishedRunways: routeAirfield?Planning.runwayChoices(routeAirfield.tabularDescription,routeAirfield.mapRunwayOrientation):[]
    readonly property var selectedMapRunway: publishedRunways.find(r=>r.id===currentRunway.runwayId)||null
    readonly property var selectedRunwayWind: {
        const r=currentRunway
        return Runway.windComponents(Runway.number(r.runway),Runway.number(r.windFrom),Runway.number(r.wind),Runway.number(r.gust))
    }
    readonly property var stationRunwayWind: {
        const r=currentRunway,m=runwayWeather
        return m&&!m.exact?Runway.windComponents(Runway.number(r.runway),m.windFrom,m.wind,m.gust):null
    }
    function windSummary(w) {
        return qsTr("%1: %2 kt · Seitenwind: %3 kt")
            .arg(w.head<0?qsTr("Rückenwind"):qsTr("Gegenwind")).arg(fmt(Math.abs(w.head),1)).arg(fmt(w.cross,1))
    }
    function runwayChoiceLabel(r) {
        return r.id+(r.length?" · "+fmt(r.length,0)+" m":"")+(r.surface?" · "+r.surface:"")+(r.restricted?qsTr(" · eingeschränkt"):"")
    }
    function applyRunwayData(){
        if(!initialized||restoring)return
        let a=Planning.copy(runwayInputs)
        for(let stage=0;stage<3;stage++){
            const wp=airfieldForStage(stage)
            let r=Runway.syncAirfield(a[stage],airfieldIdentity(wp))
            if(wp){
                const distances=Planning.runwayChoices(wp.tabularDescription,wp.mapRunwayOrientation)
                const selected=distances.find(row=>row.id===r.runwayId)
                if(selected)r=Runway.selectAirfieldRunway(r,selected)
                else if(r.runwayId&&distances.length>0)r=Runway.selectAirfieldRunway(r,null)
                if(!r.runwayId&&distances.length===1&&!distances[0].restricted)
                    r=Runway.selectAirfieldRunway(r,distances[0])
                r=Runway.syncAip(r,aipRows,aipDay)
                r=Runway.syncWeather(r,weatherAt(wp))
            }
            const mass=runwayMass(stage);r.calculationMass=Number.isFinite(mass)?mass:null
            a[stage]=r
        }
        // Never set the inputs again if the observation and identity are unchanged.
        if(JSON.stringify(a)!==JSON.stringify(runwayInputs))runwayInputs=a
    }
    function chooseDeclaredRunway(index) {
        const stage=runwayStage,wp=airfieldForStage(stage)
        if(!wp)return
        const rows=Planning.runwayChoices(wp.tabularDescription,wp.mapRunwayOrientation)
        let a=Planning.copy(runwayInputs)
        a[stage]=Runway.selectAirfieldRunway(Runway.syncAirfield(a[stage],airfieldIdentity(wp)),rows[index]||null)
        runwayInputs=a
        applyRunwayData()
    }
    function selectAlternate(wp){
        alternateWaypoint=wp?wp.copy():null
        applyRunwayData()
        if(alternateWaypoint)WeatherDataProvider.requestPlanningWeather(alternateWaypoint)
    }
    function refreshPlanningWeather(){
        applyRunwayData()
        for(let stage=0;stage<3;stage++){
            const wp=airfieldForStage(stage)
            if(wp)WeatherDataProvider.requestPlanningWeather(wp)
        }
    }
    Timer {
        interval:15000; repeat:true; running:page.visible
        onTriggered:{page.weatherTick++;page.applyRunwayData()}
    }
    Connections {
        target:WeatherDataProvider
        function onDownloadingChanged(){page.weatherTick++;page.applyRunwayData()}
    }
    onRunwayStageChanged: if(initialized&&!restoring){runwayNotice="";runwayDetailsExpanded=false;runwayTableExpanded=false;applyRunwayData()}
    onRunwayWeatherChanged: if(initialized&&!restoring&&section===2)applyRunwayData()
    function runwayMass(index) {
        const m=calculation.mass
        if(!m) return NaN
        // At alternate use destination mass as upper planning estimate, not the
        // lower mass after assuming all contingency/alternate fuel was burned.
        const point=index===0?m.takeoff:m.landing
        return point?point.mass:NaN
    }
    readonly property var runwayResults: runwayStages.map((stage,index)=>Runway.calculate(
        runwayModel,stage,runwayEffectiveInput(index),runwayMass(index),
        Runway.number(index===0?activeProfile.maxTakeoff:activeProfile.maxLanding),activeProfile.name))
    readonly property var currentPerformance: runwayResults[runwayStage]
    readonly property bool runwayMassReviewed: {
        const manual=Runway.number(currentRunway.manualMass)
        const computed=runwayMass(runwayStage)
        return currentRunway.manualMass!=="" ? (Number.isFinite(manual) && manual>0 && (!Number.isFinite(computed)||manual>=computed)) : (Number.isFinite(computed)&&computed>0)
    }
    function referenceFor(index) {
        const r=runwayInputs[index]
        const w=Runway.windComponents(Runway.number(r.runway),Runway.number(r.windFrom),Runway.number(r.wind),Runway.number(r.gust))
        const mass=Runway.number(r.manualMass)>0?Runway.number(r.manualMass):runwayMass(index)
        return Planning.tableReference(activeProfile.runwayTableJson,runwayStages[index],
            {mass:mass,height:Runway.number(r.height),temp:Runway.number(r.temp),head:w?w.head:NaN,cross:w?w.cross:NaN,gustDifferent:!!w&&Runway.number(r.gust)!==Runway.number(r.wind),surface:Number(r.surface),slope:Runway.number(r.slope),referenceMass:Runway.number(activeProfile.maxTakeoff),minMass:Runway.number(activeProfile.empty)})
    }
    readonly property var tableReference: referenceFor(runwayStage)
    // A source example is never passed to runwayEffectiveInput; only a match is.
    readonly property var displayedRunwayReference: tableReference.match||tableReference.baseline||tableReference.rows[0]||null
    function runwayReferenceConditions(row) {
        return qsTr("%1 kg · Druckhöhe %2 m · %3 °C · Windkomponente %4 kt (+ Gegenwind) · %5 · Gefälle %6 %")
            .arg(fmt(row.mass,0)).arg(fmt(row.height,0)).arg(fmt(row.temp,0)).arg(fmt(row.head,0))
            .arg(row.surface===1?qsTr("Hartbelag"):qsTr("Gras")).arg(fmt(row.slope,1))
    }
    function runwayEffectiveInput(index){
        const r=runwayInputs[index]
        if(runwayModel!=="manual"||r.profileAuto===false||r.roll!==""||r.total!==""||r.source!=="")return r
        const ref=referenceFor(index)
        return ref.match?Object.assign({},r,{manual:true,roll:ref.match.roll,total:ref.match.total,source:ref.match.source}):r
    }
    readonly property var runwayMissing: Runway.inputIssues(runwayEffectiveInput(runwayStage),runwayStages[runwayStage],
        currentRunway.manual||!Runway.supportsAuto(runwayModel,runwayStages[runwayStage]))
    function saveLocalAip(source,from,until) {
        const r=currentRunway
        const previous=aipRows.find(x=>x.airfieldKey===r.airfieldKey&&x.runwayId===r.runwayId&&x.source===source.trim()&&x.from===from&&x.until===until)
        // Do not silently re-date distances from a different edition.
        const data=Runway.saveAipRecord(aipRows,{airfieldKey:r.airfieldKey,runwayId:r.runwayId,source:source,from:from,until:until,
            tora:runwayStage===0?r.tora:previous?previous.tora:"",toda:runwayStage===0?r.toda:previous?previous.toda:"",lda:runwayStage>0?r.lda:previous?previous.lda:""})
        if(!data||from>aipDay||until<aipDay||(runwayStage===0&&(!Runway.positive(Runway.number(r.tora))||!Runway.positive(Runway.number(r.toda))))||(runwayStage>0&&!Runway.positive(Runway.number(r.lda)))){runwayNotice=qsTr("AIP-Quelle, gültigen Zeitraum und veröffentlichte Strecken prüfen.");return false}
        if(Runway.parseAipCache(saved.aipDistancesJson)===null){runwayNotice=qsTr("Vorhandener AIP-Speicher ungültig; keine Daten überschrieben.");return false}
        aipRows=data;saved.aipDistancesJson=JSON.stringify(data);saved.sync()
        applyRunwayData();runwayNotice=qsTr("AIP-Eintrag lokal gespeichert. Gültigkeit und aktuelle NOTAM prüfen.");return true
    }
    function editRunway(key,value) {
        const a=Planning.copy(runwayInputs)
        if(key==="runwayId"){a[runwayStage]=Runway.selectAirfieldRunway(a[runwayStage],{id:value})}
        else a[runwayStage][key]=value
        if(["tora","toda","lda"].includes(key)){a[runwayStage].aipSource="";a[runwayStage].aipUntil=""}
        if(key!=="confirmed")runwayNotice=""
        if(key==="qnh"||key==="elevation"){const r=a[runwayStage],h=Runway.pressureAltitude(Runway.number(r.elevation),Runway.number(r.qnh));r.height=Number.isFinite(h)?h:""}
        if(key!=="confirmed"){
            a[runwayStage].confirmed=false
            if(["manualMass","qnh","elevation","height","temp","runway","windFrom","wind","gust","surface","slope","grassPct"].includes(key)){
                a[runwayStage].roll="";a[runwayStage].total="";a[runwayStage].source=""
            }
        }
        runwayInputs=a
        if(key==="safety")persistPreferences()
    }
    function invalidateRunway(force) {
        const a=Planning.copy(runwayInputs)
        for(let k=0;k<a.length;k++){
            const mass=runwayMass(k), newMass=Number.isFinite(mass)?mass:null
            if(force||a[k].calculationMass!==newMass){
                a[k].calculationMass=newMass
                a[k].confirmed=false;a[k].roll="";a[k].total="";a[k].source=""
            }
        }
        if(JSON.stringify(a)!==JSON.stringify(runwayInputs))runwayInputs=a
    }
    onCalculationChanged: if(initialized && !restoring) invalidateRunway(false)
    onActiveProfileChanged: if(initialized && !restoring) {
        // The old record was stored on each explicit edit. Never copy its fuel
        // or approval into a different aircraft while bindings are changing.
        applyRemembered()
        applyRunwayData()
        notice=qsTr("Luftfahrzeug gewechselt. Übernommene Eingaben und Bedingungen erneut prüfen.")
    }
    function runwayText(r) {
        if(!r)return ""
        let t=qsTr("Masse: %1 kg").arg(fmt(r.mass,1))+"\n"
        if(r.source.length)t+=qsTr("Quelle: ")+r.source+"\n"
        if(r.lookup.length)t+=r.lookup+"\n"
        if(r.wind)t+=qsTr("Kopfw./Rückenw. (+/−): %1 kt; Seitenwind: %2 kt").arg(fmt(r.wind.head,1)).arg(fmt(r.wind.cross,1))+"\n"
        if(r.base)t+=qsTr("Tabellen-/Handbuchbasis: %1 / %2 m").arg(fmt(r.base.roll,1)).arg(fmt(r.base.total,1))+"\n"
        if(r.adjusted)t+=qsTr("Korrigiert: %1 / %2 m").arg(r.adjusted.roll).arg(r.adjusted.total)+"\n"
        if(r.required)t+=qsTr("Mit Sicherheitszuschlag (Roll / über 15 m): %1 / %2 m").arg(r.required.roll).arg(r.required.total)+"\n"
        if(r.comparison)t+=qsTr("Rechnerischer Rest (Roll / Gesamt): %1 / %2 m").arg(r.comparison.rollMargin).arg(r.comparison.totalMargin)+"\n"
        if(r.issues.length)t+="\n"+r.issues.join("\n")+"\n"
        if(r.notes.length)t+="\n"+r.notes.join("\n")
        return t
    }


    Settings {
        id: saved
        // Stable category: preserve saved aircraft profiles and routes across the NBG rename.
        category: "NiederbergFlightPlanningV1"
        property string profileJson: ""
        property string planJson: ""
        property int profileIndex: 0 // legacy backup only
        property bool migratedToAircraftLibrary: false
        property string planAircraftSignature: ""
        property string rememberedJson: ""
        property string heightReference: ""
        property string aipDistancesJson: ""
    }
    FlightPlanningReport { id: pdfReport }
    Component.onCompleted: {
        try {
            if (!saved.migratedToAircraftLibrary) {
                let migration=Planning.migrateLegacyProfiles(saved.profileJson, p =>
                    Librarian.saveAircraftCopy(Navigator.aircraft.fromLegacyPlanningProfile(p),p.name))
                if (migration.ok) {
                    saved.migratedToAircraftLibrary=true
                    if (migration.count) notice=qsTr("Bisherige Profile in die Luftfahrzeugbibliothek kopiert. Bitte das passende Luftfahrzeug auswählen.")
                } else notice=qsTr("Profilübernahme nicht abgeschlossen; alte Daten bleiben erhalten: %1").arg(migration.error)
            }
            const localAip=Runway.parseAipCache(saved.aipDistancesJson)
            if(localAip)aipRows=localAip
            else notice=qsTr("Lokale AIP-Daten ungültig; ursprüngliche Daten bleiben erhalten.")
            const existing=Planning.parseRemembered(saved.rememberedJson)
            if(!existing) {
                notice=qsTr("Gespeicherte Planungsvorgaben konnten nicht geladen werden.")
                remembered=Planning.blankRemembered()
            } else if(!saved.rememberedJson.length && saved.planJson.length) {
                remembered=Planning.migrateRemembered(saved.planJson,saved.planAircraftSignature,aircraftKey)
            } else remembered=existing
        } catch(e) { notice = qsTr("Gespeicherte Eingaben konnten nicht vollständig geladen werden.") }
        applyRemembered()
        initialized = true
        section = Math.max(0, Math.min(3, initialTab))
        applyRunwayData()
        if(section===2)applyRunwayData()
        // Legacy fields are retired only after the new local record is written.
        if(!saved.rememberedJson.length)persistPreferences()
    }
    Component.onDestruction: abortWind()
    function persistPreferences() {
        if(!initialized || restoring || loadedAircraftKey!==aircraftKey)return
        remembered=Planning.rememberPlan(remembered,loadedAircraftKey,planData,preferredMslHeight,
            runwayInputs.map(p=>p.safety))
        saved.rememberedJson=JSON.stringify(remembered)
        saved.heightReference="msl"
        saved.planJson=""
        saved.planAircraftSignature=""
        saved.sync()
    }
    function applyRemembered() {
        restoring=true
        const key=aircraftKey
        const restored=Planning.restorePlan(remembered,key)
        loadedAircraftKey=key
        planData=Planning.planningDefaults(activeProfile,restored.plan)
        reusedInputs=Planning.planLoadKeys.some(k=>k!=="burnOrder" && restored.plan[k]!=="") ||
            restored.cruiseHeight!=="" || restored.safety.some(v=>v!=="")
        cancelWind("")
        onlineConsent=false
        altitudeEnabled=false
        usePlanningCurve=false
        manualAltitudeValues=({})
        advancedPerformance=false
        verticalEnabled=true
        altitudeInput=Altitude.fromProfile(activeProfile)
        let altitude=Planning.copy(altitudeInput)
        preferredMslHeight=sharedForecast||sharedManual?ForecastWindProvider.planningAltitudeFeet:(saved.heightReference==="msl"?restored.cruiseHeight:"")
        sectionTemperatures=({})
        if(!sharedForecast&&!sharedManual&&Planning.positive(Planning.number(preferredMslHeight)))ForecastWindProvider.planningAltitudeFeet=Number(preferredMslHeight)
        altitude.cruiseHeight=""
        altitude.confirmed=activeProfile.confirmed===true&&!!altitude.source
        altitudeInput=altitude
        verticalInput=Object.assign(Vertical.blank(),{climbTas:activeProfile.climbTas||"",descentTas:activeProfile.descentTas||""})
        resetLegWinds()
        runwayModel=Runway.defaultModel(activeProfile.name)
        runwayTableExpanded=false
        runwayStage=0
        runwayInputs=restored.safety.map((v,k)=>Object.assign(Runway.blank(),{safety:v!==""?v:activeProfile.planSource?(k===0?activeProfile.planTakeoffSafety:activeProfile.planLandingSafety):""}))
        clearMarkers()
        restoring=false
    }
    function resetRouteConditions() {
        restoring=true
        sectionTemperatures=({})
        const safety=runwayInputs.map(p=>p.safety)
        planData=Planning.planningDefaults(activeProfile,Planning.resetPlanningSection(planData,"route"))
        cancelWind("")
        onlineConsent=false
        altitudeEnabled=false
        usePlanningCurve=false
        manualAltitudeValues=({})
        altitudeInput=Object.assign(Altitude.fromProfile(activeProfile),{cruiseHeight:""})
        verticalInput=Vertical.blank()
        resetLegWinds()
        runwayStage=0
        runwayInputs=safety.map(v=>Object.assign(Runway.blank(),{safety:v}))
        clearMarkers()
        restoring=false
    }
    function resetSection(kind) {
        if(kind==="all") {
            remembered=Planning.blankRemembered()
            alternateWaypoint=null
            ForecastWindProvider.planningWindMode="none";ForecastWindProvider.planningLegAltitudes=({});ForecastWindProvider.planningDepartureEpoch=0
            applyRemembered()
            reusedInputs=false
            persistPreferences()
            notice=qsTr("Flugplanungsdaten zurückgesetzt. Luftfahrzeugprofile und Route bleiben erhalten.")
        } else if(kind==="load") {
            planData=Planning.planningDefaults(activeProfile,Planning.resetPlanningSection(planData,"load"))
                reusedInputs=false
            persistPreferences()
            notice=qsTr("Beladung, Kraftstoff und Reserven zurückgesetzt.")
        } else if(kind==="route") {
            // Clear route inputs and all route-dependent wind/piste observations.
            resetRouteConditions()
                persistPreferences()
            notice=qsTr("Routeingaben zurückgesetzt. Die gespeicherte Route bleibt erhalten.")
        } else if(kind==="altitude") {
            cancelWind("")
            onlineConsent=false
            altitudeEnabled=false
            usePlanningCurve=false
            manualAltitudeValues=({})
            preferredMslHeight=""
            altitudeInput=Object.assign(Altitude.fromProfile(activeProfile),{cruiseHeight:""})
            verticalInput=Vertical.blank()
            resetLegWinds()
            persistPreferences()
            notice=qsTr("Höhenleistung und Höhenwind zurückgesetzt.")
        } else if(kind==="runway") {
            let a=Planning.copy(runwayInputs)
            a[runwayStage]=Object.assign(Runway.blank(),{safety:activeProfile.planSource?(runwayStage===0?activeProfile.planTakeoffSafety:activeProfile.planLandingSafety):""})
            runwayInputs=a
            applyRunwayData()
            persistPreferences()
            notice=qsTr("Pisteneingaben für diesen Abschnitt zurückgesetzt.")
        }
    }
    function askReset(kind) {
        resetDialog.kind=kind
        resetDialog.open()
    }
    onPlanDataChanged: if (initialized && !restoring) {
        invalidateAltitude()
        clearMarkers()
    }
    function setPlan(key, value) {
        let next=Planning.copy(planData)
        next[key]=value
        if(["climbFlow","descFlow","climbMin","descMin"].includes(key))next.phaseConfirmed=false
        planData=next
        if(Planning.planLoadKeys.includes(key))persistPreferences()
    }
    function savePlanPdf() {
        let bytes=pdfReport.render(page.reportText())
        if (bytes.byteLength === 0 || bytes.length === 0) { page.notice=qsTr("PDF konnte nicht erzeugt werden.");return }
        FileExchange.saveContent(bytes, "application/pdf", "pdf", "EnrouteTB-Flugplanung")
    }
    function fmt(x, decimals) {
        return typeof x === "number" && Number.isFinite(x) ? x.toLocaleString(Qt.locale(), "f", decimals) : "—"
    }
    function reportText() {
        let c = calculation
        let t = "ENROUTE TB – FLUGPLANUNGSENTWURF\n" + new Date().toISOString() + "\n" + activeProfile.name + "\n"
        t += activeProfile.source + "\nKeine flugbetriebliche Freigabe. Mit gültigem Flughandbuch und Wägebericht abgleichen.\n\n"
        t += qsTr("Planungswerte vor dem Flug mit der tatsächlichen Beladung und Kraftstoffmenge abgleichen.") + "\n"
        t += "EINGABEN\n"
        for (let d of planFields) t += d.label + ": " + (effectivePlan.plan[d.key] === "" ? "—" : effectivePlan.plan[d.key]) + "\n"
        t += "Flugzeit inkl. eingegebener Phasen (min): "+fmt(c.totalMinutes,1)+"\n"
        t += "Tankreihenfolge: " + ["nicht festgelegt","Tank 1 zuerst","Tank 2 zuerst"][Number(planData.burnOrder)] + "\n"
        t += "\nFLUGZEUGDATEN\n"
        for (let d of profileFields) t += d.label + ": " + (effectivePlan.profile[d.key] === "" ? "—" : effectivePlan.profile[d.key]) + "\n"
        if(altitudeEnabled){
            t+="\nHÖHENLEISTUNG (Entwurf)\n"
            for(let key of Object.keys(altitudeInput))t+=key+": "+altitudeInput[key]+"\n"
            t+=altitudeText()+"\n"
        }
        if(verticalResult){
            t+="\nVERTIKALES STRECKENMODELL\n"+verticalText()+"\n"
            for(let key of Object.keys(verticalInput))t+=key+": "+verticalInput[key]+"\n"
            if(verticalInput.mode==="forecast"){
                if(usableForecast){
                    t+="Prognose UTC: "+new Date(usableForecast.valid).toISOString()+" | Abruf: "+new Date(usableForecast.fetched).toISOString()+"\n"+IconWind.attribution+"\n"
                    for(let j=0;j<usableForecast.winds.length;j++){
                        let w=Vertical.wind(usableForecast.winds[j])
                        t+=routeData[j].name+": "+fmt(w.from,0)+"° wahr / "+fmt(w.speed,1)+" kt\n"
                    }
                }else t+="Keine gültige ICON-Prognose.\n"
            }else t+="Reisewinde je Abschnitt: "+JSON.stringify(verticalInput.legWinds)+"\n"
        }
        if(sharedForecast&&planningWeatherSnapshot&&Number.isFinite(ForecastWindProvider.planningDepartureEpoch)&&ForecastWindProvider.planningDepartureEpoch>0)t+="\nPlanungswind: "+new Date(planningWeatherSnapshot.downloaded*1000).toISOString()+" | Abflug UTC: "+new Date(ForecastWindProvider.planningDepartureEpoch*1000).toISOString()+"\n"+planningWindNotice+"\n"
        t += "\nSTRECKE (wahre Kurse; "+(detailedPhasesReady?"Phasenmodell, TH am Teilstreckenbeginn":"Reiseflugmodell")+")\n"
        for (let l of c.legs) t += l.name + ": " + fmt(l.distance,1) + " NM | TC " + fmt(l.track,0) + "° | TH " + fmt(l.heading,0) + "° | GS " + fmt(l.gs,1) + " kt | " + fmt(l.minutes,1) + " min\n"
        if (c.fuel) {
            t += "\nKRAFTSTOFF (Liter)\n"
            for (let d of fuelRows) t += d.label + ": " + fmt(c.fuel[d.key],1) + "\n"
        }
        if (c.mass) {
            t += "\nMASSE UND SCHWERPUNKT (kg / m)\n"
            for (let d of massRows) {
                let p = c.mass[d.key]
                t += d.label + ": " + (p ? fmt(p.mass,1)+" / "+fmt(p.cg,3) : "—") + "\n"
            }
        }
        t += "\nSTART / LANDUNG (Entwurf) – " + Runway.names[Runway.types.indexOf(runwayModel)]+"\n"
        for(let k=0;k<runwayStages.length;k++) {
            t += ["Start","Ziel","Ausweichplatz"][k]+": "+runwayInputs[k].airport+" "+runwayInputs[k].runwayId+"\n"
            for(let key of ["manualMass","elevation","qnh","height","temp","runway","windFrom","wind","gust","surface","slope","grassPct","safety","tora","toda","lda","manual","roll","total","source","aipSource","aipUntil","confirmed"])
                if(runwayInputs[k][key]!=="")t+=key+": "+runwayInputs[k][key]+"\n"
            t+=runwayText(runwayResults[k])+"\n"
        }
        t += "\nHINWEISE\n" + (c.issues.length ? c.issues.join("\n") : "Keine Abweichung in den eingegebenen Teilprüfungen erkannt.") +
            "\nNicht unabhängig geprüft: Start-/Landestrecken, nichttragende Teile, individuelle Sonderbeladungsdiagramme, aktuelle Betriebs-/Reservevorschriften. Bei deaktiviertem Phasenmodell Steig-/Sinkzeit pauschal zusätzlich. Keine Gelände-/Hindernisprüfung.\n"
        return t
    }

    readonly property var planFields: [
        {key:"front",label:qsTr("Vordere Sitzgruppe einschließlich Ausrüstung (kg)")},
        {key:"rear",label:qsTr("Hintere Sitzgruppe (kg)")},
        {key:"bag",label:qsTr("Gepäck (kg)")},
        {key:"fuel1",label:qsTr("Tank 1, ausfliegbar (l)")},
        {key:"fuel2",label:qsTr("Tank 2, ausfliegbar (l)")},
        {key:"windFrom",label:qsTr("Wind aus (° wahr)")},
        {key:"windSpeed",label:qsTr("Windgeschwindigkeit (kt)")},
        {key:"climbMin",label:qsTr("Zusätzliche Steigflugzeit (min)")},
        {key:"descMin",label:qsTr("Zusätzliche Sinkflugzeit (min)")},
        {key:"climbFlow",label:qsTr("Manueller Steigverbrauch (l/h)")},
        {key:"descFlow",label:qsTr("Manueller Sinkverbrauch (l/h)")},
        {key:"phaseConfirmed",label:qsTr("Manuelle Phasenwerte bestätigt")},
        {key:"extraPct",label:qsTr("Verbrauchszuschlag auf Flugbedarf (%)")},
        {key:"alternateMin",label:qsTr("Ausweichflug (min bei Reiseflugverbrauch)")},
        {key:"reserveMin",label:qsTr("Endreserve (min bei Reiseflugverbrauch)")}
    ]
    component PhaseInputs: ColumnLayout {
        id:phasePanel
        Layout.fillWidth:true
        visible:!page.altitudeEnabled||page.baseCruiseFallback
        property bool expanded: false
        Label {
            Layout.fillWidth:true; wrapMode:Text.Wrap
            text:qsTr("Zusatzzeiten / Verbrauch: Steigen %1 min · %2 l/h; Sinken %3 min · %4 l/h")
                .arg(page.fmt(Planning.number(page.planData.climbMin),0))
                .arg(page.fmt(Planning.number(page.planData.climbFlow===""?page.activeProfile.climb:page.planData.climbFlow),1))
                .arg(page.fmt(Planning.number(page.planData.descMin),0))
                .arg(page.fmt(Planning.number(page.planData.descFlow===""?page.activeProfile.descent:page.planData.descFlow),1))
        }
        Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.activeProfile.planSource; text:qsTr("Profilvorschläge / manuelle Werte sind Planungsannahmen, keine bestätigten Handbuchleistungen.") }
        CheckBox { Layout.fillWidth:true; visible:page.planData.climbFlow!==""||page.planData.descFlow!==""
            text:qsTr("Phasenwerte als Schätzung bestätigen")
            enabled:(page.planData.climbFlow===""||Planning.positive(Planning.number(page.planData.climbFlow)))&&(page.planData.descFlow===""||Planning.positive(Planning.number(page.planData.descFlow)))
            checked:page.planData.phaseConfirmed===true; onToggled:page.setPlan("phaseConfirmed",checked) }
        Button { Layout.fillWidth:true; text:phasePanel.expanded?qsTr("Phasenwerte ausblenden"):qsTr("Phasenwerte bearbeiten"); onClicked:phasePanel.expanded=!phasePanel.expanded }
        ColumnLayout {
            Layout.fillWidth:true
            visible:phasePanel.expanded
            NumericInput { caption:qsTr("Zusatzzeit Steigen (min)"); currentValue:page.planData.climbMin; onEdited:v=>page.setPlan("climbMin",v) }
            NumericInput { caption:qsTr("Zusatzzeit Sinken (min)"); currentValue:page.planData.descMin; onEdited:v=>page.setPlan("descMin",v) }
            NumericInput { caption:qsTr("Steigverbrauch (l/h)"); currentValue:page.planData.climbFlow; onEdited:v=>page.setPlan("climbFlow",v) }
            NumericInput { caption:qsTr("Sinkverbrauch (l/h)"); currentValue:page.planData.descFlow; onEdited:v=>page.setPlan("descFlow",v) }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Leer = Handbuch-Profilwert. Vorschläge/Änderungen für diesen Flug prüfen.") }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.activeProfile.planSource; text:page.activeProfile.planSource }
            Button { Layout.fillWidth:true; visible:!!page.activeProfile.planSource; text:qsTr("Fehlende Profilvorschläge übernehmen"); onClicked:page.applyProfilePlanningDefaults() }
        }
    }
    readonly property var profileFields: [
        {key:"empty",label:qsTr("Leermasse inkl. nicht ausfliegbaren Kraftstoffs (kg)")},
        {key:"moment",label:qsTr("Leermoment (kg·m)")},
        {key:"maxTakeoff",label:qsTr("Max. Abflugmasse (kg)")},
        {key:"maxLanding",label:qsTr("Max. Landemasse (kg)")},
        {key:"frontArm",label:qsTr("Hebelarm vordere Sitzgruppe (m)")},
        {key:"rearArm",label:qsTr("Hebelarm hintere Sitzgruppe (m)")},
        {key:"bagArm",label:qsTr("Hebelarm Gepäck (m)")},
        {key:"frontMax",label:qsTr("Max. Last vordere Sitzgruppe (kg)")},
        {key:"rearMax",label:qsTr("Max. Last hintere Sitzgruppe (kg)")},
        {key:"frontMin",label:qsTr("Min. Last vordere Sitzgruppe (kg)")},
        {key:"bagMax",label:qsTr("Max. Gepäck (kg)")},
        {key:"density",label:qsTr("Kraftstoffdichte (kg/l)")},
        {key:"tank1Capacity",label:qsTr("Tank 1, ausfliegbare Kapazität (l)")},
        {key:"tank1Arm",label:qsTr("Hebelarm Tank 1 (m)")},
        {key:"tank2Capacity",label:qsTr("Tank 2, ausfliegbare Kapazität (l; 0 wenn nicht vorhanden)")},
        {key:"tank2Arm",label:qsTr("Hebelarm Tank 2 (m)")},
        {key:"tas",label:qsTr("Reiseflug-TAS (kt)")},
        {key:"cruise",label:qsTr("Reiseflugverbrauch (l/h)")},
        {key:"climb",label:qsTr("Steigflugverbrauch (l/h)")},
        {key:"descent",label:qsTr("Sinkflugverbrauch (l/h)")},
        {key:"taxi",label:qsTr("Anlassen und Rollen (l)")},
        {key:"minMass",label:qsTr("Untere Masse des CG-Diagramms (kg)")},
        {key:"knee",label:qsTr("Knickpunkt der CG-Grenzlinien (kg)")},
        {key:"frontLow",label:qsTr("Vordere CG-Grenze bis Knickpunkt (m)")},
        {key:"frontHigh",label:qsTr("Vordere CG-Grenze bei MTOM (m)")},
        {key:"aftLow",label:qsTr("Hintere CG-Grenze bis Knickpunkt (m)")},
        {key:"aftHigh",label:qsTr("Hintere CG-Grenze bei MTOM (m)")}
    ]
    readonly property var fuelRows: [
        {key:"taxi",label:qsTr("Anlassen und Rollen")},
        {key:"cruise",label:qsTr("Reiseflug")},
        {key:"climb",label:qsTr("Steigflug")},
        {key:"descent",label:qsTr("Sinkflug")},
        {key:"trip",label:qsTr("Flugbedarf bis Ziel")},
        {key:"contingency",label:qsTr("Verbrauchszuschlag")},
        {key:"alternate",label:qsTr("Ausweichflug")},
        {key:"reserve",label:qsTr("Endreserve")},
        {key:"required",label:qsTr("Gesamtbedarf")},
        {key:"landing",label:qsTr("Rest am Ziel ohne Zuschlag/Ausweichflug")},
        {key:"margin",label:qsTr("Vorrat minus Gesamtbedarf")}
    ]
    readonly property var massRows: [
        {key:"ramp",label:qsTr("Vor Rollen")},
        {key:"takeoff",label:qsTr("Beim Start")},
        {key:"landing",label:qsTr("Am Ziel")},
        {key:"final",label:qsTr("Nach Ausweichflug/Zuschlag")},
        {key:"emptyFuel",label:qsTr("Ohne ausfliegbaren Kraftstoff")}
    ]

    Dialog {
        id:aipDialog
        title:qsTr("AIP-Strecken speichern")
        modal:true
        width:Math.min(page.width-24,440)
        anchors.centerIn:parent
        standardButtons:Dialog.Cancel
        contentItem:ColumnLayout {
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Nur tatsächlich veröffentlichte, für diese Pistenrichtung geprüfte Strecken speichern. Quelle und Gültigkeit angeben.") }
            TextField { id:aipSourceField; Layout.fillWidth:true; placeholderText:qsTr("AIP-Ausgabe / Seite / Quelle") }
            TextField { id:aipFromField; Layout.fillWidth:true; placeholderText:qsTr("Gültig ab (JJJJ-MM-TT)") }
            TextField { id:aipUntilField; Layout.fillWidth:true; placeholderText:qsTr("Gültig bis (JJJJ-MM-TT)") }
            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:page.runwayNotice.length>0; text:page.runwayNotice }
            Button { Layout.fillWidth:true; text:qsTr("Lokal speichern"); onClicked:if(page.saveLocalAip(aipSourceField.text,aipFromField.text,aipUntilField.text))aipDialog.close() }
        }
    }
    Dialog {
        id:alternateSearch
        title:qsTr("Ausweichflugplatz auswählen")
        modal:true
        parent:Overlay.overlay
        anchors.centerIn:parent
        width:Math.min(page.width-24,520)
        height:Math.min(page.height*.85,600)
        standardButtons:Dialog.Cancel
        onOpened:{alternateFilter.clear();alternateFilter.forceActiveFocus()}
        ColumnLayout {
            anchors.fill:parent
            FilterField { id:alternateFilter; Layout.fillWidth:true; inputMethodHints:Qt.ImhNoPredictiveText }
            ListView {
                id:alternateList
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true
                model:NameFilterProxyModel {
                    sourceModel:WaypointSearchModel {}
                    filterRoleName:"searchKey"; filterRoleIsSimplified:true; filter:alternateFilter.filter
                }
                delegate:ItemDelegate {
                    required property waypoint waypoint
                    width:alternateList.width
                    visible:waypoint.type==="AD"
                    height:visible?implicitHeight:0
                    text:waypoint.shortName+" · "+waypoint.extendedName
                    onClicked:{page.selectAlternate(waypoint);alternateSearch.close()}
                }
            }
        }
    }

    component NumericInput: RowLayout {
        id: field
        property string caption
        property var currentValue
        property int decimals: 2
        signal edited(string newValue)
        Layout.fillWidth: true
        spacing: 10
        Label {
            text: field.caption
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        TextField {
            Layout.preferredWidth: Math.min(132,field.width*0.40)
            Layout.minimumWidth: 75
            horizontalAlignment: Text.AlignRight
            placeholderText: "—"
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            selectByMouse: true
            Accessible.name: field.caption
            text: field.currentValue === undefined || field.currentValue === null ? "" :
                typeof field.currentValue==="number" ? (Number.isFinite(field.currentValue)?String(Number(field.currentValue.toFixed(field.decimals))):"") : String(field.currentValue)
            onTextEdited: field.edited(text)
        }
    }
    component SectionTitle: Label {
        Layout.fillWidth: true
        font.bold: true
        font.pixelSize: 18
        topPadding: 8
        wrapMode: Text.Wrap
    }
    component MenuRow: ItemDelegate {
        id: tile
        property string description: ""
        property string artwork: ""
        property string symbol: ""
        Layout.fillWidth: true
        padding: 10
        implicitHeight: Math.max(64,contentItem.implicitHeight+20)
        background: Rectangle {
            radius: 10
            color: tile.down ? page.softColor : page.tileColor
            border.color: page.edgeColor
        }
        contentItem: RowLayout {
            spacing: 12
            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 42
                radius: 9
                color: "#eaf3f2"
                Image { anchors.centerIn: parent; width:24; height:24; source:tile.artwork; visible:source.toString().length>0; fillMode:Image.PreserveAspectFit }
                Label { anchors.centerIn:parent; text:tile.symbol; visible:tile.artwork.length===0; color:"#236064"; font.pixelSize:23 }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 3
                Label { Layout.fillWidth:true; text:tile.text; textFormat:Text.PlainText; font.bold:true; wrapMode:Text.Wrap }
                Label { Layout.fillWidth:true; text:tile.description; textFormat:Text.PlainText; font.pixelSize:12; opacity:0.8; wrapMode:Text.Wrap }
            }
            Label { text:"›"; font.pixelSize:25; color:page.actionColor }
        }
        Accessible.description: description
    }
    component InfoPanel: Rectangle {
        id: info
        property string message: ""
        Layout.fillWidth: true
        radius: 8
        color: Material.theme===Material.Dark?"#453923":"#fff7e2"
        implicitHeight: infoLabel.implicitHeight+20
        Label {
            id: infoLabel
            anchors.fill: parent
            anchors.margins: 10
            color: Material.theme===Material.Dark?"#ffe0a6":"#805c16"
            text:info.message
            wrapMode:Text.Wrap
        }
    }
    component Metric: Rectangle {
        id: metric
        property string caption: ""
        property string value: "—"
        Layout.fillWidth: true
        implicitHeight: metricLabels.implicitHeight+20
        radius: 10
        color: page.tileColor
        border.color: page.edgeColor
        ColumnLayout {
            id: metricLabels
            anchors.fill:parent
            anchors.margins:10
            Label { Layout.fillWidth:true; text:metric.caption; opacity:0.8; wrapMode:Text.Wrap }
            Label { Layout.fillWidth:true; text:metric.value; font.bold:true; font.pixelSize:21; wrapMode:Text.Wrap }
        }
    }
    component FuelResult: RowLayout {
        id: fuelResult
        property string caption: ""
        property string value: "—"
        Layout.fillWidth:true
        Label { Layout.fillWidth:true; text:fuelResult.caption; wrapMode:Text.Wrap }
        Label { text:fuelResult.value; font.bold:true }
    }
    Dialog {
        id: resetDialog
        property string kind: "all"
        anchors.centerIn: parent
        width: Math.min(page.width-24,520)
        modal: true
        title: kind==="all"?qsTr("Flugplanung zurücksetzen?"):qsTr("Bereich zurücksetzen?")
        standardButtons: Dialog.Yes | Dialog.No
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            text: resetDialog.kind==="all"?
                qsTr("Alle lokal gemerkten Flugplanungseingaben werden gelöscht. Gespeicherte Luftfahrzeuge und die Route bleiben erhalten."):
                qsTr("Die Eingaben dieses Bereichs werden zurückgesetzt. Andere gespeicherte Luftfahrzeugdaten bleiben erhalten.")
        }
        onAccepted: page.resetSection(kind)
    }
    header: PageHeader {
        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right
        topPadding: SafeInsets.top
        ToolButton {
            id: backButton
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            icon.source: "/icons/material/ic_arrow_back.svg"
            onClicked: page.back()
        }
        Label {
            anchors.left: backButton.right
            anchors.leftMargin: 12
            anchors.right: headerMenu.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: page.title
            font.pixelSize: 20
            elide: Text.ElideRight
        }
        ToolButton {
            id: headerMenu
            anchors.right:parent.right
            anchors.verticalCenter:parent.verticalCenter
            icon.source:"/icons/material/ic_more_vert.svg"
            onClicked: resetMenu.open()
            AutoSizingMenu {
                id: resetMenu
                MenuItem { text:qsTr("Gesamte Flugplanung zurücksetzen"); onTriggered:page.askReset("all") }
                MenuItem { text:qsTr("Planungsentwurf kopieren"); onTriggered:page.notice=PlatformAdaptor.setClipboardText(page.reportText())?qsTr("Planungsentwurf kopiert."):qsTr("Zwischenablage nicht verfügbar.") }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right
        anchors.bottomMargin: SafeInsets.bottom
        spacing: 6
        ScrollView {
            id: scroller
            Layout.fillHeight: true
            Layout.fillWidth: true
            contentWidth: availableWidth
            clip: true
            onHeightChanged: {
                const focused=ApplicationWindow.activeFocusControl
                const flick=contentItem
                if(focused && flick && Qt.inputMethod.visible) {
                    const pos=focused.mapToItem(flick.contentItem,0,0)
                    if(pos.y+focused.height>flick.contentY+height)
                        flick.contentY=Math.max(0,pos.y+focused.height-height+16)
                }
            }
            ColumnLayout {
                width: scroller.availableWidth
                spacing: 10
                Item { Layout.preferredHeight: 4 }
                Rectangle {
                    visible:page.section===0
                    Layout.fillWidth:true
                    Layout.leftMargin:12; Layout.rightMargin:12
                    implicitHeight:activeRow.implicitHeight+24
                    radius:12; color:page.softColor; border.color:page.edgeColor
                    RowLayout {
                        id:activeRow
                        anchors.fill:parent; anchors.margins:12; spacing:10
                        Image { Layout.preferredWidth:34; Layout.preferredHeight:34; source:"/icons/material/ic_airplanemode_active.svg"; fillMode:Image.PreserveAspectFit }
                        ColumnLayout {
                            Layout.fillWidth:true
                            Label { Layout.fillWidth:true; text:page.activeProfile.name; textFormat:Text.PlainText; font.bold:true; font.pixelSize:20; wrapMode:Text.Wrap }
                            Label { Layout.fillWidth:true; text:page.activeProfile.name==="D-TEST"?qsTr("Nur Testbetrieb"):page.activeProfile.confirmed?qsTr("Daten abgeglichen"):qsTr("Flugzeugdaten prüfen"); wrapMode:Text.Wrap }
                        }
                        ColumnLayout {
                            spacing:0
                            Button { text:qsTr("Wechseln"); flat:true; onClicked:Global.stackView.push("AircraftLibrary.qml") }
                            Button { text:qsTr("Bearbeiten"); flat:true; onClicked:Global.stackView.push("AircraftPage.qml") }
                        }
                    }
                }
                Label {
                    visible:page.section!==0
                    Layout.fillWidth:true; Layout.leftMargin:12; Layout.rightMargin:12
                    text:page.activeProfile.name+(page.activeProfile.name==="D-TEST"?qsTr(" · Nur Testbetrieb"):"")
                    textFormat:Text.PlainText; font.bold:true; color:page.actionColor; wrapMode:Text.Wrap
                }
                Label {
                    visible: page.notice.length > 0 && (page.section===0)
                    Layout.fillWidth: true
                    Layout.leftMargin:12; Layout.rightMargin:12
                    text: page.notice
                    textFormat:Text.PlainText
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    visible: page.section === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    MenuRow {
                        text:page.routeLabel
                        description:page.routeData.length?qsTr("%1 NM · %2 Abschnitte · Route bearbeiten").arg(page.fmt(page.routeDistance,1)).arg(page.routeData.length):qsTr("Aktuelle Enroute-Route bearbeiten")
                        artwork:"/icons/material/ic_map.svg"
                        onClicked:Global.stackView.push("FlightRouteEditor.qml")
                    }
                    MenuRow {
                        text:qsTr("Neue Flugplanung (TEST)")
                        description:qsTr("Getrennter A–B–B-Testrechner; bisherige Planung bleibt erhalten")
                        artwork:"/icons/material/ic_timeline.svg"
                        onClicked:Global.stackView.push("nbgtrial/NbgTrialPage.qml",{initialPlan:page.planData})
                    }
                    MenuRow { text:qsTr("Route und Wind"); description:qsTr("Streckenabschnitte, Kurs, Winddaten"); artwork:"/icons/material/ic_timeline.svg"; onClicked:page.openSection(4) }
                    MenuRow { text:qsTr("Beladung und Kraftstoff"); description:page.loadValuesComplete?qsTr("Besatzung, Tanks und Reserven"):qsTr("Pflichtwerte fehlen"); symbol:"⛽"; onClicked:page.openSection(5) }
                    MenuRow { text:qsTr("Höhenprofil und Flugleistung"); description:qsTr("Reisehöhe, Steigflug, Höhenwind"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(3) }
                    MenuRow { text:qsTr("Start- und Landestrecken"); description:qsTr("Start, Ziel und Ausweichplatz"); artwork:"/icons/material/ic_flight_land.svg"; onClicked:page.openSection(2) }
                    MenuRow { text:qsTr("Masse und Schwerpunkt"); description:qsTr("Beladungsprüfung und Diagramm"); symbol:"⚖"; onClicked:page.openSection(6) }
                    InfoPanel { message:qsTr("Planungsentwurf · keine flugbetriebliche Freigabe.") }
                    Button { Layout.fillWidth:true; text:qsTr("Gesamte Flugplanung zurücksetzen"); onClicked:page.askReset("all") }

                }
                ColumnLayout {
                    visible: page.section === 4
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    SectionTitle { text:page.routeLabel }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.routeData.length?qsTr("%1 NM · %2 Streckenabschnitte").arg(page.fmt(page.routeDistance,1)).arg(page.routeData.length):qsTr("Lege zunächst eine Route mit mindestens zwei Wegpunkten an.") }
                    Button { Layout.fillWidth:true; text:qsTr("Route bearbeiten"); onClicked:Global.stackView.push("FlightRouteEditor.qml") }
                    SectionTitle { text:qsTr("Wind und Flugphasen") }
                    MenuRow {
                        text:qsTr("Winddaten bearbeiten")
                        description:page.sharedForecastPlan?(page.sharedForecastPlan.ok?qsTr("Vorhersage für alle Abschnitte verfügbar"):WindMath.errorText(page.sharedForecastPlan.reason)):qsTr("Automatische Vorhersage oder manueller Wind")
                        artwork:"/icons/material/ic_wb_sunny.svg"
                        onClicked:Global.stackView.push("FlightRouteEditor.qml",{initialWindTab:true})
                    }
                    MenuRow { text:qsTr("Höhenprofil und Flugleistung"); description:qsTr("Reisehöhe, Phasenzeiten und Verbrauch"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(3) }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.altitudeEnabled&&page.verticalEnabled?qsTr("Strecke und Kraftstoff getrennt nach Flugphasen. Höhenwind im Bereich Höhe eingeben."):qsTr("Reiseflug für die gesamte Strecke; Steig- und Sinkzeiten werden zusätzlich angesetzt.") }
                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("route") }

                }
                ColumnLayout {
                    visible: page.section === 5
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    InfoPanel { visible:page.reusedInputs; message:qsTr("Letzte Eingaben übernommen – aktuelle Beladung prüfen.") }
                    SectionTitle { text:qsTr("Beladung") }
                    Repeater {
                        model:page.planFields.filter(f=>["front","rear","bag"].includes(f.key)&&(f.key!=="rear"||Planning.number(page.activeProfile.rearMax)!==0))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label; currentValue:page.planData[modelData.key]; onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    SectionTitle { text:qsTr("Kraftstoff") }
                    Repeater {
                        model:page.planFields.filter(f=>["fuel1","fuel2"].includes(f.key)&&(f.key!=="fuel2"||Planning.number(page.activeProfile.tank2Capacity)!==0))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label; currentValue:page.planData[modelData.key]; onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    ComboBox {
                        Layout.fillWidth:true
                        visible:Planning.number(page.planData.fuel1)>0&&Planning.number(page.planData.fuel2)>0
                        model:[qsTr("Tankreihenfolge nicht festgelegt"),qsTr("Tank 1 zuerst"),qsTr("Tank 2 zuerst")]
                        currentIndex:Number(page.planData.burnOrder)
                        onActivated:index=>page.setPlan("burnOrder",index)
                    }
                    SectionTitle { text:qsTr("Reserven und Zuschläge") }
                    Repeater {
                        model:page.planFields.filter(f=>["alternateMin","reserveMin","extraPct"].includes(f.key))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label; currentValue:page.planData[modelData.key]; onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Leere optionale Felder gelten als 0. Pilotengewicht, tatsächliche Tankfüllung und Endreserve eingeben.") }
                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("load") }

                }
                ColumnLayout {
                    visible: page.section === 1
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    InfoPanel { message:qsTr("Planungsentwurf · keine Flugfreigabe. Fehlende Daten und Bedingungen prüfen.") }
                    InfoPanel { visible:page.planningWindNotice.length>0; message:page.planningWindNotice }
                    InfoPanel { visible:page.baseCruiseFallback; message:qsTr("Reiseflug-Schätzung: detaillierte Flugphasen fehlen.") }
                    RowLayout {
                        Layout.fillWidth:true
                        Metric { caption:qsTr("Strecke"); value:page.routeData.length?page.fmt(page.routeDistance,1)+" NM":"—" }
                        Metric { caption:qsTr("Flugzeit (Entwurf)"); value:Number.isFinite(page.calculation.totalMinutes)?page.fmt(page.calculation.totalMinutes,1)+" min":"—" }
                    }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!page.detailedPhasesReady&&Number.isFinite(page.calculation.routeMinutes); text:qsTr("Reiseflug: %1 min · zusätzliche Flugphasen gemäß Eingabe").arg(page.fmt(page.calculation.routeMinutes,1)) }
                    SectionTitle { text:qsTr("Kraftstoff") }
                    FuelResult { caption:qsTr("Vorrat"); value:Planning.number(page.planData.fuel1)>=0&&Planning.number(page.planData.fuel2)>=0?page.fmt(Planning.number(page.planData.fuel1)+Planning.number(page.planData.fuel2),1)+" l":"—" }
                    FuelResult { caption:qsTr("Gesamtbedarf inkl. Reserven"); value:page.calculation.fuel?page.fmt(page.calculation.fuel.required,1)+" l":"—" }
                    FuelResult { caption:qsTr("Vorrat minus Gesamtbedarf"); value:page.calculation.fuel?page.fmt(page.calculation.fuel.margin,1)+" l":"—" }
                    MenuRow { text:qsTr("Kraftstoffberechnung"); description:qsTr("Einzelbedarf, Reserve, Rest am Ziel"); symbol:"⛽"; onClicked:page.openSection(7) }
                    MenuRow { text:qsTr("Masse und Schwerpunkt"); description:qsTr("Massen und Schwerpunktdiagramm"); symbol:"⚖"; onClicked:page.openSection(6) }
                    MenuRow { text:qsTr("Pistenprüfung"); description:qsTr("Start, Ziel und Ausweichplatz"); artwork:"/icons/material/ic_flight_land.svg"; onClicked:page.openSection(2) }
                    MenuRow { text:qsTr("Navigationslog"); description:qsTr("Kurse, Zeiten und Geschwindigkeit"); artwork:"/icons/material/ic_book.svg"; onClicked:page.openSection(8) }
                    MenuRow { visible:!page.loadValuesComplete; text:qsTr("Beladung und Kraftstoff ergänzen"); description:qsTr("Fehlende Pflichtangaben"); artwork:"/icons/material/ic_info_outline.svg"; onClicked:page.openSection(5) }
                    SectionTitle { text: qsTr("Prüfhinweise") }
                    Repeater {
                        model: page.calculation.issues
                        delegate: Label {
                            required property string modelData
                            Layout.fillWidth: true
                            color: "#e6a23c"
                            text: "• " + modelData
                            wrapMode: Text.Wrap
                        }
                    }
                    Label {
                        visible: page.calculation.issues.length === 0
                        Layout.fillWidth: true
                        text: qsTr("Keine Abweichungen in den eingegebenen Teilprüfungen erkannt. Sondergrenzen und übrige Flugvorbereitung separat prüfen.")
                        wrapMode: Text.Wrap
                    }

                }
                ColumnLayout {
                    visible: page.section === 7
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8
                    SectionTitle { text: qsTr("Kraftstoff") }
                    InfoPanel { visible:page.calculation.issues.some(x=>x.indexOf("Flugverbrauch")>=0); message:page.calculation.issues.filter(x=>x.indexOf("Flugverbrauch")>=0).join("\n") }
                    Button { Layout.fillWidth:true; text:qsTr("Flugphasen und Verbrauch ergänzen"); onClicked:page.openSection(4) }
                    InfoPanel { visible:page.staleWindNotice.length>0; message:page.staleWindNotice }
                    InfoPanel { visible:page.baseCruiseFallback; message:qsTr("Basis-Reiseflug-Schätzung: fehlende Flugphasen berücksichtigen.") }
                    Repeater {
                        model: page.fuelRows
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.label; wrapMode: Text.Wrap }
                            Label { text: page.calculation.fuel ? page.fmt(page.calculation.fuel[modelData.key],1)+" l" : "—" }
                        }
                    }

                }
                ColumnLayout {
                    visible: page.section === 6
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    InfoPanel { visible:!page.loadValuesComplete; message:qsTr("Fehlende Pflichtangaben; Teilergebnisse sind weiterhin sichtbar.") }
                    InfoPanel { visible:page.staleWindNotice.length>0; message:page.staleWindNotice }
                    InfoPanel { visible:page.baseCruiseFallback; message:qsTr("Basis-Reiseflug-Schätzung aktiv; fehlende Flugphasen berücksichtigen.") }
                    InfoPanel { visible:!page.calculation.mass||!page.calculation.mass.landing; message:page.calculation.issues.filter(s=>s.indexOf("Landemasse")>=0||s.indexOf("Wind")>=0||s.indexOf("Flugverbrauch")>=0).join("\n")||qsTr("Landemasse fehlt: Route, Leistungsdaten und Kraftstoff prüfen.") }
                    Label { Layout.fillWidth:true; visible:Number.isFinite(page.calculation.landingFuel); text:qsTr("Kraftstoff am Ziel: %1 l").arg(page.fmt(page.calculation.landingFuel,1)) }
                    Button { Layout.fillWidth:true; visible:!Number.isFinite(page.calculation.tripFuel); text:qsTr("Flugphasen und Verbrauch ergänzen"); onClicked:page.openSection(4) }
                    Button { Layout.fillWidth:true; text:qsTr("Beladung bearbeiten"); onClicked:page.openSection(5) }
                    SectionTitle { text: qsTr("Masse und Schwerpunkt") }
                    Repeater {
                        model: page.massRows
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.label; wrapMode: Text.Wrap }
                            Label {
                                readonly property var p: page.calculation.mass ? page.calculation.mass[modelData.key] : null
                                text: p ? page.fmt(p.mass,1)+" kg / "+page.fmt(p.cg*1000,0)+" mm" : "—"
                            }
                        }
                    }
                    Canvas {
                        id: cgChart
                        Layout.fillWidth:true
                        Layout.preferredHeight:300
                        visible:chartGeometry!==null
                        readonly property var chartGeometry:Planning.cgChartGeometry(page.calculation,page.massRows.map(d=>d.key))
                        property int chosenPoint: -1
                        property bool rendered:false
                        property bool paintFailed:false
                        function repaint(){rendered=false;paintFailed=false;if(available&&visible)requestPaint()}
                        onChartGeometryChanged:repaint()
                        onAvailableChanged:repaint()
                        onVisibleChanged:repaint()
                        onWidthChanged:repaint()
                        onHeightChanged:repaint()
                        Component.onCompleted:repaint()
                        onPaint: {
                            if(!chartGeometry||width<120||height<100)return
                            try {
                                const ctx=getContext("2d"), e=chartGeometry
                                ctx.clearRect(0,0,width,height)
                                const ink=Material.theme===Material.Dark?"#e9f4f4":"#233637"
                                const grid=Material.theme===Material.Dark?"#496061":"#dce6e5"
                                const x=v=>48+(width-70)*(v-e.xmin)/(e.xmax-e.xmin)
                                const y=v=>height-42-(height-65)*(v-e.ymin)/(e.ymax-e.ymin)
                                ctx.font="12px sans-serif";ctx.lineWidth=1;ctx.fillStyle=ink
                                ctx.fillText("kg",8,15);ctx.fillText("Schwerpunkt (mm)",Math.max(50,width/2-55),height-4)
                                for(let v=e.xmin;v<=e.xmax+1e-8;v+=e.xstep){
                                    const xx=x(v);ctx.strokeStyle=grid;ctx.beginPath();ctx.moveTo(xx,23);ctx.lineTo(xx,height-42);ctx.stroke()
                                    ctx.fillText((v*1000).toFixed(0),xx-12,height-25)
                                }
                                for(let v=e.ymin;v<=e.ymax+1e-8;v+=e.ystep){
                                    const yy=y(v);ctx.strokeStyle=grid;ctx.beginPath();ctx.moveTo(48,yy);ctx.lineTo(width-22,yy);ctx.stroke()
                                    ctx.fillText(v.toFixed(0),4,yy+4)
                                }
                                ctx.strokeStyle=ink;ctx.beginPath();ctx.moveTo(48,23);ctx.lineTo(48,height-42);ctx.lineTo(width-22,height-42);ctx.stroke()
                                ctx.fillStyle="rgba(55,155,160,0.22)";ctx.strokeStyle="#36a9aa";ctx.lineWidth=2;ctx.beginPath()
                                for(let k=0;k<e.polygon.length;k++){const p=e.polygon[k];if(k===0)ctx.moveTo(x(p.cg),y(p.mass));else ctx.lineTo(x(p.cg),y(p.mass))}
                                ctx.closePath();ctx.fill();ctx.stroke()
                                // Full tank depletion is hypothetical (grey). Highlight only the known planned path.
                                ctx.strokeStyle=e.out?"#e47b42":"#899599";ctx.lineWidth=1.5;ctx.beginPath()
                                for(let k=0;k<e.trajectory.length;k++){const p=e.trajectory[k];if(k===0)ctx.moveTo(x(p.cg),y(p.mass));else ctx.lineTo(x(p.cg),y(p.mass))}
                                ctx.stroke()
                                const start=page.calculation.mass.takeoff,end=page.calculation.mass.landing
                                if(start&&end){
                                    const planned=e.trajectory.filter(p=>p.mass<start.mass&&p.mass>end.mass)
                                    ctx.strokeStyle="#198c80";ctx.lineWidth=3;ctx.beginPath();ctx.moveTo(x(start.cg),y(start.mass))
                                    for(let p of planned)ctx.lineTo(x(p.cg),y(p.mass))
                                    ctx.lineTo(x(end.cg),y(end.mass));ctx.stroke()
                                }
                                ctx.fillStyle=ink;ctx.font="10px sans-serif"
                                ctx.fillText(qsTr("Profilgrenze")+" "+e.polygon[e.polygon.length/2-1].mass+" kg",48,15)
                                const colors=["#65747a","#387fce","#198c80","#b77b13","#778088"]
                                for(let k=0;k<e.points.length;k++){
                                    const p=e.points[k];ctx.fillStyle=colors[p.index-1];ctx.beginPath();ctx.arc(x(p.cg),y(p.mass),4.5,0,Math.PI*2);ctx.fill()
                                }
                                rendered=true;paintFailed=false
                            }catch(error){console.warn("CG chart rendering:",error);paintFailed=true;rendered=false}
                        }
                        TapHandler {
                            onTapped:eventPoint=>{
                                const e=cgChart.chartGeometry;if(!e)return
                                const x=v=>48+(cgChart.width-70)*(v-e.xmin)/(e.xmax-e.xmin)
                                const y=v=>cgChart.height-42-(cgChart.height-65)*(v-e.ymin)/(e.ymax-e.ymin)
                                let list=e.points.map(p=>({p:p,d:Math.hypot(x(p.cg)-eventPoint.position.x,y(p.mass)-eventPoint.position.y)})).filter(a=>a.d<28).sort((a,b)=>a.d-b.d)
                                if(list.length){let k=list.findIndex(a=>a.p.index===cgChart.chosenPoint);cgChart.chosenPoint=list[(k+1)%list.length].p.index}
                            }
                        }
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap
                        readonly property var point:cgChart.chartGeometry?cgChart.chartGeometry.points.find(p=>p.index===cgChart.chosenPoint):null
                        visible:!!point
                        text:point?qsTr("%1: %2 kg · %3 mm · %4 l").arg(point.name).arg(page.fmt(point.mass,1)).arg(page.fmt(point.cg*1000,0)).arg(page.fmt(point.fuel,1)):""
                    }
                    InfoPanel { visible:!!page.calculation.mass&&!cgChart.rendered; message:cgChart.paintFailed?qsTr("Schwerpunktdiagramm konnte nicht gezeichnet werden. Zahlenwerte prüfen."):!cgChart.chartGeometry?qsTr("Keine gültigen Schwerpunktgrenzen für das Diagramm."):qsTr("Schwerpunktdiagramm wird vorbereitet.") }
                    RowLayout {
                        visible:cgChart.rendered
                        Layout.fillWidth:true
                        Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#387fce"; text:qsTr("● Start") }
                        Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#198c80"; text:page.calculation.mass&&page.calculation.mass.landing?qsTr("● Ziel"):qsTr("Ziel: fehlt") }
                        Label { Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#b77b13"; text:page.calculation.mass&&page.calculation.mass.final?qsTr("● Ausweich"):qsTr("Ausweich: fehlt") }
                    }
                    Label {
                        Layout.fillWidth:true;visible:cgChart.rendered;wrapMode:Text.Wrap
                        text:(page.calculation.cg&&page.calculation.cg.out?qsTr("Tankentleerung überschreitet hinterlegte Grenzen."):qsTr("Tankentleerung innerhalb hinterlegter Grenzen."))+" "+qsTr("Fläche: Profilgrenzen · Grün: geplante Strecke Start–Ziel · Grau: hypothetische Tankentleerung. Punkte antippen. Keine amtliche Freigabe.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Start- und Landestrecken prüfen")
                        onClicked: page.openSection(2)
                    }

                }
                ColumnLayout {
                    visible: page.section === 8
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8
                    RouteProfileView {
                        Layout.fillWidth: true
                        active: page.visible && page.section===8
                        routeData: page.routeData
                        verticalResult: page.verticalResult
                        commonHeight: Planning.number(page.preferredMslHeight===""?(page.sharedForecast?ForecastWindProvider.planningAltitudeFeet:""):page.preferredMslHeight)
                        legHeights: ForecastWindProvider.planningLegAltitudes
                        suggestedQnh: Runway.number(page.runwayInputs[0].qnh)
                    }
                    SectionTitle { text: qsTr("Navigationslog (wahr)") }
                    Label {
                        visible: !!page.verticalResult
                        Layout.fillWidth: true
                        text: page.verticalText()
                        wrapMode: Text.Wrap
                    }
                    Button {
                        visible: !!page.verticalResult
                        enabled: !!page.verticalResult && page.verticalResult.ready && page.verticalResult.markers.length>0
                        Layout.fillWidth: true
                        text: qsTr("TOC / TOD auf Karte anzeigen")
                        onClicked: page.publishMarkers()
                    }
                    Label {
                        Layout.fillWidth: true
                        text: (page.detailedPhasesReady?qsTr("Strecke: %1 NM · Gesamtflugzeit: %2 min"):qsTr("Strecke: %1 NM · Reiseflugzeit: %2 min")).arg(page.fmt(page.calculation.distance,1)).arg(page.fmt(page.calculation.routeMinutes,1))
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: page.calculation.legs
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.name; font.bold: true; wrapMode: Text.Wrap }
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("%1 NM · TC %2° · TH %3° · GS %4 kt · %5 min").arg(page.fmt(modelData.distance,1)).arg(page.fmt(modelData.track,0)).arg(page.fmt(modelData.heading,0)).arg(page.fmt(modelData.gs,1)).arg(page.fmt(modelData.minutes,1))
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Nicht unabhängig geprüft: Start-/Landestrecken, Gelände, Hindernisse, Luftraum, Sonderbeladungsdiagramme und Reserveanforderungen. Steuerkurse sind wahr; im Phasenmodell der erste Teilabschnitt, keine fortlaufende Steueranweisung.")
                        wrapMode: Text.Wrap
                    }

                }
                ColumnLayout {
                    visible: page.section === 2
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Start- und Landestrecken") }
                    InfoPanel { visible:page.staleWindNotice.length>0; message:page.staleWindNotice }
                    InfoPanel { visible:page.baseCruiseFallback; message:qsTr("Basis-Reiseflug-Schätzung aktiv. Landemasse nur bei vollständigem Kraftstoffbedarf.") }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Getrennte Pisten- und Wetterdaten für Start, Ziel und Ausweichplatz. Tabellenwerte nur innerhalb dokumentierter Grenzen; keine automatische Start- oder Landefreigabe.")
                        wrapMode: Text.Wrap
                    }
                    ComboBox {
                        visible:page.activeProfile.name==="D-TEST"
                        Layout.fillWidth: true
                        model: page.activeProfile.name==="D-TEST" ? Runway.names : [Runway.names[0]]
                        currentIndex: Runway.types.indexOf(page.runwayModel)
                        onActivated: function(index) { page.runwayModel = Runway.types[index]; page.invalidateRunway(true) }
                    }
                    TabBar {
                        Layout.fillWidth: true
                        currentIndex: page.runwayStage
                        onCurrentIndexChanged: if(currentIndex>=0 && currentIndex<3 && page.runwayStage!==currentIndex)page.runwayStage=currentIndex
                        TabButton { text: qsTr("Start"); onClicked:page.runwayStage=0 }
                        TabButton { text: qsTr("Ziel"); onClicked:page.runwayStage=1 }
                        TabButton { text: qsTr("Ausweich"); onClicked:page.runwayStage=2 }
                    }
                    SectionTitle { text:qsTr("Leistungsdaten aus dem Profil") }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.tableReference.available?qsTr("%1 Handbuch-Tabellenpunkte vorhanden").arg(page.tableReference.rows.length):page.tableReference.reasons.join("\n") }
                    InfoPanel {
                        visible:!!page.displayedRunwayReference
                        message:{
                            const r=page.displayedRunwayReference
                            if(!r)return ""
                            const title=page.tableReference.match?qsTr("Passende Tabellenreferenz – Bedingungen bestätigen"):
                                page.tableReference.baseline?qsTr("Nur Grundreferenz – nicht korrigiert"):qsTr("Beispiel aus dem Handbuch – nicht für diesen Flug")
                            return title+"\n"+qsTr("Rollstrecke %1 m · über 15 m %2 m").arg(page.fmt(r.roll,0)).arg(page.fmt(r.total,0))+
                                "\n"+page.runwayReferenceConditions(r)+"\n"+r.source
                        }
                    }
                    InfoPanel {
                        visible:page.tableReference.available&&!page.tableReference.match
                        message:qsTr("Für die automatische Übernahme fehlt:")+"\n"+page.tableReference.reasons.join("\n")+
                            (page.currentRunway.surface===2&&Number.isFinite(Planning.grassRollReference(page.tableReference.baseline,page.activeProfile.grassRollMinPct))?qsTr("\nGras: dokumentierte Rollreferenz %1 m; keine Hindernisstreckenkorrektur.").arg(page.fmt(Planning.grassRollReference(page.tableReference.baseline,page.activeProfile.grassRollMinPct),0)):"")
                    }
                    Button { Layout.fillWidth:true; visible:page.tableReference.available; text:page.runwayTableExpanded?qsTr("Handbuchtabelle ausblenden"):qsTr("Handbuchtabelle ansehen"); onClicked:page.runwayTableExpanded=!page.runwayTableExpanded }
                    Repeater {
                        model:page.runwayTableExpanded?page.tableReference.rows:[]
                        delegate:Label {
                            required property var modelData
                            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
                            text:page.runwayReferenceConditions(modelData)+"\n"+qsTr("Roll %1 m · über 15 m %2 m").arg(modelData.roll).arg(modelData.total)+" · "+modelData.source
                        }
                    }
                    Rectangle {
                        Layout.fillWidth:true; implicitHeight:airportSummary.implicitHeight+24
                        radius:12; color:page.softColor
                        ColumnLayout {
                            id:airportSummary
                            anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;anchors.margins:12
                            Label { Layout.fillWidth:true; font.bold:true; wrapMode:Text.Wrap; text:page.routeAirfield?page.routeAirfield.shortName+(page.currentRunway.runwayId?" · RWY "+page.currentRunway.runwayId:""):qsTr("Kein Flugplatz ausgewählt") }
                            Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.routeAirfield; text:qsTr("Platzhöhe: %1 m MSL").arg(page.fmt(Runway.number(page.currentRunway.elevation),0)) }
                        }
                    }
                    RowLayout {
                        visible:page.runwayStage===2
                        Layout.fillWidth:true
                        Button { Layout.fillWidth:true; text:qsTr("Ausweichplatz suchen"); onClicked:alternateSearch.open() }
                        Button { visible:!!page.alternateWaypoint; text:qsTr("Entfernen"); onClicked:page.selectAlternate(null) }
                    }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!page.routeAirfield&&page.runwayStage!==2; text:qsTr("Erster bzw. letzter Routenpunkt muss ein Flugplatz sein.") }
                    ComboBox {
                        id:declaredRunwayChoice
                        Layout.fillWidth:true; visible:page.publishedRunways.length>0
                        model:[qsTr("Pistenrichtung auswählen")].concat(page.publishedRunways.map(r=>page.runwayChoiceLabel(r)))
                        currentIndex:Math.max(0,page.publishedRunways.findIndex(r=>r.id===page.currentRunway.runwayId)+1)
                        onActivated:index=>page.chooseDeclaredRunway(index-1)
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.selectedMapRunway
                        text:{
                            const r=page.selectedMapRunway
                            if(!r)return ""
                            return qsTr("Kartendaten: %1 × %2 m · %3").arg(page.fmt(r.length,0)).arg(page.fmt(r.width,0)).arg(r.surface||qsTr("Belag unbekannt"))
                                +(Number.isFinite(r.heading)?qsTr(" · %1° wahr").arg(page.fmt(r.heading,0)):qsTr(" · Wahre Richtung ergänzen"))
                        }
                    }
                    InfoPanel {
                        visible:!!page.selectedMapRunway&&page.selectedMapRunway.restricted===true
                        message:qsTr("Piste laut Karte gesperrt oder eingeschränkt. Aktuelle Angaben prüfen; kein Streckenvergleich.")
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.routeAirfield
                        text:{
                            const r=page.selectedMapRunway
                            if(!r)return page.publishedRunways.length?qsTr("Pistenrichtung auswählen."):qsTr("Keine Pistendaten in der lokalen Karte.")
                            const fields=page.runwayStage===0?["tora","toda"]:["lda"]
                            const missing=fields.filter(k=>!Runway.positive(Runway.number(page.currentRunway[k]))).map(k=>k.toUpperCase())
                            return missing.length?qsTr("Nicht in Kartendaten: %1. Aus AIP ergänzen. Pistenlänge ist keine veröffentlichte Strecke.").arg(missing.join(", ")):qsTr("Strecken vorhanden: Quelle und aktuelle AIP/NOTAM prüfen.")
                        }
                    }
                    Button {
                        Layout.fillWidth:true
                        text:qsTr("AIP Deutschland öffnen")
                        onClicked:Qt.openUrlExternally("https://aip.dfs.de/basicAIP/")
                    }
                    Button {
                        Layout.fillWidth:true; text:WeatherDataProvider.downloading?qsTr("Wetter wird geladen…"):qsTr("Flugplatzwetter aktualisieren")
                        enabled:!!page.routeAirfield&&!WeatherDataProvider.downloading
                        onClicked:{const wp=page.airfieldForStage(page.runwayStage);if(wp)WeatherDataProvider.requestPlanningWeather(wp);page.applyRunwayData()}
                    }
                    InfoPanel {
                        visible:!!page.routeAirfield
                        message:page.runwayWeather?qsTr("%1 · %2 km · %3 UTC · QNH %4 hPa%5").arg(page.runwayWeather.station)
                            .arg(page.fmt(page.runwayWeather.distance/1000,1)).arg(page.runwayWeather.time.slice(0,16).replace("T"," "))
                            .arg(page.fmt(page.runwayWeather.qnh,0)).arg(page.runwayWeather.exact?"":qsTr(" · Fremdplatz: lokale Temperatur und Pistenwind prüfen.")):qsTr("Keine gültige METAR-Station im Umkreis von 150 km verfügbar.")
                    }
                    Label {
                        visible:!!page.runwayWeather; Layout.fillWidth:true; wrapMode:Text.Wrap
                        text:page.runwayWeather?qsTr("Stationswetter: %1 °C · Wind %2° / %3 kt (Böen %4 kt)").arg(page.fmt(page.runwayWeather.temp,0)).arg(page.fmt(page.runwayWeather.windFrom,0)).arg(page.fmt(page.runwayWeather.wind,0)).arg(page.fmt(page.runwayWeather.gust,0)):""
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true
                        visible:!!page.selectedRunwayWind
                        text:page.selectedRunwayWind?page.windSummary(page.selectedRunwayWind):""
                    }
                    Label {
                        Layout.fillWidth:true; wrapMode:Text.Wrap
                        visible:!!page.stationRunwayWind&&!page.selectedRunwayWind
                        text:page.stationRunwayWind?qsTr("Fremdstation, nur Orientierung: %1. Lokalen Wind eingeben.").arg(page.windSummary(page.stationRunwayWind)):""
                    }
                    TextField {
                        visible:!!page.routeAirfield&&page.publishedRunways.length===0
                        Layout.fillWidth:true; placeholderText:qsTr("Pistenbezeichnung (manuell)")
                        text:page.currentRunway.runwayId
                        onTextEdited:page.editRunway("runwayId",text)
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Masse aus Flugplanung: %1 kg").arg(page.fmt(page.runwayMass(page.runwayStage),1)) +
                              (page.runwayStage===2 ? qsTr(" (Ziel-Landemasse als obere Schätzung)") : "")
                        wrapMode: Text.Wrap
                    }
                    NumericInput {
                        caption: qsTr("Manuelle Masse (kg), falls unbekannt oder höher")
                        currentValue: page.currentRunway.manualMass
                        onEdited: newValue => page.editRunway("manualMass",newValue)
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        visible: Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
                        text: qsTr("Handbuchwerte manuell eingeben")
                        checked: page.currentRunway.manual || !Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
                        onToggled: page.editRunway("manual",checked)
                    }
                    Button { visible:!!page.routeAirfield; Layout.fillWidth:true; text:page.runwayDetailsExpanded?qsTr("Wetter- und Pistendetails ausblenden"):qsTr("Wetter- und Pistendetails bearbeiten"); onClicked:page.runwayDetailsExpanded=!page.runwayDetailsExpanded }
                    ColumnLayout {
                        Layout.fillWidth:true
                        visible:!page.routeAirfield||page.runwayDetailsExpanded
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Druckhöhe in Metern (nicht Dichtehöhe). Wetterdaten für diese Piste manuell prüfen.")
                            wrapMode: Text.Wrap
                        }
                        NumericInput {
                            caption: qsTr("Platzhöhe über MSL (m)")
                            currentValue: page.currentRunway.elevation
                            onEdited: newValue => page.editRunway("elevation",newValue)
                        }
                        NumericInput {
                            caption: qsTr("QNH (hPa)")
                            currentValue: page.currentRunway.qnh
                            onEdited: newValue => page.editRunway("qnh",newValue)
                        }
                        Button {
                            Layout.fillWidth: true
                            text: qsTr("Druckhöhe aus Platzhöhe und QNH berechnen")
                            onClicked: {
                                const e=Runway.number(page.currentRunway.elevation)
                                const q=Runway.number(page.currentRunway.qnh)
                                const pa=Runway.pressureAltitude(e,q)
                                if(Number.isFinite(pa)) page.editRunway("height",String(Math.ceil(pa)))
                                else page.notice=qsTr("Platzhöhe oder QNH ungültig bzw. nicht unterstützt.")
                            }
                        }
                        Repeater {
                            model: page.runwayConditions
                            delegate: NumericInput {
                                required property var modelData
                                caption: modelData.label
                                currentValue: page.currentRunway[modelData.key]
                                onEdited: newValue => page.editRunway(modelData.key,newValue)
                            }
                        }
                        ComboBox {
                            Layout.fillWidth: true
                            model: [qsTr("Pistenbelag wählen"),qsTr("Trockener Hartbelag"),qsTr("Trockene feste kurze Grasbahn"),qsTr("Anderer / nasser / weicher Belag")]
                            currentIndex: Number(page.currentRunway.surface)
                            onActivated: function(index) { page.editRunway("surface",index) }
                        }
                        NumericInput {
                            visible: Number(page.currentRunway.surface)===2 && page.runwayModel==="test"
                            caption: qsTr("D-TEST: Gras-Rollstreckenzuschlag (mind. 20 %)")
                            currentValue: page.currentRunway.grassPct
                            onEdited: newValue => page.editRunway("grassPct",newValue)
                        }
                    }
                    Button {
                        Layout.fillWidth:true
                        visible:page.tableReference.available&&page.runwayModel==="manual"
                        text:page.currentRunway.profileAuto!==false?qsTr("Manuelle Handbuchkorrekturen eingeben"):qsTr("Automatische Tabellenreferenz verwenden")
                        onClicked:{
                            if(page.currentRunway.profileAuto===false){
                                page.editRunway("roll","");page.editRunway("total","");page.editRunway("source","");page.editRunway("profileAuto",true)
                            }else page.editRunway("profileAuto",false)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth:true
                        visible:(page.currentRunway.manual||!Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage]))&&
                            (!page.tableReference.available||page.currentRunway.profileAuto===false||page.currentRunway.roll!==""||page.currentRunway.total!==""||page.currentRunway.source!=="")
                        Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Vollständig für die aktuellen Bedingungen korrigierte Handbuchwerte ohne zusätzlichen Sicherheitszuschlag eingeben.") }
                        NumericInput { caption:qsTr("Korrigierte Rollstrecke (m)"); currentValue:page.currentRunway.roll; onEdited:v=>page.editRunway("roll",v) }
                        NumericInput { caption:qsTr("Korrigierte Gesamtstrecke über 15 m (m)"); currentValue:page.currentRunway.total; onEdited:v=>page.editRunway("total",v) }
                        TextField { Layout.fillWidth:true; placeholderText:qsTr("Handbuch, Seite und Korrekturen"); text:page.currentRunway.source; onTextEdited:page.editRunway("source",text) }
                    }
                    InfoPanel { visible:page.runwayNotice.length>0; message:page.runwayNotice }
                    NumericInput {
                        caption: qsTr("Zusätzlicher Sicherheitszuschlag (%)")
                        currentValue: page.currentRunway.safety
                        onEdited: newValue => page.editRunway("safety",newValue)
                    }
                    NumericInput {
                        visible: page.runwayStage===0
                        caption: qsTr("Veröffentlichte TORA (m)")
                        currentValue: page.currentRunway.tora
                        onEdited: newValue => page.editRunway("tora",newValue)
                    }
                    NumericInput {
                        visible: page.runwayStage===0
                        caption: qsTr("Veröffentlichte TODA (m)")
                        currentValue: page.currentRunway.toda
                        onEdited: newValue => page.editRunway("toda",newValue)
                    }
                    NumericInput {
                        visible: page.runwayStage>0
                        caption: qsTr("Veröffentlichte LDA (m)")
                        currentValue: page.currentRunway.lda
                        onEdited: newValue => page.editRunway("lda",newValue)
                    }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; visible:!!page.currentRunway.aipSource
                        text:qsTr("Lokale AIP-Quelle: %1 · gültig bis %2").arg(page.currentRunway.aipSource).arg(page.currentRunway.aipUntil) }
                    Button { Layout.fillWidth:true; visible:!!page.currentRunway.airfieldKey&&!!page.currentRunway.runwayId
                        text:qsTr("Geprüfte AIP-Strecken lokal speichern")
                        onClicked:{aipSourceField.text=page.currentRunway.aipSource;const existing=page.aipRows.find(x=>x.airfieldKey===page.currentRunway.airfieldKey&&x.runwayId===page.currentRunway.runwayId);aipFromField.text=existing?existing.from:page.aipDay;aipUntilField.text=page.currentRunway.aipUntil;aipDialog.open()} }
                    InfoPanel {
                        visible: !page.runwayMassReviewed
                        message: qsTr("Masse in der Beladung bestätigen oder geprüfte manuelle Masse eingeben.")
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Bedingungen und Handbuchwerte geprüft")
                        enabled: page.runwayMassReviewed && page.runwayMissing.length===0
                        checked: page.currentRunway.confirmed
                        onToggled: page.editRunway("confirmed",checked&&page.runwayMissing.length===0)
                    }
                    InfoPanel {
                        visible:page.runwayMissing.length>0
                        message:page.tableReference.available&&page.currentRunway.profileAuto!==false&&!page.tableReference.match?
                            qsTr("Tabellenbedingungen oben prüfen.")+"\n"+page.runwayMissing.filter(m=>!m.includes("Handbuch")).join("\n"):
                            page.runwayMissing.join("\n")
                    }
                    SectionTitle { text: qsTr("Streckenvergleich (Entwurf)") }
                    Label {
                        Layout.fillWidth: true
                        text: page.runwayText(page.currentPerformance)
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Pisteneingaben zurücksetzen")
                        onClicked: page.askReset("runway")
                    }
                }
                ColumnLayout {
                    visible: page.section === 3
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text:qsTr("Reiseflughöhe") }
                    NumericInput { caption:qsTr("Gemeinsame Höhe (ft MSL)"); currentValue:page.preferredMslHeight; onEdited:v=>page.setPreferredHeight(v) }
                    FuelResult { caption:qsTr("Reise-TAS (Profil)"); value:page.fmt(Planning.number(page.activeProfile.tas),0)+" kt" }
                    FuelResult { caption:qsTr("Reiseverbrauch (Profil)"); value:page.fmt(Planning.number(page.activeProfile.cruise),1)+" l/h" }
                    FuelResult { caption:qsTr("Streckenwind"); value:page.sharedForecastPlan&&page.sharedForecastPlan.ok?qsTr("Übernommen"):page.sharedManual?qsTr("Manuell"):qsTr("Prüfen") }
                    CheckBox { Layout.fillWidth:true; visible:!!page.planningCurve; text:qsTr("Höhenplanung als Schätzung nutzen"); checked:page.usePlanningCurve; onToggled:page.selectPlanningCurve(checked) }
                    PhaseInputs {}
                    Button { Layout.fillWidth:true; text:page.advancedPerformance?qsTr("Erweiterte Einstellungen ausblenden"):qsTr("Erweiterte Einstellungen"); onClicked:page.advancedPerformance=!page.advancedPerformance }
                    Label { visible:page.advancedPerformance; Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Druckhöhe aus QNH; Abschnittshöhen gelten ab Wegpunkt. ")+page.altitudeWeatherSource }
                    Repeater {
                        model:page.advancedPerformance&&page.routeData.length>1?page.routeData:[]
                        delegate:NumericInput {
                            required property int index
                            required property var modelData
                            caption:modelData.name+" (ft MSL)"
                            currentValue:ForecastWindProvider.planningLegAltitudes[index]===undefined?page.preferredMslHeight:ForecastWindProvider.planningLegAltitudes[index]
                            onEdited:v=>{
                                let next=Object.assign({},ForecastWindProvider.planningLegAltitudes)
                                if(String(v).trim()==="")delete next[index]
                                else {let n=Planning.number(v);next[index]=Number.isFinite(n)&&n>0?n:NaN}
                                ForecastWindProvider.planningLegAltitudes=next
                            }
                        }
                    }
                    Repeater {
                        model:page.routeData
                        delegate:NumericInput {
                            required property int index
                            required property var modelData
                            visible:page.advancedPerformance&&page.altitudeEnabled&&ForecastWindProvider.planningLegAltitudes[index]!==undefined&&ForecastWindProvider.planningLegAltitudes[index]!==Planning.number(page.preferredMslHeight)
                            caption:modelData.name+" · OAT (°C)"
                            currentValue:page.sectionTemperatures[index]===undefined?"":page.sectionTemperatures[index]
                            onEdited:v=>{let next=Object.assign({},page.sectionTemperatures);next[index]=v;page.sectionTemperatures=next}
                        }
                    }
                    Button { visible:page.advancedPerformance&&page.routeData.length>1; Layout.fillWidth:true; text:qsTr("Gleiche Höhe für alle Abschnitte"); onClicked:{ForecastWindProvider.planningLegAltitudes=({});page.sectionTemperatures=({})} }
                    Button { Layout.fillWidth:true; text:qsTr("Flugplatz- und Wetterdaten übernehmen"); onClicked:{page.manualAltitudeValues=({});page.applyAltitudeWeather()} }
                    CheckBox { visible:page.advancedPerformance; Layout.fillWidth:true; text:qsTr("Höhenleistungsmodell verwenden"); checked:page.altitudeEnabled; onClicked:page.altitudeEnabled=checked }
                    Label { visible:page.advancedPerformance; Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.altitudeInput.source?qsTr("Leistungsdaten: %1").arg(page.altitudeInput.source):qsTr("Höhenabhängige Handbuchdaten fehlen im Luftfahrzeugprofil. Basis-Reiseflugwerte sind weiterhin verfügbar.") }
                    Label { visible:page.advancedPerformance; Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Wetter/Temperatur bei fehlenden Daten manuell ergänzen. Keine Gelände- oder Hindernisprüfung.") }
                    Repeater {
                        model:[["departure",qsTr("Start-Druckhöhe (ft)")],["depTemp",qsTr("OAT Start (°C)")],["cruiseHeight",qsTr("Reise-Druckhöhe (ft)")],["cruiseTemp",qsTr("OAT Reise (°C)")],["destination",qsTr("Ziel-Druckhöhe (ft)")],["destTemp",qsTr("OAT Ziel (°C)")]]
                        delegate:NumericInput {
                            required property var modelData
                            visible:page.advancedPerformance
                            caption:modelData[1]; decimals:0;currentValue:page.altitudeInput[modelData[0]];onEdited:v=>page.editAltitude(modelData[0],v)
                        }
                    }
                    MenuRow { text:qsTr("Leistungsdaten"); description:qsTr("Handbuchwerte und Stützpunkte"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(9) }
                    MenuRow { text:qsTr("Wind bearbeiten"); description:qsTr("Einmalig für Route und Flugphasen"); artwork:"/icons/material/ic_timeline.svg"; onClicked:Global.stackView.push("FlightRouteEditor.qml",{initialWindTab:true}) }
                    MenuRow { visible:page.advancedPerformance&&!page.sharedVertical; text:qsTr("Erweiterte manuelle Flugphasen"); description:qsTr("Alternative Höhenwind-Eingabe"); artwork:"/icons/material/ic_timeline.svg"; onClicked:page.openSection(10) }
                    Label { visible:page.sharedVertical&&page.altitudeEnabled; Layout.fillWidth:true; wrapMode:Text.Wrap; text:qsTr("Phasenmodell: repräsentativer Abschnittswind, Prognosezeiten aus Reiseflugmodell; keine exakte Flugbahnvorhersage.") }
                    SectionTitle { text: qsTr("Berechnung (Entwurf)") }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: !page.altitudeEnabled?qsTr("Basis-Reiseflugmodell aktiv. Flugzeit und Verbrauch werden ohne Höhenleistungsmodell geschätzt."):page.sharedVertical&&page.verticalResult?page.verticalText():page.altitudeText()
                    }

                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("altitude") }
                }
                ColumnLayout {
                    visible: page.section === 9
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8
                    SectionTitle { text:qsTr("Leistungsdaten aus dem Profil") }
                    FuelResult { caption:qsTr("Reisegeschwindigkeit (TAS)"); value:page.fmt(Planning.number(page.activeProfile.tas),0)+" kt" }
                    FuelResult { caption:qsTr("Reiseverbrauch"); value:page.fmt(Planning.number(page.activeProfile.cruise),1)+" l/h" }
                    FuelResult { caption:qsTr("Steigverbrauch"); value:page.fmt(Planning.number(page.activeProfile.climb),1)+" l/h" }
                    FuelResult { caption:qsTr("Sinkverbrauch"); value:page.fmt(Planning.number(page.activeProfile.descent),1)+" l/h" }
                    FuelResult { visible:!!page.activeProfile.economySource; caption:qsTr("Alternative Reise-Referenz"); value:page.fmt(Planning.number(page.activeProfile.economyTas),0)+" kt / "+page.fmt(Planning.number(page.activeProfile.economyFuel),1)+" l/h" }
                    Label { visible:!!page.activeProfile.economySource; Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.activeProfile.economySource }
                    MenuRow { text:qsTr("Phasenwerte bearbeiten"); description:qsTr("Zusatzzeiten und Verbrauch für diesen Flug"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(3) }
                    SectionTitle { text:qsTr("Handbuchreferenz") }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.altitudeInput.source||qsTr("Keine höhenabhängigen Leistungsdaten hinterlegt.") }
                    Button { Layout.fillWidth:true; text:qsTr("Flugzeugprofil bearbeiten"); onClicked:Global.stackView.push("AircraftPage.qml",{section:2}) }
                }
                ColumnLayout {
                    visible: page.section === 10
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8
                    SectionTitle { text: qsTr("Vertikale Flugphasen und Höhenwind") }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("TOC/TOD berechnen")
                        checked: page.verticalEnabled
                        onToggled: page.verticalEnabled=checked
                    }
                    ColumnLayout {
                        visible: page.verticalEnabled
                        Layout.fillWidth: true
                        ComboBox {
                            Layout.fillWidth: true
                            model: [qsTr("Manueller Höhenwind"),qsTr("Manueller Reisewind je Streckenabschnitt"),qsTr("DWD ICON – Reisewind je Abschnitt")]
                            currentIndex: ["manual","perLeg","forecast"].indexOf(page.verticalInput.mode)
                            onActivated: index=>page.chooseWindMode(["manual","perLeg","forecast"][index])
                        }
                        Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: qsTr("Windvektoren werden zwischen Start-, Reise- und Zielhöhe interpoliert. Horizontale TAS für Steigen/Sinken aus bestätigten Daten eingeben; keine automatische Geländefreigabe.")
                        }
                        ColumnLayout {
                            visible: page.verticalInput.mode==="forecast"
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: qsTr("DWD ICON / Open-Meteo (CC BY 4.0, interpolierte Daten). Nur für nichtkommerzielle Nutzung. Pro Abschnitt wird der auf 0,01° gerundete Routenmittelpunkt gesendet, keine Live-Position oder Flugzeugdaten. Start-/Zielwind bleiben manuell. Ein UTC-Prognosezeitpunkt für die gesamte Route.")
                            }
                            CheckBox {
                                Layout.fillWidth: true
                                text: qsTr("Optionale Koordinatenübertragung an Open-Meteo erlauben")
                                checked: page.onlineConsent
                                onToggled: page.onlineConsent=checked
                            }
                            Label {
                                Layout.fillWidth: true
                                wrapMode: Text.Wrap
                                text: qsTr("Prognosestunden ab nächster voller UTC-Stunde (0–48)")
                            }
                            SpinBox {
                                from: 0; to: 48
                                value: page.forecastHour
                                onValueModified: {page.forecastHour=value;page.cancelWind("")}
                            }
                            Button {
                                Layout.fillWidth: true
                                enabled: page.onlineConsent && page.windRequest===null && page.altitudeEnabled
                                text: qsTr("Höhenwind laden")
                                onClicked: page.loadWind()
                            }
                            Button {
                                Layout.fillWidth: true
                                visible: page.windRequest!==null
                                text: qsTr("Abruf abbrechen")
                                onClicked: page.cancelWind(qsTr("Abruf abgebrochen."))
                            }
                            Label {
                                Layout.fillWidth: true
                                text: page.forecastStatus
                                wrapMode: Text.Wrap
                            }
                            Repeater {
                                model: page.usableForecast?page.usableForecast.winds:[]
                                delegate: Label {
                                    required property int index
                                    required property var modelData
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: {
                                        let w=Vertical.wind(modelData)
                                        return page.routeData[index].name+": "+page.fmt(w.from,0)+"° / "+page.fmt(w.speed,1)+" kt"
                                    }
                                }
                            }
                            Button {
                                text: qsTr("Nutzungsbedingungen")
                                onClicked: Global.openExternally("https://open-meteo.com/en/terms")
                            }
                            Button {
                                text: qsTr("Datenlizenz CC BY 4.0")
                                onClicked: Global.openExternally("https://creativecommons.org/licenses/by/4.0/")
                            }
                        }
                        Repeater {
                            model: page.verticalInput.mode==="perLeg"?page.routeData:[]
                            delegate: ColumnLayout {
                                required property int index
                                required property var modelData
                                Layout.fillWidth: true
                                Label { Layout.fillWidth: true; text: modelData.name; wrapMode: Text.Wrap }
                                NumericInput {
                                    caption: qsTr("Reisewind aus (° wahr)")
                                    currentValue: page.verticalInput.legWinds.length>index?page.verticalInput.legWinds[index].from:""
                                    onEdited: newValue=>page.editLegWind(index,"from",newValue)
                                }
                                NumericInput {
                                    caption: qsTr("Reisewind (kt)")
                                    currentValue: page.verticalInput.legWinds.length>index?page.verticalInput.legWinds[index].speed:""
                                    onEdited: newValue=>page.editLegWind(index,"speed",newValue)
                                }
                            }
                        }
                        Repeater {
                            model: [
                                ["climbTas",qsTr("Horizontale Steig-TAS (kt)")],["descentTas",qsTr("Horizontale Sink-TAS (kt)")],
                                ["depFrom",qsTr("Startwind aus (° wahr)")],["depSpeed",qsTr("Startwind (kt)")],
                                ["cruiseFrom",qsTr("Reisewind aus (° wahr)")],["cruiseSpeed",qsTr("Reisewind (kt)")],
                                ["destFrom",qsTr("Zielwind aus (° wahr)")],["destSpeed",qsTr("Zielwind (kt)")]
                            ]
                            delegate: NumericInput {
                                required property var modelData
                                visible: page.verticalInput.mode==="manual" || (modelData[0]!=="cruiseFrom"&&modelData[0]!=="cruiseSpeed")
                                caption: modelData[1]
                                currentValue: page.verticalInput[modelData[0]]
                                onEdited: newValue=>page.changeVertical(modelData[0],newValue)
                            }
                        }
                        TextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("Windquelle und Prognosezeit UTC")
                            text: page.verticalInput.source
                            onTextEdited: page.changeVertical("source",text)
                        }
                        CheckBox {
                            Layout.fillWidth: true
                            text: qsTr("Höhenwinde, Zeiten und horizontale TAS geprüft")
                            enabled: page.verticalInput.mode!=="forecast" || !!page.usableForecast
                            checked: page.verticalInput.confirmed
                            onToggled: page.changeVertical("confirmed",checked)
                        }
                        Label { Layout.fillWidth: true; text: page.verticalText(); wrapMode: Text.Wrap }
                        Button {
                            Layout.fillWidth: true
                            enabled: !!page.verticalResult && page.verticalResult.ready && page.verticalResult.markers.length>0
                            text: qsTr("TOC / TOD auf Karte anzeigen")
                            onClicked: page.publishMarkers()
                        }
                    }

                }

                Item { Layout.preferredHeight: 12 }
            }
        }
        Pane {
            Layout.fillWidth:true
            visible:!Qt.inputMethod.visible
            leftPadding:12; rightPadding:12; topPadding:4; bottomPadding:4
            ColumnLayout {
                anchors.fill:parent
                Button {
                    Layout.fillWidth:true
                    Layout.minimumHeight:48
                    highlighted:page.section===0||page.section===1
                    Material.accent:"#246466"
                    icon.source:page.section===0?"/icons/material/ic_book.svg":page.section===1?"/icons/material/ic_file_download.svg":"/icons/material/ic_arrow_back.svg"
                    text:page.section===0?qsTr("Ergebnisse anzeigen"):page.section===1?qsTr("Planungsentwurf als PDF speichern"):qsTr("Zurück")
                    onClicked:{
                        if(page.section===0)page.openSection(1)
                        else if(page.section===1)page.savePlanPdf()
                        else page.back()
                    }
                }
                Label { Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter; wrapMode:Text.Wrap; font.pixelSize:12; opacity:0.8; text:qsTr("Planungsentwurf – keine flugbetriebliche Freigabe.") }
            }
        }
    }
}


