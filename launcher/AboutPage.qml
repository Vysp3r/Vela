pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../services"

Column {
    id: root
    required property var theme
    property bool copied: false
    property bool diagnosticsExpanded: false
    property bool setupAvailable: false
    signal linkRequested(string url)
    signal setupRequested()
    objectName: "aboutSettings"
    spacing: theme.normal
    DetailCard {
        width: parent.width; theme: root.theme
        objectName: "aboutAppCard"
        title: "Vela"
        titleSize: root.theme.headingText
        subtitle: "A minimal, keyboard-first desktop shell for Hyprland, built with Quickshell and Rust."
        badge: Backend.build.version ? "Version " + Backend.build.version : ""
        appIconSource: Qt.resolvedUrl("vela-logo.svg")
        iconTileSize: 48 * root.theme.uiScale
        expanded: true
        expandedContent: Flow {
            width: parent.width
            spacing: root.theme.tight
            StatusButton {
                objectName: "aboutProjectLink"
                theme: root.theme
                width: Math.min(implicitWidth, parent.width)
                label: "Project on GitHub"
                detail: "github.com/Vysp3r/Vela · Opens in your browser"
                onActivated: root.linkRequested("https://github.com/Vysp3r/Vela")
            }
            StatusButton {
                objectName: "aboutGithubLink"
                theme: root.theme
                width: Math.min(implicitWidth, parent.width)
                label: "Created by Vysp3r"
                flat: true
                detail: "Creator profile · github.com/Vysp3r · Opens in your browser"
                onActivated: root.linkRequested("https://github.com/Vysp3r")
            }
        }
    }
    SettingsLinkRow {
        objectName: "aboutDesktopSetup"
        theme: root.theme
        title: "Desktop setup"
        summary: "Review launcher shortcuts, login startup, and desktop integration."
        visible: root.setupAvailable
        onActivated: root.setupRequested()
    }
    SettingsLinkRow {
        objectName: "aboutDiagnosticsDisclosure"
        theme: root.theme; title: "Diagnostics"
        expanded: root.diagnosticsExpanded
        onActivated: root.diagnosticsExpanded = !root.diagnosticsExpanded
    }
    SettingsGroup {
        objectName: "aboutDiagnostics"
        visible: root.diagnosticsExpanded
        width: parent.width; theme: root.theme; title: ""
        SettingsDescription {
            theme: root.theme
            text: Backend.build.version ? "Backend " + Backend.build.version + " · " + (Backend.build.profile || "Unknown profile") : "Build information unavailable"
        }
        SettingsDescription { theme: root.theme; text: Backend.build.source_sha256 ? "Source " + Backend.build.source_sha256.slice(0, 12) : ""; visible: !!text }
        SettingsDescription { theme: root.theme; text: Backend.ready ? "Backend connected" : "Backend unavailable" }
        StatusButton {
            objectName: "copyDiagnostics"
            theme: root.theme; label: root.copied ? "Copied" : "Copy diagnostics"
            detail: "Copy build and connection status. No device names, paths, app titles or settings."
            onActivated: { Quickshell.clipboardText = Backend.diagnosticSummary(); root.copied = true; copiedTimer.restart(); }
        }
    }
    Timer { id: copiedTimer; interval: 2000; onTriggered: root.copied = false }
}
