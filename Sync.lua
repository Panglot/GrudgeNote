-- Sync: guild sync of everyone's personal lists (docs/sync-plan.md, section 6).
-- Comm carries the messages, Core owns the personal list, Peers holds everyone else's copies.
--
-- Messages (Comm tag "S1", fields separated by "~"):
--   H~owner~rev~ask                 hello: my list is at `rev`. ask = 1: answer with your hello
--   Q~owner~since                   query, whispered to the owner: your changes since `since`
--   C~owner~rev~since~full~entries  changes since `since` (full = 1: the whole list)
--   U~owner~rev~entry               one live change, made right after revision rev - 1
-- Entries: "code,key;code,key" with the kind's code from ns.STYLES, or "x" for removed.
--
-- When: a hello asking for answers at login, when joining a guild and on /gn sync now;
-- U on every mark change; a quiet hello every 15 minutes to catch anything missed.

local _, ns = ...
local Sync = {}
ns.Sync = Sync
local Comm, Peers = ns.Comm, ns.Peers

local TAG               = "S1"
local REMOVED           = "x"   -- must never be a kind code in ns.STYLES
local CHANNEL           = "guild"
local LOGIN_DELAY       = 8     -- seconds after login before the first hello (roster loads)
local HELLO_REPLY_DELAY = { 1, 10 } -- random wait so a guild doesn't answer all at once
local QUERY_COLLECT     = 3     -- owner waits this long to answer several queries at once
local QUERY_RETRY       = 15    -- don't ask the same owner again sooner than this
local HEARTBEAT         = 15 * 60

local function Owner() return ns.GetOwnerId() end

-- Nothing is sent or accepted before the player answered the sync popup (SyncPrompt.lua)
function Sync.GuildEnabled()
    return ns.db ~= nil and ns.SyncPromptAnswered() and ns.GetSetting("syncGuild") and IsInGuild()
end

---------------------------------------------------------------------------
-- Guild roster: whispers are only accepted from guildmates
---------------------------------------------------------------------------
local roster, rosterLoaded, rosterComplete, inGuild = {}, false, false, false
local LEAVE_CONFIRM = 10 -- seconds "not in a guild" must last before copies are dropped

local function IsGuildmate(key)
    return key ~= nil and roster[key:lower()] == true
end

-- Copies are saved and must survive logout, so they're only dropped for a confirmed reason.
-- Each drop is printed so testers can see why a shared list disappeared.
local function Drop(keep, reason)
    for _, copy in ipairs(Peers.Prune(CHANNEL, keep)) do
        ns.Print(("sync: removed %s's shared list (%s)"):format(tostring(copy.name), reason))
    end
end

-- Guildmates who left: only judged on a roster that lists every member, since the game
-- can hand out a partial roster while it loads (anyone missing would look gone).
local function DropLeftGuildmates()
    if not ns.GetSetting("syncGuild") or not rosterComplete or not IsInGuild() then return end
    Drop(function(copy) return IsGuildmate(copy.name) end, "not in your guild anymore")
end

local function RebuildRoster()
    local total = GetNumGuildMembers and GetNumGuildMembers() or 0
    if ns.issecret(total) or total == 0 then return end -- not loaded yet
    wipe(roster)
    local found = 0
    for i = 1, total do
        local key = ns.KeyFromFullName((GetGuildRosterInfo(i)))
        if key then
            roster[key:lower()] = true
            found = found + 1
        end
    end
    rosterLoaded = true
    rosterComplete = found == total
end

local function RequestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster()
    elseif GuildRoster then GuildRoster() end
end

---------------------------------------------------------------------------
-- Encoding
---------------------------------------------------------------------------
local function EncodeEntries(list)
    local parts = {}
    for i, e in ipairs(list) do
        parts[i] = (e.kind and ns.STYLES[e.kind].code or REMOVED) .. "," .. e.key
    end
    return table.concat(parts, ";")
end

local function DecodeEntries(text)
    local list = {}
    for item in (text or ""):gmatch("[^;]+") do
        local code, key = item:match("^(%a),(.+)$")
        if code and ns.IsValidKey(key) then
            local kind = code ~= REMOVED and ns.KindFromCode(code) or nil
            if kind or code == REMOVED then list[#list + 1] = { key = key, kind = kind } end
        end
    end
    return list
end

local function Send(dist, target, ...)
    return Comm.Send(dist, target, TAG, table.concat({ ... }, "~"))
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function SendHello(ask)
    if not Sync.GuildEnabled() then return end
    Send("GUILD", nil, "H", Owner(), ns.GetRevision(), ask and 1 or 0)
end

local helloReplyPending = false
local function ScheduleHelloReply()
    if helloReplyPending then return end -- several hellos in a row get one answer
    helloReplyPending = true
    C_Timer.After(math.random(HELLO_REPLY_DELAY[1], HELLO_REPLY_DELAY[2]), function()
        helloReplyPending = false
        SendHello(false)
    end)
end

local lastQuery = {} -- owner -> GetTime() of our last query
local function Ask(owner, sender)
    local last = lastQuery[owner]
    if last and GetTime() - last < QUERY_RETRY then return end
    lastQuery[owner] = GetTime()
    local copy = Peers.Get(owner)
    Send("WHISPER", sender, "Q", owner, copy and copy.rev or 0)
end

-- Queries for our list are collected for a moment, then answered once from the oldest
-- revision asked: by whisper for one asker, on the guild channel for several.
local queries
local function AnswerQueries()
    local q = queries
    queries = nil
    if not q or not Sync.GuildEnabled() then return end
    local list, full = ns.ChangesSince(q.since)
    local body = { "C", Owner(), ns.GetRevision(), q.since, full and 1 or 0, EncodeEntries(list) }
    if q.count == 1 then
        Send("WHISPER", next(q.who), unpack(body))
    else
        Send("GUILD", nil, unpack(body))
    end
end

local function OnQuery(since, sender)
    if not queries then
        queries = { since = since, who = {}, count = 0 }
        C_Timer.After(QUERY_COLLECT, AnswerQueries)
    end
    queries.since = math.min(queries.since, since)
    if not queries.who[sender] then
        queries.who[sender] = true
        queries.count = queries.count + 1
    end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function OnHello(owner, rev, ask, sender)
    local copy = Peers.Get(owner)
    if not copy or copy.rev ~= rev then Ask(owner, sender) end
    if ask then ScheduleHelloReply() end
end

local function OnChanges(owner, rev, since, full, entries, sender)
    if not Peers.Apply(owner, sender, CHANNEL, rev, since, full, DecodeEntries(entries)) then
        Ask(owner, sender) -- we missed something in between
    end
end

local function OnUpdate(owner, rev, entry, sender)
    local copy = Peers.Get(owner)
    if copy and copy.rev == rev - 1 then
        Peers.Apply(owner, sender, CHANNEL, rev, rev - 1, false, DecodeEntries(entry))
    elseif not copy or copy.rev < rev then
        Ask(owner, sender)
    end
end

Comm.Register(TAG, function(body, sender, dist)
    if not Sync.GuildEnabled() then return end
    if dist == "WHISPER" then
        if not IsGuildmate(sender) then return end
    elseif dist ~= "GUILD" then
        return
    end
    local f = { strsplit("~", body) }
    local kind, owner = f[1], f[2]
    if not Peers.IsValidOwner(owner) then return end
    if kind == "Q" then
        if owner == Owner() then OnQuery(tonumber(f[3]) or 0, sender) end
        return
    end
    if owner == Owner() then return end -- our own list, from an alt or an echo
    local rev = tonumber(f[3])
    if not rev then return end
    if kind == "H" then
        OnHello(owner, rev, f[4] == "1", sender)
    elseif kind == "C" then
        OnChanges(owner, rev, tonumber(f[4]) or 0, f[5] == "1", f[6], sender)
    elseif kind == "U" then
        OnUpdate(owner, rev, f[4], sender)
    end
end)

---------------------------------------------------------------------------
-- Triggers
---------------------------------------------------------------------------
ns.On("MARKS_CHANGED", function(key, kind)
    if not Sync.GuildEnabled() then return end
    if key then
        Send("GUILD", nil, "U", Owner(), ns.GetRevision(), EncodeEntries({ { key = key, kind = kind } }))
    else
        SendHello(false) -- import or migration: peers see the new revision and ask
    end
end)

ns.On("SETTINGS_CHANGED", function(key)
    if key ~= nil and key ~= "syncGuild" then return end
    if ns.GetSetting("syncGuild") then
        RequestRoster()
        SendHello(true)
    else
        Drop(nil, "guild sync turned off")
    end
end)

local started = false
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    if started or not ns.db then return end -- only the first loading screen of a session
    started = true
    inGuild = IsInGuild()
    RequestRoster()
    C_Timer.After(LOGIN_DELAY, function() SendHello(true) end)
    C_Timer.NewTicker(HEARTBEAT, function() SendHello(false) end)
end)

ns.OnGameEvent("GUILD_ROSTER_UPDATE", function()
    if not ns.db then return end
    RebuildRoster()
    DropLeftGuildmates()
end)

-- IsInGuild() can be false for a moment during loading screens and logout, so leaving
-- only counts if it's still true LEAVE_CONFIRM seconds later (timers don't run after logout).
ns.OnGameEvent("PLAYER_GUILD_UPDATE", function()
    if not ns.db then return end
    local now = IsInGuild()
    if now and not inGuild then
        RequestRoster()
        C_Timer.After(LOGIN_DELAY, function() SendHello(true) end)
    elseif not now and inGuild then
        C_Timer.After(LEAVE_CONFIRM, function()
            if IsInGuild() then return end
            rosterLoaded, rosterComplete = false, false
            wipe(roster)
            Drop(nil, "you left the guild")
        end)
    end
    inGuild = now
end)

---------------------------------------------------------------------------
-- /gn sync
---------------------------------------------------------------------------
local function Ago(t)
    local s = math.max(0, (GetServerTime and GetServerTime() or time()) - (t or 0))
    if s < 90 then return s .. " s ago" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
    if s < 129600 then return math.floor(s / 3600 + 0.5) .. " h ago" end
    return math.floor(s / 86400 + 0.5) .. " days ago"
end

function Sync.SetGuild(on)
    ns.SetSetting("syncGuild", on and true or false)
    ns.Print("guild sync " .. (on and "|cff40ff40on|r" or "|cffff5555off|r")
        .. (on and not IsInGuild() and " (you're not in a guild)" or ""))
end

function Sync.Now()
    if not Sync.GuildEnabled() then ns.Print("guild sync is off (/gn sync on) or you're not in a guild") return end
    wipe(lastQuery)
    SendHello(true)
    ns.Print("sync: hello sent to the guild")
end

function Sync.PrintStatus()
    ns.Print(("guild sync: %s, in a guild: %s, roster: %s"):format(
        ns.GetSetting("syncGuild") and "|cff40ff40on|r" or "|cffff5555off|r",
        IsInGuild() and "yes" or "no",
        not rosterLoaded and "not loaded" or rosterComplete and "complete" or "partial"))
    if not ns.SyncPromptAnswered() then ns.Print("paused until you answer the sync popup") end
    ns.Print(("your list: revision %d, owner id %s"):format(ns.GetRevision(), tostring(Owner())))
    local n = Peers.Count()
    ns.Print(n == 0 and "no shared lists yet" or (n .. " shared list" .. (n == 1 and "" or "s") .. ":"))
    for owner, copy in Peers.Each() do
        ns.Print(("  %s: %d marks, revision %d, updated %s (%s)"):format(tostring(copy.name),
            Peers.CountMarks(copy), copy.rev or 0, Ago(copy.seen), owner))
    end
    local s = Comm.GetStats()
    if s.queued > 0 then ns.Print(s.queued .. " messages waiting to be sent") end
end
