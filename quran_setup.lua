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

"One of ours" is narrower than the plugin's book detection: a subject
that is exactly "Quran" (the line our builder writes), or a book the
detection knows by its structure alone. A book that merely mentions the
Quran in its subject or description is left to its reader.

The guard only ever switches the style and the fonts ON and sets an
inherited weight to 0, only in the book's own settings, and never changes
the reader's defaults.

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
--           or with an inherited font weight
--   "peek": it would open that way and KOReader holds no metadata
--           for it yet: look inside the file to see whether it is ours
-- o = { guard_on, paged, flag, saved_css, saved_fonts, default_css,
--       default_fonts, saved_weight, default_weight, props }
local function earlyPlan(o)
    if not o.guard_on or o.paged or o.flag ~= nil then return "skip" end
    if styleOn(effective(o.saved_css, o.default_css),
               effective(o.saved_fonts, o.default_fonts))
        and inheritedWeight(o.saved_weight, o.default_weight) == nil then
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

-- What the notice says: the style part, the weight part, or both.
-- `flag` is the mark of a fixed book ({ style = true, weight = <old> });
-- a mark from before the weight was guarded names neither and means the
-- style. `style_ok` and `weight_ok`: is it still true now?
local function noticeParts(flag, style_ok, weight_ok)
    local style = flag.style or flag.weight == nil
    return (style and style_ok) and true or false,
        (flag.weight ~= nil and weight_ok) and flag.weight or nil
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
    local plan = earlyPlan({
        guard_on = guardOn(quran),
        paged = (document.info and document.info.has_pages) and true or false,
        flag = doc_settings:readSetting(FLAG),
        saved_css = doc_settings:readSetting(STYLE_KEY),
        saved_fonts = doc_settings:readSetting(FONTS_KEY),
        default_css = G and G:readSetting(STYLE_KEY),
        default_fonts = G and G:readSetting(FONTS_KEY),
        saved_weight = doc_settings:readSetting(WEIGHT_KEY),
        default_weight = G and G:readSetting(WEIGHT_KEY),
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
    doc_settings:saveSetting(STYLE_KEY, 1)
    doc_settings:saveSetting(FONTS_KEY, 1)
    if weight ~= nil then doc_settings:saveSetting(WEIGHT_KEY, 0) end
    doc_settings:saveSetting(FLAG, {
        state = "fixed", notice = true,
        style = style_off or nil, weight = weight,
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
end

-- Tell the reader what was done: the style part, the weight part (with
-- the weight the book would have taken), or both.
local function showNotice(style, weight)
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
        showNotice(noticeParts(flag,
            styleOn(doc.configurable.embedded_css, doc.configurable.embedded_fonts),
            doc.configurable.font_base_weight == 0))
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

--- The "Setup" row of the Quran menu, with its rows.
function M.menuItem(quran)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    return {
        text = _("Setup"),
        help_text = _("Checks that KOReader is set up for the Quran books: the book's own style and fonts, and gestures for the plugin's actions."),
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
                text = _("Set them right automatically"),
                help_text = _("When the plugin first meets a Quran book of this project with its style or fonts off, it switches both on for that book. When a new Quran book would take a default font weight other than 0, it sets the weight to 0 for that book. It tells you, does this once per book and never changes your defaults for other books. Change them again and the plugin leaves that book alone."),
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
