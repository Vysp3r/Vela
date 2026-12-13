.import "SettingsDestinations.js" as Destinations

function search(raw) {
    if (typeof raw !== "string" || raw.length > 200) return [];
    var query = raw.trim().toLowerCase();
    return query ? Destinations.search(query).slice(0, 6) : [];
}
