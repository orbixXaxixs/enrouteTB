// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const assert=require('node:assert/strict'),test=require('node:test');
const src=fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,'');
const R=vm.createContext({});vm.runInContext(src,R);
const input=(extra={})=>Object.assign(R.blank(),{airport:"TEST / 09",height:0,temp:15,runway:90,windFrom:90,wind:0,gust:0,
    surface:1,slope:0,safety:0,tora:1000,toda:1000,lda:1000,confirmed:true},extra);
const calc=(m,s,i,mass,limit,name="D-TEST")=>R.calculate(m,s,input(i),mass,limit,name);
const pair=x=>[x.roll,x.total];
test('D-TEST reference at ISA sea level and adverse grid',()=>{
    const r=calc("test","takeoff",{},770,770);assert.deepEqual(pair(r.base),[198,289]);assert.deepEqual(pair(r.required),[198,289]);
    const a=calc("test","takeoff",{height:401,temp:16,wind:9.9,gust:9.9},760,770);
    assert.deepEqual(pair(a.base),[240,361]);assert.match(a.lookup,/800 m.*30 °C.*5 kt/);
    assert.match(r.source,/D-TEST/);assert.ok(r.notes.some(n=>n.includes("nicht für den Flugbetrieb")));
});
test('D-TEST grass roll and safety correction',()=>{
    const r=calc("test","takeoff",{surface:2,grassPct:20,safety:10},770,770);
    assert.deepEqual(pair(r.adjusted),[238,329]);assert.deepEqual(pair(r.required),[262,362]);
    assert.equal(calc("test","takeoff",{surface:2,grassPct:19},770,770).required,null);
});
test('no built-in performance for real or unknown profiles',()=>{
    assert.equal(R.defaultModel("D-TEST"),"test");
    for(const n of ["LOCAL AIRCRAFT","D-TEST · Other","D-TEST (2)",""]){
        assert.equal(R.defaultModel(n),"manual");
        assert.equal(calc("test","takeoff",{},770,770,n).required,null);
    }
    assert.deepEqual(Array.from(R.types),["manual","test"]);
});
test('unsupported mass/altitude/temperature/wind/slope/surface fail closed',()=>{
    for(const extras of [{height:1201},{temp:31},{height:-1},{windFrom:270,wind:1,gust:1},
        {wind:16,gust:16},{slope:1},{surface:3},{windFrom:0,wind:18,gust:18},{gust:-1},{confirmed:false},{safety:""}])
        assert.equal(calc("test","takeoff",extras,770,770).required,null,JSON.stringify(extras));
    assert.equal(calc("test","takeoff",{},771,770).required,null);
    assert.equal(calc("test","takeoff",{},760,760).required,null);
    assert.equal(calc("test","takeoff",{manualMass:750},770,770).required,null);
});
test('generic manual takeoff and landing never fabricate distances',()=>{
    assert.equal(calc("manual","takeoff",{},700,770,"LOCAL").required,null);
    const m=calc("manual","landing",{roll:120,total:250,source:"Test source",safety:40},700,770,"LOCAL");
    assert.deepEqual(pair(m.required),[168,350]);assert.equal(m.manual,true);
    assert.equal(calc("manual","landing",{roll:100,total:"",source:"Test source"},550,770).required,null);
    assert.equal(calc("manual","landing",{roll:300,total:250,source:"Test source"},700,770).required,null);
    assert.equal(calc("manual","takeoff",{roll:120,total:250,source:""},700,770).required,null);
    assert.equal(calc("test","landing",{},700,770).required,null);
});
test('TORA and TODA distinct; LDA distinct; no green/approval',()=>{
    const r=calc("test","takeoff",{tora:190,toda:300},770,770);
    assert.equal(r.comparison.rollMargin,-8);assert.equal(r.comparison.totalMargin,11);assert.ok(r.issues.length);
    assert.equal(calc("test","takeoff",{tora:300,toda:200},770,770).comparison,null);
    const d=calc("manual","landing",{roll:120,total:250,source:"Synthetic",lda:220},700,770);
    assert.equal(d.comparison.totalMargin,-30);assert.ok(d.issues.length);
});
test('wind gusts: tail and cross use gust, head credit sustained; ISA formula',()=>{
    assert.equal(R.windComponents(90,270,5,10).head,-10);assert.equal(R.windComponents(90,90,5,10).head,5);
    assert.equal(R.windComponents(90,0,5,10).cross,10);assert.equal(R.windComponents(90,0,5,10).head,0);
    assert.ok(Math.abs(R.pressureAltitude(500,1013.25)-500)<1e-8);
    assert.ok(R.pressureAltitude(500,1000)>500);assert.ok(R.pressureAltitude(500,1030)<500);
});
