// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const assert=require('node:assert/strict'),test=require('node:test');
const src=fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,'');
const R=vm.createContext({});vm.runInContext(src,R);
const input=(extra={})=>Object.assign(R.blank(),{airport:"TEST / 09",height:0,temp:15,runway:90,windFrom:90,wind:0,gust:0,
    surface:1,slope:0,safety:0,tora:1000,toda:1000,lda:1000,confirmed:true},extra);
const calc=(m,s,i,mass,limit)=>R.calculate(m,s,input(i),mass,limit);
const pair=x=>[x.roll,x.total];
test('HK36 R original reference 198/289 at ISA SL',()=>{
    const r=calc("hk36r","takeoff",{},770,770);assert.deepEqual(pair(r.base),[198,289]);assert.deepEqual(pair(r.required),[198,289]);
});
test('HK36 R adverse grid: 401m, 16C, 9.9kt -> 800m,30C,5kt',()=>{
    const r=calc("hk36r","takeoff",{height:401,temp:16,wind:9.9,gust:9.9},760,770);
    assert.deepEqual(pair(r.base),[240,361]);assert.match(r.lookup,/800 m.*30 °C.*5 kt/);
});
test('TTC STC applied only once to 182/274, rounds up for planning',()=>{
    const r=calc("hk36ttc800","takeoff",{},790,800);
    assert.deepEqual(pair(r.base),[182,274]);assert.deepEqual(pair(r.adjusted),[219,329]);
    assert.deepEqual(pair(r.required),[219,329]);
    assert.equal(calc("hk36ttc800","takeoff",{},790,770).required,null);
});
test('TTC STC and grass roll correction separately plus safety factor',()=>{
    const r=calc("hk36ttc800","takeoff",{surface:2,grassPct:20,safety:10},800,800);
    assert.deepEqual(pair(r.adjusted),[263,373]);assert.deepEqual(pair(r.required),[289,410]);
    assert.equal(calc("hk36ttc800","takeoff",{surface:2,grassPct:19},800,800).required,null);
});
test('DR400 start both mass nodes and landing both nodes',()=>{
    assert.deepEqual(pair(calc("dr400180","takeoff",{},1100,1100).base),[315,610]);
    assert.deepEqual(pair(calc("dr400180","takeoff",{},900,1100).base),[200,400]);
    assert.deepEqual(pair(calc("dr400180","landing",{},1045,1045).base),[250,530]);
    assert.deepEqual(pair(calc("dr400180","landing",{},845,1045).base),[200,450]);
});
test('DR tabulated 4000 ft 7C 1045 kg and high altitude corner',()=>{
    assert.deepEqual(pair(calc("dr400180","landing",{height:1219.2,temp:7},1045,1045).base),[280,585]);
    assert.deepEqual(pair(calc("dr400180","takeoff",{height:2438.4,temp:19},1100,1100).base),[650,1280]);
});
test('DR grass 15%, headwind corrections and confirmed tailwind limit',()=>{
    const r=calc("dr400180","takeoff",{surface:2,wind:10,gust:10},1100,1100);
    assert.deepEqual(pair(r.adjusted),[308,597]); // 315*0.85*1.15, 610*0.85*1.15
    const tw=calc("dr400180","takeoff",{windFrom:270,wind:3,gust:3,tailLimit:4,tailSource:"Test only"},1100,1100);
    assert.deepEqual(pair(tw.adjusted),[378,732]); // two 2-kt increments
    assert.equal(calc("dr400180","takeoff",{windFrom:270,wind:3,gust:3},1100,1100).required,null);
});
test('SF28 grass table 610 kg at normal pressure',()=>{
    const base={surface:2,qnh:1013.25,elevation:0,height:0};
    assert.deepEqual(pair(calc("sf28a","takeoff",base,610,610).base),[199,371]);
    assert.deepEqual(pair(calc("sf28a","takeoff",{...base,elevation:751,height:751,temp:16},590,610).base),[236,471]);
    for(const extras of [{qnh:1000},{wind:1,gust:1},{surface:1}])assert.equal(calc("sf28a","takeoff",{...base,...extras},610,610).required,null);
});
test('unsupported mass/altitude/temperature/wind/slope/surface fail closed',()=>{
    for(const extras of [{height:1201},{temp:31},{height:-1},{windFrom:270,wind:1,gust:1},
        {wind:16,gust:16},{slope:1},{surface:3},{windFrom:0,wind:18,gust:18},{gust:-1},{confirmed:false},{safety:""}])
        assert.equal(calc("hk36r","takeoff",extras,770,770).required,null,JSON.stringify(extras));
    assert.equal(calc("hk36r","takeoff",{},771,770).required,null);
    assert.equal(calc("dr400180","landing",{},844,1045).required,null);
    assert.equal(calc("hk36r","takeoff",{manualMass:750},770,770).required,null);
});
test('manual landing for Dimona/SF28 never fabricates distances',()=>{
    const r=calc("hk36r","landing",{},700,770);assert.equal(r.required,null);
    const m=calc("hk36r","landing",{roll:120,total:250,source:"Test AFM",safety:40},700,770);
    assert.deepEqual(pair(m.required),[168,350]);assert.equal(m.manual,true);
    assert.equal(calc("sf28a","landing",{roll:100,total:"",source:"FHB p12"},550,610).required,null);
    assert.equal(calc("hk36r","landing",{roll:300,total:250,source:"test"},700,770).required,null);
});
test('TORA and TODA distinct; LDA distinct; no green/approval',()=>{
    const r=calc("hk36r","takeoff",{tora:190,toda:300},770,770);
    assert.equal(r.comparison.rollMargin,-8);assert.equal(r.comparison.totalMargin,11);assert.ok(r.issues.length);
    assert.equal(calc("hk36r","takeoff",{tora:300,toda:200},770,770).comparison,null);
    const d=calc("dr400180","landing",{lda:500},1045,1045);assert.equal(d.comparison.totalMargin,-30);assert.ok(d.issues.length);
});
test('wind gusts: tail and cross use gust, head credit sustained; ISA formula',()=>{
    assert.equal(R.windComponents(90,270,5,10).head,-10);assert.equal(R.windComponents(90,90,5,10).head,5);
    assert.equal(R.windComponents(90,0,5,10).cross,10);assert.equal(R.windComponents(90,0,5,10).head,0);
    assert.ok(Math.abs(R.pressureAltitude(500,1013.25)-500)<1e-8);
    assert.ok(R.pressureAltitude(500,1000)>500);assert.ok(R.pressureAltitude(500,1030)<500);
});
