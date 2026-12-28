// SPDX-License-Identifier: GPL-3.0-or-later
// Local candidate for placement in src/qml/pages/nbgtrial/. Not run on Qt.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtPositioning
import akaflieg_freiburg.enroute
import "../../items"
import "../../items/WindForecastMath.js" as WindMath
import "../FlightPlanning.js" as OldPlanning
import "SimpleFlightPlan.js" as Engine
import "NbgProfileAdapter.js" as Profile
import "NbgRouteAdapter.js" as Route
import "NbgTrialBridge.js" as Bridge
import "PlanningState.js" as State
import "TrialPresentation.js" as Trial
import "RunwayReference.js" as Reference

Page {
    id: page
    title: qsTr("Neue Flugplanung – Test")
    property var initialPlan: ({})
    property bool initialized: false
    property int revision: 0
    property double nowEpoch: Date.now()/1000
    property var session: Bridge.sessionForRoute(State.demo(),[],null,{},"",0)
    property var template: Bridge.blankTemplate(Profile.adapt({},{}),{},null,null,null)
    readonly property var legacyProfile: OldPlanning.fromAircraft(Navigator.aircraft)
    readonly property string aircraftSnapshot: JSON.stringify(legacyProfile)
    readonly property var nativePath: Navigator.flightRoute.geoPath
    readonly property string routeIdentity: WindMath.routeKey(nativePath)
    readonly property var nativeRows: {
        const legs=Navigator.flightRoute.legs
        return Array.from(legs).map(l=>({name:l.startPoint.shortName+" → "+l.endPoint.shortName,
            distance:l.distance.toNM(),track:l.TC.toDEG()}))
    }
    readonly property var nativeNames: Array.from(Navigator.flightRoute.waypoints).map(w=>w.shortName)
    readonly property var cachedWeather: WindMath.decode(ForecastWindProvider.planningSnapshot)
    readonly property var route: Route.fromSnapshot(nativeRows,session.altitudeFt,session.legAltitudes,
        template.route.departureElevationFtMSL,template.route.arrivalElevationFtMSL,template.route.mode,routeIdentity)
    readonly property var wx: forecastForPlan()
    readonly property var calculationInput: Bridge.flightInput(session,template,route,routeIdentity,wx.wind,wx.key,nowEpoch)
    readonly property var calculation: Engine.calculate(calculationInput)
    readonly property var viewSnapshot: Trial.project(session,calculation,calculationInput)
    Timer{interval:30000;running:page.visible&&page.initialized;repeat:true;onTriggered:page.nowEpoch=Date.now()/1000}

    function dateLabel(epoch) {
        if(!Number.isFinite(epoch)||epoch<=0)return ""
        const d=new Date(epoch*1000)
        return Qt.formatDateTime(d,"dd.MM.yyyy HH:mm")
    }
    function initFromNative(resetProfile) {
        const pts=Navigator.flightRoute.waypoints
        const hasEnds=pts.length>=2
        // Native coordinate altitude is MSL metres as used by the existing page;
        // review before applying the fixed performance model.
        const ep=ForecastWindProvider.planningDepartureEpoch
        const h=ForecastWindProvider.planningAltitudeFeet
        const per=ForecastWindProvider.planningLegAltitudes||{}
        const dep=hasEnds&&Number.isFinite(pts[0].coordinate.altitude)?pts[0].coordinate.altitude/0.3048:null
        const dest=hasEnds&&Number.isFinite(pts[pts.length-1].coordinate.altitude)?pts[pts.length-1].coordinate.altitude/0.3048:null
        if(resetProfile){
            // Preserve only existing normalized, locally held values. No demo
            // profile, no default reserves or rates, no writes to Navigator.
            template=Bridge.blankTemplate(Profile.adapt(legacyProfile,{}),initialPlan,
                Number.isFinite(ep)&&ep>0?ep:null,dep,dest)
        }else{
            let t=JSON.parse(JSON.stringify(template))
            t.route.departureElevationFtMSL=dep;t.route.arrivalElevationFtMSL=dest
            t.plan.departureUtcSec=Number.isFinite(ep)&&ep>0?ep:null
            t.profile.phaseConditionsReviewed=false
            t.inputRevision=(t.inputRevision||0)+1
            template=t
        }
        session=Bridge.sessionForRoute(State.demo(),nativeNames,Number.isFinite(h)&&h>0?h:null,
            per,dateLabel(ep),++revision)
    }
    onRouteIdentityChanged: if(initialized)initFromNative(false)
    onAircraftSnapshotChanged: if(initialized)initFromNative(true)
    onCachedWeatherChanged: if(initialized&&template.wind.mode==="forecast"){
        let t=JSON.parse(JSON.stringify(template))
        t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1;template=t
    }
    // If the user goes back from the real route editor, adopt the current
    // selected planning date, route heights and the route again.
    onVisibleChanged: if(visible&&initialized)initFromNative(false)
    Component.onCompleted:{initFromNative(true);initialized=true}

    function forecastForPlan(){
        if(template.wind.mode!=="forecast")return {key:"",wind:template.wind}
        const d=cachedWeather, epoch=template.plan.departureUtcSec
        const selected=template.profile.cruiseProfiles.find(p=>p.id===template.plan.cruiseProfileId)
        const key=JSON.stringify([routeIdentity,d?d.downloaded:null,d?d.model:null,epoch,session.altitudeFt,
            session.legAltitudes,selected?selected.id:null,selected?selected.speed:null])
        // Existing provider performs geographic/time/height coverage checks.
        // Use the actually selected true speed. All samples must exist and
        // cached data must be fresh. No network request from this test page.
        if(!d||!WindMath.usable(d,nowEpoch,3)||!Number.isFinite(epoch)||epoch<nowEpoch-60||
            !selected||!selected.speed||selected.speed.basis!=="TAS"||!Number.isFinite(selected.speed.kt)||
            route.legs.length!==nativePath.length-1)return {key:key,wind:{mode:"forecast",validated:false}}
        const wp=WindMath.planRoute(d,nativePath,epoch,session.altitudeFt,session.legAltitudes,
            selected.speed.kt,selected.fuelLph,d.downloaded)
        if(!wp||!wp.ok||wp.rows.length!==route.legs.length)return {key:key,wind:{mode:"forecast",validated:false}}
        const samples=wp.rows.map((w,i)=>({legId:route.legs[i].id,fromDeg:w.wind.direction,speedKt:w.wind.speed}))
        // Average forecast along cruise and estimated cruise time is an
        // approximation; changing the route, altitude, departure or profile
        // resamples. The flight phases assume this same section wind.
        return {key:key,wind:Route.forecastFromSamples(route.legs,samples,
            {validated:true,weatherKey:key,validUntilEpochSec:d.downloaded+10800,
                source:d.model+" · vorhandener Cache / Reiseflug-Stichproben (Schätzung)"})}
    }

    function dispatch(action){
        if(action.type==="native.routeEdit"){Global.stackView.push(Qt.resolvedUrl("../FlightRouteEditor.qml"),{initialWindTab:true});return}
        if(action.type==="input.open"){inputDialog.open();return}
        if(action.type==="input.set"){template=Trial.applyInput(template,action.path,action.value);return}
        if(action.type==="runway.open"){runwayDialog.init(action.stage);return}
        if(action.type==="runway.apply"){template=Reference.install(template,calculationInput,calculation,action.stage,action.draft).template;return}
        if(action.type==="demo.reset"){initFromNative(true);return}
        if(["altitude.common","altitude.leg","route.selectLeg","runway.stage","briefing.select"].includes(action.type)){
            const prev=session
            session=State.transition(session,action).state
            if(session.revision!==prev.revision){
                let t=JSON.parse(JSON.stringify(template))
                t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1
                template=t
            }
        }
        // Native route editing is deliberately in the existing Enroute editor.
        // No guessed GPS coordinates, profile persistence or mutation of native state.
    }
    header: PageHeader {
        height:56+SafeInsets.top
        leftPadding:SafeInsets.left;rightPadding:SafeInsets.right;topPadding:SafeInsets.top
        RowLayout{
            anchors.fill:parent
            ToolButton{text:"‹";Accessible.name:"Zurück zur bisherigen Flugplanung";onClicked:Global.stackView.pop()}
            Label{Layout.fillWidth:true;text:page.title;font.pixelSize:20;elide:Text.ElideRight}
            Button{text:"Route & Wind";onClicked:page.dispatch({type:"native.routeEdit"})}
        }
    }
    PlanningWorkspace {
        anchors.fill:parent;anchors.leftMargin:SafeInsets.left;anchors.rightMargin:SafeInsets.right;anchors.bottomMargin:SafeInsets.bottom
        snapshot:page.viewSnapshot;experimentalInputButton:true
        mapComponent: Component {
            Item{
                FlightMap {
                    anchors.fill:parent
                    visible:page.nativePath.length>=2
                    center:page.nativePath.length? page.nativePath[0] : QtPositioning.coordinate(0,0)
                    zoomLevel:9
                }
                Label{anchors.centerIn:parent;visible:page.nativePath.length<2;text:"Route in Enroute anlegen"}
            }
        }
        profileComponent: Component {
            DemoProfile{snapshot:page.viewSnapshot;onIntent:action=>page.dispatch(action)}
        }
        onIntent:action=>page.dispatch(action)
    }
    TrialInputDialog{
        id:inputDialog;template:page.template
        onEdit:function(path,value){page.dispatch({type:"input.set",path:path,value:value})}
    }
    TrialRunwayDialog{
        id:runwayDialog;input:page.calculationInput;calculation:page.calculation;synthetic:false
        onApplyReference:function(stage,draft){page.dispatch({type:"runway.apply",stage:stage,draft:draft})}
    }
}
