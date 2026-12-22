import QtQuick
import QtTest
import "../services/SettingsDestinations.js" as Destinations

TestCase {
    name: "SettingsDestinations"
    function test_sections() {
        compare(Destinations.categories.map(c=>c.title).join("|"),"Connectivity|Sound|Displays|Power & Lock|Appearance|Notifications|Shortcuts|About");
        compare(new Set(Destinations.destinations.map(d=>d.id)).size, Destinations.destinations.length);
        for(const route of Destinations.destinations) {
            compare(Destinations.resolve(route.id).id,route.id);
            const result=Destinations.search(route.title).find(d=>d.destination===route.id);
            verify(result,route.title);
            const category = Destinations.categoryFor(route.id);
            compare(result.genericName, "Settings → " + category.title + (route.category ? " → " + route.title : ""));
        }
        verify(!Destinations.destinations.some(d=>d.id==="vela"));
        compare(Destinations.search("vela").length,0);
    }
    function test_legacyNumericSections() {
        const expected=["appearance","notifications","appearance","keyboard.help","system.about","privacy.lock","system.about","displays","notifications","displays","network","privacy.lock","system.about"];
        expected.forEach((id,index)=>compare(Destinations.resolve(index).id,id));
        for(const value of [-1,999,"unknown",null]) compare(Destinations.resolve(value).id,"network");
    }
    function test_submenus() {
        const grouped = Destinations.categories.filter(category => category.children.length);
        compare(grouped.map(category => category.title).join("|"), "Connectivity|Sound|Displays|Appearance|Notifications");
        compare(grouped.map(category => category.children.map(child => child.title).join("|")).join(";"),
            "Network|Bluetooth;Output|Input|Applications;Monitors|Brightness|Night Light;Style|Wallpaper;General|Email");
        for (const category of grouped) {
            compare(Destinations.pageFor(category.id), category.children[0].id);
            for (const child of category.children) {
                compare(Destinations.categoryFor(child.id).id, category.id);
                compare(Destinations.pageFor(child.id), child.id);
            }
        }
        compare(Destinations.pageFor("privacy.lock"), "power");
        verify(!Destinations.pages.some(page => page.id === "connectivity"));
    }
    function test_removedPagesAndSearch() {
        for(const id of ["appearance.fonts","applications.entries","applications.add","applications.hidden","notifications.history","connections","displays.profiles","desktop","desktop.gaming","accessibility","system.info","system.storage","system.backup","system.setup","privacy","privacy.permissions","privacy.clipboard","mouse","keyboard","keyboard.shortcuts","applications.startup","applications.defaults"])
            verify(!Destinations.destinations.some(d=>d.id===id),id);
        for(const query of ["arrangement","keyboard help","settings arrangement","settings keyboard help","monospace","font rendering","hidden apps","add app","desktop entry","display setups","saved profiles","workspace feedback","reduce motion","app permissions","settings backup","system information","autostart"])
            compare(Destinations.search(query).length,0,query);
    }
    function test_search_data() {
        return [
            {tag:"connectivity",query:"connectivity",destination:"connectivity"},
            {tag:"displays",query:"displays",destination:"displays",title:"Displays"},
            {tag:"power-and-lock",query:"power & lock",destination:"power",title:"Power & Lock"},
            {tag:"appearance",query:"appearance",destination:"appearance",title:"Appearance"},
            {tag:"wallpaper",query:"background",destination:"appearance.wallpaper"},
            {tag:"arrangement",query:"monitor resolution",destination:"displays",title:"Resolution"},
            {tag:"monitors",query:"monitors",destination:"displays",title:"Monitors"},
            {tag:"night-light",query:"warm temperature",destination:"displays.night-light"},
            {tag:"brightness",query:"backlight",destination:"displays.brightness"},
            {tag:"sound",query:"sound output",destination:"sound"},
            {tag:"notifications",query:"message previews",destination:"notifications"},
            {tag:"history",query:"notification history",destination:"notifications"},
            {tag:"keyboard",query:"keyboard",destination:"keyboard.help",title:"Shortcuts"},
            {tag:"shortcuts",query:"shortcuts",destination:"keyboard.help",title:"Shortcuts"},
            {tag:"lock",query:"screen lock",destination:"privacy.lock"},
            {tag:"colors",query:"settings colors",destination:"appearance",title:"Color Scheme"},
            {tag:"color-scheme",query:"color scheme",destination:"appearance",title:"Color Scheme"},
            {tag:"about",query:"shell information",destination:"system.about"}
        ];
    }
    function test_search(data) {
        const results=Destinations.search(data.query);
        verify(results.length>0,data.query);
        compare(results[0].destination,data.destination);
        if(data.title) compare(results[0].name,data.title);
    }
    function test_controlAnchors_data() {
        return [
            {tag:"microphone", query:"microphone", destination:"sound.input", anchor:"audioViewHint"},
            {tag:"mixer", query:"app volume mixer", destination:"sound.applications", anchor:"audioViewHint"},
            {tag:"hdr", query:"hdr", destination:"displays", anchor:"displayColorMode"},
            {tag:"monitors", query:"monitors", destination:"displays", anchor:"displayOverview"},
            {tag:"brightness", query:"brightness", destination:"displays.brightness", anchor:"brightnessControl"},
            {tag:"warmth", query:"warm temperature", destination:"displays.night-light", anchor:"nightLightTemperature"},
            {tag:"night-schedule", query:"night light schedule", destination:"displays.night-light", anchor:"nightLightStart"},
            {tag:"power-profile", query:"power profile", destination:"power", anchor:"powerProfiles"},
            {tag:"charge-limit", query:"battery charge limit", destination:"power", anchor:"batteryChargeLimits"},
            {tag:"color-schedule", query:"color schedule", destination:"appearance", anchor:"lightStartTime"},
            {tag:"font-family", query:"interface font", destination:"appearance", anchor:"interfaceFontCombo"},
            {tag:"font-size", query:"font size", destination:"appearance", anchor:"interfaceFontSizeCombo"},
            {tag:"icon-theme", query:"icon theme", destination:"appearance", anchor:"iconThemeCombo"},
            {tag:"image-path", query:"image file path", destination:"appearance.wallpaper", anchor:"wallpaperImagePath"},
            {tag:"particles", query:"particle options", destination:"appearance.wallpaper", anchor:"wallpaperParticleOptions"},
            {tag:"lock-delay", query:"lock delay", destination:"privacy.lock", anchor:"sessionLockDelay"},
            {tag:"sleep-delay", query:"sleep timeout", destination:"privacy.lock", anchor:"sessionSleepDelay"}
        ];
    }
    function test_controlAnchors(data) {
        const result = Destinations.search(data.query)[0];
        verify(result, data.query);
        compare(result.destination, data.destination);
        compare(result.anchor, data.anchor);
    }
    function test_aliasesAndInvalidInput() {
        compare(Destinations.resolve("Display").id,"displays");
        compare(Destinations.resolve("Arrangement").id,"displays");
        compare(Destinations.resolve("Monitors").id,"displays");
        compare(Destinations.resolve("Night Light").id,"displays.night-light");
        compare(Destinations.resolve("Brightness").id,"displays.brightness");
        compare(Destinations.resolve("displays.comfort").id,"displays.brightness");
        compare(Destinations.resolve("Audio").id,"sound");
        compare(Destinations.resolve("sound","audioInput").id,"sound.input");
        compare(Destinations.resolve("sound","audioApplications").id,"sound.applications");
        compare(Destinations.resolve("Appearance").id,"appearance");
        compare(Destinations.resolve("Theme").id,"appearance");
        compare(Destinations.resolve("Color Scheme").id,"appearance");
        compare(Destinations.resolve("Keyboard help").id,"keyboard.help");
        compare(Destinations.resolve("Shortcuts").id,"keyboard.help");
        compare(Destinations.resolve("Wallpaper").id,"appearance.wallpaper");
        compare(Destinations.resolve("Session").id,"privacy.lock");
        compare(Destinations.resolve("Battery").id,"power");
        compare(Destinations.resolve(999).id,"network");
        for(const query of [null,"","x".repeat(201),"nonexistent thing"]) compare(Destinations.search(query).length,0);
        verify(Destinations.search("settings").length<=12);
    }
}
