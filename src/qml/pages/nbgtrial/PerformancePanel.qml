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
            readonly property var experiment:result.windExperiment||null
            Dialog{
                id:referencesDialog;modal:true;title:"Handbuchreferenzen";standardButtons:Dialog.Close
                anchors.centerIn:Overlay.overlay;width:Math.min(460,Overlay.overlay.width-24);height:Math.min(560,Overlay.overlay.height-24)
                ScrollView{
                    id:referenceScroll;anchors.fill:parent;clip:true;contentWidth:availableWidth;contentHeight:referenceRows.implicitHeight
                    ColumnLayout{
                        id:referenceRows;width:referenceScroll.availableWidth;spacing:9
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:12;text:"Lokal hinterlegte Referenzpunkte · keine automatisch gültige Handbuchleistung."}
                        Repeater{
                            model:runwayCard.result.profileReferenceRows||[]
                            delegate:ColumnLayout{
                                required property var modelData
                                Layout.fillWidth:true;spacing:2
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;text:State.fmt(modelData.mass,0,"kg")+" · "+State.fmt(modelData.height,0,"m Druckhöhe")+" · "+State.fmt(modelData.temp,0,"°C")}
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11;text:"Roll "+State.fmt(modelData.roll,0,"m")+" · Gesamt "+State.fmt(modelData.total,0,"m")+" · Wind "+State.fmt(modelData.head,1,"kt")+" · "+(modelData.surface===1?"Hartbelag":"Gras")+" · Neigung "+State.fmt(modelData.slope,1,"%")}
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;font.pixelSize:11;color:theme.muted;text:modelData.source+(modelData.reference?" · Referenztabelle":"")}
                                Rectangle{Layout.fillWidth:true;height:1;color:theme.border}
                            }
                        }
                    }
                }
            }
            ColumnLayout {
                id:runway;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:10;spacing:7
                RowLayout{
                    Layout.fillWidth:true
                    Label{Layout.fillWidth:true;text:"Startleistung";font.bold:true;font.pixelSize:18;color:theme.ink}
                    ToolButton{visible:runwayCard.plot!==null;text:root.runwayGraphic?"Zahlen":"Grafik";onClicked:root.runwayGraphic=!root.runwayGraphic}
                }
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;text:root.snapshot.waypoints.length?root.snapshot.waypoints[0].name+((runwayCard.result.runwayId||(runwayCard.plot&&runwayCard.plot.id))?" · "+(runwayCard.result.runwayId||runwayCard.plot.id):""):"Startplatz fehlt"}
                CheckBox{
                    objectName:"plannerWindExperiment"
                    Layout.fillWidth:true
                    visible:!!runwayCard.experiment
                    enabled:!!runwayCard.experiment&&runwayCard.experiment.canToggle
                    text:"Windkorrektur (experimentell)"
                    font.pixelSize:12
                    checked:!!runwayCard.experiment&&runwayCard.experiment.enabled
                    onToggled:root.intent({type:"runway.windExperiment",enabled:checked})
                }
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
                    Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
                        text:runwayCard.plot&&runwayCard.plot.length!==null?
                            "Bahnlänge "+State.fmt(runwayCard.plot.length,0,"m")+(runwayCard.plot.width!==null?" · Breite "+State.fmt(runwayCard.plot.width,0,"m"):"")+" · Breite schematisch":
                            "Physische Bahnlänge unbekannt · Distanzvergleich"}
                    Item {
                        Layout.fillWidth:true;Layout.preferredHeight:138
                        // A horizontal top-down strip, drawn in the selected takeoff
                        // direction. Physical geometry is never a declared distance.
                        Canvas {
                            id:strip;anchors.fill:parent
                            property var plot:runwayCard.plot
                            onPlotChanged:requestPaint()
                            onWidthChanged:requestPaint()
                            onHeightChanged:requestPaint()
                            onPaint:{
                                const c=getContext("2d");c.clearRect(0,0,width,height)
                                const g=plot;if(!g||width<30)return
                                const x=12,span=width-24,y=49
                                const px=f=>x+span*f
                                function stroke(a,b,h,col,w){
                                    c.strokeStyle=col;c.lineWidth=w;c.beginPath();c.moveTo(a,h);c.lineTo(b,h);c.stroke()
                                }
                                const length=g.length===null?0:g.length/g.scale
                                if(length>0){
                                    const end=px(length),h=Math.max(16,Math.min(32,g.width?span*g.width/g.scale:24))
                                    c.fillStyle=g.surface===2?"#719b61":g.surface===1?"#55676c":"#a2adac"
                                    c.fillRect(x,y-h/2,span*length,h)
                                    for(let a=x+4;a<end;a+=9)stroke(a,Math.min(a+5,end),y,"#ffffff",1)
                                    c.fillStyle="#233d3e";c.font="bold 11px sans-serif"
                                    c.textAlign="left";c.fillText(g.id,x,18)
                                    c.textAlign="right";c.fillText(g.oppositeId,end,18)
                                    // True physical mid-point, not a declared intersection.
                                    const middle=px(g.halfM/g.scale)
                                    c.strokeStyle="#f8d980";c.lineWidth=2;c.beginPath();c.moveTo(middle,y-h/2);c.lineTo(middle,y+h/2);c.stroke()
                                    c.fillStyle="#233d3e";c.textAlign="center";c.font="10px sans-serif"
                                    c.fillText("½",middle,18)
                                    // Displaced LANDING thresholds, only when explicit.
                                    // They do not shift takeoff origin or declared distances.
                                    function threshold(distance,reverse){
                                        if(distance===null||distance<=0)return
                                        const mark=px((reverse?g.length-distance:distance)/g.scale)
                                        c.strokeStyle="#ffffff";c.lineWidth=3;c.beginPath();c.moveTo(mark,y-h/2);c.lineTo(mark,y+h/2);c.stroke()
                                        c.fillStyle="#233d3e";c.textAlign="center";c.fillText("▼",mark,y+h/2+12)
                                    }
                                    threshold(g.thresholdM,false);threshold(g.oppositeThresholdM,true)
                                }
                                // Aircraft silhouette, nose points along the selected direction.
                                if(g.id){
                                    c.fillStyle="#163c40";c.beginPath()
                                    c.moveTo(x+13,y);c.lineTo(x+1,y-2);c.lineTo(x-3,y-10)
                                    c.lineTo(x-5,y-10);c.lineTo(x-4,y-2);c.lineTo(x-10,y-2)
                                    c.lineTo(x-11,y-5);c.lineTo(x-12,y-5);c.lineTo(x-12,y+5)
                                    c.lineTo(x-11,y+5);c.lineTo(x-10,y+2);c.lineTo(x-4,y+2)
                                    c.lineTo(x-5,y+10);c.lineTo(x-3,y+10);c.lineTo(x+1,y+2);c.closePath();c.fill()
                                }
                                for(let i=0;i<2;i++){
                                    const r=g.rows[i],h=86+i*21,col=i===0?"#22a39b":"#26718a"
                                    if(r.availableFraction!==null){
                                        stroke(x,px(r.availableFraction),h,"#a4b4b4",10)
                                        c.strokeStyle="#52696a";c.beginPath();c.moveTo(px(r.availableFraction),h-7);c.lineTo(px(r.availableFraction),h+7);c.stroke()
                                    }
                                    if(r.needFraction!==null){
                                        const limit=r.availableFraction===null?r.needFraction:Math.min(r.needFraction,r.availableFraction)
                                        stroke(x,px(limit),h,col,5)
                                        if(r.exceeds)stroke(px(limit),px(r.needFraction),h,"#bd5549",5)
                                        c.strokeStyle=r.exceeds?"#bd5549":col;c.beginPath()
                                        c.moveTo(px(r.needFraction),h-6);c.lineTo(px(r.needFraction),h+6);c.stroke()
                                    }
                                }
                                c.font="10px sans-serif";c.fillStyle="#607674";c.textAlign="left";c.fillText("0 m",x,134)
                                c.textAlign="right";c.fillText(Math.round(g.scale)+" m",width-12,134)
                            }
                        }
                    }
                    Label{visible:runwayCard.plot&&runwayCard.plot.halfM!==null;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
                        text:runwayCard.plot?"½ Halbbahn: "+State.fmt(runwayCard.plot.halfM,0,"m")+
                            (runwayCard.plot.thresholdM>0?" · Schwelle "+runwayCard.plot.id+": "+State.fmt(runwayCard.plot.thresholdM,0,"m"):"")+
                            (runwayCard.plot.oppositeThresholdM>0?" · Gegenschwelle: "+State.fmt(runwayCard.plot.oppositeThresholdM,0,"m"):""):""}
                    Label{visible:runwayCard.plot&&(runwayCard.plot.thresholdM>0||runwayCard.plot.oppositeThresholdM>0);Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:10
                        text:"▼ Versetzte Landeschwelle, keine abgeleitete Startposition"}
                    Rectangle{
                        id:windCard
                        Layout.fillWidth:true;implicitHeight:windBody.implicitHeight+12;radius:6;color:theme.soft
                        readonly property var windData:runwayCard.plot?runwayCard.plot.wind:null
                        RowLayout{
                            id:windBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:7
                            Canvas{
                                id:windArrow;Layout.preferredWidth:62;Layout.preferredHeight:64
                                property var obs:windCard.windData
                                onObsChanged:requestPaint()
                                onWidthChanged:requestPaint()
                                onHeightChanged:requestPaint()
                                onPaint:{
                                    const c=getContext("2d");c.clearRect(0,0,width,height)
                                    const x=width/2,y=height/2,v=State.runwayWindVector(obs)
                                    c.strokeStyle="#9caeaa";c.lineWidth=1;c.beginPath();c.arc(x,y,Math.min(x,y)-5,0,2*Math.PI);c.stroke()
                                    // Runway direction is always right, same as the strip above.
                                    c.fillStyle="#647c78";c.fillRect(6,y-2,width-12,4)
                                    c.beginPath();c.moveTo(width-5,y);c.lineTo(width-13,y-5);c.lineTo(width-13,y+5);c.closePath();c.fill()
                                    if(v){
                                        const r=22,dx=v.dx,dy=v.dy,ex=x+r*dx,ey=y+r*dy
                                        c.strokeStyle="#227d9a";c.lineWidth=3;c.beginPath();c.moveTo(x-r*dx,y-r*dy);c.lineTo(ex,ey);c.stroke()
                                        c.fillStyle="#227d9a";c.beginPath();c.moveTo(ex,ey);c.lineTo(ex-10*dx+5*dy,ey-10*dy-5*dx);c.lineTo(ex-10*dx-5*dy,ey-10*dy+5*dx);c.closePath();c.fill()
                                    }else{
                                        c.fillStyle="#607674";c.font="bold 12px sans-serif";c.textAlign="center";c.fillText(obs&&obs.speed===0?"0":"?",x,y-8)
                                    }
                                }
                            }
                            ColumnLayout{
                                Layout.fillWidth:true;Layout.minimumWidth:0;spacing:2
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;color:theme.ink
                                    text:!windCard.windData?"Bodenwind unbekannt":windCard.windData.speed===0?"Windstill":
                                        "Wind aus "+(windCard.windData.from===null?"wechselnd":String(Math.round(windCard.windData.from===0?360:windCard.windData.from)).padStart(3,"0")+"° T")+" / "+
                                        State.fmt(windCard.windData.speed,0,"kt")+(windCard.windData.gust!==null&&windCard.windData.gust>windCard.windData.speed?" · Böen "+State.fmt(windCard.windData.gust,0,"kt"):"")+
                                        (windCard.windData.variable&&windCard.windData.from!==null?" · wechselnd":"")}
                                Label{visible:!!windCard.windData;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.ink;font.pixelSize:12
                                    text:!windCard.windData?"":windCard.windData.head===null?"Komponenten unbekannt (Richtung/Pistenkurs fehlt)":
                                        (windCard.windData.head<0?"Rückenwind ":"Gegenwind ")+State.fmt(Math.abs(windCard.windData.head),1,"kt")+" · Querwind "+
                                        State.fmt(Math.abs(windCard.windData.cross),1,"kt")+(windCard.windData.cross>0?" von rechts":windCard.windData.cross<0?" von links":"")}
                                Label{visible:!!windCard.windData;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:10
                                    text:windCard.windData?(windCard.windData.station?"METAR "+windCard.windData.station+(windCard.windData.exact?"":" (Nachbarstation)"):"METAR")+
                                        (windCard.windData.time?" · "+windCard.windData.time:"")+" · Mittelwind":""}
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11
                                    color:windCard.windData&&windCard.windData.head<0?"#ad463b":theme.amber
                                    text:runwayCard.experiment&&runwayCard.experiment.enabled?"Grundrechnung ohne Wind. Testwert separat.":"Wind nicht in Startstreckenschätzung eingerechnet."}
                            }
                        }
                    }
                    Repeater{
                        model:runwayCard.plot?runwayCard.plot.rows:[]
                        delegate:ColumnLayout{
                            required property var modelData
                            Layout.fillWidth:true;spacing:2
                            RowLayout{
                                Layout.fillWidth:true
                                Rectangle{width:10;height:8;radius:2;color:modelData.name.indexOf("Roll")===0?"#22a39b":"#26718a"}
                                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;text:modelData.name;color:theme.ink}
                                Label{font.bold:true;color:modelData.exceeds?"#ad463b":theme.action;text:State.fmt(modelData.need,0,"m")+" / "+State.fmt(modelData.available,0,"m")}
                            }
                            Label{visible:modelData.available===null||modelData.need!==null;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:11;color:modelData.exceeds?"#ad463b":theme.muted
                                text:modelData.available===null?"Veröffentlichte Distanz fehlt":modelData.need===null?"":(modelData.exceeds?"Fehlende Strecke: ":"Rechnerischer Rest: ")+State.fmt(Math.abs(modelData.available-modelData.need),0,"m")}
                        }
                    }
                    Label{visible:runwayCard.plot&&runwayCard.plot.restricted===true;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";text:"Piste laut Kartendaten eingeschränkt/gesperrt"}
                }
                Rectangle{
                    id:experimentCard
                    visible:!!runwayCard.experiment&&runwayCard.experiment.enabled
                    Layout.fillWidth:true;implicitHeight:experimentBody.implicitHeight+12;radius:6;color:theme.soft
                    readonly property bool calculated:!!runwayCard.experiment&&runwayCard.experiment.status==="calculated"
                    readonly property bool exceeds:calculated&&(
                        State.finite(runwayCard.result.availableRollM)&&runwayCard.experiment.needRollM>runwayCard.result.availableRollM||
                        State.finite(runwayCard.result.availableTotalM)&&runwayCard.experiment.needTotalM>runwayCard.result.availableTotalM)
                    ColumnLayout{
                        id:experimentBody;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:4
                        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true; color:theme.ink;text:"Testwert mit Wind-Tabellenreferenz"}
                        Label{visible:experimentCard.calculated;Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;font.pixelSize:17;color:experimentCard.exceeds?"#ad463b":theme.action
                            text:experimentCard.calculated?State.fmt(runwayCard.experiment.needRollM,0,"m")+" Roll / "+State.fmt(runwayCard.experiment.needTotalM,0,"m")+" Gesamt":""}
                        Label{visible:experimentCard.calculated;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
                            text:experimentCard.calculated?("Windreferenz: "+(runwayCard.experiment.referenceHeadKt<0?"Rückenwind ":"Gegenwind ")+State.fmt(Math.abs(runwayCard.experiment.referenceHeadKt),1,"kt")+" · Querwind nicht korrigiert"):""}
                        Label{visible:experimentCard.exceeds;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";font.pixelSize:11;text:"Testwert überschreitet eingetragene Strecke."}
                        Label{visible:!experimentCard.calculated;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.amber;font.pixelSize:12
                            text:runwayCard.experiment?runwayCard.experiment.reason:""}
                        Label{visible:experimentCard.calculated;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.amber;font.pixelSize:11
                            text:"Experimenteller Vergleich · Grundrechnung unverändert · kein Handbuchnachweis"}
                    }
                }
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.amber;font.pixelSize:12
                    text:runwayCard.result.comparisonStatus==="exceeds"?"Bedarf überschreitet verfügbare Strecke":runwayCard.result.estimateOnly?"FL95-Startstreckenschätzung · kein Handbuchnachweis":!State.finite(runwayCard.result.needTotalM)?"Startbedingungen und Handbuchwerte ergänzen.":!State.finite(runwayCard.result.availableTotalM)?"Veröffentlichte Pistenstrecken fehlen.":"Rechnerischer Vergleich"}
                Label{visible:!!runwayCard.result.piste&&runwayCard.result.piste.declaredConflict===true;Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#ad463b";font.pixelSize:12
                    text:"TODA kleiner als TORA · Vergleich nicht möglich"}
                Label{visible:!!runwayCard.result.piste&&!!runwayCard.result.piste.declaredOrigin;Layout.fillWidth:true;wrapMode:Text.Wrap;color:theme.muted;font.pixelSize:11
                    text:runwayCard.result.piste?runwayCard.result.piste.declaredOrigin+" · Originalangaben prüfen":""}
                ToolButton{visible:(runwayCard.result.profileReferenceRows||[]).length>0;Layout.alignment:Qt.AlignRight;text:"ⓘ Handbuch";font.pixelSize:11;onClicked:referencesDialog.open();Accessible.name:"Handbuchreferenztabelle öffnen"}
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
                        const pts=[[m.cgMm,m.takeoffKg,"Start"],[m.landingCgMm,m.landingKg,"Ziel"],[m.zeroFuelCgMm,m.zeroFuelKg,"Ohne ausfl. Kraftstoff"]]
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
                        pts.forEach(function(p,i){if(State.finite(p[0])&&State.finite(p[1])){c.beginPath();c.arc(x(p[0]),y(p[1]),i===0?5:3,0,Math.PI*2);c.fillStyle=i===0?theme.action:i===1?"#e09b30":"#684da3";c.fill();c.strokeStyle="#ffffff";c.stroke()}})
                        if(!State.finite(m.takeoffKg)){c.textAlign="center";c.fillStyle=theme.muted;c.fillText("Keine aktuelle Berechnung",width/2,height/2)}
                    }
                }
                RowLayout{visible:cg.visible;Layout.fillWidth:true;spacing:5
                    Rectangle{width:9;height:9;radius:5;color:theme.action}
                    Label{text:"Start";font.pixelSize:11;color:theme.muted}
                    Item{Layout.fillWidth:true}
                    Rectangle{width:9;height:9;radius:5;color:"#e09b30"}
                    Label{text:"Ziel";font.pixelSize:11;color:theme.muted}
                    Item{Layout.fillWidth:true}
                    Rectangle{visible:State.finite(root.snapshot.mass.zeroFuelCgMm);width:9;height:9;radius:5;color:"#684da3"}
                    Label{visible:State.finite(root.snapshot.mass.zeroFuelCgMm);text:"Ohne ausfl. KS";font.pixelSize:11;color:theme.muted}}
                RowLayout{Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Landemasse";color:theme.muted}
                    Label{text:State.fmt(root.snapshot.mass.landingKg,1,"kg");font.bold:true;color:theme.ink}}
                RowLayout{visible:State.finite(root.snapshot.mass.afterLandingKg)&&root.snapshot.mass.afterLandingKg!==root.snapshot.mass.landingKg;Layout.fillWidth:true;Label{Layout.fillWidth:true;text:"Nach Landepauschale";color:theme.muted}
                    Label{text:State.fmt(root.snapshot.mass.afterLandingKg,1,"kg");font.bold:true;color:theme.ink}}
                Label{visible:State.finite(root.snapshot.mass.zeroFuelKg);Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.snapshot.mass.zeroFuelStatus==="outside"?theme.amber:theme.muted
                    text:"Ohne ausfliegbaren Kraftstoff (Referenz): "+State.fmt(root.snapshot.mass.zeroFuelKg,1,"kg")+" · "+State.fmt(root.snapshot.mass.zeroFuelCgMm,0,"mm")+(root.snapshot.mass.zeroFuelStatus==="outside"?" · außerhalb hinterlegter Grenzen":"")}
                Label{Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.snapshot.mass.status==="outside"?theme.amber:theme.muted;text:root.snapshot.mass.status==="within-input-limits"?"Innerhalb hinterlegter Grenzen":root.snapshot.mass.status==="outside"?"Außerhalb hinterlegter Grenzen":"Schwerpunktprüfung offen";font.pixelSize:12}
            }
        }
    }
}
