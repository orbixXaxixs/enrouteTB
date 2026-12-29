import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ScrollView {
    id:root;objectName:"plannerPerformanceScroll"
    required property var snapshot
    required property bool compact
    signal intent(var action)
    clip:true;contentWidth:availableWidth;contentHeight:cards.implicitHeight+16
    ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
    property bool detailsExpanded:false
    property bool runwayGraphic:false
    function focusRunway(){Qt.callLater(function(){if(root.contentItem)root.contentItem.contentY=0})}
    Theme{id:theme}
    GridLayout {
        id:cards;x:8;y:8;width:Math.max(1,root.availableWidth-16)
        columns:root.compact?1:3;columnSpacing:8;rowSpacing:8
        Rectangle {
            id:runwayCard
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1
            implicitHeight:runway.implicitHeight+20;color:theme.surface;border.color:theme.border;radius:8
            readonly property var result:root.snapshot.runway.takeoff
            readonly property var plot:State.runwayGraph(result)
            ColumnLayout {
                id:runway;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10;spacing:7
                RowLayout{
                    Layout.fillWidth:true
                    Label{Layout.fillWidth:true;text:"Startleistung";font.bold:true;font.pixelSize:18;color:theme.ink}
                    ToolButton{visible:runwayCard.plot!==null;text:root.runwayGraphic?"Zahlen":"Grafik";onClicked:root.runwayGraphic=!root.runwayGraphic}
                }
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;text:root.snapshot.waypoints.length?root.snapshot.waypoints[0].name+(runwayCard.result.runwayId?" · "+runwayCard.result.runwayId:""):"Startplatz fehlt"}
                Repeater {
                    model:root.runwayGraphic&&runwayCard.plot?[]:[{k:"Startrollstrecke / TORA",need:runwayCard.result.needRollM,available:runwayCard.result.availableRollM},
                           {k:"Startstrecke / TODA",need:runwayCard.result.needTotalM,available:runwayCard.result.availableTotalM}]
                    delegate:ColumnLayout {
                        required property var modelData
                        readonly property var ratio:State.barRatio(modelData.need,modelData.available)
                        Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData.k;font.bold:true;color:theme.ink;font.pixelSize:13}
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:State.fmt(modelData.need,0,"m")+" / "+State.fmt(modelData.available,0,"m");color:theme.action;font.bold:true;font.pixelSize:20}
                        Rectangle{visible:State.finite(modelData.need);Layout.fillWidth:true;implicitHeight:12;radius:4;color:theme.border;clip:true
                            Rectangle{anchors.left:parent.left;anchors.top:parent.top;height:parent.height;width:parent.width*(ratio===null?Math.min(1,modelData.need/Math.max(1,runwayCard.result.needTotalM||modelData.need)):ratio);color:ratio!==null&&modelData.need>modelData.available?"#bd5549":theme.action;radius:4}}
                    }
                }
                ColumnLayout {
                    visible:root.runwayGraphic&&runwayCard.plot!==null
                    Layout.fillWidth:true;spacing:5
                    Label{Layout.fillWidth:true;color:theme.muted;font.pixelSize:11;text:"Streckenvergleich · gleicher Maßstab"}
                    Repeater{
                        model:root.runwayGraphic&&runwayCard.plot?runwayCard.plot.rows:[]
                        delegate:ColumnLayout{
                            required property var modelData
                            Layout.fillWidth:true;spacing:3
                            RowLayout{
                                Layout.fillWidth:true
                                Label{Layout.fillWidth:true;font.bold:true;text:modelData.name;color:theme.ink}
                                Label{font.bold:true;color:modelData.exceeds?"#ad463b":theme.action;text:State.fmt(modelData.need,0,"m")+" / "+State.fmt(modelData.available,0,"m")}
                            }
                            Item{
                                Layout.fillWidth:true;Layout.preferredHeight:30
                                // Only actual published/entered distances get a runway rail.
                                Rectangle{
                                    visible:modelData.availableFraction!==null
                                    anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                                    height:26;width:parent.width*(modelData.availableFraction??0);radius:3;color:"#52696a"
                                    Rectangle{anchors.left:parent.left;anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;height:1;color:"#dce6e6"}
                                }
                                Rectangle{
                                    anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                                    height:12;width:parent.width*modelData.needFraction;radius:2
                                    color:modelData.exceeds?"#bd5549":"#22a39b"
                                    Rectangle{anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;width:3;height:26;color:theme.ink}
                                }
                            }
                            Label{visible:modelData.available===null;text:"Verfügbare Distanz fehlt";color:theme.muted;font.pixelSize:11}
                        }
                    }
                    RowLayout{
                        Layout.fillWidth:true
                        Label{text:"0 m";font.pixelSize:11;color:theme.muted}
                        Item{Layout.fillWidth:true}
                        Label{text:runwayCard.plot?State.fmt(runwayCard.plot.scale,0,"m"):"";font.pixelSize:11;color:theme.muted}
                    }
                    RowLayout{
                        Layout.fillWidth:true
                        Rectangle{width:12;height:8;radius:2;color:"#22a39b"}
                        Label{text:"Bedarf";font.pixelSize:11;color:theme.muted}
                        Rectangle{width:12;height:8;radius:2;color:"#52696a"}
                        Label{Layout.fillWidth:true;text:"Verfügbar";font.pixelSize:11;color:theme.muted}
                    }
                }
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.amber;font.pixelSize:12
                    text:runwayCard.result.comparisonStatus==="exceeds"?"Bedarf überschreitet verfügbare Strecke":runwayCard.result.estimateOnly?"FL95-Startstreckenschätzung · kein Handbuchnachweis":!State.finite(runwayCard.result.needTotalM)?"Startbedingungen und Handbuchwerte ergänzen.":!State.finite(runwayCard.result.availableTotalM)?"Veröffentlichte Pistenstrecken fehlen.":"Rechnerischer Vergleich"}
                Button{Layout.fillWidth:true;text:"Pistendaten ergänzen";onClicked:root.intent({type:"runway.open",stage:"takeoff"})}
                Label{visible:!!runwayCard.result.source;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11;color:theme.muted;text:runwayCard.result.source||""}
            }
        }
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1
            implicitHeight:fuel.implicitHeight+20;color:theme.surface;border.color:theme.border;radius:8
            ColumnLayout {
                id:fuel;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10;spacing:6
                Label{Layout.fillWidth:true;text:"Kraftstoff";font.bold:true;font.pixelSize:18;color:theme.ink}
                Rectangle {
                    id:fuelBar;objectName:"plannerFuelBar"
                    readonly property var parts:State.fuelBarParts(root.snapshot.fuel)
                    visible:parts!==null
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:18
                    color:theme.border;radius:4;clip:true
                    Accessible.name:"Kraftstoffdiagramm: Verbrauch, Reserve / Ausweich und Überschuss. Fehlmenge rot markiert."
                    Row {
                        anchors.fill:parent;spacing:0
                        Rectangle{objectName:"plannerFuelTrip";height:parent.height;width:parent.width*(fuelBar.parts?fuelBar.parts.trip:0);color:theme.action}
                        Rectangle{objectName:"plannerFuelReserve";height:parent.height;width:parent.width*(fuelBar.parts?fuelBar.parts.reserve:0);color:"#d4a84e"}
                    }
                    Rectangle {
                        objectName:"plannerFuelShortage"
                        visible:fuelBar.parts!==null&&fuelBar.parts.shortage>0
                        x:parent.width*(fuelBar.parts?fuelBar.parts.stock:0)
                        width:parent.width*(fuelBar.parts?fuelBar.parts.shortage:0)
                        height:parent.height;color:"#66bd5549";border.color:"#ad463b";border.width:2
                    }
                }
                Label{Layout.fillWidth:true;text:"Vorrat minus Gesamtbedarf";color:theme.muted;font.pixelSize:12}
                Label{Layout.fillWidth:true;text:State.fmt(root.snapshot.fuel.marginL,1,"l");font.pixelSize:26;font.bold:true;color:State.finite(root.snapshot.fuel.marginL)&&root.snapshot.fuel.marginL<0?"#ad463b":theme.action}
                Repeater{
                    model:[{k:"Vorrat",v:root.snapshot.fuel.availableL},{k:"Verbrauch",v:root.snapshot.fuel.tripL,swatch:theme.action},{k:"Reserve / Ausweich",v:root.snapshot.fuel.reserveL,swatch:"#d4a84e"},{k:"Gesamtbedarf",v:root.snapshot.fuel.requiredL}]
                    delegate:RowLayout{
                        required property var modelData
                        Layout.fillWidth:true;Layout.minimumWidth:0
                        Rectangle{visible:fuelBar.visible&&!!modelData.swatch;Layout.preferredWidth:9;Layout.preferredHeight:9;radius:2;color:modelData.swatch||"transparent"}
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData.k;color:theme.muted;font.pixelSize:13}
                        Label{text:State.fmt(modelData.v,1,"l");font.bold:true;color:theme.ink;font.pixelSize:14}
                    }
                }
                Label{visible:!!text;Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.snapshot.fuel.note||"";color:theme.amber;font.pixelSize:12}
                ToolButton{Layout.fillWidth:true;text:root.detailsExpanded?"Einzelposten ausblenden":"Einzelposten anzeigen";onClicked:root.detailsExpanded=!root.detailsExpanded}
                Repeater {
                    model:root.detailsExpanded?root.snapshot.fuel.details:[]
                    delegate:RowLayout{required property var modelData;Layout.fillWidth:true
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData.label;color:theme.muted;font.pixelSize:12}
                        Label{text:State.fmt(modelData.value,1,"l");color:theme.ink}}
                }
            }
        }
        Rectangle {
            Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;Layout.preferredWidth:1
            implicitHeight:mass.implicitHeight+20;color:theme.surface;border.color:theme.border;radius:8
            ColumnLayout {
                id:mass;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10;spacing:6
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:"Masse & Schwerpunkt";font.bold:true;font.pixelSize:18;color:theme.ink}
                Label{text:"Startmasse";color:theme.muted;font.pixelSize:12}
                Label{Layout.fillWidth:true;text:State.fmt(root.snapshot.mass.takeoffKg,1,"kg");font.pixelSize:26;font.bold:true;color:theme.action}
                Canvas {
                    id:cg;Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:145;visible:root.snapshot.mass.shape.length>2 && State.finite(root.snapshot.mass.takeoffKg)
                    Connections{target:root;function onSnapshotChanged(){cg.requestPaint()}}
                    onPaint:{
                        const c=getContext("2d");c.reset();c.fillStyle="#f8fbfc";c.fillRect(0,0,width,height)
                        const left=34,right=Math.max(left+1,width-18),bottom=height-32
                        const m=root.snapshot.mass
                        const pts=[[m.cgMm,m.takeoffKg,"Start"],[m.landingCgMm,m.landingKg,"Ziel"]]
                        const bounds=(m.shape||[]).concat(m.trajectory||[]).concat(pts.filter(p=>State.finite(p[0])&&State.finite(p[1])))
                        let x0=0,x1=1,y0=0,y1=1
                        if(bounds.length){
                            x0=Math.min(...bounds.map(p=>p[0]));x1=Math.max(...bounds.map(p=>p[0]))
                            y0=Math.min(...bounds.map(p=>p[1]));y1=Math.max(...bounds.map(p=>p[1]))
                            const dx=Math.max(10,(x1-x0)*0.1),dy=Math.max(10,(y1-y0)*0.1)
                            x0-=dx;x1+=dx;y0-=dy;y1+=dy
                        }
                        function x(mm){return left+(right-left)*(mm-x0)/(x1-x0)}
                        function y(kg){return bottom-(bottom-20)*(kg-y0)/(y1-y0)}
                        c.font="10px sans-serif";c.textAlign="right"
                        if(!bounds.length){c.textAlign="center";c.fillStyle=theme.muted;c.fillText("Keine aktuelle Berechnung",width/2,height/2);return}
                        for(let i=0;i<5;i++){let kg=y0+(y1-y0)*i/4;c.strokeStyle="#dce6e6";c.beginPath();c.moveTo(left,y(kg));c.lineTo(right,y(kg));c.stroke();c.fillStyle="#637878";c.fillText(String(Math.round(kg)),left-3,y(kg)+3)}
                        c.textAlign="center";c.fillStyle="#637878"
                        for(let i=0;i<4;i++){let mm=x0+(x1-x0)*i/3;c.fillText(String(Math.round(mm)),x(mm),height-18)}
                        if(m.shape.length>2){c.beginPath();m.shape.forEach(function(p,i){if(i===0)c.moveTo(x(p[0]),y(p[1]));else c.lineTo(x(p[0]),y(p[1]))});c.closePath();c.fillStyle="#d4eae6";c.fill();c.strokeStyle=theme.action;c.stroke()}
                        const track=m.trajectory||[]
                        if(track.length>1){c.beginPath();track.forEach((p,i)=>{if(!i)c.moveTo(x(p[0]),y(p[1]));else c.lineTo(x(p[0]),y(p[1]))});c.strokeStyle=theme.action;c.stroke()}
                        c.fillStyle=theme.muted;c.textAlign="left";c.fillText("kg",3,10);c.textAlign="center";c.fillText("Schwerpunkt (mm)",width/2,height-3)
                        pts.forEach(function(p,i){if(State.finite(p[0])&&State.finite(p[1])){c.beginPath();c.arc(x(p[0]),y(p[1]),i===0?5:3,0,Math.PI*2);c.fillStyle=i===0?theme.action:"#e09b30";c.fill();c.strokeStyle="#ffffff";c.stroke()}})
                        if(!State.finite(m.takeoffKg)){c.textAlign="center";c.fillStyle=theme.muted;c.fillText("Keine aktuelle Berechnung",width/2,height/2)}
                    }
                }
                RowLayout{visible:cg.visible;Layout.fillWidth:true;spacing:5
                    Rectangle{width:9;height:9;radius:5;color:theme.action}
                    Label{text:"Start";font.pixelSize:11;color:theme.muted}
                    Item{Layout.fillWidth:true}
                    Rectangle{width:9;height:9;radius:5;color:"#e09b30"}
                    Label{text:"Ziel";font.pixelSize:11;color:theme.muted}}
                RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Landemasse";color:theme.muted}
                    Label{text:State.fmt(root.snapshot.mass.landingKg,1,"kg");font.bold:true;color:theme.ink}}
                RowLayout{visible:State.finite(root.snapshot.mass.afterLandingKg)&&root.snapshot.mass.afterLandingKg!==root.snapshot.mass.landingKg;Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Nach Landepauschale";color:theme.muted}
                    Label{text:State.fmt(root.snapshot.mass.afterLandingKg,1,"kg");font.bold:true;color:theme.ink}}
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.snapshot.mass.status==="outside"?theme.amber:theme.muted;text:root.snapshot.mass.status==="within-input-limits"?"Innerhalb hinterlegter Grenzen":root.snapshot.mass.status==="outside"?"Außerhalb hinterlegter Grenzen":"Schwerpunktprüfung offen";font.pixelSize:12}
            }
        }
    }
}
