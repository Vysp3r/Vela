# Launcher search

Launcher search includes applications, settings and shell actions. Application
results come from desktop entries. Use the workspace switcher to find workspaces
with running windows.

Application search indexes the `Categories` list from each visible desktop entry.
Ordinary queries match category IDs and common menu labels such as `games`,
`utilities`, `internet`, `browsers`, `programming` and `multimedia` alongside app names
and keywords.

Both `category:` and `#` open the category picker. Common categories appear
first with symbolic icons, followed by more specific categories. Expand
**Other categories** to browse technical tags such as GTK, Qt and vendor
extensions. Typing searches all groups by label, ID and alias regardless of
case. Exact matches come first, followed by prefixes and then matches within
a name. Even an exact match such as `#games` stays in the picker. Aliases
do not create extra rows. The 40-app limit does not apply to categories.

Clicking a category or pressing Tab or Enter adds a removable chip and clears
the editable text. The launcher shows only apps tagged with every selected
category. Type an app name to narrow the results or start another picker with
`#`. Additional choices exclude selected categories and show counts within the
filtered set. Escape cancels an open picker. From filtered results it removes
the last chip and reopens the picker. Backspace in an empty field removes the
last chip. Closing the launcher clears all filters.

`services/SearchProviders.js` adds local Settings results, with a 200-character input
limit and at most six matches. It does not start processes or use a network.

Settings match all query words against labels and keywords. Try `night light`,
`color scheme`, `wallpaper` or `message previews`. Results open the
exact Settings destination and reveal/focus the matching control without changing its
value. Individual results include microphone/application volume, resolution/refresh/HDR,
Night Light warmth/schedule, color schedule, wallpaper image files/particle options,
power profiles, battery charge limits, and lock/sleep delays. Search expands relevant disclosures. When a parent feature is
off or a different wallpaper type is selected, focus goes to its enabling/type control;
search never enables it or changes its type. `services/SettingsDestinations.js` supplies
stable string destinations, parent routes, control anchors, synonyms and compatibility mappings for old numeric section IDs
and page names. Both Settings and launcher search consume this shared catalogue.
Results can open subpages or focus inline sections on a shared page. For example,
Night Light opens its page under Displays and focuses its mode control. Lock after opens
Power & Lock and focuses the delay. Results show the category and the destination
when it has a separate route.
Legacy route names are not search aliases: Theme, Arrangement and Keyboard Help
no longer match Settings results. Use Color Scheme, Monitors and Shortcuts.
Update it together with the page when adding destinations or searchable controls.

Validation: `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input tests/tst_search_providers.qml`
checks destination mappings and removal of extra providers. The combined UI and Settings
navigation fixtures cover discovery and focus; real keyboard acceptance is separate.
The root composition smoke injects Steam and helper-window records and checks that
only the Steam desktop entry appears in app search.

`AppSearch.js` ranks all result types together. Exact app matches win ties; canonical
Settings destinations are deduplicated after ranking so the strongest matching control
keeps its anchor. App names support unordered word prefixes and a single insertion,
deletion, substitution or adjacent transposition in words of four or more characters,
only when no literal app matches exist. It does not record usage or send queries anywhere.
`LauncherCatalog.js` shares task metadata between search and detail routing.

Application ranking keeps at most 40 candidates while scanning the catalogue, avoiding
a full sort for broad searches. Equal scores and labels preserve catalogue order when
selecting those candidates. See [performance measurements](performance.md).

When the desktop-entry catalogue refreshes, the launcher keeps the selected search result
if it is still listed. If it disappears, selection stays at the same row where possible
or moves to the last available row. Editing the query selects the first result.

The final merge walks the ranked application prefix once. For each Settings
destination the highest rank wins, then an anchored result, then provider
metadata. Equal candidates keep provider order. Only the small set of surviving
actions is sorted, with explicit input positions for equal labels.

Action labels and tokens are frozen at catalogue creation. Settings builds
its normalized records on first search and returns fresh rows with query-specific
scores. Provider ties follow the declared control and destination order.
