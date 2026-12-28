// SPDX-License-Identifier: GPL-3.0-or-later
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path')
const assert=require('node:assert/strict'),test=require('node:test')
function load(name){const c=vm.createContext({});vm.runInContext(fs.readFileSync(path.join(__dirname,'../src/qml/pages/'+name+'.js'),'utf8').replace(/^\.pragma library\s*/,''),c);return c}
const A=load('AltitudePerformance'),P=load('FlightPlanning')
const near=(x,y,tol=1e-6)=>assert.ok(Math.abs(x-y)<tol,x+' != '+y)
const name='D-TEST';
const r=()=>Object.assign(A.blank(name),{basis:"pressure",departure:0,depTemp:15,cruiseHeight:3250,cruiseTemp:A.atmosphere(3250,0).isa,destination:0,destTemp:15,maxHeight:5000,confirmed:true})
test('ISA density altitude and warmer air',()=>{for(const h of [-1000,0,5000,10000])near(A.atmosphere(h,A.atmosphere(h,0).isa).density,h,1e-6);assert.ok(A.atmosphere(5000,25).density>5000);assert.equal(A.atmosphere(0,-274),null)})
test('D-TEST point values and interpolation',()=>{const v=A.calculate(r(),name);assert.equal(v.ready,true);near(v.cruise.tas,100);near(v.cruise.flow,15);assert.ok(v.climb.minutes>3250/689);near(v.descent.minutes,3250/591)})
test('generic climb integral and zero phases with synthetic local inputs',()=>{
    const local="LOCAL AIRCRAFT";
    const p=Object.assign(A.blank(local),{source:"Synthetic",basis:"pressure",departure:0,depTemp:15,cruiseHeight:4500,cruiseTemp:5,destination:0,destTemp:15,maxHeight:5000,cLow:0,cHigh:5000,cTasLow:100,cTasHigh:120,cFuelLow:20,cFuelHigh:30,sLow:0,sHigh:5000,sRateLow:500,sRateHigh:500,sFuelLow:30,sFuelHigh:30,dRate:500,dFuel:20,confirmed:true})
    let v=A.calculate(p,local);assert.equal(v.ready,true);near(v.climb.minutes,9);near(v.climb.fuel,4.5);near(v.cruise.tas,118);
    p.departure=4500;p.destination=4500;v=A.calculate(p,local);assert.equal(v.climb.minutes,0);assert.equal(v.descent.fuel,0)
})
test('no extrapolation, no unconfirmed source or ceiling, no reversed heights',()=>{const p=r();p.confirmed=false;assert.equal(A.calculate(p,name).ready,false);p.confirmed=true;p.maxHeight='';assert.equal(A.calculate(p,name).ready,false);p.maxHeight=5000;p.cruiseHeight=5100;assert.equal(A.calculate(p,name).ready,false);p.cruiseHeight=3250;p.departure=4000;assert.equal(A.calculate(p,name).ready,false)})
test('only exact test profile prefilled; stale modes or data not reused',()=>{for(const n of ["LOCAL AIRCRAFT","D-TEST (2)","D-TEST · Other",""]){const p=A.blank(n);assert.equal(p.cTasLow,"");assert.equal(p.source,"");assert.equal(A.calculate(p,n).ready,false)}assert.equal(A.calculate(r(),"LOCAL AIRCRAFT").ready,false);const p=r();p.cruiseMode="obsolete";assert.equal(A.calculate(p,name).ready,false);for(const n of ['',null,'Infinity',true])assert.ok(Number.isNaN(A.num(n)))})
test('effective values feed route/fuel and block when invalid; originals untouched',()=>{const a=r();const result=A.calculate(a,name);const profile=Object.assign(P.blankProfile(),{tas:100,cruise:20,taxi:0,climb:20,descent:20});const plan=Object.assign(P.blankPlan(),{windSpeed:0,climbMin:0,descMin:0,extraPct:0,alternateMin:0,reserveMin:30});const route=[{distance:100,track:90}];let e=A.effective(profile,plan,result,true);let c=P.calculate(e.profile,e.plan,route);near(c.routeMinutes,60);near(c.fuel.trip,15+result.climb.fuel+result.descent.fuel);assert.equal(profile.tas,100);a.confirmed=false;e=A.effective(profile,plan,A.calculate(a,name),true);c=P.calculate(e.profile,e.plan,route);assert.equal(c.fuel,null);e=A.effective(profile,plan,result,false);near(e.profile.tas,100)})

test('single published cruise point is not extrapolated; incomplete climb remains unavailable',()=>{
    const name='LOCAL AIRCRAFT';
    const p=Object.assign(A.blank(name),{source:'Synthetic AFM',basis:'pressure',departure:2500,cruiseHeight:2500,destination:2500,depTemp:10,cruiseTemp:10,destTemp:10,maxHeight:2500,cLow:2500,cTasLow:105,cFuelLow:22,confirmed:true});
    assert.equal(A.calculate(p,name).ready,true);
    assert.equal(A.calculate({...p,cruiseHeight:2499,departure:2499,destination:2499},name).cruise,null);
    assert.equal(A.calculate({...p,departure:0},name).ready,false);
});

test('separate estimated profile curve is never implicitly confirmed or extrapolated',()=>{
    const c={basis:'pressure',maxHeight:4000,cLow:0,cHigh:4000,cTasLow:81,cTasHigh:91,cFuelLow:12,cFuelHigh:14,sLow:0,sHigh:4000,sRateLow:700,sRateHigh:400,sFuelLow:19,sFuelHigh:17,dRate:500,dFuel:9,climbCas:62,descentCas:80};
    const p={planSource:'Synthetic estimate only',planningCurveJson:JSON.stringify(c)};
    const v=A.planningCurve(p);assert.ok(v);assert.equal(v.confirmed,false);
    assert.equal(A.planningCurve({...p,planSource:''}),null);
    assert.equal(A.planningCurve({...p,planningCurveJson:JSON.stringify({...c,sHigh:0})}),null);
    near(A.estimatedTas(80,0,15),80);
    assert.ok(A.estimatedTas(80,3000,15)>80);
    assert.ok(Number.isNaN(A.estimatedTas(80,'',15)));
});
