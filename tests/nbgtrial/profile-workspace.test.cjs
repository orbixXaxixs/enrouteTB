const test=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const Bridge=require("../../src/qml/pages/nbgtrial/NbgTrialBridge.js"),State=require("../../src/qml/pages/nbgtrial/PlanningState.js"),Fixture=require("./TrialFixture.js");
const source=path.resolve(__dirname,"../../src/qml/pages/RouteProfile.js");
const RP=vm.createContext({});
vm.runInContext(fs.readFileSync(fs.existsSync(source)?source:path.resolve(__dirname,"../RouteProfile.test-source.js"),"utf8").replace(/^\.pragma library\s*$/m,""),RP);
const legs=[{altitudeFtMSL:3000},{altitudeFtMSL:4000}];
const space={name:"SYNTHETIC AREA",category:"D",lower:"2500 FT MSL",upper:"3500 FT MSL"};
test("actual sampled bands and terrain affect the selected leg without asserting clearance",()=>{
 const samples=[{distance:1,leg:0,terrain:3100,spaces:[space],known:true},
  {distance:2,leg:0,terrain:500,spaces:[space],known:true},
  {distance:3,leg:1,terrain:null,spaces:[space],known:false}];
 const s=Bridge.profileSummary(samples,legs,[],NaN,RP.band);
 assert.equal(s.count,3);assert.equal(s.gaps,1);assert.equal(s.unknown,1);assert.equal(s.airspaces,1);
 assert.equal(s.issues.length,2);
 assert.ok(s.issues.every(i=>i.leg===0&&i.severity==="attention"));
});
test("pressure and terrain dependent limits are unresolved without required inputs",()=>{
 const samples=[{distance:1,leg:0,terrain:null,known:true,spaces:[
  {name:"SYNTHETIC A",category:"C",lower:"GND",upper:"5000 MSL"},
  {name:"SYNTHETIC B",category:"C",lower:"FL 25",upper:"FL 45"}]}];
 let s=Bridge.profileSummary(samples,legs,[],NaN,RP.band);
 assert.equal(s.unknownBands,2);assert.equal(s.issues.length,0);
 s=Bridge.profileSummary(samples,legs,[],1013.25,RP.band);
 assert.equal(s.unknownBands,1);assert.equal(s.issues.length,1);
});
test("modeled climb line is checked instead of cruise set point",()=>{
 const samples=[{distance:1,leg:0,terrain:1200,spaces:[space],known:true}];
 const phases=[{startNM:0,endNM:2,fromFtMSL:500,toFtMSL:1500}];
 assert.equal(Bridge.lineHeightAt(samples[0],legs,phases),1000);
 const s=Bridge.profileSummary(samples,legs,phases,NaN,RP.band);
 assert.equal(s.issues.length,1);assert.equal(s.issues[0].category,"Gelände");
});
test("local draft only applies to exact route and aircraft, excluding reviewed runway values",()=>{
 const template=Fixture.abbInput();
 const session=Bridge.sessionForRoute(State.demo(),["SYNTHETIC-A","SYNTHETIC-B"],3000,{"0":4000},"",1);
 template.profile.phaseConditionsReviewed=true;
 template.runways={takeoff:{reviewed:true},landing:{reviewed:true},alternate:{reviewed:true}};
 const draft=Bridge.savedDraft("route","aircraft",session,template,1013);
 const text=JSON.stringify(draft);
 assert.equal(Bridge.matchingDraft(text,"other","aircraft"),null);
 assert.equal(Bridge.matchingDraft(text,"route","other"),null);
 assert.equal(Bridge.matchingDraft("malformed","route","aircraft"),null);
 const restored=Bridge.matchingDraft(text,"route","aircraft");
 assert.ok(restored);assert.equal(restored.template.profile.phaseConditionsReviewed,false);
 assert.deepEqual(restored.template.runways,{takeoff:{},landing:{},alternate:{}});
 assert.equal(restored.heights.legAltitudes["0"],4000);
 assert.equal(restored.qnh,1013);
 assert.equal(template.profile.phaseConditionsReviewed,true);
});
test("only new planning page at legacy entry; accessory does not stack a duplicate",()=>{
 const read=(name)=>{const repo=path.resolve(__dirname,"../../src/qml/pages",name);return fs.readFileSync(fs.existsSync(repo)?repo:path.resolve(__dirname,"..",name),"utf8")};
 const entry=read("FlightPlanningPage.qml"),accessory=read("FlightRouteEditor.qml");
 assert.match(entry,/Trial\.NbgTrialPage/);assert.doesNotMatch(entry,/OldPlanning|FlightPlanning\.js|ScrollView/);
 assert.match(accessory,/property bool planningAccessory: false/);assert.match(accessory,/if\s*\(\s*.*planningAccessory\s*\)/);
});

test("only the first and last 100 m at verified aerodromes are excluded from centreline terrain clearance",()=>{
 const RC=vm.createContext({});
 vm.runInContext(fs.readFileSync(path.resolve(__dirname,"../../src/qml/pages/RouteConflicts.js"),"utf8").replace(/^\.pragma library\s*$/m,""),RC);
 const phases=[{startNM:0,endNM:2,fromFtMSL:500,toFtMSL:1500},
   {startNM:2,endNM:4,fromFtMSL:1500,toFtMSL:500}];
 const endpoints=[{role:"takeoff",distance:0,phaseEnd:2,level:500},{role:"landing",distance:4,phaseEnd:2,level:500}];
 const sample=(distance,terrain,spaces=[])=>({distance,terrain,leg:0,spaces,known:true});
 const summarize=samples=>Bridge.profileSummary(samples,legs,phases,1013,RP.band,
    (d,t,h)=>RC.expectedGroundEndpoint(d,t,h,endpoints));
 let s=summarize([sample(0,500),sample(4,500)]);
 assert.equal(s.ground,2);assert.equal(s.issues.length,0);
 s=summarize([sample(0,501),sample(50/1852,1000),sample(101/1852,1000),sample(4-101/1852,1050),sample(4-50/1852,1000),sample(4,501)]);
 assert.equal(s.ground,4);assert.equal(s.issues[0].hitCount,2);
 assert.equal(Bridge.profileSummary([sample(0,500)],legs,phases,1013,RP.band).issues.length,1);
 const plan=phases.map(p=>({start:p.startNM,end:p.endNM,a:p.fromFtMSL,b:p.toFtMSL}));
 const kinds=(d,t,enabled)=>Array.from(RC.stationHits(d,t,[],true,plan,500,enabled?endpoints:[]),x=>x.kind);
 assert.deepEqual(kinds(0,500,true),["ground"]);
 assert.deepEqual(kinds(4,500,true),["ground"]);
 assert.deepEqual(kinds(0,500,false),["terrain"]); // lateral station / unknown airfield
 assert.deepEqual(kinds(0,501,true),["ground"]);
 assert.deepEqual(kinds(100/1852,1000,true),["ground"]);
 assert.deepEqual(kinds(101/1852,1000,true),["terrain"]);
 assert.deepEqual(kinds(4-100/1852,1000,true),["ground"]);
 assert.deepEqual(kinds(4-101/1852,1000,true),["terrain"]);
 assert.deepEqual(kinds(50/1852,NaN,true),["unknown"]);
 assert.equal(RC.expectedGroundEndpoint(50/1852,500,500,[{role:"takeoff",distance:0,phaseEnd:20/1852,level:500}]),false);
 assert.deepEqual(kinds(1,1000,true),["terrain"]);
 assert.deepEqual(kinds(3,900,true),["terrain"]); // positive but insufficient clearance
 const air=RC.stationHits(0,500,[{name:"synthetic CTR",band:{lo:0,hi:2500}}],true,plan,500,endpoints);
 assert.ok(air.some(h=>h.kind==="airspace"));
 assert.equal(RC.manualHits([{distance:0,height:500,name:"synthetic mast"}],plan,500)[0].kind,"obstacle");
});

test("terrain sampling includes both sides of the 100 m threshold",()=>{
 const points=RP.terrainPositions([{distance:1},{distance:3}],500);
 assert.ok(points.length<=500);
 for(const d of [50/1852,101/1852,4-101/1852,4-50/1852])assert.ok(points.some(p=>Math.abs(p.distance-d)<1e-9));
 assert.ok(points.every((p,i)=>!i||p.distance>points[i-1].distance));
 assert.deepEqual(Array.from(RP.terrainPositions([],500)),[]);
});
