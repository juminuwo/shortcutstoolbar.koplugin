local M = {}

function M.install()
    local ReaderMenu = require("apps/reader/modules/readermenu")
    local Device = require("device")
    if ReaderMenu._koink_topedge_patch_applied then return end

    ReaderMenu.initGesListener = function(self)
        if not Device:isTouchDevice() then return end
        self.ui:registerTouchZones({
            {
                id = "readermenu_tap",
                ges = "tap",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "tap_forward", "tap_backward" },
                handler = function(ges) return self:onTapShowMenu(ges) end,
            },
            {
                id = "readermenu_ext_tap",
                ges = "tap",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "readermenu_tap" },
                handler = function(ges) return self:onTapShowMenu(ges) end,
            },
            {
                id = "readermenu_swipe",
                ges = "swipe",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "rolling_swipe", "paging_swipe" },
                handler = function(ges) return self:onSwipeShowMenu(ges) end,
            },
            {
                id = "readermenu_ext_swipe",
                ges = "swipe",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "readermenu_swipe" },
                handler = function(ges) return self:onSwipeShowMenu(ges) end,
            },
            {
                id = "readermenu_pan",
                ges = "pan",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "rolling_pan", "paging_pan" },
                handler = function(ges) return self:onSwipeShowMenu(ges) end,
            },
            {
                id = "readermenu_ext_pan",
                ges = "pan",
                screen_zone = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1/8 },
                overrides = { "readermenu_pan" },
                handler = function(ges) return self:onSwipeShowMenu(ges) end,
            },
        })
    end
    ReaderMenu.onReaderReady = ReaderMenu.initGesListener
    ReaderMenu._koink_topedge_patch_applied = true
end

return M
