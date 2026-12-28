// A-B-B runway workflow. User supplies distances ALREADY corrected under
// the relevant manual. Never derives distances or assumes corrections.
function finite(x){return typeof x==="number"&&Number.isFinite(x)}
function number(v){
    if(typeof v==="string"){
        if(!/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))return null
        v=Number(v.trim().replace(",","."))
    }
    return finite(v)?v:null
}
function positive(x){const n=number(x);return n!==null&&n>0?n:null}
function line(v){return typeof v==="string"?v.trim().slice(0,500):""}
function clone(v){return JSON.parse(JSON.stringify(v))}
function stageMass(result,stage){return stage==="takeoff"?result.mass.takeoff:stage==="landing"?result.mass.arrival:null}
function validate(draft,stage,key,mass){
    const errors=[]
    if(!["takeoff","landing"].includes(stage))errors.push("Nur Start- oder Ziellandung.")
    if(!draft||!key||!mass||!finite(mass.massKg)||mass.massKg<=0)return ["Aktuelle Start-/Landemasse oder Planrevision fehlt."]
    if(draft.planKey!==key||!finite(draft.massKg)||Math.abs(draft.massKg-mass.massKg)>0.01)errors.push("Plan oder Masse geändert; neu prüfen.")
    if(!line(draft.runwayId))errors.push("Piste / Richtung benennen.")
    if(!line(draft.source)||!line(draft.conditions)||!line(draft.distanceBasis))errors.push("Handbuchquelle, Bedingungen und Bezugs-/Hindernishöhe dokumentieren.")
    const roll=positive(draft.rollM),total=positive(draft.totalM),safety=number(draft.safetyPct)
    if(roll===null||total===null||total<roll)errors.push("Gültige Roll- und Gesamtstrecke (Gesamt ≥ Roll) eingeben.")
    if(safety===null||safety<0||safety>1000)errors.push("Sicherheitszuschlag ausdrücklich festlegen.")
    if(draft.corrected!==true)errors.push("Anwendbarkeit der bereits korrigierten Handbuchwerte bestätigen.")
    if(!line(draft.declaredSource)||draft.declaredReviewed!==true)errors.push("Quelle und Gültigkeit der erklärten Pistenstrecken bestätigen.")
    if(stage==="takeoff"){
        const tora=positive(draft.toraM),toda=positive(draft.todaM)
        if(tora===null||toda===null||toda<tora)errors.push("TORA und TODA eingeben (TODA ≥ TORA).")
    }else if(stage==="landing"&&positive(draft.ldaM)===null)errors.push("LDA eingeben.")
    return errors
}
function install(template,input,result,stage,draft){
    const key=input.context.planKey,mass=stageMass(result,stage),errors=validate(draft,stage,key,mass)
    if(errors.length)return {template:template,errors:errors}
    const t=clone(template),runwayId=line(draft.runwayId)
    t.runways=t.runways||{}
    t.runways[stage]={
        reference:{applicable:true,correctedForConditions:true,stage:stage,runwayId:runwayId,planKey:key,
            massKg:mass.massKg,source:line(draft.source),conditions:line(draft.conditions),distanceBasis:line(draft.distanceBasis),
            rollM:positive(draft.rollM),totalM:positive(draft.totalM),safetyPct:number(draft.safetyPct)},
        declared:{reviewed:true,stage:stage,runwayId:runwayId,planKey:key,source:line(draft.declaredSource),
            toraM:positive(draft.toraM),todaM:positive(draft.todaM),ldaM:positive(draft.ldaM)}
    }
    return {template:t,errors:[]}
}
// Explicit test-only draft button. Does not confirm or install on its own.
function syntheticDraft(stage,key,mass){
    return {planKey:key,massKg:mass?mass.massKg:null,runwayId:"DEMO-Piste / Richtung",source:"SYNTHETISCH – kein reales Handbuch",
        conditions:"Synthetisches Test-Szenario, keine realen Bedingungen",distanceBasis:"Synthetische Gesamtstreckenreferenz",
        rollM:stage==="takeoff"?320:280,totalM:stage==="takeoff"?490:450,safetyPct:20,
        declaredSource:"Synthetische Beispielstrecken",toraM:650,todaM:700,ldaM:640,corrected:false,declaredReviewed:false}
}
if(typeof module!=="undefined"&&module.exports)module.exports={validate,install,syntheticDraft,stageMass}
