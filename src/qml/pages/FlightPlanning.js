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
        tas:"", cruise:"", climb:"", descent:"", taxi:"", confirmed:false }
}
function profile(data) { return Object.assign(blankProfile(), data) }
function blankPlan() {
    return {front:"",rear:"0",bag:"0",fuel1:"",fuel2:"0",windFrom:"",windSpeed:"",
        climbMin:"",descMin:"",alternateMin:"",reserveMin:"",extraPct:"",burnOrder:0}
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
        if (k==="name" || k==="source") {
            if (typeof raw[k]==="string") p[k]=raw[k].slice(0,1000)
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
        if (k==="name" || k==="source") {
            if (typeof v!=="string" || v.length>(k==="name"?120:1000)) return null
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
function calculate(p, i, route, vertical) {
    var r={issues:[], legs:[], fuel:null, mass:null, cg:null, routeMinutes:NaN}
    function issue(s) { if (r.issues.indexOf(s)<0) r.issues.push(s) }
    var n=function(k){return number(p[k])}, v=function(k){return number(i[k])}
    if (p.name==="D-TEST" || (typeof p.source==="string" && p.source.indexOf("D-TEST:")===0)) issue("D-TEST: ausschließlich Testprofil, nicht für den Flugbetrieb.")
    if (!p.confirmed) issue("Flugzeugprofil nicht mit aktuellen Unterlagen abgeglichen.")
    var tas=n("tas"), from=v("windFrom"), ws=v("windSpeed"), total=0, minutes=0, routeOK=route.length>0
    if (!routeOK) issue("Mindestens zwei Wegpunkte in Enroute anlegen.")
    if (!vertical && (!positive(tas) || !nonnegative(ws) || (ws>0 && (!nonnegative(from)||from>=360)))) {
        routeOK=false; issue("TAS und Wind (wahre Richtung 0–359°, Stärke) prüfen.")
    }
    if(vertical){
        routeOK=vertical.ready
        if(routeOK){r.legs=vertical.legs;r.routeMinutes=vertical.minutes;r.distance=vertical.distance;minutes=vertical.minutes}
        else vertical.issues.forEach(issue)
    } else if (routeOK) {
        route.forEach(function(l) {
            var leg=windLeg(l.distance,l.track,tas,ws===0?0:from,ws)
            if (!leg) {routeOK=false;issue("Mindestens ein Streckenabschnitt ist mit dem eingegebenen Wind nicht berechenbar.");return}
            leg.name=l.name; r.legs.push(leg); total+=leg.distance; minutes+=leg.minutes
        })
        if (routeOK) {r.routeMinutes=minutes;r.distance=total}
        else r.legs=[]
    }
    var f1=v("fuel1"), f2=v("fuel2"), c1=n("tank1Capacity"), c2=n("tank2Capacity")
    var tanksOK=nonnegative(f1)&&nonnegative(f2)&&nonnegative(c1)&&nonnegative(c2)&&f1<=c1&&f2<=c2
    if (!tanksOK) issue("Tankmengen oder bestätigte ausfliegbare Tankkapazitäten fehlen bzw. sind überschritten.")
    var taxi=n("taxi"), cruise=n("cruise"), climb=n("climb"), desc=n("descent")
    var cm=v("climbMin"), dm=v("descMin"), am=v("alternateMin"), rm=v("reserveMin"), pct=v("extraPct")
    var phaseOK=nonnegative(taxi)&&positive(cruise)&&nonnegative(cm)&&nonnegative(dm)&&
        (cm===0||positive(climb))&&(dm===0||positive(desc))&&nonnegative(am)&&positive(rm)&&nonnegative(pct)
    if (!phaseOK) issue("Verbräuche, Phasendauern, Zuschlag und positive Endreserve vollständig eingeben.")
    if (routeOK&&phaseOK) {
        var trip=vertical?vertical.fuel:minutes*cruise/60+(cm===0?0:cm*climb/60)+(dm===0?0:dm*desc/60)
        var contingency=trip*pct/100, alternate=am*cruise/60, reserve=rm*cruise/60
        var required=taxi+trip+contingency+alternate+reserve
        if ([trip,contingency,alternate,reserve,required].every(Number.isFinite)) {
            r.fuel={taxi:taxi,trip:trip,contingency:contingency,alternate:alternate,reserve:reserve,required:required,
                landing:tanksOK?f1+f2-taxi-trip:NaN,margin:tanksOK?f1+f2-required:NaN}
            if (tanksOK&&r.fuel.margin<0) issue("Kraftstoffbedarf einschließlich eingegebener Reserven überschreitet Vorrat.")
        } else issue("Kraftstoffberechnung außerhalb des Zahlenbereichs.")
    }
    var em=n("empty"), mo=n("moment"), density=n("density"), mt=n("maxTakeoff"), ml=n("maxLanding")
    var front=v("front"),rear=v("rear"),bag=v("bag")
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
        return {name:label,mass:mass,cg:moment/mass,moment:moment}
    }
    function after(burn,label) {
        if (!nonnegative(burn)||burn>f1+f2) return null
        var a=f1,b=f2
        if (Number(i.burnOrder)===2) {var x=Math.min(b,burn); b-=x;a-=burn-x}
        else {var y=Math.min(a,burn);a-=y;b-=burn-y}
        return point(Math.max(0,a),Math.max(0,b),label)
    }
    var ramp=point(f1,f2,"Vor Rollen"), takeoff=after(taxi,"Start"), landing=r.fuel?after(taxi+r.fuel.trip,"Ziel-Landung"):null
    var final=r.fuel?after(taxi+r.fuel.trip+r.fuel.contingency+r.fuel.alternate,"Nach Ausweichflug/Zuschlag"):null
    var emptyFuel=point(0,0,"Ohne ausfliegbaren Kraftstoff")
    if (![ramp,takeoff,landing,final,emptyFuel].filter(function(a){return a!==null}).every(function(a){
        return positive(a.mass)&&Number.isFinite(a.cg)&&Number.isFinite(a.moment)
    })) {issue("Masse/Schwerpunkt außerhalb des Zahlenbereichs.");return r}
    r.mass={ramp:ramp,takeoff:takeoff,landing:landing,final:final,emptyFuel:emptyFuel}
    if (ramp.mass>mt) issue("Beladene Masse vor Rollen über maximaler Abflugmasse (Rampenlimit separat prüfen).")
    if (!takeoff) issue("Startmasse nicht berechenbar: Rollverbrauch prüfen.")
    else if (takeoff.mass>mt) issue("Maximale Abflugmasse überschritten.")
    if (!landing) issue("Landemasse nicht berechenbar.")
    else if (landing.mass>ml) issue("Maximale Landemasse überschritten.")
    if (final&&final.mass>ml) issue("Maximale Landemasse nach Ausweichflug überschritten.")
    // CG limits: piecewise-linear forward/aft limits in MASS/CG coordinates.
    // The true fuel trajectory is linear in mass/moment, not in mass/CG.
    // Test endpoints, mass breakpoints and the interior vertex of each
    // quadratic inequality, so an unsafe intermediate state is not missed.
    var min=n("minMass"), knee=n("knee"), fl=n("frontLow"),fh=n("frontHigh"),al=n("aftLow"),ah=n("aftHigh")
    if (!nonnegative(min)||!nonnegative(knee)||knee<min||knee>=mt||
        ![fl,fh,al,ah].every(Number.isFinite)||fl>al||fh>ah) {
        issue("Vollständige bestätigte Schwerpunktgrenzen fehlen (keine Freigabe).");return r
    }
    function bounds(m) {
        var t=m<=knee?0:(m-knee)/(mt-knee)
        return [fl+(fh-fl)*t,al+(ah-al)*t]
    }
    var split=point(Number(i.burnOrder)===2?f1:0,Number(i.burnOrder)===2?0:f2,"Tankwechsel")
    var pts=[ramp,split,emptyFuel].filter(function(a){return Number.isFinite(a.cg)})
    var out=false
    function check(a,b) {
        if (a.mass>mt||b.mass<min) out=true
        if (a.mass===b.mass) return
        var slope=(a.moment-b.moment)/(a.mass-b.mass), intercept=a.moment-slope*a.mass
        var cuts=[b.mass,a.mass];if(knee>b.mass&&knee<a.mass)cuts.splice(1,0,knee)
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
    var bd=bounds(ramp.mass);if(ramp.mass<min||ramp.mass>mt||ramp.cg<bd[0]||ramp.cg>bd[1])out=true
    r.cg={min:min,max:mt,knee:knee,fl:fl,fh:fh,al:al,ah:ah,out:out}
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
    Object.keys(p).forEach(function(k){p[k]=k==="burnOrder"?0:""})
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
    var keys=section==="load"?planLoadKeys:section==="route"?["windFrom","windSpeed","climbMin","descMin"]:[]
    keys.forEach(function(k){result[k]=empty[k]})
    return result
}
