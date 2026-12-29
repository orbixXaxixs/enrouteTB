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
            fixture.populated=false;fixture.width=360;fixture.height=740;fixture.workspace.selectSection(0)
            one("Noch keine Route");one("Wegpunkt suchen");one("Route");one("Briefing");one("Leistung");one("Navlog")
            compare(matches(fixture.workspace,"Reset",[]).length,0)
            verify(!fixture.view.isSynthetic);verify(!fixture.view.presentationError)
            verify(fixture.view.summary.distanceNM===null)
            shot("qt-empty-route")
        }
        function test_populated(){
            fixture.populated=true;fixture.width=360;fixture.height=740;fixture.workspace.selectSection(0)
            tryVerify(()=>!!fixture.view.summary)
            verify(!fixture.view.isSynthetic);fuzzyCompare(fixture.view.summary.minutes,40,0.001)
            fuzzyCompare(fixture.view.fuel.requiredL,25.86,0.001)
            fuzzyCompare(fixture.view.mass.takeoffKg,564.56,0.001)
            compare(fixture.view.runway.takeoff.needRollM,425);compare(fixture.view.runway.takeoff.needTotalM,550)
            one("Test A → Test C");one("50,0 NM");one("40 min");one("25,9 l");one("Test A");one("Test C");one("Wegpunkt suchen");one("Streckenprofil")
            shot("qt-populated-route")
            fixture.workspace.selectSection(1);one("Streckenbriefing");shot("qt-populated-briefing")
            fixture.workspace.selectSection(2);one("Startleistung");one("425 m / 900 m");one("550 m / 950 m");one("Pistendaten ergänzen");shot("qt-populated-start")
            const perf=findChild(fixture.workspace,"plannerPerformanceScroll");verify(perf!==null)
            perf.contentItem.contentY=Math.min(perf.contentHeight-perf.availableHeight,300);wait(150);one("Kraftstoff");one("24,1 l");shot("qt-populated-fuel")
            fixture.workspace.selectSection(3);one("Navigationslog · wahre Kurse");one("Planungsentwurf / PDF");shot("qt-populated-navlog")
            fixture.width=900;fixture.height=540;fixture.workspace.selectSection(2);perf.contentItem.contentY=0
            one("Startleistung");one("Kraftstoff");one("Masse & Schwerpunkt");shot("qt-populated-landscape")
        }
    }
}
