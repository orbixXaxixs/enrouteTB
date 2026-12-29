// Feed the approved standalone QML layout with actual results of the new
// test calculator instead of the original static screenshot fixture.
function clone(x){return JSON.parse(JSON.stringify(x))}
function number(x){return typeof x==="number"&&Number.isFinite(x)?x:null}
function sum(a){return a.every(x=>number(x)!==null)?a.reduce((s,x)=>s+x,0):null}
function flightInput(session,template){
    const c=clone(template)
    // Schematic map plane: intentionally no geographic meaning. The real
    // bridge will supply Navigator.flightRoute distances and true tracks.
    const w=73.5,h=40
    c.route.legs=session.waypoints.slice(0,-1).map((a,i)=>{
        const b=session.waypoints[i+1],dx=(b.x-a.x)*w,dy=(a.y-b.y)*h
        const local=session.legAltitudes[String(i)]
        return {id:a.id+"-"+b.id,name:a.name+" → "+b.name,distanceNM:Math.hypot(dx,dy),
            trackTrueDeg:(Math.atan2(dx,dy)*180/Math.PI+360)%360,
            altitudeFtMSL:number(local)!==null?local:session.altitudeFt}
    })
    c.context.planKey="demo-route-"+session.revision+"-inputs-"+(template.inputRevision||0)
    // Date fixed in demo; local display uses explicitly fictional UTC for
    // testing only. Real bridge must use existing local-departure/date code.
    const parts=String(session.departureLocal).split(":")
    if(parts.length===2){
        c.plan.departureUtcSec=Math.floor(template.plan.departureUtcSec/86400)*86400+Number(parts[0])*3600+Number(parts[1])*60
    }
    return c
}
function project(s,r,input){
    const x=clone(s),f=r.fuel,m=r.mass,route=r.route
    x.aircraft=input.profile.name+" · nicht für Flugbetrieb"
    x.selectedCruise=r.cruiseProfile
    x.cruiseProfiles=(input.profile.cruiseProfiles||[]).map(p=>({id:p.id,label:p.label,
        kt:p.speed?number(p.speed.kt):null,fuelLph:number(p.fuelLph)}))
    x.isSynthetic=input.demoOnly!==false
    x.windSummary=input.wind&&input.wind.mode==="manual"? (x.isSynthetic?"DEMO · manuell":"Manueller Wind"):
        input.wind&&input.wind.mode==="forecast"&&input.wind.validated?"Cache · Reiseflug-Stichproben (Schätzung)":input.wind&&input.wind.mode==="stillAir"&&input.wind.explicit?"Windstille ausdrücklich angenommen":"Wind nicht bestätigt"
    x.summary={distanceNM:route.distanceNM,minutes:route.flightMinutes!==null?route.flightMinutes:route.cruiseMinutes,
        requiredL:f.requiredL,durationKind:route.durationKind}
    x.takeoffReviewOnly=!!(input.context&&input.context.takeoffReviewOnly)
    x.phaseModel=input.route.mode
    x.phaseModelLabel=input.route.mode==="allowances"?"Profil-Pauschalen (FL95-Prinzip)":input.route.mode==="curve"?"FL95-Höhenkurve (Schätzung)":input.route.mode==="nativeCurve"?"Profil-Höhenkurve (Schätzung)":input.route.mode==="cruiseOnly"?"Nur Reiseflug":"Flugphasen"
    if(route.lowerReferenceUsed)x.phaseModelLabel+=" · unterer Tabellenrand"
    const routeProblem=route.issues.find(i=>i.code!=="lower-reference")
    const fuelProblem=f.issues.find(i=>i.code!=="trip")
    const missingReason=route.flightFuelL===null&&routeProblem?routeProblem.text:
        fuelProblem?fuelProblem.text:"Vollständiger Kraftstoffbedarf noch offen."
    const fallback=route.temperatureFallback&&route.temperatureFallback.length?"OAT-Rückfallebene: "+route.temperatureFallback.map(v=>v==="manual"?"manuelle Temperatur":"Start-METAR").join(" / ")+" · Schätzung.":""
    x.fuel={note:[f.requiredL===null?missingReason:route.lowerReferenceUsed?"Unterer Tabellenrand verwendet · Schätzung, kein Handbuchnachweis.":"",fallback].filter(Boolean).join(" "),
        availableL:f.availableL,requiredL:f.requiredL,tripL:sum([f.taxiL,f.tripL,f.landingAllowanceL]),
        reserveL:sum([f.contingencyL,f.alternateL,f.holdingL,f.finalReserveL]),marginL:f.marginL,
        cruiseEstimateL:f.cruiseEstimateL,allowanceEstimate:f.allowanceEstimate||null,reserveBasis:f.reserveBasis||"",
        afterLandingL:f.afterLandingL,phaseBreakdown:route.phaseBreakdown||null,
        details:[{label:"Rollen/Start",value:f.taxiL},...(route.phaseBreakdown?
            [{label:"Abflugpauschale",value:route.phaseBreakdown.departureL},{label:"Reiseflug",value:route.phaseBreakdown.cruiseL},{label:"Anflugpauschale",value:route.phaseBreakdown.arrivalL}]:
            (route.phases.length?["Steigen","Reise","Sinken"].map(name=>({label:name==="Reise"?"Reiseflug":name,value:sum(route.phases.filter(p=>p.name===name).map(p=>p.fuelL))})):
                [{label:"Flugphasen",value:f.tripL}])),
            {label:"Landepauschale (zusätzlich)",value:f.landingAllowanceL},
            {label:"Zuschlag",value:f.contingencyL},{label:"Ausweich",value:f.alternateL},{label:"Holding",value:f.holdingL},{label:"Endreserve",value:f.finalReserveL}]}
    x.mass={takeoffKg:m.takeoff?m.takeoff.massKg:null,landingKg:m.arrival?m.arrival.massKg:null,afterLandingKg:m.afterLanding?m.afterLanding.massKg:null,
        cgMm:m.takeoff&&m.takeoff.cgM!==null?m.takeoff.cgM*1000:null,
        landingCgMm:m.arrival&&m.arrival.cgM!==null?m.arrival.cgM*1000:null,afterLandingCgMm:m.afterLanding&&m.afterLanding.cgM!==null?m.afterLanding.cgM*1000:null,
        shape:m.envelope.map(p=>[p.forwardM*1000,p.massKg]).concat(m.envelope.slice().reverse().map(p=>[p.aftM*1000,p.massKg])),
        trajectory:(m.trajectory||[]).filter(p=>p.cgM!==null).map(p=>[p.cgM*1000,p.massKg]),status:m.cgPathStatus,issues:m.issues.map(a=>a.text)}
    for(const k of ["takeoff","landing","alternate"]){
        const a=r.runways[k]
        x.runway[k]={name:k==="takeoff"?(s.waypoints[0]?s.waypoints[0].name:"Start"):k==="landing"?(s.waypoints.length?s.waypoints[s.waypoints.length-1].name:"Ziel"):"Ausweich",
            needRollM:a.needRollM,needTotalM:a.needTotalM,availableRollM:a.availableRollM,availableTotalM:a.availableTotalM,
            reasons:a.issues.map(i=>i.text),comparisonStatus:a.comparisonStatus,estimateOnly:a.estimateOnly===true,source:a.source,runwayId:a.runwayId||"",conditions:a.conditions||"",distanceBasis:a.distanceBasis||"",referenceMassKg:a.referenceMassKg,safetyPct:a.safetyPct,piste:a.piste||null,windExperiment:a.windExperiment||null}
    }
    x.log=r.navlog.map(l=>({name:l.name,nm:l.nm,track:l.track,heading:l.heading,gs:l.gs,min:l.min,etaUtcSec:l.etaUtcSec,
        fuelL:number(l.fuelL),fuelRemainingL:number(l.fuelRemainingL),headingKind:l.headingKind}))
    x.log=x.log.map((l,i)=>Object.assign(l,{altitudeFt:route.legs[i]?route.legs[i].plannedAltitudeFtMSL:null,
        oat:input.route.performanceOatByLeg&&route.legs[i]?input.route.performanceOatByLeg[route.legs[i].id]:null,
        wind:route.legs[i]?route.legs[i].wind:null}))
    x.windDetail=x.log.length?x.log.map((l,i)=>"Abschnitt "+(i+1)+" · "+(number(l.altitudeFt)!==null?l.altitudeFt+" ft":"Höhe fehlt")+" · "+
        (l.wind?Math.round(l.wind.fromDeg)+"° / "+Math.round(l.wind.speedKt)+" kt":"Wind fehlt")+(l.oat&&number(l.oat.c)!==null?" · "+Math.round(l.oat.c)+" °C"+(l.oat.source==="forecast"?"":l.oat.source==="manual"?" (manuell)":" (METAR)"):"")).join("\n"):""
    x.briefing.weather=x.windSummary
    x.phaseTrajectory=route.phases
    x.legDistances=route.legs.map(l=>l.nm)
    // Never use a generic "all clear": preserve the schematic briefing and
    // show calculation warnings beside it without coupling selection to IO.
    x.issues=x.issues.concat(r.issues.filter(a=>!x.takeoffReviewOnly||a.stage!=="landing"&&a.stage!=="alternate").map((a,i)=>({id:"calc-"+i,severity:a.severity,category:a.module,leg:null,text:a.text,detail:"Berechnungsentwurf · prüfen."})))
    x.rawIssues=x.issues.slice()
    if(input.demoOnly===false){
        const groups={}
        for(const issue of x.issues){
            const k=issue.id.startsWith("calc-")&&issue.severity!=="warning"?issue.category:null
            if(!k)continue
            if(!groups[k])groups[k]=[]
            groups[k].push(issue)
        }
        const primary={"profile":"Flugzeugprofil abgleichen","route":"Flugphasen oder Wind prüfen","fuel":"Kraftstoffplanung ergänzen","mass":"Beladung / Schwerpunkt prüfen","runway":"Pistenleistung ergänzen","alternate":"Ausweichroute ergänzen"}
        const seen={}
        // QML's ECMAScript engine does not expose every V8 Array method.
        // Use the common subset, including when opening a real (not demo) plan.
        const grouped=[]
        for(const issue of x.issues){
            const k=issue.id.startsWith("calc-")&&issue.severity!=="warning"?issue.category:null
            if(!k){grouped.push(issue);continue}
            if(seen[k])continue
            seen[k]=true
            grouped.push(Object.assign({},issue,{category:primary[k]||k,text:primary[k]||issue.text,
                detail:Array.from(new Set(groups[k].map(i=>i.text))).join("\n")}))
        }
        x.issues=grouped
    }
    x.message=route.durationKind==="allowance-estimate"?"Flugzeit inkl. Profil-Pauschalen; kein berechneter Vertikalpfad":route.durationKind==="phased-estimate"?(x.isSynthetic?"Neue Modellrechnung · synthetische Daten · kein operatives Ergebnis":"Neue Modellrechnung · ungeprüfter Test · keine Freigabe"):
        route.durationKind==="cruise-estimate"?"Nur Reisezeit-Schätzung · vollständige Flugphasen offen":"Teilberechnungen · Eingaben fehlen"
    return x
}
const allowedNumbers={
    "profile.cruise.speed.kt":[1,400], "profile.cruise.fuelLph":[0,300],
    "profile.climb.speed.kt":[1,300],"profile.climb.rateFtMin":[1,3000],"profile.climb.fuelLph":[0,300],
    "profile.descent.speed.kt":[1,300],"profile.descent.rateFtMin":[1,3000],"profile.descent.fuelLph":[0,300],
    "profile.taxiL":[0,100],"profile.landingAllowanceL":[0,100],"profile.reserveFuelLph":[1,300],
    "plan.loadsKg.front":[0,400],"plan.loadsKg.rear":[0,400],"plan.loadsKg.bag":[0,300],
    "plan.fuelUsableL.tank1":[0,200],"plan.fuelUsableL.tank2":[0,200],
    "plan.performanceOatC":[-80,60],"plan.fuel.finalReserveMin":[1,300],"plan.fuel.contingencyPct":[0,100],"plan.fuel.holdingMin":[0,300],
    "wind.manual.fromDeg":[0,359.999],"wind.manual.speedKt":[0,200],
    "route.departureElevationFtMSL":[-1500,15000],"route.arrivalElevationFtMSL":[-1500,15000],"profile.maxPlanningAltitudeFtMSL":[1,30000]
}
function valueAt(x,path){return path.split(".").reduce((o,k)=>o&&o[k],x)}
function applyInput(template,path,value){
    const multi=/^profile\.cruiseProfiles\.(\d+)\.(speed\.kt|fuelLph|source|reviewed)$/.exec(path)
    if(multi&&(!Array.isArray(template.profile.cruiseProfiles)||!template.profile.cruiseProfiles[Number(multi[1])]))return template
    const multiSource=multi&&multi[2]==="source"
    const multiReview=multi&&multi[2]==="reviewed"&&typeof value==="boolean"
    if(multi&&multi[2]==="reviewed"&&!multiReview)return template
    const isSelect=path==="plan.cruiseProfileId"&&Array.isArray(template.profile.cruiseProfiles)&&template.profile.cruiseProfiles.some(p=>p.id===value)
    const isPhaseReview=path==="profile.phaseConditionsReviewed"&&typeof value==="boolean"
    const isEmptyReview=path==="profile.weight.emptyIncludesUnusable"&&typeof value==="boolean"
    const isWindMode=path==="wind.mode"&&["none","manual","stillAir","forecast"].includes(value)
    const isDeparture=path==="plan.departureUtcSec"&&(value===null||number(value)!==null&&value>0)
    const isReserveChoice=path==="plan.fuel.alternateMode"&&[null,"none","route"].includes(value)
    const isBurnOrder=path==="plan.burnOrder"&&Array.isArray(value)&&value.every(id=>template.profile.tanks.some(t=>t.id===id))&&new Set(value).size===value.length
    const bound=multi&&!multiSource&&!multiReview?(multi[2]==="speed.kt"?[1,400]:[0,300]):allowedNumbers[path],isMode=path==="route.mode"&&["cruiseOnly","phased","allowances","curve","nativeCurve"].includes(value)
    if(isMode&&((value==="allowances"&&!template.profile.phaseAllowance)||(value==="curve"&&!template.profile.planningCurve)||(value==="nativeCurve"&&!template.profile.nativeCurve)))return template
    if(!bound&&!isMode&&!isSelect&&!multiSource&&!multiReview&&!isPhaseReview&&!isEmptyReview&&!isReserveChoice&&!isBurnOrder&&!isWindMode&&!isDeparture)return template
    let v=multiSource?(typeof value==="string"?value.trim().slice(0,500):""):value
    if(bound){
        if(typeof v==="string"){
            v=v.trim()
            if(v==="")v=null
            else if(/^[+-]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v))v=Number(v.replace(",","."))
            else return template
        }
        if(v!==null&&(number(v)===null||v<bound[0]||v>bound[1]))return template
    }
    if(multiReview&&v===true){
        const row=template.profile.cruiseProfiles[Number(multi[1])]
        if(!row.source||!row.source.trim()||!row.speed||number(row.speed.kt)===null||row.speed.kt<=0||number(row.fuelLph)===null||row.fuelLph<=0)return template
    }
    if(v===valueAt(template,path))return template
    const t=clone(template), parts=path.split("."),key=parts.pop()
    let o=t
    for(const k of parts)o=o[k]
    o[key]=v;t.inputRevision=(t.inputRevision||0)+1
    if(isWindMode)t.wind.explicit=value==="manual"||value==="stillAir"
    if(multi&&!multiReview)t.profile.cruiseProfiles[Number(multi[1])].reviewed=false
    // Actual profile edits require checking effective constant performance
    // again; synthetic demo retains explicitly chosen fixture conditions.
    if(template.demoOnly===false&&(/^(profile\.(climb|descent)\.|plan\.(loadsKg|fuelUsableL)\.|wind\.|route\.|plan\.cruiseProfileId$)/.test(path)))
        t.profile.phaseConditionsReviewed=false
    return t
}
function demoRunway(template,session,input,r,stage){
    if(!["takeoff","landing"].includes(stage)||template.demoOnly===false||input.context.runwayReferenceSchema===2)return template
    const mass=stage==="takeoff"?r.mass.takeoff:r.mass.arrival
    if(!mass)return template
    const t=clone(template),key=input.context.planKey
    t.runways[stage]={reference:{applicable:true,source:"SYNTHETISCHE BEISPIELWERTE – kein Handbuch",planKey:key,
        massKg:mass.massKg,rollM:stage==="takeoff"?320:280,totalM:stage==="takeoff"?490:450,safetyPct:20},
        declared:{reviewed:true,source:"SYNTHETISCHE BEISPIELDISTANZEN",planKey:key,toraM:650,todaM:700,ldaM:640}}
    return t
}
// Same export text used by Qt's FlightPlanningReport and headless tests.
function reportText(v,timestamp){
    function finite(x){return number(x)!==null}
    function fmt(x,d,u){return finite(x)?x.toFixed(d).replace(".",",")+(u?" "+u:""):"—"}
        let t="ENROUTE NBG – TEST-PLANUNGSENTWURF\nKeine Flugfreigabe. Geprüfte Flugvorbereitungsunterlagen separat verwenden.\n"+
            timestamp+"\n"+v.aircraft+"\n"+v.waypoints.map(w=>w.name).join(" → ")+"\nAbflug: "+v.departureLocal+
            "\nWind: "+v.windSummary+"\nStrecke: "+fmt(v.summary.distanceNM,1,"NM")+" · "+v.phaseModelLabel+
            " · "+fmt(v.summary.minutes,1,"min")+"\nGesamtbedarf: "+fmt(v.summary.requiredL,1,"l")+
            "\nStartmasse: "+fmt(v.mass.takeoffKg,1,"kg")+" · Landemasse: "+fmt(v.mass.landingKg,1,"kg")+"\n\nNAVIGATIONSLOG (WAHRE KURSE)\n"
        for(const l of v.log)t+=l.name+" · "+fmt(l.nm,1,"NM")+" · "+fmt(l.altitudeFt,0,"ft MSL")+" · TC "+fmt(l.track,0,"°T")+
            " · TH "+fmt(l.heading,0,"°T")+" · GS "+fmt(l.gs,0,"kt")+" · "+fmt(l.min,1,"min")+" · ETA "+(finite(l.etaUtcSec)?new Date(l.etaUtcSec*1000).toISOString().slice(11,16)+"Z":"—")+" · Rest "+fmt(l.fuelRemainingL,1,"l")+"\n"
        t+="\nKRAFTSTOFF (l) · "+v.phaseModelLabel+"\n"+(v.fuel.note?v.fuel.note+"\n":"")
        for(const f of v.fuel.details)t+=f.label+": "+fmt(f.value,1,"l")+"\n"
        t+="Vorrat: "+fmt(v.fuel.availableL,1,"l")+" · Bedarf: "+fmt(v.fuel.requiredL,1,"l")+" · Rest nach Landung: "+fmt(v.fuel.afterLandingL,1,"l")+"\n"
        t+="\nMASSE UND SCHWERPUNKT\nStart: "+fmt(v.mass.takeoffKg,1,"kg")+" / "+fmt(v.mass.cgMm,0,"mm")+" · Ziel: "+fmt(v.mass.landingKg,1,"kg")+" / "+fmt(v.mass.landingCgMm,0,"mm")+"\n"
        if(finite(v.mass.afterLandingKg)&&v.mass.afterLandingKg!==v.mass.landingKg)t+="Nach Landepauschale: "+fmt(v.mass.afterLandingKg,1,"kg")+" / "+fmt(v.mass.afterLandingCgMm,0,"mm")+"\n"
        t+="\nPISTENVERGLEICH (Referenzen)\n"
        for(const k of (v.takeoffReviewOnly?["takeoff"]:["takeoff","landing","alternate"])){const r=v.runway[k];t+=r.name+" · Roll "+fmt(r.needRollM,0,"m")+" / "+fmt(r.availableRollM,0,"m")+
            " · Gesamt "+fmt(r.needTotalM,0,"m")+" / "+fmt(r.availableTotalM,0,"m")+"\n"+r.reasons.join("; ")+"\n"}
        if(v.takeoffReviewOnly)t+="Landestreckenplanung: für einen späteren Entwicklungsstand vorgesehen.\n"
        t+="\nHINWEISE\n"+(v.rawIssues||v.issues).map(i=>i.text+" · "+i.detail).join("\n")
    return t
}
if(typeof module!=="undefined"&&module.exports)module.exports={flightInput,project,applyInput,demoRunway,valueAt,reportText}
