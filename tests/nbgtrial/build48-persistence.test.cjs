const test=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm");
const dir="../../src/qml/pages/nbgtrial/",B=require(dir+"NbgTrialBridge.js"),P=require(dir+"NbgProfileAdapter.js"),R=require(dir+"RunwayReference.js"),E=require(dir+"SimpleFlightPlan.js"),S=require(dir+"PlanningState.js"),T=require(dir+"TrialPresentation.js"),A=require(dir+"NbgRouteAdapter.js");
const ctx=vm.createContext({});vm.runInContext(fs.readFileSync(__dirname+"/ui/NativeFixture.js","utf8"),ctx);
const raw=ctx.profile(),profile=P.adapt(raw,{nativeProfile:true});
const key=(...names)=>JSON.stringify(names.map(c=>[c,c.charCodeAt(0)/10,0,100]));
function template(){
 const t=B.blankTemplate(profile,{front:120,bag:10,fuel1:50,extraPct:5},10000,500,500);
 t.plan.fuel.holdingMin=0;t.plan.fuel.alternateMode="none";t.wind={mode:"stillAir",explicit:true,manual:{fromDeg:null,speedKt:null}};
 return t;
}
function input(s,t,k,now=10000){const route=A.fromSnapshot(Array.from({length:s.waypoints.length-1},(_,i)=>({name:"Synthetic "+i,distance:30,track:90})),s.altitudeFt,s.legAltitudes,500,500,t.route.mode,k);return B.flightInput(s,t,route,k,t.wind,"",now,1013.25)}
test("explicit heights survive insertion, removal and reopen without a native common-altitude overwrite",()=>{
 const old=key("A","B","C"),next=key("A","X","B","C");
 assert.deepEqual(B.explicitHeights(old,next,2500,{"0":3100,"1":1800}),{"0":3100,"1":3100,"2":1800});
 assert.deepEqual(B.explicitHeights(next,old,2500,{"0":3100,"1":3100,"2":1800}),{"0":3100,"1":1800});
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{"0":3100,"1":1800},"",1);
 const saved=B.readActive(B.activeDraft(old,s,t,1013.25,[],"SYNTHETIC"));
 assert.equal(saved.commonFt,2500);assert.deepEqual(saved.legAltitudes,{"0":3100,"1":1800});
 assert.equal(saved.wind.mode,"stillAir");assert.equal(saved.departureUtcSec,10000);
 assert.deepEqual(B.explicitHeights(saved.routeKey,old,saved.commonFt,saved.legAltitudes),s.legAltitudes);
});
test("flight inputs, explicitly cleared fields, and flight overrides stay local across reopening",()=>{
 let t=template();t=T.applyInput(t,"plan.fuelUsableL.tank1","40");
 t=T.applyInput(t,"profile.climb.rateFtMin","600");t.flightOverrides={"profile.climb.rateFtMin":600};
 const serial=B.rememberFlightInputs("","SYNTHETIC",t),restored=B.restoreFlightInputs(template(),serial,"SYNTHETIC");
 assert.equal(restored.plan.fuelUsableL.tank1,40);assert.equal(restored.plan.fuel.holdingMin,0);assert.equal(restored.profile.climb.rateFtMin,600);
 assert.equal(B.restoreFlightInputs(template(),serial,"OTHER").profile.climb.rateFtMin,null);
});
test("saved METAR stays unchanged on unrelated cache changes; explicit refresh and failures handled",()=>{
 const old=[{key:"fake",index:0,metar:"OLD",qnh:1012,oat:5}];
 const changed=[{key:"fake",index:1,metar:"NEW",qnh:1020,oat:12}];
 assert.equal(B.mergeMetars(old,changed,-1)[0].qnh,1012);
 assert.equal(B.mergeMetars(old,changed,1)[0].qnh,1020);
 assert.equal(B.mergeMetars(old,[{key:"fake",index:1,metar:""}],1)[0].qnh,1012);
 assert.equal(B.mergeMetars(old,[{key:"other",index:0,metar:""}],-1)[0].metar,"");
});
test("takeoff draft survives arbitrary route and clock revisions; raw factors not multiplied twice",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{"0":2500},"",1),i=input(s,t,"route1"),c=E.calculate(i);
 const draft={runwayId:"01",surface:2,grassPct:20,safetyPct:25,manual:false,submitted:true,toraM:900,todaM:950,declaredSource:"SYNTHETIC"};
 const saved=B.rememberRunway("","SYNTHETIC FIELD",draft),restored=B.runwayDraft(saved,"SYNTHETIC FIELD");
 const weather={qnh:1013.25,oat:10,station:"XXXX"};
 const ref=R.recalculateTakeoff(restored,i,c,120,weather),first=E.runwayPlan("takeoff",ref,c.mass.takeoff,i.context);
 assert.deepEqual([first.needRollM,first.needTotalM,first.availableRollM,first.availableTotalM],[510,660,900,950]);
 const changed=B.sessionForRoute(S.demo(),["A","X","B"],4200,{"0":4100,"1":3000},"",101),j=input(changed,t,"route2",10300),d=E.calculate(j);
 const ref2=R.recalculateTakeoff(restored,j,d,120,weather),second=E.runwayPlan("takeoff",ref2,d.mass.takeoff,j.context);
 assert.deepEqual([second.needRollM,second.needTotalM,second.availableRollM],[510,660,900]);
 assert.equal(B.runwayDraft(saved,"OTHER FIELD"),null);
 const newPiste=B.rememberRunway(saved,"SYNTHETIC FIELD",{...draft,runwayId:"19",surface:1});
 assert.equal(B.runwayDraft(newPiste,"SYNTHETIC FIELD").runwayId,"19");
 assert.equal(B.runwayDraft(newPiste,"SYNTHETIC FIELD","01").surface,2);
});
test("automatic METAR QNH/OAT update independently, manual edits survive and manual handbook basis is mass-bound",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const d={runwayId:"01",surface:1,safetyPct:25,submitted:true,manualQnh:true,qnh:1010};
 const o=R.currentTakeoffDraft(d,c.mass.takeoff,i.context.planKey,120,{qnh:1025,oat:12,station:"XXXX"});
 assert.equal(o.qnh,1010);assert.equal(o.oat,12);
 const manual={...d,manual:true,rollM:220,totalM:330,source:"SYNTHETIC",manualMassKg:c.mass.takeoff.massKg};
 assert.ok(R.recalculateTakeoff(manual,i,c,120,{qnh:1025,oat:12}));
 const more=template();more.plan.fuelUsableL.tank1+=10;const j=input(s,more,"route"),c2=E.calculate(j);
 assert.equal(R.recalculateTakeoff(manual,j,c2,120,{qnh:1025,oat:12}),null);
});
test("geometric phases in independently selected legs account for all distance, time and fuel exactly once",()=>{
 const t=template();t.route.mode="phased";t.profile.climb={speed:{basis:"TAS",kt:75},rateFtMin:600,fuelLph:24};
 t.profile.descent={speed:{basis:"TAS",kt:95},rateFtMin:500,fuelLph:12};t.profile.phaseConditionsReviewed=true;t.profile.landingAllowanceL=0;
 const s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{"0":3500,"1":2000},"",0),i=input(s,t,"synthetic"),r=E.calculate(i),v=T.project(s,r,i);
 assert.equal(r.route.durationKind,"phased-estimate");
 assert.deepEqual(r.route.phases.map(p=>p.name),["Steigen","Reise","Sinken","Reise","Sinken"]);
 assert.equal(r.route.phases[0].minutes,5);
 assert.equal(r.route.phases[2].minutes,3);
 assert.equal(r.route.phases[4].minutes,3);
 assert.ok(Math.abs(r.route.phases.reduce((a,p)=>a+p.distanceNM,0)-60)<1e-8);
 assert.ok(Math.abs(r.route.flightMinutes-r.navlog.reduce((a,p)=>a+p.min,0))<1e-8);
 assert.ok(Math.abs(r.route.flightFuelL-r.route.phases.reduce((a,p)=>a+p.fuelL,0))<1e-8);
 assert.deepEqual(E.visualTrajectory(i,r,null).phases,r.route.phases);
 assert.ok(T.reportText(v,"2000-01-01").includes("3500 ft MSL"));
});
test("profile curves are preferred over additive allowances when present",()=>{
 assert.equal(B.preferredPhaseMode(profile),"allowances");
 assert.equal(B.preferredPhaseMode({...profile,planningCurve:{}}),"curve");
 assert.equal(B.preferredPhaseMode({...profile,nativeCurve:{}}),"nativeCurve");
});
test("native UI owns persisted settings, no periodic wind invalidation, no legacy altitude signal or full map exit",()=>{
 const page=fs.readFileSync(require.resolve(dir+"NbgTrialPage.qml"),"utf8");
 const workspace=fs.readFileSync(require.resolve(dir+"PlanningWorkspace.qml"),"utf8");
 assert.doesNotMatch(page,/function onPlanningSessionChanged\(|interval:30000|ForecastWindProvider\.setPlanningHeights\(/);
 assert.match(page,/draftSettings\.activeJson=Bridge\.activeDraft/);
 assert.match(page,/heightRouteKey\|\|nativeWaypointKey,persistedSession/);
 assert.match(page,/if\(pts.length\)frozenMetars=Bridge.mergeMetars/);
 assert.match(page,/draftSettings\.runwayInputsJson=Bridge\.rememberRunway/);
 assert.match(page,/if\(action\.type==="map.full"\)\{mapFull=!mapFull/);
 assert.match(workspace,/parent:root.fullMap\?fullMapViewport:mapViewport/);
});

test("reopen keeps submitted weather and geometry without a live station, with manual override and field isolation",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const opt=B.runwayOptions(["RWY 01/19 900 x 30 m GRASS; 01 TORA 850 m; TODA 950 m"],12)[0];
 const d=R.runwayDraftWithMetadata({runwayId:"01",surface:0,grassPct:20,safetyPct:25,manual:false,submitted:true},opt);
 const fresh=R.currentTakeoffDraft(d,c.mass.takeoff,i.context.planKey,120,{qnh:1013.25,oat:10,station:"XXXX",time:"SYNTHETIC"});
 const saved=B.rememberRunway("","TEST-A",fresh),restored=B.runwayDraft(saved,"TEST-A");
 assert.equal(restored.lengthM,900);assert.equal(restored.widthM,30);assert.equal(restored.heading,12);assert.equal(restored.surface,2);
 assert.equal(restored.toraM,850);assert.equal(restored.todaM,950);assert.equal(restored.weatherTime,"SYNTHETIC");
 const live=R.recalculateTakeoff(fresh,i,c,120,{qnh:1013.25,oat:10}),offline=R.recalculateTakeoff(restored,i,c,NaN,{});
 assert.ok(live);assert.deepEqual(offline,live);
 assert.equal(B.runwayDraft(saved,"TEST-B"),null);
 assert.equal(R.currentTakeoffDraft({...restored,manualQnh:true,qnh:""},c.mass.takeoff,"x",120,{qnh:1012}).qnh,"");
 const override=R.runwayDraftWithMetadata({...restored,toraM:800,surface:1,autoRunwayFields:{...restored.autoRunwayFields,toraM:false,surface:false}},opt);
 assert.equal(override.toraM,800);assert.equal(override.surface,1);
 assert.equal(R.runwayDraftWithMetadata({runwayId:"01"},B.runwayOptions(["RWY 01/19 900 x 30 m GRASS"])[0]).toraM,undefined);
 const missing=R.currentTakeoffDraft({runwayId:"01"},c.mass.takeoff,"x",NaN,{});
 assert.equal(missing.qnh,"");assert.equal(missing.oat,"");
});
test("runway drawing uses separate physical scale and directional comparison",()=>{
 const g=S.runwayGraph({needRollM:510,needTotalM:660,availableRollM:500,availableTotalM:950,piste:{lengthM:900,widthM:30,surface:2,id:"01",oppositeId:"19"}});
 assert.equal(g.scale,950);assert.equal(g.length,900);assert.equal(g.rows[0].exceeds,true);assert.equal(g.rows[1].exceeds,false);
 assert.equal(S.runwayGraph({piste:{lengthM:900}}).rows[0].available,null);
 assert.equal(S.runwayGraph({needRollM:510,needTotalM:660,piste:{lengthM:900}}).rows[1].exceeds,false);
});
test("expandable overview shares navlog distance time altitude and leg fuel, not total required fuel",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{"0":3100,"1":1800},"",1),i=input(s,t,"route"),c=E.calculate(i),v=T.project(s,c,i);
 assert.equal(v.log.length,2);assert.deepEqual(v.log.map(l=>l.altitudeFt),[3100,1800]);
 assert.deepEqual(v.log.map(l=>l.fuelL),c.navlog.map(l=>l.fuelL));
 assert.ok(Math.abs(v.log.reduce((sum,l)=>sum+l.fuelL,0)-c.route.flightFuelL)<1e-8);
 assert.ok(Math.abs(v.log.reduce((sum,l)=>sum+l.min,0)-v.summary.minutes)<1e-8);
 assert.ok(v.summary.requiredL>c.route.flightFuelL);
});
