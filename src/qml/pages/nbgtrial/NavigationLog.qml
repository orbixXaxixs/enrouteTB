import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "PlanningState.js" as State
ScrollView {
    id:root
    required property var snapshot
    clip:true;contentWidth:Math.max(840,availableWidth)
    Theme{id:theme}
    function utc(t){return State.finite(t)?new Date(t*1000).toISOString().slice(11,16):"—"}
    ColumnLayout {
        width:Math.max(840,root.availableWidth);spacing:5
        Label{text:"Navigationslog · wahre Kurse";font.bold:true;font.pixelSize:20;color:theme.ink}
        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;text:(root.snapshot.isSynthetic?"Synthetische Flugplanung. ":"Testentwurf. ")+"TH °T ist Reise- oder Einzelphasen-Steuerkurs, keine kontinuierliche Steueranweisung; ETA (UTC).";color:theme.amber}
        RowLayout{
            Layout.fillWidth:true
            Repeater{model:["Abschnitt","NM","TC °T","TH °T","GS kt","min","ETA UTC","Rest l"];delegate:Label{
                required property int index;required property string modelData
                Layout.preferredWidth:index===0?215:75;Layout.fillWidth:index===0
                font.bold:true;text:modelData;color:theme.action
            }}
        }
        Repeater{
            model:root.snapshot.log
            delegate:Rectangle{
                id:row
                required property int index
                required property var modelData
                Layout.fillWidth:true;Layout.preferredHeight:38
                radius:4;color:index%2===0?theme.surface:theme.soft
                RowLayout{
                    anchors.fill:parent;anchors.margins:5
                    Repeater{
                        model:[row.modelData.name,State.fmt(row.modelData.nm,1,""),State.fmt(row.modelData.track,0,""),
                            State.fmt(row.modelData.heading,0,""),State.fmt(row.modelData.gs,0,""),State.fmt(row.modelData.min,0,""),
                            root.utc(row.modelData.etaUtcSec),State.fmt(row.modelData.fuelRemainingL,1,"")]
                        delegate:Label{required property int index;required property string modelData;Layout.preferredWidth:index===0?215:75;Layout.fillWidth:index===0;text:modelData;elide:Text.ElideRight;color:theme.ink}
                    }
                }
            }
        }
        Label{Layout.fillWidth:true;wrapMode:Text.Wrap;visible:root.snapshot.log.length===0;text:"Kein aktuelles Navigationslog. Eingaben oder Routen prüfen.";color:theme.amber}
    }
}
