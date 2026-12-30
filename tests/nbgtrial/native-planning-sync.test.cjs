const test=require("node:test");
const assert=require("node:assert/strict");
const Bridge=require("../../src/qml/pages/nbgtrial/NbgTrialBridge.js"),State=require("../../src/qml/pages/nbgtrial/PlanningState.js"),
 Route=require("../../src/qml/pages/nbgtrial/NbgRouteAdapter.js"),Trial=require("../../src/qml/pages/nbgtrial/TrialPresentation.js"),
 Engine=require("../../src/qml/pages/nbgtrial/SimpleFlightPlan.js"),Fixture=require("./TrialFixture.js");
const names=["DEMO-A","DEMO-B","DEMO-C"],key="synthetic-route";
const initial=()=>Bridge.sessionForRoute(State.demo(),names,2500,{},"",1);
test("dragging a leg survives a native wind editor round trip unchanged",()=>{
 const edited=State.transition(initial(),{type:"altitude.leg",index:1,ft:4200}).state;
 const native=Bridge.nativeHeights(key,key,edited.altitudeFt,edited.legAltitudes,2);
 assert.equal(Bridge.sameHeights(edited,native),true);
 const returned=Bridge.sessionForRoute(State.demo(),names,native.commonFt,native.legAltitudes,"",2);
 assert.equal(State.legHeight(returned,0),2500);
 assert.equal(State.legHeight(returned,1),4200);
});
test("native height changes are read back, with no overrides from a different route",()=>{
 const s=initial();
 const fromNative=Bridge.nativeHeights(key,key,3500,{"0":4500,"1":5000,"2":9000,"x":1000},2);
 assert.deepEqual(fromNative,{commonFt:3500,legAltitudes:{"0":4500,"1":5000}});
 assert.equal(Bridge.sameHeights(s,fromNative),false);
 assert.deepEqual(Bridge.nativeHeights("new",key,3500,fromNative.legAltitudes,2).legAltitudes,{});
});
test("common and individual height rules match native planning, clear overrides explicitly",()=>{
 let s=State.transition(initial(),{type:"altitude.leg",index:1,ft:14500}).state;
 assert.equal(State.legHeight(s,1),14500);
 const invalid=State.transition(s,{type:"altitude.leg",index:1,ft:15001}).state;
 assert.equal(invalid,s);
 s=State.transition(s,{type:"altitude.common",ft:3500}).state;
 assert.equal(State.legHeight(s,0),3500);assert.equal(State.legHeight(s,1),14500);
 s=State.transition(s,{type:"altitude.clearOverrides"}).state;
 assert.equal(State.legHeight(s,1),3500);
 assert.deepEqual(Bridge.nativeHeights(key,key,0,{"0":0,"1":16000},2),{commonFt:null,legAltitudes:{}});
});
test("adopt native weather mode but never reuse manual wind from a changed route",()=>{
 assert.equal(Bridge.nativeWind(key,key,"forecast",22,12).mode,"forecast");
 assert.equal(Bridge.nativeWind("other",key,"manual",22,12).mode,"none");
 assert.equal(Bridge.nativeWind(key,key,"manual",226,12).manual.speedKt,12);
 assert.equal(Bridge.nativeWind(key,key,"manual",0,0,{mode:"stillAir"}).mode,"stillAir");
});
test("projection shows the exact wind and altitude used per section, rejects stale samples",()=>{
 const t=Fixture.demoInput(), rows=[{name:"DEMO-A → DEMO-B",distance:12,track:90},{name:"DEMO-B → DEMO-C",distance:18,track:90}];
 const s=State.transition(initial(),{type:"altitude.leg",index:1,ft:4200}).state;
 const route=Route.fromSnapshot(rows,s.altitudeFt,s.legAltitudes,500,500,"cruiseOnly",key);
 const samples=[{legId:route.legs[0].id,fromDeg:90,speedKt:10},{legId:route.legs[1].id,fromDeg:270,speedKt:20}];
 const wind=Route.forecastFromSamples(route.legs,samples,{validated:true,weatherKey:"sample-4200",validUntilEpochSec:10000,source:"SYNTHETIC WIND"});
 const input=Bridge.flightInput(s,t,route,key,wind,"sample-4200",5000);
 const result=Engine.calculate(input),view=Trial.project(s,result,input);
 assert.equal(view.log[1].altitudeFt,4200);
 assert.equal(view.log[1].wind.speedKt,20);
 assert.ok(view.log[1].gs>view.log[0].gs);
 const stale=Bridge.flightInput(s,t,route,key,wind,"other-height",5000);
 assert.equal(Engine.calculate(stale).route.legs[1].wind,null);
});
test("actual wind interpolation changes forecast and GS when the shared leg height changes",()=>{
 const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
 const inRepo=path.resolve(__dirname,"../../src/qml/items/WindForecastMath.js");
 const source=fs.readFileSync(inRepo,"utf8");
 const windMath=vm.createContext({});
 vm.runInContext(source.replace(/^\.pragma library\s*$/m,""),windMath);
 const coords=(lat,lon)=>({latitude:lat,longitude:lon,isValid:true,
   distanceTo(other){return Math.hypot(other.latitude-lat,other.longitude-lon)*111000},
   azimuthTo(other){return (Math.atan2(other.longitude-lon,other.latitude-lat)*180/Math.PI+360)%360},
   atDistanceAndAzimuth(m,bearing){return coords(lat+m*Math.cos(bearing*Math.PI/180)/111000,lon+m*Math.sin(bearing*Math.PI/180)/111000)}});
 const grid=Array.from({length:25},(_,i)=>[-1+Math.floor(i/5)*0.5,-1+(i%5)*0.5]);
 const times=[3600,7200,10800],hourly={time:times},units={};
 const write=(k,unit,val)=>{hourly[k]=times.map(()=>val);units[k]=unit};
 write("wind_speed_10m","kn",2);write("wind_direction_10m","°",90);
 [1000,925,850,700,600,500].forEach((level,i)=>{
  const suffix=level+"hPa";
  write("geopotential_height_"+suffix,"m",100+700*i);
  write("wind_speed_"+suffix,"kn",5+10*i);write("wind_direction_"+suffix,"°",90);
 });
 const cache={downloaded:3600,model:"ecmwf_ifs025",grid,locations:grid.map(()=>({elevation:0,hourly,hourly_units:units}))};
 const route=[coords(0,0),coords(0,0.12),coords(0,0.24)];
 const s=initial(),edit=State.transition(s,{type:"altitude.leg",index:1,ft:4200}).state;
 const shared=Bridge.nativeHeights(key,key,edit.altitudeFt,edit.legAltitudes,2);
 const before=windMath.planRoute(cache,route,3600,s.altitudeFt,s.legAltitudes,90,15,3600);
 const after=windMath.planRoute(cache,route,3600,shared.commonFt,shared.legAltitudes,90,15,3600);
 assert.equal(before.ok,true);assert.equal(after.ok,true);
 assert.equal(after.rows[1].altitude,4200);
 assert.ok(after.rows[1].wind.speed>before.rows[1].wind.speed);
 assert.ok(after.rows[1].gs<before.rows[1].gs);
 assert.equal(after.rows[0].altitude,before.rows[0].altitude);
});
test("native profile convention and legacy planning assumptions are reused without inventing phase geometry",()=>{
 const Profile=require("../../src/qml/pages/nbgtrial/NbgProfileAdapter.js");
 const raw={name:"SYNTHETIC",empty:350,moment:180,density:.72,tank1Capacity:60,tank1Arm:.6,tank2Capacity:0,
   frontArm:.5,frontMax:160,rearMax:0,bagMax:0,maxTakeoff:600,maxLanding:600,tas:100,cruise:20,taxi:1.2,
   planSource:"SYNTHETIC FORM",planClimbMin:6,planDescMin:4,planClimbFlow:24,planDescFlow:12,planReserveMin:30};
 const profile=Profile.adapt(raw,{nativeProfile:true});
 const t=Bridge.blankTemplate(profile,{front:80,fuel1:30,reserveMin:30,extraPct:5},10000,500,500);
 assert.equal(t.profile.weight.emptyIncludesUnusable,true);
 assert.equal(t.plan.loadsKg.rear,0);assert.equal(t.plan.loadsKg.bag,0);
 t.route={mode:"phased",departureElevationFtMSL:500,arrivalElevationFtMSL:500,
   legs:[{id:"synthetic",distanceNM:50,trackTrueDeg:90,altitudeFtMSL:2500}]};
 t.wind={mode:"stillAir",explicit:true};
 const r=Engine.calculate(t);
 assert.equal(r.route.cruiseMinutes,30);
 assert.equal(r.route.flightMinutes,null);
 assert.equal(r.fuel.cruiseEstimateL,10);
 assert.equal(r.fuel.finalReserveL,10);
 assert.equal(r.fuel.allowanceEstimate.minutes,40);
 assert.ok(Math.abs(r.fuel.allowanceEstimate.litres-13.2)<1e-8);
 assert.equal(r.fuel.requiredL,null);
 assert.ok(r.mass.takeoff.massKg>0);
 assert.equal(r.mass.arrival,null);
 assert.equal(Profile.adapt(raw,{}).weight.emptyIncludesUnusable,false);
});
test("Planner publishes explicit route-scoped heights; still no bidirectional callbacks",()=>{
 const fs=require("node:fs"),path=require("node:path");
 const src=path.resolve(__dirname,"../../src");
 const page=fs.readFileSync(path.join(src,"qml/pages/nbgtrial/NbgTrialPage.qml"),"utf8");
 const editor=fs.readFileSync(path.join(src,"qml/pages/FlightRouteEditor.qml"),"utf8");
 const provider=fs.readFileSync(path.join(src,"weather/ForecastWindProvider.cpp"),"utf8");
 assert.doesNotMatch(page,/function onPlanningSessionChanged\(/);
 assert.doesNotMatch(page,/ForecastWindProvider\.(setPlanningLegAltitude|setPlanningCommonAltitude)\(/);
 assert.match(page,/function publishNativeHeights\(\)[\s\S]*?ForecastWindProvider\.setPlanningHeights\(h.routeKey,h.commonFt/);
 assert.equal((page.match(/ForecastWindProvider\.setPlanningHeights\(/g)||[]).length,1);
 assert.match(page,/Bridge\.readActive\(draftSettings\.activeJson\)/);
 assert.match(page,/StackView\.onActivated:/);
 assert.match(page,/JSON\.parse\(ForecastWindProvider\.planningLegAltitudesJson\)/);
 assert.match(editor,/setPlanningLegAltitude\(windTab\.routeKey,index,value\)/);
 assert.doesNotMatch(page+editor,/ForecastWindProvider\.planningLegAltitudes\s*=/);
 assert.match(provider,/m_planningLegAltitudes = overrides;\s*emit planningSessionChanged\(\);/);
 const open=page.slice(page.indexOf('if(action.type==="native.routeEdit"'),page.indexOf('if(action.type==="input.open"'));
 assert.doesNotMatch(open,/writeNativeHeights/);
});


test("briefing confirmations persist by scope and exact issue and expire or reopen safely",()=>{
 const issue={id:"synthetic-1",category:"Luftraum",severity:"attention",text:"Synthetic area",detail:"Unverified",leg:0,firstNM:2,lastNM:4};
 const now=10000;
 const saved=Bridge.setAcknowledgement("","route-A",issue,now,true);
 assert.equal(Bridge.acknowledgementEntry(saved,"route-A",issue,now+1),now);
 assert.equal(Bridge.acknowledgementEntry(saved,"route-B",issue,now+1),null);
 assert.equal(Bridge.acknowledgementEntry(saved,"route-A",{...issue,detail:"Changed"},now+1),null);
 assert.equal(Bridge.acknowledgementEntry(saved,"route-A",issue,now+10800),null);
 const undone=Bridge.setAcknowledgement(saved,"route-A",issue,now+2,false);
 assert.equal(Bridge.acknowledgementEntry(undone,"route-A",issue,now+3),null);
 assert.equal(Bridge.acknowledgementEntry("bad","route-A",issue,now),null);
});
test("sample warning positions do not highlight across a gap in sampled encounters",()=>{
 const area={name:"SYNTHETIC AREA",category:"D",lower:"0",upper:"3000"};
 const samples=[0,1,2,3].map(distance=>({leg:0,distance,terrain:0,known:true,spaces:distance===2?[]:[area]}));
 const summary=Bridge.profileSummary(samples,[{altitudeFtMSL:2000}],[],1013,()=>({lo:0,hi:3000}));
 assert.equal(summary.issues.length,1);
 assert.equal(summary.issues[0].firstNM,0);
 assert.equal(summary.issues[0].lastNM,1);
 assert.equal(summary.issues[0].hitCount,3);
});
test("PDF lists confirmed issues with timestamp without implying clearance",()=>{
 const t=Fixture.demoInput(), rows=[{name:"DEMO-A → DEMO-B",distance:12,track:90}];
 const s=Bridge.sessionForRoute(State.demo(),["DEMO-A","DEMO-B"],2500,{},"01.01.2000 01:00",1);
 const r=Route.fromSnapshot(rows,2500,{},500,500,"cruiseOnly","synthetic");
 const i=Bridge.flightInput(s,t,r,"synthetic",null,"",5000);
 const v=Trial.project(s,Engine.calculate(i),i);
 v.issues=[{id:"synthetic",text:"SYNTHETIC WARNING",detail:"Check source",acknowledgedAt:10000}];
 const html=Trial.reportHtml(v,"2000-01-01",{plotKeys:["route","profile"]});
 assert.match(html,/SYNTHETIC WARNING/);
 assert.match(html,/Zur Kenntnis genommen.*weiterhin prüfen/);
 assert.match(html,/Bestätigt bedeutet gelesen, nicht freigegeben/);
 assert.match(html,/page-break-before:always">Höhenprofil/);
});

test("section weather overrides are explicit, route-scoped and independently reset",()=>{
 const legs=[{id:"a"},{id:"b"}];
 const record=Bridge.sectionWeatherEdit({},"synthetic-route",2,0,"275","18,5","-3");
 assert.ok(record);assert.equal(Bridge.sectionWeatherEdit(record,"synthetic-route",2,1,"275","","12"),null);
 assert.deepEqual(Bridge.sectionWeatherFor(record,"changed-route",legs),{});
 const byLeg=Bridge.sectionWeatherFor(record,"synthetic-route",legs);
 const wind=Bridge.overlaySectionWind({mode:"stillAir",explicit:true},byLeg,legs);
 assert.equal(Engine.windFor(legs[0],wind,{}).speedKt,18.5);
 assert.equal(Engine.windFor(legs[1],wind,{}).speedKt,0);
 const temps=Bridge.legTemperatures(legs,10000,90,l=>Engine.windFor(l,wind,{}),()=>10,15,12,byLeg);
 assert.equal(temps.byLeg.a.c,-3);assert.equal(temps.byLeg.a.source,"manual-leg");
 assert.equal(temps.byLeg.b.c,15);
 const cleared=Bridge.sectionWeatherEdit(record,"synthetic-route",2,0,"","","");
 assert.deepEqual(Bridge.sectionWeatherFor(cleared,"synthetic-route",legs),{});
});
test("zero usable fuel reference is independent of tank order and not a planned landing",()=>{
 const profile={weight:{emptyKg:500,densityKgL:0.72,emptyIncludesUnusable:true,emptyCgM:0.4,mode:"standard",stations:[{id:"front",armM:0.8,maxKg:200}],maxTakeoffKg:1000,maxLandingKg:1000,envelope:[{massKg:500,forwardM:0.2,aftM:0.8},{massKg:1000,forwardM:0.2,aftM:0.8}]}};
 const plan={loadsKg:{front:80},burnOrder:[]};
 const tanks={totalL:30,rows:[{id:"a",quantityL:15,armM:0.3},{id:"b",quantityL:15,armM:0.5}]};
 const result=Engine.massPlan(profile,plan,{taxiL:2,tripL:5,landingAllowanceL:1},tanks);
 assert.equal(result.zeroFuel.massKg,580);assert.ok(Math.abs(result.zeroFuel.cgM-(500*0.4+80*0.8)/580)<1e-8);
 assert.ok(result.arrival.massKg>result.zeroFuel.massKg);assert.equal(result.arrival.cgM,null);
 assert.equal(result.cgPathStatus,"unknown");
});
