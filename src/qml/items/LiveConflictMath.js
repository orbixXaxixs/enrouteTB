.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Experimental proximity observations. Values are not validated clearance minima.
var dayMs=86400000
var defaultCategories=["A","B","C","D","CTR","R","P","DNG","SUA","TMZ","RMZ","ATZ","TIZ","TIA"]
var categories=["A","B","C","D","E","F","G","CTR","R","P","DNG","SUA","TMZ","RMZ","ATZ","TIZ","TIA","GLD","NRA","PJE","FIR","FIS","OTHER"]
function finite(x){return typeof x==="number"&&Number.isFinite(x)}
function idValid(id){return typeof id==="string"&&/^[0-9a-f]{64}$/.test(id)}
function fixValid(now,t,speed,track){return finite(now)&&finite(t)&&now-t>=-2000&&now-t<=10000&&finite(speed)&&speed>=4&&speed<=400&&finite(track)&&track>=0&&track<360}
function schedule(horizon){
    if(!finite(horizon)||horizon<30||horizon>120)return []
    var result=[]
    for(var t=0;t<horizon;t+=5)result.push(t)
    result.push(horizon)
    return result
}
function altitude(h,vs,t){
    if(!finite(h)||!finite(t)||t<0)return NaN
    if(t===0)return h
    return finite(vs)&&Math.abs(vs)<=10000?h+vs*t/60:NaN
}
function pressureFromQNH(h,qnh){
    if(!finite(h)||h< -2000||h>36089||!finite(qnh)||qnh<800||qnh>1100)return NaN
    var theta=1-0.0065*h*0.3048/288.15
    var p=qnh*Math.pow(theta,5.2558797)
    return (1-Math.pow(p/1013.25,1/5.2558797))*288.15/0.0065/0.3048
}
function pressureBound(v,terrain,qnh){
    var s=String(v===undefined||v===null?"":v).trim().toUpperCase()
    if(s==="UNL"||s==="UNLIMITED")return Infinity
    var fl=s.match(/^FL\s*(\d{1,3})$/)
    if(fl)return Number(fl[1])*100
    if(s==="SFC"||s==="GND")return pressureFromQNH(terrain,qnh)
    var m=s.match(/^(-?\d+(?:\.\d+)?)\s*(?:FT\s*)?(AGL|GND|AMSL|MSL)?$/)
    if(!m)return NaN
    var h=Number(m[1])
    return pressureFromQNH(m[2]==="AGL"||m[2]==="GND"?terrain+h:h,qnh)
}
function pressureBand(a,terrain,qnh){
    var lo=pressureBound(a.lower,terrain,qnh),hi=pressureBound(a.upper,terrain,qnh)
    if(a.min)lo=Math.max(lo,pressureBound(a.min,terrain,qnh))
    if(a.max)hi=Math.min(hi,pressureBound(a.max,terrain,qnh))
    return finite(lo)&&(finite(hi)||hi===Infinity)&&hi>lo?{lo:lo,hi:hi}:null
}
function categoryEnabled(cat,selected){
    var c=String(cat).toUpperCase()
    return Array.isArray(selected)&&selected.includes(categories.includes(c)?c:"OTHER")
}
function airspace(a,terrain,qnh,alt,margin,sec){
    if(!idValid(a.id))return null
    var b=pressureBand(a,terrain,qnh)
    var base={id:a.id,kind:"airspace",name:a.name,cat:a.category,sec:sec,lower:a.lower,upper:a.upper}
    if(!b||!finite(alt)){base.unknown=true;return base}
    if(alt+margin<b.lo||alt-margin>b.hi)return null
    base.unknown=false
    base.inside=alt>=b.lo&&alt<=b.hi
    return base
}
function terrain(ground,h,error,margin,sec){
    if(!finite(ground)||!finite(h))return null
    var separation=h-ground-(finite(error)&&error>=0?error:0)
    if(separation>margin)return null
    return {id:"terrain",kind:"terrain",name:"Gelände",sec:sec,separation:separation,unknown:!finite(error)||error<0}
}
function obstacle(id,top,h,error,margin,sec){
    if(!finite(top)||!finite(h))return null
    var separation=h-top-(finite(error)&&error>=0?error:0)
    if(separation>margin)return null
    return {id:"obstacle:"+id,kind:"obstacle",name:id,sec:sec,separation:separation,unknown:!finite(error)||error<0}
}
function mergeAlerts(list,maxCount){
    var map=Object.create(null)
    for(var a of list){
        var old=map[a.id]
        if(!old||(!a.unknown&&old.unknown)||(a.unknown===old.unknown&&a.sec<old.sec))map[a.id]=a
    }
    var sorted=Object.keys(map).map(k=>map[k]).sort((a,b)=>a.sec-b.sec||Number(a.unknown)-Number(b.unknown)||a.id.localeCompare(b.id))
    return {items:rankAlerts(sorted).slice(0,maxCount),total:sorted.length}
}
function clean24(raw,now){
    var src
    try{src=typeof raw==="string"?JSON.parse(raw):raw}catch(e){return {}}
    var out={}
    if(!src||typeof src!=="object"||Array.isArray(src)||!finite(now))return out
    for(var id of Object.keys(src).slice(0,2000)){
        var a=src[id]
        if(idValid(id)&&a&&finite(a.issued)&&finite(a.until)&&a.until-a.issued===dayMs&&a.issued<=now&&now<a.until&&
           typeof a.name==="string"&&a.name.length<=500)out[id]={issued:a.issued,until:a.until,name:a.name}
    }
    return out
}
function add24(raw,id,name,now){
    var out=clean24(raw,now)
    if(idValid(id)&&finite(now)&&Object.keys(out).length<2000)out[id]={issued:now,until:now+dayMs,name:String(name).slice(0,500)}
    return out
}
function addOnce(once,id){
    var out=Object.assign({},once)
    if(idValid(id))out[id]=0
    return out
}
// Two valid completed passes without the zone re-arm the one-time acknowledgment.
// Loss of monitoring or invalid fix re-arms rather than concealing a new conflict.
function advanceOnce(once,currentIds,complete){
    if(!complete)return {}
    var out={},set=new Set(currentIds)
    for(var id of Object.keys(once||{})){
        if(!idValid(id))continue
        var miss=set.has(id)?0:(Number(once[id])||0)+1
        if(miss<2)out[id]=miss
    }
    return out
}
function mode(a,once,records,now){
    if(a.kind!=="airspace"||!idValid(a.id))return ""
    var timed=records&&records[a.id]
    if(timed&&timed.issued<=now&&now<timed.until)return "24h"
    return once&&Object.prototype.hasOwnProperty.call(once,a.id)?"once":""
}
function targetClass(cat){return ["A","B","C","D","CTR"].includes(String(cat).toUpperCase())}
function makeActivation(sector,target,lower,upper,minutes,source,now){
    if(!sector||!target||sector.category!=="GLD"||!targetClass(target.category)||
       !idValid(sector.id)||!idValid(target.id)||sector.id===target.id||
       !finite(minutes)||minutes<1||minutes>720||!finite(now)||
       typeof source!=="string"||!source.trim()||source.length>200||
       typeof lower!=="string"||typeof upper!=="string"||!lower.trim()||!upper.trim()||
       lower.length>40||upper.length>40)return null
    // Require syntactically resolvable bounds. No guessed QNH in real evaluation.
    var b=pressureBand({lower:lower,upper:upper},0,1013.25)
    if(!b)return null
    return {sectorId:sector.id,targetId:target.id,sectorName:sector.name,targetName:target.name,
        lower:lower.trim(),upper:upper.trim(),source:source.trim(),issued:now,until:now+minutes*60000}
}
function validActivations(records,now){
    if(!Array.isArray(records)||!finite(now))return []
    return records.filter(a=>a&&idValid(a.sectorId)&&idValid(a.targetId)&&finite(a.issued)&&finite(a.until)&&
        a.until>a.issued&&a.until-a.issued<=720*60000&&a.issued<=now&&now<a.until)
}
// All conditions must be satisfied at the *same* predicted lateral/vertical
// sample. Unknown heights, changed geometry, other zones, or expiration
// leave the warning intact. Only A-D/CTR mappings, never other restrictions.
// Do not use cabin-pressure estimates to automatically suppress conflict warnings.
function sectorSourceAllowed(source){return source==="receiver"}
function sectorMask(target,zones,activations,terrain,qnh,alt,margin,now,sec){
    if(!targetClass(target.category)||!finite(alt)||!finite(margin)||!finite(now)||!finite(sec)||!Array.isArray(zones))return false
    var predicted=now+sec*1000
    for(var a of validActivations(activations,now)){
        if(a.targetId!==target.id||predicted>=a.until)continue
        var sector=zones.find(z=>z.id===a.sectorId&&z.category==="GLD")
        if(!sector)continue
        var published=pressureBand(sector,terrain,qnh),approved=pressureBand(a,terrain,qnh)
        if(!published||!approved)continue
        var lo=Math.max(published.lo,approved.lo),hi=Math.min(published.hi,approved.hi)
        if(hi>lo&&alt-margin>=lo&&alt+margin<=hi)return true
    }
    return false
}

// A bounded, recent GNSS turn hypothesis, never a replacement for the straight path.
function courseDelta(a,b){return ((b-a+540)%360)-180}
function turnRate(history,now){
    var h=history.filter(p=>finite(p.t)&&finite(p.track)&&p.track>=0&&p.track<360&&now-p.t>=0&&now-p.t<=15000)
    if(h.length<3||now-h[h.length-1].t>5000)return 0
    var rates=[]
    for(var i=1;i<h.length;i++){
        var dt=(h[i].t-h[i-1].t)/1000
        if(dt<.5||dt>8)return 0
        var r=courseDelta(h[i-1].track,h[i].track)/dt
        if(Math.abs(r)>8)return 0
        rates.push(r)
    }
    var average=rates.reduce((a,b)=>a+b,0)/rates.length
    if(Math.abs(average)<1||rates.some(r=>r*average<=0||Math.abs(r-average)>3))return 0
    return average
}
function destination(lat,lon,m,bearing){
    var rad=Math.PI/180, d=m/6371008.8, p=lat*rad,l=lon*rad,b=bearing*rad
    var q=Math.asin(Math.max(-1,Math.min(1,Math.sin(p)*Math.cos(d)+Math.cos(p)*Math.sin(d)*Math.cos(b))))
    return {latitude:q/rad,longitude:((l+Math.atan2(Math.sin(b)*Math.sin(d)*Math.cos(p),Math.cos(d)-Math.sin(p)*Math.sin(q)))/rad+540)%360-180}
}
function forecast(f,history){
    var ts=schedule(f.horizon)
    if(!ts.length||!finite(f.speed)||f.speed<4||f.speed>400||!finite(f.track)||!f.position||
       !finite(f.position.latitude)||!finite(f.position.longitude)||Math.abs(f.position.latitude)>90||Math.abs(f.position.longitude)>180)return []
    var r=turnRate(history||[],f.timestamp), paths=[]
    for(var rate of r?[0,r]:[0]){
        var p=f.position,prev=0,points=[]
        for(var t of ts){
            var heading=(f.track+rate*Math.min(t,30)+360)%360
            if(rate===0)p=destination(f.position.latitude,f.position.longitude,f.speed*t/3600*1852,f.track)
            else if(t>0)p=destination(p.latitude,p.longitude,f.speed*(t-prev)/3600*1852,
                (f.track+rate*(Math.min(t,30)+Math.min(prev,30))/2+360)%360)
            points.push({latitude:p.latitude,longitude:p.longitude,t:t,track:heading})
            prev=t
        }
        paths.push(points)
    }
    return paths
}
// Imminent terrain/obstacle/airspace first; uncertain observations are advisory.
function urgency(a){
    if(a.kind==="terrain")return a.sec<=30?0:3
    if(a.kind==="obstacle")return a.sec<=30?1:4
    if(a.kind==="airspace")return a.unknown?6:(a.sec<=30?2:5)
    return 7
}
function rankAlerts(list){
    return list.slice().sort((a,b)=>urgency(a)-urgency(b)||a.sec-b.sec||a.id.localeCompare(b.id))
}
// Only mark an observation spoken after the shared engine accepts it.
function voiceCandidate(list,spoken,now,last){
    var ranked=rankAlerts(list)
    for(var a of ranked){
        var old=spoken[a.id],priority=urgency(a)
        if(old&&old.priority<=priority)continue
        if(last&&now-last.time<15000&&priority>=last.priority)continue
        return a
    }
    return null
}
function retainSpoken(spoken,list){
    var out={}
    for(var a of list)if(Object.prototype.hasOwnProperty.call(spoken,a.id))out[a.id]=spoken[a.id]
    return out
}
