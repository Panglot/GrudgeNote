-- Comm: sends and receives addon messages. Transport only, knows nothing about marks.
--
--   ns.Comm.Send(dist, target, tag, body) -> true, or false + reason
--     dist:   "GUILD", "WHISPER" (target = "Name-Realm") or "BNET" (target = Battle.net game account id)
--     tag:    which feature the message belongs to ("T" = commtest, later "S1" = sync). No "~".
--   ns.Comm.Register(tag, handler)   handler(body, sender, dist)
--     sender: "Name-Realm" for GUILD / WHISPER, the game account id for BNET
--
-- Payloads longer than one addon message are split into chunks ("<id>~<part>/<total>~<data>")
-- and rebuilt on receipt. A send queue stays under the server's rate limit, and sends the
-- game refuses (throttled, blocked in an instance...) are retried a few times.

local _, ns = ...
local Comm = {}
ns.Comm = Comm

local PREFIX             = "GrudgeNote" -- max 16 characters
local MAX_LEN            = 255          -- bytes per addon message
local MAX_PARTS          = 999          -- header reserves 3 digits for part numbers
local RETRY_DELAY        = 2            -- seconds to wait after the game refused a send
local MAX_TRIES          = 5
local REASSEMBLY_TIMEOUT = 30           -- seconds to wait for the missing chunks of a message
local MAX_PARTIAL        = 50           -- unfinished incoming messages kept at once

-- Token bucket: up to `burst` messages at once, then `perSecond` sustained.
-- In-game tests (0.6.0-beta1): 30 unthrottled messages to another player all arrived,
-- so this leaves plenty of headroom.
local rate = { burst = 10, perSecond = 2 }

local issecret = ns.issecret
local SendAddon = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
local RegisterPrefix = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix

local stats = { sent = 0, retried = 0, dropped = 0, errors = 0, received = 0, lastError = nil }

---------------------------------------------------------------------------
-- Capabilities (also printed by /gn apicheck)
---------------------------------------------------------------------------
Comm.prefixRegistered = false
Comm.bnetReceive = false -- BN_CHAT_MSG_ADDON exists on this client

function Comm.CanSend(dist)
    if dist == "BNET" then return BNSendGameData ~= nil end
    if not SendAddon or not Comm.prefixRegistered then return false end
    if dist == "GUILD" then return IsInGuild() end
    return dist == "WHISPER"
end

function Comm.GetStats()
    local s = {}
    for k, v in pairs(stats) do s[k] = v end
    s.queued = Comm.QueueLength()
    return s
end

function Comm.GetRate() return rate.burst, rate.perSecond end

-- For measuring limits (/gn commtest burst). Normal code never changes the rate.
function Comm.SetRate(burst, perSecond)
    rate.burst, rate.perSecond = burst, perSecond
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local queue = {} -- { dist, target, text, group, tries }
local tokens, lastRefill, waitUntil = rate.burst, GetTime(), 0
local nextId = math.random(0, 0xffff)

local function NewId()
    nextId = (nextId + 1) % 0x10000
    return ("%x"):format(nextId)
end

-- Cuts `payload` into pieces of at most `room` bytes without splitting a UTF-8 character
-- (an accented name cut in half could be rejected by the server).
local function Split(payload, room)
    local chunks, pos, len = {}, 1, #payload
    while pos <= len do
        local stop = math.min(pos + room - 1, len)
        while stop < len and stop > pos do
            local b = payload:byte(stop + 1)
            if b < 0x80 or b >= 0xC0 then break end -- next byte starts a character: cut here
            stop = stop - 1
        end
        chunks[#chunks + 1] = payload:sub(pos, stop)
        pos = stop + 1
    end
    if #chunks == 0 then chunks[1] = "" end
    return chunks
end

-- true = sent, false + reason = the game refused it (worth retrying)
local function RawSend(m)
    if m.dist == "BNET" then
        BNSendGameData(m.target, PREFIX, m.text)
        return true
    end
    local result = SendAddon(PREFIX, m.text, m.dist, m.target)
    -- Old clients return nothing or a boolean, newer ones Enum.SendAddonMessageResult (0 = success)
    if result == nil or result == true or result == 0 then return true end
    return false, tostring(result)
end

local function DropGroup(group)
    for i = #queue, 1, -1 do
        if queue[i].group == group then table.remove(queue, i) end
    end
end

local pump = CreateFrame("Frame")
pump:Hide()
pump:SetScript("OnUpdate", function(self)
    local now = GetTime()
    tokens = math.min(rate.burst, tokens + (now - lastRefill) * rate.perSecond)
    lastRefill = now
    while queue[1] and tokens >= 1 and now >= waitUntil do
        local m = queue[1]
        local ok, sent, why = pcall(RawSend, m)
        if not ok then
            -- Lua error (bad target, message too long...): retrying won't help
            stats.errors, stats.lastError = stats.errors + 1, tostring(sent)
            DropGroup(m.group)
        elseif sent then
            table.remove(queue, 1)
            tokens = tokens - 1
            stats.sent = stats.sent + 1
        else
            m.tries = m.tries + 1
            stats.lastError = "refused: " .. why
            if m.tries >= MAX_TRIES then
                stats.dropped = stats.dropped + 1
                DropGroup(m.group) -- the other chunks are useless without this one
            else
                stats.retried = stats.retried + 1
                waitUntil = now + RETRY_DELAY
            end
        end
    end
    if not queue[1] then self:Hide() end
end)

function Comm.Send(dist, target, tag, body)
    if not Comm.CanSend(dist) then return false, "can't send on " .. tostring(dist) end
    if (dist == "WHISPER" or dist == "BNET") and not target then return false, "no target" end
    local id = NewId()
    local header = #id + 3 + 2 * #tostring(MAX_PARTS) -- "<id>~<part>/<total>~"
    local chunks = Split(tag .. "~" .. (body or ""), MAX_LEN - header)
    if #chunks > MAX_PARTS then return false, "message too long" end
    local group = {}
    for i, data in ipairs(chunks) do
        queue[#queue + 1] = {
            dist = dist, target = target, group = group, tries = 0,
            text = ("%s~%d/%d~%s"):format(id, i, #chunks, data),
        }
    end
    pump:Show()
    return true, #chunks
end

function Comm.QueueLength() return #queue end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local handlers = {}
local partial, partialCount = {}, 0 -- "<sender>\1<id>" -> { parts, got, total, started }

function Comm.Register(tag, handler)
    handlers[tag] = handler
end

local function Deliver(payload, sender, dist)
    stats.received = stats.received + 1
    local tag, body = payload:match("^([^~]+)~(.*)$")
    local handler = tag and handlers[tag]
    if handler then handler(body, sender, dist) end
end

local function SweepPartial(now)
    for key, p in pairs(partial) do
        if now - p.started > REASSEMBLY_TIMEOUT then
            partial[key] = nil
            partialCount = partialCount - 1
        end
    end
end

local function OnChunk(text, sender, dist)
    local id, part, total, data = text:match("^(%x+)~(%d+)/(%d+)~(.*)$")
    if not id then return end
    part, total = tonumber(part), tonumber(total)
    if part < 1 or part > total or total > MAX_PARTS then return end
    if total == 1 then Deliver(data, sender, dist) return end

    local now = GetTime()
    SweepPartial(now)
    local key = tostring(sender) .. "\1" .. id
    local p = partial[key]
    if not p then
        if partialCount >= MAX_PARTIAL then return end
        p = { parts = {}, got = 0, total = total, started = now }
        partial[key] = p
        partialCount = partialCount + 1
    end
    if p.total ~= total then return end
    if not p.parts[part] then
        p.parts[part] = data
        p.got = p.got + 1
    end
    if p.got == total then
        partial[key] = nil
        partialCount = partialCount - 1
        Deliver(table.concat(p.parts), sender, dist)
    end
end

ns.OnGameEvent("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if issecret(prefix) or issecret(text) or issecret(sender) or issecret(channel) then return end
    if prefix ~= PREFIX or not sender then return end
    local key = ns.KeyFromFullName(sender) -- WoW Forever reports "First Second"
    if not key then return end
    -- Our own guild messages come back to us. Whispers to ourselves are kept (commtest).
    if channel ~= "WHISPER" and key == ns.PlayerKey() then return end
    OnChunk(text, key, channel)
end)

Comm.bnetReceive = ns.OnGameEvent("BN_CHAT_MSG_ADDON", function(prefix, text, _, senderID)
    if issecret(prefix) or issecret(text) or issecret(senderID) then return end
    if prefix ~= PREFIX or not senderID then return end
    OnChunk(text, senderID, "BNET")
end)

if RegisterPrefix then
    local ok, result = pcall(RegisterPrefix, PREFIX)
    -- Old clients return a boolean, newer ones Enum.RegisterAddonMessagePrefixResult
    -- (0 = success, 1 = already registered)
    Comm.prefixRegistered = ok and (result == nil or result == true or result == 0 or result == 1)
    Comm.prefixResult = ok and tostring(result) or ("error: " .. tostring(result))
end
