--[[
 KO ReadBar Plugin for KOReader
=======================================
Adds a home panel to both the reader and file-browser menus with:
  • Book cover, title, author and reading progress (left)
  • Current time and battery level (top-right)
  • Quick-access icon shortcuts (bottom-right)
  • "Back to library" button (bottom-left, reader only)

All options are configurable from the menu:
  Settings → KO ReadBar
--]]

local _ = require("gettext")
local T = require("ffi/util").template

-- ==========================================================================
-- Helpers
-- ==========================================================================

local TouchMenu       = require("ui/widget/touchmenu")
local UIManager       = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ConfirmBox      = require("ui/widget/confirmbox")
local InfoMessage     = require("ui/widget/infomessage")
local SpinWidget      = require("ui/widget/spinwidget")
local Manager         = require("custom_shortcut_manager")
local ToolbarSettings = require("toolbar_settings")
local SimpleUIIntegration = require("simpleui_integration")

local HomeContent = require("home_content")
local MoreMenu = require("more_menu")
local TopEdgeOpen = require("top_edge_open")

-- ==========================================================================
-- Settings
-- ==========================================================================

local reader_config = {}
local fb_config     = {}

local function syncFileBrowserPersistentBar()
    local PersistentBar = require("fb_persistent_bar")
    if fb_config.enabled and fb_config.placement == "persistent" then
        PersistentBar.inject(fb_config)
    else
        PersistentBar.remove()
    end
end

local function refreshAllConfigs()
    ToolbarSettings.refreshInto(reader_config, "reader")
    ToolbarSettings.refreshInto(fb_config, "fb")
    syncFileBrowserPersistentBar()
end

local function isReaderMenu(menu)
    local ReaderUI = require("apps/reader/readerui")
    if not (ReaderUI.instance and not ReaderUI.instance.tearing_down) then
        return false
    end
    if not menu.tab_item_table then return false end
    for _, tab in ipairs(menu.tab_item_table) do
        if tab.icon == "appbar.navigation" or tab.icon == "appbar.typeset" then
            return true
        end
    end
    return false
end

local function isFileBrowserMenu(menu)
    local FileManager = require("apps/filemanager/filemanager")
    if not (FileManager.instance and not FileManager.instance.tearing_down) then
        return false
    end
    if not menu.tab_item_table then return false end
    for _, tab in ipairs(menu.tab_item_table) do
        if tab.icon == "appbar.navigation" or tab.icon == "appbar.typeset" then
            return false
        end
    end
    for _, tab in ipairs(menu.tab_item_table) do
        if tab.icon == "appbar.filebrowser" then return true end
    end
    return false
end

local function menuConfig(menu)
    if isReaderMenu(menu)      then return reader_config end
    if isFileBrowserMenu(menu) then
        return ToolbarSettings.forBrowserMenu(reader_config)
    end
    return nil
end

local function resetToHomeState(menu, cfg)
    if not isReaderMenu(menu) and not isFileBrowserMenu(menu) then return end

    if menu.item_group then
        menu.item_group:clear()
    end

    if menu.bar then
        if menu.bar.icon_widgets then
            for _, w in ipairs(menu.bar.icon_widgets) do
                w.invert = false
                w.state  = "normal"
            end
        end
        if menu.bar.bar_sep   then menu.bar.bar_sep.empty_segments = nil; menu.bar.bar_sep.style = "none" end
        if menu.bar.icon_seps then
            for _, sep in ipairs(menu.bar.icon_seps) do sep.style = "none" end
        end
    end

    menu.cur_tab          = nil
    menu.page             = 1
    menu.item_table       = {}
    menu.item_table_stack = {}

    if menu.item_group then
        menu.item_group:resetLayout()
    end

    local ok, home = pcall(HomeContent.createHomeContent, menu, cfg, resetToHomeState)
    if ok and home and menu.item_group then
        table.insert(menu.item_group, home)
        menu.item_group:resetLayout()
        local sz = menu.item_group:getSize()
        if menu.dimen then
            menu.dimen.h = sz.h + menu.bordersize * 2 + menu.padding
        end
    end

    UIManager:setDirty("all", "ui")
end

-- ==========================================================================
-- Plugin
-- ==========================================================================

local ShortcutsToolbar = WidgetContainer:extend{
    name        = "shortcutstoolbar",
    is_doc_only = false,
}

function ShortcutsToolbar:init()
    pcall(function() TopEdgeOpen.install() end)
    if self.ui and self.ui.menu then
        self.ui.menu:registerToMainMenu(self)
    end

    if not reader_config.view then
        ToolbarSettings.refreshInto(reader_config, "reader")
        ToolbarSettings.refreshInto(fb_config, "fb")
    end

    SimpleUIIntegration.install()

    if fb_config.enabled and fb_config.placement == "persistent" then
        local PersistentBar = require("fb_persistent_bar")
        UIManager:scheduleIn(0, function()
            PersistentBar.inject(fb_config)
        end)
    end

    if TouchMenu._shortcutstoolbar_patched then return end
    TouchMenu._shortcutstoolbar_patched = true

    self:_applyMenuPatches()
end

function ShortcutsToolbar:_applyMenuPatches()
    local plugin = self

    local orig_init = TouchMenu.init
    TouchMenu.init = function(menu, ...)
        orig_init(menu, ...)
        local cfg = menuConfig(menu)
        if cfg and cfg.enabled and cfg.placement ~= "persistent" then
            plugin:onMenuInit(menu, cfg)
        end
    end

    local orig_switchTab = TouchMenu.switchMenuTab
    TouchMenu.switchMenuTab = function(menu, tab_num)
        if plugin:onSwitchTab(menu, tab_num) then return end
        if menu.bar and menu.bar.bar_sep then
            menu.bar.bar_sep.style = "solid"
        end
        return orig_switchTab(menu, tab_num)
    end

    local orig_updateItems = TouchMenu.updateItems
    TouchMenu.updateItems = function(menu, ...)
        orig_updateItems(menu, ...)
        plugin:onMenuUpdateItems(menu)
    end
end

function ShortcutsToolbar:onMenuInit(menu, cfg)
    resetToHomeState(menu, cfg or menuConfig(menu))
end

function ShortcutsToolbar:onSwitchTab(menu, tab_num)
    local cfg = menuConfig(menu)
    if menu.cur_tab == tab_num and cfg and cfg.enabled and cfg.placement ~= "persistent" then
        resetToHomeState(menu, cfg)
        return true
    end
end

function ShortcutsToolbar:onMenuUpdateItems(menu)
    local cfg = menuConfig(menu)
    if not cfg or not cfg.enabled or cfg.placement == "persistent" then return end
    UIManager:scheduleIn(0, function()
        if menu and not menu.destroyed and not menu.cur_tab and (not menu.item_table_stack or #menu.item_table_stack == 0) then
            resetToHomeState(menu, cfg)
        end
    end)
    if not menu.item_group then return end
    if menu.cur_tab then return end
    for _, widget in ipairs(menu.item_group) do
        if widget and widget.is_shortcuts_bar then return end
    end
    local ok, home = pcall(HomeContent.createHomeContent, menu, cfg, resetToHomeState)
    if ok and home and #menu.item_group >= 1 then
        table.insert(menu.item_group, home)
        menu.item_group:resetLayout()
        local sz = menu.item_group:getSize()
        if menu.dimen then
            menu.dimen.h = sz.h + menu.bordersize * 2 + menu.padding
        end
    end
end

-- Builds the full settings tree shown both under the cog menu (Settings →
-- KO ReadBar) and in the standalone popup opened from the more menu's
-- pinned "Configure KO ReadBar" entry.
local function buildSettingsItems()
    return {
            {
                text         = _("Enable/Disable KOReaderBar"),
                checked_func = function() return reader_config.enabled end,
                callback     = function(touchmenu_instance)
                    reader_config.enabled = not reader_config.enabled
                    ToolbarSettings.saveConfig("reader", reader_config)

                    -- Update touch menu if active
                    if touchmenu_instance and touchmenu_instance.updateItems then
                        pcall(function() touchmenu_instance:updateItems() end)
                    end
                end,
            },
            {
                text         = _("Show/Hide: book info"),
                enabled_func = function() return reader_config.enabled end,
                checked_func = function() return reader_config.show_book_info end,
                callback     = function()
                    reader_config.show_book_info = not reader_config.show_book_info
                    ToolbarSettings.saveConfig("reader", reader_config)
                end,
            },
            {
                text         = _("Show/Hide: time & battery"),
                enabled_func = function() return reader_config.enabled end,
                checked_func = function() return reader_config.show_time_and_battery end,
                callback     = function()
                    reader_config.show_time_and_battery = not reader_config.show_time_and_battery
                    ToolbarSettings.saveConfig("reader", reader_config)
                end,
            },
            {
                text         = _("Show/Hide: back to home"),
                enabled_func = function() return reader_config.enabled end,
                checked_func = function() return reader_config.show_back_button end,
                callback     = function()
                    reader_config.show_back_button = not reader_config.show_back_button
                    ToolbarSettings.saveConfig("reader", reader_config)
                end,
            },
            {
                text         = _("Show more button in toolbar"),
                enabled_func = function() return reader_config.enabled end,
                checked_func = function() return ((G_reader_settings:readSetting("koinkmenubar_reader") or {}).show_more_button) ~= false end,
                callback     = function()
                    local s = G_reader_settings:readSetting("koinkmenubar_reader") or {}
                    s.show_more_button = not (((G_reader_settings:readSetting("koinkmenubar_reader") or {}).show_more_button) ~= false)
                    G_reader_settings:saveSetting("koinkmenubar_reader", s)
                    refreshAllConfigs()
                end,
                separator = true,
            },
            {
                text         = _("Configure: ReaderBar shortcuts"),
                enabled_func = function() return reader_config.enabled end,
                sub_item_table = {
                    {
                        text_func      = function()
                            return T(_("Icon size: %1"), reader_config.icon_size)
                        end,
                        keep_menu_open = true,
                        callback       = function(touchmenu_instance)
                            UIManager:show(SpinWidget:new{
                                title_text    = _("Icon size"),
                                value         = reader_config.icon_size,
                                value_min     = 14,
                                value_max     = 48,
                                value_step    = 2,
                                default_value = 26,
                                callback      = function(spin)
                                    reader_config.icon_size = spin.value
                                    ToolbarSettings.saveConfig("reader", reader_config)
                                    if touchmenu_instance then touchmenu_instance:updateItems() end
                                end,
                            })
                        end,
                    },
                    {
                        text     = _("Configure shortcuts"),
                        callback = function() ToolbarSettings.openShortcutsConfig("reader", refreshAllConfigs) end,
                    },
                    {
                        text                = _("Create Custom Shortcut"),
                        separator           = true,
                        sub_item_table_func = function()
                            return Manager.buildSubItems(refreshAllConfigs, "reader")
                        end,
                    },
                },
            },
            {
                text     = _("Configure: … More Menu"),
                callback = function()
                    ToolbarSettings.openMoreMenuConfig(refreshAllConfigs)
                end,
                separator = true,
            },
            {
                text     = _("Reset to default"),
                callback = function()
                    UIManager:show(ConfirmBox:new{
                        text    = _("Reset all KO ReadBar settings to defaults?\\n\\nCustom shortcuts will not be deleted."),
                        ok_text = _("Reset"),
                        ok_callback = function()
                            G_reader_settings:delSetting("shortcutstoolbar_reader")
                            G_reader_settings:delSetting("shortcutstoolbar_fb")
                            G_reader_settings:delSetting("shortcutstoolbar_more")
                            refreshAllConfigs()
                        end,
                    })
                end,
            },
    }
end

--- Show the settings tree (used by the more menu's pinned "Settings" entry,
-- so users don't have to leave the reader and dig through the cog menu just
-- to tweak a setting).
--
-- This used to build its own standalone Menu widget with buildSettingsItems()
-- as its item_table. That looked fine, but deeply nested sub_item_table_func
-- entries (like "Create Custom Shortcut", itself nested inside "Configure:
-- ReaderBar shortcuts") silently failed to open from inside it — pressing
-- them just closed back to the book. The real cog-menu path (Settings ->
-- KO ReadBar), which goes through KOReader's own TouchMenu, does not have
-- that problem. So instead of re-implementing the settings tree in a
-- separate widget, this now drives the actual reader TouchMenu to the same
-- screen: show the real menu, switch to the settings tab, and drill down
-- into the "KO ReadBar" entry — landing exactly where the cog-menu path
-- would, with full nested-submenu support.
local function openSettingsMenu(browsing)
    local ok = pcall(function()
        local ReaderUI = require("apps/reader/readerui")
        local FileManager = require("apps/filemanager/filemanager")
        local ui
        if browsing then ui = FileManager.instance else ui = ReaderUI.instance end
        if not (ui and not ui.tearing_down and ui.menu) then
            error("no active menu host")
        end

        ui.menu:onShowMenu()
        local menu_container = ui.menu.menu_container
        local real_menu = menu_container and menu_container[1]
        if not (real_menu and real_menu.updateItems) then
            error("could not open the reader menu")
        end

        if real_menu.tab_item_table then
            for i, tab in ipairs(real_menu.tab_item_table) do
                if tab.icon == "appbar.settings" or tab.menu_item_id == "setting" then
                    real_menu:switchMenuTab(i)
                    break
                end
            end
        end

        local drilled = HomeContent.drillDownToItem(real_menu, "koinkmenubar")
        if not drilled then
            HomeContent.drillDownToItem(real_menu, function(item)
                local text = item.text or (item.text_func and item.text_func())
                return type(text) == "string" and text:find("KO ReadBar") ~= nil
            end)
        end
    end)
    if not ok then
        UIManager:show(InfoMessage:new{
            text    = _("Couldn't open settings here — use the cog menu → KO ReadBar instead."),
            timeout = 3,
        })
    end
end

-- Exposed as a global hook so more_menu.lua (a sibling module, not this
-- plugin instance) can trigger it without a fragile circular require.
_G.__koreadbar_open_settings = openSettingsMenu

function ShortcutsToolbar:addToMainMenu(menu_items)
    menu_items.koinkmenubar = {
        text         = _("KO ReadBar"),
        sorting_hint = "setting",
        sub_item_table = buildSettingsItems(),
    }
end

return ShortcutsToolbar
