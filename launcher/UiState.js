// Explicit, session-only page state. Never enumerate arbitrary QML properties:
// controls, service objects, credentials and images must not enter this store.
function capture(item, result) {
    result = result || {};
    if (!item) return result;
    if (item.uiStateKey && item.uiStateFields) {
        const values = {};
        const overrides=typeof item.captureUiState === "function" ? item.captureUiState() : {};
        for (const field of item.uiStateFields) {
            const defaults=item.uiStateDefaults;
            if (defaults && Object.prototype.hasOwnProperty.call(defaults, field)
                    && JSON.stringify(defaults[field]) === JSON.stringify(item[field])) continue;
            values[field] = Object.prototype.hasOwnProperty.call(overrides,field) ? overrides[field] : item[field];
        }
        result[item.uiStateKey] = JSON.parse(JSON.stringify(values));
    }
    for (const child of item.children || []) capture(child, result);
    return result;
}
function restore(item, state) {
    if (!item || !state) return;
    const values = item.uiStateKey ? state[item.uiStateKey] : null;
    if (values && item.uiStateFields) {
        for (const field of item.uiStateFields)
            if (Object.prototype.hasOwnProperty.call(values, field)) item[field] = values[field];
    }
    // Restore parents first: they can synchronously create nested editor loaders.
    for (const child of item.children || []) restore(child, state);
}
function pinned(item) {
    if (!item) return false;
    if (item.retainUi === true) return true;
    for (const child of item.children || []) if (pinned(child)) return true;
    return false;
}
