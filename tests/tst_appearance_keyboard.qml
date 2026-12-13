pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../launcher"
import ".."
TestCase {
    id: testCase
    name: "AppearanceKeyboard"
    width: 640; height: 900
    visible: true
    when: windowShown
    Theme { id: testTheme }
    QtObject {
        id: prefs
        property string colorSchemeError: ""
        property int lightStartMinutes: 480
        property int darkStartMinutes: 1200
        property bool automaticTheme: true
        property bool lightTheme: false
        property bool oledBlack: false
        property var nightLight: ({mode:"Off", start:1200, end:420, temperature:4000})
        function setNightLight(patch) { nightLight = Object.assign({}, nightLight, patch); }
        function save() {}
        property int scheduleWrites: 0
        function setSchedule(light, dark) {
            if (light < 0 || dark < 0 || light === dark) return false;
            lightStartMinutes = light; darkStartMinutes = dark; scheduleWrites++; return true;
        }
    }
    AppearanceSettings { id: page; width: 600; theme: testTheme; preferences: prefs }
    QtObject {
        id: style
        property bool loaded: true
        property bool busy: false
        property bool applying: false
        property string family: "Adwaita Sans"
        property real pointSize: 11
        property string iconTheme: "Adwaita"
        property var fonts: ["Adwaita Sans", "Sans Serif"]
        property var iconThemes: [{id:"Adwaita", name:"Adwaita"}, {id:"Papirus", name:"Papirus"}]
        property string error: ""
        property string notice: ""
        property int writes: 0
        property var requested: null
        function apply(family, size, theme) {
            writes++;
            requested = {family: family, size: size, theme: theme};
            error = "";
            applying = true;
            busy = true;
        }
        function finish(failure) {
            if (!failure) {
                family = requested.family;
                pointSize = requested.size;
                iconTheme = requested.theme;
            }
            error = failure;
            applying = false;
            busy = false;
        }
    }
    Component { id: styleEditor; DesktopStyleSettings { width: 600; theme: testTheme; service: style } }
    function init() {
        style.loaded = true; style.busy = false; style.applying = false;
        style.family = "Adwaita Sans"; style.pointSize = 11; style.iconTheme = "Adwaita";
        style.error = ""; style.notice = "";
        testTheme.textScale = 1; testTheme.fontPointSize = 10.5;
    }
    function test_style_selections_apply_immediately_with_keyboard() {
        const editor = createTemporaryObject(styleEditor, testCase);
        verify(editor);
        const font = findChild(editor, "interfaceFontCombo");
        const size = findChild(editor, "interfaceFontSizeCombo");
        const icons = findChild(editor, "iconThemeCombo");
        const preview = findChild(editor, "interfaceFontPreview");
        const writes = style.writes;
        verify(!findChild(editor, "applyDesktopStyle"));
        verify(!findChild(editor, "refreshDesktopStyle"));
        font.forceActiveFocus(); keyClick(Qt.Key_Down);
        compare(style.writes, writes + 1);
        compare(style.requested, {family: "Sans Serif", size: 11, theme: "Adwaita"});
        verify(!font.enabled); verify(!size.enabled); verify(!icons.enabled);
        style.finish("Configuration is not writable");
        compare(font.currentText, "Adwaita Sans");
        compare(preview.font.family, "Adwaita Sans");
        compare(findChild(editor, "desktopStyleStatus").text, style.error);

        font.forceActiveFocus(); keyClick(Qt.Key_Down);
        style.finish("");
        compare(font.currentText, "Sans Serif");
        compare(font.model, ["Adwaita Sans", "Sans Serif"]);
        compare(preview.font.family, "Sans Serif");
        size.forceActiveFocus(); keyClick(Qt.Key_Down);
        compare(style.requested, {family: "Sans Serif", size: 12, theme: "Adwaita"});
        style.finish("");
        compare(preview.font.pointSize, 12);
        icons.forceActiveFocus(); keyClick(Qt.Key_Down);
        compare(style.requested, {family: "Sans Serif", size: 12, theme: "Papirus"});
        style.finish("");
        compare(icons.currentText, "Papirus");
        compare(style.writes, writes + 4);

        style.family = "External font";
        style.pointSize = 11.5;
        style.iconTheme = "Adwaita";
        compare(font.currentText, "External font");
        compare(size.currentText, "11.5 pt");
        compare(icons.currentText, "Adwaita");
        compare(style.writes, writes + 4);
    }
    function test_style_feedback_distinguishes_refresh_from_apply() {
        const editor = createTemporaryObject(styleEditor, testCase);
        verify(editor);
        const font = findChild(editor, "interfaceFontCombo");
        const status = findChild(editor, "desktopStyleStatus");
        style.notice = "Previously applied";
        style.busy = true;
        compare(status.text, "Loading fonts and icon themes…");
        verify(!font.enabled);
        style.applying = true;
        compare(status.text, "Applying fonts and icons…");
        style.error = "Configuration is not writable";
        compare(status.text, style.error);
    }
    QtObject {
        id: comfortService
        property string error: ""
        property string clockError: ""
        property bool applied: false
        property bool busy: false
        property var outputs: [{label:"Display", name:"DP-1", percent:50, available:true}]
        function refresh() {}
    }
    Component {
        id: comfortEditor
        ComfortPage {
            width: 600; theme: testTheme; preferences: prefs
            night: comfortService; brightness: comfortService
        }
    }
    function test_night_schedule_and_simple_brightness() {
        prefs.setNightLight({mode:"Off", start:1200, end:420});
        const editor = createTemporaryObject(comfortEditor, testCase, {nightLightPage: true});
        verify(editor);
        verify(!findChild(editor, "nightLightError").visible);
        comfortService.applied = true;
        verify(!findChild(editor, "nightLightError").visible);
        comfortService.error = "Night Light could not be applied";
        compare(findChild(editor, "nightLightError").text, comfortService.error);
        verify(findChild(editor, "nightLightError").visible);
        comfortService.error = "";
        verify(!findChild(editor, "nightLightTemperature").visible);
        compare(editor.revealAnchor("nightLightTemperature"), "nightLightEnabled");
        prefs.setNightLight({mode:"Scheduled"});
        verify(findChild(editor, "nightLightTemperature").visible);
        const start = findChild(editor, "nightLightStart");
        verify(!findChild(editor, "saveNightSchedule"));
        verify(!findChild(editor, "discardNightSchedule"));
        function editTime(value) {
            start.forceActiveFocus(); keyClick(Qt.Key_A, Qt.ControlModifier);
            for (const character of value) keyClick(character === ":" ? Qt.Key_Colon : Qt.Key_0 + Number(character));
        }
        editTime("07:00"); keyClick(Qt.Key_Return);
        compare(prefs.nightLight.start, 1200);
        verify(findChild(editor, "nightLightScheduleError").visible);
        editTime("21:30");
        compare(prefs.nightLight.start, 1290);
        editTime("22:00");
        compare(prefs.nightLight.start, 1320);
        compare(start.text, "22:00");
        const end = findChild(editor, "nightLightEnd");
        end.text = "22:00"; end.textEdited();
        compare(prefs.nightLight.end, 420);
        verify(findChild(editor, "nightLightScheduleError").visible);
        end.text = "06:00"; end.textEdited();
        compare(prefs.nightLight.end, 360);
        verify(!findChild(editor, "nightLightScheduleError").visible);
        verify(!findChild(editor, "brightnessGroup").visible);
        const brightness = createTemporaryObject(comfortEditor, testCase, {nightLightPage: false});
        verify(brightness);
        verify(!findChild(brightness, "nightLightEnabled").visible);
        verify(findChild(brightness, "brightnessControl").visible);
        comfortService.error = "Display is asleep";
        verify(!findChild(brightness, "brightnessRefresh"));
        verify(!findChild(brightness, "brightnessSetup"));
        comfortService.error = "";
    }

    function test_schedule_has_no_save_controls_or_implicit_writes() {
        verify(!findChild(page, "saveThemeSchedule"));
        verify(!findChild(page, "discardThemeSchedule"));
        const writes = prefs.scheduleWrites;
        page.lightDraft = "10:00";
        page.lightDraft = "25:00";
        verify(findChild(page, "themeScheduleError").visible);
        compare(prefs.scheduleWrites, writes);
    }
    function test_schedule_autosaves_and_invalid_times_stay_drafts() {
        const light = findChild(page, "lightStartTime");
        const dark = findChild(page, "darkStartTime");
        light.text = "09:30"; light.textEdited();
        dark.text = "21:15"; dark.textEdited();
        const writes = prefs.scheduleWrites;
        dark.forceActiveFocus(); keyClick(Qt.Key_Return);
        compare(prefs.scheduleWrites, writes);
        compare(prefs.lightStartMinutes, 570);
        compare(prefs.darkStartMinutes, 1275);
        verify(!findChild(page, "themeScheduleError").visible);
        light.text = "25:00"; light.textEdited();
        light.forceActiveFocus(); keyClick(Qt.Key_Return);
        compare(prefs.lightStartMinutes, 570);
        verify(findChild(page, "themeScheduleError").visible);
        light.text = "21:15"; light.textEdited();
        keyClick(Qt.Key_Return);
        compare(prefs.lightStartMinutes, 570);
    }
}
