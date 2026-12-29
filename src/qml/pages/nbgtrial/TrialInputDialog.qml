import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
Dialog {
    id: root
    required property var template
    signal edit(string path,var value)
    title:root.template.demoOnly===false?"Flugdaten · Testentwurf":"Flugdaten · synthetischer Test"
    modal:true;standardButtons:Dialog.Close
    anchors.centerIn:Overlay.overlay
    width:Math.min(660,Overlay.overlay ? Overlay.overlay.width-24:660)
    height:Math.min(760,Overlay.overlay ? Overlay.overlay.height-24:760)
    function valueAt(path){
        let o=template
        for(const k of path.split("."))o=o?o[k]:null
        return o===null||o===undefined?"":String(o)
    }
    ScrollView{
        id: scroll
        anchors.fill:parent;clip:true;contentWidth:availableWidth
        ColumnLayout{
            width:scroll.availableWidth;spacing:7
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:root.template.demoOnly===false?"Eingaben gelten nur für diesen lokalen Testentwurf. Das aktive Flugzeugprofil bleibt unverändert.":"Die Testdaten entsprechen keinem realen Flugzeug.";font.bold:true}
            ComboBox{
                Layout.fillWidth:true;Layout.minimumWidth:0;model:["Vollständige Flugphasen (Test)","Nur Reisezeit-Schätzung"]
                currentIndex:root.template.route.mode==="phased"?0:1
                onActivated:root.edit("route.mode",index===0?"phased":"cruiseOnly")
            }
            Label{text:"Reiseleistungsprofil";font.bold:true}
            ComboBox{
                id:cruise
                Layout.fillWidth:true;Layout.minimumWidth:0;model:root.template.profile.cruiseProfiles||[];textRole:"label"
                currentIndex:model.findIndex(p=>p.id===root.template.plan.cruiseProfileId)
                onActivated:root.edit("plan.cruiseProfileId",model[index].id)
            }
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap
                text:cruise.currentIndex>=0?root.valueAt("profile.cruiseProfiles."+cruise.currentIndex+".speed.kt")+" kt TAS · "+
                    root.valueAt("profile.cruiseProfiles."+cruise.currentIndex+".fuelLph")+" l/h":"Reiseleistungsprofil wählen"}
            Label{text:"Flugdaten und Beladung";font.bold:true}
            Repeater{
                model:[["Vorne (kg)","plan.loadsKg.front"],["Hinten (kg)","plan.loadsKg.rear"],["Gepäck (kg)","plan.loadsKg.bag"],
                    ["Tank 1 ausfliegbar (l)","plan.fuelUsableL.tank1"],["Tank 2 ausfliegbar (l)","plan.fuelUsableL.tank2"],
                    ["Endreserve (min)","plan.fuel.finalReserveMin"],["Zuschlag (%)","plan.fuel.contingencyPct"],
                    ["Holding (min)","plan.fuel.holdingMin"]]
                delegate:RowLayout{
                    required property var modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    visible:modelData[1]!=="plan.fuelUsableL.tank2"||root.template.profile.tanks.some(t=>t.id==="tank2")
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;text:root.valueAt(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            Label{text:"Ausweichplanung";font.bold:true}
            ComboBox{
                Layout.fillWidth:true;Layout.minimumWidth:0
                model:["Nicht festgelegt","Ohne Ausweichroute (bewusst)","Ausweichroute separat erforderlich"]
                currentIndex:root.template.plan.fuel.alternateMode==="none"?1:root.template.plan.fuel.alternateMode==="route"?2:0
                onActivated:root.edit("plan.fuel.alternateMode",index===0?null:index===1?"none":"route")
            }
            Label{visible:root.template.plan.fuel.alternateMode==="route";Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap
                text:"Die Ausweichroute muss separat übergeben werden; Gesamtbedarf bleibt bis dahin offen."}
            Label{visible:root.template.profile.tanks.length>1;text:"Tankentnahmereihenfolge";font.bold:true}
            ComboBox{
                visible:root.template.profile.tanks.length>1;Layout.fillWidth:true;Layout.minimumWidth:0
                model:["Unbekannt (keine Schwerpunktprognose)","Tank 1, dann Tank 2","Tank 2, dann Tank 1"]
                currentIndex:root.template.plan.burnOrder.length===0?0:root.template.plan.burnOrder[0]==="tank1"?1:2
                onActivated:root.edit("plan.burnOrder",index===0?[]:index===1?["tank1","tank2"]:["tank2","tank1"])
            }
            Label{text:"Wind";font.bold:true}
            ComboBox{
                Layout.fillWidth:true;Layout.minimumWidth:0
                model:["Nicht bestätigt","Manuell (° wahr / kt)","Windstille bewusst annehmen","Vorhandener Wettercache"]
                currentIndex:["none","manual","stillAir","forecast"].indexOf(root.template.wind.mode)
                onActivated:root.edit("wind.mode",["none","manual","stillAir","forecast"][index])
            }
            RowLayout{
                visible:root.template.wind.mode==="manual";Layout.fillWidth:true;Layout.minimumWidth:0
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Wind aus (° wahr)"}
                TextField{Layout.fillWidth:true;Layout.minimumWidth:0;text:root.valueAt("wind.manual.fromDeg");onEditingFinished:root.edit("wind.manual.fromDeg",text)}
                Label{text:"kt"}
                TextField{Layout.fillWidth:true;Layout.minimumWidth:0;text:root.valueAt("wind.manual.speedKt");onEditingFinished:root.edit("wind.manual.speedKt",text)}
            }
            CheckBox{id:advanced;text:"Profil-Grundwerte (einmalig / Test)";checked:false}
            Repeater{
                model:root.template.profile.cruiseProfiles||[]
                delegate:ColumnLayout{
                    id:setting
                    required property var modelData
                    required property int index
                    visible:advanced.checked;Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{text:setting.modelData.label;font.bold:true}
                    Repeater{
                        model:[["TAS (kt)","speed.kt"],["Verbrauch (l/h)","fuelLph"],["Datenquelle","source"]]
                        delegate:RowLayout{
                            required property var modelData
                            Layout.fillWidth:true;Layout.minimumWidth:0
                            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                            TextField{Layout.preferredWidth:modelData[1]==="source"?180:100
                                text:root.valueAt("profile.cruiseProfiles."+setting.index+"."+modelData[1])
                                onEditingFinished:root.edit("profile.cruiseProfiles."+setting.index+"."+modelData[1],text)}
                        }
                    }
                    CheckBox{
                        Layout.fillWidth:true;Layout.minimumWidth:0;text:"Leistungsprofil mit Unterlagen abgeglichen"
                        checked:setting.modelData.reviewed===true
                        enabled:!!setting.modelData.source&&Number.isFinite(setting.modelData.speed.kt)&&setting.modelData.speed.kt>0&&Number.isFinite(setting.modelData.fuelLph)&&setting.modelData.fuelLph>0
                        onToggled:root.edit("profile.cruiseProfiles."+setting.index+".reviewed",checked)
                    }
                }
            }
            Repeater{
                model:[["Steiggeschwindigkeit TAS (kt)","profile.climb.speed.kt"],["Steigrate (ft/min)","profile.climb.rateFtMin"],["Steigverbrauch (l/h)","profile.climb.fuelLph"],
                    ["Sinkgeschwindigkeit TAS (kt)","profile.descent.speed.kt"],["Sinkrate (ft/min)","profile.descent.rateFtMin"],["Sinkverbrauch (l/h)","profile.descent.fuelLph"],
                    ["Roll-/Startpauschale (l)","profile.taxiL"],["Landepauschale (l)","profile.landingAllowanceL"],["Reserveverbrauch (l/h)","profile.reserveFuelLph"],
                    ["Dokumentierte Planungshöhengrenze (ft MSL, optional)","profile.maxPlanningAltitudeFtMSL"],["Startplatzhöhe (ft MSL)","route.departureElevationFtMSL"],["Zielplatzhöhe (ft MSL)","route.arrivalElevationFtMSL"]]
                delegate:RowLayout{
                    required property var modelData
                    visible:advanced.checked;Layout.fillWidth:true;Layout.minimumWidth:0
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData[0]}
                    TextField{Layout.preferredWidth:100;text:root.valueAt(modelData[1]);inputMethodHints:Qt.ImhFormattedNumbersOnly;onEditingFinished:root.edit(modelData[1],text)}
                }
            }
            CheckBox{visible:advanced.checked;Layout.fillWidth:true;Layout.minimumWidth:0
                text:"Konstante Steig-/Sinkwerte für den Plan anwendbar";checked:root.template.profile.phaseConditionsReviewed===true
                onToggled:root.edit("profile.phaseConditionsReviewed",checked)}
            CheckBox{visible:advanced.checked;Layout.fillWidth:true;Layout.minimumWidth:0
                text:"Leermasse enthält nicht ausfliegbaren Kraftstoff";checked:root.template.profile.weight.emptyIncludesUnusable===true
                onToggled:root.edit("profile.weight.emptyIncludesUnusable",checked)}
        }
    }
}
