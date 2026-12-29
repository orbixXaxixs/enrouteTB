import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
GridLayout {
    id:root
    required property var snapshot
    property bool mobile:false
    signal intent(var action)
    columns:1;rowSpacing:7
    Theme{id:theme}
    Label{
        Layout.row:0;Layout.fillWidth:true;Layout.minimumWidth:0
        text:root.mobile?"Route bearbeiten":"Flugdetails";font.pixelSize:18;font.bold:true;color:theme.ink
    }
    ColumnLayout{
        Layout.row:root.mobile?2:1;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:5
        RowLayout{
            Layout.fillWidth:true;Layout.minimumWidth:0
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:root.snapshot.aircraft;color:theme.action;font.bold:true;font.pixelSize:12}
            ToolButton{text:"Wechseln";font.pixelSize:11;onClicked:root.intent({type:"aircraft.select"})}
        }
        ComboBox {
            Layout.fillWidth:true;Layout.minimumWidth:0
            visible:root.snapshot.cruiseProfiles&&root.snapshot.cruiseProfiles.length>0
            model:root.snapshot.cruiseProfiles||[];textRole:"label"
            currentIndex:model.findIndex(p=>root.snapshot.selectedCruise&&p.id===root.snapshot.selectedCruise.id)
            onActivated:root.intent({type:"input.set",path:"plan.cruiseProfileId",value:model[index].id})
        }
        Label{
            Layout.fillWidth:true;Layout.minimumWidth:0;visible:!!root.snapshot.selectedCruise;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
            text:root.snapshot.selectedCruise?State.fmt(root.snapshot.selectedCruise.speed?root.snapshot.selectedCruise.speed.kt:null,0,"kt")+" TAS · "+
                State.fmt(root.snapshot.selectedCruise.fuelLph,1,"l/h"):""
        }
        GridLayout{
            columns:2;columnSpacing:4;rowSpacing:3;Layout.fillWidth:true;Layout.minimumWidth:0
            ColumnLayout{
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Abflug (lokal)";font.pixelSize:11;color:theme.muted}
                Button{
                    Layout.fillWidth:true;Layout.minimumWidth:0;font.pixelSize:11
                    text:root.snapshot.departureLocal||"Zeit wählen";onClicked:root.intent({type:"departure.open"})
                }
            }
            ColumnLayout{
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Reisehöhe (ft MSL)";font.pixelSize:11;color:theme.muted}
                SpinBox{
                    Layout.fillWidth:true;Layout.minimumWidth:0;from:root.snapshot.readOnlyRoute?500:0;to:15000;stepSize:100
                    value:State.finite(root.snapshot.altitudeFt)?root.snapshot.altitudeFt:0
                    editable:true;onValueModified:root.intent({type:"altitude.common",ft:value})
                }
            }
        }
        RowLayout{
            Layout.fillWidth:true;Layout.minimumWidth:0
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:root.snapshot.windSummary||"Wind nicht bestätigt";color:theme.muted;font.pixelSize:11}
            Button{text:"Wind";onClicked:root.intent({type:"native.windEdit"})}
        }
        Button{
            visible:Object.keys(root.snapshot.legAltitudes).length>0
            Layout.fillWidth:true;Layout.minimumWidth:0;text:"Gleiche Höhe für alle Abschnitte";font.pixelSize:11
            onClicked:root.intent({type:"altitude.clearOverrides"})
        }
    }
    ColumnLayout{
        Layout.row:root.mobile?1:2;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
        Label{
            Layout.fillWidth:true;Layout.minimumWidth:0
            text:"Wegpunkte · Griff zum Sortieren";font.bold:true;color:theme.muted;font.pixelSize:11
        }
        Repeater{
            model:root.snapshot.waypoints
            delegate:Rectangle{
                id:row
                required property int index
                required property var modelData
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:52
                radius:5;color:row.index===root.snapshot.selectedLeg+1?theme.soft:theme.surface
                RowLayout{
                    anchors.fill:parent;anchors.margins:4;spacing:3
                    Rectangle{
                        Layout.preferredWidth:24;Layout.preferredHeight:24;radius:12;color:"white";border.color:theme.route;border.width:2
                        Label{anchors.centerIn:parent;color:theme.route;font.bold:true;font.pixelSize:11;text:row.index===0?"A":row.index===root.snapshot.waypoints.length-1?"B":row.index}
                    }
                    ColumnLayout{
                        Layout.fillWidth:true;Layout.minimumWidth:0;spacing:1
                        TapHandler{onTapped:root.intent({type:"route.selectLeg",index:Math.max(0,row.index-1),focus:true})}
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:row.modelData.name;font.bold:true;color:theme.ink;elide:Text.ElideRight;font.pixelSize:13}
                        Label{
                            Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;color:theme.muted;font.pixelSize:10
                            readonly property var leg:row.index>0&&root.snapshot.log.length>=row.index?root.snapshot.log[row.index-1]:null
                            text:row.index===0?"Start":(row.index===root.snapshot.waypoints.length-1?"Ziel · ":"")+
                                (leg?State.fmt(leg.nm,1,"NM")+" · "+State.fmt(leg.min,0,"min")+" · ":"")+State.fmt(State.legHeight(root.snapshot,row.index-1),0,"ft")
                        }
                    }
                    ToolButton{
                        text:"≡";font.pixelSize:16;Accessible.name:"Wegpunkt verschieben"
                        Layout.preferredWidth:31
                        MouseArea{
                            anchors.fill:parent;preventStealing:true
                            property real startY:0
                            property string routeKey:""
                            onPressed:function(mouse){startY=mapToItem(root,mouse.x,mouse.y).y;routeKey=root.snapshot.routeKey||""}
                            onReleased:function(mouse){
                                if(routeKey!==(root.snapshot.routeKey||""))return
                                const target=Math.max(0,Math.min(root.snapshot.waypoints.length-1,row.index+
                                    Math.round((mapToItem(root,mouse.x,mouse.y).y-startY)/(row.height+3))))
                                if(target!==row.index)root.intent({type:"route.reorder",index:row.index,to:target})
                            }
                        }
                    }
                    ToolButton{text:"×";font.pixelSize:13;Layout.preferredWidth:29;Accessible.name:"Wegpunkt entfernen";onClicked:root.intent({type:"route.remove",index:row.index})}
                }
            }
        }
        Label{visible:root.snapshot.waypoints.length===0;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Start- und Zielpunkt über Wegpunktsuche hinzufügen.";color:theme.muted}
    }
    ColumnLayout{
        Layout.row:3;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:4
        RowLayout{
            Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;text:"+ Wegpunkt";font.pixelSize:12;onClicked:root.intent({type:"route.search"})}
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;text:"Streckenprofil";font.pixelSize:12;onClicked:root.intent({type:"profile.show"})}
        }
        RowLayout{
            Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;text:"Briefing prüfen";font.pixelSize:12;onClicked:root.intent({type:"section.briefing"})}
            Button{visible:!!root.snapshot.canUndo;text:"↶";Accessible.name:"Letzte Routeänderung rückgängig";onClicked:root.intent({type:"route.undo"})}
        }
        Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Flugdaten / Leistungswerte prüfen";font.pixelSize:11;onClicked:root.intent({type:"input.open"})}
        Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Route verwalten / Bibliothek";font.pixelSize:11;onClicked:root.intent({type:"native.routeEdit"})}
        Label{visible:!!root.snapshot.notice;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;font.pixelSize:11;color:theme.amber;text:root.snapshot.notice||""}
    }
}
