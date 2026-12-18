--[[--
quran_home_data.lua: what the Quran home (quran_home.lua) shows, read from
what the plugin and KOReader keep. Nothing here asks the network.

  the kept place   the last visible ayah of a Quran book, kept when the
                   book closes and whenever KOReader saves the book's
                   settings (main.lua: onCloseDocument, onSaveSettings),
                   with its book, the book's riwayah and the numbering the
                   record holds; shown while it is still the book's place
  the card         "Continue" (no Quran book of ours open: the last Quran
                   book) or "Back to the book" (in a Quran book of ours)
  the shelf        the reader's other Quran books, from My books' list
  needs a look     books with an update (the kept book list) and packages
                   with an update (the package list, when this session
                   holds one)
  the kept covers  a small copy of each book's cover in a folder of
                   KOReader's cache, made from the book once and renewed
                   when the book's file or the reader's own cover for it
                   changes; the folder can be removed at any time and
                   nothing is lost

Pure functions first (the helper harness checks them), then the ones that
read KOReader's and the plugin's files. GPL-3.0.
]]

local logger = require("logger")
local _ = require("gettext")

local M = {}

local DASH = "\226\128\147"   -- –

--- The plugin's setting that holds the kept place
M.PLACE_KEY = "last_quran_place"

--- The folder of KOReader's cache the kept covers are in
M.COVER_FOLDER = "quran_home_covers"

-- ---------------------------------------------------------------------
-- Pure
-- ---------------------------------------------------------------------

--- A place as the plugin's other places show it (the Explorer's "Current
--- position"): "Al-Kahf 18:7–10", "Al-Kahf 18:10", or the surah alone.
--- Without a name: "18:7–10", "18:10", "Surah 18".
function M.placeLabel(name, surah, first, last)
    if not surah then return nil end
    local lead = name and (name .. " ") or ""
    if first and last and last > first then
        return string.format("%s%d:%d%s%d", lead, surah, first, DASH, last)
    elseif first then
        return string.format("%s%d:%d", lead, surah, first)
    end
    return name or (_("Surah %1"):gsub("%%1", tostring(surah)))
end

--- The record kept for a book's place. surah, first, last: the first and
--- the last ayah on the page, in Hafs numbers whatever the book's riwayah
--- (numbering = "hafs" says so; the plugin shows places in Hafs numbers);
--- nil when the page shows no surah. xpointer: KOReader's own place, as it
--- saves it beside the book (last_xpointer). nil without a file or a place.
function M.placeRecord(file, riwayah, surah, first, last, xpointer, at)
    if type(file) ~= "string" or type(xpointer) ~= "string" then return nil end
    return {
        file = file,
        riwayah = riwayah or "hafs",
        numbering = "hafs",
        surah = surah,
        first = first,
        last = last,
        xpointer = xpointer,
        at = at,
    }
end

--- Whether two records name the same place (the time left aside)
function M.samePlace(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    return a.file == b.file and a.xpointer == b.xpointer
        and a.riwayah == b.riwayah and a.numbering == b.numbering
        and a.surah == b.surah and a.first == b.first and a.last == b.last
end

--- The kept place of `file`, while it is still where KOReader keeps the
--- book: KOReader's own saved place (`saved_xpointer`, the book's
--- last_xpointer) is the one the record was taken at. A book read on
--- without the plugin seeing it saved (the app was ended) has no place.
function M.placeFor(kept, file, saved_xpointer)
    if type(kept) ~= "table" or kept.file ~= file then return nil end
    if kept.numbering ~= "hafs" or not kept.surah then return nil end
    if type(saved_xpointer) ~= "string" or kept.xpointer ~= saved_xpointer then return nil end
    return kept
end

--- What the card says of a kept place: its last visible ayah, where the
--- reader stopped ("Al-Kahf 18:10"). surahName(s): the surah's name.
function M.keptLabel(kept, surahName)
    if type(kept) ~= "table" or not kept.surah then return nil end
    local s = kept.surah
    return M.placeLabel(surahName and surahName(s), s, kept.last or kept.first)
end

--- "43% read": rounded down, as KOReader's own lists show it
function M.percentLabel(pct)
    if type(pct) ~= "number" then return nil end
    return (_("%1% read"):gsub("%%1", tostring(math.floor(pct * 100))))
end

--- The books of the shelf: `books` (My books' list) without the card's
--- book, at most n. real: the card's file as KOReader's lists name it.
function M.shelf(books, card_file, real, n)
    local out = {}
    for _i, r in ipairs(books or {}) do
        if not (card_file and (r.path == card_file or r.path == real)) then
            out[#out + 1] = r
            if #out >= n then break end
        end
    end
    return out
end

--- What needs a look: one row for each kind that has a count, in the
--- order the Library tab lists them
function M.needsRows(n_books, n_packages)
    local out = {}
    if (n_books or 0) > 0 then
        out[#out + 1] = { kind = "books", text = _("Books with an update"), count = n_books }
    end
    if (n_packages or 0) > 0 then
        out[#out + 1] = { kind = "packages", text = _("Packages with an update"), count = n_packages }
    end
    return out
end

function M.needsTotal(rows)
    local t = 0
    for _i, it in ipairs(rows or {}) do t = t + (it.count or 0) end
    return t
end

--- What a kept cover is made from: the book's file (size, time) and the
--- reader's own cover for it, when there is one (its file, size, time).
--- Another signature: the copy is from before a change.
function M.coverSignature(book_size, book_mtime, custom, custom_size, custom_mtime)
    return table.concat({ tostring(book_size), tostring(book_mtime), tostring(custom or ""),
        tostring(custom_size or ""), tostring(custom_mtime or "") }, "|")
end

--- A kept cover's file name: the book's part (from its path), the size,
--- and the part of what it was made from
function M.coverName(book_part, w, h, sig_part)
    return string.format("%s_%dx%d_%s.png", book_part, w, h, sig_part)
end

--- The start of the names of every copy of one book at one size
function M.coverStem(book_part, w, h)
    return string.format("%s_%dx%d_", book_part, w, h)
end

--- A picture of src_w x src_h made to fit w x h, its shape kept
function M.fitSize(src_w, src_h, w, h)
    local s = math.min(w / src_w, h / src_h)
    return math.max(1, math.floor(src_w * s)), math.max(1, math.floor(src_h * s))
end

--- The tab bar's places: a twentieth of the width left free at each side,
--- for KOReader's corner gestures; the rest shared by the n tabs
function M.tabPlaces(width, n)
    local corner = math.floor(width / 20)
    return corner, math.floor((width - 2 * corner) / n)
end

--- The shelf of n covers in a place w wide with room left below: two rows
--- of three (the look of the tabs as chosen), or one row of them all when
--- that makes the covers larger (a turned screen: six in a row; three books
--- or fewer: one row of the three places). cap: a cover's largest height;
--- gap: the least space between two covers, and between the rows; ratio: a
--- cover's width over its height. Two rows when both are as large.
--- @return per_row, cover_w, cover_h
function M.shelfLayout(n, w, room, cap, gap, ratio)
    local best
    for _i, rows in ipairs({ 2, 1 }) do
        local per_row = rows == 2 and 3 or math.max(3, n)
        local h = math.min(cap, math.floor((room - (rows - 1) * gap) / rows))
        local cw = math.floor(h * ratio)
        local fit = math.floor((w - (per_row - 1) * gap) / per_row)
        if cw > fit then
            cw = fit
            h = math.floor(cw / ratio)
        end
        if not best or h > best.h then
            best = { per_row = per_row, w = math.max(1, cw), h = math.max(1, h) }
        end
    end
    return best.per_row, best.w, best.h
end

-- ---------------------------------------------------------------------
-- What the plugin and KOReader keep
-- ---------------------------------------------------------------------

--- The plugin's Library module, as the Explorer loads it
function M.assets(quran)
    if not quran._assets_mod then
        local ok, mod = pcall(dofile, (quran.path or "") .. "/quran_assets.lua")
        if ok and type(mod) == "table" then
            quran._assets_mod = mod
        else
            logger.info("quran.koplugin: home: quran_assets.lua unavailable:", tostring(mod))
        end
    end
    return quran._assets_mod
end

local function realpath(file)
    local ok, ffiutil = pcall(require, "ffi/util")
    return ok and ffiutil.realpath(file) or file
end

--- The reader's Quran books as My books lists them: the books folder, the
--- most recently opened first, titled by the kept book list (file names
--- without one)
function M.books(quran)
    local A = M.assets(quran)
    if not (A and A.bookInventory) then return {} end
    local ok, recs = pcall(A.bookInventory, quran, A.cachedCatalog())
    if not ok then
        logger.info("quran.koplugin: home: the books could not be read:", tostring(recs))
        return {}
    end
    return recs
end

--- A book's title as My books shows it; a book outside the books folder by
--- the kept book list too, else by its file name
function M.titleOf(quran, books, file)
    if not file then return nil end
    local real = realpath(file)
    for _i, r in ipairs(books or {}) do
        if r.path == real or r.path == file then return r.title end
    end
    local name = file:match("([^/]+)$") or file
    local A = M.assets(quran)
    local cat = A and A.cachedCatalog and A.cachedCatalog()
    if cat and A.classifyBook then
        local ok, rec = pcall(A.classifyBook, name, nil, cat.variants, cat.languages)
        if ok and rec and rec.title then return rec.title end
    end
    return (name:gsub("%.epub$", ""))
end

-- the open book's visible ayahs, in Hafs numbers (the Explorer's way)
local function visiblePlace(quran)
    local actions = quran._actionsModule and quran:_actionsModule()
    if not (actions and actions.visibleAyahRange) then return nil end
    local ok, s, a1, a2 = pcall(actions.visibleAyahRange, quran)
    if not (ok and s) then return nil end
    local function hafs(a)
        if a and quran._warshToHafs then return quran:_warshToHafs(s, a) end
        return a
    end
    return s, hafs(a1), hafs(a2)
end

--- What the card shows, or nil when no Quran book is known. In a Quran
--- book of ours: that book and its place now. With no book of ours open
--- (the file browser, or any other book): the last Quran book, its
--- progress, and the kept place while it is still the book's. Nothing is
--- read from an open book that is not ours.
function M.cardInfo(quran, books)
    local ui = quran.ui
    local doc = ui and ui.document
    if doc and require("quran_book").oursOpen(quran) then
        local s, h1, h2 = visiblePlace(quran)
        local pct
        pcall(function()
            -- KOReader's own measure, which it saves as percent_finished
            local footer = ui.view and ui.view.footer
            pct = footer and footer.percent_finished
        end)
        return { in_book = true, file = doc.file, percent = pct,
            place = M.placeLabel(s and quran:surahName(s), s, h1, h2),
            title = M.titleOf(quran, books, doc.file) }
    end
    local lfs = require("libs/libkoreader-lfs")
    local file = quran.settings:readSetting("last_quran_book")
    if not (type(file) == "string" and lfs.attributes(file, "mode") == "file") then return nil end
    local pct, saved_xp
    pcall(function()
        local DocSettings = require("docsettings")
        if DocSettings:hasSidecarFile(file) then
            local ds = DocSettings:open(file)
            pct = ds:readSetting("percent_finished")
            saved_xp = ds:readSetting("last_xpointer")
        end
    end)
    local kept = M.placeFor(quran.settings:readSetting(M.PLACE_KEY), file, saved_xp)
    return { file = file, percent = pct, kept = kept,
        place = M.keptLabel(kept, function(n) return quran:surahName(n) end),
        title = M.titleOf(quran, books, file) }
end

--- Keep the open Quran book's place. main.lua calls it when the book
--- closes (KOReader sends CloseDocument while the document still answers)
--- and when KOReader saves the book's settings (before sleep, when the app
--- is paused, on its own timer). Written only when the place changed.
--- Returns true when it wrote.
function M.keepPlace(quran)
    if not quran._is_quran_book then return false end
    local ui = quran.ui
    local doc = ui and ui.document
    local xp = ui and ui.rolling and ui.rolling.xpointer
    if not (doc and doc.file and type(xp) == "string") then return false end
    local s, h1, h2 = visiblePlace(quran)
    local rec = M.placeRecord(doc.file, quran._riwayah, s, h1, h2, xp, os.time())
    if not rec then return false end
    if M.samePlace(quran.settings:readSetting(M.PLACE_KEY), rec) then return false end
    quran.settings:saveSetting(M.PLACE_KEY, rec)
    quran.settings:flush()
    return true
end

--- Books and packages with an update, from what the plugin keeps: the kept
--- book list's marks on My books' list, and the package list when this
--- session holds one (the plugin keeps that list for the session only)
function M.needs(quran, books)
    local A = M.assets(quran)
    if not A then return {} end
    local n_books = 0
    for _i, r in ipairs(books or {}) do
        if A.bookFlagged and A.bookFlagged(r) then n_books = n_books + 1 end
    end
    local n_packages = 0
    if A._manifest and A.contentUpdateCount then
        local ok, n = pcall(A.contentUpdateCount, A._manifest)
        if ok and type(n) == "number" then n_packages = n end
    end
    return M.needsRows(n_books, n_packages)
end

-- ---------------------------------------------------------------------
-- The kept covers
-- ---------------------------------------------------------------------

local function coverDir()
    local DataStorage = require("datastorage")
    return DataStorage:getDataDir() .. "/cache/" .. M.COVER_FOLDER
end

--- How many covers this session read from books (the rig counts them)
M.read_from_books = 0

--- The file of the kept copy of a book's cover, w x h at most. Made the
--- first time from KOReader's own reading of the book's cover (the
--- reader's own cover first, as KOReader shows it), then read from the
--- copy. nil when the book has no cover (that is kept too, so the book is
--- not opened again for it) or the copy cannot be written. open_doc: the
--- open document, when it is this book (it is not opened a second time).
function M.coverFile(path, w, h, open_doc)
    local lfs = require("libs/libkoreader-lfs")
    local md5 = require("ffi/sha2").md5
    local size = lfs.attributes(path, "size")
    if not size then return nil end
    local custom
    pcall(function() custom = require("docsettings"):findCustomCoverFile(path) end)
    local sig = M.coverSignature(size, lfs.attributes(path, "modification"), custom,
        custom and lfs.attributes(custom, "size"), custom and lfs.attributes(custom, "modification"))
    local dir = coverDir()
    local book_part = md5(path)
    local name = M.coverName(book_part, w, h, md5(sig):sub(1, 16))
    local file = dir .. "/" .. name
    if lfs.attributes(file, "mode") == "file" then return file end
    if lfs.attributes(file .. ".none", "mode") == "file" then return nil end
    if lfs.attributes(dir, "mode") ~= "directory" then lfs.mkdir(dir) end
    -- older copies of this book at this size go: they are from before a
    -- change of the book or of its cover
    local stem = M.coverStem(book_part, w, h)
    pcall(function()
        for entry in lfs.dir(dir) do
            if entry:sub(1, #stem) == stem then os.remove(dir .. "/" .. entry) end
        end
    end)
    local made, err = pcall(function()
        local BookInfo = require("apps/filemanager/filemanagerbookinfo")
        M.read_from_books = M.read_from_books + 1
        local src
        if open_doc and open_doc.file == path then
            src = BookInfo:getCoverImage(open_doc)
        else
            src = BookInfo:getCoverImage(nil, path)
        end
        if not src then
            local f = io.open(file .. ".none", "w")
            if f then f:close() end
            file = nil
            return
        end
        local RenderImage = require("ui/renderimage")
        local sw, sh = M.fitSize(src:getWidth(), src:getHeight(), w, h)
        local bb = RenderImage:scaleBlitBuffer(src, sw, sh, true)
        bb:writePNG(file)
        bb:free()
    end)
    if not made then
        logger.info("quran.koplugin: home: no kept cover for", path, tostring(err))
        if file then os.remove(file) end
        return nil
    end
    if file and lfs.attributes(file, "mode") ~= "file" then return nil end
    return file
end

return M
