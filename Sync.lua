-- Sync: the protocol that shares everyone's personal list (docs/dev-notes.md).
-- Comm carries the messages, Core owns the personal list, Peers holds everyone else's copies.
-- Who receives what is up to the channels (SyncGuild.lua, later friends), registered with
-- Sync.RegisterChannel.
--
-- Messages (Comm tag per channel: "S1" guild, "F1" friends; fields separated by "~"):
--   H~owner~rev~ask~taghash         hello: my list is at `rev`. ask = 1: answer with your hello.
--                                   taghash: hash of my BattleTag (channels with OwnTagHash), so
--                                   my Battle.net friends can recognise relayed copies of my list
--   Q~owner~since                   query, sent to the owner: your changes since `since`
--   C~owner~rev~since~full~entries  changes since `since` (full = 1: the whole list)
--   U~owner~rev~entry               one live change, made right after revision rev - 1
-- Relaying (passing on copies of other players' lists, see Relaying below):
--   L~me~ask~offers                 offer: copies I can pass on. ask = 1: answer with your offer
--                                   offers: "owner,rev,name,taghash;..." (taghash may be empty)
--   P~owner                         pull, sent to a holder: send me your copy of `owner`
--   R~owner~rev~entries             relayed copy: the holder's whole copy of `owner` at `rev`
-- Entries: "code,key;code,key" with the kind's code from ns.STYLES, or "x" for removed.
-- Versions before 0.10.0 ignore L, P and R.
--
-- When: a hello and an offer asking for answers at login and on /gn sync now (channels add
-- their own, like joining a guild); U on every mark change; a quiet hello every 15 minutes.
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
--   IsReady()                optional: false while Resolve can't verify members yet (roster
--                            still loading). Hellos asking for answers wait for it, and a
--                            message rejected meanwhile triggers one; call Sync.ChannelReady(ch)
--                            when it turns true
--   Status()                 optional: one line for /gn sync
-- Relaying, all three or none (the channel then doesn't relay):
--   SendToEach(bodyFor)      send bodyFor(key) to every member it's not nil for, including
--                            members other messages skip; bodyFor(nil) for one broadcast
--   CanRelay(copy, toKey)    may `copy` be passed on to member `toKey` (nil: everyone) here?
--   AcceptRelay(name, hash)  take a relayed copy of the owner `name` (BattleTag hash, may be
--                            "")? -> true and optionally the owner's BattleTag, or nil
--   TagHash(btag)            optional: hash of a BattleTag for offers, nil if there's none
--   OwnTagHash()             optional: hash of our own BattleTag, sent in hellos, or nil
--   relayYieldsTo            optional channel name: offers here are ignored for copies that
--                            came through that channel (friends yield to the guild)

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

local function AddAsker(batch, sender, dist, name)
    local id = dist .. "\1" .. tostring(sender)
    if batch.askers[id] then return end
    batch.askers[id] = { sender = sender, dist = dist, name = name }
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
local function HelloBody(ch, ask)
    local hash = ch.OwnTagHash and ch.OwnTagHash()
    return Join("H", Owner(), ns.GetRevision(), ask and 1 or 0, hash or "")
end

local SendOffers -- defined under Relaying

function Sync.Hello(ch, ask)
    if not Sync.IsEnabled(ch) then return end
    ch.Broadcast(HelloBody(ch, ask))
    if ask then SendOffers(ch, true) end
end

-- Answers to a hello come back by whisper, which a channel can only accept once it knows
-- its members, so a hello asking for answers waits until the channel is ready.
local waiting = {} -- channel -> true: send a hello asking for answers once it's ready

local function IsReady(ch) return not ch.IsReady or ch.IsReady() end

function Sync.HelloWhenReady(ch)
    if IsReady(ch) then Sync.Hello(ch, true) else waiting[ch] = true end
end

function Sync.ChannelReady(ch)
    if not waiting[ch] or not IsReady(ch) then return end
    waiting[ch] = nil
    Sync.Hello(ch, true)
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
            if Sync.IsEnabled(ch) then SendBatch(ch, batch, HelloBody(ch, false)) end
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
-- Relaying: lists reach players who are never online at the same time as their owner.
-- A copy is only passed on through the channel it came through, to members who could have
-- had it from the owner (the channel's CanRelay / AcceptRelay). Holders send offers, the
-- receiver picks the newest version of each list and pulls it from one holder. The owner's
-- own list always wins: it replaces relayed copies as soon as the owner is online.
---------------------------------------------------------------------------
local OFFER_LIMIT = 500 -- offers per message, more are ignored
-- Seconds to collect offers for a list before pulling it. Longer than an owner who is online
-- takes to send their own list (hello reply up to 10 s, query collect 3 s), so then the pull
-- is skipped: our copy is already as new.
local PULL_DELAY  = 15
local SERVE_RETRY = 15  -- don't send the same copy to the same player sooner than this

local function Relays(ch) return ch.SendToEach and ch.CanRelay and ch.AcceptRelay and true end

-- Offer message for member `toKey` (nil: everyone), or nil when there's nothing to say
local function OfferBody(ch, toKey, ask)
    local parts = {}
    for owner, copy in Peers.Each() do
        if #parts >= OFFER_LIMIT then break end
        if copy.name and ch.CanRelay(copy, toKey) then
            local hash = copy.tagHash or (copy.btag and ch.TagHash and ch.TagHash(copy.btag)) or ""
            parts[#parts + 1] = table.concat({ owner, copy.rev or 0, copy.name, hash }, ",")
        end
    end
    if #parts == 0 and not ask then return end
    return Join("L", Owner(), ask and 1 or 0, table.concat(parts, ";"))
end

SendOffers = function(ch, ask)
    if not Relays(ch) or not Sync.IsEnabled(ch) then return end
    ch.SendToEach(function(toKey) return OfferBody(ch, toKey, ask) end)
end

local offerReplies = {} -- channel -> batch waiting for its timer
local function ScheduleOfferReply(ch, sender, dist, name)
    local batch = offerReplies[ch]
    if not batch then
        batch = NewBatch()
        offerReplies[ch] = batch
        C_Timer.After(math.random(REPLY_DELAY[1], REPLY_DELAY[2]), function()
            offerReplies[ch] = nil
            if not Sync.IsEnabled(ch) then return end
            if batch.count > 1 and ch.answerByBroadcast then
                local body = OfferBody(ch, nil, false)
                if body then ch.Broadcast(body) end
                return
            end
            for _, a in pairs(batch.askers) do
                local body = OfferBody(ch, a.name, false)
                if body then ch.Reply(a.sender, a.dist, body) end
            end
        end)
    end
    AddAsker(batch, sender, dist, name)
end

local offers = {} -- owner -> best offer { rev, name, btag, hash, ch, sender, dist }
local pulls  = {} -- owner -> { ch, name, btag, hash }: pulled from a holder, waiting for R
local tagHashes = {} -- owner -> BattleTag hash from their hello, saved on their copy
local served = {} -- owner .. sender -> GetTime() we last sent them that copy

local function Pull(owner)
    local o = offers[owner]
    offers[owner] = nil
    if not o or not Sync.IsEnabled(o.ch) then return end
    local copy = Peers.Get(owner)
    if copy and copy.rev >= o.rev then return end -- the owner or another holder was faster
    pulls[owner] = { ch = o.ch, name = o.name, btag = o.btag, hash = o.hash }
    o.ch.Reply(o.sender, o.dist, Join("P", owner))
end

-- Better than offer `best`: newer, or as new from the channel that `best`'s channel yields to
local function IsBetterOffer(ch, rev, best)
    return not best or rev > best.rev or (rev == best.rev and best.ch.relayYieldsTo == ch.name)
end

local function OnOffer(ch, ask, text, sender, dist, name)
    if not Relays(ch) then return end
    if ask then ScheduleOfferReply(ch, sender, dist, name) end
    local n = 0
    for item in (text or ""):gmatch("[^;]+") do
        n = n + 1
        if n > OFFER_LIMIT then break end
        local owner, rev, ownerName, hash = item:match("^(%x+),(%d+),([^,]+),(%x*)$")
        rev = tonumber(rev)
        local copy = rev and Peers.IsValidOwner(owner) and owner ~= Owner() and Peers.Get(owner)
        local wanted = rev and Peers.IsValidOwner(owner) and owner ~= Owner() and ns.IsValidKey(ownerName)
            and not (copy and copy.rev >= rev)
            and not (copy and ch.relayYieldsTo and copy.via[ch.relayYieldsTo])
        local ok, btag
        if wanted then ok, btag = ch.AcceptRelay(ownerName, hash) end
        if ok and IsBetterOffer(ch, rev, offers[owner]) then
            if not offers[owner] then C_Timer.After(PULL_DELAY, function() Pull(owner) end) end
            offers[owner] = { rev = rev, name = ownerName, btag = btag, hash = hash ~= "" and hash or nil,
                ch = ch, sender = sender, dist = dist }
        end
    end
end

local function OnPull(ch, owner, sender, dist, name)
    if not Relays(ch) then return end
    local copy = Peers.Get(owner)
    if not copy or not copy.name or not ch.CanRelay(copy, name) then return end
    local id = owner .. "\1" .. tostring(sender)
    if served[id] and GetTime() - served[id] < SERVE_RETRY then return end
    served[id] = GetTime()
    ch.Reply(sender, dist, Join("R", owner, copy.rev, EncodeEntries(Peers.Entries(copy))))
end

local function OnRelayed(ch, owner, rev, entries)
    local p = pulls[owner]
    if not p or p.ch ~= ch then return end -- only copies we pulled on this channel
    pulls[owner] = nil
    local copy = Peers.Get(owner)
    if copy and copy.rev >= rev then return end
    if Peers.Apply(owner, p.name, ch.name, rev, 0, true, DecodeEntries(entries), p.btag, true) then
        Peers.Get(owner).tagHash = p.hash or Peers.Get(owner).tagHash
    end
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
-- Saves the BattleTag hash the owner sent on their copy (once there is one)
local function SaveTagHash(owner)
    local copy, hash = Peers.Get(owner), tagHashes[owner]
    if copy and hash then copy.tagHash = hash end
end

local function OnHello(ch, owner, rev, ask, sender, dist, hash)
    if hash and hash:match("^%x+$") and #hash <= 32 then
        tagHashes[owner] = hash
        SaveTagHash(owner)
    end
    local copy = Peers.Get(owner)
    if not copy or copy.rev ~= rev then Ask(ch, owner, sender, dist) end
    if ask then ScheduleHelloReply(ch, sender, dist) end
end

local function OnChanges(ch, owner, rev, since, full, entries, sender, dist, name, tag)
    if not Peers.Apply(owner, name, ch.name, rev, since, full, DecodeEntries(entries), tag) then
        Ask(ch, owner, sender, dist) -- we missed something in between
    end
    SaveTagHash(owner)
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
    if not name then
        -- maybe a member we can't verify yet: ask everyone again once we can
        if not IsReady(ch) then waiting[ch] = true end
        return
    end
    heard[ch][name:lower()] = GetTime()
    local f = { strsplit("~", body) }
    local kind, owner = f[1], f[2]
    if not Peers.IsValidOwner(owner) then return end
    if kind == "Q" then
        if owner == Owner() then OnQuery(ch, tonumber(f[3]) or 0, sender, dist) end
        return
    end
    if owner == Owner() then return end -- our own list, from an alt or an echo
    if kind == "P" then
        OnPull(ch, owner, sender, dist, name)
        return
    end
    local rev = tonumber(f[3])
    if not rev then return end
    if kind == "L" then
        OnOffer(ch, rev == 1, f[4], sender, dist, name)
    elseif kind == "R" then
        OnRelayed(ch, owner, rev, f[4])
    elseif kind == "H" then
        OnHello(ch, owner, rev, f[4] == "1", sender, dist, f[5])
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
                ch.Broadcast(HelloBody(ch, false)) -- import or migration: peers see the new revision and ask
            end
        end
    end
end)

ns.On("SETTINGS_CHANGED", function(key)
    for _, ch in ipairs(channels) do
        if key == nil or key == ch.setting then
            if ns.GetSetting(ch.setting) then
                if ch.OnEnabled then ch.OnEnabled() end
                Sync.HelloWhenReady(ch)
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
        C_Timer.After(ch.loginDelay or LOGIN_DELAY, function() Sync.HelloWhenReady(ch) end)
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
    wipe(served)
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
        ns.Print(("  %s: %d marks, revision %d, updated %s (%s%s, %s)"):format(tostring(copy.name),
            Peers.CountMarks(copy), copy.rev or 0, Ago(copy.seen), table.concat(via, "+"),
            copy.relayed and ", relayed" or "", owner))
    end
    local s = Comm.GetStats()
    if s.queued > 0 then ns.Print(s.queued .. " messages waiting to be sent") end
end
