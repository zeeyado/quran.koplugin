--[[--
quran_dict.lua: what the plugin knows of a dictionary's form. An entry of
the word dictionary: the place of its word, its root, the choice among
several entries by place. And a StarDict index: its records, the keys of a
dictionary that is keyed by ayah, the .ifo file beside it.

Every reader of a word entry's place and root goes through this file; no
other file of the plugin holds a pattern for them. Two readers of other
hidden comments stay where they are: the text mode of a popup drops every
comment of an entry (htmlToText in main.lua), and the readers of the ayahs
a tafsir entry covers read its range comment ("<!-- range:S:A1-A2 -->",
main.lua and quran_reader.lua). This file needs nothing of KOReader
(one function asks for KOReader's file library, and does without it), so
the harness and a plain LuaJIT load it as it is. A function takes it with
require("quran_dict") inside itself, never through a local of its file,
for the reason quran_settings.lua gives.

THE ENTRY OF A WORD

A written form of a word of the Quran text has one entry for each meaning
and grammar it has in the text, all under one headword. A word's entry
begins with hidden comments:

    <!-- ref:S:A:W,S:A:W --><!-- radicals:ROOT -->

1. The place comment: "ref:", then every place where the entry's word
   stands, each as surah:ayah:word (the word's number in its ayah), with
   commas between them and nothing else. It is the entry's first bytes.
   Only a word's entry has one: the entries of a lemma, of a root and of a
   grammar term have none. Whoever tells the kinds of entry apart goes by
   this comment. An entry has one place comment; the readers here read the
   first.

2. The root comment, directly after the place comment, in the entry of a
   word that has a root: the key "radicals" (a root's letters), a colon,
   then the root's letters with nothing between them, as the word data
   spell the root (a hamza radical as a plain alef). Its rules:
   - The key is "radicals". It is never a word that ends in "root": every
     plugin from before this comment finds the root by the letters "root:"
     and takes the text after the FIRST of them in the entry, so a comment
     that held those letters would be read as the root by all of them. Nor
     is it "ref" (a place) or "range" (the ayahs a tafsir entry covers).
   - The value is Arabic letters alone. So the comment holds no ">" (a
     reader that drops tags ends a tag at the first one), no "--", and no
     "-" before its end (the rules of an HTML comment).
   - It stands only where a place comment stands, and after it. A reader
     here reads it only in an entry that has a place comment.
   A reader here drops a dash or a direction mark (U+200E, U+200F, U+061C)
   between the letters, should a dictionary write them.

   A dictionary built before this comment has none. The root is then read
   from the entry's visible line: the label "root:", then the root as
   plain text with dashes between its letters. The entries of a lemma and
   of a root have that line alone. Nothing stands between "root:" and the
   root there (no tag), because the readers from before the comment take
   the plain text after the label. A dictionary in another language writes
   another label, and its roots come from the comment alone.

A STARDICT INDEX

The .idx file is a row of records: the headword, a zero byte, the entry's
offset and its size as two 32-bit numbers, the high byte first (the
dictionaries the plugin installs are written so; a 64-bit offset is not
read). A dictionary keyed by ayah (a tafsir, the occasions of revelation)
has the headword "<surah's name> <ayah>" for each ayah an entry covers, so
several headwords name one entry; "SSS:AAA" is an older form of the same,
and a surah's name alone is the key of an overview. The .ifo file beside
the index holds the dictionary's name (bookname), its entry count
(wordcount) and its description.
GPL-3.0.
]]

local M = {}

--- The key of the root comment (the rules: this file's head).
M.ROOT_KEY = "radicals"

-- ---------------------------------------------------------------------
-- An entry of the word dictionary
-- ---------------------------------------------------------------------

-- The places an entry names, as its place comment lists them
-- ("2:255:7,3:2:5"), or nil for an entry without one. The comment is
-- found wherever it stands: a notice may have been put before it.
local function placeList(def)
    if type(def) ~= "string" then return nil end
    return def:match("<!%-%- ref:([%d:,]+)")
end

-- Whether a list of places holds one that starts with `key` ("2:255:", a
-- word of that ayah) or, with whole, one that is `key` ("2:255:7").
local function listed(list, key, whole)
    return ("," .. list .. ","):find("," .. key .. (whole and "," or ""), 1, true) ~= nil
end

--- Whether an entry is a word's: it has a place comment.
function M.hasPlace(def)
    return type(def) == "string" and def:find("<!-- ref:", 1, true) ~= nil
end

--- Whether an entry names a place in that ayah.
function M.namesAyah(def, surah, ayah)
    local list = placeList(def)
    if not list then return false end
    return listed(list, tostring(surah) .. ":" .. tostring(ayah) .. ":")
end

--- Whether an entry names that word: surah, ayah, the word's number.
function M.namesWord(def, surah, ayah, word)
    local list = placeList(def)
    if not list then return false end
    return listed(list, tostring(surah) .. ":" .. tostring(ayah) .. ":" .. tostring(word), true)
end

-- A place as the number the word data key a word by.
local function wordId(s, a, w)
    return tonumber(s) * 1000000 + tonumber(a) * 1000 + tonumber(w)
end

--- The first place an entry names, as the word data key a word
-- (surah * 1e6 + ayah * 1e3 + word), or nil. An entry that stands for
-- several places lists them in the order of the text; the first is the
-- entry's own.
function M.wordId(def)
    local list = placeList(def)
    if not list then return nil end
    local s, a, w = list:match("(%d+):(%d+):(%d+)")
    if not s then return nil end
    return wordId(s, a, w)
end

--- The place an entry names in the ayah of the held word, as the word data
-- key a word; the first place it names when it names none there, or when
-- no ayah is known. (The first place of an entry for several can be
-- another ayah than the one held: the grammar shown for it would then be
-- another word's.)
function M.wordIdNear(def, surah, ayah)
    local list = placeList(def)
    if not list then return nil end
    local first
    for s, a, w in list:gmatch("(%d+):(%d+):(%d+)") do
        local id = wordId(s, a, w)
        first = first or id
        if surah and tonumber(s) == surah and tonumber(a) == ayah then
            return id
        end
    end
    return first
end

--- An entry's root, bare ("عذب": the letters, nothing between them, as the
-- root data spell a root), or nil. From the root comment when the entry
-- is a word's (it has a place comment) and has one; else from the visible
-- line of a dictionary built before the comment.
function M.root(def)
    if type(def) ~= "string" then return nil end
    local seg = placeList(def) and def:match("<!%-%- " .. M.ROOT_KEY .. ":([^%s>]+) %-%->")
    if seg then
        -- letters alone; a dash or a direction mark (U+200E, U+200F,
        -- U+061C) between them is dropped
        seg = seg:gsub("\226\128[\142\143]", ""):gsub("\216\156", ""):gsub("%-", "")
        if seg ~= "" and not seg:find("[%z\1-\127]") then return seg end
    end
    -- The visible line: "root: \u{200E}ع-ذ-ب", then the end of the line or
    -- " · " and more. This reading is the one every plugin from before the
    -- comment has: it stays as it is.
    seg = def:match("root:%s*([^<\n]+)")
    if not seg then return nil end
    seg = seg:gsub("\226\128\142", "")     -- the direction mark
    seg = seg:match("^%s*(%S+)")           -- the first word
    if not seg then return nil end
    seg = seg:gsub("%-", "")
    if seg == "" then return nil end
    return seg
end

--- Whether any result of a lookup is a word's entry (only those name
-- places: a lookup without one needs no place).
function M.anyPlace(results)
    for _i, result in ipairs(results) do
        if M.hasPlace(result.definition) then return true end
    end
    return false
end

--- The results of a word held in ayah surah:ayah of a Quran book: those
-- whose entries name a place in that ayah. All of them when none does, and
-- fewer than two stay as they are. Second value: how many name the ayah
-- (nil when there were fewer than two to choose from).
function M.keepAyah(results, surah, ayah)
    if type(results) ~= "table" or #results < 2 then return results end
    local kept = {}
    for _i, result in ipairs(results) do
        if M.namesAyah(result.definition, surah, ayah) then kept[#kept + 1] = result end
    end
    if #kept > 0 then return kept, #kept end
    return results, 0
end

--- The results of a lookup that keep one occurrence of a word (ref: its
-- surah, ayah and word number): those whose entries name that word, else
-- those that name its ayah, else all of them. Fewer than two stay as they
-- are.
function M.keepWord(results, ref)
    if type(results) ~= "table" or #results < 2 or type(ref) ~= "table" then
        return results
    end
    local same_word, same_ayah = {}, {}
    for _i, result in ipairs(results) do
        local def = result.definition
        if M.namesWord(def, ref.surah, ref.ayah, ref.word) then same_word[#same_word + 1] = result end
        if M.namesAyah(def, ref.surah, ref.ayah) then same_ayah[#same_ayah + 1] = result end
    end
    if #same_word > 0 then return same_word end
    if #same_ayah > 0 then return same_ayah end
    return results
end

-- ---------------------------------------------------------------------
-- A StarDict index
-- ---------------------------------------------------------------------

--- The records of a StarDict .idx file's content: an array of
-- { word, offset, size }.
function M.parseIdx(data)
    local entries = {}
    local pos, len = 1, #data
    while pos <= len do
        local z = data:find("\0", pos, true)
        if not z or z + 8 > len then break end
        local b1, b2, b3, b4, c1, c2, c3, c4 = data:byte(z + 1, z + 8)
        entries[#entries + 1] = {
            word = data:sub(pos, z - 1),
            offset = ((b1 * 256 + b2) * 256 + b3) * 256 + b4,
            size = ((c1 * 256 + c2) * 256 + c3) * 256 + c4,
        }
        pos = z + 9
    end
    return entries
end

--- What a key of a dictionary keyed by ayah names: surah, ayah; the ayah
-- nil for a surah's name alone (an overview); nothing for any other key.
-- Reads "Al-Baqarah 255", the older "002:255" and "Al-Baqarah".
-- surah_of: a surah's name as the keys write it -> its number.
function M.ayahKeyInfo(key, surah_of)
    local s3, a3 = key:match("^(%d%d%d):(%d%d%d)$")
    if s3 then return tonumber(s3), tonumber(a3) end
    local name, a = key:match("^(.-)%s+(%d+)$")
    if name and surah_of[name] then
        return surah_of[name], tonumber(a)
    end
    if surah_of[key] then return surah_of[key], nil end
end

--- The entries of a dictionary keyed by ayah, from its index's records:
-- keys of one surah that name one entry (the same offset and size: a
-- second spelling of a key, the key of each ayah a grouped entry covers)
-- make one item with the ayahs it covers. Returns
--   items    { { surah, a1, a2 }, ... } in the order of the mushaf (a1 and
--            a2 nil for a surah's name alone)
--   by_surah { [surah] = the count of its items }
-- key_info(key): surah, ayah of a key (M.ayahKeyInfo with the caller's
-- surah names).
function M.groupAyahKeys(entries, key_info)
    local groups, items, by_surah = {}, {}, {}
    for _i, e in ipairs(entries) do
        local s, a = key_info(e.word)
        if s then
            local gk = s .. ":" .. e.offset .. ":" .. e.size
            local g = groups[gk]
            if not g then
                g = { surah = s, a1 = a, a2 = a }
                groups[gk] = g
                items[#items + 1] = g
                by_surah[s] = (by_surah[s] or 0) + 1
            elseif a then
                if not g.a1 or a < g.a1 then g.a1 = a end
                if not g.a2 or a > g.a2 then g.a2 = a end
            end
        end
    end
    table.sort(items, function(x, y)
        if x.surah ~= y.surah then return x.surah < y.surah end
        return (x.a1 or 0) < (y.a1 or 0)
    end)
    return items, by_surah
end

--- The dictionaries under some folders: { [bookname] = the path of its
-- .idx file }. A dictionary's name stands only in its .ifo file, so each
-- one found (four folders deep at most) is read for it. Without KOReader's
-- file library: an empty table.
function M.idxPaths(dirs)
    local map = {}
    local lfs_ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not lfs_ok then return map end
    local function scan(dir, depth)
        if depth > 4 or lfs.attributes(dir, "mode") ~= "directory" then
            return
        end
        for entry in lfs.dir(dir) do
            if entry ~= "." and entry ~= ".." then
                local path = dir .. "/" .. entry
                if lfs.attributes(path, "mode") == "directory" then
                    scan(path, depth + 1)
                elseif entry:match("%.ifo$") then
                    local f = io.open(path, "r")
                    if f then
                        local content = f:read("*all")
                        f:close()
                        local name = content
                            and content:match("\nbookname=(.-)\r?\n")
                        if name then
                            map[name] = path:gsub("%.ifo$", ".idx")
                        end
                    end
                end
            end
        end
    end
    for _i, d in ipairs(dirs) do pcall(scan, d, 0) end
    return map
end

--- What the .ifo file beside an index says: { wordcount = n or nil,
-- description = text or nil }; an empty table when it cannot be read.
function M.ifoInfo(idx_path)
    local f = io.open((idx_path:gsub("%.idx$", ".ifo")), "r")
    if not f then return {} end
    local content = f:read("*all")
    f:close()
    if not content then return {} end
    return {
        wordcount = tonumber(content:match("\nwordcount=(%d+)")),
        description = content:match("\ndescription=(.-)\r?\n"),
    }
end

--- The content of an index file, or nil when it cannot be read or is empty.
function M.readIdx(idx_path)
    local f = io.open(idx_path, "rb")
    if not f then return nil end
    local data = f:read("*all")
    f:close()
    if not data or #data == 0 then return nil end
    return data
end

return M
