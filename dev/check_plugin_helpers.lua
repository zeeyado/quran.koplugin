-- Standalone unit test for the v1.11 helpers, extracted live from main.lua
-- so the tested code cannot drift from the shipped code.

-- Path roots, portable across both layouts this file lives in:
--   quran-ebook monorepo   — run from repo root; plugin at tools/quran.koplugin/
--   quran.koplugin repo    — run from repo root (= the plugin); harness in dev/
-- Overrides: QURAN_PLUGIN_DIR, QURAN_EBOOK_DIR (data/ + output/ artifacts;
-- sections needing them skip when absent), KOREADER_DIR (sqlite/cre libs),
-- and the harness's own three below.
local function exists(p)
    local f = io.open(p)
    if f then f:close() return true end
    return false
end
local PLUGIN_DIR = os.getenv("QURAN_PLUGIN_DIR")
    or (exists("_meta.lua") and ".")
    or "tools/quran.koplugin"
-- A plugin module taken by require (quran_settings.lua, which functions the
-- checks cut out take inside themselves) comes from the plugin under test,
-- wherever the harness runs from, as KOReader puts the plugin's folder on
-- the module path
package.path = PLUGIN_DIR .. "/?.lua;" .. package.path
local DATA_ROOT = os.getenv("QURAN_EBOOK_DIR")
    or (exists("pyproject.toml") and ".")
    or "../quran-ebook"
local KO_DIR = os.getenv("KOREADER_DIR")
    or "/Applications/KOReader.app/Contents/koreader"
-- Staged real-db sections point mock instances at this dir, so the paths
-- the fake fs serves and the paths sqlite really opens stay identical.
local DATA_DIR = DATA_ROOT .. "/data"
local HARNESS_DIR = (arg and arg[0] and arg[0]:match("(.*)/")) or "."

-- What a run did. Every check goes through eq (harness.fail records a
-- failure that compares nothing), and every part that cannot run here
-- says so through harness.skip, in a line that starts with "skip". A failed
-- check does not stop the run: at the end it lists what it skipped and what
-- failed, prints "N ok, M skipped, F failed", and passes only with nothing
-- failed and at least as many checks as harness_floor.lua names for its
-- kind of run. An error that is not a check (a marker line missing from
-- main.lua, a stand-in reached by mistake, any other error) still stops the
-- run; the summary lists it as a failure, and the checks after it did not
-- run. For that the file runs itself once more inside xpcall, with the
-- run's record as its argument: `harness`, a table, because the main chunk
-- is at LuaJIT's limit of 200 locals (add none at this level).
--   QURAN_HARNESS_STRICT=1   a skipped part counts as a failure too
--   QURAN_HARNESS_STOP=1     stop at the first failure, as before (to debug)
--   QURAN_HARNESS_BOOKS=dir  the folder of the two real-data books below
--                            (default: the book repository's output/)
local harness = ...
if type(harness) ~= "table" then
    local run = { ok = 0, failed = {}, skipped = {},
        strict = os.getenv("QURAN_HARNESS_STRICT") == "1",
        stop = os.getenv("QURAN_HARNESS_STOP") == "1" }
    function run.fail(what)
        if run.stop then error("FAIL " .. what, 2) end
        run.failed[#run.failed + 1] = what
        print("FAIL " .. what)
    end
    function run.skip(why)
        run.skipped[#run.skipped + 1] = why
        print("skip " .. why)
        if run.strict then run.fail("skipped, and QURAN_HARNESS_STRICT is on: " .. why) end
    end
    -- a path in a temporary folder of this run's own: made at its first use
    -- (the name from os.tmpname, so two runs at once never share one) and
    -- removed with everything in it when the run ends
    function run.tmp(name)
        if not run.tmp_dir then
            run.tmp_file = os.tmpname()
            run.tmp_dir = run.tmp_file .. ".d"
            os.execute("mkdir '" .. run.tmp_dir .. "'")
        end
        return run.tmp_dir .. "/" .. name
    end
    -- The two real-data books the engine sections open. ONE command in the
    -- book repository makes both in its output/ (read dev/README.md first):
    --   quran-ebook build configs/bilingual/en_sahih.yaml configs/arabic/hafs_inline.yaml
    local books = os.getenv("QURAN_HARNESS_BOOKS") or (DATA_ROOT .. "/output")
    run.books = {
        cre = books .. "/quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih.epub",
        flow = books .. "/quran_hafs-uthmani_kfgqpc_flow_ar.epub",
    }
    local me = debug.getinfo(1, "S").source:gsub("^@", "")
    local ran, err = xpcall(function() return assert(loadfile(me))(run) end, debug.traceback)
    if run.tmp_dir then os.execute("rm -rf '" .. run.tmp_dir .. "'") end
    if run.tmp_file then os.remove(run.tmp_file) end
    local trace = {}
    if not ran then
        err = tostring(err)
        local msg = err:match("^(.-)\nstack traceback:") or err
        run.failed[#run.failed + 1] = "the run stopped here, so the checks after it did not run: " .. msg
        for line in (err:match("\nstack traceback:\n(.*)$") or ""):gmatch("[^\n]+") do
            if line:find("in function 'xpcall'", 1, true) or #trace >= 12 then break end
            trace[#trace + 1] = line
        end
    end
    -- The kind of run, for the floor: "with_data" when the book repository
    -- (QURAN_EBOOK_DIR) and KOReader's libraries (KOREADER_DIR) are both
    -- there, so that every part can run; "without_data" otherwise.
    local with_data = exists(DATA_ROOT .. "/pyproject.toml")
        and exists(KO_DIR .. "/common/lua-ljsqlite3/init.lua")
    if os.getenv("QURAN_EBOOK_DIR") and not exists(DATA_ROOT .. "/pyproject.toml") then
        run.failed[#run.failed + 1] = "QURAN_EBOOK_DIR names no book repository: " .. DATA_ROOT
    end
    local kind = with_data and "with_data" or "without_data"
    local read, floors = pcall(dofile, HARNESS_DIR .. "/harness_floor.lua")
    local floor = read and type(floors) == "table" and tonumber(floors[kind]) or nil
    if not floor then
        run.failed[#run.failed + 1] = "no floor for a run " .. kind .. " in " .. HARNESS_DIR .. "/harness_floor.lua"
    end
    print("")
    for _i, why in ipairs(run.skipped) do print("  skipped: " .. why) end
    for _i, what in ipairs(run.failed) do print("  failed: " .. what) end
    for _i, line in ipairs(trace) do print("    " .. line) end
    print(string.format("%d ok, %d skipped, %d failed (the floor for a run %s is %s)",
        run.ok, #run.skipped, #run.failed,
        with_data and "with the book repository's data and KOReader's libraries"
            or "without the book repository's data or KOReader's libraries",
        floor and (floor .. " ok") or "missing"))
    if #run.failed == 0 and run.ok >= floor then
        print("ALL HELPER TESTS PASS")
        os.exit(0)
    end
    print(#run.failed > 0 and "HELPER TESTS FAILED"
        or "HELPER TESTS FAILED: fewer checks ran than the floor in harness_floor.lua")
    os.exit(1)
end

local src = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")

local function extract(from_pat, to_pat)
    local i = src:find(from_pat, 1, true)
    assert(i, "start not found: " .. from_pat)
    local j = src:find(to_pat, i, true)
    assert(j, "end not found: " .. to_pat)
    return src:sub(i, j - 1)
end

-- SURAH_NAMES_ARABIC table + name map + helpers
local M = assert(loadstring(extract("local SURAH_NAMES_ARABIC = {", "-- Ayah counts per surah")
    .. extract("--- Normalize Arabic for surah-name matching",
               "-- ---------------------------------------------------------------------------")
    .. extract("local function markerPuaCodepoint(s)", "--- Read QCF word info")
    .. "\nreturn { norm = normalizeArabicName, map = SURAH_AR_NAME_TO_NUM, marker = markerPuaCodepoint }\n"))()

local function eq(got, want, label)
    if got ~= want then
        return harness.fail(string.format("%s: got %s want %s", label, tostring(got), tostring(want)))
    end
    harness.ok = harness.ok + 1
    print("ok  " .. label)
end

-- normalizeArabicName / map
eq(M.map[M.norm("البقرة")], 2, "bare name")
eq(M.map[M.norm("سورة البقرة")], 2, "with surat prefix")
eq(M.map[M.norm("ٱلْبَقَرَة")], 2, "vocalized wasla form")
eq(M.map[M.norm("الأنعام")], 6, "hamza form direct")
eq(M.map[M.norm("الانعام")], 6, "bare-alef variant")
eq(M.map[M.norm("يس")], 36, "ya-sin")
eq(M.map[M.norm("كتاب")], nil, "ordinary word no match")
eq(M.map[M.norm("عمران")], 3, "multi-word name: single word")
eq(M.map[M.norm("آل عمران")], 3, "multi-word name: full")

-- _warshToHafs / _hafsToWarsh (extracted live; _warshMap shimmed)
local wchunk = "local Quran = {}\nfunction Quran:_warshMap() return self._test_map end\n"
    .. extract("--- Map a book ayah number to the Hafs number",
               "--- Ayah-count table for dict-popup navigation")
    .. "\nreturn Quran\n"
local W = assert(loadstring(wchunk))()
-- toy surah: Warsh merges Hafs 2+3 into Warsh ayah 2 (row[w] = first Hafs)
local inst = { _riwayah = "warsh", _test_map = { [103] = {1, 2, 4} },
               _warshMap = W._warshMap, _warshToHafs = W._warshToHafs,
               _hafsToWarsh = W._hafsToWarsh }
eq(inst:_hafsToWarsh(103, 1), 1, "h2w before merge")
eq(inst:_hafsToWarsh(103, 2), 2, "h2w exact match")
eq(inst:_hafsToWarsh(103, 3), 2, "h2w mid-merge (exact search would miss)")
eq(inst:_hafsToWarsh(103, 4), 3, "h2w after merge")
eq(inst:_hafsToWarsh(104, 7), 7, "h2w non-divergent surah identity")
inst._riwayah = "hafs"
eq(inst:_hafsToWarsh(103, 3), 3, "h2w hafs book identity")
inst._riwayah = "warsh"

-- real-data invariant: for every divergent surah in warshalign.lua, every
-- Hafs ayah between two boundaries maps back to the covering Warsh ayah
local real = dofile(PLUGIN_DIR .. "/warshalign.lua")
inst._test_map = real
local pairs_checked = 0
for s, row in pairs(real) do
    for w = 1, #row do
        local last_h = (w < #row) and (row[w + 1] - 1) or row[w]
        for h = row[w], last_h do
            if inst:_hafsToWarsh(s, h) ~= w then
                harness.fail(string.format("real map: surah %d hafs %d -> %d want %d",
                    s, h, inst:_hafsToWarsh(s, h), w))
            end
            pairs_checked = pairs_checked + 1
        end
    end
end
eq(pairs_checked > 0, true, "real warshalign roundtrip (" .. pairs_checked .. " ayah mappings)")

-- _hafsToWarshStart: jumps land on the FIRST covering Warsh ayah
inst._hafsToWarshStart = W._hafsToWarshStart
inst._test_map = { [105] = { 1, 2, 2, 4 } }  -- warsh 2+3 split hafs 2..3
eq(inst:_hafsToWarsh(105, 2), 3, "h2w-start: plain inverse gives the LAST segment")
eq(inst:_hafsToWarshStart(105, 2), 2, "h2w-start: split lands on the first segment")
eq(inst:_hafsToWarshStart(105, 3), 3, "h2w-start: mid-merge covering ayah unchanged")
eq(inst:_hafsToWarshStart(105, 4), 4, "h2w-start: exact non-split unchanged")
inst._riwayah = "hafs"
eq(inst:_hafsToWarshStart(105, 2), 2, "h2w-start: hafs book identity")
inst._riwayah = "warsh"

-- _renameMap / _migrateSidecarsInDir (extracted live; KOReader modules stubbed)
local fake_fs  -- set per scenario: { [path] = "file" }, sidecars: { [epub_path] = true }
local fake_sidecars, update_calls
package.preload["docsettings"] = function()
    return {
        hasSidecarFile = function(_, path) return fake_sidecars[path] or false end,
        updateLocation = function(old, new, copy)
            table.insert(update_calls, { old = old, new = new, copy = copy })
        end,
    }
end
package.preload["libs/libkoreader-lfs"] = function()
    return {
        dir = function(_)
            local names = {}
            for p in pairs(fake_fs) do names[#names + 1] = p:match("[^/]+$") end
            table.sort(names)
            local i = 0
            return function() i = i + 1; return names[i] end
        end,
        attributes = function(path, what)
            if what == "mode" then return fake_fs[path] end
        end,
    }
end
local mchunk = "local logger = { info = function() end, dbg = function() end }\n"
    .. "local Quran = {}\n"
    .. extract("--- Lazy inverse rename map",
               "--- On opening a renamed book")
    .. "\nreturn Quran\n"
local MIG = assert(loadstring(mchunk))()
local real_map = dofile(PLUGIN_DIR .. "/renamemap.lua")
local OLD, NEW = next(real_map)  -- any real pair
local D = "/books"
local function run(scenario)
    fake_fs, fake_sidecars, update_calls = scenario.fs, scenario.sdr, {}
    local inst = { path = PLUGIN_DIR,
                   _renameMap = MIG._renameMap,
                   _migrateSidecarsInDir = MIG._migrateSidecarsInDir }
    local migrated, found = inst:_migrateSidecarsInDir(D, scenario.skip)
    return migrated, found, update_calls
end
-- 1: old epub still present -> COPY
local m, f, calls = run{
    fs = { [D.."/"..NEW..".epub"] = "file", [D.."/"..OLD..".epub"] = "file" },
    sdr = { [D.."/"..OLD..".epub"] = true } }
eq(m, 1, "migrate: old-present migrated")
eq(calls[1].copy, true, "migrate: old-present copies")
-- 2: old epub gone -> MOVE
m, f, calls = run{
    fs = { [D.."/"..NEW..".epub"] = "file" },
    sdr = { [D.."/"..OLD..".epub"] = true } }
eq(m, 1, "migrate: old-gone migrated")
eq(calls[1].copy, false, "migrate: old-gone moves")
-- 3: new sidecar already exists -> never overwritten
m, f, calls = run{
    fs = { [D.."/"..NEW..".epub"] = "file" },
    sdr = { [D.."/"..OLD..".epub"] = true, [D.."/"..NEW..".epub"] = true } }
eq(m, 0, "migrate: existing data never overwritten")
-- 4: open book skipped
m, f, calls = run{
    fs = { [D.."/"..NEW..".epub"] = "file" },
    sdr = { [D.."/"..OLD..".epub"] = true },
    skip = D.."/"..NEW..".epub" }
eq(m, 0, "migrate: open book skipped")
-- 5: unrelated epub ignored
m, f, calls = run{
    fs = { [D.."/some_other_book.epub"] = "file" },
    sdr = {} }
eq(m, 0, "migrate: unrelated book ignored")

-- markerPuaCodepoint
eq(M.marker("\239\148\135"), 0xF507, "bare medallion F507")
-- NBSP + waqf 06DF + PUA-waqf F652 + medallion F507 (the 2:8 cluster)
eq(M.marker("\194\160\219\159\239\153\146\239\148\135\194\160"), 0xF507, "2:8 full cluster")
-- unnumbered basmala ornament F61E only
eq(M.marker("\219\159\239\152\158"), 0, "ornament-only marker")
-- word with attached PUA mark must NOT be hijacked
eq(M.marker("\216\168\216\167\239\153\146"), nil, "word with attached PUA")
-- plain word, Farsi yeh (IndoPak letter)
eq(M.marker("\219\140\216\179"), nil, "farsi-yeh word")
-- empty / digits
eq(M.marker(""), nil, "empty")
eq(M.marker("123"), nil, "ascii digits")

-- quran_actions.findAyahForPage (module loaded whole with KOReader stubs;
-- binary search over synthetic ayah-anchor pages)
package.preload["dispatcher"] = function()
    return { registerAction = function() end }
end
package.preload["ui/uimanager"] = function()
    return { show = function() end, close = function() end,
             setDirty = function() end, broadcastEvent = function() end }
end
package.preload["gettext"] = function()
    return function(s) return s end
end
package.preload["logger"] = package.preload["logger"] or function()
    return { dbg = function() end, info = function() end, warn = function() end }
end
local QA = dofile(PLUGIN_DIR .. "/quran_actions.lua")

-- The quick panel shows a real TitledButtonDialog at runtime (gear + close-X
-- title bar). Here override the class factory to a spec-capturing stub, so
-- panel contents stay inspectable the way the ButtonDialog stub makes them.
QA._panelDialogClass = function()
    return { new = function(_, spec) return spec end }
end

-- Dispatcher sections: browser AND quick panel are GENERAL (assignable
-- in BOTH the FM and Reader gesture managers — browser since the owner
-- 2026-07-18 call, the panel since its ⑤C bookless launcher shape);
-- the remaining actions stay reader-only
do
    local reg = {}
    package.loaded["dispatcher"].registerAction = function(_, name, opts)
        reg[name] = opts
    end
    QA.registerDispatcherActions()
    eq(reg.quran_browser.general, true, "dispatch: browser is a GENERAL action")
    eq(reg.quran_browser.reader, nil, "dispatch: browser left the reader section")
    eq(reg.quran_browser.filemanager, nil, "dispatch: no FM-specific section either")
    eq(reg.quran_quick_panel.general, true, "dispatch: quick panel is GENERAL (⑤C bookless shape)")
    eq(reg.quran_quick_panel.reader, nil, "dispatch: quick panel left the reader section")
    eq(reg.quran_ayah_lookup.reader, true, "dispatch: ayah lookup stays reader-only")
    package.loaded["dispatcher"].registerAction = function() end
end

-- Fake book: surah 2 with 286 ayahs, 5 per page — ayah A's own anchor
-- ("#ayah-2-A") resolves to page 10 + floor((A-1)/5).
local fake_doc = {
    info = {},
    getPageFromXPointer = function(_, xp)
        local a = tonumber(xp:match("^#ayah%-2%-(%d+)$"))
        if a and a >= 1 and a <= 286 then
            return 10 + math.floor((a - 1) / 5)
        end
        return nil
    end,
}
local fake_quran = {
    ui = { document = fake_doc },
    bookAyahCount = function(_, s) return s == 2 and 286 or nil end,
    _findSurahForPage = function(_, _) return 2 end,
}

local s, a = QA.findAyahForPage(fake_quran, 10)
eq(s, 2, "findAyah: surah on first page")
eq(a, 1, "findAyah: first page -> ayah 1")
s, a = QA.findAyahForPage(fake_quran, 11)
eq(a, 6, "findAyah: page 11 -> ayah 6 (first anchor on page)")
s, a = QA.findAyahForPage(fake_quran, 10 + math.floor(280 / 5))
eq(a, 281, "findAyah: page of 281-285 -> ayah 281")
s, a = QA.findAyahForPage(fake_quran, 9999)
eq(a, nil, "findAyah: beyond end defaults to nil (ayah 1), not last")

-- Regression (owner repro 77:33 page reported as 77:50): anchors beyond
-- CREngine's lazy-pagination frontier resolve CLAMPED to the frontier
-- page. Surah of 50 ayahs, 5/page, true page(A) = 94 + ceil(A/5); frontier
-- at page 101 clamps every later anchor to 101. Reading page 101 (true
-- ayahs 31-35) must yield 31, not 50.
local clamp_doc = {
    info = {},
    getPageFromXPointer = function(_, xp)
        local a = tonumber(xp:match("^#ayah%-77%-(%d+)$"))
        if not a or a < 1 or a > 50 then return nil end
        local page = 94 + math.ceil(a / 5)
        if page > 101 then page = 101 end  -- lazy-pagination clamp
        return page
    end,
}
local clamp_quran = {
    ui = { document = clamp_doc },
    bookAyahCount = function(_, s) return s == 77 and 50 or nil end,
    _findSurahForPage = function(_, _) return 77 end,
}
s, a = QA.findAyahForPage(clamp_quran, 101)
eq(s, 77, "findAyah: clamp regression surah")
eq(a, 31, "findAyah: clamped far anchors do not hijack (31, not 50)")

-- Book without anchors: surah resolves, ayah gracefully nil
local no_anchor_quran = {
    ui = { document = { info = {}, getPageFromXPointer = function() return nil end } },
    bookAyahCount = function(_, s) return 286 end,
    _findSurahForPage = function(_, _) return 2 end,
}
s, a = QA.findAyahForPage(no_anchor_quran, 10)
eq(s, 2, "findAyah: anchorless book still returns surah")

-- visibleAyahRange: anchor arithmetic on the 5-per-page fake
fake_doc.getCurrentPage = function() return 11 end
local vs, vf, vl = QA.visibleAyahRange(fake_quran)
eq(vs .. ":" .. vf .. "\226\128\147" .. vl, "2:6\226\128\14710",
    "range: page 11 shows ayahs 6-10")
fake_doc.getCurrentPage = function() return 10 end
vs, vf, vl = QA.visibleAyahRange(fake_quran)
eq(vf .. "-" .. vl, "1-5", "range: first page shows ayahs 1-5")
fake_doc.getCurrentPage = nil

-- toggleJuzFooter: flipping from the quick panel must register/unregister
-- the show_juz_in_footer item and repaint. The content func is registered
-- for the whole book (onReaderReady), so the quick-panel toggle just flips
-- the setting + refreshes — no register/unregister, no reopen.
do
    local refreshed = 0
    local q = {
        settings = {
            _v = nil,
            nilOrTrue = function(self) return self._v == nil or self._v end,
            saveSetting = function(self, _k, v) self._v = v end,
            flush = function() end,
        },
        _refreshFooter = function() refreshed = refreshed + 1 end,
    }
    QA.toggleJuzFooter(q)   -- default (nil) = on -> turns OFF
    eq(q.settings._v, false, "footer-toggle: default-on flips the juz item off")
    eq(refreshed, 1, "footer-toggle: repaints the footer (no reopen needed)")
    QA.toggleJuzFooter(q)   -- off -> turns ON
    eq(q.settings._v, true, "footer-toggle: flips back on")
    eq(refreshed, 2, "footer-toggle: repaints again")
end

-- anchorConvention: static probe of the anchor's containing block
local conv_doc_start = {
    info = {},
    getPageFromXPointer = function(_, xp)
        if xp:find("ayah%-2%-2") then return 42 end
    end,
    getHTMLFromXPointer = function()
        return '<p class="ayah-text bilin " id="_doc_fragment_3_ ayah-2-2">TEXT</p>'
    end,
}
local conv_q = { ui = { document = conv_doc_start } }
eq(QA.anchorConvention(conv_q), "start", "conv: id on the ayah block -> start")
eq(conv_q._anchor_conv, "start", "conv: probe result cached")
local conv_doc_end = {
    info = {},
    getPageFromXPointer = function(_, xp)
        if xp:find("ayah%-2%-2") then return 42 end
    end,
    getHTMLFromXPointer = function()
        return '<p class="flow">text <a class="ayah-mark"'
            .. ' id="_doc_fragment_3_ ayah-2-2"></a> more</p>'
    end,
}
eq(QA.anchorConvention({ ui = { document = conv_doc_end } }), "end",
    "conv: inline end-marker -> end")
eq(QA.anchorConvention({ ui = { document = { info = {} } } }), "end",
    "conv: unprobeable engine defaults to end")
-- What the engine REALLY returns (installed KOReader, both DOM versions):
-- the flow end marker <span class="ayah-number"> is display:inline-block,
-- hence its own final node, so from_final_parent serializes the span WITH
-- the id on its opening tag. The tag decides, not the id position.
local function conv_of(block_html)
    return QA.anchorConvention({ ui = { document = {
        info = {},
        getPageFromXPointer = function(_, xp)
            if xp:find("ayah%-2%-2") then return 42 end
        end,
        getHTMLFromXPointer = function() return block_html end,
    } } })
end
eq(conv_of('<span class="ayah-number" id="_doc_fragment_3_ ayah-2-2">\217\162</span>'),
    "end", "conv: inline-block flow end marker (engine-real) -> end")
eq(conv_of('<div class="wbw-ayah standalone " id="_doc_fragment_3_ ayah-2-2"><inlineBox>'),
    "start", "conv: wbw ayah div (engine-real) -> start")
eq(conv_of('<p class="ayah-text standalone " id="_doc_fragment_3_ ayah-2-2">x</p>'),
    "start", "conv: arabic-only ayah block (engine-real) -> start")

-- visibleAyahRange DOM path: immune to the lazy-pagination clamp that
-- makes page-number comparison overshoot (anchors past the frontier all
-- report the frontier page)
local dom_range_doc = {
    info = {},
    getCurrentPage = function() return 101 end,
    getXPointer = function() return "/body/DocFragment[78]/x" end,
    getPageXPointer = function(_, p) return "PAGE" .. p end,
    compareXPointers = function(_, x1, x2)
        local function v(x)
            local pg = x:match("^PAGE(%d+)$")
            if pg then return (tonumber(pg) - 95) * 5 + 0.5 end
            return tonumber(x:match("ayah%-77%-(%d+)$"))
        end
        local v1, v2 = v(x1), v(x2)
        if not v1 or not v2 then return nil end
        if v2 > v1 then return 1 elseif v2 < v1 then return -1 else return 0 end
    end,
    getPageFromXPointer = function(_, xp)  -- clamp: later anchors stick at 101
        local aa = tonumber(xp:match("ayah%-77%-(%d+)"))
        if not aa or aa < 1 or aa > 50 then return nil end
        local page = 94 + math.ceil(aa / 5)
        return page > 101 and 101 or page
    end,
}
local dom_range_quran = {
    ui = { document = dom_range_doc },
    bookAyahCount = function(_, s2) return s2 == 77 and 50 or nil end,
    _findSurahForPage = function(_, _) return 77 end,
}
vs, vf, vl = QA.visibleAyahRange(dom_range_quran)
eq(vs, 77, "range-dom: surah")
eq(vf, 31, "range-dom: first from detection")
eq(vl, 35, "range-dom: DOM comparison stops at the page boundary (page clamp would say 50)")
eq(a, nil, "findAyah: anchorless book returns nil ayah")

-- DOM-order path (primary): compareXPointers resolution — immune to the
-- pagination clamp that made the page path report the surah's LAST ayah
-- (owner repro: 77:33 page detected as 77:50). Anchor value = ayah number;
-- the current position sits between anchors as a fraction.
local function mk_dom_doc(cur_val)
    return {
        info = {},
        getXPointer = function() return "CUR" end,
        compareXPointers = function(_, a, b)
            local function val(xp)
                if xp == "CUR" then return cur_val end
                return tonumber(xp:match("^#ayah%-77%-(%d+)$"))
            end
            local va, vb = val(a), val(b)
            if not va or not vb then return nil end
            if vb > va then return 1 elseif vb < va then return -1 else return 0 end
        end,
        getPageFromXPointer = function()
            error("DOM path available: page fallback must not run")
        end,
    }
end
local function mk_dom_quran(cur_val)
    return {
        ui = { document = mk_dom_doc(cur_val) },
        bookAyahCount = function(_, s) return s == 77 and 50 or nil end,
        _findSurahForPage = function(_, _) return 77 end,
    }
end
s, a = QA.findAyahForPage(mk_dom_quran(32.7), 580)
eq(s, 77, "findAyah DOM: surah")
eq(a, 33, "findAyah DOM: owner repro -> 33 (view top mid-33, before its end anchor)")
s, a = QA.findAyahForPage(mk_dom_quran(0.5), 580)
eq(a, 1, "findAyah DOM: view top before first anchor -> ayah 1")
s, a = QA.findAyahForPage(mk_dom_quran(50), 580)
eq(a, 50, "findAyah DOM: exactly at last anchor -> ayah 50")
s, a = QA.findAyahForPage(mk_dom_quran(99), 580)
eq(a, 50, "findAyah DOM: past all anchors (surah end matter) -> last ayah")

-- Fragment-prefixed ids (the 2026-07-12 root cause: CREngine renames
-- every EPUB id to "_doc_fragment_<N>_ <id>", N = 0-based spine index)
eq(QA.fragPrefix("/body/DocFragment[79]/body/p[65]/text().0"),
    "_doc_fragment_78_ ", "fragPrefix: parsed from view xpointer")
eq(QA.fragPrefix("CUR"), nil, "fragPrefix: nil for non-fragment xpointer")
eq(QA.fragPrefix(nil), nil, "fragPrefix: nil input")
-- crengine 137cba4a (DOM version 20260812, KOReader nightlies since
-- 2026-08-14): explicit [1] on every first sibling. Strings captured from
-- the installed engine (2026-10-01).
eq(QA.fragIndex("/body/DocFragment[79]/body/p[65]/text().0"), 79,
    "fragIndex: legacy shape (DOM 20240114)")
eq(QA.fragIndex("/body[1]/DocFragment[79]/body[1]/p[65]/text()[1].0"), 79,
    "fragIndex: explicit-[1] shape (DOM 20260812)")
eq(QA.fragPrefix("/body[1]/DocFragment[79]/body[1]/p[60]/span[1]/text()[1].0"),
    "_doc_fragment_78_ ", "fragPrefix: explicit-[1] shape")
eq(QA.fragPrefix("/body[1]/DocFragment[4]/body[1]/p[44]/span[1]"),
    "_doc_fragment_3_ ", "fragPrefix: element xpointer, no offset")
eq(QA.fragPrefix("/body[1]/DocFragment[19]/body[1]/div[1]/text()[123].60"),
    "_doc_fragment_18_ ", "fragPrefix: deep text offset")
eq(QA.fragIndex("/body[1]/p[3]/text()[1].0"), nil,
    "fragIndex: single-file doc (no DocFragment) -> nil")
eq(QA.fragIndex("/body[2]/DocFragment[3]/p"), nil,
    "fragIndex: only body[1] is the root")
eq(QA.fragIndex(42), nil, "fragIndex: non-string -> nil")

-- blockAyahId: the containment / convention probe, on engine-real
-- serializations (ids keep the "_doc_fragment_N_ " rename)
eq(select(2, QA.blockAyahId('<p class="ayah-text bilin " id="_doc_fragment_78_ ayah-77-30">x</p>')),
    30, "blockAyahId: renamed id on the ayah block")
eq(select(2, QA.blockAyahId('<p class="x" id="ayah-2-3">')), 3,
    "blockAyahId: plain id")
eq(select(2, QA.blockAyahId('  <div id="_doc_fragment_3_ ayah-2-2" class="wbw-ayah">')), 2,
    "blockAyahId: id before class, leading space")
eq(QA.blockAyahId('<span class="ayah-number" id="_doc_fragment_3_ ayah-2-2">2</span>'), nil,
    "blockAyahId: inline-block end marker is not an ayah block")
eq(QA.blockAyahId('<div class="surah-text">a<span class="ayah-number" id="_doc_fragment_3_ ayah-2-1">1</span></div>'),
    nil, "blockAyahId: an inner id never matches (flow paragraph)")
eq(QA.blockAyahId('<span class="hizb-marker">x</span>'), nil,
    "blockAyahId: hizb marker block (page tops at quarter-hizb boundaries)")
eq(QA.blockAyahId('<tabularBox T="MissingChildCell">x</tabularBox>'), nil,
    "blockAyahId: wbw word box")
eq(QA.blockAyahId('<p id="_doc_fragment_3_ ayah-2-2-x">'), nil,
    "blockAyahId: the id must END with ayah-S-A")

-- Engine-faithful fake: ONLY prefixed anchors resolve (plain forms
-- return nil, like the real engine's compareXPointers)
local FRAG_CUR = "/body/DocFragment[79]/body/p[60]/span/text().0"
local function mk_frag_doc(cur_val)
    return {
        info = {},
        getXPointer = function() return FRAG_CUR end,
        compareXPointers = function(_, x, y)
            local function val(xp)
                if xp == FRAG_CUR then return cur_val end
                return tonumber(xp:match("^#_doc_fragment_78_ ayah%-77%-(%d+)$"))
            end
            local vx, vy = val(x), val(y)
            if not vx or not vy then return nil end
            if vy > vx then return 1 elseif vy < vx then return -1 else return 0 end
        end,
        getPageFromXPointer = function()
            error("DOM path available: page fallback must not run")
        end,
    }
end
local frag_quran = {
    ui = { document = mk_frag_doc(32.7) },
    bookAyahCount = function(_, ss) return ss == 77 and 50 or nil end,
    _findSurahForPage = function(_, _) return 77 end,
}
s, a = QA.findAyahForPage(frag_quran, 2378)
eq(s, 77, "findAyah frag: surah")
eq(a, 33, "findAyah frag: prefixed anchors resolve (owner repro fixed)")

-- Containment precedence: ayah-by-ayah layouts mark the view-top block
-- (arabic paragraph id / translation ayah-ref) — that exact answer must
-- win over the DOM search, which lands one ayah late there (the view
-- top text node compares strictly after its own paragraph's anchor)
local function mk_contain_quran(cur_val, block_html)
    local d = mk_frag_doc(cur_val)
    d.getHTMLFromXPointer = function(_, _, _, _) return block_html end
    return {
        ui = { document = d },
        bookAyahCount = function(_, ss) return ss == 77 and 50 or nil end,
        _findSurahForPage = function(_, _) return 77 end,
    }
end
s, a = QA.findAyahForPage(mk_contain_quran(31.5,
    '<p class="ayah-text bilin" id="ayah-77-31"><span>…</span></p>'), 2378)
eq(a, 31, "findAyah containment: arabic paragraph id wins (off-by-one fixed)")
s, a = QA.findAyahForPage(mk_contain_quran(31.5,
    '<p class="translation" lang="en"><span class="ayah-ref">77:30</span> text</p>'), 2378)
eq(a, 30, "findAyah containment: translation ayah-ref wins")
s, a = QA.findAyahForPage(mk_contain_quran(32.7,
    "<p>inline flow, no ayah marker on the block</p>"), 2378)
eq(a, 33, "findAyah containment: unmarked block -> DOM search fallback")
s, a = QA.findAyahForPage(mk_contain_quran(31.5,
    '<p class="ayah-text bilin " id="_doc_fragment_78_ ayah-77-31"><span>x</span></p>'), 2378)
eq(a, 31, "findAyah containment: engine-real renamed id wins")
s, a = QA.findAyahForPage(mk_contain_quran(32.7,
    '<span class="ayah-number" id="_doc_fragment_78_ ayah-77-32">x</span>'), 2378)
eq(a, 33, "findAyah containment: an inline-block end marker never short-circuits")

-- start-anchored books (ayah + word layouts): the view top is a node
-- INSIDE the ayah's block, which compares AFTER that block's own anchor,
-- so the answer is the LAST anchor at-or-before it. First-at-or-after
-- is one ayah late wherever containment cannot fire (word-inline pages,
-- hizb-marker page tops), measured headlessly 2026-10-01.
do
    local function start_q(v)
        local q = mk_dom_quran(v)
        q._anchor_conv = "start"
        return q
    end
    eq(select(2, QA.findAyahForPage(start_q(32.7), 580)), 32,
        "findAyah DOM start-anchored: inside 32 -> 32 (end rule says 33)")
    eq(select(2, QA.findAyahForPage(start_q(1.2), 580)), 1,
        "findAyah DOM start-anchored: inside 1 -> 1")
    eq(select(2, QA.findAyahForPage(start_q(0.5), 580)), 1,
        "findAyah DOM start-anchored: before the first anchor -> 1")
    eq(select(2, QA.findAyahForPage(start_q(2), 580)), 2,
        "findAyah DOM start-anchored: exactly at anchor 2 -> 2")
    eq(select(2, QA.findAyahForPage(start_q(49.5), 580)), 49,
        "findAyah DOM start-anchored: inside 49 -> 49")
    eq(select(2, QA.findAyahForPage(start_q(50), 580)), 50,
        "findAyah DOM start-anchored: at the last anchor -> 50")
    eq(select(2, QA.findAyahForPage(start_q(99), 580)), 50,
        "findAyah DOM start-anchored: past all anchors -> 50")
end

-- visibleAyahRange, start-anchored: the block that OPENS the next page
-- compares before that page's first text node (engine-real: next =
-- ".../p[40]/text()[1].0", anchor 40 = p[40]); page numbers exclude it
do
    local CUR = "/body/DocFragment[4]/body/p[36]/text().0"  -- legacy shape: isolates F2/F4 from F1
    local d = {
        info = {},
        getCurrentPage = function() return 102 end,
        getXPointer = function() return CUR end,
        getPageXPointer = function(_, p) return "PAGE" .. p end,
        compareXPointers = function(_, x1, x2)
            local function v(x)
                if x == CUR then return 36.2 end
                if x == "PAGE103" then return 40.2 end
                return tonumber(x:match("^#_doc_fragment_3_ ayah%-2%-(%d+)$"))
            end
            local v1, v2 = v(x1), v(x2)
            if not v1 or not v2 then return nil end
            if v2 > v1 then return 1 elseif v2 < v1 then return -1 else return 0 end
        end,
        getPageFromXPointer = function(_, xp)
            local aa = tonumber(xp:match("ayah%-2%-(%d+)$"))
            if aa then return aa >= 40 and 103 or 102 end
        end,
    }
    local q = { ui = { document = d }, _anchor_conv = "start",
        bookAyahCount = function() return 286 end,
        _findSurahForPage = function() return 2 end }
    local _rs, rf, rl = QA.visibleAyahRange(q)
    eq(rf, 36, "range start-anchored: first = the top ayah")
    eq(rl, 39, "range start-anchored: the block opening the next page is excluded (40 -> 39)")
end

-- resolveAnchorPage: jump targets via plain, then offset-derived prefix
local resolve_doc = {
    getPageFromXPointer = function(_, xp)
        if xp == "#_doc_fragment_78_ surah-77" then return 2372 end
        if xp == "#_doc_fragment_78_ ayah-77-32" then return 2377 end
        return 1  -- engine returns 1 for unresolvable ids
    end,
    getXPointer = function() return FRAG_CUR end,
    getCurrentPage = function() return 2378 end,
}
local resolve_quran = {
    ui = { document = resolve_doc },
    _findSurahForPage = function(_, _) return 77 end,
}
eq(QA.resolveAnchorPage(resolve_quran, 77, nil), 2372,
    "resolve: surah header via derived fragment offset")
eq(resolve_quran._frag_offset, 2, "resolve: offset cached (79 - 77)")
eq(QA.resolveAnchorPage(resolve_quran, 77, 32), 2377,
    "resolve: ayah end-marker via cached offset")
eq(QA.resolveAnchorPage(resolve_quran, 78, nil), nil,
    "resolve: unresolvable id -> nil, never page 1")
local plain_doc_quran = {
    ui = { document = {
        getPageFromXPointer = function(_, xp)
            return xp == "#surah-3" and 42 or 1
        end,
    } },
}
eq(QA.resolveAnchorPage(plain_doc_quran, 3, nil), 42,
    "resolve: plain id works for non-fragment engines")
do
    local tried = {}
    local nq = { ui = { document = {
        getPageFromXPointer = function(_, xp)
            tried[#tried + 1] = xp
            return xp == "#_doc_fragment_78_ surah-77" and 2372 or 1
        end,
        getXPointer = function()
            return "/body[1]/DocFragment[79]/body[1]/p[60]/span[1]/text()[1].0"
        end,
        getCurrentPage = function() return 2378 end,
    } }, _findSurahForPage = function() return 77 end }
    eq(QA.resolveAnchorPage(nq, 77, nil), 2372,
        "resolve (explicit-[1] cur): surah header")
    eq(#tried, 2, "resolve (explicit-[1] cur): offset derived from the view xpointer, no 0..8 scan")
    eq(nq._frag_offset, 2, "resolve (explicit-[1] cur): offset cached (79 - 77)")
end

-- classifyDict / detectResources (resource auto-detection)
eq(QA.classifyDict("Tafsir Ibn Kathir (English)"), "tafsir", "classify: ibn kathir")
eq(QA.classifyDict("Tazkirul Quran (Wahiduddin Khan, English)"), "tafsir", "classify: tazkirul")
eq(QA.classifyDict("Fi Zilal al-Quran (Qutb, Urdu)"), "tafsir", "classify: fi zilal")
eq(QA.classifyDict("Asbab al-Nuzul — Al-Wahidi (أسباب النزول للواحدي)"), "asbab", "classify: asbab")
eq(QA.classifyDict("Quran I'rab"), "irab", "classify: irab")
eq(QA.classifyDict("Quran Grammar (Lite)"), "grammar", "classify: grammar lite")
eq(QA.classifyDict("Quran Word-by-Word (QPC Uthmani Hafs)"), "word", "classify: word dict")
eq(QA.classifyDict("Quran Surah Overview (English)"), "overview", "classify: overview")
eq(QA.classifyDict("Oxford English Dictionary"), nil, "classify: non-quran dict ignored")

local det_quran = { ui = { dictionary = { enabled_dict_names = {
    "Tafsir al-Muyassar (المیسر)", "Tafsir Ibn Kathir (English)",
    "Asbab al-Nuzul — Al-Wahidi (أسباب النزول للواحدي)",
    "Quran I'rab", "Quran Word-by-Word (QPC Uthmani Hafs)",
    "Oxford English Dictionary",
} } } }
local det = QA.detectResources(det_quran)
eq(#det.tafsir, 2, "detect: two tafsirs bucketed")
eq(det.asbab ~= nil, true, "detect: asbab found")
eq(det.irab, "Quran I'rab", "detect: irab found")
eq(det.overview, nil, "detect: overview absent")

-- G3 (owner 2026-07-18): grammar resolution — preferred setting wins,
-- else combined ("Quran Grammar") beats Lite, never last-enumerated
do
    local g_quran = { ui = { dictionary = { enabled_dict_names = {
        "Quran Grammar (Lite)", "Quran Grammar",
    } } } }
    local g = QA.detectResources(g_quran)
    eq(g.grammar, "Quran Grammar", "detect-g3: combined beats lite (auto)")
    eq(#g.grammar_all, 2, "detect-g3: both grammar dicts bucketed")
    g_quran.settings = { readSetting = function(_, k)
        return k == "preferred_grammar" and "Quran Grammar (Lite)" or nil
    end }
    g = QA.detectResources(g_quran)
    eq(g.grammar, "Quran Grammar (Lite)", "detect-g3: preferred setting wins")
    g_quran.settings = { readSetting = function(_, k)
        return k == "preferred_grammar" and "Not Installed Dict" or nil
    end }
    g = QA.detectResources(g_quran)
    eq(g.grammar, "Quran Grammar",
        "detect-g3: uninstalled preference falls back to combined")
end

-- ND-25 P1/P2 (round 17): kind-partitioned rings + per-shelf order
do
    -- overview_all: every language collected, res.overview = first
    local ov_quran = { ui = { dictionary = { enabled_dict_names = {
        "Quran Surah Overview (English)", "Quran Surah Overview (Urdu)",
    } } } }
    local ov = QA.detectResources(ov_quran)
    eq(#ov.overview_all, 2, "nd25: overview_all collects every language")
    eq(ov.overview, "Quran Surah Overview (English)",
        "nd25: res.overview = first enumerated")

    -- scopeResults: partition, auto resolution, shelf order, visibility
    local ring = {
        { dict = "Quran Grammar" },
        { dict = "Tafsir Ibn Kathir (English)" },
        { dict = "Quran I'rab" },
        { dict = "Tafsir al-Muyassar (المیسر)" },
        { dict = "Oxford English Dictionary" },
    }
    local kept, rk = QA.scopeResults(ring, "tafsir")
    eq(#kept, 2, "nd25-scope: tafsir-only ring")
    eq(kept[1].dict, "Tafsir Ibn Kathir (English)",
        "nd25-scope: original order kept without a shelf order")
    eq(rk, "tafsir", "nd25-scope: resolved kind echoed")
    kept = QA.scopeResults(ring, "auto")
    eq(#kept, 2, "nd25-scope: auto resolves to tafsir (KIND_RING_ORDER)")
    kept = QA.scopeResults(
        { { dict = "Quran I'rab" }, { dict = "Oxford English Dictionary" } },
        "auto")
    eq(#kept, 1, "nd25-scope: auto skips to the first kind present")
    eq(kept[1].dict, "Quran I'rab", "nd25-scope: irab survives auto")
    eq(QA.scopeResults(ring, "asbab"), nil,
        "nd25-scope: absent kind → nil (caller keeps the full ring)")
    eq(QA.scopeResults({ { dict = "Oxford English Dictionary" } }, "auto"),
        nil, "nd25-scope: no quran kinds at all → nil")
    kept = QA.scopeResults(ring, "tafsir", function(kk)
        eq(kk, "tafsir", "nd25-scope: visible_for gets the resolved kind")
        return { "Tafsir al-Muyassar (المیسر)",
            "Tafsir Ibn Kathir (English)" }
    end)
    eq(kept[1].dict, "Tafsir al-Muyassar (المیسر)",
        "nd25-scope: shelf order re-sorts the ring")
    kept = QA.scopeResults(ring, "tafsir", function()
        return { "Tafsir al-Muyassar (المیسر)" }
    end)
    eq(#kept, 1, "nd25-scope: hidden dicts drop from the ring")
    eq(QA.scopeResults(ring, "tafsir", function() return {} end), nil,
        "nd25-scope: everything hidden → nil (fallback full ring)")

    -- dictShelfSpec / dictRingVisible: preference seeds the head;
    -- organizer order + visibility win over it
    local dset = {}
    local dq = {
        ui = { dictionary = { enabled_dict_names = {
            "Tafsir al-Muyassar (المیسر)", "Tafsir Ibn Kathir (English)",
            "Quran Grammar (Lite)", "Quran Grammar",
        } } },
        settings = {
            isTrue = function(_, kk) return dset[kk] == true end,
            nilOrTrue = function(_, kk) return dset[kk] ~= false end,
            readSetting = function(_, kk) return dset[kk] end,
            saveSetting = function(_, kk, v) dset[kk] = v end,
            delSetting = function(_, kk) dset[kk] = nil end,
            flush = function() end,
        },
    }
    local tspec = QA.dictShelfSpec(dq, "tafsir")
    eq(tspec.prefix, "quran_dictord_tafsir", "nd25-shelf: settings prefix")
    dset.preferred_tafsir = "Tafsir Ibn Kathir (English)"
    eq(QA.dictRingVisible(dq, "tafsir")[1], "Tafsir Ibn Kathir (English)",
        "nd25-shelf: preferred_tafsir seeds the order head")
    eq(QA.dictRingVisible(dq, "grammar")[1], "Quran Grammar",
        "nd25-shelf: grammar default head = G3-resolved (combined)")
    QA._surfMove(dq, tspec, "Tafsir al-Muyassar (المیسر)", "up")
    eq(QA.dictRingVisible(dq, "tafsir")[1], "Tafsir al-Muyassar (المیسر)",
        "nd25-shelf: organizer reorder wins the ring order")
    QA._surfToggle(dq, tspec, "Tafsir Ibn Kathir (English)")
    eq(#QA.dictRingVisible(dq, "tafsir"), 1,
        "nd25-shelf: organizer hide drops from the ring")
end

-- ND-26 marker-tap layer (round 22): raw-href SUFFIX matching (the
-- CREngine _doc_fragment_N_ prefix never matters), the mode/override
-- gate, and the popup HTML (quran_marker.lua)
do
    local QM = dofile(PLUGIN_DIR .. "/quran_marker.lua")
    local k, s, a = QM.parseHref("#ayah-2-255")
    eq(k, "mark", "marker: bare self-href = mark")
    eq(s, 2, "marker: surah parsed")
    eq(a, 255, "marker: ayah parsed")
    k = QM.parseHref("#_doc_fragment_7_ayah-2-255")
    eq(k, "mark", "marker: fragment-prefixed self-href still matches")
    k, s, a = QM.parseHref("endnotes.xhtml#trans-2-255")
    eq(k, "note", "marker: baked translation noteref = note")
    k = QM.parseHref("#_doc_fragment_12_tafsir-114-6")
    eq(k, "note", "marker: baked tafsir noteref (prefixed) = note")
    eq(QM.parseHref("#page604"), nil, "marker: page anchors ignored")
    eq(QM.parseHref("/body/DocFragment/body/ul[2]/li[5]/text()[3].16"),
        nil, "marker: search xpointers ignored")
    eq(QM.parseHref(nil), nil, "marker: nil href ignored")
    local mset = {}
    local mq = { settings = {
        readSetting = function(_, kk) return mset[kk] end,
        isTrue = function(_, kk) return mset[kk] == true end,
    } }
    -- round 23: marks are intercepted EVEN with the layer Off — the
    -- self-href otherwise trips KOReader's stock footnote heuristic
    -- (marker text = a bare number) and pops the ayah block up
    local wk, ws, wa = QM.wants(mq, "#ayah-2-255")
    eq(wk, "mark", "marker: marks intercepted even with layer OFF")
    eq(ws, 2, "marker: wants returns surah (guards the patch call shape)")
    eq(wa, 255, "marker: wants returns ayah")
    mset.quran_marker_override = true
    eq(QM.wants(mq, "endnotes.xhtml#trans-2-255"), nil,
        "marker: notes stay baked while layer is OFF, even with override")
    mset.quran_marker_override = nil
    eq(QM.show(mq, 2, 255), true,
        "marker: show() with layer OFF swallows silently")
    mset.quran_marker_tap = "translation"
    eq((QM.wants(mq, "#ayah-2-255")), "mark",
        "marker: mode on intercepts marker anchors")
    eq(QM.wants(mq, "endnotes.xhtml#trans-2-255"), nil,
        "marker: baked noterefs DEFER by default (owner: maximal EPUB)")
    mset.quran_marker_override = true
    eq((QM.wants(mq, "endnotes.xhtml#trans-2-255")), "note",
        "marker: override setting captures baked noterefs")
    -- A link that ends at an ayah is ours only when the tapped element is
    -- an ayah marker. The juz links of a book's own contents page end the
    -- same way; taken for markers, a tap on a juz did nothing.
    do
        local elements = {
            marker = '<a class="ayah-mark-link" href="#_doc_fragment_3_ ayah-2-1"><inlineBox><span class="ayah-number">1</span></inlineBox></a>',
            juz = '<a href="#_doc_fragment_3_ ayah-2-142">juz 2</a>',
            two = '<a class="x ayah-mark-link y" href="#ayah-2-1">1</a>',
            near = '<a class="ayah-mark-links" href="#ayah-2-1">1</a>',
            other = '<span class="ayah-mark-link">1</span>',
        }
        local lq = { settings = mq.settings, ui = { document = {
            getHTMLFromXPointer = function(_doc, xp) return elements[xp] end,
        } } }
        eq(QM.linkClass(lq, { a_xpointer = "marker" }), "ayah-mark-link", "marker-link: the class of an ayah marker's link")
        eq(QM.linkClass(lq, { a_xpointer = "juz" }), "", "marker-link: a link without a class gives an empty class")
        eq(QM.linkClass(lq, { a_xpointer = "other" }), nil, "marker-link: an element that is no link is not named")
        eq(QM.linkClass(lq, {}), nil, "marker-link: no element, no class")
        eq(QM.linkClass(mq, { a_xpointer = "marker" }), nil, "marker-link: no document, no class")
        eq((QM.wants(lq, "#_doc_fragment_3_ ayah-2-1", { a_xpointer = "marker" })), "mark",
            "marker-link: a tap on an ayah marker is ours")
        eq(QM.wants(lq, "#_doc_fragment_3_ ayah-2-142", { a_xpointer = "juz" }), nil,
            "marker-link: a juz link of the contents page is NOT ours (the reader follows it)")
        eq((QM.wants(lq, "#ayah-2-1", { a_xpointer = "two" })), "mark",
            "marker-link: the class among other classes still counts")
        eq(QM.wants(lq, "#ayah-2-1", { a_xpointer = "near" }), nil,
            "marker-link: a class that only begins alike does not count")
        eq((QM.wants(lq, "#ayah-2-1", {})), "mark",
            "marker-link: when the element cannot be named, the target decides, as before")
        eq((QM.wants(lq, "#ayah-2-1")), "mark",
            "marker-link: no link table at all: as before")
        local throwing = { settings = mq.settings, ui = { document = {
            getHTMLFromXPointer = function() error("boom") end,
        } } }
        eq((QM.wants(throwing, "#ayah-2-1", { a_xpointer = "marker" })), "mark",
            "marker-link: an engine error falls back on the target")
    end
    mset.quran_marker_tap = "bogus"
    eq(QM.mode(mq), "off", "marker: unknown mode value degrades to off")
    mset.quran_marker_tap = "translation"
    local tq = {
        settings = mq.settings,
        surahName = function(_self, _n) return "Al-Baqarah" end,
        _textModule = function() return {
            ensureDb = function() return {} end,
            enabledTranslations = function() return { {
                name = "Sahih International",
                text = "Allah - <the> Ever-Living",
            } } end,
        } end,
    }
    local html = QM.contentHtml(tq, "translation", 2, 255)
    eq(html:find("Al%-Baqarah 2:255") ~= nil, true,
        "marker: popup title carries the ayah key")
    eq(html:find("&lt;the&gt;", 1, true) ~= nil, true,
        "marker: body html-escaped")
    eq(html:find("Sahih International", 1, true) ~= nil, true,
        "marker: translation source line present")
    -- round 24: label sits ABOVE its text (a trailing label hid below
    -- the fold on long ayahs), and EVERY enabled translation renders
    eq(html:find("Sahih International", 1, true)
        < html:find("Ever%-Living"), true,
        "marker: translation label precedes its text")
    local t2 = {
        settings = mq.settings,
        surahName = tq.surahName,
        _textModule = function() return {
            ensureDb = function() return {} end,
            enabledTranslations = function() return {
                { name = "Sahih International", text = "First text." },
                { name = "Maududi", text = "Second text." },
            } end,
        } end,
    }
    local html2 = QM.contentHtml(t2, "translation", 2, 255)
    eq(html2:find("Maududi", 1, true) ~= nil, true,
        "marker: second enabled translation renders too")
    eq(html2:find("Second text.", 1, true)
        > html2:find("First text.", 1, true), true,
        "marker: translations keep roster order")
    eq(QM.contentHtml({ settings = mq.settings }, "translation", 2, 255),
        nil, "marker: no text package = nil (honest notification path)")
    -- 2026-11-10: text direction per block. MuPDF draws an RTL paragraph
    -- left-aligned and scrambles the word after a zero-width non-joiner
    -- (Persian, Dari, Kurdish) unless its block says dir="rtl".
    eq(QM.textDir("In the name of Allah"), "ltr", "dir: English is ltr")
    eq(QM.textDir("\216\168\217\135 \217\134\216\167\217\133 \216\174\216\175\216\167\217\136\217\134\216\175"),
        "rtl", "dir: Persian is rtl")
    eq(QM.textDir("(1) \216\168\216\179\217\133"), "rtl",
        "dir: leading digits and brackets are skipped")
    eq(QM.textDir("\194\171Au nom d'Allah\194\187"), "ltr",
        "dir: a leading guillemet is neutral, French is ltr")
    eq(QM.textDir("\208\146\208\190 \208\184\208\188\209\143"), "ltr",
        "dir: Cyrillic is ltr")
    eq(QM.textDir("\215\145\215\169\215\157"), "rtl", "dir: Hebrew is rtl")
    eq(QM.textDir("\222\132\222\168\222\144\222\176\222\137\222\168"), "rtl",
        "dir: Thaana (Divehi) is rtl")
    eq(QM.textDir("\223\138\223\159\223\138\223\171"), "rtl",
        "dir: N'Ko (Bambara editions) is rtl")
    eq(QM.textDir("\229\165\137\232\135\179\228\187\129"), "ltr",
        "dir: Chinese is ltr")
    eq(QM.textDir("\224\164\133\224\164\178\224\165\141\224\164\178\224\164\190\224\164\185"), "ltr",
        "dir: Devanagari is ltr")
    eq(QM.textDir("\226\128\143abc"), "rtl", "dir: a right-to-left mark decides")
    eq(QM.textDir("\239\180\191 And when"), "ltr",
        "dir: an ornate parenthesis is neutral")
    eq(QM.textDir("\226\128\156\216\167\217\132\216\173\217\133\216\175"), "rtl",
        "dir: a curly quote before Arabic is skipped")
    eq(QM.textDir(""), "ltr", "dir: empty text is ltr")
    eq(QM.textDir(nil), "ltr", "dir: nil is ltr")
    eq(QM.textDir("123 ... !?"), "ltr", "dir: no strong letter at all is ltr")
    local t3 = {
        settings = mq.settings,
        surahName = tq.surahName,
        _textModule = function() return {
            ensureDb = function() return {} end,
            enabledTranslations = function() return {
                { name = "Sahih International", text = "First text." },
                -- Dari 1:2 opening words, with a zero-width non-joiner
                { name = "\216\175\216\177\219\140",
                  text = "\216\170\217\133\216\167\217\133\219\140 \216\179\217\190\216\167\216\179 \217\136 \216\179\216\170\216\167\219\140\216\180\226\128\140\217\135\216\167" },
            } end,
        } end,
    }
    local html3 = QM.contentHtml(t3, "translation", 1, 2)
    eq(html3:find('<div><i>Sahih International</i></div><div>First text.</div>', 1, true) ~= nil,
        true, "dir: an LTR translation block is byte-identical to before")
    eq(html3:find('<div style="margin-top: 0.4em" dir="rtl"><i>', 1, true) ~= nil, true,
        "dir: an RTL edition name carries dir=rtl")
    eq(select(2, html3:gsub('<div dir="rtl">', "")), 1,
        "dir: exactly the RTL text block carries dir=rtl")
end

-- quran_browser: item construction + navigation (Menu/Screen stubbed)
package.preload["ui/widget/menu"] = function()
    return {
        new = function(_, spec)
            local m = {
                title = spec.title,
                item_table = spec.item_table,
                paths = {},
                switch_log = {},
            }
            m.switchItemTable = function(self2, title, items, focus)
                self2.title = title
                self2.item_table = items
                table.insert(self2.switch_log,
                    { title = title, n = #items, focus = focus })
            end
            -- F30: real Menu reports the first row on the visible page;
            -- tests set _first_visible to simulate a scrolled screen.
            m.getFirstVisibleItemIndex = function(self2)
                return self2._first_visible or 1
            end
            -- ND-5: stock chevron dimming, for the cycle-override pin
            local function chev()
                return { enabled = true,
                    enableDisable = function(self3, v) self3.enabled = v end }
            end
            m.page, m.page_num = 1, 1
            m.page_info_left_chev, m.page_info_right_chev = chev(), chev()
            m.updatePageInfo = function(self2)
                self2.page_info_left_chev:enableDisable(self2.page > 1)
                self2.page_info_right_chev:enableDisable(
                    self2.page < self2.page_num)
            end
            m.swipe_log = {}
            m.onSwipe = function(self2, _arg, ges)
                table.insert(self2.swipe_log, ges.direction)
            end
            m.title_bar_left_icon = spec.title_bar_left_icon
            m.onLeftButtonTap = spec.onLeftButtonTap
            -- ND-11/ND-18 surfaces
            m.items_per_page = spec.items_per_page
            m.return_button = { { width = 2 } }
            return m
        end,
    }
end
package.preload["device"] = function()
    return { screen = { getWidth = function() return 800 end,
                        getHeight = function() return 1200 end,
                        scaleBySize = function(_, n) return n end } }
end
package.preload["ui/widget/infomessage"] = function()
    return { new = function(_, spec) return spec end }
end
local UIM = require("ui/uimanager")
local _shown, _show_count
_show_count = 0
UIM.show = function(_, w)
    _shown = w
    _show_count = _show_count + 1
end
UIM.close = function(_, _) end
UIM.nextTick = UIM.nextTick or function(_, _fn) end   -- panel organizer refresh

local QB = dofile(PLUGIN_DIR .. "/quran_browser.lua")
local bq = {
    _is_quran_book = true,
    ui = { document = mk_dom_doc(32.7), dictionary = { enabled_dict_names = {
        "Tafsir al-Muyassar (المیسر)", "Quran I'rab",
    } } },
    bookAyahCount = function(_, s) return s == 77 and 50 or 20 end,
    _findSurahForPage = function(_, _) return 77 end,
    _warshToHafs = function(_, s, a) return a end,
    _hafsToWarsh = function(_, s, a) return a end,
    surahName = function(_, s) return "Surah" .. s end,
    surahNameArabic = function(_, s) return "AR" .. s end,
    juzBoundary = function(_, j) return (j <= 30) and 2 or nil, 100 + j end,
    openAyahPopup = function() end,
    openSurahOverviewPopup = function() end,
}
bq.ui.document.getCurrentPage = function() return 580 end

QB.show(bq, QA)
eq(_shown ~= nil, true, "browser: menu shown")
local root = _shown.item_table
-- R4 typed groups (2026-07-18 night): nav → Language & roots /
-- Themes & connections / Reading → Library; the old D-R3-18 rows live
-- INSIDE the groups unchanged (counts, dim-to-toast, order)
eq(#root, 8, "browser: 8 root items (R4 typed groups — one page)")
eq(root[1].text:find("Surah77 77:33", 1, true) ~= nil, true,
    "browser: root shows detected position")
eq(root[2].text, "Search", "browser: global search row")
eq(root[5].text, "Language & roots", "browser: language group row")
eq(root[6].text, "Themes & connections", "browser: connections group row")
eq(root[7].text, "Reading", "browser: reading group row")
eq(root[8].text, "Library & assets", "browser: library closes the root")
root[5].callback()
local lang_g = _shown.item_table
eq(#lang_g, 3,
    "browser-group: language = roots + irab + masaq (no grammar dict installed)")
eq(lang_g[1].text, "Root explorer", "browser-group: root explorer leads language")
eq(lang_g[1].dim, true, "browser-group: root explorer dims without the lane pack")
eq(lang_g[2].text, "I'rab", "browser-group: installed irab dict row")
eq(lang_g[3].text, "Word grammar (MASAQ)", "browser-group: masaq closes language")
eq(lang_g[3].dim, true, "browser-group: MASAQ row dims without the pack")
root[6].callback()
local conn_g = _shown.item_table
eq(#conn_g, 4, "browser-group: four connection rows")
eq(conn_g[1].text, "Topics", "browser-group: topics leads connections")
eq(conn_g[4].text, "Narratives", "browser-group: narratives close connections")
eq(conn_g[1].dim, true, "browser-group: topics dim without the qul package")
root[7].callback()
local read_g = _shown.item_table
eq(#read_g, 1, "browser-group: reading = the one installed tafsir corpus")
eq(read_g[1].text, "Tafsirs", "browser-group: tafsirs row (picker-or-direct)")
eq(read_g[1].mandatory, "1", "browser-group: tafsir count column")
root[3].callback()  -- Surahs
eq(_shown.switch_log[4].n, 114, "browser: surah list has 114 items")
_shown.item_table[10].callback()  -- surah 10 screen
eq(_shown.switch_log[5].n, 12,
    "browser: surah screen is the HUB (3 base + tafsir + 4 conn + 2 DA-7 + irab + masaq)")
local hub = _shown.item_table
eq(hub[4].text, "Tafsir", "hub: this-surah tafsir row")
eq(hub[5].text, "Themes", "hub: themes row")
eq(hub[6].text, "Topics", "hub: topics row")
eq(hub[7].text, "Similar ayahs", "hub: similar row")
eq(hub[8].text, "Repeated phrases (mutashabihat)", "hub: phrases row (long label in the browser)")
eq(hub[9].text, "Figures", "hub: DA-7 figures row")
eq(hub[10].text, "Narratives", "hub: DA-7 narratives row")
eq(hub[11].text, "I'rab", "hub: linguistic trio beneath the content rows (D-R3-18)")
eq(hub[12].text, "Word grammar (MASAQ)", "hub: MASAQ corpus row joins the trio")
eq(hub[5].dim, true, "hub: conn rows dim without the qul package")
eq(hub[9].dim, true, "hub: DA-7 rows dim without the connections package")
eq(hub[12].dim, true, "hub: MASAQ row dims without the pack")
-- R3-F18: the surah screen's overview row rides the unified route
-- (it always opened the popup before — opposite of the quick panel).
-- Resources are detected at BUILD time, so install the overview dict
-- BEFORE navigating to the screen.
eq(_shown.item_table[2].text, "Surah overview",
    "r3-f18: overview row on the surah screen")
eq(_shown.item_table[2].dim, true,
    "r3-f19: overview row dims without an overview dict")
eq(_shown.item_table[3].text, "Ayahs", "r3-f20: ayah count in the count column")
eq(_shown.item_table[3].mandatory, "20", "r3-f20: surah-screen ayah count value")
bq.ui.dictionary.enabled_dict_names = {
    "Tafsir al-Muyassar (المیسر)", "Quran I'rab", "Surah Overviews (X)",
}
bq.canReaderTafsir = function() return true end
local ov_opened
bq._readerModule = function()
    return { showOverview = function(_q, s2, o2)
        ov_opened = s2 .. "|" .. tostring(o2.back_label)
        return true
    end }
end
QB.show(bq, QA)
_shown.item_table[3].callback()   -- Surahs
_shown.item_table[10].callback()  -- surah 10 screen (overview installed)
local ov_row = _shown.item_table[2]
eq(ov_row.dim, nil, "r3-f18: overview row live with the dict installed")
ov_row.callback()
eq(ov_opened, "10|←",
    "r3-f18: overview opens on the Reader route with the bare arrow")
bq._openTargetFor = function(_, k)
    return k == "overview" and "popup" or "reader"
end
local ov_popup
bq.openSurahOverviewPopup = function(_, s2) ov_popup = s2 end
ov_row.callback()
eq(ov_popup, 10, "r3-f18: a popup target routes the row to the popup")
bq._openTargetFor = nil
bq.openSurahOverviewPopup = function() end
bq._readerModule = nil
bq.canReaderTafsir = nil
bq.ui.dictionary.enabled_dict_names = {
    "Tafsir al-Muyassar (المیسر)", "Quran I'rab",
}
QB.show(bq, QA)  -- fresh instance
_shown.item_table[4].callback()  -- Juz
eq(_shown.switch_log[1].n, 30, "browser: juz list has 30 items")
QB.show(bq, QA)
eq(_shown.item_table[1].text, "Current position:  Surah77 77:33",
    "uap: root row carries the position label (range-aware, round 7)")
_shown.item_table[1].callback()  -- Current position → SURAH page (round 6)
local sur_items = _shown.item_table
eq(_shown.title, "Surah77", "uap: position lands on the surah page")
eq(sur_items[1].text, "On this page: 77:33",
    "uap: visible range promoted as the first row")
eq(sur_items[1].separator, true, "uap: range row banded from the hub")
eq(sur_items[2].text, "Go to surah", "uap: surah hub rows follow")
sur_items[1].callback()          -- the range row opens the old landing
local pos_items = _shown.item_table
eq(_shown.title, "Surah77 77:33", "uap: range row opens the unified ayah page")
eq(pos_items[1].text, "Translations", "uap: Translations row first (D-R3-3)")
eq(pos_items[2].text, "Go to this ayah in the book", "uap: goto row")
eq(pos_items[2].separator, true,
    "d-r4-5: read/navigate band closes before the corpus rows")
eq(pos_items[3].text, "Tafsir", "uap: tafsir row from installed dicts")
eq(pos_items[4].text, "I'rab", "uap: irab row")
eq(#pos_items, 6, "uap: 6 items (no asbab, no qul db here)")

-- gotoAyah convention routing through the UAP "Go to" row
package.preload["ui/event"] = function()
    -- an event as KOReader makes one: the handler's name and the arguments
    return { new = function(_, name, ...) return { handler = "on" .. tostring(name), args = { ... } } end }
end
package.loaded["ui/event"] = nil
local jump_log = {}
local QA_start = setmetatable({
    anchorConvention = function() return "start" end,
    resolveAnchorRef = function(_q, js, ja)
        table.insert(jump_log, js .. ":" .. tostring(ja))
        return "#the-anchor", 99
    end,
}, { __index = QA })
local bq_jump = {
    _is_quran_book = true,
    ui = { document = mk_dom_doc(32.7), handleEvent = function() end,
           dictionary = { enabled_dict_names = {} } },
    bookAyahCount = function(_, s2) return s2 == 77 and 50 or 20 end,
    _findSurahForPage = function(_, _) return 77 end,
    _warshToHafs = function(_, _s2, a2) return a2 end,
    _hafsToWarsh = function(_, _s2, a2) return a2 end,
    surahName = function(_, s2) return "Surah" .. s2 end,
    surahNameArabic = function(_, s2) return "AR" .. s2 end,
    juzBoundary = function(_, j) return (j <= 30) and 2 or nil, 100 + j end,
    openAyahPopup = function() end,
    openSurahOverviewPopup = function() end,
}
bq_jump.ui.document.getCurrentPage = function() return 580 end
QB.show(bq_jump, QA_start)
_shown.item_table[1].callback()          -- surah page (round 6)
_shown.item_table[1].callback()          -- range row → ayah page
jump_log = {}
_shown.item_table[2].callback()          -- Go to this ayah
eq(jump_log[1], "77:33", "uap-goto: start-anchored book resolves anchor A")
local QA_end = setmetatable({
    anchorConvention = function() return "end" end,
    resolveAnchorRef = function(_q, js, ja)
        table.insert(jump_log, js .. ":" .. tostring(ja))
        return "#the-anchor", 99
    end,
}, { __index = QA })
QB.show(bq_jump, QA_end)
_shown.item_table[1].callback()          -- surah page (round 6)
_shown.item_table[1].callback()          -- range row → ayah page
jump_log = {}
_shown.item_table[2].callback()
eq(jump_log[1], "77:32", "uap-goto: end-anchored book resolves anchor A-1")

-- quran_assets: pure helpers (network/fs paths not exercised here).
-- The asset-source switch reads/writes settings at item-build time, so
-- datastorage/luasettings get in-memory stands-ins (persistent across
-- opens within this run, like the real file-backed ones).
package.preload["datastorage"] = package.preload["datastorage"] or function()
    return { getSettingsDir = function() return "/nonexistent-settings" end,
             getDataDir = function() return "/nonexistent-data" end }
end
package.preload["luasettings"] = package.preload["luasettings"] or function()
    local stores = {}
    return { open = function(_, path)
        local s = stores[path]
        if not s then
            s = { _d = {} }
            s.readSetting = function(_, k, d)
                local v = s._d[k]
                if v == nil then return d end
                return v
            end
            s.saveSetting = function(_, k, v) s._d[k] = v; return s end
            s.delSetting = function(_, k) s._d[k] = nil; return s end
            s.flush = function() return s end
            stores[path] = s
        end
        return s
    end }
end
local QAS = dofile(PLUGIN_DIR .. "/quran_assets.lua")

eq(QAS.versionNewer("1.10", "1.9"), true, "assets: 1.10 newer than 1.9")
eq(QAS.versionNewer("1.9", "1.10"), false, "assets: 1.9 not newer than 1.10")
eq(QAS.versionNewer("1.4", "1.4"), false, "assets: equal versions not newer")
eq(QAS.versionNewer("2.0", "1.99"), true, "assets: major beats minor")
eq(QAS.versionNewer("1.1", nil), true, "assets: any version newer than unknown")
eq(QAS.versionNewer(nil, "1.0"), false, "assets: nil candidate never newer")

-- resolveUrl: whitespace trim + test-mode re-base (every fetch routes
-- through this; manifests embed absolute official URLs, which since the
-- repo split live in TWO homes: books on quran-ebook releases, dict/data
-- assets on the quran.koplugin "assets" bucket; test-build is ONE bucket)
do
    local OB = "https://github.com/zeeyado/quran-ebook/releases/latest/download"
    local DB = "https://github.com/zeeyado/quran.koplugin/releases/download/assets"
    local TB = "https://github.com/zeeyado/quran-ebook/releases/download/test-build"
    eq(QAS.resolveUrl(OB .. "/catalog.json", "official"), OB .. "/catalog.json",
        "assets: official source leaves book URLs alone")
    eq(QAS.resolveUrl(DB .. "/dicts.json", "official"), DB .. "/dicts.json",
        "assets: official source leaves dict-bucket URLs alone")
    eq(QAS.resolveUrl(OB .. "/catalog.json\n", "official"), OB .. "/catalog.json",
        "assets: trailing newline trimmed (GitHub answers 400 to it)")
    eq(QAS.resolveUrl("  " .. OB .. "/x.zip \n", "test"), TB .. "/x.zip",
        "assets: test source re-bases book URLs onto test-build")
    eq(QAS.resolveUrl(DB .. "/quran_irab_v1.4.zip", "test"),
        TB .. "/quran_irab_v1.4.zip",
        "assets: test source re-bases dict-bucket URLs onto test-build")
    eq(QAS.resolveUrl("https://example.org/a.epub", "test"), "https://example.org/a.epub",
        "assets: test source leaves foreign URLs alone")
    eq(QAS.resolveUrl(nil, "official"), "", "assets: nil url -> empty string")
end

-- source pins: each manifest fetches from its own official home
do
    local asrc = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    eq(asrc:find('"_manifest", dictsBase() .. "/dicts.json"', 1, true) ~= nil,
        true, "assets: dicts.json fetches from the dict bucket")
    eq(asrc:find('"_catalog", booksBase() .. "/catalog.json"', 1, true) ~= nil,
        true, "assets: catalog.json fetches from the books home")
    -- Scan scope (owner 2026-07-26, settling the ND-12 question):
    -- installed-book detection lists the CONFIGURED books folder only;
    -- no home-root scan, no open-book-dir fold, no reading history
    local fib = asrc:match("local function findInstalledBooks.-\nend")
    eq(fib ~= nil, true, "scan-scope: scan function sliced")
    eq(fib:find("booksDir", 1, true) ~= nil, true,
        "scan-scope: the configured books folder is scanned")
    eq(fib:find("home_dir", 1, true), nil,
        "scan-scope: no home-root scan")
    eq(fib:find("ui.document", 1, true), nil,
        "scan-scope: no open-book-dir fold")
    eq(fib:find("readhistory"), nil,
        "scan-scope: history stays out of install detection")
end

-- source pins: round-6 owner defects (2026-07-26)
do
    -- (a) in-place viewer updates MUST request their own repaint,
    -- unguarded: a rebuilt frame has no dimen until its first paint,
    -- so any `if frame.dimen` guard skips the refresh and e-ink keeps
    -- the old titlebar/buttons on screen (the stale-title device bug)
    local rsrc = io.open(PLUGIN_DIR .. "/quran_reader.lua"):read("*a")
    local rlive = rsrc:match("live:init%(true%).-return live")
    eq(rlive ~= nil, true, "repaint: reader live-update sliced")
    eq(rlive:find('UIManager:setDirty("all", "ui")', 1, true) ~= nil, true,
        "repaint: reader step always sets dirty, full-screen ui")
    eq(rlive:find("frame.dimen", 1, true), nil,
        "repaint: reader step has no dimen guard")
    local xsrc = io.open(PLUGIN_DIR .. "/quran_roots.lua"):read("*a")
    local xlive = xsrc:match("viewer:init%(true%).-return")
    eq(xlive ~= nil, true, "repaint: roots live-update sliced")
    eq(xlive:find('UIManager:setDirty("all", "ui")', 1, true) ~= nil, true,
        "repaint: roots step always sets dirty, full-screen ui")
    eq(xlive:find("frame.dimen", 1, true), nil,
        "repaint: roots step has no dimen guard")
    -- (b) the meaning-pair evidence call site and its export must
    -- agree (the evidence silently skipped while morphConn was local)
    local msrc = io.open(PLUGIN_DIR .. "/quran_masaq.lua"):read("*a")
    eq(msrc:find("M.morphConn = morphConn", 1, true) ~= nil, true,
        "morph-export: morphConn exported from quran_masaq")
    local qsrc = io.open(PLUGIN_DIR .. "/quran_qul.lua"):read("*a")
    eq(qsrc:find("masaq.morphConn", 1, true) ~= nil, true,
        "morph-export: pair view rides the exported connection")
    -- (c) Current position lands on the SURAH page with the visible
    -- range promoted as the first row (owner round 6)
    local bsrc = io.open(PLUGIN_DIR .. "/quran_browser.lua"):read("*a")
    local spos = bsrc:match("function Browser:showPosition%(%).-\nend")
    eq(spos ~= nil, true, "position: showPosition sliced")
    eq(spos:find("buildSurahItems", 1, true) ~= nil, true,
        "position: lands on the surah page")
    eq(spos:find('_("On this page:")', 1, true) ~= nil, true,
        "position: visible range promoted as a row")
    eq(spos:find("table.insert(sub_items, 1", 1, true) ~= nil, true,
        "position: the range row is FIRST")
    -- round 7: the ayah page is titled with the SINGLE ayah it scopes
    -- (the range lives on the rows that open it, never on the page)
    eq(bsrc:find("opts.range", 1, true), nil,
        "position: no range-titled ayah page")
    -- round 7: the quick panel title carries the visible range
    local csrc = io.open(PLUGIN_DIR .. "/quran_actions.lua"):read("*a")
    local qp = csrc:match("function M.showQuickPanel.-\nend")
    eq(qp ~= nil, true, "round7: quick panel sliced")
    eq(qp:find("visibleAyahRange", 1, true) ~= nil, true,
        "round7: panel title carries the visible range")
    -- round 8: restart notices are capability-aware (Android and the
    -- macOS .app cannot restart; the "now?" question only shows where
    -- a Restart button can exist) and every entry point rides the ONE
    -- askRestart helper (dict install, dict remove, plugin update)
    local asrc8 = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    local ar = asrc8:match("local function askRestart.-\nend")
    eq(ar ~= nil, true, "restart: askRestart sliced")
    eq(ar:find("canRestart", 1, true) ~= nil, true,
        "restart: branches on Device:canRestart")
    eq(ar:find('_("Restart KOReader now?")', 1, true) ~= nil, true,
        "restart: the question only on the button-capable branch")
    -- 2026-12-01: where KOReader cannot restart itself, the question offers
    -- KOReader's own Exit (what its menu has on such a device) in place of
    -- a statement without a button
    eq(ar:find('_("Restart KOReader to activate it.")', 1, true), nil,
        "restart: the statement without a button is gone")
    eq(ar:find('Event:new("Exit")', 1, true) ~= nil, true,
        "restart: where KOReader cannot restart, the question offers its Exit")
    eq(ar:find('_("Close KOReader")', 1, true) ~= nil, true,
        "restart: that button says what it does")
    eq(ar:find('_("Later")', 1, true) ~= nil, true,
        "restart: and the other button puts it off")
    -- KOReader ends when its windows are closed, and its own exit closes
    -- only the reader or the file browser: the plugin's window goes first
    -- (seen in the real app: without it KOReader stayed up with the
    -- plugin's list standing alone)
    local close_at, exit_at = ar:find("browser.close", 1, true), ar:find('Event:new("Exit")', 1, true)
    eq(close_at ~= nil and exit_at ~= nil and close_at < exit_at, true,
        "restart: the plugin's own window is closed before KOReader's exit is asked for")
    eq(asrc8:find("M._browser = browser", 1, true) ~= nil, true,
        "restart: the Library remembers the window it lives in")
    eq(QAS.restartOffer(true, true), "restart", "restart: a device that can restart gets KOReader's own question")
    eq(QAS.restartOffer(false, true), "exit", "restart: a device that cannot gets the exit question")
    eq(QAS.restartOffer(true, false), "exit", "restart: so does a KOReader without the question function")
    local n_ar = 0
    for _ in asrc8:gmatch("askRestart%(") do n_ar = n_ar + 1 end
    eq(n_ar, 6, "restart: one helper + exactly 5 entry points ride it")
    -- round 10 (owner 2026-07-27): the word-study ref pick is
    -- locus-true. The position filter stashes the detected tap ayah
    -- (reset every lookup, cleared on book close), and _popupWordInfo
    -- rides wordIdNear (quran_dict.lua, where the readers of an entry
    -- are since 2026-12-18) with it — a multi-instance entry's
    -- first ref is only the fallback, never the silent identity.
    local main10 = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local fw = main10:match(
        "function Quran:_filterWordResultsByPosition.-\nend")
    eq(fw ~= nil, true, "locus: position filter sliced")
    eq(fw:find("self._last_word_ayah = nil", 1, true) ~= nil, true,
        "locus: stash reset on every lookup")
    eq(fw:find("self._last_word_ayah = { surah = det_surah", 1, true)
        ~= nil, true, "locus: detection success stashes the tap ayah")
    local pwi = main10:match("function Quran:_popupWordInfo.-\nend")
    eq(pwi ~= nil, true, "locus: _popupWordInfo sliced")
    eq(pwi:find("QDict.wordIdNear(def,", 1, true) ~= nil, true,
        "locus: ref pick rides the locus-aware parser")
    local ocd = main10:match("function Quran:onCloseDocument.-\nend")
    eq(ocd and ocd:find("_last_word_ayah", 1, true) ~= nil, true,
        "locus: stash cleared on book close (bookless lookups)")
end

local merged = QAS.mergeDictState(
    {
        { name = "quran_b", version = "1.1" },
        { name = "quran_a", version = "1.1" },
        { name = "quran_c", version = "1.0" },
        { name = "quran_d", version = "1.2" },
    },
    { quran_a = "/dict/a", quran_b = "/dict/b", quran_d = "/dict/d" },
    { quran_a = { version = "1.0" }, quran_d = { version = "1.2" } })
eq(#merged, 4, "assets: merge covers all manifest dicts")
eq(merged[1].entry.name, "quran_a", "assets: merge sorted by name")
eq(merged[1].state, "update", "assets: recorded older version -> update")
eq(merged[2].state, "unknown", "assets: manual install (no record) -> unknown")
eq(merged[3].state, "absent", "assets: not installed -> absent")
eq(merged[4].state, "current", "assets: recorded same version -> current")

-- ND-28 (2026-07-27): per-translation packages — language grouping,
-- install discovery, multi-db roster plumbing (pure + fake-fs; the
-- sqlite-backed merge itself runs in the text-db section)
do
    local groups = QAS.groupTranslationsByLang({
        { name = "text_ur_a", bookname = "B Urdu", lang_name = "Urdu" },
        { name = "text_en_b", bookname = "B En", lang_name = "English" },
        { name = "text_en_a", bookname = "A En", lang_name = "English" },
    })
    eq(#groups, 2, "nd28: grouped by language")
    eq(groups[1].lang_name, "English", "nd28: languages alphabetical")
    eq(#groups[1].entries, 2, "nd28: language group holds its editions")
    eq(groups[1].entries[1].bookname, "A En",
        "nd28: editions sorted by display name")
    eq(groups[2].lang_name, "Urdu", "nd28: second language follows")
    eq(#QAS.groupTranslationsByLang(nil), 0, "nd28: nil entries safe")

    local saved_fs = fake_fs
    fake_fs = {
        ["/qdata"] = "directory",
        ["/qdata/text-v1.sqlite"] = "file",
        ["/qdata/text_en_sahih-v1.sqlite"] = "file",
        ["/qdata/text_en_sahih-v2.sqlite"] = "file",
        ["/qdata/text_ur_qul54-v1.sqlite"] = "file",
        ["/qdata/lane-v1.sqlite"] = "file",
    }
    local inst = QAS.findInstalledTranslations("/qdata")
    eq(inst.text_en_sahih, "/qdata", "nd28: installed package probed")
    eq(inst.text_ur_qul54, "/qdata", "nd28: second package probed")
    local n_inst = 0
    for _ in pairs(inst) do n_inst = n_inst + 1 end
    eq(n_inst, 2, "nd28: probe matches exactly the text_ underscore family")

    local QT28 = dofile(PLUGIN_DIR .. "/quran_text.lua")
    local paths = QT28.findTranslationDbs({ path = "/qdata" })
    eq(#paths, 2, "nd28: discovery finds one path per package")
    eq(paths[1], "/qdata/text_en_sahih-v2.sqlite",
        "nd28: highest version wins per package")
    eq(paths[2], "/qdata/text_ur_qul54-v1.sqlite", "nd28: stable path order")
    eq(QT28.findDb({ path = "/qdata" }), "/qdata/text-v1.sqlite",
        "nd28: base package discovery unaffected (dash vs underscore)")
    fake_fs = saved_fs

    local mg = QT28.mergeTransLists({
        { { trans_id = "a", text = "base" }, { trans_id = "b" } },
        { { trans_id = "a", text = "aux" }, { trans_id = "c" } },
    })
    eq(#mg, 3, "nd28: merge dedups by trans_id")
    eq(mg[1].text, "base", "nd28: first list wins the collision")
    eq(mg[3].trans_id, "c", "nd28: package-only ids append in order")
    eq(#QT28.mergeTransLists({}), 0, "nd28: empty merge safe")

    -- source pins: the merge is actually WIRED end to end
    local tsrc28 = io.open(PLUGIN_DIR .. "/quran_text.lua"):read("*a")
    eq(tsrc28:find("function M.invalidate", 1, true) ~= nil, true,
        "nd28: connection-cache invalidation exists")
    local msrc28 = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    eq(msrc28:find("allTranslationsMerged(self, conn)", 1, true) ~= nil,
        true, "nd28: Settings roster reads the merged list")
    local bsrc28 = io.open(PLUGIN_DIR .. "/quran_browser.lua"):read("*a")
    eq(bsrc28:find("searchTranslationAll(quran, tconn", 1, true) ~= nil,
        true, "nd28: global search spans installed packages")
    local asrc28 = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    -- since 2026-12-01 a data package and a translation package install
    -- through one routine, which records under the kind it is given
    eq(asrc28:find('installFlatCore("translations", entry)', 1, true) ~= nil, true,
        "nd28: a translation installs through the shared routine, under its own kind")
    local flat = asrc28:match("local function installFlatCore.-\nend")
    local place = asrc28:match("\nfunction M%.placePackage%(kind, entry, from, target%).-\nend\n") or ""
    eq(flat ~= nil and flat:find("M.installPackage(kind, entry, dataInstallDir())", 1, true) ~= nil
        and place:find("recordInstall(kind, entry.name, entry.version, target, files)", 1, true) ~= nil, true,
        "nd28: installs recorded under their own kind")
    -- since 2026-12-11 an install tells the data layer (quran_data.lua),
    -- which makes every module drop its connections: the routine that puts
    -- a package in place (each install and both "update all" runs go
    -- through it) and the two uninstalls of a data or translation package
    local n_changed = 0
    for _ in asrc28:gmatch("Data%.changed%(%)") do n_changed = n_changed + 1 end
    eq(n_changed == 3 and asrc28:find("textInvalidate", 1, true) == nil
        and place:find("if kind ~= \"dicts\" then Data.changed() end", 1, true) ~= nil, true,
        "nd28: install, uninstall and both update-all runs drop the text conn cache")
    eq(asrc28:find('_("Ready to use. No restart needed.")', 1, true) ~= nil,
        true, "nd28: no-restart contract on install")
    eq(asrc28:find('text = _("Translations"),\n            mandatory = M.doorLabel(ct),', 1, true) ~= nil, true,
        "nd28: Content & features carries the Translations door, with its count of installed ones")
end

-- Shared facet taxonomy (owner 2026-07-20): entry titles, language shelf
-- titles, and shelf grouping mirror scripts/gen_opds.py exactly.
do
local LANGS = {
    en = { en = "English", native = "English" },
    ur = { en = "Urdu", native = "اردو" },
    am = { en = "Amharic", native = "አማርኛ" },
}
eq(QAS.langShelfTitle("am", LANGS), "Amharic · አማርኛ",
    "assets: language shelf title = English · native")
eq(QAS.langShelfTitle("en", LANGS), "English",
    "assets: identical en/native collapses")
eq(QAS.langShelfTitle("xx", LANGS), "xx",
    "assets: unknown code degrades to the code")

local v_sahih = { id = "v1", status = "stable", axes = {
    riwayah = "hafs", orthography = "uthmani",
    layout_label = "ayah-by-ayah", layout_shelf = "Ayah-by-ayah with translation",
    script_shelf = "Hafs · Uthmani (KFGQPC)",
    translation = { language = "en", name = "Sahih International" } } }
local v_indopak = { id = "v2", status = "beta", axes = {
    riwayah = "hafs", orthography = "indopak",
    layout_label = "ayah-by-ayah", layout_shelf = "Ayah-by-ayah with translation",
    script_shelf = "Hafs · IndoPak (Nastaleeq)",
    translation = { language = "en", name = "Sahih International" } } }
local v_gloss = { id = "v3", status = "beta", axes = {
    riwayah = "hafs", orthography = "uthmani",
    layout_label = "word-by-word", layout_shelf = "Word-by-word",
    script_shelf = "Hafs · Uthmani (KFGQPC)", gloss_language = "en" } }
local v_urgloss = { id = "v4", status = "stable", axes = {
    riwayah = "hafs", orthography = "uthmani",
    layout_label = "word-by-word", layout_shelf = "Word-by-word",
    script_shelf = "Hafs · Uthmani (KFGQPC)", gloss_language = "en",
    translation = { language = "ur", name = "Maududi" } } }
local v_tafsir = { id = "v5", status = "stable", axes = {
    riwayah = "hafs", orthography = "uthmani",
    layout_label = "ayah-by-ayah + tafsir popup",
    layout_shelf = "Ayah-by-ayah with translation",
    script_shelf = "Hafs · Uthmani (KFGQPC)",
    tafsir = "mukhtasar", tafsir_name = "Al-Mukhtasar",
    translation = { language = "en", name = "Sahih International" } } }

-- language-first, always-complete (owner 2026-07-22): riwayah + script show
-- even for the Hafs · Uthmani default; omit still drops the shelf's fixed axis
eq(QAS.entryTitle(v_sahih, LANGS, "lang"),
    "Sahih International · Hafs · Uthmani · ayah-by-ayah",
    "assets: language shelf omits language; riwayah + script always show")
eq(QAS.entryTitle(v_sahih, LANGS, nil),
    "English · Sahih International · Hafs · Uthmani · ayah-by-ayah",
    "assets: neutral title is language-first + always complete")
eq(QAS.entryTitle(v_indopak, LANGS, "lang"),
    "Sahih International · Hafs · IndoPak · ayah-by-ayah",
    "assets: IndoPak script shown; beta stays OUT of titles")
eq(QAS.entryTitle(v_sahih, LANGS, "layout"),
    "English · Sahih International · Hafs · Uthmani",
    "assets: layout shelf omits the layout")
eq(QAS.entryTitle(v_gloss, LANGS, "lang"),
    "Hafs · Uthmani · word-by-word · glosses only",
    "assets: glosses-only wbw says so in the layout slot")
eq(QAS.entryTitle(v_gloss, LANGS, "layout"),
    "English · Hafs · Uthmani · glosses only",
    "assets: glosses-only marker survives layout omission")
eq(QAS.entryTitle(v_urgloss, LANGS, nil),
    "Urdu · Maududi · Hafs · Uthmani · word-by-word · English glosses",
    "assets: gloss language shown only when it differs from the translation")
eq(QAS.entryTitle(v_tafsir, LANGS, "lang"),
    "Sahih International · Hafs · Uthmani · ayah-by-ayah · Al-Mukhtasar popup",
    "assets: named tafsir replaces the generic popup mention")
-- DA-6(b) recursive facets: omit accepts a SET (every consumed axis
-- drops from the titles as the tree narrows)
eq(QAS.entryTitle(v_sahih, LANGS, { lang = true, layout = true }),
    "Sahih International · Hafs · Uthmani",
    "facets: omit-set drops every consumed axis")
eq(QAS.entryTitle(v_sahih, LANGS, { lang = true, layout = true, script = true }),
    "Sahih International",
    "facets: fully narrowed title keeps the edition name")

eq(QAS.variantLang(v_gloss), "en", "assets: glosses-only surfaces under its gloss language")
local v_arabic = { id = "v6", axes = { riwayah = "warsh", orthography = "uthmani",
    layout_label = "continuous text" } }
eq(QAS.variantLang(v_arabic), nil, "assets: bare Arabic has no language entry way")
eq(QAS.entryTitle(v_arabic, LANGS, nil), "Arabic · Warsh · Uthmani · continuous text",
    "assets: arabic-only title leads with Arabic, then riwayah · script · layout")

local lgroups = QAS.groupByLanguage({ v_sahih, v_urgloss, v_arabic, v_gloss }, LANGS)
eq(#lgroups, 2, "assets: language groups skip bare Arabic")
eq(lgroups[1].label, "English", "assets: language groups sorted by English name")
eq(#lgroups[1].variants, 2, "assets: translation + gloss-only both under English")
eq(lgroups[2].label, "Urdu · اردو", "assets: urdu group titled en · native")

local sgroups = QAS.groupByShelf({ v_sahih, v_indopak, v_gloss }, "script_shelf")
eq(#sgroups, 2, "assets: script shelves grouped by stamped label")
eq(sgroups[1].label, "Hafs · IndoPak (Nastaleeq)",
    "assets: shelf labels sorted alphabetically")
local fallback = QAS.groupByShelf({ { id = "old", axes = {
    riwayah = "hafs", orthography = "uthmani", layout_label = "ayah-by-ayah" } } },
    "layout_shelf")
eq(fallback[1].label, "ayah-by-ayah",
    "assets: old catalog without stamps degrades to layout_label")

-- KOReader json decodes null to a function sentinel — scrub must drop it
local scrubbed = QAS.scrubNulls({ a = function() end,
    axes = { translation = function() end, layout_label = "x" } })
eq(scrubbed.a, nil, "assets: top-level json null scrubbed to nil")
eq(scrubbed.axes.translation, nil, "assets: nested json null scrubbed to nil")
eq(scrubbed.axes.layout_label, "x", "assets: real values survive the scrub")
end

local cat_variants = {
    { id = "x", filename = "new_name.epub", old_filename = "old_name.epub" },
    { id = "y", filename = "other.epub", old_filename = nil },
}
eq(QAS.matchVariantForFile(cat_variants, "new_name.epub").id, "x",
    "assets: match by current filename")
eq(QAS.matchVariantForFile(cat_variants, "old_name.epub").id, "x",
    "assets: match by pre-sweep filename")
eq(QAS.matchVariantForFile(cat_variants, "unknown.epub"), nil,
    "assets: unmatched file -> nil")

eq(QAS.friendlySize(5124365), "5 MB", "assets: MB formatting")
eq(QAS.friendlySize(2048), "2 KB", "assets: KB formatting")
eq(QAS.friendlySize(nil), "", "assets: nil size -> empty")

-- Browser integration: the Library root item opens the assets screen
bq.path = PLUGIN_DIR
do
QB.show(bq, QA)
_shown.item_table[#_shown.item_table].callback()  -- Library & assets (last root item)
local libmenu = _shown
eq(libmenu.switch_log[1].title, "Library & assets", "assets: library screen opens")
-- Q4 reframe dropped the standalone dicts row (7→6); Phase-1 My books adds
-- the inventory row at the top of the library root (6→7); ND-25 P3 adds
-- the reading-side Browse-dictionaries index door (7→8); 2026-12-01 adds
-- "Check for updates", the one tap for everything (8→9).
eq(libmenu.switch_log[1].n, 9, "assets: library screen has 9 items (My books + dict index + check for updates + asset-source switch)")
eq(libmenu.item_table[6].text, "Check for updates",
    "updates: the one-tap check stands before the plugin's own check")
eq(libmenu.item_table[7].text, "Check for plugin update",
    "updates: the plugin's own check stays")
eq(libmenu.item_table[1].text, "My books",
    "mybooks: the inventory row leads the library root")
eq(libmenu.item_table[2].text, "Content & features",
    "reframe: Content & features is the second library row")
eq(libmenu.item_table[3].text, "Browse dictionaries",
    "p3: the dict index door follows Content & features")

-- Asset-source switch: row -> dialog -> pick test -> in-place refresh.
-- The screen is driven by the BROWSER's lazy-loaded module instance
-- (bq._assets_mod), not the dofile copy above — assert against that one.
package.preload["ui/widget/buttondialog"] =
    package.preload["ui/widget/buttondialog"] or function()
        return { new = function(_, o) return o end }
    end
local QAS_b = bq._assets_mod
local srcrow = libmenu.item_table[#libmenu.item_table]
eq(srcrow.text, "Asset source", "assets: source row is the last library row")
-- No official release holds a book catalog or a package yet, so a new
-- install downloads from the test build until DEFAULT_SOURCE changes.
eq(QAS_b.DEFAULT_SOURCE, "test",
    "assets: the default source is the test build until the first official release")
eq(srcrow.mandatory, "test build", "assets: a new install shows the test build as its source")
QAS_b._catalog = { stale = true }
srcrow.callback()
local srcdlg = _shown  -- ButtonDialog stub returns its spec
eq(srcdlg.title:find("There is no official release yet", 1, true) ~= nil, true,
    "assets: the dialog says why the test build is used")
eq(srcdlg.buttons[1][1].text, "Official releases", "assets: dialog offers the official releases")
eq(srcdlg.buttons[2][1].text, "✓ Test build", "assets: the dialog ticks the source in use")
srcdlg.buttons[1][1].callback()
eq(QAS_b.assetSource(), "official", "assets: picking official persists the source")
eq(QAS_b._catalog, nil, "assets: switching sources drops the session catalogs")
eq(libmenu.item_table[#libmenu.item_table].mandatory, "official",
    "assets: source row refreshes in place after the switch")
libmenu.item_table[#libmenu.item_table].callback()
srcdlg = _shown
eq(srcdlg.buttons[1][1].text, "✓ Official releases", "assets: a picked source is kept and ticked")
srcdlg.buttons[2][1].callback()
eq(QAS_b.assetSource(), "test", "assets: picking the test build persists the source")
eq(libmenu.item_table[#libmenu.item_table].mandatory, "test build",
    "assets: source row refreshes in place after the switch back")
QAS_b.setAssetSource("official")  -- the sections below were written with the official source

-- Q4 reframe: the Content & features screen appends a "Dictionaries (N)"
-- drill-in after the feature-named data-package rows; the drill-in opens
-- the dictionary list.
QAS_b._manifest = {
    data = {
        { name = "quran_roots", version = "1.0", size = 1000 },
        { name = "quran_asbab", version = "1.0", size = 2000 },
    },
    dicts = {
        { name = "d1", version = "1.0", size = 1 },
        { name = "d2", version = "1.0", size = 1 },
        { name = "d3", version = "1.0", size = 1 },
    },
}
libmenu.item_table[2].callback()   -- open Content & features (My books leads now)
eq(libmenu.switch_log[#libmenu.switch_log].title, "Content & features",
    "reframe: content screen titled Content & features")
local content = libmenu.item_table
eq(#content, 3, "reframe: 2 data features + 1 dictionaries drill-in")
eq(content[2].separator, true, "reframe: drill-in separated from the feature rows")
-- 2026-12-01: the door says how many of the list are on the device (the
-- owner: "doesnt reflect if anything is installed or not, should probably
-- do that like N/X")
eq(content[3].text, "Dictionaries", "reframe: the dictionaries drill-in")
eq(content[3].mandatory, "0/3 installed",
    "doors: the drill-in says how many are installed, of how many")
content[3].callback()   -- drill into the dictionary list
eq(libmenu.switch_log[#libmenu.switch_log].title, "Dictionaries",
    "reframe: drill-in opens the dictionary list")
end

-- 2026-12-01: the states of a package, their row texts, and the lists that
-- redraw themselves (the owner's remarks after a first set-up through the
-- plugin: a list went back to page 1 after an install; a list above did
-- not show what was installed below it; files copied by hand showed as
-- "installed" for ever and were never offered an update).
do
    -- a package on the device without a record was put there by hand
    local m = QAS.mergeDictState(
        { { name = "a", version = "2.0", size = 10 }, { name = "b", version = "2.0", size = 2 * 1024 * 1024 },
          { name = "c", version = "2.0", size = 10 }, { name = "d", version = "2.0", size = 10 },
          { name = "e", version = "2.0", size = 10 } },
        { a = "/x", b = "/x", c = "/x", d = "/x" },
        { a = { version = "2.0" }, b = { version = "1.0" },
          d = { differs = true, against = "2.0" } })
    local by = {}
    for _i, it in ipairs(m) do by[it.entry.name] = it end
    eq(by.a.state, "current", "states: a recorded version that is the manifest's")
    eq(by.b.state, "update", "states: a recorded version older than the manifest's")
    eq(by.c.state, "unknown", "states: on the device without a record (put there by hand)")
    eq(by.d.state, "differs", "states: compared and found another build")
    eq(by.e.state, "absent", "states: not on the device")
    local stale = QAS.mergeDictState({ { name = "d", version = "3.0" } }, { d = "/x" },
        { d = { differs = true, against = "2.0" } })
    eq(stale[1].state, "unknown", "states: a verdict against an older manifest version does not stand for the new one")
    eq(QAS.mergeDictState({ { name = "g", version = "1.0" } }, {}, { g = { version = "1.0" } })[1].state, "absent",
        "states: a record without files is not installed")
    -- the row's right-hand text
    eq(QAS.stateLabel(by.a, "x"), "v2.0", "label: current shows its version")
    eq(QAS.stateLabel(by.b, "x"), "v1.0 → v2.0", "label: an update shows both versions")
    eq(QAS.stateLabel(by.c, "x"), "installed", "label: by hand, not compared")
    eq(QAS.stateLabel(by.d, "x"), "\226\137\160 v2.0", "label: another build than the manifest's")
    eq(QAS.stateLabel(by.e, "v2.0 · 10 KB"), "v2.0 · 10 KB", "label: absent shows what it is given")
    -- the first button and the line that says what is on the device
    local act, line = QAS.packageAction(by.e)
    eq(act, "Install v2.0 (0 KB)", "action: absent installs")
    eq(line, nil, "action: nothing on the device, no line")
    act, line = QAS.packageAction(by.b)
    eq(act, "Update to v2.0 (2 MB)", "action: an update")
    eq(line, "On this device: v1.0", "action: the line names the installed version")
    act, line = QAS.packageAction(by.c)
    eq(act, "Reinstall v2.0 (0 KB)", "action: by hand, a reinstall is offered")
    eq(line, "Put here by hand.\nIts version is not known.", "action: and two lines say why no version shows")
    act, line = QAS.packageAction(by.d)
    eq(act, "Replace with v2.0 (0 KB)", "action: another build can be replaced")
    eq(line, "Put here by hand.\nIt is another build.", "action: and two lines say so")
    -- counts and the door's text
    local c = QAS.countStates(m)
    eq(c.total, 5, "counts: all of the list")
    eq(c.installed, 4, "counts: on the device")
    eq(c.update, 1, "counts: with an update")
    eq(c.bytes, 2 * 1024 * 1024, "counts: the bytes its updates would download")
    eq(c.unknown, 1, "counts: by hand")
    eq(c.differs, 1, "counts: another build")
    eq(QAS.doorLabel(c), "4/5 installed · 1 to update", "doors: installed of total, and updates when there are any")
    eq(QAS.doorLabel(QAS.countStates({})), "0/0 installed", "doors: an empty list")

    -- comparing files that lie on the device with the manifest's list
    local sizes = { ["/d/a.ifo"] = 10, ["/d/a.idx"] = 20, ["/d/b.sqlite"] = 5 }
    local sums = { ["/d/a.ifo"] = "s1", ["/d/a.idx"] = "s2", ["/d/b.sqlite"] = "s3" }
    local hashed = 0
    local function size_of(p) return sizes[p] end
    local function sha_of(p) hashed = hashed + 1 return sums[p] end
    local entry = { files = { { name = "a.ifo", size = 10, sha256 = "s1" }, { name = "a.idx", size = 20, sha256 = "s2" } } }
    eq(QAS.compareWithList(entry, "/d", size_of, sha_of), "same", "by hand: the same sizes and checksums are the same build")
    hashed = 0
    eq(QAS.compareWithList({ files = { { name = "a.ifo", size = 11, sha256 = "s1" }, { name = "a.idx", size = 20, sha256 = "s2" } } },
        "/d", size_of, sha_of), "differs", "by hand: another size is another build")
    eq(hashed, 0, "by hand: and no file is read for it (sizes are compared first)")
    eq(QAS.compareWithList({ files = { { name = "a.ifo", size = 10, sha256 = "other" } } }, "/d", size_of, sha_of),
        "differs", "by hand: the same size with another checksum is another build")
    eq(QAS.compareWithList({ files = { { name = "missing.idx", size = 1, sha256 = "x" } } }, "/d", size_of, sha_of),
        "differs", "by hand: a file of the list that is not there")
    eq(QAS.compareWithList({ name = "old" }, "/d", size_of, sha_of), nil,
        "by hand: a manifest without a file list says nothing")
    eq(QAS.compareWithList(entry, nil, size_of, sha_of), nil, "by hand: nothing to compare without a folder")
    -- the report says how many of each kind (a reader, 2026-12-01, after
    -- "The current build: 35.": "dont know which files?")
    eq(QAS.byHandReport({ same = { dicts = 2 } }),
        "The current build: 2.\n\194\183 Dictionaries: 2.\nThey are tracked from now on.",
        "by hand: the report when all are the manifest's build")
    eq(QAS.byHandReport({ same = { dicts = 31, data = 4 } }),
        "The current build: 35.\n\194\183 Dictionaries: 31.\n\194\183 Data packages: 4.\nThey are tracked from now on.",
        "by hand: the report says how many of each kind")
    local differs_report = QAS.byHandReport({ differs = { data = 1 } })
    eq(differs_report:find("Another build: 1.\n\194\183 Data packages: 1.", 1, true) ~= nil, true,
        "by hand: the report names another build, with its kind")
    eq(differs_report:find("Each is marked \226\137\160 in its list.", 1, true) ~= nil, true,
        "by hand: and says how to find it in the lists")
    eq(QAS.stateLabel({ state = "differs", entry = { version = "9.1" } }):find("\226\137\160", 1, true) ~= nil, true,
        "by hand: the sign the report names is the sign a row shows")
    eq(QAS.byHandReport({}), "Nothing was put here by hand.", "by hand: the report when there was nothing")
    eq(QAS.byHandReport(nil), "Nothing was put here by hand.", "by hand: the report is nil safe")
    eq(QAS.byHandReport({ untold = { translations = 2 } }),
        "Could not be compared: 2.\n\194\183 Translations: 2.", "by hand: what could not be compared, with its kind")
    for line in (QAS.byHandReport({ same = { dicts = 31, data = 4, translations = 12 }, differs = { dicts = 2 },
            untold = { data = 1 } }) .. "\n"):gmatch("(.-)\n") do
        eq(#line <= 31, true, "by hand: a line of the report keeps its line in a notice (" .. #line .. ": " .. line .. ")")
    end

    -- a path for a one-line row
    eq(QAS.shortPath("/home/me/books/Quran", 32), "/home/me/books/Quran", "path: one that fits is shown whole")
    eq(QAS.shortPath("/storage/emulated/0/Documents/qurantest", 32), "\226\128\166/0/Documents/qurantest",
        "path: a longer one keeps its last folders behind an ellipsis")
    eq(QAS.shortPath("/a/b/c/averyveryveryverylongfoldername_that_is_too_long", 20),
        "\226\128\166/averyveryveryverylongfoldername_that_is_too_long", "path: the last folder is never cut")
    eq(QAS.shortPath(nil, 10), "", "path: nil safe")

    -- the closing words of a batch, and of the one-tap check
    eq(QAS.batchReport(3, {}), "Updated: 3.", "batch: all done")
    eq(QAS.batchReport(3, {}, 0), "Updated: 3.", "batch: nothing left undone, nothing said about a stop")
    eq(QAS.batchReport(2, {}, 3), "Updated: 2.\nStopped.\nNot done: 3.",
        "batch: ended by the reader: what was done and what was left, a thought a line")
    eq(QAS.batchReport(1, { { label = "A book", err = "timeout" } }), "Updated: 1.\nFailed: 1.\n\194\183 A book: timeout",
        "batch: a failure is named with its reason")
    local lines, n = QAS.updateReport(
        { cur = "0.1.0", new = "9.12011", newer = true, dev = false },
        { installed = 14, update = 2, bytes = 3 * 1024 * 1024, unknown = 4, differs = 1 },
        { total = 5, update = 3 }, 7 * 1024 * 1024)
    eq(n, 6, "check: the button counts the plugin, the packages and the books")
    eq(lines[1], "Plugin v0.1.0: v9.12011 is available.", "check: the plugin's line")
    eq(lines[2], "Dictionaries and data to update: 2.", "check: the packages' line")
    eq(lines[3], "Put here by hand, not compared: 4.", "check: files put there by hand are named")
    eq(lines[4], "Another build, left alone: 1.", "check: so is another build")
    eq(lines[5], "Books to update: 3.", "check: the books' line")
    eq(lines[6], "To download: 7 MB.", "check: one size for all of it")
    for _i, l in ipairs(lines) do
        eq(#l <= 41, true, "check: a line keeps its line in the window (" .. #l .. ": " .. l .. ")")
    end
    lines, n = QAS.updateReport({ cur = "9.12011", new = "9.12011", newer = false },
        { installed = 3, update = 0, bytes = 0, unknown = 0, differs = 0 }, { total = 2, update = 0 })
    eq(n, 0, "check: nothing to do")
    eq(table.concat(lines, "|"), "Plugin v9.12011: up to date.|Dictionaries and data: up to date.|Books: up to date.",
        "check: three lines when all is current, and no size")
    lines, n = QAS.updateReport({ cur = "0.1.0", new = "9.1", newer = true, dev = true },
        { installed = 0, update = 0, bytes = 0, unknown = 0, differs = 0 }, { total = 0, update = 0 })
    eq(n, 0, "check: a development install is not counted")
    eq(lines[2], "A development install is not updated.", "check: and the window says why")
    eq(lines[3], "Dictionaries and data: none installed.", "check: nothing installed")
    eq(lines[4], "Books: none in your books folder.", "check: no books")
    lines = QAS.updateReport(nil, nil, { total = 2, update = 0, no_catalog = true })
    eq(lines[1], "Books: the book list did not load.", "check: no claim about books without the list")
end

-- 2026-12-01: the network never holds the app. A reader's e-reader stood
-- still on "Fetching dictionary catalog…" until KOReader was killed. A
-- transfer runs in a process of its own that a tap ends, with limits that
-- end it by itself, and a failure is told in a reader's words.
do
    local net_src = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    -- a failed transfer in a reader's words
    eq(QAS.netError(404), "Not on the server (404).", "net: a file that is not there")
    eq(QAS.netError("502"), "The server has a fault (502).\nTry again in a while.", "net: a fault of the server")
    eq(QAS.netError(403), "The server answered 403.", "net: any other status is named")
    eq(QAS.netError("timeout"), "The server did not answer.\nCheck the Wi-Fi and try again.", "net: no answer in time")
    eq(QAS.netError("wantread"), QAS.netError("timeout"), "net: a secure connection that waits is the same to a reader")
    eq(QAS.netError("sink timeout"), QAS.netError("timeout"), "net: so is a transfer that took longer than its allowance")
    eq(QAS.netError("connection refused"),
        "No connection to the server.\nCheck the Wi-Fi and try again.\n(connection refused)",
        "net: no connection, with the library's own word for the record")
    eq(QAS.netError(nil), "No connection to the server.\nCheck the Wi-Fi and try again.", "net: nil safe")
    eq(QAS.netError(QAS.CANCELLED), QAS.CANCELLED, "net: the reader's own stop is passed on as it is")
    for _i, code in ipairs({ 404, 502, 403, "timeout", "host not found" }) do
        for line in (QAS.netError(code) .. "\n"):gmatch("(.-)\n") do
            eq(#line <= 31, true, "net: a line keeps its line in a notice (" .. #line .. ": " .. line .. ")")
        end
    end
    -- how long a transfer may take in all
    eq(QAS.transferAllowance(0), 60, "net: a small file has a minute")
    eq(QAS.transferAllowance(nil), 60, "net: so has one of unknown size")
    eq(QAS.transferAllowance(46 * 1024 * 1024), 60 + 2356, "net: a large one has a minute and its size at 20 KB a second")
    -- the shape of the code that keeps it so
    local _c, gates = net_src:gsub("runWhenConnected%(", "")
    eq(gates, 1, "net: one way to the network, which wraps the flow in a coroutine")
    -- KOReader's "online" looks a name up inside the app, without a limit
    -- of ours, and drops the task where that fails on a connected device
    eq(net_src:find("runWhenOnline(", 1, true), nil, "net: the way in asks for a connection, not for a name lookup inside the app")
    local online_fn = net_src:match("\nlocal function online%(fn%).-\nend\n") or ""
    eq(online_fn:find('require("ui/trapper"):wrap(fn)', 1, true) ~= nil, true, "net: that way is KOReader's own wrapper")
    eq(net_src:find("ltn12.sink", 1, true), nil, "net: no sink without a total limit is left")
    eq(net_src:find("socketutil.table_sink(chunks)", 1, true) ~= nil
        and net_src:find("socketutil.file_sink(f)", 1, true) ~= nil, true, "net: both transfers use KOReader's timed sinks")
    local transfer_fn = net_src:match("\nlocal function transfer%(task, last_word%).-\nend\n") or ""
    eq(transfer_fn:find("dismissableRunInSubprocess(task, info)", 1, true) ~= nil, true,
        "net: a transfer runs in a process of its own, under the note the reader can tap")
    eq(transfer_fn:find("return nil, M.CANCELLED", 1, true) ~= nil, true, "net: a tap ends it as the reader's stop")
    eq(transfer_fn:find("M._no_subprocess = true", 1, true) ~= nil, true,
        "net: where no process can be started, the transfer runs in the app")
    -- a process that ends without an answer (it cannot do a transfer on
    -- this system): the transfer is done in the app, and so are the next
    local no_answer = transfer_fn:match("if completed then(.-)\n    end\n") or ""
    eq(no_answer:find("if ok ~= nil or value ~= nil then return ok, value end", 1, true) ~= nil
        and no_answer:find("M._no_subprocess = true", 1, true) ~= nil
        and no_answer:find("return task()", 1, true) ~= nil, true,
        "net: a process that gives no answer: the transfer is done in the app, from then on")
    -- the app's last word on a transfer that does not come back
    eq(transfer_fn:find("UIManager:scheduleIn(last_word, watchdog)", 1, true) ~= nil
        and transfer_fn:find("UIManager:unschedule(watchdog)", 1, true) ~= nil
        and transfer_fn:find('if info._q_overdue then return nil, "timeout" end', 1, true) ~= nil, true,
        "net: the app ends a transfer that is not back after its limits, and says it as no answer")
    eq(net_src:find("end, LIST_TOTAL + LIST_GRACE)", 1, true) ~= nil
        and net_src:find("end, M.transferAllowance(size) + FILE_GRACE)", 1, true) ~= nil, true,
        "net: both transfers name the app's last word")
    -- outside a coroutine nothing can be cancelled, and nothing says so
    eq(QAS.canCancel("Linux"), false, "net: outside a coroutine a transfer cannot be ended")
    local inside, on_mac
    coroutine.wrap(function() inside, on_mac = QAS.canCancel("Linux"), QAS.canCancel("OSX") end)()
    eq(inside, true, "net: inside one it can")
    -- "am I in a coroutine" in both forms a LuaJIT gives: Lua 5.1 says
    -- nil on the main thread, a build with the habits of Lua 5.2 names
    -- the main thread and adds true (the LuaJIT of a newer Ubuntu does)
    eq(QAS.inCoroutine(function() return nil end), false, "net: the main thread, the way Lua 5.1 says it")
    eq(QAS.inCoroutine(function() return {}, true end), false, "net: the main thread, the way Lua 5.2 says it")
    eq(QAS.inCoroutine(function() return {}, false end), true, "net: a coroutine, the way Lua 5.2 says it")
    eq(QAS.inCoroutine(function() return {} end), true, "net: a coroutine, the way Lua 5.1 says it")
    eq(net_src:find("coroutine.running() ~= nil", 1, true), nil, "net: no test that only one kind of LuaJIT answers rightly")
    -- macOS: a forked process may not look a name up (it dies in the
    -- system's network library; seen in the real app)
    eq(on_mac, false, "net: never in a process of its own on macOS")
    local runner = net_src:match("\nlocal function runJobs%(jobs, verb%).-\nend\n") or ""
    eq(runner:find("elseif err == M.CANCELLED then", 1, true) ~= nil
        and runner:find("return done, failed, #jobs - i + 1", 1, true) ~= nil, true,
        "net: a batch ends at the reader's stop and says how many jobs were left")
    eq(net_src:find("notify(err or", 1, true), nil, "net: every failure note goes through the one routine that knows a stop")
end

-- 2026-12-01: a screen that shows state says how to build its rows afresh;
-- going back to it shows them fresh, and a redraw keeps the page.
do
local QB_pageKeeper
QB.show(bq, QA, function(b)
    QB_pageKeeper = b.pageKeeper
    eq(type(QB_pageKeeper), "function", "nav: the page keeper is reachable")
    local built = 0
    local function build()
        built = built + 1
        local rows = {}
        for i = 1, 40 do rows[i] = { text = "row " .. i .. " #" .. built } end
        return rows
    end
    b:navigateForward("Stateful", build(), nil, { rebuild = build })
    eq(b.current_rebuild, build, "nav: the screen on top keeps its rebuild function")
    b.menu._first_visible = 29          -- the reader is on a later page
    b:refreshScreen()
    local last = b.menu.switch_log[#b.menu.switch_log]
    eq(last.title, "Stateful", "nav: a redraw keeps the title")
    eq(last.focus, 29, "nav: a redraw without a row keeps the page the reader is on")
    eq(b.menu.item_table[1].text, "row 1 #2", "nav: a redraw without rows takes them from the rebuild function")
    b:refreshScreen({ { text = "only" } })
    eq(b.menu.switch_log[#b.menu.switch_log].focus, 1, "nav: a shorter list lands on its last row's page")
    b.menu._first_visible = 1
    b:refreshScreen(build())
    eq(b.menu.switch_log[#b.menu.switch_log].focus, nil, "nav: a list on its first page stays there")
    b:refreshScreen(build(), 7)
    eq(b.menu.switch_log[#b.menu.switch_log].focus, 7, "nav: a named row still wins")
    -- a screen below, then back: the rows are built afresh
    b.menu._first_visible = 15
    local before = built
    b:navigateForward("Below", { { text = "x" } })
    eq(b.current_rebuild, nil, "nav: a screen without a rebuild function has none")
    b:refreshScreen()
    eq(b.menu.item_table[1].text, "x", "nav: a redraw without rows and without a rebuild function changes nothing")
    b:navigateBack()
    eq(built, before + 1, "nav: going back builds the screen afresh")
    eq(b.menu.switch_log[#b.menu.switch_log].focus, 15, "nav: and lands on the page the reader left")
    eq(b.current_rebuild, build, "nav: the screen is redrawable again")
    b:navigateBack()
    eq(b.current_rebuild, nil, "nav: the root has no rebuild function")
end)
eq(QB_pageKeeper(1, 10), nil, "page: the first page needs no row")
eq(QB_pageKeeper(15, 40), 15, "page: a later page is kept by its first row")
eq(QB_pageKeeper(15, 9), 9, "page: a shorter list lands on its last row")
eq(QB_pageKeeper(15, 0), nil, "page: an empty list")
eq(QB_pageKeeper(nil, 10), nil, "page: nil safe")
end

-- 2026-12-01: the books folder's row shows where the folder is, and the
-- picker of the preferred book tells two copies of one edition apart (the
-- owner had the same file name in two folders after a first download).
do
    local chunk = src:match("function Quran%.pickerLabels.-\nend")
    eq(chunk ~= nil, true, "picker: the labels function sliced from main.lua")
    local labels_of = loadstring("local Quran = {}\n" .. chunk .. "\nreturn Quran.pickerLabels")()
    local labels = labels_of({ "/a/out/x.epub", "/b/quran/x.epub", "/b/quran/y.epub" },
        function(dir) return "[" .. dir .. "]" end)
    eq(labels[1], "[/a/out]: x", "picker: two files of one name lead with their folder")
    eq(labels[2], "[/b/quran]: x", "picker: so that the rows differ at their start")
    eq(labels[3], "y", "picker: a name that stands alone is shown alone")
    eq(labels_of({ "/a/x.epub" })[1], "x", "picker: one file, its name")
    eq(#labels_of({}), 0, "picker: no files safe")
    eq(src:find('self:_shortPath(dir, 32)', 1, true) ~= nil, true,
        "folder row: the row shows as much of the path as it holds")
    eq(src:find('(dir:match("([^/]+)/?$") or dir)', 1, true), nil,
        "folder row: the last folder alone is gone")
    eq(src:find('_("Now:") .. " " .. dir', 1, true) ~= nil, true,
        "folder row: a long press names the whole path")
end

-- My books (Phase 1 + owner feedback 2026-07-22): every book list uses the
-- catalog's canonical DOT-joined title (title_en / entryTitle) — consistent
-- with the OPDS feeds; classification (current / outdated / twin / unknown);
-- and the screen assembly (Get-more + Check-updates at top, outdated banner,
-- ⚠ column, NO progress, tap-to-open via closeThen's returned callback).
do
    local langs = { en = { en = "English" } }
    local v = { axes = { translation = { name = "Sahih Intl", language = "en" },
        riwayah = "hafs", layout_label = "ayah-by-ayah" } }
    eq(QAS.entryTitle(v, langs, nil), "English \194\183 Sahih Intl \194\183 Hafs \194\183 ayah-by-ayah",
        "mybooks: entryTitle is the language-first canonical title")

    -- classifyBook (pure): current / outdated / twin-present / unknown
    local variants = {
        { filename = "new.epub", old_filename = "old.epub", size = 1024,
          axes = { translation = { name = "Ed", language = "en" }, layout_label = "L" } },
        { filename = "solo.epub", size = 2048,
          axes = { translation = { name = "Solo", language = "en" }, layout_label = "L" } },
    }
    local rc = QAS.classifyBook("new.epub", { ["new.epub"] = "/d" }, variants, langs)
    eq(rc.outdated, nil, "classify: a current-name file is not outdated")
    eq(rc.title, "English \194\183 Ed \194\183 L", "classify: language-first title from the variant")
    local ro = QAS.classifyBook("old.epub", { ["old.epub"] = "/d" }, variants, langs)
    eq(ro.outdated, true, "classify: an old-scheme filename is flagged outdated")
    eq(ro.new_name, "new.epub", "classify: outdated points at the current filename")
    eq(ro.new_present, false, "classify: new twin absent when only the old file is present")
    local ro2 = QAS.classifyBook("old.epub",
        { ["old.epub"] = "/d", ["new.epub"] = "/d" }, variants, langs)
    eq(ro2.new_present, true, "classify: new twin detected when both files present")
    local ru = QAS.classifyBook("mystery.epub", {}, variants, langs)
    eq(ru.variant, nil, "classify: an unmatched file has no catalog variant")
    eq(ru.title, "mystery", "classify: unknown file is titled by its filename stem")
    -- titles are COMPUTED locally via entryTitle (identical to the catalog's
    -- title_en), so a format change shows without a catalog republish
    local rct = QAS.classifyBook("t.epub", {},
        { { filename = "t.epub", title_en = "STALE", axes = {
            translation = { name = "Ed", language = "en" }, riwayah = "hafs",
            orthography = "uthmani", layout_label = "L" } } }, langs)
    eq(rct.title, "English · Ed · Hafs · Uthmani · L",
        "classify: title computed locally (ignores a stale stamped title_en)")
    -- two-pass match: an exact current-name match wins over ANOTHER variant's
    -- old_filename collision, so a live edition isn't mis-flagged as outdated
    local collide = {
        { old_filename = "x.epub", filename = "y.epub" },   -- B: renamed x -> y
        { filename = "x.epub" },                            -- A: ships as x today
    }
    eq(QAS.matchVariantForFile(collide, "x.epub").filename, "x.epub",
        "match: exact current filename beats an old_filename collision")
    eq(QAS.matchVariantForFile(collide, "y.epub").filename, "y.epub",
        "match: a genuine old->new rename still resolves via old_filename")
    eq(QAS.classifyBook("x.epub", { ["x.epub"] = "/d" }, collide, langs).outdated, nil,
        "classify: the live x.epub is not mis-flagged outdated despite the collision")

    -- My-books screen assembly: override the IO-heavy inventory + catalog
    local recs = {
        { title = "Ed \194\183 English \194\183 L", path = "/d/new.epub" },
        { title = "Old Ed \194\183 English \194\183 L", path = "/d/old.epub", outdated = true },
        { title = "Fresh \194\183 Arabic", path = "/d/fresh.epub" },
    }
    local saved_inv, saved_cat = QAS.bookInventory, QAS._catalog
    QAS.bookInventory = function() return recs end
    QAS._catalog = { variants = variants }         -- present -> no fetch row
    -- closeThen RETURNS the callback (matches the real Browser:closeThen)
    local fake = { quran = {}, refreshScreen = function() end,
        closeThen = function(_, fn) return function() fn() end end }
    local items = QAS.myBooksItems(fake)
    eq(items[1].text:find("Get more books", 1, true) ~= nil, true,
        "mybooks: 'Get more books' is the FIRST row now")
    eq(items[2].text:find("Check all books for updates", 1, true) ~= nil, true,
        "mybooks: library-wide 'Check all books for updates' row present")
    local banner, edrow, oldrow
    for _i, it in ipairs(items) do
        -- pre-check honest label (updatev2): only renamed editions are
        -- known before a check ran, and the banner says so
        if it.text:find("Renamed editions", 1, true) then banner = it end
        if it.text:sub(1, 3) == "Ed " then edrow = it end
        if it.text:find("Old Ed", 1, true) then oldrow = it end
    end
    eq(banner ~= nil, true, "mybooks: renamed-editions banner shown pre-check")
    eq(edrow.text, "Ed \194\183 English \194\183 L",
        "mybooks: row uses the canonical dot-joined title (no em-dash)")
    eq(edrow.mandatory, nil, "mybooks: no progress indicator (owner 2026-07-22)")
    eq(oldrow.mandatory, "\226\154\160", "mybooks: an outdated row flags ⚠ in the column")
    -- tap opens the UNIFIED BOOK DIALOG (owner 2026-07-26); its Open
    -- button routes closeThen -> ReaderUI (the direct-open behavior sits
    -- one honest tap deeper now)
    local opened
    package.preload["apps/reader/readerui"] = function()
        return { showReader = function(_, p) opened = p end }
    end
    package.loaded["apps/reader/readerui"] = nil
    local prev_bd = package.preload["ui/widget/buttondialog"]
    local bdlg
    package.preload["ui/widget/buttondialog"] = function()
        return { new = function(_, spec) bdlg = spec; return spec end }
    end
    package.loaded["ui/widget/buttondialog"] = nil
    package.preload["ui/widget/confirmbox"] = package.preload["ui/widget/confirmbox"]
        or function() return { new = function(_, s) return s end } end
    edrow.callback()
    eq(bdlg ~= nil, true, "mybooks: tapping a row opens the unified book dialog")
    eq(bdlg.buttons[1][1].text, "Open", "mybooks: Open leads the dialog")
    bdlg.buttons[1][1].callback()
    eq(opened, "/d/new.epub", "mybooks: dialog Open opens the book in the reader")
    package.preload["ui/widget/buttondialog"] = prev_bd
    package.loaded["ui/widget/buttondialog"] = nil
    -- offline: no cached catalog -> a fetch-catalog row appears
    QAS._catalog = nil
    local off, hasfetch = QAS.myBooksItems(fake), false
    for _i, it in ipairs(off) do
        if it.text:find("Fetch catalog", 1, true) then hasfetch = true end
    end
    eq(hasfetch, true, "mybooks: offline (no cached catalog) shows a fetch-catalog row")
    QAS.bookInventory, QAS._catalog = saved_inv, saved_cat
end

-- Library-wide update pass v2 (owner 2026-07-26): the list's ⚠/banner and
-- the check's results now read the SAME state, so "list said 1, check said
-- more" can't recur; the results screen is one-tap update-in-place (the
-- pass promised at the 2026-07-22 check-all build); the My-books frame
-- beneath the results screen is rewritten after updates (the F30 engine
-- restores stored items verbatim, so a stale frame resurrects old markers).
do
    -- updatePlan (pure): renamed comes free, content only via the hash fn;
    -- current/unmatched books produce nothing
    local precs = {
        { filename = "old.epub", title = "Renamed", outdated = true },
        { filename = "same.epub", title = "Same",
          variant = { sha256 = "aaa" }, path = "/d/same.epub" },
        { filename = "changed.epub", title = "Changed",
          variant = { sha256 = "bbb", size = 10 }, path = "/d/changed.epub" },
        { filename = "unknown.epub", title = "Unknown" },
    }
    local plan = QAS.updatePlan(precs, function(r)
        return r.filename == "changed.epub" and "OTHER" or "aaa"
    end)
    eq(#plan.renamed, 1, "updatev2: renamed edition classified")
    eq(plan.renamed[1].filename, "old.epub", "updatev2: renamed rec is the old-scheme file")
    eq(#plan.content, 1, "updatev2: sha mismatch classified as a content update")
    eq(plan.content[1].filename, "changed.epub", "updatev2: content rec is the changed file")

    -- banner + ⚠ sync across the check
    local saved_inv, saved_cat, saved_cu =
        QAS.bookInventory, QAS._catalog, QAS._content_updates
    local inv = {
        { filename = "a.epub", title = "A", path = "/d/a.epub",
          variant = { sha256 = "x", size = 5 } },
        { filename = "old.epub", title = "B old", path = "/d/old.epub",
          outdated = true, new_name = "new.epub", dir = "/d",
          variant = { size = 7 } },
    }
    QAS.bookInventory = function() return inv end
    QAS._catalog = { variants = {} }
    local fake = { quran = {}, nav_stack = {},
        refreshScreen = function(self, its) self._refreshed = its end,
        closeThen = function(_, fn) return function() fn() end end }
    QAS._content_updates = nil
    local items = QAS.myBooksItems(fake)
    local pre
    for _i, it in ipairs(items) do
        if it.text:find("Renamed editions: 1", 1, true) then pre = it end
    end
    eq(pre ~= nil, true, "updatev2: pre-check banner counts renamed editions only")
    QAS._content_updates = { ["a.epub"] = true }   -- a check ran
    items = QAS.myBooksItems(fake)
    local post, arow
    for _i, it in ipairs(items) do
        if it.text:find("Updates available: 2", 1, true) then post = it end
        if it.text == "A" then arow = it end
    end
    eq(post ~= nil, true, "updatev2: post-check banner counts renamed + content")
    eq(arow.mandatory, "\226\154\160", "updatev2: a content-flagged row carries ⚠")

    -- UNIFIED BOOK DIALOG (owner 2026-07-26): one popup from My books /
    -- Get books rows — Open · Update · Download (again) · Delete ·
    -- Close, with a version-ready title (catalog `version` = the future
    -- release tag)
    local prev_bd = package.preload["ui/widget/buttondialog"]
    local dlg
    package.preload["ui/widget/buttondialog"] = function()
        return { new = function(_, spec) dlg = spec; return spec end }
    end
    package.loaded["ui/widget/buttondialog"] = nil
    package.preload["ui/widget/confirmbox"] = package.preload["ui/widget/confirmbox"]
        or function() return { new = function(_, s) return s end } end
    local function btexts()
        local t = {}
        for _i, row in ipairs(dlg.buttons) do t[#t + 1] = row[1].text end
        return table.concat(t, "|")
    end
    -- installed + content-flagged: Open leads; Update, Download again,
    -- Delete, Close follow; ⚠ + version lines in the title
    local vA = { filename = "a.epub", sha256 = "x", size = 5, version = "0.11.0",
        axes = { translation = { name = "Ed", language = "en" }, layout_label = "L" } }
    local recA = { filename = "a.epub", title = "A", path = "/d/a.epub",
        dir = "/d", variant = vA }
    QAS.showBookDialog(fake, vA, { rec = recA })
    eq(dlg.buttons[1][1].text, "Open", "bookdlg: Open leads for an installed book")
    eq(btexts():find("Update", 1, true) ~= nil, true,
        "bookdlg: Update row for a content-flagged book")
    eq(btexts():find("Download again", 1, true) ~= nil, true,
        "bookdlg: Download again for an installed book")
    eq(btexts():find("Delete", 1, true) ~= nil, true,
        "bookdlg: Delete for an installed book")
    eq(dlg.title:find("On the server: v0.11.0", 1, true) ~= nil, true,
        "bookdlg: the server's version is named (the file here says none)")
    eq(btexts():find("Update to v0.11.0 (", 1, true) ~= nil, true,
        "bookdlg: the Update row names the version it leads to")
    eq(dlg.title:find("Update available", 1, true) ~= nil, true,
        "bookdlg: ⚠ state line for a content update")
    -- the file's own version beside it, and the update offered without a check
    local saved_flags = QAS._content_updates
    QAS._content_updates = nil
    QAS.showBookDialog(fake, vA, { rec = { filename = "a.epub", title = "A", path = "/d/a.epub",
        dir = "/d", variant = vA, version = "0.10.0", newer = true } })
    eq(dlg.title:find("On this device: v0.10.0\nOn the server: v0.11.0", 1, true) ~= nil, true,
        "bookdlg: both versions, each on its line")
    eq(btexts():find("Update to v0.11.0 (", 1, true) ~= nil, true,
        "bookdlg: a newer version on the server is offered without a check")
    QAS.showBookDialog(fake, vA, { rec = { filename = "a.epub", title = "A", path = "/d/a.epub",
        dir = "/d", variant = vA, version = "0.11.0" } })
    eq(dlg.title:find("Version: v0.11.0", 1, true) ~= nil and btexts():find("Update", 1, true) == nil, true,
        "bookdlg: the server's own version: one line, no Update row")
    QAS._content_updates = saved_flags
    -- renamed rec: the Update row goes down the renamed-edition route
    local vB = { filename = "new.epub", old_filename = "old.epub", size = 7,
        axes = { translation = { name = "B", language = "en" }, layout_label = "L" } }
    local recB = { filename = "old.epub", title = "B old", path = "/d/old.epub",
        dir = "/d", outdated = true, new_name = "new.epub", variant = vB }
    QAS.showBookDialog(fake, vB, { rec = recB })
    eq(btexts():find("renamed edition", 1, true) ~= nil, true,
        "bookdlg: renamed-edition Update row")
    eq(dlg.title:find("Renamed edition available", 1, true) ~= nil, true,
        "bookdlg: ⚠ state line for a renamed edition")
    -- unrecognized installed file: Open/Delete/Close only ("as available")
    QAS.showBookDialog(fake, nil, { rec = { title = "Mystery", path = "/d/m.epub" } })
    eq(btexts(), "Open|Delete|Close", "bookdlg: unrecognized book = Open/Delete/Close")
    -- not installed (Get books, no ✓ dir): Download/Close only
    QAS.showBookDialog(fake, vA, nil)
    eq(btexts(), "Download|Close", "bookdlg: uninstalled book = Download/Close")
    -- 2026-11-10: the Download row's callback must RUN. It indexed an
    -- undefined global `lfs` (declared only inside an elseif above) and
    -- crashed on tap. The file-exists branch is driven here: it reaches
    -- the lfs call and stops at the confirm box, before any download.
    do
        local UIM = require("ui/uimanager")
        local saved_show, shown = UIM.show, nil
        UIM.show = function(_, w) shown = w end
        local saved_fs = fake_fs
        fake.quran._booksFolder = function() return "/qbooks" end
        fake_fs = { ["/qbooks/a.epub"] = "file" }
        local dl
        for _i, row in ipairs(dlg.buttons) do
            if row[1].text == "Download" then dl = row[1].callback end
        end
        local ok_dl, err_dl = pcall(dl)
        eq(ok_dl, true, "bookdlg: Download callback runs without error ("
            .. tostring(err_dl) .. ")")
        eq(shown and shown.ok_text, "Overwrite",
            "bookdlg: Download over an existing file asks first")
        -- the same row from My books ("Download again") shares the code
        shown = nil
        QAS.showBookDialog(fake, vA, { rec = recA })
        for _i, row in ipairs(dlg.buttons) do
            if row[1].text == "Download again" then dl = row[1].callback end
        end
        ok_dl, err_dl = pcall(dl)
        eq(ok_dl, true, "bookdlg: Download again callback runs without error ("
            .. tostring(err_dl) .. ")")
        eq(shown and shown.ok_text, "Overwrite",
            "bookdlg: Download again over an existing file asks first")
        UIM.show, fake_fs = saved_show, saved_fs
        fake.quran._booksFolder = nil
    end
    package.preload["ui/widget/buttondialog"] = prev_bd
    package.loaded["ui/widget/buttondialog"] = nil
    QAS.bookInventory, QAS._catalog, QAS._content_updates =
        saved_inv, saved_cat, saved_cu
end

-- 2026-12-02: a book's version. A book keeps its version until it changes,
-- the catalog names a version per book, and the plugin reads a file's own
-- version from the file (the maintainer: "the plugin might as well show
-- the versions now ... we are building the final version here").
do
    local opf = '<metadata>\n    <meta property="quran:status">stable</meta>\n'
        .. '    <meta property="dcterms:modified">2026-11-19T15:01:54Z</meta>\n'
        .. '    <meta name="generator" content="quran-ebook 0.10.1.dev235+gb575ce6"/>\n</metadata>'
    eq(QAS.versionFromOpf(opf), "0.10.1.dev235+gb575ce6", "bookver: the version is read from the package file's generator line")
    eq(QAS.versionFromOpf('<meta name="generator" content="quran-ebook 0.10.0"/>'), "0.10.0", "bookver: a book of a release")
    eq(QAS.versionFromOpf('<meta name="generator" content="calibre 7.0"/>'), nil, "bookver: another maker's book has none")
    eq(QAS.versionFromOpf(nil), nil, "bookver: no package file, no version")
    eq(QAS.shownVersion("0.10.1.dev235+gb575ce6"), "0.10.1.dev235", "bookver: shown without the part after +")
    eq(QAS.shownVersion("1.0.0"), "1.0.0", "bookver: a release version is shown as it is")
    eq(QAS.shownVersion(nil), nil, "bookver: nothing to show for no version")

    -- the order of versions
    local order = { "0.10.0", "0.10.1.dev235+gb575ce6", "0.10.1.dev240+g1234567", "1.0.0.dev3", "1.0.0a1",
        "1.0.0b1", "1.0.0b2.dev3+gabc", "1.0.0b2", "1.0.0rc1", "1.0.0", "1.0.1.dev1+gabc", "1.0.1", "1.10.0" }
    local ordered = true
    for i = 1, #order - 1 do
        if QAS.bookVersionNewer(order[i + 1], order[i]) ~= true
            or QAS.bookVersionNewer(order[i], order[i + 1]) ~= false then
            ordered = false
            print("  not in order: " .. order[i] .. " < " .. order[i + 1])
        end
    end
    eq(ordered, true, "bookver: thirteen versions in their order (dev, a, b, rc, release; 1.10 after 1.9)")
    eq(QAS.bookVersionNewer("1.0.0", "1.0.0"), false, "bookver: the same version is not newer")
    eq(QAS.bookVersionNewer("0.10.1.dev235+gaaa", "0.10.1.dev235+gbbb"), false, "bookver: the part after + does not count")
    eq(QAS.bookVersionNewer("1.0.0", nil), nil, "bookver: no version on one side: nothing is concluded")
    eq(QAS.bookVersionNewer(nil, "1.0.0"), nil, "bookver: nor on the other")
    eq(QAS.bookVersionNewer("dev", "1.0.0"), nil, "bookver: a text that is no version: nothing is concluded")
    eq(QAS.bookVersionNewer("1.0.0x1", "1.0.0"), nil, "bookver: an unknown stage: nothing is concluded")

    -- a row's right-hand text
    eq(QAS.bookVersionLabel("1.0.0", "1.0.0", false), "v1.0.0", "bookver: a row shows the book's version")
    eq(QAS.bookVersionLabel("1.0.0", "1.0.1", true), "v1.0.0 \226\134\146 v1.0.1", "bookver: with an update, both versions")
    eq(QAS.bookVersionLabel("0.10.1.dev235+ga", "0.10.1.dev240+gb", true), "\226\134\146 v0.10.1.dev240",
        "bookver: where both would be too long for a row, the new one")
    eq(QAS.bookVersionLabel("1.0.0", "1.0.0", true), "\226\154\160", "bookver: another build of the same version shows the sign")
    eq(QAS.bookVersionLabel(nil, "1.0.0", true), "\226\154\160", "bookver: an update without a version to name shows the sign")
    eq(QAS.bookVersionLabel(nil, nil, false), nil, "bookver: no version, no text")
    eq(QAS.bookVersionLabel("0.10.1.dev235+ga", nil, false), "v0.10.1.dev235", "bookver: a file's version is shown without a catalog too")

    -- the window's lines
    local function lines(a, b, c) return table.concat(QAS.bookVersionLines(a, b, c), " | ") end
    eq(lines("1.0.0", "1.0.0", true), "Version: v1.0.0", "bookver: window: one line when the file is the server's version")
    eq(lines("1.0.0", "1.0.1", true), "On this device: v1.0.0 | On the server: v1.0.1", "bookver: window: both when they differ")
    eq(lines("1.0.1", "1.0.0", true), "On this device: v1.0.1 | On the server: v1.0.0 (older)", "bookver: window: a newer file says so")
    eq(lines(nil, "1.0.1", false), "Version: v1.0.1", "bookver: window: a book not on the device shows the server's")
    eq(lines(nil, "1.0.1", true), "On the server: v1.0.1", "bookver: window: a file without a version shows the server's")
    eq(lines("0.10.0", nil, true), "Version: v0.10.0", "bookver: window: a file outside the catalog shows its own")
    eq(lines(nil, nil, true), "", "bookver: window: nothing to say without versions")
    for _i, line in ipairs(QAS.bookVersionLines("0.10.1.dev235+gaaaaaaa", "0.10.1.dev1240+gbbbbbbb", true)) do
        eq(#line <= 41, true, "bookver: window: a line keeps its line (" .. #line .. ": " .. line .. ")")
    end
    for _i, line in ipairs(QAS.bookVersionLines("1.0.1.dev1240+gbbbbbbb", "0.10.1.dev235+gaaaaaaa", true)) do
        eq(#line <= 41, true, "bookver: window: a line keeps its line (" .. #line .. ": " .. line .. ")")
    end

    -- the plan of a check: versions first, the checksum where they say nothing
    local hashed = {}
    local recs = {
        { filename = "newer_on_server.epub", version = "1.0.0", variant = { sha256 = "s1", version = "1.0.1" } },
        { filename = "newer_here.epub", version = "1.0.2.dev3+gabc", variant = { sha256 = "s2", version = "1.0.1" } },
        { filename = "same_version_same_file.epub", version = "1.0.1", variant = { sha256 = "s3", version = "1.0.1" } },
        { filename = "same_version_other_file.epub", version = "1.0.1", variant = { sha256 = "s4", version = "1.0.1" } },
        { filename = "no_version_in_file.epub", variant = { sha256 = "s5", version = "1.0.1" } },
        { filename = "no_version_in_catalog.epub", version = "1.0.0", variant = { sha256 = "s6" } },
        { filename = "renamed.epub", outdated = true, version = "0.10.0", variant = { sha256 = "s7", version = "1.0.1" } },
    }
    local plan = QAS.updatePlan(recs, function(r)
        hashed[r.filename] = true
        return ({ ["same_version_same_file.epub"] = "s3", ["same_version_other_file.epub"] = "OTHER",
            ["no_version_in_file.epub"] = "OTHER", ["no_version_in_catalog.epub"] = "s6" })[r.filename]
    end)
    local got = {}
    for _i, r in ipairs(plan.content) do got[#got + 1] = r.filename end
    table.sort(got)
    eq(table.concat(got, ","), "newer_on_server.epub,no_version_in_file.epub,same_version_other_file.epub",
        "bookver: plan: a newer version on the server, and another checksum where the versions say nothing")
    eq(hashed["newer_on_server.epub"], nil, "bookver: plan: a newer version needs no reading of the file")
    eq(hashed["newer_here.epub"], nil, "bookver: plan: a newer file than the server's is not read")
    eq(plan.ahead, 1, "bookver: plan: and is left alone, counted")
    eq(hashed["same_version_same_file.epub"] and hashed["no_version_in_catalog.epub"], true,
        "bookver: plan: the same version, or none in the catalog: the checksum decides")
    eq(#plan.renamed, 1, "bookver: plan: a renamed edition stays a renamed edition")

    -- one flag for the list, the window and the jobs
    local saved_cu = QAS._content_updates
    QAS._content_updates = nil
    eq(QAS.bookFlagged({ filename = "a.epub", variant = {}, newer = true }), true, "bookver: flagged by a newer version, before any check")
    eq(QAS.bookFlagged({ filename = "a.epub", variant = {} }), false, "bookver: not flagged without a sign of an update")
    eq(QAS.bookFlagged({ filename = "a.epub", outdated = true }), true, "bookver: a renamed edition is flagged")
    QAS._content_updates = { ["a.epub"] = true }
    eq(QAS.bookFlagged({ filename = "a.epub", variant = {} }), true, "bookver: flagged by a check's checksum")
    eq(QAS.bookFlagged({ filename = "a.epub" }), false, "bookver: a file the catalog does not know is not flagged by it")
    QAS._content_updates = nil

    -- My books: versions in the rows, an update known at once
    local saved_inv, saved_cat = QAS.bookInventory, QAS._catalog
    QAS.bookInventory = function()
        return {
            { title = "Current", filename = "c.epub", path = "/d/c.epub", version = "1.0.1",
              variant = { version = "1.0.1", sha256 = "x" } },
            { title = "Behind", filename = "b.epub", path = "/d/b.epub", version = "1.0.0", newer = true,
              variant = { version = "1.0.1", sha256 = "y" } },
            { title = "Elsewhere", filename = "e.epub", path = "/d/e.epub" },
        }
    end
    QAS._catalog = { variants = {} }
    local fake = { quran = {}, refreshScreen = function() end,
        closeThen = function(_, fn) return function() fn() end end }
    local items, by = QAS.myBooksItems(fake), {}
    for _i, it in ipairs(items) do by[it.text] = it end
    eq(by["Current"].mandatory, "v1.0.1", "bookver: My books: a current book shows its version")
    eq(by["Behind"].mandatory, "v1.0.0 \226\134\146 v1.0.1", "bookver: My books: a book behind shows both, with no check run")
    eq(by["Elsewhere"].mandatory, nil, "bookver: My books: a file without a version shows none")
    eq(by["Update all"] ~= nil and by["Update all"].mandatory, "1", "bookver: My books: and Update all counts it")
    local banner
    for _i, it in ipairs(items) do
        if it.text:find("Updates available: 1", 1, true) then banner = it end
    end
    eq(banner ~= nil, true, "bookver: My books: the banner says updates, not renamed editions")
    QAS.bookInventory, QAS._catalog, QAS._content_updates = saved_inv, saved_cat, saved_cu

    -- the shape of the code that keeps it so
    local src = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    local inv = src:match("\nfunction M%.bookInventory%(quran, catalog%).-\nend\n") or ""
    eq(inv:find("if rec.variant and rec.variant.version then", 1, true) ~= nil, true,
        "bookver: a book file is opened for its version only when the catalog names versions")
    local reader = src:match("\nfunction M%.bookVersionOf%(path%).-\nend\n") or ""
    eq(reader:find("kept.size == size and kept.mtime == mtime", 1, true) ~= nil, true,
        "bookver: a file's version is read once, until the file changes")
    local window = src:match("\nfunction M%.showBookDialog%(browser, v, opts%).-\nend\n") or ""
    eq(window:find("M.bookVersionLines(have_version, want_version, installed)", 1, true) ~= nil, true,
        "bookver: the book's window names the versions")
    eq(window:find("M.bookVersionNewer(want_version, have_version) == true", 1, true) ~= nil, true,
        "bookver: and offers the update for a newer version without a check")
end

-- Disk-persisted catalog cache (owner 2026-07-22): fetched once, then every
-- session shows full titles with NO re-fetch. cachedCatalog = session -> disk
-- -> nil; clearAssetCache drops it (no row of the Library calls that since
-- 2026-12-02). Exercised against the in-memory LuaSettings stand-in.
do
    QAS._catalog = nil
    QAS.clearAssetCache()
    QAS._catalog = nil
    eq(QAS.cachedCatalog(), nil, "cache: nothing persisted -> nil (My books would fetch once)")
    QAS.writeAssetCache("_catalog", { variants = { { filename = "x.epub" } } })
    QAS._catalog = nil                       -- force the disk read
    local c = QAS.cachedCatalog()
    eq(c and c.variants and c.variants[1].filename, "x.epub",
        "cache: cachedCatalog reads the persisted catalog with no network")
    QAS.clearAssetCache()
    QAS._catalog = nil
    eq(QAS.cachedCatalog(), nil, "cache: clearing drops the persisted catalog")
    QAS._catalog = nil

    -- 2026-12-01: a reader never refreshes by hand. A kept list has the
    -- time it was fetched; an old one is asked for again by the screen
    -- that shows it; a check the reader asks for always asks the server.
    QAS.writeAssetCache("_catalog", { variants = {} }, 1000)
    eq(QAS.readAssetCacheTime("_catalog"), 1000, "lists: the kept book list has the time it was fetched")
    QAS._catalog = nil
    QAS.cachedCatalog()
    eq(QAS._catalog_at, 1000, "lists: and the session takes that time with the list")
    QAS.clearAssetCache()
    eq(QAS.readAssetCacheTime("_catalog"), nil, "lists: a cleared list has no time")
    QAS._manifest, QAS._manifest_at, QAS._manifest_tried = {}, 5, 6
    QAS.forgetLists()
    eq(QAS._manifest == nil and QAS._manifest_at == nil and QAS._manifest_tried == nil
        and QAS._catalog == nil and QAS._catalog_at == nil, true, "lists: forgetting the lists forgets their times")

    eq(QAS.listIsOld(nil, 5000), true, "lists: a list without a time is asked for again")
    eq(QAS.listIsOld(5000, 5000), false, "lists: a list of this moment is taken as it is")
    eq(QAS.listIsOld(5000, 5000 + 3600), false, "lists: and for an hour")
    eq(QAS.listIsOld(5000, 5000 + 3601), true, "lists: after an hour it is asked for again")
    eq(QAS.listIsOld(5000, 4000), true, "lists: a list from the future (the clock went back) is asked for again")
    eq(QAS.mayRetryList(nil, 5000), true, "lists: no try by itself yet: it may try")
    eq(QAS.mayRetryList(5000, 5000 + 600), false, "lists: a try by itself that failed waits ten minutes")
    eq(QAS.mayRetryList(5000, 5000 + 601), true, "lists: and then tries again")
    eq(QAS.mayRetryList(5000, 4000), true, "lists: a clock that went back does not stop a try")

    local src = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    local fetcher = src:match("\nlocal function ensureFetched%(cache_key, url, label, cb, force, quiet%).-\nend\n") or ""
    eq(fetcher:find("and M.mayRetryList(M[cache_key .. \"_tried\"]) and connected()", 1, true) ~= nil, true,
        "lists: by itself only when the device is connected already (never a Wi-Fi question)")
    eq(fetcher:find("if by_itself or quiet then return cb(have) end", 1, true) ~= nil, true,
        "lists: a try nobody asked for fails without a note, and the list in hand is shown")
    local plugin_check = src:match("\nfunction M%.checkPluginUpdate%(browser%).-\nend\n") or ""
    eq(plugin_check:find("\n    end, true)\nend\n", 1, true) ~= nil, true,
        "lists: the plugin's own update check always asks the server")
    local all_check = src:match("\nfunction M%.checkForUpdates%(browser%).-\nend\n") or ""
    eq(all_check:find('man, err = M.fetchJSON(dictsBase() .. "/dicts.json")', 1, true) ~= nil
        and all_check:find('holdList("_manifest", man)', 1, true) ~= nil, true,
        "lists: so does the check of everything, and the screens then show its list")
    local my_books = src:match("\nfunction M%.myBooksItems%(browser%).-\nend\n") or ""
    eq(my_books:find("local cat = M.cachedCatalog()", 1, true) ~= nil, true,
        "lists: the rows of My books are built from the kept list alone")

    -- 2026-12-02: My books keeps its titles. "Refresh catalogs" threw the
    -- kept list away (also on disk), and My books never fetched it by
    -- itself: after a refresh and a restart it showed file names.
    eq(QAS.myBooksFetchesFirst(true, true, nil, 5000), false,
        "titles: with a book list in hand My books asks nothing")
    eq(QAS.myBooksFetchesFirst(false, false, nil, 5000), false,
        "titles: without a list and not connected it asks nothing (a row offers the fetch)")
    eq(QAS.myBooksFetchesFirst(false, true, nil, 5000), true,
        "titles: without a list and connected it fetches the list by itself")
    eq(QAS.myBooksFetchesFirst(false, true, 5000, 5000 + 600), false,
        "titles: a try that did not go through is not repeated at every opening")
    eq(QAS.myBooksFetchesFirst(false, true, 5000, 5000 + 601), true,
        "titles: ten minutes later it tries again")
    local opener = src:match("\nfunction M%.showMyBooks%(browser%).-\nend\n") or ""
    eq(opener:find("M.myBooksFetchesFirst(M.cachedCatalog() ~= nil, connected(), M._catalog_tried)", 1, true) ~= nil
        and opener:find("ensureCatalog(show, false, true)", 1, true) ~= nil, true,
        "titles: that fetch is a quiet one: when it does not go through, the list opens as it is")
    local refresh = src:match("\nfunction M%.refreshLists%(%).-\nend\n") or ""
    eq(refresh ~= "" and refresh:find("forgetLists", 1, true) == nil
        and refresh:find("clearAssetCache", 1, true) == nil, true,
        "titles: a refresh throws no list away")
    eq(refresh:find('if man then holdList("_manifest", man) end', 1, true) ~= nil
        and refresh:find('if cat then holdList("_catalog", cat) end', 1, true) ~= nil, true,
        "titles: a list is replaced only when its new one is here")
    local library = src:match("\nlocal function buildLibraryItems%(browser%).-\nend\n") or ""
    eq(library:find("M.refreshLists()", 1, true) ~= nil and library:find("clearAssetCache", 1, true) == nil
        and library:find("forgetLists", 1, true) == nil, true,
        "titles: no row of the Library deletes the kept list")
end

-- DA-6 uninstall: removeDictFiles / removeDataFiles delete the right files
-- (the whole <name>.* set incl. the stale .idx.oft cache; every matching
-- data version), leave unrelated files, and prune only an own-named empty
-- folder. The harness's default lfs is a fake_fs stub, so drive these
-- against a real scratch dir with a scoped real-FS lfs shim.
do
    local base = harness.tmp("da6")
    os.execute("rm -rf '" .. base .. "'")
    local real_lfs = {
        attributes = function(path, what)
            if what ~= "mode" then return nil end
            local h = io.popen("test -d '" .. path
                .. "' && echo directory || (test -e '" .. path
                .. "' && echo file || echo)")
            local r = h:read("*l"); h:close()
            return (r and r ~= "" and r) or nil
        end,
        dir = function(path)
            local names, h = {}, io.popen("ls -1A '" .. path .. "' 2>/dev/null")
            for l in h:lines() do names[#names + 1] = l end
            h:close()
            local i = 0
            return function() i = i + 1; return names[i] end
        end,
        rmdir = function(path) return os.execute("rmdir '" .. path .. "' 2>/dev/null") end,
    }
    local saved_pre = package.preload["libs/libkoreader-lfs"]
    local saved_load = package.loaded["libs/libkoreader-lfs"]
    package.loaded["libs/libkoreader-lfs"] = real_lfs
    package.preload["libs/libkoreader-lfs"] = function() return real_lfs end
    local function touch(p) os.execute("touch '" .. p .. "'") end
    local function exists(p) return real_lfs.attributes(p, "mode") ~= nil end

    -- dict fileset alone in its OWN folder -> the folder is pruned
    local ddir = base .. "/quran_qpc_en"
    os.execute("mkdir -p '" .. ddir .. "'")
    for _, ext in ipairs({ "ifo", "dict.dz", "idx", "idx.oft", "syn" }) do
        touch(ddir .. "/quran_qpc_en." .. ext)
    end
    eq(QAS.removeDictFiles("quran_qpc_en", ddir), 5,
        "da6: removeDictFiles deletes the whole <name>.* set incl .idx.oft")
    eq(exists(ddir .. "/quran_qpc_en.idx.oft"), false, "da6: stale .idx.oft cache gone")
    eq(exists(ddir), false, "da6: own empty folder pruned")

    -- SHARED folder: remove one dict's files, keep the longer-named sibling
    -- and unrelated dicts, and never prune the folder
    local sdir = base .. "/stardict"
    os.execute("mkdir -p '" .. sdir .. "'")
    touch(sdir .. "/quran_grammar.ifo"); touch(sdir .. "/quran_grammar.dict.dz")
    touch(sdir .. "/quran_grammar_lite.ifo")   -- longer name, must survive
    touch(sdir .. "/other_dict.ifo")
    eq(QAS.removeDictFiles("quran_grammar", sdir), 2, "da6: shared-folder dict fileset removed")
    eq(exists(sdir .. "/quran_grammar.ifo"), false, "da6: target dict .ifo gone")
    eq(exists(sdir .. "/quran_grammar_lite.ifo"), true,
        "da6: longer-named sibling survives (dot-anchored match)")
    eq(exists(sdir .. "/other_dict.ifo"), true, "da6: unrelated dict in shared folder survives")
    eq(exists(sdir), true, "da6: shared folder never pruned (name mismatch)")

    -- data package: remove every matching version, keep other packages
    local qdir = base .. "/data/quran"
    os.execute("mkdir -p '" .. qdir .. "'")
    touch(qdir .. "/lane-v3.sqlite"); touch(qdir .. "/lane-v2.sqlite")
    touch(qdir .. "/text-v1.sqlite")
    eq(QAS.removeDataFiles("quran_lane", qdir), 2,
        "da6: removeDataFiles deletes every matching version")
    eq(exists(qdir .. "/lane-v2.sqlite"), false, "da6: superseded data version gone")
    eq(exists(qdir .. "/text-v1.sqlite"), true, "da6: other data package survives")

    os.execute("rm -rf '" .. base .. "'")
    package.preload["libs/libkoreader-lfs"] = saved_pre
    package.loaded["libs/libkoreader-lfs"] = saved_load
end

-- DA-6: the dict/data dialogs grow an Uninstall button only when installed.
do
    package.preload["ui/widget/buttondialog"] =
        package.preload["ui/widget/buttondialog"] or function()
            return { new = function(_, o) return o end } end
    package.preload["ui/widget/confirmbox"] =
        package.preload["ui/widget/confirmbox"] or function()
            return { new = function(_, o) return o end } end
    local function btn_texts(spec)
        local t = {}
        for _, row in ipairs(spec.buttons) do t[#t + 1] = row[1].text end
        return table.concat(t, "|")
    end
    local function dict_has_uninstall(state)
        QAS.showDictDialog({ menu = false }, {
            entry = { name = "quran_grammar", bookname = "Quran Grammar",
                version = "1.0", size = 10, filename = "quran_grammar_v1.zip" },
            dir = "/x", state = state })
        return btn_texts(_shown):find("Uninstall", 1, true) ~= nil
    end
    eq(dict_has_uninstall("current"), true, "da6: installed dict dialog offers Uninstall")
    eq(dict_has_uninstall("update"), true, "da6: updatable dict dialog offers Uninstall")
    eq(dict_has_uninstall("absent"), false, "da6: absent dict dialog has no Uninstall")
    QAS.showDataDialog({ menu = false }, {
        entry = { name = "quran_lane", version = "1.0", size = 10, filename = "lane_v1.zip" },
        dir = "/x", state = "current" })
    eq(btn_texts(_shown):find("Uninstall", 1, true) ~= nil, true,
        "da6: installed data dialog offers Uninstall")
    QAS.showDataDialog({ menu = false }, {
        entry = { name = "quran_lane", version = "1.0", size = 10, filename = "lane_v1.zip" },
        dir = nil, state = "absent" })
    eq(btn_texts(_shown):find("Uninstall", 1, true) ~= nil, false,
        "da6: absent data dialog has no Uninstall")
end

-- 2026-12-11 (plugin-delivery-safe): package updates made safe. One compare
-- for every version; one data layer (quran_data.lua) that opens the highest
-- version of a package and is told after an install; an install unpacked
-- in a folder of its own, checked, then renamed into place; the two lists
-- asked apart; the English Al-Mukhtasar off until its text is whole.
-- First the compare. The old one read two numbers (0.1.1 was not newer
-- than 0.1.0) and no stage.
do
    local cases = {
        { "0.1.1", "0.1.0", true, "a third number counts" },
        { "0.1.0", "0.1.1", false },
        { "1.0", "1.0.0", false, "a missing number is 0" },
        { "1.0.0", "1.0", false, "a missing number is 0" },
        { "1.0.1", "1.0", true },
        { "1.2.3.4", "1.2.3", true, "any count of numbers" },
        { "1.10", "1.9", true, "numbers, not letters" },
        -- the test stamps of both forms (9.MMDDN until 2026-12-09)
        { "9.26120900", "9.12033", true },
        { "9.26120900", "9.120310", true },
        { "9.27010100", "9.26123199", true },
        { "9.26121000", "9.26120999", true },
        { "9.26120901", "9.26120900", true },
        { "9.12033", "9.26120900", false },
        { "1.5", "9.26120900", false },
        { "9.12320", "9.12319", true },
        -- stages, as books carry them
        { "1.0.0b2", "1.0.0b1", true, "a stage counts" },
        { "1.0.0rc1", "1.0.0b9", true },
        { "1.0.0", "1.0.0rc1", true, "a release after its stages" },
        { "1.0.0rc1", "1.0.0", false },
        { "1.0.0a1", "1.0.0.dev3", true, "a .devN before a stage" },
        { "1.0.0b2", "1.0.0b2.dev3", true, "a .devN before what it leads to" },
        { "1.0.1.dev1", "1.0.0", true },
        { "1.0.0+gabc", "1.0.0", false, "the part after + is not compared" },
        { "1.0.0b1+g1", "1.0.0a2+g2", true },
        { "x", "1.0", false, "what is no version is never newer" },
        { "1.0.0beta1", "1.0.0", false, "an unknown stage is no version" },
        { "1.0", "x", true, "any version is newer than an unreadable one" },
        { "1.0", nil, true },
        { nil, "1.0", false },
    }
    for _i, c in ipairs(cases) do
        eq(QAS.versionNewer(c[1], c[2]), c[3], "compare: " .. tostring(c[1]) .. " over "
            .. tostring(c[2]) .. (c[4] and (": " .. c[4]) or ""))
    end
    eq(QAS.bookVersionNewer("0.1.1", "0.1.0"), true, "compare: a book's version, the same compare")
    eq(QAS.bookVersionNewer("1.0.0b2", "x"), nil, "compare: for books an unreadable version concludes nothing")
    local pk = QAS.mergeDictState({ { name = "p", version = "0.1.1" } }, { p = "/d" },
        { p = { version = "0.1.0" } })
    eq(pk[1].state, "update", "compare: a package at 0.1.0 has an update to 0.1.1")
    -- a package's row: both versions where they fit, as a book's row
    local function row(have, want)
        return QAS.stateLabel({ state = "update", installed_version = have, entry = { version = want } })
    end
    eq(row("9.07261", "9.12033"), "v9.07261 \226\134\146 v9.12033", "row: both versions where they fit")
    eq(row("9.12033", "9.26120900"), "v9.12033 \226\134\146 v9.26120900", "row: 24 bytes still fit")
    eq(row("9.26120900", "9.26121000"), "\226\134\146 v9.26121000",
        "row: the new version alone where both would not fit")
    eq(QAS.bookVersionLabel("9.26120900", "9.26121000", true), row("9.26120900", "9.26121000"),
        "row: a package's row says it as a book's row does")
end

-- The data layer: the highest version of a package, opened through one
-- door, and every module told when a package changed.
do
    local okd, D = pcall(dofile, PLUGIN_DIR .. "/quran_data.lua")
    eq(okd and type(D) == "table", true, "data: one data layer for the packages")
    if okd and type(D) == "table" then
        eq(dofile(PLUGIN_DIR .. "/quran_data.lua") == D, true,
            "data: one state for the session, however often a module loads it")
        local best, n = D.highest({ "lane-v1.sqlite", "lane-v3.sqlite", "lane-v2.sqlite",
            "lane-v10.sqlite.quran-new", "lane-vx.sqlite", "text-v9.sqlite" }, "lane")
        eq(best, "lane-v3.sqlite", "data: the highest version of a package")
        eq(n, 3, "data: and its number")
        eq(D.highest({ "lane-v2.sqlite", "lane-v10.sqlite" }, "lane"), "lane-v10.sqlite",
            "data: numbers, not letters")
        eq(D.highest({ "text-v1.sqlite", "text_en_sahih-v5.sqlite" }, "text"), "text-v1.sqlite",
            "data: a translation package is not the text package")
        eq(D.highest({}, "lane"), nil, "data: none there")
    end
    -- the seven finders: each took the first file its folder listed, so an
    -- older file left beside a newer one could be the one opened
    local saved_fs = fake_fs
    fake_fs = { ["/q7"] = "directory" }
    for _i, pkg in ipairs({ "text", "lane", "morphology", "connections", "qul", "masaq" }) do
        fake_fs["/q7/" .. pkg .. "-v1.sqlite"] = "file"
        fake_fs["/q7/" .. pkg .. "-v2.sqlite"] = "file"
    end
    for _i, f in ipairs({
            { "quran_text.lua", "findDb", "text" },
            { "quran_roots.lua", "findDb", "lane" },
            { "quran_roots.lua", "findMorphDb", "morphology" },
            { "quran_connections.lua", "findDb", "connections" },
            { "quran_qul.lua", "findDb", "qul" },
            { "quran_masaq.lua", "findDb", "masaq" },
            { "quran_masaq.lua", "findMorphDb", "morphology" } }) do
        eq(dofile(PLUGIN_DIR .. "/" .. f[1])[f[2]]({ path = "/q7" }), "/q7/" .. f[3] .. "-v2.sqlite",
            "data: " .. f[1] .. " " .. f[2] .. " opens the highest version")
    end
    fake_fs = saved_fs
end

-- Told of a change, every module forgets its connections, its paths and a
-- remembered absence, and every connection the layer opened is closed.
-- (A data layer of this block's own: the modules loaded before keep theirs.)
do
    local DATA_KEY = "quran.koplugin/quran_data"
    local keep_data, keep_sq3 = package.loaded[DATA_KEY], package.loaded["lua-ljsqlite3/init"]
    package.loaded[DATA_KEY] = nil
    local okd, D = pcall(dofile, PLUGIN_DIR .. "/quran_data.lua")
    if not (okd and type(D) == "table") then
        harness.fail("data: the modules are told of a change (no data layer)")
    else
        local closed = {}
        package.loaded["lua-ljsqlite3/init"] = { open = function(path, mode)
            if path:find("broken", 1, true) then error("cannot open") end
            local conn = { path = path, mode = mode }
            function conn.prepare()
                return { step = function() return { path:find("v99", 1, true) and "99" or "1" } end,
                         close = function() end }
            end
            function conn.close() closed[#closed + 1] = path end
            return conn
        end }
        local words = { cannot = "CANNOT", unsupported = "UNSUPPORTED" }
        local c1 = D.open("/d/x-v1.sqlite", "1", words)
        eq(c1 ~= nil and c1.mode, "ro", "data: a package is opened read-only")
        local c2, e2 = D.open("/d/x-v99.sqlite", "1", words)
        eq(c2 == nil and e2, "UNSUPPORTED", "data: another schema is refused, in the caller's words")
        eq(closed[#closed], "/d/x-v99.sqlite", "data: and the refused file is closed")
        local c3, e3 = D.open("/d/broken-v1.sqlite", "1", words)
        eq(c3 == nil and e3, "CANNOT", "data: a file that does not open, in the caller's words")
        local mods = {}
        for _i, f in ipairs({ "text", "roots", "connections", "qul", "masaq", "marks" }) do
            mods[f] = dofile(PLUGIN_DIR .. "/quran_" .. f .. ".lua")
        end
        mods.text._conn, mods.text._db_path, mods.text._aux = c1, "/d/x-v1.sqlite", { sig = "", conns = {} }
        mods.roots._conn, mods.roots._morph_conn, mods.roots._pair_ok, mods.roots._totals = c1, c1, true, {}
        mods.connections._conn, mods.connections._ref_cache = c1, {}
        mods.qul._conn, mods.qul._db_path = c1, "/d/x-v1.sqlite"
        mods.masaq._conn, mods.masaq._morph_conn = c1, false     -- false: probed and absent
        local gen, n_closed = mods.marks._gen, #closed
        D.changed()
        eq(#closed > n_closed and closed[#closed] == "/d/x-v1.sqlite", true,
            "data: told of a change, it closes what it opened")
        eq(mods.text._conn == nil and mods.text._db_path == nil and mods.text._aux == nil, true,
            "data: the text module forgets its connections and paths")
        eq(mods.roots._conn == nil and mods.roots._morph_conn == nil and mods.roots._pair_ok == nil
            and mods.roots._totals == nil, true, "data: the roots module forgets both and what it learnt from them")
        eq(mods.connections._conn == nil and mods.connections._ref_cache == nil, true,
            "data: the connections module forgets its connection and what it read")
        eq(mods.qul._conn == nil and mods.qul._db_path == nil, true, "data: the qul module forgets its connection")
        eq(mods.masaq._conn == nil and mods.masaq._morph_conn == nil, true,
            "data: the MASAQ module forgets that the morphology package was not there")
        eq(mods.marks._gen, gen + 1, "data: the page marks forget what they found, and an absence of the qul package")
    end
    package.loaded[DATA_KEY], package.loaded["lua-ljsqlite3/init"] = keep_data, keep_sq3
end

-- The unpacking, and an install: downloaded and unpacked in a folder of its
-- own, checked against its list, then renamed into place; the older files
-- of a package removed only where the plugin's own record names them.
-- Driven on a real folder of this run, with a stand-in for KOReader's
-- archive library (the real one: the block after the text database's),
-- through a copy of quran_assets.lua with a data layer of its own.
do
    if not harness.real_lfs then
        -- the file system as the shell sees it (the harness's own lfs is a
        -- stand-in that knows only the paths a check gives it)
        local function q(p) return "'" .. tostring(p):gsub("'", "'\\''") .. "'" end
        local function modeOf(p, follow)
            local h = io.popen((follow and "" or ("test -L " .. q(p) .. " && echo link || "))
                .. "(test -d " .. q(p) .. " && echo directory || (test -e " .. q(p) .. " && echo file))"
                .. " 2>/dev/null")
            local r = h:read("*a"):match("^(%a+)")
            h:close()
            return r
        end
        local function attributes(follow)
            return function(p, what)
                local m = modeOf(p, follow)
                if not m then return nil end
                local size = 0
                if m == "file" then
                    local f = io.open(p, "rb")
                    if f then
                        size = f:seek("end")
                        f:close()
                    end
                end
                local attr = { mode = m, size = size }
                if what then return attr[what] end
                return attr
            end
        end
        harness.real_lfs = {
            attributes = attributes(true),
            symlinkattributes = attributes(false),
            dir = function(p)
                local names, h = { ".", ".." }, io.popen("ls -1A " .. q(p) .. " 2>/dev/null")
                for l in h:lines() do names[#names + 1] = l end
                h:close()
                local i = 0
                return function() i = i + 1 return names[i] end
            end,
            mkdir = function(p) return os.execute("mkdir " .. q(p) .. " 2>/dev/null") end,
            rmdir = function(p) return os.execute("rmdir " .. q(p) .. " 2>/dev/null") end,
        }
    end
    local RL = harness.real_lfs
    local T = harness.tmp("delivery")
    os.execute("rm -rf '" .. T .. "'; mkdir -p '" .. T .. "'")
    local DATA_KEY = "quran.koplugin/quran_data"
    local keep = {
        lfs_l = package.loaded["libs/libkoreader-lfs"], lfs_p = package.preload["libs/libkoreader-lfs"],
        ds = package.loaded["datastorage"], arch = package.loaded["ffi/archiver"],
        dev = package.loaded["device"], sq3 = package.loaded["lua-ljsqlite3/init"],
        data = package.loaded[DATA_KEY],
    }
    package.loaded["libs/libkoreader-lfs"] = RL
    package.preload["libs/libkoreader-lfs"] = function() return RL end
    package.loaded["datastorage"] = { getDataDir = function() return T end,
        getSettingsDir = function() return T .. "/settings" end }
    package.loaded[DATA_KEY] = nil
    local QAX = dofile(PLUGIN_DIR .. "/quran_assets.lua")
    local function write(path, text)
        local f = assert(io.open(path, "wb"))
        f:write(text)
        f:close()
    end
    local function read(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local s = f:read("*a")
        f:close()
        return s
    end
    local function why(err) return err and (" (" .. tostring(err) .. ")") or "" end
    -- the stand-in's archive: one "path<TAB>content" a line; a path with
    -- "!fail" in it cannot be extracted (a damaged entry)
    local function archive(path, entries)
        local lines = {}
        for _i, e in ipairs(entries) do lines[#lines + 1] = e[1] .. "\t" .. (e[2] or "") end
        write(path, table.concat(lines, "\n") .. "\n")
    end
    local log = {}
    local Reader = {}
    Reader.__index = Reader
    function Reader.new() return setmetatable({ entries = {} }, Reader) end
    function Reader:open(path)
        local f = io.open(path, "rb")
        if not f then
            self.err = "cannot open"
            return false
        end
        for line in f:lines() do
            local p, c = line:match("^([^\t]*)\t(.*)$")
            if p then
                self.entries[#self.entries + 1] = { path = p, content = c,
                    mode = p:sub(-1) == "/" and "directory" or "file" }
            end
        end
        f:close()
        return true
    end
    function Reader:iterate()
        local i = 0
        return function() i = i + 1 return self.entries[i] end
    end
    function Reader:extractToPath(path, dest)
        log[#log + 1] = path
        if path:find("!fail", 1, true) then
            self.err = "damaged entry"
            return false
        end
        for _i, e in ipairs(self.entries) do
            if e.path == path then
                if e.mode == "directory" then
                    os.execute("mkdir -p '" .. dest .. "'")
                else
                    os.execute("mkdir -p '" .. dest:match("^(.*)/[^/]*$") .. "'")
                    write(dest, e.content)
                end
                return true
            end
        end
        self.err = "no such entry"
        return false
    end
    function Reader.close() end
    local standIn = { Reader = Reader }
    package.loaded["ffi/archiver"] = standIn
    package.loaded["device"] = { screen = {} }      -- a KOReader without Device:unpackArchive

    if type(QAX.unpackArchive) ~= "function" then
        harness.fail("unpack: the unpacking can be reached by the checks (M.unpackArchive)")
    else
        archive(T .. "/a1.arc", { { "pkg/", "" }, { "pkg/a.txt", "AAA" }, { "pkg/b.txt", "BB" } })
        local ok1, err1 = QAX.unpackArchive(T .. "/a1.arc", T .. "/u1", true)
        eq(ok1, true, "unpack: without Device:unpackArchive the plugin unpacks itself" .. why(err1))
        eq(read(T .. "/u1/a.txt") == "AAA" and read(T .. "/u1/b.txt") == "BB", true,
            "unpack: the files land without the archive's root folder")
        eq(read(T .. "/a1.arc"), nil, "unpack: the archive is removed after a good unpacking")
        archive(T .. "/a2.arc", { { "pkg/c.txt", "C" }, { "pkg/!fail", "x" } })
        local ok2, err2 = QAX.unpackArchive(T .. "/a2.arc", T .. "/u2", true)
        eq(ok2 == false and tostring(err2):find("Extracting the archive failed", 1, true) ~= nil
            and tostring(err2):find("damaged entry", 1, true) ~= nil, true,
            "unpack: a damaged archive is said, with the library's reason")
        eq(read(T .. "/a2.arc") ~= nil, true, "unpack: and it is left for the install to remove")
        package.loaded["ffi/archiver"] = {}
        local ok3, err3 = QAX.unpackArchive(T .. "/a2.arc", T .. "/u3", true)
        eq(ok3 == false and tostring(err3):find("no archive support", 1, true) ~= nil, true,
            "unpack: a KOReader without the archive library says so")
        package.loaded["ffi/archiver"] = standIn
        -- a KOReader that has Device:unpackArchive (an older one): it is used
        local called
        package.loaded["device"] = { unpackArchive = function(_self, a, b, c)
            called = { a, b, c }
            return true
        end }
        local n_log = #log
        eq(QAX.unpackArchive(T .. "/a2.arc", T .. "/u4", true), true,
            "unpack: where KOReader has its own unpacking, the plugin uses it")
        eq(called and called[1] == T .. "/a2.arc" and called[2] == T .. "/u4" and called[3] == true, true,
            "unpack: with the archive, the folder and the root to strip")
        eq(#log, n_log, "unpack: and does not unpack itself")
        package.loaded["device"] = { screen = {} }
    end

    if type(QAX.installPackage) ~= "function" then
        harness.fail("install: a package goes in through one routine (M.installPackage)")
    else
        local OD = dofile(PLUGIN_DIR .. "/quran_data.lua")
        local Q = T .. "/data/quran"
        local store = require("luasettings"):open(T .. "/settings/quran_assets.lua")
        local function rec() return (store:readSetting("data") or {}).quran_test end
        local function from(path)     -- a download: a copy of a file of this run
            return function(_entry, dest)
                local s = read(path)
                if not s then return nil, "not there" end
                write(dest, s)
                return true
            end
        end
        local function entry(version, file, size)
            return { name = "quran_test", version = version, filename = "quran_test_v.zip",
                files = { { name = file, size = size } } }
        end
        archive(T .. "/p1.arc", { { "quran_test/test-v1.sqlite", "ONE" } })
        local g0 = OD.generation
        local ok, err = QAX.installPackage("data", entry("1.0", "test-v1.sqlite", 3), Q, from(T .. "/p1.arc"))
        eq(ok, true, "install: a package goes in" .. why(err))
        eq(read(Q .. "/test-v1.sqlite"), "ONE", "install: its file is in its place")
        eq(OD.generation, g0 + 1, "install: and the modules that read the data are told")
        eq(RL.attributes(T .. "/data/.quran-install", "mode"), nil, "install: the folder it was unpacked in is gone")
        local r = rec()
        eq(r and r.version == "1.0" and r.dir == Q and r.files and r.files[1].name == "test-v1.sqlite"
            and r.files[1].size == 3, true, "install: recorded with its version, its folder and its files")
        archive(T .. "/p2.arc", { { "quran_test/test-v2.sqlite", "TWO!" } })
        ok = QAX.installPackage("data", entry("2.0", "test-v2.sqlite", 4), Q, from(T .. "/p2.arc"))
        eq(ok and read(Q .. "/test-v2.sqlite"), "TWO!", "install: an update goes in")
        eq(read(Q .. "/test-v1.sqlite"), nil, "install: the older file the plugin put there is removed")
        write(Q .. "/test-v0.sqlite", "HAND")
        archive(T .. "/p3.arc", { { "quran_test/test-v3.sqlite", "THREE" } })
        ok = QAX.installPackage("data", entry("3.0", "test-v3.sqlite", 5), Q, from(T .. "/p3.arc"))
        eq(ok and read(Q .. "/test-v0.sqlite") == "HAND" and read(Q .. "/test-v2.sqlite") == nil, true,
            "install: a file put there by hand is never removed; the recorded one is")
        write(Q .. "/test-v3.sqlite", "CHANGED BY HAND")
        archive(T .. "/p4.arc", { { "quran_test/test-v4.sqlite", "FOUR" } })
        ok = QAX.installPackage("data", entry("4.0", "test-v4.sqlite", 4), Q, from(T .. "/p4.arc"))
        eq(ok and read(Q .. "/test-v3.sqlite"), "CHANGED BY HAND",
            "install: a recorded file put over by hand since is no longer the plugin's, and stays")
        archive(T .. "/p5.arc", { { "quran_test/test-v4.sqlite", "FOUR, NEW" } })
        ok = QAX.installPackage("data", entry("4.1", "test-v4.sqlite", 9), Q, from(T .. "/p5.arc"))
        eq(ok and read(Q .. "/test-v4.sqlite"), "FOUR, NEW", "install: a file of the same name is replaced")
        eq(RL.attributes(Q .. "/test-v4.sqlite.quran-new", "mode"), nil, "install: no file stays under its passing name")
        -- what fails leaves everything as it was
        archive(T .. "/p6.arc", { { "quran_test/test-v5.sqlite", "SHORT" } })
        ok, err = QAX.installPackage("data", entry("5.0", "test-v5.sqlite", 99), Q, from(T .. "/p6.arc"))
        eq(ok == nil and err, "The package is not whole.\ntest-v5.sqlite",
            "install: a file of another size than its list says is refused")
        eq(read(Q .. "/test-v5.sqlite") == nil and read(Q .. "/test-v4.sqlite") == "FOUR, NEW"
            and rec().version == "4.1", true, "install: and nothing changes, its record neither")
        ok, err = QAX.installPackage("data", entry("5.0", "test-v5.sqlite", 5), Q, from(T .. "/none.arc"))
        eq(ok == nil and err, "not there", "install: a download that fails is said")
        archive(T .. "/p7.arc", { { "quran_test/test-v5.sqlite", "x" }, { "quran_test/!fail", "x" } })
        ok, err = QAX.installPackage("data", entry("5.0", "test-v5.sqlite", 1), Q, from(T .. "/p7.arc"))
        eq(ok == nil and tostring(err):find("Extracting the archive failed", 1, true) ~= nil
            and read(Q .. "/test-v5.sqlite") == nil, true, "install: an archive that does not unpack changes nothing")
        archive(T .. "/p8.arc", { { "quran_test/sub/x.sqlite", "x" } })
        ok, err = QAX.installPackage("data", entry("5.0", "x.sqlite", 1), Q, from(T .. "/p8.arc"))
        eq(ok == nil and err, "The package holds a folder:\nsub", "install: a package with a folder in it is refused")
        eq(RL.attributes(T .. "/data/.quran-install", "mode"), nil, "install: after a failure too, its folder is gone")
        write(T .. "/not-a-folder", "x")
        archive(T .. "/p9.arc", { { "quran_test/test-v5.sqlite", "x" } })
        ok, err = QAX.installPackage("data", entry("5.0", "test-v5.sqlite", 1), T .. "/not-a-folder",
            from(T .. "/p9.arc"))
        eq(ok == nil and tostring(err):find("Cannot write to:", 1, true) == 1, true,
            "install: a place that cannot be written is said")
        -- a dictionary: KOReader's offset cache of its old index goes; the
        -- data modules are not told (KOReader reads dictionaries at its start)
        local Dd = T .. "/data/dict/quran_d"
        os.execute("mkdir -p '" .. Dd .. "'")
        write(Dd .. "/quran_d.idx.oft", "old cache")
        write(Dd .. "/other.idx.oft", "another dictionary's cache")
        archive(T .. "/d1.arc", { { "quran_d/quran_d.ifo", "I" }, { "quran_d/quran_d.idx", "X" } })
        local g1 = OD.generation
        ok = QAX.installPackage("dicts", { name = "quran_d", version = "1.0", filename = "quran_d.zip",
            files = { { name = "quran_d.ifo", size = 1 }, { name = "quran_d.idx", size = 1 } } }, Dd,
            from(T .. "/d1.arc"))
        eq(ok and read(Dd .. "/quran_d.ifo") == "I" and read(Dd .. "/quran_d.idx") == "X", true,
            "install: a dictionary goes in")
        eq(read(Dd .. "/quran_d.idx.oft"), nil, "install: the offset cache of its old index is removed")
        eq(read(Dd .. "/other.idx.oft"), "another dictionary's cache", "install: another dictionary's cache stays")
        eq(OD.generation, g1, "install: a dictionary does not touch the data modules")
        local drec = (store:readSetting("dicts") or {}).quran_d
        eq(drec and drec.dir == Dd and #drec.files == 2, true, "install: recorded under its kind, with its folder")
        local by_hand = read(PLUGIN_DIR .. "/quran_assets.lua")
            :match("\nfunction M%.checkByHand%(browser%).-\nend\n") or ""
        eq(by_hand:find("recordInstall(k.key, it.entry.name, it.entry.version)", 1, true) ~= nil, true,
            "install: a package found to be the current build by hand is recorded without its files (they stay the reader's)")

        -- a package in use is updated: the module reads the new one at its
        -- next query, without a restart (a stand-in for sqlite: a connection
        -- reads the file's text; the real one in the block after the text
        -- database's)
        package.loaded["lua-ljsqlite3/init"] = { open = function(path)
            local conn = { body = read(path), closed = false }
            function conn:prepare()
                if self.closed then error("misuse: object is closed") end
                return { step = function() return { "1" } end, close = function() end }
            end
            function conn:close() self.closed = true end
            return conn
        end }
        local qx = { path = T .. "/plugin" }
        local QCx = dofile(PLUGIN_DIR .. "/quran_connections.lua")
        local function centry(v, size)
            return { name = "quran_connections", version = v, filename = "quran_connections_test.zip",
                files = { { name = "connections-v1.sqlite", size = size } } }
        end
        archive(T .. "/c1.arc", { { "quran_connections/connections-v1.sqlite", "first" } })
        ok = QAX.installPackage("data", centry("1", 5), Q, from(T .. "/c1.arc"))
        local cx1 = QCx.ensureDb(qx)
        eq(ok and cx1 and cx1.body, "first", "in use: the module reads the package")
        archive(T .. "/c2.arc", { { "quran_connections/connections-v1.sqlite", "second" } })
        ok = QAX.installPackage("data", centry("2", 6), Q, from(T .. "/c2.arc"))
        local cx2 = QCx.ensureDb(qx)
        eq(ok and cx2 and cx2.body, "second",
            "in use: updated under the same name, the module reads the new one without a restart")
        eq(cx1 and cx1.closed, true, "in use: the connection to the old one is closed")
        local QMx = dofile(PLUGIN_DIR .. "/quran_masaq.lua")
        eq(QMx.morphConn(qx), nil, "absent: without the morphology package the MASAQ view goes without it")
        archive(T .. "/m1.arc", { { "quran_morphology/morphology-v1.sqlite", "morph" } })
        ok = QAX.installPackage("data", { name = "quran_morphology", version = "1", filename = "m.zip",
            files = { { name = "morphology-v1.sqlite", size = 5 } } }, Q, from(T .. "/m1.arc"))
        local mc = QMx.morphConn(qx)
        eq(ok and mc and mc.body, "morph", "absent: installed, it is found without a restart")
    end
    package.loaded["libs/libkoreader-lfs"] = keep.lfs_l
    package.preload["libs/libkoreader-lfs"] = keep.lfs_p
    package.loaded["datastorage"] = keep.ds
    package.loaded["ffi/archiver"] = keep.arch
    package.loaded["device"] = keep.dev
    package.loaded["lua-ljsqlite3/init"] = keep.sq3
    package.loaded[DATA_KEY] = keep.data
    os.execute("rm -rf '" .. T .. "'")
end

-- The two lists are asked apart: one that does not load leaves the other
-- (the package list failed, and the check did not ask for the book list).
-- A settings folder of its own (the kept lists stay as they were) and a
-- file system with nothing on it.
do
    local keep = { fetch = QAS.fetchJSON, inv = QAS.bookInventory, rp = UIM.forceRePaint,
        nm = package.loaded["ui/network/manager"], tr = package.loaded["ui/trapper"],
        bd = package.loaded["ui/widget/buttondialog"], im = package.loaded["ui/widget/infomessage"],
        ds = package.loaded["datastorage"], lfs = package.loaded["libs/libkoreader-lfs"], lists = {} }
    local LIST_FIELDS = { "_manifest", "_manifest_at", "_manifest_tried", "_catalog", "_catalog_at",
        "_catalog_tried", "_content_updates" }
    for _i, k in ipairs(LIST_FIELDS) do keep.lists[k] = QAS[k] end
    local settings_dir = harness.tmp("lists-settings")
    package.loaded["datastorage"] = { getDataDir = function() return settings_dir .. "/data" end,
        getSettingsDir = function() return settings_dir end }
    package.loaded["libs/libkoreader-lfs"] = { attributes = function() return nil end,
        dir = function() return function() return nil end end }
    package.loaded["ui/network/manager"] = { runWhenConnected = function(_, cb) cb() end,
        isConnected = function() return true end }
    package.loaded["ui/trapper"] = { wrap = function(_, fn) return fn() end }
    package.loaded["ui/widget/buttondialog"] = { new = function(_, o) return o end }
    package.loaded["ui/widget/infomessage"] = { new = function(_, o) return o end }
    UIM.forceRePaint = function() end
    QAS.bookInventory = function() return {} end
    local asked, answer = {}, {}
    QAS.fetchJSON = function(url)
        local name = url:match("[^/]+$")
        asked[#asked + 1] = name
        local a = answer[name]
        if a.err then return nil, a.err end
        return a.data
    end
    local function ask(what, fn, dicts, catalog)
        asked, answer = {}, { ["dicts.json"] = dicts, ["catalog.json"] = catalog }
        _shown = nil
        local ok, err = pcall(fn, { quran = { path = PLUGIN_DIR } })
        if not ok then harness.fail(what .. ": raised " .. tostring(err)) end
        return _shown or {}
    end
    local CAT, MAN = { variants = {} }, { dicts = {}, data = {}, translations = {} }
    local NO_NET = QAS.netError("connection refused")
    QAS.forgetLists()
    local w = ask("lists", QAS.checkForUpdates, { err = NO_NET }, { data = CAT })
    eq(table.concat(asked, ","), "dicts.json,catalog.json",
        "lists: the book list is asked when the package list did not load")
    eq(QAS._catalog, CAT, "lists: and kept")
    eq((w.title or ""):find("The package list did not load.\nNo connection to the server.", 1, true) ~= nil
        and (w.title or ""):find("Books: none in your books folder.", 1, true) ~= nil, true,
        "lists: the window says which list did not load, and what the other one says")
    for line in ((w.title or "") .. "\n"):gmatch("(.-)\n") do
        eq(#line <= 41, true, "lists: a line keeps its line in the window (" .. #line .. ": " .. line .. ")")
    end
    QAS.forgetLists()
    w = ask("lists", QAS.checkForUpdates, { data = MAN }, { err = NO_NET })
    eq(QAS._manifest == MAN and (w.title or ""):find("Dictionaries and data: none installed.", 1, true) ~= nil, true,
        "lists: a package list that loads is used when the book list does not")
    w = ask("lists", QAS.checkForUpdates, { err = QAS.CANCELLED }, { data = CAT })
    eq(table.concat(asked, ",") .. "|" .. tostring(w.text), "dicts.json|Stopped.",
        "lists: the reader's stop ends both, and says so")
    w = ask("lists", QAS.checkForUpdates, { err = NO_NET }, { err = NO_NET })
    eq((w.text or ""):find("Could not fetch the catalog:", 1, true), 1, "lists: when neither loads, a note says so")
    QAS.forgetLists()
    local CAT2, MAN2 = { variants = { { filename = "x.epub" } } }, { dicts = {} }
    w = ask("refresh", QAS.refreshLists, { err = NO_NET }, { data = CAT2 })
    eq(QAS._catalog, CAT2, "refresh: the book list is renewed when the package list does not load")
    eq(w.text, "The package list did not load:\n" .. NO_NET, "refresh: the note says which list did not load")
    for line in ((w.text or "") .. "\n"):gmatch("(.-)\n") do
        eq(#line <= 31, true, "refresh: a line keeps its line in a notice (" .. #line .. ": " .. line .. ")")
    end
    w = ask("refresh", QAS.refreshLists, { data = MAN2 }, { err = NO_NET })
    eq(QAS._manifest == MAN2 and w.text == "The book list did not load:\n" .. NO_NET, true,
        "refresh: and the other way round")
    w = ask("refresh", QAS.refreshLists, { data = MAN }, { data = CAT })
    eq(w.text, "Catalogs refreshed.", "refresh: both loaded")
    QAS.fetchJSON, QAS.bookInventory, UIM.forceRePaint = keep.fetch, keep.inv, keep.rp
    for _i, k in ipairs(LIST_FIELDS) do QAS[k] = keep.lists[k] end
    package.loaded["ui/network/manager"], package.loaded["ui/trapper"] = keep.nm, keep.tr
    package.loaded["ui/widget/buttondialog"], package.loaded["ui/widget/infomessage"] = keep.bd, keep.im
    package.loaded["datastorage"], package.loaded["libs/libkoreader-lfs"] = keep.ds, keep.lfs
end

-- The English Al-Mukhtasar is off for a reader who never saved a roster,
-- until its text is whole (the owner, 2026-12-08); a saved roster stays as
-- it is. Read, never stored, until the reader changes a row.
do
    local QTm = dofile(PLUGIN_DIR .. "/quran_text.lua")
    local function settings(saved)
        local s = { _d = { translations_off = saved } }
        function s:readSetting(k) return self._d[k] end
        function s:saveSetting(k, v) self._d[k] = v end
        function s.flush() end
        return s
    end
    local all = { { trans_id = "en-sahih", name = "Saheeh International" },
        { trans_id = "en-mukhtasar", name = "Al-Mukhtasar (tafsir)" },
        { trans_id = "en-khattab", name = "Dr. Mustafa Khattab (The Clear Quran)" } }
    if type(QTm.translationsOff) ~= "function" then
        harness.fail("mukhtasar: the roster has a default (quran_text.translationsOff)")
    else
        local off = QTm.translationsOff(nil)
        local n = 0
        for _k in pairs(off) do n = n + 1 end
        eq(off["en-mukhtasar"] == true and n == 1, true, "mukhtasar: off by default, and nothing else")
        off["en-sahih"] = true
        eq(QTm.translationsOff(settings(nil))["en-sahih"], nil, "mukhtasar: the default is handed out as a copy")
        eq(next(QTm.translationsOff(settings({}))), nil, "mukhtasar: a saved roster stays as it is (here: all on)")
        local saved = { ["en-sahih"] = true }
        eq(QTm.translationsOff(settings(saved)), saved, "mukhtasar: a reader's saved set is theirs")
        local shown = QTm.applyRoster(all, QTm.translationsOff(settings(nil)), nil)
        eq(#shown == 2 and shown[1].trans_id == "en-sahih" and shown[2].trans_id == "en-khattab", true,
            "mukhtasar: the reading windows go without it")
    end
    -- the settings screen shows it off and stores nothing until a row changes
    local QM7 = assert(loadstring("local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("function Quran:_translationMenuItems()", "--- Fetch one dictionary definition headlessly")
        .. "\nreturn Quran"))()
    QTm.ensureDb = function() return {} end
    QTm.allTranslationsMerged = function() return all end
    local st = settings(nil)
    local items = QM7._translationMenuItems({ settings = st, _textModule = function() return QTm end })
    local function row(name)
        for _i, it in ipairs(items) do
            if it.text == name then return it end
        end
    end
    eq(row("Al-Mukhtasar (tafsir)").checked_func(), false, "mukhtasar: the settings screen shows it off")
    eq(row("Saheeh International").checked_func(), true, "mukhtasar: and the others on")
    eq(st._d.translations_off, nil, "mukhtasar: showing it stores nothing")
    row("Al-Mukhtasar (tafsir)").callback()
    eq(row("Al-Mukhtasar (tafsir)").checked_func() and next(st._d.translations_off) == nil, true,
        "mukhtasar: a reader who turns it on has it on, saved as theirs")
    row("Saheeh International").callback()
    eq(st._d.translations_off["en-sahih"] == true and row("Al-Mukhtasar (tafsir)").checked_func(), true,
        "mukhtasar: and it stays on when they change another row")
    local sorted
    local keep_sw = package.loaded["ui/widget/sortwidget"]
    package.loaded["ui/widget/sortwidget"] = { new = function(_, spec)
        sorted = spec
        return spec
    end }
    QM7._showTranslationOrder({ settings = settings(nil), _textModule = function() return QTm end }, all)
    package.loaded["ui/widget/sortwidget"] = keep_sw
    local names = {}
    for _i, it in ipairs(sorted and sorted.item_table or {}) do names[#names + 1] = it.text end
    eq(table.concat(names, "|"), "Saheeh International|Dr. Mustafa Khattab (The Clear Quran)",
        "mukhtasar: the order screen lists the translations that are on")
end

-- D-R3-6 plumbing: a screen can opt into two-line rows; navigateBack
-- restores the previous screen's mode from the nav frame
do
QB.show(bq, QA, function(b)
    local was = b.menu.single_line
    b:navigateForward("ML", {}, nil, { multiline = true })
    eq(b.menu.single_line, false, "browser: multiline screen unsets single_line")
    eq(b.menu.items_max_lines, 2,
        "browser: multiline screen gets 2-line items (the mechanism that wraps)")
    b:navigateBack()
    eq(b.menu.single_line, was, "browser: back restores the single-line mode")
    eq(b.menu.items_max_lines, nil, "browser: back clears items_max_lines")
end)
end

-- F30: back/↑ restore the parent screen's scroll offset — the nav frame
-- captures the first visible row at push time and navigateBack hands it
-- to switchItemTable (itemnumber-based, so it survives perpage changes)
do
QB.show(bq, QA, function(b)
    b.menu._first_visible = 41  -- parent list scrolled deep
    b:navigateForward("Child", { { text = "x" } })
    eq(b.nav_stack[#b.nav_stack].first_visible, 41,
        "f30: nav frame captures the parent's first visible row")
    b.menu._first_visible = 1   -- child sits at page 1 (the old bug source)
    b:navigateBack()
    local last = b.menu.switch_log[#b.menu.switch_log]
    eq(last.focus, 41, "f30: back lands on the page holding the saved row")
    -- root frame pushed by show() carries a position too: pop to root
    -- must not regress to a nil focus (falls back to 1, never -1-keeps-child)
    b.menu._first_visible = 7
    b:navigateForward("Child2", { { text = "y" } })
    eq(b.nav_stack[#b.nav_stack].first_visible, 7,
        "f30: every push records its own offset")
    b:navigateBack()
    eq(b.menu.switch_log[#b.menu.switch_log].focus, 7,
        "f30: second back restores the second saved offset")
end)
end

-- ND-5: closed lists cycle — the browser re-enables the ‹ › chevrons at
-- list ends (their onPrev/onNextPage callbacks already wrap; stock Menu
-- dims them while swipes wrap, which read as broken buttons)
do
QB.show(bq, QA, function(b)
    b.menu.page, b.menu.page_num = 1, 5
    b.menu:updatePageInfo()
    eq(b.menu.page_info_left_chev.enabled, true,
        "nd5: ‹ stays enabled on page 1 of a multi-page list")
    eq(b.menu.page_info_right_chev.enabled, true, "nd5: › enabled mid-list")
    b.menu.page = 5
    b.menu:updatePageInfo()
    eq(b.menu.page_info_right_chev.enabled, true,
        "nd5: › stays enabled on the last page")
    b.menu.page, b.menu.page_num = 1, 1
    b.menu:updatePageInfo()
    eq(b.menu.page_info_left_chev.enabled, false,
        "nd5: single-page list keeps the stock dimming")
    -- ND-11: items-per-page derives from screen height (stub: 1200px,
    -- identity scale -> 1200/48 = 25, capped at 22), no fixed 14
    eq(b.menu.items_per_page, 22,
        "nd11: per-page derived from screen height (capped)")
    -- ND-18: the bottom-left ↑ is inset inboard off the curved corner
    eq(b.menu.return_button[1].width, 18,
        "nd18: return arrow inset off the corner")
end)
end

-- D-R3-19: bookless root (FileManager entry) — the position row
-- becomes the preferred-book opener; every go-to routes through the
-- seam with Hafs targets; the rest of the root works bookless
do
    local opened
    local bqless = {
        _is_quran_book = nil,
        ui = { dictionary = { enabled_dict_names = {} } },
        surahName = function(_, s) return "Surah" .. s end,
        surahNameArabic = function(_, s) return "AR" .. s end,
        juzBoundary = function(_, j) return (j <= 30) and 2 or nil, 100 + j end,
        bookAyahCount = function() return 20 end,
        _warshToHafs = function(_, _s, a) return a end,
        _hafsToWarsh = function(_, _s, a) return a end,
        openBookAt = function(_, s, a)
            opened = tostring(s) .. ":" .. tostring(a)
        end,
    }
    QB.show(bqless, QA)
    local rt = _shown.item_table
    eq(#rt, 8, "bookless: root keeps its 8 rows without a book")
    eq(rt[1].text, "Open Quran book", "bookless: position row becomes the opener")
    rt[1].callback()
    eq(opened, "nil:nil", "bookless: opener runs the seam bare")
    QB.show(bqless, QA)
    _shown.item_table[3].callback()      -- Surahs
    _shown.item_table[10].callback()     -- surah 10 hub
    _shown.item_table[1].callback()      -- Go to surah
    eq(opened, "10:1", "bookless: hub Go-to routes through the seam")
    QB.show(bqless, QA)
    _shown.item_table[4].callback()      -- Juz
    _shown.item_table[1].callback()      -- Juz 1 (stub boundary 2:101)
    eq(opened, "2:101", "bookless: juz jump rides the static boundary table")
end

-- Content-first resource browsing (D-R2-2 → D-R3-7a): per-corpus
-- root rows + drill-down flow
do
QB.show(bq, QA)
local root_t = _shown.item_table
local taf_row, irab_row, res_leftover
for _i, it in ipairs(root_t) do
    if it.text == "Resources" then res_leftover = it end
end
eq(res_leftover, nil, "root-ia: no Resources dump row (D-R3-7a)")
-- R4 typed groups: the corpus rows live inside Reading / Language
root_t[7].callback()  -- Reading group
for _i, it in ipairs(_shown.item_table) do
    if it.text == "Tafsirs" then taf_row = it end
end
eq(taf_row ~= nil, true, "root-ia: Tafsirs row in the Reading group")
eq(taf_row.mandatory, "1", "root-ia: Tafsirs row counts installed tafsirs")
root_t[5].callback()  -- Language & roots group
for _i, it in ipairs(_shown.item_table) do
    if it.text == "I'rab" then irab_row = it end
end
eq(irab_row ~= nil, true, "root-ia: I'rab row in the Language group")
bq._dictAyahItems = function(_, name)
    if name == "Tafsir al-Muyassar (المیسر)" then
        return { { surah = 2, a1 = 6, a2 = 7 }, { surah = 2, a1 = 8, a2 = 8 },
                 { surah = 3, a1 = 1, a2 = 4 } },
               { [2] = 2, [3] = 1 }
    end
    return nil
end
local res_opened = {}
bq.canReaderTafsir = function() return false end
bq.openTafsirReader = function(_, s2, a2, o2)
    table.insert(res_opened, s2 .. ":" .. a2 .. ":" .. tostring(o2.dict))
    return true
end
taf_row.callback()  -- single tafsir → straight into its surah list
eq(_shown.item_table[1].text, "2. Surah2",
    "root-ia: single tafsir goes straight to surahs-with-entries")
eq(_shown.item_table[1].mandatory, "2", "resources: per-surah entry count")
eq(#_shown.item_table, 2, "resources: only covered surahs listed")
_shown.item_table[1].callback()  -- surah 2 entries
eq(_shown.item_table[1].text, "2:6–7", "resources: group row shows covered range")
eq(_shown.item_table[2].text, "2:8", "resources: single-ayah row")
_shown.item_table[1].callback()  -- open the entry
eq(res_opened[1], "2:6:Tafsir al-Muyassar (المیسر)",
    "resources: entry opens the Reader at the group start with its dict")
-- two tafsirs: the root row counts them and opens a picker list
bq.ui.dictionary.enabled_dict_names = {
    "Tafsir al-Muyassar (المیسر)", "Tafsir Ibn Kathir (English)",
    "Quran I'rab",
}
QB.show(bq, QA)
_shown.item_table[7].callback()  -- Reading group
for _i, it in ipairs(_shown.item_table) do
    if it.text == "Tafsirs" then taf_row = it end
end
eq(taf_row.mandatory, "2", "root-ia: Tafsirs counts both installed tafsirs")
taf_row.callback()
eq(#_shown.item_table, 2, "root-ia: multi-tafsir row opens the picker list")
eq(_shown.item_table[2].text, "Tafsir Ibn Kathir (English)",
    "root-ia: picker lists each tafsir")
bq.ui.dictionary.enabled_dict_names = {
    "Tafsir al-Muyassar (المیسر)", "Quran I'rab",
}
bq._dictAyahItems = nil
bq.openTafsirReader = nil
bq.canReaderTafsir = nil
end

-- D-R2-7: browser page-swipes follow the plugin paging policy
do
QB.show(bq, QA)
local inv = false
bq._readerModule = function()
    return { pagingInverted = function() return inv end }
end
_shown:onSwipe(nil, { direction = "west" })
eq(_shown.swipe_log[1], "west", "browser-paging: standard swipe passes through")
inv = true
_shown:onSwipe(nil, { direction = "west" })
eq(_shown.swipe_log[2], "east",
    "browser-paging: inverted policy flips horizontal page swipes")
_shown:onSwipe(nil, { direction = "south" })
eq(_shown.swipe_log[3], "south", "browser-paging: vertical swipes untouched")
bq._readerModule = nil
end

-- R3-F21 (was D-R2-7b): the browser hamburger is a settings-led
-- context menu; paging direction is ONE row that opens the submenu
do
QB.show(bq, QA)
eq(_shown.title_bar_left_icon, "appbar.menu",
    "browser-hamburger: left icon requested on the Menu title bar")
local ham_shown = false
bq._readerModule = function()
    return {
        showPagingMenu = function() ham_shown = true end,
        pagingModeLabel = function() return "match book" end,
    }
end
bq.showSettingsMenu = function() end
package.preload["ui/widget/buttondialog"] =
    package.preload["ui/widget/buttondialog"] or function()
        return { new = function(_, o) return o end }
    end
local root_menu = _shown
root_menu.onLeftButtonTap()
local ctx = _shown
eq(ctx ~= root_menu, true, "r3-f21: tap opens a context menu, not paging")
eq(ctx.buttons[1][1].text, "Quran settings",
    "r3-f21: settings row leads the hamburger")
eq(ctx.buttons[2][1].text:find("Paging direction", 1, true), 1,
    "r3-f21: paging direction is one labeled row")
eq(ham_shown, false, "r3-f21: the paging menu is not the hamburger itself")
ctx.buttons[2][1].callback()
eq(ham_shown, true, "r3-f21: the paging row opens the paging quick menu")
bq._readerModule = nil
bq.showSettingsMenu = nil
end

-- _displayedRange / _ayahNavTarget: tafsir group navigation (extracted live)
local gchunk = "local Quran = {}\n"
    .. extract("--- Read the group-range comment",
               "--- Build the custom button layout")
    .. "\nreturn Quran\n"
local G = assert(loadstring(gchunk))()
local gq = {
    _displayedRange = G._displayedRange,
    _ayahNavTarget = G._ayahNavTarget,
    _ayahCounts = function()
        return { [1] = 7, [2] = 286, [3] = 200, [113] = 5, [114] = 6 }
    end,
}
local function popup(surah, ayah, def)
    return {
        _quran_surah = surah, _quran_ayah = ayah,
        results = { { definition = "unrelated" }, { definition = def } },
        dict_index = 2,
    }
end

local rs, r1, r2 = gq:_displayedRange(popup(2, 5, "<!-- range:2:1-29 -->\n<p>tafsir</p>"))
eq(rs, 2, "range: surah parsed")
eq(r1, 1, "range: start parsed")
eq(r2, 29, "range: end parsed")
eq(gq:_displayedRange(popup(2, 5, "<p>no comment</p>")), nil, "range: absent -> nil")

local s, a = gq:_ayahNavTarget(popup(2, 5, "<!-- range:2:1-29 -->x"), 1)
eq(s .. ":" .. a, "2:30", "groupnav: next skips past group end")
s, a = gq:_ayahNavTarget(popup(2, 29, "<!-- range:2:1-29 -->x"), 1)
eq(s .. ":" .. a, "2:30", "groupnav: next from group's last ayah")
s, a = gq:_ayahNavTarget(popup(2, 5, "<!-- range:2:1-29 -->x"), -1)
eq(s .. ":" .. a, "1:7", "groupnav: prev skips before group start (surah rollover)")
s, a = gq:_ayahNavTarget(popup(2, 30, "<!-- range:2:30-30 -->x"), -1)
eq(s .. ":" .. a, "2:29", "groupnav: degenerate range steps single ayah")
s, a = gq:_ayahNavTarget(popup(2, 5, "<p>plain dict</p>"), 1)
eq(s .. ":" .. a, "2:6", "groupnav: no comment -> single-ayah step")
s, a = gq:_ayahNavTarget(popup(2, 5, "<!-- range:3:1-29 -->x"), 1)
eq(s .. ":" .. a, "2:6", "groupnav: range from another surah ignored")
s, a = gq:_ayahNavTarget(popup(2, 280, "<!-- range:2:280-286 -->x"), 1)
eq(s .. ":" .. a, "3:1", "groupnav: group reaching surah end rolls to next surah")
eq(gq:_ayahNavTarget(popup(114, 6, "<!-- range:114:6-6 -->x"), 1), nil,
    "groupnav: nil past end of mushaf")
eq(gq:_ayahNavTarget(popup(1, 1, "<!-- range:1:1-1 -->x"), -1), nil,
    "groupnav: nil before start of mushaf")

-- _firstAyahWithEntry: ONE batched sdcv probe finds the displayed dict's
-- next covered ayah (the popup/Reader gap-skip that stops the silent
-- dictionary switch on sparse tafsirs)
local probe_words, probe_dicts
local pq = {
    _hafsCounts = function()
        return { [1] = 7, [2] = 286, [113] = 5, [114] = 6 }
    end,
    _ayahDictKeys = function(_, s, a) return { "K" .. s .. ":" .. a } end,
    _firstAyahWithEntry = G._firstAyahWithEntry,
    ui = { dictionary = { rawSdcv = function(_, words, dicts)
        probe_words, probe_dicts = words, dicts
        local out = {}
        for i, w in ipairs(words) do
            out[i] = (w == "K2:9" or w == "K2:3") and { { definition = "D" } } or {}
        end
        return false, out
    end } },
}
local fs, fa = pq:_firstAyahWithEntry("Tazkirul Quran", 2, 6, 1, 10)
eq(fs .. ":" .. fa, "2:9", "gapskip: forward probe finds the next covered ayah")
eq(probe_dicts[1], "Tazkirul Quran", "gapskip: probe filtered to the displayed dict")
eq(#probe_words, 10, "gapskip: one batched call over the whole walk")
fs, fa = pq:_firstAyahWithEntry("Tazkirul Quran", 2, 6, -1, 10)
eq(fs .. ":" .. fa, "2:3", "gapskip: backward probe")
pq.ui.dictionary.rawSdcv = function(_, words)
    local out = {}
    for i, w in ipairs(words) do
        out[i] = (w == "K114:1") and { { definition = "D" } } or {}
    end
    return false, out
end
fs, fa = pq:_firstAyahWithEntry("T", 113, 4, 1, 10)
eq(fs .. ":" .. fa, "114:1", "gapskip: the walk rolls into the next surah")
pq.ui.dictionary.rawSdcv = function(_, words)
    local out = {}
    for i = 1, #words do out[i] = {} end
    return false, out
end
eq(pq:_firstAyahWithEntry("T", 2, 6, 1, 5), nil,
    "gapskip: nothing covered within the walk -> nil (caller keeps plain step)")
pq.ui.dictionary.rawSdcv = function() return true, nil end
eq(pq:_firstAyahWithEntry("T", 2, 6, 1, 5), nil, "gapskip: cancelled -> nil")

-- (Header auto-margin tests removed 2026-07-21 with the feature — it
-- forced a full re-render every open; margins are KOReader's own concern.)

-- spliceDictOrder (D-R2-4 dict-order slice): pure splice, extracted live
do
local schunk = extract(
        "local function spliceDictOrder(enabled, reordered, is_quran)",
        "--- Plugin-side popup dictionary ordering")
    .. "\nreturn spliceDictOrder\n"
local splice = assert(loadstring(schunk))()
local function is_q(name) return name:find("Q") ~= nil end
eq(table.concat(splice(
    { "Qa", "gnu", "Qb", "webster", "Qc" }, { "Qc", "Qa", "Qb" }, is_q), ","),
    "Qc,gnu,Qa,webster,Qb",
    "dict-order: quran subset spliced, others keep their positions")
eq(table.concat(splice({ "gnu", "webster" }, {}, is_q), ","),
    "gnu,webster", "dict-order: no quran dicts -> unchanged")
end

-- _divertAyahAction (D-R2-4a v2): action dispatch AFTER the popup
-- path's own surah/ayah resolution (v1 resolved independently at the
-- onLookupWord patch and could act on a STALE selection stash — opened
-- surah 83 instead of 80, then stopped diverting once the stash was
-- consumed; owner report 2026-07-16)
do
local dchunk = "local Quran = {}\n"
    .. extract("function Quran:_divertAyahAction",
               "--- Open a FRESH ayah-keyed dictionary popup")
    .. "\nreturn Quran\n"
local DV = assert(loadstring(dchunk))()
UIM.nextTick = function(_, fn) fn() end
local dv_log, dv_action, dv_can, dv_ayah_row, dv_cleared, dv_ap
local dvq
local function dv_reset(action)
    dv_log, dv_cleared = {}, 0
    dv_action = action
    dv_ap = true
    dvq = {
        _divertAyahAction = DV._divertAyahAction,
        settings = { readSetting = function(_, _k, d) return dv_action or d end },
        canReaderTafsir = function() return dv_can end,
        _installedTafsirs = function() return dv_can and { "T" } or {} end,
        openTafsirReader = function(_, s, a, o)
            table.insert(dv_log, "tafsir:" .. s .. ":" .. a .. ":" .. tostring(o.explore))
            return true
        end,
        openBrowserAtAyah = function(_, s, a)
            table.insert(dv_log, "uap:" .. s .. ":" .. a)
        end,
        _actionsModule = function() return { showBrowser = function() end } end,
        _ayahPopupModule = function()
            return dv_ap and { show = function(_q, s, a)
                table.insert(dv_log, "card:" .. s .. ":" .. a)
                return true
            end } or nil
        end,
        _textModule = function()
            return {
                ensureDb = function() return {} end,
                ayah = function() return dv_ayah_row end,
            }
        end,
        _readerModule = function()
            return { showAyah = function(_q, s, a, _o)
                table.insert(dv_log, "ayah:" .. s .. ":" .. a)
                return true
            end }
        end,
        ui = { highlight = { clear = function() dv_cleared = dv_cleared + 1 end } },
    }
end
dv_reset(nil)  -- default action = ayah card (D-R2-9)
eq(dvq:_divertAyahAction(80, 5), true, "divert2: DEFAULT diverts to the ayah card")
eq(dv_log[1], "card:80:5", "divert2: card receives the resolved ayah")
dv_reset("popup")
eq(dvq:_divertAyahAction(80, 5), nil, "divert2: explicit popup action -> no divert")
dv_reset("card"); dv_ap = false
eq(dvq:_divertAyahAction(80, 5), nil, "divert2: card unavailable -> popup fallback")
dv_reset("tafsir"); dv_can = true
eq(dvq:_divertAyahAction(80, 5), true, "divert2: tafsir action diverts")
eq(dv_log[1], "tafsir:80:5:true",
    "divert2: EXACT resolved surah/ayah + explore flag (no re-derivation)")
eq(dv_cleared, 1, "divert2: selection highlight cleared")
dv_reset("tafsir"); dv_can = false
eq(dvq:_divertAyahAction(80, 5), nil, "divert2: no Reader path -> popup fallback")
eq(#dv_log, 0, "divert2: nothing opened on fallback")
eq(dv_cleared, 0, "divert2: highlight untouched on fallback")
dv_reset("ayah_page")
eq(dvq:_divertAyahAction(80, 5), true, "divert2: ayah page action")
eq(dv_log[1], "uap:80:5", "divert2: browser lands on the resolved ayah")
dv_reset("translation"); dv_ayah_row = {}
eq(dvq:_divertAyahAction(80, 5), true, "divert2: translation action")
eq(dv_log[1], "ayah:80:5", "divert2: Reader shows the resolved ayah")
dv_reset("translation"); dv_ayah_row = nil
eq(dvq:_divertAyahAction(80, 5), nil,
    "divert2: ayah missing from the text package -> popup fallback")
end

-- divert caller: the preload lookup's "Searching dictionary for" toast
-- must be dismissed the moment the divert arms the popup swallow — on
-- slow devices its 0.5 s show_delay elapsed mid-search and it painted
-- over the ayah card (owner repro 2026-07-18). Source pin: the dismiss
-- sits INSIDE the divert branch, right after the arm (since 2026-12-09
-- the arm is a flag of this lookup alone: lookupFlag).
do
local dt_branch = extract("if self:_divertAyahAction(surah, ayah) then",
                          "local candidates = {}")
local dt_arm = dt_branch:find("_quran_suppress_next = lookupFlag(", 1, true)
local dt_dismiss = dt_branch:find("dismissLookupInfo()", 1, true)
eq(dt_arm ~= nil and dt_dismiss ~= nil and dt_dismiss > dt_arm, true,
    "divert-toast: lookup toast dismissed inside the divert branch")
end

-- plugin-taps-fixes (2026-12-09): the plugin takes only its own presses.
-- The two hooks, the lookup patch and the popup layout patch run here,
-- extracted live, against a fake reader and a fake KOReader lookup that
-- runs every lookup in a coroutine of its own (as Trapper:wrap does).
-- The HTML a hold hands over is what KOReader's engine wrote for a held
-- number in real books (getHTMLFromXPointers from the root, 2026-12-09):
-- v0.10.0, the July test build and the books of November. On the code
-- before: a lookup that ended without a window left its flag for the
-- next one (a window swallowed, an old popup updated in place), the
-- notes of an earlier hold served a later lookup, and any held number
-- was an ayah (a note's "255", a header's count, "1984" in a novel).
do (function()
    local DOCF = '<body><DocFragment StyleSheet="OEBPS/styles/base.css" id="_doc_fragment_3" dir="rtl" lang="ar" Source="OEBPS/chapter-2.xhtml"><body>'
    local NOTES = '<body><DocFragment StyleSheet="OEBPS/styles/base.css" id="_doc_fragment_116" Source="OEBPS/endnotes.xhtml"><body>'
    local FIN = '</body></DocFragment></body>'
    local WJ = "\226\129\160"  -- U+2060 word joiner
    local MARKS = {
        { "v0.10.0, a plain span in an ayah block", "٢٥٥",
          DOCF .. '<p class="ayah-text bilin " id="_doc_fragment_3_ ayah-2-255"><inlineBox><span class="ayah-number">٢٥٥</span></inlineBox></p>' .. FIN },
        { "v0.10.0, flowing, the span carries the id", "٢٥٥",
          DOCF .. '<div class="surah-text"><inlineBox><span class="ayah-number" id="_doc_fragment_3_ ayah-2-255">٢٥٥</span></inlineBox></div>' .. FIN },
        { "v0.10.0, word by word", "٢٥٥",
          DOCF .. '<div class="wbw-ayah" id="_doc_fragment_3_ ayah-2-255"><inlineBox><span class="wbw-word wbw-marker "><span class="wbw-arabic"><tabularBox T="MissingChildCell"><inlineBox><span class="ayah-number">٢٥٥</span></inlineBox></tabularBox></span></span></inlineBox></div>' .. FIN },
        { "inside a.ayah-noteref (v0.10.0 interactive, the July build)", "٢٥٥",
          DOCF .. '<div class="surah-text"><a class="ayah-noteref" epub:type="noteref" href="#_doc_fragment_116_ trans-2-255"><inlineBox><span class="ayah-number" id="_doc_fragment_3_ ayah-2-255">٢٥٥</span></inlineBox></a></div>' .. FIN },
        { "inside a.ayah-mark-link (November)", "٢٥٥",
          DOCF .. '<p class="ayah-text standalone " id="_doc_fragment_3_ ayah-2-255"><span class="ayah-mark-box"><a class="ayah-mark-link" href="#_doc_fragment_3_ ayah-2-255"><inlineBox><span class="ayah-number">٢٥٥</span></inlineBox></a></span></p>' .. FIN },
        { "inside a.ayah-mark-link, flowing (November)", "٢٥٥",
          DOCF .. '<div class="surah-text"><span class="ayah-mark-box"><a class="ayah-mark-link" href="#_doc_fragment_3_ ayah-2-255"><inlineBox><span class="ayah-number" id="_doc_fragment_3_ ayah-2-255">٢٥٥</span></inlineBox></a></span></div>' .. FIN },
        -- written by the engine's rules (not captured): a hold that also
        -- takes the word before the mark, joined to it by a word joiner
        { "a hold that takes the word before the mark too", "ٱلۡعَظِيمُ" .. WJ .. "٢٥٥",
          DOCF .. '<div class="surah-text">ٱلۡعَظِيمُ' .. WJ .. '<span class="ayah-mark-box"><a class="ayah-mark-link" href="#_doc_fragment_3_ ayah-2-255"><inlineBox><span class="ayah-number" id="_doc_fragment_3_ ayah-2-255">٢٥٥</span></inlineBox></a></span></div>' .. FIN },
    }
    local NOT_AYAH = {
        { "a note's number", NOTES .. '<aside epub:type="footnote" id="_doc_fragment_116_ fn-196041"><p class="endnote" dir="ltr">255</p></aside>' .. FIN },
        { "a note's reference", NOTES .. '<aside epub:type="footnote" id="_doc_fragment_116_ trans-2-255"><p class="endnote" dir="ltr"><span class="ayah-ref">255</span></p></aside>' .. FIN },
        { "a translation's reference", DOCF .. '<p class="translation" lang="en" dir="ltr"><span class="ayah-ref">255</span></p>' .. FIN },
        { "the page list", DOCF .. '<nav epub:type="page-list" hidden="hidden"><ol><li><a href="#_doc_fragment_14_ page255">255</a></li></ol></nav>' .. FIN },
    }
    local HEADER_TABLE = DOCF .. '<table class="surah-header" role="presentation"><tr><td class="header-info"><span class="header-num plain-num ">٢٨٦</span></td></tr></table>' .. FIN
    local HEADER_FRAME = DOCF .. '<div class="surah-frame" id="_doc_fragment_3_ surah-2"><tabularBox T="MissingChildRow"><span class="header-info"><span class="header-num plain-num ">٢٨٦</span></span></tabularBox></div>' .. FIN
    local WORD = DOCF .. '<p class="ayah-text standalone " id="_doc_fragment_3_ ayah-2-255">ٱللَّهُ</p>' .. FIN

    -- the pure reader of the held element
    local QMT = dofile(PLUGIN_DIR .. "/quran_marker.lua")
    local function kindOf(html)
        if QMT.heldNumberKind then return QMT.heldNumberKind(html) end
    end
    for _, m in ipairs(MARKS) do
        eq(kindOf(m[3]), "ayah", "taps: the element reads as an ayah's mark: " .. m[1])
    end
    for _, s in ipairs(NOT_AYAH) do
        eq(kindOf(s[2]) or "none", "none", "taps: the element reads as no mark: " .. s[1])
    end
    local hk_kind, hk_surah = kindOf(HEADER_FRAME)
    eq(tostring(hk_kind) .. " " .. tostring(hk_surah), "header 2", "taps: a header's number cell, named by the header's surah-N id")
    eq(kindOf(HEADER_TABLE), "header", "taps: a header's number cell in the table form")
    eq(kindOf(DOCF .. '<p class="ayah-text">' .. FIN), nil, "taps: a selection without digits reads as nothing")

    -- the hooks and the patches, live, against a fake KOReader
    local hk = "local _ = function(s) return s end\n"
        .. "local logger = { dbg = function() end, info = function() end, warn = function() end }\n"
        .. "local DictQuickLookup, UIManager = ...\n"
        .. "local Quran = {}\n"
        .. extract("local UTF8_CHAR = ", "-- Juz boundary data")
        .. extract("--- Parse a dictionary lookup word", "-- ---------------------------------------------------------------------------")
        .. extract("--- Strip the entry's own leading centered header", "--- Create a TXT ON/OFF toggle button")
        .. extract("-- Active plugin instance for use inside monkeypatches", "-- Plugin methods")
        .. extract("function Quran:supportsLanguage", "--- Standalone plugin settings menu")
        .. extract("--- Open a FRESH ayah-keyed dictionary popup", "--- Common setup for all Quran custom popups.")
        .. extract("--- Build the custom button layout", "function Quran:onDictButtonsReady")
        .. assert(src:match("function Quran:_filterWordResultsByPosition.-\nend"))
        .. "\nreturn Quran, applyMonkeyPatches, flagFits\n"
    local DQL = { init = function() end, update = function() end,
        buildButtonLayout = function() return "stock" end }
    local shown, on_window = {}, nil
    local RD = {
        showDict = function(_, word)
            shown[#shown + 1] = word
            if on_window then on_window(word) end
        end,
        onLookupWord = function() end,
        -- KOReader's cleanSelection, cut down: punctuation off both ends
        cleanSelection = function(_, t) return (t:gsub("^%p+", ""):gsub("%p+$", "")) end,
    }
    local keep_rd = package.loaded["apps/reader/modules/readerdictionary"]
    local keep_rl = package.loaded["apps/reader/modules/readerlink"]
    package.loaded["apps/reader/modules/readerdictionary"] = RD
    package.loaded["apps/reader/modules/readerlink"] = { onGotoLink = function() end }
    local Q, apply, flagFits = assert(loadstring(hk))(DQL, { show = function() end })
    local html_now, find_surah = nil, 2
    local divert, diverted, detected = false, 0, 0
    local hl = {}
    local rdict = setmetatable({ dismissLookupInfo = function() end,
        addToDictButtons = function() end }, { __index = RD })
    local function reader(is_quran)
        return setmetatable({
            _is_quran_book = is_quran,
            settings = { nilOrTrue = function() return true end,
                readSetting = function(_, _k, d) return d end },
            ui = { document = { getHTMLFromXPointers = function() return html_now end },
                dictionary = rdict, highlight = hl },
            _markerModule = function() return QMT end,
            _findSurahForPosition = function() return find_surah, nil end,
            _warshToHafs = function(_, _s, a) return a end,
            _divertAyahAction = function()
                if divert then diverted = diverted + 1; return true end
            end,
            _detectAyahFromXPointer = function() detected = detected + 1 end,
            _ayahCounts = function() return { [2] = 286, [3] = 200, [80] = 42 } end,
        }, { __index = Q })
    end
    local q = reader(true)
    apply(q)
    local n = 0
    -- a hold: KOReader keeps the selection and hands it to the hooks
    local function hold(qq, text, html)
        n = n + 1
        html_now = html
        hl.selected_text = { text = text, pos0 = "p0." .. n, pos1 = "p1." .. n }
        qq:onWordSelection({ text = text, pos0 = hl.selected_text.pos0, pos1 = hl.selected_text.pos1 })
    end
    -- a lookup as KOReader runs it: a coroutine of its own, the hook,
    -- then a window, or none (a quick cancel, "No results found")
    local function lookup(qq, word, window, results)
        local cands
        local co = coroutine.create(function()
            cands = qq:onWordLookup({ text = word })
            if window then
                RD.showDict(rdict, word, results or { { dict = "d", word = word, definition = "x" } })
            end
        end)
        assert(coroutine.resume(co))
        return cands
    end
    local sticky_window = true
    q._stickyLookup = function(qq, key) lookup(qq, RD.cleanSelection(rdict, key), sticky_window) end

    -- a mark of every generation is an ayah (as on the code before)
    for _, m in ipairs(MARKS) do
        hold(q, m[2], m[3])
        local c = lookup(q, m[2], true)
        eq(c and c[1], "Al-Baqarah 255", "taps: a held mark is its ayah: " .. m[1])
    end
    -- IndoPak's mark is a glyph (U+F5FE for ayah 255; the engine's word
    -- takes the small high zero before it): read by its element's id, or
    -- by its codepoint where the id says nothing, before any digit
    local PUA = "\219\159\239\151\190"
    local INDOPAK = DOCF .. '<div class="surah-text"><span class="ayah-mark-box"><a class="ayah-mark-link" href="#_doc_fragment_3_ ayah-2-255"><span class="ayah-mark" id="_doc_fragment_3_ ayah-2-255">' .. PUA .. '</span></a></span></div>' .. FIN
    hold(q, PUA, INDOPAK)
    local ip = lookup(q, PUA, true)
    eq(ip and ip[1], "Al-Baqarah 255", "taps: IndoPak's glyph mark is its ayah (by its codepoint)")
    local own_detect = q._detectAyahFromXPointer
    q._detectAyahFromXPointer = function() return 2, 255 end
    find_surah = 1  -- the id decides, not the contents
    hold(q, PUA, INDOPAK)
    ip = lookup(q, PUA, true)
    eq(ip and ip[1], "Al-Baqarah 255", "taps: IndoPak's glyph mark is its ayah (by its element's id)")
    q._detectAyahFromXPointer = own_detect
    find_surah = 2

    -- any other number is not
    find_surah = 114  -- the notes come after the last surah
    for _, s in ipairs(NOT_AYAH) do
        hold(q, "255", s[2])
        eq(lookup(q, "255", true), nil, "taps: a held number is no ayah: " .. s[1])
    end
    find_surah = 2
    hold(q, "٢٨٦", HEADER_TABLE)
    local hc = lookup(q, "٢٨٦", true)
    eq(hc and hc[1], "Al-Baqarah", "taps: a header's count takes the surah's action, not ayah 2:286")
    eq(q._last_overview_surah, 2, "taps: the surah of that header")
    find_surah = 1
    hold(q, "٢٨٦", HEADER_FRAME)
    hc = lookup(q, "٢٨٦", true)
    eq(hc and hc[1], "Al-Baqarah", "taps: the header's own id names its surah")
    find_surah = 2

    -- a book that is not a Quran book is not the plugin's
    local novel = reader(false)
    apply(novel)
    find_surah = 1  -- the novel's contents read "1. One", "2. Two"
    eq(novel:supportsLanguage("ar"), false, "taps: a book that is not a Quran book is not the plugin's language")
    eq(q:supportsLanguage("ar"), true, "taps: a Quran book is")
    local fm = reader(nil)
    fm.ui = { dictionary = rdict }
    eq(fm:supportsLanguage("ar"), true, "taps: and so is no book (the file browser's lookups)")
    local nshown = #shown
    hold(novel, "1984", DOCF .. "<p>1984</p>" .. FIN)
    eq(lookup(novel, "1984", true), nil, "taps: \"1984\" held in a novel is no ayah")
    eq(#shown == nshown + 1 and shown[#shown], "1984", "taps: KOReader's own window opens for it")
    local asked = 0
    novel._setupQuranPopupButtons = function() asked = asked + 1; return true end
    eq(DQL.buildButtonLayout({ word = "1984" }), "stock", "taps: a window in a novel keeps KOReader's buttons")
    eq(asked, 0, "taps: the plugin's layout is not asked there")
    local q3 = reader(true)
    q3._setupQuranPopupButtons = function() asked = asked + 1; return true end
    apply(q3)
    eq(type(DQL.buildButtonLayout({ word = "x" })), "table", "taps: in a Quran book the plugin's layout is asked")
    eq(asked, 1, "taps: (once)")
    apply(q)
    find_surah = 2

    -- each flag acts on its own lookup alone
    divert = true
    hold(q, "٢٥٥", MARKS[5][3])
    nshown = #shown
    lookup(q, "٢٥٥", true)
    eq(diverted, 1, "taps: the held mark's own window opens instead (diverted)")
    eq(#shown, nshown, "taps: and that lookup's window is swallowed")
    hold(q, "٢٥٥", MARKS[5][3])
    lookup(q, "٢٥٥", false)  -- KOReader's lookup ends without a window
    divert = false
    lookup(q, "كلمة", true)  -- a word held in a dictionary window: no new hold
    eq(shown[#shown], "كلمة", "taps: after a diverted lookup without a window, the next window opens")
    eq(DQL._quran_suppress_next, nil, "taps: and no flag of that lookup is left set")
    divert = true
    hold(q, "٢٥٥", MARKS[5][3])
    lookup(q, "٢٥٥", false)
    divert = false
    hold(q, "ٱللَّهُ", WORD)
    eq(DQL._quran_suppress_next, nil, "taps: a new hold lets the flags of an earlier lookup go")
    divert = true
    hold(q, "٢٥٥", MARKS[5][3])
    lookup(q, "٢٥٥", false)
    divert = false
    nshown = #shown
    lookup(q, "٢٥٥", true)  -- KOReader's "Fuzzy search" in its "No results found"
    eq(#shown, nshown + 1, "taps: a later lookup of the same word is a lookup of its own: its window opens")

    -- the popup updated in place belongs to its own lookup
    local popup = { changes = 0, button_table = { getButtonById = function() end },
        changeDictionary = function(self) self.changes = self.changes + 1 end }
    sticky_window = false
    q:_lookupAyah(2, 256, popup)  -- no window: "No results found"
    nshown = #shown
    hold(q, "ٱللَّهُ", WORD)
    lookup(q, "ٱللَّهُ", true)
    eq(#shown, nshown + 1, "taps: after an in-place lookup without a window, the next lookup opens its own window")
    eq(popup.changes, 0, "taps: and the old popup is not updated with it")
    sticky_window = true
    nshown = #shown
    q:_lookupAyah(2, 257, popup)
    eq(popup.changes, 1, "taps: the popup's own lookup updates it in place")
    eq(#shown, nshown, "taps: (no second window)")

    -- the plugin's own lookups: the key as KOReader's lookup hands it on
    local fit
    on_window = function(word) fit = flagFits and flagFits(DQL._quran_next_lookup, rdict, word) end
    q:openSurahOverviewPopup(80)
    on_window = nil
    eq(shown[#shown], "Abasa", "taps: KOReader's lookup cleans the key \"'Abasa\"")
    eq(fit, true, "taps: the flag names the word as KOReader hands it on: the window is the plugin's")
    sticky_window = false
    q:openAyahPopup(2, 255)  -- no window
    lookup(q, "كلمة", false)
    eq(DQL._quran_next_lookup, nil, "taps: the flag of a plugin lookup that ended without a window is gone at the next lookup")
    q:openAyahPopup(2, 255)  -- no window, and its ayah stays noted
    -- (the code before went on to dress it as the ayah's popup)
    local rows = {}
    local ok_rows, got_rows = pcall(q._setupQuranPopupButtons, q,
        { word = "كلمة", ui = { dictionary = rdict } }, rows)
    eq(ok_rows and got_rows == nil and #rows == 0, true,
        "taps: a later word's window is KOReader's own, never an ayah popup of that lookup")
    sticky_window = true

    -- the notes of a hold are that hold's alone
    divert = true
    diverted = 0
    hold(q, "٢٥٥", MARKS[5][3])
    hl.selected_text = { text = "ٱلۡعَظِيمُ ٢٥٥", pos0 = "x0", pos1 = "x1" }  -- extended by a pan
    eq(lookup(q, "ٱلۡعَظِيمُ ٢٥٥", true), nil, "taps: a selection that moved on is not the held mark")
    eq(diverted, 0, "taps: and nothing is diverted for it")
    hold(q, "٢٥٥", MARKS[5][3])
    hl.selected_text = nil  -- the hold ended without a lookup
    nshown = #shown
    q:openAyahPopup(3, 7)
    eq(diverted, 0, "taps: the plugin's own lookup is not taken for an earlier hold")
    eq(#shown, nshown + 1, "taps: its window opens")
    divert = false
    detected = 0
    hold(q, "ٱللَّهُ", WORD)
    hl.selected_text = nil
    lookup(q, "كلمة", true, { { dict = "w", word = "كلمة", definition = "<!-- ref:2:255:3 --> x" } })
    eq(detected, 0, "taps: the word filter takes no pressed word from an earlier hold")

    package.loaded["apps/reader/modules/readerdictionary"] = keep_rd
    package.loaded["apps/reader/modules/readerlink"] = keep_rl
end)() end

-- plugin-page-builder (2026-12-11): a Quran word held in the plugin's own
-- window is looked up with its place, S:A:W (Quran:lookupQuranWord). The
-- lookup patch keeps the results that name that word, else those of its
-- ayah, else all of them; the flag is its own lookup's alone; the word
-- buttons take that ayah. The hooks extracted live, as in the block before.
do (function()
    local chunk = "local _ = function(s) return s end\n"
        .. "local logger = { dbg = function() end, info = function() end, warn = function() end }\n"
        .. "local DictQuickLookup, UIManager, Event = ...\n"
        .. "local Quran = {}\n"
        .. extract("local UTF8_CHAR = ", "-- Juz boundary data")
        .. extract("--- Parse a dictionary lookup word", "-- ---------------------------------------------------------------------------")
        .. extract("--- Strip the entry's own leading centered header", "--- Create a TXT ON/OFF toggle button")
        .. extract("-- Active plugin instance for use inside monkeypatches", "-- Plugin methods")
        .. extract("function Quran:supportsLanguage", "--- Standalone plugin settings menu")
        .. extract("--- Open a FRESH ayah-keyed dictionary popup", "--- Common setup for all Quran custom popups.")
        .. extract("--- Build the custom button layout", "function Quran:onDictButtonsReady")
        .. assert(src:match("function Quran:_filterWordResultsByPosition.-\nend"))
        .. "\n" .. assert(src:match("function Quran:lookupQuranWord.-\nend"))
        .. "\nreturn Quran, applyMonkeyPatches\n"
    local DQL = { init = function() end, update = function() end }
    local got = {}
    local RD = {
        showDict = function(_, word, results, _boxes, _link, close)
            got[#got + 1] = { word = word, results = results, close = close }
        end,
        onLookupWord = function() end,
        -- KOReader's cleanSelection, cut down: punctuation off both ends
        cleanSelection = function(_, t) return (t:gsub("^%p+", ""):gsub("%p+$", "")) end,
    }
    local keep_rd = package.loaded["apps/reader/modules/readerdictionary"]
    local keep_rl = package.loaded["apps/reader/modules/readerlink"]
    package.loaded["apps/reader/modules/readerdictionary"] = RD
    package.loaded["apps/reader/modules/readerlink"] = { onGotoLink = function() end }
    local EV = { new = function(_, name, ...) return { name = name, args = { ... } } end }
    local Q, apply = assert(loadstring(chunk))(DQL, { show = function() end }, EV)
    local rdict = setmetatable({ dismissLookupInfo = function() end }, { __index = RD })
    local results_now
    local events = {}
    local q = setmetatable({
        _is_quran_book = true,
        settings = { nilOrTrue = function() return true end,
            readSetting = function(_, _k, d) return d end },
        _holdIsPresent = function() return false end,
        ui = { document = {}, dictionary = rdict },
    }, { __index = Q })
    -- KOReader's lookup as the event starts it: the word cleaned, then a
    -- coroutine of its own that ends in the window
    local function koreaderLookup(_, ev)
        events[#events + 1] = ev
        local word = RD.cleanSelection(rdict, ev.args[1])
        local co = coroutine.create(function()
            RD.showDict(rdict, word, results_now, nil, nil, ev.args[6])
        end)
        assert(coroutine.resume(co))
        return true
    end
    q.ui.handleEvent = koreaderLookup
    apply(q)

    local A = { dict = "w", definition = "<!-- ref:2:255:7,3:2:5 --> A" }
    local B = { dict = "w", definition = "<!-- ref:2:255:3 --> B" }
    local C = { dict = "w", definition = "<!-- ref:1:1:1 --> C" }
    local PLAIN = { dict = "other", definition = "plain" }
    local WORD = { surah = 2, ayah = 255, word = 7, text = "ٱلۡقَيُّومُۚ" }
    local closed = function() end
    results_now = { C, A, B, PLAIN }
    eq(q:lookupQuranWord(WORD, closed), true, "word-ref: a word held in the window is looked up")
    eq(events[1] and events[1].name, "LookupWord", "word-ref: by KOReader's own lookup event")
    local last = got[#got]
    eq(last.word, WORD.text, "word-ref: the word as held")
    eq(#last.results == 1 and last.results[1] == A, true,
        "word-ref: the results keep the entry that names the held occurrence")
    eq(last.close, closed, "word-ref: the window's closing callback reaches the dictionary window")
    eq(DQL._quran_word_ref, nil, "word-ref: the flag is used up by its lookup")
    eq(q._last_word_ayah and (q._last_word_ayah.surah .. ":" .. q._last_word_ayah.ayah), "2:255",
        "word-ref: the word buttons take the held word's ayah")
    results_now = { C, B, PLAIN }
    q:lookupQuranWord(WORD)
    last = got[#got]
    eq(#last.results == 1 and last.results[1] == B, true,
        "word-ref: no entry names the word: the entries of its ayah")
    results_now = { C, PLAIN }
    q:lookupQuranWord(WORD)
    eq(#got[#got].results, 2, "word-ref: none names its ayah: all the results")
    results_now = { C }
    q:lookupQuranWord(WORD)
    eq(got[#got].results[1], C, "word-ref: one result stays as it is")
    -- a flag whose lookup never showed a window acts on no other lookup
    q.ui.handleEvent = function() return true end
    q:lookupQuranWord(WORD)
    q.ui.handleEvent = koreaderLookup
    results_now = { C, A, B }
    RD.showDict(rdict, "other", results_now)
    eq(#got[#got].results, 3, "word-ref: another word's lookup keeps all its results")
    eq(q:lookupQuranWord(nil), false, "word-ref: nothing held, nothing looked up")
    local bare = setmetatable({ ui = {} }, { __index = Q })
    eq(bare:lookupQuranWord(WORD), false, "word-ref: no dictionary: false, the caller lets the highlight go")
    package.loaded["apps/reader/modules/readerdictionary"] = keep_rd
    package.loaded["apps/reader/modules/readerlink"] = keep_rl
end)() end

-- plugin-taps-fixes: the marker sheet closes with its book, and lets go
-- of its field when the reader closes it.
do (function()
    local closed = {}
    local tdchunk = "local UIManager = ...\nlocal Quran = {}\n"
        .. extract("function Quran:_closeStrayDialogs()", "function Quran:onCloseWidget()")
        .. "\nreturn Quran\n"
    local TQ = assert(loadstring(tdchunk))({ close = function(_, w) closed[#closed + 1] = w end })
    local sheet = { id = "sheet" }
    local tq = setmetatable({ _marker_popup = sheet }, { __index = TQ })
    tq:_closeStrayDialogs()
    eq(closed[1], sheet, "taps: the marker sheet closes with its book")
    eq(tq._marker_popup, nil, "taps: and its field is let go")

    local keep_fw = package.loaded["ui/widget/footnotewidget"]
    local keep_dev = package.loaded["device"]
    local own_closed = 0
    package.loaded["ui/widget/footnotewidget"] = {
        new = function(_, o)
            return setmetatable(o, { __index = {
                onCloseWidget = function() own_closed = own_closed + 1 end } })
        end,
    }
    package.loaded["device"] = { screen = {} }
    local QMS = dofile(PLUGIN_DIR .. "/quran_marker.lua")
    QMS.mode = function() return "translation" end
    QMS.contentHtml = function() return "<p>x</p>" end
    local mq = { ui = { document = {} } }
    QMS.show(mq, 2, 255)
    local shown_sheet = mq._marker_popup
    eq(shown_sheet ~= nil, true, "taps: an open sheet is noted as the plugin's window")
    shown_sheet:onCloseWidget()
    eq(mq._marker_popup, nil, "taps: a sheet the reader closed lets go of its field")
    eq(own_closed, 1, "taps: KOReader's own close of the sheet still runs")
    package.loaded["ui/widget/footnotewidget"] = keep_fw
    package.loaded["device"] = keep_dev
end)() end

-- plugin-taps-fixes: Back returns after Go to ayah and after an Explorer
-- jump: one entry on KOReader's location stack before each landing,
-- through KOReader's own function, and none for a book just opened for
-- the landing.
do (function()
    local order = {}
    local keep_rl = package.loaded["apps/reader/modules/readerlink"]
    package.loaded["apps/reader/modules/readerlink"] = {
        addCurrentLocationToStack = function(link) order[#order + 1] = "push:" .. link.name end,
    }
    local lq = { ui = {
        handleEvent = function(_, e) order[#order + 1] = e.handler end,
        link = { name = "link",
            -- another plugin's function on the object is not KOReader's
            addCurrentLocationToStack = function() order[#order + 1] = "push:other" end },
        document = { getNormalizedXPointer = function() return "/body/DocFragment[3]/body/p[7]" end },
    } }
    eq(QA.landOnAnchor(lq, "#a", 42), true, "taps: the landing goes")
    eq(table.concat(order, ","), "push:link,onGotoXPointer",
        "taps: one entry on KOReader's location stack (its own function), then the landing")
    order = {}
    QA.landOnAnchor(lq, "#a", 42, true)
    eq(table.concat(order, ","), "onGotoXPointer", "taps: a book just opened for the landing gets no entry")
    package.loaded["apps/reader/modules/readerlink"] = {}
    order = {}
    QA.landOnAnchor(lq, "#a", 42)
    eq(table.concat(order, ","), "push:other,onGotoXPointer",
        "taps: without KOReader's module function, the link's own")
    package.loaded["apps/reader/modules/readerlink"] = keep_rl

    local bsrc = io.open(PLUGIN_DIR .. "/quran_browser.lua"):read("*a")
    local gp = bsrc:match("function Browser:gotoPage.-\nend")
    eq(gp ~= nil and gp:find("addCurrentLocationToStack", 1, true) == nil, true,
        "taps: an Explorer jump pushes once: in the landing, not in gotoPage too")
    eq(gp:find("actions.landOnAnchor(quran, ref, page)", 1, true) ~= nil, true,
        "taps: the Explorer's jump lands through the landing")

    local bkchunk = "local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("--- D-R3-19 bookless go-to seam", "--- Register status bar content")
        .. "\nreturn Quran\n"
    local BK = assert(loadstring(bkchunk))()
    local got
    local bq = {
        _actionsModule = function()
            return {
                resolveAnchorRef = function() return "#a", 42 end,
                anchorConvention = function() return "end" end,
                landOnAnchor = function(_q, _ref, _page, opening)
                    got = opening and "opening" or "jump"
                end,
            }
        end,
        _hafsToWarsh = function(_, _s, a) return a end,
    }
    BK._gotoAyahInBook(bq, 2, 255)
    eq(got, "jump", "taps: Go to ayah in an open book gets its entry")
    BK._gotoAyahInBook(bq, 2, 255, true)
    eq(got, "opening", "taps: the landing in a book opened for it is told so")
    local ready = src:match("function Quran:onReaderReady.-\nend")
    eq(ready ~= nil and ready:find("_gotoAyahInBook(pending[1], pending[2] or 1, true)", 1, true) ~= nil, true,
        "taps: the landing after opening a book from outside pushes nothing")
end)() end

-- plugin-core-guards (2026-12-18): the plugin's own part of each of its six
-- patches of KOReader's classes runs under a protected call, and so do its
-- wrapper of the page's drawing, the popup's two key handlers, the status
-- bar's text and the word buttons' test. With an error planted in the
-- plugin's part: KOReader's own function still runs, once, with what
-- KOReader passed; all it returns is passed on; no error reaches the
-- caller; the log names the patch once (later failures are counted). An
-- error of KOReader's own function comes out as it was. A half-made popup
-- is undone. On the code before, every one of these planted errors reached
-- KOReader: its main loop has no protected call (the app ends), and a
-- lookup runs in a coroutine that ends without a window.
do (function()
    local lines = {}
    local logger = { dbg = function() end, warn = function() end,
        info = function(...)
            local parts = {}
            for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
            lines[#lines + 1] = table.concat(parts, " ")
        end }
    local function logged(patch)
        local n = 0
        for _, line in ipairs(lines) do
            if line:find("quran.koplugin: " .. patch .. ":", 1, true) then n = n + 1 end
        end
        return n
    end
    -- KOReader, standing in: each function notes its call, hands back four
    -- results (one of them nil) and raises an error of its own when told to
    local OWN = { "an error of KOReader's own" }
    local ran, raise, before_raise = {}, nil, nil
    local function stock(name)
        return function(...)
            ran[#ran + 1] = { name = name, n = select("#", ...), ... }
            if raise == name then
                if before_raise then before_raise(...) end
                error(OWN)
            end
            return name, "second", nil, "fourth"
        end
    end
    local function packResults(ok, ...) return { ok = ok, n = select("#", ...), ... } end
    local function try(fn, ...) return packResults(pcall(fn, ...)) end
    local function allFour(out, name)
        return out.ok == true and out.n == 4 and out[1] == name and out[2] == "second"
            and out[3] == nil and out[4] == "fourth"
    end
    -- the one call of KOReader's function `name`, or nil when it ran
    -- another number of times
    local function ranOnce(name)
        local n, last = 0, nil
        for _, c in ipairs(ran) do
            if c.name == name then n, last = n + 1, c end
        end
        return n == 1 and last or nil
    end
    local DQL = { init = stock("init"), update = stock("update"),
        buildButtonLayout = stock("buildButtonLayout"),
        onReadNextResult = stock("onReadNextResult"),
        onReadPrevResult = stock("onReadPrevResult") }
    local RD = { showDict = stock("showDict"), onLookupWord = stock("onLookupWord"),
        cleanSelection = function(_, t) return t end }
    local RL = { onGotoLink = stock("onGotoLink") }
    local open, ui_closed = {}, 0
    local UI = { show = function() end,
        close = function(_, w) ui_closed = ui_closed + 1; open[w] = nil end,
        isWidgetShown = function(_, w) return open[w] == true end }
    local chunk = "local _ = function(s) return s end\n"
        .. "local logger, DictQuickLookup, UIManager, TextBoxWidget, Size, Screen, Math, Geom = ...\n"
        .. "local Quran = {}\n"
        .. extract("local UTF8_CHAR = ", "-- Juz boundary data")
        .. extract("--- Parse a dictionary lookup word", "-- ---------------------------------------------------------------------------")
        .. extract("-- Text mode viewer", "-- Plugin methods")
        .. "local function footerOf(self)\n"
        -- the status bar's function and its guard after it, cut by their own
        -- lines; without the guard there (the code before it, or the guard
        -- moved above the function) the function alone, and the checks of
        -- the status bar's text fail
        .. assert(src:match("\n(    self%.additional_footer_content_func = function%(%)\n"
                .. ".-\n        self%.additional_footer_content_func%)\n)")
            or src:match("\n(    self%.additional_footer_content_func = function%(%)\n.-\n    end\n)"),
            "the status bar's function")
        .. "end\n"
        .. extract("--- Register the word-popup buttons (KOReader",
                   "--- Detect whether the current book is a quran-ebook EPUB")
        .. extract("function Quran:supportsLanguage", "--- Standalone plugin settings menu")
        -- the popups' functions, up to the end of the last of them
        .. assert(src:match("(%-%-%- Open a FRESH ayah%-keyed dictionary popup.-"
            .. "\nlocal function scrollBottomButton%(dict_popup%)\n.-\nend\n)"), "the popups' functions")
        .. extract("--- Build the custom button layout", "function Quran:onDictButtonsReady")
        .. assert(src:match("function Quran:_setupHeaderOverlay.-\nend"))
        .. "\nreturn Quran, applyMonkeyPatches, footerOf, SURAH_NAMES\n"
    local keep_rd = package.loaded["apps/reader/modules/readerdictionary"]
    local keep_rl = package.loaded["apps/reader/modules/readerlink"]
    package.loaded["apps/reader/modules/readerdictionary"] = RD
    package.loaded["apps/reader/modules/readerlink"] = RL
    local Q, apply, footerOf, NAMES = assert(loadstring(chunk))(logger, DQL, UI,
        { PTF_HEADER = "\1", PTF_BOLD_START = "\2", PTF_BOLD_END = "\3" },
        { margin = { default = 10 } },
        { getHeight = function() return 1000 end, getWidth = function() return 600 end },
        { round = function(x) return math.floor(x + 0.5) end },
        { new = function(_, o) return o end })
    local dismissed, dismiss_fails = 0, false
    local rdict = setmetatable({ addToDictButtons = function() end,
        dismissLookupInfo = function()
            dismissed = dismissed + 1
            if dismiss_fails then error("planted in the notice's closing") end
        end }, { __index = RD })
    local function instance(fields)
        local o = {
            _is_quran_book = true,
            settings = { nilOrTrue = function() return true end,
                readSetting = function(_, _k, d) return d end },
            ui = { document = {}, dictionary = rdict },
            _filterWordResultsByPosition = function(_, r) return r end,
            _ayahCounts = function() return { [2] = 286 } end,
            _popupButtonOn = function() return true end,
            canReaderTafsir = function() return false end,
        }
        for k, v in pairs(fields or {}) do o[k] = v end
        return setmetatable(o, { __index = Q })
    end
    -- an instance that raises at whatever the plugin's part reads from it first
    local function failing(text)
        return setmetatable({}, { __index = function(_, k)
            error(text .. " (reading " .. tostring(k) .. ")")
        end })
    end
    local q = instance()
    apply(q)
    local function failures(patch)
        if type(Q._guardFailures) ~= "function" then return 0 end
        return Q._guardFailures(q)[patch] or 0
    end
    -- an error of KOReader's own function `name` comes out as it was
    local function koreadersOwn(what, name, patch, fn, ...)
        local before = failures(patch)
        raise, ran = name, {}
        local got = try(fn, ...)
        raise = nil
        eq(got.ok == false and got[1] == OWN, true,
            "guards: " .. what .. ": an error of KOReader's own function comes out as it was")
        eq(failures(patch), before, "guards: " .. what .. ": and is not counted as the plugin's")
        eq(ranOnce(name) ~= nil, true, "guards: " .. what .. ": KOReader's function ran once then, too")
    end

    -- the lookup's word (Patch 4)
    ran = {}
    local out = try(RD.onLookupWord, rdict, "kitab", "sane", "boxes")
    local c = ranOnce("onLookupWord")
    eq(c ~= nil and c.n == 4 and c[1] == rdict and c[2] == "kitab" and c[3] == "sane" and c[4] == "boxes", true,
        "guards: the lookup's word, nothing failing: KOReader's lookup runs once with its arguments")
    eq(allFour(out, "onLookupWord"), true, "guards: the lookup's word: all that KOReader's lookup returns is passed on")
    eq(failures("ReaderDictionary.onLookupWord"), 0, "guards: the lookup's word, nothing failing: no failure counted")
    apply(failing("planted in the lookup's word"))
    ran = {}
    out = try(RD.onLookupWord, rdict, "kitab", "sane")
    apply(q)
    c = ranOnce("onLookupWord")
    eq(out.ok, true, "guards: the lookup's word, an error in the plugin's part: none reaches the caller")
    eq(c ~= nil and c.n == 3 and c[2] == "kitab" and c[3] == "sane", true,
        "guards: the lookup's word: KOReader's lookup still runs once, with the word as held")
    eq(allFour(out, "onLookupWord"), true, "guards: the lookup's word: and what it returns is passed on")
    eq(failures("ReaderDictionary.onLookupWord"), 1, "guards: the lookup's word: the failure is counted")
    eq(logged("ReaderDictionary.onLookupWord"), 1, "guards: the lookup's word: the log names the patch")
    -- the guards' own lines (another info line of the plugin may come between)
    local function guardLines()
        local own = {}
        for _, line in ipairs(lines) do
            if line:find("the plugin's part failed and was left out", 1, true) then own[#own + 1] = line end
        end
        return own
    end
    local first = guardLines()[1] or ""
    eq(first:find("quran.koplugin: ReaderDictionary.onLookupWord: ", 1, true), 1,
        "guards: the log line starts with the plugin's prefix and the patch's name")
    eq(first:find("planted in the lookup's word", 1, true) ~= nil, true, "guards: the log line carries the error")
    eq(first:find("stack traceback:", 1, true) ~= nil, true,
        "guards: the log line carries the place the error came from")
    apply(failing("planted again"))
    try(RD.onLookupWord, rdict, "kitab")
    apply(q)
    eq(failures("ReaderDictionary.onLookupWord"), 2, "guards: a second failure of the same patch is counted")
    eq(logged("ReaderDictionary.onLookupWord"), 1, "guards: and not logged again")
    koreadersOwn("the lookup's word", "onLookupWord", "ReaderDictionary.onLookupWord",
        RD.onLookupWord, rdict, "kitab")
    if type(Q._guardFailures) == "function" then
        Q._guardFailures(q)["ReaderDictionary.onLookupWord"] = 99
    end
    eq(failures("ReaderDictionary.onLookupWord"), 2, "guards: the counts are read as a copy")

    -- the lookup's window (Patch 3)
    local HEADED = '<p style="text-align:center">Al-Baqarah 255</p>\nthe entry'
    local BOXES, LINK = { "boxes" }, { "link" }
    local function onClosed() end
    local function entries()
        return { { dict = "one", definition = HEADED, is_html = true },
            { dict = "two", definition = "plain", is_html = true } }
    end
    local res = entries()
    ran = {}
    out = try(RD.showDict, rdict, "kitab", res, BOXES, LINK, onClosed, "more")
    c = ranOnce("showDict")
    eq(c ~= nil and c[1] == rdict and c[2] == "kitab" and c[3] == res and c[4] == BOXES and c[5] == LINK
        and c[6] == onClosed, true,
        "guards: the lookup's window, nothing failing: KOReader's showDict runs once with its arguments")
    eq(c ~= nil and c.n == 7 and c[7] == "more", true,
        "guards: the lookup's window: an argument past the five known ones is passed on too")
    eq(res[1].definition, "the entry", "guards: the lookup's window, nothing failing: the plugin's part did its work")
    eq(allFour(out, "showDict"), true, "guards: the lookup's window: all that KOReader's showDict returns is passed on")
    eq(failures("ReaderDictionary.showDict"), 0, "guards: the lookup's window, nothing failing: no failure counted")
    -- an error at the part's first read of the instance
    res = entries()
    apply(failing("planted at the window's first step"))
    ran = {}
    out = try(RD.showDict, rdict, "kitab", res, BOXES, LINK, onClosed)
    apply(q)
    c = ranOnce("showDict")
    eq(out.ok, true, "guards: the lookup's window, an error in the plugin's part: none reaches the caller")
    eq(c ~= nil and c[2] == "kitab" and c[3] == res and c[4] == BOXES and c[5] == LINK and c[6] == onClosed, true,
        "guards: the lookup's window: KOReader's showDict still runs once, with what KOReader passed")
    eq(allFour(out, "showDict"), true, "guards: the lookup's window: and the window's results are passed on")
    eq(failures("ReaderDictionary.showDict"), 1, "guards: the lookup's window: the failure is counted")
    eq(logged("ReaderDictionary.showDict"), 1, "guards: the lookup's window: the log names the patch")
    -- an error past the point where the definitions were changed (the
    -- kind partition), with this lookup's flags set and another's too
    res = entries()
    local other = { dict = rdict, word = "another word" }
    DQL._quran_suppress_next = other
    DQL._quran_next_lookup = { dict = rdict, word = "kitab" }
    DQL._quran_word_ref = { dict = rdict, word = "kitab", ref = { surah = 2, ayah = 255, word = 3 } }
    q._dict_kind_scope, q._dict_first_name = "tafsir", "one"
    q._actionsModule = function() error("planted in the kind partition") end
    ran = {}
    out = try(RD.showDict, rdict, "kitab", res, BOXES, LINK, onClosed)
    q._actionsModule = nil
    c = ranOnce("showDict")
    eq(out.ok, true, "guards: the lookup's window, an error past the changed definitions: none reaches the caller")
    eq(c ~= nil and c[3] == res and #res == 2 and res[1].definition == HEADED and res[2].definition == "plain", true,
        "guards: the lookup's window: KOReader's showDict gets the results unfiltered, the definitions as they came")
    eq(DQL._quran_next_lookup == nil and DQL._quran_word_ref == nil, true,
        "guards: the lookup's window: no flag of the failed lookup stays set")
    eq(DQL._quran_suppress_next, other, "guards: the lookup's window: another lookup's flag stays")
    eq(q._dict_kind_scope == nil and q._dict_first_name == nil, true,
        "guards: the lookup's window: the lookup's one-shot notes do not wait for the next lookup")
    eq(failures("ReaderDictionary.showDict"), 2, "guards: the lookup's window: the second failure is counted")
    eq(logged("ReaderDictionary.showDict"), 1, "guards: the lookup's window: and not logged again")
    DQL._quran_suppress_next = nil
    -- the divert stays the plugin's choice; an error on the way to it ends
    -- in KOReader's own window
    DQL._quran_suppress_next = { dict = rdict, word = "kitab" }
    ran, dismissed = {}, 0
    out = try(RD.showDict, rdict, "kitab", entries(), BOXES, LINK, onClosed)
    eq(out.ok == true and out.n == 0 and #ran == 0 and dismissed == 1, true,
        "guards: the lookup's window: a diverted lookup still opens no window")
    DQL._quran_suppress_next = { dict = rdict, word = "kitab" }
    dismiss_fails = true
    ran = {}
    out = try(RD.showDict, rdict, "kitab", entries(), BOXES, LINK, onClosed)
    dismiss_fails = false
    eq(out.ok == true and ranOnce("showDict") ~= nil, true,
        "guards: the lookup's window: an error on the way to the divert ends in KOReader's own window")
    eq(DQL._quran_suppress_next, nil, "guards: the lookup's window: and the divert's flag is let go")
    -- the update in place stays the plugin's choice; an error on the way
    -- closes the open popup, and KOReader's own window opens in its place
    local function openPopup(fails)
        local p = { results = { "old" }, word = "old", _quran_dict_name = "two", closed = 0 }
        p.changeDictionary = function(self, index)
            self.changed = index
            if fails then error("planted in the popup's update") end
        end
        p.onClose = function(self)
            self.closed, self.closed_with = self.closed + 1, { self.results, self.word }
            open[self] = nil
        end
        open[p] = true
        return p
    end
    local popup = openPopup(false)
    res = entries()
    DQL._quran_update_popup = { dict = rdict, word = "kitab", popup = popup }
    ran, dismissed = {}, 0
    out = try(RD.showDict, rdict, "kitab", res, BOXES, LINK, onClosed)
    eq(out.ok == true and out.n == 0 and #ran == 0, true,
        "guards: the lookup's window: an update in place still opens no second window")
    eq(popup.results == res and popup.word == "kitab" and popup.changed == 2 and popup.closed == 0
        and dismissed == 1, true,
        "guards: the lookup's window: the open popup takes the new results, in the dictionary it showed")
    popup = openPopup(true)
    res = entries()
    DQL._quran_update_popup = { dict = rdict, word = "kitab", popup = popup }
    ran = {}
    out = try(RD.showDict, rdict, "kitab", res, BOXES, LINK, onClosed)
    c = ranOnce("showDict")
    eq(out.ok == true and c ~= nil and c[3] == res and res[1].definition == HEADED, true,
        "guards: the lookup's window: an error in the update in place ends in KOReader's own window")
    eq(popup.closed, 1, "guards: the lookup's window: the half-changed popup is closed first")
    eq(popup.closed_with ~= nil and popup.closed_with[1][1] == "old" and popup.closed_with[2] == "old", true,
        "guards: the lookup's window: with its own results and word back (closing lets go of what they hold)")
    eq(DQL._quran_update_popup, nil, "guards: the lookup's window: and its flag is let go")
    popup = openPopup(false)
    DQL._quran_update_popup = { dict = rdict, word = "kitab", popup = popup }
    apply(failing("planted before the update in place"))
    ran = {}
    out = try(RD.showDict, rdict, "kitab", entries(), BOXES, LINK, onClosed)
    apply(q)
    eq(out.ok == true and ranOnce("showDict") ~= nil and popup.closed == 1
        and DQL._quran_update_popup == nil, true,
        "guards: the lookup's window: an error before the update in place closes the waiting popup too")
    popup = openPopup(true)
    open[popup] = nil
    DQL._quran_update_popup = { dict = rdict, word = "kitab", popup = popup }
    ran = {}
    out = try(RD.showDict, rdict, "kitab", entries(), BOXES, LINK, onClosed)
    eq(out.ok == true and ranOnce("showDict") ~= nil and popup.closed == 0, true,
        "guards: the lookup's window: a popup that is no longer shown is not closed again")
    DQL._quran_update_popup = nil
    koreadersOwn("the lookup's window", "showDict", "ReaderDictionary.showDict",
        RD.showDict, rdict, "kitab", entries(), BOXES, LINK, onClosed)

    -- the popup's buttons (Patch 5)
    local AYAH = NAMES[2] .. " 255"
    local function window(fields)
        local w = { word = "kitab", ui = { dictionary = rdict }, word_boxes = BOXES }
        for k, v in pairs(fields or {}) do w[k] = v end
        return setmetatable(w, { __index = DQL })
    end
    local w = window()
    ran = {}
    out = try(DQL.buildButtonLayout, w, "extra")
    c = ranOnce("buildButtonLayout")
    eq(c ~= nil and c.n == 2 and c[1] == w and c[2] == "extra" and allFour(out, "buildButtonLayout"), true,
        "guards: the buttons, a word's popup: KOReader's layout runs once, its arguments and results passed on")
    eq(rawget(w, "_quran_popup"), nil, "guards: the buttons: a word's popup is not made the plugin's")
    w = window({ word = AYAH })
    ran = {}
    out = try(DQL.buildButtonLayout, w)
    eq(out.ok == true and type(out[1]) == "table" and #out[1] == 2 and #ran == 0, true,
        "guards: the buttons, an ayah's popup: the plugin's two rows, KOReader's layout not run")
    eq(w._quran_popup == true and w._quran_surah == 2 and w._quran_ayah == 255 and w.word_boxes == nil
        and type(rawget(w, "onReadNextResult")) == "function"
        and type(rawget(w, "onReadPrevResult")) == "function", true,
        "guards: the buttons: the popup is made the plugin's, with its two key handlers")
    eq(failures("DictQuickLookup.buildButtonLayout"), 0, "guards: the buttons, nothing failing: no failure counted")
    -- an error at the part's first read of the instance, before the popup
    -- used the flag of its lookup
    w = window({ word = AYAH })
    DQL._quran_next_lookup = { dict = rdict, word = AYAH }
    apply(failing("planted at the buttons' first step"))
    ran = {}
    out = try(DQL.buildButtonLayout, w, "extra")
    apply(q)
    c = ranOnce("buildButtonLayout")
    eq(out.ok, true, "guards: the buttons, an error in the plugin's part: none reaches the caller")
    eq(c ~= nil and c.n == 2 and c[1] == w and c[2] == "extra" and allFour(out, "buildButtonLayout"), true,
        "guards: the buttons: KOReader's layout still runs once, its arguments and results passed on")
    eq(DQL._quran_next_lookup, nil,
        "guards: the buttons, an error before the popup used its lookup's flag: the flag does not stay")
    eq(failures("DictQuickLookup.buildButtonLayout"), 1, "guards: the buttons: the failure is counted")
    eq(logged("DictQuickLookup.buildButtonLayout"), 1, "guards: the buttons: the log names the patch")
    -- an error past the point where the popup was marked
    w = window({ word = AYAH })
    DQL.temp_large_window_request = "a request"
    DQL._quran_next_lookup = { dict = rdict, word = AYAH }
    local counts = q._ayahCounts
    q._ayahCounts = function() error("planted past the popup's marking") end
    ran = {}
    out = try(DQL.buildButtonLayout, w)
    q._ayahCounts = counts
    eq(out.ok == true and ranOnce("buildButtonLayout") ~= nil and allFour(out, "buildButtonLayout"), true,
        "guards: the buttons, an error past the popup's marking: KOReader's layout builds the popup")
    eq(rawget(w, "_quran_popup") == nil and w.word_boxes == BOXES and w._quran_surah == nil
        and w._quran_ayah == nil, true,
        "guards: the buttons: the half-made popup is undone (no mark, its word boxes back)")
    eq(DQL.temp_large_window_request, "a request", "guards: the buttons: KOReader's large-window request is as it was")
    eq(DQL._quran_next_lookup, nil, "guards: the buttons: the popup's own lookup flag does not stay")
    DQL.temp_large_window_request = nil
    -- an error after the key handlers were set
    local theirs = function() return "another plugin's" end
    for _, had in ipairs({ false, theirs }) do
        w = window({ word = AYAH, onReadNextResult = had or nil })
        q._setupQuranPopupButtons = function(self, dict_popup, rows)
            Q._setupQuranPopupButtons(self, dict_popup, rows)
            error("planted after the popup was made the plugin's")
        end
        ran = {}
        out = try(DQL.buildButtonLayout, w)
        q._setupQuranPopupButtons = nil
        eq(out.ok == true and ranOnce("buildButtonLayout") ~= nil and rawget(w, "_quran_popup") == nil, true,
            "guards: the buttons, an error after the key handlers were set: KOReader's layout builds the popup")
        eq(rawget(w, "onReadNextResult") == (had or nil) and rawget(w, "onReadPrevResult") == nil
            and w.onReadPrevResult == DQL.onReadPrevResult, true,
            "guards: the buttons: the two key handlers are the ones the popup had"
                .. (had and " (one set by another hand)" or " (KOReader's)"))
    end
    eq(failures("DictQuickLookup.buildButtonLayout"), 4, "guards: the buttons: four failures counted")
    eq(logged("DictQuickLookup.buildButtonLayout"), 1, "guards: the buttons: one line in the log")
    koreadersOwn("the buttons", "buildButtonLayout", "DictQuickLookup.buildButtonLayout",
        DQL.buildButtonLayout, window())

    -- the popup's two keys, on a popup the plugin made its own
    local nav, nav_fails = {}, false
    local arrow = { enabled = true, enableDisable = function(self, on) self.enabled = on end }
    q._navigateAyahPopup = function(_, dict_popup, dir)
        nav[#nav + 1] = dir
        if nav_fails then
            -- what the step to an ayah moves before its lookup starts (_lookupAyah)
            dict_popup._quran_ayah, dict_popup._quran_dict_name = 256, "one"
            arrow:enableDisable(false)
            q._dict_kind_scope = "tafsir"
            DQL._quran_update_popup = { dict = rdict, word = NAMES[2] .. " 256", popup = dict_popup }
            error("planted in the popup's navigation")
        end
    end
    w = window({ word = AYAH })
    try(DQL.buildButtonLayout, w)
    w.button_table = { getButtonById = function(_, id) return id == "next_ayah" and arrow or nil end }
    ran = {}
    out = try(w.onReadNextResult, w)
    eq(out.ok == true and out[1] == true and nav[1] == 1 and #ran == 0, true,
        "guards: the keys, nothing failing: the plugin's navigation, KOReader's method not run")
    eq(failures("DictQuickLookup.onReadNextResult"), 0, "guards: the keys, nothing failing: no failure counted")
    nav_fails = true
    local earlier = { dict = rdict, word = "an earlier press", popup = w }
    for _, key in ipairs({ "onReadNextResult", "onReadPrevResult" }) do
        DQL._quran_update_popup = key == "onReadPrevResult" and earlier or nil
        ran = {}
        out = try(w[key], w, "extra")
        c = ranOnce(key)
        eq(out.ok, true, "guards: the keys, an error in " .. key .. ": none reaches the caller")
        eq(c ~= nil and c.n == 2 and c[1] == w and c[2] == "extra" and allFour(out, key), true,
            "guards: the keys: KOReader's own " .. key .. " runs once on the popup, its results passed on")
        eq(failures("DictQuickLookup." .. key), 1, "guards: the keys: the failure of " .. key .. " is counted")
        eq(logged("DictQuickLookup." .. key), 1, "guards: the keys: the log names " .. key)
        eq(w._quran_surah == 2 and w._quran_ayah == 255 and rawget(w, "_quran_dict_name") == nil
            and arrow.enabled == true and q._dict_kind_scope == nil, true,
            "guards: the keys: what the failed " .. key .. " moved is put back (the popup's ayah, its arrow, the ring)")
        if key == "onReadPrevResult" then
            eq(DQL._quran_update_popup, earlier, "guards: the keys: the flag of an earlier press's lookup stays")
        else
            eq(DQL._quran_update_popup, nil, "guards: the keys: no flag waits for a lookup that never started")
        end
    end
    nav_fails = false
    DQL._quran_update_popup = nil
    -- a surah overview's popup: the same two keys
    DQL._quran_next_lookup = { dict = rdict, word = NAMES[2] }
    q._last_overview_surah = 2
    q._lookupSurah = function() error("planted in the overview's navigation") end
    w = window({ word = NAMES[2] })
    out = try(DQL.buildButtonLayout, w)
    eq(out.ok == true and type(out[1]) == "table" and w._quran_overview_surah == 2, true,
        "guards: the keys: a surah overview's popup is made the plugin's")
    ran = {}
    out = try(w.onReadNextResult, w)
    eq(out.ok == true and ranOnce("onReadNextResult") ~= nil and failures("DictQuickLookup.onReadNextResult") == 2, true,
        "guards: the keys: an error in the overview's navigation ends in KOReader's own method too")
    ran = {}
    out = try(w.onReadPrevResult, w)
    eq(out.ok == true and ranOnce("onReadPrevResult") ~= nil and failures("DictQuickLookup.onReadPrevResult") == 2, true,
        "guards: the keys: and so for the other key")
    q._lookupSurah = nil

    -- the popup's size (Patch 1)
    local freed, made = 0, 0
    local function textWidget()
        local tw = {}
        tw.free = function() freed = freed + 1; tw.freed = true end
        return tw
    end
    local function sized(fields)
        local s = { _quran_popup = true, definition_line_height = 20, definition_height = 100, height = 300,
            region = "KOReader's region", align = "center",
            text_widget = textWidget(),
            definition_widget = { getSize = function() return { h = 640 } end },
            dict_frame = { {} }, [1] = { dimen = "KOReader's region", align = "center" },
            _instantiateScrollWidget = function(self) made = made + 1; self.text_widget = textWidget() end,
            results = { { dict = "one", definition = "<p>the entry</p>", is_html = true } },
            dict_index = 1, is_html = true, definition = "<p>the entry</p>" }
        for k, v in pairs(fields or {}) do s[k] = v end
        return setmetatable(s, { __index = DQL })
    end
    local s = sized()
    ran, freed, made = {}, 0, 0
    out = try(DQL.init, s, "a", nil, "c")
    c = ranOnce("init")
    eq(c ~= nil and c.n == 4 and c[1] == s and c[2] == "a" and c[3] == nil and c[4] == "c", true,
        "guards: the popup's size, nothing failing: KOReader's init runs once with its arguments")
    eq(allFour(out, "init"), true, "guards: the popup's size: all that KOReader's init returns is passed on")
    eq(s.definition_height == 640 and freed == 1 and made == 1 and ranOnce("update") ~= nil, true,
        "guards: the popup's size, nothing failing: the plugin's popup is made taller and drawn again")
    eq(failures("DictQuickLookup.init") + failures("DictQuickLookup.update"), 0,
        "guards: the popup's size, nothing failing: no failure counted")
    -- a window that is not as the plugin knows it: nothing is written
    for _, missing in ipairs({ "definition_line_height", "height", "_instantiateScrollWidget", "dict_frame" }) do
        s = sized({ [missing] = false })
        ran, freed, made = {}, 0, 0
        out = try(DQL.init, s, "a")
        eq(out.ok == true and ranOnce("init") ~= nil and allFour(out, "init"), true,
            "guards: the popup's size, no " .. missing .. " in the window: KOReader's init stands, no error")
        local height = 300
        if missing == "height" then height = false end
        eq(s.definition_height == 100 and s.height == height and freed == 0 and made == 0, true,
            "guards: the popup's size, no " .. missing .. ": nothing of the window was changed")
    end
    eq(failures("DictQuickLookup.init"), 4, "guards: the popup's size: four failures counted")
    eq(logged("DictQuickLookup.init"), 1, "guards: the popup's size: one line in the log")
    -- KOReader's update, which the plugin's part ran, counts as the plugin's part
    s = sized()
    raise, ran = "update", {}
    out = try(DQL.init, s)
    raise = nil
    eq(out.ok == true and allFour(out, "init") and failures("DictQuickLookup.init") == 5
        and failures("DictQuickLookup.update") == 0, true,
        "guards: the popup's size: an error of the update the plugin's part asks for is the part's own")
    -- an error after the part freed the window's text widget: the window is
    -- made again as KOReader built it (a freed text widget would end
    -- KOReader at the window's first paint); when even that fails, the
    -- error goes on and no window shows
    local function asBuilt(win)
        return type(win.text_widget) == "table" and not win.text_widget.freed
            and win.definition_widget[1] == win.text_widget and win.definition_height == 100
            and win.height == 300 and win.region == "KOReader's region" and win[1].dimen == "KOReader's region"
            and win.is_html == true and win.definition == "<p>the entry</p>" and win._quran_text_mode == nil
    end
    local makes_fail = 1
    s = sized({ _instantiateScrollWidget = function(self)
        made = made + 1
        if makes_fail > 0 then
            makes_fail = makes_fail - 1
            error("planted in the making of the text widget")
        end
        self.text_widget = textWidget()
    end })
    ran, made = {}, 0
    out = try(DQL.init, s, "a")
    eq(out.ok == true and allFour(out, "init") and ranOnce("init") ~= nil and made == 2 and asBuilt(s), true,
        "guards: the popup's size, an error after the resize freed the text widget: the window as KOReader built it")
    s = sized()
    raise, before_raise, ran = "update", function(dql) dql.text_widget:free() end, {}
    out = try(DQL.init, s)
    raise, before_raise = nil, nil
    eq(out.ok == true and allFour(out, "init") and asBuilt(s), true,
        "guards: the popup's size, KOReader's update freed the text widget, then failed: the window as KOReader built it")
    s = sized({ _instantiateScrollWidget = function() error("planted: no text widget can be made") end })
    ran = {}
    out = try(DQL.init, s)
    eq(out.ok == false and tostring(out[1]):find("planted: no text widget can be made", 1, true) ~= nil
        and ranOnce("init") ~= nil, true,
        "guards: the popup's size, the window cannot be made again either: the error goes on, no window shows")
    eq(logged("DictQuickLookup.init"), 1, "guards: the popup's size: still one line in the log")
    s = sized()
    freed = 0
    koreadersOwn("the popup's size", "init", "DictQuickLookup.init", DQL.init, s)
    eq(freed, 0, "guards: the popup's size: after an error of KOReader's init the plugin's part does not run")

    -- the popup's text mode (Patch 2)
    s = sized()
    ran = {}
    out = try(DQL.update, s, "a")
    c = ranOnce("update")
    eq(c ~= nil and c.n == 2 and c[1] == s and c[2] == "a" and allFour(out, "update"), true,
        "guards: the text mode, nothing failing: KOReader's update runs once, arguments and results passed on")
    eq(s.is_html == false and s.definition == "the entry" and s._quran_text_mode == true, true,
        "guards: the text mode, nothing failing: a prose dictionary shows as text")
    -- an error after the popup was switched to text
    s = sized({ results = { { dict = "one", definition = 5, is_html = true } } })
    ran = {}
    out = try(DQL.update, s, "a")
    c = ranOnce("update")
    eq(out.ok, true, "guards: the text mode, an error in the plugin's part: none reaches the caller")
    eq(c ~= nil and c[2] == "a" and allFour(out, "update"), true,
        "guards: the text mode: KOReader's update still runs once, arguments and results passed on")
    eq(s.is_html == true and s.definition == "<p>the entry</p>", true,
        "guards: the text mode: KOReader's update draws what KOReader had set (HTML, its own text)")
    eq(failures("DictQuickLookup.update"), 1, "guards: the text mode: the failure is counted")
    eq(logged("DictQuickLookup.update"), 1, "guards: the text mode: the log names the patch")
    -- an error after KOReader's update, in the button's label
    s = sized({ button_table = { getButtonById = function() error("planted in the button's label") end } })
    ran = {}
    out = try(DQL.update, s)
    eq(out.ok == true and ranOnce("update") ~= nil and allFour(out, "update")
        and failures("DictQuickLookup.update") == 2, true,
        "guards: the text mode: an error after KOReader's update is counted, the update's results passed on")
    koreadersOwn("the text mode", "update", "DictQuickLookup.update", DQL.update, sized())

    -- a tapped link (Patch 6)
    local rl = { ui = {} }
    local link = { xpointer = "/body/DocFragment[3]/body/p[2]/a.0" }
    local wants, sheets, sheet_fails, note_fails = nil, 0, false, false
    q._markerModule = function()
        return { wants = function() return wants, 2, 255 end,
            show = function()
                sheets = sheets + 1
                if sheet_fails then error("planted in the marker's sheet") end
            end }
    end
    q._setupModule = function()
        return { notePopup = function()
            if note_fails then error("planted in the note popup's rule") end
            return "the plugin's answer"
        end }
    end
    ran = {}
    out = try(RL.onGotoLink, rl, link, "neglect", "allow", "extra")
    c = ranOnce("onGotoLink")
    eq(c ~= nil and c.n == 5 and c[1] == rl and c[2] == link and c[3] == "neglect"
        and c[4] == "the plugin's answer" and c[5] == "extra" and allFour(out, "onGotoLink"), true,
        "guards: a tapped link, nothing failing: KOReader's function runs once, the note popup by the plugin's rule")
    wants = "mark"
    ran = {}
    out = try(RL.onGotoLink, rl, link, "neglect", "allow")
    eq(out.ok == true and out[1] == true and sheets == 1 and #ran == 0, true,
        "guards: a tapped link: an ayah's mark still opens the plugin's sheet and the link is not followed")
    eq(failures("ReaderLink.onGotoLink"), 0, "guards: a tapped link, nothing failing: no failure counted")
    sheet_fails = true
    ran = {}
    out = try(RL.onGotoLink, rl, link, "neglect", "allow", "extra")
    sheet_fails, wants = false, nil
    c = ranOnce("onGotoLink")
    eq(out.ok, true, "guards: a tapped link, an error in the plugin's part: none reaches the caller")
    eq(c ~= nil and c.n == 5 and c[2] == link and c[3] == "neglect" and c[4] == "allow" and c[5] == "extra"
        and allFour(out, "onGotoLink"), true,
        "guards: a tapped link: KOReader's function still runs once with the link as tapped, its results passed on")
    eq(failures("ReaderLink.onGotoLink"), 1, "guards: a tapped link: the failure is counted")
    eq(logged("ReaderLink.onGotoLink"), 1, "guards: a tapped link: the log names the patch")
    note_fails = true
    ran = {}
    out = try(RL.onGotoLink, rl, link, "neglect", "allow")
    note_fails = false
    c = ranOnce("onGotoLink")
    eq(out.ok == true and c ~= nil and c[4] == "allow", true,
        "guards: a tapped link: an error in the note popup's rule leaves KOReader's own answer")
    apply(failing("planted at the link's first step"))
    ran = {}
    out = try(RL.onGotoLink, rl, link, "neglect", "allow")
    apply(q)
    eq(out.ok == true and ranOnce("onGotoLink") ~= nil and failures("ReaderLink.onGotoLink") == 3, true,
        "guards: a tapped link: an error at the part's first step, the link is followed")
    koreadersOwn("a tapped link", "onGotoLink", "ReaderLink.onGotoLink", RL.onGotoLink, rl, link)
    q._markerModule, q._setupModule = nil, nil

    -- the page's drawing (the header and the marks, drawn after KOReader's page)
    local view = { paintTo = stock("paintTo") }
    local drawn, draw_fails = {}, false
    local reader = instance({ ui = { document = {}, dictionary = rdict, view = view },
        _header_overlay_enabled = true,
        _drawHeaderOverlay = function(_, bb, x, y)
            drawn[#drawn + 1] = { bb, x, y, #ran }
            if draw_fails then error("planted in the header's drawing") end
        end,
        _marksModule = function() return nil end })
    reader:_setupHeaderOverlay()
    ran = {}
    out = try(view.paintTo, view, "bb", 3, 4, "extra")
    c = ranOnce("paintTo")
    eq(c ~= nil and c.n == 5 and c[1] == view and c[2] == "bb" and c[3] == 3 and c[4] == 4 and c[5] == "extra", true,
        "guards: the page's drawing, nothing failing: KOReader's paint runs once with its arguments")
    eq(allFour(out, "paintTo"), true, "guards: the page's drawing: all that KOReader's paint returns is passed on")
    eq(#drawn == 1 and drawn[1][1] == "bb" and drawn[1][2] == 3 and drawn[1][3] == 4 and drawn[1][4] == 1, true,
        "guards: the page's drawing, nothing failing: the header is drawn after KOReader's page")
    eq(failures("ReaderView.paintTo"), 0, "guards: the page's drawing, nothing failing: no failure counted")
    draw_fails = true
    for _ = 1, 3 do
        ran = {}
        out = try(view.paintTo, view, "bb", 3, 4)
    end
    draw_fails = false
    eq(out.ok, true, "guards: the page's drawing, an error in the plugin's part: none reaches the caller")
    eq(ranOnce("paintTo") ~= nil and allFour(out, "paintTo"), true,
        "guards: the page's drawing: KOReader's paint still runs once, its results passed on")
    eq(failures("ReaderView.paintTo"), 3, "guards: the page's drawing: three failing paints are counted")
    eq(logged("ReaderView.paintTo"), 1, "guards: the page's drawing: and logged once")
    drawn = {}
    koreadersOwn("the page's drawing", "paintTo", "ReaderView.paintTo", view.paintTo, view, "bb", 3, 4)
    eq(#drawn, 0, "guards: the page's drawing: after an error of KOReader's paint the header is not drawn")

    -- the language question: an instance whose init did not get as far as its settings
    local bare = setmetatable({ ui = {} }, { __index = Q })
    out = try(bare.supportsLanguage, bare, "ar")
    eq(out.ok == true and out[1] == false, true,
        "guards: supportsLanguage without settings: an answer (false) and no error")
    out = try(q.supportsLanguage, q, "ar")
    eq(out.ok == true and out[1] == true, true, "guards: supportsLanguage with settings: Arabic is the plugin's")

    -- the status bar's text
    local foot_fails = false
    local foot = instance({ _getJuzFooterString = function()
        if foot_fails then error("planted in the status bar's text") end
        return "Juz 3"
    end })
    footerOf(foot)
    out = try(foot.additional_footer_content_func)
    eq(out.ok == true and out[1] == "Juz 3", true, "guards: the status bar's text, nothing failing: the text")
    foot_fails = true
    out = try(foot.additional_footer_content_func)
    try(foot.additional_footer_content_func)
    eq(out.ok == true and out[1] == nil, true,
        "guards: the status bar's text, an error in it: no text and no error")
    eq(failures("the status bar's text") == 2 and logged("the status bar's text") == 1, true,
        "guards: the status bar's text: counted twice, logged once")

    -- the word buttons' test, which KOReader's own layout asks
    local specs, info_fails = {}, false
    local words = instance({ ui = { document = {}, dictionary = { addToDictButtons = function(_, spec)
            specs[#specs + 1] = spec
        end } },
        _popupWordInfo = function()
            if info_fails then error("planted in the reading of the entry") end
            return "root", "2:255:3"
        end })
    words:_registerWordStudyDictButton()
    out = try(specs[1].show_func, {})
    local out3 = try(specs[3].show_func, {})
    eq(#specs == 3 and out.ok == true and out[1] == true and out3.ok == true and out3[1] == true, true,
        "guards: the word buttons, nothing failing: a word with a root and a place shows them")
    info_fails = true
    out = try(specs[1].show_func, {})
    out3 = try(specs[3].show_func, {})
    eq(out.ok == true and out[1] == false and out3.ok == true and out3[1] == false, true,
        "guards: the word buttons, an error in the reading of the entry: no button and no error")
    eq(failures("the word buttons") == 2 and logged("the word buttons") == 1, true,
        "guards: the word buttons: counted twice, logged once")

    -- one line for each patch that failed, and none for another
    eq(#guardLines(), 11, "guards: eleven places failed in this block, eleven lines in the log")
    package.loaded["apps/reader/modules/readerdictionary"] = keep_rd
    package.loaded["apps/reader/modules/readerlink"] = keep_rl
end)() end

-- _findSurahForPosition: DOM-order rewrite (owner repro 2026-07-16 —
-- clamped TOC pages credited surah 83/84 for presses in surah 80;
-- popup keyed "Al-Inshiqaq 31" and fuzzy-matched ayah 1)
do
local tchunk = "logger = { dbg = function() end }\n"
    .. "extractSurahInfo = function(t)\n"
    .. "    local n = t:match('(%d+)')\n"
    .. "    return n and tonumber(n) or nil, t\n"
    .. "end\n"
    .. "local Quran = {}\n"
    .. extract("function Quran:_findSurahForPosition(pos)",
               "--- Called during word selection")
    .. "\nreturn Quran\n"
local TS = assert(loadstring(tchunk))()
-- clamp simulation: every TOC page says 10 (the pagination frontier),
-- xpointers carry the true DOM order
local ts_entries = {
    { title = "80 Abasa", page = 10, xpointer = 1 },
    { title = "81 At-Takwir", page = 10, xpointer = 5 },
    { title = "83 Al-Mutaffifin", page = 10, xpointer = 8 },
}
local tsq = {
    _findSurahForPosition = TS._findSurahForPosition,
    ui = {
        toc = { fillToc = function() end, toc = ts_entries,
                cleanUpTocTitle = function(_, t) return t end },
        document = {
            compareXPointers = function(_, a, b)
                if a == b then return 0 end
                return b > a and 1 or -1
            end,
            getPageFromXPointer = function() return 10 end,
        },
    },
}
eq(tsq:_findSurahForPosition(3), 80,
    "surah-pos: DOM order immune to the page clamp (was 83)")
eq(tsq:_findSurahForPosition(9), 83,
    "surah-pos: later position resolves the later surah")
eq(tsq:_findSurahForPosition(1), 80,
    "surah-pos: press exactly at the surah header counts as inside it")
tsq.ui.document.compareXPointers = nil
eq(tsq:_findSurahForPosition(3), 83,
    "surah-pos: page-only fallback keeps working (clamped = old behavior)")
ts_entries[2].xpointer = nil  -- mixed: one entry page-only
tsq.ui.document.compareXPointers = function(_, a, b)
    if a == b then return 0 end
    return b > a and 1 or -1
end
eq(tsq:_findSurahForPosition(3), 81,
    "surah-pos: page-only entry may still over-credit under clamp"
    .. " (per-entry fallback, documented limit)")
eq(tsq:_findSurahForPosition(9), 83,
    "surah-pos: mixed toc, later press unaffected")
end

-- _findSurahForPage: current-page queries ride the DOM-order path
-- (owner repro 2026-07-16 №2: header/browser said Al-Buruj on
-- At-Takwir's first page — clamped TOC pages, exposed once F4's
-- pre-render margin removed the accidental post-load re-render)
do
local pchunk = "logger = { dbg = function() end }\n"
    .. "extractSurahInfo = function(t)\n"
    .. "    local n = t:match('(%d+)')\n"
    .. "    return n and tonumber(n) or nil, t\n"
    .. "end\n"
    .. "local Quran = {}\n"
    .. extract("function Quran:_findSurahForPosition(pos)",
               "--- Called during word selection")
    .. extract("function Quran:_findSurahForPage(pageno)",
               "--- Current hizb")
    .. "\nreturn Quran\n"
local PS = assert(loadstring(pchunk))()
-- clamp simulation: reader is on At-Takwir (81), page 20; the TOC pages
-- of every later surah CLAMP to 20 (the pagination frontier), so the
-- page scan credits 85 — the DOM order must win for the current page
local ps_entries = {
    { title = "80 Abasa", page = 18, xpointer = 1 },
    { title = "81 At-Takwir", page = 20, xpointer = 5 },
    { title = "82 Al-Infitar", page = 20, xpointer = 8 },
    { title = "84 Al-Inshiqaq", page = 20, xpointer = 10 },
    { title = "85 Al-Buruj", page = 20, xpointer = 12 },
}
local psq = {
    _findSurahForPosition = PS._findSurahForPosition,
    _findSurahForPage = PS._findSurahForPage,
    ui = {
        toc = { fillToc = function() end, toc = ps_entries,
                cleanUpTocTitle = function(_, t) return t end },
        document = {
            getCurrentPage = function() return 20 end,
            getXPointer = function() return 6 end,  -- inside At-Takwir
            compareXPointers = function(_, a, b)
                if a == b then return 0 end
                return b > a and 1 or -1
            end,
            getPageFromXPointer = function() return 20 end,
        },
    },
}
eq(psq:_findSurahForPage(20), 81,
    "surah-page: current page rides DOM order (was 85 / Al-Buruj)")
eq(psq:_findSurahForPage(18), 80,
    "surah-page: non-current page keeps the page scan")
psq.ui.document.getXPointer = nil
eq(psq:_findSurahForPage(20), 85,
    "surah-page: no view xpointer -> page scan (documented clamp limit)")
ps_entries[5].page = 2        -- validateAndFixToc corruption
ps_entries[5].orig_page = 22  -- the real page, beyond the current one
eq(psq:_findSurahForPage(20), 84,
    "surah-page: orig_page beats a fixer-corrupted page in the scan")
end

-- Q10: unified juz/hizb page detection. juzForSurahAyah / hizbForSurahAyah
-- map a book (surah, ayah) to its juz/hizb via the Hafs-numbered boundary
-- tables; _pageJuzHizb keys off the LAST visible ayah (so a boundary that
-- starts mid-page transitions ON that page, not one page late as a view-TOP
-- read did) and stars a page where the FIRST and LAST visible ayahs fall in
-- different juz/hizb (old+new content share the page). Replaces the
-- page-number scan + getPageFromXPointer resolution that clamped at the
-- frontier (owner repro 2026-07-21: juz 27 on Al-Mujadila's page, hizb out
-- of sync, no asterisks).
do
local jhchunk = "logger = { dbg = function() end, info = function() end }\n"
    .. extract("local JUZ_BOUNDARIES = {", "-- Juz Arabic names")
    .. extract("local HIZB_BOUNDARIES = {", "-- Rub' al-hizb boundaries")
    .. extract("local RUB_BOUNDARIES = {", "-- One-line warning")
    .. "local Quran = {}\n"
    .. extract("local function juzForSurahAyah", "function Quran:_getCurrentJuz")
    .. "\nreturn { juzFor = juzForSurahAyah, hizbFor = hizbForSurahAyah,"
    .. " rubFor = rubForSurahAyah, rubMarker = rubMarker,"
    .. " manzilFor = manzilForSurahAyah, rukuFor = rukuForSurahAyah, Quran = Quran }\n"
local JH = assert(loadstring(jhchunk))()
local juzFor, hizbFor, rubFor, rubMarker = JH.juzFor, JH.hizbFor, JH.rubFor, JH.rubMarker
local manzilFor, rukuFor = JH.manzilFor, JH.rukuFor

-- pure boundary maps
eq(juzFor(1, 1), 1, "juz-map: Al-Fatihah 1 = juz 1")
eq(juzFor(2, 141), 1, "juz-map: 2:141 still juz 1 (before 2:142)")
eq(juzFor(2, 142), 2, "juz-map: 2:142 = juz 2 (exact boundary)")
eq(juzFor(58, 1), 28, "juz-map: Al-Mujadila 58:1 = juz 28")
eq(juzFor(78, 1), 30, "juz-map: An-Naba 78:1 = juz 30 (last)")
eq(hizbFor(1, 1), 1, "hizb-map: Al-Fatihah 1 = hizb 1")
eq(hizbFor(2, 74), 1, "hizb-map: 2:74 still hizb 1 (before 2:75)")
eq(hizbFor(2, 75), 2, "hizb-map: 2:75 = hizb 2 (exact boundary)")
eq(hizbFor(58, 1), 55, "hizb-map: 58:1 = hizb 55 (juz 28's first hizb)")
eq(hizbFor(87, 1), 60, "hizb-map: 87:1 = hizb 60 (last boundary)")
eq(hizbFor(114, 6), 60, "hizb-map: past the last boundary stays hizb 60")
-- rub' (quarter-hizb, 1–240): every hizb start is also a rub start
eq(rubFor(1, 1), 1, "rub-map: 1:1 = rub 1")
eq(rubFor(2, 25), 1, "rub-map: 2:25 still rub 1 (before 2:26)")
eq(rubFor(2, 26), 2, "rub-map: 2:26 = rub 2 (¼ of hizb 1)")
eq(rubFor(2, 75), 5, "rub-map: 2:75 = rub 5 (= hizb 2 start)")
eq(rubFor(100, 9), 240, "rub-map: 100:9 = rub 240 (last)")
-- rubMarker: blank at the hizb start, bare "۞ ¼/½/¾" inside (a standalone
-- dot-joined segment, no leading space)
eq(rubMarker(1), "", "rub-marker: hizb start (quarter 0) shows nothing")
eq(rubMarker(2), "\219\158 \194\188", "rub-marker: quarter 1 = ۞ ¼")
eq(rubMarker(3), "\219\158 \194\189", "rub-marker: quarter 2 = ۞ ½")
eq(rubMarker(4), "\219\158 \194\190", "rub-marker: quarter 3 = ۞ ¾")
eq(rubMarker(5), "", "rub-marker: next hizb start (quarter 0) shows nothing")
eq(rubMarker(nil), "", "rub-marker: nil rub -> empty")
-- manzil (1–7, coarse, all boundaries on surah starts)
eq(manzilFor(1, 1), 1, "manzil-map: Al-Fatihah 1 = manzil 1")
eq(manzilFor(4, 176), 1, "manzil-map: 4:176 still manzil 1 (before 5:1)")
eq(manzilFor(5, 1), 2, "manzil-map: 5:1 = manzil 2 (exact boundary)")
eq(manzilFor(50, 1), 7, "manzil-map: 50:1 = manzil 7 (last boundary)")
eq(manzilFor(114, 6), 7, "manzil-map: past the last boundary stays manzil 7")
-- ruku (map returns the GLOBAL index; display uses the in-surah 3rd field)
eq(rukuFor(1, 1), 1, "ruku-map: Al-Fatihah = global ruku 1")
eq(rukuFor(2, 1), 2, "ruku-map: 2:1 = global ruku 2 (surah 2's first)")
eq(rukuFor(2, 7), 2, "ruku-map: 2:7 still global ruku 2 (before 2:8)")
eq(rukuFor(2, 8), 3, "ruku-map: 2:8 = global ruku 3")
eq(rukuFor(114, 1), 558, "ruku-map: 114:1 = global ruku 558 (last)")

-- _pageJuzHizb: key off the LAST ayah + star on transition pages, juz and
-- hizb from the same range so they never drift.
local RANGE
local q = {
    _pageJuzHizb = JH.Quran._pageJuzHizb,
    _warshToHafs = function(_, _s, a) return a end,   -- Hafs identity
    _actionsModule = function()
        return { visibleAyahRange = function() return RANGE[1], RANGE[2], RANGE[3] end }
    end,
    ui = { document = { getCurrentPage = function() return RANGE.page end } },
}
local function pjh(surah, first, last, page)
    RANGE = { surah, first, last, page = page }
    q._cached_jh_pageno = nil   -- force recompute
    return q:_pageJuzHizb()
end

-- mid-surah juz boundary (juz 2 at 2:142): the marker page carries old (top)
-- AND new (bottom) content -> transition HERE (last ayah wins), starred.
local r = pjh(2, 139, 146, 100)
eq(r.juz, 2, "pjh: mid-page juz boundary transitions on the marker page (last ayah)")
eq(r.juz_star, true, "pjh: mid-page juz boundary is a starred transition page")
eq(r.hizb, 3, "pjh: hizb tracks the same range (2:146 = hizb 3)")
eq(r.hizb_star, true, "pjh: hizb also starred across the 2:142 boundary")
eq(r.rub, 9, "pjh: rub' from the last ayah (2:146 = rub 9 = hizb 3 start)")
-- manzil (coarse, no transition here) and ruku (in-surah number, transitions
-- across the 2:142 ruku boundary — last ayah 2:146 sits in ruku 17)
eq(r.manzil, 1, "pjh: manzil tracks the same range (2:146 = manzil 1)")
eq(r.manzil_star, false, "pjh: no manzil star mid-manzil")
eq(r.ruku, 17, "pjh: ruku is the in-surah number of the last ayah (2:142 = ruku 17)")
eq(r.ruku_star, true, "pjh: ruku starred across the 2:142 ruku boundary")
-- rub' from the last ayah, non-start quarter -> ۞ ¼
eq(rubMarker(pjh(2, 26, 40, 101).rub), "\219\158 \194\188",
    "pjh: rub' marker rides the last ayah (2:26–40 = rub 2 = ¼)")

-- page fully before the boundary: no transition, no star
r = pjh(2, 130, 141, 99)
eq(r.juz, 1, "pjh: page before the boundary stays juz 1")
eq(r.juz_star, false, "pjh: no star when first and last share a juz")

-- surah-start juz boundary (juz 28 at 58:1, a clean new page): first ayah is
-- already juz 28 -> shows 28 with NO star; hizb in sync (55, no star)
r = pjh(58, 1, 6, 500)
eq(r.juz, 28, "pjh: surah-start juz shows on its first page (was juz 27, one late)")
eq(r.juz_star, false, "pjh: no star when the boundary is the page's first ayah")
eq(r.hizb, 55, "pjh: hizb in sync with juz on the surah-start page")
eq(r.hizb_star, false, "pjh: hizb not starred on the clean new page")
eq(r.manzil, 7, "pjh: manzil 7 on the surah-58 page (past the last boundary)")
eq(r.ruku, 1, "pjh: ruku 1 (in-surah) on 58:1–6, before 58:7")
eq(r.ruku_star, false, "pjh: ruku not starred within one ruku")

-- anchorless book (no ayah): coarse juz + manzil from the surah, no
-- hizb/ruku/star (those need a real ayah anchor)
r = pjh(2, nil, nil, 50)
eq(r.juz, 1, "pjh: anchorless book falls back to a coarse juz from the surah")
eq(r.hizb, nil, "pjh: no hizb without a real ayah anchor")
eq(r.manzil, 1, "pjh: anchorless book still gets a coarse manzil from the surah")
eq(r.ruku, nil, "pjh: no ruku without a real ayah anchor")
end

-- Mushaf page in the header: top-of-screen label vs bottom-of-screen label
-- from the EPUB page map — same = one number, different = "top/bottom"
-- range. Local positions, so no lazy-pagination clamp. Digits follow the
-- surah script.
do
local mchunk = extract("local function toArabicIndic", "--- Format a juz number")
    .. "local Quran = {}\n"
    .. extract("function Quran:_mushafPageString", "--- Build and paint the header overlay")
    .. "\nreturn { Quran = Quran, ar = toArabicIndic }\n"
local MP = assert(loadstring(mchunk))()
local function mk(top, bottom, haspm, fmt)
    return {
        _mushafPageString = MP.Quran._mushafPageString,
        settings = { readSetting = function(_, _k, default) return fmt or default end },
        ui = { document = {
            hasPageMap = function() return haspm ~= false end,
            getXPointer = function() return "xp" end,
            getPageMapXPointerPageLabel = function() return top end,
            getPageMapCurrentPageLabel = function() return bottom end,
        } },
    }
end
-- default format = arabic (Arabic-Indic digits)
eq(mk("603", "604"):_mushafPageString(),
    MP.ar(603) .. "\226\128\147" .. MP.ar(604),
    "page-hdr: straddle shows a DASHED top–bottom range (ND-7: / read as a fraction)")
eq(mk("604", "604"):_mushafPageString(), MP.ar(604),
    "page-hdr: within one mushaf page shows a single number")
-- latin format
eq(mk("603", "604", nil, "latin"):_mushafPageString(), "603\226\128\147604",
    "page-hdr: latin format renders ASCII digits")
-- labelled formats add a prefix
eq(mk("604", "604", nil, "latin_with_label"):_mushafPageString(), "p. 604",
    "page-hdr: latin_with_label prefixes 'p. '")
eq(mk("604", "604", nil, "arabic_with_label"):_mushafPageString(), "\216\181 " .. MP.ar(604),
    "page-hdr: arabic_with_label prefixes 'ص '")
-- guards
eq(mk("604", "604", false):_mushafPageString(), nil,
    "page-hdr: no page map -> nil (feature stays hidden)")
eq(mk(nil, nil):_mushafPageString(), nil,
    "page-hdr: page map present but no labels -> nil")
eq(mk(nil, "604", nil, "latin"):_mushafPageString(), "604",
    "page-hdr: missing top label degrades to the bottom label")
-- ND-7: the header's center slot gates on a live surah — cover and
-- front-matter pages (no current surah) must show no page indicator
local hsrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
eq(hsrc:find("self:_getCurrentSurah() and self:_mushafPageString()", 1, true)
    ~= nil, true, "page-hdr: front matter shows no page (ND-7 gate)")
end

-- 2026-11-20: the top bar's switch and its font size no longer nudge the
-- top margin (the ND-6 raise to 5 never fired at KOReader's stock 15 and
-- did not last). They hand over to the Setup module, which asks the
-- reader when the open book's top margin is too small for the bar.
do
local nchunk = "local logger = { info = function() end }\n"
    .. "local Quran = {}\n"
    .. extract("function Quran:_askHeaderMargin",
               "-- ---------------------------------------------------------------------------")
    .. "\nreturn Quran\n"
local NQ = assert(loadstring(nchunk))()
local asked = 0
local function mkq(is_quran, fail)
    return {
        _askHeaderMargin = NQ._askHeaderMargin,
        _is_quran_book = is_quran,
        _setupModule = function()
            return { askTopMargin = function()
                if fail then error("boom") end
                asked = asked + 1
            end }
        end,
    }
end
mkq(true):_askHeaderMargin()
eq(asked, 1, "bar-ask: in a Quran book the Setup module is asked")
mkq(false):_askHeaderMargin()
eq(asked, 1, "bar-ask: outside a Quran book nothing is asked")
eq(pcall(NQ._askHeaderMargin, mkq(true, true)), true, "bar-ask: a fault in the question cannot raise")
eq(src:find("_nudgeHeaderMargin", 1, true), nil, "bar-ask: the old nudge is gone from main.lua")
do
    -- the menu's switch asks only when switching on; the font size asks
    -- after it is saved
    local a = src:find('text = _("Show header bar")', 1, true)
    local b = src:find('text = _("Show juz")', a, true)
    local row = src:sub(a, b)
    eq(row:find("if on then self:_askHeaderMargin() end", 1, true) ~= nil, true,
        "bar-ask: the menu's switch asks when it switches the bar on")
    local f = src:find('title_text = _("Header font size")', 1, true)
    local saved = src:find('saveSetting("header_font_size", spin.value)', f, true)
    local ask = src:find("self:_askHeaderMargin()", f, true)
    eq(saved ~= nil and ask ~= nil and saved < ask and ask - saved < 400, true,
        "bar-ask: a new font size asks, after it is saved")
end
-- the quick panel's and the gesture's toggle: asks on OFF to ON only
local asks = 0
local sq = {
    settings = (function()
        local store = {}
        return {
            isTrue = function(_, k) return store[k] == true end,
            saveSetting = function(_, k, v) store[k] = v end,
            flush = function() end,
        }
    end)(),
    _askHeaderMargin = function(q)
        -- the bar is on by the time the question is asked
        eq(q.settings:isTrue("show_header_overlay"), true, "bar-ask: the toggle saves the bar on first")
        asks = asks + 1
    end,
}
QA.toggleHeader(sq)          -- off to on
eq(asks, 1, "bar-ask: the toggle's switch-ON asks")
QA.toggleHeader(sq)          -- on to off
eq(asks, 1, "bar-ask: switch-OFF asks nothing")
end

-- Status-bar string assembly: manzil · juz · hizb · rub' · ruku · surah are
-- STANDALONE dot-joined segments (owner 2026-07-21) — coarse→fine, the rub'
-- is no longer glued to the hizb, and a blank rub marker (hizb start) is
-- skipped. manzil leads (widest) and ruku (the ع unit) trails the rub'.
do
local dchunk = "local SURAH_NAMES = { [2] = 'Al-Baqarah' }\n"
    .. "local SURAH_NAMES_ARABIC = { [2] = 'AR' }\n"
    .. "local BD = { wrap = function(s) return s end }\n"
    .. extract("local function toArabicIndic", "--- Format a juz number")
    .. extract("-- Rub' quarter marker", "--- Current juz/hizb for the page")
    .. "local Quran = {}\n"
    .. extract("function Quran:_buildDisplayString", "--- Get current surah number")
    .. "\nreturn { Quran = Quran, manzilSeg = manzilSegment, rukuSeg = rukuSegment,"
    .. " ar = toArabicIndic }\n"
local D = assert(loadstring(dchunk))()
-- segment formatters, both scripts (extracted live from main.lua)
eq(D.manzilSeg(3, false, false), "Manzil 3", "manzil-seg: latin")
eq(D.manzilSeg(3, true, false), "\217\133\217\134\216\178\217\132 " .. D.ar(3),
    "manzil-seg: arabic منزل ٣")
eq(D.manzilSeg(3, false, true), "Manzil 3*", "manzil-seg: star on transition")
eq(D.manzilSeg(nil, false, false), nil, "manzil-seg: nil manzil -> nil")
eq(D.rukuSeg(5, false, false), "Ruku 5", "ruku-seg: latin")
eq(D.rukuSeg(5, true, false), "\216\185 " .. D.ar(5), "ruku-seg: arabic ع ٥")
eq(D.rukuSeg(5, false, true), "Ruku 5*", "ruku-seg: star on transition")
eq(D.rukuSeg(nil, false, false), nil, "ruku-seg: nil ruku -> nil")
local q = {
    _buildDisplayString = D.Quran._buildDisplayString,
    _getCurrentJuz = function() return 1, false end,
    _getCurrentSurah = function() return 2 end,
    _getCurrentManzil = function() return nil end,
    _getCurrentRuku = function() return nil end,
    _formatJuzString = function(_, juz) return "Juz " .. juz, false end,  -- Latin
}
local opts = { juz_display = "number_latin", show_juz = true, show_hizb = true,
    show_rub = true, show_surah = true, surah_display = "latin" }
q._getCurrentHizb = function() return 1, false, 2 end   -- hizb 1, rub 2 = ¼
eq(q:_buildDisplayString(opts), "Juz 1 · Hizb 1 · \219\158 \194\188 · Al-Baqarah",
    "bar: juz · hizb · rub' · surah are separate dot-joined segments")
q._getCurrentHizb = function() return 1, false, 1 end   -- rub 1 = hizb start = blank
eq(q:_buildDisplayString(opts), "Juz 1 · Hizb 1 · Al-Baqarah",
    "bar: blank rub' (hizb start) adds no segment")
opts.show_rub = false
q._getCurrentHizb = function() return 1, false, 2 end
eq(q:_buildDisplayString(opts), "Juz 1 · Hizb 1 · Al-Baqarah",
    "bar: rub' off -> no rub segment even mid-hizb")
-- independent toggles: each item can be dropped on its own
opts.show_juz = false
eq(q:_buildDisplayString(opts), "Hizb 1 · Al-Baqarah",
    "bar: juz OFF but hizb ON still shows hizb (independent)")
opts.show_hizb, opts.show_surah = false, true
eq(q:_buildDisplayString(opts), "Al-Baqarah",
    "bar: only surah left -> just the surah")
opts.show_surah = false
eq(q:_buildDisplayString(opts), nil,
    "bar: nothing enabled -> nil (no footer content)")
-- manzil leads and ruku trails rub' in the full coarse→fine chain
q._getCurrentManzil = function() return 3, false end
q._getCurrentRuku = function() return 5, false end
q._getCurrentHizb = function() return 1, false, 2 end   -- rub 2 = ¼
local full = { juz_display = "number_latin", surah_display = "latin",
    show_manzil = true, show_juz = true, show_hizb = true, show_rub = true,
    show_ruku = true, show_surah = true }
eq(q:_buildDisplayString(full),
    "Manzil 3 · Juz 1 · Hizb 1 · \219\158 \194\188 · Ruku 5 · Al-Baqarah",
    "bar: manzil leads, ruku trails rub' — full coarse→fine chain")
-- each new metric is independent
eq(q:_buildDisplayString({ juz_display = "number_latin", surah_display = "latin",
    show_manzil = true }), "Manzil 3", "bar: manzil alone (all else off)")
eq(q:_buildDisplayString({ juz_display = "number_latin", surah_display = "latin",
    show_ruku = true }), "Ruku 5", "bar: ruku alone (the ع unit, all else off)")
end

-- Content-first enumeration (D-R2-2): StarDict .idx parser + ayah-key
-- grouping, extracted live from main.lua
do
local ichunk = extract("local SURAH_NAMES = {", "local SURAH_NAMES_ARABIC")
    .. extract("-- Reverse lookup: surah name -> surah number",
               "--- Normalize Arabic for surah-name matching")
    .. extract("local function parseStarDictIdx(data)",
               "--- Resolve an enabled dictionary bookname")
    .. "\nreturn { parse = parseStarDictIdx, keyinfo = ayahKeyInfo,"
    .. " group = groupAyahKeys }\n"
local IDX = assert(loadstring(ichunk))()

local function be32(n)
    return string.char(math.floor(n / 16777216) % 256,
        math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
end
local function idxrec(word, off, size)
    return word .. "\0" .. be32(off) .. be32(size)
end
local idx_blob = idxrec("Al-Baqarah 6", 0, 10) .. idxrec("Al-Baqarah 7", 0, 10)
    .. idxrec("002:006", 0, 10)           -- legacy synonym key, same entry
    .. idxrec("Al-Baqarah 8", 10, 70000)  -- multi-byte size
    .. idxrec("Al-Fatihah", 80010, 4)     -- bare surah-name key (overview)
    .. idxrec("junk key", 99, 1)          -- foreign dict key
local recs = IDX.parse(idx_blob)
eq(#recs, 6, "idx: parses all records")
eq(recs[4].offset, 10, "idx: 32-bit BE offset")
eq(recs[4].size, 70000, "idx: 32-bit BE size crosses byte boundaries")
local is_, ia_ = IDX.keyinfo("Al-Baqarah 255")
eq(is_ .. ":" .. ia_, "2:255", "idx: surah-name ayah key")
is_, ia_ = IDX.keyinfo("002:006")
eq(is_ .. ":" .. ia_, "2:6", "idx: legacy zero-padded key")
is_, ia_ = IDX.keyinfo("Al-Fatihah")
eq(is_ .. ":" .. tostring(ia_), "1:nil", "idx: bare surah-name key")
eq(IDX.keyinfo("junk key"), nil, "idx: foreign key ignored")
local iditems, idby = IDX.group(recs)
eq(#iditems, 3, "idx: synonym + covered-ayah keys collapse to one item")
eq(iditems[1].surah, 1, "idx: mushaf order (bare-name item first)")
eq(iditems[2].a1 .. "-" .. iditems[2].a2, "6-7", "idx: group covered range")
eq(iditems[3].a1, 8, "idx: single-ayah item")
eq(idby[2], 2, "idx: per-surah item count")

-- real .idx round trips (gated on local availability)
local fidx = io.open(DATA_ROOT .. "/output/stardict/quran_qpc_en.idx", "rb")
if fidx then
    local blob = fidx:read("*a"); fidx:close()
    -- 111544 since 2026-11-20: +64 word entries, the Quran text in the
    -- King Fahd Complex's newest spelling (Hafs data v2.0: the word kalla
    -- without its stretching character; Warsh data v2.1, without three
    -- sajdah signs that its printed edition does not have). The spellings
    -- of the books made before stay headwords.
    -- 111480 since 2026-11-17: +14,415 entries for the words the entries
    -- themselves show (every lemma under its own spelling and under
    -- "lemma:" plus the lemma, every root, every grammar term), so that a
    -- lookup or a link tap inside the dictionary popup opens the right
    -- entry. The 97,065 word entries are unchanged. 97065 since 2026-11-11:
    -- +24 headwords, the words beside a sajdah sign keyed without the sign
    -- (KOReader selects the sign as a word of its own). 97041 since the
    -- 2026-07-18 Warsh synonym layer (+25,642 headwords in the KFGQPC Warsh
    -- EPUB encoding; was 71399 after the L2 lemma rebuild).
    eq(#IDX.parse(blob), 111544, "idx: real word-dict idx fully parsed")
else
    harness.skip("idx: the word dictionary's count (no output/stardict/quran_qpc_en.idx in the book repository)")
end
-- the asbab dictionary as the book repository builds it (never the copy a
-- reader has installed: the result must not depend on a KOReader profile)
local aidx = io.open(DATA_ROOT
    .. "/output/tafseer_dictionary/asbab-wahidi/quran_asbab_wahidi.idx", "rb")
if aidx then
    local blob = aidx:read("*a"); aidx:close()
    local arecs = IDX.parse(blob)
    local aitems = IDX.group(arecs)
    eq(#arecs, 398, "idx-asbab: all 398 keys parsed (built dict)")
    eq(#aitems, 329, "idx-asbab: 329 occasion groups")
    eq(aitems[1].surah, 1, "idx-asbab: first occasion in Al-Fatihah")
else
    harness.skip("idx-asbab tests (no output/tafseer_dictionary/asbab-wahidi/quran_asbab_wahidi.idx in the book repository)")
end
end

-- quran_roots: pure helpers
local QR = dofile(PLUGIN_DIR .. "/quran_roots.lua")

eq(QR.parseRootFromDefinition('lemma: \226\128\142x \194\183 root: \226\128\142\216\185-\216\176-\216\168</span>'),
    "عذب", "roots: parse root after lemma (LRM + dashes stripped)")
eq(QR.parseRootFromDefinition("root: ت-ر-ب\n"), "ترب", "roots: parse without LRM")
eq(QR.parseRootFromDefinition("<p>no root line</p>"), nil, "roots: absent -> nil")
eq(QR.dashRoot("عذب"), "ع-ذ-ب", "roots: dashRoot inserts dashes")
eq(QR.dashRoot("ع-ذ-ب"), "ع-ذ-ب", "roots: dashRoot keeps dashed input")

local hws = QR.markTop3({
    { seq = 1, quran_freq = 0 },
    { seq = 2, quran_freq = 43 },
    { seq = 3, quran_freq = 322 },
    { seq = 4, quran_freq = 43 },
    { seq = 5, quran_freq = 1 },
})
eq(hws[3].top3, true, "roots: top3 marks highest freq")
eq(hws[2].top3, true, "roots: top3 tie broken by seq (earlier wins)")
eq(hws[4].top3, true, "roots: top3 third slot")
eq(hws[5].top3, nil, "roots: fourth-ranked not marked")
eq(hws[1].top3, nil, "roots: freq-0 never marked")

local rendered = QR.renderEntryText({
    definition = "Punishment. (S, O.) Long apparatus text.",
    definition_short = "Punishment, cleaned.",
    quran_freq = 322,
    form_no = "2",
    clauses = { { marker = "1", text = "first sense" },
                { marker = "2", text = "second sense" } },
    sigla = { "S", "ZZ" },
    sigla_names = { S = "aṣ-Ṣiḥāḥ" },
}, "عذب")
eq(rendered:find("×322", 1, true) ~= nil, true, "roots: render includes freq")
eq(rendered:find("Punishment, cleaned.", 1, true) ~= nil, true,
    "roots: cleaned first sense leads")
eq(rendered:find("Punishment, cleaned.", 1, true)
    < rendered:find("Long apparatus", 1, true), true,
    "roots: full text comes after the summary")
eq(rendered:find("\239\191\1782. \239\191\179second sense", 1, true) ~= nil, true,
    "roots: multi-clause entries get the numbered sense map (bolded markers)")
eq(rendered:find("\239\191\178Full entry %(Lane%):") ~= nil, true,
    "roots: full text under a labeled section")
eq(rendered:find("S = aṣ-Ṣiḥāḥ", 1, true) ~= nil, true, "roots: render decodes sigla")
eq(rendered:find("ZZ", 1, true) ~= nil, true, "roots: unknown siglum kept as code")
eq(rendered:sub(1, 3), "\239\191\177", "roots: render starts with PTF header")
eq(rendered:find("\239\191\178Senses:") ~= nil, true, "roots: section labels PTF-bolded")
-- one clause = a repeat of the opening -> no sense map, definition plain
local single = QR.renderEntryText({
    definition = "Only text.",
    clauses = { { marker = "1", text = "Only text." } },
}, nil)
eq(single:find("Senses:", 1, true), nil, "roots: single clause skips the sense map")
eq(single:find("Full entry", 1, true), nil,
    "roots: no summary -> definition stays unlabeled")
eq(single:find("Only text.", 1, true) ~= nil, true, "roots: definition still rendered")

-- D-R2-1: shared root-list row shape (landing / letter / search)
eq(QR.rootItemText({ arabic = "عذب", gloss = "Punishment" }),
    "ع-ذ-ب · Punishment", "roots-row: dashed root + dominant gloss")
eq(QR.rootItemText({ arabic = "عذب" }), "ع-ذ-ب", "roots-row: glossless root bare")
eq(QR.rootItemMandatory({ top_freq = 322, n = 23 }), "×322",
    "roots-row: Quran count on the right")
eq(QR.rootItemMandatory({ top_freq = 0, n = 7 }), "7",
    "roots-row: freq-0 falls back to entry count")

-- D-R2-1: entity-screen summary lead (frequency-first over top3 marks)
local sum_hws = QR.markTop3({
    { seq = 1, quran_freq = 43, gloss = "sweet" },
    { seq = 2, quran_freq = 0, gloss = "" },
    { seq = 3, quran_freq = 322, gloss = "punishment" },
})
local lead = QR.summaryIndexes(sum_hws)
eq(#lead, 2, "roots-sum: only freq-carrying entries lead")
eq(lead[1], 3, "roots-sum: highest freq first (not seq order)")
eq(lead[2], 1, "roots-sum: second sense follows")
-- a glossless starred row (ربب's رُبَ) yields to glossed siblings
local lead_gl = QR.summaryIndexes(QR.markTop3({
    { seq = 1, quran_freq = 975, gloss = "He was its lord" },
    { seq = 2, quran_freq = 975, gloss = "" },
    { seq = 3, quran_freq = 975, gloss = "A lord, a possessor" },
}))
eq(#lead_gl, 2, "roots-sum: glossless starred row never leads")
eq(lead_gl[1], 1, "roots-sum: glossed rows keep freq/seq order")
local lead0 = QR.summaryIndexes({
    { seq = 1, quran_freq = 0 },
    { seq = 2, quran_freq = 0, gloss = "a tree" },
})
eq(#lead0, 1, "roots-sum: freq-0 root leads with one entry")
eq(lead0[1], 2, "roots-sum: first GLOSSED entry preferred")
eq(QR.summaryIndexes({ { seq = 1 } })[1], 1,
    "roots-sum: glossless article still leads with its first entry")

-- _registerWordStudyDictButton: the ≥2026.05 word-popup buttons
-- (extracted live; exercises show_func/callback with the REAL parsers).
-- ND-20 (owner 2026-07-26): the single "Word study" hub door is now
-- THREE inline buttons — Root explorer · Occurrences · Word grammar —
-- each deep-linking through the browser word-study landing page.
do
local regchunk = "local _ = function(s) return s end\nlocal Quran = {}\n"
    -- the ⑤C eligibility helper is a main.lua local the buttons close over
    .. extract("-- ⑤C popup chrome eligibility",
               "local function applyMonkeyPatches")
    .. extract("--- Register the word-popup buttons (KOReader",
               "--- Detect whether the current book is a quran-ebook EPUB")
    .. "\nreturn Quran\n"
local REG = assert(loadstring(regchunk))()
local specs, ws_root, ws_wid, ws_surface, ws_target, closed
specs = {}
local ws_on = true
local regq = {
    _is_quran_book = true,
    _rootsModule = function() return QR end,
    _popupButtonOn = function(_, key) return key ~= "wordstudy" or ws_on end,
    _popupWordInfo = REG._popupWordInfo,
    _registerWordStudyDictButton = REG._registerWordStudyDictButton,
    openWordStudy = function(_, root, wid, surface, target)
        ws_root, ws_wid, ws_surface, ws_target = root, wid, surface, target
    end,
    ui = { dictionary = { addToDictButtons = function(_, spec)
        specs[#specs + 1] = spec
    end } },
}
regq:_registerWordStudyDictButton()
eq(#specs, 3, "wordstudy: THREE inline buttons registered (ND-20)")
local by_id = {}
for _i, s in ipairs(specs) do by_id[s.id] = s end
-- a_/b_/c_ sort prefix = the within-row order (orderedPairs drives it)
local b_root = by_id.quran_word_a_root
local b_occ = by_id.quran_word_b_occurrences
local b_gram = by_id.quran_word_c_grammar
eq(b_root ~= nil and b_root.text, "Root explorer", "wordstudy: root button present")
eq(b_occ ~= nil and b_occ.text, "Occurrences", "wordstudy: occurrences button present")
eq(b_gram ~= nil and b_gram.text, "Word grammar", "wordstudy: grammar button present")
eq(b_root.conditional and b_occ.conditional and b_gram.conditional, true,
    "wordstudy: all three conditional")
eq(b_root.row_group == "quran_word_study"
    and b_occ.row_group == "quran_word_study"
    and b_gram.row_group == "quran_word_study", true,
    "wordstudy: shared row_group = the trio renders on ONE row")
local root_def = "x · root: \226\128\142\216\185-\216\176-\216\168</span>"
local word_popup = {
    results = { { definition = "plain dict entry" }, { definition = root_def } },
    dict_index = 2,
    word = "displayed-word",
    onClose = function() closed = true end,
}
eq(b_root.show_func(word_popup), true,
    "wordstudy: root button shows when a result has a root")
eq(b_occ.show_func(word_popup), true,
    "wordstudy: occurrences button rides the root")
eq(b_gram.show_func(word_popup), false,
    "wordstudy: grammar button needs an instance ref")
eq(b_root.show_func({ results = { { definition = "nothing here" } },
    dict_index = 1 }), false,
    "wordstudy: hidden on rootless refless popups (ayah/tafsir)")
local ref_popup = { results = { { definition = "<!-- ref:2:255:5 -->x" } },
    dict_index = 1 }
eq(b_gram.show_func(ref_popup), true,
    "wordstudy: a bare instance ref shows the grammar button")
eq(b_root.show_func(ref_popup), false,
    "wordstudy: rootless ref hides the root/occurrence buttons")
-- ⑤C contract: hidden in a NON-Quran BOOK, shown BOOKLESS (the surfaces
-- are browser-based; FileManager lookups of Quran words get them too)
regq._is_quran_book = false
regq.ui.document = {}          -- a non-Quran book is open
eq(b_root.show_func(word_popup), false, "wordstudy: hidden in non-Quran books")
regq.ui.document = nil         -- bookless (the FileManager instance)
eq(b_root.show_func(word_popup), true, "wordstudy: shown bookless (⑤C)")
regq._is_quran_book = true
ws_on = false
eq(b_root.show_func(word_popup), false,
    "wordstudy: the shared wordstudy knob hides the trio")
eq(b_gram.show_func(ref_popup), false,
    "wordstudy: knob covers the grammar button too")
ws_on = true
b_root.callback(word_popup)
eq(closed, true, "wordstudy: callback closes the popup")
eq(ws_root, "عذب", "wordstudy: displayed result's root threaded through")
eq(ws_wid, nil, "wordstudy: no instance ref → no word_id")
eq(ws_surface, "displayed-word",
    "wordstudy: popup surface threaded for the landing title")
eq(ws_target, "root", "wordstudy: root button targets the root explorer")
b_occ.callback(word_popup)
eq(ws_target, "occurrences",
    "wordstudy: occurrences button targets the occurrence list")

-- the instance ref rides along as the morphology word_id (B2 landing)
do
    eq(QR.parseRefWordId("<!-- ref:79:11:3 -->decayed …"), 79011003,
        "wordstudy: ref comment → spine word_id")
    eq(QR.parseRefWordId("<!-- ref:2:5:3,3:1:2 -->x"), 2005003,
        "wordstudy: multi-instance entry uses its first ref")
    eq(QR.parseRefWordId("no comment here"), nil, "wordstudy: refless def → nil")

    -- locus-aware ref pick (owner 2026-07-27: "this word" must describe
    -- the TAPPED word, not the entry's first occurrence)
    eq(QR.parseRefWordIdNear("<!-- ref:2:5:3,3:1:2 -->x", 3, 1), 3001002,
        "wordstudy: tapped ayah's ref preferred over the first")
    eq(QR.parseRefWordIdNear("<!-- ref:2:5:3,3:1:2 -->x", 9, 9), 2005003,
        "wordstudy: no ref in the tapped ayah → first ref fallback")
    eq(QR.parseRefWordIdNear("<!-- ref:2:5:3,3:1:2 -->x", nil, nil), 2005003,
        "wordstudy: no detected locus → identical to parseRefWordId")
    eq(QR.parseRefWordIdNear("<!-- ref:2:5:3,2:5:7 -->x", 2, 5), 2005003,
        "wordstudy: two refs in the tapped ayah → the earlier wins")
    eq(QR.parseRefWordIdNear("no comment here", 1, 1), nil,
        "wordstudy: refless def → nil (locus variant)")
    local ref_def = "<!-- ref:79:11:3 -->bones · root: \226\128\142\216\185-\216\184-\217\133</span>"
    b_gram.callback({
        results = { { definition = ref_def } },
        dict_index = 1,
        onClose = function() end,
    })
    eq(ws_root, "عظم", "wordstudy: ref-carrying entry threads its root")
    eq(ws_wid, 79011003, "wordstudy: word_id threaded through")
    eq(ws_target, "grammar", "wordstudy: grammar button targets the MASAQ view")

    -- the position filter's stashed tap ayah steers the ref pick end to
    -- end: same multi-instance entry, locus-true word_id (2026-07-27)
    local multi_def = "<!-- ref:2:5:3,3:1:2 -->bones · root: \226\128\142\216\185-\216\184-\217\133</span>"
    local multi_popup = {
        results = { { definition = multi_def } },
        dict_index = 1,
        onClose = function() end,
    }
    regq._last_word_ayah = { surah = 3, ayah = 1 }
    b_gram.callback(multi_popup)
    eq(ws_wid, 3001002, "wordstudy: stashed tap ayah steers the ref pick")
    regq._last_word_ayah = nil
    b_gram.callback(multi_popup)
    eq(ws_wid, 2005003, "wordstudy: no stashed locus → first-ref identity")

    -- applyTotals (pure): measured totals decorate + re-rank the row lists
    local at_rows = {
        { arabic = "b", top_freq = 90 },
        { arabic = "a", top_freq = 10 },
    }
    QR.applyTotals(at_rows, { a = { words = 500 }, b = { words = 20 } }, true)
    eq(at_rows[1].arabic, "a", "totals: measured count outranks lane freq")
    eq(QR.rootItemMandatory(at_rows[1]), "×500", "totals: honest ×count shown")
    eq(QR.rootItemMandatory({ top_freq = 7 }), "×7", "totals: lane fallback intact")
    QR.applyTotals(at_rows, nil, true)
    eq(at_rows[1].arabic, "a", "totals: nil map is a no-op")
end
end

-- quran_dict.lua (2026-12-18): what an entry of the word dictionary says of
-- its word is read in ONE file: the place, the root (from the hidden root
-- comment; from the visible line where an entry has none), the choice among
-- several entries by place. The patterns of the readers from before the
-- root comment are copied here as they stood. They run over entries with
-- the comment, made-up ones and every entry of the word dictionary: a
-- plugin from before the comment must read such an entry exactly as it
-- reads the same entry without it.
--   QURAN_HARNESS_DICT=dir   the folder of the word dictionary these checks
--                            read (default: the book repository's
--                            output/stardict), to run them on another build
do (function()
    local QD = require("quran_dict")
    local LRM = "\226\128\142"
    local KEY = "<!-- " .. QD.ROOT_KEY .. ":"

    local PRIOR = {}
    -- quran_roots.lua until this module (parseRootFromDefinition): the one
    -- reader of the visible root line there has been
    function PRIOR.root(def)
        local seg = def:match("root:%s*([^<\n]+)")
        if not seg then return end
        seg = seg:gsub("\226\128\142", "")
        seg = seg:match("^%s*(%S+)")
        if not seg then return end
        seg = seg:gsub("%-", "")
        if seg == "" then return end
        return seg
    end
    -- quran_roots.lua (parseRefWordId)
    function PRIOR.first(def)
        local s, a, w = def:match("<!%-%- ref:(%d+):(%d+):(%d+)")
        if not s then return end
        return tonumber(s) * 1000000 + tonumber(a) * 1000 + tonumber(w)
    end
    -- quran_roots.lua (parseRefWordIdNear)
    function PRIOR.near(def, surah, ayah)
        local refs = def:match("<!%-%- ref:([%d:,]+)")
        if not refs then return end
        local first
        for s, a, w in refs:gmatch("(%d+):(%d+):(%d+)") do
            local id = tonumber(s) * 1000000 + tonumber(a) * 1000 + tonumber(w)
            first = first or id
            if surah and tonumber(s) == surah and tonumber(a) == ayah then
                return id
            end
        end
        return first
    end
    -- main.lua's position filter, and the same lines in the packaged plugin
    -- 1.10: whether an entry names a place in an ayah
    function PRIOR.in_ayah(def, surah, ayah)
        local prefix = surah .. ":" .. ayah .. ":"
        local refs = def:match("<!%-%- ref:(.-) %-%->")
        if refs then
            for ref in refs:gmatch("[^,]+") do
                if ref:sub(1, #prefix) == prefix then return true end
            end
        end
        return false
    end
    -- main.lua's resultsForWordRef: whether an entry names a word
    function PRIOR.is_word(def, surah, ayah, word)
        local key = string.format("%s:%s:%s", tostring(surah), tostring(ayah), tostring(word))
        for refs in def:gmatch("<!%-%- ref:(.-) %-%->") do
            for one in refs:gmatch("[^,%s]+") do
                if one == key then return true end
            end
        end
        return false
    end
    -- main.lua's position filter: whether an entry is a word's
    function PRIOR.has_place(def) return def:find("<!-- ref:", 1, true) ~= nil end
    -- main.lua's text mode drops an entry's comments by this line (the
    -- packaged plugin 1.10 has the same one)
    function PRIOR.text(html) return (html:gsub("<!%-%-.-%-%->\n?", "")) end
    -- KOReader's plain-text maker (util.htmlToPlainText) ends a tag at the
    -- first ">"
    function PRIOR.plain(html) return (html:gsub("<[^>]*>", "")) end
    -- the readers of a tafsir entry's range comment (main.lua, quran_reader.lua)
    function PRIOR.range(def)
        return def:match("^%s*<!%-%- range:[^>]*%-%->")
            or def:match("<!%-%- range:(%d+):(%d+)%-(%d+) %-%->")
    end

    -- THE KEY
    eq(QD.ROOT_KEY, "radicals", "entry: the root comment's key")
    eq(KEY:find("root:", 1, true), nil,
        "entry: the key does not hold the label of the visible line (an older reader would take the comment for the root)")
    eq(KEY:find("ref:", 1, true) == nil and KEY:find("range:", 1, true) == nil, true,
        "entry: nor the key of a place or of a range")

    -- MADE-UP ENTRIES
    local ROOT = "\216\185\216\176\216\168"                 -- the letters ayn, dhal, ba
    local DASHED = "\216\185-\216\176-\216\168"
    local OTHER = "\217\131-\216\170-\216\168"              -- kaf, ta, ba: another root
    local OTHER_BARE = "\217\131\216\170\216\168"
    local PLACES = "<!-- ref:2:7:11,3:4:9 -->"
    local body = "punishment<br/>noun \194\183 lemma: " .. LRM .. "x \194\183 root: " .. LRM .. DASHED
        .. '<br/><span style="color:#555">' .. LRM .. DASHED .. LRM .. " (\195\151373)</span>"
    local old_entry = PLACES .. body
    local new_entry = PLACES .. KEY .. ROOT .. " -->" .. body

    eq(QD.root(old_entry), ROOT, "entry: no root comment: the root from the visible line, as before")
    eq(QD.root(new_entry), ROOT, "entry: the root from the root comment")
    -- which of the two is read: an entry whose visible line says another root
    local two = PLACES .. KEY .. ROOT .. " -->x \194\183 root: " .. LRM .. OTHER .. "<br/>"
    eq(QD.root(two), ROOT, "entry: comment and visible line disagree: the comment is read")
    eq(PRIOR.root(two), OTHER_BARE, "entry: (a reader from before takes the visible line of that entry)")
    -- a dictionary in another language: its label is another word
    local de = PLACES .. "Strafe<br/>Wurzel: " .. LRM .. DASHED .. "<br/>"
    eq(QD.root(de), nil, "entry: a translated label and no comment: no root, and no error")
    eq(QD.wordId(de), 2007011, "entry: (its place is read all the same)")
    eq(QD.root(PLACES .. KEY .. ROOT .. " -->Strafe<br/>Wurzel: " .. LRM .. DASHED .. "<br/>"), ROOT,
        "entry: a translated label with the comment: the root from the comment")
    -- an entry without a place (a lemma's, a root's) has the visible line alone
    eq(QD.root("<i>Root</i><br/>root: " .. LRM .. DASHED .. "<br/>"), ROOT, "entry: a root's own entry: the visible line")
    eq(QD.hasPlace("<i>Root</i><br/>root: " .. LRM .. DASHED), false, "entry: and it is no word's entry")
    eq(QD.root("<p>no root here</p>"), nil, "entry: no comment and no line: nil")
    eq(QD.root(nil), nil, "entry: no entry: nil")
    eq(QD.root(5), nil, "entry: not a text: nil")
    -- a comment that does not keep the rules is not read: the visible line is
    eq(QD.root(PLACES .. KEY .. " -->x root: " .. LRM .. OTHER), OTHER_BARE,
        "entry: an empty root comment: the visible line")
    eq(QD.root(PLACES .. KEY .. "abc -->x root: " .. LRM .. OTHER), OTHER_BARE,
        "entry: a root comment in other letters than Arabic: the visible line")
    eq(QD.root(PLACES .. KEY .. ROOT .. "-->x root: " .. LRM .. OTHER), OTHER_BARE,
        "entry: a root comment that does not end as one: the visible line")
    eq(QD.root(PLACES .. KEY .. ROOT .. " \216\168 -->x"), nil,
        "entry: two words in a root comment, and no visible line: nil")
    eq(QD.root(PLACES .. KEY .. LRM .. DASHED .. " -->x"), ROOT,
        "entry: dashes or a direction mark between the comment's letters are dropped")
    eq(QD.root(PLACES .. KEY .. "\216\185\226\128\143\216\176\216\156\216\168 -->x"), ROOT,
        "entry: a right-to-left mark or an Arabic letter mark between the comment's letters is dropped")
    -- the comment is read only in a word's entry, one with a place comment
    eq(QD.root(KEY .. OTHER_BARE .. " -->x root: " .. LRM .. DASHED), ROOT,
        "entry: a root comment without a place comment is not read: the visible line")
    eq(QD.root(KEY .. ROOT .. " -->x"), nil,
        "entry: a root comment without a place comment, and no visible line: nil")
    eq(QD.root("<p>notice</p>" .. new_entry), ROOT, "entry: a notice put before the entry does not hide its root")

    -- THE PLACE
    eq(QD.hasPlace(new_entry), true, "entry: a word's entry has a place comment")
    eq(QD.hasPlace(body), false, "entry: an entry without one")
    eq(QD.hasPlace(nil), false, "entry: no entry has none")
    eq(QD.wordId(new_entry), 2007011, "entry: the first place as the word data key it")
    eq(QD.wordId("no place"), nil, "entry: no place: nil")
    eq(QD.wordId(7), nil, "entry: not a text: no place")
    eq(QD.wordIdNear(new_entry, 3, 4), 3004009, "entry: several places: the one in the held ayah")
    eq(QD.wordIdNear(new_entry, 9, 9), 2007011, "entry: none in the held ayah: the first")
    eq(QD.wordIdNear(new_entry, nil, nil), 2007011, "entry: no held ayah: the first")
    eq(QD.wordIdNear("<p>notice</p>" .. new_entry, 3, 4), 3004009, "entry: a notice before the entry does not hide its places")
    eq(QD.namesAyah(new_entry, 2, 7), true, "entry: names a place in its first ayah")
    eq(QD.namesAyah(new_entry, 3, 4), true, "entry: and in its second")
    eq(QD.namesAyah(new_entry, 2, 70), false, "entry: ayah 70 is not ayah 7")
    eq(QD.namesAyah("<!-- ref:12:7:3,2:70:1 -->x", 2, 7), false, "entry: nor is surah 12's ayah 7 surah 2's")
    eq(QD.namesAyah("<!-- ref:12:7:3,2:70:1 -->x", 12, 7), true, "entry: (surah 12's ayah 7 is named)")
    eq(QD.namesAyah("no place", 2, 7), false, "entry: no place names no ayah")
    eq(QD.namesAyah(nil, 2, 7), false, "entry: no entry names no ayah")
    eq(QD.namesWord(new_entry, 2, 7, 11), true, "entry: names its word")
    eq(QD.namesWord(new_entry, 3, 4, 9), true, "entry: names its last word")
    eq(QD.namesWord(new_entry, 2, 7, 1), false, "entry: word 1 is not word 11")
    eq(QD.namesWord(new_entry, 2, 7, 111), false, "entry: nor is word 111")
    eq(QD.namesWord("no place", 2, 7, 11), false, "entry: no place names no word")

    -- THE CHOICE AMONG SEVERAL ENTRIES
    local rA = { definition = "<!-- ref:2:255:7,3:2:5 -->" .. KEY .. ROOT .. " -->A" }
    local rB = { definition = "<!-- ref:2:255:3 -->B" }
    local rC = { definition = "<!-- ref:1:1:1 -->" .. KEY .. ROOT .. " -->C" }
    local rD = { definition = "another dictionary's entry" }
    local rN = {}                                            -- a result without a text
    local function names(list)
        local t = {}
        for _i, r in ipairs(list) do
            t[#t + 1] = r == rA and "A" or r == rB and "B" or r == rC and "C" or r == rD and "D" or r == rN and "N" or "?"
        end
        return table.concat(t)
    end
    eq(QD.anyPlace({ rD, rN }), false, "choice: no word's entry among the results")
    eq(QD.anyPlace({ rD, rN, rC }), true, "choice: one word's entry among them")
    eq(QD.anyPlace({}), false, "choice: no results, no place")
    local kept, named = QD.keepAyah({ rA, rB, rC, rD, rN }, 2, 255)
    eq(names(kept) .. tostring(named), "AB2", "choice: the entries that name a place in the held ayah, and how many")
    kept, named = QD.keepAyah({ rA, rB, rC, rD }, 3, 2)
    eq(names(kept) .. tostring(named), "A1", "choice: an entry is found by its second place too")
    kept, named = QD.keepAyah({ rA, rB, rC, rD }, 9, 9)
    eq(names(kept) .. tostring(named), "ABCD0", "choice: no entry names the ayah: all of them")
    kept, named = QD.keepAyah({ rC }, 9, 9)
    eq(names(kept) .. tostring(named), "Cnil", "choice: one result stays as it is")
    eq(QD.keepAyah(nil, 1, 1), nil, "choice: no results stay no results")
    eq(names(QD.keepWord({ rA, rB, rC, rD, rN }, { surah = 3, ayah = 2, word = 5 })), "A",
        "choice: the entry that names the held word")
    eq(names(QD.keepWord({ rA, rB, rC }, { surah = 2, ayah = 255, word = 9 })), "AB",
        "choice: none names the word: the entries of its ayah")
    eq(names(QD.keepWord({ rA, rB, rC }, { surah = 9, ayah = 9, word = 9 })), "ABC",
        "choice: none names its ayah: all of them")
    eq(names(QD.keepWord({ rB }, { surah = 9, ayah = 9, word = 9 })), "B", "choice: one result stays as it is")
    eq(names(QD.keepWord({ rA, rB }, nil)), "AB", "choice: no held word: all of them")

    -- A READER FROM BEFORE, OVER AN ENTRY WITH THE ROOT COMMENT
    eq(PRIOR.root(new_entry), PRIOR.root(old_entry), "older reader: the root of an entry with the comment, as without it")
    eq(PRIOR.root(new_entry), ROOT, "older reader: (and it is the root)")
    eq(PRIOR.first(new_entry), PRIOR.first(old_entry), "older reader: the first place, as without the comment")
    eq(PRIOR.first(new_entry), 2007011, "older reader: (and it is the place)")
    eq(PRIOR.near(new_entry, 3, 4), 3004009, "older reader: the place in the held ayah")
    eq(PRIOR.in_ayah(new_entry, 3, 4) and not PRIOR.in_ayah(new_entry, 4, 9), true,
        "older reader: the position filter finds the entry by its last place, and by no other")
    eq(PRIOR.is_word(new_entry, 3, 4, 9) and not PRIOR.is_word(new_entry, 3, 4, 90), true,
        "older reader: the choice by word finds the last place whole")
    eq(PRIOR.has_place(new_entry), true, "older reader: the entry is a word's")
    eq(PRIOR.text(new_entry), PRIOR.text(old_entry), "older reader: the text mode's line leaves the same text")
    eq(PRIOR.text(new_entry), body, "older reader: (the entry's body alone)")
    eq(PRIOR.plain(new_entry), PRIOR.plain(old_entry), "older reader: KOReader's plain text is the same text")
    eq(PRIOR.plain(new_entry):find(QD.ROOT_KEY, 1, true), nil, "older reader: (with nothing of the comment in it)")
    eq(PRIOR.range(new_entry), nil, "older reader: a word's entry has no range")

    -- THE PLUGIN'S TEXT MODE, the function itself, cut out by its name
    local cut = src:match("local function htmlToText%(html%).-\nend")
    eq(cut ~= nil, true, "text mode: the function is cut out of main.lua")
    local toText = assert(loadstring("local PTF_HEADER, PTF_BOLD_START, PTF_BOLD_END = '\\1', '\\2', '\\3'\n"
        .. (cut or "local function htmlToText() end") .. "\nreturn htmlToText\n"))()
    local shown = toText(new_entry)
    eq(shown, toText(old_entry), "text mode: an entry with the root comment shows the text it shows without it")
    eq(shown:find("<!", 1, true) == nil and shown:find(QD.ROOT_KEY, 1, true) == nil
        and shown:find("ref:", 1, true) == nil, true, "text mode: nothing of either comment is shown")
    eq(shown:sub(1, 10), "punishment", "text mode: the entry starts with its own first word")

    -- EVERY ENTRY OF THE WORD DICTIONARY, in both forms: as the dictionary
    -- has it, and with the root comment put in (a dictionary without it) or
    -- taken out (a dictionary with it)
    local dir = os.getenv("QURAN_HARNESS_DICT") or (DATA_ROOT .. "/output/stardict")
    local idx_blob = QD.readIdx(dir .. "/quran_qpc_en.idx")
    local pipe = idx_blob and io.popen("gzip -dc '" .. dir .. "/quran_qpc_en.dict.dz' 2>/dev/null", "r")
    local dict = pipe and pipe:read("*a")
    if pipe then pipe:close() end
    if not (idx_blob and dict and #dict > 0) then
        -- a folder named on purpose that holds no dictionary is the
        -- caller's mistake, not a repository that is not there
        if os.getenv("QURAN_HARNESS_DICT") then
            return harness.fail("entry: every entry of the word dictionary: QURAN_HARNESS_DICT names a folder"
                .. " without quran_qpc_en.idx and .dict.dz (or there is no gzip)")
        end
        harness.skip("entry: every entry of the word dictionary (no quran_qpc_en.idx and .dict.dz in "
            .. (os.getenv("QURAN_HARNESS_DICT") and "QURAN_HARNESS_DICT" or "the book repository's output/stardict")
            .. ", or no gzip)")
        return
    end
    local n = { entries = 0, words = 0, rooted = 0, with_comment = 0, tails = 0 }
    local bad = { size = 0, comment_alone = 0, comment_place = 0, comment_root = 0, module_root = 0,
        module_first = 0, module_near = 0, module_ayah = 0, module_word = 0, module_tail = 0, old_root = 0, old_first = 0,
        old_near = 0, old_ayah = 0, old_word = 0, old_text = 0, old_plain = 0, old_range = 0, text_mode = 0 }
    local seen, named_root, named_near = {}, nil, nil
    for _i, rec in ipairs(QD.parseIdx(idx_blob)) do
        local at = rec.offset .. ":" .. rec.size
        if not seen[at] then
            seen[at] = true
            n.entries = n.entries + 1
            local def = dict:sub(rec.offset + 1, rec.offset + rec.size)
            if #def ~= rec.size then bad.size = bad.size + 1 end
            local key_at = def:find(KEY, 1, true)
            local has_comment = key_at ~= nil
            -- (taken out up to its end, whatever it holds: a comment that
            -- breaks its rules is still a comment to take out)
            local without = has_comment and def:gsub("<!%-%- " .. QD.ROOT_KEY .. ":.- %-%->", "", 1) or def
            local place = without:match("^<!%-%- ref:[%d:,]+ %-%->")
            local visible = PRIOR.root(without)
            local with = def
            if has_comment then
                n.with_comment = n.with_comment + 1
                -- the comment's own rules: after a place comment, directly;
                -- the root the visible line says
                if not place then
                    bad.comment_alone = bad.comment_alone + 1
                elseif def:sub(#place + 1, #place + #KEY) ~= KEY or def:find(KEY, key_at + 1, true) then
                    bad.comment_place = bad.comment_place + 1
                end
                if def:match("<!%-%- " .. QD.ROOT_KEY .. ":([^%s>]+) %-%->") ~= visible then
                    bad.comment_root = bad.comment_root + 1
                end
            elseif place and visible then
                with = place .. KEY .. visible .. " -->" .. without:sub(#place + 1)
            end
            if place then
                n.words = n.words + 1
                if visible then n.rooted = n.rooted + 1 end
            end
            -- the entry's last place, and a place it does not name
            local ls, la, lw
            for s, a, w in (place or ""):gmatch("(%d+):(%d+):(%d+)") do ls, la, lw = tonumber(s), tonumber(a), tonumber(w) end
            -- the module, on the entry with the comment (where it has a
            -- root and a place): what the readers before gave without it
            if QD.root(with) ~= visible then bad.module_root = bad.module_root + 1 end
            if QD.root(without) ~= visible then bad.module_root = bad.module_root + 1 end
            if QD.wordId(with) ~= PRIOR.first(without) then bad.module_first = bad.module_first + 1 end
            if QD.wordIdNear(with, ls, la) ~= PRIOR.near(without, ls, la) then bad.module_near = bad.module_near + 1 end
            if QD.hasPlace(with) ~= (place ~= nil) then bad.module_first = bad.module_first + 1 end
            if ls then
                if QD.namesAyah(with, ls, la) ~= PRIOR.in_ayah(without, ls, la)
                        or QD.namesAyah(with, ls, la + 1000) ~= PRIOR.in_ayah(without, ls, la + 1000) then
                    bad.module_ayah = bad.module_ayah + 1
                end
                if QD.namesWord(with, ls, la, lw) ~= PRIOR.is_word(without, ls, la, lw)
                        or QD.namesWord(with, ls, la, lw + 1000) ~= PRIOR.is_word(without, ls, la, lw + 1000) then
                    bad.module_word = bad.module_word + 1
                end
                -- the place whose surah number is the last digit of this
                -- one's (surah 12's place taken for surah 2's): named only
                -- where the entry lists it too
                local tail = ls % 10
                if tail > 0 and tail ~= ls then
                    n.tails = n.tails + 1
                    if QD.namesAyah(with, tail, la) ~= PRIOR.in_ayah(without, tail, la)
                            or QD.namesWord(with, tail, la, lw) ~= PRIOR.is_word(without, tail, la, lw) then
                        bad.module_tail = bad.module_tail + 1
                    end
                end
                if not named_root and QD.namesWord(with, 1, 1, 1) then named_root = QD.root(with) end
                if not named_near and QD.namesWord(with, 2, 255, 7) then named_near = QD.wordIdNear(with, 3, 2) end
            end
            -- the readers before, on the entry with the comment: what they
            -- give without it
            if with ~= without and ls then
                if PRIOR.root(with) ~= visible then bad.old_root = bad.old_root + 1 end
                if PRIOR.first(with) ~= PRIOR.first(without) then bad.old_first = bad.old_first + 1 end
                if PRIOR.near(with, ls, la) ~= PRIOR.near(without, ls, la) then bad.old_near = bad.old_near + 1 end
                if PRIOR.in_ayah(with, ls, la) ~= true or PRIOR.in_ayah(with, ls, la + 1000) then bad.old_ayah = bad.old_ayah + 1 end
                if PRIOR.is_word(with, ls, la, lw) ~= true or PRIOR.is_word(with, ls, la, lw + 1000) then bad.old_word = bad.old_word + 1 end
                if PRIOR.text(with) ~= PRIOR.text(without) then bad.old_text = bad.old_text + 1 end
                if PRIOR.plain(with) ~= PRIOR.plain(without) then bad.old_plain = bad.old_plain + 1 end
                if PRIOR.range(with) ~= nil then bad.old_range = bad.old_range + 1 end
                if toText(with) ~= toText(without) then bad.text_mode = bad.text_mode + 1 end
            end
        end
    end
    -- the meter is not at zero: the entries were read, and the kinds found
    eq(n.entries > 30000 and n.words > 30000 and n.rooted > 20000, true,
        "dictionary: its entries were read (" .. n.entries .. " entries, " .. n.words .. " of words, "
        .. n.rooted .. " of them with a root)")
    eq(bad.size, 0, "dictionary: every entry is whole")
    eq(named_root, "\216\179\217\133\217\136", "dictionary: the first word of the Quran has its root (the letters sin, mim, waw)")
    eq(named_near, 3002007, "dictionary: an entry for two places gives the place in the held ayah")
    eq(n.with_comment == 0 or n.with_comment == n.rooted, true,
        "dictionary: no entry has the root comment, or every word's entry with a root has it ("
        .. n.with_comment .. " of " .. n.rooted .. ")")
    eq(bad.comment_alone, 0, "dictionary: a root comment stands only in a word's entry")
    eq(bad.comment_place, 0, "dictionary: directly after the place comment, and once")
    eq(bad.comment_root, 0, "dictionary: with the root the visible line says, bare")
    eq(bad.module_root, 0, "dictionary: the module reads every entry's root as the reader before did, with the comment and without")
    eq(bad.module_first, 0, "dictionary: and every entry's first place")
    eq(bad.module_near, 0, "dictionary: and the place in a held ayah")
    eq(bad.module_ayah, 0, "dictionary: and whether an entry names an ayah")
    eq(bad.module_word, 0, "dictionary: and whether it names a word")
    eq(n.tails > 10000 and bad.module_tail, 0,
        "dictionary: and never a place of surah 12 for one of surah 2 (" .. n.tails .. " entries tried)")
    eq(bad.old_root, 0, "dictionary, older reader: the root of every entry with the comment is the root without it")
    eq(bad.old_first, 0, "dictionary, older reader: the first place too")
    eq(bad.old_near, 0, "dictionary, older reader: the place in a held ayah too")
    eq(bad.old_ayah, 0, "dictionary, older reader: the position filter finds every entry by its last place")
    eq(bad.old_word, 0, "dictionary, older reader: the choice by word finds every entry's last place")
    eq(bad.old_text, 0, "dictionary, older reader: the text mode's line leaves the same text")
    eq(bad.old_plain, 0, "dictionary, older reader: KOReader's plain text is the same text")
    eq(bad.old_range, 0, "dictionary, older reader: no word's entry is taken for a tafsir's")
    eq(bad.text_mode, 0, "dictionary: the plugin's text mode shows every entry as it shows it without the comment")
end)() end

-- ND-20: the browser word-study LANDING page — the popup's three inline
-- buttons deep-link THROUGH it (pushed beneath their targets), so ←
-- from any word-level surface lands here; the grammar row opens the
-- MASAQ view OVER the page (grammar is popup-locked)
do
    -- Browser methods live on instances (QB.show), so capture the method
    -- off a live instance and drive it against a stubbed self
    local WS
    QB.show(bq, QA, function(b) WS = b.showWordStudy end)
    eq(type(WS), "function", "ws-landing: method captured off a live browser")
    local nav = {}
    local masaq_word, masaq_bl
    local wq = { openMasaqWord = function(_, wid, bl)
        masaq_word, masaq_bl = wid, bl
    end }
    local occ_for
    local fakeb = {
        quran = wq,
        backLabel = function() return "\226\134\144" end,   -- ←
        rootsModule = function() return {
            totalsMap = function() return { ["عذب"] = { words = 42 } } end,
            dashRoot = function(r) return r end,
            showRoot = function() end,
            showOccurrences = function(_, r) occ_for = r end,
        } end,
        masaqModule = function() return { findDb = function() return "/db" end } end,
        navigateForward = function(_, title, items)
            nav.title, nav.items = title, items
        end,
        showWordStudy = WS,
    }
    fakeb:showWordStudy("عذب", 2005003, "surface-word")
    eq(nav.title, "surface-word \194\183 عذب",
        "ws-landing: title = surface · root (no em dash)")
    eq(#nav.items, 3, "ws-landing: Root explorer / Occurrences / Word grammar rows")
    eq(nav.items[1].text, "Root explorer", "ws-landing: root row leads")
    eq(nav.items[2].mandatory, "\195\151" .. "42",
        "ws-landing: honest ×count on the occurrences row")
    nav.items[2].callback()
    eq(occ_for, "عذب", "ws-landing: occurrences row opens the occurrence list")
    nav.items[3].callback()
    eq(masaq_word, 2005003,
        "ws-landing: grammar row opens the MASAQ view over the page")
    eq(masaq_bl, "\226\134\144",
        "ws-landing: MASAQ view gets the bare-arrow back label, not Book")
    -- no data: rows dim, none hidden (F19 stable-shape idiom)
    local nav2
    local fb2 = {
        quran = wq,
        backLabel = function() return "\226\134\144" end,
        rootsModule = function() return nil end,
        masaqModule = function() return nil end,
        navigateForward = function(_, t, its) nav2 = its end,
        showWordStudy = WS,
    }
    fb2:showWordStudy(nil, nil, "w")
    eq(#nav2, 3, "ws-landing: stable 3-row shape without data")
    eq(nav2[1].dim and nav2[2].dim and nav2[3].dim, true,
        "ws-landing: dataless rows dim, not hidden")
end

-- D-R3-19: the bookless go-to seam (extracted live) — openBookAt
-- stores the pending Hafs jump in SETTINGS (survives the FM→Reader
-- instance swap); _gotoAyahInBook is the consumer's jump primitive
do
    local bkchunk = "local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("--- D-R3-19 bookless go-to seam",
                   "--- Register status bar content")
        .. "\nreturn Quran\n"
    local BK = assert(loadstring(bkchunk))()
    local bset = {}
    local picked, shown_file
    package.loaded["apps/reader/readerui"] =
        { showReader = function(_, f) shown_file = f end }
    local bkq = {
        settings = {
            readSetting = function(_, k) return bset[k] end,
            saveSetting = function(_, k, v) bset[k] = v end,
            delSetting = function(_, k) bset[k] = nil end,
            flush = function() end,
        },
        openBookAt = BK.openBookAt,
        _gotoAyahInBook = BK._gotoAyahInBook,
        _pickPreferredBook = function(_, cb) picked = cb end,
    }
    fake_fs = {}
    bkq:openBookAt(2, 255)
    eq(type(picked), "function",
        "bookless: no preferred book → picker continues the jump")
    eq(shown_file, nil, "bookless: nothing opens before the pick")
    bset.preferred_book = "books/quran.epub"
    fake_fs = { ["books/quran.epub"] = "file" }
    bkq:openBookAt(2, 255)
    eq(bset.quran_pending_goto[1] .. ":" .. bset.quran_pending_goto[2],
        "2:255", "bookless: pending Hafs jump stored in settings")
    eq(shown_file, "books/quran.epub", "bookless: preferred book opened")
    bkq:openBookAt()
    eq(bset.quran_pending_goto, nil,
        "bookless: bare open clears stale pending jumps")
    -- last_quran_book fallback (owner repro fix 2026-07-18): the last
    -- Quran book actually OPENED serves the jump when preferred_book
    -- is unset or stale — zero-setup on real profiles
    bset.preferred_book = nil
    bset.last_quran_book = "books/last.epub"
    fake_fs = { ["books/last.epub"] = "file" }
    shown_file = nil
    bkq:openBookAt(3, 7)
    eq(shown_file, "books/last.epub",
        "bookless: last-opened book serves when preferred is unset")
    bset.preferred_book = "books/gone.epub"
    shown_file = nil
    bkq:openBookAt(3, 7)
    eq(shown_file, "books/last.epub",
        "bookless: stale preferred falls back to last-opened")
    -- the rewritten picker (same repro): last-opened leads, <home>/Quran
    -- candidates behind it, Browse escape hatch ALWAYS present — the
    -- old <home>/Quran-only scan dead-ended in an InfoMessage
    local UM = require("ui/uimanager")
    local old_show = UM.show
    local bdlg
    UM.show = function(_, w) bdlg = w end
    local old_grs = G_reader_settings
    G_reader_settings = {
        readSetting = function(_, k)
            return k == "home_dir" and "home" or nil
        end,
    }
    fake_fs = {
        ["books/last.epub"] = "file",
        ["home/Quran"] = "directory",
        ["home/Quran/a.epub"] = "file",
    }
    bkq._pickPreferredBook = BK._pickPreferredBook
    bkq._booksFolder = BK._booksFolder
    bkq:_pickPreferredBook()
    eq(#bdlg.buttons, 4, "picker: last + dir candidate + Browse + Cancel")
    eq(bdlg.buttons[1][1].text, "last", "picker: last-opened book leads")
    eq(bdlg.buttons[2][1].text, "a", "picker: <home>/Quran candidate follows")
    eq(bdlg.buttons[3][1].text, "Browse for a book…",
        "picker: Browse escape hatch")
    -- the books-folder setting redirects the scan (owner 2026-07-18
    -- part 2: "set a folder in the plugin"; default stays <home>/Quran)
    bset.books_folder = "elsewhere"
    fake_fs = {
        ["books/last.epub"] = "file",
        ["elsewhere"] = "directory",
        ["elsewhere/b.epub"] = "file",
    }
    bkq:_pickPreferredBook()
    eq(#bdlg.buttons, 4, "picker-folder: the set folder is scanned")
    eq(bdlg.buttons[2][1].text, "b",
        "picker-folder: candidate from the set folder")
    bset.books_folder = nil
    fake_fs = {}
    bset.last_quran_book = nil
    bkq:_pickPreferredBook()
    eq(#bdlg.buttons, 2, "picker-empty: Browse + Cancel remain usable")
    eq(bdlg.title, "No Quran books known yet. Browse to pick one",
        "picker-empty: honest title, no dead-end InfoMessage")
    UM.show = old_show
    G_reader_settings = old_grs
    local resolved, went, landed
    local conv = "end"
    bkq._actionsModule = function()
        return {
            resolveAnchorRef = function(_q, s, a)
                resolved = tostring(s) .. ":" .. tostring(a)
                return "#the-anchor", 42
            end,
            anchorConvention = function() return conv end,
            landOnAnchor = function(q, ref, page)
                landed = tostring(ref) .. " on page " .. tostring(page)
                return QA.landOnAnchor(q, ref, page)
            end,
        }
    end
    bkq._hafsToWarsh = function(_, _s, a) return a end
    bkq.ui = { handleEvent = function(_, e) went = e end }
    bkq:_gotoAyahInBook(2, 255)
    eq(resolved, "2:254",
        "bookless-jump: end-convention resolves A-1 (browser parity)")
    eq(landed, "#the-anchor on page 42", "bookless-jump: the landing gets the anchor and its page")
    eq(went ~= nil and went.handler == "onGotoPage" and went.args[1] == 42, true,
        "bookless-jump: without an engine that names the place, the page is the landing")

    -- 2026-12-02: the mark beside the landing line (KOReader's own, the
    -- one a followed link gets). The anchor goes to the reader as the
    -- engine writes a place, as the target and as the place of the mark.
    do
        local sent
        local q = { ui = {
            handleEvent = function(_, e) sent = e end,
            document = { getNormalizedXPointer = function(_, ref)
                return ref == "#the-anchor" and "/body/DocFragment[3]/body/div/p[7]" or false
            end },
        } }
        eq(QA.landOnAnchor(q, "#the-anchor", 42), true, "landing: the reader is sent to the anchor")
        eq(sent.handler, "onGotoXPointer", "landing: as a place in the book, not as a page")
        eq(sent.args[1], "/body/DocFragment[3]/body/div/p[7]", "landing: in the engine's own writing, never the #id form")
        eq(sent.args[2], sent.args[1], "landing: the same place gets the mark beside its line")
        sent = nil
        eq(QA.landOnAnchor(q, "#an-anchor-the-engine-does-not-find", 42), true, "landing: an anchor the engine cannot name")
        eq(sent.handler == "onGotoPage" and sent.args[1] == 42, true, "landing: then the page is the landing, as before")
        sent = nil
        q.ui.document.getNormalizedXPointer = function() error("no such call") end
        QA.landOnAnchor(q, "#the-anchor", 42)
        eq(sent.handler == "onGotoPage" and sent.args[1] == 42, true, "landing: an engine that fails there does not stop the jump")
        sent = nil
        eq(QA.landOnAnchor(q, "#the-anchor", nil), false, "landing: no page, no jump")
        eq(sent, nil, "landing: and nothing is sent")
    end
    conv = "start"
    bkq:_gotoAyahInBook(2, 255)
    eq(resolved, "2:255", "bookless-jump: start-convention resolves A")
    bkq:_gotoAyahInBook(2, 1)
    eq(resolved, "2:nil", "bookless-jump: ayah 1 resolves the surah anchor")
    package.loaded["apps/reader/readerui"] = nil
    fake_fs = {}
end

-- The one-shot dict POSITIONER (G4) extracted live: it must fire
-- OUTSIDE the _is_quran_book gate — bookless direct-opens (FM browser
-- rows in Minimal-popups mode) repro'd I'rab opening Tazkirul Quran,
-- whatever sdcv ordered first (owner 2026-07-18)
do
    package.preload["ui/widget/notification"] =
        package.preload["ui/widget/notification"] or function()
            return { new = function(_, o) return o end }
        end
    local pos_chunk = "local _ = function(s) return s end\n"
        .. "local UIManager = require('ui/uimanager')\n"
        .. "return function(_active_quran, results)\n"
        .. extract("-- One-shot dictionary POSITIONER",
                   "local target = DictQuickLookup._quran_update_popup")
        .. "\nreturn results\nend\n"
    local reorder = assert(loadstring(pos_chunk))()
    local q = { _dict_first_name = "Irab" }  -- NO _is_quran_book: bookless
    local out = reorder(q,
        { { dict = "Tazkirul" }, { dict = "Irab" }, { dict = "W" } })
    eq(out[1].dict .. "|" .. out[2].dict .. "|" .. out[3].dict,
        "Irab|Tazkirul|W",
        "positioner-bookless: wanted dict first, rest keep order")
    eq(q._dict_first_name, nil, "positioner-bookless: one-shot consumed")
    q._dict_first_name = "X"
    out = reorder(q, { { dict = "Tazkirul" } })
    eq(out[1].dict, "Tazkirul",
        "positioner-bookless: missing dict leaves results intact")
end

-- ND-25 P1: the KIND-PARTITION block extracted live — our ayah lookups
-- scope the ring to ONE resource kind (◀▶ stays within tafsirs); an
-- absent kind keeps the FULL ring (fallback, the positioner notifies)
do
    local part_chunk = "return function(_active_quran, results)\n"
        .. extract("-- ND-25 P1 KIND PARTITION",
                   "-- One-shot dictionary POSITIONER")
        .. "\nreturn results\nend\n"
    local partition = assert(loadstring(part_chunk))()
    local ring = {
        { dict = "Quran Grammar" },
        { dict = "Tafsir Ibn Kathir (English)" },
        { dict = "Quran I'rab" },
    }
    local q = {
        _dict_kind_scope = "tafsir",
        _actionsModule = function(_self) return QA end,
        ui = { dictionary = { enabled_dict_names = {
            "Quran Grammar", "Tafsir Ibn Kathir (English)", "Quran I'rab",
        } } },
    }
    local out = partition(q, ring)
    eq(#out, 1, "nd25-patch: ring scoped to the requested kind")
    eq(out[1].dict, "Tafsir Ibn Kathir (English)",
        "nd25-patch: the kind's dict kept")
    eq(q._dict_kind_scope, nil, "nd25-patch: one-shot consumed")
    q._dict_kind_scope = "asbab"
    out = partition(q, ring)
    eq(#out, 3, "nd25-patch: absent kind keeps the FULL ring (fallback)")
    q._dict_kind_scope = "auto"
    out = partition(q, ring)
    eq(#out, 1, "nd25-patch: auto ring is single-kind")
    eq(out[1].dict, "Tafsir Ibn Kathir (English)",
        "nd25-patch: auto resolves per KIND_RING_ORDER (tafsir first)")
end

-- Quran:displayArabic (owner report 2026-07-18: browser occurrence
-- forms showed %-looking marks / wrong tanween): the QPC-trio display
-- normalization shared by roots rows + the ayah Reader, extracted live
do
    local chunk = "local Quran = {}\n"
        .. extract("--- Normalize QPC-repurposed tanween codepoints",
                   "--- Extract trailing Arabic-Indic digits")
        .. "\nreturn Quran\n"
    local D = assert(loadstring(chunk))()
    eq(D:displayArabic("\xD9\x87\xD9\x8F\xD8\xAF\xD9\x97\xD9\x89"),
        "\xD9\x87\xD9\x8F\xD8\xAF\xD9\x8B\xD9\x89",
        "display: U+0657 → standard fathatan (هُدٗى)")
    eq(D:displayArabic("\xD9\x9E"), "\xD9\x8C",
        "display: the %-looking U+065E → dammatan")
    eq(D:displayArabic("\xD9\x96"), "\xD9\x8D", "display: U+0656 → kasratan")
    eq(D:displayArabic(nil), nil, "display: nil passes through")
end

-- reader_text_layout migration (owner 2026-07-18 part 2: the one
-- cycling knob replaces the D-R3-9 direction+justify key pair) —
-- main.lua wiring block extracted live
do
    local chunk = "return function(settings, mod)\n"
        .. extract("-- One text-layout knob", "mod._save_view = function")
        .. "\nend\n"
    local mig = assert(loadstring(chunk))()
    local function fs(store)
        return {
            readSetting = function(_, k, d)
                if store[k] == nil then return d end
                return store[k]
            end,
            isTrue = function(_, k) return store[k] == true end,
            delSetting = function(_, k) store[k] = nil end,
            saveSetting = function(_, k, v) store[k] = v end,
        }
    end
    local st, mod = {}, {}
    mig(fs(st), mod)
    eq(mod.text_layout, "auto", "layout-mig: fresh profile -> auto")
    eq(st.reader_text_layout, "auto", "layout-mig: fresh profile persisted")
    st, mod = { reader_justify = true, reader_text_direction = "rtl" }, {}
    mig(fs(st), mod)
    eq(mod.text_layout, "justify", "layout-mig: old justify wins")
    eq(st.reader_justify, nil, "layout-mig: old justify key deleted")
    eq(st.reader_text_direction, nil, "layout-mig: old direction key deleted")
    st, mod = { reader_text_direction = "rtl" }, {}
    mig(fs(st), mod)
    eq(mod.text_layout, "rtl", "layout-mig: old direction migrates")
    st, mod = { reader_text_layout = "ltr", reader_justify = true }, {}
    mig(fs(st), mod)
    eq(mod.text_layout, "ltr", "layout-mig: existing key wins untouched")
    eq(st.reader_justify, true, "layout-mig: no re-migration once keyed")
end

-- quran_roots: real-DB round trip against the actual extract (skipped
-- when the extract or KOReader's sqlite binding isn't available here)
local lane_db = DATA_ROOT .. "/data/lane-v1.sqlite"
local have_db = io.open(lane_db)
if have_db then have_db:close() end
package.path = KO_DIR .. "/common/?.lua;"
    .. KO_DIR .. "/?.lua;" .. package.path
package.cpath = KO_DIR .. "/common/?.so;" .. package.cpath
local ffi_ok, ffi = pcall(require, "ffi")
if ffi_ok then
    ffi.loadlib = ffi.loadlib or function(name) return ffi.load(name) end
end
local sq3_ok = ffi_ok and pcall(require, "lua-ljsqlite3/init")
if have_db and sq3_ok then
    -- findDb goes through the stubbed lfs: teach the fake fs the layout
    fake_fs = { [DATA_DIR] = "directory", [lane_db] = "file" }
    eq(QR.findDb({ path = DATA_DIR }), lane_db, "roots-db: findDb via plugin-dir fallback")
    local conn, oerr = QR.openPath(lane_db)
    eq(conn ~= nil, true, "roots-db: opens with schema check (" .. tostring(oerr) .. ")")
    local letters = QR.letters(conn)
    eq(#letters > 20, true, "roots-db: letters populated")
    local covered = 0
    for _i, l in ipairs(letters) do covered = covered + l.n end
    eq(covered, 1631, "roots-db: 1631 covered roots across letters")
    local ain_roots = QR.rootsByLetter(conn, "ع")
    local found_adhb = false
    for _i, r in ipairs(ain_roots) do
        if r.arabic == "عذب" then found_adhb = true end
    end
    eq(found_adhb, true, "roots-db: عذب listed under ع")
    local hw = QR.headwords(conn, "عذب")
    eq(#hw > 5, true, "roots-db: عذب has multiple headwords")
    local top
    for _i, h in ipairs(hw) do
        if h.top3 and (not top or h.quran_freq > top.quran_freq) then top = h end
    end
    eq(top and top.headword, "عَذَابٌ", "roots-db: punishment family ranks first")
    eq(top and top.quran_freq, 322, "roots-db: frequency signal intact")
    local e = QR.entry(conn, top.id)
    eq(e and e.definition:find("Punishment", 1, true) ~= nil, true,
        "roots-db: full entry text present")

    -- Entry viewer: X-ray-style ◀ ▶ navigation through the headword list
    package.preload["ui/widget/textviewer"] = function()
        return { new = function(_, spec)
            -- in-place updates call viewer:init(true) then setDirty
            -- unconditionally (round-6 repaint fix)
            spec.init = function() end
            spec.frame = { dimen = {} }
            return spec
        end }
    end
    package.loaded["ui/widget/textviewer"] = nil
    local ebrowser = { quran = { path = DATA_DIR } }
    QR.showEntry(ebrowser, hw[1].id, "عذب", { list = hw, index = 1 })
    local v1 = _shown
    local shows_before_step = _show_count
    eq(v1.title:find("^%(1/") ~= nil, true, "roots-viewer: (i/N) position in title")
    eq(#v1.buttons_table[1], 3, "roots-viewer: back + prev/next buttons")
    eq(v1.buttons_table[1][1].text:find("ع%-ذ%-ب") ~= nil, true,
        "roots-viewer: back button names the root")
    v1.buttons_table[1][3].callback()  -- ▶ next
    eq(_shown.title:find("^%(2/") ~= nil, true, "roots-viewer: next opens sibling entry")
    eq(_shown == v1 and _show_count == shows_before_step, true,
        "roots-viewer: ◀ ▶ update IN PLACE (no close/reopen)")
    eq(_shown.text:sub(1, 3), "\239\191\177", "roots-viewer: entry text is PTF-formatted")
    eq(_shown.para_direction_rtl, false,
        "roots-viewer: English-dominant entries render LTR")
    -- KOReader 2026-07 scroll_widget rename: page_turn fields ride
    -- first-class and the boundary hook wires under the new name
    -- (page-turn keys died in the browser — owner 2026-07-18)
    eq(type(_shown.page_turn_callback_next), "function",
        "roots-viewer: page_turn fields ride first-class")
    v1.scroll_widget = { onScrollUp = function() return nil end }
    v1.buttons_table[1][3].callback()  -- ▶ re-wires in place
    local rs_title = _shown.title
    v1.scroll_widget:onScrollUp()
    eq(_shown.title ~= rs_title, true,
        "roots-viewer: boundary hook wired under the scroll_widget name")
    -- release the module handle so later blocks open fresh viewers
    v1.buttons_table[1][1].callback()  -- ← back closes
    eq(QR._entry_viewer, nil, "roots-viewer: back releases the in-place handle")

    -- D-R2-1: frequency-first landing + root entity screen
    local top = QR.topRoots(conn)
    eq(#top, 1252, "roots-top: every Quran-occurring covered root listed")
    eq(top[1].arabic, "اله", "roots-top: dominant-word ranking leads with اله")
    eq(top[1].top_freq, 2699, "roots-top: honest per-lemma count (never summed)")
    eq(top[1].gloss and top[1].gloss ~= "" and true, true,
        "roots-top: rows carry the dominant gloss")
    local sr = QR.searchRoots(conn, "ع-ذ-ب", 10)
    eq(sr[1] and sr[1].arabic, "عذب", "roots-search: dashed query matches")
    eq(sr[1].top_freq, 322, "roots-search: rows carry freq")
    eq(sr[1].gloss ~= nil, true, "roots-search: rows carry gloss")
    local ain2 = QR.rootsByLetter(conn, "ع")
    local adhb_row
    for _i, r in ipairs(ain2) do
        if r.arabic == "عذب" then adhb_row = r end
    end
    eq(adhb_row and adhb_row.top_freq, 322, "roots-letter: rows carry freq")
    eq(adhb_row.gloss ~= nil, true, "roots-letter: rows carry gloss")

    local nav_rt, nav_ri
    local rbrowser = {
        quran = { path = DATA_DIR },
        navigateForward = function(_, t3, i3) nav_rt, nav_ri = t3, i3 end,
        promptSearch = function() end,
    }
    QR.showRoots(rbrowser)
    eq(nav_rt, "Roots", "roots-land: landing title")
    eq(nav_ri[1].text, "Search roots", "roots-land: search path first")
    eq(nav_ri[2].text, "Browse by letter", "roots-land: alphabet stays secondary")
    eq(nav_ri[2].mandatory, "1631", "roots-land: letter path counts all covered roots")
    eq(nav_ri[2].separator, true, "roots-land: paths separated from the ranking")
    eq(#nav_ri, 1254, "roots-land: 2 paths + 1252 ranked roots")
    eq(nav_ri[3].text:find("ا%-ل%-ه · ") ~= nil, true,
        "roots-land: top row = root + dominant gloss")
    eq(nav_ri[3].mandatory, "×2699", "roots-land: top row count")

    nav_ri[3].callback()  -- into the اله entity screen
    eq(nav_rt, "ا-ل-ه", "roots-entity: title is the root")
    eq(nav_ri[1].text:sub(1, #"★"), "★", "roots-entity: starred summary leads")
    eq(nav_ri[#nav_ri].text, "Lane article", "roots-entity: article row closes the screen")
    eq(nav_ri[#nav_ri].mandatory, "11", "roots-entity: article row carries entry count")
    eq(nav_ri[#nav_ri - 1].separator, true,
        "roots-entity: summary separated from the study rows")

    nav_ri[#nav_ri].callback()  -- into the full Lane article
    eq(nav_rt, "Lane: ا-ل-ه", "roots-article: title names the screen (back label)")
    eq(#nav_ri, 11, "roots-article: every usable headword, Lane's order")

    QR.showLetters(rbrowser)
    eq(nav_rt, "By letter", "roots-letters: distinct title (back label)")
    eq(#nav_ri > 20, true, "roots-letters: alphabet listed")
    QR.showSearch(rbrowser, "عذب")
    eq(nav_rt, "Roots: عذب", "roots-search-screen: title carries the query")
    eq(nav_ri[1].text:find("ع%-ذ%-ب · ") ~= nil, true,
        "roots-search-screen: shared row shape")

    -- single-entry root skips the entity screen, opens the entry itself
    local before_nav = nav_rt
    QR.showRoot(rbrowser, "بعثر")
    eq(nav_rt, before_nav, "roots-single: no list screen pushed")
    eq(_shown and _shown.title, "بَعْثَرَ",
        "roots-single: the article's one entry opens directly")
    _shown.buttons_table[1][1].callback()  -- ← releases the viewer handle
    eq(QR._entry_viewer, nil, "roots-single: viewer handle released")

    -- D-R2-1 B2: the morphology package — real-DB round trips over the
    -- PAIRED extracts (word_headword ids target this lane build)
    local morph_db = DATA_ROOT .. "/data/morphology-v1.sqlite"
    local have_morph = io.open(morph_db)
    if have_morph then have_morph:close() end
    if have_morph then
        fake_fs = { [DATA_DIR] = "directory",
            [lane_db] = "file",
            [morph_db] = "file" }
        eq(QR.findMorphDb({ path = DATA_DIR }), morph_db,
            "morph: findMorphDb via plugin-dir fallback")
        local mconn, merr = QR.openMorphPath(morph_db)
        eq(mconn ~= nil, true, "morph: opens with schema check (" .. tostring(merr) .. ")")
        local mq = { path = DATA_DIR }
        eq(QR.pairOk(mq), true, "morph: paired lane build accepted (meta.created)")
        local totals = QR.totalsMap(mq)
        eq(totals ~= nil and totals["نقر"].words, 4, "morph: honest نقر total")
        eq(totals["نقر"].forms, 3, "morph: نقر form count")
        eq(totals["اله"].words, 2851, "morph: honest اله total (measured, never summed)")

        -- the tapped word's own sense: عِظَٰمٗا 79:11:3 → عَظْمٌ "bone",
        -- NOT the root's dominant "great" (the original repro; the
        -- knowledge-base build checks the same word)
        local wh = QR.wordHeadword(mq, 79011003, "عظم")
        eq(wh and wh.headword, "عَظْمٌ", "morph: 79:11:3 lands on bone")
        eq(wh and wh.seq, 7, "morph: article position preserved")
        local whe = QR.entry(conn, wh.lexicon_entry_id)
        eq(whe and whe.headword, "عَظْمٌ",
            "morph: word_headword id resolves in the PAIRED lane build")

        -- B2 grouping: the نقر reference mockup — count desc, ties by
        -- first appearance, mushaf order inside each form
        local order, total = QR.occurrencesByForm(mq, "نقر")
        eq(total, 4, "morph-occ: نقر total")
        eq(#order, 3, "morph-occ: 3 derived forms")
        eq(order[1].key, "نَقِير", "morph-occ: ×2 form ranks first")
        eq(order[1].count, 2, "morph-occ: form count")
        eq(order[2].key, "نُقِرَ", "morph-occ: ×1 ties by first appearance")
        eq(order[3].key, "ناقُور", "morph-occ: trumpet last")
        eq(string.format("%d:%d:%d", order[1].occ[1].surah,
            order[1].occ[1].ayah, order[1].occ[1].word), "4:53:10",
            "morph-occ: mushaf order inside the form")
        eq(order[3].occ[1].gloss, "the trumpet,", "morph-occ: per-occurrence gloss")

        -- entity screen: sense-targeted lead + occurrences row
        mq.displayArabic = function(_, s)
            return (s:gsub("\xD9\x97", "\xD9\x8B")
                :gsub("\xD9\x9E", "\xD9\x8C"):gsub("\xD9\x96", "\xD9\x8D"))
        end
        local mt, mi, mo, goto_s, goto_a
        local mb = {
            quran = mq,
            navigateForward = function(_, t4, i4, _f4, o4) mt, mi, mo = t4, i4, o4 end,
            refreshScreen = function(_, i4) mi = i4 end,
            promptSearch = function() end,
            showAyahPage = function(_, s4, a4) goto_s, goto_a = s4, a4 end,
        }
        QR.showRoot(mb, "عظم", { word_id = 79011003 })
        eq(mi[1].bold, true, "morph-entity: lead row bolded")
        eq(mi[1].text:find("عَظْمٌ", 1, true) ~= nil, true,
            "morph-entity: lead row = the tapped word's sense")
        -- owner 2026-07-27: bold is the lead's ONLY mark — no label,
        -- the row is formatted exactly like the other sense rows
        eq(mi[1].text:find("This word:", 1, true), nil,
            "morph-entity: no lead label, bold alone marks it")
        eq(mi[1].mandatory and mi[1].mandatory:find("×", 1, true) ~= nil,
            true, "morph-entity: lead row carries the standard ×freq")
        eq(mi[2].bold, nil,
            "morph-entity: summary rows stay unbolded (bold = lead only)")
        -- owner 2026-07-27 round 12 (the بيّن-trees case): the lead
        -- row's gloss is the WORD's own Quranic gloss, not Lane's
        -- first clause (apparatus / divergent marginal senses)
        eq(QR.wordGloss(mq, 79011003, "عظم"), "bones",
            "morph-entity: word's own EQTB gloss fetched")
        eq(QR.wordGloss(mq, 999999999, "عظم"), nil,
            "morph-entity: unknown word → nil gloss (honest miss)")
        eq(mi[1].text:find("bones", 1, true) ~= nil, true,
            "morph-entity: lead row shows the word's Quranic gloss")
        eq(mi[#mi].text, "Occurrences", "morph-entity: occurrences row present")
        eq(mi[#mi].mandatory, "×128 · 6 forms", "morph-entity: measured totals shown")
        mi[#mi].callback()
        eq(mt, "ع-ظ-م · ×128", "morph-occ-screen: title carries the honest total")
        eq(mo and mo.multiline, true, "morph-occ-screen: two-line rows")
        eq(#mi, 6, "morph-occ-screen: COLLAPSED by default — form headers only")
        eq(mi[1].bold, true, "morph-occ-screen: form header bolded")
        eq(mi[1].text:sub(1, 4), "▸ ", "morph-occ-screen: collapsed chevron")
        eq(mi[1].mandatory:sub(1, 2), "×", "morph-occ-screen: header carries ×count")
        -- expand every form (each header tap rebuilds in place via
        -- refreshScreen — no navigateForward churn)
        local guard = 0
        repeat
            local did = false
            for _i2, it2 in ipairs(mi) do
                if it2.bold and it2.text:sub(1, 4) == "▸ " then
                    it2.callback()
                    did = true
                    break
                end
            end
            guard = guard + 1
        until not did or guard > 20
        eq(#mi > 6, true, "morph-occ-screen: rows unfold beneath their form")
        eq(mi[1].text:sub(1, 4), "▾ ", "morph-occ-screen: open chevron")
        local row_7911
        for _i2, it2 in ipairs(mi) do
            if it2.mandatory == "79:11:3" then row_7911 = it2 end
        end
        eq(row_7911 ~= nil, true, "morph-occ-screen: S:A:W on the right")
        eq(row_7911.text:find("\xD9\x97", 1, true), nil,
            "morph-occ-screen: QPC tanween display-normalized (no U+0657)")
        eq(row_7911.text:find("\xD9\x8B", 1, true) ~= nil, true,
            "morph-occ-screen: standard fathatan shown instead")
        row_7911.callback()
        eq(goto_s .. ":" .. goto_a, "79:11", "morph-occ-screen: tap opens the ayah page")
        local n_before = #mi
        mi[1].callback()
        eq(#mi < n_before, true, "morph-occ-screen: header tap re-collapses")

        -- honest ranking on the landing (measured totals replace max-freq)
        QR.showRoots(mb)
        eq(mi[3].mandatory, "×2851", "morph-land: top row shows the measured total")

        -- single-entry root WITH occurrence data now gets the entity
        -- screen (the occurrences row is worth one)
        QR.showRoot(mb, "بعثر")
        eq(mt, "ب-ع-ث-ر", "morph-single: entity screen pushed now")
        eq(mi[#mi].text, "Occurrences", "morph-single: occurrences reachable")
        eq(mi[#mi].mandatory, "×2 · 1 forms", "morph-single: totals")

        -- pairing gate: a mismatched build loses ONLY the sense lead
        -- (no bold row — bold is the lead's mark since 2026-07-27)
        QR._pair_ok = false
        QR.showRoot(mb, "عظم", { word_id = 79011003 })
        eq(mi[1].bold, nil,
            "morph-pair: mismatched builds → no sense lead")
        eq(mi[#mi].text, "Occurrences",
            "morph-pair: occurrences stay (no lane ids involved)")
        QR._pair_ok = true
    else
        harness.skip("morphology tests (extract not in data/)")
    end
else
    harness.skip("roots-db tests (extract or sqlite binding unavailable)")
end

-- quran_qul: pure helpers
local QQ = dofile(PLUGIN_DIR .. "/quran_qul.lua")
eq(QQ.stripHtml('<b>Allah</b> (<span class="ar">الله</span>) is the name in the <topic data-id="61">Quran</topic>.'),
    "Allah (الله) is the name in the Quran.", "qul: stripHtml flattens tags")
eq(QQ.stripHtml("a &amp; b &lt;c&gt;  d"), "a & b <c> d", "qul: stripHtml decodes entities")
eq(QQ.stripHtml(nil), "", "qul: stripHtml nil-safe")
local topic_text = QQ.renderTopicText({
    name = "Allah", arabic_name = "الله", n_ayahs = 147,
    description = "<b>Allah</b> is…", wiki_link = "en.wikipedia.org/wiki/Allah",
})
eq(topic_text:sub(1, 3), "\239\191\177", "qul: topic text PTF-formatted")
eq(topic_text:find("×147", 1, true) ~= nil, true, "qul: topic meta includes ayah count")
eq(topic_text:find("Allah is…", 1, true) ~= nil, true, "qul: topic description flattened")

-- Dense similar/phrases pure helpers (owner 2026-07-18 part 2 — the
-- D-R3-14 display half: word slices, ornate-paren run marks, context windows,
-- and the unified pair-view spec)
do
    eq(QQ.sliceWords("a b c d e f", 2, 4), "b c d",
        "qul: sliceWords 1-based inclusive")
    eq(QQ.sliceWords("a b", 1, 3), nil, "qul: sliceWords out-of-range nil")
    eq(QQ.markWords("a b c d e", { { 2, 3 } }), "a ﴿b c﴾ d e",
        "qul: markWords wraps the run")
    eq(QQ.markWords("a b c d e", { { 1, 1 }, { 4, 5 } }), "﴿a﴾ b c ﴿d e﴾",
        "qul: markWords multiple runs")
    eq(QQ.markWords("a b", { { 5, 9 } }), "a b", "qul: markWords skips bad runs")
    eq(QQ.markWords("a b", nil), "a b", "qul: markWords nil runs passthrough")
    -- bold mode (the PTF pair views): bold ALONE, no brackets (owner
    -- 2026-07-26 round 6: with real bold the bookends are clutter)
    eq(QQ.markWords("a b c d e", { { 2, 3 } }, true), "a \239\191\178b c\239\191\179 d e",
        "qul: markWords bold mode = PTF only, no brackets")
    eq(QQ.markWords("a b c", { { 1, 1 } }, true), "\239\191\178a\239\191\179 b c",
        "qul: markWords bold single word")
    eq(QQ.contextWindow("w1 w2 w3 w4 w5 w6 w7 w8 w9 w10", 5, 6, 2),
        "… w3 w4 ﴿w5 w6﴾ w7 w8 …", "qul: contextWindow pads + ellipses")
    eq(QQ.contextWindow("w1 w2 w3", 1, 2, 3), "﴿w1 w2﴾ w3",
        "qul: contextWindow no trim, no ellipses")
    eq(QQ.contextWindow("w1 w2 w3", 2, 2, 0), "… ﴿w2﴾ …",
        "qul: contextWindow single-word run")
    eq(QQ.contextWindow("w1 w2 w3", 1, 3, 2), "w1 w2 w3",
        "qul: contextWindow full-run = NO marks (round 7: 100% rows)")
    local sp = QQ.similarPairSpec{
        kind = "wording", score = 69,
        a = { surah = 2, ayah = 255, name = "Al-Baqarah",
            text = "t1 t2 t3", translation = "TA" },
        b = { surah = 42, ayah = 4, name = "Ash-Shuraa",
            text = "u1 u2 u3 u4", translation = "TB" },
        a_runs = { { 1, 2 } }, b_runs = { { 2, 4 } },
        a_cov = 20, b_cov = 34, n_words = 10,
    }
    eq(sp.title, "2:255 ↔ 42:4", "pair-spec: bare pair title (no kind prefix)")
    eq(sp.text:sub(1, 3), "\239\191\177",
        "pair-spec: PTF surface (bold-capable)")
    local spc = QQ.similarPairSpec{
        kind = "wording", score = 1, pos = 3, total = 12,
        a = { surah = 2, ayah = 255 }, b = { surah = 42, ayah = 4 },
    }
    eq(spc.title, "2:255 ↔ 42:4 · 3/12",
        "pair-spec: list position rides the title")
    local spm = QQ.similarPairSpec{
        kind = "meaning", score = 2, common_roots = 3,
        shared_roots = { "ش-ي-أ", "ذ-ه-ب" },
        a = { surah = 14, ayah = 19 }, b = { surah = 4, ayah = 133 },
    }
    eq(spm.text:find("Shared roots: ش-ي-أ · ذ-ه-ب", 1, true) ~= nil, true,
        "pair-spec: meaning evidence line lists the roots")
    eq(spm.text:find("shared roots", 1, true), nil,
        "pair-spec: evidence owns the count (no stored-count double line)")
    eq(sp.text:find("Matched wording · 69% · 10 matched words", 1, true) ~= nil,
        true, "pair-spec: meta leads with % and word count")
    eq(sp.text:find("(20% of 2:255 · 34% of 42:4)", 1, true) ~= nil, true,
        "pair-spec: per-side coverage")
    eq(sp.text:find("Matched wording is in bold.", 1, true) ~= nil, true,
        "pair-spec: bold legend when runs exist")
    eq(sp.text:find("￲t1 t2￳ t3", 1, true) ~= nil, true,
        "pair-spec: a-side run bold, no brackets")
    eq(sp.text:find("u1 ￲u2 u3 u4￳", 1, true) ~= nil, true,
        "pair-spec: b-side run bold, no brackets")
    eq(sp.text:find("\239\180\191", 1, true), nil,
        "pair-spec: no ornate brackets anywhere in the PTF surface")
    eq(sp.text:find("￲Al-Baqarah 2:255￳", 1, true) ~= nil, true,
        "pair-spec: locus headers bold")
    eq(sp.text:find("TA", 1, true) ~= nil, true,
        "pair-spec: translations included")
    local sp2 = QQ.similarPairSpec{
        kind = "meaning", score = 2, common_roots = 3,
        a = { surah = 2, ayah = 255 }, b = { surah = 3, ayah = 2 },
    }
    eq(sp2.text:find("Related in meaning · QurSim · strong · 3 shared roots",
        1, true) ~= nil, true, "pair-spec: meaning meta (strong + roots)")
    eq(sp2.title, "2:255 ↔ 3:2",
        "pair-spec: meaning pair titled bare")
    local sp3 = QQ.similarPairSpec{
        kind = "phrase", count = 4,
        a = { surah = 2, ayah = 3, text = "x1 x2 x3 x4" },
        b = { surah = 8, ayah = 3, text = "y1 y2 y3" },
        a_runs = { { 1, 2 } }, b_runs = { { 2, 3 } },
    }
    eq(sp3.title, "2:3 ↔ 8:3", "pair-spec: phrase pair titled bare")
    eq(sp3.text:find("Repeated phrase ×4", 1, true) ~= nil, true,
        "pair-spec: phrase meta = ×count")
    eq(sp3.text:find("The repeated phrase is in bold.", 1, true) ~= nil, true,
        "pair-spec: phrase bold legend")
    eq(sp3.text:find("￲x1 x2￳ x3 x4", 1, true) ~= nil, true,
        "pair-spec: phrase a-side bold, no brackets")
    eq(sp3.text:find("y1 ￲y2 y3￳", 1, true) ~= nil, true,
        "pair-spec: phrase b-side bold, no brackets")
end

-- quran_qul: real-DB round trip (skipped when the build or sqlite missing)
local qul_db = DATA_ROOT .. "/output/qul_data/qul-v1.sqlite"
local have_qul = io.open(qul_db)
if have_qul then have_qul:close() end
if have_qul and sq3_ok then
    local qconn, qerr = QQ.openPath(qul_db)
    eq(qconn ~= nil, true, "qul-db: opens with schema check (" .. tostring(qerr) .. ")")
    local th = QQ.themesFor(qconn, 2, 7)
    eq(#th, 1, "qul-db: one theme covers 2:7 (deduped)")
    eq(th[1].theme:find("Warning", 1, true) ~= nil, true, "qul-db: theme text")
    -- similarFor is now bidirectional (owner repro 2026-07-17): 1:1's
    -- list gains reverse-side pairs; 27:30 must still be present with
    -- its score, ordering by score across BOTH directions
    local sim = QQ.similarFor(qconn, 1, 1)
    local sim_hit, sim_sorted = nil, true
    for i, p in ipairs(sim) do
        if p.surah == 27 and p.ayah == 30 then sim_hit = p end
        if i > 1 and sim[i - 1].score < p.score then sim_sorted = false end
    end
    eq(sim_hit ~= nil, true, "qul-db: 27:30 among 1:1's similar pairs")
    eq(sim_hit and sim_hit.score, 80, "qul-db: similarity score")
    eq(sim_sorted, true, "qul-db: similar list ordered by score (both directions)")
    local tps = QQ.topicsFor(qconn, 1, 1)
    local has_allah = false
    for _i, t in ipairs(tps) do
        if t.name == "Allah" then has_allah = true end
    end
    eq(has_allah, true, "qul-db: 1:1 topics include Allah")
    eq(#QQ.topicRoots(qconn), 3, "qul-db: three thematic roots")
    local ph = QQ.phrasesFor(qconn, 2, 23)
    eq(#ph, 2, "qul-db: 2:23 in two phrase groups")
    eq(ph[1].src_surah ~= nil and ph[1].src_from ~= nil, true,
        "r3-f22: phrase groups carry source word positions")
    eq(#QQ.phraseOccurrences(qconn, ph[1].group_id) > 60, true,
        "qul-db: group occurrences listed")
    local counts = QQ.countsFor(qconn, 2, 23)
    eq(counts.similar, 1, "qul-db: countsFor similar")
    -- ND-12: the count matches the CONSOLIDATED screen (raw = 2 groups)
    eq(counts.phrases, 1, "qul-db: countsFor phrases = consolidated rows")

    -- ND-12 phrase consolidation: QUL stores nested variants as
    -- separate groups (2:30 "قال / وإذ": the same sentence twice);
    -- nested ayah sets with overlapping anchor extents fold into the
    -- wider-sharing group, anchors carry per-site extents
    local con23 = QQ.phrasesForConsolidated(qconn, 2, 23)
    eq(#con23, 1, "nd12-phr: 2:23 nested variant folds (2 raw groups)")
    eq(con23[1].group_id, ph[1].group_id, "nd12-phr: widest sharing kept")
    eq(con23[1].anchor_ayah, 23, "nd12-phr: anchor at the scoped ayah")
    eq(con23[1].anchor_from ~= nil and con23[1].anchor_to ~= nil, true,
        "nd12-phr: anchor extent recorded")
    local con30 = QQ.phrasesForConsolidated(qconn, 2, 30)
    eq(#con30, 1, "nd12-phr: the 2:30 repro shows ONE row")
    eq(con30[1].count, 3, "nd12-phr: kept group is the ×3 core")
    eq(con30[1].anchor_from, 1, "nd12-phr: site extent starts at w1 (وإذ)")
    eq(con30[1].anchor_to, 4, "nd12-phr: site extent spans w1-4")
    eq(#QQ.phrasesForConsolidated(qconn, 2, 255), 2,
        "nd12-phr: different sharing sets do NOT merge (2:255)")
    local raw18 = #QQ.phrasesInSurah(qconn, 18)
    local con18 = #QQ.phrasesInSurahConsolidated(qconn, 18)
    eq(raw18 > con18 and con18 > 30, true,
        "nd12-phr: surah screen consolidates without collapsing")
    -- pure: non-nested sets and other-ayah anchors never fold
    local socc = {
        [1] = { { surah = 1, ayah = 1, w_from = 1, w_to = 4 },
                { surah = 9, ayah = 9, w_from = 2, w_to = 5 } },
        [2] = { { surah = 1, ayah = 1, w_from = 2, w_to = 4 },
                { surah = 7, ayah = 7, w_from = 1, w_to = 3 } },
        [3] = { { surah = 1, ayah = 2, w_from = 1, w_to = 3 } },
        [4] = { { surah = 1, ayah = 1, w_from = 2, w_to = 3 },
                { surah = 9, ayah = 9, w_from = 1, w_to = 2 } },
    }
    local skept = QQ.consolidatePhraseGroups({
        { group_id = 1, count = 2 }, { group_id = 2, count = 2 },
        { group_id = 3, count = 1 }, { group_id = 4, count = 2 },
    }, function(gid) return socc[gid] end, 1, nil)
    eq(#skept, 3, "nd12-phr pure: subset folds; non-nested + other-ayah kept")
    eq(skept[1].group_id == 1 and skept[2].group_id == 2
        and skept[3].group_id == 3, true,
        "nd12-phr pure: order preserved, g4 folded into g1")
    eq(skept[3].anchor_ayah, 2, "nd12-phr pure: per-group anchor ayah")

    -- word axis: standalone ۞ tokens drop out, so morphology word_pos
    -- marks land on the right rendered token
    eq(QQ.wordAxisMap("\219\158 \216\168 \216\168")[2], 3,
        "qul-axis: ayah-mark token dropped from the word axis")
    eq(QQ.wordAxisMap("\216\168 \216\168")[2], 2,
        "qul-axis: plain ayahs map 1:1")

    -- meaning-pair evidence: shared roots computed from morphology
    -- (the owner's 14:19 ↔ 4:133 QurSim example shares شيأ/ذهب/أتي)
    local morph_db2 = DATA_ROOT .. "/data/morphology-v1.sqlite"
    local have_m2 = io.open(morph_db2)
    if have_m2 then
        have_m2:close()
        local SQ3m = require("lua-ljsqlite3/init")
        local mc2 = SQ3m.open(morph_db2, "ro")
        local names = QQ.sharedRootEvidence(mc2, 14, 19, 4, 133, nil, nil)
        eq(names ~= nil and #names >= 3, true,
            "sr-evidence: 14:19 ↔ 4:133 share roots")
        local has_dhahab = false
        for _i, n in ipairs(names) do
            if n:find("ذ%-ه%-ب") then has_dhahab = true end
        end
        eq(has_dhahab, true, "sr-evidence: ذ-ه-ب among the shared roots")
        eq(QQ.sharedRootEvidence(mc2, 108, 2, 111, 4, nil, nil), nil,
            "sr-evidence: no shared roots -> nil (108:2 vs 111:4)")
        mc2:close()
    else
        harness.skip("sr-evidence tests (morphology extract not staged)")
    end

    -- R3-F22: the phrase itself from the Hafs text (word-slice by the
    -- group's source positions; verified against the real db offsets)
    local pt_q = {
        _textModule = function()
            return {
                ensureDb = function() return true end,
                ayah = function(_c, _r, s2, a2)
                    if s2 == 2 and a2 == 29 then
                        return { text = "w1 w2 w3 w4 alpha beta gamma w8" }
                    end
                end,
            }
        end,
    }
    eq(QQ.phraseText(pt_q, { src_surah = 2, src_ayah = 29,
        src_from = 5, src_to = 7 }), "alpha beta gamma",
        "r3-f22: phrase = word slice src_from..src_to")
    eq(QQ.phraseText(pt_q, { src_surah = 2, src_ayah = 29,
        src_from = 7, src_to = 99 }), nil,
        "r3-f22: out-of-range positions -> nil (fallback row)")
    eq(QQ.phraseText({}, { src_surah = 1, src_ayah = 1,
        src_from = 1, src_to = 1 }), nil,
        "r3-f22: no text package -> nil (opaque row survives)")

    -- Browser integration: the unified ayah page gains the connection
    -- items (77:33 has 1 theme + 5 topics; similar/phrases are 0 and
    -- hidden). Seed the instance cache so the browser reuses the opened
    -- module.
    bq._qul_mod = QQ
    local uap_read
    bq._readerModule = function()
        return { showAyah = function(_q, s2, a2)
            uap_read = s2 .. ":" .. a2
            return true
        end }
    end
    QB.show(bq, QA)
    _shown.item_table[1].callback()  -- Current position → surah page (round 6)
    _shown.item_table[1].callback()  -- range row → unified ayah page
    local pos2 = _shown.item_table
    eq(#pos2, 10, "qul-uap: 6 base items + all 4 conn rows (R3-F19: zero-count rows dimmed, not hidden)")
    local rows_by_text = {}
    for _i, it in ipairs(pos2) do rows_by_text[it.text] = it end
    eq(rows_by_text["Themes"] ~= nil, true, "qul-uap: themes item present")
    eq(rows_by_text["Topics"] ~= nil, true, "qul-uap: topics item present")
    eq(rows_by_text["Themes"].dim, nil, "qul-uap: live conn row not dimmed")
    eq(rows_by_text["Themes"].mandatory ~= nil, true,
        "qul-uap: conn rows carry counts (F20)")
    eq(rows_by_text["Similar ayahs"] ~= nil, true,
        "qul-uap: zero-count similar row present")
    eq(rows_by_text["Similar ayahs"].dim, true,
        "qul-uap: zero-count row dimmed (F19)")
    eq(rows_by_text["Repeated phrases (mutashabihat)"].dim, true,
        "qul-uap: zero-count phrases row dimmed (F19)")
    pos2[1].callback()  -- Translations → in-browser Reader
    eq(uap_read, "77:33", "qul-uap: Read routes to the Reader in-browser")

    -- surah HUB with the real db: connection rows counted and live
    QB.show(bq, QA)
    _shown.item_table[3].callback()  -- Surahs
    _shown.item_table[2].callback()  -- surah 2 screen
    local hub2 = {}
    for _i, it in ipairs(_shown.item_table) do hub2[it.text] = it end
    eq(hub2["Themes"].dim, nil, "hub: themes live with the qul package")
    eq(tonumber(hub2["Themes"].mandatory) > 0, true,
        "hub: surah-2 theme count")
    eq(tonumber(hub2["Topics"].mandatory) > 0, true,
        "hub: surah-2 topic count")
    eq(tonumber(hub2["Repeated phrases (mutashabihat)"].mandatory) > 0, true,
        "hub: surah-2 phrase-group count")
    hub2["Themes"].callback()
    eq(_shown.item_table[1].text:find("Read as one page", 1, true) ~= nil,
        true, "hub: themes row lands the per-surah theme list (flow first)")

    -- Wave S: topic counts, flat browse, LIKE search (real qul db)
    eq(QQ.topicCount(qconn), 2512, "qul-s: topic count")
    local all_t = QQ.allTopics(qconn)
    eq(#all_t, 2512, "qul-s: allTopics complete")
    eq(all_t[1].name <= all_t[2].name, true, "qul-s: allTopics sorted")
    local troots = QQ.topicRoots(qconn)
    eq(#troots, 3, "qul-s: three tree roots")
    eq(troots[1].n_children and troots[1].n_children > 0, true,
        "qul-s: tree roots carry child counts")
    local hits = QQ.searchTopics(qconn, "Allah", 50)
    eq(#hits > 0, true, "qul-s: topic search finds Allah")
    local th_hits = QQ.searchThemes(qconn, "Warning", 10)
    eq(#th_hits > 0, true, "qul-s: theme search finds Warning")
    -- F28: both sides fold through quran_norm — the Quranic written
    -- form (wasla + shadda + fatha) must hit the stored bare الله,
    -- and English matching stays case-insensitive
    eq(#QQ.searchTopics(qconn, "ٱللَّه", 50) > 0, true,
        "qul-s: topic search folds Arabic orthography (F28)")
    eq(#QQ.searchTopics(qconn, "allah", 50) > 0, true,
        "qul-s: folded topic search keeps ASCII case-insensitivity")
    eq(#QQ.searchTopics(qconn, "zzz no such topic", 5), 0,
        "qul-s: folded search still misses honestly")

    -- Topics landing: search-first + flat + counted tree (design D5)
    QB.show(bq, QA)
    _shown.item_table[6].callback()  -- Themes & connections group (R4)
    _shown.item_table[1].callback()  -- Topics leads the group
    local topics_items = _shown.item_table
    eq(topics_items[1].text, "Search topics", "qul-s: topics landing search row")
    eq(topics_items[2].text, "All topics (A–Z)", "qul-s: flat browse row")
    eq(topics_items[2].mandatory, "2512", "qul-s: flat browse total count")
    eq(#topics_items, 5, "qul-s: 2 tools + 3 counted tree roots")
    eq(topics_items[3].mandatory ~= nil, true, "qul-s: tree root shows counts")

    -- qul v1.1: the upstream "Doctraine" typo is fixed at build time
    local root_names = {}
    for _i, tr in ipairs(troots) do root_names[tr.name] = true end
    eq(root_names["Doctrine"], true, "qul-v1.1: Doctrine root (typo fixed at build)")
    eq(root_names["Doctraine"], nil, "qul-v1.1: upstream typo absent")

    -- Topic connections (dynamic-xray linked-items idiom): up + sideways
    local mosque = QQ.topic(qconn, 63)
    eq(mosque.related_topics, "45,167,52", "qul-conn: related ids on the topic row")
    local rel = QQ.relatedTopics(qconn, mosque)
    eq(#rel, 3, "qul-conn: related topics resolved with counts")
    eq(rel[1].n_ayahs ~= nil, true, "qul-conn: related rows carry counts")
    eq(#QQ.relatedTopics(qconn, { related_topics = "" }), 0,
        "qul-conn: no links -> empty (most topics)")
    local dparents = QQ.topicParents(qconn, 1885)  -- "Basic tenets"
    eq(dparents[1] and dparents[1].name, "Doctrine",
        "qul-conn: parent row points up the tree")
    eq(#QQ.topicParents(qconn, 1882), 0, "qul-conn: tree roots have no parents")

    -- Theme screen (connections-first entity screen)
    local ttopics = QQ.themeTopics(qconn, 2, 6, 7)
    eq(#ttopics, 11, "qul-theme: topics attached within the range")
    eq(ttopics[1].n_ayahs ~= nil, true, "qul-theme: topic rows carry counts")
    local nav_t, nav_i
    local thbrowser = {
        quran = { surahName = function(_, s2) return "Surah" .. s2 end },
        navigateForward = function(_, ti, it) nav_t, nav_i = ti, it end,
    }
    QQ.showTheme(thbrowser, { theme = "Warning to disbelievers",
        surah = 2, ayah_from = 6, ayah_to = 7 })
    eq(nav_t:find("2:6\226\128\1477", 1, true) ~= nil, true,
        "qul-theme: title carries the range")
    eq(nav_i[1].text, "Read this passage", "qul-theme: flow action first")
    eq(nav_i[2].text, "Go to this passage in the book", "qul-theme: goto action")
    local n_conn, n_range_ayahs = 0, 0
    for _i, it in ipairs(nav_i) do
        if it.text:find("^In this passage: ") then n_conn = n_conn + 1 end
        if it.text:find("^Surah2 2:%d+$") then n_range_ayahs = n_range_ayahs + 1 end
    end
    eq(n_conn, 11, "qul-theme: 'In this passage:' topic rows (D-R3-6 labels)")
    eq(n_range_ayahs, 2, "qul-theme: one row per ayah in the range")
    -- D-R3-6: a topic screen's sideways links read "Related:" — the
    -- same ≈ glyph no longer means two different things
    QQ.showTopic(thbrowser, 63)  -- mosque: related ids 45,167,52
    local n_rel = 0
    for _i, it in ipairs(nav_i) do
        if it.text:find("^Related: ") then n_rel = n_rel + 1 end
    end
    eq(n_rel, 3, "qul-conn: related rows labeled 'Related:' (D-R3-6)")

    -- ND-17 entry-context promotion (owner 2026-07-26): entered from a
    -- surah-scoped path, that surah's occurrences pin to the top under
    -- a bold inert header; ordering not filtering (rows only grow by
    -- the header, nothing dropped)
    local m_ayahs = QQ.topicAyahs(qconn, 63)
    eq(#m_ayahs > 1, true, "promo-topic: mosque topic has occurrences")
    local psurah = m_ayahs[#m_ayahs].surah
    local n_ps = 0
    for _i, sa in ipairs(m_ayahs) do
        if sa.surah == psurah then n_ps = n_ps + 1 end
    end
    QQ.showTopic(thbrowser, 63)
    local n_topic_global = #nav_i
    QQ.showTopic(thbrowser, 63, { entry_surah = psurah })
    eq(#nav_i, n_topic_global + 1, "promo-topic: ordering not filtering")
    local hdr_i
    for _i, it in ipairs(nav_i) do
        if it.text == ("In Surah" .. psurah .. " (" .. n_ps .. ")") then
            hdr_i = _i break
        end
    end
    eq(hdr_i ~= nil, true, "promo-topic: header names entry surah + count")
    eq(nav_i[hdr_i].bold, true, "promo-topic: header bold")
    eq(nav_i[hdr_i].select_enabled, false, "promo-topic: header inert")
    eq(nav_i[hdr_i].callback, nil, "promo-topic: header has no callback")
    eq(nav_i[hdr_i + 1].text:find("^Surah" .. psurah .. " ") ~= nil, true,
        "promo-topic: pinned occurrence rows follow the header")
    eq(nav_i[hdr_i + n_ps].separator, true,
        "promo-topic: separator closes the pinned block")
    eq(nav_i[hdr_i + n_ps + 1].text:find("^Surah" .. psurah .. " "), nil,
        "promo-topic: full list resumes after the pin")
    -- threading: the hub topics list passes its surah down
    QQ.showTopicsForSurah(thbrowser, psurah)
    nav_i[1].callback()
    local promo_hit = false
    for _i, it in ipairs(nav_i) do
        if it.bold and it.text:find("^In Surah" .. psurah .. " %(") then
            promo_hit = true break
        end
    end
    eq(promo_hit, true, "promo-topic: hub topic list arrives promoted")

    -- theme LIST rows route to the theme screen now (not straight to UAP)
    QQ.showThemeItems(thbrowser,
        { { theme = "W", surah = 2, ayah_from = 6, ayah_to = 7 } }, "T", nil)
    nav_i[1].callback()
    eq(nav_t:find("2:6\226\128\1477", 1, true) ~= nil, true,
        "qul-theme: theme list row opens the theme screen")

    -- Themes-as-flow (Wave P): pure renderer
    local flow = QQ.renderThemesFlow("Themes · X", {
        { theme = "Alpha", surah = 2, ayah_from = 1, ayah_to = 2 },
        { theme = "Beta", surah = 2, ayah_from = 3, ayah_to = 3 },
    }, function(s2, a2) return "T" .. s2 .. ":" .. a2 end)
    eq(flow:sub(1, 3), "\239\191\177", "flow: PTF-formatted")
    eq(flow:find("2:1\226\128\1472 \194\183 Alpha", 1, true) ~= nil, true,
        "flow: bolded range heading")
    eq(flow:find("1. T2:1", 1, true) ~= nil, true, "flow: numbered translation paras")
    eq(flow:find("3. T2:3", 1, true) ~= nil, true, "flow: second theme's range rendered")
    local outline = QQ.renderThemesFlow("t", {
        { theme = "A", surah = 1, ayah_from = 1, ayah_to = 1 },
    }, nil)
    eq(outline:find("1%. "), nil, "flow: headings-only outline without the text package")

    -- Themes-as-flow: list row wiring + Reader handoff
    local nav_title2, nav_items2, nav_opts2, flow_spec
    local fbrowser = {
        quran = {
            _readerModule = function()
                return { show = function(spec) flow_spec = spec end }
            end,
        },
        navigateForward = function(_, t2, i2, _f2, o2)
            nav_title2, nav_items2, nav_opts2 = t2, i2, o2
        end,
    }
    QQ.showThemeItems(fbrowser,
        { { theme = "Warning", surah = 2, ayah_from = 6, ayah_to = 7 } },
        "Themes 2:7", { flow = true })
    eq(nav_title2, "Themes 2:7", "flow: list still opens")
    eq(nav_opts2 and nav_opts2.multiline, true,
        "flow: theme lists request two-line rows (D-R3-6)")
    eq(#nav_items2, 2, "flow: one flow row + one theme row")
    eq(nav_items2[1].text:find("Read as one page", 1, true) ~= nil, true,
        "flow: flow row prepended")
    nav_items2[1].callback()
    eq(flow_spec.title, "Themes 2:7", "flow: Reader title carries the scope")
    eq(flow_spec.back_label, "←",
        "flow: browser-launched stack bottom shows the bare arrow (D-R3-8)")
    eq(flow_spec.text:find("2:6\226\128\1477 \194\183 Warning", 1, true) ~= nil, true,
        "flow: heading in the Reader body (outline mode: no text module)")

    -- D-R3-6 collapse: Themes root = ONE screen (per-surah bolded flow
    -- row + that surah's themes; the intermediate surah list is gone)
    local cb_t, cb_i, cb_o
    local cbrowser = {
        quran = { surahName = function(_, s2) return "Surah" .. s2 end },
        navigateForward = function(_, t2, i2, _f2, o2)
            cb_t, cb_i, cb_o = t2, i2, o2
        end,
    }
    QQ.showThemesBrowse(cbrowser)
    eq(cb_t, "Themes", "themes-collapse: lands the single Themes screen")
    eq(cb_o and cb_o.multiline, true,
        "themes-collapse: two-line untruncated theme rows (D-R3-6)")
    eq(cb_i[1].bold, true, "themes-collapse: surah flow row bolded")
    eq(cb_i[1].text:find("^1%. Surah1 · Read as one page") ~= nil, true,
        "themes-collapse: surah leads with its read-as-one-page flow row")
    local n_flow, n_theme = 0, 0
    for _i, it in ipairs(cb_i) do
        if it.bold then n_flow = n_flow + 1 else n_theme = n_theme + 1 end
    end
    eq(n_theme, 1049, "themes-collapse: all 1,049 themes on the one screen")
    eq(n_flow > 0 and n_flow <= 114, true,
        "themes-collapse: one flow row per surah with themes")
    eq(cb_i[2].bold, nil, "themes-collapse: theme rows unbolded")
    eq(cb_i[2].mandatory:find("^1:") ~= nil, true,
        "themes-collapse: theme row carries its S:range")
else
    harness.skip("qul-db tests (build output or sqlite binding unavailable)")
end

-- quran_connections (DA-7): pure helpers, then a real-DB round trip
-- against the staged extract (data/connections-v1.sqlite).
-- (do-block scoped: the main chunk is at the LuaJIT 200-local limit)
do
local QC = dofile(PLUGIN_DIR .. "/quran_connections.lua")
eq(select(1, QC.keyToSA(18083)), 18, "cx: keyToSA surah")
eq(select(2, QC.keyToSA(18083)), 83, "cx: keyToSA ayah")
eq(QC.storyLabel("kahf"), "Stories of Al-Kahf", "cx: known story label")
eq(QC.storyLabel("some-new-cycle"), "Some New Cycle",
    "cx: unknown story key degrades to title case")
eq(QC.spanLabel(18083, 18102), "18:83\226\128\147102", "cx: span label")
eq(QC.spanLabel(2246, 2246), "2:246", "cx: single-ayah span collapses")
local du = QC.diffPairs(
    { { surah = 3, ayah = 2 }, { surah = 13, ayah = 9 } },
    { { surah = 3, ayah = 2 } })
eq(#du, 1, "cx: diffPairs drops pairs already in the wording list")
eq(du[1].surah .. ":" .. du[1].ayah, "13:9", "cx: diffPairs keeps the rest")
eq(QC.semanticFloor({ settings = { readSetting = function() return 80 end } }),
    2, "cx: strict wording floor maps to strong-only semantic")
eq(QC.semanticFloor({ settings = { readSetting = function() return 0 end } }),
    1, "cx: 'all' wording floor shows every shipped pair")
eq(QC.semanticFloor(nil), 2, "cx: no settings defaults to strict")
local refs = QC.parseRefs('["18:83", "2:30-33", "junk"]')
eq(#refs, 2, "cx: parseRefs takes s:a and s:a-b, skips junk")
eq(refs[1][1] .. ":" .. refs[1][2] .. "-" .. refs[1][3], "18:83-83",
    "cx: single ref degenerate span")
eq(refs[2][3], 33, "cx: range ref end")
local sorted = QC.sortUnits({
    { id = 3, seq = 2, parent_id = 1, title = "ep2" },
    { id = 1, seq = 1, title = "peri" },
    { id = 2, seq = 1, parent_id = 1, title = "ep1" },
    { id = 4, seq = 2, title = "peri2" },
})
eq(sorted[1].id .. sorted[2].id .. sorted[3].id .. sorted[4].id, "1234",
    "cx: units sort top-level by seq with children nested after parents")
eq(sorted[2].depth, 1, "cx: children carry depth for indenting")
local ftext = QC.renderFigureText({ name_en = "Mother of Moses",
    name_ar = "أم موسى", figure_type = "person", named_in_quran = 0,
    quranic_name = "أُمِّ مُوسى", tradition_name = "Yūkābid",
    summary = "S." })
eq(ftext:find("Not named in the Quran", 1, true) ~= nil, true,
    "cx: unnamed figure states it plainly")
eq(ftext:find("Yūkābid", 1, true) ~= nil, true,
    "cx: tradition name rendered")
eq(ftext:find("research candidate", 1, true) ~= nil, true,
    "cx: A2 data-status label carried (label, don't filter)")

local cx_db = DATA_ROOT .. "/data/connections-v1.sqlite"
local have_cx = io.open(cx_db)
if have_cx then have_cx:close() end
if have_cx and sq3_ok then
    fake_fs = { [DATA_DIR] = "directory",
        [cx_db] = "file" }
    eq(QC.findDb({ path = DATA_DIR }), cx_db, "cx-db: findDb via plugin-dir fallback")
    local cconn, cerr = QC.openPath(cx_db)
    eq(cconn ~= nil, true, "cx-db: opens with schema check (" .. tostring(cerr) .. ")")
    eq(QC.figureCount(cconn), 70, "cx-db: 70 figures")
    eq(QC.storyCount(cconn), 11, "cx-db: 11 story cycles")
    local figs = QC.allFigures(cconn)
    eq(#figs, 70, "cx-db: all figures listed")
    eq(figs[1].name_en, "Moses", "cx-db: frequency-first landing (Moses tops)")
    eq(figs[1].n_ayahs, 131, "cx-db: Moses named in 131 ayahs")
    local musa = QC.figure(cconn, figs[1].id)
    eq(musa.slug, "musa", "cx-db: figure fetch by id")
    eq(musa.figure_type, "prophet", "cx-db: figure type")
    eq(musa.status, "candidate", "cx-db: candidate status ships as a label")
    local mayahs = QC.figureAyahs(cconn, musa.id)
    eq(#mayahs, 131, "cx-db: figureAyahs distinct count")
    eq(mayahs[1].surah .. ":" .. mayahs[1].ayah, "2:51",
        "cx-db: first Musa mention 2:51 (mushaf order)")
    eq(#QC.figureUnits(cconn, musa.id), 3, "cx-db: Musa in 3 story units")
    local rel = QC.relatedFigures(cconn, musa.id)
    eq(#rel > 0, true, "cx-db: related figures via shared units")
    local sts = QC.stories(cconn)
    eq(#sts, 11, "cx-db: stories list")
    eq(sts[1].story, "adam-iblis", "cx-db: cycles in mushaf order (2:30 first)")
    local kahf = QC.unitsForStory(cconn, "kahf")
    eq(#kahf, 9, "cx-db: kahf cycle = 9 units")
    eq(kahf[1].depth, 0, "cx-db: pericopes lead")
    local dq
    for _i, u in ipairs(kahf) do
        if u.slug == "kahf-dhu-al-qarnayn" then dq = u end
    end
    eq(dq ~= nil, true, "cx-db: DQ pericope present")
    eq(QC.spanLabel(dq.from_ayah_key, dq.to_ayah_key), "18:83\226\128\147102",
        "cx-db: DQ span 18:83-102 (the Z7 canary)")
    eq(#QC.unitChildren(cconn, dq.id), 5, "cx-db: DQ has 5 episodes")
    local containing = QC.unitsContaining(cconn, 18, 86)
    eq(#containing, 2, "cx-db: 18:86 sits in 2 nested units")
    eq(containing[1].slug, "dq-west", "cx-db: narrowest unit first")
    local at = QC.figuresAt(cconn, 18, 86)
    eq(#at, 1, "cx-db: one figure at 18:86")
    eq(at[1].name_en:find("Qarnayn") ~= nil, true, "cx-db: Dhu al-Qarnayn")
    eq(at[1].by_ref, true,
        "cx-db: DQ reachable via curated refs (no PN occurrence exists)")
    local at12 = QC.figuresAt(cconn, 12, 26)
    local aziz_hit = false
    for _i, f2 in ipairs(at12) do
        if f2.name_en:find("Az", 1, true) then aziz_hit = aziz_hit or f2.by_ref end
    end
    eq(aziz_hit, true, "cx-db: ref SPAN covers 12:26 (al-Aziz 12:25-29)")
    local s12 = QC.figuresInSurah(cconn, 12)
    eq(s12[1].name_en, "Joseph", "cx-db: surah-12 characters led by Yusuf")
    eq(#QC.unitsInSurah(cconn, 18), 10, "cx-db: surah-18 story passages")
    -- semantic layer: score >= 1 only, both directions, strength floor
    local sem_strong = QC.semanticFor(cconn, 2, 255, 2)
    local kursi_3_2 = false
    for _i, p in ipairs(sem_strong) do
        if p.surah == 3 and p.ayah == 2 then kursi_3_2 = true end
        eq(p.score >= 2, true, "cx-db: strict floor keeps strong only")
    end
    eq(kursi_3_2, true, "cx-db: ayat-al-kursi ↔ 3:2 (the U2 canary)")
    local sem_all = QC.semanticFor(cconn, 2, 255, 1)
    eq(#sem_all, 23, "cx-db: floor 1 shows all shipped pairs (union, deduped)")
    local rev = QC.semanticFor(cconn, 3, 2, 1)
    local rev_hit = false
    for _i, p in ipairs(rev) do
        if p.surah == 2 and p.ayah == 255 then rev_hit = true end
    end
    eq(rev_hit, true, "cx-db: reverse direction reachable (3:2 sees 2:255)")
    -- phrase spans (D-R3-14 feed; semantics = ranges in the TO ayah)
    local ps = QC.phraseSpans(cconn, 1, 1, 27, 30)
    eq(ps ~= nil, true, "cx-db: phrase spans row present")
    eq(ps.match_words[1][1] .. "-" .. ps.match_words[1][2], "5-8",
        "cx-db: basmala words 5-8 of 27:30 (verified semantics)")
    eq(ps.coverage, 50, "cx-db: coverage = % of the TO ayah matched")
    eq(ps.matched_words_count, 4, "cx-db: matched word count")

    -- screens: Figures / Stories / figure entity / unit
    local nav_t, nav_i, nav_o
    local cxb = {
        quran = { path = DATA_DIR,
            surahName = function(_, s2) return "Surah" .. s2 end },
        navigateForward = function(_, t2, i2, _f2, o2)
            nav_t, nav_i, nav_o = t2, i2, o2
        end,
        qulModule = function() return QQ end,
    }
    QC.showFigures(cxb)
    eq(nav_t, "Figures", "cx-screens: figures landing")
    eq(#nav_i, 70, "cx-screens: all 70 figures listed")
    eq(nav_i[1].text:find("Moses", 1, true) ~= nil, true,
        "cx-screens: Moses first (frequency-first)")
    eq(nav_i[1].mandatory:find("131", 1, true) ~= nil, true,
        "cx-screens: ayah count in the count column")
    QC.showStories(cxb)
    eq(nav_t, "Narratives", "cx-screens: narratives landing")
    eq(#nav_i, 11, "cx-screens: 11 cycles")
    QC.showStory(cxb, "kahf")
    eq(nav_t, "Stories of Al-Kahf", "cx-screens: story screen titled")
    eq(#nav_i, 9, "cx-screens: kahf units listed")
    local dq_row
    for _i, it in ipairs(nav_i) do
        if it.text:find("    ", 1, true) then dq_row = it break end
    end
    eq(dq_row ~= nil, true, "cx-screens: episodes indented under pericopes")
    QC.showFigure(cxb, musa.id)
    eq(nav_t, "Moses", "cx-screens: figure entity screen")
    eq(nav_i[1].text:find("About", 1, true) ~= nil, true,
        "cx-screens: About row first")
    eq(nav_o and nav_o.multiline, true, "cx-screens: entity rows two-line")
    QC.showUnit(cxb, dq.id)
    eq(nav_t == dq.title, true, "cx-screens: unit screen titled")
    eq(nav_i[1].text, "Read this passage",
        "cx-screens: read FIRST (D-R3-6)")
    eq(nav_i[2].text, "Go to this passage in the book",
        "cx-screens: position row second")
    local n_ayah_rows = 0
    for _i, it in ipairs(nav_i) do
        if it.text:find("^Surah18 18:") then n_ayah_rows = n_ayah_rows + 1 end
    end
    eq(n_ayah_rows, 20, "cx-screens: DQ span ayah rows 18:83-102")
    QC.showStoryContext(cxb, 18, 86)
    eq(nav_t:find("Narrative context", 1, true) ~= nil, true,
        "cx-screens: story-context list screen")
    eq(#nav_i, 2, "cx-screens: both nested units listed (D-R3-12 no sibling loss)")

    -- ND-17 entry-context promotion (owner 2026-07-26): a cross-surah
    -- cycle entered from the surah-18 path pins its surah-18 units on
    -- top under a bold inert header; ordering not filtering
    local promo_story, promo_in18, promo_total
    for _i, st in ipairs(QC.stories(cconn)) do
        local n18, other = 0, false
        local st_units = QC.unitsForStory(cconn, st.story)
        for _j, u2 in ipairs(st_units) do
            if QC.keyToSA(u2.from_ayah_key) == 18 then n18 = n18 + 1
            else other = true end
        end
        if n18 > 0 and other then
            promo_story, promo_in18, promo_total = st.story, n18, #st_units
            break
        end
    end
    eq(promo_story ~= nil, true, "promo-cx: a cross-surah cycle touches surah 18")
    QC.showStory(cxb, promo_story)
    eq(#nav_i, promo_total, "promo-cx: no entry context, no header")
    QC.showStory(cxb, promo_story, { entry_surah = 18 })
    eq(#nav_i, promo_total + 1, "promo-cx: ordering not filtering (units + header)")
    eq(nav_i[1].text, "In Surah18 (" .. promo_in18 .. ")",
        "promo-cx: header names entry surah + count")
    eq(nav_i[1].bold, true, "promo-cx: header bold")
    eq(nav_i[1].select_enabled, false, "promo-cx: header inert")
    eq(nav_i[1].callback, nil, "promo-cx: header has no callback")
    for k = 2, promo_in18 + 1 do
        eq(nav_i[k].mandatory:find("^18:") ~= nil, true,
            "promo-cx: pinned rows carry surah-18 spans")
    end
    eq(nav_i[promo_in18 + 1].separator, true,
        "promo-cx: separator closes the pinned block")
    eq(nav_i[promo_in18 + 2].mandatory:find("^18:"), nil,
        "promo-cx: full list resumes after the pin")
    -- threading: hub Narratives list -> unit -> up-arrow arrives promoted
    QC.showStoriesInSurah(cxb, 18)
    nav_i[1].callback()
    local up_row
    for _i, it in ipairs(nav_i) do
        if it.text:find("\226\134\145", 1, true) then up_row = it break end
    end
    eq(up_row ~= nil, true, "promo-cx: unit screen keeps its up-to-cycle row")
    up_row.callback()
    eq(nav_i[1].bold and nav_i[1].text:find("^In Surah18 %(") ~= nil, true,
        "promo-cx: hub narrative path arrives promoted at the cycle")
    -- figures: Joseph from the surah-12 list; his mention list pins 12
    QC.showFiguresInSurah(cxb, 12)
    nav_i[1].callback()
    eq(nav_t, "Joseph", "promo-cx: figure screen reached from the hub list")
    local ment_row
    for _i, it in ipairs(nav_i) do
        if it.text == "Mentioned in ayahs" then ment_row = it break end
    end
    eq(ment_row ~= nil, true, "promo-cx: mentions row present")
    ment_row.callback()
    eq(nav_i[1].bold and nav_i[1].text:find("^In Surah12 %(") ~= nil, true,
        "promo-cx: mention list pins the entry surah")
    eq(nav_i[#nav_i].text:find("^Surah12 "), nil,
        "promo-cx: cross-surah mentions kept below (ordering not filtering)")

    -- Similar surface union (qul wording + semantic sections): 2:255
    -- with the REAL qul db when staged, else semantic-only
    local sim_items, sim_title
    local simb = {
        quran = { path = DATA_DIR, settings = {
                readSetting = function(_, _k, d) return d end },
            surahName = function(_, s2) return "Surah" .. s2 end },
        navigateForward = function(_, t2, i2, _f2, _o2)
            sim_title, sim_items = t2, i2
        end,
        connectionsModule = function() return QC end,
    }
    QQ._conn = nil
    QQ._db_path = nil
    QQ.showSimilar(simb, 2, 255)
    eq(sim_title:find("Similar ayahs", 1, true) ~= nil, true,
        "cx-similar: one Similar surface")
    local n_meaning = 0
    for _i, it in ipairs(sim_items) do
        if it.mandatory and tostring(it.mandatory):find("meaning", 1, true) then
            n_meaning = n_meaning + 1
        end
    end
    eq(n_meaning >= 10, true,
        "cx-similar: semantic rows labeled 'meaning' (strict floor = 10 strong)")
else
    harness.skip("cx-db tests (staged extract or sqlite binding unavailable)")
end
end

-- quran_masaq (DA-7 batch 2, NC isolated pack): pure helpers + real-DB
-- round trip against the staged extract (do-block: 200-local limit).
do
local QMQ = dofile(PLUGIN_DIR .. "/quran_masaq.lua")
local aw = QMQ.assembleWords({
    { word_id = 1001001, morph_type = "Prefix", form = "ب",
      syntactic_role = "PREP", gloss = "g1" },
    { word_id = 1001001, morph_type = "Stem", form = "اسم",
      syntactic_role = "PREP_OBJ" },
    { word_id = 1001002, morph_type = "Other_i3rab",
      syntactic_role = "SUBJ" },
})
eq(#aw, 2, "masaq: assembleWords groups by word")
eq(aw[1].surface, "باسم", "masaq: surface concatenates segment forms")
eq(aw[1].role, "PREP_OBJ", "masaq: stem role wins over prefix role")
eq(aw[1].gloss, "g1", "masaq: gloss carried")
eq(aw[2].has_implied, true, "masaq: implied rows flagged, not concatenated")
eq(aw[2].surface, "", "masaq: implied-only word has no surface")
local rw = QMQ.renderWord({
    { morph_type = "Stem", form = "اسم", morph_tag = "NOUN",
      syntactic_role = "PREP_OBJ", case_mood = "GENITIVE", gloss = "name" },
    { morph_type = "Other_i3rab", syntactic_role = "SUBJ" },
}, { role = { PREP_OBJ = { ar = "مجرور", en = "Prep object" },
              SUBJ = { ar = "مبتدأ", en = "Subject" } },
    case_mood = { GENITIVE = { ar = "مجرور", en = "Genitive" } } }, "اسم")
eq(rw:find("implied", 1, true) ~= nil, true, "masaq: implied segment labeled")
eq(rw:find("مبتدأ", 1, true) ~= nil, true, "masaq: legend Arabic rendered")
eq(rw:find("CC BY-NC", 1, true) ~= nil, true,
    "masaq: NC attribution line carried on every word view")

-- ND-3 vocalized-surface helpers (pure): MASAQ's own forms are
-- harakat-free; display overlays the real KFGQPC surface
local sw = QMQ.splitAyahWords("\219\158 \216\165\217\144\217\134 xx")
eq(#sw, 1, "masaq-voc: ۞ and non-Arabic tokens dropped from the split")
eq(sw[1], "\216\165\217\144\217\134", "masaq-voc: word tokens kept verbatim")
local vw = {
    { word_id = 1001001, surface = "باسم" },
    { word_id = 1001002, surface = "الله", word_id_end = 1001003 },
    { word_id = 1001004, surface = "bare" },
}
QMQ.applyVocalized(vw, { [1001001] = "بِسۡمِ",
    [1001002] = "V2", [1001003] = "V3" })
eq(vw[1].surface, "بِسۡمِ", "masaq-voc: vocalized overlay wins")
eq(vw[2].surface, "V2 V3", "masaq-voc: merged span joins covered members")
eq(vw[3].surface, "bare", "masaq-voc: uncovered word keeps the fallback")
local vw2 = { { word_id = 1, surface = "ab", word_id_end = 2 } }
QMQ.applyVocalized(vw2, { [1] = "A" })   -- member 2 uncovered
eq(vw2[1].surface, "ab", "masaq-voc: half-covered span keeps the fallback")
eq(QMQ.lastWordPos({ { word_id = 1001001 },
    { word_id = 1001002, word_id_end = 1001005 } }), 5,
    "masaq-voc: alignment guard = last MASAQ word position (span end counts)")

local mq_db = DATA_ROOT .. "/data/masaq-v1.sqlite"
local have_mq = io.open(mq_db)
if have_mq then have_mq:close() end
local morph_db = DATA_ROOT .. "/data/morphology-v1.sqlite"
local have_morph = io.open(morph_db)
if have_morph then have_morph:close() end
if have_mq and sq3_ok then
    fake_fs = { [DATA_DIR] = "directory", [mq_db] = "file" }
    if have_morph then fake_fs[morph_db] = "file" end
    eq(QMQ.findDb({ path = DATA_DIR }), mq_db, "masaq-db: findDb via plugin dir")
    local mconn, merr = QMQ.openPath(mq_db)
    eq(mconn ~= nil, true, "masaq-db: opens with schema check (" .. tostring(merr) .. ")")
    local t111 = QMQ.tokensForWord(mconn, 1001001)
    eq(#t111, 2, "masaq-db: 1:1:1 has prefix + stem")
    eq(t111[1].form .. "/" .. t111[2].form, "ب/اسم", "masaq-db: canary forms")
    eq(t111[2].syntactic_role, "PREP_OBJ", "masaq-db: canary role")
    eq(t111[2].case_mood, "GENITIVE", "masaq-db: canary case")
    local span = QMQ.tokensForWord(mconn, 2144016)
    eq(#span, 3, "masaq-db: merged unit وحيثما reachable from its END word")
    eq(span[2].form, "حيث", "masaq-db: span segments in order")
    local a11 = QMQ.tokensForAyah(mconn, 1, 1)
    eq(#a11, 8, "masaq-db: 1:1 token rows")
    eq(#QMQ.assembleWords(a11), 4, "masaq-db: 1:1 = 4 words")
    eq(#QMQ.assembleWords(QMQ.tokensForAyah(mconn, 2, 255)), 50,
        "masaq-db: ayat al-kursi = 50 words")
    local lg = QMQ.legend(mconn)
    eq(lg.role and lg.role.SUBJ and lg.role.SUBJ.ar, "مبتدأ",
        "masaq-db: 73-role legend resolves (SUBJ)")
    eq(lg.case_marker ~= nil, true, "masaq-db: case-marker legend present")
    -- browse parity (owner 2026-07-18): surah→ayah coverage queries
    local cov = QMQ.ayahsCovered(mconn, 1)
    eq(#cov, 7, "masaq-browse: Fatihah covers 7 ayahs")
    eq(cov[1].ayah, 1, "masaq-browse: ayah order")
    eq(cov[1].n_words, 4, "masaq-browse: 1:1 word count")
    local swc = QMQ.surahWordCounts(mconn)
    eq(swc[1], 29, "masaq-browse: Fatihah distinct-word total")
    eq(swc[114] ~= nil, true, "masaq-browse: coverage reaches surah 114")

    -- screen: word list for an ayah (rows = pos. surface · gloss;
    -- surfaces VOCALIZED from morphology when installed, ND-3)
    local mnav_t, mnav_i, mnav_o
    local mqb = {
        quran = { path = DATA_DIR,
            surahName = function(_, s2) return "Surah" .. s2 end },
        navigateForward = function(_, t2, i2, _f2, o2)
            mnav_t, mnav_i, mnav_o = t2, i2, o2
        end,
    }
    QMQ.showAyah(mqb, 1, 1)
    eq(mnav_t:find("Word grammar", 1, true) ~= nil, true,
        "masaq-screens: ayah word list titled")
    eq(#mnav_i, 4, "masaq-screens: one row per word")
    eq(mnav_i[1].text:find("^1%. ") ~= nil, true,
        "masaq-screens: rows numbered by word position")
    eq(mnav_o and mnav_o.multiline, true, "masaq-screens: two-line rows")
    eq(type(mnav_i[1].mandatory), "string",
        "masaq-screens: role in the count column")
    if have_morph then
        -- بِسۡمِ carries kasra (D9 90); the bare MASAQ concatenation has none
        eq(mnav_i[1].text:find("\217\144") ~= nil, true,
            "masaq-screens: rows vocalized via morphology form_text (ND-3)")
    else
        harness.skip("masaq-screens: the vocalized rows (morphology extract not staged)")
    end
    QMQ.showSurah(mqb, 1)
    eq(#mnav_i, 7, "masaq-screens: surah screen lists covered ayahs")
    eq(mnav_i[1].text, "1:1", "masaq-screens: ayah rows keyed S:A")
    eq(mnav_i[1].mandatory, "4", "masaq-screens: word count column")
    QMQ.showBrowse(mqb)
    eq(#mnav_i, 114, "masaq-screens: browse lists all surahs")
    eq(mnav_i[1].text, "1. Surah1", "masaq-screens: browse row label")
    eq(mnav_i[1].mandatory, "29", "masaq-screens: browse word-count column")

    -- M1 (R4 build ④): openWord — the popup button's browserless entry
    -- (straight to the Reader; back_label nil = the "← Book" close)
    local mspec
    local mq_quran = {
        path = DATA_DIR,
        _readerModule = function()
            return { show = function(spec) mspec = spec end }
        end,
    }
    QMQ.openWord(mq_quran, 1001004)
    eq(mspec ~= nil and mspec.kind, "masaq", "masaq-open: Reader kind")
    eq(mspec.title:find("\194\183 1:1", 1, true) ~= nil, true,
        "masaq-open: title carries the locus (dot join, no em dash)")
    eq(mspec.back_label, nil, "masaq-open: plain close (no browser beneath)")
    eq(mspec.text:find("MASAQ", 1, true) ~= nil, true,
        "masaq-open: NC attribution carried")
    QMQ.openWord(mq_quran, 2144016)
    eq(mspec.title:find("\194\183 2:144", 1, true) ~= nil, true,
        "masaq-open: span-covered word_id resolves")
    eq(mspec.title:find("حيث", 1, true) ~= nil, true,
        "masaq-open: merged-unit surface recovered from grouped tokens")
else
    harness.skip("masaq-db tests (staged extract or sqlite binding unavailable)")
end
end

-- quran_norm: Python↔Lua parity on the shared norm() contract. The fixture
-- is REGENERATED by the build of the text package on
-- every run: a parity failure here means the two implementations
-- drifted (fix the code or bump norm_version on both sides, never the
-- fixture by hand).
local QN = dofile(PLUGIN_DIR .. "/quran_norm.lua")
eq(QN.NORM_VERSION, 1, "norm: contract version")
eq(QN.norm("\216\163\216\165\216\162\217\177"), "\216\167\216\167\216\167\216\167",
    "norm: alef variants fold")
eq(QN.norm("  ABC-123,  x  "), "abc x", "norm: ascii lower/punct/digits/ws")
eq(QN.norm(nil), "", "norm: nil-safe")
local fixture_ok, fixture = pcall(dofile, HARNESS_DIR .. "/norm_fixture.lua")
eq(fixture_ok and #fixture >= 15, true, "norm: fixture present")
if fixture_ok then
    for fi, f in ipairs(fixture) do
        eq(QN.norm(f.raw), f.norm, "norm: fixture parity #" .. fi)
    end
end

-- quran_text: real-DB round trip against the staged text package (skipped
-- when the extract copy or sqlite binding isn't available here)
local text_db = DATA_ROOT .. "/data/text-v1.sqlite"
local have_text = io.open(text_db)
if have_text then have_text:close() end
if have_text and sq3_ok then
    local SQ3 = require("lua-ljsqlite3/init")
    local tconn = SQ3.open(text_db, "ro")
    eq(tostring(tconn:rowexec("SELECT value FROM meta WHERE key='schema_version'")),
        "1", "text-db: schema_version gate")
    eq(tostring(tconn:rowexec("SELECT value FROM meta WHERE key='norm_version'")),
        tostring(QN.NORM_VERSION), "text-db: norm_version matches quran_norm.lua")
    eq(tonumber(tconn:rowexec("SELECT count(*) FROM ayah WHERE riwayah='hafs'")),
        6236, "text-db: hafs ayah count")
    eq(tonumber(tconn:rowexec("SELECT count(*) FROM ayah WHERE riwayah='warsh'")),
        6214, "text-db: warsh ayah count")
    -- 7 English translations since the 2026-07-18 multi-translation
    -- build (tools/build_text_translations.py): 7 × 6236
    eq(tonumber(tconn:rowexec("SELECT count(*) FROM translation")),
        43652, "text-db: translation count (7 × 6236)")
    eq(tonumber(tconn:rowexec("SELECT count(*) FROM trans_meta")),
        7, "text-db: trans_meta roster")
    eq(tonumber(tconn:rowexec(
        "SELECT count(*) FROM translation WHERE trans_id='en-sahih'")),
        6236, "text-db: en-sahih intact")
    eq(tonumber(tconn:rowexec("SELECT max(page) FROM ayah")), 604,
        "text-db: page grid intact")
    local w11 = tconn:rowexec(
        "SELECT text FROM ayah WHERE riwayah='warsh' AND surah=1 AND ayah=1")
    eq(QN.norm(w11):find("\216\167\217\132\216\173\217\133\216\175", 1, true) ~= nil,
        true, "text-db: warsh 1:1 opens with al-hamd (native numbering)")
    -- FTS roundtrips, query normalized exactly as the plugin will
    -- (normalized text can contain no quotes — safe to inline)
    local aq = QN.norm("\216\168\217\144\216\179\219\161\217\133\217\144 "
        .. "\217\177\217\132\217\132\217\142\217\135\217\144")  -- بِسۡمِ ٱللَّهِ
    local nhit = tonumber(tconn:rowexec(
        "SELECT count(*) FROM ayah_fts WHERE ayah_fts MATCH '\"" .. aq
        .. "\"' AND surah=1 AND ayah=1"))
    eq(nhit, 1, "text-db: arabic FTS roundtrip via quran_norm")
    local ehit = tonumber(tconn:rowexec(
        "SELECT count(*) FROM trans_fts WHERE trans_fts MATCH "
        .. "'\"entirely merciful\"' AND surah=1 AND ayah=1"))
    eq(ehit, 1, "text-db: english FTS roundtrip")
    tconn:close()

    -- ND-28: the multi-db roster merge against a live aux fixture
    -- (created here) and, when the ebook repo has built them, a real
    -- per-translation package
    local aux_path = harness.tmp("nd28.sqlite")
    local ac = SQ3.open(aux_path)
    ac:exec([[
        CREATE TABLE translation (trans_id TEXT, surah INT, ayah INT, text TEXT);
        CREATE TABLE trans_meta (trans_id TEXT, name TEXT, lang TEXT, source TEXT);
        CREATE TABLE meta (key TEXT, value TEXT);
        CREATE VIRTUAL TABLE trans_fts USING fts5(
          text_norm, trans_id UNINDEXED, surah UNINDEXED, ayah UNINDEXED);
        INSERT INTO translation VALUES
          ('zz-qultest', 1, 6, 'zanzibar aux row'),
          ('en-sahih', 1, 6, 'DUPLICATE MUST LOSE');
        INSERT INTO trans_meta VALUES
          ('zz-qultest', 'Test Package', 'zz', 'test'),
          ('en-sahih', 'Duplicate Sahih', 'en', 'test');
        INSERT INTO meta VALUES ('schema_version', '1');
        INSERT INTO trans_fts VALUES ('zanzibar aux row', 'zz-qultest', 1, 6);
    ]])
    ac:close()
    local QTX = dofile(PLUGIN_DIR .. "/quran_text.lua")
    local bconn = QTX.openPath(text_db)
    eq(bconn ~= nil, true, "nd28-db: base package opened")
    QTX.findTranslationDbs = function() return { aux_path } end
    local mq28 = {}
    local by_id = {}
    for _i, t in ipairs(QTX.translationsAll(mq28, bconn, 1, 6)) do
        by_id[t.trans_id] = t.text
    end
    eq(by_id["zz-qultest"], "zanzibar aux row",
        "nd28-db: aux translation merged into the ayah roster")
    eq(by_id["en-sahih"] ~= "DUPLICATE MUST LOSE", true,
        "nd28-db: base wins the trans_id collision")
    eq(#QTX.allTranslationsMerged(mq28, bconn), 8,
        "nd28-db: settings roster = 7 base + 1 aux, duplicate collapsed")
    local en28 = QTX.enabledTranslations(mq28, bconn, 1, 6)
    eq(en28[1].trans_id, "en-sahih",
        "nd28-db: default order still leads with Saheeh")
    -- 8 less the English Al-Mukhtasar, off by default since 2026-12-11
    local zz_in = false
    for _i, t in ipairs(en28) do
        if t.trans_id == "zz-qultest" then zz_in = true end
    end
    eq(#en28 == 7 and zz_in, true, "nd28-db: enabled roster spans installed packages")
    local zzhit = false
    for _i, h in ipairs(QTX.searchTranslationAll(mq28, bconn, "zanzibar", 20)) do
        if h.trans_id == "zz-qultest" then zzhit = true end
    end
    eq(zzhit, true, "nd28-db: translation search spans installed packages")
    -- a package failing the schema gate is skipped, never fatal
    local bad_path = harness.tmp("nd28bad.sqlite")
    local bc = SQ3.open(bad_path)
    bc:exec("CREATE TABLE meta (key TEXT, value TEXT);"
        .. "INSERT INTO meta VALUES ('schema_version', '99');")
    bc:close()
    QTX.findTranslationDbs = function() return { bad_path } end
    eq(#QTX.auxConns(mq28), 0, "nd28-db: schema-gated package skipped")

    local pkg_db = DATA_ROOT
        .. "/output/text_data/translations/text_en_sahih-v1.sqlite"
    local have_pkg = io.open(pkg_db)
    if have_pkg then have_pkg:close() end
    if have_pkg then
        QTX.findTranslationDbs = function() return { pkg_db } end
        local pconn = QTX.auxConns(mq28)[1]
        eq(pconn ~= nil, true, "nd28-pkg: built package passes the gate")
        eq(tostring(pconn:rowexec(
            "SELECT value FROM meta WHERE key='extract'")),
            "quran_text_translation", "nd28-pkg: extract identity")
        eq(tonumber(pconn:rowexec("SELECT count(*) FROM translation")),
            6236, "nd28-pkg: full ayah coverage")
        local pt = tostring(pconn:rowexec(
            "SELECT text FROM translation WHERE surah=1 AND ayah=6"))
        local bt = tostring(bconn:rowexec("SELECT text FROM translation"
            .. " WHERE trans_id='en-sahih' AND surah=1 AND ayah=6"))
        eq(pt, bt, "nd28-pkg: 1:6 byte-parity with the monolithic en-sahih")
        eq(#QTX.allTranslationsMerged(mq28, bconn), 7,
            "nd28-pkg: duplicate package collapses in the live roster")
    else
        harness.skip("nd28-pkg tests (no built package in the ebook repo)")
    end
    QTX.invalidate()
    os.remove(aux_path)
    os.remove(bad_path)
else
    harness.skip("text-db tests (staged extract or sqlite binding unavailable)")
end

-- 2026-12-11 (plugin-delivery-safe): an update while a package is in use,
-- with KOReader's own archive library and real sqlite files: zips made
-- here as the packages are (their files under "<name>/"), unpacked by the
-- plugin's own unpacking (as on a KOReader without Device:unpackArchive),
-- the package files opened by sqlite through the modules. Skipped without
-- KOReader's libraries (the runner's LuaJIT has none); the same with
-- stand-ins runs everywhere (the block after DA-6's). The zips are not
-- made with the library's own writer: it gives each file the mode 644
-- read as a decimal number (no octal numbers in Lua), and the unpacked
-- file cannot be read.
do
    local lib
    for _i, name in ipairs({ "/libs/libarchive.13.dylib", "/libs/libarchive.so.13" }) do
        if not lib and exists(KO_DIR .. name) then lib = KO_DIR .. name end
    end
    local keep_arch = package.loaded["ffi/archiver"]
    local Arc
    if lib and sq3_ok then
        local keep_loadlib = ffi.loadlib
        ffi.loadlib = function(name, ...)
            if name == "archive" then return ffi.load(lib) end
            return keep_loadlib(name, ...)
        end
        package.loaded["ffi/archiver"] = nil
        local okA, A = pcall(require, "ffi/archiver")
        ffi.loadlib = keep_loadlib
        Arc = okA and type(A) == "table" and A.Reader and A or nil
        -- held for the whole run: the library must stay loaded until the
        -- last of its objects is collected
        harness.archiver = Arc
        if not Arc then
            harness.skip("delivery-real: KOReader's archive library did not load (" .. tostring(A) .. ")")
        end
    else
        harness.skip("delivery-real: an update in use with real files (KOReader's archive library or sqlite missing)")
    end
    if Arc then
        local T = harness.tmp("delivery-real")
        os.execute("rm -rf '" .. T .. "'; mkdir -p '" .. T .. "'")
        local SQ3 = require("lua-ljsqlite3/init")
        local bit = require("bit")
        local DATA_KEY = "quran.koplugin/quran_data"
        local keep = { data = package.loaded[DATA_KEY], dev = package.loaded["device"],
            lfs_l = package.loaded["libs/libkoreader-lfs"], lfs_p = package.preload["libs/libkoreader-lfs"],
            ds = package.loaded["datastorage"] }
        package.loaded[DATA_KEY] = nil       -- a data layer of this block's own
        package.loaded["ffi/archiver"] = Arc
        package.loaded["device"] = { screen = {} }
        package.loaded["libs/libkoreader-lfs"] = harness.real_lfs
        package.preload["libs/libkoreader-lfs"] = function() return harness.real_lfs end
        package.loaded["datastorage"] = { getDataDir = function() return T end,
            getSettingsDir = function() return T .. "/settings" end }
        local QAX = dofile(PLUGIN_DIR .. "/quran_assets.lua")
        -- a package file: the schema, and `rows` rows; its bytes
        local function db(name, rows)
            local path = T .. "/" .. name
            local c = SQ3.open(path)
            c:exec("CREATE TABLE meta (key TEXT, value TEXT); INSERT INTO meta VALUES ('schema_version', '1');"
                .. " CREATE TABLE item (n INTEGER);")
            for i = 1, rows do c:exec("INSERT INTO item VALUES (" .. i .. ");") end
            c:close()
            local f = io.open(path, "rb")
            local bytes = f:read("*a")
            f:close()
            os.remove(path)
            return bytes
        end
        -- a package as the channel has it: a zip (stored, mode 0644), its
        -- one file under "<name>/"
        local function le(v, n)
            local b = {}
            for i = 0, n - 1 do b[#b + 1] = string.char(bit.band(bit.rshift(v, 8 * i), 0xFF)) end
            return table.concat(b)
        end
        local function crc32(s)
            local c = 0xFFFFFFFF
            for i = 1, #s do
                c = bit.bxor(c, s:byte(i))
                for _k = 1, 8 do
                    c = bit.band(c, 1) ~= 0 and bit.bxor(bit.rshift(c, 1), 0xEDB88320) or bit.rshift(c, 1)
                end
            end
            return bit.bxor(c, 0xFFFFFFFF)
        end
        local function pkg(name, file, bytes)
            local path, crc = name .. "/" .. file, crc32(bytes)
            local sizes = le(crc, 4) .. le(#bytes, 4) .. le(#bytes, 4) .. le(#path, 2)
            local head = le(0x04034b50, 4) .. le(20, 2) .. le(0, 4) .. le(0, 2) .. le(0x21, 2) .. sizes
                .. le(0, 2) .. path
            local central = le(0x02014b50, 4) .. le(0x0314, 2) .. le(20, 2) .. le(0, 4) .. le(0, 2)
                .. le(0x21, 2) .. sizes .. le(0, 6) .. le(0, 2) .. le(0x81A40000, 4) .. le(0, 4) .. path
            local f = io.open(T .. "/" .. name .. ".zip", "wb")
            f:write(head, bytes, central, le(0x06054b50, 4), le(0, 4), le(1, 2), le(1, 2),
                le(#central, 4), le(#head + #bytes, 4), le(0, 2))
            f:close()
            return { name = name, version = tostring(#bytes), filename = name .. ".zip",
                files = { { name = file, size = #bytes } } }
        end
        local function from(e)     -- the download: the zip moved into place
            return function(_entry, dest)
                if os.rename(T .. "/" .. e.filename, dest) then return true end
                return nil, "not there"
            end
        end
        local function rows(conn)
            local stmt = conn:prepare("SELECT count(*) FROM item")
            local r = stmt:step()
            stmt:close()
            return r and tonumber(r[1])
        end
        local function why(err) return err and (" (" .. tostring(err) .. ")") or "" end
        local Q, qx = T .. "/data/quran", { path = T .. "/plugin" }
        if type(QAX.installPackage) ~= "function" then
            harness.fail("delivery-real: a package goes in through one routine (M.installPackage)")
        else
            local QCX = dofile(PLUGIN_DIR .. "/quran_connections.lua")
            local e1 = pkg("quran_connections", "connections-v1.sqlite", db("c1.sqlite", 1))
            local ok, err = QAX.installPackage("data", e1, Q, from(e1))
            eq(ok, true, "delivery-real: a package zip goes in" .. why(err))
            local c1 = QCX.ensureDb(qx)
            eq(c1 and rows(c1), 1, "delivery-real: the connections module reads it (1 row)")
            local e2 = pkg("quran_connections", "connections-v1.sqlite", db("c2.sqlite", 2))
            ok, err = QAX.installPackage("data", e2, Q, from(e2))
            local c2 = QCX.ensureDb(qx)
            eq(ok and c2 and rows(c2), 2,
                "delivery-real: updated in use, under the same name: the module reads the new one, no restart"
                    .. why(err))
            eq(c1 and (pcall(rows, c1)), false, "delivery-real: the connection to the old file is closed")
            local f = io.open(T .. "/broken.zip", "wb")
            f:write("not an archive")
            f:close()
            ok, err = QAX.installPackage("data", { name = "quran_connections", version = "9",
                filename = "broken.zip", files = e2.files }, Q, from({ filename = "broken.zip" }))
            eq(ok == nil and tostring(err):find("Extracting the archive failed", 1, true) ~= nil, true,
                "delivery-real: what the library cannot unpack is refused")
            local c3 = QCX.ensureDb(qx)
            eq(c3 and rows(c3), 2, "delivery-real: and the installed package stays as it was")
            local QMX = dofile(PLUGIN_DIR .. "/quran_masaq.lua")
            eq(QMX.morphConn(qx), nil, "delivery-real: without the morphology package the MASAQ view goes without it")
            local e3 = pkg("quran_morphology", "morphology-v1.sqlite", db("m.sqlite", 3))
            ok, err = QAX.installPackage("data", e3, Q, from(e3))
            local mc = QMX.morphConn(qx)
            eq(ok and mc and rows(mc), 3, "delivery-real: installed, it is found with no restart" .. why(err))
            dofile(PLUGIN_DIR .. "/quran_data.lua").changed()      -- closes what this block opened
        end
        package.loaded[DATA_KEY], package.loaded["device"] = keep.data, keep.dev
        package.loaded["libs/libkoreader-lfs"] = keep.lfs_l
        package.preload["libs/libkoreader-lfs"] = keep.lfs_p
        package.loaded["datastorage"] = keep.ds
        os.execute("rm -rf '" .. T .. "'")
    end
    package.loaded["ffi/archiver"] = keep_arch
end

-- quran_reader: pure helpers (shared Reader surface, design D2)
package.preload["ui/widget/textviewer"] = function()
    return { new = function(_, spec)
        -- in-place updates call viewer:init(true) + read frame.dimen
        spec.init = function() end
        spec.frame = { dimen = {} }
        return spec
    end }
end
package.loaded["ui/widget/textviewer"] = nil
package.preload["ui/trapper"] = function()
    return { wrap = function(_, fn) return fn() end }
end
package.loaded["ui/trapper"] = nil
local QRD = dofile(PLUGIN_DIR .. "/quran_reader.lua")
local C114 = { [1] = 7, [2] = 286, [113] = 5, [114] = 6 }
local ss, aa = QRD.stepAyah(C114, 1, 7, 1)
eq(ss .. ":" .. aa, "2:1", "reader: stepAyah surah rollover forward")
ss, aa = QRD.stepAyah(C114, 2, 1, -1)
eq(ss .. ":" .. aa, "1:7", "reader: stepAyah surah rollover backward")
eq(QRD.stepAyah(C114, 114, 6, 1), nil, "reader: stepAyah end of mushaf")
eq(QRD.stepAyah(C114, 1, 1, -1), nil, "reader: stepAyah start of mushaf")
ss, aa = QRD.tafsirNavTarget(C114, 2, 5, 2, 2, 7, 1)
eq(ss .. ":" .. aa, "2:8", "reader: tafsir nav skips group forward")
ss, aa = QRD.tafsirNavTarget(C114, 2, 5, 2, 2, 7, -1)
eq(ss .. ":" .. aa, "2:1", "reader: tafsir nav skips group backward")
ss, aa = QRD.tafsirNavTarget(C114, 2, 5, nil, nil, nil, 1)
eq(ss .. ":" .. aa, "2:6", "reader: tafsir nav plain step without range")
eq(QRD.parseRange("x<!-- range:2:2-7 -->y"), 2, "reader: parseRange surah")
local _rs, _r1, _r2 = QRD.parseRange("x<!-- range:2:2-7 -->y")
eq(_r1 .. "-" .. _r2, "2-7", "reader: parseRange bounds")
eq(QRD.parseRange("no comment"), nil, "reader: parseRange absent")
local body = QRD.renderAyahText({ "1:1", "Juz 1" }, "ARABIC", {
    { name = "Saheeh International", text = "In the name..." },
})
eq(body:sub(1, 3), "\239\191\177", "reader: ayah body PTF-formatted")
eq(body:find("ARABIC", 1, true) ~= nil, true, "reader: ayah body carries text")
eq(body:find("\239\191\178Saheeh International\239\191\179", 1, true) ~= nil,
    true, "reader: translation name bolded")

-- quran_reader: paging direction (Round-2 F3)
eq(QRD.paging_mode, "auto", "paging: default mode auto")
eq(QRD.pagingInverted(), false, "paging: auto without G_reader_settings -> standard")
G_reader_settings = { isTrue = function(_, k) return k == "inverse_reading_order" end }
eq(QRD.pagingInverted(), true, "paging: auto follows inverse_reading_order")
-- F26: "match book" prefers the LIVE ReaderView (per-book sidecar
-- setting) over the global — a book inverted individually must invert
-- even when the global says standard, and vice versa
package.loaded["apps/reader/readerui"] =
    { instance = { view = { inverse_reading_order = false } } }
eq(QRD.pagingInverted(), false,
    "paging: auto follows the BOOK over the global (book standard wins)")
package.loaded["apps/reader/readerui"].instance.view.inverse_reading_order = true
G_reader_settings = nil
eq(QRD.pagingInverted(), true,
    "paging: auto follows the BOOK over the global (book inverted wins)")
package.loaded["apps/reader/readerui"] = nil
G_reader_settings = nil
QRD.paging_mode = "inverted"
eq(QRD.pagingInverted(), true, "paging: forced inverted")
QRD.paging_mode = "standard"
eq(QRD.pagingInverted(), false, "paging: forced standard")
QRD.paging_mode = "auto"
eq(QRD.tapScrollDir(true, false), "up", "paging: left tap = up")
eq(QRD.tapScrollDir(true, true), "down", "paging: left tap inverted = down")
eq(QRD.tapScrollDir(false, false), "down", "paging: right tap = down")
eq(QRD.swipeScrollDir("west", false), "down", "paging: west swipe = forward")
eq(QRD.swipeScrollDir("west", true), "up", "paging: west swipe inverted = back")
eq(QRD.swipeScrollDir("east", false), "up", "paging: east swipe = back")
eq(QRD.swipeScrollDir("north", false), nil, "paging: vertical swipe untouched")

-- One text-layout knob (owner 2026-07-18 part 2: "one setting, it
-- cycles" — auto → rtl → ltr → justified; replaced the D-R3-9
-- direction radio + justify pair)
do
    eq(QRD.text_layout, "auto", "viewset: default layout auto")
    eq(#QRD.LAYOUT_MODES, 4, "viewset: four layout modes in the cycle")
    local v = {}
    QRD.applyViewSettings(v)
    eq(v.auto_para_direction, true, "viewset: auto -> per-paragraph classification")
    eq(v.para_direction_rtl, nil, "viewset: auto leaves no forced direction")
    eq(v.justified, false, "viewset: auto is not justified")
    local saved = 0
    QRD._save_view = function() saved = saved + 1 end
    eq(QRD.cycleTextLayout(), "rtl", "viewset: cycle auto -> rtl")
    QRD.applyViewSettings(v)
    eq(v.auto_para_direction, false, "viewset: forced mode disables auto")
    eq(v.para_direction_rtl, true, "viewset: rtl forces RTL paragraphs")
    eq(QRD.layoutLabel(), "right to left", "viewset: current-mode label")
    eq(QRD.cycleTextLayout(), "ltr", "viewset: cycle rtl -> ltr")
    QRD.applyViewSettings(v)
    eq(v.para_direction_rtl, false, "viewset: ltr forces LTR paragraphs")
    eq(QRD.cycleTextLayout(), "justify", "viewset: cycle ltr -> justify")
    QRD.applyViewSettings(v)
    eq(v.justified, true, "viewset: justify carried to the viewer")
    eq(v.auto_para_direction, true, "viewset: justify keeps auto direction")
    eq(QRD.cycleTextLayout(), "auto", "viewset: cycle wraps back to auto")
    eq(saved, 4, "viewset: every cycle persists via the main.lua hook")
    QRD._save_view = nil
    QRD.setTextLayout("auto")
end

-- D-R2-7b: "follow content" mode — inversion input + text classifier
do
QRD.paging_mode = "content"
eq(QRD.pagingInverted(true), true, "paging: content mode, RTL content inverts")
eq(QRD.pagingInverted(false), false, "paging: content mode, LTR content standard")
eq(QRD.pagingInverted(), false,
    "paging: content mode, no content identity (browser) = standard")
QRD.paging_mode = "auto"
eq(QRD.pagingInverted(true), false, "paging: auto ignores the content argument")
eq(QRD.textDirectionRTL("بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ"), true,
    "content-dir: arabic text classifies RTL")
eq(QRD.textDirectionRTL("Lane: to stand, to rise; قام occurs in this form"),
    false, "content-dir: english-led text with arabic runs classifies LTR")
eq(QRD.textDirectionRTL(""), false, "content-dir: empty text reads LTR")
eq(QRD.textDirectionRTL(nil), false, "content-dir: nil text reads LTR")
eq(#QRD.PAGING_MODES, 4, "paging: four modes exposed for the menus")
eq(QRD.PAGING_MODES[4].value, "content", "paging: content mode listed last")
end

-- wireTouchPaging: swipes route through the scroll handlers (gains the
-- boundary flow) and honor the mode at EVENT time; taps swap halves
-- when inverted
do
local tp_up, tp_down = 0, 0
local tp_viewer = {
    textw = { dimen = {} },
    scroll_text_w = {
        width = 800,
        onScrollUp = function() tp_up = tp_up + 1; return true end,
        onScrollDown = function() tp_down = tp_down + 1; return true end,
        onTapScrollText = function() end,
    },
    onSwipe = function()
        error("stock swipe must not be reached for horizontal swipes")
    end,
}
QRD.wireTouchPaging(tp_viewer)
local ges_w = { direction = "west",
                pos = { x = 700, intersectWith = function() return true end } }
tp_viewer:onSwipe(nil, ges_w)
eq(tp_down, 1, "paging-wire: west swipe scrolls down (forward)")
QRD.paging_mode = "inverted"
tp_viewer:onSwipe(nil, ges_w)
eq(tp_up, 1, "paging-wire: mode change applies to the open viewer (event-time)")
local tp_stw = tp_viewer.scroll_text_w
tp_stw:onTapScrollText(nil, { pos = { x = 10 } })
eq(tp_down, 2, "paging-wire: inverted left tap scrolls down")
QRD.paging_mode = "auto"
tp_stw:onTapScrollText(nil, { pos = { x = 10 } })
eq(tp_up, 2, "paging-wire: standard left tap scrolls up")
end

-- KOReader 2026-07 renamed TextViewer.scroll_text_w → scroll_widget: a
-- viewer exposing only the NEW name still gets the full tap/swipe
-- wiring (page-turn keys died in the browser on newer builds — owner
-- 2026-07-18; koassistant 01a557f idiom)
do
local nw_up, nw_down = 0, 0
local nw_viewer = {
    textw = { dimen = {} },
    scroll_widget = {
        width = 800,
        onScrollUp = function() nw_up = nw_up + 1; return true end,
        onScrollDown = function() nw_down = nw_down + 1; return true end,
        onTapScrollText = function() end,
    },
    onSwipe = function()
        error("stock swipe must not be reached for horizontal swipes")
    end,
}
QRD.wireTouchPaging(nw_viewer)
local nw_ges = { direction = "west",
                 pos = { x = 700, intersectWith = function() return true end } }
nw_viewer:onSwipe(nil, nw_ges)
eq(nw_down, 1, "scroll-shim: swipe wired through the new scroll_widget name")
nw_viewer.scroll_widget:onTapScrollText(nil, { pos = { x = 10 } })
eq(nw_up, 1, "scroll-shim: tap wired through the new scroll_widget name")
end

-- follow-content wiring: classified at wire time, declaration wins,
-- honored at event time; setPagingMode persists via the main.lua hook
do
local cw_up, cw_down = 0, 0
local cw_viewer = {
    text = "قُلْ هُوَ اللَّهُ أَحَدٌ ۝ اللَّهُ الصَّمَدُ",
    textw = { dimen = {} },
    scroll_text_w = {
        width = 800,
        onScrollUp = function() cw_up = cw_up + 1; return true end,
        onScrollDown = function() cw_down = cw_down + 1; return true end,
        onTapScrollText = function() end,
    },
    onSwipe = function()
        error("stock swipe must not be reached for horizontal swipes")
    end,
}
QRD.wireTouchPaging(cw_viewer)
eq(cw_viewer._qr_rtl, true, "content-wire: undeclared arabic content classified RTL")
QRD.paging_mode = "content"
local cw_ges = { direction = "west",
                 pos = { x = 700, intersectWith = function() return true end } }
cw_viewer:onSwipe(nil, cw_ges)
eq(cw_up, 1, "content-wire: west swipe on RTL surface pages back (inverted)")
cw_viewer._qr_content_rtl = false
cw_viewer.text = "the viewer swaps to an english surface in place"
QRD.wireTouchPaging(cw_viewer)
eq(cw_viewer._qr_rtl, false, "content-wire: declared direction beats the classifier")
cw_viewer:onSwipe(nil, cw_ges)
eq(cw_down, 1, "content-wire: west swipe on declared-LTR surface pages forward")
QRD.paging_mode = "auto"

local cw_saved
QRD._save_paging = function(value) cw_saved = value end
QRD.setPagingMode("content")
eq(QRD.paging_mode, "content", "setPagingMode: module state updated")
eq(cw_saved, "content", "setPagingMode: persisted through the settings hook")
QRD._save_paging = nil
QRD.paging_mode = "auto"
end

-- title-bar quick menu (D-R2-7b): radio rows from PAGING_MODES; the
-- TextViewer hamburger wrap keeps the stock view options one row below
do
package.preload["ui/widget/buttondialog"] =
    package.preload["ui/widget/buttondialog"] or function()
        return { new = function(_, spec) return spec end }
    end
package.loaded["ui/widget/buttondialog"] = nil
local pm_dlg = QRD.showPagingMenu(nil)
eq(#pm_dlg.buttons, 4, "paging-menu: one row per mode")
eq(pm_dlg.buttons[1][1].text:find("◉", 1, true), 1,
    "paging-menu: current mode radio-marked")
eq(pm_dlg.buttons[2][1].text:find("◯", 1, true), 1,
    "paging-menu: other modes unmarked")
pm_dlg.buttons[4][1].callback()
eq(QRD.paging_mode, "content", "paging-menu: tapping a row sets the mode")
QRD.paging_mode = "auto"

local pm_orig = 0
local pm_viewer = {
    onShowMenu = function() pm_orig = pm_orig + 1 end,
    text_font_size = 20,
    reinit = function() end,
    justified = false,
    titlebar = { left_button = { image = { dimen = {} } } },
}
QRD.wirePagingMenu(pm_viewer)
eq(pm_viewer._qr_paging_menu, true, "paging-menu: hamburger wrapped")
pm_viewer:onShowMenu()
local vm = _shown
eq(#vm.buttons, 4, "view-menu: stock rows + layout + paging rows")
eq(vm.buttons[1][1].text_func():find("Font size", 1, true), 1,
    "view-menu: stock options first-class (font size leads)")
-- the ONE cycling text-layout row (owner: "one setting, it cycles");
-- each tap advances the mode, applies live, re-shows the menu
eq(vm.buttons[3][1].text_func():find("Text layout", 1, true), 1,
    "view-menu: layout row before paging")
vm.buttons[3][1].callback()
eq(QRD.text_layout, "rtl", "view-menu: tap cycles auto -> rtl")
eq(pm_viewer.para_direction_rtl, true,
    "view-menu: cycle applies to the live viewer")
eq(pm_viewer.auto_para_direction, false,
    "view-menu: forced mode disables auto classification")
local vm2 = _shown
eq(vm2.buttons[3][1].text_func():find("right to left", 1, true) ~= nil,
    true, "view-menu: re-shown menu labels the new mode")
vm2.buttons[3][1].callback()
_shown.buttons[3][1].callback()
eq(QRD.text_layout, "justify", "view-menu: two more taps reach justify")
eq(pm_viewer.justified, true, "view-menu: justify applied like stock")
_shown.buttons[3][1].callback()
eq(QRD.text_layout, "auto", "view-menu: the cycle wraps back to auto")
QRD.setTextLayout("auto")
eq(vm.buttons[4][1].text_func():find("Paging direction", 1, true), 1,
    "view-menu: paging row appended last")
vm.buttons[4][1].callback()
local pd = _shown
eq(#pd.buttons, 4, "view-menu: paging row opens the radio dialog")
pd.buttons[4][1].callback()
eq(QRD.paging_mode, "content", "view-menu: radio row sets the mode")
QRD.paging_mode = "auto"
eq(pm_orig, 0, "view-menu: stock menu untouched on the happy path")
local fb_viewer = { onShowMenu = function() pm_orig = pm_orig + 1 end }
QRD.wirePagingMenu(fb_viewer)
fb_viewer:onShowMenu()
eq(pm_orig, 1,
    "view-menu: missing TextViewer internals fall back to the stock menu")
local pm_bare = {}
QRD.wirePagingMenu(pm_bare)
eq(pm_bare.onShowMenu, nil,
    "paging-menu: no hamburger, no wrap (old KOReader)")
end

-- quran_reader: generic show() wiring (TextViewer stubbed above)
local nav_hits = {}
QRD.show{
    title = "T", text = "B",
    prev = function() nav_hits[#nav_hits + 1] = "prev" end,
    next = function() nav_hits[#nav_hits + 1] = "next" end,
    extra_buttons = { { text = "X", callback = function()
        nav_hits[#nav_hits + 1] = "extra"
    end } },
}
eq(_shown.title, "T", "reader-show: title")
-- ND-8 WITHDRAWN (owner): the Reader surface is FULL SCREEN; the
-- koassistant note meant the grammar stardict staying in the dict
-- popup (the round-2 popup-lock)
eq(_shown.width, 800, "reader-show: full-screen width")
eq(_shown.height, 1200, "reader-show: full-screen height")
local rrow = _shown.buttons_table[1]
eq(#rrow, 4, "reader-show: close + prev/next + extra buttons")
rrow[3].callback()
rrow[2].callback()
eq(QRD._viewer ~= nil, true, "reader-show: nav keeps the viewer live (in-place)")
rrow[4].callback()
eq(table.concat(nav_hits, ","), "next,prev,extra", "reader-show: callbacks wired")
eq(QRD._viewer, nil, "reader-show: plain extra button closes the viewer")

-- a second show while a viewer is live UPDATES it in place
QRD.show{ title = "T1", text = "B1" }
local live_viewer = _shown
local shows_before = _show_count
QRD.show{ title = "T2", text = "B2" }
eq(_shown == live_viewer and _show_count == shows_before, true,
    "reader-show: repeat show reuses the SAME viewer (no reopen)")
eq(live_viewer.title, "T2", "reader-show: in-place update swaps the title")
eq(live_viewer.text, "B2", "reader-show: in-place update swaps the text")
live_viewer.buttons_table[1][1].callback()  -- ← close
eq(QRD._viewer, nil, "reader-show: back releases the in-place handle")

-- page-turn boundary fall-through rides the spec as first-class
-- page_turn_callback_* (newer KOReader's key handlers consult only
-- these); the wireScroll instance hook still consumes the boundary
-- where a scroll widget exists — under either field name
do
local pt_hits = {}
local pt_prev = function() pt_hits[#pt_hits + 1] = "prev" end
local pt_next = function() pt_hits[#pt_hits + 1] = "next" end
QRD.show{ title = "PT", text = "b", kind = "ayah",
    prev = pt_prev, next = pt_next }
eq(_shown.page_turn_callback_prev, pt_prev,
    "reader-show: prev rides first-class (new key handlers)")
eq(_shown.page_turn_callback_next, pt_next,
    "reader-show: next rides first-class (new key handlers)")
_shown.scroll_widget = {
    onScrollUp = function() return nil end,    -- at the top boundary
    onScrollDown = function() return true end, -- mid-scroll
}
QRD.show{ title = "PT2", text = "b2", kind = "ayah",
    prev = pt_prev, next = pt_next }
local pt_sw = _shown.scroll_widget
pt_sw:onScrollUp()
eq(table.concat(pt_hits, ","), "prev",
    "scroll-shim: boundary hook wired under the scroll_widget name")
pt_sw:onScrollDown()
eq(table.concat(pt_hits, ","), "prev",
    "scroll-shim: mid-scroll stays with the widget (no phantom step)")
QRD.show{ title = "PT3", text = "b3", kind = "ayah" }
eq(_shown.page_turn_callback_prev, nil,
    "reader-show: surface without nav clears stale page_turn fields")
_shown.buttons_table[1][1].callback()  -- ← close
end

-- show(): spec.content_rtl declares the surface for follow-content paging
do
QRD.show{ title = "TA", text = "an english translation body", content_rtl = true }
eq(_shown._qr_rtl, true,
    "reader-show: spec.content_rtl overrides the classifier (ayah surface)")
QRD.show{ title = "TB", text = "plain english tafsir text" }
eq(_shown._qr_rtl, false,
    "reader-show: in-place swap without declaration re-classifies")
_shown.buttons_table[1][1].callback()  -- ← close
end

-- ◀ ▶ follow the effective direction (owner 2026-07-16: arabic asbab,
-- "left button is still previous?"): on an inverted surface the LEFT
-- button moves forward — the popup nav-pair convention
do
QRD.paging_mode = "content"
local ib_seq = {}
QRD.show{ title = "TR", text = "x", content_rtl = true,
    prev = function() ib_seq[#ib_seq + 1] = "prev" end,
    next = function() ib_seq[#ib_seq + 1] = "next" end }
local ib_row = _shown.buttons_table[1]
ib_row[2].callback()  -- ◀
ib_row[3].callback()  -- ▶
eq(table.concat(ib_seq, ","), "next,prev",
    "reader-buttons: inverted surface swaps the pair (◀ = forward)")
ib_seq = {}
QRD.show{ title = "TS", text = "english entry", content_rtl = false,
    prev = function() ib_seq[#ib_seq + 1] = "prev" end,
    next = function() ib_seq[#ib_seq + 1] = "next" end }
ib_row = _shown.buttons_table[1]
ib_row[2].callback()
ib_row[3].callback()
eq(table.concat(ib_seq, ","), "prev,next",
    "reader-buttons: LTR surface keeps the standard mapping")
QRD.show{ title = "TE", text = "y", content_rtl = true,
    next = function() end }
ib_row = _shown.buttons_table[1]
eq(ib_row[2].enabled, true,
    "reader-buttons: forward-only inverted surface keeps ◀ live")
eq(ib_row[3].enabled, false,
    "reader-buttons: ▶ disabled when the swapped direction is dead")
QRD.paging_mode = "auto"
_shown.buttons_table[1][1].callback()  -- ← close
end

-- D-R2-8: Reader hop stack — ← walks back through surface-changing
-- hops IN PLACE; same-kind stepping replaces; ✕/close clears
do
QRD.show{ title = "An-Nisa 4:34", text = "t", kind = "ayah" }
local hv = _shown
QRD.show{ title = "Ibn Kathir · An-Nisa 4:34", text = "tf", kind = "dict" }
eq(_shown == hv, true, "hop: tafsir over ayah stays in place")
eq(#QRD._stack, 1, "hop: surface change pushed the ayah view")
eq(_shown.buttons_table[1][1].text:find("An-Nisa 4:34", 1, true) ~= nil,
    true, "hop: back button names the hop target")
QRD.show{ title = "Ibn Kathir · An-Nisa 4:35", text = "tf2", kind = "dict" }
eq(#QRD._stack, 1, "hop: same-kind step replaces (no push)")
_shown.buttons_table[1][1].callback()  -- ← pops
eq(_shown == hv and QRD._viewer ~= nil, true,
    "hop: back pops in place (viewer still live)")
eq(_shown.title, "An-Nisa 4:34", "hop: ayah surface restored")
eq(#QRD._stack, 0, "hop: stack consumed")
eq(_shown.buttons_table[1][1].text:find("Book", 1, true) ~= nil, true,
    "hop: empty stack restores the stack-bottom label (Book default)")
_shown.buttons_table[1][1].callback()  -- ← again
eq(QRD._viewer, nil, "hop: empty-stack back closes (stack bottom)")
QRD.show{ title = "A", text = "1", kind = "ayah" }
QRD.show{ title = "B", text = "2", kind = "dict" }
eq(#QRD._stack, 1, "hop: fresh viewer, hop pushed again")
_shown:onCloseWidget()  -- titlebar ✕ / tap-outside path
eq(#QRD._stack == 0 and QRD._spec == nil, true,
    "hop: closing the viewer outright clears the stack")
-- dict → dict is a HOP (owner 2026-07-17: translation dict → tafsir
-- must return by name); stepping within ONE dict still replaces
QRD.show{ title = "Saheeh · 4:34", text = "s", kind = "dict:Saheeh" }
QRD.show{ title = "Ibn Kathir · 4:34", text = "k", kind = "dict:Kathir" }
eq(#QRD._stack, 1, "hop: cross-dict move pushes")
eq(_shown.buttons_table[1][1].text:find("Saheeh", 1, true) ~= nil, true,
    "hop: back names the previous dict surface")
QRD.show{ title = "Ibn Kathir · 4:35", text = "k2", kind = "dict:Kathir" }
eq(#QRD._stack, 1, "hop: same-dict stepping still replaces")
_shown:onCloseWidget()
end

-- quran_reader.showAyah: real text package round trip
if have_text and sq3_ok then
    fake_fs = { [DATA_DIR] = "directory", [text_db] = "file" }
    local QT = dofile(PLUGIN_DIR .. "/quran_text.lua")
    eq(QT.findDb({ path = DATA_DIR }), text_db, "text-mod: findDb via plugin-dir fallback")
    local tconn2, terr = QT.openPath(text_db)
    eq(tconn2 ~= nil, true, "text-mod: opens with schema gate (" .. tostring(terr) .. ")")
    local a11 = QT.ayah(tconn2, "hafs", 1, 1)
    eq(a11 ~= nil and a11.juz, 1, "text-mod: 1:1 juz meta")
    eq(#QT.translations(tconn2, 1, 1), 7,
        "text-mod: seven shipped translations")
    eq(QT.enabledTranslations(nil, tconn2, 1, 1)[1].trans_id, "en-sahih",
        "text-mod: default roster leads with en-sahih")
    local rquran = {
        path = DATA_DIR,
        surahName = function(_, s) return "Surah" .. s end,
        _hafsCounts = function() return C114 end,
        _textModule = function() return QT end,
        canReaderTafsir = function() return false end,
    }
    eq(QRD.showAyah(rquran, 1, 1), true, "reader-ayah: opens from the package")
    eq(_shown.title, "Surah1 1:1", "reader-ayah: title")
    eq(_shown.text:find("Saheeh International", 1, true) ~= nil, true,
        "reader-ayah: translation present")
    eq(_shown.text:find("In the name", 1, true) ~= nil, true,
        "reader-ayah: translation text present")
    eq(#_shown.buttons_table[1], 3, "reader-ayah: close + prev/next (no tafsir button)")
    eq(_shown.buttons_table[1][2].enabled, false,
        "reader-ayah: dead ◀ disabled at 1:1 (mushaf start)")
    eq(_shown.buttons_table[1][3].enabled, true, "reader-ayah: live ▶ enabled")
    _shown.buttons_table[1][2].callback()  -- dead ◀ must be a no-op
    eq(_shown.title, "Surah1 1:1", "reader-ayah: dead direction does not close/step")
    local ayah_viewer, ayah_shows = _shown, _show_count
    _shown.buttons_table[1][3].callback()  -- ▶
    eq(_shown.title, "Surah1 1:2", "reader-ayah: next steps to 1:2")
    eq(_shown == ayah_viewer and _show_count == ayah_shows, true,
        "reader-ayah: ▶ updates IN PLACE (no close/reopen)")
    eq(_shown.buttons_table[1][2].enabled, true,
        "reader-ayah: ◀ live again at 1:2")
    _shown.buttons_table[1][1].callback()  -- ← close before the next block
    local missing_quran = {
        path = DATA_DIR,
        _textModule = function() return QT end,
    }
    fake_fs = { [DATA_DIR] = "directory" }
    QT._conn, QT._db_path = nil, nil
    eq(QRD.showAyah(missing_quran, 1, 1), false,
        "reader-ayah: false when package missing (caller falls back)")
    fake_fs = { [DATA_DIR] = "directory", [text_db] = "file" }
    QT._conn, QT._db_path = nil, nil

    -- opts.explore: browser bridge + Tafsir forwards the flag onward
    local a_explored, a_tafsir_opts
    rquran.openBrowserAtAyah = function(_, s, a) a_explored = s .. ":" .. a end
    rquran.canReaderTafsir = function() return true end
    rquran.openTafsirReader = function(_, _s, _a, o) a_tafsir_opts = o end
    QRD.showAyah(rquran, 2, 255, { explore = true })
    local arow = _shown.buttons_table[1]
    eq(#arow, 5, "reader-ayah: tafsir + explore buttons with opts.explore")
    eq(arow[5].text, "Explorer", "reader-ayah: bridge labeled Explorer (F31)")
    arow[5].callback()
    eq(a_explored, "2:255", "reader-ayah: bridge opens this ayah's page")
    QRD.showAyah(rquran, 2, 255, { explore = true })
    _shown.buttons_table[1][4].callback()  -- Tafsir
    eq(a_tafsir_opts.explore, true, "reader-ayah: tafsir button forwards explore")
    QRD.showAyah(rquran, 2, 255)
    eq(#_shown.buttons_table[1], 4, "reader-ayah: no bridge without the flag")
    rquran.canReaderTafsir = function() return false end
    _shown.buttons_table[1][1].callback()  -- ← close

    -- D-R2-8 owner-flow repro (2026-07-17 report: tafsir back said
    -- "← Book"): the REAL chain — showAyah → the actual Tafsir button →
    -- openTafsirReader → showTafsir — must name the translation view
    local fq
    fq = {
        path = DATA_DIR,
        surahName = function(_, s) return "Surah" .. s end,
        _hafsCounts = function() return C114 end,
        _textModule = function() return QT end,
        canReaderTafsir = function() return true end,
        _ayahDictKeys = function(_, s, a) return { "K" .. s .. ":" .. a } end,
        _rawDefinition = function() return "tafsir body text" end,
        _htmlToText = function(_, s) return s end,
        openTafsirReader = function(self_q, s, a, o)
            return QRD.showTafsir(self_q, s, a,
                { dict = "TDict", explore = o and o.explore })
        end,
    }
    QRD.showAyah(fq, 2, 255)
    eq(_shown.title, "Surah2 2:255", "hop-flow: translation view open")
    _shown.buttons_table[1][4].callback()  -- the real Tafsir button
    eq(_shown.title:find("TDict", 1, true) ~= nil, true,
        "hop-flow: tafsir opened in place over the translation view")
    eq(_shown.buttons_table[1][1].text, "\226\134\144 2:255",
        "hop-flow: tafsir back button names the translation view by its number (PK-191)")
    eq(QRD._spec and QRD._spec.back_name, "TDict · 2:255",
        "hop-flow: a way back to the tafsir names its dictionary and number, no surah name")
    _shown.buttons_table[1][1].callback()  -- ← back
    eq(_shown.title, "Surah2 2:255", "hop-flow: back returns to translation")
    eq(_shown.buttons_table[1][1].text:find("Book", 1, true) ~= nil, true,
        "hop-flow: translation view back = stack bottom (Book)")
    _shown.buttons_table[1][1].callback()  -- close
else
    harness.skip("reader-ayah tests (staged extract or sqlite binding unavailable)")
end

-- quran_reader: the ayah screen in the plugin's own window (2026-12-11).
-- The window is a stand-in here (KOReader's widgets are not), the page is
-- the real builder's. Checked: the page (a link on each word, the King
-- Fahd face from the one folder, each translation in its direction), ▶ in
-- place, the way to the tafsir's text view and back to a window, the close,
-- the text view when the window or its page cannot be built (and its
-- update in place), the menu, the text size setting, and the two holds.
do (function()
    local made = {}
    local function standIn(fail)
        return {
            new = function(fields)
                if fail then error("no window here") end
                local w = { updates = 0 }
                for k, v in pairs(fields) do w[k] = v end
                function w:update(f, keep)
                    self.updates = self.updates + 1
                    self.kept_place = keep
                    for k, v in pairs(f) do self[k] = v end
                end
                made[#made + 1] = w
                return w
            end,
        }
    end
    local keep_window, keep_faces = QRD._window, QRD._faces_ready
    local keep_ev, keep_time = package.loaded["ui/event"], package.loaded["ui/time"]
    package.loaded["ui/event"] = { new = function(_, name, ...) return { name = name, args = { ... } } end }
    package.loaded["ui/time"] = { s = function(n) return n * 1000000 end }
    QRD._window = standIn(false)
    QRD._faces_ready = { faces = { hafs_v22 = { regular = "UthmanicHafs_V22-297700.ttf" },
        sans = { regular = "NotoSans-Regular-10.ttf" } }, folder = "/data/quran_fonts" }
    local AYAH = {
        ["1:1"] = "بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ",
        ["1:2"] = "ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَٰلَمِينَ",
    }
    local QTF = {
        ensureDb = function() return {} end,
        ayah = function(_c, _r, s, a)
            local t = AYAH[s .. ":" .. a]
            return t and { text = t, juz = 1, page = 1 } or nil
        end,
        enabledTranslations = function(_q, _c, s, a)
            return { { name = "Saheeh International", lang = "en", text = "In the name " .. s .. ":" .. a },
                     { name = "Urdu", lang = "ur", text = "اللہ کے نام سے" } }
        end,
    }
    local saved, looked, events = {}, {}, {}
    local wq = {
        path = PLUGIN_DIR,
        surahName = function(_, s) return "Surah" .. s end,
        _hafsCounts = function() return C114 end,
        _textModule = function() return QTF end,
        canReaderTafsir = function() return true end,
        _ayahDictKeys = function(_, s, a) return { "K" .. s .. ":" .. a } end,
        _rawDefinition = function() return "tafsir body text" end,
        _htmlToText = function(_, s) return s end,
        openTafsirReader = function(self_q, s, a, o)
            return QRD.showTafsir(self_q, s, a, { dict = "TDict", explore = o and o.explore })
        end,
        settings = {
            readSetting = function(_, k) return saved[k] end,
            saveSetting = function(_, k, v) saved[k] = v end,
            flush = function() end,
        },
        lookupQuranWord = function(_, info, done)
            looked[#looked + 1] = info
            looked.done = done
            return true
        end,
        ui = { handleEvent = function(_, ev) events[#events + 1] = ev; return true end },
    }

    eq(QRD.showAyah(wq, 1, 1), true, "window: the ayah screen opens")
    local w1 = _shown
    eq(made[#made] == w1 and QRD._viewer == w1, true, "window: the ayah screen is the plugin's own window")
    eq(w1.title, "Surah1 1:1", "window: its title")
    eq(w1.page.folder, "/data/quran_fonts", "window: the page's faces come from the one folder")
    eq(w1.page.body:find('<a class="w" href="w:1:1:1">بِسۡمِ</a>', 1, true) ~= nil, true,
        "window: each Quran word is a link w:S:A:W")
    eq(w1.page.words["w:1:1:4"] and w1.page.words["w:1:1:4"].text, "ٱلرَّحِيمِ",
        "window: the words keep their text and their place")
    eq(w1.page.body:find('<p class="ayah qh"', 1, true) ~= nil, true,
        "window: the ayah in the King Fahd face")
    eq(w1.page.css:find("url('UthmanicHafs_V22-297700.ttf')", 1, true) ~= nil, true,
        "window: the stylesheet names the face's file in the folder")
    eq(w1.page.body:find('<p class="trans" dir="rtl" lang="ur">', 1, true) ~= nil, true,
        "window: the Urdu translation runs right to left")
    eq(w1.page.body:find('<p class="trans" dir="ltr" lang="en">In the name 1:1', 1, true) ~= nil, true,
        "window: the English one left to right")
    eq(w1.size, 20, "window: the text size, 20 as KOReader's text viewer")
    eq(#w1.buttons_table[1], 4, "window: ← ◀ ▶ and Tafsir")
    eq(w1.buttons_table[1][2].enabled, false, "window: ◀ dead at 1:1")
    eq(w1.paging_inverted(), false, "window: paging follows the book (here: standard)")
    QRD.paging_mode = "content"
    eq(w1.paging_inverted(), true, "window: follow content: the ayah screen pages like the mushaf")
    QRD.paging_mode = "auto"
    local shows = _show_count
    w1.buttons_table[1][3].callback()   -- ▶
    eq(_shown == w1 and _show_count == shows and w1.updates == 1, true,
        "window: ▶ updates the window in place")
    eq(w1.title, "Surah1 1:2", "window: ▶ steps to 1:2")
    eq(w1.page.words["w:1:2:1"] ~= nil and w1.page.words["w:1:1:1"] == nil, true,
        "window: the new page's words alone")
    eq(type(w1.page_turn_callback_prev), "function", "window: the page keys step past the first page")

    -- the holds
    local done_hits = 0
    local function done() done_hits = done_hits + 1 end
    w1.on_word({ surah = 1, ayah = 2, word = 3, text = "رَبِّ" }, done)
    eq(looked[1] and looked[1].word, 3, "window: a held Quran word is looked up at its place")
    eq(looked.done, done, "window: the lookup gets the callback that clears the highlight")
    local keep_lookup = wq.lookupQuranWord
    wq.lookupQuranWord = nil
    w1.on_word({ surah = 1, ayah = 2, word = 3, text = "رَبِّ" }, done)
    eq(done_hits, 1, "window: no lookup to ask: the highlight goes at once")
    wq.lookupQuranWord = keep_lookup
    w1.on_text("mercy", 1, done)
    eq(events[1] and events[1].name, "LookupWord", "window: other text: the dictionary, as KOReader's note popup")
    eq(events[1].args[1] == "mercy" and events[1].args[6] == done, true,
        "window: with the word and the closing callback in KOReader's places")
    w1.on_text("mercy", 4000000, done)
    eq(events[2] and events[2].name, "LookupWikipedia", "window: a hold of three seconds or more: Wikipedia")

    -- to the tafsir's text view and back
    w1.buttons_table[1][4].callback()   -- Tafsir
    local tv = _shown
    eq(tv ~= w1 and type(tv.text), "string", "window: the tafsir opens in a text view")
    eq(QRD._viewer == tv and w1._qr_active == nil, true, "window: the window gave way to it")
    eq(#QRD._stack, 1, "window: the way back holds the ayah screen")
    eq(tv.buttons_table[1][1].text, "\226\134\144 1:2",
        "window: the text view's back button names the ayah screen by its number (PK-191)")
    tv.buttons_table[1][1].callback()   -- ← back
    local w2 = _shown
    eq(w2 ~= tv and made[#made] == w2 and QRD._viewer == w2, true,
        "window: back opens the ayah screen in a window again")
    eq(w2.title, "Surah1 1:2", "window: at the same ayah")
    eq(#QRD._stack, 0, "window: the way back is used up")
    eq(w2.buttons_table[1][1].text:find("Book", 1, true) ~= nil, true, "window: and ← names the book again")
    w2:onCloseWidget()
    eq(QRD._viewer == nil and QRD._spec == nil and #QRD._stack == 0, true,
        "window: closing the window ends the surface and its way back")

    -- the text size: the plugin's setting, the menu, a new layout in place
    saved.window_font_size = 26
    QRD.showAyah(wq, 1, 1)
    local w3 = _shown
    eq(QRD.font_size == 26 and w3.size == 26, true, "window: the text size from the plugin's setting")
    QRD.setFontSize(24)
    eq(saved.window_font_size, 24, "window: a new text size is saved")
    eq(QRD.relayout(w3), true, "window: a new size lays the page out again")
    eq(w3.size == 24 and w3.kept_place == true, true, "window: in the new size, from the same place")
    saved.window_font_size = 99
    QRD.useSettings(wq)
    eq(QRD.font_size, 24, "window: a size out of range is not taken")
    local dlg = QRD.showWindowMenu(w3)
    eq(dlg.buttons[1][1].text_func(), "Font size: 24", "window menu: the text size first")
    local before, ups = QRD.text_layout, w3.updates
    dlg.buttons[2][1].callback()
    eq(QRD.text_layout ~= before and w3.updates == ups + 1, true,
        "window menu: the layout knob lays the page out again")
    QRD.setTextLayout(before)
    eq(dlg.buttons[3][1].text_func():find("Paging direction", 1, true), 1, "window menu: the paging row last")
    w3:onCloseWidget()
    eq(QRD.relayout(w3), false, "window: a closed window is not laid out again")

    -- the text view when the window cannot be built
    QRD._window = standIn(true)
    QRD.showAyah(wq, 1, 1)
    local tv2 = _shown
    eq(type(tv2.text) == "string" and tv2.text:find("Saheeh International", 1, true) ~= nil, true,
        "window fallback: the text view, when the window cannot be built")
    shows = _show_count
    tv2.buttons_table[1][3].callback()   -- ▶
    eq(_shown == tv2 and _show_count == shows and tv2.title == "Surah1 1:2", true,
        "window fallback: and ▶ updates that text view in place")
    tv2.buttons_table[1][1].callback()   -- ← close
    QRD._window = standIn(false)
    local keep_page = QRD._page
    QRD._page = { build = function() error("broken page") end, prepareFaces = function() return {}, nil end }
    QRD.showAyah(wq, 1, 1)
    eq(type(_shown.text) == "string" and QRD._viewer == _shown, true,
        "window fallback: a page that cannot be built: the text view")
    _shown.buttons_table[1][1].callback()
    QRD._page = keep_page

    QRD._window, QRD._faces_ready = keep_window, keep_faces
    QRD.font_size, QRD._save_font_size = QRD.FONT_SIZE_DEFAULT, nil
    package.loaded["ui/event"], package.loaded["ui/time"] = keep_ev, keep_time
end)() end

-- quran_reader.showTafsir: headless fetch + group-aware nav (fetch faked).
-- The fetch key comes from the instance's _ayahDictKeys (the dicts index
-- "Al-Baqarah 255"-style headwords, NOT "2:255" — the 2026-07 browser
-- tafsir bug); the fake convention here is "K<s>:<a>".
local tdefs = {
    ["K2:5"] = '<!-- range:2:2-7 --><b>Block</b> two to seven',
    ["K2:8"] = "Eight text",
    ["K2:12"] = "Twelve text",
}
local picker_hit, seen_keys, explored
local tquran = {
    surahName = function(_, s) return "Surah" .. s end,
    _hafsCounts = function() return C114 end,
    _ayahDictKeys = function(_, s, a) return { "K" .. s .. ":" .. a } end,
    _rawDefinition = function(_, _dict, keys)
        seen_keys = keys
        return tdefs[keys[1]]
    end,
    -- coverage probe fake: first ayah in tdefs walking dir
    _firstAyahWithEntry = function(_, _dict, s, a, dir, _max)
        for i = 0, 9 do
            local a2 = a + dir * i
            if tdefs["K" .. s .. ":" .. a2] then return s, a2 end
        end
    end,
    _htmlToText = function(_, h)
        return (h:gsub("<!%-%-.-%-%->", ""):gsub("<[^>]+>", ""))
    end,
    _showTafsirPicker = function(_, s, a) picker_hit = s .. ":" .. a end,
    openBrowserAtAyah = function(_, s, a) explored = s .. ":" .. a end,
}
eq(QRD.showTafsir(tquran, 2, 5, { dict = "Tafsir X" }), true, "reader-tafsir: opens")
eq(seen_keys[1], "K2:5", "reader-tafsir: fetch uses the instance's key convention")
eq(_shown.title, "Tafsir X · Surah2 2:2\226\128\1477", "reader-tafsir: range span title")
eq(_shown.text:find("Block two to seven", 1, true) ~= nil, true,
    "reader-tafsir: definition rendered")
local trow = _shown.buttons_table[1]
eq(#trow, 4, "reader-tafsir: close + prev/next + switch (no bridge from the browser)")
local tafsir_viewer, tafsir_shows = _shown, _show_count
trow[3].callback()  -- ▶ skips the 2:2-7 group
eq(_shown.title, "Tafsir X · Surah2 2:8", "reader-tafsir: next skips to 2:8")
eq(_shown.text, "Eight text", "reader-tafsir: next entry rendered")
eq(_shown == tafsir_viewer and _show_count == tafsir_shows, true,
    "reader-tafsir: group step updates IN PLACE (no close/reopen)")
_shown.buttons_table[1][3].callback()  -- ▶ from 2:8; 2:9–11 uncovered
eq(_shown.title, "Tafsir X · Surah2 2:12",
    "reader-tafsir: stepping skips this dict's coverage gap (no dict switch)")
eq(_shown.text, "Twelve text", "reader-tafsir: gap-skip renders the found entry")
QRD.showTafsir(tquran, 1, 3, { dict = "Tafsir X" })
eq(_shown.text:find("No entry", 1, true) ~= nil, true,
    "reader-tafsir: missing-entry placeholder")
_shown.buttons_table[1][4].callback()  -- Switch
eq(picker_hit, "1:3", "reader-tafsir: switch opens the picker")

-- opts.explore: the browser bridge appears and follows the CURRENT ayah
QRD.showTafsir(tquran, 2, 5, { dict = "Tafsir X", explore = true })
local xrow = _shown.buttons_table[1]
eq(#xrow, 5, "reader-tafsir: explore bridge present with opts.explore")
eq(xrow[5].text, "Explorer", "reader-tafsir: bridge labeled Explorer (F31)")
xrow[3].callback()  -- ▶ skips the group to 2:8 (opts carry explore along)
_shown.buttons_table[1][5].callback()
eq(explored, "2:8", "reader-tafsir: bridge opens the current ayah's page")

-- instances without _ayahDictKeys keep the legacy "%d:%d" fetch key
local tq2 = {
    surahName = tquran.surahName,
    _hafsCounts = tquran._hafsCounts,
    _rawDefinition = function(_, _dict, keys)
        return keys[1] == "1:2" and "legacy" or nil
    end,
    _htmlToText = tquran._htmlToText,
    _showTafsirPicker = function() end,
}
QRD.showTafsir(tq2, 1, 2, { dict = "T" })
eq(_shown.text, "legacy", "reader-tafsir: legacy key fallback without _ayahDictKeys")

-- quran_page (2026-12-11): the page builder of the HTML windows. One case
-- for each rule R1 to R11 (the module's head), each failing when its rule
-- is broken; then the one font folder with stand-in folders. Run inside a
-- function of its own: the main chunk is at LuaJIT's limit of locals.
do (function()
    local P = dofile(PLUGIN_DIR .. "/quran_page.lua")
    local FACES = {
        sans = { regular = "NotoSans-Regular-1.ttf", bold = "NotoSans-Bold-2.ttf" },
        hafs_v22 = { regular = "UthmanicHafs_V22-3.ttf" },
        warsh_v21 = { regular = "uthmanic_warsh_v21-4.ttf" },
        indopak = { regular = "indopak-5.ttf" },
        naskh = { regular = "NotoNaskhArabic-Regular-6.ttf", bold = "NotoNaskhArabic-Bold-7.ttf" },
        bengali = { regular = "NotoSansBengaliUI-Regular-8.ttf" },
        devanagari = { regular = "NotoSansDevanagariUI-Regular-9.ttf" },
    }
    local function without(key)
        local f = {}
        for k, v in pairs(FACES) do if k ~= key then f[k] = v end end
        return f
    end
    local A255 = "ٱللَّهُ لَآ إِلَٰهَ إِلَّا هُوَ ٱلۡحَيُّ ٱلۡقَيُّومُۚ"
    local HIZB = "۞\194\160إِنَّ ٱللَّهَ لَا يَسۡتَحۡيِۦٓ"
    -- every block tag of a body, with its attributes
    local function blockTags(body)
        local out = {}
        for tag, attrs in body:gmatch("<(%a[%w]*)([^>]*)>") do
            if tag == "p" or tag == "li" or tag == "td" or tag == "th" or tag == "table"
                    or tag == "ul" or tag == "ol" or tag == "div" or tag:match("^h%d$") then
                out[#out + 1] = { tag = tag, attrs = attrs }
            end
        end
        return out
    end
    local function urls(css)
        local out = {}
        for u in css:gmatch("url%('([^']*)'%)") do out[#out + 1] = u end
        return out
    end

    -- R1: a stylesheet or a script in an entry never reaches the body
    local page = P.build({ { kind = "html", lang = "en",
        html = "<style>p { color: red }</style><p>One</p><script>x()</script><p>Two</p>" } },
        { faces = FACES })
    eq(page.body:find("<style", 1, true) == nil and page.body:find("<script", 1, true) == nil
        and page.body:find("color: red", 1, true) == nil and page.body:find("x()", 1, true) == nil,
        true, "page R1: no <style> or <script> from an entry in the body")
    eq(page.css:find("<style", 1, true), nil, "page R1: the stylesheet is plain rules for the widget's css")
    eq(page.body:find("One", 1, true) ~= nil and page.body:find("Two", 1, true) ~= nil, true,
        "page R1: the entry's text stays")

    -- R2: every face a page declares is a file of the folder, and only the
    -- faces it uses
    page = P.build({
        { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 },
        { kind = "translation", name = "Saheeh", lang = "en", text = "Allah, الله, there is no deity 2:255" },
    }, { faces = FACES })
    local files = {}
    for _k, f in pairs(FACES) do
        files[f.regular] = true
        if f.bold then files[f.bold] = true end
    end
    local all_in = #urls(page.css) > 0
    for _i, u in ipairs(urls(page.css)) do
        if not files[u] then all_in = false end
    end
    eq(all_in, true, "page R2: every url() of the stylesheet is a file of the font folder")
    eq(page.css:find("QP Bengali", 1, true) == nil and page.css:find("QP Warsh", 1, true) == nil,
        true, "page R2: a face the page does not use is not declared")
    eq(page.css:find("font-family: 'QP Sans'", 1, true) ~= nil, true,
        "page R2: Latin text in a face of the folder (Noto Sans), not the engine's default")
    page = P.build({ { kind = "translation", name = "T", lang = "en", text = "Allah, الله" } },
        { faces = without("naskh") })
    eq(page.body:find('class="ar"', 1, true), nil,
        "page R2: no face in the folder, no span that names it")
    eq(page.css:find("QP Naskh", 1, true), nil, "page R2: and no rule for it")
    page = P.build({ { kind = "translation", name = "T", lang = "en", text = "plain English" } },
        { faces = FACES })
    eq(page.css:find("QP Hafs", 1, true) == nil and page.css:find("QP Naskh", 1, true) == nil, true,
        "page R2: an English page declares no Arabic face")

    -- R3: Quran text in its pair's face, never another
    local mapped = 0
    local function mapping(t) mapped = mapped + 1; return t end
    page = P.build({ { kind = "ayah", riwayah = "hafs", script = "uthmani", face = "indopak",
        surah = 2, ayah = 255, text = A255 } }, { faces = FACES, display_arabic = mapping })
    eq(page.body:find('class="ayah qh"', 1, true) ~= nil, true,
        "page R3: the Hafs text in King Fahd Hafs V22")
    eq(page.body:find('class="ayah qi"', 1, true) == nil and page.css:find("QP IndoPak", 1, true) == nil,
        true, "page R3: never the Hafs text in the IndoPak face, though the book asks for it")
    eq(mapped, 0, "page R3: no tanween mapping in the text's own face")
    page = P.build({ { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 } },
        { faces = without("hafs_v22"), display_arabic = mapping })
    eq(page.body:find('class="ayah ar"', 1, true) ~= nil and mapped == 1, true,
        "page R3: without its face, the face for Arabic prose with the tanween mapping")
    page = P.build({ { kind = "ayah", riwayah = "warsh", surah = 2, ayah = 255, text = A255 } },
        { faces = FACES })
    eq(page.body:find('class="ayah qw"', 1, true) ~= nil, true, "page R3: a Warsh text in Warsh V21")
    page = P.build({ { kind = "ayah", riwayah = "warsh", surah = 2, ayah = 255, text = A255 } },
        { faces = without("warsh_v21") })
    eq(page.body:find('class="ayah qh"', 1, true), nil, "page R3: never a Warsh text in the Hafs face")
    eq(P.pairFace("hafs", "indopak"), "indopak", "page R3: the IndoPak face pairs with an IndoPak text only")

    -- R4: every block carries dir and lang
    page = P.build({
        { kind = "label", class = "meta", text = "2:255 · Juz 3" },
        { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 },
        { kind = "translation", name = "Urdu", lang = "ur", text = "اللہ وہ ہے" },
        { kind = "translation", name = "English", lang = "en", text = "Allah" },
        { kind = "html", lang = "en", html = "<p>English</p><p>عربي نص طويل هنا</p><h2>Head</h2><ul><li>a</li></ul><table><tr><td>x</td></tr></table>" },
    }, { faces = FACES })
    local missing = 0
    local tags = blockTags(page.body)
    for _i, t in ipairs(tags) do
        if not (t.attrs:find(' dir="', 1, true) and t.attrs:find(' lang="', 1, true)) then missing = missing + 1 end
    end
    eq(#tags > 8 and missing == 0, true, "page R4: every block carries dir and lang (" .. missing .. " without)")
    eq(page.body:find('<p class="trans" dir="rtl" lang="ur">', 1, true) ~= nil, true,
        "page R4: a right-to-left language's translation is right to left")
    eq(page.body:find('<p class="trans" dir="ltr" lang="en">', 1, true) ~= nil, true,
        "page R4: an English translation left to right")
    eq(page.body:find('<p dir="rtl" lang="en">', 1, true) ~= nil, true,
        "page R4: an Arabic paragraph of an English entry takes its own direction")
    page = P.build({ { kind = "translation", name = "E", lang = "en", text = "Allah" } },
        { faces = FACES, layout = "rtl" })
    eq(page.body:find('class="trans" dir="rtl"', 1, true) ~= nil, true,
        "page R4: the reader's layout choice forces the direction")

    -- R5: script runs in spans with their face
    page = P.build({
        { kind = "translation", name = "E", lang = "en", text = "He said: بِسۡمِ ٱللَّهِ, then left." },
        { kind = "translation", name = "B", lang = "bn", text = "আল্লাহ" },
        { kind = "translation", name = "H", lang = "hi", text = "अल्लाह" },
    }, { faces = FACES })
    eq(page.body:find('<span class="ar">بِسۡمِ ٱللَّهِ</span>', 1, true) ~= nil, true,
        "page R5: an Arabic run inside English, one span over its space")
    eq(page.body:find('<span class="bn">', 1, true) ~= nil and page.body:find('<span class="dv">', 1, true) ~= nil,
        true, "page R5: Bengali and Devanagari runs in their faces")
    page = P.build({ { kind = "translation", name = "B", lang = "bn", text = "আল্লাহ" } },
        { faces = FACES, bengali = false })
    eq(page.body:find('class="bn"', 1, true), nil, "page R5: bengali = false leaves Bengali in the window's font")

    -- R6: no dir on a span and no <bdi>; an LRM where a direction is forced;
    -- direction marks off a held word
    page = P.build({
        { kind = "translation", name = "E", lang = "en", text = "See البقرة 2:255 and more" },
        { kind = "html", lang = "en", html = '<p>x <span dir="rtl">عربي</span> <bdi>y</bdi></p>' },
    }, { faces = FACES })
    eq(page.body:find("<span[^>]* dir=") == nil and page.body:find("<bdi", 1, true) == nil, true,
        "page R6: no dir on a span and no <bdi>")
    eq(page.body:find("</span>" .. P.LRM .. " 2:255", 1, true) ~= nil, true,
        "page R6: an LRM keeps the digits after an Arabic run in place")
    eq(P.cleanWord("\226\128\142ٱللَّهِ\226\128\143"), "ٱللَّهِ", "page R6: LRM and RLM off a held word")
    eq(P.cleanWord("\194\160\194\171x\194\187\194\160"), "\194\171x\194\187",
        "page R6: no-break spaces off, the letters around them whole")

    -- R7: one block per paragraph, no <br>
    page = P.build({
        { kind = "html", lang = "en", html = "<p>one<br>two<br/>three</p><h2>a<br>b</h2>" },
        { kind = "translation", name = "E", lang = "en", text = "first\nsecond" },
    }, { faces = FACES })
    eq(page.body:find("<br", 1, true), nil, "page R7: no <br> in the body")
    local _p_count = select(2, page.body:gsub('<p dir="ltr" lang="en">', ""))
    eq(_p_count, 3, "page R7: a paragraph's lines are three paragraphs")
    eq(select(2, page.body:gsub('<div class="line"', "")), 2, "page R7: a heading's lines are line blocks")
    eq(select(2, page.body:gsub('<p class="trans"', "")), 2, "page R7: a translation's lines are paragraphs")

    -- R8: a style change around whole words with their marks
    page = P.build({ { kind = "pair",
        a = { surah = 2, ayah = 255, text = A255, marks = { [2] = true }, label = "2:255" },
        b = { surah = 3, ayah = 2, text = A255, marks = { [1] = true }, label = "3:2" } } },
        { faces = FACES })
    eq(page.body:find('<b><a class="w" href="w:2:255:2">لَآ</a></b>', 1, true) ~= nil, true,
        "page R8: a marked word in bold around its whole anchor")
    eq(page.body:find("<a [^>]*>[^<]*<b>") == nil and page.body:find("<b>[^<]+</b>[^ <]") == nil, true,
        "page R8: no bold that starts or ends inside a word")
    eq(page.css:find("font-weight: bold; src: url('UthmanicHafs_V22-3.ttf')", 1, true) ~= nil, true,
        "page R8: the Quran face's bold is declared (MuPDF thickens it)")

    -- R9: lists and tables in a right-to-left entry
    page = P.build({
        { kind = "html", lang = "ar", html = "<ul><li>عربي</li><li>نص</li></ul><ol><li>one</li><li>two</li></ol>" },
        { kind = "html", lang = "en", html = "<ul><li>one</li><li>two</li></ul>" },
        { kind = "html", lang = "ar", html = "<table><tr><td>أ</td><td>ب</td><td>ج</td></tr><tr><td>د</td></tr></table>" },
    }, { faces = FACES })
    eq(page.body:find('<p class="item" dir="rtl" lang="ar">\226\128\162 <span class="ar">عربي</span>', 1, true) ~= nil,
        true, "page R9: a right-to-left list's items are paragraphs with a written marker")
    eq(page.body:find('<ul dir="ltr" lang="en"><li dir="ltr" lang="en">one</li>', 1, true) ~= nil, true,
        "page R9: a left-to-right list stays a list")
    local row = page.body:match("<table[^>]*><tr>(.-)</tr>")
    local cells = {}
    for c in (row or ""):gmatch('<span class="ar">(.-)</span>') do cells[#cells + 1] = c end
    eq(table.concat(cells, ","), "ج,ب,أ", "page R9: a right-to-left table's cells in reverse")
    local row2 = page.body:match("</tr><tr>(.-)</tr>") or ""
    eq(row2:find("^<td></td><td></td><td"), 1, "page R9: a short row filled up so its cells keep their columns")
    eq(page.css:find("table-layout: fixed", 1, true) ~= nil, true, "page R9: table-layout: fixed")

    -- R10: each Quran word an anchor of the class a.w, its place in words
    page = P.build({
        { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 },
        { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 26, text = HIZB },
        { kind = "html", lang = "en", html = '<p><a href="bword://x">a link</a></p>' },
    }, { faces = FACES })
    local classless = 0
    for attrs in page.body:gmatch("<a([^>]*)>") do
        if not (attrs:find(' class="w"', 1, true) or attrs:find(' class="n"', 1, true)) then classless = classless + 1 end
    end
    eq(classless, 0, "page R10: no link without its class (a foreign link is unwrapped)")
    eq(page.css:find("a.w, a.n {", 1, true) ~= nil, true, "page R10: the anchors styled by a class rule")
    eq(page.css:find("[\n,]%s*a%s*[{,]") == nil and page.css:find("^a%s*[{,]") == nil, true,
        "page R10: no element rule a {} (MuPDF's link style beats it)")
    local w7 = page.words["w:2:255:7"]
    eq(w7 and w7.surah == 2 and w7.ayah == 255 and w7.word == 7 and w7.text == "ٱلۡقَيُّومُۚ", true,
        "page R10: the words map an anchor to surah, ayah, word and its text")
    eq(page.body:find('۞\194\160<a class="w" href="w:2:26:1">إِنَّ</a>', 1, true) ~= nil, true,
        "page R10: the hizb sign is no word; the word after it is word 1")
    eq(#P.ayahWords(HIZB), 4, "page R10: an ayah's words as the dictionary counts them")
    eq(page.body:find('<a class="n" href="n:2:255">٢٥٥</a>', 1, true) ~= nil, true,
        "page R10: the ayah's number at its end, in Arabic-Indic digits")
    page = P.build({ { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 } },
        { faces = FACES, links = false })
    eq(page.body:find("<a", 1, true) == nil and next(page.words) == nil, true, "page R10: links = false, no anchors")

    -- R11: sizes in em and percent; the base size is the window's
    page = P.build({ { kind = "ayah", riwayah = "hafs", surah = 2, ayah = 255, text = A255 } },
        { faces = FACES, size = 23 })
    eq(page.css:find("%d+px") == nil and page.css:find("%d+pt") == nil, true, "page R11: no px or pt in the stylesheet")
    eq(page.size, 23, "page R11: the window's base size handed back for the widget")
    page = P.build({ { kind = "translation", name = "E", lang = "en", text = "x" } },
        { faces = FACES, layout = "justify" })
    eq(page.css:find("text-align: justify; }", 1, true) ~= nil, true, "page: the justified layout")

    -- the font folder: each face copied once, its size in its name, through
    -- a part file renamed over it; a missing face left out
    local data = harness.tmp("page_data")
    local kofonts = harness.tmp("page_kofonts")
    os.execute("mkdir -p '" .. data .. "' '" .. kofonts .. "/noto'")
    local fh = io.open(kofonts .. "/noto/NotoSans-Regular.ttf", "wb")
    fh:write("0123456789")
    fh:close()
    local sizes = {}
    local keep = { P._dataDir, P._fontsDir, P._fileSize, P._makeDir, P._copyFile }
    P._dataDir = function() return data end
    P._fontsDir = function() return kofonts end
    P._fileSize = function(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local n = f:seek("end")
        f:close()
        return n
    end
    P._makeDir = function(dir)
        os.execute("mkdir -p '" .. dir .. "'")
        return true
    end
    local copies = 0
    local real_copy = keep[5]
    P._copyFile = function(from, to)
        copies = copies + 1
        sizes[#sizes + 1] = to
        return real_copy(from, to)
    end
    local faces, folder = P.prepareFaces({ "hafs_v22", "sans", "naskh" }, PLUGIN_DIR)
    eq(folder, data .. "/quran_fonts", "font folder: one folder of the plugin's own in KOReader's data folder")
    eq(faces.hafs_v22 and faces.hafs_v22.regular, "UthmanicHafs_V22-297700.ttf",
        "font folder: the bundled King Fahd Hafs V22, its size in its name")
    eq(faces.sans and faces.sans.regular, "NotoSans-Regular-10.ttf", "font folder: a face of KOReader's fonts folder")
    eq(faces.sans and faces.sans.bold, nil, "font folder: a missing bold file is left out")
    eq(faces.naskh, nil, "font folder: a missing face is left out")
    eq(P._fileSize(folder .. "/UthmanicHafs_V22-297700.ttf"), 297700, "font folder: the copy is whole")
    eq(io.open(folder .. "/UthmanicHafs_V22-297700.ttf.part", "rb"), nil, "font folder: no part file left")
    eq(copies, 2, "font folder: two faces copied")
    P.prepareFaces({ "hafs_v22", "sans" }, PLUGIN_DIR)
    eq(copies, 2, "font folder: a face already there is not copied again")
    P._dataDir, P._fontsDir, P._fileSize, P._makeDir, P._copyFile = keep[1], keep[2], keep[3], keep[4], keep[5]
end)() end

-- quran_window (2026-12-11): the parts of the plugin's own window that need
-- no KOReader widget. The gestures (each event its one gesture: the pan of
-- a hold on hold_pan, never on hold), what a hold took by the anchors under
-- its two ends, the hold on a Quran word or the ayah's number through the
-- page's links with a stand-in HTML box, the word under a finger in a line
-- that mixes directions, and the place kept by first words.
do (function()
    local QW = dofile(PLUGIN_DIR .. "/quran_window.lua")
    local seen, count = {}, 0
    local twice = false
    for _name, ges in pairs(QW.GESTURES) do
        count = count + 1
        if seen[ges] then twice = true end
        seen[ges] = true
    end
    eq(twice, false, "window: no gesture starts two events (the order of a gesture table never matters)")
    eq(QW.GESTURES.HoldStartText, "hold", "window: a hold starts on hold")
    eq(QW.GESTURES.HoldPanText, "hold_pan", "window: the pan of a hold is bound to hold_pan, never to hold")
    eq(QW.GESTURES.HoldReleaseText, "hold_release", "window: and ends on hold_release")
    eq(count, 8, "window: eight gestures")

    local INFO = { surah = 2, ayah = 255, word = 7, text = "ٱلۡقَيُّومُۚ" }
    local WORDS = { ["w:2:255:7"] = INFO }
    local kind, info = QW.heldThing(WORDS, "w:2:255:7", "w:2:255:7")
    eq(kind == "word" and info == INFO, true, "window: both ends on one word's link: that word")
    eq(QW.heldThing(WORDS, "w:2:255:7", "w:2:255:8"), "text", "window: ends on two words: text")
    eq(QW.heldThing(WORDS, "n:2:255", "n:2:255"), "number", "window: on the ayah's number: the number")
    eq(QW.heldThing(WORDS, nil, nil), "text", "window: off every link: text")
    eq(QW.heldThing(WORDS, "w:9:9:9", "w:9:9:9"), "text", "window: a link the page did not write: text")
    eq(QW.cleanWord("\226\128\143" .. INFO.text .. "\226\128\142"), INFO.text,
        "window: a held word goes without its direction marks")

    -- a hold through the page's links, on a stand-in HTML box
    local keep_geom = package.loaded["ui/geometry"]
    package.loaded["ui/geometry"] = { new = function(_, t) return t end }
    local opened = 0
    local LINKS = {
        { x0 = 0, y0 = 0, x1 = 40, y1 = 20, uri = "w:2:255:7" },
        { x0 = 50, y0 = 0, x1 = 70, y1 = 20, uri = "n:2:255" },
    }
    local doc = { openPage = function()
        opened = opened + 1
        return { getPageLinks = function() return LINKS end, close = function() end }
    end }
    local box = {
        document = doc, page_number = 1,
        updateHighlight = function(self)
            self.highlight_text = "own"
            self.highlight_rects = { { x = 1, y = 1, w = 1, h = 1 } }
            return true
        end,
    }
    eq(QW.installSelection(box, WORDS), true, "window: the selection goes onto the box")
    box.hold_start_pos, box.hold_end_pos = { x = 5, y = 5 }, { x = 30, y = 10 }
    box:updateHighlight()
    eq(box._qp_held and box._qp_held.kind, "word", "window: a hold on a word's link holds that word")
    eq(box.highlight_text, INFO.text, "window: the held text is the page's own word")
    local r = box.highlight_rects and box.highlight_rects[1]
    eq(r and (r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h), "0,0,40,20", "window: the mark is the link's box")
    box.hold_end_pos = { x = 45, y = 10 }
    box:updateHighlight()
    eq(box._qp_held == nil and box.highlight_text == "own", true,
        "window: a hold that leaves the word is KOReader's own selection")
    box.hold_start_pos, box.hold_end_pos = { x = 55, y = 5 }, { x = 60, y = 5 }
    box:updateHighlight()
    eq(box._qp_held and box._qp_held.kind, "number", "window: a hold on the ayah's number")
    eq(opened, 1, "window: the page's links are read once for the page")
    box.page_number = 2
    box.hold_start_pos, box.hold_end_pos = { x = 5, y = 5 }, { x = 6, y = 5 }
    box:updateHighlight()
    eq(opened, 2, "window: and again for another page")
    package.loaded["ui/geometry"] = keep_geom

    -- a line that mixes directions: the word under the finger by its letters
    local S = QW.Selection
    local line = { x0 = 0, x1 = 100, y0 = 0, y1 = 10,
        { word = "the", x0 = 0, x1 = 10, y0 = 0, y1 = 10 },
        { word = "عربي", x0 = 50, x1 = 80, y0 = 0, y1 = 10 },
        { word = "text", x0 = 20, x1 = 40, y0 = 0, y1 = 10 },
    }
    eq(S.direction(line), 0, "window: a line whose words run both ways is mixed")
    local text, rects = S.select({ line }, { x = 60, y = 5 }, { x = 60, y = 5 })
    eq(text, "عربي", "window: the word under the finger in a mixed line")
    eq(rects and rects[1] and (rects[1].x .. "," .. rects[1].w), "50,30", "window: marked where it stands")
    local plain = { x0 = 0, x1 = 100, y0 = 0, y1 = 10,
        { word = "one", x0 = 0, x1 = 20, y0 = 0, y1 = 10 },
        { word = "two", x0 = 30, x1 = 50, y0 = 0, y1 = 10 },
    }
    eq(S.onMixedLine({ plain }, { x = 35, y = 5 }), false, "window: a line of one direction keeps KOReader's walk")

    -- the place kept by first words
    local P = QW.Place
    local words = P.anchor("In the name of Allah, the Entirely Merciful, the Especially Merciful.")
    eq(words and #words, 8, "window: a place is named by its first eight words")
    eq(P.anchor("a b"), nil, "window: too little to find again names no place")
    local pages = {
        { number = 3, text = "In the name of Allah the Entirely Merciful" },
        { number = 4, text = "nothing here" },
        { number = 5, text = "In the name of Allah the Entirely Merciful again" },
    }
    eq(P.findPage(pages, { "In", "the", "name", "of", "Allah" }, 5), 5, "window: the copy nearest where the reader was")
    eq(P.findPage(pages, { "In", "the", "name", "of", "Allah" }, 3), 3, "window: either way")
    eq(P.findPage(pages, { "absent", "words", "here" }, 4), nil, "window: words on no page: no page")
end)() end

-- PK-187, PK-188 (2026-12-11): one alignment for every block, the Quran
-- text too, from the reader's layout choice ("left" is each block's own
-- side in MuPDF: the Arabic to the right, the Latin to the left); the
-- Quran text at the books' line height
do (function()
    local P = dofile(PLUGIN_DIR .. "/quran_page.lua")
    local faces = { hafs_v22 = { regular = "UthmanicHafs_V22-3.ttf" } }
    local blocks = {
        { kind = "ayah", riwayah = "hafs", script = "uthmani", surah = 1, ayah = 1, text = "بِسۡمِ ٱللَّهِ" },
        { kind = "translation", name = "E", lang = "en", text = "In the name of Allah" },
        { kind = "translation", name = "U", lang = "ur", text = "اللہ کے نام سے" },
    }
    local function ayahRule(css) return css:match("p%.ayah {[^}]*}") or "" end
    local auto = P.build(blocks, { faces = faces })
    eq(ayahRule(auto.css) ~= "" and ayahRule(auto.css):find("text-align", 1, true) == nil, true,
        "page PK-187: the Quran text has no alignment of its own")
    eq(auto.css:find("justify", 1, true), nil, "page PK-187: automatic justifies no block, the Quran text neither")
    eq(auto.css:find("div.line { margin: 0 0 0.45em 0; text-align: left; }", 1, true) ~= nil, true,
        "page PK-187: automatic: each block on its own side")
    eq(auto.body:find('<p class="ayah qh" dir="rtl" lang="ar">', 1, true) ~= nil
        and auto.body:find('<p class="trans" dir="ltr" lang="en">', 1, true) ~= nil
        and auto.body:find('<p class="trans" dir="rtl" lang="ur">', 1, true) ~= nil, true,
        "page PK-187: the Quran text and the Urdu marked right to left (on the right), the English left to right")
    local just = P.build(blocks, { faces = faces, layout = "justify" })
    eq(just.css:find("div.line { margin: 0 0 0.45em 0; text-align: justify; }", 1, true) ~= nil
        and ayahRule(just.css):find("text-align", 1, true) == nil, true,
        "page PK-187: justified: every block, the Quran text too")
    for _i, layout in ipairs({ "rtl", "ltr" }) do
        local forced = P.build(blocks, { faces = faces, layout = layout })
        eq(forced.css:find("text-align: left; }", 1, true) ~= nil and forced.css:find("justify", 1, true) == nil, true,
            "page PK-187: " .. layout .. ": no block justified")
        eq(forced.body:find('<p class="ayah qh" dir="rtl" lang="ar">', 1, true) ~= nil, true,
            "page PK-187: " .. layout .. ": the Quran text stays right to left")
    end
    eq(ayahRule(auto.css):find("line-height: 1.7;", 1, true) ~= nil, true,
        "page PK-188: the Quran text at the books' line height, 1.7")
end)() end

-- openTafsirReader (extracted live): preferred-tafsir resolution
local ochunk = "local Quran = {}\n"
    .. extract("--- Open a tafsir for S:A (Hafs numbering)", "--- Tafsir picker:")
    .. "\nreturn Quran\n"
local OT = assert(loadstring(ochunk))()
local ot_calls, ot_picker = {}, nil
local oq
oq = {
    canReaderTafsir = function() return true end,
    _readerModule = function()
        return { showTafsir = function(_q, s, a, o)
            table.insert(ot_calls, o.dict .. "@" .. s .. ":" .. a)
            return true
        end }
    end,
    _installedTafsirs = function() return { "A", "B" } end,
    settings = { readSetting = function(_, _k) return oq._pref end },
    _showTafsirPicker = function(_, s, a) ot_picker = s .. ":" .. a end,
    openTafsirReader = OT.openTafsirReader,
}
eq(oq:openTafsirReader(2, 5), true, "tafsir-pref: multi + no preference handled")
eq(ot_picker, "2:5", "tafsir-pref: picker offered")
oq._pref = "B"
oq:openTafsirReader(2, 6)
eq(ot_calls[1], "B@2:6", "tafsir-pref: preferred setting wins")
oq._installedTafsirs = function() return { "A" } end
oq._pref = nil
oq:openTafsirReader(2, 7)
eq(ot_calls[2], "A@2:7", "tafsir-pref: single installed direct")
oq:openTafsirReader(2, 8, { dict = "Z" })
eq(ot_calls[3], "Z@2:8", "tafsir-pref: explicit dict wins")
oq.canReaderTafsir = function() return false end
eq(oq:openTafsirReader(2, 9), false,
    "tafsir-pref: no rawSdcv -> false (popup fallback)")

-- D-R3-2: a "popup" open target routes to the filtered popup and
-- reports handled — the Reader is never touched
local ot_popup
oq.canReaderTafsir = function() return true end
oq._openTargetFor = function(_, _k) return oq._target or "reader" end
oq._actionsModule = function()
    return { classifyDict = function(_n) return "grammar" end }
end
oq.openAyahPopup = function(_, s, a) ot_popup = s .. ":" .. a end
oq._target = "popup"
eq(oq:openTafsirReader(3, 4, { dict = "Z" }), true,
    "d-r3-2: popup target handled by openTafsirReader")
eq(ot_popup, "3:4", "d-r3-2: the dict popup opened at the ayah")
eq(oq._dict_first_name, "Z", "d-r3-2: popup positioned on the tapped dict (G4)")
eq(#ot_calls, 3, "d-r3-2: Reader untouched on the popup route")
-- popup route works even pre-rawSdcv (it never needed the fetch)
oq.canReaderTafsir = function() return false end
eq(oq:openTafsirReader(3, 5, { dict = "Z" }), true,
    "d-r3-2: popup route independent of rawSdcv")
oq._target = nil

-- D-R3-2 policy helpers (extracted live): mode default, per-item
-- override precedence, popup-button knobs
local tchunk = "local Quran = {}\n"
    .. extract("--- D-R3-2: effective open target",
               "--- Open a tafsir for S:A")
    .. "\nreturn Quran\n"
local TG = assert(loadstring(tchunk))()
local tset = {}
local tgq = {
    settings = {
        readSetting = function(_, k) return tset[k] end,
        isTrue = function(_, k) return tset[k] == true end,
        isFalse = function(_, k) return tset[k] == false end,
    },
    _openTargetFor = TG._openTargetFor,
    _popupButtonOn = TG._popupButtonOn,
}
eq(tgq:_openTargetFor("tafsir"), "reader",
    "d-r3-2: browser mode default = full screen")
tset.quran_simple_mode = true
eq(tgq:_openTargetFor("tafsir"), "popup", "d-r3-2: Simple mode -> popup")
tset.open_target_tafsir = "reader"
eq(tgq:_openTargetFor("tafsir"), "reader",
    "d-r3-2: per-item override beats the mode")
tset.quran_simple_mode = nil
-- Owner 2026-07-26: grammar-family kinds are LOCKED to the popup (Reader
-- renders grammar tables poorly until D-R3-21); overrides are ignored
tset.open_target_grammar = nil
eq(tgq:_openTargetFor("grammar"), "popup",
    "open-lock: grammar always popup (no setting)")
tset.open_target_grammar = "reader"
eq(tgq:_openTargetFor("grammar"), "popup",
    "open-lock: grammar popup even against a reader override")
-- Round 8: I'rab UNLOCKED (owner: only grammar + word dict are
-- formatting-locked) — it follows the normal routing
tset.open_target_irab = nil
eq(tgq:_openTargetFor("irab"), "reader",
    "open-lock: irab unlocked, browser default full screen")
tset.open_target_irab = "popup"
eq(tgq:_openTargetFor("irab"), "popup",
    "open-lock: irab honors a popup override")
tset.quran_simple_mode = true
tset.open_target_irab = nil
eq(tgq:_openTargetFor("irab"), "popup",
    "open-lock: irab follows Minimal popups")
-- Round 18 (owner): Minimal popups is a BOOK default — from the
-- Explorer/Reader (from_explorer) resources open full screen; an
-- explicit per-item override and the grammar lock still win there
tset.open_target_tafsir = nil
eq(tgq:_openTargetFor("irab", true), "reader",
    "rd18: Explorer open ignores Minimal popups")
eq(tgq:_openTargetFor("tafsir", true), "reader",
    "rd18: Explorer tafsir full screen under Minimal popups")
tset.open_target_tafsir = "popup"
eq(tgq:_openTargetFor("tafsir", true), "popup",
    "rd18: explicit per-item popup override wins in the Explorer too")
tset.open_target_tafsir = nil
eq(tgq:_openTargetFor("grammar", true), "popup",
    "rd18: grammar lock wins over the Explorer context")
tset.quran_simple_mode = nil
tset.open_target_grammar = "popup"
eq(tgq:_popupButtonOn("explore"), true, "d-r3-2: popup buttons default on")
tset.popup_btn_explore = false
eq(tgq:_popupButtonOn("explore"), false, "d-r3-2: per-button toggle wins")
tset.quran_simple_mode = true
eq(tgq:_popupButtonOn("readfull"), true,
    "r3-f17: Simple mode never strips popup buttons (defaults, not capability)")

-- ND-4: the Settings text-layout row is a RADIO GROUP (the tap-cycle
-- looked inert there: KOReader menu items don't re-render on tap); the
-- reading windows' hamburger keeps the cycle knob
do
    local msrc4 = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    eq(msrc4:find("sub_item_table = readerLayoutItems()", 1, true) ~= nil,
        true, "nd4: settings layout row opens a radio submenu")
    eq(msrc4:find("local function readerLayoutItems", 1, true) ~= nil,
        true, "nd4: radio builder present")
    eq(msrc4:find("Tap to cycle", 1, true), nil,
        "nd4: no tap-cycle wording left in settings")
    local rsrc4 = io.open(PLUGIN_DIR .. "/quran_reader.lua"):read("*a")
    eq(rsrc4:find("M.cycleTextLayout()", 1, true) ~= nil, true,
        "nd4: reading windows keep the cycle knob")
end

-- ND-12 sticky lookup (owner: device-only intermittent no-open): the
-- progress InfoMessage doubles as Trapper's trap widget, so a stray
-- tap mid-sdcv cancels the lookup; programmatic popup opens disarm it
-- for their one lookup and restore the stock behavior after
do
    local schunk = "local logger = { warn = function() end }\n"
        .. "local Quran = {}\n"
        .. extract("--- ND-12 (owner: intermittent no-open",
                   "function Quran:openAyahPopup")
        .. "\nreturn Quran\n"
    local S = assert(loadstring(schunk))()
    local disarmed_msg
    local dict = {
        showLookupInfo = function(self_d, word)
            self_d.lookup_progress_msg = {
                key_events = { AnyKeyPressed = {} },
                ges_events = { TapClose = {} },
                word = word,
            }
        end,
        onLookupWord = function(self_d, key)
            self_d:showLookupInfo(key)
            disarmed_msg = self_d.lookup_progress_msg
            self_d._looked = key
            self_d._fuzzy_at_call = self_d.disable_fuzzy_search
            self_d._fuzzy_fm_at_call = self_d.disable_fuzzy_search_fm
        end,
    }
    local sq = { ui = { dictionary = dict }, _stickyLookup = S._stickyLookup }
    sq:_stickyLookup("Al-Baqarah 30")
    eq(dict._looked, "Al-Baqarah 30", "sticky: the lookup fired")
    eq(next(disarmed_msg.key_events) == nil
        and next(disarmed_msg.ges_events) == nil, true,
        "sticky: progress message disarmed for the requested lookup")
    -- Round 8 (owner phone repro): programmatic keys are exact by
    -- construction; fuzzy sdcv scanned whole dict indexes on misses
    eq(dict._fuzzy_at_call == true and dict._fuzzy_fm_at_call == true,
        true, "sticky: programmatic lookups run exact-only (round 8)")
    eq(dict.disable_fuzzy_search == nil
        and dict.disable_fuzzy_search_fm == nil, true,
        "sticky: the user's own fuzzy setting restored after the call")
    dict:showLookupInfo("x")
    eq(dict.lookup_progress_msg.ges_events.TapClose ~= nil, true,
        "sticky: stock showLookupInfo restored after the call")
    -- all four programmatic popup routes ride it
    local msrc5 = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local n_sticky = 0
    for _ in msrc5:gmatch("self:_stickyLookup%(") do
        n_sticky = n_sticky + 1
    end
    eq(n_sticky, 4, "sticky: ayah popup + overview + both in-popup navs")
    -- Another plugin's function on the dictionary OBJECT (an assistant's
    -- "dictionary bypass" replaces onLookupWord there and sends the word
    -- to its own action): the plugin's own keys go to KOReader's lookup,
    -- taken from the module. Control: without the module in reach the
    -- object's function is what gets called (the lines before this block).
    local MODULE = "apps/reader/modules/readerdictionary"
    local kept_module = package.loaded[MODULE]
    local got = {}
    local class = {
        showLookupInfo = function() end,
        onLookupWord = function(self_d, key) got.module = key end,
    }
    package.loaded[MODULE] = class
    local taken = setmetatable({
        onLookupWord = function(self_d, key) got.object = key; return true end,
    }, { __index = class })
    local sq2 = { ui = { dictionary = taken }, _stickyLookup = S._stickyLookup }
    sq2:_stickyLookup("Al-Baqarah 255")
    package.loaded[MODULE] = kept_module
    eq(got.module, "Al-Baqarah 255", "sticky: the key goes to KOReader's own lookup, from its module")
    eq(got.object, nil, "sticky: a function another plugin put on the dictionary object is not asked")
end

-- _ayahDictKeys + _rawDefinition (extracted live): the dict-key
-- convention and the one-call candidate-list fetch
local kchunk = "local SURAH_NAMES = { [2] = 'Al-Baqarah' }\nlocal Quran = {}\n"
    .. extract("--- Dictionary key candidates for S:A",
               "--- Whether the full-screen")
    .. "\nreturn Quran\n"
local K = assert(loadstring(kchunk))()
local kq = { _ayahDictKeys = K._ayahDictKeys, _rawDefinition = K._rawDefinition }
local dkeys = kq:_ayahDictKeys(2, 255)
eq(dkeys[1], "Al-Baqarah 255", "dictkeys: surah-name headword first (the indexed form)")
eq(dkeys[2], "002:255", "dictkeys: zero-padded numeric candidate second")
eq(kq:_ayahDictKeys(3, 5)[1], "003:005", "dictkeys: numeric only when name unknown")
local seen_words, seen_dicts
kq.ui = { dictionary = { rawSdcv = function(_, words, dicts, _fuzzy, _msg)
    seen_words, seen_dicts = words, dicts
    return false, { {}, { { definition = "" }, { definition = "HIT" } } }
end } }
eq(kq:_rawDefinition("Dict A", { "k1", "k2" }), "HIT",
    "rawdef: later candidate's non-empty definition wins")
eq(#seen_words, 2, "rawdef: all candidates in one sdcv call")
eq(seen_dicts[1], "Dict A", "rawdef: dict-name filter passed")
kq.ui.dictionary.rawSdcv = function() return true, nil end
eq(kq:_rawDefinition("Dict A", { "k" }), nil, "rawdef: cancelled -> nil")
kq.ui.dictionary.rawSdcv = function(_, words)
    seen_words = words
    return false, { { { definition = "D" } } }
end
eq(kq:_rawDefinition("Dict A", "solo"), "D", "rawdef: plain-string key accepted")
eq(seen_words[1], "solo", "rawdef: string key wrapped to a list")

-- Every qul ayah reference routes to the unified ayah page (design D4:
-- the jump/read ButtonDialog is retired)
package.preload["ui/widget/buttondialog"] = function()
    return { new = function(_, spec) return spec end }
end
package.loaded["ui/widget/buttondialog"] = nil
if have_qul and sq3_ok then
    local dq = {
        surahName = function(_, s) return "Surah" .. s end,
        _qul_mod = nil, path = DATA_DIR,
    }
    local QQ2 = dofile(PLUGIN_DIR .. "/quran_qul.lua")
    local nav_items, uap_route
    local fb = {
        quran = dq,
        navigateForward = function(_, _title, items) nav_items = items end,
        showAyahPage = function(_, s, a) uap_route = s .. ":" .. a end,
    }
    local qconn2 = QQ2.openPath(qul_db)
    eq(qconn2 ~= nil, true, "uap-route: qul db reopened")
    QQ2.showSimilar(fb, 1, 1)
    eq(nav_items ~= nil and #nav_items > 0, true, "uap-route: similar items built")
    -- similarFor is bidirectional now — pin the ROUTING of the 27:30
    -- item, not its list position (reverse pairs may outrank it)
    local sim_item
    for _i, it in ipairs(nav_items) do
        if it.text and it.text:find("27:30", 1, true) then sim_item = it end
    end
    eq(sim_item ~= nil, true, "uap-route: the 27:30 pair is listed")
    sim_item.callback()
    eq(uap_route, "27:30", "uap-route: similar item opens the unified ayah page")
    -- owner 2026-07-26: similar rows show the ayah's ORIGINAL text,
    -- never a translation preview (translations live in the pair view);
    -- the locus moves to the count column beside the score
    dq._textModule = function()
        return {
            ensureDb = function() return true end,
            ayah = function(_c, _r, s2, a2)
                return { text = "ar" .. s2 .. ":" .. a2 .. " w2 w3 w4" }
            end,
        }
    end
    local keep_cxm = fb.connectionsModule
    fb.connectionsModule = nil
    QQ2.showSimilar(fb, 1, 1)
    local prev_item
    for _i, it in ipairs(nav_items) do
        if it.mandatory and tostring(it.mandatory):find("27:30", 1, true) then
            prev_item = it
        end
    end
    eq(prev_item ~= nil and prev_item.text:find("ar27:30", 1, true) ~= nil,
        true, "sim-rows: the row shows the ayah's own text, no translation")
    eq(tostring(prev_item.mandatory):find("%%") ~= nil, true,
        "sim-rows: locus + score share the count column")
    fb.connectionsModule = keep_cxm
    dq._textModule = nil

    -- Dense rows + the unified PAIR view (owner 2026-07-18 part 2 —
    -- D-R3-14 display half): real text + connections dbs, seeded via
    -- openPath (findDb needs the lfs stub; the pins don't)
    local have_txt2 = io.open(DATA_ROOT .. "/data/text-v1.sqlite")
    if have_txt2 then have_txt2:close() end
    local have_cx2 = io.open(DATA_ROOT .. "/data/connections-v1.sqlite")
    if have_cx2 then have_cx2:close() end
    if have_txt2 and have_cx2 then
        local QT3 = dofile(PLUGIN_DIR .. "/quran_text.lua")
        local QC3 = dofile(PLUGIN_DIR .. "/quran_connections.lua")
        eq(QT3.openPath(DATA_ROOT .. "/data/text-v1.sqlite") ~= nil, true,
            "dense-sim: text db seeded")
        eq(QC3.openPath(DATA_ROOT .. "/data/connections-v1.sqlite") ~= nil, true,
            "dense-sim: connections db seeded")
        dq._textModule = function() return QT3 end
        fb.connectionsModule = function() return QC3 end
        local simspec
        dq._readerModule = function()
            return { show = function(spec) simspec = spec end }
        end
        QQ2.showSimilar(fb, 1, 1)
        local dense_item
        for _i, it in ipairs(nav_items) do
            if it.mandatory and tostring(it.mandatory):find("27:30", 1, true) then
                dense_item = it
            end
        end
        eq(dense_item ~= nil, true, "dense-sim: 27:30 row present")
        eq(dense_item.text:find("﴿", 1, true) ~= nil, true,
            "dense-sim: row carries the shared-wording snippet")
        dense_item.callback()
        eq(simspec ~= nil, true, "dense-sim: tap opens the pair view")
        eq(simspec.kind, "simpair", "dense-sim: pair-view hop identity")
        eq(simspec.title:find("1:1", 1, true) ~= nil
            and simspec.title:find("27:30", 1, true) ~= nil, true,
            "dense-sim: pair view titled with both loci")
        eq(simspec.text:find("Matched wording · 80%", 1, true) ~= nil, true,
            "dense-sim: similarity % leads the meta line")
        eq(simspec.text:find("\239\191\178", 1, true) ~= nil, true,
            "dense-sim: bold-marked overlap in the pair text")
        eq(simspec.text:find("﴿", 1, true), nil,
            "dense-sim: no bracket marks in the PTF pair text")
        eq(#simspec.extra_buttons, 2, "dense-sim: two Open buttons")
        uap_route = nil
        simspec.extra_buttons[2].callback()
        eq(uap_route, "27:30", "dense-sim: Open lands on the pair ayah page")

        -- Phrase occurrences: Arabic only (owner 2026-07-26), the phrase
        -- IN its ayah, ornate-marked, locus in the right column
        local nav_title2, nav_opts2
        fb.navigateForward = function(_, t2, items, _f2, o2)
            nav_title2, nav_items, nav_opts2 = t2, items, o2
        end
        QQ2.showMutashabihat(fb, 2, 23)
        -- ND-12: nested variants consolidated (2 raw groups, 1 row)
        eq(#nav_items, 1, "dense-phr: 2:23's phrase groups listed consolidated")
        nav_items[1].callback()
        eq(nav_title2:find("×", 1, true) ~= nil, true,
            "dense-phr: occurrence screen titled phrase ×count")
        eq(nav_opts2 and nav_opts2.multiline, true,
            "dense-phr: occurrence rows two-line")
        local n_ctx, n_locus = 0, 0
        for _i, it in ipairs(nav_items) do
            if it.text and it.text:find("﴿", 1, true) then
                n_ctx = n_ctx + 1
            end
            if it.mandatory and it.mandatory:find("^%d+:%d+$") then
                n_locus = n_locus + 1
            end
        end
        eq(n_ctx, #nav_items,
            "dense-phr: every occurrence shows the phrase in context")
        eq(n_locus, #nav_items,
            "dense-phr: every occurrence row carries its locus")
        -- occurrence tap = the comparison PAIR view (anchor ↔ tapped),
        -- not a bare ayah jump (owner 2026-07-18 report)
        simspec = nil
        nav_items[1].callback()
        eq(simspec ~= nil and simspec.kind == "phrpair", true,
            "dense-phr: occurrence tap opens the comparison pair view")
        eq(simspec.title:find("↔", 1, true) ~= nil, true,
            "dense-phr: pair view titled with the bare pair")
        eq(simspec.text:find("\239\191\178", 1, true) ~= nil, true,
            "dense-phr: the phrase bold-marked in the pair text")
        uap_route = nil
        simspec.extra_buttons[2].callback()
        eq(uap_route ~= nil, true,
            "dense-phr: Open button lands the ayah page")

        -- translations roster (owner 2026-07-18: multi-translation
        -- package; enable/disable + sort settings)
        local tc3 = select(1, QT3.ensureDb(dq))
        local all_t = QT3.allTranslations(tc3)
        eq(#all_t >= 7, true,
            "roster: multi-translation package (7 English shipped)")
        local en1 = QT3.enabledTranslations(dq, tc3, 1, 6)
        eq(en1[1].trans_id, "en-sahih",
            "roster: default order leads with Saheeh International")
        -- one off by default since 2026-12-11: the English Al-Mukhtasar,
        -- until its text is whole
        local mukh_in = false
        for _i, t2 in ipairs(en1) do
            if t2.trans_id == "en-mukhtasar" then mukh_in = true end
        end
        eq(#en1 == #all_t - 1 and not mukh_in, true,
            "roster: by default only the English Al-Mukhtasar is off")
        local ros = QT3.applyRoster(
            { { trans_id = "a" }, { trans_id = "b" }, { trans_id = "c" } },
            { b = true }, { "c" })
        eq(#ros, 2, "roster: off-set filters")
        eq(ros[1].trans_id .. ros[2].trans_id, "ca",
            "roster: order list leads, rest keep db order")
        dq.settings = {
            readSetting = function(_, k)
                if k == "translations_off" then
                    return { ["en-sahih"] = true }
                elseif k == "translations_order" then
                    return { "en-khattab" }
                end
            end,
        }
        local en2 = QT3.enabledTranslations(dq, tc3, 1, 6)
        eq(en2[1].trans_id, "en-khattab", "roster: order setting honored")
        local sahih_off = true
        for _i, t2 in ipairs(en2) do
            if t2.trans_id == "en-sahih" then sahih_off = false end
        end
        eq(sahih_off, true, "roster: off setting honored")
        dq.settings = nil
        dq._textModule = nil
        dq._readerModule = nil
        fb.connectionsModule = nil
    else
        harness.skip("dense-sim tests (data/ text or connections db missing)")
    end
else
    harness.skip("uap-route tests (qul build or sqlite binding unavailable)")
end

-- Global search (Wave S): FTS queries + the browser flow (text db real)
if have_text and sq3_ok then
    local SQ3s = require("lua-ljsqlite3/init")
    local sconn = SQ3s.open(text_db, "ro")
    local QNs = dofile(PLUGIN_DIR .. "/quran_norm.lua")
    local QTs = dofile(PLUGIN_DIR .. "/quran_text.lua")
    local fq = QNs.norm("\216\168\216\179\217\133 \216\167\217\132\217\132\217\135")  -- بسم الله
    local ah = QTs.searchAyahText(sconn, fq, 20)
    local has11 = false
    for _i, h in ipairs(ah) do
        if h.surah == 1 and h.ayah == 1 then has11 = true end
    end
    eq(has11, true, "search: arabic FTS finds 1:1")
    eq(ah[1].text ~= "", true, "search: ayah hit carries display text")
    local eh = QTs.searchTranslation(sconn, "entirely merciful", 20)
    local ehas11 = false
    for _i, h in ipairs(eh) do
        if h.surah == 1 and h.ayah == 1 then ehas11 = true end
    end
    eq(ehas11, true, "search: english FTS finds 1:1")
    sconn:close()

    -- browser flow: root Search → InputDialog → grouped results → UAP
    local search_input = { q = "" }
    package.preload["ui/widget/inputdialog"] = function()
        return { new = function(_, spec)
            spec.getInputText = function() return search_input.q end
            return spec
        end }
    end
    package.loaded["ui/widget/inputdialog"] = nil
    fake_fs = { [DATA_DIR] = "directory", [text_db] = "file" }
    local bq_search = {
        _is_quran_book = true,
        path = DATA_DIR,
        ui = { document = mk_dom_doc(32.7), handleEvent = function() end,
               dictionary = { enabled_dict_names = {} } },
        bookAyahCount = function(_, s2) return s2 == 77 and 50 or 20 end,
        _findSurahForPage = function(_, _) return 77 end,
        _warshToHafs = function(_, _s2, a2) return a2 end,
        _hafsToWarsh = function(_, _s2, a2) return a2 end,
        surahName = function(_, s2) return "Surah" .. s2 end,
        surahNameArabic = function(_, s2) return "AR" .. s2 end,
        juzBoundary = function(_, j) return (j <= 30) and 2 or nil, 100 + j end,
        openAyahPopup = function() end,
        openSurahOverviewPopup = function() end,
    }
    bq_search.ui.document.getCurrentPage = function() return 580 end
    -- path="data" lets findDb locate the staged sqlite through the fake
    -- fs, but module siblings live in the plugin dir — pre-seed the
    -- loadSibling caches with real module instances
    bq_search._norm_mod = dofile(PLUGIN_DIR .. "/quran_norm.lua")
    bq_search._text_mod = dofile(PLUGIN_DIR .. "/quran_text.lua")
    QB.show(bq_search, QA)
    local menu_obj = _shown
    _shown.item_table[2].callback()  -- Search → InputDialog (stub)
    search_input.q = "entirely merciful"
    _shown.buttons[1][2].callback()  -- Search button
    local res_items = menu_obj.item_table
    eq(menu_obj.title:find("entirely merciful", 1, true) ~= nil, true,
        "search: results title carries the query")
    eq(res_items[1].text, "Search again", "search: retry row first")
    local first_hit
    for _i, it in ipairs(res_items) do
        if it.text:find("^1:1 ") then first_hit = it break end
    end
    eq(first_hit ~= nil, true, "search: 1:1 hit listed")
    first_hit.callback()
    eq(menu_obj.title, "Surah1 1:1", "search: hit routes to the unified ayah page")
else
    harness.skip("search tests (staged extract or sqlite binding unavailable)")
end

-- quran_marks (D-R2-5): layer queries against the real qul build,
-- page resolution + cache, grayscale painters
do
package.preload["ffi/blitbuffer"] = package.preload["ffi/blitbuffer"]
    or function() return { COLOR_DARK_GRAY = "dg" } end
package.loaded["ffi/blitbuffer"] = nil
local QM = dofile(PLUGIN_DIR .. "/quran_marks.lua")
if have_qul and sq3_ok then
    local QQm = dofile(PLUGIN_DIR .. "/quran_qul.lua")
    local mconn = QQm.openPath(qul_db)
    eq(mconn ~= nil, true, "marks: qul db opened")
    -- ground truth rows straight off the extract
    local function firstRow(sql)
        local stmt = mconn:prepare(sql)
        local r = stmt:step()
        stmt:close()
        return r
    end
    local pr = firstRow("SELECT surah, ayah FROM phrase_occ LIMIT 1")
    local ps_s, ps_a = tonumber(pr[1]), tonumber(pr[2])
    local mset = QM.layerAyahs(mconn, "mutashabihat", ps_s, ps_a, ps_a)
    eq(mset[ps_a], true, "marks: mutashabihat layer finds a phrase_occ row")
    local tr = firstRow("SELECT surah, ayah_from FROM theme LIMIT 1")
    local th_s, th_a = tonumber(tr[1]), tonumber(tr[2])
    eq(QM.layerAyahs(mconn, "themes", th_s, th_a, th_a)[th_a], true,
        "marks: themes layer finds a span start")
    eq(QM.layerAyahs(mconn, "similar", 27, 30, 30)[30], true,
        "marks: similar layer catches the m_-side of a pair (1:1↔27:30)")
    -- browser parity (owner repro: 79:19 marked but browser empty):
    -- similarFor now answers from EITHER side of a pair
    local rev = QQm.similarFor(mconn, 27, 30)
    local rev_hit = false
    for _i, p in ipairs(rev) do
        if p.surah == 1 and p.ayah == 1 then rev_hit = true end
    end
    eq(rev_hit, true,
        "marks: similarFor answers from the m_-side (browser parity)")
    -- similar-ayah strength floor (owner 2026-07-17: 79:19↔79:44 is a
    -- weak score-60 wording match — QUL matching-ayah, not semantics)
    eq(#QQm.similarFor(mconn, 79, 19), 1,
        "similar: weak pair listed with no floor")
    eq(#QQm.similarFor(mconn, 79, 19, 80), 0,
        "similar: strict floor drops the weak 79:19 pair")
    eq(QM.layerAyahs(mconn, "similar", 79, 19, 19, 80)[19], nil,
        "marks: strict floor unmarks 79:19")
    eq(QM.layerAyahs(mconn, "similar", 79, 19, 19)[19], true,
        "marks: no floor keeps it")
    eq(QQm.countsFor(mconn, 79, 19, 80).similar, 0,
        "counts: strict floor zeroes 79:19's similar count")
    eq(QQm.countsFor(mconn, 79, 19).similar, 1,
        "counts: no floor counts the weak pair")
    eq(QQm.similarMinScore({}), 80, "similar: floor defaults strict")
    eq(QQm.similarMinScore({ settings = {
        readSetting = function(_, _k, _d) return 0 end } }), 0,
        "similar: floor honors the setting")
    eq(next(QM.layerAyahs(mconn, "nope", 1, 1, 7)), nil,
        "marks: unknown layer yields nothing")

    -- marksForPage: fake reader over the real db — resolution + cache
    local ms_settings = { marks_mutashabihat = true }
    local ms_range = { ps_s, ps_a, ps_a }
    local msq
    msq = {
        settings = {
            isTrue = function(_, k) return ms_settings[k] == true end,
            readSetting = function(_, k, d)
                if ms_settings[k] == nil then return d end
                return ms_settings[k]
            end,
            saveSetting = function(_, k, v) ms_settings[k] = v end,
            flush = function() end,
        },
        ui = { document = {
            getCurrentPage = function() return 42 end,
            getXPointer = function() return "/xp42" end,
        } },
        _actionsModule = function()
            return { visibleAyahRange = function()
                return ms_range[1], ms_range[2], ms_range[3]
            end }
        end,
        _qulModule = function()
            return { ensureDb = function() return mconn end }
        end,
    }
    local mk = QM.marksForPage(msq)
    eq(mk ~= nil and mk.surah == ps_s, true, "marks-page: surah resolved")
    eq(mk.ayahs[ps_a][1], "mutashabihat", "marks-page: layer attributed")
    eq(QM.marksForPage(msq) == mk, true, "marks-page: cached per page")
    QM.setEnabled(msq, "mutashabihat", false)
    eq(QM.marksForPage(msq), nil, "marks-page: toggle off invalidates -> nothing")
    QM.setEnabled(msq, "similar", true)
    ms_range = { 27, 30, 30 }
    eq(QM.marksForPage(msq).ayahs[30][1], "similar",
        "marks-page: second layer resolves after invalidation")
    eq(QM.anyEnabled(msq), true, "marks: anyEnabled sees the toggle")
    eq(QM.styleFor(msq, "similar"), "underline",
        "marks: per-layer default style")
    QM.setStyle(msq, "similar", "gutter")
    eq(QM.styleFor(msq, "similar"), "gutter", "marks: style override saved")
else
    harness.skip("marks db tests (qul build or sqlite binding unavailable)")
end

-- painters are pure over fake boxes (two words on one line, one below)
local mb_boxes = {
    { x0 = 10, y0 = 100, x1 = 60, y1 = 120 },
    { x0 = 70, y0 = 102, x1 = 130, y1 = 118 },
    { x0 = 10, y0 = 140, x1 = 90, y1 = 160 },
}
local bands = QM.lineBands(mb_boxes)
eq(#bands, 2, "marks-paint: boxes merge into per-line bands")
eq(bands[1].y0 == 100 and bands[1].y1 == 120, true,
    "marks-paint: band spans the union of its boxes")
local lit, rects = 0, {}
local mb_bb = {
    lightenRect = function() lit = lit + 1 end,
    paintRect = function(_, px, py, pw, ph, color)
        table.insert(rects, { px, py, pw, ph, color })
    end,
}
QM.paintBoxes(mb_bb, 0, 0, mb_boxes, "lighten")
eq(lit, 3, "marks-paint: lighten touches every word box")
QM.paintBoxes(mb_bb, 0, 0, mb_boxes, "underline")
eq(#rects, 3, "marks-paint: underline = one rule per box")
eq(rects[1][2], 119, "marks-paint: rule sits at the box baseline")
rects = {}
QM.paintBoxes(mb_bb, 0, 0, mb_boxes, "gutter")
eq(#rects, 2, "marks-paint: gutter = one margin bar per line band")
local mb_g = QM.gutterGeom()
eq(rects[1][1] == mb_g.inset and rects[1][3] == mb_g.width, true,
    "marks-paint: gutter bar at the scaled inset (R3-F7, was x=2 raw)")
eq(mb_g.inset >= 10, true, "marks-paint: inset clear of e-reader bezels")
eq(#QM.lineBands({
    { x0 = 0, y0 = 100, x1 = 5, y1 = 110 },
    { x0 = 0, y0 = 130, x1 = 5, y1 = 140 },
    { x0 = 0, y0 = 105, x1 = 5, y1 = 135 },  -- bridges both bands
}), 1, "marks-paint: bridging box merges bands (no double gutter)")

-- review fixes: an enabled layer WITHOUT the qul package must not
-- re-scan on every paint (negative memoization, retried on invalidate)
local nm_settings = { marks_mutashabihat = true }
local nm_scans = 0
local nmq = {
    settings = {
        isTrue = function(_, k) return nm_settings[k] == true end,
        readSetting = function(_, k, d)
            if nm_settings[k] == nil then return d end
            return nm_settings[k]
        end,
        saveSetting = function(_, k, v) nm_settings[k] = v end,
        flush = function() end,
    },
    ui = { document = {
        getCurrentPage = function() return 7 end,
        getXPointer = function() return "/p7" end,
    } },
    _actionsModule = function()
        return { visibleAyahRange = function() return 1, 1, 7 end }
    end,
    _qulModule = function()
        return { ensureDb = function() nm_scans = nm_scans + 1 end }
    end,
}
eq(QM.marksForPage(nmq), nil, "marks-nodb: no package -> nothing marked")
QM.marksForPage(nmq)
nmq.ui.document.getCurrentPage = function() return 8 end
QM.marksForPage(nmq)
eq(nm_scans, 1, "marks-nodb: db absence memoized across pages (one scan)")
QM.invalidate(nmq)
QM.marksForPage(nmq)
eq(nm_scans, 2, "marks-nodb: invalidate retries the scan once")

-- live-app API: CreDocument exposes getScreenBoxesFromPositions
-- (Geom {x,y,w,h}) — normalized back to {x0,y0,x1,y1} (the raw-engine
-- path is exercised in the cre block below)
local wq = {
    ui = { document = {
        getScreenBoxesFromPositions = function(_, _r0, _r1, _seg)
            return { { x = 10, y = 20, w = 30, h = 12 },
                     { x = 0, y = 0, w = 0, h = 0 } }  -- degenerate: dropped
        end,
    } },
    _actionsModule = function()
        return {
            anchorConvention = function() return "start" end,
            resolveAnchorRef = function(_, s, a)
                return "#" .. s .. ":" .. tostring(a)
            end,
        }
    end,
}
local wb = QM.ayahBoxes(wq, 2, 5)
eq(#wb, 1, "marks-boxes: wrapper geoms normalized, degenerate dropped")
eq(wb[1].x0 == 10 and wb[1].x1 == 40 and wb[1].y1 == 32, true,
    "marks-boxes: Geom {x,y,w,h} -> {x0,y0,x1,y1}")

-- scroll mode: the overlay stands down before any resolution
local sc_pages = 0
local scq = {
    settings = nmq.settings,
    ui = {
        view = { view_mode = "scroll" },
        document = {
            getCurrentPage = function()
                sc_pages = sc_pages + 1
                return 1
            end,
            getXPointer = function() return "/x" end,
        },
    },
}
QM.drawMarks(scq, {}, 0, 0)
eq(sc_pages, 0, "marks-scroll: scroll mode skips resolution entirely")
end

-- quran_ayahpopup (D-R2-9): the ayah card — rows, routing, lead landing
do
local QAP = dofile(PLUGIN_DIR .. "/quran_ayahpopup.lua")

-- M2 quick view ROLLED BACK (owner judgment 2026-07-18): the compact
-- preview machinery is gone — Similar/phrases are browser-only
-- full-screen surfaces (dense landing = D-R4-6)
eq(QAP.similarQuickText, nil, "m2-rollback: quick-text body removed")
eq(QAP.showSimilarQuick, nil, "m2-rollback: quick-view popup removed")

-- ND-19: the card's surface spec rides the shared organizer machinery
-- (quran_actions._surf*) under its own settings keys
do
    local cset = {}
    local sq = { settings = {
        isTrue = function(_, k) return cset[k] == true end,
        nilOrTrue = function(_, k) return cset[k] ~= false end,
        readSetting = function(_, k) return cset[k] end,
        saveSetting = function(_, k, v) cset[k] = v end,
        delSetting = function(_, k) cset[k] = nil end,
        flush = function() end,
    } }
    local spec = QAP.cardSpec()
    eq(spec.prefix, "quran_card", "card-surf: own settings prefix")
    local order = QA._surfOrder(sq, spec)
    eq(table.concat(order, ","), table.concat(QAP.CARD_ORDER, ","),
        "card-surf: default order = CARD_ORDER")
    eq(order[4], "irab", "card-surf: I'rab is a first-class card item")
    QA._surfMove(sq, spec, "ayah_page", "up")
    eq(type(cset.quran_card_order), "table",
        "card-surf: reorder persists under quran_card_order")
    eq(QAP.CARD_ORDER[#QAP.CARD_ORDER], "ayah_page",
        "card-surf: the canonical order is copy-safe (move mutates a copy)")
    QA._surfToggle(sq, spec, "themes")
    eq(cset.quran_card_show_themes, false, "card-surf: toggle persists per item")
    QA._surfReset(sq, spec)
    eq(cset.quran_card_order, nil, "card-surf: reset clears the order")
    eq(cset.quran_card_show_themes, nil, "card-surf: reset clears visibility")
end

if have_qul and sq3_ok then
    local QQc = dofile(PLUGIN_DIR .. "/quran_qul.lua")
    local cconn = QQc.openPath(qul_db)
    local qul_stub = setmetatable({ ensureDb = function() return cconn end },
        { __index = QQc })
    local cap_log = {}
    local cardq = {
        surahName = function(_, s) return "Surah" .. s end,
        _qulModule = function() return qul_stub end,
        _actionsModule = function()
            return { showBrowser = function(_q, land)
                land({ qulModule = function() return {
                    showSimilar = function(_, s, a)
                        table.insert(cap_log, "sim:" .. s .. ":" .. a) end,
                    showThemesFor = function(_, s, a)
                        table.insert(cap_log, "th:" .. s .. ":" .. a) end,
                    showMutashabihat = function(_, s, a)
                        table.insert(cap_log, "ph:" .. s .. ":" .. a) end,
                    showTopicsFor = function(_, s, a)
                        table.insert(cap_log, "tp:" .. s .. ":" .. a) end,
                } end })
            end }
        end,
        _readerModule = function()
            return { showAyah = function(_q, s, a, _o)
                table.insert(cap_log, "read:" .. s .. ":" .. a)
                return true
            end }
        end,
        _textModule = function()
            return { ensureDb = function() return true end }
        end,
        _marksModule = function() return nil end,
        canReaderTafsir = function() return false end,
        openBrowserAtAyah = function(_, s, a)
            table.insert(cap_log, "uap:" .. s .. ":" .. a)
        end,
    }
    eq(QAP.show(cardq, 1, 1), true, "card: shows for 1:1")
    local cd = _shown
    local function findBtn(pat)
        for _i, r in ipairs(cd.buttons) do
            for _j, b in ipairs(r) do
                if b.text and b.text:find(pat, 1, true) then return b end
            end
        end
    end
    eq(cd.title, "Surah1 1:1", "card: titled with the ayah")
    eq(findBtn("Translations") ~= nil, true, "card: Translations row (text package present, D-R3-3)")
    eq(findBtn("Tafsir"), nil, "card: no Tafsir row without a tafsir path")
    local simbtn = findBtn("Similar ayahs (")
    eq(simbtn ~= nil and simbtn.enabled, true,
        "card: similar count row live (bidirectional count)")
    -- Similar lands the browser list DIRECTLY like every other
    -- connection row (M2 quick view rolled back, owner 2026-07-18)
    simbtn.callback()
    eq(cap_log[#cap_log], "sim:1:1",
        "card: similar row lands the browser list (D-R3-12)")
    findBtn("Translations").callback()
    eq(cap_log[#cap_log], "read:1:1", "card: Translations row opens the Reader")
    eq(findBtn("Ayah page") ~= nil, true, "card: full ayah page row")
    findBtn("Ayah page").callback()
    eq(cap_log[#cap_log], "uap:1:1", "card: ayah page row routes to the UAP")

    -- D-R3-5 STABLE CARD: the lead machinery is GONE — the card presents
    -- the same four counted rows, same order, marked or not (marked
    -- state lives only in the in-book mark itself)
    eq(QAP.leadFor, nil, "card: entry-point lead machinery removed (D-R3-5)")
    local function cardShape(d)
        local t = {}
        for _i, r in ipairs(d.buttons) do
            for _j, b in ipairs(r) do table.insert(t, b.text) end
        end
        return table.concat(t, "|")
    end
    local base_shape = cardShape(cd)
    eq(base_shape:find("Similar ayahs %(.-|Themes %(.-|Repeated phrases %(.-|Topics %(")
        ~= nil, true, "card: four counted rows, fixed order (D-R3-5)")
    -- D-R3-12: every connection row lands the per-kind browser LIST
    -- (siblings never lost — no direct single-connection opens)
    cap_log = {}
    findBtn("Themes (").callback()
    findBtn("Repeated phrases (").callback()
    findBtn("Topics (").callback()
    eq(table.concat(cap_log, ","), "th:1:1,ph:1:1,tp:1:1",
        "card: themes/phrases/topics land the per-kind lists (D-R3-12)")
    -- a marked ayah changes NOTHING: the card never consults the marks
    -- module and renders the identical shape
    cardq._marksModule = function()
        error("card must not consult marks (D-R3-5 stable card)")
    end
    eq(QAP.show(cardq, 1, 1), true, "card: shows with marks layer active")
    eq(cardShape(_shown), base_shape,
        "card: marked-state shape identical to unmarked (stable card)")

    -- ND-19 (owner 2026-07-25/27): the organizer-style card — titled
    -- dialog (X close, gear → organizer), user-organized roster, and
    -- I'rab as its own per-resource row. Drives the REAL actions
    -- module (composed over the capture stub), so the titled path and
    -- the shared surface machinery run end to end.
    local cset = {}
    local otr_log = {}
    local act2
    local cardq2 = {
        surahName = function(_, s) return "Surah" .. s end,
        _qulModule = function() return qul_stub end,
        _actionsModule = function() return act2 end,
        _readerModule = function()
            return { showAyah = function() return true end }
        end,
        _textModule = function()
            return { ensureDb = function() return true end }
        end,
        canReaderTafsir = function() return true end,
        openTafsirReader = function(_, s, a, opts)
            table.insert(otr_log,
                tostring(opts and opts.dict) .. ":" .. s .. ":" .. a)
        end,
        openBrowserAtAyah = function() end,
        ui = { dictionary = { enabled_dict_names = { "Quran I'rab" } } },
        settings = {
            isTrue = function(_, k) return cset[k] == true end,
            nilOrTrue = function(_, k) return cset[k] ~= false end,
            readSetting = function(_, k) return cset[k] end,
            saveSetting = function(_, k, v) cset[k] = v end,
            delSetting = function(_, k) cset[k] = nil end,
            flush = function() end,
        },
    }
    act2 = setmetatable({
        showBrowser = function(_q, land)
            land({ qulModule = function() return {
                showSimilar = function() end, showThemesFor = function() end,
                showMutashabihat = function() end, showTopicsFor = function() end,
            } end })
        end,
    }, { __index = QA })
    eq(QAP.show(cardq2, 2, 5), true, "card19: shows on the titled path")
    local td = _shown
    eq(td.title, "Surah2 2:5", "card19: titled with the ayah")
    eq(type(td.left_icon_tap_callback), "function",
        "card19: gear present (organizer door)")
    eq(type(td.close_callback), "function", "card19: X close present")
    local function findIn(d, pat)
        for _i, r in ipairs(d.buttons) do
            for _j, b in ipairs(r) do
                if b.text and b.text:find(pat, 1, true) then return b end
            end
        end
    end
    eq(findIn(td, "Close"), nil, "card19: no Close cell (X replaces it)")
    local irab_btn = findIn(td, "I'rab")
    eq(irab_btn ~= nil, true, "card19: I'rab per-resource row (ND-19)")
    irab_btn.callback()
    eq(otr_log[#otr_log], "Quran I'rab:2:5",
        "card19: I'rab routes through the reader with its own dict")
    -- organizer setting hides a row; stored order is honored
    cset.quran_card_show_themes = false
    cset.quran_card_order = { "ayah_page", "translations", "irab" }
    QAP.show(cardq2, 2, 5)
    eq(findIn(_shown, "Themes"), nil, "card19: organizer-hidden row drops out")
    eq(_shown.buttons[1][1].text:find("Ayah page", 1, true) ~= nil, true,
        "card19: stored order is honored (ayah page first)")
    cset.quran_card_show_themes = nil
    cset.quran_card_order = nil
    -- gear opens the card organizer (fullscreen menu, card title/items)
    QAP.show(cardq2, 2, 5)
    _shown.left_icon_tap_callback()
    local org19 = _shown
    eq(org19.title:find("Ayah card items", 1, true) ~= nil, true,
        "card19: gear lands the card organizer")
    local seen_irab
    for _i, it in ipairs(org19.item_table) do
        if it.item_id == "irab" then seen_irab = it end
    end
    eq(seen_irab ~= nil, true, "card19: organizer lists the I'rab item")
    seen_irab.callback()
    eq(cset.quran_card_show_irab, false,
        "card19: organizer tap toggles a card item off")
    cset.quran_card_show_irab = nil
else
    harness.skip("ayah-card tests (qul build or sqlite binding unavailable)")
end
end

-- ND-20 deep-link routing: openWordStudy re-extracted (the top-of-file
-- REG local is out of scope here) — every route pushes the browser
-- word-study LANDING page beneath its target, so ← lands one level up;
-- the grammar target opens the MASAQ view OVER the landing
do
    local wschunk = "local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("--- ND-20 (owner 2026-07-26): the word-study door",
                   "--- Open the MASAQ word view")
        .. "\nreturn Quran\n"
    local WS = assert(loadstring(wschunk))()
    local land_log, masaq_wid, masaq_bl2, fake_browser
    local wsq = {
        openWordStudy = WS.openWordStudy,
        openMasaqWord = function(_, wid, bl) masaq_wid, masaq_bl2 = wid, bl end,
        _actionsModule = function()
            return { showBrowser = function(_q, land)
                if land then land(fake_browser) end
            end }
        end,
    }
    local function freshBrowser()
        land_log = {}
        fake_browser = {
            backLabel = function() return "\226\134\144" end,   -- ←
            showWordStudy = function(_, root, wid, surface)
                land_log[#land_log + 1] = { "landing", root, wid, surface }
            end,
            rootsModule = function() return {
                showRoot = function(_, root, o)
                    land_log[#land_log + 1] = { "root", root, o and o.word_id }
                end,
                showOccurrences = function(_, root)
                    land_log[#land_log + 1] = { "occ", root }
                end,
            } end,
        }
    end
    freshBrowser()
    wsq:openWordStudy("عذب", 2255005, "عَذَابِ", "root")
    eq(#land_log, 2, "wsroute: landing pushed beneath the root screen")
    eq(land_log[1][1], "landing", "wsroute: landing goes FIRST (← lands on it)")
    eq(land_log[1][2], "عذب", "wsroute: landing gets the root")
    eq(land_log[1][4], "عَذَابِ", "wsroute: landing gets the surface")
    eq(land_log[2][1], "root", "wsroute: then the root explorer")
    eq(land_log[2][3], 2255005, "wsroute: B2 word_id rides to the root landing")
    freshBrowser()
    wsq:openWordStudy("عذب", nil, "w", "occurrences")
    eq(land_log[2] and land_log[2][1], "occ",
        "wsroute: occurrences target lands the occurrence list")
    freshBrowser()
    masaq_wid = nil
    wsq:openWordStudy(nil, 2255005, "w", "grammar")
    eq(#land_log, 1, "wsroute: grammar keeps only the landing in the browser")
    eq(masaq_wid, 2255005, "wsroute: MASAQ view opened over the landing")
    eq(masaq_bl2, "\226\134\144",
        "wsroute: grammar view carries the browser bare-arrow back label")
    freshBrowser()
    wsq:openWordStudy("عذب", nil, "w")   -- no target
    eq(#land_log, 1, "wsroute: no target = just the landing page")
end

-- ROUND 3 fixes (owner feedback 2026-07-17, design doc §ROUND 3 F7–F12)
do
    -- F11: stripEntryHeader (extracted live from main.lua) — the baked-in
    -- duplicate header is dropped, range comment + body survive
    local shchunk = extract("--- Strip the entry's own leading centered header",
        "--- Create a TXT ON/OFF toggle button") .. "\nreturn stripEntryHeader\n"
    local stripEntryHeader = assert(loadstring(shchunk))()
    local tdef = '<!-- range:2:255-255 -->\n'
        .. '<p style="text-align:center;font-size:110%"><b>Al-Baqarah 255</b></p>\n'
        .. '<div>Body text</div>'
    local sout = stripEntryHeader(tdef)
    eq(sout:find("range:2:255", 1, true) ~= nil, true,
        "r3-strip: range comment preserved (group nav parses it)")
    eq(sout:find("Al-Baqarah 255", 1, true), nil, "r3-strip: duplicate header dropped")
    eq(sout:find("Body text", 1, true) ~= nil, true, "r3-strip: body intact")
    local odef = '<p style="text-align:center;font-size:130%"><b>1. X</b></p>\n<div>ov</div>'
    eq(stripEntryHeader(odef):find("<b>", 1, true), nil,
        "r3-strip: overview header (no range comment) dropped")
    local wdef = '<b>word</b> — root: x<br>gloss'
    eq(stripEntryHeader(wdef), wdef, "r3-strip: non-header entries pass through")
    eq(stripEntryHeader(nil), nil, "r3-strip: nil-safe")

    -- F10 + F7: marking defaults + gutter geometry
    local QM3 = dofile(PLUGIN_DIR .. "/quran_marks.lua")
    local mut_style
    for _i, l in ipairs(QM3.LAYERS) do
        if l.key == "mutashabihat" then mut_style = l.default_style end
    end
    eq(mut_style, "underline", "r3-marks: mutashabihat default off gray-highlight")
    package.preload["ffi/blitbuffer"] = package.preload["ffi/blitbuffer"]
        or function() return { COLOR_DARK_GRAY = "dg" } end
    package.loaded["ffi/blitbuffer"] = nil
    local g = QM3.gutterGeom()
    eq(g.inset >= 10, true, "r3-marks: gutter inset clear of the bezel (was 2 raw px)")
    local rects = {}
    local fbb = { paintRect = function(_, x2, y2, w2, h2)
        table.insert(rects, { x = x2, y = y2, w = w2, h = h2 })
    end }
    QM3.paintBoxes(fbb, 0, 0, { { x0 = 50, x1 = 90, y0 = 100, y1 = 120 } }, "gutter")
    eq(rects[1] and rects[1].x, g.inset, "r3-marks: bar painted at the scaled inset")

    -- F8 + F12: grammar rows in the browser + LIVE back labels
    bq.ui.dictionary.enabled_dict_names = {
        "Tafsir al-Muyassar (المیسر)", "Quran I'rab", "Quran Grammar",
    }
    local taf_opens = {}
    bq.openTafsirReader = function(_, s2, a2, o2)
        table.insert(taf_opens, (o2.dict or "?") .. "@" .. s2 .. ":" .. a2
            .. "|" .. tostring(o2.back_label))
        return true
    end
    bq.canReaderTafsir = function() return true end
    QB.show(bq, QA)
    _shown.item_table[5].callback()  -- Language & roots group (R4)
    local gram_root
    for _i, it in ipairs(_shown.item_table) do
        if it.text == "Grammar" then gram_root = it end
    end
    eq(gram_root ~= nil, true,
        "r3-grammar: Grammar row in the Language group (D-R3-7a → R4 groups)")
    QB.show(bq, QA)
    _shown.item_table[1].callback()  -- Current position → surah page (round 6)
    _shown.item_table[1].callback()  -- range row → ayah page
    local gram_row
    for _i, it in ipairs(_shown.item_table) do
        if it.text == "Grammar" then gram_row = it end
    end
    eq(gram_row ~= nil, true, "r3-grammar: ayah page gains the Grammar row")
    gram_row.callback()
    eq(taf_opens[1], "Quran Grammar@77:33|←",
        "r3-backlabel: browser-launched bottom-of-stack = bare ← (D-R3-8 hybrid)")
    bq.ui.dictionary.enabled_dict_names = {
        "Tafsir al-Muyassar (المیسر)", "Quran I'rab",
    }
    bq.openTafsirReader = nil
    bq.canReaderTafsir = nil

    -- F12: the tafsir picker forwards the caller's back label
    local pchunk = "local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("--- Tafsir picker:", "--- Build the custom button layout")
        .. "\nreturn Quran\n"
    local P = assert(loadstring(pchunk))()
    local picked
    local pq = {
        _installedTafsirs = function() return { "A", "B" } end,
        settings = { saveSetting = function() end, flush = function() end },
        openTafsirReader = function(_, _s2, _a2, o2)
            picked = (o2.dict or "?") .. "|" .. tostring(o2.back_label)
        end,
        _showTafsirPicker = P._showTafsirPicker,
    }
    pq:_showTafsirPicker(2, 5, { back_label = "← Ayah page" })
    _shown.buttons[1][1].callback()
    eq(picked, "A|← Ayah page", "r3-backlabel: picker forwards the back label")

    -- F12: topic About routes through the Reader idiom (hop stack, ←)
    if have_qul and sq3_ok then
        local QQ3 = dofile(PLUGIN_DIR .. "/quran_qul.lua")
        local q3conn = QQ3.openPath(qul_db)
        eq(q3conn ~= nil, true, "r3-about: qul db opens")
        local rd_specs = {}
        local ab_t, ab_i
        local abrowser = {
            current_title = "Topics 1:1",
            quran = {
                surahName = function(_, s2) return "S" .. s2 end,
                _readerModule = function()
                    return { show = function(spec)
                        table.insert(rd_specs, spec)
                    end }
                end,
            },
            navigateForward = function(_, t3, i3) ab_t, ab_i = t3, i3 end,
        }
        QQ3.showTopic(abrowser, 1)  -- "Allah" (has a description)
        eq(ab_t, "Allah", "r3-about: topic screen opens")
        eq(ab_i[1].text:find("About", 1, true), 1, "r3-about: About row present")
        ab_i[1].callback()
        eq(rd_specs[1] and rd_specs[1].kind, "topic",
            "r3-about: About opens in the Reader idiom (hop-stack surface)")
        eq(rd_specs[1].back_label, "←",
            "r3-about: browser-launched About shows the bare arrow (D-R3-8)")
    else
        harness.skip("r3-about tests (qul build or sqlite binding unavailable)")
    end

    -- F9: the ayah card gains a Grammar row (Reader route, tafsir pattern)
    local QAP3 = dofile(PLUGIN_DIR .. "/quran_ayahpopup.lua")
    local g_open
    local g_res = { grammar = "Quran Grammar",
                    tafsir = { "Tafsir al-Muyassar (المیسر)" } }
    local gcard = {
        surahName = function(_, s2) return "S" .. s2 end,
        _actionsModule = function()
            return {
                showBrowser = function() end,
                detectResources = function() return g_res end,
            }
        end,
        _qulModule = function() return nil end,
        _readerModule = function() return {} end,
        _textModule = function() return nil end,
        _marksModule = function() return nil end,
        canReaderTafsir = function() return true end,
        openTafsirReader = function(_, s2, a2, o2)
            g_open = tostring(o2.dict) .. "@" .. s2 .. ":" .. a2
        end,
    }
    eq(QAP3.show(gcard, 2, 5), true, "r3-card: card shows")
    local grow
    for _i, r in ipairs(_shown.buttons) do
        for _j, b in ipairs(r) do
            if b.text == "Grammar" then grow = b end
        end
    end
    eq(grow ~= nil, true, "r3-card: Grammar row present")
    grow.callback()
    eq(g_open, "Quran Grammar@2:5", "r3-card: opens the grammar dict in the Reader")
    local trow
    for _i, r in ipairs(_shown.buttons) do
        for _j, b in ipairs(r) do
            if b.text == "Tafsir" then trow = b end
        end
    end
    eq(trow ~= nil, true, "r3-card: Tafsir row present when a tafsir is installed")

    -- F13+F14: continuous 2-per-row grid THROUGH Close — a single
    -- full-width row may only be the LAST row (odd totals); Close is
    -- the grid's final cell, not a standalone bold row
    local singles_mid = 0
    for i2 = 1, #_shown.buttons - 1 do
        if #_shown.buttons[i2] == 1 then singles_mid = singles_mid + 1 end
    end
    eq(singles_mid, 0, "r3-card-grid: singles only allowed as the last row")
    local last_row = _shown.buttons[#_shown.buttons]
    eq(last_row[#last_row].text, "Close",
        "r3-card-grid: Close is the grid's last cell (F14)")
    -- gcard = Tafsir/Grammar/Ayah page/Close (even) → Close pairs up
    eq(#last_row, 2, "r3-card-grid: Close pairs with Ayah page on even totals")
    eq(last_row[#last_row].font_bold, false, "r3-card-grid: Close unbolded")

    -- F16: no tafsir dict installed → NO Tafsir row (openTafsirReader
    -- returns false with none — the row was a dead button)
    g_res = { tafsir = {} }
    eq(QAP3.show(gcard, 2, 5), true, "r3-card: card shows without tafsirs")
    local trow2
    for _i, r in ipairs(_shown.buttons) do
        for _j, b in ipairs(r) do
            if b.text == "Tafsir" then trow2 = b end
        end
    end
    eq(trow2, nil, "r3-card: Tafsir row gated on an installed tafsir (F16)")
end

-- QS-panel clone (owner 2026-07-21): the quick panel is now a
-- TitledButtonDialog (gear + close-X title bar) built from an ORDERED,
-- per-item ENABLE-able registry; the gear opens a sort/enable/disable
-- organizer and an Align-buttons toggle (koassistant's QS panel). D-R3-11a
-- still holds: surah/Quran-level launchers only, no ayah-scoped rows, no
-- Close cell (the title-bar X closes). Left-aligned by default.
do
    local pset = {}
    local function mkset(store)
        return {
            isTrue = function(_, k) return store[k] == true end,
            nilOrTrue = function(_, k) return store[k] ~= false end,
            readSetting = function(_, k) return store[k] end,
            saveSetting = function(_, k, v) store[k] = v end,
            delSetting = function(_, k) store[k] = nil end,
            flush = function() end,
        }
    end
    local pq = {
        _is_quran_book = true,
        ui = { dictionary = { enabled_dict_names = {} }, document = {} },
        settings = mkset(pset),
    }
    QA.showQuickPanel(pq)
    local function flat(spec)
        local t = {}
        for _i, r in ipairs(spec.buttons) do
            for _j, b in ipairs(r) do t[#t + 1] = b end
        end
        return t
    end
    local function texts(spec)
        local t = {}
        for _i, b in ipairs(flat(spec)) do t[#t + 1] = b.text end
        return table.concat(t, "|")
    end
    local pj = texts(_shown)
    eq(pj:find("This ayah", 1, true), nil, "r3-panel: no ayah-scoped This-ayah row")
    eq(pj:find("All resources", 1, true), nil, "r3-panel: no ayah-scoped resources row")
    eq(_shown.buttons[1][1].text:find("This surah", 1, true), 1,
        "r3-panel: This surah launcher leads")
    eq(pj:find("Go to ayah", 1, true) ~= nil, true,
        "goto: navigator row on the in-book panel (D-R4-10)")
    eq(pj:find("Search", 1, true) ~= nil, true, "r3-panel: Search launcher")
    eq(pj:find("Explorer", 1, true) ~= nil, true,
        "r3-panel: Explorer launcher (F31 rename)")
    eq(pj:find("Close", 1, true), nil, "qs-panel: no Close cell (the title-bar X closes)")
    eq(type(_shown.left_icon_tap_callback), "function", "qs-panel: gear tap callback present")
    eq(_shown.buttons[1][1].align, "left", "qs-panel: left-aligned by default (koassistant)")
    -- More settings… + Minimal-popups chip present + chip toggles the key
    local msb, smb
    for _i, b in ipairs(flat(_shown)) do
        if b.text == "More settings…" then msb = b end
        if b.text and b.text:find("Minimal popups", 1, true) then smb = b end
    end
    eq(msb ~= nil and msb.font_bold == false, true, "r3-panel: More settings… present, unbolded")
    eq(smb ~= nil, true, "m3: Minimal-popups chip on the panel")
    smb.callback()                              -- toggle_then: flips + reopens
    eq(pset.quran_simple_mode, true, "m3: chip toggles quran_simple_mode")
    for _i, b in ipairs(flat(_shown)) do
        if b.text and b.text:find("Minimal popups", 1, true) then smb = b end
    end
    eq(smb.text:sub(1, 3), "\226\156\147", "d-r3-2: reopened panel shows the chip checked")
    pset.quran_simple_mode = nil

    -- The gear: Panel items + Align buttons (✓ = left-aligned)
    QA.showQuickPanel(pq)
    _shown.left_icon_tap_callback()
    local gear = _shown
    local align_btn, items_btn
    for _i, b in ipairs(flat(gear)) do
        if b.text:find("Panel items", 1, true) then items_btn = b end
        if b.text:find("Align buttons", 1, true) then align_btn = b end
    end
    eq(items_btn ~= nil, true, "qs-gear: Panel items entry")
    eq(align_btn ~= nil, true, "qs-gear: Align buttons entry")
    eq(align_btn.text:find("\226\156\147", 1, true) ~= nil, true,
        "qs-gear: Align buttons shows ✓ when left-aligned (default)")
    align_btn.callback()                        -- toggles align off + reopens
    eq(pset.quran_panel_left_align, false, "qs-gear: Align buttons toggles the setting")
    eq(_shown.buttons[1][1].align, nil, "qs-panel: centered (no forced align) once toggled off")
    pset.quran_panel_left_align = nil

    -- The organizer: rows = help line + one per item; tap toggles visibility
    QA.showQuickPanel(pq)
    _shown.left_icon_tap_callback()
    for _i, b in ipairs(flat(_shown)) do
        if b.text:find("Panel items", 1, true) then items_btn = b end
    end
    items_btn.callback()                        -- opens the fullscreen organizer
    local org = _shown
    eq(org.item_table[1].dim, true, "organizer: leading help row is dim")
    local search_row
    for _i, it in ipairs(org.item_table) do
        if it.item_id == "search" then search_row = it end
    end
    eq(search_row ~= nil, true, "organizer: lists the Search item")
    eq(search_row.text:sub(1, 3), "\226\156\147", "organizer: item is shown (✓) by default")
    search_row.callback()                       -- toggle Search off
    eq(pset.quran_panel_show_search, false, "organizer: tap toggles visibility off")
    QA.showQuickPanel(pq)
    eq(texts(_shown):find("Search", 1, true), nil,
        "organizer: a disabled item drops out of the panel")
    pset.quran_panel_show_search = nil

    -- Reorder + reset helpers persist to settings
    QA._panelMove(pq, "browser", "up")
    eq(type(pset.quran_panel_order), "table", "organizer: reorder persists an order list")
    pset.quran_panel_show_search = false
    QA._panelResetItems(pq)
    eq(pset.quran_panel_order, nil, "organizer: reset clears the stored order")
    eq(pset.quran_panel_show_search, nil, "organizer: reset clears per-item visibility")

    -- With the qul-gated chips joining: marks (×3) + theme headings render
    local QMp = dofile(PLUGIN_DIR .. "/quran_marks.lua")
    pq._marksModule = function() return QMp end
    pq._bandsModule = function()
        return { enabled = function() return false end,
                 setEnabled = function() return true end }
    end
    pq._qulModule = function() return { ensureDb = function() return true end } end
    QA.showQuickPanel(pq)
    local pj2 = texts(_shown)
    eq(pj2:find("Mark", 1, true) ~= nil, true, "qs-panel: mark chips render when qul is installed")
    eq(pj2:find("Theme headings", 1, true) ~= nil, true, "qs-panel: theme-headings chip renders")
    -- mark ids are registered + orderable
    local order = QA._panelOrder(pq)
    local has_mark = false
    for _i, id in ipairs(order) do if id:find("^mark_") then has_mark = true end end
    eq(has_mark, true, "qs-panel: mark layers are spliced into the order")
end

-- The panel's BOOKLESS shape (FileManager instance): a pure launcher —
-- Open Quran book → / Search / Browser / Library & assets / More settings…,
-- no chips, no book-scoped rows, no Close cell; the gear is still present. A
-- non-Quran BOOK refuses with the warn notice.
do
    local blset = {}
    local blq = {
        ui = { dictionary = {} },   -- no document = bookless
        openBookAt = function() end,
        settings = {
            isTrue = function(_, k) return blset[k] == true end,
            nilOrTrue = function(_, k) return blset[k] ~= false end,
            readSetting = function(_, k) return blset[k] end,
            saveSetting = function(_, k, v) blset[k] = v end,
            delSetting = function(_, k) blset[k] = nil end,
            flush = function() end,
        },
    }
    QA.showQuickPanel(blq)
    local pb = _shown.buttons
    local ptexts = {}
    for _i, r in ipairs(pb) do
        for _j, b in ipairs(r) do table.insert(ptexts, b.text) end
    end
    local pj = table.concat(ptexts, "|")
    eq(#ptexts, 6, "bl-panel: six launcher cells (no Close — the X closes)")
    eq(ptexts[1]:find("Open Quran book", 1, true), 1,
        "bl-panel: Open Quran book leads (the D-R3-19 seam)")
    eq(pj:find("Go to ayah", 1, true) ~= nil, true,
        "bl-panel: Go to ayah row bookless too (the seam opens the book)")
    eq(pj:find("Explorer", 1, true) ~= nil, true, "bl-panel: Explorer row (F31)")
    eq(pj:find("Search", 1, true) ~= nil, true, "bl-panel: Search row")
    eq(pj:find("Library & assets", 1, true) ~= nil, true, "bl-panel: Library & assets row")
    eq(pj:find("More settings…", 1, true) ~= nil, true, "bl-panel: More settings… row")
    eq(pj:find("Close", 1, true), nil, "bl-panel: no Close cell")
    eq(pj:find("Minimal popups", 1, true), nil, "bl-panel: no display chips bookless")
    eq(pj:find("This surah", 1, true), nil, "bl-panel: no book-scoped rows bookless")
    eq(type(_shown.left_icon_tap_callback), "function", "bl-panel: gear present bookless too")
    QA.showQuickPanel({ ui = { document = {} } })  -- a non-Quran BOOK
    eq(_shown.icon, "notice-warning", "bl-panel: non-Quran book still refuses the panel")
    eq(_shown.buttons, nil, "bl-panel: refusal shows a notice, not a dialog")
end

-- plugin-menu-fixes (2026-12-11): a hold on every tile of the quick panel
-- shows what the tile does in KOReader's information box (on the code
-- before: with the warning sign, and five tiles had no hold); the gear has
-- a row that says how the panel is used; the organizer asks before a
-- reset, marks the tiles that show only at some times, puts a tile that is
-- new since the order was saved beside its neighbours, and lets go of its
-- handle when it closes, one handle per surface. Every such text holds one
-- sentence a line.
do (function()
    -- The rule for a text of several sentences, as Setup's (its menu's
    -- block): a line ends a sentence, a question or a lead-in (":"), holds
    -- no end of a sentence before the start of another, and no long dash
    -- (a dash between two numbers is a range: "1–7").
    -- The settings' block further down reads the menu's help texts with it.
    harness.sentenceLines = function(t)
        local bad = {}
        for line in (t .. "\n"):gmatch("(.-)\n") do
            if line ~= "" then
                if not line:find("[%.:%?]$") then bad[#bad + 1] = "no end: " .. line end
                if line:find("[%.%?!]['\"%)]? +['\"%(]?%u") then
                    bad[#bad + 1] = "two sentences: " .. line
                end
                local plain = line:gsub("%d\226\128\147%d", "")
                if plain:find("\226\128\148", 1, true) or plain:find("\226\128\147", 1, true) then
                    bad[#bad + 1] = "a long dash: " .. line
                end
            end
        end
        return bad
    end
    local SL = harness.sentenceLines
    -- the rule at work on texts whose answer is known
    eq(#SL("One sentence. Another sentence."), 1, "one-a-line: two sentences on a line are found")
    eq(#SL("One sentence. \"Quoted\" another."), 1, "one-a-line: also when the second opens with a quote")
    eq(#SL("One sentence.\nAnother sentence?\nA list:"), 0, "one-a-line: one sentence, question or lead-in a line passes")
    eq(#SL("A line with no end"), 1, "one-a-line: a line with no end is found")
    eq(#SL("A line \226\128\148 with a dash."), 1, "one-a-line: a long dash is found")
    eq(#SL("A line \226\128\147 with a dash."), 1, "one-a-line: and a dash between words")
    eq(#SL("The manzil (1\226\128\1477)."), 0, "one-a-line: a dash between two numbers is a range")

    local function settings_of(store)
        return {
            isTrue = function(_, k) return store[k] == true end,
            nilOrTrue = function(_, k) return store[k] ~= false end,
            -- as KOReader's LuaSettings: a default given for an absent key
            -- is stored
            readSetting = function(_, k, d)
                if d and store[k] == nil then store[k] = d end
                return store[k]
            end,
            saveSetting = function(_, k, v) store[k] = v end,
            delSetting = function(_, k) store[k] = nil end,
            flush = function() end,
        }
    end
    local st = {}
    local marks = dofile(PLUGIN_DIR .. "/quran_marks.lua")
    -- in a book with the qul data package (every in-book tile shows), and
    -- with no book open
    local panel_q = {
        _is_quran_book = true,
        ui = { dictionary = { enabled_dict_names = {} }, document = {} },
        settings = settings_of(st),
        _marksModule = function() return marks end,
        _bandsModule = function()
            return { enabled = function() return false end,
                     setEnabled = function() return true end }
        end,
        _qulModule = function() return { ensureDb = function() return true end } end,
    }
    local bookless_q = {
        ui = { dictionary = {} },
        openBookAt = function() end,
        settings = settings_of(st),
        _marksModule = function() return marks end,
    }
    local function name_of(b)
        return ((b.text or "?"):gsub("^\226\156\147 ", ""):gsub(" \226\156\147$", ""))
    end
    local function hold_faults(where, b, faults)
        if type(b.hold_callback) ~= "function" then
            faults[#faults + 1] = where .. ", " .. name_of(b) .. ": no hold"
            return
        end
        _shown = nil
        b.hold_callback()
        local box = _shown
        if type(box) ~= "table" or type(box.text) ~= "string" or box.text == "" then
            faults[#faults + 1] = where .. ", " .. name_of(b) .. ": no description"
            return
        end
        if box.icon ~= nil then
            faults[#faults + 1] = where .. ", " .. name_of(b) .. ": the icon " .. tostring(box.icon)
        end
        for _k, f in ipairs(SL(box.text)) do
            faults[#faults + 1] = where .. ", " .. name_of(b) .. ": " .. f
        end
    end
    local faults, names = {}, {}
    for _s, shape in ipairs({ { "in a book", panel_q }, { "with no book open", bookless_q } }) do
        QA.showQuickPanel(shape[2])
        for _i, row in ipairs(_shown.buttons or {}) do
            for _j, b in ipairs(row) do
                names[name_of(b)] = true
                hold_faults(shape[1], b, faults)
            end
        end
    end
    eq(table.concat(faults, " | "), "",
        "panel-hold: a hold on every tile shows what it does, in KOReader's information box with no icon, one sentence a line")
    local n_names, n_reg = 0, 0
    for _k in pairs(names) do n_names = n_names + 1 end
    for _k in pairs(QA._panelRegistry(panel_q)) do n_reg = n_reg + 1 end
    eq(n_names, n_reg, "panel-hold: the tiles held are every tile of the panel's list (" .. n_reg .. ")")
    -- every tile hidden: the panel keeps one door to the settings, which
    -- holds to its description too
    for id in pairs(QA._panelRegistry(panel_q)) do st["quran_panel_show_" .. id] = false end
    QA.showQuickPanel(panel_q)
    local lone, hidden = {}, _shown
    hold_faults("every tile hidden", hidden.buttons[1][1], lone)
    eq(#hidden.buttons == 1 and table.concat(lone, " | ") or "more than one tile", "",
        "panel-hold: with every tile hidden, the one door to the settings holds to its description")
    for k in pairs(st) do st[k] = nil end

    -- the gear's help row
    QA.showQuickPanel(panel_q)
    _shown.left_icon_tap_callback()
    local gear = _shown
    local how, others = nil, {}
    for _i, row in ipairs(gear.buttons or {}) do
        for _j, b in ipairs(row) do
            if b.text == "How to use this panel" then how = b
            else others[#others + 1] = name_of(b) end
        end
    end
    eq(how ~= nil and gear.buttons[#gear.buttons][1] == how, true,
        "panel-gear: its last row says how the panel is used")
    if how then
        _shown = nil
        how.callback()
        local box = _shown
        eq(type(box) == "table" and box.icon == nil and type(box.text) == "string", true,
            "panel-gear: the help shows in KOReader's information box")
        local text = type(box) == "table" and box.text or ""
        eq(table.concat(SL(text), " | "), "", "panel-gear: the help holds one sentence a line")
        local missing = {}
        for _i, n in ipairs(others) do
            if not text:find("\n" .. n .. ":", 1, true) then missing[#missing + 1] = n end
        end
        eq(#others > 0 and table.concat(missing, ", ") or "no other rows", "",
            "panel-gear: the help names each of the gear's other rows by its own words")
    end

    -- the organizer, with a Menu and a ConfirmBox that keep what they are
    -- given, and a tick that runs at once
    local keep = { menu = package.loaded["ui/widget/menu"],
        confirm = package.loaded["ui/widget/confirmbox"], tick = UIM.nextTick }
    UIM.nextTick = function(_, fn) fn() end
    local menus = {}
    package.loaded["ui/widget/menu"] = { new = function(_, spec)
        spec.switch_log = {}
        spec.switchItemTable = function(self2, title, items)
            self2.title, self2.item_table = title, items
            self2.switch_log[#self2.switch_log + 1] = title
        end
        menus[#menus + 1] = spec
        return spec
    end }
    package.loaded["ui/widget/confirmbox"] = { new = function(_, spec)
        spec.is_question = true
        return spec
    end }
    local closed = 0
    QA._showPanelOrganizer(panel_q, function() closed = closed + 1 end)
    local org = menus[#menus]
    local rows = {}
    for _i, it in ipairs(org.item_table or {}) do
        if it.item_id then rows[it.item_id] = it.text end
    end
    eq((rows.this_surah or ""):find(" (in a book)", 1, true) ~= nil, true,
        "organizer: a tile that shows only in a book says so")
    eq((rows.open_book or ""):find(" (no book open)", 1, true) ~= nil, true,
        "organizer: a tile that shows only with no book open says so")
    eq((rows.theme_headings or ""):find(" (qul data package)", 1, true) ~= nil, true,
        "organizer: a tile that needs the qul data package says so")
    eq(rows.goto_ayah ~= nil and rows.goto_ayah:find("(", 1, true) == nil, true,
        "organizer: a tile that always shows has no mark")
    -- a reset asks first
    st.quran_panel_show_search = false
    _shown = nil
    org.onLeftButtonTap()
    local rdlg = _shown
    local reset_btn = rdlg and rdlg.buttons and rdlg.buttons[1] and rdlg.buttons[1][1]
    eq(reset_btn and reset_btn.text, "Reset to defaults", "organizer: its menu offers the reset")
    if reset_btn then
        _shown = nil
        reset_btn.callback()
        eq(st.quran_panel_show_search, false, "organizer: the reset changes nothing before the reader says so")
        local ask = _shown
        eq(type(ask) == "table" and ask.is_question == true and type(ask.ok_callback) == "function", true,
            "organizer: a reset asks first")
        if type(ask) == "table" and ask.ok_callback then
            eq(table.concat(SL(ask.text or ""), " | "), "", "organizer: the question holds one sentence a line")
            local before = #org.switch_log
            ask.ok_callback()
            eq(st.quran_panel_show_search, nil, "organizer: Reset resets")
            eq(#org.switch_log, before + 1, "organizer: and the list shows it at once")
        end
    end
    st.quran_panel_show_search = nil
    -- one handle per surface; a close lets go of it
    local cspec = { prefix = "t_card", title = "Card items",
        default = function() return { "x", "y" } end,
        labels = function() return { x = "X", y = "Y" } end }
    QA.showSurfOrganizer(panel_q, cspec)
    local corg = menus[#menus]
    eq(panel_q._surf_organizers ~= nil and panel_q._surf_organizers.quran_panel == org
        and panel_q._surf_organizers.t_card == corg, true,
        "organizer: the panel's and the card's each keep their own handle")
    local cn = #corg.switch_log
    for _i, it in ipairs(org.item_table or {}) do
        if it.item_id == "search" then it.callback() end   -- tap: hide Search
    end
    eq(#corg.switch_log, cn, "organizer: a change in the panel's list leaves the card's list alone")
    st.quran_panel_show_search = nil
    if type(org.close_callback) == "function" then org.close_callback() end
    eq((panel_q._surf_organizers or {}).quran_panel == nil and panel_q._panel_organizer == nil, true,
        "organizer: closing it lets go of its handle")
    eq(closed, 1, "organizer: and does what its opener asked for at the close")
    eq((panel_q._surf_organizers or {}).t_card, corg, "organizer: the card's handle stays")
    local on = #org.switch_log
    QA._refreshSurfOrganizer(panel_q, QA._panelSpec(panel_q))
    eq(#org.switch_log, on, "organizer: a refresh after the close reaches no closed list")
    if type(corg.close_callback) == "function" then corg.close_callback() end
    package.loaded["ui/widget/menu"], package.loaded["ui/widget/confirmbox"] = keep.menu, keep.confirm
    UIM.nextTick = keep.tick

    -- a tile new since the order was saved stands beside its neighbours
    local ost = {}
    local order_q = { settings = settings_of(ost) }
    local ospec = { prefix = "t_order", default = function() return { "a", "b", "c", "d" } end }
    ost.t_order_order = { "d", "a", "c" }
    eq(table.concat(QA._surfOrder(order_q, ospec), ","), "d,a,b,c",
        "organizer: a new item stands after its neighbour in the default order")
    ost.t_order_order = { "c", "b", "d" }
    eq(table.concat(QA._surfOrder(order_q, ospec), ","), "a,c,b,d",
        "organizer: a new first item stands first")
    ost.t_order_order = { "d", "x", "a" }
    eq(table.concat(QA._surfOrder(order_q, ospec), ","), "d,a,b,c",
        "organizer: an item no longer defined drops, and new ones follow their neighbours in order")
end)() end

-- D-R4-10 quick surah/ayah navigator (owner shape call 2026-07-26: two
-- picker columns, surah left with names / ayah right clamped per surah).
-- Pure pieces run here; the widget itself (quran_goto.lua) only
-- constructs under the real stack, so the dialog class is
-- harness-overridable like _panelDialogClass.
do
    local set = {}
    local q = {
        settings = {
            -- as KOReader's LuaSettings:readSetting: a default given for an
            -- absent key is stored, and returned
            readSetting = function(_, k, d)
                if d and set[k] == nil then set[k] = d end
                return set[k]
            end,
            nilOrTrue = function(_, k) return set[k] ~= false end,
            isTrue = function(_, k) return set[k] == true end,
            saveSetting = function(_, k, v) set[k] = v end,
            delSetting = function(_, k) set[k] = nil end,
            flush = function() end,
        },
        surahName = function(_, s) return "Name" .. s end,
        surahNameArabic = function(_, s) return "ARB" .. s end,
    }
    -- labels: 114 rows, "N · name"; script follows surah_display, with
    -- "auto" following the juz format's script (_buildDisplayString rule)
    local L = QA.gotoSurahLabels(q)
    eq(#L, 114, "goto: one label per surah")
    eq(L[36], "36 \194\183 ARB36",
        "goto: with nothing saved, the status bar's script: Arabic (auto, and the bar's default juz format is Arabic)")
    eq(next(set), nil, "goto: reading the labels stores nothing in the settings")
    set.surah_display = "arabic"
    eq(QA.gotoSurahLabels(q)[1], "1 \194\183 ARB1",
        "goto: arabic labels when surah_display = arabic")
    set.surah_display = "auto"
    set.juz_display = "name_arabic"
    eq(QA.gotoSurahLabels(q)[1], "1 \194\183 ARB1",
        "goto: auto follows an arabic juz format")
    set.surah_display, set.juz_display = nil, nil

    -- routing: in a Quran book = the riwayah-converting in-book jump;
    -- anywhere else = the openBookAt seam (never a book reopen in-book)
    local jumped, opened
    q._is_quran_book = true
    q._gotoAyahInBook = function(_, s, a) jumped = s .. ":" .. a end
    q.openBookAt = function(_, s, a) opened = s .. ":" .. a end
    QA.gotoAyahGo(q, 36, 12)
    eq(jumped, "36:12", "goto: in-book routes through _gotoAyahInBook")
    eq(opened, nil, "goto: in-book does NOT reopen the book")
    q._is_quran_book = nil
    QA.gotoAyahGo(q, 2, 255)
    eq(opened, "2:255", "goto: bookless routes through the openBookAt seam")

    -- showGotoAyah: dialog spec, Go wiring, stray-teardown ref lifecycle
    local counts = {}
    for i = 1, 114 do counts[i] = 200 end
    q._hafsCounts = function() return counts end
    local saved_cls = QA._gotoDialogClass
    local spec
    QA._gotoDialogClass = function()
        return { new = function(_, s) spec = s; return s end }
    end
    QA.showGotoAyah(q)
    eq(spec ~= nil, true, "goto: dialog constructed")
    eq(#spec.labels, 114, "goto: dialog carries the 114 surah labels")
    eq(spec.counts, counts, "goto: ayah clamp table = the Hafs counts (D8)")
    eq(spec.surah, 1, "goto: bookless prefill surah = 1")
    eq(spec.ayah, 1, "goto: bookless prefill ayah = 1")
    eq(q._goto_dialog, spec, "goto: dialog ref stashed for stray teardown")
    opened = nil
    spec.callback(18, 86)
    eq(opened, "18:86", "goto: the Go callback routes the jump")
    spec.close_callback()
    eq(q._goto_dialog, nil, "goto: close clears the stashed ref")
    QA._gotoDialogClass = saved_cls

    -- order + dispatcher + widget source pins
    local order = QA._panelDefaultOrder({})
    local ti, gi
    for i, id in ipairs(order) do
        if id == "this_surah" then ti = i end
        if id == "goto_ayah" then gi = i end
    end
    eq(gi, ti + 1, "goto: panel order = right after This surah")
    local asrc = io.open(PLUGIN_DIR .. "/quran_actions.lua"):read("*a")
    local reg_i = asrc:find('registerAction("quran_goto_ayah"', 1, true)
    eq(reg_i ~= nil, true, "goto: dispatcher action registered")
    eq(asrc:sub(reg_i, reg_i + 200):find("general = true", 1, true) ~= nil, true,
        "goto: gesture is GENERAL (assignable in FM and reader)")
    local msrc2 = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local h_i = msrc2:find("function Quran:onQuranGotoAyah()", 1, true)
    eq(h_i ~= nil, true, "goto: main.lua event handler present")
    eq(msrc2:sub(h_i, h_i + 150):find("showGotoAyah", 1, true) ~= nil, true,
        "goto: handler routes to showGotoAyah")
    local gsrc = io.open(PLUGIN_DIR .. "/quran_goto.lua"):read("*a")
    eq(gsrc:find("value_table = self.labels", 1, true) ~= nil, true,
        "goto: surah column is a value-table picker (names, not numbers)")
    eq(gsrc:find("value_max = max", 1, true) ~= nil, true,
        "goto: ayah column clamps to the selected surah's count")
    -- owner 2026-07-27 round: inverted spin (▼ = next via negative
    -- steps, BOTH columns), both wrap, surah change resets ayah to 1,
    -- surah value tappable (number prompt via the exposed text_value)
    local n_steps = 0
    for _ in gsrc:gmatch("value_step = %-1") do n_steps = n_steps + 1 end
    eq(n_steps, 2, "goto: both pickers spin inverted (▼ = next)")
    local n_holds = 0
    for _ in gsrc:gmatch("value_hold_step = %-10") do n_holds = n_holds + 1 end
    eq(n_holds, 2, "goto: hold steps inverted on both pickers")
    local n_wraps = 0
    for _ in gsrc:gmatch("wrap = true") do n_wraps = n_wraps + 1 end
    eq(n_wraps, 2, "goto: both columns loop past the ends")
    eq(gsrc:find("self:update(value_index, 1)", 1, true) ~= nil, true,
        "goto: a new surah resets the ayah column to 1")
    eq(gsrc:find("text_value.callback", 1, true) ~= nil, true,
        "goto: surah center value is tappable")
    -- (the 2026-07-27 number prompt became the surah list on 2026-11-10;
    -- see the goto-list tests below)

    -- 2026-11-10: swipes spin a column instead of dragging the box
    eq(gsrc:find("unmovable = true", 1, true) ~= nil, true,
        "goto-swipe: the dialog can no longer be dragged")
    eq(gsrc:find('ges = "swipe"', 1, true) ~= nil, true,
        "goto-swipe: the dialog listens for swipes")
    eq(gsrc:find("function GotoDialog:onSwipe(", 1, true) ~= nil, true,
        "goto-swipe: swipe handler present")
    -- the pure helpers, extracted live by their markers
    local sw_a = gsrc:find("-- [goto-swipe]", 1, true)
    local sw_b = gsrc:find("-- [/goto-swipe]", 1, true)
    eq(sw_a ~= nil and sw_b ~= nil and sw_a < sw_b, true,
        "goto-swipe: helper block markers present")
    local SW = assert(loadstring(gsrc:sub(sw_a, sw_b - 1)
        .. "\nreturn { step = swipeStep, clamp = stepClamped, target = swipeTarget }\n"))()
    -- swipe length -> step (screen 1000 px tall)
    eq(SW.step(60, 1000), 1, "goto-swipe: a flick steps 1")
    eq(SW.step(199, 1000), 1, "goto-swipe: just under the medium mark steps 1")
    eq(SW.step(200, 1000), 10, "goto-swipe: a medium swipe steps 10")
    eq(SW.step(449, 1000), 10, "goto-swipe: just under the long mark steps 10")
    eq(SW.step(450, 1000), 50, "goto-swipe: a long swipe steps 50")
    eq(SW.step(nil, 1000), 1, "goto-swipe: no distance steps 1")
    eq(SW.step(500, 0), 50, "goto-swipe: a zero screen height cannot divide by zero")
    -- stepping inside 1..max
    eq(SW.clamp(5, 1, 10), 6, "goto-swipe: plain step forward")
    eq(SW.clamp(5, -1, 10), 4, "goto-swipe: plain step back")
    eq(SW.clamp(5, 50, 286), 55, "goto-swipe: a long step inside the range")
    eq(SW.clamp(280, 50, 286), 286, "goto-swipe: an overshoot stops at the last ayah")
    eq(SW.clamp(286, 1, 286), 1, "goto-swipe: a step at the end loops to the start")
    eq(SW.clamp(286, 50, 286), 1, "goto-swipe: a long step at the end loops to the start")
    eq(SW.clamp(3, -10, 286), 1, "goto-swipe: a back overshoot stops at 1")
    eq(SW.clamp(1, -1, 286), 286, "goto-swipe: a back step at 1 loops to the end")
    eq(SW.clamp(1, -50, 7), 7, "goto-swipe: a long back step at 1 loops in a short surah")
    eq(SW.clamp(4, 10, 7), 7, "goto-swipe: a short surah clamps to its last ayah")
    eq(SW.clamp(1, 1, 1), 1, "goto-swipe: a one-value range stays put")
    eq(SW.clamp(nil, 1, 10), 2, "goto-swipe: a missing current value counts as 1")
    eq(SW.clamp(5, 1, 0), 1, "goto-swipe: an empty range gives 1")
    -- column pick and target, with fake pickers. Dialog at x 100..900,
    -- y 300..700; surah picker centred at x 350, ayah picker at x 750.
    local function fakeDlg(surah, ayah, max)
        local labels = {}
        for i = 1, 114 do labels[i] = tostring(i) end
        return {
            screen_height = 1000, labels = labels,
            widget_frame = { dimen = { x = 100, y = 300, w = 800, h = 400 } },
            surah_widget = { dimen = { x = 200, y = 350, w = 300, h = 300 },
                getValue = function() return labels[surah], surah end },
            ayah_widget = { dimen = { x = 650, y = 350, w = 200, h = 300 },
                value_max = max, getValue = function() return ayah end },
        }
    end
    local function sg(x, y, dir, dist)
        return { pos = { x = x, y = y }, direction = dir, distance = dist }
    end
    local col, to = SW.target(fakeDlg(2, 100, 286), sg(360, 500, "north", 80))
    eq(col, "surah", "goto-swipe: a swipe over the surah picker spins the surah")
    eq(to, 3, "goto-swipe: swipe up = next surah")
    col, to = SW.target(fakeDlg(2, 100, 286), sg(360, 500, "south", 80))
    eq(to, 1, "goto-swipe: swipe down = previous surah")
    col, to = SW.target(fakeDlg(2, 100, 286), sg(760, 500, "north", 300))
    eq(col, "ayah", "goto-swipe: a swipe over the ayah picker spins the ayah")
    eq(to, 110, "goto-swipe: a medium swipe up = 10 ayahs on")
    col, to = SW.target(fakeDlg(2, 100, 286), sg(760, 500, "south", 600))
    eq(to, 50, "goto-swipe: a long swipe down = 50 ayahs back")
    col, to = SW.target(fakeDlg(2, 280, 286), sg(760, 500, "north", 600))
    eq(to, 286, "goto-swipe: a long swipe near the end stops at the last ayah")
    col, to = SW.target(fakeDlg(110, 1, 5), sg(360, 500, "north", 600))
    eq(to, 114, "goto-swipe: a long surah swipe stops at surah 114")
    -- the gap between the pickers goes to the nearer one
    col = SW.target(fakeDlg(2, 100, 286), sg(540, 500, "north", 80))
    eq(col, "surah", "goto-swipe: the gap left of the midpoint spins the surah")
    col = SW.target(fakeDlg(2, 100, 286), sg(560, 500, "north", 80))
    eq(col, "ayah", "goto-swipe: the gap right of the midpoint spins the ayah")
    -- a mirrored interface puts the surah picker on the right: same rule
    local mir = fakeDlg(2, 100, 286)
    mir.surah_widget.dimen.x, mir.ayah_widget.dimen.x = 500, 150
    col = SW.target(mir, sg(660, 500, "north", 80))
    eq(col, "surah", "goto-swipe: mirrored layout, the right side spins the surah")
    -- not ours
    eq(SW.target(fakeDlg(2, 100, 286), sg(360, 500, "east", 300)), nil,
        "goto-swipe: a sideways swipe spins nothing")
    eq(SW.target(fakeDlg(2, 100, 286), sg(360, 500, "northeast", 300)), nil,
        "goto-swipe: a diagonal swipe spins nothing")
    eq(SW.target(fakeDlg(2, 100, 286), sg(360, 100, "north", 300)), nil,
        "goto-swipe: a swipe that starts above the dialog spins nothing")
    eq(SW.target(fakeDlg(2, 100, 286), sg(50, 500, "north", 300)), nil,
        "goto-swipe: a swipe that starts left of the dialog spins nothing")
    local unpainted = fakeDlg(2, 100, 286)
    unpainted.widget_frame.dimen = nil
    eq(SW.target(unpainted, sg(360, 500, "north", 80)), nil,
        "goto-swipe: an unpainted dialog spins nothing")
    eq(SW.target(fakeDlg(2, 100, 286), nil), nil,
        "goto-swipe: a missing gesture spins nothing")

    -- 2026-11-10: the prefill is converted to Hafs numbering. In a Warsh
    -- book the position comes back Warsh-numbered while the dialog and
    -- Go are Hafs-numbered, so Go without changes landed an ayah early.
    do
        local saved_find = QA.findAyahForPage
        local saved_cls2 = QA._gotoDialogClass
        local wspec
        QA._gotoDialogClass = function()
            return { new = function(_, sp) wspec = sp; return sp end }
        end
        QA.findAyahForPage = function() return 2, 100 end
        q._is_quran_book = true
        q.ui = { document = { getCurrentPage = function() return 12 end } }
        -- warshalign.lua row for surah 2: Warsh 2:100 = Hafs 2:101
        q._warshToHafs = function(_, sn, an)
            return (sn == 2 and an >= 100) and an + 1 or an
        end
        QA.showGotoAyah(q)
        eq(wspec.surah, 2, "goto-warsh: prefill keeps the surah")
        eq(wspec.ayah, 101, "goto-warsh: a Warsh position prefills its Hafs number")
        q._warshToHafs = function(_, _sn, an) return an end   -- Hafs book
        QA.showGotoAyah(q)
        eq(wspec.ayah, 100, "goto-warsh: a Hafs book prefills unchanged")
        q._warshToHafs = nil
        QA.showGotoAyah(q)
        eq(wspec.ayah, 100, "goto-warsh: no converter (old install) prefills unchanged")
        QA.findAyahForPage = function() return nil end
        QA.showGotoAyah(q)
        eq(wspec.surah, 1, "goto-warsh: an unknown position falls back to 1:1")
        eq(wspec.ayah, 1, "goto-warsh: an unknown position falls back to ayah 1")
        QA.findAyahForPage, QA._gotoDialogClass = saved_find, saved_cls2
        q._is_quran_book, q.ui, q._goto_dialog = nil, nil, nil
    end

    -- 2026-11-10: a tap on the surah name opens the full surah list (it
    -- replaced the type-a-number prompt)
    eq(gsrc:find("promptSurah", 1, true), nil,
        "goto-list: the number prompt is gone")
    local hook_i = gsrc:find("text_value.callback = function()", 1, true)
    eq(hook_i ~= nil and gsrc:sub(hook_i, hook_i + 90)
            :find("self:showSurahList()", 1, true) ~= nil, true,
        "goto-list: the surah tap opens the list")
    eq(gsrc:find("if self.surah_list then", 1, true) ~= nil, true,
        "goto-list: a dialog closed from outside takes its list along")
    local gl_a = gsrc:find("-- [goto-list]", 1, true)
    local gl_b = gsrc:find("-- [/goto-list]", 1, true)
    eq(gl_a ~= nil and gl_b ~= nil and gl_a < gl_b, true,
        "goto-list: helper block markers present")
    local GL = assert(loadstring(gsrc:sub(gl_a, gl_b - 1)
        .. "\nreturn { items = surahListItems, rows = listRowsPerPage }\n"))()
    local gl_labels, gl_counts = {}, {}
    for i = 1, 114 do
        gl_labels[i] = i .. " \194\183 Name" .. i
        gl_counts[i] = i + 2
    end
    do
        local rows = GL.items(gl_labels, gl_counts, 36)
        eq(#rows, 114, "goto-list: one row per surah")
        eq(rows.current, 36, "goto-list: the current surah is marked (drawn bold)")
        eq(rows[36].text, gl_labels[36], "goto-list: a row shows the picker's own label")
        eq(rows[36].mandatory, "38", "goto-list: the ayah count sits on the right")
        eq(rows[114].surah, 114, "goto-list: a row carries its surah number")
        eq(GL.items(gl_labels, nil, 1)[2].mandatory, nil,
            "goto-list: no counts, no right-hand text")
        eq(#GL.items(nil, nil, 1), 0, "goto-list: no labels gives an empty list")
    end
    eq(GL.rows(10, 1500, 86), 10, "goto-list: the user's rows-per-page setting wins")
    eq(GL.rows(nil, 1500, 86), 17, "goto-list: a taller screen gets more rows")
    eq(GL.rows(nil, 800, 86), 14, "goto-list: never fewer than the stock 14")
    eq(GL.rows(nil, 4000, 86), 22, "goto-list: never more than 22")
    eq(GL.rows(nil, 1500, nil), 17, "goto-list: a missing row height falls back to 86 px")
    eq(GL.rows(nil, nil, 0), 14, "goto-list: no sizes at all cannot divide by zero")
    -- the list itself, run live from the source with a fake Menu
    do
        local fn_a = gsrc:find("function GotoDialog:showSurahList()", 1, true)
        local fn_b = gsrc:find("function GotoDialog:onCloseWidget()", 1, true)
        eq(fn_a ~= nil and fn_b ~= nil and fn_a < fn_b, true,
            "goto-list: the list function is present")
        local shown, closed, updates = {}, {}, {}
        local fake_ui = {
            show = function(_, w) shown[#shown + 1] = w end,
            close = function(_, w) closed[#closed + 1] = w end,
        }
        local fake_screen = { scaleBySize = function(_, n) return n * 2 end }
        local D = assert(loadstring("local UIManager, Screen = ...\n"
            .. gsrc:sub(gl_a, gl_b - 1)
            .. "\nlocal GotoDialog = {}\n"
            .. gsrc:sub(fn_a, fn_b - 1)
            .. "\nreturn GotoDialog\n"))(fake_ui, fake_screen)
        local saved_menu = package.loaded["ui/widget/menu"]
        local saved_grs = G_reader_settings
        G_reader_settings = nil
        local last_menu
        package.loaded["ui/widget/menu"] = { new = function(_, spec)
            spec.switchItemTable = function(self2, title, items, n)
                self2.switched = { title = title, items = items, n = n }
            end
            last_menu = spec
            return spec
        end }
        local dlg = setmetatable({
            labels = gl_labels, counts = gl_counts, surah_text = "Surah",
            screen_width = 600, screen_height = 1000,
            surah_widget = { getValue = function() return gl_labels[36], 36 end },
            update = function(_, sn, an) updates[#updates + 1] = sn .. ":" .. an end,
        }, { __index = D })
        dlg:showSurahList()
        eq(shown[1], last_menu, "goto-list: the list is shown")
        eq(dlg.surah_list, last_menu, "goto-list: the dialog remembers its open list")
        eq(last_menu.title, "Surah", "goto-list: titled with the column's name")
        eq(#last_menu.item_table, 114, "goto-list: all 114 surahs are listed")
        eq(last_menu.item_table.current, 36, "goto-list: the picker's surah is the bold row")
        eq(last_menu.switched.n, 36, "goto-list: it opens on the current surah's page")
        eq(last_menu.covers_fullscreen, true, "goto-list: a full-screen list")
        eq(last_menu.items_per_page, 14, "goto-list: rows per page follow the screen")
        last_menu.onMenuSelect(last_menu, last_menu.item_table[87])
        eq(closed[1], last_menu, "goto-list: a pick closes the list")
        eq(updates[1], "87:1", "goto-list: a pick moves the dialog to that surah, ayah 1")
        eq(dlg.surah_list, nil, "goto-list: a pick clears the list reference")
        dlg:showSurahList()
        last_menu.close_callback()
        eq(dlg.surah_list, nil, "goto-list: closing without a pick clears the reference")
        eq(#updates, 1, "goto-list: closing without a pick changes nothing")
        dlg:showSurahList()
        last_menu.onMenuSelect(last_menu, nil)
        eq(#updates, 1, "goto-list: a pick without a row changes nothing")
        eq(closed[#closed], last_menu, "goto-list: a pick without a row still closes the list")
        G_reader_settings = { readSetting = function(_, k)
            return k == "items_per_page" and 9 or nil end }
        dlg:showSurahList()
        eq(last_menu.items_per_page, 9, "goto-list: the user's rows-per-page setting is used")
        package.loaded["ui/widget/menu"] = saved_menu
        G_reader_settings = saved_grs
    end
end

-- plugin-menu-fixes (2026-12-11): the go-to window writes the surah names
-- in the script the status bar writes the surah's name in. Both run here
-- on the same settings, the bar from main.lua's own code and the labels
-- from quran_actions.lua, for every juz format and every surah format,
-- nothing saved among them, with the label read before the bar and after
-- it. On the code before, the labels took "auto" as Latin when nothing was
-- saved (the bar's default juz format is Arabic), knew two of the four
-- juz formats the bar writes in Arabic, and the first read stored its
-- default.
do (function()
    local bchunk = "local SURAH_NAMES = { [2] = 'Latin2' }\n"
        .. "local SURAH_NAMES_ARABIC = { [2] = 'Arabic2' }\n"
        .. "local BD = { wrap = function(s) return s end }\n"
        .. "local JUZ_NAMES_ARABIC, JUZ_ORDINAL_ARABIC, JUZ_NAMES_LATIN = {}, {}, {}\n"
        .. extract("local function toArabicIndic", "--- Format a juz number")
        .. extract("-- Rub' quarter marker", "--- Current juz/hizb for the page")
        .. "local Quran = {}\n"
        .. extract("function Quran:_formatJuzString", "--- Build display string with juz")
        .. extract("function Quran:_buildDisplayString", "--- Get current surah number")
        .. "\nreturn Quran\n"
    local B = assert(loadstring(bchunk))()
    local set = {}
    local q = {
        settings = {
            -- as KOReader's LuaSettings: a default given for an absent key
            -- is stored
            readSetting = function(_, k, d)
                if d and set[k] == nil then set[k] = d end
                return set[k]
            end,
            isTrue = function(_, k) return set[k] == true end,
            nilOrTrue = function(_, k) return set[k] ~= false end,
        },
        _formatJuzString = B._formatJuzString,
        _buildDisplayString = B._buildDisplayString,
        _getJuzFooterString = B._getJuzFooterString,
        _getCurrentJuz = function() return 1, false end,
        _getCurrentSurah = function() return 2 end,
        _getCurrentManzil = function() return nil end,
        _getCurrentHizb = function() return nil end,
        _getCurrentRuku = function() return nil end,
        surahName = function(_, s) return "Latin" .. s end,
        surahNameArabic = function(_, s) return "Arabic" .. s end,
    }
    local function script_of(text)
        if text:find("Arabic2", 1, true) then return "Arabic" end
        if text:find("Latin2", 1, true) then return "Latin" end
        return "none (" .. text .. ")"
    end
    -- the bar with only the surah's name on it
    local function bar()
        set.show_surah_in_footer, set.show_juz_in_footer = true, false
        local text = q:_getJuzFooterString() or ""
        set.show_surah_in_footer, set.show_juz_in_footer = nil, nil
        return script_of(text)
    end
    local function labels() return script_of(QA.gotoSurahLabels(q)[2]) end
    local JUZ = { false, "number_arabic", "name_arabic", "name_arabic_with_juz",
        "ordinal_arabic", "number_latin", "name_latin", "name_latin_with_juz" }
    local SURAH = { false, "auto", "arabic", "arabic_with_surat", "latin", "latin_with_surat" }
    local apart, stored = {}, {}
    for _i, jd in ipairs(JUZ) do
        for _j, sd in ipairs(SURAH) do
            local case = "juz " .. tostring(jd or "unsaved") .. ", surah " .. tostring(sd or "unsaved")
            for _k, label_first in ipairs({ true, false }) do
                for k in pairs(set) do set[k] = nil end
                set.juz_display, set.surah_display = jd or nil, sd or nil
                local l, b
                if label_first then l = labels(); b = bar() else b = bar(); l = labels() end
                if l ~= b then
                    apart[#apart + 1] = case .. (label_first and ", labels first" or ", bar first")
                        .. ": bar " .. b .. ", labels " .. l
                end
                set.juz_display, set.surah_display = nil, nil
                if next(set) then
                    local keys = {}
                    for k in pairs(set) do keys[#keys + 1] = k end
                    table.sort(keys)
                    stored[#stored + 1] = case .. ": " .. table.concat(keys, ",")
                end
            end
        end
    end
    eq(table.concat(apart, " | "), "",
        "goto-bar: the go-to labels and the bar's surah name share their script, in every juz and surah format")
    eq(table.concat(stored, " | "), "", "goto-bar: neither the bar nor the labels store a default")
    -- by name, with the surah format at "auto": the bar's four Arabic juz
    -- formats, and nothing saved at all
    for _i, jd in ipairs({ "number_arabic", "name_arabic", "name_arabic_with_juz", "ordinal_arabic" }) do
        for k in pairs(set) do set[k] = nil end
        set.juz_display, set.surah_display = jd, "auto"
        eq(labels(), "Arabic", "goto-bar: with the juz format " .. jd .. ", the go-to labels are Arabic")
    end
    for k in pairs(set) do set[k] = nil end
    eq(labels() .. "/" .. bar(), "Arabic/Arabic",
        "goto-bar: with nothing saved, the labels and the bar are Arabic (the bar's defaults)")
end)() end

-- D-R3-4: terminology unification — string-parity pin. ONE canonical
-- name per connection layer everywhere ("Similar ayahs" / "Themes" /
-- "Repeated phrases" / "Topics"; "Translations" for the text row,
-- D-R3-3); legacy variants must never reappear in any plugin surface.
do
    local tfiles = {
        "main.lua", "quran_actions.lua", "quran_ayahpopup.lua",
        "quran_browser.lua", "quran_marks.lua", "quran_qul.lua",
        "quran_reader.lua", "quran_roots.lua", "quran_bands.lua",
    }
    local tsrcs = {}
    for _i, f in ipairs(tfiles) do
        local fh = assert(io.open(PLUGIN_DIR .. "/" .. f, "r"))
        tsrcs[f] = fh:read("*a"); fh:close()
    end
    local banned = {
        '_("Mutashabihat")', '_("Theme starts")', '_("Themes here")',
        '_("Topics here")', '_("Similar to")', '_("All similar")',
        '_("Phrases")', '_("Similar")', '_("Read")',
        '_("Read (text & translation)")', '_("Text & translation")',
    }
    for _j, b in ipairs(banned) do
        local hits = {}
        for _i, f in ipairs(tfiles) do
            if tsrcs[f]:find(b, 1, true) then table.insert(hits, f) end
        end
        eq(table.concat(hits, ","), "",
            "r3-terms: no surface carries legacy " .. b)
    end
    local QM4 = dofile(PLUGIN_DIR .. "/quran_marks.lua")
    local canon = {}
    for _i, l in ipairs(QM4.LAYERS) do
        canon[l.key] = { label = l.label, long = l.long_label }
    end
    eq(canon.mutashabihat.label, "Repeated phrases",
        "r3-terms: phrase layer canonical short name")
    eq(canon.mutashabihat.long, "Repeated phrases (mutashabihat)",
        "r3-terms: phrase layer settings long form")
    eq(canon.themes.label, "Themes", "r3-terms: theme layer canonical")
    eq(canon.similar.label, "Similar ayahs",
        "r3-terms: similar layer canonical")
end

-- Settings menu reorg (owner 2026-07-21): the flat top-level list is grouped
-- into thematic submenus (sub-groupings) delimited by gray-bar separators.
-- Source-position pin: group parents appear in the intended top-level order,
-- and relocated rows sit INSIDE their group (between its parent and the next).
do
    local fh = assert(io.open(PLUGIN_DIR .. "/main.lua", "r"))
    local msrc = fh:read("*a"); fh:close()
    -- match the menu-ROW form ('text = _("…")'); some labels also appear as
    -- dialog titles ('title = _("Quran dictionary order")') earlier in the file
    local function pos(name) return msrc:find('text = _("' .. name .. '")', 1, true) end
    -- new sub-grouping submenus exist
    for _i, g in ipairs({ "Reading windows", "Lookups & popups",
        "Dictionaries & translations", "Connections & marking", "Book & library" }) do
        eq(pos(g) ~= nil, true, "menu-reorg: '" .. g .. "' sub-grouping present")
    end
    -- top-level order: launchers, then the config groups, then the bars, then book
    local order = { "Open quick panel", "Open Quran Explorer", "Reading windows",
        "Lookups & popups", "Dictionaries & translations", "Connections & marking",
        "Status bar", "Header bar", "Book & library" }
    local prev = 0
    for _i, name in ipairs(order) do
        local p = pos(name)
        eq(p ~= nil and p > prev, true, "menu-reorg: '" .. name .. "' in top-level order")
        prev = p or prev
    end
    -- relocated children nest under their group (position between parents)
    eq(pos("Quran dictionary order") > pos("Dictionaries & translations")
        and pos("Quran dictionary order") < pos("Connections & marking"), true,
        "menu-reorg: dictionary order nested under Dictionaries & translations")
    eq(pos("Restore book data after update") > pos("Book & library"), true,
        "menu-reorg: Restore book data relocated into Book & library")
    -- the dense bars keep internal separators between their metric groups
    local sepcount = select(2, msrc:gsub("separator = true", ""))
    eq(sepcount >= 9, true, "menu-reorg: separators divide the groups (>= 9)")
end

-- plugin-menu-fixes (2026-12-11): the settings' defaults. KOReader's
-- readSetting(key, default) WRITES the default into the settings when the
-- key is absent, and the plugin's next flush keeps it as the reader's own
-- choice. On the code before, the menu's long-press row read "popup" that
-- way: a reader who had opened the menu had "popup" stored, and from then
-- on a long-press opened the resources popup, while the press's own
-- default is the ayah card. The plugin reads a setting with a default only
-- through quran_settings.read, which stores nothing; each default stands
-- once, in its table. Then the menu itself, built from main.lua's own
-- code: the long-press row names what the press opens, "Minimal popups"
-- has KOReader's one tick, a choice of grammar dictionary is written to
-- disk, and every help text holds one sentence a line (the rule of the
-- quick panel's block above, harness.sentenceLines).
do (function()
    local SL = harness.sentenceLines
    local okqs, QS = pcall(require, "quran_settings")
    if not okqs or type(QS) ~= "table" then QS = nil end
    eq(QS ~= nil and type(QS.read) == "function" and type(QS.DEFAULTS) == "table", true,
        "settings: quran_settings.lua holds the defaults and the read")

    -- Every readSetting call of the plugin's own Lua files, read as code:
    -- comments and the insides of strings are blanked first, so a comma or
    -- a bracket in them counts for nothing. A call with a second argument
    -- passes a default, which KOReader stores.
    local function code_of(s)
        local out, i, n = {}, 1, #s
        while i <= n do
            local k = s:find("[%-\"'%[]", i)
            if not k then out[#out + 1] = s:sub(i) break end
            out[#out + 1] = s:sub(i, k - 1)
            local c, j = s:sub(k, k), nil
            if c == "-" then
                if s:sub(k + 1, k + 1) == "-" then
                    local eqs = s:match("^%[(=*)%[", k + 2)
                    if eqs then
                        j = select(2, s:find("]" .. eqs .. "]", k + 4 + #eqs, true)) or n
                    else
                        j = (s:find("\n", k, true) or (n + 1)) - 1
                    end
                end
            elseif c == "[" then
                local eqs = s:match("^%[(=*)%[", k)
                if eqs then
                    j = select(2, s:find("]" .. eqs .. "]", k + 2 + #eqs, true)) or n
                end
            else
                j = k + 1
                while j <= n do
                    local d = s:sub(j, j)
                    if d == "\\" then j = j + 2
                    elseif d == c or d == "\n" then break
                    else j = j + 1 end
                end
            end
            if j then
                out[#out + 1] = (s:sub(k, j):gsub("[^\n]", " "))
                i = j + 1
            else
                out[#out + 1] = c
                i = k + 1
            end
        end
        return table.concat(out)
    end
    local function stored_reads(code)
        local found, n_calls, from, line, at = {}, 0, 1, 1, 1
        while true do
            local a, b = code:find("readSetting%s*%(", from)
            if not a then break end
            n_calls = n_calls + 1
            line = line + select(2, code:sub(at, a):gsub("\n", ""))
            at = a + 1
            local depth, commas, j = 1, 0, b + 1
            while j <= #code and depth > 0 do
                local d = code:sub(j, j)
                if d == "(" or d == "{" or d == "[" then depth = depth + 1
                elseif d == ")" or d == "}" or d == "]" then depth = depth - 1
                elseif d == "," and depth == 1 then commas = commas + 1 end
                j = j + 1
            end
            if commas > 0 then found[#found + 1] = line end
            from = b + 1
        end
        return found, n_calls
    end
    -- the scan at work on a text whose answer is known
    local probe = table.concat({
        'local a = s:readSetting("k", 1)',
        '-- s:readSetting("c", 2)',
        'local b = s:readSetting("k")',
        'local t = "s:readSetting(\\"x\\", 3)"',
        'local u = s:readSetting(f(1, 2))',
        '--[[ s:readSetting("d", 4) ]]',
        'local v = s:readSetting(',
        '    "k", { 1, 2 })',
        "local w = s:readSetting('k' --[=[, 5]=])",
    }, "\n")
    eq(table.concat((stored_reads(code_of(probe))), ","), "1,7",
        "settings-scan: on a known text the scan finds the two reads that pass a default, and only those")
    local files = {}
    local h = io.popen("ls -1 '" .. PLUGIN_DIR .. "'")
    if h then
        for name in h:lines() do
            if name:match("%.lua$") then files[#files + 1] = name end
        end
        h:close()
    end
    table.sort(files)
    local stored, n_calls, read = {}, 0, 0
    for _i, name in ipairs(files) do
        local fh = io.open(PLUGIN_DIR .. "/" .. name, "r")
        if fh then
            local text = fh:read("*a")
            fh:close()
            read = read + 1
            local found, n = stored_reads(code_of(text))
            n_calls = n_calls + n
            for _j, line in ipairs(found) do stored[#stored + 1] = name .. ":" .. line end
        end
    end
    eq(#files > 0 and read == #files, true,
        "settings-scan: every Lua file of the plugin is read (" .. read .. " of " .. #files .. ")")
    eq(n_calls > 0, true, "settings-scan: the scan sees the plugin's reads (" .. n_calls .. ")")
    eq(table.concat(stored, " "), "",
        "settings-scan: no readSetting call in the plugin passes a default (KOReader would store it)")

    -- the read: the reader's value, else the default; it stores nothing
    local st, flushes = {}, 0
    local settings = {
        -- as KOReader's LuaSettings: a default given for an absent key is
        -- stored
        readSetting = function(_, k, d)
            if d and st[k] == nil then st[k] = d end
            return st[k]
        end,
        saveSetting = function(_, k, v) st[k] = v end,
        delSetting = function(_, k) st[k] = nil end,
        isTrue = function(_, k) return st[k] == true end,
        isFalse = function(_, k) return st[k] == false end,
        nilOrTrue = function(_, k) return st[k] ~= false end,
        nilOrFalse = function(_, k) return st[k] ~= true end,
        has = function(_, k) return st[k] ~= nil end,
        flush = function() flushes = flushes + 1 end,
    }
    local function clear() for k in pairs(st) do st[k] = nil end end
    if QS then
        eq(QS.read(settings, "ayah_longpress_action"), "card",
            "settings: with nothing saved, a key's default")
        eq(QS.read(settings, "marks_style_phrases", "underline"), "underline",
            "settings: a key of a family takes the default its caller gives")
        eq(QS.read(settings, "juz_display", "other"), "number_arabic",
            "settings: a key of the table keeps the table's default")
        eq(QS.read(nil, "header_font_size"), 13, "settings: with no settings at all, the default")
        eq(next(st), nil, "settings: a read stores nothing")
        st.ayah_longpress_action = "popup"
        eq(QS.read(settings, "ayah_longpress_action"), "popup", "settings: the reader's own value wins")
        clear()
        -- each default as the code that acts on it read it before
        local pairs_ = {}
        for k, v in pairs(QS.DEFAULTS) do pairs_[#pairs_ + 1] = k .. "=" .. tostring(v) end
        table.sort(pairs_)
        eq(table.concat(pairs_, " "), "ayah_longpress_action=card header_font_size=13"
            .. " header_juz_display=ordinal_arabic header_page_display=arabic"
            .. " header_surah_display=arabic_with_surat header_text_gray=5"
            .. " juz_display=number_arabic reader_paging_mode=auto reader_text_layout=auto"
            .. " similar_min_score=80 surah_display=auto",
            "settings: the defaults, each as the code that acts on it read it before")
        local ar = {}
        for k in pairs(QS.ARABIC_JUZ) do ar[#ar + 1] = k end
        table.sort(ar)
        eq(table.concat(ar, " "), "name_arabic name_arabic_with_juz number_arabic ordinal_arabic",
            "settings: the four juz formats the bar writes in Arabic")
    end

    -- the menu, built from main.lua's own code
    local MQ = assert(loadstring("local _ = function(s) return s end\nlocal Quran = {}\n"
        .. extract("function Quran:addToMainMenu(menu_items)", "\nreturn Quran")
        .. "\nreturn Quran\n"))()
    local DVQ = assert(loadstring("local Quran = {}\n"
        .. extract("function Quran:_divertAyahAction", "--- Open a FRESH ayah-keyed dictionary popup")
        .. "\nreturn Quran\n"))()
    local q = {
        settings = settings,
        ui = { document = {} },
        _is_quran_book = true,
        _readerModule = function() return QRD end,
        _marksModule = function() return dofile(PLUGIN_DIR .. "/quran_marks.lua") end,
        _markerModule = function() return dofile(PLUGIN_DIR .. "/quran_marker.lua") end,
        _translationMenuItems = function() return {} end,
        _booksFolder = function() return nil end,
        -- Setup's rows have their own check (its menu's block)
        _setupModule = function() return nil end,
    }
    local mi = {}
    local okb, errb = pcall(MQ.addToMainMenu, q, mi)
    eq(okb, true, "settings-menu: the menu builds" .. (okb and "" or (": " .. tostring(errb))))
    local helps, errs, seen = {}, {}, {}
    local function walk(items, path)
        if type(items) ~= "table" or seen[items] then return end
        seen[items] = true
        for _i, it in ipairs(items) do
            if type(it) == "table" then
                local name = it.text
                if not name and it.text_func then
                    local okn, v = pcall(it.text_func)
                    name = okn and v or "?"
                end
                local where = path .. " > " .. tostring(name)
                local text = it.help_text
                if it.help_text_func then
                    local okh, v = pcall(it.help_text_func)
                    if okh then text = v else errs[#errs + 1] = where .. ": " .. tostring(v) end
                end
                if type(text) == "string" and text ~= "" then helps[#helps + 1] = { where, text } end
                walk(it.sub_item_table, where)
                if it.sub_item_table_func then
                    local oks, v = pcall(it.sub_item_table_func)
                    if oks then walk(v, where) else errs[#errs + 1] = where .. ": " .. tostring(v) end
                end
            end
        end
    end
    for k, v in pairs(mi) do walk({ v }, tostring(k)) end
    clear()
    eq(table.concat(errs, " | "), "", "settings-menu: every part of the menu built when it is shown builds here")
    local bad = {}
    for _i, hp in ipairs(helps) do
        for _j, f in ipairs(SL(hp[2])) do bad[#bad + 1] = hp[1] .. ": " .. f end
    end
    eq(table.concat(bad, " | "), "", "settings-menu: every help text of the menu holds one sentence a line")
    -- the walk reached 58 help texts on 2026-12-11 (Setup's rows aside);
    -- fewer means it stopped early, not that the menu has fewer
    eq(#helps >= 58, true, "settings-menu: the walk reaches the menu's help texts (" .. #helps .. ")")

    local function find_row(pred)
        local hit, seen2 = nil, {}
        local function go(items)
            if type(items) ~= "table" or seen2[items] or hit then return end
            seen2[items] = true
            for _i, it in ipairs(items) do
                if type(it) == "table" and not hit then
                    if pred(it) then hit = it return end
                    go(it.sub_item_table)
                end
            end
        end
        for _k, v in pairs(mi) do go({ v }) end
        return hit
    end
    local function first_text(it)
        local first = type(it.sub_item_table) == "table" and it.sub_item_table[1]
        return type(first) == "table" and first.text or nil
    end

    -- The long-press row names what the press opens. The press runs here
    -- from main.lua's own code, with every target there to open.
    local lp = find_row(function(it)
        return first_text(it) == "Ayah card \194\183 connections & reading"
    end)
    eq(lp ~= nil and type(lp.text_func) == "function", true, "longpress: the menu's row")
    if lp and lp.text_func then
        local opened
        local dq = {
            settings = settings,
            ui = {},
            _ayahPopupModule = function()
                return { show = function() opened = "card" end }
            end,
            _actionsModule = function() return { showBrowser = function() end } end,
            canReaderTafsir = function() return true end,
            _installedTafsirs = function() return { "T" } end,
            openTafsirReader = function() opened = "tafsir" return true end,
            openBrowserAtAyah = function() opened = "ayah_page" end,
            _readerModule = function()
                return { showAyah = function() opened = "translation" end }
            end,
            _textModule = function()
                return { ensureDb = function() return {} end, ayah = function() return true end }
            end,
        }
        local keep_tick = UIM.nextTick
        UIM.nextTick = function(_, fn) fn() end
        local function press()
            opened = nil
            local diverted = DVQ._divertAyahAction(dq, 2, 255)
            return diverted and opened or "popup"
        end
        local function row()
            return (lp.text_func():gsub("^Ayah long%-press opens: ", ""))
        end
        local NAME = { card = "ayah card", popup = "resources popup", tafsir = "preferred tafsir",
            ayah_page = "ayah page", translation = "translation" }
        clear()
        local row1 = row()
        local press1 = press()
        eq(row1 .. " / " .. NAME[press1], "ayah card / ayah card",
            "longpress: with nothing saved, the row names the ayah card, and the press opens it (row read first)")
        eq(next(st), nil, "longpress: the row and the press store nothing")
        clear()
        local press2 = press()
        local row2 = row()
        eq(row2 .. " / " .. NAME[press2], "ayah card / ayah card",
            "longpress: with nothing saved, the same with the press first")
        eq(next(st), nil, "longpress: the press and the row store nothing")
        local apart = {}
        for _i, v in ipairs({ "card", "popup", "tafsir", "ayah_page", "translation", "zzz" }) do
            clear()
            st.ayah_longpress_action = v
            local r, p = row(), press()
            if r ~= NAME[p] then apart[#apart + 1] = v .. ": row " .. r .. ", press " .. NAME[p] end
        end
        eq(table.concat(apart, " | "), "",
            "longpress: with each value saved, an unknown one too, the row names what the press opens")
        -- the choices: the default ticked with nothing saved; a tap saves
        clear()
        local ticked = {}
        for _i, it in ipairs(lp.sub_item_table) do
            if it.checked_func and it.checked_func() then ticked[#ticked + 1] = it.text end
        end
        eq(table.concat(ticked, ", "), "Ayah card \194\183 connections & reading",
            "longpress: with nothing saved, the default's choice is the one ticked")
        eq(next(st), nil, "longpress: drawing the choices stores nothing")
        local f0 = flushes
        lp.sub_item_table[2].callback()
        eq(st.ayah_longpress_action .. "/" .. row() .. "/" .. NAME[press()],
            "popup/resources popup/resources popup",
            "longpress: a tap on Resources popup saves it; the row and the press follow")
        eq(flushes, f0 + 1, "longpress: and it is written to disk")
        clear()
        UIM.nextTick = keep_tick
    end

    -- "Minimal popups": one tick, KOReader's, from checked_func
    local mp = find_row(function(it)
        return type(it.help_text) == "string" and it.help_text:find("^Ayah resources opened from the book") ~= nil
    end)
    eq(mp ~= nil, true, "settings-menu: the Minimal popups row")
    if mp then
        st.quran_simple_mode = true
        eq(mp.text or (mp.text_func and mp.text_func()), "Minimal popups",
            "settings-menu: Minimal popups draws no tick of its own")
        eq(type(mp.checked_func) == "function" and mp.checked_func(), true,
            "settings-menu: KOReader ticks it, from checked_func")
        clear()
    end
    -- a choice of grammar dictionary is written to disk at once
    local pg = find_row(function(it) return first_text(it) == "Auto (fullest installed)" end)
    eq(pg ~= nil, true, "settings-menu: the Preferred grammar dictionary row")
    if pg then
        local unwritten = {}
        for _i, c in ipairs(pg.sub_item_table) do
            local before = flushes
            c.callback()
            if flushes == before then unwritten[#unwritten + 1] = c.text end
        end
        eq(table.concat(unwritten, ", "), "",
            "settings-menu: each choice of grammar dictionary is written to disk at once")
        clear()
    end
end)() end

-- D-R3-1: theme heading bands (CSS generation + style-tweak toggle)
do
    local QBN = dofile(PLUGIN_DIR .. "/quran_bands.lua")
    eq(QBN.cssEscape('a "b" \\ c'), 'a \\"b\\" \\\\ c', "bands: css escaping")
    local css = QBN.generateCss({
        { surah = 2, ayah_from = 6, theme = "Warning" },
        { surah = 2, ayah_from = 6, theme = "Zeal" },
        { surah = 2, ayah_from = 45, theme = 'Say "help"' },
        { surah = 3, ayah_from = 1, theme = "Opening" },
    })
    eq(css:find("p.ayah-text::before", 1, true) ~= nil, true,
        "bands: shared block rule present")
    eq(css:find('p#ayah-2-6::before { content: "1) Warning · Zeal"', 1, true) ~= nil,
        true, "bands: same-ayah themes merge into one numbered band")
    eq(css:find('p#ayah-2-45::before { content: "2) Say \\"help\\""', 1, true) ~= nil,
        true, "bands: per-surah numbering + escaped quotes")
    eq(css:find('p#ayah-3-1::before { content: "1) Opening"', 1, true) ~= nil,
        true, "bands: numbering restarts per surah")
    eq(css, QBN.generateCss({
        { surah = 2, ayah_from = 6, theme = "Warning" },
        { surah = 2, ayah_from = 6, theme = "Zeal" },
        { surah = 2, ayah_from = 45, theme = 'Say "help"' },
        { surah = 3, ayah_from = 1, theme = "Opening" },
    }), "bands: byte-deterministic (render-cache hash stability)")

    if have_qul and sq3_ok then
        local QQb = dofile(PLUGIN_DIR .. "/quran_qul.lua")
        local bconn = QQb.openPath(qul_db)
        local all = QBN.allThemes(bconn)
        eq(#all, 1049, "bands-db: all QUL ayah-theme rows (issue #3 dataset)")
        local real_css = QBN.generateCss(all)
        eq(select(2, real_css:gsub("::before { content:", "")) > 900, true,
            "bands-db: ~1k content rules generated")
        eq(real_css, QBN.generateCss(QBN.allThemes(bconn)),
            "bands-db: full stylesheet deterministic")
    else
        harness.skip("bands-db tests (qul build or sqlite binding unavailable)")
    end

    -- toggle wiring over a fake ReaderStyleTweak
    package.preload["ui/widget/notification"] =
        package.preload["ui/widget/notification"] or function()
            return { new = function(_, spec) return spec end }
        end
    local applied = 0
    local st = {
        enabled = true,
        doc_tweaks = {},
        tweaks_by_id = {},
        updateCssText = function(_self, apply)
            if apply then applied = applied + 1 end
        end,
    }
    local bq2 = {
        ui = { styletweak = st },
        _qulModule = function() return nil end,  -- forces the css-file miss
    }
    eq(QBN.enabled(bq2), false, "bands: disabled by default")
    local ok2, err2 = QBN.setEnabled(bq2, true)
    eq(ok2 == nil and err2 ~= nil, true,
        "bands: enable without the qul package fails loud")
    -- with a css file already on disk the enable path registers + applies
    QBN.ensureCssFile = function() return "/tmp/fake.css" end
    eq(QBN.setEnabled(bq2, true), true, "bands: enable succeeds")
    eq(st.doc_tweaks[QBN.TWEAK_ID], true, "bands: doc tweak enabled (sidecar-persisted)")
    eq(st.tweaks_by_id[QBN.TWEAK_ID] ~= nil, true,
        "bands: first-session registry injection")
    eq(st.tweaks_by_id[QBN.TWEAK_ID].css_path, "/tmp/fake.css",
        "bands: injected entry carries css_path")
    eq(applied, 1, "bands: applied immediately (one re-render)")
    QBN.setEnabled(bq2, false)
    eq(st.doc_tweaks[QBN.TWEAK_ID], nil, "bands: disable removes the doc tweak")
    eq(applied, 2, "bands: removal re-applies")
    eq(QBN.enabled(bq2), false, "bands: reads back disabled")
end

-- REAL-ENGINE integration: load the actual CREngine + a real built EPUB
-- (marks: the overlay's box primitive runs against the real engine below)
-- and run the REAL detection/jump code against it (the 2026-07-12 anchor
-- root cause was only visible here — every pure-Lua fake had encoded the
-- wrong assumption that "#ayah-S-A" resolves).
local APP = KO_DIR
local CRE_BOOK = harness.books.cre
local book_f = io.open(CRE_BOOK)
if book_f then book_f:close() end
package.cpath = APP .. "/?.so;" .. APP .. "/libs/?.so;" .. package.cpath
local cre_ok, cre = pcall(require, "libs/libkoreader-cre")
if book_f and cre_ok then
    cre.initCache(harness.tmp("cr3cache"), 1024 * 1024 * 32, true, 40)
    pcall(cre.initHyphDict, APP .. "/data/hyph/")
    pcall(cre.registerFont, APP .. "/fonts/noto/NotoSans-Regular.ttf")
    pcall(cre.registerFont, APP .. "/fonts/noto/NotoNaskhArabic-Regular.ttf")
    -- Run the whole leg under BOTH xpointer serializations: the legacy
    -- DOM version (books first opened before crengine 137cba4a keep it in
    -- their sidecar) and the engine's latest (every never-opened book on a
    -- KOReader carrying 137cba4a, i.e. nightlies since 2026-08-14).
    local LATEST = cre.getLatestDomVersion and cre.getLatestDomVersion() or 20240114
    local DOMS = { 20240114 }
    if LATEST > 20240114 then DOMS[#DOMS + 1] = LATEST end
    for _, DOMV in ipairs(DOMS) do
    local doc = cre.newDocView(600, 800, 0)
    doc:setIntProperty("crengine.render.requested_dom_version", DOMV)
    assert(doc:loadDocument(CRE_BOOK), "cre: loadDocument failed")
    doc:renderDocument()
    -- (the view xpointer's fragment and its shape: on every page, in the
    -- block after the flow layout's checks)
    local cq = {
        ui = { document = doc },
        bookAyahCount = function(_, ss) return ss == 77 and 50 or nil end,
        _findSurahForPage = function(_, _) return 77 end,
    }
    local p77 = QA.resolveAnchorPage(cq, 77, nil)
    eq(p77 ~= nil and p77 > 1, true, "cre: surah-77 header resolves to a real page")
    local p33 = QA.resolveAnchorPage(cq, 77, 33)
    eq(p33 ~= nil and p33 > p77, true, "cre: ayah end-marker resolves past the header")
    doc:gotoPage(p33)
    local ds, da = QA.findAyahForPage(cq, doc:getCurrentPage())
    eq(ds, 77, "cre: detection surah")
    -- EXACT, against geometry (never the plugin's own patterns): the top
    -- ayah of a start-anchored book = the last ayah block whose top is
    -- at or above the view-top position
    local gprefix = QA.fragPrefix(doc:getXPointer())
    local function geomTop()
        local yc = doc:getPosFromXPointer(doc:getXPointer())
        local t = 1
        for a2 = 1, 50 do
            local ya = doc:getPosFromXPointer("#" .. gprefix .. "ayah-77-" .. a2)
            if ya and ya > 0 and ya <= yc then t = a2 else break end
        end
        return t
    end
    eq(da, geomTop(), "cre[" .. DOMV .. "]: detected ayah is EXACT on the jumped page")
    -- the containment path must fire on this layout (view-top block is
    -- an ayah paragraph carrying id= or ayah-ref)
    local okh, html = pcall(doc.getHTMLFromXPointer, doc, doc:getXPointer(), 0, true)
    local ch = okh and html and
        (QA.blockAyahId(html) or html:match('class="ayah%-ref">%d+:%d+<'))
    eq(ch ~= nil, true, "cre: containment marker present on the view-top block")
    -- every page of the surah: exact top ayah + range end (the plugin's
    -- own definition: the last ayah whose anchor sits on this page)
    do
        local pend = QA.resolveAnchorPage(cq, 77, 50)
        local pages, bad_first, bad_last = 0, 0, 0
        for pg = p77 + 1, pend do
            doc:gotoPage(pg)
            local truth = geomTop()
            local _s2, got = QA.findAyahForPage(cq, doc:getCurrentPage())
            local _r, rf, rl = QA.visibleAyahRange(cq)
            local tlast = truth
            for a2 = truth + 1, 50 do
                if doc:getPageFromXPointer("#" .. gprefix .. "ayah-77-" .. a2) == pg then tlast = a2 end
            end
            pages = pages + 1
            if got ~= truth or rf ~= truth then bad_first = bad_first + 1 end
            if rl ~= tlast then bad_last = bad_last + 1 end
        end
        eq(pages > 0, true, "cre[" .. DOMV .. "]: surah 77 page sweep ran (" .. pages .. " pages)")
        eq(bad_first, 0, "cre[" .. DOMV .. "]: top ayah exact on every page of 77")
        eq(bad_last, 0, "cre[" .. DOMV .. "]: range end exact on every page of 77")
        doc:gotoPage(p33)
    end
    -- anchor convention: this ayah-inline book puts the id on the ayah's
    -- own <p> (probed 2026-07-12) — jumps must resolve anchor A itself
    eq(QA.anchorConvention(cq), "start", "cre: ayah-inline book is start-anchored")
    local p32 = QA.resolveAnchorPage(cq, 77, 32)
    eq(p32 ~= nil and p33 ~= nil and p32 <= p33, true,
        "cre: monotone anchors for the goto fix")
    -- visible range on the page we jumped to: starts at the detected ayah
    cq.bookAyahCount = function(_, ss) return ss == 77 and 50 or nil end
    local rs2, rf2, rl2 = QA.visibleAyahRange(cq)
    eq(rs2, 77, "cre: visible range surah")
    eq(rf2 ~= nil and rl2 ~= nil and rf2 <= rl2, true,
        "cre: visible range well-formed (" .. tostring(rf2) .. "-" .. tostring(rl2) .. ")")
    eq(rf2 == da, true, "cre: range starts at the detected ayah")
    -- D-R2-5 spike: ayah anchor range -> screen boxes, the in-book
    -- marking layer's core primitive (drawing is already proven by the
    -- header overlay's paintTo hook). Same engine call highlights use
    -- (CreDocument:getScreenBoxesFromPositions wraps it).
    local mprefix = QA.fragPrefix(doc:getXPointer())
    local mk0 = "#" .. (mprefix or "") .. "ayah-77-33"
    local mk1 = "#" .. (mprefix or "") .. "ayah-77-34"
    local okb, mboxes = pcall(doc.getWordBoxesFromPositions, doc, mk0, mk1, true)
    eq(okb and type(mboxes) == "table" and #mboxes > 0, true,
        "cre-spike: ayah anchor range yields word boxes (marking feasible)")
    if okb and type(mboxes) == "table" and mboxes[1] then
        local mb = mboxes[1]
        eq(mb.x1 ~= nil and mb.x0 ~= nil and mb.x1 > mb.x0 and mb.y1 >= mb.y0,
            true, "cre-spike: box geometry sane")
    end
    -- D-R2-5 overlay: the marks module's full box primitive (anchor
    -- pair per convention -> word boxes) against the real engine
    do
        local QMc = dofile(PLUGIN_DIR .. "/quran_marks.lua")
        cq._actionsModule = function() return QA end
        local mkb = QMc.ayahBoxes(cq, 77, 33)
        eq(type(mkb) == "table" and #mkb > 0, true,
            "cre-marks: ayahBoxes resolves real word boxes")
        eq(QMc.ayahBoxes(cq, 77, 9999), nil,
            "cre-marks: missing anchors degrade to nil, never crash")
        cq._actionsModule = nil
    end
    -- pin the engine's compareXPointers sign convention every detection
    -- path relies on (earlier-in-DOM first argument -> +1)
    doc:gotoPage(p77)
    local sign_a = doc:getXPointer()
    doc:gotoPage(p33)
    local sign_b = doc:getXPointer()
    eq(doc:compareXPointers(sign_a, sign_b), 1,
        "cre: compareXPointers sign — earlier first arg = +1")
    eq(doc:compareXPointers(sign_b, sign_a), -1,
        "cre: compareXPointers sign — later first arg = -1")
    doc:close()
    end -- for DOMS
    -- flow layout (end-anchored), when the flowing book is built: the
    -- convention probe must say "end" (inline-block end markers fooled
    -- it before 2026-10-01) and detection must stay exact
    local FLOW_BOOK = harness.books.flow
    local ff = io.open(FLOW_BOOK)
    if ff then
        ff:close()
        for _, DOMV in ipairs(DOMS) do
            local fdoc = cre.newDocView(600, 800, 0)
            fdoc:setIntProperty("crengine.render.requested_dom_version", DOMV)
            assert(fdoc:loadDocument(FLOW_BOOK), "cre: flow loadDocument failed")
            fdoc:renderDocument()
            local fq = {
                ui = { document = fdoc },
                bookAyahCount = function(_, ss) return ss == 18 and 110 or nil end,
                _findSurahForPage = function(_, _) return 18 end,
            }
            local f18 = QA.resolveAnchorPage(fq, 18, nil)
            fdoc:gotoPage(f18 + 1)
            eq(QA.anchorConvention(fq), "end", "cre-flow[" .. DOMV .. "]: flow book is end-anchored")
            local fprefix = QA.fragPrefix(fdoc:getXPointer())
            local fend = QA.resolveAnchorPage(fq, 18, 110)
            local bad, pages = 0, 0
            for pg = f18 + 1, fend do
                fdoc:gotoPage(pg)
                local truth = 110
                for a2 = 1, 110 do
                    if fdoc:getPageFromXPointer("#" .. fprefix .. "ayah-18-" .. a2) >= pg then
                        truth = a2
                        break
                    end
                end
                local _s3, got = QA.findAyahForPage(fq, fdoc:getCurrentPage())
                pages = pages + 1
                if got ~= truth then bad = bad + 1 end
            end
            eq(pages > 0 and bad == 0, true,
                "cre-flow[" .. DOMV .. "]: top ayah exact on every page of 18 (" .. bad .. "/" .. pages .. " off)")
            fdoc:close()
        end
    else
        harness.skip("cre flow-layout checks (no " .. FLOW_BOOK .. ")")
    end
    -- The view xpointer as the plugin reads it, on every page of both
    -- books (2026-12-09). The plugin builds an ayah's anchor from the
    -- fragment at the view's top (QA.fragPrefix), so every page carries
    -- one, in the shape of its DOM version, in both of KOReader's view
    -- modes (scroll, as above, and page, its default). One place carries
    -- none: the start of a book opened in scroll mode, before any page is
    -- set, when the first block starts below the top (the title page of
    -- the books built since 2026-11-19 has a 3px margin there). The engine
    -- finds no element at y=0 and gives the document's root, ".0". The
    -- plugin finds no surah there (the start compares before every
    -- surah's contents entry, and no surah starts on page 1), so it reads
    -- no prefix; its go-to still finds a surah from there. The surah
    -- lookup is main.lua's own, on the book's own contents; inside a
    -- surah it must find that surah, or its nil at the start would
    -- prove nothing.
    do
        local Q = assert(loadstring("local logger = { dbg = function() end }\nlocal Quran = {}\n"
            .. extract("local UTF8_CHAR = ", "\n") .. "\n"
            .. extract("local DIGIT_MAP = {", "-- Text mode viewer")
            .. extract("function Quran:_findSurahForPosition(pos)", "--- Called during word selection")
            .. extract("function Quran:_findSurahForPage(pageno)", "--- Current hizb")
            .. "\nreturn Quran\n"))()
        for _i, b in ipairs({ { CRE_BOOK, "cre", 77, 50 }, { FLOW_BOOK, "cre-flow", 18, 110 } }) do
            local bf = io.open(b[1])
            if bf then
                bf:close()
                for _, DOMV in ipairs(DOMS) do
                    local tag = b[2] .. "[" .. DOMV .. "]: "
                    local nofrag, other, pages = 0, 0, 0
                    for mode = 0, 1 do  -- 0 scroll, 1 page
                        local d = cre.newDocView(600, 800, mode)
                        d:setIntProperty("crengine.render.requested_dom_version", DOMV)
                        assert(d:loadDocument(b[1]), "cre: loadDocument failed")
                        d:renderDocument()
                        if mode == 0 then
                            local start = d:getXPointer()
                            local sq = {
                                ui = { document = d, toc = { toc = d:getToc(), fillToc = function() end,
                                    cleanUpTocTitle = function(_, t) return t end } },
                                _findSurahForPage = Q._findSurahForPage,
                                _findSurahForPosition = Q._findSurahForPosition,
                                bookAyahCount = function(_, s) return s == b[3] and b[4] or nil end,
                            }
                            eq(QA.findAyahForPage(sq, d:getCurrentPage()), nil,
                                tag .. "no surah at the book's start (view xpointer " .. start .. ")")
                            eq(QA.visibleAyahRange(sq), nil, tag .. "no ayah range at the book's start")
                            local ps = QA.resolveAnchorPage(sq, b[3], nil)
                            eq(ps ~= nil and ps > 1, true,
                                tag .. "the go-to finds surah " .. b[3] .. " from the book's start")
                            if ps then d:gotoPage(ps + 1) end
                            eq(QA.findAyahForPage(sq, d:getCurrentPage()), b[3],
                                tag .. "the same lookup finds surah " .. b[3] .. " inside it")
                        end
                        local shape = DOMV >= 20260812 and "^/body%[1%]/DocFragment%[%d+%]/body%[1%]/"
                            or "^/body/DocFragment%[%d+%]/body/"
                        for pg = 1, d:getPages() do
                            d:gotoPage(pg)
                            local xp = d:getXPointer()
                            if not QA.fragPrefix(xp) then
                                nofrag = nofrag + 1
                            elseif not xp:match(shape) then
                                other = other + 1
                            end
                            pages = pages + 1
                        end
                        d:close()
                    end
                    eq(nofrag, 0, tag .. "view xpointer carries its fragment on every page, scroll and page mode ("
                        .. pages .. " pages in the two)")
                    eq(other, 0, tag .. (DOMV >= 20260812 and "explicit-[1] xpointer shape (crengine 137cba4a)"
                        or "legacy xpointer shape") .. " on every page")
                end
            else
                harness.skip(b[2] .. " view-xpointer checks (no " .. b[1] .. ")")
            end
        end
    end
else
    harness.skip("cre integration tests (KOReader's engine or " .. CRE_BOOK .. " unavailable)")
end

-- Stray-dialog teardown (exit-linger fix): the quick panel, tafsir picker
-- and ayah card are top-level UIManager widgets otherwise dismissed only by
-- the user, so an open one flashed/lingered behind the book on reader close.
-- _closeStrayDialogs (fired from onCloseDocument/onCloseWidget) must close
-- every live ref and nil it. Extracted live from main.lua so it can't drift.
do
    local closed = {}
    local tdchunk = "local UIManager = { close = function(_, w) closed[#closed+1] = w end }\n"
        .. "local Quran = {}\n"
        .. extract("function Quran:_closeStrayDialogs()", "function Quran:onCloseWidget()")
        .. "\nreturn Quran, closed\n"
    -- expose `closed` to the chunk's environment
    local tdf = assert(loadstring(tdchunk))
    setfenv(tdf, setmetatable({ closed = closed }, { __index = _G }))
    local CS = tdf()

    local inst = setmetatable({
        _quick_panel_dialog = { id = "qp" },
        _tafsir_picker = { id = "tp" },
        _ayah_card = { id = "ac" },
        _goto_dialog = { id = "gd" },
    }, { __index = CS })
    inst:_closeStrayDialogs()
    eq(#closed, 4, "teardown: all four live dialogs closed")
    eq(inst._quick_panel_dialog, nil, "teardown: quick panel ref cleared")
    eq(inst._tafsir_picker, nil, "teardown: tafsir picker ref cleared")
    eq(inst._ayah_card, nil, "teardown: ayah card ref cleared")
    eq(inst._goto_dialog, nil, "teardown: goto navigator ref cleared")

    -- idempotent + tolerant of nothing open (double close, no dialogs)
    local nclosed = #closed
    inst:_closeStrayDialogs()
    eq(#closed, nclosed, "teardown: nothing to close after refs cleared")

    -- onCloseDocument / onCloseWidget both route through _closeStrayDialogs
    local dsrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    eq(dsrc:find("function Quran:onCloseDocument()", 1, true) ~= nil, true,
        "teardown: onCloseDocument handler present")
    eq(dsrc:find("function Quran:onCloseWidget()", 1, true) ~= nil, true,
        "teardown: onCloseWidget handler present")
    for _i, h in ipairs({ "onCloseDocument", "onCloseWidget" }) do
        local i = dsrc:find("function Quran:" .. h .. "()", 1, true)
        local body = dsrc:sub(i, i + 120)
        eq(body:find("_closeStrayDialogs", 1, true) ~= nil, true,
            "teardown: " .. h .. " calls _closeStrayDialogs")
    end

    -- the ayah card must stash itself on quran (else teardown can't reach it)
    local asrc = io.open(PLUGIN_DIR .. "/quran_ayahpopup.lua"):read("*a")
    eq(asrc:find("quran._ayah_card = dialog", 1, true) ~= nil, true,
        "teardown: ayah card stores its ref on quran")
end

-- F31 string parity (label semantics sweep): the renamed
-- labels exist, the OLD labels are gone, and the setting keys/ids under
-- them never changed (M3 precedent: rename strings, never keys).
do
    local msrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local rsrc = io.open(PLUGIN_DIR .. "/quran_reader.lua"):read("*a")
    local csrc = io.open(PLUGIN_DIR .. "/quran_actions.lua"):read("*a")
    -- popup row2: destination-named bridges
    eq(msrc:find('text = _("Full screen")', 1, true) ~= nil, true,
        "f31: popup promote button says Full screen")
    eq(msrc:find('text = _("Read full")', 1, true), nil,
        "f31: no Read full button label left")
    eq(msrc:find('text = _("Explorer")', 1, true) ~= nil, true,
        "f31: popup bridge button says Explorer")
    -- settings knobs renamed, keys frozen
    eq(msrc:find('{ key = "explore", label = _("Explorer button") }', 1, true)
        ~= nil, true, "f31: explore knob relabeled, key unchanged")
    eq(msrc:find('{ key = "readfull", label = _("Full screen button") }', 1, true)
        ~= nil, true, "f31: readfull knob relabeled, key unchanged")
    eq(msrc:find('id = "quran_read_full"', 1, true) ~= nil, true,
        "f31: quran_read_full id unchanged")
    -- Reader: Switch names its action (grammar/asbab views share this
    -- surface — a bare Switch read as switching THIS resource)
    eq(rsrc:find('text = _("Switch tafsir")', 1, true) ~= nil, true,
        "f31: Reader switch button says Switch tafsir")
    eq(rsrc:find('text = _("Switch")', 1, true), nil,
        "f31: no bare Switch label left in the Reader")
    eq(rsrc:find('text = _("Explorer")', 1, true) ~= nil, true,
        "f31: Reader bridge button says Explorer")
    eq(rsrc:find('text = _("Explore")', 1, true), nil,
        "f31: no bare Explore label left in the Reader")
    -- quick panel: overview row is an action (owner 2026-07-25)
    eq(csrc:find('text = _("Read surah overview")', 1, true) ~= nil, true,
        "f31: panel overview row says Read surah overview")
    -- browser surface named Explorer; gesture event id frozen
    eq(csrc:find('title = _("Quran: explorer")', 1, true) ~= nil, true,
        "f31: gesture title says Quran: explorer")
    eq(csrc:find('event = "QuranBrowser"', 1, true) ~= nil, true,
        "f31: QuranBrowser event id unchanged")
    eq(csrc:find('label = _("Explorer")', 1, true) ~= nil, true,
        "f31: panel Explorer launcher row")
end

-- ND-25 P1/P2 source pins (round 17): the kind scope threads every ayah
-- entry point; the popup + Reader carry the cross-kind More door; the
-- Reader Switch is kind-aware; Settings has the per-shelf organizer.
do
    local msrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local rsrc = io.open(PLUGIN_DIR .. "/quran_reader.lua"):read("*a")
    eq(msrc:find('self._dict_kind_scope = k or "auto"', 1, true) ~= nil,
        true, "nd25-pin: openAyahPopup derives the kind scope (auto)")
    eq(msrc:find('self._dict_kind_scope = "overview"', 1, true) ~= nil,
        true, "nd25-pin: overview popup pins the overview ring")
    eq(msrc:find(
        'self._dict_kind_scope = self._dict_kind_scope or "overview"',
        1, true) ~= nil, true,
        "nd25-pin: overview nav keeps the overview ring")
    eq(msrc:find('if k then self._dict_kind_scope = k end', 1, true)
        ~= nil, true,
        "nd25-pin: in-popup nav derives the kind from the displayed dict")
    eq(msrc:find('id = "quran_more"', 1, true) ~= nil, true,
        "nd25-pin: popup carries the More (cross-kind) button")
    eq(msrc:find('{ key = "more", label = _("More button', 1, true) ~= nil,
        true, "nd25-pin: More button has its popup-layer knob")
    eq(msrc:find('text = _("Ayah resources: order & visibility")', 1, true)
        ~= nil, true, "nd25-pin: Settings per-shelf organizer door")
    eq(rsrc:find('text = _("Switch grammar")', 1, true) ~= nil, true,
        "nd25-pin: Reader within-kind grammar switch")
    eq(rsrc:find('id = "qr_more"', 1, true) ~= nil, true,
        "nd25-pin: Reader carries the More (cross-kind) button")
    eq(rsrc:find('actions.classifyDict(dict) or "tafsir"', 1, true) ~= nil,
        true, "nd25-pin: Reader Switch resolves the current kind")
end

-- Round 18 source pins: the Explorer/Reader context flag threads every
-- full-screen-origin open (Minimal popups = book default only)
do
    local msrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    local bsrc = io.open(PLUGIN_DIR .. "/quran_browser.lua"):read("*a")
    local rsrc = io.open(PLUGIN_DIR .. "/quran_reader.lua"):read("*a")
    eq(msrc:find("_openTargetFor(kind, opts.explorer)", 1, true) ~= nil,
        true, "rd18-pin: openTafsirReader passes the caller context")
    eq(msrc:find("explorer = opts and opts.explorer", 1, true) ~= nil,
        true, "rd18-pin: tafsir picker forwards the context")
    local _, n_ov = bsrc:gsub('_openTargetFor%("overview", true%)', "")
    eq(n_ov, 3, "rd18-pin: all 3 browser overview checks are Explorer-scoped")
    local _, n_ex = bsrc:gsub("explorer = true", "")
    eq(n_ex >= 2, true,
        "rd18-pin: browser ayah-page + resource-entry opens flagged")
    eq(rsrc:find("opts.explorer = true", 1, true) ~= nil, true,
        "rd18-pin: Reader-originated routing stays full screen")
end

-- Round 19 source pins: ND-27 slice 1 (card word-grammar row) · ND-25
-- P3 (Dictionaries index + per-dict About pages) · goto neighbor
-- preview (picker-wheel dim rows)
do
    local asrc = io.open(PLUGIN_DIR .. "/quran_ayahpopup.lua"):read("*a")
    local bsrc = io.open(PLUGIN_DIR .. "/quran_browser.lua"):read("*a")
    local ssrc = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    local gsrc = io.open(PLUGIN_DIR .. "/quran_goto.lua"):read("*a")
    local msrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    eq(asrc:find('"word_grammar"', 1, true) ~= nil, true,
        "nd27-pin: word_grammar is a card id")
    eq(asrc:find("build.word_grammar = function", 1, true) ~= nil, true,
        "nd27-pin: card builds the MASAQ row")
    eq(asrc:find('word_grammar = _("Word grammar (MASAQ)")', 1, true)
        ~= nil, true, "nd27-pin: organizer label matches the ayah page (G2)")
    eq(bsrc:find("function Browser:showDictIndex", 1, true) ~= nil, true,
        "p3-pin: Dictionaries index surface")
    eq(bsrc:find("function Browser:showDictPage", 1, true) ~= nil, true,
        "p3-pin: per-dict page surface")
    eq(msrc:find("function Quran:_dictIfoInfo", 1, true) ~= nil, true,
        "p3-pin: .ifo About reader")
    eq(ssrc:find('text = _("Browse dictionaries")', 1, true) ~= nil, true,
        "p3-pin: Library & assets carries the index door")
    eq(gsrc:find("local function attachNeighbors", 1, true) ~= nil, true,
        "goto-pin: neighbor preview attach helper")
    local _c, n_att = gsrc:gsub("attachNeighbors%(self%.", "")
    eq(n_att, 2, "goto-pin: both pickers get the dim neighbors")
end

-- Round 20 source pins: DA-6(b) in-plugin recursive facet tree (owner
-- 2026-07-27: maximal cross-scope + Show all per level)
do
    local ssrc = io.open(PLUGIN_DIR .. "/quran_assets.lua"):read("*a")
    eq(ssrc:find("local FACET_AXES", 1, true) ~= nil, true,
        "facets-pin: the three axes drive the tree")
    eq(ssrc:find('text = _("Show all")', 1, true) ~= nil, true,
        "facets-pin: every level leads with Show all")
    eq(ssrc:find("local function openFacetScope", 1, true) ~= nil, true,
        "facets-pin: narrowed scopes recurse (flat only when nothing left)")
    eq(ssrc:find("openFacetScope(browser, g.variants", 1, true) ~= nil,
        true, "facets-pin: group picks recurse with the axis consumed")
    eq(ssrc:find("shelfFacetItem", 1, true), nil,
        "facets-pin: the old one-level shelf rows are gone")
    eq(ssrc:find('openFacetScope(browser, arabic, langs, { lang = true }', 1,
        true) ~= nil, true,
        "facets-pin: Arabic-only recurses with the language axis consumed")
end

-- Round 22 source pins: ND-26 plugin leg (Patch 6 marker-tap intercept,
-- lazy module, settings rows)
do
    local msrc = io.open(PLUGIN_DIR .. "/main.lua"):read("*a")
    eq(msrc:find("ReaderLink.onGotoLink = function", 1, true) ~= nil, true,
        "nd26-pin: Patch 6 wraps ReaderLink.onGotoLink")
    -- 2026-11-21: the same patch asks the Setup module whether a tap may
    -- open KOReader's note popup, and hands both arguments on
    eq(msrc:find("allow_footnote_popup = setup.notePopup(q, allow_footnote_popup)", 1, true) ~= nil, true,
        "note-popup-pin: Patch 6 asks the Setup module")
    eq(msrc:find("return orig_onGotoLink(self_link, link, neglect_current_location, allow_footnote_popup, ...)", 1, true) ~= nil,
        true, "note-popup-pin: and calls KOReader's function with what it was handed")
    eq(msrc:find("marker.wants(q, link.xpointer, link)", 1, true) ~= nil, true,
        "nd26-pin: matching runs on the RAW xpointer, with the link table")
    -- round 23 regression: `marker and marker.wants(...)` truncated the
    -- multi-return to ONE value (surah/ayah arrived nil on device)
    eq(msrc:find("local kind, s, a = marker.wants(q, link.xpointer, link)",
        1, true) ~= nil, true,
        "nd26-pin: wants called plainly, never inside and/or")
    eq(msrc:find("marker and marker.wants", 1, true), nil,
        "nd26-pin: the and-truncated wants call is gone")
    local qmsrc = io.open(PLUGIN_DIR .. "/quran_marker.lua"):read("*a")
    eq(qmsrc:find('if mode == "off" then', 1, true) ~= nil, true,
        "nd26-pin: show() swallows Off-mode marker taps")
    -- round 24 regression: a nil dialog crashes ScrollHtmlWidget on
    -- the second page and leaves hold-selection inert; ReaderUI as
    -- dialog = stock footnote behavior (scroll + LookupWord)
    eq(qmsrc:find("dialog = quran.ui and (quran.ui.dialog or quran.ui)",
        1, true) ~= nil, true,
        "nd26-pin: FootnoteWidget gets ReaderUI as its event dialog")
    -- cross-repo guard (skips when the ebook repo is absent, e.g. CI):
    -- the EPUB anchors must keep the stock footnote heuristic disarmed
    -- for non-plugin readers
    local css = io.open(DATA_ROOT
        .. "/src/quran_ebook/templates/styles/base.css.j2")
    if css then
        local csrc = css:read("*a") css:close()
        eq(csrc:find("-cr-hint: noteref-ignore", 1, true) ~= nil, true,
            "nd26-pin: EPUB CSS carries -cr-hint noteref-ignore")
    else
        harness.skip("nd26-pin: the EPUB CSS check (no src/quran_ebook/templates/styles/base.css.j2 in the book repository)")
    end
    eq(msrc:find("function Quran:_markerModule", 1, true) ~= nil, true,
        "nd26-pin: lazy marker module loader")
    eq(msrc:find('"quran_marker_tap"', 1, true) ~= nil, true,
        "nd26-pin: mode setting key")
    eq(msrc:find('"quran_marker_override"', 1, true) ~= nil, true,
        "nd26-pin: override setting key (default defer)")
    eq(msrc:find('text = _("Override built-in tap popups")', 1, true)
        ~= nil, true, "nd26-pin: override row in Settings")
end

-- 2026-11-10: book detection refuses paged documents. A contributed
-- mushaf PDF carries "Quran" in its keywords; the plugin cannot drive a
-- PDF (xpointer helpers only), so it must not claim one. Extracted live.
do
    local dchunk = "local logger = { dbg = function() end, info = function() end }\n"
        .. "local Quran = {}\n"
        .. extract("--- Detect whether the current book is a quran-ebook EPUB",
                   "--- Warsh->Hafs alignment map")
        .. "\nreturn Quran\n"
    local DET = assert(loadstring(dchunk))()
    local function dinst(props, has_pages, juz)
        return {
            ui = { doc_props = props,
                   document = { info = { has_pages = has_pages } } },
            _getJuzTocPages = function() return juz end,
            _bookModule = function() return dofile(PLUGIN_DIR .. "/quran_book.lua") end,
            _detectQuranBook = DET._detectQuranBook,
        }
    end
    local d1 = dinst({ keywords = "Quran" }, false)
    eq(d1:_detectQuranBook(), true, "detect: our EPUB is recognised by its subject")
    eq(d1._riwayah, "hafs", "detect: riwayah defaults to hafs")
    local d2 = dinst({ keywords = "Quran",
        description = "Riwayat Warsh 'an Nafi'" }, false)
    eq(d2:_detectQuranBook(), true, "detect: a Warsh EPUB is recognised")
    eq(d2._riwayah, "warsh", "detect: Warsh read from the description")
    local d3 = dinst({ keywords = "Quran; Original layout; Vector PDF" }, true)
    eq(d3:_detectQuranBook(), false,
        "detect: a PDF with Quran keywords is refused")
    eq(d3._riwayah, nil, "detect: a refused PDF sets no riwayah")
    local d4 = dinst({}, true, { 1, 22 })
    eq(d4:_detectQuranBook(), false,
        "detect: a paged document is refused even when juz entries exist")
    local d5 = dinst({}, false, { 1, 22 })
    eq(d5:_detectQuranBook(), true,
        "detect: the juz-TOC fallback still works for reflowable books")
    local d6 = dinst({ keywords = "Novel" }, false)
    eq(d6:_detectQuranBook(), false, "detect: an unrelated EPUB is not claimed")
    local d7 = { ui = { doc_props = { keywords = "Quran" } },
                 _getJuzTocPages = function() end,
                 _bookModule = function() return dofile(PLUGIN_DIR .. "/quran_book.lua") end,
                 _detectQuranBook = DET._detectQuranBook }
    eq(d7:_detectQuranBook(), true,
        "detect: a missing document object does not break detection")
end

-- 2026-12-11: one module tells our books (quran_book.lua; task
-- plugin-detection). Ours: the identity tag urn:quran-ebook:<variant id>
-- (every book since 2026-11-11), or, for a book from before it, the
-- subject line "Quran" and the publisher "quran-ebook" of its package
-- file. The riwayah and the script come from the tag. "A Quran book"
-- keeps the broad rule. The detection cases here failed on the code from
-- before the module (main.lua knew no "ours" and no script).
do
    local BK = dofile(PLUGIN_DIR .. "/quran_book.lua")
    local B = {}
    -- the identifiers of a book of today as KOReader's engine hands them
    -- over, one per line (read from the book on 2026-12-11)
    B.TODAY = "urn:uuid:605b38ed-a1d8-5fee-8500-f3b766b8ab7c\n"
        .. "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih"
    -- the package file of a book of v0.10.0 (its metadata, from
    -- quran_hafs_kfgqpc_bilin_ar-en-haleem.epub): no tag
    B.V010 = [[<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="bookid">urn:uuid:d5111c45-aeb7-57a4-99af-c37921c8639a</dc:identifier>
    <dc:title>القرآن الكريم برواية حفص عن عاصم · آية بآية · English</dc:title>
    <dc:language>ar</dc:language>
    <dc:language>en</dc:language>
    <dc:description>Riwayat Hafs &#x27;an &#x27;Asim, ayah-by-ayah, Madinah Mushaf (1405 AH) page references (604 pages), M.A.S. Abdel Haleem translation (EN)</dc:description>
    <dc:creator>M.A.S. Abdel Haleem</dc:creator>
    <dc:publisher>quran-ebook</dc:publisher>
    <dc:subject>Quran</dc:subject>
    <meta name="generator" content="quran-ebook 0.10.0"/>
  </metadata>]]

    -- the variant id: riwayah, script and the rest, read by its shape
    do
        local id, v = BK.variantOf(B.TODAY)
        eq(id, "quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih", "book-tag: the variant id among the identifiers")
        eq(v and v.riwayah, "hafs", "book-tag: its riwayah")
        eq(v and v.script, "uthmani", "book-tag: its script")
        eq(v and v.font, "kfgqpc", "book-tag: its font")
        eq(v and v.granularity, "ayah", "book-tag: its layout")
        eq(v and v.placement, "inline", "book-tag: where its translation stands")
        eq(v and v.encoding, nil, "book-tag: a Unicode text names no encoding")
        v = BK.parseVariant("quran_warsh-uthmani_kfgqpc_flow-popup_ar-en-sahih")
        eq(v and v.riwayah, "warsh", "book-tag: a Warsh book")
        eq(v and (v.granularity .. "/" .. tostring(v.placement)), "flow/popup", "book-tag: a flowing book with popups")
        v = BK.parseVariant("quran_hafs-indopak_nastaleeq_word-inline_ar-en-hilali-khan")
        eq(v and v.script, "indopak", "book-tag: an IndoPak book")
        eq(v and v.font, "nastaleeq", "book-tag: in the Nastaleeq font")
        v = BK.parseVariant("quran_hafs-uthmani-qcf1_qcf1_page_ar")
        eq(v and v.encoding, "qcf1", "book-tag: a glyph-coded text names its encoding")
        eq(v and v.granularity, "page", "book-tag: a page layout")
        eq(v and v.placement, nil, "book-tag: with nothing placed")
        v = BK.parseVariant("quran_warsh-uthmani_kfgqpc_ayah-inline_ar_tafsir-mukhtasar-ar")
        eq(v and v.riwayah, "warsh", "book-tag: a Warsh book with a tafsir")
        v = BK.parseVariant("quran_qalun-uthmani_kfgqpc_flow_ar")
        eq(v and v.riwayah, "qalun", "book-tag: a riwayah added later is read as it is written")
        eq(BK.parseVariant("quran_hafs_kfgqpc_bilin_ar-en-haleem"), nil, "book-tag: a file name from before the grammar is no variant id")
        eq(BK.parseVariant(nil), nil, "book-tag: nothing is no variant id")
        -- PK-020: the forms Calibre 9.19.0 left (2026-12-11, read back through KOReader's engine)
        eq((BK.variantOf("quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar\nuuid:605b38ed\nurn:uuid:605b38ed")),
            "quran_hafs-uthmani_kfgqpc_flow_ar", "book-tag: Calibre's change of the metadata (quran-ebook:<id>) keeps the variant")
        eq((BK.variantOf("QURAN-EBOOK:quran_hafs-uthmani_kfgqpc_flow_ar\nuuid:82d5eea5")),
            "quran_hafs-uthmani_kfgqpc_flow_ar", "book-tag: Calibre's conversion (QURAN-EBOOK:<id>) too")
        eq((BK.variantOf("  urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar  ")),
            "quran_hafs-uthmani_kfgqpc_flow_ar", "book-tag: spaces around an identifier do not count")
        -- the engine writes an EPUB 2 identifier's scheme in front of its
        -- text: the tag under opf:scheme="URI" (the review of 2026-12-11)
        eq((BK.variantOf("uuid:605b38ed\nURI:urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar")),
            "quran_hafs-uthmani_kfgqpc_flow_ar", "book-tag: the tag behind another scheme of an EPUB 2 book")
        eq(BK.variantOf("A:B:urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar"), nil,
            "book-tag: but not behind two (the engine writes one)")
        eq(BK.variantOf("urn:uuid:605b38ed-a1d8-5fee-8500-f3b766b8ab7c"), nil, "book-tag: a book from before the tag has none")
        eq(BK.variantOf("urn:quran-ebook:"), nil, "book-tag: a tag without an id is none")
        eq(BK.variantOf("urn:quran-ebook:my-own-book"), nil, "book-tag: nor one whose id is no variant id")
        eq(BK.variantOf("urn:uuid:quran_hafs-uthmani_kfgqpc_flow_ar"), nil, "book-tag: another scheme with such an id is not it")
        eq(BK.variantOf("isbn:9780000000002\nurn:isbn:9780000000002"), nil, "book-tag: other identifiers are not it")
        eq(BK.variantOf(nil), nil, "book-tag: no identifiers")
        eq(BK.variantOf({}), nil, "book-tag: an odd type")
    end

    -- the subject line, the broad rule and the words of the riwayah
    eq(BK.hasOurSubject("Quran"), true, "book-ours: the subject line our builder writes")
    eq(BK.hasOurSubject("Tafsir\n Quran \nArabic"), true, "book-ours: that line among several subjects")
    eq(BK.hasOurSubject("Quranic studies"), false, "book-ours: a book about the Quran is somebody else's")
    eq(BK.hasOurSubject("The Quran"), false, "book-ours: a subject that only contains the word")
    eq(BK.hasOurSubject("quran"), false, "book-ours: the exact spelling")
    eq(BK.hasOurSubject(nil), false, "book-ours: no subject")
    eq(BK.hasOurSubject({}), false, "book-ours: an odd type")
    eq(BK.mentionsQuran("Quranic studies", nil), true, "book-broad: a subject that mentions the Quran makes a Quran book")
    eq(BK.mentionsQuran(nil, "A commentary on the Quran"), true, "book-broad: so does a description")
    eq(BK.mentionsQuran("Tafsir\nQuran", ""), true, "book-broad: one subject among several")
    eq(BK.mentionsQuran("Fiction", "A short test book."), false, "book-broad: a novel does not")
    eq(BK.mentionsQuran(nil, nil), false, "book-broad: no metadata does not")
    eq(BK.mentionsQuran({}, 5), false, "book-broad: odd metadata types do not")
    eq(BK.riwayahByWords("Riwayat Warsh 'an Nafi', continuous text", nil), "warsh", "book-words: Warsh by the description")
    eq(BK.riwayahByWords(nil, "القرآن الكريم برواية ورش عن نافع"), "warsh", "book-words: Warsh by the Arabic title")
    eq(BK.riwayahByWords("Riwayat Hafs 'an 'Asim", "القرآن الكريم"), "hafs", "book-words: Hafs otherwise")
    eq(BK.riwayahByWords(nil, nil), "hafs", "book-words: Hafs when nothing is said")

    -- what a package file says
    do
        local pm = BK.packageMeta(B.V010)
        eq(pm and pm.identifiers, "urn:uuid:d5111c45-aeb7-57a4-99af-c37921c8639a", "book-package: the identifiers of a book of v0.10.0")
        eq(pm and pm.keywords, "Quran", "book-package: its subject")
        eq(pm and pm.publisher, "quran-ebook", "book-package: its publisher")
        eq(pm and type(pm.description) == "string" and pm.description:find("Riwayat Hafs", 1, true) ~= nil, true,
            "book-package: its description")
        eq(BK.oursByPackage(pm), true, "book-package: a book of v0.10.0 is ours by its subject and publisher")
        eq(BK.variantOf(pm and pm.identifiers), nil, "book-package: and it has no tag")
        pm = BK.packageMeta((B.V010:gsub("quran%-ebook</dc:publisher>", "Dar al-Kitab</dc:publisher>")))
        eq(BK.oursByPackage(pm), false, "book-package: another publisher's book with the subject Quran is not ours")
        pm = BK.packageMeta((B.V010:gsub("<dc:subject>Quran</dc:subject>", "<dc:subject>Quranic studies</dc:subject>")))
        eq(BK.oursByPackage(pm), false, "book-package: nor one whose subject only mentions it")
        pm = BK.packageMeta((B.V010:gsub("<dc:subject>Quran</dc:subject>", "")))
        eq(BK.oursByPackage(pm), false, "book-package: nor one without our subject (our first release, v0.1.0, had none)")
        pm = BK.packageMeta('<dc:identifier id="bookid">urn:uuid:x</dc:identifier>'
            .. '<dc:identifier>urn:quran-ebook:quran_hafs-indopak_nastaleeq_flow_ar</dc:identifier>')
        eq(BK.oursByPackage(pm), true, "book-package: the tag alone is enough")
        eq(pm and pm.identifiers, "urn:uuid:x\nurn:quran-ebook:quran_hafs-indopak_nastaleeq_flow_ar",
            "book-package: the identifiers one per line, as the engine gives them")
        -- Calibre's conversion to EPUB 2, as its package file has it (2026-12-11)
        pm = BK.packageMeta('<dc:publisher>quran-ebook</dc:publisher>'
            .. '<dc:identifier opf:scheme="QURAN-EBOOK">quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih</dc:identifier>'
            .. '<dc:identifier id="uuid_id" opf:scheme="uuid">58f5341e-76a8-439c-94f8-2a3ad2354898</dc:identifier>'
            .. '<dc:subject>Quran</dc:subject>')
        eq(pm and pm.identifiers, "QURAN-EBOOK:quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih\n"
            .. "uuid:58f5341e-76a8-439c-94f8-2a3ad2354898",
            "book-package: a scheme attribute is read as the engine reads it (scheme:value)")
        eq((BK.variantOf(pm and pm.identifiers)), "quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih",
            "book-package: so a book Calibre converted to EPUB 2 keeps its variant")
        -- read as an XML reader reads it (the review of 2026-12-11): an
        -- element written <name/> is empty, a comment is passed over, an
        -- element left open is not read
        pm = BK.packageMeta('<dc:identifier id="x"/><dc:identifier>urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar'
            .. '</dc:identifier><dc:subject/><dc:subject>Quran</dc:subject><dc:publisher/><dc:publisher>quran-ebook'
            .. '</dc:publisher>')
        eq(pm and pm.identifiers, "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar",
            "book-package: an empty identifier written <dc:identifier/> does not take the next one with it")
        eq(pm and (tostring(pm.keywords) .. "|" .. tostring(pm.publisher)), "Quran|quran-ebook",
            "book-package: nor an empty subject or publisher")
        pm = BK.packageMeta('<!-- <dc:identifier>urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar</dc:identifier> -->'
            .. '<dc:identifier>urn:isbn:9780000000002</dc:identifier><dc:subject>Quran</dc:subject>')
        eq(pm and pm.identifiers, "urn:isbn:9780000000002", "book-package: a tag inside a comment is passed over")
        eq(BK.oursByPackage(pm), false, "book-package: so the book is not ours by it")
        pm = BK.packageMeta('<dc:titlex>A</dc:titlex><dc:title>B</dc:title><dc:subject>Quran')
        eq(pm and pm.title, "B", "book-package: an element whose name only begins the same is another element")
        eq(pm and pm.keywords, nil, "book-package: an element left open is not read")
        eq(BK.packageMeta(nil), nil, "book-package: no text, no metadata")
        eq(BK.containerPath('<rootfile full-path="OEBPS/package.opf" media-type="x"/>'), "OEBPS/package.opf",
            "book-package: the package path from the container")
        eq(BK.containerPath("<rootfile full-path = 'content.opf'/>"), "content.opf",
            "book-package: single quotes and spaces around the equals sign")
        eq(BK.containerPath("<container/>"), nil, "book-package: a container without a package path")
        eq(BK.containerPath(nil), nil, "book-package: no container text")
    end

    -- before loading, by what KOReader saved of a book opened before
    eq(BK.savedVerdict({ identifiers = B.TODAY, keywords = "Quran" }), true,
        "book-saved: a book of today opened before is ours by its saved tag")
    eq(BK.savedVerdict({ keywords = "Quran" }), nil,
        "book-saved: a book from before the tag: its publisher is only in its file")
    eq(BK.savedVerdict({ keywords = "Quranic studies", description = "On the Quran" }), false,
        "book-saved: a book about the Quran is not ours")
    eq(BK.savedVerdict({ keywords = "Fiction" }), false, "book-saved: a novel is not")
    eq(BK.savedVerdict({}), false, "book-saved: empty metadata is not")
    eq(BK.savedVerdict(nil), nil, "book-saved: no saved metadata: not known before a look inside")
    -- a fork of the builder writes the same tag: ours, whatever else it
    -- changed (quran_book.lua says why)
    eq(BK.describe({ identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" }, {},
        { publisher = "A fork" }).ours, true, "book-fork: a book with our tag and another publisher is ours")

    -- main.lua's detection (extracted live) asks the module. A stand-in
    -- for KOReader's archive reader serves the package file, and counts
    -- the looks inside.
    B.opens = 0
    function B.book(pkg)
        local R = {}
        R.__index = R
        function R.new(cls) return setmetatable({ seen = {}, i = 0 }, cls) end
        function R.open() B.opens = B.opens + 1 return true end
        function R.iterate(self)
            local files = { { "META-INF/container.xml", '<rootfile full-path="OEBPS/package.opf"/>' },
                            { "OEBPS/package.opf", pkg } }
            self.i = 0
            return function()
                self.i = self.i + 1
                local f = files[self.i]
                if not f then return nil end
                self.seen[f[1]] = f[2]
                return { path = f[1] }
            end
        end
        function R.extractToMemory(self, p) return self.seen[p] end
        function R.close() end
        return { Reader = R }
    end
    B.DET = assert(loadstring("local logger = { dbg = function() end, info = function() end }\n"
        .. "local Quran = {}\n"
        .. extract("--- Detect whether the current book is a quran-ebook EPUB",
                   "--- Warsh->Hafs alignment map")
        .. "\nreturn Quran\n"))()
    -- a plugin instance with a book open: `props` as the engine read them
    -- from the file; KOReader's own copy (`shown`) keeps no identifiers
    function B.open(props, shown, file)
        if shown == nil then
            shown = {}
            for k, val in pairs(props) do
                if k ~= "identifiers" then shown[k] = val end
            end
        end
        return {
            ui = { doc_props = shown,
                   document = { file = file or "/books/b.epub", info = { has_pages = false },
                                getProps = function() return props end } },
            _getJuzTocPages = function() return nil end,
            _bookModule = function() return BK end,
            _detectQuranBook = B.DET._detectQuranBook,
        }
    end
    B.keep = package.loaded["ffi/archiver"]
    package.loaded["ffi/archiver"] = B.book(B.V010)
    B.q = B.open({ identifiers = B.TODAY, keywords = "Quran",
        description = "Riwayat Hafs 'an 'Asim, ayah-by-ayah", title = "القرآن الكريم برواية حفص عن عاصم" })
    eq(B.q:_detectQuranBook(), true, "detect-tag: a book of today is a Quran book")
    eq(B.q._our_book, true, "detect-tag: and one of ours, by its identity tag")
    eq(B.q._variant, "quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih", "detect-tag: its variant id is kept")
    eq(B.q._riwayah, "hafs", "detect-tag: its riwayah")
    eq(B.q._script, "uthmani", "detect-tag: its script")
    eq(B.opens, 0, "detect-tag: the tag needs no look inside the file")
    B.q = B.open({ identifiers = "urn:uuid:a\nurn:quran-ebook:quran_warsh-uthmani_kfgqpc_flow_ar",
        keywords = "Quran", description = "Continuous text" })
    B.q:_detectQuranBook()
    eq(B.q._riwayah, "warsh", "detect-tag: a Warsh book is known by its tag, whatever its description says")
    B.q = B.open({ identifiers = "urn:quran-ebook:quran_hafs-indopak_nastaleeq_flow_ar", keywords = "Quran" })
    B.q:_detectQuranBook()
    eq(B.q._script, "indopak", "detect-tag: an IndoPak book is known by its tag")
    eq(B.q._riwayah, "hafs", "detect-tag: and read as Hafs")
    -- the reader took our subject out in KOReader's book information
    B.q = B.open({ identifiers = B.TODAY, keywords = "Quran" }, { keywords = "Fiction" })
    eq(B.q:_detectQuranBook(), true, "detect-tag: a book of ours whose subject the reader edited away is a Quran book")
    eq(B.q._our_book, true, "detect-tag: and still ours")
    -- PK-020: Calibre's forms of the tag
    B.q = B.open({ identifiers = "quran-ebook:quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih\n"
        .. "uuid:605b38ed-a1d8-5fee-8500-f3b766b8ab7c\nurn:uuid:605b38ed-a1d8-5fee-8500-f3b766b8ab7c", keywords = "Quran" })
    B.q:_detectQuranBook()
    eq(B.q._our_book and B.q._variant, "quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih",
        "detect-calibre: a book whose metadata Calibre changed is ours, its variant known")
    B.q = B.open({ identifiers = "QURAN-EBOOK:quran_warsh-uthmani_kfgqpc_ayah-inline_ar-en-sahih\n"
        .. "uuid:82d5eea5-77e9-4a48-a394-581508b50e1a", keywords = "Quran" })
    B.q:_detectQuranBook()
    eq(B.q._our_book and B.q._riwayah, "warsh", "detect-calibre: a book Calibre converted is ours, its riwayah known")
    -- a book of v0.10.0: its publisher is in its file
    B.opens = 0
    B.q = B.open({ identifiers = "urn:uuid:d5111c45-aeb7-57a4-99af-c37921c8639a", keywords = "Quran",
        description = "Riwayat Hafs 'an 'Asim, ayah-by-ayah" })
    eq(B.q:_detectQuranBook(), true, "detect-old: a book of v0.10.0 is a Quran book")
    eq(B.q._our_book, true, "detect-old: and one of ours, by the subject and publisher of its package file")
    eq(B.opens, 1, "detect-old: after one look inside the file, for the publisher")
    eq(B.q._variant, nil, "detect-old: it has no variant id")
    eq(B.q._script, nil, "detect-old: its script is not known")
    eq(B.q._riwayah, "hafs", "detect-old: its riwayah by its description")
    B.q = B.open({ identifiers = "urn:uuid:6625979d-d128-5a66-b6dd-08798832b337", keywords = "Quran",
        description = "Riwayat Warsh 'an Nafi', continuous text" })
    B.q:_detectQuranBook()
    eq(B.q._riwayah, "warsh", "detect-old: a Warsh book from before the tag by its description, as before")
    -- other people's books
    package.loaded["ffi/archiver"] = B.book((B.V010:gsub("quran%-ebook</dc:publisher>", "Dar al-Kitab</dc:publisher>")))
    B.q = B.open({ keywords = "Quran", description = "The Noble Quran" })
    eq(B.q:_detectQuranBook(), true, "detect-other: another publisher's book with the subject Quran is a Quran book (the broad rule)")
    eq(B.q._our_book, false, "detect-other: but not one of ours")
    B.opens = 0
    B.q = B.open({ keywords = "Quranic studies", description = "An introduction" })
    eq(B.q:_detectQuranBook(), true, "detect-other: a book with the subject Quranic studies is a Quran book, as before")
    eq(B.q._our_book, false, "detect-other: and not one of ours")
    eq(B.opens, 0, "detect-other: and its file is not looked into")
    B.q = B.open({ keywords = "Fiction", description = "A tale" })
    eq(B.q:_detectQuranBook(), false, "detect-other: a novel is not a Quran book")
    eq(B.q._our_book ~= true, true, "detect-other: nor ours")
    eq(B.opens, 0, "detect-other: nor looked into")
    package.loaded["ffi/archiver"] = { Reader = { new = function() error("not a zip") end } }
    B.q = B.open({ keywords = "Quran" })
    eq(B.q:_detectQuranBook(), true, "detect-old: a file that cannot be read, with our subject, is a Quran book")
    eq(B.q._our_book, false, "detect-old: not known to be ours")
    -- a book of our first release, v0.1.0: no tag, no subject, no
    -- publisher (its creator is "quran-ebook"); juz entries in its contents
    B.q = B.open({ authors = "quran-ebook" })
    B.q._getJuzTocPages = function() return { 1 } end
    eq(B.q:_detectQuranBook(), true, "detect-old: a book known only by its juz entries (v0.1.0) is a Quran book, as before")
    eq(B.q._our_book, false, "detect-old: but not ours any more (Setup leaves it alone)")
    -- KOReader's own copy of the metadata keeps no identifiers on either
    -- build of 2026; a document that cannot hand over its own is read by
    -- that copy, and a fault there changes nothing
    B.q = B.open({ identifiers = B.TODAY, keywords = "Quran" }, { identifiers = B.TODAY, keywords = "Quran" })
    B.q.ui.document.getProps = nil
    B.q:_detectQuranBook()
    eq(B.q._our_book, true, "detect-tag: a copy that keeps the identifiers is read too")
    B.q.ui.document.getProps = function() error("engine gone") end
    eq(B.q:_detectQuranBook(), true, "detect-tag: a document that raises does not break the detection")
    -- the broad rule stays the detection's for every book that is not
    -- ours: compared with main.lua's own rule as it stood before the module
    -- (e84c976, copied here word for word), on the samples of the guard's
    -- agreement check until 2026-12-11 (the file cannot be read here, so
    -- no sample is ours by its package)
    function B.oldRule(props)
        local kw = props.keywords or ""
        local desc = props.description or ""
        if kw:find("Quran") or desc:find("Quran") then return true end
        return false
    end
    B.same = {}
    for _i, s in ipairs({ { "Quran", nil }, { nil, "Riwayat Warsh 'an Nafi', Quran" }, { "Fiction", "x" },
                          { nil, nil }, { "Quranic studies", "" }, { "quran", "" } }) do
        B.p = { keywords = s[1], description = s[2] }
        if B.open(B.p):_detectQuranBook() ~= B.oldRule(B.p) then
            B.same[#B.same + 1] = tostring(s[1]) .. "/" .. tostring(s[2])
        end
    end
    eq(table.concat(B.same, ", "), "", "detect-broad: for a book that is not ours the detection answers as main.lua's rule did")
    package.loaded["ffi/archiver"] = B.keep

    -- TO-038, the identity-tag half: the tag read by KOReader's own engine
    -- from the real books of today, and the detection on what the engine
    -- hands over. A book from before the tag (its package file has none
    -- either) is a skip line: rebuild the books (dev/README.md).
    package.loaded["ffi/archiver"] = nil
    B.arch_ok, B.arch = pcall(require, "ffi/archiver")
    if book_f and cre_ok and B.arch_ok and type(B.arch) == "table" and B.arch.Reader then
        for _i, path in ipairs({ CRE_BOOK, harness.books.flow }) do
            local stem = path:match("([^/]+)%.epub$")
            local fh = io.open(path)
            if fh then
                fh:close()
                local doc = cre.newDocView(600, 800, 0)
                local props = doc:loadDocument(path) and doc:getDocumentProps() or {}
                doc:close()
                local in_file = (BK.variantOf((BK.packageMeta((BK.readEpub(path))) or {}).identifiers))
                if in_file == nil then
                    harness.skip("book-real: " .. stem .. " is from before the identity tag (rebuild it)")
                else
                    eq((BK.variantOf(props.identifiers)), stem, "book-real: the engine hands over the tag of " .. stem)
                    B.q = B.open(props, nil, path)
                    eq(B.q:_detectQuranBook() and B.q._our_book and B.q._variant, stem,
                        "book-real: the detection knows " .. stem .. " as ours by its tag")
                    eq(B.q._script, "uthmani", "book-real: and its script")
                end
            else
                harness.skip("book-real: tag check (no " .. path .. ")")
            end
        end
        -- a book of ours from before the tag, through the engine and the
        -- real archive reader
        B.path = DATA_ROOT .. "/tests/quran_hafs_indopak_indopak_wbw_ar-en-sahih.epub"
        if exists(B.path) then
            B.doc = cre.newDocView(600, 800, 0)
            B.props = B.doc:loadDocument(B.path) and B.doc:getDocumentProps() or {}
            B.doc:close()
            B.q = B.open(B.props, nil, B.path)
            B.q:_detectQuranBook()
            eq(B.q._our_book, true, "book-real: a book of ours from before the tag is ours by its subject and publisher")
        else
            harness.skip("book-real: a book from before the tag (not in the book repository's tests/)")
        end
    else
        harness.skip("book-real tag checks (KOReader's engine, its archive reader or " .. CRE_BOOK .. " unavailable)")
    end

    -- books written here, read back by KOReader's own archive reader (and
    -- two of them opened by its engine): our subject and publisher, another
    -- publisher's, a tag only inside a comment, and the name .epub3, which
    -- KOReader opens as an EPUB too (the review of 2026-12-11)
    if B.arch_ok and type(B.arch) == "table" and B.arch.Writer then
        function B.write(name, meta)
            local path = harness.tmp(name)
            local w = B.arch.Writer:new()
            if not w:open(path, "epub") then return nil end
            local ok = w:addFileFromMemory("mimetype", "application/epub+zip") and true
            ok = ok and w:addFileFromMemory("META-INF/container.xml", '<?xml version="1.0"?>'
                .. '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>'
                .. '<rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>'
                .. '</rootfiles></container>') and true
            ok = ok and w:addFileFromMemory("OEBPS/content.opf", '<?xml version="1.0" encoding="utf-8"?>'
                .. '<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">'
                .. '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
                .. '<dc:identifier id="id">urn:uuid:00000000-0000-4000-8000-000000000001</dc:identifier>'
                .. '<dc:title>A test book</dc:title><dc:language>en</dc:language>' .. meta .. '</metadata>'
                .. '<manifest><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/></manifest>'
                .. '<spine><itemref idref="c1"/></spine></package>') and true
            ok = ok and w:addFileFromMemory("OEBPS/c1.xhtml", '<?xml version="1.0" encoding="utf-8"?>'
                .. '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>A test book</title></head>'
                .. '<body><p>A test book.</p></body></html>') and true
            w:close()
            return ok and path or nil
        end
        B.cases = {
            { "ours.epub", "<dc:subject>Quran</dc:subject><dc:publisher>quran-ebook</dc:publisher>", true,
              "a book with our subject and publisher is ours" },
            { "other.epub", "<dc:subject>Quran</dc:subject><dc:publisher>Another Press</dc:publisher>", false,
              "another publisher's book with the subject Quran is not" },
            { "comment.epub", "<!-- <dc:identifier>urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar</dc:identifier> -->"
              .. "<dc:subject>Quran</dc:subject>", false, "nor a book whose tag is only inside a comment" },
            { "ours.epub3", "<dc:subject>Quran</dc:subject><dc:publisher>quran-ebook</dc:publisher>", true,
              "a book named .epub3 is looked into as well" },
        }
        for _i, c in ipairs(B.cases) do
            B.path = B.write(c[1], c[2])
            if B.path then
                eq(BK.oursByPackage(BK.packageMeta((BK.readEpub(B.path)))), c[3], "book-archive: " .. c[4])
            else
                harness.skip("book-archive: " .. c[1] .. " could not be written")
            end
        end
        -- the whole way: KOReader's engine opens the book, the detection
        -- reads what it hands over and looks inside the file
        if cre_ok then
            for _i, c in ipairs({ { "other.epub", false, "another publisher's book is a Quran book and not ours" },
                                  { "ours.epub3", true, "a book of ours from before the tag named .epub3 is ours" } }) do
                B.path = harness.tmp(c[1])
                if exists(B.path) then
                    B.doc = cre.newDocView(600, 800, 0)
                    B.props = B.doc:loadDocument(B.path) and B.doc:getDocumentProps() or {}
                    B.doc:close()
                    B.q = B.open(B.props, nil, B.path)
                    eq(tostring(B.q:_detectQuranBook()) .. "/" .. tostring(B.q._our_book), "true/" .. tostring(c[2]),
                        "book-real: " .. c[3])
                else
                    harness.skip("book-real: " .. c[1] .. " was not written")
                end
            end
        else
            harness.skip("book-real: the books written here (KOReader's engine unavailable)")
        end
    else
        harness.skip("book-archive checks (KOReader's archive reader unavailable)")
    end
    package.loaded["ffi/archiver"] = B.keep
end

-- 2026-11-11: the book style guard (quran_setup.lua). A reader whose
-- KOReader defaults have "Embedded Style" / "Embedded Fonts" off gets a
-- newly opened Quran book in a fallback font with a broken layout. The
-- guard switches both on once per book, before the book is loaded when it
-- can, and leaves a later manual "off" alone.
do
    local function slurp(name)
        local fh = assert(io.open(PLUGIN_DIR .. "/" .. name, "r"))
        local s = fh:read("*a"); fh:close()
        return s
    end
    local ssrc = slurp("quran_setup.lua")
    local sg_a = ssrc:find("-- [style-guard]", 1, true)
    local sg_b = ssrc:find("-- [/style-guard]", 1, true)
    eq(sg_a ~= nil and sg_b ~= nil and sg_a < sg_b, true,
        "guard: helper block markers present")
    local SG = assert(loadstring(ssrc:sub(sg_a, sg_b - 1)
        .. "\nreturn { effective = effective, on = styleOn, early = earlyPlan,"
        .. " ready = readyPlan, FLAG = FLAG, STYLE = STYLE_KEY, FONTS = FONTS_KEY,"
        .. " WEIGHT = WEIGHT_KEY, inherited = inheritedWeight, weightText = weightText,"
        .. " noticeParts = noticeParts, TOP = TOP_KEY, SYNC = SYNC_KEY, ROOM = BAR_ROOM,"
        .. " fitTop = fitTop, inheritedTop = inheritedTop, SIDES = SIDES_KEY, LABELS = LABELS_KEY,"
        .. " MAX = MARGIN_MAX, smallest = smallestMargin, labelBox = labelBox, fitSide = fitSide,"
        .. " pair = marginPair, raised = raisedSides, same = sameSides, inheritedSides = inheritedSides,"
        .. " labelsOn = labelsOn, plan = marginPlan, TURNS = TURNS_KEY, rtl = rtlTurns,"
        .. " turnsValue = turnsValue, inheritedTurns = inheritedTurns, newBook = newBookSetup,"
        .. " changes = setupChanges, syncAfter = syncAfter, NOTES = NOTES_KEY, PAGES = PAGES_KEY,"
        .. " inheritedNotes = inheritedNotes, nonLinear = spineHasNonLinear,"
        .. " inheritedLabels = inheritedLabels, navPath = opfNavPath, pageList = navHasPageList }\n"))()
    eq(SG.STYLE, "copt_embedded_css", "guard: KOReader's per-book key for Embedded Style")
    eq(SG.FONTS, "copt_embedded_fonts", "guard: KOReader's per-book key for Embedded Fonts")
    eq(SG.FLAG, "quran_style_guard", "guard: the plugin's own mark in the book's settings")
    eq(SG.WEIGHT, "copt_font_base_weight", "guard: KOReader's per-book key for the font weight")

    -- 2026-11-19: the font weight. A new book takes the reader's default
    -- weight; the Quran fonts have one weight, so any other is calculated
    -- (the owner's default of -0.5 made a new book look thin and broken).
    eq(SG.inherited(nil, -0.5), -0.5, "guard-weight: a new book would take the reader's default weight")
    eq(SG.inherited(nil, 1), 1, "guard-weight: a heavier default counts as well")
    eq(SG.inherited(nil, 0), nil, "guard-weight: a default of 0 needs nothing")
    eq(SG.inherited(nil, nil), nil, "guard-weight: no default is KOReader's stock 0")
    eq(SG.inherited(-0.5, -0.5), nil, "guard-weight: a weight saved in the book is the book's own")
    eq(SG.inherited(0, 1), nil, "guard-weight: a saved 0 is the book's own too")
    eq(SG.inherited(nil, "bold"), nil, "guard-weight: an odd default type is ignored")
    eq(SG.weightText(-0.5), "-0.5", "guard-weight: a lighter weight in a sentence")
    eq(SG.weightText(1), "+1", "guard-weight: a heavier weight in a sentence")
    eq(SG.weightText(1.25), "+1.25", "guard-weight: a quarter step")
    do
        local st, w = SG.noticeParts({ state = "fixed", notice = true }, true, true)
        eq(st, true, "guard-notice: a mark from before the weight was guarded means the style")
        eq(w, nil, "guard-notice: and no weight")
        st, w = SG.noticeParts({ state = "fixed", weight = -0.5 }, true, true)
        eq(st, false, "guard-notice: a weight-only fix says nothing about the style")
        eq(w, -0.5, "guard-notice: and names the weight the book would have taken")
        st, w = SG.noticeParts({ state = "fixed", style = true, weight = 1 }, true, true)
        eq(st, true, "guard-notice: both fixed: the style part")
        eq(w, 1, "guard-notice: both fixed: the weight part")
        st, w = SG.noticeParts({ state = "fixed", style = true, weight = 1 }, false, false)
        eq(st, false, "guard-notice: a style that is off again is not claimed")
        eq(w, nil, "guard-notice: nor a weight that is not 0 any more")
    end

    -- (Which book is ours, the broad rule, and reading the package file
    -- are quran_book.lua's since 2026-12-11: the book-* and detect-*
    -- checks, and the setup-* checks after this block.)

    -- which value a switch opens with
    eq(SG.effective(0, 1), 0, "guard: the book's own saved value wins, even off")
    eq(SG.effective(1, 0), 1, "guard: the book's own saved on beats a default off")
    eq(SG.effective(nil, 0), 0, "guard: no saved value, the reader's default applies")
    eq(SG.effective(nil, nil), 1, "guard: nothing set anywhere is KOReader's stock on")
    eq(SG.on(1, 1), true, "guard: both on is on")
    eq(SG.on(1, 0), false, "guard: fonts off is off")
    eq(SG.on(0, 1), false, "guard: style off is off")
    eq(SG.on(nil, nil), false, "guard: unknown values are not on")

    -- before the book is loaded
    local function early(o)
        if o.guard_on == nil then o.guard_on = true end
        -- 2026-11-21: the cases before the page turns were guarded read
        -- as a reader whose page turns are right to left already
        if o.default_turns == nil then o.default_turns = true end
        -- 2026-12-02: and the cases before the notes were guarded as a
        -- reader whose notes are outside the page count already
        if o.default_notes == nil then o.default_notes = true end
        -- 2026-12-03: and the cases before the page numbers in the margin
        -- were guarded as a reader whose default shows them already
        if o.default_labels == nil then o.default_labels = true end
        return SG.early(o)
    end
    eq(early({}), "skip", "guard-early: stock KOReader (page turns right to left) needs nothing")
    eq(early({ default_css = 0, default_fonts = 0 }), "peek",
        "guard-early: defaults off and a book never opened: look inside the file")
    eq(early({ default_css = 1, default_fonts = 0 }), "peek",
        "guard-early: only the fonts default off still counts")
    -- 2026-12-11: `ours` is what quran_book.lua makes of the metadata
    -- KOReader saved (savedVerdict; its own checks are the book-saved ones)
    eq(early({ default_css = 0, default_fonts = 0, ours = true }), "fix",
        "guard-early: defaults off and the saved metadata has our tag")
    eq(early({ default_css = 0, default_fonts = 0, ours = false }), "skip",
        "guard-early: defaults off, another book: left alone, no look inside")
    eq(early({ saved_css = 0, saved_fonts = 0, ours = true }), "fix",
        "guard-early: a Quran book saved as off under stock defaults (opened before the guard)")
    eq(early({ saved_css = 1, saved_fonts = 0, ours = true }), "fix",
        "guard-early: style on but fonts off is fixed too")
    eq(early({ default_css = 0, default_fonts = 0, ours = nil }), "peek",
        "guard-early: saved metadata that leaves it open (our subject, no tag): look inside the file")
    eq(early({ default_css = 0, default_fonts = 0, saved_css = 1, saved_fonts = 1,
               ours = true }), "skip",
        "guard-early: the book's own saved on needs nothing")
    eq(early({ default_css = 0, default_fonts = 0, flag = { state = "fixed" },
               saved_css = 0, saved_fonts = 0, ours = true }), "skip",
        "guard-early: a book seen before is the reader's (a manual off stays off)")
    eq(early({ default_css = 0, default_fonts = 0, paged = true,
               ours = true }), "skip",
        "guard-early: a paged document is left alone")
    eq(early({ guard_on = false, default_css = 0, default_fonts = 0,
               ours = true }), "skip",
        "guard-early: the guard's own switch off means nothing happens")
    eq(early({ default_weight = -0.5 }), "peek",
        "guard-early: a default weight and a book never opened: look inside the file")
    eq(early({ default_weight = -0.5, ours = true }), "fix",
        "guard-early: a Quran book that would take a default weight is fixed")
    eq(early({ default_weight = -0.5, ours = false }), "skip",
        "guard-early: another book keeps the reader's default weight")
    eq(early({ default_weight = -0.5, saved_weight = -0.5, ours = true }), "skip",
        "guard-early: a weight saved in the book is left alone")
    eq(early({ default_weight = 1, saved_weight = 0, ours = true }), "skip",
        "guard-early: a book with its own 0 needs nothing")
    eq(early({ default_weight = 0, ours = true }), "skip",
        "guard-early: a default weight of 0 needs nothing")
    eq(early({ default_weight = -0.5, flag = { state = "ok" }, ours = true }), "skip",
        "guard-early: a book seen before is the reader's, whatever the default weight")
    eq(early({ guard_on = false, default_weight = -0.5, ours = true }), "skip",
        "guard-early: the guard's switch off covers the weight")
    eq(early({ default_weight = -0.5, paged = true, ours = true }), "skip",
        "guard-early: a paged document is left alone with a default weight too")

    -- 2026-11-20: the top margin. The plugin's top bar is painted inside
    -- the top margin; at KOReader's stock 15 it touches the first line. A
    -- new Quran book, while the bar is on, gets the smallest margin that
    -- holds the bar and KOReader's medium margin below it.
    do
        eq(SG.TOP, "copt_t_page_margin", "guard-top: KOReader's per-book key for the top margin")
        eq(SG.SYNC, "copt_sync_t_b_page_margins", "guard-top: KOReader's per-book key for Sync T/B Margins")
        eq(SG.ROOM, 10, "guard-top: the room below the bar is KOReader's medium margin")
        -- KOReader's Screen:scaleBySize on a 1072x1448 screen without a dpi override
        local function kscale(m) return math.ceil(m * 1072 / 600) end
        eq(SG.fitTop(33, kscale), 28, "guard-top: bar of 33 dots (font size 13) on a Clara: margin 28")
        eq(kscale(28) >= 33 + kscale(10) and kscale(27) < 33 + kscale(10), true,
            "guard-top: 28 is the smallest margin that holds bar and room")
        eq(SG.fitTop(74, kscale), 51, "guard-top: bar of 74 dots (font size 30): margin 51")
        eq(SG.fitTop(33, function(m) return m end), 43, "guard-top: with a scale of one dot per unit")
        eq(SG.fitTop(5000, kscale), 140, "guard-top: never more than KOReader's largest margin")
        eq(SG.inheritedTop(nil, nil, 15, 28), 15, "guard-top: a new book would take the stock 15")
        eq(SG.inheritedTop(nil, 20, 15, 28), 20, "guard-top: or the reader's default when there is one")
        eq(SG.inheritedTop(nil, 30, 15, 28), nil, "guard-top: a default that holds the bar needs nothing")
        eq(SG.inheritedTop(nil, 28, 15, 28), nil, "guard-top: exactly the fitting margin needs nothing")
        eq(SG.inheritedTop(15, nil, 15, 28), nil, "guard-top: a margin saved in the book is the book's own")
        eq(SG.inheritedTop(40, 5, 15, 28), nil, "guard-top: also a large saved margin under a small default")
        eq(SG.inheritedTop(nil, nil, 15, nil), nil, "guard-top: the bar off means nothing to do")
        eq(SG.inheritedTop(nil, "x", 15, 28), 15, "guard-top: an odd default type falls back to the stock value")
        eq(early({ stock_top = 15, fit_top = 28 }), "peek",
            "guard-top-early: bar on, a book never opened: look inside the file")
        eq(early({ stock_top = 15, fit_top = 28, ours = true }), "fix",
            "guard-top-early: a Quran book that would take a margin too small for the bar is fixed")
        eq(early({ stock_top = 15, fit_top = 28, ours = false }), "skip",
            "guard-top-early: another book keeps the reader's margin")
        eq(early({ stock_top = 15, fit_top = nil, ours = true }), "skip",
            "guard-top-early: the bar off: the margin is left alone")
        eq(early({ stock_top = 15, fit_top = 28, saved_top = 15, ours = true }), "skip",
            "guard-top-early: a margin saved in the book is left alone")
        eq(early({ stock_top = 15, fit_top = 28, default_top = 30, ours = true }), "skip",
            "guard-top-early: a reader's default that holds the bar is left alone")
        eq(early({ stock_top = 15, fit_top = 28, flag = { state = "ok" }, ours = true }), "skip",
            "guard-top-early: a book seen before is the reader's")
        eq(early({ guard_on = false, stock_top = 15, fit_top = 28, ours = true }), "skip",
            "guard-top-early: the guard's switch off covers the margin")
        local st, w, top = SG.noticeParts({ state = "fixed", top = 15, top_to = 28 }, true, true, true)
        eq(st, false, "guard-top-notice: a margin-only fix says nothing about the style")
        eq(w, nil, "guard-top-notice: nor about the weight")
        eq(top, 15, "guard-top-notice: it names the margin the book would have taken")
        st, w, top = SG.noticeParts({ state = "fixed", top = 15, top_to = 28 }, true, true, false)
        eq(top, nil, "guard-top-notice: a margin changed again meanwhile is not claimed")
        st = SG.noticeParts({ state = "fixed", notice = true }, true, true, true)
        eq(st, true, "guard-top-notice: an old mark without weight or margin still means the style")
    end

    -- 2026-11-20: the side margins and KOReader's page numbers in the
    -- margin (ReaderPageMap). Its box is the side margin less one space,
    -- but at least one digit and one space wide; our Arabic text puts ink
    -- a few dots past its own edge. The fitting side margin is KOReader's
    -- smallest label (a digit with a space on each side), so the box
    -- stands one space from the text. Figures as measured in KOReader:
    -- label font 14 on a 1072x1448 screen at 300 dpi, space
    -- 7 and digit 15 dots.
    do
        local function kscale(m) return math.ceil(m * 1072 / 600) end
        eq(SG.SIDES, "copt_h_page_margins", "guard-side: KOReader's per-book key for the side margins")
        eq(SG.LABELS, "pagemap_show_page_labels", "guard-side: KOReader's key for the page numbers in the margin")
        eq(SG.MAX, 140, "guard-side: KOReader's largest margin")
        local w, into = SG.labelBox(kscale(10), 7, 15)
        eq(w, 22, "guard-side: at the stock side margin 10 (18 dots) the box is a digit and a space wide (22)")
        eq(into, 4, "guard-side: so it reaches 4 dots into the text (as measured in KOReader)")
        w, into = SG.labelBox(kscale(12), 7, 15)
        eq(into, 0, "guard-side: at 12 (22 dots) the box ends at the text's edge")
        eq(kscale(12) - w, 0, "guard-side: with no room for ink past that edge (4 columns still hidden in Hafs)")
        w, into = SG.labelBox(kscale(14), 7, 15)
        eq(into == 0 and kscale(14) - w == 4, true,
            "guard-side: at 14 (26 dots) 4 dots of room: the ink measured past the edge is 4 at most")
        w = SG.labelBox(kscale(20), 7, 15)
        eq(w, kscale(20) - 7, "guard-side: at a wide margin the box is the margin less one space")
        eq(SG.fitSide(7, 15, kscale), 16, "guard-side: label font 14 on a Clara: side margin 16 (29 dots)")
        w = SG.labelBox(kscale(16), 7, 15)
        eq(kscale(16) - w, 7, "guard-side: at 16 the box stands one space (7 dots) from the text, as KOReader means it")
        eq(kscale(15) < 29 and kscale(16) >= 29, true, "guard-side: 16 is the smallest margin that does")
        eq(SG.fitSide(4, 9, kscale), 9, "guard-side: label font 8 (space 4, digit 9): 9, so the stock 10 holds")
        eq(SG.fitSide(5, 10, kscale), 11, "guard-side: label font 10 (space 5, digit 10): 11")
        eq(SG.fitSide(6, 13, kscale), 14, "guard-side: label font 12 (space 6, digit 13): 14")
        eq(SG.fitSide(10, 21, kscale), 23, "guard-side: a label font of about 20: 23")
        eq(SG.fitSide(500, 500, kscale), 140, "guard-side: never more than KOReader's largest margin")
        eq(SG.smallest(0, kscale), 0, "guard-side: nothing needed is margin 0")
        local p = { 10, 12 }
        local c = SG.pair(p)
        eq(c ~= p and c[1] == 10 and c[2] == 12, true, "guard-side: a pair is copied, never shared")
        eq(SG.pair({ 10 }), nil, "guard-side: half a pair is no pair")
        eq(SG.pair("10"), nil, "guard-side: nor is a string")
        c = SG.raised({ 10, 20 }, 16)
        eq(c[1] == 16 and c[2] == 20, true, "guard-side: both sides raised, a larger side kept")
        eq(SG.same({ 16, 16 }, { 16, 16 }), true, "guard-side: the same pair")
        eq(SG.same({ 16, 16 }, { 16, 20 }), false, "guard-side: another pair")
        eq(SG.same(nil, { 16, 16 }), false, "guard-side: no pair is not the same")
        c = SG.inheritedSides(nil, nil, { 10, 10 }, 16)
        eq(c and c[1] == 10 and c[2] == 10, true, "guard-side: a new book would take the stock 10 and 10")
        c = SG.inheritedSides(nil, { 10, 20 }, { 10, 10 }, 16)
        eq(c and c[1] == 10 and c[2] == 20, true, "guard-side: or the reader's default pair, one side too small")
        eq(SG.inheritedSides(nil, { 16, 16 }, { 10, 10 }, 16), nil, "guard-side: a default that holds the numbers needs nothing")
        eq(SG.inheritedSides(nil, { 20, 30 }, { 10, 10 }, 16), nil, "guard-side: nor a larger one")
        eq(SG.inheritedSides({ 10, 10 }, nil, { 10, 10 }, 16), nil, "guard-side: side margins saved in the book are the book's own")
        eq(SG.inheritedSides(nil, nil, { 10, 10 }, nil), nil, "guard-side: the page numbers off means nothing to do")
        c = SG.inheritedSides(nil, "x", { 10, 10 }, 16)
        eq(c and c[1] == 10, true, "guard-side: an odd default falls back to the stock pair")
        eq(SG.labelsOn(nil, true), true, "guard-side: no setting in the book: the reader's default on")
        eq(SG.labelsOn(nil, nil), false, "guard-side: KOReader's stock: off")
        eq(SG.labelsOn(false, true), false, "guard-side: the book's own off wins")
        eq(SG.labelsOn(true, nil), true, "guard-side: and its own on")
        eq(SG.labelsOn(nil, 1), false, "guard-side: an odd default is not on (KOReader's isTrue)")
        local t, s = SG.plan(15, 28, { 10, 10 }, 16)
        eq(t == 28 and s and s[1] == 16 and s[2] == 16, true, "guard-side-plan: both too small: top 28, sides 16")
        t, s = SG.plan(28, 28, { 10, 10 }, 16)
        eq(t == nil and s and s[1] == 16, true, "guard-side-plan: the top holds: sides only")
        t, s = SG.plan(15, 28, { 16, 16 }, 16)
        eq(t == 28 and s == nil, true, "guard-side-plan: the sides hold: top only")
        t, s = SG.plan(15, nil, { 10, 10 }, nil)
        eq(t == nil and s == nil, true, "guard-side-plan: bar and page numbers off: nothing")
        t, s = SG.plan(40, 28, { 20, 10 }, 16)
        eq(t == nil and s and s[1] == 20 and s[2] == 16, true, "guard-side-plan: never lowered, a larger side kept")
        t, s = SG.plan(15, 28, nil, 16)
        eq(t == 28 and s == nil, true, "guard-side-plan: no pair known: the sides are left")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16 }), "peek",
            "guard-side-early: page numbers on, a book never opened: look inside the file")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16, ours = true }), "fix",
            "guard-side-early: a Quran book that would take sides too small is fixed")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16, ours = false }), "skip",
            "guard-side-early: another book keeps the reader's sides")
        eq(early({ stock_sides = { 10, 10 }, fit_side = nil, ours = true }), "skip",
            "guard-side-early: page numbers off: the sides are left alone")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16, saved_sides = { 10, 10 }, ours = true }),
            "skip", "guard-side-early: sides saved in the book are left alone")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16, default_sides = { 18, 18 }, ours = true }),
            "skip", "guard-side-early: a reader's default that holds them is left alone")
        eq(early({ stock_sides = { 10, 10 }, fit_side = 16, flag = { state = "ok" }, ours = true }),
            "skip", "guard-side-early: a book seen before is the reader's")
        eq(early({ guard_on = false, stock_sides = { 10, 10 }, fit_side = 16, ours = true }),
            "skip", "guard-side-early: the guard's switch off covers the sides")
        local st, wt, tp, sd = SG.noticeParts({ state = "fixed", sides = { 10, 10 }, sides_to = { 16, 16 } },
            true, true, true, true)
        eq(st == false and wt == nil and tp == nil, true, "guard-side-notice: a sides-only fix names nothing else")
        eq(sd and sd[1] == 10, true, "guard-side-notice: it names the sides the book would have taken")
        st, wt, tp, sd = SG.noticeParts({ state = "fixed", sides = { 10, 10 }, sides_to = { 16, 16 } },
            true, true, true, false)
        eq(sd, nil, "guard-side-notice: sides changed again meanwhile are not claimed")
        st, wt, tp, sd = SG.noticeParts({ state = "fixed", top = 15, top_to = 28, sides = { 10, 10 },
            sides_to = { 16, 16 } }, true, true, true, true)
        eq(tp == 15 and sd ~= nil and st == false, true, "guard-side-notice: top and sides together")
    end

    -- 2026-11-21: the page turns. KOReader turns pages left to right
    -- unless "Invert page turn taps and swipes" is on, and a mirrored
    -- (right-to-left) interface turns the taps round once more
    -- (ReaderView:getTapZones); it never reads the book's own direction.
    do
        eq(SG.TURNS, "inverse_reading_order", "guard-turns: KOReader's per-book key (the reader's default has the same name)")
        eq(SG.rtl(false, false), false, "guard-turns: stock KOReader turns left to right")
        eq(SG.rtl(true, false), true, "guard-turns: the switch on turns right to left")
        eq(SG.rtl(false, true), true, "guard-turns: a mirrored interface turns right to left with the switch off")
        eq(SG.rtl(true, true), false, "guard-turns: and left to right with it on")
        eq(SG.rtl(nil, nil), false, "guard-turns: nothing known is KOReader's stock")
        eq(SG.turnsValue(true, false), true, "guard-turns: right to left is the switch on")
        eq(SG.turnsValue(true, true), false, "guard-turns: in a mirrored interface the switch off")
        eq(SG.turnsValue(false, false), false, "guard-turns: left to right is the switch off")
        eq(SG.turnsValue(false, true), true, "guard-turns: in a mirrored interface the switch on")
        local all = true
        for _i, m in ipairs({ false, true }) do
            for _j, r in ipairs({ false, true }) do
                if SG.rtl(SG.turnsValue(r, m), m) ~= r then all = false end
            end
        end
        eq(all, true, "guard-turns: the value for a direction turns that way, mirrored or not")
        eq(SG.inheritedTurns(nil, false, false), true, "guard-turns: a new book under stock KOReader gets the switch on")
        eq(SG.inheritedTurns(nil, nil, false), true, "guard-turns: no default is the stock off")
        eq(SG.inheritedTurns(nil, true, false), nil, "guard-turns: a default that turns right to left needs nothing")
        eq(SG.inheritedTurns(nil, false, true), nil, "guard-turns: nor does a mirrored interface with the switch off")
        eq(SG.inheritedTurns(nil, true, true), false, "guard-turns: a mirrored interface with the switch on: off")
        eq(SG.inheritedTurns(false, false, false), nil, "guard-turns: a switch saved in the book is the book's own")
        eq(SG.inheritedTurns(true, false, false), nil, "guard-turns: an on saved in the book too")
        -- before loading
        eq(early({ default_turns = false }), "peek",
            "guard-turns-early: stock KOReader, a book never opened: look inside the file")
        eq(early({ default_turns = false, ours = true }), "fix",
            "guard-turns-early: a Quran book that would turn left to right is fixed")
        eq(early({ default_turns = false, ours = false }), "skip",
            "guard-turns-early: another book keeps the reader's page turns")
        eq(early({ default_turns = false, saved_turns = false, ours = true }), "skip",
            "guard-turns-early: a switch saved in the book is left alone")
        eq(early({ default_turns = true, ours = true }), "skip",
            "guard-turns-early: a default that turns right to left needs nothing")
        eq(early({ default_turns = false, mirrored = true, ours = true }), "skip",
            "guard-turns-early: a mirrored interface turns right to left already")
        eq(early({ default_turns = true, mirrored = true, ours = true }), "fix",
            "guard-turns-early: a mirrored interface with the switch on turns left to right: fixed")
        eq(early({ default_turns = false, flag = { state = "ok" }, ours = true }), "skip",
            "guard-turns-early: a book seen before is the reader's")
        eq(early({ guard_on = false, default_turns = false, ours = true }), "skip",
            "guard-turns-early: the guard's switch off covers the page turns")
        eq(early({ default_turns = false, paged = true, ours = true }), "skip",
            "guard-turns-early: a paged document is left alone")
        -- once the book is ready
        eq(SG.ready(nil, 1, 1, true, true, nil, true), "turns",
            "guard-turns-ready: first meeting, only the page turns: set them")
        eq(SG.ready(nil, 1, 1, true, true, -0.5, true), "weight",
            "guard-turns-ready: with a weight too: the weight plan takes both")
        eq(SG.ready(nil, 0, 0, true, true, nil, true), "fix", "guard-turns-ready: style off: the fix takes them along")
        eq(SG.ready(nil, 1, 1, false, true, nil, true), "mark",
            "guard-turns-ready: the guard off: remembered, left as they are")
        eq(SG.ready(nil, 1, 1, true, false, nil, true), "skip", "guard-turns-ready: not ours: left alone")
        eq(SG.ready({ state = "ok" }, 1, 1, true, true, nil, true), "skip", "guard-turns-ready: seen before: left alone")
        eq(SG.ready(nil, 1, 1, true, true, nil, nil), "mark", "guard-turns-ready: nothing to do: remembered")
        eq(SG.ready({ state = "fixed", notice = true, turns = true }, 1, 1, true, true), "notice",
            "guard-turns-ready: page turns set before loading are told")
        -- the notice's parts
        local st, wt, tp, sd, tn = SG.noticeParts({ state = "fixed", turns = true }, true, true, true, true, true)
        eq(st == false and wt == nil and tp == nil and sd == nil and tn == true, true,
            "guard-turns-notice: a page-turns-only fix names only the page turns")
        st, wt, tp, sd, tn = SG.noticeParts({ state = "fixed", turns = true }, true, true, true, true, false)
        eq(tn, false, "guard-turns-notice: page turns changed again meanwhile are not claimed")
        st, wt, tp, sd, tn = SG.noticeParts({ state = "fixed", style = true, weight = -0.5, top = 15, top_to = 28,
            sides = { 10, 10 }, sides_to = { 16, 16 }, turns = true }, true, true, true, true, true)
        eq(st == true and wt == -0.5 and tp == 15 and sd ~= nil and tn == true, true,
            "guard-turns-notice: all five together")
        st, wt, tp, sd, tn = SG.noticeParts({ state = "fixed", notice = true }, true, true, true, true, true)
        eq(st == true and tn == false, true, "guard-turns-notice: an old mark still means the style, and no page turns")
    end

    -- 2026-11-21: what a NEW Quran book would get now, and what setting
    -- the open book up again ("Set this book up again") would change
    do
        local W = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 } })
        eq(W.css == 1 and W.fonts == 1 and W.weight == 0, true, "again-new: style and fonts on, font weight 0")
        eq(W.top == 15 and SG.same(W.sides, { 10, 10 }), true,
            "again-new: KOReader's stock margins while the bar and the page numbers are off")
        eq(W.inverse, true, "again-new: page turns right to left (the switch on)")
        W = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, mirrored = true })
        eq(W.inverse, false, "again-new: in a mirrored interface the switch off")
        W = SG.newBook({ default_top = 20, stock_top = 15, default_sides = { 12, 14 }, stock_sides = { 10, 10 } })
        eq(W.top == 20 and SG.same(W.sides, { 12, 14 }), true, "again-new: the reader's default margins come first")
        W = SG.newBook({ default_top = 20, stock_top = 15, fit_top = 28, default_sides = { 12, 20 },
            stock_sides = { 10, 10 }, fit_side = 16 })
        eq(W.top == 28 and SG.same(W.sides, { 16, 20 }), true,
            "again-new: raised for the bar and the page numbers, a larger side kept")
        W = SG.newBook({ default_top = 40, stock_top = 15, fit_top = 28, stock_sides = { 10, 10 } })
        eq(W.top, 40, "again-new: a default larger than the bar needs is what a new book gets")
        W = SG.newBook({ default_top = "x", stock_top = 15, default_sides = { 5 }, stock_sides = { 10, 10 } })
        eq(W.top == 15 and SG.same(W.sides, { 10, 10 }), true, "again-new: odd defaults fall back to the stock values")
        W = SG.newBook({})
        eq(W.top == nil and W.sides == nil, true, "again-new: margins that cannot be known are left out")
        local stock = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 } })
        local function now(t)
            local n = { css = 1, fonts = 1, weight = 0, top = 15, sides = { 10, 10 }, inverse = true }
            for k, v in pairs(t or {}) do n[k] = v end
            return n
        end
        eq(SG.changes(now(), stock), nil, "again-changes: a book set up as a new one would be: nothing")
        eq(SG.changes(now({ weight = false }), stock), nil, "again-changes: an odd weight counts as KOReader's 0")
        local n = now(); n.weight = nil
        eq(SG.changes(n, stock), nil, "again-changes: no weight known is KOReader's 0")
        local bar = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, fit_top = 28 })
        local ch = SG.changes(now({ top = 38 }), bar)
        eq(ch and ch.top == 38 and ch.top_to == 28 and ch.layout == true, true,
            "again-changes: a top margin larger than a new book gets is lowered (38 to 28), with a layout")
        eq(ch.sides == nil and ch.weight == nil and ch.style == nil and ch.turns == nil, true, "again-changes: and nothing else")
        ch = SG.changes(now({ top = 15 }), bar)
        eq(ch and ch.top == 15 and ch.top_to == 28, true, "again-changes: a smaller one is raised")
        ch = SG.changes(now(), SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, fit_side = 16 }))
        eq(ch and SG.same(ch.sides, { 10, 10 }) and SG.same(ch.sides_to, { 16, 16 }) and ch.top == nil, true,
            "again-changes: page numbers shown: sides 10 to 16")
        ch = SG.changes(now({ sides = { 16, 20 } }), stock)
        eq(ch and SG.same(ch.sides_to, { 10, 10 }), true, "again-changes: page numbers off: the sides back to 10")
        local want = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, fit_side = 16 })
        ch = SG.changes(now(), want)
        eq(ch.sides_to ~= want.sides, true, "again-changes: the new pair is a table of its own")
        ch = SG.changes(now({ weight = 1 }), stock)
        eq(ch and ch.weight == 1 and ch.layout == true, true, "again-changes: a weight set by hand is offered back to 0")
        ch = SG.changes(now({ css = 0 }), stock)
        eq(ch and ch.style == true and ch.layout == true, true, "again-changes: style off: switched on, with a layout")
        ch = SG.changes(now({ fonts = 0 }), stock)
        eq(ch and ch.style == true, true, "again-changes: fonts off counts as the style")
        ch = SG.changes(now({ inverse = false }), stock)
        eq(ch and ch.turns == true and ch.layout == nil, true, "again-changes: page turns alone need no layout")
        n = now(); n.inverse = nil
        eq(SG.changes(n, stock), nil, "again-changes: page turns that cannot be known are left")
        ch = SG.changes(now({ inverse = true, mirrored = true }),
            SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, mirrored = true }))
        eq(ch and ch.turns == false, true, "again-changes: in a mirrored interface right to left is the switch off")
        n = now(); n.sides = nil
        eq(SG.changes(n, want), nil, "again-changes: no side margins known: they are left")
        ch = SG.changes(now({ css = 0, weight = -0.5, top = 40, sides = { 20, 20 }, inverse = false }), bar)
        eq(ch.style and ch.weight == -0.5 and ch.top_to == 28 and SG.same(ch.sides_to, { 10, 10 }) and ch.turns == true,
            true, "again-changes: everything at once")
        eq(SG.syncAfter(1, 28, 15), 0, "again-sync: Sync T/B on and the top now differs from the bottom: off")
        eq(SG.syncAfter(1, 15, 15), nil, "again-sync: equal margins leave it")
        eq(SG.syncAfter(0, 28, 15), nil, "again-sync: off stays off")
        eq(SG.syncAfter(nil, 28, 15), nil, "again-sync: not known is left")
    end

    -- once the book is ready
    eq(SG.ready({ state = "fixed", notice = true }, 1, 1, true, true), "notice",
        "guard-ready: a fixed book tells the reader")
    eq(SG.ready({ state = "fixed", notice = true }, 1, 1, false, true), "notice",
        "guard-ready: the notice is owed even if the guard was switched off meanwhile")
    eq(SG.ready({ state = "fixed", notice = true }, 1, 1, true, false), "notice",
        "guard-ready: and even if the plugin's detection disagrees with the early look")
    eq(SG.ready({ state = "fixed" }, 0, 0, true, true), "skip",
        "guard-ready: seen before and off now: the reader's choice")
    eq(SG.ready({ state = "ok" }, 0, 1, true, true), "skip",
        "guard-ready: seen before with its style on, later switched off: left alone")
    eq(SG.ready(nil, 1, 1, true, true), "mark", "guard-ready: first meeting with both on is remembered")
    eq(SG.ready(nil, 1, 1, false, true), "mark", "guard-ready: remembered with the guard off too")
    eq(SG.ready(nil, 0, 0, true, true), "fix", "guard-ready: first meeting with both off is fixed")
    eq(SG.ready(nil, 1, 0, true, true), "fix", "guard-ready: first meeting with fonts off is fixed")
    eq(SG.ready(nil, 0, 0, false, true), "skip", "guard-ready: guard off, nothing is changed or marked")
    eq(SG.ready(nil, 0, 0, true, false), "skip", "guard-ready: a book that is not ours is never fixed")
    eq(SG.ready(nil, 1, 1, true, false), "skip", "guard-ready: nor marked")
    eq(SG.ready(nil, 0, 0, true, nil), "skip", "guard-ready: unknown counts as not ours")
    eq(SG.ready(nil, 1, 1, true, true, -0.5), "weight",
        "guard-ready: first meeting, style on, an inherited weight: set it to 0")
    eq(SG.ready(nil, 1, 1, false, true, -0.5), "mark",
        "guard-ready: with the guard off the weight is left and the book remembered")
    eq(SG.ready(nil, 0, 0, true, true, -0.5), "fix",
        "guard-ready: style off and an inherited weight: the fix takes both")
    eq(SG.ready({ state = "ok" }, 1, 1, true, true, -0.5), "skip",
        "guard-ready: a book seen before keeps its weight")
    eq(SG.ready(nil, 1, 1, true, false, -0.5), "skip",
        "guard-ready: a book that is not ours keeps its weight")
    eq(SG.ready({ state = "fixed", notice = true, weight = -0.5 }, 1, 1, true, true), "notice",
        "guard-ready: a weight fixed before loading tells the reader")

    -- the module itself, with stand-ins for the book's settings
    local QS = dofile(PLUGIN_DIR .. "/quran_setup.lua")
    local function fakeSettings(init)
        local d = {}
        for k, v in pairs(init or {}) do d[k] = v end
        return {
            _d = d,
            readSetting = function(_, k) return d[k] end,
            saveSetting = function(_, k, v) d[k] = v end,
            isFalse = function(_, k) return d[k] == false end,
            flush = function() end,
        }
    end
    -- a stand-in for KOReader's archive reader: entries become known as
    -- the iteration passes them, like the real one
    local opens = 0
    local function fakeArchiver(files, fail)
        local Reader = {}
        Reader.__index = Reader
        function Reader:new() return setmetatable({ entries = {}, index = 0 }, self) end
        function Reader:open(path)
            opens = opens + 1
            if fail == "open" then return nil end
            if fail == "throw" then error("boom") end
            self.index = 0
            return path ~= nil
        end
        function Reader:iterate()
            self.index = 0
            return function()
                self.index = self.index + 1
                local f = files[self.index]
                if not f then return nil end
                local e = { path = f[1], mode = "file", index = self.index }
                self.entries[f[1]] = e
                return e
            end
        end
        function Reader:extractToMemory(key)
            local e = self.entries[key]
            return e and files[e.index][2] or nil
        end
        function Reader:close() end
        return { Reader = Reader }
    end
    local CONTAINER = '<rootfile full-path="OEBPS/package.opf"/>'
    local QURAN_OPF = "<dc:subject>Quran</dc:subject><dc:publisher>quran-ebook</dc:publisher>"
    local NOVEL_OPF = "<dc:subject>Fiction</dc:subject><dc:description>A tale</dc:description>"
    local saved_arch = package.loaded["ffi/archiver"]
    local saved_grs = G_reader_settings
    -- `turns`: the reader's default page turns ("Invert page turn taps
    -- and swipes"); nil reads as on (right to left already), so that the
    -- cases from before the page turns were guarded keep their meaning.
    -- `notes`: the reader's default for "Hide non-linear fragments"; nil
    -- reads as on (the notes outside the page count already), for the
    -- same reason (2026-12-02).
    -- `labels`: the reader's default for "Show stable page numbers in
    -- margin"; nil reads as on (the page numbers in the margin already),
    -- for the same reason (2026-12-03). These cases have no stand-in for
    -- KOReader's fonts, so no side margin is worked out for the numbers.
    local function defaults(css, fonts, weight, turns, notes, labels)
        G_reader_settings = { readSetting = function(_, k)
            if k == "copt_embedded_css" then return css end
            if k == "copt_embedded_fonts" then return fonts end
            if k == "copt_font_base_weight" then return weight end
            if k == "inverse_reading_order" then
                if turns == nil then return true end
                return turns
            end
            if k == "hide_nonlinear_flows" then
                if notes == nil then return true end
                return notes
            end
            if k == "pagemap_show_page_labels" then
                if labels == nil then return true end
                return labels
            end
        end }
    end
    local function doc(file) return { file = file, info = { has_pages = false } } end
    local function load(ds, d, q)
        QS.beforeLoad(q or { settings = fakeSettings() }, ds, d or doc("/books/q.epub"))
        return ds._d
    end

    -- a Quran book opened before, saved as off (the owner's two books)
    do
        defaults(nil, nil)
        local cache = os.tmpname()
        local fh = assert(io.open(cache, "w")); fh:write("x"); fh:close()
        local d = load(fakeSettings({ copt_embedded_css = 0, copt_embedded_fonts = 0,
            doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" }, cache_file_path = cache }))
        eq(d.copt_embedded_css, 1, "guard-load: a saved-off Quran book gets its style on")
        eq(d.copt_embedded_fonts, 1, "guard-load: and its fonts on")
        eq(type(d.quran_style_guard), "table", "guard-load: the book is marked")
        eq(d.quran_style_guard.state, "fixed", "guard-load: marked as fixed")
        eq(d.quran_style_guard.notice, true, "guard-load: a notice is owed")
        local still = io.open(cache)
        if still then still:close() end
        eq(still, nil, "guard-load: the page cache built with the style off is removed")
        os.remove(cache)
    end

    -- 2026-11-20: the margins before loading, with stand-ins for
    -- KOReader's screen, its font faces, its text widths and its table of
    -- options
    do
        local keep = { device = package.loaded["device"], font = package.loaded["ui/font"],
            opts = package.loaded["ui/data/creoptions"], grs = G_reader_settings,
            tw = package.loaded["ui/widget/textwidget"], pm = package.loaded["apps/reader/modules/readerpagemap"] }
        local function kscale(m) return math.ceil(m * 1072 / 600) end
        package.loaded["device"] = { screen = { scaleBySize = function(_, m) return kscale(m) end } }
        -- 2026-12-03: a new Quran book is looked into for the page numbers
        -- of a print. The books of these cases carry none (the cases with
        -- such numbers have their own block further down), so the cases
        -- keep their meaning.
        keep.arch = package.loaded["ffi/archiver"]
        package.loaded["ffi/archiver"] = fakeArchiver({
            { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
        -- Noto Sans: a line is about 1.362 times the size in dots
        local faces = {}
        package.loaded["ui/font"] = { getFace = function(_, name, size)
            faces[#faces + 1] = name
            return { size = size, ftsize = { getHeightAndAscender = function() return kscale(size) * 1.362, kscale(size) end } }
        end }
        -- the widths of a space and a digit in KOReader's label font on a
        -- Clara, as measured in KOReader (size: space, digit)
        local WIDTHS = { [8] = { 4, 9 }, [10] = { 5, 10 }, [12] = { 6, 13 }, [14] = { 7, 15 } }
        local freed = 0
        package.loaded["ui/widget/textwidget"] = { new = function(_, o)
            return { getWidth = function() return WIDTHS[o.face.size][o.text == " " and 1 or 2] end,
                     free = function() freed = freed + 1 end }
        end }
        package.loaded["apps/reader/modules/readerpagemap"] = nil
        package.loaded["ui/data/creoptions"] = { { options = {
            { name = "h_page_margins", default_value = { 10, 10 } },
            { name = "t_page_margin", default_value = 15 },
            { name = "sync_t_b_page_margins", default_value = 0 } } } }
        local function reader(t)
            -- page turns right to left already and the notes outside the
            -- page count already, unless a case says otherwise
            G_reader_settings = { readSetting = function(_, k)
                if k == "inverse_reading_order" and t[k] == nil then return true end
                if k == "hide_nonlinear_flows" and t[k] == nil then return true end
                return t[k]
            end }
        end
        local function plugin(t) return { settings = fakeSettings(t) } end
        local quran_book = function(extra)
            local s = { doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }
            for k, v in pairs(extra or {}) do s[k] = v end
            return fakeSettings(s)
        end
        reader({})
        eq(QS.fittingTop(plugin({ show_header_overlay = true })), 28,
            "guard-top-load: the fitting margin for the bar at font size 13")
        eq(QS.fittingTop(plugin({ show_header_overlay = true, header_font_size = 30 })), 51,
            "guard-top-load: and at font size 30")
        local d = load(quran_book(), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin, 28, "guard-top-load: a new Quran book, bar on: margin 28 before loading")
        eq(type(d.quran_style_guard) == "table" and d.quran_style_guard.top, 15,
            "guard-top-load: the mark keeps the margin the book would have taken")
        eq(d.quran_style_guard.top_to, 28, "guard-top-load: and the one it got")
        eq(d.quran_style_guard.notice, true, "guard-top-load: a notice is owed")
        eq(d.quran_style_guard.style, nil, "guard-top-load: the style is not claimed")
        eq(d.copt_sync_t_b_page_margins, nil, "guard-top-load: Sync T/B off by default is not written")
        d = load(quran_book(), nil, plugin({}))
        eq(d.copt_t_page_margin, nil, "guard-top-load: the bar off: no margin is written")
        eq(d.quran_style_guard, nil, "guard-top-load: and the book is not marked")
        d = load(quran_book({ copt_t_page_margin = 15 }), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin, 15, "guard-top-load: a saved margin is kept")
        eq(d.quran_style_guard, nil, "guard-top-load: and the book is not marked")
        reader({ copt_t_page_margin = 35 })
        d = load(quran_book(), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin, nil, "guard-top-load: a default that holds the bar is inherited as it is")
        reader({ copt_sync_t_b_page_margins = 1 })
        d = load(quran_book(), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin, 28, "guard-top-load: with Sync T/B on by default the margin is set too")
        eq(d.copt_sync_t_b_page_margins, 0,
            "guard-top-load: and Sync T/B is switched off for this book, as KOReader does when the two differ")
        reader({ copt_t_page_margin = 20 })
        d = load(quran_book(), nil, plugin({ show_header_overlay = true, style_guard = false }))
        eq(d.copt_t_page_margin, nil, "guard-top-load: the guard's switch off leaves the margin alone")
        d = load(fakeSettings({ doc_props = { keywords = "Fiction" } }), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin, nil, "guard-top-load: another book keeps the reader's margin")

        -- the side margins for KOReader's page numbers in the margin
        reader({})
        faces = {}
        freed = 0   -- the cases before this one measured too (2026-12-03)
        eq(QS.fittingSide(plugin({})), 16, "guard-side-load: the fitting side margin at KOReader's label size 14")
        eq(faces[1], "ffont", "guard-side-load: measured in KOReader's label font")
        eq(freed, 2, "guard-side-load: the two measuring widgets are freed")
        reader({ pagemap_label_font_size = 12 })
        eq(QS.fittingSide(plugin({})), 14, "guard-side-load: the reader's label size 12: 14")
        local q = plugin({})
        q.ui = { pagemap = { label_font_size = 10 } }
        eq(QS.fittingSide(q), 11, "guard-side-load: an open book's own label size comes first")
        reader({})
        package.loaded["apps/reader/modules/readerpagemap"] = { label_font_face = "xfont", label_default_font_size = 8 }
        faces = {}
        eq(QS.fittingSide(plugin({})), 9, "guard-side-load: KOReader's own default size, when its module says so")
        eq(faces[1], "xfont", "guard-side-load: and its own label font")
        package.loaded["apps/reader/modules/readerpagemap"] = nil
        reader({ pagemap_show_page_labels = true })
        d = load(quran_book(), nil, plugin({}))
        eq(SG.same(d.copt_h_page_margins, { 16, 16 }), true,
            "guard-side-load: page numbers on by default: a new Quran book gets the sides 16 before loading")
        eq(d.copt_t_page_margin, nil, "guard-side-load: with the bar off its top margin is left")
        eq(SG.same(d.quran_style_guard.sides, { 10, 10 }), true, "guard-side-load: the mark keeps the sides it would have taken")
        eq(SG.same(d.quran_style_guard.sides_to, { 16, 16 }), true, "guard-side-load: and the ones it got")
        eq(d.quran_style_guard.top, nil, "guard-side-load: and names no top margin")
        eq(d.quran_style_guard.notice, true, "guard-side-load: a notice is owed")
        eq(d.copt_h_page_margins ~= d.quran_style_guard.sides_to, true,
            "guard-side-load: the book's option and the mark are tables of their own")
        d = load(quran_book(), nil, plugin({ show_header_overlay = true }))
        eq(d.copt_t_page_margin == 28 and SG.same(d.copt_h_page_margins, { 16, 16 }), true,
            "guard-side-load: bar and page numbers on: top and sides in one go")
        eq(d.quran_style_guard.top == 15 and d.quran_style_guard.sides ~= nil, true,
            "guard-side-load: the mark names both")
        reader({ pagemap_show_page_labels = true, copt_h_page_margins = { 20, 12 } })
        d = load(quran_book(), nil, plugin({}))
        eq(SG.same(d.copt_h_page_margins, { 20, 16 }), true, "guard-side-load: a larger side of the default is kept")
        reader({ pagemap_show_page_labels = true, copt_h_page_margins = { 16, 20 } })
        d = load(quran_book(), nil, plugin({}))
        eq(d.copt_h_page_margins, nil, "guard-side-load: a default that holds them is inherited as it is")
        eq(d.quran_style_guard, nil, "guard-side-load: and the book is not marked")
        reader({ pagemap_show_page_labels = true })
        d = load(quran_book({ copt_h_page_margins = { 10, 10 } }), nil, plugin({}))
        eq(SG.same(d.copt_h_page_margins, { 10, 10 }), true, "guard-side-load: saved sides are kept")
        d = load(quran_book({ pagemap_show_page_labels = false }), nil, plugin({}))
        eq(d.copt_h_page_margins, nil, "guard-side-load: the book's own page numbers off: sides left")
        d = load(quran_book(), nil, plugin({ style_guard = false }))
        eq(d.copt_h_page_margins, nil, "guard-side-load: the guard's switch off leaves the sides alone")
        d = load(fakeSettings({ doc_props = { keywords = "Fiction" } }), nil, plugin({}))
        eq(d.copt_h_page_margins, nil, "guard-side-load: another book keeps the reader's sides")
        reader({})
        d = load(quran_book(), nil, plugin({}))
        eq(d.copt_h_page_margins, nil, "guard-side-load: page numbers off (KOReader's stock): sides left")
        package.loaded["ui/data/creoptions"] = { { options = {} } }
        reader({ pagemap_show_page_labels = true })
        d = load(quran_book(), nil, plugin({}))
        eq(SG.same(d.copt_h_page_margins, { 16, 16 }), true,
            "guard-side-load: without KOReader's table of options the stock pair 10 and 10 is assumed")
        package.loaded["device"], package.loaded["ui/font"] = keep.device, keep.font
        package.loaded["ui/data/creoptions"], G_reader_settings = keep.opts, keep.grs
        package.loaded["ui/widget/textwidget"] = keep.tw
        package.loaded["apps/reader/modules/readerpagemap"] = keep.pm
        package.loaded["ffi/archiver"] = keep.arch
    end
    -- a book never opened, defaults off: the file itself is asked
    defaults(0, 0)
    opens = 0
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "mimetype", "application/epub+zip" }, { "META-INF/container.xml", CONTAINER },
        { "OEBPS/chapter-1.xhtml", "<html/>" }, { "OEBPS/package.opf", QURAN_OPF } })
    do
        local d = load(fakeSettings())
        eq(opens, 1, "guard-load: a new book under off defaults is looked into once")
        eq(d.copt_embedded_css, 1, "guard-load: a new Quran book is fixed before loading (package file last)")
        eq(d.copt_embedded_fonts, 1, "guard-load: fonts too")
        eq(d.quran_style_guard.notice, true, "guard-load: with a notice owed")
    end
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "OEBPS/package.opf", QURAN_OPF }, { "META-INF/container.xml", CONTAINER } })
    eq(load(fakeSettings()).copt_embedded_css, 1,
        "guard-load: a package file listed before the container is still found")
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", NOVEL_OPF } })
    do
        local d = load(fakeSettings())
        eq(d.copt_embedded_css, nil, "guard-load: another new book keeps the reader's defaults")
        eq(d.quran_style_guard, nil, "guard-load: and gets no mark")
    end
    package.loaded["ffi/archiver"] = fakeArchiver({ { "mimetype", "x" }, { "a.xhtml", "y" } })
    eq(load(fakeSettings()).copt_embedded_css, nil,
        "guard-load: a file without a container is left alone")
    package.loaded["ffi/archiver"] = fakeArchiver({}, "open")
    eq(load(fakeSettings()).copt_embedded_css, nil, "guard-load: an unreadable file is left alone")
    package.loaded["ffi/archiver"] = fakeArchiver({}, "throw")
    eq(load(fakeSettings()).copt_embedded_css, nil,
        "guard-load: a reader that throws cannot stop the book from opening")
    package.loaded["ffi/archiver"] = {}
    eq(load(fakeSettings()).copt_embedded_css, nil,
        "guard-load: a KOReader without the archive reader is left to the later check")
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
    opens = 0
    eq(load(fakeSettings(), doc("/books/q.fb2")).copt_embedded_css, nil,
        "guard-load: only EPUB files are looked into")
    eq(opens, 0, "guard-load: another file type is not even opened")
    eq(load(fakeSettings(), doc("/books/Q.EPUB")).copt_embedded_css, 1,
        "guard-load: the file ending is matched in any letter case")
    opens = 0
    eq(load(fakeSettings({ doc_props = { keywords = "Fiction" } })).copt_embedded_css, nil,
        "guard-load: a book with saved metadata is judged by it")
    eq(opens, 0, "guard-load: and not looked into")
    eq(load(fakeSettings({ quran_style_guard = { state = "fixed" }, copt_embedded_css = 0 }))
        .copt_embedded_css, 0, "guard-load: a book seen before keeps a manual off")
    eq(load(fakeSettings(), { file = "/books/q.epub", info = { has_pages = true } })
        .copt_embedded_css, nil, "guard-load: a paged document is left alone")
    eq(load(fakeSettings(), nil, { settings = fakeSettings({ style_guard = false }) })
        .copt_embedded_css, nil, "guard-load: the guard's switch off stops it")
    eq(load(fakeSettings(), nil, {}).copt_embedded_css, 1,
        "guard-load: a plugin without a settings object still works (guard on)")
    eq(pcall(QS.beforeLoad, {}, nil, nil), true,
        "guard-load: no settings and no document do not raise")
    eq(pcall(QS.beforeLoad, {}, fakeSettings(), {}), true,
        "guard-load: a document without a file does not raise")
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "META-INF/container.xml", CONTAINER },
        { "OEBPS/package.opf", "<dc:subject>Quranic studies</dc:subject><dc:description>On the Quran</dc:description>" } })
    eq(load(fakeSettings()).copt_embedded_css, nil,
        "guard-load: a new book that only mentions the Quran is not ours and is left alone")
    eq(load(fakeSettings({ copt_embedded_css = 0, doc_props = { keywords = "Quranic studies" } }))
        .copt_embedded_css, 0, "guard-load: the same for such a book opened before")
    do
        -- the archive is closed on every path, a failed read included
        local closes = 0
        local arch = fakeArchiver({ { "META-INF/container.xml", CONTAINER },
                                    { "OEBPS/package.opf", QURAN_OPF } })
        arch.Reader.close = function() closes = closes + 1 end
        package.loaded["ffi/archiver"] = arch
        load(fakeSettings())
        eq(closes, 1, "guard-load: the file is closed after a look")
        arch.Reader.extractToMemory = function() error("bad zip") end
        eq(load(fakeSettings()).copt_embedded_css, nil, "guard-load: a read that fails changes nothing")
        eq(closes, 2, "guard-load: and the file is closed all the same")
    end
    defaults(nil, nil)
    opens = 0
    eq(load(fakeSettings()).copt_embedded_css, nil, "guard-load: stock defaults (page turns right to left) change nothing")
    eq(opens, 0, "guard-load: such defaults never look into a file")

    -- the font weight, before loading
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
    do
        defaults(nil, nil, -0.5)
        opens = 0
        local cache = os.tmpname()
        local fh = assert(io.open(cache, "w")); fh:write("x"); fh:close()
        local d = load(fakeSettings({ cache_file_path = cache }))
        eq(opens, 1, "guard-weight-load: a new book under a default weight is looked into once")
        eq(d.copt_font_base_weight, 0, "guard-weight-load: a new Quran book gets the weight 0")
        eq(d.quran_style_guard.state, "fixed", "guard-weight-load: the book is marked as fixed")
        eq(d.quran_style_guard.notice, true, "guard-weight-load: a notice is owed")
        eq(d.quran_style_guard.weight, -0.5, "guard-weight-load: the mark keeps the weight it would have taken")
        eq(d.quran_style_guard.style, nil, "guard-weight-load: the style was on, so the mark does not claim it")
        eq(d.copt_embedded_css, 1, "guard-weight-load: the style stays on")
        local still = io.open(cache)
        if still then still:close() end
        eq(still ~= nil, true, "guard-weight-load: the page cache is kept (only a style fix drops it)")
        os.remove(cache)
    end
    do
        defaults(0, 0, 1)
        local d = load(fakeSettings())
        eq(d.copt_font_base_weight, 0, "guard-weight-load: style off and a default weight: the weight is set")
        eq(d.copt_embedded_css, 1, "guard-weight-load: and the style switched on")
        eq(d.quran_style_guard.style, true, "guard-weight-load: the mark names the style")
        eq(d.quran_style_guard.weight, 1, "guard-weight-load: and the weight")
    end
    do
        defaults(nil, nil, -0.5)
        local d = load(fakeSettings({ copt_font_base_weight = -0.5, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(d.copt_font_base_weight, -0.5, "guard-weight-load: a weight saved in the book is never changed")
        eq(d.quran_style_guard, nil, "guard-weight-load: and the book gets no mark before loading")
        d = load(fakeSettings({ copt_embedded_css = 0, copt_embedded_fonts = 0, copt_font_base_weight = 1,
            doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(d.copt_embedded_css, 1, "guard-weight-load: a style fix still happens beside a saved weight")
        eq(d.copt_font_base_weight, 1, "guard-weight-load: and leaves that weight alone")
        eq(d.quran_style_guard.weight, nil, "guard-weight-load: the mark then names no weight")
        eq(d.quran_style_guard.style, true, "guard-weight-load: only the style")
    end
    package.loaded["ffi/archiver"] = fakeArchiver({
        { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", NOVEL_OPF } })
    do
        defaults(nil, nil, -0.5)
        local d = load(fakeSettings())
        eq(d.copt_font_base_weight, nil, "guard-weight-load: another new book keeps the reader's default weight")
        eq(d.quran_style_guard, nil, "guard-weight-load: and gets no mark")
        d = load(fakeSettings(), nil, { settings = fakeSettings({ style_guard = false }) })
        eq(d.copt_font_base_weight, nil, "guard-weight-load: the guard's switch off stops the weight fix")
    end
    defaults(nil, nil)

    -- 2026-11-21: the page turns, before loading. KOReader reads the
    -- book's switch when it reads the book's settings, after this
    -- (ReaderView:onReadSettings): what is saved here is what it takes.
    do
        local keep_bd = package.loaded["ui/bidi"]
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return false end }
        package.loaded["ffi/archiver"] = fakeArchiver({
            { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
        defaults(nil, nil, nil, false)   -- stock KOReader: left to right
        opens = 0
        local d = load(fakeSettings())
        eq(opens, 1, "guard-turns-load: under stock KOReader a new book is looked into once")
        eq(d.inverse_reading_order, true, "guard-turns-load: a new Quran book gets the switch that turns right to left")
        eq(type(d.quran_style_guard) == "table" and d.quran_style_guard.turns, true,
            "guard-turns-load: the mark names the page turns")
        eq(d.quran_style_guard.notice, true, "guard-turns-load: a notice is owed")
        eq(d.quran_style_guard.style == nil and d.quran_style_guard.weight == nil
            and d.quran_style_guard.top == nil and d.quran_style_guard.sides == nil, true,
            "guard-turns-load: and claims nothing else")
        eq(d.copt_t_page_margin == nil and d.copt_h_page_margins == nil and d.copt_font_base_weight == nil, true,
            "guard-turns-load: no margin and no weight is written for it")
        opens = 0
        d = load(fakeSettings({ inverse_reading_order = false, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(d.inverse_reading_order, false, "guard-turns-load: a switch saved in the book is never touched")
        eq(d.quran_style_guard, nil, "guard-turns-load: and the book gets no mark before loading")
        eq(opens, 0, "guard-turns-load: and is not looked into")
        defaults(nil, nil, nil, true)
        opens = 0
        d = load(fakeSettings())
        eq(d.inverse_reading_order, nil, "guard-turns-load: a default that turns right to left is inherited as it is")
        eq(d.quran_style_guard, nil, "guard-turns-load: nothing to do, no mark")
        eq(opens, 0, "guard-turns-load: and no look inside the file")
        -- a mirrored (right-to-left) interface
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return true end }
        defaults(nil, nil, nil, false)
        d = load(fakeSettings())
        eq(d.inverse_reading_order, nil,
            "guard-turns-load: a mirrored interface with the switch off turns right to left already")
        defaults(nil, nil, nil, true)
        d = load(fakeSettings())
        eq(d.inverse_reading_order, false, "guard-turns-load: a mirrored interface with the switch on: the book gets it off")
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return false end }
        -- another book, the guard's switch off, a paged document
        defaults(nil, nil, nil, false)
        package.loaded["ffi/archiver"] = fakeArchiver({
            { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", NOVEL_OPF } })
        d = load(fakeSettings())
        eq(d.inverse_reading_order == nil and d.quran_style_guard == nil, true,
            "guard-turns-load: another new book keeps the reader's page turns")
        package.loaded["ffi/archiver"] = fakeArchiver({
            { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
        d = load(fakeSettings(), nil, { settings = fakeSettings({ style_guard = false }) })
        eq(d.inverse_reading_order, nil, "guard-turns-load: the guard's switch off leaves them")
        d = load(fakeSettings(), { file = "/books/q.epub", info = { has_pages = true } })
        eq(d.inverse_reading_order, nil, "guard-turns-load: a paged document is left alone")
        d = load(fakeSettings({ quran_style_guard = { state = "ok" } }))
        eq(d.inverse_reading_order, nil, "guard-turns-load: a book with the guard's mark is left alone")
        -- with the weight: one step, one mark
        defaults(nil, nil, -0.5, false)
        d = load(fakeSettings())
        eq(d.copt_font_base_weight == 0 and d.inverse_reading_order == true
            and d.quran_style_guard.weight == -0.5 and d.quran_style_guard.turns == true, true,
            "guard-turns-load: weight and page turns in one step, one mark")
        -- the reader's default read the way KOReader reads it (isTrue)
        defaults(nil, nil, nil, "yes")
        d = load(fakeSettings())
        eq(d.inverse_reading_order, true, "guard-turns-load: a default that is not true counts as off")
        defaults(nil, nil)
        package.loaded["ui/bidi"] = keep_bd
    end

    -- the real archive reader on real books, where KOReader and the
    -- sister repo's sample books are present
    package.loaded["ffi/archiver"] = nil
    do
        local ok_arch, A = pcall(require, "ffi/archiver")
        local ours = DATA_ROOT .. "/tests/quran_hafs-indopak_nastaleeq_word-inline_ar-en-hilali-khan.epub"
        local other = DATA_ROOT .. "/tests/test_qcf_fatiha.epub"
        if ok_arch and type(A) == "table" and A.Reader and exists(ours) and exists(other) then
            defaults(0, 0)
            eq(load(fakeSettings(), doc(ours)).copt_embedded_css, 1,
                "guard-real: a real book of ours is recognised from its file (package file is entry 128)")
            eq(load(fakeSettings(), doc(other)).copt_embedded_css, nil,
                "guard-real: a real book without the Quran subject is left alone")
            -- a real zip whose package file comes BEFORE the container:
            -- the real reader has to go back for it
            local tmp_base = os.tmpname()
            local tmp = tmp_base .. ".epub"
            local w = A.Writer and A.Writer:new()
            if w and w:open(tmp, "zip") then
                w:addFileFromMemory("mimetype", "application/epub+zip")
                w:addFileFromMemory("OEBPS/package.opf", QURAN_OPF)
                w:addFileFromMemory("OEBPS/chapter-1.xhtml", "<html/>")
                w:addFileFromMemory("META-INF/container.xml", CONTAINER)
                w:close()
                eq(load(fakeSettings(), doc(tmp)).copt_embedded_css, 1,
                    "guard-real: a package file stored before the container is found by the real reader")
            else
                harness.skip("guard-real odd-order test (no archive writer here)")
            end
            os.remove(tmp)
            os.remove(tmp_base)
            defaults(nil, nil)
        else
            harness.skip("guard-real tests (KOReader's archive reader or the sample books unavailable)")
        end
    end
    package.loaded["ffi/archiver"] = saved_arch
    G_reader_settings = saved_grs

    -- once the book is ready
    local UIMg = require("ui/uimanager")
    local saved_show, saved_tick = UIMg.show, UIMg.nextTick
    local shown, ticks = {}, {}
    -- A question that is a list comes as KOReader's button dialog (the
    -- stand-in hands back what it was built from): its text is the title,
    -- its answers are its two buttons. Read here the way a question box
    -- is read, so that one set of checks covers both kinds; `list` marks it.
    UIMg.show = function(_, w)
        if type(w) == "table" and w.text == nil and type(w.title) == "string" and type(w.buttons) == "table" then
            local row = w.buttons[1]
            w.list, w.text = true, w.title
            w.cancel_text, w.ok_text = row[1].text, row[2].text
            w.cancel_button, w.ok_callback = row[1].callback, row[2].callback
        end
        shown[#shown + 1] = w
    end
    UIMg.nextTick = function(_, fn) ticks[#ticks + 1] = fn end
    local function runTicks()
        local list = ticks
        ticks = {}
        for _i, fn in ipairs(list) do fn() end
    end
    local function reader(css, fonts, flag, has_cache)
        local counts = { invalidated = 0, reloaded = 0 }
        local d = {
            file = "/books/q.epub",
            configurable = { embedded_css = css, embedded_fonts = fonts },
            hasCacheFile = function() return has_cache end,
            invalidateCacheFile = function() counts.invalidated = counts.invalidated + 1 end,
        }
        -- 2026-12-11: one of ours by the plugin's detection (_our_book)
        local q = { _is_quran_book = true, _our_book = true, settings = fakeSettings(), path = PLUGIN_DIR }
        q.ui = { document = d, doc_settings = fakeSettings({ quran_style_guard = flag }),
                 doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" },
                 reloadDocument = function() counts.reloaded = counts.reloaded + 1 end }
        return q, counts
    end
    -- the guard reopens a book by itself once per session; each case
    -- below starts a fresh session
    local function newSession() package.loaded["quran_setup_reopened"] = nil end
    do
        local q = reader(1, 1, { state = "fixed", notice = true })
        QS.onReaderReady(q); runTicks()
        eq(#shown, 1, "guard-ready: the notice is shown")
        eq(shown[1].text:find("style and fonts: on (your default: off)", 1, true) ~= nil, true,
            "guard-ready: it says what was done")
        eq(shown[1].text:find("\226\128\148", 1, true), nil, "guard-ready: no em dash in the notice")
        eq(q.ui.doc_settings._d.quran_style_guard.notice, nil, "guard-ready: the notice is shown once")
        eq(q.ui.doc_settings._d.quran_style_guard.state, "fixed", "guard-ready: the mark stays")
        QS.onReaderReady(q); runTicks()
        eq(#shown, 1, "guard-ready: the next opening is silent")
        local q2 = reader(0, 0, { state = "fixed", notice = true })
        QS.onReaderReady(q2); runTicks()
        eq(#shown, 1, "guard-ready: no notice when the style is not on after all")
        eq(q2.ui.doc_settings._d.quran_style_guard.notice, nil, "guard-ready: and the owed notice is dropped")
        -- the early look said "ours" but the plugin's detection says no:
        -- the reader is still told what was changed
        local q3 = reader(1, 1, { state = "fixed", notice = true })
        q3._is_quran_book, q3._our_book = false, false
        eq(QS.onReaderReady(q3), nil, "guard-ready: an owed notice does not reopen anything")
        runTicks()
        eq(#shown, 2, "guard-ready: an owed notice is shown even for a book the detection does not claim")
    end
    do
        shown = {}
        local q, c = reader(1, 1, nil)
        eq(QS.onReaderReady(q), nil, "guard-ready: a book that is fine reports nothing to wait for")
        runTicks()
        eq(q.ui.doc_settings._d.quran_style_guard.state, "ok",
            "guard-ready: a book met with its style on is remembered")
        eq(#shown + c.reloaded, 0, "guard-ready: and nothing is shown or reopened")
    end
    do
        newSession()
        local q, c = reader(0, 0, nil, true)
        eq(QS.onReaderReady(q), "reopening",
            "guard-late: the plugin is told that this opening is about to be replaced")
        eq(q.ui.document.configurable.embedded_css, 1, "guard-late: style switched on")
        eq(q.ui.document.configurable.embedded_fonts, 1, "guard-late: fonts switched on")
        eq(q.ui.doc_settings._d.copt_embedded_css, 1, "guard-late: saved in the book's settings")
        eq(q.ui.doc_settings._d.copt_embedded_fonts, 1, "guard-late: fonts saved too")
        eq(q.ui.doc_settings._d.quran_style_guard.notice, true, "guard-late: a notice is owed after the reopen")
        eq(c.invalidated, 1, "guard-late: the cache built with the style off is dropped")
        eq(c.reloaded, 0, "guard-late: the reopen waits for the next tick")
        runTicks()
        eq(c.reloaded, 1, "guard-late: the book is opened again")
        -- the settings file could not be written, so the reopened book
        -- looks unseen again: no second reopen in the same session
        local q2, c2 = reader(0, 0, nil, true)
        eq(QS.onReaderReady(q2), nil, "guard-late: a second automatic reopen of the same book is refused")
        runTicks()
        eq(c2.reloaded, 0, "guard-late: so a book whose settings cannot be saved cannot loop")
        eq(q2.ui.doc_settings._d.copt_embedded_css, 1,
            "guard-late: the switch is still saved for the next opening")
        eq(QS.switchOn(q2), "reopening", "guard-late: the reader's own tap in the Setup menu may still reopen")
        runTicks()
        eq(c2.reloaded, 1, "guard-late: and does")
    end
    do
        newSession()
        local q, c = reader(1, 0, nil, false)
        QS.onReaderReady(q); runTicks()
        eq(c.invalidated, 0, "guard-late: no cache file, nothing to drop")
        eq(c.reloaded, 1, "guard-late: fonts off alone is fixed and reopened too")
    end
    do
        newSession()
        local q, c = reader(0, 0, nil, true)
        QS.onReaderReady(q)
        q.ui.document = { file = "/books/other.epub" }   -- the reader moved on
        runTicks()
        eq(c.reloaded, 0, "guard-late: another book open by then is not reopened")
    end
    do
        newSession()
        local q, c = reader(0, 0, nil, true)
        q.ui.reloadDocument = nil       -- a KOReader that cannot reopen a book
        eq(QS.onReaderReady(q), nil, "guard-late: without a way to reopen, the opening goes on as usual")
        eq(q.ui.doc_settings._d.copt_embedded_css, 1, "guard-late: the switch is saved for the next opening")
        eq(c.invalidated, 0, "guard-late: and the cache is left for KOReader to sort out")
    end
    do
        newSession()
        local q, c = reader(0, 0, nil, true)
        q.settings = fakeSettings({ style_guard = false })
        eq(QS.onReaderReady(q), nil, "guard-late: the guard's switch off reports nothing")
        runTicks()
        eq(q.ui.document.configurable.embedded_css, 0, "guard-late: the guard's switch off changes nothing")
        eq(q.ui.doc_settings._d.quran_style_guard, nil, "guard-late: and leaves no mark")
        eq(c.reloaded, 0, "guard-late: and reopens nothing")
    end
    do
        newSession()
        local q, c = reader(0, 0, nil, true)
        q._is_quran_book, q._our_book = false, false
        QS.onReaderReady(q); runTicks()
        eq(q.ui.document.configurable.embedded_css, 0, "guard-late: another book is never touched")
        eq(q.ui.doc_settings._d.quran_style_guard, nil, "guard-late: nor marked")
        eq(c.reloaded, 0, "guard-late: nor reopened")
        eq(QS.styleState(q), "none", "setup: no Quran book open reads as none")
    end
    do
        -- a book the plugin detects only because its metadata mentions
        -- the Quran: somebody else's book, its settings stay its reader's
        newSession()
        local q, c = reader(0, 0, nil, true)
        q.ui.doc_props = { keywords = "Quranic studies", description = "An introduction" }
        q._our_book = false
        QS.onReaderReady(q); runTicks()
        eq(q.ui.document.configurable.embedded_css, 0, "guard-late: a book about the Quran is not switched on")
        eq(q.ui.doc_settings._d.quran_style_guard, nil, "guard-late: and gets no mark")
        eq(c.reloaded, 0, "guard-late: and is not reopened")
        eq(QS.styleState(q), "off", "setup: the Setup row still offers the switch for it")
        -- a book known by its juz entries alone (our first release, v0.1.0,
        -- had no subject; since 2026-12-11 such a book is not ours: two
        -- books, 17 downloads in all)
        local q2, c2 = reader(0, 0, nil, true)
        q2.ui.doc_props = {}
        q2._our_book = false
        eq(QS.onReaderReady(q2), nil, "guard-late: a book known by its juz entries alone is not ours any more")
        runTicks()
        eq(c2.reloaded == 0 and q2.ui.doc_settings._d.quran_style_guard == nil, true,
            "guard-late: and is left as its reader has it (not reopened, no mark)")
        local q3 = reader(0, 0, nil, true)
        q3.ui.doc_props = nil
        q3._our_book = nil
        newSession()
        eq(pcall(QS.onReaderReady, q3), true, "guard-late: missing metadata does not raise")
    end
    newSession()
    eq(QS.styleState(reader(1, 1)), "on", "setup: both on reads as on")
    eq(QS.styleState(reader(1, 0)), "off", "setup: fonts off reads as off")
    eq(QS.styleState({}), "none", "setup: no reader at all reads as none")
    eq(QS.switchOn({}), false, "setup: switching on without a book does nothing")

    -- the font weight, once the book is ready (a book the early look
    -- could not recognise, such as our older books without a subject)
    do  -- (a block of its own: the main chunk is near Lua's limit of locals)
    local function weightReader(weight, saved, flag)
        local q, c = reader(1, 1, flag)
        q.ui.document.configurable.font_base_weight = weight
        if saved ~= nil then q.ui.doc_settings._d.copt_font_base_weight = saved end
        local events = {}
        q.ui.handleEvent = function(_, ev)
            events[#events + 1] = ev
            if ev.handler == "onSetFontBaseWeight" then
                q.ui.document.configurable.font_base_weight = ev.args[1]
            end
        end
        return q, c, events
    end
    do
        shown = {}
        newSession()
        local q, c, events = weightReader(-0.5)
        eq(QS.weightState(q), -0.5, "setup: the open book's weight is read")
        eq(QS.onReaderReady(q), nil, "guard-weight-late: an inherited weight does not reopen the book")
        eq(c.reloaded, 0, "guard-weight-late: nothing is reopened")
        eq(q.ui.doc_settings._d.copt_font_base_weight, 0, "guard-weight-late: 0 is saved in the book's settings")
        eq(q.ui.doc_settings._d.quran_style_guard.state, "fixed", "guard-weight-late: the book is marked as fixed")
        eq(q.ui.doc_settings._d.quran_style_guard.weight, -0.5, "guard-weight-late: the mark keeps the old weight")
        eq(q.ui.doc_settings._d.quran_style_guard.notice, nil, "guard-weight-late: no notice is owed (it is given now)")
        eq(#events, 0, "guard-weight-late: the change waits for the book's start-up to end")
        runTicks()
        eq(#events, 1, "guard-weight-late: then KOReader's own event is sent once")
        eq(events[1].handler, "onSetFontBaseWeight", "guard-weight-late: the font weight event")
        eq(events[1].args[1], 0, "guard-weight-late: with the weight 0")
        eq(QS.weightState(q), 0, "guard-weight-late: the book then has the weight 0")
        eq(#shown, 1, "guard-weight-late: the reader is told")
        eq(shown[1].text:find("font weight: 0 (your default: -0.5)", 1, true) ~= nil, true,
            "guard-weight-late: the notice names the weight the book would have taken")
        eq(shown[1].text:find("style and fonts", 1, true), nil,
            "guard-weight-late: and says nothing about the style")
        eq(shown[1].text:find("\226\128\148", 1, true), nil, "guard-weight-late: no em dash in the notice")
        QS.onReaderReady(q); runTicks()
        eq(#events, 1, "guard-weight-late: the next opening changes nothing")
        eq(#shown, 1, "guard-weight-late: and says nothing")
    end
    do
        -- a weight saved in the book is the book's own
        shown = {}
        local q2, _c2, ev2 = weightReader(-0.5, -0.5)
        eq(QS.onReaderReady(q2), nil, "guard-weight-late: a saved weight reports nothing")
        runTicks()
        eq(#ev2, 0, "guard-weight-late: a weight saved in the book is never changed")
        eq(q2.ui.doc_settings._d.quran_style_guard.state, "ok", "guard-weight-late: the book is remembered as met")
        eq(#shown, 0, "guard-weight-late: and nothing is said")
    end
    do
        -- the guard's switch off
        local q3, _c3, ev3 = weightReader(1)
        q3.settings = fakeSettings({ style_guard = false })
        QS.onReaderReady(q3); runTicks()
        eq(#ev3, 0, "guard-weight-late: the guard's switch off leaves an inherited weight")
    end
    do
        -- another book left meanwhile
        newSession()
        local q4, _c4, ev4 = weightReader(1)
        QS.onReaderReady(q4)
        q4.ui.document = { file = "/books/other.epub", configurable = {} }
        runTicks()
        eq(#ev4, 0, "guard-weight-late: another book open by then is not changed")
    end
    do
        -- a notice owed from before loading: weight alone, and both
        shown = {}
        local q5 = weightReader(0, 0, { state = "fixed", notice = true, weight = 1 })
        QS.onReaderReady(q5); runTicks()
        eq(#shown, 1, "guard-weight-ready: a weight fixed before loading is told")
        eq(shown[1].text:find("font weight: 0 (your default: +1)", 1, true) ~= nil, true,
            "guard-weight-ready: with the weight")
        eq(shown[1].text:find("style and fonts", 1, true), nil, "guard-weight-ready: the style is not claimed")
        shown = {}
        local q6 = weightReader(0, 0, { state = "fixed", notice = true, style = true, weight = 1 })
        QS.onReaderReady(q6); runTicks()
        eq(shown[1].text:find("style and fonts: on", 1, true) ~= nil
            and shown[1].text:find("font weight: 0 (your default: +1)", 1, true) ~= nil, true,
            "guard-weight-ready: both fixed: one notice says both")
        shown = {}
        local q7 = weightReader(1, 1, { state = "fixed", notice = true, weight = 1 })
        QS.onReaderReady(q7); runTicks()
        eq(#shown, 0, "guard-weight-ready: no notice when the weight is not 0 after all")
        eq(QS.weightState({}), nil, "setup: no reader at all has no weight")
        eq(QS.resetWeight({}), false, "setup: setting the weight without a book does nothing")
    end
    end
    -- style off AND an inherited weight, after loading: one reopen takes both
    do
        shown = {}
        newSession()
        local q, c = reader(0, 0, nil, true)
        q.ui.document.configurable.font_base_weight = -0.5
        eq(QS.onReaderReady(q), "reopening", "guard-weight-late: style off and an inherited weight reopen once")
        eq(q.ui.document.configurable.font_base_weight, 0, "guard-weight-late: the weight goes along")
        eq(q.ui.doc_settings._d.copt_font_base_weight, 0, "guard-weight-late: and is saved")
        eq(q.ui.doc_settings._d.quran_style_guard.weight, -0.5, "guard-weight-late: the mark names it for the notice")
        eq(q.ui.doc_settings._d.quran_style_guard.style, true, "guard-weight-late: and the style")
        runTicks()
        eq(c.reloaded, 1, "guard-weight-late: one reopen")
        -- the reader's own tap on the style row leaves the weight alone
        newSession()
        local q2 = reader(0, 0, { state = "ok" }, false)
        q2.ui.document.configurable.font_base_weight = 1
        QS.switchOn(q2); runTicks()
        eq(q2.ui.document.configurable.font_base_weight, 1, "setup: the style row's tap leaves the weight alone")
    end

    -- the Setup menu
    do
        shown = {}
        local q, c = reader(0, 0, { state = "fixed" }, false)
        q.ui.gestures = { settings = { data = { gesture_reader = {}, gesture_fm = {} },
                                       flush = function() end } }
        local item = QS.menuItem(q)
        eq(item.text, "Setup", "setup-menu: the row is called Setup")
        eq(#item.sub_item_table, 12, "setup-menu: twelve rows")
        local style, weight, auto, ges = item.sub_item_table[1], item.sub_item_table[2],
            item.sub_item_table[9], item.sub_item_table[12]
        do
            -- 2026-11-20: the margins row, with stand-ins for KOReader's
            -- screen, font faces and text widths (a Clara, Noto Sans, the
            -- label font at 14: space 7, digit 15) and for its page
            -- numbers in the margin. One local table: this chunk is near
            -- Lua's limit of locals.
            local T = { dev = package.loaded["device"], font = package.loaded["ui/font"],
                tw = package.loaded["ui/widget/textwidget"], events = {}, upd = 0, texts = {} }
            T.scale = function(m) return math.ceil(m * 1072 / 600) end
            package.loaded["device"] = { screen = { scaleBySize = function(_, m) return T.scale(m) end } }
            package.loaded["ui/font"] = { getFace = function(_, _name, size)
                return { size = size, ftsize = { getHeightAndAscender = function() return T.scale(size) * 1.362, T.scale(size) end } }
            end }
            package.loaded["ui/widget/textwidget"] = { new = function(_, o)
                return { getWidth = function() return o.text == " " and 7 or 15 end, free = function() end }
            end }
            T.row = item.sub_item_table[3]
            T.cfg = q.ui.document.configurable
            T.orig = { 10, 10 }    -- KOReader's table of defaults, shared by books
            T.cfg.t_page_margin, T.cfg.b_page_margin, T.cfg.h_page_margins = 15, 15, T.orig
            T.keep_he = q.ui.handleEvent
            q.ui.handleEvent = function(_, ev) T.events[#T.events + 1] = ev end
            T.um = { updateItems = function() T.upd = T.upd + 1 end }
            T.say = function() T.texts[#T.texts + 1] = T.row.text_func(); return T.texts[#T.texts] end
            T.A = " \226\134\146 "   -- the arrow to what a tap sets
            eq(T.say(), "Margins: top 15, sides 10",
                "setup-margins: bar and page numbers off: the margins, nothing to tap for")
            T.n = #shown
            T.row.callback(T.um)
            eq(#shown == T.n + 1 and #T.events == 0, true, "setup-margins: a tap with nothing to do only says so")
            eq(shown[#shown].text,
                "The top bar is off.\nThe page numbers in the margin are off.\nNothing to do.",
                "setup-margins: and says why")
            q.settings._d.show_header_overlay = true
            eq(T.say(), "Margins: top 15" .. T.A .. "28, sides 10",
                "setup-margins: the bar on: a top margin too small for it is shown with what a tap does")
            q.ui.pagemap = { has_pagemap = true, show_page_labels = true, label_font_size = 14 }
            eq(T.say(), "Margins: top 15" .. T.A .. "28, sides 10" .. T.A .. "16",
                "setup-margins: page numbers shown too: top and sides")
            T.row.callback(T.um)
            eq(#T.events, 4, "setup-margins: a tap sends four events")
            eq(T.events[1].handler .. "," .. T.events[2].handler .. "," .. T.events[3].handler .. "," .. T.events[4].handler,
                "onBatchedUpdate,onSetPageHorizMargins,onSetPageTopAndBottomMargin,onBatchedUpdateDone",
                "setup-margins: both margins inside one batch, so KOReader lays the book out once")
            eq(T.events[2].args[1][1] == 16 and T.events[2].args[1][2] == 16, true, "setup-margins: sides 16 and 16")
            eq(T.events[3].args[1][1] == 28 and T.events[3].args[1][2] == 15, true,
                "setup-margins: top 28 with the bottom as it was (KOReader switches Sync T/B off when they differ)")
            eq(T.cfg.t_page_margin, 28, "setup-margins: the top goes into the book's options, so it is saved")
            eq(SG.same(T.cfg.h_page_margins, { 16, 16 }), true, "setup-margins: and the sides")
            eq(T.cfg.h_page_margins ~= T.orig and T.orig[1] == 10 and T.orig[2] == 10, true,
                "setup-margins: as a table of its own: KOReader's defaults are not changed")
            eq(T.upd, 1, "setup-margins: the row is drawn anew")
            eq(T.say(), "Margins: top 28, sides 16", "setup-margins: then it reads top 28, sides 16")
            T.n = #shown
            T.row.callback(T.um)
            eq(#T.events == 4 and #shown == T.n + 1, true, "setup-margins: a tap on margins that hold both sends nothing")
            eq(shown[#shown].text, "The top margin holds the top bar.\nThe side margins hold the page numbers.\nNothing to do.",
                "setup-margins: and says that they hold both, one sentence on a line")
            T.cfg.h_page_margins = { 10, 20 }
            eq(T.say(), "Margins: top 28, left 10" .. T.A .. "16, right 20",
                "setup-margins: sides only, a larger side kept")
            T.row.callback(T.um)
            eq(#T.events == 5 and T.events[5].handler == "onSetPageHorizMargins"
                and T.events[5].args[1][1] == 16 and T.events[5].args[1][2] == 20, true,
                "setup-margins: sides only: one event, no batch")
            T.cfg.t_page_margin = 15
            eq(T.say(), "Margins: top 15" .. T.A .. "28, left 16, right 20", "setup-margins: top only")
            T.row.callback(T.um)
            eq(#T.events == 6 and T.events[6].handler == "onSetPageTopAndBottomMargin", true,
                "setup-margins: top only: one event, no batch")
            T.cfg.t_page_margin, T.cfg.h_page_margins = 28, { 10, 12 }
            eq(T.say(), "Margins: top 28, sides 10, 12" .. T.A .. "16",
                "setup-margins: two small sides of their own become one pair")
            T.cfg.t_page_margin, T.cfg.h_page_margins = 15, { 10, 20 }
            T.long = T.say()
            eq(T.long, "Margins: top 15" .. T.A .. "28, left 10" .. T.A .. "16, right 20",
                "setup-margins: top and one side of an unequal pair")
            -- a row of KOReader's menu is one line: 986 dots on a 1072 dot
            -- screen, measured in the app, about 53 letters; the spec's
            -- longer wording was cut off there
            eq(select(2, T.long:gsub("[^\128-\191]", "")) <= 48, true,
                "setup-margins: the longest row is short enough for one menu line")
            T.cfg.h_page_margins = { 16, 20 }
            q.ui.pagemap.label_font_size = 8
            package.loaded["ui/widget/textwidget"] = { new = function(_, o)
                return { getWidth = function() return o.text == " " and 4 or 9 end, free = function() end }
            end }
            T.cfg.h_page_margins = { 10, 10 }
            T.cfg.t_page_margin = 28
            eq(T.say(), "Margins: top 28, sides 10",
                "setup-margins: small page numbers fit the stock sides")
            q.settings._d.header_font_size = 20
            eq(T.say(), "Margins: top 28" .. T.A .. "38, sides 10",
                "setup-margins: a larger bar needs more: font size 20, top 38")
            q.settings._d.header_font_size = nil
            T.cfg.t_page_margin, T.cfg.h_page_margins = 40, { 20, 20 }
            eq(T.say(), "Margins: top 40, sides 20", "setup-margins: larger margins are the reader's")
            eq(QS.setMargins(q, nil, nil), false, "setup-margins: and nothing is lowered or set")
            q.ui.pagemap.has_pagemap = false
            eq(QS.marginState(q).fit_side, nil, "setup-margins: a book without page numbers needs no side room")
            -- the question when the bar is switched on or grows
            T.cfg.t_page_margin, T.cfg.h_page_margins = 15, { 10, 10 }
            T.n = #shown
            eq(QS.askTopMargin(q), true, "bar-question: bar on, top margin 15: the reader is asked")
            T.box = shown[#shown]
            eq(#shown == T.n + 1 and T.box.text, "The top bar needs more room.\nTop margin: 15 \226\134\146 28?\nKOReader lays the book out again.",
                "bar-question: three short sentences, one on a line, with both numbers")
            eq(T.box.ok_text .. "|" .. T.box.cancel_text, "Set 28|Leave it", "bar-question: the two buttons")
            eq(T.box.cancel_callback, nil, "bar-question: \"Leave it\" does nothing")
            eq(#T.events, 6, "bar-question: nothing is set before the answer")
            T.box.ok_callback()
            eq(#T.events == 7 and T.events[7].handler == "onSetPageTopAndBottomMargin"
                and T.events[7].args[1][1] == 28, true, "bar-question: \"Set 28\" sets it, one event")
            eq(T.cfg.t_page_margin, 28, "bar-question: into the book's options, so it is saved")
            T.n = #shown
            eq(QS.askTopMargin(q), false, "bar-question: a margin that holds the bar asks nothing")
            q.settings._d.header_font_size = 20
            eq(QS.askTopMargin(q), true, "bar-question: a font size that no longer fits asks")
            eq(shown[#shown].text:find("Top margin: 28 \226\134\146 38?", 1, true) ~= nil, true,
                "bar-question: with the margin the new size needs")
            q.settings._d.header_font_size = 8
            eq(QS.askTopMargin(q), false, "bar-question: a size that fits asks nothing")
            q.settings._d.header_font_size = nil
            T.cfg.t_page_margin = 15
            q.settings._d.style_guard = false
            eq(QS.askTopMargin(q), false, "bar-question: the guard's switch off asks nothing")
            q.settings._d.style_guard = nil
            q.settings._d.show_header_overlay = nil
            eq(QS.askTopMargin(q), false, "bar-question: the bar off asks nothing")
            q.settings._d.show_header_overlay = true
            eq(QS.askTopMargin(q), true, "bar-question: asked again")
            T.box = shown[#shown]
            T.doc = q.ui.document
            q.ui.document = { file = "/books/other.epub", configurable = {} }
            T.box.ok_callback()
            eq(#T.events, 7, "bar-question: an answer after the reader left that book sets nothing")
            q.ui.document = T.doc
            q._is_quran_book = false
            eq(T.say(), "Margins (open a Quran book)", "setup-margins: outside a Quran book it says why")
            eq(T.row.enabled_func(), false, "setup-margins: and is greyed out")
            eq(QS.askTopMargin(q), false, "bar-question: outside a Quran book nothing is asked")
            q._is_quran_book = true
            eq(T.row.enabled_func(), true, "setup-margins: live in a Quran book")
            T.dash = false
            for _i, t in ipairs(T.texts) do if t:find("\226\128\148", 1, true) then T.dash = true end end
            for _i, w in ipairs(shown) do
                if type(w.text) == "string" and w.text:find("\226\128\148", 1, true) then T.dash = true end
            end
            eq(T.dash, false, "setup-margins: no em dash in the row, the notices or the question")
            eq(T.row.help_text:find("\226\128\148", 1, true), nil, "setup-margins: nor in its help")
            q.ui.handleEvent = T.keep_he
            q.ui.pagemap = nil
            q.settings._d.show_header_overlay = nil
            package.loaded["device"], package.loaded["ui/font"] = T.dev, T.font
            package.loaded["ui/widget/textwidget"] = T.tw
        end
        do
            -- the switch of the note popup's fonts
            local pf = item.sub_item_table[10]
            eq(pf.checked_func(), true, "setup-menu: the popup fonts are on by default")
            pf.callback()
            eq(q.settings._d.popup_script_fonts, false, "setup-menu: unticking saves the popup fonts off")
            eq(pf.checked_func(), false, "setup-menu: and shows unticked")
            pf.callback()
            eq(pf.checked_func(), true, "setup-menu: ticking brings them back")
            eq(pf.text:find("\226\128\148", 1, true), nil, "setup-menu: no em dash in the row")
        end
        do
            -- 2026-11-21: the switch of the note popups in Quran books, and
            -- what KOReader's link function is told. A tap or a swipe on a
            -- link hands it false or true (KOReader's reader-wide switch),
            -- every other jump nil.
            local np = item.sub_item_table[11]
            eq(np.text, "Notes in a popup in Quran books", "note-popup: its row in the Setup menu")
            eq(np.checked_func(), true, "note-popup: on by default")
            eq(QS.notePopup(q, false), true, "note-popup: a tap with KOReader's switch off may open the popup")
            eq(QS.notePopup(q, true), true, "note-popup: with KOReader's switch on nothing changes")
            eq(QS.notePopup(q, nil), nil, "note-popup: a jump that is no tap never gets a popup")
            np.callback()
            eq(q.settings._d.note_popups, false, "note-popup: unticking saves it off")
            eq(np.checked_func(), false, "note-popup: and shows unticked")
            eq(QS.notePopup(q, false), false, "note-popup: off: KOReader's switch decides alone")
            eq(QS.notePopup(q, true), true, "note-popup: off: KOReader's own yes stays a yes")
            eq(QS.notePopup(q, nil), nil, "note-popup: off: a jump stays a jump")
            np.callback()
            eq(np.checked_func(), true, "note-popup: ticking brings it back")
            eq(QS.notePopup({}, false), true, "note-popup: without a settings file it is on")
            eq(np.text:find("\226\128\148", 1, true) == nil and np.help_text:find("\226\128\148", 1, true) == nil,
                true, "note-popup: no em dash in the row or its help")
            eq(#np.text <= 53, true, "note-popup: the row's text keeps its line")
            eq(np.separator, true, "note-popup: the line under the popup rows stands under this one")
            eq(item.sub_item_table[10].separator, nil, "note-popup: and no longer under the fonts row")
        end
        -- the weight row
        eq(weight.text_func(), "Font weight: 0", "setup-menu: a book at 0 says so")
        local before = #shown
        weight.callback({})
        eq(#shown, before + 1, "setup-menu: a tap on a book at 0 only says so")
        eq(shown[#shown].text, "The font weight is 0.\nNothing to do.", "setup-menu: in two sentences, one on a line")
        shown = {}
        q.ui.document.configurable.font_base_weight = -0.5
        local wevents = {}
        q.ui.handleEvent = function(_, ev)
            wevents[#wevents + 1] = ev
            q.ui.document.configurable.font_base_weight = ev.args[1]
        end
        eq(weight.text_func(), "Font weight: -0.5 (tap to set 0)",
            "setup-menu: another weight is shown with what a tap does")
        local updated = 0
        weight.callback({ updateItems = function() updated = updated + 1 end })
        eq(#wevents, 1, "setup-menu: a tap sends KOReader's font weight event at once")
        eq(wevents[1].args[1], 0, "setup-menu: with the weight 0")
        eq(q.ui.doc_settings._d.copt_font_base_weight, 0, "setup-menu: and saves it in the book's settings")
        eq(updated, 1, "setup-menu: the row is drawn anew")
        eq(weight.text_func(), "Font weight: 0", "setup-menu: then it reads 0")
        eq(#shown, 0, "setup-menu: the reader's own tap needs no notice")
        eq(q.ui.doc_settings._d.quran_style_guard.state, "fixed", "setup-menu: the book's mark is left as it was")
        eq(weight.enabled_func(), true, "setup-menu: the weight row is live in a Quran book")
        eq(style.text_func(), "Embedded style and fonts: off (tap to switch on)",
            "setup-menu: an off book says so")
        eq(style.enabled_func(), true, "setup-menu: the row is live in a Quran book")
        local closed = 0
        style.callback({ closeMenu = function() closed = closed + 1 end })
        runTicks()
        eq(closed, 1, "setup-menu: switching on closes the menu first")
        eq(c.reloaded, 1, "setup-menu: a tap on an off book switches on and reopens")
        eq(style.text_func(), "Embedded style and fonts: on", "setup-menu: then it reads on")
        style.callback({})
        eq(#shown, 1, "setup-menu: a tap on an on book only says so")
        eq(shown[1].text, "Embedded style and fonts are on.\nNothing to do.", "setup-menu: in two sentences, one on a line")
        eq(c.reloaded, 1, "setup-menu: and reopens nothing")
        q._is_quran_book = false
        eq(weight.enabled_func(), false, "setup-menu: the weight row is greyed out outside a Quran book")
        eq(weight.text_func(), "Font weight (open a Quran book)", "setup-menu: and says why")
        eq(style.enabled_func(), false, "setup-menu: greyed out outside a Quran book")
        eq(style.text_func(), "Embedded style and fonts (open a Quran book)",
            "setup-menu: and says why")
        eq(auto.checked_func(), true, "setup-menu: the guard is on by default")
        auto.callback()
        eq(q.settings._d.style_guard, false, "setup-menu: unticking saves the guard off")
        eq(auto.checked_func(), false, "setup-menu: and shows unticked")
        auto.callback()
        eq(auto.checked_func(), true, "setup-menu: ticking brings it back")
        eq(ges.text_func(), "Gestures: none set", "setup-menu: no gesture yet")
        q.ui.gestures.settings.data.gesture_reader.tap_right_bottom_corner = { quran_quick_panel = true }
        q.ui.gestures.settings.data.gesture_fm.short_diagonal_swipe = { quran_browser = true }
        eq(ges.text_func(), "Gestures: 2 set", "setup-menu: counts the actions that have a gesture")
    end
    do
        -- 2026-11-20: the notice owed for margins set before loading
        shown = {}
        local q = reader(1, 1, { state = "fixed", notice = true, top = 15, top_to = 28 })
        q.ui.document.configurable.t_page_margin = 28
        QS.onReaderReady(q); runTicks()
        eq(#shown, 1, "guard-top-ready: a margin set before loading is told")
        eq(shown[1] and shown[1].text:find("top margin: 28, for the top bar", 1, true) ~= nil, true,
            "guard-top-ready: with the margin it got")
        eq(shown[1] and shown[1].text:find("style and fonts", 1, true), nil,
            "guard-top-ready: the style is not claimed")
        eq(shown[1] and shown[1].text:find("\226\128\148", 1, true), nil, "guard-top-ready: no em dash")
        shown = {}
        local q2 = reader(1, 1, { state = "fixed", notice = true, top = 15, top_to = 28 })
        q2.ui.document.configurable.t_page_margin = 20
        QS.onReaderReady(q2); runTicks()
        eq(#shown, 0, "guard-top-ready: no notice when the margin is not the one set")
        shown = {}
        local q3 = reader(1, 1, { state = "fixed", notice = true, sides = { 10, 10 }, sides_to = { 16, 16 } })
        q3.ui.document.configurable.h_page_margins = { 16, 16 }
        QS.onReaderReady(q3); runTicks()
        eq(#shown, 1, "guard-side-ready: side margins set before loading are told")
        eq(shown[1] and shown[1].text:find("side margins: 16, for the page numbers", 1, true) ~= nil, true,
            "guard-side-ready: with the sides it got")
        eq(shown[1] and shown[1].text:find("top bar", 1, true), nil, "guard-side-ready: the top bar is not claimed")
        eq(shown[1] and shown[1].text:find("style and fonts", 1, true), nil, "guard-side-ready: nor the style")
        eq(shown[1] and shown[1].text:find("The plugin does this once per book.", 1, true) ~= nil, true,
            "guard-side-ready: and that the plugin does this once per book")
        shown = {}
        local q4 = reader(1, 1, { state = "fixed", notice = true, top = 15, top_to = 28,
            sides = { 10, 20 }, sides_to = { 16, 20 } })
        q4.ui.document.configurable.t_page_margin = 28
        q4.ui.document.configurable.h_page_margins = { 16, 20 }
        QS.onReaderReady(q4); runTicks()
        local text = shown[1] and shown[1].text or ""
        eq(text:find("top margin: 28, for the top bar", 1, true) ~= nil
            and text:find("side margins: 16 and 20, for the page numbers", 1, true) ~= nil, true,
            "guard-side-ready: top and sides in one notice, unequal sides named both")
        local _a, n_leaves = text:gsub("The plugin does this once per book", "")
        eq(n_leaves, 1, "guard-side-ready: the closing sentence once")
        eq(text:find("\226\128\148", 1, true), nil, "guard-side-ready: no em dash")
        shown = {}
        local q5 = reader(1, 1, { state = "fixed", notice = true, sides = { 10, 10 }, sides_to = { 16, 16 } })
        q5.ui.document.configurable.h_page_margins = { 12, 12 }
        QS.onReaderReady(q5); runTicks()
        eq(#shown, 0, "guard-side-ready: no notice when the sides are not the ones set")
    end
    -- 2026-11-21: the page turns once the book is ready, and the notice
    -- as a short list. A stand-in for KOReader's reader view: its switch,
    -- and KOReader's own event sets it.
    do
        local R = { keep_bd = package.loaded["ui/bidi"], B = "\226\128\162 ",
            -- the two closing lines, each a sentence on a line of its own
            END = "The plugin does this once per book.\nChange anything in Quran menu > Setup.",
            -- under the page turns' line: where the next page is
            HINT = "\n   (next page: tap left or swipe right)" }
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return R.mirrored == true end }
        R.mk = function(css, fonts, flag, inverse, saved)
            local q, c = reader(css, fonts, flag, false)
            q.ui.view = { inverse_reading_order = inverse }
            if saved ~= nil then q.ui.doc_settings._d.inverse_reading_order = saved end
            local events = {}
            q.ui.handleEvent = function(_, ev)
                events[#events + 1] = ev
                if ev.handler == "onToggleReadingOrder" then q.ui.view.inverse_reading_order = ev.args[1] end
                if ev.handler == "onSetFontBaseWeight" then q.ui.document.configurable.font_base_weight = ev.args[1] end
            end
            return q, c, events
        end
        -- the notice owed from before loading
        shown = {}
        local q, c, ev = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, true)
        QS.onReaderReady(q); runTicks()
        eq(#shown, 1, "guard-turns-ready: page turns set before loading are told")
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
            .. "page turns: right to left" .. R.HINT .. "\n\n" .. R.END,
            "notice: one thing done: the same form, with one line")
        eq(#ev, 0, "guard-turns-ready: and nothing is sent")
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, false)
        QS.onReaderReady(q); runTicks()
        eq(#shown, 0, "guard-turns-ready: no notice when the pages turn left to right after all")
        -- all five lines
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, style = true, weight = -0.5, top = 15, top_to = 28,
            sides = { 10, 10 }, sides_to = { 16, 16 }, turns = true }, true)
        R.cf = q.ui.document.configurable
        R.cf.font_base_weight, R.cf.t_page_margin, R.cf.h_page_margins = 0, 28, { 16, 16 }
        QS.onReaderReady(q); runTicks()
        R.all = "The Quran plugin set this book up:\n\n"
            .. R.B .. "style and fonts: on (your default: off)\n"
            .. R.B .. "font weight: 0 (your default: -0.5)\n"
            .. R.B .. "top margin: 28, for the top bar\n"
            .. R.B .. "side margins: 16, for the page numbers\n"
            .. R.B .. "page turns: right to left" .. R.HINT .. "\n\n" .. R.END
        eq(shown[1] and shown[1].text, R.all, "notice: all five lines, in this order, and the closing line")
        eq(R.all:find("\226\128\148", 1, true), nil, "notice: no em dash")
        R.lines, R.bullets = 0, 0
        for line in shown[1].text:gmatch("[^\n]+") do
            R.lines = R.lines + 1
            if line:sub(1, 4) == R.B then R.bullets = R.bullets + 1 end
        end
        eq(R.lines == 9 and R.bullets == 5, true,
            "notice: nine lines: the heading, five with a bullet, the hint under the last, two closing ones")
        eq(shown[1].show_icon, false, "notice: shown without KOReader's icon")
        eq(shown[1].width, math.floor(require("device").screen:getWidth() * 0.85),
            "notice: in a box 85 in 100 of the screen wide")
        R.long = 0
        for line in shown[1].text:gmatch("[^\n]+") do
            if line:sub(1, 4) == R.B then
                local n = select(2, line:gsub("[^\128-\191]", ""))
                if n > R.long then R.long = n end
            end
        end
        eq(R.long, 41, "notice: the longest bullet line is the style's, 41 letters")
        -- no other line is longer than that one (it stands on one line of
        -- the screen; a longer one would wrap)
        R.over = 0
        for line in shown[1].text:gmatch("[^\n]+") do
            if select(2, line:gsub("[^\128-\191]", "")) > 41 then R.over = R.over + 1 end
        end
        eq(R.over, 0, "notice: no line is longer than the longest bullet line")
        eq(shown[1].text:find("swipe right) ", 1, true), nil, "notice: no sentence follows the hint on its line")
        -- the hint names a tap and a swipe (2026-12-03). The reader's own
        -- tap zones at the top and the bottom are not moved by the switch,
        -- so no tap is named for them; and a way of turning pages that the
        -- reader has switched off is not named either
        -- { tap zones, taps switched off, swipes switched off, the hint }
        R.grs = G_reader_settings
        for _i, case in ipairs({
                { "top_bottom", nil, nil, "(next page: swipe right)" },
                { "bottom_top", nil, nil, "(next page: swipe right)" },
                { "left_right", nil, nil, "(next page: tap left or swipe right)" },
                { "default", nil, nil, "(next page: tap left or swipe right)" },
                { nil, false, false, "(next page: tap left or swipe right)" },
                { nil, true, nil, "(next page: swipe right)" },
                { nil, nil, true, "(next page: tap left)" },
                { "top_bottom", nil, true, false },
                { nil, true, true, false } }) do
            R.read = {}
            G_reader_settings = { readSetting = function(_, k, default)
                if default ~= nil then R.read.default = true end
                if k == "page_turns_tap_zones" then return case[1] end
                if k == "page_turns_disable_tap" then return case[2] end
                if k == "page_turns_disable_swipe" then return case[3] end
            end }
            shown = {}
            q = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, true)
            QS.onReaderReady(q); runTicks()
            eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
                .. "page turns: right to left" .. (case[4] and ("\n   " .. case[4]) or "") .. "\n\n" .. R.END,
                "notice: tap zones " .. tostring(case[1]) .. ", taps off " .. tostring(case[2]) .. ", swipes off "
                    .. tostring(case[3]) .. ": " .. (case[4] or "no hint"))
            eq(R.read.default, nil, "notice: the reader's settings are read without a default (none is written)")
        end
        G_reader_settings = R.grs
        -- a device without a touch screen has neither taps nor swipes: no hint
        R.dev = package.loaded["device"]
        package.loaded["device"] = setmetatable({ isTouchDevice = function() return false end },
            { __index = type(R.dev) == "table" and R.dev or nil })
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, true)
        QS.onReaderReady(q); runTicks()
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
            .. "page turns: right to left\n\n" .. R.END, "notice: on a device without a touch screen no tap and no swipe is named")
        package.loaded["device"] = setmetatable({ isTouchDevice = function() return true end },
            { __index = type(R.dev) == "table" and R.dev or nil })
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, true)
        QS.onReaderReady(q); runTicks()
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
            .. "page turns: right to left" .. R.HINT .. "\n\n" .. R.END, "notice: on a touch device the hint is given")
        package.loaded["device"] = R.dev
        -- unequal sides, a heavier weight, the style alone
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, weight = 1, sides = { 10, 20 }, sides_to = { 16, 20 } }, true)
        R.cf = q.ui.document.configurable
        R.cf.font_base_weight, R.cf.h_page_margins = 0, { 16, 20 }
        QS.onReaderReady(q); runTicks()
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n"
            .. R.B .. "font weight: 0 (your default: +1)\n"
            .. R.B .. "side margins: 16 and 20, for the page numbers\n\n" .. R.END,
            "notice: unequal sides named both, only the lines that apply")
        shown = {}
        q = R.mk(1, 1, { state = "fixed", notice = true, style = true }, true)
        QS.onReaderReady(q); runTicks()
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
            .. "style and fonts: on (your default: off)\n\n" .. R.END, "notice: the style alone")
        -- a book the early look could not recognise: only the page turns
        shown = {}
        newSession()
        q, c, ev = R.mk(1, 1, nil, false)
        eq(QS.onReaderReady(q), nil, "guard-turns-late: page turns alone reopen nothing")
        R.flag = q.ui.doc_settings._d.quran_style_guard
        eq(R.flag.state == "fixed" and R.flag.turns == true, true, "guard-turns-late: the book is marked, with the page turns")
        eq(R.flag.notice, nil, "guard-turns-late: no notice is owed (it is given now)")
        eq(#ev, 0, "guard-turns-late: the event waits for the book's start-up to end")
        runTicks()
        eq(#ev == 1 and ev[1].handler == "onToggleReadingOrder" and ev[1].args[1] == true, true,
            "guard-turns-late: then KOReader's own event turns them right to left")
        eq(q.ui.view.inverse_reading_order, true, "guard-turns-late: the view has it")
        eq(c.reloaded, 0, "guard-turns-late: nothing is reopened")
        eq(#shown == 1 and shown[1].text, "The Quran plugin set this book up:\n\n" .. R.B
            .. "page turns: right to left" .. R.HINT .. "\n\n" .. R.END,
            "guard-turns-late: the reader is told, in the same form")
        eq(shown[1].show_icon == false and shown[1].width == math.floor(require("device").screen:getWidth() * 0.85), true,
            "guard-turns-late: in the same wide box without the icon")
        QS.onReaderReady(q); runTicks()
        eq(#ev == 1 and #shown == 1, true, "guard-turns-late: the next opening changes and says nothing")
        -- a switch saved in the book, a default that turns right to left
        shown = {}
        q, c, ev = R.mk(1, 1, nil, false, false)
        QS.onReaderReady(q); runTicks()
        eq(#ev + #shown, 0, "guard-turns-late: a switch saved in the book is never changed")
        eq(q.ui.doc_settings._d.quran_style_guard.state, "ok", "guard-turns-late: the book is remembered as met")
        q, c, ev = R.mk(1, 1, nil, true)
        QS.onReaderReady(q); runTicks()
        eq(#ev + #shown, 0, "guard-turns-late: pages that turn right to left already need nothing")
        q, c, ev = R.mk(1, 1, nil, false)
        q.ui.view = nil
        QS.onReaderReady(q); runTicks()
        eq(#ev + #shown, 0, "guard-turns-late: without a reader view nothing is changed")
        -- the weight and the page turns
        shown = {}
        newSession()
        q, c, ev = R.mk(1, 1, nil, false)
        q.ui.document.configurable.font_base_weight = -0.5
        QS.onReaderReady(q); runTicks()
        eq(#ev == 2 and ev[1].handler == "onSetFontBaseWeight" and ev[2].handler == "onToggleReadingOrder", true,
            "guard-turns-late: the weight plan sends the weight and the page turns")
        R.flag = q.ui.doc_settings._d.quran_style_guard
        eq(R.flag.turns == true and R.flag.weight == -0.5, true, "guard-turns-late: one mark names both")
        eq(shown[1] and shown[1].text, "The Quran plugin set this book up:\n\n"
            .. R.B .. "font weight: 0 (your default: -0.5)\n"
            .. R.B .. "page turns: right to left" .. R.HINT .. "\n\n" .. R.END,
            "guard-turns-late: one notice names both")
        eq(shown[1] and shown[1].show_icon == false and type(shown[1].width) == "number", true,
            "guard-turns-late: the weight's notice too is the wide box without the icon")
        -- a screen that cannot be read: KOReader's plain box
        shown = {}
        R.dev = package.loaded["device"]
        package.loaded["device"] = { screen = {} }
        q = R.mk(1, 1, { state = "fixed", notice = true, turns = true }, true)
        QS.onReaderReady(q); runTicks()
        eq(shown[1] and shown[1].show_icon == nil and shown[1].width == nil and shown[1].text ~= nil, true,
            "notice: without a readable screen, KOReader's plain box")
        package.loaded["device"] = R.dev
        -- style off: the fix takes them along, before the reopen
        shown = {}
        newSession()
        q, c, ev = R.mk(0, 0, nil, false)
        eq(QS.onReaderReady(q), "reopening", "guard-turns-late: style off: the book is opened again")
        eq(#ev == 1 and ev[1].handler == "onToggleReadingOrder" and ev[1].args[1] == true, true,
            "guard-turns-late: the page turns are set before the reopen, so the closing book saves them")
        eq(q.ui.doc_settings._d.quran_style_guard.turns, true,
            "guard-turns-late: the mark names them for the notice after the reopen")
        runTicks()
        eq(c.reloaded, 1, "guard-turns-late: one reopen")
        -- the guard off; the reader left meanwhile; a mirrored interface
        newSession()
        q, c, ev = R.mk(1, 1, nil, false)
        q.settings = fakeSettings({ style_guard = false })
        QS.onReaderReady(q); runTicks()
        eq(#ev, 0, "guard-turns-late: the guard's switch off leaves the page turns")
        q, c, ev = R.mk(1, 1, nil, false)
        QS.onReaderReady(q)
        q.ui.document = { file = "/books/other.epub", configurable = {} }
        runTicks()
        eq(#ev, 0, "guard-turns-late: another book open by then is not changed")
        R.mirrored = true
        shown = {}
        q, c, ev = R.mk(1, 1, nil, true)
        QS.onReaderReady(q); runTicks()
        eq(#ev == 1 and ev[1].args[1] == false and q.ui.view.inverse_reading_order == false, true,
            "guard-turns-late: in a mirrored interface the switch is set off")
        R.mirrored = false
        package.loaded["ui/bidi"] = R.keep_bd
    end
    -- 2026-12-02: the notes and the page numbers of the print. A book's
    -- notes stand in a part outside its reading order; KOReader counts
    -- that part's pages unless its switch "Hide non-linear fragments" is
    -- on (off in a fresh KOReader). A new Quran book that would take the
    -- switch off gets it on, before it is laid out. In an OPEN book the
    -- switch is changed by saving it and opening the book again, never by
    -- KOReader's own event (which leaves KOReader's page caches stale in
    -- its default mode of partial renderings); after loading that is done
    -- only where the book is opened again anyway. The Setup menu has a
    -- row for it and two rows for the page numbers of the print.
    -- One local table: the main chunk is near Lua's limit of locals.
    do
        local N = { bd = package.loaded["ui/bidi"], B = "\226\128\162 ",
            HEAD = "The Quran plugin set this book up:\n\n",
            END = "\n\nThe plugin does this once per book.\nChange anything in Quran menu > Setup.",
            HINT = "\n   (next page: tap left or swipe right)", LINE = "Hide non-linear fragments: on",
            bc = UIMg.broadcastEvent, casts = {} }
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return false end }
        UIMg.broadcastEvent = function(_, ev) N.casts[#N.casts + 1] = ev end
        eq(SG.NOTES, "hide_nonlinear_flows", "guard-notes: KOReader's per-book key (the reader's default has the same name)")
        eq(SG.PAGES, "pagemap_use_page_labels", "setup-pages: KOReader's per-book key for the print's page numbers")
        eq(SG.inheritedNotes(nil, false), true, "guard-notes: a new book under stock KOReader gets the switch on")
        eq(SG.inheritedNotes(nil, nil), true, "guard-notes: no default is the stock off")
        eq(SG.inheritedNotes(nil, "yes"), true, "guard-notes: a default that is not true counts as off")
        eq(SG.inheritedNotes(nil, true), nil, "guard-notes: a default that keeps the notes out needs nothing")
        eq(SG.inheritedNotes(false, false), nil, "guard-notes: a switch saved in the book is the book's own")
        eq(SG.inheritedNotes(true, false), nil, "guard-notes: an on saved in the book too")
        -- does a book have notes? Its package file says so
        eq(SG.nonLinear('<spine><itemref idref="c1"/><itemref idref="endnotes" linear="no"/></spine>'), true,
            "guard-notes: a part of the reading order marked linear=\"no\" is a book's notes")
        eq(SG.nonLinear("<spine><itemref linear = 'no' idref='n'/></spine>"), true,
            "guard-notes: single quotes and spaces around the equals sign")
        eq(SG.nonLinear('<spine><itemref idref="c1"/><itemref idref="c2" linear="yes"/></spine>'), false,
            "guard-notes: a reading order with every part inside it has none")
        eq(SG.nonLinear('<manifest><item id="x" linear="no"/></manifest><spine><itemref idref="x"/></spine>'), false,
            "guard-notes: only an entry of the reading order counts")
        eq(SG.nonLinear("<package/>"), false, "guard-notes: no reading order, no notes")
        eq(SG.nonLinear(nil), false, "guard-notes: no package text, no notes")
        -- before loading
        N.early = function(o)
            o.guard_on = (o.guard_on == nil) and true or o.guard_on
            o.default_turns = true
            -- 2026-12-03: a reader whose default shows the page numbers
            -- in the margin already, so that these cases are about the
            -- notes alone
            o.default_labels = true
            return SG.early(o)
        end
        eq(N.early({ default_notes = false }), "peek", "guard-notes-early: a book never opened: look inside the file")
        eq(N.early({}), "peek", "guard-notes-early: no default at all is the stock off")
        eq(N.early({ default_notes = false, ours = true }), "fix",
            "guard-notes-early: a Quran book that would count its notes is fixed")
        eq(N.early({ default_notes = false, ours = false }), "skip",
            "guard-notes-early: another book keeps the reader's switch")
        eq(N.early({ default_notes = false, saved_notes = false, ours = true }), "skip",
            "guard-notes-early: a switch saved in the book is left alone")
        eq(N.early({ default_notes = true, ours = true }), "skip",
            "guard-notes-early: a default that keeps the notes out needs nothing")
        eq(N.early({ default_notes = false, flag = { state = "ok" }, ours = true }), "skip",
            "guard-notes-early: a book seen before is the reader's")
        eq(N.early({ guard_on = false, default_notes = false, ours = true }), "skip",
            "guard-notes-early: the guard's switch off covers the notes")
        eq(N.early({ default_notes = false, paged = true, ours = true }), "skip",
            "guard-notes-early: a paged document is left alone")
        -- once the book is ready
        eq(SG.ready({ state = "fixed", notice = true, notes = true }, 1, 1, true, true), "notice",
            "guard-notes-ready: notes set before loading are told")
        -- the notice's parts
        N.p = { SG.noticeParts({ state = "fixed", notes = true }, true, true, true, true, true, true) }
        eq(N.p[1] == false and N.p[2] == nil and N.p[3] == nil and N.p[4] == nil and N.p[5] == false and N.p[6] == true,
            true, "guard-notes-notice: a notes-only fix names only the notes")
        N.p = { SG.noticeParts({ state = "fixed", notes = true }, true, true, true, true, true, false) }
        eq(N.p[6], false, "guard-notes-notice: a book without notes, or notes counted again, is not claimed")
        N.p = { SG.noticeParts({ state = "fixed", notice = true }, true, true, true, true, true, true) }
        eq(N.p[1] == true and N.p[6] == false, true, "guard-notes-notice: an old mark still means the style, and no notes")
        N.p = { SG.noticeParts({ state = "fixed", turns = true, notes = true }, true, true, true, true, true, true) }
        eq(N.p[1] == false and N.p[5] == true and N.p[6] == true, true, "guard-notes-notice: page turns and notes together")
        -- what a new book gets, and what setting a book up again changes
        N.stock = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 } })
        eq(N.stock.notes, true, "again-new: the notes outside the page count")
        N.now = function(notes)
            return { css = 1, fonts = 1, weight = 0, top = 15, sides = { 10, 10 }, inverse = true, notes = notes }
        end
        N.ch = SG.changes(N.now(false), N.stock)
        eq(N.ch and N.ch.notes == true and N.ch.layout == true and N.ch.turns == nil, true,
            "again-changes: notes inside the page count: taken out, with a layout")
        eq(SG.changes(N.now(true), N.stock), nil, "again-changes: notes outside already: nothing")
        eq(SG.changes(N.now(nil), N.stock), nil, "again-changes: a book without notes: nothing")

        -- before loading, with the book's settings. A book with notes: its
        -- package file lists a part outside its reading order
        N.OPF_NOTES = QURAN_OPF .. '<spine><itemref idref="c1"/><itemref idref="endnotes" linear="no"/></spine>'
        N.with_notes = function()
            package.loaded["ffi/archiver"] = fakeArchiver({
                { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", N.OPF_NOTES } })
        end
        N.without_notes = function()
            package.loaded["ffi/archiver"] = fakeArchiver({
                { "META-INF/container.xml", CONTAINER }, { "OEBPS/package.opf", QURAN_OPF } })
        end
        N.with_notes()
        defaults(nil, nil, nil, nil, false)   -- page turns fine already; notes: KOReader's stock off
        opens = 0
        N.d = load(fakeSettings())
        eq(opens, 1, "guard-notes-load: a new book is looked into once")
        eq(N.d.hide_nonlinear_flows, true, "guard-notes-load: a new Quran book with notes gets the switch on before loading")
        eq(type(N.d.quran_style_guard) == "table" and N.d.quran_style_guard.notes, true,
            "guard-notes-load: the mark names the notes")
        eq(N.d.quran_style_guard.notice, true, "guard-notes-load: a notice is owed")
        eq(N.d.quran_style_guard.style == nil and N.d.quran_style_guard.weight == nil
            and N.d.quran_style_guard.turns == nil and N.d.quran_style_guard.top == nil, true,
            "guard-notes-load: and claims nothing else")
        eq(N.d.inverse_reading_order == nil and N.d.copt_font_base_weight == nil, true,
            "guard-notes-load: no page turns and no weight is written for it")
        -- a book WITHOUT notes is not touched and not marked
        N.without_notes()
        opens = 0
        N.d = load(fakeSettings())
        eq(opens, 1, "guard-notes-load: a new book without notes is looked into once")
        eq(N.d.hide_nonlinear_flows, nil, "guard-notes-load: and gets no switch")
        eq(N.d.quran_style_guard, nil, "guard-notes-load: and no mark: nothing was done to it")
        eq(N.d.copt_embedded_css, nil, "guard-notes-load: nothing at all is written into its settings")
        -- a book known by its saved metadata (no look inside so far): its
        -- file is looked into for the notes
        N.with_notes()
        opens = 0
        N.d = load(fakeSettings({ doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(opens == 1 and N.d.hide_nonlinear_flows == true and N.d.quran_style_guard.notes == true, true,
            "guard-notes-load: a book known by its metadata is looked into once for its notes, and set")
        N.without_notes()
        opens = 0
        N.d = load(fakeSettings({ doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(opens == 1 and N.d.hide_nonlinear_flows == nil and N.d.quran_style_guard == nil, true,
            "guard-notes-load: the same without notes: looked into, left alone, not marked")
        package.loaded["ffi/archiver"] = fakeArchiver({}, "open")
        N.d = load(fakeSettings({ doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(N.d.hide_nonlinear_flows == nil and N.d.quran_style_guard == nil, true,
            "guard-notes-load: a file that cannot be read counts as a book without notes")
        N.with_notes()
        opens = 0
        N.d = load(fakeSettings({ hide_nonlinear_flows = false, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }))
        eq(N.d.hide_nonlinear_flows, false, "guard-notes-load: a switch saved in the book is never touched")
        eq(N.d.quran_style_guard == nil and opens == 0, true, "guard-notes-load: no mark, no look inside")
        defaults(nil, nil, nil, nil, true)
        opens = 0
        N.d = load(fakeSettings())
        eq(N.d.hide_nonlinear_flows == nil and N.d.quran_style_guard == nil and opens == 0, true,
            "guard-notes-load: a default that keeps the notes out is inherited as it is, with no look inside")
        defaults(nil, nil, nil, nil, "yes")
        eq(load(fakeSettings()).hide_nonlinear_flows, true, "guard-notes-load: a default that is not true counts as off")
        defaults(nil, nil, nil, nil, false)
        package.loaded["ffi/archiver"] = fakeArchiver({
            { "META-INF/container.xml", CONTAINER },
            { "OEBPS/package.opf", NOVEL_OPF .. '<spine><itemref idref="n" linear="no"/></spine>' } })
        N.d = load(fakeSettings())
        eq(N.d.hide_nonlinear_flows == nil and N.d.quran_style_guard == nil, true,
            "guard-notes-load: another new book keeps the reader's switch, notes or not")
        N.with_notes()
        N.d = load(fakeSettings(), nil, { settings = fakeSettings({ style_guard = false }) })
        eq(N.d.hide_nonlinear_flows, nil, "guard-notes-load: the guard's switch off leaves it")
        N.d = load(fakeSettings(), { file = "/books/q.epub", info = { has_pages = true } })
        eq(N.d.hide_nonlinear_flows, nil, "guard-notes-load: a paged document is left alone")
        N.d = load(fakeSettings({ quran_style_guard = { state = "ok" } }))
        eq(N.d.hide_nonlinear_flows, nil, "guard-notes-load: a book with the guard's mark is left alone")
        defaults(nil, nil, nil, false, false)   -- stock KOReader: left to right, notes counted
        N.d = load(fakeSettings())
        eq(N.d.inverse_reading_order == true and N.d.hide_nonlinear_flows == true
            and N.d.quran_style_guard.turns == true and N.d.quran_style_guard.notes == true, true,
            "guard-notes-load: under stock KOReader page turns and notes go in one step, one mark")
        N.without_notes()
        N.d = load(fakeSettings())
        eq(N.d.inverse_reading_order == true and N.d.hide_nonlinear_flows == nil
            and N.d.quran_style_guard.turns == true and N.d.quran_style_guard.notes == nil, true,
            "guard-notes-load: a book without notes under stock KOReader: the page turns alone, as before")
        defaults(nil, nil)
        package.loaded["ffi/archiver"] = saved_arch
        G_reader_settings = saved_grs

        -- once the book is ready: a stand-in for KOReader's page-turning
        -- module (it keeps the switch; its own event flips it) and for the
        -- book's answer whether it has a part outside its reading order
        N.mk = function(css, fonts, flag, o)
            o = o or {}
            local q, c = reader(css, fonts, flag, o.cache == true)
            q.ui.view = { inverse_reading_order = (o.inverse == nil) and true or o.inverse, view_mode = o.mode or "page" }
            q.ui.rolling = { hide_nonlinear_flows = o.on == true }
            q.ui.document.hasNonLinearFlows = function() return o.has ~= false end
            q.ui.document.getVisiblePageCount = function() return o.visible or 1 end
            -- KOReader's page caches: they hide the notes or they do not,
            -- as the last opening (or the last change of view) built them.
            -- `o.hidden` and q.stale() give a state the switch does not
            -- explain (what KOReader's own event leaves behind).
            local cache = {}
            q.caches = function()
                cache.hidden = q.ui.rolling ~= nil and q.ui.rolling.hide_nonlinear_flows == true
                    and q.ui.view.view_mode == "page" and q.ui.document.getVisiblePageCount() == 1
                    and not o.handmade
            end
            q.stale = function(hidden) cache.hidden = hidden end
            q.caches()
            if o.hidden ~= nil then cache.hidden = o.hidden end
            q.ui.document.hasHiddenFlows = function() return cache.hidden end
            local reload = q.ui.reloadDocument
            q.ui.reloadDocument = function(...) q.caches(); return reload(...) end
            if o.handmade then q.ui.handmade = { isHandmadeHiddenFlowsEnabled = function() return true end } end
            if o.saved ~= nil then q.ui.doc_settings._d.hide_nonlinear_flows = o.saved end
            local events = {}
            q.ui.handleEvent = function(_, ev)
                events[#events + 1] = ev
                if ev.handler == "onToggleHideNonlinear" then
                    q.ui.rolling.hide_nonlinear_flows = not q.ui.rolling.hide_nonlinear_flows
                end
                if ev.handler == "onToggleReadingOrder" then q.ui.view.inverse_reading_order = ev.args[1] end
                if ev.handler == "onSetFontBaseWeight" then q.ui.document.configurable.font_base_weight = ev.args[1] end
            end
            return q, c, events
        end
        N.names = function(ev)
            local h = {}
            for _i, e in ipairs(ev) do h[#h + 1] = e.handler end
            return table.concat(h, ",")
        end
        -- the notice owed from before loading
        shown = {}
        N.q, N.c, N.ev = N.mk(1, 1, { state = "fixed", notice = true, notes = true }, { on = true })
        QS.onReaderReady(N.q); runTicks()
        eq(#shown == 1 and shown[1].text, N.HEAD .. N.B .. N.LINE .. N.END,
            "guard-notes-ready: notes kept out before loading are told, in the list form")
        eq(#N.ev, 0, "guard-notes-ready: and nothing is sent")
        eq(N.q.ui.doc_settings._d.quran_style_guard.notice, nil, "guard-notes-ready: the notice is owed no more")
        shown = {}
        N.q = N.mk(1, 1, { state = "fixed", notice = true, notes = true }, { on = true, has = false })
        QS.onReaderReady(N.q); runTicks()
        eq(#shown, 0, "guard-notes-ready: a book without notes is told nothing about them")
        N.q = N.mk(1, 1, { state = "fixed", notice = true, notes = true }, { on = false })
        QS.onReaderReady(N.q); runTicks()
        eq(#shown, 0, "guard-notes-ready: no notice when the notes are counted after all")
        N.q = N.mk(1, 1, { state = "fixed", notice = true, notes = true }, { on = true, mode = "scroll" })
        QS.onReaderReady(N.q); runTicks()
        eq(#shown, 0, "guard-notes-ready: nor in scroll view, where KOReader hides no part")
        N.q = N.mk(1, 1, { state = "fixed", notice = true, notes = true }, { on = true, visible = 2 })
        QS.onReaderReady(N.q); runTicks()
        eq(#shown, 0, "guard-notes-ready: nor with two pages on the screen")
        shown = {}
        N.q = N.mk(1, 1, { state = "fixed", notice = true, turns = true, notes = true }, { on = true })
        QS.onReaderReady(N.q); runTicks()
        eq(shown[1] and shown[1].text, N.HEAD .. N.B .. "page turns: right to left" .. N.HINT .. "\n"
            .. N.B .. N.LINE .. N.END, "notice: the notes' line comes last, after the page turns and their hint")
        -- all six lines: nothing longer than the longest line there was
        shown = {}
        N.q = N.mk(1, 1, { state = "fixed", notice = true, style = true, weight = -0.5, top = 15, top_to = 28,
            sides = { 10, 10 }, sides_to = { 16, 16 }, turns = true, notes = true }, { on = true })
        N.cf = N.q.ui.document.configurable
        N.cf.font_base_weight, N.cf.t_page_margin, N.cf.h_page_margins = 0, 28, { 16, 16 }
        QS.onReaderReady(N.q); runTicks()
        N.lines, N.bullets, N.over = 0, 0, 0
        for line in shown[1].text:gmatch("[^\n]+") do
            N.lines = N.lines + 1
            if line:sub(1, 4) == N.B then N.bullets = N.bullets + 1 end
            if select(2, line:gsub("[^\128-\191]", "")) > 41 then N.over = N.over + 1 end
        end
        eq(N.lines == 10 and N.bullets == 6, true,
            "notice: ten lines with all six things: the heading, six with a bullet, the hint, two closing ones")
        eq(N.over, 0, "notice: no line is longer than 41 letters with the notes' line")
        eq(shown[1].text:find("\226\128\148", 1, true), nil, "notice: no em dash")
        -- a book the early look could not recognise. In an open book the
        -- switch is changed by opening the book again, so the notes ALONE
        -- start nothing
        shown = {}
        newSession()
        N.q, N.c, N.ev = N.mk(1, 1, nil, { on = false })
        eq(QS.onReaderReady(N.q), nil, "guard-notes-late: the notes alone reopen nothing")
        runTicks()
        eq(#N.ev + #shown + N.c.reloaded, 0, "guard-notes-late: nothing is sent, nothing is said, nothing is opened again")
        eq(N.q.ui.rolling.hide_nonlinear_flows, false, "guard-notes-late: the notes stay as the book took them")
        N.flag = N.q.ui.doc_settings._d.quran_style_guard
        eq(N.flag.state == "ok" and N.flag.notes == nil, true, "guard-notes-late: the book is remembered as met")
        -- with the page turns (which lay nothing out): only the page turns
        shown = {}
        newSession()
        N.q, N.c, N.ev = N.mk(1, 1, nil, { on = false, inverse = false })
        QS.onReaderReady(N.q); runTicks()
        eq(N.names(N.ev), "onToggleReadingOrder", "guard-notes-late: with the page turns: only the page turns are set")
        N.flag = N.q.ui.doc_settings._d.quran_style_guard
        eq(N.flag.turns == true and N.flag.notes == nil, true, "guard-notes-late: the mark names the page turns alone")
        eq(shown[1] and shown[1].text, N.HEAD .. N.B .. "page turns: right to left" .. N.HINT .. N.END,
            "guard-notes-late: and so does the notice")
        -- with an inherited weight: the weight alone (its own event lays
        -- the book out; the notes would need the book opened again)
        shown = {}
        newSession()
        N.q, N.c, N.ev = N.mk(1, 1, nil, { on = false })
        N.q.ui.document.configurable.font_base_weight = -0.5
        QS.onReaderReady(N.q); runTicks()
        eq(N.names(N.ev), "onSetFontBaseWeight", "guard-notes-late: with a weight: the weight alone is set")
        eq(N.q.ui.rolling.hide_nonlinear_flows == false and N.q.ui.doc_settings._d.hide_nonlinear_flows == nil, true,
            "guard-notes-late: the notes stay as they are")
        N.flag = N.q.ui.doc_settings._d.quran_style_guard
        eq(N.flag.weight == -0.5 and N.flag.notes == nil, true, "guard-notes-late: the mark names the weight alone")
        eq(shown[1] and shown[1].text, N.HEAD .. N.B .. "font weight: 0 (your default: -0.5)" .. N.END,
            "guard-notes-late: and so does the notice")
        -- the style off: the book is opened again anyway, and the switch
        -- is saved for that opening. KOReader's event is never sent
        shown = {}
        newSession()
        N.q, N.c, N.ev = N.mk(0, 0, nil, { on = false, cache = true })
        eq(QS.onReaderReady(N.q), "reopening", "guard-notes-late: style off: the book is opened again")
        eq(#N.ev, 0, "guard-notes-late: no event is sent for the notes")
        eq(N.q.ui.rolling.hide_nonlinear_flows == true and N.q.ui.doc_settings._d.hide_nonlinear_flows == true, true,
            "guard-notes-late: the switch is in KOReader's module (which writes it at closing) and in the book's settings")
        eq(N.q.ui.doc_settings._d.quran_style_guard.notes, true, "guard-notes-late: the mark names them for the notice after the reopen")
        eq(N.c.invalidated, 1, "guard-notes-late: the cache built with the style off is dropped, as before")
        runTicks()
        eq(N.c.reloaded, 1, "guard-notes-late: one reopen")
        -- the style off, but a switch saved in the book, or no notes
        newSession()
        N.q, N.c, N.ev = N.mk(0, 0, nil, { on = false, saved = false })
        QS.onReaderReady(N.q); runTicks()
        eq(N.q.ui.rolling.hide_nonlinear_flows == false and N.q.ui.doc_settings._d.quran_style_guard.notes == nil, true,
            "guard-notes-late: a switch saved in the book is never changed, with the style's fix either")
        newSession()
        N.q, N.c, N.ev = N.mk(0, 0, nil, { on = false, has = false })
        QS.onReaderReady(N.q); runTicks()
        eq(N.q.ui.rolling.hide_nonlinear_flows == false and N.q.ui.doc_settings._d.hide_nonlinear_flows == nil, true,
            "guard-notes-late: a book without notes gets no switch with the style's fix")
        -- nothing to ask, or the guard off
        newSession()
        N.q, N.c, N.ev = N.mk(0, 0, nil, { on = false })
        N.q.ui.rolling = nil
        eq(QS.onReaderReady(N.q), "reopening", "guard-notes-late: without KOReader's page-turning module the style is still fixed")
        eq(N.q.ui.doc_settings._d.hide_nonlinear_flows, nil, "guard-notes-late: and the notes are left")
        runTicks()
        N.q, N.c, N.ev = N.mk(1, 1, nil, { on = false })
        N.q.ui.document.hasNonLinearFlows = function() error("boom") end
        eq(pcall(QS.onReaderReady, N.q), true, "guard-notes-late: a book that cannot be asked does not raise")
        runTicks()
        eq(#N.ev, 0, "guard-notes-late: and is left as it is")
        newSession()
        N.q, N.c, N.ev = N.mk(0, 0, nil, { on = false })
        N.q.settings = fakeSettings({ style_guard = false })
        QS.onReaderReady(N.q); runTicks()
        eq(#N.ev + N.c.reloaded, 0, "guard-notes-late: the guard's switch off leaves the style and the notes")

        -- the switch itself, and what the Setup menu reads: KOReader's own
        -- switch, switched the way KOReader's own menu row switches it
        -- (2026-12-03; until then the plugin saved the switch and opened
        -- the book again)
        shown = {}
        newSession()
        N.q, N.c, N.ev = N.mk(1, 1, { state = "ok" }, { on = false, cache = true })
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.st == "off" and N.can == true and N.why == nil, true,
            "setup-notes: a book that counts its notes reads as off, and KOReader's row is live")
        eq(QS.setNotes(N.q, true), "set", "setup-notes: switching on is done through KOReader")
        eq(N.names(N.ev), "onToggleHideNonlinear", "setup-notes: by KOReader's own event for the switch, and no other")
        eq(N.q.ui.rolling.hide_nonlinear_flows, true, "setup-notes: KOReader's module then holds the switch on")
        eq(N.q.ui.doc_settings._d.hide_nonlinear_flows, nil,
            "setup-notes: the plugin writes nothing into the book's settings (KOReader saves the switch at closing)")
        runTicks()
        eq(N.c.reloaded + N.c.invalidated, 0, "setup-notes: the plugin does not open the book again and drops no cache")
        eq(QS.notesState(N.q), "on", "setup-notes: it reads as on")
        eq(QS.setNotes(N.q, true), "same", "setup-notes: asked again for the same: nothing is done")
        eq(#N.ev, 1, "setup-notes: and nothing is sent")
        eq(QS.setNotes(N.q, false), "set", "setup-notes: and off again, the same way")
        runTicks()
        eq(N.q.ui.rolling.hide_nonlinear_flows == false and #N.ev == 2 and N.c.reloaded == 0, true,
            "setup-notes: one more event, no reopening")
        -- a KOReader that does not take the event: nothing is claimed
        N.q, N.c, N.ev = N.mk(1, 1, { state = "ok" }, { on = false })
        N.q.ui.handleEvent = function() end
        eq(QS.setNotes(N.q, true), "no", "setup-notes: where KOReader does not take the event, nothing is claimed")
        eq(QS.notesState(N.q), "off", "setup-notes: and the state is as it was")
        N.q, N.c, N.ev = N.mk(1, 1, { state = "ok" }, { on = false, has = false })
        eq(QS.notesState(N.q), "none", "setup-notes: a book without a part outside its reading order has none")
        eq(QS.setNotes(N.q, true) == false and #N.ev == 0, true, "setup-notes: and nothing is sent for it")
        -- where KOReader's own row is greyed: scroll view, two pages on the
        -- screen, the reader's own hidden parts of the book in use
        N.q, N.c, N.ev = N.mk(1, 1, { state = "ok" }, { on = false, mode = "scroll" })
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.st == "off" and N.can == false and N.why == "view", true,
            "setup-notes: in scroll view KOReader's row is greyed, because of the view")
        eq(QS.setNotes(N.q, true), "no", "setup-notes: asked there, the answer is no")
        eq(#N.ev == 0 and N.q.ui.rolling.hide_nonlinear_flows == false
            and N.q.ui.doc_settings._d.hide_nonlinear_flows == nil, true,
            "setup-notes: nothing is sent and nothing is saved")
        N.q = N.mk(1, 1, { state = "ok" }, { on = true, mode = "scroll" })
        N.st, N.can = QS.notesState(N.q)
        eq(N.st == "on" and N.can == false, true,
            "setup-notes: the state is the switch there too, as the tick of KOReader's own row")
        eq(QS.setNotes(N.q, true), "same", "setup-notes: on already: nothing to do")
        N.q = N.mk(1, 1, { state = "ok" }, { on = true, visible = 2 })
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.st == "on" and N.can == false and N.why == "view", true, "setup-notes: the same with two pages on the screen")
        N.q = N.mk(1, 1, { state = "ok" }, { on = false, handmade = true })
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.can == false and N.why == "custom", true,
            "setup-notes: nor while the reader's own hidden parts are in use, and that is named")
        N.q = N.mk(1, 1, { state = "ok" }, { on = false, handmade = true, mode = "scroll" })
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.can == false and N.why == "view", true, "setup-notes: with both in the way, the view is named first")
        N.q = N.mk(1, 1, { state = "ok" }, { on = false })
        N.q.ui.view = nil
        N.st, N.can, N.why = QS.notesState(N.q)
        eq(N.st == "off" and N.can == false and N.why == "view", true,
            "setup-notes: a view that cannot be asked counts as one where the row is greyed")
        N.q = N.mk(1, 1, { state = "ok" }, { on = false })
        N.q._is_quran_book = false
        eq(QS.notesState(N.q), nil, "setup-notes: no state without a Quran book")
        -- KOReader's page caches play no part in the state: for some
        -- seconds after a switch in an open book they still count as before
        N.q = N.mk(1, 1, { state = "ok" }, { on = true, hidden = false })
        eq(QS.notesState(N.q), "on", "setup-notes: switched on a moment ago: the state is on, while KOReader still counts the notes")
        N.q = N.mk(1, 1, { state = "ok" }, { on = false, hidden = true })
        eq(QS.notesState(N.q), "off", "setup-notes: and off the other way round")
        N.q = N.mk(1, 1, { state = "ok" }, { on = true })
        N.q.ui.document.hasHiddenFlows = function() error("boom") end
        eq(QS.notesState(N.q), "on", "setup-notes: KOReader's page caches are not asked at all")

        -- the Setup menu's three rows, with stand-ins for KOReader's screen,
        -- font faces and text widths (a Clara: the label's space 7, digit 15)
        N.dev, N.font, N.tw = package.loaded["device"], package.loaded["ui/font"], package.loaded["ui/widget/textwidget"]
        N.scale = function(m) return math.ceil(m * 1072 / 600) end
        package.loaded["device"] = { screen = { scaleBySize = function(_, m) return N.scale(m) end,
            getWidth = function() return 1072 end } }
        package.loaded["ui/font"] = { getFace = function(_, _name, size)
            return { size = size, ftsize = { getHeightAndAscender = function() return N.scale(size) * 1.362, N.scale(size) end } }
        end }
        package.loaded["ui/widget/textwidget"] = { new = function(_, o)
            return { getWidth = function() return o.text == " " and 7 or 15 end, free = function() end }
        end }
        shown = {}
        N.q, N.c, N.ev = N.mk(1, 1, { state = "ok" }, { on = false })
        N.cfg = N.q.ui.document.configurable
        N.cfg.t_page_margin, N.cfg.b_page_margin, N.cfg.h_page_margins, N.cfg.font_base_weight = 15, 15, { 10, 10 }, 0
        N.calls = { reset = 0, labels = 0 }
        N.q.ui.pagemap = { has_pagemap = true, use_page_labels = false, show_page_labels = false,
            label_font_size = 14, page_labels_cache = { 1 },
            resetLayout = function() N.calls.reset = N.calls.reset + 1 end,
            updateVisibleLabels = function() N.calls.labels = N.calls.labels + 1 end }
        N.upd = 0
        N.um = { updateItems = function() N.upd = N.upd + 1 end }
        N.item = QS.menuItem(N.q)
        N.notes, N.pages, N.margin = N.item.sub_item_table[5], N.item.sub_item_table[6], N.item.sub_item_table[7]
        eq(N.item.sub_item_table[4].text_func():find("^Page turns") ~= nil
            and N.item.sub_item_table[8].text_func() == "Set this book up again", true,
            "setup-menu: the three rows of KOReader's switches stand between the page turns and \"Set this book up again\"")
        -- the notes' row: KOReader's name for its switch, KOReader's own
        -- event at a tap, and the menu stays open with the row drawn anew
        newSession()
        N.closed = 0
        N.um.closeMenu = function() N.closed = N.closed + 1 end
        eq(N.notes.text_func(), "Hide non-linear fragments: off",
            "setup-notes: a book that counts its notes says off, under KOReader's name for the switch")
        eq(N.notes.enabled_func(), true, "setup-notes: live in a Quran book with notes")
        N.notes.callback(N.um)
        eq(N.names(N.ev), "onToggleHideNonlinear", "setup-notes: a tap sends KOReader's own event, as KOReader's own row does")
        eq(N.q.ui.rolling.hide_nonlinear_flows == true and N.q.ui.doc_settings._d.hide_nonlinear_flows == nil, true,
            "setup-notes: KOReader's module holds the switch; the plugin saves nothing itself")
        eq(N.closed == 0 and N.upd == 1, true, "setup-notes: the menu stays open and the row is drawn anew")
        runTicks()
        eq(N.c.reloaded, 0, "setup-notes: the plugin does not open the book again")
        eq(N.notes.text_func(), "Hide non-linear fragments: on", "setup-notes: the row then reads on")
        N.notes.callback(N.um)
        runTicks()
        eq(N.q.ui.rolling.hide_nonlinear_flows == false and N.c.reloaded == 0 and N.closed == 0 and #N.ev == 2
            and N.notes.text_func() == "Hide non-linear fragments: off", true,
            "setup-notes: and a second tap switches back, the same way")
        eq(#shown, 0, "setup-notes: the plugin adds no message")
        N.q.ui.view.view_mode = "scroll"
        N.notes.callback(N.um)
        runTicks()
        eq(#N.ev == 2 and #shown == 1 and shown[1].text == "This only works in single-page mode.", true,
            "setup-notes: in scroll view a tap changes nothing and says why, in KOReader's own sentence")
        eq(N.notes.text_func() == "Hide non-linear fragments: off" and N.notes.enabled_func() == true, true,
            "setup-notes: the row still reads the switch there, and can be tapped for that sentence")
        N.q.ui.view.view_mode = "page"
        N.q.ui.handmade = { isHandmadeHiddenFlowsEnabled = function() return true end }
        shown = {}
        N.notes.callback(N.um)
        eq(#N.ev == 2 and #shown == 1 and shown[1].text, "Custom hidden flows are in use for this book.",
            "setup-notes: with the reader's own hidden parts in use, a tap says that, in one sentence")
        N.ch = QS.setupState(N.q)
        eq(N.ch == false or (type(N.ch) == "table" and N.ch.notes == nil), true,
            "again: with the reader's own hidden parts in use the notes are not offered")
        -- a KOReader that does not take its own event: the row says so and claims nothing
        N.q.ui.handmade = nil
        shown = {}
        N.he, N.upd0 = N.q.ui.handleEvent, N.upd
        N.q.ui.handleEvent = function() end
        N.notes.callback(N.um)
        eq(#shown == 1 and shown[1].text, "KOReader did not switch this.", "setup-notes: where KOReader does not take the event, a tap says so")
        eq(N.notes.text_func() == "Hide non-linear fragments: off" and N.upd == N.upd0 + 1, true,
            "setup-notes: and the row, drawn anew, still reads off")
        N.q.ui.handleEvent = N.he
        N.q.ui.handmade = nil
        shown = {}
        N.q.ui.document.hasNonLinearFlows = function() return false end
        eq(N.notes.text_func() == "Hide non-linear fragments: none" and N.notes.enabled_func() == false, true,
            "setup-notes: a book without such a part says none and is greyed out")
        N.q.ui.document.hasNonLinearFlows = function() return true end
        eq(N.notes.help_text:find("a non-linear fragment", 1, true) ~= nil
            and N.notes.help_text:find("\nThis only works in single-page mode.\n", 1, true) ~= nil, true,
            "setup-notes: the help says what KOReader's word means, and carries KOReader's own sentence")
        eq(N.notes.help_text:find("opens the book again", 1, true), nil,
            "setup-notes: the help no longer says that a tap opens the book again")
        -- "Set this book up again" lists the notes, with the layout; its
        -- way is one reopening, with everything else in the same opening.
        -- Its question is a list in a box as wide as the notice's
        shown = {}
        N.item.sub_item_table[8].callback(N.um)
        eq(shown[1] and shown[1].text, "Set up as a new Quran book:\n\n" .. N.B .. N.LINE
            .. "\n\nKOReader lays the book out again.",
            "again: notes inside the page count are listed, and the layout is named")
        eq(shown[1].list == true and shown[1].title_align == "left" and shown[1].width == 964, true,
            "again: the question is a list box, its lines from the left, nine tenths of the screen wide")
        eq(shown[1].cancel_text .. "|" .. shown[1].ok_text, "Cancel|Set up",
            "again: its two buttons, the one that changes nothing on the left")
        N.evn = #N.ev
        -- KOReader's button dialog does not close itself at a tap on a
        -- button: both buttons must close it
        -- (each close is noted with what was set at that moment: the menu
        -- closed, the switch, so that the order can be read)
        N.closes, N.keep_close = {}, UIMg.close
        UIMg.close = function(_, w)
            N.closes[#N.closes + 1] = { w = w, menu_closed = N.closed, switch = N.q.ui.rolling.hide_nonlinear_flows }
        end
        shown[1].cancel_button()
        runTicks()
        eq(#N.ev == N.evn and N.c.reloaded == 0 and N.closed == 0 and N.q.ui.rolling.hide_nonlinear_flows == false, true,
            "again: Cancel changes nothing")
        eq(#N.closes == 1 and N.closes[1].w == shown[1], true, "again: and closes the box")
        shown[1].ok_callback()
        eq(#N.closes == 2 and N.closes[2].w == shown[1], true, "again: Set up closes the box too")
        eq(N.closes[2].menu_closed == 0 and N.closes[2].switch == false, true,
            "again: and it closes the box first: at that moment the menu is still open and nothing is set")
        UIMg.close = N.keep_close
        eq(#N.ev == N.evn and N.q.ui.rolling.hide_nonlinear_flows == true
            and N.q.ui.doc_settings._d.hide_nonlinear_flows == true and N.closed == 1, true,
            "again: Set up saves the switch and closes the menu (no event)")
        runTicks()
        eq(N.c.reloaded, 1, "again: and the book is opened again once")
        eq(QS.setupState(N.q), false, "again: then nothing is left to do")
        -- with a weight set by hand: one opening for both
        N.q.ui.rolling.hide_nonlinear_flows = false
        N.cfg.font_base_weight = 1
        shown = {}
        N.item.sub_item_table[8].callback(N.um)
        eq(shown[1] and shown[1].text, "Set up as a new Quran book:\n\n"
            .. N.B .. "font weight: +1 \226\134\146 0\n" .. N.B .. N.LINE .. "\n\nKOReader lays the book out again.",
            "again: a weight and the notes: listed in the notice's order")
        shown[1].ok_callback()
        eq(#N.ev, N.evn, "again: no event at all: the weight goes into the book's options, the notes into KOReader's module")
        eq(N.cfg.font_base_weight == 0 and N.q.ui.doc_settings._d.copt_font_base_weight == 0
            and N.q.ui.rolling.hide_nonlinear_flows == true and N.q.ui.doc_settings._d.hide_nonlinear_flows == true, true,
            "again: both are in place for the opening")
        eq(N.cfg.embedded_css, 1, "again: the style, which was on, is not written anew")
        runTicks()
        eq(N.c.reloaded, 2, "again: ONE reopen for both (one layout)")
        -- the style off: as before, with the notes saved for the reopening
        N.q.ui.rolling.hide_nonlinear_flows = false
        N.cfg.embedded_css = 0
        shown = {}
        N.item.sub_item_table[8].callback(N.um)
        eq(shown[1] and shown[1].text, "Set up as a new Quran book:\n\n"
            .. N.B .. "style and fonts: on\n" .. N.B .. N.LINE .. "\n\nKOReader lays the book out again.",
            "again: style off and the notes: both listed")
        shown[1].ok_callback()
        eq(#N.ev == N.evn and N.q.ui.rolling.hide_nonlinear_flows == true
            and N.q.ui.doc_settings._d.hide_nonlinear_flows == true and N.cfg.embedded_css == 1, true,
            "again: the style and the switch are in place for the reopening, with no event")
        runTicks()
        eq(N.c.reloaded, 3, "again: the book is opened again once")
        N.q.ui.rolling.hide_nonlinear_flows = false
        N.q.ui.view.view_mode = "scroll"
        eq(QS.setupState(N.q), false, "again: in scroll view the notes are not offered (KOReader does not use the switch there)")
        N.q.ui.view.view_mode = "page"
        -- the passing state after a switch in the open book: KOReader's
        -- page caches (and so its status bar) count as before for some
        -- seconds. The row and "Set this book up again" follow the switch,
        -- as KOReader's own row does
        N.q.ui.rolling.hide_nonlinear_flows = true
        N.q.stale(false)      -- the switch on, the notes still counted
        eq(N.notes.text_func(), "Hide non-linear fragments: on",
            "setup-notes: the row says what the switch says, as the tick of KOReader's own row")
        eq(QS.setupState(N.q), false, "again: and setting the book up again has nothing to do for a switch that is on")
        N.q.ui.rolling.hide_nonlinear_flows = false
        N.q.stale(true)       -- the switch off, the notes still left out
        eq(N.notes.text_func(), "Hide non-linear fragments: off", "setup-notes: the other way round too")
        N.ch = QS.setupState(N.q)
        eq(type(N.ch) == "table" and N.ch.notes == true, true, "again: there the notes are offered (the switch is off)")
        -- in scroll view the row reads the switch as well
        N.q.ui.rolling.hide_nonlinear_flows = true
        N.q.ui.view.view_mode = "scroll"
        N.q.caches()          -- KOReader builds them anew at a change of view
        eq(N.notes.text_func(), "Hide non-linear fragments: on", "setup-notes: in scroll view the row reads the switch: on")
        N.q.ui.view.view_mode = "page"
        N.q.caches()
        eq(N.notes.text_func(), "Hide non-linear fragments: on", "setup-notes: and on in page view")
        -- the page numbers of the print
        shown = {}
        N.upd = 0
        eq(N.pages.text_func(), "Use stable page numbers: off", "setup-pages: a book that counts the screen's pages says off, under KOReader's name")
        eq(N.pages.enabled_func(), true, "setup-pages: live in a Quran book that carries the print's pages")
        N.pages.callback(N.um)
        N.pm, N.ds = N.q.ui.pagemap, N.q.ui.doc_settings._d
        eq(N.pm.use_page_labels == true and N.ds.pagemap_use_page_labels == true, true,
            "setup-pages: a tap switches to the print's pages, in KOReader's module and in the book's settings")
        eq(N.pm.page_labels_cache, nil, "setup-pages: KOReader's kept labels are dropped, as its own row does")
        eq(#N.casts == 1 and N.casts[1].handler == "onUsePageLabelsUpdated", true,
            "setup-pages: and KOReader's own event tells the rest of the reader")
        eq(N.pages.text_func(), "Use stable page numbers: on", "setup-pages: then it reads on")
        eq(N.upd, 1, "setup-pages: the row is drawn anew")
        eq(N.calls.reset + N.calls.labels, 0, "setup-pages: the margin's numbers are not touched by it")
        N.pages.callback(N.um)
        eq(N.pm.use_page_labels == false and N.ds.pagemap_use_page_labels == false and #N.casts == 2, true,
            "setup-pages: a second tap switches back")
        eq(QS.setPages(N.q, false, nil) == true and #N.casts == 2, true, "setup-pages: asked for what it has, nothing is sent")
        -- the page numbers in the margin, and the question about the sides
        eq(N.margin.text_func(), "Show stable page numbers in margin: off", "setup-pages: the margin's row reads off")
        N.margin.callback(N.um)
        eq(N.pm.show_page_labels == true and N.ds.pagemap_show_page_labels == true, true,
            "setup-pages: a tap shows them, in KOReader's module and in the book's settings")
        eq(N.calls.reset == 1 and N.calls.labels == 1, true, "setup-pages: the labels are laid out anew, as KOReader's own row does")
        eq(N.margin.text_func(), "Show stable page numbers in margin: on", "setup-pages: then it reads on")
        N.box = shown[1]
        eq(N.box and N.box.text,
            "Page numbers need more room.\nSide margins: 10 \226\134\146 16?\nKOReader lays the book out again.",
            "setup-pages: side margins too small for the numbers: the plugin asks")
        eq(N.box.ok_text .. "|" .. N.box.cancel_text, "Set 16|Leave them", "setup-pages: the two buttons")
        N.evn, N.upd = #N.ev, 0
        N.box.ok_callback()
        eq(#N.ev == N.evn + 1 and N.ev[#N.ev].handler == "onSetPageHorizMargins" and N.ev[#N.ev].args[1][1] == 16
            and N.ev[#N.ev].args[1][2] == 16, true, "setup-pages: Set raises both sides to 16, one event")
        eq(SG.same(N.cfg.h_page_margins, { 16, 16 }) and N.upd == 1, true,
            "setup-pages: into the book's options, and the menu's rows are drawn anew")
        shown = {}
        N.margin.callback(N.um)
        eq(N.pm.show_page_labels == false and N.ds.pagemap_show_page_labels == false and #shown == 0, true,
            "setup-pages: switching them off asks nothing")
        N.margin.callback(N.um)
        eq(N.pm.show_page_labels == true and #shown == 0, true, "setup-pages: sides that hold the numbers: no question")
        N.margin.callback(N.um)
        N.cfg.h_page_margins = { 10, 20 }
        N.margin.callback(N.um)
        eq(shown[1] and shown[1].text,
            "Page numbers need more room.\nSide margins: 10, 20 \226\134\146 16, 20?\nKOReader lays the book out again.",
            "setup-pages: unequal sides are named both, a larger side is kept")
        N.doc = N.q.ui.document
        N.q.ui.document = { file = "/books/other.epub", configurable = {} }
        N.evn = #N.ev
        shown[1].ok_callback()
        eq(#N.ev, N.evn, "setup-pages: an answer after the reader left that book sets nothing")
        N.q.ui.document = N.doc
        N.margin.callback(N.um)
        N.q.settings._d.style_guard = false
        shown = {}
        N.margin.callback(N.um)
        eq(N.pm.show_page_labels == true and #shown == 0, true, "setup-pages: with the guard's switch off nothing is asked")
        N.q.settings._d.style_guard = nil
        -- a book without the print's pages; no Quran book
        N.q.ui.pagemap.has_pagemap = false
        eq(N.pages.text_func() == "Use stable page numbers: none" and N.pages.enabled_func() == false, true,
            "setup-pages: a book without them says so and is greyed out")
        eq(N.margin.text_func() == "Show stable page numbers in margin: none" and N.margin.enabled_func() == false,
            true, "setup-pages: and so does the margin's row")
        eq(QS.setPages(N.q, true, true), false, "setup-pages: and nothing can be switched")
        N.q.ui.pagemap.has_pagemap = true
        N.q._is_quran_book = false
        eq(N.notes.text_func(), "Hide non-linear fragments", "setup-notes: outside a Quran book the row is KOReader's bare name")
        eq(N.pages.text_func(), "Use stable page numbers", "setup-pages: outside a Quran book too")
        eq(N.margin.text_func(), "Show stable page numbers in margin", "setup-pages: and so is the margin's row")
        eq(N.notes.enabled_func() or N.pages.enabled_func() or N.margin.enabled_func(), false,
            "setup-menu: the three rows are greyed out there")
        eq(QS.pagesState(N.q), nil, "setup-pages: no state without a Quran book")
        N.q._is_quran_book = true
        -- the rows are one menu line each; no em dash anywhere
        N.dash, N.long = false, 0
        for _i, t in ipairs({ "Hide non-linear fragments: on", "Hide non-linear fragments: off",
                "Hide non-linear fragments: none", "Hide non-linear fragments",
                "Use stable page numbers: on", "Use stable page numbers: off",
                "Use stable page numbers: none", "Use stable page numbers",
                "Show stable page numbers in margin: on", "Show stable page numbers in margin: off",
                "Show stable page numbers in margin: none", "Show stable page numbers in margin",
                "Embedded style and fonts: off (tap to switch on)", "Embedded style and fonts (open a Quran book)",
                "Set up new Quran books automatically" }) do
            local n = select(2, t:gsub("[^\128-\191]", ""))
            if n > N.long then N.long = n end
        end
        for _i, t in ipairs({ N.notes.help_text, N.pages.help_text, N.margin.help_text,
                N.item.sub_item_table[9].help_text, N.item.help_text }) do
            if t:find("\226\128\148", 1, true) then N.dash = true end
        end
        eq(N.dash, false, "setup-menu: no em dash in the new rows' help")
        -- measured in the real menu on two screens: a row of 48 letters
        -- keeps its line, the same names with 54 letters were cut off
        eq(N.long <= 48, true, "setup-menu: the longest row is short enough for one menu line (" .. N.long .. ")")
        eq(N.item.sub_item_table[9].help_text:find(N.B .. "Hide non-linear fragments: on", 1, true) ~= nil, true,
            "setup-menu: the guard's help lists the notes' switch, by KOReader's name")
        -- the style and fonts are switched on also where the book has them
        -- saved as off (the guard's first reason to exist); every other
        -- setting only where the book has none of its own. The help says both.
        eq(N.item.sub_item_table[9].help_text:find("\nEmbedded style and fonts are switched on in any case: the Quran text needs them.\n", 1, true) ~= nil
            and N.item.sub_item_table[9].help_text:find("\nThe other settings are only set where the book has none of its own.\n", 1, true) ~= nil, true,
            "setup-menu: the guard's help says what it does to a setting the book has saved, truthfully")
        eq(N.item.help_text:find("non-linear fragments, stable page numbers", 1, true) ~= nil, true,
            "setup-menu: the Setup row's help names the notes and the page numbers in KOReader's words")
        eq(N.pages.help_text:find("Settings > Stable page numbers", 1, true) ~= nil
            and N.margin.help_text:find("Settings > Stable page numbers", 1, true) ~= nil, true,
            "setup-pages: the help says where KOReader's own switches are")
        -- every help text of the Setup menu: one sentence on a line. A
        -- line ends a sentence (or opens a list, or is a list's line), and
        -- no line holds the end of one sentence and the start of another.
        N.bad = {}
        N.helps = { N.item.help_text }
        for _i, row in ipairs(N.item.sub_item_table) do N.helps[#N.helps + 1] = row.help_text end
        eq(#N.helps, 13, "setup-menu: the Setup row and each of its twelve rows has a help text")
        for _i, t in ipairs(N.helps) do
            for line in (t .. "\n"):gmatch("(.-)\n") do
                local is_list = line:sub(1, #N.B) == N.B
                if not is_list and not line:find("[%.:]$") then N.bad[#N.bad + 1] = "no end: " .. line end
                if line:find("[%.%?!] +%u") then N.bad[#N.bad + 1] = "two sentences: " .. line end
                if line:find("\226\128\148", 1, true) or line:find("\226\128\147", 1, true) then
                    N.bad[#N.bad + 1] = "a long dash: " .. line
                end
            end
        end
        eq(table.concat(N.bad, " | "), "", "setup-menu: every help text holds one sentence on a line")
        package.loaded["device"], package.loaded["ui/font"] = N.dev, N.font
        package.loaded["ui/widget/textwidget"], package.loaded["ui/bidi"] = N.tw, N.bd
        UIMg.broadcastEvent = N.bc
        shown = {}
    end
    -- 2026-12-03: the page numbers of the print in the margin (KOReader's
    -- "Show stable page numbers in margin") are switched on for a NEW
    -- Quran book that carries such numbers, before it is loaded, together
    -- with the side margins they need; the notice and "Set this book up
    -- again" name them with KOReader's own words. One local table: the
    -- main chunk is near Lua's limit of locals.
    do
        local P = { B = "\226\128\162 ", A = " \226\134\146 ",
            HEAD = "The Quran plugin set this book up:\n\n",
            END = "\n\nThe plugin does this once per book.\nChange anything in Quran menu > Setup.",
            LINE = "Show stable page numbers in margin: on",
            NOTES = "Hide non-linear fragments: on",
            SIDES = "side margins: 16, for the page numbers",
            dev = package.loaded["device"], font = package.loaded["ui/font"],
            tw = package.loaded["ui/widget/textwidget"], opts = package.loaded["ui/data/creoptions"],
            pm = package.loaded["apps/reader/modules/readerpagemap"], bd = package.loaded["ui/bidi"],
            grs = G_reader_settings, arch = package.loaded["ffi/archiver"] }
        eq(SG.LABELS, "pagemap_show_page_labels", "guard-labels: KOReader's per-book key (the reader's default has the same name)")
        -- would a book inherit "off"?
        eq(SG.inheritedLabels(nil, nil), true, "guard-labels: a new book under stock KOReader gets the numbers in the margin")
        eq(SG.inheritedLabels(nil, false), true, "guard-labels: a default switched off again counts as off")
        eq(SG.inheritedLabels(nil, true), nil, "guard-labels: a default that shows them needs nothing")
        eq(SG.inheritedLabels(false, nil), nil, "guard-labels: a switch saved in the book is the book's own")
        eq(SG.inheritedLabels(true, false), nil, "guard-labels: an on saved in the book too")
        -- where a book's contents file is, and whether it lists a print's pages
        P.OPF = QURAN_OPF .. '<manifest><item id="c1" href="chapter-1.xhtml" media-type="application/xhtml+xml"/>'
            .. '<item id="toc" href="toc.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest>'
            .. '<spine><itemref idref="c1"/></spine>'
        eq(SG.navPath(P.OPF, "OEBPS/package.opf"), "OEBPS/toc.xhtml", "guard-labels: the contents file stands beside the package file")
        eq(SG.navPath(P.OPF, "package.opf"), "toc.xhtml", "guard-labels: a package file at the top of the book")
        eq(SG.navPath("<manifest><item properties='scripted nav' href='n/nav.xhtml' id='n'/></manifest>", "a/b/c.opf"),
            "a/b/n/nav.xhtml", "guard-labels: single quotes, and the mark among other marks")
        eq(SG.navPath('<manifest><item id="x" href="x.xhtml" properties="navigation"/></manifest>', "p.opf"), nil,
            "guard-labels: another mark that only starts the same way is not the contents file")
        eq(SG.navPath('<spine><itemref idref="toc" properties="nav"/></spine>', "p.opf"), nil,
            "guard-labels: an entry of the reading order is no file of the book")
        eq(SG.navPath(QURAN_OPF, "OEBPS/package.opf"), nil, "guard-labels: a package file without a contents file")
        eq(SG.navPath(nil, "OEBPS/package.opf"), nil, "guard-labels: no package text, no contents file")
        P.TOC = '<nav epub:type="toc"><ol><li><a href="chapter-1.xhtml">1</a></li></ol></nav>'
        P.NAV = P.TOC .. '<nav epub:type="page-list" hidden="hidden"><ol><li><a href="chapter-1.xhtml#page1">1</a></li></ol></nav>'
        eq(SG.pageList(P.NAV), true, "guard-labels: a contents file with a page list: the book carries a print's page numbers")
        eq(SG.pageList("<nav epub:type = 'page-list'><ol/></nav>"), true, "guard-labels: single quotes and spaces around the equals sign")
        eq(SG.pageList(P.TOC), false, "guard-labels: a contents list alone is no page list")
        eq(SG.pageList('<p>the page-list of this book</p>'), false, "guard-labels: the words in running text do not count")
        eq(SG.pageList(nil), false, "guard-labels: no contents file, no page numbers")
        -- before loading: the plan
        P.early = function(o)
            o.guard_on = (o.guard_on == nil) and true or o.guard_on
            o.default_turns, o.default_notes = true, true
            return SG.early(o)
        end
        eq(P.early({}), "peek", "guard-labels-early: a book never opened, stock KOReader: look inside the file")
        eq(P.early({ default_labels = false }), "peek", "guard-labels-early: the same with the default switched off again")
        eq(P.early({ ours = true }), "fix", "guard-labels-early: a Quran book that would show no page numbers is fixed")
        eq(P.early({ ours = false }), "skip", "guard-labels-early: another book keeps the reader's switch")
        eq(P.early({ default_labels = true }), "skip", "guard-labels-early: a default that shows them needs nothing")
        eq(P.early({ saved_labels = false, ours = true }), "skip",
            "guard-labels-early: a switch saved in the book is left alone")
        eq(P.early({ flag = { state = "ok" }, ours = true }), "skip", "guard-labels-early: a book seen before is the reader's")
        eq(P.early({ guard_on = false, ours = true }), "skip", "guard-labels-early: the guard's switch off covers the page numbers")
        eq(P.early({ paged = true, ours = true }), "skip", "guard-labels-early: a paged document is left alone")
        -- the notice's parts
        P.p = { SG.noticeParts({ state = "fixed", labels = true }, true, true, true, true, true, true, true) }
        eq(P.p[1] == false and P.p[2] == nil and P.p[3] == nil and P.p[4] == nil and P.p[5] == false
            and P.p[6] == false and P.p[7] == true, true, "guard-labels-notice: a fix of the page numbers alone names only them")
        P.p = { SG.noticeParts({ state = "fixed", labels = true }, true, true, true, true, true, true, false) }
        eq(P.p[7], false, "guard-labels-notice: page numbers that are not shown after all are not claimed")
        P.p = { SG.noticeParts({ state = "fixed", notice = true }, true, true, true, true, true, true, true) }
        eq(P.p[1] == true and P.p[7] == false, true, "guard-labels-notice: an old mark still means the style, and no page numbers")
        -- what a new book gets, and what setting a book up again changes
        P.stock = SG.newBook({ stock_top = 15, stock_sides = { 10, 10 }, fit_side = 16 })
        eq(P.stock.labels == true and SG.same(P.stock.sides, { 16, 16 }), true,
            "again-new: the page numbers in the margin, and side margins that hold them")
        P.now = function(labels, sides)
            return { css = 1, fonts = 1, weight = 0, top = 15, sides = sides or { 16, 16 }, inverse = true, labels = labels }
        end
        P.ch = SG.changes(P.now(false), P.stock)
        eq(P.ch and P.ch.labels == true and P.ch.layout == nil and P.ch.turns == nil and P.ch.sides == nil, true,
            "again-changes: page numbers off, margins wide enough: switched on, nothing laid out")
        P.ch = SG.changes(P.now(false, { 10, 10 }), P.stock)
        eq(P.ch and P.ch.labels == true and P.ch.layout == true and SG.same(P.ch.sides_to, { 16, 16 }), true,
            "again-changes: page numbers off and margins too small: both, with a layout")
        eq(SG.changes(P.now(true), P.stock), nil, "again-changes: page numbers in the margin already: nothing")
        eq(SG.changes(P.now(nil), P.stock), nil, "again-changes: a book without page numbers of a print: nothing")

        -- before loading, with the book's settings, and stand-ins for
        -- KOReader's screen, its label font and its table of options (a
        -- Clara: the numbers need side margins of 16)
        P.kscale = function(m) return math.ceil(m * 1072 / 600) end
        package.loaded["device"] = { screen = { scaleBySize = function(_, m) return P.kscale(m) end,
            getWidth = function() return 1072 end } }
        package.loaded["ui/font"] = { getFace = function(_, name, size)
            return { size = size, ftsize = { getHeightAndAscender = function() return P.kscale(size) * 1.362, P.kscale(size) end } }
        end }
        package.loaded["ui/widget/textwidget"] = { new = function(_, o)
            return { getWidth = function() return o.text == " " and 7 or 15 end, free = function() end }
        end }
        package.loaded["apps/reader/modules/readerpagemap"] = nil
        package.loaded["ui/data/creoptions"] = { { options = {
            { name = "h_page_margins", default_value = { 10, 10 } },
            { name = "t_page_margin", default_value = 15 },
            { name = "sync_t_b_page_margins", default_value = 0 } } } }
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return false end }
        -- page turns right to left already and the notes outside the page
        -- count already: these cases are about the page numbers alone
        P.rd = function(t)
            G_reader_settings = { readSetting = function(_, k)
                if k == "inverse_reading_order" and t[k] == nil then return true end
                if k == "hide_nonlinear_flows" and t[k] == nil then return true end
                return t[k]
            end }
        end
        -- a book: its contents file before the package file (as our
        -- builder writes it) or after it
        P.book = function(opf, nav, after)
            local files = { { "mimetype", "application/epub+zip" }, { "META-INF/container.xml", CONTAINER } }
            if after then
                files[#files + 1] = { "OEBPS/package.opf", opf }
                if nav then files[#files + 1] = { "OEBPS/toc.xhtml", nav } end
            else
                if nav then files[#files + 1] = { "OEBPS/toc.xhtml", nav } end
                files[#files + 1] = { "OEBPS/package.opf", opf }
            end
            package.loaded["ffi/archiver"] = fakeArchiver(files)
        end
        P.q = function(t) return { settings = fakeSettings(t) } end
        P.rd({})
        P.book(P.OPF, P.NAV)
        opens = 0
        P.d = load(fakeSettings(), nil, P.q())
        eq(opens, 1, "guard-labels-load: a new book is looked into once")
        eq(P.d.pagemap_show_page_labels, true, "guard-labels-load: a new Quran book with a page list gets the numbers in the margin")
        eq(SG.same(P.d.copt_h_page_margins, { 16, 16 }), true, "guard-labels-load: and side margins that hold them, in the same step")
        eq(type(P.d.quran_style_guard) == "table" and P.d.quran_style_guard.labels, true, "guard-labels-load: the mark names the page numbers")
        eq(SG.same(P.d.quran_style_guard.sides, { 10, 10 }) and SG.same(P.d.quran_style_guard.sides_to, { 16, 16 }), true,
            "guard-labels-load: and the margins, old and new")
        eq(P.d.quran_style_guard.notice, true, "guard-labels-load: a notice is owed")
        eq(P.d.quran_style_guard.style == nil and P.d.quran_style_guard.weight == nil and P.d.quran_style_guard.turns == nil
            and P.d.quran_style_guard.notes == nil and P.d.quran_style_guard.top == nil, true,
            "guard-labels-load: and claims nothing else")
        eq(P.d.pagemap_use_page_labels, nil, "guard-labels-load: the other switch (use them everywhere) is not written")
        P.book(P.OPF, P.NAV, true)
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == true and SG.same(P.d.copt_h_page_margins, { 16, 16 }), true,
            "guard-labels-load: a contents file listed after the package file is found too")
        -- a book that carries no page numbers of a print is not touched
        P.book(P.OPF, P.TOC)
        opens = 0
        P.d = load(fakeSettings(), nil, P.q())
        eq(opens, 1, "guard-labels-load: a new book without a page list is looked into once")
        eq(P.d.pagemap_show_page_labels == nil and P.d.copt_h_page_margins == nil, true,
            "guard-labels-load: and gets no switch and no margins")
        eq(P.d.quran_style_guard == nil and P.d.copt_embedded_css == nil, true,
            "guard-labels-load: and no mark: nothing at all is written into its settings")
        P.book(QURAN_OPF, nil)
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: a book without a contents file: the same")
        P.book(P.OPF, nil)
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: a contents file that is named and missing: the same")
        -- a book known by its saved metadata is looked into for it
        P.book(P.OPF, P.NAV)
        opens = 0
        P.d = load(fakeSettings({ doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(opens == 1 and P.d.pagemap_show_page_labels == true and P.d.quran_style_guard.labels == true, true,
            "guard-labels-load: a book known by its metadata is looked into once for its page list, and set")
        -- the reader's own choices
        opens = 0
        P.d = load(fakeSettings({ pagemap_show_page_labels = false, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels == false and P.d.copt_h_page_margins == nil and P.d.quran_style_guard == nil
            and opens == 0, true, "guard-labels-load: a switch saved in the book is never touched: no mark, no look inside")
        P.rd({ pagemap_show_page_labels = true })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels, nil, "guard-labels-load: a default that shows them is inherited as it is")
        eq(SG.same(P.d.copt_h_page_margins, { 16, 16 }) and P.d.quran_style_guard.labels == nil, true,
            "guard-labels-load: the margins are raised for them as before, and the mark claims no switch")
        P.rd({ copt_h_page_margins = { 20, 24 } })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == true and P.d.copt_h_page_margins == nil
            and P.d.quran_style_guard.labels == true and P.d.quran_style_guard.sides == nil, true,
            "guard-labels-load: default margins that hold the numbers are inherited as they are")
        P.rd({ copt_h_page_margins = { 20, 12 } })
        P.d = load(fakeSettings(), nil, P.q())
        eq(SG.same(P.d.copt_h_page_margins, { 20, 16 }), true, "guard-labels-load: only the side that is too small is raised")
        -- never into margins that cannot hold them. A book with side
        -- margins of its own and no switch: one opened before KOReader
        -- began to save the switch with every book (November 2025)
        P.rd({})
        P.d = load(fakeSettings({ copt_h_page_margins = { 10, 10 }, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and SG.same(P.d.copt_h_page_margins, { 10, 10 }), true,
            "guard-labels-load: side margins saved in the book that are too small: neither they nor the numbers are touched")
        eq(P.d.quran_style_guard, nil, "guard-labels-load: and the book is not marked")
        P.d = load(fakeSettings({ copt_h_page_margins = { 16, 10 }, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels, nil, "guard-labels-load: one saved side too small is enough to leave the numbers off")
        P.d = load(fakeSettings({ copt_h_page_margins = { 16, 20 }, doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels == true and SG.same(P.d.copt_h_page_margins, { 16, 20 })
            and P.d.quran_style_guard.labels == true and P.d.quran_style_guard.sides == nil, true,
            "guard-labels-load: saved side margins that hold the numbers: the numbers are switched on, the margins kept")
        -- what the numbers need cannot be worked out (no font to measure
        -- with): nothing is switched on, at the stock margins they would
        -- cover line ends
        P.keep_font = package.loaded["ui/font"]
        package.loaded["ui/font"] = { getFace = function() error("no font") end }
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.copt_h_page_margins == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: where the margin the numbers need cannot be worked out, nothing is switched on")
        package.loaded["ui/font"] = P.keep_font
        -- a reader who has KOReader count every new book's pages out by a
        -- number of characters, in place of the book's own page numbers:
        -- the numbers in the margin would not be the mushaf's
        P.rd({ pagemap_chars_per_synthetic_page = 1500, pagemap_synthetic_overrides = true })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.copt_h_page_margins == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: pages counted out by characters for every book: that reader's choice is left as it is")
        P.rd({ pagemap_chars_per_synthetic_page = 1500 })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == true and SG.same(P.d.copt_h_page_margins, { 16, 16 }), true,
            "guard-labels-load: counted-out pages only for books without their own: a Quran book keeps its print's numbers, and shows them")
        P.rd({ pagemap_synthetic_overrides = true })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels, true, "guard-labels-load: the override switch alone, with no number of characters, changes nothing")
        P.rd({})
        -- a book KOReader knows takes its count from its OWN settings: a
        -- book with such a count saved (and wide margins of its own, no
        -- switch: one opened under a KOReader of autumn 2025) is counted
        -- out whatever the reader's defaults say
        P.d = load(fakeSettings({ pagemap_chars_per_synthetic_page = 1500, copt_h_page_margins = { 20, 20 },
            doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: a book with a count by characters of its own saved gets no numbers in its margin")
        -- a reader who has KOReader ask about a new book's page numbers
        -- ("Prompt when publisher page numbers available"): its question
        -- is left to be asked
        P.rd({ pagemap_notify_document_provided = true })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.copt_h_page_margins == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: where KOReader asks about a new book's page numbers itself, the plugin sets nothing")
        P.rd({ pagemap_notify_document_provided = false })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels, true, "guard-labels-load: that prompt switched off again: as for any reader")
        P.rd({})
        -- not ours, guard off, paged, marked, unreadable
        package.loaded["ffi/archiver"] = fakeArchiver({ { "META-INF/container.xml", CONTAINER },
            { "OEBPS/toc.xhtml", P.NAV }, { "OEBPS/package.opf", NOVEL_OPF .. P.OPF:gsub("<dc:subject>Quran</dc:subject>", "") } })
        P.d = load(fakeSettings(), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: another new book keeps the reader's switch, page list or not")
        P.book(P.OPF, P.NAV)
        P.d = load(fakeSettings(), nil, P.q({ style_guard = false }))
        eq(P.d.pagemap_show_page_labels, nil, "guard-labels-load: the guard's switch off leaves it")
        P.d = load(fakeSettings(), { file = "/books/q.epub", info = { has_pages = true } }, P.q())
        eq(P.d.pagemap_show_page_labels, nil, "guard-labels-load: a paged document is left alone")
        P.d = load(fakeSettings({ quran_style_guard = { state = "ok" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels, nil, "guard-labels-load: a book with the guard's mark is left alone")
        package.loaded["ffi/archiver"] = fakeArchiver({}, "open")
        P.d = load(fakeSettings({ doc_props = { keywords = "Quran", identifiers = "urn:quran-ebook:quran_hafs-uthmani_kfgqpc_flow_ar" } }), nil, P.q())
        eq(P.d.pagemap_show_page_labels == nil and P.d.quran_style_guard == nil, true,
            "guard-labels-load: a file that cannot be read counts as a book without page numbers")
        -- with the top bar on and stock KOReader in everything: one step, one mark
        P.rd({ inverse_reading_order = false, hide_nonlinear_flows = false })
        P.book(P.OPF:gsub("</spine>", '<itemref idref="endnotes" linear="no"/></spine>'), P.NAV)
        P.d = load(fakeSettings(), nil, P.q({ show_header_overlay = true }))
        eq(P.d.pagemap_show_page_labels == true and P.d.hide_nonlinear_flows == true and P.d.inverse_reading_order == true
            and P.d.copt_t_page_margin == 28 and SG.same(P.d.copt_h_page_margins, { 16, 16 }), true,
            "guard-labels-load: under stock KOReader the page numbers go with the margins, the page turns and the notes")
        P.f = P.d.quran_style_guard
        eq(P.f.labels == true and P.f.notes == true and P.f.turns == true and P.f.top == 15 and P.f.top_to == 28, true,
            "guard-labels-load: in one mark")

        -- once the book is ready: the notice
        P.mk = function(flag, o)
            o = o or {}
            local q = reader(1, 1, flag)
            q.ui.document.configurable.font_base_weight = 0
            q.ui.document.configurable.t_page_margin = o.top or 15
            q.ui.document.configurable.h_page_margins = o.sides or { 16, 16 }
            q.ui.view = { inverse_reading_order = true, view_mode = "page" }
            q.ui.pagemap = { has_pagemap = o.has ~= false, has_pagemap_document_provided = o.print ~= false,
                show_page_labels = o.shown ~= false, use_page_labels = false,
                chars_per_synthetic_page = o.synthetic,
                resetLayout = function(self) self.resets = (self.resets or 0) + 1 end,
                updateVisibleLabels = function(self) self.updates = (self.updates or 0) + 1 end }
            if o.notes then
                q.ui.rolling = { hide_nonlinear_flows = true }
                q.ui.document.hasNonLinearFlows = function() return true end
                q.ui.document.getVisiblePageCount = function() return 1 end
                q.ui.document.hasHiddenFlows = function() return true end
            end
            return q
        end
        P.rd({})
        shown = {}
        P.x = P.mk({ state = "fixed", notice = true, labels = true, sides = { 10, 10 }, sides_to = { 16, 16 } })
        QS.onReaderReady(P.x); runTicks()
        eq(#shown == 1 and shown[1].text, P.HEAD .. P.B .. P.LINE .. "\n" .. P.B .. P.SIDES .. P.END,
            "guard-labels-ready: the page numbers are told with KOReader's own name, before the margins they need")
        eq(shown[1].show_icon == false and shown[1].width == math.floor(1072 * 0.85), true,
            "guard-labels-ready: in the notice's wide box")
        shown = {}
        P.x = P.mk({ state = "fixed", notice = true, labels = true }, { shown = false })
        QS.onReaderReady(P.x); runTicks()
        eq(#shown, 0, "guard-labels-ready: numbers switched off again meanwhile are not claimed, and nothing else was done")
        shown = {}
        P.x = P.mk({ state = "fixed", notice = true, labels = true }, { has = false })
        QS.onReaderReady(P.x); runTicks()
        eq(#shown, 0, "guard-labels-ready: a book that turns out to carry no page numbers: nothing is said")
        -- every line there can be: none is longer than the longest so far
        shown = {}
        P.x = P.mk({ state = "fixed", notice = true, style = true, weight = -0.5, top = 15, top_to = 28,
            sides = { 10, 10 }, sides_to = { 16, 16 }, turns = true, notes = true, labels = true },
            { top = 28, notes = true })
        QS.onReaderReady(P.x); runTicks()
        eq(#shown == 1 and shown[1].text, P.HEAD
            .. P.B .. "style and fonts: on (your default: off)\n"
            .. P.B .. "font weight: 0 (your default: -0.5)\n"
            .. P.B .. "top margin: 28, for the top bar\n"
            .. P.B .. P.LINE .. "\n"
            .. P.B .. P.SIDES .. "\n"
            .. P.B .. "page turns: right to left\n"
            .. "   (next page: tap left or swipe right)\n"
            .. P.B .. P.NOTES .. P.END,
            "notice: all seven things, each on its own line, the page numbers before their margins, the notes last")
        P.over, P.count = 0, 0
        for line in (shown[1] and shown[1].text or ""):gmatch("[^\n]+") do
            P.count = P.count + 1
            -- letters, not bytes: a bullet is one letter
            local n = select(2, line:gsub("[^\128-\191]", ""))
            if n > 41 then P.over = P.over + 1 end
        end
        eq(P.count, 11, "notice: eleven lines at most (a head, seven bullets, the hint, two closing sentences)")
        eq(P.over, 0, "notice: no line is longer than 41 letters with the page numbers' line")

        -- "Set this book up again" offers the page numbers
        P.events = {}
        P.open = function(o)
            local q = P.mk(nil, o)
            q.ui.document.configurable.b_page_margin = 15
            q.ui.handleEvent = function(_, ev) P.events[#P.events + 1] = ev.handler end
            return q
        end
        P.x = P.open({ shown = false, sides = { 10, 10 } })
        P.ch = QS.setupState(P.x)
        eq(type(P.ch) == "table" and P.ch.labels == true and SG.same(P.ch.sides_to, { 16, 16 }) and P.ch.layout == true
            and P.ch.notes == nil and P.ch.turns == nil and P.ch.weight == nil and P.ch.style == nil, true,
            "again-labels: a book without the numbers in its margin: they are offered, with the side margins they need")
        shown = {}
        eq(QS.askSetUpAgain(P.x), "asked", "again-labels: the row asks")
        eq(shown[1] and shown[1].text, "Set up as a new Quran book:\n\n" .. P.B .. P.LINE .. "\n"
            .. P.B .. "side margins: 10" .. P.A .. "16\n\nKOReader lays the book out again.",
            "again-labels: its question names the page numbers with KOReader's own name, then the margins")
        P.events = {}
        eq(QS.setUpAgain(P.x, P.ch), "set", "again-labels: set without opening the book again")
        eq(P.x.ui.pagemap.show_page_labels == true and P.x.ui.doc_settings._d.pagemap_show_page_labels == true, true,
            "again-labels: the numbers are switched on and saved with the book")
        eq(P.x.ui.pagemap.resets == 1 and P.x.ui.pagemap.updates == 1, true, "again-labels: KOReader's margin layer is built anew, as its own row does")
        eq(table.concat(P.events, ","), "onSetPageHorizMargins", "again-labels: and the side margins go to KOReader in one step")
        eq(QS.setupState(P.x), false, "again-labels: then nothing is left to do")
        P.x = P.open({ shown = false, sides = { 16, 16 } })
        P.ch = QS.setupState(P.x)
        eq(type(P.ch) == "table" and P.ch.labels == true and P.ch.layout == nil and P.ch.sides_to == nil, true,
            "again-labels: margins that hold them already: the numbers alone, nothing is laid out")
        shown = {}
        QS.askSetUpAgain(P.x)
        eq(shown[1] and shown[1].text, "Set up as a new Quran book:\n\n" .. P.B .. P.LINE,
            "again-labels: and the question does not speak of a layout")
        P.events = {}
        eq(QS.setUpAgain(P.x, P.ch) == "set" and P.x.ui.pagemap.show_page_labels == true and #P.events == 0, true,
            "again-labels: switched on, with no event that lays the book out")
        eq(QS.setupState(P.open({ shown = true })), false, "again-labels: a book that shows them, with margins that hold them: nothing")
        eq(QS.setupState(P.open({ has = false, sides = { 10, 10 } })), false,
            "again-labels: a book without page numbers: nothing, and no wider margins")
        eq(QS.setupState(P.open({ print = false, shown = false, sides = { 10, 10 } })), false,
            "again-labels: pages KOReader counts out itself are not a print's: not offered")
        eq(QS.setupState(P.open({ synthetic = 1500, shown = false, sides = { 10, 10 } })), false,
            "again-labels: nor where the reader chose such pages over the book's own")
        -- what the numbers need cannot be worked out: they are not
        -- offered, and no margin is changed on their account
        P.keep_font2 = package.loaded["ui/font"]
        package.loaded["ui/font"] = { getFace = function() error("no font") end }
        eq(QS.setupState(P.open({ shown = false, sides = { 10, 10 } })), false,
            "again-labels: where the margin the numbers need cannot be worked out, they are not offered")
        P.ch = QS.setupState(P.open({ shown = false, sides = { 16, 16 } }))
        eq(type(P.ch) == "table" and P.ch.labels == nil, true,
            "again-labels: nor beside another change (here the margins a book without numbers would get)")
        package.loaded["ui/font"] = P.keep_font2
        P.st = QS.pagesState(P.open({}))
        eq(type(P.st) == "table" and P.st.print == true and P.st.margin == true and P.st.use == false, true,
            "setup-pages: the state says whether the numbers are a print's")

        -- the guard's help names it
        P.item = QS.menuItem(P.open({}))
        P.help = ""
        for _i, row in ipairs(P.item.sub_item_table) do
            if row.text == "Set up new Quran books automatically" then P.help = row.help_text end
        end
        eq(P.help:find(P.B .. "Show stable page numbers in margin: on", 1, true) ~= nil, true,
            "setup-menu: the guard's help lists the page numbers, by KOReader's name")

        package.loaded["device"], package.loaded["ui/font"] = P.dev, P.font
        package.loaded["ui/widget/textwidget"], package.loaded["ui/data/creoptions"] = P.tw, P.opts
        package.loaded["apps/reader/modules/readerpagemap"], package.loaded["ui/bidi"] = P.pm, P.bd
        package.loaded["ffi/archiver"], G_reader_settings = P.arch, P.grs
        shown = {}
    end
    -- 2026-11-21: the Setup menu's page turns row and "Set this book up
    -- again", with stand-ins for KOReader's screen, font faces and text
    -- widths (a Clara, as for the margins row), its reader view and the
    -- reader's defaults. One local table: the main chunk is near Lua's
    -- limit of locals.
    do
        local T = { dev = package.loaded["device"], font = package.loaded["ui/font"],
            tw = package.loaded["ui/widget/textwidget"], grs = G_reader_settings,
            bd = package.loaded["ui/bidi"], events = {}, upd = 0, closed = 0,
            B = "\226\128\162 ", A = " \226\134\146 ", HEAD = "Set up as a new Quran book:\n\n",
            LAYOUT = "\n\nKOReader lays the book out again." }
        T.scale = function(m) return math.ceil(m * 1072 / 600) end
        package.loaded["device"] = { screen = { scaleBySize = function(_, m) return T.scale(m) end } }
        package.loaded["ui/font"] = { getFace = function(_, _name, size)
            return { size = size, ftsize = { getHeightAndAscender = function() return T.scale(size) * 1.362, T.scale(size) end } }
        end }
        package.loaded["ui/widget/textwidget"] = { new = function(_, o)
            return { getWidth = function() return o.text == " " and 7 or 15 end, free = function() end }
        end }
        package.loaded["ui/bidi"] = { mirroredUILayout = function() return T.mirrored == true end }
        G_reader_settings = { readSetting = function(_, k) return T.G and T.G[k] end }
        shown = {}
        newSession()
        local q, c = reader(1, 1, { state = "ok" }, false)
        q.ui.view = { inverse_reading_order = true }
        T.cfg = q.ui.document.configurable
        T.cfg.t_page_margin, T.cfg.b_page_margin, T.cfg.h_page_margins, T.cfg.font_base_weight = 15, 15, { 10, 10 }, 0
        q.ui.handleEvent = function(_, ev)
            T.events[#T.events + 1] = ev
            if ev.handler == "onToggleReadingOrder" then q.ui.view.inverse_reading_order = ev.args[1] end
            if ev.handler == "onSetFontBaseWeight" then T.cfg.font_base_weight = ev.args[1] end
        end
        T.handlers = function()
            local h = {}
            for _i, e in ipairs(T.events) do h[#h + 1] = e.handler end
            return table.concat(h, ",")
        end
        T.um = { updateItems = function() T.upd = T.upd + 1 end, closeMenu = function() T.closed = T.closed + 1 end }
        T.item = QS.menuItem(q)
        T.turns, T.again = T.item.sub_item_table[4], T.item.sub_item_table[8]
        eq(T.item.sub_item_table[3].text_func():find("^Margins") ~= nil
            and T.item.sub_item_table[9].text == "Set up new Quran books automatically", true,
            "setup-menu: the page turns row and the new row stand between the margins and the guard's switch")
        -- the page turns row
        eq(T.turns.text_func(), "Page turns: right to left", "setup-turns: a book that turns right to left says so")
        eq(T.turns.enabled_func(), true, "setup-turns: live in a Quran book")
        T.turns.callback(T.um)
        eq(T.handlers() == "onToggleReadingOrder" and T.events[1].args[1] == false, true,
            "setup-turns: a tap sends KOReader's own event: the switch off, left to right")
        eq(T.turns.text_func(), "Page turns: left to right", "setup-turns: then it reads left to right")
        eq(T.upd, 1, "setup-turns: the row is drawn anew")
        T.turns.callback(T.um)
        eq(T.events[2].args[1] == true and T.turns.text_func() == "Page turns: right to left", true,
            "setup-turns: and a second tap turns them back")
        T.mirrored = true
        eq(T.turns.text_func(), "Page turns: left to right",
            "setup-turns: in a mirrored interface the same switch turns left to right")
        T.turns.callback(T.um)
        eq(T.events[3].args[1] == false and T.turns.text_func() == "Page turns: right to left", true,
            "setup-turns: and a tap there sets it off for right to left")
        T.mirrored = false
        q.ui.view.inverse_reading_order = true
        eq(#shown, 0, "setup-turns: the plugin adds no message (KOReader shows its own short note)")
        eq(T.turns.help_text:find("Taps and gestures > Page turns", 1, true) ~= nil, true,
            "setup-turns: the help says where KOReader's own switch is")
        -- "Set this book up again"
        T.events = {}
        eq(T.again.text_func(), "Set this book up again", "again: the row's text")
        eq(T.again.enabled_func(), true, "again: live in a Quran book")
        T.again.callback(T.um)
        eq(#shown == 1 and shown[1].text, "This book is set up as a new Quran book would be.\nNothing to do.",
            "again: a book as a new one would be: nothing to do")
        eq(#T.events, 0, "again: and nothing is sent")
        -- the bar's font size went from 13 to 20 (the question raised the
        -- margin to 38) and back to 13
        q.settings._d.show_header_overlay = true
        T.cfg.t_page_margin = 38
        shown = {}
        T.again.callback(T.um)
        T.box = shown[1]
        eq(T.box and T.box.text, T.HEAD .. T.B .. "top margin: 38" .. T.A .. "28" .. T.LAYOUT,
            "again: a top margin larger than the bar needs now: 38 to 28, and a layout")
        eq(T.box.ok_text .. "|" .. T.box.cancel_text, "Set up|Cancel", "again: the two buttons")
        T.box.cancel_button()   -- Cancel: the box is closed and nothing else happens
        eq(#T.events, 0, "again: nothing is set before the answer")
        T.upd = 0
        T.box.ok_callback()
        eq(T.handlers() == "onSetPageTopAndBottomMargin" and T.events[1].args[1][1] == 28
            and T.events[1].args[1][2] == 15, true, "again: Set up lowers it to 28, one event, the bottom as it was")
        eq(T.cfg.t_page_margin, 28, "again: into the book's options, so it is saved")
        eq(T.upd, 1, "again: the menu's rows are drawn anew")
        eq(T.closed, 0, "again: and the menu stays open")
        eq(q.ui.doc_settings._d.quran_style_guard.state, "fixed", "again: the mark says fixed")
        eq(q.ui.doc_settings._d.quran_style_guard.notice, nil, "again: and owes no notice")
        eq(QS.setupState(q), false, "again: then nothing is left to do")
        -- the weight by hand, a top margin, page numbers switched on, the
        -- page turns switched to left to right: one batch for the layout
        T.events = {}
        q.ui.pagemap = { has_pagemap = true, show_page_labels = true, label_font_size = 14 }
        T.cfg.t_page_margin, T.cfg.font_base_weight = 40, 1
        q.ui.view.inverse_reading_order = false
        shown = {}
        T.again.callback(T.um)
        eq(shown[1] and shown[1].text, T.HEAD
            .. T.B .. "font weight: +1" .. T.A .. "0\n"
            .. T.B .. "top margin: 40" .. T.A .. "28\n"
            .. T.B .. "side margins: 10" .. T.A .. "16\n"
            .. T.B .. "page turns: right to left" .. T.LAYOUT,
            "again: weight, margins and page turns listed, in the notice's order")
        shown[1].ok_callback()
        eq(T.handlers(),
            "onToggleReadingOrder,onBatchedUpdate,onSetFontBaseWeight,onSetPageHorizMargins,onSetPageTopAndBottomMargin,onBatchedUpdateDone",
            "again: the weight and both margins in ONE batch (one layout), the page turns beside it")
        eq(T.events[3].args[1] == 0 and T.events[4].args[1][1] == 16 and T.events[5].args[1][1] == 28
            and T.events[5].args[1][2] == 15, true, "again: weight 0, sides 16, top 28, the bottom as it was")
        eq(q.ui.doc_settings._d.copt_font_base_weight, 0, "again: the weight is saved with the book")
        eq(SG.same(T.cfg.h_page_margins, { 16, 16 }) and T.cfg.font_base_weight == 0
            and q.ui.view.inverse_reading_order == true, true, "again: the book now has them all")
        eq(QS.setupState(q), false, "again: and nothing is left to do")
        -- page turns alone: no layout line
        q.ui.view.inverse_reading_order = false
        shown = {}
        T.events = {}
        T.again.callback(T.um)
        eq(shown[1] and shown[1].text, T.HEAD .. T.B .. "page turns: right to left",
            "again: page turns alone: listed without a layout")
        shown[1].ok_callback()
        eq(T.handlers(), "onToggleReadingOrder", "again: and only KOReader's page turn event is sent")
        -- the weight and one margin: in one batch too (one layout, not two)
        T.cfg.t_page_margin, T.cfg.font_base_weight = 40, 1
        shown = {}
        T.events = {}
        T.again.callback(T.um)
        shown[1].ok_callback()
        eq(T.handlers(), "onBatchedUpdate,onSetFontBaseWeight,onSetPageTopAndBottomMargin,onBatchedUpdateDone",
            "again: the weight and the top margin alone go in one batch as well")
        -- the weight alone: one event, nothing to batch
        T.cfg.font_base_weight = 1
        shown = {}
        T.events = {}
        T.again.callback(T.um)
        eq(shown[1] and shown[1].text, T.HEAD .. T.B .. "font weight: +1" .. T.A .. "0" .. T.LAYOUT,
            "again: with a weight set by hand the row offers 0")
        shown[1].ok_callback()
        eq(T.handlers(), "onSetFontBaseWeight", "again: the weight alone: KOReader's one event")
        -- the reader's default margins; page numbers and the bar off: lowered
        T.G = { copt_t_page_margin = 20, copt_h_page_margins = { 12, 12 } }
        q.settings._d.show_header_overlay = nil
        q.ui.pagemap.show_page_labels = false
        shown = {}
        T.events = {}
        T.again.callback(T.um)
        eq(shown[1] and shown[1].text, T.HEAD .. T.B .. "top margin: 28" .. T.A .. "20\n"
            .. T.B .. "side margins: 16" .. T.A .. "12" .. T.LAYOUT,
            "again: the bar and the page numbers off: back to the reader's default margins")
        shown[1].ok_callback()
        eq(T.handlers(), "onBatchedUpdate,onSetPageHorizMargins,onSetPageTopAndBottomMargin,onBatchedUpdateDone",
            "again: both margins in one batch")
        T.G = { copt_h_page_margins = { 12, 20 } }
        eq(QS.setupState(q).sides_to[2], 20, "again: an unequal default pair is what a new book gets")
        T.G = nil
        -- the reader left the book between the question and the answer
        T.cfg.t_page_margin = 40
        shown = {}
        T.events = {}
        T.again.callback(T.um)
        T.doc = q.ui.document
        q.ui.document = { file = "/books/other.epub", configurable = {} }
        shown[1].ok_callback()
        eq(#T.events, 0, "again: an answer after the reader left that book sets nothing")
        q.ui.document = T.doc
        -- style off: everything into the book's options and settings, the
        -- menu closed, one reopen, no notice afterwards
        T.cfg.embedded_css, T.cfg.font_base_weight, T.cfg.b_page_margin = 0, -0.5, 20
        T.cfg.sync_t_b_page_margins = 1
        T.cfg.h_page_margins = { 16, 20 }
        q.ui.view.inverse_reading_order = false
        shown = {}
        T.events = {}
        T.upd, T.closed = 0, 0
        T.again.callback(T.um)
        eq(shown[1] and shown[1].text, T.HEAD
            .. T.B .. "style and fonts: on\n"
            .. T.B .. "font weight: -0.5" .. T.A .. "0\n"
            .. T.B .. "top margin: 40" .. T.A .. "15\n"
            .. T.B .. "side margins: 16 and 20" .. T.A .. "10\n"
            .. T.B .. "page turns: right to left" .. T.LAYOUT,
            "again: style off: everything listed, unequal sides named both")
        shown[1].ok_callback()
        eq(T.closed, 1, "again: the menu is closed before the book is opened again")
        eq(T.handlers(), "onToggleReadingOrder", "again: only the page turns go as an event (the view saves them at closing)")
        eq(T.cfg.embedded_css == 1 and T.cfg.embedded_fonts == 1 and T.cfg.font_base_weight == 0
            and T.cfg.t_page_margin == 15 and SG.same(T.cfg.h_page_margins, { 10, 10 }), true,
            "again: style, weight and margins are in the book's options")
        T.d = q.ui.doc_settings._d
        eq(T.d.copt_embedded_css == 1 and T.d.copt_embedded_fonts == 1 and T.d.copt_font_base_weight == 0
            and T.d.copt_t_page_margin == 15 and SG.same(T.d.copt_h_page_margins, { 10, 10 }), true,
            "again: and in its settings")
        eq(T.d.copt_h_page_margins ~= T.cfg.h_page_margins, true, "again: as tables of their own")
        eq(T.cfg.sync_t_b_page_margins == 0 and T.d.copt_sync_t_b_page_margins == 0, true,
            "again: Sync T/B switched off, the top and bottom now differ (as KOReader does)")
        eq(T.cfg.b_page_margin, 20, "again: the bottom margin is not touched")
        eq(c.reloaded, 0, "again: the reopen waits for the next tick")
        runTicks()
        eq(c.reloaded, 1, "again: the book is opened again once")
        eq(T.d.quran_style_guard.state == "fixed" and T.d.quran_style_guard.notice == nil, true,
            "again: the mark says fixed and owes no notice")
        shown = {}
        QS.onReaderReady(q); runTicks()
        eq(#shown, 0, "again: the next opening says nothing")
        -- no Quran book open
        q._is_quran_book = false
        eq(T.turns.text_func(), "Page turns (open a Quran book)", "setup-turns: outside a Quran book it says why")
        eq(T.turns.enabled_func(), false, "setup-turns: and is greyed out")
        eq(T.again.text_func(), "Set this book up again (open a Quran book)", "again: outside a Quran book it says why")
        eq(T.again.enabled_func(), false, "again: and is greyed out")
        eq(QS.setupState(q), nil, "again: no state without a Quran book")
        eq(QS.askSetUpAgain(q), false, "again: and nothing is asked")
        eq(QS.setUpAgain(q, nil), false, "again: nor set")
        eq(QS.turnsState(q), nil, "setup-turns: no state either")
        q._is_quran_book = true
        q.ui.view = nil
        eq(QS.turnsState(q), nil, "setup-turns: without a reader view there is nothing to show")
        eq(QS.setTurns(q, true), false, "setup-turns: nor to set")
        -- the rows are one menu line each; no em dash anywhere
        T.dash, T.long = false, 0
        for _i, t in ipairs({ "Page turns: right to left", "Page turns: left to right",
                "Page turns (open a Quran book)", "Set this book up again (open a Quran book)",
                T.turns.help_text, T.again.help_text, T.item.sub_item_table[9].help_text, T.item.help_text }) do
            if t:find("\226\128\148", 1, true) then T.dash = true end
        end
        for _i, t in ipairs({ "Page turns (open a Quran book)", "Set this book up again (open a Quran book)" }) do
            local n = select(2, t:gsub("[^\128-\191]", ""))
            if n > T.long then T.long = n end
        end
        eq(T.dash, false, "setup-turns: no em dash in the rows or their help")
        eq(T.long <= 48, true, "setup-turns: the longest new row is short enough for one menu line (" .. T.long .. ")")
        eq(T.item.sub_item_table[9].help_text:find(T.B .. "page turns: right to left", 1, true) ~= nil, true,
            "setup-menu: the guard's help names the page turns")
        package.loaded["device"], package.loaded["ui/font"] = T.dev, T.font
        package.loaded["ui/widget/textwidget"], package.loaded["ui/bidi"] = T.tw, T.bd
        G_reader_settings = T.grs
    end
    UIMg.show, UIMg.nextTick = saved_show, saved_tick

    -- wired into the plugin
    eq(src:find("function Quran:onDocSettingsLoad(doc_settings, document)", 1, true) ~= nil, true,
        "guard-wire: the plugin listens before a book is loaded")
    eq(src:find("pcall(setup.beforeLoad, self, doc_settings, document)", 1, true) ~= nil, true,
        "guard-wire: a fault in the guard cannot stop a book from opening")
    do
        -- KOReader's own docsettingtweak plugin answers the
        -- DocSettingsLoad event and stops it there, and on Kobo and
        -- Kindle it comes before this plugin. So the early check also
        -- runs from init, where the book's settings exist and nothing
        -- has read them yet (found by the review, 2026-11-11).
        local init_a = src:find("function Quran:init()", 1, true)
        local init_b = src:find("\nend\n", init_a, true)
        local opened = src:find("self.settings = LuaSettings:open", init_a, true)
        local call = src:find("self:onDocSettingsLoad(self.ui.doc_settings, self.ui.document)", init_a, true)
        eq(opened ~= nil and call ~= nil and opened < call and call < init_b, true,
            "guard-wire: the early check also runs from init, once the plugin's own settings are open")
        local guard = src:find("if self.ui.document and self.ui.doc_settings then", init_a, true)
        eq(guard ~= nil and guard < call, true,
            "guard-wire: and only when a book is being opened (not in the file browser)")
    end
    do
        local rr = src:find("function Quran:onReaderReady()", 1, true)
        local det = src:find("self._is_quran_book = self:_detectQuranBook()", rr, true)
        local call = src:find("pcall(setup.onReaderReady, self)", rr, true)
        eq(det ~= nil and call ~= nil and det < call, true,
            "guard-wire: the later check runs after the book detection")
        -- a reopen is on its way: this opening must not consume the
        -- pending go-to or put the restore offer on screen
        local stop = src:find('elseif res == "reopening" then', rr, true)
        local goto_i = src:find('readSetting("quran_pending_goto")', rr, true)
        local restore = src:find("self:_checkOldSidecar()", rr, true)
        eq(stop ~= nil and goto_i ~= nil and restore ~= nil
            and call < stop and stop < goto_i and stop < restore, true,
            "guard-wire: before a reopen, the pending go-to and the restore offer are left to the new opening")
        eq(src:sub(stop, stop + 60):find("return", 1, true) ~= nil, true,
            "guard-wire: by returning from the start-up at that point")
    end
    eq(src:find("pcall(function() return setup and setup.menuItem(self) end)", 1, true) ~= nil
        and src:find("table.insert(menu_items.quran.sub_item_table, setup_row)", 1, true) ~= nil,
        true, "guard-wire: the Setup row is added to the Quran menu, and a fault in it cannot take the menu down")
end

-- 2026-12-11: Setup asks quran_book.lua whether a book is ours (task
-- plugin-detection): before loading by the tag KOReader saved for a book
-- it opened before, else by a look inside the file (the tag, or our
-- subject and publisher); after loading by the plugin's detection
-- (quran._our_book). The cases where the rule before differs (a subject
-- line "Quran" alone was ours, and so was a book known only by its juz
-- entries) failed on the code from before.
do
    local S = { QS = dofile(PLUGIN_DIR .. "/quran_setup.lua"), opens = 0,
        keep_arch = package.loaded["ffi/archiver"], keep_grs = G_reader_settings }
    function S.settings(init)
        local d = {}
        for k, v in pairs(init or {}) do d[k] = v end
        return { _d = d,
            readSetting = function(_, k) return d[k] end,
            saveSetting = function(_, k, v) d[k] = v end,
            isFalse = function(_, k) return d[k] == false end,
            isTrue = function(_, k) return d[k] == true end,
            flush = function() end }
    end
    -- KOReader's archive reader, serving one package file and counting the
    -- looks inside
    function S.archive(pkg)
        local R = {}
        R.__index = R
        function R.new(cls) return setmetatable({ seen = {}, i = 0 }, cls) end
        function R.open() S.opens = S.opens + 1 return true end
        function R.iterate(self)
            local files = { { "META-INF/container.xml", '<rootfile full-path="OEBPS/package.opf"/>' },
                            { "OEBPS/package.opf", pkg } }
            self.i = 0
            return function()
                self.i = self.i + 1
                local f = files[self.i]
                if not f then return nil end
                self.seen[f[1]] = f[2]
                return { path = f[1] }
            end
        end
        function R.extractToMemory(self, p) return self.seen[p] end
        function R.close() end
        return { Reader = R }
    end
    -- the reader's defaults: style and fonts off for a new book (what the
    -- guard is for); page turns, notes and page numbers as wanted already
    G_reader_settings = { readSetting = function(_, k)
        if k == "copt_embedded_css" or k == "copt_embedded_fonts" then return 0 end
        if k == "inverse_reading_order" or k == "hide_nonlinear_flows" or k == "pagemap_show_page_labels" then
            return true
        end
    end }
    -- before loading: does the guard switch the book's style on? `saved`:
    -- what KOReader saved of a book it opened before (nil: a new book)
    function S.load(saved, pkg)
        package.loaded["ffi/archiver"] = S.archive(pkg)
        local ds = S.settings({ doc_props = saved })
        S.QS.beforeLoad({ settings = S.settings() }, ds, { file = "/books/b.epub", info = { has_pages = false } })
        return ds._d.copt_embedded_css == 1
    end
    S.TODAY = '<dc:identifier id="bookid">urn:uuid:605b38ed-a1d8-5fee-8500-f3b766b8ab7c</dc:identifier>'
        .. '<dc:identifier>urn:quran-ebook:quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih</dc:identifier>'
        .. '<dc:publisher>quran-ebook</dc:publisher><dc:subject>Quran</dc:subject>'
    S.V010 = '<dc:identifier id="bookid">urn:uuid:d5111c45-aeb7-57a4-99af-c37921c8639a</dc:identifier>'
        .. '<dc:publisher>quran-ebook</dc:publisher><dc:subject>Quran</dc:subject>'
    S.OTHER = '<dc:identifier>urn:isbn:9780000000002</dc:identifier>'
        .. '<dc:publisher>Dar al-Kitab</dc:publisher><dc:subject>Quran</dc:subject>'
    eq(S.load(nil, S.TODAY), true, "setup-ours: a new book of today is set up before loading")
    eq(S.load(nil, S.V010), true, "setup-ours: a new book of v0.10.0 too (our subject and publisher)")
    eq(S.load(nil, S.OTHER), false,
        "setup-ours: another publisher's new book with the subject Quran keeps the reader's settings")
    eq(S.load(nil, '<dc:identifier>urn:quran-ebook:quran_warsh-uthmani_kfgqpc_flow_ar</dc:identifier>'), true,
        "setup-ours: a new book with our tag and no subject is set up (the tag decides)")
    eq(S.load(nil, '<dc:publisher>quran-ebook</dc:publisher>'
        .. '<dc:identifier opf:scheme="QURAN-EBOOK">quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih</dc:identifier>'
        .. '<dc:subject>Quran</dc:subject>'), true, "setup-ours: a book Calibre converted to EPUB 2 is set up")
    S.opens = 0
    eq(S.load({ identifiers = "urn:uuid:605b38ed\nurn:quran-ebook:quran_hafs-uthmani_kfgqpc_ayah-inline_ar-en-sahih",
        keywords = "Quran" }, S.OTHER), true, "setup-ours: a book of today opened before is known by its saved tag")
    eq(S.opens, 0, "setup-ours: without a look inside its file")
    eq(S.load({ keywords = "Quran" }, S.V010), true,
        "setup-ours: a book of v0.10.0 opened before is set up after a look inside its file")
    eq(S.opens, 1, "setup-ours: one look, for its publisher")
    eq(S.load({ keywords = "Quran" }, S.OTHER), false,
        "setup-ours: another publisher's book with the subject Quran, opened before, keeps the reader's settings")
    S.opens = 0
    eq(S.load({ keywords = "Quranic studies" }, S.V010), false, "setup-ours: a book about the Quran is left alone")
    eq(S.opens, 0, "setup-ours: without a look inside its file")
    -- after loading: a book with its style on that the guard meets for the
    -- first time is remembered when it is ours, and left alone otherwise
    function S.ready(our_book, props)
        local q = { _is_quran_book = true, _our_book = our_book, settings = S.settings(),
            ui = { document = { file = "/books/b.epub", configurable = { embedded_css = 1, embedded_fonts = 1 } },
                   doc_settings = S.settings(), doc_props = props } }
        S.QS.onReaderReady(q)
        return q.ui.doc_settings._d.quran_style_guard ~= nil
    end
    -- (which books the detection knows as ours: the detect-* checks)
    eq(S.ready(true, { keywords = "Quran" }), true, "setup-ready: a book the detection knows as ours is the guard's")
    eq(S.ready(false, { keywords = "Quran", description = "The Noble Quran" }), false,
        "setup-ready: a book the detection knows as not ours is left alone, though its metadata names the Quran")
    eq(S.ready(nil, {}), false, "setup-ready: a book the detection did not read is left alone")
    eq(S.ready(true, { keywords = "Fiction" }), true,
        "setup-ready: the detection's answer decides, not KOReader's copy of the metadata (which the reader can edit)")
    package.loaded["ffi/archiver"] = S.keep_arch
    G_reader_settings = S.keep_grs
end

-- 2026-11-11: gestures for the plugin's actions (quran_gestures.lua),
-- modelled on KOAssistant's gesture picker
do
    package.preload["ui/widget/notification"] = package.preload["ui/widget/notification"]
        or function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/confirmbox"] = package.preload["ui/widget/confirmbox"]
        or function() return { new = function(_, o) return o end } end
    package.preload["ui/widget/buttondialog"] = package.preload["ui/widget/buttondialog"]
        or function() return { new = function(_, o) return o end } end
    local QG = dofile(PLUGIN_DIR .. "/quran_gestures.lua")

    -- the copy of KOReader's gesture slots
    local ids, n_slots = {}, 0
    local reader_only = {}
    for _i, section in ipairs(QG.SECTIONS) do
        eq(type(section.label) == "string" and section.label ~= "", true,
            "gestures: section " .. section.key .. " has a label")
        for _j, slot in ipairs(section.slots) do
            if ids[slot.id] then harness.fail("gestures: duplicate slot id " .. slot.id) end
            ids[slot.id] = section.key
            n_slots = n_slots + 1
            if type(slot.label) ~= "string" or slot.label == "" then
                harness.fail("gestures: slot without a label " .. slot.id)
            end
            if slot.reader_only then reader_only[#reader_only + 1] = slot.id end
        end
    end
    eq(n_slots >= 70, true, "gestures: the whole list, not a shortlist (" .. n_slots .. ")")
    table.sort(reader_only)
    do
        local fh = io.open(KO_DIR .. "/plugins/gestures.koplugin/main.lua", "r")
        if fh then
            local gsrc = fh:read("*a"); fh:close()
            local block = gsrc:match("local gestures_list = {(.-)\n}")
            eq(block ~= nil, true, "gestures-copy: KOReader's gesture list found")
            local theirs, n_theirs = {}, 0
            for id in block:gmatch("\n%s*([%w_]+)%s*=") do
                if id ~= "multiswipe" then theirs[id] = true; n_theirs = n_theirs + 1 end
            end
            local missing, extra = {}, {}
            for id in pairs(theirs) do if not ids[id] then missing[#missing + 1] = id end end
            for id in pairs(ids) do if not theirs[id] then extra[#extra + 1] = id end end
            table.sort(missing); table.sort(extra)
            eq(table.concat(missing, ","), "", "gestures-copy: no KOReader slot is missing here")
            eq(table.concat(extra, ","), "", "gestures-copy: no slot here that KOReader lacks")
            eq(n_slots, n_theirs, "gestures-copy: the same number of slots")
            local items = gsrc:match("local section_items = {(.-)\n}")
            eq(items ~= nil, true, "gestures-copy: KOReader's sections found")
            local wrong = {}
            for key, body in items:gmatch("\n%s*([%w_]+)%s*=%s*{(.-)}") do
                for id in body:gmatch('"([%w_]+)"') do
                    if ids[id] ~= key then wrong[#wrong + 1] = id end
                end
            end
            eq(table.concat(wrong, ","), "", "gestures-copy: every slot sits in KOReader's section")
            local ro = gsrc:match("local reader_only = {(.-)}")
            eq(ro ~= nil, true, "gestures-copy: KOReader's reader-only slots found")
            local theirs_ro = {}
            for id in ro:gmatch("([%w_]+)%s*=%s*true") do theirs_ro[#theirs_ro + 1] = id end
            table.sort(theirs_ro)
            eq(table.concat(reader_only, ","), table.concat(theirs_ro, ","),
                "gestures-copy: the same slots are reader-only")
            -- KOReader's own gesture menu: the row of the double-tap
            -- section is live only in a book and only with double taps on
            local dt = gsrc:find("text = section_titles.double_tap,", 1, true)
            local cond = dt and gsrc:find(
                "return not self.is_docless and self.ui.disable_double_tap ~= true", dt, true)
            eq(dt ~= nil and cond ~= nil and cond - dt < 200, true,
                "gestures-copy: KOReader's menu offers double taps only in books and only when enabled")
            local mt = gsrc:find("if self.has_multitouch then", 1, true)
            eq(mt ~= nil and gsrc:find("section_titles.two_finger_tap", mt, true) ~= nil
                and gsrc:find("section_titles.two_finger_rotation", mt, true) ~= nil, true,
                "gestures-copy: KOReader's menu offers the two-finger sections only with multitouch")
            eq(gsrc:find('G_reader_settings:isTrue("multiswipes_enabled")', 1, true) ~= nil, true,
                "gestures-copy: multiswipes still hang on KOReader's multiswipes_enabled switch")
            eq(gsrc:find('G_reader_settings:isTrue("ignore_hold_corners")', 1, true) ~= nil, true,
                "gestures-copy: corner long-presses still hang on KOReader's ignore_hold_corners switch")
        else
            harness.skip("gestures-copy tests (no KOReader here; the copy is taken as read)")
        end
    end

    eq(QG.sectionOf("tap_right_bottom_corner").key, "tap_corner", "gestures: a slot knows its section")
    eq(QG.sectionOf("multiswipe_west_east").key, "multiswipes", "gestures: a multiswipe's section")
    eq(QG.sectionOf("no_such_gesture"), nil, "gestures: an unknown slot has no section")
    eq(QG.slotLabel("tap_right_bottom_corner"), "Tap bottom-right corner", "gestures: a slot's words")
    eq(QG.slotLabel("some_new_gesture"), "some new gesture", "gestures: an unknown slot is made readable")
    eq(QG.modeLabel("gesture_reader"), "in books", "gestures: the reader mode in words")
    eq(QG.modeLabel("gesture_fm"), "in the file browser", "gestures: the file browser mode in words")

    eq(QG.slotState(nil), "free", "gestures: an unset slot is free")
    eq(QG.slotState({}), "free", "gestures: an empty slot is free")
    eq(QG.slotState({ settings = { show_as_quickmenu = true } }), "free",
        "gestures: a slot holding only its settings is free")
    eq(QG.slotState({ toggle_bookmark = true }), "taken", "gestures: a slot with an action is taken")
    eq(select(2, QG.slotState({ a = true, b = true, settings = {} })), 2,
        "gestures: the settings table is not counted as an action")

    local tap = QG.sectionOf("tap_right_bottom_corner")
    local dbl = QG.sectionOf("double_tap_left_side")
    local two = QG.sectionOf("spread_gesture")
    local multi = QG.sectionOf("multiswipe_west_east")
    eq(QG.slotUsable(tap.slots[1], "gesture_reader"), true, "gestures: the top-left tap exists in books")
    eq(QG.slotUsable(tap.slots[1], "gesture_fm"), false, "gestures: but not in the file browser")
    eq(QG.slotUsable(tap.slots[4], "gesture_fm"), true, "gestures: the bottom-right tap exists in both")
    local env_all = { multitouch = true, isTrue = function() return true end,
                      nilOrTrue = function() return false end }
    local env_stock = { multitouch = true, isTrue = function() return false end,
                        nilOrTrue = function() return true end }
    eq(QG.sectionBlock(tap, "gesture_fm", env_stock), nil, "gestures: corner taps are always on offer")
    eq(QG.sectionBlock(dbl, "gesture_fm", env_all), "reader_only", "gestures: double taps only in books")
    eq(QG.sectionBlock(dbl, "gesture_reader", env_stock), "off",
        "gestures: double taps are off until KOReader's switch allows them")
    eq(QG.sectionBlock(dbl, "gesture_reader", env_all), nil, "gestures: double taps on offer once allowed")
    eq(QG.sectionBlock(multi, "gesture_reader", env_stock), "off", "gestures: multiswipes off by default")
    eq(QG.sectionBlock(multi, "gesture_reader", env_all), nil, "gestures: multiswipes on offer once enabled")
    eq(QG.sectionBlock(two, "gesture_reader", { multitouch = false }), "no_multitouch",
        "gestures: two-finger gestures need a multitouch screen")
    eq(QG.sectionBlock(two, "gesture_reader", env_stock), nil, "gestures: two-finger gestures with multitouch")
    eq(QG.sectionBlock(dbl, "gesture_reader", nil), "off", "gestures: with nothing known, double taps stay off")

    do
        local mode = {
            tap_right_bottom_corner = { quran_quick_panel = true },
            tap_top_left_corner = { settings = {} },
            tap_top_right_corner = {},
        }
        local free, total = QG.freeCount(tap, mode, "gesture_reader")
        eq(free .. "/" .. total, "3/4", "gestures: free slots of a section in books")
        free, total = QG.freeCount(tap, mode, "gesture_fm")
        eq(free .. "/" .. total, "1/2", "gestures: the file browser counts only the slots it has")
        free, total = QG.freeCount(tap, nil, "gesture_reader")
        eq(free .. "/" .. total, "4/4", "gestures: no data means all free")
    end
    eq(QG.plan(nil, "quran_goto_ayah"), "free", "gestures: a free slot is assigned on a tap")
    eq(QG.plan({ quran_goto_ayah = true }, "quran_goto_ayah"), "mine", "gestures: a slot of this action offers Remove")
    eq(QG.plan({ toggle_bookmark = true }, "quran_goto_ayah"), "taken", "gestures: another action's slot asks first")
    eq(QG.plan({ settings = {} }, "quran_goto_ayah"), "free", "gestures: settings alone do not take a slot")
    eq(QG.holder({}, function() return "Toggle bookmark" end), "Toggle bookmark",
        "gestures: the holder is named by KOReader's own words")
    eq(QG.holder({}, function() error("x") end), "taken", "gestures: a holder that cannot be named is taken")
    eq(QG.holder({}, nil), "taken", "gestures: no describer, still an answer")

    local data = {
        gesture_reader = {
            multiswipe_west_east = { quran_goto_ayah = true },
            tap_right_bottom_corner = { quran_goto_ayah = true, settings = { order = { "quran_goto_ayah" } } },
            some_new_gesture = { quran_goto_ayah = true },
            tap_top_right_corner = { toggle_bookmark = true },
            hold_bottom_left_corner = { quran_old_action = true },
        },
        gesture_fm = {
            tap_right_bottom_corner = { quran_goto_ayah = true },
            short_diagonal_swipe = { quran_browser = true, quran_old_action = true },
        },
        custom_multiswipes = {},
    }
    do
        local b = QG.bindingsFor(data, "quran_goto_ayah")
        local parts = {}
        for _i, x in ipairs(b) do parts[#parts + 1] = x.section:sub(9) .. ":" .. x.slot end
        eq(table.concat(parts, " "),
            "reader:tap_right_bottom_corner reader:multiswipe_west_east reader:some_new_gesture fm:tap_right_bottom_corner",
            "gestures: bindings in a steady order (books first, corners before multiswipes, unknown last)")
        eq(#QG.bindingsFor(data, "quran_surah_overview"), 0, "gestures: an unbound action has none")
        eq(#QG.bindingsFor(nil, "quran_goto_ayah"), 0, "gestures: no data, no bindings")
    end
    eq(QG.bindingsText(data, "quran_goto_ayah"),
        "Tap bottom-right corner (in books and in the file browser), Multiswipe \226\172\133 \226\158\161 (in books), some new gesture (in books)",
        "gestures: a gesture held in both modes is named once")
    eq(QG.bindingsText(data, "quran_browser"), "Short diagonal swipe (in the file browser)",
        "gestures: one binding in words")
    eq(QG.bindingsText(data, "quran_surah_overview"), nil, "gestures: no binding, no words")
    do
        local known = {}
        for _i, act in ipairs(QG.ACTIONS) do known[act.id] = true end
        eq(table.concat(QG.boundIds(data, "quran_", known), ","), "quran_old_action",
            "gestures: a gesture left on an action that no longer exists is found once")
        eq(#QG.boundIds(nil, "quran_", known), 0, "gestures: no data, no leftovers")
    end

    -- the actions mirror the plugin's registrations
    do
        local reg = {}
        package.loaded["dispatcher"].registerAction = function(_, name, opts) reg[name] = opts end
        dofile(PLUGIN_DIR .. "/quran_actions.lua").registerDispatcherActions()
        package.loaded["dispatcher"].registerAction = function() end
        local n_reg, listed = 0, {}
        for _name in pairs(reg) do n_reg = n_reg + 1 end
        local wrong = {}
        for _i, act in ipairs(QG.ACTIONS) do
            listed[act.id] = true
            local r = reg[act.id]
            if not r then
                wrong[#wrong + 1] = act.id .. " is not registered"
            elseif (r.general == true) ~= (act.fm == true) or act.reader ~= true then
                wrong[#wrong + 1] = act.id .. " has another reach"
            end
            if type(act.title) ~= "string" or act.title == "" then wrong[#wrong + 1] = act.id .. " has no title" end
        end
        for name in pairs(reg) do
            if not listed[name] then wrong[#wrong + 1] = name .. " is missing from the screen" end
        end
        eq(table.concat(wrong, "; "), "", "gestures: the screen lists exactly the registered actions, with their reach")
        eq(#QG.ACTIONS, n_reg, "gestures: as many rows as registered actions")
    end

    -- the one-tap offer
    do
        local s = QG.suggestion({ gesture_reader = {}, gesture_fm = {} })
        eq(#s, 2, "gestures-offer: a free corner in both modes offers both")
        eq(s[1].section .. ":" .. s[1].slot .. ":" .. s[1].action,
            "gesture_reader:tap_right_bottom_corner:quran_quick_panel",
            "gestures-offer: the quick panel on the bottom-right corner tap, books first")
        s = QG.suggestion({ gesture_reader = {},
            gesture_fm = { tap_right_bottom_corner = { koassistant_ai_settings = true } } })
        eq(#s, 1, "gestures-offer: a corner taken in the file browser is left alone there")
        eq(s[1].section, "gesture_reader", "gestures-offer: only the free mode is offered")
        s = QG.suggestion({
            gesture_reader = { tap_right_bottom_corner = { koassistant_quick_actions = true } },
            gesture_fm = { tap_right_bottom_corner = { koassistant_ai_settings = true } } })
        eq(#s, 0, "gestures-offer: a corner taken in both modes offers nothing")
        eq(#QG.suggestion(data), 0, "gestures-offer: once an action has a gesture the offer is gone")
        eq(#QG.suggestion(nil), 2, "gestures-offer: no data counts as free")
    end

    -- the writes
    local flushed = 0
    local function plugin(live_data, mode)
        local settings = { data = live_data, flush = function() flushed = flushed + 1 end }
        local ges = { settings = settings, ges_mode = mode or "gesture_reader",
                      gestures = live_data[mode or "gesture_reader"] }
        return { ui = { gestures = ges } }, ges
    end
    do
        local d = { gesture_reader = { tap_top_right_corner = { toggle_bookmark = true, other = true } } }
        local q, ges = plugin(d)
        local got, live = QG.access(q)
        eq(got == d and live == ges, true, "gestures-write: the live Gestures plugin's data is used")
        eq(QG.ready(d), true, "gestures-write: data with a section is ready")
        eq(QG.ready({}), false, "gestures-write: empty data is not ready")
        eq(QG.assign(q, "gesture_reader", "tap_top_right_corner", "quran_goto_ayah"), "live",
            "gestures-write: a live write applies at once")
        eq(d.gesture_reader.tap_top_right_corner.quran_goto_ayah, true, "gestures-write: the action is bound")
        eq(d.gesture_reader.tap_top_right_corner.toggle_bookmark, nil,
            "gestures-write: the slot's other actions are removed (one action per gesture here)")
        eq(flushed, 1, "gestures-write: written to disk")
        eq(QG.assign(q, "gesture_fm", "short_diagonal_swipe", "quran_browser"), "live",
            "gestures-write: the other mode can be written from here")
        eq(d.gesture_fm.short_diagonal_swipe.quran_browser, true, "gestures-write: a missing mode table is made")
        do
            -- a mode that had no table yet: the live Gestures plugin
            -- reads its actions from a table it holds, so it must be
            -- handed the new one
            local d2 = {}
            local q2, ges2 = plugin(d2)
            eq(ges2.gestures, nil, "gestures-write: (a Gestures plugin with no table for its mode)")
            QG.assign(q2, "gesture_reader", "pinch_gesture", "quran_browser")
            eq(ges2.gestures ~= nil and ges2.gestures == d2.gesture_reader, true,
                "gestures-write: a mode table made fresh is handed to the live Gestures plugin")
        end
        eq(QG.boundCount(q), 2, "gestures-write: two actions have a gesture")
        local removed
        package.loaded["dispatcher"]._removeFromOrder = function(sec, slot, id)
            removed = slot .. ":" .. id .. ":" .. tostring(sec == d.gesture_reader)
        end
        eq(QG.remove(q, "gesture_reader", "tap_top_right_corner", "quran_goto_ayah"), "live",
            "gestures-write: a live removal applies at once")
        eq(removed, "tap_top_right_corner:quran_goto_ayah:true",
            "gestures-write: KOReader's own order list is trimmed")
        package.loaded["dispatcher"]._removeFromOrder = nil
        eq(d.gesture_reader.tap_top_right_corner, nil,
            "gestures-write: an emptied slot goes back to unset, so the tap falls through again")
        d.gesture_reader.rotate_cw = { quran_goto_ayah = true, toggle_bookmark = true }
        QG.remove(q, "gesture_reader", "rotate_cw", "quran_goto_ayah")
        eq(d.gesture_reader.rotate_cw.toggle_bookmark, true, "gestures-write: another action on the slot is kept")
        eq(QG.remove(q, "gesture_reader", "pinch_gesture", "quran_goto_ayah"), "live",
            "gestures-write: removing from an unset slot is harmless")
    end
    do
        -- KOReader's Gestures plugin not loaded: the file is written, for the next start
        local saved_ls = package.loaded["luasettings"]
        local file_flushed, opened = 0, nil
        local store = { data = { gesture_reader = {} }, flush = function() file_flushed = file_flushed + 1 end }
        package.loaded["luasettings"] = { open = function(_, path) opened = path; return store end }
        local q = { ui = {} }
        eq(QG.assign(q, "gesture_reader", "pinch_gesture", "quran_browser"), "restart",
            "gestures-write: without the live plugin a write needs a restart")
        eq(opened ~= nil and opened:find("/gestures.lua", 1, true) ~= nil, true,
            "gestures-write: KOReader's own gestures file is the target")
        eq(store.data.gesture_reader.pinch_gesture.quran_browser, true, "gestures-write: the file data is changed")
        eq(file_flushed, 1, "gestures-write: and saved")
        eq(QG.remove(q, "gesture_reader", "pinch_gesture", "quran_browser"), "restart",
            "gestures-write: a removal needs a restart there too")
        package.loaded["luasettings"] = saved_ls
    end

    -- the screens, with stand-in dialogs
    local UIMg = require("ui/uimanager")
    local saved_show, saved_close = UIMg.show, UIMg.close
    local stack = {}
    UIMg.show = function(_, w) stack[#stack + 1] = w end
    UIMg.close = function(_, w)
        for i = #stack, 1, -1 do
            if stack[i] == w then table.remove(stack, i) end
        end
    end
    local function top() return stack[#stack] end
    local function rows(dialog)
        local t = {}
        for _i, row in ipairs(dialog.buttons or {}) do
            t[#t + 1] = (row[1].enabled == false and "[off] " or "") .. row[1].text
        end
        return t
    end
    local function tapRow(dialog, pattern)
        for _i, row in ipairs(dialog.buttons) do
            if row[1].text:find(pattern, 1, true) then return row[1].callback() end
        end
        harness.fail("gestures-screen: no row with " .. pattern)
    end
    local saved_grs = G_reader_settings
    G_reader_settings = { isTrue = function() return false end, nilOrTrue = function() return true end }
    package.loaded["dispatcher"].menuTextFunc = function() return "Toggle bookmark" end
    do
        local d = { gesture_reader = { tap_top_right_corner = { toggle_bookmark = true } }, gesture_fm = {} }
        local q = plugin(d)
        local left = 0
        QG.showScreen(q, function() left = left + 1 end)
        local r = rows(top())
        eq(top().title:find("Changes apply at once", 1, true) ~= nil, true,
            "gestures-screen: says that changes apply at once")
        eq(r[1], "Quick start: Tap bottom-right corner opens the quick panel",
            "gestures-screen: a fresh install gets the one-tap offer")
        eq(r[2], "Quran home: not set", "gestures-screen: the Quran home first, as in the Quran menu")
        eq(r[3], "Quick panel: not set", "gestures-screen: an action without a gesture says so")
        eq(#r, 1 + #QG.ACTIONS + 1, "gestures-screen: the offer, one row per action, Close")
        tapRow(top(), "Quick start")
        eq(d.gesture_reader.tap_right_bottom_corner.quran_quick_panel, true,
            "gestures-screen: the offer binds the quick panel in books")
        eq(d.gesture_fm.tap_right_bottom_corner.quran_quick_panel, true,
            "gestures-screen: and in the file browser")
        r = rows(top())
        eq(r[2], "Quick panel: Tap bottom-right corner (in books and in the file browser)",
            "gestures-screen: the screen comes back showing the new gesture, the offer gone")
        -- one action's own dialog
        tapRow(top(), "Go to ayah")
        r = rows(top())
        eq(top().title, "Gestures for: Go to ayah", "gestures-action: titled with the action")
        eq(table.concat(r, " | "),
            "Add a gesture (in books)\226\128\166 | Add a gesture (in the file browser)\226\128\166 | Back",
            "gestures-action: an action that works in both modes can get a gesture in each")
        -- the picker: sections
        tapRow(top(), "Add a gesture (in books)")
        r = rows(top())
        eq(r[1], "Tap corner: 2 of 4 free", "gestures-picker: free slots are counted per section")
        eq(r[4], "[off] Double tap (off in KOReader's gesture settings)",
            "gestures-picker: a section KOReader has switched off cannot be opened")
        eq(r[#r - 1], "[off] Multiswipes (off in KOReader's gesture settings)",
            "gestures-picker: multiswipes off by default")
        eq(top().title:find("Go to ayah (in books)", 1, true) ~= nil, true,
            "gestures-picker: the title names the action and the mode")
        -- the picker: slots, a taken one asks first
        tapRow(top(), "Tap corner")
        r = rows(top())
        eq(table.concat(r, " | "),
            "Tap top-left corner | Tap top-right corner: Toggle bookmark | Tap bottom-left corner"
            .. " | Tap bottom-right corner: Toggle bookmark | Back",
            "gestures-picker: a slot in use shows what holds it")
        tapRow(top(), "Tap top-right corner")
        eq(top().ok_text, "Replace", "gestures-picker: a taken slot asks before it is replaced")
        eq(d.gesture_reader.tap_top_right_corner.toggle_bookmark, true,
            "gestures-picker: nothing changes before the answer")
        top().cancel_callback()
        eq(rows(top())[1], "Tap corner: 2 of 4 free", "gestures-picker: saying no goes back to the sections")
        tapRow(top(), "Tap corner")
        tapRow(top(), "Tap top-left corner")
        eq(d.gesture_reader.tap_top_left_corner.quran_goto_ayah, true,
            "gestures-picker: a tap on a free slot assigns it")
        eq(stack[#stack - 1].text, "Gesture assigned: Tap top-left corner", "gestures-picker: and says so")
        eq(rows(top())[3], "Go to ayah: Tap top-left corner (in books)",
            "gestures-picker: the screen comes back with the new gesture")
        -- the same slot again: this action's own slot offers Remove
        tapRow(top(), "Go to ayah")
        eq(rows(top())[1], "Remove: Tap top-left corner (in books)",
            "gestures-action: a bound gesture gets a Remove row")
        tapRow(top(), "Add a gesture (in books)")
        tapRow(top(), "Tap corner")
        eq(rows(top())[1], "Tap top-left corner (this one)", "gestures-picker: this action's own slot is marked")
        tapRow(top(), "(this one)")
        eq(top().ok_text, "Remove", "gestures-picker: a tap on it offers Remove")
        top().ok_callback()
        eq(d.gesture_reader.tap_top_left_corner, nil, "gestures-picker: Remove unbinds it")
        -- the file browser picker: reader-only slots and sections drop out
        while #stack > 0 do stack[#stack] = nil end
        QG.show({ quran = q, action_id = "quran_goto_ayah", action_label = "Go to ayah",
                  section_key = "gesture_fm" })
        r = rows(top())
        eq(r[1], "Tap corner: 1 of 2 free", "gestures-picker: the file browser has two corner taps")
        eq(r[4], "[off] Double tap (only in books)", "gestures-picker: double taps are for books")
        tapRow(top(), "Tap corner")
        eq(table.concat(rows(top()), " | "),
            "Tap bottom-left corner | Tap bottom-right corner: Toggle bookmark | Back",
            "gestures-picker: reader-only slots are not offered in the file browser")
        -- callbacks run once
        while #stack > 0 do stack[#stack] = nil end
        local done_n, cancel_n = 0, 0
        QG.show({ quran = q, action_id = "quran_browser", action_label = "Explorer",
                  section_key = "gesture_reader",
                  on_done = function() done_n = done_n + 1 end,
                  on_cancel = function() cancel_n = cancel_n + 1 end })
        local first = top()
        tapRow(first, "Cancel")
        first.tap_close_callback()
        eq(cancel_n, 1, "gestures-picker: cancel is reported once")
        eq(done_n, 0, "gestures-picker: and nothing is reported as done")
        -- a leftover of an older plugin gets a row to remove it
        while #stack > 0 do stack[#stack] = nil end
        d.gesture_reader.rotate_ccw = { quran_old_action = true }
        QG.showScreen(q)
        r = rows(top())
        eq(r[#r - 1], "An action that no longer exists: Rotate counterclockwise (in books)",
            "gestures-screen: a gesture left on a gone action is listed")
        tapRow(top(), "An action that no longer exists")
        eq(table.concat(rows(top()), " | "), "Remove: Rotate counterclockwise (in books) | Back",
            "gestures-action: it can only be removed")
        tapRow(top(), "Remove")
        eq(d.gesture_reader.rotate_ccw, nil, "gestures-action: and Remove clears it")
        -- Close reports back to the Setup menu
        while #stack > 0 do stack[#stack] = nil end
        QG.showScreen(q, function() left = left + 1 end)
        tapRow(top(), "Close")
        eq(left, 1, "gestures-screen: closing the screen reports back")
        -- no gesture data at all: point at KOReader's own screen
        while #stack > 0 do stack[#stack] = nil end
        QG.showScreen(plugin({}))
        eq(top().text:find("Taps and gestures", 1, true) ~= nil, true,
            "gestures-screen: without KOReader's gesture data the reader is sent to KOReader's own screen")
    end
    package.loaded["dispatcher"].menuTextFunc = nil
    G_reader_settings = saved_grs
    UIMg.show, UIMg.close = saved_show, saved_close
end

-- 2026-11-19: the fonts of KOReader's note popup (quran_popupfont.lua).
-- The popup is drawn by another engine than the book: all text in Noto
-- Sans, Arabic, Bengali and Hindi letters from a fallback font, and two
-- Arabic signs as empty boxes. While a Quran book is open the plugin
-- wraps the runs of those scripts in spans and names KOReader's own
-- fonts for them.
do
    local fh = assert(io.open(PLUGIN_DIR .. "/quran_popupfont.lua", "r"))
    local psrc = fh:read("*a"); fh:close()
    local a = psrc:find("-- [popup-font]", 1, true)
    local b = psrc:find("-- [/popup-font]", 1, true)
    eq(a ~= nil and b ~= nil and a < b, true, "popup-font: helper block markers present")
    local PF = assert(loadstring(psrc:sub(a, b - 1)
        .. "\nreturn { SCRIPTS = SCRIPTS, decode = decode, kindOf = kindOf, wrapText = wrapText,"
        .. " markupEnd = markupEnd, wrap = wrapScripts, css = fontCss }\n"))()
    local S = PF.SCRIPTS
    local AR, BN, DV = '<span class="qpf-ar">', '<span class="qpf-bn">', '<span class="qpf-dv">'
    local function wrap(html) return (PF.wrap(html, S)) end
    local function names(html)
        local _h, list = PF.wrap(html, S)
        local t = {}
        for _i, sc in ipairs(list) do t[#t + 1] = sc.class end
        return table.concat(t, ",")
    end
    -- UTF-8
    eq(select(1, PF.decode("a", 1)), 0x61, "popup-font: an ASCII letter")
    eq(select(2, PF.decode("\216\167", 1)), 2, "popup-font: an Arabic letter is two bytes")
    eq(select(1, PF.decode("\216\167", 1)), 0x0627, "popup-font: alef")
    eq(select(1, PF.decode("\239\183\186", 1)), 0xFDFA, "popup-font: the sign of blessing is U+FDFA")
    eq(select(1, PF.decode("\240\159\152\128", 1)), 0x1F600, "popup-font: a four-byte character")
    eq(select(1, PF.decode("\255x", 1)), 0xFFFD, "popup-font: a byte that starts nothing is one unknown character")
    eq(select(2, PF.decode("\255x", 1)), 1, "popup-font: of one byte")
    eq(select(1, PF.decode("\216", 1)), 0xFFFD, "popup-font: a cut-off sequence does not raise")
    eq(select(1, PF.decode("\245\128\128\128", 1)), 0xFFFD, "popup-font: a lead byte beyond Unicode is not read as three bytes")
    -- kinds
    eq(PF.kindOf(0x0627, S), 1, "popup-font: an Arabic letter is script 1")
    eq(PF.kindOf(0xFDFA, S), 1, "popup-font: the sign of blessing is Arabic")
    eq(PF.kindOf(0x06CC, S), 1, "popup-font: a Persian and Urdu letter is Arabic script")
    eq(PF.kindOf(0x0995, S), 2, "popup-font: a Bengali letter")
    eq(PF.kindOf(0x0915, S), 3, "popup-font: a Devanagari letter")
    eq(PF.kindOf(0x20, S), 0, "popup-font: a space may stand inside a run")
    eq(PF.kindOf(0x35, S), 0, "popup-font: a digit too")
    eq(PF.kindOf(0x61, S), nil, "popup-font: a Latin letter ends a run")
    eq(PF.kindOf(0x26, S), nil, "popup-font: an ampersand ends a run (it starts an entity)")
    eq(PF.kindOf(0x3B, S), nil, "popup-font: a semicolon too (it ends an entity)")
    eq(PF.kindOf(0xFEFF, S), nil, "popup-font: the byte order mark is no Arabic letter")
    -- runs in a stretch of text
    local ALEF, BA = "\216\167", "\216\168"
    local SAW = "\239\183\186"
    eq(wrap("The Prophet (" .. SAW .. ") said"), "The Prophet (" .. AR .. SAW .. "</span>) said",
        "popup-font: the sign alone gets a span, the brackets stay outside")
    eq(wrap(ALEF .. BA .. " " .. BA .. ALEF), AR .. ALEF .. BA .. " " .. BA .. ALEF .. "</span>",
        "popup-font: two Arabic words are one run, with their space")
    eq(wrap(" " .. ALEF .. BA .. ". "), " " .. AR .. ALEF .. BA .. "</span>. ",
        "popup-font: spaces and punctuation at the ends stay outside")
    eq(wrap(ALEF .. " word " .. BA), AR .. ALEF .. "</span> word " .. AR .. BA .. "</span>",
        "popup-font: a Latin word between makes two runs")
    eq(wrap(ALEF .. " 12 " .. BA), AR .. ALEF .. " 12 " .. BA .. "</span>",
        "popup-font: digits between two Arabic words stay in the run")
    eq(wrap(ALEF .. " &amp; " .. BA), AR .. ALEF .. "</span> &amp; " .. AR .. BA .. "</span>",
        "popup-font: an entity is never inside a run")
    eq(wrap("plain English, no other script."), "plain English, no other script.",
        "popup-font: Latin text is not touched")
    local KA_BN, KA_DV = "\224\166\149", "\224\164\149"
    eq(wrap(KA_BN .. " " .. KA_BN), BN .. KA_BN .. " " .. KA_BN .. "</span>", "popup-font: a Bengali run")
    eq(wrap(KA_DV .. KA_DV), DV .. KA_DV .. KA_DV .. "</span>", "popup-font: a Devanagari run")
    eq(wrap(KA_DV .. " " .. ALEF), DV .. KA_DV .. "</span> " .. AR .. ALEF .. "</span>",
        "popup-font: two scripts side by side are two runs")
    eq(names(KA_DV .. " " .. ALEF), "qpf-ar,qpf-dv", "popup-font: the scripts met are listed")
    eq(names("no script"), "", "popup-font: none met, none listed")
    -- markup
    eq(wrap('<p dir="rtl">' .. ALEF .. "</p>"), '<p dir="rtl">' .. AR .. ALEF .. "</span></p>",
        "popup-font: the span goes inside the paragraph")
    eq(wrap('<a title="' .. ALEF .. '">x</a>'), '<a title="' .. ALEF .. '">x</a>',
        "popup-font: an attribute value is never touched")
    eq(wrap('<a title="a > ' .. ALEF .. '">' .. BA .. "</a>"),
        '<a title="a > ' .. ALEF .. '">' .. AR .. BA .. "</span></a>",
        "popup-font: a greater-than sign inside a quoted value does not end the tag")
    eq(wrap("<!-- " .. ALEF .. " > " .. BA .. " -->" .. ALEF), "<!-- " .. ALEF .. " > " .. BA .. " -->" .. AR .. ALEF .. "</span>",
        "popup-font: a comment is copied as it is")
    eq(wrap("<![CDATA[" .. ALEF .. "]]>"), "<![CDATA[" .. ALEF .. "]]>", "popup-font: a CDATA section is copied as it is")
    eq(wrap("<style>." .. ALEF .. " { }</style>" .. BA), "<style>." .. ALEF .. " { }</style>" .. AR .. BA .. "</span>",
        "popup-font: the content of a style element is copied as it is")
    eq(wrap("<b>" .. ALEF .. "</b> <i>" .. BA .. "</i>"), "<b>" .. AR .. ALEF .. "</span></b> <i>" .. AR .. BA .. "</span></i>",
        "popup-font: a run does not cross a tag")
    eq(wrap(ALEF .. "<p"), AR .. ALEF .. "</span><p", "popup-font: markup that never ends is copied as it is")
    eq(wrap(""), "", "popup-font: an empty snippet")
    do
        local same = "<p>only Latin</p>"
        eq(rawequal(wrap(same), same), true, "popup-font: with no script met the very same string comes back")
    end
    -- the stylesheet lines
    do
        local _h, list = PF.wrap(SAW, S)
        local css = PF.css(list, { ["noto/NotoNaskhArabic-Bold.ttf"] = true })
        eq(css:find("@font-face { font-family: 'QuranPopupArabic'; src: url('noto/NotoNaskhArabic-Regular.ttf'); }", 1, true) ~= nil,
            true, "popup-font: the font is named by a path inside the fonts folder")
        eq(css:find("font-weight: bold", 1, true) ~= nil, true, "popup-font: the bold file gets its own line")
        eq(css:find(".qpf-ar { font-family: 'QuranPopupArabic', 'Noto Sans'; }", 1, true) ~= nil, true,
            "popup-font: the span's rule keeps Noto Sans second")
        eq(css:find("[<>]"), nil, "popup-font: no angle bracket in the stylesheet (the engine reads it inside the page)")
        eq(css:find("Bengali", 1, true), nil, "popup-font: only the scripts met get lines")
        eq(PF.css(list, {}):find("bold", 1, true), nil, "popup-font: no bold line without a bold file")
    end

    -- the module: getting a popup ready, and the wrapper around KOReader's init
    local PM = dofile(PLUGIN_DIR .. "/quran_popupfont.lua")
    local function settings(off)
        return { isFalse = function(_, k) return off and k == "popup_script_fonts" end }
    end
    local fonts = { dir = "/ko/fonts", scripts = S, has_bold = {} }
    do
        local w = { html = "x " .. SAW, css = "p { margin: 0; }" }
        eq(PM.prepare(w, { _is_quran_book = true, settings = settings(false) }, fonts), "/ko/fonts",
            "popup-font: a popup with Arabic in a Quran book gets the fonts folder")
        eq(w.html, "x " .. AR .. SAW .. "</span>", "popup-font: its text gets the span")
        eq(w.css:find("p { margin: 0; }\n@font-face", 1, true) ~= nil, true,
            "popup-font: the font lines are added after the widget's own stylesheet")
        local w2 = { html = "only Latin" }
        eq(PM.prepare(w2, { _is_quran_book = true, settings = settings(false) }, fonts), nil,
            "popup-font: a popup with Latin text only needs nothing")
        eq(w2.css, nil, "popup-font: and is left exactly as it was")
        local w3 = { html = SAW }
        eq(PM.prepare(w3, { _is_quran_book = true, settings = settings(true) }, fonts), nil,
            "popup-font: the reader's switch off stops it")
        eq(w3.html, SAW, "popup-font: the text is then untouched")
        local w4 = { html = SAW }
        PM.prepare(w4, { _is_quran_book = true }, fonts)
        eq(w4.css:find("@font-face", 1, true) ~= nil, true, "popup-font: a widget without a stylesheet of its own gets one")
        eq(PM.prepare({ html = 5 }, { _is_quran_book = true }, fonts), nil, "popup-font: an odd widget is left alone")
        eq(PM.prepare(nil, { _is_quran_book = true }, fonts), nil, "popup-font: no widget does not raise")
        eq(PM.isOn({ settings = settings(true) }), false, "popup-font: the switch reads off")
        eq(PM.isOn({}), true, "popup-font: on without a settings object")
    end
    do
        local saved_fw = package.loaded["ui/widget/footnotewidget"]
        local saved_sh = package.loaded["ui/widget/scrollhtmlwidget"]
        local saved_ru = package.loaded["apps/reader/readerui"]
        local saved_ff = package.loaded["quran_popupfont_fonts"]
        local seen = {}
        local FW = { init = function(self, extra)
            seen[#seen + 1] = { html = self.html, css = self.css, extra = extra,
                                dir = package.loaded["ui/widget/scrollhtmlwidget"].html_resource_directory }
            if self.boom then error("own init failed") end
        end }
        local SH = {}
        package.loaded["ui/widget/footnotewidget"] = FW
        package.loaded["ui/widget/scrollhtmlwidget"] = SH
        package.loaded["quran_popupfont_fonts"] = fonts
        local quran = { _is_quran_book = true, settings = settings(false) }
        package.loaded["apps/reader/readerui"] = { instance = { quran = quran } }
        eq(PM.install(), true, "popup-font: the wrapper is put in place")
        local wrapped = FW.init
        eq(PM.install(), true, "popup-font: a second install reports the wrapper as in place")
        eq(rawequal(FW.init, wrapped), true, "popup-font: and does not wrap twice")
        FW.init({ html = SAW }, "arg")
        eq(seen[1].html, AR .. SAW .. "</span>", "popup-font: KOReader's init sees the wrapped text")
        eq(seen[1].dir, "/ko/fonts", "popup-font: and the HTML widget class carries the fonts folder meanwhile")
        eq(seen[1].extra, "arg", "popup-font: arguments are passed on")
        eq(SH.html_resource_directory, nil, "popup-font: afterwards the class is as it was")
        FW.init({ html = "only Latin" })
        eq(seen[2].dir, nil, "popup-font: a popup with nothing to do gets no folder")
        quran._is_quran_book = false
        FW.init({ html = SAW })
        eq(seen[3].html, SAW, "popup-font: another book's popups are not touched")
        package.loaded["apps/reader/readerui"] = { instance = nil }
        FW.init({ html = SAW })
        eq(seen[4].html, SAW, "popup-font: nor a popup with no book open")
        quran._is_quran_book = true
        package.loaded["apps/reader/readerui"] = { instance = { quran = quran } }
        SH.html_resource_directory = "/theirs"
        eq(pcall(FW.init, { html = SAW, boom = true }), false, "popup-font: a fault in KOReader's own init is passed on")
        eq(SH.html_resource_directory, "/theirs", "popup-font: and the class is put back all the same")
        package.loaded["quran_popupfont_fonts"] = false
        FW.init({ html = SAW })
        eq(seen[#seen].html, SAW, "popup-font: without the fonts folder the popup is left as it was")
        package.loaded["ui/widget/footnotewidget"] = { }
        eq(PM.install(), false, "popup-font: a footnote widget without an init is not wrapped")
        package.loaded["ui/widget/footnotewidget"] = saved_fw
        package.loaded["ui/widget/scrollhtmlwidget"] = saved_sh
        package.loaded["apps/reader/readerui"] = saved_ru
        package.loaded["quran_popupfont_fonts"] = saved_ff
    end
    eq(src:find("self:_installPopupFonts()", 1, true) ~= nil, true,
        "popup-font-wire: the plugin installs the wrapper when it starts")
    eq(src:find('pcall(dofile, (self.path or "") .. "/quran_popupfont.lua")', 1, true) ~= nil, true,
        "popup-font-wire: a fault in the module cannot stop the plugin from loading")
end

-- 2026-11-20: the same fonts in KOReader's dictionary popup, when it shows
-- an entry as HTML (quran_popupfont.lua, installDict). The HTML widget's
-- setContent is wrapped; only a dictionary popup whose dictionary brings
-- no stylesheet and no resource folder of its own is given the fonts, and
-- only the values of that one call change.
do
    local fh = assert(io.open(PLUGIN_DIR .. "/quran_popupfont.lua", "r"))
    local psrc = fh:read("*a"); fh:close()
    local a = psrc:find("-- [popup-font]", 1, true)
    local b = psrc:find("-- [/popup-font]", 1, true)
    local PF = assert(loadstring(psrc:sub(a, b - 1)
        .. "\nreturn { SCRIPTS = SCRIPTS, wanted = dictEntryWanted }\n"))()
    local AR = '<span class="qpf-ar">'
    local SAW = "\239\183\186"
    local ALEF = "\216\167"
    local function popupOf(def, results, index)
        return { is_html = true, definition = def, results = results, dict_index = index or 1 }
    end
    local function plain(def) return { is_html = true, definition = def } end
    -- which entries are wanted
    do
        local def = "<p>" .. ALEF .. "</p>"
        local p = popupOf(def, { plain(def) })
        eq(PF.wanted(p, def, nil), true, "dict-font: an HTML entry of a dictionary with nothing of its own is wanted")
        eq(PF.wanted(p, def, "/res"), false, "dict-font: a call that brings a resource folder is not")
        eq(PF.wanted(p, def .. "x", nil), false, "dict-font: a text that is not the popup's own entry is not")
        local own_css = popupOf(def, { { is_html = true, definition = def, css = "p { }" } })
        eq(PF.wanted(own_css, def, nil), false, "dict-font: a dictionary with its own stylesheet is left alone")
        local own_res = popupOf(def, { { is_html = true, definition = def, dictionary_resource_directory = "/d/res" } })
        eq(PF.wanted(own_res, def, nil), false, "dict-font: a dictionary with its own resource folder is left alone")
        local empty_css = popupOf(def, { { is_html = true, definition = def, css = "" } })
        eq(PF.wanted(empty_css, def, nil), false, "dict-font: an empty stylesheet of its own counts as its own")
        local p_css = popupOf(def, { plain(def) }); p_css.css = "x"
        eq(PF.wanted(p_css, def, nil), false, "dict-font: a popup that carries a stylesheet is left alone")
        local text = popupOf(def, { plain(def) }); text.is_html = false
        eq(PF.wanted(text, def, nil), false, "dict-font: the plugin's text mode is not touched")
        eq(PF.wanted(popupOf(def, { { is_html = false, definition = def } }), def, nil), false,
            "dict-font: a result that is not HTML is not touched")
        eq(PF.wanted({ is_html = true, definition = def }, def, nil), false, "dict-font: a popup without results is not")
        eq(PF.wanted(popupOf(def, { plain(def) }, 2), def, nil), false, "dict-font: an index with no result is not")
        eq(PF.wanted(nil, def, nil), false, "dict-font: no popup does not raise")
        eq(PF.wanted(p, 5, nil), false, "dict-font: a body that is no string is not")
        local second = popupOf(def, { { is_html = true, definition = "x", css = "own" }, plain(def) }, 2)
        eq(PF.wanted(second, def, nil), true, "dict-font: the result shown decides, not the first one")
    end

    local PM = dofile(PLUGIN_DIR .. "/quran_popupfont.lua")
    local S = PF.SCRIPTS
    local fonts = { dir = "/ko/fonts", scripts = S, has_bold = {} }
    local function settings(off)
        return { isFalse = function(_, k) return off and k == "popup_script_fonts" end }
    end
    local quran = { _is_quran_book = true, settings = settings(false) }
    -- getting one entry ready
    do
        local def = "<p>" .. SAW .. "</p>"
        local res = plain(def)
        local p = popupOf(def, { res })
        local body, css, dir = PM.prepareDict(p, def, "body { margin: 0; }", nil, quran, fonts)
        eq(body, "<p>" .. AR .. SAW .. "</span></p>", "dict-font: the entry's Arabic gets the span")
        eq(css:find("body { margin: 0; }\n@font-face", 1, true) ~= nil, true,
            "dict-font: the font lines come after KOReader's own stylesheet")
        eq(css:find("noto/NotoNaskhArabic-Regular.ttf", 1, true) ~= nil, true, "dict-font: Noto Naskh Arabic is named")
        eq(dir, "/ko/fonts", "dict-font: KOReader's fonts folder is the resource folder")
        eq(rawequal(p.definition, def) and rawequal(res.definition, def), true,
            "dict-font: the popup and its result keep their own text (the plugin reads it for its buttons)")
        eq(p.css == nil and p.dictionary_resource_directory == nil and res.css == nil, true,
            "dict-font: and their own stylesheet and folder")
        local _b, css2 = PM.prepareDict(p, def, nil, nil, quran, fonts)
        eq(css2:find("^@font%-face") ~= nil, true, "dict-font: a call without a stylesheet gets one")
        eq(PM.prepareDict(popupOf("Latin", { plain("Latin") }), "Latin", "c", nil, quran, fonts), nil,
            "dict-font: an entry without these scripts needs nothing")
        eq(PM.prepareDict(p, def, "c", nil, { _is_quran_book = true, settings = settings(true) }, fonts), nil,
            "dict-font: the reader's switch off stops it")
        -- the root line the plugin reads stays readable in the results
        local word = "<!-- ref:1:1:1 --><p>root: \226\128\142" .. ALEF .. "-" .. ALEF .. "</p>"
        local wres = plain(word)
        local wp = popupOf(word, { wres })
        local wb = PM.prepareDict(wp, word, nil, nil, quran, fonts)
        eq(wb:find("<!-- ref:1:1:1 -->", 1, true) == 1, true, "dict-font: the ref comment is passed on as it is")
        eq(dofile(PLUGIN_DIR .. "/quran_roots.lua").parseRootFromDefinition(wres.definition), ALEF .. ALEF,
            "dict-font: the root of the result is still read (the drawn copy alone has the span)")
    end
    -- the wrapper around the HTML widget's setContent
    do
        local saved_hb = package.loaded["ui/widget/htmlboxwidget"]
        local saved_dq = package.loaded["ui/widget/dictquicklookup"]
        local saved_ru = package.loaded["apps/reader/readerui"]
        local saved_ff = package.loaded["quran_popupfont_fonts"]
        local seen = {}
        local HB = {}
        HB.setContent = function(self, body, css, default_font_size, is_xhtml, no_css_fixes, html_resource_directory)
            seen[#seen + 1] = { body = body, css = css, size = default_font_size, xhtml = is_xhtml,
                                nofix = no_css_fixes, dir = html_resource_directory }
            if self.boom and type(body) == "string" and body:find("qpf-", 1, true) then error("engine refused") end
            return "r1", nil, "r3"
        end
        local DQ = {}
        DQ.__index = DQ
        package.loaded["ui/widget/htmlboxwidget"] = HB
        package.loaded["ui/widget/dictquicklookup"] = DQ
        package.loaded["quran_popupfont_fonts"] = fonts
        package.loaded["apps/reader/readerui"] = { instance = { quran = quran } }
        eq(PM.installDict(), true, "dict-font: the wrapper is put in place")
        local wrapped = HB.setContent
        eq(PM.installDict(), true, "dict-font: a second install reports it as in place")
        eq(rawequal(HB.setContent, wrapped), true, "dict-font: and does not wrap twice")
        local def1, def2 = "<p>" .. ALEF .. "</p>", "<p>" .. SAW .. " two</p>"
        local r1, r2 = plain(def1), plain(def2)
        local popup = setmetatable(popupOf(def1, { r1, r2 }), DQ)
        local box = { dialog = popup }
        local x1, x2, x3 = HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[1].body, "<p>" .. AR .. ALEF .. "</span></p>", "dict-font: the engine gets the first entry with the span")
        eq(seen[1].dir, "/ko/fonts", "dict-font: and the fonts folder")
        eq(seen[1].css:find("^own\n@font%-face") ~= nil, true, "dict-font: and the font lines after the popup's stylesheet")
        eq(seen[1].size == 24 and seen[1].xhtml == false, true, "dict-font: the other values are passed on")
        eq(x1 == "r1" and x2 == nil and x3 == "r3", true, "dict-font: the widget's own results come back")
        eq(rawequal(popup.definition, def1) and rawequal(r1.definition, def1), true,
            "dict-font: the popup's entry is unchanged after drawing")
        -- the reader steps to the next dictionary: KOReader sets the popup's fields anew
        popup.dict_index, popup.definition = 2, def2
        HB.setContent(box, def2, "own", 24, false, nil, nil)
        eq(seen[2].body, "<p>" .. AR .. SAW .. "</span> two</p>", "dict-font: the next result is handled too")
        eq(seen[2].dir, "/ko/fonts", "dict-font: with the fonts folder")
        -- a result whose dictionary has its own stylesheet and folder
        local r3 = { is_html = true, definition = def1, css = "theirs", dictionary_resource_directory = "/d/res" }
        popup.results[3] = r3
        popup.dict_index, popup.definition, popup.css, popup.dictionary_resource_directory = 3, def1, "theirs", "/d/res"
        HB.setContent(box, def1, "own theirs", 24, false, nil, "/d/res")
        eq(seen[3].body == def1 and seen[3].css == "own theirs" and seen[3].dir == "/d/res", true,
            "dict-font: a dictionary with its own look is passed on untouched")
        popup.css, popup.dictionary_resource_directory = nil, nil
        popup.dict_index = 1
        -- other HTML widgets
        HB.setContent({ dialog = { html = def1 } }, def1, "c", 20, nil, nil, nil)
        eq(seen[4].body == def1 and seen[4].dir == nil, true, "dict-font: another widget's HTML (a note popup) is untouched")
        HB.setContent({}, def1, "c", 20, nil, nil, nil)
        eq(seen[5].body, def1, "dict-font: an HTML widget with no dialog is untouched")
        -- the switch, the book
        quran.settings = settings(true)
        HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[6].body == def1 and seen[6].css == "own" and seen[6].dir == nil, true,
            "dict-font: with the switch off the entry is drawn as KOReader draws it")
        quran.settings = settings(false)
        quran._is_quran_book = false
        HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[7].body, def1, "dict-font: another book's dictionary popup is untouched")
        package.loaded["apps/reader/readerui"] = { instance = nil }
        HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[8].body, def1, "dict-font: a dictionary popup with no book open is untouched")
        quran._is_quran_book = true
        package.loaded["apps/reader/readerui"] = { instance = { quran = quran } }
        -- faults
        local n = #seen
        local boom = { dialog = popup, boom = true }
        local ok_boom = pcall(HB.setContent, boom, def1, "own", 24, false, nil, nil)
        eq(ok_boom, true, "dict-font: a fault of the engine with the fonts does not reach the popup")
        eq(#seen == n + 2 and seen[n + 2].body == def1 and seen[n + 2].dir == nil, true,
            "dict-font: the entry is then drawn again with KOReader's own values")
        package.loaded["quran_popupfont_fonts"] = { dir = "/x", scripts = 5, has_bold = {} }
        HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[#seen].body, def1, "dict-font: a fault while getting it ready leaves the entry as it was")
        package.loaded["quran_popupfont_fonts"] = false
        HB.setContent(box, def1, "own", 24, false, nil, nil)
        eq(seen[#seen].body, def1, "dict-font: without the fonts folder the entry is left as it was")
        -- a widget whose setContent this plugin does not know is not wrapped
        local HB2 = { setContent = function(self, ...) return ... end }
        package.loaded["ui/widget/htmlboxwidget"] = HB2
        eq(PM.installDict(), false, "dict-font: a setContent of unknown arguments is not wrapped")
        local HB3 = { setContent = function(self, body, css, size, is_xhtml, no_css_fixes, resdir) end }
        package.loaded["ui/widget/htmlboxwidget"] = HB3
        eq(PM.installDict(), false, "dict-font: nor one whose arguments are named otherwise")
        local function bare(self, body, css, default_font_size, is_xhtml, no_css_fixes, html_resource_directory) end
        package.loaded["ui/widget/htmlboxwidget"] = { setContent = loadstring(string.dump(bare, true)) }
        eq(PM.installDict(), true, "dict-font: a build without argument names: the count of arguments decides")
        package.loaded["ui/widget/htmlboxwidget"] = {}
        eq(PM.installDict(), false, "dict-font: an HTML widget without setContent is not wrapped")
        package.loaded["ui/widget/htmlboxwidget"] = saved_hb
        package.loaded["ui/widget/dictquicklookup"] = saved_dq
        package.loaded["apps/reader/readerui"] = saved_ru
        package.loaded["quran_popupfont_fonts"] = saved_ff
    end
    eq(src:find("pcall(mod.installDict)", 1, true) ~= nil, true,
        "dict-font-wire: the plugin puts the dictionary popup's wrapper in place, inside a pcall")
end

-- 2026-11-20: the Arabic font by engine (quran_popupfont.lua). KOReader's
-- older engine (MuPDF 1.27) cuts a vowelled word drawn in Noto Naskh
-- Arabic into pieces in the text it hands KOReader, so a held word looks up
-- a piece. At the first popup the module draws a vowelled phrase and counts
-- the words that come back; where they are cut, the popups give a font to
-- the two signs of blessing alone and leave everything else to KOReader.
do
    local fh = assert(io.open(PLUGIN_DIR .. "/quran_popupfont.lua", "r"))
    local psrc = fh:read("*a"); fh:close()
    local a = psrc:find("-- [popup-font]", 1, true)
    local b = psrc:find("-- [/popup-font]", 1, true)
    local E = assert(loadstring(psrc:sub(a, b - 1)
        .. "\nreturn { SCRIPTS = SCRIPTS, PHRASE = TEST_PHRASE, words = wordCount, pageWords = pageWordCount,"
        .. " whole = keepsWordsWhole, html = testHtml, scriptsFor = scriptsFor, wrap = wrapScripts }\n"))()
    local NASKH = "noto/NotoNaskhArabic-Regular.ttf"
    local SAW, SWT, ALEF, KA_BN, KA_DV = "\239\183\186", "\239\183\187", "\216\167", "\224\166\149", "\224\164\149"
    local function line(...) local l = {} for _i, w in ipairs({ ... }) do l[#l + 1] = { word = w } end return l end
    eq(E.words(E.PHRASE), 4, "engine-font: the test phrase has four words")
    eq(E.PHRASE:find("\219\161", 1, true) ~= nil and E.PHRASE:find("\217\176", 1, true) ~= nil, true,
        "engine-font: it carries the Quran's sukun and a superscript alef")
    eq(E.whole({ line("a", "b", "c", "d") }, E.PHRASE), true, "engine-font: four words back: kept whole")
    eq(E.whole({ line("a", "b"), line("c", "d") }, E.PHRASE), true, "engine-font: on two lines counts the same")
    eq(E.whole({ line("a1", "a2", "b", "c1", "c2", "c3", "d1", "d2") }, E.PHRASE), false,
        "engine-font: eight pieces back (MuPDF 1.27): cut")
    eq(E.whole({ line("a", "b", "c") }, E.PHRASE), false, "engine-font: a word lost: not whole")
    eq(E.whole({ line("a", " ", "b", "c", "d") }, E.PHRASE), true, "engine-font: a blank word box does not count")
    eq(E.whole({}, E.PHRASE), false, "engine-font: nothing back: not whole")
    eq(E.whole(nil, E.PHRASE), false, "engine-font: no page text: not whole")
    eq(E.whole({ { "odd" }, line("a", "b", "c", "d") }, E.PHRASE), true, "engine-font: an odd entry is skipped")
    eq(E.whole({ line("a") }, ""), false, "engine-font: an empty phrase proves nothing")
    local th = E.html(E.PHRASE, NASKH)
    eq(th:find("url('" .. NASKH .. "')", 1, true) ~= nil and th:find(E.PHRASE, 1, true) ~= nil, true,
        "engine-font: the test page names Noto Naskh Arabic by its path in the fonts folder and holds the phrase")
    local whole_list, cut_list = E.scriptsFor(E.SCRIPTS, true), E.scriptsFor(E.SCRIPTS, false)
    eq(rawequal(whole_list, E.SCRIPTS), true, "engine-font: words kept whole: every script as before")
    eq(whole_list[1].file, NASKH, "engine-font: Arabic in Noto Naskh Arabic there")
    eq(#cut_list, 1, "engine-font: words cut: one entry only")
    eq(cut_list[1].class == "qpf-ar" and cut_list[1].file == NASKH, true,
        "engine-font: the Arabic entry, in a font that has the two signs")
    eq(#cut_list[1].ranges == 1 and cut_list[1].ranges[1][1] == 0xFDFA and cut_list[1].ranges[1][2] == 0xFDFB, true,
        "engine-font: covering the two signs of blessing alone")
    eq(#E.SCRIPTS[1].ranges, 5, "engine-font: the module's own table is not changed")
    local function names(list)
        local t = {}
        for _i, s in ipairs(list) do t[#t + 1] = s.class end
        return table.concat(t, ",")
    end
    eq(names(cut_list), "qpf-ar", "engine-font: Bengali and Devanagari are left to KOReader there")
    local AR = '<span class="qpf-ar">'
    eq(E.wrap("<p>" .. ALEF .. " " .. SAW .. " " .. ALEF .. "</p>", cut_list),
        "<p>" .. ALEF .. " " .. AR .. SAW .. "</span> " .. ALEF .. "</p>",
        "engine-font: words cut: the sign alone gets the span, the Arabic beside it is untouched")
    eq(E.wrap(ALEF .. SAW .. SWT, cut_list), ALEF .. AR .. SAW .. SWT .. "</span>",
        "engine-font: both signs, even written straight after a letter")
    do
        local plain = "<p>" .. ALEF .. " " .. KA_BN .. " " .. KA_DV .. " Latin</p>"
        local out, list = E.wrap(plain, cut_list)
        eq(rawequal(out, plain) and #list == 0, true,
            "engine-font: an entry without the signs comes back as the very same string")
    end
    eq(E.wrap(KA_BN .. " " .. KA_DV, whole_list) ~= KA_BN .. " " .. KA_DV, true,
        "engine-font: where words stay whole, Bengali and Devanagari still get their spans")

    -- the engine test in the module, with a stand-in for KOReader's MuPDF binding
    local PM = dofile(PLUGIN_DIR .. "/quran_popupfont.lua")
    local keep = {}
    for _i, k in ipairs({ "ffi/mupdf", "quran_popupfont_whole", "quran_popupfont_test_ms", "quran_popupfont_fonts",
                          "libs/libkoreader-lfs", "ffi/util", "apps/reader/readerui" }) do
        keep[k] = package.loaded[k]
    end
    local calls, closed, mode = 0, 0, "whole"
    local seen = {}
    package.loaded["ffi/mupdf"] = {
        openDocumentFromText = function(html, magic, dir)
            calls = calls + 1
            seen.html, seen.magic, seen.dir = html, magic, dir
            if mode == "boom" then error("cannot open") end
            return {
                layoutDocument = function() end,
                openPage = function()
                    return {
                        getPageText = function()
                            if mode == "badpage" then error("no text") end
                            if mode == "cut" then return { line("a1", "a2", "b", "c1", "c2", "c3", "d1", "d2") } end
                            return { line("a", "b", "c", "d") }
                        end,
                        close = function() end,
                    }
                end,
                close = function() closed = closed + 1 end,
            }
        end,
    }
    package.loaded["quran_popupfont_whole"] = nil
    eq(PM.engineKeepsWords("/ko/fonts"), true, "engine-font: an engine that keeps the words whole says so")
    eq(seen.dir == "/ko/fonts" and seen.magic == "html" and seen.html:find(NASKH, 1, true) ~= nil, true,
        "engine-font: the test draws Noto Naskh Arabic from KOReader's fonts folder")
    eq(package.loaded["quran_popupfont_whole"], true, "engine-font: the answer is kept for the session")
    PM.engineKeepsWords("/ko/fonts")
    eq(calls, 1, "engine-font: and the engine is asked only once")
    package.loaded["quran_popupfont_whole"] = nil
    mode = "cut"
    eq(PM.engineKeepsWords("/ko/fonts"), false, "engine-font: an engine that cuts the words says so")
    package.loaded["quran_popupfont_whole"] = nil
    mode = "boom"
    eq(PM.engineKeepsWords("/ko/fonts"), false, "engine-font: a test that cannot run counts as cutting")
    package.loaded["quran_popupfont_whole"] = nil
    mode = "badpage"
    local closed_before = closed
    eq(PM.engineKeepsWords("/ko/fonts"), false, "engine-font: a page that cannot be read counts as cutting")
    eq(closed, closed_before + 1, "engine-font: the test document is closed all the same")
    package.loaded["quran_popupfont_whole"] = nil
    package.loaded["ffi/mupdf"] = nil
    eq(PM.engineKeepsWords("/ko/fonts"), false, "engine-font: no MuPDF binding counts as cutting")

    -- both popups take the same choice from the fonts folder
    package.loaded["libs/libkoreader-lfs"] = { attributes = function() return "file" end }
    package.loaded["ffi/util"] = { realpath = function() return "/ko/fonts" end }
    local quran = { _is_quran_book = true, settings = { isFalse = function() return false end } }
    package.loaded["apps/reader/readerui"] = { instance = { quran = quran } }
    local function dictPopup(def)
        return { is_html = true, definition = def, results = { { is_html = true, definition = def } }, dict_index = 1 }
    end
    -- an engine that keeps words whole: Arabic runs in Noto Naskh Arabic, both popups
    package.loaded["ffi/mupdf"] = keep["ffi/mupdf"]
    package.loaded["quran_popupfont_whole"] = true
    package.loaded["quran_popupfont_fonts"] = nil
    do
        local note = { html = "<p>" .. ALEF .. "</p>" }
        eq(PM.prepare(note), "/ko/fonts", "engine-font: words whole: the note popup's Arabic gets the fonts folder")
        eq(note.html == "<p>" .. AR .. ALEF .. "</span></p>" and note.css:find(NASKH, 1, true) ~= nil, true,
            "engine-font: words whole: the note popup's Arabic run is in Noto Naskh Arabic")
        local def = "<p>" .. ALEF .. "</p>"
        local body, css = PM.prepareDict(dictPopup(def), def, nil, nil)
        eq(body == "<p>" .. AR .. ALEF .. "</span></p>" and css:find(NASKH, 1, true) ~= nil, true,
            "engine-font: words whole: the dictionary popup's Arabic run too")
    end
    -- an engine that cuts words: the two signs alone, both popups
    package.loaded["quran_popupfont_whole"] = false
    package.loaded["quran_popupfont_fonts"] = nil
    do
        local note = { html = "<p>" .. ALEF .. "</p>" }
        eq(PM.prepare(note), nil, "engine-font: words cut: a note without the signs needs nothing")
        eq(note.html == "<p>" .. ALEF .. "</p>" and note.css == nil, true,
            "engine-font: words cut: and is left exactly as KOReader gives it")
        local note2 = { html = "<p>" .. ALEF .. " " .. SAW .. "</p>" }
        eq(PM.prepare(note2), "/ko/fonts", "engine-font: words cut: a note with a sign gets the fonts folder")
        eq(note2.html == "<p>" .. ALEF .. " " .. AR .. SAW .. "</span></p>" and note2.css:find(NASKH, 1, true) ~= nil, true,
            "engine-font: words cut: only the sign is wrapped, in Noto Naskh Arabic")
        eq(note2.css:find("Bengali", 1, true) == nil and note2.css:find("Devanagari", 1, true) == nil, true,
            "engine-font: words cut: no Bengali or Devanagari font is named")
        local def = "<p>" .. ALEF .. " " .. KA_BN .. "</p>"
        eq(PM.prepareDict(dictPopup(def), def, "c", nil), nil,
            "engine-font: words cut: a dictionary entry without the signs is passed on untouched")
        local def2 = "<p>" .. ALEF .. " " .. SWT .. "</p>"
        local body = PM.prepareDict(dictPopup(def2), def2, "c", nil)
        eq(body, "<p>" .. ALEF .. " " .. AR .. SWT .. "</span></p>",
            "engine-font: words cut: in a dictionary entry too, only the sign is wrapped")
    end
    for k, v in pairs(keep) do package.loaded[k] = v end
    for _i, k in ipairs({ "quran_popupfont_whole", "quran_popupfont_test_ms", "quran_popupfont_fonts" }) do
        if keep[k] == nil then package.loaded[k] = nil end
    end
end

-- 2026-12-18: the root comment of a word's entry holds Arabic letters, and
-- the popup's fonts wrap the runs of Arabic letters of an entry in spans. A
-- span inside the comment would end it at the span's ">" and show the rest
-- as text: the comments of the copy that is drawn stay as they are.
do (function()
    local fh = assert(io.open(PLUGIN_DIR .. "/quran_popupfont.lua", "r"))
    local psrc = fh:read("*a"); fh:close()
    local a = psrc:find("-- [popup-font]", 1, true)
    local b = psrc:find("-- [/popup-font]", 1, true)
    local PF = assert(loadstring(psrc:sub(a, b - 1) .. "\nreturn { SCRIPTS = SCRIPTS }\n"))()
    local PM = dofile(PLUGIN_DIR .. "/quran_popupfont.lua")
    local QD = require("quran_dict")
    local fonts = { dir = "/ko/fonts", scripts = PF.SCRIPTS, has_bold = {} }
    local quran = { _is_quran_book = true, settings = { isFalse = function() return false end } }
    local ROOT = "\216\185\216\176\216\168"
    local head = "<!-- ref:2:7:11,3:4:9 --><!-- " .. QD.ROOT_KEY .. ":" .. ROOT .. " -->"
    local def = head .. "punishment<br/>root: \226\128\142\216\185-\216\176-\216\168<br/>"
    local res = { is_html = true, definition = def }
    local popup = { is_html = true, definition = def, results = { res }, dict_index = 1 }
    local drawn = PM.prepareDict(popup, def, nil, nil, quran, fonts)
    eq(type(drawn) == "string" and drawn:find('<span class="qpf-ar">', 1, true) ~= nil, true,
        "dict-font: an entry with the root comment: its visible Arabic gets the span")
    eq(type(drawn) == "string" and drawn:sub(1, #head), head,
        "dict-font: and both comments are passed on as they are, with no span inside")
    eq(QD.root(drawn), ROOT, "dict-font: the root reads from the drawn copy as from the result")
    eq(QD.wordId(drawn), 2007011, "dict-font: and so does the place")
    eq(rawequal(res.definition, def), true, "dict-font: the result keeps its own text")
end)() end

-- plugin-home: what the Quran home shows (quran_home_data.lua), its pure
-- part. A kept place names its book, its riwayah and its numbering, and is
-- shown only while KOReader's own saved place is the one it was taken at.
do (function()
    local HD = dofile(PLUGIN_DIR .. "/quran_home_data.lua")
    local DASH = "\226\128\147"
    eq(HD.placeLabel("Al-Kahf", 18, 7, 10), "Al-Kahf 18:7" .. DASH .. "10", "home: a place of several ayahs")
    eq(HD.placeLabel("Al-Kahf", 18, 10, 10), "Al-Kahf 18:10", "home: a place of one ayah")
    eq(HD.placeLabel(nil, 18, 10), "18:10", "home: a place without the surah's name")
    eq(HD.placeLabel(nil, 18), "Surah 18", "home: a surah without its name")
    eq(HD.placeLabel("Al-Kahf", nil, 10), nil, "home: no surah, no place")
    local XP = "/body/DocFragment[20]/body/div[3]/text().0"
    local r = HD.placeRecord("/b/q.epub", "warsh", 18, 7, 10, XP, 100)
    eq(r.numbering .. "|" .. r.riwayah .. "|" .. r.surah .. ":" .. r.first .. "-" .. r.last, "hafs|warsh|18:7-10",
        "home: a kept place names its riwayah, and its numbers are Hafs numbers")
    eq(HD.placeRecord("/b/q.epub", nil, 18, 7, 10, XP).riwayah, "hafs", "home: a book without a riwayah is Hafs")
    eq(HD.placeRecord(nil, "hafs", 18, 7, 10, XP), nil, "home: no book, no record")
    eq(HD.placeRecord("/b/q.epub", "hafs", 18, 7, 10, nil), nil, "home: no place of KOReader's, no record")
    local later = HD.placeRecord("/b/q.epub", "warsh", 18, 7, 10, XP, 200)
    eq(HD.samePlace(r, later), true, "home: the same place at another time is the same place")
    later.last = 11
    eq(HD.samePlace(r, later), false, "home: another last ayah is another place")
    eq(HD.placeFor(r, "/b/q.epub", XP), r, "home: the kept place shows while KOReader keeps the book there")
    eq(HD.placeFor(r, "/b/q.epub", XP .. "x"), nil, "home: a book read on since (the app was ended) shows no place")
    eq(HD.placeFor(r, "/b/other.epub", XP), nil, "home: another book's place is not shown")
    eq(HD.placeFor(r, "/b/q.epub", nil), nil, "home: a book with no saved place shows none")
    eq(HD.placeFor({ file = "/b/q.epub", numbering = "warsh", surah = 18, xpointer = XP }, "/b/q.epub", XP), nil,
        "home: a record in other numbers is not read as Hafs numbers")
    local function name(s) return s == 18 and "Al-Kahf" or nil end
    eq(HD.keptLabel(r, name), "Al-Kahf 18:10", "home: the card names the last ayah on the page")
    eq(HD.keptLabel({ surah = 18, first = 7 }, name), "Al-Kahf 18:7", "home: or the first, when it is alone")
    eq(HD.percentLabel(0.439), "43% read", "home: the progress, rounded down")
    eq(HD.percentLabel(nil), nil, "home: no progress, no line")
    local books = { { path = "/a" }, { path = "/b" }, { path = "/c" } }
    local sh = HD.shelf(books, "/link/b", "/b", 6)
    eq(#sh .. sh[1].path .. sh[2].path, "2/a/c", "home: the shelf leaves out the card's book, by its real path too")
    eq(#HD.shelf(books, nil, nil, 2), 2, "home: the shelf holds at most n books")
    eq(#HD.needsRows(0, 0), 0, "home: nothing needs a look")
    local rows = HD.needsRows(2, 3)
    eq(rows[1].kind .. rows[2].kind .. HD.needsTotal(rows), "bookspackages5",
        "home: books, then packages, and the count on the tab is their sum")
    eq(HD.coverSignature(10, 20) ~= HD.coverSignature(10, 20, "/c.png", 5, 6), true,
        "home: a cover of the reader's own makes another kept copy")
    eq(HD.coverSignature(10, 20) ~= HD.coverSignature(10, 21), true, "home: and so does a changed book")
    local stem = HD.coverStem("abc", 120, 160)
    eq(HD.coverName("abc", 120, 160, "s1"):sub(1, #stem), stem,
        "home: every copy of one book at one size starts alike (an older one is found and removed)")
    eq(table.concat({ HD.fitSize(1200, 1600, 150, 220) }, "x"), "150x200", "home: a cover fits, its shape kept")
    eq(table.concat({ HD.tabPlaces(1072, 4) }, ","), "53,241",
        "home: a twentieth of the width at each side stays free for KOReader's corner gestures")
    eq(table.concat({ HD.shelfLayout(6, 1014, 760, 394, 25, 0.75) }, ","), "3,275,367",
        "home: an upright screen: two rows of three covers")
    eq(table.concat({ HD.shelfLayout(6, 768, 247, 220, 14, 0.75) }, ","), "6,116,154",
        "home: a turned screen: one row of six, larger than in two rows, as wide as the place allows")
    eq(table.concat({ HD.shelfLayout(2, 568, 250, 220, 14, 0.75) }, ","), "3,165,220",
        "home: two books: one row of three places, as high as the room allows")
    eq(table.concat({ HD.shelfLayout(6, 2000, 2000, 100, 10, 0.75) }, ","), "3,75,100",
        "home: covers as large in one row as in two: two rows")
end)() end

-- plugin-home: the place is kept when a Quran book closes or KOReader saves
-- its settings, once for each place, in Hafs numbers; with no book open the
-- card reads it back while KOReader's own place is the one it was taken at
do (function()
    local HD = dofile(PLUGIN_DIR .. "/quran_home_data.lua")
    local saved, flushed = {}, 0
    local settings = {
        readSetting = function(_, k) return saved[k] end,
        saveSetting = function(_, k, v) saved[k] = v end,
        flush = function() flushed = flushed + 1 end,
    }
    local actions = { visibleAyahRange = function() return 18, 7, 10 end }
    local q = { _is_quran_book = true, _riwayah = "hafs", settings = settings,
        ui = { document = { file = "/b/q.epub" }, rolling = { xpointer = "/x/1" },
               view = { footer = { percent_finished = 0.5 } } },
        _actionsModule = function() return actions end,
        surahName = function(_, s) return s == 18 and "Al-Kahf" or ("S" .. s) end,
        _assets_mod = {},
    }
    eq(HD.keepPlace(q), true, "home-place: kept when the book closes")
    local k = saved[HD.PLACE_KEY]
    eq(k.file .. "|" .. k.surah .. ":" .. k.first .. "-" .. k.last .. "|" .. k.xpointer, "/b/q.epub|18:7-10|/x/1",
        "home-place: the book, the ayahs on the page, KOReader's own place")
    eq(HD.keepPlace(q), false, "home-place: the same place is not written again")
    eq(flushed, 1, "home-place: one write for one place")
    local info = HD.cardInfo(q, {})
    eq(tostring(info.in_book) .. "|" .. info.place .. "|" .. info.percent .. "|" .. info.title,
        "true|Al-Kahf 18:7\226\128\14710|0.5|q", "home-place: in the book, the card shows the page now")
    q._riwayah = "warsh"
    q._warshToHafs = function(_, _s, a) return a + 1 end
    q.ui.rolling.xpointer = "/x/2"
    HD.keepPlace(q)
    k = saved[HD.PLACE_KEY]
    eq(k.riwayah .. "|" .. k.numbering .. "|" .. k.first .. "-" .. k.last, "warsh|hafs|8-11",
        "home-place: a Warsh book's place is kept in Hafs numbers")
    q._riwayah, q._warshToHafs = "hafs", nil
    q._is_quran_book = false
    q.ui.rolling.xpointer = "/x/3"
    eq(HD.keepPlace(q), false, "home-place: another book's place is not kept")
    q._is_quran_book = true
    q.ui.rolling = nil
    eq(HD.keepPlace(q), false, "home-place: no place of KOReader's, nothing kept")
    eq(flushed, 2, "home-place: and nothing written for them")
    local keep = { lfs = package.loaded["libs/libkoreader-lfs"], ds = package.loaded["docsettings"] }
    local sidecar = { percent_finished = 0.43, last_xpointer = "/x/2" }
    package.loaded["libs/libkoreader-lfs"] = { attributes = function(p, what)
        if what == "mode" and p == "/b/q.epub" then return "file" end
    end }
    package.loaded["docsettings"] = {
        hasSidecarFile = function() return true end,
        open = function() return { readSetting = function(_, key) return sidecar[key] end } end,
    }
    q.ui = {}
    saved.last_quran_book = "/b/q.epub"
    info = HD.cardInfo(q, {})
    eq(tostring(info.in_book) .. "|" .. tostring(info.place) .. "|" .. info.percent, "nil|Al-Kahf 18:11|0.43",
        "home-place: no book open, the card says where the reader stopped, and the progress")
    sidecar.last_xpointer = "/x/9"
    info = HD.cardInfo(q, {})
    eq(info.file .. "|" .. tostring(info.place), "/b/q.epub|nil",
        "home-place: a book read on without the plugin seeing it: the book, with no place")
    saved.last_quran_book = "/b/gone.epub"
    eq(HD.cardInfo(q, {}), nil, "home-place: a book that is gone makes no card")
    package.loaded["libs/libkoreader-lfs"], package.loaded["docsettings"] = keep.lfs, keep.ds
end)() end

-- plugin-home: the Explorer opened from the Quran home. ← at the door's
-- screen shows the home again, one press for each screen; a long press on
-- ← and the ☰'s "Back to the start" go to the first screen of the way in;
-- a jump into the book closes the home with the Explorer. Alone, the
-- Explorer's start is the first screen.
do (function()
    local MenuMod = require("ui/widget/menu")
    local keep = { new = MenuMod.new, show = UIM.show, close = UIM.close,
        bd = package.loaded["ui/widget/buttondialog"], handle = bq.ui.handleEvent }
    local spec, menu, top
    MenuMod.new = function(cls, s)
        spec = s
        menu = keep.new(cls, s)
        return menu
    end
    local closed = {}
    UIM.show = function(_, w) top = w end
    UIM.close = function(_, w)
        closed[#closed + 1] = w
        if w and w.onCloseWidget then w:onCloseWidget() end
    end
    package.loaded["ui/widget/buttondialog"] = { new = function(_, s) return s end }
    bq.ui.handleEvent = function() end
    local homes, ons = 0, 0
    local opts = { close_home = function() homes = homes + 1 end, on_close = function() ons = ons + 1 end }
    local B
    local function surahs(b) B = b; b:showSurahList() end
    QB.show(bq, QA, surahs, opts)
    eq(menu.switch_log[#menu.switch_log].n, 114, "home-explorer: the door opens the surah list")
    eq(#menu.paths > 0, true, "home-explorer: ← is on at the door's screen")
    spec.onReturn()
    eq(closed[#closed] == menu and homes == 0 and ons == 1, true,
        "home-explorer: ← there closes the Explorer, and the home shows again")
    QB.show(bq, QA, surahs, opts)
    local m = menu
    m.item_table[10].callback()
    local n_closed = #closed
    spec.onReturn()
    eq(#closed == n_closed and m.switch_log[#m.switch_log].n == 114, true,
        "home-explorer: ← from the screen below goes back to the door's screen")
    spec.onReturn()
    eq(closed[#closed] == m and homes == 0, true, "home-explorer: the next ← to the home: one press for each screen")
    QB.show(bq, QA, surahs, opts)
    menu.item_table[10].callback()
    eq(B:canGoToStart(), true, "home-explorer: from the home there is a start to go back to")
    local before = ons
    spec.onHoldReturn()
    eq(closed[#closed] == menu and ons == before + 1 and homes == 0, true,
        "home-explorer: a long press on ← shows the home at once")
    bq.showSettingsMenu = function() end
    QB.show(bq, QA, surahs, opts)
    m = menu
    spec.onLeftButtonTap()
    local found
    for _i, row in ipairs(top.buttons or {}) do
        if row[1].text == "Back to the start" then found = row[1] end
    end
    eq(found ~= nil, true, "home-explorer: the ☰ has \"Back to the start\"")
    if found then found.callback() end
    eq(closed[#closed] == m, true, "home-explorer: and it shows the home")
    QB.show(bq, QA, surahs, opts)
    B:gotoPage(5)
    eq(homes, 1, "home-explorer: a jump to a page closes the home too")
    QB.show(bq, QA, function(b) B = b end, opts)
    local ran
    B:closeThen(function() ran = homes end)()
    eq(ran, 2, "home-explorer: an action on the book closes the home before it runs")
    QB.show(bq, QA)
    m = menu
    eq(#m.paths .. tostring(B:canGoToStart()), "0false", "home-explorer: alone, ← is off at the start, no start to go to")
    m.item_table[3].callback()
    m.item_table[10].callback()
    n_closed = #closed
    spec.onHoldReturn()
    eq(m.title .. "|" .. #m.paths .. "|" .. #m.item_table, "Quran|0|8",
        "home-explorer: alone, a long press on ← goes to the Explorer's start")
    eq(#closed, n_closed, "home-explorer: and the Explorer stays")
    spec.onLeftButtonTap()
    local again
    for _i, row in ipairs(top.buttons or {}) do
        if row[1].text == "Back to the start" then again = true end
    end
    eq(again, nil, "home-explorer: at the start the ☰ offers no way back to it")
    B:close()
    bq.showSettingsMenu = nil
    MenuMod.new, UIM.show, UIM.close = keep.new, keep.show, keep.close
    package.loaded["ui/widget/buttondialog"], bq.ui.handleEvent = keep.bd, keep.handle
end)() end

-- plugin-home: ← where KOReader's list leaves it as it was. The list turns
-- ← on or off only for a list with rows, and once when it is made; the
-- Explorer sets it on every screen: at its start opened from the home's ☰,
-- and on a screen with no rows (Reading with no reading package), alone too
do (function()
    local MenuMod = require("ui/widget/menu")
    local keep = { new = MenuMod.new, show = UIM.show, close = UIM.close, handle = bq.ui.handleEvent }
    local spec, menu
    MenuMod.new = function(cls, s)
        spec = s
        local m = keep.new(cls, s)
        -- as KOReader's list: ← set only for a list with rows, when it is made too
        m.page_return_arrow = { enabled = true, enableDisable = function(self3, v) self3.enabled = v end }
        local stub_info, stub_switch = m.updatePageInfo, m.switchItemTable
        m.updatePageInfo = function(self2)
            stub_info(self2)
            if #self2.item_table > 0 then self2.page_return_arrow:enableDisable(#self2.paths > 0) end
        end
        m.switchItemTable = function(self2, ...)
            stub_switch(self2, ...)
            self2:updatePageInfo()
        end
        m:updatePageInfo()
        menu = m
        return m
    end
    local closed = {}
    UIM.show = function() end
    UIM.close = function(_, w)
        closed[#closed + 1] = w
        if w and w.onCloseWidget then w:onCloseWidget() end
    end
    bq.ui.handleEvent = function() end
    local homes = 0
    local opts = { close_home = function() homes = homes + 1 end }
    QB.show(bq, QA, nil, opts)
    eq(menu.page_return_arrow.enabled, true, "home-arrow: the start opened from the home's ☰: ← is on")
    spec.onReturn()
    eq(closed[#closed] == menu and homes == 0, true, "home-arrow: and one press shows the home again")
    QB.show(bq, QA, function(b) b:navigateForward("Reading", {}) end, opts)
    eq(#menu.item_table .. tostring(menu.page_return_arrow.enabled), "0true",
        "home-arrow: a screen with no rows opened from the home: ← is on")
    spec.onReturn()
    eq(closed[#closed] == menu and homes == 0, true, "home-arrow: and one press shows the home again")
    local B
    QB.show(bq, QA, function(b) B = b end)
    local m = menu
    eq(m.page_return_arrow.enabled, false, "home-arrow: alone, ← is off at the start, as before")
    B:navigateForward("Reading", {})
    eq(m.page_return_arrow.enabled, true, "home-arrow: alone, a screen with no rows: ← is on")
    local n_closed = #closed
    spec.onReturn()
    eq(m.title .. "|" .. tostring(m.page_return_arrow.enabled) .. "|" .. (#closed - n_closed), "Quran|false|0",
        "home-arrow: alone, ← from it goes back to the start, and the Explorer stays")
    B:close()
    MenuMod.new, UIM.show, UIM.close, bq.ui.handleEvent = keep.new, keep.show, keep.close, keep.handle
end)() end

-- plugin-home: the ways in. The action "Quran: home" in both places; the
-- Explorer and the go-to take the home's options; Quran:launch() and
-- onQuranHome; the Quran menu's row first of its launchers; the place kept
-- on CloseDocument and SaveSettings, with the event going on to KOReader's
-- modules; the home closed with its book; the Library's count of packages
-- with an update, the one "Update all" shows
do (function()
    local reg = {}
    local DSP = package.loaded["dispatcher"]
    local keep_reg = DSP.registerAction
    DSP.registerAction = function(_, name, o) reg[name] = o end
    dofile(PLUGIN_DIR .. "/quran_actions.lua").registerDispatcherActions()
    DSP.registerAction = keep_reg
    local h = reg.quran_home
    eq(h and (h.event .. "|" .. tostring(h.general) .. "|" .. h.title), "QuranHome|true|Quran: home",
        "home-way-in: the gesture action, in a book and in the file browser")
    local got
    QA.showBrowser({ ui = {}, _browser_mod = { show = function(_q, a, l, o) got = { a = a, l = l, o = o } end } },
        "land", "opts")
    eq(got and got.a == QA and got.l == "land" and got.o == "opts", true, "home-way-in: showBrowser hands the options on")
    local log = {}
    local counts = {}
    for i = 1, 114 do counts[i] = 200 end
    local goq = { _hafsCounts = function() return counts end, surahName = function(_, s) return "S" .. s end,
        openBookAt = function(_, s, a) log[#log + 1] = "open " .. s .. ":" .. a end }
    local keep_cls, keep_show = QA._gotoDialogClass, UIM.show
    local gspec
    QA._gotoDialogClass = function() return { new = function(_, s) gspec = s; return s end } end
    UIM.show = function() end
    QA.showGotoAyah(goq, { before_go = function() log[#log + 1] = "home closed" end })
    gspec.callback(18, 10)
    eq(table.concat(log, ", "), "home closed, open 18:10", "home-way-in: Go closes the home, then goes to the place")
    log = {}
    QA.showGotoAyah(goq)
    gspec.callback(18, 10)
    eq(table.concat(log, ", "), "open 18:10", "home-way-in: the go-to alone is as before")
    QA._gotoDialogClass, UIM.show = keep_cls, keep_show

    local chunk = "local logger = { info = function() end }\nlocal Quran = {}\n"
        .. extract("function Quran:onCloseDocument()", "function Quran:onPageUpdate()")
        .. extract("--- The Quran home (quran_home.lua), the plugin's one way in", "function Quran:onQuranGotoAyah()")
        .. "\nreturn Quran\n"
    local MQ = assert(loadstring(chunk))()
    local kept, shown = 0, 0
    local inst = setmetatable({
        _is_quran_book = true, ui = { document = {} },
        _closeStrayDialogs = function() end,
        _homeDataModule = function() return { keepPlace = function() kept = kept + 1 end } end,
        _homeModule = function() return { show = function() shown = shown + 1 end } end,
    }, { __index = MQ })
    eq(inst:onSaveSettings(), nil, "home-way-in: SaveSettings goes on to KOReader's own modules")
    eq(inst:onCloseDocument(), nil, "home-way-in: so does CloseDocument")
    eq(kept, 2, "home-way-in: the place is kept on both")
    inst._is_quran_book = false
    inst:onSaveSettings()
    eq(kept, 2, "home-way-in: never in another book")
    inst._is_quran_book = true
    inst._homeDataModule = function() return { keepPlace = function() error("boom") end } end
    eq(pcall(inst.onCloseDocument, inst), true, "home-way-in: a place that cannot be kept never stops the close")
    eq(tostring(inst:launch()) .. tostring(inst:onQuranHome()) .. shown, "truetrue2",
        "home-way-in: launch() and the gesture's event open the home")

    local row = src:find('text = _("Quran home")', 1, true)
    local qp = src:find('text = _("Open quick panel")', 1, true)
    eq(row ~= nil and qp ~= nil and row < qp, true, "home-way-in: the Quran menu's first launcher")
    eq(row and src:sub(row, qp):find("callback = function() self:launch() end", 1, true) ~= nil, true,
        "home-way-in: the row opens the home")

    local closed = {}
    local tdchunk = "local UIManager = ...\nlocal Quran = {}\n"
        .. extract("function Quran:_closeStrayDialogs()", "function Quran:onCloseWidget()")
        .. "\nreturn Quran\n"
    local TQ = assert(loadstring(tdchunk))({ close = function(_, w) closed[#closed + 1] = w end })
    local home = { id = "home" }
    local tq = setmetatable({ _home_window = home }, { __index = TQ })
    tq:_closeStrayDialogs()
    eq(closed[1] == home and tq._home_window == nil, true, "home-way-in: the home closes with its book")

    eq(QAS.contentUpdateCount(nil), 0, "home-needs: no package list, no count")
    local keep_find = { QAS.findInstalledData, QAS.findInstalledDicts, QAS.findInstalledTranslations }
    local store = require("luasettings"):open(require("datastorage"):getSettingsDir() .. "/quran_assets.lua")
    local keep_rec = { store:readSetting("data"), store:readSetting("dicts"), store:readSetting("translations") }
    QAS.findInstalledData = function() return { pkg_a = "/d/pkg_a", pkg_b = "/d/pkg_b" } end
    QAS.findInstalledDicts = function() return { dict_a = "/d/dict_a" } end
    QAS.findInstalledTranslations = function() return {} end
    store:saveSetting("data", { pkg_a = { version = "1.0" }, pkg_b = { version = "2.0" } })
    store:saveSetting("dicts", { dict_a = { version = "1.0" } })
    store:saveSetting("translations", {})
    local man = {
        data = { { name = "pkg_a", version = "1.1", size = 1 }, { name = "pkg_b", version = "2.0", size = 1 } },
        dicts = { { name = "dict_a", version = "1.2", size = 1 }, { name = "dict_b", version = "1.0", size = 1 } },
        translations = { { name = "tr_a", version = "1.0", size = 1 } },
    }
    eq(QAS.contentUpdateCount(man), 2, "home-needs: the packages on the device with a newer version listed")
    QAS.findInstalledData, QAS.findInstalledDicts, QAS.findInstalledTranslations =
        keep_find[1], keep_find[2], keep_find[3]
    store:saveSetting("data", keep_rec[1])
    store:saveSetting("dicts", keep_rec[2])
    store:saveSetting("translations", keep_rec[3])
end)() end

-- plugin-home: the window's tabs and rows are one table, the one to change
-- when the tabs change; every row has its door; the home refuses a book
-- that is not a Quran book, and says where it opens
do (function()
    local names = { "ffi/blitbuffer", "ui/widget/container/centercontainer", "ui/font",
        "ui/widget/container/framecontainer", "ui/geometry", "ui/gesturerange", "ui/widget/horizontalgroup",
        "ui/widget/horizontalspan", "ui/widget/iconwidget", "ui/widget/imagewidget",
        "ui/widget/container/inputcontainer", "ui/widget/container/leftcontainer", "ui/widget/linewidget",
        "ui/widget/overlapgroup", "ui/widget/container/rightcontainer", "ui/size", "ui/widget/textboxwidget",
        "ui/widget/textwidget", "ui/widget/verticalgroup", "ui/widget/verticalspan",
        "ui/widget/container/widgetcontainer", "ffi/util", "ui/uimanager", "ui/widget/infomessage" }
    local keep = {}
    for _i, n in ipairs(names) do keep[n] = package.loaded[n] end
    local function class()
        local C = {}
        function C:extend(o) return setmetatable(o or {}, { __index = self }) end
        function C:new(o) return setmetatable(o or {}, { __index = self }) end
        return C
    end
    for _i, n in ipairs(names) do package.loaded[n] = class() end
    package.loaded["ffi/util"] = { template = function(s) return s end, realpath = function(p) return p end }
    package.loaded["ui/uimanager"] = UIM
    package.loaded["ui/widget/infomessage"] = { new = function(_, s) return s end }
    local H = dofile(PLUGIN_DIR .. "/quran_home.lua")
    local ids, rows = {}, {}
    for _i, t in ipairs(H.TABS) do
        ids[#ids + 1] = t.id
        rows[#rows + 1] = t.id .. ":" .. table.concat(t.rows or {}, ",")
    end
    eq(table.concat(ids, ","), "read,quran,study,library", "home-window: four tabs, Read first")
    eq(table.concat(rows, " "),
        "read: quran:surahs,juz,goto_ayah,search study:language,themes,reading library:my_books,get_books,content,library",
        "home-window: the rows of each tab")
    eq(H.TABS[4].needs, true, "home-window: what needs a look is under Library")
    local fake = setmetatable({ quran = {}, books = { {}, {} }, data = { assets = function() return {} end } },
        { __index = H.Home })
    local doors = H.Home.doors(fake)
    local missing = {}
    for _i, t in ipairs(H.TABS) do
        for _j, id in ipairs(t.rows or {}) do
            if not (doors[id] and doors[id].text and type(doors[id].open) == "function") then
                missing[#missing + 1] = id
            end
        end
    end
    eq(table.concat(missing, ","), "", "home-window: every row has its door")
    eq(doors.my_books.right, "2", "home-window: My books says how many books")
    local keep_show, shown = UIM.show, nil
    UIM.show = function(_, w) shown = w end
    eq(H.show({ ui = { document = {} }, _is_quran_book = false }), nil, "home-window: not over another book")
    eq(shown and shown.text, "The Quran home opens in a Quran book or in the file browser.",
        "home-window: it says where it opens")
    UIM.show = keep_show
    for _i, n in ipairs(names) do package.loaded[n] = keep[n] end
end)() end

-- The end of the checks. The summary, and the pass line when the run has
-- earned it, come from the head of this file once this point is reached.
