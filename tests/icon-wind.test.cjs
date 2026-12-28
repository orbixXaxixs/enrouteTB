// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
function load(name){const c=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/'+name+'.js'),'utf8').replace(/^\.pragma library\s*/,''),c);return c}
const I=load('IconWind'),V=load('VerticalRoute'),A=load('AltitudePerformance'),P=load('FlightPlanning')
const near=(a,b,tol=1e-6)=>assert.ok(Math.abs(a-b)<tol,a+' != '+b)
const now=Date.UTC(2026,11,27,10),points=[{lat:10.12345,lon:20.98765},{lat:10.5,lon:21.5}],height=3000
const req=()=>I.request(points,height,now,now)
function response(r=req()){
    let b=I.brackets(r.height)
    return r.points.map((p,j)=>{
        let q={time:[r.valid/1000],surface_pressure:[1000]},u={time:'unixtime',surface_pressure:'hPa'}
        for(let l of [b.lo,b.hi]){q['wind_speed_'+l+'hPa']=[20];q['wind_direction_'+l+'hPa']=[j===0?270:90];u['wind_speed_'+l+'hPa']='kn';u['wind_direction_'+l+'hPa']='°'}
        return {latitude:p.lat,longitude:p.lon,utc_offset_seconds:0,hourly:q,hourly_units:u}
    })
}
test('request uses explicit DWD ICON endpoint, only rounded midpoint coordinates and pressure levels',()=>{
    let r=req(),u=new URL(r.url);assert.equal(u.origin,'https://api.open-meteo.com');assert.equal(u.pathname,'/v1/dwd-icon')
    assert.equal(u.searchParams.get('models'),'dwd_icon_seamless');assert.equal(u.searchParams.get('latitude'),'10.12,10.50');assert.equal(u.searchParams.get('longitude'),'20.99,21.50')
    assert.equal(u.searchParams.get('cell_selection'),'nearest');assert.equal(u.searchParams.get('elevation'),'nan,nan');assert.equal(u.searchParams.get('wind_speed_unit'),'kn');assert.equal(u.searchParams.get('timeformat'),'unixtime');assert.ok(u.searchParams.get('hourly').includes('surface_pressure'))
    assert.equal(u.searchParams.get('start_date'),'2026-12-27');assert.ok(!r.url.includes('10.12345'))
})
test('uncovered low or high pressure altitude and invalid requests rejected',()=>{
    assert.equal(I.request(points,0,now,now),null);assert.equal(I.request(points,40000,now,now),null);assert.equal(I.request(points,3000,now+1,now),null)
    assert.equal(I.request(points,3000,now+50*3600000,now),null);assert.equal(I.request([{lat:100,lon:0}],3000,now,now),null)
    assert.equal(I.request(Array(31).fill(points[0]),3000,now,now),null)
})
test('forecast preserves leg order, uses vector interpolation and selected time',()=>{
    let r=req(),f=I.parse(response(r),r,now);assert.ok(f);near(f.winds[0].e,20);near(f.winds[1].e,-20)
    let raw=response(r),b=I.brackets(height);raw[0].hourly['wind_direction_'+b.lo+'hPa']=[350];raw[0].hourly['wind_direction_'+b.hi+'hPa']=[10]
    f=I.parse(raw,r,now);let w=V.wind(f.winds[0]);assert.ok(w.from<11||w.from>349);assert.ok(w.speed<=20)
})
test('single-location object accepted and exact pressure level needs one wind pair',()=>{
    let r=I.request([points[0]],height,now,now);assert.ok(I.parse(response(r)[0],r,now))
    let pa=(1-Math.pow(950/1013.25,1/5.2558797))*288.15/.0065/.3048
    let b=I.brackets(pa);assert.equal(b.lo,950);assert.equal(b.hi,950)
    r=I.request([points[0]],pa,now,now);assert.equal((r.url.match(/wind_speed_950hPa/g)||[]).length,1);assert.ok(I.parse(response(r)[0],r,now))
})
test('rejects pressure surface below model terrain, null data, wrong units, time, location or timezone',()=>{
    let r=req(),b=I.brackets(height),raw=response(r);raw[0].hourly.surface_pressure=[b.lo-1];assert.equal(I.parse(raw,r,now),null)
    raw=response(r);raw[0].hourly['wind_speed_'+b.lo+'hPa']=[null];assert.equal(I.parse(raw,r,now),null)
    raw=response(r);raw[0].hourly_units['wind_speed_'+b.lo+'hPa']='km/h';assert.equal(I.parse(raw,r,now),null)
    raw=response(r);raw[0].hourly.time=[(now+3600000)/1000];assert.equal(I.parse(raw,r,now),null)
    raw=response(r).reverse();assert.equal(I.parse(raw,r,now),null)
    raw=response(r);raw[0].utc_offset_seconds=3600;assert.equal(I.parse(raw,r,now),null)
    raw=response(r);raw[0].hourly['wind_direction_'+b.lo+'hPa']=[-1];assert.equal(I.parse(raw,r,now),null)
})
test('cache expiration, height mismatch, route count and future download time block reuse',()=>{
    let f=I.parse(response(),req(),now);assert.ok(I.usable(f,2,height,now));assert.equal(I.usable(f,2,height,now+3600000),false)
    assert.equal(I.usable(f,2,height+1,now),false);assert.equal(I.usable(f,1,height,now),false);assert.equal(I.usable(f,2,height,now-1),false)
    let future=I.request(points,height,now+12*3600000,now);let ff=I.parse(response(future),future,now);assert.equal(ff.expires,now+3*3600000)
})
test('forecast route phase integration, no silent fallback to manual cruise wind',()=>{
    let p=Object.assign(A.blank('Test'),{basis:'pressure',departure:0,depTemp:15,cruiseHeight:3000,cruiseTemp:9,destination:0,destTemp:15,maxHeight:5000,cLow:0,cHigh:5000,cTasLow:120,cTasHigh:120,cFuelLow:24,cFuelHigh:24,sLow:0,sHigh:5000,sRateLow:500,sRateHigh:500,sFuelLow:30,sFuelHigh:30,dRate:500,dFuel:12,source:'Test',confirmed:true})
    let alt=A.calculate(p,'Test'),route=[{name:'a',distance:30,track:90},{name:'b',distance:30,track:90}],i=Object.assign(V.blank(),{mode:'forecast',climbTas:90,descentTas:100,depSpeed:0,cruiseSpeed:0,destSpeed:0,source:'DWD',confirmed:true})
    let f=I.parse(response(),req(),now),x=V.calculate(route,alt,i,f);assert.equal(x.ready,true);near(x.distance,60);assert.ok(x.markers[0].distance>9)
    assert.equal(V.calculate(route,alt,i,null).ready,false);assert.equal(V.calculate(route,alt,i,{winds:[f.winds[0]]}).ready,false)
    let prof=Object.assign(P.blankProfile(),{tas:120,cruise:24,climb:30,descent:12,taxi:0}),plan=Object.assign(P.blankPlan(),{climbMin:6,descMin:6,alternateMin:0,reserveMin:30,extraPct:0})
    near(P.calculate(prof,plan,route,x).fuel.trip,x.fuel)
})


test('time-dependent route wind draft survives elapsed departure and download age, with explicit notices',()=>{
    const W=vm.createContext({});
    vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/items/WindForecastMath.js'),'utf8').replace(/\.pragma library\s*/, ''),W)
    const t=1800000000, start=Math.floor(t/3600)*3600, times=[start,start+3600,start+7200];
    const grid=[],locations=[]
    for(let i=0;i<5;i++)for(let j=0;j<5;j++){
        grid.push([i,j]);let hourly={time:times,wind_speed_10m:[10,10,10],wind_direction_10m:[90,90,90]}, units={wind_speed_10m:'kn',wind_direction_10m:'°'}
        W.levels.forEach((l,k)=>{let key=l+'hPa';hourly['geopotential_height_'+key]=times.map(()=>100+1000*k);hourly['wind_speed_'+key]=times.map(()=>10);hourly['wind_direction_'+key]=times.map(()=>90);units['geopotential_height_'+key]='m';units['wind_speed_'+key]='kn';units['wind_direction_'+key]='°'})
        locations.push({elevation:0,hourly,hourly_units:units})
    }
    const data=W.decode(JSON.stringify({version:1,model:'icon_eu',downloaded:start,grid,locations}))
    function point(lon){return {isValid:true,latitude:2,longitude:lon,distanceTo(b){return Math.abs(b.longitude-lon)*100000},azimuthTo(){return 90},atDistanceAndAzimuth(m){return point(lon+m/100000)}}}
    const routePath=[point(1),point(1.1)], departure=start+300
    const a=W.planRoute(data,routePath,departure,3000,{},100,20,departure)
    assert.equal(a.ok,true)
    const later=W.planRoute(data,routePath,departure,3000,{},100,20,departure+4*3600)
    assert.equal(later.ok,true);near(a.minutes,later.minutes);near(a.fuelL,later.fuelL)
    assert.ok(W.planningWarnings(data,departure,departure+120).includes('past'))
    assert.ok(W.planningWarnings(data,departure,departure+4*3600).includes('stale'))
    assert.equal(W.planRoute(data,routePath,start+4*3600,3000,{},100,20,start+4*3600).reason,'coverage')
    assert.equal(W.planRoute(data,routePath,NaN,3000,{},100,20,start).reason,'departure')
})
