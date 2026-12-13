.pragma library
function active(minute, start, end) { return start !== end && (start < end ? minute >= start && minute < end : minute >= start || minute < end); }
function nextTransition(now, start, end) {
    if (start === end) return 0;
    const dates = [];
    for (let day = 0; day < 3; day++) for (const minute of [start, end]) {
        const d = new Date(now); d.setDate(d.getDate() + day); d.setHours(Math.floor(minute / 60), minute % 60, 0, 0);
        if (d.getTime() > now) dates.push(d.getTime());
    }
    return Math.min.apply(null, dates);
}
