const test=require("node:test");
const assert=require("node:assert/strict");
const P=require("../../src/qml/pages/nbgtrial/SimpleFlightPlan.js");
const F=require("./TrialFixture.js");
const demo=()=>F.demoInput();
const approx=(a,b,tol=1e-8)=>assert.ok(Math.abs(a-b)<tol,`${a} != ${b}`);
test("synthetic phased VFR calculation accounts for each NM and phase exactly once",()=>{
 const i=demo(),r=P.calculate(i);
 assert.equal(r.testOnly,true);assert.equal(r.route.durationKind,"phased-estimate");
 assert.equal(r.route.distanceNM,56);
 approx(r.route.phases.reduce((s,p)=>s+p.distanceNM,0),56);
 approx(r.route.flightMinutes,r.route.phases.reduce((s,p)=>s+p.minutes,0));
 approx(r.route.flightFuelL,r.route.phases.reduce((s,p)=>s+p.fuelL,0));
 assert.equal(r.route.phases[0].name,"Steigen");assert.equal(r.route.phases.at(-1).name,"Sinken");
 assert.equal(r.route.phases[0].fromFtMSL,600);assert.equal(r.route.phases.at(-1).toFtMSL,400);
 approx(r.fuel.requiredL,r.fuel.taxiL+r.fuel.tripL+r.fuel.landingAllowanceL+r.fuel.contingencyL+r.fuel.alternateL+r.fuel.holdingL+r.fuel.finalReserveL);
 approx(r.fuel.marginL,48-r.fuel.requiredL);assert.equal(r.runways.takeoff.needTotalM,null);
});
test("calculation is deterministic and does not mutate input",()=>{
 const i=demo(),original=JSON.stringify(i);
 assert.deepEqual(P.calculate(i),P.calculate(i));assert.equal(JSON.stringify(i),original);
});
test("explicit speed-only mode never supplies a complete fuel or landing result",()=>{
 const i=demo();i.route.mode="cruiseOnly";i.profile={cruise:{speed:{basis:"TAS",kt:90}}};
 const r=P.calculate(i);assert.equal(r.route.distanceNM,56);assert.ok(r.route.cruiseMinutes>0);
 assert.equal(r.route.flightMinutes,null);assert.equal(r.fuel.requiredL,null);assert.equal(r.mass.arrival,null);
});
test("no wind does not become calm; intentional still-air mode is labeled",()=>{
 const i=demo();delete i.wind;let r=P.calculate(i);
 assert.equal(r.route.distanceNM,56);assert.equal(r.route.cruiseMinutes,null);
 i.wind={mode:"stillAir",explicit:true};r=P.calculate(i);
 approx(r.route.cruiseMinutes,56*60/92);assert.match(r.route.legs[0].wind.source,/Windstille/);
});
test("true wind triangle headwind/tailwind/crosswind and impossible wind",()=>{
 approx(P.windTriangle(90,0,{fromDeg:0,speedKt:20}).gsKt,70);
 approx(P.windTriangle(90,0,{fromDeg:180,speedKt:20}).gsKt,110);
 const cross=P.windTriangle(100,0,{fromDeg:90,speedKt:20});
 approx(cross.gsKt,Math.sqrt(10000-400));assert.ok(cross.headingTrueDeg>0&&cross.headingTrueDeg<90);
 assert.equal(P.windTriangle(90,0,{fromDeg:90,speedKt:90}),null);
 assert.equal(P.windTriangle(90,0,{fromDeg:0,speedKt:100}),null);
});
test("IAS is not mislabeled TAS; only explicit applicable density gives approximation",()=>{
 assert.equal(P.trueSpeed({basis:"IAS",kt:90},{}),null);
 approx(P.trueSpeed({basis:"IAS",kt:90},{valid:true,densityRatio:.81}),100);
 assert.equal(P.trueSpeed({basis:"TAS",kt:90},null),90);
});
test("phase performance missing retains cruise estimate and independent mass",()=>{
 const i=demo();delete i.profile.climb.rateFtMin;const r=P.calculate(i);
 assert.ok(r.route.cruiseMinutes>0);assert.equal(r.route.flightMinutes,null);
 assert.equal(r.fuel.requiredL,null);assert.ok(r.mass.ramp.massKg>0);assert.ok(r.mass.takeoff.massKg>0);
 assert.equal(r.mass.arrival,null);
});
test("unreviewed phase data does not silently become a full flight estimate",()=>{
 const i=demo();i.profile.phaseConditionsReviewed=false;const r=P.calculate(i);
 assert.equal(r.route.durationKind,"cruise-estimate");assert.equal(r.route.flightMinutes,null);
 assert.ok(r.route.issues.some(x=>x.code==="phase-conditions"));
});
test("phase overlap blocked rather than double count",()=>{
 const i=demo();i.route.legs[0].distanceNM=.1;i.route.legs[0].altitudeFtMSL=7000;
 const r=P.calculate(i);assert.equal(r.route.flightMinutes,null);
 assert.ok(r.route.issues.some(x=>x.code==="phase-overlap"));
});
test("per-leg altitude change is represented with correct distance integral",()=>{
 const i=demo();i.route.legs[1].altitudeFtMSL=3500;
 const r=P.calculate(i);assert.equal(r.route.durationKind,"phased-estimate");
 assert.ok(r.route.phases.some(p=>p.fromFtMSL===2500&&p.toFtMSL===3500&&p.name==="Steigen"));
 assert.ok(r.route.phases.some(p=>p.fromFtMSL===3500&&p.toFtMSL===2500&&p.name==="Sinken"));
 approx(r.route.phases.reduce((s,p)=>s+p.distanceNM,0),56);
});
test("planned ceiling exceeded or unknown arrival elevation does not pretend full plan",()=>{
 let i=demo();i.profile.maxPlanningAltitudeFtMSL=2000;
 assert.ok(P.calculate(i).route.issues.some(x=>x.code==="altitude-limit"));
 i=demo();i.route.arrivalElevationFtMSL=null;assert.equal(P.calculate(i).route.flightMinutes,null);
});
test("forecast validity tied to plan key, time and every leg; no background requests",()=>{
 const i=demo(),perLeg=Object.fromEntries(i.route.legs.map(l=>[l.id,{fromDeg:240,speedKt:12,source:"DEMO cache"}]));
 i.wind={mode:"forecast",validated:true,weatherKey:i.context.weatherKey,validUntilEpochSec:i.context.nowEpochSec+1000,perLeg};
 assert.ok(P.calculate(i).route.flightMinutes>0);
 i.context.weatherKey="changed";assert.equal(P.calculate(i).route.flightMinutes,null);
 i.wind.weatherKey="changed";i.context.nowEpochSec+=1001;assert.equal(P.calculate(i).route.cruiseMinutes,null);
 i.context.nowEpochSec-=1001;delete i.wind.perLeg["a-b"];assert.equal(P.calculate(i).route.flightMinutes,null);
});
test("partial fuel data leaves time visible; no missing reserve becomes zero",()=>{
 const i=demo();delete i.plan.fuel.finalReserveMin;delete i.profile.climb.fuelLph;
 const r=P.calculate(i);assert.ok(r.route.flightMinutes>0);assert.equal(r.route.flightFuelL,null);
 assert.equal(r.fuel.finalReserveL,null);assert.equal(r.fuel.requiredL,null);assert.equal(r.fuel.marginL,null);
});
test("actual litres and declared capacity checked: no hidden auto-fill",()=>{
 let i=demo();i.plan.fuelUsableL.tank1=45;let r=P.calculate(i);
 assert.equal(r.fuel.availableL,null);assert.ok(r.issues.some(x=>x.code==="tank-capacity"));
 i=demo();delete i.plan.fuelUsableL.tank2;r=P.calculate(i);assert.equal(r.fuel.availableL,null);
});
test("negative fuel margin and arrival shortage stay visible",()=>{
 const i=demo();i.plan.fuelUsableL={tank1:2,tank2:0};const r=P.calculate(i);
 assert.ok(r.fuel.marginL<0);assert.ok(r.issues.some(x=>x.code==="arrival-shortage"));
 assert.equal(r.mass.arrival,null);
});
test("alternate optionality explicit; diversion route calculated separately",()=>{
 const i=demo();delete i.plan.fuel.alternateMode;assert.equal(P.calculate(i).fuel.requiredL,null);
 i.plan.fuel.alternateMode="route";i.plan.fuel.alternateLandingAllowanceL=.8;
 i.alternate={mode:"phased",departureElevationFtMSL:400,arrivalElevationFtMSL:500,legs:[{id:"alt",distanceNM:30,trackTrueDeg:150,altitudeFtMSL:2500}]};
 const r=P.calculate(i);assert.ok(r.alternate.flightFuelL>0);approx(r.fuel.alternateL,r.alternate.flightFuelL+.8);
});
test("weight independent of known waypoint heading and tank arms; no implicit empty definition",()=>{
 let i=demo();delete i.wind;i.profile.tanks[0].armM=null;let r=P.calculate(i);
 assert.ok(r.mass.ramp.massKg>0);assert.equal(r.mass.ramp.cgM,null);assert.equal(r.mass.arrival,null);
 i=demo();i.profile.weight.emptyIncludesUnusable=false;r=P.calculate(i);assert.equal(r.mass.ramp,null);
});
test("mass and CG: multiple arms require order for future CG, but mass remains available",()=>{
 const i=demo(),full=P.calculate(i);assert.ok(full.mass.takeoff.cgM>0);
 assert.ok(full.mass.arrival.cgM>0);assert.ok(full.mass.trajectory.length>=3);
 i.plan.burnOrder=[];const r=P.calculate(i);assert.ok(r.mass.ramp.cgM>0);
 assert.ok(r.mass.takeoff.massKg>0);assert.equal(r.mass.takeoff.cgM,null);assert.equal(r.mass.cgPathStatus,"unknown");
});
test("mass limits, station limit and CG path notes independent",()=>{
 const i=demo();i.profile.weight.maxTakeoffKg=450;i.profile.weight.stations[0].maxKg=90;
 const r=P.calculate(i);
 assert.ok(r.mass.issues.some(x=>x.code==="takeoff-limit"));assert.ok(r.mass.issues.some(x=>x.code==="station-limit"));
});
test("CG interior extremum outside limits although endpoints within",()=>{
 const env=[{massKg:100,forwardM:.1,aftM:.4},{massKg:200,forwardM:.1,aftM:.8}];
 // At 100 kg: 40 kg*m, at 200 kg:160 kg*m. Linear moment is 1.2m-80,
 // whereas aft boundary m*(.004m) is 90 at m=150; moment is 100.
 const a={massKg:200,momentKgM:160,cgM:.8},b={massKg:100,momentKgM:40,cgM:.4};
 assert.equal(P.segmentOutside(env,a,b),true);
});
test("runway shows missing reason and never derives TODA from TORA",()=>{
 const i=demo(),r=P.calculate(i);
 assert.equal(r.runways.takeoff.needTotalM,null);assert.equal(r.runways.takeoff.availableRollM,650);
 const mass=r.mass.takeoff;
 i.runways.takeoff.reference={applicable:true,planKey:i.context.planKey,source:"Synthetic source",massKg:mass.massKg,rollM:300,totalM:470,safetyPct:20};
 delete i.runways.takeoff.declared.todaM;
 const v=P.calculate(i).runways.takeoff;
 assert.equal(v.needRollM,360);assert.equal(v.needTotalM,564);assert.equal(v.availableTotalM,null);assert.equal(v.comparisonStatus,"incomplete");
});
test("runway data key/review/mass changes invalidate only required figures",()=>{
 const i=demo(),r=P.calculate(i);
 i.runways.takeoff.reference={applicable:true,planKey:i.context.planKey,source:"Synthetic source",massKg:r.mass.takeoff.massKg,rollM:300,totalM:470,safetyPct:20};
 assert.equal(P.calculate(i).runways.takeoff.needTotalM,564);
 i.plan.loadsKg.front+=1;assert.equal(P.calculate(i).runways.takeoff.needTotalM,null);
 i.plan.loadsKg.front-=1;i.context.planKey="new";let v=P.calculate(i).runways.takeoff;
 assert.equal(v.needTotalM,null);assert.equal(v.availableRollM,null);
});
test("runway total can be shown if known; exceeds comparison is warning, not clearance",()=>{
 const i=demo(),mass=P.calculate(i).mass.takeoff;
 const ref={applicable:true,planKey:i.context.planKey,source:"DEMO",massKg:mass.massKg,totalM:710,safetyPct:0};
 let v=P.runwayPlan("takeoff",{reference:ref,declared:i.runways.takeoff.declared},mass,i.context);
 assert.equal(v.needRollM,null);assert.equal(v.needTotalM,710);assert.equal(v.comparisonStatus,"exceeds");
 ref.totalM=500;ref.rollM=300;v=P.runwayPlan("takeoff",{reference:ref,declared:i.runways.takeoff.declared},mass,i.context);
 assert.equal(v.comparisonStatus,"computed-not-clearance");
});
test("navigation log keeps true headings and cumulative ETA and remaining fuel",()=>{
 const i=demo(),r=P.calculate(i);
 approx(r.navlog.at(-1).etaUtcSec,i.plan.departureUtcSec+r.route.flightMinutes*60,1e-5);
 approx(r.navlog.at(-1).fuelRemainingL,r.fuel.arrivalL);
 assert.equal(r.navlog[0].headingReference,"true");
});
