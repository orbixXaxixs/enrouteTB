import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
ColumnLayout {
    id:root
    required property var snapshot
    signal intent(var action)
    property int filter:0
    Theme{id:theme}
    RowLayout{
        Layout.fillWidth:true;Layout.minimumWidth:0
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Streckenbriefing";font.bold:true;font.pixelSize:18;color:theme.ink;elide:Text.ElideRight}
    }
    TabBar{
        id:briefTabs;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:0
        currentIndex:root.filter;onCurrentIndexChanged:root.filter=currentIndex
        Repeater{model:["Hinweise","Wetter","NOTAM","Plätze"];TabButton{required property string modelData;width:briefTabs.width/4;leftPadding:0;rightPadding:0;text:modelData;font.pixelSize:11}}
    }
    ColumnLayout{
        visible:root.filter===0;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:6
        Repeater{
            model:root.snapshot.issues
            delegate:Rectangle{
                id:card
                required property var modelData
                property bool expanded:false
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:issueBody.implicitHeight+12
                radius:6;color:root.snapshot.selectedIssue===modelData.id?theme.amberBackground:theme.background
                border.color:root.snapshot.selectedIssue===modelData.id?"#d3a24b":theme.border
                ColumnLayout{
                    id:issueBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:3
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.modelData.severity==="warning"||card.modelData.severity==="attention"?"Warnung":"Offen";color:theme.amber;font.bold:true;font.pixelSize:11}
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.modelData.text;font.bold:true;color:theme.ink}
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:card.expanded?card.modelData.detail:card.modelData.detail.split("\n")[0];color:theme.muted;font.pixelSize:12}
                    ToolButton{visible:card.modelData.detail.indexOf("\n")>=0;text:card.expanded?"Details ausblenden":"Weitere Details";font.pixelSize:11;onClicked:card.expanded=!card.expanded}
                    Button{visible:card.modelData.leg!==null;Layout.fillWidth:true;Layout.minimumWidth:0;text:"Auf Karte / Profil zeigen";font.pixelSize:11;onClicked:root.intent({type:"briefing.select",id:card.modelData.id})}
                }
            }
        }
    }
    Label{
        visible:root.filter!==0;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;font.pixelSize:11
        text:root.filter===1?"Lokale METAR-Daten · Originalbericht und Gültigkeit prüfen.":root.filter===2?"Nur lokale NOTAM-Bezugspunkte / Plätze; vollständig geltende NOTAMs separat prüfen.":"Installierte Flugplatzdaten · Originalunterlagen und erklärte Pistenstrecken prüfen."
    }
    Repeater{
        model:root.filter===0?[]:(root.snapshot.briefingLocations||[])
        delegate:Rectangle{
            id:location
            property bool rawOpen:false
            required property var modelData
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:body.implicitHeight+14
            radius:6;border.color:theme.border;color:theme.surface
            ColumnLayout{
                id:body;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:7;spacing:4
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:location.modelData.role+" · "+location.modelData.name;font.bold:true;color:theme.ink}
                Label{
                    visible:root.filter===1;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:location.modelData.metar?(location.modelData.exact?"Station am Platz":"Benachbarte Station · "+location.modelData.station)+(location.modelData.time?" · "+location.modelData.time.replace("T"," ").slice(0,16)+" UTC":""):"Keine geeignete lokale METAR-Meldung"
                    color:theme.muted;font.pixelSize:12
                }
                Repeater{
                    model:root.filter===1?(location.modelData.decoded||[]):[]
                    delegate:RowLayout{
                        required property var modelData
                        Layout.fillWidth:true;Layout.minimumWidth:0;spacing:5
                        Label{Layout.preferredWidth:105;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:12;text:modelData.label}
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;textFormat:Text.PlainText;font.pixelSize:12;text:modelData.value}
                    }
                }
                ToolButton{
                    visible:root.filter===1&&!!location.modelData.metar
                    Layout.fillWidth:true;text:location.rawOpen?"METAR-Rohtext ausblenden":"METAR-Rohtext anzeigen";font.pixelSize:11
                    onClicked:location.rawOpen=!location.rawOpen
                }
                Label{visible:root.filter===1&&location.rawOpen;Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;font.pixelSize:11;text:location.modelData.metar||""}
                Button{
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    text:root.filter===1?"METAR / TAF Original":root.filter===2?"NOTAM-Texte öffnen":"Flugplatzinformationen öffnen"
                    font.pixelSize:11
                    onClicked:root.intent({type:root.filter===1?"briefing.weather":root.filter===2?"briefing.notam":"briefing.field",index:location.modelData.index})
                }
                Button{visible:root.filter===1;Layout.fillWidth:true;Layout.minimumWidth:0;text:"Platzwetter aktualisieren";font.pixelSize:11;onClicked:root.intent({type:"briefing.weatherFetch",index:location.modelData.index})}
            }
        }
    }
    Label{visible:root.filter===0;Layout.fillWidth:true;Layout.minimumWidth:0;text:"Datenquellen und Aktualität";font.bold:true;color:theme.ink;topPadding:6}
    Repeater{
        model:root.filter!==0?[]:[{k:"Wind",v:root.snapshot.briefing.weather},{k:"NOTAM",v:root.snapshot.briefing.notam},
               {k:"Flugplätze",v:root.snapshot.briefing.airfields},{k:"Gelände / Luftraum",v:root.snapshot.briefing.terrain}]
        delegate:ColumnLayout{
            required property var modelData
            Layout.fillWidth:true;Layout.minimumWidth:0;spacing:1
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.k;color:theme.muted;font.bold:true;font.pixelSize:11}
            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.v;color:theme.amber;wrapMode:Text.Wrap;font.pixelSize:12}
        }
    }
}
