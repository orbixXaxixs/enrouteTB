const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const base=path.resolve(__dirname,'../../src/qml/pages/nbgtrial');
const S=require(base+'/PlanningState.js'), B=require(base+'/NbgTrialBridge.js'), E=require(base+'/SimpleFlightPlan.js'),P=require(base+'/NbgProfileAdapter.js'),A=require(base+'/NbgRouteAdapter.js');
test('native projection does not depend on Array.flatMap or leak demo state when missing data',()=>{
 const context=vm.createContext({});vm.runInContext('delete Array.prototype.flatMap;',context);
 vm.runInContext(fs.readFileSync(base+'/TrialPresentation.js','utf8'),context);
 const t=B.blankTemplate(P.adapt({},{}),{},null,null,null),s=B.sessionForRoute(S.demo(),[],null,{},' ',0);
 const input=B.flightInput(s,t,A.fromSnapshot([],null,{},null,null,t.route.mode,''),'',{mode:'none'},'',10000,NaN);
 const projected=context.project(s,E.calculate(input),input);
 assert.equal(projected.isSynthetic,false);assert.equal(projected.summary.distanceNM,null);
 assert.ok(projected.issues.length);assert.equal(projected.waypoints.length,0);
 const safe=S.unavailableNative(['TEST A','TEST B'],'TEST');assert.equal(safe.presentationError,true);assert.equal(safe.isSynthetic,false);
 assert.equal(safe.summary.requiredL,null);assert.deepEqual(safe.fuel.details,[]);assert.equal(safe.runway.takeoff.needTotalM,null);
});
test('one owner per action and no demo header or nested bottom sheet in native workspace',()=>{
 const read=n=>fs.readFileSync(base+'/'+n,'utf8'),w=read('PlanningWorkspace.qml'),p=read('NbgTrialPage.qml'),r=read('RoutePanel.qml'),d=read('TrialInputDialog.qml');
 assert.equal((w.match(/text:"Wegpunkt suchen"/g)||[]).length,1);assert.doesNotMatch(p,/text:"Wegpunkt suchen"/);
 assert.equal((r.match(/type:"route.undo"/g)||[]).length,1);assert.doesNotMatch(p,/Accessible.name:"Letzte Routeänderung rückgängig"/);
 assert.doesNotMatch(w,/sheetFraction|demo\.reset|detailsOpen|TextUnderIcon/);
 for(const a of ['aircraft.select','departure.open','altitude.common','native.windEdit']){assert.ok(d.includes(a));assert.ok(!r.includes(a));}
 assert.match(p,/NBG_PLANNER_SNAPSHOT/);assert.match(p,/State.unavailableNative/);
});
