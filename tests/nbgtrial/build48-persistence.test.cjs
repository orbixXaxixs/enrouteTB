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
 assert.doesNotMatch(page,/function onPlanningSessionChanged\(|interval:30000/);
 assert.match(page,/ForecastWindProvider\.setPlanningHeights\(h.routeKey,h.commonFt/);
 assert.match(page,/session=next;publishNativeHeights\(\);rememberActive\(\)/);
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

test("build52 manual directional distances need no optional source, survive reopen, and compare independently",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const draft={runwayId:"01",surface:2,grassPct:20,safetyPct:25,manual:false,submitted:true,toraM:"490",todaM:"650",
  autoRunwayFields:{toraM:false,todaM:false}};
 const w={qnh:1013.25,oat:10,station:"XXXX"};
 const raw=R.currentTakeoffDraft(draft,c.mass.takeoff,i.context.planKey,120,w);
 const saved=B.runwayDraft(B.rememberRunway("","TEST-A",raw),"TEST-A");
 const ref=R.recalculateTakeoff(saved,i,c,NaN,{}),result=E.runwayPlan("takeoff",ref,c.mass.takeoff,i.context);
 assert.deepEqual([result.needRollM,result.needTotalM,result.availableRollM,result.availableTotalM],[510,660,490,650]);
 assert.equal(result.comparisonStatus,"exceeds");assert.match(ref.declared.source,/Manuelle Eingabe/);
 const single=R.recalculateTakeoff({...saved,todaM:""},i,c,NaN,{}),r1=E.runwayPlan("takeoff",single,c.mass.takeoff,i.context);
 assert.equal(r1.availableRollM,490);assert.equal(r1.availableTotalM,null);
 const d=R.declaredDistances({...saved,toraM:"",todaM:"650"},i.context.planKey);
 const noReference=E.runwayPlan("takeoff",{declared:d},c.mass.takeoff,i.context);
 assert.equal(noReference.availableTotalM,650);assert.equal(noReference.needTotalM,null);
 const conflict=R.declaredDistances({...saved,toraM:650,todaM:490},i.context.planKey);
 assert.equal(conflict.conflict,true);assert.equal(conflict.reviewed,false);assert.equal(conflict.toraM,null);
 const opt=B.runwayOptions(["RWY 01 TORA 900 m TODA 950 m"])[0];
 const override=R.runwayDraftWithMetadata(saved,opt);
 assert.equal(override.toraM,"490");assert.equal(override.todaM,"650");
 assert.equal(R.declaredDistances(override,i.context.planKey).origin,"Manuelle Eingabe");
});
test("build52 ground wind components and vector are referenced to true runway course and not used as a distance correction",()=>{
 const obs=B.takeoffWeather({metar:"METAR XXXX 011200Z 05510G18KT CAVOK 10/04 Q1013",station:"XXXX",time:"SYNTHETIC"});
 const draft={runwayId:"01",heading:10,surface:1,safetyPct:25,manual:false,submitted:true};
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const a=R.currentTakeoffDraft(draft,c.mass.takeoff,i.context.planKey,120,obs),wind=R.runwayWind(a);
 assert.ok(Math.abs(wind.head-Math.sqrt(50))<1e-8);assert.ok(Math.abs(wind.cross-Math.sqrt(50))<1e-8);
 assert.equal(wind.gust,18);assert.equal(wind.station,"XXXX");assert.equal(wind.exact,false);
 const arrow=S.runwayWindVector(wind);
 assert.ok(arrow.dx<0&&arrow.dy<0);
 const left=R.runwayWind({...a,heading:100});assert.ok(left.cross<0&&left.head>0);
 const tail=R.runwayWind({...a,heading:235});assert.equal(tail.head,-10);assert.equal(tail.cross,0);
 const unknown=R.runwayWind({...a,heading:""});assert.equal(unknown.head,null);assert.equal(S.runwayWindVector(unknown),null);
 const variable=R.runwayWind({...a,departureWind:B.takeoffWeather({metar:"XXXX 011200Z VRB05KT"}).departureWind});
 assert.equal(variable.head,null);assert.equal(variable.from,null);assert.equal(variable.speed,5);
 const calm=R.runwayWind({...a,heading:"",departureWind:B.takeoffWeather({metar:"XXXX 011200Z 00000KT"}).departureWind});
 assert.equal(calm.head,0);assert.equal(calm.cross,0);
 const saved=B.runwayDraft(B.rememberRunway("","TEST-A",a),"TEST-A");
 assert.deepEqual(R.runwayWind(R.currentTakeoffDraft(saved,c.mass.takeoff,i.context.planKey,NaN,{})),wind);
 const missing=R.currentTakeoffDraft(saved,c.mass.takeoff,i.context.planKey,120,B.takeoffWeather({metar:"XXXX 011200Z CAVOK"}));
 assert.equal(R.runwayWind(missing),null);
 const R1=R.recalculateTakeoff({...saved,qnh:1013.25,oat:10},i,c,120,{}),R2=R.recalculateTakeoff({...saved,qnh:1013.25,oat:10,departureWind:{from:190,speed:30,gust:40}},i,c,120,{});
 assert.ok(R1);assert.deepEqual(R1,R2);
 assert.match(R1.reference.conditions,/tatsächlicher Wind und Neigung nicht korrigiert/);
});
test("build52 midpoint and displaced thresholds are independent of takeoff and declared distances",()=>{
 const rows=B.runwayOptions(["RWY 01/19 900 x 30 m GRASS; 01 DTHR 120 m; 19 displaced threshold 50 m"]);
 assert.equal(rows[0].threshold,120);assert.equal(rows[0].oppositeThreshold,50);
 assert.equal(rows[1].threshold,50);assert.equal(rows[1].oppositeThreshold,120);
 const data=R.runwayDraftWithMetadata({runwayId:"01"},rows[0]),meta=R.runwayMetadata(data);
 assert.equal(meta.thresholdM,120);assert.equal(meta.oppositeThresholdM,50);
 const g=S.runwayGraph({piste:meta,needRollM:500,needTotalM:650});
 assert.equal(g.halfM,450);assert.equal(g.rows[0].available,null);assert.equal(g.rows[0].need,500);
 assert.equal(R.runwayMetadata({...data,thresholdM:900}).thresholdM,null);
 assert.equal(R.runwayMetadata({...data,thresholdM:880,oppositeThresholdM:40}).thresholdM,null);
 assert.equal(B.runwayOptions(["RWY 01/19 900 x 30 m GRASS DTHR 100 m"])[0].threshold,undefined);
 assert.equal(B.runwayOptions(["RWY 01 900 x 30 m GRASS LDA 700 m"])[0].threshold,undefined);
 assert.equal(R.runwayDraftWithMetadata({...data,thresholdM:80,autoRunwayFields:{thresholdM:false}},rows[0]).thresholdM,80);
});

test("experimental wind option is off by default, uses documented headwind grid, and leaves regular takeoff unchanged",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const draft={runwayId:"01",heading:10,surface:2,grassPct:20,safetyPct:25,manual:false,submitted:true,
  departureWind:{from:10,speed:10,gust:18,station:"XXXX",time:"SYNTHETIC",exact:true,variable:false}};
 const d=R.currentTakeoffDraft(draft,c.mass.takeoff,i.context.planKey,120,{qnh:1013.25,oat:10});
 assert.equal(R.experimentalWindTakeoff(d,profile,true).status,"off");
 const on={...d,windExperiment:true};
 const e=R.experimentalWindTakeoff(on,profile,true);
 assert.equal(e.status,"calculated");assert.equal(e.referenceHeadKt,10);assert.equal(e.usedHeadKt,10);
 assert.deepEqual([e.needRollM,e.needTotalM,e.deltaRollM,e.deltaTotalM],[465,615,-45,-45]);
 assert.deepEqual(R.recalculateTakeoff(d,i,c,120,{}),R.recalculateTakeoff(on,i,c,120,{}));
 const saved=B.runwayDraft(B.rememberRunway("","TEST-A",on),"TEST-A");
 assert.equal(saved.windExperiment,true);
 assert.equal(R.experimentalWindTakeoff(R.currentTakeoffDraft(saved,c.mass.takeoff,i.context.planKey,NaN,{}),profile,true).needRollM,465);
 const five=R.experimentalWindTakeoff({...on,departureWind:{...on.departureWind,speed:5,gust:8}},profile,true);
 assert.equal(five.status,"calculated");assert.equal(five.referenceHeadKt,0);assert.equal(five.deltaRollM,0);
 assert.equal(R.experimentalWindTakeoff({...on,departureWind:{...on.departureWind,speed:11,gust:12}},profile,true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff({...on,manual:true},profile,true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff({...on,submitted:false},profile,true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff({...on,departureWind:{...on.departureWind,variable:true}},profile,true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff({...on,departureWind:null},profile,true).status,"unavailable");
 const noWind={...profile,runwayTableJson:JSON.stringify(JSON.parse(profile.runwayTableJson).filter(r=>r.head===0))};
 assert.match(R.experimentalWindTakeoff(on,noWind,true).reason,/keine Wind-Tabellenwerte/);
});
test("experimental tailwind uses adverse gust and only explicitly supported values; crosswind reference guards",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B"],2500,{},"",1),i=input(s,t,"route"),c=E.calculate(i);
 const d=R.currentTakeoffDraft({runwayId:"01",heading:10,surface:1,grassPct:20,safetyPct:25,manual:false,submitted:true,windExperiment:true,
  departureWind:{from:190,speed:5,gust:8,variable:false}},c.mass.takeoff,i.context.planKey,120,{qnh:1013.25,oat:10});
 assert.equal(R.experimentalWindTakeoff(d,profile,true).status,"unavailable");
 const rows=JSON.parse(profile.runwayTableJson);
 const tailRows=rows.filter(r=>r.head===0).map(r=>({...r,head:-10,roll:r.roll+50,total:r.total+50,source:"SYNTHETISCH"}));
 const p={...profile,runwayTableJson:JSON.stringify([...rows,...tailRows])};
 const tail=R.experimentalWindTakeoff(d,p,true);
 assert.equal(tail.status,"calculated");assert.equal(tail.usedHeadKt,-8);assert.equal(tail.referenceHeadKt,-10);
 assert.ok(tail.deltaRollM>0&&tail.deltaTotalM>0);
 assert.equal(R.experimentalWindTakeoff({...d,departureWind:{...d.departureWind,gust:15}},p,true).status,"unavailable");
 const cross={...d,departureWind:{from:100,speed:10,gust:12,variable:false}};
 assert.equal(R.experimentalWindTakeoff(cross,p,true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff(cross,{...p,runwayDefaults:{...p.runwayDefaults,crosswindKt:11}},true).status,"unavailable");
 assert.equal(R.experimentalWindTakeoff(cross,{...p,runwayDefaults:{...p.runwayDefaults,crosswindKt:15}},true).status,"calculated");
});

test("explicit navigation transfer keeps per-leg values and refuses stale or mismatched data",()=>{
 const route={legs:[{id:"synthetic-0",distanceNM:20},{id:"synthetic-1",distanceNM:30}],performanceOatByLeg:{"synthetic-0":{c:5}}};
 const row=(id,nm,min,altitude,windFrom,windKt,fuel)=>({id,nm,min,gs:nm*60/min,plannedAltitudeFtMSL:altitude,wind:{fromDeg:windFrom,speedKt:windKt,source:"synthetic"},heading:90,fuelL:fuel,cruiseFuelL:99,cruisePerf:{speed:{basis:"TAS",kt:100}}});
 const result={route:{durationKind:"phased-estimate"},navlog:[row("synthetic-0",20,15,3000,70,10,3),row("synthetic-1",30,21,4500,280,25,null)]};
 const input={route,wind:{mode:"forecast",validated:true,validUntilEpochSec:2000},plan:{departureUtcSec:1000}};
 const transfer=B.navigationSnapshot(result,input,1000);
 assert.deepEqual(transfer.legs.map(l=>[l.altitudeFt,l.windFrom,l.windKt,l.minutes,l.fuelL]),[[3000,70,10,15,3],[4500,280,25,21,null]]);
 assert.equal(transfer.legs[0].oat,5);
 assert.equal(transfer.legs[1].oat,null);
 assert.equal(B.navigationSnapshot(result,input,2001),null);
 assert.equal(B.navigationSnapshot({...result,navlog:result.navlog.slice().reverse()},input,1000),null);
 assert.equal(B.navigationSnapshot(result,{...input,wind:{mode:"none"}},1000),null);
 const invalid=JSON.parse(JSON.stringify(result));invalid.navlog[0].wind=null;
 assert.equal(B.navigationSnapshot(invalid,input,1000),null);
 invalid.navlog[0]=null;assert.equal(B.navigationSnapshot(invalid,input,1000),null);
});

test("planner height bridge preserves individual integer levels, rejects incomplete data",()=>{
 const s={altitudeFt:3000,legAltitudes:{"0":1700,"1":2300,"3":1300}};
 assert.deepEqual(B.nativeHeightPayload(s,"geometry",2),{routeKey:"geometry",commonFt:3000,overrides:{"0":1700,"1":2300}});
 assert.equal(B.nativeHeightPayload({altitudeFt:null,legAltitudes:{"0":1700}},"geometry",2),null);
 assert.equal(B.nativeHeightPayload(s,"",2),null);
 assert.equal(B.nativeHeightPayload({altitudeFt:1700.5},"geometry",1),null);
});
test("route-only reset removes route geometry and leg state without deleting saved inputs",()=>{
 const page=fs.readFileSync(require.resolve(dir+"NbgTrialPage.qml"),"utf8");
 const reset=page.slice(page.indexOf("function resetRouteOnly()"),page.indexOf("function deleteDraft()"));
 assert.match(reset,/Navigator.flightRoute.clear\(\)/);
 assert.match(reset,/heightRouteKey="";lastLegHeights=\{\}/);
 assert.match(reset,/sessionForRoute\(State.demo\(\),\[\],common,\{\}/);
 assert.doesNotMatch(reset,/draftSettings\.|localInputDefaults|blankTemplate/);
});
test("airspace AGL limits follow terrain and CTR labels take priority over Echo",()=>{
 const rp=vm.createContext({});
 vm.runInContext(fs.readFileSync(require.resolve(dir+"../RouteProfile.js"),"utf8").replace(/^\.pragma library\s*/,""),rp);
 const spaces=[{name:"TEST E",category:"E",lower:"1000 AGL",upper:"2500 AGL"},{name:"TEST CTR",category:"CTR",lower:"GND",upper:"2500 MSL"}];
 const regions=rp.airspaceRegions([{distance:0,terrain:100,spaces},{distance:1,terrain:200,spaces}],1013.25);
 const echo=regions.find(r=>r.category==="E");
 assert.deepEqual(Array.from(echo.parts,p=>p.lo),[1100,1200]);
 assert.deepEqual(Array.from(echo.parts,p=>p.hi),[2600,2700]);
 assert.equal(rp.paintOrder(regions)[0].category,"E");
 assert.equal(rp.labelOrder(regions)[0].category,"CTR");
 assert.equal(rp.regionLabel(echo),"E TEST E");
});

test("METAR layer extraction: AGL, unknown tops, VV, no trend leakage, cache age and compatible interpolation",()=>{
 const c=B.cloudObservation("METAR TEST 010900Z 9999 FEW010 BKN025TCU VV/// TEMPO OVC001");
 assert.deepEqual(c.layers,[{amount:"FEW",baseAglFt:1000,type:""},{amount:"BKN",baseAglFt:2500,type:"TCU"}]);
 assert.equal(c.unknown,true);
 assert.equal(B.cloudObservation("TEST CAVOK").limited,true);
 const station=(station,lon,elevationFt,raw,epoch=1000)=>({station,lat:50,lon,elevationFt,raw,epoch,expires:10000});
 const data=B.cloudStations([station("AAA",0,200,"METAR AAA FEW010"),station("BBB",0.5,400,"METAR BBB FEW010"),station("STALE",1,100,"OVC005",-5000)],2000);
 assert.equal(data.length,2);
 const obs=B.cloudAt({lat:50,lon:.25},data);
 assert.equal(obs.status,"interpolated");assert.ok(Math.abs(obs.layers[0].baseFt-1300)<1);
 assert.equal(obs.layers[0].topFt,undefined);
 assert.equal(B.cloudAt({lat:52,lon:2},data).status,"unknown");
 assert.equal(B.cloudAt({lat:50,lon:0},data).layers[0].baseFt,1200);
 const limited=B.cloudStations([station("AAA",0,200,"METAR AAA CAVOK"),station("BBB",.5,400,"OVC010")],2000);
 assert.equal(B.cloudAt({lat:50,lon:.1},limited).status,"limited");
});
test("structured PDF uses one snapshot, explicitly distinguishes fuel and weight phases and escapes raw observations",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A <test>","B"],2500,{},"01.01.2000 01:00",1);
 const i=input(s,t,"route"),c=E.calculate(i),v=T.project(s,c,i);
 v.briefingLocations=[{role:"Start",name:"TEST",station:"XXXX",metar:"METAR <test> & test",decoded:[]}];
 const plots=T.reportPlots(v,{coords:[[50,1],[50.1,1.1]],samples:[{distance:0,terrain:100},{distance:1,terrain:null},{distance:2,terrain:200}]});
 assert.ok(plots.route&&plots.profile);assert.equal(plots.profile.series.filter(s=>s.color==="#829958").length,2);
 const html=T.reportHtml(v,"2000-01-01",{departure:10000,plotKeys:Object.keys(plots),notams:[{place:"TEST",id:"X",text:"<fake> & test"}]});
 assert.match(html,/A &lt;test&gt;/);assert.match(html,/METAR &lt;test&gt; &amp; test/);
 assert.match(html,/&lt;fake&gt; &amp; test/);
 assert.match(html,/Rest vor Landepauschale/);assert.match(html,/Rest nach Landepauschale/);
 assert.match(html,/Vor Rollen/);assert.match(html,/enroute:\/profile/);
 assert.equal(v.fuel.arrivalL,c.fuel.arrivalL);
 assert.equal(v.mass.rampKg,c.mass.ramp?c.mass.ramp.massKg:null);
});

test("display-only hierarchy clips Echo against C/D/CTR without hiding special-use areas or changing alerts",()=>{
 const rp=vm.createContext({});
 vm.runInContext(fs.readFileSync(require.resolve(dir+"../RouteProfile.js"),"utf8").replace(/^\.pragma library\s*/,""),rp);
 const echo={name:"E TEST",category:"E",lower:"1000 AGL",upper:"6000 MSL"};
 const ctr={name:"CTR TEST",category:"CTR",lower:"GND",upper:"2500 MSL"};
 const c={name:"C TEST",category:"C",lower:"3500 MSL",upper:"4500 MSL"};
 const rmz={name:"RMZ TEST",category:"RMZ",lower:"GND",upper:"4000 MSL"};
 const sample=[{distance:0,terrain:100,spaces:[echo,ctr,c,rmz]},{distance:1,terrain:200,spaces:[echo,ctr,c,rmz]},{distance:2,terrain:100,spaces:[echo]}];
 const raw=rp.airspaceRegions(sample,1013.25),visual=rp.visualRegions(sample,1013.25);
 const rawEcho=raw.find(r=>r.category==="E");assert.equal(rawEcho.parts[0].lo,1100);
 const parts=visual.filter(r=>r.category==="E").flatMap(r=>r.parts);
 const atStart=parts.filter(p=>p.left===0);
 assert.deepEqual(Array.from(atStart,p=>[p.lo,p.hi,p.drawLo,p.drawHi]),[[2500,3500,false,false],[4500,6000,false,true]]);
 assert.ok(parts.some(p=>p.left===1.5&&p.lo===1100&&p.hi===6000&&p.drawLo&&p.drawHi));
 assert.equal(visual.filter(r=>r.category==="RMZ").length,1);
 assert.equal(rawEcho.parts[0].hi,6000);
});
test("PDF plot uses route waypoints, same clipped bands, flight phases and fuel values",()=>{
 const t=template(),s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{"0":1700,"1":2300},"",1);
 const i=input(s,t,"route"),c=E.calculate(i),v=T.project(s,c,i);
 const profileRegions=[{name:"CTR SYNTHETIC",category:"CTR",parts:[{left:0,right:10,lo:0,hi:2500}]}];
 const plots=T.reportPlots(v,{coords:[[50,1],[50.1,1.1],[50.2,1.2]],samples:[{distance:0,terrain:100},{distance:1,terrain:200}],profileRegions});
 assert.equal(plots.profile.stations[0].name,"Start · A");
 assert.equal(plots.profile.stations[2].name,"Ziel · C");
 assert.deepEqual(plots.profile.bands,profileRegions);
 assert.equal(plots.profile.targets[0].ft,1700);
 assert.equal(plots.profile.targets[1].ft,2300);
 assert.equal(plots.route.routeMarkers[2].name,"Ziel · C");
 assert.match(T.reportHtml(v,"2000-01-01",{mapSource:"Synthetic ICAO",mapAttribution:"Synthetic source",plotKeys:Object.keys(plots)}),/Lokale Rasterkarte: Synthetic ICAO · Synthetic source/);
 assert.match(T.reportHtml(v,"2000-01-01",{plotKeys:Object.keys(plots)}),/Keine passende lokale Rasterkarte/);
});


test("flight start reports missing live position and transfer failures without leaving the planner",()=>{
 const page=fs.readFileSync(require.resolve(dir+"NbgTrialPage.qml"),"utf8");
 const code=page.slice(page.indexOf("function showFlightStartError("),page.indexOf("function savePdf()"));
 for(const scenario of [
  {position:false,snapshot:true,activate:true,calls:["dialog"],title:"Keine aktuelle Position"},
  {position:true,snapshot:false,activate:true,calls:["snapshot","dialog"],title:"Flugplanung unvollständig"},
  {position:true,snapshot:true,activate:false,calls:["snapshot","publish","activate","dialog"],title:"Flugstart nicht möglich"},
  {position:true,snapshot:true,activate:true,calls:["snapshot","publish","activate","map"],title:undefined}
 ]){
  const calls=[],dialog={open(){calls.push("dialog")}};
  const ctx=vm.createContext({
   PositionProvider:{receivingPositionInfo:scenario.position},flightStartErrorDialog:dialog,qsTr:s=>s,
   Bridge:{navigationSnapshot(){calls.push("snapshot");return scenario.snapshot?{}:null}},
   calculation:{},calculationInput:{},publishNativeHeights(){calls.push("publish")},
   State:{finite:Number.isFinite},template:{plan:{departureUtcSec:1000}},ForecastWindProvider:{},
   Navigator:{activateFlightPlan(){calls.push("activate");return scenario.activate}},
   Global:{stackView:{pop(){calls.push("map")}}}
  });
  vm.runInContext(code+";startPlannedFlight()",ctx);
  assert.deepEqual(calls,scenario.calls);
  assert.equal(dialog.title,scenario.title);
  if(!scenario.position)assert.match(dialog.message,/Flugplanung bleibt erhalten/);
 }
 assert.match(page,/id:flightStartErrorDialog;modal:true;standardButtons:Dialog.Ok/);
});
