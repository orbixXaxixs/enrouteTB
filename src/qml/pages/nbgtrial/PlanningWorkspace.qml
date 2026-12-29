import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State

Item {
    id: root
    required property var snapshot
    required property Component mapComponent
    required property Component profileComponent
    signal intent(var action)
    readonly property bool compact: width < 900
    property int section: 0
    property bool experimentalInputButton: false
    readonly property bool liveTrial: snapshot.isSynthetic===false
    property bool detailsOpen: !compact
    property bool profileOpen: true
    property bool mapOpen: true
    property bool profileLarge: false
    clip:true
    Theme { id: theme }
    Rectangle { anchors.fill: parent; color: theme.background }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            visible:!root.liveTrial
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:48
            color:theme.header
            RowLayout{
                anchors.fill:parent;anchors.margins:6
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:"enroute NBG · Demo";color:"white";elide:Text.ElideRight;font.bold:true}
                ToolButton{visible:root.experimentalInputButton;text:"Daten";onClicked:root.intent({type:"input.open"})}
                ToolButton{text:"Reset";onClicked:root.intent({type:"demo.reset"})}
            }
        }
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:root.width<400?78:84
            color:theme.surface
            ColumnLayout {
                anchors.fill:parent;anchors.margins:8;spacing:4
                Label {
                    Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;font.bold:true;font.pixelSize:root.compact?17:23;color:theme.ink
                    text:root.snapshot.waypoints.length>=2?root.snapshot.waypoints[0].name+" → "+root.snapshot.waypoints[root.snapshot.waypoints.length-1].name:"Noch keine Route"
                }
                RowLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:4
                    Repeater {
                        model:[
                            {label:"Strecke",value:State.fmt(root.snapshot.summary.distanceNM,1,"NM")},
                            {label:root.snapshot.summary.durationKind==="cruise-estimate"?"Reisezeit*":"Flugzeit",value:State.fmt(root.snapshot.summary.minutes,0,"min")},
                            {label:Object.keys(root.snapshot.legAltitudes).length&&root.snapshot.selectedLeg>=0?"Höhe "+(root.snapshot.selectedLeg+1):"Höhe",
                             value:State.fmt(root.snapshot.selectedLeg>=0?State.legHeight(root.snapshot,root.snapshot.selectedLeg):root.snapshot.altitudeFt,0,"ft")},
                            {label:"Bedarf",value:State.fmt(root.snapshot.summary.requiredL,1,"l")}
                        ]
                        delegate:ColumnLayout {
                            required property var modelData
                            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;spacing:1
                            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.label;color:theme.muted;font.pixelSize:11;elide:Text.ElideRight}
                            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.value;color:theme.action;font.bold:true;font.pixelSize:root.compact?13:19;elide:Text.ElideRight}
                        }
                    }
                }
            }
        }
        Item {
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumWidth:0;Layout.minimumHeight:0
            clip:true
            StackLayout {
                anchors.fill:parent;anchors.margins:6
                currentIndex:root.section
                Item {
                    Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumWidth:0;Layout.minimumHeight:0
                    GridLayout {
                        anchors.fill:parent;columns:root.compact?1:2;rowSpacing:5;columnSpacing:6
                        ColumnLayout {
                            Layout.row:0;Layout.column:0;Layout.fillWidth:true;Layout.fillHeight:root.mapOpen||!root.detailsOpen||!root.compact
                            Layout.minimumWidth:0;Layout.minimumHeight:0;spacing:5
                            RowLayout {
                                Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.mapOpen?"Karte −":"Karte +";font.pixelSize:12
                                    Accessible.name:root.mapOpen?"Karte minimieren":"Karte anzeigen"
                                    onClicked:{root.mapOpen=!root.mapOpen;if(!root.mapOpen)root.detailsOpen=true}
                                }
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.profileOpen?"Profil −":"Profil +";font.pixelSize:12
                                    onClicked:{root.profileOpen=!root.profileOpen;if(!root.profileOpen&&!root.mapOpen)root.detailsOpen=true}
                                }
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.detailsOpen?"Details −":"Details +";font.pixelSize:12
                                    onClicked:{root.detailsOpen=!root.detailsOpen;if(!root.detailsOpen&&!root.mapOpen&&!root.profileOpen)root.mapOpen=true}
                                }
                            }
                            Loader {
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.fillHeight:true;Layout.minimumHeight:0
                                visible:root.mapOpen;active:root.mapOpen
                                sourceComponent:root.mapComponent
                            }
                            Loader {
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.minimumHeight:0
                                Layout.preferredHeight:root.profileLarge?Math.min(280,root.height*0.4):Math.min(160,root.height*0.26)
                                Layout.fillHeight:!root.mapOpen&&!root.detailsOpen
                                visible:root.profileOpen;active:root.profileOpen
                                sourceComponent:root.profileComponent
                            }
                            ToolButton {
                                visible:root.profileOpen
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:28
                                font.pixelSize:11;text:root.profileLarge?"Profil verkleinern":"Profil vergrößern"
                                onClicked:root.profileLarge=!root.profileLarge
                            }
                        }
                        Rectangle {
                            Layout.row:root.compact?1:0;Layout.column:root.compact?0:1
                            visible:root.detailsOpen
                            Layout.fillWidth:root.compact;Layout.minimumWidth:0;Layout.minimumHeight:0
                            Layout.preferredWidth:root.compact?1:340
                            Layout.fillHeight:!root.compact||!root.mapOpen
                            Layout.preferredHeight:root.compact?Math.min(270,root.height*0.37):-1
                            color:theme.surface;border.color:theme.border;radius:7;clip:true
                            ScrollView {
                                id:routeScroll
                                anchors.fill:parent;anchors.margins:8;clip:true
                                contentWidth:availableWidth;contentHeight:routeBody.implicitHeight
                                RoutePanel{id:routeBody;width:routeScroll.availableWidth;onIntent:action=>root.intent(action);snapshot:root.snapshot}
                            }
                        }
                    }
                }
                Item {
                    Layout.minimumWidth:0;Layout.minimumHeight:0;clip:true
                    ScrollView {
                        id:briefScroll
                        anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:briefBody.implicitHeight
                        BriefingPanel{id:briefBody;width:briefScroll.availableWidth;snapshot:root.snapshot;onIntent:action=>root.intent(action)}
                    }
                }
                Item {
                    Layout.minimumWidth:0;Layout.minimumHeight:0;clip:true
                    PerformancePanel{anchors.fill:parent;snapshot:root.snapshot;compact:root.compact;onIntent:action=>root.intent(action)}
                }
                Item {
                    Layout.minimumWidth:0;Layout.minimumHeight:0;clip:true
                    NavigationLog{anchors.fill:parent;snapshot:root.snapshot}
                }
            }
        }
        TabBar {
            id: tabs
            Layout.fillWidth:true;Layout.minimumWidth:0
            spacing:0
            currentIndex:root.section
            onCurrentIndexChanged:if(root.section!==currentIndex)root.section=currentIndex
            Repeater {
                model:["Route","Briefing","Leistung","Log"]
                TabButton {
                    required property string modelData
                    width:tabs.width/4
                    leftPadding:0;rightPadding:0
                    text:modelData;font.pixelSize:root.compact?12:15
                }
            }
        }
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:36
            color:theme.amberBackground
            Label {
                anchors.fill:parent;anchors.margins:4
                text:(root.liveTrial?"TEST":"DEMO")+" · keine Flugfreigabe · "+root.snapshot.message
                color:theme.amber;wrapMode:Text.Wrap;font.pixelSize:10;verticalAlignment:Text.AlignVCenter
            }
        }
    }
}
