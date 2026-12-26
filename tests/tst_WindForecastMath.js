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
    const levels=[1000,975,950,925,900,850,800,700,600]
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
