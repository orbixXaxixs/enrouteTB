const test = require('node:test');
const assert = require('node:assert/strict');
const S = require('../../src/qml/pages/nbgtrial/PlanningState.js');
const run=(s,a)=>S.transition(s,a).state;
const demo=()=>S.demo();

test('fixture is synthetic and initial start distance is explicitly unknown',()=>{
 const s=demo();assert.match(s.scenario,/DEMO/);assert.equal(s.aircraft,'DEMO-Profil');
 assert.equal(s.runway.takeoff.needTotalM,null);
 assert.ok(s.runway.takeoff.reasons.length);assert.equal(S.fmt(null,0,'m'),'—');
});
test('route insert is immutable, invalidates geometry and calculation, no weather IO',()=>{
 const s=demo(), r=S.transition(s,{type:'route.insert',index:1,x:.50,y:.50});
 assert.equal(s.waypoints.length,4);assert.equal(r.state.waypoints.length,5);
 assert.equal(r.state.routeRevision,1);assert.equal(r.state.summary.minutes,null);
 assert.equal(r.state.fuel.requiredL,null);assert.equal(r.state.wind.status,'check-cache');
 assert.equal(r.effect,null);assert.equal(r.state.wind.requestCount,0);
 assert.equal(r.state.wind.cacheRevision,0);assert.equal(r.state.runway.takeoff.needTotalM,null);
});
test('endpoint dragging and removing forbidden in demo',()=>{
 const s=demo();assert.equal(run(s,{type:'route.movePoint',index:0,x:.3,y:.5}),s);
 assert.equal(run(s,{type:'route.remove',index:3}),s);
 assert.equal(run(s,{type:'route.reorder',index:1,to:0}),s);
});
test('waypoint can be moved, reordered and removed, IDs stay stable',()=>{
 let s=demo();s=run(s,{type:'route.movePoint',index:1,x:.3,y:.6});assert.equal(s.waypoints[1].x,.3);
 s=run(s,{type:'route.reorder',index:1,to:2});assert.equal(s.waypoints[2].id,'b');
 s=run(s,{type:'route.remove',index:2});assert.equal(s.waypoints.length,3);assert.equal(s.waypoints[0].id,'a');assert.equal(s.waypoints[2].id,'d');
});
test('leg-specific height overrides common and invalidates derived data without a fetch',()=>{
 let s=demo();const r=S.transition(s,{type:'altitude.leg',index:1,ft:3000});s=r.state;
 assert.equal(S.legHeight(s,1),3000);assert.equal(S.legHeight(s,0),2500);
 assert.equal(s.log.length,0);assert.equal(s.mass.takeoffKg,null);assert.equal(r.effect,null);
 s=run(s,{type:'altitude.common',ft:2700});assert.equal(S.legHeight(s,1),3000);assert.equal(S.legHeight(s,0),2700);
});
test('topology changes explicitly reset overrides so a height cannot follow wrong leg',()=>{
 let s=run(demo(),{type:'altitude.leg',index:1,ft:4200});
 s=run(s,{type:'route.insert',index:0,x:.2,y:.6});
 assert.deepEqual(s.legAltitudes,{});
});
test('invalid input, out-of-bounds point, NaN and no-change intents rejected',()=>{
 const s=demo();
 for(const a of [{type:'altitude.leg',index:99,ft:3000},{type:'altitude.common',ft:NaN},
  {type:'departure.change',local:'26:03'},{type:'route.insert',index:1,x:1.9,y:.5},
  {type:'altitude.common',ft:2500},{type:'route.remove',index:-1}]){
  assert.strictEqual(run(s,a),s);
 }
});
test('selection and briefing focus do not invalidate or trigger IO',()=>{
 let s=demo();const rev=s.revision;
 s=run(s,{type:'route.selectLeg',index:2});assert.equal(s.revision,rev);assert.equal(s.summary.distanceNM,56);
 const r=S.transition(s,{type:'briefing.select',id:'airspace'});
 assert.equal(r.state.selectedLeg,1);assert.equal(r.state.selectedIssue,'airspace');
 assert.equal(r.effect,null);assert.equal(r.state.wind.requestCount,0);
});
test('runway selector changes only presentation; no auto weather request',()=>{
 const s=demo(),r=S.transition(s,{type:'runway.stage',stage:'alternate'});
 assert.equal(r.state.runway.stage,'alternate');assert.deepEqual(r.state.summary,s.summary);
 assert.equal(r.effect,null);assert.equal(r.state.revision,s.revision);
});
test('departure change invalidates briefing, inputs again explicit',()=>{
 const r=S.transition(demo(),{type:'departure.change',local:'12:45'});
 assert.equal(r.state.departureLocal,'12:45');assert.equal(r.state.briefing.notam,'Erneut prüfen');
 assert.equal(r.state.summary.requiredL,null);assert.equal(r.effect,null);
});
test('explicit wind intent generates exactly one effect and deduplicates pending clicks',()=>{
 const r=S.transition(demo(),{type:'wind.request'});assert.equal(r.effect.type,'wind.request');assert.equal(r.state.wind.requestCount,1);
 const repeat=S.transition(r.state,{type:'wind.request'});assert.equal(repeat.effect,null);assert.strictEqual(repeat.state,r.state);
 const s=run(r.state,{type:'wind.result',id:r.effect.id,revision:r.effect.revision,ok:true});
 assert.equal(s.wind.status,'demo-cache');assert.equal(s.wind.requestId,null);
});
test('response from prior revision cannot be accepted after route change',()=>{
 const r=S.transition(demo(),{type:'wind.request'});
 const s=run(r.state,{type:'route.movePoint',index:1,x:.4,y:.4});
 assert.strictEqual(run(s,{type:'wind.result',id:r.effect.id,revision:r.effect.revision,ok:true}),s);
 assert.equal(s.wind.status,'check-cache');
});
test('reset does not allow delayed response into new session',()=>{
 const r=S.transition(demo(),{type:'wind.request'}),reset=run(r.state,{type:'demo.reset'});
 const next=S.transition(reset,{type:'wind.request'});
 assert.notEqual(next.effect.id,r.effect.id);assert.notEqual(next.effect.revision,r.effect.revision);
 assert.strictEqual(run(next.state,{type:'wind.result',id:r.effect.id,revision:r.effect.revision,ok:true}),next.state);
});
test('error and absent runway values never become zero or green',()=>{
 const r=S.transition(demo(),{type:'wind.request'});const s=run(r.state,{type:'wind.result',id:r.effect.id,revision:r.effect.revision,ok:false});
 assert.equal(s.wind.status,'unavailable');assert.equal(S.barRatio(null,650),null);
 assert.equal(S.barRatio(340,null),null);assert.equal(S.barRatio(650,0),null);
 assert.equal(S.barRatio(700,650),1);assert.equal(S.fmt(NaN,1,'l'),'—');
});
test('pixel-space hit testing protects endpoints, locates interior and leg',()=>{
 const p=demo().waypoints;
 assert.equal(S.hitTest(p,150,730,1000,1000,18),null);
 assert.deepEqual(S.hitTest(p,380,510,1000,1000,18),{kind:'point',index:1});
 assert.deepEqual(S.hitTest(p,505,470,1000,1000,18),{kind:'leg',index:1});
 assert.equal(S.hitTest(p,20,20,1000,1000,18),null);
});
