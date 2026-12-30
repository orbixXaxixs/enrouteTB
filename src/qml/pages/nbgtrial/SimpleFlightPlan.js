// Original, independent Enroute NBG experimental calculator.
// No Qt, network, persistent storage, external profiles or implicit data defaults.
// All units are explicit: NM, kt, ft MSL, degrees TRUE, kg, m, litres, UTC seconds.
// This is an unvalidated planning TEST, never a dispatch or navigation clearance.
function num(x) { return typeof x==="number"&&Number.isFinite(x) ? x : null }
function pos(x) { const n=num(x); return n!==null&&n>0?n:null }
function nonneg(x) { const n=num(x);return n!==null&&n>=0?n:null }
function sum(a) { return a.every(x=>num(x)!==null)?num(a.reduce((s,x)=>s+x,0)):null }
function addIssue(target,module,code,text,severity) {
    if(!target.issues.some(x=>x.module===module&&x.code===code&&x.text===text))
        target.issues.push({module:module,code:code,text:text,severity:severity||"unknown"})
}
function deg(x){return ((x%360)+360)%360}
function trackValid(x){return num(x)!==null&&x>=0&&x<360}
function rad(x){return x*Math.PI/180}
function windTriangle(tas,track,wind){
    if(pos(tas)===null||!trackValid(track)||!wind||!trackValid(wind.fromDeg)||nonneg(wind.speedKt)===null)return null
    const a=rad(wind.fromDeg-track), head=wind.speedKt*Math.cos(a),cross=wind.speedKt*Math.sin(a)
    if(Math.abs(cross)>=tas)return null
    const wca=Math.asin(cross/tas),gs=tas*Math.cos(wca)-head
    if(pos(gs)===null)return null
    return {headingTrueDeg:deg(track+wca*180/Math.PI),gsKt:gs,wcaDeg:wca*180/Math.PI}
}
// Optional simple conversion, IAS≈CAS; density ratio must be sourced and
// applicable. Do not silently interpret indicated speed as true airspeed.
function trueSpeed(speed,air){
    if(!speed||pos(speed.kt)===null)return null
    if(speed.basis==="TAS")return speed.kt
    if(speed.basis==="IAS"&&air&&air.valid===true&&pos(air.densityRatio)!==null&&air.densityRatio<=2)
        return speed.kt/Math.sqrt(air.densityRatio)
    return null
}
function windFor(leg,wind,context){
    if(!wind)return null
    let w=null
    if(wind.manualByLeg&&wind.manualByLeg[leg.id])w=wind.manualByLeg[leg.id]
    else if(wind.mode==="stillAir"&&wind.explicit===true)w={fromDeg:0,speedKt:0,source:"Bewusst gewählte Windstille-Annahme"}
    else if(wind.mode==="manual"&&wind.explicit===true)w=wind.manual
    else if(wind.mode==="forecast"&&wind.validated===true&&context&&typeof context.weatherKey==="string"&&context.weatherKey.length>0&&
        wind.weatherKey===context.weatherKey&&num(context.nowEpochSec)!==null&&num(wind.validUntilEpochSec)!==null&&
        context.nowEpochSec<=wind.validUntilEpochSec&&wind.perLeg)w=wind.perLeg[leg.id]
    if(!w||typeof w.source!=="string"||!w.source.trim()||nonneg(w.speedKt)===null||
        (w.speedKt>0&&!trackValid(w.fromDeg)))return null
    // Direction is immaterial for an explicitly known zero wind.
    return {fromDeg:w.speedKt===0?0:w.fromDeg,speedKt:w.speedKt,source:w.source}
}
function validGeometry(legs){
    return Array.isArray(legs)&&legs.length>0&&legs.length<=200&&legs.every(l=>l&&typeof l.id==="string"&&l.id.length>0&&
        pos(l.distanceNM)!==null&&trackValid(l.trackTrueDeg))&&new Set(legs.map(l=>l.id)).size===legs.length
}
function phase(name,leg,startFt,endFt,minutes,distance,perf,wind,air){
    const tas=trueSpeed(perf&&perf.speed,air)
    const v=windTriangle(tas,leg.trackTrueDeg,wind)
    if(!v||nonneg(minutes)===null||nonneg(distance)===null)return null
    const flow=perf?(name==="Sinken"?nonneg(perf.fuelLph):pos(perf.fuelLph)):null
    return {name:name,legId:leg.id,fromFtMSL:startFt,toFtMSL:endFt,distanceNM:distance,minutes:minutes,
        tasKt:tas,gsKt:v.gsKt,headingTrueDeg:v.headingTrueDeg,
        fuelL:flow===null?null:minutes*flow/60,wind:wind}
}
// Analytical planning atmosphere; the caller explicitly supplies QNH and a
// representative OAT. The constant-temperature approximation is for planning
// estimates only, not certified aircraft performance. Never use MSL as DA/PA.
function planningAir(ft,qnh,temp){
    if(num(ft)===null||num(qnh)===null||qnh<800||qnh>1100||num(temp)===null||temp< -80||temp>60)return null
    const pressure=145366.45*(1-Math.pow(qnh/1013.25,1/5.2558797)*(1-ft/145366.45))
    if(pressure< -2000||pressure>30000)return null
    const sigma=Math.pow(1-0.0065*pressure*0.3048/288.15,5.2558797)*288.15/(temp+273.15)
    const density=(1-Math.pow(sigma,1/4.2558797))*288.15/0.0065/0.3048
    return {pressure:pressure,density:density,sigma:sigma}
}
function bounded(x,a,b,y,z){
    if(![x,a,b,y,z].every(v=>num(v)!==null)||b<=a||x<a-1e-7||x>b+1e-7)return null
    return y+(z-y)*Math.max(0,Math.min(1,(x-a)/(b-a)))
}
function modelAir(c,route,h,leg){
    const sample=route.performanceOatByLeg&&route.performanceOatByLeg[leg.id]
    const a=planningAir(h,route.performanceQnh,sample?sample.c:route.performanceOatC)
    return a&&a.pressure<=c.maxHeight+1e-7?a:null
}
// Lower endpoint estimates are explicit opt-in for the native draft planner.
// Use the nearest recorded performance, not a linear extrapolation; keep
// actual atmosphere for CAS/TAS. Never bypass an upper limit.
function referenceHeight(route,actual,low){
    return route.allowLowerReferenceEstimate===true||route.visualClampBelow===true?Math.max(actual,low):actual
}
function cruiseAt(profile,route,leg){
    if(!["curve","nativeCurve"].includes(route.mode))return profile.cruise
    const c=route.mode==="curve"?profile.planningCurve:profile.nativeCurve
    if(!c)return null
    const a=modelAir(c,route,leg.altitudeFtMSL,leg)
    if(!a)return null
    const h=referenceHeight(route,a[c.basis],c.cLow),tas=bounded(h,c.cLow,c.cHigh,c.cTasLow,c.cTasHigh),flow=bounded(h,c.cLow,c.cHigh,c.cFuelLow,c.cFuelHigh)
    return pos(tas)!==null&&pos(flow)!==null?{speed:{basis:"TAS",kt:tas},fuelLph:flow,lowerReferenceUsed:h>a[c.basis]+1e-7}:null
}
function curvedTransition(leg,a,b,profile,wind,route){
    if(a===b)return {ok:true,phase:null}
    const c=route.mode==="curve"?profile.planningCurve:profile.nativeCurve,climb=b>a
    if(!c)return {ok:false,why:"Leistungskurve fehlt"}
    const count=Math.ceil(Math.abs(b-a)/50)
    let minutes=0,dist=0,fuel=0,weightedTas=0,steps=[],lowerReferenceUsed=false
    for(let i=0;i<=count*2;i++){
        const h=a+(b-a)*i/(count*2),air=modelAir(c,route,h,leg)
        if(!air)return {ok:false,why:"Druckhöhe/Temperatur fehlt oder Höhenbereich überschritten"}
        const performanceHeight=referenceHeight(route,air[c.basis],c.sLow)
        if(climb&&performanceHeight>air[c.basis]+1e-7)lowerReferenceUsed=true
        const rate=climb?bounded(performanceHeight,c.sLow,c.sHigh,c.sRateLow,c.sRateHigh):c.dRate
        const flow=climb?bounded(performanceHeight,c.sLow,c.sHigh,c.sFuelLow,c.sFuelHigh):c.dFuel
        const speed=climb?c.climbSpeed:c.descentSpeed
        const tas=speed&&speed.basis==="CAS"?speed.kt/Math.sqrt(air.sigma):speed&&speed.basis==="TAS"?speed.kt:null
        const v=windTriangle(tas,leg.trackTrueDeg,wind)
        if(pos(rate)===null||pos(flow)===null)return {ok:false,why:"Flugphase außerhalb der hinterlegten Leistungskurve"}
        if(!v)return {ok:false,why:"Winddreieck für "+(climb?"Steigen":"Sinken")+" nicht lösbar"}
        if(i%2===1){
            const dt=Math.abs(b-a)/count/rate, nm=dt*v.gsKt/60
            steps.push({fromFtMSL:a+(b-a)*(i-1)/(count*2),toFtMSL:a+(b-a)*(i+1)/(count*2),distanceNM:nm,minutes:dt})
            minutes+=dt;dist+=nm;fuel+=dt*flow/60;weightedTas+=dt*tas
        }
    }
    const tas=weightedTas/minutes,v=windTriangle(tas,leg.trackTrueDeg,wind)
    return {ok:true,phase:{name:climb?"Steigen":"Sinken",legId:leg.id,fromFtMSL:a,toFtMSL:b,distanceNM:dist,minutes:minutes,
        tasKt:tas,gsKt:dist*60/minutes,headingTrueDeg:v?v.headingTrueDeg:null,fuelL:fuel,wind:wind,steps:steps,lowerReferenceUsed:lowerReferenceUsed}}
}
function transitionPhase(leg,a,b,profile,wind,route){
    if(["curve","nativeCurve"].includes(route.mode))return curvedTransition(leg,a,b,profile,wind,route)
    if(a===b)return {ok:true,phase:null}
    const climb=b>a, p=climb?profile.climb:profile.descent
    if(!p||pos(p.rateFtMin)===null)return {ok:false,why:climb?"Steigrate fehlt":"Sinkrate fehlt"}
    const tas=trueSpeed(p.speed,leg.air),v=windTriangle(tas,leg.trackTrueDeg,wind)
    if(!v)return {ok:false,why:climb?"Steigfluggeschwindigkeit/Wind nicht berechenbar":"Sinkfluggeschwindigkeit/Wind nicht berechenbar"}
    const minutes=Math.abs(b-a)/p.rateFtMin,dist=minutes*v.gsKt/60
    return {ok:true,phase:phase(climb?"Steigen":"Sinken",leg,a,b,minutes,dist,p,wind,leg.air)}
}
// Each leg targets its selected cruise altitude; transitions start at its
// beginning. Destination descent takes place before the end of the last leg.
// If phases do not fit, report it rather than move the constraint or pretend.
function routePlan(route,profile,wind,context,module){
    const r={distanceNM:null,cruiseMinutes:null,cruiseFuelL:null,flightMinutes:null,flightFuelL:null,
        durationKind:"unavailable",legs:[],phases:[],issues:[],lowerReferenceUsed:false}
    const legs=route&&route.legs
    if(!validGeometry(legs)){addIssue(r,module,"geometry","Mindestens zwei gültige Wegpunkte/Streckenabschnitte erforderlich.");return r}
    r.distanceNM=sum(legs.map(l=>l.distanceNM))
    let basic=[],allBasic=true
    for(const l of legs){
        const w=windFor(l,wind,context),cruise=cruiseAt(profile,route,l),tas=trueSpeed(cruise&&cruise.speed,l.air)
        const v=w?windTriangle(tas,l.trackTrueDeg,w):null
        if(!w)addIssue(r,module,"wind","Wind fehlt oder passt nicht zur Planung: "+l.id)
        else if(tas===null)addIssue(r,module,"speed",(["curve","nativeCurve"].includes(route.mode)?"Höhenkurve: QNH, OAT und Höhenbereich prüfen: ":"Geschwindigkeit / Dichtedaten fehlen: ")+l.id)
        else if(!v)addIssue(r,module,"wind-impossible","Winddreieck nicht lösbar: "+l.id,"warning")
        const t=v?60*l.distanceNM/v.gsKt:null
        const f=cruise&&pos(cruise.fuelLph)!==null&&t!==null?t*cruise.fuelLph/60:null
        basic.push({id:l.id,name:l.name||l.id,nm:l.distanceNM,track:l.trackTrueDeg,heading:v?v.headingTrueDeg:null,headingKind:"cruise-estimate-true",
            gs:v?v.gsKt:null,min:t,plannedAltitudeFtMSL:num(l.altitudeFtMSL),cruiseFuelL:f,wind:w,air:l.air||null,cruisePerf:cruise})
        if(t===null)allBasic=false
    }
    r.legs=basic
    if(["curve","nativeCurve"].includes(route.mode)&&route.performanceOatByLeg){
        r.temperatureFallback=legs.map(l=>route.performanceOatByLeg[l.id]).filter(v=>v&&["manual","metar"].includes(v.source)).map(v=>v.source)
        r.temperatureFallback=Array.from(new Set(r.temperatureFallback))
    }
    function markLowerReference(){
        r.lowerReferenceUsed=true
        addIssue(r,module,"lower-reference","Unterhalb der Leistungstabelle: unterster Referenzwert als Schätzung, kein Handbuchnachweis.","warning")
    }
    if(basic.some(l=>l.cruisePerf&&l.cruisePerf.lowerReferenceUsed))markLowerReference()
    if(allBasic){r.cruiseMinutes=sum(basic.map(l=>l.min));r.cruiseFuelL=sum(basic.map(l=>l.cruiseFuelL));r.durationKind="cruise-estimate"}
    if(route.mode==="allowances"){
        const a=profile.phaseAllowance
        if(!allBasic||!a||!a.source||nonneg(a.climbMin)===null||nonneg(a.descentMin)===null||
            (a.climbMin>0&&pos(a.climbFlow)===null)||(a.descentMin>0&&nonneg(a.descentFlow)===null)){
            addIssue(r,module,"phase-allowances","Profil-Zeitpauschalen oder Reisedaten fehlen.");return r
        }
        // FL95-like additive times: departure and approach are extra time,
        // not a fictitious vertical trajectory or a shortening of cruise legs.
        const depFuel=a.climbMin===0?0:a.climbMin*a.climbFlow/60,arrFuel=a.descentMin===0?0:a.descentMin*a.descentFlow/60
        r.legs=basic.map((l,i)=>{
            const first=i===0,last=i===basic.length-1,extra=(first?a.climbMin:0)+(last?a.descentMin:0)
            return Object.assign({},l,{min:l.min+extra,fuelL:l.cruiseFuelL===null?null:l.cruiseFuelL+(first?depFuel:0)+(last?arrFuel:0),
                phaseNames:[...(first?["Abflugpauschale"]:[]),"Reise",...(last?["Anflugpauschale"]:[])]})
        })
        r.flightMinutes=sum(r.legs.map(l=>l.min));r.flightFuelL=sum(r.legs.map(l=>l.fuelL))
        r.durationKind="allowance-estimate"
        if(r.flightFuelL===null)addIssue(r,module,"phase-fuel","Reiseverbrauch fehlt.")
        if(profile.performanceSource)addIssue(r,module,"reference-cruise","Reise-Referenz als Pauschale verwendet; keine bestätigte Höhenkorrektur.")
        r.phaseBreakdown={departureMin:a.climbMin,departureL:depFuel,cruiseMin:r.cruiseMinutes,cruiseL:r.cruiseFuelL,arrivalMin:a.descentMin,arrivalL:arrFuel}
        return r
    }
    if(!route||!["phased","curve","nativeCurve"].includes(route.mode)) {
        addIssue(r,module,"cruise-only","Nur Reisezeit-Schätzung; keine vollständige Flugphasen- oder Kraftstoffplanung.")
        return r
    }
    let previous=num(route.departureElevationFtMSL), target=num(route.arrivalElevationFtMSL)
    if(previous===null||target===null){addIssue(r,module,"elevation","Start-/Zielhöhe fehlt; vollständige Flugphasen offen.");return r}
    if(!allBasic)return r
    // Explicit, reviewed constant phase rates for the actual planned conditions.
    // No implicit height-dependent performance curve. Optional profile ceiling
    // is a bound if documented; it is not an allowed cruise target.
    const maxAlt=pos(profile.maxPlanningAltitudeFtMSL)
    if(maxAlt!==null&&(previous>maxAlt||target>maxAlt||legs.some(l=>num(l.altitudeFtMSL)!==null&&l.altitudeFtMSL>maxAlt))){
        addIssue(r,module,"altitude-limit","Planungshöhe außerhalb dokumentierter Profilgrenze.","warning");return r
    }
    let staged=[],out=[]
    for(let i=0;i<legs.length;i++){
        const l=legs[i], h=num(l.altitudeFtMSL), w=basic[i].wind
        if(h===null){addIssue(r,module,"altitude","Abschnittshöhe fehlt: "+l.id);return r}
        if(route.mode==="phased"&&(previous!==h||(i===legs.length-1&&target!==h))&&profile.phaseConditionsReviewed!==true){
            addIssue(r,module,"phase-conditions","Anwendbarkeit der Steig-/Sinkleistungswerte für diese Planung fehlt.");return r
        }
        const start=transitionPhase(l,previous,h,profile,w,route)
        const end=i===legs.length-1?transitionPhase(l,h,target,profile,w,route):{ok:true,phase:null}
        if(!start.ok||!end.ok){addIssue(r,module,"phase-data",(!start.ok?start.why:end.why)+": "+l.id);return r}
        const d1=start.phase?start.phase.distanceNM:0,d2=end.phase?end.phase.distanceNM:0
        if(d1+d2>l.distanceNM+1e-8){
            addIssue(r,module,"phase-overlap","Steig-/Sinkstrecke passt nicht in Abschnitt: "+l.id+". Höhe oder Route prüfen.","warning");return r
        }
        const dc=Math.max(0,l.distanceNM-d1-d2)
        const entries=[]
        if(start.phase)entries.push(start.phase)
        if(dc>1e-8){
            const cruise=phase("Reise",l,h,h,60*dc/basic[i].gs,dc,basic[i].cruisePerf,w,l.air)
            if(!cruise){addIssue(r,module,"phase-cruise","Reiseflugphase nicht berechenbar: "+l.id);return r}
            // A powered cruise with no verified positive fuel flow is unknown.
            if(!basic[i].cruisePerf||pos(basic[i].cruisePerf.fuelLph)===null)cruise.fuelL=null
            cruise.lowerReferenceUsed=basic[i].cruisePerf.lowerReferenceUsed===true
            entries.push(cruise)
        }
        if(end.phase)entries.push(end.phase)
        if(!entries.length){addIssue(r,module,"phase-empty","Flugphasen fehlen: "+l.id);return r}
        const min=sum(entries.map(p=>p.minutes)),fuel=sum(entries.map(p=>p.fuelL))
        const cruise=entries.find(p=>p.name==="Reise")
        out.push(Object.assign({},basic[i],{min:min,gs:min>0?60*l.distanceNM/min:null,
            heading:cruise?cruise.headingTrueDeg:entries.length===1?entries[0].headingTrueDeg:null,
            headingKind:cruise?"cruise-true":entries.length===1?"phase-true":"multiple-phases",
            fuelL:fuel,phaseNames:entries.map(p=>p.name)}))
        staged=staged.concat(entries);previous=h
    }
    let off=0
    staged=staged.map(p=>{const x=Object.assign({},p,{startNM:off,endNM:off+p.distanceNM});off+=p.distanceNM;return x})
    if(staged.some(p=>p.lowerReferenceUsed))markLowerReference()
    r.phases=staged;r.legs=out;r.flightMinutes=sum(staged.map(p=>p.minutes));r.flightFuelL=sum(staged.map(p=>p.fuelL))
    r.durationKind="phased-estimate"
    if(r.flightFuelL===null)addIssue(r,module,"phase-fuel","Verbrauch einer Flugphase fehlt; Gesamtbedarf offen.")
    return r
}
function tankState(profile,plan,r){
    const tanks=profile.tanks
    if(!Array.isArray(tanks)||!tanks.length||tanks.length>12||new Set(tanks.map(t=>t&&t.id)).size!==tanks.length){
        addIssue(r,"fuel","tanks","Tankdaten fehlen.");return null
    }
    const q=plan&&plan.fuelUsableL
    if(!q||typeof q!=="object"){addIssue(r,"fuel","tank-quantity","Tatsächlich ausfliegbare Kraftstoffmengen eingeben.");return null}
    const rows=[]
    for(const t of tanks){
        if(!t||typeof t.id!=="string"||!t.id||nonneg(t.usableCapacityL)===null||!Object.prototype.hasOwnProperty.call(q,t.id)||nonneg(q[t.id])===null){
            addIssue(r,"fuel","tank-quantity","Tankkapazität/ausfliegbare Menge fehlt.");return null
        }
        if(q[t.id]>t.usableCapacityL){addIssue(r,"fuel","tank-capacity","Eingegebene Menge über Tankkapazität: "+t.id,"warning");return null}
        rows.push({id:t.id,quantityL:q[t.id],armM:num(t.armM)})
    }
    return {rows:rows,totalL:sum(rows.map(t=>t.quantityL))}
}
function fuelPlan(profile,plan,route,alternate,tanks,overrides){
    const r={issues:[],availableL:tanks?tanks.totalL:null,taxiL:nonneg(profile.taxiL),tripL:route.flightFuelL,
        cruiseEstimateL:route.cruiseFuelL,landingAllowanceL:route.durationKind==="allowance-estimate"&&profile.landingAllowanceL===null&&!(overrides&&Object.prototype.hasOwnProperty.call(overrides,"profile.landingAllowanceL"))?0:nonneg(profile.landingAllowanceL),
        contingencyL:null,alternateL:null,holdingL:null,finalReserveL:null,requiredL:null,marginL:null,
        arrivalL:null,afterLandingL:null}
    const f=plan&&plan.fuel||{}
    if(r.taxiL===null)addIssue(r,"fuel","taxi","Roll-/Startpauschale fehlt.")
    if(r.landingAllowanceL===null)addIssue(r,"fuel","landing","Landepauschale fehlt (0 nur ausdrücklich).")
    if(r.tripL===null)addIssue(r,"fuel","trip","Vollständiger Streckenverbrauch fehlt.")
    if(nonneg(f.contingencyPct)===null||f.contingencyPct>100)
        addIssue(r,"fuel","contingency","Verbrauchszuschlag ausdrücklich festlegen.")
    else if(r.tripL!==null)r.contingencyL=r.tripL*f.contingencyPct/100
    if(f.alternateMode==="none")r.alternateL=0
    else if(f.alternateMode==="route"&&alternate&&alternate.flightFuelL!==null)
        r.alternateL=sum([alternate.flightFuelL,nonneg(f.alternateLandingAllowanceL)])
    if(r.alternateL===null)addIssue(r,"fuel","alternate","Ausweichroute und Landepauschale oder ausdrücklich kein Ausweichplan wählen.")
    // Same draft reserve fuel basis as the main planner, unless the
    // user supplies a distinct reserve flow. Never invent a reserve duration.
    const explicitReserve=pos(profile.reserveFuelLph)
    const reserveFlow=explicitReserve!==null?explicitReserve:
        profile.reserveBasis==="selected-cruise"?pos(profile.cruise&&profile.cruise.fuelLph):null
    r.reserveBasis=explicitReserve!==null?"Eingegebener Reserveverbrauch":reserveFlow!==null?"Reiseverbrauch als Reserve-Rechenbasis (Entwurf)":""

    if(nonneg(f.holdingMin)!==null&&(f.holdingMin===0||reserveFlow!==null))
        r.holdingL=f.holdingMin===0?0:f.holdingMin*reserveFlow/60
    else addIssue(r,"fuel","holding","Wartezeit / Verbrauch fehlt.")
    if(pos(f.finalReserveMin)!==null&&reserveFlow!==null)r.finalReserveL=f.finalReserveMin*reserveFlow/60
    else addIssue(r,"fuel","reserve","Endreserve-Zeit und geprüfter Reserveverbrauch fehlen.")
    r.requiredL=sum([r.taxiL,r.tripL,r.landingAllowanceL,r.contingencyL,r.alternateL,r.holdingL,r.finalReserveL])
    if(r.availableL!==null&&r.requiredL!==null){
        r.marginL=r.availableL-r.requiredL
        if(r.marginL<0)addIssue(r,"fuel","shortage","Vorrat unterschreitet den eingegebenen Gesamtbedarf.","warning")
    }
    if(r.availableL!==null&&r.taxiL!==null&&r.tripL!==null){
        r.arrivalL=r.availableL-r.taxiL-r.tripL
        if(r.arrivalL<0)addIssue(r,"fuel","arrival-shortage","Vorrat reicht rechnerisch nicht bis zum Ziel.","warning")
        if(r.landingAllowanceL!==null)r.afterLandingL=r.arrivalL-r.landingAllowanceL
    }
    // Remaining fuel at waypoint is pre-landing, not minimum fuel.
    let remaining=r.availableL!==null&&r.taxiL!==null?r.availableL-r.taxiL:null
    if(["phased-estimate","allowance-estimate"].includes(route.durationKind))for(const l of route.legs){
        remaining=remaining!==null&&num(l.fuelL)!==null?remaining-l.fuelL:null;l.fuelRemainingL=remaining
    }
    return r
}
function validEnvelope(rows){
    return Array.isArray(rows)&&rows.length>=2&&rows.length<=50&&rows.every((r,i)=>r&&pos(r.massKg)!==null&&num(r.forwardM)!==null&&num(r.aftM)!==null&&r.forwardM<=r.aftM&&(!i||r.massKg>rows[i-1].massKg))
}
function limitsAt(env,m){
    if(!validEnvelope(env)||m<env[0].massKg||m>env[env.length-1].massKg)return null
    for(let i=1;i<env.length;i++){
        const a=env[i-1],b=env[i]
        if(m<=b.massKg){const t=(m-a.massKg)/(b.massKg-a.massKg);return {forwardM:a.forwardM+t*(b.forwardM-a.forwardM),aftM:a.aftM+t*(b.aftM-a.aftM)}}
    }
    return null
}
function classifyPoint(env,p){
    if(!p||num(p.cgM)===null||!validEnvelope(env))return "unknown"
    const lim=limitsAt(env,p.massKg)
    if(!lim)return "outside"
    return p.cgM<lim.forwardM-1e-9||p.cgM>lim.aftM+1e-9?"outside":"within-input-limits"
}
// Fuel segments have a linear moment/mass relationship; with linearly
// interpolated arm limits the boundary is quadratic in mass. Check endpoints
// and each interior extremum, not just takeoff and landing points.
function segmentOutside(env,a,b){
    if(!a||!b||num(a.cgM)===null||num(b.cgM)===null||!validEnvelope(env))return null
    if(classifyPoint(env,a)==="outside"||classifyPoint(env,b)==="outside")return true
    if(Math.abs(a.massKg-b.massKg)<1e-10)return false
    const lo=Math.min(a.massKg,b.massKg),hi=Math.max(a.massKg,b.massKg)
    const slope=(a.momentKgM-b.momentKgM)/(a.massKg-b.massKg),intercept=a.momentKgM-slope*a.massKg
    const cuts=[lo].concat(env.map(e=>e.massKg).filter(v=>v>lo&&v<hi),[hi])
    for(let i=1;i<cuts.length;i++){
        const l=cuts[i-1],h=cuts[i],x=limitsAt(env,l),y=limitsAt(env,h)
        if(!x||!y)return true
        for(const key of ["forwardM","aftM"]){
            const g=(y[key]-x[key])/(h-l),q=x[key]-g*l,c=[l,h]
            if(Math.abs(g)>1e-15){const v=(slope-q)/(2*g);if(v>l&&v<h)c.push(v)}
            for(const m of c){
                const d=slope*m+intercept-m*(g*m+q)
                if((key==="forwardM"&&d< -1e-8)||(key==="aftM"&&d>1e-8))return true
            }
        }
    }
    return false
}
function massPlan(profile,plan,fuel,tanks){
    const r={issues:[],ramp:null,takeoff:null,arrival:null,afterLanding:null,zeroFuel:null,trajectory:[],envelope:[],cgPathStatus:"unknown",mode:"mass-only"}
    const wb=profile.weight||{}, loads=plan&&plan.loadsKg
    if(pos(wb.emptyKg)===null||pos(wb.densityKgL)===null||wb.emptyIncludesUnusable!==true||!Array.isArray(wb.stations)||!wb.stations.length||!loads||!tanks){
        addIssue(r,"mass","inputs","Leermasse, Kraftstoffdichte, Definition Leermasse/Tank und Beladung prüfen.");return r
    }
    if(new Set(wb.stations.map(s=>s&&s.id)).size!==wb.stations.length){addIssue(r,"mass","station-id","Stationsdaten mehrdeutig.");return r}
    let dry=wb.emptyKg,moment=num(wb.emptyMomentKgM)
    if(moment===null&&num(wb.emptyCgM)!==null)moment=wb.emptyKg*wb.emptyCgM
    let cg=wb.mode==="standard"&&moment!==null
    r.mode=wb.mode==="standard"?"standard":"mass-only"
    for(const st of wb.stations){
        if(!st||typeof st.id!=="string"||!Object.prototype.hasOwnProperty.call(loads,st.id)||nonneg(loads[st.id])===null){
            addIssue(r,"mass","station-load","Alle Beladungsstationen ausdrücklich ausfüllen.");return r
        }
        const kg=loads[st.id];dry+=kg
        if(nonneg(st.maxKg)!==null&&kg>st.maxKg)addIssue(r,"mass","station-limit","Stationslast überschritten: "+st.id,"warning")
        if(nonneg(st.minKg)!==null&&kg<st.minKg)addIssue(r,"mass","station-min","Stationsmindestlast unterschritten: "+st.id,"warning")
        if(kg>0&&nonneg(st.maxKg)===null)addIssue(r,"mass","station-limit-missing","Stationsgrenze nicht hinterlegt: "+st.id)
        if(kg>0&&num(st.armM)===null)cg=false
        else if(cg&&kg>0)moment+=kg*st.armM
    }
    // Loaded aircraft without usable fuel; independent of tank arms/order.
    const dryCg=cg?moment/dry:null
    r.zeroFuel={massKg:dry,cgM:dryCg,momentKgM:cg?moment:null,fuelUsableL:0,limitStatus:"unknown"}
    if(tanks.rows.some(t=>t.quantityL>0&&t.armM===null))cg=false
    if(r.mode==="standard"&&!cg)addIssue(r,"mass","cg-input","Schwerpunktarme oder Leermoment fehlen; Masse bleibt sichtbar.")
    if(validEnvelope(wb.envelope))r.envelope=wb.envelope
    else if(r.mode==="standard")addIssue(r,"mass","envelope","Gültige Schwerpunktgrenzen fehlen.")
    r.zeroFuel.limitStatus=classifyPoint(r.envelope,r.zeroFuel)
    if(r.zeroFuel.limitStatus==="outside")addIssue(r,"mass","cg-zero-fuel","Referenzpunkt ohne ausfliegbaren Kraftstoff außerhalb eingegebener Grenzen; keine Aussage über den geplanten Flugverlauf.","warning")
    const density=wb.densityKgL
    let active=tanks.rows.filter(t=>t.quantityL>0)
    const sameArm=active.length<=1||active.every(t=>t.armM===active[0].armM)
    const order=Array.isArray(plan.burnOrder)?plan.burnOrder:[]
    const explicit=active.every(t=>order.includes(t.id))&&new Set(order).size===order.length&&order.every(id=>tanks.rows.some(t=>t.id===id))
    const orderKnown=active.length<=1||sameArm||explicit
    const ordered=explicit?order.map(id=>tanks.rows.find(t=>t.id===id)):tanks.rows.slice()
    function amountsAt(burn){
        if(nonneg(burn)===null||burn>tanks.totalL+1e-9)return null
        const row=ordered.map(t=>Object.assign({},t));let remaining=burn
        for(const t of row){const d=Math.min(t.quantityL,remaining);t.quantityL-=d;remaining-=d}
        return row
    }
    function point(burn,label) {
        if(nonneg(burn)===null||burn>tanks.totalL+1e-9)return null
        const mass=dry+(tanks.totalL-burn)*density
        const out={label:label,massKg:mass,cgM:null,momentKgM:null,fuelUsableL:tanks.totalL-burn,limitStatus:"unknown"}
        if(cg&&(burn===0||orderKnown)){
            const a=amountsAt(burn)
            const m=moment+a.reduce((s,t)=>s+(t.quantityL>0?t.quantityL*density*t.armM:0),0)
            out.momentKgM=m;out.cgM=m/mass;out.limitStatus=classifyPoint(r.envelope,out)
        }
        return out
    }
    const taxi=fuel.taxiL,trip=fuel.tripL
    const arrival=taxi!==null&&trip!==null?taxi+trip:null
    const after=arrival!==null&&fuel.landingAllowanceL!==null?arrival+fuel.landingAllowanceL:null
    r.ramp=point(0,"Vor Rollen");r.takeoff=point(taxi,"Start-Schätzung");r.arrival=point(arrival,"Am Ziel vor Landepauschale")
    r.afterLanding=point(after,"Nach Landepauschale")
    if(pos(wb.maxTakeoffKg)===null)addIssue(r,"mass","mtom","Maximale Startmasse fehlt.")
    else {
        if(r.ramp&&r.ramp.massKg>wb.maxTakeoffKg)addIssue(r,"mass","ramp-limit","Masse vor Rollen über hinterlegter Startmassengrenze; Rampenlimit separat prüfen.","warning")
        if(r.takeoff&&r.takeoff.massKg>wb.maxTakeoffKg)addIssue(r,"mass","takeoff-limit","Startmassengrenze überschritten.","warning")
    }
    if(pos(wb.maxLandingKg)===null)addIssue(r,"mass","mlm","Maximale Landemasse fehlt.")
    else if(r.arrival&&r.arrival.massKg>wb.maxLandingKg)addIssue(r,"mass","landing-limit","Zielmasse vor Landepauschale über hinterlegter Landemassengrenze.","warning")
    if(r.mode==="standard"&&!orderKnown)addIssue(r,"mass","fuel-order","Verschiedene Tankarme ohne festgelegte Verbrauchsreihenfolge: nur Anfangsschwerpunkt.")
    if(cg&&validEnvelope(r.envelope)){
        if(classifyPoint(r.envelope,r.ramp)==="outside")addIssue(r,"mass","cg-ramp","Anfangsschwerpunkt außerhalb eingegebener Grenzen.","warning")
        if(orderKnown&&r.arrival){
            const through=after!==null&&r.afterLanding?after:arrival, times=[0,through]
            let b=0
            for(const t of ordered){b+=t.quantityL;if(b>0&&b<through)times.push(b)}
            for(const t of [taxi,arrival])if(t!==null&&t>0&&t<through)times.push(t)
            const cuts=Array.from(new Set(times)).sort((a,b)=>a-b)
            r.trajectory=cuts.map(v=>point(v,"Kraftstoffverlauf"))
            let outside=r.trajectory.some(p=>classifyPoint(r.envelope,p)==="outside")
            for(let i=1;i<r.trajectory.length;i++)if(segmentOutside(r.envelope,r.trajectory[i-1],r.trajectory[i])===true)outside=true
            r.cgPathStatus=outside?"outside":"within-input-limits"
            if(outside)addIssue(r,"mass","cg-path","Schwerpunktverlauf außerhalb eingegebener Grenzen.","warning")
        }
    }
    return r
}
// Only explicitly applicable handbook data; no extrapolated or generic
// grass, wind, slope, density-altitude or weight correction. Independent of
// the declared runway comparison; the required distance stays visible.
function runwayPlan(stage,input,mass,context){
    const r={stage:stage,issues:[],source:"",needRollM:null,needTotalM:null,availableRollM:null,availableTotalM:null,
        rollMarginM:null,totalMarginM:null,comparisonStatus:"incomplete"}
    if(!input||!["takeoff","landing","alternate"].includes(stage)){addIssue(r,"runway","input","Pistendaten fehlen.");return r}
    const ref=input.reference||{},decl=input.declared||{}
    const v2=context&&context.runwayReferenceSchema===2
    const boundReference=!v2||(ref.stage===stage&&typeof ref.runwayId==="string"&&ref.runwayId.trim().length>0&&
        typeof ref.conditions==="string"&&ref.conditions.trim().length>0&&ref.correctedForConditions===true&&
        typeof ref.distanceBasis==="string"&&ref.distanceBasis.trim().length>0)
    const applicable=boundReference&&ref.applicable===true&&context&&typeof context.planKey==="string"&&context.planKey.length>0&&
        ref.planKey===context.planKey&&typeof ref.source==="string"&&ref.source.trim()&&
        pos(ref.massKg)!==null&&mass&&pos(mass.massKg)!==null&&Math.abs(ref.massKg-mass.massKg)<=0.01
    if(!applicable)addIssue(r,"runway","reference","Mit aktueller Masse/Wetter/Piste abgeglichene Handbuchwerte fehlen.")
    else if(nonneg(ref.safetyPct)===null||ref.safetyPct>1000)addIssue(r,"runway","margin","Sicherheitszuschlag ausdrücklich festlegen.")
    else{
        r.source=ref.source
        r.estimateOnly=ref.estimateOnly===true
        if(r.estimateOnly)addIssue(r,"runway","estimated","FL95-Startstreckenschätzung – keine bestätigte Handbuchkorrektur.")
        r.runwayId=ref.runwayId||"";r.conditions=ref.conditions||"";r.distanceBasis=ref.distanceBasis||"";r.referenceMassKg=ref.massKg;r.safetyPct=ref.safetyPct
        if(pos(ref.rollM)!==null)r.needRollM=Math.ceil(ref.rollM*(1+ref.safetyPct/100)-1e-9)
        if(pos(ref.totalM)!==null&&(pos(ref.rollM)===null||ref.totalM>=ref.rollM))r.needTotalM=Math.ceil(ref.totalM*(1+ref.safetyPct/100)-1e-9)
        if(r.needRollM===null)addIssue(r,"runway","roll","Handbuch-Rollstrecke fehlt.")
        if(r.needTotalM===null)addIssue(r,"runway","total","Handbuch-Gesamtstrecke fehlt oder widerspricht Rollstrecke.")
        if(ref.safetyPct===0)addIssue(r,"runway","zero-margin","Kein zusätzlicher Sicherheitszuschlag; Anforderungen separat prüfen.")
    }
    // Declared distances tied to the selected runway and current plan;
    // not inferred from physical runway length. Source required.
    const boundDeclared=!v2||(decl.stage===stage&&typeof decl.runwayId==="string"&&decl.runwayId.trim().length>0&&
        (!applicable||decl.runwayId===ref.runwayId))
    const verified=boundDeclared&&decl.reviewed===true&&context&&typeof context.planKey==="string"&&context.planKey.length>0&&decl.planKey===context.planKey&&
        typeof decl.source==="string"&&decl.source.trim().length>0
    if(verified){
        if(stage==="takeoff"){
            r.availableRollM=pos(decl.toraM);r.availableTotalM=pos(decl.todaM)
            if(r.availableRollM!==null&&r.availableTotalM!==null&&r.availableTotalM<r.availableRollM){
                r.availableTotalM=null;addIssue(r,"runway","declared-order","TODA kleiner als TORA; veröffentlichte Werte prüfen.","warning")
            }
        }else{r.availableRollM=v2?null:pos(decl.ldaM);r.availableTotalM=pos(decl.ldaM)}
    }
    if(((!v2||stage==="takeoff")&&r.availableRollM===null)||r.availableTotalM===null)addIssue(r,"runway","declared","Veröffentlichte TORA/TODA oder LDA nicht vollständig geprüft.")
    if(r.needRollM!==null&&r.availableRollM!==null)r.rollMarginM=r.availableRollM-r.needRollM
    if(r.needTotalM!==null&&r.availableTotalM!==null)r.totalMarginM=r.availableTotalM-r.needTotalM
    if((r.rollMarginM!==null&&r.rollMarginM<0)||(r.totalMarginM!==null&&r.totalMarginM<0)){
        r.comparisonStatus="exceeds";addIssue(r,"runway","length","Errechneter Bedarf überschreitet eine erklärte Strecke.","warning")
    }else if((r.rollMarginM!==null||(v2&&stage==="landing"&&r.needRollM!==null))&&r.totalMarginM!==null)r.comparisonStatus=r.estimateOnly?"estimated-not-clearance":"computed-not-clearance"
    return r
}
// A named cruise setting is a choice, not a suggestion or automatic fallback.
// Compatibility with legacy single-profile inputs is explicit and read-only.
function selectCruiseProfile(profile,plan,result){
    if(!Object.prototype.hasOwnProperty.call(profile,"cruiseProfiles"))
        return {profile:profile,selected:{id:"legacy",label:"Normal (Altprofil)",source:profile.source||""}}
    const rows=profile.cruiseProfiles, id=plan.cruiseProfileId
    const good=Array.isArray(rows)&&rows.length>0&&rows.length<=12&&rows.every(p=>p&&
        typeof p.id==="string"&&p.id.length>0&&typeof p.label==="string"&&p.label.trim())&&
        new Set(rows.map(p=>p.id)).size===rows.length
    const selected=good?rows.find(p=>p.id===id):null
    if(!selected){
        addIssue(result,"profile","cruise-selection","Gültiges Reiseleistungsprofil auswählen; kein automatischer Ersatz.")
        return {profile:Object.assign({},profile,{cruise:null}),selected:null}
    }
    if(selected.reviewed!==true||typeof selected.source!=="string"||!selected.source.trim())
        addIssue(result,"profile","cruise-review","Ausgewähltes Reiseleistungsprofil mit den Unterlagen abgleichen.")
    if(!selected.speed||pos(selected.speed.kt)===null||!["TAS","IAS"].includes(selected.speed.basis))
        addIssue(result,"profile","cruise-speed","Geschwindigkeit im ausgewählten Reiseleistungsprofil fehlt.")
    if(pos(selected.fuelLph)===null)addIssue(result,"profile","cruise-fuel","Verbrauch im ausgewählten Reiseleistungsprofil fehlt.")
    return {profile:Object.assign({},profile,{cruise:{speed:selected.speed,fuelLph:selected.fuelLph}}),
        selected:{id:selected.id,label:selected.label,source:selected.source||"",speed:selected.speed||null,
            fuelLph:num(selected.fuelLph),reviewed:selected.reviewed===true}}
}
function calculate(input){
    const result={testOnly:true,issues:[],route:null,alternate:null,fuel:null,mass:null,runways:{},navlog:[],
        assumptions:["Experimenteller Planungsentwurf; keine Freigabe.","Konstante geprüfte Steig-/Sinkrate je Flugphase; Abschnittswind gilt vereinfachend auch für die vertikale Phase.",
            "Höhenwechsel am Abschnittsbeginn; Ziel-Sinkflug vor Ende des letzten Abschnitts.",
            "Wahre Kurse; IAS nur mit explizit passender Dichtekorrektur (IAS≈CAS).",
            "Pistenwerte nur nach bereits durchgeführter und bestätigter Handbuchkorrektur."]}
    const rawProfile=input&&input.profile||{}, plan=input&&input.plan||{},context=input&&input.context||{}
    const choice=selectCruiseProfile(rawProfile,plan,result),p=choice.profile
    if(["curve","nativeCurve"].includes(input&&input.route&&input.route.mode)&&choice.selected&&choice.selected.id!=="normal"){p.planningCurve=null;p.nativeCurve=null;addIssue(result,"profile","curve-choice","Höhenkurve ist nur dem Normalprofil zugeordnet.")}
    result.cruiseProfile=choice.selected
    if(p.reviewed!==true)addIssue(result,"profile","review","Flugzeugprofildaten mit den gültigen Unterlagen abgleichen.")
    result.route=routePlan(input&&input.route,p,input&&input.wind,context,"route")
    if(plan.fuel&&plan.fuel.alternateMode==="route"&&input&&input.alternate)
        result.alternate=routePlan(input.alternate,p,input.alternateWind||input.wind,context,"alternate")
    const tanks=tankState(p,plan,result)
    result.fuel=fuelPlan(p,plan,result.route,result.alternate,tanks,input.flightOverrides)
    // Existing main-version fixed phase allowances: intentionally separate
    // from geometric phases, actual navlog, arrival mass and total fuel need.
    // They add to the whole-route cruise estimate, not physical phase traces.
    const a=p.phaseAllowance
    if(result.route.flightMinutes===null&&input&&input.route&&input.route.mode==="phased"&&a&&typeof a.source==="string"&&a.source.trim()&&
        nonneg(a.climbMin)!==null&&nonneg(a.descentMin)!==null&&
        (a.climbMin===0||pos(a.climbFlow)!==null)&&(a.descentMin===0||nonneg(a.descentFlow)!==null)&&
        result.route.cruiseMinutes!==null&&result.route.cruiseFuelL!==null){
        result.fuel.allowanceEstimate={minutes:result.route.cruiseMinutes+a.climbMin+a.descentMin,
            litres:result.route.cruiseFuelL+(a.climbMin===0?0:a.climbMin*a.climbFlow/60)+
                (a.descentMin===0?0:a.descentMin*a.descentFlow/60),source:a.source}
    }
    result.mass=massPlan(p,plan,result.fuel,tanks)
    result.runways.takeoff=runwayPlan("takeoff",input&&input.runways&&input.runways.takeoff,result.mass.takeoff,context)
    result.runways.landing=runwayPlan("landing",input&&input.runways&&input.runways.landing,result.mass.arrival,context)
    // The alternate landing scenario needs its own mass and conditions;
    // a destination-arrival proxy is not presented as an alternate result.
    if(plan.fuel&&plan.fuel.alternateMode==="route"){
        result.runways.alternate=runwayPlan("alternate",input&&input.runways&&input.runways.alternate,null,context)
        result.runways.alternate.massBasis="alternate-landing-scenario-not-yet-implemented"
        addIssue(result.runways.alternate,"runway","alternate-mass","Separate Landemasse und Ausweichszenario noch offen.")
    }else{
        result.runways.alternate={stage:"alternate",issues:[],source:"",needRollM:null,needTotalM:null,
            availableRollM:null,availableTotalM:null,rollMarginM:null,totalMarginM:null,comparisonStatus:"not-selected"}
    }
    let eta=num(plan.departureUtcSec)
    result.navlog=result.route.legs.map(l=>{
        eta=eta!==null&&num(l.min)!==null?eta+l.min*60:null
        return Object.assign({},l,{etaUtcSec:eta,headingReference:"true"})
    })
    for(const a of [result.route,result.alternate,result.fuel,result.mass])
        if(a)result.issues=result.issues.concat(a.issues)
    for(const stage of ["takeoff","landing","alternate"])result.issues=result.issues.concat(result.runways[stage].issues.map(issue=>Object.assign({},issue,{stage:stage})))
    return result
}
if(typeof module!=="undefined"&&module.exports)module.exports={calculate,windFor,planningAir,bounded,selectCruiseProfile,windTriangle,trueSpeed,routePlan,runwayPlan,massPlan,segmentOutside,limitsAt}

// A profile drawing does not silently replace the FL95 fuel/time model.
// Prefer the actual calculated flight phases; otherwise calculate a separate
// labelled curve estimate using documented profile data and the indicated
// atmosphere. Only the exact planning trajectory feeds conflict analysis.
function visualTrajectory(input,result,observedOat){
    const no={phases:[],kind:"targets",label:"Sollhöhen · Flugphasen nicht berechnet"}
    if(!input||!result||!result.route)return no
    if(result.route.phases.length)return {phases:result.route.phases,kind:"calculated",label:result.route.lowerReferenceUsed?"Flugphasen · Randwert-Schätzung":"Berechnete Flugphasen"}
    const p=input.profile||{},route=input.route||{},choice=result.cruiseProfile
    const oat=num(route.performanceOatC)??num(observedOat)
    if(choice&&choice.id==="normal"&&num(route.performanceQnh)!==null&&oat!==null){
        for(const mode of ["curve","nativeCurve"]){
            if(mode==="curve"&&!p.planningCurve||mode==="nativeCurve"&&!p.nativeCurve)continue
            const model=Object.assign({},route,{mode:mode,performanceOatC:oat})
            const profile=Object.assign({},p,{cruise:{speed:choice.speed,fuelLph:choice.fuelLph}})
            const estimated=routePlan(model,profile,input.wind,input.context,"route")
            if(estimated.phases.length)return {phases:estimated.phases,kind:"curve",label:"Profilkurve · getrennte Schätzung"+(num(route.performanceOatC)===null?" mit METAR-Temperatur":"")}
            const low=routePlan(Object.assign({},model,{visualClampBelow:true}),profile,input.wind,input.context,"route")
            if(low.phases.length)return {phases:low.phases,kind:"curve",label:"Profilkurve · Schätzung, unter Tabelle Randwert"+(num(route.performanceOatC)===null?" / METAR-OAT":"")}
        }
    }
    // A recorded departure/approach time allowance is not a climb rate. For
    // equal cruise levels only, it can position a clearly dashed schematic
    // climb/descent on the horizontal route. No imaginary speed/rate or fuel
    // correction is passed to the real planning calculations.
    const a=p.phaseAllowance,legs=route.legs||[],rows=result.route.legs||[]
    if(!a||!a.source||!legs.length||rows.length!==legs.length||nonneg(a.climbMin)===null||nonneg(a.descentMin)===null)return no
    const start=num(route.departureElevationFtMSL),arrival=num(route.arrivalElevationFtMSL),h=num(legs[0].altitudeFtMSL)
    if(start===null||arrival===null||h===null||h<start||h<arrival||legs.some(l=>l.altitudeFtMSL!==h)||rows.some(l=>pos(l.gs)===null||pos(l.nm)===null))return no
    const up=h===start?0:a.climbMin*rows[0].gs/60,down=h===arrival?0:a.descentMin*rows[rows.length-1].gs/60,total=sum(rows.map(l=>l.nm))
    if(total===null||up+down>=total||up>rows[0].nm||down>rows[rows.length-1].nm||(h!==start&&up<=0)||(h!==arrival&&down<=0))return no
    const phases=[]
    function push(name,from,to,lo,hi){if(to>from)phases.push({name:name,startNM:from,endNM:to,fromFtMSL:lo,toFtMSL:hi})}
    push("Steigen",0,up,start,h);push("Reise",up,total-down,h,h);push("Sinken",total-down,total,h,arrival)
    return {phases:phases,kind:"schematic",label:"TOC/TOD schematisch · aus Profil-Zeitpauschalen"}
}
if(typeof module!=="undefined"&&module.exports)module.exports.visualTrajectory=visualTrajectory

