# UI, styling and assets

Vela uses GNOME HIG / libadwaita-inspired restraint: readable content, clear hierarchy,
semantic colors, consistent spacing, modest rounding and restrained motion. Keep the
[current feature scope](features.md); refinements should improve retained
workflows.

## Tokens and shared controls

`Theme.qml` owns colors, geometry, typography, display scaling and motion durations.
Light and Dark follow Adwaita semantic roles; Pure Black changes the neutral surfaces.
`SharedPalette.qml` supplies the default font until a family/size is explicitly applied.
Use shared tokens rather than per-widget color and geometry constants. Avoid heavy
blur, shader effects and decorative translucent panels.

Use the existing controls: `StatusButton`, `SettingsSwitch`, `SettingsComboBox`,
`SettingsTextField`, `SettingsSlider`, `SettingsCategoryList`, `SettingsLinkRow`,
`SettingsGroup` and `DetailCard`. `SettingsSidebar` remains for independent local
sections such as the network editor. Extend a shared control for a common variant
instead of duplicating its styling. Controls own presentation, focus and accessibility;
pages and services own application state, observation and actions.

`AppIcon.qml` centralizes icon rendering and fallback. Bundled symbolic control icons
have light/dark variants under `icons/`; selected application icon themes do not replace
these controls. Preserve asset attribution. The pinned-app drag key is `vela-pinned-app`.
The icon picker includes the installed current and desktop-default themes even when
their theme index marks them hidden. Other hidden themes stay out of the picker.
Wallpaper image and color dialogs are modal popups in the launcher window. This
keeps them on the launcher's Wayland layer-shell surface while accepting input.

Switches draw their track, thumb and focus indication without a surrounding button
background. Sliders use a neutral thumb and accent track. Shared editors, buttons and
navigation use one focus outline plus independent hover/pressed states. Focus outlines
stay inside the controls so scroll areas can show the full outline at their edges. Disabled
controls use the shared opacity and leave keyboard traversal. Group surfaces provide
normal separation; high contrast and keyboard focus retain outlines.

## Action semantics and feedback

Use `suggested: true` for a view's main affirmative action, such as Apply or Pair.
`active` communicates selection or expansion rather than primary emphasis. Ordinary
actions retain the shared neutral fill; `flat` is reserved for contextual icons and
quiet secondary actions. Keep strongly emphasized actions limited to the main task.

Use `destructive: true` for final forget, delete or session-ending actions.
`quietDestructive` suits repeated row actions and confirmation entry points. Preserve
existing confirmation behavior, put Cancel before the final action and focus Cancel
initially for destructive confirmations. Action text must retain at least 4.5:1
contrast in light, dark and Pure Black, including hover and pressed states.

Labels describe the actual operation: discovery/loading, applying and saving are
separate states. Errors remain near the initiating control, preserve valid drafts and
offer the workflow's existing retry path. Do not hide hardware limitations, recovery
instructions or unapplied changes. Keep routine copy short; avoid repeated page titles
and subtitles that merely restate visible controls. User-supplied text is plain text.

Tooltips reveal clipped labels, name icon-only actions, or add context such as an
error or recommendation. A fully visible label needs no duplicate tooltip.

## Launcher and Settings navigation

The main launcher presents app search, favorites, a passive local clock/date, a compact
now-playing summary and the status row. Media playback IPC remains; the summary has no
detailed player page. Its text elides at the shared width limit. Full detail pages hide
the status row. Launcher and Settings search use the shared text field. Search selection
and pinned apps use the same accent tint and focus outline. The favorites grid holds
up to twelve pins in four columns and three rows. When the display is too short for
the pinned rows, the grid scrolls and reveals keyboard selection.

Right-clicking a setting or other non-app search result dismisses the previous
app menu without activating the result.

Right-click or press Menu on a pin or app result to access **Modify**. On menu open,
Vela checks for the optional Xfce editor (`exo-desktop-item-edit`, packaged in
`exo` on Arch) and looks up `<id>.desktop` in XDG application directories,
with user overrides first. Missing files, unavailable pins and missing editors
omit the action. The editor handles saving. Vela passes the path through the
normal application launch flow and does not create copies on open.

The status row order is Notifications, Network/VPN, Bluetooth, Sound, Battery, Settings and Power.
Network remains available for a present non-loopback device while disconnected;
Bluetooth remains available for an adapter while off. Sound hides only when no input
or output devices exist. VPN indication appears only for an active VPN. The battery
icon fills to match the system battery's charge. Its tooltip shows the exact reading.
Hidden controls leave no spacing or keyboard stop. If a device disappears, focus moves
to an available control, with Settings as fallback.
The bell opens notification history. Right-click or the Menu key offers Do Not
Disturb, Clear history and notification settings. Notification settings and
screenshots remain searchable.
Both retain their IPC.

TrayMenu uses QsMenuOpener for DBusMenu exports and ShellMenuItem rows in a
scrollable Qt Quick popup on the launcher overlay. The popup uses at most half
the window height and shows up to ten standard row heights of content. Short
menus shrink to fit. A submenu replaces the visible
page while its parent stays open. Right or activation enters a submenu, Left or
Back returns, and arrows and Home/End skip unavailable commands. Escape dismisses
the root. Icons and toggle states come from the exporter. For application-owned
menus, including Wine menus, the launcher captures the screen pixel containing
the click. Keyboard requests use the bottom center of the focused icon. The
launcher closes without a fade before requesting the menu, releasing input
and keeping the launcher layer from covering the application window. Moving
the anchor even one pixel past the pointer can prevent an XWayland menu from
receiving Escape. The application owns dismissal once the launcher closes.

Settings has eight sidebar categories in `SettingsDestinations.js`, in this order:
Connectivity, Sound, Displays, Power & Lock, Appearance, Notifications, Shortcuts
and About. Connectivity opens Network and expands to show Bluetooth. Sound opens
Output and expands to show Input and Applications. Displays opens Monitors and
expands to show separate Brightness and Night Light pages. Appearance opens Style
for color, fonts and icons, and expands to show Wallpaper. Power & Lock includes
the power profile row and Lock & Sleep. Direct routes expand the
current group and select its page. Stable IDs and legacy aliases resolve at the
navigation boundary.
Search is global and can target a control. It expands relevant disclosures or focuses
the parent choice when a dependent control is hidden; searching never changes a
preference to reveal it.

At desktop widths one main sidebar stays visible. Use Up/Down to move through
visible entries, Right to enter a group, and Left to return to its heading or
collapse it. Narrow layouts expand groups in the category list, and Back returns to
the list. Sidebar choices do not create a history trail. Search retains its origin.
The main Settings button starts a fresh visit on Network at desktop widths or on
the category list at narrow widths. Connectivity, Sound, Displays, and Wallpaper
pages start with their controls.
Closing the launcher resets navigation for the next visit.
Explicit shortcut requests open the requested page/control. Unsaved page drafts survive
navigation and the normal UI unload.

The centered Settings panel uses Theme's 960 × 780 logical-pixel baseline, scaled and
capped to the available screen. Content scrolls within that space. Omit duplicate
content titles while the sidebar is visible. Keep
focused controls and footer actions reachable at large text sizes and narrow widths.
Shared rows place labels beside controls when space allows and stack them when needed.
Card rows in Monitors and the network editor use the same layout inside their card
padding. Resizing keeps the same editor instance and its keyboard focus.

## Keyboard, scrolling and lifecycle

Tab/Shift+Tab traverse enabled controls; Enter/Space activates actions. Arrows navigate
favorites, action groups and section lists. Home/End selects the first/last Settings
section or search result. Ctrl+F selects Settings search, Down enters its results and
Up from the first result returns to search. The Menu key opens actions for a selected
app result or a focused pinned app. Escape cancels the deepest edit or confirmation
before navigating Back or closing. F1 opens Shortcuts help.
The Shortcuts page lists the shared Hyprland bindings for the launcher, terminal,
session lock, workspace switcher, screenshots, media and volume. Super+Space toggles
the launcher. Super+1–3 selects a workspace position on the focused monitor. Super
plus the mouse wheel cycles workspaces on the monitor under the pointer.

`FocusVisibility.qml` reveals focus through every enclosing Flickable in the current
launcher/setup surface. Nested scroll areas must not obscure focused controls or
steal another surface's scroll position. Shared scrollbars support track clicks and
thumb dragging; unnecessary bars hide completely.

Services and IPC outlive the launcher visual tree. The launcher unloads after five
seconds closed unless an active editor operation requires retention. Drafts are
explicit, session-only values stored through `UiState.js`; never retain controls,
credentials, images or service objects in that store. Restore focus by object name.

## Detail-page teardown

Transient detail loaders require an attached, visible window. During unload an item
can briefly remain visible after its Window becomes null. Keep that guard and the
detached-view fixture when changing lifecycle behavior. Investigate Qt layer-shell
focus warnings; do not suppress them or disable input methods to make logs quiet. Physical keyboard/IME
behavior requires a separate session check.

## Retained page contracts

- **Network:** match the standard detail cards and spacing used on Bluetooth. Use
  matching Ethernet and Wi-Fi headings above their cards, with Ethernet first when
  present. Show the active interface and a Connected badge in its connection card.
  Put a labeled Scan icon immediately before the Wi-Fi switch in the Wireless
  adapter card. List nearby networks directly below the adapter and keep saved
  profiles under Saved networks. Hide Scan and discovery while Wi-Fi is off and
  explain radio blocks in the adapter card with the switch disabled. Keep action
  feedback above the scrolling list.
  Network edits stay staged across General/IP/security sections. Back prompts before
  discarding, with Keep editing focused.
- **Bluetooth:** use an adapter card with the gear before power. Hide
  discovery while off, retain saved devices and keep pairing errors and codes inline.
  Explain system radio blocks on the adapter card and disable its power switch.
- **Sound:** use the Output, Input, and Applications sidebar entries. Device cards expose
  volume/selection first, with Name/Profile under Device settings. Explain that profiles
  affect the hardware card. Local aliases save on Enter or editing finish; Escape cancels.
  Test sound is available per output and gives inline feedback for muted or silent devices.
  Group related application streams without adding routing policy.
- **Monitors:** retain the arrangement preview, numbered selector, capability checks and
  staged Apply/Keep/Revert with a 35-second rollback. Refresh discovery when Displays opens
  or a display event arrives. Show Retry when discovery fails or finds no displays.
  HDR/color and depth follow refresh rate and HDR requires 10-bit. Dragging and keyboard
  positioning edit the draft. The embedded editor uses the Settings scroller and shows
  Apply and Discard while there are unapplied edits. Disabled outputs stay selectable.
  Recommendations annotate advertised choices without selecting or applying them.
  See [monitor configuration](https://github.com/Vysp3r/Vela/wiki/Configuration#monitors) for recovery guarantees.
- **Color Scheme:** mode/schedule edits save automatically when valid. Font, size and
  icon theme selections apply immediately. The controls and preview show the last
  confirmed values and report errors inline. Opening the page reloads current choices
  without writing settings. Preserve independent palettes, cursors and fixed-width fonts. See
  [appearance](https://github.com/Vysp3r/Vela/wiki/Appearance).
- **Wallpaper:** use image/color pickers and disclose manual paths/particle tuning.
  Accepted changes save through per-display queues; failed displays retain edits and
  Retry without blocking other displays. There are no Apply/Discard actions. See
  [wallpaper](https://github.com/Vysp3r/Vela/wiki/Wallpaper) for inheritance and animation lifetime.
- **Night Light and Brightness:** hide dependent controls while off, retain unavailable
  device/error states and use the existing reactive adapters. Night Light saves valid
  values automatically; brightness refreshes on opening and display changes.
- **Notifications:** Settings offers Do Not Disturb for 30 minutes, one hour or until
  turned off. Timed mode displays the local end time and resumes future popups when
  it expires. Only the first three visible notices instantiate cards. Hovering
  pauses expiry. Clicking the body invokes a default action if available and
  previews are enabled. Critical alerts bypass DND and have a distinct border.
  Ordinary desktop notifications received in DND still enter history quietly.
  The bell has one dot for unseen entries. Opening Notifications clears the dot
  across displays. The Email tab is available while monitoring and keeps its own
  unread count. Reading history or clearing it never changes mailbox flags.
  History groups entries by application, newest group first. Replacements update
  one row. Expiry keeps the snapshot and drops actions. Dismissal and sender
  withdrawal remove the row. Transient notifications skip history entirely.
  History keeps up to 100 entries in the session. Remember notifications across
  sessions defaults to off. Enabling it reveals a retention choice of one day
  (default), seven days or thirty days. Email loads fresh unread data on every
  start when monitoring is enabled, independently of this switch.
  The private file at `$XDG_STATE_HOME/vela/notifications.json` stores app identity,
  timestamp, seen state and email classification. Saving bounded preview text
  requires explicit opt-in. Mail previews, actions and live IDs never go to disk.
  Disabling previews redacts existing rows. Session-only mode empties the file.
- **Screenshots:** the toolbar keeps area, delay, Take Screenshot and Options in tab order.
  Controls wrap and the toolbar scrolls when it reaches the available screen height.
  Availability feedback names tools required for the selected mode. Missing clipboard
  support leaves file capture available. A delayed shot shows the remaining seconds and
  supports cancellation from the popup or Print Screen. Capture surfaces disappear
  immediately before selection or capture. The success popup places Show in Folder
  and New Screenshot side by side when both labels fit, and stacks them when space
  is tight. Show in Folder opens the containing folder in the default file manager
  using the path returned by the capture worker.
- **Lock & Sleep:** Lock after and Sleep after save through the service with queueing and
  contextual Retry. Eligible independent idle services reconcile saved timings; externally
  owned configurations remain separate. Keep activation failure/recovery clear.
- **Power and battery:** Settings → Power & Lock is available on desktops and laptops.
  The power profile dropdown appears first and reflects the last confirmed profile.
  Battery and UPS each have a section with a charge level, device status, and available
  time and health readings. Battery includes device-supported charge limits. The battery
  icon and low-charge notices from either type of device open the same page. The launcher’s Power menu
  uses shared action tiles and confirms session-ending actions. UI checks use fixtures.
- **About:** show the app mark, available backend version, project link, and creator
  credit in one card. Diagnostics stay collapsed and copy only allowlisted
  build/connection/service-health information, without
  paths, device identities, titles, settings or logs. Build identity describes the backend,
  not proof that the loaded QML matches it.

## Motion and validation

`FadeVisibility` uses Theme's reduced-motion-aware duration and proportional timing for
interrupted fades. Closing disables interaction immediately. `PageFade` reveals new
page content with one opacity transition while the navigation stays steady. Notification
cards own their insertion and removal fades, and displaced cards stay in order as they
move. Volume and brightness share a percentage and level bar with short value changes.
Their passive windows let pointer events through. Do not animate focused-control geometry.
Particles pause through the existing visibility/session/fullscreen ownership; do not add
polling or another animation timer.

For shared UI changes, inspect normal/enlarged, light/dark/Pure Black, long-label,
empty-result and unavailable-service states. Run the relevant focused QML tests,
normal/scaled UI, Settings navigation and polish fixtures from [Testing](testing.md).
Keep QML lint exceptions exact and reviewed. These fixtures do not establish physical
focus, compositor pacing, portals, external tray menus or hardware behavior; record
affected live observations separately in [acceptance](acceptance.md).
