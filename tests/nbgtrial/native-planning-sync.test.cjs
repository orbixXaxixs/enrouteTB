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
