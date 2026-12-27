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
    if(name==="D-KGTC · HK 36 R")Object.assign(p,{source:"FL95-Profil D-KGTC (Nutzereingabe; nicht verifiziert)",cLow:1500,cHigh:5000,cTasLow:97,cTasHigh:103,cFuelLow:15,cFuelHigh:15,sLow:0,sHigh:5000,sRateLow:689,sRateHigh:295,sFuelLow:18,sFuelHigh:15,dRate:591,dFuel:10})
    if(name==="D-KGTI · HK 36 TTC")Object.assign(p,{source:"FL95-Profil D-KGTI (Nutzereingabe; Anwendbarkeit auf STC/800 kg prüfen)",cLow:3281,cHigh:9843,cTasLow:99,cTasHigh:103,cFuelLow:19,cFuelHigh:19,sLow:0,sHigh:21325,sRateLow:1063,sRateHigh:98,sFuelLow:27,sFuelHigh:20,dRate:591,dFuel:15})
    if(name==="D-ECJB · Robin DR 400/180")Object.assign(p,{source:"FHB DR 400/180 Ausgabe 20, S. 5.04/5.06, 1100 kg, Normalatmosphäre; Steigverbrauch/Sinken ergänzen",basis:"pressure",cruiseMode:"robin65",climbMode:"robin",sLow:0,sHigh:8500,sRateLow:885,sRateHigh:485.5})
    if(name==="D-KOEA · SF 28 A")p.source="SF 28 A: keine vollständige Höhentabelle im vorliegenden FHB; bestätigte Stützpunkte ergänzen"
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
function lookup(rows,x) {
    for(var i=1;i<rows.length;i++){
        var y=lerp(x,rows[i-1][0],rows[i][0],rows[i-1][1],rows[i][1])
        if(Number.isFinite(y))return y
    }
    return NaN
}
function calculate(p, name) {
    var r={issues:[],atmospheres:[],cruise:null,climb:null,descent:null,ready:false}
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
    if(p.cruiseMode==="robin65"||p.cruiseMode==="robin75"){
        // 10500 ft row is labelled 85%, not used for 65/75% interpolation.
        if(name!=="D-ECJB · Robin DR 400/180"||p.basis!=="pressure"||Math.abs(ac.temperature-ac.isa)>0.51)
            r.issues.push("Robin-Reiseflugtabelle nur für das zugehörige Profil und ISA (±0,5 °C Rundung); sonst korrigierte manuelle Stützpunkte.")
        else {
            tas=lookup(p.cruiseMode==="robin65"?[[0,119],[2500,121],[4500,124],[6500,127],[8500,130]]:[[0,128],[2500,131],[4500,134],[6500,137],[8500,139]],hc)
            flow=p.cruiseMode==="robin65"?33:38
        }
    } else if(p.cruiseMode==="manual"){
        if(positive(n("cTasLow"))&&positive(n("cTasHigh"))&&positive(n("cFuelLow"))&&positive(n("cFuelHigh"))){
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
        var robin=p.climbMode==="robin"
        if(robin){lo=0;hi=8500;rl=885;rh=485.5}
        if([rl,rh,fl,fh].every(positive)&&hi>lo&&(!robin||(name==="D-ECJB · Robin DR 400/180"&&p.basis==="pressure"))){
            var count=Math.ceil((hc-hd)/50),minutes=0,fuel=0,ok=true,steps=[]
            // Check every boundary and midpoint, not just endpoint heights.
            for(var j=0;j<=2*count;j++){
                var fraction=j/(2*count), h=hd+(hc-hd)*fraction
                var at=atmosphere(h,ad.temperature+(ac.temperature-ad.temperature)*fraction)
                var rate=at?lerp(alt(at),lo,hi,rl,rh):NaN
                if(robin&&at)rate-=Math.max(0,at.temperature-at.isa)*4.7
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
