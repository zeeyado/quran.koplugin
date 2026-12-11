--[[--
quran_assets.lua — v1.12 hub: Library & assets (the asset manager).

Fetches two manifests from GitHub release assets:
  dicts.json    (quran-ebook scripts/package_release.py: plugin +
                 dictionary/data ZIPs; hosted on THIS repo's rolling
                 "assets" bucket since the 2026-07 repo split)
  catalog.json  (quran-ebook scripts/gen_catalog.py: the released EPUB
                 variants; hosted on quran-ebook's releases)
and drives the install/update screens inside the Quran browser.

Download + extract follow KOReader's own ways: the NetworkMgr gate, http
with socketutil timeouts, the transfer itself in a process of its own
that the reader can end with a tap (Trapper, as KOReader's Wikipedia
lookups and its OPDS sync do; see "Network + integrity"), unpackArchive
(Device method, ffi/archiver fallback when the device build lacks it). Integrity: sha256 (ffi/sha2) checked
against the manifest before anything is moved into place. Book identity
follows the catalog contract: variant id = filename stem, with
old_filename as the pre-sweep fallback.

Asset source: "official" (the two split homes below) or "test" (the
rolling test-build pre-release on quran-ebook, a SINGLE full-parity
bucket for books and assets alike: test builds, replaced often; a
pre-release can never be `latest`, so it has its own switch). Until the
first official release the test build is the DEFAULT source, because
the official homes hold nothing yet (DEFAULT_SOURCE below). Manifests
embed absolute official URLs, so every fetched URL is re-based through
M.resolveUrl. GPL-3.0.
]]

local logger = require("logger")
local _ = require("gettext")
-- the data layer: one state for the session, shared with the modules that
-- read the packages (an install tells them, see quran_data.lua)
local Data = dofile((debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$") or ".")
    .. "/quran_data.lua")

-- Post-split homes (2026-07): books release from quran-ebook; dict/data
-- packages and the plugin itself release from THIS repo's rolling
-- "assets" bucket (populated at the first beta packaging; until then
-- official-mode fetches 404 exactly as they did pre-split, when no zip
-- was ever a release asset).
local OFFICIAL_BOOKS_BASE = "https://github.com/zeeyado/quran-ebook/releases/latest/download"
local OFFICIAL_DICTS_BASE = "https://github.com/zeeyado/quran.koplugin/releases/download/assets"
local TEST_BASE = "https://github.com/zeeyado/quran-ebook/releases/download/test-build"

local M = {}

-- ---------------------------------------------------------------------
-- Pure helpers (unit-tested in dev/check_plugin_helpers.lua)
-- ---------------------------------------------------------------------

-- ONE compare for every version the plugin reads: the plugin's own, a
-- package's, a book's. A version is numbers with dots between them, as
-- many as it has ("1.10" after "1.9", "0.1.1" after "0.1.0", "1.0" the same
-- as "1.0.0"), then a stage (a, b, rc) and a ".devN" where it has them, as
-- books carry them: 1.0.0.dev3 < 1.0.0a1 < 1.0.0b1 < 1.0.0b2.dev3 < 1.0.0b2
-- < 1.0.0rc1 < 1.0.0 < 1.0.1.dev1. The part after "+" is not compared (the
-- commit and the day of a build between two releases). The test channel's
-- stamps are two numbers, 9.MMDDN before 2026-12-09 and 9.YYMMDDNN since,
-- and sort in that order: 9.12033 < 9.26120900 < 9.26120901.
-- versionKey: such a version as a key; nil for a text that is none.
local STAGE_RANK = { a = 1, b = 2, rc = 3 }
local function versionKey(v)
    v = M.shownVersion(v)
    if not v then return nil end
    local nums = {}
    local first, rest = v:match("^(%d+)(.*)$")
    if not first then return nil end
    nums[1] = tonumber(first)
    while true do
        local n, tail = rest:match("^%.(%d+)(.*)$")
        if not n then break end
        nums[#nums + 1] = tonumber(n)
        rest = tail
    end
    local stage, stage_n, after = rest:match("^(%a+)(%d+)(.*)$")
    if stage then
        if not STAGE_RANK[stage] then return nil end
        rest = after
    end
    local dev, after_dev = rest:match("^%.dev(%d+)(.*)$")
    if dev then rest = after_dev end
    if rest ~= "" then return nil end
    return {
        nums = nums,
        -- a stage sorts before the release; a .devN alone before a stage
        stage = stage and STAGE_RANK[stage] or (dev and 0 or 4),
        stage_n = tonumber(stage_n) or 0,
        -- a .devN sorts before what it leads to
        final = dev and 0 or 1,
        dev = tonumber(dev) or 0,
    }
end

-- -1, 0 or 1: a before, the same as, or after b. Missing numbers are 0.
local function compareKeys(a, b)
    for i = 1, math.max(#a.nums, #b.nums) do
        local x, y = a.nums[i] or 0, b.nums[i] or 0
        if x ~= y then return x < y and -1 or 1 end
    end
    for _i, field in ipairs({ "stage", "stage_n", "final", "dev" }) do
        if a[field] ~= b[field] then return a[field] < b[field] and -1 or 1 end
    end
    return 0
end

--- Pure: is the version `candidate` newer than `current`? A candidate that
--- is no version is never newer; any version is newer than a missing or
--- unreadable one (a package without a record of its version).
function M.versionNewer(candidate, current)
    local a = versionKey(candidate)
    if not a then return false end
    local b = versionKey(current)
    if not b then return true end
    return compareKeys(a, b) > 0
end

-- ---------------------------------------------------------------------
-- A book's version. Every book says which build made it: on its title
-- page and in its package file (the "generator" line). A book keeps its
-- version until it changes: a publish keeps the published file of a book
-- whose content is the same, so the catalog names a version per book,
-- and a newer version on the server means a changed book.
-- ---------------------------------------------------------------------

--- Pure: the version a book carries, from its package file's text.
function M.versionFromOpf(opf)
    if type(opf) ~= "string" then return nil end
    local v = opf:match('<meta name="generator" content="quran%-ebook ([^"]*)"')
    v = v and v:match("^%s*(.-)%s*$")
    return (v and v ~= "") and v or nil
end

--- Pure: a version as a reader is shown it, without the part after "+"
--- (the commit and the day of a build between two releases).
function M.shownVersion(v)
    if type(v) ~= "string" or v == "" then return nil end
    local shown = v:match("^([^+]*)")
    return (shown ~= "") and shown or nil
end

--- Pure: is the book version `candidate` newer than `current`? true or
--- false; nil when one of them is missing or cannot be read as a version
--- (then nothing is concluded from the versions). The same compare as
--- versionNewer.
function M.bookVersionNewer(candidate, current)
    local a, b = versionKey(candidate), versionKey(current)
    if not a or not b then return nil end
    return compareKeys(a, b) > 0
end

-- Pure: the two versions of an update for the right-hand end of a row,
-- or the new one alone where both would not fit (24 bytes; the arrow is
-- three of them).
local function bothVersions(have, want)
    local both = "v" .. have .. " \226\134\146 v" .. want      -- →
    return (#both <= 24) and both or ("\226\134\146 v" .. want)
end

--- Pure: the right-hand text of a book's row in My books. Its version;
--- with an update, both versions, or only the new one where both would
--- be too long for a row; the sign alone where no version names it (a
--- renamed edition, another build of the same version).
function M.bookVersionLabel(installed, server, flagged)
    local have, want = M.shownVersion(installed), M.shownVersion(server)
    if flagged then
        if have and want and have ~= want then
            return bothVersions(have, want)
        end
        return "\226\154\160"   -- ⚠
    end
    return have and ("v" .. have) or nil
end

--- Pure: the version lines of a book's window (one thought per line).
function M.bookVersionLines(installed, server, on_device)
    local have, want = M.shownVersion(installed), M.shownVersion(server)
    if not on_device then
        return want and { _("Version:") .. " v" .. want } or {}
    end
    if have and want and have ~= want then
        local older = M.bookVersionNewer(server, installed) == false
        return { _("On this device:") .. " v" .. have,
            _("On the server:") .. " v" .. want .. (older and (" " .. _("(older)")) or "") }
    end
    if have then return { _("Version:") .. " v" .. have } end
    return want and { _("On the server:") .. " v" .. want } or {}
end

-- Merge the manifest's dict list with what is on disk and what this
-- manager previously recorded. installed_map: {name -> dir holding the
-- .ifo}; recorded: {name -> {version = "1.1"}} (nil for dicts installed
-- by hand, before the manager existed).
-- Returns a name-sorted list of {entry, dir, state, installed_version}
-- with state: "absent" | "current" | "update" | "unknown" | "differs".
-- "unknown": files put there by hand, never compared. "differs": a
-- comparison with the manifest's file list found another build than the
-- one the manifest has now (recorded as {differs = true, against =
-- version}; a newer manifest version makes it "unknown" again).
function M.mergeDictState(manifest_dicts, installed_map, recorded)
    local out = {}
    for _i, d in ipairs(manifest_dicts or {}) do
        local dir = installed_map and installed_map[d.name]
        local rec = recorded and recorded[d.name]
        local have = rec and rec.version
        local state
        if not dir then
            state = "absent"
        elseif not have then
            state = (rec and rec.differs and rec.against == d.version)
                and "differs" or "unknown"
        elseif M.versionNewer(d.version, have) then
            state = "update"
        else
            state = "current"
        end
        table.insert(out, {
            entry = d, dir = dir, state = state, installed_version = have,
        })
    end
    table.sort(out, function(a, b) return a.entry.name < b.entry.name end)
    return out
end

-- The first button of a package's window, and the line under its name
-- that says what is on the device (nil when nothing is).
function M.packageAction(it)
    local e = it.entry
    local tail = " v" .. e.version .. " (" .. M.friendlySize(e.size) .. ")"
    if it.state == "absent" then
        return _("Install") .. tail, nil
    elseif it.state == "update" then
        return _("Update to") .. tail,
            _("On this device:") .. " v" .. (it.installed_version or "?")
    elseif it.state == "unknown" then
        return _("Reinstall") .. tail,
            _("Put here by hand.") .. "\n" .. _("Its version is not known.")
    elseif it.state == "differs" then
        return _("Replace with") .. tail,
            _("Put here by hand.") .. "\n" .. _("It is another build.")
    end
    return _("Reinstall") .. tail, _("On this device:") .. " v" .. e.version
end

-- The right-hand text of a package's row, by its state. absent_text is
-- what a package that is not installed shows (its version and size). An
-- update shows both versions where they fit, as a book's row does.
function M.stateLabel(it, absent_text)
    local e = it.entry
    if it.state == "update" then
        return bothVersions(it.installed_version or "?", e.version)
    elseif it.state == "unknown" then
        return _("installed")
    elseif it.state == "differs" then
        return "\226\137\160 v" .. e.version   -- ≠: another build than the manifest's
    elseif it.state == "current" then
        return "v" .. e.version
    end
    return absent_text
end

-- How many of a merged list are in each state, and the bytes its updates
-- would download: { installed, total, update, unknown, differs, bytes }.
function M.countStates(merged)
    local c = { installed = 0, total = 0, update = 0, unknown = 0, differs = 0, bytes = 0 }
    for _i, it in ipairs(merged or {}) do
        c.total = c.total + 1
        if it.state ~= "absent" then c.installed = c.installed + 1 end
        if it.state == "update" then
            c.update = c.update + 1
            c.bytes = c.bytes + (tonumber(it.entry.size) or 0)
        elseif it.state == "unknown" then
            c.unknown = c.unknown + 1
        elseif it.state == "differs" then
            c.differs = c.differs + 1
        end
    end
    return c
end

-- Compare the files of a package that lies in `dir` with the list its
-- manifest entry gives ("files": { {name, size, sha256}, ... }, the files
-- inside the package). Sizes first (free), checksums only when every size
-- agrees. Returns "same", "differs", or nil when the manifest names no
-- files for it (an older manifest: nothing can be said).
function M.compareWithList(entry, dir, size_of, sha_of)
    local files = entry and entry.files
    if type(files) ~= "table" or #files == 0 or not dir then return nil end
    for _i, f in ipairs(files) do
        local size = size_of(dir .. "/" .. f.name)
        if size == nil or (f.size and size ~= f.size) then return "differs" end
    end
    for _i, f in ipairs(files) do
        if f.sha256 and sha_of(dir .. "/" .. f.name) ~= f.sha256 then
            return "differs"
        end
    end
    return "same"
end

-- A path for a row that has room for `max` letters: whole when it fits,
-- else as many of its last folders as fit, behind "…/".
function M.shortPath(path, max)
    path = tostring(path or "")
    max = max or 30
    if #path <= max then return path end
    local parts = {}
    for part in path:gmatch("[^/]+") do parts[#parts + 1] = part end
    local out = parts[#parts] or path
    for i = #parts - 1, 1, -1 do
        local longer = parts[i] .. "/" .. out
        if #longer + 4 > max then break end   -- 4 = the bytes of "…/"
        out = longer
    end
    return "\226\128\166/" .. out   -- …/
end

-- ---- Shared facet taxonomy (owner presentation pass 2026-07-20) ------
-- The catalog is the single source: languages map (code -> {en, native}),
-- stamped shelf labels (axes.layout_shelf / script_shelf), and the
-- translator-first entry-title formula — identical to scripts/gen_opds.py
-- so the plugin's Books screens and the OPDS feeds present the SAME tree.

-- Language code of the variant's language entry way; nil for bare Arabic.
-- Glosses-only wbw surfaces under its GLOSS language.
function M.variantLang(v)
    local a = v.axes or {}
    local layer = a.translation or a.tafsir_as_text
    return (layer and layer.language) or a.gloss_language
end

-- "English · native" shelf title; collapses when identical/unknown.
function M.langShelfTitle(code, langs)
    local L = langs and langs[code]
    local en = (L and L.en) or code
    local native = L and L.native
    if not native or native == "" or native == en then return en end
    return en .. " · " .. native
end

-- Split a variant into its identity NAME (translator/edition, or nil for
-- bare Arabic) and the ordered FACETS list (language, script, layout, gloss,
-- tafsir); entryTitle joins them with " · ". omit: "lang" | "layout" |
-- "script" | nil — a shelf entry never repeats the axis its shelf fixes
-- (nil = the full neutral title). MUST stay identical to gen_catalog.py
-- _title_en (neutral) and gen_opds.py _entry_title (scoped).
local ORTHO_LABELS = { uthmani = "Uthmani", indopak = "IndoPak" }

--- Canonical book title (owner formula 2026-07-22): LANGUAGE-first, always
--- complete —
---   <Language | "Arabic"> · <translator/tafsir> · <riwayah> · <script> · <layout>
--- + gloss/tafsir-popup tails. Riwayah + script always show (even the Hafs ·
--- Uthmani default). omit drops the shelf's fixed axis.
-- omit accepts a single axis key OR a set of them (the recursive facet
-- tree consumes several axes on the way down; every consumed axis
-- drops out of the row titles).
local function omitted(omit, key)
    if type(omit) == "table" then return omit[key] end
    return omit == key
end

function M.entryTitle(v, langs, omit)
    local a = v.axes or {}
    local layer = a.translation or a.tafsir_as_text
    local parts = {}
    -- 1. language (translation/gloss language) — or "Arabic" for bare Arabic
    if not omitted(omit, "lang") then
        local code = (layer and layer.language) or a.gloss_language
        if code then
            local L = langs and langs[code]
            table.insert(parts, (L and L.en) or code)
        else
            table.insert(parts, _("Arabic"))
        end
    end
    -- 2. translator / tafsir edition name
    if layer and layer.name then table.insert(parts, layer.name) end
    -- 3. riwayah + script (always present, unless the shelf fixes script)
    if not omitted(omit, "script") then
        if a.riwayah then table.insert(parts, (a.riwayah:gsub("^%l", string.upper))) end
        local ortho = ORTHO_LABELS[a.orthography]
        if ortho then table.insert(parts, ortho) end
    end
    -- 4. layout / type
    local glosses_only = a.gloss_language and not layer
    if not omitted(omit, "layout") then
        local layout = a.layout_label or ""
        if glosses_only then layout = layout .. " · glosses only" end
        -- a named popup tafsir replaces the generic layout mention
        if a.tafsir_name then layout = layout:gsub(" %+ tafsir popup", "") end
        if layout ~= "" then table.insert(parts, layout) end
    elseif glosses_only then
        table.insert(parts, "glosses only")
    end
    -- 5. gloss language (only when it differs from the translation)
    if layer and a.gloss_language and a.gloss_language ~= layer.language then
        local L = langs and langs[a.gloss_language]
        table.insert(parts, ((L and L.en) or a.gloss_language) .. " glosses")
    end
    -- 6. named popup tafsir
    if a.tafsir_name then table.insert(parts, a.tafsir_name .. " popup") end
    if #parts == 0 then return v.id or "?" end
    return table.concat(parts, " · ")
end

-- Language shelves, sorted by English title (parity with languages.xml).
function M.groupByLanguage(variants, langs)
    local by = {}
    for _i, v in ipairs(variants or {}) do
        local c = M.variantLang(v)
        if c then
            if not by[c] then
                by[c] = { code = c, label = M.langShelfTitle(c, langs),
                          variants = {} }
            end
            table.insert(by[c].variants, v)
        end
    end
    local out = {}
    for _c, g in pairs(by) do table.insert(out, g) end
    table.sort(out, function(x, y) return x.label:lower() < y.label:lower() end)
    return out
end

-- Shelves from a stamped label field ("layout_shelf" | "script_shelf"),
-- alphabetical (parity with layouts.xml/scripts.xml). Degrades to the
-- raw axes when an older catalog lacks the stamp.
function M.groupByShelf(variants, field)
    local by, order = {}, {}
    for _i, v in ipairs(variants or {}) do
        local a = v.axes or {}
        local label = a[field]
        if not label then
            label = (field == "layout_shelf") and (a.layout_label or "?")
                or ((a.riwayah or "?") .. " · " .. (a.orthography or "?"))
        end
        if not by[label] then
            by[label] = {}
            table.insert(order, label)
        end
        table.insert(by[label], v)
    end
    table.sort(order, function(x, y) return x:lower() < y:lower() end)
    local out = {}
    for _i, label in ipairs(order) do
        table.insert(out, { label = label, variants = by[label] })
    end
    return out
end

-- Match a local EPUB filename against the catalog: current name first,
-- then the pre-sweep name (catalog carries old_filename for exactly this).
function M.matchVariantForFile(variants, filename)
    -- Exact current-name match wins over an old_filename match, so a live
    -- edition whose filename happens to equal some OTHER variant's pre-sweep
    -- name is never mis-flagged as outdated (owner review 2026-07-22).
    for _i, v in ipairs(variants or {}) do
        if v.filename == filename then return v end
    end
    for _i, v in ipairs(variants or {}) do
        if v.old_filename == filename then return v end
    end
end

function M.friendlySize(bytes)
    if type(bytes) ~= "number" then return "" end
    if bytes >= 1024 * 1024 then
        return string.format("%.0f MB", bytes / (1024 * 1024))
    end
    return string.format("%.0f KB", bytes / 1024)
end

-- ---------------------------------------------------------------------
-- Small UI utilities (lazy requires: the module must stay loadable in
-- the dev-check harness with only logger/gettext stubbed)
-- ---------------------------------------------------------------------

local function notify(text, warn)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{
        text = text,
        icon = warn and "notice-warning" or nil,
    })
end

-- What a task returns as its error when the reader ended it. Not a fault:
-- the note after it says "Stopped." and a batch ends there.
M.CANCELLED = "ended by the reader"

-- Can a transfer be ended by a tap here? Only inside a coroutine (every
-- network entry runs in one, see online()), where a process of its own
-- could be started and could do the transfer, and never on macOS: there
-- a forked process may not look a name up (the system's network library
-- is not made for it, and the process dies; seen in the real app on
-- 2026-12-01, the system's crash report names getaddrinfo "on child side
-- of fork pre-exec"). os_name: for the checks; the system's own otherwise.
function M.canCancel(os_name)
    return M.inCoroutine() and not M._no_subprocess
        and (os_name or jit.os) ~= "OSX"
end

-- Is this code running inside a coroutine? Lua 5.1 answers nil on the
-- main thread, and KOReader's LuaJIT does too. A LuaJIT built with the
-- habits of Lua 5.2 names the main thread and adds `true`. Both are read
-- here, so the answer does not hang on how a LuaJIT was built.
-- running: for the checks; the language's own otherwise.
function M.inCoroutine(running)
    local co, is_main = (running or coroutine.running)()
    return co ~= nil and not is_main
end

-- Paint a progress message, run the task, close the message.
-- fn returns (result) or (nil, err); a thrown error becomes (nil, msg).
-- net = the task holds a transfer: while that runs, a tap on the message
-- ends it (transfer() below), and the message says so.
local function withInfo(text, fn, net)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    if net and M.canCancel() then
        text = text .. "\n" .. _("Tap to cancel.")
    end
    local info = InfoMessage:new{ text = text }
    -- know when the message is gone, by the reader's tap or by us
    local on_close = info.onCloseWidget
    info.onCloseWidget = function(widget, ...)
        info._q_closed = true
        if on_close then return on_close(widget, ...) end
    end
    UIManager:show(info)
    UIManager:forceRePaint()
    local outer = M._busy
    M._busy = info
    local ok, r1, r2 = pcall(fn)
    M._busy = outer
    if not info._q_closed then UIManager:close(info) end
    if not ok then
        logger.info("quran.koplugin: assets task failed:", r1)
        return nil, tostring(r1)
    end
    return r1, r2
end

-- The note after a task that did not go through. `lead` says what was
-- being done, when the error's own words do not.
local function notifyFailure(err, lead)
    if err == M.CANCELLED then
        notify(_("Stopped."))
        return
    end
    notify((lead and (lead .. "\n") or "") .. (err or "?"), true)
end

-- Run fn once the device is connected, in a coroutine of its own, which
-- is what lets a transfer inside it be ended by a tap.
-- "Connected", not KOReader's "online": that one looks a name up first,
-- inside the app, with no limit of ours, and where the device is
-- connected but the lookup fails it drops the task without a word. Here
-- the lookup is part of the transfer: it has the transfer's limits, a
-- tap ends it, and a failure is said in the plugin's own words.
local function online(fn)
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenConnected(function()
        require("ui/trapper"):wrap(fn)
    end)
end

-- Is the device connected right now? Asks only (never a Wi-Fi question,
-- never a request); false when KOReader cannot say.
local function connected()
    local ok, yes = pcall(function()
        return require("ui/network/manager"):isConnected()
    end)
    return ok and yes and true or false
end

-- The question after an install that needs a restart, by what the device
-- can do (owner 2026-07-26: "asks 'restart koreader now' but gives no
-- restart button"; 2026-12-01: "would be nice to have the proper restart
-- button"). Where KOReader can restart itself (Device:canRestart) this
-- is its own question with "Restart now". Where it cannot (Android, the
-- macOS app) KOReader's own menu offers only "Exit"; the question then
-- offers that same exit, so that one tap closes KOReader and the reader
-- opens it again. Returns "restart" or "exit" (what was offered).
function M.restartOffer(can_restart, has_ask)
    if can_restart and has_ask then return "restart" end
    return "exit"
end

local function askRestart(text)
    local UIManager = require("ui/uimanager")
    local can_restart = false
    local okd, Device = pcall(require, "device")
    if okd and Device and Device.canRestart then
        can_restart = Device:canRestart() and true or false
    end
    if M.restartOffer(can_restart, UIManager.askForRestart ~= nil) == "restart" then
        UIManager:askForRestart(text .. "\n" .. _("Restart KOReader now?"))
        return
    end
    local ConfirmBox = require("ui/widget/confirmbox")
    local Event = require("ui/event")
    UIManager:show(ConfirmBox:new{
        text = text .. "\n" .. _("KOReader cannot restart here.")
            .. "\n" .. _("Close it now and open it again?"),
        ok_text = _("Close KOReader"),
        cancel_text = _("Later"),
        ok_callback = function()
            -- KOReader ends when its windows are closed, and its own exit
            -- closes only the reader or the file browser: the plugin's
            -- window goes first, or it would be left standing alone
            local browser = M._browser
            if browser and browser.close then pcall(browser.close, browser) end
            UIManager:broadcastEvent(Event:new("Exit"))
        end,
    })
end

-- Prepare a URL for the active asset source: trim stray whitespace and
-- newlines (input dialogs and hand-edited manifests carry them; a
-- trailing newline makes GitHub answer 400 Bad Request), and in "test"
-- mode re-base EITHER official home onto the test-build pre-release
-- (manifests embed absolute official paths; test-build is one bucket).
function M.resolveUrl(url, source)
    url = tostring(url or ""):match("^%s*(.-)%s*$")
    if source == "test" then
        for _i, base in ipairs({ OFFICIAL_BOOKS_BASE, OFFICIAL_DICTS_BASE }) do
            if url:sub(1, #base) == base then
                url = TEST_BASE .. url:sub(#base + 1)
                break
            end
        end
    end
    return url
end

-- ---------------------------------------------------------------------
-- Network + integrity
-- ---------------------------------------------------------------------

-- THE NETWORK NEVER HOLDS THE APP (2026-12-01). A reader's e-reader stood
-- still on "Fetching dictionary catalog…" until KOReader was killed: a
-- request made in the app's own process stops everything until the
-- server answers or a timeout ends it, and a name lookup has no timeout
-- at all. So:
--   * A transfer runs in a process of its own (transfer() below). The app
--     stays awake, and a tap on the progress note ends the transfer,
--     whatever it was waiting for.
--   * A transfer ends by itself: after LIST_BLOCK or FILE_BLOCK seconds
--     without a byte, and when it takes longer in all than its allowance
--     (the lists: LIST_TOTAL; a file: a minute plus its size at
--     FILE_FLOOR bytes a second). KOReader's own sinks keep the second
--     limit; the plain ones this module used before did not.
--   * Only the transfer runs there. What follows it (the checksum, the
--     unpacking, the records) runs in the app, so nothing the app must
--     remember is lost with the other process.
--   * The app keeps a last word: a transfer that is not back LIST_GRACE or
--     FILE_GRACE seconds after its own limits is ended as a tap would end
--     it (a name lookup that hangs has no limit of its own).
-- Where the transfer cannot run in a process of its own it runs in the
-- app, with the same limits (the app waits, as it did before): on macOS
-- (see canCancel), where no process can be started, where the process
-- ends without an answer (then for the rest of the session), and for a
-- caller that is not inside a coroutine.
local LIST_BLOCK, LIST_TOTAL, LIST_GRACE = 10, 30, 15
local FILE_BLOCK, FILE_GRACE = 15, 30
local FILE_FLOOR = 20 * 1024

-- Pure: the seconds a file of this size may take in all.
function M.transferAllowance(size)
    return 60 + math.ceil((tonumber(size) or 0) / FILE_FLOOR)
end

-- Pure: a failed transfer in a reader's words. `code` is what the
-- request gave: an HTTP status, or the socket library's word.
function M.netError(code)
    if code == M.CANCELLED then return code end
    local status = tonumber(code)
    if status then
        if status == 404 then return _("Not on the server (404).") end
        if status >= 500 then
            return _("The server has a fault") .. " (" .. status .. ")."
                .. "\n" .. _("Try again in a while.")
        end
        return _("The server answered") .. " " .. status .. "."
    end
    local word = tostring(code or "")
    if word == "timeout" or word == "wantread" or word == "wantwrite"
            or word == "sink timeout" then
        return _("The server did not answer.")
            .. "\n" .. _("Check the Wi-Fi and try again.")
    end
    return _("No connection to the server.")
        .. "\n" .. _("Check the Wi-Fi and try again.")
        .. (word ~= "" and ("\n(" .. word .. ")") or "")
end

-- One request, in whatever process calls it. sink_of(socketutil) makes
-- the sink once the limits are set (KOReader's sinks read them then).
-- Returns true, or nil and the raw code.
local function request(url, sink_of, block, total)
    local socket = require("socket")
    local socketutil = require("socketutil")
    local http = require("socket.http")
    url = M.resolveUrl(url, M.assetSource())
    socketutil:set_timeout(block, total)
    local sink, sink_err = sink_of(socketutil)
    if not sink then
        socketutil:reset_timeout()
        return nil, sink_err or "no sink"
    end
    local code, _headers, status = socket.skip(1, http.request{
        url = url,
        sink = sink,
    })
    socketutil:reset_timeout()
    if code ~= 200 then
        logger.info("quran.koplugin: fetch failed:", url, status or code)
        return nil, tostring(code or "connection failed")
    end
    return true
end

-- Run one transfer so that the reader can end it. task() returns
-- (true, value) or (nil, raw code); both must be plain values, they cross
-- from one process to the other. last_word: seconds after which the app
-- ends it. Returns the same, or nil, M.CANCELLED.
local function transfer(task, last_word)
    local info = M._busy
    if not (info and M.canCancel()) then return task() end
    local UIManager = require("ui/uimanager")
    local Trapper = require("ui/trapper")
    local function watchdog()
        info._q_overdue = true
        UIManager:close(info)    -- as a tap does: the other process is ended
    end
    UIManager:scheduleIn(last_word, watchdog)
    local completed, ok, value = Trapper:dismissableRunInSubprocess(task, info)
    UIManager:unschedule(watchdog)
    if completed then
        if ok ~= nil or value ~= nil then return ok, value end
        -- the other process ended without an answer: it cannot do a
        -- transfer on this system. Here, and in the app from now on.
        M._no_subprocess = true
        logger.info("quran.koplugin: the transfer's process gave no answer; transfers run in the app from now on")
        return task()
    end
    if info._q_overdue then return nil, "timeout" end
    if info._q_closed then return nil, M.CANCELLED end
    -- no process could be started on this device: in the app, from now on
    M._no_subprocess = true
    logger.info("quran.koplugin: no process for a transfer; it runs in the app")
    return task()
end

-- KOReader's bundled JSON decodes null to a FUNCTION sentinel (truthy!) —
-- "axes": {"translation": null} would otherwise index like a real layer.
-- JSON can't encode functions, so any function value IS a null: drop it.
function M.scrubNulls(t)
    if type(t) ~= "table" then return t end
    for k, v in pairs(t) do
        if type(v) == "function" then
            t[k] = nil
        elseif type(v) == "table" then
            M.scrubNulls(v)
        end
    end
    return t
end

function M.fetchJSON(url)
    local JSON = require("json")
    local ok, body = transfer(function()
        local chunks = {}
        local rok, code = request(url, function(socketutil)
            return (socketutil.table_sink(chunks))
        end, LIST_BLOCK, LIST_TOTAL)
        if not rok then return nil, code end
        return true, table.concat(chunks)
    end, LIST_TOTAL + LIST_GRACE)
    if not ok then return nil, M.netError(body) end
    local decoded, data = pcall(JSON.decode, body)
    if not decoded or type(data) ~= "table" then
        return nil, _("invalid manifest")
    end
    return M.scrubNulls(data)
end

-- size: the file's size as its list gives it (its allowance of time)
local function downloadFile(url, dest, size)
    local ok, code = transfer(function()
        local f = io.open(dest, "w")
        if not f then return nil, "cannot write" end
        local rok, rcode = request(url, function(socketutil)
            return socketutil.file_sink(f)
        end, FILE_BLOCK, M.transferAllowance(size))
        pcall(f.close, f)   -- the sink closes it at a good end only
        if not rok then return nil, rcode end
        return true
    end, M.transferAllowance(size) + FILE_GRACE)
    if not ok then
        os.remove(dest)
        if code == "cannot write" then
            return nil, _("Cannot write to:") .. " " .. dest
        end
        return nil, M.netError(code)
    end
    return true
end

function M.sha256File(path)
    local sha2 = require("ffi/sha2")
    local f = io.open(path, "rb")
    if not f then return nil end
    local append = sha2.sha256()
    while true do
        local chunk = f:read(256 * 1024)
        if not chunk then break end
        append(chunk)
    end
    f:close()
    return append()
end

-- Download entry.url to dest and verify entry.sha256 (when present).
local function verifiedDownload(entry, dest)
    local ok, err = downloadFile(entry.url, dest, entry.size)
    if not ok then return nil, err end
    if entry.sha256 then
        if M.sha256File(dest) ~= entry.sha256 then
            os.remove(dest)
            return nil, _("Checksum mismatch. The download was corrupted, please try again.")
        end
    end
    return true
end

-- ---------------------------------------------------------------------
-- Archive extraction: Device:unpackArchive where KOReader has it, else
-- the same algorithm here
-- ---------------------------------------------------------------------
-- Device:unpackArchive has no API-stability guarantee: some builds never
-- had it ("attempt to call method 'unpackArchive' (a nil value)" on
-- Android and Kobo), and KOReader's nightly builds no longer have it (a
-- nightly of 2026-11-18). Where it is missing, this runs a faithful port
-- of its algorithm on ffi/archiver's Archiver.Reader, the primitive the
-- Device method itself wraps, present wherever KOReader runs (libarchive
-- is linked into every build). Where KOReader has the method, the method
-- runs (older KOReader keeps working). The contract is the Device
-- method's: true, or false and the reason; the archive is removed on
-- success. Every install unpacks into a folder of its own (installPackage
-- below), never into the folder a package is read from.
function M.unpackArchive(archive, extract_to, with_stripped_root)
    local Device = require("device")
    if type(Device.unpackArchive) == "function" then
        return Device:unpackArchive(archive, extract_to, with_stripped_root)
    end

    -- Device method absent on this build — record the version for triage
    -- and extract via ffi/archiver directly (ported from device.lua).
    local rev
    pcall(function() rev = require("version"):getCurrentRevision() end)
    logger.info("quran.koplugin: Device:unpackArchive absent (KOReader",
        tostring(rev), ") — using ffi/archiver fallback")
    local aok, Archiver = pcall(require, "ffi/archiver")
    if not aok or not Archiver or not Archiver.Reader then
        return false, _("Extracting the archive failed: this KOReader build has no archive support.")
    end
    local arc = Archiver.Reader:new()
    local ok = arc:open(archive)
    if ok then
        for entry in arc:iterate() do
            local dest_path = entry.path
            if with_stripped_root then
                local __, tail = dest_path:match("([^/]*)/*(.*)")
                if tail then
                    -- Non-root: strip one level.
                    dest_path = tail
                elseif entry.mode == "directory" then
                    -- Root directory: ignore.
                    goto continue
                else -- luacheck: ignore 542
                    -- Root non-directory: don't strip.
                end
            end
            if not arc:extractToPath(entry.path, extract_to .. "/" .. dest_path) then
                break
            end
            ::continue::
        end
        ok = not arc.err
    end
    if not ok then
        local err = tostring(arc.err)
        arc:close()
        return false, _("Extracting the archive failed:") .. "\n\n(" .. err .. ")"
    end
    arc:close()
    os.remove(archive)
    return true
end

-- ---------------------------------------------------------------------
-- Local state: installed dicts, recorded versions, book folders
-- ---------------------------------------------------------------------

local function dictDataDir()
    local DataStorage = require("datastorage")
    return DataStorage:getDataDir() .. "/data/dict"
end

-- Map dict name -> directory holding its .ifo (recursive scan; manual
-- installs may sit in nested subfolders mirroring output/).
function M.findInstalledDicts(root)
    local lfs = require("libs/libkoreader-lfs")
    local found = {}
    local function scan(dir, depth)
        if depth > 4 then return end
        if lfs.attributes(dir, "mode") ~= "directory" then return end
        for entry in lfs.dir(dir) do
            if entry ~= "." and entry ~= ".." then
                local path = dir .. "/" .. entry
                if lfs.attributes(path, "mode") == "directory" then
                    scan(path, depth + 1)
                elseif entry:match("%.ifo$") then
                    found[entry:sub(1, -5)] = dir
                end
            end
        end
    end
    pcall(scan, root or dictDataDir(), 0)
    return found
end

local function escPat(s)
    return (s:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"))
end

-- Uninstall a StarDict: delete the whole `<name>.*` fileset in its dir
-- (`.ifo/.dict[.dz]/.idx/.syn`) PLUS the stale `<name>.idx.oft` offset
-- cache KOReader builds beside it. Prunes the folder only when it is the
-- dict's own install dir (`.../<name>`) and now empty — never a shared or
-- nested manual-install folder holding other dictionaries. Returns the
-- number of files removed.
function M.removeDictFiles(name, dir)
    local lfs = require("libs/libkoreader-lfs")
    if not (name and dir) or lfs.attributes(dir, "mode") ~= "directory" then
        return 0
    end
    local prefix = "^" .. escPat(name) .. "%."   -- "<name>." — a literal dot
    local removed = 0
    pcall(function()
        for entry in lfs.dir(dir) do
            if entry:match(prefix) then
                if os.remove(dir .. "/" .. entry) then removed = removed + 1 end
            end
        end
    end)
    if dir:match("/" .. escPat(name) .. "$") then
        pcall(function() lfs.rmdir(dir) end)   -- no-op unless empty
    end
    return removed
end

local function assetSettings()
    local DataStorage = require("datastorage")
    local LuaSettings = require("luasettings")
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/quran_assets.lua")
end

-- Active asset source: "official" | "test" (persisted). The default is
-- the test build for now: no official release carries a book catalog or
-- the dictionary and data packages yet, so both official homes answer
-- 404 and a new install would find nothing to download. Set
-- DEFAULT_SOURCE to "official" with the first official release. A source
-- the reader picked is kept either way.
local DEFAULT_SOURCE = "test"
M.DEFAULT_SOURCE = DEFAULT_SOURCE

function M.assetSource()
    local saved = assetSettings():readSetting("asset_source")
    if saved == "test" or saved == "official" then return saved end
    return DEFAULT_SOURCE
end

function M.setAssetSource(src)
    local s = assetSettings()
    s:saveSetting("asset_source", src == "test" and "test" or "official")
    s:flush()
    -- session-cached catalogs belong to the previous source
    M.forgetLists()
end

-- The lists held for this session are dropped, with their times.
function M.forgetLists()
    for _i, key in ipairs({ "_manifest", "_catalog" }) do
        M[key], M[key .. "_at"], M[key .. "_tried"] = nil, nil, nil
    end
end

-- Per-manifest official homes (test mode is one bucket for both)
local function booksBase()
    return M.assetSource() == "test" and TEST_BASE or OFFICIAL_BOOKS_BASE
end

local function dictsBase()
    return M.assetSource() == "test" and TEST_BASE or OFFICIAL_DICTS_BASE
end

-- kind: "dicts" | "data" | "translations". An install by the plugin also
-- records the folder and the files it put there ({ name, size } each):
-- they are the only files a later install of the package may remove. A
-- package found to be the current build by the check of files put there
-- by hand is recorded with its version alone: its files stay the reader's.
local function recordInstall(kind, name, version, dir, files)
    local s = assetSettings()
    local rec = s:readSetting(kind) or {}
    rec[name] = { version = version, dir = dir, files = files }
    s:saveSetting(kind, rec)
    s:flush()
end

-- A package put there by hand that a comparison found to be another build
-- than the manifest's `against` version: it stays the reader's own, shows
-- as such, and no "update all" touches it.
local function recordDiffers(kind, name, against)
    local s = assetSettings()
    local rec = s:readSetting(kind) or {}
    rec[name] = { differs = true, against = against }
    s:saveSetting(kind, rec)
    s:flush()
end

-- Drop the install record so the asset reverts to "absent" (uninstall).
local function forgetInstall(kind, name)
    local s = assetSettings()
    local rec = s:readSetting(kind)
    if rec and rec[name] ~= nil then
        rec[name] = nil
        s:saveSetting(kind, rec)
        s:flush()
    end
end

-- Data packages (dicts.json "data" array) install here; quran_roots.lua
-- looks for its lane-vN.sqlite in the same place.
local function dataInstallDir()
    local DataStorage = require("datastorage")
    return DataStorage:getDataDir() .. "/data/quran"
end

-- Presence probes for manually-installed data packages (file pattern in
-- the install dir), and friendly labels — keyed by manifest name.
local DATA_PROBES = {
    quran_lane = "^lane%-v%d+%.sqlite$",
    quran_qul = "^qul%-v%d+%.sqlite$",
    quran_text = "^text%-v%d+%.sqlite$",
    quran_morphology = "^morphology%-v%d+%.sqlite$",
    quran_connections = "^connections%-v%d+%.sqlite$",
    quran_masaq = "^masaq%-v%d+%.sqlite$",
}
local DATA_LABELS = {
    quran_lane = _("Root explorer data (Lane's Lexicon)"),
    quran_qul = _("QUL connections (themes, topics, similar ayahs)"),
    quran_text = _("Quran text & translation (reader, search)"),
    quran_morphology = _("Word morphology (occurrences, senses, totals)"),
    quran_connections = _("Figures, stories & related ayahs"),
    quran_masaq = _("Word-by-word i'rab (MASAQ · CC BY-NC)"),
}

function M.findInstalledData(root)
    local lfs = require("libs/libkoreader-lfs")
    local found = {}
    local dir = root or dataInstallDir()
    if lfs.attributes(dir, "mode") ~= "directory" then return found end
    pcall(function()
        for entry in lfs.dir(dir) do
            for name, pat in pairs(DATA_PROBES) do
                if entry:match(pat) then
                    found[name] = dir
                end
            end
        end
    end)
    return found
end

-- Uninstall a data package: delete every file in its dir matching the
-- package's probe pattern (e.g. all `lane-v*.sqlite`, superseded versions
-- included). Returns the number of files removed.
function M.removeDataFiles(name, dir)
    local lfs = require("libs/libkoreader-lfs")
    local pat = DATA_PROBES[name]
    if not (pat and dir) or lfs.attributes(dir, "mode") ~= "directory" then
        return 0
    end
    local removed = 0
    pcall(function()
        for entry in lfs.dir(dir) do
            if entry:match(pat) then
                if os.remove(dir .. "/" .. entry) then removed = removed + 1 end
            end
        end
    end)
    return removed
end

-- Downloaded books land in the configured books folder — the SAME
-- setting the book picker uses (Quran:_booksFolder() in main.lua is the
-- single source of truth). Previously this hardcoded <home>/Quran and
-- ignored the setting, so downloads always landed in <home>/Quran even
-- when the user had pointed the plugin elsewhere. Falls back to the
-- KOReader home dir, then the file manager's default dir, then ".", only
-- when _booksFolder() yields nothing (no setting AND no home configured).
local function booksDir(quran)
    local set = quran and quran._booksFolder and quran:_booksFolder()
    if set and set ~= "" then return set end
    local base = G_reader_settings and G_reader_settings:readSetting("home_dir")
    if not base then
        local ok, fmutil = pcall(require, "apps/filemanager/filemanagerutil")
        base = ok and fmutil.getDefaultDir() or "."
    end
    return base .. "/Quran"
end

-- Set of EPUB filenames in the CONFIGURED books folder only:
-- {filename -> dir}. Owner 2026-07-26 (settling the ND-12 scan
-- question): detection follows the books folder (default <home>/Quran
-- or the user's setting) and NOTHING else — no home-root scan, no
-- open-book-dir fold, no reading history. A book kept elsewhere is
-- deliberately unrecognized: predictable beats clever, and sideloads
-- INTO the folder are still seen because this is a listing of that
-- folder, not a ledger.
local function findInstalledBooks(quran)
    local lfs = require("libs/libkoreader-lfs")
    local found = {}
    local dir = booksDir(quran)
    if dir and lfs.attributes(dir, "mode") == "directory" then
        pcall(function()
            for entry in lfs.dir(dir) do
                if entry:match("%.epub$") then found[entry] = dir end
            end
        end)
    end
    return found
end

-- ---------------------------------------------------------------------
-- Manifest/catalog fetch — session cache + a DISK cache for the books
-- catalog, so My books shows full titles every session with NO re-fetch.
-- (The dicts/data manifest stays session-only: its versions drive the
-- install/update state, which must not go stale.) Nothing a reader can tap
-- throws the kept list away: "Refresh catalogs" asks for new lists and
-- keeps the ones in hand until they are here.
--
-- A reader never has to refresh by hand (the maintainer, 2026-12-01: "i
-- had to refresh catalogs first ... why doesnt it check directly?"):
--   * a check the reader asks for ("Check for updates", "Check for
--     plugin update") always asks the server;
--   * a list a screen shows is taken as it is for LIST_FRESH seconds.
--     After that the screen asks the server again by itself, but only
--     when the device is connected already (never a Wi-Fi question for
--     it), and a failure of that asking is silent: the list in hand is
--     shown, and the next try waits LIST_RETRY seconds;
--   * My books is a list of what is on the device: with a book list in
--     hand, however old, it asks nothing. Only a device that never
--     fetched the list fetches it there by itself, once, when it is
--     connected already (showMyBooks); else a row offers the fetch.
-- ---------------------------------------------------------------------

local LIST_FRESH = 3600
local LIST_RETRY = 600

--- Pure: is a list that was fetched at `fetched_at` due for a new asking
--- at `now`? A list without a time is. So is one from the future (the
--- device's clock went back): its age cannot be told.
function M.listIsOld(fetched_at, now)
    fetched_at = tonumber(fetched_at)
    if not fetched_at then return true end
    local age = (now or os.time()) - fetched_at
    return age < 0 or age > LIST_FRESH
end

--- Pure: may the plugin ask again by itself at `now`, when its last own
--- try was at `tried_at` (nil: none)?
function M.mayRetryList(tried_at, now)
    tried_at = tonumber(tried_at)
    if not tried_at then return true end
    local since = (now or os.time()) - tried_at
    return since < 0 or since > LIST_RETRY
end

-- Dedicated LuaSettings store for the persisted catalog (kept out of the
-- main quran_assets settings so it never bloats them).
local function assetCacheStore()
    local DataStorage = require("datastorage")
    local LuaSettings = require("luasettings")
    return LuaSettings:open(DataStorage:getSettingsDir() .. "/quran_asset_cache.lua")
end

local function cacheKeyFor(cache_key)   -- "_catalog" -> "catalog_official"
    return cache_key:gsub("^_", "") .. "_" .. M.assetSource()
end

function M.readAssetCache(cache_key)
    local ok, store = pcall(assetCacheStore)
    if not ok or not store then return nil end
    local data = store:readSetting(cacheKeyFor(cache_key))
    return (type(data) == "table") and data or nil
end

-- When the kept list was fetched (seconds; nil for a list kept by an
-- older plugin, which makes it due for a new asking).
function M.readAssetCacheTime(cache_key)
    local ok, store = pcall(assetCacheStore)
    if not ok or not store then return nil end
    return tonumber(store:readSetting(cacheKeyFor(cache_key) .. "_at"))
end

function M.writeAssetCache(cache_key, data, at)
    local ok, store = pcall(assetCacheStore)
    if not ok or not store then return end
    store:saveSetting(cacheKeyFor(cache_key), data)
    store:saveSetting(cacheKeyFor(cache_key) .. "_at", at or os.time())
    store:flush()
end

-- The kept lists are deleted from disk. No row of the Library does this
-- (until 2026-12-02 "Refresh catalogs" did, and My books then showed file
-- names until the reader fetched the list again, also after a restart).
function M.clearAssetCache()
    local ok, store = pcall(assetCacheStore)
    if not ok or not store then return end
    for _i, k in ipairs({ "catalog", "manifest" }) do
        for _j, src in ipairs({ "_official", "_test" }) do
            store:delSetting(k .. src)
            store:delSetting(k .. src .. "_at")
        end
    end
    store:flush()
end

-- A list just fetched: held for the session with its time, and the books
-- catalog kept on disk too.
local function holdList(cache_key, data)
    M[cache_key] = data
    M[cache_key .. "_at"] = os.time()
    M[cache_key .. "_tried"] = nil
    if cache_key == "_catalog" then M.writeAssetCache(cache_key, data, M[cache_key .. "_at"]) end
end

-- Catalog for a LOCAL list (My books): session cache, else the disk cache —
-- never the network. nil only when it has genuinely never been fetched.
function M.cachedCatalog()
    if not M._catalog then
        M._catalog = M.readAssetCache("_catalog")
        M._catalog_at = M._catalog and M.readAssetCacheTime("_catalog") or nil
    end
    return M._catalog
end

-- quiet: nobody asked for this fetch (a screen does it by itself): a
-- failure is not said, and cb gets what is in hand (nil: nothing).
local function ensureFetched(cache_key, url, label, cb, force, quiet)
    -- only the books catalog persists to disk (see the section note)
    if cache_key == "_catalog" then M.cachedCatalog() end
    local have = M[cache_key]
    -- asked again by the plugin itself: the list in hand is old, the
    -- device is connected, and the last such try is not a moment ago
    local by_itself = false
    if have and not force then
        by_itself = M.listIsOld(M[cache_key .. "_at"])
            and M.mayRetryList(M[cache_key .. "_tried"]) and connected()
        if not by_itself then return cb(have) end
        M[cache_key .. "_tried"] = os.time()
    end
    online(function()
        local data, err = withInfo(label, function()
            return M.fetchJSON(url)
        end, true)
        if not data then
            -- nobody asked for this try: no note, the list in hand
            if by_itself or quiet then return cb(have) end
            notifyFailure(err, _("Could not fetch the catalog:"))
            return
        end
        holdList(cache_key, data)
        cb(data)
    end)
end

-- force=true asks the network even when this session has the list.
local function ensureManifest(cb, force)
    ensureFetched("_manifest", dictsBase() .. "/dicts.json", _("Fetching dictionary catalog…"), cb, force)
end

-- force=true bypasses both caches for a fresh check (the update checker).
local function ensureCatalog(cb, force, quiet)
    ensureFetched("_catalog", booksBase() .. "/catalog.json", _("Fetching book catalog…"), cb, force, quiet)
end

-- ---------------------------------------------------------------------
-- Installing a package (a dictionary, a data package, a translation)
-- ---------------------------------------------------------------------
-- A package is downloaded and unpacked into a folder of its own,
-- data/.quran-install/<name> (outside the folders KOReader and the plugin
-- read), its files are checked against its list, and only then are they
-- moved into place: first each beside its place under a name of its own
-- ("<file>.quran-new"), then each into its place by a rename. Nothing
-- half-written ever stands under a package's name, and a file in use is
-- not written over: whoever has it open reads the old one until they close
-- it, and the data layer is told first (quran_data.lua), so the modules
-- close their connections and open the new files at their next query.
-- An install that fails leaves the files in place as they were.

local NEW_SUFFIX = ".quran-new"

local function stagingRoot()
    local DataStorage = require("datastorage")
    return DataStorage:getDataDir() .. "/data/.quran-install"
end

-- Make a folder and the folders above it. true, or nil.
local function makeDirs(path)
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(path, "mode") == "directory" then return true end
    local parent = path:match("^(.+)/[^/]+$")
    if parent and parent ~= path then makeDirs(parent) end
    lfs.mkdir(path)
    return lfs.attributes(path, "mode") == "directory" or nil
end

-- Remove a folder and everything in it. A link is removed, never followed.
local function removeTree(path)
    local lfs = require("libs/libkoreader-lfs")
    local mode = (lfs.symlinkattributes or lfs.attributes)(path, "mode")
    if mode == "directory" then
        local names = {}
        pcall(function()
            for name in lfs.dir(path) do
                if name ~= "." and name ~= ".." then names[#names + 1] = name end
            end
        end)
        for _i, name in ipairs(names) do removeTree(path .. "/" .. name) end
        lfs.rmdir(path)
    elseif mode then
        os.remove(path)
    end
end

-- Move a file: a rename, or where the two folders are on different file
-- systems, a copy and then the removal. true, or false.
local function moveFile(from, to)
    if os.rename(from, to) then return true end
    local src = io.open(from, "rb")
    if not src then return false end
    local dst = io.open(to, "wb")
    if not dst then
        src:close()
        return false
    end
    local ok = true
    while true do
        local chunk = src:read(256 * 1024)
        if not chunk then break end
        if not dst:write(chunk) then
            ok = false
            break
        end
    end
    src:close()
    if not dst:close() then ok = false end
    if not ok then
        os.remove(to)
        return false
    end
    os.remove(from)
    return true
end

--- Pure: what is wrong with the files a package unpacked (`names`, each
--- one's size by size_of(name)), measured against its list entry's files
--- ({ {name, size}, ... }; an older list has none). nil when nothing is.
function M.unpackedFault(files, names, size_of)
    if #names == 0 then return _("The package holds no file.") end
    if type(files) ~= "table" or #files == 0 then return nil end
    local have = {}
    for _i, n in ipairs(names) do have[n] = true end
    for _i, f in ipairs(files) do
        if not have[f.name] or (f.size and size_of(f.name) ~= f.size) then
            return _("The package is not whole.") .. "\n" .. tostring(f.name)
        end
    end
    return nil
end

--- Put the unpacked files of a package (the folder `from`) into the folder
--- `target`: checked against the list, then moved into place (see above),
--- then recorded with the folder and the files. After that, the files an
--- older install of the package put there that this one does not have are
--- removed: only those its record names, and only at the size it names
--- (never a file put there by hand). kind: "dicts", "data" or
--- "translations". Returns true, or nil and the reason.
function M.placePackage(kind, entry, from, target)
    local lfs = require("libs/libkoreader-lfs")
    local function size_of(path) return lfs.attributes(path, "size") end
    local names = {}
    for _i, name in ipairs(Data.list(from) or {}) do
        if name ~= "." and name ~= ".." then
            if lfs.attributes(from .. "/" .. name, "mode") ~= "file" then
                return nil, _("The package holds a folder:") .. "\n" .. name
            end
            names[#names + 1] = name
        end
    end
    table.sort(names)
    local fault = M.unpackedFault(entry.files, names,
        function(name) return size_of(from .. "/" .. name) end)
    if fault then return nil, fault end
    if not makeDirs(target) then
        return nil, _("Cannot write to:") .. " " .. target
    end
    -- what the package's last install by the plugin put here
    local old = assetSettings():readSetting(kind)
    old = old and old[entry.name]
    local old_files = (old and old.dir == target and type(old.files) == "table") and old.files or {}
    -- 1: each new file beside its place, under a name of its own
    for i, name in ipairs(names) do
        local tmp = target .. "/" .. name .. NEW_SUFFIX
        os.remove(tmp)
        if not moveFile(from .. "/" .. name, tmp) then
            for j = 1, i - 1 do os.remove(target .. "/" .. names[j] .. NEW_SUFFIX) end
            return nil, _("Cannot write to:") .. " " .. target
        end
    end
    -- the modules that read the data close what they have open and forget
    -- what they found (a dictionary is read anew by KOReader at its start)
    if kind ~= "dicts" then Data.changed() end
    -- 2: each into its place, by a rename in its own folder
    for i, name in ipairs(names) do
        local ok, err = os.rename(target .. "/" .. name .. NEW_SUFFIX, target .. "/" .. name)
        if not ok then
            for j = i, #names do os.remove(target .. "/" .. names[j] .. NEW_SUFFIX) end
            logger.info("quran.koplugin: a package file could not be put in place:", name, err)
            return nil, _("Cannot write to:") .. " " .. target
        end
        if kind == "dicts" then
            -- the offset cache KOReader built beside the old index
            os.remove(target .. "/" .. name .. ".oft")
        end
    end
    local files, placed = {}, {}
    for _i, name in ipairs(names) do
        files[#files + 1] = { name = name, size = size_of(target .. "/" .. name) }
        placed[name] = true
    end
    recordInstall(kind, entry.name, entry.version, target, files)
    for _i, f in ipairs(old_files) do
        local path = target .. "/" .. tostring(f.name)
        if not placed[f.name] and type(f.name) == "string" and not f.name:find("/", 1, true)
                and f.size and size_of(path) == f.size then
            os.remove(path)
            logger.info("quran.koplugin: removed the older file", path)
        end
    end
    return true
end

--- One package from its list entry into the folder `target`: downloaded
--- and checked against the list's checksum, unpacked in a folder of its
--- own, then put in place (placePackage). fetch(entry, dest): the download
--- (the network's by default; another for the checks). Returns true, or
--- nil and the reason. The folder of its own is gone afterwards.
function M.installPackage(kind, entry, target, fetch)
    local stage = stagingRoot() .. "/" .. entry.name
    removeTree(stage)     -- what an install that was cut off left
    if not makeDirs(stage .. "/unpacked") then
        return nil, _("Cannot write to:") .. " " .. stage
    end
    local zip = stage .. "/" .. entry.filename
    local ok, err = (fetch or verifiedDownload)(entry, zip)
    if ok then
        ok, err = M.unpackArchive(zip, stage .. "/unpacked", true)
        if ok then
            ok, err = M.placePackage(kind, entry, stage .. "/unpacked", target)
        else
            err = tostring(err)
        end
    end
    removeTree(stage)
    pcall(function() require("libs/libkoreader-lfs").rmdir(stagingRoot()) end)   -- when empty
    if not ok then return nil, err end
    logger.info("quran.koplugin: installed", kind, entry.name, "v" .. tostring(entry.version), "->", target)
    return true
end

-- ---------------------------------------------------------------------
-- Dictionaries: install / update
-- ---------------------------------------------------------------------

-- One dictionary: installPackage into the folder it already lives in, or
-- for a new one a folder of its own (the zip carries a "<name>/" root that
-- the unpacking strips). No window of its own (a single install and
-- "update all" both run it). Returns true, or nil and the reason.
local function installDictCore(item)
    local entry = item.entry
    local target = item.dir or (dictDataDir() .. "/" .. entry.name)
    return M.installPackage("dicts", entry, target)
end

local function installDict(item, after)
    online(function()
        local entry = item.entry
        local ok, err = withInfo(
            _("Downloading") .. " " .. entry.name .. " (" .. M.friendlySize(entry.size) .. ")…",
            function() return installDictCore(item) end, true)
        if not ok then
            notifyFailure(err or _("Install failed."))
            return
        end
        if after then after() end
        askRestart(_("Dictionary installed:") .. "\n" .. (entry.bookname or entry.name) .. "\n"
            .. _("It is used after a restart."))
    end)
end

local function mergedDicts(man)
    return M.mergeDictState(
        man and man.dicts, M.findInstalledDicts(), assetSettings():readSetting("dicts"))
end

local function buildDictItems(browser, man)
    local items = {}
    for _i, it in ipairs(mergedDicts(man)) do
        local e = it.entry
        table.insert(items, {
            text = (it.state ~= "absent" and "✓ " or "") .. (e.bookname or e.name),
            mandatory = M.stateLabel(it, "v" .. e.version .. " · " .. M.friendlySize(e.size)),
            callback = function() M.showDictDialog(browser, it) end,
        })
    end
    return items
end

-- The screen on top is redrawn from its own rebuild function, on the page
-- the reader is on (each list is opened with opts.rebuild).
local function rerender(browser)
    if browser and browser.menu and browser.refreshScreen then
        browser:refreshScreen()
    end
end

local function rerenderDicts(browser)
    if not M._manifest then return end
    rerender(browser)
end

local function uninstallDict(browser, it)
    local e = it.entry
    local removed = M.removeDictFiles(e.name, it.dir)
    forgetInstall("dicts", e.name)
    logger.info("quran.koplugin: uninstalled dict", e.name,
        "(" .. removed .. " files)", "from", tostring(it.dir))
    rerenderDicts(browser)
    askRestart(_("Dictionary removed:") .. "\n" .. (e.bookname or e.name) .. "\n"
        .. _("It is gone after a restart."))
end

function M.showDictDialog(browser, it)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local ConfirmBox = require("ui/widget/confirmbox")
    local e = it.entry
    local action, on_device = M.packageAction(it)
    local dialog
    local buttons = {
        {{
            text = action,
            callback = function()
                UIManager:close(dialog)
                installDict(it, function() rerenderDicts(browser) end)
            end,
        }},
    }
    if it.state ~= "absent" then
        table.insert(buttons, {{
            text = _("Uninstall"),
            callback = function()
                UIManager:close(dialog)
                UIManager:show(ConfirmBox:new{
                    text = _("Remove this dictionary from the device?") .. "\n"
                        .. (e.bookname or e.name),
                    ok_text = _("Uninstall"),
                    ok_callback = function() uninstallDict(browser, it) end,
                })
            end,
        }})
    end
    table.insert(buttons, {{
        text = _("Close"),
        callback = function() UIManager:close(dialog) end,
    }})
    dialog = ButtonDialog:new{
        title = (e.bookname or e.name) .. "\n" .. e.filename
            .. (on_device and ("\n" .. on_device) or ""),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function M.showDicts(browser)
    ensureManifest(function(man)
        browser:navigateForward(_("Dictionaries"), buildDictItems(browser, man), nil,
            { rebuild = function() return buildDictItems(browser, M._manifest or man) end })
    end)
end

-- ---------------------------------------------------------------------
-- Data packages (non-StarDict payloads, e.g. the root-explorer extract)
-- ---------------------------------------------------------------------

-- One data package or one translation package (same shape: a zip whose
-- files go flat into the data folder): installPackage into that folder,
-- which tells the modules that read them (no restart). No window of its
-- own. kind: "data" | "translations".
local function installFlatCore(kind, entry)
    return M.installPackage(kind, entry, dataInstallDir())
end

local function installData(item, after)
    online(function()
        local entry = item.entry
        local ok, err = withInfo(
            _("Downloading") .. " " .. entry.name .. " (" .. M.friendlySize(entry.size) .. ")…",
            function() return installFlatCore("data", entry) end, true)
        if not ok then
            notifyFailure(err or _("Install failed."))
            return
        end
        if after then after() end
        notify(_("Installed:") .. " " .. (DATA_LABELS[entry.name] or entry.name)
            .. "\n" .. _("Ready to use. No restart needed."))
    end)
end

local function mergedData(man)
    return M.mergeDictState(
        man and man.data, M.findInstalledData(), assetSettings():readSetting("data"))
end

local function mergedTranslations(man)
    return M.mergeDictState(
        man and man.translations, M.findInstalledTranslations(),
        assetSettings():readSetting("translations"))
end

local function buildDataItems(browser, man)
    local items = {}
    for _i, it in ipairs(mergedData(man)) do
        local e = it.entry
        table.insert(items, {
            text = (it.state ~= "absent" and "✓ " or "") .. (DATA_LABELS[e.name] or e.name),
            mandatory = M.stateLabel(it, "v" .. e.version .. " · " .. M.friendlySize(e.size)),
            callback = function() M.showDataDialog(browser, it) end,
        })
    end
    return items
end

-- What a list's door shows at its right end: how many of it are on the
-- device, and how many of those have an update.
function M.doorLabel(counts)
    local text = counts.installed .. "/" .. counts.total .. " " .. _("installed")
    if counts.update > 0 then
        text = text .. " · " .. counts.update .. " " .. _("to update")
    end
    return text
end

-- Q4 reframe: the "Content & features" screen = the feature-named data
-- packages, then drill-in doors for the two large content-named lists:
-- "Translations" by language (ND-28) and "Dictionaries". Since
-- 2026-12-01 each door says how many are installed, and two rows lead the
-- screen when they have something to do: "Update all" (packages whose
-- recorded version is older than the manifest's) and "Check files put
-- here by hand" (packages on the device that the plugin has no record
-- of, where the manifest lists the files to compare them with).
local function buildContentItems(browser, man)
    local data_m, dict_m, trans_m = mergedData(man), mergedDicts(man), mergedTranslations(man)
    local cd, cdi, ct = M.countStates(data_m), M.countStates(dict_m), M.countStates(trans_m)
    local items = {}
    local n_update = cd.update + cdi.update + ct.update
    if n_update > 0 then
        table.insert(items, {
            text = _("Update all"),
            mandatory = n_update .. " · " .. M.friendlySize(cd.bytes + cdi.bytes + ct.bytes),
            callback = function() M.updateAllContent(browser) end,
        })
    end
    local n_by_hand = 0
    for _i, list in ipairs({ data_m, dict_m, trans_m }) do
        for _j, it in ipairs(list) do
            if it.state == "unknown" and type(it.entry.files) == "table" then
                n_by_hand = n_by_hand + 1
            end
        end
    end
    if n_by_hand > 0 then
        table.insert(items, {
            text = _("Check files put here by hand"),
            mandatory = tostring(n_by_hand),
            callback = function() M.checkByHand(browser) end,
        })
    end
    if #items > 0 then items[#items].separator = true end
    for _i, row in ipairs(buildDataItems(browser, man)) do table.insert(items, row) end
    if (ct.total > 0 or cdi.total > 0) and #items > 0 then
        items[#items].separator = true
    end
    if ct.total > 0 then
        table.insert(items, {
            text = _("Translations"),
            mandatory = M.doorLabel(ct),
            callback = function() M.showTranslations(browser) end,
        })
    end
    if cdi.total > 0 then
        table.insert(items, {
            text = _("Dictionaries"),
            mandatory = M.doorLabel(cdi),
            callback = function() M.showDicts(browser) end,
        })
    end
    return items
end

--- How many packages have an update by the package list `man`: the number
--- the row "Update all" of Content & features shows (the same lists). 0
--- without a list. It reads what is on the device and asks nobody.
function M.contentUpdateCount(man)
    if not man then return 0 end
    local n = 0
    for _i, merged in ipairs({ mergedData(man), mergedDicts(man), mergedTranslations(man) }) do
        n = n + M.countStates(merged).update
    end
    return n
end

local function rerenderData(browser)
    if not M._manifest then return end
    rerender(browser)
end

local function uninstallData(browser, it)
    local e = it.entry
    -- the modules close the files first, and find them gone at once
    Data.changed()
    local removed = M.removeDataFiles(e.name, it.dir)
    forgetInstall("data", e.name)
    logger.info("quran.koplugin: uninstalled data package", e.name,
        "(" .. removed .. " files)", "from", tostring(it.dir))
    rerenderData(browser)
    notify(_("Removed:") .. " " .. (DATA_LABELS[e.name] or e.name))
end

function M.showDataDialog(browser, it)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local ConfirmBox = require("ui/widget/confirmbox")
    local e = it.entry
    local action, on_device = M.packageAction(it)
    local dialog
    local buttons = {
        {{
            text = action,
            callback = function()
                UIManager:close(dialog)
                installData(it, function() rerenderData(browser) end)
            end,
        }},
    }
    if it.state ~= "absent" then
        table.insert(buttons, {{
            text = _("Uninstall"),
            callback = function()
                UIManager:close(dialog)
                UIManager:show(ConfirmBox:new{
                    text = _("Remove this data package from the device?") .. "\n"
                        .. (DATA_LABELS[e.name] or e.name),
                    ok_text = _("Uninstall"),
                    ok_callback = function() uninstallData(browser, it) end,
                })
            end,
        }})
    end
    table.insert(buttons, {{
        text = _("Close"),
        callback = function() UIManager:close(dialog) end,
    }})
    dialog = ButtonDialog:new{
        title = (DATA_LABELS[e.name] or e.name) .. "\n" .. e.filename
            .. (on_device and ("\n" .. on_device) or ""),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

function M.showData(browser)
    ensureManifest(function(man)
        local has_data = man.data and #man.data > 0
        local has_dicts = man.dicts and #man.dicts > 0
        local has_trans = man.translations and #man.translations > 0
        if not (has_data or has_dicts or has_trans) then
            notify(_("The catalog lists no content packages yet."))
            return
        end
        browser:navigateForward(_("Content & features"), buildContentItems(browser, man), nil,
            { rebuild = function() return buildContentItems(browser, M._manifest or man) end })
    end)
end

-- ---------------------------------------------------------------------
-- Translation packages (ND-28, owner-decided round 20): one sqlite per
-- QUL edition, ~200 of them in ~85 languages — navigated BY LANGUAGE,
-- downloaded individually. They install next to the data packages
-- (data/quran/, file pattern text_<slug>-vN.sqlite) and quran_text
-- merges every installed one into the translation roster at query time,
-- so install/uninstall need no restart — just a connection-cache drop.
-- ---------------------------------------------------------------------

function M.findInstalledTranslations(root)
    local lfs = require("libs/libkoreader-lfs")
    local found = {}
    local dir = root or dataInstallDir()
    if lfs.attributes(dir, "mode") ~= "directory" then return found end
    pcall(function()
        for entry in lfs.dir(dir) do
            local name = entry:match("^(text_[%w_]+)%-v%d+%.sqlite$")
            if name then found[name] = dir end
        end
    end)
    return found
end

-- Delete every version of one translation package. Returns files removed.
function M.removeTranslationFiles(name, dir)
    local lfs = require("libs/libkoreader-lfs")
    if not (name and dir) or lfs.attributes(dir, "mode") ~= "directory" then
        return 0
    end
    local pat = "^" .. name .. "%-v%d+%.sqlite$"
    local removed = 0
    pcall(function()
        for entry in lfs.dir(dir) do
            if entry:match(pat) then
                if os.remove(dir .. "/" .. entry) then removed = removed + 1 end
            end
        end
    end)
    return removed
end

--- Pure: manifest translation entries -> { { lang_name, entries }, ... },
-- languages alphabetical, entries by display name within each.
function M.groupTranslationsByLang(entries)
    local by = {}
    for _i, e in ipairs(entries or {}) do
        local lang = e.lang_name or "?"
        if not by[lang] then by[lang] = {} end
        table.insert(by[lang], e)
    end
    local out = {}
    for lang, list in pairs(by) do
        table.sort(list, function(a, b)
            return (a.bookname or a.name) < (b.bookname or b.name)
        end)
        table.insert(out, { lang_name = lang, entries = list })
    end
    table.sort(out, function(a, b) return a.lang_name < b.lang_name end)
    return out
end

-- (The no-restart contract: an install tells the data layer, which makes
-- quran_text drop its connections, so the next roster query finds the new
-- package; see installPackage.)

local function installTranslation(browser, item, after)
    online(function()
        local entry = item.entry
        local ok, err = withInfo(
            _("Downloading") .. " " .. (entry.bookname or entry.name)
                .. " (" .. M.friendlySize(entry.size) .. ")…",
            function() return installFlatCore("translations", entry) end, true)
        if not ok then
            notifyFailure(err or _("Install failed."))
            return
        end
        if after then after() end
        notify(_("Installed:") .. " " .. (entry.bookname or entry.name)
            .. "\n" .. _("Ready to use. No restart needed."))
    end)
end

local function uninstallTranslation(browser, it, rerender)
    local e = it.entry
    Data.changed()
    local removed = M.removeTranslationFiles(e.name, it.dir)
    forgetInstall("translations", e.name)
    logger.info("quran.koplugin: uninstalled translation package", e.name,
        "(" .. removed .. " files)", "from", tostring(it.dir))
    if rerender then rerender() end
    notify(_("Removed:") .. " " .. (e.bookname or e.name))
end

function M.showTranslationDialog(browser, it, rerender)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local ConfirmBox = require("ui/widget/confirmbox")
    local e = it.entry
    local action, on_device = M.packageAction(it)
    local dialog
    local buttons = {
        {{
            text = action,
            callback = function()
                UIManager:close(dialog)
                installTranslation(browser, it, rerender)
            end,
        }},
    }
    if it.state ~= "absent" then
        table.insert(buttons, {{
            text = _("Uninstall"),
            callback = function()
                UIManager:close(dialog)
                UIManager:show(ConfirmBox:new{
                    text = _("Remove this translation from the device?") .. "\n"
                        .. (e.bookname or e.name),
                    ok_text = _("Uninstall"),
                    ok_callback = function()
                        uninstallTranslation(browser, it, rerender)
                    end,
                })
            end,
        }})
    end
    table.insert(buttons, {{
        text = _("Close"),
        callback = function() UIManager:close(dialog) end,
    }})
    dialog = ButtonDialog:new{
        title = (e.bookname or e.name)
            .. ((e.rows and e.rows > 0 and e.rows < 6236)
                and ("\n" .. e.rows .. " " .. _("of 6236 ayahs")) or "")
            .. "\n" .. e.filename
            .. (on_device and ("\n" .. on_device) or ""),
        buttons = buttons,
    }
    UIManager:show(dialog)
end

local function buildTranslationItems(browser, entries, redraw)
    local merged = M.mergeDictState(
        entries, M.findInstalledTranslations(),
        assetSettings():readSetting("translations"))
    -- mergeDictState sorts on the slug name; the screen reads better by
    -- display name
    table.sort(merged, function(a, b)
        return (a.entry.bookname or a.entry.name)
            < (b.entry.bookname or b.entry.name)
    end)
    local items = {}
    for _i, it in ipairs(merged) do
        local e = it.entry
        table.insert(items, {
            text = (it.state ~= "absent" and "✓ " or "") .. (e.bookname or e.name),
            mandatory = M.stateLabel(it, M.friendlySize(e.size)),
            callback = function() M.showTranslationDialog(browser, it, redraw) end,
        })
    end
    return items
end

local function showTranslationLang(browser, lang_name, entries)
    local function redraw() rerender(browser) end
    local function build() return buildTranslationItems(browser, entries, redraw) end
    browser:navigateForward(lang_name, build(), nil, { rebuild = build })
end

function M.showTranslations(browser)
    ensureManifest(function(man)
        local entries = man.translations
        if not entries or #entries == 0 then
            notify(_("The catalog lists no translation packages yet."))
            return
        end
        local groups = M.groupTranslationsByLang(entries)
        local function build()
            local installed = M.findInstalledTranslations()
            local items = {}
            for _i, g in ipairs(groups) do
                local n_inst = 0
                for _j, e in ipairs(g.entries) do
                    if installed[e.name] then n_inst = n_inst + 1 end
                end
                table.insert(items, {
                    text = g.lang_name .. " (" .. #g.entries .. ")",
                    mandatory = n_inst > 0 and ("✓ " .. n_inst) or nil,
                    callback = function()
                        showTranslationLang(browser, g.lang_name, g.entries)
                    end,
                })
            end
            return items
        end
        browser:navigateForward(_("Translations"), build(), nil, { rebuild = build })
    end)
end

-- ---------------------------------------------------------------------
-- Books: browse / download / update the open book in place
-- ---------------------------------------------------------------------

-- One book file: download beside its place, verify, move into place. No
-- window of its own. Returns true, or nil and the reason.
local function downloadBookCore(variant, dest)
    local util = require("util")
    util.makePath((dest:match("^(.*)/[^/]+$")))
    local tmp = dest .. ".part"
    local ok, err = verifiedDownload(variant, tmp)
    if not ok then
        os.remove(tmp)
        return nil, err
    end
    local rok, rerr = os.rename(tmp, dest)
    if not rok then
        os.remove(tmp)
        return nil, tostring(rerr)
    end
    logger.info("quran.koplugin: downloaded book", variant.id, "->", dest)
    return true
end

local function downloadBook(variant, dest, after)
    online(function()
        local ok, err = withInfo(
            _("Downloading book") .. " (" .. M.friendlySize(variant.size) .. ")…",
            function() return downloadBookCore(variant, dest) end, true)
        if not ok then
            notifyFailure(err or _("Download failed."))
            return
        end
        if after then after() end
    end)
end

-- G3 (owner 2026-07-25): an in-plugin update migrates the sidecar
-- SILENTLY — annotations + reading position follow the new filename
-- (DocSettings.updateLocation moves the whole sidecar incl. custom
-- cover/metadata). History: updateItemByPath where this KOReader has
-- it, else drop the stale old-path entry (the new file gets fresh
-- history on first open).
local function migrateBookRecords(old_path, new_path)
    local ok, DocSettings = pcall(require, "docsettings")
    if ok and DocSettings and DocSettings.updateLocation then
        pcall(DocSettings.updateLocation, old_path, new_path)
    end
    local hok, ReadHistory = pcall(require, "readhistory")
    if hok and ReadHistory then
        if ReadHistory.updateItemByPath then
            pcall(ReadHistory.updateItemByPath, ReadHistory, old_path, new_path)
        elseif ReadHistory.removeItemByPath then
            pcall(ReadHistory.removeItemByPath, ReadHistory, old_path)
        end
    end
end

-- Delete a book with its records: sidecar purge (DocSettings.
-- updateLocation with no destination), history entry, then the file.
local function deleteBook(path)
    local ok, DocSettings = pcall(require, "docsettings")
    if ok and DocSettings and DocSettings.updateLocation then
        pcall(DocSettings.updateLocation, path)
    end
    local hok, ReadHistory = pcall(require, "readhistory")
    if hok and ReadHistory and ReadHistory.removeItemByPath then
        pcall(ReadHistory.removeItemByPath, ReadHistory, path)
    end
    os.remove(path)
end

-- Bring one book of the inventory up to date, as the Update button of its
-- window does: a renamed edition is fetched under its new name (unless it
-- is there already) and the reading data moves to it; a changed build
-- replaces the file in place. No window of its own.
local function updateBookCore(rec)
    local v = rec.variant
    if not v then return nil, _("This book is not in the catalog.") end
    if rec.outdated then
        local new_path = rec.dir .. "/" .. v.filename
        if not rec.new_present then
            local ok, err = downloadBookCore(v, new_path)
            if not ok then return nil, err end
        end
        migrateBookRecords(rec.path, new_path)
        os.remove(rec.path)
        return true
    end
    local ok, err = downloadBookCore(v, rec.path)
    if not ok then return nil, err end
    if M._content_updates then M._content_updates[rec.filename] = nil end
    return true
end

-- ---------------------------------------------------------------------
-- Unified per-book dialog (owner 2026-07-26): ONE popup from both My
-- books and Get books rows, offering what applies — Open · Update ·
-- Download / Download again · Delete · Close. Update actions share the
-- library check's state (renamed = catalog old_filename · content = the
-- last check's sha mismatches) and run IN PLACE, with the G3 silent
-- sidecar migration on renames. Since 2026-12-02 the window names the
-- book's version: the file's own (read from the file, no record needed)
-- and the server's where they differ; a newer version on the server is
-- an update without a check (a book keeps its version until it changes).
-- v = catalog variant (nil for an unrecognized file); opts = installed
-- dir string (legacy Get-books call) or { rec = inventory rec,
-- refresh = fn } from My books.
-- ---------------------------------------------------------------------
function M.showBookDialog(browser, v, opts)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local ConfirmBox = require("ui/widget/confirmbox")
    -- function-level: the Download row's callback below needs it too (it
    -- used to index an undefined global and crash on tap)
    local lfs = require("libs/libkoreader-lfs")
    if type(opts) ~= "table" then opts = { installed_dir = opts } end
    local rec = opts.rec
    local refresh = opts.refresh or function() end
    local cat = M.cachedCatalog()
    local langs = cat and cat.languages or {}

    -- Resolve the installed file: the rec knows exactly (incl. the
    -- twin-present flag); a Get-books call derives it from the ✓-marker
    -- dir (current name, else the old-scheme name).
    local dir, path, filename, new_present
    if rec then
        dir, path, filename = rec.dir, rec.path, rec.filename
        new_present = rec.new_present or false
    elseif opts.installed_dir and v then
        dir = opts.installed_dir
        if lfs.attributes(dir .. "/" .. v.filename, "mode") == "file" then
            filename = v.filename
        elseif v.old_filename
            and lfs.attributes(dir .. "/" .. v.old_filename, "mode") == "file" then
            filename = v.old_filename
        end
        path = filename and (dir .. "/" .. filename) or nil
        new_present = filename == v.old_filename or false
    end
    local installed = path ~= nil

    -- Update state, shared with the My-books ⚠ markers
    local renamed = installed and v and v.old_filename == filename
        and v.filename ~= filename or false
    -- the file's own version, and the server's: a newer one there is an
    -- update without any check; a check finds another build of the same
    local have_version = installed and ((rec and rec.version) or M.bookVersionOf(path)) or nil
    local want_version = v and v.version or nil
    local content = (installed and filename and v
        and ((M._content_updates and M._content_updates[filename])
            or M.bookVersionNewer(want_version, have_version) == true)) and true or false
    new_present = renamed and new_present or false

    local title = (rec and rec.title)
        or (v and (M.entryTitle(v, langs, nil) or v.id))
        or (filename and filename:gsub("%.epub$", "")) or "?"
    local dialog
    local function close() UIManager:close(dialog) end
    local function done(msg)
        close()
        refresh()
        if msg then notify(msg) end
    end

    local rows = {}
    if installed then
        table.insert(rows, {{
            text = _("Open"),
            callback = function()
                close()
                browser:closeThen(function()
                    local ok, ReaderUI = pcall(require, "apps/reader/readerui")
                    if ok and ReaderUI and ReaderUI.showReader then
                        ReaderUI:showReader(path)
                    end
                end)()
            end,
        }})
    end
    if renamed then
        local new_path = dir .. "/" .. v.filename
        local function migrate()
            migrateBookRecords(path, new_path)
            os.remove(path)
            done(_("Book updated. Reopen it to load the new build."))
        end
        table.insert(rows, {{
            text = _("Update") .. " (" .. _("renamed edition") .. ")",
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = title .. "\n\n" .. (new_present
                        and _("The renamed edition is already in your folder. Remove the old file and move your notes and reading position to it?")
                        or (_("This edition was renamed") .. ":\n" .. filename
                            .. "\n\226\134\146 " .. v.filename .. "\n\n"   -- →
                            .. _("Download the current build? Your notes and reading position move to the new file; the old file is removed."))),
                    ok_text = _("Update"),
                    ok_callback = function()
                        if new_present then migrate()
                        else downloadBook(v, new_path, migrate) end
                    end,
                })
            end,
        }})
    elseif content then
        local to_version = M.shownVersion(want_version)
        table.insert(rows, {{
            text = (to_version and (_("Update to") .. " v" .. to_version) or _("Update"))
                .. " (" .. M.friendlySize(v.size) .. ")",
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = title .. "\n\n" .. _("An updated build is available")
                        .. " (" .. M.friendlySize(v.size) .. ").\n"
                        .. _("Replace this book in place? Annotations stay; the reading position may shift."),
                    ok_text = _("Update"),
                    ok_callback = function()
                        downloadBook(v, path, function()
                            if M._content_updates then
                                M._content_updates[filename] = nil
                            end
                            done(_("Book updated. Reopen it to load the new build."))
                        end)
                    end,
                })
            end,
        }})
    end
    if v then
        table.insert(rows, {{
            text = installed and _("Download again") or _("Download"),
            callback = function()
                close()
                local dest = booksDir(browser.quran) .. "/" .. v.filename
                local go = function()
                    downloadBook(v, dest, function()
                        refresh()
                        notify(_("Book saved to:") .. "\n" .. dest)
                    end)
                end
                if lfs.attributes(dest, "mode") == "file" then
                    UIManager:show(ConfirmBox:new{
                        text = _("This book already exists in the Quran folder. Overwrite it?"),
                        ok_text = _("Overwrite"),
                        ok_callback = go,
                    })
                else
                    go()
                end
            end,
        }})
    end
    if installed then
        table.insert(rows, {{
            text = _("Delete"),
            callback = function()
                UIManager:show(ConfirmBox:new{
                    text = title .. "\n\n" .. _("Delete this book? Its reading position and annotations are removed with it."),
                    ok_text = _("Delete"),
                    ok_callback = function()
                        deleteBook(path)
                        if M._content_updates and filename then
                            M._content_updates[filename] = nil
                        end
                        done(_("Book deleted."))
                    end,
                })
            end,
        }})
    end
    table.insert(rows, {{ text = _("Close"), callback = close }})

    local status_line = v and v.status and v.status ~= "stable"
        and (" · " .. v.status) or ""
    -- the version: the file's own, and the server's where they differ
    local ver_lines = M.bookVersionLines(have_version, want_version, installed)
    local ver_line = (#ver_lines > 0) and ("\n" .. table.concat(ver_lines, "\n")) or ""
    local state_line = renamed
        and ("\n\226\154\160 " .. _("Renamed edition available"))   -- ⚠
        or (content and ("\n\226\154\160 " .. _("Update available")) or "")
    dialog = ButtonDialog:new{
        title = title
            .. (v and ("\n" .. M.friendlySize(v.size) .. status_line) or "")
            .. ver_line
            .. (dir and ("\n" .. _("Installed in:") .. " " .. dir) or "")
            .. state_line,
        buttons = rows,
    }
    UIManager:show(dialog)
end

-- Variant rows for one shelf: ✓ installed marker, context-scoped titles
-- (omit = the axis the shelf fixes), sorted by the rendered title —
-- exactly the order the OPDS shelf shows.
local function variantItems(browser, variants, langs, omit)
    local installed = findInstalledBooks(browser.quran)
    -- after a download or a delete from a book's window the list on top
    -- (this one) is redrawn where it stands: the tick shows at once
    local function redraw()
        if browser.refreshScreen then
            browser:refreshScreen(variantItems(browser, variants, langs, omit))
        end
    end
    local rows = {}
    for _i, v in ipairs(variants) do table.insert(rows, v) end
    table.sort(rows, function(x, y)
        return M.entryTitle(x, langs, omit):lower()
            < M.entryTitle(y, langs, omit):lower()
    end)
    local items = {}
    for _i, v in ipairs(rows) do
        local dir = installed[v.filename]
            or (v.old_filename and installed[v.old_filename])
        local mandatory = M.friendlySize(v.size)
        if v.status and v.status ~= "stable" then
            mandatory = v.status .. " · " .. mandatory
        end
        -- The canonical dot-joined title; the screen is pushed multiline so a
        -- long title soft-wraps over two lines instead of clipping against
        -- the size column (a guaranteed line split needs a custom MenuItem —
        -- Phase 4, with covers).
        local text = (dir and "✓ " or "") .. M.entryTitle(v, langs, omit)
        table.insert(items, {
            text = text,
            mandatory = mandatory,
            callback = function()
                M.showBookDialog(browser, v, { installed_dir = dir, refresh = redraw })
            end,
        })
    end
    return items
end

-- ---------------------------------------------------------------------
-- DA-6(b) in-plugin leg (owner 2026-07-27: "maximally cross-scope
-- categories, with a Show all at the top of each level"): the catalog
-- is a RECURSIVE facet tree. Every level = [Show all (N)] + one
-- "By <axis>" row per REMAINING axis (an axis with a single group at
-- this scope is skipped); picking a group narrows the variant set and
-- recurses with that axis consumed. Row titles inside a narrowed scope
-- omit every consumed axis (entryTitle takes an omit SET).
-- ---------------------------------------------------------------------

local FACET_AXES = {
    { key = "lang", label = _("By language"),
      groups = function(vs, langs) return M.groupByLanguage(vs, langs) end },
    { key = "layout", label = _("By layout"),
      groups = function(vs, _l) return M.groupByShelf(vs, "layout_shelf") end },
    { key = "script", label = _("By script"),
      groups = function(vs, _l) return M.groupByShelf(vs, "script_shelf") end },
}

local facetLevelItems  -- mutual recursion with openFacetScope

--- Open one narrowed scope: a facet level when anything is left to
-- facet, else straight to the flat variant list (no Show-all-only
-- screen).
local function openFacetScope(browser, vs, langs, used, label)
    local items = facetLevelItems(browser, vs, langs, used, label)
    if #items == 1 then
        browser:navigateForward(label,
            variantItems(browser, vs, langs, used), nil, { multiline = true })
    else
        browser:navigateForward(label, items)
    end
end

--- One facet level for a narrowed variant set. used = consumed-axis
-- set (doubles as the title-omit set); label titles the Show-all push.
facetLevelItems = function(browser, vs, langs, used, label)
    local items = { {
        text = _("Show all"),
        mandatory = tostring(#vs),
        callback = function()
            browser:navigateForward(label,
                variantItems(browser, vs, langs, used),
                nil, { multiline = true })
        end,
    } }
    for _i, ax in ipairs(FACET_AXES) do
        if not used[ax.key] then
            local groups = ax.groups(vs, langs)
            if #groups > 1 then
                table.insert(items, {
                    text = ax.label,
                    mandatory = tostring(#groups),
                    callback = function()
                        local sub = {}
                        for _j, g in ipairs(groups) do
                            table.insert(sub, {
                                text = g.label,
                                mandatory = tostring(#g.variants),
                                callback = function()
                                    local nused = { [ax.key] = true }
                                    for k in pairs(used) do nused[k] = true end
                                    openFacetScope(browser, g.variants,
                                        langs, nused, g.label)
                                end,
                            })
                        end
                        browser:navigateForward(ax.label, sub)
                    end,
                })
            end
        end
    end
    return items
end

-- Update-in-place for the currently open book only (one sha256 — cheap
-- and the sidecar/annotations stay with the unchanged path).
function M.checkThisBook(browser, catalog)
    local quran = browser.quran
    local file = quran.ui and quran.ui.document and quran.ui.document.file
    if not file then
        notify(_("No open book."), true)
        return
    end
    local filename = file:match("([^/]+)$")
    local v = M.matchVariantForFile(catalog.variants, filename)
    if not v then
        notify(_("This book is not in the release catalog (renamed file or custom build)."))
        return
    end
    if not v.sha256 then
        notify(_("The catalog has no published build for this variant yet."))
        return
    end
    local local_sha = withInfo(_("Checking this book…"), function()
        return M.sha256File(file)
    end)
    if local_sha == v.sha256 then
        notify(_("This book is up to date."))
        return
    end
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = (M.entryTitle(v, catalog.languages or {}, nil) or v.id) .. "\n\n"
            .. _("An updated build is available") .. " (" .. M.friendlySize(v.size) .. ").\n"
            .. _("Replace this book in place? Annotations stay; the reading position may shift."),
        ok_text = _("Update"),
        ok_callback = function()
            downloadBook(v, file, function()
                notify(_("Book updated. Reopen it to load the new build."))
            end)
        end,
    })
end

-- Books root = the same facet tree as the OPDS catalog (owner
-- 2026-07-20: full parity), now RECURSIVE (owner 2026-07-27): the root
-- is itself a facet level (Show all + the three axes), and the two
-- filter rows (Arabic only / With tafsir) open facet levels of their
-- own instead of flat lists.
function M.showBooks(browser)
    ensureCatalog(function(cat)
        local langs = cat.languages or {}
        local vs = cat.variants or {}
        local arabic, tafsir = {}, {}
        for _i, v in ipairs(vs) do
            local a = v.axes or {}
            if not M.variantLang(v) then table.insert(arabic, v) end
            if a.tafsir or a.tafsir_as_text then table.insert(tafsir, v) end
        end
        -- (the per-open-book "check for update" moved to My books →
        -- "Check all books for updates", a library-wide check)
        local items = facetLevelItems(browser, vs, langs, {}, _("Books"))
        table.insert(items, {
            text = _("Arabic only"),
            mandatory = tostring(#arabic),
            callback = function()
                -- language axis is meaningless here (all bare Arabic):
                -- consumed up front, titles drop the Arabic prefix
                openFacetScope(browser, arabic, langs, { lang = true },
                    _("Arabic only"))
            end,
        })
        table.insert(items, {
            text = _("With tafsir"),
            mandatory = tostring(#tafsir),
            callback = function()
                openFacetScope(browser, tafsir, langs, {}, _("With tafsir"))
            end,
        })
        browser:navigateForward(_("Books"), items)
    end)
end

-- ---------------------------------------------------------------------
-- Plugin self-update
-- ---------------------------------------------------------------------

function M.pluginVersion(path)
    local ok, meta = pcall(dofile, (path or "") .. "/_meta.lua")
    if ok and type(meta) == "table" then return meta.version end
end

-- The plugin's own update: download, verify, unpack beside the plugin,
-- check the version inside, swap the folders (the old one is kept as
-- quran.koplugin.bak). No window of its own. Returns true, or nil and the
-- reason.
local function installPluginCore(quran, p)
    local ffiutil = require("ffi/util")
    local root = quran.path:match("^(.*)/[^/]+$")
    -- Neither name ends in ".koplugin", so KOReader never loads them.
    local staging = root .. "/quran.koplugin.new"
    local backup = root .. "/quran.koplugin.bak"
    local tmp = root .. "/" .. p.filename
    local dok, derr = verifiedDownload(p, tmp)
    if not dok then
        os.remove(tmp)
        return nil, derr
    end
    pcall(ffiutil.purgeDir, staging)
    local uok, uerr = M.unpackArchive(tmp, staging, true)
    os.remove(tmp)
    if not uok then
        pcall(ffiutil.purgeDir, staging)
        return nil, tostring(uerr)
    end
    if M.pluginVersion(staging) ~= p.version then
        pcall(ffiutil.purgeDir, staging)
        return nil, _("The extracted plugin is not the expected version.")
    end
    pcall(ffiutil.purgeDir, backup)
    if not os.rename(quran.path, backup) then
        pcall(ffiutil.purgeDir, staging)
        return nil, _("Could not move the old plugin out of the way.")
    end
    if not os.rename(staging, quran.path) then
        os.rename(backup, quran.path)
        return nil, _("Update failed; the previous version was restored.")
    end
    logger.info("quran.koplugin: plugin updated to v" .. p.version)
    return true
end

local function installPlugin(browser, p)
    online(function()
        local ok, err = withInfo(_("Downloading plugin") .. " v" .. p.version .. "…",
            function() return installPluginCore(browser.quran, p) end, true)
        if not ok then
            notifyFailure(err or _("Update failed."))
            return
        end
        askRestart(_("Plugin updated to") .. " v" .. p.version .. ".")
    end)
end

-- Dev installs (the repo symlink, or a git checkout) must never be
-- overwritten by the updater.
local function isDevInstall(path)
    local lfs = require("libs/libkoreader-lfs")
    return ((lfs.symlinkattributes and lfs.symlinkattributes(path, "mode") == "link")
        or lfs.attributes(path .. "/.git", "mode") == "directory") and true or false
end

function M.checkPluginUpdate(browser)
    -- a check the reader asks for: always the server's list of now
    ensureManifest(function(man)
        local p = man.plugin
        if not p then
            notify(_("The manifest has no plugin entry."), true)
            return
        end
        local quran = browser.quran
        local cur = M.pluginVersion(quran.path)
        if not M.versionNewer(p.version, cur) then
            notify(_("The plugin is up to date") .. " (v" .. (cur or "?") .. ").")
            return
        end
        if isDevInstall(quran.path) then
            notify("v" .. p.version .. " " .. _("is available, but this is a development install (symlink or git checkout). Update from the repository."), true)
            return
        end
        local UIManager = require("ui/uimanager")
        local ConfirmBox = require("ui/widget/confirmbox")
        UIManager:show(ConfirmBox:new{
            text = _("Update Quran plugin") .. " v" .. (cur or "?") .. " → v" .. p.version
                .. " (" .. M.friendlySize(p.size) .. ")?",
            ok_text = _("Update"),
            ok_callback = function() installPlugin(browser, p) end,
        })
    end, true)
end

-- ---------------------------------------------------------------------
-- Entry screen
-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- My books: the inventory of Quran editions you actually have (Phase 1 =
-- list + open; manage actions + migration land next). Scope = the
-- configured books folder only (owner 2026-07-22: test copies kept
-- elsewhere stay out). Full metadata across two lines, no clipping.
-- ---------------------------------------------------------------------

-- EPUBs in the configured books folder: filename -> dir. Same scope as
-- findInstalledBooks since the owner's 2026-07-26 call (detection =
-- the books folder, period); kept separate for its different home in
-- the file and the My-books commentary above.
local function scanBooksFolder(quran)
    local lfs = require("libs/libkoreader-lfs")
    local dir = booksDir(quran)
    local found = {}
    if dir and lfs.attributes(dir, "mode") == "directory" then
        pcall(function()
            for entry in lfs.dir(dir) do
                if entry:match("%.epub$") then found[entry] = dir end
            end
        end)
    end
    return found
end

-- Last-opened timestamps from KOReader's reading history: path -> time.
local function historyTimes()
    local map = {}
    local ok, ReadHistory = pcall(require, "readhistory")
    if ok and ReadHistory and ReadHistory.hist then
        for _i, item in ipairs(ReadHistory.hist) do
            if item.file and item.time
                    and (not map[item.file] or item.time > map[item.file]) then
                map[item.file] = item.time
            end
        end
    end
    return map
end

-- Reading progress (0..1), or nil if the book was never opened (no
-- sidecar). Read-only.
local function bookProgress(path)
    local ok, DocSettings = pcall(require, "docsettings")
    if not ok or not DocSettings or not DocSettings.hasSidecarFile then return nil end
    if not DocSettings:hasSidecarFile(path) then return nil end
    local pct
    pcall(function()
        local ds = DocSettings:open(path)
        pct = ds and ds:readSetting("percent_finished")
    end)
    return pct
end

-- Classify ONE installed EPUB against the catalog (pure — no IO): the two
-- display lines + outdated status. installed = the folder's filename->dir
-- set (to see whether the up-to-date twin is already present). variants/
-- langs may be nil (offline): the row degrades to a filename title.
-- The version of a book file, read from the file itself: one small read
-- (its package file). Kept for the session by the file's size and time,
-- so a list that is drawn again reads nothing. nil for a file that
-- cannot be read or says no version.
M._book_versions = {}
function M.bookVersionOf(path)
    if type(path) ~= "string" then return nil end
    local lfs = require("libs/libkoreader-lfs")
    local size, mtime = lfs.attributes(path, "size"), lfs.attributes(path, "modification")
    if not size then return nil end
    local kept = M._book_versions[path]
    if kept and kept.size == size and kept.mtime == mtime then return kept.version or nil end
    local version, arc
    pcall(function()
        local Archiver = require("ffi/archiver")
        arc = Archiver.Reader:new()
        if not arc:open(path) then
            arc = nil
            return
        end
        -- KOReader's reader knows an entry only once it has walked to it:
        -- walk until the package file (our books: OEBPS/package.opf; any
        -- other book: the one its container names)
        local opf, named
        for entry in arc:iterate() do
            if entry.path == "OEBPS/package.opf" or (named and entry.path == named) then
                opf = arc:extractToMemory(entry.path)
                break
            elseif entry.path == "META-INF/container.xml" then
                local container = arc:extractToMemory(entry.path)
                named = type(container) == "string"
                    and container:match('full%-path%s*=%s*"([^"]+)"') or nil
            end
        end
        -- a package file that lies before its container: go back for it
        if not opf and named then opf = arc:extractToMemory(named) end
        version = M.versionFromOpf(opf)
    end)
    if arc then pcall(function() arc:close() end) end
    M._book_versions[path] = { size = size, mtime = mtime, version = version or false }
    return version
end

--- Pure: has this book of the inventory an update? A renamed edition, a
--- newer version on the server, or another checksum found by a check.
function M.bookFlagged(r)
    if not r then return false end
    if r.outdated then return true end
    if not r.variant then return false end
    return (r.newer
        or (M._content_updates and M._content_updates[r.filename])) and true or false
end

function M.classifyBook(filename, installed, variants, langs)
    local v = variants and M.matchVariantForFile(variants, filename) or nil
    local rec = { filename = filename, variant = v }
    if v then
        -- Compute the title from axes with the plugin's own entryTitle (byte-
        -- identical to the catalog's title_en) rather than reading the
        -- stamped title_en — so a format change shows in My books WITHOUT a
        -- catalog republish; the catalog/OPDS regen is only for external
        -- feeds (owner 2026-07-22).
        rec.title = M.entryTitle(v, langs or {}, nil)
        rec.size = v.size
        -- old-scheme file (its name is the variant's pre-sweep name): the
        -- up-to-date edition is v.filename, possibly already downloaded.
        if v.old_filename == filename and v.filename ~= filename then
            rec.outdated = true
            rec.new_name = v.filename
            rec.new_present = (installed and installed[v.filename]) ~= nil
        end
    else
        rec.title = filename:gsub("%.epub$", "")
    end
    return rec
end

-- The inventory: every EPUB in the books folder, classified + dated +
-- progressed, sorted most-recently-opened first (never-opened last, by
-- title). catalog may be nil (offline) -> filename titles, no status.
function M.bookInventory(quran, catalog)
    local ffiutil = require("ffi/util")
    local installed = scanBooksFolder(quran)
    local variants = catalog and catalog.variants or nil
    local langs = catalog and catalog.languages or {}
    local times = historyTimes()
    local recs = {}
    for filename, dir in pairs(installed) do
        local rec = M.classifyBook(filename, installed, variants, langs)
        rec.dir = dir
        -- Canonicalize: KOReader keys reading history + docsettings by the
        -- realpath'd path, so a symlinked/relative books folder would
        -- otherwise miss last-opened + progress (owner API review 2026-07-22).
        local raw = dir .. "/" .. filename
        rec.path = ffiutil.realpath(raw) or raw
        if rec.variant and rec.variant.version then
            -- the catalog names versions: the file's own is read, and a
            -- newer one on the server is an update, known at once
            rec.version = M.bookVersionOf(rec.path)
            rec.newer = M.bookVersionNewer(rec.variant.version, rec.version) == true
        end
        rec.last_opened = times[rec.path]
        rec.percent = bookProgress(rec.path)
        recs[#recs + 1] = rec
    end
    table.sort(recs, function(a, b)
        local ta, tb = a.last_opened, b.last_opened
        if ta and tb then return ta > tb end
        if (ta ~= nil) ~= (tb ~= nil) then return ta ~= nil end  -- opened first
        return (a.title or ""):lower() < (b.title or ""):lower()
    end)
    return recs
end

-- ---------------------------------------------------------------------
-- Library-wide update check (owner 2026-07-22; unified-dialog reshape
-- 2026-07-26 — no separate results screen).
--
-- Two update kinds, and why the My books screen can't know both up
-- front: a RENAMED edition (the catalog's old_filename names this exact
-- file) is free to detect at screen build, but a CONTENT update needs
-- the file's sha256 against the published build — too slow for
-- screen-open. So the list marks renamed editions always, content
-- updates only once a check ran this session; the unified book dialog
-- reads the SAME state, so the numbers can no longer disagree (the
-- 2026-07-26 owner report: list said 1, check said more).
-- ---------------------------------------------------------------------

-- filename -> true for books whose sha256 differed at the last check;
-- nil until a check ran this session. Entries clear as updates land.
M._content_updates = nil

--- Pure classification for the library-wide check: bookInventory recs +
-- a hash function -> { renamed = {recs}, content = {recs}, ahead = n }.
-- Where the catalog names versions, the versions decide first: a newer
-- one on the server is an update (the file is not read), a newer file
-- than the server's is left alone (counted in `ahead`). The checksum
-- decides for the same version and where there is none to compare.
function M.updatePlan(recs, sha_of)
    local plan = { renamed = {}, content = {} }
    for _i, r in ipairs(recs) do
        if r.outdated then
            table.insert(plan.renamed, r)
        elseif r.variant and r.variant.sha256 then
            local newer = M.bookVersionNewer(r.variant.version, r.version)
            if newer == true then
                -- the server's version is newer: no need to read the file
                table.insert(plan.content, r)
            elseif newer == false and r.version ~= r.variant.version then
                -- this file is a newer build than the server's: left alone
                plan.ahead = (plan.ahead or 0) + 1
            else
                -- the same version, or none to compare: the checksum says
                local sha = sha_of(r)
                if sha and sha ~= r.variant.sha256 then
                    table.insert(plan.content, r)
                end
            end
        end
    end
    return plan
end

--- Check EVERY recognized book against the catalog (renamed edition or
-- content sha256 mismatch). Results land as ⚠ markers on the refreshed
-- list + a summary; tapping a flagged book opens the unified dialog
-- with its Update action (owner 2026-07-26).
function M.checkAllUpdates(browser)
    ensureCatalog(function(cat)   -- force=true below: a check must be fresh
        local recs = M.bookInventory(browser.quran, cat)
        local plan
        withInfo(_("Checking your books for updates…"), function()
            plan = M.updatePlan(recs, function(r) return M.sha256File(r.path) end)
        end)
        M._content_updates = {}
        for _i, r in ipairs(plan.content) do
            M._content_updates[r.filename] = true
        end
        -- The My books screen underneath was built before the check:
        -- rebuild it in place so its markers agree with the summary.
        browser:refreshScreen(M.myBooksItems(browser))
        local n = #plan.renamed + #plan.content
        if n == 0 then
            notify(_("All your books are up to date."))
        else
            notify(_("Updates available") .. ": " .. n .. "\n"
                .. _("Tap a flagged book to update it."))
        end
    end, true)
end

-- Rows for the My books screen (exposed for the dev-check harness; factored
-- so the offline "fetch catalog" action can rebuild the screen in place).
function M.myBooksItems(browser)
    local cat = M.cachedCatalog()   -- session OR disk cache; never the network
    local recs = M.bookInventory(browser.quran, cat)
    local items = {}
    -- Top actions (owner 2026-07-22): get more, and a library-wide update
    -- check (replaces the old per-open-book "check for update").
    table.insert(items, {
        text = _("Get more books") .. " \226\134\146",   -- →
        callback = function() M.showBooks(browser) end,
    })
    table.insert(items, {
        text = _("Check all books for updates"),
        callback = function() M.checkAllUpdates(browser) end,
    })
    if not cat then
        table.insert(items, {
            text = _("Fetch catalog for full titles"),
            mandatory = "\226\134\187",   -- ↻
            callback = function()
                ensureCatalog(function()
                    browser:refreshScreen(M.myBooksItems(browser))
                end)
            end,
        })
    end
    -- ⚠ state shared with the results screen: renamed editions are known
    -- at build time, content updates only after a session check — the
    -- banner names which it is showing, so its number never silently
    -- disagrees with the check's (owner 2026-07-26).
    local isFlagged = M.bookFlagged
    local flagged, renamed_only = 0, true
    for _i, r in ipairs(recs) do
        if isFlagged(r) then
            flagged = flagged + 1
            if not r.outdated then renamed_only = false end
        end
    end
    if flagged > 0 then
        -- one tap for all of them (2026-12-01: after a test publish every
        -- book is flagged, and updating them one by one is a chore)
        table.insert(items, {
            text = _("Update all"),
            mandatory = tostring(flagged),
            callback = function() M.updateAllBooks(browser) end,
        })
        local label = renamed_only and _("Renamed editions") or _("Updates available")
        table.insert(items, {
            text = "\226\154\160 " .. label .. ": " .. flagged,  -- ⚠
            dim = true,
            separator = true,
        })
    else
        items[#items].separator = true   -- rule under the action rows
    end
    for _i, r in ipairs(recs) do
        table.insert(items, {
            text = r.title,       -- the canonical dot-joined title (wraps if long)
            -- its version; with an update, both versions (or the sign)
            mandatory = M.bookVersionLabel(r.version, r.variant and r.variant.version, isFlagged(r)),
            -- Owner 2026-07-26: tap opens the unified book dialog (Open ·
            -- Update · Download again · Delete), not the book directly;
            -- Open is its first button.
            callback = function()
                M.showBookDialog(browser, r.variant, { rec = r,
                    refresh = function()
                        browser:refreshScreen(M.myBooksItems(browser))
                    end })
            end,
        })
    end
    if #recs == 0 then
        table.insert(items, {
            text = _("No Quran books in your books folder yet."),
            dim = true,
        })
    end
    return items
end

--- Pure: does My books fetch the book list by itself before it opens?
--- Only when there is no list at all (a device that never fetched one),
--- the device is connected already, and the last such try is not a
--- moment ago. With a list in hand, however old: never.
function M.myBooksFetchesFirst(have_list, is_connected, tried_at, now)
    if have_list or not is_connected then return false end
    return M.mayRetryList(tried_at, now)
end

function M.showMyBooks(browser)
    local function show()
        browser:navigateForward(_("My books"), M.myBooksItems(browser), nil,
            { multiline = true, rebuild = function() return M.myBooksItems(browser) end })
    end
    -- The titles come from the book list (the maintainer, 2026-12-02: "I
    -- don't understand why it cannot keep the titles properly?"). It is
    -- kept on disk from the first fetch on, and a device that never
    -- fetched it does so here, once, without a Wi-Fi question; when that
    -- does not go through, the row "Fetch catalog for full titles" is
    -- there, and the next own try waits LIST_RETRY seconds.
    if M.myBooksFetchesFirst(M.cachedCatalog() ~= nil, connected(), M._catalog_tried) then
        M._catalog_tried = os.time()
        ensureCatalog(show, false, true)
        return
    end
    show()
end

-- ---------------------------------------------------------------------
-- Updates, all at once (2026-12-01). Three doors, one runner:
--   Content & features > "Update all"   packages with an older record
--   My books > "Update all"             books flagged by a check
--   Library & assets > "Check for updates"   asks both lists afresh,
--       checks every book, says what it found in one window, and offers
--       one button for all of it (the plugin itself last)
-- A package put there by hand is never touched by any of them: it is
-- compared on request ("Check files put here by hand") and, when it is the
-- manifest's build, recorded with that version, so that it is tracked
-- from then on.
-- ---------------------------------------------------------------------

-- Run jobs one after another, each under its own progress note. A job is
-- { label = "...", run = function() return true end | return nil, err }.
-- Returns how many succeeded, the list of { label, err } that did not,
-- and how many were left undone because the reader ended the batch (a
-- tap on the note of a transfer ends that job and every job after it).
local function runJobs(jobs, verb)
    local done, failed = 0, {}
    for i, job in ipairs(jobs) do
        local ok, err = withInfo(
            verb .. " " .. i .. "/" .. #jobs .. "\n" .. job.label, job.run, true)
        if ok then
            done = done + 1
        elseif err == M.CANCELLED then
            return done, failed, #jobs - i + 1
        else
            failed[#failed + 1] = { label = job.label, err = err }
        end
    end
    return done, failed, 0
end

-- Pure: the closing words of a batch. left = jobs not done because the
-- reader ended it.
function M.batchReport(done, failed, left)
    local lines = { _("Updated:") .. " " .. done .. "." }
    if failed and #failed > 0 then
        lines[#lines + 1] = _("Failed:") .. " " .. #failed .. "."
        for i = 1, math.min(#failed, 3) do
            lines[#lines + 1] = "\194\183 " .. tostring(failed[i].label) .. ": "
                .. tostring(failed[i].err or "?")
        end
    end
    if left and left > 0 then
        lines[#lines + 1] = _("Stopped.")
        lines[#lines + 1] = _("Not done:") .. " " .. left .. "."
    end
    return table.concat(lines, "\n")
end

-- The jobs that bring every tracked package up to date; second value:
-- whether a dictionary is among them (KOReader reads dictionaries at start).
local function contentJobs(man)
    local jobs, has_dict = {}, false
    for _i, it in ipairs(mergedDicts(man)) do
        if it.state == "update" then
            has_dict = true
            jobs[#jobs + 1] = { label = it.entry.bookname or it.entry.name,
                run = function() return installDictCore(it) end }
        end
    end
    for _i, it in ipairs(mergedData(man)) do
        if it.state == "update" then
            jobs[#jobs + 1] = { label = DATA_LABELS[it.entry.name] or it.entry.name,
                run = function() return installFlatCore("data", it.entry) end }
        end
    end
    for _i, it in ipairs(mergedTranslations(man)) do
        if it.state == "update" then
            jobs[#jobs + 1] = { label = it.entry.bookname or it.entry.name,
                run = function() return installFlatCore("translations", it.entry) end }
        end
    end
    return jobs, has_dict
end

-- a flagged book that the catalog knows: one that can be updated
local function isFlaggedBook(r)
    return M.bookFlagged(r) and r.variant ~= nil
end

local function bookJobs(recs)
    local jobs = {}
    for _i, r in ipairs(recs or {}) do
        if isFlaggedBook(r) then
            jobs[#jobs + 1] = { label = r.title or r.filename,
                run = function() return updateBookCore(r) end }
        end
    end
    return jobs
end

local RESTART_FOR_DICTS = _("Dictionaries need a restart.")
local REOPEN_BOOK = _("Open a book again to see its new build.")

function M.updateAllContent(browser)
    local man = M._manifest
    if not man then return end
    local jobs, has_dict = contentJobs(man)
    if #jobs == 0 then
        notify(_("Nothing to update."))
        return
    end
    online(function()
        local done, failed, left = runJobs(jobs, _("Updating"))
        rerender(browser)
        local report = M.batchReport(done, failed, left)
        if has_dict and done > 0 then
            askRestart(report .. "\n" .. RESTART_FOR_DICTS)
        else
            notify(report, #failed > 0)
        end
    end)
end

function M.updateAllBooks(browser)
    local jobs = bookJobs(M.bookInventory(browser.quran, M.cachedCatalog()))
    if #jobs == 0 then
        notify(_("No book is flagged for an update."))
        return
    end
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = _("Update all flagged books?") .. " (" .. #jobs .. ")\n"
            .. _("Each gets the current build.") .. "\n"
            .. _("Annotations stay.") .. "\n"
            .. _("The reading position may shift."),
        ok_text = _("Update all"),
        ok_callback = function()
            online(function()
                local done, failed, left = runJobs(jobs, _("Updating book"))
                browser:refreshScreen(M.myBooksItems(browser))
                notify(M.batchReport(done, failed, left)
                    .. (done > 0 and ("\n" .. REOPEN_BOOK) or ""), #failed > 0)
            end)
        end,
    })
end

--- Compare every package that lies on the device without a record with
-- the file list of its manifest entry. The same build: recorded with the
-- manifest's version (tracked from now on). Another build: recorded as
-- such and left alone.
function M.checkByHand(browser)
    local man = M._manifest
    if not man then return end
    local lfs = require("libs/libkoreader-lfs")
    local function size_of(path) return lfs.attributes(path, "size") end
    -- per verdict, how many of each kind
    local found = { same = {}, differs = {}, untold = {} }
    withInfo(_("Checking the files put here by hand…"), function()
        local kinds = {
            { key = "dicts", merged = mergedDicts(man) },
            { key = "data", merged = mergedData(man) },
            { key = "translations", merged = mergedTranslations(man) },
        }
        for _i, k in ipairs(kinds) do
            for _j, it in ipairs(k.merged) do
                if it.state == "unknown" then
                    local verdict = M.compareWithList(it.entry, it.dir, size_of, M.sha256File)
                    if verdict == "same" then
                        recordInstall(k.key, it.entry.name, it.entry.version)
                    elseif verdict == "differs" then
                        recordDiffers(k.key, it.entry.name, it.entry.version)
                    else
                        verdict = "untold"
                    end
                    found[verdict][k.key] = (found[verdict][k.key] or 0) + 1
                end
            end
        end
        return true
    end)
    rerender(browser)
    notify(M.byHandReport(found))
end

-- Pure: what the check of hand-placed files found: per verdict the number
-- and, under it, how many of each kind (a reader asked "which files?").
--   found = { same = { dicts = n, data = n, translations = n },
--             differs = { ... }, untold = { ... } }
function M.byHandReport(found)
    local KINDS = {
        { "dicts", _("Dictionaries:") },
        { "data", _("Data packages:") },
        { "translations", _("Translations:") },
    }
    local lines = {}
    local function part(verdict, head)
        local counts, total = found and found[verdict] or {}, 0
        for _i, kind in ipairs(KINDS) do total = total + (counts[kind[1]] or 0) end
        if total == 0 then return false end
        lines[#lines + 1] = head .. " " .. total .. "."
        for _i, kind in ipairs(KINDS) do
            local n = counts[kind[1]] or 0
            if n > 0 then lines[#lines + 1] = "\194\183 " .. kind[2] .. " " .. n .. "." end
        end
        return true
    end
    if part("same", _("The current build:")) then
        lines[#lines + 1] = _("They are tracked from now on.")
    end
    if part("differs", _("Another build:")) then
        lines[#lines + 1] = _("They are left as they are.")
        lines[#lines + 1] = _("Each is marked ≠ in its list.")
        lines[#lines + 1] = _("Tap one to replace it.")
    end
    part("untold", _("Could not be compared:"))
    if #lines == 0 then lines[1] = _("Nothing was put here by hand.") end
    return table.concat(lines, "\n")
end

--- Pure: the lines of the "Check for updates" window, and how many things
-- its button would update.
--   plugin  = { cur = "0.1.0", new = "9.12011", newer = bool, dev = bool }
--   content = counts over all package kinds: { installed, update, bytes,
--             unknown, differs }
--   books   = { total = n, update = n, no_catalog = bool }
--   bytes   = what the button would download, all kinds together
--   no_list = why the package list did not load (nil: it did); then there
--             is no plugin and no content to report, and the window says so
function M.updateReport(plugin, content, books, bytes, no_list)
    local lines, n = {}, 0
    if no_list then
        lines[#lines + 1] = _("The package list did not load.")
        for line in (tostring(no_list) .. "\n"):gmatch("(.-)\n") do
            if line ~= "" then lines[#lines + 1] = line end
        end
    end
    if plugin then
        local head = _("Plugin") .. " v" .. tostring(plugin.cur or "?") .. ": "
        if not plugin.newer then
            lines[#lines + 1] = head .. _("up to date.")
        elseif plugin.dev then
            lines[#lines + 1] = head .. "v" .. plugin.new .. " " .. _("is available.")
            lines[#lines + 1] = _("A development install is not updated.")
        else
            lines[#lines + 1] = head .. "v" .. plugin.new .. " " .. _("is available.")
            n = n + 1
        end
    end
    if content then
        if content.installed == 0 then
            lines[#lines + 1] = _("Dictionaries and data: none installed.")
        elseif content.update == 0 then
            lines[#lines + 1] = _("Dictionaries and data: up to date.")
        else
            lines[#lines + 1] = _("Dictionaries and data to update:") .. " "
                .. content.update .. "."
            n = n + content.update
        end
        if content.unknown > 0 then
            lines[#lines + 1] = _("Put here by hand, not compared:") .. " " .. content.unknown .. "."
        end
        if content.differs > 0 then
            lines[#lines + 1] = _("Another build, left alone:") .. " " .. content.differs .. "."
        end
    end
    if books then
        if books.total == 0 then
            lines[#lines + 1] = _("Books: none in your books folder.")
        elseif books.no_catalog then
            lines[#lines + 1] = _("Books: the book list did not load.")
        elseif books.update == 0 then
            lines[#lines + 1] = _("Books: up to date.")
        else
            lines[#lines + 1] = _("Books to update:") .. " " .. books.update .. "."
            n = n + books.update
        end
    end
    -- one size for all of it (bytes: what the button would download)
    if n > 0 and type(bytes) == "number" and bytes > 0 then
        lines[#lines + 1] = _("To download:") .. " " .. M.friendlySize(bytes) .. "."
    end
    return lines, n
end

--- One tap for the whole state: both lists asked afresh, every book of
-- the books folder checked, one window that says what was found. The two
-- lists are asked apart: one that does not load leaves the other, and the
-- window says which did not (only the reader's stop ends both).
function M.checkForUpdates(browser)
    online(function()
        local man, cat, err, cat_err
        withInfo(_("Checking for updates…"), function()
            man, err = M.fetchJSON(dictsBase() .. "/dicts.json")
            if err ~= M.CANCELLED then
                cat, cat_err = M.fetchJSON(booksBase() .. "/catalog.json")
            end
            return true
        end, true)
        if err == M.CANCELLED or cat_err == M.CANCELLED or (not man and not cat) then
            notifyFailure(err or cat_err, _("Could not fetch the catalog:"))
            return
        end
        if man then holdList("_manifest", man) end
        if cat then holdList("_catalog", cat) end
        cat = cat or M.cachedCatalog()

        local quran = browser.quran
        local recs = M.bookInventory(quran, cat)
        if cat then
            local plan
            withInfo(_("Checking your books for updates…"), function()
                plan = M.updatePlan(recs, function(r) return M.sha256File(r.path) end)
                return true
            end)
            M._content_updates = {}
            for _i, r in ipairs(plan and plan.content or {}) do
                M._content_updates[r.filename] = true
            end
        end
        local book_jobs = bookJobs(recs)
        -- without the package list: no plugin, no packages (nothing of an
        -- older list is passed off as the state of now)
        local content_jobs, has_dict, content = {}, false, nil
        if man then
            content_jobs, has_dict = contentJobs(man)
            content = { installed = 0, update = 0, bytes = 0, unknown = 0, differs = 0 }
            for _i, merged in ipairs({ mergedDicts(man), mergedData(man), mergedTranslations(man) }) do
                local c = M.countStates(merged)
                for key in pairs(content) do content[key] = content[key] + c[key] end
            end
        end
        local p = man and man.plugin
        local cur = M.pluginVersion(quran.path)
        local plugin = p and {
            cur = cur, new = p.version,
            newer = M.versionNewer(p.version, cur),
            dev = isDevInstall(quran.path),
        } or nil
        local plugin_due = plugin and plugin.newer and not plugin.dev

        local bytes = (content and content.bytes or 0) + (plugin_due and (tonumber(p.size) or 0) or 0)
        for _i, r in ipairs(recs) do
            if isFlaggedBook(r) then bytes = bytes + (tonumber(r.variant.size) or 0) end
        end
        local lines, n = M.updateReport(plugin, content,
            { total = #recs, update = #book_jobs, no_catalog = cat == nil }, bytes,
            (not man) and (err or "?") or nil)

        local UIManager = require("ui/uimanager")
        local ButtonDialog = require("ui/widget/buttondialog")
        local dialog
        local buttons = {}
        if n > 0 then
            table.insert(buttons, {{
                text = _("Update all") .. " (" .. n .. ")",
                callback = function() online(function()
                    UIManager:close(dialog)
                    local jobs = {}
                    for _i, job in ipairs(content_jobs) do jobs[#jobs + 1] = job end
                    for _i, job in ipairs(book_jobs) do jobs[#jobs + 1] = job end
                    local plugin_done = false
                    if plugin_due then
                        -- last: the folder this code runs from is swapped
                        jobs[#jobs + 1] = { label = _("Plugin") .. " v" .. p.version,
                            run = function()
                                local ok, why = installPluginCore(quran, p)
                                plugin_done = ok and true or false
                                return ok, why
                            end }
                    end
                    local done, failed, left = runJobs(jobs, _("Updating"))
                    local report = M.batchReport(done, failed, left)
                    if #book_jobs > 0 and left == 0 then report = report .. "\n" .. REOPEN_BOOK end
                    if plugin_done or (has_dict and done > 0) then
                        -- say what the restart is for, and nothing that
                        -- did not happen
                        local why = RESTART_FOR_DICTS
                        if plugin_done then
                            why = _("The new plugin needs a restart.")
                                .. (has_dict and ("\n" .. _("So do the dictionaries.")) or "")
                        end
                        askRestart(report .. "\n" .. why)
                    else
                        notify(report, #failed > 0)
                    end
                end) end,
            }})
        end
        table.insert(buttons, {{
            text = _("Close"),
            callback = function() UIManager:close(dialog) end,
        }})
        dialog = ButtonDialog:new{
            title = table.concat(lines, "\n"),
            buttons = buttons,
        }
        UIManager:show(dialog)
    end)
end

--- "Refresh catalogs": both lists asked of the server now. A list in hand
-- stays until its new one is here, so nothing is lost when the server
-- does not answer, and My books keeps its titles. The two lists are asked
-- apart: one that does not load leaves the other, and the note says which
-- did not. (Nobody needs this row for an update: every check asks the
-- server, and a list a screen shows renews itself.)
function M.refreshLists()
    online(function()
        local man, cat, err, cat_err
        withInfo(_("Fetching the catalogs…"), function()
            man, err = M.fetchJSON(dictsBase() .. "/dicts.json")
            if err ~= M.CANCELLED then
                cat, cat_err = M.fetchJSON(booksBase() .. "/catalog.json")
            end
            return true
        end, true)
        if man then holdList("_manifest", man) end
        if cat then holdList("_catalog", cat) end
        if err == M.CANCELLED or cat_err == M.CANCELLED or (not man and not cat) then
            notifyFailure(err or cat_err, _("Could not fetch the catalog:"))
        elseif not man then
            notifyFailure(err, _("The package list did not load:"))
        elseif not cat then
            notifyFailure(cat_err, _("The book list did not load:"))
        else
            notify(_("Catalogs refreshed."))
        end
    end)
end

local function buildLibraryItems(browser)
    return {
        {
            -- Your Quran editions: the inventory (open, and — next phases —
            -- manage/update/delete). Get books is the install catalog.
            text = _("My books"),
            separator = true,
            callback = function() M.showMyBooks(browser) end,
        },
        {
            -- Q4 reframe: dicts + data packages are one user concept.
            -- The 6 feature-named data packages sit at the top of this
            -- screen; the large, content-named dictionary list lives
            -- behind a "Dictionaries (N)" drill-in appended there.
            text = _("Content & features"),
            callback = function() M.showData(browser) end,
        },
        {
            -- ND-25 P3: the reading-side index (per-shelf grouping,
            -- About + browse doors); installs stay above
            text = _("Browse dictionaries"),
            callback = function()
                if browser.showDictIndex then browser:showDictIndex() end
            end,
        },
        {
            text = _("Get books"),
            callback = function() M.showBooks(browser) end,
        },
        {
            -- relocated from the quick panel (design D7: panel = launcher)
            text = _("Restore book data"),
            separator = true,
            callback = function()
                if browser.quran and browser.quran.restoreBookData then
                    browser.quran:restoreBookData()
                end
            end,
        },
        {
            -- everything at once: the plugin, the packages, the books
            text = _("Check for updates"),
            callback = function() M.checkForUpdates(browser) end,
        },
        {
            text = _("Check for plugin update"),
            separator = true,
            callback = function() M.checkPluginUpdate(browser) end,
        },
        {
            text = _("Refresh catalogs"),
            callback = function() M.refreshLists() end,
        },
        {
            text = _("Asset source"),
            mandatory = M.assetSource() == "test" and _("test build") or _("official"),
            callback = function() M.showSourceDialog(browser) end,
        },
    }
end

-- Official releases vs the rolling test-build pre-release (beta channel).
function M.showSourceDialog(browser)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local cur = M.assetSource()
    local dialog
    local function pick(src)
        UIManager:close(dialog)
        if src == cur then return end
        M.setAssetSource(src)
        notify(src == "test"
            and _("Downloads now come from the test build.\nIt is for testing and is replaced often.")
            or (DEFAULT_SOURCE == "test"
                and _("Downloads now come from official releases.\nThere is no official release yet, so nothing can be downloaded there.")
                or _("Downloads now come from official releases.")))
        browser:refreshScreen(buildLibraryItems(browser))
    end
    dialog = ButtonDialog:new{
        title = DEFAULT_SOURCE == "test"
            and _("Where books, dictionaries and data packages are downloaded from.\nThere is no official release yet, so the test build is used.\nThe test build is for testing and is replaced often.")
            or _("Where books, dictionaries and data packages are downloaded from.\nThe test build is for testing and is replaced often."),
        buttons = {
            {{
                text = (cur == "official" and "✓ " or "") .. _("Official releases"),
                callback = function() pick("official") end,
            }},
            {{
                text = (cur == "test" and "✓ " or "") .. _("Test build"),
                callback = function() pick("test") end,
            }},
            {{
                text = _("Close"),
                callback = function() UIManager:close(dialog) end,
            }},
        },
    }
    UIManager:show(dialog)
end

function M.showLibrary(browser)
    -- the window these screens live in (the exit question closes it)
    M._browser = browser
    browser:navigateForward(_("Library & assets"), buildLibraryItems(browser))
end

return M
