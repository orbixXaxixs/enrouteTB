// SPDX-License-Identifier: GPL-3.0-or-later
// Local candidate for placement in src/qml/pages/nbgtrial/. Not run on Qt.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtPositioning
import QtLocation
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
    title: qsTr("Flugplanung")
    property angle staticAngle
    property speed staticSpeed
    property string adoptedRoute: ""
    property bool syncingNative: false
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
    readonly property var viewSnapshot: {
        const view=Trial.project(session,calculation,calculationInput)
        if(wx.reason){view.windSummary=wx.reason;view.briefing.weather=wx.reason}
        return view
    }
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
        const heights=Bridge.nativeHeights(routeIdentity,ForecastWindProvider.planningRouteKey,
            ForecastWindProvider.planningAltitudeFeet,ForecastWindProvider.planningLegAltitudes,Math.max(0,pts.length-1))
        const dep=hasEnds&&Number.isFinite(pts[0].coordinate.altitude)?pts[0].coordinate.altitude/0.3048:null
        const dest=hasEnds&&Number.isFinite(pts[pts.length-1].coordinate.altitude)?pts[pts.length-1].coordinate.altitude/0.3048:null
        const epoch=Number.isFinite(ep)&&ep>0?ep:null
        const routeChanged=adoptedRoute!==routeIdentity
        const wind=Bridge.nativeWind(routeIdentity,ForecastWindProvider.planningRouteKey,
            ForecastWindProvider.planningWindMode,Navigator.wind.directionFrom.toDEG(),Navigator.wind.speed.toKN(),
            routeChanged?null:template.wind)
        let t=resetProfile?Bridge.blankTemplate(Profile.adapt(legacyProfile,{}),initialPlan,epoch,dep,dest):JSON.parse(JSON.stringify(template))
        // Preserve the fields required by the input dialog even in forecast mode.
        t.wind=Object.assign({},t.wind,wind)
        if(!t.wind.manual)t.wind.manual={fromDeg:null,speedKt:null,source:"Manuelle Eingabe"}
        const changed=resetProfile||routeChanged||!Bridge.sameHeights(session,heights)||
            t.plan.departureUtcSec!==epoch||JSON.stringify(t.wind)!==JSON.stringify(template.wind)
        if(changed){
            t.route.departureElevationFtMSL=dep;t.route.arrivalElevationFtMSL=dest
            t.plan.departureUtcSec=epoch;t.profile.phaseConditionsReviewed=false
            t.inputRevision=(t.inputRevision||0)+1;template=t
            let next=Bridge.sessionForRoute(State.demo(),nativeNames,heights.commonFt,
                heights.legAltitudes,dateLabel(ep),session.revision+1)
            if(!routeChanged){next.selectedLeg=session.selectedLeg;next.runway.stage=session.runway.stage}
            session=next;adoptedRoute=routeIdentity
        }
    }
    function writeNativeHeights(){
        syncingNative=true
        try{
            if(ForecastWindProvider.planningRouteKey!==routeIdentity&&ForecastWindProvider.planningWindMode==="manual")
                ForecastWindProvider.planningWindMode="none"
            ForecastWindProvider.planningRouteKey=routeIdentity
            if(State.finite(session.altitudeFt))ForecastWindProvider.planningAltitudeFeet=session.altitudeFt
            ForecastWindProvider.planningLegAltitudes=Object.assign({},session.legAltitudes)
        }finally{syncingNative=false}
    }
    function writeNativeWind(){
        writeNativeHeights()
        const w=template.wind
        syncingNative=true
        try{
            if(w.mode==="forecast"||w.mode==="none"){
                ForecastWindProvider.planningRouteKey=routeIdentity
                ForecastWindProvider.planningWindMode=w.mode
            }else if(w.mode==="stillAir"||(w.mode==="manual"&&State.finite(w.manual.fromDeg)&&State.finite(w.manual.speedKt)&&w.manual.speedKt<=Navigator.wind.maxWindSpeed.toKN())){
                const calm=w.mode==="stillAir"
                let native=Navigator.wind
                native.directionFrom=staticAngle.fromDEG(calm?0:w.manual.fromDeg)
                native.speed=staticSpeed.fromKN(calm?0:w.manual.speedKt)
                Navigator.wind=native
                ForecastWindProvider.planningRouteKey=routeIdentity
                ForecastWindProvider.planningWindMode="manual"
            }else{
                ForecastWindProvider.planningWindMode="none"
            }
        }finally{syncingNative=false}
    }
    onRouteIdentityChanged: if(initialized)Qt.callLater(function(){if(!syncingNative)initFromNative(false)})
    onAircraftSnapshotChanged: if(initialized)initFromNative(true)
    onCachedWeatherChanged: if(initialized&&template.wind.mode==="forecast"){
        let t=JSON.parse(JSON.stringify(template))
        t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1;template=t
    }
    // If the user goes back from the real route editor, adopt the current
    // selected planning date, route heights and the route again.
    onVisibleChanged: if(visible&&initialized)Qt.callLater(function(){if(visible&&!syncingNative)initFromNative(false)})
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
        function missing(reason){return {key:key,wind:{mode:"forecast",validated:false},reason:reason}}
        if(!Number.isFinite(epoch)||epoch<nowEpoch-60)return missing("Abflugzeit im Winddialog aktualisieren")
        if(!d||!WindMath.usable(d,nowEpoch,3))return missing("Winddaten fehlen oder sind veraltet – im Winddialog abrufen")
        if(!selected||!selected.speed||selected.speed.basis!=="TAS"||!Number.isFinite(selected.speed.kt))return missing("Reisegeschwindigkeit (TAS) fehlt")
        if(route.legs.length!==nativePath.length-1)return missing("Route unvollständig")
        const wp=WindMath.planRoute(d,nativePath,epoch,session.altitudeFt,session.legAltitudes,
            selected.speed.kt,selected.fuelLph,d.downloaded)
        if(!wp||!wp.ok||wp.rows.length!==route.legs.length)return missing("Wind nicht berechenbar – Route, Höhe, Zeit und Wetterabdeckung prüfen")
        const samples=wp.rows.map((w,i)=>({legId:route.legs[i].id,fromDeg:w.wind.direction,speedKt:w.wind.speed}))
        // Average forecast along cruise and estimated cruise time is an
        // approximation; changing the route, altitude, departure or profile
        // resamples. The flight phases assume this same section wind.
        return {key:key,wind:Route.forecastFromSamples(route.legs,samples,
            {validated:true,weatherKey:key,validUntilEpochSec:d.downloaded+10800,
                source:d.model+" · vorhandener Cache / Reiseflug-Stichproben (Schätzung)"})}
    }

    function dispatch(action){
        if(action.type==="native.routeEdit"||action.type==="native.windEdit"){
            // Persist shared heights before opening either tab of the existing editor.
            writeNativeHeights()
            Global.stackView.push(Qt.resolvedUrl("../FlightRouteEditor.qml"),{initialWindTab:action.type==="native.windEdit"});return
        }
        if(action.type==="input.open"){inputDialog.open();return}
        if(action.type==="input.set"){
            const next=Trial.applyInput(template,action.path,action.value)
            if(next===template)return
            template=next
            if(action.path.indexOf("wind.")===0)writeNativeWind()
            return
        }
        if(action.type==="runway.open"){runwayDialog.init(action.stage);return}
        if(action.type==="runway.apply"){template=Reference.install(template,calculationInput,calculation,action.stage,action.draft).template;return}
        if(action.type==="demo.reset"){initFromNative(true);return}
        if(["altitude.common","altitude.leg","altitude.clearOverrides","route.selectLeg","runway.stage","briefing.select"].includes(action.type)){
            const prev=session
            session=State.transition(session,action).state
            if(session.revision!==prev.revision){
                writeNativeHeights()
                let t=JSON.parse(JSON.stringify(template))
                t.profile.phaseConditionsReviewed=false;t.inputRevision=(t.inputRevision||0)+1
                template=t
            }
        }
        // No profile persistence or mutation of native aircraft data.
    }
    header: PageHeader {
        height:56+SafeInsets.top
        leftPadding:SafeInsets.left;rightPadding:SafeInsets.right;topPadding:SafeInsets.top
        RowLayout{
            anchors.fill:parent
            ToolButton{text:"‹";Accessible.name:"Zurück zur bisherigen Flugplanung";onClicked:Global.stackView.pop()}
            Label{Layout.fillWidth:true;text:page.title;font.pixelSize:20;elide:Text.ElideRight}
            ToolButton{text:"Wind";onClicked:page.dispatch({type:"native.windEdit"})}
            ToolButton{text:"Daten";onClicked:page.dispatch({type:"input.open"})}
        }
    }
    PlanningWorkspace {
        anchors.fill:parent;anchors.leftMargin:SafeInsets.left;anchors.rightMargin:SafeInsets.right;anchors.bottomMargin:SafeInsets.bottom
        snapshot:page.viewSnapshot;experimentalInputButton:false
        mapComponent: Component {
            Item {
                id: mapPane
                Plugin {
                    id: mapPlugin
                    name: "maplibre"
                    PluginParameter { name: "maplibre.map.styles"; value: GeoMapProvider.styleFileURL }
                }
                function fitRoute(){
                    if(!flightMap.mapReady||page.nativePath.length===0||width<1||height<1)return
                    const points=Array.from(page.nativePath)
                    if(points.length<2){flightMap.center=points[0];flightMap.zoomLevel=10;return}
                    let lat=0,sinLon=0,cosLon=0
                    points.forEach(p=>{lat+=p.latitude;sinLon+=Math.sin(p.longitude*Math.PI/180);cosLon+=Math.cos(p.longitude*Math.PI/180)})
                    const middle=QtPositioning.coordinate(lat/points.length,Math.atan2(sinLon,cosLon)*180/Math.PI)
                    flightMap.center=middle
                    let maxDistance=0
                    points.forEach(p=>{maxDistance=Math.max(maxDistance,middle.distanceTo(p))})
                    // Fit conservative route radius about the centre, not just a fixed zoom.
                    flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,Math.min(flightMap.maximumZoomLevel,
                        Math.log2(Math.max(1,Math.min(width,height))*40075016*Math.max(0.1,Math.cos(middle.latitude*Math.PI/180))/(512*Math.max(1000,maxDistance)*2.5))))
                }
                FlightMap {
                    id: flightMap
                    anchors.fill: parent
                    visible: page.nativePath.length>=1
                    center: page.nativePath.length? page.nativePath[0] : QtPositioning.coordinate(0,0)
                    zoomLevel: 9
                    Component.onCompleted: plugin=mapPlugin
                    Connections {
                        target: flightMap
                        function onMapReadyChanged(){if(flightMap.mapReady)mapPane.fitRoute()}
                    }
                    DragHandler {
                        target:null
                        onActiveTranslationChanged:function(delta){if(active&&!mapPinch.active)flightMap.pan(-delta.x,-delta.y)}
                    }
                    PinchHandler {
                        id:mapPinch
                        target:null
                        property real startZoom
                        onActiveChanged: if(active)startZoom=flightMap.zoomLevel
                        onScaleChanged: flightMap.zoomLevel=Math.max(flightMap.minimumZoomLevel,
                            Math.min(flightMap.maximumZoomLevel,startZoom+Math.log2(activeScale)))
                    }
                }
                Connections { target:page; function onRouteIdentityChanged(){Qt.callLater(mapPane.fitRoute)} }
                Label {
                    anchors.centerIn:parent;width:parent.width-24;horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap
                    visible:page.nativePath.length===0||!flightMap.mapReady
                    text:page.nativePath.length===0?"Route in Enroute anlegen":flightMap.error!==Map.NoError?
                        "Karte nicht verfügbar: "+flightMap.errorString:"Enroute-Karte wird geladen…"
                }
                Button {
                    anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6
                    visible:flightMap.mapReady&&page.nativePath.length>0;text:"Zentrieren";font.pixelSize:11;onClicked:mapPane.fitRoute()
                }
                Button {
                    anchors.left:parent.left;anchors.bottom:parent.bottom;anchors.margins:6
                    text:"Route bearbeiten";font.pixelSize:11;onClicked:page.dispatch({type:"native.routeEdit"})
                }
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
