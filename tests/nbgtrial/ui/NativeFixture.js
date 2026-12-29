// Fully fabricated values for rendering and arithmetic regression only.
function profile(){
    const rows=[]
    for(const height of [0,500])for(const temp of [0,20])for(const head of [0,10])
        rows.push({stage:"takeoff",mass:800,height:height,temp:temp,head:head,surface:1,slope:0,
            roll:250+height/10+temp*2-head*3,total:350+height/10+temp*2-head*3,reference:true,source:"SYNTHETISCH"})
    return {name:"SYNTHETISCHES TESTPROFIL",source:"Synthetische Stammdaten",empty:400,moment:160,
        maxTakeoff:800,maxLanding:790,minMass:400,knee:400,frontLow:.25,frontHigh:.25,aftLow:.60,aftHigh:.60,
        frontArm:.4,frontMax:200,frontMin:0,rearMax:0,bagArm:.6,bagMax:30,density:.72,tank1Capacity:60,tank1Arm:.5,tank2Capacity:0,
        tas:100,cruise:20,taxi:2,planSource:"Synthetische Planungsannahmen",planClimbMin:6,planDescMin:4,planClimbFlow:24,planDescFlow:12,
        planReserveMin:30,planTakeoffSafety:25,grassRollMinPct:15,runwayTableJson:JSON.stringify(rows)}
}
function legs(){return [{name:"Test A → Test B",distance:30,track:90},{name:"Test B → Test C",distance:20,track:90}]}
