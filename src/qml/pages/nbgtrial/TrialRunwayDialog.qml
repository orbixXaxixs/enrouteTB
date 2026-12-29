import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "RunwayReference.js" as Reference
Dialog {
    id: root
    required property var input
    required property var calculation
    property string stage: "takeoff"
    property bool synthetic: true
    property var runwayOptions: []
    property var profileRows: []
    readonly property var stageRows: profileRows.filter(r=>r.stage===stage)
    property string fieldName: ""
    property bool hasEndpoint: false
    signal requestWeather(string stage)
    property var draft: ({})
    property var errors: []
    signal applyReference(string stage,var draft)
    title:stage==="takeoff"?"Startstrecke · geprüfte Referenz":"Landestrecke · geprüfte Referenz"
    modal:true;standardButtons:Dialog.Close
    anchors.centerIn:Overlay.overlay
    width:Math.min(650,Overlay.overlay ? Overlay.overlay.width-24:650)
    height:Math.min(780,Overlay.overlay ? Overlay.overlay.height-24:780)
    function init(s,options,name,endpointAvailable) {
        stage=s;runwayOptions=Array.isArray(options)?options:[];fieldName=name||"";hasEndpoint=endpointAvailable===true
        let m=Reference.stageMass(calculation,s)
        draft={planKey:input.context.planKey,massKg:m?m.massKg:null,runwayId:"",source:"",conditions:"",distanceBasis:"",
            rollM:"",totalM:"",safetyPct:"",declaredSource:"",toraM:"",todaM:"",ldaM:"",corrected:false,declaredReviewed:false}
        errors=[]
        open()
    }
    function edit(k,v) {
        let d=Object.assign({},draft)
        d[k]=v
        if(k!=="corrected"&&k!=="declaredReviewed"){d.corrected=false;d.declaredReviewed=false}
        draft=d;errors=[]
    }
    function value(k){let v=draft[k];return v===null||v===undefined?"":String(v)}
    ScrollView{
        id:scroll
        anchors.fill:parent;clip:true;contentWidth:availableWidth
        ColumnLayout{
            width:scroll.availableWidth;spacing:7
            Label{visible:!root.synthetic;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;font.bold:true;text:root.fieldName}
            Button{visible:!root.synthetic;enabled:root.draft.planKey===root.input.context.planKey&&root.hasEndpoint;Layout.fillWidth:true;Layout.minimumWidth:0;text:"Flugplatzwetter abrufen";onClicked:root.requestWeather(root.stage)}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:"#ad463b";visible:root.draft.planKey!==root.input.context.planKey;text:"Planung wurde geändert. Dialog schließen und Referenz neu öffnen."}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;font.bold:true
                text:"Masse für Referenz: "+(Number.isFinite(root.draft.massKg)?root.draft.massKg.toFixed(2)+" kg":"nicht verfügbar")}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap
                text:"Nur bereits mit Flughandbuch für diese Masse, Piste, Wetter und Oberfläche korrigierte Werte eingeben. Keine automatische Handbuchinterpolation."}
            Button{visible:root.synthetic;Layout.fillWidth:true;Layout.minimumWidth:0;text:"Synthetische Beispielwerte laden (nicht bestätigt)"
                onClicked:{root.draft=Reference.syntheticDraft(root.stage,root.input.context.planKey,Reference.stageMass(root.calculation,root.stage));root.errors=[]}}
            Label{visible:root.stageRows.length>0;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;font.bold:true
                text:"Profil-Leistungstabelle (nur Referenz, nicht korrigiert)"}
            ComboBox{
                id:profileRow
                visible:root.stageRows.length>0;Layout.fillWidth:true;Layout.minimumWidth:0
                model:root.stageRows.map(r=>r.mass+" kg · "+r.height+" m Druckhöhe · "+r.temp+" °C")
            }
            Label{visible:root.stageRows.length>0&&profileRow.currentIndex>=0;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap
                text:{
                    const r=root.stageRows[profileRow.currentIndex]
                    return r?"Roll "+r.roll+" m · Gesamt "+r.total+" m · Gegenwind "+r.head+" kt · "+(r.surface===1?"Hartbelag":"Gras")+" · Neigung "+r.slope+" % · "+r.source:""
                }}
            Label{visible:root.runwayOptions.length>0;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Pisten aus installierter Karte · keine erklärten Distanzen automatisch übernehmen"}
            ComboBox{
                visible:root.runwayOptions.length>0;Layout.fillWidth:true;Layout.minimumWidth:0
                model:root.runwayOptions;textRole:"id";currentIndex:model.findIndex(r=>r.id===root.draft.runwayId)
                onActivated:root.edit("runwayId",model[index].id)
            }
            Repeater{
                model:[["Piste / Richtung","runwayId"],["Handbuchquelle / Ausgabe","source"],
                    ["Bedingungen (Höhe, Temperatur, Wind, Oberfläche, Neigung usw.)","conditions"],
                    ["Bezugs-/Hindernishöhe und Konfiguration","distanceBasis"],
                    ["Rollstrecke bereits korrigiert (m)","rollM"],["Gesamtstrecke bereits korrigiert (m)","totalM"],
                    ["Zusätzlicher Sicherheitszuschlag (%)","safetyPct"],["Quelle der erklärten Pistenstrecken","declaredSource"]]
                delegate:ColumnLayout{
                    required property var modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.fillWidth:true;Layout.minimumWidth:0;text:root.value(modelData[1]);onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            Repeater{
                model:root.stage==="takeoff"?[["TORA (m)","toraM"],["TODA (m)","todaM"]]:[["LDA (m)","ldaM"]]
                delegate:RowLayout{
                    required property var modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData[0]}
                    TextField{Layout.preferredWidth:120;text:root.value(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            CheckBox{Layout.fillWidth:true;Layout.minimumWidth:0;checked:root.draft.corrected===true
                text:"Handbuchwerte und Anwendbarkeit geprüft";onToggled:root.edit("corrected",checked)}
            CheckBox{Layout.fillWidth:true;Layout.minimumWidth:0;checked:root.draft.declaredReviewed===true
                text:"Erklärte Strecken und Quelle geprüft";onToggled:root.edit("declaredReviewed",checked)}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;visible:root.errors.length>0;color:"#ad463b";text:root.errors.join("\n")}
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Geprüfte Referenz vergleichen"
                enabled:(root.synthetic||root.hasEndpoint)&&root.draft.planKey===root.input.context.planKey
                onClicked:{
                    root.errors=Reference.validate(root.draft,root.stage,root.input.context.planKey,Reference.stageMass(root.calculation,root.stage))
                    if(!root.errors.length){root.applyReference(root.stage,root.draft);root.close()}
                }}
        }
    }
}
