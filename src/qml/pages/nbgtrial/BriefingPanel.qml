import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
ColumnLayout {
    id:root
    required property var snapshot
    signal intent(var action)
    property int filter:0
    property bool reviewedOpen:false
    Theme{id:theme}
    RowLayout{
        Layout.fillWidth:true;Layout.minimumWidth:0
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Streckenbriefing";font.bold:true;font.pixelSize:18;color:theme.ink;elide:Text.ElideRight}
        Label{text:root.snapshot.issues.filter(i=>!i.acknowledgedAt).length+" offen";color:"#97651b";font.bold:true}
    }
    TabBar{
        id:briefTabs;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:0
        currentIndex:root.filter;onCurrentIndexChanged:root.filter=currentIndex
        Repeater{model:["Hinweise","Wetter","NOTAM","Plätze"];TabButton{required property string modelData;width:briefTabs.width/4;leftPadding:0;rightPadding:0;text:modelData;font.pixelSize:11}}
    }
    function group(issue){
        return issue.severity==="warning"||issue.severity==="attention"?0:
            issue.severity==="unknown"||issue.severity==="error"||issue.severity==="blocking"?1:2
    }
    readonly property var groups:[{title:"Warnungen",color:"#a33d32",bg:"#fff1eb"},
        {title:"Offene Prüfungen",color:"#97651b",bg:"#fff6e2"},{title:"Informationen",color:"#246d75",bg:"#eef6f5"},{title:"Zur Kenntnis genommen",color:"#34834e",bg:"#e8f4eb"}]
    ColumnLayout{
        visible:root.filter===0;Layout.fillWidth:true;Layout.minimumWidth:0;spacing:6
        Button{Layout.fillWidth:true;text:"Erweiterte Streckenprüfung (Beta)";onClicked:root.intent({type:"briefing.conflicts"})}
        Label{visible:!root.snapshot.issues.length;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;text:"Keine Hinweise aus der aktuellen Stichprobenprüfung. Kein vollständiges Briefing."}
        Repeater{
            model:root.groups
            delegate:ColumnLayout{
                id:groupBox
                required property var modelData
                required property int index
                readonly property var entries:root.snapshot.issues.filter(i=>groupBox.index===3?!!i.acknowledgedAt:!i.acknowledgedAt&&root.group(i)===groupBox.index)
                visible:entries.length>0;Layout.fillWidth:true;spacing:4
                RowLayout{
                    Layout.fillWidth:true
                    Label{Layout.fillWidth:true;text:groupBox.modelData.title;font.bold:true;color:groupBox.modelData.color}
                    Label{text:groupBox.entries.length;color:groupBox.modelData.color;font.bold:true}
                    ToolButton{visible:groupBox.index===3;text:root.reviewedOpen?"▴":"▾";Accessible.name:"Bestätigte Hinweise ein- oder ausklappen";onClicked:root.reviewedOpen=!root.reviewedOpen}
                }
                Repeater{
                    model:groupBox.index===3&&!root.reviewedOpen&&!groupBox.entries.some(i=>i.id===root.snapshot.selectedIssue)?[]:groupBox.entries
                    delegate:Rectangle{
                        id:card
                        required property var modelData
                        property bool expanded:root.snapshot.selectedIssue===modelData.id||!modelData.acknowledgedAt
                        Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:issueBody.implicitHeight+12
                        radius:6;color:groupBox.modelData.bg;border.color:theme.border
                        Rectangle{width:3;anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;color:groupBox.modelData.color;radius:2}
                        ColumnLayout{
                            id:issueBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8;spacing:4
                            AbstractButton{
                                Layout.fillWidth:true;implicitHeight:head.implicitHeight;onClicked:card.expanded=!card.expanded
                                contentItem:RowLayout{
                                    id:head
                                    ColumnLayout{
                                        Layout.fillWidth:true;spacing:2
                                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:card.modelData.text;font.bold:true;color:theme.ink}
                                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:groupBox.modelData.color;font.pixelSize:11
                                            text:(card.modelData.acknowledgedAt?"✓ Gelesen · weiterhin prüfen · ":"")+(Number.isInteger(card.modelData.leg)?"Abschnitt "+(card.modelData.leg+1)+" · ":"")+(card.modelData.category||"Hinweis")}
                                    }
                                    Label{text:card.expanded?"▴":"▾";color:groupBox.modelData.color;font.pixelSize:16}
                                }
                            }
                            Label{visible:card.expanded;Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:card.modelData.detail||"";color:theme.muted;font.pixelSize:12}
                            RowLayout{
                                visible:card.expanded&&Number.isInteger(card.modelData.leg);Layout.fillWidth:true
                                Button{Layout.fillWidth:true;text:"Karte";font.pixelSize:11;onClicked:root.intent({type:"briefing.select",id:card.modelData.id,target:"map"})}
                                Button{Layout.fillWidth:true;text:"Profil";font.pixelSize:11;onClicked:root.intent({type:"briefing.select",id:card.modelData.id,target:"profile"})}
                            }
                            Button{
                                Layout.fillWidth:true;font.pixelSize:11
                                text:card.modelData.acknowledgedAt?"Bestätigung zurücknehmen":"Zur Kenntnis genommen"
                                onClicked:{
                                    if(!card.modelData.acknowledgedAt)root.reviewedOpen=true
                                    root.intent({type:card.modelData.acknowledgedAt?"briefing.reopen":"briefing.acknowledge",id:card.modelData.id})
                                }
                            }
                        }
                    }
                }
            }
        }
        Label{visible:root.snapshot.issues.some(i=>!!i.acknowledgedAt);Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11;text:"Bestätigt bedeutet gelesen, nicht freigegeben. Prüfungen bleiben erforderlich."}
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

