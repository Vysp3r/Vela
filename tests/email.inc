    NotificationHistory { id: journal; preferences: prefs }
    QtObject {
        id: center
        property var history: journal
        property bool dnd: false
        property double dndUntil: 0
        function setDnd(minutes) { dnd = minutes !== 0; }
        function clearHistory() { journal.clear(); }
        function dismissEntry(entry) { journal.remove(entry); }
        function liveNotice(id) { return null; }
        property string title: ""
        property string body: ""
        function clearEmail() { title = ""; body = ""; }
        function showEmail(summary,subject,actions) { title = summary; body = subject; }
    }
    EmailService { id: mail; preferences:prefs; notifications:center; network:testNetwork }
    Timer {
        interval: 800; running:true
        onTriggered: {
            try {
                if (!prefs.ready || !mail.installed) throw Error("Missing preferences or package");
                if (!journal.loaded || !journal.unseen || journal.entries.length !== 1 || journal.entries[0].summary
                    || journal.entries[0].live) throw Error("Restore privacy or retention");
                journal.clear();
                prefs.emailService = mail;
                launcher.notificationCenter = center;
                function account(id,name) {
                    return {id:id,name:name,address:id+"@example.invalid",username:id,host:"imap.example.invalid",
                        port:993,startTls:false,folders:["INBOX"],webmail:"https://example.invalid/",password:"never-save"};
                }
                const personal=account("personal","Personal"), studio=account("studio","Studio");
                prefs.setEmail({enabled:true,accounts:[personal,studio]});
                keys.wait(450);
                function update(id,items,fresh) {
                    mail.receive({generation:mail.generation,id:id,folder:"INBOX",validity:1,count:items.length,
                        fresh:fresh,newest:3,messages:items.map((m,i) => ({id:id,folder:"INBOX",validity:1,uid:3-i,
                            sender:m[0],subject:m[1],time:Date.UTC(2026,11,22,15,42-i*21)}))});
                }
                const items=[["Maya Chen","Saturday at the botanical garden"],["Theo Martin","Your train tickets are ready"]];
                update("personal",items,0);
                update("studio",[["Alex Rivera","Design review moved to Thursday"]],0);
                keys.wait(250);
                if (mail.count !== 3 || center.title || JSON.stringify(prefs.privateSettings()).includes("never-save")) throw Error("Startup or privacy");
                const button=root.findItem(launcher.contentItem,"statusNotificationsButton");
                if (!button || !button.visible || !button.detail.includes("Personal")) throw Error("Missing panel");
                const dot = root.findItem(button,"notificationDot");
                if (!dot || dot.visible) throw Error("Unread mail is independent of history");
                function deliver(id,app,summary,body) {
                    journal.record({id:id,appName:app,summary:summary,body:body},app,app === "Email");
                    journal.close(id,true);
                }
                deliver(1,"Calendar","Design review","Tomorrow at 10:30 AM");
                deliver(-1,"Email","Maya Chen","Saturday at the botanical garden");
                deliver(2,"Calendar","Team lunch","In 15 minutes · Terrace");
                keys.wait(300);
                if (!dot.visible || !journal.loaded || journal.serialize().includes("Maya") || journal.serialize().includes("lunch")) throw Error("Dot or private storage");
                function shot(item,name) {
                    item.grabToImage(result => result.saveToFile(Quickshell.shellPath(name+".png")));
                    keys.wait(280);
                }
                shot(launcher.card,"panel");
                keys.mouseClick(button,10,10,Qt.RightButton); keys.wait(150);
                const menu=keys.findChild(button,"notificationMenu");
                if (!menu?.visible) throw Error("Missing notification menu");
                menu.close(); keys.wait(160);
                button.trigger(); keys.wait(270);
                const popup=keys.findChild(button,"notificationPopup");
                if (!popup || !popup.visible) throw Error("Missing popup");
                const history = root.findItem(popup.contentItem,"notificationHistory");
                if (dot.visible || history.count !== 3 || history.model[1].entry.app !== "Calendar") throw Error("History grouping");
                shot(popup.contentItem.parent,"history");
                root.findItem(history.itemAtIndex(0),"dismissHistoryEntry").trigger(); keys.wait(180);
                if (journal.entries.length !== 2) throw Error("Dismiss");
                prefs.setPrivacy("savePreviews",true); keys.wait(280);
                if (!journal.serialize().includes("Design review") || journal.serialize().includes("Maya")) throw Error("Preview policy");
                prefs.setPrivacy("previews",false); keys.wait(250);
                if (journal.entries.some(e => e.summary || e.body)) throw Error("Hidden previews");
                prefs.setPrivacy("previews",true);
                root.findItem(popup.contentItem,"clearNotifications").trigger(); keys.wait(180);
                if (mail.count !== 3 || journal.entries.length) throw Error("Clear history affected mail");
                root.findItem(popup.contentItem,"emailTab").trigger(); keys.wait(220);
                deliver(3,"Calendar","New event","Team meeting");
                if (!dot.visible) throw Error("New alert while reading email");
                shot(popup.contentItem.parent,"popup");
                const first = mail.accounts[0].messages[0];
                if (!mail.canRead(first) || mail.canRead(Object.assign({},first,{validity:2}))) throw Error("Mailbox validity");
                mail.receive({generation:mail.generation,id:"personal",folder:"INBOX",error:"network"});
                keys.wait(100);
                if (mail.canRead(first) || root.findItem(popup.contentItem,"markEmailRead").enabled || mail.count !== 3)
                    throw Error("Disconnected mail must be read-only");
                update("personal",items,0);
                if (!mail.canRead(first)) throw Error("Read action after reconnect");
                theme.uiScale=1.25; keys.wait(120);
                if (popup.height > launcher.height || popup.width > launcher.width) throw Error("Popup outside screen");
                theme.uiScale=1;
                button.settings(false); keys.wait(440);
                const remember = root.findItem(launcher.contentItem,"rememberNotifications");
                if (!remember?.checked || !root.findItem(launcher.contentItem,"historyRetention").visible) throw Error("Missing retention");
                shot(launcher.card,"notification-settings");
                keys.mouseClick(remember,12,12,Qt.LeftButton); keys.wait(320);
                if (prefs.privacy.rememberNotifications || !journal.entries.length || journal.serialize() !== "[]"
                    || mail.count !== 3 || !mail.monitoring) throw Error("Session-only history affected mail");
                state.openSettings("notifications.email",""); keys.wait(440);
                if (!root.findItem(launcher.contentItem,"emailEnabled")) throw Error("Missing email settings");
                shot(launcher.card,"preferences");
                root.findItem(launcher.contentItem,"addEmailAccount").trigger(); keys.wait(300);
                const preset=root.findItem(launcher.contentItem,"emailProvider");
                preset.currentIndex=1; preset.activated(1); keys.wait(200);
                shot(launcher.card,"editor");
                update("personal",items,1); keys.wait(1050);
                if (center.title !== "Maya Chen" || center.body !== items[0][1]) throw Error("Sender and subject");
                prefs.setEmail({hideSender:true,hideSubject:true});
                update("personal",items,1); keys.wait(1000);
                if (!center.title || center.title.includes("Maya") || center.body) throw Error("Privacy");
                center.dnd=true; update("personal",items,2); keys.wait(1000);
                if (center.title) throw Error("DND");
                center.dnd=false; update("personal",items,1);update("studio",items,1);keys.wait(1000);
                if (!center.title.includes("2")) throw Error("Grouping");
                prefs.setEmail({enabled:false}); keys.wait(300);
                if (mail.monitoring || mail.count || button.hasEmail) throw Error("Disable");
                const third = account("extra","Other");
                mail.submit("save",third,"fixture-only"); keys.wait(500);
                if (mail.busy || prefs.email.accounts.length !== 3) throw Error("Save from disabled state");
                third.name = "Renamed"; mail.submit("save",third,""); keys.wait(450);
                if (prefs.email.accounts[2].name !== "Renamed") throw Error("Edit");
                mail.submit("remove",third,""); keys.wait(450);
                if (mail.busy || prefs.email.accounts.length !== 2 || mail.running) throw Error("Remove or shutdown");
                console.log("MAIL_PASS");
            } catch (e) { console.error("MAIL_FAIL",e,e.stack); }
            Qt.quit();
        }
    }
}
