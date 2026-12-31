// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
const C=vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RouteConflicts.js'),'utf8').replace(/^\.pragma library\s*/,''),C)
const degNM=C.earthNM*Math.PI/180
const coord=(lat,lon)=>({latitude:lat,longitude:lon})
const leg=(a,b,d)=>({a,b,distance:d})
const route=C.prepareRoute([leg(coord(0,0),coord(0,1),degNM)])
const plan=[{start:0,end:degNM/2,a:1000,b:3000},{start:degNM/2,end:degNM,a:3000,b:1000}]
const p=(lat,lon,top=2000)=>({id:'test',lat,lon,topFtMSL:top})
const near=(a,b,tol=1e-4)=>assert.ok(Math.abs(a-b)<tol,a+' != '+b)
function dataset(){return {format:'enroute-obstacles-v1',source:'fixture',edition:'test',coverage:'test',license:'test',validFrom:'2026-01-01',validThrough:'2026-12-31',excluded:0,points:[p(0,0.5)]}}
test('strict import, duplicate IDs, invalid coordinates, invalid dates',()=>{
    let d=dataset();assert.equal(C.parseDataset(JSON.stringify(d)).points.length,1)
    d.points.push(p(0,0.6));assert.ok(C.parseDataset(JSON.stringify(d)).error)
    d=dataset();d.points[0].topFtMSL='2000';assert.ok(C.parseDataset(JSON.stringify(d)).error)
    d=dataset();d.points[0].lat=91;assert.ok(C.parseDataset(JSON.stringify(d)).error)
    d=dataset();d.validThrough='2026-02-31';assert.ok(C.parseDataset(JSON.stringify(d)).error)
})
test('date is inclusive in UTC but expiry and missing are explicit',()=>{
    let d=C.parseDataset(JSON.stringify(dataset()))
    assert.equal(C.validity(d,Date.parse('2026-12-31T23:59:59Z')),'inDates')
    assert.equal(C.validity(d,Date.parse('2027-01-01T00:00:00Z')),'outside')
    assert.equal(C.validity(null,Date.now()),'missing')
})
test('spherical point corridor detects between samples and rejects outside',()=>{
    let x=C.encounters(p(0,0.5),route,1)[0]
    near(x.nearest,degNM/2);near(x.start,degNM/2-1);near(x.end,degNM/2+1)
    assert.equal(C.encounters(p(0.1,0.5),route,1).length,0)
    assert.equal(C.encounters(p(0.01,0.5),route,1).length,1)
    near(C.encounters(p(0,-0.01),route,1)[0].start,0)
})
test('dateline and loop route retain encounters',()=>{
    let r=C.prepareRoute([leg(coord(0,179.5),coord(0,-179.5),degNM),leg(coord(0,-179.5),coord(0,179.5),degNM)])
    let x=C.encounters(p(0,180),r,1)
    assert.equal(x.length,2);near(x[0].nearest,degNM/2);near(x[1].nearest,degNM*1.5)
})
test('vertical range needs continuous valid plan',()=>{
    let r=C.range(plan,degNM/4,degNM*3/4);near(r.low,2000);near(r.high,3000)
    assert.equal(C.range([{start:0,end:1,a:1000,b:1000},{start:2,end:3,a:1000,b:1000}],0,3),null)
    assert.equal(C.range([],0,1),null)
})
test('obstacle checks minimum altitude over corridor not just closest point',()=>{
    assert.equal(C.obstacleHits(p(0,0.5,2700),route,1,plan,250).length,1)
    assert.equal(C.obstacleHits(p(0,0.5,1500),route,1,plan,250).length,0)
    assert.equal(C.obstacleHits(p(0,0.5),route,1,[],250)[0].kind,'unknown')
})
test('terrain, airspace inclusive threshold, unresolved bounds and no known maps',()=>{
    let h=C.stationHits(0,500,[{name:'C',band:{lo:1500,hi:2500}},{name:'unknown',band:null}],true,plan,500)
    assert.deepEqual(Array.from(h,v=>v.kind),['terrain','airspace','unknown'])
    h=C.stationHits(0,NaN,[],false,plan,500);assert.equal(h.length,2);assert.ok(h.every(v=>v.kind==='unknown'))
})
test('manual obstacles and repeated station observations',()=>{
    let hits=C.manualHits([{distance:0,height:1000,name:'a'}],plan,0)
    assert.equal(hits[0].separation,0)
    assert.equal(C.summarize(hits.concat(hits),40).count,1)
})


test('central dataset roundtrip keeps the original schema and point elevations',()=>{
    const d=C.parseDataset(JSON.stringify(dataset()))
    const reloaded=C.parseDataset(JSON.stringify(Object.assign({format:'enroute-obstacles-v1'},d)))
    assert.equal(reloaded.points[0].topFtMSL,2000)
    assert.equal(reloaded.validThrough,d.validThrough)
    assert.equal(reloaded.points[0].id,d.points[0].id)
})
test('profile projects off-axis points and rejects points outside 1 NM',()=>{
    const hit=C.profilePoints(p(.01,.5,3100),route,1)
    assert.equal(hit.length,1);near(hit[0].distance,degNM/2)
    assert.equal(hit[0].topFtMSL,3100)
    assert.equal(C.profilePoints(p(.1,.5),route,1).length,0)
    const issues=C.profileObstacleIssues(hit,plan)
    assert.equal(issues.length,1);assert.equal(issues[0].leg,0)
    assert.equal(C.profileObstacleIssues(hit,[]).length,0)
    assert.equal(C.profileObstacleIssues(C.profilePoints(p(.01,.5,500),route,1),plan).length,0)
})
test('profile preserves repeated encounters and calculated phase steps',()=>{
    const r=C.prepareRoute([leg(coord(0,0),coord(0,1),degNM),leg(coord(0,1),coord(0,0),degNM)])
    const points=C.profilePoints(p(0,.5),r,1)
    assert.equal(points.length,2);assert.equal(points[1].leg,1)
    const segments=C.phasePlan([{startNM:0,endNM:2,fromFtMSL:500,toFtMSL:1000,steps:[
        {distanceNM:1,fromFtMSL:500,toFtMSL:1500},{distanceNM:1,fromFtMSL:1500,toFtMSL:1000}]}])
    assert.equal(C.range(segments,0,2).high,1500)
})
test('map filters nearby markers, orders by proximity and limits delegates',()=>{
    const d={points:[{...p(0,179.91),id:'farther'},{...p(0,-179.99),id:'near'},{...p(4,180),id:'far'}]}
    assert.deepEqual(Array.from(C.nearbyMapPoints(d,0,180,10,1),x=>x.id),['near'])
    assert.equal(C.nearbyMapPoints(d,0,180,10,10).length,2)
    assert.equal(C.nearbyMapPoints(null,0,0,10,10).length,0)
})
test('single original import owns persistence; planning only consumes central catalogue',()=>{
    const read=n=>fs.readFileSync(path.join(__dirname,'../src/',n),'utf8')
    const global=read('qml/items/Global.qml'),live=read('qml/items/LiveConflictPanel.qml'),review=read('qml/pages/ConflictReview.qml')
    assert.match(global,/readonly property var liveObstacleDataset: obstacleStore.dataset/)
    assert.ok(global.indexOf('RC.parseDataset(r.text)',global.indexOf('function importObstacleCatalogue'))<global.indexOf('obstacleStore.store('))
    assert.ok(global.indexOf('obstacleStore.store(')<global.indexOf('obstacleStore.dataset=d;'))
    assert.match(live,/Global.importObstacleCatalogue\(selectedFile\)/)
    assert.doesNotMatch(review,/FileDialog|ObstacleFile|Global.liveObstacleDataset\s*=/)
    assert.match(review,/dataset: Global.liveObstacleDataset/)
    const storage=read('ui/ObstacleFile.cpp')
    assert.match(storage,/QSaveFile file\(path\)/)
    assert.match(storage,/file.commit\(\)/)
})
