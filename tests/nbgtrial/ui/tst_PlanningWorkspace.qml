import QtQuick
import QtTest
Item {
    id:root;width:900;height:760
    WorkspaceHarness{id:fixture}
    TestCase {
        name:"PlanningWorkspace";when:windowShown
        function matches(item,label,arr){
            // Look at concrete visible QML items, never the source strings.
            if(!item||!item.visible)return arr
            if(item.text===label&&item.width>0&&item.height>0){arr.push(item);return arr}
            const children=item.children||[]
            for(const child of children)matches(child,label,arr)
            return arr
        }
        function one(label){tryVerify(()=>matches(fixture.workspace,label,[]).length>0,3000,label);compare(matches(fixture.workspace,label,[]).length,1,label)}
        function shot(name){wait(200);grabImage(fixture.workspace).save(name+".png")}
        function test_empty(){
            fixture.editedLegs={};fixture.workspace.profileOpen=false;fixture.populated=false;fixture.width=360;fixture.height=740;fixture.workspace.selectSection(0)
            one("Noch keine Route");one("Wegpunkt suchen");one("Route");one("Briefing");one("Leistung");one("Navlog")
            compare(matches(fixture.workspace,"Reset",[]).length,0)
            verify(!fixture.view.isSynthetic);verify(!fixture.view.presentationError)
            verify(fixture.view.summary.distanceNM===null)
            shot("qt-empty-route")
            fixture.workspace.selectSection(2)
            const missingBar=findChild(fixture.workspace,"plannerFuelBar");verify(!!missingBar)
            tryVerify(()=>!missingBar.visible)
            fixture.workspace.selectSection(0)
        }
        function test_feedback_profile_and_start() {
            fixture.populated=true;fixture.editedLegs={};fixture.width=360;fixture.height=740
            fixture.workspace.selectSection(0);fixture.workspace.profileOpen=true
            wait(250)
            const graph=findChild(fixture.workspace,"plannerProfileGraph");verify(graph!==null)
            verify(fixture.view.phaseTrajectory.length===3)
            shot("qt-feedback-profile")
            const x=Math.round(graph.px(1)/2+graph.leftMargin/2),y=Math.round(graph.py(2500))
            mouseDrag(graph,x,y,0,-Math.round(graph.plotHeight*.15),Qt.LeftButton,Qt.NoModifier,100)
            tryVerify(()=>Number.isFinite(fixture.editedLegs["0"])&&fixture.editedLegs["0"]>2500,3000)
            compare(fixture.view.log[0].altitudeFt,fixture.editedLegs["0"])
            shot("qt-feedback-profile-edited")
            fixture.editedLegs={};fixture.workspace.profileOpen=false
            fixture.workspace.selectSection(2)
            const d=fixture.takeoffDialog
            d.init("takeoff",[{id:"01"}],"Synthetic field",true,120,1013.25,{oat:10,station:"XXXX"})
            d.edit("surface",2);d.edit("grassPct",20)
            tryVerify(()=>d.autoDraft!==null,3000)
            compare(d.autoDraft.needRollM,510);compare(d.autoDraft.needTotalM,660)
            d.width=336;wait(200);grabImage(d.contentItem.parent).save("qt-feedback-start-dialog.png")
            d.submit()
            tryVerify(()=>!!fixture.appliedRunway,3000)
            compare(fixture.appliedRunway.needTotalM,660)
        }
        function test_populated(){
            fixture.editedLegs={};fixture.workspace.profileOpen=false;fixture.populated=true;fixture.width=360;fixture.height=740;fixture.workspace.selectSection(0)
            tryVerify(()=>!!fixture.view.summary)
            verify(!fixture.view.isSynthetic);fuzzyCompare(fixture.view.summary.minutes,40,0.001)
            fuzzyCompare(fixture.view.fuel.requiredL,25.86,0.001)
            fuzzyCompare(fixture.view.mass.takeoffKg,564.56,0.001)
            compare(fixture.view.runway.takeoff.needRollM,425);compare(fixture.view.runway.takeoff.needTotalM,550)
            one("Test A → Test C");one("50,0 NM");one("40 min");one("25,9 l");one("Test A");one("Test C");one("Wegpunkt suchen");one("Streckenprofil")
            shot("qt-populated-route")
            fixture.workspace.selectSection(1);one("Streckenbriefing");shot("qt-populated-briefing")
            const weather=matches(fixture.workspace,"Wetter",[])[0]
            verify(!!weather);mouseClick(weather)
            one("METAR-Rohtext anzeigen");shot("qt-feedback-weather")
            fixture.workspace.selectSection(2);one("Startleistung");one("425 m / 900 m");one("550 m / 950 m");one("Pistendaten ergänzen");shot("qt-populated-start")
            const perf=findChild(fixture.workspace,"plannerPerformanceScroll");verify(perf!==null)
            const bar=findChild(fixture.workspace,"plannerFuelBar")
            const trip=findChild(fixture.workspace,"plannerFuelTrip"),reserve=findChild(fixture.workspace,"plannerFuelReserve")
            verify(!!bar&&!!trip&&!!reserve)
            tryVerify(()=>bar.visible&&bar.width>0&&trip.width>0&&reserve.width>0)
            fuzzyCompare(trip.width/bar.width,fixture.view.fuel.tripL/fixture.view.fuel.availableL,0.001)
            fuzzyCompare(reserve.width/bar.width,fixture.view.fuel.reserveL/fixture.view.fuel.availableL,0.001)
            fuzzyCompare(reserve.x,trip.width,0.01)
            verify(!findChild(fixture.workspace,"plannerFuelShortage").visible)
            perf.contentItem.contentY=Math.min(perf.contentHeight-perf.availableHeight,300);wait(150);one("Kraftstoff");one("24,1 l");shot("qt-populated-fuel")
            fixture.workspace.selectSection(3);one("Navigationslog · wahre Kurse");one("Planungsentwurf / PDF");shot("qt-populated-navlog")
            fixture.width=900;fixture.height=540;fixture.workspace.selectSection(2);perf.contentItem.contentY=0
            one("Startleistung");one("Kraftstoff");one("Masse & Schwerpunkt");shot("qt-populated-landscape")
        }
    }
}
