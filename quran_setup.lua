--[[--
quran_setup.lua: the setup checks. Each check can say whether it is done
and can do it, so the same code serves an automatic check, a row in the
Setup menu and, later, a guided first run (the shape of KOAssistant's
setup wizard: steps that know whether they are already set up).

Check 1, the book style guard (2026-11-11).

Our books need KOReader's "Embedded Style" and "Embedded Fonts" switched
on: the Quran text is only correct in the book's own font, and the layout
lives in the book's own stylesheet. KOReader has both on out of the box,
but a reader can make "off" the default for new books (a long-press in
the bottom menu). A Quran book opened for the first time then shows a
fallback font and a broken layout, while books opened earlier keep their
own saved "on" (found by the owner, 2026-11-10).

What the guard does, once per book:
  * Before the book is loaded (from the plugin's init, and again from
    KOReader's DocSettingsLoad event): if the book would open with the
    style or the fonts off and it is one of ours, both are set to on in
    the book's own settings. The first page is then already right and
    nothing is drawn twice. A book KOReader has opened before is
    recognised by its saved metadata; a new one by a look at the
    subject inside the EPUB file.
  * After the book is ready (ReaderReady): one of our books that could
    not be recognised that early is fixed now and opened again, so that
    KOReader builds its pages with the style on from the start.
  * Either way the reader is told once, and the book gets a mark in its
    own settings. From then on the guard never touches that book: a
    later manual "off" is the reader's choice.

The font weight (2026-11-19). The Quran fonts have one weight. With a font
weight other than 0, KOReader calculates thinner or thicker lines, and a
reader can make such a weight the default for new books (found by the
owner: a default of -1/2 made every new Quran book look thin and broken,
while books opened earlier kept their own 0). So, in the same step and
under the same rules: a Quran book that has no weight of its own yet and
would take such a default gets the weight 0 in its own settings, and the
reader is told. A weight the book already has saved is never touched: it
may be the reader's choice for that book. The Setup menu shows the open
book's weight and sets it to 0 on a tap.

The margins (2026-11-20). Two things are painted over the page, inside its
margins, and KOReader keeps no room for either:
  * the plugin's top bar (main.lua, _drawHeaderOverlay), at the top edge
    of the screen. At KOReader's stock top margin (15) the bar's text and
    the first line of a Quran book touch. KOReader does keep room for its
    own status bar at the bottom: it adds the bar's height to the bottom
    margin. The margin that holds the bar is the bar's height plus
    KOReader's medium margin, and it grows with the bar's font size.
  * KOReader's page numbers in the margin ("Show stable page numbers in
    margin", ReaderPageMap). Each is a white box that reaches from the
    screen's edge as far as the side margin less one space, but never
    less far than one digit and one space. So at a narrow side margin the
    box reaches into the text (4 dots at the stock 10 on a 1072x1448
    screen at 300 dpi, label font 14), and our Arabic text also puts ink
    a few dots past its own edge (up to 4 measured). The margin that holds
    the box is KOReader's smallest label: one digit with a space on each
    side (16 there), so that the box stands one space from the text, as
    KOReader lays it out at every wider margin.
So, in the same step and under the same rules: while the top bar is on, a
Quran book with no top margin of its own that would take one too small
for the bar gets the one that holds it; while the page numbers would be
shown in its margin, a Quran book with no side margins of its own that
would take sides too small for them gets both sides raised (a larger side
is kept). This happens only before the book is loaded, so the book is
laid out once, with the new margins: changing a margin after loading lays
the whole book out again (the reason an automatic top margin was removed
in July). A book the plugin cannot recognise that early is left as it
is. A margin the book already has saved is never touched. When the reader
switches the bar on or gives it a new font size and the open book's top
margin is too small, the plugin asks once (with the guard's switch on).
The Setup menu shows the open book's margins and sets what they need on a
tap, with one layout.

"One of ours" is narrower than the plugin's book detection: a subject
that is exactly "Quran" (the line our builder writes), or a book the
detection knows by its structure alone. A book that merely mentions the
Quran in its subject or description is left to its reader.

The guard only ever switches the style and the fonts ON, sets an
inherited weight to 0 and raises inherited margins that are too small,
only in the book's own settings, and never changes the reader's defaults.
Margins are only ever raised, never lowered.

Check 2, gestures: the screen lives in quran_gestures.lua; this file only
gives it a row in the Setup menu.

The fonts of the note popup (quran_popupfont.lua) have their switch here
too.
GPL-3.0.
]]

local logger = require("logger")
local _ = require("gettext")

local M = {}

-- [style-guard] pure helpers; the harness extracts this block by its
-- markers and runs it without KOReader, so keep it free of upvalues.

-- KOReader's own per-book keys for the two switches (0 = off, 1 = on)
local STYLE_KEY = "copt_embedded_css"
local FONTS_KEY = "copt_embedded_fonts"
-- KOReader's per-book key for the font weight: a step away from the
-- font's own weight (0 = as drawn)
local WEIGHT_KEY = "copt_font_base_weight"
-- KOReader's per-book keys for the margins: the top one, the side ones as
-- a pair { left, right }, and "Sync T/B Margins" (0 = off, 1 = on)
local TOP_KEY = "copt_t_page_margin"
local SIDES_KEY = "copt_h_page_margins"
local SYNC_KEY = "copt_sync_t_b_page_margins"
-- KOReader's key for the page numbers in the margin: in the book's
-- settings once it has been opened, else the reader's default
local LABELS_KEY = "pagemap_show_page_labels"
-- Room between the top bar and the first line, in KOReader's margin
-- units: its "medium" margin, the room it keeps at the sides by default
local BAR_ROOM = 10
-- The largest margin KOReader's margin menu offers
local MARGIN_MAX = 140
-- Our mark in the book's own settings: the guard has seen this book
local FLAG = "quran_style_guard"

-- The test the plugin's book detection applies to a loaded book's
-- metadata: subject or description holds "Quran" somewhere. Broad on
-- purpose there; too broad for changing a book's settings.
local function isQuranMeta(keywords, description)
    return (type(keywords) == "string" and keywords:find("Quran", 1, true) ~= nil)
        or (type(description) == "string" and description:find("Quran", 1, true) ~= nil)
end

-- One of OUR books by its metadata: a subject that is exactly "Quran",
-- the line our builder writes (crengine hands several subjects over one
-- per line). "Quranic studies" or a description that mentions the Quran
-- is somebody else's book, and its settings are not ours to change.
local function isOurSubject(keywords)
    if type(keywords) ~= "string" then return false end
    for line in keywords:gmatch("[^\n]+") do
        if line:match("^%s*(.-)%s*$") == "Quran" then return true end
    end
    return false
end

-- Ours, once the plugin's own detection has run: our subject line, or a
-- book the detection recognised by its structure alone (our older books
-- carry no subject and are known by their juz entries).
local function isOurBook(detected, keywords, description)
    if not detected then return false end
    return isOurSubject(keywords) or not isQuranMeta(keywords, description)
end

-- The value a switch will have when the book opens: the book's own saved
-- value, else the reader's default, else KOReader's stock value (on).
local function effective(saved, default)
    if saved ~= nil then return saved end
    if default ~= nil then return default end
    return 1
end

local function styleOn(css, fonts)
    return css == 1 and fonts == 1
end

-- The font weight a book would INHERIT: the reader's default, when the
-- book has no weight of its own saved and the default is a number other
-- than 0. nil when there is nothing to do. A weight saved in the book is
-- the book's own (a book opened before keeps it) and is never changed.
local function inheritedWeight(saved, default)
    if saved ~= nil then return nil end
    if type(default) == "number" and default ~= 0 then return default end
    return nil
end

-- A weight as the reader sees it in a sentence: "-0.5", "+1"
local function weightText(w)
    return string.format("%+g", w)
end

-- The smallest margin (KOReader's units, 0 to MARGIN_MAX) that is at
-- least `need` screen dots wide; `scale` turns a margin into screen dots
-- the way KOReader does (Screen:scaleBySize). MARGIN_MAX when none is.
local function smallestMargin(need, scale)
    for m = 0, MARGIN_MAX do
        if scale(m) >= need then return m end
    end
    return MARGIN_MAX
end

-- The top margin that holds the top bar and the room below it. `bar_h`
-- is the bar's height in screen dots.
local function fitTop(bar_h, scale)
    return smallestMargin(bar_h + scale(BAR_ROOM), scale)
end

-- How far KOReader's page number in the margin reaches from the screen's
-- edge (ReaderPageMap, updateVisibleLabels), at a side margin of
-- `margin_px` dots, with the label font's space and digit widths: as far
-- as the margin less one space, but at least one digit and one space (its
-- smallest label is a digit with a space on each side; the space at the
-- screen's edge stays blank, the rest is a white box). Returns that reach
-- and how far it goes into the text (0 when it stays in the margin).
local function labelBox(margin_px, space_w, digit_w)
    local width = math.max(margin_px, 2 * space_w + digit_w) - space_w
    return width, math.max(0, width - margin_px)
end

-- The side margin that holds that box one space away from the text, the
-- way KOReader lays it out at every margin at least as wide as its
-- smallest label.
local function fitSide(space_w, digit_w, scale)
    return smallestMargin(2 * space_w + digit_w, scale)
end

-- The top margin a book would INHERIT, when it is too small for the bar:
-- the reader's default, else KOReader's stock value. nil when there is
-- nothing to do: the book has a margin of its own saved, the bar is off
-- (`fit` nil), or the margin it would take already holds the bar.
local function inheritedTop(saved, default, stock, fit)
    if saved ~= nil or fit == nil then return nil end
    local m = (type(default) == "number") and default or stock
    if type(m) == "number" and m < fit then return m end
    return nil
end

-- A pair of side margins as KOReader keeps them ({ left, right }), as a
-- table of its own; nil for anything else
local function marginPair(v)
    if type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
        return { v[1], v[2] }
    end
    return nil
end

-- Both sides raised to at least `fit`; a larger side is kept
local function raisedSides(pair, fit)
    return { math.max(pair[1], fit), math.max(pair[2], fit) }
end

local function sameSides(a, b)
    a, b = marginPair(a), marginPair(b)
    return a ~= nil and b ~= nil and a[1] == b[1] and a[2] == b[2]
end

-- The side margins a book would INHERIT, when one of them is too small
-- for the page numbers: the reader's default pair, else KOReader's stock
-- pair. nil when there is nothing to do: the book has its own saved, the
-- page numbers are off (`fit` nil), or both sides already hold them.
local function inheritedSides(saved, default, stock, fit)
    if saved ~= nil or fit == nil then return nil end
    local pair = marginPair(default) or marginPair(stock)
    if pair and (pair[1] < fit or pair[2] < fit) then return pair end
    return nil
end

-- Will a book show KOReader's page numbers in its margin? The book's own
-- setting first, else the reader's default (ReaderPageMap:onReadSettings).
local function labelsOn(saved, default)
    if saved ~= nil then return saved == true end
    return default == true
end

-- What the Setup row would set for an open book: the top margin (nil:
-- keep it) and the side margins (nil: keep them). `fit_top` is nil when
-- the bar is off, `fit_side` when no page numbers are shown. Only ever
-- raised.
local function marginPlan(top, fit_top, sides, fit_side)
    local t
    if fit_top ~= nil and type(top) == "number" and top < fit_top then t = fit_top end
    local s
    sides = marginPair(sides)
    if fit_side ~= nil and sides and (sides[1] < fit_side or sides[2] < fit_side) then
        s = raisedSides(sides, fit_side)
    end
    return t, s
end

-- The package file's path, from META-INF/container.xml
local function containerOpfPath(xml)
    if type(xml) ~= "string" then return nil end
    return xml:match('full%-path%s*=%s*"([^"]+)"') or xml:match("full%-path%s*=%s*'([^']+)'")
end

-- Subject(s) and description from a package file's text, in the two
-- fields crengine reports them in (keywords, description).
local function opfMeta(opf)
    if type(opf) ~= "string" then return nil, nil end
    local subjects = {}
    for s in opf:gmatch("<dc:subject[^>]*>(.-)</dc:subject>") do
        subjects[#subjects + 1] = s
    end
    local description = opf:match("<dc:description[^>]*>(.-)</dc:description>")
    return (#subjects > 0) and table.concat(subjects, "\n") or nil, description
end

-- What to do before a book is loaded.
--   "skip": nothing (guard off, a paged document, a book seen before, or
--           a book that will open with both switches on and with no
--           inherited weight)
--   "fix":  one of ours and it would open with the style or fonts off,
--           with an inherited font weight, or with inherited margins too
--           small for the top bar or for the page numbers in the margin
--   "peek": it would open that way and KOReader holds no metadata
--           for it yet: look inside the file to see whether it is ours
-- o = { guard_on, paged, flag, saved_css, saved_fonts, default_css,
--       default_fonts, saved_weight, default_weight, saved_top,
--       default_top, stock_top, fit_top, saved_sides, default_sides,
--       stock_sides, fit_side, props }
local function earlyPlan(o)
    if not o.guard_on or o.paged or o.flag ~= nil then return "skip" end
    if styleOn(effective(o.saved_css, o.default_css),
               effective(o.saved_fonts, o.default_fonts))
        and inheritedWeight(o.saved_weight, o.default_weight) == nil
        and inheritedTop(o.saved_top, o.default_top, o.stock_top, o.fit_top) == nil
        and inheritedSides(o.saved_sides, o.default_sides, o.stock_sides, o.fit_side) == nil then
        return "skip"
    end
    if type(o.props) == "table" then
        return isOurSubject(o.props.keywords) and "fix" or "skip"
    end
    return "peek"
end

-- What to do once the book is ready. `ours` = isOurBook(...) for it.
--   "notice": the guard fixed this book (before loading, or before the
--             reopen it asked for): tell the reader, once
--   "mark":   one of ours, first meeting, both switches on: remember it
--   "weight": one of ours, first meeting, both switches on, but the book
--             took an inherited font weight: set it to 0 (no reopening)
--   "fix":    one of ours, first meeting, style or fonts off: switch on
--             and open the book again
--   "skip":   seen before, not ours, or the guard is off
-- `weight` = inheritedWeight(...) for the open book (nil: nothing to do)
local function readyPlan(flag, css, fonts, guard_on, ours, weight)
    if type(flag) == "table" and flag.notice then return "notice" end
    if flag ~= nil or not ours then return "skip" end
    if styleOn(css, fonts) then
        if weight ~= nil and guard_on then return "weight" end
        return "mark"
    end
    return guard_on and "fix" or "skip"
end

-- What the notice says: the style part, the weight part, the margin
-- parts, or several. `flag` is the mark of a fixed book ({ style = true,
-- weight = <old>, top = <old>, top_to = <new>, sides = <old pair>,
-- sides_to = <new pair> }); a mark from before the weight was guarded
-- names none of them and means the style. `style_ok`, `weight_ok`,
-- `top_ok`, `sides_ok`: is it still true now?
local function noticeParts(flag, style_ok, weight_ok, top_ok, sides_ok)
    local style = flag.style or (flag.weight == nil and flag.top == nil and flag.sides == nil)
    return (style and style_ok) and true or false,
        (flag.weight ~= nil and weight_ok) and flag.weight or nil,
        (flag.top ~= nil and flag.top_to ~= nil and top_ok) and flag.top or nil,
        (flag.sides ~= nil and flag.sides_to ~= nil and sides_ok) and flag.sides or nil
end
-- [/style-guard]

--- The guard's own switch (Setup menu); on unless the reader turned it off.
local function guardOn(quran)
    return not (quran.settings and quran.settings:isFalse("style_guard"))
end

--- The switch of the popups' fonts, note popup and dictionary popup alike
--- (quran_popupfont.lua reads the same setting at every popup); on unless
--- the reader turned it off.
local function popupFontsOn(quran)
    return not (quran.settings and quran.settings:isFalse("popup_script_fonts"))
end

--- Is the plugin's top bar on? (main.lua paints it; off unless the
--- reader switched it on)
local function barOn(quran)
    -- the same test as LuaSettings:isTrue
    return quran.settings ~= nil and quran.settings:readSetting("show_header_overlay") == true
end

--- KOReader's stock value of a book option ("t_page_margin": 15,
--- "h_page_margins": { 10, 10 }, "sync_t_b_page_margins": 0), read from
--- its own table of options, so that a change there is followed.
--- `fallback` if it cannot be read.
local function stockOption(name, fallback)
    local ok, value = pcall(function()
        local options = require("ui/data/creoptions")
        for _i, tab in ipairs(options) do
            for _j, opt in ipairs(tab.options or {}) do
                if opt.name == name then return opt.default_value end
            end
        end
    end)
    if ok and value ~= nil then return value end
    return fallback
end

local function scaleBySize()
    local Screen = require("device").screen
    return function(m) return Screen:scaleBySize(m) end
end

--- The top margin that holds the top bar at its font size, on this
--- screen: nil when it cannot be worked out. The bar is a line of text
--- in KOReader's "cfont" at the bar's font size, painted at the top edge
--- (main.lua, _drawHeaderOverlay); its height is the height of that
--- face, as KOReader's TextWidget takes it.
function M.fittingTop(quran)
    local ok, fit = pcall(function()
        local Font = require("ui/font")
        local size = quran.settings:readSetting("header_font_size") or 13
        local face = Font:getFace("cfont", size)
        local bar_h = math.ceil((face.ftsize:getHeightAndAscender()))
        return fitTop(bar_h, scaleBySize())
    end)
    if ok and type(fit) == "number" then return fit end
    logger.info("quran.koplugin: style guard: no fitting top margin:", tostring(fit))
    return nil
end

-- KOReader's page-number module, when the reader has loaded it (it is
-- read, never loaded here)
local function pageMapClass()
    local PM = package.loaded["apps/reader/modules/readerpagemap"]
    return type(PM) == "table" and PM or nil
end

--- The font size of KOReader's page numbers in the margin: the open
--- book's, else the reader's setting, else KOReader's default (14).
function M.labelFontSize(quran)
    local pm = quran and quran.ui and quran.ui.pagemap
    if type(pm) == "table" and type(pm.label_font_size) == "number" then return pm.label_font_size end
    local G = rawget(_G, "G_reader_settings")
    local size = G and G:readSetting("pagemap_label_font_size")
    if type(size) == "number" then return size end
    local PM = pageMapClass()
    if PM and type(PM.label_default_font_size) == "number" then return PM.label_default_font_size end
    return 14
end

--- The side margin that holds KOReader's page numbers at their font size,
--- on this screen: nil when it cannot be worked out. The widths of a
--- space and of a digit are taken the way KOReader takes them
--- (ReaderPageMap:resetLayout).
function M.fittingSide(quran)
    local ok, fit = pcall(function()
        local Font = require("ui/font")
        local TextWidget = require("ui/widget/textwidget")
        local PM = pageMapClass()
        local face_name = (PM and type(PM.label_font_face) == "string") and PM.label_font_face or "ffont"
        local face = Font:getFace(face_name, M.labelFontSize(quran))
        local function width(text)
            local w = TextWidget:new{ text = text, face = face }
            local n = w:getWidth()
            w:free()
            return n
        end
        return fitSide(width(" "), width("8"), scaleBySize())
    end)
    if ok and type(fit) == "number" then return fit end
    logger.info("quran.koplugin: style guard: no fitting side margin:", tostring(fit))
    return nil
end

--- Does the open book show KOReader's page numbers in its margin?
local function labelsShown(quran)
    local pm = quran.ui and quran.ui.pagemap
    return type(pm) == "table" and pm.has_pagemap == true and pm.show_page_labels == true
end

-- Subject and description of a book KOReader has never opened, read from
-- the EPUB file itself. Only called while the reader's defaults have the
-- style or the fonts off; any failure just means "not recognised" and the
-- check after loading takes over.
local function peekEpub(path)
    if type(path) ~= "string" or not path:lower():find("%.epub$") then return nil end
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok or type(Archiver) ~= "table" or not Archiver.Reader then return nil end
    local keywords, description, arc
    local done, err = pcall(function()
        arc = Archiver.Reader:new()
        if not arc:open(path) then
            arc = nil
            return
        end
        local opf_path, opf
        for entry in arc:iterate() do
            if entry.path == "META-INF/container.xml" then
                opf_path = containerOpfPath(arc:extractToMemory(entry.path))
                if not opf_path then break end
            elseif opf_path and entry.path == opf_path then
                opf = arc:extractToMemory(entry.path)
                break
            end
        end
        -- a package file listed before the container: go back for it
        if opf_path and not opf then opf = arc:extractToMemory(opf_path) end
        keywords, description = opfMeta(opf)
    end)
    -- the file is released on every path, a failed read included
    if arc then pcall(function() arc:close() end) end
    if not done then
        logger.info("quran.koplugin: style guard: could not look inside", path, tostring(err))
    end
    return keywords, description
end

--- Before the book is loaded: fix the book's own settings so its first
--- page is already drawn with its style on. Called twice on purpose, and
--- harmless the second time (the book then carries the mark):
---   * from the plugin's init, which KOReader runs when the book's
---     settings exist but nothing has read them yet;
---   * from KOReader's DocSettingsLoad event, as a second chance. That
---     event alone is not enough: KOReader's own "docsettingtweak" plugin
---     answers it and stops it, and on Kobo and Kindle that plugin comes
---     before ours, so the event never reaches us there.
function M.beforeLoad(quran, doc_settings, document)
    if not (doc_settings and document and document.file) then return end
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    local paged = (document.info and document.info.has_pages) and true or false
    local flag = doc_settings:readSetting(FLAG)
    -- the margins the top bar and the page numbers need (nil: nothing to
    -- do, they are off), worked out only for a book the guard may change
    local fit_top, fit_side
    if guardOn(quran) and not paged and flag == nil then
        fit_top = barOn(quran) and M.fittingTop(quran) or nil
        fit_side = labelsOn(doc_settings:readSetting(LABELS_KEY), G and G:readSetting(LABELS_KEY))
            and M.fittingSide(quran) or nil
    end
    local stock_top = stockOption("t_page_margin", 15)
    local stock_sides = stockOption("h_page_margins", { 10, 10 })
    local plan = earlyPlan({
        guard_on = guardOn(quran),
        paged = paged,
        flag = flag,
        saved_css = doc_settings:readSetting(STYLE_KEY),
        saved_fonts = doc_settings:readSetting(FONTS_KEY),
        default_css = G and G:readSetting(STYLE_KEY),
        default_fonts = G and G:readSetting(FONTS_KEY),
        saved_weight = doc_settings:readSetting(WEIGHT_KEY),
        default_weight = G and G:readSetting(WEIGHT_KEY),
        saved_top = doc_settings:readSetting(TOP_KEY),
        default_top = G and G:readSetting(TOP_KEY),
        stock_top = stock_top,
        fit_top = fit_top,
        saved_sides = doc_settings:readSetting(SIDES_KEY),
        default_sides = G and G:readSetting(SIDES_KEY),
        stock_sides = stock_sides,
        fit_side = fit_side,
        props = doc_settings:readSetting("doc_props"),
    })
    if plan == "peek" then
        plan = isOurSubject((peekEpub(document.file))) and "fix" or "skip"
    end
    if plan ~= "fix" then return end
    local style_off = not styleOn(
        effective(doc_settings:readSetting(STYLE_KEY), G and G:readSetting(STYLE_KEY)),
        effective(doc_settings:readSetting(FONTS_KEY), G and G:readSetting(FONTS_KEY)))
    local weight = inheritedWeight(doc_settings:readSetting(WEIGHT_KEY),
        G and G:readSetting(WEIGHT_KEY))
    local top = inheritedTop(doc_settings:readSetting(TOP_KEY),
        G and G:readSetting(TOP_KEY), stock_top, fit_top)
    local sides = inheritedSides(doc_settings:readSetting(SIDES_KEY),
        G and G:readSetting(SIDES_KEY), stock_sides, fit_side)
    local sides_to = sides and raisedSides(sides, fit_side) or nil
    doc_settings:saveSetting(STYLE_KEY, 1)
    doc_settings:saveSetting(FONTS_KEY, 1)
    if weight ~= nil then doc_settings:saveSetting(WEIGHT_KEY, 0) end
    if top ~= nil then
        doc_settings:saveSetting(TOP_KEY, fit_top)
        -- With "Sync T/B Margins" on, the next change of either margin
        -- would set both. KOReader switches it off itself when a reader
        -- gives the two margins different values; do the same here.
        local sync = doc_settings:readSetting(SYNC_KEY)
        if sync == nil then sync = G and G:readSetting(SYNC_KEY) end
        if sync == nil then sync = stockOption("sync_t_b_page_margins", 0) end
        if sync == 1 then doc_settings:saveSetting(SYNC_KEY, 0) end
    end
    -- a table of its own: KOReader takes the saved one as the book's
    -- option, and the mark keeps another
    if sides_to ~= nil then doc_settings:saveSetting(SIDES_KEY, { sides_to[1], sides_to[2] }) end
    doc_settings:saveSetting(FLAG, {
        state = "fixed", notice = true,
        style = style_off or nil, weight = weight,
        top = top, top_to = top and fit_top or nil,
        sides = sides, sides_to = sides_to,
    })
    if style_off then
        -- A page cache built while the style was off would bring the old
        -- layout back; KOReader removes the same file when it resets a book.
        local cache = doc_settings:readSetting("cache_file_path")
        if type(cache) == "string" and cache ~= "" then os.remove(cache) end
        logger.info("quran.koplugin: style guard: embedded style and fonts switched on before loading", document.file)
    end
    if weight ~= nil then
        logger.info("quran.koplugin: style guard: font weight " .. weightText(weight)
            .. " (the reader's default) set to 0 before loading", document.file)
    end
    if top ~= nil then
        logger.info("quran.koplugin: style guard: top margin " .. tostring(top)
            .. " set to " .. tostring(fit_top) .. " before loading (room for the top bar)", document.file)
    end
    if sides_to ~= nil then
        logger.info("quran.koplugin: style guard: side margins " .. sides[1] .. "," .. sides[2]
            .. " set to " .. sides_to[1] .. "," .. sides_to[2]
            .. " before loading (room for the page numbers in the margin)", document.file)
    end
end

-- A pair of side margins in a sentence: "10", or "10 and 20"
local function pairWords(p)
    if p[1] == p[2] then return tostring(p[1]) end
    return string.format(_("%d and %d"), p[1], p[2])
end

-- Tell the reader what was done: the style part, the weight part (with
-- the weight the book would have taken), the margin parts (with the
-- margins the book would have taken and the ones it got), or several.
local function showNotice(style, weight, top, top_to, sides, sides_to)
    local parts = {}
    if style then
        parts[#parts + 1] = _("This Quran book needs its own style and fonts. They were off, so the Quran plugin switched them on for this book.")
            .. "\n\n" .. _("If you switch them off again (bottom menu, last tab), the plugin leaves it that way.")
    end
    if weight ~= nil then
        parts[#parts + 1] = string.format(
            _("Your default font weight is %s. The Quran font has one weight, and any other makes its lines thinner or thicker than they are drawn. So the Quran plugin set the weight to 0 for this book."),
            weightText(weight))
            .. "\n\n" .. _("If you set another weight for this book (bottom menu, Font Weight), the plugin leaves it that way.")
    end
    local margins = false
    if top ~= nil and top_to ~= nil then
        parts[#parts + 1] = string.format(
            _("The Quran plugin's top bar needs room above the text. With your top margin of %d it would touch the first line, so the plugin set the top margin to %d for this book."),
            top, top_to)
        margins = true
    end
    if sides ~= nil and sides_to ~= nil then
        parts[#parts + 1] = string.format(
            _("KOReader's page numbers in the margin need room beside the text. With your side margins of %s they would cover the ends of lines, so the plugin set the side margins to %s for this book."),
            pairWords(sides), pairWords(sides_to))
        margins = true
    end
    if margins then
        parts[#parts] = parts[#parts] .. "\n\n"
            .. _("If you set other margins for this book (bottom menu), the plugin leaves them that way.")
    end
    if #parts == 0 then return end
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:nextTick(function()
        UIManager:show(InfoMessage:new{ text = table.concat(parts, "\n\n") })
    end)
end

-- Books the guard has reopened by itself in this KOReader session: one
-- automatic reopen per book and session, whatever happens to the book's
-- settings file. A settings file that cannot be written can then never
-- turn into a reopen loop. (Kept outside this module's own table because
-- KOReader loads the module anew for every book.)
local function reopenedBooks()
    local t = package.loaded["quran_setup_reopened"]
    if type(t) ~= "table" then
        t = {}
        package.loaded["quran_setup_reopened"] = t
    end
    return t
end

--- Switch both on for the open book and open it again, so KOReader builds
--- its pages with the style on from the start. Used by the check after
--- loading (automatic = true) and by the Setup menu's row.
--- @return "reopening" (the book is about to be opened again), "saved"
--- (switched on in the book's settings; the page shows it at the next
--- opening) or false (no book)
function M.switchOn(quran, automatic)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return false end
    -- the automatic fix takes an inherited weight along (the book is
    -- about to be opened again anyway); the menu's row leaves it alone
    local weight = automatic and inheritedWeight(
        doc_settings:readSetting(WEIGHT_KEY), doc.configurable.font_base_weight) or nil
    doc.configurable.embedded_css = 1
    doc.configurable.embedded_fonts = 1
    doc_settings:saveSetting(STYLE_KEY, 1)
    doc_settings:saveSetting(FONTS_KEY, 1)
    if weight ~= nil then
        doc.configurable.font_base_weight = 0
        doc_settings:saveSetting(WEIGHT_KEY, 0)
    end
    doc_settings:saveSetting(FLAG, { state = "fixed", notice = true, style = true, weight = weight })
    local reopened = reopenedBooks()
    if type(ui.reloadDocument) ~= "function" or (automatic and reopened[doc.file]) then
        logger.info("quran.koplugin: style guard: embedded style and fonts switched on for the next opening", doc.file)
        return "saved"
    end
    reopened[doc.file] = true
    -- The page tree in memory (and its cache file) was built with the
    -- style off: drop the cache so the reopen parses the book afresh.
    pcall(function()
        if doc.hasCacheFile and doc:hasCacheFile() and doc.invalidateCacheFile then
            doc:invalidateCacheFile()
        end
    end)
    logger.info("quran.koplugin: style guard: embedded style and fonts switched on, reopening", doc.file)
    local UIManager = require("ui/uimanager")
    UIManager:nextTick(function()
        -- still the same open book? (the reader may have left meanwhile)
        if ui.document == doc then ui:reloadDocument() end
    end)
    return "reopening"
end

--- Once the book is ready and the plugin knows what it is.
--- @return "reopening" when the book is about to be opened again; the
--- plugin then leaves the rest of its own start-up (a pending go-to, the
--- offer to restore old reading data) to the new opening.
function M.onReaderReady(quran)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return nil end
    local flag = doc_settings:readSetting(FLAG)
    local props = type(ui.doc_props) == "table" and ui.doc_props or {}
    local plan = readyPlan(flag, doc.configurable.embedded_css, doc.configurable.embedded_fonts,
        guardOn(quran), isOurBook(quran._is_quran_book, props.keywords, props.description),
        inheritedWeight(doc_settings:readSetting(WEIGHT_KEY), doc.configurable.font_base_weight))
    if plan == "notice" then
        flag.notice = nil
        doc_settings:saveSetting(FLAG, flag)
        -- say it only if it is true (something else may have undone it)
        local c = doc.configurable
        local style, weight, top, sides = noticeParts(flag,
            styleOn(c.embedded_css, c.embedded_fonts),
            c.font_base_weight == 0,
            c.t_page_margin == flag.top_to,
            sameSides(c.h_page_margins, flag.sides_to))
        showNotice(style, weight, top, flag.top_to, sides, flag.sides_to)
    elseif plan == "mark" then
        doc_settings:saveSetting(FLAG, { state = "ok" })
    elseif plan == "weight" then
        M.resetWeight(quran, true)
    elseif plan == "fix" then
        if M.switchOn(quran, true) == "reopening" then return "reopening" end
    end
    return nil
end

--- The open book's state for the Setup menu: "none" (no Quran book is
--- open), "on" or "off".
function M.styleState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return "none" end
    return styleOn(doc.configurable.embedded_css, doc.configurable.embedded_fonts) and "on" or "off"
end

--- Set the open book's font weight to 0, at once (KOReader's own event:
--- it draws the pages anew, no reopening). Used by the check after
--- loading (automatic = true: the book is marked and the reader is told)
--- and by the Setup menu's row.
--- @return true when it was set, false when there is no book
function M.resetWeight(quran, automatic)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return false end
    local old = doc.configurable.font_base_weight
    doc_settings:saveSetting(WEIGHT_KEY, 0)
    if automatic then
        doc_settings:saveSetting(FLAG, { state = "fixed", weight = old })
    end
    logger.info("quran.koplugin: style guard: font weight " .. weightText(old) .. " set to 0", doc.file)
    local UIManager = require("ui/uimanager")
    local Event = require("ui/event")
    local function apply()
        -- still the same open book? (the reader may have left meanwhile)
        if ui.document == doc then ui:handleEvent(Event:new("SetFontBaseWeight", 0)) end
    end
    if automatic then
        -- after the book's own start-up has run to its end
        UIManager:nextTick(apply)
        showNotice(false, old)
    else
        apply()
    end
    return true
end

--- The open book's font weight for the Setup menu: nil when no Quran book
--- is open, else the number (0 = as the font is drawn).
function M.weightState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return nil end
    local w = doc.configurable.font_base_weight
    return type(w) == "number" and w or 0
end

--- The open book's margins for the Setup menu and the bar's question: nil
--- when no Quran book is open, else { top, sides = { left, right },
--- fit_top, fit_side }: what the top bar needs (nil when it is off) and
--- what KOReader's page numbers in the margin need (nil when the book
--- shows none).
function M.marginState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return nil end
    local c = doc.configurable
    return {
        top = type(c.t_page_margin) == "number" and c.t_page_margin or 0,
        sides = marginPair(c.h_page_margins) or { 0, 0 },
        fit_top = barOn(quran) and M.fittingTop(quran) or nil,
        fit_side = labelsShown(quran) and M.fittingSide(quran) or nil,
    }
end

--- Set the open book's top margin (nil: keep it) and side margins (nil:
--- keep them). KOReader lays the book out again, once: with both, the two
--- margin events go in one batch, as KOReader's gesture dispatcher sends
--- several settings (ReaderRolling then lays the book out once, when the
--- batch is done). The values go into the book's options first, as
--- KOReader's own bottom menu does, so that they are saved with the book;
--- "Sync T/B Margins" is switched off by KOReader's own handler when the
--- top and bottom margins differ.
--- @return true when something was set, false when there was nothing
function M.setMargins(quran, top, sides)
    local ui = quran.ui
    local doc = ui and ui.document
    local c = doc and doc.configurable
    if not c or (top == nil and sides == nil) then return false end
    local Event = require("ui/event")
    -- a table of its own: the one the book has may be KOReader's table
    -- of defaults, which other books share
    if sides then c.h_page_margins = { sides[1], sides[2] } end
    if top then c.t_page_margin = top end
    local both = top ~= nil and sides ~= nil
    if both then ui:handleEvent(Event:new("BatchedUpdate")) end
    if sides then ui:handleEvent(Event:new("SetPageHorizMargins", { sides[1], sides[2] })) end
    if top then ui:handleEvent(Event:new("SetPageTopAndBottomMargin", { top, c.b_page_margin })) end
    if both then ui:handleEvent(Event:new("BatchedUpdateDone")) end
    logger.info("quran.koplugin: setup: margins set: top " .. tostring(top or "kept")
        .. ", sides " .. (sides and (sides[1] .. "," .. sides[2]) or "kept"), doc.file)
    return true
end

--- The reader switched the top bar on, or gave it a new font size: when
--- the open Quran book's top margin is smaller than the bar now needs,
--- ask once whether to raise it. Never lowered; with the guard's switch
--- off nothing is asked.
--- @return true when the question is shown
function M.askTopMargin(quran)
    if not guardOn(quran) then return false end
    local st = M.marginState(quran)
    if not (st and st.fit_top and st.top < st.fit_top) then return false end
    local fit, now, doc = st.fit_top, st.top, quran.ui.document
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = string.format(_("The top bar needs a top margin of %d. This book has %d. Set %d? KOReader lays the book out again."),
            fit, now, fit),
        ok_text = string.format(_("Set %d"), fit),
        cancel_text = _("Leave it"),
        ok_callback = function()
            -- still the same open book? (the reader may have left meanwhile)
            if quran.ui and quran.ui.document == doc then M.setMargins(quran, fit, nil) end
        end,
    })
    return true
end

-- ---------------------------------------------------------------------
-- The Setup menu (Quran menu > Setup)
-- ---------------------------------------------------------------------

local function gesturesModule(quran)
    if quran._gestures_mod == nil then
        local ok, mod = pcall(dofile, (quran.path or "") .. "/quran_gestures.lua")
        quran._gestures_mod = (ok and type(mod) == "table") and mod or false
        if not quran._gestures_mod then
            logger.info("quran.koplugin: quran_gestures.lua unavailable:", tostring(mod))
        end
    end
    return quran._gestures_mod or nil
end
M.gesturesModule = gesturesModule

-- The margins in the Setup row, with an arrow to what a tap sets: "top
-- 15 → 28, sides 10 → 16", "top 28, left 10 → 16, right 20". Short on
-- purpose: a row of KOReader's menu is one line (on a 1072 dot wide
-- screen 986 dots, about 53 letters), and a longer text is cut off.
local ARROW = " \226\134\146 "
local function oneWords(now, to)
    if to == nil or to == now then return tostring(now) end
    return tostring(now) .. ARROW .. tostring(to)
end
local function marginWords(top, top_to, sides, sides_to)
    local s
    if sides_to == nil or (sides_to[1] == sides[1] and sides_to[2] == sides[2]) then
        if sides[1] == sides[2] then
            s = string.format(_("sides %s"), tostring(sides[1]))
        else
            s = string.format(_("left %s, right %s"), tostring(sides[1]), tostring(sides[2]))
        end
    elseif sides_to[1] == sides_to[2] then
        local from = (sides[1] == sides[2]) and tostring(sides[1]) or (sides[1] .. ", " .. sides[2])
        s = string.format(_("sides %s"), from .. ARROW .. sides_to[1])
    else
        s = string.format(_("left %s, right %s"), oneWords(sides[1], sides_to[1]), oneWords(sides[2], sides_to[2]))
    end
    return string.format(_("Margins: top %s, %s"), oneWords(top, top_to), s)
end

-- What a tap on the margins row says when there is nothing to set
local function nothingToDo(st)
    local parts = {}
    if st.fit_top == nil then
        parts[#parts + 1] = _("The top bar is off.")
    else
        parts[#parts + 1] = string.format(_("The top margin holds the top bar (it needs %d)."), st.fit_top)
    end
    if st.fit_side == nil then
        parts[#parts + 1] = _("KOReader's page numbers in the margin are off.")
    else
        parts[#parts + 1] = string.format(_("The side margins hold KOReader's page numbers (they need %d)."), st.fit_side)
    end
    parts[#parts + 1] = _("Nothing to do.")
    return table.concat(parts, " ")
end

--- The "Setup" row of the Quran menu, with its rows.
function M.menuItem(quran)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    return {
        text = _("Setup"),
        help_text = _("Checks that KOReader is set up for the Quran books: the book's own style and fonts, its font weight and its margins, and gestures for the plugin's actions."),
        sub_item_table = {
            {
                text_func = function()
                    local state = M.styleState(quran)
                    if state == "on" then
                        return _("This book's style and fonts: on")
                    elseif state == "off" then
                        return _("This book's style and fonts: off (tap to switch on)")
                    end
                    return _("This book's style and fonts (open a Quran book)")
                end,
                help_text = _("A Quran book needs KOReader's \"Embedded Style\" and \"Embedded Fonts\" switched on (bottom menu, last tab). With them off, the Quran text shows in a fallback font and the layout breaks."),
                enabled_func = function() return M.styleState(quran) ~= "none" end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    if M.styleState(quran) == "off" then
                        if touchmenu_instance and touchmenu_instance.closeMenu then
                            touchmenu_instance:closeMenu()
                        end
                        M.switchOn(quran)
                    else
                        UIManager:show(InfoMessage:new{
                            text = _("This book's own style and fonts are on. Nothing to do."),
                        })
                    end
                end,
            },
            {
                text_func = function()
                    local w = M.weightState(quran)
                    if w == nil then
                        return _("This book's font weight (open a Quran book)")
                    elseif w == 0 then
                        return _("This book's font weight: 0")
                    end
                    return string.format(_("This book's font weight: %s (tap to set 0)"), weightText(w))
                end,
                help_text = _("The Quran fonts have one weight. With any other font weight than 0 (bottom menu, Font Weight), KOReader calculates thinner or thicker lines than the font draws."),
                enabled_func = function() return M.weightState(quran) ~= nil end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local w = M.weightState(quran)
                    if w ~= nil and w ~= 0 then
                        M.resetWeight(quran)
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    else
                        UIManager:show(InfoMessage:new{
                            text = _("This book's font weight is 0. Nothing to do."),
                        })
                    end
                end,
            },
            {
                text_func = function()
                    local st = M.marginState(quran)
                    if st == nil then return _("Margins (open a Quran book)") end
                    local t, s = marginPlan(st.top, st.fit_top, st.sides, st.fit_side)
                    return marginWords(st.top, t, st.sides, s)
                end,
                help_text = _("The plugin's top bar is drawn inside this book's top margin, and KOReader's page numbers in the margin (Stable page numbers) inside its side margins; the room they need grows with their font sizes. An arrow shows what a tap sets: it raises the margins to that, never lowers them, and KOReader lays the book out again once."),
                enabled_func = function() return M.marginState(quran) ~= nil end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local st = M.marginState(quran)
                    if st == nil then return end
                    local t, s = marginPlan(st.top, st.fit_top, st.sides, st.fit_side)
                    if t or s then
                        M.setMargins(quran, t, s)
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    else
                        UIManager:show(InfoMessage:new{ text = nothingToDo(st) })
                    end
                end,
            },
            {
                text = _("Set them right automatically"),
                help_text = _("When the plugin first meets a Quran book of this project with its style or fonts off, it switches both on for that book. When a new Quran book would take a default font weight other than 0, it sets the weight to 0 for that book. When a new Quran book would take margins too small for the top bar or for KOReader's page numbers in the margin, it raises them before the book is laid out. It tells you, does this once per book and never changes your defaults for other books. Change them again and the plugin leaves that book alone. And when you switch the top bar on or change its font size while the open book's top margin is too small, it asks whether to raise it."),
                checked_func = function() return guardOn(quran) end,
                callback = function()
                    quran.settings:saveSetting("style_guard", not guardOn(quran))
                    quran.settings:flush()
                end,
            },
            {
                text = _("Popups: Arabic, Bengali and Hindi in their own fonts"),
                help_text = _("KOReader draws a note popup, and a dictionary entry shown as HTML, in Noto Sans and takes Arabic, Urdu, Persian, Bengali and Hindi letters from a fallback font; two Arabic signs of blessing show as empty boxes. With this on, those scripts get the fonts KOReader ships for them (Noto Naskh Arabic, Noto Sans Bengali, Noto Sans Devanagari), while a Quran book is open. On KOReader's older engine only the two signs of blessing are given a font, because a font change there cuts held words into pieces. A dictionary that brings its own stylesheet or its own resource folder keeps its own look."),
                checked_func = function() return popupFontsOn(quran) end,
                callback = function()
                    quran.settings:saveSetting("popup_script_fonts", not popupFontsOn(quran))
                    quran.settings:flush()
                end,
                separator = true,
            },
            {
                text_func = function()
                    local mod = gesturesModule(quran)
                    local n = mod and mod.boundCount(quran) or 0
                    if n == 0 then return _("Gestures: none set") end
                    return string.format(_("Gestures: %d set"), n)
                end,
                help_text = _("Give the plugin's actions (quick panel, go to ayah, Explorer and more) a gesture, or remove one. The same gestures also appear in KOReader's own gesture manager."),
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local mod = gesturesModule(quran)
                    if mod then
                        mod.showScreen(quran, function()
                            if touchmenu_instance and touchmenu_instance.updateItems then
                                touchmenu_instance:updateItems()
                            end
                        end)
                    end
                end,
            },
        },
    }
end

return M
