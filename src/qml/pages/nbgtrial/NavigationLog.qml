import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ScrollView {
    id:root
    required property var snapshot
    signal intent(var action)
    clip:true;contentWidth:availableWidth;contentHeight:logBody.implicitHeight
    ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
    Theme{id:theme}
    function utc(t){return State.finite(t)?new Date(t*1000).toISOString().slice(11,16):"—"}
    ColumnLayout {
        id:logBody;width:root.availableWidth;spacing:6
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Navigationslog · wahre Kurse";font.bold:true;font.pixelSize:18;color:theme.ink}
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"TC = wahrer Kurs · TH = wahrer Steuerkurs der Reisephase · ETA UTC · M = manuell je Abschnitt";color:theme.amber;font.pixelSize:12}
        RowLayout{
            visible:root.width>=900;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:4
            Repeater{
                model:["Abschnitt","NM","ft MSL","Wind","TC °T","TH °T","GS kt","min","ETA UTC","Rest l"]
                delegate:Label{
                    required property int index;required property string modelData
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:index===0?2.3:1
                    text:modelData;color:theme.action;font.bold:true;elide:Text.ElideRight;font.pixelSize:12
                }
            }
        }
        Repeater{
            model:root.width>=900?root.snapshot.log:[]
            delegate:Rectangle{
                id:tableRow
                required property int index;required property var modelData
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:34;color:index%2===0?theme.surface:theme.soft;radius:4
                RowLayout{
                    anchors.fill:parent;anchors.margins:4;spacing:4
                    Repeater{
                        model:[tableRow.modelData.name,State.fmt(tableRow.modelData.nm,1,""),State.fmt(tableRow.modelData.altitudeFt,0,""),
                            tableRow.modelData.wind?State.fmt(tableRow.modelData.wind.fromDeg,0,"°")+"/"+State.fmt(tableRow.modelData.wind.speedKt,0,"kt"):"—",
                            State.fmt(tableRow.modelData.track,0,""),State.fmt(tableRow.modelData.heading,0,""),State.fmt(tableRow.modelData.gs,0,""),
                            State.fmt(tableRow.modelData.min,1,""),root.utc(tableRow.modelData.etaUtcSec),State.fmt(tableRow.modelData.fuelRemainingL,1,"")]
                        delegate:Label{required property int index;required property string modelData;Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:index===0?2.3:1;text:modelData;elide:Text.ElideRight;font.pixelSize:12;color:theme.ink}
                    }
                }
            }
        }
        Repeater {
            model:root.width<900?root.snapshot.log:[]
            delegate:Rectangle {
                id:row
                required property int index
                required property var modelData
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:body.implicitHeight+16
                radius:6;color:index%2===0?theme.surface:theme.soft
                ColumnLayout{
                    id:body
                    anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8;spacing:6
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:row.modelData.name;font.bold:true;color:theme.ink}
                    GridLayout {
                        columns:root.width<500?3:5;columnSpacing:5;rowSpacing:6
                        Layout.fillWidth:true;Layout.minimumWidth:0
                        Repeater {
                            model:[
                                {k:"Distanz",v:State.fmt(row.modelData.nm,1,"NM")},
                                {k:"Höhe MSL",v:State.fmt(row.modelData.altitudeFt,0,"ft")},
                                {k:"Wind aus",v:row.modelData.wind?State.fmt(row.modelData.wind.fromDeg,0,"°")+" / "+State.fmt(row.modelData.wind.speedKt,0,"kt")+(row.modelData.wind.source==="Manueller Abschnittswind"?" (M)":""):"—"},
                                {k:"OAT",v:row.modelData.oat?State.fmt(row.modelData.oat.c,1,"°C")+(row.modelData.oat.source==="manual-leg"?" (M)":""):"—"},
                                {k:"TC",v:State.fmt(row.modelData.track,0,"°T")},
                                {k:"TH",v:State.fmt(row.modelData.heading,0,"°T")},
                                {k:"GS",v:State.fmt(row.modelData.gs,0,"kt")},
                                {k:"Zeit",v:State.fmt(row.modelData.min,1,"min")},
                                {k:"ETA UTC",v:root.utc(row.modelData.etaUtcSec)},
                                {k:"Rest",v:State.fmt(row.modelData.fuelRemainingL,1,"l")}
                            ]
                            delegate:ColumnLayout {
                                required property var modelData
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;spacing:1
                                Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.k;color:theme.muted;font.pixelSize:11;elide:Text.ElideRight}
                                Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.v;color:theme.ink;font.bold:true;wrapMode:Text.Wrap;font.pixelSize:12}
                            }
                        }
                    }
                }
            }
        }
        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;visible:root.snapshot.log.length>0&&State.finite(root.snapshot.fuel.afterLandingL)&&State.finite(root.snapshot.log[root.snapshot.log.length-1].fuelRemainingL)&&root.snapshot.fuel.afterLandingL!==root.snapshot.log[root.snapshot.log.length-1].fuelRemainingL;text:"Rest nach Landepauschale: "+State.fmt(root.snapshot.fuel.afterLandingL,1,"l")}
        Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Planungsentwurf / PDF";enabled:!root.snapshot.presentationError&&root.snapshot.log.length>0;onClicked:root.intent({type:"pdf.save"})}
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;visible:root.snapshot.log.length===0;text:"Kein aktuelles Navigationslog. Eingaben oder Route prüfen.";color:theme.amber}
    }
}
