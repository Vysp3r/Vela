-- Vela shared desktop, followed by private settings and shortcut overrides.
local config = os.getenv("XDG_CONFIG_HOME") or (os.getenv("HOME") .. "/.config")
local source = config .. "/quickshell/vela"
VELA_DESKTOP = dofile(source .. "/integrations/hyprland/desktop.lua")
for _, path in ipairs({config .. "/vela/overrides/hyprland.lua",
                       config .. "/vela/overrides/shortcuts.lua",
                       config .. "/vela/display-settings.lua"}) do
    local file = io.open(path, "r")
    if file then file:close(); dofile(path) end
end
