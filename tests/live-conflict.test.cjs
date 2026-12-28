// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
const L=vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/items/LiveConflictMath.js'),'utf8').replace(/^\.pragma library\s*/,''),L)
const id=(c)=>c.repeat(64)
const target={id:id('a'),name:'CTR Test',category:'CTR',lower:'GND',upper:'2500'}
const sector={id:id('b'),name:'Sector Test',category:'GLD',lower:'GND',upper:'2500'}
const now=Date.parse('2026-12-27T12:00:00Z')
const near=(a,b,tol=1e-5)=>assert.ok(Math.abs(a-b)<tol,a+' != '+b)
test('fix age, track, speed and horizon are bounded',()=>{
    assert.ok(L.fixValid(now,now-3000,70,90))
    assert.equal(L.fixValid(now,now-11000,70,90),false)
    assert.equal(L.fixValid(now,now+3000,70,90),false)
    assert.equal(L.fixValid(now,now,0,90),false)
    assert.equal(L.schedule(120).length,25)
    assert.equal(L.schedule(121).length,0)
})
test('actual pressure altitude and QNH bounds are not GPS altitude substitutes',()=>{
    near(L.pressureFromQNH(2500,1013.25),2500)
    assert.equal(L.pressureBound('FL 100',NaN,NaN),10000)
    assert.ok(Number.isNaN(L.pressureBound('2500',0,NaN)))
    assert.ok(Number.isNaN(L.pressureBound('1000 AGL',NaN,1013.25)))
    assert.equal(L.pressureBand({lower:'GND',upper:'2500'},NaN,1013.25),null)
    assert.ok(L.airspace(target,0,NaN,1500,100,10).unknown)
    assert.equal(L.airspace(target,0,1013.25,3000,100,10),null)
})
test('vertical speed extrapolation and data gaps',()=>{
    near(L.altitude(3000,-600,60),2400)
    assert.ok(Number.isNaN(L.altitude(3000,NaN,60)))
    near(L.altitude(3000,NaN,0),3000)
    assert.equal(L.terrain(1000,1600,200,500,10).separation,400)
    assert.equal(L.terrain(NaN,1000,100,500,10),null)
})
test('category filters independent, GLD/E/G excluded by default',()=>{
    assert.ok(L.categoryEnabled('CTR',L.defaultCategories))
    assert.ok(!L.categoryEnabled('GLD',L.defaultCategories))
    assert.ok(!L.categoryEnabled('E',L.defaultCategories))
    assert.ok(L.categoryEnabled('unknown',['OTHER']))
})
test('one-time acknowledgment is per zone, re-arms after two valid passes and GPS loss',()=>{
    let once=L.addOnce({},target.id)
    assert.equal(L.mode({kind:'airspace',id:target.id},once,{},now),'once')
    assert.equal(L.mode({kind:'airspace',id:sector.id},once,{},now),'')
    assert.equal(L.mode({kind:'terrain',id:target.id},once,{},now),'')
    once=L.advanceOnce(once,[],true);assert.equal(once[target.id],1)
    once=L.advanceOnce(once,[target.id],true);assert.equal(once[target.id],0)
    once=L.advanceOnce(L.advanceOnce(once,[],true),[],true);assert.equal(once[target.id],undefined)
    assert.equal(L.advanceOnce(L.addOnce({},target.id),[],false)[target.id],undefined)
})
test('24h persists via JSON, exact expiration, rollback and new geometry not suppressed',()=>{
    let r=L.add24('{}',target.id,target.name,now)
    assert.equal(r[target.id].until-now,86400000)
    r=L.clean24(JSON.stringify(r),now+1)
    assert.equal(L.mode({kind:'airspace',id:target.id},{},r,now+1),'24h')
    assert.equal(L.mode({kind:'airspace',id:id('c')},{},r,now+1),'')
    assert.equal(L.mode({kind:'obstacle',id:target.id},{},r,now+1),'')
    assert.equal(L.clean24(JSON.stringify(r),now+86400000)[target.id],undefined)
    assert.equal(L.clean24(JSON.stringify(r),now-1)[target.id],undefined)
    assert.equal(Object.keys(L.clean24('{bad',now)).length,0)
})
test('only explicitly mapped and currently activated sector suppresses overlapping target samples',()=>{
    let a=L.makeActivation(sector,target,'GND','2500',30,'Test confirmation',now)
    assert.ok(a)
    assert.ok(L.sectorMask(target,[sector,target],[a],0,1013.25,1500,100,now,30))
    assert.equal(L.sectorMask(target,[target],[a],0,1013.25,1500,100,now,30),false)
    assert.equal(L.sectorMask(target,[sector,target],[],0,1013.25,1500,100,now,30),false)
    assert.equal(L.sectorMask(target,[sector,target],[a],0,1013.25,2450,100,now,30),false)
    assert.equal(L.sectorMask(target,[sector,target],[a],0,1013.25,1500,100,now,1800),false)
    assert.equal(L.sectorMask(target,[sector,target],[a],NaN,1013.25,1500,100,now,30),false)
    assert.equal(L.sectorMask(target,[sector,target],[a],0,NaN,1500,100,now,30),false)
    let other={...target,id:id('c'),category:'R'}
    assert.equal(L.sectorMask(other,[sector,other],[a],0,1013.25,1500,100,now,30),false)
    assert.equal(L.makeActivation(sector,other,'GND','2500',30,'Test',now),null)
})
test('partially released vertical band and changed sector identity keep warning',()=>{
    let a=L.makeActivation(sector,target,'1000','1800',15,'Test',now)
    assert.ok(L.sectorMask(target,[sector,target],[a],0,1013.25,1500,100,now,0))
    assert.equal(L.sectorMask(target,[sector,target],[a],0,1013.25,1900,100,now,0),false)
    assert.equal(L.sectorMask(target,[{...sector,id:id('d')},target],[a],0,1013.25,1500,100,now,0),false)
    assert.equal(L.sectorMask(target,[sector,target],[a],0,1013.25,1500,100,now-1,0),false)
})
test('deduplication keeps confirmed prediction, unrelated alerts remain',()=>{
    let x=L.mergeAlerts([{id:target.id,kind:'airspace',sec:0,unknown:true},{id:target.id,kind:'airspace',sec:10,unknown:false},{id:'terrain',kind:'terrain',sec:4,unknown:false}],10)
    assert.equal(x.total,2);assert.equal(x.items[0].id,'terrain');assert.equal(x.items[1].sec,10)
})
test('sector overlap at one sample does not silence next sample outside sector',()=>{
    let a=L.makeActivation(sector,target,'GND','2500',30,'Test',now)
    const samples=[{zones:[sector,target],sec:0},{zones:[target],sec:20}]
    const hits=samples.map(s=>{
        if(L.sectorMask(target,s.zones,[a],0,1013.25,1500,100,now,s.sec))return null
        return L.airspace(target,0,1013.25,1500,100,s.sec)
    }).filter(Boolean)
    const result=L.mergeAlerts(hits,10)
    assert.equal(result.total,1);assert.equal(result.items[0].sec,20)
})
test('turn hypothesis keeps straight path, bounds turn to 30 s, rejects stale/noisy data',()=>{
    let f={position:{latitude:51,longitude:7},timestamp:now,speed:90,track:20,horizon:60}
    let history=[{t:now-10000,track:350},{t:now-5000,track:5},{t:now,track:20}]
    near(L.turnRate(history,now),3)
    let paths=L.forecast(f,history)
    assert.equal(paths.length,2);assert.equal(paths[0].length,13)
    near(paths[1][6].track,110);near(paths[1][12].track,110)
    assert.notEqual(paths[0][12].longitude,paths[1][12].longitude)
    assert.equal(L.forecast(f,history.slice(0,2)).length,1)
    assert.equal(L.turnRate([{t:now-10000,track:30},{t:now-5000,track:10},{t:now,track:20}],now),0)
})
test('priority and cooldown retain pending advisories and permit escalation',()=>{
    let a={id:'a',kind:'airspace',sec:10,unknown:false},b={id:'b',kind:'terrain',sec:20},c={id:'c',kind:'obstacle',sec:60}
    assert.equal(L.voiceCandidate([a,b,c],{},now,null).id,'b')
    let spoken={a:{priority:2}}
    assert.equal(L.voiceCandidate([a,b,c],spoken,now,{time:now-1000,priority:2}).id,'b')
    spoken.b={priority:0}
    assert.equal(L.voiceCandidate([a,b,c],spoken,now,{time:now-1000,priority:0}),null)
    assert.equal(L.voiceCandidate([a,b,c],spoken,now+15001,{time:now,priority:0}).id,'c')
    assert.equal(L.voiceCandidate([{...c,sec:10}],{c:{priority:4}},now+1,{time:now,priority:4}).id,'c')
    assert.equal(Object.keys(L.retainSpoken(spoken,[c])).length,0)
})

test('only receiver pressure is eligible for automatic sector suppression',()=>{
    assert.equal(L.sectorSourceAllowed('receiver'),true)
    assert.equal(L.sectorSourceAllowed('device'),false)
    assert.equal(L.sectorSourceAllowed('none'),false)
    assert.equal(L.sectorSourceAllowed(undefined),false)
})
