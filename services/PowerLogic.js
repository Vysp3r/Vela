.pragma library

function percentage(value) {
    return Number.isFinite(value) && value >= 0 && value <= 1 ? Math.round(value * 100) : -1;
}
function duration(seconds) {
    if (!Number.isFinite(seconds) || seconds <= 0) return "";
    const minutes = Math.max(1, Math.round(seconds / 60));
    return minutes < 60 ? minutes + " min" : Math.floor(minutes / 60) + " h " + (minutes % 60) + " min";
}
// Hysteresis rearms only after AC/charging or recovery above 25%. A critical alert
// may follow a low alert, but fluctuating estimates never repeatedly emit either.
function warning(previous, percent, discharging) {
    if (!discharging || percent > 25) return {level: 0, notify: false};
    if (percent < 0) return {level: previous, notify: false};
    const next = percent <= 5 ? 2 : percent <= 15 ? 1 : 0;
    return {level: Math.max(previous, next), notify: next > previous};
}
