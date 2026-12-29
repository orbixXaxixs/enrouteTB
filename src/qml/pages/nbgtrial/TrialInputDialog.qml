import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
Dialog {
    id:root
    required property var template
    property var snapshot: ({})
    signal intent(var action)
    signal edit(string path,var value)
    title:"Flugdaten"
    property bool advancedOpen:false
    onOpened:{advancedOpen=false;if(scroll.contentItem)scroll.contentItem.contentY=0}
    function navigate(action){if(action.type==="aircraft.select")close();intent(action)}
    modal:true;closePolicy:Popup.CloseOnEscape;standardButtons:Dialog.Close
    anchors.centerIn:Overlay.overlay
    width:Math.min(620,Overlay.overlay ? Overlay.overlay.width-24:620)
    height:Math.min(760,Overlay.overlay ? Overlay.overlay.height-24:760)
    function valueAt(path){
        let o=template
        for(const k of path.split("."))o=o?o[k]:null
        return o===null||o===undefined?"":String(o)
    }
    readonly property var models:[
        {id:"phased",label:"Konstante Flugphasen"},
        ...(template.profile.phaseAllowance?[{id:"allowances",label:"Profil-Pauschalen (FL95)"}]:[]),
        ...(template.profile.planningCurve?[{id:"curve",label:"FL95-Höhenkurve"}]:[]),
        ...(template.profile.nativeCurve?[{id:"nativeCurve",label:"Profil-Höhenkurve"}]:[]),
        {id:"cruiseOnly",label:"Nur Reiseflug"}
    ]
    ScrollView{
        id:scroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:fields.implicitHeight
        ColumnLayout {
            id:fields;width:scroll.availableWidth;spacing:9
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.template.profile.name;font.bold:true;font.pixelSize:17}
            Button{Layout.fillWidth:true;text:"Flugzeug wählen";onClicked:root.navigate({type:"aircraft.select"})}
            ComboBox{Layout.fillWidth:true;visible:root.template.profile.cruiseProfiles.length>1
                model:root.template.profile.cruiseProfiles;textRole:"label"
                currentIndex:root.template.profile.cruiseProfiles.findIndex(p=>p.id===root.template.plan.cruiseProfileId)
                onActivated:root.edit("plan.cruiseProfileId",root.template.profile.cruiseProfiles[index].id)}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#52696a";text:(root.snapshot.selectedCruise&&root.snapshot.selectedCruise.speed&&Number.isFinite(root.snapshot.selectedCruise.speed.kt)?root.snapshot.selectedCruise.speed.kt+" kt TAS":"TAS fehlt")+" · "+(root.snapshot.selectedCruise&&Number.isFinite(root.snapshot.selectedCruise.fuelLph)?root.snapshot.selectedCruise.fuelLph+" l/h":"Verbrauch fehlt")}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Abflug (lokal)"}
                Button{text:root.snapshot.departureLocal||"Zeit wählen";onClicked:root.navigate({type:"departure.open"})}}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Höhenvorgabe für neue Schenkel (ft MSL)";wrapMode:Text.Wrap}
                TextField{Layout.preferredWidth:108;text:Number.isFinite(root.snapshot.altitudeFt)?String(root.snapshot.altitudeFt):"";placeholderText:"—";inputMethodHints:Qt.ImhDigitsOnly
                    onEditingFinished:{const v=Number(text);if(text.trim()&&Number.isFinite(v)&&v>=500&&v<=15000)root.intent({type:"altitude.common",ft:v})}}}
            Button{visible:root.snapshot.legAltitudes&&Object.keys(root.snapshot.legAltitudes).length>0&&Number.isFinite(root.snapshot.altitudeFt);Layout.fillWidth:true;text:"Vorgabe auf alle Schenkel anwenden";onClicked:root.intent({type:"altitude.clearOverrides"})}
            RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.snapshot.windSummary||"Wind nicht bestätigt";font.pixelSize:12}
                Button{text:"Wind";onClicked:root.navigate({type:"native.windEdit"})}}
            Label{text:"Beladung";font.bold:true}
            Repeater{
                model:[["Pilot + vordere Passagiere (kg)","plan.loadsKg.front","front"],["Hinten (kg)","plan.loadsKg.rear","rear"],["Gepäck (kg)","plan.loadsKg.bag","bag"]]
                delegate:RowLayout{
                    required property var modelData
                    visible:root.template.profile.weight.stations.some(s=>s.id===modelData[2]&&s.maxKg!==0)
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:108;text:root.valueAt(modelData[1]);placeholderText:"—";inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            Label{text:"Kraftstoff";font.bold:true}
            Repeater{
                model:root.template.profile.tanks
                delegate:RowLayout{
                    required property var modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:(modelData.id==="tank1"?"Tank 1":"Tank 2")+" ausfliegbar (l)"+(Number.isFinite(modelData.usableCapacityL)?" · max. "+modelData.usableCapacityL:"")}
                    TextField{Layout.preferredWidth:108;text:root.valueAt("plan.fuelUsableL."+modelData.id);placeholderText:"—";inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit("plan.fuelUsableL."+modelData.id,text)}
                }
            }
            Repeater{
                model:[["Rollen/Start (l)","profile.taxiL"],["Landepauschale (l; zusätzlich)","profile.landingAllowanceL"],["Endreserve (min)","plan.fuel.finalReserveMin"],["Zuschlag (%)","plan.fuel.contingencyPct"],["Wartezeit (min)","plan.fuel.holdingMin"]]
                delegate:RowLayout{
                    required property var modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:108;text:root.valueAt(modelData[1]);placeholderText:"—";inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            ComboBox{
                Layout.fillWidth:true;Layout.minimumWidth:0
                model:["Ausweichplanung offen","Keine Ausweichroute geplant","Ausweichroute separat"]
                currentIndex:root.template.plan.fuel.alternateMode==="none"?1:root.template.plan.fuel.alternateMode==="route"?2:0
                onActivated:root.edit("plan.fuel.alternateMode",index===0?null:index===1?"none":"route")
            }
            Label{visible:root.template.plan.fuel.alternateMode==="route";Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Ausweichroute noch nicht integrierbar."}
            ComboBox{
                visible:root.template.profile.tanks.length>1;Layout.fillWidth:true;Layout.minimumWidth:0
                model:["Tankentnahme unbekannt","Tank 1 → Tank 2","Tank 2 → Tank 1"]
                currentIndex:root.template.plan.burnOrder.length===0?0:root.template.plan.burnOrder[0]==="tank1"?1:2
                onActivated:root.edit("plan.burnOrder",index===0?[]:index===1?["tank1","tank2"]:["tank2","tank1"])
            }
            ToolButton{Layout.fillWidth:true;text:root.advancedOpen?"Weitere Einstellungen ausblenden":"Weitere Einstellungen";onClicked:root.advancedOpen=!root.advancedOpen}
            Label{visible:root.advancedOpen;text:"Rechenmodell";font.bold:true}
            ComboBox{
                visible:root.advancedOpen
                Layout.fillWidth:true;Layout.minimumWidth:0;model:root.models;textRole:"label"
                currentIndex:model.findIndex(m=>m.id===root.template.route.mode)
                onActivated:root.edit("route.mode",model[index].id)
            }
            Label{visible:root.template.route.mode==="allowances"&&root.advancedOpen;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#52696a"
                text:root.template.profile.phaseAllowance?"Abflug "+root.valueAt("profile.phaseAllowance.climbMin")+" min · Anflug "+root.valueAt("profile.phaseAllowance.descentMin")+" min · keine berechnete Vertikallinie.":""}
            RowLayout{
                visible:root.advancedOpen&&["curve","nativeCurve"].includes(root.template.route.mode);Layout.fillWidth:true
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"OAT-Rückfallebene (°C)\n"+(Number.isFinite(root.snapshot.effectiveOatC)?(root.snapshot.oatSource||"")+" · falls je Schenkel keine Vorhersage":"Falls keine Temperaturvorhersage vorhanden")}
                TextField{Layout.preferredWidth:108;text:root.valueAt("plan.performanceOatC");placeholderText:Number.isFinite(root.snapshot.effectiveOatC)?String(Number(root.snapshot.effectiveOatC.toFixed(1))):"—";onEditingFinished:root.edit("plan.performanceOatC",text)}
            }
            // Only flight-specific overrides. Aircraft properties are maintained once in the aircraft library.
            CheckBox{id:advanced;text:"Weitere Flugannahmen";visible:root.advancedOpen&&root.template.route.mode!=="allowances";checked:false}
            Repeater{
                model:[["Steiggeschwindigkeit TAS (kt)","profile.climb.speed.kt"],["Steigrate (ft/min)","profile.climb.rateFtMin"],["Steigverbrauch (l/h)","profile.climb.fuelLph"],
                    ["Sinkgeschwindigkeit TAS (kt)","profile.descent.speed.kt"],["Sinkrate (ft/min)","profile.descent.rateFtMin"],["Sinkverbrauch (l/h)","profile.descent.fuelLph"],
                    ["Reserveverbrauch (l/h; optional)","profile.reserveFuelLph"]]
                delegate:RowLayout{
                    required property var modelData
                    visible:advanced.visible&&advanced.checked&&(root.template.route.mode==="phased"||!modelData[1].startsWith("profile.climb")&&!modelData[1].startsWith("profile.descent"))
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:108;text:root.valueAt(modelData[1]);placeholderText:"—";inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            CheckBox{visible:root.template.route.mode==="phased"&&advanced.checked;Layout.fillWidth:true
                text:"Konstante Leistungsannahmen anwendbar";checked:root.template.profile.phaseConditionsReviewed===true
                onToggled:root.edit("profile.phaseConditionsReviewed",checked)}
            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#52696a";text:"Leere Eingaben bleiben unbekannt."}
        }
    }
}
