import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State

// One page per task. The phone uses a single scrolling route view, not a
// nested scrolling, clipped bottom sheet. Tabs always have a visible name.
Item {
    id: root
    required property var snapshot
    required property Component mapComponent
    required property Component profileComponent
    signal intent(var action)
    readonly property bool compact: width < 720
    property int section: 0
    property bool profileOpen: false
    property bool legSummaryOpen: false
    property bool fullMap: false
    property bool fullProfile: false
    property bool mapReloading: false
    property bool experimentalInputButton: false
    clip: true
    Theme { id: theme }
    function reloadMap(){
        if(root.mapReloading)return
        root.mapReloading=true;Qt.callLater(function(){root.mapReloading=false})
    }
    function selectSection(i){section=Math.max(0,Math.min(3,i))}
    function showRunway(){selectSection(2);performanceBody.focusRunway()}
    Rectangle { anchors.fill: parent; color: theme.background }
    ColumnLayout {
        anchors.fill: parent;spacing:0;visible:!root.fullMap&&!root.fullProfile
        // The native page already owns its header. Never show a demo/reset
        // header on failure to construct the snapshot.
        Rectangle {
            Layout.fillWidth:true;implicitHeight:summaryBody.implicitHeight+20
            color:theme.surface
            ColumnLayout {
                id:summaryBody
                anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10
                spacing:5
                Label {
                    Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight
                    font.bold:true;font.pixelSize:18;color:theme.ink
                    text:root.snapshot.waypoints.length>=2?root.snapshot.waypoints[0].name+" → "+root.snapshot.waypoints[root.snapshot.waypoints.length-1].name:root.snapshot.waypoints.length===1?root.snapshot.waypoints[0].name+" → Ziel wählen":"Noch keine Route"
                }
                Label {Layout.fillWidth:true;elide:Text.ElideRight;font.pixelSize:12;color:theme.muted;text:root.snapshot.aircraft||"Flugzeug wählen"}
                Rectangle{Layout.fillWidth:true;implicitHeight:1;color:theme.border}
                AbstractButton {
                    id:legToggle;objectName:"plannerLegSummaryToggle"
                    Layout.fillWidth:true;enabled:root.snapshot.log.length>0
                    Accessible.name:root.legSummaryOpen?"Schenkelübersicht einklappen":"Schenkelübersicht ausklappen"
                    onClicked:root.legSummaryOpen=!root.legSummaryOpen
                    background:Rectangle{color:legToggle.down?theme.soft:"transparent";radius:4}
                    implicitHeight:metricRow.implicitHeight+4
                    contentItem:RowLayout {
                    id:metricRow
                    GridLayout {
                    Layout.fillWidth:true;columns:4;columnSpacing:4
                    Repeater {
                        model:[{k:"Strecke",v:State.fmt(root.snapshot.summary.distanceNM,1,"NM")},
                            {k:root.snapshot.summary.durationKind==="cruise-estimate"?"Reisezeit":"Flugzeit",v:State.fmt(root.snapshot.summary.minutes,0,"min")},
                            {k:"Höhe",v:root.snapshot.log.length&&root.snapshot.log.every(l=>Number.isFinite(l.altitudeFt))?
                                (root.snapshot.log.every(l=>l.altitudeFt===root.snapshot.log[0].altitudeFt)?State.fmt(root.snapshot.log[0].altitudeFt,0,"ft"):"variabel"):State.fmt(root.snapshot.altitudeFt,0,"ft")},
                            {k:"Bedarf",v:State.fmt(root.snapshot.summary.requiredL,1,"l")}]
                        delegate:ColumnLayout{
                            required property var modelData
                            Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;spacing:2
                            Label{Layout.fillWidth:true;elide:Text.ElideRight;text:modelData.k;color:theme.muted;font.pixelSize:11}
                            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData.v;color:theme.action;font.bold:true;font.pixelSize:14}
                        }
                    }
                    }
                    Label{visible:root.snapshot.log.length>0;text:root.legSummaryOpen?"▴":"▾";color:theme.action;font.pixelSize:16}
                    }
                }
                Rectangle{visible:root.legSummaryOpen&&root.snapshot.log.length>0;Layout.fillWidth:true;implicitHeight:1;color:theme.border}
                ScrollView {
                    id:legScroll;objectName:"plannerLegSummary"
                    visible:root.legSummaryOpen&&root.snapshot.log.length>0
                    Layout.fillWidth:true;Layout.preferredHeight:Math.min(legRows.implicitHeight,Math.max(90,Math.min(200,root.height*0.28)))
                    clip:true;contentWidth:availableWidth;contentHeight:legRows.implicitHeight
                    ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                    ColumnLayout{
                        id:legRows;width:legScroll.availableWidth;spacing:5
                        Repeater {
                            model:root.snapshot.log
                            delegate:ColumnLayout {
                                required property var modelData
                                id:legRow
                                Layout.fillWidth:true;spacing:2
                                Label{Layout.fillWidth:true;text:modelData.name;elide:Text.ElideRight;font.bold:true;font.pixelSize:12;color:theme.ink}
                                GridLayout{
                                    Layout.fillWidth:true;columns:4;columnSpacing:4
                                    Repeater{
                                        model:[State.fmt(legRow.modelData.nm,1,"NM"),State.fmt(legRow.modelData.min,1,"min"),State.fmt(legRow.modelData.altitudeFt,0,"ft"),State.fmt(legRow.modelData.fuelL,1,"l")]
                                        delegate:Label{required property string modelData;Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;text:modelData;elide:Text.ElideRight;color:theme.action;font.pixelSize:12}
                                    }
                                }
                            }
                        }
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:10;color:theme.muted;text:"Schenkelverbrauch ohne Rollen/Start, Landepauschale und Reserven."}
                    }
                }
            }
        }
        Label {
            visible:!!root.snapshot.presentationError
            Layout.fillWidth:true;wrapMode:Text.Wrap;padding:10;color:"#a43d33"
            text:"Flugplanung konnte nicht berechnet werden. Bitte erneut öffnen."
        }
        StackLayout {
            Layout.fillWidth:true;Layout.fillHeight:true;Layout.minimumHeight:0
            currentIndex:root.section
            ScrollView {
                id:routeScroll;objectName:"plannerRouteScroll"
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true
                contentWidth:availableWidth;contentHeight:routeBody.implicitHeight
                ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                // Map/profile own all gestures within their viewport. Scroll
                // the route list by dragging the rows or the scrollbar.
                Binding{target:routeScroll.contentItem;property:"interactive";value:!mapViewport.gestureActive;when:!!routeScroll.contentItem}
                ColumnLayout {
                    id:routeBody;width:routeScroll.availableWidth;spacing:8
                    RowLayout{
                        Layout.fillWidth:true;Layout.leftMargin:8;Layout.rightMargin:8;spacing:8
                        Button{Layout.fillWidth:true;text:"Wegpunkt suchen";onClicked:root.intent({type:"route.search"})}
                        Button{Layout.fillWidth:true;text:root.profileOpen?"Karte anzeigen":"Streckenprofil";onClicked:root.profileOpen=!root.profileOpen}
                    }
                    Rectangle{
                        Layout.fillWidth:true;Layout.leftMargin:8;Layout.rightMargin:8
                        id:activeHint
                        readonly property var issue:root.snapshot.issues.find(i=>i.id===root.snapshot.selectedIssue)
                        visible:root.profileOpen&&!!issue
                        implicitHeight:visible?selectedBody.implicitHeight+14:0
                        radius:5;color:theme.amberBackground;border.color:theme.border
                        ColumnLayout{
                            id:selectedBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:7
                            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;color:theme.ink;text:activeHint.issue?activeHint.issue.text:""}
                            Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11;color:theme.muted;text:activeHint.issue?activeHint.issue.detail:""}
                            RowLayout{
                                Button{text:"Zum Briefing";onClicked:root.selectSection(1)}
                                Item{Layout.fillWidth:true}
                                ToolButton{text:"×";Accessible.name:"Ausgewählten Hinweis schließen";onClicked:root.intent({type:"briefing.clear"})}
                            }
                        }
                    }
                    Item {
                        id:mapViewport
                        property bool gestureActive: root.profileOpen?!!(profileLoader.item&&profileLoader.item.gestureActive===true):!!(mapLoader.item&&mapLoader.item.gestureActive===true)
                        Layout.fillWidth:true;Layout.preferredHeight:root.compact?Math.max(225,Math.min(295,root.height*0.40)):340
                        clip:true
                        Loader {
                            id:mapLoader;parent:root.fullMap?fullMapViewport:mapViewport;anchors.fill:parent
                            active:!root.mapReloading;visible:active&&(root.fullMap||!root.profileOpen)
                            sourceComponent:root.mapComponent
                        }
                        Loader {
                            id:profileLoader;parent:root.fullProfile?fullProfileCanvas:mapViewport
                            anchors.fill:parent;active:root.profileOpen||root.fullProfile;visible:active;sourceComponent:root.profileComponent
                        }
                        Label{anchors.centerIn:parent;width:parent.width-20;horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap;visible:!root.profileOpen&&mapLoader.status===Loader.Error;text:"Karte nicht verfügbar";color:theme.muted}
                    }
                    Rectangle{
                        Layout.fillWidth:true;Layout.leftMargin:8;Layout.rightMargin:8
                        implicitHeight:waypoints.implicitHeight+20;color:theme.surface;border.color:theme.border;radius:8
                        RoutePanel {
                            id:waypoints;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10
                            snapshot:root.snapshot;mobile:root.compact
                            onIntent:action=>root.intent(action)
                        }
                    }
                    Label{Layout.fillWidth:true;Layout.leftMargin:8;Layout.rightMargin:8;visible:!!root.snapshot.notice;wrapMode:Text.Wrap;color:theme.muted;text:root.snapshot.notice||""}
                }
            }
            ScrollView {
                id:briefScroll;clip:true;contentWidth:availableWidth;contentHeight:briefBody.implicitHeight+16
                ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                BriefingPanel {
                    id:briefBody;x:8;y:8;width:Math.max(0,briefScroll.availableWidth-16);snapshot:root.snapshot
                    onIntent:function(action){if(action.type==="briefing.select"){root.profileOpen=action.target!=="map";root.selectSection(0);routeScroll.contentItem.contentY=0}root.intent(action)}
                }
            }
            PerformancePanel {id:performanceBody;snapshot:root.snapshot;compact:root.compact;onIntent:action=>root.intent(action)}
            NavigationLog {snapshot:root.snapshot;onIntent:action=>root.intent(action)}
        }
        Rectangle {
            Layout.fillWidth:true;implicitHeight:54;color:theme.surface
            RowLayout {
                anchors.fill:parent;spacing:0
                Repeater {
                    model:["Route","Briefing","Leistung","Navlog"]
                    delegate:AbstractButton {
                        required property int index;required property string modelData
                        Layout.fillWidth:true;Layout.fillHeight:true;Layout.preferredWidth:1;Layout.minimumWidth:0
                        text:modelData;Accessible.name:modelData
                        onClicked:root.selectSection(index)
                        background:Rectangle{color:root.section===index?theme.soft:theme.surface;Rectangle{anchors.bottom:parent.bottom;width:parent.width;height:3;color:root.section===index?theme.action:"transparent"}}
                        contentItem:Text{text:modelData;color:root.section===index?theme.action:theme.ink;font.pixelSize:13;font.bold:root.section===index;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter;elide:Text.ElideRight}
                    }
                }
            }
        }
        Rectangle {
            Layout.fillWidth:true;implicitHeight:22;color:theme.amberBackground
            Label{anchors.fill:parent;anchors.leftMargin:8;text:"Planungsentwurf · keine Flugfreigabe";color:theme.amber;font.pixelSize:10;verticalAlignment:Text.AlignVCenter}
        }
    }
    Item {
        id:fullProfileViewport;anchors.fill:parent;visible:root.fullProfile;clip:true
        // Landscape layout even on phones whose system rotation is locked.
        // On actual landscape screens this uses the full viewport without rotation.
        Item {
            id:fullProfileCanvas
            anchors.centerIn:parent
            width:parent.width<parent.height?parent.height:parent.width
            height:parent.width<parent.height?parent.width:parent.height
            rotation:parent.width<parent.height?90:0
        }
    }
    Item {
        id:fullMapViewport;anchors.fill:parent;visible:root.fullMap
        // Same Loader/map instance and camera in both views.
    }
}

