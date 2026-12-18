--[[--
quran_popupfont.lua: the right fonts in KOReader's note popup and its
dictionary popup, while a Quran book is open (2026-11-19; the dictionary
popup 2026-11-20). Since 2026-12-18 that means a Quran book of ours; over
any other book only a dictionary popup the plugin itself opened there (a
tafsir entry, a word's entry, an overview) gets them.

Why. KOReader draws its note popup with another engine than the book:
MuPDF's HTML engine. (The footnote popup of a book, and the plugin's own
marker popups, which use the same widget. The dictionary popup, when it
shows an entry as HTML, uses the same engine too.) That engine reads no stylesheet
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

The dictionary popup passes its entry, its stylesheet and the dictionary's
resource folder to the HTML widget's setContent, for the first entry and
for every entry the reader steps to. So setContent is wrapped once per
session; the wrapper acts only for a dictionary popup, and only when the
dictionary brings neither a stylesheet nor a resource folder of its own
(such a dictionary has chosen its own look). It changes only what that
one call passes on: the popup's fields and its results stay as KOReader
made them, because the plugin reads the entries' own text (the root line,
the ref comment) for its buttons. The same switch turns it off.

Which Arabic font. On KOReader's older engine (MuPDF 1.27, the stable
release v2026.07.1) a vowelled word drawn in Noto Naskh Arabic comes back
cut into pieces in the text the engine hands KOReader, so a finger held on
the word looks up a piece; MuPDF 1.28 keeps it whole. So at the first popup
of a Quran book the module draws a short vowelled phrase in Noto Naskh
Arabic, off screen, and counts the words that come back (engineKeepsWords).
Where they stay whole, both popups get Noto Naskh Arabic for Arabic, and
the Bengali and Devanagari fonts. Where they do not, or the test fails,
the module gives a font to the two signs of blessing alone (U+FDFA,
U+FDFB, which KOReader would draw as empty boxes; a sign on its own cannot
be cut) and leaves every other character as KOReader draws it: measured
on MuPDF 1.27, any other font change there, Noto Sans Arabic UI and the
Bengali and Devanagari fonts included, cut more held words than
KOReader's own fallback does. The answer is kept for the session.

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
-- inside KOReader's fonts folder, and the code point ranges. On an engine
-- that cuts held words (scriptsFor below) only an entry with cut_ranges
-- stays, with those ranges: Arabic, for the two signs of blessing alone.
local SCRIPTS = {
    {
        class = "qpf-ar", family = "QuranPopupArabic",
        file = "noto/NotoNaskhArabic-Regular.ttf", bold = "noto/NotoNaskhArabic-Bold.ttf",
        ranges = { { 0x0600, 0x06FF }, { 0x0750, 0x077F }, { 0x08A0, 0x08FF },
                   { 0xFB50, 0xFDFF }, { 0xFE70, 0xFEFC } },
        cut_ranges = { { 0xFDFA, 0xFDFB } },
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

-- Whether the entry a dictionary popup is about to draw is one for the
-- fonts: the popup shows it as HTML, `body` is the popup's own text,
-- and neither the dictionary (its result) nor the call brings a
-- stylesheet or a resource folder of its own. A dictionary that brings
-- one has chosen its own look and is left alone.
local function dictEntryWanted(popup, body, resdir)
    if type(popup) ~= "table" or type(body) ~= "string" then return false end
    if popup.is_html ~= true or body ~= popup.definition then return false end
    if resdir ~= nil or popup.css ~= nil or popup.dictionary_resource_directory ~= nil then return false end
    local results, index = popup.results, popup.dict_index
    if type(results) ~= "table" or type(index) ~= "number" then return false end
    local result = results[index]
    if type(result) ~= "table" or result.is_html ~= true then return false end
    return result.css == nil and result.dictionary_resource_directory == nil
end

-- The engine test. KOReader's older engine (MuPDF 1.27, KOReader stable
-- v2026.07.1) cuts a vowelled Arabic word drawn in Noto Naskh Arabic into
-- pieces in the text it hands KOReader, so a finger held on the word looks
-- up a piece; MuPDF 1.28 keeps it whole. The test draws this phrase (four
-- vowelled words, with a sukun and a superscript alef as the Quran writes
-- them) and counts the words that come back.
local TEST_PHRASE = "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ"

-- How many words a plain text has
local function wordCount(text)
    local n = 0
    for _w in text:gmatch("%S+") do n = n + 1 end
    return n
end

-- How many words a page has, as KOReader's binding hands them back: a list
-- of lines, each a list of word boxes with a `word` field
local function pageWordCount(lines)
    if type(lines) ~= "table" then return 0 end
    local n = 0
    for _l, line in ipairs(lines) do
        if type(line) == "table" then
            for _w, w in ipairs(line) do
                if type(w) == "table" and type(w.word) == "string" and w.word:find("%S") then n = n + 1 end
            end
        end
    end
    return n
end

-- Whether the engine kept every word of the phrase whole
local function keepsWordsWhole(lines, phrase)
    local want = wordCount(phrase)
    return want > 0 and pageWordCount(lines) == want
end

-- The test page: the phrase in the font named by its path inside
-- KOReader's fonts folder (the folder is the page's resource folder)
local function testHtml(phrase, file)
    return "<html><head><style>@font-face { font-family: 'QuranPopupTest'; src: url('" .. file .. "'); }"
        .. " @page { margin: 0; } body { margin: 0; font-family: 'QuranPopupTest'; }</style></head>"
        .. '<body><p dir="rtl">' .. phrase .. "</p></body></html>"
end

-- The scripts for this engine: all of them where held words stay whole;
-- where they are cut, only the entries that have cut_ranges, each with
-- those ranges alone (Arabic: the two signs of blessing). Every other
-- character is then left as KOReader draws it.
local function scriptsFor(scripts, whole)
    if whole then return scripts end
    local out = {}
    for _i, s in ipairs(scripts) do
        if s.cut_ranges then
            local c = {}
            for k, v in pairs(s) do c[k] = v end
            c.ranges = s.cut_ranges
            out[#out + 1] = c
        end
    end
    return out
end
-- [/popup-font]

--- The switch (Setup menu); on unless the reader turned it off.
function M.isOn(quran)
    return not (quran and quran.settings and quran.settings:isFalse("popup_script_fonts"))
end

--- Whether this engine keeps a vowelled Arabic word whole when it is drawn
--- in Noto Naskh Arabic (see TEST_PHRASE). Asked once per KOReader session,
--- by the first popup of a Quran book that needs the fonts, and remembered
--- (outside this module's table, as the fonts folder is). Any fault counts
--- as "no": then only the two signs of blessing get a font.
function M.engineKeepsWords(dir)
    local known = package.loaded["quran_popupfont_whole"]
    if known ~= nil then return known end
    local okt, time = pcall(require, "ui/time")
    local t0 = okt and type(time) == "table" and time.now and time.now() or nil
    local ok, res = pcall(function()
        local Mupdf = require("ffi/mupdf")
        local doc = Mupdf.openDocumentFromText(testHtml(TEST_PHRASE, SCRIPTS[1].file), "html", dir)
        local read, lines = pcall(function()
            doc:layoutDocument(800, 400, 24)
            local page = doc:openPage(1)
            local l = page:getPageText()
            page:close()
            return l
        end)
        doc:close()
        if not read then error(lines, 0) end
        return keepsWordsWhole(lines, TEST_PHRASE), pageWordCount(lines)
    end)
    local whole = ok and res == true
    local ms = t0 and time.to_ms(time.since(t0)) or nil
    package.loaded["quran_popupfont_whole"] = whole
    package.loaded["quran_popupfont_test_ms"] = ms
    logger.info("quran.koplugin: popup fonts: the engine keeps held Arabic words whole:", whole,
        ok and "" or ("(test failed: " .. tostring(res) .. ")"), ms and string.format("%.1f ms", ms) or "")
    return whole
end

-- KOReader's fonts folder and which of our font files it holds, with the
-- scripts this engine gets (scriptsFor). Looked up once per KOReader session
-- (kept outside this module's own table, because KOReader loads the module
-- anew for every book), at the first popup that needs it.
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
        for _i, s in ipairs(scriptsFor(SCRIPTS, M.engineKeepsWords(dir))) do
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

-- The plugin of the book that is open now: when it is a Quran book of
-- ours, or, over any other book, for a dictionary popup the plugin itself
-- treats (popup._quran_own, set where the popup's buttons are built: the
-- window of a lookup the plugin started there). With no book open there
-- is no reader to ask, and nothing is done.
local function openQuranBook(popup)
    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
    local ui = ok and type(ReaderUI) == "table" and ReaderUI.instance or nil
    local quran = ui and ui.quran
    if not quran then return nil end
    if quran._is_quran_book == true then return quran end
    if type(popup) == "table" and popup._quran_own == true then return quran end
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

--- Get an entry of KOReader's dictionary popup ready, just before the
--- popup's HTML widget hands it to the engine: spans in its text, font
--- lines after its stylesheet, KOReader's fonts folder as its resource
--- folder. Nothing of the popup or of its results is changed (the plugin
--- reads the entries' own text for its buttons): only what this one call
--- passes on.
--- @return body, css and resource folder to pass on instead, or nil when
--- there is nothing to do (the call then goes on exactly as it was)
function M.prepareDict(popup, body, css, resdir, quran, fonts)
    if not dictEntryWanted(popup, body, resdir) then return nil end
    quran = quran or openQuranBook(popup)
    if not quran or not M.isOn(quran) then return nil end
    fonts = fonts or fontsFolder()
    if not fonts then return nil end
    local html, list = wrapScripts(body, fonts.scripts)
    if #list == 0 then return nil end
    local add = fontCss(list, fonts.has_bold)
    return html, (type(css) == "string" and css ~= "") and (css .. "\n" .. add) or add, fonts.dir
end

-- The arguments of the HTML widget's setContent, by name and in their
-- order, as every KOReader from v2025.04 to the nightly of 2026-11 has
-- them. The wrapper below changes the second, the third and the last.
-- When a KOReader names or orders them otherwise, it is not put in place.
local SET_CONTENT_ARGS = { "self", "body", "css", "default_font_size", "is_xhtml",
                           "no_css_fixes", "html_resource_directory" }

local function setContentAsKnown(fn)
    if type(fn) ~= "function" then return false end
    local ok, known = pcall(function()
        local info = debug.getinfo(fn, "u")
        if info and info.nparams and info.nparams ~= #SET_CONTENT_ARGS then return false end
        if info and info.isvararg then return false end
        for i, want in ipairs(SET_CONTENT_ARGS) do
            local name = debug.getlocal(fn, i)
            -- a build without names: the count of arguments decides
            if name == nil then return info ~= nil and info.nparams == #SET_CONTENT_ARGS end
            if name ~= want then return false end
        end
        return true
    end)
    return ok and known == true
end

-- pcall's results: true and the call's own results packed, or false and
-- the error
local function drawnWith(ok, ...)
    if ok then return true, { n = select("#", ...), ... } end
    return false, (...)
end

--- Wrap the HTML widget's setContent, once per KOReader session, for the
--- dictionary popup. Every entry the popup draws passes through it: the
--- first one, every result the reader steps to, and an entry the popup
--- draws anew (a larger window, the plugin's text mode turned off). Any
--- other HTML widget (a note popup, another plugin's window) is passed
--- on untouched. On any fault, KOReader's own call with its own values.
--- @return true when the wrapper is (already) in place
function M.installDict()
    local ok, HtmlBoxWidget = pcall(require, "ui/widget/htmlboxwidget")
    if not ok or type(HtmlBoxWidget) ~= "table" then return false end
    if rawget(HtmlBoxWidget, "_quran_popup_font") then return true end
    local ok2, DictQuickLookup = pcall(require, "ui/widget/dictquicklookup")
    if not ok2 or type(DictQuickLookup) ~= "table" then return false end
    local own = rawget(HtmlBoxWidget, "setContent")
    if not setContentAsKnown(own) then
        logger.info("quran.koplugin: popup fonts: the HTML widget is not as this plugin knows it; dictionary popups are left as they are")
        return false
    end
    HtmlBoxWidget._quran_popup_font = true
    HtmlBoxWidget.setContent = function(self, body, css, default_font_size, is_xhtml, no_css_fixes,
                                        html_resource_directory, ...)
        local popup = type(self) == "table" and self.dialog or nil
        if popup ~= nil and getmetatable(popup) == DictQuickLookup then
            local ready, b, c, d = pcall(M.prepareDict, popup, body, css, html_resource_directory)
            if not ready then
                logger.info("quran.koplugin: popup fonts: dictionary entry left as it was:", tostring(b))
            elseif b then
                local drawn, out = drawnWith(pcall(own, self, b, c, default_font_size, is_xhtml,
                                                   no_css_fixes, d, ...))
                if drawn then return unpack(out, 1, out.n) end
                logger.info("quran.koplugin: popup fonts: dictionary entry drawn as KOReader draws it:", tostring(out))
            end
        end
        return own(self, body, css, default_font_size, is_xhtml, no_css_fixes, html_resource_directory, ...)
    end
    return true
end

return M
