import QtQuick
import QtTest
import ".."
import "../launcher"

TestCase {
    name: "StatusButton"
    visible: true
    width: 420; height: 180
    when: windowShown
    Theme { id: controlTheme; reducedMotion: true }
    StatusButton { id: button; x: 20; y: 20; width: 180; theme: controlTheme; label: "Delete" }
    Item {
        id: viewport
        y: 80; width: 180; height: 100
        clip: true
        StatusButton { id: edgeButton; width: viewport.width; theme: controlTheme; label: "Refresh" }
        SettingsSwitch { id: edgeSwitch; y: 35; width: viewport.width; theme: controlTheme; text: "Enable" }
        SettingsSlider { id: edgeSlider; y: 65; width: viewport.width; theme: controlTheme }
    }
    FadeVisibility { id: fade; theme: controlTheme }
    Item { id: page; PageFade { id: reveal; theme: controlTheme; target: page } }
    SignalSpy { id: activation; target: button; signalName: "activated" }
    function cleanup() {
        button.enabled = true; button.destructive = false; button.quietDestructive = false;
        button.suggested = false; button.active = false;
        button.width = 180; button.detail = Qt.binding(() => button.label);
        button.iconName = ""; button.tile = false; button.tooltipEnabled = true;
        controlTheme.lightTheme = false; controlTheme.oledBlack = false;
        activation.clear();
    }
    function test_focus_stays_inside_clipped_controls() {
        edgeButton.forceActiveFocus();
        compare(edgeButton.border.color, controlTheme.actionFocus);
        compare(edgeButton.border.width, controlTheme.focusWidth);
        edgeSwitch.forceActiveFocus();
        compare(edgeSwitch.indicator.border.color, controlTheme.actionFocus);
        compare(edgeSwitch.indicator.border.width, controlTheme.focusWidth);
        edgeSlider.forceActiveFocus();
        for (const value of [edgeSlider.from, edgeSlider.to]) {
            edgeSlider.value = value;
            const handle = edgeSlider.handle;
            verify(handle.x >= 0 && handle.x + handle.width <= viewport.width);
            compare(handle.border.color, controlTheme.actionFocus);
            compare(handle.border.width, controlTheme.focusWidth);
        }
        verify(edgeButton.border.color !== controlTheme.actionFocus);
    }
    function test_tooltips_add_information() {
        const tip = findChild(button, "statusButtonToolTip");
        verify(tip);
        tip.delay = 0;
        button.forceActiveFocus();
        verify(!tip.visible);

        button.detail = "Permanently remove this entry";
        tryCompare(tip, "visible", true);
        compare(tip.text, button.detail);
        button.detail = button.label;
        tryCompare(tip, "visible", false);

        button.width = 28;
        tryCompare(tip, "visible", true);
        compare(tip.text, button.label);
        button.width = 180;
        tryCompare(tip, "visible", false);

        button.iconName = "document-save-symbolic";
        tryCompare(tip, "visible", true);
        compare(tip.text, button.label);
        button.tile = true;
        tryCompare(tip, "visible", false);
        button.tile = false;
        tryCompare(tip, "visible", true);
        button.tooltipEnabled = false;
        tryCompare(tip, "visible", false);
    }
    function test_motionLifecycle() {
        controlTheme.reducedMotion = false;
        fade.shown = true;
        verify(fade.presenting);
        tryCompare(fade, "opacity", 1);
        fade.shown = false;
        verify(fade.presenting);
        tryCompare(fade, "presenting", false);
        fade.shown = true;
        wait(30);
        fade.shown = false;
        fade.shown = true;
        tryCompare(fade, "opacity", 1);
        fade.shown = false;
        wait(20);
        fade.immediate = true;
        compare(fade.opacity, 0);
        fade.immediate = false;
        fade.shown = true;
        tryCompare(fade, "opacity", 1);
        controlTheme.reducedMotion = true;
        fade.shown = false;
        compare(fade.opacity, 0);
        verify(!fade.presenting);
    }
    function test_keyboard_and_disabled() {
        button.destructive = true;
        button.forceActiveFocus();
        keyClick(Qt.Key_Space); compare(activation.count, 1);
        keyClick(Qt.Key_Return); compare(activation.count, 2);
        button.enabled = false;
        keyClick(Qt.Key_Space); mouseClick(button); button.trigger();
        compare(activation.count, 2);
        verify(!button.activeFocusOnTab);
        compare(button.color, controlTheme.buttonBackground);
    }
    function test_reduce_motion_during_page_reveal() {
        controlTheme.reducedMotion = false;
        reveal.reveal();
        verify(reveal.running);
        controlTheme.reducedMotion = true;
        verify(!reveal.running);
        compare(page.opacity, 1);
        reveal.reveal();
        verify(!reveal.running);
    }
    function contrast(a, b) {
        function luminance(c) {
            function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
            return .2126 * linear(c.r) + .7152 * linear(c.g) + .0722 * linear(c.b);
        }
        const x = luminance(a), y = luminance(b);
        return (Math.max(x,y) + .05) / (Math.min(x,y) + .05);
    }
    function test_action_contrast_and_selection() {
        for (const scale of [1, 1.25]) {
            controlTheme.uiScale = scale;
            for (const mode of ["dark", "light", "oled"]) {
                controlTheme.lightTheme = mode === "light"; controlTheme.oledBlack = mode === "oled";
                for (const color of [controlTheme.suggestedAction, controlTheme.suggestedActionHover, controlTheme.suggestedActionPressed])
                    verify(contrast(color, controlTheme.actionText) >= 4.5, scale + " " + mode + " " + color);
                button.destructive = true;
                compare(button.foreground, controlTheme.destructiveActionText);
                verify(!button.filledAction);
                for (const tint of [controlTheme.destructiveAction, controlTheme.destructiveActionHover, controlTheme.destructiveActionPressed]) {
                    verify(tint.a <= 0.36);
                    for (const surface of [controlTheme.window, controlTheme.card, controlTheme.popover]) {
                        const background = Qt.rgba(tint.r * tint.a + surface.r * (1 - tint.a),
                            tint.g * tint.a + surface.g * (1 - tint.a), tint.b * tint.a + surface.b * (1 - tint.a), 1);
                        verify(contrast(background, controlTheme.destructiveActionText) >= 4.5, scale + " " + mode + " destructive contrast " + contrast(background, controlTheme.destructiveActionText) + " " + surface + " " + tint);
                    }
                }
                button.quietDestructive = true;
                compare(button.foreground, controlTheme.destructiveActionText);
                button.destructive = false; button.quietDestructive = false;
                button.active = true;
                compare(button.color, controlTheme.accentSurface);
                compare(button.foreground, controlTheme.accent);
                button.active = false;
            }
        }
    }
}
