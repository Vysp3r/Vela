.pragma library

// Desktop category IDs often differ from the labels used in application menus.
const categoryAliases = new Map([
    ["audiovideo", ["multimedia"]],
    ["development", ["programming"]],
    ["game", ["games", "gaming"]],
    ["network", ["internet"]],
    ["utility", ["utilities", "accessories"]],
    ["webbrowser", ["browser", "browsers"]]
]);

function categoryTerms(categories) {
    const terms = [];
    for (const category of categories || []) {
        const id = category.trim().toLowerCase();
        terms.push(id);
        const aliases = categoryAliases.get(id);
        if (aliases) terms.push(...aliases);
    }
    return terms;
}

function normalize(entry, displayName) {
    const name = displayName.toLowerCase();
    const original = entry.name || "";
    const alias = original && original !== displayName ? original.toLowerCase() : "";
    const names = alias && alias !== name ? name + " " + alias : name;
    const generic = (entry.genericName || "").toLowerCase();
    const keywords = entry.keywords, categories = categoryTerms(entry.categories);
    return {entry, displayName, name, alias, generic, id:(entry.id || "").toLowerCase(),
        categories,
        nameWords:names.split(/[\s._-]+/),
        haystack:names + " " + generic + " " + (keywords ? keywords.join(" ").toLowerCase() : "")
            + " " + categories.join(" ")};
}

// One insertion, deletion, substitution or adjacent transposition. Short queries
// never fuzzy-match, and fuzzy results always follow literal matches.
function near(a, b) {
    if (a.length < 4 || Math.abs(a.length - b.length) > 1) return false;
    if (a.length === b.length) {
        let i = 0;
        while (i < a.length && a.charCodeAt(i) === b.charCodeAt(i)) i++;
        if (i === a.length) return false;
        if (a.charCodeAt(i) === b.charCodeAt(i + 1) && a.charCodeAt(i + 1) === b.charCodeAt(i)) i++;
        while (++i < a.length) if (a.charCodeAt(i) !== b.charCodeAt(i)) return false;
        return true;
    }
    const short = a.length < b.length ? a : b, long = a.length < b.length ? b : a;
    let i = 0, j = 0;
    while (i < short.length && j < long.length) {
        if (short.charCodeAt(i) === long.charCodeAt(j)) { i++; j++; }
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
            // A single-word prefix already matched the literal name pass.
            if ((words.length > 1 && name.startsWith(word)) || (fuzzy && near(word, name))) {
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
    const name = fields.name, alias = fields.alias;
    if (fields.id === query || name === query || alias === query) return 100;
    if (name.startsWith(query) || (alias && alias.startsWith(query))) return 80;
    if (name.includes(query) || (alias && alias.includes(query))) return 60;
    const words = queryWords || query.split(/\s+/);
    if (words.length > 1 && matchNameWords(words, fields.nameWords, false)) return 55;
    if (fields.generic.includes(query)) return 45;
    const haystack = fields.haystack;
    if (words.length === 1 && !fuzzy) return haystack.includes(query) ? 30 : 0;
    let literal = true;
    for (let i = 0; i < words.length; i++) {
        if (!haystack.includes(words[i])) {
            literal = false;
            break;
        }
    }
    if (literal) return 30;
    if (fuzzy && matchNameWords(words, fields.nameWords, true)) return 10;
    return 0;
}

function isCategoryQuery(query) { return query.startsWith("category:"); }
function categoryPrefix(id) { return "category:" + id + " "; }

function categoryLabel(id, tag) {
    if (id === "game") return "Games";
    if (id === "utility") return "Utilities";
    if (id === "audiovideo") return "Audio & Video";
    return tag.replace(/([a-z])([A-Z])/g, "$1 $2");
}

function categoryCatalog(index) {
    const categories = new Map();
    for (const {entry} of index) {
        for (const tag of entry.categories || []) {
            const id = tag.trim().toLowerCase();
            if (!id || /\s/.test(id) || id.length + "category:".length > 200) continue;
            if (!categories.has(id))
                categories.set(id, {name:categoryLabel(id, tag.trim()), apps:new Set()});
            categories.get(id).apps.add(entry.id);
        }
    }
    const rows = [];
    for (const [id, category] of categories) {
        const count = category.apps.size;
        const entry = {kind:"category", id, name:category.name,
            genericName:"Category · " + count + (count === 1 ? " app" : " apps"),
            iconSource:"../icons/applications-utilities-symbolic.svg"};
        const terms = categoryTerms([id]);
        terms.push(entry.name.toLowerCase());
        rows.push({entry, terms});
    }
    return rows;
}

function categoryMatches(rows, text) {
    const matches = [];
    for (const {entry, terms} of rows) {
        if (!terms.some(term => term.includes(text))) continue;
        const rank = terms.includes(text) ? 50 : terms.some(term => term.startsWith(text)) ? 40 : 30;
        matches.push({entry, label:entry.name, rank});
    }
    return matches.sort(order);
}

function ranked(index, query, categories, selectedCategory = "") {
    // Typing the same text as a completed selection must still show the picker.
    const prefix = selectedCategory && categoryPrefix(selectedCategory);
    const category = prefix && query.startsWith(prefix) ? selectedCategory : "";
    query = query.trim().toLowerCase();
    if (!query || query.length > 200) return [];
    if (category) query = query.slice(prefix.length).trim();
    else if (isCategoryQuery(query))
        return categoryMatches(categories || categoryCatalog(index), query.slice("category:".length).trim());
    const words = query.split(/\s+/), matches = [];
    for (const fields of index) {
        if (category && !fields.categories.includes(category)) continue;
        const rank = query ? score(fields, query, false, words) : 30;
        if (rank) retainMatch(matches, fields, rank);
    }
    // Short words can only match by prefix, which accepts no additional
    // results after the literal pass.
    if (!matches.length && words.some(word => word.length >= 4)) {
        for (const fields of index) {
            if (category && !fields.categories.includes(category)) continue;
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
function search(index, query, selectedCategory = "") {
    return ranked(index, query, null, selectedCategory).map(match => match.entry);
}

function staticFields(title, description, keywords) {
    const name = title.toLowerCase().replace(/^open /, "");
    const generic = (description || "").toLowerCase();
    return Object.freeze({name, generic, nameWords:Object.freeze(name.split(/[\s._-]+/)),
        haystack:name + " " + generic + " " + (keywords || "").toLowerCase()});
}

function entryScore(entry, query) {
    return entry.searchRank || score(entry.fields || staticFields(entry.name, entry.genericName, entry.keywords),
        entry.kind === "action" ? query.replace(/^open\s+/, "") : query, false);
}
function merge(apps, entries, query) {
    // Pick the canonical result before alphabetizing unrelated destinations.
    const best = new Map();
    for (let i = 0; i < entries.length; ++i) {
        const entry = entries[i];
        const rank = entryScore(entry, query);
        if (!rank) continue;
        const key = entry.destination ? "settings:" + entry.destination : "action:" + (entry.page || entry.action);
        const previous = best.get(key);
        const precision = entry.anchor ? 2 : entry.provider ? 1 : 0;
        if (!previous || rank > previous.rank || (rank === previous.rank && precision > previous.precision))
            best.set(key, {entry, rank, precision, position:i});
    }
    const actions = Array.from(best.values()).sort((a,b) => order(a,b) || a.position - b.position);
    // Apps already have stable catalogue order and win rank ties.
    const result = [], seen = new Set();
    let i = 0;
    for (const app of apps) {
        if (seen.has(app.entry.id)) continue;
        seen.add(app.entry.id);
        while (i < actions.length && actions[i].rank > app.rank) result.push(actions[i++].entry);
        result.push(app.entry);
    }
    while (i < actions.length) result.push(actions[i++].entry);
    return result;
}
