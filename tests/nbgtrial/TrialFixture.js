// Fabricated demonstration values only. No aircraft type, private data,
// real identifier, airfield or geographically meaningful route.
function demoInput(){
    return {
        profile:{
            name:"SYNTHETISCHES TESTPROFIL",reviewed:false,phaseConditionsReviewed:true,
            cruise:{speed:{basis:"TAS",kt:92},fuelLph:18},
            climb:{speed:{basis:"TAS",kt:74},rateFtMin:480,fuelLph:24},
            descent:{speed:{basis:"TAS",kt:88},rateFtMin:500,fuelLph:10},
            taxiL:1.5,landingAllowanceL:1,reserveFuelLph:16,
            tanks:[{id:"tank1",usableCapacityL:44,armM:0.43},{id:"tank2",usableCapacityL:22,armM:0.52}],
            weight:{mode:"standard",emptyKg:410,emptyCgM:0.35,emptyIncludesUnusable:true,
                densityKgL:0.72,maxTakeoffKg:690,maxLandingKg:680,
                stations:[{id:"front",armM:0.42,maxKg:190},{id:"rear",armM:0.51,maxKg:100},{id:"bag",armM:0.65,maxKg:24}],
                envelope:[{massKg:450,forwardM:0.28,aftM:0.52},{massKg:600,forwardM:0.31,aftM:0.52},{massKg:690,forwardM:0.34,aftM:0.50}]}
        },
        route:{mode:"phased",departureElevationFtMSL:600,arrivalElevationFtMSL:400,
            legs:[{id:"a-b",name:"Demo-Start → WP NORD",distanceNM:18,trackTrueDeg:61,altitudeFtMSL:2500},
                  {id:"b-c",name:"WP NORD → WP OST",distanceNM:22,trackTrueDeg:83,altitudeFtMSL:2500},
                  {id:"c-d",name:"WP OST → Demo-Ziel",distanceNM:16,trackTrueDeg:54,altitudeFtMSL:2500}]},
        wind:{mode:"manual",explicit:true,manual:{fromDeg:240,speedKt:12,source:"Synthetischer Demo-Wind"}},
        plan:{departureUtcSec:2000000000,loadsKg:{front:100,rear:38,bag:8},fuelUsableL:{tank1:36,tank2:12},
            burnOrder:["tank1","tank2"],fuel:{contingencyPct:5,alternateMode:"none",holdingMin:0,finalReserveMin:40}},
        context:{planKey:"demo-route-0-inputs-0",weatherKey:"not-used-manual",nowEpochSec:1999999000},
        runways:{takeoff:{declared:{reviewed:true,planKey:"demo-route-0-inputs-0",source:"Synthetische Beispielstrecke",toraM:650,todaM:700}},
            landing:{declared:{reviewed:true,planKey:"demo-route-0-inputs-0",source:"Synthetische Beispielstrecke",ldaM:640}},alternate:{}}
    }
}
// A–B–B demo: edit distinct fictional data; retain legacy fixture for regression tests.
function abbInput(){
    const t=demoInput()
    t.profile.cruiseProfiles=[
        {id:"eco",label:"Eco",speed:{basis:"TAS",kt:80},fuelLph:13,reviewed:false,source:"Synthetische Eco-Werte"},
        {id:"normal",label:"Normal",speed:{basis:"TAS",kt:92},fuelLph:18,reviewed:false,source:"Synthetische Normal-Werte"},
        {id:"fast",label:"Schnell",speed:{basis:"TAS",kt:105},fuelLph:24,reviewed:false,source:"Synthetische Schnell-Werte"}
    ]
    delete t.profile.cruise
    t.plan.cruiseProfileId="normal"
    t.context.runwayReferenceSchema=2
    t.runways={takeoff:{},landing:{},alternate:{}}
    return t
}
if(typeof module!=="undefined"&&module.exports)module.exports={demoInput,abbInput}
