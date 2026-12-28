// Adapter preparation against the actual result shape at enrouteTB
// 298bcba08b5214a4c056a1c58ca8c116afe3f8a8.
// Pure read-only projection; no calls to the navigation/weather providers.
// Not yet wired to PlanningWorkspace or the repository. No operational
// calculation, no defaults replacing undefined / NaN, no "safe" status.
function numeric(x) {
    return typeof x==="number"&&Number.isFinite(x)?x:null
}
function nonnegative(x) {
    const n=numeric(x);return n!==null&&n>=0?n:null
}
function positive(x) {
    const n=numeric(x);return n!==null&&n>0?n:null
}
function sumKnown(list) {
    const clean=list.map(nonnegative)
    if(clean.some(function(x){return x===null}))return null
    const sum=clean.reduce(function(a,b){return a+b},0)
    return Number.isFinite(sum)?sum:null
}
function texts(a) {
    return Array.isArray(a)?a.filter(function(x){return typeof x==="string"&&x.trim().length>0}):[]
}
function unique(a) {
    return a.filter(function(x,i){return a.indexOf(x)===i})
}
function massPoint(p) {
    return p?{kg:positive(p.mass),cgMm:numeric(p.cg)===null?null:numeric(p.cg*1000)}:{kg:null,cgMm:null}
}
function validNumber(x) { return typeof x==="number"&&Number.isFinite(x) }
// Use already-calculated values only, with an explicit duration meaning.
function overview(input) {
    const c=input&&input.calculation?input.calculation:{}
    const f=c.fuel||{}, m=c.mass||{}, start=massPoint(m.takeoff), end=massPoint(m.landing)
    let available=m.ramp?nonnegative(m.ramp.fuel):null
    // Separate supplied values are already parsed by FlightPlanning.js.
    // Do not infer either tank from an empty string.
    if(available===null&&input&&Array.isArray(input.tanksL)&&input.tanksL.length===2)
        available=sumKnown(input.tanksL)
    const detail=input&&input.detailedPhasesReady===true
    const summary={
        distanceNM:input&&input.routePresent===true?nonnegative(input.routeDistanceNM):null,
        minutes:detail?nonnegative(c.totalMinutes):nonnegative(c.routeMinutes),
        durationKind:detail?"detailed-total":"cruise-estimate",
        requiredL:nonnegative(f.required)
    }
    const issues=texts(c.issues)
    let bars={availableL:available,requiredL:nonnegative(f.required),tripL:sumKnown([f.taxi,f.trip]),
        reserveL:sumKnown([f.contingency,f.alternate,f.reserve]),marginL:numeric(f.margin)}
    const log=Array.isArray(c.legs)?c.legs.map(function(l){
        return {name:typeof l.name==="string"?l.name:"",
            nm:nonnegative(l.distance),track:numeric(l.track),heading:numeric(l.heading),
            gs:nonnegative(l.gs),min:nonnegative(l.minutes),altitudeFt:numeric(l.altitude),
            phase:typeof l.phase==="string"?l.phase:null,headingReference:"true"}
    }):[]
    return {summary:summary,fuel:bars,mass:{
        takeoffKg:start.kg,landingKg:end.kg,cgMm:start.cgMm,landingCgMm:end.cgMm,
        // Existing Planning.cgChartGeometry must be retained for real limits.
        cgOutside:c.cg&&typeof c.cg.out==="boolean"?c.cg.out:null
    },log:log,issues:issues}
}
// Preserve distinct required roll/total and actual declared comparisons.
// The engine can produce required distances but not a comparison (e.g.
// TORA/TODA missing); neither should be hidden or manufactured.
function runwayView(stage,result,missing,airfieldLabel) {
    if(["takeoff","landing","alternate"].indexOf(stage)<0)return null
    const r=result||{}, req=r.required||{}, comp=r.comparison||{}
    const needRoll=positive(req.roll), needTotal=positive(req.total)
    const availableRoll=positive(comp.rollAvailable), availableTotal=positive(comp.totalAvailable)
    let reasons=unique(texts(missing).concat(texts(r.issues)))
    if((needRoll===null||needTotal===null)&&!reasons.length)
        reasons.push("Erforderliche Strecke noch nicht aus dem Rechenkern verfügbar.")
    if((availableRoll===null||availableTotal===null)&&!reasons.length)
        reasons.push(stage==="takeoff"?"Veröffentlichte TORA/TODA nicht vollständig geprüft.":"Veröffentlichte LDA nicht vollständig geprüft.")
    return {name:typeof airfieldLabel==="string"?airfieldLabel:"—",
        stage:stage,needRollM:needRoll,needTotalM:needTotal,
        // Only engine comparison values; never substitute TORA for TODA
        // or infer a runway's declared distances from chart geometry.
        availableRollM:availableRoll,availableTotalM:availableTotal,
        rollMarginM:numeric(comp.rollMargin),totalMarginM:numeric(comp.totalMargin),
        reasons:reasons,notes:texts(r.notes),source:typeof r.source==="string"?r.source:"",
        comparisonStatus:availableRoll!==null&&availableTotal!==null&&needRoll!==null&&needTotal!==null?
          ((comp.rollMargin<0||comp.totalMargin<0)?"exceeds":"computed-not-clearance"):"incomplete"
    }
}
if(typeof module!=="undefined"&&module.exports)module.exports={overview,runwayView}
