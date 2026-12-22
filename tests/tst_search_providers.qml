import QtQuick
import QtTest
import "../services/AppSearch.js" as Search
import "../services/LauncherCatalog.js" as Catalog
import "../services/SearchProviders.js" as Providers
import "../services/SettingsDestinations.js" as Destinations

TestCase {
    name: "SearchProviders"
    function test_settings() {
        var cases = [["settings oled","appearance"], ["shell information","system.about"], ["night light","displays.night-light"], ["screen lock","privacy.lock"], ["bluetooth","bluetooth"]];
        cases.forEach(function(pair) {
            var results = Providers.search(pair[0]);
            verify(results.length > 0, pair[0]);
            compare(results[0].destination, pair[1], pair[0]);
            compare(results[0].kind, "action");
        });
        verify(Providers.search("settings").length <= 12);
        compare(Providers.search("unrelated missing thing").length, 0);
    }
    function test_sharedRecords() {
        verify(Object.isFrozen(Catalog.actions()));
        for (const entry of Catalog.actions()) {
            verify(Object.isFrozen(entry));
            verify(Object.isFrozen(entry.fields.nameWords));
        }
        const result = Destinations.search("monitors")[0];
        result.anchor = "changed";
        compare(Destinations.search("monitors")[0].anchor,"displayOverview");
        const entry = {name:"Éditeur",id:"éditeur",keywords:["RÉDIGER"],categories:["Création"]};
        const fields = Search.normalize(entry,"Writer");
        for (const query of ["éditeur","writer","rédiger","création","wri édi"])
            compare(Search.search([fields],query)[0],entry);
        compare(Search.search([fields],"x".repeat(201)).length,0);
    }
    function test_applicationCategories() {
        const apps = [
            {id:"chess", name:"Chess", categories:["BoardGame", "Game"]},
            {id:"cards", name:"Cards", categories:["Game"]},
            {id:"guide", name:"Games Guide", keywords:["games"]},
            {id:"editor", name:"Editor", categories:["Utility", "Development"]},
            {id:"browser", name:"Navigator", categories:["Network", "WebBrowser"]},
            {id:"player", name:"Player", categories:["AudioVideo"]}
        ];
        const index = apps.map(app => Search.normalize(app, app.name));
        function ids(query) { return Search.search(index, query).map(app => app.id).join(); }
        compare(ids("games"), "guide,cards,chess");
        compare(ids("utilities editor"), "editor");
        compare(ids("programming"), "editor");
        compare(ids("internet"), "browser");
        compare(ids("browsers"), "browser");
        compare(ids("multimedia"), "player");
        function selected(id, text) {
            return Search.search(index, text, [{id}]).map(app => app.id).join();
        }
        compare(ids("CATEGORY: Games "), "game");
        compare(ids("category:game"), "game,boardgame");
        compare(ids("category:boardgame"), "boardgame");
        compare(ids("category:games chess"), "");
        compare(selected("game", ""), "cards,chess");
        compare(selected("boardgame", ""), "chess");
        compare(selected("game", "che"), "chess");
        compare(selected("game", "chses"), "chess");
        compare(selected("game", "guide"), "");
        compare(selected("utility", "chess"), "");
        compare(selected("utility", "chses"), "");
        compare(ids("category:unknown"), "");
        compare(selected("game", "x".repeat(201)), "");
    }
    function test_categoryPicker() {
        const entries = [
            {id:"chess", name:"Chess", categories:["Game", "BoardGame", "game", ""]},
            {id:"cards", name:"Cards", categories:["Game"]},
            {id:"editor", name:"Editor", categories:["Utility"]},
            {id:"guide", name:"Games Guide"}
        ];
        const index = entries.map(app => Search.normalize(app, app.name));
        const rows = Search.search(index, " CATEGORY:  ");
        compare(rows.map(row => row.name).join(), "Games,Utilities,Board Game");
        compare(rows.map(row => row.id).join(), "game,utility,boardgame");
        verify(rows.every(row => row.kind === "category"));
        compare(rows[0].genericName, "Category · 2 apps");
        compare(rows[1].genericName, "Category · 1 app");
        compare(Search.search(index, "", [rows[0]]).map(app => app.id).join(), "cards,chess");
        compare(Search.search(index, "#", [rows[0]]).map(row => row.id).join(), "boardgame");
        compare(Search.search(index, "", [rows[0], rows[2]]).map(app => app.id).join(), "chess");
        compare(Search.search(index, "crads", [rows[0], rows[2]]).length, 0);
        compare(Search.search(index, "", [rows[0], rows[1]]).length, 0);
        compare(Search.search(index.slice(-1), "category:").length, 0);
        const many = Array.from({length:50}, (_,i) => "Fixture-" + i);
        const large = [Search.normalize({id:"many", categories:many}, "Many")];
        compare(Search.merge(Search.ranked(large, "category:"), [], "category:").length, 50);
    }
    function test_boundedCategory() {
        const apps = Array.from({length:65}, (_,i) => ({
            id:"item-" + i, name:"Player", categories:["AudioVideo"]
        }));
        const index = apps.map(app => Search.normalize(app, app.name));
        compare(Search.search(index, "", [{id:"audiovideo"}]).map(app => app.id).join(),
            apps.slice(0, 40).map(app => app.id).join());
        const suggestions = Search.search(index, "category:audio");
        compare(suggestions.length, 1);
        compare(suggestions[0].kind, "category");
        compare(suggestions[0].id, "audiovideo");
    }
    function test_filterCategoriesWhileTyping() {
        const apps = [
            {id:"chess", name:"Chess", categories:["BoardGame", "Game"]},
            {id:"paint", name:"Paint", categories:["Graphics"]},
            {id:"browser", name:"Navigator", categories:["Network", "WebBrowser"]}
        ];
        const index = apps.map(app => Search.normalize(app, app.name));
        function choices(text) {
            const rows = Search.search(index, "category:" + text);
            verify(rows.every(row => row.kind === "category"));
            return rows.map(row => row.id).join();
        }
        compare(choices("g"), "game,graphics,boardgame");
        compare(choices(" Ga"), "game,boardgame");
        compare(choices("gr"), "graphics");
        compare(choices("web br"), "webbrowser");
        compare(choices("net"), "network");
        compare(choices("inter"), "network");
        compare(choices("xyz"), "");
        compare(choices(""), "game,graphics,network,webbrowser,boardgame");
        compare(choices("game"), "game,boardgame");
        compare(choices("games"), "game");
        compare(choices("internet"), "network");
        compare(choices("web browser"), "webbrowser");
        compare(Search.search(index, "category:games paint").length, 0);
        compare(Search.search(index.slice(1), "category:ga").length, 0);
    }
    function test_categoryGroupsAndShorthand() {
        const tags = ["Game", "Development", "Office", "Graphics", "GTK", "Qt", "X-Fixture"];
        const index = [Search.normalize({id:"a", categories:tags}, "A")];
        const rows = Search.search(index, "#");
        compare(rows.length, 5);
        compare(rows[4].kind, "categoryGroup");
        verify(!rows[4].expanded);
        compare(new Set(rows.slice(0,4).map(row => row.iconSource)).size, 4);
        const expanded = Search.search(index, "category:", [], true);
        verify(expanded[4].expanded);
        compare(expanded.slice(5).map(row => row.id).join(), "gtk,qt,x-fixture");
        for (const text of ["games", "gam", "GTK", "x-fi", "programming"]) {
            const match = Search.search(index, "#" + text);
            compare(match.length, 1);
            compare(match[0].kind, "category");
            compare(match[0].id, Search.search(index, "category:" + text)[0].id);
        }
    }
    function test_removedProviders() {
        for (const query of ["2+3*4", "10 km to mi", "emoji heart", "symbol degree", ":smile:"])
            compare(Providers.search(query).length, 0, query);
    }
    function test_rankingAndDeduplication() {
        const app = {id:"paint", name:"Paint", keywords:["monitors"]};
        const exactApp = {id:"monitors", name:"Monitors"};
        const actions = Providers.search("monitors").concat(Catalog.actions());
        let result = Search.merge(Search.ranked([Search.normalize(app, app.name)], "monitors"), actions, "monitors");
        verify(result[0].kind === "action");
        compare(result.filter(e => e.destination === "displays").length, 1);
        result = Search.merge(Search.ranked([Search.normalize(exactApp, exactApp.name)], "monitors"), actions, "monitors");
        compare(result[0].id, "monitors");
    }
    function test_stableMerge() {
        const apps = Array.from({length:65}, (_,i) => ({name:"Power",id:"item-"+i}));
        for (const input of [apps, apps.slice().reverse()]) {
            const index = input.map(e => Search.normalize(e,e.name));
            const entries = Providers.search("power").concat(Catalog.actions());
            const matches = Search.ranked(index,"power");
            for (const actions of [entries, entries.slice().reverse()]) {
                const result = Search.merge(matches,actions,"power");
                compare(result.slice(0,40).map(e=>e.id).join(), input.slice(0,40).map(e=>e.id).join());
                compare(result[40].anchor,"powerProfiles");
                compare(result.filter(e=>e.destination === "power").length,1);
            }
        }
        for (const [query,anchor] of [["night light","nightLightEnabled"],["monitors","displayOverview"],
                ["resolution","displayResolution"],["icon theme","iconThemeCombo"],["battery charge limits","batteryChargeLimits"]]) {
            const entries = Providers.search(query).concat(Catalog.actions());
            compare(Search.merge([],entries,query)[0].anchor,anchor,query);
            compare(Search.merge([],entries.reverse(),query)[0].anchor,anchor,query);
        }
    }
    function test_mergeOracle() {
        // Full sort with explicit offsets, followed by canonical deduplication.
        const entries = [
            {kind:"action",name:"Power",destination:"power",searchRank:80},
            {kind:"action",name:"Power profile",destination:"power",provider:"settings",anchor:"powerProfiles",searchRank:80},
            {kind:"action",name:"Sound",destination:"sound",searchRank:100},
            {kind:"action",name:"Input",destination:"sound",provider:"settings",anchor:"audioViewHint",searchRank:30},
            {kind:"action",name:"Lock session",action:"lock",searchRank:60}
        ];
        const apps = Array.from({length:40}, (_,i) => ({entry:{id:String(i),name:"App"},rank:100-20*Math.floor(i/10)}));
        const all = apps.concat(entries.map(entry=>({entry,rank:entry.searchRank})));
        const ordered = all.map((m,i)=>({entry:m.entry,rank:m.rank,i:i})).sort((a,b)=> b.rank-a.rank
            || Number(!!a.entry.kind)-Number(!!b.entry.kind)
            || Number(!!b.entry.anchor)-Number(!!a.entry.anchor)
            || a.entry.name.localeCompare(b.entry.name) || a.i-b.i);
        const key = e => e.id || e.destination || e.action;
        const expected = ordered.map(m=>m.entry).filter((e,i,list)=>list.findIndex(x=>key(x)===key(e))===i);
        compare(Search.merge(apps,entries,"power").map(e=>e.name+key(e)).join(),expected.map(e=>e.name+key(e)).join());
    }
    function test_wordAndTypoMatching() {
        const app = {id:"org.example.editor", name:"Visual.Studio-Code"};
        const firefox = {id:"firefox", name:"Firefox"};
        const index = [app, firefox].map(a => Search.normalize(a, a.name));
        compare(Search.search(index, "code visual")[0].id, app.id);
        compare(Search.ranked(index, "studio")[0].rank, 60);
        compare(Search.search(index, "fireofx")[0].id, firefox.id);
        compare(Search.search(index, "firefx")[0].id, firefox.id);
        compare(Search.search(index, "firefoxx")[0].id, firefox.id);
        compare(Search.search(index, "firefpx")[0].id, firefox.id);
        compare(Search.search(index, "firefpa").length, 0);
        compare(Search.search(index, "fix").length, 0);
        compare(Search.search(index, "something unrelated").length, 0);
        compare(Search.search(index, "").length, 0);
        const aliased = [Search.normalize(app, "Studio Editor")];
        compare(Search.ranked(aliased, "studio editor")[0].rank, 100);
        compare(Search.ranked(aliased, "visual.studio-code")[0].rank, 100);
        compare(Search.ranked(aliased, "editor visual")[0].rank, 55);
    }
    function test_editDistanceReference() {
        // Construct the one-edit neighbourhood independently of the hot loop.
        function deletesTo(longer, shorter) {
            for (let i=0; i<longer.length; ++i)
                if (longer.slice(0,i) + longer.slice(i+1) === shorter) return true;
            return false;
        }
        function reference(a,b) {
            if (a.length < 4 || a === b) return false;
            if (a.length !== b.length) return deletesTo(a,b) || deletesTo(b,a);
            for (let i=0;i<a.length;i++) {
                if (a.slice(0,i)+b[i]+a.slice(i+1) === b) return true;
                if (i+1 < a.length && a.slice(0,i)+a[i+1]+a[i]+a.slice(i+2) === b) return true;
            }
            return false;
        }
        for (const a of ["app","test","abca","éditeur","💡light","書き込み"]) {
            for (let i=0;i<=a.length;i++) {
                const prefix = a.slice(0,i), rest = a.slice(i);
                for (const b of [a, prefix+"x"+rest, prefix+rest.slice(1), prefix+"x"+rest.slice(1),
                        prefix+rest.slice(0,2).split("").reverse().join("")+rest.slice(2), prefix+"xx"+rest.slice(2)])
                    compare(Search.near(a,b),reference(a,b));
            }
        }
    }
    // Full-sort oracle checks the bounded path across ranks, ties and fuzzy fallback.
    function test_boundedRanking() {
        const entries = Array.from({length: 2000}, (_, i) => ({
            id: "fixture-" + i,
            name: ["Editor", "Editor " + ((i * 7919) % 2000), "Text Editor", "Other"][i % 4],
            genericName: "Text editor", keywords: ["document"]
        }));
        for (const input of [entries, entries.slice().reverse()]) {
            const index = input.map(e => Search.normalize(e, e.name));
            for (const query of ["editor", "text", "document", "edtiro", "edtor", "fixture-9", "absent"]) {
                let expected = index.map((f, position) => ({entry: f.entry, label: f.displayName, position: position,
                    rank: Search.score(f, query, false)})).filter(m => m.rank > 0);
                if (!expected.length)
                    expected = index.map((f, position) => ({entry: f.entry, label: f.displayName, position: position,
                        rank: Search.score(f, query, true)})).filter(m => m.rank > 0);
                // Qt's JS sort does not preserve equal-key order; make the oracle stable.
                expected.sort((a, b) => Search.order(a, b) || a.position - b.position);
                compare(Search.ranked(index, query).map(m => m.entry.id).join(),
                    expected.slice(0, 40).map(m => m.entry.id).join(), query);
            }
        }
    }
    function test_currentSearchNamesAndLegacyIpc() {
        const actions = Catalog.actions();
        for (const query of ["arrangement", "keyboard help"]) {
            compare(Providers.search(query).length, 0, query);
            verify(!Search.merge([], Providers.search(query).concat(actions), query).some(row => row.destination), query);
        }
        for (const legacy of ["Audio", "Display comfort", "Default apps", "Setup"])
            verify(!actions.some(row => row.name === legacy), legacy);
        compare(Search.merge([], actions, "open audio")[0].name, "Sound");
        const app = {id:"some-audio", name:"Some audio"};
        const matches = Search.merge(Search.ranked([Search.normalize(app, app.name)], "audio"), actions, "audio");
        compare(matches[0].id, app.id);
        verify(matches.some(row => row.destination === "sound"));
        compare(Providers.search("audio")[0].destination, "sound");
        compare(Search.merge([], Providers.search("settings").concat(actions), "settings")[0].page, "Settings");
        verify(!actions.some(row => row.page === "Tools"));
        compare(Catalog.ipcRoute("Audio").destination, "sound");
        compare(Catalog.ipcRoute("Battery").destination, "power");
        compare(Catalog.ipcRoute("Battery").anchor, "batteryReadings");
        compare(Catalog.ipcRoute("Power settings").destination, "power");
        compare(Catalog.ipcRoute("Power").page, "Power");
        compare(Catalog.ipcRoute("Power").destination, undefined);
        compare(Catalog.ipcRoute("Desktop tools"), null);
        compare(Catalog.ipcRoute("Capture").page, "Capture");
        compare(Catalog.ipcRoute("Edit app"), null);
        compare(Catalog.ipcRoute("unknown"), null);
    }
    function test_catalogue() {
        verify(!Catalog.tools.some(t => t.page === "Keyboard help"));
        for (const tool of Catalog.tools) verify(Catalog.detailPages.includes(tool.page));
        const result = Search.merge([], Catalog.actions(), "screenshot");
        compare(result[0].page, "Capture");
        compare(Search.merge([], Catalog.actions(), "open audio")[0].destination, "sound");
    }
    function test_removedShellActions() {
        const actions = Catalog.actions();
        // Test the complete catalogue consumed by the launcher, including actions
        // that used to be appended outside the catalogue when a service existed.
        for (const query of ["presentation", "keep awake", "clipboard", "calendar", "setup", "default apps", "autostart", "display setups"])
            compare(Search.merge([], Providers.search(query).concat(actions), query).length, 0, query);
        compare(actions.filter(e => e.action).map(e => e.action).join(), "lock");
        compare(Search.merge([], actions, "lock session")[0].action, "lock");
    }
    function test_canonicalSettingsActions() {
        const actions = Catalog.actions();
        for (const destination of Destinations.destinations) {
            const query = destination.title.toLowerCase();
            const results = Search.merge([], Providers.search(query).concat(actions), query);
            compare(results.filter(e => e.destination === destination.id).length, 1, query);
            verify(!results.some(e => e.page && Catalog.settingsDestination(e.page) === destination.id), query);
        }
        compare(Catalog.ipcRoute("Notifications").destination, "notifications");
    }
}
