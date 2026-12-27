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
    title: qsTr("Flugplanung")
    property var profiles: Planning.presets()
    property int selected: 0
    property var planData: Planning.blankPlan()
    property bool initialized: false
    property string notice: ""
    readonly property var activeProfile: profiles[selected] || Planning.blankProfile()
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
    }
    function invalidateAltitude() {
        if(altitudeInput.confirmed)editAltitude("confirmed",false)
    }
    onRouteDataChanged: if(initialized) { invalidateAltitude(); cancelWind(""); resetLegWinds() }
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
        {key:"height",label:qsTr("Druckhöhe bzw. SF28-Platzhöhe (m)")},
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
        Runway.number(index===0?activeProfile.maxTakeoff:activeProfile.maxLanding)))
    readonly property var currentPerformance: runwayResults[runwayStage]
    function editRunway(key,value) {
        const a=Planning.copy(runwayInputs)
        a[runwayStage][key]=value
        if(key==="qnh"||key==="elevation")a[runwayStage].height=""
        if(key!=="confirmed")a[runwayStage].confirmed=false
        runwayInputs=a
    }
    function invalidateRunway() {
        const a=Planning.copy(runwayInputs)
        for(let x of a)x.confirmed=false
        runwayInputs=a
    }
    onCalculationChanged: if(initialized) invalidateRunway()
    onActiveProfileChanged: if(initialized) {
        cancelWind("")
        onlineConsent=false
        altitudeInput=Altitude.blank(activeProfile.name)
        verticalInput=Vertical.blank()
        resetLegWinds()
        runwayModel=Runway.defaultModel(activeProfile.name)
        runwayInputs=[Runway.blank(),Runway.blank(),Runway.blank()]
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
        category: "NiederbergFlightPlanningV1"
        property string profileJson: ""
        property string planJson: ""
        property int profileIndex: 0
    }
    FlightPlanningReport { id: pdfReport }
    Component.onCompleted: {
        try {
            if (saved.profileJson.length) {
                let restored = JSON.parse(saved.profileJson)
                if (Array.isArray(restored) && restored.length && restored.length <= 100) {
                    let cleaned = restored.map(p => Planning.validProfile(p)).filter(p => p !== null)
                    if (cleaned.length) profiles = cleaned
                }
            }
            selected = Math.max(0, Math.min(saved.profileIndex, profiles.length-1))
            if (saved.planJson.length) {
                let old = JSON.parse(saved.planJson)
                let clean = Planning.blankPlan()
                for (let key of Object.keys(clean)) {
                    if (typeof old[key] === "number" || typeof old[key] === "string")
                        clean[key] = old[key]
                }
                planData = clean
            }
        } catch(e) { notice = qsTr("Gespeicherte Eingaben konnten nicht vollständig geladen werden.") }
        altitudeInput=Altitude.blank(activeProfile.name)
        resetLegWinds()
        clearMarkers()
        initialized = true
    }
    Component.onDestruction: abortWind()
    onProfilesChanged: if (initialized) saved.profileJson = JSON.stringify(profiles)
    onSelectedChanged: if (initialized) saved.profileIndex = selected
    onPlanDataChanged: if (initialized) { saved.planJson = JSON.stringify(planData); invalidateAltitude(); clearMarkers() }

    function setPlan(key, value) {
        let next = Planning.copy(planData)
        next[key] = value
        planData = next
    }
    function setProfile(key, value) {
        let next = Planning.copy(profiles)
        next[selected][key] = value
        if (key !== "confirmed") next[selected].confirmed = false
        profiles = next
    }
    function choose(index) {
        if (index >= 0 && index < profiles.length && selected !== index) {
            selected = index
            setPlan("fuel1", "")
            setPlan("fuel2", "0")
            setPlan("burnOrder", 0)
        }
    }
    function addProfile(p) {
        if (profiles.length >= 100) { notice = qsTr("Maximal 100 Profile."); return }
        profiles = profiles.concat([p])
        choose(profiles.length-1)
    }
    function fmt(x, decimals) {
        return typeof x === "number" && Number.isFinite(x) ? x.toLocaleString(Qt.locale(), "f", decimals) : "—"
    }
    function reportText() {
        let c = calculation
        let t = "ENROUTE TB – FLUGPLANUNGSENTWURF\n" + new Date().toISOString() + "\n" + activeProfile.name + "\n"
        t += activeProfile.source + "\nKeine flugbetriebliche Freigabe. Mit gültigem Flughandbuch und Wägebericht abgleichen.\n\n"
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
            for(let key of ["manualMass","elevation","qnh","height","temp","runway","windFrom","wind","gust","surface","slope","grassPct","tailLimit","tailSource","safety","tora","toda","lda","manual","roll","total","source","confirmed"])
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

    component NumericInput: ColumnLayout {
        id: field
        property string caption
        property var currentValue
        signal edited(string newValue)
        Layout.fillWidth: true
        spacing: 2
        Label {
            text: field.caption
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        TextField {
            Layout.fillWidth: true
            placeholderText: qsTr("Nicht angegeben")
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            selectByMouse: true
            text: field.currentValue === undefined || field.currentValue === null ? "" : String(field.currentValue)
            onTextEdited: field.edited(text)
        }
    }
    component SectionTitle: Label {
        Layout.fillWidth: true
        font.bold: true
        font.pixelSize: 20
        topPadding: 12
        wrapMode: Text.Wrap
    }

    header: PageHeader {
        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right
        topPadding: SafeInsets.top
        ToolButton {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            icon.source: "/icons/material/ic_arrow_back.svg"
            onClicked: Global.stackView.pop()
        }
        Label {
            anchors.left: parent.left
            anchors.leftMargin: 72
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: page.title
            font.pixelSize: 20
            elide: Text.ElideRight
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right
        anchors.bottomMargin: SafeInsets.bottom
        spacing: 6
        ComboBox {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            model: page.profiles.map(p => p.name)
            currentIndex: page.selected
            onActivated: function(index) { page.choose(index) }
        }
        TabBar {
            id: tabs
            Layout.fillWidth: true
            onCurrentIndexChanged: if (scroller && scroller.contentItem) scroller.contentItem.contentY = 0
            TabButton { text: qsTr("Flug") }
            TabButton { text: qsTr("Profil") }
            TabButton { text: qsTr("Ergebnis") }
            TabButton { text: qsTr("Piste") }
            TabButton { text: qsTr("Höhe") }
        }
        ScrollView {
            id: scroller
            Layout.fillHeight: true
            Layout.fillWidth: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: scroller.availableWidth
                spacing: 10

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: qsTr("Planungsentwurf – nicht als alleinige Flugvorbereitung verwenden. Keine flugbetriebliche Freigabe.")
                    color: "#e6a23c"
                    wrapMode: Text.Wrap
                }
                Label {
                    visible: page.notice.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: page.notice
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Route und Beladung") }
                    Button {
                        Layout.fillWidth: true
                        text: page.altitudeEnabled?qsTr("Höhenleistungsmodell aktiv – bearbeiten"):qsTr("Höhenleistung berechnen")
                        onClicked: tabs.currentIndex=4
                    }
                    Label {
                        Layout.fillWidth: true
                        text: page.routeData.length ? qsTr("%1 Streckenabschnitte aus der aktuellen Enroute-Route.").arg(page.routeData.length)
                                                    : qsTr("Lege zunächst eine Route mit mindestens zwei Wegpunkten an.")
                        wrapMode: Text.Wrap
                    }
                    Button {
                        Layout.fillWidth: true
                        visible: !(page.altitudeEnabled&&page.verticalEnabled)
                        text: qsTr("Wind aus Enroute übernehmen")
                        onClicked: {
                            let direction = Navigator.wind.directionFrom.toDEG()
                            let speed = Navigator.wind.speed.toKN()
                            page.setPlan("windFrom", Number.isFinite(direction) ? direction : "")
                            page.setPlan("windSpeed", Number.isFinite(speed) ? speed : "")
                            page.notice = qsTr("Wind übernommen; Aktualität und Flughöhe prüfen.")
                        }
                    }
                    Repeater {
                        model: page.planFields
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData.label
                            visible: (!page.altitudeEnabled || (modelData.key!=="climbMin"&&modelData.key!=="descMin")) && (!(page.altitudeEnabled&&page.verticalEnabled)|| (modelData.key!=="windFrom"&&modelData.key!=="windSpeed"))
                            currentValue: page.planData[modelData.key]
                            onEdited: newValue => page.setPlan(modelData.key, newValue)
                        }
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: [qsTr("Tankreihenfolge nicht festgelegt"), qsTr("Tank 1 zuerst"), qsTr("Tank 2 zuerst")]
                        currentIndex: Number(page.planData.burnOrder)
                        onActivated: function(index) { page.setPlan("burnOrder", index) }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: page.altitudeEnabled&&page.verticalEnabled?qsTr("Strecke und Kraftstoff werden getrennt nach Flugphasen berechnet; Wind im Reiter Höhe eingeben. Reserven manuell festlegen."):qsTr("Reiseflug wird für die gesamte Strecke berechnet. Steig- und Sinkzeiten werden zusätzlich angesetzt. Reserven manuell festlegen.")
                        wrapMode: Text.Wrap
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Ergebnis anzeigen")
                        onClicked: { tabs.currentIndex = 2 }
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 1
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Flugzeugprofil bearbeiten") }
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: qsTr("Kennzeichen und Muster")
                        text: page.activeProfile.name
                        onEditingFinished: if (text.trim().length) page.setProfile("name", text.trim())
                    }
                    Label {
                        Layout.fillWidth: true
                        text: page.activeProfile.source
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Alle leeren Felder sind unbekannt. Für die Schwerpunktrechnung wird ein gemeinsamer Bezugspunkt aller Hebelarme benötigt. Nur ein einfaches zweistufiges CG-Diagramm ist unterstützt; Sonderdiagramme separat prüfen.")
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: page.profileFields
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData.label
                            currentValue: page.activeProfile[modelData.key]
                            onEdited: newValue => page.setProfile(modelData.key, newValue)
                        }
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Eingaben mit aktuellen Unterlagen abgeglichen")
                        checked: page.activeProfile.confirmed
                        onToggled: page.setProfile("confirmed", checked)
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Neues Profil")
                        onClicked: {
                            let p=Planning.blankProfile(); p.name=qsTr("Neues Flugzeug")
                            page.addProfile(p)
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil als JSON kopieren")
                        onClicked: page.notice = PlatformAdaptor.setClipboardText(JSON.stringify(page.activeProfile, null, 2)) ?
                            qsTr("Profil in Zwischenablage kopiert.") : qsTr("Zwischenablage nicht verfügbar.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil aus Zwischenablage importieren")
                        onClicked: {
                            try {
                                let p=Planning.validProfile(JSON.parse(PlatformAdaptor.clipboardText()))
                                if (!p) throw new Error("invalid")
                                page.addProfile(p)
                            } catch(e) { page.notice=qsTr("Ungültiges Profil-JSON.") }
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil entfernen")
                        enabled: page.profiles.length > 1
                        onClicked: deleteDialog.open()
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 2
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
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
                        onClicked: tabs.currentIndex=3
                    }
                    RouteProfileView {
                        Layout.fillWidth: true
                        active: page.visible && tabs.currentIndex===2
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
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Planungsentwurf als PDF speichern")
                        onClicked: {
                            let bytes=pdfReport.render(page.reportText())
                            if (bytes.byteLength === 0 || bytes.length === 0) { page.notice=qsTr("PDF konnte nicht erzeugt werden.");return }
                            FileExchange.saveContent(bytes, "application/pdf", "pdf", "EnrouteTB-Flugplanung")
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Planungsentwurf kopieren")
                        onClicked: page.notice=PlatformAdaptor.setClipboardText(page.reportText())?
                            qsTr("Planungsentwurf kopiert."):qsTr("Zwischenablage nicht verfügbar.")
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 3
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
                        model: Runway.names
                        currentIndex: Runway.types.indexOf(page.runwayModel)
                        onActivated: function(index) { page.runwayModel = Runway.types[index]; page.invalidateRunway() }
                    }
                    TabBar {
                        Layout.fillWidth: true
                        currentIndex: page.runwayStage
                        onCurrentIndexChanged: page.runwayStage = currentIndex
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
                            text: page.runwayModel === "sf28a" ? qsTr("SF28: Höhenangabe ist Platzhöhe bei Normaldruck; andere Bedingungen sind nicht abgedeckt.") :
                                qsTr("Druckhöhe in Metern (nicht Dichtehöhe). Wetterdaten für diese Piste manuell prüfen.")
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
                            text: page.runwayModel==="sf28a"?qsTr("Platzhöhe bei Normaldruck übernehmen"):qsTr("Druckhöhe aus Platzhöhe und QNH berechnen")
                            onClicked: {
                                const e=Runway.number(page.currentRunway.elevation)
                                const q=Runway.number(page.currentRunway.qnh)
                                const pa=page.runwayModel==="sf28a"?(q===1013.25?e:NaN):Runway.pressureAltitude(e,q)
                                if(Number.isFinite(pa)) page.editRunway("height",String(page.runwayModel==="sf28a"?pa:Math.ceil(pa)))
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
                            visible: Number(page.currentRunway.surface)===2 && (page.runwayModel==="hk36r"||page.runwayModel==="hk36ttc800")
                            caption: qsTr("Dimona: Gras-Rollstreckenzuschlag (mind. 20 %)")
                            currentValue: page.currentRunway.grassPct
                            onEdited: newValue => page.editRunway("grassPct",newValue)
                        }
                        NumericInput {
                            visible: page.runwayModel==="dr400180"
                            caption: qsTr("Robin: belegte zulässige Rückenwindgrenze (kt), falls Rückenwind")
                            currentValue: page.currentRunway.tailLimit
                            onEdited: newValue => page.editRunway("tailLimit",newValue)
                        }
                        TextField {
                            visible: page.runwayModel==="dr400180"
                            Layout.fillWidth: true
                            placeholderText: qsTr("Quelle für Rückenwindgrenze, falls erforderlich")
                            text: page.currentRunway.tailSource
                            onTextEdited: page.editRunway("tailSource",text)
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
                        Label {
                            visible: page.runwayModel==="sf28a" && page.runwayStage>0
                            Layout.fillWidth: true
                            text: qsTr("SF28 FHB S. 12 nennt nur ca. 100 m Ausrollstrecke; keine vollständige Landestrecke über 15 m. Dieser Referenzwert wird nicht automatisch verwendet.")
                            wrapMode: Text.Wrap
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
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Muster, AFM/STC, aktuelle Pisten-, Wetter- und Betriebsbedingungen geprüft")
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
                        onClicked: {
                            let a=Planning.copy(page.runwayInputs)
                            a[page.runwayStage]=Runway.blank()
                            page.runwayInputs=a
                        }
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 4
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
                    ComboBox {
                        Layout.fillWidth: true
                        model: [qsTr("Reise: eigene Stützpunkte"),qsTr("Robin FHB: 65 % ISA"),qsTr("Robin FHB: 75 % ISA")]
                        currentIndex: ["manual","robin65","robin75"].indexOf(page.altitudeInput.cruiseMode)
                        onActivated: index=>page.editAltitude("cruiseMode",["manual","robin65","robin75"][index])
                    }
                    Repeater {
                        model: [
                            ["cLow",qsTr("Reise Stützpunkt unten (ft)")],["cTasLow",qsTr("TAS unten (kt)")],["cFuelLow",qsTr("Verbrauch unten (l/h)")],
                            ["cHigh",qsTr("Reise Stützpunkt oben (ft)")],["cTasHigh",qsTr("TAS oben (kt)")],["cFuelHigh",qsTr("Verbrauch oben (l/h)")]
                        ]
                        delegate: NumericInput {
                            required property var modelData
                            visible: page.altitudeInput.cruiseMode==="manual"
                            caption: modelData[1]
                            currentValue: page.altitudeInput[modelData[0]]
                            onEdited: newValue=>page.editAltitude(modelData[0],newValue)
                        }
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: [qsTr("Steigen: eigene Stützpunkte"),qsTr("Robin FHB: 1100 kg, Klappen eingefahren")]
                        currentIndex: page.altitudeInput.climbMode==="robin"?1:0
                        onActivated: index=>page.editAltitude("climbMode",index===1?"robin":"manual")
                    }
                    Repeater {
                        model: [
                            ["sLow",qsTr("Steigen Stützpunkt unten (ft)")],["sRateLow",qsTr("Steigrate unten (ft/min)")],["sFuelLow",qsTr("Steigverbrauch unten (l/h)")],
                            ["sHigh",qsTr("Steigen Stützpunkt oben (ft)")],["sRateHigh",qsTr("Steigrate oben (ft/min)")],["sFuelHigh",qsTr("Steigverbrauch oben (l/h)")],
                            ["dRate",qsTr("Sinkrate positiv (ft/min)")],["dFuel",qsTr("Sinkverbrauch (l/h)")]
                        ]
                        delegate: NumericInput {
                            required property var modelData
                            visible: page.altitudeInput.climbMode!=="robin" || (["sFuelLow","sFuelHigh","dRate","dFuel"].indexOf(modelData[0])>=0)
                            caption: modelData[1]
                            currentValue: page.altitudeInput[modelData[0]]
                            onEdited: newValue=>page.editAltitude(modelData[0],newValue)
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Robin-Steigverbrauch: Stützpunkte 0 und 8500 ft; FHB-Raten mit Warmtemperaturkorrektur, kein Kältebonus. FL95-Werte sind unbestätigte Benutzerdaten. Keine Extrapolation; bei fehlenden Werten eigene korrigierte Handbuchdaten eingeben.")
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Leistung, Masse, Wetter und AFM/STC für diesen Flug geprüft")
                        checked: page.altitudeInput.confirmed
                        onToggled: page.editAltitude("confirmed",checked)
                    }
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
                    SectionTitle { text: qsTr("Berechnung (Entwurf)") }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: page.altitudeText()
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: qsTr("Eingaben gelten nur für diese Sitzung. Ohne Phasenmodell bleibt die bisherige additive Berechnung aktiv.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Ergebnis anzeigen")
                        onClicked: tabs.currentIndex=2
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Leistungsdaten zurücksetzen")
                        onClicked: page.altitudeInput=Altitude.blank(page.activeProfile.name)
                    }
                }
                Item { Layout.preferredHeight: 12 }
            }
        }
    }
    Dialog {
        id: deleteDialog
        anchors.centerIn: parent
        title: qsTr("Profil entfernen?")
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: {
            let next=page.profiles.slice()
            next.splice(page.selected,1)
            page.profiles=next
            page.selected=Math.min(page.selected,next.length-1)
            page.setPlan("fuel1","")
            page.setPlan("fuel2","0")
            page.setPlan("burnOrder",0)
        }
    }
}
