// Inputs supplied by the actual Enroute Qt page; no demo values, IO, or mutations.
function n(x){return typeof x==="number"&&Number.isFinite(x)?x:null}
function p(v){if(typeof v==="string"&&/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))v=Number(v.trim().replace(",","."));return n(v)}
function copy(x){return JSON.parse(JSON.stringify(x))}
function blankTemplate(profile,oldPlan,departureEpoch,depFt,destFt){
    const old=oldPlan||{}
    const loads={front:p(old.front),rear:p(old.rear),bag:p(old.bag)}
    // A documented non-existent station has exactly zero payload. Other
    // absent loads remain unknown; never assume a passenger weighs zero.
    for(const st of profile.weight.stations||[])
        if(st.maxKg===0&&loads[st.id]===null)loads[st.id]=0
    const fuel={tank1:p(old.fuel1)}
    if(profile.tanks.some(t=>t.id==="tank2"))fuel.tank2=p(old.fuel2)
    const initial=copy(profile)
    if(initial.phaseAllowance&&initial.landingAllowanceL===null)initial.landingAllowanceL=0
    return {demoOnly:false,profile:initial,
        route:{mode:profile.phaseAllowance&&n(profile.phaseAllowance.climbMin)!==null&&n(profile.phaseAllowance.descentMin)!==null&&profile.phaseAllowance.climbMin>=0&&profile.phaseAllowance.descentMin>=0&&profile.phaseAllowance.climbFlow>0&&n(profile.phaseAllowance.descentFlow)!==null&&profile.phaseAllowance.descentFlow>=0?"allowances":profile.nativeCurve?"nativeCurve":profile.planningCurve?"curve":"phased",departureElevationFtMSL:n(depFt),arrivalElevationFtMSL:n(destFt),legs:[]},
        context:{runwayReferenceSchema:2},runways:{takeoff:{},landing:{},alternate:{}},
        wind:{mode:"none",explicit:false,manual:{fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}},
        plan:{cruiseProfileId:"normal",performanceOatC:null,departureUtcSec:n(departureEpoch),loadsKg:loads,fuelUsableL:fuel,burnOrder:[],
            fuel:{contingencyPct:p(old.extraPct),alternateMode:null,holdingMin:null,finalReserveMin:p(old.reserveMin)??(profile.defaultReserveMin>0?profile.defaultReserveMin:null)}}}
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
// Provider keys use geometry, not the planner's waypoint identity.
function nativeHeightPayload(session,routeKey,legCount){
    if(!routeKey||!Number.isInteger(legCount)||legCount<1||legCount>499)return null
    const valid=v=>Number.isInteger(v)&&height(v)!==null
    const overrides={}
    let common=session.altitudeFt
    for(let i=0;i<legCount;i++){
        const ft=(session.legAltitudes||{})[String(i)]??common
        if(!valid(ft))return null
        overrides[String(i)]=ft
    }
    if(!valid(common))common=overrides["0"]
    return {routeKey:routeKey,commonFt:common,overrides:overrides}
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
function flightInput(session,template,route,routeIdentity,wind,weatherKey,now,qnh,temperatures){
    const t=copy(template)
    t.route=copy(route)
    // Draft-only lower-table estimate; strict engine clients remain bounded.
    t.route.allowLowerReferenceEstimate=true
    t.route.performanceQnh=n(qnh)
    t.route.performanceOatC=n(t.plan.performanceOatC)
    if(temperatures){
        t.route.performanceOatC=n(temperatures.fallbackC)
        t.route.performanceOatByLeg=copy(temperatures.byLeg)
    }
    t.wind=copy(wind||{mode:"none"})
    t.context={runwayReferenceSchema:2,takeoffReviewOnly:true,nowEpochSec:now,weatherKey:weatherKey||"",
        planKey:JSON.stringify([routeIdentity,session.revision||0,template.inputRevision||0,t.profile,t.route,
            t.plan,t.wind,weatherKey||""])}
    return t
}
if(typeof module!=="undefined"&&module.exports)module.exports={blankTemplate,sessionForRoute,flightInput,nativeHeights,sameHeights,nativeWind}

// Pure presentation-only analysis of installed map samples. A hit is never
// an activation, legal clearance, continuous obstacle survey, or flight release.
function lineHeightAt(sample,legs,phases){
    if(phases&&phases.length){
        const p=phases.find(x=>sample.distance>=x.startNM-1e-8&&sample.distance<=x.endNM+1e-8)
        if(!p||p.endNM<=p.startNM)return null
        if(p.steps&&p.steps.length){
            let off=p.startNM
            for(const step of p.steps){
                const end=off+step.distanceNM
                if(sample.distance<=end+1e-8)return step.fromFtMSL+(step.toFtMSL-step.fromFtMSL)*Math.max(0,Math.min(1,(sample.distance-off)/step.distanceNM))
                off=end
            }
        }
        return p.fromFtMSL+(p.toFtMSL-p.fromFtMSL)*Math.max(0,Math.min(1,(sample.distance-p.startNM)/(p.endNM-p.startNM)))
    }
    const l=legs[sample.leg]
    return l?n(l.altitudeFtMSL):null
}
function profileSummary(samples,legs,phases,pressure,bandFor,expectedGround){
    const hits={},points=samples||[],unknownBands={},airspaces={},lastHit={},firstRun={}
    let gaps=0,unknown=0,ground=0
    const terrainRuns=[]
    let terrainRun=null
    function closeTerrain(next){
        if(!terrainRun)return
        if(next&&next.leg===terrainRun.leg&&n(next.distance)!==null)
            terrainRun.searchEndNM=next.distance
        const r=terrainRun
        r.detail="Kritischste Stichprobe bei "+r.worstNM.toFixed(3)+" NM ab Start ("+Math.round(r.worstNM*1852)+" m) · Gelände "+
            Math.round(r.terrainFt)+" ft MSL · Fluglinie "+Math.round(r.plannedFt)+" ft MSL · Differenz "+
            Math.round(r.clearanceFt)+" ft. Nachbarstichproben "+r.searchStartNM.toFixed(3)+"–"+r.searchEndNM.toFixed(3)+" NM; keine exakte Geländegrenze."
        terrainRuns.push(r);terrainRun=null
    }
    function recordHit(key,s,index){
        const issue=hits[key]
        if(n(s.distance)===null)return
        if(lastHit[key]===undefined)firstRun[key]=true
        else if(lastHit[key]!==index-1)firstRun[key]=false
        if(firstRun[key])issue.lastNM=s.distance
        issue.hitCount=(issue.hitCount||0)+1
        lastHit[key]=index
    }
    for(let index=0;index<points.length;index++){
        const s=points[index]
        const level=lineHeightAt(s,legs,phases)
        const terrainKnown=n(s.terrain)!==null,levelKnown=n(level)!==null
        const excluded=terrainKnown&&typeof expectedGround==="function"&&expectedGround(s.distance,s.terrain,level)
        if(!terrainKnown)gaps++
        else if(excluded)ground++
        const bad=terrainKnown&&levelKnown&&!excluded&&n(s.distance)!==null&&level<=s.terrain
        if(terrainRun&&(!bad||terrainRun.leg!==s.leg))closeTerrain(s)
        if(bad){
            const clearance=level-s.terrain
            if(!terrainRun){
                const previous=index>0?points[index-1]:null
                const left=previous&&previous.leg===s.leg&&n(previous.distance)!==null?previous.distance:s.distance
                terrainRun={id:"terrain-"+s.leg+"-"+s.distance.toFixed(6),category:"Gelände",severity:"attention",leg:s.leg,
                    text:"Geplante Linie an/unter Gelände-Stichprobe",firstNM:s.distance,lastNM:s.distance,
                    searchStartNM:left,searchEndNM:s.distance,worstNM:s.distance,terrainFt:s.terrain,plannedFt:level,clearanceFt:clearance,hitCount:0}
            }
            terrainRun.lastNM=s.distance;terrainRun.searchEndNM=s.distance;terrainRun.hitCount++
            if(clearance<terrainRun.clearanceFt){
                terrainRun.worstNM=s.distance;terrainRun.terrainFt=s.terrain;terrainRun.plannedFt=level;terrainRun.clearanceFt=clearance
            }
        }
        if(!s.known)unknown++
        for(const a of s.spaces||[]){
            const id=JSON.stringify([a.name,a.category,a.lower,a.upper]), b=bandFor(a,n(s.terrain)===null?NaN:s.terrain,pressure)
            airspaces[id]=true
            if(!b){unknownBands[id]=true;continue}
            // Informational FIR/FIS and class G are not useful conflict items.
            if(/^(FIR|FIS|G|E)$/i.test(String(a.category)))continue
            if(n(level)!==null&&level>=b.lo&&level<=b.hi){
                const k="air-"+s.leg+"-"+id
                if(!hits[k])hits[k]={id:k,category:"Luftraum",severity:"attention",leg:s.leg,
                    text:String(a.name||a.category)+" · "+(phases&&phases.length?"Fluglinie":"Sollhöhe")+" in Stichprobe",
                    detail:String(a.lower)+" – "+String(a.upper)+" · Aktivierung, Abstände und Freigabe ungeprüft.",firstNM:s.distance,lastNM:s.distance}
                recordHit(k,s,index)
            }
        }
    }
    closeTerrain(null)
    return {count:points.length,gaps:gaps,ground:ground,unknown:unknown,unknownBands:Object.keys(unknownBands).length,
        airspaces:Object.keys(airspaces).length,issues:terrainRuns.concat(Object.values(hits))}
}
// Validated draft persistence is local only. Never restore reviewed conditions,
// prior operational calculations or revision-bound runway references.
function savedDraft(routeKey,aircraftKey,session,template,qnh){
    const t=copy(template)
    t.profile.phaseConditionsReviewed=false
    t.runways={takeoff:{},landing:{},alternate:{}}
    return {version:1,routeKey:routeKey,aircraftKey:aircraftKey,
        heights:{commonFt:session.altitudeFt,legAltitudes:copy(session.legAltitudes)},template:t,qnh:n(qnh)}
}
function matchingDraft(text,routeKey,aircraftKey){
    try{
        if(typeof text!=="string"||text.length>262144||!routeKey||!aircraftKey)return null
        const d=JSON.parse(text)
        if(d.version!==1||d.routeKey!==routeKey||d.aircraftKey!==aircraftKey||!d.template||!d.template.plan||!d.template.profile||
            !d.template.route||!d.template.wind||!d.template.wind.manual||!d.heights||!Array.isArray(d.template.profile.cruiseProfiles)||
            !Array.isArray(d.template.profile.tanks)||!d.template.profile.weight||!d.template.plan.loadsKg||!d.template.plan.fuelUsableL||
            !d.template.plan.fuel||!Array.isArray(d.template.plan.burnOrder)||!d.template.profile.climb||!d.template.profile.descent||
            !d.heights.legAltitudes)return null
        // Explicitly remove any remembered confirmations even if older draft was edited.
        d.template.profile.phaseConditionsReviewed=false
        d.template.runways={takeoff:{},landing:{},alternate:{}}
        return d
    }catch(e){return null}
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{lineHeightAt,profileSummary,savedDraft,matchingDraft})

// Stage-to-route mapping is explicit. Never use a primary endpoint as an
// alternate, or interpret a one-waypoint draft as a complete route.
function runwayWaypointIndex(stage,count){
    if(!Number.isInteger(count)||count<2)return -1
    return stage==="takeoff"?0:stage==="landing"?count-1:-1
}
if(typeof module!=="undefined"&&module.exports)module.exports.runwayWaypointIndex=runwayWaypointIndex

// Read ONLY the input fields used by the new plan. All are drafts, not stored
// weather, corrections, approval, runway outputs or calculated results.
function initialLoadPreferences(profile,key,rememberedJson,legacyJson,legacyKey,initial){
    const general=["front","reserveMin","extraPct"],specific=["rear","bag","fuel1","fuel2"],out={}
    function parse(raw){
        if(typeof raw!=="string"||!raw||raw.length>262144)return null
        try{const x=JSON.parse(raw);return x&&typeof x==="object"&&!Array.isArray(x)?x:null}catch(e){return null}
    }
    function assign(keys,source){
        if(!source||typeof source!=="object"||Array.isArray(source))return
        for(const k of keys)if(Object.prototype.hasOwnProperty.call(source,k)){
            const v=p(source[k]);out[k]=v!==null&&v>=0?v:null
        }
    }
    const saved=parse(rememberedJson)
    if(saved&&saved.version===1&&saved.general&&Array.isArray(saved.aircraft)){
        assign(general,saved.general)
        const record=saved.aircraft.slice(0,20).find(a=>a&&a.key===key&&typeof key==="string"&&key.length>0&&key.length<=8192)
        if(record)assign(specific,record.load)
    }else if(!rememberedJson){
        const legacy=parse(legacyJson)
        assign(general,legacy)
        if(typeof key==="string"&&key&&key===legacyKey)assign(specific,legacy)
    }
    assign(general.concat(specific),initial)
    if((out.reserveMin===null||out.reserveMin===undefined)&&profile&&typeof profile.planSource==="string"&&profile.planSource.trim()){
        const reserve=p(profile.planReserveMin)
        if(reserve!==null&&reserve>0)out.reserveMin=reserve
    }
    return out
}
// Physical runway data and explicitly declared directional distances are separate.
function runwayOptions(description, orientation) {
    var rows=[], byId={}
    function normalize(a){return ((a%360)+360)%360}
    function number(v){return p(v)}
    function positive(v){return v!==null&&v>0}
    function get(id){
        id=id.toUpperCase()
        if(!byId[id]){byId[id]={id:id};rows.push(byId[id])}
        return byId[id]
    }
    function merge(row,key,value){
        if(row[key]===undefined)row[key]=value
        else if(row[key]!==value)row[key]=null // conflicting records are unknown
    }
    function delta(a,b){return Math.abs(normalize(a-b+180)-180)}
    function nominal(id){return normalize(Number(id.slice(0,2))*10)}
    function reciprocal(id){
        var n=(Number(id.slice(0,2))+17)%36+1
        return String(n).padStart(2,"0")+(id[2]==="L"?"R":id[2]==="R"?"L":id[2]||"")
    }
    for(var raw of description||[]){
        if(typeof raw!=="string"||!/^RWY\s/i.test(raw))continue
        var current=null
        for(var line of raw.replace(/^RWY\s+/i,"").split(/<br\s*\/?\s*>|\n|;/i)){
            var id=line.match(/^\s*(?:RWY\s*)?(0[1-9]|[12][0-9]|3[0-6])([LCR]?)\b/i)
            if(id){
                current=get(id[1]+id[2])
                var pair=line.slice(id[0].length).match(/^\s*[/–-]\s*(0[1-9]|[12][0-9]|3[0-6])([LCR]?)\b/i)
                var physical=[current]
                if(pair){
                    physical.push(get(pair[1]+pair[2]))
                    if(reciprocal(current.id)===physical[1].id){
                        merge(current,"oppositeId",physical[1].id);merge(physical[1],"oppositeId",current.id)
                    }
                }
                var dim=line.match(/\b(\d{1,5}(?:[.,]\d+)?)\s*[x×]\s*(\d{1,4}(?:[.,]\d+)?)\s*m\b/i)
                var surface=line.match(/\b(ASPH(?:ALT)?|CONC(?:RETE)?|GRASS|GRAS|TAR|SAND|WATER|BRICK|MACAM|STONE|CORAL|CLAY|LATERITE|GRAVEL|EARTH|ICE|SNOW|RUBBER|METAL|STEEL|WOOD)\b/i)
                var restricted=/\b(?:closed|gesperrt|unsafe condition|poor condition|deformed)\b/i.test(line)
                for(var row of physical){
                    if(dim&&positive(number(dim[1]))&&positive(number(dim[2]))){
                        merge(row,"length",number(dim[1]));merge(row,"width",number(dim[2]))
                    }
                    else {
                        // Only an explicitly labelled physical length, never a declared distance.
                        var length=line.match(/\b(?:length|länge|len)\s*[:=]?\s*(\d{1,5})\s*m\b/i)
                        if(length&&positive(number(length[1])))merge(row,"length",number(length[1]))
                    }
                    if(surface)merge(row,"surface",surface[1].toUpperCase())
                    if(restricted)row.restricted=true
                }
                // Bare heading in RWY is not necessarily true north: the
                // upstream converter separately corrects ORI for variation.
                // Only explicitly true direction may be used for other strips.
                var heading=line.match(/\b(\d{1,3}(?:[.,]\d+)?)\s*°\s*(?:T\b|true\b|wahr\b)/i)
                if(heading&&number(heading[1])<=360&&delta(number(heading[1]),nominal(current.id))<45){
                    merge(current,"heading",normalize(number(heading[1])))
                    if(pair&&reciprocal(current.id)===physical[1].id)
                        merge(physical[1],"heading",normalize(number(heading[1])+180))
                }
                if(pair)current=null // shared physical row: no per-direction declared distances
            }
            if(!current)continue
            var slope=line.match(/\b(?:slope|neigung)\s*[:=]?\s*([+-]?\d+(?:[.,]\d+)?)\s*%/i)
            // Signed direction-specific gradients only; pair rows are ambiguous.
            if(slope&&Math.abs(number(slope[1]))<=100)merge(current,"slope",number(slope[1]))
            // Only explicitly direction-specific displaced landing thresholds.
            // Never infer a threshold from LDA/TORA or from a shared pair row.
            var threshold=line.match(/\b(?:DTHR|DISPLACED\s+(?:LANDING\s+)?THRESHOLD|VERSETZTE\s+(?:LANDE)?SCHWELLE)\s*[:=]?\s*(\d{1,5}(?:[.,]\d+)?)\s*m\b/i)
            if(threshold)merge(current,"threshold",number(threshold[1]))
            for(var key of ["TORA","TODA","LDA","ASDA"]){
                var match=line.match(new RegExp("\\b"+key+"\\s*[:=]?\\s*(\\d{1,5})\\s*m\\b","i"))
                if(match&&Number(match[1])>0)merge(current,key.toLowerCase(),Number(match[1]))
            }
        }
    }
    for(var row of rows)if(byId[reciprocal(row.id)]){
        var opposite=byId[reciprocal(row.id)]
        merge(row,"oppositeId",opposite.id)
        if(opposite.threshold!==undefined)merge(row,"oppositeThreshold",opposite.threshold)
    }
    // ORI represents the preferred runway only. Use it when the dataset
    // identifies exactly one physical axis, never for a different runway.
    if(Number.isFinite(orientation)&&orientation>=0&&orientation<=360&&rows.length>0&&
        rows.length<=2&&(rows.length===1||reciprocal(rows[0].id)===rows[1].id)){
        for(var row of rows){
            var h=normalize(orientation), opposite=normalize(h+180)
            if(delta(opposite,nominal(row.id))<delta(h,nominal(row.id)))h=opposite
            if(delta(h,nominal(row.id))<45&&row.heading===undefined)row.heading=h
        }
    }
    return rows
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{initialLoadPreferences,runwayOptions})

// Automatically remember only user-entered flight inputs, on this device and
// for this aircraft. Never store route geometry, calculated output, weather,
// runway approvals, or a stale aircraft profile in the preference record.
function rememberFlightInputs(raw,key,template){
    if(typeof key!=="string"||!key||key.length>8192||!template||!template.plan)return raw||""
    let records=[]
    try{const x=JSON.parse(raw||"{}");if(x.version===1&&Array.isArray(x.records))records=x.records.filter(r=>r&&typeof r.key==="string"&&r.key!==key).slice(0,19)}catch(e){}
    const plan=template.plan
    records.unshift({key:key,loadsKg:copy(plan.loadsKg),fuelUsableL:copy(plan.fuelUsableL),
        fuel:copy(plan.fuel),burnOrder:copy(plan.burnOrder),cruiseProfileId:plan.cruiseProfileId,
        flightOverrides:copy(template.flightOverrides||{})})
    return JSON.stringify({version:1,records:records})
}
function restoreFlightInputs(template,raw,key){
    let record=null
    try{if(typeof raw!=="string"||raw.length>262144||!key)return template
        const x=JSON.parse(raw);if(x.version===1&&Array.isArray(x.records))record=x.records.find(r=>r&&r.key===key)
    }catch(e){return template}
    if(!record)return template
    const t=copy(template),plan=t.plan
    function assign(target,source,k,max,min){
        if(!source||!Object.prototype.hasOwnProperty.call(source,k))return
        const v=source[k];if(v===null||n(v)!==null&&v>=min&&v<=max)target[k]=v
    }
    for(const st of t.profile.weight.stations||[])if(st.maxKg!==0)assign(plan.loadsKg,record.loadsKg,st.id,400,0)
    for(const tank of t.profile.tanks||[])assign(plan.fuelUsableL,record.fuelUsableL,tank.id,200,0)
    assign(plan.fuel,record.fuel,"contingencyPct",100,0)
    assign(plan.fuel,record.fuel,"holdingMin",300,0)
    assign(plan.fuel,record.fuel,"finalReserveMin",300,1)
    if(record.fuel&&[null,"none","route"].includes(record.fuel.alternateMode))plan.fuel.alternateMode=record.fuel.alternateMode
    if(t.profile.cruiseProfiles.some(p=>p.id===record.cruiseProfileId))plan.cruiseProfileId=record.cruiseProfileId
    if(Array.isArray(record.burnOrder)&&record.burnOrder.every(id=>t.profile.tanks.some(tank=>tank.id===id))&&new Set(record.burnOrder).size===record.burnOrder.length)plan.burnOrder=record.burnOrder.slice()
    return restoreOverrides(t,record.flightOverrides)
}
function restoreOverrides(template,overrides){
    const t=copy(template)
    const allowed={"profile.taxiL":[0,100],"profile.climb.speed.kt":[1,300],"profile.climb.rateFtMin":[1,3000],"profile.climb.fuelLph":[0,300],
        "profile.descent.speed.kt":[1,300],"profile.descent.rateFtMin":[1,3000],"profile.descent.fuelLph":[0,300],
        "profile.landingAllowanceL":[0,100],"profile.reserveFuelLph":[1,300],"plan.performanceOatC":[-80,60]}
    t.flightOverrides={}
    for(const k of Object.keys(allowed)){
        const v=overrides&&overrides[k],range=allowed[k]
        if(v!==null&&(n(v)===null||v<range[0]||v>range[1]))continue
        const parts=k.split("."),last=parts.pop();let target=t
        for(const part of parts)target=target[part]
        if(target){target[last]=v;t.flightOverrides[k]=v}
    }
    return t
}
// Compact, partial METAR presentation; preserve the complete original report
// alongside it. Unrecognized or missing elements are not guessed.
function decodeMetar(raw){
    const text=String(raw||"").toUpperCase().split(/\s+RMK\b/)[0],tokens=text.split(/\s+/),lines=[]
    const wind=tokens.map(t=>t.match(/^(\d{3}|VRB)(\d{2,3})(?:G(\d{2,3}))?(KT|MPS|KMH)$/)).find(m=>m)
    let from=null,speed=null,gust=null,variable=false
    if(wind){
        const factor=wind[4]==="MPS"?1.943844:wind[4]==="KMH"?1/1.852:1
        from=wind[1]==="VRB"||Number(wind[1])>360?null:Number(wind[1])%360
        speed=Number(wind[2])*factor;gust=wind[3]?Number(wind[3])*factor:speed
        if(gust<speed)gust=null
        variable=wind[1]==="VRB"||tokens.some(t=>/^\d{3}V\d{3}$/.test(t))
        lines.push({label:"Wind",value:speed===0?"Windstill":(wind[1]==="VRB"?"wechselnd":wind[1]+"°")+" / "+Math.round(speed)+" kt"+(gust>speed?" · Böen "+Math.round(gust)+" kt":"")})
    }
    const vis=tokens.find(t=>t==="CAVOK"||/^\d{4}(?:NDV)?$/.test(t)||/^([MP])?\d+(?:\/\d+)?SM$/.test(t))
    if(vis)lines.push({label:"Sicht",value:vis==="CAVOK"||vis.startsWith("9999")?"10 km oder mehr":/^\d{4}/.test(vis)?Number(vis.slice(0,4))+" m":vis})
    const cloud=[]
    for(const t of tokens){const m=t.match(/^(FEW|SCT|BKN|OVC|VV)(\d{3}|\/\/\/)(CB|TCU)?$/)
        if(m)cloud.push(({FEW:"Wenig",SCT:"Aufgelockert",BKN:"Durchbrochen",OVC:"Bedeckt",VV:"Vertikalsicht"})[m[1]]+" · "+(m[2]==="///"?"Höhe unbekannt":Number(m[2])*100+" ft AGL")+(m[3]?" · "+m[3]:""))
    }
    if(cloud.length)lines.push({label:"Wolken",value:cloud.join("\n")})
    else if(tokens.includes("CAVOK"))lines.push({label:"Wolken/Wetter",value:"CAVOK – keine signifikanten Wolken oder Wettererscheinungen gemäß Meldung"})
    else if(tokens.some(t=>["NSC","NCD","SKC","CLR"].includes(t)))lines.push({label:"Wolken",value:"Keine signifikanten Wolken gemeldet"})
    const temp=tokens.map(t=>t.match(/^(M?\d{2})\/(M?\d{2}|\/\/)?$/)).find(m=>m)
    let oat=null,dew=null,qnh=null
    const degrees=v=>v?Number(v.replace("M","-")):null
    if(temp){oat=degrees(temp[1]);dew=degrees(temp[2]);if(!Number.isFinite(dew))dew=null
        lines.push({label:"Temperatur / Taupunkt",value:oat+" °C / "+(dew===null?"—":dew+" °C")})}
    const q=tokens.map(t=>t.match(/^Q(\d{4})$/)).find(m=>m)
    if(q&&Number(q[1])>=800&&Number(q[1])<=1100){qnh=Number(q[1]);lines.push({label:"QNH",value:qnh+" hPa"})}
    const names={RA:"Regen",DZ:"Nieselregen",SN:"Schnee",SG:"Schneegriesel",GR:"Hagel",GS:"Graupel",FG:"Nebel",BR:"Dunst",HZ:"trockener Dunst",FU:"Rauch",DU:"Staub",SA:"Sand"}
    const wx=[]
    for(const t of tokens){const m=t.match(/^([+-]?)(VC|SH|TS|FZ|MI|BC|PR|BL|DR)?((?:RA|DZ|SN|SG|GR|GS|FG|BR|HZ|FU|DU|SA)+)$/);if(!m)continue
        const words=(m[3].match(/../g)||[]).map(k=>names[k])
        wx.push((m[1]==="-"?"Leicht ":m[1]==="+"?"Stark ":"")+(m[2]?({VC:"In der Umgebung: ",SH:"Schauer: ",TS:"Gewitter: ",FZ:"Gefrierend: ",MI:"Bodennah: ",BC:"Bänke: ",PR:"Teilweise: ",BL:"Treibend: ",DR:"Niedrig treibend: "})[m[2]]:"")+words.join(" / "))
    }
    if(tokens.includes("TS"))wx.push("Gewitter")
    if(wx.length)lines.push({label:"Wetter",value:wx.join(", ")})
    return {lines:lines,from:from,speed:speed,gust:gust,variable:variable,oat:oat,qnh:qnh}
}
// Use the ground observation for the selected departure field, never the
// enroute forecast. Retain the station and time as an explicit provenance.
function takeoffWeather(row){
    const w=Object.assign({},row||{})
    if(w.metar){
        const m=decodeMetar(w.metar)
        w.departureWind={from:m.from,speed:m.speed,gust:m.gust,variable:m.variable,
            station:w.station||"",time:w.time||"",exact:w.exact===true,distance:n(w.distance)}
    }
    return w
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{rememberFlightInputs,restoreFlightInputs,restoreOverrides,decodeMetar,takeoffWeather})

// V3 active draft: one local owner. Route keys identify ordered geometry; the
// native wind/height session is used only for the initial migration.
function readLocal(raw,max){
    try{if(typeof raw!=="string"||!raw||raw.length>(max||262144))return null
        const d=JSON.parse(raw);return d&&typeof d==="object"?d:null}catch(e){return null}
}
function pointsOf(key){
    const p=readLocal(key)
    return Array.isArray(p)&&p.length<=200?p.map(x=>JSON.stringify(Array.isArray(x)?x.slice(0,3):x)):[]
}
function explicitHeights(oldKey,newKey,common,overrides){
    const old=pointsOf(oldKey),next=pointsOf(newKey),out={}
    const h=i=>height((overrides||{})[String(i)])??height(common)
    for(let i=0;i<next.length-1;i++){
        let at=-1
        // Preserve the same ordered pair, even when inserted earlier.
        for(let j=0;j<old.length-1;j++)if(old[j]===next[i]&&old[j+1]===next[i+1]){at=j;break}
        if(at<0){
            // A split inherits the original leg's height on both sides.
            const a=old.indexOf(next[i]),b=old.indexOf(next[i+1])
            if(a>=0&&a<old.length-1&&b<0)at=a
            else if(a<0&&b>0)at=b-1
            // A merged leg uses the first constituent height; the route
            // change is visible to the pilot and must be reviewed.
            else if(a>=0&&b>a)at=a
        }
        const v=at>=0?h(at):height(common)
        if(v!==null)out[String(i)]=v
    }
    return out
}
function activeDraft(routeKey,session,template,qnh,metars,aircraftKey){
    return JSON.stringify({version:3,routeKey:routeKey,commonFt:height(session.altitudeFt),
        legAltitudes:copy(session.legAltitudes),departureUtcSec:n(template.plan.departureUtcSec),
        wind:copy(template.wind),qnh:n(qnh),metars:copy(metars||[]),aircraftKey:aircraftKey,
        mode:template.route.mode,performanceOatC:n(template.plan.performanceOatC),legWeather:copy(template.legWeather||{})})
}
function readActive(raw){
    const d=readLocal(raw)
    if(!d||d.version!==3||typeof d.routeKey!=="string"||!d.legAltitudes||!d.wind||
        !["none","forecast","manual","stillAir"].includes(d.wind.mode))return null
    return d
}
function preferredPhaseMode(profile){
    if(profile.planningCurve)return "curve"
    if(profile.nativeCurve)return "nativeCurve"
    if(profile.climb&&profile.climb.rateFtMin>0&&profile.descent&&profile.descent.rateFtMin>0)return "phased"
    const a=profile.phaseAllowance
    return a&&n(a.climbMin)!==null&&n(a.descentMin)!==null&&n(a.descentFlow)!==null&&a.climbMin>=0&&a.descentMin>=0&&a.climbFlow>0&&a.descentFlow>=0?"allowances":"phased"
}
function mergeMetars(oldRows,newRows,refreshIndex){
    return newRows.map(r=>{
        const old=(oldRows||[]).find(x=>x.key===r.key)
        return old&&old.metar&&(r.index!==refreshIndex||!r.metar)?Object.assign({},old,{index:r.index,name:r.name,role:r.role}):r
    })
}
// Raw inputs are local and never operational approvals. Keep the selected
// runway and each runway's own draft independently of the route revision.
function runwayRecord(raw,fieldKey){
    const d=readLocal(raw)
    return d&&d.version===1&&Array.isArray(d.fields)?d.fields.find(r=>r.key===fieldKey)||null:null
}
function rememberRunway(raw,fieldKey,draft){
    if(!fieldKey||!draft)return raw
    const d=readLocal(raw),fields=d&&d.version===1&&Array.isArray(d.fields)?d.fields.filter(r=>r.key!==fieldKey).slice(0,29):[]
    const prev=runwayRecord(raw,fieldKey),rows=prev&&Array.isArray(prev.rows)?prev.rows.filter(r=>r.runwayId!==draft.runwayId).slice(0,35):[]
    const r={}
    for(const k of ["runwayId","source","rollM","totalM","safetyPct","declaredSource","toraM","todaM","elevation","qnh","oat","surface","grassPct","manual","manualMassKg","manualQnh","manualOat","manualElevation","weatherStation","weatherTime","windExperiment","departureWind","thresholdM","oppositeThresholdM","submitted","lengthM","widthM","heading","slope","oppositeId","restricted","autoRunwayFields"])
        if(Object.prototype.hasOwnProperty.call(draft,k))r[k]=draft[k]
    rows.unshift(r);fields.unshift({key:fieldKey,selected:draft.runwayId,rows:rows})
    return JSON.stringify({version:1,fields:fields})
}
function runwayDraft(raw,fieldKey,id){
    const r=runwayRecord(raw,fieldKey)
    return r&&Array.isArray(r.rows)?r.rows.find(x=>x.runwayId===(id===undefined?r.selected:id))||null:null
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{explicitHeights,activeDraft,readActive,preferredPhaseMode,mergeMetars,rememberRunway,runwayDraft})

// Independent per-leg representative OAT; the weather adapter supplies a bounded
// sample at the leg midpoint. Estimated times use selected cruise TAS and the
// actual planning wind, not weather refreshes or the moving wall clock.
function legTemperatures(legs,epoch,tas,windForLeg,sample,manual,metar,overrides){
    function temperature(v){return n(v)!==null&&v>=-80&&v<=60?v:null}
    const m=temperature(manual),obs=temperature(metar)
    const fallbackC=m!==null?m:obs,fallbackSource=m!==null?"manual":obs!==null?"metar":"missing"
    const byLeg={};let elapsed=n(epoch)
    for(let i=0;i<legs.length;i++){
        const l=legs[i],w=windForLeg(l),speed=n(tas);let mid=null
        if(elapsed!==null&&speed!==null&&speed>0&&w&&(w.speedKt===0||n(w.fromDeg)!==null)&&n(w.speedKt)!==null&&w.speedKt>=0&&n(l.trackTrueDeg)!==null&&n(l.distanceNM)!==null&&l.distanceNM>0){
            const a=((w.speedKt===0?0:w.fromDeg)-l.trackTrueDeg)*Math.PI/180,cross=w.speedKt*Math.sin(a)
            const gs=Math.abs(cross)<speed?Math.sqrt(speed*speed-cross*cross)-w.speedKt*Math.cos(a):0
            if(gs>0){const duration=l.distanceNM/gs*3600;mid=elapsed+duration/2;elapsed+=duration}else elapsed=null
        }else elapsed=null
        const value=mid!==null&&n(l.altitudeFtMSL)!==null?temperature(sample(i,mid,l.altitudeFtMSL)):null
        const override=temperature(overrides&&overrides[l.id]&&overrides[l.id].oat)
        byLeg[l.id]=override!==null?{c:override,source:"manual-leg"}:{c:value!==null?value:fallbackC,source:value!==null?"forecast":fallbackSource}
    }
    return {byLeg:byLeg,fallbackC:fallbackC,complete:legs.length>0&&legs.every(l=>byLeg[l.id].c!==null)}
}
if(typeof module!=="undefined"&&module.exports)module.exports.legTemperatures=legTemperatures

 // Explicit transfer only. Use engine navlog, not recalculated average wind.
 function navigationSnapshot(result,input,now) {
     const finite=v=>typeof v==="number"&&Number.isFinite(v)
     const rows=result&&result.navlog, route=input&&input.route, wind=input&&input.wind
     if(!Array.isArray(rows)||!route||!Array.isArray(route.legs)||!rows.length||rows.length!==route.legs.length||!wind)return null
     if(!["forecast","manual","stillAir"].includes(wind.mode))return null
     if(wind.mode==="forecast"&&(!wind.validated||!finite(now)||!finite(wind.validUntilEpochSec)||wind.validUntilEpochSec<=now))return null
     const legs=[]
     for(let i=0;i<rows.length;i++){
         const l=rows[i],r=route.legs[i],w=l&&l.wind
         if(!l||!r||l.id!==r.id||!w||![l.nm,l.min,l.gs,l.plannedAltitudeFtMSL,w.fromDeg,w.speedKt].every(finite)||
             l.nm<=0||Math.abs(l.nm-r.distanceNM)>0.001||l.min<=0||l.gs<=0||l.plannedAltitudeFtMSL<0||w.fromDeg<0||w.fromDeg>=360||w.speedKt<0)return null
         const o=route.performanceOatByLeg&&route.performanceOatByLeg[l.id]
         const perf=l.cruisePerf, speed=perf&&perf.speed
         const tas=speed&&speed.basis==="TAS"?speed.kt:speed&&speed.basis==="IAS"&&l.air&&l.air.valid&&l.air.densityRatio>0?speed.kt/Math.sqrt(l.air.densityRatio):null
         legs.push({nm:l.nm,minutes:l.min,gs:l.gs,altitudeFt:l.plannedAltitudeFtMSL,
             windFrom:w.fromDeg,windKt:w.speedKt,windSource:w.source||"",heading:finite(l.heading)?l.heading:null,
             tas:finite(tas)?tas:null,fuelL:finite(l.fuelL)?l.fuelL:!Object.prototype.hasOwnProperty.call(l,"fuelL")&&finite(l.cruiseFuelL)?l.cruiseFuelL:null,
             oat: o&&finite(o.c)?o.c:null,headingKind:l.headingKind||""})
     }
     return {version:1,windMode:wind.mode,validUntil:wind.mode==="forecast"?wind.validUntilEpochSec:null,
         departure:input.plan?input.plan.departureUtcSec:null,durationKind:result.route?result.route.durationKind:"unavailable",legs}
 }
 if(typeof module!=="undefined"&&module.exports)module.exports.navigationSnapshot=navigationSnapshot

if(typeof module!=="undefined"&&module.exports)module.exports.nativeHeightPayload=nativeHeightPayload

// METAR reports bases and sky coverage, not cloud tops or layer thickness.
function cloudObservation(raw){
    const tokens=String(raw||"").toUpperCase().split(/\s+(?:RMK|TEMPO|BECMG|NOSIG)\b/)[0].replace(/=$/,"").split(/\s+/)
    const layers=[];let unknown=false
    for(const token of tokens){
        const m=/^(FEW|SCT|BKN|OVC|VV)(\d{3}|\/\/\/)(CB|TCU|\/\/\/)?$/.exec(token)
        if(!m)continue
        if(m[2]==="///"){unknown=true;continue}
        layers.push({amount:m[1],baseAglFt:Number(m[2])*100,type:m[3]==="///"?"":m[3]||""})
    }
    return {layers:layers.sort((a,b)=>a.baseAglFt-b.baseAglFt),unknown:unknown,
        limited:tokens.some(t=>["CAVOK","NSC","NCD","SKC","CLR"].includes(t))}
}
function cloudDistance(a,b){
    const rad=Math.PI/180,dy=(b.lat-a.lat)*rad,dx=(b.lon-a.lon)*rad
    const v=Math.sin(dy/2)**2+Math.cos(a.lat*rad)*Math.cos(b.lat*rad)*Math.sin(dx/2)**2
    return 3440.065*2*Math.asin(Math.sqrt(Math.max(0,Math.min(1,v))))
}
function cloudStations(rows,now){
    return (rows||[]).filter(s=>[s.lat,s.lon,s.elevationFt,s.epoch,s.expires].every(Number.isFinite)&&
        s.epoch<=now&&now<s.expires&&now-s.epoch<=5400).map(s=>Object.assign({},s,cloudObservation(s.raw)))
}
// Interpolate only compatible observations bracketing the route sample, never
// over clear/unknown reports, differing layer types or distant stations.
function cloudAt(point,stations){
    if(!point||![point.lat,point.lon].every(Number.isFinite))return {status:"unknown",layers:[],sources:[]}
    const near=stations.map(s=>({s:s,d:cloudDistance(point,s)})).filter(a=>a.d<=30).sort((a,b)=>a.d-b.d)
    if(!near.length)return {status:"unknown",layers:[],sources:[]}
    const a=near[0],b=near[1],one=a.s
    if(!one.layers.length)return {status:one.limited?"limited":"unknown",layers:[],sources:[one.station]}
    const compatible=b&&b.d<=30&&a.d>0.1&&b.d>0.1&&!one.unknown&&!b.s.unknown&&
        one.layers.length===b.s.layers.length&&one.layers.every((l,i)=>l.amount!=="VV"&&!l.type&&
            l.amount===b.s.layers[i].amount&&!b.s.layers[i].type&&
            Math.abs(l.baseAglFt+one.elevationFt-b.s.layers[i].baseAglFt-b.s.elevationFt)<=1500)&&
        Math.abs(one.epoch-b.s.epoch)<=3600&&
        (one.lat-point.lat)*(b.s.lat-point.lat)+(one.lon-point.lon)*(b.s.lon-point.lon)*Math.cos(point.lat*Math.PI/180)**2<0
    const layers=one.layers.map((l,i)=>{
        const h=l.baseAglFt+one.elevationFt
        return {amount:l.amount,type:l.type,baseFt:compatible?(h*b.d+(b.s.layers[i].baseAglFt+b.s.elevationFt)*a.d)/(a.d+b.d):h}
    })
    return {status:compatible?"interpolated":"nearest",layers:layers,sources:compatible?[one.station,b.s.station]:[one.station],
        incomplete:one.unknown}
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{cloudObservation,cloudStations,cloudAt})


// Acknowledgement is local and informational, never a clearance or suppression.
function issueFingerprint(i){
    return JSON.stringify([i.id,i.category,i.severity,i.text,i.detail,i.leg,i.firstNM,i.lastNM,i.hitCount])
}
function acknowledgementEntry(raw,scope,issue,now){
    try{
        const r=JSON.parse(raw),entry=r.entries.find(e=>e.key===issueFingerprint(issue))
        return r.scope===scope&&entry&&n(entry.at)!==null&&now>=entry.at&&now-entry.at<10800?entry.at:null
    }catch(e){return null}
}
function setAcknowledgement(raw,scope,issue,now,ack){
    let entries=[]
    try{const r=JSON.parse(raw);if(r.scope===scope&&Array.isArray(r.entries))entries=r.entries.filter(e=>n(e.at)!==null&&now>=e.at&&now-e.at<10800)}catch(e){}
    const key=issueFingerprint(issue)
    entries=entries.filter(e=>e.key!==key)
    if(ack)entries.push({key:key,at:now})
    return JSON.stringify({scope:scope,entries:entries.slice(-500)})
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{issueFingerprint,acknowledgementEntry,setAcknowledgement})


// Manual section values are scoped to one exact route and never inferred from
// partial or invalid entries. Blank resets the corresponding weather field.
function sectionWeatherEdit(record,routeKey,count,index,from,speed,oat){
    if(!routeKey||!Number.isInteger(index)||index<0||index>=count)return null
    function field(v,min,max){
        if(typeof v==="string"){
            v=v.trim()
            if(!v)return null
            if(!/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v))return undefined
            v=Number(v.replace(",","."))
        }
        return v===null?null:n(v)!==null&&v>=min&&v<=max?v:undefined
    }
    const a=field(from,0,359.999),b=field(speed,0,200),c=field(oat,-80,60)
    if(a===undefined||b===undefined||c===undefined||(a===null)!==(b===null))return null
    const entries=record&&record.routeKey===routeKey?copy(record.entries||{}):{}
    if(a===null&&c===null)delete entries[index]
    else entries[index]={fromDeg:a,speedKt:b,oat:c}
    return {routeKey:routeKey,entries:entries}
}
function sectionWeatherFor(record,routeKey,legs){
    const out={}
    if(!record||record.routeKey!==routeKey||!record.entries)return out
    for(let i=0;i<legs.length;i++){
        const r=record.entries[i]
        if(!r)continue
        const checked=sectionWeatherEdit({},routeKey,legs.length,i,r.fromDeg,r.speedKt,r.oat)
        if(checked&&checked.entries[i])out[legs[i].id]=checked.entries[i]
    }
    return out
}
function overlaySectionWind(base,overrides,legs){
    const wind=copy(base||{mode:"none"}),manualByLeg={}
    for(const l of legs){
        const o=overrides[l.id]
        if(o&&n(o.fromDeg)!==null&&n(o.speedKt)!==null)
            manualByLeg[l.id]={fromDeg:o.fromDeg,speedKt:o.speedKt,source:"Manueller Abschnittswind"}
    }
    wind.manualByLeg=manualByLeg
    if(legs.length&&legs.every(l=>manualByLeg[l.id])){wind.mode="manual";wind.explicit=true}
    return wind
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{sectionWeatherEdit,sectionWeatherFor,overlaySectionWind})

