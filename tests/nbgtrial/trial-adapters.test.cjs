const test=require("node:test");
const assert=require("node:assert/strict");
const Profile=require("../../src/qml/pages/nbgtrial/NbgProfileAdapter.js"),Route=require("../../src/qml/pages/nbgtrial/NbgRouteAdapter.js"),
 State=require("../../src/qml/pages/nbgtrial/PlanningState.js"),Trial=require("../../src/qml/pages/nbgtrial/TrialPresentation.js"),Engine=require("../../src/qml/pages/nbgtrial/SimpleFlightPlan.js"),F=require("./TrialFixture.js");
const initial=()=>({s:State.demo(),t:F.demoInput()});
test("profile adapter reads decimal comma, does not assume rates or missing tank capacity",()=>{
 const data={tas:"92,5",cruise:18,climbTas:74,tank1Capacity:44,empty:410,confirmed:false};
 const original=JSON.stringify(data),p=Profile.adapt(data,{});
 assert.equal(p.cruise.speed.kt,92.5);assert.equal(p.climb.rateFtMin,null);assert.equal(p.tanks[1].usableCapacityL,null);
 assert.equal(p.reviewed,false);assert.equal(p.weight.emptyIncludesUnusable,false);assert.equal(JSON.stringify(data),original);
 assert.equal(Profile.number("abc"),null);assert.equal(Profile.number(""),null);assert.equal(Profile.number(false),null);
});
test("route adapter preserves given distances, tracks and selected section altitudes",()=>{
 const legs=[{name:"Demo",distance:12.5,track:270},{name:"Demo2",distance:3,track:180}];
 const r=Route.fromSnapshot(legs,2500,{"1":3500},600,400,"phased","route-demo");
 assert.equal(r.legs[0].id,"route-demo#0");assert.equal(r.legs[0].distanceNM,12.5);assert.equal(r.legs[1].altitudeFtMSL,3500);
 assert.equal(Route.fromSnapshot(legs,2500,{},null,null,"phased","").legs.length,0);
});
test("forecast bridge requires complete revision-bound samples and source",()=>{
 const l=[{id:"a"},{id:"b"}],m={source:"Demo",validated:true,weatherKey:"key",validUntilEpochSec:123456},
  s=[{legId:"a",fromDeg:90,speedKt:10},{legId:"b",fromDeg:270,speedKt:1}];
 assert.equal(Route.forecastFromSamples(l,s,m).perLeg.a.speedKt,10);
 assert.equal(Route.forecastFromSamples(l,s.slice(1),m).validated,false);
 assert.equal(Route.forecastFromSamples(l,s,{...m,validated:false}).validated,false);
 assert.equal(Route.forecastFromSamples(l,s.reverse(),m).validated,false);
});
test("approved layout projects real suite results, not the static placeholders",()=>{
 const {s,t}=initial(),i=Trial.flightInput(s,t),r=Engine.calculate(i),v=Trial.project(s,r,i);
 assert.ok(r.route.flightMinutes>0);assert.equal(v.summary.distanceNM,r.route.distanceNM);
 assert.equal(v.summary.requiredL,r.fuel.requiredL);assert.equal(v.log.length,s.waypoints.length-1);
 assert.equal(v.fuel.details.length,9);assert.equal(v.phaseTrajectory.length,r.route.phases.length);
 assert.ok(Math.abs(v.fuel.details.filter(x=>["Steigen","Reiseflug","Sinken"].includes(x.label)).reduce((a,x)=>a+x.value,0)-r.route.flightFuelL)<1e-8);
 assert.equal(v.runway.takeoff.availableRollM,650);assert.equal(v.runway.takeoff.needRollM,null);
});
test("changed altitude/route recomputes and invalidates verified runway reference",()=>{
 let {s,t}=initial(),i=Trial.flightInput(s,t),r=Engine.calculate(i);
 t=Trial.demoRunway(t,s,i,r,"takeoff");r=Engine.calculate(Trial.flightInput(s,t));
 assert.equal(r.runways.takeoff.needRollM,384);
 const next=State.transition(s,{type:"altitude.common",ft:3000}).state;
 const q=Engine.calculate(Trial.flightInput(next,t));
 assert.equal(q.runways.takeoff.needRollM,null);assert.notEqual(q.route.flightMinutes,r.route.flightMinutes);
});
test("edited load / cleared values produce independent recalculation with no stale result",()=>{
 let {s,t}=initial(),r=Engine.calculate(Trial.flightInput(s,t));
 const t2=Trial.applyInput(t,"plan.loadsKg.front","105,5");
 const q=Engine.calculate(Trial.flightInput(s,t2));
 assert.equal(q.mass.takeoff.massKg-r.mass.takeoff.massKg,5.5);assert.equal(t.plan.loadsKg.front,100);
 const t3=Trial.applyInput(t2,"profile.cruise.fuelLph","");
 const p=Engine.calculate(Trial.flightInput(s,t3));assert.ok(p.route.flightMinutes>0);assert.equal(p.fuel.requiredL,null);
 assert.equal(Trial.applyInput(t2,"plan.loadsKg.front","-100"),t2);
});
test("no alternate runway proxy and no verified runway with empty plan revision",()=>{
 const i=F.demoInput(),r=Engine.calculate(i);
 assert.equal(r.runways.alternate.comparisonStatus,"not-selected");
 i.plan.fuel.alternateMode="route";i.runways.alternate={reference:{applicable:true,source:"synthetic",planKey:i.context.planKey,massKg:r.mass.arrival.massKg,rollM:100,totalM:200,safetyPct:20}};
 assert.equal(Engine.calculate(i).runways.alternate.needTotalM,null);
 const decl={reviewed:true,source:"synthetic",planKey:"",toraM:650,todaM:700};
 assert.equal(Engine.runwayPlan("takeoff",{declared:decl},r.mass.takeoff,{planKey:""}).availableRollM,null);
});
