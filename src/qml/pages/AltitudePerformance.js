.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Planning estimates. Heights ft, temperature °C, speed kt, rates ft/min, fuel l/h.
function num(v) {
    if(typeof v==="number") return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))return NaN
    return Number(v.trim().replace(",","."))
}
function positive(v){return Number.isFinite(v)&&v>0}
function blank(name) {
    var p={source:"",basis:"density",cruiseMode:"manual",climbMode:"manual",maxHeight:"",departure:"",cruiseHeight:"",destination:"",
        depTemp:"",cruiseTemp:"",destTemp:"",cLow:"",cHigh:"",cTasLow:"",cTasHigh:"",
        cFuelLow:"",cFuelHigh:"",sLow:"",sHigh:"",sRateLow:"",sRateHigh:"",
        sFuelLow:"",sFuelHigh:"",dRate:"",dFuel:"",confirmed:false}
    if(name==="D-TEST")Object.assign(p,{source:"D-TEST – Testdaten, nicht für den Flugbetrieb",cLow:1500,cHigh:5000,cTasLow:97,cTasHigh:103,cFuelLow:15,cFuelHigh:15,sLow:0,sHigh:5000,sRateLow:689,sRateHigh:295,sFuelLow:18,sFuelHigh:15,dRate:591,dFuel:10})
    return p
}
function atmosphere(h,t) {
    if(!Number.isFinite(h)||h< -2000||h>30000||!Number.isFinite(t)||t< -80||t>60)return null
    var theta=1-0.0065*(h*0.3048)/288.15
    var p=Math.pow(theta,5.2558797)
    var sigma=p*288.15/(t+273.15)
    var da=(1-Math.pow(sigma,1/4.2558797))*288.15/0.0065/0.3048
    return {pressure:h,isa:15-0.0065*h*0.3048,temperature:t,density:da,sigma:sigma}
}
function lerp(x,a,b,y,z) {
    if(![x,a,b,y,z].every(Number.isFinite)||b<=a||x<a-1e-7||x>b+1e-7)return NaN
    return y+(z-y)*Math.max(0,Math.min(1,(x-a)/(b-a)))
}
function calculate(p, name) {
    var r={issues:[],atmospheres:[],cruise:null,climb:null,descent:null,ready:false}
    if(p.cruiseMode!=="manual"||p.climbMode!=="manual"){
        r.issues.push("Nur eigene lokale Leistungsstützpunkte werden unterstützt.");return r
    }
    if(typeof p.source==="string"&&p.source.indexOf("D-TEST")>=0&&name!=="D-TEST"){
        r.issues.push("Testdaten nur für D-TEST verfügbar.");return r
    }
    var n=function(k){return num(p[k])}
    var hd=n("departure"),hc=n("cruiseHeight"),ha=n("destination")
    var ad=atmosphere(hd,n("depTemp")), ac=atmosphere(hc,n("cruiseTemp")), aa=atmosphere(ha,n("destTemp"))
    if(!ad||!ac||!aa){r.issues.push("Druckhöhen und Außentemperaturen für Start, Reise und Ziel vollständig eingeben.");return r}
    r.atmospheres=[ad,ac,aa]
    if(!Number.isFinite(n("maxHeight"))||hc>n("maxHeight")){r.issues.push("Bestätigte maximale Planungsdruckhöhe fehlt oder ist überschritten.");return r}
    if(hc<hd||hc<ha){r.issues.push("Reiseflughöhe muss mindestens Start- und Zieldruckhöhe entsprechen.");return r}
    if(p.basis!=="pressure"&&p.basis!=="density"){r.issues.push("Höhenbezug der Leistungsdaten wählen.");return r}
    var alt=function(a){return p.basis==="pressure"?a.pressure:a.density}
    var tas,flow
    if(p.cruiseMode==="manual"){
        if(p.cHigh===""&&p.cTasHigh===""&&p.cFuelHigh===""&&
            Math.abs(alt(ac)-n("cLow"))<1e-6&&positive(n("cTasLow"))&&positive(n("cFuelLow"))){
            tas=n("cTasLow");flow=n("cFuelLow")
        }else if(positive(n("cTasLow"))&&positive(n("cTasHigh"))&&positive(n("cFuelLow"))&&positive(n("cFuelHigh"))){
            tas=lerp(alt(ac),n("cLow"),n("cHigh"),n("cTasLow"),n("cTasHigh"))
            flow=lerp(alt(ac),n("cLow"),n("cHigh"),n("cFuelLow"),n("cFuelHigh"))
        }
    }
    if(positive(tas)&&positive(flow))r.cruise={tas:tas,flow:flow}
    else r.issues.push("Reiseflug: keine gültigen Leistungsdaten in dieser Höhe (keine Extrapolation).")
    if(hc===hd)r.climb={minutes:0,fuel:0,flow:0,steps:[]}
    else {
        // Integrate over pressure-height intervals; temperature interpolated between
        // endpoints. Midpoint integration (<= 50 ft steps), range checked at each endpoint.
        var lo=n("sLow"),hi=n("sHigh"),rl=n("sRateLow"),rh=n("sRateHigh"),fl=n("sFuelLow"),fh=n("sFuelHigh")
        if([rl,rh,fl,fh].every(positive)&&hi>lo&&p.climbMode==="manual"){
            var count=Math.ceil((hc-hd)/50),minutes=0,fuel=0,ok=true,steps=[]
            // Check every boundary and midpoint, not just endpoint heights.
            for(var j=0;j<=2*count;j++){
                var fraction=j/(2*count), h=hd+(hc-hd)*fraction
                var at=atmosphere(h,ad.temperature+(ac.temperature-ad.temperature)*fraction)
                var rate=at?lerp(alt(at),lo,hi,rl,rh):NaN
                var burn=at?lerp(alt(at),lo,hi,fl,fh):NaN
                if(!positive(rate)||!positive(burn)){ok=false;break}
                if(j%2===1){var dt=(hc-hd)/count/rate;minutes+=dt;fuel+=dt*burn/60;steps.push({minutes:dt,fuel:dt*burn/60,fraction:fraction,height:h})}
            }
            if(ok&&positive(minutes)&&positive(fuel)&&positive(fuel*60/minutes))r.climb={minutes:minutes,fuel:fuel,flow:fuel*60/minutes,steps:steps}
        }
        if(!r.climb)r.issues.push("Steigflug: bestätigte positive Steigraten und Verbräuche für den gesamten Höhenbereich erforderlich.")
    }
    if(hc===ha)r.descent={minutes:0,fuel:0,flow:0,steps:[]}
    else if(positive(n("dRate"))&&positive(n("dFuel"))){
        var dt=(hc-ha)/n("dRate")
        var df=dt*n("dFuel")/60
        if(positive(dt)&&positive(df)){
            var dc=Math.ceil((hc-ha)/50),ds=[]
            for(var k=0;k<dc;k++){var f=(k+0.5)/dc;ds.push({minutes:dt/dc,fuel:df/dc,fraction:f,height:hc-(hc-ha)*f})}
            r.descent={minutes:dt,fuel:df,flow:n("dFuel"),steps:ds}
        }
        else r.issues.push("Sinkflug außerhalb des Zahlenbereichs.")
    }else r.issues.push("Sinkflug: bestätigte Sinkrate und Verbrauch erforderlich.")
    if(typeof p.source!=="string"||!p.source.trim())r.issues.push("Quelle der Leistungsdaten dokumentieren.")
    if(!p.confirmed)r.issues.push("Leistungsdaten, Masse, Wetter und AFM/STC für diesen Flug bestätigen.")
    r.ready=r.issues.length===0
    return r
}
// No silent fallback when enabled but invalid. Preserve mass data and original input profiles.
function effective(profile,plan,r,enabled) {
    var p=Object.assign({},profile), i=Object.assign({},plan)
    if(enabled){
        p.tas=r.ready?r.cruise.tas:""
        p.cruise=r.ready?r.cruise.flow:""
        p.climb=r.ready?r.climb.flow:""
        p.descent=r.ready?r.descent.flow:""
        i.climbMin=r.ready?r.climb.minutes:""
        i.descMin=r.ready?r.descent.minutes:""
    }
    return {profile:p,plan:i}
}

function fromProfile(profile) {
    var p=blank(profile.name)
    for(var key of ["maxHeight","cLow","cHigh","cTasLow","cTasHigh","cFuelLow","cFuelHigh","sLow","sHigh","sRateLow","sRateHigh","sFuelLow","sFuelHigh","dRate","dFuel"]){
        if(profile[key]!==undefined&&profile[key]!=="")p[key]=profile[key]
    }
    if(profile.perfBasis==="pressure"||profile.perfBasis==="density")p.basis=profile.perfBasis
    else if(profile.name!=="D-TEST")p.basis=""
    if(profile.perfSource)p.source=profile.perfSource
    p.confirmed=profile.confirmed===true && !!p.source
    return p
}
// Convert MSL altitude to standard pressure altitude using the supplied QNH;
// missing QNH is not treated as standard pressure.
function pressureFromMsl(feet,qnh) {
    feet=num(feet);qnh=num(qnh)
    if(!Number.isFinite(feet)||!Number.isFinite(qnh)||qnh<800||qnh>1100)return NaN
    return 145366.45*(1-Math.pow(qnh/1013.25,1/5.2558797)*(1-feet/145366.45))
}

function section(profile, start, cruise, end, startTemp, cruiseTemp, endTemp) {
    var p=Object.assign({},profile,{departure:Math.min(start,cruise),cruiseHeight:cruise,destination:end,
        depTemp:start>cruise?cruiseTemp:startTemp,cruiseTemp:cruiseTemp,destTemp:endTemp})
    var model=calculate(p,profile.source && profile.source.indexOf("D-TEST")>=0?"D-TEST":"local")
    if(![start,cruise,end,startTemp,cruiseTemp,endTemp].every(Number.isFinite)||start>num(p.maxHeight))
        return null
    var descent={minutes:0,fuel:0}
    if(start>cruise){
        if(!positive(num(p.dRate))||!positive(num(p.dFuel)))return null
        descent.minutes=(start-cruise)/num(p.dRate);descent.fuel=descent.minutes*num(p.dFuel)/60
    }
    return {startPressure:start,model:model,initialDescent:descent}
}


function planningCurve(profile) {
    if(typeof profile.planSource!=="string"||!profile.planSource.trim()||typeof profile.planningCurveJson!=="string")return null
    try {
        var c=JSON.parse(profile.planningCurveJson)
        if(!c||!["density","pressure"].includes(c.basis))return null
        var keys=["maxHeight","cLow","cHigh","cTasLow","cTasHigh","cFuelLow","cFuelHigh","sLow","sHigh","sRateLow","sRateHigh","sFuelLow","sFuelHigh","dRate","dFuel","climbCas","descentCas"]
        if(!keys.every(k=>Number.isFinite(c[k]))||c.cHigh<=c.cLow||c.sHigh<=c.sLow||c.maxHeight<=0||!keys.filter(k=>!["cLow","cHigh","sLow","sHigh"].includes(k)).every(k=>positive(c[k])))return null
        return Object.assign({},c,{source:profile.planSource,confirmed:false})
    }catch(e){return null}
}
// CAS approximately EAS at low speeds; explicitly an estimated horizontal
// TAS, not an AFM speed conversion or a certified performance calculation.
function estimatedTas(cas,pressure,temp) {
    var a=atmosphere(num(pressure),num(temp))
    return positive(num(cas))&&a&&positive(a.sigma)?num(cas)/Math.sqrt(a.sigma):NaN
}
