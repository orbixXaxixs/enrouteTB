import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ScrollView {
    id:root
    required property var snapshot
    required property bool compact
    signal intent(var action)
    clip:true;contentWidth:availableWidth;contentHeight:performanceGrid.implicitHeight
    property bool pendingRunwayFocus: false
    function focusRunway(){
        pendingRunwayFocus=true
        if(visible)runwayFocusTimer.restart()
    }
    onVisibleChanged:if(visible&&pendingRunwayFocus)runwayFocusTimer.restart()
    Timer{
        id:runwayFocusTimer;interval:80
        onTriggered:{
            if(!root.visible||!root.contentItem)return
            const f=root.contentItem
            f.contentY=root.compact?Math.max(0,Math.min(runwayCard.y,root.contentHeight-root.availableHeight)):0
            root.pendingRunwayFocus=false
        }
    }
    Theme{id:theme}
    GridLayout {
        id:performanceGrid
        width:root.availableWidth
        columns:root.compact?1:3;columnSpacing:8;rowSpacing:8
        Rectangle{
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1;Layout.preferredHeight:fuel.implicitHeight+24
            color:theme.surface;border.color:theme.border;radius:8
            ColumnLayout{
                id:fuel;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:12;spacing:10
                Label{text:"Kraftstoff";font.bold:true;font.pixelSize:18;color:theme.ink}
                Label{text:"Vorrat minus Gesamtbedarf";color:theme.muted;wrapMode:Text.Wrap;Layout.fillWidth:true}
                Label{text:State.fmt(root.snapshot.fuel.marginL,1,"l");font.pixelSize:32;font.bold:true;color:theme.action}
                Rectangle{
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:18;radius:4;color:theme.background
                    clip:true
                    Row{
                        anchors.fill:parent
                        visible:State.finite(root.snapshot.fuel.availableL)&&root.snapshot.fuel.availableL>0&&State.finite(root.snapshot.fuel.requiredL)&&
                            State.finite(root.snapshot.fuel.tripL)&&State.finite(root.snapshot.fuel.reserveL)
                        Rectangle{height:parent.height;width:parent.width*(State.barRatio(root.snapshot.fuel.tripL,root.snapshot.fuel.availableL)||0);color:theme.action}
                        Rectangle{height:parent.height;width:parent.width*Math.min(State.barRatio(root.snapshot.fuel.reserveL,root.snapshot.fuel.availableL)||0,1-(State.barRatio(root.snapshot.fuel.tripL,root.snapshot.fuel.availableL)||0));color:"#d4a84e"}
                    }
                }
                Repeater{
                    model:[{k:"Vorrat",v:root.snapshot.fuel.availableL},{k:"Verbrauch",v:root.snapshot.fuel.tripL},
                           {k:"Reserve / Ausweich",v:root.snapshot.fuel.reserveL},{k:"Gesamtbedarf",v:root.snapshot.fuel.requiredL}]
                    delegate:RowLayout{
                        required property var modelData
                        Layout.fillWidth:true
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.k;wrapMode:Text.Wrap;color:theme.muted}
                        Label{text:State.fmt(modelData.v,1,"l");font.bold:true;color:theme.ink}
                    }
                }
                Repeater{
                    model:root.snapshot.fuel.details||[]
                    delegate:RowLayout{
                        required property var modelData
                        Layout.fillWidth:true
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:modelData.label;wrapMode:Text.Wrap;color:theme.muted}
                        Label{text:State.fmt(modelData.value,1,"l");color:theme.ink}
                    }
                }
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.ink
                    visible:!State.finite(root.snapshot.fuel.tripL)&&State.finite(root.snapshot.fuel.cruiseEstimateL)
                    text:"Nur Reiseflug (Schätzung): "+State.fmt(root.snapshot.fuel.cruiseEstimateL,1,"l")}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber
                    visible:!!root.snapshot.fuel.allowanceEstimate
                    text:root.snapshot.fuel.allowanceEstimate?"Profil-Zeitpauschalen (unbestätigter Entwurf): "+
                        State.fmt(root.snapshot.fuel.allowanceEstimate.minutes,0,"min")+" · "+
                        State.fmt(root.snapshot.fuel.allowanceEstimate.litres,1,"l")+" ohne Rollen und Reserven.":""}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted
                    visible:!!root.snapshot.fuel.reserveBasis;text:root.snapshot.fuel.reserveBasis||""}
                Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Flugdaten bearbeiten";onClicked:root.intent({type:"input.open"})}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;text:"Beladung und Reserveanforderungen separat prüfen. Fehlende Werte werden nicht zu 0."}
            }
        }
        Rectangle{
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1;Layout.preferredHeight:mass.implicitHeight+24
            color:theme.surface;border.color:theme.border;radius:8
            ColumnLayout{
                id:mass;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:12;spacing:10
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Masse & Schwerpunkt";font.bold:true;font.pixelSize:18;color:theme.ink}
                Label{text:"Startmasse";color:theme.muted}
                Label{text:State.fmt(root.snapshot.mass.takeoffKg,0,"kg");font.pixelSize:32;font.bold:true;color:theme.action}
                Canvas {
                    id:cg;Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:145
                    Connections{target:root;function onSnapshotChanged(){cg.requestPaint()}}
                    onPaint:{
                        const c=getContext("2d");c.reset();c.fillStyle="#f8fbfc";c.fillRect(0,0,width,height)
                        const left=34,right=Math.max(left+1,width-8),bottom=height-20
                        const m=root.snapshot.mass
                        const pts=[[m.cgMm,m.takeoffKg,"Start"],[m.landingCgMm,m.landingKg,"Ziel"]]
                        const bounds=(m.shape||[]).concat(pts.filter(p=>State.finite(p[0])&&State.finite(p[1])))
                        let x0=0,x1=1,y0=0,y1=1
                        if(bounds.length){
                            x0=Math.min(...bounds.map(p=>p[0]));x1=Math.max(...bounds.map(p=>p[0]))
                            y0=Math.min(...bounds.map(p=>p[1]));y1=Math.max(...bounds.map(p=>p[1]))
                            const dx=Math.max(10,(x1-x0)*0.1),dy=Math.max(10,(y1-y0)*0.1)
                            x0-=dx;x1+=dx;y0-=dy;y1+=dy
                        }
                        function x(mm){return left+(right-left)*(mm-x0)/(x1-x0)}
                        function y(kg){return bottom-(bottom-10)*(kg-y0)/(y1-y0)}
                        c.font="10px sans-serif";c.textAlign="right"
                        if(!bounds.length){c.textAlign="center";c.fillStyle=theme.muted;c.fillText("Keine aktuelle Berechnung",width/2,height/2);return}
                        for(let i=0;i<5;i++){let kg=y0+(y1-y0)*i/4;c.strokeStyle="#dce6e6";c.beginPath();c.moveTo(left,y(kg));c.lineTo(right,y(kg));c.stroke();c.fillStyle="#637878";c.fillText(String(Math.round(kg)),left-3,y(kg)+3)}
                        c.textAlign="center";c.fillStyle="#637878"
                        for(let i=0;i<4;i++){let mm=x0+(x1-x0)*i/3;c.fillText(String(Math.round(mm)),x(mm),height-4)}
                        if(m.shape.length>2){c.beginPath();m.shape.forEach(function(p,i){if(i===0)c.moveTo(x(p[0]),y(p[1]));else c.lineTo(x(p[0]),y(p[1]))});c.closePath();c.fillStyle="#d4eae6";c.fill();c.strokeStyle=theme.action;c.stroke()}
                        pts.forEach(function(p){if(State.finite(p[0])&&State.finite(p[1])){c.fillStyle=theme.action;c.beginPath();c.arc(x(p[0]),y(p[1]),4,0,Math.PI*2);c.fill();c.textAlign="left";c.fillText(p[2],x(p[0])+6,y(p[1])-3)}})
                        if(!State.finite(m.takeoffKg)){c.textAlign="center";c.fillStyle=theme.muted;c.fillText("Keine aktuelle Berechnung",width/2,height/2)}
                    }
                }
                RowLayout{Layout.fillWidth:true;Layout.minimumWidth:0;Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Landemasse";color:theme.muted}
                    Label{text:State.fmt(root.snapshot.mass.landingKg,0,"kg");font.bold:true}}
                Button{Layout.fillWidth:true;Layout.minimumWidth:0;text:"Masse / Beladung bearbeiten";onClicked:root.intent({type:"input.open"})}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;text:(root.snapshot.isSynthetic?"Synthetische Profilgrenzen. ":"Eingegebene Profilgrenzen. ")+"Kein Handbuchnachweis. "+(root.snapshot.mass.status||"")}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;text:(root.snapshot.mass.issues||[]).join("\n")}
            }
        }
        Rectangle{
            id:runwayCard
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1;Layout.preferredHeight:runway.implicitHeight+24
            color:theme.surface;border.color:theme.border;radius:8
            readonly property var result:root.snapshot.runway[root.snapshot.runway.stage]
            ColumnLayout{
                id:runway;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:12;spacing:9
                Label{text:"Start & Landung";font.bold:true;font.pixelSize:18;color:theme.ink}
                TabBar{
                    id:stages;Layout.fillWidth:true
                    currentIndex:["takeoff","landing","alternate"].indexOf(root.snapshot.runway.stage)
                    onCurrentIndexChanged: if(currentIndex>=0&&["takeoff","landing","alternate"][currentIndex]!==root.snapshot.runway.stage)
                        root.intent({type:"runway.stage",stage:["takeoff","landing","alternate"][currentIndex]})
                    TabButton{text:"Start"}
                    TabButton{text:"Ziel"}
                    TabButton{text:"Ausweich"}
                }
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;text:runwayCard.result.runwayId||runwayCard.result.name;font.bold:true;color:theme.ink;wrapMode:Text.Wrap}
                Repeater{
                    model:[
                        {k:root.snapshot.runway.stage==="takeoff"?"Startrollstrecke / TORA":"Landerollstrecke",need:runwayCard.result.needRollM,available:runwayCard.result.availableRollM},
                        {k:root.snapshot.runway.stage==="takeoff"?"Startstrecke / TODA":"Landestrecke / LDA",need:runwayCard.result.needTotalM,available:runwayCard.result.availableTotalM}
                    ]
                    delegate:ColumnLayout{
                        required property var modelData
                        readonly property var ratio:State.barRatio(modelData.need,modelData.available)
                        Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:modelData.k;font.bold:true;color:theme.ink}
                        Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"Bedarf: "+State.fmt(modelData.need,0,"m")+(root.snapshot.runway.stage!=="takeoff"&&modelData.k==="Landerollstrecke"?"":"  /  Verfügbar: "+State.fmt(modelData.available,0,"m"));color:theme.muted}
                        Rectangle{
                            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:16;radius:4;color:theme.background;clip:true
                            Rectangle{anchors.left:parent.left;anchors.top:parent.top;height:parent.height;width:parent.width*(ratio===null?0:ratio);visible:ratio!==null;color:modelData.need>modelData.available?"#be5a50":theme.action;radius:4}
                        }
                    }
                }
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.amber;font.bold:true;text:runwayCard.result.comparisonStatus==="exceeds"?"Bedarf überschreitet verfügbare Strecke":runwayCard.result.comparisonStatus==="not-selected"?"Kein Ausweichplan":runwayCard.result.reasons.length?"Hinweise zur Referenz:":"Vergleich · keine Freigabe"}
                Repeater{
                    model:runwayCard.result.reasons
                    delegate:Label{required property string modelData;Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;text:"• "+modelData;color:theme.amber}
                }
                Button{Layout.fillWidth:true;Layout.minimumWidth:0;visible:root.snapshot.runway.stage!=="alternate";text:"Geprüfte Referenz eingeben";onClicked:root.intent({type:"runway.open",stage:root.snapshot.runway.stage})}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted;text:runwayCard.result.source||(runwayCard.result.profileReferenceCount?runwayCard.result.profileReferenceCount+" Profil-Referenzwerte vorhanden · im Referenzdialog ansehen":"Keine Handbuchreferenz.")}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted;visible:!!runwayCard.result.conditions;text:runwayCard.result.conditions||""}
                Label{Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;color:theme.muted;visible:!!runwayCard.result.distanceBasis;text:runwayCard.result.distanceBasis||""}
            }
        }
        RowLayout{
            Layout.columnSpan:root.compact?1:3;Layout.fillWidth:true;Layout.minimumWidth:0
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;text:"Entwurf speichern";onClicked:root.intent({type:"draft.save"})}
            Button{Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredWidth:1;text:"Planungsentwurf / PDF";onClicked:root.intent({type:"pdf.save"})}
        }
    }
}
