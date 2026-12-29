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
function validate(draft,stage,key,mass,partial){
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
    if(partial===true&&draft.declaredReviewed!==true)return errors
    if(!line(draft.declaredSource)||draft.declaredReviewed!==true)errors.push("Quelle und Gültigkeit der erklärten Pistenstrecken bestätigen.")
    if(stage==="takeoff"){
        const tora=positive(draft.toraM),toda=positive(draft.todaM)
        if(tora===null||toda===null||toda<tora)errors.push("TORA und TODA eingeben (TODA ≥ TORA).")
    }else if(stage==="landing"&&positive(draft.ldaM)===null)errors.push("LDA eingeben.")
    return errors
}
function install(template,input,result,stage,draft,partial){
    const key=input.context.planKey,mass=stageMass(result,stage),errors=validate(draft,stage,key,mass,partial)
    if(errors.length)return {template:template,errors:errors}
    const t=clone(template),runwayId=line(draft.runwayId)
    t.runways=t.runways||{}
    t.runways[stage]={
        reference:{applicable:true,correctedForConditions:true,stage:stage,runwayId:runwayId,planKey:key,
            massKg:mass.massKg,source:line(draft.source),conditions:line(draft.conditions),distanceBasis:line(draft.distanceBasis),
            rollM:positive(draft.rollM),totalM:positive(draft.totalM),safetyPct:number(draft.safetyPct),estimateOnly:draft.estimateOnly===true},
        declared:{reviewed:draft.declaredReviewed===true,stage:stage,runwayId:runwayId,planKey:key,source:line(draft.declaredSource),
            toraM:positive(draft.toraM),todaM:positive(draft.todaM),ldaM:positive(draft.ldaM)}
    }
    return {template:t,errors:[]}
}
// Explicit test-only draft button. Does not confirm or install on its own.
function tableDraft(draft,stage,profile,result,condition,lookup){
    const c=condition||{}, d=Object.assign({},draft)
    const mass=number(d.massKg),defaults=profile.runwayDefaults||{}
    if(!positive(mass)||!positive(defaults.referenceMass)||mass>defaults.referenceMass)return null
    if(![c.height,c.temp,c.head,c.cross,c.slope].every(finite)||c.head<0||c.cross>1e-8||c.gustDifferent||c.slope!==0)return null
    const base=lookup(profile.runwayTableJson,stage,Object.assign({},c,{mass:mass,referenceMass:defaults.referenceMass,minMass:defaults.minMass,
        surface:c.surface===2?1:c.surface}))
    if(!base||!base.match)return null
    const m=base.match,grass=c.surface===2
    if(grass&&(stage!=="takeoff"||c.grassEstimate!==true||!finite(c.grassPct)||c.grassPct<defaults.grassRollMinPct||!positive(defaults.grassRollMinPct)))return null
    if(![1,2].includes(c.surface))return null
    const factor=grass?1+c.grassPct/100:1
    d.rollM=m.roll*factor;d.totalM=m.total*factor
    d.source=m.source+(grass?" | FL95-Gras-Annahme, beide Strecken mit Faktor "+factor.toFixed(2)+"; keine bestätigte Hinderniskorrektur":"")
    d.conditions=c.height.toFixed(0)+" m Druckhöhe / "+c.temp+" °C / "+c.head.toFixed(1)+" kt Gegenwind / "+(grass?"Gras":"Hartbelag")+" / "+c.slope+" %"
    d.distanceBasis="Hinterlegte Tabellen-Gesamtstrecke (Bezugs-/Hindernishöhe und Konfiguration in Quelle prüfen)"
    d.estimateOnly=grass
    d.corrected=false
    return d
}
function syntheticDraft(stage,key,mass){
    return {planKey:key,massKg:mass?mass.massKg:null,runwayId:"DEMO-Piste / Richtung",source:"SYNTHETISCH – kein reales Handbuch",
        conditions:"Synthetisches Test-Szenario, keine realen Bedingungen",distanceBasis:"Synthetische Gesamtstreckenreferenz",
        rollM:stage==="takeoff"?320:280,totalM:stage==="takeoff"?490:450,safetyPct:20,
        declaredSource:"Synthetische Beispielstrecken",toraM:650,todaM:700,ldaM:640,corrected:false,declaredReviewed:false}
}
if(typeof module!=="undefined"&&module.exports)module.exports={validate,install,syntheticDraft,stageMass,tableDraft}
