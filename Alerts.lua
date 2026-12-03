-- Sound alerts when a marked player comes near (design: docs/dev-notes.md).
-- Listens to ns.Nearby; plays through ns.Sounds.
--
-- Six slots: mark kind (Toxic, Aggressive, Friendly) x side (enemy, ally). Own and shared
-- marks use the same sound. Settings per slot: alert_<side>_<kind> (on / off) and
-- alertSound_<side>_<kind> (catalog key). Their defaults are added below.
--
-- When: a player enters the nearby list (new, or after dropping off it). Coming back into
-- sight while still listed does not alert, since camera turns hide players too.
-- Throttle: at least GAP seconds between two sounds; arrivals in between are folded into
-- one sound, the worst kind's.

local _, ns = ...

local Alerts = {}
ns.Alerts = Alerts

local GAP = 2           -- seconds between any two alert sounds
local GRACE = 5         -- no alerts this long after a loading screen

Alerts.SIDES = {
    { id = "enemy", label = "Enemy" },
    { id = "ally",  label = "Ally" },
}

-- Default sound per slot (catalog keys in Sounds.lua). Chosen by ear in game, 2026-12-02.
local DEFAULT_SOUNDS = {
    enemy = { toxic = "bossWhisper", aggressive = "UI_GARRISON_TOAST_MISSION_COMPLETE",
              friendly = "UI_70_ARTIFACT_FORGE_RELIC_PLACE" },
    ally  = { toxic = "alarmClock2", aggressive = "UI_WORLDQUEST_START", friendly = "UI_EPICLOOT_TOAST" },
}

-- The slot's chosen sound, or its default when the saved one left the catalog
local function SoundFor(side, kind)
    local key = ns.db.settings[Alerts.SoundKey(side, kind)]
    local entry = ns.Sounds.Get(key)
    if entry then return entry.key end -- "kit:<NAME>" of a main-list sound -> its main key
    return DEFAULT_SOUNDS[side][kind]
end
Alerts.SoundFor = SoundFor

function Alerts.SlotKey(side, kind) return ("alert_%s_%s"):format(side, kind) end
function Alerts.SoundKey(side, kind) return ("alertSound_%s_%s"):format(side, kind) end

-- Defaults, merged into ns.DEFAULTS before the saved data loads
local DEFAULT_OFF = { friendly = true } -- mark kinds whose alerts start off (both sides)
do
    local d = ns.DEFAULTS.settings
    d.alertsEnabled = true
    d.alertShared = true        -- also for marks from other players' lists
    d.alertVolume = 1           -- 0..1
    d.alertChannel = "Master"   -- "Master" (plays even with sound effects off) or "SFX"
    d.alertToxicRepeat = false  -- repeat for Toxic players while they stay in sight
    d.alertToxicRepeatInterval = 30
    for _, side in ipairs(Alerts.SIDES) do
        for _, kind in ipairs(ns.KIND_ORDER) do
            d[Alerts.SlotKey(side.id, kind)] = not DEFAULT_OFF[kind]
            d[Alerts.SoundKey(side.id, kind)] = DEFAULT_SOUNDS[side.id][kind]
        end
    end
end

local function Setting(key) return ns.db.settings[key] end

local kindRank = {}
for i, kind in ipairs(ns.KIND_ORDER) do kindRank[kind] = i end

local function SideOf(entry) return entry.isEnemy and "enemy" or "ally" end

-- Whether `entry` should alert at all (mark, slot switch, shared setting)
local function Wants(entry)
    if not entry.kind or not Setting("alertsEnabled") then return false end
    if entry.isShared and not Setting("alertShared") then return false end
    return Setting(Alerts.SlotKey(SideOf(entry), entry.kind)) == true
end

---------------------------------------------------------------------------
-- Throttled playback
---------------------------------------------------------------------------
local lastPlay = -math.huge
local pending        -- worst entry waiting for the gap to pass
local graceUntil = 0
local lastAlert = {} -- key -> time of its last alert (for the Toxic repeat)

local function PlayFor(entry)
    lastPlay = GetTime()
    ns.Sounds.Play(SoundFor(SideOf(entry), entry.kind))
end

local function Worse(a, b)
    if not b then return a end
    return (kindRank[a.kind] or 99) < (kindRank[b.kind] or 99) and a or b
end

local function Queue(entry)
    local now = GetTime()
    if now < graceUntil then return end
    lastAlert[entry.key] = now
    local wait = lastPlay + GAP - now
    if wait <= 0 and not pending then
        PlayFor(entry)
        return
    end
    local waiting = pending ~= nil
    pending = Worse(entry, pending)
    if waiting then return end
    C_Timer.After(math.max(wait, 0), function()
        local e = pending
        pending = nil
        if e then PlayFor(e) end
    end)
end

ns.On("NEARBY_ENTERED", function(entry)
    if Wants(entry) then Queue(entry) end
end)

---------------------------------------------------------------------------
-- Toxic repeat while in sight
---------------------------------------------------------------------------
local function RepeatTick()
    if not (Setting("alertsEnabled") and Setting("alertToxicRepeat")) then return end
    local now, interval = GetTime(), Setting("alertToxicRepeatInterval")
    for _, entry in ipairs(ns.Nearby.List()) do
        if entry.kind == "toxic" and entry.inRange and Wants(entry)
            and now - (lastAlert[entry.key] or 0) >= interval then
            Queue(entry)
        end
    end
end

ns.On("NEARBY_REMOVED", function(entry) lastAlert[entry.key] = nil end)

---------------------------------------------------------------------------
-- Upkeep
---------------------------------------------------------------------------
local function UpdateDemand()
    ns.Nearby.SetDemand("alerts", Setting("alertsEnabled"))
end

ns.On("READY", function()
    UpdateDemand()
    C_Timer.NewTicker(1, RepeatTick)
end)
ns.On("SETTINGS_CHANGED", function(key)
    if key == nil or key == "alertsEnabled" then UpdateDemand() end
end)
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    graceUntil = GetTime() + GRACE
end)

-- Test button in the options: plays a slot's sound now
function Alerts.Test(side, kind)
    ns.Sounds.Play(SoundFor(side, kind))
end
