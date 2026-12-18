--[[--
quran_book.lua: what a book says about itself (2026-12-11).

One place answers three questions about a book, for main.lua (its book
detection) and for Setup (quran_setup.lua, before and after loading):

1. Is it one of OUR books? Every book built since 2026-11-11 carries a
   second identifier, "urn:quran-ebook:<variant id>": the identity tag.
   Its form never changes. A book from before the tag (v0.2.0 to
   v0.10.0, and the test builds until 2026-11-11) is ours when its
   package file holds the subject line "Quran" and the publisher
   "quran-ebook"; our builder has written both since v0.2.0. KOReader
   hands a plugin a book's identifiers and subjects but not its
   publisher, so the publisher is read from the package file, and only
   for a book that has our subject line and no tag.
   Not ours: a book of v0.1.0 (February 2026, replaced the same day),
   which carries neither; another publisher's book with the subject
   "Quran"; any book that only mentions the Quran.
2. Its riwayah and its script: from the variant id (the book
   repository's file name grammar, quran_{riwayah}-{ortho}[-{enc}]_
   {font}_{gran}[-{placement}]_ar...; the ortho is "uthmani" or
   "indopak"). For a book without the tag the riwayah comes from the
   words of its description or title, as before, and the script is not
   known (nil).
3. Does the plugin act in it? Only in a book of ours (since 2026-12-18):
   the status bar's items, the header, the marks, a held number as an
   ayah, "the last Quran book" and the popup fonts need a book whose
   markup the plugin knows. main.lua's flag _is_quran_book is true for
   a book of ours alone, and `oursOpen` / `noOursOpen` below are the two
   questions every other module asks. Until then the flag followed a
   broad rule (any book whose subject or description mentions the Quran,
   or whose contents list juz entries); `describe` still reports that
   rule's first half as `quran`, and nothing acts on it.

Forks and Calibre (measured 2026-12-11 with Calibre 9.19.0 on a book of
today, and the results read through KOReader's own engine):
  * A fork of the builder writes the same tag. Its books are ours to the
    plugin: they are made by the same code and carry the same markup.
    The plugin cannot tell them apart and does not try (only the
    catalog's checksums could).
  * Calibre keeps the tag in every path tried, in one of three forms:
    "Polish books" leaves it as it is; a change of the metadata
    (ebook-meta, which the library's save, send and edit use) writes
    "quran-ebook:<id>"; a conversion writes "QURAN-EBOOK:<id>" (EPUB 3),
    or opf:scheme="QURAN-EBOOK" (EPUB 2), which KOReader's engine hands
    over as "QURAN-EBOOK:<id>". All three count as the tag here, the
    scheme in any letter case, and so does the tag behind one other
    scheme of an EPUB 2 book ("URI:urn:quran-ebook:<id>"). Every path
    keeps the subject and the publisher, so a book that lost the tag
    would still be ours by them.
  * A converted book carries Calibre's markup instead of ours: what the
    plugin reads from the markup (the ayah ids, the classes of the
    marks) may be missing, and those features then do nothing, since
    they act only on their own elements. Setup's settings fit it all
    the same.

Everything here only reads: the plugin never edits a book.
GPL-3.0.
]]

local M = {}

-- The identity tag is "urn:quran-ebook:<variant id>" (the book
-- repository's builder, IDENTITY_PREFIX); Calibre writes the scheme and
-- the id alone ("quran-ebook:<id>"), in either letter case.
M.SCHEME = "quran-ebook"
-- What our builder writes into every book since v0.2.0
M.SUBJECT = "Quran"
M.PUBLISHER = "quran-ebook"

-- Without the white space at its ends, in time linear in its length (the
-- pattern "^%s*(.-)%s*$" takes the square of a long run of spaces inside)
local function trim(s)
    if s:find("^%s*$") then return "" end
    return (s:match("^%s*(.*%S)"))
end

--- What a variant id says, or nil when it does not follow the grammar.
-- quran_{riwayah}-{ortho}[-{enc}]_{font}_{gran}[-{placement}]_ar[...]
-- Read by its shape, not by a list of known words: a riwayah or a font
-- added later is read as it is written.
-- @return { id, riwayah, script, encoding, font, granularity, placement }
function M.parseVariant(id)
    if type(id) ~= "string" then return nil end
    local riwayah, ortho, enc, font, gran, placement =
        id:match("^quran_(%l+)%-(%l+)%-?(%w*)_(%w+)_(%l+)%-?(%l*)_ar")
    if not riwayah then return nil end
    return {
        id = id,
        riwayah = riwayah,
        script = ortho,
        encoding = enc ~= "" and enc or nil,
        font = font,
        granularity = gran,
        placement = placement ~= "" and placement or nil,
    }
end

-- The id in one identifier, when it is our tag: "urn:quran-ebook:<id>" or
-- "quran-ebook:<id>", the scheme in any letter case; also behind one
-- other scheme, which KOReader's engine writes in front of the text of an
-- EPUB 2 identifier that names one ("URI:urn:quran-ebook:<id>" for
-- opf:scheme="URI").
local function tagId(s)
    local low = s:lower()
    local skip = 0
    for _pass = 1, 2 do
        if low:sub(skip + 1, skip + 16) == "urn:quran-ebook:" then return s:sub(skip + 17) end
        if low:sub(skip + 1, skip + 12) == "quran-ebook:" then return s:sub(skip + 13) end
        skip = low:find(":", 1, true)
        if not skip then return nil end
    end
    return nil
end

--- The variant id in a book's identifiers, and what it says; nil when
-- none of them is our tag. `identifiers` is one per line, as KOReader's
-- engine hands them over (and as `packageMeta` gives them).
function M.variantOf(identifiers)
    if type(identifiers) ~= "string" then return nil end
    for line in identifiers:gmatch("[^\n]+") do
        local id = tagId(trim(line))
        local v = id and M.parseVariant(id)
        if v then return id, v end
    end
    return nil
end

--- The subject line our builder writes: exactly "Quran", one line among
-- the book's subjects (KOReader's engine hands several over one per line).
-- "Quranic studies" or "The Quran" is somebody else's subject.
function M.hasOurSubject(keywords)
    if type(keywords) ~= "string" then return false end
    for line in keywords:gmatch("[^\n]+") do
        if trim(line) == M.SUBJECT then return true end
    end
    return false
end

--- The broad rule the plugin went by until 2026-12-18 (`describe` still
-- reports it as `quran`; nothing acts on it): the subject or the
-- description holds "Quran" somewhere.
function M.mentionsQuran(keywords, description)
    return (type(keywords) == "string" and keywords:find("Quran", 1, true) ~= nil)
        or (type(description) == "string" and description:find("Quran", 1, true) ~= nil)
end

--- The riwayah by the words of a book without the tag, as the plugin has
-- read it since July: our builder writes "Riwayat Warsh 'an Nafi'" into
-- the description, and the Arabic title carries the name (ورش) too.
function M.riwayahByWords(description, title)
    if (type(description) == "string" and description:find("Warsh", 1, true))
        or (type(title) == "string" and title:find("\217\136\216\177\216\180", 1, true)) then
        return "warsh"
    end
    return "hafs"
end

--- A book from before the tag, by its package file: our subject line and
-- our publisher. `meta` as `packageMeta` gives it.
function M.oursByMarks(meta)
    return type(meta) == "table" and M.hasOurSubject(meta.keywords)
        and type(meta.publisher) == "string" and trim(meta.publisher) == M.PUBLISHER
end

--- Is a book ours, by its package file? (the tag, or our subject and
-- publisher)
function M.oursByPackage(meta)
    if type(meta) ~= "table" then return false end
    return M.variantOf(meta.identifiers) ~= nil or M.oursByMarks(meta)
end

--- Before loading, by the metadata KOReader saved for a book it has
--- opened before (its `doc_props`, as the engine read them from the
--- file): true, ours by the tag; nil, our subject line without the tag
--- (the publisher decides, and it is only in the file); false, neither.
function M.savedVerdict(props)
    if type(props) ~= "table" then return nil end
    if M.variantOf(props.identifiers) then return true end
    if M.hasOurSubject(props.keywords) then return nil end
    return false
end

-- A package file's text without its comments, which an XML reader passes
-- over (one left open runs to the end of the file)
local function withoutComments(opf)
    local parts, pos = {}, 1
    while true do
        local a = opf:find("<!--", pos, true)
        if not a then break end
        parts[#parts + 1] = opf:sub(pos, a - 1)
        local b = opf:find("-->", a + 4, true)
        if not b then return table.concat(parts) end
        pos = b + 3
    end
    parts[#parts + 1] = opf:sub(pos)
    return table.concat(parts)
end

-- The text of every element `name` in a package file, in order, trimmed.
-- One pass from left to right, as an XML reader goes: an element written
-- as <name .../> is there and empty, and a file our builder never writes
-- (an element left open) costs no more than its length.
local function texts(opf, name)
    local out, pos = {}, 1
    local open, close = "<" .. name, "</" .. name .. ">"
    while true do
        local a = opf:find(open, pos, true)
        if not a then break end
        local after = opf:sub(a + #open, a + #open)
        if after == ">" or after == "/" or after:find("^%s") then
            local b = opf:find(">", a + #open, true)
            if not b then break end
            local attrs = opf:sub(a + #open, b - 1)
            if attrs:sub(-1) == "/" then
                out[#out + 1] = { attrs = attrs:sub(1, -2), text = "" }
                pos = b + 1
            else
                local c = opf:find(close, b + 1, true)
                if not c then break end
                out[#out + 1] = { attrs = attrs, text = trim(opf:sub(b + 1, c - 1)) }
                pos = c + #close
            end
        else
            -- another element whose name begins the same way
            pos = a + #open
        end
    end
    return out
end

--- What a package file's text says about its book, in the forms
--- KOReader's engine uses for the same fields: the identifiers one per
--- line, each "scheme:value" when the element has a scheme attribute (an
--- EPUB 2 book) and its text otherwise; the subjects one per line; the
--- first description, title and publisher. Comments are passed over and
--- empty elements say nothing; entities are left as written (no rule here
--- reads one). nil for no text.
function M.packageMeta(opf)
    if type(opf) ~= "string" then return nil end
    opf = withoutComments(opf)
    local ids = {}
    for _i, e in ipairs(texts(opf, "dc:identifier")) do
        if e.text ~= "" then
            local scheme = e.attrs:match('scheme%s*=%s*"([^"]*)"') or e.attrs:match("scheme%s*=%s*'([^']*)'")
            ids[#ids + 1] = (scheme and scheme ~= "") and (scheme .. ":" .. e.text) or e.text
        end
    end
    local subjects = {}
    for _i, e in ipairs(texts(opf, "dc:subject")) do
        if e.text ~= "" then subjects[#subjects + 1] = e.text end
    end
    local function first(name)
        for _i, e in ipairs(texts(opf, name)) do
            if e.text ~= "" then return e.text end
        end
        return nil
    end
    return {
        identifiers = (#ids > 0) and table.concat(ids, "\n") or nil,
        keywords = (#subjects > 0) and table.concat(subjects, "\n") or nil,
        description = first("dc:description"),
        title = first("dc:title"),
        publisher = first("dc:publisher"),
    }
end

--- The package file's path inside an EPUB, from META-INF/container.xml.
function M.containerPath(xml)
    if type(xml) ~= "string" then return nil end
    return xml:match('full%-path%s*=%s*"([^"]+)"') or xml:match("full%-path%s*=%s*'([^']+)'")
end

--- Look inside an EPUB file (named .epub or .epub3, as KOReader opens
--- them) without loading it, with KOReader's archive reader: the text of
--- its package file and that file's path inside the book, and, when
--- `more(opf, opf_path)` names another entry, that entry's text too (Setup
--- asks for the contents file). Any failure gives nil; the file is
--- released on every path.
function M.readEpub(path, more)
    if type(path) ~= "string" or not path:lower():find("%.epub3?$") then return nil end
    local ok, Archiver = pcall(require, "ffi/archiver")
    if not ok or type(Archiver) ~= "table" or not Archiver.Reader then return nil end
    local opf_path, opf, extra, arc
    local done, err = pcall(function()
        arc = Archiver.Reader:new()
        if not arc:open(path) then
            arc = nil
            return
        end
        for entry in arc:iterate() do
            if entry.path == "META-INF/container.xml" then
                opf_path = M.containerPath(arc:extractToMemory(entry.path))
                if not opf_path then break end
            elseif opf_path and entry.path == opf_path then
                opf = arc:extractToMemory(entry.path)
                break
            end
        end
        -- a package file listed before the container: go back for it
        if opf_path and not opf then opf = arc:extractToMemory(opf_path) end
        local want = opf and type(more) == "function" and more(opf, opf_path) or nil
        if want then
            extra = arc:extractToMemory(want)
            if extra == nil then
                -- KOReader's archive reader knows an entry only once it
                -- has walked to it: one listed after the package file is
                -- walked to now
                for entry in arc:iterate() do
                    if entry.path == want then
                        extra = arc:extractToMemory(entry.path)
                        break
                    end
                end
            end
        end
    end)
    if arc then pcall(function() arc:close() end) end
    if not done then
        local logger = require("logger")
        logger.info("quran.koplugin: could not look inside", path, tostring(err))
        return nil
    end
    return opf, opf_path, extra
end

--- The answer, from what is known about a book:
---   own:   its own metadata, as KOReader's engine read it from the file
---          (identifiers, keywords)
---   shown: KOReader's copy with the reader's own edits (keywords,
---          description, title), which the broad rule and the words of
---          the riwayah read, as before
---   pm:    its package file's metadata (`packageMeta`), when it was read
--- @return { ours, by ("tag"|"marks"|nil), quran, variant (the id or nil),
---           riwayah, script ("uthmani"|"indopak"|nil when not known) }
function M.describe(own, shown, pm)
    own = type(own) == "table" and own or {}
    shown = type(shown) == "table" and shown or {}
    local id, v = M.variantOf(own.identifiers)
    if not id and type(pm) == "table" then id, v = M.variantOf(pm.identifiers) end
    local by
    if id then
        by = "tag"
    elseif M.oursByMarks(pm) then
        by = "marks"
    end
    local ours = by ~= nil
    return {
        ours = ours,
        by = by,
        quran = ours or M.mentionsQuran(shown.keywords, shown.description),
        variant = id,
        riwayah = v and v.riwayah or M.riwayahByWords(shown.description, shown.title),
        script = v and v.script or nil,
    }
end

--- The answer for the book open in a reader (KOReader's ReaderUI). The
--- identifiers come from the document itself: KOReader's own copy of the
--- metadata (`ui.doc_props`) leaves them out on both builds of 2026. The
--- package file is read only for a book with our subject line and no tag;
--- when it could not be read there, the answer says so (`unread`): such a
--- book is not known to be ours, and not known to be somebody else's.
function M.ofOpenBook(ui)
    local doc = type(ui) == "table" and ui.document or nil
    local shown = type(ui) == "table" and type(ui.doc_props) == "table" and ui.doc_props or {}
    local props = {}
    if type(doc) == "table" and type(doc.getProps) == "function" then
        local ok, p = pcall(doc.getProps, doc)
        if ok and type(p) == "table" then props = p end
    end
    local own = {
        identifiers = props.identifiers or shown.identifiers,
        keywords = props.keywords or shown.keywords,
    }
    local pm, asked
    if not M.variantOf(own.identifiers) and M.hasOurSubject(own.keywords) then
        asked = true
        if type(doc) == "table" and type(doc.file) == "string" then
            pm = M.packageMeta((M.readEpub(doc.file)))
        end
    end
    local book = M.describe(own, shown, pm)
    if asked and type(pm) ~= "table" then book.unread = true end
    return book
end

--- Is a Quran book of ours open? quran: a plugin instance (main.lua sets
--- its _is_quran_book when a book opens, from `ofOpenBook`: true for a
--- book of ours alone). What needs an open Quran book asks this.
function M.oursOpen(quran)
    return type(quran) == "table" and quran._is_quran_book == true
end

--- Is no Quran book of ours open: another book, or none (the file
--- browser)? The Explorer, the quick panel, Go to ayah and the home's card
--- have one shape for both, and open the reader's Quran book from there.
function M.noOursOpen(quran)
    return not M.oursOpen(quran)
end

return M
