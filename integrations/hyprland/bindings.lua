-- Merge these bindings into your Hyprland Lua config (mainMod and hl must exist).
hl.bind(mainMod .. " + Space", hl.dsp.exec_cmd("qs -c vela ipc call launcher toggle"))
hl.bind(mainMod .. " + ALT + C", hl.dsp.exec_cmd("qs -c vela ipc call launcher power"))
hl.bind("F13", hl.dsp.exec_cmd("qs -c vela ipc call launcher toggle"))
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("qs -c vela ipc call media toggle"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("qs -c vela ipc call media toggle"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("qs -c vela ipc call media next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("qs -c vela ipc call media previous"), { locked = true })

hl.bind("Print", hl.dsp.exec_cmd("qs -c vela ipc call capture open"))
