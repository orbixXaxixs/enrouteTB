const test=require("node:test");
const assert=require("node:assert/strict");
const E=require("../../src/qml/pages/nbgtrial/SimpleFlightPlan.js"),F=require("./TrialFixture.js"),S=require("../../src/qml/pages/nbgtrial/PlanningState.js"),
 T=require("../../src/qml/pages/nbgtrial/TrialPresentation.js"), R=require("../../src/qml/pages/nbgtrial/RunwayReference.js"), B=require("../../src/qml/pages/nbgtrial/NbgTrialBridge.js"),
 P=require("../../src/qml/pages/nbgtrial/NbgProfileAdapter.js"),A=require("../../src/qml/pages/nbgtrial/NbgRouteAdapter.js");
const approx=(a,b,tol=1e-8)=>assert.ok(Math.abs(a-b)<tol,`${a} != ${b}`);
const example=()=>F.abbInput();
test("A-B-B explicitly selects Normal and preserves independent constant phase model",()=>{
 let i=example(),r=E.calculate(i);
 assert.equal(r.cruiseProfile.id,"normal");assert.equal(r.cruiseProfile.speed.kt,92);
 assert.equal(r.route.durationKind,"phased-estimate");assert.ok(r.fuel.requiredL>0);
 const old=E.calculate(F.demoInput());approx(r.route.flightMinutes,old.route.flightMinutes);approx(r.fuel.requiredL,old.fuel.requiredL);
 assert.equal(r.route.phases[0].name,"Steigen");approx(r.route.phases[0].minutes,(2500-600)/480);
 assert.equal(r.route.phases.at(-1).name,"Sinken");approx(r.route.phases.at(-1).minutes,(2500-400)/500);
 assert.ok(r.route.phases.filter(p=>p.name==="Reise").every(p=>p.tasKt===92));
});
test("switching Eco / Normal / Schnell changes real times fuel and ETA but not phase rates",()=>{
 const i=example(),before=JSON.stringify(i);
 const r=["eco","normal","fast"].map(id=>E.calculate({...i,plan:{...i.plan,cruiseProfileId:id}}));
 assert.ok(r[0].route.flightMinutes>r[1].route.flightMinutes&&r[1].route.flightMinutes>r[2].route.flightMinutes);
 assert.ok(r[0].fuel.tripL<r[1].fuel.tripL&&r[1].fuel.tripL<r[2].fuel.tripL);
 assert.equal(r[0].route.phases[0].minutes,r[2].route.phases[0].minutes);
 assert.equal(r[0].fuel.finalReserveL,r[2].fuel.finalReserveL);
 assert.ok(r[0].navlog.at(-1).etaUtcSec>r[2].navlog.at(-1).etaUtcSec);
 assert.equal(JSON.stringify(i),before);
});
test("missing selection or duplicate IDs never falls back to Normal",()=>{
 const i=example();i.plan.cruiseProfileId="unknown";let r=E.calculate(i);
 assert.equal(r.cruiseProfile,null);assert.equal(r.route.distanceNM,56);assert.equal(r.route.flightMinutes,null);
 assert.ok(r.mass.ramp.massKg>0);i.plan.cruiseProfileId="normal";i.profile.cruiseProfiles.push({...i.profile.cruiseProfiles[1]});
 r=E.calculate(i);assert.equal(r.cruiseProfile,null);assert.equal(r.fuel.requiredL,null);
});
test("partly configured speed or fuel leaves independent outputs visible",()=>{
 const i=example();i.plan.cruiseProfileId="fast";i.profile.cruiseProfiles[2].fuelLph=null;
 let r=E.calculate(i);assert.ok(r.route.flightMinutes>0);assert.equal(r.fuel.requiredL,null);assert.ok(r.mass.takeoff.massKg>0);
 i.profile.cruiseProfiles[2].speed.kt=null;r=E.calculate(i);assert.equal(r.route.flightMinutes,null);assert.equal(r.route.distanceNM,56);
});
test("native adapter only maps available Normal and Eco data; missing Schnell is blank",()=>{
 const p=P.adapt({tas:"92,5",cruise:"18",economyTas:80,economyFuel:13,economySource:"Synthetic reference",confirmed:true},{});
 assert.equal(p.cruiseProfiles[0].speed.kt,92.5);assert.equal(p.cruiseProfiles[1].speed.kt,80);
 assert.equal(p.cruiseProfiles[1].reviewed,false);assert.equal(p.cruiseProfiles[2].speed.kt,null);
 assert.equal(p.cruiseProfiles[2].fuelLph,null);assert.equal(p.cruiseProfiles[2].reviewed,false);
});
test("UI edit updates only one cruise setting; selection and revisions distinct",()=>{
 let i=example();let t=T.applyInput(i,"profile.cruiseProfiles.0.speed.kt","81,5");
 assert.equal(t.profile.cruiseProfiles[0].speed.kt,81.5);assert.equal(i.profile.cruiseProfiles[0].speed.kt,80);
 assert.equal(t.profile.cruiseProfiles[1].speed.kt,92);assert.equal(t.inputRevision,1);
 t=T.applyInput(t,"plan.cruiseProfileId","eco");assert.equal(t.inputRevision,2);
 assert.equal(E.calculate(t).cruiseProfile.id,"eco");
 assert.equal(T.applyInput(t,"plan.cruiseProfileId","unknown"),t);
 assert.equal(T.applyInput(t,"profile.cruiseProfiles.99.speed.kt",90),t);
});
test("explicit fixed performance review invalidates on actual load, height or weather edits",()=>{
 let i=example();i.demoOnly=false;
 for(const [path,v] of [["plan.loadsKg.front",110],["wind.manual.speedKt",20],["route.departureElevationFtMSL",650],["profile.climb.rateFtMin",500]]){
    assert.equal(T.applyInput(i,path,v).profile.phaseConditionsReviewed,false);
 }
});
test("B synthetic runway draft requires both explicit confirmations and chosen allowance",()=>{
 const i=example(),r=E.calculate(i),m=r.mass.takeoff,d=R.syntheticDraft("takeoff",i.context.planKey,m);
 assert.ok(R.validate(d,"takeoff",i.context.planKey,m).length>=2);
 let q=R.install(i,i,r,"takeoff",d);assert.equal(q.template,i);assert.equal(E.calculate(i).runways.takeoff.needTotalM,null);
 d.corrected=true;d.declaredReviewed=true;d.safetyPct="";
 q=R.install(i,i,r,"takeoff",d);assert.ok(q.errors.length>0);
 d.safetyPct=20;q=R.install(i,i,r,"takeoff",d);
 assert.deepEqual(q.errors,[]);const v=E.calculate(q.template).runways.takeoff;
 assert.equal(v.needRollM,384);assert.equal(v.needTotalM,588);assert.equal(v.availableRollM,650);assert.equal(v.availableTotalM,700);
 assert.equal(v.referenceMassKg,m.massKg);assert.equal(v.comparisonStatus,"computed-not-clearance");
});
test("B landing compares total only against LDA, never declares independent roll capacity",()=>{
 const i=example(),r=E.calculate(i),d=R.syntheticDraft("landing",i.context.planKey,r.mass.arrival);
 Object.assign(d,{corrected:true,declaredReviewed:true});
 const v=E.calculate(R.install(i,i,r,"landing",d).template).runways.landing;
 assert.equal(v.needRollM,336);assert.equal(v.needTotalM,540);assert.equal(v.availableRollM,null);assert.equal(v.availableTotalM,640);
 assert.equal(v.comparisonStatus,"computed-not-clearance");
});
test("B invalid plan/mass/reference or mismatched runway never gives clearance",()=>{
 const i=example(),r=E.calculate(i),d=R.syntheticDraft("takeoff",i.context.planKey,r.mass.takeoff);
 Object.assign(d,{corrected:true,declaredReviewed:true});
 assert.ok(R.validate({...d,massKg:d.massKg+1},"takeoff",i.context.planKey,r.mass.takeoff).length>0);
 assert.ok(R.validate({...d,todaM:500},"takeoff",i.context.planKey,r.mass.takeoff).length>0);
 const q=R.install(i,i,r,"takeoff",d).template;
 q.runways.takeoff.declared.runwayId="different";let v=E.calculate(q).runways.takeoff;
 assert.equal(v.availableTotalM,null);assert.equal(v.comparisonStatus,"incomplete");
 q.runways.takeoff.reference.correctedForConditions=false;v=E.calculate(q).runways.takeoff;assert.equal(v.needTotalM,null);
});
test("B overrun is marked exceedance; confirmed zero extra allowance is explicitly shown",()=>{
 const i=example(),r=E.calculate(i),d=R.syntheticDraft("takeoff",i.context.planKey,r.mass.takeoff);
 Object.assign(d,{corrected:true,declaredReviewed:true,totalM:800,safetyPct:0});
 const v=E.calculate(R.install(i,i,r,"takeoff",d).template).runways.takeoff;
 assert.equal(v.comparisonStatus,"exceeds");assert.ok(v.issues.some(x=>x.code==="zero-margin"));
});
test("native read-only bridge has no fabricated inputs/defaults, maps exact geometry",()=>{
 const p=P.adapt({tas:96,cruise:20,tank1Capacity:60,tank2Capacity:0},{});
 const t=B.blankTemplate(p,{front:"100",fuel1:"30"},null,null,null),s=B.sessionForRoute(S.demo(),["Test A","Test B"],2500,{},"",1);
 const r=A.fromSnapshot([{distance:17.2,track:265}],2500,{},null,null,"phased","route");
 const i=B.flightInput(s,t,r,"route",{mode:"none"},"",1000);
 assert.equal(i.demoOnly,false);assert.equal(i.context.runwayReferenceSchema,2);assert.equal(i.plan.departureUtcSec,null);
 assert.equal(i.plan.fuel.finalReserveMin,null);assert.equal(i.plan.fuel.alternateMode,null);assert.equal(i.profile.climb.rateFtMin,null);
 assert.equal(i.route.legs[0].distanceNM,17.2);assert.equal(i.route.legs[0].trackTrueDeg,265);
 assert.equal(E.calculate(i).route.flightMinutes,null);assert.equal(E.calculate(i).route.distanceNM,17.2);
});
test("actual bridge key changes with phase profile, wind, date, altitude, route and mass",()=>{
 const t=example();t.demoOnly=false;
 const s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),route=t.route,wind=t.wind;
 const key=(a,b,c,d,e)=>B.flightInput(a,b,c,d,e,"weather",1000).context.planKey;
 const k=key(s,t,route,"route",wind);
 for(const [a,b,c,d,e] of [
    [{...s,revision:2},t,route,"route",wind],
    [s,{...t,plan:{...t.plan,cruiseProfileId:"eco"}},route,"route",wind],
    [s,{...t,plan:{...t.plan,departureUtcSec:t.plan.departureUtcSec+60}},route,"route",wind],
    [s,{...t,plan:{...t.plan,loadsKg:{...t.plan.loadsKg,front:101}}},route,"route",wind],
    [s,t,{...route,arrivalElevationFtMSL:500},"route",wind],
    [s,t,route,"other",wind],
    [s,t,route,"route",{...wind,manual:{...wind.manual,speedKt:13}}]
 ])assert.notEqual(key(a,b,c,d,e),k);
 assert.equal(B.flightInput(s,t,route,"route",wind,"weather",2000).context.planKey,k);
});
test("B no old runway reference survives selection change",()=>{
 const s=S.demo(),t=example(),i=T.flightInput(s,t),r=E.calculate(i),d=R.syntheticDraft("takeoff",i.context.planKey,r.mass.takeoff);
 Object.assign(d,{corrected:true,declaredReviewed:true});
 const q=R.install(t,i,r,"takeoff",d).template;
 assert.equal(E.calculate(T.flightInput(s,q)).runways.takeoff.needTotalM,588);
 const switched=T.applyInput(q,"plan.cruiseProfileId","eco");
 assert.equal(E.calculate(T.flightInput(s,switched)).runways.takeoff.needTotalM,null);
});
test("review requires source and usable speed/flow; editing invalidates review",()=>{
 const i=example();let t=T.applyInput(i,"profile.cruiseProfiles.2.reviewed",true);
 assert.equal(t.profile.cruiseProfiles[2].reviewed,true);
 t=T.applyInput(t,"profile.cruiseProfiles.2.speed.kt","");assert.equal(t.profile.cruiseProfiles[2].reviewed,false);
 assert.equal(T.applyInput(t,"profile.cruiseProfiles.2.reviewed",true),t);
 assert.equal(T.applyInput(t,"profile.cruiseProfiles.2.reviewed","1"),t);
});
test("alternate choice may be reverted to unknown; no forced zero reserve",()=>{
 const i=example(),t=T.applyInput(i,"plan.fuel.alternateMode",null);
 assert.equal(E.calculate(t).fuel.alternateL,null);
 assert.equal(E.calculate(t).fuel.requiredL,null);
});
