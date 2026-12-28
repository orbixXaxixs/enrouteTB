.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Planning estimates only; units kg, m, litres, NM, knots, minutes.
function number(v) {
    if (typeof v === "number") return Number.isFinite(v) ? v : NaN
    if (typeof v !== "string" || !/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim())) return NaN
    return Number(v.trim().replace(",", "."))
}
function nonnegative(v) { return Number.isFinite(v) && v >= 0 }
function positive(v) { return Number.isFinite(v) && v > 0 }
function copy(v) { return JSON.parse(JSON.stringify(v)) }
function normalize(a) { return ((a % 360) + 360) % 360 }
function blankProfile() {
    return { name:"", source:"Eigene Eingabe – mit aktuellen Flugzeugunterlagen abgleichen.", empty:"", moment:"",
        maxTakeoff:"", maxLanding:"", minMass:"", knee:"", frontLow:"", frontHigh:"", aftLow:"", aftHigh:"",
        frontArm:"", rearArm:"", bagArm:"", bagMax:"", frontMax:"", rearMax:"", frontMin:"",
        density:"", tank1Capacity:"", tank1Arm:"", tank2Capacity:"", tank2Arm:"",
        tas:"", cruise:"", climb:"", descent:"", taxi:"", confirmed:false,
        perfSource:"",perfBasis:"",maxHeight:"",cLow:"",cHigh:"",cTasLow:"",cTasHigh:"",
        cFuelLow:"",cFuelHigh:"",sLow:"",sHigh:"",sRateLow:"",sRateHigh:"",sFuelLow:"",sFuelHigh:"",
        dRate:"",dFuel:"",climbTas:"",descentTas:"",cgEnvelopeJson:"",runwayTableJson:"",referenceNotes:"", planSource:"", planningCurveJson:"", planClimbMin:"", planDescMin:"", planClimbFlow:"", planDescFlow:"", planReserveMin:"", planTakeoffSafety:"", planLandingSafety:"", vyIAS:"", approachIAS:"", vneIAS:"", demonstratedCrosswind:"", grassRollMinPct:"", economyTas:"", economyFuel:"", economySource:"" }
}
function profile(data) { return Object.assign(blankProfile(), data) }
function blankPlan() {
    return {front:"",rear:"0",bag:"0",fuel1:"",fuel2:"0",windFrom:"",windSpeed:"",
        climbMin:"",descMin:"",climbFlow:"",descFlow:"",phaseConfirmed:false,alternateMin:"",reserveMin:"",extraPct:"",burnOrder:0}
}
// Wind direction is FROM true north; crosswind positive from the right.
function windLeg(distance, track, tas, from, wind) {
    if (!nonnegative(distance) || !Number.isFinite(track) || !positive(tas) ||
        !nonnegative(wind) || !Number.isFinite(from)) return null
    var rad=(from-track)*Math.PI/180, cross=wind*Math.sin(rad)
    if (Math.abs(cross)>=tas) return null
    var correction=Math.asin(cross/tas)
    var gs=tas*Math.cos(correction)-wind*Math.cos(rad)
    if (!positive(gs)) return null
    return {distance:distance,track:normalize(track),heading:normalize(track+correction*180/Math.PI),gs:gs,minutes:60*distance/gs}
}
function validProfile(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw) || typeof raw.name !== "string" || !raw.name.trim() || raw.name.length>120) return null
    var p=blankProfile()
    Object.keys(p).forEach(function(k) {
        if (k==="confirmed") return
        if (["name","source","perfSource","perfBasis","cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson","planSource","economySource"].includes(k)) {
            if (typeof raw[k]==="string") p[k]=raw[k].slice(0,["cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson"].includes(k)?24000:1000)
        } else if (raw[k]!==undefined && raw[k]!==null && raw[k]!=="") {
            if (!Number.isFinite(number(raw[k]))) p[k]=""
            else p[k]=number(raw[k])
        }
    })
    p.confirmed=false // never trust an imported approval flag
    return p
}
// Portable, local-only profile documents. Units are the same as the planner.
// A profile from any file is a draft, never an operational approval.
var aircraftProfileFormat = "enroute-aircraft-profiles"
var maxProfileFileChars = 256 * 1024
var maxProfiles = 100
function strictProfile(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
    var p=blankProfile(), keys=Object.keys(raw)
    for (var k of keys) {
        if (!Object.prototype.hasOwnProperty.call(p,k)) return null
        var v=raw[k]
        if (["name","source","perfSource","perfBasis","cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson","planSource","economySource"].includes(k)) {
            if (typeof v!=="string" || v.length>(k==="name"?120:["cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson"].includes(k)?24000:1000)) return null
        } else if (k==="confirmed") {
            if (typeof v!=="boolean") return null
        } else if (v!=="" && !Number.isFinite(number(v))) return null
    }
    if (typeof raw.name!=="string" || !raw.name.trim() || /[\u0000-\u001f\u007f]/.test(raw.name)) return null
    p=validProfile(raw)
    if (!p) return null
    p.name=p.name.trim()
    return p
}
function profileKey(name) { return name.trim().toLowerCase() }
function validateProfileList(list) {
    if (!Array.isArray(list) || !list.length || list.length>maxProfiles) return null
    var result=[], seen=[]
    for (var raw of list) {
        var p=strictProfile(raw)
        if (!p || seen.indexOf(profileKey(p.name))>=0) return null
        seen.push(profileKey(p.name)); result.push(p)
    }
    return result
}
function parseProfileDocument(text, allowLegacy) {
    if (typeof text!=="string" || !text.length || text.length>maxProfileFileChars) return null
    try {
        var value=JSON.parse(text.replace(/^\uFEFF/,""))
        if (value && value.format===aircraftProfileFormat) {
            if (value.version!==1 || Object.keys(value).some(function(k){return ["format","version","profiles"].indexOf(k)<0})) return null
            return validateProfileList(value.profiles)
        }
        // Keep support for older raw clipboard copies, not arbitrary local files.
        return allowLegacy ? validateProfileList([value]) : null
    } catch(e) { return null }
}
function encodeProfileDocument(list) {
    var profiles=validateProfileList(list)
    if (!profiles) return null
    var result=JSON.stringify({format:aircraftProfileFormat,version:1,profiles:profiles},null,2)
    return result.length<=maxProfileFileChars ? result : null
}
// Prepare the entire change first; no partial import and no mutation of the input.
function mergeProfileDocuments(existing, incoming, replace) {
    var checked=validateProfileList(incoming)
    if (!checked || !Array.isArray(existing) || existing.length>maxProfiles) return null
    var next=existing.slice(), index=-1, added=0, replaced=0
    for (var p of checked) {
        var matches=[]
        for (var n=0;n<next.length;n++) if (profileKey(next[n].name)===profileKey(p.name)) matches.push(n)
        if (replace && matches.length>1) return null
        if (replace && matches.length===1) {
            index=matches[0]; next[index]=p; replaced++; continue
        }
        if (next.length>=maxProfiles) return null
        if (matches.length) {
            var base=p.name
            for (var suffix=2;;suffix++) {
                var tag=" ("+suffix+")", candidate=base.slice(0,120-tag.length)+tag
                if (!next.some(function(x){return profileKey(x.name)===profileKey(candidate)})) { p.name=candidate; break }
            }
        }
        index=next.length; next.push(p); added++
    }
    return {profiles:next, index:index, added:added, replaced:replaced}
}
// One authoritative active aircraft: native cruise speed/fuel consumption
// are converted to planning units; the extension contains only other fields.
function fromAircraft(aircraft) {
    var p=blankProfile(), data=aircraft.planningData || {}
    Object.keys(p).forEach(function(k) {
        if (k!=="name" && k!=="tas" && k!=="cruise" && k!=="confirmed" && data[k]!==undefined)
            p[k]=data[k]
    })
    p.name=aircraft.name || "Unbenanntes Luftfahrzeug"
    if (typeof data.model==="string" && data.model.trim()) p.name+=" · "+data.model.trim()
    var speed=aircraft.cruiseSpeed.toKN(), fuel=aircraft.fuelConsumption.toLPH()
    p.tas=Number.isFinite(speed)?speed:""
    p.cruise=Number.isFinite(fuel)?fuel:""
    p.confirmed=data.confirmed===true
    return p
}
// Old settings are retained as a backup. Validate the entire array before saving
// any copies. A caller marks migration complete only following successful writes.
function nativePlanningValuesFit(p) {
    return (p.tas==="" || (p.tas>=10 && p.tas<=400)) &&
           (p.cruise==="" || (p.cruise>=0 && p.cruise<=300))
}
function legacySettingsProfiles(text) {
    if (!text) return []
    try {
        var list=JSON.parse(text)
        if (!Array.isArray(list) || list.length>maxProfiles) return null
        var result=[]
        for (var raw of list) {
            var p=strictProfile(raw)
            if (!p || !nativePlanningValuesFit(p)) return null
            result.push(p)
        }
        return result
    } catch(e) { return null }
}
function migrateLegacyProfiles(text, save) {
    var profiles=legacySettingsProfiles(text)
    if (!profiles) return {ok:false,count:0,error:"Ungültige bisherige Profildaten"}
    var count=0
    for (var p of profiles) {
        var error=save(p)
        if (error) return {ok:false,count:count,error:error}
        count++
    }
    return {ok:true,count:count,error:""}
}
function importAircraftEntries(text, allowLegacy) {
    if (typeof text!=="string" || text.length>maxProfileFileChars) return null
    try {
        var raw=JSON.parse(text.replace(/^\uFEFF/,""))
        var entries
        if (raw && raw.content==="aircraft") entries=[{libraryName:raw.name,aircraft:raw}]
        else if(raw && raw.format==="enroute-aircraft-library" && raw.version===1) entries=raw.aircraft
        if (entries!==undefined) {
            if (!Array.isArray(entries) || !entries.length || entries.length>maxProfiles) return null
            for (var e of entries) if (!e || typeof e.libraryName!=="string" || e.libraryName.length>120 ||
                !e.aircraft || e.aircraft.content!=="aircraft" || typeof e.aircraft.name!=="string" ||
                !e.aircraft.name.trim() || e.aircraft.name.length>120) return null
            return entries
        }
        var profiles=parseProfileDocument(text,allowLegacy)
        return profiles && profiles.every(nativePlanningValuesFit)?profiles.map(function(p){return {libraryName:p.name,legacy:p}}):null
    } catch(e) { return null }
}
function optionalZero(v) { return v === "" || v === undefined || v === null ? 0 : number(v) }
function calculate(p, i, route, vertical, forecastRoute) {
    var r={issues:[], legs:[], fuel:null, tripFuel:NaN, mass:null, cg:null, routeMinutes:NaN, totalMinutes:NaN, landingFuel:NaN}
    function issue(s) { if (r.issues.indexOf(s)<0) r.issues.push(s) }
    var n=function(k){return number(p[k])}, v=function(k){return number(i[k])}
    if (p.name==="D-TEST" || (typeof p.source==="string" && p.source.indexOf("D-TEST:")===0)) issue("D-TEST: ausschließlich Testprofil, nicht für den Flugbetrieb.")
    if (!p.confirmed) issue("Flugzeugprofil nicht mit aktuellen Unterlagen abgeglichen.")
    var tas=n("tas"), from=v("windFrom"), ws=v("windSpeed"), total=0, minutes=0, routeOK=route.length>0
    if (!routeOK) issue("Mindestens zwei Wegpunkte in Enroute anlegen.")
    if (!vertical && !forecastRoute && (!positive(tas) || !nonnegative(ws) || (ws>0 && (!nonnegative(from)||from>=360)))) {
        routeOK=false; issue("TAS und Wind (wahre Richtung 0–359°, Stärke) prüfen.")
    }
    if(vertical){
        routeOK=vertical.ready
        if(routeOK){r.legs=vertical.legs;r.routeMinutes=vertical.minutes;r.distance=vertical.distance;minutes=vertical.minutes}
        else vertical.issues.forEach(issue)
    } else if (forecastRoute) {
        routeOK=forecastRoute.ok===true && Array.isArray(forecastRoute.rows) && forecastRoute.rows.length===route.length
        if(routeOK){
            r.legs=forecastRoute.rows.map((row,index)=>({name:route[index].name,distance:row.distanceNM,track:route[index].track,
                heading:row.heading,gs:row.gs,minutes:row.minutes,altitude:row.altitude}))
            minutes=forecastRoute.minutes;r.routeMinutes=minutes;r.distance=r.legs.reduce((a,l)=>a+l.distance,0)
        } else issue("Windvorhersage für Abflugzeit und alle Streckenabschnitte fehlt.")
    } else if (routeOK) {
        route.forEach(function(l) {
            var leg=windLeg(l.distance,l.track,tas,ws===0?0:from,ws)
            if (!leg) {routeOK=false;issue("Mindestens ein Streckenabschnitt ist mit dem eingegebenen Wind nicht berechenbar.");return}
            leg.name=l.name; r.legs.push(leg); total+=leg.distance; minutes+=leg.minutes
        })
        if (routeOK) {r.routeMinutes=minutes;r.distance=total}
        else r.legs=[]
    }
    var f1=v("fuel1"), c1=n("tank1Capacity"), c2=n("tank2Capacity"), f2=optionalZero(i.fuel2)
    var tanksOK=nonnegative(f1)&&nonnegative(f2)&&nonnegative(c1)&&nonnegative(c2)&&f1<=c1&&f2<=c2
    if (!tanksOK) issue("Tankmengen oder bestätigte ausfliegbare Tankkapazitäten fehlen bzw. sind überschritten.")
    var taxi=n("taxi"), cruise=n("cruise"), climb=n("climb"), desc=n("descent")
    var cm=optionalZero(i.climbMin),dm=optionalZero(i.descMin),am=optionalZero(i.alternateMin),rm=v("reserveMin"),pct=optionalZero(i.extraPct)
    var manualClimb=i.climbFlow!==undefined&&i.climbFlow!=="",manualDesc=i.descFlow!==undefined&&i.descFlow!==""
    if(!vertical){
        if(manualClimb)climb=i.phaseConfirmed===true?v("climbFlow"):NaN
        if(manualDesc)desc=i.phaseConfirmed===true?v("descFlow"):NaN
        if((manualClimb||manualDesc)&&i.phaseConfirmed===true)issue("Bestätigte Planungsannahmen für Flugphasen, keine automatisch bestätigten Handbuchleistungen.")
        if(!nonnegative(cm)||!nonnegative(dm))issue("Flugverbrauch: gültige Steig-/Sinkzeiten eingeben.")
        if(cm>0&&!positive(climb))issue("Flugverbrauch: Steigflugverbrauch (l/h) ergänzen und manuelle Werte bestätigen.")
        if(dm>0&&!positive(desc))issue("Flugverbrauch: Sinkflugverbrauch (l/h) ergänzen und manuelle Werte bestätigen.")
        if(!positive(cruise))issue("Flugverbrauch: Reiseverbrauch aus Profil fehlt.")
        if(i.climbMin===""||i.descMin==="")issue("Reiseflug-Schätzung: nicht eingegebene Steig-/Sinkzeiten sind nicht enthalten.")
    }
    if(!nonnegative(taxi)){issue("Flugverbrauch: Rollverbrauch aus Profil fehlt.");taxi=NaN}
    if(routeOK){
        r.totalMinutes=vertical?minutes:nonnegative(cm)&&nonnegative(dm)?minutes+cm+dm:NaN
        function phaseFuel(name){return Array.isArray(vertical.legs)&&vertical.legs.every(l=>nonnegative(l.fuel)&&["Reise","Steigen","Sinken"].includes(l.phase))?vertical.legs.filter(l=>l.phase===name).reduce((sum,l)=>sum+l.fuel,0):NaN}
        var cruiseFuel=vertical?phaseFuel("Reise"):positive(cruise)?minutes*cruise/60:NaN
        var climbFuel=vertical?phaseFuel("Steigen"):cm===0?0:nonnegative(cm)&&positive(climb)?cm*climb/60:NaN
        var descentFuel=vertical?phaseFuel("Sinken"):dm===0?0:nonnegative(dm)&&positive(desc)?dm*desc/60:NaN
        var trip=vertical?vertical.fuel:cruiseFuel+climbFuel+descentFuel
        if(nonnegative(trip))r.tripFuel=trip;else trip=NaN
        r.landingFuel=tanksOK&&nonnegative(taxi)&&nonnegative(trip)?f1+f2-taxi-trip:NaN
        if(r.landingFuel<0)issue("Kraftstoff reicht rechnerisch nicht bis zum Ziel.")
        var contingency=nonnegative(pct)&&nonnegative(trip)?trip*pct/100:NaN,
            alternate=nonnegative(am)&&positive(cruise)?am*cruise/60:NaN,
            reserve=positive(rm)&&positive(cruise)?rm*cruise/60:NaN
        var required=taxi+trip+contingency+alternate+reserve
        r.fuel={taxi:taxi,cruise:cruiseFuel,climb:climbFuel,descent:descentFuel,trip:trip,contingency:contingency,alternate:alternate,reserve:reserve,
            required:required,landing:r.landingFuel,margin:tanksOK&&Number.isFinite(required)?f1+f2-required:NaN}
        if(!positive(rm)||!nonnegative(pct)||!nonnegative(am))issue("Positive Endreserve und gültige Zuschläge erforderlich; Gesamtbedarf offen.")
        if(tanksOK&&r.fuel.margin<0)issue("Kraftstoffbedarf einschließlich eingegebener Reserven überschreitet Vorrat.")
    }
    var em=n("empty"), mo=n("moment"), density=n("density"), mt=n("maxTakeoff"), ml=n("maxLanding")
    var front=v("front"),rear=optionalZero(i.rear),bag=optionalZero(i.bag)
    var loads=[front,rear,bag], arms=[n("frontArm"),n("rearArm"),n("bagArm")],
        limits=[n("frontMax"),n("rearMax"),n("bagMax")], arm1=n("tank1Arm"),arm2=n("tank2Arm")
    var names=["Vordere Sitzgruppe","Hintere Sitzgruppe","Gepäck"]
    var loadOK=positive(em)&&Number.isFinite(mo)&&positive(density)&&positive(mt)&&positive(ml)&&tanksOK
    for (var k=0;k<3;k++) {
        if (!nonnegative(loads[k])||(loads[k]>0&&!Number.isFinite(arms[k]))) loadOK=false
        if (loads[k]>0&&!nonnegative(limits[k])) issue(names[k]+": zulässige Stationslast fehlt.")
        if (nonnegative(limits[k])&&loads[k]>limits[k]) issue(names[k]+": Stationslast überschritten.")
    }
    if (nonnegative(n("frontMin"))&&front<n("frontMin")) issue("Mindestlast am vorderen Sitz unterschritten.")
    if (!Number.isFinite(n("frontMin"))) issue("Mindestlast vorne nicht dokumentiert.")
    if ((f1>0&&!Number.isFinite(arm1))||(f2>0&&!Number.isFinite(arm2))) loadOK=false
    if (f1>0&&f2>0&&Number(i.burnOrder)!==1&&Number(i.burnOrder)!==2) {loadOK=false;issue("Tankverbrauchsreihenfolge festlegen.")}
    if (!loadOK) {issue("Masse/Schwerpunkt: vollständige Wäge-, Stations- und Tankdaten erforderlich.");return r}
    var dryMass=em, dryMoment=mo
    loads.forEach(function(m,k){dryMass+=m;if(m>0)dryMoment+=m*arms[k]})
    function point(a,b,label) {
        var mass=dryMass+(a+b)*density
        var moment=dryMoment+(a>0?a*density*arm1:0)+(b>0?b*density*arm2:0)
        return {name:label,mass:mass,cg:moment/mass,moment:moment,fuel:a+b}
    }
    function after(burn,label) {
        if (!nonnegative(burn)||burn>f1+f2) return null
        var a=f1,b=f2
        if (Number(i.burnOrder)===2) {var x=Math.min(b,burn); b-=x;a-=burn-x}
        else {var y=Math.min(a,burn);a-=y;b-=burn-y}
        return point(Math.max(0,a),Math.max(0,b),label)
    }
    var ramp=point(f1,f2,"Vor Rollen"), takeoff=after(taxi,"Start"), landing=after(taxi+r.tripFuel,"Ziel-Landung")
    var final=r.fuel?after(taxi+r.fuel.trip+r.fuel.contingency+r.fuel.alternate,"Nach Ausweichflug/Zuschlag"):null
    var emptyFuel=point(0,0,"Ohne ausfliegbaren Kraftstoff")
    if (![ramp,takeoff,landing,final,emptyFuel].filter(function(a){return a!==null}).every(function(a){
        return positive(a.mass)&&Number.isFinite(a.cg)&&Number.isFinite(a.moment)
    })) {issue("Masse/Schwerpunkt außerhalb des Zahlenbereichs.");return r}
    r.mass={ramp:ramp,takeoff:takeoff,landing:landing,final:final,emptyFuel:emptyFuel}
    if (ramp.mass>mt) issue("Beladene Masse vor Rollen über maximaler Abflugmasse (Rampenlimit separat prüfen).")
    if (!takeoff) issue("Startmasse nicht berechenbar: Rollverbrauch prüfen.")
    else if (takeoff.mass>mt) issue("Maximale Abflugmasse überschritten.")
    if (!landing) issue(Number.isFinite(r.tripFuel)&&nonnegative(taxi)?"Landemasse nicht berechenbar: Kraftstoffvorrat reicht nicht.":"Landemasse offen: fehlende Kraftstoff-Teildaten ergänzen.")
    else if (landing.mass>ml) issue("Maximale Landemasse überschritten.")
    if (final&&final.mass>ml) issue("Maximale Landemasse nach Ausweichflug überschritten.")
    // CG limits: piecewise-linear forward/aft limits in MASS/CG coordinates.
    // The true fuel trajectory is linear in mass/moment, not in mass/CG.
    // Test endpoints, mass breakpoints and the interior vertex of each
    // quadratic inequality, so an unsafe intermediate state is not missed.
    var envelope=parseEnvelope(p.cgEnvelopeJson)
    if(p.cgEnvelopeJson && !envelope){issue("Schwerpunktgrenzen: ungültiges individuelles Diagramm.");return r}
    if(!envelope){
        var min=n("minMass"),knee=n("knee"),fl=n("frontLow"),fh=n("frontHigh"),al=n("aftLow"),ah=n("aftHigh")
        if(!nonnegative(min)||!nonnegative(knee)||knee<min||knee>=mt||![fl,fh,al,ah].every(Number.isFinite)||fl>al||fh>ah){
            issue("Vollständige bestätigte Schwerpunktgrenzen fehlen (keine Freigabe).");return r
        }
        envelope=[{mass:min,front:fl,aft:al}]
        if(knee>min)envelope.push({mass:knee,front:fl,aft:al})
        envelope.push({mass:mt,front:fh,aft:ah})
    }
    var min=envelope[0].mass,max=envelope[envelope.length-1].mass
    function bounds(m) {
        if(m<=min)return [envelope[0].front,envelope[0].aft]
        for(var j=1;j<envelope.length;j++){
            var a=envelope[j-1],b=envelope[j]
            if(m<=b.mass){var t=(m-a.mass)/(b.mass-a.mass);return [a.front+(b.front-a.front)*t,a.aft+(b.aft-a.aft)*t]}
        }
        var end=envelope[envelope.length-1];return [end.front,end.aft]
    }
    var split=point(Number(i.burnOrder)===2?f1:0,Number(i.burnOrder)===2?0:f2,"Tankwechsel")
    var pts=[ramp,split,emptyFuel].filter(function(a){return Number.isFinite(a.cg)})
    var out=false
    function check(a,b) {
        if (a.mass>Math.min(mt,max)||b.mass<min) out=true
        if (a.mass===b.mass) return
        var slope=(a.moment-b.moment)/(a.mass-b.mass), intercept=a.moment-slope*a.mass
        var cuts=[b.mass].concat(envelope.map(e=>e.mass).filter(m=>m>b.mass&&m<a.mass),[a.mass])
        for(var j=1;j<cuts.length;j++){
            var lo=cuts[j-1],hi=cuts[j]
            for(var side=0;side<2;side++){
                var l=bounds(lo)[side],h=bounds(hi)[side],g=(h-l)/(hi-lo),q=l-g*lo
                var candidates=[lo,hi]
                if(g!==0){var vertex=(slope-q)/(2*g);if(vertex>lo&&vertex<hi)candidates.push(vertex)}
                candidates.forEach(function(m){
                    var diff=slope*m+intercept-m*bounds(m)[side]
                    if((side===0&&diff < -1e-8)||(side===1&&diff > 1e-8))out=true
                })
            }
        }
    }
    for(var j=1;j<pts.length;j++)check(pts[j-1],pts[j])
    var bd=bounds(ramp.mass);if(ramp.mass<min||ramp.mass>Math.min(mt,max)||ramp.cg<bd[0]||ramp.cg>bd[1])out=true
    r.cg={min:min,max:max,knee:envelope.length>2?envelope[1].mass:min,fl:envelope[0].front,fh:envelope[envelope.length-1].front,
        al:envelope[0].aft,ah:envelope[envelope.length-1].aft,envelope:envelope,trajectory:pts,out:out}
    if(out)issue("Masse/Schwerpunkt entlang der gesamten Tankentleerung außerhalb eingegebener Grenzen.")
    return r
}

// Local planning preferences, not aircraft documents, route data or approvals.
// Each new plan starts with fresh weather, and all reused load values are drafts.
var generalPlanKeys = ["front","alternateMin","reserveMin","extraPct"]
var aircraftLoadKeys = ["rear","bag","fuel1","fuel2","burnOrder"]
var planLoadKeys = generalPlanKeys.concat(aircraftLoadKeys)
function emptyPlanningInputs() {
    var p=blankPlan()
    Object.keys(p).forEach(function(k){p[k]=k==="burnOrder"?0:k==="phaseConfirmed"?false:""})
    return p
}
function blankRemembered() { return {version:1, general:{}, aircraft:[]} }
function rememberedValue(value, key) {
    if(key==="burnOrder") { var order=number(value); return [0,1,2].includes(order)?order:0 }
    var n=number(value)
    if(!Number.isFinite(n) || (key!=="cruiseHeight" && n<0)) return ""
    return n
}
function parseRemembered(raw) {
    if(typeof raw!=="string" || raw.length>262144) return null
    if(!raw) return blankRemembered()
    try {
        var input=JSON.parse(raw)
        if(!input || input.version!==1 || !input.general || !Array.isArray(input.aircraft)) return null
        var result=blankRemembered()
        generalPlanKeys.concat(["cruiseHeight"]).forEach(function(k){result.general[k]=rememberedValue(input.general[k],k)})
        for(var item of input.aircraft.slice(0,20)) {
            if(!item || typeof item.key!=="string" || item.key.length>8192 || !item.key || !item.load) continue
            if(result.aircraft.some(function(a){return a.key===item.key})) continue
            var clean={key:item.key,load:{},safety:["","",""]}
            aircraftLoadKeys.forEach(function(k){clean.load[k]=rememberedValue(item.load[k],k)})
            for(var i=0;i<3;i++) clean.safety[i]=rememberedValue(Array.isArray(item.safety)?item.safety[i]:"","safety")
            result.aircraft.push(clean)
        }
        return result
    } catch(e) { return null }
}
function rememberPlan(previous,key,plan,cruiseHeight,safety) {
    var result=copy(previous || blankRemembered())
    generalPlanKeys.forEach(function(k){result.general[k]=rememberedValue(plan[k],k)})
    result.general.cruiseHeight=rememberedValue(cruiseHeight,"cruiseHeight")
    if(typeof key!=="string" || !key || key.length>8192) return result
    var record={key:key,load:{},safety:["","",""]}
    aircraftLoadKeys.forEach(function(k){record.load[k]=rememberedValue(plan[k],k)})
    for(var i=0;i<3;i++) record.safety[i]=rememberedValue(safety && safety[i],"safety")
    result.aircraft=[record].concat(result.aircraft.filter(function(a){return a.key!==key})).slice(0,20)
    return result
}
function restorePlan(remembered,key) {
    var source=remembered || blankRemembered(), plan=emptyPlanningInputs()
    generalPlanKeys.forEach(function(k){plan[k]=rememberedValue(source.general[k],k)})
    var record=source.aircraft.find(function(a){return a.key===key})
    if(record) aircraftLoadKeys.forEach(function(k){plan[k]=rememberedValue(record.load[k],k)})
    return {plan:plan, cruiseHeight:rememberedValue(source.general.cruiseHeight,"cruiseHeight"),
        safety:record?record.safety.slice():["","",""], confirmed:false}
}
function migrateRemembered(raw,oldKey,currentKey) {
    var source=blankRemembered()
    if(!raw || typeof raw!=="string" || raw.length>262144) return source
    try {
        var old=JSON.parse(raw)
        if(!old || typeof old!=="object" || Array.isArray(old)) return source
        // Aircraft-specific fuel/bag/passenger values must not cross aircraft.
        return rememberPlan(source,typeof oldKey==="string"&&oldKey?oldKey:"",old,"",[])
    } catch(e){ return source }
}
function resetPlanningSection(plan,section) {
    var result=copy(plan), empty=emptyPlanningInputs()
    var keys=section==="load"?planLoadKeys:section==="route"?["windFrom","windSpeed","climbMin","descMin","climbFlow","descFlow","phaseConfirmed"]:[]
    keys.forEach(function(k){result[k]=empty[k]})
    return result
}


// Optional AFM envelope points: increasing mass kg and CG metres behind the
// same datum, never inferred from the weighing report.
function parseEnvelope(raw) {
    if(!raw)return null
    try {
        var rows=typeof raw==="string"?JSON.parse(raw):raw
        if(!Array.isArray(rows)||rows.length<2||rows.length>64)return null
        var prev=-Infinity
        for(var row of rows){
            if(!row||!positive(row.mass)||!Number.isFinite(row.front)||!Number.isFinite(row.aft)||
                row.mass<=prev||row.front>row.aft)return null
            prev=row.mass
        }
        return rows
    }catch(e){return null}
}
// Enroute GeoJSON RWY is a human-readable description (comma or bullet
// separators). Geometry never implies TORA, TODA, ASDA or LDA.
function runwayChoices(description, orientation) {
    var rows=[], byId={}
    function get(id){
        id=id.toUpperCase()
        if(!byId[id]){byId[id]={id:id};rows.push(byId[id])}
        return byId[id]
    }
    function merge(row,key,value){
        if(row[key]===undefined)row[key]=value
        else if(row[key]!==value)row[key]=null // conflicting records are unknown
    }
    function delta(a,b){return Math.abs(normalize(a-b+180)-180)}
    function nominal(id){return normalize(Number(id.slice(0,2))*10)}
    function reciprocal(id){
        var n=(Number(id.slice(0,2))+17)%36+1
        return String(n).padStart(2,"0")+(id[2]==="L"?"R":id[2]==="R"?"L":id[2]||"")
    }
    for(var raw of description||[]){
        if(typeof raw!=="string"||!/^RWY\s/i.test(raw))continue
        var current=null
        for(var line of raw.replace(/^RWY\s+/i,"").split(/<br\s*\/?\s*>|\n|;/i)){
            var id=line.match(/^\s*(?:RWY\s*)?(0[1-9]|[12][0-9]|3[0-6])([LCR]?)\b/i)
            if(id){
                current=get(id[1]+id[2])
                var pair=line.slice(id[0].length).match(/^\s*[/–-]\s*(0[1-9]|[12][0-9]|3[0-6])([LCR]?)\b/i)
                var physical=[current]
                if(pair)physical.push(get(pair[1]+pair[2]))
                var dim=line.match(/\b(\d{1,5}(?:[.,]\d+)?)\s*[x×]\s*(\d{1,4}(?:[.,]\d+)?)\s*m\b/i)
                var surface=line.match(/\b(ASPH(?:ALT)?|CONC(?:RETE)?|GRASS|GRAS|TAR|SAND|WATER|BRICK|MACAM|STONE|CORAL|CLAY|LATERITE|GRAVEL|EARTH|ICE|SNOW|RUBBER|METAL|STEEL|WOOD)\b/i)
                var restricted=/\b(?:closed|gesperrt|unsafe condition|poor condition|deformed)\b/i.test(line)
                for(var row of physical){
                    if(dim&&positive(number(dim[1]))&&positive(number(dim[2]))){
                        merge(row,"length",number(dim[1]));merge(row,"width",number(dim[2]))
                    }
                    if(surface)merge(row,"surface",surface[1].toUpperCase())
                    if(restricted)row.restricted=true
                }
                // Bare heading in RWY is not necessarily true north: the
                // upstream converter separately corrects ORI for variation.
                // Only explicitly true direction may be used for other strips.
                var heading=line.match(/\b(\d{1,3}(?:[.,]\d+)?)\s*°\s*(?:T\b|true\b|wahr\b)/i)
                if(heading&&number(heading[1])<=360&&delta(number(heading[1]),nominal(current.id))<45){
                    merge(current,"heading",normalize(number(heading[1])))
                    if(pair&&reciprocal(current.id)===physical[1].id)
                        merge(physical[1],"heading",normalize(number(heading[1])+180))
                }
                if(pair)current=null // shared physical row: no per-direction declared distances
            }
            if(!current)continue
            for(var key of ["TORA","TODA","LDA","ASDA"]){
                var match=line.match(new RegExp("\\b"+key+"\\s*[:=]?\\s*(\\d{1,5})\\s*m\\b","i"))
                if(match&&Number(match[1])>0)merge(current,key.toLowerCase(),Number(match[1]))
            }
        }
    }
    // ORI represents the preferred runway only. Use it when the dataset
    // identifies exactly one physical axis, never for a different runway.
    if(Number.isFinite(orientation)&&orientation>=0&&orientation<=360&&rows.length>0&&
        rows.length<=2&&(rows.length===1||reciprocal(rows[0].id)===rows[1].id)){
        for(var row of rows){
            var h=normalize(orientation), opposite=normalize(h+180)
            if(delta(opposite,nominal(row.id))<delta(h,nominal(row.id)))h=opposite
            if(delta(h,nominal(row.id))<45&&row.heading===undefined)row.heading=h
        }
    }
    return rows
}
function declaredRunways(description) {
    return runwayChoices(description).filter(r=>r.tora||r.toda||r.lda)
}
function metarFields(raw){
    var t=String(raw||"").match(/(?:^|\s)(M?\d{2})\/(?:M?\d{2}|\/\/)(?=\s|$)/)
    var w=String(raw||"").match(/(?:^|\s)(\d{3}|VRB)(\d{2,3})(?:G(\d{2,3}))?(KT|MPS)(?=\s|$)/)
    var out={}
    if(t)out.temp=t[1][0]==="M"?-Number(t[1].slice(1)):Number(t[1])
    if(w&&w[1]!=="VRB"){
        var factor=w[4]==="MPS"?1.943844492:1
        out.windFrom=Number(w[1])%360;out.wind=Number(w[2])*factor
        out.gust=Number(w[3]||w[2])*factor
    }
    return out
}

function validRunwayTable(raw) {
    try {
        var rows=JSON.parse(raw)
        return Array.isArray(rows)&&rows.length>0&&rows.length<=250&&rows.every(r=>
            r&&["takeoff","landing","alternate"].includes(r.stage)&&positive(r.mass)&&
            ["height","temp","head","surface","slope","roll","total"].every(k=>Number.isFinite(r[k]))&&
            [1,2].includes(r.surface)&&positive(r.roll)&&r.total>=r.roll&&
            (r.reference===undefined||typeof r.reference==="boolean")&&
            typeof r.source==="string"&&r.source.trim()&&r.source.length<=500)
    }catch(e){return false}
}
function selectRunwayPoint(raw,stage,conditions) {
    if(!validRunwayTable(raw))return null
    var candidates=JSON.parse(raw).filter(r=>r.stage===stage || (stage==="alternate"&&r.stage==="landing"))
    var keys=["mass","height","temp","head","surface","slope"]
    if(!keys.every(k=>Number.isFinite(conditions[k]))||!positive(conditions.mass))return null
    var exact=candidates.filter(r=>keys.every(k=>Math.abs(r[k]-conditions[k])<1e-6))
    if(exact.length)return exact.length===1?exact[0]:null
    // Opt-in published maximum-mass takeoff grid, unchanged distances.
    // No interpolation, extrapolation or correction for other conditions.
    // Only select the next higher altitude/temperature and lower headwind
    // when the profile explicitly marks the grid as suitable for this rule.
    if(stage!=="takeoff"||!positive(conditions.referenceMass)||!positive(conditions.minMass)||
        conditions.mass<conditions.minMass||conditions.mass>conditions.referenceMass||
        conditions.surface!==1||conditions.slope!==0)return null
    var grid=candidates.filter(r=>r.reference===true&&r.mass===conditions.referenceMass&&r.surface===1&&r.slope===0)
    if(!grid.length)return null
    function axis(k,up){
        var values=grid.map(r=>r[k]).sort((a,b)=>a-b), x=conditions[k]
        if(x<values[0]-1e-6||x>values[values.length-1]+1e-6)return NaN
        if(up)return values.find(v=>v>=x-1e-6)
        return values.reverse().find(v=>v<=x+1e-6)
    }
    var h=axis("height",true),t=axis("temp",true),w=axis("head",false)
    var selected=grid.filter(r=>r.height===h&&r.temp===t&&r.head===w)
    if(selected.length!==1)return null
    // Refuse incomplete or contradictory grids; do not assume monotonicity.
    var hs=[...new Set(grid.map(r=>r.height))],ts=[...new Set(grid.map(r=>r.temp))],ws=[...new Set(grid.map(r=>r.head))]
    if(grid.length!==hs.length*ts.length*ws.length||
        hs.some(h=>ts.some(t=>ws.some(w=>grid.filter(r=>r.height===h&&r.temp===t&&r.head===w).length!==1))))return null
    if(grid.some(a=>grid.some(b=>a.height<=b.height&&a.temp<=b.temp&&a.head>=b.head&&(a.roll>b.roll||a.total>b.total))))return null
    var r=selected[0]
    return Object.assign({},r,{source:r.source+" | Tabellenreferenz unverändert: "+r.mass+" kg, "+r.height+" m Druckhöhe, "+r.temp+" °C, "+r.head+" kt Gegenwind. Keine Verkürzung bei geringerer Masse; Anwendbarkeit prüfen."})
}

// Preserve the pre-extension preference identity when optional new fields are added.
function aircraftPreferenceKey(p) {
    var legacy={}
    for(var k of Object.keys(blankProfile())){
        legacy[k]=p[k]
        if(k==="confirmed")break
    }
    return JSON.stringify(legacy)
}

// Prepared chart geometry in plain ECMAScript, no flatMap/QML-specific math.
function cgChartGeometry(result, keys) {
    if(!result||!result.cg||!result.mass)return null
    var env=result.cg.envelope, points=[], trajectory=[], xs=[], ys=[], poly=[]
    if(!Array.isArray(env)||env.length<2)return null
    for(var j=0;j<env.length;j++){
        var row=env[j]
        if(![row.mass,row.front,row.aft].every(Number.isFinite))return null
        xs.push(row.front,row.aft);ys.push(row.mass);poly.push({cg:row.front,mass:row.mass})
    }
    for(var j=env.length-1;j>=0;j--)poly.push({cg:env[j].aft,mass:env[j].mass})
    for(var j=0;j<keys.length;j++){
        var p=result.mass[keys[j]]
        if(p&&Number.isFinite(p.cg)&&positive(p.mass)){
            xs.push(p.cg);ys.push(p.mass);points.push({cg:p.cg,mass:p.mass,index:j+1,name:p.name,fuel:p.fuel})
        }
    }
    var tr=result.cg.trajectory||[]
    for(var k=1;k<tr.length;k++){
        var a=tr[k-1],b=tr[k]
        for(var j=0;j<=24;j++){
            var f=j/24,m=a.mass+(b.mass-a.mass)*f,c=(a.moment+(b.moment-a.moment)*f)/m
            if(!positive(m)||!Number.isFinite(c))return null
            xs.push(c);ys.push(m);trajectory.push({cg:c,mass:m})
        }
    }
    var x0=Math.min.apply(null,xs),x1=Math.max.apply(null,xs),y0=Math.min.apply(null,ys),y1=Math.max.apply(null,ys)
    var dx=Math.max(.01,x1-x0),dy=Math.max(1,y1-y0)
    function axis(lo,hi,span,base){
        var step=base
        while(span/step>7)step*=2
        return {lo:Math.floor((lo-span*.08)/step)*step,hi:Math.ceil((hi+span*.08)/step)*step,step:step}
    }
    var ax=axis(x0,x1,dx,.025),ay=axis(y0,y1,dy,50)
    return {xmin:ax.lo,xmax:ax.hi,ymin:ay.lo,ymax:ay.hi,xstep:ax.step,ystep:ay.step,
        polygon:poly,points:points,trajectory:trajectory,out:result.cg.out}
}



// Planning defaults are intentionally separate from AFM performance and never
// confer approval. Confirm per flight; do not overwrite explicit inputs.
function planningDefaults(profile, input) {
    var p=Object.assign({},input), source=profile.planSource
    if(typeof source!=="string"||!source.trim())return p
    var names={climbMin:"planClimbMin",descMin:"planDescMin",climbFlow:"planClimbFlow",descFlow:"planDescFlow",reserveMin:"planReserveMin"}
    var phaseChanged=false
    for(var k of Object.keys(names)){
        var v=number(profile[names[k]])
        if((p[k]===""||p[k]===undefined)&&positive(v)){p[k]=v;if(k!=="reserveMin")phaseChanged=true}
    }
    if(phaseChanged)p.phaseConfirmed=false
    return p
}
// Source rows are for display only, even before flight-specific inputs exist.
function runwayReferenceRows(raw,stage) {
    if(!validRunwayTable(raw))return []
    return JSON.parse(raw).filter(r=>r.stage===stage||(stage==="alternate"&&r.stage==="landing"))
}
function tableReference(raw,stage,conditions) {
    var result={available:false,match:null,baseline:null,reasons:[],rows:[]}
    if(!validRunwayTable(raw)){result.reasons.push("Keine gültige Leistungstabelle im Profil.");return result}
    var rows=runwayReferenceRows(raw,stage)
    result.rows=rows
    if(!rows.length){result.reasons.push("Für diese Flugphase enthält das Profil keine Tabelle.");return result}
    result.available=true
    var c=conditions
    if(!positive(c.mass))result.reasons.push("Masse fehlt.")
    if(!Number.isFinite(c.height))result.reasons.push("Druckhöhe fehlt.")
    if(!Number.isFinite(c.temp))result.reasons.push("Lokale Temperatur fehlt.")
    if(!Number.isFinite(c.head))result.reasons.push("Bestätigter Pistenwind fehlt.")
    if(c.head<0)result.reasons.push("Rückenwindkorrektur nicht hinterlegt.")
    if(c.cross>1e-8)result.reasons.push("Seitenwindkorrektur nicht hinterlegt.")
    if(c.gustDifferent)result.reasons.push("Böenkorrektur nicht hinterlegt.")
    if(c.surface!==1)result.reasons.push(c.surface===2?"Graskorrektur für Roll- und Hindernisstrecke prüfen.":"Pistenbelag/Zustand bestätigen.")
    if(c.slope!==0)result.reasons.push("Gefälle fehlt oder Korrektur nicht hinterlegt.")
    if(!result.reasons.length)result.match=selectRunwayPoint(raw,stage,c)
    if(!result.match&&!result.reasons.length)result.reasons.push("Außerhalb der dokumentierten Tabellenbedingungen.")
    // Show an explicitly hypothetical level asphalt reference, never use it
    // as corrected distances when the actual conditions differ.
    if(stage==="takeoff")result.baseline=selectRunwayPoint(raw,stage,Object.assign({},c,{surface:1,slope:0,head:Number.isFinite(c.head)&&c.head>=0&&!c.gustDifferent&&!(c.cross>1e-8)?c.head:0}))
    return result
}
function grassRollReference(base,minimum) {
    return base&&positive(base.roll)&&positive(number(minimum))?base.roll*(1+number(minimum)/100):NaN
}
