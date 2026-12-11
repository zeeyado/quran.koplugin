--[[--
quran_settings.lua: the defaults of the plugin's settings, and the one way
to read a setting with a default.

KOReader's LuaSettings:readSetting(key, default) WRITES the default into
the settings when the key is absent, and the plugin's next flush puts it
into quran.lua, where it reads as the reader's own choice from then on:
whichever read ran first in a session decided for good, and a default
changed later in the code never reached that reader. So the plugin reads
a setting that has a default only through M.read, which stores nothing,
and each default stands once, in M.DEFAULTS.

A function takes the module with require("quran_settings") inside itself,
never through a local of its file: the harness cuts some functions out of
their file and runs them alone (main.lua's _divertAyahAction,
_mushafPageString; quran_connections.lua's semanticFloor). KOReader puts
every plugin's folder on the module path; the harness puts the plugin's.

The settings registry (each setting declared once, and the menu built
from it) grows from this table.
GPL-3.0.
]]

local M = {}

-- One default per key. A key read with a default anywhere in the plugin is
-- here (the harness checks that no readSetting call passes a default).
M.DEFAULTS = {
    -- what a long-press on an ayah marker opens (main.lua _divertAyahAction;
    -- the menu's "Ayah long-press opens" row names it)
    ayah_longpress_action = "card",
    -- the status bar (footer): the juz's format, and the surah's name
    -- ("auto" follows the juz format's script, M.ARABIC_JUZ)
    juz_display = "number_arabic",
    surah_display = "auto",
    -- the header bar
    header_juz_display = "ordinal_arabic",
    header_surah_display = "arabic_with_surat",
    header_page_display = "arabic",
    header_font_size = 13,
    header_text_gray = 5,
    -- the plugin's reading windows (quran_reader.lua)
    reader_paging_mode = "auto",
    reader_text_layout = "auto",
    -- similar ayahs: the lowest match score shown (80 = strong matches only)
    similar_min_score = 80,
}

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

return M
