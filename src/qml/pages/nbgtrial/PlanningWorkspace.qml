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
    readonly property bool liveTrial: snapshot.isSynthetic===false
    property int section: 0
    property bool detailsOpen: true
    property bool profileOpen: !compact
    property bool mapOpen: true
    property bool profileLarge: false
    property bool mapReloading: false
    function reloadMap(){
        if(!root.mapOpen||root.mapReloading)return
        root.mapReloading=true;Qt.callLater(function(){root.mapReloading=false})
    }
    property bool experimentalInputButton: false
    property real sheetFraction: 0.43
    clip:true
    Theme { id: theme }
    Rectangle { anchors.fill: parent; color: theme.background }
    function selectSection(i){section=i;if(i===1){detailsOpen=true;if(compact&&mapOpen)profileOpen=false}}
    function showRunway(){selectSection(2);performanceBody.focusRunway()}
    function focusBriefing(){
        mapOpen=true;profileOpen=true;detailsOpen=!compact
    }
    Component {
        id:tabsComponent
        TabBar {
            id: tabs
            spacing:0
            currentIndex:root.section
            onCurrentIndexChanged:if(root.section!==currentIndex)root.selectSection(currentIndex)
            Repeater {
                model:4
                TabButton {
                    required property int index
                    width:tabs.width/4
                    leftPadding:0;rightPadding:0
                    text:["Route","Briefing ("+root.snapshot.issues.length+")",root.compact?"Leistung":"Flugleistung",root.compact?"Navlog":"Navigationslog"][index]
                    font.pixelSize:root.compact?11:15
                    display:root.compact?AbstractButton.TextUnderIcon:AbstractButton.TextOnly
                    icon.source:root.compact?["/icons/waypoints/WP.svg","/icons/material/ic_info_outline.svg","/icons/ic_airplanemode_outline.svg","/icons/ic_flight_log.svg"][index]:""
                    icon.width:18;icon.height:18
                }
            }
        }
    }
    ColumnLayout {
        anchors.fill:parent;spacing:0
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
        Loader{active:!root.compact;visible:active;Layout.fillWidth:true;Layout.minimumWidth:0;sourceComponent:tabsComponent}
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:root.compact?86:79
            color:theme.surface
            GridLayout {
                anchors.fill:parent;anchors.margins:8;columns:root.compact?1:2;columnSpacing:14;rowSpacing:4
                ColumnLayout{
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:root.compact?1:310;spacing:1
                    Label {
                        Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;font.bold:true;font.pixelSize:root.compact?18:22;color:theme.ink
                        text:root.snapshot.waypoints.length>=2?root.snapshot.waypoints[0].name+" → "+root.snapshot.waypoints[root.snapshot.waypoints.length-1].name:"Noch keine Route"
                    }
                    Label{Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;font.pixelSize:10;color:theme.muted;text:root.snapshot.aircraft||"Flugzeug wählen"}
                }
                RowLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:root.compact?4:15
                    Repeater {
                        model:[
                            {label:"Strecke",value:State.fmt(root.snapshot.summary.distanceNM,1,"NM")},
                            {label:root.snapshot.summary.durationKind==="cruise-estimate"?"Reisezeit*":"Flugzeit",value:State.fmt(root.snapshot.summary.minutes,0,"min")},
                            {label:Object.keys(root.snapshot.legAltitudes).length&&root.snapshot.selectedLeg>=0?"Höhe "+(root.snapshot.selectedLeg+1):"Reisehöhe",
                             value:State.fmt(root.snapshot.selectedLeg>=0?State.legHeight(root.snapshot,root.snapshot.selectedLeg):root.snapshot.altitudeFt,0,"ft")},
                            {label:"Bedarf",value:State.fmt(root.snapshot.summary.requiredL,1,"l")}
                        ]
                        delegate:ColumnLayout {
                            required property var modelData
                            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;spacing:1
                            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.label;color:theme.muted;font.pixelSize:10;elide:Text.ElideRight}
                            Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.value;color:theme.action;font.bold:true;font.pixelSize:root.compact?14:18;elide:Text.ElideRight}
                        }
                    }
                }
            }
        }
        Item {
            id:mainArea
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumWidth:0;Layout.minimumHeight:0
            clip:true
            StackLayout {
                anchors.fill:parent;anchors.margins:6
                currentIndex:root.section<2?0:root.section-1
                Item {
                    Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumWidth:0;Layout.minimumHeight:0
                    GridLayout {
                        id:workGrid
                        anchors.fill:parent;columns:root.compact?1:2;rows:root.compact?2:1;rowSpacing:5;columnSpacing:7
                        ColumnLayout {
                            id:mapCol
                            Layout.row:0;Layout.column:root.compact||root.section===1?0:1;Layout.fillWidth:true
                            Layout.fillHeight:root.mapOpen||!root.detailsOpen||!root.compact
                            Layout.minimumWidth:0;Layout.minimumHeight:0;spacing:4
                            RowLayout {
                                Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.mapOpen?"Karte −":"Karte +";font.pixelSize:11
                                    Accessible.name:root.mapOpen?"Karte minimieren":"Karte anzeigen"
                                    onClicked:{root.mapOpen=!root.mapOpen;if(!root.mapOpen)root.detailsOpen=true;else if(root.compact&&root.profileOpen&&root.detailsOpen)root.detailsOpen=false}
                                }
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.profileOpen?"Profil −":"Profil +";font.pixelSize:11
                                    onClicked:{
                                        root.profileOpen=!root.profileOpen
                                        if(root.profileOpen&&root.compact&&root.mapOpen)root.detailsOpen=false
                                        if(!root.profileOpen&&!root.mapOpen)root.detailsOpen=true
                                    }
                                }
                                Button {
                                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1
                                    text:root.detailsOpen?"Details −":"Details +";font.pixelSize:11
                                    onClicked:{
                                        root.detailsOpen=!root.detailsOpen
                                        if(root.detailsOpen&&root.compact&&root.mapOpen)root.profileOpen=false
                                        if(!root.detailsOpen&&!root.mapOpen&&!root.profileOpen)root.mapOpen=true
                                    }
                                }
                            }
                            Item {
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.fillHeight:true;Layout.minimumHeight:Math.min(110,mainArea.height*0.25)
                                visible:root.mapOpen;clip:true
                                Loader {
                                    id:mapLoader;anchors.fill:parent
                                    active:root.mapOpen&&!root.mapReloading
                                    sourceComponent:root.mapComponent
                                }
                                ColumnLayout {
                                    anchors.centerIn:parent;width:Math.max(1,parent.width-16)
                                    visible:mapLoader.status===Loader.Error
                                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;horizontalAlignment:Text.AlignHCenter;text:"Kartenkomponente konnte nicht geladen werden."}
                                    Button{Layout.alignment:Qt.AlignHCenter;text:"Karte neu laden";onClicked:root.reloadMap()}
                                }
                            }
                            Loader {
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.minimumHeight:0
                                Layout.preferredHeight:root.profileLarge?Math.min(340,mainArea.height*0.56):Math.min(root.compact?170:220,mainArea.height*0.37)
                                Layout.fillHeight:!root.mapOpen&&!root.detailsOpen
                                visible:root.profileOpen;active:root.profileOpen
                                sourceComponent:root.profileComponent
                            }
                            ToolButton {
                                visible:root.profileOpen
                                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:24
                                font.pixelSize:11;text:root.profileLarge?"Profil verkleinern":"Profil vergrößern"
                                onClicked:root.profileLarge=!root.profileLarge
                            }
                        }
                        Rectangle {
                            id:detailsPane
                            Layout.row:root.compact?1:0;Layout.column:root.compact||root.section===0?0:1
                            visible:root.detailsOpen
                            Layout.fillWidth:root.compact;Layout.minimumWidth:0;Layout.minimumHeight:0
                            Layout.preferredWidth:root.compact?1:(root.section===0?325:370)
                            Layout.fillHeight:!root.compact||!root.mapOpen
                            Layout.preferredHeight:root.compact?Math.max(92,Math.min(mainArea.height*root.sheetFraction,mainArea.height-77)):-1
                            color:theme.surface;border.color:theme.border;radius:9;clip:true
                            Item{
                                id:sheetHandle
                                visible:root.compact
                                anchors.top:parent.top;anchors.left:parent.left;anchors.right:parent.right;height:root.compact?20:0
                                Rectangle{anchors.centerIn:parent;width:40;height:4;radius:2;color:"#b5c9c6"}
                                MouseArea{
                                    anchors.fill:parent
                                    property real startY:0
                                    property real startFraction:0
                                    onPressed:function(mouse){startY=mapToItem(mainArea,mouse.x,mouse.y).y;startFraction=root.sheetFraction}
                                    onPositionChanged:function(mouse){if(pressed)root.sheetFraction=Math.max(0.20,Math.min(0.75,startFraction+(startY-mapToItem(mainArea,mouse.x,mouse.y).y)/Math.max(1,mainArea.height)))}
                                    onReleased:if(root.sheetFraction<=0.21&&root.mapOpen)root.detailsOpen=false
                                }
                            }
                            StackLayout{
                                anchors.top:sheetHandle.bottom;anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:7
                                currentIndex:root.section===1?1:0
                                Item{
                                    Layout.minimumWidth:0;Layout.minimumHeight:0
                                    ScrollView{
                                        id:routeScroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:routeBody.implicitHeight
                                        RoutePanel{
                                            id:routeBody;width:routeScroll.availableWidth;mobile:root.compact;snapshot:root.snapshot
                                            onIntent:function(action){
                                                if(action.type==="section.briefing")root.selectSection(1)
                                                else if(action.type==="profile.show"){root.profileOpen=true;if(root.compact)root.detailsOpen=false}
                                                else root.intent(action)
                                            }
                                        }
                                    }
                                }
                                Item{
                                    Layout.minimumWidth:0;Layout.minimumHeight:0
                                    ScrollView{
                                        id:briefScroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:briefBody.implicitHeight
                                        BriefingPanel{
                                            id:briefBody;width:briefScroll.availableWidth;snapshot:root.snapshot
                                            onIntent:function(action){
                                                if(action.type==="section.performance")root.selectSection(2)
                                                else {if(action.type==="briefing.select")root.focusBriefing();root.intent(action)}
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Item {
                    Layout.minimumWidth:0;Layout.minimumHeight:0;clip:true
                    PerformancePanel{id:performanceBody;anchors.fill:parent;snapshot:root.snapshot;compact:root.compact;onIntent:action=>root.intent(action)}
                }
                Item {
                    Layout.minimumWidth:0;Layout.minimumHeight:0;clip:true
                    NavigationLog{anchors.fill:parent;snapshot:root.snapshot;onIntent:action=>root.intent(action)}
                }
            }
        }
        Loader{active:root.compact;visible:active;Layout.fillWidth:true;Layout.minimumWidth:0;sourceComponent:tabsComponent}
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:32
            color:theme.amberBackground
            Label {
                anchors.fill:parent;anchors.margins:4
                text:(root.liveTrial?"TEST":"DEMO")+" · keine Flugfreigabe · "+root.snapshot.message
                color:theme.amber;wrapMode:Text.Wrap;font.pixelSize:10;verticalAlignment:Text.AlignVCenter
            }
        }
    }
}
