.pragma library
// SPDX-License-Identifier: GPL-3.0-or-later
// Experimental lookup of user-supplied AFM tables. No aircraft/flight release.
// Tables: each pair is [ground roll, total distance over 15 m], metres.
var types = ["manual","hk36r","hk36ttc800","dr400180","sf28a"]
var names = ["Manuell aus Flughandbuch","HK 36 R (770 kg)","HK 36 TTC – STC 800 kg","Robin DR 400/180 (Kat. N)","SF 28 A (610 kg)"]
function defaultModel(name) {
    var map={"D-KGTC · HK 36 R":"hk36r","D-KGTI · HK 36 TTC":"hk36ttc800",
        "D-ECJB · Robin DR 400/180":"dr400180","D-KOEA · SF 28 A":"sf28a"}
    return Object.prototype.hasOwnProperty.call(map,name)?map[name]:"manual"
}
function number(v) {
    if(typeof v==="number") return Number.isFinite(v)?v:NaN
    if(typeof v!=="string"||!/^[-+]?(?:\d+(?:[.,]\d*)?|[.,]\d+)$/.test(v.trim())) return NaN
    return Number(v.trim().replace(",","."))
}
function positive(v){return Number.isFinite(v)&&v>0}
function blank(){return {airport:"",manualMass:"",elevation:"",qnh:"",height:"",temp:"",runway:"",windFrom:"",wind:"",gust:"",
    surface:0,slope:"",grassPct:"",tailLimit:"",tailSource:"",safety:"",tora:"",toda:"",lda:"",roll:"",total:"",source:"",
    manual:false,confirmed:false}}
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
// HK36 R FHB 5-7, 1990-06-02. Axes: headwind 0/5/10/15 kt,
// OAT 0/15/30 C, pressure altitude 0/400/800/1200 m.
var rTable=[
    [[170,248,187,273,210,305,228,333],[198,289,220,321,246,359,267,390],[233,340,261,380,291,425,317,463]],
    [[137,207,151,228,170,257,187,282],[160,242,179,270,201,302,219,331],[190,287,214,322,240,361,262,395]],
    [[107,169,120,189,135,212,149,234],[127,200,142,223,161,252,177,277],[151,237,171,277,193,302,212,332]],
    [[81,135,91,151,105,173,116,191],[97,161,110,182,125,205,139,228],[117,193,133,218,151,248,168,264]]
]
// HK36 TTC FHB 5-7, 1996-07-30, ORIGINAL uncorrected 770 kg figures.
// STC AFM-240-01 5.3.3: multiply both by 1.20 for 800 kg operation.
var ttcTable=[
    [[158,244,172,260,186,277,202,297],[182,274,197,292,214,314,231,336],[208,307,225,328,251,363,282,400]],
    [[129,206,141,220,153,235,167,253],[149,232,162,248,177,267,192,287],[171,261,186,280,209,309,236,344]],
    [[103,171,112,183,123,197,135,212],[119,193,130,208,143,224,157,241],[137,218,150,236,170,261,193,291]]
]
// Robin FHB 5.03 & 5.07, issue 20 Oct 1993. Altitude(ft) 0/4000/8000;
// temperature at these rows -5/15/35, -13/7/27, -21/-1/19 C.
// Each row has [lighter roll, lighter total, heavier roll, heavier total].
var drStart=[
    [[180,360,280,550],[200,400,315,610],[225,440,350,675]],
    [[240,475,375,735],[270,530,420,825],[300,585,475,920]],
    [[320,635,510,1010],[365,715,580,1140],[410,795,650,1280]]
]
var drLand=[
    [[190,425,230,500],[200,450,250,530],[215,475,270,560]],
    [[210,465,260,550],[230,495,280,585],[240,520,300,620]],
    [[240,510,295,610],[260,545,320,650],[275,575,340,690]]
]
// SF28 A FHB 3.1 p.17: 610 kg, short grass in good condition,
// windstill, standard pressure at published field elevation. Heights m.
var sfRoll=[[178,188,199,209],[184,194,205,215],[189,200,211,221],[194,206,217,228],[200,213,224,236]]
var sfTotal=[[311,341,371,401],[327,356,386,415],[342,372,402,431],[356,388,419,450],[372,406,438,471]]
function supportsAuto(model,stage){return model==="dr400180"||stage==="takeoff"&&["hk36r","hk36ttc800","sf28a"].indexOf(model)>=0}
function maxMass(model,stage) {
    if(model==="hk36r")return 770
    if(model==="hk36ttc800")return 800
    if(model==="dr400180")return stage==="takeoff"?1100:1045
    if(model==="sf28a")return 610
    return NaN
}
function calculate(model,stage,input,autoMass,profileLimit) {
    var r={issues:[],notes:[],base:null,adjusted:null,required:null,comparison:null,wind:null,mass:NaN,source:"",lookup:"",manual:false}
    function fail(s){r.issues.push(s);return r}
    if(["takeoff","landing","alternate"].indexOf(stage)<0||types.indexOf(model)<0)return fail("Unbekanntes Leistungsmodell.")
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
        if(model==="hk36r"||model==="hk36ttc800"){
            var hAxis=[0,400,800,1200],tAxis=[0,15,30],wAxis=model==="hk36r"?[0,5,10,15]:[0,5,10]
            var hi=up(hAxis,h),ti=up(tAxis,temp),wi=down(wAxis,w.head)
            var maxCross=model==="hk36r"?30/1.852:15/1.852
            if(w.cross>maxCross)return fail("Nachgewiesene Seitenwindkomponente überschritten; keine automatische Berechnung.")
            if(hi<0||ti<0||wi<0)return fail("Druckhöhe, Temperatur oder Wind außerhalb Starttabelle (kein Rückenwind / keine Extrapolation).")
            var line=(model==="hk36r"?rTable:ttcTable)[wi][ti]
            roll=line[hi*2];total=line[hi*2+1]
            r.lookup="Referenz "+hAxis[hi]+" m Druckhöhe / "+tAxis[ti]+" °C / "+wAxis[wi]+" kt Gegenwind"
            r.source=model==="hk36r"?"HK 36 R FHB 5.3.3, S. 5-6/5-7 (1990-06-02)":
                "HK 36 TTC FHB 5.3.3 S. 5-7 + STC 10075706, AFM-240-01 S. 3"
            r.notes.push("Tabelle bei Höchstmasse, keine Verkürzung bei geringerer tatsächlicher Masse.")
            if(model==="hk36ttc800")r.notes.push("800-kg-STC: 20 % auf beide ORIGINAL-770-kg-Tabellenwerte, genau einmal.")
        } else if(model==="dr400180"){
            if(w.cross>22)return fail("Nachgewiesene Seitenwindkomponente 22 kt überschritten.")
            // AFM shows staggered actual temperature grids, normalized to table standard temperatures.
            var altFt=h/0.3048, aAxis=[0,4000,8000],devAxis=[-20,0,20], ai=up(aAxis,altFt)
            // Table standard temperature is explicitly 15 / 7 / -1 C.
            var dev=temp-(15-0.002*altFt),di=up(devAxis,dev)
            var mAxis=stage==="takeoff"?[900,1100]:[845,1045],mi=up(mAxis,r.mass)
            if(ai<0||di<0||mi<0)return fail("Druckhöhe, Temperatur oder Masse außerhalb Robin-Tabelle (keine Extrapolation).")
            // Select the adverse grid corner rather than interpolate undocumented distances.
            var row=(stage==="takeoff"?drStart:drLand)[ai][di]
            roll=row[mi*2];total=row[mi*2+1]
            r.source="DR 400/180 FHB "+(stage==="takeoff"?"5.03":"5.07")+" (Ausgabe 20, Oktober 1993), Kategorie N"
            r.lookup="Referenz "+aAxis[ai]+" ft / "+(15-0.002*aAxis[ai]+devAxis[di])+" °C / "+mAxis[mi]+" kg"
            if(w.head>30)return fail("Gegenwind außerhalb Robin-Korrekturtabelle.")
            // AFM gives per-2-kt tailwind increments but no maximum in these tables.
            // Do not assume a permitted tailwind limit: require manual mode instead.
            if(w.head<0){
                var limit=v("tailLimit")
                if(!positive(limit)||-w.head>limit||typeof input.tailSource!=="string"||!input.tailSource.trim())
                    return fail("Rückenwind: bestätigte zulässige Betriebsgrenze und Quelle eingeben; sonst Handbuchmodus.")
                r.notes.push("Rückenwindgrenze aus Nutzereingabe: "+limit+" kt ("+input.tailSource+"). Keine automatische Zulässigkeitsprüfung.")
            }
        } else if(model==="sf28a"){
            if(surface!==2||v("wind")!==0||v("gust")!==0)return fail("SF 28 A Starttabelle gilt nur für kurze Grasnarbe in gutem Zustand und Windstille.")
            // SF table height is FIELD elevation under normal pressure, not generic pressure altitude.
            if(v("qnh")!==1013.25||!Number.isFinite(v("elevation"))||h!==v("elevation"))
                return fail("SF28: Platzhöhe bei Normaldruck (QNH 1013,25) exakt eingeben; abweichend nur Handbuchmodus.")
            var shi=up([0,250,500,750,1000],h),sti=up([-15,0,15,30],temp)
            if(shi<0||sti<0)return fail("Platzhöhe oder Temperatur außerhalb SF28-Starttabelle.")
            roll=sfRoll[shi][sti];total=sfTotal[shi][sti]
            r.source="SF 28 A FHB 3.1 S. 17 (März 1973)"
            r.lookup="Referenz "+[0,250,500,750,1000][shi]+" m Platzhöhe / "+[-15,0,15,30][sti]+" °C / 610 kg"
            r.notes.push("Referenz bei 610 kg, keine massenabhängige Verkürzung.")
        }
        r.notes.push("Konservative Tabellenrundung innerhalb der eingegebenen Achsen, keine Interpolation oder Extrapolation.")
        if(w.cross>0)r.notes.push("Seitenwind erhöht die Distanz möglicherweise; Tabellen enthalten dafür keinen Distanzfaktor.")
    }
    if(!positive(roll)||!positive(total)||total<roll)return fail("Ungültige Basisstrecken.")
    r.base={roll:roll,total:total}
    if(!manual) {
        if(model==="hk36ttc800"){roll*=1.2;total*=1.2}
        if(model==="dr400180"){
            var windFactor=r.wind.head<0?1+Math.ceil(-r.wind.head/2)*0.1:[1,.85,.65,.55][down([0,10,20,30],r.wind.head)]
            if(r.wind.head<0)r.notes.push("Rückenwind: +10 % je angefangene 2 kt (Handbuchwerte aufgerundet).")
            roll*=windFactor;total*=windFactor
            if(surface===2){roll*=1.15;total*=1.15;r.notes.push("Feste Grasbahn: +15 % auf beide Strecken laut FHB.")}
        }
        if((model==="hk36r"||model==="hk36ttc800")&&surface===2){
            var grass=v("grassPct")
            if(!Number.isFinite(grass)||grass<20||grass>1000)return fail("Dimona Grasbahn: mindestens 20 % Rollstreckenzuschlag laut FHB; tatsächlichen Zustand berücksichtigen.")
            // AFM specifies ground-roll increase. Add same absolute increase to total;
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
