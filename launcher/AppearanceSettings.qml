pragma ComponentBehavior: Bound
import QtQuick
Column {
    id: root
    readonly property string uiStateKey: "AppearanceSettings"
    readonly property var uiStateFields: ["lightDraft", "darkDraft"]
    readonly property var uiStateDefaults: ({lightDraft: formatTime(preferences.lightStartMinutes), darkDraft: formatTime(preferences.darkStartMinutes)})
    required property var theme
    required property var preferences
    spacing: theme.normal
    property string lightDraft: formatTime(preferences.lightStartMinutes)
    property string darkDraft: formatTime(preferences.darkStartMinutes)
    readonly property bool scheduleDirty: lightDraft !== formatTime(preferences.lightStartMinutes) || darkDraft !== formatTime(preferences.darkStartMinutes)
    readonly property bool validSchedule: parseTime(lightDraft) >= 0 && parseTime(darkDraft) >= 0 && parseTime(lightDraft) !== parseTime(darkDraft)
    function revealAnchor(anchor) {
        if (!preferences.automaticTheme && ["lightStartTime", "darkStartTime", "automaticOledSwitch"].includes(anchor)) return "themeModeCombo";
        return anchor;
    }
    function formatTime(m) { return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0"); }
    function saveSchedule() {
        if (validSchedule && scheduleDirty)
            preferences.setSchedule(parseTime(lightDraft), parseTime(darkDraft));
    }
    function parseTime(s) { return /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(s) ? Number(s.slice(0,2))*60+Number(s.slice(3)) : -1; }
                        SettingsGroup {
                            theme: root.theme
                            title: "Color Scheme"
                            SettingsRow {
                                theme: root.theme
                                title: "Color mode"
                                SettingsComboBox {
                                    objectName: "themeModeCombo"
                                    width: parent.width
                                    theme: root.theme
                                    model: ["Automatic", "Light", "Dark", "Pure Black"]
                                    optionDescriptions: ["Switch at the times below.", "Light surfaces throughout the day.", "Dark charcoal surfaces throughout the day.", "Pure black surfaces for OLED screens."]
                                    Accessible.name: "Color mode"
                                    currentIndex: root.preferences.automaticTheme ? 0 : root.preferences.lightTheme ? 1 : root.preferences.oledBlack ? 3 : 2
                                    onActivated: index => root.preferences.setThemeMode(["Automatic", "Light", "Dark", "OLED"][index])
                                }
                            }
                        }
                        SettingsGroup {
                            theme: root.theme
                            title: "Automatic schedule"
                            description: "Local time · 24-hour format"
                            visible: root.preferences.automaticTheme
                            SettingsSwitch {
                                objectName: "automaticOledSwitch"
                                width: parent.width
                                theme: root.theme
                                visible: root.preferences.automaticTheme
                                text: "Use pure black at night"
                                checked: root.preferences.oledBlack
                                onToggled: {
                                    root.preferences.oledBlack = checked;
                                    root.preferences.save();
                                }
                            }
                            Row {
                                visible: root.preferences.automaticTheme
                                width: parent.width
                                spacing: root.theme.normal
                                Column {
                                    width: (parent.width - parent.spacing) / 2
                                    spacing: root.theme.tight
                                    Text {
                                        width: parent.width
                                        wrapMode: Text.Wrap
                                        text: "Light starts"
                                        color: root.theme.text
                                        font.family: root.theme.fontFamily
                                        font.pixelSize: root.theme.bodyText
                                    }
                                    TimeField {
                                        id: lightTime
                                        objectName: "lightStartTime"
                                        text: root.lightDraft
                                        onTextEdited: {
                                            root.lightDraft = text;
                                            root.saveSchedule();
                                        }
                                        Accessible.name: "Light starts, 24-hour time"
                                    }
                                }
                                Column {
                                    width: (parent.width - parent.spacing) / 2
                                    spacing: root.theme.tight
                                    Text {
                                        width: parent.width
                                        wrapMode: Text.Wrap
                                        text: "Dark starts"
                                        color: root.theme.text
                                        font.family: root.theme.fontFamily
                                        font.pixelSize: root.theme.bodyText
                                    }
                                    TimeField {
                                        id: darkTime
                                        objectName: "darkStartTime"
                                        text: root.darkDraft
                                        onTextEdited: {
                                            root.darkDraft = text;
                                            root.saveSchedule();
                                        }
                                        Accessible.name: "Dark starts, 24-hour time"
                                    }
                                }
                            }
                            Text {
                                objectName: "themeScheduleError"
                                textFormat: Text.PlainText
                                text: root.scheduleDirty && !root.validSchedule ? "Use two different times in 24-hour HH:MM format." : ""
                                width: parent.width
                                visible: !!text
                                wrapMode: Text.Wrap
                                color: root.theme.error
                                font.family: root.theme.fontFamily
                                font.pixelSize: root.theme.smallText
                                Accessible.role: Accessible.StaticText
                            }
                        }


    Text {
        objectName: "colorSchemeError"
        width: parent.width
        text: root.preferences.colorSchemeError || ""
        visible: !!text
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: root.theme.error
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.smallText
        Accessible.role: Accessible.StaticText
    }
    DesktopStyleSettings {
        width: parent.width
        theme: root.theme
        service: root.preferences.desktopAppearance || null
    }
    component TimeField: SettingsTextField { theme: root.theme; width: parent.width; placeholderText: "HH:MM"; maximumLength: 5; onAccepted: root.saveSchedule() }
}
