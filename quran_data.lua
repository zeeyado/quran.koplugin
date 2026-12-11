--[[--
quran_data.lua: the one way the plugin finds and opens its data packages,
and the one call that tells every reader of them that a package changed.

A data package is an sqlite file named <name>-v<N>.sqlite ("lane-v1.sqlite",
"text_en_sahih-v2.sqlite"). The Library installs them into
<KOReader data>/data/quran; a developer may also keep them in the plugin's
own folder.

  find(quran, name)    the file of the HIGHEST N, in the first folder that
                       holds one (the install folder first, then the
                       plugin's folder). An older file left beside a newer
                       one is never opened.
  open(path, schema, words)
                       read-only; refused unless the file's meta table names
                       the schema the caller reads. words: the caller's own
                       texts for "cannot open" and "unsupported format".
  watch(mod)           a module that keeps what it found (a connection, a
                       path, a remembered absence) and forgets it in
                       mod.forgetData().
  changed()            after an install, an update or an uninstall: every
                       watching module forgets what it found, and every
                       connection opened here is closed, so the next query
                       finds the files anew. No restart.

The plugin loads its modules with dofile, some of them more than once in a
session (main.lua and the browser each load their own), so this module
keeps ONE state for the session, in package.loaded.
GPL-3.0.
]]

local KEY = "quran.koplugin/quran_data"
if type(package.loaded[KEY]) == "table" then
    return package.loaded[KEY]
end

local logger = require("logger")
local _ = require("gettext")

local M = {}
package.loaded[KEY] = M

-- How many times the data changed in this session.
M.generation = 0

-- Weak keys: a module or a connection nobody holds any more is let go.
local watchers = setmetatable({}, { __mode = "k" })
local opened = setmetatable({}, { __mode = "k" })

local function escPat(s)
    return (s:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"))
end

--- Pure: among the file names `entries`, the one of the package `name` with
--- the highest version ("<name>-v<N>.sqlite"), and its N; nil when none is.
function M.highest(entries, name)
    local pat = "^" .. escPat(name) .. "%-v(%d+)%.sqlite$"
    local best, best_n
    for _i, entry in ipairs(entries or {}) do
        local n = tonumber(entry:match(pat))
        if n and (not best_n or n > best_n) then
            best, best_n = entry, n
        end
    end
    return best, best_n
end

--- The folders a package is looked for in, in order: the install folder,
--- then the plugin's own folder.
function M.dirs(quran)
    local dirs = {}
    local ok, DataStorage = pcall(require, "datastorage")
    if ok and DataStorage then
        dirs[#dirs + 1] = DataStorage:getDataDir() .. "/data/quran"
    end
    if quran and quran.path then
        dirs[#dirs + 1] = quran.path
    end
    return dirs
end

--- The names in a folder; nil when it is no folder.
function M.list(dir)
    local lfs = require("libs/libkoreader-lfs")
    if lfs.attributes(dir, "mode") ~= "directory" then return nil end
    local names = {}
    pcall(function()
        for entry in lfs.dir(dir) do names[#names + 1] = entry end
    end)
    return names
end

--- The path of the highest version of the package `name`, or nil.
function M.find(quran, name)
    for _i, dir in ipairs(M.dirs(quran)) do
        local best = M.highest(M.list(dir), name)
        if best then return dir .. "/" .. best end
    end
end

--- Open the package file `path` read-only. schema: the schema_version its
--- meta table must name (nil: not checked). words = { cannot = ...,
--- unsupported = ... }: the caller's own texts. Returns the connection, or
--- nil and the reason.
function M.open(path, schema, words)
    words = words or {}
    local ok, SQ3 = pcall(require, "lua-ljsqlite3/init")
    if not ok then
        return nil, _("SQLite support not available in this KOReader build.")
    end
    local open_ok, conn = pcall(SQ3.open, path, "ro")
    if not open_ok or not conn then
        return nil, words.cannot
    end
    if schema then
        local ver_ok, ver = pcall(function()
            local stmt = conn:prepare("SELECT value FROM meta WHERE key='schema_version'")
            local row = stmt:step()
            stmt:close()
            return row and tostring(row[1])
        end)
        if not ver_ok or ver ~= schema then
            pcall(function() conn:close() end)
            return nil, words.unsupported
        end
    end
    opened[conn] = path
    return conn
end

--- A module that keeps what it found: changed() calls its forgetData().
function M.watch(mod)
    if type(mod) == "table" then watchers[mod] = true end
    return mod
end

--- A package was installed, updated or removed: every watching module
--- forgets what it found (its connections, its paths, a remembered
--- absence), then every connection opened here is closed.
function M.changed()
    M.generation = M.generation + 1
    local mods, conns = {}, {}
    for mod in pairs(watchers) do mods[#mods + 1] = mod end
    for conn in pairs(opened) do conns[#conns + 1] = conn end
    for _i, mod in ipairs(mods) do
        if type(mod.forgetData) == "function" then
            local ok, err = pcall(mod.forgetData)
            if not ok then
                logger.info("quran.koplugin: a module could not forget its data:", err)
            end
        end
    end
    for _i, conn in ipairs(conns) do
        opened[conn] = nil
        pcall(function() conn:close() end)
    end
    logger.info("quran.koplugin: data packages changed; closed", #conns, "connections,",
        #mods, "modules told")
end

return M
