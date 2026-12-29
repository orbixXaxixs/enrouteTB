// Native aircraft fields supplied by AircraftProfileData.fromAircraft.
// Accept normalized current library data read locally, not imported raw documents.
// Never writes/migrates profiles; no registry, serial, profile fixture or model
// data distributed. Unverified values remain draft; no automatic confirmation.
function number(v){
    if(typeof v==="number")return Number.isFinite(v)?v:null
    if(typeof v==="string"&&/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim())){
        const n=Number(v.trim().replace(",","."));return Number.isFinite(n)?n:null
    }
    return null
}
function speed(v) { return {basis:"TAS",kt:number(v)} }
function parseEnvelope(p){
    // Current NBG envelope JSON may contain explicit rows. Only the exact
    // supported schema is mapped; no invented fallback based on other axes.
    if(typeof p.cgEnvelopeJson==="string"&&p.cgEnvelopeJson.trim()){
        try{
            const raw=JSON.parse(p.cgEnvelopeJson)
            if(!Array.isArray(raw))return []
            const rows=raw.map(x=>({massKg:number(x.mass),forwardM:number(x.front),aftM:number(x.aft)}))
            if(rows.length>=2&&rows.length<=50&&rows.every((r,i)=>r.massKg!==null&&r.massKg>0&&r.forwardM!==null&&r.aftM!==null&&r.forwardM<=r.aftM&&(!i||r.massKg>rows[i-1].massKg)))return rows
        }catch(e){}
        return []
    }
    const min=number(p.minMass),mid=number(p.knee),max=number(p.maxTakeoff),fl=number(p.frontLow),fh=number(p.frontHigh),al=number(p.aftLow),ah=number(p.aftHigh)
    if([min,mid,max,fl,fh,al,ah].some(x=>x===null)||min<=0||mid<min||mid>=max||fl>al||fh>ah)return []
    const rows=[{massKg:min,forwardM:fl,aftM:al}]
    if(mid>min)rows.push({massKg:mid,forwardM:fl,aftM:al})
    rows.push({massKg:max,forwardM:fh,aftM:ah})
    return rows
}
function cruiseProfiles(p,choices){
    const rows=[{id:"normal",label:"Normal",speed:speed(p.tas),fuelLph:number(p.cruise),
        reviewed:p.confirmed===true,source:typeof p.source==="string"?p.source:""}]
    // Already-existing economy fields have a separate source; their review
    // must not be inherited automatically from the normal setting.
    rows.push({id:"eco",label:"Eco",speed:speed(p.economyTas),fuelLph:number(p.economyFuel),
        reviewed:choices.ecoReviewed===true,source:typeof p.economySource==="string"?p.economySource:""})
    const f=choices.fast||{}
    rows.push({id:"fast",label:"Schnell",speed:speed(f.tas),fuelLph:number(f.fuelLph),
        reviewed:f.reviewed===true,source:typeof f.source==="string"?f.source:""})
    return choices.nativeProfile===true?rows.filter((r,i)=>i===0||(r.speed.kt>0&&r.fuelLph>0)):rows
}
function readPlanningCurve(p){
    if(typeof p.planSource!=="string"||!p.planSource.trim()||typeof p.planningCurveJson!=="string")return null
    try{
        const c=JSON.parse(p.planningCurveJson)
        const keys=["maxHeight","cLow","cHigh","cTasLow","cTasHigh","cFuelLow","cFuelHigh","sLow","sHigh","sRateLow","sRateHigh","sFuelLow","sFuelHigh","dRate","dFuel","climbCas","descentCas"]
        if(!c||!["density","pressure"].includes(c.basis)||!keys.every(k=>Number.isFinite(c[k]))||
            c.cHigh<=c.cLow||c.sHigh<=c.sLow||!keys.filter(k=>!["cLow","cHigh","sLow","sHigh"].includes(k)).every(k=>c[k]>0))return null
        return Object.assign({},c,{source:p.planSource,climbSpeed:{basis:"CAS",kt:c.climbCas},descentSpeed:{basis:"CAS",kt:c.descentCas}})
    }catch(e){return null}
}
function readNativeCurve(p){
    const c={basis:p.perfBasis,source:p.perfSource,climbSpeed:speed(p.climbTas),descentSpeed:speed(p.descentTas)}
    for(const k of ["maxHeight","cLow","cHigh","cTasLow","cTasHigh","cFuelLow","cFuelHigh","sLow","sHigh","sRateLow","sRateHigh","sFuelLow","sFuelHigh","dRate","dFuel"])c[k]=number(p[k])
    if(!["pressure","density"].includes(c.basis)||typeof c.source!=="string"||!c.source.trim()||c.cLow===null||c.cHigh===null||c.sLow===null||c.sHigh===null||
        c.cHigh<=c.cLow||c.sHigh<=c.sLow||!["maxHeight","cTasLow","cTasHigh","cFuelLow","cFuelHigh","sRateLow","sRateHigh","sFuelLow","sFuelHigh","dRate","dFuel"].every(k=>c[k]>0)||
        !(c.climbSpeed.kt>0&&c.descentSpeed.kt>0))return null
    return c
}
function adapt(p,choices){
    p=p||{};choices=choices||{}
    const stations=[
        {id:"front",armM:number(p.frontArm),maxKg:number(p.frontMax),minKg:number(p.frontMin)},
        {id:"rear",armM:number(p.rearArm),maxKg:number(p.rearMax)},
        {id:"bag",armM:number(p.bagArm),maxKg:number(p.bagMax)}
    ]
    const tanks=[{id:"tank1",usableCapacityL:number(p.tank1Capacity),armM:number(p.tank1Arm)}]
    // A documented zero-capacity second tank may be omitted. An unknown
    // capacity must stay visible rather than silently assume no second tank.
    if(number(p.tank2Capacity)!==0)tanks.push({id:"tank2",usableCapacityL:number(p.tank2Capacity),armM:number(p.tank2Arm)})
    // The main planner's profile form explicitly defines empty mass as
    // including unusable fuel. Only the native-profile caller opts into it.
    const planSource=typeof p.planSource==="string"?p.planSource.trim():""
    const phaseAllowance=planSource?{source:planSource,climbMin:number(p.planClimbMin),descentMin:number(p.planDescMin),
        climbFlow:number(p.planClimbFlow),descentFlow:number(p.planDescFlow)}:null
    return {name:typeof p.name==="string"?p.name:"Unbenannt",reviewed:p.confirmed===true,
        source:typeof p.source==="string"?p.source:"",
        cruise:{speed:speed(p.tas),fuelLph:number(p.cruise)},
        cruiseProfiles:cruiseProfiles(p,choices),
        // Do not turn IAS (Vy/approach) into TAS or plan durations into rates.
        // Old height-specific rates are not automatically assumed valid at
        // arbitrary altitude. User chooses a reviewed effective rate.
        climb:{speed:speed(p.climbTas),rateFtMin:number(choices.climbRateFtMin),fuelLph:number(p.climb)},
        descent:{speed:speed(p.descentTas),rateFtMin:number(choices.descentRateFtMin)??(p.perfSource?number(p.dRate):null),fuelLph:number(p.descent)??(p.perfSource?number(p.dFuel):null)},
        phaseConditionsReviewed:choices.phaseConditionsReviewed===true,
        phaseAllowance:phaseAllowance,defaultReserveMin:planSource?number(p.planReserveMin):null,
        planningCurve:readPlanningCurve(p),nativeCurve:readNativeCurve(p),
        performanceSource:p.perfSource||"",performanceBasis:p.perfBasis||"",
        performanceReferences:{maxHeight:number(p.maxHeight),cLow:number(p.cLow),cHigh:number(p.cHigh),cTasLow:number(p.cTasLow),cTasHigh:number(p.cTasHigh),
            cFuelLow:number(p.cFuelLow),cFuelHigh:number(p.cFuelHigh),sLow:number(p.sLow),sHigh:number(p.sHigh),sRateLow:number(p.sRateLow),sRateHigh:number(p.sRateHigh),
            sFuelLow:number(p.sFuelLow),sFuelHigh:number(p.sFuelHigh),dRate:number(p.dRate),dFuel:number(p.dFuel)},
        runwayTableJson:typeof p.runwayTableJson==="string"?p.runwayTableJson:"",
        runwayDefaults:{takeoffSafety:number(p.planTakeoffSafety),landingSafety:number(p.planLandingSafety),
            minMass:number(p.minMass),referenceMass:number(p.maxTakeoff),grassRollMinPct:number(p.grassRollMinPct),crosswindKt:number(p.demonstratedCrosswind)},
        referenceSpeeds:{vyIAS:number(p.vyIAS),approachIAS:number(p.approachIAS),vneIAS:number(p.vneIAS)},
        reserveBasis:choices.nativeProfile===true?"selected-cruise":null,
        maxPlanningAltitudeFtMSL:number(choices.maxPlanningAltitudeFtMSL),
        taxiL:number(p.taxi),landingAllowanceL:number(choices.landingAllowanceL),
        reserveFuelLph:number(choices.reserveFuelLph),
        economyAlternative: {speed:speed(p.economyTas),fuelLph:number(p.economyFuel),source:p.economySource||""},
        tanks:tanks,weight:{mode:choices.weightMode==="mass-only"?"mass-only":"standard",
            emptyKg:number(p.empty),emptyMomentKgM:number(p.moment),maxTakeoffKg:number(p.maxTakeoff),maxLandingKg:number(p.maxLanding),
            densityKgL:number(p.density),emptyIncludesUnusable:choices.emptyIncludesUnusable===true||(choices.nativeProfile===true&&choices.emptyIncludesUnusable!==false),
            stations:stations,envelope:parseEnvelope(p)}}
}
if(typeof module!=="undefined"&&module.exports)module.exports={adapt,number,parseEnvelope,cruiseProfiles}
