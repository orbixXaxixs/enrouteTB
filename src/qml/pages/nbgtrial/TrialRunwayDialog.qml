import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RunwayReference.js" as Reference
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
    property string fieldKey:""
    property var loadRunway:null
    property real fieldElevation:NaN
    property var fieldWeather:({})
    signal draftEdited(string key,var draft)
    property var errors:[]
    property bool manual:false
    property bool availableOpen:false
    property bool geometryOpen:false
    title:"Startleistung"
    modal:true
    background:Rectangle{color:"#ffffff";radius:12;border.color:"#d4e0de"}
    // Bound to the usable overlay so the close/apply controls cannot be hidden
    // below the system navigation bar.
    anchors.centerIn:Overlay.overlay
    width:Math.min(540,Overlay.overlay?Overlay.overlay.width-24:540)
    height:Math.min(650,Overlay.overlay?Overlay.overlay.height-64:650)
    function defaultsFor(id){
        const defaults=input.profile.runwayDefaults||{}
        return {runwayId:id||"",source:"",rollM:"",totalM:"",safetyPct:defaults.takeoffSafety,
            declaredSource:"",toraM:"",todaM:"",surface:0,grassPct:defaults.grassRollMinPct,
            manual:stageRows.length===0,submitted:false}
    }
    function init(s,options,name,endpointAvailable,elevation,qnh,weather,saved) {
        stage=s;runwayOptions=Array.isArray(options)?options:[];fieldName=name||"";hasEndpoint=endpointAvailable===true
        fieldElevation=elevation;fieldWeather=Object.assign({},weather||{})
        if(!Number.isFinite(fieldWeather.qnh)&&Number.isFinite(qnh))fieldWeather.qnh=qnh
        const initial=saved||defaultsFor(runwayOptions.length===1?runwayOptions[0].id:"")
        const base=Reference.runwayDraftWithMetadata(initial,runwayOptions.find(r=>r.id===initial.runwayId))
        geometryOpen=false
        manual=base.manual===true;availableOpen=!!(base.toraM||base.todaM)
        draft=Reference.currentTakeoffDraft(base,Reference.stageMass(calculation,s),input.context.planKey,fieldElevation,fieldWeather)
        errors=[];open()
        if(scroll.contentItem)scroll.contentItem.contentY=0
    }
    function updateWeather(w){
        fieldWeather=w||{}
        draft=Reference.currentTakeoffDraft(draft,Reference.stageMass(calculation,stage),input.context.planKey,fieldElevation,fieldWeather)
    }
    function persist(){
        if(fieldKey&&draft)draftEdited(fieldKey,Object.assign({},draft,{manual:manual}))
    }
    function edit(k,v){
        const d=Object.assign({},draft);d[k]=v
        if(k==="qnh")d.manualQnh=true
        if(k==="oat")d.manualOat=true
        if(k==="elevation")d.manualElevation=true
        if(["lengthM","widthM","heading","slope","surface","toraM","todaM","declaredSource","thresholdM","oppositeThresholdM"].includes(k))
            d.autoRunwayFields=Object.assign({},d.autoRunwayFields||{},{[k]:false})
        // Chart metadata and declared distances don't change the FL95
        // estimate. Keep a previously submitted basis when only these change.
        if(!["lengthM","widthM","heading","slope","thresholdM","oppositeThresholdM","toraM","todaM","declaredSource"].includes(k))d.submitted=false
        draft=d;errors=[];persist()
    }
    function selectRunway(id){
        persist()
        const saved=loadRunway?loadRunway(fieldKey,id):null
        const base=Reference.runwayDraftWithMetadata(saved||defaultsFor(id),runwayOptions.find(r=>r.id===id));manual=base.manual===true
        availableOpen=!!(base.toraM||base.todaM)
        draft=Reference.currentTakeoffDraft(base,Reference.stageMass(calculation,stage),input.context.planKey,fieldElevation,fieldWeather)
        persist();errors=[]
    }
    function value(k){const v=draft[k];return v===null||v===undefined?"":k==="qnh"&&Number.isFinite(v)?String(Number(v.toFixed(1))):String(v)}
    readonly property var preparedDraft: input&&calculation?Reference.currentTakeoffDraft(Object.assign({},draft,{manual:manual}),Reference.stageMass(calculation,stage),input.context.planKey,fieldElevation,fieldWeather):null
    readonly property var autoDraft:input&&input.profile&&stage==="takeoff"&&preparedDraft?Reference.simpleTakeoffDraft(preparedDraft,input.profile):null
    function submit(){
        if(!autoDraft){errors=["Grundstrecke und Zuschläge vervollständigen."];return}
        errors=Reference.validate(autoDraft,stage,input.context.planKey,Reference.stageMass(calculation,stage),true)
        if(!errors.length){
            // Preserve raw inputs, not amplified distances (no double grass factor).
            const raw=Object.assign({},preparedDraft,{submitted:true,manualMassKg:preparedDraft.massKg})
            draft=raw;applyReference(stage,fieldKey?raw:autoDraft);close()
        }
    }
    footer:ColumnLayout{
        spacing:4
        Rectangle{
            Layout.fillWidth:true;Layout.leftMargin:12;Layout.rightMargin:12
            implicitHeight:summary.implicitHeight+12;radius:7;color:"#eaf5f3"
            ColumnLayout{
                id:summary;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:2
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;font.pixelSize:11;text:root.autoDraft?"Benötigte Strecken (Schätzung)":"Grundstrecken oder Eingaben fehlen"}
                Label{visible:!!root.autoDraft;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#23686b";font.pixelSize:18;font.bold:true
                    text:root.autoDraft?root.autoDraft.needRollM+" m Roll / "+root.autoDraft.needTotalM+" m Gesamt":""}
            }
        }
        RowLayout{
            Layout.fillWidth:true;Layout.leftMargin:12;Layout.rightMargin:12;spacing:4
            Item{Layout.fillWidth:true}
            Button{text:"Schließen";onClicked:root.close()}
            Button{text:"Übernehmen"
                enabled:(root.synthetic||root.hasEndpoint)&&root.autoDraft!==null&&root.autoDraft.planKey===root.input.context.planKey&&!!root.draft.runwayId
                onClicked:root.submit()}
        }
    }
    ScrollView {
        id:scroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:fields.implicitHeight
        ColumnLayout {
            id:fields;width:scroll.availableWidth;spacing:5
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;text:root.fieldName+" · "+(root.preparedDraft&&Number.isFinite(root.preparedDraft.massKg)?root.preparedDraft.massKg.toFixed(1)+" kg":"Startmasse fehlt – Flugdaten ergänzen")}
            Label{visible:!root.hasEndpoint&&!root.synthetic;Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Start- und Zielplatz wählen."}
            ComboBox{visible:root.runwayOptions.length>0;Layout.fillWidth:true
                model:root.runwayOptions;textRole:"id";currentIndex:model.findIndex(r=>r.id===root.draft.runwayId)
                displayText:currentIndex<0?"Piste wählen":"Piste "+currentText
                onActivated:root.selectRunway(model[index].id)}
            TextField{visible:!root.runwayOptions.length;Layout.fillWidth:true;placeholderText:"Piste / Richtung";text:root.value("runwayId");onTextEdited:root.edit("runwayId",text)}
            ComboBox{visible:root.stageRows.length>0;Layout.fillWidth:true;model:["Grundstrecken aus Profil","Grundstrecken manuell"]
                currentIndex:root.manual?1:0;onActivated:{root.manual=index===1;root.edit("manual",root.manual)}}
            Label{visible:!root.manual;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11
                text:root.draft.weatherStation?"Platzhöhe + METAR "+root.draft.weatherStation+" · "+(root.fieldWeather.station?"":"gespeichert · ")+"Werte abgleichen":"Platzhöhe, QNH und Temperatur eingeben"}
            ToolButton{visible:!root.manual;Layout.fillWidth:true;text:"METAR aktualisieren";onClicked:root.requestWeather(root.stage)}
            ToolButton{visible:!root.manual&&(root.draft.manualQnh===true||root.draft.manualOat===true);Layout.fillWidth:true;text:"QNH / Temperatur aus gespeichertem METAR"
                onClicked:{
                    root.draft=Object.assign({},root.draft,{manualQnh:!Number.isFinite(root.fieldWeather.qnh),manualOat:!Number.isFinite(root.fieldWeather.oat),submitted:false})
                    root.updateWeather(root.fieldWeather);root.persist()
                }}
            Repeater{
                model:root.manual?[["Grund-Rollstrecke (m)","rollM"],["Grundstrecke ü. Hindernis (m)","totalM"]]:
                    [["Platzhöhe (m MSL)","elevation"],["QNH (hPa)","qnh"],["Temperatur (°C)","oat"]]
                delegate:RowLayout{
                    required property var modelData;Layout.fillWidth:true
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;placeholderText:"—";text:root.value(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit(modelData[1],text)}
                }
            }
            TextField{visible:root.manual;Layout.fillWidth:true;placeholderText:"Flughandbuch / Quelle";text:root.value("source");onTextEdited:root.edit("source",text)}
            ComboBox{Layout.fillWidth:true;model:["Belag wählen","Hartbahn","Gras (Zustand prüfen)"];currentIndex:Number(root.draft.surface)||0;onActivated:root.edit("surface",index)}
            RowLayout{visible:root.draft.surface===2;Layout.fillWidth:true;Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Gras-Zuschlag (%)"}
                TextField{Layout.preferredWidth:100;text:root.value("grassPct");inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit("grassPct",text)}}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Sicherheitszuschlag (%)"}
                TextField{Layout.preferredWidth:100;text:root.value("safetyPct");inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit("safetyPct",text)}}
            Label{visible:!!root.autoDraft;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11
                text:root.autoDraft?"Basis "+root.autoDraft.baseRollM+" / "+root.autoDraft.baseTotalM+" m · "+root.autoDraft.conditions:""}
            Label{visible:!root.manual&&!root.autoDraft;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11
                text:"Falls keine passende Profilreferenz vorliegt: Handbuch-Grundstrecken manuell eingeben."}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";font.pixelSize:11
                text:"FL95-Schätzung: Wind, Neigung und andere Korrekturen müssen in der Grundstrecke berücksichtigt sein. Kein Handbuchnachweis."}
            Label{visible:root.draft.restricted===true;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:"Kartendaten: Piste eingeschränkt/gesperrt. Originalangaben prüfen."}
            ToolButton{Layout.fillWidth:true;text:(root.geometryOpen?"Bahndaten ausblenden": "Bahndaten")+
                (root.draft.lengthM?" · "+root.value("lengthM")+" m"+(root.draft.widthM?" × "+root.value("widthM")+" m":""):"")
                onClicked:root.geometryOpen=!root.geometryOpen}
            Repeater{model:root.geometryOpen?[["Bahnlänge (m)","lengthM"],["Breite (m)","widthM"],["Pistenkurs (° wahr)","heading"],["Neigung (%)","slope"],["Versetzte Schwelle (m)","thresholdM"],["Gegenschwelle: Versatz (m)","oppositeThresholdM"]]:[]
                delegate:RowLayout{required property var modelData;Layout.fillWidth:true
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;placeholderText:"—";text:root.value(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit(modelData[1],text)}}}
            ToolButton{Layout.fillWidth:true;text:root.availableOpen?"Verfügbare Strecken ausblenden":"TORA / TODA ergänzen (optional)";onClicked:root.availableOpen=!root.availableOpen}
            Repeater{model:root.availableOpen?[["TORA (m)","toraM"],["TODA (m)","todaM"]]:[]
                delegate:RowLayout{required property var modelData;Layout.fillWidth:true;Label{Layout.fillWidth:true;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;placeholderText:"—";text:root.value(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit(modelData[1],text)}}}
            TextField{visible:root.availableOpen;Layout.fillWidth:true;placeholderText:"Quelle (optional bei manueller Eingabe)";text:root.value("declaredSource");onTextEdited:root.edit("declaredSource",text)}
            Label{visible:root.availableOpen&&Reference.declaredDistances(root.draft,"").conflict;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:"TODA ist kleiner als TORA. Strecken prüfen; kein Vergleich."}
            Label{visible:root.errors.length>0;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:root.errors.join("\n")}
        }
    }
}
