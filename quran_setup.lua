--[[--
quran_setup.lua: the setup checks. Each check can say whether it is done
and can do it, so the same code serves an automatic check, a row in the
Setup menu and, later, a guided first run (the shape of KOAssistant's
setup wizard: steps that know whether they are already set up).

Check 1, the book style guard (2026-11-11).

Our books need KOReader's "Embedded Style" and "Embedded Fonts" switched
on: the Quran text is only correct in the book's own font, and the layout
lives in the book's own stylesheet. KOReader has both on out of the box,
but a reader can make "off" the default for new books (a long-press in
the bottom menu). A Quran book opened for the first time then shows a
fallback font and a broken layout, while books opened earlier keep their
own saved "on" (found by the owner, 2026-11-10).

What the guard does, once per book:
  * Before the book is loaded (from the plugin's init, and again from
    KOReader's DocSettingsLoad event): if the book would open with the
    style or the fonts off and it is one of ours, both are set to on in
    the book's own settings. The first page is then already right and
    nothing is drawn twice. A book KOReader has opened before is
    recognised by the identity tag in its saved metadata; any other by a
    look at the package file inside the EPUB file ("One of ours", below).
  * After the book is ready (ReaderReady): one of our books that could
    not be recognised that early is fixed now and opened again, so that
    KOReader builds its pages with the style on from the start.
  * Either way the reader is told once, and the book gets a mark in its
    own settings. From then on the guard never touches that book: a
    later manual "off" is the reader's choice.

The font weight (2026-11-19). The Quran fonts have one weight. With a font
weight other than 0, KOReader calculates thinner or thicker lines, and a
reader can make such a weight the default for new books (found by the
owner: a default of -1/2 made every new Quran book look thin and broken,
while books opened earlier kept their own 0). So, in the same step and
under the same rules: a Quran book that has no weight of its own yet and
would take such a default gets the weight 0 in its own settings, and the
reader is told. A weight the book already has saved is never touched: it
may be the reader's choice for that book. The Setup menu shows the open
book's weight and sets it to 0 on a tap.

The margins (2026-11-20). Two things are painted over the page, inside its
margins, and KOReader keeps no room for either:
  * the plugin's top bar (main.lua, _drawHeaderOverlay), at the top edge
    of the screen. At KOReader's stock top margin (15) the bar's text and
    the first line of a Quran book touch. KOReader does keep room for its
    own status bar at the bottom: it adds the bar's height to the bottom
    margin. The margin that holds the bar is the bar's height plus
    KOReader's medium margin, and it grows with the bar's font size.
  * KOReader's page numbers in the margin ("Show stable page numbers in
    margin", ReaderPageMap). Each is a white box that reaches from the
    screen's edge as far as the side margin less one space, but never
    less far than one digit and one space. So at a narrow side margin the
    box reaches into the text (4 dots at the stock 10 on a 1072x1448
    screen at 300 dpi, label font 14), and our Arabic text also puts ink
    a few dots past its own edge (up to 4 measured). The margin that holds
    the box is KOReader's smallest label: one digit with a space on each
    side (16 there), so that the box stands one space from the text, as
    KOReader lays it out at every wider margin.
So, in the same step and under the same rules: while the top bar is on, a
Quran book with no top margin of its own that would take one too small
for the bar gets the one that holds it; while the page numbers would be
shown in its margin, a Quran book with no side margins of its own that
would take sides too small for them gets both sides raised (a larger side
is kept). This happens only before the book is loaded, so the book is
laid out once, with the new margins: changing a margin after loading lays
the whole book out again (the reason an automatic top margin was removed
in July). A book the plugin cannot recognise that early is left as it
is. A margin the book already has saved is never touched. When the reader
switches the bar on or gives it a new font size and the open book's top
margin is too small, the plugin asks once (with the guard's switch on).
The Setup menu shows the open book's margins and sets what they need on a
tap, with one layout.

The page turns (2026-11-21). KOReader turns pages left to right unless
its switch "Invert page turn taps and swipes" is on; it never reads the
book's own direction (ours say right to left). A book takes its own saved
switch, else the reader's default, and a mirrored (right-to-left)
interface turns the taps round once more (ReaderView). So, in the same
step and under the same rules: a Quran book with no switch of its own
that would turn its pages left to right gets the value that turns them
right to left, in its own settings. No layout is involved. The check
after loading does the same through KOReader's own event. A switch the
book already has saved (every book KOReader has opened has one) is never
touched. The Setup menu shows the open book's page turns and switches
them on a tap.

The notes (2026-12-02). A book's notes stand in a part of their own that
the book marks as outside its reading order. KOReader counts that part's
pages among the book's pages and turns into it after the last surah, unless
its switch "Hide non-linear fragments" is on (off in a fresh KOReader). A
book takes its own saved switch, else the reader's default, when its
settings are read, before it is laid out. So, in the same step and under
the same rules: a Quran book that has such a part (its package file
says so: an entry of its reading order marked linear="no"), has no switch
of its own and would count its notes among its pages gets the switch on,
in its own settings. A book without notes is not touched for it. This
happens before the book is loaded, so the book is laid out once. The notes
stay reachable through a note's mark and through their entry in the
contents list. A switch the book already has saved (every book KOReader
has opened has one) is never touched.
In an OPEN book the Setup row does what KOReader's own menu row does
(since 2026-12-03; until then the row saved the switch and opened the book
again at once): it sends KOReader's event for the switch
(ToggleHideNonlinear). That event starts a new layout of the book, and in
KOReader's default mode of partial renderings KOReader goes through steps
of its own (ReaderRolling's rerendering automation): the part on the
screen is laid out at once; once its menus are closed the whole book is
laid out in a background process; and when the reader has been idle for
some seconds KOReader opens the book again by itself. Until that reload
the document's page caches are as they were. Measured in the real app (the
stable release 2026.07.1 and a newer build), both ways: for that time the
status bar keeps the old page count, whichever way the switch went; a page
turn at the end of the last surah follows at once when the switch went
off, and still goes on into the notes when it went on; after KOReader's
own reload (8 to 9 seconds after the event on a fast machine; the
background layout takes as long as a first opening of the book) everything
agrees. That is a passing state, as KOReader means it, not a fault of
KOReader's, and the reader can go on reading meanwhile. The row carries
KOReader's name for the switch and reads the switch, as the tick of
KOReader's own row does, so that the two rows always say the same. KOReader
uses the switch only in page view with one page on the screen, and not
while the reader's own hidden parts of the book ("Custom hidden flows")
are in use: its own row is greyed then, and a tap on the plugin's row says
why and changes nothing.
The check after loading sets the switch only where it opens the book again
anyway (the style off: the switch is saved for that opening); otherwise a
book the plugin cannot recognise early keeps its notes as they are. "Set
this book up again" saves the switch with everything else it sets and
opens the book again once.

The page numbers of the print (2026-12-02). Our books carry the pages of
their printed mushaf; KOReader calls them "Stable page numbers" and has two
switches per book: use them wherever a page number is shown, and show them
in the margin. Two rows of the Setup menu switch them for the open book,
the way KOReader's own menu rows do. After the margin's row is switched
on, the plugin asks once when the side margins are too small for the
numbers.
Since 2026-12-03 the guard switches the second one on for a NEW Quran book
of ours ("Show stable page numbers in margin"): the number of the mushaf's
page stands in the margin where that page starts. Only for a book whose
file carries such a page list (its contents file says so), with no switch
of its own, and while the reader's default is not on already. It is set
before the book is loaded, together with the side margins the numbers
need, so the book is laid out once. Never into margins that cannot hold
the numbers: not where the book has side margins of its own that are too
small (they are the reader's), and not where what the numbers need cannot
be worked out. And not for a reader who has KOReader count the pages of
every new book out by a number of characters in place of the book's own
page numbers (or for a book that has such a count saved): the numbers in
the margin would not be the mushaf's. And not for a reader who has
KOReader ask about a new book's page numbers itself: its question is left
to be asked. KOReader itself writes the reader's
default into a book's settings when it first reads them, so after loading
a new book cannot be told from one whose reader chose: the check after
loading leaves the numbers alone, and "Set this book up again" offers them
on the reader's tap. The other switch ("Use stable page numbers") is never
set by the guard.

The notice (2026-11-21) is a short list: one line for each thing that was
done (under the page turns' line, where the next page is), and two closing
sentences, each on a line of its own. A line that is one of KOReader's own
switches carries KOReader's name for it, as its menu writes it ("Hide
non-linear fragments", "Show stable page numbers in margin"; 2026-12-03),
so that a reader finds the same words in KOReader's menu.

The words (2026-12-03). A row of the Setup menu that is a switch of
KOReader's carries KOReader's name for it, and where that name is one of
KOReader's own menu texts it is taken through KOReader's translations. A
help text, a notice and a question hold one sentence on a line. The
question of "Set this book up again" is a list like the notice, in a box
as wide as the notice's, so that each line of the list stands on one line
of the screen (KOReader's usual question box holds about 31 letters on a
line, too few for the names of KOReader's switches).

"One of ours" is quran_book.lua's answer (2026-12-11), narrower than the
plugin's book detection: a book with our identity tag, or a book from
before the tag whose package file has the subject "Quran" and the
publisher "quran-ebook". Before loading, a book KOReader has opened
before is known by the tag it saved; any other is looked into. After
loading, the plugin's detection has the answer. Another publisher's
Quran, and a book that merely mentions the Quran in its subject or
description, are left to their reader.

The guard only ever switches the style and the fonts ON, sets an
inherited weight to 0, raises inherited margins that are too small, sets
inherited left-to-right page turns to right to left, keeps inherited
notes out of the page count and shows the mushaf's page numbers in the
margin, only in the book's own settings, and never changes the reader's
defaults. The guard never lowers a margin.

"Set this book up again" (Setup menu, 2026-11-21) does for the open Quran
book what the guard does for a new one, as things are now: style and
fonts on, font weight 0, the margins a new book would get now (the
reader's default margins, raised for the top bar and for KOReader's page
numbers), page turns right to left, the notes outside the page count, the
mushaf's page numbers in the margin. It also lowers a
margin that is larger than that, because the reader asked for it. It
lists what it would change and asks first; everything is applied with one
layout (or one reopening, when the style was off). The bottom margin is
not touched.

Check 2, gestures: the screen lives in quran_gestures.lua; this file only
gives it a row in the Setup menu.

The fonts of the note popup (quran_popupfont.lua) have their switch here
too.

Note popups (2026-11-21): KOReader's "Show footnotes in popup" is one
switch for the whole reader, and it is off in a fresh KOReader: a tap on
a note mark then jumps to the book's notes page. The Quran books keep a
translation or their notes in that popup. So while a Quran book is open,
a tap or a swipe on a link may open KOReader's own note popup whatever
that switch says (M.notePopup; main.lua's patch on KOReader's link
function asks it). The reader's switch is never written, other books are
not touched, and a row here turns this off.
GPL-3.0.
]]

local logger = require("logger")
local _ = require("gettext")

local M = {}

--- The words of Setup that a reader sees in its notice, its questions and
--- the rows of its menu, through KOReader's translations, in one place:
--- the texts below are built from them, and a check in the real app reads
--- them to compare what it sees with the plugin's own words (the lines of
--- each text and their order it keeps itself, so a line that goes missing
--- still shows). A new word that such a check compares with goes here.
--- KOReader's own names for its switches stay where they are used: they
--- are KOReader's words, not the plugin's.
function M.words()
    return {
        -- the notice after a new book was set up (noticeText)
        notice_head = _("The Quran plugin set this book up:"),
        notice_style = _("style and fonts: on (your default: off)"),
        notice_weight = _("font weight: 0 (your default: %s)"),
        notice_top = _("top margin: %d, for the top bar"),
        notice_sides = _("side margins: %s, for the page numbers"),
        turns_line = _("page turns: right to left"),
        notice_once = _("The plugin does this once per book."),
        notice_change = _("Change anything in Quran menu > Setup."),
        -- where the next page is, under the page turns' line (turnsHint)
        hint_both = _("(next page: tap left or swipe right)"),
        hint_tap = _("(next page: tap left)"),
        hint_swipe = _("(next page: swipe right)"),
        -- a switch of KOReader's with its state, by KOReader's own name
        switch_on = _("%s: on"),
        switch_off = _("%s: off"),
        switch_none = _("%s: none"),
        -- two side margins that differ (pairWords)
        pair = _("%d and %d"),
        -- the questions to raise a margin (askTopMargin, askSideMargins)
        top_needs = _("The top bar needs more room."),
        top_ask = _("Top margin: %s?"),
        sides_needs = _("Page numbers need more room."),
        sides_ask = _("Side margins: %s?"),
        layout_again = _("KOReader lays the book out again."),
        set_one = _("Set %d"),
        set_pair = _("Set %s"),
        leave_it = _("Leave it"),
        leave_them = _("Leave them"),
        -- "Set this book up again": what it would change, its button, or
        -- that nothing is to do (changesText, askSetUpAgain)
        again_head = _("Set up as a new Quran book:"),
        again_style = _("style and fonts: on"),
        again_weight = _("font weight: %s"),
        again_top = _("top margin: %s"),
        again_sides = _("side margins: %s"),
        again_set = _("Set up"),
        again_done = _("This book is set up as a new Quran book would be."),
        nothing = _("Nothing to do."),
        -- a tap on the margins row with nothing to set (nothingToDo)
        bar_off = _("The top bar is off."),
        top_holds = _("The top margin holds the top bar."),
        numbers_off = _("The page numbers in the margin are off."),
        sides_hold = _("The side margins hold the page numbers."),
        -- the margins row (marginWords)
        margins_row = _("Margins: top %s, %s"),
        sides_same = _("sides %s"),
        sides_two = _("left %s, right %s"),
        -- the rows of the Setup menu
        row_style_closed = _("Embedded style and fonts (open a Quran book)"),
        row_style_on = _("Embedded style and fonts: on"),
        row_style_off = _("Embedded style and fonts: off (tap to switch on)"),
        row_weight_closed = _("Font weight (open a Quran book)"),
        row_weight_zero = _("Font weight: 0"),
        row_weight = _("Font weight: %s (tap to set 0)"),
        row_margins_closed = _("Margins (open a Quran book)"),
        row_turns_rtl = _("Page turns: right to left"),
        row_turns_ltr = _("Page turns: left to right"),
        row_turns_closed = _("Page turns (open a Quran book)"),
        single_page = _("This only works in single-page mode."),
        row_again = _("Set this book up again"),
        row_again_closed = _("Set this book up again (open a Quran book)"),
        row_auto = _("Set up new Quran books automatically"),
        row_popups = _("Popups: Arabic, Bengali and Hindi in their own fonts"),
    }
end

-- [style-guard] pure helpers; the harness extracts this block by its
-- markers and runs it without KOReader, so keep it free of upvalues.

-- KOReader's own per-book keys for the two switches (0 = off, 1 = on)
local STYLE_KEY = "copt_embedded_css"
local FONTS_KEY = "copt_embedded_fonts"
-- KOReader's per-book key for the font weight: a step away from the
-- font's own weight (0 = as drawn)
local WEIGHT_KEY = "copt_font_base_weight"
-- KOReader's per-book keys for the margins: the top one, the side ones as
-- a pair { left, right }, and "Sync T/B Margins" (0 = off, 1 = on)
local TOP_KEY = "copt_t_page_margin"
local SIDES_KEY = "copt_h_page_margins"
local SYNC_KEY = "copt_sync_t_b_page_margins"
-- KOReader's key for the page numbers in the margin: in the book's
-- settings once it has been opened, else the reader's default
local LABELS_KEY = "pagemap_show_page_labels"
-- Room between the top bar and the first line, in KOReader's margin
-- units: its "medium" margin, the room it keeps at the sides by default
local BAR_ROOM = 10
-- The largest margin KOReader's margin menu offers
local MARGIN_MAX = 140
-- KOReader's per-book key for "Invert page turn taps and swipes" (true:
-- the pages turn the other way round), saved with every book it opens;
-- the reader's default has the same name
local TURNS_KEY = "inverse_reading_order"
-- KOReader's per-book key for "Hide non-linear fragments" (true: the parts
-- of a book outside its reading order, in our books the notes, are not
-- counted as pages and no page turn enters them), saved with every book it
-- opens; the reader's default has the same name
local NOTES_KEY = "hide_nonlinear_flows"
-- KOReader's key for using the page numbers of the print wherever it
-- shows a page number ("Use stable page numbers"): in the book's settings
-- once it has been opened, else the reader's default
local PAGES_KEY = "pagemap_use_page_labels"
-- Our mark in the book's own settings: the guard has seen this book
local FLAG = "quran_style_guard"

-- The value a switch will have when the book opens: the book's own saved
-- value, else the reader's default, else KOReader's stock value (on).
local function effective(saved, default)
    if saved ~= nil then return saved end
    if default ~= nil then return default end
    return 1
end

local function styleOn(css, fonts)
    return css == 1 and fonts == 1
end

-- The font weight a book would INHERIT: the reader's default, when the
-- book has no weight of its own saved and the default is a number other
-- than 0. nil when there is nothing to do. A weight saved in the book is
-- the book's own (a book opened before keeps it) and is never changed.
local function inheritedWeight(saved, default)
    if saved ~= nil then return nil end
    if type(default) == "number" and default ~= 0 then return default end
    return nil
end

-- A weight as the reader sees it in a sentence: "-0.5", "+1"
local function weightText(w)
    return string.format("%+g", w)
end

-- The smallest margin (KOReader's units, 0 to MARGIN_MAX) that is at
-- least `need` screen dots wide; `scale` turns a margin into screen dots
-- the way KOReader does (Screen:scaleBySize). MARGIN_MAX when none is.
local function smallestMargin(need, scale)
    for m = 0, MARGIN_MAX do
        if scale(m) >= need then return m end
    end
    return MARGIN_MAX
end

-- The top margin that holds the top bar and the room below it. `bar_h`
-- is the bar's height in screen dots.
local function fitTop(bar_h, scale)
    return smallestMargin(bar_h + scale(BAR_ROOM), scale)
end

-- How far KOReader's page number in the margin reaches from the screen's
-- edge (ReaderPageMap, updateVisibleLabels), at a side margin of
-- `margin_px` dots, with the label font's space and digit widths: as far
-- as the margin less one space, but at least one digit and one space (its
-- smallest label is a digit with a space on each side; the space at the
-- screen's edge stays blank, the rest is a white box). Returns that reach
-- and how far it goes into the text (0 when it stays in the margin).
local function labelBox(margin_px, space_w, digit_w)
    local width = math.max(margin_px, 2 * space_w + digit_w) - space_w
    return width, math.max(0, width - margin_px)
end

-- The side margin that holds that box one space away from the text, the
-- way KOReader lays it out at every margin at least as wide as its
-- smallest label.
local function fitSide(space_w, digit_w, scale)
    return smallestMargin(2 * space_w + digit_w, scale)
end

-- The top margin a book would INHERIT, when it is too small for the bar:
-- the reader's default, else KOReader's stock value. nil when there is
-- nothing to do: the book has a margin of its own saved, the bar is off
-- (`fit` nil), or the margin it would take already holds the bar.
local function inheritedTop(saved, default, stock, fit)
    if saved ~= nil or fit == nil then return nil end
    local m = (type(default) == "number") and default or stock
    if type(m) == "number" and m < fit then return m end
    return nil
end

-- A pair of side margins as KOReader keeps them ({ left, right }), as a
-- table of its own; nil for anything else
local function marginPair(v)
    if type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" then
        return { v[1], v[2] }
    end
    return nil
end

-- Both sides raised to at least `fit`; a larger side is kept
local function raisedSides(pair, fit)
    return { math.max(pair[1], fit), math.max(pair[2], fit) }
end

local function sameSides(a, b)
    a, b = marginPair(a), marginPair(b)
    return a ~= nil and b ~= nil and a[1] == b[1] and a[2] == b[2]
end

-- The side margins a book would INHERIT, when one of them is too small
-- for the page numbers: the reader's default pair, else KOReader's stock
-- pair. nil when there is nothing to do: the book has its own saved, the
-- page numbers are off (`fit` nil), or both sides already hold them.
local function inheritedSides(saved, default, stock, fit)
    if saved ~= nil or fit == nil then return nil end
    local pair = marginPair(default) or marginPair(stock)
    if pair and (pair[1] < fit or pair[2] < fit) then return pair end
    return nil
end

-- Will a book show KOReader's page numbers in its margin? The book's own
-- setting first, else the reader's default (ReaderPageMap:onReadSettings).
local function labelsOn(saved, default)
    if saved ~= nil then return saved == true end
    return default == true
end

-- The page numbers in the margin a book would INHERIT as off: true (the
-- value to save). nil when there is nothing to do: the book has a switch
-- of its own saved (KOReader writes one into every book it opens), or the
-- reader's default (`default`, true: on) shows them already. Whether the
-- book CARRIES page numbers of a print is in its file, which the caller
-- reads.
local function inheritedLabels(saved, default)
    if saved ~= nil then return nil end
    if default == true then return nil end
    return true
end

-- What the Setup row would set for an open book: the top margin (nil:
-- keep it) and the side margins (nil: keep them). `fit_top` is nil when
-- the bar is off, `fit_side` when no page numbers are shown. Only ever
-- raised.
local function marginPlan(top, fit_top, sides, fit_side)
    local t
    if fit_top ~= nil and type(top) == "number" and top < fit_top then t = fit_top end
    local s
    sides = marginPair(sides)
    if fit_side ~= nil and sides and (sides[1] < fit_side or sides[2] < fit_side) then
        s = raisedSides(sides, fit_side)
    end
    return t, s
end

-- Do the pages turn right to left? They do when KOReader's switch
-- ("Invert page turn taps and swipes") differs from the interface's
-- direction: a mirrored (right-to-left) interface turns the taps round
-- already (ReaderView:getTapZones). `inverse` and `mirrored` are KOReader's
-- two values; anything but true counts as off.
local function rtlTurns(inverse, mirrored)
    return (inverse == true) ~= (mirrored == true)
end

-- The value of KOReader's switch that turns the pages right to left
-- (`rtl` true) or left to right, in an interface that is mirrored or not
local function turnsValue(rtl, mirrored)
    return (rtl == true) ~= (mirrored == true)
end

-- The switch a book would INHERIT, when it turns the pages left to right:
-- the value that turns them right to left. nil when there is nothing to
-- do: the book has a switch of its own saved (KOReader saves one with
-- every book it opens), or the reader's default (`default`, true: on)
-- already turns them right to left.
local function inheritedTurns(saved, default, mirrored)
    if saved ~= nil then return nil end
    if rtlTurns(default, mirrored) then return nil end
    return turnsValue(true, mirrored)
end

-- The notes switch a book would INHERIT, when it would count its notes
-- among its pages: true (the value to save). nil when there is nothing to
-- do: the book has a switch of its own saved (KOReader saves one with
-- every book it opens), or the reader's default (`default`, true: on)
-- already keeps the notes out of the page count.
local function inheritedNotes(saved, default)
    if saved ~= nil then return nil end
    if default == true then return nil end
    return true
end

-- What a NEW Quran book would get now, the way the guard sets one up:
-- style and fonts on, font weight 0, the reader's default top margin (else
-- KOReader's stock one) raised to what the top bar needs while it is on
-- (`fit_top`), the reader's default side margins (else the stock pair)
-- raised where KOReader's page numbers in the margin are shown and need
-- more (`fit_side`: what they need, nil for a book that shows none and
-- would get none), page turns right to left, the notes outside the page
-- count, and the page numbers of the print in the margin.
-- o = { default_top, stock_top, fit_top, default_sides, stock_sides,
--       fit_side, mirrored }
-- Returns { css, fonts, weight, top, sides = { left, right }, inverse,
-- notes, labels } (top or sides nil when they cannot be known).
local function newBookSetup(o)
    local top = (type(o.default_top) == "number") and o.default_top or o.stock_top
    if type(top) ~= "number" then top = nil end
    if top ~= nil and o.fit_top ~= nil and top < o.fit_top then top = o.fit_top end
    local sides = marginPair(o.default_sides) or marginPair(o.stock_sides)
    if sides and o.fit_side ~= nil then sides = raisedSides(sides, o.fit_side) end
    return { css = 1, fonts = 1, weight = 0, top = top, sides = sides,
             inverse = turnsValue(true, o.mirrored), notes = true, labels = true }
end

-- What setting the open book up again would change: `now` = { css,
-- fonts, weight, top, sides = { left, right }, inverse, mirrored, notes,
-- labels } (the open book; `inverse` nil when unknown; `notes` its notes
-- switch, nil when the book has no notes or the switch cannot take effect
-- now; `labels` its page numbers in the margin, nil when the book carries
-- no page numbers of a print), `want` = newBookSetup(...).
-- Returns nil when nothing would change, else { style = true (style or
-- fonts off), weight = <the book's weight>, top = <now>, top_to = <new>,
-- sides = <now pair>, sides_to = <new pair>, turns = <the switch's new
-- value>, notes = true (the notes go out of the page count), labels = true
-- (the page numbers go into the margin), layout = true when KOReader lays
-- the book out again (everything but the page turns and the page numbers
-- does) }. A margin larger than a new book would get is lowered (the
-- reader asked for it).
local function setupChanges(now, want)
    local ch = {}
    if not styleOn(now.css, now.fonts) then ch.style = true end
    local w = (type(now.weight) == "number") and now.weight or 0
    if w ~= want.weight then ch.weight = w end
    if want.top ~= nil and type(now.top) == "number" and now.top ~= want.top then
        ch.top, ch.top_to = now.top, want.top
    end
    local s = marginPair(now.sides)
    if want.sides ~= nil and s ~= nil and not sameSides(s, want.sides) then
        ch.sides, ch.sides_to = s, { want.sides[1], want.sides[2] }
    end
    if now.inverse ~= nil and (now.inverse == true) ~= (want.inverse == true) then
        ch.turns = want.inverse == true
    end
    if now.notes == false and want.notes == true then ch.notes = true end
    if now.labels == false and want.labels == true then ch.labels = true end
    ch.layout = (ch.style or ch.weight ~= nil or ch.top ~= nil or ch.sides ~= nil or ch.notes) and true or nil
    if ch.layout == nil and ch.turns == nil and not ch.labels then return nil end
    return ch
end

-- KOReader switches "Sync T/B Margins" off when a reader gives the top and
-- bottom margins different values (ReaderTypeset). The value to save for
-- it after the top margin became `top`: 0, or nil to leave it.
local function syncAfter(sync, top, bottom)
    if sync == 1 and top ~= bottom then return 0 end
    return nil
end

-- (What a package file says about its book, and the way to it inside the
-- EPUB, are quran_book.lua's since 2026-12-11.)

-- Does a package file's reading order hold a part that stands outside it
-- (an entry of its spine marked linear="no")? In our books that part is
-- the notes.
local function spineHasNonLinear(opf)
    if type(opf) ~= "string" then return false end
    for item in opf:gmatch("<itemref[^>]*>") do
        if item:match('linear%s*=%s*"no"') or item:match("linear%s*=%s*'no'") then return true end
    end
    return false
end

-- The path of a book's contents file (the manifest's entry marked as the
-- navigation document), from its package file's text and that file's own
-- path inside the book. nil when there is none.
local function opfNavPath(opf, opf_path)
    if type(opf) ~= "string" then return nil end
    for item in opf:gmatch("<item%s[^>]*>") do
        local props = item:match('properties%s*=%s*"([^"]*)"') or item:match("properties%s*=%s*'([^']*)'")
        if props and (" " .. props .. " "):find(" nav ", 1, true) then
            local href = item:match('href%s*=%s*"([^"]+)"') or item:match("href%s*=%s*'([^']+)'")
            if not href then return nil end
            local dir = (type(opf_path) == "string") and opf_path:match("^(.*/)") or ""
            return dir .. href
        end
    end
    return nil
end

-- Does a contents file list the pages of a print (an EPUB page list)?
-- KOReader then has "Stable page numbers" of the publisher for the book.
local function navHasPageList(nav)
    if type(nav) ~= "string" then return false end
    return nav:find('epub:type%s*=%s*"page%-list"') ~= nil
        or nav:find("epub:type%s*=%s*'page%-list'") ~= nil
end

-- What to do before a book is loaded.
--   "skip": nothing (guard off, a paged document, a book seen before, or
--           a book that will open with both switches on, with no
--           inherited weight, margins or left-to-right page turns, and
--           with its notes outside the page count)
--   "fix":  one of ours and it would open with the style or fonts off,
--           with an inherited font weight, with inherited margins too
--           small for the top bar or for the page numbers in the margin,
--           with inherited left-to-right page turns, with its notes
--           counted among its pages by inheritance, or with the page
--           numbers of its print not in the margin by inheritance (whether
--           the book HAS notes, and whether it CARRIES such page numbers,
--           is in its file, which the caller reads: with neither, and
--           nothing else to fix, the caller leaves the book alone)
--   "peek": it would open that way, and whether it is ours is not known
--           yet: look inside the file
-- o = { guard_on, paged, flag, saved_css, saved_fonts, default_css,
--       default_fonts, saved_weight, default_weight, saved_top,
--       default_top, stock_top, fit_top, saved_sides, default_sides,
--       stock_sides, fit_side, saved_turns, default_turns, mirrored,
--       saved_notes, default_notes, saved_labels, default_labels, ours }
-- (`fit_side`: what the page numbers need where the book would show them
-- by its own switch or by the reader's default; nil otherwise. `ours`:
-- what the metadata KOReader saved for the book says (quran_book.lua,
-- savedVerdict): true ours, false not ours, nil not known without a look
-- inside the file, as for a book never opened.)
local function earlyPlan(o)
    if not o.guard_on or o.paged or o.flag ~= nil then return "skip" end
    if styleOn(effective(o.saved_css, o.default_css),
               effective(o.saved_fonts, o.default_fonts))
        and inheritedWeight(o.saved_weight, o.default_weight) == nil
        and inheritedTop(o.saved_top, o.default_top, o.stock_top, o.fit_top) == nil
        and inheritedSides(o.saved_sides, o.default_sides, o.stock_sides, o.fit_side) == nil
        and inheritedTurns(o.saved_turns, o.default_turns, o.mirrored) == nil
        and inheritedNotes(o.saved_notes, o.default_notes) == nil
        and inheritedLabels(o.saved_labels, o.default_labels) == nil then
        return "skip"
    end
    if o.ours ~= nil then
        return o.ours and "fix" or "skip"
    end
    return "peek"
end

-- What to do once the book is ready. `ours`: the plugin's detection knows
-- the open book as one of ours (main.lua's _our_book, from quran_book.lua).
--   "notice": the guard fixed this book (before loading, or before the
--             reopen it asked for): tell the reader, once
--   "mark":   one of ours, first meeting, both switches on: remember it
--   "weight": one of ours, first meeting, both switches on, but the book
--             took an inherited font weight: set it to 0 (no reopening),
--             and the page turns too when they need it
--   "turns":  the same, with only left-to-right page turns to set
--   "fix":    one of ours, first meeting, style or fonts off: switch on
--             and open the book again
--   "skip":   seen before, not ours, or the guard is off
-- `weight` = inheritedWeight(...) for the open book (nil: nothing to do),
-- `turns` = inheritedTurns(...) for it (nil: nothing to do). Notes inside
-- the page count are no reason for a plan: taking them out of an open book
-- means opening it again, and the plugin does not do that for them alone.
local function readyPlan(flag, css, fonts, guard_on, ours, weight, turns)
    if type(flag) == "table" and flag.notice then return "notice" end
    if flag ~= nil or not ours then return "skip" end
    if styleOn(css, fonts) then
        if weight ~= nil and guard_on then return "weight" end
        if turns ~= nil and guard_on then return "turns" end
        return "mark"
    end
    return guard_on and "fix" or "skip"
end

-- What the notice says: the style line, the weight line, the margin
-- lines, the page turns line, the notes line, the page numbers line, or
-- several. `flag` is the mark of a fixed book ({ style = true, weight =
-- <old>, top = <old>, top_to = <new>, sides = <old pair>, sides_to = <new
-- pair>, turns = true, notes = true, labels = true }); a mark from before
-- the weight was guarded names none of them and means the style.
-- `style_ok`, `weight_ok`, `top_ok`, `sides_ok`, `turns_ok`, `notes_ok`,
-- `labels_ok`: is it still true now? (For the notes: does the book have
-- notes at all, and are they outside its page count now. For the page
-- numbers: does the book show them in its margin now.)
local function noticeParts(flag, style_ok, weight_ok, top_ok, sides_ok, turns_ok, notes_ok, labels_ok)
    local style = flag.style
        or (flag.weight == nil and flag.top == nil and flag.sides == nil and not flag.turns
            and not flag.notes and not flag.labels)
    return (style and style_ok) and true or false,
        (flag.weight ~= nil and weight_ok) and flag.weight or nil,
        (flag.top ~= nil and flag.top_to ~= nil and top_ok) and flag.top or nil,
        (flag.sides ~= nil and flag.sides_to ~= nil and sides_ok) and flag.sides or nil,
        (flag.turns and turns_ok) and true or false,
        (flag.notes and notes_ok) and true or false,
        (flag.labels and labels_ok) and true or false
end
-- [/style-guard]

--- The guard's own switch (Setup menu); on unless the reader turned it off.
local function guardOn(quran)
    return not (quran.settings and quran.settings:isFalse("style_guard"))
end

--- The switch of the popups' fonts, note popup and dictionary popup alike
--- (quran_popupfont.lua reads the same setting at every popup); on unless
--- the reader turned it off.
local function popupFontsOn(quran)
    return not (quran.settings and quran.settings:isFalse("popup_script_fonts"))
end

--- The switch of the note popups in Quran books; on unless the reader
--- turned it off
local function notePopupsOn(quran)
    return not (quran.settings and quran.settings:isFalse("note_popups"))
end

--- Is the plugin's top bar on? (main.lua paints it; off unless the
--- reader switched it on)
local function barOn(quran)
    -- the same test as LuaSettings:isTrue
    return quran.settings ~= nil and quran.settings:readSetting("show_header_overlay") == true
end

--- Is KOReader's interface mirrored (a right-to-left language)? Then its
--- taps are turned round already. false when it cannot be read.
local function mirroredUI()
    local ok, BD = pcall(require, "ui/bidi")
    if not (ok and type(BD) == "table" and type(BD.mirroredUILayout) == "function") then return false end
    return BD.mirroredUILayout() == true
end

--- The reader's default for "Invert page turn taps and swipes", as
--- KOReader reads it (G_reader_settings:isTrue)
local function defaultTurns()
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    return G ~= nil and G:readSetting(TURNS_KEY) == true
end

--- The reader's default for "Hide non-linear fragments", as KOReader
--- reads it (G_reader_settings:isTrue)
local function defaultNotes()
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    return G ~= nil and G:readSetting(NOTES_KEY) == true
end

--- Where the next page is once the pages turn right to left: the line the
--- notice sets under the page turns' line. By a tap, while the reader's
--- page-turn taps are on the left and the right side of the screen
--- (KOReader's usual zones, or the reader's own "left and right" ones; with
--- zones at the top and the bottom the switch moves no tap), and by a
--- swipe; each only while the reader has not switched that way of turning
--- pages off ("Taps and gestures > Page turns"). nil when neither is left
--- to name, and on a device without a touch screen. Read without a
--- default, so that nothing is written into the reader's settings; a
--- setting that cannot be read counts as KOReader's usual one.
local function turnsHint()
    -- a device without a touch screen has neither taps nor swipes
    local ok_dev, touch = pcall(function() return require("device"):isTouchDevice() end)
    if ok_dev and touch == false then return nil end
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    local function read(key)
        local ok, value = pcall(function() return G:readSetting(key) end)
        if ok then return value end
        return nil
    end
    local zones = read("page_turns_tap_zones")
    local taps = read("page_turns_disable_tap") ~= true and zones ~= "top_bottom" and zones ~= "bottom_top"
    local swipes = read("page_turns_disable_swipe") ~= true
    local W = M.words()
    if taps and swipes then return W.hint_both end
    if taps then return W.hint_tap end
    if swipes then return W.hint_swipe end
    return nil
end

--- KOReader's stock value of a book option ("t_page_margin": 15,
--- "h_page_margins": { 10, 10 }, "sync_t_b_page_margins": 0), read from
--- its own table of options, so that a change there is followed.
--- `fallback` if it cannot be read.
local function stockOption(name, fallback)
    local ok, value = pcall(function()
        local options = require("ui/data/creoptions")
        for _i, tab in ipairs(options) do
            for _j, opt in ipairs(tab.options or {}) do
                if opt.name == name then return opt.default_value end
            end
        end
    end)
    if ok and value ~= nil then return value end
    return fallback
end

local function scaleBySize()
    local Screen = require("device").screen
    return function(m) return Screen:scaleBySize(m) end
end

--- The top margin that holds the top bar at its font size, on this
--- screen: nil when it cannot be worked out. The bar is a line of text
--- in KOReader's "cfont" at the bar's font size, painted at the top edge
--- (main.lua, _drawHeaderOverlay); its height is the height of that
--- face, as KOReader's TextWidget takes it.
function M.fittingTop(quran)
    local ok, fit = pcall(function()
        local Font = require("ui/font")
        local size = quran.settings:readSetting("header_font_size") or 13
        local face = Font:getFace("cfont", size)
        local bar_h = math.ceil((face.ftsize:getHeightAndAscender()))
        return fitTop(bar_h, scaleBySize())
    end)
    if ok and type(fit) == "number" then return fit end
    logger.info("quran.koplugin: style guard: no fitting top margin:", tostring(fit))
    return nil
end

-- KOReader's page-number module, when the reader has loaded it (it is
-- read, never loaded here)
local function pageMapClass()
    local PM = package.loaded["apps/reader/modules/readerpagemap"]
    return type(PM) == "table" and PM or nil
end

--- The font size of KOReader's page numbers in the margin: the open
--- book's, else the reader's setting, else KOReader's default (14).
function M.labelFontSize(quran)
    local pm = quran and quran.ui and quran.ui.pagemap
    if type(pm) == "table" and type(pm.label_font_size) == "number" then return pm.label_font_size end
    local G = rawget(_G, "G_reader_settings")
    local size = G and G:readSetting("pagemap_label_font_size")
    if type(size) == "number" then return size end
    local PM = pageMapClass()
    if PM and type(PM.label_default_font_size) == "number" then return PM.label_default_font_size end
    return 14
end

--- The side margin that holds KOReader's page numbers at their font size,
--- on this screen: nil when it cannot be worked out. The widths of a
--- space and of a digit are taken the way KOReader takes them
--- (ReaderPageMap:resetLayout).
function M.fittingSide(quran)
    local ok, fit = pcall(function()
        local Font = require("ui/font")
        local TextWidget = require("ui/widget/textwidget")
        local PM = pageMapClass()
        local face_name = (PM and type(PM.label_font_face) == "string") and PM.label_font_face or "ffont"
        local face = Font:getFace(face_name, M.labelFontSize(quran))
        local function width(text)
            local w = TextWidget:new{ text = text, face = face }
            local n = w:getWidth()
            w:free()
            return n
        end
        return fitSide(width(" "), width("8"), scaleBySize())
    end)
    if ok and type(fit) == "number" then return fit end
    logger.info("quran.koplugin: style guard: no fitting side margin:", tostring(fit))
    return nil
end

--- Does the open book show KOReader's page numbers in its margin?
local function labelsShown(quran)
    local pm = quran.ui and quran.ui.pagemap
    return type(pm) == "table" and pm.has_pagemap == true and pm.show_page_labels == true
end

-- The book module (quran_book.lua: which book is ours, and the way into an
-- EPUB file), loaded from this file's own folder: Setup is also run
-- without the plugin around it (the harness), so it does not ask main.lua
-- for it. nil when it cannot be loaded; then no book is known as ours
-- before loading, and the check after loading takes over.
local book_mod
local function bookModule()
    if book_mod == nil then
        local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
        local ok, mod = pcall(dofile, (dir or ".") .. "/quran_book.lua")
        book_mod = (ok and type(mod) == "table") and mod or false
        if not book_mod then
            logger.info("quran.koplugin: style guard: quran_book.lua unavailable:", tostring(mod))
        end
    end
    return book_mod or nil
end

-- What the metadata KOReader saved for a book says of it: true ours (its
-- identity tag), false not ours, nil not known without a look inside the
-- file (quran_book.lua, savedVerdict; nil without the module too).
local function savedVerdict(props)
    local QB = bookModule()
    if not QB then return nil end
    return QB.savedVerdict(props)
end

-- Whether a book KOReader has never opened is one of ours, read from the
-- EPUB file itself (its package file: the identity tag, or the subject and
-- publisher of our books from before the tag; quran_book.lua), whether its
-- reading order holds a part outside it (its notes), and, when the caller
-- asks (`want_pages`) and the book is one of ours, whether its contents
-- file lists the pages of a print. Only called for a book that may need
-- something set; any failure just means "not ours" (and "no notes", "no
-- page numbers"), and the check after loading takes over.
local function peekEpub(path, want_pages)
    local QB = bookModule()
    if not QB then return nil end
    local ours = false
    local opf, _opf_path, nav = QB.readEpub(path, function(text, opf_path)
        ours = QB.oursByPackage(QB.packageMeta(text))
        if want_pages and ours then return opfNavPath(text, opf_path) end
        return nil
    end)
    if not opf then return nil end
    return ours, spineHasNonLinear(opf), navHasPageList(nav)
end

--- Before the book is loaded: fix the book's own settings so its first
--- page is already drawn with its style on. Called twice on purpose, and
--- harmless the second time (the book then carries the mark):
---   * from the plugin's init, which KOReader runs when the book's
---     settings exist but nothing has read them yet;
---   * from KOReader's DocSettingsLoad event, as a second chance. That
---     event alone is not enough: KOReader's own "docsettingtweak" plugin
---     answers it and stops it, and on Kobo and Kindle that plugin comes
---     before ours, so the event never reaches us there.
function M.beforeLoad(quran, doc_settings, document)
    if not (doc_settings and document and document.file) then return end
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    local paged = (document.info and document.info.has_pages) and true or false
    local flag = doc_settings:readSetting(FLAG)
    -- The page numbers in the margin: `labels_now`, the book would show
    -- them by its own switch or by the reader's default; `labels_new`, it
    -- would not, and the guard switches them on when the book carries page
    -- numbers of a print (known once its file was looked into).
    local saved_labels = doc_settings:readSetting(LABELS_KEY)
    local default_labels = G and G:readSetting(LABELS_KEY)
    local labels_now = labelsOn(saved_labels, default_labels)
    local labels_new = inheritedLabels(saved_labels, default_labels)
    -- the margins the top bar and the page numbers need (nil: nothing to
    -- do, they are off), worked out only for a book the guard may change
    local fit_top, fit_label
    if guardOn(quran) and not paged and flag == nil then
        fit_top = barOn(quran) and M.fittingTop(quran) or nil
        fit_label = (labels_now or labels_new) and M.fittingSide(quran) or nil
    end
    local fit_side = labels_now and fit_label or nil
    local stock_top = stockOption("t_page_margin", 15)
    local stock_sides = stockOption("h_page_margins", { 10, 10 })
    local mirrored = mirroredUI()
    local plan = earlyPlan({
        guard_on = guardOn(quran),
        paged = paged,
        flag = flag,
        saved_css = doc_settings:readSetting(STYLE_KEY),
        saved_fonts = doc_settings:readSetting(FONTS_KEY),
        default_css = G and G:readSetting(STYLE_KEY),
        default_fonts = G and G:readSetting(FONTS_KEY),
        saved_weight = doc_settings:readSetting(WEIGHT_KEY),
        default_weight = G and G:readSetting(WEIGHT_KEY),
        saved_top = doc_settings:readSetting(TOP_KEY),
        default_top = G and G:readSetting(TOP_KEY),
        stock_top = stock_top,
        fit_top = fit_top,
        saved_sides = doc_settings:readSetting(SIDES_KEY),
        default_sides = G and G:readSetting(SIDES_KEY),
        stock_sides = stock_sides,
        fit_side = fit_side,
        saved_turns = doc_settings:readSetting(TURNS_KEY),
        default_turns = defaultTurns(),
        mirrored = mirrored,
        saved_notes = doc_settings:readSetting(NOTES_KEY),
        default_notes = defaultNotes(),
        saved_labels = saved_labels,
        default_labels = default_labels,
        ours = savedVerdict(doc_settings:readSetting("doc_props")),
    })
    -- does the book have notes (a part outside its reading order), and
    -- does it carry the page numbers of a print? Known once its file was
    -- looked into
    local peeked, nonlinear, pages = false, false, false
    if plan == "peek" then
        local ours
        ours, nonlinear, pages = peekEpub(document.file, labels_new)
        peeked = true
        plan = ours and "fix" or "skip"
    end
    if plan ~= "fix" then return end
    local style_off = not styleOn(
        effective(doc_settings:readSetting(STYLE_KEY), G and G:readSetting(STYLE_KEY)),
        effective(doc_settings:readSetting(FONTS_KEY), G and G:readSetting(FONTS_KEY)))
    local weight = inheritedWeight(doc_settings:readSetting(WEIGHT_KEY),
        G and G:readSetting(WEIGHT_KEY))
    local top = inheritedTop(doc_settings:readSetting(TOP_KEY),
        G and G:readSetting(TOP_KEY), stock_top, fit_top)
    local turns = inheritedTurns(doc_settings:readSetting(TURNS_KEY), defaultTurns(), mirrored)
    local notes = inheritedNotes(doc_settings:readSetting(NOTES_KEY), defaultNotes())
    -- the notes only for a book that has some, the page numbers only for
    -- a book that carries them; a book known by its saved metadata is
    -- looked into for that now
    if (notes or labels_new) and not peeked then
        local _ours
        _ours, nonlinear, pages = peekEpub(document.file, labels_new)
    end
    notes = (notes and nonlinear == true) or nil
    -- The page numbers go into the margin only where the margin will hold
    -- them: the plugin can work out what they need, and the book either
    -- takes the reader's default side margins (raised below where they are
    -- too small) or has side margins of its own that are wide enough.
    -- Margins a book has saved are the reader's and are never changed, and
    -- at KOReader's stock 10 a number's box covers line ends. (A book that
    -- was opened before KOReader began to save this switch with every
    -- book, in November 2025, has margins of its own and no switch.)
    -- And only where the numbers will be the print's: a reader can have
    -- KOReader count every book's pages out by a number of characters
    -- instead ("Characters per page" with "Override publisher page
    -- numbers", both among its defaults for new books); the numbers in the
    -- margin would then be those, not the mushaf's, and that reader's
    -- choice is left as it is.
    -- KOReader takes that choice from its defaults for a book it has no
    -- metadata of, and from the book's own settings for a book it knows:
    -- a book that has such a number saved is counted out too.
    -- And not where the reader has KOReader ask about a new book's page
    -- numbers itself ("Prompt when publisher page numbers available"):
    -- KOReader's question, whose "yes" switches both of its switches,
    -- would not be asked for a book that already has one of them on.
    local labels = nil
    local counted_out = doc_settings:readSetting("pagemap_chars_per_synthetic_page") ~= nil
        or (G ~= nil and G:readSetting("pagemap_chars_per_synthetic_page") ~= nil
            and G:readSetting("pagemap_synthetic_overrides") == true)
    local asked_by_koreader = G ~= nil and G:readSetting("pagemap_notify_document_provided") == true
    if labels_new and pages == true and fit_label ~= nil and not counted_out and not asked_by_koreader then
        local own = marginPair(doc_settings:readSetting(SIDES_KEY))
        if own == nil or (own[1] >= fit_label and own[2] >= fit_label) then labels = true end
    end
    -- the side margins hold the page numbers where the book shows them
    -- already, and where it will now
    if labels then fit_side = fit_label end
    local sides = inheritedSides(doc_settings:readSetting(SIDES_KEY),
        G and G:readSetting(SIDES_KEY), stock_sides, fit_side)
    local sides_to = sides and raisedSides(sides, fit_side) or nil
    -- the notes or the page numbers were the only reason and this book has
    -- neither: nothing to do
    if not style_off and weight == nil and top == nil and sides == nil and turns == nil and notes == nil
        and labels == nil then
        return
    end
    doc_settings:saveSetting(STYLE_KEY, 1)
    doc_settings:saveSetting(FONTS_KEY, 1)
    if weight ~= nil then doc_settings:saveSetting(WEIGHT_KEY, 0) end
    -- KOReader reads it when the book's settings are read, after this
    -- (ReaderView:onReadSettings); nothing is laid out for it
    if turns ~= nil then doc_settings:saveSetting(TURNS_KEY, turns) end
    -- The same for the notes (ReaderRolling:onReadSettings, before the book
    -- is laid out)
    if notes then doc_settings:saveSetting(NOTES_KEY, true) end
    -- And for the page numbers in the margin (ReaderPageMap:onReadSettings
    -- takes the book's own value where there is one); they are painted
    -- over the margin, nothing is laid out for them
    if labels then doc_settings:saveSetting(LABELS_KEY, true) end
    if top ~= nil then
        doc_settings:saveSetting(TOP_KEY, fit_top)
        -- With "Sync T/B Margins" on, the next change of either margin
        -- would set both. KOReader switches it off itself when a reader
        -- gives the two margins different values; do the same here.
        local sync = doc_settings:readSetting(SYNC_KEY)
        if sync == nil then sync = G and G:readSetting(SYNC_KEY) end
        if sync == nil then sync = stockOption("sync_t_b_page_margins", 0) end
        if sync == 1 then doc_settings:saveSetting(SYNC_KEY, 0) end
    end
    -- a table of its own: KOReader takes the saved one as the book's
    -- option, and the mark keeps another
    if sides_to ~= nil then doc_settings:saveSetting(SIDES_KEY, { sides_to[1], sides_to[2] }) end
    doc_settings:saveSetting(FLAG, {
        state = "fixed", notice = true,
        style = style_off or nil, weight = weight,
        top = top, top_to = top and fit_top or nil,
        sides = sides, sides_to = sides_to,
        turns = (turns ~= nil) or nil,
        notes = notes,
        labels = labels,
    })
    if style_off then
        -- A page cache built while the style was off would bring the old
        -- layout back; KOReader removes the same file when it resets a book.
        local cache = doc_settings:readSetting("cache_file_path")
        if type(cache) == "string" and cache ~= "" then os.remove(cache) end
        logger.info("quran.koplugin: style guard: embedded style and fonts switched on before loading", document.file)
    end
    if weight ~= nil then
        logger.info("quran.koplugin: style guard: font weight " .. weightText(weight)
            .. " (the reader's default) set to 0 before loading", document.file)
    end
    if top ~= nil then
        logger.info("quran.koplugin: style guard: top margin " .. tostring(top)
            .. " set to " .. tostring(fit_top) .. " before loading (room for the top bar)", document.file)
    end
    if sides_to ~= nil then
        logger.info("quran.koplugin: style guard: side margins " .. sides[1] .. "," .. sides[2]
            .. " set to " .. sides_to[1] .. "," .. sides_to[2]
            .. " before loading (room for the page numbers in the margin)", document.file)
    end
    if turns ~= nil then
        logger.info("quran.koplugin: style guard: page turns set to right to left before loading", document.file)
    end
    if notes then
        logger.info("quran.koplugin: style guard: notes kept out of the page count before loading", document.file)
    end
    if labels then
        logger.info("quran.koplugin: style guard: page numbers of the print shown in the margin before loading", document.file)
    end
end

-- A pair of side margins in a sentence: "10", or "10 and 20"
local function pairWords(p)
    if p[1] == p[2] then return tostring(p[1]) end
    return string.format(M.words().pair, p[1], p[2])
end

-- One line of a list in a notice or a question: a bullet (U+2022) first
local function bullet(text)
    return "\226\128\162 " .. text
end

-- From a value to the one a tap sets (U+2192, with a space on each side)
local ARROW = " \226\134\146 "

-- A pair of side margins in few letters, for a line that names two pairs
-- ("10", "10, 20")
local function pairShort(p)
    if p[1] == p[2] then return tostring(p[1]) end
    return p[1] .. ", " .. p[2]
end

-- A help text, a message or a question: its sentences, each on a line of
-- its own (a sentence set beside another one was read as belonging to it)
local function sentences(...)
    return table.concat({ ... }, "\n")
end

-- A question that is a list (what "Set this book up again" would change),
-- with its two buttons: in a box nine tenths of the screen wide, so that
-- each line of the list stands on one line of the screen, as in the
-- notice. KOReader's usual question box holds about 31 letters on a line
-- and has no width to set; its button dialog has one, in the stable
-- release and in the newer builds alike. The answer buttons stand as in
-- KOReader's question box: the one that changes nothing on the left.
local function askList(text, ok_text, cancel_text, ok_callback)
    local UIManager = require("ui/uimanager")
    local ButtonDialog = require("ui/widget/buttondialog")
    local width
    pcall(function()
        width = math.floor(require("device").screen:getWidth() * 0.9)
    end)
    local dialog
    dialog = ButtonDialog:new{
        title = text,
        title_align = "left",
        width = (type(width) == "number" and width > 0) and width or nil,
        buttons = { {
            { text = cancel_text, callback = function() UIManager:close(dialog) end },
            { text = ok_text, callback = function()
                UIManager:close(dialog)
                ok_callback()
            end },
        } },
    }
    UIManager:show(dialog)
    return dialog
end

-- Two lines of a notice or a question that are switches of KOReader's own:
-- each carries KOReader's name for the switch, as its menu writes it (and
-- as KOReader translates it), so that a reader finds the same words there.
-- The notes: "Hide non-linear fragments" (first tab of KOReader's menu).
local function notesLine()
    return string.format(M.words().switch_on, _("Hide non-linear fragments"))
end
-- The page numbers of the print in the margin: "Show stable page numbers
-- in margin" (first tab of KOReader's menu > Settings > Stable page numbers)
local function labelsLine()
    return string.format(M.words().switch_on, _("Show stable page numbers in margin"))
end

-- What the plugin did to a new book, as a short list: one line for each
-- thing done (the weight with the default the book would have taken, the
-- margins with what they are now). The page numbers' line (`labels`)
-- stands before the side margins they need. Where the next page is stands
-- right under the page turns' line, as a line of its own (`hint`:
-- turnsHint(), nil when there is nothing to name). The notes'
-- line comes last (`notes`). Then two closing lines, each a whole sentence
-- on a line of its own: a sentence set beside another one was read as
-- belonging to it. nil when there is nothing to say.
local function noticeText(style, weight, top_to, sides_to, turns, hint, notes, labels)
    local W = M.words()
    local lines = {}
    if style then
        lines[#lines + 1] = bullet(W.notice_style)
    end
    if weight ~= nil then
        lines[#lines + 1] = bullet(string.format(W.notice_weight, weightText(weight)))
    end
    if top_to ~= nil then
        lines[#lines + 1] = bullet(string.format(W.notice_top, top_to))
    end
    if labels then
        lines[#lines + 1] = bullet(labelsLine())
    end
    if sides_to ~= nil then
        lines[#lines + 1] = bullet(string.format(W.notice_sides, pairWords(sides_to)))
    end
    if turns then
        lines[#lines + 1] = bullet(W.turns_line)
        if hint then
            lines[#lines + 1] = "   " .. hint
        end
    end
    if notes then
        lines[#lines + 1] = bullet(notesLine())
    end
    if #lines == 0 then return nil end
    return W.notice_head .. "\n\n" .. table.concat(lines, "\n") .. "\n\n"
        .. W.notice_once .. "\n"
        .. W.notice_change
end

-- The notice's box: wider than KOReader's usual one and without its icon,
-- so that each line of the list stands on one line of the screen. The
-- plain box when the screen cannot be read.
local function noticeBox(text)
    local InfoMessage = require("ui/widget/infomessage")
    local ok, width = pcall(function()
        return math.floor(require("device").screen:getWidth() * 0.85)
    end)
    if ok and type(width) == "number" and width > 0 then
        return InfoMessage:new{ text = text, show_icon = false, width = width }
    end
    return InfoMessage:new{ text = text }
end

-- Tell the reader what was done, once the book's start-up has run to its
-- end (noticeText says what)
local function showNotice(style, weight, top_to, sides_to, turns, notes, labels)
    local text = noticeText(style, weight, top_to, sides_to, turns, turnsHint(), notes, labels)
    if text == nil then return end
    local UIManager = require("ui/uimanager")
    UIManager:nextTick(function()
        UIManager:show(noticeBox(text))
    end)
end

-- Books the guard has reopened by itself in this KOReader session: one
-- automatic reopen per book and session, whatever happens to the book's
-- settings file. A settings file that cannot be written can then never
-- turn into a reopen loop. (Kept outside this module's own table because
-- KOReader loads the module anew for every book.)
local function reopenedBooks()
    local t = package.loaded["quran_setup_reopened"]
    if type(t) ~= "table" then
        t = {}
        package.loaded["quran_setup_reopened"] = t
    end
    return t
end

--- The left-to-right page turns the open book would keep: the switch's
--- value that turns them right to left, or nil (nothing to do: the book
--- has a switch of its own saved, it turns right to left already, or no
--- reader view is there to ask). After loading, the view holds what the
--- book took: its own switch or the reader's default.
local function openTurns(ui)
    if not (ui and ui.view and ui.doc_settings) then return nil end
    return inheritedTurns(ui.doc_settings:readSetting(TURNS_KEY), ui.view.inverse_reading_order, mirroredUI())
end

--- Turn the open book's pages right to left (`rtl` true) or left to right,
--- through KOReader's own event (ReaderView:onToggleReadingOrder: it sets
--- the tap zones up again and shows its own short note; the book's
--- settings keep it at closing). Nothing is laid out.
--- @return true when the event was sent, false when there is no book
function M.setTurns(quran, rtl)
    local ui = quran.ui
    if not (ui and ui.document and ui.view) then return false end
    local Event = require("ui/event")
    ui:handleEvent(Event:new("ToggleReadingOrder", turnsValue(rtl, mirroredUI())))
    logger.info("quran.koplugin: setup: page turns set to " .. (rtl and "right to left" or "left to right"),
        ui.document.file)
    return true
end

--- The open book's notes and KOReader's switch for them: nil when the
--- book has no part outside its reading order (or that cannot be asked),
--- else { on = <the switch>, can = <KOReader's own menu row for it is
--- live in this view>, why = <when it is not: "view" or "custom"> }.
--- KOReader keeps the switch in its page-turning module (ReaderRolling)
--- and uses it only in page view with one page on the screen ("view"), and
--- not while the reader's own hidden parts of the book are in use
--- ("custom": its "Custom hidden flows"); its menu row is greyed then
--- (ReaderRolling:addToMainMenu). The switch is what the tick of that row
--- shows. For some seconds after it was switched in an open book,
--- KOReader's status bar still counts as before (see the head of this
--- file).
local function notesNow(ui)
    local doc, rolling = ui and ui.document, ui and ui.rolling
    if not (type(doc) == "table" and type(rolling) == "table"
            and type(doc.hasNonLinearFlows) == "function") then
        return nil
    end
    local ok, has = pcall(doc.hasNonLinearFlows, doc)
    if not (ok and has) then return nil end
    local st = { on = rolling.hide_nonlinear_flows == true, can = false, why = "view" }
    local ok_why, why = pcall(function()
        if not (ui.view.view_mode == "page" and doc:getVisiblePageCount() == 1) then return "view" end
        if ui.handmade and ui.handmade:isHandmadeHiddenFlowsEnabled() then return "custom" end
        return false
    end)
    if ok_why then
        if why == false then
            st.can, st.why = true, nil
        else
            st.why = why
        end
    end
    return st
end

--- The notes the open book would keep inside its page count: true when
--- the switch is to be set, nil when there is nothing to do (the book has
--- no notes, it has a switch of its own saved, or its notes are outside
--- already). After loading, KOReader's module holds what the book took:
--- its own switch or the reader's default.
local function openNotes(ui)
    if not (ui and ui.doc_settings) then return nil end
    local st = notesNow(ui)
    if st == nil then return nil end
    return inheritedNotes(ui.doc_settings:readSetting(NOTES_KEY), st.on)
end

--- May the notice say that the open book's notes are outside its page
--- count? Only when the book has notes and that is so now.
local function notesTold(ui)
    local st = notesNow(ui)
    return st ~= nil and st.on and st.can
end

--- Open the book again, so that KOReader builds its pages afresh from its
--- settings (the cache built before is dropped, unless `keep_cache`: a
--- change that leaves the book's parsed text as it is, such as the notes'
--- switch, needs no fresh parse). One automatic reopen per
--- book and session (`automatic`); the reader's own tap always reopens.
--- @return "reopening" or "saved" (no reopen: the settings take effect at
--- the next opening)
local function reopenBook(ui, doc, automatic, keep_cache)
    local reopened = reopenedBooks()
    if type(ui.reloadDocument) ~= "function" or (automatic and reopened[doc.file]) then
        return "saved"
    end
    reopened[doc.file] = true
    -- The page tree in memory (and its cache file) was built with the
    -- style off: drop the cache so the reopen parses the book afresh.
    if not keep_cache then
        pcall(function()
            if doc.hasCacheFile and doc:hasCacheFile() and doc.invalidateCacheFile then
                doc:invalidateCacheFile()
            end
        end)
    end
    local UIManager = require("ui/uimanager")
    UIManager:nextTick(function()
        -- still the same open book? (the reader may have left meanwhile)
        if ui.document == doc then ui:reloadDocument() end
    end)
    return "reopening"
end

--- The notes' switch for a book that is about to be opened again (`out`
--- true: outside the page count): into KOReader's page-turning module (it
--- writes its own value into the book's settings when the book closes)
--- and into the book's settings. The opening reads it before it lays the
--- book out.
local function notesInto(ui, out)
    ui.rolling.hide_nonlinear_flows = (out == true)
    ui.doc_settings:saveSetting(NOTES_KEY, out == true)
end

--- Switch KOReader's "Hide non-linear fragments" for the open book (`out`
--- true: on, the notes are not counted as pages), the way KOReader's own
--- menu row does: through KOReader's event for the switch. KOReader then
--- lays the book out again by steps of its own, and its page count follows
--- some seconds later (see the head of this file). Nothing is done in a
--- view where KOReader's own row is greyed.
--- @return "set" when the switch was switched; "same" when it is so
--- already; "no" when it cannot be switched here (KOReader's own row is
--- greyed in this view, or KOReader did not take the event); false when
--- the book has no notes
function M.setNotes(quran, out)
    local ui = quran.ui
    local st = notesNow(ui)
    if st == nil then return false end
    local want = (out == true)
    if st.on == want then return "same" end
    if not st.can then return "no" end
    local Event = require("ui/event")
    ui:handleEvent(Event:new("ToggleHideNonlinear"))
    if (ui.rolling.hide_nonlinear_flows == true) ~= want then
        logger.info("quran.koplugin: setup: KOReader did not switch \"Hide non-linear fragments\"", ui.document.file)
        return "no"
    end
    logger.info("quran.koplugin: setup: \"Hide non-linear fragments\" switched " .. (want and "on" or "off"),
        ui.document.file)
    return "set"
end

-- The style and the fonts on, in the book's options and its settings
local function styleInto(doc, doc_settings)
    doc.configurable.embedded_css = 1
    doc.configurable.embedded_fonts = 1
    doc_settings:saveSetting(STYLE_KEY, 1)
    doc_settings:saveSetting(FONTS_KEY, 1)
end

--- Switch both on for the open book and open it again, so KOReader builds
--- its pages with the style on from the start. Used by the check after
--- loading (automatic = true) and by the Setup menu's row.
--- @return "reopening" (the book is about to be opened again), "saved"
--- (switched on in the book's settings; the page shows it at the next
--- opening) or false (no book)
function M.switchOn(quran, automatic)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return false end
    -- the automatic fix takes an inherited weight, left-to-right page
    -- turns and notes inside the page count along (the book is about to
    -- be opened again anyway); the menu's row leaves them alone
    local weight = automatic and inheritedWeight(
        doc_settings:readSetting(WEIGHT_KEY), doc.configurable.font_base_weight) or nil
    local turns = automatic and openTurns(ui) or nil
    local notes = automatic and openNotes(ui) or nil
    styleInto(doc, doc_settings)
    if weight ~= nil then
        doc.configurable.font_base_weight = 0
        doc_settings:saveSetting(WEIGHT_KEY, 0)
    end
    -- the view keeps the switch and saves it when the book is closed for
    -- the reopen
    if turns ~= nil then M.setTurns(quran, true) end
    -- the notes' switch is saved for the reopening
    if notes then notesInto(ui, true) end
    doc_settings:saveSetting(FLAG, { state = "fixed", notice = true, style = true, weight = weight,
        turns = (turns ~= nil) or nil, notes = notes })
    local res = reopenBook(ui, doc, automatic)
    if res == "saved" then
        logger.info("quran.koplugin: style guard: embedded style and fonts switched on for the next opening", doc.file)
    else
        logger.info("quran.koplugin: style guard: embedded style and fonts switched on, reopening", doc.file)
    end
    return res
end

--- Once the book is ready and the plugin knows what it is.
--- @return "reopening" when the book is about to be opened again; the
--- plugin then leaves the rest of its own start-up (a pending go-to, the
--- offer to restore old reading data) to the new opening.
function M.onReaderReady(quran)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return nil end
    local flag = doc_settings:readSetting(FLAG)
    -- one of ours: the plugin's detection has the answer by now (main.lua,
    -- _detectQuranBook, which asks quran_book.lua)
    local plan = readyPlan(flag, doc.configurable.embedded_css, doc.configurable.embedded_fonts,
        guardOn(quran), quran._our_book == true,
        inheritedWeight(doc_settings:readSetting(WEIGHT_KEY), doc.configurable.font_base_weight),
        openTurns(ui))
    if plan == "notice" then
        flag.notice = nil
        doc_settings:saveSetting(FLAG, flag)
        -- say it only if it is true (something else may have undone it)
        local c = doc.configurable
        local style, weight, top, sides, turns, notes, labels = noticeParts(flag,
            styleOn(c.embedded_css, c.embedded_fonts),
            c.font_base_weight == 0,
            c.t_page_margin == flag.top_to,
            sameSides(c.h_page_margins, flag.sides_to),
            ui.view ~= nil and rtlTurns(ui.view.inverse_reading_order, mirroredUI()),
            notesTold(ui),
            labelsShown(quran))
        -- (the old margins stand for "still true"; the text names the new ones)
        showNotice(style, weight, top and flag.top_to or nil, sides and flag.sides_to or nil, turns, notes,
            labels)
    elseif plan == "mark" then
        doc_settings:saveSetting(FLAG, { state = "ok" })
    elseif plan == "weight" then
        M.resetWeight(quran, true)
    elseif plan == "turns" then
        -- after the book's own start-up has run to its end, as the weight
        doc_settings:saveSetting(FLAG, { state = "fixed", turns = true })
        local UIManager = require("ui/uimanager")
        UIManager:nextTick(function()
            -- still the same open book? (the reader may have left meanwhile)
            if ui.document == doc then M.setTurns(quran, true) end
        end)
        showNotice(false, nil, nil, nil, true)
    elseif plan == "fix" then
        if M.switchOn(quran, true) == "reopening" then return "reopening" end
    end
    return nil
end

--- The open book's state for the Setup menu: "none" (no Quran book is
--- open), "on" or "off".
function M.styleState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return "none" end
    return styleOn(doc.configurable.embedded_css, doc.configurable.embedded_fonts) and "on" or "off"
end

--- Set the open book's font weight to 0, at once (KOReader's own event:
--- it draws the pages anew, no reopening). Used by the check after
--- loading (automatic = true: the book is marked, left-to-right page
--- turns are set right to left too, and the reader is told) and by the
--- Setup menu's row.
--- @return true when it was set, false when there is no book
function M.resetWeight(quran, automatic)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (doc and doc_settings and doc.configurable) then return false end
    local old = doc.configurable.font_base_weight
    local turns = automatic and openTurns(ui) or nil
    doc_settings:saveSetting(WEIGHT_KEY, 0)
    if automatic then
        doc_settings:saveSetting(FLAG, { state = "fixed", weight = old, turns = (turns ~= nil) or nil })
    end
    logger.info("quran.koplugin: style guard: font weight " .. weightText(old) .. " set to 0", doc.file)
    local UIManager = require("ui/uimanager")
    local function apply()
        -- still the same open book? (the reader may have left meanwhile)
        if ui.document ~= doc then return end
        M.setMargins(quran, nil, nil, 0)
        if turns ~= nil then M.setTurns(quran, true) end
    end
    if automatic then
        -- after the book's own start-up has run to its end
        UIManager:nextTick(apply)
        showNotice(false, old, nil, nil, turns ~= nil)
    else
        apply()
    end
    return true
end

--- The open book's font weight for the Setup menu: nil when no Quran book
--- is open, else the number (0 = as the font is drawn).
function M.weightState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return nil end
    local w = doc.configurable.font_base_weight
    return type(w) == "number" and w or 0
end

--- The open book's margins for the Setup menu and the bar's question: nil
--- when no Quran book is open, else { top, sides = { left, right },
--- fit_top, fit_side }: what the top bar needs (nil when it is off) and
--- what KOReader's page numbers in the margin need (nil when the book
--- shows none).
function M.marginState(quran)
    local doc = quran.ui and quran.ui.document
    if not (quran._is_quran_book and doc and doc.configurable) then return nil end
    local c = doc.configurable
    return {
        top = type(c.t_page_margin) == "number" and c.t_page_margin or 0,
        sides = marginPair(c.h_page_margins) or { 0, 0 },
        fit_top = barOn(quran) and M.fittingTop(quran) or nil,
        fit_side = labelsShown(quran) and M.fittingSide(quran) or nil,
    }
end

--- Set the open book's top margin (nil: keep it), side margins (nil: keep
--- them) and font weight (nil: keep it). KOReader lays the book out
--- again, once: with more than one, the events go in one batch, as
--- KOReader's gesture dispatcher sends several settings (ReaderRolling
--- then lays the book out once, when the batch is done). The margins go
--- into the book's options first, as KOReader's own bottom menu does, so
--- that they are saved with the book (KOReader's weight handler does the
--- same for the weight); "Sync T/B Margins" is switched off by KOReader's
--- own handler when the top and bottom margins differ.
--- @return true when something was set, false when there was nothing
function M.setMargins(quran, top, sides, weight)
    local ui = quran.ui
    local doc = ui and ui.document
    local c = doc and doc.configurable
    if not c or (top == nil and sides == nil and weight == nil) then return false end
    local Event = require("ui/event")
    -- a table of its own: the one the book has may be KOReader's table
    -- of defaults, which other books share
    if sides then c.h_page_margins = { sides[1], sides[2] } end
    if top then c.t_page_margin = top end
    local batch = ((top and 1 or 0) + (sides and 1 or 0) + (weight and 1 or 0)) > 1
    if batch then ui:handleEvent(Event:new("BatchedUpdate")) end
    if weight then ui:handleEvent(Event:new("SetFontBaseWeight", weight)) end
    if sides then ui:handleEvent(Event:new("SetPageHorizMargins", { sides[1], sides[2] })) end
    if top then ui:handleEvent(Event:new("SetPageTopAndBottomMargin", { top, c.b_page_margin })) end
    if batch then ui:handleEvent(Event:new("BatchedUpdateDone")) end
    if top or sides then
        logger.info("quran.koplugin: setup: margins set: top " .. tostring(top or "kept")
            .. ", sides " .. (sides and (sides[1] .. "," .. sides[2]) or "kept"), doc.file)
    end
    return true
end

--- The reader switched the top bar on, or gave it a new font size: when
--- the open Quran book's top margin is smaller than the bar now needs,
--- ask once whether to raise it. Never lowered; with the guard's switch
--- off nothing is asked.
--- @return true when the question is shown
function M.askTopMargin(quran)
    if not guardOn(quran) then return false end
    local st = M.marginState(quran)
    if not (st and st.fit_top and st.top < st.fit_top) then return false end
    local fit, now, doc = st.fit_top, st.top, quran.ui.document
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    local W = M.words()
    UIManager:show(ConfirmBox:new{
        text = sentences(
            W.top_needs,
            string.format(W.top_ask, now .. ARROW .. fit),
            W.layout_again),
        ok_text = string.format(W.set_one, fit),
        cancel_text = W.leave_it,
        ok_callback = function()
            -- still the same open book? (the reader may have left meanwhile)
            if quran.ui and quran.ui.document == doc then M.setMargins(quran, fit, nil) end
        end,
    })
    return true
end

--- The reader switched KOReader's page numbers in the margin on (the
--- Setup row): when the open Quran book's side margins are smaller than
--- the numbers need, ask once whether to raise them. Never lowered; with
--- the guard's switch off nothing is asked. `done` runs after the margins
--- were set.
--- @return true when the question is shown
function M.askSideMargins(quran, done)
    if not guardOn(quran) then return false end
    local st = M.marginState(quran)
    if not (st and st.fit_side) then return false end
    local _top, to = marginPlan(st.top, nil, st.sides, st.fit_side)
    if not to then return false end
    local doc = quran.ui.document
    local UIManager = require("ui/uimanager")
    local ConfirmBox = require("ui/widget/confirmbox")
    local W = M.words()
    UIManager:show(ConfirmBox:new{
        text = sentences(
            W.sides_needs,
            string.format(W.sides_ask, pairShort(st.sides) .. ARROW .. pairShort(to)),
            W.layout_again),
        ok_text = string.format(W.set_pair, pairWords(to)),
        cancel_text = W.leave_them,
        ok_callback = function()
            -- still the same open book? (the reader may have left meanwhile)
            if quran.ui and quran.ui.document == doc then
                M.setMargins(quran, nil, to)
                if done then done() end
            end
        end,
    })
    return true
end

--- The open book's notes for the Setup menu: nil when no Quran book is
--- open, "none" when the book has no part outside its reading order, else
--- KOReader's switch "Hide non-linear fragments": "on" or "off"; as a
--- second value whether KOReader's own row for it is live in this view
--- (page view, one page on the screen, no hidden parts of the reader's
--- own in use), and as a third why it is not ("view" or "custom").
function M.notesState(quran)
    local ui = quran.ui
    if not (quran._is_quran_book and ui and ui.document) then return nil end
    local st = notesNow(ui)
    if st == nil then return "none" end
    return st.on and "on" or "off", st.can, st.why
end

--- The open book's page numbers of the print for the Setup menu: nil when
--- no Quran book is open, "none" when the book carries none, else { use =
--- <shown wherever KOReader shows a page number>, margin = <shown in the
--- margin> }.
function M.pagesState(quran)
    local ui = quran.ui
    if not (quran._is_quran_book and ui and ui.document) then return nil end
    local pm = ui.pagemap
    if not (type(pm) == "table" and pm.has_pagemap == true) then return "none" end
    return { use = pm.use_page_labels == true, margin = pm.show_page_labels == true,
             -- the numbers are the book's own (a print's), not pages KOReader
             -- counts out itself by a number of characters
             print = pm.has_pagemap_document_provided == true and pm.chars_per_synthetic_page == nil }
end

--- Switch the open book's page numbers of the print: `use` (nil: keep it)
--- for every place KOReader shows a page number, `margin` (nil: keep it)
--- for the numbers in the margin. KOReader has no event for either; this
--- does what its own two menu rows do (ReaderPageMap:addToMainMenu, the
--- same in its stable release and its newer builds), and saves the value
--- in the book's settings as they do. Nothing is laid out.
--- @return true when the book carries such numbers, false otherwise
function M.setPages(quran, use, margin)
    local ui = quran.ui
    local pm = ui and ui.pagemap
    if not (type(pm) == "table" and pm.has_pagemap == true and ui.doc_settings) then return false end
    local UIManager = require("ui/uimanager")
    if use ~= nil and (pm.use_page_labels == true) ~= (use == true) then
        pm.page_labels_cache = nil
        pm.use_page_labels = (use == true)
        ui.doc_settings:saveSetting(PAGES_KEY, use == true)
        local Event = require("ui/event")
        UIManager:broadcastEvent(Event:new("UsePageLabelsUpdated"))
        logger.info("quran.koplugin: setup: page numbers of the print " .. (use and "in use" or "not in use"),
            ui.document and ui.document.file)
    end
    if margin ~= nil and (pm.show_page_labels == true) ~= (margin == true) then
        pm.show_page_labels = (margin == true)
        ui.doc_settings:saveSetting(LABELS_KEY, margin == true)
        if type(pm.resetLayout) == "function" then pm:resetLayout() end
        if type(pm.updateVisibleLabels) == "function" then pm:updateVisibleLabels() end
        logger.info("quran.koplugin: setup: page numbers in the margin " .. (margin and "on" or "off"),
            ui.document and ui.document.file)
    end
    if ui.view and ui.view.dialog then UIManager:setDirty(ui.view.dialog, "partial") end
    return true
end

--- The open book's page turns for the Setup menu: nil when no Quran book
--- is open, else "rtl" or "ltr".
function M.turnsState(quran)
    local ui = quran.ui
    if not (quran._is_quran_book and ui and ui.document and ui.view) then return nil end
    return rtlTurns(ui.view.inverse_reading_order, mirroredUI()) and "rtl" or "ltr"
end

--- What "Set this book up again" would change in the open Quran book: nil
--- when no Quran book is open, false when nothing would change, else the
--- changes (setupChanges in the helpers above says what they hold).
function M.setupState(quran)
    local st = M.marginState(quran)
    if st == nil then return nil end
    local ui = quran.ui
    local c = ui.document.configurable
    local G = rawget(_G, "G_reader_settings")   -- KOReader's global
    local mirrored = mirroredUI()
    -- the page numbers of the print in the margin: only for a book that
    -- carries such numbers. A new book shows them, so the side margins a
    -- new book would get hold them, also while this book shows none yet.
    local pg, labels = M.pagesState(quran), nil
    if type(pg) == "table" and pg.print then labels = pg.margin end
    local fit_side = st.fit_side
    if labels == false then
        local need = M.fittingSide(quran)
        if need == nil then
            -- what the numbers need cannot be worked out: they are not
            -- offered (a new book would not get them either), and no
            -- margin is changed on their account
            labels = nil
        else
            fit_side = need
        end
    end
    local want = newBookSetup({
        default_top = G and G:readSetting(TOP_KEY), stock_top = stockOption("t_page_margin", 15),
        fit_top = st.fit_top,
        default_sides = G and G:readSetting(SIDES_KEY), stock_sides = stockOption("h_page_margins", { 10, 10 }),
        fit_side = fit_side,
        mirrored = mirrored,
    })
    -- the notes: only where the book has some and KOReader's switch can be
    -- used in this view; the switch decides, as in the Setup row
    local nn, notes = notesNow(ui), nil
    if nn ~= nil and nn.can then notes = nn.on end
    return setupChanges({
        css = c.embedded_css, fonts = c.embedded_fonts, weight = c.font_base_weight,
        top = st.top, sides = st.sides,
        inverse = ui.view and ui.view.inverse_reading_order, mirrored = mirrored,
        notes = notes, labels = labels,
    }, want) or false
end

--- Set the open Quran book up as a new one would be (`ch` =
--- M.setupState). With the style and fonts on and nothing to do for the
--- notes, the weight and the margins go to KOReader in one batch
--- (setMargins: one layout) and the page turns through their own event.
--- With the style and fonts off, or with the notes to take out of the page
--- count, every value goes into the
--- book's options and settings and the book is opened again once, as the
--- style row does (switchOn). The book's mark is kept, as "fixed", with no
--- notice owed: the reader asked for it.
--- @return "reopening", "set" or false (no book, or nothing to do)
function M.setUpAgain(quran, ch)
    local ui = quran.ui
    local doc, doc_settings = ui and ui.document, ui and ui.doc_settings
    if not (ch and doc and doc_settings and doc.configurable) then return false end
    local c = doc.configurable
    local flag = doc_settings:readSetting(FLAG)
    flag = (type(flag) == "table") and flag or {}
    flag.state, flag.notice = "fixed", nil
    doc_settings:saveSetting(FLAG, flag)
    if ch.weight ~= nil then doc_settings:saveSetting(WEIGHT_KEY, 0) end
    -- the view keeps the switch and saves it with the book
    if ch.turns ~= nil then M.setTurns(quran, true) end
    -- the page numbers in the margin: switched and saved at once (nothing
    -- is laid out for them; the margins they need follow with the rest)
    if ch.labels then M.setPages(quran, nil, true) end
    if not ch.style and not ch.notes then
        M.setMargins(quran, ch.top_to, ch.sides_to, ch.weight ~= nil and 0 or nil)
        return "set"
    end
    -- the style is off, or the notes go out of the page count: everything
    -- into the book's options and settings (KOReader saves the options
    -- when the book is closed for the reopen), then one reopen, which lays
    -- the book out once with all of it
    if ch.style then styleInto(doc, doc_settings) end
    if ch.weight ~= nil then c.font_base_weight = 0 end
    if ch.notes then notesInto(ui, true) end
    if ch.top_to ~= nil then
        c.t_page_margin = ch.top_to
        doc_settings:saveSetting(TOP_KEY, ch.top_to)
        local sync = syncAfter(c.sync_t_b_page_margins, ch.top_to, c.b_page_margin)
        if sync ~= nil then
            c.sync_t_b_page_margins = sync
            doc_settings:saveSetting(SYNC_KEY, sync)
        end
    end
    if ch.sides_to ~= nil then
        -- tables of their own: the book's options may hold KOReader's
        -- shared table of defaults
        c.h_page_margins = { ch.sides_to[1], ch.sides_to[2] }
        doc_settings:saveSetting(SIDES_KEY, { ch.sides_to[1], ch.sides_to[2] })
    end
    logger.info("quran.koplugin: setup: book set up again, reopening", doc.file)
    -- with the style on the book's parsed text is as it was: keep the cache
    return reopenBook(ui, doc, false, not ch.style) == "reopening" and "reopening" or "set"
end

-- ---------------------------------------------------------------------
-- The Setup menu (Quran menu > Setup)
-- ---------------------------------------------------------------------

local function gesturesModule(quran)
    if quran._gestures_mod == nil then
        local ok, mod = pcall(dofile, (quran.path or "") .. "/quran_gestures.lua")
        quran._gestures_mod = (ok and type(mod) == "table") and mod or false
        if not quran._gestures_mod then
            logger.info("quran.koplugin: quran_gestures.lua unavailable:", tostring(mod))
        end
    end
    return quran._gestures_mod or nil
end
M.gesturesModule = gesturesModule

-- The margins in the Setup row, with an arrow to what a tap sets: "top
-- 15 → 28, sides 10 → 16", "top 28, left 10 → 16, right 20". Short on
-- purpose: a row of KOReader's menu is one line (on a 1072 dot wide
-- screen 986 dots, about 50 letters), and a longer text is cut off.
local function oneWords(now, to)
    if to == nil or to == now then return tostring(now) end
    return tostring(now) .. ARROW .. tostring(to)
end
local function marginWords(top, top_to, sides, sides_to)
    local W = M.words()
    local s
    if sides_to == nil or (sides_to[1] == sides[1] and sides_to[2] == sides[2]) then
        if sides[1] == sides[2] then
            s = string.format(W.sides_same, tostring(sides[1]))
        else
            s = string.format(W.sides_two, tostring(sides[1]), tostring(sides[2]))
        end
    elseif sides_to[1] == sides_to[2] then
        local from = (sides[1] == sides[2]) and tostring(sides[1]) or (sides[1] .. ", " .. sides[2])
        s = string.format(W.sides_same, from .. ARROW .. sides_to[1])
    else
        s = string.format(W.sides_two, oneWords(sides[1], sides_to[1]), oneWords(sides[2], sides_to[2]))
    end
    return string.format(W.margins_row, oneWords(top, top_to), s)
end

-- What a tap on the margins row says when there is nothing to set: one
-- sentence on a line
local function nothingToDo(st)
    local W = M.words()
    local parts = {}
    if st.fit_top == nil then
        parts[#parts + 1] = W.bar_off
    else
        parts[#parts + 1] = W.top_holds
    end
    if st.fit_side == nil then
        parts[#parts + 1] = W.numbers_off
    else
        parts[#parts + 1] = W.sides_hold
    end
    parts[#parts + 1] = W.nothing
    return table.concat(parts, "\n")
end

-- A Setup row that is a switch of KOReader's: KOReader's own name for the
-- switch (`name`, through KOReader's translations) and its state for the
-- open book. `state`: "on", "off", "none" (the book has nothing for the
-- switch to act on), anything else: no Quran book is open (the bare name:
-- the row is greyed then, and with more words the longest name would be
-- cut off).
local function switchRow(name, state)
    local W = M.words()
    if state == "on" then return string.format(W.switch_on, name) end
    if state == "off" then return string.format(W.switch_off, name) end
    if state == "none" then return string.format(W.switch_none, name) end
    return name
end

-- What "Set this book up again" would change, as a list in the notice's
-- form, for its question; `ch` = M.setupState(quran)
local function changesText(ch)
    local W = M.words()
    local lines = {}
    if ch.style then lines[#lines + 1] = bullet(W.again_style) end
    if ch.weight ~= nil then
        lines[#lines + 1] = bullet(string.format(W.again_weight, weightText(ch.weight) .. ARROW .. "0"))
    end
    if ch.top_to ~= nil then
        lines[#lines + 1] = bullet(string.format(W.again_top, tostring(ch.top) .. ARROW .. tostring(ch.top_to)))
    end
    if ch.labels then lines[#lines + 1] = bullet(labelsLine()) end
    if ch.sides_to ~= nil then
        lines[#lines + 1] = bullet(string.format(W.again_sides,
            pairWords(ch.sides) .. ARROW .. pairWords(ch.sides_to)))
    end
    if ch.turns ~= nil then lines[#lines + 1] = bullet(W.turns_line) end
    if ch.notes then lines[#lines + 1] = bullet(notesLine()) end
    local text = W.again_head .. "\n\n" .. table.concat(lines, "\n")
    if ch.layout then text = text .. "\n\n" .. W.layout_again end
    return text
end

--- "Set this book up again" (the Setup row): say what it would change and
--- ask; nothing to change only says so. `done` runs after a change that
--- keeps the book open (the menu's rows are drawn anew), `closing` before
--- a change that opens the book again.
--- @return "asked", "nothing" or false (no Quran book open)
function M.askSetUpAgain(quran, done, closing)
    local ch = M.setupState(quran)
    if ch == nil then return false end
    local UIManager = require("ui/uimanager")
    if not ch then
        local InfoMessage = require("ui/widget/infomessage")
        local W = M.words()
        UIManager:show(InfoMessage:new{
            text = sentences(W.again_done, W.nothing),
        })
        return "nothing"
    end
    local doc = quran.ui.document
    askList(changesText(ch), M.words().again_set, _("Cancel"), function()
        -- still the same open book? (the reader may have left meanwhile)
        if not (quran.ui and quran.ui.document == doc) then return end
        if (ch.style or ch.notes) and closing then closing() end
        local res = M.setUpAgain(quran, ch)
        if res ~= "reopening" and done then done() end
    end)
    return "asked"
end

--- May a link in the open Quran book open KOReader's own note popup?
--- `allow` is what KOReader's link function was handed: false or true
--- from a tap or a swipe on a link (its reader-wide switch "Show
--- footnotes in popup", off in a fresh KOReader), nil from every jump
--- that is no tap (a search result, a highlight, the popup's own "go to
--- the note"), which must never open a popup. Only the false becomes
--- true, and only while the plugin's own switch is on. KOReader still
--- decides whether the link is a note at all; one that is not is
--- followed as before.
function M.notePopup(quran, allow)
    if allow ~= false then return allow end
    if not notePopupsOn(quran) then return allow end
    return true
end

--- The "Setup" row of the Quran menu, with its rows. A row that is a
--- switch of KOReader's carries KOReader's name for it; a help text holds
--- one sentence on a line.
function M.menuItem(quran)
    local UIManager = require("ui/uimanager")
    local InfoMessage = require("ui/widget/infomessage")
    -- KOReader's own names of its three switches in the first tab of its
    -- menu, as its menu writes them (and translates them)
    local NOTES_NAME = _("Hide non-linear fragments")
    local USE_NAME = _("Use stable page numbers")
    local MARGIN_NAME = _("Show stable page numbers in margin")
    local W = M.words()
    -- what the plugin sets for a new Quran book, as a list: for the help of
    -- the two rows that do it
    local function setupList(margins)
        return sentences(
            bullet(_("embedded style and fonts: on")),
            bullet(_("font weight: 0")),
            bullet(margins),
            bullet(W.turns_line),
            bullet(notesLine()),
            bullet(labelsLine()))
    end
    return {
        text = _("Setup"),
        help_text = sentences(
            _("KOReader's settings for a Quran book: embedded style and fonts, font weight, margins, page turns, non-linear fragments, stable page numbers."),
            _("And gestures for the plugin's actions.")),
        sub_item_table = {
            {
                text_func = function()
                    local state = M.styleState(quran)
                    if state == "on" then
                        return W.row_style_on
                    elseif state == "off" then
                        return W.row_style_off
                    end
                    return W.row_style_closed
                end,
                help_text = sentences(
                    _("A Quran book needs \"Embedded Style\" and \"Embedded Fonts\" on."),
                    _("With them off, the Quran text shows in a fallback font and the layout breaks."),
                    _("In KOReader: bottom menu, last tab.")),
                enabled_func = function() return M.styleState(quran) ~= "none" end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    if M.styleState(quran) == "off" then
                        if touchmenu_instance and touchmenu_instance.closeMenu then
                            touchmenu_instance:closeMenu()
                        end
                        M.switchOn(quran)
                    else
                        UIManager:show(InfoMessage:new{
                            text = sentences(_("Embedded style and fonts are on."), W.nothing),
                        })
                    end
                end,
            },
            {
                text_func = function()
                    local w = M.weightState(quran)
                    if w == nil then
                        return W.row_weight_closed
                    elseif w == 0 then
                        return W.row_weight_zero
                    end
                    return string.format(W.row_weight, weightText(w))
                end,
                help_text = sentences(
                    _("The Quran fonts have one weight."),
                    _("With a font weight other than 0, KOReader draws thinner or thicker lines than the font has."),
                    _("In KOReader: bottom menu, \"Font Weight\".")),
                enabled_func = function() return M.weightState(quran) ~= nil end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local w = M.weightState(quran)
                    if w ~= nil and w ~= 0 then
                        M.resetWeight(quran)
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    else
                        UIManager:show(InfoMessage:new{
                            text = sentences(_("The font weight is 0."), W.nothing),
                        })
                    end
                end,
            },
            {
                text_func = function()
                    local st = M.marginState(quran)
                    if st == nil then return W.row_margins_closed end
                    local t, s = marginPlan(st.top, st.fit_top, st.sides, st.fit_side)
                    return marginWords(st.top, t, st.sides, s)
                end,
                help_text = sentences(
                    _("The plugin's top bar needs room in the top margin."),
                    _("KOReader's page numbers in the margin need room in the side margins."),
                    _("An arrow shows what a tap sets."),
                    _("A tap only raises a margin."),
                    _("KOReader then lays the book out again.")),
                enabled_func = function() return M.marginState(quran) ~= nil end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local st = M.marginState(quran)
                    if st == nil then return end
                    local t, s = marginPlan(st.top, st.fit_top, st.sides, st.fit_side)
                    if t or s then
                        M.setMargins(quran, t, s)
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    else
                        UIManager:show(InfoMessage:new{ text = nothingToDo(st) })
                    end
                end,
            },
            {
                text_func = function()
                    local state = M.turnsState(quran)
                    if state == "rtl" then
                        return W.row_turns_rtl
                    elseif state == "ltr" then
                        return W.row_turns_ltr
                    end
                    return W.row_turns_closed
                end,
                help_text = sentences(
                    _("Which way this book's pages turn."),
                    _("Right to left: the next page is a tap on the left or a swipe to the right."),
                    _("A tap here switches it for this book."),
                    _("In KOReader: \"Invert page turn taps and swipes\" (gear menu > Taps and gestures > Page turns).")),
                enabled_func = function() return M.turnsState(quran) ~= nil end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local state = M.turnsState(quran)
                    if state == nil then return end
                    M.setTurns(quran, state ~= "rtl")
                    if touchmenu_instance and touchmenu_instance.updateItems then
                        touchmenu_instance:updateItems()
                    end
                end,
            },
            {
                text_func = function()
                    return switchRow(NOTES_NAME, (M.notesState(quran)))
                end,
                help_text = sentences(
                    _("The Quran books keep footnotes and popup texts in a part at the end: a non-linear fragment."),
                    _("On: its pages are not counted, and the book ends with the last surah."),
                    _("The texts still open from their marks and from the contents list."),
                    _("A tap here switches it for this book, as KOReader's own row does."),
                    _("KOReader's page count follows once KOReader has laid the book out again."),
                    W.single_page,
                    _("In KOReader: first tab of the menu.")),
                enabled_func = function()
                    local state = M.notesState(quran)
                    return state == "on" or state == "off"
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local state, can, why = M.notesState(quran)
                    if state ~= "on" and state ~= "off" then return end
                    if not can then
                        -- KOReader's own row is greyed here: say why
                        UIManager:show(InfoMessage:new{
                            text = (why == "custom") and _("Custom hidden flows are in use for this book.")
                                or W.single_page,
                        })
                        return
                    end
                    if M.setNotes(quran, state ~= "on") == "no" then
                        -- KOReader did not take its own event: say so, claim nothing
                        UIManager:show(InfoMessage:new{ text = _("KOReader did not switch this.") })
                    end
                    if touchmenu_instance and touchmenu_instance.updateItems then
                        touchmenu_instance:updateItems()
                    end
                end,
            },
            {
                text_func = function()
                    local st = M.pagesState(quran)
                    if type(st) == "table" then return switchRow(USE_NAME, st.use and "on" or "off") end
                    return switchRow(USE_NAME, st)
                end,
                help_text = sentences(
                    _("The Quran books carry the page numbers of their printed mushaf."),
                    _("KOReader calls them stable page numbers."),
                    _("On: KOReader shows them wherever it shows a page number (status bar, Go to, bookmarks)."),
                    _("Off: it counts the screen's pages."),
                    _("A tap here switches it for this book."),
                    _("In KOReader: first tab of the menu > Settings > Stable page numbers.")),
                enabled_func = function() return type(M.pagesState(quran)) == "table" end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local st = M.pagesState(quran)
                    if type(st) ~= "table" then return end
                    M.setPages(quran, not st.use, nil)
                    if touchmenu_instance and touchmenu_instance.updateItems then
                        touchmenu_instance:updateItems()
                    end
                end,
            },
            {
                text_func = function()
                    local st = M.pagesState(quran)
                    if type(st) == "table" then return switchRow(MARGIN_NAME, st.margin and "on" or "off") end
                    return switchRow(MARGIN_NAME, st)
                end,
                help_text = sentences(
                    _("On: the printed mushaf's page number stands in the margin where that page starts."),
                    _("A tap here switches it for this book."),
                    _("When the side margins are too small for the numbers, the plugin asks whether to raise them."),
                    _("In KOReader: first tab of the menu > Settings > Stable page numbers.")),
                enabled_func = function() return type(M.pagesState(quran)) == "table" end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local st = M.pagesState(quran)
                    if type(st) ~= "table" then return end
                    local function redraw()
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    end
                    M.setPages(quran, nil, not st.margin)
                    redraw()
                    if not st.margin then M.askSideMargins(quran, redraw) end
                end,
            },
            {
                text_func = function()
                    if M.styleState(quran) == "none" then return W.row_again_closed end
                    return W.row_again
                end,
                help_text = sentences(
                    _("Sets the open book up as the plugin sets up a new Quran book:"),
                    setupList(_("margins: your defaults, raised for the top bar and the page numbers")),
                    _("It also lowers a margin that is larger than a new book would get."),
                    _("It shows the changes and asks first.")),
                enabled_func = function() return M.styleState(quran) ~= "none" end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    M.askSetUpAgain(quran, function()
                        if touchmenu_instance and touchmenu_instance.updateItems then
                            touchmenu_instance:updateItems()
                        end
                    end, function()
                        if touchmenu_instance and touchmenu_instance.closeMenu then
                            touchmenu_instance:closeMenu()
                        end
                    end)
                end,
            },
            {
                text = W.row_auto,
                help_text = sentences(
                    _("When the plugin first meets a Quran book of this project, it sets it up:"),
                    setupList(_("margins: raised for the top bar and the page numbers")),
                    _("Embedded style and fonts are switched on in any case: the Quran text needs them."),
                    _("The other settings are only set where the book has none of its own."),
                    _("It does this once per book, tells you, and never changes your defaults."),
                    _("It also asks when the top bar needs a larger top margin.")),
                checked_func = function() return guardOn(quran) end,
                callback = function()
                    quran.settings:saveSetting("style_guard", not guardOn(quran))
                    quran.settings:flush()
                end,
            },
            {
                text = W.row_popups,
                help_text = sentences(
                    _("KOReader draws a note popup, and a dictionary entry shown as HTML, in Noto Sans."),
                    _("Arabic, Urdu, Persian, Bengali and Hindi letters come from a fallback font, and two Arabic signs of blessing show as empty boxes."),
                    _("With this on, those scripts get the fonts KOReader ships for them (Noto Naskh Arabic, Noto Sans Bengali, Noto Sans Devanagari) while a Quran book is open."),
                    _("On KOReader's older engine only the two signs of blessing get a font: a font change there cuts held words into pieces."),
                    _("A dictionary with its own stylesheet or resource folder keeps its own look.")),
                checked_func = function() return popupFontsOn(quran) end,
                callback = function()
                    quran.settings:saveSetting("popup_script_fonts", not popupFontsOn(quran))
                    quran.settings:flush()
                end,
            },
            {
                text = _("Notes in a popup in Quran books"),
                help_text = sentences(
                    _("KOReader has one switch for all books: \"Show footnotes in popup\" (gear menu > Taps and gestures > Links)."),
                    _("It is off in a fresh KOReader: a tap on a note mark then jumps to the notes page."),
                    _("The Quran books show a translation or their notes in that popup."),
                    _("With this on, a tap on a note mark in a Quran book opens the popup whatever that switch says."),
                    _("KOReader's switch is not changed, and other books are not touched.")),
                checked_func = function() return notePopupsOn(quran) end,
                callback = function()
                    quran.settings:saveSetting("note_popups", not notePopupsOn(quran))
                    quran.settings:flush()
                end,
                separator = true,
            },
            {
                text_func = function()
                    local mod = gesturesModule(quran)
                    local n = mod and mod.boundCount(quran) or 0
                    if n == 0 then return _("Gestures: none set") end
                    return string.format(_("Gestures: %d set"), n)
                end,
                help_text = sentences(
                    _("Give the plugin's actions (quick panel, go to ayah, Explorer and more) a gesture, or remove one."),
                    _("The same gestures also appear in KOReader's own gesture manager.")),
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    local mod = gesturesModule(quran)
                    if mod then
                        mod.showScreen(quran, function()
                            if touchmenu_instance and touchmenu_instance.updateItems then
                                touchmenu_instance:updateItems()
                            end
                        end)
                    end
                end,
            },
        },
    }
end

return M
