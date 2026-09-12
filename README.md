# KO ReadBar

KO ReadBar adds a configurable shortcut bar to KOReader — quick-access icons in the reader (and optionally the file browser/library), a customizable "more" menu, and a one-tap way back to the library from reader mode.

## Why this fork exists

This repository was recovered from a privately modified PocketBook installation
of [xusoo/shortcutstoolbar.koplugin](https://github.com/xusoo/shortcutstoolbar.koplugin).
The recovered UI is preserved, with two device-tested corrections:

- **Time and battery display:** the private build had replaced the time with a
  hard-coded Wi-Fi button. Its callback expected a button argument that KOReader
  does not provide, causing a nil access followed by a crash when tapped. This
  fork restores the intended right-aligned time and battery display; Wi-Fi
  remains available as a separately configurable shortcut.
- **Read-only book information:** the cover/title/author/progress panel used to
  open Book Status and run a diagnostic window-stack poll. That poll produced
  visible debug warnings on the PocketBook. The panel is now display-only, as
  this fork does not use it as a route to Book Status.

The current history starts with the recovered private snapshot, followed by
separate commits for these corrections.

## What the plugin does

- Adds a shortcut icon bar to the reader footer.
- Shows the same pull-down panel in the file browser and Bookshelf, using the reader's settings, shortcut order, custom shortcuts, time/battery and more menu. Book information, back-to-library and book-only built-in actions are hidden while browsing; their saved settings remain unchanged.
- Shows book title/author/progress and (optionally) the cover above the icon bar in the reader.
- Adds a back-to-library icon so you can leave reader mode with one tap.
- Adds a "…" button that opens a small popover ("more menu") with additional actions — bookmarks, table of contents, go to page, dark mode, and more.
- Everything is configurable: which icons appear in each bar, their order, and what's in the more menu.
- Supports fully custom shortcuts (system actions, replayed menu paths, or patch callbacks).
- Optional SimpleUI home-screen module integration.

## Settings

Everything lives under KOReader's settings menu (cog icon) → **KO ReadBar**:

- **Configure shortcuts** — enable/disable/reorder icons for the reader bar and the file-browser bar separately. Any bundled item, system (dispatcher) action, or custom shortcut can be added.
- **Configure more menu** — enable/disable/reorder the items shown in the "…" popover. Custom items can be edited or deleted directly from this dialog.
- **Custom shortcuts** — create your own shortcut, backed by a system action, a recorded menu path, or a patch callback (see Patch API below). Each has its own name and icon.
- The file-browser and Bookshelf pull-down menus follow the main enable/disable setting automatically. The legacy persistent file-browser bar remains separate.
- Reset settings — restores everything to defaults.

## Custom shortcuts

Custom shortcuts can be added from **Custom shortcuts**, or inline while configuring the icon bar or more menu. Each one needs a name, an icon (icons are optional for more-menu-only entries), and an action source:

- **System action** — runs a dispatcher action directly. Covers most built-in KOReader actions.
- **Menu action** — records and replays a KOReader menu path. Works for anything reachable from a menu, but can break if that menu's structure changes between KOReader versions.
- **Patch callback** — runs a Lua function registered from a startup patch. Most flexible, but requires writing a small patch file.

## Patch API

The patch API is documented in `PATCH_API.md`, with a ready-to-copy example at `examples/2-shortcutstoolbar-custom-shortcut.lua.sample`.

```lua
local userpatch = require("userpatch")

userpatch.registerPatchPluginFunc("shortcutstoolbar", function()
    local ok, Shortcuts = pcall(require, "custom_shortcut_manager")
    if not ok then return end

    Shortcuts.ensureShortcut{
        id = "my_patch.hello",
        name = "Hello",
        icon_file = Shortcuts.getBundledIcon("smile.svg"),
        callback = function(menu, shortcut)
            -- your action here
        end,
    }
end)
```

Registering a shortcut only adds it to the pool available to pick from — enable it afterward from **Configure shortcuts** or **Configure more menu**.

## SimpleUI integration

If the SimpleUI plugin is installed, KO ReadBar can add a shortcut row to the SimpleUI home screen, with its own icon size and shortcut selection under **Home Screen → Modules → Module Settings**. It shares the same custom-shortcut list as the file browser.

## Folder layout

- `main.lua` — plugin entry point and settings menu.
- `home_content.lua` — reader footer layout (book info, icon bar, back-to-library, more button).
- `book_info_panel.lua` — book title/author/progress display.
- `more_menu.lua` / `more_menu_config.lua` — the "…" popover and its configuration dialog.
- `toolbar_settings.lua` — reads/writes all persisted settings.
- `shortcuts_data.lua` — master list of built-in shortcut items and default layouts.
- `custom_shortcut_manager.lua` / `custom_shortcut_picker.lua` — custom shortcut CRUD, execution, and the menu-path recorder.
- `icon_browser.lua` — icon picker used when creating/editing custom shortcuts.
- `fb_persistent_bar.lua` / `top_edge_open.lua` — file-browser toolbar support.
- `simpleui_module.lua` / `simpleui_integration.lua` — optional SimpleUI home-screen module.
- `dispatcher_actions.lua` — helpers for listing/running KOReader dispatcher actions.
- `shared_layout.lua` — layout constants shared across widgets.
- `icons/` — bundled SVG icon set (Lucide-style plus a few extras) used by built-in items and the icon picker.
- `PATCH_API.md`, `examples/` — patch API reference and sample patch file.

## Notes

Internal settings keys and the patch-registration name (`shortcutstoolbar`) are kept from an earlier version of this plugin for backward compatibility, even though the plugin itself is now named KO ReadBar.
