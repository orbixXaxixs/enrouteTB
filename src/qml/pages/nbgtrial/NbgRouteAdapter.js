// Adapter candidate: accept a plain read-only snapshot of Navigator data.
// Source at bcd12731: flightRoute.legs, Leg.distance.toNM(), Leg.TC.toDEG(),
// waypoints/routeKey from WindForecastMath; plan altitude/date via provider.
// No Qt singleton calls here. Do not copy real route/profile into fixtures.
function finite(x){return typeof x==="number"&&Number.isFinite(x)}
function fromSnapshot(routeData,commonFt,legAltitudes,departureFt,arrivalFt,mode,routeIdentity){
    const valid=Array.isArray(routeData)&&typeof routeIdentity==="string"&&routeIdentity.length>0&&routeData.length>0&&routeData.length<=200&&routeData.every(l=>l&&typeof l==="object")
    if(!valid)return {mode:mode,legs:[],departureElevationFtMSL:null,arrivalElevationFtMSL:null}
    return {mode:["phased","allowances","curve","nativeCurve"].includes(mode)?mode:"cruiseOnly",
        departureElevationFtMSL:finite(departureFt)?departureFt:null,
        arrivalElevationFtMSL:finite(arrivalFt)?arrivalFt:null,
        legs:routeData.map((l,i)=>({id:routeIdentity+"#"+i,name:typeof l.name==="string"?l.name:"",
            distanceNM:finite(l.distance)?l.distance:null,trackTrueDeg:finite(l.track)?l.track:null,
            altitudeFtMSL:legAltitudes&&Object.prototype.hasOwnProperty.call(legAltitudes,String(i))?
                (finite(legAltitudes[String(i)])?legAltitudes[String(i)]:null):(finite(commonFt)?commonFt:null),
            air:l.air&&l.air.valid===true&&finite(l.air.densityRatio)?{valid:true,densityRatio:l.air.densityRatio}:null}))
    }
}
// The provider/adapter must check temporal and geographic applicability before
// passing validated samples. We do not convert stale data or a missing leg to
// windstille. No network request is made by this function.
function forecastFromSamples(legs,samples,meta){
    if(!Array.isArray(legs)||!Array.isArray(samples)||legs.length!==samples.length||!meta||meta.validated!==true||
        typeof meta.weatherKey!=="string"||!meta.weatherKey||!finite(meta.validUntilEpochSec)||
        typeof meta.source!=="string"||!meta.source.trim())return {mode:"forecast",validated:false}
    const wind={}
    for(let i=0;i<legs.length;i++){
        const s=samples[i]
        if(!s||s.legId!==legs[i].id||!finite(s.speedKt)||s.speedKt<0||(!finite(s.fromDeg)&&s.speedKt!==0))
            return {mode:"forecast",validated:false}
        wind[legs[i].id]={fromDeg:s.speedKt===0?0:s.fromDeg,speedKt:s.speedKt,source:meta.source}
    }
    return {mode:"forecast",validated:true,weatherKey:meta.weatherKey,validUntilEpochSec:meta.validUntilEpochSec,perLeg:wind}
}
if(typeof module!=="undefined"&&module.exports)module.exports={fromSnapshot,forecastFromSamples}
