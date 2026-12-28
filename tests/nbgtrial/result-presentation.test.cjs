const test=require('node:test');
const assert=require('node:assert/strict');
const P=require('./ResultPresentation.js');
test('real result projection keeps total time distinct from cruise estimate and source heading true',()=>{
 const input={routePresent:true,routeDistanceNM:53,detailedPhasesReady:true,calculation:{totalMinutes:46,routeMinutes:40,
  fuel:{required:22,taxi:2,trip:12,contingency:1,alternate:2,reserve:5,margin:8},mass:{ramp:{fuel:30},takeoff:{mass:640,cg:.4},landing:{mass:630,cg:.39}},legs:[{name:'WP A → B',distance:53,track:61,heading:64,gs:80,minutes:40}]}};
 const p=P.overview(input);assert.equal(p.summary.minutes,46);assert.equal(p.summary.durationKind,'detailed-total');
 assert.equal(p.fuel.tripL,14);assert.equal(p.fuel.reserveL,8);assert.equal(p.fuel.availableL,30);assert.equal(p.mass.cgMm,400);
 assert.equal(p.log[0].headingReference,'true');
 assert.equal(P.overview({...input,detailedPhasesReady:false}).summary.minutes,40);
});
test('absent/NaN values are unknown, not zero; known zero is preserved',()=>{
 const p=P.overview({routePresent:false,routeDistanceNM:0,tanksL:[12,null],calculation:{routeMinutes:NaN,fuel:{required:NaN,margin:0}}});
 assert.equal(p.summary.distanceNM,null);assert.equal(p.summary.minutes,null);assert.equal(p.fuel.availableL,null);
 assert.equal(p.fuel.requiredL,null);assert.equal(p.fuel.marginL,0);
});
test('incomplete reserve group never appears as subtotal',()=>{
 assert.equal(P.overview({calculation:{fuel:{contingency:1,alternate:2,reserve:NaN}}}).fuel.reserveL,null)
});
test('runway missing actual start distance explains blocking inputs',()=>{
 const v=P.runwayView('takeoff',{required:null,comparison:null,issues:['Handbuchwerte fehlen.']},['QNH fehlt.','Handbuchwerte fehlen.'],'DEMO');
 assert.equal(v.needTotalM,null);assert.equal(v.comparisonStatus,'incomplete');
 assert.deepEqual(v.reasons,['QNH fehlt.','Handbuchwerte fehlen.']);
});
test('if required distance exists but published comparison missing, keep required total visible',()=>{
 const v=P.runwayView('takeoff',{required:{roll:300,total:500},comparison:null,issues:['TODA fehlt.']},[], 'DEMO');
 assert.equal(v.needTotalM,500);assert.equal(v.availableTotalM,null);assert.equal(v.comparisonStatus,'incomplete');
});
test('takeoff TORA and TODA are separate; an exceeded total is a warning',()=>{
 const v=P.runwayView('takeoff',{required:{roll:300,total:700},comparison:{rollAvailable:650,totalAvailable:680,rollMargin:350,totalMargin:-20}},[],'DEMO');
 assert.equal(v.availableRollM,650);assert.equal(v.availableTotalM,680);assert.equal(v.comparisonStatus,'exceeds');
});
test('positive comparison must not be a clearance; all notes retained',()=>{
 const v=P.runwayView('landing',{required:{roll:300,total:500},comparison:{rollAvailable:600,totalAvailable:600,rollMargin:300,totalMargin:100},notes:['Kein Nachweis.']},[],'DEMO');
 assert.equal(v.comparisonStatus,'computed-not-clearance');assert.deepEqual(v.notes,['Kein Nachweis.']);
});
test('invalid phase and values rejected without silently using chart geometry',()=>{
 assert.equal(P.runwayView('invalid',{},[],''),null);
 const v=P.runwayView('takeoff',{required:{roll:0,total:'500'},comparison:{rollAvailable:700,totalAvailable:NaN}},[],'DEMO');
 assert.equal(v.needRollM,null);assert.equal(v.needTotalM,null);assert.equal(v.availableTotalM,null);
});
