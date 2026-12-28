// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
const P=vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RouteProfile.js'),'utf8').replace(/^\.pragma library\s*/,''),P)
const near=(a,b,tol=1e-6)=>assert.ok(Math.abs(a-b)<tol,a+' != '+b)
test('sampling includes every waypoint and caps workload',()=>{
    let p=P.positions([{distance:0.1},{distance:500},{distance:17}],500)
    assert.ok(p.length<=500);near(p[0].distance,0);near(p.at(-1).distance,517.1)
    assert.ok(p.some(s=>s.distance===0.1));assert.ok(p.some(s=>s.distance===500.1))
    for(let i=1;i<p.length;i++)assert.ok(p[i].distance>p[i-1].distance)
    assert.equal(P.positions([{distance:0}],500).length,0)
    assert.equal(P.positions(Array(500).fill({distance:1}),500).length,0)
    assert.equal(P.positions(Array(499).fill({distance:1}),500).length,500)
})
test('pressure to QNH altitude is identity on standard setting, direction correct',()=>{
    near(P.pressureToMSL(3000,1013.25),3000)
    assert.ok(P.pressureToMSL(3000,1030)>3000)
    assert.ok(P.pressureToMSL(3000,990)<3000)
    assert.ok(Number.isNaN(P.pressureToMSL(3000,'')))
    assert.ok(Number.isNaN(P.pressureToMSL(60000,1013.25)))
})
test('MSL, AGL, FL, ground and unknown boundaries stay distinct',()=>{
    near(P.bound('1500',NaN,NaN),1500)
    near(P.bound('GND',123,NaN),123)
    near(P.bound('1500 GND',123,NaN),1623)
    near(P.bound('FL 100',NaN,1013.25),10000)
    for(let s of ['FL 100','1500 AGL','GND','UNKNOWN',''])assert.ok(Number.isNaN(P.bound(s,NaN,NaN)))
    assert.equal(P.bound('UNL',NaN,NaN),Infinity)
})
test('dual limits require all data and choose restrictive boundary',()=>{
    let b=P.band({lower:'1000',min:'1000 AGL',upper:'FL 50',max:'4500'},500,1013.25)
    near(b.lo,1500);near(b.hi,4500)
    assert.equal(P.band({lower:'GND',upper:'2500'},NaN,1013.25),null)
    assert.equal(P.band({lower:'1000',upper:'FL 50'},500,NaN),null)
    assert.equal(P.band({lower:'1000',upper:'500'},500,1013.25),null)
})
test('obstacles need explicit height, route position and source',()=>{
    near(P.obstacle('1,2','1200',30,'survey').distance,1.2)
    assert.equal(P.obstacle(31,1200,30,'survey'),null)
    assert.equal(P.obstacle(5,'',30,'survey'),null)
    assert.equal(P.obstacle(5,1200,30,''),null)
})


test('selected MSL levels are independent horizontal draft segments, not an invented climb trajectory',()=>{
    const rows=P.planningLevels([{distance:5},{distance:7}],3000,{1:4500})
    assert.equal(rows.length,2);near(rows[0].a,3000);near(rows[0].b,3000);near(rows[1].start,5);near(rows[1].end,12);near(rows[1].a,4500)
    assert.equal(P.planningLevels([{distance:5}],NaN,{}).length,0)
})


test('profile visual categories stay distinct and waypoint labels keep cumulative distances',()=>{
    assert.notEqual(P.displayStyle('CTR').line,P.displayStyle('C').line)
    assert.notEqual(P.displayStyle('RESTRICTED').line,P.displayStyle('C').line)
    assert.equal(P.displayStyle('FIR').info,true)
    assert.equal(P.displayStyle('CTR').info,false)
    const w=P.waypointStations([{startName:'A',endName:'B',distance:7},{startName:'B',endName:'C',distance:9}])
    assert.equal(w.map(p=>p.name).join(','),'A,B,C')
    assert.equal(w.map(p=>p.distance).join(','),'0,7,16')
})
