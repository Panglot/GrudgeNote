-- Sync: the protocol that shares everyone's personal list (docs/sync-plan.md, section 5).
-- Comm carries the messages, Core owns the personal list, Peers holds everyone else's copies.
-- Who receives what is up to the channels (SyncGuild.lua, later friends), registered with
-- Sync.RegisterChannel.
--
-- Messages (Comm tag per channel: "S1" guild, "F1" friends; fields separated by "~"):
--   H~owner~rev~ask                 hello: my list is at `rev`. ask = 1: answer with your hello
--   Q~owner~since                   query, sent to the owner: your changes since `since`
--   C~owner~rev~since~full~entries  changes since `since` (full = 1: the whole list)
--   U~owner~rev~entry               one live change, made right after revision rev - 1
-- Entries: "code,key;code,key" with the kind's code from ns.STYLES, or "x" for removed.
--
-- When: a hello asking for answers at login and on /gn sync now (channels add their own,
-- like joining a guild); U on every mark change; a quiet hello every 15 minutes.
--
-- A channel is a table with:
--   name                     key in a copy's `via` ("guild"), also used in chat lines
--   tag                      Comm tag of its messages: a message is only ever handled by its channel
--   loginDelay               optional: seconds after login before its first hello (default LOGIN_DELAY)
--   setting                  settings key that turns it on ("syncGuild")
--   answerByBroadcast        several askers get one Broadcast instead of one reply each
--   Available()              can it be used right now (in a guild...)
--   Resolve(sender, dist)    -> character key if `sender` is a member reachable this way, else nil;
--                            optional second value: BattleTag, saved on the copy (Peers.Apply)
--   Broadcast(body)          send to every member
--   Reply(sender, dist, body) send to one member, back the way their message came
--   OnEnabled()              optional: the setting was just turned on
--   Status()                 optional: one line for /gn sync

local _, ns = ...
local Sync = {}
ns.Sync = Sync
local Comm, Peers = ns.Comm, ns.Peers

local REMOVED      = "x"   -- must never be a kind code in ns.STYLES
local LOGIN_DELAY  = 8     -- seconds after login before the first hello (rosters load)
local REPLY_DELAY  = { 1, 10 } -- random wait before answering hellos, so not everyone answers at once
local QUERY_COLLECT = 3    -- owner waits this long to answer several queries at once
local QUERY_RETRY  = 15    -- don't ask the same owner again sooner than this
local HEARTBEAT    = 15 * 60
local HEARD_TTL    = 2 * HEARTBEAT + 60 -- members send at least a hello per heartbeat

Sync.LOGIN_DELAY = LOGIN_DELAY

local function Owner() return ns.GetOwnerId() end

---------------------------------------------------------------------------
-- Channels
---------------------------------------------------------------------------
local channels = {}
local heard = {}    -- channel -> lower character key -> GetTime() of their last accepted message
local OnMessage     -- defined under Receiving

function Sync.RegisterChannel(ch)
    channels[#channels + 1] = ch
    heard[ch] = {}
    Comm.Register(ch.tag, function(body, sender, dist) OnMessage(ch, body, sender, dist) end)
end

-- Did `key` send us anything on this channel lately (so they have it turned on)?
function Sync.Heard(ch, key)
    local t = key and heard[ch][key:lower()]
    return t ~= nil and GetTime() - t < HEARD_TTL
end

function Sync.Channels() return ipairs(channels) end

-- Nothing is sent or accepted before the player answered the sync popup (SyncPrompt.lua)
function Sync.IsEnabled(ch)
    return ns.db ~= nil and ns.SyncPromptAnswered() and ns.GetSetting(ch.setting) and ch.Available()
end

-- Copies are saved and must survive logout, so they're only dropped for a confirmed reason.
-- Each drop is printed so testers can see why a shared list disappeared.
-- keep(copy) -> true keeps the copy on this channel; keep = nil drops all of the channel's copies.
function Sync.Drop(ch, keep, reason)
    for _, copy in ipairs(Peers.Prune(ch.name, keep)) do
        ns.Print(("sync: removed %s's shared list (%s)"):format(tostring(copy.name), reason))
    end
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

-- Comm.Send for channels, with the channel's tag
function Sync.Send(ch, dist, target, body)
    return Comm.Send(dist, target, ch.tag, body)
end

local function Join(...) return table.concat({ ... }, "~") end

---------------------------------------------------------------------------
-- Collected replies: answers to several askers on one channel are gathered for a moment,
-- then sent once (one Broadcast if the channel prefers it, otherwise one Reply each).
---------------------------------------------------------------------------
local function NewBatch()
    return { askers = {}, count = 0 }
end

local function AddAsker(batch, sender, dist)
    local id = dist .. "\1" .. tostring(sender)
    if batch.askers[id] then return end
    batch.askers[id] = { sender = sender, dist = dist }
    batch.count = batch.count + 1
end

local function SendBatch(ch, batch, body)
    if batch.count > 1 and ch.answerByBroadcast then
        ch.Broadcast(body)
        return
    end
    for _, a in pairs(batch.askers) do ch.Reply(a.sender, a.dist, body) end
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function HelloBody(ask)
    return Join("H", Owner(), ns.GetRevision(), ask and 1 or 0)
end

function Sync.Hello(ch, ask)
    if not Sync.IsEnabled(ch) then return end
    ch.Broadcast(HelloBody(ask))
end

local function HelloAll(ask)
    for _, ch in ipairs(channels) do Sync.Hello(ch, ask) end
end

local helloReplies = {} -- channel -> batch waiting for its timer
local function ScheduleHelloReply(ch, sender, dist)
    local batch = helloReplies[ch]
    if not batch then
        batch = NewBatch()
        helloReplies[ch] = batch
        C_Timer.After(math.random(REPLY_DELAY[1], REPLY_DELAY[2]), function()
            helloReplies[ch] = nil
            if Sync.IsEnabled(ch) then SendBatch(ch, batch, HelloBody(false)) end
        end)
    end
    AddAsker(batch, sender, dist)
end

local lastQuery = {} -- owner -> GetTime() of our last query
local function Ask(ch, owner, sender, dist)
    local last = lastQuery[owner]
    if last and GetTime() - last < QUERY_RETRY then return end
    lastQuery[owner] = GetTime()
    local copy = Peers.Get(owner)
    ch.Reply(sender, dist, Join("Q", owner, copy and copy.rev or 0))
end

-- Queries for our list are answered once per channel from the oldest revision asked
local queries = {} -- channel -> batch with .since
local function OnQuery(ch, since, sender, dist)
    local batch = queries[ch]
    if not batch then
        batch = NewBatch()
        batch.since = since
        queries[ch] = batch
        C_Timer.After(QUERY_COLLECT, function()
            queries[ch] = nil
            if not Sync.IsEnabled(ch) then return end
            local list, full = ns.ChangesSince(batch.since)
            SendBatch(ch, batch, Join("C", Owner(), ns.GetRevision(), batch.since, full and 1 or 0,
                EncodeEntries(list)))
        end)
    end
    batch.since = math.min(batch.since, since)
    AddAsker(batch, sender, dist)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function OnHello(ch, owner, rev, ask, sender, dist)
    local copy = Peers.Get(owner)
    if not copy or copy.rev ~= rev then Ask(ch, owner, sender, dist) end
    if ask then ScheduleHelloReply(ch, sender, dist) end
end

local function OnChanges(ch, owner, rev, since, full, entries, sender, dist, name, tag)
    if not Peers.Apply(owner, name, ch.name, rev, since, full, DecodeEntries(entries), tag) then
        Ask(ch, owner, sender, dist) -- we missed something in between
    end
end

local function OnUpdate(ch, owner, rev, entry, sender, dist, name, tag)
    local copy = Peers.Get(owner)
    if copy and copy.rev == rev - 1 then
        Peers.Apply(owner, name, ch.name, rev, rev - 1, false, DecodeEntries(entry), tag)
    elseif not copy or copy.rev < rev then
        Ask(ch, owner, sender, dist)
    end
end

OnMessage = function(ch, body, sender, dist)
    if not Sync.IsEnabled(ch) then return end
    local name, tag = ch.Resolve(sender, dist) -- character key and BattleTag, nil = not a member
    if not name then return end
    heard[ch][name:lower()] = GetTime()
    local f = { strsplit("~", body) }
    local kind, owner = f[1], f[2]
    if not Peers.IsValidOwner(owner) then return end
    if kind == "Q" then
        if owner == Owner() then OnQuery(ch, tonumber(f[3]) or 0, sender, dist) end
        return
    end
    if owner == Owner() then return end -- our own list, from an alt or an echo
    local rev = tonumber(f[3])
    if not rev then return end
    if kind == "H" then
        OnHello(ch, owner, rev, f[4] == "1", sender, dist)
    elseif kind == "C" then
        OnChanges(ch, owner, rev, tonumber(f[4]) or 0, f[5] == "1", f[6], sender, dist, name, tag)
    elseif kind == "U" then
        OnUpdate(ch, owner, rev, f[4], sender, dist, name, tag)
    end
end

---------------------------------------------------------------------------
-- Triggers
---------------------------------------------------------------------------
ns.On("MARKS_CHANGED", function(key, kind)
    for _, ch in ipairs(channels) do
        if Sync.IsEnabled(ch) then
            if key then
                ch.Broadcast(Join("U", Owner(), ns.GetRevision(),
                    EncodeEntries({ { key = key, kind = kind } })))
            else
                ch.Broadcast(HelloBody(false)) -- import or migration: peers see the new revision and ask
            end
        end
    end
end)

ns.On("SETTINGS_CHANGED", function(key)
    for _, ch in ipairs(channels) do
        if key == nil or key == ch.setting then
            if ns.GetSetting(ch.setting) then
                if ch.OnEnabled then ch.OnEnabled() end
                Sync.Hello(ch, true)
            else
                Sync.Drop(ch, nil, ch.name .. " sync turned off")
            end
        end
    end
end)

local started = false
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    if started or not ns.db then return end -- only the first loading screen of a session
    started = true
    for _, ch in ipairs(channels) do
        C_Timer.After(ch.loginDelay or LOGIN_DELAY, function() Sync.Hello(ch, true) end)
    end
    C_Timer.NewTicker(HEARTBEAT, function() HelloAll(false) end)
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

local function Find(name)
    for _, ch in ipairs(channels) do
        if ch.name == name then return ch end
    end
end

function Sync.SetEnabled(name, on)
    local ch = Find(name)
    if not ch then return end
    ns.SetSetting(ch.setting, on and true or false)
    local note = on and not ch.Available() and ch.unavailableNote
    ns.Print(name .. " sync " .. (on and "|cff40ff40on|r" or "|cffff5555off|r")
        .. (note and (" (" .. note .. ")") or ""))
end

function Sync.SetGuild(on) Sync.SetEnabled("guild", on) end

function Sync.Now()
    local any = false
    wipe(lastQuery)
    for _, ch in ipairs(channels) do
        if Sync.IsEnabled(ch) then
            Sync.Hello(ch, true)
            ns.Print("sync: hello sent (" .. ch.name .. ")")
            any = true
        end
    end
    if not any then ns.Print("sync is off or there's no one to sync with (/gn sync on)") end
end

function Sync.PrintStatus()
    for _, ch in ipairs(channels) do
        local line = ch.name .. " sync: " .. (ns.GetSetting(ch.setting) and "|cff40ff40on|r" or "|cffff5555off|r")
        if ch.Status then line = line .. ", " .. ch.Status() end
        ns.Print(line)
    end
    if not ns.SyncPromptAnswered() then ns.Print("paused until you answer the sync popup") end
    ns.Print(("your list: revision %d, owner id %s"):format(ns.GetRevision(), tostring(Owner())))
    local n = Peers.Count()
    ns.Print(n == 0 and "no shared lists yet" or (n .. " shared list" .. (n == 1 and "" or "s") .. ":"))
    for owner, copy in Peers.Each() do
        local via = {}
        for c in pairs(copy.via) do via[#via + 1] = c end
        table.sort(via)
        ns.Print(("  %s: %d marks, revision %d, updated %s (%s, %s)"):format(tostring(copy.name),
            Peers.CountMarks(copy), copy.rev or 0, Ago(copy.seen), table.concat(via, "+"), owner))
    end
    local s = Comm.GetStats()
    if s.queued > 0 then ns.Print(s.queued .. " messages waiting to be sent") end
end
