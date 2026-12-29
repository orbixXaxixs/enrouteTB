const test=require("node:test"),assert=require("node:assert/strict"),fs=require("fs"),vm=require("vm"),path=require("path");
const root="../../src/qml/pages/",P=require(root+"nbgtrial/NbgProfileAdapter.js"),B=require(root+"nbgtrial/NbgTrialBridge.js"),A=require(root+"nbgtrial/NbgRouteAdapter.js"),
 E=require(root+"nbgtrial/SimpleFlightPlan.js"),R=require(root+"nbgtrial/RunwayReference.js"),T=require(root+"nbgtrial/TrialPresentation.js"),S=require(root+"nbgtrial/PlanningState.js");
function qmlModule(file){const m=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,root,file),"utf8").replace(/^\.pragma library\s*$/m,""),m);return m}
const FP=qmlModule("FlightPlanning.js"),AD=qmlModule("AircraftProfileData.js"),AP=qmlModule("AltitudePerformance.js");
const rows=[];
for(const height of [0,500])for(const temp of [0,20])for(const head of [0,10])rows.push({stage:"takeoff",mass:800,height,temp,head,surface:1,slope:0,roll:250+height/10+temp*2-head*3,total:350+height/10+temp*2-head*3,reference:true,source:"SYNTHETISCHE Tabelle"});
rows.push({stage:"landing",mass:565.24,height:100,temp:10,head:0,surface:1,slope:0,roll:200,total:300,source:"SYNTHETISCHE Tabelle"});
const curve={basis:"pressure",maxHeight:6000,cLow:0,cHigh:6000,cTasLow:90,cTasHigh:102,cFuelLow:16,cFuelHigh:22,
 sLow:0,sHigh:6000,sRateLow:800,sRateHigh:400,sFuelLow:24,sFuelHigh:18,dRate:600,dFuel:12,climbCas:70,descentCas:90};
const raw={name:"SYNTHETISCHES PROFIL",source:"Synthetische Stammdaten",empty:400,moment:160,
 maxTakeoff:800,maxLanding:790,minMass:400,knee:400,frontLow:.25,frontHigh:.25,aftLow:.60,aftHigh:.60,
 frontArm:.4,frontMax:200,frontMin:0,rearMax:0,bagArm:.6,bagMax:30,density:.72,tank1Capacity:60,tank1Arm:.5,tank2Capacity:0,
 tas:100,cruise:20,taxi:2,planSource:"SYNTHETISCHE Planungsannahmen",planClimbMin:6,planDescMin:4,planClimbFlow:24,planDescFlow:12,
 planReserveMin:30,planTakeoffSafety:25,planLandingSafety:30,grassRollMinPct:15,demonstratedCrosswind:12,
 planningCurveJson:JSON.stringify(curve),runwayTableJson:JSON.stringify(rows),economyTas:80,economyFuel:16,economySource:"Synthetischer Referenzpunkt"};
const near=(a,b,tol=1e-8)=>assert.ok(Math.abs(a-b)<tol,a+" != "+b);
function input(){
 const native=AD.fromAircraft({name:raw.name,planningData:raw,cruiseSpeed:{toKN:()=>raw.tas},fuelConsumption:{toLPH:()=>raw.cruise}});
 const profile=P.adapt(native,{nativeProfile:true}),t=B.blankTemplate(profile,{front:120,bag:10,fuel1:50,extraPct:5},10000,500,500);
 t.plan.fuel.holdingMin=0;t.plan.fuel.alternateMode="none";
 const route=A.fromSnapshot([{name:"Demo A → B",distance:30,track:90},{name:"Demo B → C",distance:20,track:90}],2500,{},500,500,t.route.mode,"synthetic");
 const s=B.sessionForRoute(S.demo(),["Demo A","Demo B","Demo C"],2500,{},"10:00",0);
 return B.flightInput(s,t,route,"synthetic",{mode:"stillAir",explicit:true},"",10000,1013.25)
}
test("native profile adapter uses FL95 settings, default reserve, all tanks/stations/moment and runway table",()=>{
 const i=input(),p=i.profile;
 assert.equal(i.route.mode,"allowances");assert.equal(i.plan.fuel.finalReserveMin,30);assert.equal(p.weight.emptyMomentKgM,160);
 assert.equal(p.weight.densityKgL,.72);assert.equal(p.weight.stations[1].maxKg,0);assert.equal(i.plan.loadsKg.rear,0);
 assert.equal(p.tanks.length,1);assert.equal(p.tanks[0].usableCapacityL,60);assert.equal(p.cruiseProfiles.length,2);
 assert.equal(JSON.parse(p.runwayTableJson).length,9);assert.equal(p.runwayDefaults.takeoffSafety,25);assert.equal(p.runwayDefaults.landingSafety,30);
 assert.equal(p.planningCurve.cTasHigh,102);assert.equal(p.planningCurve.climbSpeed.kt,70);
});
test("FL95 calculation independently reconciles time, fuel, ETA, mass and moment without false vertical trajectory",()=>{
 const i=input(),r=E.calculate(i);
 // 50/100 h cruise, plus 6+4 min; 10 l cruise +2.4+0.8 l.
 near(r.route.flightMinutes,40);near(r.route.flightFuelL,13.2);assert.equal(r.route.durationKind,"allowance-estimate");
 assert.deepEqual(r.route.phases,[]);near(r.fuel.requiredL,25.86);near(r.fuel.marginL,24.14);near(r.fuel.arrivalL,34.8);
 near(r.fuel.afterLandingL,34.8);near(r.navlog[0].min,24);near(r.navlog[1].min,16);
 near(r.navlog.at(-1).etaUtcSec,12400);near(r.navlog.at(-1).fuelRemainingL,34.8);
 near(r.mass.takeoff.massKg,530+48*.72);near(r.mass.arrival.massKg,530+34.8*.72);
 near(r.mass.arrival.cgM,(160+120*.4+10*.6+34.8*.72*.5)/(530+34.8*.72));
});
test("eco changes time, fuel, reserve and ETA rather than leaving normal profile active",()=>{
 const i=input();i.plan.cruiseProfileId="eco";const r=E.calculate(i);
 near(r.route.flightMinutes,47.5);near(r.fuel.finalReserveL,8);near(r.route.flightFuelL,13.2);
});
test("explicit FL95 model never invents flight-phase consumption or reserve, invalid fuel input leaves total open",()=>{
 const i=input();i.profile.phaseAllowance.climbFlow=null;assert.equal(E.calculate(i).route.flightFuelL,null);
 const j=input();j.plan.fuel.finalReserveMin=null;assert.equal(E.calculate(j).fuel.requiredL,null);
});
test("bounded flight curve computes a contiguous path and uses pressure/OAT, step integration, distinct cruise fuel",()=>{
 const i=input();i.route.mode="curve";i.route.performanceOatC=10; i.profile.landingAllowanceL=0;
 const r=E.calculate(i);
 assert.equal(r.route.durationKind,"phased-estimate");assert.ok(r.route.phases.some(p=>p.name==="Steigen"&&p.steps.length>1));
 near(r.route.phases.reduce((v,p)=>v+p.distanceNM,0),50);
 near(r.route.phases.reduce((v,p)=>v+p.fuelL,0),r.route.flightFuelL);
 assert.equal(r.route.phases[0].fromFtMSL,500);assert.equal(r.route.phases.at(-1).toFtMSL,500);
 const a=E.planningAir(2500,1013.25,10),b=AP.atmosphere(2500,10);
 near(a.pressure,b.pressure,1e-6);near(a.density,b.density,1e-6);near(a.sigma,b.sigma,1e-9);
 const other=JSON.parse(JSON.stringify(i));other.route.performanceOatC=30;
 assert.notEqual(E.calculate(other).route.flightMinutes,r.route.flightMinutes);
});
test("missing/invalid atmospheric inputs, out-of-range speeds, curve + eco never extrapolate",()=>{
 const i=input();i.route.mode="curve";i.route.performanceOatC=null;assert.equal(E.calculate(i).route.flightMinutes,null);
 i.route.performanceOatC=10;i.route.legs[0].altitudeFtMSL=6500;assert.equal(E.calculate(i).route.flightMinutes,null);
 i.route.legs[0].altitudeFtMSL=2500;i.plan.cruiseProfileId="eco";assert.equal(E.calculate(i).route.flightMinutes,null);
});
test("separately sourced complete handbuch curve is read with TAS basis; one point is not promoted to full curve",()=>{
 const native={...raw,...curve,perfSource:"Synthetische Referenz",perfBasis:"pressure",climbTas:75,descentTas:95};
 const i=P.adapt(native,{nativeProfile:true});assert.equal(i.nativeCurve.climbSpeed.basis,"TAS");
 assert.equal(P.adapt({...native,sHigh:""},{nativeProfile:true}).nativeCurve,null)
});
test("automatic takeoff from native table rounds conservatively; needed distance survives missing declared distances",()=>{
 const i=input(),r=E.calculate(i),m=r.mass.takeoff;
 const d={planKey:i.context.planKey,massKg:m.massKg,runwayId:"01",safetyPct:i.profile.runwayDefaults.takeoffSafety,declaredReviewed:false};
 const c={height:200,temp:10,head:5,cross:0,gustDifferent:false,slope:0,surface:1};
 const match=R.tableDraft(d,"takeoff",i.profile,r,c);
 assert.ok(match);near(match.rollM,340);near(match.totalM,440);
 match.corrected=true;const x=R.install(i,i,r,"takeoff",match,true);
 assert.deepEqual(x.errors,[]);const v=E.calculate(x.template).runways.takeoff;
 assert.equal(v.needRollM,425);assert.equal(v.needTotalM,550);assert.equal(v.availableTotalM,null);
});
test("grass requires explicit estimate, minimum defined correction, never upgrades to confirmed AFM",()=>{
 const i=input(),r=E.calculate(i),d={planKey:i.context.planKey,massKg:r.mass.takeoff.massKg,runwayId:"01",safetyPct:25,declaredReviewed:true,declaredSource:"SYNTHETIC",toraM:900,todaM:950};
 const c={height:200,temp:10,head:5,cross:0,gustDifferent:false,slope:0,surface:2,grassPct:15};
 assert.equal(R.tableDraft(d,"takeoff",i.profile,r,c),null);
 const ref=R.tableDraft(d,"takeoff",i.profile,r,{...c,grassEstimate:true});
 assert.ok(ref.estimateOnly);ref.corrected=true;
 const y=E.calculate(R.install(i,i,r,"takeoff",ref,true).template).runways.takeoff;
 assert.equal(y.comparisonStatus,"estimated-not-clearance");assert.ok(y.issues.some(x=>x.code==="estimated"));
 assert.equal(R.tableDraft(d,"takeoff",i.profile,r,{...c,grassEstimate:true,grassPct:10}),null)
});
test("table refuses tailwind, crosswind, gust, missing values, slope or outside range; no landing substitute",()=>{
 const i=input(),r=E.calculate(i),d={massKg:r.mass.takeoff.massKg},c={height:200,temp:10,head:5,cross:0,gustDifferent:false,slope:0,surface:1};
 for(const change of [{head:-2},{cross:3},{gustDifferent:true},{slope:1},{height:900},{temp:NaN}])
    assert.equal(R.tableDraft(d,"takeoff",i.profile,r,{...c,...change}),null);
 assert.equal(R.tableDraft({massKg:r.mass.arrival.massKg},"landing",i.profile,r,c),null);
});
test("presentation groups missing details but never suppresses separate actual warnings",()=>{
 const i=input();i.plan.loadsKg.front=300;i.plan.fuel.contingencyPct=null;i.plan.fuel.finalReserveMin=null;
 const r=E.calculate(i),s=B.sessionForRoute(S.demo(),["Demo A","Demo B","Demo C"],2500,{},"10:00",0),v=T.project(s,r,i);
 assert.ok(v.rawIssues.length>=v.issues.length);
 assert.ok(v.issues.some(x=>x.severity==="warning"&&x.text.includes("Stationslast")));
 assert.equal(v.issues.filter(x=>x.text==="Kraftstoffplanung ergänzen").length,1)
});

test("report uses the tested output exactly with FL95 sections, fuel ETA and mass",()=>{
 const i=input(),r=E.calculate(i),s=B.sessionForRoute(S.demo(),["Demo A","Demo B","Demo C"],2500,{},"10:00",0);
 const v=T.project(s,r,i),report=T.reportText(v,"2000-01-01T10:00:00Z");
 for(const phrase of ["40,0 min","25,9 l","34,8 l","Abflugpauschale: 2,4 l","Reiseflug: 10,0 l","Anflugpauschale: 0,8 l","564,6 kg","555,1 kg","03:26Z","Keine Flugfreigabe"])
    assert.ok(report.includes(phrase),phrase)
 assert.equal((report.match(/NAVIGATIONSLOG/g)||[]).length,1)
});
test("takeoff-only view does not repeatedly flag unsupported landing; arrival mass remains calculated",()=>{
 const i=input(),r=E.calculate(i),v=T.project(B.sessionForRoute(S.demo(),["Demo A","Demo B","Demo C"],2500,{},"10:00",0),r,i);
 assert.equal(v.takeoffReviewOnly,true);assert.ok(v.mass.landingKg>0);
 assert.equal(v.rawIssues.filter(x=>x.category==="runway").length,r.runways.takeoff.issues.length);
 assert.ok(T.reportText(v,"2000-01-01T10:00:00Z").includes("Landestreckenplanung: für einen späteren Entwicklungsstand vorgesehen."));
});

test("packaged runway helpers work from an empty dialog and preserve legacy reference math",()=>{
 const legacy=qmlModule("RunwayPerformance.js"),i=input(),r=E.calculate(i);
 const blank=R.conditionsForDraft({});
 assert.equal(blank.temp,null);assert.ok(Number.isNaN(blank.height));assert.ok(blank.gustDifferent);
 assert.equal(R.tableDraft({}, "takeoff", i.profile,r,blank),null);
 const d={massKg:r.mass.takeoff.massKg,elevation:"200",qnh:"1013,25",oat:"10",heading:"90",windFrom:"90",windSpeed:"5",gust:"5",surface:1,slope:"0"};
 const c=R.conditionsForDraft(d);
 near(c.height,legacy.pressureAltitude(200,1013.25));near(c.head,5);near(c.cross,0);
 const oldMatch=FP.tableReference(i.profile.runwayTableJson,"takeoff",{...c,mass:d.massKg,referenceMass:800,minMass:400}).match;
 const match=R.tableDraft(d,"takeoff",i.profile,r,c);
 assert.equal(match.rollM,oldMatch.roll);assert.equal(match.totalM,oldMatch.total);
 assert.equal(match.source,oldMatch.source);
 const invalid=JSON.stringify(JSON.parse(i.profile.runwayTableJson).slice(1));
 assert.equal(R.selectRunwayPoint(invalid,"takeoff",{...c,mass:d.massKg,referenceMass:800,minMass:400}),null);
 const tail=R.conditionsForDraft({...d,windFrom:"270"});assert.equal(R.tableDraft(d,"takeoff",i.profile,r,tail),null);
});
test("cold planner initialization with an empty route and empty aircraft leaves unknown values without throwing",()=>{
 const p=P.adapt(AD.fromAircraft(null),{nativeProfile:true});
 const s=B.sessionForRoute(S.demo(),[],null,{},"",0);
 const t=B.blankTemplate(p,{},null,null,null);
 const route=A.fromSnapshot([],null,{},null,null,t.route.mode,"");
 const i=B.flightInput(s,t,route,"",{mode:"unknown"},"",10000,NaN);
 const r=E.calculate(i),v=T.project(s,r,i);
 assert.ok(v&&v.summary&&v.runway&&v.mass&&Array.isArray(v.issues));
 assert.equal(v.runway.takeoff.needRollM,null);
 assert.equal(v.mass.takeoffKg,null);
 assert.equal(R.tableDraft({},"takeoff",i.profile,r,R.conditionsForDraft({})),null);
});

test("cold low-density departure with variable leg altitudes: native estimate completes phases, fuel, CG, navlog and report",()=>{
 const i=input();
 assert.equal(i.route.allowLowerReferenceEstimate,true);
 i.route.mode="curve";i.profile.planningCurve.basis="density";
 i.route.performanceOatC=3;i.route.performanceQnh=1023;
 i.route.legs[0].altitudeFtMSL=4200;i.route.legs[1].altitudeFtMSL=3300;
 i.route.departureElevationFtMSL=350;i.route.arrivalElevationFtMSL=650;
 i.profile.landingAllowanceL=0;
 i.wind={mode:"manual",explicit:true,manual:{fromDeg:200,speedKt:22,source:"SYNTHETIC WIND"}};
 assert.ok(E.planningAir(350,1023,3).density<0);
 const strict=structuredClone(i);strict.route.allowLowerReferenceEstimate=false;
 const broken=E.calculate(strict);
 assert.equal(broken.route.durationKind,"cruise-estimate");
 assert.ok(broken.route.issues.some(a=>a.code==="phase-data"));
 assert.equal(broken.fuel.requiredL,null);assert.equal(broken.mass.arrival,null);
 const r=E.calculate(i),phases=r.route.phases;
 assert.equal(r.route.durationKind,"phased-estimate");
 assert.equal(r.route.lowerReferenceUsed,true);
 assert.equal(r.route.issues.filter(a=>a.code==="lower-reference").length,1);
 assert.deepEqual(phases.map(p=>p.name),["Steigen","Reise","Sinken","Reise","Sinken"]);
 assert.equal(phases[0].lowerReferenceUsed,true);
 assert.equal(phases[0].fromFtMSL,350);assert.equal(phases.at(-1).toFtMSL,650);
 near(phases.reduce((v,p)=>v+p.distanceNM,0),50);
 near(phases.reduce((v,p)=>v+p.minutes,0),r.route.flightMinutes);
 near(phases.reduce((v,p)=>v+p.fuelL,0),r.route.flightFuelL);
 for(let k=1;k<phases.length;k++){
    near(phases[k-1].endNM,phases[k].startNM);
    near(phases[k-1].toFtMSL,phases[k].fromFtMSL);
 }
 near(r.fuel.requiredL,r.fuel.taxiL+r.fuel.tripL+r.fuel.landingAllowanceL+r.fuel.contingencyL+r.fuel.alternateL+r.fuel.holdingL+r.fuel.finalReserveL);
 near(r.fuel.marginL,r.fuel.availableL-r.fuel.requiredL);
 near(r.navlog.at(-1).fuelRemainingL,r.fuel.arrivalL);
 near(r.mass.arrival.massKg,r.mass.takeoff.massKg-r.route.flightFuelL*i.profile.weight.densityKgL);
 assert.ok(Number.isFinite(r.mass.arrival.cgM));assert.ok(r.mass.trajectory.length>=2);
 const trajectory=E.visualTrajectory(i,r,null);
 assert.deepEqual(trajectory.phases,phases);assert.match(trajectory.label,/Randwert-Schätzung/);
 const s=B.sessionForRoute(S.demo(),["SYNTHETIC A","SYNTHETIC B","SYNTHETIC C"],2500,{},"10:00",0);
 const v=T.project(s,r,i);
 assert.ok(S.fuelBarParts(v.fuel));assert.match(v.fuel.note,/Schätzung/);
 assert.equal(v.mass.landingKg,r.mass.arrival.massKg);
 near(v.log.at(-1).fuelRemainingL,r.fuel.arrivalL);
 assert.match(T.reportText(v,"2000-01-01"),/unterer Tabellenrand/);
 assert.match(T.project(s,broken,strict).fuel.note,/Flugphase außerhalb/);
});

test("low cruise reference is labelled; no above-table extrapolation or invalid weather or impossible phase is hidden",()=>{
 const i=input();i.route.mode="curve";i.profile.landingAllowanceL=0;
 i.profile.planningCurve={...i.profile.planningCurve,basis:"density",cLow:1200};
 i.route.performanceOatC=0;i.route.performanceQnh=1020;
 i.route.legs[0].altitudeFtMSL=1500;i.route.legs[1].altitudeFtMSL=1700;
 const r=E.calculate(i);
 assert.equal(r.route.durationKind,"phased-estimate");
 assert.ok(r.route.phases.some(p=>p.name==="Reise"&&p.lowerReferenceUsed));
 for(const mutate of [
    q=>q.route.legs[1].altitudeFtMSL=9000,
    q=>q.route.performanceOatC=null,
    q=>q.route.performanceQnh=700,
    q=>q.route.legs[0].distanceNM=.1,
    q=>{q.wind={mode:"manual",explicit:true,manual:{fromDeg:0,speedKt:150,source:"SYNTHETIC"}}}
 ]){
    const j=structuredClone(i);mutate(j);
    const x=E.calculate(j);assert.equal(x.route.flightMinutes,null);assert.equal(x.fuel.requiredL,null);
    assert.deepEqual(x.route.phases,[]);
 }
});

test("build 50: per-leg OAT is sampled at leg altitude and estimated midpoint UTC; fallback is explicit",()=>{
 const i=input(),legs=i.route.legs,wind=()=>({fromDeg:0,speedKt:0}),calls=[];
 const temps=B.legTemperatures(legs,10000,100,wind,(index,epoch,ft)=>{calls.push([index,epoch,ft]);return index===0?10:NaN},6,15);
 assert.deepEqual(calls,[[0,10540,2500],[1,11440,2500]]);
 assert.deepEqual(temps.byLeg[legs[0].id],{c:10,source:"forecast"});
 assert.deepEqual(temps.byLeg[legs[1].id],{c:6,source:"manual"});
 assert.equal(temps.complete,true);
 const metar=B.legTemperatures(legs,10000,100,wind,()=>NaN,null,0);
 assert.equal(metar.byLeg[legs[1].id].c,0);assert.equal(metar.byLeg[legs[1].id].source,"metar");
 assert.equal(B.legTemperatures(legs,10000,100,wind,()=>NaN,null,null).complete,false);
 const t=B.legTemperatures(legs,10000,100,()=>null,()=>{throw Error("No estimated UTC")},0,null);
 assert.equal(t.byLeg[legs[0].id].c,0);
});
test("build 50: distinct leg temperatures affect calculation and fallback note, not a global override",()=>{
 const i=input();i.route.mode="curve";i.route.performanceOatC=null;
 i.profile.planningCurve.basis="density";
 i.route.performanceOatByLeg=Object.fromEntries(i.route.legs.map((l,j)=>[l.id,{c:j?18:8,source:j?"manual":"forecast"}]));
 i.route.allowLowerReferenceEstimate=true;
 const r=E.calculate(i);assert.equal(r.route.durationKind,"phased-estimate");
 assert.deepEqual(r.route.temperatureFallback,["manual"]);
 assert.notEqual(r.route.legs[0].cruisePerf.speed.kt,r.route.legs[1].cruisePerf.speed.kt);
 const s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{},"",0),v=T.project(s,r,i);
 assert.match(v.fuel.note,/OAT-Rückfallebene.*manuelle Temperatur/);
 assert.match(v.windDetail,/18 °C \(manuell\)/);
 assert.match(T.reportText(v,"2000-01-01"),/OAT-Rückfallebene/);
 const j=JSON.parse(JSON.stringify(i));j.route.performanceOatByLeg[j.route.legs[1].id]={c:null,source:"missing"};
 assert.equal(E.calculate(j).route.flightFuelL,null);
});
test("build 50: taxi and additional landing fuel affect balances, mass, log and export once, including FL95 allowances",()=>{
 const i=input(),before=E.calculate(i);i.profile.taxiL=3.5;i.profile.landingAllowanceL=2.25;
 i.flightOverrides={"profile.taxiL":3.5,"profile.landingAllowanceL":2.25};
 const after=E.calculate(i);
 near(after.fuel.requiredL,before.fuel.requiredL+3.75);
 near(after.fuel.afterLandingL,before.fuel.arrivalL-3.75);
 near(after.mass.takeoff.massKg,before.mass.takeoff.massKg-1.5*.72);
 near(after.mass.afterLanding.massKg,before.mass.arrival.massKg-3.75*.72);
 near(after.navlog.at(-1).fuelRemainingL,after.fuel.arrivalL);
 const s=B.sessionForRoute(S.demo(),["A","B","C"],2500,{},"",0),v=T.project(s,after,i);
 assert.equal(v.fuel.details.filter(x=>x.label.includes("Landepauschale")).length,1);
 near(v.fuel.details.find(x=>x.label.includes("Landepauschale")).value,2.25);
 assert.match(T.reportText(v,"2000-01-01"),/Nach Landepauschale:/);
 const remembered=B.rememberFlightInputs("","SYNTHETIC",i);
 const restored=B.restoreFlightInputs(input(),remembered,"SYNTHETIC");
 assert.equal(restored.profile.taxiL,3.5);assert.equal(restored.profile.landingAllowanceL,2.25);
 const cleared=JSON.parse(JSON.stringify(i));cleared.profile.landingAllowanceL=null;cleared.flightOverrides["profile.landingAllowanceL"]=null;
 assert.equal(E.calculate(cleared).fuel.requiredL,null);
});
test("build 50: profile zoom stays inside route and runway comparison uses a common scale with missing distances",()=>{
 const z=S.profileZoom(80,1,0,4,.5);assert.deepEqual(z,{start:30,end:50,span:20,zoom:4});
 assert.deepEqual(S.profileWindow(80,4,100),{start:60,end:80,span:20,zoom:4});
 const g=S.runwayGraph({needRollM:300,needTotalM:550,availableRollM:250,availableTotalM:900});
 assert.equal(g.scale,900);assert.equal(g.rows[0].exceeds,true);assert.equal(g.rows[1].exceeds,false);
 assert.equal(S.runwayGraph({needRollM:300,needTotalM:550}).rows[1].availableFraction,null);
});
