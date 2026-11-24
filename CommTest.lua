-- In-game checks for the sync transport (docs/sync-plan.md, section 12).
--
--   /gn apicheck                                which APIs exist on this client
--   /gn commtest guild                          2 KB test message to the guild
--   /gn commtest whisper <Name-Realm>           ... to one player (your own name works too)
--   /gn commtest bnet <BattleTag or character>  ... to a Battle.net friend playing WoW
--   /gn commtest burst <guild|whisper|bnet> [target]   30 small messages at once (rate limit)
--   /gn commtest stats                          send queue statistics
--
-- The receiver must run Grudge Note too. It prints what arrived and answers the sender.

local _, ns = ...
local Comm = ns.Comm

local TEST_SIZE   = 2048
local BURST_COUNT = 30
local BURST_QUIET = 5 -- seconds without a burst message before the receiver reports

local function Yes(v) return v and "|cff40ff40yes|r" or "|cffff5555no|r" end

local function Exists(path) -- e.g. "C_ChatInfo.SendAddonMessage"
    local v = _G
    for part in path:gmatch("[^%.]+") do
        if type(v) ~= "table" then return false end
        v = v[part]
    end
    return v ~= nil
end

---------------------------------------------------------------------------
-- Battle.net friends currently in WoW
---------------------------------------------------------------------------
local function BNetWoWFriends()
    local list = {}
    if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then return list end
    local wow = BNET_CLIENT_WOW or "WoW"
    for i = 1, (BNGetNumFriends()) or 0 do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        local g = info and info.gameAccountInfo
        if g and g.isOnline and g.clientProgram == wow and g.gameAccountID then
            list[#list + 1] = {
                id = g.gameAccountID,
                tag = info.battleTag and info.battleTag:match("^[^#]+") or "?",
                character = g.characterName,
                realm = g.realmName,
                project = g.wowProjectID,
            }
        end
    end
    return list
end

local function SafeBNetFriends()
    local ok, list = pcall(BNetWoWFriends)
    if ok then return list end
    ns.Print("Battle.net friend list failed: " .. tostring(list))
    return {}
end

local function Who(sender, dist)
    if dist ~= "BNET" then return tostring(sender) end
    for _, f in ipairs(SafeBNetFriends()) do
        if f.id == sender then return f.tag .. " (" .. tostring(f.character) .. ")" end
    end
    return "Battle.net account " .. tostring(sender)
end

---------------------------------------------------------------------------
-- /gn apicheck
---------------------------------------------------------------------------
local API = {
    "C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.SendAddonMessage",
    "BNSendGameData", "BNGetNumFriends",
    "C_BattleNet.GetFriendAccountInfo", "C_BattleNet.GetFriendNumGameAccounts",
    "C_BattleNet.GetFriendGameAccountInfo",
    "GetGuildRosterInfo", "C_GuildInfo.GuildRoster",
    "C_FriendList.GetNumFriends", "C_FriendList.GetFriendInfoByIndex",
}

function ns.ApiCheck()
    ns.Print("---- apicheck ----")
    for _, name in ipairs(API) do ns.Print(name .. ": " .. Yes(Exists(name))) end
    ns.Print("addon prefix registered: " .. Yes(Comm.prefixRegistered)
        .. " (result " .. tostring(Comm.prefixResult) .. ")")
    ns.Print("BN_CHAT_MSG_ADDON event: " .. Yes(Comm.bnetReceive))
    ns.Print("in a guild: " .. Yes(IsInGuild()))
    -- Name formats: sync matches senders against these, so they must all become the same key
    local function Names(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = ns.issecret((select(i, ...))) and "<secret>" or tostring((select(i, ...))) end
        return table.concat(parts, " | ")
    end
    ns.Print("UnitName / UnitFullName: " .. Names(UnitName("player")) .. " / " .. Names(UnitFullName("player")))
    ns.Print("GetNormalizedRealmName: " .. Names(GetNormalizedRealmName()) .. ", your key: " .. tostring(ns.PlayerKey()))
    if IsInGuild() and GetNumGuildMembers and GetNumGuildMembers() > 0 then
        local raw = GetGuildRosterInfo(1)
        ns.Print("guild roster name: " .. Names(raw) .. " -> " .. tostring(ns.KeyFromFullName(raw)))
    end
    local friend = C_FriendList and C_FriendList.GetFriendInfoByIndex and C_FriendList.GetFriendInfoByIndex(1)
    if friend then
        ns.Print("friends list name: " .. Names(friend.name) .. " -> " .. tostring(ns.KeyFromFullName(friend.name)))
    end
    ns.Print("this client's WOW_PROJECT_ID: " .. tostring(WOW_PROJECT_ID))
    local friends = SafeBNetFriends()
    ns.Print("Battle.net friends in WoW: " .. #friends)
    for _, f in ipairs(friends) do
        ns.Print(("  %s: %s-%s, project %s"):format(f.tag, tostring(f.character),
            tostring(f.realm), tostring(f.project)))
    end
end

---------------------------------------------------------------------------
-- Test payload: numbered pieces with a 2-byte character ("ä"), so a chunk boundary
-- inside a character would show up as damage
---------------------------------------------------------------------------
local function MakeData(size)
    local parts, n, i = {}, 0, 0
    while n < size do
        i = i + 1
        local piece = i .. "-\195\164;"
        parts[#parts + 1] = piece
        n = n + #piece
    end
    return table.concat(parts)
end

local function Checksum(s)
    local sum = 0
    for i = 1, #s do sum = (sum * 31 + s:byte(i)) % 16777216 end
    return sum
end

local testCounter = math.random(0, 0xfff)
local function NewTestId()
    testCounter = testCounter + 1
    return ("%x"):format(testCounter)
end

-- Answers go back on the channel they came from (guild tests are answered by whisper)
local function Reply(sender, dist, tag, body)
    local replyDist = dist == "BNET" and "BNET" or "WHISPER"
    local ok, why = Comm.Send(replyDist, sender, tag, body)
    if not ok then ns.Print("commtest: couldn't answer " .. Who(sender, dist) .. ": " .. tostring(why)) end
end

---------------------------------------------------------------------------
-- Large message test
---------------------------------------------------------------------------
local pending = {} -- test id -> { started, label }

local function SendTest(dist, target, label)
    local id, data = NewTestId(), MakeData(TEST_SIZE)
    local body = ("%s~%d~%d~%s"):format(id, #data, Checksum(data), data)
    local ok, chunks = Comm.Send(dist, target, "T", body)
    if not ok then ns.Print("commtest: " .. tostring(chunks)) return end
    pending[id] = { started = GetTime(), label = label }
    local burst, perSecond = Comm.GetRate()
    ns.Print(("commtest: sending %d bytes to %s in %d chunks (about %d s at %d/s after a burst of %d)")
        :format(#data, label, chunks, math.max(0, math.ceil((chunks - burst) / perSecond)), perSecond, burst))
end

Comm.Register("T", function(body, sender, dist)
    local id, len, sum, data = body:match("^(%x+)~(%d+)~(%d+)~(.*)$")
    if not id then return end
    local intact = #data == tonumber(len) and Checksum(data) == tonumber(sum)
    ns.Print(("commtest from %s via %s: %d of %s bytes, %s"):format(Who(sender, dist), dist, #data, len,
        intact and "|cff40ff40intact|r" or "|cffff5555DAMAGED|r"))
    Reply(sender, dist, "TA", ("%s~%s~%d"):format(id, intact and "ok" or "bad", #data))
end)

Comm.Register("TA", function(body, sender, dist)
    local id, result, len = body:match("^(%x+)~(%a+)~(%d+)$")
    if not id then return end
    local p = pending[id]
    pending[id] = nil
    local took = p and (" after %.1f s"):format(GetTime() - p.started) or ""
    ns.Print(("commtest answer from %s via %s: %s, %s bytes%s"):format(Who(sender, dist), dist,
        result == "ok" and "|cff40ff40received intact|r" or "|cffff5555received DAMAGED|r", len, took))
end)

---------------------------------------------------------------------------
-- Burst test: sends BURST_COUNT one-chunk messages with the throttle lifted, to see
-- how many the game refuses (sender side) and how many arrive (receiver side)
---------------------------------------------------------------------------
local function SendBurst(dist, target, label)
    if Comm.QueueLength() > 0 then ns.Print("commtest: wait, the send queue isn't empty") return end
    local before = Comm.GetStats()
    local burst, perSecond = Comm.GetRate()
    Comm.SetRate(1000, 1000)
    local id = NewTestId()
    for seq = 1, BURST_COUNT do
        Comm.Send(dist, target, "TB", ("%s~%d~%d"):format(id, seq, BURST_COUNT))
    end
    ns.Print(("commtest burst: %d messages to %s with no throttle"):format(BURST_COUNT, label))
    local ticker
    ticker = C_Timer.NewTicker(0.5, function()
        if Comm.QueueLength() > 0 then return end
        ticker:Cancel()
        Comm.SetRate(burst, perSecond)
        local after = Comm.GetStats()
        ns.Print(("commtest burst sent: %d accepted, %d refusals retried, %d dropped, %d errors. Last: %s")
            :format(after.sent - before.sent, after.retried - before.retried,
                after.dropped - before.dropped, after.errors - before.errors, tostring(after.lastError)))
    end)
end

local bursts = {} -- sender + id -> { got, count, first, timer }

Comm.Register("TB", function(body, sender, dist)
    local id, _, count = body:match("^(%x+)~(%d+)~(%d+)$")
    if not id then return end
    local key = tostring(sender) .. "\1" .. id
    local b = bursts[key]
    if not b then
        b = { got = 0, count = tonumber(count), first = GetTime() }
        bursts[key] = b
    end
    b.got = b.got + 1
    if b.timer then b.timer:Cancel() end
    b.last = GetTime()
    b.timer = C_Timer.NewTimer(BURST_QUIET, function()
        bursts[key] = nil
        ns.Print(("commtest burst from %s via %s: %d of %d arrived over %.1f s"):format(
            Who(sender, dist), dist, b.got, b.count, b.last - b.first))
        Reply(sender, dist, "TBA", ("%d~%d"):format(b.got, b.count))
    end)
end)

Comm.Register("TBA", function(body, sender, dist)
    local got, count = body:match("^(%d+)~(%d+)$")
    if not got then return end
    ns.Print(("commtest burst answer from %s: %s of %s arrived"):format(Who(sender, dist), got, count))
end)

---------------------------------------------------------------------------
-- /gn commtest
---------------------------------------------------------------------------
local function PrintUsage()
    ns.Print("/gn commtest guild | whisper <Name-Realm> | bnet <BattleTag or character>")
    ns.Print("/gn commtest burst <guild | whisper ... | bnet ...>  |  /gn commtest stats")
end

-- -> dist, target, label  or  nil, error
local function ResolveTarget(mode, rest)
    if mode == "guild" then
        if not IsInGuild() then return nil, "you're not in a guild" end
        return "GUILD", nil, "the guild"
    elseif mode == "whisper" then
        local key, err = ns.ParseInputName(rest)
        if not key then return nil, err end
        return "WHISPER", key, key
    elseif mode == "bnet" then
        if not BNSendGameData then return nil, "BNSendGameData doesn't exist on this client" end
        local q = strtrim(rest or ""):lower()
        if q == "" then return nil, "name a Battle.net friend (BattleTag without #1234, or character name)" end
        for _, f in ipairs(SafeBNetFriends()) do
            if f.tag:lower() == q or (f.character and f.character:lower() == q) then
                return "BNET", f.id, f.tag .. " (" .. tostring(f.character) .. ")"
            end
        end
        return nil, "no Battle.net friend '" .. rest .. "' online in WoW (see /gn apicheck)"
    end
end

local function PrintStats()
    local s = Comm.GetStats()
    local burst, perSecond = Comm.GetRate()
    ns.Print(("comm: %d sent, %d received, %d queued, %d retried, %d dropped, %d errors, rate %d burst + %d/s")
        :format(s.sent, s.received, s.queued, s.retried, s.dropped, s.errors, burst, perSecond))
    if s.lastError then ns.Print("last problem: " .. s.lastError) end
end

function ns.CommTest(args)
    local mode, rest = (args or ""):match("^(%S*)%s*(.-)%s*$")
    mode = mode:lower()
    if mode == "stats" then PrintStats() return end

    local isBurst = mode == "burst"
    if isBurst then
        mode, rest = rest:match("^(%S*)%s*(.-)$")
        mode = mode:lower()
    end
    local dist, target, label = ResolveTarget(mode, rest)
    if not dist then
        if target then ns.Print("commtest: " .. target) end
        PrintUsage()
        return
    end
    if isBurst then SendBurst(dist, target, label) else SendTest(dist, target, label) end
end
