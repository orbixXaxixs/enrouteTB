const test=require("node:test"),assert=require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm");
const base="../../src/qml/pages/nbgtrial/",B=require(base+"NbgTrialBridge.js"),P=require(base+"NbgProfileAdapter.js"),R=require(base+"RunwayReference.js"),E=require(base+"SimpleFlightPlan.js"),S=require(base+"PlanningState.js"),T=require(base+"TrialPresentation.js"),A=require(base+"NbgRouteAdapter.js");
const js=fs.readFileSync(require.resolve("../../src/qml/pages/nbgtrial/NbgTrialBridge.js"),"utf8");
const fixtureCtx=vm.createContext({});vm.runInContext(fs.readFileSync(__dirname+"/ui/NativeFixture.js","utf8"),fixtureCtx);
const profile=P.adapt(fixtureCtx.profile(),{nativeProfile:true});
function template(){const t=B.blankTemplate(profile,{},12000,500,500); return t;}
test("remember last flight inputs by aircraft across geometry change, reopen, explicit zero and clear",()=>{
 let t=template();
 for(const [path,v] of Object.entries({"plan.loadsKg.front":"125","plan.loadsKg.bag":"0","plan.fuelUsableL.tank1":"46","plan.fuel.contingencyPct":"5","plan.fuel.holdingMin":"0","plan.fuel.finalReserveMin":"35","plan.fuel.alternateMode":"none"}))t=T.applyInput(t,path,v);
 const raw=B.rememberFlightInputs("","SYNTHETIC-A",t);
 assert.equal(JSON.parse(raw).records[0].fuelUsableL.tank1,46);
 const restored=B.restoreFlightInputs(template(),raw,"SYNTHETIC-A");
 assert.deepEqual(restored.plan,t.plan);
 const s=B.sessionForRoute(S.demo(),["SYNTH A","SYNTH B"],2500,{},"",1);
 function calc(k,d){const route=A.fromSnapshot([{distance:d,track:90,name:"Synthetic"}],2500,{},500,500,restored.route.mode,k);return E.calculate(B.flightInput(s,restored,route,k,{mode:"stillAir",explicit:true},"",12000,1013.25))}
 const before=calc("old",20),after=calc("new",30);
 assert.equal(before.fuel.availableL,46);assert.equal(after.fuel.availableL,46);assert.ok(after.fuel.requiredL>before.fuel.requiredL);
 assert.equal(B.restoreFlightInputs(template(),raw,"SYNTHETIC-B").plan.fuelUsableL.tank1,null);
 t=T.applyInput(t,"plan.fuelUsableL.tank1","");
 assert.equal(B.restoreFlightInputs(template(),B.rememberFlightInputs(raw,"SYNTHETIC-A",t),"SYNTHETIC-A").plan.fuelUsableL.tank1,null);
 assert.equal(B.restoreFlightInputs(template(),"invalid","SYNTHETIC-A").plan.fuelUsableL.tank1,null);
});
test("FL95 arithmetic applies both factors, independently of declared distances",()=>{
 const d=R.fl95Distances(250,400,20,25);
 assert.deepEqual([d.needRollM,d.needTotalM],[375,600]);
 assert.equal(R.fl95Distances(500,400,20,25),null);
 assert.equal(R.fl95Distances(250,400,null,25),null);
 assert.equal(R.fl95Distances(250,400,0,20).needTotalM,480);
});
test("profile-based FL95 takeoff: automatic baseline, no favourable wind credit, valid mass, no fabricated declarations",()=>{
 const plan=template(),s=B.sessionForRoute(S.demo(),["SYNTH A","SYNTH B"],2500,{},"",1);
 plan.plan.loadsKg={front:120,rear:0,bag:10};plan.plan.fuelUsableL={tank1:50};plan.plan.fuel.holdingMin=0;plan.plan.fuel.alternateMode="none";plan.plan.fuel.contingencyPct=5;
 const route=A.fromSnapshot([{distance:25,track:90,name:"Synthetic"}],2500,{},500,500,plan.route.mode,"synthetic");
 const input=B.flightInput(s,plan,route,"synthetic",{mode:"stillAir",explicit:true},"",12000,1013.25);
 const c=E.calculate(input);
 const d={massKg:c.mass.takeoff.massKg,planKey:input.context.planKey,runwayId:"01",surface:2,elevation:120,qnh:1013.25,oat:10,grassPct:20,safetyPct:25};
 const ref=R.simpleTakeoffDraft(d,profile);
 assert.ok(ref);assert.equal(ref.baseRollM,340);assert.equal(ref.baseTotalM,440);assert.equal(ref.needRollM,510);assert.equal(ref.needTotalM,660);
 const installed=R.install(input,input,c,"takeoff",ref,true);assert.deepEqual(installed.errors,[]);
 const after=E.calculate(installed.template).runways.takeoff;
 assert.equal(after.needRollM,510);assert.equal(after.needTotalM,660);assert.equal(after.availableRollM,null);assert.equal(after.estimateOnly,true);
 assert.equal(R.simpleTakeoffDraft({...d,oat:99},profile),null);
 assert.equal(R.simpleTakeoffDraft({...d,massKg:900},profile),null);
 const manual=R.simpleTakeoffDraft({...d,manual:true,rollM:220,totalM:330,source:"SYNTHETIC",surface:1},profile);
 assert.equal(manual.needRollM,275);assert.equal(manual.needTotalM,413);
});
test("visual profile shows TOC and TOD from documented allowances, without changing fuel or time",()=>{
 const plan=template(),s=B.sessionForRoute(S.demo(),["SYNTH A","SYNTH B"],2500,{},"",1);
 const route=A.fromSnapshot([{distance:40,track:90,name:"Synthetic"}],2500,{},500,500,plan.route.mode,"synthetic");
 const input=B.flightInput(s,plan,route,"synthetic",{mode:"stillAir",explicit:true},"",12000,1013.25),r=E.calculate(input);
 const original=JSON.stringify(r),v=E.visualTrajectory(input,r,null);
 assert.equal(v.kind,"schematic");assert.deepEqual(v.phases.map(p=>p.name),["Steigen","Reise","Sinken"]);
 assert.equal(v.phases[0].endNM,10);assert.ok(Math.abs(v.phases[1].endNM-(40-100*4/60))<1e-8);
 assert.equal(v.phases[2].toFtMSL,500);assert.equal(JSON.stringify(r),original);
});
test("METAR decodes wind, gusts, visibility, cloud base, negative temperature and QNH",()=>{
 const d=B.decodeMetar("METAR XXXX 011200Z 24012G22KT 8000 -RA BKN014 M02/M05 Q1009");
 assert.equal(d.from,240);assert.equal(d.speed,12);assert.equal(d.gust,22);assert.equal(d.oat,-2);assert.equal(d.qnh,1009);
 assert.ok(d.lines.some(l=>l.label==="Wolken"&&l.value.includes("1400 ft AGL")));
 assert.ok(d.lines.some(l=>l.label==="Wetter"&&l.value.includes("Regen")));
 assert.equal(B.decodeMetar("").lines.length,0);
 assert.equal(B.decodeMetar("METAR XXXX 011200Z VRB05KT CAVOK 10/03 Q1012").variable,true);
});
test("Luftraumbänder are contiguous only while data exists",()=>{
 const ctx=vm.createContext({});vm.runInContext(fs.readFileSync(require.resolve("../../src/qml/pages/RouteProfile.js"),"utf8").replace(/^\.pragma library\s*$/m,""),ctx);
 const a={name:"SYNTHETIC ZONE",category:"C",lower:"2500 ft MSL",upper:"FL 100"};
 const sample=(distance,spaces)=>({distance,terrain:200,spaces});
 const regions=ctx.airspaceRegions([sample(0,[a]),sample(1,[a]),sample(2,[]),sample(3,[a]),sample(4,[a])],1013.25);
 assert.equal(regions.length,2);
 assert.equal(regions[0].parts.length,2);assert.equal(regions[1].parts.length,2);
 assert.equal(regions[0].parts[0].lo,2500);
 assert.ok(Math.abs(regions[0].parts[0].hi-10000)<1);
 assert.equal(ctx.airspaceRegions([sample(0,[a]),sample(1,[a])],NaN).length,0);
});

test("fuel diagram represents consumption, reserve, surplus and shortage without inventing unknown values",()=>{
 const parts=(a,t,r,n=t+r)=>S.fuelBarParts({availableL:a,tripL:t,reserveL:r,requiredL:n});
 const ok=parts(50,15,10);assert.equal(ok.trip,0.3);assert.equal(ok.reserve,0.2);assert.ok(Math.abs(ok.surplus-0.5)<1e-9);assert.equal(ok.shortage,0);
 const short=parts(20,15,10);
 assert.equal(short.trip,0.6);assert.equal(short.reserve,0.4);assert.equal(short.stock,0.8);assert.equal(short.shortage,0.2);
 assert.equal(parts(0,15,10).shortage,1);
 assert.equal(parts(25,15,10).shortage,0);
 assert.equal(parts(null,15,10),null);
 assert.equal(parts(50,null,10),null);
 assert.equal(parts(50,15,10,26),null);
 assert.equal(parts(0,0,0),null);
});
