--[[
More Menu ("…")
================
Builds the reader's "more" popup from the user's configured item order (see
toolbar_settings.openMoreMenuConfig / more_menu_config.lua) instead of a
hardcoded list. Each configured key is either one of the built-in actions
below, or a custom shortcut from the reader's shared custom-shortcut pool
(system action, recorded menu action, or patch callback) — anything visible
in the reader icon bar's "Custom shortcuts" is also usable here.

Unlike a normal centered dialog, this renders as a small callout anchored
flush under the KO ReadBar panel (a thick bar marks the seam so it reads as
"attached" to the panel above), sharp corners on top and softly rounded
corners on the bottom, and a pinned "Settings" entry (shaded, right-aligned,
with a thicker rule under it) that's always first and opens the plugin's
settings menu.

Row taps are NOT handled via per-row nested gesture ranges — KOReader's
event dispatch gives this popup's own full-screen tap-to-close handler first
claim on every tap, so a nested per-row GestureRange never actually fires.
Instead, every row's hit-box (in screen coordinates) is recorded once at
build time, and the single top-level tap handler below does its own hit
test against that list.
--]]

local _ = require("gettext")
local Blitbuffer      = require("ffi/blitbuffer")
local ButtonDialog    = require("ui/widget/buttondialog")
local ConfirmBox      = require("ui/widget/confirmbox")
local Device          = require("device")
local Event           = require("ui/event")
local Font            = require("ui/font")
local FrameContainer  = require("ui/widget/container/framecontainer")
local Geom            = require("ui/geometry")
local GestureRange    = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local IconWidget      = require("ui/widget/iconwidget")
local InfoMessage     = require("ui/widget/infomessage")
local InputContainer  = require("ui/widget/container/inputcontainer")
local LineWidget      = require("ui/widget/linewidget")
local PluginLoader    = require("pluginloader")
local RightContainer  = require("ui/widget/container/rightcontainer")
local TextBoxWidget   = require("ui/widget/textboxwidget")
local TextWidget      = require("ui/widget/textwidget")
local UIManager       = require("ui/uimanager")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen          = Device.screen

local ToolbarSettings = require("toolbar_settings")
local Manager         = require("custom_shortcut_manager")

-- Resolved dynamically so this keeps working no matter what the plugin's
-- folder is named on disk.
local PLUGIN_DIR = debug.getinfo(1, "S").source:gsub("^@(.*)/[^/]*", "%1")
local SETTINGS_ICON = PLUGIN_DIR .. "/icons/settings-2.svg"

local M = {}

-- ==========================================================================
-- Small helpers (unchanged behaviour from the previous ButtonDialog build)
-- ==========================================================================

local function notify(text)
    UIManager:show(InfoMessage:new{
        text = text,
        timeout = 2,
    })
end

local function stockSleep()
    UIManager:suspend()
end

local function stockGotoDialog()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    if ok and ReaderUI.instance and ReaderUI.instance.menu then
        for _, module in ipairs(ReaderUI.instance.menu.registered_widgets or {}) do
            if module and module.onShowGotoDialog then
                module:onShowGotoDialog()
                return
            end
        end
    end
    notify(_("Go to page action unavailable"))
end

local function getHardcoverPlugin()
    local ok, plugin = pcall(function()
        return PluginLoader:getPluginInstance("hardcoverapp")
    end)
    if not ok or not plugin or plugin.enabled == false then
        return nil
    end
    return plugin
end

local function openHardcoverMenu()
    local plugin = getHardcoverPlugin()
    if not plugin then
        notify(_("Hardcover unavailable"))
        return
    end

    local subdialog
    local function big_text(text)
        return TextBoxWidget:new{
            text = text,
            face = Font:getFace("ffont"),
            text_font_bold = false,
            width = Screen:scaleBySize(340),
            height = Screen:scaleBySize(44),
            alignment = "left",
        }
    end
    local function hc_item(text, method_name)
        return {
            text_func = function() return text end,
            text = text,
            widget = big_text(text),
            callback = function()
                UIManager:close(subdialog)
                local fn = plugin[method_name]
                if fn then
                    fn(plugin)
                else
                    notify(_("Hardcover action unavailable"))
                end
            end,
            align = "left",
        }
    end

    subdialog = ButtonDialog:new{
        width = Screen:scaleBySize(420),
        title = _("Hardcover"),
        buttons = {
            { hc_item(_("Hardcover: Link book"), "onHardcoverLink") },
            { hc_item(_("Hardcover: Suggest a book"), "onHardcoverSuggestBook") },
            { hc_item(_("Hardcover: Track Progress"), "onHardcoverTrack") },
            { hc_item(_("Hardcover: Update Progress"), "onHardcoverUpdateProgress") },
            { hc_item(_("Hardcover: Stop tracking Progress"), "onHardcoverStopTrack") },
        },
    }
    UIManager:show(subdialog)
end

-- Built-in more-menu actions, keyed the same as shortcuts_data.lua's
-- "more_only"/"more_ok" items. Each returns { label, action } or nil if
-- unavailable right now (e.g. "hardcover" with the plugin not installed).
local BUILTINS = {
    hardcover = function()
        if not getHardcoverPlugin() then return nil end
        return { label = _("Hardcover"), action = openHardcoverMenu }
    end,
    bookmarks = function()
        return { label = _("Bookmarks"), action = function()
            UIManager:broadcastEvent(Event:new("ShowBookmark"))
        end }
    end,
    toc = function()
        return { label = _("Table of contents"), action = function()
            UIManager:broadcastEvent(Event:new("ShowToc"))
        end }
    end,
    goto_page = function()
        return { label = _("Go to page"), action = stockGotoDialog }
    end,
    night_mode = function()
        return { label = _("Dark mode"), action = function()
            UIManager:broadcastEvent(Event:new("ToggleNightMode"))
        end }
    end,
    sleep = function()
        return { label = _("Sleep"), action = function()
            UIManager:show(ConfirmBox:new{
                text = _("Put device to sleep?"),
                ok_text = _("Sleep"),
                ok_callback = stockSleep,
            })
        end }
    end,
}

-- ==========================================================================
-- Popup styling
-- ==========================================================================

local ROW_FONT_SIZE      = 17
local PINNED_FONT_SIZE   = 17
local PAD_LEFT           = Screen:scaleBySize(14)
local PAD_RIGHT          = Screen:scaleBySize(22)
local ROW_V_PAD          = Screen:scaleBySize(11)
local MIN_W              = Screen:scaleBySize(160)
local MAX_W              = Screen:getWidth() - Screen:scaleBySize(24)
local CORNER_R           = Screen:scaleBySize(10)
local BORDER_PX          = Screen:scaleBySize(1.5)
local OUTER_MARGIN       = Screen:scaleBySize(7)
local GAP_BELOW_PANEL    = Screen:scaleBySize(7) -- small buffer so it doesn't
                                                   -- overlap the panel's own
                                                   -- bottom border above
local THICK_SEP          = Screen:scaleBySize(2)
local THIN_SEP           = Screen:scaleBySize(1)

local ROW_ICON_SIZE = Screen:scaleBySize(18)
local ICON_TEXT_GAP = Screen:scaleBySize(8)

local function measureTextWidth(text, size, bold)
    local tmp = TextWidget:new{ text = text, face = Font:getFace("ffont", size), bold = bold or false }
    local w = tmp:getSize().w
    tmp:free()
    return w
end

--- A (non-interactive — see file header) row: optional leading icon + label
-- text, full popup width, optionally shaded and/or right-aligned. Pass
-- compact = true for a shorter row (used for the pinned "Settings" row).
local function buildRow(text, font_size, bold, width, icon_file, align_right, shaded, compact)
    local txt = TextWidget:new{
        text = text,
        face = Font:getFace("ffont", font_size),
        bold = bold or false,
        fgcolor = Blitbuffer.COLOR_BLACK,
    }
    local v_pad     = compact and Screen:scaleBySize(4) or ROW_V_PAD
    local min_extra = compact and Screen:scaleBySize(10) or Screen:scaleBySize(20)
    local row_h = math.max(ROW_FONT_SIZE + min_extra, txt:getSize().h + v_pad)

    local img
    local combined_w = txt:getSize().w
    if icon_file then
        img = IconWidget:new{ file = icon_file, width = ROW_ICON_SIZE, height = ROW_ICON_SIZE, alpha = true }
        combined_w = combined_w + ROW_ICON_SIZE + ICON_TEXT_GAP
    end

    local start_x = align_right
        and math.max(PAD_LEFT, width - PAD_RIGHT - combined_w)
        or  PAD_LEFT

    local content = WidgetContainer:new{
        dimen = Geom:new{ w = width, h = row_h },
    }
    content.getSize = function(self) return self.dimen end
    content.paintTo = function(_self, bb, x, y)
        if shaded then
            -- `width` is already the border-inset content width (see
            -- M.show), so this fill can never poke past the box's border.
            bb:paintRect(x, y, width, row_h, Blitbuffer.COLOR_LIGHT_GRAY)
        end
        local cur_x = start_x
        if img then
            local iy = y + math.floor((row_h - ROW_ICON_SIZE) / 2)
            img:paintTo(bb, x + cur_x, iy)
            cur_x = cur_x + ROW_ICON_SIZE + ICON_TEXT_GAP
        end
        local ty = y + math.floor((row_h - txt:getSize().h) / 2)
        txt:paintTo(bb, x + cur_x, ty)
    end
    return content, row_h
end

--- Draws the box: sharp top corners, softly rounded bottom corners
-- (FrameContainer's uniform radius is left alone; only the top gets
-- squared off). No connecting bar/notch of any kind — kept deliberately
-- simple per feedback.
local function buildCornerFix(frame, frame_w)
    local total_h = frame:getSize().h
    local widget = WidgetContainer:new{
        dimen = Geom:new{ w = frame_w, h = total_h },
    }
    widget.getSize = function(self) return self.dimen end
    widget.paintTo = function(_self, bb, x, y)
        frame:paintTo(bb, x, y)
        -- Square off the top two corners. The top row (pinned "Settings")
        -- is always shaded light grey, so erase with that same colour
        -- rather than white — otherwise squaring off leaves a white notch
        -- cut into the grey shading.
        bb:paintRect(x, y, CORNER_R, CORNER_R, Blitbuffer.COLOR_LIGHT_GRAY)
        bb:paintRect(x + frame_w - CORNER_R, y, CORNER_R, CORNER_R, Blitbuffer.COLOR_LIGHT_GRAY)
        bb:paintRect(x, y, frame_w, BORDER_PX, Blitbuffer.COLOR_BLACK)
        bb:paintRect(x, y, BORDER_PX, CORNER_R, Blitbuffer.COLOR_BLACK)
        bb:paintRect(x + frame_w - BORDER_PX, y, BORDER_PX, CORNER_R, Blitbuffer.COLOR_BLACK)
    end
    return widget, total_h
end

-- ==========================================================================
-- Popup widget
-- ==========================================================================

local MorePopup = InputContainer:extend{
    is_always_active = true,
}

--- Single top-level tap handler for the whole popup. This is the only
-- gesture handler in the entire widget tree (see file header for why) — it
-- both closes the popup on an outside tap AND does its own hit-test against
-- the recorded row list for taps that land inside the bubble.
function MorePopup:onTapClose(_gesture, ges)
    if self._bubble_dimen and ges.pos:intersectWith(self._bubble_dimen) then
        local rel_y = ges.pos.y - (self._rows_top_y or 0)
        if rel_y >= 0 and self._hit_rows then
            for _, r in ipairs(self._hit_rows) do
                if rel_y >= r.y0 and rel_y < r.y1 then
                    r.action()
                    return true
                end
            end
        end
        return true
    end
    self:_close()
    return true
end

function MorePopup:_close()
    UIManager:close(self)
end

function MorePopup:onClose()
    self:_close()
    return true
end

function MorePopup:onShow()
    UIManager:setDirty(self, "ui")
end

function MorePopup:onCloseWidget()
    UIManager:setDirty(nil, "ui")
end

-- ==========================================================================
-- Public API
-- ==========================================================================

--- Show the more-menu popup.
-- @param menu       The live reader TouchMenu (used to execute recorded
--                    "menu action" custom shortcuts and to close the home
--                    panel for system actions, same as the icon bar).
-- @param panel_h    Height (px) of the KO ReadBar panel above, so the popup
--                    can anchor itself just below it. Falls back to a
--                    reasonable default if not supplied.
function M.show(menu, panel_h, browsing)
    panel_h = panel_h or Screen:scaleBySize(110)

    local popup
    local function runAndClose(action)
        return function()
            if popup then popup:_close() end
            if menu and menu.close_callback then menu.close_callback() end
            if action then action() end
        end
    end

    -- Row definitions -------------------------------------------------
    local rows = {}
    rows[#rows + 1] = {
        label       = _("Settings"),
        pinned      = true,
        icon        = SETTINGS_ICON,
        align_right = true,
        shaded      = true,
        action      = function()
            if _G.__koreadbar_open_settings then
                _G.__koreadbar_open_settings(browsing)
            end
        end,
    }

    local cfg = ToolbarSettings.readConfig("more", ToolbarSettings.moreMenuOptions())
    local book_actions = { bookmarks = true, toc = true, goto_page = true, hardcover = true }
    for key in (cfg.items or ""):gmatch("([^,]+)") do
        local builtin = BUILTINS[key]
        if browsing and book_actions[key] then
            -- A reader may still be parked behind Bookshelf; don't act on it.
        elseif builtin then
            local built = builtin()
            if built then
                rows[#rows + 1] = { label = built.label, action = built.action }
            end
        else
            local shortcut = Manager.find(key, "reader")
            if shortcut and not (browsing and Manager.isReaderOnly(shortcut, "reader")) then
                local label = (shortcut.name and shortcut.name ~= "") and shortcut.name or _("Custom shortcut")
                rows[#rows + 1] = { label = label, action = function()
                    Manager.execute(shortcut, menu)
                end }
            end
        end
    end

    if #rows == 1 then
        rows[#rows + 1] = {
            label  = _("Nothing here yet — add items via Configure KO ReadBar."),
            action = function() end,
        }
    end

    -- Dynamic width: as wide as the longest row needs, clamped -------
    local content_w = 0
    for _, row in ipairs(rows) do
        local size = row.pinned and PINNED_FONT_SIZE or ROW_FONT_SIZE
        local w = measureTextWidth(row.label, size, true) -- bold everywhere
        if row.icon then w = w + ROW_ICON_SIZE + ICON_TEXT_GAP end
        content_w = math.max(content_w, w)
    end
    local popup_w = math.max(MIN_W, math.min(MAX_W, content_w + PAD_LEFT + PAD_RIGHT))

    -- Rows/separators are built at this inset width, never the raw popup_w
    -- — this guarantees the grey shading and separator lines can never
    -- paint past the box's own border, regardless of exactly how
    -- FrameContainer allocates its border relative to its declared width.
    local inner_w = popup_w - 2 * BORDER_PX

    -- Build rows + separators, recording each row's hit-box (relative to
    -- the top of the frame's content) as we go -----------------------
    local vg = VerticalGroup:new{ align = "left" }
    local hit_rows = {}
    local cum_y = 0
    for i, row in ipairs(rows) do
        local widget, row_h = buildRow(
            row.label,
            row.pinned and PINNED_FONT_SIZE or ROW_FONT_SIZE,
            true, -- bold everywhere, matching the "Settings" row's weight
            inner_w,
            row.icon,
            row.align_right,
            row.shaded,
            row.pinned -- compact height
        )
        vg[#vg + 1] = widget
        hit_rows[#hit_rows + 1] = { y0 = cum_y, y1 = cum_y + row_h, action = runAndClose(row.action) }
        cum_y = cum_y + row_h
        if i < #rows then
            local sep_h = row.pinned and THICK_SEP or THIN_SEP
            local sep_color = row.pinned and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_LIGHT_GRAY
            vg[#vg + 1] = LineWidget:new{
                dimen      = Geom:new{ w = inner_w, h = sep_h },
                background = sep_color,
            }
            cum_y = cum_y + sep_h
        end
    end

    local frame = FrameContainer:new{
        bordersize = BORDER_PX,
        radius     = CORNER_R, -- rounds all 4 corners; the overlay below then
                                -- squares off the top two so only the bottom
                                -- stays rounded, per the requested look.
        padding    = 0,
        background = Blitbuffer.COLOR_WHITE,
        width      = popup_w,
        vg,
    }

    local bubble, bubble_h = buildCornerFix(frame, popup_w)

    local positioned = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = panel_h + GAP_BELOW_PANEL },
        RightContainer:new{
            dimen = Geom:new{ w = Screen:getWidth(), h = bubble_h },
            HorizontalGroup:new{
                bubble,
                HorizontalSpan:new{ width = OUTER_MARGIN },
            },
        },
    }

    popup = MorePopup:new{
        dimen = Screen:getSize(),
        positioned,
    }
    popup._bubble_dimen = Geom:new{
        x = Screen:getWidth() - OUTER_MARGIN - popup_w,
        y = panel_h + GAP_BELOW_PANEL,
        w = popup_w,
        h = bubble_h,
    }
    -- Rows start right at the top of the box (no bar/notch anymore).
    popup._rows_top_y = panel_h + GAP_BELOW_PANEL
    popup._hit_rows = hit_rows
    popup.ges_events = {
        TapClose = { GestureRange:new{ ges = "tap", range = popup.dimen } },
    }

    UIManager:show(popup)
end

return M
