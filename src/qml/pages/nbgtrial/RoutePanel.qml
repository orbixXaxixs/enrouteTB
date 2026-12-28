import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ColumnLayout {
    id: root
    required property var snapshot
    signal intent(var action)
    spacing: 8
    Theme { id: theme }
    Label { text: "Flugdetails"; font.pixelSize: 19; font.bold: true; color: theme.ink }
    Label { text: root.snapshot.aircraft; color: theme.action; font.bold: true }
    ComboBox {
        Layout.fillWidth:true
        visible:root.snapshot.cruiseProfiles&&root.snapshot.cruiseProfiles.length>0
        model:root.snapshot.cruiseProfiles||[];textRole:"label"
        currentIndex:model.findIndex(p=>root.snapshot.selectedCruise&&p.id===root.snapshot.selectedCruise.id)
        onActivated:root.intent({type:"input.set",path:"plan.cruiseProfileId",value:model[index].id})
    }
    Label{
        Layout.fillWidth:true;visible:!!root.snapshot.selectedCruise;wrapMode:Text.Wrap;color:theme.muted
        text:root.snapshot.selectedCruise?State.fmt(root.snapshot.selectedCruise.speed?root.snapshot.selectedCruise.speed.kt:null,0,"kt")+" TAS · "+
            State.fmt(root.snapshot.selectedCruise.fuelLph,1,"l/h"):""
    }
    RowLayout {
        Layout.fillWidth: true
        ColumnLayout {
            Layout.fillWidth: true
            Label { text: root.snapshot.readOnlyRoute?"Abflug (aus Enroute)":"Abflug (lokal)"; font.pixelSize: 12; color: theme.muted }
            TextField {
                Layout.fillWidth: true; text: root.snapshot.departureLocal
                inputMask: root.snapshot.readOnlyRoute?"":"00:00"; readOnly:!!root.snapshot.readOnlyRoute; selectByMouse: true
                onEditingFinished: root.intent({type:"departure.change",local:text})
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Label { text: "Reisehöhe (ft MSL)"; font.pixelSize: 12; color: theme.muted }
            SpinBox {
                Layout.fillWidth: true; from:0; to:10000; stepSize:100
                value: State.finite(root.snapshot.altitudeFt)?root.snapshot.altitudeFt:0
                editable:true; onValueModified: root.intent({type:"altitude.common",ft:value})
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true; text: root.snapshot.windSummary||"Wind nicht bestätigt"
            color: theme.muted; wrapMode: Text.Wrap
        }
        Button {
            text:root.snapshot.readOnlyRoute?"Route & Wind":"Testabruf"; enabled: root.snapshot.wind.requestId===null
            onClicked: root.intent({type:root.snapshot.readOnlyRoute?"native.routeEdit":"wind.request"})
        }
    }
    Label { text:"Wegpunkte"; font.bold:true; color:theme.ink; font.pixelSize:16 }
    Repeater {
        model: root.snapshot.waypoints
        delegate: Rectangle {
            id: row
            required property int index
            required property var modelData
            Layout.fillWidth: true; Layout.preferredHeight: 66
            radius:6; color: index===root.snapshot.selectedLeg+1 ? theme.soft : theme.background
            RowLayout {
                anchors.fill: parent; anchors.margins: 6; spacing: 5
                Rectangle {
                    Layout.preferredWidth: 29; Layout.preferredHeight:29; radius:15
                    color:theme.surface; border.color:theme.route; border.width:2
                    Label {
                        anchors.centerIn:parent; color:theme.route; font.bold:true
                        text: row.index===0 ? "A" : row.index===root.snapshot.waypoints.length-1 ? "B" : row.index
                    }
                }
                ColumnLayout {
                    Layout.fillWidth:true; spacing:1
                    Label { Layout.fillWidth:true; elide:Text.ElideRight; text:row.modelData.name; font.bold:true; color:theme.ink }
                    Label {
                        Layout.fillWidth:true; elide:Text.ElideRight; color:theme.muted; font.pixelSize:11
                        text: row.index===0 ? "Start" : row.index===root.snapshot.waypoints.length-1 ? "Ziel" :
                            "Abschnittshöhe: "+State.fmt(State.legHeight(root.snapshot,row.index-1),0,"ft")
                    }
                }
                ToolButton { text:"↑"; Accessible.name:"Wegpunkt nach oben"; visible:!root.snapshot.readOnlyRoute&&row.index>1&&row.index<root.snapshot.waypoints.length-1;
                    onClicked:root.intent({type:"route.reorder",index:row.index,to:row.index-1}) }
                ToolButton { text:"↓"; Accessible.name:"Wegpunkt nach unten"; visible:!root.snapshot.readOnlyRoute&&row.index>0&&row.index<root.snapshot.waypoints.length-2;
                    onClicked:root.intent({type:"route.reorder",index:row.index,to:row.index+1}) }
                ToolButton { text:"×"; Accessible.name:"Zwischenpunkt entfernen"; visible:!root.snapshot.readOnlyRoute&&row.index>0&&row.index<root.snapshot.waypoints.length-1;
                    onClicked:root.intent({type:"route.remove",index:row.index}) }
            }
            // Touch-safe accessible selection, reorder buttons above; list
            // drag-and-drop is reserved for the real adapter integration.
        }
    }
    Button {
        Layout.fillWidth:true; text:root.snapshot.readOnlyRoute?"Route in Enroute bearbeiten":"+ Zwischenpunkt (Demo)"
        enabled:root.snapshot.readOnlyRoute||root.snapshot.waypoints.length>=2
        onClicked: {
            if(root.snapshot.readOnlyRoute){root.intent({type:"native.routeEdit"});return}
            let i=root.snapshot.selectedLeg, a=root.snapshot.waypoints[i], b=root.snapshot.waypoints[i+1]
            root.intent({type:"route.insert",index:i,x:(a.x+b.x)/2,y:(a.y+b.y)/2})
        }
    }
    Label {
        Layout.fillWidth:true; wrapMode:Text.Wrap; color:theme.muted; font.pixelSize:12
        text:root.snapshot.readOnlyRoute?"Route über Enroute bearbeiten. Profilabschnitt ziehen, um die Test-Entwurfshöhe anzupassen.":"Kartenlinie ziehen, um einen Zwischenpunkt zu setzen. Profilabschnitt ziehen, um die Entwurfshöhe anzupassen."
    }
}
