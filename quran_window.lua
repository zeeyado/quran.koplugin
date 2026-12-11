--[[--
quran_window.lua: a full-screen window of the plugin's own on KOReader's
HTML engine (2026-12-11; the Reader's ayah screen is its first page).

Shape B of the window design, built as KOAssistant's windows are: a
TitleBar (the view menu on its left, the close button on its right),
KOReader's ScrollHtmlWidget with the page the builder wrote (quran_page.lua:
its body, its stylesheet and its font folder), and a ButtonTable, all in a
MovableContainer that leaves the text its swipes and holds. No TextViewer,
and no wrap of any KOReader class: the widget takes the stylesheet and the
font folder as plain fields.

The holds are bound as KOReader's own note popup and KOAssistant's windows
bind them: HoldStartText on `hold`, HoldPanText on `hold_pan`,
HoldReleaseText on `hold_release`. (KOReader's TextViewer binds the pan to
`hold` too. A gesture table is walked in no fixed order, so there a second
hold could stretch the first selection instead of starting its own.)

What a hold takes:
  * a Quran word: the anchor under both ends of the hold (w:S:A:W) names
    it. The highlight is the anchor's box, the word is the builder's own
    text of it, and on_word gets it with its place, so the lookup takes that
    very occurrence, on every MuPDF;
  * the ayah's number (n:S:A): nothing yet;
  * any other text: the words under the finger, found by their letters
    where a line mixes directions (KOAssistant's B828, below), without their
    direction marks, go to on_text, as KOReader's own hold does.
A tap turns the page, as the Reader's taps do; taps, swipes and the page
keys step to the previous or next item past the first or last page.

Built for MuPDF 1.28 (KOReader's nightly, and the next stable). On the
stable release (MuPDF 1.27) a word held outside an anchor can come out in
pieces; the anchors give the Quran words whole on both.

From KOAssistant (koassistant.koplugin, GPL-3.0, as this plugin is), with
thanks: the selection in lines that mix directions
(koassistant/ui/html_selection.lua, B821 and B828) and the place kept
across a new layout of the same page (koassistant/ui/viewer_place.lua).
GPL-3.0.
]]

local W = {}

local HERE = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
local Page = dofile(HERE .. "/quran_page.lua")

-- ── The gestures (pure) ────────────────────────────────────────────────

-- Each event of the window and its ONE gesture: no gesture starts two
-- events, so the order a gesture table is walked in never matters
W.GESTURES = {
    Swipe = "swipe",
    MultiSwipe = "multiswipe",
    HoldStartText = "hold",
    HoldPanText = "hold_pan",
    HoldReleaseText = "hold_release",
    ForwardingTouch = "touch",
    ForwardingPan = "pan",
    ForwardingPanRelease = "pan_release",
}

--- What a hold took, from the anchors under its two ends: "word" and the
-- word's place (words[uri]), "number" (the ayah's number), or "text"
function W.heldThing(words, uri_a, uri_b)
    if type(uri_a) == "string" and uri_a == uri_b then
        local info = words and words[uri_a]
        if info then return "word", info end
        if uri_a:match("^n:%d+:%d+$") then return "number" end
    end
    return "text"
end

W.cleanWord = Page.cleanWord

-- ── A finger on a word in a line that mixes directions ────────────────
-- From KOAssistant's koassistant/ui/html_selection.lua (B821, B828), with
-- its own words: KOReader's HTML text widget finds the word under a point
-- by walking the line's words and joining the gaps between them. That holds
-- where a line's words run one way; a line that mixes Arabic and English is
-- walked as a left-to-right one, so most of its words can never be hit. And
-- the page gives each word ONE box, around all its letters: a bracket or a
-- comma that touches a right-to-left phrase in a left-to-right sentence is
-- drawn on the far side of the phrase, so a word's box can span the whole
-- phrase. So on a page with a right-to-left letter the letters are read
-- from MuPDF (readChars), each word gets the stretches its letters stand on
-- (attachParts), and the hit test and the marks of a mixed line go by them.
-- Every other hold keeps KOReader's own answer.

local Sel = {}
W.Selection = Sel

-- Right-to-left letters as UTF-8 byte patterns: Hebrew, Arabic, Syriac,
-- Thaana, NKo, Arabic Extended-A, the presentation forms
local RTL_PATTERNS = {
    "\214[\144-\191]", "\215[\128-\191]",
    "[\216-\223][\128-\191]",
    "\224[\162-\163][\128-\191]",
    "\239\172[\157-\191]", "\239[\173-\183][\128-\191]", "\239[\185-\187][\128-\191]",
}
local function hasRTL(s)
    if type(s) ~= "string" or not s:find("[\214-\224\239]") then return false end
    for _i, p in ipairs(RTL_PATTERNS) do
        if s:find(p) then return true end
    end
    return false
end

--- The direction the words of a line run in, KOReader's own rule:
--- 1 = each word starts right of the one before, -1 = left of it, 0 = mixed
function Sel.direction(line)
    local count = #line
    if count <= 1 then return 1 end
    local ltr, rtl = true, true
    for i = 2, count do
        if line[i].x0 > line[i - 1].x0 then
            rtl = false
        elseif line[i].x0 < line[i - 1].x0 then
            ltr = false
        end
    end
    if ltr and not rtl then return 1 end
    if rtl and not ltr then return -1 end
    return 0
end

local function distanceTo(x, x0, x1)
    if x < x0 then return x0 - x end
    if x >= x1 then return x - x1 + 1 end
    return 0
end

-- The word of a line that holds x, else the one nearest to it: by the
-- stretches its letters stand on where they are known, else by its box
local function nearestWord(line, x)
    local best, best_distance
    for i, word in ipairs(line) do
        local distance
        if type(word) == "table" and word.parts then
            for _p, part in ipairs(word.parts) do
                local d = distanceTo(x, part.x0, part.x1)
                if distance == nil or d < distance then distance = d end
            end
        end
        if distance == nil then distance = distanceTo(x, word.x0, word.x1) end
        if best_distance == nil or distance < best_distance then
            best, best_distance = i, distance
        end
    end
    return best or 1
end

local function lineAt(lines, y)
    for line_index, line in ipairs(lines) do
        if y >= line.y0 and y < line.y1 then return line_index, line end
    end
end

--- Whether a line mixes directions: its words do not run one way, or one
--- of its words has letters that stand apart
function Sel.isMixed(line)
    return #line >= 1 and (line.apart == true or Sel.direction(line) == 0)
end

function Sel.onMixedLine(lines, pos)
    local _index, line = lineAt(lines, pos.y)
    return line ~= nil and Sel.isMixed(line)
end

--- The word under a point: its line and its place in that line (KOReader's
--- own walk, htmlboxwidget.lua getWordIndices, but for a mixed line)
function Sel.wordAt(lines, pos)
    local last_checked
    for line_index, line in ipairs(lines) do
        if pos.y >= line.y0 then
            if pos.y < line.y1 then
                if Sel.isMixed(line) then
                    return line_index, nearestWord(line, pos.x)
                end
                local rtl_line = Sel.direction(line) < 0
                if pos.x >= line.x0 and pos.x < line.x1 then
                    if #line >= 1 then
                        local first, last, step = 1, #line, 1
                        if rtl_line then first, last, step = #line, 1, -1 end
                        local word_x0 = line[first].x0
                        for word_index = first, last, step do
                            local word = line[word_index]
                            if pos.x >= word_x0 and pos.x < word.x1 then
                                return line_index, word_index
                            end
                            word_x0 = word.x1
                        end
                    end
                elseif pos.x < line.x0 then
                    return line_index, rtl_line and #line or 1
                elseif pos.x >= line.x1 then
                    return line_index, #line
                end
            end
            last_checked = line_index
        end
    end
    if last_checked == nil then return 1, 1 end
    return last_checked, #lines[last_checked]
end

--- The words from one word of the page to another, and the rectangles that
--- mark them: a line of one direction shares a rectangle, a mixed line gets
--- one for each word, or each stretch of a word whose letters stand apart
function Sel.between(lines, start_line, start_word, end_line, end_word)
    if type(lines) ~= "table" or #lines == 0 then return nil, nil end
    local found_start = false
    local words, rects = {}, {}
    for line_index = start_line, end_line do
        local line = lines[line_index]
        local last_rect
        local direction = Sel.direction(line)
        local mixed = Sel.isMixed(line)
        for word_index, word in ipairs(line) do
            if type(word) == "table" then
                if line_index == start_line and word_index == start_word then
                    found_start = true
                end
                if found_start then
                    words[#words + 1] = word.word
                    if mixed and word.parts and #word.parts > 0 then
                        for _p, part in ipairs(word.parts) do
                            last_rect = { x = part.x0, y = line.y0, w = part.x1 - part.x0, h = line.y1 - line.y0 }
                            rects[#rects + 1] = last_rect
                        end
                    elseif last_rect == nil or mixed then
                        last_rect = { x = word.x0, y = line.y0, w = word.x1 - word.x0, h = line.y1 - line.y0 }
                        rects[#rects + 1] = last_rect
                    elseif direction > 0 then
                        last_rect.w = word.x1 - last_rect.x
                    else
                        last_rect.w = last_rect.w + (last_rect.x - word.x0)
                        last_rect.x = word.x0
                    end
                    if line_index == end_line and word_index == end_word then break end
                end
            end
        end
    end
    if not found_start then return nil, nil end
    return table.concat(words, " "), rects
end

--- The words between two points, in reading order, and their rectangles
function Sel.select(lines, start_pos, end_pos)
    if type(lines) ~= "table" or #lines == 0 then return nil, nil end
    local start_line, start_word = Sel.wordAt(lines, start_pos)
    local end_line, end_word = Sel.wordAt(lines, end_pos)
    if start_line > end_line then
        start_line, end_line = end_line, start_line
        start_word, end_word = end_word, start_word
    elseif start_line == end_line and start_word > end_word then
        start_word, end_word = end_word, start_word
    end
    return Sel.between(lines, start_line, start_word, end_line, end_word)
end

local function utf8char(c)
    if type(c) ~= "number" or c < 0 or c > 0x10FFFF or (c >= 0xD800 and c <= 0xDFFF) then c = 0xFFFD end
    if c < 0x80 then return string.char(c) end
    if c < 0x800 then return string.char(0xC0 + math.floor(c / 0x40), 0x80 + c % 0x40) end
    if c < 0x10000 then
        return string.char(0xE0 + math.floor(c / 0x1000), 0x80 + math.floor(c / 0x40) % 0x40, 0x80 + c % 0x40)
    end
    return string.char(0xF0 + math.floor(c / 0x40000), 0x80 + math.floor(c / 0x1000) % 0x40,
        0x80 + math.floor(c / 0x40) % 0x40, 0x80 + c % 0x40)
end

-- Letters closer than this (in the page's pixels) stand in one stretch
local JOIN = 1

-- The stretches a word's letters stand on, left to right
local function partsOf(chars)
    local boxes = {}
    for _i, ch in ipairs(chars) do
        if ch.x1 > ch.x0 then boxes[#boxes + 1] = { x0 = ch.x0, x1 = ch.x1 } end
    end
    table.sort(boxes, function(a, b) return a.x0 < b.x0 end)
    local parts = {}
    for _i, box in ipairs(boxes) do
        local last = parts[#parts]
        if last and box.x0 <= last.x1 + JOIN then
            if box.x1 > last.x1 then last.x1 = box.x1 end
        else
            parts[#parts + 1] = box
        end
    end
    return parts
end

-- The letters of one word of the page: the stretch of a run that spells the
-- word and whose letters' box is the word's box
local function charsOf(word, runs)
    local want = {}
    for ch in tostring(word.word or ""):gmatch("[\1-\127\194-\244][\128-\191]*") do
        want[#want + 1] = ch
    end
    if #want == 0 then return nil end
    for _r, run in ipairs(runs) do
        for first = 1, #run - #want + 1 do
            if run[first].s == want[1] then
                local same = true
                local x0, y0, x1, y1
                for offset = 1, #want do
                    local ch = run[first + offset - 1]
                    if ch.s ~= want[offset] then
                        same = false
                        break
                    end
                    if ch.x1 > ch.x0 and ch.y1 > ch.y0 then
                        if x0 == nil or ch.x0 < x0 then x0 = ch.x0 end
                        if y0 == nil or ch.y0 < y0 then y0 = ch.y0 end
                        if x1 == nil or ch.x1 > x1 then x1 = ch.x1 end
                        if y1 == nil or ch.y1 > y1 then y1 = ch.y1 end
                    end
                end
                if same and x0 and math.abs(x0 - word.x0) < 0.5 and math.abs(x1 - word.x1) < 0.5
                        and math.abs(y0 - word.y0) < 0.5 and math.abs(y1 - word.y1) < 0.5 then
                    local chars = {}
                    for offset = 1, #want do chars[offset] = run[first + offset - 1] end
                    return chars
                end
            end
        end
    end
    return nil
end

function Sel.hasRightToLeft(lines)
    for _i, line in ipairs(lines) do
        for _j, word in ipairs(line) do
            if type(word) == "table" and hasRTL(word.word) then return true end
        end
    end
    return false
end

--- Give each word of the lines with a right-to-left letter its `parts`, and
--- mark a line `apart` when one of its words stands on more than one stretch
function Sel.attachParts(lines, char_lines)
    if type(lines) ~= "table" or type(char_lines) ~= "table" then return 0 end
    local runs = {}
    for _i, chars in ipairs(char_lines) do
        local run
        for _j, ch in ipairs(chars) do
            if type(ch.c) ~= "number" or ch.c <= 0x20 then
                run = nil
            else
                if not run then
                    run = {}
                    runs[#runs + 1] = run
                end
                ch.s = ch.s or utf8char(ch.c)
                run[#run + 1] = ch
            end
        end
    end
    local count = 0
    for _i, line in ipairs(lines) do
        local wanted = false
        for _j, word in ipairs(line) do
            if type(word) == "table" and hasRTL(word.word) then
                wanted = true
                break
            end
        end
        if wanted then
            for _j, word in ipairs(line) do
                if type(word) == "table" and word.parts == nil then
                    local chars = charsOf(word, runs)
                    if chars then
                        word.parts = partsOf(chars)
                        count = count + 1
                    end
                end
                if type(word) == "table" and word.parts and #word.parts > 1 then line.apart = true end
            end
        end
    end
    return count
end

--- The letters of the page a box shows, straight from MuPDF (the calls
--- KOReader's own page text makes, ffi/mupdf.lua getPageText); nil where
--- this KOReader has no such door or anything fails. NOT pure.
function Sel.readChars(box)
    local ok, result = pcall(function()
        local ffi = require("ffi")
        if type(ffi.loadlib) ~= "function" then return nil end
        local Wm = ffi.loadlib("wrap-mupdf")
        local new_text_page, rect_from_quad, drop_text_page, TEXT =
            Wm.mupdf_new_stext_page_from_page, Wm.mupdf_fz_rect_from_quad, Wm.fz_drop_stext_page, Wm.FZ_STEXT_BLOCK_TEXT
        local rect = ffi.new("fz_rect")
        local page = box.document:openPage(box.page_number)
        if not (page and page.ctx and page.page) then
            if page and page.close then page:close() end
            return nil
        end
        local text_page = new_text_page(page.ctx, page.page, nil)
        if text_page == nil then
            page:close()
            return nil
        end
        local lines = {}
        local walked, problem = pcall(function()
            local block = text_page.first_block
            while block ~= nil do
                if block.type == TEXT then
                    local line = block.u.t.first_line
                    while line ~= nil do
                        local chars = {}
                        local ch = line.first_char
                        while ch ~= nil do
                            rect_from_quad(rect, ch.quad)
                            chars[#chars + 1] = { c = ch.c, x0 = rect.x0, y0 = rect.y0, x1 = rect.x1, y1 = rect.y1 }
                            ch = ch.next
                        end
                        lines[#lines + 1] = chars
                        line = line.next
                    end
                end
                block = block.next
            end
        end)
        drop_text_page(page.ctx, text_page)
        page:close()
        if not walked then error(problem, 0) end
        return lines
    end)
    if ok then return result end
    return nil
end

local function sameSelection(text_a, rects_a, text_b, rects_b)
    if text_a ~= text_b then return false end
    if rects_a == nil or rects_b == nil then return rects_a == rects_b end
    if #rects_a ~= #rects_b then return false end
    for i = 1, #rects_a do
        local a, b = rects_a[i], rects_b[i]
        if a.x ~= b.x or a.y ~= b.y or a.w ~= b.w or a.h ~= b.h then return false end
    end
    return true
end

-- The link of the page under a point (the box's own coordinates), the
-- page's links read once for each page
local function linkAt(box, pos)
    if not (pos and box.document) then return nil end
    local cache = box._qp_links
    if not cache or cache.page ~= box.page_number or cache.doc ~= box.document then
        local ok, links = pcall(function()
            local page = box.document:openPage(box.page_number)
            local found = page:getPageLinks()
            page:close()
            return found
        end)
        cache = { page = box.page_number, doc = box.document, links = (ok and links) or {} }
        box._qp_links = cache
    end
    for _i, link in ipairs(cache.links) do
        if link.uri and pos.x >= link.x0 and pos.x < link.x1 and pos.y >= link.y0 and pos.y < link.y1 then
            return link
        end
    end
    return nil
end
W.linkAt = linkAt

--- Give one HTML box the window's selection: a Quran word (or the ayah's
--- number) by its anchor, a word in a mixed line by its letters, every
--- other hold KOReader's own. The hold's thing is left on the box
--- (`_qp_held`) for the release.
function W.installSelection(box, words)
    if type(box) ~= "table" or type(box.updateHighlight) ~= "function" then return false end
    if box._qp_selection then return true end
    box._qp_selection = true
    local own = box.updateHighlight
    box.updateHighlight = function(self)
        local before_text, before_rects = self.highlight_text, self.highlight_rects
        local changed = own(self)
        local a, b = self.hold_start_pos, self.hold_end_pos
        self._qp_held = nil
        if not (a and b) then return changed end
        local la = linkAt(self, a)
        local lb = la and linkAt(self, b)
        local kind, info = W.heldThing(words, la and la.uri, lb and lb.uri)
        local Geom = require("ui/geometry")
        if kind ~= "text" then
            self._qp_held = { kind = kind, info = info }
            local rects = { Geom:new{ x = la.x0, y = la.y0, w = la.x1 - la.x0, h = la.y1 - la.y0 } }
            local text = (info and info.text) or self.highlight_text or "#"
            self.highlight_text, self.highlight_rects = text, rects
            return not sameSelection(before_text, before_rects, text, rects)
        end
        local lines = self.page_boxes
        if type(lines) ~= "table" then return changed end
        if lines._qp_parts == nil then
            local chars = Sel.hasRightToLeft(lines) and Sel.readChars(self) or nil
            lines._qp_parts = chars ~= nil and Sel.attachParts(lines, chars) or false
        end
        if not (Sel.onMixedLine(lines, a) or Sel.onMixedLine(lines, b)) then
            return changed
        end
        local text, rects = Sel.select(lines, a, b)
        if not text then return changed end
        for i, r in ipairs(rects) do rects[i] = Geom:new(r) end
        self.highlight_text, self.highlight_rects = text, rects
        return not sameSelection(before_text, before_rects, text, rects)
    end
    return true
end

-- ── The place on a page (pure but for pageText) ────────────────────────
-- From KOAssistant's koassistant/ui/viewer_place.lua: pages do not carry
-- over between two layouts, so a place is kept as the first words on
-- screen plus how far through the text they stood, and the new layout
-- shows the copy of those words nearest that far through.

local Place = {}
W.Place = Place

local MAX_WORDS, MAX_BYTES, MIN_BYTES = 8, 96, 12

-- The start of a UTF-8 string at most max_bytes long, never cutting a
-- character
local function utf8Head(s, max_bytes)
    if #s <= max_bytes then return s end
    local cut = max_bytes
    while cut > 0 do
        local b = s:byte(cut + 1)
        if not b or b < 0x80 or b >= 0xC0 then break end
        cut = cut - 1
    end
    return s:sub(1, cut)
end

--- The words of a text: runs of bytes that are neither whitespace nor
--- ASCII punctuation, the direction marks left out. At most `limit`.
function Place.words(text, limit)
    local out = {}
    if type(text) ~= "string" then return out end
    text = text:gsub("\226\128[\142\143]", " ")
    for word in text:gmatch("[^%s%p]+") do
        out[#out + 1] = word
        if limit and #out >= limit then break end
    end
    return out
end

--- The words that name a place: the first ones on screen, nil when there
--- is too little to find again
function Place.anchor(visible_text)
    local words, bytes = {}, 0
    for _i, word in ipairs(Place.words(visible_text, MAX_WORDS)) do
        if bytes + #word > MAX_BYTES then
            word = utf8Head(word, MAX_BYTES - bytes)
            if word ~= "" then
                words[#words + 1] = word
                bytes = bytes + #word
            end
            break
        end
        words[#words + 1] = word
        bytes = bytes + #word
    end
    if bytes < MIN_BYTES then return nil end
    return words
end

local SEPARATOR = "[%s%p\194\226\128-\191]+"

local function escapePattern(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end

--- Where `words` stand in `text`: the byte position of the copy nearest
--- `expected`, and of its last byte
function Place.find(text, words, expected)
    if type(text) ~= "string" or type(words) ~= "table" or #words == 0 then return nil end
    local escaped = {}
    for i, w in ipairs(words) do escaped[i] = escapePattern(w) end
    local pattern = table.concat(escaped, SEPARATOR)
    local best, best_end, best_distance
    local from = 1
    while true do
        local at, last = text:find(pattern, from)
        if not at then break end
        local distance = expected and math.abs(at - expected) or 0
        if not best or distance < best_distance then
            best, best_end, best_distance = at, last, distance
        end
        if not expected or at >= expected then break end
        from = at + 1
    end
    return best, best_end
end

--- The page that holds the copy of `words` nearest `expected_page`;
--- `pages` = { { number, text }, ... } in order. nil when none holds them.
function Place.findPage(pages, words, expected_page)
    if type(pages) ~= "table" or #pages == 0 then return nil end
    local parts, starts, at, expected = {}, {}, 1, nil
    for i, page in ipairs(pages) do
        starts[i] = at
        parts[i] = page.text or ""
        if page.number == expected_page then expected = at end
        at = at + #parts[i] + 1
    end
    local found, found_end = Place.find(table.concat(parts, " "), words, expected)
    if not found then return nil end
    for i = #starts, 1, -1 do
        if starts[i] <= found then
            local next_start = starts[i + 1]
            if next_start and found_end >= next_start and found_end - next_start + 1 > next_start - found then
                return pages[i + 1].number
            end
            return pages[i].number
        end
    end
    return pages[1].number
end

--- The words of a page of an HTML box's document, joined by spaces;
--- "" when the page cannot be read. NOT pure.
function Place.pageText(box, n)
    local ok, page = pcall(box.document.openPage, box.document, n)
    if not ok or not page then return "" end
    local ok_t, lines = pcall(page.getPageText, page)
    pcall(page.close, page)
    if not ok_t or type(lines) ~= "table" then return "" end
    local out = {}
    for _i, line in ipairs(lines) do
        if type(line) == "table" then
            for _j, w in ipairs(line) do
                if type(w) == "table" and type(w.word) == "string" and w.word ~= "" then
                    out[#out + 1] = w.word
                end
            end
        end
    end
    return table.concat(out, " ")
end

-- How many pages each side of the expected one are read for the words
local PLACE_PAGES = 4

-- ── The window (KOReader's widgets, loaded at the first window) ────────

local Window

local function buildClass()
    local BD = require("ui/bidi")
    local Blitbuffer = require("ffi/blitbuffer")
    local ButtonTable = require("ui/widget/buttontable")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Device = require("device")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local InputContainer = require("ui/widget/container/inputcontainer")
    local MovableContainer = require("ui/widget/container/movablecontainer")
    local ScrollHtmlWidget = require("ui/widget/scrollhtmlwidget")
    local Size = require("ui/size")
    local TitleBar = require("ui/widget/titlebar")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local WidgetContainer = require("ui/widget/container/widgetcontainer")
    local Screen = Device.screen

    local Class = InputContainer:extend{
        title = nil,
        page = nil,               -- the builder's page: body, css, folder, words
        size = nil,               -- the base text size in pixels
        buttons_table = nil,
        page_turn_callback_prev = nil,
        page_turn_callback_next = nil,
        paging_inverted = nil,    -- function: whether taps and swipes page the other way
        on_word = nil,            -- function(info, done): a Quran word held
        on_text = nil,            -- function(text, hold_duration, done): other text held
        on_menu = nil,            -- function(window): the title bar's menu
        text_padding = Size.padding.large,
        text_margin = Size.margin.small,
        button_padding = Size.padding.default,
    }

    function Class:init()
        self.width = self.width or Screen:getWidth()
        self.height = self.height or Screen:getHeight()
        self.align = "center"
        self.region = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() }
        if Device:hasKeys() then
            self.key_events.Close = { { Device.input.group.Back } }
            self.key_events.ShowMenu = { { "Menu" } }
            self.key_events.ScrollOrPrev = { { Device.input.group.PgBack }, event = "ScrollOrNavigate", args = -1 }
            self.key_events.ScrollOrNext = { { Device.input.group.PgFwd }, event = "ScrollOrNavigate", args = 1 }
        end
        if Device:isTouchDevice() then
            local range = Geom:new{ w = Screen:getWidth(), h = Screen:getHeight() }
            local events = {}
            for name, ges in pairs(W.GESTURES) do
                events[name] = { GestureRange:new{ ges = ges, range = range,
                    rate = (ges == "hold_pan") and (Screen.low_pan_rate and 5.0 or 30.0) or nil } }
            end
            events.HoldReleaseText.args = function(text, hold_duration)
                self:handleTextSelection(text, hold_duration)
            end
            self.ges_events = events
        end
        self:_build()
    end

    function Class:_build()
        self.titlebar = TitleBar:new{
            width = self.width,
            align = "left",
            with_bottom_line = true,
            title = self.title,
            left_icon = "appbar.menu",
            left_icon_tap_callback = function() self:onShowMenu() end,
            close_callback = function() self:onClose() end,
            show_parent = self,
        }
        self.button_table = ButtonTable:new{
            width = self.width - 2 * self.button_padding,
            buttons = self.buttons_table or {},
            zero_sep = true,
            show_parent = self,
        }
        local text_h = self.height - self.titlebar:getHeight() - self.button_table:getSize().h
        local page = self.page or {}
        self.scroll_widget = ScrollHtmlWidget:new{
            html_body = page.body or "",
            css = page.css,
            default_font_size = self.size or Screen:scaleBySize(20),
            html_resource_directory = page.folder,
            width = self.width - 2 * self.text_padding - 2 * self.text_margin,
            height = text_h - 2 * self.text_padding - 2 * self.text_margin,
            dialog = self,
            highlight_text_selection = true,
        }
        self.box_widget = self.scroll_widget.htmlbox_widget
        W.installSelection(self.box_widget, page.words or {})
        -- a tap turns the page the way the reader chose, and past the first
        -- or last page steps to the item before or after
        local win = self
        self.scroll_widget.onTapScrollText = function(sw, _arg, ges)
            if sw.ignore_taps then return false end
            local back = BD.flipIfMirroredUILayout(ges.pos.x < Screen:getWidth() / 2)
            if win.paging_inverted and win.paging_inverted() then back = not back end
            return win:scrollOrStep(back and -1 or 1)
        end
        self.textw = FrameContainer:new{
            padding = self.text_padding,
            margin = self.text_margin,
            bordersize = 0,
            self.scroll_widget,
        }
        self.frame = FrameContainer:new{
            radius = Size.radius.window,
            padding = 0,
            margin = 0,
            background = Blitbuffer.COLOR_WHITE,
            VerticalGroup:new{
                self.titlebar,
                CenterContainer:new{
                    dimen = Geom:new{ w = self.width, h = self.textw:getSize().h },
                    self.textw,
                },
                CenterContainer:new{
                    dimen = Geom:new{ w = self.width, h = self.button_table:getSize().h },
                    self.button_table,
                },
            },
        }
        self.movable = MovableContainer:new{
            -- the text widget takes these first; the window forwards what it leaves
            ignore_events = { "swipe", "hold", "hold_release", "hold_pan", "touch", "pan", "pan_release" },
            self.frame,
        }
        self[1] = WidgetContainer:new{
            align = self.align,
            dimen = self.region,
            self.movable,
        }
    end

    -- The page as it is on screen now: the first words and how far through
    function Class:capturePlace()
        local box = self.box_widget
        if not (box and box.document) then return nil end
        local page, count = tonumber(box.page_number), tonumber(box.page_count)
        if not (page and count and page > 1 and count > 0) then return nil end
        return { ratio = (page - 1) / count, words = Place.anchor(Place.pageText(box, page)) }
    end

    -- Show the page that holds those words, nearest as far through
    function Class:restorePlace(place)
        local box, sw = self.box_widget, self.scroll_widget
        if not (box and sw and type(place) == "table") then return false end
        local count = tonumber(box.page_count) or 1
        if count <= 1 then return false end
        local ratio = math.max(0, math.min(1, tonumber(place.ratio) or 0))
        local expected = math.min(count, 1 + math.floor(ratio * count))
        local target = expected
        if place.words and box.document then
            local pages = {}
            for n = math.max(1, expected - PLACE_PAGES), math.min(count, expected + PLACE_PAGES) do
                pages[#pages + 1] = { number = n, text = Place.pageText(box, n) }
            end
            target = Place.findPage(pages, place.words, expected) or expected
        end
        if target ~= box.page_number then sw:scrollToRatio((target - 0.5) / count) end
        return true
    end

    --- Replace what the window shows (fields: title, page, size,
    --- buttons_table, the two page-turn callbacks), in place. keep_place:
    --- the same text in a new layout, shown from where the reader was.
    function Class:update(fields, keep_place)
        local place = keep_place and self:capturePlace() or nil
        for k, v in pairs(fields or {}) do self[k] = v end
        if self.box_widget then
            self.box_widget:unscheduleClearHighlightAndRedraw()
            self.box_widget:free()
        end
        self:_build()
        if place then self:restorePlace(place) end
        UIManager:setDirty("all", "ui")
    end

    function Class:onShow()
        UIManager:setDirty(self, function() return "partial", self.frame.dimen end)
        return true
    end

    function Class:onCloseWidget()
        if self.box_widget then self.box_widget:unscheduleClearHighlightAndRedraw() end
        UIManager:setDirty(nil, function() return "partial", self.frame.dimen end)
    end

    function Class:onClose()
        UIManager:close(self)
        return true
    end

    function Class:onShowMenu()
        if self.on_menu then self.on_menu(self) end
        return true
    end

    function Class:onMultiSwipe()
        self:onClose()
        return true
    end

    --- One step: the next or previous page, past the last or first the
    --- next or previous item. false at a dead end.
    function Class:scrollOrStep(direction)
        local sw = self.scroll_widget
        if direction > 0 then
            if sw:onScrollDown() then return true end
            if self.page_turn_callback_next then
                self.page_turn_callback_next()
                return true
            end
        else
            if sw:onScrollUp() then return true end
            if self.page_turn_callback_prev then
                self.page_turn_callback_prev()
                return true
            end
        end
        return false
    end

    function Class:onScrollOrNavigate(direction)
        return self:scrollOrStep(direction)
    end

    function Class:onSwipe(arg, ges)
        if self.textw.dimen and ges.pos:intersectWith(self.textw.dimen) then
            local direction = BD.flipDirectionIfMirroredUILayout(ges.direction)
            if direction == "west" or direction == "east" then
                local forward = direction == "west"
                if self.paging_inverted and self.paging_inverted() then forward = not forward end
                self:scrollOrStep(forward and 1 or -1)
                return true
            end
            -- a diagonal swipe: a full refresh, as KOReader's viewers do
            UIManager:setDirty(nil, "full")
            return false
        end
        return self.movable:onMovableSwipe(arg, ges)
    end

    -- What the text did not take goes to the movable container
    -- (KOReader's TextViewer, as its own comments say)
    function Class:onHoldStartText(_, ges)
        return self.movable:onMovableHold(_, ges)
    end

    function Class:onHoldPanText(_, ges)
        if self.movable._touch_pre_pan_was_inside then
            return self.movable:onMovableHoldPan(_, ges)
        end
    end

    function Class:onHoldReleaseText(_, ges)
        return self.movable:onMovableHoldRelease(_, ges)
    end

    function Class:onForwardingTouch(arg, ges)
        if not ges.pos:intersectWith(self.textw.dimen) then
            return self.movable:onMovableTouch(arg, ges)
        else
            self.movable._touch_pre_pan_was_inside = false
        end
    end

    function Class:onForwardingPan(arg, ges)
        if self.movable._touch_pre_pan_was_inside or self.movable._moving then
            return self.movable:onMovablePan(arg, ges)
        end
    end

    function Class:onForwardingPanRelease(arg, ges)
        if ges.from_mousewheel and ges.relative and ges.relative.y then
            if ges.relative.y < 0 then
                self.scroll_widget:scrollText(1)
            elseif ges.relative.y > 0 then
                self.scroll_widget:scrollText(-1)
            end
            return true
        end
        return self.movable:onMovablePanRelease(arg, ges)
    end

    --- The end of a hold on the text: a Quran word to on_word with its
    --- place, the ayah's number to nothing, other text to on_text. `done`
    --- takes the highlight away (after KOReader's usual delay), when the
    --- lookup's window closes.
    function Class:handleTextSelection(text, hold_duration)
        local box = self.box_widget
        local held = box and box._qp_held
        local function done()
            if box and box.document then box:scheduleClearHighlightAndRedraw() end
        end
        if held and held.kind == "word" then
            if self.on_word then self.on_word(held.info, done) else done() end
        elseif held and held.kind == "number" then
            done()
        else
            local word = W.cleanWord(text)
            if self.on_text and type(word) == "string" and word ~= "" then
                self.on_text(word, hold_duration, done)
            else
                done()
            end
        end
    end

    return Class
end

--- A new window (not shown). Raises when KOReader's widgets or the page
--- cannot be built: the caller falls back to its text view.
function W.new(fields)
    if not Window then Window = buildClass() end
    return Window:new(fields)
end

return W
