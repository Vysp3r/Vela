pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick

Column {
    id: root
    required property var theme
    required property var account
    required property var service
    signal cancelled()
    property bool confirming: false
    property string identity: account.id || Date.now().toString(36) + "-" + Math.random().toString(36).slice(2)
    spacing: theme.normal
    Component.onCompleted: { service.error = ""; service.feedback = ""; name.input.forceActiveFocus(); }
    function submit(operation) {
        const email = address.input.text.trim();
        const value = {id:identity, name:name.input.text.trim() || email, address:email,
            username:user.input.text.trim() || email, host:host.input.text.trim(), port:Number(port.input.text),
            startTls:tls.currentIndex === 1, webmail:webmail.input.text.trim(),
            folders:folders.input.text.split(",").map(f => f.trim()).filter(Boolean).map(f => f.toUpperCase() === "INBOX" ? "INBOX" : f)};
        if (!value.folders.length) value.folders = ["INBOX"];
        service.submit(operation, value, password.input.text);
        if (operation === "save" && service.busy) password.input.clear();
    }
    component Field: SettingsRow {
        id: field
        property alias input: editor
        theme: root.theme
        SettingsTextField {
            id: editor
            theme: root.theme
            width: parent.width
            Accessible.name: field.title
            maximumLength: 128
        }
    }
    SettingsGroup {
        theme: root.theme
        title: root.account.id ? Email.tr("Edit account") : Email.tr("Add account")
        enabled: !root.service.busy
        SettingsRow {
            visible: !root.account.id
            theme: root.theme
            title: Email.tr("Provider")
            SettingsComboBox {
                objectName: "emailProvider"
                Accessible.name: Email.tr("Provider")
                width: parent.width
                theme: root.theme
                model: [Email.tr("Custom IMAP"), "Spacemail"]
                onActivated: index => {
                    host.input.text = index ? "mail.spacemail.com" : "";
                    webmail.input.text = index ? "https://www.spacemail.com/login/" : "";
                    tls.currentIndex = 0;
                    port.input.text = "993";
                    user.input.clear();
                    password.input.clear();
                }
            }
        }
        Field { id:name; title:Email.tr("Display name"); input.text:root.account.name || "" }
        Field { id:address; title:Email.tr("Email address"); input.text:root.account.address || "" }
        Field { id:user; title:Email.tr("IMAP username"); input.text:root.account.username || ""; input.placeholderText:address.input.text || Email.tr("Email address") }
        Field { id:host; title:Email.tr("IMAP server"); input.text:root.account.host || "" }
        SettingsRow {
            theme: root.theme
            title: Email.tr("Encryption")
            SettingsComboBox {
                id: tls
                objectName: "emailTls"
                theme: root.theme
                width: parent.width
                Accessible.name: Email.tr("Encryption")
                model: [Email.tr("Implicit TLS"), "STARTTLS"]
                currentIndex: root.account.startTls ? 1 : 0
                onActivated: index => port.input.text = index ? "143" : "993"
            }
        }
        Field { id:port; title:Email.tr("Port"); input.text:String(root.account.port || 993); input.validator:IntValidator { bottom:1; top:65535 } }
        Field {
            id: password
            title: Email.tr("Password or app password")
            subtitle: Email.tr("Stored in your system keyring.")
            input.echoMode: TextInput.Password
            input.inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhHiddenText
            input.maximumLength: 1024
            input.placeholderText: root.account.id ? Email.tr("Keep saved password") : ""
        }
        Field {
            id: folders
            title: Email.tr("Folders")
            subtitle: Email.tr("Separate up to eight names with commas.")
            input.text: root.account.folders?.join(", ") || "INBOX"
            input.maximumLength: 1024
        }
        Field { id:webmail; title:Email.tr("Webmail URL"); input.text:root.account.webmail || ""; input.placeholderText:"https://"; input.maximumLength:512 }
    }
    SettingsDescription {
        theme: root.theme
        text: root.service.busy ? Email.tr("Working…") : root.service.error || root.service.feedback
        visible: !!text
    }
    Flow {
        width: parent.width
        spacing: root.theme.normal
        enabled: !root.service.busy
        visible: !root.confirming
        StatusButton { theme:root.theme; label:Email.tr("Cancel"); onActivated:root.cancelled() }
        StatusButton { theme:root.theme; label:Email.tr("Test"); onActivated:root.submit("test") }
        StatusButton { theme:root.theme; label:Email.tr("Save"); suggested:true; onActivated:root.submit("save") }
        StatusButton {
            theme:root.theme; label:Email.tr("Remove account"); destructive:true; quietDestructive:true
            visible:!!root.account.id
            onActivated: { root.confirming = true; cancel.forceActiveFocus(); }
        }
    }
    SettingsDescription { visible:root.confirming; theme:root.theme; text:Email.tr("Remove this account and its saved password?") }
    Flow {
        width: parent.width
        spacing: root.theme.normal
        visible: root.confirming
        enabled: !root.service.busy
        StatusButton { id:cancel; theme:root.theme; label:Email.tr("Cancel"); onActivated:root.confirming = false }
        StatusButton { theme:root.theme; label:Email.tr("Remove"); destructive:true; onActivated:root.service.submit("remove",root.account,"") }
    }
}
