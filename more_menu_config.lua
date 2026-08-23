--[[
More Menu Config Dialog
========================
Two-list (INACTIVE top / ACTIVE bottom) reorder dialog for the reader's
"more" (…) menu. Built the same way as ShortcutsConfigDialog (tap to select,
Enable/Disable to move between lists, arrows to reorder the active list),
but as a plain vertical list of full-width text rows since the more menu
has no icons.

The INACTIVE list always starts with an "Add item…" row that opens the same
system-action / menu-action editor used by the icon bar's "Custom shortcuts"
(custom_shortcut_manager.openEditDialog). Anything created there is stored in
the reader's shared custom-shortcut pool, so it also becomes selectable from
the reader icon bar's "Configure shortcuts", and vice versa.
--]]

local Blitbuffer       = require("ffi/blitbuffer")
local Button           = require("ui/widget/button")
local CenterContainer  = require("ui/widget/container/centercontainer")
local Device           = require("device")
local Font             = require("ui/font")
local FrameContainer   = require("ui/widget/container/framecontainer")
local Geom             = require("ui/geometry")
local GestureRange     = require("ui/gesturerange")
local HorizontalGroup  = require("ui/widget/horizontalgroup")
local IconWidget       = require("ui/widget/iconwidget")
local InputContainer   = require("ui/widget/container/inputcontainer")
local LineWidget       = require("ui/widget/linewidget")
local MovableContainer = require("ui/widget/container/movablecontainer")
local TextWidget       = require("ui/widget/textwidget")
local TitleBar         = require("ui/widget/titlebar")
local UIManager        = require("ui/uimanager")
local VerticalGroup    = require("ui/widget/verticalgroup")
local Size             = require("ui/size")
local Screen           = Device.screen
local _                = require("gettext")

-- Bundled SVGs (guaranteed present) used for the vertical reorder buttons,
-- since this is a vertical list rather than a horizontal icon bar.
local PLUGIN_DIR = debug.getinfo(1, "S").source:gsub("^@(.*)/[^/]*", "%1")
local ICON_DIR   = PLUGIN_DIR .. "/icons"

local ROW_H  = Screen:scaleBySize(40)
local V_GAP  = Screen:scaleBySize(6)
local MARGIN = Screen:scaleBySize(12)
local BTN_W  = Screen:scaleBySize(96)
local NAV_W  = Screen:scaleBySize(56)

local function vspace(w, h)
    return LineWidget:new{ dimen = Geom:new{ w = w, h = h }, background = Blitbuffer.COLOR_WHITE }
end

local function separator(w, size, color)
    return LineWidget:new{
        dimen      = Geom:new{ w = w, h = Screen:scaleBySize(size or 1) },
        background = color or Blitbuffer.COLOR_DARK_GRAY,
    }
end

local function sectionLabel(txt)
    return TextWidget:new{
        text    = txt,
        face    = Font:getFace("infofont", 11),
        fgcolor = Blitbuffer.COLOR_DARK_GRAY,
    }
end

-- ==========================================================================

local EDIT_BTN_W = Screen:scaleBySize(44)

local MoreMenuConfigDialog = InputContainer:extend{
    enabled_keys  = nil,   -- ordered list of active item keys
    disabled_keys = nil,   -- list of inactive item keys
    item_lookup   = nil,   -- key -> { label = "...", is_custom = true/nil }
    on_save       = nil,   -- function(enabled_keys, disabled_keys)
    on_add        = nil,   -- function(refresh_fn) - open the item creator
    on_edit       = nil,   -- function(key, refresh_fn) - open the item editor (custom items only)
    _sel          = nil,   -- { bar = "enabled"|"disabled", idx = N } or nil
    _movable      = nil,
}

function MoreMenuConfigDialog:_label(key)
    local info = self.item_lookup and self.item_lookup[key]
    return (info and info.label) or key
end

function MoreMenuConfigDialog:_isCustom(key)
    local info = self.item_lookup and self.item_lookup[key]
    return info and info.is_custom
end

function MoreMenuConfigDialog:_buildRow(bar, idx, width)
    local keys = (bar == "enabled") and self.enabled_keys or self.disabled_keys
    local key  = keys[idx]
    local sel  = self._sel and self._sel.bar == bar and self._sel.idx == idx
    local editable = self:_isCustom(key) and self.on_edit

    local main_w = editable and (width - EDIT_BTN_W - Screen:scaleBySize(4)) or width
    local main_btn = Button:new{
        text           = self:_label(key),
        text_font_size = 18,
        text_font_bold = false,
        width          = main_w,
        height         = ROW_H,
        radius         = 0,
        align          = "left",
        padding_h      = Screen:scaleBySize(10),
        bordersize     = sel and Screen:scaleBySize(2) or Screen:scaleBySize(1),
        border_color   = sel and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_LIGHT_GRAY,
        callback       = function()
            if self._sel and self._sel.bar == bar and self._sel.idx == idx then
                self._sel = nil
            else
                self._sel = { bar = bar, idx = idx }
            end
            self:_rebuild()
        end,
    }

    if not editable then
        return main_btn
    end

    local edit_btn = Button:new{
        text           = _("Edit"),
        text_font_size = 15,
        width          = EDIT_BTN_W,
        height         = ROW_H,
        radius         = 0,
        bordersize     = Screen:scaleBySize(1),
        border_color   = Blitbuffer.COLOR_LIGHT_GRAY,
        callback       = function()
            if self.on_edit then
                self.on_edit(key, function() self:_rebuild() end)
            end
        end,
    }

    local hg = HorizontalGroup:new{ align = "center" }
    hg[#hg + 1] = main_btn
    hg[#hg + 1] = vspace(Screen:scaleBySize(4), 1)
    hg[#hg + 1] = edit_btn
    return hg
end

function MoreMenuConfigDialog:_buildList(bar, width)
    local keys = (bar == "enabled") and self.enabled_keys or self.disabled_keys
    local vg = VerticalGroup:new{ align = "left" }

    if bar == "disabled" then
        vg[#vg + 1] = Button:new{
            text           = "+ " .. _("Add item…"),
            text_font_size = 18,
            text_font_bold = true,
            width          = width,
            height         = ROW_H,
            radius         = 0,
            align          = "left",
            padding_h      = Screen:scaleBySize(10),
            bordersize     = Screen:scaleBySize(1),
            border_color   = Blitbuffer.COLOR_LIGHT_GRAY,
            callback       = function()
                if self.on_add then
                    self.on_add(function() self:_rebuild() end)
                end
            end,
        }
        if #keys > 0 then vg[#vg + 1] = vspace(1, V_GAP) end
    end

    if #keys == 0 then
        local msg = (bar == "enabled") and _("No active items") or nil
        if msg then
            vg[#vg + 1] = CenterContainer:new{
                dimen = Geom:new{ w = width, h = ROW_H },
                TextWidget:new{ text = msg, face = Font:getFace("infofont", 14), fgcolor = Blitbuffer.COLOR_DARK_GRAY },
            }
        end
        return vg
    end

    for idx = 1, #keys do
        vg[#vg + 1] = self:_buildRow(bar, idx, width)
        if idx < #keys then vg[#vg + 1] = vspace(1, V_GAP) end
    end

    return vg
end

function MoreMenuConfigDialog:init()
    self.dimen = Screen:getSize()
    local sw = Screen:getWidth()
    local sh = Screen:getHeight()

    local dlg_width   = sw - MARGIN * 2
    local BAR_PADDING = Screen:scaleBySize(8)
    local inner_w     = dlg_width - 2 * BAR_PADDING

    local sel_label
    local sel_is_hint = false
    if self._sel then
        local keys = (self._sel.bar == "enabled") and self.enabled_keys or self.disabled_keys
        sel_label = self:_label(keys[self._sel.idx])
    else
        sel_label   = _("Tap an item to select it")
        sel_is_hint = true
    end

    local sel_text = CenterContainer:new{
        dimen = Geom:new{ w = inner_w / 2, h = Screen:scaleBySize(28) },
        TextWidget:new{
            text    = sel_label,
            face    = Font:getFace("infofont", 14),
            fgcolor = sel_is_hint and Blitbuffer.COLOR_DARK_GRAY or Blitbuffer.COLOR_BLACK,
        },
    }

    local sel_enabled  = self._sel and self._sel.bar == "enabled"
    local sel_disabled = self._sel and self._sel.bar == "disabled"

    local btn_enable = Button:new{
        text       = _("Enable") .. " \xe2\x86\x93",
        enabled    = sel_disabled == true,
        width      = BTN_W,
        bordersize = Size.border.default,
        callback   = function() self:_move("enable") end,
    }
    local btn_disable = Button:new{
        text       = "\xe2\x86\x91 " .. _("Disable"),
        enabled    = sel_enabled == true,
        width      = BTN_W,
        bordersize = Size.border.default,
        callback   = function() self:_move("disable") end,
    }

    local middle_row = HorizontalGroup:new{ align = "center" }
    middle_row[1] = btn_enable
    middle_row[2] = FrameContainer:new{
        bordersize    = 0,
        padding_left  = Screen:scaleBySize(4),
        padding_right = Screen:scaleBySize(4),
        sel_text,
    }
    middle_row[3] = btn_disable

    -- Vertical list, so the reorder buttons use up/down-pointing bundled
    -- icons instead of the left/right chevrons (those made sense for the
    -- icon bar's horizontal layout, not here).
    local function navBtn(icon_file, dir)
        local btn = Button:new{
            icon        = "notice-info", -- placeholder, replaced by icon_file below
            icon_width  = Screen:scaleBySize(20),
            icon_height = Screen:scaleBySize(28),
            enabled     = sel_enabled,
            width       = NAV_W,
            bordersize  = Size.border.default,
            callback    = function() self:_move(dir) end,
        }
        local img = IconWidget:new{ file = icon_file, width = Screen:scaleBySize(20), height = Screen:scaleBySize(28), alpha = true }
        if btn.label_widget then btn.label_widget:free() end
        btn.label_widget = img
        if btn.label_container then btn.label_container[1] = img end
        return btn
    end
    local reorder_row = HorizontalGroup:new{ align = "center" }
    reorder_row[#reorder_row + 1] = navBtn(ICON_DIR .. "/chevrons-up.svg", "first")
    reorder_row[#reorder_row + 1] = vspace(Screen:scaleBySize(6), 1)
    reorder_row[#reorder_row + 1] = navBtn(ICON_DIR .. "/chevron-up.svg", "up")
    reorder_row[#reorder_row + 1] = vspace(Screen:scaleBySize(24), 1)
    reorder_row[#reorder_row + 1] = navBtn(ICON_DIR .. "/chevron-down.svg", "down")
    reorder_row[#reorder_row + 1] = vspace(Screen:scaleBySize(6), 1)
    reorder_row[#reorder_row + 1] = navBtn(ICON_DIR .. "/chevrons-down.svg", "last")

    local function barFrame(bar)
        return FrameContainer:new{
            bordersize = 0,
            padding    = BAR_PADDING,
            width      = dlg_width,
            self:_buildList(bar, inner_w),
        }
    end

    local function padded(w, pad_top, pad_bottom)
        local w_h = w:getSize().h
        return FrameContainer:new{
            bordersize     = 0,
            width          = dlg_width,
            padding_left   = 0,
            padding_right  = 0,
            padding_top    = pad_top or 0,
            padding_bottom = pad_bottom or 0,
            CenterContainer:new{
                dimen = Geom:new{ w = dlg_width, h = w_h },
                w,
            },
        }
    end

    local top_section = padded(sectionLabel(_("INACTIVE")), Screen:scaleBySize(10), Screen:scaleBySize(4))

    local mid_vg = VerticalGroup:new{ align = "center" }
    mid_vg[#mid_vg + 1] = vspace(1, V_GAP)
    mid_vg[#mid_vg + 1] = vspace(1, V_GAP)
    mid_vg[#mid_vg + 1] = middle_row
    mid_vg[#mid_vg + 1] = vspace(1, V_GAP)
    mid_vg[#mid_vg + 1] = vspace(1, V_GAP)
    mid_vg[#mid_vg + 1] = sectionLabel(_("ACTIVE"))
    local mid_section = padded(mid_vg, 0, Screen:scaleBySize(4))

    local bot_vg = VerticalGroup:new{ align = "center" }
    bot_vg[#bot_vg + 1] = vspace(1, V_GAP)
    bot_vg[#bot_vg + 1] = reorder_row
    local bot_section = padded(bot_vg, 0, Screen:scaleBySize(18))

    local title_bar = TitleBar:new{
        width            = dlg_width,
        align            = "left",
        title            = _("Configure more menu"),
        with_bottom_line = true,
        close_callback   = function() self:_close() end,
    }

    local dialog_body = VerticalGroup:new{ align = "left" }
    dialog_body[#dialog_body + 1] = title_bar
    dialog_body[#dialog_body + 1] = top_section
    dialog_body[#dialog_body + 1] = separator(dlg_width)
    dialog_body[#dialog_body + 1] = barFrame("disabled")
    dialog_body[#dialog_body + 1] = separator(dlg_width)
    dialog_body[#dialog_body + 1] = mid_section
    dialog_body[#dialog_body + 1] = separator(dlg_width)
    dialog_body[#dialog_body + 1] = barFrame("enabled")
    dialog_body[#dialog_body + 1] = separator(dlg_width)
    dialog_body[#dialog_body + 1] = bot_section

    local frame = FrameContainer:new{
        bordersize = Size.border.window,
        radius     = Size.radius.window,
        background = Blitbuffer.COLOR_WHITE,
        padding    = 0,
        dialog_body,
    }

    self._movable = MovableContainer:new{ frame }

    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = sw, h = sh },
        self._movable,
    }

    self.ges_events.TapClose = {
        GestureRange:new{ ges = "tap", range = self.dimen },
    }
end

function MoreMenuConfigDialog:_rebuild()
    self:free()
    self:init()
    UIManager:setDirty(self, function()
        return "ui", self._movable and self._movable.dimen
    end)
end

function MoreMenuConfigDialog:_move(action)
    if action == "enable" then
        if not (self._sel and self._sel.bar == "disabled") then return end
        local key = table.remove(self.disabled_keys, self._sel.idx)
        table.insert(self.enabled_keys, key)
        self._sel = { bar = "enabled", idx = #self.enabled_keys }
        self:_rebuild()

    elseif action == "disable" then
        if not (self._sel and self._sel.bar == "enabled") then return end
        local key = table.remove(self.enabled_keys, self._sel.idx)
        table.insert(self.disabled_keys, key)
        self._sel = { bar = "disabled", idx = #self.disabled_keys }
        self:_rebuild()

    else
        if not (self._sel and self._sel.bar == "enabled") then return end
        local n   = #self.enabled_keys
        local sel = self._sel.idx
        local new_pos
        if     action == "up"   then new_pos = sel - 1
        elseif action == "down" then new_pos = sel + 1
        elseif action == "first" then new_pos = 1
        elseif action == "last"  then new_pos = n
        end
        if not new_pos then return end
        new_pos = math.max(1, math.min(n, new_pos))
        if new_pos == sel then return end
        local key = table.remove(self.enabled_keys, sel)
        table.insert(self.enabled_keys, new_pos, key)
        self._sel = { bar = "enabled", idx = new_pos }
        self:_rebuild()
    end
end

function MoreMenuConfigDialog:_close()
    if self.on_save then
        self.on_save(self.enabled_keys, self.disabled_keys)
    end
    UIManager:close(self)
end

function MoreMenuConfigDialog:onClose()
    self:_close()
    return true
end

function MoreMenuConfigDialog:onTapClose(_, ges)
    if self._movable and self._movable.dimen
            and not ges.pos:intersectWith(self._movable.dimen) then
        self:_close()
    end
    return true
end

function MoreMenuConfigDialog:onShow()
    UIManager:setDirty(self, function()
        return "ui", self._movable and self._movable.dimen
    end)
end

function MoreMenuConfigDialog:onCloseWidget()
    UIManager:setDirty(nil, function()
        return "flashui", self._movable and self._movable.dimen
    end)
end

function MoreMenuConfigDialog:paintTo(...)
    InputContainer.paintTo(self, ...)
    if self._movable then
        self.dimen = self._movable.dimen
    end
end

return MoreMenuConfigDialog
