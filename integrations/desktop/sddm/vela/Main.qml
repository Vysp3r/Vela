pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Pane {
    id: root
    width: 1280
    height: 720
    padding: 24
    property bool busy: false
    property string message: ""
    property date now: new Date()
    readonly property bool canSubmit: !busy && username.text.trim().length > 0
        && sessions.currentIndex >= 0 && sessions.currentIndex < sessions.count
    readonly property color canvas: "#000000"
    readonly property color foreground: "#ededed"
    readonly property color mutedText: "#939393"
    readonly property color outline: "#3b3b3b"
    readonly property color accent: "#8ab4f8"
    readonly property color errorColor: "#f2a6a6"
    readonly property int outlineWidth: 2
    // Hyprlock draws its outline outside the configured 320 × 54 input.
    readonly property int fieldWidth: 320 + 2 * outlineWidth
    readonly property int fieldHeight: 54 + 2 * outlineWidth
    readonly property int fieldRadius: 14 + outlineWidth
    font.family: "Adwaita Sans"
    font.pixelSize: 16
    palette.window: canvas
    palette.base: canvas
    palette.button: "#202020"
    palette.text: foreground
    palette.windowText: foreground
    palette.buttonText: foreground
    palette.highlight: accent
    palette.highlightedText: canvas
    palette.placeholderText: mutedText
    background: Rectangle { color: root.canvas }

    component LoginField: TextField {
        id: field
        width: root.fieldWidth
        height: root.fieldHeight
        property color restingOutline: root.outline
        property string prompt: ""
        readonly property bool showingPrompt: !length && !preeditText
        readonly property bool keyboardFocus: activeFocus
            && (focusReason === Qt.TabFocusReason || focusReason === Qt.BacktabFocusReason)
        horizontalAlignment: TextInput.AlignHCenter
        color: root.foreground
        background: Rectangle {
            radius: root.fieldRadius
            color: root.canvas
            border.width: root.outlineWidth
            border.color: field.keyboardFocus ? root.accent : field.restingOutline
        }
        cursorDelegate: Rectangle {
            width: 1
            color: root.foreground
            opacity: field.showingPrompt ? 0 : 1
        }
        Text {
            anchors.centerIn: parent
            width: field.width - field.leftPadding - field.rightPadding
            text: field.prompt
            visible: field.showingPrompt
            font: field.font
            color: root.mutedText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    function submit() {
        if (!canSubmit) return;
        message = "";
        busy = true;
        sddm.login(username.text.trim(), password.text, sessions.currentIndex);
        password.clear();
    }
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false;
            root.message = qsTr("Login failed. Check your username and password.");
            password.clear();
            password.forceActiveFocus();
        }
    }
    Item {
        id: form
        anchors.centerIn: parent
        width: root.fieldWidth
        height: Math.max(432, 2 * (161 + status.implicitHeight))
        scale: Math.min(1, root.availableWidth / width, root.availableHeight / height)
        Label {
            objectName: "clock"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -128
            text: Qt.formatTime(root.now, "HH:mm")
            // Hyprlock's Pango sizes use points at 96 DPI.
            font.pixelSize: 128
            font.weight: Font.Light
            font.letterSpacing: -5
        }
        Label {
            objectName: "date"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -42
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Qt.formatDate(root.now, "dddd, MMMM d")
            color: root.mutedText
            font.pixelSize: 21
            elide: Text.ElideRight
        }
        LoginField {
            id: username
            objectName: "username"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 7
            text: userModel.lastUser
            prompt: qsTr("Username")
            enabled: !root.busy
            restingOutline: activeFocus ? root.accent : root.outline
            Accessible.name: qsTr("Username")
            onAccepted: password.forceActiveFocus()
        }
        LoginField {
            id: password
            objectName: "password"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 71
            echoMode: TextInput.Password
            passwordCharacter: "\u25cf"
            font.pixelSize: 17
            prompt: root.busy ? qsTr("Checking…") : qsTr("Enter password")
            restingOutline: root.busy ? root.accent : root.message ? root.errorColor : root.outline
            enabled: !root.busy
            Accessible.name: qsTr("Password")
            onAccepted: root.submit()
            Component.onCompleted: { if (username.text) forceActiveFocus(); else username.forceActiveFocus(); }
        }
        RowLayout {
            id: actions
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 127
            width: parent.width
            spacing: 8
            ComboBox {
                id: sessions
                objectName: "sessions"
                Layout.fillWidth: true
                Layout.minimumWidth: 1
                implicitHeight: 44
                model: sessionModel
                textRole: "name"
                currentIndex: {
                    if (count === 0) return -1;
                    const remembered = sessionModel.lastIndex;
                    return remembered >= 0 && remembered < count ? remembered : 0;
                }
                displayText: currentIndex >= 0 ? currentText : qsTr("Session")
                enabled: !root.busy
                Accessible.name: qsTr("Session")
                background: Rectangle {
                    radius: root.fieldRadius
                    color: root.palette.button
                    border.width: sessions.visualFocus ? root.outlineWidth : 0
                    border.color: root.accent
                }
                indicator: Text {
                    x: sessions.width - width - 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "⌄"
                    color: root.mutedText
                    font.pixelSize: 20
                }
            }
            Button {
                id: loginButton
                objectName: "login"
                Layout.preferredWidth: Math.max(88, implicitWidth)
                implicitHeight: 44
                text: root.busy ? qsTr("Signing in…") : qsTr("Log in")
                enabled: root.canSubmit
                palette.buttonText: loginButton.enabled ? root.canvas : root.mutedText
                background: Rectangle {
                    radius: root.fieldRadius
                    color: loginButton.enabled ? (loginButton.down ? "#719de1" : loginButton.hovered ? "#a6c6fa" : root.accent) : root.palette.button
                    border.width: loginButton.visualFocus ? root.outlineWidth : 0
                    border.color: root.foreground
                }
                onClicked: root.submit()
            }
        }
        Label {
            id: status
            objectName: "status"
            anchors.top: actions.bottom
            anchors.topMargin: 12
            width: parent.width
            text: root.message || (sessions.count === 0 ? qsTr("No sessions are installed.") : "")
            visible: text.length > 0
            color: root.errorColor
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
        }
    }
}
