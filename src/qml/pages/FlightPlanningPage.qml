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

Page {
    id: page
    title: sectionTitles[section]
    objectName: "nbgFlightPlanning"
    property int initialTab: 0
    property int section: 0
    property var sectionTrail: []
    readonly property var sectionTitles: [qsTr("Flugplanung"), qsTr("Planungsergebnis"),
        qsTr("Start- und Landestrecken"), qsTr("Höhenprofil und Flugleistung"),
        qsTr("Route und Wind"), qsTr("Beladung und Kraftstoff"),
        qsTr("Masse und Schwerpunkt"), qsTr("Kraftstoffberechnung"), qsTr("Navigationslog"),
        qsTr("Leistungsdaten"), qsTr("Flugphasen und Höhenwind")]
    readonly property color tileColor: Material.theme === Material.Dark ? "#273a3b" : "#ffffff"
    readonly property color softColor: Material.theme === Material.Dark ? "#34494a" : "#eaf3f2"
    readonly property color edgeColor: Material.theme === Material.Dark ? "#496061" : "#dce6e5"
    readonly property color actionColor: Material.theme === Material.Dark ? "#b3dfdb" : "#236064"
    function openSection(index) {
        if(section===index)return
        sectionTrail=sectionTrail.concat([section])
        section=index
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
    property bool loadConfirmed: false
    readonly property bool loadValuesComplete: Planning.planLoadKeys.filter(k=>k!=="burnOrder").every(k=>Planning.nonnegative(Planning.number(planData[k]))) &&
        Planning.positive(Planning.number(planData.reserveMin))
    property bool restoring: false
    property bool reusedInputs: false
    property var remembered: Planning.blankRemembered()
    property string loadedAircraftKey: ""
    readonly property string aircraftKey: JSON.stringify(activeProfile)
    readonly property real routeDistance: routeData.reduce((total,leg)=>total+leg.distance,0)
    readonly property string routeLabel: {
        const points=Navigator.flightRoute.waypoints
        return points.length>=2?points[0].shortName+" – "+points[points.length-1].shortName:qsTr("Noch keine Route")
    }
    property var planData: Planning.blankPlan()
    property bool initialized: false
    property string notice: ""
    readonly property var activeProfile: Planning.fromAircraft(Navigator.aircraft)
    readonly property var routeData: {
        const legs = Navigator.flightRoute.legs
        let result = []
        for (let k=0; k<legs.length; k++) {
            const l = legs[k]
            result.push({name: l.startPoint.shortName + " → " + l.endPoint.shortName,
                         distance: l.distance.toNM(), track: l.TC.toDEG(), a: l.startPoint.coordinate, b: l.endPoint.coordinate})
        }
        return result
    }
    property bool altitudeEnabled: false
    property var altitudeInput: Altitude.blank(activeProfile.name)
    readonly property var altitudeResult: Altitude.calculate(altitudeInput, activeProfile.name)
    readonly property var effectivePlan: Altitude.effective(activeProfile, planData, altitudeResult, altitudeEnabled)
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
    readonly property var verticalResult: altitudeEnabled && verticalEnabled
        ? Vertical.calculate(routeData,altitudeResult,verticalInput,usableForecast) : null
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
        if(!r||!r.ready||(verticalInput.mode==="forecast"&&!IconWind.usable(forecast,routeData.length,Vertical.number(altitudeInput.cruiseHeight),Date.now())))return
        let items=[]
        for(let m of r.markers){
            let c=positionAt(routeData[m.index],m.fraction)
            if(!c.isValid)return
            items.push({name:m.name,latitude:c.latitude,longitude:c.longitude})
        }
        Global.planningMarkers=items
        Global.planningMarkerExpiry=verticalInput.mode==="forecast"&&forecast?forecast.expires:0
        notice=qsTr("TOC/TOD als Planungsmarkierungen auf der Navigationskarte angezeigt. Zur Karte zurückkehren.")
    }
    function clearMarkers(){Global.planningMarkers=[];Global.planningMarkerExpiry=0}
    onVerticalEnabledChanged: if(initialized) {clearMarkers();if(!verticalEnabled){onlineConsent=false;cancelWind("")}}
    onAltitudeEnabledChanged: if(initialized) {clearMarkers();if(!altitudeEnabled){onlineConsent=false;cancelWind("")}}
    onOnlineConsentChanged: if(initialized&&!onlineConsent)cancelWind("")
    onVerticalInputChanged: if(initialized) clearMarkers()
    onAltitudeInputChanged: if(initialized) clearMarkers()
    readonly property var calculation: {
        let c=Planning.calculate(effectivePlan.profile, effectivePlan.plan, routeData, verticalResult)
        if(!loadConfirmed)c.issues=c.issues.concat([qsTr("Beladung, Kraftstoff und Reserven für diesen Flug noch nicht bestätigt.")])
        if(altitudeEnabled && !altitudeResult.ready)
            c.issues=c.issues.concat(altitudeResult.issues.map(x=>"Höhenleistung: "+x))
        return c
    }
    function editAltitude(key,value) {
        let a=Planning.copy(altitudeInput)
        a[key]=value
        if(key!=="confirmed")a.confirmed=false
        if(key==="cruiseHeight"&&initialized){cancelWind("");changeVertical("confirmed",false)}
        altitudeInput=a
        if(key==="cruiseHeight")persistPreferences()
    }
    function invalidateAltitude() {
        if(altitudeInput.confirmed)editAltitude("confirmed",false)
    }
    onRouteDataChanged: if(initialized && !restoring) {
        loadConfirmed=false
        resetRouteConditions()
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
    readonly property var routeAirfield: {
        const points=Navigator.flightRoute.waypoints
        if(runwayStage===2 || points.length<2) return null
        const wp=points[runwayStage===0?0:points.length-1]
        return wp.type==="AD" ? wp : null
    }
    function runwayMetar() {
        // Use the exact route airport only, never the navigation-wide QNH or cruise wind.
        try {
            const wp=routeAirfield
            if(!wp || !/^[A-Z]{4}$/.test(wp.ICAOCode)) return null
            const reports=WeatherDataProvider.METARs
            const report=reports[wp.ICAOCode]
            if(!report || !report.isValid || report.ICAOCode!==wp.ICAOCode) return null
            const now=Date.now(), observed=new Date(report.observationTime).getTime(),
                expires=new Date(report.expiration).getTime()
            if(!Number.isFinite(observed)||!Number.isFinite(expires)||observed>now||expires<=now) return null
            const q=report.QNH.toHPa()
            if(!Number.isFinite(q)||q<800||q>1100)return null
            return {qnh:q,raw:report.rawText,time:new Date(observed).toISOString()}
        } catch(e) { return null }
    }
    function runwayMass(index) {
        const m=calculation.mass
        if(!m) return NaN
        // At alternate use destination mass as upper planning estimate, not the
        // lower mass after assuming all contingency/alternate fuel was burned.
        const point=index===0?m.takeoff:m.landing
        return point?point.mass:NaN
    }
    readonly property var runwayResults: runwayStages.map((stage,index)=>Runway.calculate(
        runwayModel,stage,runwayInputs[index],runwayMass(index),
        Runway.number(index===0?activeProfile.maxTakeoff:activeProfile.maxLanding),activeProfile.name))
    readonly property var currentPerformance: runwayResults[runwayStage]
    readonly property bool runwayMassReviewed: {
        const manual=Runway.number(currentRunway.manualMass)
        const computed=runwayMass(runwayStage)
        return loadConfirmed || (Number.isFinite(manual) && manual>0 && (!Number.isFinite(computed)||manual>=computed))
    }
    function editRunway(key,value) {
        const a=Planning.copy(runwayInputs)
        a[runwayStage][key]=value
        if(key==="qnh"||key==="elevation")a[runwayStage].height=""
        if(key!=="confirmed")a[runwayStage].confirmed=false
        runwayInputs=a
        if(key==="safety")persistPreferences()
    }
    function invalidateRunway() {
        const a=Planning.copy(runwayInputs)
        for(let x of a)x.confirmed=false
        runwayInputs=a
    }
    onCalculationChanged: if(initialized && !restoring) invalidateRunway()
    onActiveProfileChanged: if(initialized && !restoring) {
        // The old record was stored on each explicit edit. Never copy its fuel
        // or approval into a different aircraft while bindings are changing.
        applyRemembered()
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
        // Legacy fields are retired only after the new local record is written.
        if(!saved.rememberedJson.length)persistPreferences()
    }
    Component.onDestruction: abortWind()
    function persistPreferences() {
        if(!initialized || restoring || loadedAircraftKey!==JSON.stringify(activeProfile))return
        remembered=Planning.rememberPlan(remembered,loadedAircraftKey,planData,altitudeInput.cruiseHeight,
            runwayInputs.map(p=>p.safety))
        saved.rememberedJson=JSON.stringify(remembered)
        saved.planJson=""
        saved.planAircraftSignature=""
        saved.sync()
    }
    function applyRemembered() {
        restoring=true
        const key=JSON.stringify(activeProfile)
        const restored=Planning.restorePlan(remembered,key)
        loadedAircraftKey=key
        planData=restored.plan
        loadConfirmed=false
        reusedInputs=Planning.planLoadKeys.some(k=>k!=="burnOrder" && restored.plan[k]!=="") ||
            restored.cruiseHeight!=="" || restored.safety.some(v=>v!=="")
        cancelWind("")
        onlineConsent=false
        altitudeEnabled=false
        verticalEnabled=true
        altitudeInput=Altitude.blank(activeProfile.name)
        let altitude=Planning.copy(altitudeInput)
        altitude.cruiseHeight=restored.cruiseHeight
        altitude.confirmed=false
        altitudeInput=altitude
        verticalInput=Vertical.blank()
        resetLegWinds()
        runwayModel=Runway.defaultModel(activeProfile.name)
        runwayStage=0
        runwayInputs=restored.safety.map(v=>Object.assign(Runway.blank(),{safety:v}))
        clearMarkers()
        restoring=false
    }
    function resetRouteConditions() {
        restoring=true
        const height=altitudeInput.cruiseHeight
        const safety=runwayInputs.map(p=>p.safety)
        planData=Planning.resetPlanningSection(planData,"route")
        cancelWind("")
        onlineConsent=false
        altitudeEnabled=false
        altitudeInput=Object.assign(Altitude.blank(activeProfile.name),{cruiseHeight:height,confirmed:false})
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
            applyRemembered()
            reusedInputs=false
            persistPreferences()
            notice=qsTr("Flugplanungsdaten zurückgesetzt. Luftfahrzeugprofile und Route bleiben erhalten.")
        } else if(kind==="load") {
            planData=Planning.resetPlanningSection(planData,"load")
            loadConfirmed=false
            reusedInputs=false
            persistPreferences()
            notice=qsTr("Beladung, Kraftstoff und Reserven zurückgesetzt.")
        } else if(kind==="route") {
            // Clear route inputs and all route-dependent wind/piste observations.
            resetRouteConditions()
            loadConfirmed=false
            persistPreferences()
            notice=qsTr("Routeingaben zurückgesetzt. Die gespeicherte Route bleibt erhalten.")
        } else if(kind==="altitude") {
            cancelWind("")
            onlineConsent=false
            altitudeEnabled=false
            altitudeInput=Object.assign(Altitude.blank(activeProfile.name),{cruiseHeight:"",confirmed:false})
            verticalInput=Vertical.blank()
            resetLegWinds()
            persistPreferences()
            notice=qsTr("Höhenleistung und Höhenwind zurückgesetzt.")
        } else if(kind==="runway") {
            let a=Planning.copy(runwayInputs)
            a[runwayStage]=Runway.blank()
            runwayInputs=a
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
        if(Planning.planLoadKeys.includes(key))loadConfirmed=false
        let next=Planning.copy(planData)
        next[key]=value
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
        t += (loadConfirmed ? qsTr("Beladung, Kraftstoff und Reserven für diesen Flug bestätigt.") : qsTr("Beladung, Kraftstoff und Reserven nicht bestätigt.")) + "\n"
        t += "EINGABEN\n"
        for (let d of planFields) t += d.label + ": " + (effectivePlan.plan[d.key] === "" ? "—" : effectivePlan.plan[d.key]) + "\n"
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
        t += "\nSTRECKE (wahre Kurse; "+(verticalResult?"Phasenmodell, TH am Teilstreckenbeginn":"Reiseflugmodell")+")\n"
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
            t += ["Start","Ziel","Ausweichplatz"][k]+": "+runwayInputs[k].airport+"\n"
            for(let key of ["manualMass","elevation","qnh","height","temp","runway","windFrom","wind","gust","surface","slope","grassPct","safety","tora","toda","lda","manual","roll","total","source","confirmed"])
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
        {key:"extraPct",label:qsTr("Verbrauchszuschlag auf Flugbedarf (%)")},
        {key:"alternateMin",label:qsTr("Ausweichflug (min bei Reiseflugverbrauch)")},
        {key:"reserveMin",label:qsTr("Endreserve (min bei Reiseflugverbrauch)")}
    ]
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

    component NumericInput: RowLayout {
        id: field
        property string caption
        property var currentValue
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
            text: field.currentValue === undefined || field.currentValue === null ? "" : String(field.currentValue)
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
                    visible: page.notice.length > 0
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
                    MenuRow { text:qsTr("Route und Wind"); description:qsTr("Streckenabschnitte, Kurs, Winddaten"); artwork:"/icons/material/ic_timeline.svg"; onClicked:page.openSection(4) }
                    MenuRow { text:qsTr("Beladung und Kraftstoff"); description:page.loadConfirmed?qsTr("Eingaben bestätigt"):qsTr("Besatzung, Tanks, Reserven · prüfen"); symbol:"⛽"; onClicked:page.openSection(5) }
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
                    Button {
                        Layout.fillWidth:true
                        visible:!(page.altitudeEnabled&&page.verticalEnabled)
                        text:qsTr("Wind aus Enroute übernehmen")
                        onClicked:{
                            let direction=Navigator.wind.directionFrom.toDEG()
                            let speed=Navigator.wind.speed.toKN()
                            page.setPlan("windFrom",Number.isFinite(direction)?direction:"")
                            page.setPlan("windSpeed",Number.isFinite(speed)?speed:"")
                            page.notice=qsTr("Wind übernommen; Aktualität und Flughöhe prüfen.")
                        }
                    }
                    Repeater {
                        model:page.planFields.filter(f=>["windFrom","windSpeed","climbMin","descMin"].includes(f.key))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label
                            visible:(!page.altitudeEnabled||!["climbMin","descMin"].includes(modelData.key)) && (!(page.altitudeEnabled&&page.verticalEnabled)||!["windFrom","windSpeed"].includes(modelData.key))
                            currentValue:page.planData[modelData.key]
                            onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    MenuRow { text:qsTr("Höhenprofil und Flugleistung"); description:qsTr("Höhenwind und getrennte Flugphasen"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(3) }
                    Label { Layout.fillWidth:true; wrapMode:Text.Wrap; text:page.altitudeEnabled&&page.verticalEnabled?qsTr("Strecke und Kraftstoff getrennt nach Flugphasen. Höhenwind im Bereich Höhe eingeben."):qsTr("Reiseflug für die gesamte Strecke; Steig- und Sinkzeiten werden zusätzlich angesetzt.") }
                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("route") }

                }
                ColumnLayout {
                    visible: page.section === 5
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    InfoPanel { visible:page.reusedInputs&&!page.loadConfirmed; message:qsTr("Letzte Eingaben übernommen. Bitte mit der aktuellen Beladung, Kraftstoffmenge und Reserven abgleichen.") }
                    SectionTitle { text:qsTr("Beladung") }
                    Repeater {
                        model:page.planFields.filter(f=>["front","rear","bag"].includes(f.key))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label; currentValue:page.planData[modelData.key]; onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    SectionTitle { text:qsTr("Kraftstoff") }
                    Repeater {
                        model:page.planFields.filter(f=>["fuel1","fuel2"].includes(f.key))
                        delegate:NumericInput {
                            required property var modelData
                            caption:modelData.label; currentValue:page.planData[modelData.key]; onEdited:newValue=>page.setPlan(modelData.key,newValue)
                        }
                    }
                    ComboBox {
                        Layout.fillWidth:true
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
                    Label {
                        Layout.fillWidth:true
                        text:qsTr("Nicht belegte Plätze, nicht vorhandene Tanks und nicht benötigte Zuschläge ausdrücklich mit 0 angeben.")
                        wrapMode:Text.Wrap
                    }
                    CheckBox {
                        Layout.fillWidth:true
                        enabled:page.loadValuesComplete
                        text:qsTr("Beladung, Kraftstoff und Reserven für diesen Flug geprüft")
                        checked:page.loadConfirmed
                        onClicked:page.loadConfirmed=checked&&page.loadValuesComplete
                    }
                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("load") }

                }
                ColumnLayout {
                    visible: page.section === 1
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    InfoPanel { message:qsTr("Planungsentwurf · keine Flugfreigabe. Fehlende Daten und Bedingungen prüfen.") }
                    RowLayout {
                        Layout.fillWidth:true
                        Metric { caption:qsTr("Strecke"); value:page.routeData.length?page.fmt(page.routeDistance,1)+" NM":"—" }
                        Metric { caption:page.verticalResult?qsTr("Gesamtflugzeit"):qsTr("Reisezeit"); value:Number.isFinite(page.calculation.routeMinutes)?page.fmt(page.calculation.routeMinutes,1)+" min":"—" }
                    }
                    SectionTitle { text:qsTr("Kraftstoff") }
                    FuelResult { caption:qsTr("Vorrat"); value:Planning.number(page.planData.fuel1)>=0&&Planning.number(page.planData.fuel2)>=0?page.fmt(Planning.number(page.planData.fuel1)+Planning.number(page.planData.fuel2),1)+" l":"—" }
                    FuelResult { caption:qsTr("Gesamtbedarf inkl. Reserven"); value:page.calculation.fuel?page.fmt(page.calculation.fuel.required,1)+" l":"—" }
                    FuelResult { caption:qsTr("Vorrat minus Gesamtbedarf"); value:page.calculation.fuel?page.fmt(page.calculation.fuel.margin,1)+" l":"—" }
                    MenuRow { text:qsTr("Kraftstoffberechnung"); description:qsTr("Einzelbedarf, Reserve, Rest am Ziel"); symbol:"⛽"; onClicked:page.openSection(7) }
                    MenuRow { text:qsTr("Masse und Schwerpunkt"); description:qsTr("Massen und Schwerpunktdiagramm"); symbol:"⚖"; onClicked:page.openSection(6) }
                    MenuRow { text:qsTr("Pistenprüfung"); description:qsTr("Start, Ziel und Ausweichplatz"); artwork:"/icons/material/ic_flight_land.svg"; onClicked:page.openSection(2) }
                    MenuRow { text:qsTr("Navigationslog"); description:qsTr("Kurse, Zeiten und Geschwindigkeit"); artwork:"/icons/material/ic_book.svg"; onClicked:page.openSection(8) }
                    MenuRow { visible:!page.loadConfirmed; text:qsTr("Beladung und Kraftstoff prüfen"); description:qsTr("Übernommene Werte bestätigen"); artwork:"/icons/material/ic_info_outline.svg"; onClicked:page.openSection(5) }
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

                    InfoPanel { visible:!page.loadConfirmed; message:qsTr("Beladung, Kraftstoff und Reserven noch nicht bestätigt.") }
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
                                text: p ? page.fmt(p.mass,1)+" kg / "+page.fmt(p.cg,3)+" m" : "—"
                            }
                        }
                    }
                    Canvas {
                        id: cgChart
                        Layout.fillWidth: true
                        Layout.preferredHeight: 230
                        visible: page.calculation.cg !== null && page.calculation.mass !== null
                        readonly property var chartData: page.calculation
                        onChartDataChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            let ctx=getContext("2d"); ctx.reset(); ctx.clearRect(0,0,width,height)
                            if (!chartData.cg || !chartData.mass || width<100) return
                            let e=chartData.cg, points=page.massRows.map((d,k)=>({point:chartData.mass[d.key],index:k+1})).filter(d=>d.point && Number.isFinite(d.point.cg))
                            let xs=[e.fl,e.fh,e.al,e.ah].concat(points.map(d=>d.point.cg))
                            let ys=[e.min,e.max].concat(points.map(d=>d.point.mass))
                            let xmin=Math.min(...xs),xmax=Math.max(...xs),ymin=Math.min(...ys),ymax=Math.max(...ys)
                            let dx=Math.max(0.01,xmax-xmin),dy=Math.max(1,ymax-ymin)
                            xmin-=dx*0.1;xmax+=dx*0.1;ymin-=dy*0.1;ymax+=dy*0.1
                            let x=v=>42+(width-62)*(v-xmin)/(xmax-xmin)
                            let y=v=>height-28-(height-45)*(v-ymin)/(ymax-ymin)
                            ctx.strokeStyle=page.palette.text;ctx.fillStyle=page.palette.text;ctx.lineWidth=1
                            ctx.beginPath();ctx.moveTo(42,12);ctx.lineTo(42,height-28);ctx.lineTo(width-12,height-28);ctx.stroke()
                            ctx.font="11px sans-serif"
                            ctx.fillText("kg",8,13);ctx.fillText("CG (m)",width-58,height-5)
                            for(let t=0;t<=4;t++){
                                let vx=xmin+(xmax-xmin)*t/4,vy=ymin+(ymax-ymin)*t/4
                                ctx.fillText(vx.toFixed(2),x(vx)-12,height-13)
                                ctx.fillText(vy.toFixed(0),3,y(vy)+4)
                            }
                            ctx.fillStyle="rgba(55,155,160,0.22)";ctx.strokeStyle="#36a9aa";ctx.lineWidth=2
                            let poly=[[e.fl,e.min],[e.fl,e.knee],[e.fh,e.max],[e.ah,e.max],[e.al,e.knee],[e.al,e.min]]
                            ctx.beginPath();poly.forEach((p,k)=>{if(k===0)ctx.moveTo(x(p[0]),y(p[1]));else ctx.lineTo(x(p[0]),y(p[1]))});ctx.closePath();ctx.fill();ctx.stroke()
                            points.forEach(d=>{
                                let p=d.point
                                ctx.fillStyle=e.out?"#ef9655":"#53a9ec";ctx.beginPath();ctx.arc(x(p.cg),y(p.mass),4,0,Math.PI*2);ctx.fill()
                                ctx.fillStyle=page.palette.text;ctx.fillText(String(d.index),x(p.cg)+6,y(p.mass)-5)
                            })
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: cgChart.visible
                        text: qsTr("Punkte: 1 Vor Rollen, 2 Start, 3 Ziel, 4 Ausweichflug, 5 ohne Kraftstoff (fehlende Punkte übersprungen). Eingegebene Grenzen, kein amtliches Diagramm.")
                        wrapMode: Text.Wrap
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
                        text: (page.verticalResult?qsTr("Strecke: %1 NM · Gesamtflugzeit: %2 min"):qsTr("Strecke: %1 NM · Reiseflugzeit: %2 min")).arg(page.fmt(page.calculation.distance,1)).arg(page.fmt(page.calculation.routeMinutes,1))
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
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Getrennte Pisten- und Wetterdaten für Start, Ziel und Ausweichplatz. Tabellenwerte nur innerhalb dokumentierter Grenzen; keine automatische Start- oder Landefreigabe.")
                        wrapMode: Text.Wrap
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: page.activeProfile.name==="D-TEST" ? Runway.names : [Runway.names[0]]
                        currentIndex: Runway.types.indexOf(page.runwayModel)
                        onActivated: function(index) { page.runwayModel = Runway.types[index]; page.invalidateRunway() }
                    }
                    TabBar {
                        Layout.fillWidth: true
                        currentIndex: page.runwayStage
                        onCurrentIndexChanged: if(currentIndex>=0 && currentIndex<3)page.runwayStage=currentIndex
                        TabButton { text: qsTr("Start") }
                        TabButton { text: qsTr("Ziel") }
                        TabButton { text: qsTr("Ausweich") }
                    }
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: qsTr("Flugplatz / Piste")
                        text: page.currentRunway.airport
                        onTextEdited: page.editRunway("airport", text)
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Flugplatzname und Platzhöhe aus Route übernehmen")
                        enabled: page.routeAirfield !== null
                        onClicked: {
                            const wp=page.routeAirfield
                            page.editRunway("airport", wp.shortName)
                            const alt=wp.coordinate.altitude
                            page.editRunway("elevation", Number.isFinite(alt) ? String(alt) : "")
                            // Do not assume route waypoint altitude is pressure altitude.
                            page.editRunway("height","")
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("QNH aus gültigem Platz-METAR übernehmen")
                        enabled: page.routeAirfield !== null
                        onClicked: {
                            const m=page.runwayMetar()
                            if(!m) {page.notice=qsTr("Kein auswertbares, gültiges METAR des exakten Routenflugplatzes. QNH manuell eingeben.");return}
                            page.editRunway("qnh",String(m.qnh))
                            page.notice=qsTr("METAR vom %1 UTC übernommen: %2. Wetter für geplante Zeit/Piste prüfen; Wind und Temperatur separat eingeben.").arg(m.time).arg(m.raw)
                        }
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
                        enabled: Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
                        text: qsTr("Handbuchwerte manuell eingeben")
                        checked: page.currentRunway.manual || !Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
                        onToggled: page.editRunway("manual",checked)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: !page.currentRunway.manual && Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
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
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: page.currentRunway.manual || !Runway.supportsAuto(page.runwayModel,page.runwayStages[page.runwayStage])
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Keine automatische Tabelle für diese Bedingungen. Gib beide bereits für Masse, Wetter, Belag, Gefälle und ggf. STC korrigierten Handbuchwerte ohne zusätzlichen Sicherheitszuschlag ein.")
                            wrapMode: Text.Wrap
                        }
                        NumericInput {
                            caption: qsTr("Korrigierte Rollstrecke aus Handbuch (m)")
                            currentValue: page.currentRunway.roll
                            onEdited: newValue => page.editRunway("roll",newValue)
                        }
                        NumericInput {
                            caption: qsTr("Korrigierte Gesamtstrecke über 15 m (m)")
                            currentValue: page.currentRunway.total
                            onEdited: newValue => page.editRunway("total",newValue)
                        }
                        TextField {
                            Layout.fillWidth: true
                            placeholderText: qsTr("Handbuch, Seite und Korrekturen")
                            text: page.currentRunway.source
                            onTextEdited: page.editRunway("source",text)
                        }
                    }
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
                    InfoPanel {
                        visible: !page.runwayMassReviewed
                        message: qsTr("Masse in der Beladung bestätigen oder geprüfte manuelle Masse eingeben.")
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Masse, Muster, AFM/STC, aktuelle Pisten-, Wetter- und Betriebsbedingungen geprüft")
                        enabled: page.runwayMassReviewed
                        checked: page.currentRunway.confirmed
                        onToggled: page.editRunway("confirmed",checked)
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
                        text: qsTr("Pisteneingaben für diesen Abschnitt zurücksetzen")
                        onClicked: page.askReset("runway")
                    }
                }
                ColumnLayout {
                    visible: page.section === 3
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Höhenabhängige Flugleistung") }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Druckhöhe (1013,25 hPa), nicht MSL oder AGL. Dichtehöhe aus trockener ISA und OAT; vertikale Druckhöhendifferenz als Planungsnäherung. Keine Hindernis-, Gelände- oder Luftraumprüfung.")
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Höhenleistung für Flugplanung verwenden")
                        checked: page.altitudeEnabled
                        onToggled: page.altitudeEnabled=checked
                    }
                    Repeater {
                        model: [
                            ["departure",qsTr("Start-Druckhöhe (ft)")],["depTemp",qsTr("OAT Start (°C)")],
                            ["cruiseHeight",qsTr("Reise-Druckhöhe (ft)")],["cruiseTemp",qsTr("OAT Reise (°C)")],
                            ["destination",qsTr("Ziel-Druckhöhe (ft)")],["destTemp",qsTr("OAT Ziel (°C)")],
                            ["maxHeight",qsTr("Bestätigte maximale Planungsdruckhöhe (ft)")]
                        ]
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData[1]
                            currentValue: page.altitudeInput[modelData[0]]
                            onEdited: newValue=>page.editAltitude(modelData[0],newValue)
                        }
                    }

                    MenuRow { text:qsTr("Leistungsdaten"); description:qsTr("Handbuchwerte und Stützpunkte"); artwork:"/icons/material/ic_speed.svg"; onClicked:page.openSection(9) }
                    MenuRow { text:qsTr("Flugphasen und Höhenwind"); description:qsTr("TOC/TOD, manuell oder DWD ICON"); artwork:"/icons/material/ic_timeline.svg"; onClicked:page.openSection(10) }
                    SectionTitle { text: qsTr("Berechnung (Entwurf)") }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: page.altitudeText()
                    }

                    Button { Layout.fillWidth:true; text:qsTr("Bereich zurücksetzen"); onClicked:page.askReset("altitude") }
                }
                ColumnLayout {
                    visible: page.section === 9
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8
                    SectionTitle { text: qsTr("Leistungsdaten") }
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: qsTr("Quelle, Handbuchseite, Masse und Korrekturen")
                        text: page.altitudeInput.source
                        onTextEdited: page.editAltitude("source",text)
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: [qsTr("Dichtehöhe als Tabellenbezug"),qsTr("Druckhöhe als Tabellenbezug")]
                        currentIndex: page.altitudeInput.basis==="pressure"?1:0
                        onActivated: index=>page.editAltitude("basis",index===1?"pressure":"density")
                    }
                    SectionTitle { text: qsTr("Reise: eigene lokale Stützpunkte") }
                    Repeater {
                        model: [
                            ["cLow",qsTr("Reise Stützpunkt unten (ft)")],["cTasLow",qsTr("TAS unten (kt)")],["cFuelLow",qsTr("Verbrauch unten (l/h)")],
                            ["cHigh",qsTr("Reise Stützpunkt oben (ft)")],["cTasHigh",qsTr("TAS oben (kt)")],["cFuelHigh",qsTr("Verbrauch oben (l/h)")]
                        ]
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData[1]
                            currentValue: page.altitudeInput[modelData[0]]
                            onEdited: newValue=>page.editAltitude(modelData[0],newValue)
                        }
                    }
                    SectionTitle { text: qsTr("Steigen und Sinken: eigene lokale Stützpunkte") }
                    Repeater {
                        model: [
                            ["sLow",qsTr("Steigen Stützpunkt unten (ft)")],["sRateLow",qsTr("Steigrate unten (ft/min)")],["sFuelLow",qsTr("Steigverbrauch unten (l/h)")],
                            ["sHigh",qsTr("Steigen Stützpunkt oben (ft)")],["sRateHigh",qsTr("Steigrate oben (ft/min)")],["sFuelHigh",qsTr("Steigverbrauch oben (l/h)")],
                            ["dRate",qsTr("Sinkrate positiv (ft/min)")],["dFuel",qsTr("Sinkverbrauch (l/h)")]
                        ]
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData[1]
                            currentValue: page.altitudeInput[modelData[0]]
                            onEdited: newValue=>page.editAltitude(modelData[0],newValue)
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Nur lokale, für Flugzeug und Bedingungen geprüfte Handbuchwerte verwenden. Keine Extrapolation. D-TEST-Daten sind ausschließlich zum Testen bestimmt.")
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Leistung, Masse, Wetter und AFM/STC für diesen Flug geprüft")
                        checked: page.altitudeInput.confirmed
                        onToggled: page.editAltitude("confirmed",checked)
                    }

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
                        text: qsTr("TOC/TOD und getrennte Flugphasen berechnen")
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
