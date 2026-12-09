-- luacheck's settings for this plugin. CI runs, from the repository's root,
--     luacheck -- *.lua dev/*.lua dev/patches/*.lua
-- with luacheck 1.2.0 (the lua-check package of Ubuntu 26.04).
--
-- First KOReader's own settings (the plugin runs inside KOReader): LuaJIT,
-- KOReader's globals, no warning for unused arguments and loop variables or
-- for the implicit self, none for long lines.
std = "luajit"
unused_args = false
self = false
codes = true  -- each warning with its code, as the lists below name them
globals = { "G_reader_settings", "G_defaults", "table.pack", "table.unpack" }
read_globals = { "_ENV" }
ignore = {
    "211/__*", "231/__", "631", "dummy",  -- KOReader's
    -- a local whose name is an underscore and more is unused on purpose
    -- (the plugin's habit)
    "211/_.+", "231/_.+",
}
-- Not seen by luacheck (1.2.0, tried 2026-12-09): a loop variable "_" that
-- hides the translation function _ of gettext, even when the loop calls
-- _("...") inside; luacheck never reports a "_" that shadows another.

-- Then the warnings the code had when luacheck first ran on it (2026-12-09),
-- file by file, as code/name (luacheck names a warning by its variable,
-- never by its line), so that the code as it is passes and a new warning
-- fails. A change that ends one may take it out of its list.
files["dev/check_plugin_helpers.lua"].ignore = {
    "231/f", "311/a", "311/c", "311/calls", "311/col", "311/s", "311/sd",
    "311/st", "311/tp", "311/vs", "311/w", "311/wt", "411/a", "411/s",
    "411/top", "421/a", "421/body", "421/calls", "421/D", "421/det",
    "421/exists", "421/f", "421/fs", "421/inst", "421/line", "421/m",
    "421/mchunk", "421/popup", "421/pq", "421/r1", "421/r2", "421/s",
    "421/src", "421/trow", "421/UIM", "421/W", "431/_r1", "431/a", "431/body",
    "431/bq", "431/f", "431/inst", "431/m", "431/popup", "431/root", "431/s",
    "431/spec", "431/ss",
}
files["main.lua"].ignore = {
    "421/mod", "431/DataStorage", "431/dir", "431/Screen", "431/UIManager",
    "612",
}
files["quran_assets.lua"].ignore = {
    "431/rerender",
}
files["quran_browser.lua"].ignore = {
    "311/opts", "431/UIManager",
}
files["quran_qul.lua"].ignore = {
    "431/rows",
}
files["quran_setup.lua"].ignore = {
    "211/labelBox",
}
