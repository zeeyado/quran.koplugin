--[[--
quran_page.lua: the page builder of the plugin's HTML windows (2026-12-11).

A window of the plugin draws its page with KOReader's HTML engine (MuPDF's
HTML layout, through ScrollHtmlWidget). This module writes that page. In: a
list of blocks (an ayah, a translation, a label, an entry of HTML the plugin
does not own, a table, a pair of ayahs, a Lane entry), the reader's layout
choice and the faces prepared in the font folder. Out: the body, the
stylesheet, the font folder and the words (the anchor of each Quran word,
to its place: surah, ayah and word).

The rules every page keeps (R1 to R11 of the window design, as the HTML
window experiment of 2026-12-09 corrected them). The helper harness holds a
case for each that fails when the rule is broken.
  R1  No <style> in the body: MuPDF reads a stylesheet only from the head,
      so the stylesheet goes to the widget's css field.
  R2  Every face from ONE folder of the plugin's own in KOReader's data
      folder (FOLDER), named there by its file name: MuPDF 1.28 loads a
      page's font only from the page's resource folder. Each face is copied
      in once, with its size in its name, written beside its place and
      renamed over it. Latin text too: a family name alone draws the
      engine's default serif. Only the faces a page uses are declared
      (MuPDF reads every file a page declares).
  R3  Quran text only in a valid pair: the King Fahd face with the text it
      was made for, and then without the tanween mapping. A face asked for
      (the open book's) is taken only when it is that pair's face: never
      the Hafs text in the IndoPak face. Quran text without its face is
      drawn in the face for Arabic prose, with the tanween mapping.
  R4  Every block carries dir and lang. Our own texts take the direction of
      their language; an entry we do not own, the majority of its words.
  R5  Runs of Arabic, Bengali and Devanagari inside prose sit in spans with
      their face. Bengali and Devanagari words come out of the engine in
      pieces with or without their face; `bengali = false` leaves Bengali
      in the window's font.
  R6  No dir on a span and no <bdi> (MuPDF ignores both): an LRM where a
      direction must be forced, as the word dictionary's entries do, and the
      held word with its direction marks taken off (cleanWord).
  R7  One block per paragraph; no <br> (MuPDF draws one as a line break and
      an empty line).
  R8  A style change only around whole words with their marks: a change
      inside a word breaks its joining.
  R9  Lists under dir="rtl" as paragraphs with a written marker (MuPDF draws
      no marker there); a right-to-left table with its cells written in
      reverse (columns run left to right whatever the direction);
      table-layout: fixed.
  R10 Each Quran word an anchor w:S:A:W styled by a class rule (a.w):
      MuPDF's own link style beats an element rule (a {}).
  R11 Sizes in em and percent; the base size is the window's.

Pure but for the font folder (fontsDir, resource, prepareFaces). Parts
follow KOAssistant (koassistant.koplugin, GPL-3.0, as this plugin is): the
direction of a block of foreign HTML, its lists and its tables
(koassistant/ui/bidi.lua), and the one font folder
(koassistant/ui/script_fonts.lua).
GPL-3.0.
]]

local M = {}

-- The folder of the faces, in KOReader's data folder
M.FOLDER = "quran_fonts"

local LRM = "\u{200E}"
M.LRM = LRM

-- The faces a page can use. `from`: "plugin" = the plugin's own fonts
-- folder, "koreader" = KOReader's fonts folder. A face whose file is not
-- there is not prepared, and a page then draws without it. Only King Fahd
-- Hafs V22 is bundled (unmodified, 297,700 bytes); the Warsh and IndoPak
-- faces are named for the pair rule (R3) and wait for their texts.
M.FACES = {
    sans = { family = "QP Sans", from = "koreader",
        regular = "noto/NotoSans-Regular.ttf", bold = "noto/NotoSans-Bold.ttf" },
    hafs_v22 = { family = "QP Hafs", class = "qh", from = "plugin",
        regular = "UthmanicHafs_V22.ttf" },
    warsh_v21 = { family = "QP Warsh", class = "qw", from = "plugin",
        regular = "uthmanic_warsh_v21.ttf" },
    indopak = { family = "QP IndoPak", class = "qi", from = "plugin",
        regular = "indopak-nastaleeq-v4.2.2-changed-1.ttf" },
    naskh = { family = "QP Naskh", class = "ar", from = "koreader",
        regular = "noto/NotoNaskhArabic-Regular.ttf", bold = "noto/NotoNaskhArabic-Bold.ttf" },
    bengali = { family = "QP Bengali", class = "bn", from = "koreader",
        regular = "noto/NotoSansBengaliUI-Regular.ttf", bold = "noto/NotoSansBengaliUI-Bold.ttf" },
    devanagari = { family = "QP Devanagari", class = "dv", from = "koreader",
        regular = "noto/NotoSansDevanagariUI-Regular.ttf", bold = "noto/NotoSansDevanagariUI-Bold.ttf" },
}
M.FACE_ORDER = { "sans", "hafs_v22", "warsh_v21", "indopak", "naskh", "bengali", "devanagari" }

-- The valid pairs (R3): a Quran text, named by its riwayah and script, and
-- the one face made for it
M.PAIRS = {
    { riwayah = "hafs", script = "uthmani", face = "hafs_v22" },
    { riwayah = "warsh", script = "uthmani", face = "warsh_v21" },
    { riwayah = "hafs", script = "indopak", face = "indopak" },
}

-- The scripts that get their face inside prose (R5), by code point ranges
M.SCRIPTS = {
    { face = "naskh", ranges = { { 0x0600, 0x06FF }, { 0x0750, 0x077F }, { 0x0870, 0x08FF },
        { 0xFB50, 0xFDFF }, { 0xFE70, 0xFEFF } } },
    { face = "bengali", ranges = { { 0x0980, 0x09FF } } },
    { face = "devanagari", ranges = { { 0x0900, 0x097F }, { 0xA8E0, 0xA8FF } } },
}

-- Languages written right to left (R4): the start of a language tag
M.RTL_LANGS = { ar = true, arc = true, ckb = true, dv = true, fa = true, he = true,
    iw = true, ks = true, prs = true, ps = true, sd = true, syr = true, ug = true,
    ur = true, yi = true }

-- ── Characters ─────────────────────────────────────────────────────────

-- The code point at byte i of a UTF-8 string and its length in bytes; a
-- byte that starts no valid sequence counts as one character (U+FFFD)
local function decode(s, i)
    local c = s:byte(i)
    if not c then return nil, 0 end
    if c < 0x80 then return c, 1 end
    if c >= 0xC2 and c < 0xE0 then
        local c2 = s:byte(i + 1)
        if c2 and c2 >= 0x80 and c2 < 0xC0 then return (c - 0xC0) * 64 + (c2 - 0x80), 2 end
    elseif c >= 0xE0 and c < 0xF0 then
        local c2, c3 = s:byte(i + 1, i + 2)
        if c2 and c3 and c2 >= 0x80 and c2 < 0xC0 and c3 >= 0x80 and c3 < 0xC0 then
            return (c - 0xE0) * 4096 + (c2 - 0x80) * 64 + (c3 - 0x80), 3
        end
    elseif c >= 0xF0 and c < 0xF5 then
        local c2, c3, c4 = s:byte(i + 1, i + 3)
        if c2 and c3 and c4 and c2 >= 0x80 and c2 < 0xC0 and c3 >= 0x80 and c3 < 0xC0
                and c4 >= 0x80 and c4 < 0xC0 then
            return (c - 0xF0) * 262144 + (c2 - 0x80) * 4096 + (c3 - 0x80) * 64 + (c4 - 0x80), 4
        end
    end
    return 0xFFFD, 1
end
M.decode = decode

local function inRanges(cp, ranges)
    for _i, r in ipairs(ranges) do
        if cp >= r[1] and cp <= r[2] then return true end
    end
    return false
end

-- An Arabic letter (not a mark, a digit or a sign): what makes a token of an
-- ayah a word with a number. The hizb sign (U+06DE) has none.
local function isArabicLetter(cp)
    return (cp >= 0x0620 and cp <= 0x064A) or (cp >= 0x066E and cp <= 0x06D3) or cp == 0x06D5
        or (cp >= 0x06EE and cp <= 0x06EF) or (cp >= 0x06FA and cp <= 0x06FC) or cp == 0x06FF
        or (cp >= 0x0750 and cp <= 0x077F) or (cp >= 0x08A0 and cp <= 0x08C9)
end

local function hasArabicLetter(s)
    local i = 1
    while i <= #s do
        local cp, n = decode(s, i)
        if isArabicLetter(cp) then return true end
        i = i + n
    end
    return false
end

-- A right-to-left letter: Hebrew and the Arabic blocks, their digits left out
local function isRtlLetter(cp)
    if cp >= 0x0660 and cp <= 0x0669 then return false end
    if cp >= 0x06F0 and cp <= 0x06F9 then return false end
    return (cp >= 0x0590 and cp <= 0x08FF) or (cp >= 0xFB1D and cp <= 0xFDFF)
        or (cp >= 0xFE70 and cp <= 0xFEFF)
end

-- A letter of a left-to-right script: Latin, Greek, Cyrillic, Indic, CJK
-- and the rest; not a digit, a sign, a mark or punctuation
local function isLtrLetter(cp)
    if (cp >= 0x41 and cp <= 0x5A) or (cp >= 0x61 and cp <= 0x7A) then return true end
    if cp < 0xC0 or cp == 0xD7 or cp == 0xF7 then return false end
    if cp >= 0x0300 and cp <= 0x036F then return false end
    if isRtlLetter(cp) or (cp >= 0x0590 and cp <= 0x08FF) then return false end
    if cp >= 0x2000 and cp <= 0x2BFF then return false end
    if cp >= 0x3000 and cp <= 0x303F then return false end
    if cp >= 0xFE00 and cp <= 0xFE6F then return false end
    if cp >= 0xFFF0 then return false end
    return true
end

local ESCAPES = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;" }
local function esc(s)
    return (tostring(s):gsub('[&<>"]', ESCAPES))
end
M.escape = esc

--- A held word without the direction marks the engine keeps inside it (R6):
-- LRM, RLM, the Arabic letter mark, the embeddings and isolates; and
-- without the spaces around it.
function M.cleanWord(word)
    if type(word) ~= "string" then return word end
    word = word:gsub("\226\128[\142\143\170-\174]", "")   -- U+200E, U+200F, U+202A-202E
        :gsub("\216\156", "")                              -- U+061C
        :gsub("\226\129[\166-\169]", "")                   -- U+2066-2069
    -- spaces and no-break spaces off both ends (a no-break space is two
    -- bytes: never cut one byte of another character)
    local before
    repeat
        before = word
        word = word:gsub("^%s+", ""):gsub("%s+$", "")
        if word:sub(1, 2) == "\194\160" then word = word:sub(3) end
        if word:sub(-2) == "\194\160" then word = word:sub(1, -3) end
    until word == before
    return word
end

-- ── The words of an ayah ───────────────────────────────────────────────

--- An ayah's text cut into its words and the spaces between them, kept as
-- they are (U+0020 and U+00A0 part words): { { text, sep = true|nil }, ... }
function M.splitKeep(text)
    local parts, cur, cur_sep = {}, {}, nil
    local i = 1
    local function flush()
        if #cur > 0 then parts[#parts + 1] = { text = table.concat(cur), sep = cur_sep } end
        cur = {}
    end
    while i <= #text do
        local cp, n = decode(text, i)
        local sep = (cp == 0x20 or cp == 0xA0) or nil
        if sep ~= cur_sep then
            flush()
            cur_sep = sep
        end
        cur[#cur + 1] = text:sub(i, i + n - 1)
        i = i + n
    end
    flush()
    return parts
end

--- The numbered words of an ayah: { { text, n }, ... }. A word is a token
-- that holds an Arabic letter, numbered from 1 as the word dictionary's
-- references count them; a token without one (the hizb sign) has no number.
function M.ayahWords(text)
    local out = {}
    for _i, p in ipairs(M.splitKeep(text or "")) do
        if not p.sep and hasArabicLetter(p.text) then
            out[#out + 1] = { text = p.text, n = #out + 1 }
        end
    end
    return out
end

-- ── Faces ──────────────────────────────────────────────────────────────

--- The face made for a Quran text (R3), nil when there is none
function M.pairFace(riwayah, script)
    script = script or "uthmani"
    for _i, p in ipairs(M.PAIRS) do
        if p.riwayah == riwayah and p.script == script then return p.face end
    end
    return nil
end

--- The face an ayah block is drawn in: its text's pair face when that face
-- is prepared, else nil (the face for Arabic prose, with the tanween
-- mapping). A face the block asks for (block.face: the open book's) never
-- takes the place of the pair's face: a Hafs text in an IndoPak book is
-- drawn in King Fahd Hafs, never in the IndoPak face.
function M.quranFace(block, faces)
    local pair = M.pairFace(block.riwayah or "hafs", block.script)
    if not pair or not (faces and faces[pair]) then return nil end
    return pair
end

-- ── Direction (R4) ─────────────────────────────────────────────────────

--- A token's direction by its letters: "rtl" when it holds a right-to-left
-- letter, "ltr" a letter of another script, nil for digits, signs and
-- punctuation alone
local function tokenDir(token)
    local ltr = false
    local i = 1
    while i <= #token do
        local cp, n = decode(token, i)
        if isRtlLetter(cp) then return "rtl" end
        if not ltr and isLtrLetter(cp) then ltr = true end
        i = i + n
    end
    return ltr and "ltr" or nil
end

--- The direction of a block of plain text (after KOAssistant's
-- bidi.blockDirection): a block whose first strong word has the main
-- direction keeps it; any other takes the majority of its words, the first
-- strong word breaking a tie.
function M.blockDir(text, main)
    local rtl, ltr, first = 0, 0, nil
    for token in tostring(text or ""):gmatch("[^%s]+") do
        local d = tokenDir(token)
        if d then
            first = first or d
            if d == "rtl" then rtl = rtl + 1 else ltr = ltr + 1 end
        end
    end
    if first and first == main then return main end
    if rtl > ltr then return "rtl" elseif ltr > rtl then return "ltr" end
    return first or main or "ltr"
end

--- The direction of one of our own texts: from its language; a language
-- not on the list, or none, by the majority of its words
function M.langDir(lang, text)
    local base = type(lang) == "string" and lang:lower():match("^%a+") or nil
    if base and M.RTL_LANGS[base] then return "rtl" end
    if text and M.blockDir(text, nil) == "rtl" then return "rtl" end
    return "ltr"
end

-- ── Script runs (R5, R6) ───────────────────────────────────────────────

-- What may stand inside a run of a script without ending it: spaces, ASCII
-- punctuation, the general punctuation block (ZWNJ, ZWJ, the marks)
local function isNeutral(cp)
    if cp == 0x20 or cp == 0xA0 or cp == 0x09 then return true end
    if (cp >= 0x21 and cp <= 0x2F) or (cp >= 0x3A and cp <= 0x40) or (cp >= 0x5B and cp <= 0x60)
            or (cp >= 0x7B and cp <= 0x7E) then
        return true
    end
    return cp >= 0x2000 and cp <= 0x206F
end

local function isDigit(cp) return cp >= 0x30 and cp <= 0x39 end

--- Plain text as HTML, every run of Arabic, Bengali or Devanagari in a span
-- with its face's class (R5): a run goes on over spaces and punctuation to
-- the next letter of the same script. ctx.faces: the prepared faces (a face
-- not prepared gets no span); ctx.bengali = false: no face for Bengali;
-- ctx.used: the faces used are noted there (ctx.bold: in bold). An Arabic
-- run that European digits follow gets an LRM after it, so the digits keep
-- their place in a left-to-right line (R6).
function M.markRuns(text, ctx)
    text = tostring(text or "")
    ctx = ctx or {}
    local chars = {}
    local i = 1
    while i <= #text do
        local cp, n = decode(text, i)
        local kind
        if isNeutral(cp) then
            kind = "n"
        else
            kind = "o"
            for _j, s in ipairs(M.SCRIPTS) do
                if inRanges(cp, s.ranges) then
                    kind = s.face
                    break
                end
            end
            if kind == "bengali" and ctx.bengali == false then kind = "o" end
            if kind ~= "o" and not (ctx.faces and ctx.faces[kind]) then kind = "o" end
        end
        chars[#chars + 1] = { s = text:sub(i, i + n - 1), k = kind, cp = cp }
        i = i + n
    end
    local out, open = {}, nil
    local function close()
        if open then
            out[#out + 1] = "</span>"
            open = nil
        end
    end
    for idx, ch in ipairs(chars) do
        if ch.k == "n" then
            if open then
                -- the run goes on only when its script comes next
                local nxt
                for j = idx + 1, #chars do
                    if chars[j].k ~= "n" then
                        nxt = chars[j].k
                        break
                    end
                end
                if nxt ~= open then close() end
            end
            out[#out + 1] = esc(ch.s)
        elseif ch.k == "o" then
            if open == "naskh" and isDigit(ch.cp) then
                close()
                out[#out + 1] = LRM
            end
            close()
            out[#out + 1] = esc(ch.s)
        else
            if open ~= ch.k then
                close()
                open = ch.k
                out[#out + 1] = '<span class="' .. M.FACES[ch.k].class .. '">'
                if ctx.used then
                    ctx.used[ch.k] = ctx.used[ch.k] or {}
                    ctx.used[ch.k][ctx.bold and "bold" or "regular"] = true
                end
            end
            out[#out + 1] = esc(ch.s)
        end
    end
    close()
    -- an LRM between an Arabic run and the digits after it, past spaces
    local html = table.concat(out)
    html = html:gsub("(</span>)([ \194\160]*)(%d)", "%1" .. LRM .. "%2%3")
    return html
end

-- ── HTML the plugin does not own ───────────────────────────────────────

-- Elements dropped with all they hold (R1: a stylesheet in the body)
local DROP = { style = true, script = true, head = true, title = true, noscript = true,
    template = true, object = true, iframe = true, svg = true, math = true, button = true,
    select = true, textarea = true }
-- Elements with no content; only <br> and <hr> are kept
local VOID = { br = true, hr = true, img = true, meta = true, link = true, input = true,
    wbr = true, col = true, area = true, base = true, source = true, param = true,
    track = true, embed = true }
-- Wrappers taken away, their content kept (a foreign link is one: R10)
local UNWRAP = { html = true, body = true, span = true, font = true, a = true, center = true,
    big = true, label = true, nobr = true, colgroup = true, thead = true, tbody = true,
    tfoot = true }
-- Block elements, some under another name
local RENAME = { section = "div", article = "div", header = "div", footer = "div",
    aside = "div", nav = "div", figure = "div", address = "div", main = "div", dl = "div",
    dt = "p", dd = "p", figcaption = "p", caption = "p", strong = "b", em = "i" }
local BLOCK = { p = true, div = true, h1 = true, h2 = true, h3 = true, h4 = true, h5 = true,
    h6 = true, ul = true, ol = true, li = true, table = true, tr = true, td = true, th = true,
    blockquote = true, pre = true, hr = true }
local INLINE = { b = true, i = true, u = true, s = true, sub = true, sup = true, small = true,
    code = true, q = true, cite = true, abbr = true, mark = true, del = true, ins = true,
    br = true }
local BOLD = { b = true, th = true, h1 = true, h2 = true, h3 = true, h4 = true, h5 = true, h6 = true }

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = "\194\160",
    lrm = "\226\128\142", rlm = "\226\128\143", zwnj = "\226\128\140", zwj = "\226\128\141",
    mdash = "\226\128\148", ndash = "\226\128\147", hellip = "\226\128\166",
    laquo = "\194\171", raquo = "\194\187", lsquo = "\226\128\152", rsquo = "\226\128\153",
    ldquo = "\226\128\156", rdquo = "\226\128\157", middot = "\194\183", bull = "\226\128\162",
    deg = "\194\176", copy = "\194\169", shy = "" }

local function utf8char(c)
    if c < 0 or c > 0x10FFFF or (c >= 0xD800 and c <= 0xDFFF) then c = 0xFFFD end
    if c < 0x80 then return string.char(c) end
    if c < 0x800 then return string.char(0xC0 + math.floor(c / 0x40), 0x80 + c % 0x40) end
    if c < 0x10000 then
        return string.char(0xE0 + math.floor(c / 0x1000), 0x80 + math.floor(c / 0x40) % 0x40,
            0x80 + c % 0x40)
    end
    return string.char(0xF0 + math.floor(c / 0x40000), 0x80 + math.floor(c / 0x1000) % 0x40,
        0x80 + math.floor(c / 0x40) % 0x40, 0x80 + c % 0x40)
end

local function decodeEntities(s)
    return (s:gsub("&(#?[xX]?)(%w+);", function(kind, name)
        if kind == "#" then
            local n = tonumber(name)
            return n and utf8char(n) or nil
        elseif kind == "#x" or kind == "#X" then
            local n = tonumber(name, 16)
            return n and utf8char(n) or nil
        end
        return ENTITIES[name:lower()]
    end))
end

-- The tags and the text of a piece of HTML, in order. Comments are dropped;
-- a quoted attribute may hold ">".
local function tokenize(html)
    local out, pos, len = {}, 1, #html
    while pos <= len do
        local lt = html:find("<", pos, true)
        if not lt then
            out[#out + 1] = { text = html:sub(pos) }
            break
        end
        if lt > pos then out[#out + 1] = { text = html:sub(pos, lt - 1) } end
        if html:sub(lt, lt + 3) == "<!--" then
            local e = html:find("-->", lt + 4, true)
            pos = e and e + 3 or len + 1
        else
            local j, quote = lt + 1, nil
            while j <= len do
                local c = html:sub(j, j)
                if quote then
                    if c == quote then quote = nil end
                elseif c == '"' or c == "'" then
                    quote = c
                elseif c == ">" then
                    break
                end
                j = j + 1
            end
            local inner = html:sub(lt + 1, j - 1)
            local closing, name = inner:match("^(/?)%s*([%a][%w]*)")
            if name then
                out[#out + 1] = { tag = name:lower(), close = closing == "/",
                    self_close = inner:match("/%s*$") ~= nil, attrs = inner }
            end
            pos = j + 1
        end
    end
    return out
end

-- The attributes kept on a foreign element: a cell's spans alone
local function keptAttrs(tag, raw)
    if tag ~= "td" and tag ~= "th" then return "" end
    local out = {}
    for _i, key in ipairs({ "colspan", "rowspan" }) do
        local v = raw:match(key .. '%s*=%s*"?(%d+)')
        if v then out[#out + 1] = " " .. key .. '="' .. v .. '"' end
    end
    return table.concat(out)
end

-- A tree of the HTML, forgiving: an unclosed element ends where its parent
-- does, a block closes an open paragraph, an item the item before it, a cell
-- and a row theirs
local function parseHtml(html)
    local root = { tag = "#root", kids = {} }
    local stack = { root }
    local dropping, drop_depth = nil, 0
    local function nearest(names, stop)
        for i = #stack, 2, -1 do
            local t = stack[i].tag
            if names[t] then return i end
            if stop and stop[t] then return nil end
        end
        return nil
    end
    local function closeFrom(i)
        for j = #stack, i, -1 do stack[j] = nil end
    end
    for _i, tok in ipairs(tokenize(html)) do
        if dropping then
            if tok.tag == dropping then
                drop_depth = drop_depth + (tok.close and -1 or (tok.self_close and 0 or 1))
                if drop_depth <= 0 then dropping = nil end
            end
        elseif tok.text then
            local top = stack[#stack]
            top.kids[#top.kids + 1] = { text = decodeEntities(tok.text) }
        else
            local tag = RENAME[tok.tag] or tok.tag
            if DROP[tok.tag] then
                if not tok.close and not tok.self_close then
                    dropping, drop_depth = tok.tag, 1
                end
            elseif UNWRAP[tag] or not (BLOCK[tag] or INLINE[tag]) then -- luacheck: ignore 542
                -- the wrapper goes, its content stays (an element this
                -- builder does not know, too)
            elseif tok.close then
                local i = nearest({ [tag] = true },
                    (tag == "td" or tag == "th" or tag == "tr") and { table = true } or nil)
                if i then closeFrom(i) end
            else
                if tag == "li" then
                    local i = nearest({ li = true }, { ul = true, ol = true })
                    if i then closeFrom(i) end
                elseif tag == "td" or tag == "th" then
                    local i = nearest({ td = true, th = true }, { tr = true, table = true })
                    if i then closeFrom(i) end
                elseif tag == "tr" then
                    local i = nearest({ tr = true }, { table = true })
                    if i then closeFrom(i) end
                end
                if BLOCK[tag] then
                    local i = nearest({ p = true }, { div = true, li = true, td = true, th = true,
                        blockquote = true, table = true })
                    if i then closeFrom(i) end
                end
                local el = { tag = tag, attrs = keptAttrs(tag, tok.attrs), kids = {} }
                local top = stack[#stack]
                top.kids[#top.kids + 1] = el
                if not VOID[tag] and not tok.self_close then stack[#stack + 1] = el end
            end
        end
    end
    return root
end

local function isInline(node)
    return node.text ~= nil or INLINE[node.tag] == true
end

-- The plain text of a node
local function nodeText(node, out)
    out = out or {}
    if node.text then
        out[#out + 1] = node.text
    else
        for _i, k in ipairs(node.kids or {}) do nodeText(k, out) end
        if BLOCK[node.tag] or node.tag == "br" then out[#out + 1] = " " end
    end
    return out
end
local function textOf(node) return table.concat(nodeText(node)) end

-- Inline content cut at its <br>s into lines (R7): an inline element that
-- holds a <br> is cut in two, each half keeping the element
local function splitLines(kids)
    local lines = { {} }
    for _i, k in ipairs(kids) do
        if k.tag == "br" then
            lines[#lines + 1] = {}
        elseif k.text or not k.kids then
            local cur = lines[#lines]
            cur[#cur + 1] = k
        else
            local inner = splitLines(k.kids)
            for j, part in ipairs(inner) do
                if j > 1 then lines[#lines + 1] = {} end
                if #part > 0 then
                    local cur = lines[#lines]
                    cur[#cur + 1] = { tag = k.tag, attrs = k.attrs, kids = part }
                end
            end
        end
    end
    return lines
end

local function hasText(nodes)
    for _i, k in ipairs(nodes) do
        if k.text then
            if k.text:find("[^%s]") then return true end
        elseif k.kids and hasText(k.kids) then
            return true
        end
    end
    return false
end

-- Inline content as HTML: text with its script runs, inline elements kept
-- without their attributes
local function inlineHtml(nodes, ctx)
    local out = {}
    for _i, k in ipairs(nodes) do
        if k.text then
            out[#out + 1] = M.markRuns(k.text, ctx)
        elseif k.tag ~= "br" then
            local was_bold = ctx.bold
            if BOLD[k.tag] then ctx.bold = true end
            if ctx.bold then ctx.bold_text = true end
            out[#out + 1] = "<" .. k.tag .. ">" .. inlineHtml(k.kids or {}, ctx) .. "</" .. k.tag .. ">"
            ctx.bold = was_bold
        end
    end
    return table.concat(out)
end

local function dirAttrs(dir, lang)
    return ' dir="' .. dir .. '" lang="' .. esc(lang) .. '"'
end

-- The direction of a block of the entry: forced by the reader's layout
-- choice, else by its own words against the entry's main direction
local function foreignDir(text, ctx)
    if ctx.force then return ctx.force end
    return M.blockDir(text, ctx.main)
end

local serializeBlocks

-- A block whose content is inline: one block, or one line block for each
-- line when it held <br>s (R7)
local function leafBlock(tag, attrs, kids, ctx, out, marker)
    local lines = splitLines(kids)
    local kept = {}
    for _i, line in ipairs(lines) do
        if hasText(line) then kept[#kept + 1] = line end
    end
    if #kept == 0 then return end
    local was_bold = ctx.bold
    if BOLD[tag] then ctx.bold = true end
    if ctx.bold then ctx.bold_text = true end
    if #kept == 1 or tag == "p" or tag == "div" then
        -- a paragraph's lines are paragraphs of their own
        for j, line in ipairs(kept) do
            local dir = foreignDir(textOf({ kids = line }), ctx)
            out[#out + 1] = "<" .. tag .. (attrs or "") .. dirAttrs(dir, ctx.lang) .. ">"
                .. ((j == 1 and marker) or "") .. inlineHtml(line, ctx) .. "</" .. tag .. ">"
        end
    else
        out[#out + 1] = "<" .. tag .. (attrs or "") .. dirAttrs(foreignDir(textOf({ kids = kids }), ctx), ctx.lang) .. ">"
        for j, line in ipairs(kept) do
            out[#out + 1] = '<div class="line"' .. dirAttrs(foreignDir(textOf({ kids = line }), ctx), ctx.lang) .. ">"
                .. ((j == 1 and marker) or "") .. inlineHtml(line, ctx) .. "</div>"
        end
        out[#out + 1] = "</" .. tag .. ">"
    end
    ctx.bold = was_bold
end

-- A list (R9): kept as a list when no item is right to left; else every
-- item a paragraph with a written marker, in its own direction
local function listBlock(node, ctx, out)
    local items, any_rtl = {}, false
    for _i, k in ipairs(node.kids) do
        if k.tag == "li" then
            items[#items + 1] = k
            if foreignDir(textOf(k), ctx) == "rtl" then any_rtl = true end
        end
    end
    if #items == 0 then return end
    if not any_rtl then
        out[#out + 1] = "<" .. node.tag .. dirAttrs("ltr", ctx.lang) .. ">"
        for _i, li in ipairs(items) do serializeBlocks({ li }, ctx, out) end
        out[#out + 1] = "</" .. node.tag .. ">"
        return
    end
    for n, li in ipairs(items) do
        local marker = (node.tag == "ol" and (n .. ". ") or "\226\128\162 ")
        local inline, rest = {}, {}
        for _i, k in ipairs(li.kids) do
            if #rest == 0 and isInline(k) then inline[#inline + 1] = k else rest[#rest + 1] = k end
        end
        leafBlock("p", ' class="item"', inline, ctx, out, marker)
        serializeBlocks(rest, ctx, out)
    end
end

-- A table (R9): a right-to-left table's rows written in reverse, a short row
-- filled up first so its cells keep their columns; each cell in the
-- direction of its own words
local function tableBlock(node, ctx, out)
    local rows = {}
    local function collect(n)
        for _i, k in ipairs(n.kids or {}) do
            if k.tag == "tr" then rows[#rows + 1] = k
            elseif k.kids and not (k.tag == "td" or k.tag == "th") then collect(k) end
        end
    end
    collect(node)
    if #rows == 0 then return end
    local table_dir = foreignDir(textOf(node), ctx)
    local columns = 0
    for _i, r in ipairs(rows) do
        local n = 0
        for _j, c in ipairs(r.kids) do
            if c.tag == "td" or c.tag == "th" then n = n + (tonumber(c.attrs:match('colspan="(%d+)"')) or 1) end
        end
        if n > columns then columns = n end
    end
    out[#out + 1] = "<table" .. dirAttrs(table_dir, ctx.lang) .. ">"
    for _i, r in ipairs(rows) do
        local cells, width = {}, 0
        for _j, c in ipairs(r.kids) do
            if c.tag == "td" or c.tag == "th" then
                local cell = {}
                local was_bold = ctx.bold
                if c.tag == "th" then
                    ctx.bold = true
                    ctx.bold_text = true
                end
                local inline_only = true
                for _k, kk in ipairs(c.kids) do
                    if not isInline(kk) then inline_only = false end
                end
                local content
                if inline_only then
                    local lines = splitLines(c.kids)
                    if #lines > 1 then
                        local parts = {}
                        for _k, line in ipairs(lines) do
                            parts[#parts + 1] = '<div class="line"' .. dirAttrs(foreignDir(textOf({ kids = line }), ctx), ctx.lang)
                                .. ">" .. inlineHtml(line, ctx) .. "</div>"
                        end
                        content = table.concat(parts)
                    else
                        content = inlineHtml(c.kids, ctx)
                    end
                else
                    serializeBlocks(c.kids, ctx, cell)
                    content = table.concat(cell)
                end
                ctx.bold = was_bold
                cells[#cells + 1] = "<" .. c.tag .. c.attrs .. dirAttrs(foreignDir(textOf(c), ctx), ctx.lang) .. ">"
                    .. content .. "</" .. c.tag .. ">"
                width = width + (tonumber(c.attrs:match('colspan="(%d+)"')) or 1)
            end
        end
        if table_dir == "rtl" then
            for _n = width + 1, columns do cells[#cells + 1] = "<td></td>" end
            local n = #cells
            for k = 1, math.floor(n / 2) do cells[k], cells[n + 1 - k] = cells[n + 1 - k], cells[k] end
        end
        out[#out + 1] = "<tr>" .. table.concat(cells) .. "</tr>"
    end
    out[#out + 1] = "</table>"
end

-- A list of nodes as blocks: inline runs between blocks become paragraphs
serializeBlocks = function(kids, ctx, out)
    local pending = {}
    local function flush()
        if #pending > 0 then
            leafBlock("p", nil, pending, ctx, out)
            pending = {}
        end
    end
    for _i, k in ipairs(kids) do
        if isInline(k) then
            pending[#pending + 1] = k
        else
            flush()
            local tag = k.tag
            if tag == "ul" or tag == "ol" then
                listBlock(k, ctx, out)
            elseif tag == "table" then
                tableBlock(k, ctx, out)
            elseif tag == "hr" then
                out[#out + 1] = "<hr/>"
            elseif tag == "tr" or tag == "td" or tag == "th" then
                -- a row or cell outside a table: its content as blocks
                serializeBlocks(k.kids or {}, ctx, out)
            else
                local all_inline = true
                for _j, kk in ipairs(k.kids or {}) do
                    if not isInline(kk) then all_inline = false end
                end
                if all_inline then
                    leafBlock(tag, nil, k.kids or {}, ctx, out)
                elseif tag == "li" then
                    out[#out + 1] = "<li" .. dirAttrs(foreignDir(textOf(k), ctx), ctx.lang) .. ">"
                    serializeBlocks(k.kids, ctx, out)
                    out[#out + 1] = "</li>"
                else
                    -- a container: what it holds, each block in its own direction
                    serializeBlocks(k.kids or {}, ctx, out)
                end
            end
        end
    end
    flush()
end

--- An entry of HTML the plugin does not own, as blocks that keep the rules
-- (R1, R4, R5, R7, R9, R10): no stylesheet, script or foreign attribute
-- comes through; every block gets its direction and the entry's language.
-- The entry's main direction comes from its language, else from the
-- majority of its words. Returns the HTML and that direction.
function M.foreignHtml(html, lang, ctx)
    local tree = parseHtml(tostring(html or ""))
    local inner = {
        faces = ctx.faces, used = ctx.used, bengali = ctx.bengali, force = ctx.force,
        bold_text = ctx.bold_text,
        lang = lang or "und",
        main = (lang and M.RTL_LANGS[(lang:lower():match("^%a+") or "")]) and "rtl"
            or M.blockDir(textOf(tree), nil),
    }
    local out = {}
    serializeBlocks(tree.kids, inner, out)
    ctx.bold_text = inner.bold_text
    return table.concat(out), inner.force or inner.main
end

-- ── Blocks ─────────────────────────────────────────────────────────────

local function toArabicIndic(n)
    return (tostring(n):gsub("%d", function(d) return utf8char(0x0660 + tonumber(d)) end))
end

-- An ayah block: its words as anchors w:S:A:W (R10) in its pair's face (R3),
-- a marked word in bold around the whole anchor (R8), its number at its end
local function ayahBlock(b, ctx, out, words)
    local face = M.quranFace(b, ctx.faces)
    local text = b.text or ""
    local class
    if face then
        class = M.FACES[face].class
    else
        -- no face made for this text: the face for Arabic prose, with the
        -- tanween mapping (R3)
        if ctx.display_arabic then text = ctx.display_arabic(text) end
        face = (ctx.faces and ctx.faces.naskh) and "naskh" or nil
        class = face and M.FACES.naskh.class or nil
    end
    if face then
        ctx.used[face] = ctx.used[face] or {}
        ctx.used[face].regular = true
    end
    local s, a = tonumber(b.surah), tonumber(b.ayah)
    local links = ctx.links ~= false and s and a
    local parts, n = {}, 0
    for _i, p in ipairs(M.splitKeep(text)) do
        if p.sep then
            parts[#parts + 1] = p.text
        elseif hasArabicLetter(p.text) then
            n = n + 1
            local word = esc(p.text)
            if links then
                local href = string.format("w:%d:%d:%d", s, a, n)
                words[href] = { surah = s, ayah = a, word = n, text = p.text }
                word = '<a class="w" href="' .. href .. '">' .. word .. "</a>"
            end
            if b.marks and b.marks[n] then
                word = "<b>" .. word .. "</b>"
                if face then ctx.used[face].bold = true end
            end
            parts[#parts + 1] = word
        else
            parts[#parts + 1] = esc(p.text)
        end
    end
    if b.number ~= false and a then
        local num = toArabicIndic(a)
        if links then
            num = '<a class="n" href="' .. string.format("n:%d:%d", s, a) .. '">' .. num .. "</a>"
        end
        parts[#parts + 1] = "\194\160" .. num
    end
    out[#out + 1] = '<p class="ayah' .. (class and (" " .. class) or "") .. '"'
        .. dirAttrs("rtl", "ar") .. ">" .. table.concat(parts) .. "</p>"
end

-- Paragraphs of one of our own texts: one block for each line (R7), each in
-- the direction of the text's language (R4) or the one the reader forced
local function proseBlocks(text, lang, cls, ctx, out, bold)
    lang = lang or "und"
    local dir = ctx.force or M.langDir(lang, text)
    local was_bold = ctx.bold
    ctx.bold = bold or false
    if bold then ctx.bold_text = true end
    for line in (tostring(text or "") .. "\n"):gmatch("([^\n]*)\n") do
        if line:find("[^%s]") then
            out[#out + 1] = "<p" .. (cls and (' class="' .. cls .. '"') or "") .. dirAttrs(dir, lang) .. ">"
                .. M.markRuns(line, ctx) .. "</p>"
        end
    end
    ctx.bold = was_bold
end

local KINDS = {}

function KINDS.ayah(b, ctx, out, words)
    ayahBlock(b, ctx, out, words)
end

function KINDS.translation(b, ctx, out)
    if b.name and b.name ~= "" then
        proseBlocks(b.name, ctx.lang, "label", ctx, out, true)
    end
    proseBlocks(b.text, b.lang, "trans", ctx, out)
end

function KINDS.label(b, ctx, out)
    proseBlocks(b.text, b.lang or ctx.lang, b.class or "label", ctx, out, (b.class or "label") == "label")
end

function KINDS.html(b, ctx, out)
    local html, dir = M.foreignHtml(b.html, b.lang, ctx)
    out[#out + 1] = '<div class="entry"' .. dirAttrs(dir, b.lang or "und") .. ">" .. html .. "</div>"
end

function KINDS.table(b, ctx, out)
    local rows = {}
    for i, row in ipairs(b.rows or {}) do
        local cells = {}
        local tag = (b.head and i == 1) and "th" or "td"
        for _j, cell in ipairs(row) do cells[#cells + 1] = "<" .. tag .. ">" .. esc(cell) .. "</" .. tag .. ">" end
        rows[#rows + 1] = "<tr>" .. table.concat(cells) .. "</tr>"
    end
    KINDS.html({ html = "<table>" .. table.concat(rows) .. "</table>", lang = b.lang }, ctx, out)
end

function KINDS.pair(b, ctx, out, words)
    for _i, side in ipairs({ b.a, b.b }) do
        if side then
            if side.label then proseBlocks(side.label, ctx.lang, "label", ctx, out, true) end
            ayahBlock(side, ctx, out, words)
        end
    end
end

function KINDS.lane(b, ctx, out)
    if b.headword and b.headword ~= "" then
        proseBlocks(b.headword, "ar", "label", ctx, out, true)
    end
    proseBlocks(b.text, b.lang or "en", "lane", ctx, out)
end

-- ── The stylesheet (R1, R2, R10, R11) ──────────────────────────────────

local function fontRules(key, faces, used, rules)
    local face, files = M.FACES[key], faces[key]
    rules[#rules + 1] = string.format("@font-face { font-family: '%s'; src: url('%s'); }",
        face.family, files.regular)
    if used.bold then
        -- MuPDF makes no bold of its own from a face of the folder: the bold
        -- file, or the regular one again so that MuPDF thickens it
        rules[#rules + 1] = string.format("@font-face { font-family: '%s'; font-weight: bold; src: url('%s'); }",
            face.family, files.bold or files.regular)
    end
    if face.class then
        rules[#rules + 1] = string.format(".%s { font-family: '%s'; }", face.class, face.family)
    end
end

local function stylesheet(ctx)
    -- One alignment for every block, the Quran text too: the reader's
    -- layout choice. MuPDF turns left and right round in a block marked
    -- right to left (html-layout.c, 1.27 and 1.28), so "left" puts each
    -- block on its own side, the Arabic to the right and the Latin to the
    -- left; "justify" justifies both, a block's last line on its own side.
    local align = ctx.layout == "justify" and "justify" or "left"
    local rules = {
        "@page { margin: 0; }",
        "body { margin: 0; line-height: 1.35;"
            .. ((ctx.faces and ctx.faces.sans) and " font-family: 'QP Sans';" or "") .. " }",
        "p, li, h1, h2, h3, h4, h5, h6, div.line { margin: 0 0 0.45em 0; text-align: " .. align .. "; }",
        "p.label { font-weight: bold; font-size: 0.9em; margin: 0.9em 0 0.2em 0; }",
        "p.meta { font-size: 0.85em; margin: 0 0 0.6em 0; }",
        -- the books' line height for the Quran text (1.7)
        "p.ayah { font-size: 1.6em; line-height: 1.7; margin: 0.2em 0 0.5em 0; }",
        "a.w, a.n { color: #000000; text-decoration: none; }",
        "table { table-layout: fixed; width: 100%; border-collapse: collapse; margin: 0.4em 0; }",
        "td, th { padding: 0.1em 0.3em; vertical-align: top; }",
        "hr { margin: 0.6em 0; }",
    }
    if ctx.faces and ctx.faces.sans then
        ctx.used.sans = ctx.used.sans or {}
        ctx.used.sans.regular = true
        ctx.used.sans.bold = ctx.bold_text or nil
    end
    for _i, key in ipairs(M.FACE_ORDER) do
        if ctx.used[key] and ctx.faces and ctx.faces[key] then
            fontRules(key, ctx.faces, ctx.used[key], rules)
        end
    end
    return table.concat(rules, "\n")
end

--- Write a page.
-- blocks: { { kind = "ayah"|"translation"|"label"|"html"|"table"|"pair"|"lane", ... }, ... }
--   ayah: riwayah, script, surah, ayah, text, face (the face asked for),
--         marks ({ [word number] = true }), number (false: no number)
--   translation: name, lang, text        label: text, class, lang
--   html: html, lang                     table: rows, head, lang
--   pair: a, b (ayah blocks with marks and a label each)
--   lane: headword, text, lang
-- opts:
--   faces   { [face key] = { regular = file name, bold = file name|nil } }:
--           the faces prepared in the folder (prepareFaces)
--   folder  that folder, handed back for the widget's resource directory
--   layout  "auto" | "rtl" | "ltr" | "justify": the reader's layout choice
--   lang    the language of the interface (labels)
--   links   false: no anchors on the Quran words
--   bengali false: no face for Bengali (R5)
--   display_arabic  the tanween mapping, for Quran text without its face
--   size    the base text size in pixels, handed back for the widget (R11)
-- Returns { body, css, folder, words, size, used }: words maps each anchor
-- (w:S:A:W) to { surah, ayah, word, text }.
function M.build(blocks, opts)
    opts = opts or {}
    local ctx = {
        faces = opts.faces or {},
        used = {},
        bengali = opts.bengali,
        links = opts.links,
        lang = opts.lang or "en",
        layout = opts.layout or "auto",
        force = (opts.layout == "rtl" or opts.layout == "ltr") and opts.layout or nil,
        display_arabic = opts.display_arabic,
    }
    local out, words = {}, {}
    for _i, b in ipairs(blocks or {}) do
        local fn = KINDS[b.kind]
        if fn then fn(b, ctx, out, words) end
    end
    return {
        body = table.concat(out, "\n"),
        css = stylesheet(ctx),
        folder = opts.folder,
        words = words,
        size = opts.size,
        used = ctx.used,
    }
end

-- ── The font folder (R2): not pure ─────────────────────────────────────

-- Seams the harness replaces: KOReader's data folder, its fonts folder, a
-- file's size, making a folder, copying a file
function M._dataDir()
    local ok, DataStorage = pcall(require, "datastorage")
    if not ok or type(DataStorage) ~= "table" then return nil end
    local ok_dir, dir = pcall(DataStorage.getDataDir, DataStorage)
    if ok_dir and type(dir) == "string" and dir ~= "" then return dir end
    return nil
end

function M._fontsDir()
    local dir = "./fonts"
    local ok, FontList = pcall(require, "fontlist")
    if ok and type(FontList) == "table" and type(FontList.fontdir) == "string" then
        dir = FontList.fontdir
    end
    if dir:sub(1, 2) == "./" then
        local ok_lfs, lfs = pcall(require, "libs/libkoreader-lfs")
        local cwd = ok_lfs and lfs.currentdir and lfs.currentdir()
        if type(cwd) == "string" and cwd ~= "" then dir = cwd .. dir:sub(2) end
    end
    return dir
end

function M._fileSize(path)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then return nil end
    if lfs.attributes(path, "mode") ~= "file" then return nil end
    return lfs.attributes(path, "size")
end

function M._makeDir(dir)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then return false end
    if lfs.attributes(dir, "mode") == "directory" then return true end
    lfs.mkdir(dir)
    return lfs.attributes(dir, "mode") == "directory"
end

-- Written beside its place and renamed over it, so a copy cut short never
-- stands under the name a page uses
function M._copyFile(from, to)
    local fin = io.open(from, "rb")
    if not fin then return false end
    local part = to .. ".part"
    local fout = io.open(part, "wb")
    if not fout then
        fin:close()
        return false
    end
    local ok = true
    while true do
        local chunk = fin:read(65536)
        if not chunk then break end
        if not fout:write(chunk) then
            ok = false
            break
        end
    end
    fin:close()
    if not fout:close() then ok = false end
    if ok and not os.rename(part, to) then ok = false end
    if not ok then os.remove(part) end
    return ok
end

--- The folder of the faces, nil where KOReader offers no data folder
function M.fontFolder()
    local dir = M._dataDir()
    return dir and (dir .. "/" .. M.FOLDER) or nil
end

--- The name under which the face file at `path` stands in the folder,
-- copied there when it is not: its own name with its size in it, so a file
-- of the same name never takes its place and a file replaced is copied
-- again. nil when it cannot be put there.
function M.resource(path)
    local dir = M.fontFolder()
    local size = dir and type(path) == "string" and M._fileSize(path)
    if not size then return nil end
    local base = path:match("([^/]+)$") or path
    local stem, ext = base:match("^(.*)(%.[^.]*)$")
    if not stem or stem == "" then stem, ext = base, "" end
    local name = (stem:gsub("[^%w%._%-]", "_")) .. "-" .. tostring(size) .. (ext:gsub("[^%w%.]", "_"))
    local to = dir .. "/" .. name
    if M._fileSize(to) == size then return name end
    if M._makeDir(dir) and M._copyFile(path, to) then return name end
    return nil
end

--- The faces of `keys` put into the folder: { [key] = { regular, bold } },
-- and the folder. plugin_dir: the plugin's own folder (its fonts/ holds the
-- bundled faces). A face whose file is missing, or cannot be copied, is
-- left out (a page then draws without it).
function M.prepareFaces(keys, plugin_dir)
    local faces = {}
    local fonts_dir
    for _i, key in ipairs(keys or M.FACE_ORDER) do
        local face = M.FACES[key]
        if face then
            local root
            if face.from == "plugin" then
                root = plugin_dir and (plugin_dir .. "/fonts") or nil
            else
                fonts_dir = fonts_dir or M._fontsDir()
                root = fonts_dir
            end
            local regular = root and M.resource(root .. "/" .. face.regular)
            if regular then
                faces[key] = {
                    regular = regular,
                    bold = face.bold and M.resource(root .. "/" .. face.bold) or nil,
                }
            end
        end
    end
    return faces, M.fontFolder()
end

return M
