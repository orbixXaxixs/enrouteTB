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
        arrivalL:f.arrivalL,afterLandingL:f.afterLandingL,phaseBreakdown:route.phaseBreakdown||null,
        details:[{label:"Rollen/Start",value:f.taxiL},...(route.phaseBreakdown?
            [{label:"Abflugpauschale",value:route.phaseBreakdown.departureL},{label:"Reiseflug",value:route.phaseBreakdown.cruiseL},{label:"Anflugpauschale",value:route.phaseBreakdown.arrivalL}]:
            (route.phases.length?["Steigen","Reise","Sinken"].map(name=>({label:name==="Reise"?"Reiseflug":name,value:sum(route.phases.filter(p=>p.name===name).map(p=>p.fuelL))})):
                [{label:"Flugphasen",value:f.tripL}])),
            {label:"Landepauschale (zusätzlich)",value:f.landingAllowanceL},
            {label:"Zuschlag",value:f.contingencyL},{label:"Ausweich",value:f.alternateL},{label:"Holding",value:f.holdingL},{label:"Endreserve",value:f.finalReserveL}]}
    x.mass={zeroFuelKg:m.zeroFuel?m.zeroFuel.massKg:null,zeroFuelCgMm:m.zeroFuel&&number(m.zeroFuel.cgM)!==null?m.zeroFuel.cgM*1000:null,zeroFuelStatus:m.zeroFuel?m.zeroFuel.limitStatus:"unknown",rampKg:m.ramp?m.ramp.massKg:null,rampCgMm:m.ramp&&number(m.ramp.cgM)!==null?m.ramp.cgM*1000:null,takeoffKg:m.takeoff?m.takeoff.massKg:null,landingKg:m.arrival?m.arrival.massKg:null,afterLandingKg:m.afterLanding?m.afterLanding.massKg:null,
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
        fuelL:number(l.fuelL),fuelRemainingL:number(l.fuelRemainingL),headingKind:l.headingKind,
        cruiseTas:l.cruisePerf&&l.cruisePerf.speed?(l.cruisePerf.speed.basis==="TAS"?number(l.cruisePerf.speed.kt):l.cruisePerf.speed.basis==="IAS"&&l.air&&l.air.valid&&l.air.densityRatio>0?number(l.cruisePerf.speed.kt/Math.sqrt(l.air.densityRatio)):null):null}))
    x.log=x.log.map((l,i)=>Object.assign(l,{altitudeFt:route.legs[i]?route.legs[i].plannedAltitudeFtMSL:null,
        oat:input.route.performanceOatByLeg&&route.legs[i]?input.route.performanceOatByLeg[route.legs[i].id]:null,
        wind:route.legs[i]?route.legs[i].wind:null}))
    x.windDetail=x.log.length?x.log.map((l,i)=>"Abschnitt "+(i+1)+" · "+(number(l.altitudeFt)!==null?l.altitudeFt+" ft":"Höhe fehlt")+" · "+
        (l.wind?Math.round(l.wind.fromDeg)+"° / "+Math.round(l.wind.speedKt)+" kt"+(l.wind.source==="Manueller Abschnittswind"?" (manuell)":""):"Wind fehlt")+(l.oat&&number(l.oat.c)!==null?" · "+Math.round(l.oat.c)+" °C"+(l.oat.source==="forecast"?"":["manual","manual-leg"].includes(l.oat.source)?" (manuell)":" (METAR)"):"")).join("\n"):""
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

// Structured export from the same immutable view as the on-screen calculations.
function reportHtml(v,timestamp,extras){
    extras=extras||{}
    const esc=x=>String(x===null||x===undefined?"—":x).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;").replace(/\n/g,"<br/>")
    const fmt=(n,d=0,u="")=>number(n)!==null?n.toFixed(d).replace(".",",")+(u?" "+u:""):"—"
    const utc=n=>number(n)!==null?new Date(n*1000).toISOString().slice(0,16).replace("T"," ")+"Z":"—"
    const h=(title,newPage=false)=>'<h2 style="color:#214c51;font-size:13pt;margin-top:14px;margin-bottom:5px;'+(newPage?'page-break-before:always':'')+'">'+esc(title)+'</h2>'
    const para=t=>"<p>"+esc(t)+"</p>"
    function table(headers,rows){
        return '<table width="100%" border="0" cellspacing="0" cellpadding="4"><thead><tr style="background-color:#214c51;color:white">'+headers.map(a=>"<th>"+esc(a)+"</th>").join("")+'</tr></thead><tbody>'+
            rows.map((row,i)=>'<tr style="background-color:'+(i%2?"#edf3f3":"#f8fafb")+'">'+row.map(a=>"<td>"+esc(a)+"</td>").join("")+"</tr>").join("")+"</tbody></table>"
    }
    const plot=(key)=>extras.plotKeys&&extras.plotKeys.includes(key)?'<p align="center"><img src="enroute:/'+key+'" width="650" /></p>':""
    const route=v.waypoints.map(w=>w.name).join(" → ")
    const heights=v.log.map(l=>l.altitudeFt),height=heights.length&&heights.every(x=>number(x)!==null)?heights.every(x=>x===heights[0])?fmt(heights[0],0,"ft MSL"):"variabel":fmt(v.altitudeFt,0,"ft MSL")
    let out='<html><body style="font-family:sans-serif;font-size:9pt;color:#23393c"><h1 style="font-size:22pt;color:#214c51;margin-bottom:2px">Enroute NBG | Flugvorbereitung</h1>'+
        para("Planungsentwurf · keine Flugfreigabe · erstellt "+timestamp)+
        '<h2 style="font-size:16pt">'+esc(route||"Keine Route")+'</h2>'+para(v.aircraft)+
        table(["Abflug Ortszeit","Abflug UTC","Ankunft UTC (Schätzung)"],[[v.departureLocal||"—",utc(extras.departure),utc(v.log.length?v.log[v.log.length-1].etaUtcSec:null)]])+
        table(["Strecke",v.summary.durationKind==="cruise-estimate"?"Reisezeit":"Flugzeit","Höhe","Gesamtbedarf"],[[fmt(v.summary.distanceNM,1,"NM"),fmt(v.summary.minutes,0,"min"),height,fmt(v.fuel.requiredL,1,"l")]])+
        para(v.phaseModelLabel+" · "+v.windSummary)+h("Routenkarte")+plot("route")+
        para(extras.mapSource?"Lokale Rasterkarte: "+extras.mapSource+(extras.mapAttribution?" · "+extras.mapAttribution:" · Quellenangabe in Kartenmetadaten fehlt"):"Keine passende lokale Rasterkarte. Schematische Routenübersicht, keine Navigationskarte.")+
        (extras.plotKeys&&extras.plotKeys.includes("profile")?h("Höhenprofil",true)+plot("profile"):"")+
        para("Höhenprofil: lokale Stichproben · Violett D/CTR und Fluglinie · Blau C/B/A · Grau E/G u.a. · Wolken: Untergrenze/Bedeckung, keine Tops.")+
        h("Navigationslog – wahre Kurse",true)+
        table(["Abschnitt","NM","ft MSL","TC °T","TH °T¹","GS kt²","min","ETA UTC"],v.log.map(l=>[l.name,fmt(l.nm,1),fmt(l.altitudeFt),fmt(l.track),fmt(l.heading),fmt(l.gs),fmt(l.min,1),utc(l.etaUtcSec)]))+
        para("¹ TH: Reiseflugsteuerkurs bzw. einzelner Phasensteuerkurs; bei mehreren Phasen ohne Reiseflug nicht angegeben. ² GS: Abschnittsmittel. Keine magnetischen Kurse berechnet.")+
        table(["Abschnitt","Wind °T / kt","OAT °C","Reise-TAS kt","Verbrauch l","Rest am WP l"],v.log.map(l=>[l.name,l.wind?fmt(l.wind.fromDeg)+"/"+fmt(l.wind.speedKt,1)+(l.wind.source==="Manueller Abschnittswind"?" (manuell)":""):"—",l.oat?fmt(l.oat.c,1)+" ("+l.oat.source+")":"—",fmt(l.cruiseTas,1),fmt(l.fuelL,1),fmt(l.fuelRemainingL,1)]))+
        para("Rest am letzten Wegpunkt vor zusätzlicher Landepauschale; nicht die Mindestreserve.")+
        h("Kraftstoffplanung")+plot("fuel")+table(["Position","Liter"],v.fuel.details.map(x=>[x.label,fmt(x.value,1)]))+
        table(["Vorrat","Gesamtbedarf inkl. Reserven","Überschuss über Bedarf"],[[fmt(v.fuel.availableL,1,"l"),fmt(v.fuel.requiredL,1,"l"),fmt(v.fuel.marginL,1,"l")]])+
        table(["Rest vor Landepauschale","Rest nach Landepauschale"],[[fmt(v.fuel.arrivalL,1,"l"),fmt(v.fuel.afterLandingL,1,"l")]])+
        para([v.fuel.note,v.fuel.reserveBasis].filter(Boolean).join(" · "))+
        h("Masse und Schwerpunkt",true)+
        table(["Flugzustand","Masse kg","Schwerpunkt mm"],[["Vor Rollen",fmt(v.mass.rampKg,1),fmt(v.mass.rampCgMm)],["Start",fmt(v.mass.takeoffKg,1),fmt(v.mass.cgMm)],["Am Ziel vor Landepauschale",fmt(v.mass.landingKg,1),fmt(v.mass.landingCgMm)],["Nach Landepauschale",fmt(v.mass.afterLandingKg,1),fmt(v.mass.afterLandingCgMm)],["Ohne ausfliegbaren Kraftstoff (Referenz)",fmt(v.mass.zeroFuelKg,1),fmt(v.mass.zeroFuelCgMm)]])+
        table(["Beladung","kg"],extras.loads||[])+table(["Ausfliegbarer Kraftstoff","l"],extras.tanks||[])+plot("cg")+
        para("Schwerpunktstatus: "+v.mass.status+" · "+(v.mass.issues||[]).join(" · "))+
        h("Startleistung und Piste")+plot("runway")
    for(const k of (v.takeoffReviewOnly?["takeoff"]:["takeoff","landing","alternate"])){
        const q=v.runway[k],p=q.piste||{}
        out+=para(q.name+" · RWY "+(q.runwayId||p.id||"—")+" · "+(q.source||"Quelle offen"))+
            table(["Strecke","Benötigt m","Verfügbar m"],[["Rollstrecke / TORA",fmt(q.needRollM),fmt(q.availableRollM)],["Über Hindernis / TODA",fmt(q.needTotalM),fmt(q.availableTotalM)]])+
            table(["Pistenlänge m","Breite m","Referenzmasse kg","Sicherheitszuschlag %"],[[fmt(p.lengthM),fmt(p.widthM),fmt(q.referenceMassKg,1),fmt(q.safetyPct,1)]])+
            para([q.conditions,q.distanceBasis,...(q.reasons||[])].filter(Boolean).join(" · "))
    }
    if(v.takeoffReviewOnly)out+=para("Landestreckenberechnung noch nicht implementiert.")
    out+=h("Wetterbriefing",true)+para("METARs sind Beobachtungen. Keine Vorhersage für Abflug oder Strecke; aktuelle Originale, TAF und Flugwetter gesondert prüfen.")+
        para("Wind: "+v.windSummary+" · "+(v.profileQnhSource||"QNH fehlt")+" · "+(v.oatSource||"OAT fehlt"))
    for(const w of v.briefingLocations||[]){
        out+=para(w.role+" · "+w.name+" | "+(w.station||"Keine Station")+" · "+(w.time||"Zeit unbekannt")+(w.exact?" (Platzstation)":number(w.distance)!==null?" ("+fmt(w.distance/1852,1,"NM")+")":""))+
            para(w.metar||"Keine Meldung verfügbar")+
            table(["Wetterelement","Beobachtung"],(w.decoded||[]).map(d=>[d.label,d.value]))
    }
    if(extras.clouds&&extras.clouds.length){
        out+=para("Für das Wolkenoverlay genutzte Stationen (keine Wolkenobergrenzen):")
        for(const c of extras.clouds)out+=para(c.station+" · "+utc(c.epoch)+" · "+c.raw)
    }
    out+=h("NOTAM und Luftraumbriefing")+para((v.briefing.notam||"Stand unbekannt")+" · lokale Fundstellen an Wegpunkten, kein vollständiges Streckenbriefing")
    for(const n of extras.notams||[])out+=para(n.place+" · "+n.id+" · "+n.start+" – "+n.end)+para(n.text)
    if(!(extras.notams||[]).length)out+=para("Keine lokalen Fundstellen exportiert. Daraus folgt keine NOTAM-Freiheit.")
    out+=para(v.briefing.terrain||"Gelände/Luftraum nicht geprüft")+
        h("Hinweise und Prüfungen")+table(["Hinweis","Details","Status"],(v.issues||[]).map(i=>[i.text,i.detail,
            number(i.acknowledgedAt)!==null?"Zur Kenntnis genommen "+utc(i.acknowledgedAt)+" · weiterhin prüfen":"Offen"]))+
        para("Bestätigt bedeutet gelesen, nicht freigegeben. Auch bestätigte Warnungen und offene Prüfungen bleiben relevant.")+
        para("Nicht für die operative Flugfreigabe validiert. Handbuch, aktuelle Luftfahrtkarten, Original-NOTAMs und Flugwetter separat prüfen.")+"</body></html>"
    return out
}
function reportPlots(v,extras){
    const out={},finite=n=>number(n)!==null
    function add(key,series,xlabel,ylabel){
        series=series.filter(s=>s.points.length>0&&s.points.every(p=>p.length===2&&p.every(finite)))
        if(series.length)out[key]={series:series,xlabel:xlabel,ylabel:ylabel}
    }
    const coords=extras.coords||[]
    if(coords.length>=2&&coords.every(p=>p.every(finite))){
        const ref=coords[0],lat=ref[0]*Math.PI/180
        const local=coords.map(c=>[((c[1]-ref[1]+540)%360-180)*60*Math.cos(lat),(c[0]-ref[0])*60])
        add("route",[{points:local,color:"#b12c96",markers:true}],"Ost / NM (schematisch)","Nord / NM")
        if(out.route)out.route.routeMarkers=local.map((p,i)=>({x:p[0],y:p[1],name:(i===0?"Start · ":i===local.length-1?"Ziel · ":"")+(v.waypoints[i]?v.waypoints[i].name:"WP")}))
    }
    const samples=extras.samples||[],terrain=[]
    let segment=[]
    for(const s of samples){
        if(finite(s.terrain)&&finite(s.distance))segment.push([s.distance,s.terrain])
        else if(segment.length){terrain.push({points:segment,color:"#829958"});segment=[]}
    }
    if(segment.length)terrain.push({points:segment,color:"#829958"})
    const phases=v.phaseTrajectory||[],height=[]
    if(phases.length)for(const p of phases){let points=[[p.startNM,p.fromFtMSL]],d=p.startNM;if(p.steps&&p.steps.length){for(const step of p.steps){d+=step.distanceNM;points.push([d,step.toFtMSL])}}else points.push([p.endNM,p.toFtMSL]);height.push({points:points,color:"#b12c96",dashed:v.phaseTrajectoryKind!=="calculated"})}
    else{let d=0;for(const l of v.log){if(finite(l.nm)&&finite(l.altitudeFt))height.push({points:[[d,l.altitudeFt],[d+l.nm,l.altitudeFt]],color:"#b12c96",dashed:true});d+=l.nm||0}}
    add("profile",terrain.concat(height),"Strecke NM","Höhe ft MSL")
    const profile=out.profile
    if(profile){
        profile.profile=true
        profile.bands=extras.profileRegions||[]
        profile.clouds=extras.cloudProfile||[]
        const markers=[];let d=0
        const lengths=extras.legDistances||v.log.map(l=>l.nm)
        if(v.waypoints.length)markers.push({at:0,name:"Start · "+v.waypoints[0].name})
        lengths.forEach((nm,i)=>{d+=number(nm)||0;if(v.waypoints[i+1])markers.push({at:d,name:(i+1===v.waypoints.length-1?"Ziel · ":"")+v.waypoints[i+1].name})})
        profile.stations=markers;profile.total=d
        profile.targets=v.log.map((l,i)=>({at:(markers[i]?markers[i].at:0)+(l.nm||0)/2,ft:l.altitudeFt}))
        profile.phaseMarkers=[]
        for(let i=0;i<phases.length-1;i++){
            const p=phases[i],next=phases[i+1],name=p.name==="Steigen"&&next.name==="Reise"?"TOC":p.name==="Reise"&&next.name==="Sinken"?"TOD":""
            if(name&&finite(p.endNM)&&finite(p.toFtMSL))profile.phaseMarkers.push({at:p.endNM,ft:p.toFtMSL,name:name})
        }
    }
    const f=v.fuel
    if(f&&[f.availableL,f.tripL,f.reserveL,f.requiredL,f.marginL].every(finite)&&f.availableL>0&&f.requiredL>=0)
        out.fuel={available:f.availableL,trip:f.tripL,reserve:f.reserveL,required:f.requiredL,margin:f.marginL}
    const runway=v.runway&&v.runway.takeoff
    if(runway&&runway.piste&&finite(runway.piste.lengthM)&&runway.piste.lengthM>0)out.runway={piste:runway.piste,roll:runway.needRollM,total:runway.needTotalM,tora:runway.availableRollM,toda:runway.availableTotalM}
    const shape=v.mass.shape||[],trajectory=v.mass.trajectory||[]
    if(shape.length>=3){add("cg",[{points:shape.concat([shape[0]]),color:"#398779"},{points:trajectory,color:"#b12c96",markers:true},{points:finite(v.mass.zeroFuelCgMm)&&finite(v.mass.zeroFuelKg)?[[v.mass.zeroFuelCgMm,v.mass.zeroFuelKg]]:[],color:"#684da3",markers:true}],"Schwerpunkt mm","Masse kg");if(out.cg)out.cg.cgMarkers=[{name:"Start",x:v.mass.cgMm,y:v.mass.takeoffKg},{name:"Ziel",x:v.mass.landingCgMm,y:v.mass.landingKg},{name:"Ohne ausfl. Kraftstoff",x:v.mass.zeroFuelCgMm,y:v.mass.zeroFuelKg}].filter(p=>finite(p.x)&&finite(p.y))}
    return out
}
if(typeof module!=="undefined"&&module.exports)Object.assign(module.exports,{reportHtml,reportPlots})

