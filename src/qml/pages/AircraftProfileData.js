.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Native aircraft library data/format helpers only. This module has no flight
// plan calculation, route, weather, runway computation or persisted output.
// Existing profile schemas and preference identities deliberately remain
// compatible with stored local aircraft documents.
function number(v) {
    if (typeof v === "number") return Number.isFinite(v) ? v : NaN
    if (typeof v !== "string" || !/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim())) return NaN
    return Number(v.trim().replace(",", "."))
}
function nonnegative(v) { return Number.isFinite(v) && v >= 0 }
function positive(v) { return Number.isFinite(v) && v > 0 }
function blankProfile() {
    return { name:"", source:"Eigene Eingabe – mit aktuellen Flugzeugunterlagen abgleichen.", empty:"", moment:"",
        maxTakeoff:"", maxLanding:"", minMass:"", knee:"", frontLow:"", frontHigh:"", aftLow:"", aftHigh:"",
        frontArm:"", rearArm:"", bagArm:"", bagMax:"", frontMax:"", rearMax:"", frontMin:"",
        density:"", tank1Capacity:"", tank1Arm:"", tank2Capacity:"", tank2Arm:"",
        tas:"", cruise:"", climb:"", descent:"", taxi:"", confirmed:false,
        perfSource:"",perfBasis:"",maxHeight:"",cLow:"",cHigh:"",cTasLow:"",cTasHigh:"",
        cFuelLow:"",cFuelHigh:"",sLow:"",sHigh:"",sRateLow:"",sRateHigh:"",sFuelLow:"",sFuelHigh:"",
        dRate:"",dFuel:"",climbTas:"",descentTas:"",cgEnvelopeJson:"",runwayTableJson:"",referenceNotes:"", planSource:"", planningCurveJson:"", planClimbMin:"", planDescMin:"", planClimbFlow:"", planDescFlow:"", planReserveMin:"", planTakeoffSafety:"", planLandingSafety:"", vyIAS:"", approachIAS:"", vneIAS:"", demonstratedCrosswind:"", grassRollMinPct:"", economyTas:"", economyFuel:"", economySource:"" }
}
function profile(data) { return Object.assign(blankProfile(), data) }
function validProfile(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw) || typeof raw.name !== "string" || !raw.name.trim() || raw.name.length>120) return null
    var p=blankProfile()
    Object.keys(p).forEach(function(k) {
        if (k==="confirmed") return
        if (["name","source","perfSource","perfBasis","cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson","planSource","economySource"].includes(k)) {
            if (typeof raw[k]==="string") p[k]=raw[k].slice(0,["cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson"].includes(k)?24000:1000)
        } else if (raw[k]!==undefined && raw[k]!==null && raw[k]!=="") {
            if (!Number.isFinite(number(raw[k]))) p[k]=""
            else p[k]=number(raw[k])
        }
    })
    p.confirmed=false // never trust an imported approval flag
    return p
}
// Portable, local-only profile documents. Units are the same as the planner.
// A profile from any file is a draft, never an operational approval.
var aircraftProfileFormat = "enroute-aircraft-profiles"
var maxProfileFileChars = 256 * 1024
var maxProfiles = 100
function strictProfile(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
    var p=blankProfile(), keys=Object.keys(raw)
    for (var k of keys) {
        if (!Object.prototype.hasOwnProperty.call(p,k)) return null
        var v=raw[k]
        if (["name","source","perfSource","perfBasis","cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson","planSource","economySource"].includes(k)) {
            if (typeof v!=="string" || v.length>(k==="name"?120:["cgEnvelopeJson","runwayTableJson","referenceNotes","planningCurveJson"].includes(k)?24000:1000)) return null
        } else if (k==="confirmed") {
            if (typeof v!=="boolean") return null
        } else if (v!=="" && !Number.isFinite(number(v))) return null
    }
    if (typeof raw.name!=="string" || !raw.name.trim() || /[\u0000-\u001f\u007f]/.test(raw.name)) return null
    p=validProfile(raw)
    if (!p) return null
    p.name=p.name.trim()
    return p
}
function profileKey(name) { return name.trim().toLowerCase() }
function validateProfileList(list) {
    if (!Array.isArray(list) || !list.length || list.length>maxProfiles) return null
    var result=[], seen=[]
    for (var raw of list) {
        var p=strictProfile(raw)
        if (!p || seen.indexOf(profileKey(p.name))>=0) return null
        seen.push(profileKey(p.name)); result.push(p)
    }
    return result
}
function parseProfileDocument(text, allowLegacy) {
    if (typeof text!=="string" || !text.length || text.length>maxProfileFileChars) return null
    try {
        var value=JSON.parse(text.replace(/^\uFEFF/,""))
        if (value && value.format===aircraftProfileFormat) {
            if (value.version!==1 || Object.keys(value).some(function(k){return ["format","version","profiles"].indexOf(k)<0})) return null
            return validateProfileList(value.profiles)
        }
        // Keep support for older raw clipboard copies, not arbitrary local files.
        return allowLegacy ? validateProfileList([value]) : null
    } catch(e) { return null }
}
function encodeProfileDocument(list) {
    var profiles=validateProfileList(list)
    if (!profiles) return null
    var result=JSON.stringify({format:aircraftProfileFormat,version:1,profiles:profiles},null,2)
    return result.length<=maxProfileFileChars ? result : null
}
// Prepare the entire change first; no partial import and no mutation of the input.
function mergeProfileDocuments(existing, incoming, replace) {
    var checked=validateProfileList(incoming)
    if (!checked || !Array.isArray(existing) || existing.length>maxProfiles) return null
    var next=existing.slice(), index=-1, added=0, replaced=0
    for (var p of checked) {
        var matches=[]
        for (var n=0;n<next.length;n++) if (profileKey(next[n].name)===profileKey(p.name)) matches.push(n)
        if (replace && matches.length>1) return null
        if (replace && matches.length===1) {
            index=matches[0]; next[index]=p; replaced++; continue
        }
        if (next.length>=maxProfiles) return null
        if (matches.length) {
            var base=p.name
            for (var suffix=2;;suffix++) {
                var tag=" ("+suffix+")", candidate=base.slice(0,120-tag.length)+tag
                if (!next.some(function(x){return profileKey(x.name)===profileKey(candidate)})) { p.name=candidate; break }
            }
        }
        index=next.length; next.push(p); added++
    }
    return {profiles:next, index:index, added:added, replaced:replaced}
}
// One authoritative active aircraft: native cruise speed/fuel consumption
// are converted to planning units; the extension contains only other fields.
function fromAircraft(aircraft) {
    var p=blankProfile(), data=aircraft && aircraft.planningData || {}
    Object.keys(p).forEach(function(k) {
        if (k!=="name" && k!=="tas" && k!=="cruise" && k!=="confirmed" && data[k]!==undefined)
            p[k]=data[k]
    })
    p.name=aircraft && aircraft.name || "Unbenanntes Luftfahrzeug"
    if (typeof data.model==="string" && data.model.trim()) p.name+=" · "+data.model.trim()
    var speed=NaN, fuel=NaN
    try { if(aircraft) speed=aircraft.cruiseSpeed.toKN() } catch(e) {}
    try { if(aircraft) fuel=aircraft.fuelConsumption.toLPH() } catch(e) {}
    p.tas=Number.isFinite(speed)?speed:""
    p.cruise=Number.isFinite(fuel)?fuel:""
    p.confirmed=data.confirmed===true
    return p
}
// Old settings are retained as a backup. Validate the entire array before saving
// any copies. A caller marks migration complete only following successful writes.
function nativePlanningValuesFit(p) {
    return (p.tas==="" || (p.tas>=10 && p.tas<=400)) &&
           (p.cruise==="" || (p.cruise>=0 && p.cruise<=300))
}
function legacySettingsProfiles(text) {
    if (!text) return []
    try {
        var list=JSON.parse(text)
        if (!Array.isArray(list) || list.length>maxProfiles) return null
        var result=[]
        for (var raw of list) {
            var p=strictProfile(raw)
            if (!p || !nativePlanningValuesFit(p)) return null
            result.push(p)
        }
        return result
    } catch(e) { return null }
}
function migrateLegacyProfiles(text, save) {
    var profiles=legacySettingsProfiles(text)
    if (!profiles) return {ok:false,count:0,error:"Ungültige bisherige Profildaten"}
    var count=0
    for (var p of profiles) {
        var error=save(p)
        if (error) return {ok:false,count:count,error:error}
        count++
    }
    return {ok:true,count:count,error:""}
}
function importAircraftEntries(text, allowLegacy) {
    if (typeof text!=="string" || text.length>maxProfileFileChars) return null
    try {
        var raw=JSON.parse(text.replace(/^\uFEFF/,""))
        var entries
        if (raw && raw.content==="aircraft") entries=[{libraryName:raw.name,aircraft:raw}]
        else if(raw && raw.format==="enroute-aircraft-library" && raw.version===1) entries=raw.aircraft
        if (entries!==undefined) {
            if (!Array.isArray(entries) || !entries.length || entries.length>maxProfiles) return null
            for (var e of entries) if (!e || typeof e.libraryName!=="string" || e.libraryName.length>120 ||
                !e.aircraft || e.aircraft.content!=="aircraft" || typeof e.aircraft.name!=="string" ||
                !e.aircraft.name.trim() || e.aircraft.name.length>120) return null
            return entries
        }
        var profiles=parseProfileDocument(text,allowLegacy)
        return profiles && profiles.every(nativePlanningValuesFit)?profiles.map(function(p){return {libraryName:p.name,legacy:p}}):null
    } catch(e) { return null }
}
function parseEnvelope(raw) {
    if(!raw)return null
    try {
        var rows=typeof raw==="string"?JSON.parse(raw):raw
        if(!Array.isArray(rows)||rows.length<2||rows.length>64)return null
        var prev=-Infinity
        for(var row of rows){
            if(!row||!positive(row.mass)||!Number.isFinite(row.front)||!Number.isFinite(row.aft)||
                row.mass<=prev||row.front>row.aft)return null
            prev=row.mass
        }
        return rows
    }catch(e){return null}
}
function validRunwayTable(raw) {
    try {
        var rows=JSON.parse(raw)
        return Array.isArray(rows)&&rows.length>0&&rows.length<=250&&rows.every(r=>
            r&&["takeoff","landing","alternate"].includes(r.stage)&&positive(r.mass)&&
            ["height","temp","head","surface","slope","roll","total"].every(k=>Number.isFinite(r[k]))&&
            [1,2].includes(r.surface)&&positive(r.roll)&&r.total>=r.roll&&
            (r.reference===undefined||typeof r.reference==="boolean")&&
            typeof r.source==="string"&&r.source.trim()&&r.source.length<=500)
    }catch(e){return false}
}
function aircraftPreferenceKey(p) {
    var legacy={}
    for(var k of Object.keys(blankProfile())){
        legacy[k]=p[k]
        if(k==="confirmed")break
    }
    return JSON.stringify(legacy)
}

