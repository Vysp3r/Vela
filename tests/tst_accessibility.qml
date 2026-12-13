import QtQuick
import QtTest
import ".."
import "../launcher"

TestCase {
    id: testCase
    property alias rowTheme: theme
    name: "Accessibility"
    width: 680; height: 1000
    visible: true
    when: windowShown
    Theme { id: theme; textScale: prefs.textScale; highContrast: prefs.highContrast; largeTargets: prefs.largeTargets; reducedMotion: prefs.reducedMotion }
    QtObject {
        id: prefs
        property real textScale: 1
        property bool highContrast: false
        property bool largeTargets: false
        property bool reducedMotion: false
        function save() {}
    }
    Component {
        id: cardGroup
        Item {
            property alias field: field
            property alias firstRow: firstRow
            property alias lastRow: lastRow
            SettingsRowGroup {
                theme: testCase.rowTheme
                SettingsCardRow {
                    id: firstRow
                    theme: testCase.rowTheme
                    title: "Connection name"
                    subtitle: "This name identifies a saved connection and can be changed without reconnecting."
                    SettingsTextField {
                        id: field
                        theme: testCase.rowTheme
                        width: parent.width
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Saved connection"
                    }
                }
                SettingsCardRow { theme: testCase.rowTheme; title: "Unavailable choice"; visible: false }
                SettingsCardRow { id: lastRow; theme: testCase.rowTheme; title: "Data usage" }
            }
        }
    }
    function cleanup() { prefs.textScale = 1; prefs.highContrast = false; prefs.largeTargets = false; prefs.reducedMotion = false; theme.lightTheme = false; theme.oledBlack = false; }
    function test_adwaita_surfaces_and_black_variant() {
        theme.lightTheme = true;
        compare(theme.window, "#fafafb");
        compare(theme.view, "#ffffff");
        compare(theme.popover, "#ffffff");
        compare(theme.accent, "#0461be");
        theme.lightTheme = false;
        compare(theme.window, "#222226");
        compare(theme.view, "#1d1d20");
        compare(theme.headerbar, "#2e2e32");
        compare(theme.popover, "#36363a");
        compare(theme.accent, "#81d0ff");
        const roles = ["text", "accent", "accentBackground", "accentText", "success", "warning", "error", "errorBackground", "suggestedAction", "destructiveActionText"];
        const dark = roles.map(role => theme[role]);
        theme.oledBlack = true;
        compare(theme.window, "#000000");
        compare(theme.view, "#000000");
        compare(theme.headerbar, "#000000");
        roles.forEach((role, index) => compare(theme[role], dark[index], role));
        theme.lightTheme = true;
        compare(theme.window, "#fafafb");
    }
    function test_readability_and_size_modes() {
        prefs.textScale = 1.3;
        compare(theme.bodyText, 18);
        verify(theme.controlHeight >= 52);
        prefs.highContrast = true;
        compare(theme.secondaryText, theme.text);
        compare(theme.mutedText, theme.text);
        compare(theme.focusWidth, 3);
        compare(theme.switchTrack, theme.view);
        verify(theme.switchTrack !== theme.text);
        theme.lightTheme = true;
        compare(theme.secondaryText, theme.text);
        theme.lightTheme = false;
    }
    function test_large_targets_and_reduced_motion_tokens() {
        prefs.largeTargets = true;
        compare(theme.controlHeight, 48);
        prefs.reducedMotion = true;
        compare(theme.fastDuration, 0);
    }
    function test_card_rows_stack_without_losing_the_editor_data() {
        return [
            {tag: "light", light: true, black: false},
            {tag: "dark", light: false, black: false},
            {tag: "pure-black", light: false, black: true}
        ];
    }
    function test_card_rows_stack_without_losing_the_editor(data) {
        theme.lightTheme = data.light;
        theme.oledBlack = data.black;
        const fixture = createTemporaryObject(cardGroup, testCase, {width: 620});
        verify(fixture);
        const row = fixture.firstRow;
        const field = fixture.field;
        const wideRight = field.mapToItem(row, field.width, field.height);
        verify(field.x + field.parent.x > theme.normal);
        fuzzyCompare(wideRight.x, row.width - theme.normal, 0.01);
        field.forceActiveFocus();
        verify(field.activeFocus);
        field.text = "Draft name";

        prefs.textScale = 1.3;
        fixture.width = 300;
        const narrowBottom = field.mapToItem(row, field.width, field.height);
        compare(field.width, row.width - 2 * theme.normal);
        fuzzyCompare(narrowBottom.y, row.height - theme.normal, 0.01);
        verify(narrowBottom.y - field.height > theme.normal + theme.bodyText + theme.smallText);
        verify(field.activeFocus);
        compare(field.text, "Draft name");
        compare(row.topLeftRadius, theme.cardRadius);
        compare(row.bottomLeftRadius, 0);
        compare(fixture.lastRow.topLeftRadius, 0);
        compare(fixture.lastRow.bottomLeftRadius, theme.cardRadius);
    }
}
