--[[--
quran_popupfont.lua: the right fonts in KOReader's note popup, while a Quran
book is open (2026-11-19).

Why. KOReader draws its note popup with another engine than the book:
MuPDF's HTML engine. (The footnote popup of a book, and the plugin's own
marker popups, which use the same widget.) That engine reads no stylesheet
of the book. It sets all text in Noto Sans and takes a letter that font
lacks from one fixed chain, whatever the script or the language: a CJK
font, then FreeSerif, then a symbol font, then an empty box. So in a note
Arabic, Urdu and Persian are drawn in FreeSerif, Bengali and Hindi too,
and the two signs for "peace be upon him" and "exalted is He" (U+FDFA,
U+FDFB) are empty boxes on every KOReader build. A book cannot choose the
popup's font. (KOReader's own "Use book font in popups" names a font file
by its path, which newer MuPDF versions refuse; and the Quran font is the
wrong face for a note anyway.)

What this does. KOReader ships Noto Naskh Arabic, Noto Sans Bengali UI and
Noto Sans Devanagari UI in its own fonts folder. While a Quran book is
open, the text of a popup gets a span around every run of one of those
scripts, a few lines of stylesheet that name the font for each kind of
span, and KOReader's fonts folder as the popup's resource folder, from
which the engine may load a font on every MuPDF version. Latin text stays
as it is. Nothing is copied or written anywhere.

How. KOReader's footnote widget builds its HTML widget itself and passes no
resource folder. So its init is wrapped once per KOReader session: the
wrapper changes the widget's html and adds to its css field (which the
widget appends to its own stylesheet), and for the length of the widget's
own init the HTML widget class carries the resource folder as a default.
The wrapper asks at every popup whether a Quran book is open and whether
the reader has switched this off (Setup menu); otherwise, and on any fault,
it calls KOReader's own init untouched. If a KOReader version changes the
widget so that none of this fits, the popup is drawn as it always was.

KOReader's plugin interface has no stability guarantee: keep this module
small, and test it on stable and nightly after a change (the plugin's
real-app scenario for the popup).
GPL-3.0.
]]

local logger = require("logger")

local M = {}

-- [popup-font] pure helpers; the harness extracts this block by its
-- markers and runs it without KOReader, so keep it free of upvalues.

-- One entry per script: the class of its spans, a family name of our own
-- (the engine knows only what the stylesheet declares), the font files
-- inside KOReader's fonts folder, and the code point ranges.
local SCRIPTS = {
    {
        class = "qpf-ar", family = "QuranPopupArabic",
        file = "noto/NotoNaskhArabic-Regular.ttf", bold = "noto/NotoNaskhArabic-Bold.ttf",
        ranges = { { 0x0600, 0x06FF }, { 0x0750, 0x077F }, { 0x08A0, 0x08FF },
                   { 0xFB50, 0xFDFF }, { 0xFE70, 0xFEFC } },
    },
    {
        class = "qpf-bn", family = "QuranPopupBengali",
        file = "noto/NotoSansBengaliUI-Regular.ttf", bold = "noto/NotoSansBengaliUI-Bold.ttf",
        ranges = { { 0x0980, 0x09FF } },
    },
    {
        class = "qpf-dv", family = "QuranPopupDevanagari",
        file = "noto/NotoSansDevanagariUI-Regular.ttf", bold = "noto/NotoSansDevanagariUI-Bold.ttf",
        ranges = { { 0x0900, 0x097F }, { 0xA8E0, 0xA8FF } },
    },
}

-- The code point at byte `pos` of a UTF-8 string, and its length in bytes.
-- A byte that starts no valid sequence counts as one character (U+FFFD).
local function decode(s, pos)
    local b = s:byte(pos)
    if b < 0x80 then return b, 1 end
    local size, cp
    if b >= 0xF0 and b <= 0xF4 then size, cp = 4, b - 0xF0
    elseif b >= 0xE0 and b <= 0xEF then size, cp = 3, b - 0xE0
    elseif b >= 0xC2 and b <= 0xDF then size, cp = 2, b - 0xC0
    else return 0xFFFD, 1 end
    for i = 1, size - 1 do
        local c = s:byte(pos + i)
        if not c or c < 0x80 or c > 0xBF then return 0xFFFD, 1 end
        cp = cp * 64 + (c - 0x80)
    end
    return cp, size
end

-- What a character is for the runs: the index of its script in `scripts`;
-- 0 for a character that may stand INSIDE a run of any script (a space,
-- a mark, a joiner, a digit, common punctuation); nil for any other
-- character (a Latin letter, markup characters), which ends a run.
local function kindOf(cp, scripts)
    for i = 1, #scripts do
        local ranges = scripts[i].ranges
        for j = 1, #ranges do
            if cp >= ranges[j][1] and cp <= ranges[j][2] then return i end
        end
    end
    if cp == 0x20 or cp == 0x0A or cp == 0x09 or cp == 0xA0 then return 0 end
    if cp >= 0x30 and cp <= 0x39 then return 0 end                 -- digits
    if cp == 0x21 or cp == 0x22 or (cp >= 0x27 and cp <= 0x2F) or cp == 0x3A
        or cp == 0x3F or cp == 0x5B or cp == 0x5D then return 0 end -- ! " ' ( ) * + , - . / : ? [ ]
    if cp >= 0x0300 and cp <= 0x036F then return 0 end             -- combining marks
    if cp >= 0x200C and cp <= 0x200F then return 0 end             -- joiners, direction marks
    if cp >= 0x2010 and cp <= 0x2027 then return 0 end             -- dashes, quotes, ellipsis
    if cp == 0x00AB or cp == 0x00BB then return 0 end              -- guillemets
    if cp == 0x0964 or cp == 0x0965 then return 0 end              -- danda (shared by Indic scripts)
    return nil
end

-- A stretch of text (no markup in it) with a span around every run of one
-- script. A run starts and ends with a character of its script; between
-- them stand only characters of that script and neutral ones. `used`
-- collects the scripts met, by index.
local function wrapText(text, scripts, used)
    local out, n = {}, 0
    local len = #text
    local pos, plain_from = 1, 1
    local run, run_start, run_end
    local function close()
        if plain_from < run_start then
            n = n + 1; out[n] = text:sub(plain_from, run_start - 1)
        end
        n = n + 1
        out[n] = '<span class="' .. scripts[run].class .. '">' .. text:sub(run_start, run_end) .. "</span>"
        used[run] = true
        plain_from = run_end + 1
        run = nil
    end
    while pos <= len do
        local cp, size = decode(text, pos)
        local kind = kindOf(cp, scripts)
        if run and kind ~= 0 and kind ~= run then close() end
        if kind and kind > 0 then
            if not run then run, run_start = kind, pos end
            run_end = pos + size - 1
        end
        pos = pos + size
    end
    if run then close() end
    if n == 0 then return text end
    if plain_from <= len then n = n + 1; out[n] = text:sub(plain_from) end
    return table.concat(out)
end

-- The end of the markup that starts with "<" at `lt`: a comment, a CDATA
-- section, a processing instruction, or a tag (a ">" inside a quoted
-- attribute value does not end it). nil when it never ends.
local function markupEnd(html, lt)
    if html:sub(lt, lt + 3) == "<!--" then
        local _a, b = html:find("-->", lt + 4, true)
        return b
    elseif html:sub(lt, lt + 8) == "<![CDATA[" then
        local _a, b = html:find("]]>", lt + 9, true)
        return b
    elseif html:sub(lt, lt + 1) == "<?" then
        local _a, b = html:find("?>", lt + 2, true)
        return b
    end
    local pos, len = lt + 1, #html
    while pos <= len do
        local c = html:sub(pos, pos)
        if c == ">" then
            return pos
        elseif c == '"' or c == "'" then
            pos = html:find(c, pos + 1, true)
            if not pos then return nil end
        end
        pos = pos + 1
    end
    return nil
end

-- The whole snippet: the text between the tags is wrapped, every tag,
-- comment and section is copied as it is, and so is the content of a
-- style or script element. Markup that does not end is copied as it is
-- from there on. Returns the new snippet and the scripts met (a list, in
-- the order of `scripts`); the very same string when nothing was met.
local function wrapScripts(html, scripts)
    local out, n = {}, 0
    local used = {}
    local pos, len = 1, #html
    local raw_until  -- the end tag that closes a style or script element
    while pos <= len do
        local lt = html:find("<", pos, true)
        if not lt then
            n = n + 1; out[n] = raw_until and html:sub(pos) or wrapText(html:sub(pos), scripts, used)
            break
        end
        if lt > pos then
            local text = html:sub(pos, lt - 1)
            n = n + 1; out[n] = raw_until and text or wrapText(text, scripts, used)
        end
        local gt = markupEnd(html, lt)
        if not gt then
            n = n + 1; out[n] = html:sub(lt)
            break
        end
        local tag = html:sub(lt, gt)
        n = n + 1; out[n] = tag
        if raw_until then
            if tag:lower():find("^</" .. raw_until .. "[%s>]") then raw_until = nil end
        else
            local name = tag:match("^<([%a][%w:]*)")
            name = name and name:lower()
            if (name == "style" or name == "script") and not tag:find("/>$") then raw_until = name end
        end
        pos = gt + 1
    end
    local list = {}
    for i = 1, #scripts do
        if used[i] then list[#list + 1] = scripts[i] end
    end
    if #list == 0 then return html, list end
    return table.concat(out), list
end

-- The stylesheet lines for the scripts met. `has_bold[file]` says whether
-- a bold file is there. (No "<" or ">" in it: the engine reads a
-- stylesheet inside the page.)
local function fontCss(list, has_bold)
    local css = {}
    for i = 1, #list do
        local s = list[i]
        css[#css + 1] = string.format("@font-face { font-family: '%s'; src: url('%s'); }", s.family, s.file)
        if has_bold and has_bold[s.bold] then
            css[#css + 1] = string.format(
                "@font-face { font-family: '%s'; src: url('%s'); font-weight: bold; }", s.family, s.bold)
        end
        css[#css + 1] = string.format(".%s { font-family: '%s', 'Noto Sans'; }", s.class, s.family)
    end
    return table.concat(css, "\n")
end
-- [/popup-font]

--- The switch (Setup menu); on unless the reader turned it off.
function M.isOn(quran)
    return not (quran and quran.settings and quran.settings:isFalse("popup_script_fonts"))
end

-- KOReader's fonts folder and which of our font files it holds. Looked
-- up once per KOReader session (kept outside this module's own table,
-- because KOReader loads the module anew for every book).
local function fontsFolder()
    local found = package.loaded["quran_popupfont_fonts"]
    if found ~= nil then return found or nil end
    found = false
    local ok, err = pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        local util = require("ffi/util")
        local dir = util.realpath("./fonts")
        if not dir then return end
        local scripts, has_bold = {}, {}
        for _i, s in ipairs(SCRIPTS) do
            if lfs.attributes(dir .. "/" .. s.file, "mode") == "file" then
                scripts[#scripts + 1] = s
                has_bold[s.bold] = lfs.attributes(dir .. "/" .. s.bold, "mode") == "file"
            end
        end
        if #scripts > 0 then found = { dir = dir, scripts = scripts, has_bold = has_bold } end
    end)
    if not ok then logger.info("quran.koplugin: popup fonts: no fonts folder:", tostring(err)) end
    package.loaded["quran_popupfont_fonts"] = found
    return found or nil
end

-- The plugin of the book that is open now, when it is a Quran book
local function openQuranBook()
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok and type(ReaderUI) == "table" and ReaderUI.instance or nil
    local quran = ui and ui.quran
    if quran and quran._is_quran_book == true then return quran end
    return nil
end

--- Get a popup ready, before KOReader's own init builds it: spans in its
--- html, font lines in its css.
--- @return the resource folder the HTML widget needs, or nil when there
--- is nothing to do (the widget is then left exactly as it was)
function M.prepare(widget, quran, fonts)
    if type(widget) ~= "table" or type(widget.html) ~= "string" then return nil end
    quran = quran or openQuranBook()
    if not quran or not M.isOn(quran) then return nil end
    fonts = fonts or fontsFolder()
    if not fonts then return nil end
    local html, list = wrapScripts(widget.html, fonts.scripts)
    if #list == 0 then return nil end
    widget.html = html
    local css = fontCss(list, fonts.has_bold)
    widget.css = (type(widget.css) == "string" and widget.css ~= "") and (widget.css .. "\n" .. css) or css
    return fonts.dir
end

--- Wrap the footnote widget's init, once per KOReader session.
--- @return true when the wrapper is (already) in place
function M.install()
    local ok, FootnoteWidget = pcall(require, "ui/widget/footnotewidget")
    if not ok or type(FootnoteWidget) ~= "table" or type(FootnoteWidget.init) ~= "function" then
        return false
    end
    if rawget(FootnoteWidget, "_quran_popup_font") then return true end
    local ok2, ScrollHtmlWidget = pcall(require, "ui/widget/scrollhtmlwidget")
    if not ok2 or type(ScrollHtmlWidget) ~= "table" then return false end
    local own_init = FootnoteWidget.init
    FootnoteWidget._quran_popup_font = true
    FootnoteWidget.init = function(self, ...)
        local ready, dir = pcall(M.prepare, self)
        if not ready then
            logger.info("quran.koplugin: popup fonts: left as it was:", tostring(dir))
            dir = nil
        end
        if not dir then return own_init(self, ...) end
        -- The widget builds its HTML widget itself and passes no resource
        -- folder: for the length of its init the class carries ours.
        local before = rawget(ScrollHtmlWidget, "html_resource_directory")
        ScrollHtmlWidget.html_resource_directory = dir
        local built, err = pcall(own_init, self, ...)
        ScrollHtmlWidget.html_resource_directory = before
        if not built then error(err, 0) end
    end
    return true
end

return M
