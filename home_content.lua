--[[
Home Content
============
Builds the reader-menu "home" area shown when no tab is selected:
  • Top row   – book info panel (left) and time/battery (right)
  • Bottom row – "Back to library" button (left) and shortcuts icons (right)

Exports:
    M.createHomeContent(menu, config)
    M.createShortcutsBar(menu, config, reset_fn, reserved_left)
--]]

local BD       = require("ui/bidi")
local Device   = require("device")
local Event    = require("ui/event")
local Font     = require("ui/font")
local Geom     = require("ui/geometry")
local PluginLoader = require("pluginloader")
local Size     = require("ui/size")
local UIManager = require("ui/uimanager")
local logger   = require("logger")
local Blitbuffer = require("ffi/blitbuffer")
local Screen   = Device.screen
local datetime = require("datetime")
local _        = require("gettext")

local createBookInfoPanel = require("book_info_panel")
local packIntoRows        = require("shared_layout")
local IconWidget          = require("ui/widget/iconwidget")
local Manager             = require("custom_shortcut_manager")
local MoreMenu            = require("more_menu")

local SHORTCUT_DATA = require("shortcuts_data")

-- Resolved dynamically so this keeps working no matter what the plugin's
-- folder is named on disk (avoids a hardcoded "plugins/<folder>.koplugin/...").
local PLUGIN_DIR = debug.getinfo(1, "S").source:gsub("^@(.*)/[^/]*", "%1")

-- Keyed lookup: ITEM_BY_KEY["font"] → shortcuts_data entry for fast access.
local ITEM_BY_KEY = {}
for _, item in ipairs(SHORTCUT_DATA) do ITEM_BY_KEY[item.key] = item end

local Button          = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local ConfirmBox      = require("ui/widget/confirmbox")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local IconButton      = require("ui/widget/iconbutton")
local InfoMessage     = require("ui/widget/infomessage")
local LeftContainer   = require("ui/widget/container/leftcontainer")
local NetworkMgr      = require("ui/network/manager")
local OverlapGroup    = require("ui/widget/overlapgroup")
local RightContainer  = require("ui/widget/container/rightcontainer")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")

-- ==========================================================================
-- Chevron Widget
-- ==========================================================================

local ChevronWidget = Button:extend{
    text = "                    ", 
    face = Font:getFace("ffont"),
    text_font_bold = true,
    text_font_size = 28,
    bordersize = 0,
    padding_h = Screen:scaleBySize(10),
    padding_v = 0,
    
    _doFeedbackHighlight = function() end,
    _undoFeedbackHighlight = function() end,
}

function ChevronWidget:paintTo(bb, x, y)
    Button.paintTo(self, bb, x, y)
    
    local w = self:getSize().w
    local h = self:getSize().h
    local cw = Screen:scaleBySize(90)
    local ch = Screen:scaleBySize(10)
    
    local top_margin = Size.padding.fullscreen
    
    local cx = x + math.floor((w - cw) / 2)
    local cy = y + top_margin
    
    local mid_x = math.floor(cw / 2)
    local top_y = 1
    local bottom_y = ch - 4
    local left_x = math.floor(cw * 0.22)
    local right_x = math.floor(cw * 0.78)
    local s = Screen:scaleBySize(1.5)

    local function draw_segment(x1, y1, x2, y2)
        local dx = x2 - x1
        local dy = y2 - y1
        local steps = math.max(math.abs(dx), math.abs(dy))
        if steps < 1 then
            bb:paintRect(cx + x1, cy + y1, s, s, Blitbuffer.COLOR_BLACK)
            return
        end
        for i = 0, steps do
            local px = math.floor(x1 + dx * i / steps)
            local py = math.floor(y1 + dy * i / steps)
            bb:paintRect(cx + px, cy + py, s, s, Blitbuffer.COLOR_BLACK)
        end
    end

    draw_segment(left_x, top_y, mid_x, bottom_y)
    draw_segment(mid_x, bottom_y, right_x, top_y)
end

-- ==========================================================================
-- Helpers
-- ==========================================================================

local function getTimeText()
    return BD.wrap(datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock")))
end

local function getBatteryText()
    if not Device:hasBattery() then return "" end
    local powerd    = Device:getPowerDevice()
    local lvl       = powerd:getCapacity()
    
    -- Removed the charging symbol per user request
    -- We just grab the text for the level.
    local text      = BD.wrap(lvl .. "%")
    
    if Device:hasAuxBattery() and powerd:isAuxBatteryConnected() then
        local aux_lvl    = powerd:getAuxCapacity()
        text = text .. " " .. BD.wrap("+") .. BD.wrap(aux_lvl .. "%")
    end
    return text
end

local function createTimeButton(padding_h)
    return Button:new{
        text           = getTimeText(),
        face           = Font:getFace("ffont"),
        text_font_bold = false,
        text_font_size = 16, -- TWEAK THIS: Change to 14 for smaller or 18 for slightly larger
        padding_h      = padding_h,
        bordersize     = 0,
        callback       = function()
            UIManager:show(InfoMessage:new{
                text = datetime.secondsToDateTime(nil, nil, true),
            })
        end,
    }
end

local function createBatteryButton(padding_h)
    return Button:new{
        text           = getBatteryText(),
        face           = Font:getFace("ffont"),
        text_font_bold = false,
        text_font_size = 16, -- TWEAK THIS: Make sure to match the size you chose for time above!
        padding_h      = padding_h,
        bordersize     = 0,
        callback       = function()
            UIManager:broadcastEvent(Event:new("ShowBatteryStatistics"))
        end,
    }
end

local function createSplitRow(total_w, h, left_widget, right_widget)
    local row = OverlapGroup:new{ dimen = Geom:new{ w = total_w, h = h } }
    if left_widget then
        table.insert(row, LeftContainer:new{
            dimen = Geom:new{ w = total_w, h = h },
            left_widget,
        })
    end
    if right_widget then
        table.insert(row, RightContainer:new{
            dimen = Geom:new{ w = total_w, h = h },
            right_widget,
        })
    end
    return row
end

local function drillDownToItem(menu, matcher)
    if not menu.item_table then return false end

    local found
    for _, item in ipairs(menu.item_table) do
        if type(matcher) == "string" then
            if item.menu_item_id == matcher then
                found = item; break
            end
        elseif type(matcher) == "function" then
            if matcher(item) then
                found = item; break
            end
        end
    end
    if not found then return false end

    local sub_table = found.sub_item_table
        or (found.sub_item_table_func and found.sub_item_table_func())
    if not sub_table then return false end

    if not menu.item_table_stack then menu.item_table_stack = {} end
    table.insert(menu.item_table_stack, {
        item_table = menu.item_table,
        last_page  = menu.page or 1,
        title      = menu.input_title and menu.input_title:getText() or "",
    })

    menu.item_table = sub_table
    menu.cur_item   = nil
    menu.page       = 1

    local target_id = sub_table.open_on_menu_item_id_func
        and sub_table.open_on_menu_item_id_func()
    menu:updateItems(nil, target_id)
    return true
end

-- ==========================================================================
-- Shortcut definitions
-- ==========================================================================

local createHomeContent
local M = {}
local toolbar_widget -- Reference used for anchoring the more menu

local function buildShortcutDefs(menu, config, on_refresh)
    local defs = {
        font = {
            callback = function()
                if menu.tab_item_table then
                    local found = false
                    for i, tab in ipairs(menu.tab_item_table) do
                        if tab.icon == "appbar.typeset" or tab.menu_item_id == "typeset" then
                            menu:switchMenuTab(i)
                            found = true
                            break
                        end
                    end
                    if not found and #menu.tab_item_table >= 2 then
                        menu:switchMenuTab(2)
                    end
                end
                local ok = drillDownToItem(menu, "change_font")
                if not ok then
                    drillDownToItem(menu, function(item)
                        local text = item.text or (item.text_func and item.text_func())
                        return type(text) == "string"
                            and (text:find(_("Font")) or text:find(_("font")))
                    end)
                end
                local ReaderUI = require("apps/reader/readerui")
                local ui = ReaderUI.instance
                if ui and ui.document then
                    local config_module = ui.config
                    if config_module and config_module.options then
                        for i, panel in ipairs(config_module.options) do
                            if panel.icon == "appbar.textsize" then
                                config_module.last_panel_index = i
                                break
                            end
                        end
                    end
                    UIManager:broadcastEvent(Event:new("ShowConfigMenu"))
                end
            end,
        },
        frontlight = { callback = function() UIManager:broadcastEvent(Event:new("ShowFlDialog")) end },
        wifi = {
            icon     = NetworkMgr:isWifiOn() and "wifi" or "wifi.open.0",
            callback = function(btn)
                UIManager:broadcastEvent(Event:new("ToggleWifi"))
                btn:setIcon(btn.icon == "wifi" and "wifi.open.0" or "wifi")
                UIManager:setDirty(btn, "ui")
            end,
        },
        bookmarks = { callback = function() UIManager:broadcastEvent(Event:new("ShowBookmark")) end },
        toc = { callback = function() UIManager:broadcastEvent(Event:new("ShowToc")) end },
        search = {
            callback = function()
                if menu and menu.close_callback then menu.close_callback() end
                UIManager:broadcastEvent(Event:new("ShowFulltextSearchInput"))
            end,
        },
        skim = {
            callback = function()
                if menu and menu.close_callback then menu.close_callback() end
                UIManager:broadcastEvent(Event:new("ShowSkimtoDialog"))
            end,
        },
        page_browser = { callback = function() UIManager:broadcastEvent(Event:new("ShowPageBrowser")) end },
        book_status = { callback = function() UIManager:broadcastEvent(Event:new("ShowBookStatus")) end },
        night_mode = { callback = function() UIManager:broadcastEvent(Event:new("ToggleNightMode")) end },
        cloud_storage = {
            callback = function()
                local ok, FileManager = pcall(require, "apps/filemanager/filemanager")
                if ok and FileManager.instance and not FileManager.instance.tearing_down and FileManager.instance.menu then
                    FileManager.instance.menu:onShowCloudStorage()
                end
            end,
        },
        opds = {
            callback = function()
                local ok, FileManager = pcall(require, "apps/filemanager/filemanager")
                local opds = PluginLoader:getPluginInstance("opds")
                if ok and FileManager.instance and not FileManager.instance.tearing_down and opds then
                    opds:onShowOPDSCatalog()
                end
            end,
        },
        calendar_stats = { callback = function() UIManager:broadcastEvent(Event:new("ShowCalendarView")) end },
        restart = {
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text        = _("Restart KOReader?"),
                    ok_text     = _("Restart"),
                    ok_callback = function() UIManager:restartKOReader() end,
                })
            end,
        },
        
        -- INJECT KOINK MENU LOGIC HERE
        koink_menu = {
            icon = "koink", -- Assumes you have an icon for it or it will fallback to label
            callback = function()
                local ok, Pencil = pcall(require, "plugins/koink.koplugin/main")
                if not ok or not Pencil then
                    UIManager:show(InfoMessage:new{
                        text = _("KoInk module could not be loaded."),
                        timeout = 3,
                    })
                    return
                end
            
                local target = nil
                local ReaderUI = require("apps/reader/readerui")
            
                if ReaderUI and ReaderUI.instance then
                    if ReaderUI.instance.koink then
                        target = ReaderUI.instance.koink
                    elseif ReaderUI.instance.ui and ReaderUI.instance.ui.koink then
                        target = ReaderUI.instance.ui.koink
                    end
                end
            
                if not target and Pencil.showToolPicker then
                    target = Pencil
                    if not target.ui and ReaderUI and ReaderUI.instance then
                        target.ui = ReaderUI.instance
                    end
                end
            
                if target and target.showToolPicker then
                    target:showToolPicker()
                else
                    UIManager:show(InfoMessage:new{
                        text = _("KoInk unavailable."),
                        timeout = 3,
                    })
                end
            end,
            get_label = function() return "KoInk Menu" end,
        }
    }

    local view = config and config.view or "reader"
    for _i, sc in ipairs(Manager.loadAll(view)) do
        local key = sc.key 
        defs[key] = {
            callback = function() Manager.execute(Manager.find(key, view) or sc, menu) end,
            hold_callback = function() Manager.openEditDialog(Manager.find(key, view) or sc, menu, on_refresh, view) end,
            get_label = function()
                local s = Manager.find(key, view) or sc
                return Manager.hasAction(s) and Manager.getActionDescription(s) or _("Not assigned")
            end,
        }
    end

    return defs
end

-- ==========================================================================
-- Shortcuts bar
-- ==========================================================================

local function createShortcutsBar(menu, config, reset_fn, reserved_left)
    local icon_size = Screen:scaleBySize(config.icon_size)
    local padding_h = Screen:scaleBySize(config.spacing)

    local function on_refresh()
        if reset_fn then reset_fn(menu, config) end
    end

    local shortcut_defs = buildShortcutDefs(menu, config, on_refresh)
    local h_margin      = Size.padding.fullscreen
    local avail_w       = menu.width - 2 * h_margin - (reserved_left or 0)

    local item_lookup = ITEM_BY_KEY
    local custom_items = Manager.getShortcutDataItems(config and config.view or "reader")
    if #custom_items > 0 then
        item_lookup = setmetatable({}, { __index = ITEM_BY_KEY })
        for _i, ci in ipairs(custom_items) do
            item_lookup[ci.key] = ci
        end
    end

    local items = {}
    local item_string = config.items or ""
    local kstored = G_reader_settings:readSetting("koinkmenubar_reader") or {}
    if config.view ~= "fb" and kstored.show_more_button ~= false and not item_string:find("koink_more", 1, true) then
        item_string = item_string .. (item_string ~= "" and "," or "") .. "koink_more"
    end
    for token in string.gmatch(item_string, "([^,]+)") do
        local key = token:match("^%s*(.-)%s*$")
        if key == "spacer" or key == "spacer2" then
            table.insert(items, { is_spacer = true })
        elseif key == "time" then
            table.insert(items, { widget = createTimeButton(padding_h) })
        elseif key == "battery" then
            table.insert(items, { widget = createBatteryButton(padding_h) })
        elseif key == "koink_more" then
            local more_btn
            more_btn = IconButton:new{
                icon          = "notice-info", -- placeholder, replaced by icon_file below
                width         = icon_size,
                height        = icon_size,
                padding_top   = Screen:scaleBySize(2),
                padding_left  = math.max(padding_h, Screen:scaleBySize(18)),
                padding_right = math.max(padding_h, Screen:scaleBySize(18)),
                callback      = function()
                    -- more_menu.lua now builds and positions its own
                    -- anchored popup (triangle pointer, sharp/round
                    -- corners, etc.) — just tell it how tall the panel
                    -- above it is so it can sit right under it.
                    local panel_h = toolbar_widget and toolbar_widget:getSize().h or Screen:scaleBySize(110)
                    MoreMenu.show(menu, panel_h)
                end,
            }
            local more_img = IconWidget:new{ file = PLUGIN_DIR .. "/icons/ellipsis.svg", width = icon_size, height = icon_size, alpha = true }
            more_btn.image               = more_img
            more_btn.horizontal_group[2] = more_img
            more_btn:update()
            table.insert(items, { widget = more_btn })
        else
            local def = shortcut_defs[key]
            if def then
                local data         = item_lookup[key]
                local initial_icon = def.icon or (data and data.icon)
                local label        = data and data.label or key
                local btn
                local hold_label_fn = def.get_label
                btn = IconButton:new{
                    icon          = initial_icon,
                    width         = icon_size,
                    height        = icon_size,
                    padding_top   = Screen:scaleBySize(2),
                    padding_left  = padding_h,
                    padding_right = padding_h,
                    callback      = function() def.callback(btn) end,
                    hold_callback = def.hold_callback or function()
                        UIManager:show(InfoMessage:new{
                            text    = hold_label_fn and hold_label_fn() or label,
                            timeout = 1,
                        })
                    end,
                }
                local icon_file = data and data.icon_file
                if icon_file then
                    local this_icon_size = icon_size
                    if data.icon_size_delta then
                        this_icon_size = icon_size + Screen:scaleBySize(data.icon_size_delta)
                    end
                    local img = IconWidget:new{ file = icon_file, width = this_icon_size, height = this_icon_size, alpha = true }
                    btn.image               = img
                    btn.horizontal_group[2] = img
                    btn:update()
                end
                table.insert(items, { widget = btn })
            end
        end
    end

    for _, item in ipairs(items) do
        if not item.is_spacer then
            item.width = item.widget:getSize().w
        end
    end

    local rows = packIntoRows(items, avail_w, 0)

    -- Slightly asymmetric: a touch of breathing room above the icons, but
    -- less below so the row sits closer to the bottom edge of the panel.
    local v_pad_top = Screen:scaleBySize(6)
    local v_pad_bot = Screen:scaleBySize(2)
    local row_gap = Screen:scaleBySize(4)
    local vg = VerticalGroup:new{ align = config.align or "right", is_shortcuts_bar = true }
    table.insert(vg, VerticalSpan:new{ width = v_pad_top })
    for ri, row in ipairs(rows) do
        local fixed_w, spacer_cnt = 0, 0
        for _, item in ipairs(row) do
            if item.is_spacer then spacer_cnt = spacer_cnt + 1
            else fixed_w = fixed_w + item.width end
        end
        local spacer_w = spacer_cnt > 0
            and math.max(Size.padding.default, (avail_w - fixed_w) / spacer_cnt)
            or  Size.padding.default

        local hg = HorizontalGroup:new{ align = "center" }
        table.insert(hg, HorizontalSpan:new{ width = h_margin })
        for _, item in ipairs(row) do
            table.insert(hg, item.is_spacer
                and HorizontalSpan:new{ width = spacer_w }
                or  item.widget)
        end
        table.insert(hg, HorizontalSpan:new{ width = h_margin })

        local row_widget = hg
        if config.align == "center" then
            row_widget = CenterContainer:new{
                dimen = Geom:new{ w = menu.width, h = hg:getSize().h },
                hg,
            }
        end

        table.insert(vg, row_widget)
        if ri < #rows then
            table.insert(vg, VerticalSpan:new{ width = row_gap })
        end
    end
    table.insert(vg, VerticalSpan:new{ width = v_pad_bot })
    return vg
end

-- ==========================================================================
-- Home content (top + bottom rows combined)
-- ==========================================================================

createHomeContent = function(menu, config, reset_fn)
    local total_w = menu.width
    local top_margin = Size.padding.fullscreen

    -- LOGIC FIX: Check global and local config for the "hide book info" setting
    local kstored = G_reader_settings:readSetting("koinkmenubar_reader") or {}
    local is_hidden = config.hide_book_info or config.hide_book_info_by_default or kstored.hide_book_info or kstored.hide_book_info_by_default
    
    local should_show_book = config.show_book_info
    if should_show_book == nil then should_show_book = true end
    if is_hidden then should_show_book = false end

    local top_left, top_right
    if config.show_time_and_battery then
        local padding_h = Screen:scaleBySize(config.spacing)
        top_left = HorizontalGroup:new{
            align = "center",
            -- Place WiFi button exactly where you asked
            IconButton:new{
                icon       = NetworkMgr:isWifiOn() and "wifi" or "wifi.open.0",
                width      = Screen:scaleBySize(18),
                height     = Screen:scaleBySize(18),
                padding    = 0,
                bordersize = 0,
                callback   = function(btn)
                    UIManager:broadcastEvent(Event:new("ToggleWifi"))
                    btn:setIcon(btn.icon == "wifi" and "wifi.open.0" or "wifi")
                    UIManager:setDirty(btn, "ui")
                end,
            },
            HorizontalSpan:new{ width = Screen:scaleBySize(8) },
            createBatteryButton(0), -- remove horizontal padding since we space manually
            HorizontalSpan:new{ width = Size.padding.fullscreen },
        }
        -- We place the time on the left just to match original format structure (or move to top_right if desired)
        top_right = HorizontalGroup:new{
            align = "center",
            HorizontalSpan:new{ width = Size.padding.fullscreen },
            createTimeButton(padding_h),
        }
    end

    local book_panel
    if should_show_book then
        -- Passed down so the panel can ask us to rebuild the whole home
        -- content (a real rebuild, including a fresh cover fetch) once the
        -- native book-status screen it opens is closed — see the comment
        -- in book_info_panel.lua for why a plain repaint isn't enough.
        local function onStatusClosed()
            if reset_fn and not menu.destroyed then
                pcall(reset_fn, menu, config)
            end
            -- Belt-and-braces: also force one guaranteed full-colour flash
            -- refresh (the same refresh type the original plugin uses
            -- elsewhere to force a clean repaint — see custom_shortcut_
            -- picker.lua upstream), in case a plain "ui"-mode repaint isn't
            -- enough to show freshly-fetched colour data on this panel.
            pcall(function() UIManager:setDirty("all", "flashui") end)
        end
        local ok, panel = pcall(createBookInfoPanel, math.floor(total_w * 0.88), onStatusClosed)
        if ok then 
            book_panel = panel 
            
            -- Single Pixel Hardware Paint Interceptor for Cover Border
            local function addBorderToCover(w)
                if type(w) ~= "table" then return end
                
                if (w.image or w.is_cover or (w.file and not w.text)) and w.paintTo then
                    w.bordersize = 1
                    local old_paintTo = w.paintTo
                    w.paintTo = function(self, bb, x, y)
                        if old_paintTo then old_paintTo(self, bb, x, y) end
                        
                        local bw = self:getSize().w
                        local bh = self:getSize().h
                        local thick = 1
                        
                        bb:paintRect(x, y, bw, thick, Blitbuffer.COLOR_BLACK)
                        bb:paintRect(x, y + bh - thick, bw, thick, Blitbuffer.COLOR_BLACK)
                        bb:paintRect(x, y, thick, bh, Blitbuffer.COLOR_BLACK)
                        bb:paintRect(x + bw - thick, y, thick, bh, Blitbuffer.COLOR_BLACK)
                    end
                    return true
                end
                
                for k, child in pairs(w) do
                    if type(k) == "number" and type(child) == "table" then
                        if addBorderToCover(child) then return true end
                    end
                end
            end
            addBorderToCover(book_panel)
        end
    end

    local top_row
    if book_panel or top_right then
        local bp_pad = Screen:scaleBySize(45)
        
        -- Automatically compacts vertically if book_panel is nil
        local top_h = math.max(
            top_right  and (top_right:getSize().h + top_margin) or 0,
            book_panel and (book_panel:getSize().h + bp_pad) or 0,
            Screen:scaleBySize(20) + top_margin
        )
        top_row = OverlapGroup:new{ dimen = Geom:new{ w = total_w, h = top_h } }

        if book_panel then
            table.insert(top_row, LeftContainer:new{
                dimen = Geom:new{ w = total_w, h = top_h },
                VerticalGroup:new{ VerticalSpan:new{ width = bp_pad }, book_panel }
            })
        end

        if top_left then
            local tl_h = top_left:getSize().h
            -- Actually place top_left to the RIGHT
            table.insert(top_row, RightContainer:new{
                dimen = Geom:new{ w = total_w, h = top_h },
                VerticalGroup:new{
                    align = "right",
                    VerticalSpan:new{ width = top_margin },
                    top_left,
                    VerticalSpan:new{ width = math.max(0, top_h - tl_h - top_margin) },
                },
            })
        end

        if top_right then
            local tr_h = top_right:getSize().h
            -- Actually place top_right to the LEFT (it has the time)
            table.insert(top_row, LeftContainer:new{
                dimen = Geom:new{ w = total_w, h = top_h },
                VerticalGroup:new{
                    align = "left",
                    VerticalSpan:new{ width = top_margin },
                    top_right,
                    VerticalSpan:new{ width = math.max(0, top_h - tr_h - top_margin) },
                },
            })
        end

        local chevron = ChevronWidget:new{
            callback = function()
                if menu.item_group then
                    menu.item_group:clear()
                    table.insert(menu.item_group, menu.bar)
                    -- switchMenuTab(1) hands off to stock KOReader's own tab
                    -- rendering (e.g. readertoc.lua's menu-item text_func),
                    -- which can throw if the document isn't in a state it
                    -- expects. Guard it so that fails gracefully instead of
                    -- crashing the whole app.
                    local ok, err = pcall(function() menu:switchMenuTab(1) end)
                    if not ok then
                        UIManager:show(InfoMessage:new{
                            text    = _("Couldn't open the menu right now."),
                            timeout = 2,
                        })
                        logger.warn("KO ReadBar: chevron switchMenuTab(1) failed: " .. tostring(err))
                    end
                    UIManager:setDirty(menu, "ui")
                end
            end
        }
        local chev_h = chevron:getSize().h
        
        table.insert(top_row, CenterContainer:new{
            dimen = Geom:new{ w = total_w, h = top_h },
            VerticalGroup:new{
                align = "center",
                chevron,
                VerticalSpan:new{ width = math.max(0, top_h - chev_h) },
            }
        })
    end

    local back_btn
    if config.view ~= "fb" and config.show_back_button ~= false then
        local back_callback = function()
            -- STABLE CRASH FIX: Locks touch-events for half a second while cleanly triggering KOReader's native home handler.
            if Device.input and Device.input.inhibitInputUntil then
                Device.input:inhibitInputUntil(0.5)
            end

            local ReaderUI = require("apps/reader/readerui")
            if ReaderUI.instance then 
                ReaderUI.instance:onHome() 
            end

            return true
        end

        local back_icon_btn = IconButton:new{
            icon           = "chevron.left", -- fallback if SVG fails
            width          = Screen:scaleBySize(32),
            height         = Screen:scaleBySize(32),
            padding        = 0,
            bordersize     = 0,
            allow_flash    = false,
            callback       = back_callback,
        }

        local img = IconWidget:new{
            file   = PLUGIN_DIR .. "/icons/arrow-left.svg",
            width  = Screen:scaleBySize(32),
            height = Screen:scaleBySize(32),
            alpha  = true,
        }
        back_icon_btn.image = img
        back_icon_btn.horizontal_group[2] = img
        back_icon_btn:update()

        -- Lines the arrow up with the book cover's left edge (book_info_panel.lua
        -- uses the same Size.padding.default + 10px leading before the cover).
        local back_left_margin = Size.padding.default + Screen:scaleBySize(10)

        back_btn = HorizontalGroup:new{
            align = "center",
            HorizontalSpan:new{ width = back_left_margin },
            back_icon_btn,
            HorizontalSpan:new{ width = Screen:scaleBySize(2) },
            Button:new{
                text           = _("Back To Home"),
                face           = Font:getFace("ffont"),
                text_font_bold = true,
                text_font_size = 20,
                padding_h      = Screen:scaleBySize(4),
                padding_v      = Screen:scaleBySize(1),
                bordersize     = 0,
                _doFeedbackHighlight = function() end,
                _undoFeedbackHighlight = function() end,
                callback       = back_callback,
            },
        }
    end

    local shortcuts_bar = createShortcutsBar(menu, config, reset_fn, back_btn and back_btn:getSize().w or 0)
    local bottom_h   = math.max(shortcuts_bar:getSize().h, back_btn and back_btn:getSize().h or 0)
    local bottom_row = createSplitRow(total_w, bottom_h, back_btn, shortcuts_bar)

    local combined = VerticalGroup:new{
        align            = "left",
        is_shortcuts_bar = true,
    }
    if top_row then table.insert(combined, top_row) end
    if top_row then table.insert(combined, VerticalSpan:new{ width = Screen:scaleBySize(2) }) end 
    table.insert(combined, bottom_row)
    
    toolbar_widget = combined
    
    return combined
end

M.createHomeContent = createHomeContent
M.createShortcutsBar = createShortcutsBar
M.drillDownToItem = drillDownToItem

return M