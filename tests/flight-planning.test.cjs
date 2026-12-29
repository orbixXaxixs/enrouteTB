// SPDX-License-Identifier: GPL-3.0-or-later
// Run: node --test tests/flight-planning.test.cjs
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const assert = require('node:assert/strict');
const test = require('node:test');
const src = fs.readFileSync(path.join(__dirname,'../src/qml/pages/FlightPlanning.js'),'utf8').replace(/^\.pragma library\s*/, '');
const P = vm.createContext({});
vm.runInContext(src,P);
const approx=(a,b)=>assert.ok(Math.abs(a-b)<1e-8, a+' != '+b);
const leg=[{name:'A–B',distance:100,track:90}];
const p=()=>P.profile({name:'Synthetic test airplane',empty:500,moment:200,maxTakeoff:800,maxLanding:780,
    minMass:500,knee:650,frontLow:0.2,frontHigh:0.3,aftLow:0.8,aftHigh:0.7,
    frontArm:0.3,rearArm:0.5,bagArm:1,frontMax:200,rearMax:100,bagMax:30,frontMin:50,
    density:0.75,tank1Capacity:100,tank1Arm:0.65,tank2Capacity:30,tank2Arm:0.4,
    tas:100,cruise:20,climb:30,descent:10,taxi:2,confirmed:true});
const i=()=>Object.assign(P.blankPlan(),{front:80,rear:0,bag:10,fuel1:60,fuel2:0,
    windFrom:0,windSpeed:0,climbMin:6,descMin:6,alternateMin:15,reserveMin:30,extraPct:10});
test('locale input and invalid data',()=>{
    approx(P.number(' 1,25 '),1.25);
    for(const x of ['', ' ', null, undefined, '1,2.3', 'Infinity',true,'0x10','1e4']) assert.ok(Number.isNaN(P.number(x)));
});
test('wind triangle: headwind, tailwind, crosswind and unreachable leg',()=>{
    approx(P.windLeg(100,90,100,90,20).minutes,75);
    approx(P.windLeg(100,90,100,270,20).minutes,50);
    const cross=P.windLeg(100,0,100,90,20);
    approx(cross.heading,Math.asin(.2)*180/Math.PI);approx(cross.gs,Math.sqrt(9600));
    assert.equal(P.windLeg(100,0,100,0,100),null);
    assert.equal(P.windLeg(100,0,100,90,101),null);
});
test('fuel: distinct taxi, phases, alternate, reserve and margin',()=>{
    const r=P.calculate(p(),i(),leg);
    approx(r.routeMinutes,60);approx(r.fuel.trip,24);approx(r.fuel.contingency,2.4);
    approx(r.fuel.alternate,5);approx(r.fuel.reserve,10);approx(r.fuel.required,43.4);
    approx(r.fuel.margin,16.6);approx(r.fuel.landing,34);
    assert.equal(r.issues.length,0);
});
test('mass and moment after taxi, destination, dry fuel',()=>{
    const r=P.calculate(p(),i(),leg);
    approx(r.mass.ramp.mass,635);approx(r.mass.ramp.moment,263.25);
    approx(r.mass.takeoff.mass,633.5);approx(r.mass.landing.mass,615.5);
    approx(r.mass.emptyFuel.mass,590);approx(r.mass.emptyFuel.moment,234);
    assert.equal(r.cg.out,false);
});
test('second tank requires explicit sequence and changes moment',()=>{
    const input=i(); input.fuel2=20;
    assert.equal(P.calculate(p(),input,leg).mass,null);
    input.burnOrder=1;const a=P.calculate(p(),input,leg);
    input.burnOrder=2;const b=P.calculate(p(),input,leg);
    approx(a.mass.takeoff.mass,b.mass.takeoff.mass);
    assert.notEqual(a.mass.takeoff.cg,b.mass.takeoff.cg);
});
test('fail closed: capacity, empty data, no reserve, no route, extreme wind',()=>{
    let input=i();input.fuel1=101;let r=P.calculate(p(),input,leg);
    assert.equal(r.mass,null);assert.ok(Number.isNaN(r.fuel.margin));
    input=i();input.reserveMin=0;const partial=P.calculate(p(),input,leg);assert.ok(Number.isNaN(partial.fuel.required));assert.ok(partial.mass.landing);
    assert.equal(P.calculate(p(),i(),[]).fuel,null);
    input=i();input.windFrom=90;input.windSpeed=101;assert.equal(P.calculate(p(),input,leg).fuel,null);
    assert.equal(P.calculate(P.blankProfile(),P.blankPlan(),leg).mass,null);
});
test('insufficient fuel, weight and station warnings',()=>{
    let input=i();input.fuel1=10;let r=P.calculate(p(),input,leg);
    assert.ok(r.fuel.margin<0);assert.equal(r.mass.landing,null);
    const profile=p();profile.maxTakeoff=600;profile.maxLanding=600;profile.frontMax=70;
    r=P.calculate(profile,i(),leg);assert.ok(r.issues.some(x=>x.includes('Abflugmasse überschritten')));
    assert.ok(r.issues.some(x=>x.includes('Stationslast überschritten')));
});
test('unverified imported profile does not invent an envelope',()=>{
    const profile=P.profile({name:'Synthetic STC aircraft',maxTakeoff:800});
    assert.equal(profile.maxTakeoff,800);
    assert.equal(profile.frontLow,'');
    assert.equal(profile.confirmed,false);
    assert.equal(P.validProfile({name:'import',confirmed:true}).confirmed,false);
    assert.equal(P.validProfile({name:'   '}),null);
});
test('detects an interior CG violation despite safe endpoints',()=>{
    // Mass range 100–200, linear bound 0.1–0.9. Actual moment chosen
    // such that actual CG is below aft limit at both endpoints but above inside.
    const profile=P.profile({name:'test',empty:100,moment:9,maxTakeoff:200,maxLanding:200,
        minMass:100,knee:100,frontLow:0,frontHigh:0,aftLow:0.1,aftHigh:0.9,
        frontArm:0,frontMax:0,frontMin:0,density:1,tank1Capacity:100,tank2Capacity:0,tank1Arm:1.70,
        taxi:0,confirmed:true});
    const input=Object.assign(P.blankPlan(),{front:0,rear:0,bag:0,fuel1:100,fuel2:0});
    const r=P.calculate(profile,input,[]);
    assert.ok(r.mass.ramp.cg<0.9);assert.ok(r.mass.emptyFuel.cg<0.1);assert.equal(r.cg.out,true);
});

test('portable file roundtrip resets approval; legacy clipboard supported',()=>{
    const sample=p();
    const text=P.encodeProfileDocument([sample]);
    const doc=JSON.parse(text);
    assert.equal(doc.format,'enroute-aircraft-profiles');
    assert.equal(doc.version,1);
    const parsed=P.parseProfileDocument(text,false);
    assert.equal(parsed[0].empty,500);
    assert.equal(parsed[0].confirmed,false);
    assert.equal(P.parseProfileDocument(JSON.stringify(sample),false),null);
    assert.equal(P.parseProfileDocument(JSON.stringify(sample),true)[0].confirmed,false);
});
test('reject malformed, oversized, unsupported version and unknown fields atomically',()=>{
    const file=profiles=>JSON.stringify({format:'enroute-aircraft-profiles',version:1,profiles});
    assert.equal(P.parseProfileDocument('{',false),null);
    assert.equal(P.parseProfileDocument(' '.repeat(262145),false),null);
    assert.equal(P.parseProfileDocument(file([p(),{name:'Broken',empty:'not a number'}]),false),null);
    assert.equal(P.parseProfileDocument(file([{name:'Unknown',wrongField:1}]),false),null);
    assert.equal(P.parseProfileDocument(file([p(),p()]),false),null);
    assert.equal(P.parseProfileDocument(JSON.stringify({format:'enroute-aircraft-profiles',version:2,profiles:[p()]}),false),null);
    assert.equal(P.parseProfileDocument(file([{name:'Bad',empty:true}]),false),null);
});
test('import copies by default, replaces only explicitly, and preserves originals',()=>{
    const original=p(), incoming=P.copy(original);
    incoming.empty=550;
    const copied=P.mergeProfileDocuments([original],[incoming],false);
    assert.equal(copied.profiles.length,2);
    assert.equal(copied.profiles[1].name,original.name+' (2)');
    assert.equal(copied.profiles[1].confirmed,false);
    const replaced=P.mergeProfileDocuments([original],[incoming],true);
    assert.equal(replaced.profiles.length,1);
    assert.equal(replaced.profiles[0].empty,550);
    assert.equal(original.empty,500);
    assert.equal(original.confirmed,true);
    assert.equal(replaced.index,0);
    assert.equal(P.mergeProfileDocuments([original,original],[incoming],true),null);
});
test('limit and duplicate suffix handling; no partial profile import',()=>{
    const all=Array.from({length:100},(_,i)=>P.profile({name:'Test '+i}));
    assert.equal(P.mergeProfileDocuments(all,[p()],false),null);
    const original=p(), second=P.copy(original);second.name+=' (2)';
    const result=P.mergeProfileDocuments([original,second],[original],false);
    assert.equal(result.profiles[2].name,original.name+' (3)');
    assert.equal(P.mergeProfileDocuments(all,[P.profile({name:'Test 1'})],true).profiles.length,100);
});

test('active Enroute aircraft is the single source of cruise performance',()=>{
    const mock={name:'N-TEST',planningData:{model:'Example',empty:600,moment:240,confirmed:true,tas:999,cruise:999},
        cruiseSpeed:{toKN:()=>95},fuelConsumption:{toLPH:()=>18}};
    let p=P.fromAircraft(mock);
    assert.equal(p.name,'N-TEST · Example');assert.equal(p.empty,600);assert.equal(p.tas,95);assert.equal(p.cruise,18);
    assert.equal(p.confirmed,true);
    mock.cruiseSpeed.toKN=()=>105;assert.equal(P.fromAircraft(mock).tas,105);
    mock.planningData={};mock.fuelConsumption.toLPH=()=>NaN;
    p=P.fromAircraft(mock);assert.equal(p.empty,'');assert.equal(p.cruise,'');assert.equal(p.confirmed,false);
});
test('migration validates all legacy records and retries without clearing the backup',()=>{
    const raw=JSON.stringify([p(),Object.assign(p(),{name:'Another aircraft'})]);
    let called=[];
    let result=P.migrateLegacyProfiles(raw, item=>{called.push(item.name);return called.length===2?'disk error':''});
    assert.equal(result.ok,false);assert.equal(result.count,1);
    called=[];result=P.migrateLegacyProfiles(raw,item=>{called.push(item.name);assert.equal(item.confirmed,false);return ''});
    assert.equal(result.ok,true);assert.equal(result.count,2);
    called=[];result=P.migrateLegacyProfiles(JSON.stringify([p(),{name:'Invalid',empty:true}]),item=>{called.push(item);return ''});
    assert.equal(result.ok,false);assert.equal(called.length,0);
    assert.equal(P.legacySettingsProfiles(JSON.stringify([Object.assign(p(),{tas:999})])),null);
});
test('native single aircraft and library bundle plus old profile format import',()=>{
    const native={content:'aircraft',name:'N-TEST',cruiseSpeed_mps:48,fuelConsumption_lph:18,planning:{version:1,data:{empty:600,confirmed:true}}};
    let entries=P.importAircraftEntries(JSON.stringify(native),false);
    assert.equal(entries.length,1);assert.equal(entries[0].aircraft.cruiseSpeed_mps,48);
    const bundle={format:'enroute-aircraft-library',version:1,aircraft:[{libraryName:'Alias',aircraft:native}]};
    entries=P.importAircraftEntries(JSON.stringify(bundle),false);
    assert.equal(entries[0].libraryName,'Alias');
    bundle.version=2;assert.equal(P.importAircraftEntries(JSON.stringify(bundle),false),null);
    assert.equal(P.importAircraftEntries(P.encodeProfileDocument([p()]),false)[0].legacy.confirmed,false);
    assert.equal(P.importAircraftEntries(JSON.stringify({content:'flightlog'}),false),null);
});

test('single anonymized public test aircraft fixture imports as an unconfirmed draft',()=>{
    const fixture=fs.readFileSync(path.join(__dirname,'fixtures/D-TEST.enroute-aircraft.json'),'utf8');
    const profiles=P.parseProfileDocument(fixture,false);
    assert.ok(profiles);
    assert.equal(profiles.length,1);
    assert.equal(profiles[0].name,'D-TEST');
    assert.equal(profiles[0].confirmed,false);
    assert.ok(P.importAircraftEntries(fixture,false));
    assert.ok(P.calculate(profiles[0],i(),leg).issues.some(s=>s.includes('ausschließlich Testprofil')));
    assert.ok(P.calculate(Object.assign({},profiles[0],{name:'Renamed test'}),i(),leg).issues.some(s=>s.includes('ausschließlich Testprofil')));
    const registrations=fixture.match(/\bD-[A-Z]{4}\b/g)||[];
    assert.ok(registrations.every(s=>s==='D-TEST'));
});

test('aircraft overview exposes every original field group through dedicated pages',()=>{
    const page=fs.readFileSync(path.join(__dirname,'../src/qml/pages/AircraftPage.qml'),'utf8');
    for(let i=1;i<=8;i++) assert.ok(page.includes('aircraftPage.openSection('+i+')'),'missing section '+i);
    for(const name of ['overview','generalForm','performanceForm','fuelForm','massForm','runwayForm','documentationForm','armsForm','envelopeForm'])
        assert.match(page,new RegExp('id: '+name+'\\b'));
    for(const field of ['empty','moment','maxTakeoff','maxLanding','frontArm','rearArm','bagArm','frontMax','rearMax','frontMin','bagMax','density','tank1Capacity','tank1Arm','tank2Capacity','tank2Arm','climb','descent','taxi','minMass','knee','frontLow','frontHigh','aftLow','aftHigh'])
        assert.equal(page.split('["'+field+'",qsTr(').length,2,'missing or duplicated '+field);
    for(const action of ['openAircraftProfilePicker','exportAircraftProfiles','aircraftLibraryDocument','saveAircraftCopy','openSaveDialog','pressureWarning.open','initialProfileDocument'])
        assert.ok(page.includes(action),action);
    assert.ok(page.includes('planningGroups[0].fields.slice(0,4)'));
    assert.ok(page.includes('planningGroups[0].fields.slice(4)'));
    assert.ok(page.includes('planningGroups[1].fields'));
    assert.ok(page.includes('planningGroups[2].fields'));
    assert.ok(page.includes('Global.stackView.push("AircraftPage.qml", {section:index})'));
    assert.ok(page.includes('if (section === 0 && !legacySettings.migratedToAircraftLibrary)'));
});

test('piste entry reuses the active new planner and focuses its runway card',()=>{
    const read=n=>fs.readFileSync(path.join(__dirname,'../src/qml/pages',n),'utf8');
    const aircraft=read('AircraftPage.qml'), entry=read('FlightPlanningPage.qml');
    const planner=read('nbgtrial/NbgTrialPage.qml'), workspace=read('nbgtrial/PlanningWorkspace.qml');
    const performance=read('nbgtrial/PerformancePanel.qml');
    assert.ok(aircraft.includes('existing.showRunwayTab()'));
    assert.ok(aircraft.includes('Global.stackView.pop(existing)'));
    assert.ok(aircraft.includes('Global.stackView.push("FlightPlanningPage.qml", {initialTab:2})'));
    assert.match(entry,/Trial\.NbgTrialPage\s*\{/);
    assert.ok(entry.includes('objectName: "nbgFlightPlanning"'));
    assert.match(planner,/if\(initialTab===2\)showRunwayTab\(\)/);
    assert.match(planner,/function showRunwayTab\(\)\{workspace\.showRunway\(\)\}/);
    assert.match(workspace,/function showRunway\(\)\{selectSection\(2\);performanceBody\.focusRunway\(\)\}/);
    assert.match(performance,/function focusRunway\(\)/);
    assert.match(performance,/contentItem\.contentY=0/);
    assert.ok(performance.indexOf("id:runwayCard")<performance.indexOf("id:fuel"));
});

test('remember only explicit defaults, never current weather or approval',()=>{
    const plan=Object.assign(P.emptyPlanningInputs(),{front:87,rear:20,bag:4,fuel1:42,fuel2:0,
        alternateMin:16,reserveMin:31,extraPct:9,burnOrder:1,windFrom:235,windSpeed:19,climbMin:9,descMin:7,confirmed:true});
    const saved=P.rememberPlan(P.blankRemembered(),'synthetic-aircraft-A',plan,3500,[10,20,30]);
    const encoded=JSON.stringify(saved);
    assert.ok(!encoded.includes('windFrom'));assert.ok(!encoded.includes('confirmed'));
    const restored=P.restorePlan(P.parseRemembered(encoded),'synthetic-aircraft-A');
    assert.equal(restored.plan.front,87);assert.equal(restored.plan.bag,4);assert.equal(restored.plan.fuel1,42);
    assert.equal(restored.plan.reserveMin,31);assert.equal(restored.plan.extraPct,9);
    assert.equal(restored.plan.burnOrder,1);assert.equal(restored.cruiseHeight,3500);
    assert.deepEqual(Array.from(restored.safety),[10,20,30]);assert.equal(restored.confirmed,false);
    for(const k of ['windFrom','windSpeed','climbMin','descMin'])assert.equal(restored.plan[k],'');
});

test('aircraft change retains pilot and reserves but not other aircraft loads',()=>{
    const a=Object.assign(P.emptyPlanningInputs(),{front:83,rear:15,bag:7,fuel1:35,fuel2:12,burnOrder:2,reserveMin:33});
    let store=P.rememberPlan(P.blankRemembered(),'synthetic A',a,2500,[10,15,20]);
    const b=P.restorePlan(store,'synthetic B');
    assert.equal(b.plan.front,83);assert.equal(b.plan.reserveMin,33);assert.equal(b.plan.fuel1,'');
    assert.equal(b.plan.bag,'');assert.equal(b.plan.rear,'');assert.equal(b.plan.burnOrder,0);
    assert.deepEqual(Array.from(b.safety),['','','']);
    b.plan.fuel1=65;b.plan.front=90;b.plan.burnOrder=1;
    store=P.rememberPlan(store,'synthetic B',b.plan,4000,[5,6,7]);
    const again=P.restorePlan(store,'synthetic A');
    assert.equal(again.plan.front,90);assert.equal(again.plan.fuel1,35);assert.equal(again.plan.burnOrder,2);
    assert.equal(again.cruiseHeight,4000);
});

test('reset current load or route independently, and all stored planning defaults',()=>{
    const plan=Object.assign(P.emptyPlanningInputs(),{front:80,bag:10,fuel1:42,reserveMin:30,windFrom:120,windSpeed:8});
    const route=P.resetPlanningSection(plan,'route');
    assert.equal(route.windFrom,'');assert.equal(route.front,80);assert.equal(route.reserveMin,30);
    const load=P.resetPlanningSection(plan,'load');
    assert.equal(load.windFrom,120);assert.equal(load.front,'');assert.equal(load.reserveMin,'');assert.equal(load.bag,'');
    const reset=P.restorePlan(P.blankRemembered(),'synthetic A');
    for(const key of P.planLoadKeys.filter(k=>k!=='burnOrder'))assert.equal(reset.plan[key],'');
    assert.equal(reset.plan.burnOrder,0);assert.equal(reset.cruiseHeight,'');assert.equal(reset.confirmed,false);
    assert.equal(plan.fuel1,42);
});

test('old settings migrate safely, invalid or unexpected saved fields are ignored',()=>{
    const old=JSON.stringify({front:'82,5',fuel1:44,bag:5,windFrom:180,windSpeed:25,reserveMin:35,confirmed:true,burnOrder:1});
    const migrated=P.migrateRemembered(old,'synthetic A','synthetic B');
    assert.equal(P.restorePlan(migrated,'synthetic A').plan.fuel1,44);
    const b=P.restorePlan(migrated,'synthetic B');
    assert.equal(b.plan.front,82.5);assert.equal(b.plan.reserveMin,35);assert.equal(b.plan.fuel1,'');assert.equal(b.plan.windSpeed,'');
    assert.equal(P.parseRemembered('{'),null);
    const corrupt=P.parseRemembered(JSON.stringify({version:1,general:{front:-9,reserveMin:true,extraPct:'junk',windSpeed:99},aircraft:[{key:'synthetic A',load:{fuel1:'Infinity',burnOrder:99},safety:[null,true,-1]}]}));
    const r=P.restorePlan(corrupt,'synthetic A');
    assert.equal(r.plan.front,'');assert.equal(r.plan.reserveMin,'');assert.equal(r.plan.fuel1,'');assert.equal(r.plan.burnOrder,0);
    assert.deepEqual(Array.from(r.safety),['','','']);assert.equal(r.plan.windSpeed,'');
});

test('new four-section planner preserves the required workflows without a legacy UI',()=>{
    const read=n=>fs.readFileSync(path.join(__dirname,'../src/qml/pages',n),'utf8');
    const entry=read('FlightPlanningPage.qml'), page=read('nbgtrial/NbgTrialPage.qml');
    const workspace=read('nbgtrial/PlanningWorkspace.qml'), route=read('nbgtrial/RoutePanel.qml');
    const brief=read('nbgtrial/BriefingPanel.qml'), performance=read('nbgtrial/PerformancePanel.qml');
    const navlog=read('nbgtrial/NavigationLog.qml'), profile=read('nbgtrial/DemoProfile.qml');
    assert.match(entry,/Trial\.NbgTrialPage\s*\{/);
    assert.doesNotMatch(entry,/openSection|ScrollView|FlightPlanning\.js/);
    for(const name of ['RoutePanel','BriefingPanel','PerformancePanel','NavigationLog','mapComponent','profileComponent'])
        assert.ok(workspace.includes(name),name);
    assert.ok(workspace.includes('model:["Route","Briefing","Leistung","Navlog"]'));
    const inputs=read('nbgtrial/TrialInputDialog.qml');
    for(const action of ['aircraft.select','departure.open','altitude.common','native.windEdit']){
        assert.ok(inputs.includes(action),action);
        assert.ok(!route.includes(action),"duplicate input: "+action);
    }
    assert.ok(page.includes("route.search"));assert.ok(workspace.includes("Streckenprofil"));
    assert.doesNotMatch(workspace,/Demo|Reset|sheetFraction|detailsOpen/);
    assert.doesNotMatch(route,/route.search|profile.show|type:"input.open"/);
    for(const name of ['FlightMap','terrainElevationAMSL','airspacesAtPosition','forecastForPlan','savePdf','saveDraft','restoreDraft'])
        assert.ok(page.includes(name),name);
    assert.ok(profile.includes('altitude.leg'));
    for(const name of ['briefing.weatherFetch','briefing.notam','briefing.field','briefing.select'])
        assert.ok(brief.includes(name),name);
    for(const name of ['Kraftstoff','Masse & Schwerpunkt','Startleistung','runway.open'])
        assert.ok(performance.includes(name),name);
    assert.ok(navlog.includes('pdf.save'));assert.doesNotMatch(performance,/pdf.save|draft.save|type:"input.open"/);
    assert.ok(page.includes('property string rememberedJson'));
    assert.ok(page.includes('phaseConditionsReviewed=false'));
    // No implicit confirmation or destructive migration of old persisted data.
    assert.doesNotMatch(page,/phaseConditionsReviewed\s*=\s*true|previousSettings\.planJson\s*=/);
});

test('optional empty inputs are zero but required blanks stay unknown',()=>{
    const a=Object.assign(i(),{rear:"",bag:"",fuel2:"",alternateMin:"",extraPct:"",reserveMin:""});
    const r=P.calculate(p(),a,leg);
    assert.ok(r.mass.landing);assert.equal(r.fuel.alternate,0);assert.equal(r.fuel.contingency,0);
    assert.ok(Number.isNaN(r.fuel.required));
    assert.equal(P.calculate(p(),Object.assign(a,{fuel1:""}),leg).mass,null);
    assert.equal(P.calculate(p(),Object.assign(i(),{bag:"unknown"}),leg).mass,null);
});
test('explicit runway values only and independently labelled directions',()=>{
    const r=P.declaredRunways(['RWY 09 600 m grass; 27 600 m grass','RWY 09 TORA: 500 m TODA: 550 m; 27 LDA 480 m']);
    assert.equal(r.length,2);assert.equal(r[0].tora,500);assert.equal(r[0].toda,550);assert.equal(r[1].lda,480);
    assert.equal(P.declaredRunways(['RWY 09 800 m']).length,0);
});
test('custom envelope is validated and used by CG trajectory',()=>{
    const r=P.calculate(Object.assign(p(),{cgEnvelopeJson:JSON.stringify([{mass:500,front:.2,aft:.8},{mass:600,front:.25,aft:.7},{mass:700,front:.3,aft:.6},{mass:800,front:.35,aft:.5}])}),i(),leg);
    assert.equal(r.cg.envelope.length,4);assert.ok(r.cg.trajectory.length>=2);
    assert.equal(P.parseEnvelope('[{"mass":500,"front":0.2,"aft":0.5},{"mass":400,"front":0.2,"aft":0.5}]'),null);
});
test('METAR parsing does not fabricate variable wind',()=>{
    const m=P.metarFields('METAR TEST 010900Z 25012G20KT 9999 M02/M05 Q1017');
    assert.equal(m.temp,-2);assert.equal(m.windFrom,250);assert.equal(m.gust,20);
    assert.equal(P.metarFields('METAR TEST 010900Z VRB05KT 9999 10/04 Q1017').wind,undefined);
});
test('exact runway profile match only',()=>{
    const row={stage:'takeoff',mass:700,height:0,temp:15,head:0,surface:1,slope:0,roll:300,total:500,source:'Synthetic AFM'};
    const raw=JSON.stringify([row]);assert.equal(P.selectRunwayPoint(raw,'takeoff',row).roll,300);
    assert.equal(P.selectRunwayPoint(raw,'takeoff',Object.assign({},row,{mass:701})),null);
});
test('new profile keys preserve remembered load identity',()=>{
    const a=p();const key=P.aircraftPreferenceKey(a);
    a.cLow=3000;a.perfSource='Local performance';assert.equal(P.aircraftPreferenceKey(a),key);
});
test('two segment heights and phase distances conserve route and fuel',()=>{
    const v=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/VerticalRoute.js'),'utf8').replace(/^\.pragma library\s*/,''),v);
    const calc=(start,h,end)=>({startPressure:start,initialDescent:{minutes:0,fuel:0},model:{ready:true,atmospheres:[{pressure:start},{pressure:h},{pressure:end}],climb:{minutes:2,fuel:1},descent:{minutes:2,fuel:1},cruise:{tas:100,flow:20}}});
    const route=[{name:'A-B',distance:30,track:90},{name:'B-C',distance:40,track:90}];
    const r=v.calculateSections(route,[calc(0,2000,2000),calc(2000,4000,0)],[{n:0,e:0},{n:0,e:0}],80,90);
    assert.equal(r.ready,true);approx(r.distance,70);assert.ok(r.fuel>4);
    assert.equal(v.calculateSections(route,[calc(0,2000,2000),calc(2000,4000,0)],[],80,90).ready,false);
});

test('CG chart geometry has valid axes, envelope, mass points and fuel trajectory',()=>{
    const r=P.calculate(p(),i(),leg);
    const chart=P.cgChartGeometry(r,['ramp','takeoff','landing','final','emptyFuel']);
    assert.ok(chart.xmax>chart.xmin&&chart.ymax>chart.ymin);
    assert.ok(chart.polygon.length>=4);assert.equal(chart.points.length,5);
    assert.ok(chart.trajectory.length>24);
    for(const point of chart.points){assert.ok(point.cg>=chart.xmin&&point.cg<=chart.xmax);assert.ok(point.mass>=chart.ymin&&point.mass<=chart.ymax);}
    assert.equal(P.cgChartGeometry({cg:null,mass:r.mass},[]),null);
});
test('runway airport identity separates start, arrival and alternate and clears stale corrections',()=>{
    const R=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,''),R);
    const A={key:'synthetic-A',name:'Test A',elevation:200}, B={key:'synthetic-B',name:'Test B',elevation:300}, C={key:'synthetic-C',name:'Test C',elevation:100};
    const stages=[A,B,C].map(a=>R.syncAirfield(R.blank(),a));
    assert.deepEqual(stages.map(r=>r.airport),['Test A','Test B','Test C']);
    const old=Object.assign(stages[0],{safety:20,qnh:1012,tora:600,roll:250,confirmed:true});
    const same=R.syncAirfield(old,A);assert.equal(same,old);
    const changed=R.syncAirfield(old,B);assert.equal(changed.airport,'Test B');assert.equal(changed.tora,'');assert.equal(changed.qnh,'');assert.equal(changed.roll,'');assert.equal(changed.confirmed,false);assert.equal(changed.safety,20);
    assert.equal(R.syncAirfield(changed,null).airport,'');
});
test('runway change invalidates all geometry-dependent corrections; station expiry clears weather',()=>{
    const R=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,''),R);
    let r=R.syncAirfield(R.blank(),{key:'test',name:'Test',elevation:200});
    r=R.selectAirfieldRunway(r,{id:'09',tora:700,toda:800});assert.equal(r.tora,700);assert.equal(r.runway,'');
    r.roll=250;r.confirmed=true;r=R.selectAirfieldRunway(r,{id:'27',lda:600});
    assert.equal(r.tora,'');assert.equal(r.lda,600);assert.equal(r.roll,'');assert.equal(r.confirmed,false);
    r=R.syncWeather(r,{station:'TEST',time:'2026-01-01T10:00:00Z',raw:'TEST',qnh:1010,exact:false,temp:15,wind:10});
    assert.equal(r.qnh,1010);assert.equal(r.wind,'');assert.equal(r.temp,'');
    r=R.syncWeather(r,null);assert.equal(r.qnh,'');assert.equal(r.height,'');
});
test('physical runway pairs are selectable without fabricating declared distances',()=>{
    const rows=P.runwayChoices(['RWY 09/27 600 m grass']);
    assert.equal(rows.length,2);assert.equal(rows[0].id,'09');assert.equal(rows[1].id,'27');
    assert.equal(P.declaredRunways(['RWY 09/27 TORA 600 m']).length,0);
    assert.equal(P.declaredRunways(['RWY 09 TORA 500 m; 09 TORA 600 m']).length,0);
});
test('runway endpoint selection uses the requested stage, not delayed reactive tab data',()=>{
    const B=require('../src/qml/pages/nbgtrial/NbgTrialBridge.js');
    assert.equal(B.runwayWaypointIndex('takeoff',4),0);
    assert.equal(B.runwayWaypointIndex('landing',4),3);
    assert.equal(B.runwayWaypointIndex('alternate',4),-1);
    assert.equal(B.runwayWaypointIndex('unknown',4),-1);
    assert.equal(B.runwayWaypointIndex('takeoff',1),-1);
    assert.equal(B.runwayWaypointIndex('landing',0),-1);
    const page=fs.readFileSync(path.join(__dirname,'../src/qml/pages/nbgtrial/NbgTrialPage.qml'),'utf8');
    const dialog=fs.readFileSync(path.join(__dirname,'../src/qml/pages/nbgtrial/TrialRunwayDialog.qml'),'utf8');
    assert.ok(page.includes('function airfieldForStage(stage)'));
    assert.ok(page.includes('Bridge.runwayWaypointIndex(stage,pts.length)'));
    assert.ok(page.includes('openRunwayReference(action.stage)'));
    assert.ok(page.includes('runwayDialog.init(stage,runwayOptionsForStage(stage)'));
    assert.ok(page.includes('onNativeWaypointKeyChanged'));
    assert.ok(page.includes('WeatherDataProvider.requestPlanningWeather(wp)'));
    assert.doesNotMatch(page,/runwayOptions:page\.runwayOptions/);
    assert.ok(dialog.includes('stage=s;runwayOptions='));
    assert.doesNotMatch(dialog,/text:"Platzwetter aktualisieren"/); // Weather refresh lives in Briefing.
    assert.ok(dialog.includes('root.draft.planKey!==root.input.context.planKey'));
    assert.ok(dialog.includes('enabled:(root.synthetic||root.hasEndpoint)&&root.draft.planKey===root.input.context.planKey'));
});

test('opt-in published maximum-mass grid uses unchanged conservative reference only within bounds',()=>{
    const rows=[];
    for(const height of [0,1000])for(const temp of [10,20])for(const head of [0,8]){
        const roll=200+height/10+temp*2-head*3;
        rows.push({stage:'takeoff',mass:900,height,temp,head,surface:1,slope:0,roll,total:roll+100,reference:true,source:'Synthetic AFM'});
    }
    const raw=JSON.stringify(rows), c={mass:850,referenceMass:900,minMass:500,height:400,temp:12,head:3,surface:1,slope:0};
    const m=P.selectRunwayPoint(raw,'takeoff',c);
    assert.equal(m.roll,340);assert.ok(m.source.includes('900 kg'));
    for(const changes of [{mass:901},{mass:499},{height:1001},{temp:9},{head:-1},{head:9},{slope:1},{surface:2},{referenceMass:901}]){
        assert.equal(P.selectRunwayPoint(raw,'takeoff',Object.assign({},c,changes)),null);
    }
    assert.equal(P.selectRunwayPoint(raw,'landing',c),null);
    assert.equal(P.selectRunwayPoint(JSON.stringify(rows.slice(1)),'takeoff',c),null);
    assert.equal(P.selectRunwayPoint(JSON.stringify(rows.map(r=>({...r,reference:false}))),'takeoff',c),null);
});
test('historical reference notes round trip but cannot authorize a profile',()=>{
    const q={...P.blankProfile(),name:'LOCAL AIRCRAFT',referenceNotes:'Historical assumptions only',confirmed:true};
    const result=P.parseProfileDocument(P.encodeProfileDocument([q]),false)[0];
    assert.equal(result.referenceNotes,q.referenceNotes);assert.equal(result.confirmed,false);
});


test('Enroute upstream RWY formats expose geometry separately from declared distance',()=>{
    for(const text of ['RWY 09/27 • 640×18m • ASPH • 093°','RWY 09/27, 640x18m, ASPH, 093°']){
        const rows=P.runwayChoices([text],95);
        assert.equal(rows.length,2);
        assert.equal(rows[0].length,640);assert.equal(rows[1].width,18);
        assert.equal(rows[0].surface,'ASPH');assert.equal(rows[0].heading,95);assert.equal(rows[1].heading,275);
        for(const row of rows)for(const key of ['tora','toda','lda','asda'])assert.equal(row[key],undefined);
    }
    const rows=P.runwayChoices(['RWY 09/27 TORA 640 m<br>09 TORA 550 m TODA 600 m LDA 500 m<br>27 LDA 520 m']);
    assert.equal(rows[0].tora,550);assert.equal(rows[0].toda,600);assert.equal(rows[1].lda,520);
    assert.equal(rows[1].tora,undefined);
});
test('ambiguous and multi-runway headings never inherit preferred runway orientation',()=>{
    const rows=P.runwayChoices(['RWY 09/27 • 600×20m • GRASS • 090°<br>18/36 • 500×20m • ASPH • 180°'],90);
    for(const row of rows)assert.equal(row.heading,undefined);
    const parallel=P.runwayChoices(['RWY 09L/27R • 600×20m • GRASS • 090°<br>09R/27L • 500×20m • ASPH • 090°'],90);
    assert.equal(parallel.length,4);for(const row of parallel)assert.equal(row.heading,undefined);
    assert.equal(P.runwayChoices(['RWY 09/27 • 090°'])[0].heading,undefined);
    const explicit=P.runwayChoices(['RWY 09/27 • 092° true<br>18/36 • 182° wahr']);
    assert.equal(explicit[0].heading,92);assert.equal(explicit[1].heading,272);assert.equal(explicit[3].heading,2);
    assert.equal(P.runwayChoices(['RWY 09/27'],0)[0].heading,undefined);
});
test('runway map changes invalidate old corrections but unchanged map preserves manual entries',()=>{
    const R=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,''),R);
    let r=R.syncAirfield(R.blank(),{key:'synthetic',name:'Synthetic',elevation:200});
    const rows=P.runwayChoices(['RWY 09/27 • 600×20m • GRASS • 090°'],92);
    r=R.selectAirfieldRunway(r,rows[0]);assert.equal(r.runway,92);assert.equal(r.surface,0);assert.equal(r.tora,'');
    r.tora=550;r.roll=220;r.confirmed=true;
    r=R.selectAirfieldRunway(r,rows[0]);assert.equal(r.tora,550);assert.equal(r.confirmed,true);
    const changed=P.runwayChoices(['RWY 09/27 • 600×20m • GRASS • temporarily closed • 090°'],92);
    r=R.selectAirfieldRunway(r,changed[0]);assert.equal(r.tora,'');assert.equal(r.confirmed,false);assert.equal(r.runwayRestricted,true);
    r.confirmed=true;
    assert.ok(R.calculate('manual','takeoff',r,700,800,'Synthetic').issues.some(x=>x.includes('gesperrt')));
    assert.equal(changed[1].restricted,true);
    const w=R.windComponents(92,92,10,15);approx(w.head,10);approx(w.cross,0);
    const tail=R.windComponents(272,92,10,15);approx(tail.head,-15);
});


test('missing phase rates preserve cruise, taxi, alternate and reserve but not arrival mass',()=>{
    const profile={...p(),climb:'',descent:''}, input={...i(),climbMin:5,descMin:5};
    const forecast={ok:true,minutes:60,rows:[{distanceNM:100,heading:90,gs:100,minutes:60,altitude:3000}]};
    let r=P.calculate(profile,input,leg,null,forecast);
    approx(r.totalMinutes,70);approx(r.fuel.cruise,20);approx(r.fuel.taxi,2);approx(r.fuel.reserve,10);
    assert.ok(Number.isNaN(r.fuel.climb));assert.ok(Number.isNaN(r.fuel.required));assert.equal(r.mass.landing,null);
    assert.ok(r.issues.some(x=>x.includes('Steigflugverbrauch')));
    assert.ok(r.issues.some(x=>x.includes('Sinkflugverbrauch')));
    input.climbFlow=30;input.descFlow=12;
    assert.equal(P.calculate(profile,input,leg,null,forecast).mass.landing,null);
    input.phaseConfirmed=true;r=P.calculate(profile,input,leg,null,forecast);
    approx(r.fuel.trip,23.5);approx(r.fuel.climb,2.5);approx(r.fuel.descent,1);assert.ok(r.mass.landing);
    assert.ok(r.issues.some(x=>x.includes('Planungsannahmen')));
    assert.equal(profile.climb,'');
    assert.equal(P.restorePlan(P.rememberPlan(P.blankRemembered(),'synthetic',input,3000,[]),'synthetic').plan.phaseConfirmed,false);
});
test('local AIP data is directional, date-limited and separate from map geometry',()=>{
    const R=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/RunwayPerformance.js'),'utf8').replace(/^\.pragma library\s*/,''),R);
    const raw={airfieldKey:'synthetic-A',runwayId:'09',source:'Synthetic AIP edition',from:'2026-01-01',until:'2026-01-31',tora:500,toda:550,lda:480};
    const rows=R.saveAipRecord([],raw);assert.equal(rows.length,1);
    let r=R.selectAirfieldRunway(R.syncAirfield(R.blank(),{key:'synthetic-A',name:'A',elevation:100}),{id:'09',length:600});
    assert.equal(r.tora,'');
    r=R.syncAip(r,rows,'2026-01-10');assert.equal(r.tora,500);assert.equal(r.toda,550);assert.equal(r.lda,480);
    assert.equal(R.syncAip(r,rows,'2026-02-01').tora,'');
    assert.equal(R.syncAip(R.selectAirfieldRunway(r,{id:'27'}),rows,'2026-01-10').tora,'');
    assert.equal(R.syncAip(R.syncAirfield(r,{key:'synthetic-B',name:'B'}),rows,'2026-01-10').tora,'');
    assert.equal(R.saveAipRecord([],{...raw,toda:400}),null);
    assert.equal(R.saveAipRecord([],{...raw,until:'2026-02-30'}),null);
    assert.ok(R.inputIssues({...r,safety:20},'takeoff',true).some(x=>x.includes('Handbuch')));
});

test('profile planning assumptions fill blank fields only and require per-flight confirmation',()=>{
    const profile=p();profile.planSource='Synthetic example only';profile.planClimbMin=7;profile.planDescMin=8;profile.planClimbFlow=26;profile.planDescFlow=14;profile.planReserveMin=35;
    const input=Object.assign(i(),{climbMin:'',descMin:4,climbFlow:'',descFlow:'',phaseConfirmed:true,reserveMin:42});
    const filled=P.planningDefaults(profile,input);
    assert.equal(filled.climbMin,7);assert.equal(filled.descMin,4);assert.equal(filled.climbFlow,26);
    assert.equal(filled.reserveMin,42);assert.equal(filled.phaseConfirmed,false);
    assert.equal(P.calculate(profile,filled,leg).mass.landing,null);
    filled.phaseConfirmed=true;
    assert.ok(P.calculate(profile,filled,leg).mass.landing);
    assert.equal(P.planningDefaults({...profile,planSource:''},input).climbMin,'');
});
test('table availability, hypothetical baseline and documented roll-only correction',()=>{
    const row={stage:'takeoff',mass:800,height:0,temp:10,head:0,surface:1,slope:0,roll:123,total:234,source:'Synthetic test',reference:true};
    const raw=JSON.stringify([row]),c={...row,referenceMass:800,minMass:500,cross:0,gustDifferent:false};
    const good=P.tableReference(raw,'takeoff',c);
    assert.ok(good.match);assert.equal(good.match.roll,123);
    const grass=P.tableReference(raw,'takeoff',{...c,surface:2});
    assert.equal(grass.match,null);assert.ok(grass.baseline);approx(P.grassRollReference(grass.baseline,25),153.75);
    assert.equal(P.tableReference(raw,'landing',c).available,false);
    assert.equal(P.tableReference(raw,'takeoff',{...c,cross:2}).match,null);
    assert.equal(P.tableReference(raw,'takeoff',{...c,head:-1}).match,null);
    assert.ok(Number.isNaN(P.grassRollReference(grass.baseline,'')));
});

test('handbook source rows remain visible with no flight inputs, never a calculated match',()=>{
    const row={stage:'takeoff',mass:800,height:0,temp:10,head:0,surface:1,slope:0,roll:123,total:234,source:'Synthetic test',reference:true};
    const raw=JSON.stringify([row,{...row,stage:'landing'}]);
    const missing=P.tableReference(raw,'takeoff',{mass:NaN,height:NaN,temp:NaN,head:NaN,slope:NaN,surface:0});
    assert.equal(missing.available,true);assert.equal(missing.rows.length,1);
    assert.equal(missing.rows[0].roll,123);assert.equal(missing.match,null);assert.equal(missing.baseline,null);
    assert.equal(P.runwayReferenceRows(raw,'alternate').length,1);
    assert.equal(P.runwayReferenceRows('invalid','takeoff').length,0);
});
