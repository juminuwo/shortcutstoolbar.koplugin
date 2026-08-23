--[[
Book Info Panel
===============
Renders a tappable panel with book cover, title, author and reading progress.
Tapping the panel fires a ShowBookStatus event.
--]]

local Blitbuffer    = require("ffi/blitbuffer")
local Device        = require("device")
local Event         = require("ui/event")
local Font          = require("ui/font")
local Geom          = require("ui/geometry")
local GestureRange  = require("ui/gesturerange")
local Size          = require("ui/size")
local UIManager     = require("ui/uimanager")
local T             = require("ffi/util").template
local _             = require("gettext")
local Screen        = Device.screen

local FrameContainer  = require("ui/widget/container/framecontainer")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan  = require("ui/widget/horizontalspan")
local ImageWidget     = require("ui/widget/imagewidget")
local InputContainer  = require("ui/widget/container/inputcontainer")
local RenderImage     = require("ui/renderimage")
local TextBoxWidget   = require("ui/widget/textboxwidget")
local TextWidget      = require("ui/widget/textwidget")
local VerticalGroup   = require("ui/widget/verticalgroup")
local VerticalSpan    = require("ui/widget/verticalspan")

-- Scaled layout constants
local COVER_W    = Screen:scaleBySize(84)
local COVER_H    = Screen:scaleBySize(119)
local LEADING    = Screen:scaleBySize(10)
local GAP        = Screen:scaleBySize(8)
local V_PAD_TOP  = Screen:scaleBySize(4)
local V_PAD_BOT  = Screen:scaleBySize(6)
local META_V_GAP = Screen:scaleBySize(3)
local META_V_SEP = Screen:scaleBySize(5)

-- Explicit point sizes so title/author/progress read clearly larger than the
-- rest of the reader menu, matching the requested mockup.
local TITLE_SIZE     = 22
local TITLE_MIN_SIZE = 16
local AUTHOR_SIZE    = 17
local PROGRESS_SIZE  = 16

--- Measure the pixel width a bold "ffont" string would render at, using a
-- disposable TextWidget (same throwaway-measure trick used in more_menu.lua).
local function measureTextWidth(text, size)
    local tmp = TextWidget:new{ text = text, face = Font:getFace("ffont", size), bold = true }
    local w = tmp:getSize().w
    tmp:free()
    return w
end

--- Long titles wrapped at the normal title size can sprawl across 3+ lines
-- and look messy. Step the font size down (bounded by TITLE_MIN_SIZE) until
-- the title is estimated to fit on 2 lines or fewer. This is an estimate
-- (word-wrap doesn't split words, so very long single words can still push
-- an extra line) but it's enough to keep most long titles tidy.
local function pickTitleSize(title, width)
    local size = TITLE_SIZE
    while size > TITLE_MIN_SIZE do
        local est_lines = math.ceil(measureTextWidth(title, size) / width)
        if est_lines <= 2 then break end
        size = size - 1
    end
    return size
end

--- Build a scaled cover ImageWidget from a cover BlitBuffer, or return nil.
local function buildCoverWidget(ui)
    local ok, thumbnail = pcall(function()
        return ui.bookinfo:getCoverImage(ui.document)
    end)
    if not (ok and thumbnail) then return nil end

    local cbb_w   = thumbnail:getWidth()
    local cbb_h   = thumbnail:getHeight()
    local scale   = math.min(COVER_W / cbb_w, COVER_H / cbb_h)
    cbb_w = math.min(math.floor(cbb_w * scale) + 1, COVER_W)
    cbb_h = math.min(math.floor(cbb_h * scale) + 1, COVER_H)
    thumbnail = RenderImage:scaleBlitBuffer(thumbnail, cbb_w, cbb_h, true)

    return FrameContainer:new{
        bordersize = Size.border.thin,
        color      = Blitbuffer.COLOR_LIGHT_GRAY,
        padding    = 0,
        ImageWidget:new{ image = thumbnail, width = cbb_w, height = cbb_h },
    }
end

--- Create the book metadata text column.
local function buildMetaGroup(props, ui, text_w)
    local progress_text
    local percent

    -- Screen pages remaining — used for the time estimate in both branches.
    -- getTotalPagesLeft is the canonical source (matches the reader footer),
    -- and handles CRE books with hidden flows correctly.
    local current_doc_page = ui:getCurrentPage() or 0
    local doc_pages_left   = ui.document:getTotalPagesLeft(current_doc_page)
    local time_left = (ui.statistics and doc_pages_left and doc_pages_left > 0)
        and ui.statistics:getTimeForPages(doc_pages_left) or nil

    if ui.pagemap and ui.pagemap:wantsPageLabels() then
        -- Use stable (physical) page labels when the book has a page map
        local label_cur, idx, count = ui.pagemap:getCurrentPageLabel(false)
        local label_last = ui.pagemap:getLastPageLabel(true)
        percent = (count and count > 0)
            and math.floor(idx / count * 100) or 0
        if time_left then
            progress_text = T(_("Page %1 of %2 (%3% - %4 left)"), label_cur, label_last, percent, time_left)
        else
            progress_text = T(_("Page %1 of %2 (%3%)"), label_cur, label_last, percent)
        end
    else
        local total_pages = ui.document:getPageCount() or 0
        percent = (total_pages > 0)
            and math.floor(current_doc_page / total_pages * 100) or 0
        if time_left then
            progress_text = T(_("Page %1 of %2 (%3% - %4 left)"), current_doc_page, total_pages, percent, time_left)
        else
            progress_text = T(_("Page %1 of %2 (%3%)"), current_doc_page, total_pages, percent)
        end
    end

    local title_text     = props.display_title or props.title or _("Unknown title")
    local title_size     = pickTitleSize(title_text, text_w)
    local title_face     = Font:getFace("ffont", title_size)
    local author_face    = Font:getFace("ffont", AUTHOR_SIZE)
    local progress_face  = Font:getFace("ffont", PROGRESS_SIZE)

    return VerticalGroup:new{
        align = "left",
        TextBoxWidget:new{
            text  = title_text,
            face  = title_face,
            bold  = true,
            width = text_w,
        },
        VerticalSpan:new{ width = META_V_GAP },
        TextBoxWidget:new{
            text  = props.authors or _("Unknown author"),
            face  = author_face,
            width = text_w,
        },
        VerticalSpan:new{ width = META_V_SEP },
        TextWidget:new{
            text = progress_text,
            face = progress_face,
        },
    }
end

--- Create the reader book-info panel (unchanged reader behaviour).
-- on_status_closed, if given, is called once the native book-status screen
-- (opened by tapping this panel) is dismissed.
local function createBookInfoPanel(avail_w, on_status_closed)
    local ReaderUI = require("apps/reader/readerui")
    local ui = ReaderUI.instance
    if not (ui and ui.document and ui.doc_props) then return nil end

    local text_w = math.max(
        Screen:scaleBySize(80),
        avail_w - LEADING - COVER_W - GAP * 2 - Size.padding.default
    )

    local cover   = buildCoverWidget(ui)
    local meta    = buildMetaGroup(ui.doc_props, ui, text_w)

    local row = HorizontalGroup:new{
        align = "top",
        HorizontalSpan:new{ width = LEADING },
        HorizontalSpan:new{ width = Size.padding.default },
    }
    if cover then
        table.insert(row, cover)
        table.insert(row, HorizontalSpan:new{ width = GAP })
    end
    table.insert(row, meta)

    local padded = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = V_PAD_TOP },
        row,
        VerticalSpan:new{ width = V_PAD_BOT },
    }

    local tappable
    tappable = InputContainer:new{
        ges_events = {
            Tap = { GestureRange:new{
                ges   = "tap",
                range = function() return tappable.dimen end,
            }},
        },
        padded,
    }
    function tappable:onTap()
        local before_stack = UIManager._window_stack
        local before_top   = before_stack and before_stack[#before_stack]
        local before_widget = before_top and before_top.widget

        UIManager:broadcastEvent(Event:new("ShowBookStatus"))

        -- DIAGNOSTIC BUILD — three blind attempts at this (repaint-only,
        -- rebuild-only, rebuild+flashui) made no visible difference, which
        -- means the fix logic itself may never be running at all (e.g. the
        -- status screen might be shown on a delayed tick, so grabbing
        -- "whatever's on top of the stack" immediately after broadcasting
        -- the event captures our OWN menu instead of the status screen —
        -- which would never leave the stack, so the close-poll below would
        -- silently wait forever and never rebuild anything).
        --
        -- This version shows on-screen messages at each stage so we can
        -- see exactly where things stop working, instead of guessing again.
        if on_status_closed then
            pcall(function()
                local InfoMessage = require("ui/widget/infomessage")
                local retries = 0

                local function findShownAndPoll()
                    retries = retries + 1
                    local stack = UIManager._window_stack
                    local shown = stack and stack[#stack] and stack[#stack].widget

                    if not shown or shown == before_widget then
                        if retries > 25 then -- ~5s of retrying, then give up
                            UIManager:show(InfoMessage:new{
                                text = _("KOReadBar debug: never saw the status screen appear"),
                                timeout = 3,
                            })
                            return
                        end
                        UIManager:scheduleIn(0.2, findShownAndPoll)
                        return
                    end

                    UIManager:show(InfoMessage:new{
                        text = _("KOReadBar debug: tracking status screen"),
                        timeout = 1,
                    })

                    local function poll()
                        local st = UIManager._window_stack
                        local still_open = false
                        if st then
                            for _, win in ipairs(st) do
                                if win.widget == shown then
                                    still_open = true
                                    break
                                end
                            end
                        end
                        if still_open then
                            UIManager:scheduleIn(0.3, poll)
                        else
                            UIManager:show(InfoMessage:new{
                                text = _("KOReadBar debug: closed, rebuilding now"),
                                timeout = 1,
                            })
                            local ok = pcall(on_status_closed)
                            UIManager:show(InfoMessage:new{
                                text = ok and _("KOReadBar debug: rebuild done")
                                          or _("KOReadBar debug: rebuild FAILED"),
                                timeout = 2,
                            })
                        end
                    end
                    poll()
                end

                UIManager:scheduleIn(0.15, findShownAndPoll)
            end)
        end
        return true
    end
    return tappable
end

return createBookInfoPanel
