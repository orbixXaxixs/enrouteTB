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
    property var errors:[]
    property bool manual:false
    property bool availableOpen:false
    title:"Startleistung"
    modal:true
    background:Rectangle{color:"#ffffff";radius:12;border.color:"#d4e0de"}
    // Bound to the usable overlay so the close/apply controls cannot be hidden
    // below the system navigation bar.
    anchors.centerIn:Overlay.overlay
    width:Math.min(540,Overlay.overlay?Overlay.overlay.width-24:540)
    height:Math.min(650,Overlay.overlay?Overlay.overlay.height-64:650)
    function init(s,options,name,endpointAvailable,elevation,qnh,weather) {
        stage=s;runwayOptions=Array.isArray(options)?options:[];fieldName=name||"";hasEndpoint=endpointAvailable===true
        const m=Reference.stageMass(calculation,s),defaults=input.profile.runwayDefaults||{},w=weather||{}
        manual=stageRows.length===0;availableOpen=false
        draft={planKey:input.context.planKey,massKg:m?m.massKg:null,runwayId:runwayOptions.length===1?runwayOptions[0].id:"",
            source:"",rollM:"",totalM:"",safetyPct:defaults.takeoffSafety,declaredSource:"",toraM:"",todaM:"",
            elevation:Number.isFinite(elevation)?elevation:"",qnh:Number.isFinite(qnh)?qnh:"",
            oat:Number.isFinite(w.oat)?w.oat:"",surface:0,grassPct:defaults.grassRollMinPct,
            weatherStation:w.station||""}
        errors=[];open()
        if(scroll.contentItem)scroll.contentItem.contentY=0
    }
    function edit(k,v){const d=Object.assign({},draft);d[k]=v;draft=d;errors=[]}
    function value(k){const v=draft[k];return v===null||v===undefined?"":String(v)}
    readonly property var autoDraft:input&&input.profile&&stage==="takeoff"?Reference.simpleTakeoffDraft(Object.assign({},draft,{manual:manual}),input.profile):null
    function submit(){
        if(!autoDraft){errors=["Grundstrecke und Zuschläge vervollständigen."];return}
        errors=Reference.validate(autoDraft,stage,input.context.planKey,Reference.stageMass(calculation,stage),true)
        if(!errors.length){applyReference(stage,autoDraft);close()}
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
                enabled:(root.synthetic||root.hasEndpoint)&&root.draft.planKey===root.input.context.planKey&&root.autoDraft!==null&&!!root.draft.runwayId
                onClicked:root.submit()}
        }
    }
    ScrollView {
        id:scroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:fields.implicitHeight
        ColumnLayout {
            id:fields;width:scroll.availableWidth;spacing:5
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;text:root.fieldName+" · "+(Number.isFinite(root.draft.massKg)?root.draft.massKg.toFixed(1)+" kg":"Startmasse fehlt – Flugdaten ergänzen")}
            Label{visible:!root.hasEndpoint&&!root.synthetic;Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Start- und Zielplatz wählen."}
            Label{visible:root.draft.planKey!==root.input.context.planKey;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#91600d";text:"Planung geändert – Startstrecke neu öffnen."}
            ComboBox{visible:root.runwayOptions.length>0;Layout.fillWidth:true
                model:root.runwayOptions;textRole:"id";currentIndex:model.findIndex(r=>r.id===root.draft.runwayId)
                displayText:currentIndex<0?"Piste wählen":"Piste "+currentText
                onActivated:root.edit("runwayId",model[index].id)}
            TextField{visible:!root.runwayOptions.length;Layout.fillWidth:true;placeholderText:"Piste / Richtung";text:root.value("runwayId");onTextEdited:root.edit("runwayId",text)}
            ComboBox{visible:root.stageRows.length>0;Layout.fillWidth:true;model:["Grundstrecken aus Profil","Grundstrecken manuell"]
                currentIndex:root.manual?1:0;onActivated:root.manual=index===1}
            Label{visible:!root.manual;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11
                text:root.draft.weatherStation?"Platzhöhe + METAR "+root.draft.weatherStation+" · Werte abgleichen":"Platzhöhe, QNH und Temperatur eingeben"}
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
            ComboBox{Layout.fillWidth:true;model:["Belag wählen","Hartbahn","Feste kurze Grasbahn"];currentIndex:Number(root.draft.surface)||0;onActivated:root.edit("surface",index)}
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
            ToolButton{Layout.fillWidth:true;text:root.availableOpen?"Verfügbare Strecken ausblenden":"TORA / TODA ergänzen (optional)";onClicked:root.availableOpen=!root.availableOpen}
            Repeater{model:root.availableOpen?[["TORA (m)","toraM"],["TODA (m)","todaM"]]:[]
                delegate:RowLayout{required property var modelData;Layout.fillWidth:true;Label{Layout.fillWidth:true;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;placeholderText:"—";text:root.value(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onTextEdited:root.edit(modelData[1],text)}}}
            TextField{visible:root.availableOpen;Layout.fillWidth:true;placeholderText:"Quelle der veröffentlichten Distanzen";text:root.value("declaredSource");onTextEdited:root.edit("declaredSource",text)}
            Label{visible:root.errors.length>0;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:root.errors.join("\n")}
        }
    }
}
