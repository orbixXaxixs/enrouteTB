import QtQuick
import QtQuick.Controls
import "PlanningState.js" as State
Rectangle {
    id: root
    required property var snapshot
    signal intent(var action)
    color:"#ffffff";border.color:theme.border;radius:7;clip:true
    property int dragLeg:-1
    property real dragFt:NaN
    Theme { id:theme }
    onSnapshotChanged: if(graph)graph.requestPaint()
    Label {
        id:title;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;elide:Text.ElideRight
        text:root.snapshot.phaseTrajectory&&root.snapshot.phaseTrajectory.length?"Testflugphasen · kein Gelände":"Sollhöhen · ft MSL · kein Gelände"
        color:theme.ink;font.bold:true;font.pixelSize:12
    }
    Label {
        id:windLine
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:6
        elide:Text.ElideRight;color:theme.muted;font.pixelSize:11
        readonly property int leg: root.snapshot.selectedLeg
        readonly property var row: leg>=0&&root.snapshot.log&&root.snapshot.log.length>leg?root.snapshot.log[leg]:null
        text:leg<0?"Abschnitt wählen":"Abs. "+(leg+1)+" · "+State.fmt(State.legHeight(root.snapshot,leg),0,"ft")+
            " · "+(row&&row.wind?"Wind "+State.fmt(row.wind.fromDeg,0,"°")+" / "+State.fmt(row.wind.speedKt,0,"kt"):"Wind fehlt")
    }
    Canvas {
        id:graph
        anchors.left:parent.left;anchors.right:parent.right
        anchors.top:title.bottom;anchors.bottom:windLine.top;anchors.margins:5
        readonly property real leftMargin:38
        readonly property real rightMargin:7
        readonly property real plotHeight:Math.max(1,height-15)
        readonly property real plotWidth:Math.max(1,width-leftMargin-rightMargin)
        readonly property int n:Math.max(1,root.snapshot.waypoints.length-1)
        readonly property var lengths:root.snapshot.legDistances&&root.snapshot.legDistances.length===n?root.snapshot.legDistances:Array(n).fill(1)
        readonly property real total:lengths.reduce((a,b)=>a+(State.finite(b)&&b>0?b:0),0)
        readonly property real limit:Math.max(5000,Math.ceil(Object.values(root.snapshot.legAltitudes).reduce((a,b)=>Math.max(a,b),State.finite(root.snapshot.altitudeFt)?root.snapshot.altitudeFt:0)/2500)*2500)
        function px(i){let d=0;for(let j=0;j<i;j++)d+=lengths[j]||0;return leftMargin+plotWidth*d/Math.max(1,total)}
        function byNm(nm){return leftMargin+plotWidth*nm/Math.max(1,total)}
        function py(ft){return plotHeight*(1-ft/limit)}
        function levelAt(y){return Math.max(root.snapshot.readOnlyRoute?500:0,Math.min(15000,Math.round((1-y/plotHeight)*limit/100)*100))}
        function legAt(x){
            for(let i=0;i<n;i++)if(x<=px(i+1))return i
            return n-1
        }
        onPaint:{
            const c=getContext("2d");c.reset()
            c.fillStyle="#f8fbfc";c.fillRect(leftMargin,0,plotWidth,plotHeight)
            c.textAlign="right";c.font="10px sans-serif"
            for(let i=0;i<=4;i++){
                let ft=limit*i/4
                let y=py(ft);c.strokeStyle="#dce6e6";c.lineWidth=1;c.beginPath();c.moveTo(leftMargin,y);c.lineTo(width-rightMargin,y);c.stroke()
                c.fillStyle="#637878";c.fillText(String(Math.round(ft)),leftMargin-3,Math.min(plotHeight-1,Math.max(9,y)))
            }
            const phases=root.snapshot.phaseTrajectory||[]
            for(let i=0;i<n;i++){
                let a=px(i),b=px(i+1)
                if(i===root.snapshot.selectedLeg){c.fillStyle="#eaf5f3";c.fillRect(a,0,b-a,plotHeight)}
                c.strokeStyle="#d4e4e0";c.lineWidth=1;c.beginPath();c.moveTo(a,0);c.lineTo(a,plotHeight);c.stroke()
                const ft=i===root.dragLeg&&State.finite(root.dragFt)?root.dragFt:State.legHeight(root.snapshot,i)
                if(!State.finite(ft))continue
                c.strokeStyle=phases.length&&root.dragLeg<0?"#9ac9c4":theme.route;c.lineWidth=phases.length&&root.dragLeg<0?2:4
                c.beginPath();c.moveTo(a+2,py(ft));c.lineTo(b-2,py(ft));c.stroke()
                c.fillStyle=theme.muted;c.textAlign="center";c.fillText((i+1)+" · "+ft+" ft",(a+b)/2,Math.max(10,py(ft)-6))
            }
            if(root.dragLeg<0&&phases.length){
                c.strokeStyle=theme.route;c.lineWidth=3.5
                phases.forEach(function(p){
                    c.beginPath();c.moveTo(byNm(p.startNM),py(p.fromFtMSL));c.lineTo(byNm(p.endNM),py(p.toFtMSL));c.stroke()
                })
            }
            // Deliberately no terrain/obstacle/airspace completeness claim.
        }
        MouseArea {
            anchors.fill:parent
            onPressed:function(mouse){
                if(mouse.x<graph.leftMargin||mouse.x>width-graph.rightMargin||mouse.y>graph.plotHeight){mouse.accepted=false;return}
                root.dragLeg=graph.legAt(mouse.x)
                root.intent({type:"route.selectLeg",index:root.dragLeg})
                root.dragFt=State.legHeight(root.snapshot,root.dragLeg);graph.requestPaint()
            }
            onPositionChanged:function(mouse){if(pressed&&root.dragLeg>=0){root.dragFt=graph.levelAt(mouse.y);graph.requestPaint()}}
            onReleased:function(mouse){
                if(root.dragLeg>=0)root.intent({type:"altitude.leg",index:root.dragLeg,ft:root.dragFt})
                root.dragLeg=-1;root.dragFt=NaN;graph.requestPaint()
            }
            onCanceled:{root.dragLeg=-1;root.dragFt=NaN;graph.requestPaint()}
        }
    }
}
