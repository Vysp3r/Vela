pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    readonly property string uiStateKey: "ComfortPage"
    readonly property var uiStateFields: nightLightPage ? ["startDraft", "endDraft"] : []
    readonly property var uiStateDefaults: ({startDraft: formatTime(preferences.nightLight.start), endDraft: formatTime(preferences.nightLight.end)})
    required property var theme
    required property var preferences
    required property var night
    required property var brightness
    required property bool nightLightPage
    Component.onCompleted: if (!nightLightPage && brightness) brightness.refresh()
    readonly property int firstAvailableBrightness: brightness ? brightness.outputs.findIndex(output => output.available) : -1
    spacing: theme.normal
    property string startDraft: formatTime(preferences.nightLight.start)
    property string endDraft: formatTime(preferences.nightLight.end)
    readonly property bool scheduleDirty: startDraft !== formatTime(preferences.nightLight.start) || endDraft !== formatTime(preferences.nightLight.end)
    readonly property bool validSchedule: parse(startDraft) >= 0 && parse(endDraft) >= 0 && parse(startDraft) !== parse(endDraft)
    function saveSchedule() {
        if (validSchedule && scheduleDirty)
            preferences.setNightLight({start: parse(startDraft), end: parse(endDraft)});
    }
    function revealAnchor(anchor) {
        if (anchor === "brightnessControl" && firstAvailableBrightness < 0) return "brightnessGroup";
        if (anchor === "nightLightTemperature" && preferences.nightLight.mode === "Off") return "nightLightEnabled";
        if ((anchor === "nightLightStart" || anchor === "nightLightEnd") && preferences.nightLight.mode !== "Scheduled") return "nightLightEnabled";
        return anchor;
    }
    function formatTime(m) {
        return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
    }
    function parse(s) {
        return /^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(s) ? Number(s.slice(0, 2)) * 60 + Number(s.slice(3)) : -1;
    }
    SettingsGroup {
        objectName: "brightnessGroup"
        theme: root.theme
        visible: !root.nightLightPage
        enabled: !!root.brightness
        title: ""
        SettingsDescription {
            theme: root.theme
            visible: !!root.brightness && root.brightness.outputs.some(output => !output.available)
            text: "Brightness may be unavailable while a display is asleep or using HDR."
        }
        SettingsDescription {
            theme: root.theme
            text: root.brightness ? root.brightness.error : "Brightness service unavailable."
            color: root.theme.error
            visible: !!text
        }
        SettingsDescription {
            theme: root.theme
            visible: !!root.brightness && !root.brightness.busy && !root.brightness.error && !root.brightness.outputs.length
            text: "No brightness controls detected. Check that your display is awake."
        }
        Repeater {
            model: !root.nightLightPage && root.brightness ? root.brightness.outputs : []
            Column {
                id: display
                required property var modelData
                required property int index
                width: parent.width
                spacing: root.theme.tight
                SettingsDescription {
                    theme: root.theme
                    text: display.modelData.label + " · " + display.modelData.name + " · " + (display.modelData.available ? display.modelData.percent + "%" : display.modelData.detail)
                }
                SettingsSlider {
                    width: parent.width
                    theme: root.theme
                    enabled: display.modelData.available
                    from: 0
                    to: 100
                    stepSize: 1
                    value: display.modelData.percent || 0
                    objectName: display.index === root.firstAvailableBrightness ? "brightnessControl" : ""
                    Accessible.name: display.modelData.name + " brightness"
                    onMoved: root.brightness.setValue(display.modelData, value)
                }
            }
        }
    }

    SettingsGroup {
        theme: root.theme
        visible: root.nightLightPage
        enabled: !!root.night
        title: ""
        SettingsDescription {
            objectName: "nightLightError"
            theme: root.theme
            text: root.night ? root.night.error : "Night Light is unavailable."
            visible: !!text
            color: root.theme.error
        }
        SettingsRow {
            theme: root.theme
            title: "Mode"
            subtitle: ""
            SettingsComboBox {
                width: parent.width
                theme: root.theme
                model: ["Off", "Manual", "Scheduled"]
                objectName: "nightLightEnabled"
                Accessible.name: "Night Light mode"
                currentIndex: model.indexOf(root.preferences.nightLight.mode)
                onActivated: index => root.preferences.setNightLight({
                        mode: model[index]
                    })
            }
        }
        SettingsDescription {
            theme: root.theme
            visible: !!root.night && !!root.night.clockError
            text: root.night ? root.night.clockError || "" : ""
        }
        SettingsDescription {
            theme: root.theme
            visible: root.preferences.nightLight.mode !== "Off"
            text: "Warmth · " + root.preferences.nightLight.temperature + " K · Lower values are warmer"
        }
        SettingsSlider {
            objectName: "nightLightTemperature"
            visible: root.preferences.nightLight.mode !== "Off"
            width: parent.width
            theme: root.theme
            from: 2500
            to: 6500
            stepSize: 100
            value: root.preferences.nightLight.temperature
            Accessible.name: "Night Light temperature in kelvin"
            onMoved: root.preferences.setNightLight({
                temperature: Math.round(value)
            })
        }
        Row {
            width: parent.width
            spacing: root.theme.normal
            visible: root.preferences.nightLight.mode === "Scheduled"
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: root.theme.tight
                SettingsDescription {
                    theme: root.theme
                    text: "Starts at"
                }
                SettingsTextField {
                    width: parent.width
                    theme: root.theme
                    id: nightStart
                    objectName: "nightLightStart"
                    onAccepted: root.saveSchedule()
                    text: root.startDraft
                    onTextEdited: {
                        root.startDraft = text;
                        root.saveSchedule();
                    }
                    placeholderText: "HH:MM"
                    Accessible.name: "Night Light start, local time"
                    maximumLength: 5
                }
            }
            Column {
                width: (parent.width - parent.spacing) / 2
                spacing: root.theme.tight
                SettingsDescription {
                    theme: root.theme
                    text: "Ends at"
                }
                SettingsTextField {
                    width: parent.width
                    theme: root.theme
                    id: nightEnd
                    objectName: "nightLightEnd"
                    onAccepted: root.saveSchedule()
                    text: root.endDraft
                    onTextEdited: {
                        root.endDraft = text;
                        root.saveSchedule();
                    }
                    placeholderText: "HH:MM"
                    Accessible.name: "Night Light end, local time"
                    maximumLength: 5
                }
            }
        }
        SettingsDescription {
            theme: root.theme
            objectName: "nightLightScheduleError"
            text: root.scheduleDirty && !root.validSchedule ? "Use two different times in 24-hour HH:MM format." : ""
            visible: root.preferences.nightLight.mode === "Scheduled" && !!text
            color: root.theme.error
        }
        SettingsDescription {
            theme: root.theme
            visible: root.preferences.nightLight.mode !== "Off"
            text: "Use warmer screen colors at night. This affects color accuracy; HDR results vary by display."
        }
    }

}
