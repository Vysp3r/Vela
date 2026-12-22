pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    required property var theme
    spacing: theme.normal
    Repeater {
        model: [
            {title: "Launcher", rows: [
                "Type — Search apps, settings and actions",
                "Type # or category: to browse categories. Keep typing to filter them.",
                "↑ / ↓ then Tab or Enter — Choose a category. You can also click it.",
                "Type an app name or add another # filter. Apps must match every category.",
                "Escape — Return to the category picker. Backspace in an empty field removes the last filter.",
                "Arrow keys — Move between pinned apps. Use ↑ / ↓ for search results.",
                "Enter — Open the selected result or pinned app",
                "Space — Open a focused pinned app",
                "Ctrl+P — Pin or unpin the selected app",
                "Ctrl+← / Ctrl+→ — Reorder a pin from the grid or empty search field",
                "Menu — Open actions for a focused pin or selected app result"
            ]},
            {title: "Navigation in Vela", rows: [
                "Tab / Shift+Tab — Move between controls",
                "Enter / Space — Activate a button",
                "Escape — Cancel, go back, then close",
                "F1 — Open Settings → Shortcuts from the launcher",
                "Ctrl+F — Focus Settings search",
                "↓ from Settings search — Enter results. ↑ from the first result returns to search.",
                "↑ / ↓ — Move between Settings sections or results",
                "Home / End — Focus the first or last Settings section or result"
            ]},
            {title: "Workspace switcher", description: "When the popup has keyboard focus.", rows: [
                "← / → — Cycle workspaces on this monitor",
                "Escape — Dismiss the popup"
            ]},
            {title: "Vela desktop defaults", description: "These bindings apply with Vela’s shared Hyprland desktop configuration. Your overrides can change them. Super is usually the Windows key.", rows: [
                "Super+Space — Toggle the launcher",
                "Super+Enter — Open the terminal",
                "Super+L — Lock the session",
                "Super+Alt+C — Open power options",
                "Super+1–3 — Select a workspace on the focused monitor",
                "Super + mouse wheel — Cycle workspaces on the monitor under the pointer",
                "Super+Ctrl+← / → — Switch to the previous or next workspace on the focused monitor",
                "Super+Ctrl+↓ — Switch to an empty workspace on the focused monitor",
                "Super+S — Toggle the special workspace",
                "Print Screen — Open screenshot controls or cancel a delayed capture",
                "Super+Print Screen — Capture the full desktop",
                "Super+Shift+Print Screen — Capture the active window",
                "Play/Pause — Play or pause media",
                "Previous / Next Track — Skip tracks",
                "Volume Up / Down — Adjust output volume",
                "Mute / Mic Mute — Toggle output or microphone mute"
            ]}
        ]
        SettingsGroup {
            id: group
            required property var modelData
            width: root.width; theme: root.theme; title: modelData.title
            description: modelData.description || ""
            Repeater {
                model: group.modelData.rows
                SettingsDescription { required property string modelData; theme: root.theme; text: modelData }
            }
        }
    }
}
