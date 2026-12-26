// SPDX-License-Identifier: GPL-3.0-or-later
import QtCore
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "../items"
import "FlightPlanning.js" as Planning

Page {
    id: page
    title: qsTr("Flugplanung")
    property var profiles: Planning.presets()
    property int selected: 0
    property var planData: Planning.blankPlan()
    property bool initialized: false
    property string notice: ""
    readonly property var activeProfile: profiles[selected] || Planning.blankProfile()
    readonly property var routeData: {
        const legs = Navigator.flightRoute.legs
        let result = []
        for (let k=0; k<legs.length; k++) {
            const l = legs[k]
            result.push({name: l.startPoint.shortName + " → " + l.endPoint.shortName,
                         distance: l.distance.toNM(), track: l.TC.toDEG()})
        }
        return result
    }
    readonly property var calculation: Planning.calculate(activeProfile, planData, routeData)

    Settings {
        id: saved
        category: "NiederbergFlightPlanningV1"
        property string profileJson: ""
        property string planJson: ""
        property int profileIndex: 0
    }
    FlightPlanningReport { id: pdfReport }
    Component.onCompleted: {
        try {
            if (saved.profileJson.length) {
                let restored = JSON.parse(saved.profileJson)
                if (Array.isArray(restored) && restored.length && restored.length <= 100) {
                    let cleaned = restored.map(p => Planning.validProfile(p)).filter(p => p !== null)
                    if (cleaned.length) profiles = cleaned
                }
            }
            selected = Math.max(0, Math.min(saved.profileIndex, profiles.length-1))
            if (saved.planJson.length) {
                let old = JSON.parse(saved.planJson)
                let clean = Planning.blankPlan()
                for (let key of Object.keys(clean)) {
                    if (typeof old[key] === "number" || typeof old[key] === "string")
                        clean[key] = old[key]
                }
                planData = clean
            }
        } catch(e) { notice = qsTr("Gespeicherte Eingaben konnten nicht vollständig geladen werden.") }
        initialized = true
    }
    onProfilesChanged: if (initialized) saved.profileJson = JSON.stringify(profiles)
    onSelectedChanged: if (initialized) saved.profileIndex = selected
    onPlanDataChanged: if (initialized) saved.planJson = JSON.stringify(planData)

    function setPlan(key, value) {
        let next = Planning.copy(planData)
        next[key] = value
        planData = next
    }
    function setProfile(key, value) {
        let next = Planning.copy(profiles)
        next[selected][key] = value
        if (key !== "confirmed") next[selected].confirmed = false
        profiles = next
    }
    function choose(index) {
        if (index >= 0 && index < profiles.length && selected !== index) {
            selected = index
            setPlan("fuel1", "")
            setPlan("fuel2", "0")
            setPlan("burnOrder", 0)
        }
    }
    function addProfile(p) {
        if (profiles.length >= 100) { notice = qsTr("Maximal 100 Profile."); return }
        profiles = profiles.concat([p])
        choose(profiles.length-1)
    }
    function fmt(x, decimals) {
        return typeof x === "number" && Number.isFinite(x) ? x.toLocaleString(Qt.locale(), "f", decimals) : "—"
    }
    function reportText() {
        let c = calculation
        let t = "ENROUTE TB – FLUGPLANUNGSENTWURF\n" + new Date().toISOString() + "\n" + activeProfile.name + "\n"
        t += activeProfile.source + "\nKeine flugbetriebliche Freigabe. Mit gültigem Flughandbuch und Wägebericht abgleichen.\n\n"
        t += "EINGABEN\n"
        for (let d of planFields) t += d.label + ": " + (planData[d.key] === "" ? "—" : planData[d.key]) + "\n"
        t += "Tankreihenfolge: " + ["nicht festgelegt","Tank 1 zuerst","Tank 2 zuerst"][Number(planData.burnOrder)] + "\n"
        t += "\nFLUGZEUGDATEN\n"
        for (let d of profileFields) t += d.label + ": " + (activeProfile[d.key] === "" ? "—" : activeProfile[d.key]) + "\n"
        t += "\nSTRECKE (wahre Kurse; Reiseflugmodell)\n"
        for (let l of c.legs) t += l.name + ": " + fmt(l.distance,1) + " NM | TC " + fmt(l.track,0) + "° | TH " + fmt(l.heading,0) + "° | GS " + fmt(l.gs,1) + " kt | " + fmt(l.minutes,1) + " min\n"
        if (c.fuel) {
            t += "\nKRAFTSTOFF (Liter)\n"
            for (let d of fuelRows) t += d.label + ": " + fmt(c.fuel[d.key],1) + "\n"
        }
        if (c.mass) {
            t += "\nMASSE UND SCHWERPUNKT (kg / m)\n"
            for (let d of massRows) {
                let p = c.mass[d.key]
                t += d.label + ": " + (p ? fmt(p.mass,1)+" / "+fmt(p.cg,3) : "—") + "\n"
            }
        }
        t += "\nHINWEISE\n" + (c.issues.length ? c.issues.join("\n") : "Keine Abweichung in den eingegebenen Teilprüfungen erkannt.") +
            "\nNicht geprüft: Start-/Landestrecken, nichttragende Teile, individuelle Sonderbeladungsdiagramme, aktuelle Betriebs-/Reservevorschriften. Steig-/Sinkzeit pauschal zusätzlich zur Reiseflugstrecke.\n"
        return t
    }

    readonly property var planFields: [
        {key:"front",label:qsTr("Vordere Sitzgruppe einschließlich Ausrüstung (kg)")},
        {key:"rear",label:qsTr("Hintere Sitzgruppe (kg)")},
        {key:"bag",label:qsTr("Gepäck (kg)")},
        {key:"fuel1",label:qsTr("Tank 1, ausfliegbar (l)")},
        {key:"fuel2",label:qsTr("Tank 2, ausfliegbar (l)")},
        {key:"windFrom",label:qsTr("Wind aus (° wahr)")},
        {key:"windSpeed",label:qsTr("Windgeschwindigkeit (kt)")},
        {key:"climbMin",label:qsTr("Zusätzliche Steigflugzeit (min)")},
        {key:"descMin",label:qsTr("Zusätzliche Sinkflugzeit (min)")},
        {key:"extraPct",label:qsTr("Verbrauchszuschlag auf Flugbedarf (%)")},
        {key:"alternateMin",label:qsTr("Ausweichflug (min bei Reiseflugverbrauch)")},
        {key:"reserveMin",label:qsTr("Endreserve (min bei Reiseflugverbrauch)")}
    ]
    readonly property var profileFields: [
        {key:"empty",label:qsTr("Leermasse inkl. nicht ausfliegbaren Kraftstoffs (kg)")},
        {key:"moment",label:qsTr("Leermoment (kg·m)")},
        {key:"maxTakeoff",label:qsTr("Max. Abflugmasse (kg)")},
        {key:"maxLanding",label:qsTr("Max. Landemasse (kg)")},
        {key:"frontArm",label:qsTr("Hebelarm vordere Sitzgruppe (m)")},
        {key:"rearArm",label:qsTr("Hebelarm hintere Sitzgruppe (m)")},
        {key:"bagArm",label:qsTr("Hebelarm Gepäck (m)")},
        {key:"frontMax",label:qsTr("Max. Last vordere Sitzgruppe (kg)")},
        {key:"rearMax",label:qsTr("Max. Last hintere Sitzgruppe (kg)")},
        {key:"frontMin",label:qsTr("Min. Last vordere Sitzgruppe (kg)")},
        {key:"bagMax",label:qsTr("Max. Gepäck (kg)")},
        {key:"density",label:qsTr("Kraftstoffdichte (kg/l)")},
        {key:"tank1Capacity",label:qsTr("Tank 1, ausfliegbare Kapazität (l)")},
        {key:"tank1Arm",label:qsTr("Hebelarm Tank 1 (m)")},
        {key:"tank2Capacity",label:qsTr("Tank 2, ausfliegbare Kapazität (l; 0 wenn nicht vorhanden)")},
        {key:"tank2Arm",label:qsTr("Hebelarm Tank 2 (m)")},
        {key:"tas",label:qsTr("Reiseflug-TAS (kt)")},
        {key:"cruise",label:qsTr("Reiseflugverbrauch (l/h)")},
        {key:"climb",label:qsTr("Steigflugverbrauch (l/h)")},
        {key:"descent",label:qsTr("Sinkflugverbrauch (l/h)")},
        {key:"taxi",label:qsTr("Anlassen und Rollen (l)")},
        {key:"minMass",label:qsTr("Untere Masse des CG-Diagramms (kg)")},
        {key:"knee",label:qsTr("Knickpunkt der CG-Grenzlinien (kg)")},
        {key:"frontLow",label:qsTr("Vordere CG-Grenze bis Knickpunkt (m)")},
        {key:"frontHigh",label:qsTr("Vordere CG-Grenze bei MTOM (m)")},
        {key:"aftLow",label:qsTr("Hintere CG-Grenze bis Knickpunkt (m)")},
        {key:"aftHigh",label:qsTr("Hintere CG-Grenze bei MTOM (m)")}
    ]
    readonly property var fuelRows: [
        {key:"taxi",label:qsTr("Anlassen und Rollen")},
        {key:"trip",label:qsTr("Flugbedarf bis Ziel")},
        {key:"contingency",label:qsTr("Verbrauchszuschlag")},
        {key:"alternate",label:qsTr("Ausweichflug")},
        {key:"reserve",label:qsTr("Endreserve")},
        {key:"required",label:qsTr("Gesamtbedarf")},
        {key:"landing",label:qsTr("Rest am Ziel ohne Zuschlag/Ausweichflug")},
        {key:"margin",label:qsTr("Vorrat minus Gesamtbedarf")}
    ]
    readonly property var massRows: [
        {key:"ramp",label:qsTr("Vor Rollen")},
        {key:"takeoff",label:qsTr("Beim Start")},
        {key:"landing",label:qsTr("Am Ziel")},
        {key:"final",label:qsTr("Nach Ausweichflug/Zuschlag")},
        {key:"emptyFuel",label:qsTr("Ohne ausfliegbaren Kraftstoff")}
    ]

    component NumericInput: ColumnLayout {
        id: field
        property string caption
        property var currentValue
        signal edited(string newValue)
        Layout.fillWidth: true
        spacing: 2
        Label {
            text: field.caption
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        TextField {
            Layout.fillWidth: true
            placeholderText: qsTr("Nicht angegeben")
            inputMethodHints: Qt.ImhFormattedNumbersOnly
            selectByMouse: true
            text: field.currentValue === undefined || field.currentValue === null ? "" : String(field.currentValue)
            onTextEdited: field.edited(text)
        }
    }
    component SectionTitle: Label {
        Layout.fillWidth: true
        font.bold: true
        font.pixelSize: 20
        topPadding: 12
        wrapMode: Text.Wrap
    }

    header: PageHeader {
        height: 60 + SafeInsets.top
        leftPadding: SafeInsets.left
        rightPadding: SafeInsets.right
        topPadding: SafeInsets.top
        ToolButton {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            icon.source: "/icons/material/ic_arrow_back.svg"
            onClicked: Global.stackView.pop()
        }
        Label {
            anchors.left: parent.left
            anchors.leftMargin: 72
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: page.title
            font.pixelSize: 20
            elide: Text.ElideRight
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left
        anchors.rightMargin: SafeInsets.right
        anchors.bottomMargin: SafeInsets.bottom
        spacing: 6
        ComboBox {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            model: page.profiles.map(p => p.name)
            currentIndex: page.selected
            onActivated: function(index) { page.choose(index) }
        }
        TabBar {
            id: tabs
            Layout.fillWidth: true
            onCurrentIndexChanged: if (scroller && scroller.contentItem) scroller.contentItem.contentY = 0
            TabButton { text: qsTr("Flug") }
            TabButton { text: qsTr("Profil") }
            TabButton { text: qsTr("Ergebnis") }
        }
        ScrollView {
            id: scroller
            Layout.fillHeight: true
            Layout.fillWidth: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: scroller.availableWidth
                spacing: 10

                Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: qsTr("Planungsentwurf – nicht als alleinige Flugvorbereitung verwenden. Keine flugbetriebliche Freigabe.")
                    color: "#e6a23c"
                    wrapMode: Text.Wrap
                }
                Label {
                    visible: page.notice.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: page.notice
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Route und Beladung") }
                    Label {
                        Layout.fillWidth: true
                        text: page.routeData.length ? qsTr("%1 Streckenabschnitte aus der aktuellen Enroute-Route.").arg(page.routeData.length)
                                                    : qsTr("Lege zunächst eine Route mit mindestens zwei Wegpunkten an.")
                        wrapMode: Text.Wrap
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Wind aus Enroute übernehmen")
                        onClicked: {
                            let direction = Navigator.wind.directionFrom.toDEG()
                            let speed = Navigator.wind.speed.toKN()
                            page.setPlan("windFrom", Number.isFinite(direction) ? direction : "")
                            page.setPlan("windSpeed", Number.isFinite(speed) ? speed : "")
                            page.notice = qsTr("Wind übernommen; Aktualität und Flughöhe prüfen.")
                        }
                    }
                    Repeater {
                        model: page.planFields
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData.label
                            currentValue: page.planData[modelData.key]
                            onEdited: newValue => page.setPlan(modelData.key, newValue)
                        }
                    }
                    ComboBox {
                        Layout.fillWidth: true
                        model: [qsTr("Tankreihenfolge nicht festgelegt"), qsTr("Tank 1 zuerst"), qsTr("Tank 2 zuerst")]
                        currentIndex: Number(page.planData.burnOrder)
                        onActivated: function(index) { page.setPlan("burnOrder", index) }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Reiseflug wird für die gesamte Strecke berechnet. Steig- und Sinkzeiten werden zusätzlich angesetzt. Reserven sind manuell nach den geltenden Anforderungen festzulegen.")
                        wrapMode: Text.Wrap
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Ergebnis anzeigen")
                        onClicked: { tabs.currentIndex = 2 }
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 1
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Flugzeugprofil bearbeiten") }
                    TextField {
                        Layout.fillWidth: true
                        placeholderText: qsTr("Kennzeichen und Muster")
                        text: page.activeProfile.name
                        onEditingFinished: if (text.trim().length) page.setProfile("name", text.trim())
                    }
                    Label {
                        Layout.fillWidth: true
                        text: page.activeProfile.source
                        wrapMode: Text.Wrap
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Alle leeren Felder sind unbekannt. Für die Schwerpunktrechnung wird ein gemeinsamer Bezugspunkt aller Hebelarme benötigt. Nur ein einfaches zweistufiges CG-Diagramm ist unterstützt; Sonderdiagramme separat prüfen.")
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: page.profileFields
                        delegate: NumericInput {
                            required property var modelData
                            caption: modelData.label
                            currentValue: page.activeProfile[modelData.key]
                            onEdited: newValue => page.setProfile(modelData.key, newValue)
                        }
                    }
                    CheckBox {
                        Layout.fillWidth: true
                        text: qsTr("Eingaben mit aktuellen Unterlagen abgeglichen")
                        checked: page.activeProfile.confirmed
                        onToggled: page.setProfile("confirmed", checked)
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Neues Profil")
                        onClicked: {
                            let p=Planning.blankProfile(); p.name=qsTr("Neues Flugzeug")
                            page.addProfile(p)
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil als JSON kopieren")
                        onClicked: page.notice = PlatformAdaptor.setClipboardText(JSON.stringify(page.activeProfile, null, 2)) ?
                            qsTr("Profil in Zwischenablage kopiert.") : qsTr("Zwischenablage nicht verfügbar.")
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil aus Zwischenablage importieren")
                        onClicked: {
                            try {
                                let p=Planning.validProfile(JSON.parse(PlatformAdaptor.clipboardText()))
                                if (!p) throw new Error("invalid")
                                page.addProfile(p)
                            } catch(e) { page.notice=qsTr("Ungültiges Profil-JSON.") }
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Profil entfernen")
                        enabled: page.profiles.length > 1
                        onClicked: deleteDialog.open()
                    }
                }
                ColumnLayout {
                    visible: tabs.currentIndex === 2
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    SectionTitle { text: qsTr("Prüfhinweise") }
                    Repeater {
                        model: page.calculation.issues
                        delegate: Label {
                            required property string modelData
                            Layout.fillWidth: true
                            color: "#e6a23c"
                            text: "• " + modelData
                            wrapMode: Text.Wrap
                        }
                    }
                    Label {
                        visible: page.calculation.issues.length === 0
                        Layout.fillWidth: true
                        text: qsTr("Keine Abweichungen in den eingegebenen Teilprüfungen erkannt. Sondergrenzen und übrige Flugvorbereitung separat prüfen.")
                        wrapMode: Text.Wrap
                    }
                    SectionTitle { text: qsTr("Kraftstoff") }
                    Repeater {
                        model: page.fuelRows
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.label; wrapMode: Text.Wrap }
                            Label { text: page.calculation.fuel ? page.fmt(page.calculation.fuel[modelData.key],1)+" l" : "—" }
                        }
                    }
                    SectionTitle { text: qsTr("Masse und Schwerpunkt") }
                    Repeater {
                        model: page.massRows
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.label; wrapMode: Text.Wrap }
                            Label {
                                readonly property var p: page.calculation.mass ? page.calculation.mass[modelData.key] : null
                                text: p ? page.fmt(p.mass,1)+" kg / "+page.fmt(p.cg,3)+" m" : "—"
                            }
                        }
                    }
                    Canvas {
                        id: cgChart
                        Layout.fillWidth: true
                        Layout.preferredHeight: 230
                        visible: page.calculation.cg !== null && page.calculation.mass !== null
                        readonly property var chartData: page.calculation
                        onChartDataChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onHeightChanged: requestPaint()
                        onPaint: {
                            let ctx=getContext("2d"); ctx.reset()
                            if (!chartData.cg || !chartData.mass || width<100) return
                            let e=chartData.cg, points=page.massRows.map((d,k)=>({point:chartData.mass[d.key],index:k+1})).filter(d=>d.point && Number.isFinite(d.point.cg))
                            let xs=[e.fl,e.fh,e.al,e.ah].concat(points.map(d=>d.point.cg))
                            let ys=[e.min,e.max].concat(points.map(d=>d.point.mass))
                            let xmin=Math.min(...xs),xmax=Math.max(...xs),ymin=Math.min(...ys),ymax=Math.max(...ys)
                            let dx=Math.max(0.01,xmax-xmin),dy=Math.max(1,ymax-ymin)
                            xmin-=dx*0.1;xmax+=dx*0.1;ymin-=dy*0.1;ymax+=dy*0.1
                            let x=v=>42+(width-62)*(v-xmin)/(xmax-xmin)
                            let y=v=>height-28-(height-45)*(v-ymin)/(ymax-ymin)
                            ctx.strokeStyle=page.palette.text;ctx.fillStyle=page.palette.text;ctx.lineWidth=1
                            ctx.beginPath();ctx.moveTo(42,12);ctx.lineTo(42,height-28);ctx.lineTo(width-12,height-28);ctx.stroke()
                            ctx.font="11px sans-serif"
                            ctx.fillText("kg",8,13);ctx.fillText("CG (m)",width-58,height-5)
                            for(let t=0;t<=4;t++){
                                let vx=xmin+(xmax-xmin)*t/4,vy=ymin+(ymax-ymin)*t/4
                                ctx.fillText(vx.toFixed(2),x(vx)-12,height-13)
                                ctx.fillText(vy.toFixed(0),3,y(vy)+4)
                            }
                            ctx.fillStyle="rgba(55,155,160,0.22)";ctx.strokeStyle="#36a9aa";ctx.lineWidth=2
                            let poly=[[e.fl,e.min],[e.fl,e.knee],[e.fh,e.max],[e.ah,e.max],[e.al,e.knee],[e.al,e.min]]
                            ctx.beginPath();poly.forEach((p,k)=>{if(k===0)ctx.moveTo(x(p[0]),y(p[1]));else ctx.lineTo(x(p[0]),y(p[1]))});ctx.closePath();ctx.fill();ctx.stroke()
                            points.forEach(d=>{
                                let p=d.point
                                ctx.fillStyle=e.out?"#ef9655":"#53a9ec";ctx.beginPath();ctx.arc(x(p.cg),y(p.mass),4,0,Math.PI*2);ctx.fill()
                                ctx.fillStyle=page.palette.text;ctx.fillText(String(d.index),x(p.cg)+6,y(p.mass)-5)
                            })
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: cgChart.visible
                        text: qsTr("Punkte: 1 Vor Rollen, 2 Start, 3 Ziel, 4 Ausweichflug, 5 ohne Kraftstoff (fehlende Punkte übersprungen). Eingegebene Grenzen, kein amtliches Diagramm.")
                        wrapMode: Text.Wrap
                    }
                    SectionTitle { text: qsTr("Navigationslog (wahr)") }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Strecke: %1 NM · Reiseflugzeit: %2 min").arg(page.fmt(page.calculation.distance,1)).arg(page.fmt(page.calculation.routeMinutes,1))
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: page.calculation.legs
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; text: modelData.name; font.bold: true; wrapMode: Text.Wrap }
                            Label {
                                Layout.fillWidth: true
                                text: qsTr("%1 NM · TC %2° · TH %3° · GS %4 kt · %5 min").arg(page.fmt(modelData.distance,1)).arg(page.fmt(modelData.track,0)).arg(page.fmt(modelData.heading,0)).arg(page.fmt(modelData.gs,1)).arg(page.fmt(modelData.minutes,1))
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        text: qsTr("Nicht geprüft: Start-/Landestrecken, nichttragende Teile, individuelle Sonderbeladungsdiagramme und aktuelle Betriebs-/Reserveanforderungen. Steuerkurse sind wahr, nicht magnetisch.")
                        wrapMode: Text.Wrap
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Planungsentwurf als PDF speichern")
                        onClicked: {
                            let bytes=pdfReport.render(page.reportText())
                            if (bytes.byteLength === 0 || bytes.length === 0) { page.notice=qsTr("PDF konnte nicht erzeugt werden.");return }
                            FileExchange.saveContent(bytes, "application/pdf", "pdf", "EnrouteTB-Flugplanung")
                        }
                    }
                    Button {
                        Layout.fillWidth: true
                        text: qsTr("Planungsentwurf kopieren")
                        onClicked: page.notice=PlatformAdaptor.setClipboardText(page.reportText())?
                            qsTr("Planungsentwurf kopiert."):qsTr("Zwischenablage nicht verfügbar.")
                    }
                }
                Item { Layout.preferredHeight: 12 }
            }
        }
    }
    Dialog {
        id: deleteDialog
        anchors.centerIn: parent
        title: qsTr("Profil entfernen?")
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: {
            let next=page.profiles.slice()
            next.splice(page.selected,1)
            page.profiles=next
            page.selected=Math.min(page.selected,next.length-1)
            page.setPlan("fuel1","")
            page.setPlan("fuel2","0")
            page.setPlan("burnOrder",0)
        }
    }
}
