.import "Email.js" as Email
.import "AppSearch.js" as Ranking
// Routes keep their IDs for search and IPC. A category can own subpages or inline sections.
var destinations = [
    {id:"connectivity", title:"Connectivity", defaultPage:"network", keywords:"connections"},
    {id:"network", title:"Network", category:"connectivity", keywords:"wifi wi-fi wired ethernet vpn internet"},
    {id:"bluetooth", title:"Bluetooth", category:"connectivity", keywords:"pair wireless devices headphones"},
    {id:"sound", title:"Sound", keywords:"audio output volume speakers headphones"},
    {id:"sound.input", title:"Input", category:"sound", keywords:"sound microphone recording"},
    {id:"sound.applications", title:"Applications", category:"sound", keywords:"sound volume mixer"},
    {id:"displays", title:"Monitors", categoryTitle:"Displays", keywords:"monitor resolution scale outputs orientation"},
    {id:"displays.brightness", title:"Brightness", category:"displays", anchor:"brightnessControl", keywords:"screen backlight display comfort"},
    {id:"displays.night-light", title:"Night Light", category:"displays", anchor:"nightLightEnabled", keywords:"warm temperature schedule"},
    {id:"power", title:"Power", categoryTitle:"Power & Lock", keywords:"battery ups energy power profiles power saver balanced performance charge limits charging"},
    {id:"appearance", title:"Color Scheme", categoryTitle:"Appearance", keywords:"appearance style colors light dark oled automatic schedule fonts icons themes"},
    {id:"appearance.wallpaper", title:"Wallpaper", category:"appearance", keywords:"background image particles"},
    {id:"notifications", title:"Notifications", keywords:"messages previews do not disturb"},
    {id:"notifications.email", title:Email.tr("Email"), category:"notifications", keywords:"email mail inbox imap spacemail webmail unread reminders accounts"},
    {id:"privacy.lock", title:"Screen Lock", category:"power", inlineAnchor:"sessionLockDelay", keywords:"locking automatic lock delay idle sleep"},
    {id:"keyboard.help", title:"Shortcuts", keywords:"launcher navigation keyboard keys"},
    {id:"system.about", title:"About", keywords:"version shell information"}
];
var submenus = {
    "notifications": [{id:"notifications", title:Email.tr("General")}, {id:"notifications.email", title:Email.tr("Email")}],
    "connectivity": [{id:"network", title:"Network"}, {id:"bluetooth", title:"Bluetooth"}],
    "sound": [{id:"sound", title:"Output"}, {id:"sound.input", title:"Input"}, {id:"sound.applications", title:"Applications"}],
    "displays": [{id:"displays", title:"Monitors"}, {id:"displays.brightness", title:"Brightness"}, {id:"displays.night-light", title:"Night Light"}],
    "appearance": [{id:"appearance", title:"Style"}, {id:"appearance.wallpaper", title:"Wallpaper"}]
};
var categories = destinations.filter(d => !d.category).map(d => ({
    id:d.id, title:d.categoryTitle || d.title, defaultPage:d.defaultPage || d.id, children:submenus[d.id] || []
}));
var pages = destinations.filter(d => !d.inlineAnchor && !d.defaultPage);
var defaultAnchors = {"appearance.wallpaper":"wallpaperType", "power":"powerProfiles"};
var controls = [
    ["Color mode and schedule","appearance","themeModeCombo","light dark oled pure black automatic palette"],
    ["Interface font","appearance","interfaceFontCombo","font family typography text appearance"],
    ["Font size","appearance","interfaceFontSizeCombo","font size text points typography"],
    ["Icon theme","appearance","iconThemeCombo","icons applications desktop appearance theme"],
    ["Message previews","notifications","notificationPreviews","notifications privacy application"],
    ["Notification history","notifications","rememberNotifications","notification retention keep previews remember across sessions"],
    ["Do Not Disturb","notifications","notificationDnd","silence quiet popups"],
    ["Sound output","sound","audioViewHint","audio speakers headphones output"],
    ["Microphone","sound.input","audioViewHint","sound audio input recording microphone level"],
    ["Application volume","sound.applications","audioViewHint","sound audio app volume mixer"],
    ["Resolution","displays","displayResolution","screen monitor pixels resolution"],
    ["Refresh rate","displays","displayRefreshRate","monitor screen refresh rate hz"],
    ["HDR","displays","displayColorMode","monitor display hdr color"],
    ["Orientation","displays","displayOrientation","monitor screen rotate rotation orientation"],
    ["Variable refresh rate","displays","displayVrr","monitor display adaptive sync vrr tearing"],
    ["Night Light warmth","displays.night-light","nightLightTemperature","warm temperature night light kelvin"],
    ["Night Light schedule","displays.night-light","nightLightStart","night light schedule start end time"],
    ["Power profile","power","powerProfiles","power saver balanced performance energy mode"],
    ["Battery charge limits","power","batteryChargeLimits","battery charging threshold limit firmware health"],
    ["Color schedule","appearance","lightStartTime","automatic color schedule start end time"],
    ["Wallpaper image file","appearance.wallpaper","wallpaperImagePath","wallpaper background image file path"],
    ["Particle options","appearance.wallpaper","wallpaperParticleOptions","wallpaper background particles stars density speed shape"],
    ["Lock after","privacy.lock","sessionLockDelay","screen automatic lock delay idle timeout"],
    ["Sleep after","privacy.lock","sessionSleepDelay","screen sleep suspend idle delay timeout"]
];
// Numeric callers from earlier versions land on a retained section.
var legacySections = ["appearance","notifications","appearance","keyboard.help","system.about","privacy.lock","system.about","displays","notifications","displays","network","privacy.lock","system.about"];
var legacyRoutes = {
    "appearance.style":"appearance", "Settings":"connectivity", "Connectivity":"connectivity", "Appearance":"appearance", "Theme":"appearance", "Color Scheme":"appearance",
    "Display comfort":"displays.brightness", "Brightness & Night Light":"displays.brightness", "displays.comfort":"displays.brightness",
    "Display":"displays", "Displays":"displays", "Arrangement":"displays", "Monitors":"displays",
    "Night Light":"displays.night-light", "Brightness":"displays.brightness",
    "Battery":"power", "Power settings":"power", "Power & Lock":"power",
    "Audio":"sound", "Network":"network", "Bluetooth":"bluetooth", "Session":"privacy.lock",
    "Keyboard help":"keyboard.help", "Keyboard Help":"keyboard.help", "Shortcuts":"keyboard.help", "Wallpaper":"appearance.wallpaper",
    "Notifications":"notifications", "Screen Lock":"privacy.lock", "About":"system.about", "privacy.screen-lock":"privacy.lock"
};
function resolve(value, anchor) {
    var id = typeof value === "number" ? legacySections[value] : legacyRoutes[value] || String(value || "network");
    if (id === "sound" && anchor === "audioInput") id = "sound.input";
    if (id === "sound" && anchor === "audioApplications") id = "sound.applications";
    return destinations.find(d => d.id === id) || destinations.find(d => d.id === "network");
}
function pageDestination(page) {
    if (page === "Settings") return "";
    return Object.prototype.hasOwnProperty.call(legacyRoutes,page) ? legacyRoutes[page] : "";
}

function categoryFor(destination) {
    var route = resolve(destination);
    return categories.find(c => c.id === (route.category || route.id));
}

function pageFor(destination) {
    var route = resolve(destination);
    return route.defaultPage || (route.inlineAnchor ? route.category : route.id);
}

function searchRecord(title, destination, anchor, keywords, position) {
    const route = resolve(destination);
    const category = categoryFor(route.id);
    const section = legacySections.indexOf(route.id);
    return Object.freeze({position, fields:Ranking.staticFields(title,"",keywords),
        text:("settings " + title + " " + keywords).toLowerCase(),
        result:Object.freeze({name:title, title, kind:"action", provider:"settings", destination,
            anchor:anchor || route.anchor || route.inlineAnchor || defaultAnchors[route.id] || "",
            section:Math.max(0,section), genericName:"Settings → " + category.title
                + (route.category ? " → " + route.title : "")})});
}
var searchRecords;
function buildRecords() {
    return Object.freeze(controls.concat(
        destinations.map(d => [d.title,d.id,d.id === "displays" ? "displayOverview" : "",d.keywords]),
        destinations.filter(d => d.categoryTitle).map(d => [d.categoryTitle,d.id,"",""])
    ).map((c,i) => searchRecord(c[0],c[1],c[2],c[3],i)));
}

function search(raw, limit = 12) {
    if (typeof raw !== "string" || raw.length > 200) return [];
    const query = raw.trim().toLowerCase().replace(/^settings(?:\s+|:)/, "").trim();
    if (!query) return [];
    const words = query.split(/\s+/);
    if (!searchRecords) searchRecords = buildRecords();
    const matches = [];
    for (const record of searchRecords) {
        if (words.every(word => record.text.includes(word)))
            matches.push({record, rank:Ranking.score(record.fields,query,false,words)});
    }
    matches.sort((a,b) => b.rank - a.rank || a.record.position - b.record.position);
    return matches.slice(0,limit).map(m => Object.assign({searchRank:m.rank}, m.record.result));
}
