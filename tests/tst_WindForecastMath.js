// SPDX-License-Identifier: GPL-3.0-or-later
// Run: node tests/tst_WindForecastMath.js
const assert = require("node:assert/strict")
const fs = require("node:fs")
const vm = require("node:vm")
const path = require("node:path")
const ctx = vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname, "../src/qml/items/WindForecastMath.js"), "utf8")
    .replace(/^\.pragma library$/m, ""), ctx)
const near = (a,b) => assert.ok(Math.abs(a-b)<1e-8, a+" != "+b)
const time = 1760000400
function loc(speed=20, direction=270) {
    const hourly={time:[time],wind_speed_10m:[speed],wind_direction_10m:[direction]}
    const hourly_units={wind_speed_10m:"kn",wind_direction_10m:"°"}
    const levels=[1000,975,950,925,900,850,800,700,600,500]
    levels.forEach((p,i)=>{
        hourly["geopotential_height_"+p+"hPa"]=[100+i*400]
        hourly["wind_speed_"+p+"hPa"]=[speed]
        hourly["wind_direction_"+p+"hPa"]=[direction]
        hourly_units["geopotential_height_"+p+"hPa"]="m"
        hourly_units["wind_speed_"+p+"hPa"]="kn"
        hourly_units["wind_direction_"+p+"hPa"]="°"
    })
    return {elevation:0,hourly,hourly_units}
}
const grid=Array.from({length:25},(_,i)=>[50+Math.floor(i/5)*0.25,7+i%5*0.25])
const data=ctx.decode(JSON.stringify({version:1,model:"icon_eu",downloaded:time,grid,
    locations:Array.from({length:25},()=>loc())}))
assert.ok(data)
near(ctx.vector(20,270).u,20)
near(ctx.vector(20,0).v,-20)
near(ctx.polar(ctx.vector(20,270)).direction,270)
assert.equal(ctx.vector(null,270),null)
assert.equal(ctx.vector(20,361),null)
const north=ctx.polar(ctx.mix(ctx.vector(20,350),ctx.vector(20,10),0.5))
assert.ok(north.direction < 0.0001 || north.direction > 359.9999)
assert.ok(north.speed < 20 && north.speed>19)
const calm=ctx.polar(ctx.mix(ctx.vector(20,0),ctx.vector(20,180),0.5))
near(calm.speed,0)
const values=ctx.field(data,time,3000)
assert.equal(values.length,25)
near(ctx.polar(ctx.sample(data,values,50.5,7.5)).speed,20)
near(ctx.polar(ctx.sample(data,values,51,8)).speed,20)
assert.equal(ctx.sample(data,values,49,7),null)
assert.equal(ctx.sample(data,values,50,9),null)
const missing=values.slice(); missing[12]=null
assert.equal(ctx.sample(data,missing,50.5,7.5),null)
assert.equal(ctx.field(data,time+3600,3000)[0],null)
assert.equal(ctx.usable(data,time+3*3600+1,3),false)
assert.equal(ctx.usable(data,time-1,12),false)
assert.equal(ctx.usable(data,time+3*3600,3),true)
assert.equal(ctx.decode("bad JSON"),null)
assert.equal(ctx.decode(JSON.stringify({...data,grid:grid.slice(1)})),null)
const terrain=loc(); terrain.elevation=1200
assert.equal(ctx.column(terrain,0,3000),null)
const wrong=loc(); wrong.hourly_units.wind_speed_10m="km/h"
assert.equal(ctx.column(wrong,0,0),null)
assert.equal(ctx.column(loc(),0,20000),null)
const nulls=loc(); nulls.hourly.wind_direction_10m=[null]
assert.equal(ctx.column(nulls,0,0),null)
const shear=loc(10,350)
shear.hourly.wind_speed_1000hPa=[20]; shear.hourly.wind_direction_1000hPa=[10]
const intermediate=ctx.column(shear,0,55/0.3048)
near(intermediate.u,(ctx.vector(10,350).u+ctx.vector(20,10).u)/2)
near(intermediate.v,(ctx.vector(10,350).v+ctx.vector(20,10).v)/2)
function coord(lat,lon) {
    return {latitude:lat,longitude:lon,isValid:true,
        distanceTo:b=>Math.hypot(b.latitude-lat,b.longitude-lon)*100000,
        azimuthTo:b=>Math.atan2(b.longitude-lon,b.latitude-lat)*180/Math.PI,
        atDistanceAndAzimuth:(d,b)=>coord(lat+d*Math.cos(b*Math.PI/180)/100000,
                                         lon+d*Math.sin(b*Math.PI/180)/100000)}
}
near(ctx.routeMean(data,values,[coord(50.2,7.2),coord(50.8,7.8)]).speed,20)
assert.equal(ctx.routeMean(data,values,[coord(50.2,7.2),coord(52,8)]),null)
assert.equal(ctx.routeMean(data,values,[coord(50.2,7.2)]),null)
assert.equal(ctx.routeMean(data,missing,[coord(50.2,7.2),coord(50.8,7.8)]),null)
console.log("WindForecastMath: all assertions passed")


// Wind triangle: easterly track, headwind and crosswind (true headings).
near(ctx.triangle(ctx.vector(20,90),90,100).gs,80)
near(ctx.triangle(ctx.vector(20,270),90,100).gs,120)
near(ctx.triangle(ctx.vector(0,0),90,100).heading,90)
const cross = ctx.triangle(ctx.vector(20,0),90,100)
near(cross.gs, Math.sqrt(10000-400))
assert.ok(cross.heading<90)
assert.equal(ctx.triangle(ctx.vector(110,90),90,100),null)
assert.equal(ctx.triangle(ctx.vector(100,0),90,100),null)
const t0=Math.floor(time/3600)*3600
const locations=Array.from({length:25},()=>{
    let x=loc(20,270)
    x.hourly.time=[t0,t0+3600,t0+7200,t0+10800]
    for(const key of Object.keys(x.hourly)) {
        if(key==="time") continue
        const a=x.hourly[key][0]
        x.hourly[key]=[a,a,a,a]
    }
    return x
})
const routeData=ctx.decode(JSON.stringify({version:1,model:"icon_eu",downloaded:t0,grid,locations}))
const path2=[coord(50.2,7.2),coord(50.2,7.6),coord(50.6,7.6)]
const plan=ctx.planRoute(routeData,path2,t0+60,3000,{1:5000},100,24,t0)
assert.equal(plan.ok,true)
assert.equal(plan.rows.length,2)
assert.equal(plan.rows[1].altitude,5000)
assert.equal(plan.rows[0].arrival,plan.rows[1].departure)
near(plan.fuelL,plan.minutes/60*24)
assert.ok(plan.rows[0].gs>plan.rows[1].gs)
// An out-of-coverage departure is distinct from an invalid/missing departure.
assert.equal(ctx.planRoute(routeData,path2,t0-1000,3000,{},100,24,t0).reason,"coverage")
assert.equal(ctx.planRoute(routeData,path2,NaN,3000,{},100,24,t0).reason,"departure")
assert.equal(ctx.planRoute(routeData,path2,0,3000,{},100,24,t0).reason,"departure")
assert.equal(ctx.planRoute(routeData,path2,t0+60,0,{},100,24,t0).reason,"altitude")
assert.equal(ctx.planRoute(routeData,path2,t0+60,3000,{},0,24,t0).reason,"tas")
assert.equal(ctx.planRoute(routeData,[coord(50.2,7.2),coord(52,8)],t0+60,3000,{},100,24,t0).ok,false)
assert.equal(ctx.planRoute(routeData,path2,t0+10800,3000,{},100,24,t0).reason,"coverage")
// Passing the departure or cache age must not erase a saved planning draft.
// Warnings must remain visible and coverage must still be enforced.
const pastPlan=ctx.planRoute(routeData,path2,t0+60,3000,{1:5000},100,24,t0+180)
assert.equal(pastPlan.ok,true)
assert.deepEqual(pastPlan,plan)
assert.ok(ctx.planningWarnings(routeData,t0+60,t0+180).includes("past"))
assert.ok(!ctx.planningWarnings(routeData,t0+60,t0+180).includes("stale"))
const stalePlan=ctx.planRoute(routeData,path2,t0+60,3000,{1:5000},100,24,t0+10801)
assert.equal(stalePlan.ok,true)
assert.deepEqual(stalePlan,plan)
assert.ok(ctx.planningWarnings(routeData,t0+60,t0+10801).includes("stale"))
assert.ok(ctx.planningWarnings(routeData,t0+60,t0+10801).includes("past"))
assert.equal(ctx.planRoute(routeData,path2,t0+14400,3000,{},100,24,t0+10801).reason,"coverage")
assert.equal(ctx.planRoute(null,path2,t0+60,3000,{},100,24,t0).reason,"stale")
const varying=JSON.parse(JSON.stringify(routeData))
varying.locations.forEach(x=>{
    for(const key of Object.keys(x.hourly)) {
        if(key.startsWith("wind_speed")) x.hourly[key]=[0,20,40,60]
    }
})
near(ctx.polar(ctx.sampleAt(varying,t0+1800,3000,50.5,7.5,{})).speed,10)
assert.equal(ctx.sampleAt(varying,t0+12600,3000,50.5,7.5,{}),null)
console.log("Time-dependent flight plan: all assertions passed")

// Real Open-Meteo ECMWF responses mark unsupported pressure levels undefined.
const ecmwf = JSON.parse(JSON.stringify(routeData))
ecmwf.model = "ecmwf_ifs025"
for (const location of ecmwf.locations) {
    for (const level of [975, 950, 900, 800]) {
        for (const variable of ["wind_speed", "wind_direction", "geopotential_height"]) {
            const key = variable + "_" + level + "hPa"
            location.hourly_units[key] = "undefined"
            location.hourly[key] = location.hourly.time.map(() => null)
        }
    }
    location.hourly.geopotential_height_600hPa = location.hourly.time.map(() => 4200)
    location.hourly.geopotential_height_500hPa = location.hourly.time.map(() => 5600)
}
near(ctx.polar(ctx.field(ecmwf,t0,3000)[12]).speed,20)
near(ctx.polar(ctx.field(ecmwf,t0,15000)[12]).speed,20)
const missingSupported = JSON.parse(JSON.stringify(ecmwf))
missingSupported.locations[12].hourly.geopotential_height_925hPa[0] = null
assert.equal(ctx.field(missingSupported,t0,3000)[12],null)
assert.equal(ctx.field(ecmwf,t0,22000)[12],null)
console.log("ECMWF supported pressure surfaces: all assertions passed")

const d2=JSON.parse(JSON.stringify(ecmwf)); d2.model="dwd_icon_d2"
assert.ok(ctx.decode(JSON.stringify(d2)))
assert.equal(ctx.modelName(d2),"DWD ICON-D2")
near(ctx.polar(ctx.field(d2,t0,3000)[12]).speed,20)
console.log("ICON-D2 supported pressure surfaces: all assertions passed")


// Optional temperature series use exactly the shared forecast grid/time.
const tempData=JSON.parse(JSON.stringify(routeData))
for(const l of tempData.locations){
    l.hourly_units.temperature_2m="°C";l.hourly.temperature_2m=[10,14,18,22]
    for(const level of ctx.levels){
        l.hourly_units["temperature_"+level+"hPa"]="°C"
        l.hourly["temperature_"+level+"hPa"]=[2,6,10,14]
    }
}
near(ctx.temperatureAt(tempData,t0+1800,0,50.5,7.5),12)
near(ctx.temperatureAt(tempData,t0+1800,3000,50.5,7.5),4)
assert.ok(Number.isNaN(ctx.temperatureAt(routeData,t0+1800,3000,50.5,7.5)))
assert.ok(Number.isNaN(ctx.temperatureAt(tempData,t0+1800,3000,52,7.5)))
assert.ok(Number.isNaN(ctx.temperatureAt(tempData,t0+1800,50000,50.5,7.5)))
assert.equal(ctx.germanProviderStatus("Cached forecast — check age and validity"),"Gespeicherte Vorhersage – Alter und Gültigkeit prüfen.")
console.log("Shared temperature: all assertions passed")
