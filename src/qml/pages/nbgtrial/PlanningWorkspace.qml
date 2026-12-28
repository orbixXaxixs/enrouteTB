import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State

// UI-only entry point. Production adapters supply the real read-only snapshot,
// existing map and route-profile components and handle explicit intents.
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
    property bool detailsOpen: true
    property bool profileOpen: true
    readonly property var labels: ["Route", "Briefing", "Flugleistung", "Navigationslog"]
    Theme { id: theme }
    Rectangle { anchors.fill: parent; color: theme.background }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: root.compact ? 54 : 62
            color: theme.header
            RowLayout {
                anchors.fill: parent; anchors.margins: 12
                Label { text: "enroute NBG"; color: "white"; font.pixelSize: root.compact ? 20 : 25; font.bold: true }
                Label { visible: !root.compact; text: "Flugplanung"; color: "#d8efed"; font.pixelSize: 17 }
                Item { Layout.fillWidth: true }
                Label { text: root.liveTrial?"TEST":"DEMO"; color: "#d8efed"; font.bold: true }
                Button { visible:root.experimentalInputButton; text:root.compact?"Daten":"Flugdaten"; onClicked:root.intent({type:"input.open"}) }
                Button { text: root.liveTrial?"Zurücksetzen":"Demo zurücksetzen"; visible: !root.compact; onClicked: root.intent({type:"demo.reset"}) }
                ToolButton { text: "↻"; visible: root.compact; Accessible.name: "Entwurf zurücksetzen"; onClicked: root.intent({type:"demo.reset"}) }
            }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 92
            color: theme.surface
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 10; spacing: 5
                Label {
                    Layout.fillWidth: true; elide: Text.ElideRight; font.bold: true; font.pixelSize: root.compact ? 19 : 23; color: theme.ink
                    text: root.snapshot.waypoints.length>=2?root.snapshot.waypoints[0].name + " → " + root.snapshot.waypoints[root.snapshot.waypoints.length-1].name:"Noch keine Route"
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: root.compact ? 4 : 12
                    Repeater {
                        model: [
                            {label:"Strecke", value:State.fmt(root.snapshot.summary.distanceNM,1,"NM")},
                            {label:root.snapshot.summary.durationKind==="cruise-estimate"?"Reisezeit*":"Flugzeit", value:State.fmt(root.snapshot.summary.minutes,0,"min")},
                            {label:"Reisehöhe", value:State.fmt(root.snapshot.altitudeFt,0,"ft")},
                            {label:"Bedarf", value:State.fmt(root.snapshot.summary.requiredL,1,"l")}
                        ]
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true; spacing: 1
                            Label { text: modelData.label; color: theme.muted; font.pixelSize: 11 }
                            Label { text: modelData.value; color: theme.action; font.bold: true; font.pixelSize: root.compact ? 14 : 19 }
                        }
                    }
                }
            }
        }
        TabBar {
            id: desktopTabs
            visible: !root.compact; Layout.fillWidth: true
            currentIndex: root.section
            onCurrentIndexChanged: if(visible && root.section !== currentIndex) root.section = currentIndex
            Repeater { model: root.labels; TabButton { required property string modelData; text: modelData } }
        }
        StackLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.margins: 8
            currentIndex: root.section < 2 ? 0 : root.section-1
            GridLayout {
                id: mapLayout
                columns: root.compact ? 1 : 2
                rowSpacing: 8; columnSpacing: 8
                Rectangle {
                    id: side
                    visible: !root.compact || root.detailsOpen
                    Layout.row: root.compact ? 1 : 0
                    Layout.column: root.compact || root.section === 0 ? 0 : 1
                    Layout.fillWidth: root.compact
                    Layout.preferredWidth: root.compact ? mapLayout.width : (root.section===0 ? 310 : 360)
                    Layout.preferredHeight: root.compact ? Math.min(290,mapLayout.height*0.52) : -1
                    Layout.fillHeight: !root.compact
                    color: theme.surface; border.color: theme.border; radius: 8
                    ScrollView {
                        anchors.fill: parent; anchors.margins: 8; clip: true
                        contentWidth: availableWidth
                        contentHeight: sideStack.implicitHeight
                        StackLayout {
                            id: sideStack
                            width: side.width-18
                            height: implicitHeight
                            currentIndex: root.section === 1 ? 1 : 0
                            RoutePanel { snapshot: root.snapshot; onIntent: action => root.intent(action) }
                            BriefingPanel { snapshot: root.snapshot; onIntent: action => root.intent(action) }
                        }
                    }
                }
                ColumnLayout {
                    Layout.row: 0; Layout.column: root.compact || root.section===1 ? 0 : 1
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 6
                    Loader {
                        id: mapLoader
                        Layout.fillWidth: true; Layout.fillHeight: true
                        Layout.minimumHeight: 100
                        sourceComponent: root.mapComponent
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Button {
                            text: root.profileOpen ? "Profil ausblenden" : "Streckenprofil anzeigen"
                            onClicked: root.profileOpen = !root.profileOpen
                        }
                        Item { Layout.fillWidth: true }
                        Button {
                            visible: root.compact
                            text: root.detailsOpen ? "Details einklappen" : "Details öffnen"
                            onClicked: root.detailsOpen = !root.detailsOpen
                        }
                    }
                    Loader {
                        visible: root.profileOpen
                        active: root.profileOpen
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.compact ? 118 : 195
                        sourceComponent: root.profileComponent
                    }
                }
            }
            PerformancePanel { snapshot: root.snapshot; compact: root.compact; onIntent: action => root.intent(action) }
            NavigationLog { snapshot: root.snapshot }
        }
        TabBar {
            id: phoneTabs
            visible: root.compact; Layout.fillWidth: true
            currentIndex: root.section
            onCurrentIndexChanged: if(visible && root.section !== currentIndex) root.section = currentIndex
            Repeater {
                model: ["Route","Briefing","Leistung","Log"]
                TabButton { required property string modelData; text: modelData; font.pixelSize: 12 }
            }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: root.compact ? 38 : 32
            color: theme.amberBackground
            Label {
                anchors.fill: parent; anchors.margins: 5
                text: (root.liveTrial?"TEST":"DEMO")+" · keine Flugfreigabe · " + root.snapshot.message
                color: theme.amber; wrapMode: Text.Wrap
                font.pixelSize: root.compact ? 10 : 12
                verticalAlignment: Text.AlignVCenter
            }
        }
    }
    onSectionChanged: {
        if(desktopTabs && desktopTabs.currentIndex !== section) desktopTabs.currentIndex=section
        if(phoneTabs && phoneTabs.currentIndex !== section) phoneTabs.currentIndex=section
    }
}
