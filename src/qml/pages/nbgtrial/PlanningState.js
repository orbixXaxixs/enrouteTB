// Standalone UI demonstration and view-model contract. No Enroute dependencies,
// no external data, no network, no operational flight calculation.
// Import in QML as "PlanningState.js" as State. Also usable in Node tests.
function finite(x) { return typeof x === "number" && Number.isFinite(x) }
function clone(x) { return JSON.parse(JSON.stringify(x)) }
function fmt(x, decimals, unit) {
    return finite(x) ? x.toFixed(decimals).replace(".", ",") + (unit ? " " + unit : "") : "—"
}
function point(id, name, x, y) { return {id:id, name:name, x:x, y:y} }
function demo() {
    return {
        version: 1, revision: 0, routeRevision: 0, scenario: "DEMO – ausschließlich synthetische Daten",
        aircraft: "DEMO-Profil", departureLocal: "10:00", altitudeFt: 2500,
        waypoints: [point("a","Demo-Start",0.15,0.73),point("b","WP NORD",0.38,0.51),
            point("c","WP OST",0.63,0.43),point("d","Demo-Ziel",0.85,0.25)],
        legAltitudes: {}, nextPoint: 1, selectedLeg: 1, selectedIssue: "airspace",
        summary: {distanceNM:56,minutes:46,requiredL:26},
        wind: {status:"demo-cache", source:"DEMO – keine Wetterdaten", requestId:null,
            requestRevision:null, sequence:0, requestCount:0, cacheRevision:0},
        issues: [
            {id:"airspace",severity:"attention",category:"Luftraum",leg:1,
                text:"Geometrischer Treffer (Demo)",detail:"Aktivierung und Freigabe nicht geprüft."},
            {id:"notam",severity:"unknown",category:"NOTAM",leg:null,
                text:"Originalbriefing nicht geprüft",detail:"Für Abflugzeit und Ziel separat prüfen."}
        ],
        briefing: {weather:"Nicht geprüft",notam:"Nicht geprüft",airfields:"Nur Demo",terrain:"Schematisch"},
        fuel: {availableL:42,requiredL:26,tripL:15,reserveL:11,marginL:16},
        mass: {takeoffKg:642,landingKg:631,cgMm:400,landingCgMm:390,shape:[[270,510],[310,680],[485,680],[500,510]]},
        runway: {
            stage:"takeoff",takeoff:{name:"Demo-Piste",needRollM:null,availableRollM:650,needTotalM:null,availableTotalM:650,
              reasons:["QNH und Temperatur fehlen.","Handbuchreferenz / Startstrecke nicht abgeleitet."]},
            landing:{name:"Demo-Ziel",needRollM:null,availableRollM:null,needTotalM:null,availableTotalM:null,reasons:["Landebedingungen und LDA nicht bestätigt."]},
            alternate:{name:"Ausweichplatz",needRollM:null,availableRollM:null,needTotalM:null,availableTotalM:null,reasons:["Kein Ausweichflugplatz ausgewählt."]}
        },
        log:[{name:"Demo-Start → WP NORD",nm:18,track:61,heading:65,gs:72,min:15},
             {name:"WP NORD → WP OST",nm:22,track:83,heading:87,gs:73,min:18},
             {name:"WP OST → Demo-Ziel",nm:16,track:54,heading:58,gs:74,min:13}],
        dirty:false, message:"Statische Beispieldaten. Keine Flugfreigabe."
    }
}
// Alterations of planning conditions invalidate derived values instead of
// substituting zero, leaving stale operational figures or triggering weather IO.
function invalidate(s, routeChanged) {
    s.revision++
    if (routeChanged) { s.routeRevision++; s.legAltitudes = {} }
    s.dirty = true
    s.summary = {distanceNM:null,minutes:null,requiredL:null}
    s.fuel = {availableL:s.fuel.availableL,requiredL:null,tripL:null,reserveL:null,marginL:null}
    s.mass = {takeoffKg:null,landingKg:null,cgMm:null,landingCgMm:null,shape:[]}
    s.log = []
    ;["takeoff","landing","alternate"].forEach(function(k) {
        s.runway[k] = Object.assign({}, s.runway[k], {
            needRollM:null,needTotalM:null,
            reasons:["Planungsgrundlage geändert – Ergebnis aus bestehendem Rechenkern neu ableiten."]
        })
    })
    s.issues = [{id:"review",severity:"unknown",category:"Briefing",leg:null,
        text:"Streckenprüfung erneut erforderlich",detail:"Keine Freigabe oder Konfliktfreiheit abgeleitet."}]
    s.selectedIssue = "review"
    s.briefing = {weather:"Erneut prüfen",notam:"Erneut prüfen",airfields:s.readOnlyRoute?"Pistenquelle separat":"Nur Demo",terrain:s.readOnlyRoute?"Nur geplantes Höhenprofil":"Schematisch"}
    // Keep cache metadata. Only the real provider may validate its applicability.
    // In-flight requests become obsolete by revision; no automatic replacement.
    s.wind.status = "check-cache"
    s.wind.requestId = null
    s.wind.requestRevision = null
    s.message = "Plan geändert. Ergebnis und Cache müssen neu geprüft werden; kein automatischer Abruf."
    return s
}
function clamp(x, a, b) { return Math.max(a,Math.min(b,x)) }
function validLeg(s, i) { return Number.isInteger(i) && i>=0 && i<s.waypoints.length-1 }
function validPoint(x,y) { return finite(x)&&finite(y)&&x>=0.02&&x<=0.98&&y>=0.04&&y<=0.96 }
function legHeight(s,i) {
    const n=s.legAltitudes[String(i)]
    return finite(n) ? n : s.altitudeFt
}
// View actions never perform IO. Only an explicit wind.request intent may
// generate one request effect, carrying a revision token.
function transition(state, action) {
    if (!state || !action || typeof action.type!=="string") return {state:state,effect:null}
    let s=clone(state), e=null, i=action.index
    switch(action.type) {
    case "route.selectLeg":
        if(!validLeg(s,i)) return {state:state,effect:null}
        s.selectedLeg=i; break
    case "route.insert":
        if(!validLeg(s,i)||!validPoint(action.x,action.y)||s.waypoints.length>=30) return {state:state,effect:null}
        s.waypoints.splice(i+1,0,point("n"+s.nextPoint,"WP "+String(s.nextPoint++).padStart(2,"0"),action.x,action.y))
        s.selectedLeg=i; invalidate(s,true); break
    case "route.movePoint":
        if(!Number.isInteger(i)||i<=0||i>=s.waypoints.length-1||!validPoint(action.x,action.y)) return {state:state,effect:null}
        if(Math.abs(s.waypoints[i].x-action.x)+Math.abs(s.waypoints[i].y-action.y)<0.001) return {state:state,effect:null}
        s.waypoints[i]=Object.assign({},s.waypoints[i],{x:action.x,y:action.y})
        invalidate(s,true); break
    case "route.reorder":
        if(!Number.isInteger(i)||!Number.isInteger(action.to)||i<=0||i>=s.waypoints.length-1||
           action.to<=0||action.to>=s.waypoints.length-1||i===action.to)return {state:state,effect:null}
        s.waypoints.splice(action.to,0,s.waypoints.splice(i,1)[0])
        s.selectedLeg=Math.min(action.to,s.waypoints.length-2);invalidate(s,true);break
    case "route.remove":
        if(!Number.isInteger(i)||i<=0||i>=s.waypoints.length-1)return {state:state,effect:null}
        s.waypoints.splice(i,1);s.selectedLeg=Math.min(s.selectedLeg,s.waypoints.length-2);invalidate(s,true);break
    case "altitude.common":
        if(!finite(action.ft)||action.ft<(s.readOnlyRoute?500:0)||action.ft>15000||action.ft===s.altitudeFt)return {state:state,effect:null}
        s.altitudeFt=action.ft;invalidate(s,false);break
    case "altitude.clearOverrides":
        if(!Object.keys(s.legAltitudes).length)return {state:state,effect:null}
        s.legAltitudes={};invalidate(s,false);break
    case "altitude.leg":
        if(!validLeg(s,i)||!finite(action.ft)||action.ft<(s.readOnlyRoute?500:0)||action.ft>15000||action.ft===legHeight(s,i))return {state:state,effect:null}
        s.legAltitudes[String(i)]=action.ft;s.selectedLeg=i;invalidate(s,false);break
    case "departure.change":
        if(typeof action.local!=="string"||!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(action.local)||s.departureLocal===action.local)return {state:state,effect:null}
        s.departureLocal=action.local;invalidate(s,false);break
    case "briefing.select":
        if(!s.issues.some(function(x){return x.id===action.id}))return {state:state,effect:null}
        s.selectedIssue=action.id
        const issue=s.issues.find(function(x){return x.id===action.id})
        if(validLeg(s,issue.leg))s.selectedLeg=issue.leg
        break
    case "runway.stage":
        if(["takeoff","landing","alternate"].indexOf(action.stage)<0)return {state:state,effect:null}
        s.runway.stage=action.stage;break
    case "wind.request":
        if(s.wind.requestId!==null)return {state:state,effect:null}
        s.wind.sequence++;s.wind.requestId=s.wind.sequence;s.wind.requestRevision=s.revision
        s.wind.status="pending";s.wind.requestCount++
        e={type:"wind.request",id:s.wind.requestId,revision:s.revision}
        break
    case "wind.result":
        if(s.wind.requestId===null||action.id!==s.wind.requestId||
           action.revision!==s.revision||action.revision!==s.wind.requestRevision)return {state:state,effect:null}
        s.wind.requestId=null;s.wind.requestRevision=null
        // A demo acknowledgement never creates or validates meteorological data.
        s.wind.status=action.ok?"demo-cache":"unavailable"
        if(action.ok)s.wind.cacheRevision=s.revision
        s.message=action.ok?"Demo-Abruf bestätigt; es wurden keine Wetterdaten geladen.":"Demo-Abruf fehlgeschlagen."
        break
    case "demo.reset":
        // Preserve the request sequence to prevent a delayed completion from
        // the previous demo session accepting a new request with the same id.
        let reset=demo();reset.wind.sequence=s.wind.sequence;reset.wind.requestCount=s.wind.requestCount
        reset.revision=s.revision+1;reset.routeRevision=s.routeRevision+1
        reset.wind.cacheRevision=reset.revision
        s=reset;break
    default: return {state:state,effect:null}
    }
    return {state:s,effect:e}
}
function displayWind(w) {
    if(w.status==="pending")return "Abruf läuft…"
    if(w.status==="check-cache")return "Cache prüfen"
    if(w.status==="unavailable")return "Nicht verfügbar"
    return "DEMO · Cache"
}
// Horizontal profile zoom, independent of flight heights and route state.
function profileWindow(total,zoom,start){
    if(!finite(total)||total<=0)return {start:0,end:0,span:0,zoom:1}
    const z=finite(zoom)?clamp(zoom,1,32):1,span=total/z
    const a=clamp(finite(start)?start:0,0,total-span)
    return {start:a,end:a+span,span:span,zoom:z}
}
function profileZoom(total,zoom,start,nextZoom,anchor){
    const old=profileWindow(total,zoom,start),fraction=finite(anchor)?clamp(anchor,0,1):.5
    if(!old.span)return old
    const next=profileWindow(total,nextZoom,0)
    return profileWindow(total,next.zoom,old.start+old.span*fraction-next.span*fraction)
}
// Distances share a single scale. Missing declared distances remain unknown.
function runwayGraph(result){
    if(!result)return null
    const available=v=>finite(v)&&v>0?v:null
    const piste=result.piste||{},length=available(piste.lengthM),width=available(piste.widthM)
    const roll=available(result.needRollM),total=available(result.needTotalM)
    const validNeeds=roll!==null&&total!==null&&total>=roll
    const rows=[{name:"Roll / TORA",need:validNeeds?roll:null,available:available(result.availableRollM)},
        {name:"Gesamt / TODA",need:validNeeds?total:null,available:available(result.availableTotalM)}]
    const scale=Math.max(length||0,...rows.map(r=>Math.max(r.need||0,r.available||0)))
    if(scale<=0)return null
    return {scale:scale,length:length,width:width,id:piste.id||result.runwayId||"",oppositeId:piste.oppositeId||"",
        surface:piste.surface,heading:piste.heading,slope:piste.slope,restricted:piste.restricted===true,
        wind:piste.wind||null,thresholdM:finite(piste.thresholdM)?piste.thresholdM:null,oppositeThresholdM:finite(piste.oppositeThresholdM)?piste.oppositeThresholdM:null,
        halfM:length===null?null:length/2,declaredOrigin:piste.declaredOrigin||"",declaredConflict:piste.declaredConflict===true,
        rows:rows.map(r=>Object.assign({},r,{needFraction:r.need===null?null:r.need/scale,availableFraction:r.available===null?null:r.available/scale,exceeds:r.available!==null&&r.need!==null&&r.need>r.available}))}
}
function runwayWindVector(w){
    if(!w||!finite(w.relative)||!finite(w.speed)||w.speed<=0)return null
    const a=w.relative*Math.PI/180
    return {dx:-Math.cos(a),dy:-Math.sin(a)}
}
function barRatio(need, available) {
    return finite(need)&&need>=0&&finite(available)&&available>0 ? clamp(need/available,0,1) : null
}
// Only render measured/planned values when the fuel balance is complete.
function fuelBarParts(fuel) {
    if(!fuel)return null
    const a=fuel.availableL,t=fuel.tripL,r=fuel.reserveL,n=fuel.requiredL
    if(![a,t,r,n].every(v=>finite(v)&&v>=0))return null
    const scale=Math.max(a,n)
    if(scale<=0||Math.abs(t+r-n)>1e-6*Math.max(1,n))return null
    const trip=clamp(t/scale,0,1),reserve=clamp(r/scale,0,1-trip)
    return {trip,reserve,surplus:Math.max(0,1-trip-reserve),stock:clamp(a/scale,0,1),
        shortage:clamp((n-a)/scale,0,1)}
}
if(typeof module!=="undefined"&&module.exports)module.exports={demo,transition,finite,fmt,legHeight,displayWind,barRatio,fuelBarParts,profileWindow,profileZoom,runwayGraph,runwayWindVector}
// Device-independent pixel-space hit test. Prioritize draggable interior
// waypoints, then route segments; endpoints are deliberately protected.
function hitTest(points,x,y,width,height,maxPx) {
    if(!Array.isArray(points)||points.length<2||![x,y,width,height,maxPx].every(finite)||width<=0||height<=0||maxPx<0)return null
    function d(px,py){return Math.hypot(x-px,y-py)}
    for(let i=0;i<points.length;i++){
        if(d(points[i].x*width,points[i].y*height)<=maxPx)
            return i===0||i===points.length-1 ? null : {kind:"point",index:i}
    }
    let best=null, dist=maxPx
    for(let i=0;i<points.length-1;i++){
        const a=points[i],b=points[i+1],ax=a.x*width,ay=a.y*height,bx=b.x*width,by=b.y*height
        const dx=bx-ax,dy=by-ay,l=dx*dx+dy*dy
        if(l<=0)continue
        const t=clamp(((x-ax)*dx+(y-ay)*dy)/l,0,1)
        const v=d(ax+t*dx,ay+t*dy)
        if(v<=dist){dist=v;best={kind:"leg",index:i}}
    }
    return best
}
if(typeof module!=="undefined"&&module.exports)module.exports.hitTest=hitTest

// Complete safe native shape when any projection binding fails. No demo
// scenario, invented distances or stale values may leak to production UI.
function unavailableNative(names,aircraft){
    const s={waypoints:(names||[]).map((name,i)=>({name:name,id:"point-"+i})),aircraft:aircraft||"Flugzeug wählen",
        isSynthetic:false,readOnlyRoute:true,presentationError:true,altitudeFt:null,legAltitudes:{},selectedLeg:-1,
        summary:{distanceNM:null,minutes:null,requiredL:null},cruiseProfiles:[],selectedCruise:null,log:[],
        fuel:{availableL:null,requiredL:null,marginL:null,tripL:null,reserveL:null,details:[]},
        mass:{takeoffKg:null,landingKg:null,cgMm:null,landingCgMm:null,shape:[],trajectory:[],status:"unknown"},
        runway:{takeoff:{needRollM:null,needTotalM:null,availableRollM:null,availableTotalM:null,reasons:[]}},
        issues:[],briefingLocations:[],briefing:{weather:"Nicht verfügbar",notam:"Nicht verfügbar",airfields:"Nicht verfügbar",terrain:"Nicht verfügbar"},
        legDistances:[],phaseTrajectory:[],windDetail:"",windSummary:"Nicht verfügbar",departureLocal:"",canUndo:false}
    return s
}
if(typeof module!=="undefined"&&module.exports)module.exports.unavailableNative=unavailableNative

