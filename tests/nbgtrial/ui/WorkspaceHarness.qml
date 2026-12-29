import QtQuick
import QtQuick.Controls
import "../../../src/qml/pages/nbgtrial" as TrialUI
import "../../../src/qml/pages/nbgtrial/PlanningState.js" as State
import "../../../src/qml/pages/nbgtrial/NbgProfileAdapter.js" as Profile
import "../../../src/qml/pages/nbgtrial/NbgRouteAdapter.js" as Route
import "../../../src/qml/pages/nbgtrial/NbgTrialBridge.js" as Bridge
import "../../../src/qml/pages/nbgtrial/SimpleFlightPlan.js" as Engine
import "../../../src/qml/pages/nbgtrial/TrialPresentation.js" as Trial
import "../../../src/qml/pages/nbgtrial/RunwayReference.js" as Reference
import "NativeFixture.js" as Fixture
Item {
    id:root
    width:360;height:740
    property bool populated:true
    property var editedLegs:({})
    readonly property var nativeProfile:Profile.adapt(populated?Fixture.profile():{},{nativeProfile:true})
    readonly property var session:Bridge.sessionForRoute(State.demo(),populated?["Test A","Test B","Test C"]:[],populated?2500:null,editedLegs,populated?"10:00":"",0)
    readonly property var template: {
        const t=Bridge.blankTemplate(nativeProfile,populated?{front:120,bag:10,fuel1:50,extraPct:5}:{},10000,populated?500:null,populated?500:null)
        if(populated){t.plan.fuel.holdingMin=0;t.plan.fuel.alternateMode="none"}
        return t
    }
    readonly property var input: {
        const r=Route.fromSnapshot(populated?Fixture.legs():[],session.altitudeFt,session.legAltitudes,500,500,template.route.mode,populated?"synthetic":"")
        return Bridge.flightInput(session,template,r,populated?"synthetic":"",populated?{mode:"stillAir",explicit:true}:{mode:"none"},"",10000,1013.25)
    }
    readonly property var calculated: {
        const c=Engine.calculate(input)
        if(!populated||!c.mass.takeoff)return c
        const d={planKey:input.context.planKey,massKg:c.mass.takeoff.massKg,runwayId:"01",safetyPct:25,declaredReviewed:true,declaredSource:"SYNTHETISCH",toraM:900,todaM:950}
        const ref=Reference.tableDraft(d,"takeoff",input.profile,c,{height:200,temp:10,head:5,cross:0,gustDifferent:false,slope:0,surface:1})
        if(!ref)throw Error("Synthetic runway reference not found")
        ref.corrected=true
        const installed=Reference.install(input,input,c,"takeoff",ref,true)
        if(installed.errors.length)throw Error(installed.errors.join("; "))
        return Engine.calculate(installed.template)
    }
    readonly property var view: {
        const v=Trial.project(session,calculated,input)
        const visual=Engine.visualTrajectory(input,calculated,null)
        v.phaseTrajectory=visual.phases;v.phaseTrajectoryKind=visual.kind;v.phaseTrajectoryLabel=visual.label
        v.routeKey="synthetic-ui"
        v.briefingLocations=populated?[{index:0,role:"Start",name:"Test A",station:"XXXX",exact:false,time:"2026-01-01T10:00:00Z",
            metar:"METAR XXXX 011000Z 24012G22KT 8000 -RA BKN014 08/04 Q1012",
            decoded:Bridge.decodeMetar("METAR XXXX 011000Z 24012G22KT 8000 -RA BKN014 08/04 Q1012").lines}]:[]
        return v
    }
    property alias workspace:workspace
    property alias takeoffDialog:takeoffDialog
    property var appliedRunway:null
    TrialUI.TrialRunwayDialog {
        id:takeoffDialog;input:root.input;calculation:root.calculated
        profileRows:JSON.parse(root.nativeProfile.runwayTableJson||"[]")
        onApplyReference:(stage,draft)=>root.appliedRunway=draft
    }
    TrialUI.PlanningWorkspace {
        id:workspace;objectName:"workspace";anchors.fill:parent;snapshot:root.view
        mapComponent:Component{Rectangle{color:"#e3ece7";Text{anchors.centerIn:parent;text:"Synthetische Kartentestfläche";color:"#23686b"}}}
        profileComponent:Component{TrialUI.DemoProfile{
            snapshot:root.view;qnh:1013.25;loaded:true
            samples:root.populated?Array.from({length:51},(_,i)=>({distance:i,terrain:250+Math.sin(i*.25)*150,spaces:
                (i>=5&&i<=23?[{name:"TEST WEST",category:"C",lower:"2500 ft MSL",upper:"FL 100"}]:[]).concat(i>=26&&i<=42?[{name:"TEST OST",category:"D",lower:"SFC",upper:"3500 ft MSL"}]:[])})):[]
            onIntent:action=>{if(action.type==="altitude.leg"){const next=Object.assign({},root.editedLegs);next[String(action.index)]=action.ft;root.editedLegs=next}}
        }}
    }
}
