.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Sampled route depiction only. No clearance or terrain avoidance calculation.
function number(v) {
    if(typeof v==="number")return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))return NaN
    return Number(v.trim().replace(",","."))
}
function positions(route,maxCount) {
    if(!Array.isArray(route)||!route.length||route.length>=maxCount||route.some(l=>!Number.isFinite(l.distance)||l.distance<=0))return []
    var total=route.reduce((a,l)=>a+l.distance,0)
    if(!Number.isFinite(total))return []
    // At least each leg endpoint; approximate 0.5 NM, increase spacing to stay within budget.
    var step=Math.max(0.5,total/Math.max(1,maxCount-1-route.length))
    var result=[{index:0,fraction:0,distance:0}],d=0
    for(var i=0;i<route.length;i++){
        var len=route[i].distance,n=Math.ceil(len/step)
        for(var j=1;j<=n;j++)result.push({index:i,fraction:j/n,distance:d+len*j/n})
        d+=len
    }
    return result.length<=maxCount?result:[]
}
function pressureToMSL(h,qnh) {
    qnh=number(qnh)
    if(!Number.isFinite(h)||h< -2000||h>36089||!Number.isFinite(qnh)||qnh<800||qnh>1100)return NaN
    var p=1013.25*Math.pow(1-0.0065*h*0.3048/288.15,5.2558797)
    return (1-Math.pow(p/qnh,1/5.2558797))*288.15/0.0065/0.3048
}
function bound(value,terrain,qnh) {
    var s=String(value===undefined||value===null?"":value).trim().toUpperCase()
    if(s==="GND"||s==="SFC")return terrain
    if(s==="UNL"||s==="UNLIMITED")return Infinity
    var fl=s.match(/^FL\s*(\d{1,3})$/)
    if(fl)return pressureToMSL(Number(fl[1])*100,qnh)
    var m=s.match(/^(-?\d+(?:\.\d+)?)\s*(?:FT\s*)?(AGL|GND|AMSL|MSL)?$/)
    if(!m)return NaN
    var h=Number(m[1])
    return m[2]==="AGL"||m[2]==="GND"?terrain+h:h
}
function band(a,terrain,qnh) {
    var lo=bound(a.lower,terrain,qnh),hi=bound(a.upper,terrain,qnh)
    if(a.min)lo=Math.max(lo,bound(a.min,terrain,qnh))
    if(a.max)hi=Math.min(hi,bound(a.max,terrain,qnh))
    return Number.isFinite(lo)&&(Number.isFinite(hi)||hi===Infinity)&&hi>lo?{lo:lo,hi:hi}:null
}
function obstacle(distance,height,total,name) {
    var d=number(distance),h=number(height)
    if(!Number.isFinite(d)||d<0||d>total||!Number.isFinite(h)||h< -2000||h>30000||!String(name||"").trim())return null
    return {distance:d,height:h,name:String(name).trim()}
}


// Selected MSL levels only: this is not a predicted vertical trajectory.
// In particular, do not connect altitude changes with an invented climb.
function planningLevels(route, common, overrides) {
    var rows=[],d=0
    for(var k=0;k<(route||[]).length;k++){
        var leg=route[k],h=overrides&&Object.prototype.hasOwnProperty.call(overrides,k)?number(overrides[k]):number(common)
        if(!Number.isFinite(leg.distance)||leg.distance<=0)return []
        if(Number.isFinite(h)&&h>0&&h<=15000)rows.push({start:d,end:d+leg.distance,a:h,b:h})
        d+=leg.distance
    }
    return rows
}
