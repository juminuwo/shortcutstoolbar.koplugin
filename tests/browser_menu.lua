-- Run from the plugin directory: luajit tests/browser_menu.lua
package.path = './?.lua;' .. package.path
local stored = {}
G_reader_settings = {
    readSetting = function(_, key) return stored[key] end,
    saveSetting = function(_, key, value) stored[key] = value end,
}
package.loaded.gettext = function(s) return s end
package.loaded['ffi/util'] = { template = function(s) return s end }
package.loaded['ui/uimanager'] = {
    setDirty = function() end, scheduleIn = function() end,
    show = function() error('Unexpected settings fallback') end,
}
local custom = {
    {key = 'custom_map', dispatcher_action = 'book_map'},
    {key = 'custom_one', dispatcher_action = 'show_frontlight_dialog'},
}
package.loaded.custom_shortcut_manager = {
    getShortcutDataItems = function() return {} end,
    loadAll = function() return custom end,
    isReaderOnly = function(sc) return sc.dispatcher_action == 'book_map' end,
}
local Settings = require('toolbar_settings')
local source = { view = 'reader', enabled = true, icon_size = 32, spacing = 8,
    items = 'font,wifi,bookmarks,time,custom_map,custom_one,frontlight',
    show_book_info = true, show_back_button = true, show_time_and_battery = false }
local browser = Settings.forBrowserMenu(source)
assert(browser.items == 'wifi,time,custom_one,frontlight')
assert(browser.view == 'reader' and browser.browsing)
assert(browser.icon_size == 32 and browser.show_time_and_battery == false)
assert(browser.show_book_info == false and browser.show_back_button == false)
assert(source.show_book_info and source.show_back_button)
assert(source.items == 'font,wifi,bookmarks,time,custom_map,custom_one,frontlight')
source.enabled = false
assert(Settings.forBrowserMenu(source).enabled == false)

local TouchMenu = { init = function() end, updateItems = function() end,
    switchMenuTab = function() end }
package.loaded['ui/widget/touchmenu'] = TouchMenu
package.loaded['ui/widget/container/widgetcontainer'] = { extend = function(_, t) return t end }
for _, name in ipairs({'confirmbox', 'infomessage', 'spinwidget'}) do
    package.loaded['ui/widget/' .. name] = { new = function(_, t) return t end }
end
package.loaded.simpleui_integration = { install = function() end }
package.loaded.top_edge_open = { install = function() end }
package.loaded.more_menu = {}
local rendered, drilled
package.loaded.home_content = {
    createHomeContent = function(_, cfg) rendered = cfg; return {} end,
    drillDownToItem = function(menu) drilled = menu; return true end,
}
local reader_menu, browser_menu = { updateItems = function() end }, { updateItems = function() end }
local reader_host = { onShowMenu = function() end, menu_container = { reader_menu } }
local browser_host = { onShowMenu = function() end, menu_container = { browser_menu } }
-- Both instances exist when Bookshelf parks an open book.
package.loaded['apps/reader/readerui'] = { instance = { menu = reader_host } }
package.loaded['apps/filemanager/filemanager'] = { instance = { menu = browser_host } }
local Plugin = require('main')
Plugin:init()
local function open(icon)
    rendered = nil
    local group = { clear = function(self) for i = #self, 1, -1 do self[i] = nil end end,
        resetLayout = function() end, getSize = function() return {h = 20} end }
    local menu = {tab_item_table = {{icon = icon}}, item_group = group}
    TouchMenu.init(menu)
    return rendered
end
assert(open('appbar.filebrowser').browsing)
assert(open('appbar.filebrowser').show_book_info == false)
assert(open('appbar.navigation').show_book_info == true)
assert(open('unrelated') == nil)
_G.__koreadbar_open_settings(true)
assert(drilled == browser_menu)
_G.__koreadbar_open_settings(false)
assert(drilled == reader_menu)
-- Main enable switch applies immediately in both hosts.
local entries = {}
Plugin:addToMainMenu(entries)
entries.koinkmenubar.sub_item_table[1].callback()
assert(open('appbar.filebrowser') == nil)
assert(open('appbar.navigation') == nil)
print('Browser menu regression checks passed')

-- Real dispatcher adapter: use metadata, independent of a parked reader.
local settingsList = {
    book_map = { reader = true }, book_map_overview = { reader = true },
    font_size = { rolling = true }, page_zoom = { paging = true },
    show_frontlight_dialog = { device = true },
}
package.loaded.dispatcher = {
    init = function() end,
    registerAction = function(_, key, value) settingsList[key] = value end,
}
local Actions = require('dispatcher_actions')
assert(Actions.isReaderOnly('book_map'))
assert(Actions.isReaderOnly('book_map_overview'))
assert(Actions.isReaderOnly('font_size'))
assert(Actions.isReaderOnly('page_zoom'))
assert(not Actions.isReaderOnly('show_frontlight_dialog'))
assert(not Actions.isReaderOnly('unknown'))
print('Custom dispatcher action checks passed')
