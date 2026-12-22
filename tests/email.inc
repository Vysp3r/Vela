    QtObject {
        id: center
        property bool dnd: false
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
                prefs.emailService = mail;
                function account(id,name) {
                    return {id:id,name:name,address:id+"@example.invalid",username:id,host:"imap.example.invalid",
                        port:993,startTls:false,folders:["INBOX"],webmail:"https://example.invalid/",password:"never-save"};
                }
                const personal=account("personal","Personal"), studio=account("studio","Studio");
                prefs.setEmail({enabled:true,accounts:[personal,studio]});
                keys.wait(450);
                function update(id,items,fresh) {
                    mail.receive({generation:mail.generation,id:id,folder:"INBOX",count:items.length,
                        fresh:fresh,newest:3,messages:items.map((m,i) => ({id:id,folder:"INBOX",validity:1,uid:3-i,
                            sender:m[0],subject:m[1],time:Date.UTC(2026,11,22,15,42-i*21)}))});
                }
                const items=[["Maya Chen","Saturday at the botanical garden"],["Theo Martin","Your train tickets are ready"]];
                update("personal",items,0);
                update("studio",[["Alex Rivera","Design review moved to Thursday"]],0);
                keys.wait(250);
                if (mail.count !== 3 || center.title || JSON.stringify(prefs.privateSettings()).includes("never-save")) throw Error("Startup or privacy");
                const button=root.findItem(launcher.contentItem,"statusEmailButton");
                if (!button || !button.visible || !button.detail.includes("Personal")) throw Error("Missing panel");
                const dot = root.findItem(button,"emailUnreadDot");
                const label = root.findItem(button,"statusButtonLabel");
                if (!dot?.visible || label.visible) throw Error("Expected one dot for multiple unread messages");
                update("personal",[],0);
                if (!dot.visible || mail.count !== 1) throw Error("Missing single unread dot");
                update("studio",[],0);
                if (dot.visible || !button.visible) throw Error("Expected plain envelope");
                update("personal",items,0);
                update("studio",[["Alex Rivera","Design review moved to Thursday"]],0);
                prefs.setEmail({count:true});
                if (dot.visible || !label.visible || label.text !== "3") throw Error("Numeric badge preference");
                prefs.setEmail({count:false});
                keys.wait(120);
                function shot(item,name) {
                    item.grabToImage(result => result.saveToFile(Quickshell.shellPath(name+".png")));
                    keys.wait(280);
                }
                shot(launcher.card,"panel");
                keys.mouseClick(button,10,10,Qt.RightButton); keys.wait(150);
                const menu=keys.findChild(button,"emailMenu");
                if (!menu?.visible) throw Error("Missing email menu");
                menu.close(); keys.wait(160);
                button.trigger(); keys.wait(270);
                const popup=keys.findChild(button,"emailPopup");
                if (!popup || !popup.visible) throw Error("Missing popup");
                shot(popup.contentItem,"popup");
                theme.uiScale=1.25; keys.wait(120);
                if (popup.height > launcher.height || popup.width > launcher.width) throw Error("Popup outside screen");
                theme.uiScale=1;
                button.settings(); keys.wait(440);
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
                if (mail.monitoring || mail.count || mail.panelVisible) throw Error("Disable");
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
