import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RunwayReference.js" as Reference
import "../FlightPlanning.js" as Planning
import "../RunwayPerformance.js" as Runway
Dialog {
    id:root
    required property var input
    required property var calculation
    property string stage:"takeoff"
    property bool synthetic:true
    property var runwayOptions:[]
    property var profileRows:[]
    readonly property var stageRows:profileRows.filter(r=>r.stage===stage)
    property string fieldName:""
    property bool hasEndpoint:false
    signal requestWeather(string stage)
    signal applyReference(string stage,var draft)
    property var draft:({})
    property var errors:[]
    property bool manual:false
    title:stage==="takeoff"?"Startleistung":"Landeleistung"
    modal:true;standardButtons:Dialog.Close
    anchors.centerIn:Overlay.overlay
    width:Math.min(650,Overlay.overlay?Overlay.overlay.width-24:650)
    height:Math.min(780,Overlay.overlay?Overlay.overlay.height-24:780)
    function init(s,options,name,endpointAvailable,elevation,qnh) {
        stage=s;runwayOptions=Array.isArray(options)?options:[];fieldName=name||"";hasEndpoint=endpointAvailable===true
        const m=Reference.stageMass(calculation,s),defaults=input.profile.runwayDefaults||{}
        draft={planKey:input.context.planKey,massKg:m?m.massKg:null,runwayId:"",source:"",conditions:"",distanceBasis:"",
            rollM:"",totalM:"",safetyPct:s==="takeoff"?defaults.takeoffSafety:defaults.landingSafety,declaredSource:"",toraM:"",todaM:"",ldaM:"",
            corrected:false,declaredReviewed:false,elevation:Number.isFinite(elevation)?elevation:"",qnh:Number.isFinite(qnh)?qnh:"",
            oat:"",heading:"",windFrom:"",windSpeed:"",gust:"",surface:0,slope:"",grassPct:defaults.grassRollMinPct,grassEstimate:false}
        errors=[];manual=stageRows.length===0
        open()
    }
    function edit(k,v) {
        const d=Object.assign({},draft);d[k]=v
        if(["toraM","todaM","ldaM","declaredSource"].includes(k))d.declaredReviewed=false
        else if(k!=="corrected"&&k!=="declaredReviewed"){d.corrected=false;if(k==="runwayId")d.declaredReviewed=false}
        draft=d;errors=[]
    }
    function value(k){const v=draft[k];return v===null||v===undefined?"":String(v)}
    readonly property var condition:{
        const n=k=>Runway.number(root.draft[k]),w=Runway.windComponents(n("heading"),n("windFrom"),n("windSpeed"),n("gust"))
        return {height:Runway.pressureAltitude(n("elevation"),n("qnh")),temp:n("oat"),head:w?w.head:NaN,cross:w?w.cross:NaN,
            gustDifferent:!w||n("gust")!==n("windSpeed"),surface:n("surface"),slope:n("slope"),grassPct:n("grassPct"),grassEstimate:draft.grassEstimate===true}
    }
    readonly property var autoDraft:manual?null:Reference.tableDraft(draft,stage,input.profile,calculation,condition,Planning.tableReference)
    function submit(){
        const d=manual?draft:autoDraft?Object.assign({},autoDraft,{corrected:draft.corrected,declaredReviewed:draft.declaredReviewed}):null
        if(!d){errors=["Keine passende Tabellenreferenz für die eingegebenen Bedingungen."];return}
        errors=Reference.validate(d,stage,input.context.planKey,Reference.stageMass(calculation,stage),true)
        if(!errors.length){applyReference(stage,d);close()}
    }
    ScrollView{
        id:scroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:fields.implicitHeight
        ColumnLayout{
            id:fields;width:scroll.availableWidth;spacing:7
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;text:root.fieldName+" · "+(Number.isFinite(root.draft.massKg)?root.draft.massKg.toFixed(1)+" kg":"Masse fehlt")}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";visible:root.draft.planKey!==root.input.context.planKey;text:"Planung geändert – Pistenleistung neu öffnen."}
            ComboBox{
                visible:root.runwayOptions.length>0;Layout.fillWidth:true
                model:root.runwayOptions;textRole:"id";currentIndex:model.findIndex(r=>r.id===root.draft.runwayId)
                onActivated:root.edit("runwayId",model[index].id)
            }
            TextField{visible:!root.runwayOptions.length;Layout.fillWidth:true;placeholderText:"Piste / Richtung";text:root.value("runwayId");onEditingFinished:root.edit("runwayId",text)}
            ComboBox{
                Layout.fillWidth:true;model:root.stageRows.length?["Profiltabelle","Manuell korrigierte Handbuchwerte"]:["Manuell korrigierte Handbuchwerte"]
                currentIndex:root.stageRows.length?(root.manual?1:0):0
                onActivated:{root.manual=!root.stageRows.length||index===1;root.edit("corrected",false)}
            }
            Button{visible:!root.synthetic&&!root.manual;Layout.fillWidth:true;text:"Platzwetter aktualisieren";onClicked:root.requestWeather(root.stage)}
            Repeater{
                model:[["Platzhöhe (m MSL)","elevation"],["QNH (hPa)","qnh"],["OAT (°C)","oat"],["Pistenkurs (° wahr)","heading"],
                    ["Wind aus (° wahr)","windFrom"],["Wind (kt)","windSpeed"],["Böe (kt; ohne Böen = Wind)","gust"],["Neigung (%)","slope"]]
                delegate:RowLayout{
                    required property var modelData
                    visible:!root.manual;Layout.fillWidth:true
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:108;text:root.value(modelData[1]);placeholderText:"—";inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            ComboBox{visible:!root.manual;Layout.fillWidth:true;model:["Belag / Zustand wählen","Trocken Hartbelag","Feste kurze Grasbahn"];currentIndex:Number(root.draft.surface)||0;onActivated:root.edit("surface",index)}
            CheckBox{visible:!root.manual&&root.draft.surface===2&&root.stage==="takeoff";Layout.fillWidth:true;text:"FL95-Grasschätzung für Roll- und Gesamtstrecke";checked:root.draft.grassEstimate===true;onToggled:root.edit("grassEstimate",checked)}
            RowLayout{visible:!root.manual&&root.draft.surface===2&&root.draft.grassEstimate===true;Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Gras-Zuschlag (%)"}
                TextField{Layout.preferredWidth:108;text:root.value("grassPct");onEditingFinished:root.edit("grassPct",text)}}
            Label{visible:!root.manual;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#20676b";font.bold:true
                text:root.autoDraft?"Tabellenwert "+Math.ceil(root.autoDraft.rollM)+" / "+Math.ceil(root.autoDraft.totalM)+" m"+(root.autoDraft.estimateOnly?" · Grasschätzung":""):"Keine passende Tabellenreferenz"}
            Label{visible:!root.manual&&root.autoDraft!==null;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11;text:root.autoDraft?root.autoDraft.source:""}
            Repeater{
                model:[["Handbuchquelle","source"],["Korrigierte Bedingungen","conditions"],["Bezugs-/Hindernishöhe / Konfiguration","distanceBasis"],["Rollstrecke (m)","rollM"],["Gesamtstrecke (m)","totalM"]]
                delegate:ColumnLayout{
                    required property var modelData;visible:root.manual;Layout.fillWidth:true
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.fillWidth:true;text:root.value(modelData[1]);onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Sicherheitszuschlag (%)"}
                TextField{Layout.preferredWidth:108;text:root.value("safetyPct");onEditingFinished:root.edit("safetyPct",text)}}
            CheckBox{Layout.fillWidth:true;text:root.autoDraft&&root.autoDraft.estimateOnly?"Schätzannahme geprüft (kein AFM-Nachweis)":"Bedingungen und Handbuchbezug geprüft";checked:root.draft.corrected===true;onToggled:root.edit("corrected",checked)}
            Label{text:"Verfügbare veröffentlichte Strecken (optional)";font.bold:true;Layout.fillWidth:true;wrapMode:Text.Wrap}
            Repeater{
                model:root.stage==="takeoff"?[["TORA (m)","toraM"],["TODA (m)","todaM"]]:[["LDA (m)","ldaM"]]
                delegate:RowLayout{
                    required property var modelData;Layout.fillWidth:true
                    Label{Layout.fillWidth:true;text:modelData[0]}
                    TextField{Layout.preferredWidth:108;text:root.value(modelData[1]);placeholderText:"—";onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            TextField{Layout.fillWidth:true;placeholderText:"Quelle der veröffentlichten Distanzen";text:root.value("declaredSource");onEditingFinished:root.edit("declaredSource",text)}
            CheckBox{Layout.fillWidth:true;checked:root.draft.declaredReviewed===true;text:"Verfügbare Distanzen geprüft";onToggled:root.edit("declaredReviewed",checked)}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;visible:root.errors.length>0;color:"#ad463b";text:root.errors.join("\n")}
            Button{Layout.fillWidth:true;text:"Pistenleistung übernehmen";enabled:(root.synthetic||root.hasEndpoint)&&root.draft.planKey===root.input.context.planKey;onClicked:root.submit()}
        }
    }
}
