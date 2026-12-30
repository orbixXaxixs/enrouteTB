import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ColumnLayout {
    id:root
    required property var snapshot
    property bool mobile:false
    signal intent(var action)
    spacing:6
    Theme{id:theme}
    RowLayout{
        Layout.fillWidth:true
        Label{Layout.fillWidth:true;text:"Wegpunkte";font.pixelSize:18;font.bold:true;color:theme.ink}
        ToolButton{visible:!!root.snapshot.canUndo;text:"↶";Accessible.name:"Route rückgängig";onClicked:root.intent({type:"route.undo"})}
    }
    Button{Layout.fillWidth:true;visible:root.snapshot.waypoints.length>0;text:"Nur Route zurücksetzen";onClicked:root.intent({type:"route.reset"})}
    Label{visible:root.snapshot.waypoints.length===0;Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Start und Ziel über Wegpunkt suchen hinzufügen.";color:theme.muted}
    Repeater {
        model:root.snapshot.waypoints
        delegate:Rectangle {
            id:row
            required property int index;required property var modelData
            Layout.fillWidth:true;implicitHeight:Math.max(52,body.implicitHeight+10)
            color:row.index===root.snapshot.selectedLeg+1?theme.soft:theme.surface;radius:5
            RowLayout {
                id:body;anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;anchors.margins:4;spacing:5
                Rectangle{implicitWidth:26;implicitHeight:26;radius:13;color:"white";border.width:2;border.color:theme.route
                    Label{anchors.centerIn:parent;text:row.index===0?"A":row.index===root.snapshot.waypoints.length-1?"B":String(row.index);font.bold:true;color:theme.route}}
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:2
                    TapHandler{onTapped:root.intent({type:"route.selectLeg",index:Math.max(0,row.index-1),focus:true})}
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:row.modelData.name;color:theme.ink;font.bold:true;font.pixelSize:14}
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
                        readonly property var leg:row.index>0?root.snapshot.log[row.index-1]:null
                        text:row.index===0?"Start":(row.index===root.snapshot.waypoints.length-1?"Ziel · ":"")+(leg?State.fmt(leg.nm,1,"NM")+" · "+State.fmt(leg.min,0,"min")+" · ":"")+State.fmt(State.legHeight(root.snapshot,row.index-1),0,"ft")}
                }
                ToolButton{visible:row.index>0;text:"↑";Accessible.name:"Wegpunkt nach oben";Layout.preferredWidth:38;onClicked:root.intent({type:"route.reorder",index:row.index,to:row.index-1})}
                ToolButton{text:"×";Accessible.name:"Wegpunkt entfernen";Layout.preferredWidth:38;onClicked:root.intent({type:"route.remove",index:row.index})}
            }
        }
    }
}
