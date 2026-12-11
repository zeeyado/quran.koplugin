--[[--
quran_home.lua: the Quran home. A full-screen window with four tabs at its
foot (the maintainer chose this shape on 2026-12-10, from three prototypes
tried in KOReader):
  Read     the card, "Continue" (no book open: the last Quran book, where
           the reader stopped, its progress) or "Back to the book" (in a
           Quran book); under it up to six covers of the reader's other
           Quran books, headed "Your Quran books" with "All N" to My books
  Quran    Surahs, Juz, Go to ayah, Search
  Study    the Explorer's three groups
  Library  My books, Get books, Content & features, Library & assets, and
           what needs a look (with a count on the tab when something does)
The tabs and the rows of each are the table TABS, the rows the table of
doors below it: a change of the tabs' division or names is made there.

It opens from the Quran menu's row "Quran home", the gesture "Quran: home",
and Quran:launch() for launchers (main.lua); nothing takes over KOReader's
start. A title bar with ☰ (Quran settings, the whole Explorer) and ✕; a
Back key closes it; a swipe down from the top opens KOReader's own menu, as
in a book. A door opens the plugin's own screen over the home: the
Explorer's screens come back to the home with ←, one press for each screen
the door opened, or at once with a long press on ← (quran_browser.lua's
option for the home); a jump into the book closes the home with them. The
home goes away when a book opens.

It shows what the plugin keeps and asks nobody (quran_home_data.lua): no
network; the covers come from a kept copy after their first read.

Patterns read in other KOReader plugins (no code copied): a read-only
overview over existing screens with a swipe down for KOReader's menu
(VocabDeck), tabs with the active one bold and underlined and a count
badge (Storefront), a bar that leaves the corners free for KOReader's
corner gestures (ZenOS). GPL-3.0.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local IconWidget = require("ui/widget/iconwidget")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffiutil = require("ffi/util")
local logger = require("logger")
local _ = require("gettext")
local Screen = Device.screen
local T = ffiutil.template

local M = {}

local CHEVRON = "\226\128\186"   -- ›

--- The tabs, in their order at the foot of the window, each with its rows
--- (doors, named as in the table of doors). Read draws the card and the
--- covers; Library adds what needs a look under its rows. KOReader's own
--- icons.
M.TABS = {
    { id = "read", label = _("Read"), icon = "book.opened" },
    { id = "quran", label = _("Quran"), icon = "appbar.navigation",
      rows = { "surahs", "juz", "goto_ayah", "search" } },
    { id = "study", label = _("Study"), icon = "appbar.typeset",
      rows = { "language", "themes", "reading" } },
    { id = "library", label = _("Library"), icon = "appbar.filebrowser",
      rows = { "my_books", "get_books", "content", "library" }, needs = true },
}

--- The shape of a cover's place: our books' covers are 1200 x 1600
local COVER_RATIO = 3 / 4

local function su(v) return Screen:scaleBySize(v) end

-- ---------------------------------------------------------------------
-- Widgets
-- ---------------------------------------------------------------------

--- Something to tap: its content, a callback, and a text by which the
--- rig's tap finds it (as it finds a button)
local Tap = InputContainer:extend{ callback = nil, text = nil }

function Tap:init()
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = size.w, h = size.h }
    self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } } }
end

function Tap:onTapSelect()
    if self.callback then self.callback() end
    return true
end

function Tap:onTapSelectButton() return self:onTapSelect() end

--- A row of a list: the text on the left; a count and › on the right; a
--- line under it
local Row = InputContainer:extend{
    text = nil, right = nil, callback = nil, width = nil, height = nil,
    bold = false, separator = true, font_size = 18,
}

function Row:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    if self.callback then
        self.ges_events = { TapSelect = { GestureRange:new{ ges = "tap", range = self.dimen } } }
    end
    local pad = Size.padding.large
    local right = HorizontalGroup:new{ align = "center" }
    if self.right then
        right[#right + 1] = TextWidget:new{ text = self.right, face = Font:getFace("cfont", self.font_size - 3) }
    end
    if self.callback then
        right[#right + 1] = HorizontalSpan:new{ width = Size.padding.default }
        right[#right + 1] = TextWidget:new{ text = CHEVRON, face = Font:getFace("cfont", self.font_size + 2) }
    end
    local left = TextWidget:new{ text = self.text or "", bold = self.bold,
        face = Font:getFace("cfont", self.font_size),
        max_width = self.width - 2 * pad - right:getSize().w - Size.padding.large }
    local line_h = self.separator and Size.line.thin or 0
    local h = self.height - line_h
    local vg = VerticalGroup:new{ align = "left",
        OverlapGroup:new{
            dimen = Geom:new{ w = self.width, h = h },
            LeftContainer:new{ dimen = Geom:new{ w = self.width, h = h },
                HorizontalGroup:new{ HorizontalSpan:new{ width = pad }, left } },
            RightContainer:new{ dimen = Geom:new{ w = self.width, h = h },
                HorizontalGroup:new{ right, HorizontalSpan:new{ width = pad } } },
        },
    }
    if self.separator then
        vg[#vg + 1] = LineWidget:new{ background = Blitbuffer.COLOR_LIGHT_GRAY,
            dimen = Geom:new{ w = self.width, h = line_h } }
    end
    self[1] = vg
end

function Row:onTapSelect()
    if self.callback then self.callback() end
    return true
end

function Row:onTapSelectButton() return self:onTapSelect() end

-- ---------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------

local Home = InputContainer:extend{
    quran = nil,
    data = nil,          -- quran_home_data.lua
    tab = "read",
    covers_fullscreen = true,
}
M.Home = Home

function Home:init()
    self:setDimen()
    self.key_events = {}
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
        self.key_events.ShowKOReaderMenu = { { "Menu" } }
    end
    self:load()
    self:build()
end

function Home:setDimen()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.ges_events = {}
    if Device:isTouchDevice() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    end
    -- where a swipe down opens KOReader's menu in a book: the top of the
    -- screen, as KOReader's own settings name it
    local zone = G_defaults and G_defaults:readSetting("DTAP_ZONE_MENU")
    if type(zone) ~= "table" then zone = { x = 0, y = 0, w = 1, h = 1 / 8 } end
    self.menu_zone = Geom:new{ x = math.floor(W * zone.x), y = math.floor(H * zone.y),
        w = math.floor(W * zone.w), h = math.floor(H * zone.h) }
end

--- What the home shows, read again (at the start, and when a screen opened
--- from it has closed: something may have changed there)
function Home:load()
    local D, q = self.data, self.quran
    self.books = D.books(q)
    self.info = D.cardInfo(q, self.books)
    self.needs = D.needs(q, self.books)
end

function Home:doors()
    local home, q = self, self.quran
    local A = self.data.assets(q)
    local function explorer(land) return function() home:openExplorer(land) end end
    local function library(name)
        return explorer(function(b) if A and A[name] then A[name](b) end end)
    end
    local function group(title, build)
        return explorer(function(b) b:navigateForward(title, b[build](b)) end)
    end
    return {
        surahs = { text = _("Surahs"), right = "114", open = explorer(function(b) b:showSurahList() end) },
        juz = { text = _("Juz"), right = "30", open = explorer(function(b) b:showJuzList() end) },
        goto_ayah = { text = _("Go to ayah"), open = function() home:showGoto() end },
        search = { text = _("Search"), open = function() home:askSearch() end },
        language = { text = _("Language & roots"),
            open = group(_("Language & roots"), "buildLanguageItems") },
        themes = { text = _("Themes & connections"),
            open = group(_("Themes & connections"), "buildConnectionsItems") },
        reading = { text = _("Reading"), open = group(_("Reading"), "buildReadingItems") },
        my_books = { text = _("My books"), right = tostring(#self.books), open = library("showMyBooks") },
        get_books = { text = _("Get books"), open = library("showBooks") },
        content = { text = _("Content & features"), open = library("showData") },
        library = { text = _("Library & assets"), open = library("showLibrary") },
    }
end

function Home:build()
    local W, H = self.dimen.w, self.dimen.h
    local pad = su(16)
    local inner_w = W - 2 * pad
    self.places = { tabs = {}, covers = {} }
    local doors = self:doors()
    local title = self:titleBar()
    local bar, bar_h = self:tabBar(self.data.needsTotal(self.needs))
    local body_h = H - title:getSize().h - bar_h
    local body = VerticalGroup:new{ align = "left" }
    local function add(w) body[#body + 1] = w end
    local function gap(h) add(VerticalSpan:new{ width = h }) end
    local function row(door, key, text, right)
        local r = Row:new{ text = text or door.text, right = right or door.right, callback = door.open,
            width = inner_w, height = su(52) }
        self.places[key] = r
        add(r)
    end
    gap(su(12))
    local tab
    for _i, t in ipairs(M.TABS) do
        if t.id == self.tab then tab = t end
    end
    tab = tab or M.TABS[1]
    if tab.id == "read" then
        self:readTab(body, inner_w, body_h, doors)
    end
    for _i, id in ipairs(tab.rows or {}) do
        if doors[id] then row(doors[id], id) end
    end
    if tab.needs and #self.needs > 0 then
        gap(su(18))
        add(Row:new{ text = _("Needs a look"), bold = true, width = inner_w, height = su(34) })
        for _i, it in ipairs(self.needs) do
            row(it.kind == "books" and doors.my_books or doors.content, "needs_" .. it.kind,
                it.text, tostring(it.count))
        end
    end
    -- the body keeps its height (a FrameContainer's height only paints), so
    -- that the bar stands at the foot of the screen on every tab
    self[1] = FrameContainer:new{
        width = W, height = H, padding = 0, margin = 0, bordersize = 0,
        background = Blitbuffer.COLOR_WHITE,
        VerticalGroup:new{ align = "left",
            title,
            WidgetContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = W, h = body_h },
                FrameContainer:new{ padding = 0, padding_left = pad, bordersize = 0, margin = 0, body } },
            bar,
        },
    }
end

--- Read: the card, then the covers of the reader's other Quran books
function Home:readTab(body, inner_w, body_h, doors)
    local home, D = self, self.data
    local info = self.info
    local card = self:card(info, inner_w, su(160), function()
        if info and info.in_book then
            home:closeHome()
        elseif info then
            home:openBook(info.file)
        elseif home.quran.openBookAt then
            -- no Quran book known: KOReader's own picker of the plugin
            home.quran:openBookAt()
        end
    end)
    self.places.continue = card
    body[#body + 1] = card
    body[#body + 1] = VerticalSpan:new{ width = su(14) }
    local header = Row:new{ text = _("Your Quran books"), bold = true, width = inner_w,
        height = su(34), separator = false, right = T(_("All %1"), #self.books),
        callback = doors.my_books.open }
    self.places.my_books = header
    body[#body + 1] = header
    body[#body + 1] = VerticalSpan:new{ width = su(6) }
    local shelf = D.shelf(self.books, info and info.file,
        info and info.file and ffiutil.realpath(info.file), 6)
    if #shelf == 0 then
        local r = Row:new{ text = doors.get_books.text, callback = doors.get_books.open,
            width = inner_w, height = su(52) }
        self.places.get_books_shelf = r
        body[#body + 1] = r
        return
    end
    -- two rows of three covers, as large as the room left allows; one row of
    -- them all when that makes them larger (a turned screen)
    local row_gap = su(14)
    local room = body_h - body:getSize().h - su(12)
    body:resetLayout()   -- a VerticalGroup keeps its first measure
    local per_row, cover_w, cover_h = D.shelfLayout(#shelf, inner_w, room, su(220), row_gap, COVER_RATIO)
    local col_gap = math.floor((inner_w - per_row * cover_w) / (per_row - 1))
    local line
    for i, rec in ipairs(shelf) do
        if (i - 1) % per_row == 0 then
            if line then
                body[#body + 1] = line
                body[#body + 1] = VerticalSpan:new{ width = row_gap }
            end
            line = HorizontalGroup:new{ align = "top" }
        else
            line[#line + 1] = HorizontalSpan:new{ width = col_gap }
        end
        local cover = Tap:new{ self:coverBox(rec, cover_w, cover_h),
            callback = function() home:openBook(rec.path) end,
            text = "cover: " .. (rec.title or "?") }
        self.places.covers[#self.places.covers + 1] = cover
        line[#line + 1] = cover
    end
    if line then body[#body + 1] = line end
end

--- A cover in a thin frame that hugs the picture, centred in a place of
--- w x h; the title in a frame of the place's size when there is no cover
function Home:coverBox(rec, w, h)
    local path = type(rec) == "table" and rec.path or rec
    local bw = Size.border.thin
    local doc = self.quran.ui and self.quran.ui.document
    local file
    if path then
        local ok, res = pcall(self.data.coverFile, path, w - 2 * bw, h - 2 * bw, doc)
        if ok then
            file = res
        else
            logger.info("quran.koplugin: home: cover failed for", path, tostring(res))
        end
    end
    local framed
    if file then
        framed = FrameContainer:new{ padding = 0, margin = 0, bordersize = bw,
            background = Blitbuffer.COLOR_WHITE, ImageWidget:new{ file = file } }
    else
        local title = type(rec) == "table" and rec.title or (path and path:match("([^/]+)$")) or "?"
        framed = FrameContainer:new{ padding = 0, margin = 0, bordersize = bw,
            background = Blitbuffer.COLOR_WHITE,
            CenterContainer:new{ dimen = Geom:new{ w = w - 2 * bw, h = h - 2 * bw },
                TextBoxWidget:new{ text = title, face = Font:getFace("xx_smallinfofont"),
                    width = w - 2 * bw - 2 * Size.padding.small, alignment = "center",
                    height = h - 2 * bw - 2 * Size.padding.small, height_overflow_show_ellipsis = true } } }
    end
    return CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, framed }
end

--- The card: the book's cover, the place, the book, the progress
function Home:card(info, width, height, callback)
    local D = self.data
    local bs = Size.border.window
    local pad = Size.padding.large
    local thumb_h = height - 2 * bs - 2 * Size.padding.default
    local thumb_w = math.floor(thumb_h * COVER_RATIO)
    local text_w = width - 2 * bs - thumb_w - 3 * pad
    local lines = VerticalGroup:new{ align = "left" }
    local function add(w) lines[#lines + 1] = w end
    if info then
        add(TextWidget:new{ text = info.in_book and _("Back to the book") or _("Continue"),
            max_width = text_w, face = Font:getFace("cfont", 15), fgcolor = Blitbuffer.COLOR_DARK_GRAY })
        if info.place then
            add(VerticalSpan:new{ width = Size.padding.small })
            add(TextWidget:new{ text = info.place, face = Font:getFace("cfont", 22), bold = true,
                max_width = text_w })
        end
        add(VerticalSpan:new{ width = Size.padding.small })
        local face = Font:getFace("cfont", 14)
        add(TextBoxWidget:new{ text = info.title or "", face = face, width = text_w,
            height = math.ceil(2 * 1.3 * face.size) + 2, height_overflow_show_ellipsis = true })
        local pct = D.percentLabel(info.percent)
        if pct then
            add(TextWidget:new{ text = pct, face = Font:getFace("cfont", 14),
                fgcolor = Blitbuffer.COLOR_DARK_GRAY })
        end
    else
        add(TextWidget:new{ text = _("Open a Quran book"), face = Font:getFace("cfont", 20), bold = true,
            max_width = text_w })
    end
    -- never draw lines over the card's border: it grows when they need it
    local need = lines:getSize().h + 2 * bs + 2 * Size.padding.default
    if need > height then height = need end
    local cover = info and self:coverBox(info.file, thumb_w, thumb_h)
        or FrameContainer:new{ width = thumb_w, height = thumb_h, bordersize = Size.border.thin,
            padding = 0, VerticalSpan:new{ width = 1 } }
    local content = HorizontalGroup:new{ align = "center",
        HorizontalSpan:new{ width = pad }, cover, HorizontalSpan:new{ width = pad }, lines }
    local frame = FrameContainer:new{
        width = width, height = height, padding = 0, margin = 0, bordersize = bs,
        radius = Size.radius.window, background = Blitbuffer.COLOR_WHITE,
        LeftContainer:new{ dimen = Geom:new{ w = width - 2 * bs, h = height - 2 * bs }, content },
    }
    return Tap:new{ frame, callback = callback, text = "Continue card" }
end

function Home:titleBar()
    local TitleBar = require("ui/widget/titlebar")
    local home = self
    self.title_bar = TitleBar:new{
        width = self.dimen.w, fullscreen = true, title = _("Quran"),
        with_bottom_line = true,
        left_icon = "appbar.menu",
        left_icon_tap_callback = function() home:showTitleMenu() end,
        close_callback = function() home:closeHome() end,
        show_parent = self,
    }
    return self.title_bar
end

--- The bar of tabs at the foot: the active tab bold and underlined, a
--- count on Library when something needs a look
function Home:tabBar(badge)
    local W = self.dimen.w
    local corner, tab_w = self.data.tabPlaces(W, #M.TABS)
    local icon, bar_h = su(28), su(70)
    local home = self
    local row = HorizontalGroup:new{ align = "top", HorizontalSpan:new{ width = corner } }
    for _i, t in ipairs(M.TABS) do
        local active = t.id == self.tab
        local label = HorizontalGroup:new{ align = "center",
            TextWidget:new{ text = t.label, face = Font:getFace("cfont", 15), bold = active,
                fgcolor = active and Blitbuffer.COLOR_BLACK or Blitbuffer.COLOR_DARK_GRAY } }
        if t.needs and badge and badge > 0 then
            label[#label + 1] = HorizontalSpan:new{ width = su(4) }
            label[#label + 1] = FrameContainer:new{ padding = su(1), padding_left = su(5),
                padding_right = su(5), bordersize = 0, radius = su(8),
                background = Blitbuffer.COLOR_BLACK,
                TextWidget:new{ text = tostring(badge), face = Font:getFace("cfont", 12), bold = true,
                    fgcolor = Blitbuffer.COLOR_WHITE } }
        end
        local stack = VerticalGroup:new{ align = "center",
            VerticalSpan:new{ width = su(6) },
            IconWidget:new{ icon = t.icon, width = icon, height = icon },
            VerticalSpan:new{ width = su(3) },
            label,
            VerticalSpan:new{ width = su(3) },
        }
        stack[#stack + 1] = active
            and LineWidget:new{ background = Blitbuffer.COLOR_BLACK,
                dimen = Geom:new{ w = label:getSize().w, h = su(3) } }
            or VerticalSpan:new{ width = su(3) }
        local id = t.id
        local cell = Tap:new{
            CenterContainer:new{ dimen = Geom:new{ w = tab_w, h = bar_h }, stack },
            text = t.label,
            callback = function() home:switchTab(id) end,
        }
        self.places.tabs[id] = cell
        row[#row + 1] = cell
    end
    return VerticalGroup:new{ align = "left",
        LineWidget:new{ background = Blitbuffer.COLOR_BLACK, dimen = Geom:new{ w = W, h = Size.line.medium } },
        row,
    }, bar_h + Size.line.medium
end

function Home:switchTab(id)
    if self.tab == id then return end
    self.tab = id
    self:build()
    UIManager:setDirty(self, "ui")
end

-- ---------------------------------------------------------------------
-- The doors' ways out
-- ---------------------------------------------------------------------

--- The Explorer over the home, at the screen `land` goes to (nil: its
--- start). ← from that screen, or a long press on it, shows the home
--- again; a jump into the book closes the home with the Explorer.
function Home:openExplorer(land)
    local actions = self.quran:_actionsModule()
    if not (actions and actions.showBrowser) then return end
    local home = self
    actions.showBrowser(self.quran, land, {
        close_home = function() home:closeHome() end,
        on_close = function() home:refreshLater() end,
    })
end

--- The plugin's go-to over the home: Go closes the home first, so that the
--- book shows the place (or the book opens there, with no book open)
function Home:showGoto()
    local actions = self.quran:_actionsModule()
    if not (actions and actions.showGotoAyah) then return end
    local home = self
    actions.showGotoAyah(self.quran, { before_go = function() home:closeHome() end })
end

--- The Explorer's search, asked over the home; the results open in the
--- Explorer (Cancel leaves the home as it was)
function Home:askSearch()
    local InputDialog = require("ui/widget/inputdialog")
    local home = self
    local dialog
    dialog = InputDialog:new{
        title = _("Search Quran text, topics, themes, roots"),
        input = "",
        buttons = { {
            { text = _("Cancel"), id = "close", callback = function() UIManager:close(dialog) end },
            { text = _("Search"), is_enter_default = true, callback = function()
                local q = dialog:getInputText()
                UIManager:close(dialog)
                if q and q:match("%S") then
                    home:openExplorer(function(b) b:showSearchResults(q) end)
                end
            end },
        } },
    }
    UIManager:show(dialog)
    dialog:onShowKeyboard()
end

--- Open a book where KOReader left it (the home goes when it opens)
function Home:openBook(file)
    local ReaderUI = require("apps/reader/readerui")
    local ui = ReaderUI.instance
    if ui and ui.document and ui.document.file == file then
        self:closeHome()
    elseif ui then
        ui:switchDocument(file)
    else
        ReaderUI:showReader(file)
    end
end

--- ☰: the Quran settings over the home, and the whole Explorer
function Home:showTitleMenu()
    local ButtonDialog = require("ui/widget/buttondialog")
    local home, quran = self, self.quran
    local dialog
    dialog = ButtonDialog:new{
        shrink_unneeded_width = true,
        buttons = {
            { { text = _("Quran settings"), align = "left", callback = function()
                UIManager:close(dialog)
                if quran.showSettingsMenu then quran:showSettingsMenu() end
            end } },
            { { text = _("Open Quran Explorer"), align = "left", callback = function()
                UIManager:close(dialog)
                home:openExplorer(nil)
            end } },
        },
        anchor = function()
            local btn = home.title_bar and home.title_bar.left_button
            if btn and btn.image then return btn.image.dimen, true end   -- pops down
        end,
    }
    UIManager:show(dialog)
end

--- KOReader's own menu (of the book, or of the file browser) over the
--- home. ges: the swipe that asked for it; the reader's own choice of how
--- the menu opens is kept (opened by a tap only: no swipe).
function Home:showKOReaderMenu(ges)
    local menu = self.quran.ui and self.quran.ui.menu
    if not (menu and menu.onShowMenu) then return false end
    if ges and menu.activation_menu == "tap" then return false end
    local tab
    if ges and menu._getTabIndexFromLocation then
        local ok, t = pcall(menu._getTabIndexFromLocation, menu, ges)
        if ok then tab = t end
    end
    menu:onShowMenu(tab)
    return true
end

function Home:onSwipe(_arg, ges)
    if not (ges and ges.direction == "south" and ges.pos) then return false end
    if self.menu_zone and not self.menu_zone:contains(ges.pos) then return false end
    return self:showKOReaderMenu(ges)
end

function Home:onShowKOReaderMenu()
    self:showKOReaderMenu(nil)
    return true
end

-- ---------------------------------------------------------------------
-- Coming and going
-- ---------------------------------------------------------------------

--- Read and draw again after a screen opened from the home has closed:
--- on the next tick, and only while the home is still up (a jump into the
--- book closes it right after)
function Home:refreshLater()
    local home = self
    UIManager:nextTick(function()
        if home._closed then return end
        home:load()
        home:build()
        UIManager:setDirty(home, "ui")
    end)
end

function Home:onClose()
    self:closeHome()
    return true
end

function Home:closeHome()
    if self._closed then return end
    self._closed = true
    UIManager:close(self, "flashui")
end

function Home:onCloseWidget()
    self._closed = true
    if self.quran and self.quran._home_window == self then self.quran._home_window = nil end
end

--- A book opens (KOReader tells every window): the home goes with the
--- file browser or the book it stood over
function Home:onShowingReader()
    self:closeHome()
end

--- The screen turned or changed its size: drawn again for it
function Home:onSetDimensions()
    self:setDimen()
    self:build()
    UIManager:setDirty(self, "full")
end

-- ---------------------------------------------------------------------
-- The way in
-- ---------------------------------------------------------------------

--- Show the home (main.lua: Quran:launch). One at a time: a home already
--- up is closed first.
function M.show(quran)
    -- in a book, a Quran book only: the home's doors open the Explorer, which
    -- serves Quran books and the file browser
    if quran.ui and quran.ui.document and not quran._is_quran_book then
        local InfoMessage = require("ui/widget/infomessage")
        UIManager:show(InfoMessage:new{
            text = _("The Quran home opens in a Quran book or in the file browser."),
        })
        return nil
    end
    local data = quran._homeDataModule and quran:_homeDataModule()
    if not data then return nil end
    local old = quran._home_window
    if old and not old._closed then old:closeHome() end
    local home = Home:new{ quran = quran, data = data }
    quran._home_window = home
    UIManager:show(home, "flashui")
    return home
end

return M
