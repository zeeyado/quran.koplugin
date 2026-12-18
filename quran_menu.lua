--[[--
quran_menu.lua: the Quran menu, built from the rows of quran_settings.lua.

KOReader's menu takes a row as a table of its fields: text or text_func,
help_text or help_text_func, checked_func, enabled_func, radio, callback,
keep_menu_open, separator, sub_item_table or sub_item_table_func. Each row
of the Quran menu is made here from one row of the registry
(quran_settings.ROWS): the registry's row says what the menu's row is (its
kind), what it says, and where it stands (`at`). A setting gets its row in
the menu by its row in the registry; nothing is written here for it.

The menu is built in both of KOReader's places: in a book, and in the file
browser, where no book is open (a row with only = "book" is left out
there).

M.made(row) names the registry's row a row of the menu was made from: the
harness checks that every row of the menu has one.
GPL-3.0.
]]

local QS = require("quran_settings")

local M = {}

-- the registry's row behind each row of the menu (weak keys: a menu that
-- is dropped takes its entries with it)
local MADE = setmetatable({}, { __mode = "k" })

local function made(item, r, member, choice)
    MADE[item] = { row = r, member = member, choice = choice }
    return item
end

--- The registry's row a row of the menu was made from: { row, member,
-- choice }; nil for a row another module made (Setup's own rows, the
-- translations' rows)
function M.made(item)
    return MADE[item]
end

local build

-- The rows that stand in a row of the registry, in the registry's order. A
-- family gives one row for each member; its line goes under the last.
function M.children(q, id, features)
    local bookless = not (q.ui and q.ui.document)
    local items = {}
    for _i, r in ipairs(QS.ROWS) do
        if r.at == id and not (r.only == "book" and bookless) then
            if r.members then
                local last
                for _j, member in ipairs(QS.membersOf(q, r) or {}) do
                    local item = build(q, r, features, member)
                    if item then
                        items[#items + 1] = item
                        last = item
                    end
                end
                if last and r.separator then last.separator = true end
            else
                local item = build(q, r, features)
                if item then items[#items + 1] = item end
            end
        end
    end
    return items
end

-- A choice's own rows: one radio for each of its values, then the rows that
-- stand in it. Without its list (the module that owns it is missing) the
-- row holds nothing.
local function choiceItems(q, r, features, member)
    local choices = QS.choicesOf(q, r)
    if not choices then return {} end
    local items = {}
    for _i, c in ipairs(choices) do
        local value = c.value
        items[#items + 1] = made({
            text = c.label,
            help_text = QS.helpOf(c.help),
            checked_func = function() return QS.get(q, r, member) == value end,
            radio = true,
            callback = function() QS.set(q, r, value, member) end,
        }, r, member, c)
    end
    if r.separator_after_choices and #items > 0 then items[#items].separator = true end
    for _i, item in ipairs(M.children(q, r.id, features)) do
        items[#items + 1] = item
    end
    return items
end

-- One row of the menu from one row of the registry (and one member of a
-- family); nil for a row the menu does not show.
build = function(q, r, features, member)
    local kind = r.kind
    local help = QS.helpOf(r.help)
    local item
    if kind == "group" then
        item = { text = QS.labelOf(r, member), help_text = help }
        if r.items then
            if r.lazy then
                item.sub_item_table_func = function() return r.items(q) end
            else
                item.sub_item_table = r.items(q)
            end
        elseif r.needs and not r.needs(q) then
            item.sub_item_table = {}
        else
            item.sub_item_table = M.children(q, r.id, features)
        end
    elseif kind == "door" then
        if r.item then
            -- a row another module makes whole (Setup's); a fault there
            -- leaves the row out, never the menu
            local ok, row = pcall(r.item, q)
            if ok and row then return made(row, r, member) end
            return nil
        end
        item = {
            text = QS.labelOf(r, member),
            help_text = help,
            callback = function() r.open(q, member) end,
        }
    elseif kind == "switch" then
        item = {
            text = QS.labelOf(r, member),
            help_text = help,
            checked_func = function() return QS.isOn(q, r, member) end,
            callback = function() QS.toggle(q, r, member) end,
        }
    elseif kind == "choice" then
        if member and member.locked and r.locked then
            -- a member that offers no choice: its row says so, and a tap
            -- says why
            local lock_help = QS.helpOf(r.locked.help)
            item = {
                text = r.locked.label(member),
                help_text = lock_help,
                keep_menu_open = true,
                callback = function()
                    local InfoMessage = require("ui/widget/infomessage")
                    require("ui/uimanager"):show(InfoMessage:new{ text = lock_help })
                end,
            }
        else
            item = {
                text_func = function() return QS.textOf(q, r, member) end,
                help_text = help,
            }
            if r.lazy then
                item.sub_item_table_func = function() return choiceItems(q, r, features, member) end
            else
                item.sub_item_table = choiceItems(q, r, features, member)
            end
        end
    elseif kind == "number" then
        item = {
            text_func = function() return QS.textOf(q, r) end,
            help_text = help,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local SpinWidget = require("ui/widget/spinwidget")
                require("ui/uimanager"):show(SpinWidget:new{
                    value = QS.get(q, r),
                    value_min = r.min,
                    value_max = r.max,
                    default_value = QS.defaultOf(r),
                    title_text = r.title,
                    info_text = r.info,
                    callback = function(spin)
                        QS.set(q, r, spin.value, nil, touchmenu_instance)
                    end,
                })
            end,
        }
    elseif kind == "folder" then
        item = {
            text_func = function() return QS.textOf(q, r) end,
            -- the help, then the whole path of the folder in use
            help_text_func = function()
                local dir = QS.get(q, r)
                return help .. (dir and ("\n\n" .. r.now .. " " .. dir) or "")
            end,
            keep_menu_open = true,
            callback = function(touchmenu_instance)
                local PathChooser = require("ui/widget/pathchooser")
                require("ui/uimanager"):show(PathChooser:new{
                    select_directory = true,
                    select_file = false,
                    path = QS.get(q, r),
                    onConfirm = function(dir)
                        QS.set(q, r, dir, nil, touchmenu_instance)
                    end,
                })
            end,
        }
    elseif kind == "book" then
        item = {
            text_func = function() return QS.textOf(q, r) end,
            help_text = help,
            callback = function() r.open(q) end,
            keep_menu_open = true,
        }
    else
        -- a setting without a row of its own ("value", "old")
        return nil
    end
    if r.enabled then
        item.enabled_func = function() return QS.isEnabled(q, r, member, features) end
    end
    if r.separator and not r.members then item.separator = true end
    return made(item, r, member)
end

--- One row of the menu from the registry's row of that id (a group with
-- all its rows)
function M.item(q, id, features)
    return build(q, QS.row(id), features)
end

--- KOReader's call (main.lua Quran:addToMainMenu): the Quran menu, in a
-- book or in the file browser. features: what this build of the plugin has
-- switched on ({ hizb = true }).
function M.addToMainMenu(q, menu_items, features)
    local top = QS.row("top")
    menu_items.quran = made({
        text = top.label,
        sorting_hint = "tools",
        sub_item_table = M.children(q, "top", features),
    }, top)
end

return M
