-- The fewest passed checks ("ok") a run of check_plugin_helpers.lua must
-- reach, for each kind of run. The harness tells the kind itself:
--   with_data      it finds the book repository (QURAN_EBOOK_DIR, by default
--                  ../quran-ebook) and KOReader's libraries (KOREADER_DIR),
--                  so every part can run
--   without_data   anything less: GitHub's runner, a run without the book
--                  repository, a LuaJIT without KOReader
-- A change that adds checks leaves these numbers as they are. A change that
-- takes checks away lowers the number in the same commit and says why in
-- its message.
return {
    -- 2026-12-09: KOReader's LuaJIT on macOS with the book repository
    with_data = 3560,
    -- 2026-12-09: the LuaJIT of Ubuntu 26.04, as GitHub's runner has it
    without_data = 3018,
}
