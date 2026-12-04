-- Nearby: which players are around right now (design: docs/dev-notes.md).
-- Knows nothing about windows or sounds: the lists and alerts only listen to its events.
--
-- How it works: sources (nameplates, target) say which unit tokens are valid right now.
-- A scan reads every valid unit, builds "key -> unit" for the players seen, and compares
-- that with the entries it already has. Scans run once a second and, coalesced, right
-- after a source changes.
--
-- Events (ns.On):
--   NEARBY_ENTERED(entry)   new player, or one that had already dropped off the list
--   NEARBY_RETURNED(entry)  back in sight while still fading (camera turns do this)
--   NEARBY_LEFT(entry)      out of sight, starts fading
--   NEARBY_REMOVED(entry)   dropped off the list
--   NEARBY_CHANGED()        anything above, or a mark / level / guild changed. Once per scan.

local _, ns = ...
local issecret = ns.issecret

local Nearby = {}
ns.Nearby = Nearby

local SCAN_INTERVAL = 1

local entries = {}   -- key -> entry (see NewEntry)
local unitKeys = {}  -- unit token -> key, remembered from the last readable scan
local sources = {}   -- name -> source
local sourceOrder = {}
local demand = {}    -- who needs scanning: id -> true (lists, alerts, debug)

local function Readable(v)
    if v == nil or issecret(v) then return nil end
    return v
end

---------------------------------------------------------------------------
-- Sources. A source is { Units = function(add) ... end }: it calls add(unit) for every
-- unit token that counts as near right now, and calls Nearby.Forget(unit) when a token
-- stops pointing at the same player. New sources are added with Nearby.RegisterSource.
---------------------------------------------------------------------------
function Nearby.RegisterSource(name, source)
    if not sources[name] then sourceOrder[#sourceOrder + 1] = name end
    sources[name] = source
end

-- The token now points at someone else (or nobody): drop the remembered key.
function Nearby.Forget(unit)
    unitKeys[unit] = nil
end

---------------------------------------------------------------------------
-- Reading a unit
---------------------------------------------------------------------------
local myFaction

-- true: enemy faction, false: same faction, nil: unknown
local function IsEnemy(unit)
    if Nearby.testEnemies then return true end
    myFaction = myFaction or Readable(UnitFactionGroup("player"))
    local faction = Readable(UnitFactionGroup(unit))
    if faction and myFaction then return faction ~= myFaction end
    return Readable(UnitIsEnemy("player", unit))
end

-- Key of the player behind `unit`. While the name is secret (combat), the key read for
-- this token before is used, so players already near don't vanish when combat starts.
local function KeyFor(unit)
    local key = ns.KeyForUnit(unit)
    if key then
        unitKeys[unit] = key
        return key
    end
    return unitKeys[unit]
end

local function NewEntry(key, now)
    return { key = key, name = ns.DisplayName(key), firstSeen = now, lastSeen = now, inRange = true }
end

-- Fresh details from the unit. Values the game keeps secret keep their old value.
-- Returns true if something the lists show changed.
local function ReadDetails(entry, unit)
    local changed = false
    local function Set(field, value)
        if value ~= nil and entry[field] ~= value then
            entry[field] = value
            changed = true
        end
    end
    Set("unit", unit)
    Set("isEnemy", IsEnemy(unit))
    Set("level", Readable(UnitLevel(unit)))
    local className, classFile = UnitClass(unit)
    Set("className", Readable(className))
    Set("class", Readable(classFile))
    Set("guild", Readable((GetGuildInfo(unit))))
    return changed
end

-- Mark from your own or shared lists. Returns true if it changed.
local function ReadMark(entry)
    local kind, isShared = ns.GetDisplayMark(entry.key)
    if entry.kind == kind and entry.isShared == isShared then return false end
    entry.kind, entry.isShared = kind, isShared
    return true
end

---------------------------------------------------------------------------
-- Scan
---------------------------------------------------------------------------
local function FadeTime()
    return ns.db.settings.nearbyFadeTime or 60
end

-- key -> unit for every player seen right now (first source wins)
local function CollectSeen()
    local seen = {}
    local function Add(unit)
        local isMe = UnitIsUnit(unit, "player")
        if issecret(isMe) or isMe then return end
        local key = KeyFor(unit)
        if key and not seen[key] then seen[key] = unit end
    end
    for _, name in ipairs(sourceOrder) do sources[name].Units(Add) end
    return seen
end

local function Scan()
    if not ns.db or not next(demand) then return end
    local now = GetTime()
    local seen = CollectSeen()
    local changed = false
    local fired = {}

    for key, unit in pairs(seen) do
        local entry = entries[key]
        local isNew = entry == nil
        entry = entry or NewEntry(key, now)
        local detailsChanged = ReadDetails(entry, unit)
        detailsChanged = ReadMark(entry) or detailsChanged
        if not isNew and detailsChanged then changed = true end -- new ones fire ENTERED below
        if isNew then
            entries[key] = entry
            fired[#fired + 1] = { "NEARBY_ENTERED", entry }
        elseif not entry.inRange then
            entry.inRange = true
            fired[#fired + 1] = { "NEARBY_RETURNED", entry }
        end
        entry.lastSeen = now
    end

    local fade = FadeTime()
    for key, entry in pairs(entries) do
        if not seen[key] then
            if ReadMark(entry) then changed = true end
            if entry.inRange then
                entry.inRange = false
                entry.unit = nil
                fired[#fired + 1] = { "NEARBY_LEFT", entry }
            end
            if now - entry.lastSeen > fade then
                entries[key] = nil
                fired[#fired + 1] = { "NEARBY_REMOVED", entry }
            end
        end
    end

    for _, f in ipairs(fired) do ns.Fire(f[1], f[2]) end
    if changed or #fired > 0 then ns.Fire("NEARBY_CHANGED") end
end

-- Coalesced: many events in one frame cause one scan.
local scanQueued = false
local function RequestScan()
    if scanQueued or not next(demand) then return end
    scanQueued = true
    C_Timer.After(0, function()
        scanQueued = false
        Scan()
    end)
end

local ticker
local function UpdateTicker()
    if next(demand) and not ticker then
        ticker = C_Timer.NewTicker(SCAN_INTERVAL, Scan)
        RequestScan()
    elseif not next(demand) and ticker then
        ticker:Cancel()
        ticker = nil
        Nearby.Clear()
    end
end

-- Consumers say whether they need detection (a list shown, alerts on, debug).
-- Scanning only runs while at least one does.
function Nearby.SetDemand(id, needed)
    demand[id] = needed and true or nil
    UpdateTicker()
end

-- Drop everyone (loading screen, or nobody needs detection any more).
function Nearby.Clear()
    local had = next(entries) ~= nil
    for key, entry in pairs(entries) do
        entries[key] = nil
        ns.Fire("NEARBY_REMOVED", entry)
    end
    wipe(unitKeys)
    if had then ns.Fire("NEARBY_CHANGED") end
end

---------------------------------------------------------------------------
-- Reading the list
---------------------------------------------------------------------------
local kindRank = {}
for i, kind in ipairs(ns.KIND_ORDER) do kindRank[kind] = i end

-- Marked first (worst kind first), then in sight before fading, then most
-- recently seen first. Players in sight share lastSeen (same scan), so newest
-- arrival breaks that tie; the name only keeps the order stable.
local function Before(a, b)
    local ra, rb = kindRank[a.kind] or 99, kindRank[b.kind] or 99
    if ra ~= rb then return ra < rb end
    if a.inRange ~= b.inRange then return a.inRange end
    if a.lastSeen ~= b.lastSeen then return a.lastSeen > b.lastSeen end
    if a.firstSeen ~= b.firstSeen then return a.firstSeen > b.firstSeen end
    return a.name:lower() < b.name:lower()
end

-- Sorted entries that pass filter(entry) (nil = all).
function Nearby.List(filter)
    local list = {}
    for _, entry in pairs(entries) do
        if not filter or filter(entry) then list[#list + 1] = entry end
    end
    table.sort(list, Before)
    return list
end

function Nearby.Get(key)
    return entries[key]
end

-- Filters shared by the lists and alerts
Nearby.IsEnemy = function(entry) return entry.isEnemy == true end
Nearby.IsAlly = function(entry) return entry.isEnemy ~= true end

---------------------------------------------------------------------------
-- Built-in sources
---------------------------------------------------------------------------
-- Nameplates: shown for players within the nameplate distance (45 yards on Forever)
-- that are on screen. Turning the camera away removes them.
local plateUnits = {}
Nearby.RegisterSource("nameplates", {
    Units = function(add)
        for unit in pairs(plateUnits) do
            if Readable(UnitExists(unit)) then add(unit) else plateUnits[unit] = nil end
        end
    end,
})
ns.OnGameEvent("NAME_PLATE_UNIT_ADDED", function(unit)
    plateUnits[unit] = true
    Nearby.Forget(unit)
    RequestScan()
end)
ns.OnGameEvent("NAME_PLATE_UNIT_REMOVED", function(unit)
    plateUnits[unit] = nil
    Nearby.Forget(unit)
    RequestScan()
end)

-- Target: stays selected at any distance, so it only counts while the game draws it.
Nearby.RegisterSource("target", {
    Units = function(add)
        if Readable(UnitIsVisible("target")) then add("target") end
    end,
})
ns.OnGameEvent("PLAYER_TARGET_CHANGED", function()
    Nearby.Forget("target")
    RequestScan()
end)

---------------------------------------------------------------------------
-- Upkeep
---------------------------------------------------------------------------
ns.On("MARKS_CHANGED", RequestScan)
ns.On("PEERS_CHANGED", RequestScan)
ns.On("SETTINGS_CHANGED", RequestScan)
ns.OnGameEvent("PLAYER_REGEN_ENABLED", RequestScan) -- names readable again after combat
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    myFaction = nil
    Nearby.Clear()
    -- After /reload, nameplates already shown may not send NAME_PLATE_UNIT_ADDED again
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = not plate:IsForbidden() and ns.GetPlateUnit(plate)
        if type(unit) == "string" then plateUnits[unit] = true end
    end
    RequestScan()
end)

---------------------------------------------------------------------------
-- /gn nearby debug | dump  (testing in game, until the list windows exist)
---------------------------------------------------------------------------
local function Describe(entry)
    local mark = entry.kind and ((entry.isShared and "shared " or "") .. entry.kind) or "-"
    return ("%s [%s] lvl %s %s <%s> %s, %s"):format(entry.name, entry.isEnemy and "enemy" or "ally",
        tostring(entry.level or "?"), entry.class or "?", entry.guild or "", mark,
        entry.inRange and "in sight" or ("fading %ds"):format(GetTime() - entry.lastSeen))
end

local debugOn = false
local function DebugEvent(label)
    return function(entry)
        if debugOn then ns.Print("|cff88ccff" .. label .. "|r " .. Describe(entry)) end
    end
end
ns.On("NEARBY_ENTERED", DebugEvent("entered"))
ns.On("NEARBY_RETURNED", DebugEvent("returned"))
ns.On("NEARBY_LEFT", DebugEvent("left"))
ns.On("NEARBY_REMOVED", DebugEvent("removed"))

function Nearby.DebugCommand(sub)
    if sub == "debug" then
        debugOn = not debugOn
        Nearby.SetDemand("debug", debugOn)
        ns.Print("nearby debug " .. (debugOn and "ON: events print in chat" or "off"))
    elseif sub == "testenemies" then
        -- Test switch (not saved): same-faction players count as enemies, to test the
        -- enemy list without enemies around
        Nearby.testEnemies = not Nearby.testEnemies
        Nearby.Clear()
        RequestScan()
        ns.Print("test: same-faction players count as enemies " .. (Nearby.testEnemies and "ON" or "off"))
    elseif sub == "dump" then
        local list = Nearby.List()
        ns.Print(("nearby: %d players%s"):format(#list, next(demand) and "" or " (detection is off)"))
        for _, entry in ipairs(list) do ns.Print("  " .. Describe(entry)) end
    else
        return false
    end
    return true
end
