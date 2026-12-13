.pragma library

function normalize(entry, displayName) {
    const name = displayName.toLowerCase();
    const originalName = entry.name || "";
    const fields = {entry: entry, displayName: displayName,
        name: name, originalName: originalName === displayName ? name : originalName.toLowerCase(),
        generic: (entry.genericName || "").toLowerCase(), id: (entry.id || "").toLowerCase(),
        keywords: (entry.keywords || []).join(" ").toLowerCase(),
        categories: (entry.categories || []).join(" ").toLowerCase()};
    fields.names = fields.name === fields.originalName ? [fields.name] : [fields.name, fields.originalName];
    const names = fields.names.join(" ");
    fields.nameWords = names.split(/[\s._-]+/);
    fields.haystack = [names, fields.generic, fields.keywords, fields.categories].join(" ");
    return fields;
}

// One insertion, deletion, substitution or adjacent transposition. Short queries
// never fuzzy-match, and fuzzy results always follow literal matches.
function near(a, b) {
    if (a.length < 4 || Math.abs(a.length - b.length) > 1) return false;
    if (a.length === b.length) {
        let i = 0;
        while (i < a.length && a[i] === b[i]) i++;
        if (i === a.length) return false;
        if (a[i] === b[i + 1] && a[i + 1] === b[i]) i++;
        while (++i < a.length) if (a[i] !== b[i]) return false;
        return true;
    }
    const short = a.length < b.length ? a : b, long = a.length < b.length ? b : a;
    let i = 0, j = 0;
    while (i < short.length && j < long.length) {
        if (short[i] === long[j]) { i++; j++; }
        else if (i === j) j++;
        else return false;
    }
    return true;
}

function matchNameWords(words, nameWords, fuzzy) {
    for (let i = 0; i < words.length; i++) {
        const word = words[i];
        let match = false;
        for (let j = 0; j < nameWords.length; j++) {
            const name = nameWords[j];
            if (name.startsWith(word) || (fuzzy && near(word, name))) {
                match = true;
                break;
            }
        }
        if (!match) return false;
    }
    return true;
}

function score(fields, query, fuzzy, queryWords) {
    if (!queryWords) query = query.trim().toLowerCase();
    if (!query || query.length > 200) return 0;
    const names = fields.names || [fields.name || "", fields.originalName || ""];
    if (fields.id === query || names.includes(query)) return 100;
    for (let i = 0; i < names.length; i++) if (names[i].startsWith(query)) return 80;
    for (let i = 0; i < names.length; i++) if (names[i].includes(query)) return 60;
    const words = queryWords || query.split(/\s+/);
    // A single word matching a name token already matched the name substring.
    const nameWords = words.length > 1 || fuzzy
        ? fields.nameWords || names.join(" ").split(/[\s._-]+/) : null;
    if (words.length > 1 && matchNameWords(words, nameWords, false)) return 55;
    if ((fields.generic || "").includes(query)) return 45;
    const haystack = fields.haystack || names.concat([fields.generic || "", fields.keywords || "", fields.categories || ""]).join(" ");
    let literal = true;
    for (let i = 0; i < words.length; i++) {
        if (!haystack.includes(words[i])) {
            literal = false;
            break;
        }
    }
    if (literal) return 30;
    if (fuzzy && matchNameWords(words, nameWords, true)) return 10;
    return 0;
}

function ranked(index, query) {
    query = query.trim().toLowerCase();
    if (!query || query.length > 200) return [];
    const words = query.split(/\s+/), matches = [];
    for (const fields of index) {
        const rank = score(fields, query, false, words);
        if (rank) retainMatch(matches, fields, rank);
    }
    // Short words can only match by prefix, which accepts no additional
    // results after the literal pass.
    if (!matches.length && words.some(word => word.length >= 4)) {
        for (const fields of index) {
            if (matchNameWords(words, fields.nameWords, true))
                retainMatch(matches, fields, 10);
        }
    }
    return matches;
}
// Keep only the visible prefix, including stable input order for equal labels.
// Most broad-query matches can be rejected with one comparison once it is full.
function retainMatch(matches, fields, rank, limit = 40) {
    const label = fields.displayName;
    const entry = fields.entry;
    if (matches.length === limit && compareMatch(rank, label, entry, matches[limit - 1]) >= 0) return;
    let low = 0, high = matches.length;
    while (low < high) {
        const middle = (low + high) >>> 1;
        if (compareMatch(rank, label, entry, matches[middle]) < 0) high = middle;
        else low = middle + 1;
    }
    matches.splice(low, 0, {entry: entry, label: label, rank: rank});
    if (matches.length > limit) matches.pop();
}
function order(a, b) {
    return compareMatch(a.rank, a.label, a.entry, b);
}
function compareMatch(rank, label, entry, other) {
    return other.rank - rank || Number(!!entry.kind) - Number(!!other.entry.kind)
        || (label || entry.name || "").localeCompare(other.label || other.entry.name || "");
}
function search(index, query) { return ranked(index, query).map(match => match.entry); }

function entryScore(entry, query) {
    return entry.searchRank || score({names:entry.searchNames, name: (entry.name || "").toLowerCase().replace(/^open /, ""),
        generic: (entry.genericName || "").toLowerCase(), keywords: entry.keywords || ""}, entry.kind === "action" ? query.replace(/^open\s+/, "") : query, false);
}
function merge(apps, entries, query) {
    const matches = apps.concat(entries.map(entry => ({entry: entry, rank: entryScore(entry, query)})))
        .filter(match => match.rank > 0).sort(order);
    const seen = new Set();
    return matches.filter(match => {
        const e = match.entry;
        // A matching control and a generic shortcut share one canonical editor.
        const key = e.destination ? "settings:" + e.destination
            : e.kind === "action" ? "action:" + (e.page || e.action) : "app:" + e.id;
        if (seen.has(key)) return false;
        seen.add(key); return true;
    }).map(match => match.entry);
}
