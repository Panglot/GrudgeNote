-- Guild channel for Sync.lua: hellos and live changes go to the guild channel, replies by
-- whisper. Only guildmates are accepted, and copies are dropped when their owner left.
-- Relaying: copies that came through the guild are passed on to guildmates, and only
-- copies of guildmates are taken.

local _, ns = ...
local Sync = ns.Sync

local LEAVE_CONFIRM = 10 -- seconds "not in a guild" must last before copies are dropped
local ROSTER_GRACE  = 30 -- seconds after login the channel works even without a roster

local Guild = {
    name              = "guild",
    tag               = "S1", -- same as 0.6.0, so older versions still sync
    setting           = "syncGuild",
    answerByBroadcast = true,
    unavailableNote   = "you're not in a guild",
}

---------------------------------------------------------------------------
-- Roster: whispers are only accepted from guildmates
---------------------------------------------------------------------------
local roster, rosterLoaded, rosterComplete, inGuild = {}, false, false, false
local rosterGrace = false -- ROSTER_GRACE has passed since login

function Guild.IsMember(key)
    return key ~= nil and roster[key:lower()] == true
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
    Sync.ChannelReady(Guild)
end

local function RequestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster()
    elseif GuildRoster then GuildRoster() end
end

-- Guildmates who left: only judged on a roster that lists every member, since the game
-- can hand out a partial roster while it loads (anyone missing would look gone).
local function DropLeftGuildmates()
    if not ns.GetSetting(Guild.setting) or not rosterComplete or not IsInGuild() then return end
    Sync.Drop(Guild, function(copy) return Guild.IsMember(copy.name) end, "not in your guild anymore")
end

---------------------------------------------------------------------------
-- Channel interface (Sync.lua)
---------------------------------------------------------------------------
function Guild.Available() return IsInGuild() end

function Guild.Resolve(sender, dist)
    if dist == "GUILD" then return sender end
    if dist == "WHISPER" and Guild.IsMember(sender) then return sender end
end

function Guild.Broadcast(body) Sync.Send(Guild, "GUILD", nil, body) end

function Guild.Reply(sender, _, body) Sync.Send(Guild, "WHISPER", sender, body) end

function Guild.OnEnabled() RequestRoster() end

-- Whispered answers are only accepted from guildmates, so wait for the roster. If it never
-- arrives, work without it after ROSTER_GRACE (guild channel messages still get through).
function Guild.IsReady() return rosterLoaded or rosterGrace end

-- Relaying (Sync.lua): everyone in the guild may have the guild's copies, so one broadcast
function Guild.SendToEach(bodyFor)
    local body = bodyFor(nil)
    if body then Guild.Broadcast(body) end
end

function Guild.CanRelay(copy) return copy.via.guild == true end

function Guild.AcceptRelay(ownerName) return Guild.IsMember(ownerName) or nil end

function Guild.Status()
    return ("in a guild: %s, roster: %s"):format(IsInGuild() and "yes" or "no",
        not rosterLoaded and "not loaded" or rosterComplete and "complete" or "partial")
end

Sync.RegisterChannel(Guild)
Sync.Guild = Guild

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local started = false
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    if started or not ns.db then return end
    started = true
    inGuild = IsInGuild()
    RequestRoster()
    C_Timer.After(ROSTER_GRACE, function()
        rosterGrace = true
        Sync.ChannelReady(Guild)
    end)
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
        C_Timer.After(Sync.LOGIN_DELAY, function() Sync.HelloWhenReady(Guild) end)
    elseif not now and inGuild then
        C_Timer.After(LEAVE_CONFIRM, function()
            if IsInGuild() then return end
            rosterLoaded, rosterComplete = false, false
            wipe(roster)
            Sync.Drop(Guild, nil, "you left the guild")
        end)
    end
    inGuild = now
end)
