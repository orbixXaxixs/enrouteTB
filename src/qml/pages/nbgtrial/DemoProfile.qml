import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
import "../RouteProfile.js" as RP

Rectangle {
    id: root
    required property var snapshot
    property var samples: []
    property real qnh: NaN
    property string sampleStatus: ""
    property bool loaded: false
    signal intent(var action)
    color:theme.surface;border.color:theme.border;radius:7;clip:true
    property int dragLeg:-1
    property real dragFt:NaN
    property real dragLimit:NaN
    Theme { id:theme }
    onSnapshotChanged: if(graph)graph.requestPaint()
    onSamplesChanged:graph.requestPaint()
    onQnhChanged:graph.requestPaint()
    RowLayout{
        id:heading;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:4
        Label{
            Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;text:"Streckenprofil · ft MSL";color:theme.ink;font.bold:true;font.pixelSize:13
        }
        ToolButton{Layout.preferredHeight:30;font.pixelSize:11;text:"QNH";onClicked:root.intent({type:"profile.qnh"})}
        ToolButton{Layout.preferredHeight:30;font.pixelSize:11;text:"Höhenvergleich";onClicked:root.intent({type:"altitude.compare"})}
    }
    Label {
        id:windLine
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:5
        elide:Text.ElideRight;color:theme.muted;font.pixelSize:10
        readonly property int leg: root.snapshot.selectedLeg
        readonly property var row: leg>=0&&root.snapshot.log&&root.snapshot.log.length>leg?root.snapshot.log[leg]:null
        text:(leg<0?"Abschnitt wählen":"Abs. "+(leg+1)+" · "+State.fmt(State.legHeight(root.snapshot,leg),0,"ft")+
            " · "+(row&&row.wind?"Wind "+State.fmt(row.wind.fromDeg,0,"°")+" / "+State.fmt(row.wind.speedKt,0,"kt"):"Wind fehlt"))+
            " · "+(root.loaded?(root.snapshot.profileDataGaps||0)+" Geländelücken · "+(root.snapshot.profileUnknownBounds||0)+" Grenzen offen":root.sampleStatus||"Gelände/Luftraum offen")
    }
    Canvas {
        id:graph
        anchors.left:parent.left;anchors.right:parent.right;anchors.top:heading.bottom;anchors.bottom:windLine.top;anchors.margins:5
        readonly property real leftMargin:40
        readonly property real rightMargin:7
        readonly property real plotHeight:Math.max(1,height-16)
        readonly property real plotWidth:Math.max(1,width-leftMargin-rightMargin)
        readonly property int n:Math.max(0,root.snapshot.waypoints.length-1)
        readonly property var lengths:root.snapshot.legDistances||[]
        readonly property real total:lengths.reduce((a,b)=>a+(State.finite(b)&&b>0?b:0),0)
        readonly property real normalLimit:{
            let h=Math.max(3000,State.finite(root.snapshot.altitudeFt)?root.snapshot.altitudeFt+500:0)
            for(const v of Object.values(root.snapshot.legAltitudes))if(State.finite(v))h=Math.max(h,v+500)
            for(const s of root.samples)if(State.finite(s.terrain))h=Math.max(h,s.terrain+1000)
            return Math.max(5000,Math.ceil(h/2500)*2500)
        }
        readonly property real limit:State.finite(root.dragLimit)?root.dragLimit:normalLimit
        function px(i){let d=0;for(let j=0;j<i;j++)d+=lengths[j]||0;return byNm(d)}
        function byNm(nm){return leftMargin+plotWidth*nm/Math.max(0.001,total)}
        function py(ft){return plotHeight*(1-ft/limit)}
        function levelAt(y){return Math.max(root.snapshot.readOnlyRoute?500:0,Math.min(15000,Math.round((1-y/plotHeight)*limit/100)*100))}
        function legAt(x){for(let i=0;i<n;i++)if(x<=px(i+1))return i;return n-1}
        onWidthChanged:requestPaint()
        onHeightChanged:requestPaint()
        onAvailableChanged:if(available)requestPaint()
        onPaint:{
            const c=getContext("2d");c.reset()
            c.fillStyle="#f8fbfc";c.fillRect(leftMargin,0,plotWidth,plotHeight)
            if(total<=0||n<=0)return
            const selected=root.snapshot.selectedLeg
            if(selected>=0&&selected<n){c.fillStyle="#eaf5f3";c.fillRect(px(selected),0,px(selected+1)-px(selected),plotHeight)}
            c.font="10px sans-serif";c.textAlign="right"
            for(let i=0;i<=4;i++){
                let ft=limit*i/4,y=py(ft)
                c.strokeStyle="#dce6e6";c.lineWidth=1;c.beginPath();c.moveTo(leftMargin,y);c.lineTo(width-rightMargin,y);c.stroke()
                c.fillStyle="#637878";c.fillText(String(Math.round(ft)),leftMargin-3,Math.min(plotHeight-1,Math.max(9,y)))
            }
            c.save();c.beginPath();c.rect(leftMargin,0,plotWidth,plotHeight);c.clip()
            let samples=root.samples,seen={},lastLabel=-100
            for(let i=0;i<samples.length;i++){
                let s=samples[i],a=i===0?s.distance:(s.distance+samples[i-1].distance)/2,
                    b=i===samples.length-1?s.distance:(s.distance+samples[i+1].distance)/2
                for(const air of s.spaces||[]){
                    let band=RP.band(air,State.finite(s.terrain)?s.terrain:NaN,root.qnh)
                    if(!band)continue
                    const top=Math.min(limit,band.hi),bottom=Math.max(0,band.lo),style=RP.displayStyle(air.category)
                    if(top<=bottom||style.info)continue
                    c.fillStyle=style.fill;c.fillRect(byNm(a),py(top),byNm(b)-byNm(a),py(bottom)-py(top))
                    c.strokeStyle=style.line;c.lineWidth=.7;c.beginPath();c.moveTo(byNm(a),py(bottom));c.lineTo(byNm(b),py(bottom));c.stroke()
                    if(band.hi<=limit){c.beginPath();c.moveTo(byNm(a),py(top));c.lineTo(byNm(b),py(top));c.stroke()}
                    const k=JSON.stringify([air.name,air.category,air.lower,air.upper]),label=String(air.name||air.category).slice(0,18)
                    const xx=byNm(a)+3
                    if(!seen[k]&&xx>lastLabel+5&&xx+c.measureText(label).width<width-rightMargin){
                        seen[k]=true;lastLabel=xx+c.measureText(label).width
                        c.fillStyle=style.line;c.textAlign="left";c.fillText(label,xx,Math.min(plotHeight-8,Math.max(10,py(top)+11)))
                    }
                }
                if(!State.finite(s.terrain)){c.fillStyle="#94a3b8";c.fillRect(byNm(a),plotHeight-5,byNm(b)-byNm(a),5)}
                else if(i>0&&State.finite(samples[i-1].terrain)){
                    const prev=samples[i-1]
                    c.fillStyle="#cfbd96";c.beginPath();c.moveTo(byNm(prev.distance),plotHeight);c.lineTo(byNm(prev.distance),py(prev.terrain))
                    c.lineTo(byNm(s.distance),py(s.terrain));c.lineTo(byNm(s.distance),plotHeight);c.closePath();c.fill()
                }
            }
            const phases=root.snapshot.phaseTrajectory||[]
            for(let i=0;i<n;i++){
                let a=px(i),b=px(i+1),ft=i===root.dragLeg&&State.finite(root.dragFt)?root.dragFt:State.legHeight(root.snapshot,i)
                c.strokeStyle="#d4e4e0";c.lineWidth=1;c.beginPath();c.moveTo(a,0);c.lineTo(a,plotHeight);c.stroke()
                if(!State.finite(ft))continue
                c.strokeStyle=theme.route;c.lineWidth=root.dragLeg===i?4:2
                // The dashed line is a chosen cruise target, not a flight path.
                if(!phases.length||root.dragLeg>=0){
                    for(let pos=a+2;pos<b-2;pos+=10){c.beginPath();c.moveTo(pos,py(ft));c.lineTo(Math.min(pos+6,b-2),py(ft));c.stroke()}
                }
                if(b-a>51){c.fillStyle=theme.muted;c.textAlign="center";c.fillText(ft+" ft",(a+b)/2,Math.max(10,py(ft)-5))}
            }
            if(root.dragLeg<0&&phases.length){
                c.strokeStyle=theme.route;c.lineWidth=3
                phases.forEach(function(p,i){
                    const a=byNm(p.startNM),b=byNm(p.endNM)
                    c.beginPath();c.moveTo(a,py(p.fromFtMSL))
                    if(p.steps&&p.steps.length){let off=p.startNM;for(const step of p.steps){off+=step.distanceNM;c.lineTo(byNm(off),py(step.toFtMSL))}}
                    else c.lineTo(b,py(p.toFtMSL))
                    c.stroke()
                    const next=phases[i+1]
                    if(p.name==="Steigen"&&next&&next.name==="Reise"){
                        c.fillStyle=theme.route;c.textAlign="left";c.fillText("TOC",b+3,Math.max(10,py(p.toFtMSL)-5))
                    }
                    if(p.name==="Reise"&&next&&next.name==="Sinken"){
                        c.fillStyle=theme.route;c.textAlign="right";c.fillText("TOD",b-3,Math.max(10,py(p.toFtMSL)-5))
                    }
                })
            }
            c.restore()
            c.fillStyle=theme.muted;c.textAlign="center"
            for(let v=0;v<=4;v++)c.fillText((total*v/4).toFixed(0)+" NM",byNm(total*v/4),height-2)
        }
        MouseArea {
            anchors.fill:parent
            property bool moved:false
            property real startY:0
            property string routeKey:""
            onPressed:function(mouse){
                if(graph.n===0||graph.total<=0||mouse.x<graph.leftMargin||mouse.x>width-graph.rightMargin||mouse.y>graph.plotHeight){mouse.accepted=false;return}
                root.dragLeg=graph.legAt(mouse.x);root.dragLimit=graph.normalLimit
                routeKey=root.snapshot.routeKey||"";moved=false;startY=mouse.y
                root.intent({type:"route.selectLeg",index:root.dragLeg})
                root.dragFt=State.legHeight(root.snapshot,root.dragLeg);graph.requestPaint()
            }
            onPositionChanged:function(mouse){if(pressed&&root.dragLeg>=0&&Math.abs(mouse.y-startY)>5){moved=true;root.dragFt=graph.levelAt(mouse.y);graph.requestPaint()}}
            onReleased:function(mouse){
                if(moved&&root.dragLeg>=0&&routeKey===(root.snapshot.routeKey||""))root.intent({type:"altitude.leg",index:root.dragLeg,ft:root.dragFt})
                root.dragLeg=-1;root.dragFt=NaN;root.dragLimit=NaN;graph.requestPaint()
            }
            onCanceled:{root.dragLeg=-1;root.dragFt=NaN;root.dragLimit=NaN;graph.requestPaint()}
        }
    }
}
