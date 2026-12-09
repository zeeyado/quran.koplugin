--[[--
quran_marker.lua — the ND-26 marker-tap layer (route decided 2026-07-27:
marker-as-anchor; override decided same day: a setting, default defer).

The EPUBs wrap every non-noteref ayah marker in a SELF-HREF anchor
(class ayah-mark-link, href #ayah-S-A) — inert everywhere else. The
ReaderLink.onGotoLink patch in main.lua spots those hrefs on the RAW
xpointer with a SUFFIX match, so the CREngine _doc_fragment_N_ prefix
saga never applies (we swallow the navigation, we never resolve it),
and opens the popup here: a bare bottom-anchored scroll-only window
(KOReader's own FootnoteWidget — exactly the baked footnote-popup feel)
with a Settings-chosen ayah-keyed layer. TAP only: long-press stays the
dictionary machinery. Baked interactive books (ayah-noteref → endnote
popups) keep their own popup unless the override setting is ON
(maximal-EPUB posture: default defer, flip per session).

Marker anchors are intercepted EVEN when the layer is Off (the tap is
swallowed, nothing shown): left to KOReader, the self-href trips the
stock footnote heuristic (the marker text is a bare number, detection
flag 0x0400) and pops the whole ayah block up as a "footnote" —
observed on device 2026-07-27. The EPUB CSS also carries -cr-hint:
noteref-ignore on the anchor class for non-plugin KOReader, but old
anchored builds only have this guard.
GPL-3.0.
]]

local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local M = {}

-- What a marker tap opens (setting quran_marker_tap; default off =
-- stock behavior, the anchor stays a harmless self-jump).
M.MODES = {
    { value = "off", label = _("Off (marker taps do nothing)") },
    { value = "translation", label = _("Translation") },
    { value = "tafsir", label = _("Preferred tafsir") },
    { value = "card", label = _("Ayah card") },
}

function M.mode(quran)
    local v = quran.settings and quran.settings:readSetting("quran_marker_tap")
    for _i, m in ipairs(M.MODES) do
        if m.value == v then return v end
    end
    return "off"
end

--- Whether the plugin layer also overrides BAKED noteref popups
-- (interactive books). Default DEFER: the book's own popup wins.
function M.overrideBaked(quran)
    return (quran.settings and quran.settings:isTrue("quran_marker_override"))
        or false
end

--- Parse a RAW internal href/xpointer into (kind, surah, ayah).
-- kind "mark" = an ayah-mark-link self-href (#ayah-S-A, with or
-- without a CREngine fragment prefix); kind "note" = a baked endnote
-- noteref target (…#trans-S-A / …#tafsir-S-A). nil = not ours.
-- Suffix-matched. Other links of a book end in the first shape too (the
-- juz links of its contents page, a link back from a note): wants()
-- tells those apart by the tapped link's own element.
function M.parseHref(href)
    if type(href) ~= "string" then return end
    local s, a = href:match("ayah%-(%d+)%-(%d+)$")
    if s then return "mark", tonumber(s), tonumber(a) end
    s, a = href:match("trans%-(%d+)%-(%d+)$")
    if not s then
        s, a = href:match("tafsir%-(%d+)%-(%d+)$")
    end
    if s then return "note", tonumber(s), tonumber(a) end
end

--- The class of the tapped link's own element ("ayah-mark-link" on an
-- ayah marker, "" on a link without one), or nil when the reader could
-- not name the element (no link table, an engine without the call).
function M.linkClass(quran, link)
    local doc = quran and quran.ui and quran.ui.document
    local xp = type(link) == "table" and link.a_xpointer or nil
    if not (doc and xp and doc.getHTMLFromXPointer) then return nil end
    local ok, html = pcall(doc.getHTMLFromXPointer, doc, xp, 0, false)
    if not ok or type(html) ~= "string" then return nil end
    local tag = html:match("^%s*(<[aA]%f[%s>][^>]*>)")
    if not tag then return nil end
    return tag:match('class="([^"]*)"') or ""
end

-- Text that holds a digit: Western, Arabic-Indic (U+0660-0669) or
-- Extended Arabic-Indic (U+06F0-06F9).
local function hasDigit(s)
    return s:find("%d") ~= nil
        or s:find("\217[\160-\169]") ~= nil
        or s:find("\219[\176-\185]") ~= nil
end

--- What kind of number a hold took, read from the held word's own
-- element as the marker layer reads a tapped link's (linkClass). html:
-- the selection as the engine writes it from the root
-- (getHTMLFromXPointers): every element around the selection with its
-- attributes, and of the text only what the selection holds. The digits
-- that count are the last ones written (the held word's trailing
-- number). Returns:
--   "ayah"   when they stand in an ayah's own mark: span.ayah-number in
--            every generation of the books (plain in v0.10.0, inside
--            a.ayah-noteref, inside a.ayah-mark-link since November), or
--            an IndoPak span.ayah-mark;
--   "header" when they stand in a surah header's number cell
--            (span.header-num: the surah's number, its count of ayahs);
--   nil      for any other number (a note, a translation's reference,
--            the contents page, any book that is not a Quran book).
-- Second value: the surah of the nearest element around them whose id
-- ends in surah-N (the engine puts a prefix in front of ids), if any.
function M.heldNumberKind(html)
    if type(html) ~= "string" or html == "" then return nil end
    local stack = {}  -- the open elements: their classes, their id
    local around      -- the open elements around the last digits
    local pos, len = 1, #html
    while pos <= len do
        local s, e = html:find("<[^>]*>", pos)
        if hasDigit(html:sub(pos, (s or len + 1) - 1)) then
            around = {}
            for i = 1, #stack do around[i] = stack[i] end
        end
        if not s then break end
        local tag = html:sub(s, e)
        if tag:sub(2, 2) == "/" then
            stack[#stack] = nil
        elseif tag:sub(-2) ~= "/>" and not tag:find("^<[!?]") then
            local class = tag:match('%sclass="([^"]*)"') or ""
            stack[#stack + 1] = {
                class = " " .. class:gsub("%s+", " ") .. " ",
                id = tag:match('%sid="([^"]*)"'),
            }
        end
        pos = e + 1
    end
    if not around then return nil end
    local kind, surah
    for i = #around, 1, -1 do
        local el = around[i]
        if not kind then
            if el.class:find(" ayah-number ", 1, true)
                or el.class:find(" ayah-mark ", 1, true) then
                kind = "ayah"
            elseif el.class:find(" header-num ", 1, true) then
                kind = "header"
            end
        end
        if not surah and el.id then
            surah = tonumber(el.id:match("surah%-(%d+)$"))
        end
    end
    return kind, surah
end

--- Whether the onGotoLink patch should intercept this href. Returns
-- kind, surah, ayah or nil. Marker anchors ("mark") are ALWAYS ours on
-- a quran book — even with the layer Off the tap must be swallowed
-- (show() does nothing then), or the stock footnote heuristic pops the
-- ayah block up. Baked noterefs ("note") stay the book's own popup
-- unless the layer is on AND the override setting captures them.
-- `link` is the reader's link table. Other links end at an ayah too (the
-- juz links of the book's own contents page, a link back from a note):
-- when the reader can name the tapped element and it is not an ayah
-- marker, the tap is not ours and the reader follows the link.
function M.wants(quran, href, link)
    local kind, s, a = M.parseHref(href)
    if not kind then return end
    if kind == "mark" then
        local class = M.linkClass(quran, link)
        if class and not (" " .. class .. " "):find(" ayah-mark-link ", 1, true) then
            return
        end
    end
    if kind == "note" then
        if M.mode(quran) == "off" then return end
        if not M.overrideBaked(quran) then return end
    end
    return kind, s, a
end

local function esc(s)
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

--- Direction of a piece of text by its first strong letter (the Unicode
-- "first strong" rule, cut down to what the translation packages hold):
-- "rtl" when that letter is Hebrew, Arabic, Syriac, Thaana, N'Ko or
-- another right-to-left script, else "ltr". Spaces, digits and
-- punctuation are skipped.
-- Why: MuPDF (the popup's engine) lays an RTL paragraph out wrong unless
-- its block says dir="rtl": left-aligned, end punctuation on the wrong
-- side, and the word after a zero-width non-joiner jumps to the far end
-- (most ayahs of the Persian, Dari and Kurdish editions). MuPDF has no
-- dir="auto", and the packages carry no direction field yet.
function M.textDir(s)
    if type(s) ~= "string" then return "ltr" end
    local i, n = 1, #s
    while i <= n do
        local b = s:byte(i)
        if b < 0x80 then
            -- ASCII: a letter decides, everything else is neutral
            if (b >= 0x41 and b <= 0x5A) or (b >= 0x61 and b <= 0x7A) then
                return "ltr"
            end
            i = i + 1
        elseif b < 0xC0 then
            i = i + 1                      -- stray continuation byte
        elseif b < 0xE0 then
            -- U+0080..U+07FF
            local cp = (b % 0x20) * 0x40 + ((s:byte(i + 1) or 0x80) % 0x40)
            if cp >= 0x0590 then return "rtl" end   -- Hebrew .. N'Ko
            -- letters from U+00C0 up (Latin, Greek, Cyrillic, Armenian);
            -- the multiplication and division signs and the combining
            -- marks are neutral
            if cp >= 0x00C0 and cp ~= 0x00D7 and cp ~= 0x00F7
                and not (cp >= 0x0300 and cp <= 0x036F) then
                return "ltr"
            end
            i = i + 2
        elseif b < 0xF0 then
            -- U+0800..U+FFFF
            local cp = (b % 0x10) * 0x1000
                + ((s:byte(i + 1) or 0x80) % 0x40) * 0x40
                + ((s:byte(i + 2) or 0x80) % 0x40)
            if cp == 0x200F then return "rtl" end   -- right-to-left mark
            if cp == 0x200E then return "ltr" end   -- left-to-right mark
            if cp == 0xFD3E or cp == 0xFD3F or cp == 0xFEFF then
                i = i + 3                  -- ornate parentheses, BOM: neutral
            elseif (cp >= 0x0800 and cp <= 0x08FF)      -- Samaritan .. Arabic Extended-A
                or (cp >= 0xFB1D and cp <= 0xFDFF)      -- Hebrew, Arabic presentation forms
                or (cp >= 0xFE70 and cp <= 0xFEFC) then -- Arabic presentation forms B
                return "rtl"
            elseif (cp >= 0x2000 and cp <= 0x2BFF)      -- punctuation and symbols
                or (cp >= 0x3000 and cp <= 0x303F)      -- CJK punctuation
                or (cp >= 0xFE10 and cp <= 0xFE6F)      -- vertical and small forms
                or (cp >= 0xFF00 and cp <= 0xFF20) then -- fullwidth punctuation and digits
                i = i + 3
            else
                return "ltr"
            end
        else
            -- U+10000 and up: two ranges are set aside for RTL scripts
            local cp = (b % 0x08) * 0x40000
                + ((s:byte(i + 1) or 0x80) % 0x40) * 0x1000
                + ((s:byte(i + 2) or 0x80) % 0x40) * 0x40
                + ((s:byte(i + 3) or 0x80) % 0x40)
            if (cp >= 0x10800 and cp <= 0x10FFF)
                or (cp >= 0x1E800 and cp <= 0x1EFFF) then
                return "rtl"
            end
            return "ltr"
        end
    end
    return "ltr"
end

-- ' dir="rtl"' for right-to-left text, "" otherwise (an absent dir is
-- what every LTR block had before, so nothing changes for those).
local function dirAttr(s)
    return M.textDir(s) == "rtl" and ' dir="rtl"' or ""
end

--- The popup HTML for a content layer; nil = nothing available (the
-- caller shows the honest notification). surah/hafs are Hafs-numbered
-- (data keys, design invariant D8).
function M.contentHtml(quran, mode, surah, hafs)
    local name = quran.surahName and quran:surahName(surah)
        or tostring(surah)
    -- plain divs, NOT <section>/<title>: FootnoteWidget's stock CSS
    -- inlines section titles into the body (footnote-shaped markup)
    local head = string.format("<div><b>%s %d:%d</b></div>",
        esc(name), surah, hafs)
    if mode == "translation" then
        -- ALL enabled roster translations, in roster order, each
        -- labeled ABOVE its text (a trailing label hid below the fold
        -- on long ayahs, and with several entries it was ambiguous)
        local qt = quran._textModule and quran:_textModule()
        local conn = qt and qt.ensureDb and qt.ensureDb(quran)
        if not conn then return end
        local ts = qt.enabledTranslations(quran, conn, surah, hafs)
        if not ts or #ts == 0 then return end
        local parts = { "<div>", head }
        -- each block gets its own direction: an Urdu or Persian edition
        -- next to an English one must not drag the other along
        for i, t in ipairs(ts) do
            parts[#parts + 1] = string.format(
                '<div%s%s><i>%s</i></div><div%s>%s</div>',
                i > 1 and ' style="margin-top: 0.4em"' or "",
                dirAttr(t.name), esc(t.name),
                dirAttr(t.text), esc(t.text))
        end
        parts[#parts + 1] = "</div>"
        return table.concat(parts)
    elseif mode == "tafsir" then
        -- preferred tafsir → the single installed one; needs the
        -- headless fetch (pre-rawSdcv KOReader gets the notification)
        local actions = quran._actionsModule and quran:_actionsModule()
        local res = actions and actions.detectResources
            and actions.detectResources(quran)
        local tafsirs = res and res.tafsir or {}
        if #tafsirs == 0 or not quran._rawDefinition then return end
        local dict = tafsirs[1]
        local preferred = quran.settings
            and quran.settings:readSetting("preferred_tafsir")
        for _i, n in ipairs(tafsirs) do
            if n == preferred then dict = n break end
        end
        local keys = quran._ayahDictKeys and quran:_ayahDictKeys(surah, hafs)
            or { string.format("%d:%d", surah, hafs) }
        local ok, def = pcall(function()
            return quran:_rawDefinition(dict, keys)
        end)
        if not (ok and def) then return end
        if quran._stripEntryHeader then
            def = quran:_stripEntryHeader(def)
        end
        return string.format("<div>%s<div><i>%s</i></div>%s</div>",
            head, esc(dict), def)
    end
end

--- Open the marker popup for a tapped anchor. surah/book_ayah come in
-- BOOK numbering (the ids are baked per riwayah); converted to Hafs
-- for every data lookup. Returns true (the tap is handled).
function M.show(quran, surah, book_ayah)
    local mode = M.mode(quran)
    logger.info("quran.koplugin: marker tap", surah, book_ayah, mode)
    if mode == "off" then
        return true  -- swallowed: the self-jump is pointless and the
                      -- stock footnote heuristic must never see it
    end
    local hafs = quran._warshToHafs
        and quran:_warshToHafs(surah, book_ayah) or book_ayah
    if mode == "card" then
        local ap = quran._ayahPopupModule and quran:_ayahPopupModule()
        if not (ap and ap.show and ap.show(quran, surah, hafs)) then
            quran:openAyahPopup(surah, hafs)
        end
        return true
    end
    local html = M.contentHtml(quran, mode, surah, hafs)
    if not html then
        local Notification = require("ui/widget/notification")
        UIManager:show(Notification:new{
            text = _("Marker layer: no content available for this ayah."),
        })
        return true
    end
    local FootnoteWidget = require("ui/widget/footnotewidget")
    local Screen = require("device").screen
    local doc = quran.ui and quran.ui.document
    local popup
    popup = FootnoteWidget:new{
        html = html,
        doc_font_name = quran.ui and quran.ui.font
            and quran.ui.font.font_face or nil,
        doc_font_size = doc and doc.configurable
            and Screen:scaleBySize(doc.configurable.font_size) or nil,
        doc_margins = doc and doc.getPageMargins
            and doc:getPageMargins() or nil,
        -- ReaderUI as the event dialog, exactly like stock footnote
        -- popups: scroll redraws target it (nil = crash on the second
        -- page, scrollhtmlwidget.lua:182, device 2026-07-27) and
        -- hold-release routes LookupWord/LookupWikipedia through it
        -- (the native selection = dictionary-popup behavior)
        dialog = quran.ui and (quran.ui.dialog or quran.ui) or nil,
        on_tap_close_callback = function() end,
    }
    -- The sheet lets go of its field whichever way it closes (KOReader
    -- sends every closed window CloseWidget), so closing the book closes
    -- a sheet that is still open, and only such a one (_closeStrayDialogs).
    local own_close = popup.onCloseWidget
    popup.onCloseWidget = function(w, ...)
        if quran._marker_popup == w then quran._marker_popup = nil end
        if own_close then return own_close(w, ...) end
    end
    quran._marker_popup = popup
    UIManager:show(popup)
    return true
end

return M
