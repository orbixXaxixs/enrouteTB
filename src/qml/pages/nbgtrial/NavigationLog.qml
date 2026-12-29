import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ScrollView {
    id:root
    required property var snapshot
    clip:true;contentWidth:availableWidth
    Theme{id:theme}
    function utc(t){return State.finite(t)?new Date(t*1000).toISOString().slice(11,16):"—"}
    ColumnLayout {
        width:root.availableWidth;spacing:6
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Navigationslog · wahre Kurse";font.bold:true;font.pixelSize:18;color:theme.ink}
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"TH = wahrer Steuerkurs (Reise-/Einzelphase). ETA in UTC. Testrechnung.";color:theme.amber;font.pixelSize:12}
        Repeater {
            model:root.snapshot.log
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
                                {k:"Wind aus",v:row.modelData.wind?State.fmt(row.modelData.wind.fromDeg,0,"°")+" / "+State.fmt(row.modelData.wind.speedKt,0,"kt"):"—"},
                                {k:"TC",v:State.fmt(row.modelData.track,0,"°T")},
                                {k:"TH",v:State.fmt(row.modelData.heading,0,"°T")},
                                {k:"GS",v:State.fmt(row.modelData.gs,0,"kt")},
                                {k:"Zeit",v:State.fmt(row.modelData.min,0,"min")},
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
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;visible:root.snapshot.log.length===0;text:"Kein aktuelles Navigationslog. Eingaben oder Route prüfen.";color:theme.amber}
    }
}
