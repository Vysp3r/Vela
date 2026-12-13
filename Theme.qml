import QtQuick
import "." as ThemeColors
QtObject {
    property bool lightTheme: false
    property bool highContrast: false
    property bool largeTargets: false
    property real textScale: 1
    property bool oledBlack: false
    id: root
    readonly property ThemeColors.SharedPalette fontPalette: ThemeColors.SharedPalette {}
    property string fontFamily: fontPalette.fontFamily
    property real fontPointSize: 10.5
    // Adwaita 1.10 CSS roles. Resolve translucent colors to opaque RGB for the
    // shared GTK/Qt palette adapter. Pure Black changes only neutral surfaces.
    readonly property color window: lightTheme ? "#fafafb" : oledBlack ? "#000000" : "#222226"
    readonly property color view: lightTheme ? "#ffffff" : oledBlack ? "#000000" : "#1d1d20"
    readonly property color headerbar: lightTheme ? "#ffffff" : oledBlack ? "#000000" : "#2e2e32"
    readonly property color popover: lightTheme ? "#ffffff" : oledBlack ? "#1f1f1f" : "#36363a"
    readonly property color card: lightTheme ? "#ffffff" : Qt.tint(window, Qt.rgba(1, 1, 1, 0.08))
    readonly property color text: lightTheme ? Qt.tint(window, Qt.rgba(0, 0, 6 / 255, 0.8)) : "#ffffff"
    readonly property color secondaryText: highContrast ? text : Qt.tint(window, Qt.rgba(text.r, text.g, text.b, 0.70))
    readonly property color mutedText: highContrast ? text : Qt.tint(window, Qt.rgba(text.r, text.g, text.b, 0.55))
    readonly property color border: highContrast ? secondaryText : Qt.tint(window, Qt.rgba(text.r, text.g, text.b, 0.15))
    readonly property color popoverBorder: highContrast ? text : Qt.tint(popover, Qt.rgba(text.r, text.g, text.b, 0.15))
    readonly property color accent: lightTheme ? "#0461be" : "#81d0ff"
    readonly property color accentBackground: highContrast ? "#1c71d8" : "#3584e4"
    readonly property color accentSurface: Qt.tint(window, Qt.rgba(accentBackground.r, accentBackground.g, accentBackground.b, 0.15))
    readonly property color accentText: "#ffffff"
    readonly property color accentHover: Qt.tint(accentBackground, Qt.rgba(1, 1, 1, 0.10))
    readonly property color accentPressed: Qt.tint(accentBackground, Qt.rgba(0, 0, 0, 0.10))
    readonly property color success: lightTheme ? "#007c3d" : "#78e9ab"
    readonly property color successBackground: lightTheme ? "#2ec27e" : "#26a269"
    readonly property color warning: lightTheme ? "#905400" : "#ffc252"
    readonly property color warningBackground: lightTheme ? "#e5a50a" : "#cd9309"
    readonly property color warningForeground: Qt.tint(warningBackground, Qt.rgba(0, 0, 0, 0.8))
    readonly property color error: lightTheme ? "#c30000" : "#ff938c"
    readonly property color errorBackground: lightTheme ? "#e01b24" : "#c01c28"
    readonly property color linkVisited: lightTheme ? "#613583" : "#dc8add"
    readonly property color hover: Qt.tint(card, Qt.rgba(text.r, text.g, text.b, 0.07))
    readonly property color errorSurface: Qt.tint(window, Qt.rgba(error.r, error.g, error.b, 0.10))
    readonly property color shadow: "#000000"
    readonly property color light: Qt.tint(window, Qt.rgba(1, 1, 1, 0.15))
    readonly property color midlight: Qt.tint(window, Qt.rgba(text.r, text.g, text.b, 0.10))
    readonly property color disabledText: mutedText
    // Keep white text on filled actions at 4.5:1 with Adwaita's darker blue-4.
    readonly property color suggestedAction: "#1c71d8"
    readonly property color destructiveActionText: error
    readonly property color destructiveAction: Qt.rgba(destructiveActionText.r, destructiveActionText.g, destructiveActionText.b, 0.07)
    readonly property color actionFocus: Qt.rgba(accent.r, accent.g, accent.b, highContrast ? 0.8 : 0.5)
    readonly property color actionText: "#ffffff"
    readonly property color suggestedActionHover: Qt.darker(suggestedAction, 1.08)
    readonly property color suggestedActionPressed: Qt.darker(suggestedAction, 1.15)
    readonly property color destructiveActionHover: Qt.rgba(destructiveActionText.r, destructiveActionText.g, destructiveActionText.b, 0.10)
    readonly property color destructiveActionPressed: Qt.rgba(destructiveActionText.r, destructiveActionText.g, destructiveActionText.b, 0.12)
    readonly property color buttonBackground: lightTheme ? Qt.rgba(0, 0, 0, 0.08) : Qt.rgba(1, 1, 1, 0.10)
    readonly property color buttonHoverBackground: lightTheme ? Qt.rgba(0, 0, 0, 0.13) : Qt.rgba(1, 1, 1, 0.16)
    readonly property color buttonPressedBackground: lightTheme ? Qt.rgba(0, 0, 0, 0.18) : Qt.rgba(1, 1, 1, 0.22)
    readonly property color hoverOverlay: lightTheme ? Qt.rgba(0, 0, 0, hoverOpacity) : Qt.rgba(1, 1, 1, hoverOpacity)
    readonly property color pressedOverlay: lightTheme ? Qt.rgba(0, 0, 0, pressedOpacity) : Qt.rgba(1, 1, 1, pressedOpacity)
    function selectionBackground(pressed, hovered) {
        return pressed ? Qt.tint(accentSurface, pressedOverlay)
            : hovered ? Qt.tint(accentSurface, hoverOverlay) : accentSurface;
    }
    function iconPath(name) { return "../icons/" + (lightTheme ? "light/" : "") + name + ".svg"; }
    function volumeIcon(volume, muted) {
        if (muted || volume <= 0) return "audio-volume-muted-symbolic";
        if (volume < 0.34) return "audio-volume-low-symbolic";
        if (volume < 0.67) return "audio-volume-medium-symbolic";
        return "audio-volume-high-symbolic";
    }
    property bool reducedMotion: false
    property real uiScale: 1
    readonly property int focusWidth: highContrast ? 3 : 2
    readonly property real dragThreshold: 10 * uiScale
    readonly property int tight: 6
    readonly property int normal: 12
    readonly property int section: 18
    readonly property int major: 24
    readonly property int extraLarge: 36
    readonly property int windowRadius: 15
    readonly property int cardRadius: 11
    readonly property int controlRadius: 9
    readonly property color switchTrack: highContrast ? view : popoverBorder
    readonly property real switchWidth: 48 * uiScale
    readonly property real switchHeight: 28 * uiScale
    readonly property real switchRadius: switchHeight / 2
    readonly property real switchThumbInset: 4 * uiScale
    readonly property real sliderTrackHeight: 6 * uiScale
    readonly property real sliderHandleSize: 20 * uiScale
    readonly property color sliderHandle: lightTheme ? "#ffffff" : "#deddda"
    readonly property int searchHeight: Math.max(controlHeight, Math.round(44 * uiScale * textScale))
    readonly property int launcherMinimumHeight: Math.round(520 * uiScale)
    readonly property int networkPanelWidth: Math.round(960 * uiScale)
    readonly property int networkPanelHeight: Math.round(780 * uiScale)
    readonly property int workspacePreviewWidth: Math.round(160 * uiScale)
    readonly property int workspacePreviewMaximum: 5
    readonly property int workspaceDuration: 1600
    readonly property int audioPanelHeight: Math.round(740 * uiScale)
    readonly property int displayPanelWidth: Math.round(1000 * uiScale)
    readonly property int displayPanelHeight: Math.round(900 * uiScale)
    readonly property int displayContentWidth: Math.round(720 * uiScale)
    readonly property int setupActionWidth: Math.round(144 * uiScale)
    readonly property int setupIconSize: Math.round(48 * uiScale)
    readonly property int setupWindowWidth: Math.round(680 * uiScale)
    readonly property int setupWindowHeight: Math.round(560 * uiScale)
    readonly property int settingsPanelWidth: Math.round(960 * uiScale)
    readonly property int settingsPanelHeight: Math.round(780 * uiScale)
    readonly property int settingsContentWidth: Math.round(680 * uiScale)
    readonly property int settingsRowBreakpoint: Math.round(420 * uiScale)
    readonly property int settingsSidebarWidth: Math.round(168 * uiScale * textScale)
    readonly property int settingsSidebarBreakpoint: Math.round(640 * uiScale)
    readonly property int displayOverviewHeight: Math.round(220 * uiScale)
    readonly property int displayOverviewMinimumHeight: Math.round(100 * uiScale)
    readonly property int controlHeight: Math.round(Math.max(largeTargets ? 48 : 40, 40 * textScale * fontScale) * uiScale)
    readonly property int mediaHeaderMaximumWidth: Math.round(420 * uiScale)
    readonly property int powerPanelWidth: Math.round(620 * uiScale)
    readonly property int actionTileHeight: Math.round(112 * uiScale)
    readonly property int actionTileIconSize: Math.round(32 * uiScale)
    readonly property int notificationWidth: Math.round(380 * uiScale)
    readonly property int notificationCloseSize: Math.round(28 * uiScale)
    readonly property int notificationPadding: Math.round(16 * uiScale * textScale)
    readonly property int notificationIconSize: Math.round(32 * uiScale)
    readonly property int notificationRadius: Math.round(16 * uiScale)
    readonly property int appIconSize: Math.round(48 * uiScale)
    readonly property real appTileHeight: 116 * uiScale
    readonly property real hoverOpacity: 0.10
    readonly property real pressedOpacity: 0.17
    readonly property real disabledOpacity: 0.45
    readonly property real fontScale: fontPointSize / 10.5
    readonly property int smallText: Math.round(13 * uiScale * textScale * fontScale)
    readonly property int bodyText: Math.round(14 * uiScale * textScale * fontScale)
    readonly property int headingText: Math.round(17 * uiScale * textScale * fontScale)
    readonly property int clockText: Math.round(36 * uiScale * textScale * fontScale)
    readonly property int titleText: Math.round(23 * uiScale * textScale * fontScale)
    readonly property int captionText: Math.round(16 * uiScale * textScale * fontScale)
    readonly property int iconSize: Math.round(20 * uiScale)
    readonly property int fastDuration: reducedMotion ? 0 : 90
    readonly property int pageDuration: reducedMotion ? 0 : 140
}
