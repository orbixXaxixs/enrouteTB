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
    input=i();input.reserveMin=0;assert.equal(P.calculate(p(),input,leg).fuel,null);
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

test('piste entry reuses the active flight-planning instance or opens its runway tab',()=>{
    const aircraft=fs.readFileSync(path.join(__dirname,'../src/qml/pages/AircraftPage.qml'),'utf8');
    const planning=fs.readFileSync(path.join(__dirname,'../src/qml/pages/FlightPlanningPage.qml'),'utf8');
    assert.ok(aircraft.includes('existing.showRunwayTab()'));
    assert.ok(aircraft.includes('Global.stackView.pop(existing)'));
    assert.ok(aircraft.includes('Global.stackView.push("FlightPlanningPage.qml", {initialTab:2})'));
    assert.ok(planning.includes('objectName: "nbgFlightPlanning"'));
    assert.ok(planning.includes('function showRunwayTab() { tabs.currentIndex = 2 }'));
    assert.ok(planning.includes('tabs.currentIndex = Math.max(0, Math.min(3, initialTab))'));
});
