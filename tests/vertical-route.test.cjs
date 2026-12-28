// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
function load(name){const c=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/'+name+'.js'),'utf8').replace(/^\.pragma library\s*/,''),c);return c}
const V=load('VerticalRoute'),A=load('AltitudePerformance'),P=load('FlightPlanning')
const near=(a,b,tol=1e-6)=>assert.ok(Math.abs(a-b)<tol,a+' != '+b)
const route=[{name:'A–B',distance:5,track:90},{name:'B–C',distance:40,track:90},{name:'C–D',distance:15,track:90}]
const profile='Test'
function altitude(){const p=Object.assign(A.blank(profile),{basis:'pressure',departure:0,depTemp:15,cruiseHeight:3000,cruiseTemp:9,destination:0,destTemp:15,maxHeight:5000,cLow:0,cHigh:5000,cTasLow:120,cTasHigh:120,cFuelLow:24,cFuelHigh:24,sLow:0,sHigh:5000,sRateLow:500,sRateHigh:500,sFuelLow:30,sFuelHigh:30,dRate:500,dFuel:12,source:'Test',confirmed:true});return A.calculate(p,profile)}
function input(){return Object.assign(V.blank(),{climbTas:90,descentTas:100,depSpeed:0,cruiseSpeed:0,destSpeed:0,source:'Test',confirmed:true})}
test('calm wind phases cross real leg boundaries, no double count',()=>{let x=V.calculate(route,altitude(),input(),null,0);assert.equal(x.ready,true);near(x.markers[0].distance,9);near(x.markers[1].distance,50);assert.equal(x.markers[0].index,1);near(x.markers[0].fraction,0.1);near(x.minutes,32.5);near(x.fuel,3+1.2+41/120*24);near(x.legs.reduce((s,l)=>s+l.distance,0),60)})
test('headwind shifts TOC earlier and TOD later; tailwind opposite',()=>{let h=input();Object.assign(h,{depFrom:90,depSpeed:20,cruiseFrom:90,cruiseSpeed:20,destFrom:90,destSpeed:20});let x=V.calculate(route,altitude(),h,null,0);near(x.markers[0].distance,7);near(x.markers[1].distance,52);Object.assign(h,{depFrom:270,cruiseFrom:270,destFrom:270});x=V.calculate(route,altitude(),h,null,0);near(x.markers[0].distance,11);near(x.markers[1].distance,48)})
test('wind vector interpolation crosses north, cancellation and crosswind',()=>{let w=V.wind(V.mix(V.vector(350,20),V.vector(10,20),0.5));assert.ok(w.from<1||w.from>359);near(w.speed,20*Math.cos(Math.PI/18));near(V.wind(V.mix(V.vector(0,20),V.vector(180,20),0.5)).speed,0);assert.equal(V.triangle(20,90,V.vector(0,20)),null)})
test('short route, missing data and invalid winds fail closed',()=>{let x=V.calculate([{distance:15,track:90}],altitude(),input(),null,0);assert.equal(x.ready,false);assert.equal(x.markers.length,0);let i=input();i.confirmed=false;assert.equal(V.calculate(route,altitude(),i,null,0).ready,false);i=input();i.depSpeed=100;i.depFrom=0;i.cruiseSpeed=100;i.cruiseFrom=0;assert.equal(V.calculate(route,altitude(),i,null,0).ready,false)})
test('zero phase creates no marker, requires no phase TAS or endpoint winds',()=>{let a=altitude();a.climb={minutes:0,steps:[]};a.descent={minutes:0,steps:[]};let i=input();i.depSpeed='';i.destSpeed='';i.climbTas='';i.descentTas='';let x=V.calculate(route,a,i,null,0);assert.equal(x.ready,true);assert.equal(x.markers.length,0);near(x.minutes,30)})
test('fuel and mass consume exact trip instead of additive model',()=>{let a=altitude(),x=V.calculate(route,a,input(),null,0),p=Object.assign(P.blankProfile(),{tas:120,cruise:24,climb:30,descent:12,taxi:0}),i=Object.assign(P.blankPlan(),{climbMin:6,descMin:6,alternateMin:0,reserveMin:30,extraPct:0});let c=P.calculate(p,i,route,x);near(c.fuel.trip,x.fuel);near(c.routeMinutes,x.minutes);let bad=P.calculate(p,i,route,{ready:false,issues:['bad']});assert.equal(bad.fuel,null);assert.ok(bad.issues.includes('bad'))})
test('per-leg winds change phase and cruise distances; missing values fail',()=>{let i=input();i.mode='perLeg';i.legWinds=[{from:90,speed:30},{from:270,speed:10},{from:0,speed:0}];let x=V.calculate(route,altitude(),i);assert.equal(x.ready,true);assert.ok(x.markers[0].distance<9);near(x.distance,60);i.legWinds[1].speed='';assert.equal(V.calculate(route,altitude(),i).ready,false)})
test('profile continuous in distance and pressure, markers coincide with cruise',()=>{
    let x=V.calculate(route,altitude(),input(),null),p=x.profile
    assert.ok(x.ready&&p.length>3)
    near(p[0].startNM,0);near(p[0].startPressure,0)
    near(p.at(-1).endNM,60);near(p.at(-1).endPressure,0)
    for(let i=1;i<p.length;i++){near(p[i-1].endNM,p[i].startNM);near(p[i-1].endPressure,p[i].startPressure)}
    for(let s of p){if(s.phase==='Steigen')assert.ok(s.endPressure>=s.startPressure);if(s.phase==='Sinken')assert.ok(s.endPressure<=s.startPressure)}
    near(p.find(s=>s.phase==='Reise').startNM,x.markers[0].distance)
    near(p.find(s=>s.phase==='Sinken').startNM,x.markers[1].distance)
    assert.equal(V.calculate([{distance:15,track:90}],altitude(),input(),null).profile.length,0)
})
