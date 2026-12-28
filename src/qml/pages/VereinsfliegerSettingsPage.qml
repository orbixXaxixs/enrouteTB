// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls.Material
import QtQuick.Layouts
import akaflieg_freiburg.enroute
import "../items"
import "../dialogs"

Page {
    id: page
    title: qsTr("Vereinsflieger")
    readonly property var vfClient: Global.vfClient
    property bool editing: !vfClient.configured
    function editProfile() {
        editing = true
        cid.text = vfClient.savedClub > 0 ? String(vfClient.savedClub) : ""
        user.text = vfClient.savedUser
        password.text = ""
        appKey.text = ""
        otp.text = ""
    }
    Component.onCompleted: {
        if (!vfClient.configured) vfClient.restoreProfile()
        if (!vfClient.configured) editProfile()
        else if (!vfClient.needsTwoFactor) vfClient.ensureConnected("")
    }
    Connections {
        target: vfClient
        function onProfileSaved() {
            GlobalSettings.vereinsfliegerDraftEnabled = true
            page.editing = false
            password.text = ""; appKey.text = ""; otp.text = ""
        }
    }
    header: PageHeader {
        height: 60 + SafeInsets.top
        topPadding: SafeInsets.top
        RowLayout {
            anchors.fill: parent
            ToolButton { icon.source: "/icons/material/ic_arrow_back.svg"; onClicked: Global.stackView.pop() }
            Label { Layout.fillWidth: true; text: page.title; font.pixelSize: 20 }
        }
    }
    ScrollView {
        id: settingsScroll
        anchors.fill: parent
        anchors.leftMargin: SafeInsets.left + 12
        anchors.rightMargin: SafeInsets.right + 12
        anchors.bottomMargin: SafeInsets.bottom
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: settingsScroll.availableWidth
            spacing: 10
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.bold: true
                text: vfClient.connected ? qsTr("Verbunden · %1").arg(vfClient.accountName)
                    : vfClient.busy ? qsTr("Verbindung wird hergestellt …")
                    : vfClient.configured ? qsTr("Eingerichtet · nicht verbunden") : qsTr("Nicht eingerichtet")
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: vfClient.configured && !page.editing
                text: qsTr("Verein %1 · %2").arg(vfClient.savedClub).arg(vfClient.savedUser)
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: page.editing
                Label { text: qsTr("Vereins-ID (CID)") }
                TextField {
                    id: cid
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhDigitsOnly
                    validator: IntValidator { bottom: 1 }
                    enabled: !vfClient.busy
                }
                Label { text: qsTr("Benutzername") }
                TextField { id: user; Layout.fillWidth: true; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase; enabled: !vfClient.busy }
                Label { text: qsTr("Passwort") }
                TextField {
                    id: password; Layout.fillWidth: true; echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    placeholderText: vfClient.configured ? qsTr("Leer lassen, um beizubehalten") : ""
                    enabled: !vfClient.busy
                }
                Label { text: qsTr("Vereins-App-Key") }
                TextField {
                    id: appKey; Layout.fillWidth: true; echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    placeholderText: vfClient.configured ? qsTr("Leer lassen, um beizubehalten") : ""
                    enabled: !vfClient.busy
                }
                TextField {
                    id: otp; Layout.fillWidth: true; echoMode: TextInput.Password
                    placeholderText: qsTr("Zwei-Faktor-Code (falls erforderlich)")
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhDigitsOnly; enabled: !vfClient.busy
                }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: vfClient.secureStorageAvailable
                        ? qsTr("Zugangsdaten werden nach erfolgreicher Anmeldung verschlüsselt auf diesem Gerät gespeichert.")
                        : qsTr("Auf diesem Gerät ist nur eine Sitzung ohne Speicherung möglich.")
                }
                Button {
                    Layout.fillWidth: true; highlighted: true
                    text: vfClient.secureStorageAvailable ? qsTr("Verbinden und speichern") : qsTr("Verbinden")
                    enabled: !vfClient.busy && cid.acceptableInput && user.text.trim() !== ""
                        && (password.text !== "" || (vfClient.secureStorageAvailable && vfClient.configured && Number(cid.text) === vfClient.savedClub && user.text.trim() === vfClient.savedUser))
                        && (appKey.text.trim() !== "" || (vfClient.secureStorageAvailable && vfClient.configured && Number(cid.text) === vfClient.savedClub))
                        && (!vfClient.needsTwoFactor || otp.text !== "")
                    onClicked: { vfClient.configure(user.text, password.text, appKey.text, Number(cid.text), otp.text); otp.text = "" }
                }
                Button {
                    Layout.fillWidth: true; visible: vfClient.configured; enabled: !vfClient.busy
                    text: qsTr("Abbrechen")
                    onClicked: { page.editing = false; password.text = ""; appKey.text = ""; otp.text = "" }
                }
            }
            Button {
                Layout.fillWidth: true; visible: vfClient.configured && !page.editing
                enabled: !vfClient.busy; text: qsTr("Zugangsdaten bearbeiten")
                onClicked: page.editProfile()
            }
            TextField {
                id: reconnectOtp; Layout.fillWidth: true
                visible: vfClient.configured && !page.editing && vfClient.needsTwoFactor
                echoMode: TextInput.Password; placeholderText: qsTr("Zwei-Faktor-Code")
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhDigitsOnly
            }
            Button {
                Layout.fillWidth: true; visible: vfClient.configured && !page.editing
                enabled: !vfClient.busy && !vfClient.connected && (!vfClient.needsTwoFactor || reconnectOtp.text !== "")
                text: qsTr("Verbinden")
                onClicked: { vfClient.ensureConnected(reconnectOtp.text); reconnectOtp.text = "" }
            }
            Button {
                Layout.fillWidth: true; visible: vfClient.configured && !page.editing
                enabled: vfClient.connected && !vfClient.busy; text: qsTr("Flugplatzzuordnungen")
                onClicked: vfAliasDialog.open()
            }
            Button {
                Layout.fillWidth: true; visible: vfClient.configured
                enabled: !vfClient.busy; text: qsTr("Verbindung trennen")
                onClicked: disconnectDialog.open()
            }
            Label { Layout.fillWidth: true; wrapMode: Text.Wrap; text: vfClient.message; visible: text !== "" }
        }
    }
    CenteringDialog {
        id: disconnectDialog
        title: qsTr("Verbindung trennen?")
        standardButtons: Dialog.Yes | Dialog.No
        contentItem: Label { wrapMode: Text.Wrap; text: qsTr("Gespeicherte Zugangsdaten entfernen? Lokale Flüge und Übertragungsstatus bleiben erhalten.") }
        onAccepted: {
            vfClient.disconnectProfile()
            if (!vfClient.configured) { GlobalSettings.vereinsfliegerDraftEnabled = false; page.editProfile() }
        }
    }
    CenteringDialog {
        id: vfAliasDialog
        title: qsTr("Flugplatzzuordnungen")
        modal: true
        standardButtons: Dialog.Close
        closePolicy: Popup.CloseOnEscape
        onAboutToShow: {
            aliasSource.text = "MEIERSBERG"
            aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
            aliasMessage.text = ""
        }

        contentItem: ScrollView {
            id: aliasScroll
            clip: true
            implicitHeight: Math.min(vfAliasDialog.avHeight * 0.76, aliasContent.implicitHeight)
            contentWidth: availableWidth
            ColumnLayout {
                id: aliasContent
                width: aliasScroll.availableWidth
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Die exakte Schreibweise wird nur bei der Übertragung an Vereinsflieger verwendet. Lokale Flüge und ICAO-Daten bleiben unverändert. Eigene Zuordnungen gelten für Verein %1 und bleiben auf diesem Gerät gespeichert.").arg(vfClient.clubId)
                }
                Label { text: qsTr("Vorhandene Zuordnungen") }
                ComboBox {
                    id: aliasList
                    Layout.fillWidth: true
                    readonly property var aliases: vfClient.airfieldAliases
                    model: Object.keys(aliases).sort().map(key => ({ source: key, label: key.toUpperCase() + " → " + String(aliases[key]) }))
                    textRole: "label"
                    valueRole: "source"
                    onActivated: {
                        aliasSource.text = String(currentValue)
                        aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
                        aliasMessage.text = ""
                    }
                }
                Label { text: qsTr("Flugplatz in Enroute NBG") }
                TextField {
                    id: aliasSource
                    Layout.fillWidth: true
                    placeholderText: "MEIERSBERG"
                    maximumLength: 120
                    onEditingFinished: aliasTarget.text = vfClient.mappedAirfield(text)
                }
                Label { text: qsTr("Exakter Name in Vereinsflieger") }
                TextField {
                    id: aliasTarget
                    Layout.fillWidth: true
                    placeholderText: "Meiersberg"
                    maximumLength: 120
                    inputMethodHints: Qt.ImhNoAutoUppercase
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Zuordnung speichern")
                    enabled: vfClient.connected && !vfClient.busy && aliasSource.text.trim() !== "" && aliasTarget.text.trim() !== ""
                    onClicked: {
                        const result = vfClient.saveAirfieldAlias(aliasSource.text, aliasTarget.text)
                        aliasMessage.text = result || qsTr("Zuordnung gespeichert.")
                    }
                }
                Button {
                    Layout.fillWidth: true
                    text: qsTr("Eigene Zuordnung entfernen / Standard wiederherstellen")
                    enabled: vfClient.connected && !vfClient.busy && aliasSource.text.trim() !== ""
                    onClicked: {
                        const result = vfClient.removeAirfieldAlias(aliasSource.text)
                        aliasMessage.text = result || qsTr("Eigene Zuordnung entfernt.")
                        if (!result) aliasTarget.text = vfClient.mappedAirfield(aliasSource.text)
                    }
                }
                Label {
                    id: aliasMessage
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: text !== ""
                }
            }
        }
    }

}
