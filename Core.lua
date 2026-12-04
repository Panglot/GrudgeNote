-- Grudge Note core: saved data, player keys, settings and a tiny event bus.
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
        voteWeight = 4, -- shared marks: each vote counts this much (docs/dev-notes.md)
        menuColor  = "e8204f",
        text       = { 0.91, 0.13, 0.31 }, -- crimson name
        -- Pure red glow: the glow texture is additive (its black background only vanishes in
        -- ADD mode), so "deep" has to come from saturation, not darkness. Kept apart from
        -- Aggressive's glow by its green share (0 here, 0.40 there).
        glow       = { 1.00, 0.00, 0.00 },
        glowWeight = 1.15, -- relative glow strength (bright hues look stronger in ADD mode)
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", -- skull
        iconName   = "Skull",
        -- Colors for this kind when it comes from other players' lists (purple mixed in)
        shared     = {
            menuColor = "d91ae6",
            text      = { 0.85, 0.10, 0.90 }, -- purple-magenta (red-heavy magenta fades to pink)
            glow      = { 0.75, 0.00, 1.00 },
            glowWeight = 1.3,                -- nearly opaque, so the glow doesn't pale either
        },
    },
    aggressive = {
        code       = "a",
        label      = "Aggressive",
        voteWeight = 2,
        menuColor  = "ff4a1a",
        text       = { 1.00, 0.29, 0.10 },
        glow       = { 1.00, 0.40, 0.00 }, -- orange, so it doesn't blend with Toxic's red
        glowWeight = 0.9,
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7", -- cross
        iconName   = "Cross",
        shared     = {
            menuColor = "ff8066",
            text      = { 1.00, 0.50, 0.40 }, -- coral: orange with purple mixed in
            glow      = { 1.00, 0.32, 0.42 },
            glowWeight = 1.1,
        },
    },
    friendly = {
        code       = "f",
        label      = "Friendly",
        voteWeight = 1,
        menuColor  = "b8f5b0",
        text       = { 0.72, 0.96, 0.69 }, -- pale green
        glow       = { 0.45, 0.95, 0.40 },
        glowWeight = 0.6,
        icon       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", -- star
        iconName   = "Star",
        shared     = {
            menuColor = "99e6f2",
            text      = { 0.60, 0.90, 0.95 }, -- pale teal (green toward blue)
            glow      = { 0.20, 0.80, 0.90 },
        },
    },
}

-- Style to draw `kind` with. isShared: the mark comes from other players' lists, so the
-- kind's `shared` colors replace its own (everything else, like label and icon, stays).
-- The "previewSharedColors" setting (/gn previewshared) draws your own marks with the
-- shared colors too, to tune them without a second player.
local sharedStyles = {}
function ns.GetStyle(kind, isShared)
    local base = ns.STYLES[kind]
    if not base or not base.shared then return base end
    if not isShared and not (ns.db and ns.db.settings.previewSharedColors) then return base end
    local style = sharedStyles[kind]
    if not style then
        style = setmetatable({}, { __index = base })
        for k, v in pairs(base.shared) do style[k] = v end
        sharedStyles[kind] = style
    end
    return style
end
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
    -- ["Name-Realm"] = { kind = "aggressive", at = <unix time>, by = "Marker-Realm", rev = 7 }
    -- kind == nil means removed (tombstone). rev: list revision of the entry's last change.
    marks = {},
    -- Sync bookkeeping for the personal list (see docs/dev-notes.md).
    -- owner: random id of this install, so all characters on the account count as one peer.
    -- rev: raised by 1 on every change. prunedUpTo: highest rev of an expired tombstone.
    sync = { rev = 0, prunedUpTo = 0 },
    -- Copies of other players' lists, by owner id. Managed by Peers.lua.
    peers = {},
    -- Owners whose lists the player excluded from shared marks: [owner] = true (Peers.lua).
    -- Kept after their copy is deleted, so they stay excluded if they come back.
    excluded = {},
    -- Version of the sync popup the player answered (SyncPrompt.lua). 0 = not asked yet.
    syncPrompt = 0,
    settings = {
        glowIntensity = 0.85, -- 0..1
        glowSize      = 1.3,  -- multiplier
        nameScale     = 1.15, -- multiplier on the nameplate name text
        pulseSpeed    = 0.25, -- pulses per second, 0 = off
        showIcon      = true,
        showMinimap   = true,
        announceMarks = true,  -- chat line when you mark or unmark someone
        -- sync (docs/dev-notes.md). Only active once the sync popup was answered (SyncPrompt.lua)
        syncGuild     = true,
        syncFriends   = true,
        showShared    = true,  -- show marks from other players' lists
        tooltipMode   = "who", -- player tooltip line: "who", "kind", "full" or "off" (Tooltip.lua)
        previewSharedColors = false, -- test switch: /gn previewshared
        -- target / focus frame
        targetTint    = true,  -- name bar color
        targetName    = true,  -- name color + glow
        targetIcon    = true,  -- mark icon on the portrait
        styleFocus    = true,  -- also style the focus frame
        -- nearby lists and alerts (Nearby.lua, docs/dev-notes.md)
        nearbyFadeTime = 60,   -- seconds a player stays listed (dimmed) after leaving sight
        nearbyEnemyOpen      = true, -- list windows on / off
        nearbyEnemyHideEmpty = true, -- an open list hides while empty
        nearbyAllyOpen       = true,
        nearbyAllyHideEmpty  = true,
        -- who each list shows: nearby_<list>_<kind>, "unmarked" for players without a mark
        nearby_enemies_unmarked   = true,
        nearby_enemies_toxic      = true,
        nearby_enemies_aggressive = true,
        nearby_enemies_friendly   = true,
        nearby_allies_unmarked    = false,
        nearby_allies_toxic       = true,
        nearby_allies_aggressive  = true,
        nearby_allies_friendly    = true,
        nearbyLocked    = false,  -- list windows can't be moved or resized
        nearbySkin      = "transparent", -- list style: minimal | transparent | wow (NearbyWindow.lua SKINS)
        nearbyShowLevel = true,   -- row fields
        nearbyShowClass = true,   -- class-colored bar
        nearbyShowGuild = true,
        nearbyShowSeen  = true,   -- seconds since a fading player was last seen
    },
    minimap = { angle = 200 },
    -- List window positions and sizes (NearbyWindow.lua): id -> { point, x, y, w, h }
    nearbyWindows = {},
}

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
function ns.Print(msg)
    print("|cffffd100Grudge Note:|r " .. msg)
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

-- Returns false if this client doesn't know the event (registering it raises an error).
function ns.OnGameEvent(event, fn)
    if not gameHandlers[event] then
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return false end
        gameHandlers[event] = {}
    end
    table.insert(gameHandlers[event], fn)
    return true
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
    return ns.MakeKey(UnitFullName("player"))
end

-- Full names from the game: "Name-Realm" or, on WoW Forever, "First Second" (a space where
-- keys have a dash). Both become the same key. nil for secret or empty values.
function ns.KeyFromFullName(full)
    if full == nil or issecret(full) or full == "" then return end
    return ns.MakeKey(ns.SplitKey((strtrim(full):gsub("%s+", "-", 1))))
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

-- Name as the game shows it on WoW Forever: "First Second" (keys have a dash there).
function ns.DisplayName(key)
    local name, realm = ns.SplitKey(key)
    return realm and (name .. " " .. realm) or name
end

-- Hand-typed "name", "name-realm" or "first second" -> key, or nil + error message
function ns.ParseInputName(text)
    text = strtrim(text or "")
    if text == "" then return nil, "type a player name first" end

    local name, realm = text:match("^([^%s%-]+)[%s%-]+(.+)$")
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

-- The only place that writes the personal list. Stores an entry under `key`, drops a
-- differently-cased duplicate, and gives the entry the next revision, so sync can send
-- peers just the changes since their copy.
local function Store(key, entry)
    local existing = FindKey(key)
    if existing and existing ~= key then ns.db.marks[existing] = nil end
    local sync = ns.db.sync
    sync.rev = sync.rev + 1
    entry.rev = sync.rev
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

-- What to draw for a player: your own mark wins, otherwise the shared vote result from
-- other players' lists (when "Show shared marks" is on). -> kind, isShared, or nil.
function ns.GetDisplayMark(key)
    local own = ns.GetMark(key)
    if own then return own, false end
    if ns.db.settings.showShared and ns.Peers then
        local shared = ns.Peers.GetShared(key)
        if shared then return shared.kind, true end
    end
end

function ns.SetMark(key, kind)
    if kind and not ns.STYLES[kind] then return end
    if not kind and not ns.GetMark(key) then return end
    Store(key, { kind = kind, at = Now(), by = ns.PlayerKey() })
    RebuildIndex()
    if ns.db.settings.announceMarks then
        ns.Print(key .. (kind and (" marked " .. ns.STYLES[kind].label) or " mark removed"))
    end
    ns.Fire("MARKS_CHANGED", key, kind)
end

-- Server time `t` as "5 min ago", "3 h ago"...
function ns.FormatAgo(t)
    local s = math.max(0, Now() - (t or 0))
    if s < 90 then return s .. " s ago" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
    if s < 129600 then return math.floor(s / 3600 + 0.5) .. " h ago" end
    return math.floor(s / 86400 + 0.5) .. " days ago"
end

-- Sort comparator for marks: newest `at` first, then by name (also for marks without a time).
function ns.NewestFirst(atA, keyA, atB, keyB)
    atA, atB = atA or 0, atB or 0
    if atA ~= atB then return atA > atB end
    return keyA:lower() < keyB:lower()
end

-- Keys marked `kind`, most recently marked first
function ns.GetSortedKeys(kind)
    local marks, list = ns.db.marks, {}
    for key, entry in pairs(marks) do
        if entry.kind == kind then list[#list + 1] = key end
    end
    table.sort(list, function(a, b) return ns.NewestFirst(marks[a].at, a, marks[b].at, b) end)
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

-- What merging incoming entry `e` ({ key, kind, at, by }) would do, newest change per
-- player wins: "added", "updated", "same" (already marked like that) or "older".
local function MergeResult(e)
    local cur = ns.GetEntry(e.key)
    if not cur or (not cur.kind and (e.at or 0) > (cur.at or 0)) then
        return cur and "updated" or "added"
    elseif cur.kind == e.kind then
        return "same"
    elseif (e.at or 0) > (cur.at or 0) then
        return "updated"
    end
    return "older" -- you changed or removed this player more recently
end

-- Stats { added, updated, same, older } a merge of `list` would give, without changing anything.
function ns.PreviewMerge(list)
    local stats = { added = 0, updated = 0, same = 0, older = 0 }
    for _, e in ipairs(list) do
        local result = MergeResult(e)
        stats[result] = stats[result] + 1
    end
    return stats
end

-- Merge incoming entries ({ key, kind, at, by }), newest change per player wins.
-- Returns stats { added, updated, same, older }.
function ns.MergeEntries(list)
    local stats = { added = 0, updated = 0, same = 0, older = 0 }
    for _, e in ipairs(list) do
        local result = MergeResult(e)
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
-- Players that keep the same mark are left untouched (no new revision to sync).
function ns.ReplaceEntries(list)
    local now, me = Now(), ns.PlayerKey()
    local incoming = {}
    for _, e in ipairs(list) do incoming[e.key:lower()] = e.kind end
    for key, entry in pairs(ns.db.marks) do
        if entry.kind and not incoming[key:lower()] then Store(key, { at = now, by = me }) end
    end
    RebuildIndex()
    for _, e in ipairs(list) do
        if ns.GetMark(e.key) ~= e.kind then
            Store(e.key, { kind = e.kind, at = now, by = e.by or me })
        end
    end
    RebuildIndex()
    ns.Fire("MARKS_CHANGED")
end

---------------------------------------------------------------------------
-- Sync bookkeeping (read-only views of the personal list for Sync.lua)
---------------------------------------------------------------------------
function ns.GetOwnerId() return ns.db.sync.owner end
function ns.GetRevision() return ns.db.sync.rev end

-- Changes after revision `since`, oldest first, as { key, kind, rev } (kind nil = removed).
-- Returns every current mark and full = true instead when "changes since" can't be
-- trusted: the peer has nothing yet (since <= 0), a removal it never saw has already
-- expired (since < prunedUpTo), or its copy is ahead of us (saved data was reset).
-- With full = true the peer replaces its copy.
function ns.ChangesSince(since)
    local sync = ns.db.sync
    since = tonumber(since) or 0
    local full = since <= 0 or since < sync.prunedUpTo or since > sync.rev
    local list = {}
    for key, e in pairs(ns.db.marks) do
        if (full and e.kind) or (not full and e.rev > since) then
            list[#list + 1] = { key = key, kind = e.kind, rev = e.rev }
        end
    end
    table.sort(list, function(a, b) return a.rev < b.rev end)
    return list, full
end

---------------------------------------------------------------------------
-- Settings
--
-- ns.db.settings saves only what the player changed. Everything else reads through to
-- ns.DEFAULTS.settings (metatable), so a new default reaches everyone who never touched
-- that setting. Reading ns.db.settings[key] directly is fine; don't pairs() over it.
---------------------------------------------------------------------------
local function IsDefault(key, value)
    return value == ns.DEFAULTS.settings[key]
end

function ns.GetSetting(key)
    return ns.db.settings[key]
end

function ns.SetSetting(key, value)
    if IsDefault(key, value) then
        rawset(ns.db.settings, key, nil)
    else
        ns.db.settings[key] = value
    end
    ns.Fire("SETTINGS_CHANGED", key, value)
end

function ns.ResetSettings()
    wipe(ns.db.settings) -- keeps the metatable
    ns.Fire("SETTINGS_CHANGED")
end

-- Drops saved values equal to their default (also catches direct writes to ns.db.settings)
local function PruneSettings(s)
    for key, value in pairs(s) do
        if IsDefault(key, value) then s[key] = nil end
    end
end

-- One-time fixes for saved settings, run in order on load. settingsVersion in the saved
-- data is how many have run. Add new ones at the end; never change or remove old ones.
local SETTINGS_MIGRATIONS = {
    -- 1 (0.9.0): 0.8.0 saved every default, so values equal to a 0.8.0 default whose
    -- default has since changed are cleared, or they would look like the player's choice.
    -- Friendly alerts: on -> off. Pulse speed: 0.75 -> 0.25.
    function(s)
        s.alert_enemy_friendly = nil
        s.alert_ally_friendly = nil
        if s.pulseSpeed == 0.75 then s.pulseSpeed = nil end
    end,
}

local function LoadSettings(db)
    if type(db.settings) ~= "table" then db.settings = {} end
    local s = db.settings
    local done = tonumber(db.settingsVersion) or 0
    for i = done + 1, #SETTINGS_MIGRATIONS do SETTINGS_MIGRATIONS[i](s) end
    db.settingsVersion = #SETTINGS_MIGRATIONS
    PruneSettings(s)
    setmetatable(s, { __index = ns.DEFAULTS.settings })
end

ns.OnGameEvent("PLAYER_LOGOUT", function()
    if ns.db then PruneSettings(ns.db.settings) end
end)

---------------------------------------------------------------------------
-- Load
---------------------------------------------------------------------------
-- Fills missing saved values from `src`. Skips `skip` keys (settings: see LoadSettings).
local function ApplyDefaults(dst, src, skip)
    for k, v in pairs(src) do
        if skip and skip[k] then
            -- handled elsewhere
        elseif type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            ApplyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function NewOwnerId()
    return ("%04x%04x"):format(math.random(0, 0xffff), math.random(0, 0xffff))
end

-- v1 stored marks as ["Name-Realm"] = "kind"; v2 stores entry tables; v3 adds `rev`.
-- Also drops unknown kinds and expired tombstones, remembering the highest dropped rev.
local function MigrateAndClean(db)
    local marks, sync, now = db.marks, db.sync, Now()
    if type(sync.owner) ~= "string" or not sync.owner:match("^%x%x%x%x%x%x%x%x$") then
        sync.owner = NewOwnerId()
    end
    local unversionedRev = sync.rev + 1 -- shared by all entries saved before revisions existed
    local hadUnversioned = false
    for key, entry in pairs(marks) do
        if type(entry) == "string" then
            entry = { kind = entry, at = now }
            marks[key] = entry
        end
        if type(entry) ~= "table"
            or (entry.kind and not ns.STYLES[entry.kind])
            or (not entry.kind and now - (entry.at or 0) > TOMBSTONE_TTL) then
            if type(entry) == "table" and type(entry.rev) == "number" then
                sync.prunedUpTo = math.max(sync.prunedUpTo, entry.rev)
            end
            marks[key] = nil
        elseif type(entry.rev) ~= "number" then
            entry.rev = unversionedRev
            hadUnversioned = true
        end
    end
    if hadUnversioned then sync.rev = unversionedRev end
end

ns.OnGameEvent("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    GrudgeNoteDB = GrudgeNoteDB or {}
    ApplyDefaults(GrudgeNoteDB, ns.DEFAULTS, { settings = true })
    LoadSettings(GrudgeNoteDB)
    MigrateAndClean(GrudgeNoteDB)
    GrudgeNoteDB.version = 3
    ns.db = GrudgeNoteDB
    RebuildIndex()
    ns.Fire("READY")
end)
