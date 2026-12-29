const test=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const Bridge=require("../../src/qml/pages/nbgtrial/NbgTrialBridge.js"),State=require("../../src/qml/pages/nbgtrial/PlanningState.js"),Fixture=require("../../src/qml/pages/nbgtrial/TrialFixture.js");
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
