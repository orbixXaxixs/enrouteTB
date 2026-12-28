.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Vertical flight planning estimates. No terrain, obstacle, airspace or weather clearance.
function number(v) {
    if(typeof v==="number")return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))return NaN
    return Number(v.trim().replace(",","."))
}
function positive(v){return Number.isFinite(v)&&v>0}
function blank(){return {climbTas:"",descentTas:"",depFrom:"",depSpeed:"",cruiseFrom:"",cruiseSpeed:"",
    destFrom:"",destSpeed:"",source:"",mode:"manual",legWinds:[],confirmed:false}}
function vector(from,speed) {
    from=number(from);speed=number(speed)
    if(!Number.isFinite(speed)||speed<0||speed>200|| (speed>0&&(!Number.isFinite(from)||from<0||from>=360)))return null
    if(speed===0)return {n:0,e:0}
    var a=from*Math.PI/180
    return {n:-speed*Math.cos(a),e:-speed*Math.sin(a)}
}
function mix(a,b,f){return {n:a.n+(b.n-a.n)*f,e:a.e+(b.e-a.e)*f}}
function wind(v) {return {speed:Math.hypot(v.n,v.e),from:(Math.atan2(-v.e,-v.n)*180/Math.PI+360)%360}}
function triangle(tas,track,v){
    if(!positive(tas)||!Number.isFinite(track)||!v)return null
    var a=track*Math.PI/180, along=v.n*Math.cos(a)+v.e*Math.sin(a), right=-v.n*Math.sin(a)+v.e*Math.cos(a)
    if(Math.abs(right)>=tas)return null
    var correction=Math.asin(-right/tas),gs=tas*Math.cos(correction)+along
    return positive(gs)?{gs:gs,heading:(track+correction*180/Math.PI+360)%360}:null
}
// Positions use distance along actual route legs. Zero-length legs are rejected.
function calculate(route,alt,input,forecast) {
    var r={ready:false,issues:[],legs:[],markers:[],profile:[],minutes:NaN,fuel:NaN,distance:NaN}
    function fail(s){r.issues.push(s);r.legs=[];r.markers=[];r.profile=[];return r}
    if(!alt||!alt.ready)return fail("Höhenleistungsdaten zuerst vollständig bestätigen.")
    if(!input.confirmed||!String(input.source||"").trim())return fail("Windquelle und horizontale TAS für den Flug bestätigen.")
    if(!route.length||route.length>500||route.some(l=>!positive(l.distance)||!Number.isFinite(l.track)))return fail("Route ohne Nullstrecken (max. 500 Abschnitte) erforderlich.")
    var cs=number(input.climbTas),ds=number(input.descentTas)
    if((alt.climb.minutes>0&&!positive(cs))||(alt.descent.minutes>0&&!positive(ds)))return fail("Horizontale Steig-/Sink-TAS (kt) fehlt.")
    var dep=alt.climb.minutes>0?vector(input.depFrom,input.depSpeed):null, dest=alt.descent.minutes>0?vector(input.destFrom,input.destSpeed):null
    if((alt.climb.minutes>0&&!dep)||(alt.descent.minutes>0&&!dest))return fail("Gültiger Start-/Zielwind für die Höheninterpolation fehlt.")
    var winds=[]
    if(input.mode==="forecast"){
        if(!forecast||!Array.isArray(forecast.winds)||forecast.winds.length!==route.length||forecast.winds.some(v=>!v||!Number.isFinite(v.n)||!Number.isFinite(v.e)||Math.hypot(v.n,v.e)>200.000001))
            return fail("DWD-ICON-Reisewind fehlt, ist unvollständig oder abgelaufen. Kein automatischer Ersatz.")
        winds=forecast.winds
    }else if(input.mode==="manual"){
        var cw=vector(input.cruiseFrom,input.cruiseSpeed)
        if(!cw)return fail("Gültiger Reiseflugwind fehlt.")
        winds=route.map(()=>cw)
    }else if(input.mode==="perLeg"){
        if(!Array.isArray(input.legWinds)||input.legWinds.length!==route.length)return fail("Reisewind je Streckenabschnitt fehlt.")
        winds=input.legWinds.map(v=>v?vector(v.from,v.speed):null)
        if(winds.some(v=>!v))return fail("Gültige Reisewinde für alle Streckenabschnitte eingeben.")
    }else return fail("Windmodus wählen.")
    var total=route.reduce((a,l)=>a+l.distance,0)
    if(!positive(total))return fail("Ungültige Gesamtstrecke.")
    var start={i:0,offset:0},end={i:route.length-1,offset:route[route.length-1].distance}
    var forward=[],backward=[],cruise=[]
    // Each time slice is traversed on the current leg. Split exactly at leg boundaries.
    // Backward descent follows the same forward course and wind triangle.
    function traverse(steps,cursor,phase,tas,reverse,out) {
        for(var si=0;si<steps.length;si++){
            var step=steps[reverse?steps.length-1-si:si],remaining=step.minutes
            if(!positive(remaining)||!Number.isFinite(step.fuel)||step.fuel<0)return false
            while(remaining>1e-9){
                if(cursor.i<0||cursor.i>=route.length)return false
                var l=route[cursor.i],cw=winds[cursor.i]
                if(!cw||!Number.isFinite(cw.n)||!Number.isFinite(cw.e))return false
                var room=reverse?cursor.offset:l.distance-cursor.offset
                if(room<=1e-9){cursor.i+=reverse?-1:1;if(cursor.i<0||cursor.i>=route.length)return false;cursor.offset=reverse?route[cursor.i].distance:0;continue}
                var w=phase==="Steigen"?mix(dep,cw,step.fraction):mix(cw,dest,step.fraction)
                var tri=triangle(tas,l.track,w)
                if(!tri)return false
                var dist=Math.min(room,remaining*tri.gs/60),dt=dist*60/tri.gs
                if(!positive(dist)||!positive(dt))return false
                var lo=reverse?cursor.offset-dist:cursor.offset
                var a=phase==="Steigen"?alt.atmospheres[0].pressure:alt.atmospheres[1].pressure
                var b=phase==="Steigen"?alt.atmospheres[1].pressure:alt.atmospheres[2].pressure
                var span=1/steps.length, base=step.fraction-span/2
                var elapsed=step.minutes-remaining
                var f0=reverse?base+span*(1-(elapsed+dt)/step.minutes):base+span*elapsed/step.minutes
                var f1=reverse?base+span*(1-elapsed/step.minutes):base+span*(elapsed+dt)/step.minutes
                out.push({startPressure:a+(b-a)*f0,endPressure:a+(b-a)*f1,index:cursor.i,phase:phase,offset:lo,distance:dist,minutes:dt,fuel:step.fuel*dt/step.minutes,gs:tri.gs,heading:tri.heading,track:l.track,wind:wind(w)})
                cursor.offset+=reverse?-dist:dist
                remaining-=dt
            }
        }
        return true
    }
    if(!traverse(alt.climb.steps,start,"Steigen",cs,false,forward)||!traverse(alt.descent.steps,end,"Sinken",ds,true,backward))
        return fail("Steig-/Sinkflug passt nicht auf die Route oder Winddreieck ist nicht lösbar.")
    var before=(a,b)=>a.i<b.i|| (a.i===b.i&&a.offset<=b.offset+1e-7)
    if(!before(start,end))return fail("TOC liegt hinter TOD. Niedrigere Reiseflughöhe oder andere Route planen.")
    for(var i=start.i;i<=end.i;i++){
        var l=route[i],lo=i===start.i?start.offset:0,hi=i===end.i?end.offset:l.distance,dist=hi-lo
        if(dist<=1e-9)continue
        var tri=triangle(alt.cruise.tas,l.track,winds[i])
        if(!tri)return fail("Reiseflug-Winddreieck nicht lösbar.")
        var dt=60*dist/tri.gs
        cruise.push({startPressure:alt.atmospheres[1].pressure,endPressure:alt.atmospheres[1].pressure,index:i,phase:"Reise",offset:lo,distance:dist,minutes:dt,fuel:dt*alt.cruise.flow/60,gs:tri.gs,heading:tri.heading,track:l.track,wind:wind(winds[i])})
    }
    var parts=forward.concat(cruise,backward.reverse())
    var minute=0,fuel=0,distance=0
    // Merge consecutive phase/leg slices. Heading and wind in the log are
    // representative of the first slice, not a constant steering instruction.
    for(var k=0;k<parts.length;k++){
        var p=parts[k]
        r.profile.push({startNM:distance,endNM:distance+p.distance,startPressure:p.startPressure,endPressure:p.endPressure,phase:p.phase})
        minute+=p.minutes;fuel+=p.fuel;distance+=p.distance
        var prev=r.legs[r.legs.length-1]
        if(prev&&prev.index===p.index&&prev.phase===p.phase){prev.distance+=p.distance;prev.minutes+=p.minutes;prev.fuel+=p.fuel;prev.gs=60*prev.distance/prev.minutes}
        else r.legs.push(Object.assign({name:route[p.index].name+" · "+p.phase},p))
    }
    if(!positive(minute)||!Number.isFinite(fuel)||Math.abs(distance-total)>1e-5)return fail("Phasenbilanz ungültig.")
    function marker(name,cursor){var d=cursor.offset;for(var j=0;j<cursor.i;j++)d+=route[j].distance;return {name:name,index:cursor.i,fraction:Math.max(0,Math.min(1,cursor.offset/route[cursor.i].distance)),distance:d}}
    if(alt.climb.minutes>0)r.markers.push(marker("TOC",start))
    if(alt.descent.minutes>0)r.markers.push(marker("TOD",end))
    r.ready=true;r.minutes=minute;r.distance=distance;r.fuel=fuel;r.cruiseMinutes=cruise.reduce((a,p)=>a+p.minutes,0)
    return r
}
