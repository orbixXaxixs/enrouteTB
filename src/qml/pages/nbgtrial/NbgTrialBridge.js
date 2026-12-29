// Inputs supplied by the actual Enroute Qt page; no demo values, IO, or mutations.
function n(x){return typeof x==="number"&&Number.isFinite(x)?x:null}
function p(v){if(typeof v==="string"&&/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))v=Number(v.trim().replace(",","."));return n(v)}
function copy(x){return JSON.parse(JSON.stringify(x))}
function blankTemplate(profile,oldPlan,departureEpoch,depFt,destFt){
    const old=oldPlan||{}
    const loads={front:p(old.front),rear:p(old.rear),bag:p(old.bag)}
    const fuel={tank1:p(old.fuel1)}
    if(profile.tanks.some(t=>t.id==="tank2"))fuel.tank2=p(old.fuel2)
    return {demoOnly:false,profile:copy(profile),
        route:{mode:"phased",departureElevationFtMSL:n(depFt),arrivalElevationFtMSL:n(destFt),legs:[]},
        context:{runwayReferenceSchema:2},runways:{takeoff:{},landing:{},alternate:{}},
        wind:{mode:"none",explicit:false,manual:{fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}},
        plan:{cruiseProfileId:"normal",departureUtcSec:n(departureEpoch),loadsKg:loads,fuelUsableL:fuel,burnOrder:[],
            fuel:{contingencyPct:p(old.extraPct),alternateMode:null,holdingMin:null,finalReserveMin:p(old.reserveMin)}}}
}
// All heights share the native route/wind editor's supported range, in ft MSL.
function height(v){return n(v)!==null&&v>=500&&v<=15000?v:null}
function nativeHeights(routeKey,providerKey,common,overrides,legCount){
    const legs={}
    if(routeKey===providerKey)for(let i=0;i<legCount;i++){
        const v=height((overrides||{})[String(i)])
        if(v!==null)legs[String(i)]=v
    }
    return {commonFt:height(common),legAltitudes:legs}
}
function sameHeights(a,b){
    return a.altitudeFt===b.commonFt&&JSON.stringify(a.legAltitudes)===JSON.stringify(b.legAltitudes)
}
function nativeWind(routeKey,providerKey,mode,from,speed,previous){
    if(routeKey!==providerKey)mode="none"
    if(mode==="forecast")return {mode:"forecast",explicit:false}
    if(mode==="manual"){
        if(previous&&previous.mode==="stillAir"&&speed===0)return {mode:"stillAir",explicit:true}
        return {mode:"manual",explicit:true,manual:{fromDeg:n(from),speedKt:n(speed),source:"Manuelle Eingabe"}}
    }
    return {mode:"none",explicit:false,manual:{fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}}
}
// Build a UI state based only on native waypoints; never use schematic geometry.
function sessionForRoute(base,waypointNames,commonFt,legElevations,departureLabel,revision){
    let s=copy(base)
    s.waypoints=waypointNames.map((name,i)=>({id:"point-"+i,name:typeof name==="string"?name:"Wegpunkt"}))
    s.readOnlyRoute=true;s.isSynthetic=false;s.altitudeFt=n(commonFt)
    const heights={}
    for(const k of Object.keys(legElevations||{}))if(n(legElevations[k])!==null)heights[k]=legElevations[k]
    s.legAltitudes=heights;s.departureLocal=departureLabel||""
    s.selectedLeg=waypointNames.length>=2?0:-1;s.revision=revision||0
    s.issues=[{id:"actual-briefing",severity:"unknown",category:"Briefing",leg:null,text:"Originalbriefing separat prüfen",
        detail:"Test-Rechenkern; keine automatische Luftraum-, Hindernis- oder NOTAM-Freigabe."}]
    s.briefing={weather:"Windauswahl separat",notam:"Nicht geprüft",airfields:"Pistenquelle separat",terrain:"Nur geplantes Höhenprofil"}
    return s
}
// Altitude revisions and input revisions are included. Also include entire
// selected profile, exact route legs, weather basis and actual planned UTC,
// so a snapshot from another profile/route/weather cannot retain the reference.
function flightInput(session,template,route,routeIdentity,wind,weatherKey,now){
    const t=copy(template)
    t.route=copy(route)
    t.wind=copy(wind||{mode:"none"})
    t.context={runwayReferenceSchema:2,nowEpochSec:now,weatherKey:weatherKey||"",
        planKey:JSON.stringify([routeIdentity,session.revision||0,template.inputRevision||0,t.profile,t.route,
            t.plan,t.wind,weatherKey||""])}
    return t
}
if(typeof module!=="undefined"&&module.exports)module.exports={blankTemplate,sessionForRoute,flightInput,nativeHeights,sameHeights,nativeWind}
