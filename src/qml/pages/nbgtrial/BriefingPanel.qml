import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
ColumnLayout {
    id:root
    required property var snapshot
    signal intent(var action)
    property int filter:0
    Theme{id:theme}
    Label { text:"Streckenbriefing";font.bold:true;font.pixelSize:19;color:theme.ink }
    Label {
        Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;font.bold:true
        text:root.snapshot.issues.length+" Hinweise · keine Freigabe"
    }
    TabBar {
        Layout.fillWidth:true
        currentIndex:root.filter
        onCurrentIndexChanged:root.filter=currentIndex
        Repeater{model:["Hinweise","Wetter","NOTAM","Plätze"];TabButton{required property string modelData;width:root.width/4;leftPadding:0;rightPadding:0;text:modelData;font.pixelSize:11}}
    }
    ColumnLayout {
        visible:root.filter===0;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:7
        Repeater {
            model:root.snapshot.issues
            delegate:Rectangle {
                id:card
                required property var modelData
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:issueBody.implicitHeight+18
                radius:6;color:root.snapshot.selectedIssue===modelData.id?theme.amberBackground:theme.background
                border.color:root.snapshot.selectedIssue===modelData.id?"#d3a24b":theme.border
                ColumnLayout {
                    id:issueBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:9
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.modelData.category+" · Prüfen";color:theme.amber;font.bold:true;font.pixelSize:11}
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.modelData.text;font.bold:true;color:theme.ink}
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.modelData.detail;color:theme.muted}
                    Button{visible:card.modelData.leg!==null;text:"Auf Strecke zeigen";onClicked:root.intent({type:"briefing.select",id:card.modelData.id})}
                }
            }
        }
    }
    ColumnLayout {
        visible:root.filter!==0;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:10
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;font.bold:true;text:root.filter===1?"Wetter":root.filter===2?"NOTAM":"Flugplätze"}
        Label{
            Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber
            text:root.filter===1?root.snapshot.briefing.weather:root.filter===2?root.snapshot.briefing.notam:root.snapshot.briefing.airfields
        }
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted;text:"Originaldaten erst über bestehende Provider und offizielle Unterlagen anbinden. Dieser Entwurf enthält keine realen Briefingdaten."}
    }
    Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Datenquellen und Aktualität";font.bold:true;color:theme.ink;topPadding:10}
    Repeater {
        model:[{k:"Wetter",v:root.snapshot.briefing.weather},{k:"NOTAM",v:root.snapshot.briefing.notam},
               {k:"Flugplätze",v:root.snapshot.briefing.airfields},{k:"Gelände",v:root.snapshot.briefing.terrain}]
        delegate:RowLayout{
            required property var modelData
            Layout.fillWidth:true
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.k;color:theme.muted}
            Label{text:modelData.v;color:theme.amber;wrapMode:Text.Wrap;Layout.maximumWidth:150}
        }
    }
}
