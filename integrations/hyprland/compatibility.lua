-- Compatibility rules do not force normal game windows fullscreen.
local gamingApps = "^(steam_app.*|gamescope)$"
-- Keep Friends at its own size: manual resizing breaks the Steam window.
hl.window_rule({
    match = { class = "^(steam)$", title = "^(Friends List)$" },
    float = true,
    min_size = { "window_w", "window_h" },
    max_size = { "window_w", "window_h" },
})
hl.window_rule({ match = { class = "^(steam)$", title = "^(Launching\\.{3})$" }, float = true, center = true })
hl.window_rule({
    match = {
        class         = "^(steam_app.*)$",
        initial_title = "^$",
    },
    center           = true,
    float            = true,
    fullscreen       = false,
    fullscreen_state = 0,
})

-- Steam also gives small Wine launchers a steam_app class. Keep native floating
-- windows at their requested size on the launching monitor, and center them.
-- Moving these XWayland launchers across monitors can leave them off-screen.
hl.window_rule({
    match = { class = gamingApps, float = true },
    center = true,
})

-- Fix some dragging issues with XWayland
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

-- Native portal/dialog identities; broad title/launcher guesses remain private.
for _, class in ipairs({"^([Xx]dg-desktop-portal-gtk)$", "^(hyprland-share-picker)$", "^(org\\.kde\\.keditfiletype)$"}) do
    hl.window_rule({match = {class = class}, float = true})
end

-- Packet Tracer uses the same X11 class for its workspace, dialogs and menus.
hl.window_rule({
    name = "vela-packet-tracer-dialogs",
    match = {
        class = "^PacketTracer$",
        initial_title = "negative:^(Cisco Packet Tracer( - .*)?)?$",
        xwayland = true,
    },
    float = true,
})
