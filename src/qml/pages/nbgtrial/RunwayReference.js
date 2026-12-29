// Planner runway reference workflow. Selects unchanged documented table values
// or a separately identified estimate; no legacy planner imports at runtime.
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
        if(partial===true){
            if(tora===null&&toda===null||tora!==null&&toda!==null&&toda<tora)errors.push("Gültige TORA/TODA eingeben (TODA ≥ TORA).")
        }else if(tora===null||toda===null||toda<tora)errors.push("TORA und TODA eingeben (TODA ≥ TORA).")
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
// Only the pure resource-safe calculation helpers are reused from the legacy
// planner. Neither the old planner nor the D-TEST runway module is loaded.
function isPositive(v){return finite(v)&&v>0}
function validRunwayTable(raw) {
    try {
        var rows=JSON.parse(raw)
        return Array.isArray(rows)&&rows.length>0&&rows.length<=250&&rows.every(r=>
            r&&["takeoff","landing","alternate"].includes(r.stage)&&isPositive(r.mass)&&
            ["height","temp","head","surface","slope","roll","total"].every(k=>Number.isFinite(r[k]))&&
            [1,2].includes(r.surface)&&isPositive(r.roll)&&r.total>=r.roll&&
            (r.reference===undefined||typeof r.reference==="boolean")&&
            typeof r.source==="string"&&r.source.trim()&&r.source.length<=500)
    }catch(e){return false}
}
function selectRunwayPoint(raw,stage,conditions) {
    if(!validRunwayTable(raw))return null
    var candidates=JSON.parse(raw).filter(r=>r.stage===stage || (stage==="alternate"&&r.stage==="landing"))
    var keys=["mass","height","temp","head","surface","slope"]
    if(!keys.every(k=>Number.isFinite(conditions[k]))||!isPositive(conditions.mass))return null
    var exact=candidates.filter(r=>keys.every(k=>Math.abs(r[k]-conditions[k])<1e-6))
    if(exact.length)return exact.length===1?exact[0]:null
    // Opt-in published maximum-mass takeoff grid, unchanged distances.
    // No interpolation, extrapolation or correction for other conditions.
    // Only select the next higher altitude/temperature and lower headwind
    // when the profile explicitly marks the grid as suitable for this rule.
    if(stage!=="takeoff"||!isPositive(conditions.referenceMass)||!isPositive(conditions.minMass)||
        conditions.mass<conditions.minMass||conditions.mass>conditions.referenceMass||
        conditions.surface!==1||conditions.slope!==0)return null
    var grid=candidates.filter(r=>r.reference===true&&r.mass===conditions.referenceMass&&r.surface===1&&r.slope===0)
    if(!grid.length)return null
    function axis(k,up){
        var values=grid.map(r=>r[k]).sort((a,b)=>a-b), x=conditions[k]
        if(x<values[0]-1e-6||x>values[values.length-1]+1e-6)return NaN
        if(up)return values.find(v=>v>=x-1e-6)
        return values.reverse().find(v=>v<=x+1e-6)
    }
    var h=axis("height",true),t=axis("temp",true),w=axis("head",false)
    var selected=grid.filter(r=>r.height===h&&r.temp===t&&r.head===w)
    if(selected.length!==1)return null
    // Refuse incomplete or contradictory grids; do not assume monotonicity.
    var hs=[...new Set(grid.map(r=>r.height))],ts=[...new Set(grid.map(r=>r.temp))],ws=[...new Set(grid.map(r=>r.head))]
    if(grid.length!==hs.length*ts.length*ws.length||
        hs.some(h=>ts.some(t=>ws.some(w=>grid.filter(r=>r.height===h&&r.temp===t&&r.head===w).length!==1))))return null
    if(grid.some(a=>grid.some(b=>a.height<=b.height&&a.temp<=b.temp&&a.head>=b.head&&(a.roll>b.roll||a.total>b.total))))return null
    var r=selected[0]
    return Object.assign({},r,{source:r.source+" | Tabellenreferenz unverändert: "+r.mass+" kg, "+r.height+" m Druckhöhe, "+r.temp+" °C, "+r.head+" kt Gegenwind. Keine Verkürzung bei geringerer Masse; Anwendbarkeit prüfen."})
}

// Pressure altitude and wind components, using the same tested equations as
// the legacy module. Null means missing or invalid data, never zero.
function pressureAltitude(elevation,qnh) {
    if(!finite(elevation)||elevation < -500||elevation>4000||!finite(qnh)||qnh<800||qnh>1100)return NaN
    return 44330.769*(1-Math.pow(qnh/1013.25,1/5.25588)*(1-elevation/44330.769))
}
function windComponents(heading,from,speed,gust) {
    if(!finite(speed)||speed<0||!finite(gust)||gust<speed)return null
    if(gust===0)return {head:0,cross:0}
    if(!finite(heading)||heading<0||heading>=360||!finite(from)||from<0||from>=360)return null
    const a=(from-heading)*Math.PI/180
    let cos=Math.cos(a);if(Math.abs(cos)<1e-12)cos=0
    return {head:cos<0?gust*cos:speed*cos,cross:Math.abs(gust*Math.sin(a))}
}
function conditionsForDraft(draft){
    const d=draft||{},n=k=>number(d[k]),w=windComponents(n("heading"),n("windFrom"),n("windSpeed"),n("gust"))
    return {height:pressureAltitude(n("elevation"),n("qnh")),temp:n("oat"),head:w?w.head:NaN,cross:w?w.cross:NaN,
        gustDifferent:!w||n("gust")!==n("windSpeed"),surface:n("surface"),slope:n("slope"),grassPct:n("grassPct"),grassEstimate:d.grassEstimate===true}
}
// A table reference remains a pending draft until the user confirms it.
function tableDraft(draft,stage,profile,result,condition){
    const c=condition||{}, d=Object.assign({},draft)
    const mass=number(d.massKg),defaults=profile.runwayDefaults||{}
    if(!positive(mass)||!positive(defaults.referenceMass)||mass>defaults.referenceMass)return null
    if(![c.height,c.temp,c.head,c.cross,c.slope].every(finite)||c.head<0||c.cross>1e-8||c.gustDifferent||c.slope!==0)return null
    if(![1,2].includes(c.surface))return null
    const m=selectRunwayPoint(profile.runwayTableJson,stage,Object.assign({},c,{mass:mass,referenceMass:defaults.referenceMass,minMass:defaults.minMass,
        surface:1}))
    if(!m)return null
    const grass=c.surface===2
    if(grass&&(stage!=="takeoff"||c.grassEstimate!==true||!finite(c.grassPct)||c.grassPct<defaults.grassRollMinPct||!positive(defaults.grassRollMinPct)))return null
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
if(typeof module!=="undefined"&&module.exports)module.exports={validate,install,syntheticDraft,stageMass,tableDraft,conditionsForDraft,selectRunwayPoint,validRunwayTable,pressureAltitude,windComponents}

// FL95-style arithmetic: a base roll and distance over the reference obstacle,
// followed by an explicit ground-surface allowance and safety factor.
// This is an estimate, not a new AFM table or an automatic performance release.
function fl95Distances(roll,total,grass,safety){
    roll=positive(roll);total=positive(total);grass=number(grass);safety=number(safety)
    if(roll===null||total===null||total<roll||grass===null||grass<0||grass>1000||safety===null||safety<0||safety>1000)return null
    const factor=1+grass/100, margin=1+safety/100
    return {baseRollM:roll,baseTotalM:total,rollM:roll*factor,totalM:total*factor,
        needRollM:Math.ceil(roll*factor*margin-1e-9),needTotalM:Math.ceil(total*factor*margin-1e-9)}
}
function baselineForTakeoff(profile,draft){
    const defaults=profile.runwayDefaults||{},mass=number(draft.massKg)
    if(!validRunwayTable(profile.runwayTableJson)||mass===null||!positive(defaults.referenceMass)||mass>defaults.referenceMass)return null
    const rows=JSON.parse(profile.runwayTableJson).filter(r=>r.stage==="takeoff"&&r.surface===1&&r.slope===0&&r.head===0&&r.reference===true&&r.mass===defaults.referenceMass)
    const h=pressureAltitude(number(draft.elevation),number(draft.qnh)),temp=number(draft.oat)
    if(!rows.length||!finite(h)||temp===null||!positive(defaults.minMass)||mass<defaults.minMass)return null
    // Round up to a recorded height/temperature reference, with no headwind
    // credit. For below-grid inputs use the lowest recorded reference only
    // as a labelled estimate; never extrapolate beyond the upper grid limit.
    const hs=rows.map(r=>r.height).sort((a,b)=>a-b),ts=rows.map(r=>r.temp).sort((a,b)=>a-b)
    const selected=selectRunwayPoint(profile.runwayTableJson,"takeoff",{mass:mass,
        height:Math.max(h,hs[0]),temp:Math.max(temp,ts[0]),head:0,surface:1,slope:0,
        referenceMass:defaults.referenceMass,minMass:defaults.minMass})
    return selected?Object.assign({},selected,{conditions:"Tabellenbasis "+selected.mass+" kg · "+selected.height+" m Druckhöhe · "+selected.temp+" °C · 0 kt Gegenwind · ebene Hartbahn"}):null
}
// The simple planner compares entered or chart-sourced distances independently.
 // Neither a manual value nor a chart value is an operational clearance.
function declaredDistances(draft,key){
    const d=draft||{},tora=positive(d.toraM),toda=positive(d.todaM),f=d.autoRunwayFields||{}
    const conflict=tora!==null&&toda!==null&&toda<tora
    const hasManual=tora!==null&&f.toraM!==true||toda!==null&&f.todaM!==true
    const hasChart=tora!==null&&f.toraM===true||toda!==null&&f.todaM===true
    const origin=hasManual&&hasChart?"Manuelle Eingabe / Kartendaten":hasManual?"Manuelle Eingabe":hasChart?"Kartendaten":""
    // Source is optional for manually entered values. Always identify their
    // origin and keep the original-source field as an additional label.
    const extra=f.declaredSource===true?"":line(d.declaredSource)
    const source=origin?(origin+(extra?" · "+extra:"")+" · Originalangaben prüfen"):""
    return {stage:"takeoff",runwayId:line(d.runwayId),planKey:key,source:source,
        toraM:conflict?null:tora,todaM:conflict?null:toda,
        reviewed:!!line(d.runwayId)&&!conflict&&(tora!==null||toda!==null),conflict:conflict,origin:origin}
}
function simpleTakeoffDraft(draft,profile){
    const d=Object.assign({},draft),manual=d.manual===true
    const row=manual?null:baselineForTakeoff(profile,d)
    const base=manual?{roll:number(d.rollM),total:number(d.totalM),source:line(d.source),conditions:"Manuell bestimmte Grundstrecken"}:row
    const grass=d.surface===2?number(d.grassPct):d.surface===1?0:null
    if(!base||!base.source||grass===null||d.surface===2&&positive(profile.runwayDefaults&&profile.runwayDefaults.grassRollMinPct)!==null&&grass<profile.runwayDefaults.grassRollMinPct)return null
    const values=fl95Distances(base.roll,base.total,grass,d.safetyPct)
    if(!values)return null
    const declared=declaredDistances(d,d.planKey)
    return Object.assign(d,values,{source:base.source,conditions:base.conditions+" · Belagszuschlag "+grass+" % · "+(manual?"Wind/Neigung in Handbuchwerten prüfen":"tatsächlicher Wind und Neigung nicht korrigiert"),
        distanceBasis:"Grundstrecke über Handbuch-Bezugshindernis; FL95-Rechenansatz",estimateOnly:true,corrected:true,
        declaredSource:declared.source,declaredReviewed:declared.reviewed})
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{fl95Distances,baselineForTakeoff,simpleTakeoffDraft})

// Re-evaluate the saved inputs at the present takeoff mass, with a new table
// lookup. Manually entered handbook distances must be checked again after a
// mass change; never silently relabel them as applicable.
// The local draft is the fallback during startup, not a transient cache.
// A manual value (including an explicitly cleared field) always wins.
function currentTakeoffDraft(saved,mass,key,elevation,weather){
    if(!saved)return null
    const w=weather||{},m=mass&&mass.massKg
    const fallback=(k,fresh)=>saved[k==="elevation"?"manualElevation":k==="qnh"?"manualQnh":"manualOat"]===true?saved[k]:
        finite(fresh)?fresh:number(saved[k])!==null?saved[k]:""
    const freshWeather=finite(w.qnh)||finite(w.oat)
    return Object.assign({},saved,{massKg:finite(m)?m:null,planKey:key,
        elevation:fallback("elevation",elevation),qnh:fallback("qnh",w.qnh),oat:fallback("oat",w.oat),
        weatherStation:freshWeather&&w.station?w.station:saved.weatherStation||"",
        weatherTime:freshWeather&&w.time?w.time:saved.weatherTime||"",
        departureWind:w.departureWind||saved.departureWind||null})
}
// Keep automatic metadata distinct from user overrides. Legacy non-empty
// values are treated as manual; an explicitly cleared value is also manual.
function runwayDraftWithMetadata(saved,option){
    if(!saved)return null
    const d=Object.assign({},saved),flags=Object.assign({},d.autoRunwayFields||{})
    const o=option||{}
    const surface=/^(GRASS|GRAS)$/.test(o.surface||"")?2:/^(ASPH(?:ALT)?|CONC(?:RETE)?|TAR)$/.test(o.surface||"")?1:null
    const values={lengthM:positive(o.length),widthM:positive(o.width),heading:number(o.heading),slope:number(o.slope),
        surface:surface,toraM:o.restricted?null:positive(o.tora),todaM:o.restricted?null:positive(o.toda),
        thresholdM:number(o.threshold),oppositeThresholdM:number(o.oppositeThreshold)}
    for(const k of Object.keys(values)){
        const val=values[k],existing=number(d[k])
        if(flags[k]===false||flags[k]===undefined&&existing!==null&&(k!=="surface"||existing!==0))continue
        if(val!==null){d[k]=val;flags[k]=true}
        // Missing chart rows can be transient. Explicit conflicts, however,
        // invalidate the affected automatically imported value.
        const chartKey={lengthM:"length",widthM:"width",heading:"heading",slope:"slope",surface:"surface",toraM:"tora",todaM:"toda",thresholdM:"threshold",oppositeThresholdM:"oppositeThreshold"}[k]
        if(flags[k]===true&&(o[chartKey]===null||o.restricted&&(k==="toraM"||k==="todaM")))d[k]=""
    }
    if(flags.declaredSource!==false&&(!line(d.declaredSource)||flags.declaredSource===true)&&
       (flags.toraM===true&&positive(d.toraM)!==null||flags.todaM===true&&positive(d.todaM)!==null)){
        d.declaredSource="Kartendaten · Originalangaben prüfen";flags.declaredSource=true
    }
    d.autoRunwayFields=flags
    if(o.id){
        d.oppositeId=o.oppositeId||d.oppositeId||""
        d.restricted=o.restricted===true
    }
    return d
}
function runwayWind(draft){
    const d=draft||{},w=d.departureWind||{},speed=number(w.speed),gust=number(w.gust),from=number(w.from),heading=number(d.heading)
    if(speed===null||speed<0)return null
    const direction=from!==null&&from>=0&&from<360?from:null
    const course=heading!==null&&heading>=0&&heading<=360?heading%360:null
    const relative=direction!==null&&course!==null?(direction-course+360)%360:null
    const a=relative===null?null:relative*Math.PI/180
    // Components are of the reported mean wind only. Positive crosswind
    // comes from the right, negative from the left. Direction is true north.
    const clean=x=>Math.abs(x)<1e-8?0:x
    return {from:direction,speed:speed,gust:gust!==null&&gust>=speed?gust:null,variable:w.variable===true,
        station:line(w.station),time:line(w.time),exact:w.exact===true,heading:course,
        relative:speed>0?relative:null,head:speed===0?0:a===null?null:clean(speed*Math.cos(a)),
        cross:speed===0?0:a===null?null:clean(speed*Math.sin(a))}
}
// Opt-in comparison using the aircraft's documented longitudinal-wind
// grid only. It never replaces the existing estimate or its declared-distance
// comparison, and never derives a wind factor from generic speed ratios.
function experimentalWindTakeoff(draft,profile,canToggle){
    const d=draft||{},p=profile||{},enabled=d.windExperiment===true
    const out={enabled:enabled,canToggle:canToggle===true,status:enabled?"unavailable":"off",
        reason:"",needRollM:null,needTotalM:null,deltaRollM:null,deltaTotalM:null,
        usedHeadKt:null,referenceHeadKt:null,source:""}
    if(!enabled)return out
    const unavailable=reason=>Object.assign(out,{reason:reason})
    if(d.submitted!==true)return unavailable("Startleistungsdaten zuerst übernehmen.")
    if(d.manual===true)return unavailable("Manuelle Grundstrecken: bereits enthaltene Windkorrekturen unbekannt.")
    const base=baselineForTakeoff(p,d),baseline=simpleTakeoffDraft(d,p)
    if(!base||!baseline)return unavailable("Keine passende Grundstreckenreferenz.")
    const w=runwayWind(d)
    if(!w||w.variable||w.head===null||w.gust===null)
        return unavailable("Keine eindeutige Windrichtung, Böenangabe oder Pistenrichtung.")
    const components=windComponents(w.heading,w.from,w.speed,w.gust)
    if(!components)return unavailable("Bodenwind nicht bestimmbar.")
    const defaults=p.runwayDefaults||{}
    // No extra crosswind correction is assumed. A nonzero lateral component
    // needs a documented lateral reference; do not treat it as a wind limit.
    const crossRef=positive(defaults.crosswindKt)
    if(components.cross>1e-8&&(crossRef===null||components.cross>crossRef))
        return unavailable("Querwind außerhalb der hinterlegten Referenz oder keine Querwindreferenz.")
    const grid=JSON.parse(p.runwayTableJson).filter(r=>r.stage==="takeoff"&&r.reference===true&&
        r.surface===1&&r.slope===0&&r.mass===defaults.referenceMass)
    if(!grid.some(r=>r.head!==0))return unavailable("Flugzeugprofil enthält keine Wind-Tabellenwerte.")
    // A tailwind uses the reported gust if more adverse, a headwind never
    // receives gust credit. Existing selection rounds down to the next
    // documented longitudinal component; it refuses extrapolation.
    const row=selectRunwayPoint(p.runwayTableJson,"takeoff",{mass:number(d.massKg),
        height:base.height,temp:base.temp,head:components.head,surface:1,slope:0,
        referenceMass:defaults.referenceMass,minMass:defaults.minMass})
    if(!row||row.reference!==true||row.mass!==base.mass||row.height!==base.height||row.temp!==base.temp)
        return unavailable("Windkomponente liegt außerhalb der passenden Handbuchreferenzen.")
    const grass=d.surface===2?number(d.grassPct):0,values=fl95Distances(row.roll,row.total,grass,d.safetyPct)
    if(!values)return unavailable("Wind-Referenz nicht berechenbar.")
    return Object.assign(out,{status:"calculated",needRollM:values.needRollM,needTotalM:values.needTotalM,
        deltaRollM:values.needRollM-baseline.needRollM,deltaTotalM:values.needTotalM-baseline.needTotalM,
        usedHeadKt:components.head,referenceHeadKt:row.head,source:row.source})
}
function runwayMetadata(d){
    if(!d)return null
    const length=positive(d.lengthM)
    const threshold=k=>{const v=number(d[k]);return length!==null&&v!==null&&v>=0&&v<length?v:null}
    const declared=declaredDistances(d,"")
    const first=threshold("thresholdM"),last=threshold("oppositeThresholdM")
    const overlap=length!==null&&first!==null&&last!==null&&first+last>=length
    return {id:line(d.runwayId),oppositeId:line(d.oppositeId),lengthM:length,widthM:positive(d.widthM),
        heading:number(d.heading),slope:number(d.slope),surface:number(d.surface),restricted:d.restricted===true,
        thresholdM:overlap?null:first,oppositeThresholdM:overlap?null:last,
        wind:runwayWind(d),declaredConflict:declared.conflict,declaredOrigin:declared.origin}
}
function recalculateTakeoff(saved,input,result,elevation,weather){
    if(!saved||saved.submitted!==true)return null
    const m=stageMass(result,"takeoff"),d=currentTakeoffDraft(saved,m,input.context.planKey,elevation,weather)
    if(!m||d.manual===true&&(!finite(d.manualMassKg)||Math.abs(m.massKg-d.manualMassKg)>0.01))return null
    const calculated=simpleTakeoffDraft(d,input.profile)
    if(!calculated)return null
    const installed=install(input,input,result,"takeoff",calculated,true)
    return installed.errors.length?null:installed.template.runways.takeoff
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{currentTakeoffDraft,recalculateTakeoff,runwayDraftWithMetadata,runwayMetadata,runwayWind,declaredDistances,experimentalWindTakeoff})
