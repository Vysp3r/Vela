pragma ComponentBehavior: Bound
import QtQuick

SettingsCardRow {
    id: root
    required property var field
    required property string value
    signal edited(string value)
    title: field.label
    subtitle: field.help || ""
    readonly property var choices: field.choices || []
    readonly property int choiceIndex: choices.findIndex(c => c.value === value)
    SettingsTextField {
        objectName: "networkOption-" + root.field.key
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width; theme: root.theme
        visible: !root.choices.length && root.field.kind !== "bool"
        text: root.value; placeholderText: root.field.placeholder || ""
        Accessible.name: root.field.label
        onTextEdited: root.edited(text)
    }
    SettingsComboBox {
        objectName: "networkChoice-" + root.field.key
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width; theme: root.theme; visible: root.choices.length > 0
        model: root.choices.map(c => c.label).concat(root.choiceIndex < 0 ? ["Current: " + (root.value || "Default")] : [])
        currentIndex: root.choiceIndex < 0 ? root.choices.length : root.choiceIndex
        Accessible.name: root.field.label
        onActivated: index => { if (index < root.choices.length) root.edited(root.choices[index].value); }
    }
    SettingsSwitch {
        objectName: "networkToggle-" + root.field.key
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        theme: root.theme; visible: root.field.kind === "bool"
        checked: root.value === "yes"
        Accessible.name: root.field.label
        onClicked: root.edited(checked ? "yes" : "no")
    }
}
