.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Sampled route depiction only. No clearance or terrain avoidance calculation.
function number(v) {
    if(typeof v==="number")return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim()))return NaN
    return Number(v.trim().replace(",","."))
}
function positions(route,maxCount,preferredStep) {
    if(!Array.isArray(route)||!route.length||route.length>=maxCount||route.some(l=>!Number.isFinite(l.distance)||l.distance<=0))return []
    var total=route.reduce((a,l)=>a+l.distance,0)
    if(!Number.isFinite(total))return []
    // At least each leg endpoint; approximate 0.5 NM, increase spacing to stay within budget.
    var step=Math.max(Number.isFinite(preferredStep)&&preferredStep>0?preferredStep:0.5,total/Math.max(1,maxCount-1-route.length))
    var result=[{index:0,fraction:0,distance:0}],d=0
    for(var i=0;i<route.length;i++){
        var len=route[i].distance,n=Math.ceil(len/step)
        for(var j=1;j<=n;j++)result.push({index:i,fraction:j/n,distance:d+len*j/n})
        d+=len
    }
    return result.length<=maxCount?result:[]
}
// More detailed endpoint sampling (25 m within 500 m), including immediately
// before/after the 100 m exception. Elsewhere aim for 0.25 NM, bounded by budget.
function terrainPositions(route,maxCount){
    var base=positions(route,maxCount,0.25)
    if(!base.length)return base
    var total=route.reduce((a,l)=>a+l.distance,0),extras=[]
    for(var m of [99,100,101,50,25,75,125,150,175,200,225,250,275,300,325,350,375,400,425,450,475,500]){
        for(var d of [m/1852,total-m/1852])
            if(d>0&&d<total&&!extras.some(p=>Math.abs(p-d)<1e-8))extras.push(d)
    }
    var reserved=positions(route,maxCount-extras.length,0.25)
    if(reserved.length)base=reserved
    for(var d of extras){
        if(base.length>=maxCount)break
        if(base.some(p=>Math.abs(p.distance-d)<1e-8))continue
        var start=0
        for(var i=0;i<route.length;i++){
            var len=route[i].distance
            if(d<=start+len){
                base.push({index:i,fraction:(d-start)/len,distance:d})
                break
            }
            start+=len
        }
    }
    return base.sort((a,b)=>a.distance-b.distance)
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


// Visual categories only; no effect on the underlying airspace conflict evaluation.
function displayStyle(category) {
    var c=String(category||"").toUpperCase()
    if(/RESTRICT|DANGER|PROHIBIT|^R$|^P$/.test(c))return {fill:"rgba(220,38,38,0.12)",line:"#b91c1c",label:"R/P/D",info:false}
    if(/FIR|FIS|^G$|^E$|^F$|RMZ|TMZ|^AREA$/.test(c))return {fill:"rgba(100,116,139,0.04)",line:"#64748b",label:c,info:/FIR|FIS/.test(c)}
    if(/CTR|^D$/.test(c))return {fill:"rgba(147,51,234,0.12)",line:"#7e22ce",label:c,info:false}
    if(/^C$|^B$|^A$|TMA/.test(c))return {fill:"rgba(37,99,235,0.12)",line:"#2563eb",label:c,info:false}
    if(/PARA|GLID|SPORT|TRA|TSA/.test(c))return {fill:"rgba(234,88,12,0.12)",line:"#c2410c",label:c,info:false}
    return {fill:"rgba(13,148,136,0.09)",line:"#0f766e",label:c||"?",info:false}
}
// CTR/class D and other controlled or special-use regions must not lose
// their labels to broad background E/G bands. Keep the source category.
function regionPriority(region){
    var c=String(region.category||"").toUpperCase(),name=String(region.name||"").toUpperCase()
    if(c==="CTR"||c==="D"||/\bCTR\b/.test(name))return 4
    if(/RESTRICT|DANGER|PROHIBIT|^R$|^P$/.test(c))return 3
    if(/^[ABC]$|TMA/.test(c))return 2
    if(/FIR|FIS|^G$|^E$|^F$|RMZ|TMZ|^AREA$/.test(c))return 0
    return 1
}
function regionLabel(region){
    var c=String(region.category||"").toUpperCase(),name=String(region.name||"")
    if(c==="CTR"&&/\bCTR\b/i.test(name))return name
    return (c?c+" ":"")+name
}
function regionWidth(region){
    return region.parts[region.parts.length-1].right-region.parts[0].left
}
function paintOrder(regions){
    return regions.slice().sort((a,b)=>regionPriority(a)-regionPriority(b)||regionWidth(b)-regionWidth(a))
}
function labelOrder(regions){
    return regions.slice().sort((a,b)=>regionPriority(b)-regionPriority(a)||regionWidth(b)-regionWidth(a))
}
function waypointStations(route) {
    if(!route||!route.length)return []
    var result=[{distance:0,name:route[0].startName||"Start"}],d=0
    for(var l of route){if(!Number.isFinite(l.distance)||l.distance<=0)return [];d+=l.distance;result.push({distance:d,name:l.endName||"WP"})}
    return result
}

// Merge consecutive sampled bands into separate continuous regions. Missing
// samples break a region; do not bridge unknown geometry. Each band's raw
// vertical limits remain attached to its label.
function airspaceRegions(samples,qnh){
    var active={},result=[]
    for(var i=0;i<(samples||[]).length;i++){
        var s=samples[i],left=i===0?s.distance:(s.distance+samples[i-1].distance)/2,
            right=i===samples.length-1?s.distance:(s.distance+samples[i+1].distance)/2
        var next={}
        for(var a of s.spaces||[]){
            var b=band(a,Number.isFinite(s.terrain)?s.terrain:NaN,qnh),style=displayStyle(a.category)
            if(!b||style.info||right<=left)continue
            var k=JSON.stringify([a.name,a.category,a.lower,a.upper,a.min,a.max])
            if(next[k])continue
            var region=active[k]||{name:a.name||a.category,category:a.category,lower:a.lower,upper:a.upper,style:style,parts:[]}
            if(!active[k])result.push(region)
            region.parts.push({left:left,right:right,lo:b.lo,hi:b.hi})
            next[k]=region
        }
        active=next
    }
    return result
}

// Display-only class hierarchy. Preserve original samples for the alert
// engine; do not hide RMZ/TMZ, danger areas or other independent overlays.
function controlledClass(region){
    return /^(A|B|C|D|CTR)$/.test(String(region.category||"").toUpperCase())||
        /\bCTR\b/i.test(String(region.name||""))&&String(region.category||"").toUpperCase()!=="E"
}
function visualRegions(samples,qnh){
    var raw=airspaceRegions(samples,qnh),controls={}
    for(var r of raw)if(controlledClass(r))for(var p of r.parts){
        var key=p.left+"|"+p.right
        if(!controls[key])controls[key]=[]
        controls[key].push(p)
    }
    var out=[]
    for(var r of raw){
        if(String(r.category||"").toUpperCase()!=="E"){out.push(r);continue}
        // Partition each E sample by all higher airspace intervals.
        var active={}
        for(var p of r.parts){
            var fragments=[{lo:p.lo,hi:p.hi,drawLo:true,drawHi:true}]
            for(var c of controls[p.left+"|"+p.right]||[]){
                var rest=[]
                for(var f of fragments){
                    if(c.hi<=f.lo||c.lo>=f.hi){rest.push(f);continue}
                    if(c.lo>f.lo)rest.push({lo:f.lo,hi:c.lo,drawLo:f.drawLo,drawHi:false})
                    if(c.hi<f.hi)rest.push({lo:c.hi,hi:f.hi,drawLo:false,drawHi:f.drawHi})
                }
                fragments=rest
            }
            var next={}
            for(var j=0;j<fragments.length;j++){
                var f=fragments[j],k=String(f.drawLo)+":"+String(f.drawHi)+":"+j
                var old=active[k],last=old&&old.parts[old.parts.length-1]
                var region=last&&last.right===p.left&&last.hi>f.lo&&last.lo<f.hi?old:
                    Object.assign({},r,{parts:[],clippedEcho:true})
                if(region!==old)out.push(region)
                region.parts.push(Object.assign({left:p.left,right:p.right},f))
                next[k]=region
            }
            active=next
        }
    }
    return out
}


