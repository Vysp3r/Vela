-- Ask Vela to cycle the same monitor-local order shown by the workspace cards.
return function(direction)
    return function()
        local monitor = hl.get_monitor_at_cursor()
        if not monitor then return end
        local name = "'" .. monitor.name:gsub("'", "'\\''") .. "'"
        hl.exec_cmd("qs -c vela ipc call workspace cycle " .. (direction > 0 and "1" or "-1") .. " " .. name)
    end
end
