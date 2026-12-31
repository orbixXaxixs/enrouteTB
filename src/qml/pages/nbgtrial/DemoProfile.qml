import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
import "../RouteProfile.js" as RP

Rectangle {
    id: root
    required property var snapshot
    property var samples: []
    property bool cloudsEnabled: false
    property var cloudProfile: []
    property string cloudStatus: ""
    onCloudProfileChanged:if(graph)graph.requestPaint()
    onCloudsEnabledChanged:if(graph)graph.requestPaint()
    property real qnh: NaN
    property string sampleStatus: ""
    property bool loaded: false
    property bool fullScreen: false
    property real zoomFactor: 1
    property int verticalZoom: 1
    property real viewStartNM: 0
    property string renderedRouteKey:""
    property string renderedIssueKey:""
    function focusProfileIssue(){
        if(!graph||graph.total<=0)return
        const issue=(snapshot.issues||[]).find(i=>i.id===snapshot.selectedIssue&&(i.category==="Gelände"||i.category==="Hindernis")&&State.finite(i.worstNM))
        if(!issue)return
        const interval=State.finite(issue.searchEndNM)&&State.finite(issue.searchStartNM)?issue.searchEndNM-issue.searchStartNM:0
        const zoom=Math.max(1,Math.min(32,graph.total/Math.max(.5,interval*2)))
        const span=graph.total/zoom
        const center=issue.category==="Hindernis"&&State.finite(issue.projectionNM)?(issue.projectionNM+issue.worstNM)/2:issue.worstNM
        const window=State.profileWindow(graph.total,zoom,center-span/2)
        zoomFactor=zoom;viewStartNM=window.start;graph.requestPaint()
    }
    Component.onCompleted: Qt.callLater(root.focusProfileIssue)
    function zoomBy(factor){
        const w=State.profileZoom(graph.total,zoomFactor,viewStartNM,zoomFactor*factor,.5)
        zoomFactor=w.zoom;viewStartNM=w.start;graph.requestPaint()
    }
    signal intent(var action)
    color:theme.surface;border.color:theme.border;radius:7;clip:true
    property int dragLeg:-1
    property real dragFt:NaN
    property real dragLimit:NaN
    readonly property bool gestureActive:profileMouse.pressed||profilePinch.active
    Theme { id:theme }
    onSnapshotChanged:{
        const key=snapshot.routeKey||snapshot.waypoints.map(w=>w.name).join("|")
        if(key!==renderedRouteKey){renderedRouteKey=key;zoomFactor=1;verticalZoom=1;viewStartNM=0;renderedIssueKey=""}
        const issueKey=snapshot.selectedIssue||""
        if(issueKey!==renderedIssueKey){renderedIssueKey=issueKey;Qt.callLater(root.focusProfileIssue)}
        if(graph)graph.requestPaint()
    }
    onZoomFactorChanged:if(graph)graph.requestPaint()
    onVerticalZoomChanged:if(graph)graph.requestPaint()
    onViewStartNMChanged:if(graph)graph.requestPaint()
    onSamplesChanged:graph.requestPaint()
    onQnhChanged:graph.requestPaint()
    RowLayout{
        id:heading;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;spacing:4
        Label{
            Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;text:"Streckenprofil · ft MSL";color:theme.ink;font.bold:true;font.pixelSize:13
        }
        ToolButton{Layout.preferredHeight:30;font.pixelSize:11;text:State.finite(root.qnh)?"QNH "+Math.round(root.qnh):"QNH —";Accessible.name:"QNH "+(State.finite(root.qnh)?Math.round(root.qnh)+" hPa, ":"unbekannt, ")+"einstellen";onClicked:root.intent({type:"profile.qnh"})}
        ToolButton{Layout.preferredHeight:30;Layout.preferredWidth:36;text:"−";Accessible.name:"Profil herauszoomen";enabled:root.zoomFactor>1;onClicked:root.zoomBy(.5)}
        ToolButton{Layout.preferredHeight:30;Layout.preferredWidth:36;text:"+";Accessible.name:"Profil hineinzoomen";enabled:graph.total>0&&root.zoomFactor<32;onClicked:root.zoomBy(2)}
        ToolButton{Layout.preferredHeight:30;Layout.preferredWidth:44;visible:root.fullScreen;text:root.verticalZoom===1?"↕":"↕"+root.verticalZoom+"×";Accessible.name:"Höhenachse vergrößern oder zurücksetzen";onClicked:root.verticalZoom=root.verticalZoom>=4?1:root.verticalZoom*2}
        ToolButton{Layout.preferredHeight:30;Layout.preferredWidth:36;text:root.fullScreen?"↙":"⛶";Accessible.name:root.fullScreen?"Profil-Vollbild beenden":"Profil im Querformat";onClicked:root.intent({type:"profile.full"})}
    }
    RowLayout{
        id:cloudRow
        anchors.left:parent.left;anchors.right:parent.right;anchors.top:heading.bottom;anchors.leftMargin:6;anchors.rightMargin:6
        ToolButton{text:"Wolken";checkable:true;checked:root.cloudsEnabled;onClicked:root.intent({type:"profile.clouds"})}
        Label{Layout.fillWidth:true;Layout.minimumWidth:0;font.pixelSize:10;elide:Text.ElideRight;text:root.cloudsEnabled?root.cloudStatus:"METAR-Overlay"}
        ToolButton{visible:root.cloudsEnabled;text:"↻";Accessible.name:"Lokale METAR-Wolken aktualisieren";onClicked:root.intent({type:"profile.cloudRefresh"})}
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
    Label{
        id:phaseLine
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:windLine.top;anchors.leftMargin:6;anchors.rightMargin:6
        font.pixelSize:10;color:theme.muted;elide:Text.ElideRight
        text:(root.snapshot.phaseTrajectoryLabel||"Sollhöhen · zum Ändern ziehen")+(root.snapshot.descentSummary?" · "+root.snapshot.descentSummary:"")
    }
    Label{
        id:airspaceLegend
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:phaseLine.top;anchors.leftMargin:6;anchors.rightMargin:6
        font.pixelSize:10;color:theme.muted;wrapMode:Text.Wrap
        text:"Violett: D/CTR · Grau: E/G u. a. · AGL folgt Gelände"+((root.snapshot.obstaclePoints||[]).length?" · Hindernissymbole an Oberkanten (±1 NM)":"")+(root.cloudsEnabled?" · Wolkensymbole: Basis / Bedeckung, keine Tops":"")
    }
    Canvas {
        id:graph;objectName:"plannerProfileGraph"
        anchors.left:parent.left;anchors.right:parent.right;anchors.top:cloudRow.bottom;anchors.bottom:airspaceLegend.top;anchors.margins:5
        readonly property real leftMargin:40
        readonly property real rightMargin:20
        readonly property real plotHeight:Math.max(1,height-38)
        readonly property real plotWidth:Math.max(1,width-leftMargin-rightMargin)
        readonly property int n:Math.max(0,root.snapshot.waypoints.length-1)
        readonly property var lengths:root.snapshot.legDistances||[]
        readonly property real total:lengths.reduce((a,b)=>a+(State.finite(b)&&b>0?b:0),0)
        readonly property var profileRange:State.profileWindow(total,root.zoomFactor,root.viewStartNM)
        readonly property real normalLimit:{
            let h=Math.max(3000,State.finite(root.snapshot.altitudeFt)?root.snapshot.altitudeFt+500:0)
            for(const v of Object.values(root.snapshot.legAltitudes))if(State.finite(v))h=Math.max(h,v+500)
            for(const s of root.samples)if(State.finite(s.terrain))h=Math.max(h,s.terrain+1000)
            for(const p of root.snapshot.phaseTrajectory||[])h=Math.max(h,p.fromFtMSL+500,p.toFtMSL+500)
            for(const p of root.snapshot.obstaclePoints||[])if(State.finite(p.topFtMSL))h=Math.max(h,p.topFtMSL+200)
            return Math.max(5000,Math.ceil(h/1000)*1000)
        }
        readonly property real limit:State.finite(root.dragLimit)?root.dragLimit:Math.max(500,normalLimit/root.verticalZoom)
        function px(i){let d=0;for(let j=0;j<i;j++)d+=lengths[j]||0;return byNm(d)}
        function byNm(nm){return leftMargin+plotWidth*(nm-profileRange.start)/Math.max(0.001,profileRange.span)}
        function py(ft){return plotHeight*(1-ft/limit)}
        function levelAt(y){return Math.max(root.snapshot.readOnlyRoute?500:0,Math.min(15000,Math.round((1-y/plotHeight)*limit/100)*100))}
        function legAt(x){for(let i=0;i<n;i++)if(x<=px(i+1))return i;return n-1}
        function nmAt(x){return profileRange.start+(x-leftMargin)*profileRange.span/plotWidth}
        function drawObstacle(c,x,y,kind,color){
            c.save();c.strokeStyle=color;c.fillStyle=color;c.lineWidth=1.5
            if(kind==="wind"){
                c.beginPath();c.moveTo(x,y);c.lineTo(x,y+5);c.lineTo(x-5,y+9)
                c.moveTo(x,y+5);c.lineTo(x+5,y+9);c.moveTo(x,y+5);c.lineTo(x,y+15);c.stroke()
                c.beginPath();c.arc(x,y+5,1.7,0,Math.PI*2);c.fill()
            }else if(kind==="building"){
                c.beginPath();c.moveTo(x,y);c.lineTo(x-6,y+5);c.lineTo(x-5,y+5);c.lineTo(x-5,y+12)
                c.lineTo(x+5,y+12);c.lineTo(x+5,y+5);c.lineTo(x+6,y+5);c.closePath();c.fill()
                c.fillStyle="#fff";c.fillRect(x-1,y+8,2,4)
            }else if(kind==="chimney"){
                c.beginPath();c.moveTo(x-2,y);c.lineTo(x+2,y);c.lineTo(x+4,y+14);c.lineTo(x-4,y+14);c.closePath();c.fill()
                c.fillStyle="#fff";c.fillRect(x-2,y+4,4,2)
            }else if(kind==="mast"){
                c.beginPath();c.moveTo(x,y);c.lineTo(x-4,y+14);c.lineTo(x+4,y+14);c.closePath()
                c.moveTo(x-2,y+8);c.lineTo(x+2,y+8);c.stroke()
            }else{
                c.beginPath();c.moveTo(x,y);c.lineTo(x-4,y+7);c.lineTo(x+4,y+7);c.closePath();c.fill()
            }
            c.restore()
        }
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
            const samples=root.samples
            const regions=RP.visualRegions(samples,root.qnh)
            // Plot a continuous outline rather than a stack of faint stripes.
            // Large controlled regions are painted before smaller overlays.
            const sorted=RP.paintOrder(regions)
            const occupied=[]
            for(const region of sorted){
                const parts=region.parts
                const visible=parts.filter(p=>Math.min(limit,p.hi)>Math.max(0,p.lo))
                if(!visible.length)continue
                for(const p of visible){
                    c.fillStyle=region.style.fill
                    c.fillRect(byNm(p.left),py(Math.min(limit,p.hi)),byNm(p.right)-byNm(p.left),py(Math.max(0,p.lo))-py(Math.min(limit,p.hi)))
                }
                c.strokeStyle=region.style.line;c.lineWidth=RP.regionPriority(region)===0?1:1.5
                if(typeof c.setLineDash==="function")c.setLineDash(RP.regionPriority(region)===0?[4,3]:[])
                if(region.clippedEcho){
                    // Do not outline artificial subtraction edges. Both original
                    // AGL boundaries stop wherever a higher class masks them.
                    for(const p of visible){
                        if(p.drawLo&&p.lo>=0&&p.lo<=limit){c.beginPath();c.moveTo(byNm(p.left),py(p.lo));c.lineTo(byNm(p.right),py(p.lo));c.stroke()}
                        if(p.drawHi&&p.hi>=0&&p.hi<=limit){c.beginPath();c.moveTo(byNm(p.left),py(p.hi));c.lineTo(byNm(p.right),py(p.hi));c.stroke()}
                    }
                    if(typeof c.setLineDash==="function")c.setLineDash([])
                    continue
                }
                c.beginPath()
                for(let j=0;j<visible.length;j++){
                    const p=visible[j],lo=Math.max(0,p.lo)
                    if(j===0)c.moveTo(byNm(p.left),py(lo))
                    else c.lineTo(byNm(p.left),py(lo))
                    c.lineTo(byNm(p.right),py(lo))
                }
                c.stroke()
                c.beginPath()
                let started=false
                for(const p of visible){
                    if(p.hi>limit){started=false;continue}
                    if(!started){c.moveTo(byNm(p.left),py(p.hi));started=true}
                    else c.lineTo(byNm(p.left),py(p.hi))
                    c.lineTo(byNm(p.right),py(p.hi))
                }
                c.stroke()
                for(const edge of [{p:visible[0],x:visible[0].left},{p:visible[visible.length-1],x:visible[visible.length-1].right}]){
                    const p=edge.p,x=byNm(edge.x)
                    c.beginPath();c.moveTo(x,py(Math.max(0,p.lo)));c.lineTo(x,py(Math.min(limit,p.hi)));c.stroke()
                }
                if(typeof c.setLineDash==="function")c.setLineDash([])
            }
            // Label after all region fills; high-priority D/CTR labels reserve
            // both text rows before broad background regions are considered.
            for(const region of RP.labelOrder(regions)){
                const visible=region.parts.filter(p=>p.right>profileRange.start&&p.left<profileRange.start+profileRange.span&&Math.min(limit,p.hi)>Math.max(0,p.lo))
                if(!visible.length)continue
                const first=visible[0],last=visible[visible.length-1]
                const x=Math.max(leftMargin,byNm(first.left))+4, maxW=Math.min(width-rightMargin,byNm(last.right))-x-3
                if(maxW<=0)continue
                const top=Math.max(0,py(Math.min(limit,first.hi))),bottom=Math.min(plotHeight,py(Math.max(0,first.lo)))
                c.font="bold 10px sans-serif";c.textAlign="left"
                let title=RP.regionLabel(region)
                if(c.measureText(title).width>maxW)title=region.category||region.name
                const w=c.measureText(title).width
                c.font="9px sans-serif"
                const bounds=region.lower+"–"+region.upper,bw=c.measureText(bounds).width
                let y=top+12
                const fits=(yy,showBounds)=>!occupied.some(o=>x<o.x+o.w&&o.x<x+Math.max(w,showBounds?bw:0)&&yy-10<o.bottom&&yy+(showBounds?13:2)>o.top)
                let showBounds=bw<=maxW&&bottom-y>=13
                while(y<=bottom-2&&!fits(y,showBounds)){y+=13;showBounds=bw<=maxW&&bottom-y>=13}
                if(w>maxW||y>bottom-2)continue
                c.fillStyle=region.style.line;c.font="bold 10px sans-serif";c.fillText(title,x,y)
                if(showBounds){c.font="9px sans-serif";c.fillText(bounds,x,y+11)}
                occupied.push({x:x,w:Math.max(w,showBounds?bw:0),top:y-10,bottom:y+(showBounds?13:2)})
            }
            // Fixed pixel-height symbols: no implied cloud top. Unknown and
            // vertical visibility are not presented as an ordinary cloud layer.
            if(root.cloudsEnabled){
                const cloud=root.cloudProfile
                let last=-100
                for(let i=0;i<cloud.length;i++){
                    const sample=cloud[i],x=byNm(sample.distance)
                    if(x<leftMargin||x>width-rightMargin||x-last<22)continue
                    last=x
                    if(sample.status==="unknown"){
                        c.fillStyle="#a67431";c.font="9px sans-serif";c.textAlign="center";c.fillText("?",x,14);continue
                    }
                    if(sample.status==="limited")continue
                    for(const layer of sample.layers){
                        if(layer.baseFt>limit||layer.baseFt<0)continue
                        const y=py(layer.baseFt)
                        c.strokeStyle=layer.type||layer.amount==="VV"?"#a15327":"#657889"
                        c.lineWidth=1;c.beginPath();c.moveTo(x-7,y);c.lineTo(x+7,y);c.stroke()
                        if(layer.amount==="VV"||layer.type){
                            c.font="bold 9px sans-serif";c.textAlign="center";c.fillStyle="#a15327";c.fillText(layer.type||"VV",x,y-3);continue
                        }
                        c.fillStyle="#8294a5";c.globalAlpha={FEW:.27,SCT:.42,BKN:.66,OVC:.88}[layer.amount]||.3
                        const count={FEW:1,SCT:2,BKN:3,OVC:4}[layer.amount]||1
                        for(let j=0;j<count;j++){
                            const cx=x+(j-(count-1)/2)*5
                            c.beginPath();c.arc(cx,y-4,4,0,Math.PI*2);c.fill()
                        }
                        c.globalAlpha=1
                    }
                }
            }
            c.font="10px sans-serif"
            for(let i=0;i<samples.length;i++){
                const s=samples[i],a=i===0?s.distance:(s.distance+samples[i-1].distance)/2,b=i===samples.length-1?s.distance:(s.distance+samples[i+1].distance)/2
                if(!State.finite(s.terrain)){c.fillStyle="#94a3b8";c.fillRect(byNm(a),plotHeight-5,byNm(b)-byNm(a),5)}
                else if(i>0&&State.finite(samples[i-1].terrain)){
                    const prev=samples[i-1]
                    c.fillStyle="#a9b980";c.beginPath();c.moveTo(byNm(prev.distance),plotHeight);c.lineTo(byNm(prev.distance),py(prev.terrain))
                    c.lineTo(byNm(s.distance),py(s.terrain));c.lineTo(byNm(s.distance),plotHeight);c.closePath();c.fill()
                    c.strokeStyle="#72884c";c.lineWidth=1;c.beginPath();c.moveTo(byNm(prev.distance),py(prev.terrain));c.lineTo(byNm(s.distance),py(s.terrain));c.stroke()
                }
            }
            // Fixed pixel symbols: the highest point marks the stored top;
            // pictogram dimensions only identify type, never an actual AGL height.
            const conflictIds=new Set((root.snapshot.issues||[]).filter(i=>i.category==="Hindernis").map(i=>i.id))
            for(const p of root.snapshot.obstaclePoints||[]){
                const x=byNm(p.distance),y=py(p.topFtMSL)
                if(x<leftMargin||x>width-rightMargin||y<0||y>plotHeight)continue
                const conflict=conflictIds.has("obstacle-"+p.leg+"-"+p.id)
                drawObstacle(c,x,y,p.symbol,conflict?"#bd352c":"#a44c22")
            }
            const phases=root.snapshot.phaseTrajectory||[]
            for(let i=0;i<n;i++){
                let a=px(i),b=px(i+1),ft=i===root.dragLeg&&State.finite(root.dragFt)?root.dragFt:State.legHeight(root.snapshot,i)
                c.strokeStyle="#d4e4e0";c.lineWidth=1;c.beginPath();c.moveTo(a,0);c.lineTo(a,plotHeight);c.stroke()
                if(!State.finite(ft))continue
                c.strokeStyle=theme.route;c.lineWidth=root.dragLeg===i?4:2
                // The dashed line is a chosen cruise target, not a flight path.
                if(!phases.length||root.dragLeg>=0||i===selected){
                    for(let pos=Math.max(a+2,leftMargin);pos<Math.min(b-2,width-rightMargin);pos+=10){c.beginPath();c.moveTo(pos,py(ft));c.lineTo(Math.min(pos+6,b-2),py(ft));c.stroke()}
                }
                if(Math.min(b,width-rightMargin)-Math.max(a,leftMargin)>45){c.fillStyle=theme.muted;c.textAlign="center";c.fillText(ft+" ft",(Math.max(a,leftMargin)+Math.min(b,width-rightMargin))/2,Math.max(10,py(ft)-5))}
                if(i===selected&&root.dragLeg<0){const x=(Math.max(a,leftMargin)+Math.min(b,width-rightMargin))/2,y=py(ft)
                    c.beginPath();c.arc(x,y,5,0,Math.PI*2);c.fillStyle="#ffffff";c.fill();c.strokeStyle=theme.route;c.lineWidth=2;c.stroke()}
            }
            if(root.dragLeg<0&&phases.length){
                c.strokeStyle=theme.route;c.lineWidth=4
                if(typeof c.setLineDash==="function")c.setLineDash(root.snapshot.phaseTrajectoryKind==="schematic"?[6,4]:[])
                if(root.snapshot.phaseTrajectoryKind==="schematic")c.globalAlpha=.72
                phases.forEach(function(p,i){
                    const a=byNm(p.startNM),b=byNm(p.endNM)
                    c.beginPath();c.moveTo(a,py(p.fromFtMSL))
                    if(p.steps&&p.steps.length){let off=p.startNM;for(const step of p.steps){off+=step.distanceNM;c.lineTo(byNm(off),py(step.toFtMSL))}}
                    else c.lineTo(b,py(p.toFtMSL))
                    c.stroke()
                    const next=phases[i+1]
                    if(p.name==="Steigen"&&next&&next.name==="Reise"){
                        c.fillStyle=theme.route;c.textAlign="left";c.fillText("TOC",b+3,Math.max(10,py(p.toFtMSL)-22))
                        c.beginPath();c.arc(b,py(p.toFtMSL),4,0,Math.PI*2);c.fillStyle="#fff";c.fill();c.stroke()
                    }
                    if(p.name==="Reise"&&next&&next.name==="Sinken"){
                        c.fillStyle=theme.route;c.textAlign="right";c.fillText("TOD",b-3,Math.max(10,py(p.toFtMSL)-22))
                        c.beginPath();c.arc(b,py(p.toFtMSL),4,0,Math.PI*2);c.fillStyle="#fff";c.fill();c.stroke()
                    }
                })
                if(typeof c.setLineDash==="function")c.setLineDash([])
                c.globalAlpha=1
            }
            // Obstacles in the +/-1 NM corridor: show the actual point's
            // projected top, the corridor interval and its lowest flight level.
            for(const issue of root.snapshot.issues||[]){
                if(issue.category!=="Hindernis"||!State.finite(issue.projectionNM)||!State.finite(issue.topFtMSL))continue
                const x=byNm(issue.projectionNM),y=py(issue.topFtMSL)
                const active=issue.id===root.snapshot.selectedIssue
                if(active){
                    const a=byNm(issue.firstNM),b=byNm(issue.lastNM)
                    c.fillStyle="#22bd352c";c.fillRect(a,0,Math.max(3,b-a),plotHeight)
                    const wx=byNm(issue.worstNM),wy=py(issue.plannedFt)
                    c.strokeStyle="#bd352c";c.lineWidth=1.5
                    c.beginPath();c.moveTo(wx,wy);c.lineTo(wx,py(issue.topFtMSL));c.stroke()
                }
                if(x<leftMargin||x>width-rightMargin||y<0||y>plotHeight)continue
                c.strokeStyle="#bd352c";c.lineWidth=active?2.5:1.5
                c.beginPath();c.arc(x,y+4,active?12:8,0,Math.PI*2);c.stroke()
                if(active){
                    c.font="bold 10px sans-serif";c.textAlign=x>width-rightMargin-90?"right":"left";c.fillStyle="#a12620"
                    c.fillText(Math.round(issue.topFtMSL)+" ft",x+(c.textAlign==="right"?-15:15),Math.max(12,y-8))
                }
            }
            // Sampled terrain conflicts: neighbour interval, exact sampled worst
            // point and vertical difference. No invented clearance boundary.
            for(const issue of root.snapshot.issues||[]){
                if(issue.category!=="Gelände"||!State.finite(issue.worstNM))continue
                const active=issue.id===root.snapshot.selectedIssue
                const x=byNm(issue.worstNM),a=byNm(issue.searchStartNM),b=byNm(issue.searchEndNM)
                if(b<leftMargin||a>width-rightMargin)continue
                c.fillStyle=active?"#40c44232":"#1ac44232"
                c.fillRect(Math.min(a,b),0,Math.max(3,Math.abs(b-a)),plotHeight)
                c.strokeStyle="#bd352c";c.lineWidth=active?2.5:1.5
                const y=py(issue.terrainFt),yp=py(issue.plannedFt)
                c.beginPath();c.moveTo(x,y);c.lineTo(x,yp);c.stroke()
                c.beginPath();c.arc(x,y,active?9:5,0,Math.PI*2);c.stroke()
                if(active){
                    c.font="bold 10px sans-serif";c.textAlign=x>width-rightMargin-90?"right":"left"
                    c.fillStyle="#a12620"
                    c.fillText(Math.round(issue.clearanceFt)+" ft",x+(c.textAlign==="right"?-12:12),Math.max(12,y-11))
                }
            }
            c.restore()
            c.fillStyle=theme.muted;c.textAlign="center"
            for(let v=0;v<=4;v++){
                const nm=profileRange.start+profileRange.span*v/4
                c.fillText(nm.toFixed(profileRange.span<10?1:0)+" NM",byNm(nm),height-2)
            }
            // Label waypoints at their exact along-track distance. Alternate
            // rows and elide when the available width cannot fit all names.
            c.font="bold 10px sans-serif"
            let lastRight=[leftMargin-4,leftMargin-4]
            for(let i=0;i<=n;i++){
                const x=px(i)
                if(x<leftMargin-.1||x>width-rightMargin+.1)continue
                c.strokeStyle=theme.muted;c.beginPath();c.moveTo(x,plotHeight);c.lineTo(x,plotHeight+4);c.stroke()
                let label=(i===0?"Start · ":i===n?"Ziel · ":"")+String(root.snapshot.waypoints[i].name||"WP")
                const next=i<n?px(i+1):width-rightMargin
                const row=i%2,y=plotHeight+12+row*11
                let maxWidth=Math.max(26,Math.min(plotWidth,Math.max(42,next-x+42)))
                while(label.length>4&&c.measureText(label).width>maxWidth)label=label.slice(0,-2)+"…"
                const w=c.measureText(label).width
                const a=Math.max(leftMargin,Math.min(width-rightMargin-w,x-w/2))
                if(a<lastRight[row]+2)continue
                c.textAlign="left";c.fillStyle=theme.ink;c.fillText(label,a,y);lastRight[row]=a+w
            }
        }
        PinchHandler {
            id:profilePinch
            target:null
            minimumPointCount:2;maximumPointCount:2
            grabPermissions:PointerHandler.CanTakeOverFromAnything
            property real startZoom:1
            property real anchorNM:0
            function updateWindow(){
                if(!active||graph.total<=0)return
                const zoom=Math.max(1,Math.min(32,startZoom*activeScale))
                const fraction=Math.max(0,Math.min(1,(centroid.position.x-graph.leftMargin)/graph.plotWidth))
                const w=State.profileWindow(graph.total,zoom,anchorNM-graph.total/zoom*fraction)
                root.zoomFactor=w.zoom;root.viewStartNM=w.start
            }
            onActiveChanged:if(active){
                startZoom=root.zoomFactor
                anchorNM=graph.nmAt(centroid.position.x)
                root.dragLeg=-1;root.dragFt=NaN;root.dragLimit=NaN
            }
            onScaleChanged:updateWindow()
            onTranslationChanged:updateWindow()
        }
        MouseArea {
            id:profileMouse
            enabled:!profilePinch.active
            anchors.fill:parent
            preventStealing:true
            scrollGestureEnabled:false
            property bool moved:false
            property real startY:0
            property real startX:0
            property real startNM:0
            property string gesture:""
            property string routeKey:""
            onPressed:function(mouse){
                if(graph.n===0||graph.total<=0||mouse.x<graph.leftMargin||mouse.x>width-graph.rightMargin||mouse.y>graph.plotHeight){mouse.accepted=false;return}
                root.dragLeg=graph.legAt(mouse.x);root.dragLimit=graph.limit
                routeKey=root.snapshot.routeKey||"";moved=false;startY=mouse.y;startX=mouse.x;startNM=graph.profileRange.start;gesture=""
                root.intent({type:"route.selectLeg",index:root.dragLeg})
                root.dragFt=State.legHeight(root.snapshot,root.dragLeg);graph.requestPaint()
            }
            onPositionChanged:function(mouse){
                if(!pressed)return
                const dx=mouse.x-startX,dy=mouse.y-startY
                if(!gesture&&Math.max(Math.abs(dx),Math.abs(dy))>5)
                    gesture=root.zoomFactor>1&&Math.abs(dx)>Math.abs(dy)?"pan":"altitude"
                if(gesture==="pan"){
                    root.dragLeg=-1;root.dragFt=NaN
                    root.viewStartNM=State.profileWindow(graph.total,root.zoomFactor,startNM-dx*graph.profileRange.span/graph.plotWidth).start
                }else if(gesture==="altitude"&&root.dragLeg>=0&&Math.abs(dy)>5){moved=true;root.dragFt=graph.levelAt(mouse.y)}
                graph.requestPaint()
            }
            onReleased:function(mouse){
                if(gesture!=="pan"&&(moved||Math.abs(mouse.y-startY)>5)&&root.dragLeg>=0&&routeKey===(root.snapshot.routeKey||"")){
                    // Use the final pointer position, not a stale intermediate
                    // move (Android may coalesce rapid touch updates).
                    root.intent({type:"altitude.leg",index:root.dragLeg,ft:graph.levelAt(mouse.y)})
                }
                root.dragLeg=-1;root.dragFt=NaN;root.dragLimit=NaN;graph.requestPaint()
            }
            onCanceled:{root.dragLeg=-1;root.dragFt=NaN;root.dragLimit=NaN;graph.requestPaint()}
        }
    }
}



