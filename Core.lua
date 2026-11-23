-- PlayerMarks core: saved data, player keys, settings and a tiny event bus.
-- Every other module talks to the data only through the ns.* functions below.

local ADDON, ns = ...
ns.ADDON = ADDON

ns.issecret = issecretvalue or function() return false end
local issecret = ns.issecret

---------------------------------------------------------------------------
-- Mark kinds. To add a new kind, add an entry here and to KIND_ORDER:
-- the menu, nameplates, list window, sharing and slash commands pick it up.
-- `code` is the one-letter id used in share strings: never change an existing one.
---------------------------------------------------------------------------
ns.STYLES = {
    toxic = {
        code       = "t",
        label      = "Toxic",
        menuColor  = "e8204f",
        text       = { 0.91, 0.13, 0.31 }, -- crimson name
        glow       = { 0.72, 0.08, 0.90 }, -- venom purple glow
        glowWeight = 1.0, -- relative glow strength (bright hues look stronger in ADD mode)
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", -- skull
        iconName   = "Skull",
    },
    aggressive = {
        code       = "a",
        label      = "Aggressive",
        menuColor  = "ff4a1a",
        text       = { 1.00, 0.29, 0.10 },
        glow       = { 1.00, 0.22, 0.04 },
        glowWeight = 0.9,
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7", -- cross
        iconName   = "Cross",
    },
    friendly = {
        code       = "f",
        label      = "Friendly",
        menuColor  = "b8f5b0",
        text       = { 0.72, 0.96, 0.69 }, -- pale green
        glow       = { 0.45, 0.95, 0.40 },
        glowWeight = 0.6,
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", -- star
        iconName   = "Star",
    },
}
-- Worst first: menus, list columns, exports and help text follow this order.
ns.KIND_ORDER = { "toxic", "aggressive", "friendly" }

-- Joins one formatted string per kind, e.g.
--   ns.FormatKinds(function(s) return s.label end, ", ") -> "Toxic, Aggressive, Friendly"
-- lastSep (optional) replaces the final separator: ", " + " or " -> "A, B or C"
function ns.FormatKinds(fn, sep, lastSep)
    local parts = {}
    for _, kind in ipairs(ns.KIND_ORDER) do parts[#parts + 1] = fn(ns.STYLES[kind], kind) end
    if lastSep and #parts > 1 then
        local last = table.remove(parts)
        return table.concat(parts, sep) .. lastSep .. last
    end
    return table.concat(parts, sep)
end

function ns.ColoredLabel(style)
    return ("|cff%s%s|r"):format(style.menuColor, style.label)
end

function ns.KindFromCode(code)
    for kind, style in pairs(ns.STYLES) do
        if style.code == code then return kind end
    end
end

-- Removed marks are kept as "tombstones" for this long, so a removal wins over an
-- older copy of the mark coming back in through an import (and later, sync).
local TOMBSTONE_TTL = 180 * 24 * 3600

-- Server clock, so "newest change wins" compares fairly between players' PCs
local Now = GetServerTime or time

ns.DEFAULTS = {
    -- ["Name-Realm"] = { kind = "aggressive", at = <unix time>, by = "Marker-Realm" }
    -- kind == nil means removed (tombstone)
    marks = {},
    settings = {
        glowIntensity = 0.85, -- 0..1
        glowSize      = 1.3,  -- multiplier
        nameScale     = 1.15, -- multiplier on the nameplate name text
        pulseSpeed    = 0.75, -- pulses per second, 0 = off
        showIcon      = true,
        showMinimap   = true,
        -- target / focus frame
        targetTint    = true,  -- name bar color
        targetName    = true,  -- name color + glow
        targetIcon    = true,  -- mark icon on the portrait
        styleFocus    = true,  -- also style the focus frame
    },
    minimap = { angle = 200 },
}

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
function ns.Print(msg)
    print("|cffffd100PlayerMarks:|r " .. msg)
end

---------------------------------------------------------------------------
-- Event bus (addon-internal): "READY", "MARKS_CHANGED", "SETTINGS_CHANGED"
---------------------------------------------------------------------------
local listeners = {}

function ns.On(event, fn)
    listeners[event] = listeners[event] or {}
    table.insert(listeners[event], fn)
end

function ns.Fire(event, ...)
    for _, fn in ipairs(listeners[event] or {}) do fn(...) end
end

-- Game events, shared frame
local eventFrame = CreateFrame("Frame")
local gameHandlers = {}

function ns.OnGameEvent(event, fn)
    if not gameHandlers[event] then
        gameHandlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(gameHandlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(gameHandlers[event]) do fn(...) end
end)

---------------------------------------------------------------------------
-- Player keys ("Name-Realm", realm without spaces/dashes)
---------------------------------------------------------------------------
local function NormalizeRealm(realm)
    return (realm:gsub("[%s%-]", ""))
end

function ns.MakeKey(name, realm)
    if name == nil or issecret(name) or name == "" then return end
    if realm ~= nil and issecret(realm) then return end
    if not realm or realm == "" then realm = GetNormalizedRealmName() end
    if realm then realm = NormalizeRealm(realm) end
    return (realm and realm ~= "") and (name .. "-" .. realm) or name
end

function ns.KeyForUnit(unit)
    if not unit then return end
    local isPlayer = UnitIsPlayer(unit)
    if issecret(isPlayer) or not isPlayer then return end
    local name, realm = UnitFullName(unit)
    return ns.MakeKey(name, realm)
end

function ns.PlayerKey()
    return ns.MakeKey(UnitName("player"))
end

-- isPlayerMenu: the menu tag itself guarantees the unit is another player (party, enemy player...).
-- Otherwise (target/focus menus) the unit must be verified as a player, so NPCs can't be marked.
function ns.KeyFromMenuContext(ctx, isPlayerMenu)
    if not ctx then return end
    local unit = ctx.unit
    if unit then
        local isSelf = UnitIsUnit(unit, "player")
        if issecret(isSelf) or isSelf then return end
        local isPlayer = UnitIsPlayer(unit)
        if issecret(isPlayer) then
            if not isPlayerMenu then return end
        elseif not isPlayer then
            return
        end
        local key = ns.KeyForUnit(unit)
        if key then return key end
    elseif not isPlayerMenu then
        return
    end
    if ctx.name then
        return ns.MakeKey(ctx.name, ctx.server)
    end
end

function ns.SplitKey(key)
    local name, realm = key:match("^(.-)%-(.+)$")
    return name or key, realm
end

-- Hand-typed "name" or "name-realm" -> key, or nil + error message
function ns.ParseInputName(text)
    text = strtrim(text or "")
    if text == "" then return nil, "type a player name first" end

    local name, realm = text:match("^([^%-]+)%-(.+)$")
    name = strtrim(name or text)
    if name:find("[%s%d%p]") then return nil, "'" .. name .. "' is not a valid player name" end
    -- WoW names: first letter upper, rest lower (string.upper/lower only touch ASCII)
    name = name:sub(1, 1):upper() .. name:sub(2):lower()

    if realm then
        realm = NormalizeRealm(realm:gsub("(%S)(%S*)", function(a, b) return a:upper() .. b end))
        local own = GetNormalizedRealmName()
        if own and realm:lower() == own:lower() then realm = own end
    end
    return ns.MakeKey(name, realm)
end

-- Loose check for keys coming from outside (share strings): "Name" or "Name-Realm"
function ns.IsValidKey(key)
    if type(key) ~= "string" or #key > 60 then return false end
    local name, realm = ns.SplitKey(key)
    if name == "" or name:find("[%s%d%p]") then return false end
    return realm == nil or (realm ~= "" and not realm:find("[%s,;|%-]"))
end

---------------------------------------------------------------------------
-- Marks (lookups are case-insensitive so hand-typed names still match)
---------------------------------------------------------------------------
local lowerIndex = {} -- lower(key) -> stored key

local function RebuildIndex()
    wipe(lowerIndex)
    for key in pairs(ns.db.marks) do lowerIndex[key:lower()] = key end
end

local function FindKey(key)
    if ns.db.marks[key] then return key end
    return lowerIndex[key:lower()]
end

-- Stores an entry under `key`, dropping a differently-cased duplicate
local function Store(key, entry)
    local existing = FindKey(key)
    if existing and existing ~= key then ns.db.marks[existing] = nil end
    ns.db.marks[key] = entry
end

function ns.GetEntry(key)
    local stored = key and FindKey(key)
    return stored and ns.db.marks[stored]
end

function ns.GetMark(key)
    local entry = ns.GetEntry(key)
    return entry and entry.kind
end

function ns.SetMark(key, kind)
    if kind and not ns.STYLES[kind] then return end
    if not kind and not ns.GetMark(key) then return end
    Store(key, { kind = kind, at = Now(), by = ns.PlayerKey() })
    RebuildIndex()
    ns.Print(key .. (kind and (" marked " .. ns.STYLES[kind].label) or " mark removed"))
    ns.Fire("MARKS_CHANGED", key, kind)
end

function ns.GetSortedKeys(kind)
    local list = {}
    for key, entry in pairs(ns.db.marks) do
        if entry.kind == kind then list[#list + 1] = key end
    end
    table.sort(list, function(a, b) return a:lower() < b:lower() end)
    return list
end

function ns.CountMarks()
    local counts, total = {}, 0
    for _, entry in pairs(ns.db.marks) do
        if entry.kind then
            counts[entry.kind] = (counts[entry.kind] or 0) + 1
            total = total + 1
        end
    end
    return total, counts
end

-- Merge incoming entries ({ key, kind, at, by }), newest change per player wins.
-- Returns stats { added, updated, same, older }.
function ns.MergeEntries(list)
    local stats = { added = 0, updated = 0, same = 0, older = 0 }
    for _, e in ipairs(list) do
        local cur = ns.GetEntry(e.key)
        local result
        if not cur or (not cur.kind and (e.at or 0) > (cur.at or 0)) then
            result = cur and "updated" or "added"
        elseif cur.kind == e.kind then
            result = "same"
        elseif (e.at or 0) > (cur.at or 0) then
            result = "updated"
        else
            result = "older" -- you changed or removed this player more recently
        end
        if result == "added" or result == "updated" then
            Store(e.key, { kind = e.kind, at = e.at, by = e.by })
        end
        stats[result] = stats[result] + 1
    end
    RebuildIndex()
    ns.Fire("MARKS_CHANGED")
    return stats
end

-- Replace all current marks with `list`. Removed players become tombstones.
function ns.ReplaceEntries(list)
    local now, me = Now(), ns.PlayerKey()
    for key, entry in pairs(ns.db.marks) do
        if entry.kind then ns.db.marks[key] = { at = now, by = me } end
    end
    RebuildIndex()
    for _, e in ipairs(list) do
        Store(e.key, { kind = e.kind, at = now, by = e.by or me })
    end
    RebuildIndex()
    ns.Fire("MARKS_CHANGED")
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
function ns.GetSetting(key)
    return ns.db.settings[key]
end

function ns.SetSetting(key, value)
    ns.db.settings[key] = value
    ns.Fire("SETTINGS_CHANGED", key, value)
end

function ns.ResetSettings()
    for key, value in pairs(ns.DEFAULTS.settings) do ns.db.settings[key] = value end
    ns.Fire("SETTINGS_CHANGED")
end

---------------------------------------------------------------------------
-- Load
---------------------------------------------------------------------------
local function ApplyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            ApplyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

-- v1 stored marks as ["Name-Realm"] = "kind"; v2 stores entry tables
local function MigrateAndClean(marks)
    local now = Now()
    for key, entry in pairs(marks) do
        if type(entry) == "string" then
            entry = { kind = entry, at = now }
            marks[key] = entry
        end
        if type(entry) ~= "table"
            or (entry.kind and not ns.STYLES[entry.kind])
            or (not entry.kind and now - (entry.at or 0) > TOMBSTONE_TTL) then
            marks[key] = nil
        end
    end
end

ns.OnGameEvent("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    PlayerMarksDB = PlayerMarksDB or {}
    ApplyDefaults(PlayerMarksDB, ns.DEFAULTS)
    MigrateAndClean(PlayerMarksDB.marks)
    PlayerMarksDB.version = 2
    ns.db = PlayerMarksDB
    RebuildIndex()
    ns.Fire("READY")
end)
