.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Generic manual performance calculation and D-TEST demonstration only. No flight release.
// Tables: each pair is [ground roll, total distance over 15 m], metres.
var types = ["manual","test"]
var names = ["Manuell aus Flughandbuch","D-TEST (nur Testbetrieb)"]
function defaultModel(name) { return name==="D-TEST"?"test":"manual" }
function number(v) {
    if(typeof v==="number") return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim())) return NaN
    return Number(v.trim().replace(",","."))
}
function positive(v){return Number.isFinite(v)&&v>0}
function blank(){return {airport:"",airfieldKey:"",runwayId:"",runwayMapToken:"",aipToken:"",aipSource:"",aipUntil:"",runwayRestricted:false,weatherToken:"",manualMass:"",elevation:"",qnh:"",height:"",temp:"",runway:"",windFrom:"",wind:"",gust:"",
    surface:0,slope:"",grassPct:"",safety:"",tora:"",toda:"",lda:"",roll:"",total:"",source:"",
    manual:false,confirmed:false,profileAuto:true}}
function windComponents(heading,from,speed,gust) {
    if(!Number.isFinite(speed)||speed<0||!Number.isFinite(gust)||gust<speed) return null
    if(gust===0)return {head:0,cross:0}
    if(!Number.isFinite(heading)||heading<0||heading>=360||!Number.isFinite(from)||from<0||from>=360)return null
    var a=(from-heading)*Math.PI/180, cos=Math.cos(a),sin=Math.sin(a)
    if(Math.abs(cos)<1e-12)cos=0
    return {head:cos<0?gust*cos:speed*cos,cross:Math.abs(gust*sin)}
}
// ISA troposphere altimeter equation, elevation in m, QNH in hPa.
// Uses the same standard-atmosphere model for QNH reduction and inversion.
function pressureAltitude(elevation,qnh) {
    if(!Number.isFinite(elevation)||elevation < -500||elevation>4000||!Number.isFinite(qnh)||qnh<800||qnh>1100)return NaN
    return 44330.769*(1-Math.pow(qnh/1013.25,1/5.25588)*(1-elevation/44330.769))
}
function up(axis,x){if(!Number.isFinite(x)||x<axis[0]||x>axis[axis.length-1])return -1;for(var k=0;k<axis.length;k++)if(x<=axis[k])return k;return -1}
function down(axis,x){if(!Number.isFinite(x)||x<axis[0]||x>axis[axis.length-1])return -1;for(var k=axis.length-1;k>=0;k--)if(x>=axis[k])return k;return -1}
// D-TEST reference data only: headwind 0/5/10/15 kt, OAT 0/15/30 C,
// pressure altitude 0/400/800/1200 m. Not an approved operational table.
var rTable=[
    [[170,248,187,273,210,305,228,333],[198,289,220,321,246,359,267,390],[233,340,261,380,291,425,317,463]],
    [[137,207,151,228,170,257,187,282],[160,242,179,270,201,302,219,331],[190,287,214,322,240,361,262,395]],
    [[107,169,120,189,135,212,149,234],[127,200,142,223,161,252,177,277],[151,237,171,277,193,302,212,332]],
    [[81,135,91,151,105,173,116,191],[97,161,110,182,125,205,139,228],[117,193,133,218,151,248,168,264]]
]
function supportsAuto(model,stage){return model==="test"&&stage==="takeoff"}
function maxMass(model,stage) { return model==="test"?770:NaN }
function calculate(model,stage,input,autoMass,profileLimit,profileName) {
    var r={issues:[],notes:[],base:null,adjusted:null,required:null,comparison:null,wind:null,mass:NaN,source:"",lookup:"",manual:false}
    function fail(s){r.issues.push(s);return r}
    if(["takeoff","landing","alternate"].indexOf(stage)<0||types.indexOf(model)<0)return fail("Unbekanntes Leistungsmodell.")
    if(model==="test"&&profileName!=="D-TEST")return fail("Testmodell nur für D-TEST verfügbar.")
    if(model==="test")r.notes.push("D-TEST: Testdaten, nicht für den Flugbetrieb.")
    var v=function(k){return number(input[k])}
    var manualMass=v("manualMass")
    if(input.manualMass!==""&&input.manualMass!==undefined&&(!positive(manualMass)))return fail("Manuelle Masse ungültig.")
    if(positive(autoMass)&&positive(manualMass)&&manualMass<autoMass)return fail("Manuelle Masse unterschreitet die aus der Flugplanung übernommene Masse.")
    r.mass=positive(manualMass)?manualMass:autoMass
    if(!positive(r.mass))return fail("Abflug-/Landemasse aus Flugplanung oder manuell eingeben.")
    var typeLimit=maxMass(model,stage)
    if(!positive(profileLimit))return fail("Massegrenze im Flugzeugprofil fehlt.")
    if(r.mass>profileLimit||positive(typeLimit)&&r.mass>typeLimit)return fail("Massegrenze überschritten.")
    if(!positive(typeLimit)&&model!=="manual")return fail("Mustergrenze fehlt.")
    var manual=input.manual===true||!supportsAuto(model,stage)
    r.manual=manual
    if(!manual&&positive(typeLimit)&&profileLimit!==typeLimit)
        return fail("Massegrenze des Profils passt nicht zum ausgewählten AFM-Modell.")
    if(input.confirmed!==true)return fail("Anwendbarkeit der Daten und Bedingungen für diesen Start / diese Landung bestätigen.")
    if(typeof input.airport!=="string"||!input.airport.trim())return fail("Flugplatz und Piste eingeben.")
    if(input.airfieldKey&&!input.runwayId)return fail("Pistenrichtung auswählen oder eingeben.")
    if(input.runwayRestricted)return fail("Piste laut Kartendatensatz gesperrt oder Zustand eingeschränkt. Aktuelle AIP/NOTAM prüfen.")
    var safety=v("safety")
    if(!Number.isFinite(safety)||safety<0||safety>1000)return fail("Sicherheitszuschlag ausdrücklich eingeben (0 nur als ungeprüfter Entwurf).")
    if(safety===0)r.notes.push("Kein zusätzlicher Sicherheitszuschlag eingegeben.")
    var surface=v("surface"),slope=v("slope")
    var roll,total
    if(manual) {
        roll=v("roll");total=v("total")
        if(!positive(roll)||!positive(total)||total<roll)return fail("Handbuchwerte für Rollstrecke und Gesamtstrecke über 15 m eingeben.")
        if(typeof input.source!=="string"||!input.source.trim())return fail("Quelle und berücksichtigte Bedingungen der manuell ermittelten Werte dokumentieren.")
        r.source=input.source
        r.notes.push("Manuelle Werte müssen bereits alle Flugzeug-, Wetter-, Pisten- und STC-Korrekturen enthalten. Software addiert nur den eingegebenen Sicherheitszuschlag.")
    } else {
        if(slope!==0)return fail("Automatische Tabellen nur für ebene Piste (0 %); sonst Handbuchmodus.")
        if(surface!==1&&surface!==2)return fail("Nur trockene Hartbelagbahn oder feste kurze Grasbahn mit passenden Handbuchdaten unterstützt.")
        var temp=v("temp"),h=v("height")
        if(!Number.isFinite(temp)||!Number.isFinite(h))return fail("Temperatur und Höhe (m) eingeben.")
        var w=windComponents(v("runway"),v("windFrom"),v("wind"),v("gust"))
        if(!w)return fail("Windstärke, Böen (mindestens Windstärke) und wahre Richtungen prüfen.")
        r.wind=w
        var hAxis=[0,400,800,1200],tAxis=[0,15,30],wAxis=[0,5,10,15]
        var hi=up(hAxis,h),ti=up(tAxis,temp),wi=down(wAxis,w.head)
        if(w.cross>30/1.852)return fail("Seitenwind außerhalb der Testtabelle.")
        if(hi<0||ti<0||wi<0)return fail("Druckhöhe, Temperatur oder Wind außerhalb Starttabelle (kein Rückenwind / keine Extrapolation).")
        var line=rTable[wi][ti]
        roll=line[hi*2];total=line[hi*2+1]
        r.lookup="Referenz "+hAxis[hi]+" m Druckhöhe / "+tAxis[ti]+" °C / "+wAxis[wi]+" kt Gegenwind"
        r.source="D-TEST – unverifizierte Testdaten, keine Flughandbuchfreigabe"
        r.notes.push("Testtabelle bei Höchstmasse, keine Verkürzung bei geringerer tatsächlicher Masse.")
        r.notes.push("Konservative Tabellenrundung innerhalb der eingegebenen Achsen, keine Interpolation oder Extrapolation.")
        if(w.cross>0)r.notes.push("Seitenwind erhöht die Distanz möglicherweise; Tabellen enthalten dafür keinen Distanzfaktor.")
    }
    if(!positive(roll)||!positive(total)||total<roll)return fail("Ungültige Basisstrecken.")
    r.base={roll:roll,total:total}
    if(!manual) {
        if(model==="test"&&surface===2){
            var grass=v("grassPct")
            if(!Number.isFinite(grass)||grass<20||grass>1000)return fail("D-TEST Grasbahn: mindestens 20 % Rollstreckenzuschlag für diesen Test.")
            // Test assumes a ground-roll increase. Add same absolute increase to total;
            // this is an explicit planning assumption, not a published obstacle correction.
            var increment=roll*grass/100;roll+=increment;total+=increment
            r.notes.push("Gras: eingegebener Rollstreckenzuschlag, gleicher zusätzlicher Rollweg in Gesamtstrecke (Planungsannahme, nicht separat im AFM bestätigt).")
        }
    }
    if(!positive(roll)||!positive(total)||total<roll)return fail("Korrigierte Strecken außerhalb gültiger Zahlen.")
    r.adjusted={roll:Math.ceil(roll-1e-9),total:Math.ceil(total-1e-9)}
    var rr=Math.ceil(roll*(1+safety/100)-1e-9),rt=Math.ceil(total*(1+safety/100)-1e-9)
    if(!positive(rr)||!positive(rt))return fail("Erforderliche Strecken außerhalb gültiger Zahlen.")
    r.required={roll:rr,total:rt}
    var tora=v("tora"),toda=v("toda"),lda=v("lda")
    if(stage==="takeoff"){
        // No assumption TODA=TORA: verify both declared distances explicitly.
        if(!positive(tora)||!positive(toda)||toda<tora)return fail("Gültige veröffentlichte TORA und TODA getrennt eingeben.")
        r.comparison={rollMargin:tora-rr,totalMargin:toda-rt,rollAvailable:tora,totalAvailable:toda}
    }else{
        if(!positive(lda))return fail("Gültige veröffentlichte LDA eingeben.")
        r.comparison={rollMargin:lda-rr,totalMargin:lda-rt,rollAvailable:lda,totalAvailable:lda}
    }
    if(r.comparison.rollMargin<0||r.comparison.totalMargin<0)r.issues.push("Berechnete Strecke überschreitet verfügbare erklärte Distanz.")
    r.notes.push("Nur rechnerischer Längenvergleich; kein Nachweis von Hindernisfreiheit, Startabbruch, Betriebsgrenzen oder rechtlich ausreichenden Zuschlägen.")
    return r
}

// Airport identity, independent of the displayed tab or free-text runway label.
// A changed airport invalidates distances, weather and hand-entered AFM corrections.
function syncAirfield(input, airfield) {
    var key=airfield?airfield.key:""
    if(input.airfieldKey===key)return input
    var next=blank()
    next.safety=input.safety
    next.airfieldKey=key
    if(airfield){
        next.airport=airfield.name
        next.elevation=Number.isFinite(airfield.elevation)?airfield.elevation:""
    }
    return next
}
function selectAirfieldRunway(input, runway) {
    var next=Object.assign({},input)
    var id=runway?runway.id:""
    var token=runway?JSON.stringify(runway):""
    if(next.runwayId===id&&next.runwayMapToken===token)return next
    next.runwayMapToken=token
    next.aipToken="";next.aipSource="";next.aipUntil=""
    next.runwayRestricted=!!(runway&&runway.restricted)
    next.runwayId=id
    next.tora=runway&&positive(runway.tora)?runway.tora:""
    next.toda=runway&&positive(runway.toda)?runway.toda:""
    next.lda=runway&&positive(runway.lda)?runway.lda:""
    // Map heading is supplied only when the direction is unambiguous.
    // Material alone does not establish a dry, firm runway.
    next.runway=runway&&Number.isFinite(runway.heading)?runway.heading:"";next.surface=0;next.slope="";next.grassPct=""
    next.roll="";next.total="";next.source="";next.confirmed=false
    return next
}
function syncWeather(input, report) {
    var token=report?report.station+"|"+report.time+"|"+report.raw:""
    if((input.weatherToken||"")===token)return input
    var next=Object.assign({},input,{weatherToken:token,confirmed:false})
    next.qnh=report&&Number.isFinite(report.qnh)?report.qnh:""
    // For another station only QNH is used; local OAT and winds need review.
    next.temp=report&&report.exact&&Number.isFinite(report.temp)?report.temp:""
    next.wind=report&&report.exact&&Number.isFinite(report.wind)?report.wind:""
    next.gust=report&&report.exact&&Number.isFinite(report.gust)?report.gust:""
    next.windFrom=report&&report.exact&&Number.isFinite(report.windFrom)?report.windFrom:""
    var h=pressureAltitude(number(next.elevation),number(next.qnh))
    next.height=Number.isFinite(h)?h:""
    next.roll="";next.total="";next.source=""
    return next
}



// Pilot-maintained local extract of published directional AIP distances.
// No network scraping, geometry inference or reuse across runway directions.
function validDate(s) {
    if(typeof s!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(s))return false
    var d=new Date(s+"T00:00:00Z")
    return Number.isFinite(d.getTime())&&d.toISOString().slice(0,10)===s
}
function aipRecord(raw) {
    if(!raw||typeof raw.airfieldKey!=="string"||!raw.airfieldKey||raw.airfieldKey.length>1000||
        !/^(0[1-9]|[12][0-9]|3[0-6])[LCR]?$/.test(raw.runwayId)||
        typeof raw.source!=="string"||!raw.source.trim()||raw.source.length>500||
        !validDate(raw.from)||!validDate(raw.until)||raw.from>raw.until)return null
    var r={airfieldKey:raw.airfieldKey,runwayId:raw.runwayId,source:raw.source.trim(),from:raw.from,until:raw.until}
    for(var k of ["tora","toda","lda","asda"]){
        var v=raw[k]
        if(v===""||v===undefined||v===null){r[k]="";continue}
        v=number(v);if(!positive(v)||v>20000)return null
        r[k]=v
    }
    if(!["tora","toda","lda","asda"].some(k=>positive(r[k]))||
        positive(r.tora)&&positive(r.toda)&&r.toda<r.tora||
        positive(r.tora)&&positive(r.asda)&&r.asda<r.tora)return null
    return r
}
function parseAipCache(raw) {
    try {
        if(typeof raw!=="string"||raw.length>262144)return null
        var rows=JSON.parse(raw||"[]")
        if(!Array.isArray(rows)||rows.length>300)return null
        var result=[]
        for(var row of rows){
            var r=aipRecord(row)
            if(!r||result.some(x=>x.airfieldKey===r.airfieldKey&&x.runwayId===r.runwayId))return null
            result.push(r)
        }
        return result
    }catch(e){return null}
}
function saveAipRecord(rows,raw) {
    var r=aipRecord(raw)
    if(!r||!Array.isArray(rows))return null
    var next=rows.filter(x=>x.airfieldKey!==r.airfieldKey||x.runwayId!==r.runwayId)
    if(next.length>=300)return null
    return next.concat([r])
}
function syncAip(input, rows, day) {
    var r=(rows||[]).find(x=>x.airfieldKey===input.airfieldKey&&x.runwayId===input.runwayId)
    var live=r&&validDate(day)&&r.from<=day&&day<=r.until
    var token=live?JSON.stringify(r):""
    if((input.aipToken||"")===token)return input
    var next=Object.assign({},input,{aipToken:token,aipSource:live?r.source:"",aipUntil:live?r.until:"",confirmed:false})
    for(var k of ["tora","toda","lda"]){
        // A missing value in the local AIP entry is not an implicit distance.
        next[k]=live?r[k]:""
    }
    return next
}
function inputIssues(input,stage,manual) {
    var issues=[]
    if(!input.airport||!input.runwayId)issues.push("Flugplatz und Pistenrichtung auswählen.")
    if(manual){
        if(!positive(number(input.roll))||!positive(number(input.total))||number(input.total)<number(input.roll))issues.push("Rollstrecke und Gesamtstrecke aus dem Handbuch ergänzen.")
        if(!String(input.source||"").trim())issues.push("Handbuchquelle und Korrekturen dokumentieren.")
    }
    if(!Number.isFinite(number(input.safety))||number(input.safety)<0||number(input.safety)>1000)issues.push("Sicherheitszuschlag eingeben.")
    if(stage==="takeoff"){
        if(!positive(number(input.tora))||!positive(number(input.toda))||number(input.toda)<number(input.tora))issues.push("Veröffentlichte TORA und TODA ergänzen.")
    }else if(!positive(number(input.lda)))issues.push("Veröffentlichte LDA ergänzen.")
    if(input.runwayRestricted)issues.push("Piste laut Kartendaten eingeschränkt.")
    return issues
}
