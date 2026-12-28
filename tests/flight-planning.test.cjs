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
test('unverified test profile does not invent an envelope',()=>{
    const profile=P.presets()[0];
    assert.equal(profile.maxTakeoff,770);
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

 test('only anonymized public test aircraft is preloaded',()=>{const p=P.presets();assert.equal(p.length,1);assert.equal(p[0].name,"D-TEST");assert.equal(p[0].confirmed,false);});
