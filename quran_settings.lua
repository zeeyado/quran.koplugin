--[[--
quran_settings.lua: the plugin's settings, each declared once.

M.ROWS is the registry. It holds one row for each setting the plugin keeps
in its settings file (quran.lua), and one for each group and each door of
the Quran menu, in the order the menu shows them. Three things are made
from the rows:
  the Quran menu          quran_menu.lua turns the rows into KOReader's
                          menu rows
  the quick panel's       quran_actions.lua builds the tile of a row that
  switch tiles            has a `panel` field; the tile and the menu's row
                          call the same change (M.toggle) and the same
                          refresh
  a setting's default     M.read and M.DEFAULTS

A setting is added by one row here: its key, its kind, its default, its
words, and where it shows (`at`). No menu code is written for it.

A row's fields:
  id        the row's name in the registry: the key, where the row is a
            setting with one key; a name of its own for a group, a door
            and a family
  key       the key in the settings file. A family of keys gives the
            part they share (key = "marks_style_") and its members give
            the rest (`members`)
  kind      "switch"  on or off
            "choice"  one of `choices`
            "number"  a number from `min` to `max`, set in a spin box
            "folder"  a folder's path, picked in KOReader's chooser
            "book"    a book's path, picked in the plugin's book picker
            "value"   kept by the plugin's code, with no row of its own
            "old"     a key of an earlier version, read once and removed
            "group"   a row of the menu that holds other rows
            "door"    a row of the menu that opens something
  default   what an absent key reads as. For a switch it also says how
            the key is read: false = on only when true is stored
            (isTrue); true = on unless something other than true is
            stored (nilOrTrue); true with lenient = true = on unless
            false is stored. A press writes the opposite of what the
            switch read; reading never stores anything
  label     the row's words in the menu; a function(member) for a family
  prefix    a choice's or a number's words before its value ("Juz
            format: "): the row reads prefix .. the value's name
  text      a function(q, row, member) for a row whose words are made
            another way
  help      what a hold on the row shows: a list, one sentence each
  choices   a choice's values, in the menu's order: { value, label,
            short, help }; `short` is the value's name in the row above
            the choices (label, when not given). A function(q) where
            another module owns the list (the reading windows' modes in
            quran_reader.lua, the marker's in quran_marker.lua, the mark
            styles in quran_marks.lua)
  shorts    the values' names for the row, where the list of choices
            comes from another module and the row is drawn without it
  fallback  the choice the row names for a stored value that is none of
            the choices (the default, when not given)
  as_is     a value with no name in `shorts` shows as itself, in place
            of the fallback (the marker's modes: a mode quran_marker.lua
            adds before it has a name here)
  members   a family's members: { key, label, ... }, or a function(q)
            where another module owns them (the mark layers); a
            member's key is row.key .. member.key
  member_default  the member's field that holds its default
            (marks_style_<layer>: "default_style", in quran_marks.lua)
  scope     "plugin": the settings file (not written out; every row has
            it unless it says otherwise). "book": kept with the open
            book, read and written by `get` and `set`
  get, set  for a value another module reads or writes: function(q,
            member) and function(q, value, member). `set` then does the
            module's own refresh
  apply     a function(q, value) run between the save and the flush
  refresh   what a change renews, in this order: names of M.REFRESH
  enabled   when the row can be pressed: a list of switches that must
            be on ("hizb" names the hizb feature), read left to right;
            or a function(q, member)
  at        the id of the row this one stands in ("top": the Quran menu
            itself). Rows of one group stand in the registry's order. A
            row without `at` has no row in the menu
  separator a line under the row; for a family: under its last member
  only      "book": not in the menu of the file browser
  lazy      the rows inside are built when the row is opened, not when
            the menu is built
  needs     a group is empty when this function(q) gives nothing
  open      a door's action: function(q, member)
  items     a group's rows made elsewhere: function(q)
  item      a door's whole row made elsewhere: function(q)
  panel     the row's tile in the quick panel: { id, label, help, when,
            needs } (when = "book": with a Quran book open; "qul": and
            with the qul data package; needs: no tile when this
            function(q) gives nothing). Where the tile's words differ
            from the menu's, each door keeps its own here
  owner     the module that reads and writes the key, where that is not
            the menu

Not in the registry: what Setup keeps with each book, and the files of
the delivery layer (quran_assets.lua's own settings file, the asset
cache). They are not in quran.lua.

Three defaults stand with their modules still, named by their rows: the
mark styles (quran_marks.LAYERS), the first order of the translations
(quran_text.lua), the reading windows' text size (quran_reader.lua).

KOReader's LuaSettings:readSetting(key, default) WRITES the default into
the settings when the key is absent, and the plugin's next flush puts it
into quran.lua, where it reads as the reader's own choice from then on:
whichever read ran first in a session decided for good, and a default
changed later in the code never reached that reader. So the plugin reads
a setting that has a default only through M.read, which stores nothing.

A function takes the module with require("quran_settings") inside itself,
never through a local of its file: the harness cuts some functions out of
their file and runs them alone (main.lua's _divertAyahAction,
_mushafPageString; quran_connections.lua's semanticFloor). KOReader puts
every plugin's folder on the module path; the harness puts the plugin's.
GPL-3.0.
]]

-- The words are translated once, when the module loads: a language
-- changed in KOReader reaches them at the next start, which KOReader asks
-- for then. Outside KOReader (a tool that reads the registry) the words
-- stay as they are written
local ok_gettext, _ = pcall(require, "gettext")
if not ok_gettext then _ = function(s) return s end end

local M = {}

-- The juz formats written in Arabic script. With one of them the status
-- bar writes its hizb, rub' and ruku in Arabic, and with surah_display
-- "auto" the surah's name too (main.lua _formatJuzString); the go-to
-- window's surah names follow the same rule (quran_actions.lua).
M.ARABIC_JUZ = {
    number_arabic = true,
    name_arabic = true,
    name_arabic_with_juz = true,
    ordinal_arabic = true,
}

-- ── what a change renews ───────────────────────────────────────────────
-- Each takes (q, value, menu): the plugin, the value just written, and
-- the open menu when the change came through one.
M.REFRESH = {
    -- the status bar: its content function reads the settings again
    footer = function(q) q:_refreshFooter() end,
    -- the page, with the header bar on it
    view = function(q)
        require("ui/uimanager"):setDirty(q.ui and q.ui.view, "ui")
    end,
    -- the same, only where a book is open
    ["view if open"] = function(q)
        if q.ui and q.ui.view then require("ui/uimanager"):setDirty(q.ui.view, "ui") end
    end,
    -- everything on screen
    all = function() require("ui/uimanager"):setDirty("all", "ui") end,
    -- the marks found for the page are forgotten and the page is drawn again
    marks = function(q)
        local marks = q:_marksModule()
        if marks then marks.invalidate(q) end
    end,
    -- the open menu's rows (a value shown in a row's own words)
    menu = function(_q, _value, menu)
        if menu then menu:updateItems() end
    end,
    -- the header bar switched on, or its text larger: a top margin too
    -- small for the bar is offered a raise
    margin = function(q, value)
        if value ~= false and q._askHeaderMargin then q:_askHeaderMargin() end
    end,
}

-- ── the rows ───────────────────────────────────────────────────────────
M.ROWS = {}
local BY_ID = {}

local function row(r)
    r.id = r.id or r.key
    assert(r.id and not BY_ID[r.id], "quran_settings: a row without a name, or named twice: " .. tostring(r.id))
    M.ROWS[#M.ROWS + 1] = r
    BY_ID[r.id] = r
end

-- sentences two rows share
local HEADER_BAR_IS = _("Shows surah name (left) and juz info (right) at the top of the page, drawn inside the book's top margin.")
local JUZ_IN_FOOTER = {
    _("Shows the current juz in the footer status bar."),
    _("Requires 'External content' to be enabled in Status bar settings (top menu → gear icon → Status bar → Status bar items → toggle 'External content')."),
}
local MARKING_IS = _("Mark ayahs on the page by connection layer: repeated phrases (mutashabihat), themes, similar ayahs.")
local MARKING_KEEPS_NOTHING = _("View-only: nothing is saved into your annotations.")
local RUB_IS = {
    _("Marks the quarter within the hizb: ۞ ¼ · ½ · ¾ (nothing at the hizb start)."),
    _("Requires 'Show hizb'."),
}

-- the formats of the two bars: the status bar and the header bar each
-- have a key of their own for the same choices
local JUZ_FORMATS = {
    { value = "number_arabic", label = "جزء ١، جزء ٢، ... جزء ٣٠", short = "جزء ٣٠" },
    { value = "name_arabic_with_juz", label = "جزء عم، جزء تبارك، ... جزء آلم", short = "جزء عم" },
    { value = "ordinal_arabic", label = "الجزء الأول، الجزء الثاني، ... الجزء الثلاثون", short = "الجزء الثلاثون" },
    { value = "name_arabic", label = "عم، تبارك، ... آلم", short = "عم" },
    { value = "number_latin", label = "Juz 1, Juz 2, ... Juz 30", short = "Juz 30" },
    { value = "name_latin_with_juz", label = "Juz' 'Amma, Juz' Tabaraka, ... Juz' Alif Lam Mim", short = "Juz' 'Amma" },
    { value = "name_latin", label = "'Amma, Tabaraka, ... Alif Lam Mim", short = "'Amma" },
}
local SURAH_FORMATS = {
    { value = "auto", label = _("Auto (match juz format)"), short = _("auto"),
      help = { _("Arabic name with Arabic juz formats, Latin name with Latin juz formats.") } },
    { value = "arabic", label = "الفاتحة، البقرة، ...", short = "الفاتحة" },
    { value = "arabic_with_surat", label = "سورة الفاتحة، سورة البقرة، ...", short = "سورة الفاتحة" },
    { value = "latin", label = "Al-Fatihah, Al-Baqarah, ...", short = "Al-Fatihah" },
    { value = "latin_with_surat", label = "Surat Al-Fatihah, Surat Al-Baqarah, ...", short = "Surat Al-Fatihah" },
}
local PAGE_FORMATS = {
    { value = "arabic", label = "٦٠٤" },
    { value = "arabic_with_label", label = "ص ٦٠٤" },
    { value = "latin", label = "604" },
    { value = "latin_with_label", label = "p. 604" },
}

-- The Quran menu itself, as KOReader's menu shows it
row{ id = "top", kind = "group", label = _("Quran") }

-- The launchers (each also a gesture). The Quran home first: the plugin's
-- one way in, in a book and in the file browser
row{ id = "home", kind = "door", at = "top",
    label = _("Quran home"),
    help = { _("Where you stopped reading, your Quran books, the surahs and juz, study and the library, in one window.\nAlso assignable to a gesture (Taps and gestures → Quran: home).") },
    open = function(q) q:launch() end,
}
-- not in the file browser's menu, although the panel has a shape of its
-- own without a book, which its gesture opens there (whether the row
-- shows there too is not decided yet)
row{ id = "quick_panel", kind = "door", at = "top", only = "book",
    label = _("Open quick panel"),
    help = {
        _("The surah/Quran launcher: this surah, overview, search, Explorer, display and marking toggles."),
        _("Also assignable to a gesture (Taps and gestures → Quran: quick panel)."),
    },
    open = function(q)
        local mod = q:_actionsModule()
        if mod then mod.showQuickPanel(q) end
    end,
}
row{ id = "explorer", kind = "door", at = "top", separator = true,
    label = _("Open Quran Explorer"),
    help = {
        _("Browse surahs, juz, topics, themes, and every installed resource in one window."),
        _("Also assignable to a gesture (Taps and gestures → Quran: explorer)."),
    },
    open = function(q)
        local mod = q:_actionsModule()
        if mod then mod.showBrowser(q) end
    end,
}

-- ── Reading windows ────────────────────────────────────────────────────
row{ id = "reading_windows", kind = "group", at = "top",
    label = _("Reading windows"),
    help = { _("Paging direction and text layout for the plugin's reading windows.") },
}
-- The choices are the reading windows' own list (quran_reader.lua
-- PAGING_MODES), which their title-bar menus show too
row{ key = "reader_paging_mode", kind = "choice", default = "auto", at = "reading_windows",
    owner = "quran_reader.lua",
    prefix = _("Paging direction: "),
    shorts = {
        auto = _("match book"),
        standard = _("left to right"),
        inverted = _("right to left"),
        content = _("follow content"),
    },
    help = {
        _("Tap and swipe paging direction in the plugin's reading window and Explorer."),
        _("Also reachable from those screens' title-bar menus."),
        _("Hardware page-turn buttons and dictionary-popup swipes follow KOReader's own settings."),
    },
    choices = function(q)
        local reader = q:_readerModule()
        return (reader and reader.PAGING_MODES) or {}
    end,
    set = function(q, value)
        local reader = q:_readerModule()
        if reader and reader.setPagingMode then
            reader.setPagingMode(value)
        else
            q.settings:saveSetting("reader_paging_mode", value)
            q.settings:flush()
        end
    end,
}
-- A radio group, not a row that cycles at a tap: KOReader's menu does not
-- draw a row again at a tap, so the cycling looked inert. The reading
-- windows' own menu keeps the cycle
row{ key = "reader_text_layout", kind = "choice", default = "auto", at = "reading_windows",
    owner = "quran_reader.lua",
    text = function(q)
        local reader = q:_readerModule()
        local label = reader and reader.layoutLabel
            and reader.layoutLabel()
            or M.read(q.settings, "reader_text_layout")
        return _("Reading text layout: ") .. label
    end,
    help = {
        _("How text sits in the plugin's reading windows: automatic (each paragraph by its own text), forced right to left or left to right, or justified."),
        _("The reading windows' title-bar menu cycles the same setting."),
    },
    choices = function(q)
        local reader = q:_readerModule()
        return (reader and reader.LAYOUT_MODES) or {}
    end,
    get = function(q)
        local reader = q:_readerModule()
        return reader and reader.text_layout
            or M.read(q.settings, "reader_text_layout")
    end,
    set = function(q, value)
        local reader = q:_readerModule()
        if reader and reader.setTextLayout then
            reader.setTextLayout(value)
        else
            q.settings:saveSetting("reader_text_layout", value)
            q.settings:flush()
        end
    end,
}
-- the two keys the one layout key replaced (main.lua _readerModule turns
-- them into it once and removes them)
row{ key = "reader_justify", kind = "old", owner = "main.lua" }
row{ key = "reader_text_direction", kind = "old", owner = "main.lua" }
-- the reading windows' text size, set in the windows themselves; its
-- default and its limits are quran_reader.lua's (FONT_SIZE_DEFAULT)
row{ key = "window_font_size", kind = "value", owner = "quran_reader.lua" }

-- ── Lookups & popups ───────────────────────────────────────────────────
row{ id = "lookups", kind = "group", at = "top",
    label = _("Lookups & popups"),
    help = { _("What an ayah long-press opens, whether resources open minimal (popup) or full-screen, and which buttons the dictionary popup carries.") },
}
-- what a long-press on an ayah marker opens (main.lua _divertAyahAction).
-- A stored value that is none of these opens the resources popup, so the
-- row names that one for it
row{ key = "ayah_longpress_action", kind = "choice", default = "card", at = "lookups",
    prefix = _("Ayah long-press opens: "),
    fallback = "popup",
    help = {
        _("What a long-press on an ayah marker opens."),
        _("Anything unavailable falls back to the resources popup."),
    },
    choices = {
        { value = "card", label = _("Ayah card · connections & reading"), short = _("ayah card"),
          help = {
              _("A compact launcher: translations, tafsir, and this ayah's connections with counts."),
              _("The same rows every time (default)."),
          } },
        { value = "popup", label = _("Resources popup"), short = _("resources popup"),
          help = { _("The multi-dictionary popup with every ayah-keyed resource.") } },
        { value = "tafsir", label = _("Preferred tafsir"), short = _("preferred tafsir"),
          help = { _("Straight into the reading window (a picker appears on first use; hold the panel's Tafsir button to change it later).") } },
        { value = "ayah_page", label = _("Ayah page (Explorer)"), short = _("ayah page"),
          help = { _("The unified ayah page: text, tafsir, connections.") } },
        { value = "translation", label = _("Translations"), short = _("translation"),
          help = { _("The ayah in the reading window (needs the Quran text package).") } },
    },
}
-- the tick is KOReader's, from the row's reading
row{ key = "quran_simple_mode", kind = "switch", default = false, at = "lookups",
    label = _("Minimal popups"),
    help = {
        _("Ayah resources opened from the book use the quick dictionary popup by default instead of full-screen reading windows."),
        _("Applies to the book only: from the Explorer, resources always open full screen."),
        _("Nothing is removed: every advanced view stays reachable."),
        _("Grammar always uses the popup regardless."),
        _("Also toggleable in the quick panel."),
    },
    panel = { id = "minimal_popups", when = "book",
        label = _("Minimal popups"),
        help = {
            _("Minimal popups: ayah resources open in the quick dictionary popup by default instead of full-screen reading windows."),
            _("Everything stays reachable."),
        } },
}
row{ id = "dictionary_windows", kind = "group", at = "lookups",
    label = _("Dictionary windows"),
    help = { _("Where each resource opens (full screen or the dictionary popup) and which buttons the popup carries.") },
}
-- Where each kind of resource opens (main.lua _openTargetFor). Only
-- grammar is locked to the popup; its row says so and offers no choice
-- that would not be honoured. "Automatic": full screen, or the popup when
-- Minimal popups is on
row{ id = "open_target", key = "open_target_", kind = "choice", at = "dictionary_windows",
    separator = true,
    members = {
        { key = "tafsir", label = _("Tafsir") },
        { key = "grammar", label = _("Grammar"), locked = true },
        { key = "irab", label = _("I'rab") },
        { key = "asbab", label = _("Asbab al-Nuzul") },
        { key = "overview", label = _("Surah overview") },
    },
    choices = {
        { label = _("Automatic (full screen; popup when Minimal popups is on)"), short = _("automatic") },
        { value = "reader", label = _("Full screen"), short = _("full screen") },
        { value = "popup", label = _("Dictionary popup"), short = _("popup") },
    },
    text = function(q, r, member)
        return member.label .. " " .. _("opens in") .. ": "
            .. M.valueName(q, r, M.get(q, r, member))
    end,
    -- the row of a locked member: its words, and what a tap or a hold says
    locked = {
        label = function(member)
            return member.label .. " " .. _("opens in") .. ": " .. _("popup (locked)")
        end,
        help = {
            _("Locked to the dictionary popup for now: the full-screen Reader renders grammar tables poorly."),
            _("From the Explorer, the popup opens on top without closing it."),
        },
    },
}
-- The dictionary popup's buttons, each by itself (Minimal popups never
-- takes one away). One switch for the three word-study buttons; "More"
-- reaches the other kinds of resource
row{ id = "popup_btn", key = "popup_btn_", kind = "switch", default = true, lenient = true,
    at = "dictionary_windows",
    members = {
        { key = "explore", label = _("Explorer button") },
        { key = "readfull", label = _("Full screen button") },
        { key = "wordstudy", label = _("Word study buttons") },
        { key = "more", label = _("More button (other resource kinds)") },
    },
    label = function(member) return _("Popup") .. ": " .. member.label end,
}
-- What a tap on an ayah marker opens (quran_marker.lua owns the modes and
-- reads the key: a stored value that is no mode reads as "off")
row{ key = "quran_marker_tap", kind = "choice", default = "off", at = "lookups", lazy = true,
    owner = "quran_marker.lua",
    prefix = _("Ayah marker tap") .. ": ",
    shorts = {
        off = _("off"),
        translation = _("translation"),
        tafsir = _("tafsir"),
        card = _("ayah card"),
    },
    help = {
        _("The books wrap each ayah marker in a link."),
        _("Choose what a tap on the marker opens: a translation, your preferred tafsir, or the ayah card."),
        _("Books with their own built-in tap popups keep them unless the override below is on."),
    },
    choices = function(q)
        local marker = q:_markerModule()
        return marker and marker.MODES
    end,
    get = function(q)
        local marker = q:_markerModule()
        return marker and marker.mode(q) or "off"
    end,
    as_is = true,
    -- a line under the last choice: the switch below belongs to them
    separator_after_choices = true,
}
row{ key = "quran_marker_override", kind = "switch", default = false, at = "quran_marker_tap",
    label = _("Override built-in tap popups"),
    help = {
        _("Books with baked marker popups (interactive variants) normally keep their own popup."),
        _("On, the marker layer above replaces it everywhere."),
    },
}
-- KOReader asks the plugin whether it looks words of a language up
-- (main.lua supportsLanguage); nothing sets this key today
row{ key = "grammar_lookup", kind = "switch", default = true, owner = "main.lua" }

-- ── Dictionaries & translations ────────────────────────────────────────
row{ id = "dictionaries", kind = "group", at = "top",
    label = _("Dictionaries & translations"),
    help = { _("Which Quran dictionaries and translations show in popups, previews, and the Explorer, and their order.") },
}
-- The order and the visibility of each kind's dictionaries, for the ayah
-- popup's rings, the pickers and the More chooser (the first is the
-- preferred one). The global order below stays for word taps and
-- KOReader's own lookups
row{ id = "shelves", kind = "group", at = "dictionaries",
    label = _("Ayah resources: order & visibility"),
    help = {
        _("Per-kind order for the ayah popup rings and pickers: which tafsir shows first, and which dictionaries appear at all."),
        _("Tap to show or hide, hold to reorder."),
    },
}
row{ id = "shelf", kind = "door", at = "shelves",
    members = {
        { key = "tafsir", label = _("Tafsir") },
        { key = "grammar", label = _("Grammar") },
        { key = "overview", label = _("Surah overviews") },
    },
    label = function(member) return member.label end,
    enabled = function(q, member)
        local actions = q:_actionsModule()
        return actions and actions.dictShelfSpec
            and #actions.dictShelfSpec(q, member.key).default(q) > 0
    end,
    open = function(q, member)
        local actions = q:_actionsModule()
        if not (actions and actions.showSurfOrganizer) then return end
        actions.showSurfOrganizer(q, actions.dictShelfSpec(q, member.key))
    end,
}
row{ id = "dictionary_order", kind = "door", at = "dictionaries",
    label = _("Quran dictionary order"),
    help = {
        _("Reorder the Quran dictionaries in KOReader's own global list (word taps and standard lookups follow it)."),
        _("Ayah popups now ring per resource kind and follow the per-kind order above instead."),
    },
    open = function(q) q:showQuranDictOrder() end,
}
row{ id = "translations", kind = "group", at = "dictionaries", lazy = true,
    label = _("Translations"),
    help = {
        _("Which translations the plugin's reading windows and previews show, and their order."),
        _("The first enabled one is the one previews quote."),
        _("Ships with the Quran text package."),
    },
    items = function(q) return q:_translationMenuItems() end,
}
-- the translations switched off, and their order; with nothing stored the
-- defaults of quran_text.lua hold (DEFAULT_OFF; Saheeh International first)
row{ key = "translations_off", kind = "value", owner = "quran_text.lua" }
row{ key = "translations_order", kind = "value", owner = "quran_text.lua" }
row{ key = "preferred_grammar", kind = "choice", at = "dictionaries",
    prefix = _("Preferred grammar dictionary: "),
    help = {
        _("Which grammar dictionary the Grammar buttons and Explorer rows open when more than one is installed."),
        _("Auto prefers the fullest analysis (Quran Grammar over Lite)."),
    },
    choices = {
        { label = _("Auto (fullest installed)"), short = _("auto") },
        { value = "Quran Grammar", label = "Quran Grammar", short = _("Grammar") },
        { value = "Quran Grammar (Lite)", label = "Quran Grammar (Lite)", short = _("Lite") },
    },
}
-- the tafsir a "preferred tafsir" door opens: picked at first use, changed
-- by a hold on the panel's Tafsir button
row{ key = "preferred_tafsir", kind = "value", owner = "main.lua" }

-- ── Connections & marking ──────────────────────────────────────────────
row{ id = "connections", kind = "group", at = "top", separator = true,
    label = _("Connections & marking"),
    help = { _("In-book marking layers (repeated phrases, themes, similar ayahs) and how strictly similar-ayah matches are counted.") },
}
row{ id = "in_book_marking", kind = "group", at = "connections",
    label = _("In-book marking"),
    help = {
        MARKING_IS,
        MARKING_KEEPS_NOTHING,
        _("Toggles also live in the quick panel."),
    },
    needs = function(q) return q:_marksModule() end,
}
-- The mark layers are quran_marks.lua's (LAYERS: key, label, long_label,
-- default_style), and it reads and writes their keys. The menu gets the
-- teaching long form of a layer's name
row{ id = "marks", key = "marks_", kind = "switch", default = false, at = "in_book_marking",
    owner = "quran_marks.lua",
    members = function(q)
        local marks = q._marksModule and q:_marksModule()
        return marks and marks.LAYERS
    end,
    label = function(member) return member.long_label or member.label end,
    get = function(q, member) return q:_marksModule().enabled(q, member.key) end,
    set = function(q, value, member) q:_marksModule().setEnabled(q, member.key, value) end,
    panel = { when = "qul",
        id = function(member) return "mark_" .. member.key end,
        label = function(member) return _("Mark") .. " " .. member.label:lower() end,
        help = { MARKING_IS, MARKING_KEEPS_NOTHING } },
}
row{ id = "marks_style", key = "marks_style_", kind = "choice", member_default = "default_style",
    at = "in_book_marking",
    owner = "quran_marks.lua",
    members = function(q)
        local marks = q._marksModule and q:_marksModule()
        return marks and marks.LAYERS
    end,
    choices = function(q)
        local choices = {}
        for _i, st in ipairs(q:_marksModule().STYLES) do
            choices[#choices + 1] = { value = st.key, label = st.label }
        end
        return choices
    end,
    text = function(q, _r, member)
        local marks = q:_marksModule()
        local cur = marks.styleFor(q, member.key)
        local label = cur
        for _j, st in ipairs(marks.STYLES) do
            if st.key == cur then label = st.label end
        end
        return member.label .. " " .. _("style") .. ": " .. label:lower()
    end,
    get = function(q, member) return q:_marksModule().styleFor(q, member.key) end,
    set = function(q, value, member) q:_marksModule().setStyle(q, member.key, value) end,
}
-- Theme headings between the ayah groups: kept with the open book (a
-- style tweak of its own), switched by quran_bands.lua, which draws the
-- book again
row{ id = "theme_headings", kind = "switch", scope = "book", default = false, at = "in_book_marking",
    separator = true,
    owner = "quran_bands.lua",
    label = _("Theme headings in the text"),
    help = {
        _("Shows each theme's heading between its ayah group, Clear-Quran style: injected while reading, per book, no rebuild."),
        _("Toggling re-renders the book once."),
        _("Needs the qul data package; works on ayah-per-paragraph layouts."),
    },
    get = function(q)
        local bands = q:_bandsModule()
        return bands and bands.enabled(q) or false
    end,
    set = function(q, value)
        local bands = q:_bandsModule()
        if not bands then return end
        local ok, err = bands.setEnabled(q, value)
        if not ok and err then
            require("ui/uimanager"):show(require("ui/widget/infomessage"):new{
                icon = "notice-warning", text = err,
            })
        end
    end,
    panel = { id = "theme_headings", when = "qul",
        label = _("Theme headings"),
        help = { _("Theme headings between ayah groups, Clear-Quran style (re-renders the book when toggled).") },
        needs = function(q) return q._bandsModule and q:_bandsModule() end },
}
-- similar ayahs: the lowest match score shown (80 = strong matches only);
-- any stored number above 0 reads as "strong matches" in the row
row{ key = "similar_min_score", kind = "choice", default = 80, at = "connections",
    refresh = { "marks" },
    text = function(q)
        local strict = M.read(q.settings, "similar_min_score") > 0
        return _("Similar ayahs: ")
            .. (strict and _("strong matches") or _("all matches"))
    end,
    help = {
        _("The similar-ayah data is QUL's wording-match dataset, scored by match strength."),
        _("'Strong matches' hides weak word-overlap pairs from marks, counts, and lists."),
    },
    choices = {
        { value = 80, label = _("Strong matches only"),
          help = { _("Pairs with match score 80 or higher: the wording genuinely recurs (default).") } },
        { value = 0, label = _("All matches"),
          help = { _("Every recorded pair, including weak word-overlap matches.") } },
    },
}

-- ── Status bar (the footer): juz, manzil, hizb, rub', ruku, surah ──────
row{ id = "status_bar", kind = "group", at = "top", label = _("Status bar") }
row{ key = "show_juz_in_footer", kind = "switch", default = true, at = "status_bar",
    refresh = { "footer" },
    label = _("Show juz in status bar"),
    help = JUZ_IN_FOOTER,
    panel = { id = "juz_footer", when = "book", label = _("Juz in footer"), help = JUZ_IN_FOOTER },
}
row{ key = "juz_display", kind = "choice", default = "number_arabic", at = "status_bar",
    separator = true,
    refresh = { "footer" },
    enabled = { "show_juz_in_footer" },
    prefix = _("Juz format: "),
    help = {
        _("Choose how the juz is displayed in the footer status bar."),
        _("An asterisk (*) appears at juz boundaries."),
    },
    choices = JUZ_FORMATS,
}
row{ key = "show_manzil_in_footer", kind = "switch", default = false, at = "status_bar",
    refresh = { "footer" },
    label = _("Show manzil"),
    help = { _("Shows the manzil (1–7, the seven-day recitation division) in the status bar.") },
}
row{ key = "show_hizb_in_footer", kind = "switch", default = false, at = "status_bar",
    refresh = { "footer" },
    enabled = { "hizb" },
    label = _("Show hizb"),
    help = { _("Shows the hizb (half-juz) in the status bar, e.g. 'جزء ١ · حزب ١'.") },
}
row{ key = "show_rub_in_footer", kind = "switch", default = false, at = "status_bar",
    refresh = { "footer" },
    enabled = { "hizb", "show_hizb_in_footer" },
    label = _("Show hizb quarter (rub' al-hizb)"),
    help = RUB_IS,
}
row{ key = "show_ruku_in_footer", kind = "switch", default = false, at = "status_bar",
    separator = true,
    refresh = { "footer" },
    label = _("Show ruku (ع)"),
    help = { _("Shows the ruku (the ع reading unit, numbered within the surah) in the status bar.") },
}
row{ key = "show_surah_in_footer", kind = "switch", default = false, at = "status_bar",
    refresh = { "footer" },
    label = _("Show surah name"),
    help = { _("Shows the current surah name in the status bar (e.g. 'جزء ١ · الفاتحة').") },
}
-- "auto" follows the juz format's script (M.ARABIC_JUZ)
row{ key = "surah_display", kind = "choice", default = "auto", at = "status_bar",
    refresh = { "footer" },
    enabled = { "show_surah_in_footer" },
    prefix = _("Surah format: "),
    help = {
        _("Choose how the surah name is displayed in the footer."),
        _("'Auto' matches the juz format language."),
    },
    choices = SURAH_FORMATS,
}

-- ── Header bar ─────────────────────────────────────────────────────────
row{ id = "header_bar", kind = "group", at = "top", separator = true, label = _("Header bar") }
row{ key = "show_header_overlay", kind = "switch", default = false, at = "header_bar",
    separator = true,
    apply = function(q, value) q._header_overlay_enabled = value end,
    refresh = { "view", "margin" },
    label = _("Show header bar"),
    help = {
        HEADER_BAR_IS,
        _("A Quran book opened for the first time while the bar is on gets a top margin that holds the bar, if the one it would take is too small."),
        _("When you switch the bar on and the open book's top margin is too small, the plugin asks whether to raise it."),
        _("Quran menu > Setup shows the book's margins and sets what they need."),
    },
    panel = { id = "header_bar", when = "book", label = _("Header bar"), help = { HEADER_BAR_IS } },
}
row{ key = "show_juz_in_header", kind = "switch", default = true, at = "header_bar",
    refresh = { "view" },
    enabled = { "show_header_overlay" },
    label = _("Show juz"),
    help = {
        _("Shows the current juz on the right of the header bar."),
        _("Turn off to keep only hizb / rub', e.g. if juz detection is off for a book."),
    },
}
-- the bar draws the new format at its next paint: nothing is renewed here
row{ key = "header_juz_display", kind = "choice", default = "ordinal_arabic", at = "header_bar",
    separator = true,
    enabled = { "show_header_overlay", "show_juz_in_header" },
    prefix = _("Juz format: "),
    help = {
        _("Choose how the juz is displayed in the header bar."),
        _("An asterisk (*) appears at juz boundaries."),
    },
    choices = JUZ_FORMATS,
}
row{ key = "show_manzil_in_header", kind = "switch", default = false, at = "header_bar",
    refresh = { "all" },
    enabled = { "show_header_overlay" },
    label = _("Show manzil"),
    help = { _("Shows the manzil (1–7, the seven-day recitation division) on the right of the header bar.") },
}
row{ key = "show_hizb_in_header", kind = "switch", default = false, at = "header_bar",
    refresh = { "all" },
    enabled = { "hizb", "show_header_overlay" },
    label = _("Show hizb"),
    help = { _("Appends the hizb (half-juz) after the juz on the right of the header bar.") },
}
row{ key = "show_rub_in_header", kind = "switch", default = false, at = "header_bar",
    refresh = { "all" },
    enabled = { "hizb", "show_header_overlay", "show_hizb_in_header" },
    label = _("Show hizb quarter (rub' al-hizb)"),
    help = RUB_IS,
}
row{ key = "show_ruku_in_header", kind = "switch", default = false, at = "header_bar",
    separator = true,
    refresh = { "all" },
    enabled = { "show_header_overlay" },
    label = _("Show ruku (ع)"),
    help = { _("Appends the ruku (the ع reading unit, numbered within the surah) on the right of the header bar.") },
}
row{ key = "header_show_surah", kind = "switch", default = true, at = "header_bar",
    refresh = { "view" },
    enabled = { "show_header_overlay" },
    label = _("Show surah name"),
    help = { _("Shows the current surah name on the left side of the header bar.") },
}
row{ key = "show_page_in_header", kind = "switch", default = false, at = "header_bar",
    refresh = { "view" },
    enabled = { "show_header_overlay" },
    label = _("Show mushaf page"),
    help = {
        _("Shows the printed mushaf page number centered in the header (e.g. ٦٠٤), as a range like ٦٠٣/٦٠٤ when the screen straddles two mushaf pages."),
        _("The page grid is the book's own edition (Madani 604-page for Hafs, KFGQPC's per-riwayah layout for Warsh and others, the 610-page IndoPak layout)."),
        _("Only books with page markers."),
    },
}
row{ key = "header_page_display", kind = "choice", default = "arabic", at = "header_bar",
    refresh = { "view if open" },
    enabled = { "show_header_overlay", "show_page_in_header" },
    prefix = _("Page format: "),
    help = { _("Choose how the mushaf page number is displayed (Arabic-Indic or Latin digits, with or without a page label).") },
    choices = PAGE_FORMATS,
}
row{ key = "header_surah_display", kind = "choice", default = "arabic_with_surat", at = "header_bar",
    separator = true,
    enabled = { "show_header_overlay", "header_show_surah" },
    prefix = _("Surah format: "),
    help = { _("Choose how the surah name is displayed in the header bar.") },
    choices = SURAH_FORMATS,
}
-- a larger bar may need a larger top margin: asked after the menu's rows
-- are drawn again
row{ key = "header_font_size", kind = "number", default = 13, min = 8, max = 30, at = "header_bar",
    refresh = { "view", "menu", "margin" },
    enabled = { "show_header_overlay" },
    prefix = _("Font size: "),
    title = _("Header font size"),
}
row{ key = "header_text_gray", kind = "number", default = 5, min = 0, max = 10, at = "header_bar",
    refresh = { "view", "menu" },
    enabled = { "show_header_overlay" },
    text = function(q)
        local gray = M.read(q.settings, "header_text_gray")
        if gray == 0 then
            return _("Text gray: black")
        else
            return _("Text gray: ") .. gray
        end
    end,
    title = _("Header text gray level"),
    info = _("0 = black, 10 = light gray"),
    help = {
        _("Adjust text lightness."),
        _("0 = black, 10 = light gray."),
        _("Default 5."),
    },
}

-- ── Book & library ─────────────────────────────────────────────────────
row{ id = "book_library", kind = "group", at = "top",
    label = _("Book & library"),
    help = { _("Your preferred Quran book for go-to, where the picker looks for editions, and restoring reading data after a renamed-edition update.") },
}
row{ key = "preferred_book", kind = "book", at = "book_library",
    text = function(q)
        local f = q.settings:readSetting("preferred_book")
        local label = f and (f:match("([^/]+)%.epub$") or f)
            or _("not set")
        return _("Preferred Quran book: ") .. label
    end,
    help = {
        _("The book bookless jumps open."),
        _("Going to an ayah from the file manager's Quran Explorer opens this book there."),
        _("Picked on first use from your last-opened Quran book, the books folder, and reading history; change it here any time (your other editions stay one tap away in the same picker)."),
    },
    open = function(q) q:_pickPreferredBook() end,
}
-- The row shows the folder in use (main.lua _booksFolder: the stored one,
-- else a Quran folder in KOReader's home folder), as much of its end as
-- the row holds (a row is one line); the hold shows the whole path
row{ key = "books_folder", kind = "folder", at = "book_library",
    refresh = { "menu" },
    get = function(q) return q:_booksFolder() end,
    text = function(q)
        local dir = q:_booksFolder()
        return _("Quran books folder: ")
            .. (dir and q:_shortPath(dir, 32) or _("not set"))
    end,
    help = {
        _("Where downloaded books are saved, what \"My books\" lists, and where the book picker looks for Quran EPUBs."),
        _("Defaults to a Quran folder in your home directory; point it anywhere."),
    },
    -- under the help, before the folder in use
    now = _("Now:"),
}
row{ id = "restore_book_data", kind = "door", at = "book_library",
    label = _("Restore book data after update"),
    help = {
        _("After downloading renamed editions of the Quran EPUBs, this copies your reading data (highlights, progress) from the old filenames to the new ones."),
        _("Acts on the current folder; run it from the file browser with the books closed."),
    },
    open = function(q) q:restoreBookData() end,
}
-- what the plugin remembers of the reader's books and places
row{ key = "last_quran_book", kind = "value", owner = "main.lua" }
row{ key = "last_quran_place", kind = "value", owner = "quran_home_data.lua" }
row{ key = "quran_pending_goto", kind = "value", owner = "main.lua" }

-- ── Setup (quran_setup.lua): its row, made by Setup itself ─────────────
row{ id = "setup", kind = "door", at = "top",
    item = function(q)
        local setup = q:_setupModule()
        return setup and setup.menuItem(q)
    end,
}
-- Setup's three switches of the plugin's own file (its other settings are
-- kept with each book); Setup's menu shows them
row{ key = "style_guard", kind = "switch", default = true, lenient = true, owner = "quran_setup.lua" }
row{ key = "note_popups", kind = "switch", default = true, lenient = true, owner = "quran_setup.lua" }
row{ key = "popup_script_fonts", kind = "switch", default = true, lenient = true, owner = "quran_setup.lua" }

-- ── The quick panel and the other ordered surfaces ─────────────────────
-- (quran_actions.lua). A surface keeps its order and which of its items
-- show, under its own prefix: quran_panel, quran_card, quran_dictord_<kind>
row{ key = "quran_panel_left_align", kind = "switch", default = true, owner = "quran_actions.lua" }
row{ id = "surface_order", pattern = "<surface>_order", kind = "value", owner = "quran_actions.lua" }
row{ id = "surface_show", pattern = "<surface>_show_<item>", kind = "switch", default = true,
    owner = "quran_actions.lua" }

-- ── reading the registry ───────────────────────────────────────────────

--- A row by its id (or the row itself)
function M.row(id)
    if type(id) == "table" then return id end
    return BY_ID[id]
end

-- One default per key, taken from the rows: a key read with a default
-- anywhere in the plugin has its row here (the harness checks that no
-- readSetting call passes a default). A family's keys are not in this
-- table: M.defaultOf gives a member's default.
M.DEFAULTS = {}
for _i, r in ipairs(M.ROWS) do
    if r.key and not r.members and r.default ~= nil then M.DEFAULTS[r.key] = r.default end
end

--- A setting's value: the reader's own, or the default when the reader has
-- set none. Stores nothing.
-- settings: the plugin's settings (quran.settings); nil gives the default
-- key: a key of M.DEFAULTS, or of a family whose defaults live with its
--   members (marks_style_<layer>: the layers of quran_marks.lua)
-- family_default: the default of such a family's key; for a key of
--   M.DEFAULTS the table's default holds
function M.read(settings, key, family_default)
    local value
    if settings then value = settings:readSetting(key) end
    if value ~= nil then return value end
    local default = M.DEFAULTS[key]
    if default ~= nil then return default end
    return family_default
end

--- The key a row (or a member of a family) is stored under
function M.keyOf(r, member)
    r = M.row(r)
    if member and r.key then return r.key .. member.key end
    return r.key
end

--- A family's members, or nil where the module that owns them is missing
function M.membersOf(q, r)
    r = M.row(r)
    if type(r.members) == "function" then return r.members(q) end
    return r.members
end

--- The default of a row, or of a member of a family
function M.defaultOf(r, member)
    r = M.row(r)
    if member and r.member_default then return member[r.member_default] end
    return r.default
end

--- A choice's values
function M.choicesOf(q, r)
    r = M.row(r)
    if type(r.choices) == "function" then return r.choices(q) end
    return r.choices
end

--- A row's words in the menu where they hold no value
function M.labelOf(r, member)
    r = M.row(r)
    if type(r.label) == "function" then return r.label(member) end
    return r.label
end

--- A row's value now: the stored one, or its default. Stores nothing.
function M.get(q, r, member)
    r = M.row(r)
    if r.get then return r.get(q, member) end
    return M.read(q.settings, M.keyOf(r, member), M.defaultOf(r, member))
end

--- Is a switch on? (The row's own reading of an absent key and of a value
-- that is no boolean: see `default` in the head.)
function M.isOn(q, r, member)
    r = M.row(r)
    if r.get then return r.get(q, member) end
    local key = M.keyOf(r, member)
    if r.default == true then
        if r.lenient then return not q.settings:isFalse(key) end
        return q.settings:nilOrTrue(key)
    end
    return q.settings:isTrue(key)
end

--- Write a row's value and renew what shows it: the one change of a
-- setting, whichever door it came through. menu: the open menu, when the
-- change came through one.
function M.set(q, r, value, member, menu)
    r = M.row(r)
    if r.set then
        r.set(q, value, member)
    else
        q.settings:saveSetting(M.keyOf(r, member), value)
        if r.apply then r.apply(q, value, member) end
        q.settings:flush()
    end
    for _i, name in ipairs(r.refresh or {}) do
        M.REFRESH[name](q, value, menu)
    end
end

--- A press on a switch: it writes the opposite of what it read
function M.toggle(q, r, member, menu)
    r = M.row(r)
    M.set(q, r, not M.isOn(q, r, member), member, menu)
end

--- Can the row be pressed now? features: what this build of the plugin
-- has switched on ({ hizb = true }).
function M.isEnabled(q, r, member, features)
    r = M.row(r)
    if type(r.enabled) == "function" then return r.enabled(q, member) end
    local on = true
    for _i, name in ipairs(r.enabled) do
        if name == "hizb" then
            on = on and (features and features.hizb)
        else
            on = on and M.isOn(q, name)
        end
        if not on then return on end
    end
    return on
end

--- The name of a value in the row above its choices: the choice's short
-- name; for a value that is no choice, the fallback's (the default's)
function M.valueName(q, r, value)
    r = M.row(r)
    local function name(v)
        if r.shorts then
            if v == nil then return nil end
            return r.shorts[v]
        end
        for _i, c in ipairs(M.choicesOf(q, r) or {}) do
            if c.value == v then return c.short or c.label end
        end
    end
    local found = name(value)
    if found ~= nil then return found end
    if r.as_is and value ~= nil then return tostring(value) end
    if r.fallback ~= nil then return name(r.fallback) end
    return name(r.default)
end

--- A row's words where they hold its value ("Juz format: جزء ٣٠")
function M.textOf(q, r, member)
    r = M.row(r)
    if r.text then return r.text(q, r, member) end
    local value = M.get(q, r, member)
    if r.kind == "choice" then return r.prefix .. M.valueName(q, r, value) end
    return r.prefix .. value
end

--- A help text of several sentences: one sentence on a line (as Setup's)
function M.helpOf(help)
    if type(help) == "table" then return table.concat(help, "\n") end
    return help
end

--- The switches that have a tile in the quick panel, in the registry's
-- order: { id, label, help, when, needs, row, member }. A family gives
-- one tile for each member.
function M.panelTiles(q)
    local tiles = {}
    for _i, r in ipairs(M.ROWS) do
        local p = r.panel
        if p then
            if r.members then
                for _j, member in ipairs(M.membersOf(q, r) or {}) do
                    tiles[#tiles + 1] = { id = p.id(member), label = p.label(member), help = M.helpOf(p.help),
                        when = p.when, needs = p.needs, row = r, member = member }
                end
            else
                tiles[#tiles + 1] = { id = p.id, label = p.label, help = M.helpOf(p.help),
                    when = p.when, needs = p.needs, row = r }
            end
        end
    end
    return tiles
end

return M
