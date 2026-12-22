-- Samsung E60: EV_KEY codes measured on /dev/input/event0 (values 1/2/0, no EV_SYN).
return {
    [2]  = "Up",
    [34] = "Down",
    [18] = "Left",
    [26] = "Right",
    [10] = "Press",   -- Enter
    [3]  = "Back",
    [25] = "Menu",
    [33] = "Home",
    [11] = "RPgFwd",  -- Next
    [19] = "RPgBack", -- Prev
    [9]  = "LPgFwd",  -- VolDown
    [1]  = "LPgBack", -- VolUp
    -- Power: Input turns "Power" into PowerPress/PowerRelease, which
    -- samsunge60/device.lua maps to no-op handlers (no suspend).
    [150] = "Power",
}
