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
    readonly property var nativeProfile:Profile.adapt(populated?Fixture.profile():{},{nativeProfile:true})
    readonly property var session:Bridge.sessionForRoute(State.demo(),populated?["Test A","Test B","Test C"]:[],populated?2500:null,{},populated?"10:00":"",0)
    readonly property var template: {
        const t=Bridge.blankTemplate(nativeProfile,populated?{front:120,bag:10,fuel1:50,extraPct:5}:{},10000,populated?500:null,populated?500:null)
        if(populated){t.plan.fuel.holdingMin=0;t.plan.fuel.alternateMode="none"}
        return t
    }
    readonly property var input: {
        const r=Route.fromSnapshot(populated?Fixture.legs():[],session.altitudeFt,{},500,500,template.route.mode,populated?"synthetic":"")
        return Bridge.flightInput(session,template,r,populated?"synthetic":"",populated?{mode:"stillAir",explicit:true}:{mode:"none"},"",10000,1013.25)
    }
    readonly property var calculated: {
        const c=Engine.calculate(input)
        if(!populated)return c
        const d={planKey:input.context.planKey,massKg:c.mass.takeoff.massKg,runwayId:"01",safetyPct:25,declaredReviewed:true,declaredSource:"SYNTHETISCH",toraM:900,todaM:950}
        const ref=Reference.tableDraft(d,"takeoff",input.profile,c,{height:200,temp:10,head:5,cross:0,gustDifferent:false,slope:0,surface:1})
        if(!ref)throw Error("Synthetic runway reference not found")
        ref.corrected=true
        const installed=Reference.install(input,input,c,"takeoff",ref,true)
        if(installed.errors.length)throw Error(installed.errors.join("; "))
        return Engine.calculate(installed.template)
    }
    readonly property var view:Trial.project(session,calculated,input)
    property alias workspace:workspace
    TrialUI.PlanningWorkspace {
        id:workspace;objectName:"workspace";anchors.fill:parent;snapshot:root.view
        mapComponent:Component{Rectangle{color:"#e3ece7";Text{anchors.centerIn:parent;text:"Synthetische Kartentestfläche";color:"#23686b"}}}
        profileComponent:Component{TrialUI.DemoProfile{snapshot:root.view}}
    }
}
