-- Sound catalog for the alerts (design: docs/dev-notes.md). Game sounds only.
--
-- Sounds are named by their SOUNDKIT constant, not by number, so a sound this client
-- doesn't have is simply left out of the choices instead of failing. To add a sound, add
-- one line to CATALOG. `family` groups the choices in the picker: alarm (Toxic), warning
-- (Aggressive), chime (Friendly). Any sound can still be picked for any slot.
--
-- Played with C_Sound.PlaySound(id, channel, ..., volumeOverride): the volume argument
-- exists on WoW Forever (tested in game, 0 to 1).

local _, ns = ...

local Sounds = {}
ns.Sounds = Sounds

-- Hand-picked choices. Most come from systems WoW Forever doesn't have (garrison, order
-- hall, pet battles, world quests...), so players don't know them from other situations.
-- Names that don't exist on this client are skipped. `key` is what the settings store:
-- never change an existing one.
local function K(kit, label, family) return { key = kit, kit = kit, label = label, family = family } end

local CATALOG = {
    -- alarms
    { key = "raidWarning",   label = "Raid warning",        family = "alarm",   kit = "RAID_WARNING" },
    { key = "bossWhisper",   label = "Boss whisper warning", family = "alarm",  kit = "UI_RAID_BOSS_WHISPER_WARNING" },
    { key = "bossEmote",     label = "Boss emote warning",  family = "alarm",   kit = "RAID_BOSS_EMOTE_WARNING" },
    { key = "alarmClock1",   label = "Alarm clock 1",       family = "alarm",   kit = "ALARM_CLOCK_WARNING_1" },
    { key = "alarmClock2",   label = "Alarm clock 2",       family = "alarm",   kit = "ALARM_CLOCK_WARNING_2" },
    { key = "alarmClock3",   label = "Alarm clock 3",       family = "alarm",   kit = "ALARM_CLOCK_WARNING_3" },
    K("UI_GARRISON_TOAST_INVASION_ALERT", "Garrison invasion", "alarm"),
    K("UI_LOSS_OF_CONTROL_START", "Loss of control", "alarm"),
    K("UI_PET_BATTLE_START", "Pet battle start", "alarm"),
    K("UI_PET_BATTLES_TRAP_READY", "Pet battle trap ready", "alarm"),
    -- warnings
    { key = "lfgRewards",    label = "Dungeon reward",      family = "warning", kit = "LFG_REWARDS" },
    { key = "mapPing",       label = "Map ping",            family = "warning", kit = "MAP_PING" },
    K("UI_WORLDQUEST_START", "World quest start", "warning"),
    K("UI_WORLDQUEST_COMPLETE", "World quest complete", "warning"),
    K("UI_GARRISON_TOAST_MISSION_COMPLETE", "Garrison mission complete", "warning"),
    K("UI_GARRISON_TOAST_BUILDING_COMPLETE", "Garrison building complete", "warning"),
    K("UI_ORDERHALL_TALENT_READY_TOAST", "Order hall talent ready", "warning"),
    K("UI_70_ARTIFACT_FORGE_TOAST_TRAITAVAILABLE", "Artifact trait available", "warning"),
    K("UI_CHALLENGES_NEW_RECORD", "Challenge new record", "warning"),
    K("UI_BONUS_LOOT_ROLL_START", "Bonus roll start", "warning"),
    K("UI_GROUP_FINDER_RECEIVE_APPLICATION", "Group finder application", "warning"),
    -- chimes
    { key = "bnetToast",     label = "Battle.net toast",    family = "chime",   kit = "UI_BNET_TOAST" },
    K("UI_GARRISON_TOAST_FOLLOWER_GAINED", "Garrison follower gained", "chime"),
    K("UI_DIG_SITE_COMPLETION_TOAST", "Dig site complete", "chime"),
    K("UI_LEGENDARY_LOOT_TOAST", "Legendary loot", "chime"),
    K("UI_EPICLOOT_TOAST", "Epic loot", "chime"),
    K("UI_RAID_LOOT_TOAST_LESSER_ITEM_WON", "Raid loot won", "chime"),
    K("UI_WARFORGED_ITEM_LOOT_TOAST", "Warforged loot", "chime"),
    K("UI_AZERITE_EMPOWERED_ITEM_LOOT_TOAST", "Azerite loot", "chime"),
    K("UI_CORRUPTED_ITEM_LOOT_TOAST", "Corrupted loot", "chime"),
    K("UI_IG_STORE_PURCHASE_DELIVERED_TOAST_01", "Store delivery", "chime"),
    K("UI_STORE_UNWRAP", "Gift unwrap", "chime"),
    K("UI_VOID_STORAGE_UNLOCK", "Void storage unlock", "chime"),
    K("UI_70_ARTIFACT_FORGE_RELIC_PLACE", "Artifact relic placed", "chime"),
    K("UI_MAJOR_FACTION_RENOWN_LEVEL_UP", "Renown level up", "chime"),
}

Sounds.FAMILIES = {
    { id = "alarm",   label = "Alarms" },
    { id = "warning", label = "Warnings" },
    { id = "chime",   label = "Chimes" },
}

-- "More game sounds" in the picker: one flat list, live from the game's SOUNDKIT list,
-- of names containing an `include` part and none of the `exclude` parts. Stored in the
-- settings as "kit:<NAME>". Sounds already in the main list are left out.
Sounds.MORE = {
    include = { "TOAST", "WARNING", "ALERT", "ALARM", "PET_BATTLE", "WORLDQUEST", "SCENARIO",
                "CHALLENGE", "LOOT", "REWARD", "MISSION", "ORDERHALL" },
    exclude = {
        "LOOP",                     -- loops play until stopped
        "GARRISON",                 -- mostly menu open / close, nearly identical
        "SOCIAL_QUEUEING_TOAST",    -- plays nothing on Forever (tested)
        "BEHAVIORAL_NOTIFICATION",  -- plays nothing on Forever (tested)
    },
}

local byKey = {}
local available -- entries whose SOUNDKIT exists on this client, in catalog order

local function Id(entry)
    return SOUNDKIT and SOUNDKIT[entry.kit]
end

function Sounds.List()
    if not available then
        available = {}
        for _, entry in ipairs(CATALOG) do
            if Id(entry) then
                available[#available + 1] = entry
                byKey[entry.key] = entry
            end
        end
    end
    return available
end

-- "UI_GARRISON_TOAST_MISSION_COMPLETE" -> "Garrison toast mission complete"
local function Pretty(name)
    local text = name:gsub("^UI_", ""):gsub("_", " "):lower()
    return text:sub(1, 1):upper() .. text:sub(2)
end

-- Entry for a game sound picked from "More game sounds" ("kit:<NAME>")
local function KitEntry(key)
    local name = key:match("^kit:(.+)$")
    if not name or not (SOUNDKIT and SOUNDKIT[name]) then return end
    for _, entry in ipairs(Sounds.List()) do
        if entry.kit == name then return entry end -- also in the main list: same name there
    end
    local entry = { key = key, kit = name, label = Pretty(name), family = "game" }
    byKey[key] = entry
    return entry
end

function Sounds.Get(key)
    if type(key) ~= "string" then return end
    Sounds.List()
    return byKey[key] or KitEntry(key)
end

function Sounds.Label(key)
    local entry = Sounds.Get(key)
    return entry and entry.label or "(not available)"
end

local function HasAny(name, parts)
    for _, part in ipairs(parts) do
        if name:find(part, 1, true) then return true end
    end
    return false
end

-- The "More game sounds" list, sorted: { { key, label }, ... }
local moreList
function Sounds.More()
    if moreList then return moreList end
    moreList = {}
    local listed = {}
    for _, entry in ipairs(Sounds.List()) do listed[entry.kit] = true end
    for name, id in pairs(SOUNDKIT or {}) do
        if type(id) == "number" and not listed[name]
            and HasAny(name, Sounds.MORE.include) and not HasAny(name, Sounds.MORE.exclude) then
            moreList[#moreList + 1] = { key = "kit:" .. name, label = Pretty(name) }
        end
    end
    table.sort(moreList, function(a, b) return a.label < b.label end)
    return moreList
end

-- Plays a sound kit id. Returns true if the game played it.
function Sounds.PlayId(id, volume, channel)
    channel = channel or "Master"
    if C_Sound and C_Sound.PlaySound then
        local ok, played = pcall(C_Sound.PlaySound, id, channel, false, false, nil, volume)
        if ok then return played and true or false end
    end
    local ok, played = pcall(PlaySound, id, channel)
    return ok and played and true or false
end

-- Plays a catalog sound by key, with the alert volume and channel settings.
function Sounds.Play(key)
    local entry = Sounds.Get(key)
    if not entry then return false end
    local s = ns.db.settings
    return Sounds.PlayId(Id(entry), s.alertVolume, s.alertChannel)
end

---------------------------------------------------------------------------
-- /gn sounds commands, for choosing sounds by ear in game:
--   /gn sounds                  play the catalog one after another, names in chat
--   /gn sounds find <text> [n]  play every game sound whose SOUNDKIT name contains <text>,
--                               starting at number n
--   /gn sounds names <text>     list those names without playing them
--   /gn sounds <NAME | id>      play one sound (SOUNDKIT name or number)
--   /gn sounds stop
---------------------------------------------------------------------------
local AUDITION_GAP = 2.5
local auditionTimer

function Sounds.StopAudition()
    if auditionTimer then
        auditionTimer:Cancel()
        auditionTimer = nil
    end
end

local function PlayIdNow(id)
    return Sounds.PlayId(id, ns.db.settings.alertVolume, ns.db.settings.alertChannel)
end

-- Plays items one by one (item: { name, id, note }), from index `first`
local function Audition(items, first)
    first = math.max(1, first or 1)
    ns.Print(("playing %d of %d sounds, one every %.1f sec (/gn sounds stop)"):format(
        math.max(0, #items - first + 1), #items, AUDITION_GAP))
    local i = first - 1
    local function Next()
        i = i + 1
        local item = items[i]
        if not item then Sounds.StopAudition() ns.Print("all sounds played") return end
        local played = PlayIdNow(item.id)
        ns.Print(("%d/%d  %s  |cff808080(id %d%s%s)|r"):format(i, #items, item.name, item.id,
            item.note and (", " .. item.note) or "", played and "" or ", did not play"))
    end
    Next()
    auditionTimer = C_Timer.NewTicker(AUDITION_GAP, Next, #items - first + 1)
end

-- Every SOUNDKIT whose name contains `text` (case-insensitive), sorted by name
local function Find(text)
    local found = {}
    text = (text or ""):upper()
    for name, id in pairs(SOUNDKIT or {}) do
        if type(id) == "number" and name:find(text, 1, true) then
            found[#found + 1] = { name = name, id = id }
        end
    end
    table.sort(found, function(a, b) return a.name < b.name end)
    return found
end

function Sounds.Command(msg)
    Sounds.StopAudition()
    local sub, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local lower = sub:lower()

    if lower == "stop" then ns.Print("sounds stopped") return end

    if lower == "" then
        local items = {}
        for _, entry in ipairs(Sounds.List()) do
            items[#items + 1] = { name = entry.label, id = Id(entry), note = entry.family .. ", " .. entry.kit }
        end
        Audition(items)
        return
    end

    if lower == "find" or lower == "names" then
        local text, first = rest:match("^(%S*)%s*(%d*)$")
        if not text or text == "" then ns.Print("/gn sounds " .. lower .. " <part of a name>") return end
        local found = Find(text)
        if #found == 0 then ns.Print("no game sound name contains '" .. text .. "'") return end
        if lower == "find" then Audition(found, tonumber(first)) return end
        ns.Print(("%d sound names contain '%s':"):format(#found, text))
        for i, item in ipairs(found) do ns.Print(("%d  %s  |cff808080(id %d)|r"):format(i, item.name, item.id)) end
        return
    end

    local id = tonumber(sub) or (SOUNDKIT and SOUNDKIT[sub:upper()])
    if not id then ns.Print("unknown sound '" .. sub .. "'. Try /gn sounds find <text>") return end
    ns.Print(("sound %s (id %d): %s"):format(sub, id, PlayIdNow(id) and "played" or "did not play"))
end
