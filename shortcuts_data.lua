--[[
Shortcut Item Definitions
=========================
Single source of truth for all available toolbar shortcut items.
Each entry has:
  key         – internal identifier (used in settings and CSV)
  label       – translated display name (settings menu & reorder dialog)
  icon        – named icon (nil for text-only items like time/battery/spacer)
  icon_file   – optional absolute path to a bundled SVG/PNG; overrides `icon` when set
  icon_size_delta – optional px offset applied on top of the shared icon
                    size just for this item's rendered icon (e.g. to nudge
                    a visually-smaller glyph like "case-sensitive" up a bit)
  reader_only – true = hidden from the file-browser shortcuts config
  fb_only     – true = hidden from the reader shortcuts config

Default items and their initial display order are declared separately as:
  items.reader_defaults – ordered list of keys enabled by default in the reader toolbar
  items.fb_defaults     – ordered list of keys enabled by default in the file-browser toolbar
--]]

local _ = require("gettext")

-- Absolute path to this plugin's directory, used to resolve bundled icon files.
local PLUGIN_DIR = debug.getinfo(1, "S").source:gsub("^@(.*)/[^/]*", "%1")

local ITEM_SPACING = 8

-- reader_only = true  → hidden from the file-browser shortcuts config
-- fb_only     = true  → hidden from the reader shortcuts config
-- more_only   = true  → only offered in the reader "more" (…) menu config,
--                        hidden from both icon-bar configs
-- more_ok     = true  → an icon-bar item that ALSO has a more_menu.lua
--                        built-in handler, so it may additionally be offered
--                        in the "more" menu config (e.g. bookmarks, toc)
local items = {
    { key = "font",         label = _("Font"),              reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/case-sensitive.svg", icon_size_delta = 2 },
    { key = "frontlight",   label = _("Frontlight"),                             icon_file = PLUGIN_DIR .. "/icons/sun-medium.svg" },
    { key = "night_mode",   label = _("Night mode"),                             icon_file = PLUGIN_DIR .. "/icons/moon.svg", more_ok = true },
    { key = "wifi",         label = _("Wi-Fi"),                                  icon = "wifi" },
    { key = "bookmarks",    label = _("Bookmarks"),         reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/bookmark.svg", more_ok = true },
    { key = "search",       label = _("Search"),            reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/search.svg" },
    { key = "toc",          label = _("Table of contents"), reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/table-of-contents.svg", more_ok = true },
    { key = "page_browser", label = _("Page browser"),      reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/grid-2x2.svg" },
    { key = "book_status",  label = _("Book status"),       reader_only = true,  icon_file = PLUGIN_DIR .. "/icons/chart-column.svg" },
    { key = "time",         label = _("Time"),                                   icon = nil },
    { key = "battery",      label = _("Battery"),                                icon = nil },
    { key = "cloud_storage",  label = _("Cloud storage"),  fb_only = true,       icon_file = PLUGIN_DIR .. "/icons/cloud.svg" },
    { key = "opds",           label = _("OPDS catalog"),   fb_only = true,       icon_file = PLUGIN_DIR .. "/icons/globe.svg" },
    { key = "calendar_stats", label = _("Calendar statistics"),                  icon_file = PLUGIN_DIR .. "/icons/calendar.svg" },
    { key = "favorites",      label = _("Favorites"),      fb_only = true,       icon_file = PLUGIN_DIR .. "/icons/heart.svg" },
    { key = "collections",    label = _("Collections"),    fb_only = true,       icon_file = PLUGIN_DIR .. "/icons/folder.svg" },
    { key = "file_search",    label = _("File search"),    fb_only = true,       icon = "appbar.search" },
    { key = "restart",        label = _("Restart KOReader"),                     icon_file = PLUGIN_DIR .. "/icons/power.svg" },
    { key = "spacer",         label = _("Spacer"),                               icon = nil },
    { key = "spacer2",        label = _("Spacer"),                               icon = nil },

    -- More-menu-only built-ins (text list items, no icon bar presence).
    -- Rotation lock and X-Ray Quick Menu were removed from the built-in
    -- list since their availability/behaviour varies a lot by device —
    -- add them back yourself as a custom shortcut (system action) if you
    -- want them.
    { key = "goto_page",      label = _("Go to page"),        more_only = true },
    { key = "sleep",          label = _("Sleep"),             more_only = true },
    { key = "hardcover",      label = _("Hardcover"),         more_only = true },
}

-- Ordered list of keys enabled by default in the reader toolbar.
-- The order here also defines the initial display order on first run.
items.reader_defaults = {
    "font",
    "frontlight",
    "book_status",
    "search",
}

-- Ordered list of keys enabled by default in the file-browser toolbar.
-- The order here also defines the initial display order on first run.
items.fb_defaults = {
    "file_search",
    "collections",
    "favorites",
    "cloud_storage",
    "spacer",
    "wifi",
    "time",
    "battery",
}

-- Ordered list of keys enabled by default in the reader's "more" (…) menu.
-- "hardcover" and "sleep" are left out of the defaults (opt-in) — add them
-- from Configure more menu if you want them.
items.more_defaults = {
    "bookmarks",
    "toc",
    "goto_page",
    "night_mode",
}

items.ITEM_SPACING = ITEM_SPACING
return items
