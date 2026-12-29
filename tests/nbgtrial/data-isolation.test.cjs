const test=require("node:test");
const assert=require("node:assert/strict");
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const root=path.resolve(__dirname,"../..");
const read=p=>fs.readFileSync(path.join(root,p),"utf8");
const Q="src/qml/pages/";
const B=require("../../src/qml/pages/nbgtrial/NbgTrialBridge.js");
const A=require("../../src/qml/pages/nbgtrial/NbgProfileAdapter.js");
function load(p){
 const c=vm.createContext({});
 vm.runInContext(read(Q+p).replace(/^\.pragma library\s*/,""),c);
 return c;
}
const current=load("AircraftProfileData.js"),old=load("FlightPlanning.js");
const plain=x=>JSON.parse(JSON.stringify(x));
test("native aircraft data and preference signature remain compatible without the old planner",()=>{
 const ac={name:"SYNTHETIC",planningData:{model:"TEST",empty:450,tank1Capacity:60,confirmed:true,economyTas:80,economyFuel:12,planSource:"TEST",planReserveMin:35},
   cruiseSpeed:{toKN:()=>90},fuelConsumption:{toLPH:()=>18}};
 const p=current.fromAircraft(ac);
 assert.deepEqual(plain(p),plain(old.fromAircraft(ac)));
 assert.equal(current.aircraftPreferenceKey(p),old.aircraftPreferenceKey(old.fromAircraft(ac)));
 assert.equal(A.adapt(p,{}).cruiseProfiles[0].speed.kt,90);
 const absent=current.fromAircraft(null);
 assert.equal(absent.tas,"");assert.equal(absent.cruise,"");assert.equal(absent.confirmed,false);
 assert.equal(A.adapt(absent,{}).cruiseProfiles[0].speed.kt,null);
});
test("shared aircraft import and envelope rules retain the original local format",()=>{
 const source=JSON.stringify({name:"SYNTHETIC",tas:90,cruise:18,confirmed:true});
 const result=current.importAircraftEntries(source,true);
 assert.deepEqual(plain(result),plain(old.importAircraftEntries(source,true)));
 assert.equal(result[0].legacy.confirmed,false);
 assert.equal(current.importAircraftEntries(JSON.stringify({name:"SYNTHETIC",unknownField:1}),true),null);
 assert.deepEqual(plain(current.parseEnvelope(JSON.stringify([{mass:450,front:.2,aft:.3},{mass:600,front:.25,aft:.35}]))),
  plain(old.parseEnvelope(JSON.stringify([{mass:450,front:.2,aft:.3},{mass:600,front:.25,aft:.35}]))));
 assert.equal(current.validRunwayTable("[]"),false);
});
test("old settings supply only draft inputs and exact-aircraft loads, not calculations or approvals",()=>{
 const raw=JSON.stringify({version:1,general:{front:"80,5",reserveMin:35,extraPct:5,confirmed:true,windSpeed:42},
   aircraft:[{key:"SYNTHETIC-A",load:{bag:4,fuel1:45,fuel2:0,runway:{}}}]});
 const p=B.initialLoadPreferences({},"SYNTHETIC-A",raw,"","",{});
 assert.deepEqual(p,{front:80.5,reserveMin:35,extraPct:5,bag:4,fuel1:45,fuel2:0});
 assert.deepEqual(B.initialLoadPreferences({},"SYNTHETIC-B",raw,"","",{}),{front:80.5,reserveMin:35,extraPct:5});
 const legacy=JSON.stringify({front:88,fuel1:40,reserveMin:30,windFrom:90,phaseConfirmed:true});
 assert.deepEqual(B.initialLoadPreferences({},"SYNTHETIC-B","",legacy,"SYNTHETIC-A",{}),{front:88,reserveMin:30});
 assert.equal(B.initialLoadPreferences({},"SYNTHETIC-A","",legacy,"SYNTHETIC-A",{fuel1:0}).fuel1,0);
 assert.deepEqual(B.initialLoadPreferences({},"SYNTHETIC-A","{",legacy,"SYNTHETIC-A",{}),{});
 assert.equal(B.initialLoadPreferences({planSource:"TEST",planReserveMin:35},"A","","","",{}).reserveMin,35);
 assert.equal(B.initialLoadPreferences({planReserveMin:35},"A","","","",{}).reserveMin,undefined);
 assert.equal(B.initialLoadPreferences({},"A","","","",{fuel1:-10}).fuel1,null);
});
test("piste choices retain physical metadata without inventing declared distances",()=>{
 const r=B.runwayOptions(["RWY 09L/27R 600 x 20 m GRASS; 09L TORA 500 m","RWY 36 500 m; 18 LDA 450 m","RWY 00/37","not a runway"]);
 assert.deepEqual(r.map(x=>x.id),["09L","27R","36","18"]);
 assert.deepEqual(r[0],{id:"09L",oppositeId:"27R",length:600,width:20,surface:"GRASS",tora:500});
 assert.deepEqual(r[1],{id:"27R",oppositeId:"09L",length:600,width:20,surface:"GRASS"});
 assert.equal(r[2].tora,undefined);assert.equal(r[3].lda,450);
 assert.deepEqual(B.runwayOptions(["RWY 08/26 700 x 20 m ASPH TORA 650 m TODA 700 m"],84).map(x=>[x.heading,x.tora,x.toda]),[[84,undefined,undefined],[264,undefined,undefined]]);
 const d=B.runwayOptions(["RWY 08 700 x 20 m ASPH — 84°T; TORA 650 m; TODA 720 m; SLOPE +1.5%"],84)[0];
 assert.equal(d.heading,84);assert.equal(d.slope,1.5);assert.equal(d.tora,650);assert.equal(d.toda,720);
 assert.equal(B.runwayOptions(["RWY 08 TORA 650 m; TORA 600 m"])[0].tora,null);
});
test("test APK uses only the new planner plus the native aircraft data module",()=>{
 const cmake=read("src/CMakeLists.txt"),page=read(Q+"nbgtrial/NbgTrialPage.qml"),aircraft=read(Q+"AircraftPage.qml");
 assert.match(cmake,/qml\/pages\/AircraftProfileData\.js/);
 assert.doesNotMatch(cmake,/qml\/pages\/(FlightPlanning|RunwayPerformance|AltitudePerformance|VerticalRoute)\.js/);
 assert.match(page,/import "\.\.\/AircraftProfileData\.js" as AircraftData/);
 assert.match(aircraft,/import "AircraftProfileData\.js" as Planning/);
 assert.doesNotMatch(page,/OldPlanning|import .*FlightPlanning\.js/);
 assert.doesNotMatch(read(Q+"AircraftProfileData.js"),/function (calculate|windLeg|selectRunwayPoint|tableReference)\(/);
 assert.match(page,/sourceModel:\s*WaypointSearchModel\s*\{\s*\}\s*\n\s*filterRoleName:/);
 assert.doesNotMatch(page,/sourceModel:\s*WaypointSearchModel\s*\{\s*\}\s*;/);
});
