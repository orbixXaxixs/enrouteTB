.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// DWD ICON pressure-level wind via Open-Meteo. Flight planning estimates only.
// No live GPS, identifiers, aircraft data, or exact route endpoints are transmitted.
// https://open-meteo.com/en/docs/dwd-api | https://open-meteo.com/en/license
var levels=[1000,975,950,925,900,850,800,700,600,500,400,300]
var hour=3600000
var attribution="DWD ICON / Open-Meteo, CC BY 4.0 (interpoliert); https://creativecommons.org/licenses/by/4.0/"
function pressure(h) {
    return Number.isFinite(h)&&h>=-2000&&h<=30000?1013.25*Math.pow(1-0.0065*h*0.3048/288.15,5.2558797):NaN
}
function brackets(h) {
    var p=pressure(h)
    for(var i=0;i<levels.length;i++) if(Math.abs(p-levels[i])<1e-7)return {p:levels[i],lo:levels[i],hi:levels[i]}
    for(var j=1;j<levels.length;j++)if(p<levels[j-1]&&p>levels[j])return {p:p,lo:levels[j-1],hi:levels[j]}
    return null
}
function rounded(points) {
    if(!Array.isArray(points)||!points.length||points.length>30)return null
    if(points.some(p=>!p||!Number.isFinite(p.lat)||!Number.isFinite(p.lon)||Math.abs(p.lat)>90||Math.abs(p.lon)>180))return null
    return points.map(p=>({lat:Number(p.lat.toFixed(2)),lon:Number(p.lon.toFixed(2))}))
}
function request(points,h,valid,now) {
    var b=brackets(h), ps=rounded(points)
    if(!b||!ps||!Number.isFinite(valid)||!Number.isFinite(now)||valid%hour!==0||valid<Math.floor(now/hour)*hour||valid>now+49*hour)return null
    var vars=["surface_pressure"]
    ;(b.lo===b.hi?[b.lo]:[b.lo,b.hi]).forEach(x=>{vars.push("wind_speed_"+x+"hPa","wind_direction_"+x+"hPa")})
    var day=new Date(valid).toISOString().slice(0,10)
    // Only the rounded leg midpoints, pressure variables and forecast day are sent.
    var url="https://api.open-meteo.com/v1/dwd-icon?models=dwd_icon_seamless&latitude="+ps.map(p=>p.lat.toFixed(2)).join(",")+"&longitude="+ps.map(p=>p.lon.toFixed(2)).join(",")+"&cell_selection=nearest&elevation="+ps.map(()=> "nan").join(",")+"&hourly="+vars.join(",")+"&wind_speed_unit=kn&timezone=GMT&timeformat=unixtime&start_date="+day+"&end_date="+day
    return {url:url,points:ps,height:h,valid:valid}
}
function vector(from,speed) {
    if(!Number.isFinite(speed)||speed<0||speed>200||!Number.isFinite(from)||from<0||from>360)return null
    var a=from*Math.PI/180
    return {n:-speed*Math.cos(a),e:-speed*Math.sin(a)}
}
function parse(raw,req,now) {
    if(!req||!Number.isFinite(now)||!Number.isFinite(req.valid)||req.valid%hour!==0||req.valid<now-hour||req.valid>now+49*hour)return null
    var b=brackets(req.height), points=rounded(req.points), arr=Array.isArray(raw)?raw:[raw]
    if(!b||!points||arr.length!==points.length)return null
    var winds=[]
    for(var j=0;j<arr.length;j++){
        var item=arr[j], u=item&&item.hourly_units,q=item&&item.hourly
        if(!q||!u||!Array.isArray(q.time)||u.time!=="unixtime"||u.surface_pressure!=="hPa"||item.utc_offset_seconds!==0)return null
        // Model grid coordinates may differ from the requested rounded points.
        if(!Number.isFinite(item.latitude)||!Number.isFinite(item.longitude)||Math.abs(item.latitude-points[j].lat)>0.25||Math.abs((item.longitude-points[j].lon+540)%360-180)>0.5)return null
        var idx=q.time.indexOf(req.valid/1000)
        if(idx<0||!Array.isArray(q.surface_pressure)||!Number.isFinite(q.surface_pressure[idx])||q.surface_pressure[idx]<b.lo)return null
        function read(l){
            var s="wind_speed_"+l+"hPa",d="wind_direction_"+l+"hPa"
            if(u[s]!=="kn"||u[d]!=="°"||!Array.isArray(q[s])||!Array.isArray(q[d]))return null
            return vector(q[d][idx],q[s][idx])
        }
        var a=read(b.lo),c=read(b.hi)
        if(!a||!c)return null
        var f=b.lo===b.hi?0:(Math.log(b.p)-Math.log(b.lo))/(Math.log(b.hi)-Math.log(b.lo))
        winds.push({n:a.n+(c.n-a.n)*f,e:a.e+(c.e-a.e)*f})
    }
    var expires=Math.min(now+3*hour,req.valid+hour)
    if(expires<=now)return null
    return {winds:winds,height:req.height,valid:req.valid,fetched:now,expires:expires}
}
function usable(f,routeCount,height,now){
    return !!f&&Number.isFinite(now)&&Number.isFinite(f.fetched)&&Number.isFinite(f.valid)&&Number.isFinite(f.expires)&&
        f.fetched<=now&&f.expires>now&&f.height===height&&Array.isArray(f.winds)&&f.winds.length===routeCount&&
        f.winds.every(v=>v&&Number.isFinite(v.n)&&Number.isFinite(v.e)&&Math.hypot(v.n,v.e)<=200.000001)
}
