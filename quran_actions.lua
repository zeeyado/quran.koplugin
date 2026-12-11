--[[--
quran_actions.lua — v1.12 hub layer 1: Dispatcher actions + quick panel.

Loaded by main.lua via dofile (same pattern as warshalign.lua/renamemap.lua);
every function takes the Quran plugin instance and calls back into its
methods. What is open (the panel, an organizer, the go-to window) is kept
on that instance, and let go when it closes.
Panel construction mirrors the owner's GPLv3 koassistant.koplugin fork
(onKOAssistantQuickActions: a continuous grid of two per row, the last row
single only when the count is odd; "✓ "-prefixed toggle chips that reopen
the panel; a hold on every tile for its description; the title bar's close
X, no Close row) so both plugins feel the same.
GPL-3.0.
]]

local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local M = {}

local CHECK = "\226\156\147 "          -- "✓ "
local MIDDOT = "  \194\183  "          -- " · "

-- ---------------------------------------------------------------------
-- Dispatcher registration (gestures / profiles / quick menu)
-- ---------------------------------------------------------------------

local registered = false

function M.registerDispatcherActions()
    -- Dispatcher state is process-global; plugin init runs per document.
    if registered then return end
    registered = true
    -- The Quran home (quran_home.lua): GENERAL like the Explorer, so it is
    -- assignable in the file browser and in a book; first of the plugin's
    -- actions, as its row is first in the Quran menu
    Dispatcher:registerAction("quran_home", {
        category = "none", event = "QuranHome",
        title = _("Quran: home"), general = true,
    })
    -- GENERAL like the browser (⑤C): the panel has a bookless launcher
    -- shape now, so it is assignable in the file manager too.
    Dispatcher:registerAction("quran_quick_panel", {
        category = "none", event = "QuranQuickPanel",
        title = _("Quran: quick panel"), general = true, separator = true,
    })
    Dispatcher:registerAction("quran_ayah_lookup", {
        category = "none", event = "QuranAyahLookup",
        title = _("Quran: current ayah lookup"), reader = true,
    })
    Dispatcher:registerAction("quran_surah_overview", {
        category = "none", event = "QuranSurahOverview",
        title = _("Quran: surah overview"), reader = true,
    })
    Dispatcher:registerAction("quran_toggle_header", {
        category = "none", event = "QuranToggleHeader",
        title = _("Quran: toggle header bar"), reader = true,
    })
    Dispatcher:registerAction("quran_toggle_juz_footer", {
        category = "none", event = "QuranToggleJuzFooter",
        title = _("Quran: toggle juz in footer"), reader = true,
    })
    -- GENERAL section (owner 2026-07-18, koassistant pattern): the
    -- browser is bookless-capable, so it lives in the gesture
    -- manager's General list — assignable in BOTH the file browser
    -- and the reader (reader+filemanager flags put it in the
    -- context-specific sections instead; the FM one didn't surface).
    Dispatcher:registerAction("quran_browser", {
        category = "none", event = "QuranBrowser",
        -- F31: user-facing surface name is "Explorer" (owner 2026-07-25);
        -- action ids/events keep the browser name.
        title = _("Quran: explorer"), general = true,
    })
    -- GENERAL like the browser: the navigator opens the preferred book
    -- through the seam, so it is assignable in the file manager too.
    Dispatcher:registerAction("quran_goto_ayah", {
        category = "none", event = "QuranGotoAyah",
        title = _("Quran: go to ayah"), general = true,
    })
    logger.dbg("quran.koplugin: dispatcher actions registered")
end

--- Open the Quran browser window (lazy dofile, cached on the instance).
-- land: optional callback(Browser) forwarded to the browser to open an
-- inner screen directly (e.g. the word popup's Root button). opts:
-- optional, forwarded too (the Quran home's, quran_browser.lua's show).
function M.showBrowser(quran, land, opts)
    -- D-R3-19: BOOKLESS (the FileManager instance — no document at
    -- all) is welcome: browse/search/Library work without a book and
    -- go-to routes through the preferred-book seam. Only a NON-Quran
    -- BOOK refuses (gestures stay inert in other books).
    local bookless = not (quran.ui and quran.ui.document)
    if not quran._is_quran_book and not bookless then
        local InfoMessage = require("ui/widget/infomessage")
        UIManager:show(InfoMessage:new{
            icon = "notice-warning",
            text = _("The Quran Explorer is only available in a Quran book."),
        })
        return
    end
    if quran._browser_mod == nil then
        local ok, mod = pcall(dofile, (quran.path or "") .. "/quran_browser.lua")
        quran._browser_mod = (ok and type(mod) == "table") and mod or false
        if not quran._browser_mod then
            logger.info("quran.koplugin: quran_browser.lua unavailable:", tostring(mod))
        end
    end
    if quran._browser_mod then
        quran._browser_mod.show(quran, M, land, opts)
    end
end

-- ---------------------------------------------------------------------
-- Current-position resolution (page -> surah:ayah, book-space numbering)
-- ---------------------------------------------------------------------

-- CREngine renames every EPUB id at import (ldomDocumentFragmentWriter::
-- convertId): DOM id = "_doc_fragment_<N>_ <id>" with N = the 0-based
-- spine index and a LITERAL SPACE before the original id. Plain
-- "#ayah-S-A" therefore resolves nowhere in fragment-built docs — this
-- was the root cause of the "always last/first ayah" detection bug
-- (diagnosed 2026-07-12 via headless cre probe; unresolvable xpointers
-- come back from getPageFromXPointer as page 1, and from
-- compareXPointers as nil). The prefix for the CURRENTLY VIEWED
-- fragment falls out of the view-top xpointer:
-- "/body/DocFragment[79]/…" → "_doc_fragment_78_ ".
-- BOTH serialization shapes: crengine 137cba4a (DOM version 20260812,
-- KOReader nightlies since 2026-08-14) writes an explicit [1] on every
-- first sibling ("/body[1]/DocFragment[79]/body[1]/…"); books whose
-- sidecar pins an older cre_dom_version keep "/body/DocFragment[79]/…".
-- Never compare xpointer STRINGS anywhere else: hand them back to the
-- engine, which parses both shapes.
function M.fragIndex(xp)
    if type(xp) ~= "string" then return nil end
    local f = xp:match("^/body/DocFragment%[(%d+)%]")
        or xp:match("^/body%[1%]/DocFragment%[(%d+)%]")
    return f and tonumber(f) or nil
end

function M.fragPrefix(xp)
    local f = M.fragIndex(xp)
    if f then
        return "_doc_fragment_" .. (f - 1) .. "_ "
    end
end

-- The ayah id on the OPENING TAG of a serialized block, when that tag is
-- a block element. Serialized ids keep crengine's rename
-- (id="_doc_fragment_78_ ayah-77-30"), so the value is suffix-matched;
-- inline elements are rejected because the flow layouts' end marker
-- (<span class="ayah-number" id=…>, display:inline-block) is its OWN
-- final node, so getHTMLFromXPointer(…, true) returns it with the id on
-- its opening tag although it marks an ayah END, not an ayah block.
local INLINE_TAGS = { span = true, a = true }
function M.blockAyahId(html)
    if type(html) ~= "string" then return nil end
    local tag, s, a = html:match('^%s*<(%w+)[^>]-id="[^"]-ayah%-(%d+)%-(%d+)"')
    if tag and not INLINE_TAGS[tag:lower()] then
        return tonumber(s), tonumber(a)
    end
end

local function anchorXP(surah, ayah, prefix)
    return "#" .. (prefix or "") .. string.format("ayah-%d-%d", surah, ayah)
end

-- Fallback resolver: page-number comparison. Kept for engines/documents
-- where compareXPointers rejects fragment ids; known-imperfect (CRE's
-- lazy-pagination clamp can misplace far anchors — the parked hizb bug).
-- Unresolvable ids return page 1 (not 0), so page <= 1 counts as a miss:
-- no real ayah anchor sits on page 1 (front matter precedes surah 1).
local function findByPage(doc, surah, count, pageno, prefix)
    local function anchorPage(a)
        local ok, page = pcall(doc.getPageFromXPointer, doc,
            anchorXP(surah, a, prefix))
        if ok and page and page > 1 then return page end
        if prefix then
            -- engines that never prefixed (single-file docs)
            ok, page = pcall(doc.getPageFromXPointer, doc, anchorXP(surah, a))
            if ok and page and page > 1 then return page end
        end
        return nil
    end
    local p1 = anchorPage(1)
    if not p1 then
        logger.info("quran.koplugin: findAyah page-path: no anchors")
        return nil  -- anchorless (pre-v0.11) book
    end
    for a = 1, count do
        local page = anchorPage(a)
        if page and page >= pageno then
            logger.info("quran.koplugin: findAyah page-path hit", a,
                "page", page, "cur", pageno, "p1", p1)
            return a
        end
    end
    -- Every anchor resolved before this page. Genuine only past the
    -- surah's last ayah; on-device it also fires spuriously (DEFERRED
    -- detection bug, owner 2026-07-11) — so default to ayah 1 (nil), the
    -- less-wrong end, rather than claiming the last ayah.
    logger.info("quran.koplugin: findAyah page-path exhausted; cur", pageno,
        "p1", p1, "plast", anchorPage(count))
    return nil
end

--- Resolve the ayah at the top of the current view.
-- Returns surah, ayah (both book-space) — ayah may be nil when the book
-- carries no per-ayah anchors (pre-v0.11 EPUBs).
--
-- Primary path is DOM-ORDER comparison (compareXPointers of each ayah
-- anchor against the current position xpointer): pagination-independent,
-- so CRE's lazy-pagination clamp — which made page-number comparison
-- report the surah's LAST ayah near the end of the book — cannot distort
-- it, and it is strictly monotone in ayah number, so binary search is
-- sound (~9 comparisons for Al-Baqarah). The anchor id sits either on
-- the ayah's own opening block (ayah/word layouts, convention "start")
-- or on its inline end marker (flow layouts, "end"; M.anchorConvention).
-- "end": the first anchor at-or-after the view top is the ayah visible
-- there. "start": the LAST anchor at-or-before the view top is (the view
-- top is a node INSIDE the ayah's block, which compares after the
-- block's own anchor; first-at-or-after lands one ayah late).
function M.findAyahForPage(quran, pageno)
    if not quran.ui or not quran.ui.document then return nil end
    local doc = quran.ui.document
    if doc.info and doc.info.has_pages then return nil end
    local surah = quran:_findSurahForPage(pageno)
    if not surah then return nil end
    local count = quran:bookAyahCount(surah)
    if not count or count < 1 then return surah, nil end

    local prefix
    if doc.compareXPointers and doc.getXPointer then
        local cur = doc:getXPointer()
        if cur then
            -- Containment first: serialize the rendered block that holds
            -- the view top (getHTMLFromXPointer + from_final_parent). In
            -- ayah-by-ayah layouts that block IS an ayah: the arabic
            -- paragraph carries id="ayah-S-A", the translation paragraph
            -- carries <span class="ayah-ref">S:A</span> — either is the
            -- exact answer. Without this the DOM search below lands one
            -- ayah late there (the view top text node compares strictly
            -- after its own paragraph's start anchor — the owner's
            -- "second ayah" report). Inline layouts have neither marker
            -- on the containing block — clean fall-through.
            if doc.getHTMLFromXPointer then
                local okh, html = pcall(doc.getHTMLFromXPointer, doc,
                    cur, 0, true)
                if okh and html then
                    local hs, ha = M.blockAyahId(html)
                    if not hs then
                        hs, ha = html:match('class="ayah%-ref">(%d+):(%d+)<')
                    end
                    if hs then
                        logger.info("quran.koplugin: findAyah containment",
                            hs, ha)
                        return tonumber(hs), tonumber(ha)
                    end
                end
            end
            -- The current surah's anchors live in the fragment we are
            -- looking at — its prefix comes straight from the view top.
            prefix = M.fragPrefix(cur)
            -- compareXPointers(a, b): 1 = b after a; 0 = same; -1 = b
            -- before a; nil = invalid xpointer (then fall back to pages).
            local c1 = doc:compareXPointers(anchorXP(surah, 1, prefix), cur)
            local clast = doc:compareXPointers(anchorXP(surah, count, prefix), cur)
            logger.info("quran.koplugin: findAyah dom-path surah", surah,
                "count", count, "prefix", tostring(prefix),
                "c1", tostring(c1), "clast", tostring(clast),
                "cur", tostring(cur))
            if c1 ~= nil then
                if c1 ~= 1 then
                    return surah, 1  -- view top at/before the first anchor
                end
                local start_conv = M.anchorConvention(quran) == "start"
                if clast == 1 or (start_conv and clast == 0) then
                    -- Even the LAST anchor compares before the view top:
                    -- past the surah's final ayah (its end matter) — the
                    -- last ayah is what's on screen.
                    return surah, count
                end
                local lo, hi, best = 2, count, count
                if start_conv then
                    -- last anchor at-or-before the view top (anchor 1 is
                    -- known to be before it)
                    best = 1
                end
                while lo <= hi do
                    local mid = math.floor((lo + hi) / 2)
                    local c = doc:compareXPointers(anchorXP(surah, mid, prefix), cur)
                    if c == nil then
                        best = nil  -- invalid mid anchor: use the fallback
                        break
                    elseif start_conv then
                        if c >= 0 then
                            best = mid     -- anchor at/before view top
                            lo = mid + 1
                        else
                            hi = mid - 1
                        end
                    elseif c == 1 then
                        lo = mid + 1   -- anchor strictly before view top
                    else
                        best = mid
                        hi = mid - 1
                    end
                end
                if best then return surah, best end
            end
        end
    end

    return surah, findByPage(doc, surah, count, pageno, prefix)
end

--- Resolve the page of an anchor anywhere in the book — jump targets for
-- the browser (surah header when ayah is nil, otherwise the ayah's end
-- marker). Tries the plain id first (non-fragment engines), then the
-- fragment-prefixed form: chapters are contiguous in the spine, so the
-- fragment offset derived from the current position (current fragment −
-- current surah) is exact; a small scan covers other front-matter
-- layouts. Ids are unique per source file, so a wrong offset can never
-- resolve to a false positive. The found offset is cached on the plugin
-- instance. Returns a page number or nil.
function M.resolveAnchorPage(quran, surah, ayah)
    local _ref, page = M.resolveAnchorRef(quran, surah, ayah)
    return page
end

--- Like resolveAnchorPage, but also returns the anchor REF ("#…id")
-- that resolved — usable with other xpointer APIs (the convention probe
-- feeds it to getHTMLFromXPointer). Returns ref, page — or nil.
function M.resolveAnchorRef(quran, surah, ayah)
    local doc = quran.ui and quran.ui.document
    if not doc or not doc.getPageFromXPointer then return nil end
    local id = ayah and string.format("ayah-%d-%d", surah, ayah)
        or string.format("surah-%d", surah)
    local function try(xp)
        local ok, page = pcall(doc.getPageFromXPointer, doc, xp)
        -- unresolvable ids come back as page 1 — treat as a miss (no
        -- real anchor sits on page 1; front matter precedes surah 1)
        if ok and page and page > 1 then return page end
    end
    local ref = "#" .. id
    local page = try(ref)
    if page then return ref, page end
    local offsets = {}
    if quran._frag_offset then
        table.insert(offsets, quran._frag_offset)
    end
    local ok, cur = pcall(doc.getXPointer, doc)
    local f = ok and M.fragIndex(cur)
    if f and doc.getCurrentPage and quran._findSurahForPage then
        local cur_surah = quran:_findSurahForPage(doc:getCurrentPage())
        if cur_surah then
            table.insert(offsets, f - cur_surah)
        end
    end
    for off = 0, 8 do
        table.insert(offsets, off)
    end
    local seen = {}
    for _i, off in ipairs(offsets) do
        if not seen[off] then
            seen[off] = true
            ref = "#_doc_fragment_" .. (surah + off - 1) .. "_ " .. id
            page = try(ref)
            if page then
                quran._frag_offset = off
                logger.info("quran.koplugin: anchor", id, "resolved page",
                    page, "frag offset", off)
                return ref, page
            end
        end
    end
    logger.info("quran.koplugin: anchor", id, "unresolved (no offset matched)")
    return nil
end

--- Land the open book on a resolved anchor, with KOReader's own mark
-- beside the line it sits on: the mark a followed link gets (the juz
-- page, the contents list), in the margin for a second. The maintainer,
-- 2026-12-02: "dot next to landing, like we have for links from juz page
-- etc. The indicator that shows the line to look at."
-- ref, page: what resolveAnchorRef gave. The anchor is handed to the
-- reader as the engine itself writes a place, never in the "#id" form:
-- the reader keeps the place it was sent to as its position. Where the
-- engine cannot name the place, the page alone is the landing, as it was
-- before. A reader who switched KOReader's mark off (its setting
-- followed_link_marker) gets none here either.
-- Returns true when the reader was sent somewhere.
function M.landOnAnchor(quran, ref, page, opening)
    local ui = quran and quran.ui
    if not (ui and ui.handleEvent and page) then return false end
    local Event = require("ui/event")
    local doc = ui.document
    local xp
    if ref and doc and doc.getNormalizedXPointer then
        local ok, got = pcall(doc.getNormalizedXPointer, doc, ref)
        if ok and type(got) == "string" and got ~= "" then xp = got end
    end
    -- One entry on KOReader's location stack before the jump, so that
    -- Back returns to the page the reader was on: an explicit go-to (Go
    -- to ayah, the Explorer's jumps) is the one place that pushes.
    -- KOReader's own function, taken from its module. opening: a landing
    -- in a book just opened for it pushes nothing (its location history
    -- is empty; KOReader's switch "Add opening page to location history"
    -- puts the opening page there before this landing).
    if ui.link and not opening then
        local ok_rl, ReaderLink = pcall(require, "apps/reader/modules/readerlink")
        local push = ok_rl and type(ReaderLink) == "table"
            and ReaderLink.addCurrentLocationToStack
            or ui.link.addCurrentLocationToStack
        if push then pcall(push, ui.link) end
    end
    if xp then
        ui:handleEvent(Event:new("GotoXPointer", xp, xp))
    else
        ui:handleEvent(Event:new("GotoPage", page))
    end
    return true
end

--- Which convention this book's ayah anchors follow (static probe, no
-- jumping; cached per book on the plugin instance):
--   "start" — the id sits on the ayah's own opening block (ayah-by-ayah
--             and word layouts: <p id="ayah-S-A">…) → "go to ayah A"
--             must resolve anchor A itself;
--   "end"   — the id is the inline end-of-ayah marker inside a flowing
--             paragraph (flow layouts) → the start of A is the END of
--             A−1, so jumps resolve anchor A−1 (the historical rule).
-- Probe: serialize the anchor's containing block; when the block's
-- opening tag carries the anchor id AND is a block element, the anchor
-- opens its ayah. (Flow end markers are inline-block spans, their own
-- final node: the id is on the opening tag there too, so the tag decides.)
function M.anchorConvention(quran)
    if quran._anchor_conv then return quran._anchor_conv end
    local doc = quran.ui and quran.ui.document
    if not doc or not doc.getHTMLFromXPointer then return "end" end
    for _i, probe in ipairs({ { 2, 2 }, { 1, 1 } }) do
        local ref, _page = M.resolveAnchorRef(quran, probe[1], probe[2])
        if ref then
            local okh, html = pcall(doc.getHTMLFromXPointer, doc, ref, 0, true)
            if okh and html and html ~= "" then
                local bs, ba = M.blockAyahId(html)
                local conv = (bs == probe[1] and ba == probe[2])
                    and "start" or "end"
                quran._anchor_conv = conv
                logger.info("quran.koplugin: anchor convention", conv)
                return conv
            end
        end
    end
    return "end"  -- unknown: keep the historical rule; retry next call
end

--- Book-space ayah range visible on the current page: first = the
-- detected top ayah, last = the last ayah whose anchor still sits on
-- this page (an anchor here means that ayah starts or ends here, i.e.
-- is visible — correct for both anchor conventions). The primary path
-- compares anchors against the NEXT page's start xpointer in DOM order —
-- immune to CRE's lazy-pagination clamp, which makes page-number
-- comparison (the fallback) overshoot near the render frontier (same
-- reason findAyahForPage prefers DOM order). Returns surah, first,
-- last — first/last nil for anchorless books.
function M.visibleAyahRange(quran)
    local doc = quran.ui and quran.ui.document
    local pageno = doc and doc.getCurrentPage and doc:getCurrentPage()
    if not pageno then return nil end
    local surah, first = M.findAyahForPage(quran, pageno)
    if not surah then return nil end
    if not first then return surah end
    local last = first
    local count = quran.bookAyahCount and quran:bookAyahCount(surah) or 0
    local hi = math.min(first + 40, count)

    -- DOM-order path: anchor before the next page's start → on this page
    if doc.getPageXPointer and doc.compareXPointers and doc.getXPointer then
        local okn, next_xp = pcall(doc.getPageXPointer, doc, pageno + 1)
        local okc, cur = pcall(doc.getXPointer, doc)
        local prefix = okc and cur and M.fragPrefix(cur) or nil
        if okn and next_xp then
            local dom_ok = true
            for a = first + 1, hi do
                local ref = anchorXP(surah, a, prefix)
                local okx, cmp = pcall(doc.compareXPointers, doc, ref, next_xp)
                if not okx or not cmp then
                    dom_ok = a > first + 1  -- engine rejected the ref: only
                    break                   -- trust what already compared
                end
                if cmp <= 0 then break end  -- anchor at/after next page start
                last = a
            end
            if dom_ok then
                if last > first and M.anchorConvention(quran) == "start" then
                    -- start-anchored: the last candidate can be the block
                    -- that OPENS the next page (its element compares
                    -- before that page's first text node). Page numbers
                    -- only ever EXCLUDE here, so the lazy-pagination
                    -- clamp cannot widen the range.
                    local okp, pl = pcall(doc.getPageFromXPointer, doc,
                        anchorXP(surah, last, prefix))
                    if okp and pl and pl > pageno then last = last - 1 end
                end
                return surah, first, last
            end
            last = first
        end
    end

    -- Fallback: page-number comparison (may overshoot at the frontier)
    for a = first + 1, hi do
        local p = M.resolveAnchorPage(quran, surah, a)
        if not p or p > pageno then break end
        last = a
    end
    return surah, first, last
end

local function currentPosition(quran)
    local doc = quran.ui and quran.ui.document
    if not doc or not doc.getCurrentPage then return nil end
    local pageno = doc:getCurrentPage()
    if not pageno then return nil end
    return M.findAyahForPage(quran, pageno)
end

local function notifyWarn(text)
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{ icon = "notice-warning", text = text })
end

-- What a tile does, shown at a hold on it: KOReader's information box,
-- never the warning sign (a description is not a fault)
local function describe(text)
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{ text = text })
end

-- A text of several sentences: one sentence on a line (as Setup's texts)
local function sentences(...)
    return table.concat({ ... }, "\n")
end

-- ---------------------------------------------------------------------
-- D-R4-10: quick surah/ayah navigator (owner shape call 2026-07-26 —
-- two picker columns, surah left / ayah right). Bookless-capable: the
-- go-to routes through the openBookAt seam like the browser's gotoAyah.
-- ---------------------------------------------------------------------

--- Surah labels for the navigator's left column, in the script the status
-- bar writes the surah's name in: surah_display, and with "auto" the
-- script of the juz format (main.lua _buildDisplayString), with the bar's
-- defaults and its list of Arabic formats (quran_settings.lua).
function M.gotoSurahLabels(quran)
    local QS = require("quran_settings")
    local fmt = QS.read(quran.settings, "surah_display")
    local arabic = fmt == "arabic" or fmt == "arabic_with_surat"
        or (fmt == "auto"
            and QS.ARABIC_JUZ[QS.read(quran.settings, "juz_display")] == true)
    local labels = {}
    for s = 1, 114 do
        local name = arabic and quran.surahNameArabic and quran:surahNameArabic(s)
            or quran:surahName(s)
        labels[s] = s .. " · " .. (name or "")
    end
    return labels
end

--- The jump itself: in a Quran book = the pending-jump consumer's page
-- resolution (riwayah-converting, Hafs in); anywhere else = the
-- preferred-book seam (opens the book, then jumps).
function M.gotoAyahGo(quran, surah, ayah)
    if quran._is_quran_book and quran._gotoAyahInBook then
        quran:_gotoAyahInBook(surah, ayah)
    elseif quran.openBookAt then
        quran:openBookAt(surah, ayah)
    end
end

-- Overridable for the harness: the real widget (quran_goto.lua) only
-- constructs under the full KOReader stack (_panelDialogClass precedent).
function M._gotoDialogClass(quran)
    local ok, cls = pcall(dofile, (quran.path or "") .. "/quran_goto.lua")
    if ok and cls then return cls end
end

--- opts.before_go: optional, run when Go is pressed, before the jump (the
-- Quran home closes itself there, so that the book shows the place)
function M.showGotoAyah(quran, opts)
    local before_go = opts and opts.before_go
    local counts = quran._hafsCounts and quran:_hafsCounts()
    if not counts then return end
    local s, a
    if quran._is_quran_book then
        -- Prefill = the first visible ayah, converted to Hafs numbering.
        -- The dialog and its Go are Hafs-numbered (D8); the position
        -- comes back in the BOOK's numbering. Unconverted, a Warsh book
        -- opened the dialog on its own number and Go read it as Hafs,
        -- landing an ayah early in the surahs where the two differ.
        s, a = currentPosition(quran)
        if s and a and quran._warshToHafs then
            a = quran:_warshToHafs(s, a)
        end
    end
    local Dlg = M._gotoDialogClass(quran)
    if not Dlg then return end
    local dialog = Dlg:new{
        title_text = _("Go to ayah"),
        labels = M.gotoSurahLabels(quran),
        counts = counts,
        surah = s or 1,
        ayah = a or 1,
        callback = function(surah, ayah)
            if before_go then before_go() end
            M.gotoAyahGo(quran, surah, ayah)
        end,
        close_callback = function() quran._goto_dialog = nil end,
    }
    quran._goto_dialog = dialog
    UIManager:show(dialog)
end

-- ---------------------------------------------------------------------
-- Installed-resource detection (the "app-like" layer: the panel offers
-- exactly what the user has installed, each opening directly)
-- ---------------------------------------------------------------------

--- Classify a StarDict bookname into a Quran resource kind.
-- Ayah-keyed kinds (panel-openable): tafsir, asbab, irab, overview.
-- Word-keyed kinds (surface via word long-press, not the panel): word,
-- grammar. Unknown/non-Quran dicts return nil.
function M.classifyDict(name)
    if not name then return nil end
    if name:find("Word%-by%-Word") then return "word" end
    if name == "Quran Grammar" or name == "Quran Grammar (Lite)" then return "grammar" end
    if name:find("I'rab", 1, true) then return "irab" end
    if name:find("Asbab", 1, true) then return "asbab" end
    if name:find("Surah Overview", 1, true) then return "overview" end
    if name:find("Tafsir", 1, true) or name:find("Tafseer", 1, true)
        or name:find("Bayan ul Quran", 1, true)
        or name:find("Fi Zilal", 1, true)
        or name:find("Ma'ariful", 1, true)
        or name:find("Tazkir", 1, true) then
        return "tafsir"
    end
    return nil
end

--- Scan the enabled dictionaries and bucket the Quran resources.
-- Returns { tafsir = {name, ...}, grammar = name?, grammar_all = {...},
-- asbab = name?, irab = name?, ... }. res.grammar is RESOLVED (owner G3
-- decision 2026-07-18): the "preferred_grammar" setting wins when that
-- dict is installed; otherwise the fullest analysis ("Quran Grammar" =
-- combined) beats Lite — never the silent last-enumerated-wins it was.
function M.detectResources(quran)
    local dict = quran.ui and quran.ui.dictionary
    local names = dict and dict.enabled_dict_names or {}
    local res = { tafsir = {}, grammar_all = {}, overview_all = {} }
    for _, name in ipairs(names) do
        local kind = M.classifyDict(name)
        if kind == "tafsir" then
            table.insert(res.tafsir, name)
        elseif kind == "grammar" then
            table.insert(res.grammar_all, name)
        elseif kind == "overview" then
            -- all languages collected (the overview ring / shelf spec);
            -- res.overview stays the single resolved name (first wins)
            table.insert(res.overview_all, name)
            res.overview = res.overview or name
        elseif kind then
            res[kind] = name
        end
    end
    if #res.grammar_all > 0 then
        local preferred = quran.settings
            and quran.settings:readSetting("preferred_grammar")
        for _, name in ipairs(res.grammar_all) do
            if name == preferred then res.grammar = name break end
        end
        if not res.grammar then
            for _, name in ipairs(res.grammar_all) do
                if name == "Quran Grammar" then res.grammar = name break end
            end
        end
        res.grammar = res.grammar or res.grammar_all[1]
    end
    return res
end

-- ---------------------------------------------------------------------
-- ND-25 P1/P2: kind-partitioned result rings + per-shelf order.
-- The popup ring is OUR kind concept, not sdcv's shared-key accident:
-- an ayah lookup swipes within ONE resource kind (tafsir↔tafsir,
-- grammar↔grammar); crossing kinds is an explicit button (owner
-- sign-off 2026-07-27). Order/visibility inside a ring comes from a
-- per-shelf organizer (the ND-19 _surf* machinery), never from
-- KOReader's global dicts_order — stock lookups keep the global order.
-- ---------------------------------------------------------------------

-- Which kind an UNSCOPED ("auto") ayah lookup lands on when several are
-- installed — the generic ayah-gesture popup opens the first present.
M.KIND_RING_ORDER = { "tafsir", "grammar", "irab", "asbab", "overview" }

local KIND_LABELS = {
    tafsir = _("Tafsir"),
    grammar = _("Grammar"),
    irab = _("I'rab"),
    asbab = _("Asbab al-Nuzul"),
    overview = _("Surah overview"),
}

--- Installed booknames of one shelf, list-shaped even for the
-- single-member kinds (irab/asbab).
local function shelfMembers(quran, kind)
    local res = M.detectResources(quran)
    if kind == "tafsir" then return res.tafsir end
    if kind == "grammar" then return res.grammar_all end
    if kind == "overview" then return res.overview_all end
    local one = res[kind]
    return one and { one } or {}
end

--- Organizer spec for one dictionary shelf (the _surf* machinery).
-- Ids/labels are the booknames themselves; the default order seeds the
-- resolved preference first (preferred_tafsir; G3-resolved grammar), so
-- an untouched organizer matches today's behavior exactly.
function M.dictShelfSpec(quran, kind)
    return {
        prefix = "quran_dictord_" .. kind,
        title = (KIND_LABELS[kind] or kind) .. " " .. _("dictionaries"),
        default = function(q)
            local names = shelfMembers(q, kind)
            local head
            if kind == "grammar" then
                head = M.detectResources(q).grammar
            elseif kind == "tafsir" then
                head = q.settings and q.settings:readSetting("preferred_tafsir")
            end
            local out = {}
            for _, n in ipairs(names) do
                if n ~= head then out[#out + 1] = n end
            end
            for _, n in ipairs(names) do
                if n == head then table.insert(out, 1, n) break end
            end
            return out
        end,
        labels = function(q)
            local l = {}
            for _, n in ipairs(shelfMembers(q, kind)) do l[n] = n end
            return l
        end,
    }
end

--- Ordered VISIBLE booknames for a kind: the organizer's order with the
-- hidden ones dropped. Without usable settings (bookless mocks), the
-- spec default (installed, preferred first).
function M.dictRingVisible(quran, kind)
    local spec = M.dictShelfSpec(quran, kind)
    if not (quran and quran.settings and quran.settings.nilOrTrue) then
        return spec.default(quran)
    end
    local out = {}
    for _, id in ipairs(M._surfOrder(quran, spec)) do
        if M._surfEnabled(quran, spec, id) then out[#out + 1] = id end
    end
    return out
end

--- ND-25 P1: scope one showDict result ring to a single resource kind
-- and apply the per-shelf order/visibility. results = the
-- DictQuickLookup result array ({ dict = bookname, ... }); kind = a
-- classifyDict kind, or "auto" (resolve to the first KIND_RING_ORDER
-- kind present in the results); visible_for(kind) -> ordered visible
-- bookname list (nil = no order/visibility filter). Returns the scoped
-- array (never empty) plus the resolved kind, or nil when nothing
-- survives — the caller keeps the FULL ring (fallback, least surprise).
function M.scopeResults(results, kind, visible_for)
    if not results or #results == 0 then return end
    if kind == "auto" or not kind then
        kind = nil
        for _, k in ipairs(M.KIND_RING_ORDER) do
            for _, r in ipairs(results) do
                if M.classifyDict(r.dict) == k then kind = k break end
            end
            if kind then break end
        end
        if not kind then return end
    end
    local kept = {}
    for _, r in ipairs(results) do
        if M.classifyDict(r.dict) == kind then kept[#kept + 1] = r end
    end
    if #kept == 0 then return end
    local visible = visible_for and visible_for(kind)
    if visible then
        local ordered = {}
        for _, name in ipairs(visible) do
            for _, r in ipairs(kept) do
                if r.dict == name then ordered[#ordered + 1] = r end
            end
        end
        if #ordered == 0 then return end
        kept = ordered
    end
    return kept, kind
end

--- Within-kind switch picker (the Reader's kind-aware Switch): lists
-- the kind's other visible dicts; on_pick(bookname). Returns false
-- when there is nothing to switch to.
function M.showShelfPicker(quran, kind, current_dict, on_pick)
    local ButtonDialog = require("ui/widget/buttondialog")
    local buttons = {}
    for _, name in ipairs(M.dictRingVisible(quran, kind)) do
        if name ~= current_dict then
            buttons[#buttons + 1] = { {
                text = name,
                callback = function()
                    UIManager:close(quran._shelf_picker)
                    quran._shelf_picker = nil
                    on_pick(name)
                end,
            } }
        end
    end
    if #buttons == 0 then return false end
    quran._shelf_picker = ButtonDialog:new{ buttons = buttons }
    UIManager:show(quran._shelf_picker)
    return true
end

--- The cross-kind door (ND-25 partition): lists the OTHER installed
-- ayah-keyed kinds (overview is surah-keyed, so it stays out);
-- on_pick(kind, bookname) gets the kind's first visible dict. Returns
-- false (with a notice) when nothing else is installed.
function M.showKindChooser(quran, current_kind, on_pick)
    local ButtonDialog = require("ui/widget/buttondialog")
    local buttons = {}
    for _, kind in ipairs(M.KIND_RING_ORDER) do
        if kind ~= current_kind and kind ~= "overview" then
            local names = M.dictRingVisible(quran, kind)
            local dict = names and names[1]
            if dict then
                buttons[#buttons + 1] = { {
                    text = KIND_LABELS[kind],
                    callback = function()
                        UIManager:close(quran._kind_chooser)
                        quran._kind_chooser = nil
                        on_pick(kind, dict)
                    end,
                } }
            end
        end
    end
    if #buttons == 0 then
        local Notification = require("ui/widget/notification")
        UIManager:show(Notification:new{
            text = _("No other ayah resources installed."),
        })
        return false
    end
    quran._kind_chooser = ButtonDialog:new{ buttons = buttons }
    UIManager:show(quran._kind_chooser)
    return true
end

-- ---------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------

--- Open the ayah-keyed dictionary popup (all matching resources) for the
-- current position. Dictionaries are Hafs-keyed; Warsh books carry
-- Warsh-numbered anchors, so convert before the lookup.
function M.openAyahLookup(quran)
    local surah, ayah = currentPosition(quran)
    if not surah then
        notifyWarn(_("Could not determine the current position."))
        return
    end
    local hafs_ayah = quran:_warshToHafs(surah, ayah or 1)
    quran:openAyahPopup(surah, hafs_ayah)
end

--- Open the current ayah directly in ONE dictionary (panel resource
-- buttons). Sets the one-shot result filter consumed by the showDict
-- patch in main.lua; if that dictionary has no entry for the ayah (e.g.
-- sparse asbab), the popup falls back to all matching resources.
function M.openAyahIn(quran, dict_name)
    local surah, ayah = currentPosition(quran)
    if not surah then
        notifyWarn(_("Could not determine the current position."))
        return
    end
    local hafs_ayah = quran:_warshToHafs(surah, ayah or 1)
    quran._dict_first_name = dict_name
    quran:openAyahPopup(surah, hafs_ayah)
end

--- Open the surah-overview popup for the current surah.
function M.openSurahOverview(quran)
    local surah = currentPosition(quran)
    if not surah then
        notifyWarn(_("Could not determine the current surah."))
        return
    end
    -- Unified reading system (owner 2026-07-12): every sustained surface
    -- opens in the full-screen Reader when the headless fetch exists;
    -- the popup stays the pre-rawSdcv fallback. D-R3-2: Simple mode /
    -- a per-item override routes straight to the popup.
    local use_reader = not (quran._openTargetFor
        and quran:_openTargetFor("overview") == "popup")
    local res = M.detectResources(quran)
    local reader = quran._readerModule and quran:_readerModule()
    local opened = use_reader and reader and reader.showOverview
        and res.overview
        and quran.canReaderTafsir and quran:canReaderTafsir()
        and reader.showOverview(quran, surah, { dict = res.overview })
    if not opened then
        quran:openSurahOverviewPopup(surah)
    end
end

--- Toggle the header overlay bar (mirrors the menu toggle).
function M.toggleHeader(quran)
    local on = quran.settings:isTrue("show_header_overlay")
    quran.settings:saveSetting("show_header_overlay", not on)
    quran._header_overlay_enabled = not on
    quran.settings:flush()
    if quran.ui and quran.ui.view then
        UIManager:setDirty(quran.ui.view, "ui")
    end
    -- switched on: a top margin too small for the bar is offered a raise
    if not on and quran._askHeaderMargin then
        quran:_askHeaderMargin()
    end
end

--- Toggle the juz line in the status-bar footer (mirrors the menu toggle).
function M.toggleJuzFooter(quran)
    local on = quran.settings:nilOrTrue("show_juz_in_footer")
    quran.settings:saveSetting("show_juz_in_footer", not on)
    quran.settings:flush()
    -- The status-bar content func is registered for the whole book (see
    -- onReaderReady), so toggling the juz item just flips the setting and
    -- repaints the footer — no register/unregister, no reopen needed.
    quran:_refreshFooter()
end

-- ---------------------------------------------------------------------
-- The quick panel — a koassistant-style Quick Settings panel: a
-- TitledButtonDialog (gear icon + close X in the title bar) whose 2-per-row
-- grid is built from an ORDERED, per-item ENABLE-able registry. The gear
-- opens "Panel items" (a fullscreen sort/enable/disable organizer) and
-- "Align buttons" (left ↔ centered), exactly like koassistant's QS panel.
-- ---------------------------------------------------------------------

local CHECK_PREFIX = "\226\156\147 "   -- "✓ " (organizer + chip prefix)
local ARROW_UP = "\226\134\145"        -- ↑
local ARROW_DOWN = "\226\134\147"      -- ↓

-- TitledButtonDialog: a ButtonDialog-shaped popup with a TitleBar carrying a
-- left gear icon and a right close-X (ported from the owner's koassistant
-- fork so both plugins' panels feel the same). Built lazily on first open
-- (needs the widget stack) and cached; the harness overrides
-- M._panelDialogClass to capture the spec instead.
local TitledButtonDialog
local function buildTitledButtonDialogClass()
    local FocusManager = require("ui/widget/focusmanager")
    local ButtonTable = require("ui/widget/buttontable")
    local TitleBar = require("ui/widget/titlebar")
    local Blitbuffer = require("ffi/blitbuffer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local MovableContainer = require("ui/widget/container/movablecontainer")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local Geom = require("ui/geometry")
    local GestureRange = require("ui/gesturerange")
    local Size = require("ui/size")
    local Font = require("ui/font")
    local util = require("util")
    local Device = require("device")
    local Screen = Device.screen

    local Dlg = FocusManager:extend{}

    function Dlg:init()
        if not self.width then
            self.width = math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.9)
        end
        if Device:hasKeys() then
            local back_group = util.tableDeepCopy(Device.input.group.Back)
            if Device:hasFewKeys() then
                table.insert(back_group, "Left")
            else
                table.insert(back_group, "Menu")
            end
            self.key_events.Close = { { back_group } }
        end
        if Device:isTouchDevice() then
            self.ges_events.TapClose = {
                GestureRange:new{ ges = "tap",
                    range = Geom:new{ x = 0, y = 0,
                        w = Screen:getWidth(), h = Screen:getHeight() } },
            }
        end
        local content_width = self.width - 2 * Size.border.window - 2 * Size.padding.button
        self.button_table = ButtonTable:new{
            buttons = self.buttons, width = content_width, show_parent = self,
        }
        local bt_width = self.button_table:getSize().w
        self.title_bar = TitleBar:new{
            width = bt_width, title = self.title or "",
            title_face = Font:getFace("infofont"),
            left_icon = self.left_icon or "appbar.settings",
            left_icon_tap_callback = self.left_icon_tap_callback or function() end,
            close_callback = function() self:onClose() end,
            with_bottom_line = true, bottom_line_color = Blitbuffer.COLOR_GRAY,
            show_parent = self,
        }
        local titlebar = self.title_bar
        local max_height = Screen:getHeight() - 2 * Size.padding.buttontable
            - 2 * Size.margin.default - titlebar:getSize().h
        local content
        if self.button_table:getSize().h > max_height then
            local ScrollableContainer = require("ui/widget/container/scrollablecontainer")
            local VerticalSpan = require("ui/widget/verticalspan")
            self.button_table:setupGridScrollBehaviour()
            local grid = self.button_table:getStepScrollGrid()
            local row_h = grid[1].bottom + 1 - grid[1].top
            max_height = row_h * math.floor(max_height / row_h)
            self.cropping_widget = ScrollableContainer:new{
                dimen = Geom:new{ w = bt_width + ScrollableContainer:getScrollbarWidth(),
                    h = max_height },
                show_parent = self, step_scroll_grid = grid, self.button_table,
            }
            content = VerticalGroup:new{
                VerticalSpan:new{ width = Size.padding.buttontable },
                self.cropping_widget,
                VerticalSpan:new{ width = Size.padding.buttontable },
            }
        else
            content = self.button_table
        end
        self.movable = MovableContainer:new{
            FrameContainer:new{
                background = Blitbuffer.COLOR_WHITE, bordersize = Size.border.window,
                radius = Size.radius.window, padding = Size.padding.button,
                padding_top = 0, padding_bottom = 0,
                VerticalGroup:new{ titlebar, content },
            },
        }
        self.layout = self.button_table.layout
        self.button_table.layout = nil
        self[1] = CenterContainer:new{ dimen = Screen:getSize(), self.movable }
    end
    function Dlg:onShow()
        UIManager:setDirty(self, function() return "ui", self.movable.dimen end)
    end
    function Dlg:onCloseWidget()
        UIManager:setDirty(nil, function() return "flashui", self.movable.dimen end)
    end
    function Dlg:onClose()
        if self.close_callback then self.close_callback() end
        UIManager:close(self)
        return true
    end
    function Dlg:onTapClose(_arg, ges)
        if ges.pos:notIntersectWith(self.movable.dimen) then self:onClose() end
        return true
    end
    function Dlg:paintTo(...)
        FocusManager.paintTo(self, ...)
        self.dimen = self.movable.dimen
    end
    return Dlg
end

--- The panel dialog class (cached). Overridden by the harness to a
--- spec-capturing stub. quran is unused at runtime (module-level cache).
function M._panelDialogClass(_quran)
    if not TitledButtonDialog then
        TitledButtonDialog = buildTitledButtonDialogClass()
    end
    return TitledButtonDialog
end

-- Canonical panel item order. Book and bookless items share one list; each
-- item's available(ctx) decides where it actually renders. Mark layers are
-- spliced in from the marks module so the order can't drift from LAYERS.
local PANEL_ORDER_HEAD = {
    "open_book", "this_surah", "goto_ayah", "surah_overview", "search",
    "browser", "library_assets", "header_bar", "juz_footer",
    "minimal_popups",
}
local PANEL_ORDER_TAIL = { "theme_headings", "more_settings" }

function M._panelDefaultOrder(quran)
    local order = {}
    for _, id in ipairs(PANEL_ORDER_HEAD) do order[#order + 1] = id end
    local marks = quran._marksModule and quran:_marksModule()
    if marks and marks.LAYERS then
        for _, l in ipairs(marks.LAYERS) do order[#order + 1] = "mark_" .. l.key end
    end
    for _, id in ipairs(PANEL_ORDER_TAIL) do order[#order + 1] = id end
    return order
end

-- ---------------------------------------------------------------------
-- Generic ordered/toggleable item-surface machinery (ND-19): the quick
-- panel AND the ayah card share it. spec = { prefix (settings key
-- prefix), title (organizer title), default(quran) -> id list,
-- labels(quran) -> { [id] = label } }. Persisted state per surface:
-- <prefix>_order (id list) + <prefix>_show_<id> (nilOrTrue).
-- ---------------------------------------------------------------------

-- Stored order reconciled with the current default: keep known ids in the
-- stored sequence, drop ids no longer defined, and put an id that is new
-- since the order was stored at its place in the default order: right
-- after the nearest id before it there (first, when none of those is in
-- the order), so a new tile stands beside its neighbours, not at the end.
function M._surfOrder(quran, spec)
    local default = spec.default(quran)
    local stored = quran.settings and quran.settings:readSetting(spec.prefix .. "_order")
    if type(stored) ~= "table" then return default end
    local known = {}
    for _, id in ipairs(default) do known[id] = true end
    local seen, order = {}, {}
    for _, id in ipairs(stored) do
        if known[id] and not seen[id] then order[#order + 1] = id; seen[id] = true end
    end
    for i, id in ipairs(default) do
        if not seen[id] then
            local at = 1
            for j = i - 1, 1, -1 do
                if seen[default[j]] then
                    for k, x in ipairs(order) do
                        if x == default[j] then at = k + 1 break end
                    end
                    break
                end
            end
            table.insert(order, at, id)
            seen[id] = true
        end
    end
    return order
end

function M._surfEnabled(quran, spec, id)
    return quran.settings:nilOrTrue(spec.prefix .. "_show_" .. id)
end

function M._surfToggle(quran, spec, id)
    quran.settings:saveSetting(spec.prefix .. "_show_" .. id,
        not M._surfEnabled(quran, spec, id))
    quran.settings:flush()
end

function M._surfMove(quran, spec, id, dir)
    local order = M._surfOrder(quran, spec)
    for i, x in ipairs(order) do
        if x == id then
            local j = (dir == "up") and (i - 1) or (i + 1)
            if j >= 1 and j <= #order then
                order[i], order[j] = order[j], order[i]
                quran.settings:saveSetting(spec.prefix .. "_order", order)
                quran.settings:flush()
            end
            return
        end
    end
end

function M._surfReset(quran, spec)
    quran.settings:delSetting(spec.prefix .. "_order")
    for _, id in ipairs(spec.default(quran)) do
        quran.settings:delSetting(spec.prefix .. "_show_" .. id)
    end
    quran.settings:flush()
end

-- The quick panel's spec (the original surface; wrappers below keep the
-- harness-pinned _panel* API stable).
function M._panelSpec(quran)
    return {
        prefix = "quran_panel",
        title = _("Quick panel items"),
        default = M._panelDefaultOrder,
        labels = function(q)
            local labels = {}
            for id, s in pairs(M._panelRegistry(q)) do labels[id] = s.label end
            return labels
        end,
        notes = M._panelNotes,
    }
end

--- The organizer's mark for each tile that shows only at some times, read
-- from the tile's own available(ctx): asked in a book with and without the
-- qul data package, and with no book open. A tile shown in all three has
-- no mark. The marks are short: a row of the organizer is one line, and
-- a longer mark was cut off on a real screen.
function M._panelNotes(quran)
    local with_qul, without_qul = { has_qul = true }, { has_qul = false }
    local no_book = { bookless = true }
    local notes = {}
    for id, s in pairs(M._panelRegistry(quran)) do
        local a, b, c = s.available(with_qul), s.available(without_qul), s.available(no_book)
        if not (a and b and c) then
            if a and b then
                notes[id] = _("in a book")
            elseif a then
                notes[id] = _("qul data package")
            elseif c then
                notes[id] = _("no book open")
            end
        end
    end
    return notes
end

function M._panelOrder(quran)
    return M._surfOrder(quran, M._panelSpec(quran))
end

function M._panelEnabled(quran, id)
    return M._surfEnabled(quran, M._panelSpec(quran), id)
end

function M._panelToggleEnabled(quran, id)
    M._surfToggle(quran, M._panelSpec(quran), id)
end

function M._panelMove(quran, id, dir)
    M._surfMove(quran, M._panelSpec(quran), id, dir)
end

-- Default LEFT-aligned, like koassistant's QS panel (toggle -> centered).
function M._panelLeftAlign(quran)
    return quran.settings:nilOrTrue("quran_panel_left_align")
end

function M._panelResetItems(quran)
    M._surfReset(quran, M._panelSpec(quran))
end

-- id -> { label, available(ctx), build(quran, ctx, H) -> button-def or nil }.
-- Rebuilt per open (cheap); mark specs read their labels from the marks
-- module. H = { close_then, toggle_then, chip, notifyWarn, describe,
-- sentences, currentPosition }. Every tile holds to its description
-- (H.describe); H.notifyWarn is for a fault.
function M._panelRegistry(quran)
    local reg = {}
    local function inBook(ctx) return not ctx.bookless end
    local function always() return true end
    local function needsQul(ctx) return not ctx.bookless and ctx.has_qul end

    reg.open_book = { label = _("Open Quran book"),
        available = function(ctx) return ctx.bookless end,
        build = function(q, _ctx, H)
            return { text = _("Open Quran book") .. " \226\134\146",
                callback = H.close_then(function()
                    if q.openBookAt then q:openBookAt() end
                end),
                hold_callback = function()
                    H.describe(H.sentences(_("Open your preferred Quran book."),
                        _("Connections and go-to land there.")))
                end }
        end }

    reg.this_surah = { label = _("This surah"), available = inBook,
        build = function(q, _ctx, H)
            return { text = _("This surah") .. " \226\134\146",
                callback = H.close_then(function()
                    local s = H.currentPosition(q)
                    M.showBrowser(q, function(browser)
                        if s then
                            local sub_items, sub_title = browser:buildSurahItems(s)
                            browser:navigateForward(sub_title, sub_items)
                        end
                    end)
                end),
                hold_callback = function()
                    H.describe(_("This surah in the Explorer: go to it, overview, ayah list."))
                end }
        end }

    -- Row text "Read surah overview" (owner 2026-07-25, rides F31): the
    -- panel row is an action; the settings-list label stays the noun.
    -- D-R4-10 (owner 2026-07-26): the quick navigator, one tap from the
    -- panel; bookless routes through the open-book seam.
    reg.goto_ayah = { label = _("Go to ayah"), available = always,
        build = function(q, _ctx, H)
            return { text = _("Go to ayah"),
                callback = H.close_then(function() M.showGotoAyah(q) end),
                hold_callback = function()
                    H.describe(H.sentences(_("Pick a surah and ayah and jump there."),
                        _("Opens your Quran book first if needed.")))
                end }
        end }

    reg.surah_overview = { label = _("Surah overview"), available = inBook,
        build = function(q, _ctx, H)
            return { text = _("Read surah overview"),
                callback = H.close_then(function() M.openSurahOverview(q) end),
                hold_callback = function()
                    H.describe(_("The overview of this surah, from a surah-overview dictionary."))
                end }
        end }

    reg.search = { label = _("Search"), available = always,
        build = function(q, _ctx, H)
            return { text = _("Search"),
                callback = H.close_then(function()
                    M.showBrowser(q, function(browser) browser:showGlobalSearch() end)
                end),
                hold_callback = function()
                    H.describe(_("Search Quran text, topics, themes and roots."))
                end }
        end }

    reg.browser = { label = _("Explorer"), available = always,
        build = function(q, _ctx, H)
            return { text = _("Explorer"),
                callback = H.close_then(function() M.showBrowser(q) end),
                hold_callback = function()
                    H.describe(_("Browse surahs, juz, topics, resources, and search in one window."))
                end }
        end }

    reg.library_assets = { label = _("Library & assets"),
        available = function(ctx) return ctx.bookless end,
        build = function(q, _ctx, H)
            return { text = _("Library & assets"),
                callback = H.close_then(function()
                    M.showBrowser(q, function(browser)
                        local assets = browser:assetsModule()
                        if assets then assets.showLibrary(browser) end
                    end)
                end),
                hold_callback = function()
                    H.describe(_("Install dictionaries, data packages, and Quran books."))
                end }
        end }

    reg.header_bar = { label = _("Header bar"), available = inBook,
        build = function(q, _ctx, H)
            return { text = H.chip(q.settings:isTrue("show_header_overlay"), _("Header bar")),
                callback = H.toggle_then(function() M.toggleHeader(q) end),
                hold_callback = function()
                    -- the first sentence of the menu's "Show header bar"
                    H.describe(_("Shows surah name (left) and juz info (right) at the top of the page, drawn inside the book's top margin."))
                end }
        end }

    reg.juz_footer = { label = _("Juz in footer"), available = inBook,
        build = function(q, _ctx, H)
            return { text = H.chip(q.settings:nilOrTrue("show_juz_in_footer"), _("Juz in footer")),
                callback = H.toggle_then(function() M.toggleJuzFooter(q) end),
                hold_callback = function()
                    -- the menu's "Show juz in status bar"
                    H.describe(H.sentences(_("Shows the current juz in the footer status bar."),
                        _("Requires 'External content' to be enabled in Status bar settings (top menu → gear icon → Status bar → Status bar items → toggle 'External content').")))
                end }
        end }

    reg.minimal_popups = { label = _("Minimal popups"), available = inBook,
        build = function(q, _ctx, H)
            return { text = H.chip(q.settings:isTrue("quran_simple_mode"), _("Minimal popups")),
                callback = H.toggle_then(function()
                    q.settings:saveSetting("quran_simple_mode",
                        not q.settings:isTrue("quran_simple_mode"))
                    q.settings:flush()
                end),
                hold_callback = function()
                    H.describe(H.sentences(_("Minimal popups: ayah resources open in the quick dictionary popup by default instead of full-screen reading windows."),
                        _("Everything stays reachable.")))
                end }
        end }

    reg.theme_headings = { label = _("Theme headings"), available = needsQul,
        build = function(q, _ctx, H)
            local bands = q._bandsModule and q:_bandsModule()
            if not bands then return nil end
            return { text = H.chip(bands.enabled(q), _("Theme headings")),
                callback = H.toggle_then(function()
                    local ok, err = bands.setEnabled(q, not bands.enabled(q))
                    if not ok and err then H.notifyWarn(err) end
                end),
                hold_callback = function()
                    H.describe(_("Theme headings between ayah groups, Clear-Quran style (re-renders the book when toggled)."))
                end }
        end }

    reg.more_settings = { label = _("More settings…"), available = always,
        build = function(q, _ctx, H)
            return { text = _("More settings…"),
                callback = H.close_then(function()
                    if q.showSettingsMenu then q:showSettingsMenu() end
                end),
                hold_callback = function()
                    H.describe(_("All Quran settings, same menu as the top menu bar entry."))
                end }
        end }

    -- Mark layers (labels from the marks module; render only with qul).
    local marks = quran._marksModule and quran:_marksModule()
    if marks and marks.LAYERS then
        for _li, l in ipairs(marks.LAYERS) do
            local key = l.key
            local label = _("Mark") .. " " .. l.label:lower()
            reg["mark_" .. key] = { label = label, available = needsQul,
                build = function(q, _ctx, H)
                    return { text = H.chip(marks.enabled(q, key), label),
                        callback = H.toggle_then(function()
                            marks.setEnabled(q, key, not marks.enabled(q, key))
                        end),
                        hold_callback = function()
                            -- the menu's "In-book marking"
                            H.describe(H.sentences(_("Mark ayahs on the page by connection layer: repeated phrases (mutashabihat), themes, similar ayahs."),
                                _("View-only: nothing is saved into your annotations.")))
                        end }
                end }
        end
    end

    return reg
end

function M.showQuickPanel(quran)
    -- ⑤C: bookless (the FileManager instance) gets a launcher shape; only a
    -- non-Quran BOOK refuses (inert there, like gestures).
    local bookless = not (quran.ui and quran.ui.document)
    if not quran._is_quran_book and not bookless then
        notifyWarn(_("Quick panel is only available in a Quran book."))
        return
    end

    local ctx = { bookless = bookless }
    local surah, ayah
    if not bookless then
        surah, ayah = currentPosition(quran)
        ctx.surah, ctx.ayah = surah, ayah
        local qul = quran._qulModule and quran:_qulModule()
        ctx.has_qul = (qul and qul.ensureDb and qul.ensureDb(quran)) and true or false
    end

    local title = _("Quran quick panel")
    if surah then
        local name = quran:surahName(surah) or ("Surah " .. surah)
        if ayah then
            -- visible RANGE, not just the first ayah (owner 2026-07-26
            -- round 7: the position reads as a page = a span of ayahs)
            local _rs, r1, r2 = M.visibleAyahRange(quran)
            if r1 and r2 and r2 > r1 then
                title = string.format("%s  %d:%d\226\128\147%d",
                    name, surah, r1, r2)
            else
                title = string.format("%s  %d:%d", name, surah, ayah)
            end
        else
            title = name
        end
        local juz = quran:_getCurrentJuz()
        if juz then title = title .. MIDDOT .. _("Juz") .. " " .. juz end
    end

    local dialog
    local function close_then(fn)
        return function()
            UIManager:close(dialog)
            quran._quick_panel_dialog = nil
            fn()
        end
    end
    local function toggle_then(fn)
        return function()
            fn()
            UIManager:close(dialog)
            quran._quick_panel_dialog = nil
            M.showQuickPanel(quran)   -- reopen with fresh chip states
        end
    end
    local function chip(on, label) return (on and CHECK or "") .. label end
    local H = { close_then = close_then, toggle_then = toggle_then, chip = chip,
        notifyWarn = notifyWarn, describe = describe, sentences = sentences,
        currentPosition = currentPosition }

    local left_align = M._panelLeftAlign(quran)
    local reg = M._panelRegistry(quran)
    local flat = {}
    for _, id in ipairs(M._panelOrder(quran)) do
        local spec = reg[id]
        if spec and spec.available(ctx) and M._panelEnabled(quran, id) then
            local btn = spec.build(quran, ctx, H)
            if btn then
                btn.font_bold = false
                if left_align then btn.align = "left" end
                flat[#flat + 1] = btn
            end
        end
    end
    -- Everything hidden/unavailable -> keep a single door to settings.
    if #flat == 0 then
        flat[1] = { text = _("More settings…"), font_bold = false,
            align = left_align and "left" or nil,
            callback = close_then(function()
                if quran.showSettingsMenu then quran:showSettingsMenu() end
            end),
            -- the More settings tile's description
            hold_callback = function()
                describe(_("All Quran settings, same menu as the top menu bar entry."))
            end }
    end

    -- 2-per-row grid; center a lone last cell when left-aligned (koassistant).
    local buttons = {}
    for i = 1, #flat, 2 do
        if flat[i + 1] then buttons[#buttons + 1] = { flat[i], flat[i + 1] }
        else buttons[#buttons + 1] = { flat[i] } end
    end
    if left_align and #buttons > 0 and #buttons[#buttons] == 1 then
        buttons[#buttons][1].align = "center"
    end

    local Dlg = M._panelDialogClass(quran)
    if Dlg then
        dialog = Dlg:new{
            title = title,
            buttons = buttons,
            left_icon_tap_callback = function() M._showPanelGear(quran, dialog, ctx) end,
            close_callback = function() quran._quick_panel_dialog = nil end,
        }
    else
        -- Defensive fallback (widget stack unavailable): plain centered dialog.
        local ButtonDialog = require("ui/widget/buttondialog")
        dialog = ButtonDialog:new{ title = title, title_align = "center",
            buttons = buttons,
            tap_close_callback = function() quran._quick_panel_dialog = nil end }
    end
    quran._quick_panel_dialog = dialog
    UIManager:show(dialog)
end

--- Gear menu (anchored under the title-bar gear): the organizer + align.
function M._showPanelGear(quran, dialog, ctx)
    local ButtonDialog = require("ui/widget/buttondialog")
    local left_align = M._panelLeftAlign(quran)
    local gear
    gear = ButtonDialog:new{
        shrink_unneeded_width = true,
        anchor = function()
            return dialog.title_bar.left_button.image.dimen, true
        end,
        buttons = {
            {{ text = _("Panel items"), align = "left", callback = function()
                UIManager:close(gear)
                UIManager:close(dialog)
                quran._quick_panel_dialog = nil
                M._showPanelOrganizer(quran, function() M.showQuickPanel(quran) end)
            end }},
            {{ text = left_align and (_("Align buttons") .. " " .. "\226\156\147")
                        or _("Align buttons"),
               align = "left", callback = function()
                UIManager:close(gear)
                quran.settings:saveSetting("quran_panel_left_align", not left_align)
                quran.settings:flush()
                UIManager:close(dialog)
                quran._quick_panel_dialog = nil
                M.showQuickPanel(quran)
            end }},
            -- what a tap and a hold do here (koassistant's "How to Use
            -- This Panel"); the panel stays open beneath
            {{ text = _("How to use this panel"), align = "left", callback = function()
                UIManager:close(gear)
                describe(M.panelHelpText())
            end }},
        },
    }
    UIManager:show(gear)
end

--- How the quick panel is used, one sentence on a line (the gear's row
--- "How to use this panel").
function M.panelHelpText()
    return sentences(
        _("Tap a tile to open what it names, or to switch it on or off."),
        _("A switch shows ✓ while it is on."),
        _("Hold a tile to read what it does."),
        _("Panel items: which tiles show, and in what order."),
        _("Some tiles show only in a book, only with no book open, or only with the qul data package."),
        _("Align buttons: the tiles on the left (✓), or centered."))
end

--- Organizer rows: dim help line + one row per item ("✓/  " + [pos] + label).
-- Tap toggles visibility; hold reorders. Shows ALL items (both contexts), so
-- ordering is unambiguous — availability only gates the surface itself.
function M._surfMenuItems(quran, spec, bold_id)
    local labels = spec.labels(quran)
    local notes = spec.notes and spec.notes(quran) or {}
    local items = { { text = _("✓ = shown   ·   Tap = toggle   ·   Hold = move   ·   \226\152\176 = reset"),
        dim = true, callback = function() end } }
    local count = 0
    for pos, id in ipairs(M._surfOrder(quran, spec)) do
        local on = M._surfEnabled(quran, spec, id)
        if on then count = count + 1 end
        items[#items + 1] = {
            text = (on and CHECK_PREFIX or "  ") .. "[" .. pos .. "] " .. (labels[id] or id)
                .. (notes[id] and (" (" .. notes[id] .. ")") or ""),
            item_id = id, position = pos, bold = (id == bold_id),
            callback = function()
                M._surfToggle(quran, spec, id)
                UIManager:nextTick(function() M._refreshSurfOrganizer(quran, spec) end)
            end,
        }
    end
    return items, count
end

function M._refreshSurfOrganizer(quran, spec, bold_id)
    local menu = quran._surf_organizers and quran._surf_organizers[spec.prefix]
    if not menu then return end
    local items, count = M._surfMenuItems(quran, spec, bold_id)
    menu:switchItemTable(spec.title .. " (" .. count .. ")", items, -1)
end

-- Hold options: persistent ↑/↓ to reorder (koassistant's showOrderItemOptions).
function M._showSurfOrderOptions(quran, spec, id, index)
    local order = M._surfOrder(quran, spec)
    local total = #order
    if total <= 1 then return end
    local ButtonDialog = require("ui/widget/buttondialog")
    local dlg
    local function reshow()
        M._refreshSurfOrganizer(quran, spec, id)
        for i, x in ipairs(M._surfOrder(quran, spec)) do
            if x == id then M._showSurfOrderOptions(quran, spec, id, i); break end
        end
    end
    dlg = ButtonDialog:new{
        shrink_unneeded_width = true,
        buttons = { {
            { text = ARROW_UP, enabled = index > 1, callback = function()
                M._surfMove(quran, spec, id, "up")
                UIManager:close(dlg)
                reshow()
            end },
            { text = ARROW_DOWN, enabled = index < total, callback = function()
                M._surfMove(quran, spec, id, "down")
                UIManager:close(dlg)
                reshow()
            end },
        } },
        tap_close_callback = function() M._refreshSurfOrganizer(quran, spec) end,
    }
    UIManager:show(dlg)
end

--- The fullscreen sort/enable/disable organizer for a surface's items.
function M.showSurfOrganizer(quran, spec, on_close)
    local Menu = require("ui/widget/menu")
    local Screen = require("device").screen
    local items, count = M._surfMenuItems(quran, spec)
    local menu
    menu = Menu:new{
        title = spec.title .. " (" .. count .. ")",
        title_bar_left_icon = "appbar.menu",
        onLeftButtonTap = function()
            local ButtonDialog = require("ui/widget/buttondialog")
            local reset_dialog
            reset_dialog = ButtonDialog:new{
                shrink_unneeded_width = true,
                buttons = { {
                    { text = _("Reset to defaults"), align = "left", callback = function()
                        UIManager:close(reset_dialog)
                        M._askSurfReset(quran, spec)
                    end },
                } },
            }
            UIManager:show(reset_dialog)
        end,
        item_table = items,
        is_borderless = true,
        is_popout = false,
        covers_fullscreen = true,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        close_callback = function()
            -- let go of the handle: a refresh after the close finds nothing
            if quran._surf_organizers and quran._surf_organizers[spec.prefix] == menu then
                quran._surf_organizers[spec.prefix] = nil
            end
            if on_close then on_close() end
        end,
    }
    menu.onMenuSelect = function(_self, item)
        if item and item.callback then item.callback() end
        return true
    end
    menu.onMenuHold = function(_self, item)
        if item and item.item_id then
            M._refreshSurfOrganizer(quran, spec, item.item_id)  -- bold the held row
            M._showSurfOrderOptions(quran, spec, item.item_id, item.position)
        end
        return true
    end
    -- one handle per surface (the panel's, the card's, each dictionary
    -- shelf's), so one organizer never refreshes another
    quran._surf_organizers = quran._surf_organizers or {}
    quran._surf_organizers[spec.prefix] = menu
    UIManager:show(menu)
end

--- The question before a reset: nothing changes unless the reader says so.
function M._askSurfReset(quran, spec)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = sentences(_("Reset to defaults?"),
            _("All items show again, in the default order.")),
        ok_text = _("Reset"),
        ok_callback = function()
            M._surfReset(quran, spec)
            M._refreshSurfOrganizer(quran, spec)
        end,
    })
end

--- The panel organizer (wrapper — the gear and harness ride this name).
function M._showPanelOrganizer(quran, on_close)
    M.showSurfOrganizer(quran, M._panelSpec(quran), on_close)
end

return M
