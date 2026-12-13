pragma ComponentBehavior: Bound
import QtQuick

SettingsGroup {
    id: root
    required property var service
    title: "Fonts and icons"
    description: "Applies to Vela and desktop applications. Applications with their own appearance settings may use different choices."
    readonly property bool available: !!service && service.loaded
    readonly property var fontOptions: !available ? []
        : !service.family || service.fonts.includes(service.family) ? service.fonts : [service.family, ...service.fonts]
    readonly property var sizes: [...new Set([8, 9, 10, 10.5, 11, 12, 13, 14, 16, 18, 20, service?.pointSize ?? 11])].sort((a, b) => a - b)

    SettingsRow {
        theme: root.theme
        title: "Interface font"
        StyleComboBox {
            objectName: "interfaceFontCombo"
            model: root.fontOptions
            appliedValue: root.service?.family
            Accessible.name: "Interface font"
            onSelectionRequested: index => root.service.apply(root.fontOptions[index], root.service.pointSize, root.service.iconTheme)
        }
    }
    SettingsRow {
        theme: root.theme
        title: "Font size"
        StyleComboBox {
            objectName: "interfaceFontSizeCombo"
            model: root.sizes.map(size => size + " pt")
            appliedValue: root.available ? root.service.pointSize + " pt" : undefined
            Accessible.name: "Font size"
            onSelectionRequested: index => root.service.apply(root.service.family, root.sizes[index], root.service.iconTheme)
        }
    }
    SettingsRow {
        theme: root.theme
        title: "Icon theme"
        StyleComboBox {
            objectName: "iconThemeCombo"
            model: root.available ? root.service.iconThemes : []
            textRole: "name"
            valueRole: "id"
            appliedValue: root.service?.iconTheme
            Accessible.name: "Icon theme"
            onSelectionRequested: index => root.service.apply(root.service.family, root.service.pointSize, root.service.iconThemes[index].id)
        }
    }
    Text {
        objectName: "interfaceFontPreview"
        width: parent.width
        text: "The quick brown fox jumps over the lazy dog. 0123456789"
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: root.theme.text
        font.family: root.service?.family || root.theme.fontFamily
        font.pointSize: (root.service?.pointSize ?? 11) * root.theme.textScale
    }
    Text {
        objectName: "desktopStyleStatus"
        width: parent.width
        text: !root.service ? "Appearance service unavailable."
            : root.service.error || (root.service.busy
                ? (root.service.applying ? "Applying fonts and icons…" : "Loading fonts and icon themes…")
                : root.service.notice || (!root.available ? "Loading fonts and icon themes…" : "Vela keeps its symbolic control icons for clear, consistent controls."))
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: root.service && root.service.error ? root.theme.error : root.theme.secondaryText
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.smallText
        Accessible.role: Accessible.StaticText
    }

    component StyleComboBox: SettingsComboBox {
        id: combo
        required property var appliedValue
        signal selectionRequested(int index)
        width: parent.width
        theme: root.theme
        enabled: root.available && !root.service.busy
        currentValue: appliedValue
        onActivated: index => {
            if (enabled && index >= 0 && index < count && valueAt(index) !== appliedValue)
                selectionRequested(index);
            // Keep the selection tied to confirmed values across model refreshes.
            currentValue = Qt.binding(() => combo.appliedValue);
        }
    }
}
