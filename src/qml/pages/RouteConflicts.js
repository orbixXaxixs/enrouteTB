.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Experimental planning observations; never a clearance or live collision alert.
var earthNM=6371008.8/1852
function finite(n){return typeof n==="number"&&Number.isFinite(n)}
function clamp(x){return Math.max(-1,Math.min(1,x))}
function textField(s,max){return typeof s==="string"&&s.trim().length>0&&s.length<=max&&!/[\x00-\x1f]/.test(s)}
function day(s){
    if(typeof s!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(s))return NaN
    var d=Date.parse(s+"T00:00:00Z")
    return Number.isFinite(d)&&new Date(d).toISOString().slice(0,10)===s?d:NaN
}
// The producer asserts provenance; the app does not authenticate the publisher.
function parseDataset(raw) {
    if(typeof raw!=="string"||raw.length>8*1024*1024)return {error:"Datei zu groß oder nicht lesbar."}
    var d
    try{d=JSON.parse(raw)}catch(e){return {error:"Ungültiges JSON."}}
    if(!d||d.format!=="enroute-obstacles-v1"||!textField(d.source,300)||!textField(d.edition,120)||
        !textField(d.coverage,300)||!textField(d.license,300)||!finite(day(d.validFrom))||!finite(day(d.validThrough))||
        day(d.validFrom)>day(d.validThrough)||!Number.isSafeInteger(d.excluded)||d.excluded<0||
        !Array.isArray(d.points)||!d.points.length||d.points.length>60000)return {error:"Metadaten, Gültigkeit oder Datensatzgröße ungültig."}
    var ids=new Set(),points=[]
    for(var i=0;i<d.points.length;i++){
        var p=d.points[i]
        if(!p||!textField(p.id,160)||ids.has(p.id)||!finite(p.lat)||Math.abs(p.lat)>90||!finite(p.lon)||Math.abs(p.lon)>180||
            !finite(p.topFtMSL)||p.topFtMSL< -2000||p.topFtMSL>40000)
            return {error:"Ungültiger oder doppelter Hindernispunkt: "+(i+1)}
        ids.add(p.id);points.push({id:p.id,lat:p.lat,lon:p.lon,topFtMSL:p.topFtMSL})
    }
    return {source:d.source,edition:d.edition,coverage:d.coverage,license:d.license,validFrom:d.validFrom,
        validThrough:d.validThrough,excluded:d.excluded,points:points}
}
function validity(d,at) {
    if(!d||!d.points)return "missing"
    if(!finite(at)||at<day(d.validFrom)||at>=day(d.validThrough)+86400000)return "outside"
    return "inDates"
}
function vec(lat,lon){
    var a=lat*Math.PI/180,b=lon*Math.PI/180
    return [Math.cos(a)*Math.cos(b),Math.cos(a)*Math.sin(b),Math.sin(a)]
}
function dot(a,b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]}
function cross(a,b){return [a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]}
function norm(a){return Math.hypot(a[0],a[1],a[2])}
function unit(a){var n=norm(a);return n>0?a.map(v=>v/n):null}
function validCoord(c){return c&&finite(c.latitude)&&Math.abs(c.latitude)<=90&&finite(c.longitude)&&Math.abs(c.longitude)<=180}
function prepareRoute(route){
    if(!Array.isArray(route)||!route.length||route.length>500)return null
    var out=[],start=0
    for(var l of route){
        if(!validCoord(l.a)||!validCoord(l.b)||!finite(l.distance)||l.distance<=0)return null
        var a=vec(l.a.latitude,l.a.longitude),b=vec(l.b.latitude,l.b.longitude),n=cross(a,b),angle=Math.atan2(norm(n),dot(a,b))
        if(angle<1e-10||angle>=Math.PI-1e-6||Math.abs(angle*earthNM-l.distance)>Math.max(.05,l.distance*.005))return null
        n=unit(n)
        if(!n)return null
        out.push({a:a,t:cross(n,a),n:n,angle:angle,length:l.distance,start:start,mid:unit(a.map((v,i)=>v+b[i]))})
        start+=l.distance
    }
    return out
}
// Exact spherical point-to-geodesic corridor interval, not a nearest-sample check.
// Every encounter along a looping route is returned. Point geometries only.
function encounters(p,legs,widthNM) {
    if(!legs||!finite(widthNM)||widthNM<=0||widthNM>10)return []
    var v=vec(p.lat,p.lon),r=widthNM/earthNM,out=[]
    for(var l of legs){
        if(dot(v,l.mid)<Math.cos(l.angle/2+r)-1e-12)continue
        var crossTrack=Math.asin(clamp(dot(v,l.n)))
        if(Math.abs(crossTrack)>r+1e-12)continue
        var along=Math.atan2(dot(v,l.t),dot(v,l.a))
        var half=Math.acos(clamp(Math.cos(r)/Math.cos(crossTrack)))
        var lo=Math.max(0,along-half),hi=Math.min(l.angle,along+half)
        if(lo>hi+1e-12)continue
        out.push({start:l.start+Math.max(0,Math.min(l.angle,lo))/l.angle*l.length,
            end:l.start+Math.max(0,Math.min(l.angle,hi))/l.angle*l.length,
            nearest:l.start+Math.max(0,Math.min(l.angle,along))/l.angle*l.length})
    }
    return out
}
// Range of the continuous, piecewise-linear QNH flight-line approximation.
function range(plan,start,end){
    if(!Array.isArray(plan)||!plan.length||!finite(start)||!finite(end)||start>end)return null
    var low=Infinity,high=-Infinity,lowAt=start,covered=start
    for(var p of plan){
        if(!finite(p.start)||!finite(p.end)||!finite(p.a)||!finite(p.b)||p.end<=p.start)return null
        if(p.end<start-1e-7)continue
        if(p.start>end+1e-7)break
        var lo=Math.max(start,p.start),hi=Math.min(end,p.end)
        if(lo>hi+1e-7)continue
        if(lo>covered+1e-6)return null
        var at=d=>p.a+(p.b-p.a)*Math.max(0,Math.min(1,(d-p.start)/(p.end-p.start)))
        var a=at(lo),b=at(hi)
        if(a<low){low=a;lowAt=lo}
        if(b<low){low=b;lowAt=hi}
        high=Math.max(high,a,b);covered=Math.max(covered,hi)
    }
    return finite(low)&&finite(high)&&covered>=end-1e-6?{low:low,high:high,lowAt:lowAt}:null
}
function obstacleHits(p,legs,width,plan,margin){
    var result=[]
    for(var e of encounters(p,legs,width)){
        var alt=range(plan,e.start,e.end)
        if(!alt)result.push({kind:"unknown",name:p.id,start:e.start,end:e.end})
        else if(alt.low-p.topFtMSL<=margin)result.push({kind:"obstacle",name:p.id,start:e.start,end:e.end,
            separation:alt.low-p.topFtMSL,height:p.topFtMSL})
    }
    return result
}
function manualHits(points,plan,margin){
    var result=[]
    for(var p of points){
        var a=range(plan,p.distance,p.distance)
        if(!a)result.push({kind:"unknown",name:p.name,start:p.distance,end:p.distance})
        else if(a.low-p.height<=margin)result.push({kind:"obstacle",name:p.name,start:p.distance,end:p.distance,separation:a.low-p.height,height:p.height})
    }
    return result
}
// User-selected planning convention: omit terrain clearance on the centreline
// for up to 100 m of takeoff/landing at a recognised aerodrome. No obstacle or
// airspace exception, no claim of clearance; missing terrain stays unknown.
function isAerodromeCategory(category){
    // CAT values used by Enroute's aviation map and waypoint icons.
    return ["AD","AD-GLD","AD-GRASS","AD-PAVED","AD-MIL","AD-MIL-GRASS","AD-MIL-PAVED","AD-UL","AD-WATER"].includes(String(category||"").toUpperCase())
}
// Only known route endpoint aerodromes with an actual displayed climb/descent
// beginning/ending at field elevation. Never extend the exception into cruise.
function groundEndpointRanges(depCategory,destCategory,depElevation,destElevation,phases,total){
    if(!Array.isArray(phases)||!phases.length||!finite(total)||total<=0)return []
    var first=phases[0],last=phases[phases.length-1],out=[]
    if(isAerodromeCategory(depCategory)&&finite(depElevation)&&finite(first.startNM)&&Math.abs(first.startNM)<1e-6&&
       finite(first.endNM)&&first.endNM>first.startNM&&finite(first.fromFtMSL)&&finite(first.toFtMSL)&&
       first.fromFtMSL<first.toFtMSL&&Math.abs(first.fromFtMSL-depElevation)<=1)
        out.push({role:"takeoff",distance:first.startNM,phaseEnd:first.endNM,level:depElevation})
    if(isAerodromeCategory(destCategory)&&finite(destElevation)&&finite(last.endNM)&&Math.abs(last.endNM-total)<1e-5&&
       finite(last.startNM)&&last.startNM<last.endNM&&finite(last.fromFtMSL)&&finite(last.toFtMSL)&&
       last.fromFtMSL>last.toFtMSL&&Math.abs(last.toFtMSL-destElevation)<=1)
        out.push({role:"landing",distance:last.endNM,phaseEnd:last.startNM,level:destElevation})
    return out
}
function expectedGroundEndpoint(distance,terrain,level,endpoints){
    return finite(distance)&&finite(terrain)&&finite(level)&&Array.isArray(endpoints)&&
        endpoints.some(e=>finite(e.distance)&&finite(e.phaseEnd)&&finite(e.level)&&
            (e.role==="takeoff"||e.role==="landing")&&
            (e.role==="takeoff"?e.phaseEnd>e.distance:e.phaseEnd<e.distance)&&
            distance>=Math.min(e.distance,e.phaseEnd)-1e-9&&distance<=Math.max(e.distance,e.phaseEnd)+1e-9&&
            Math.abs(distance-e.distance)<=100/1852+1e-9)
}
// Lateral samples are discrete. Input bands are resolved by RouteProfile.js.
function stationHits(distance,terrain,spaces,known,plan,margin,groundEndpoints){
    var alt=range(plan,distance,distance),hits=[]
    if(!alt||!finite(terrain))hits.push({kind:"unknown",name:"Gelände / Flughöhe",start:distance,end:distance})
    else if(expectedGroundEndpoint(distance,terrain,alt.low,groundEndpoints))
        hits.push({kind:"ground",name:"Geländefreiheit im Flugplatzbereich ausgenommen",start:distance,end:distance,separation:alt.low-terrain})
    else if(alt.low-terrain<=margin)hits.push({kind:"terrain",name:alt.low<=terrain?"Fluglinie an/unter Gelände":"Prüfabstand unterschritten",start:distance,end:distance,separation:alt.low-terrain})
    if(!known)hits.push({kind:"unknown",name:"Luftraumabfrage",start:distance,end:distance})
    for(var s of spaces){
        if(!s.band||!alt)hits.push({kind:"unknown",name:s.name,start:distance,end:distance})
        else if(alt.high+margin>=s.band.lo&&alt.low-margin<=s.band.hi)
            hits.push({kind:"airspace",name:s.name,start:distance,end:distance})
    }
    return hits
}
function summarize(hits,limit){
    // Merge repeated point observations (same position/nearby stations) but retain separate encounters.
    var sorted=hits.slice().sort((a,b)=>a.kind.localeCompare(b.kind)||a.name.localeCompare(b.name)||a.start-b.start)
    var out=[]
    for(var h of sorted){
        var p=out[out.length-1]
        if(p&&p.kind===h.kind&&p.name===h.name&&h.start<=p.end+1e-6){
            p.end=Math.max(p.end,h.end)
            if(finite(h.separation))p.separation=finite(p.separation)?Math.min(p.separation,h.separation):h.separation
        }else out.push(Object.assign({},h))
    }
    out.sort((a,b)=>a.start-b.start||a.kind.localeCompare(b.kind))
    return {count:out.length,items:out.slice(0,limit)}
}



// Infer only a display category from the existing catalogue ID. No invented heights.
function obstacleSymbol(id){
    var name=String(id||"").toLowerCase()
    if(/^wind(rad|kraftanlage)\b/.test(name))return "wind"
    if(/^(gebäude|gebaeude|haus|building)\b/.test(name))return "building"
    if(/^(schornstein|chimney)\b/.test(name))return "chimney"
    if(/^(funkmast|strommast|turm|mast|tower)\b/.test(name))return "mast"
    return "unknown"
}
// Projection only: one entry per encounter (including routes crossing a point twice).
// No terrain height is inferred from obstacle tops.
function profilePoints(p,legs,widthNM) {
    var out=[]
    if(!legs)return out
    for(var i=0;i<legs.length;i++){
        for(var e of encounters(p,[legs[i]],widthNM)){
            out.push({id:p.id,lat:p.lat,lon:p.lon,topFtMSL:p.topFtMSL,
                distance:e.nearest,start:e.start,end:e.end,leg:i,symbol:obstacleSymbol(p.id)})
        }
    }
    return out
}
function phasePlan(phases){
    var out=[]
    for(var p of phases||[]){
        var start=p.startNM
        if(p.steps&&p.steps.length){
            for(var step of p.steps){
                var end=start+step.distanceNM
                out.push({start:start,end:end,a:step.fromFtMSL,b:step.toFtMSL})
                start=end
            }
        }else out.push({start:start,end:p.endNM,a:p.fromFtMSL,b:p.toFtMSL})
    }
    return out
}
// A top reaching the planned altitude somewhere within the displayed corridor
// is a planning observation, never a proof of clearance or collision.
function profileObstacleIssues(points,plan){
    var out=[]
    for(var p of points||[]){
        var a=range(plan,p.start,p.end)
        if(a&&a.low<=p.topFtMSL)
            out.push({id:"obstacle-"+p.leg+"-"+p.id,category:"Hindernis",severity:"attention",leg:p.leg,
                text:p.id+" · Oberkante erreicht/geht über Fluglinie",
                detail:"Oberkante "+Math.round(p.topFtMSL)+" ft MSL · niedrigste Fluglinie im Korridor "+Math.round(a.low)+" ft MSL · Differenz "+Math.round(a.low-p.topFtMSL)+" ft. Seitlicher Abstand und tatsächliche Höhe ungeprüft.",
                firstNM:p.start,lastNM:p.end,projectionNM:p.distance,worstNM:a.lowAt,
                searchStartNM:p.start,searchEndNM:p.end,topFtMSL:p.topFtMSL,plannedFt:a.low,
                clearanceFt:a.low-p.topFtMSL,obstacleId:p.id,lat:p.lat,lon:p.lon})
    }
    return out
}
// Local viewport candidates only; no full-catalogue MapQuickItem creation.
function nearbyMapPoints(dataset,lat,lon,radiusNM,limit){
    if(!dataset||!dataset.points||!finite(lat)||!finite(lon)||!finite(radiusNM)||radiusNM<=0)return []
    var center=vec(lat,lon),r=Math.min(Math.PI,radiusNM/earthNM),cosR=Math.cos(r),out=[]
    for(var p of dataset.points){
        if(Math.abs(p.lat-lat)>r*180/Math.PI)continue
        var similarity=dot(center,vec(p.lat,p.lon))
        if(similarity>=cosR)out.push({p:p,s:similarity})
    }
    out.sort((a,b)=>b.s-a.s)
    return out.slice(0,limit).map(a=>a.p)
}


