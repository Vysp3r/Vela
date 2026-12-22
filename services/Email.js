.pragma library

function settings(raw) {
    const value = raw || {};
    const result = {enabled:false,
        idle:true, notifications:true, summary:false, hideSender:false, hideSubject:false,
        openAction:true, readAction:true};
    for (const key of Object.keys(result))
        if (typeof value[key] === "boolean") result[key] = value[key];
    result.poll = [30,60,120,300,600,900,1800,3600].includes(value.poll) ? value.poll : 300;
    result.limit = [3,5,10,15,20].includes(value.limit) ? value.limit : 5;
    result.reminder = [0,15,30,60,120,240].includes(value.reminder) ? value.reminder : 0;
    result.accounts = [];
    for (const item of Array.isArray(value.accounts) ? value.accounts : []) {
        const clean = account(item);
        if (clean && result.accounts.length < 12 && !result.accounts.some(a => a.id === clean.id))
            result.accounts.push(clean);
    }
    return result;
}

// Closed list for both directions. Password inputs never enter the account model.
function account(a) {
    if (!a || !Array.isArray(a.folders) || !Number.isInteger(a.port) || a.port < 1 || a.port > 65535
        || ![a.id,a.name,a.address,a.username,a.host,...a.folders].every(v =>
            typeof v === "string" && v.trim().length && v.length <= 128 && !/[\x00-\x1f\x7f]/.test(v))
        || !/^[a-zA-Z0-9-]+$/.test(a.id) || !/^[a-zA-Z0-9.:-]+$/.test(a.host)
        || typeof a.webmail !== "string" || a.webmail.length > 512 || (a.webmail && !/^https:\/\/[^\s/@?#]+(?:[/?#][^\s]*)?$/.test(a.webmail))
        || !a.folders.length || a.folders.length > 8) return null;
    return {id:a.id, name:a.name, username:a.username, address:a.address, host:a.host, port:a.port,
        startTls:a.startTls === true, webmail:a.webmail, folders:[...new Set(a.folders)]};
}
function summarize(account, snapshots, limit) {
    const rows = account.folders.map(f => snapshots[JSON.stringify([account.id,f])]);
    const error = rows.find(r => r && r.error);
    return {account:account, error:error ? error.error : "", ready:rows.every(r => r && Number.isInteger(r.count)),
        count:rows.reduce((n,r) => n + (r?.count || 0),0),
        messages:rows.reduce((items,r) => items.concat(r?.messages || []),[])
            .sort((a,b) => b.time-a.time || b.uid-a.uid).slice(0,limit)};
}

// Vela has no shell-wide translation loader. Keep the notifier strings local.
function tr(source) {
    return Qt.locale().name.split("_")[0] === "fr" ? french[source] || source : source;
}
var french = {
    "General":"Général",
    "Notification":"Notification",
    "New notifications":"Nouvelles notifications",
    "Notification settings":"Paramètres de notification",
    "Do Not Disturb":"Ne pas déranger",
    "Turn off Do Not Disturb":"Désactiver Ne pas déranger",
    "Clear history":"Effacer l’historique",
    "No notifications":"Aucune notification",
    "Dismiss notification":"Fermer la notification",
    "Preview hidden":"Aperçu masqué",
    "Notification history":"Historique des notifications",
    "Keep notifications":"Conserver les notifications",
    "Remember notifications across sessions":"Conserver les notifications entre les sessions",
    "Unread email always loads when monitoring is enabled.":"Les courriels non lus se chargent toujours lorsque la surveillance est activée.",
    "1 day":"1 jour",
    "7 days":"7 jours",
    "30 days":"30 jours",
    "Save previews between sessions":"Conserver les aperçus entre les sessions",
    "Email previews are never saved.":"Les aperçus des courriels ne sont jamais enregistrés.",
    "%1 min":"%1 min",
    "%1 new messages":"%1 nouveaux messages",
    "%1 unread messages":"%1 messages non lus",
    "1 unread message":"1 message non lu",
    "%1 unread":"%1 non lus",
    "30 seconds":"30 secondes",
    "Accounts":"Comptes",
    "Add account":"Ajouter un compte",
    "Cancel":"Annuler",
    "Check the folder names and access permissions.":"Vérifiez les noms des dossiers et leurs droits d’accès.",
    "Check your account details and try again.":"Vérifiez les informations du compte et réessayez.",
    "Connected. All folders are accessible.":"Connexion réussie. Tous les dossiers sont accessibles.",
    "Connecting…":"Connexion…",
    "Connection lost. Retrying…":"Connexion perdue. Nouvelle tentative…",
    "Connection timed out.":"Délai de connexion dépassé.",
    "Could not mark the message as read.":"Impossible de marquer le message comme lu.",
    "Custom IMAP":"IMAP personnalisé",
    "Desktop notifications":"Notifications du bureau",
    "Display name":"Nom affiché",
    "Edit account":"Modifier le compte",
    "Edit":"Modifier",
    "Email address":"Adresse courriel",
    "Email service unavailable. Check the notifier package.":"Service indisponible. Vérifiez le paquet de notification.",
    "Email settings":"Paramètres de messagerie",
    "Email":"Messagerie",
    "Enable notifications":"Activer les notifications",
    "Encryption":"Chiffrement",
    "Enter the password for this account.":"Saisissez le mot de passe du compte.",
    "Folders":"Dossiers",
    "Hide sender":"Masquer l’expéditeur",
    "Hide subject":"Masquer l’objet",
    "IMAP server":"Serveur IMAP",
    "IMAP username":"Identifiant IMAP",
    "Implicit TLS":"TLS implicite",
    "Install vela-email-notifier and restart Vela to monitor IMAP accounts.":"Installez vela-email-notifier et redémarrez Vela pour surveiller les comptes IMAP.",
    "Keep saved password":"Conserver le mot de passe",
    "Mailbox changed. Refresh and try again.":"La boîte a changé. Actualisez et réessayez.",
    "Mark as read":"Marquer comme lu",
    "Monitor email":"Surveiller les courriels",
    "Mute notifications":"Désactiver les notifications",
    "New email":"Nouveau courriel",
    "No subject":"Sans objet",
    "No unread email":"Aucun message non lu",
    "Notifications":"Notifications",
    "Off":"Désactivés",
    "Offer to mark as read":"Proposer de marquer comme lu",
    "Offer to open webmail":"Proposer d’ouvrir la messagerie web",
    "Open webmail":"Messagerie web",
    "Password or app password":"Mot de passe ou mot de passe d’application",
    "Polling interval":"Intervalle de vérification",
    "Port":"Port",
    "Provider":"Fournisseur",
    "Recent messages per account":"Messages récents par compte",
    "Refresh":"Actualiser",
    "Remove account":"Retirer le compte",
    "Remove this account and its saved password?":"Retirer le compte et son mot de passe enregistré ?",
    "Remove":"Retirer",
    "Save":"Enregistrer",
    "Secure connection failed. Check the host, certificate and TLS mode.":"Échec de la connexion sécurisée. Vérifiez le serveur, le certificat et le mode TLS.",
    "Separate up to eight names with commas.":"Séparez les noms par des virgules (huit maximum).",
    "Sign-in failed. Check your credentials, then refresh.":"Échec de connexion. Vérifiez vos identifiants puis actualisez.",
    "Stored in your system keyring.":"Enregistré dans le trousseau du système.",
    "Summarize unread mail at startup":"Résumer les messages non lus au démarrage",
    "Synchronization":"Synchronisation",
    "Test":"Tester",
    "Unknown sender":"Expéditeur inconnu",
    "Unlock your keyring or start Secret Service, then retry.":"Déverrouillez le trousseau ou lancez Secret Service, puis réessayez.",
    "Unread reminders":"Rappels de messages non lus",
    "Use IMAP IDLE when available":"Utiliser IMAP IDLE si disponible",
    "Webmail URL":"Adresse de la messagerie web",
    "Working…":"En cours…"
};
