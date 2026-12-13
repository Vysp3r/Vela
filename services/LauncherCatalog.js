.import "SettingsDestinations.js" as Settings

// Shared task labels, search aliases and tool destinations. Legacy IPC names stay stable.
var tools = [
    {page:"Capture", title:"Screenshots", description:"Capture a window, screen or region", keywords:"screenshot screen grab"}
];
var tasks = tools.concat([
    {page:"Notifications", title:"Notifications"},
    {page:"Settings", title:"Settings"}
]);
var detailPages = tasks.map(t => t.page).concat(Object.keys(Settings.legacyRoutes))
    .concat(["Power"]);
function settingsDestination(page) { return Settings.pageDestination(page); }
function ipcRoute(page) {
    const destination = settingsDestination(page);
    if (destination) {
        const anchor = page === "Battery" ? "batteryReadings" : destination === "power" ? Settings.defaultAnchors.power : "";
        return {page:"Settings", destination:destination, anchor:anchor};
    }
    return tasks.some(t => t.page === page) || page === "Power" ? {page:page} : null;
}
function actions() {
    // Settings-backed tasks keep their IPC routes, but search uses the canonical
    // Settings record so Notifications does not also appear as a shell action.
    return tasks.filter(t => !settingsDestination(t.page))
        .map(t => ({name:t.title, page:t.page, kind:"action", genericName:"Shell action", keywords:t.keywords || ""}))
        .concat(Settings.destinations.map(d => ({
            name:d.title, destination:d.id, kind:"action", genericName:"Settings",
            searchNames:[d.title.toLowerCase()],
            keywords:d.keywords.toLowerCase()
        }))).concat([{name:"Lock session", kind:"action", action:"lock", genericName:"Shell action"}]);
}
