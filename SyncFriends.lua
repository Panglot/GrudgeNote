-- Friends channel for Sync.lua: in-game friends (addon whisper) and Battle.net friends
-- playing WoW Forever (BNSendGameData). docs/dev-notes.md.
--
-- Rules:
--   - Mutual only: a message is accepted only from someone on our own friends list, so a
--     one-sided friendship never syncs (they ignore us, or we ignore them).
--   - Same faction only, for both kinds of friends. A friend whose faction can't be read
--     is treated like the other faction.
--   - No duplicates: a guildmate who syncs with the guild (we heard from them there lately)
--     gets everything on the guild channel; a friend on both lists gets Battle.net only.
--     A guildmate with guild sync off still syncs here.
--   - Only online friends get messages. Whispering a character who just went offline makes
--     the game print "No player named ... is currently playing": that line is hidden for
--     names we whispered moments ago.
--   - Battle.net ids change every session, so copies remember the BattleTag (Peers.Apply)
--     to tell later whether their owner is still a friend.
--   - Relaying: copies that came through friends are passed on to friends, never to the
--     guild. A guildmate who syncs with the guild only gets the ones that didn't also come
--     through the guild (the guild passes those on). A relayed copy is only taken if its
--     owner is on our own friends list: by name for character friends, by a hash of the
--     BattleTag for Battle.net friends (offline friends have no character to match, and the
--     plain BattleTag is never sent). Someone who removed us but whom we still list gets
--     through: we can only check our own list.

local _, ns = ...
local Sync = ns.Sync

local Friends = {
    name       = "friends",
    tag        = "F1",
    setting    = "syncFriends",
    relayYieldsTo = "guild", -- copies that came through the guild are relayed there, not here
    -- after the guild's hello answers (1 to 10 s) arrived, so guildmates who sync there are
    -- known and don't get a second hello here
    loginDelay = Sync.LOGIN_DELAY + 15,
}

local WHISPER_ERROR_WINDOW = 15 -- seconds an offline error is hidden after our whisper (queue delay)
local NO_TAG = "?"              -- copy.btag of a Battle.net friend without a BattleTag

---------------------------------------------------------------------------
-- Faction of a character friend, from their GUID
---------------------------------------------------------------------------
local raceFaction -- race file name ("Orc") -> "Horde" / "Alliance", false = depends (Pandaren)

local function FactionOfRaceFile(file)
    if not raceFaction then
        raceFaction = {}
        if C_CreatureInfo and C_CreatureInfo.GetRaceInfo and C_CreatureInfo.GetFactionInfo then
            for id = 1, 100 do
                local race, faction = C_CreatureInfo.GetRaceInfo(id), C_CreatureInfo.GetFactionInfo(id)
                local tag = faction and faction.groupTag
                if race and race.clientFileString and tag then
                    local known = raceFaction[race.clientFileString]
                    if known == nil then
                        raceFaction[race.clientFileString] = tag
                    elseif known ~= tag then
                        raceFaction[race.clientFileString] = false
                    end
                end
            end
        end
    end
    return raceFaction[file] or nil
end

-- -> "Horde" / "Alliance", or nil when the game doesn't tell
local function FactionOfGUID(guid)
    if not guid or ns.issecret(guid) then return end
    if C_PlayerInfo and C_PlayerInfo.GetRace and PlayerLocation and C_CreatureInfo then
        local ok, raceID = pcall(C_PlayerInfo.GetRace, PlayerLocation:CreateFromGUID(guid))
        local faction = ok and raceID and C_CreatureInfo.GetFactionInfo(raceID)
        if faction and faction.groupTag then return faction.groupTag end
    end
    local _, _, _, raceFile = GetPlayerInfoByGUID(guid)
    if raceFile and not ns.issecret(raceFile) then return FactionOfRaceFile(raceFile) end
end

local function PlayerFaction() return (UnitFactionGroup("player")) end

---------------------------------------------------------------------------
-- Friend lists, rebuilt on demand after any friend event
---------------------------------------------------------------------------
-- The game doesn't always send FRIENDLIST_UPDATE (seen in game with no character friends),
-- so FRIENDLIST_GRACE seconds after login the list counts as loaded anyway.
local FRIENDLIST_GRACE = 30
local friendListSeen  = false -- FRIENDLIST_UPDATE arrived at least once this session
local friendListGrace = false -- FRIENDLIST_GRACE has passed since login
local lists                   -- nil = rebuild

local function BNetKey(g)
    if not g.characterName or g.characterName == "" then return end
    if g.realmName and g.realmName ~= "" then return ns.MakeKey(g.characterName, g.realmName) end
    return ns.KeyFromFullName(g.characterName) -- WoW Forever: "First Second", no realm
end

-- l.charsWhy / l.tagsWhy: why that list isn't loaded yet (nil = loaded), shown by /gn sync.
-- l.charsSafe: the character list can be trusted for pruning. An empty list that the game
-- never confirmed is not: it may just not have arrived.
local function ReadCharacterFriends(l)
    local n = C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetNumFriends()
    if not n or ns.issecret(n) then l.charsWhy = "no friend list API" return end
    if not (friendListSeen or friendListGrace) then l.charsWhy = "waiting for the friend list" end
    l.charsSafe = friendListSeen or (friendListGrace and n > 0)
    local faction = PlayerFaction()
    for i = 1, n do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        local key = info and ns.KeyFromFullName(info.name)
        if key then
            local lower = key:lower()
            l.chars[lower] = key
            if info.connected then
                if faction and FactionOfGUID(info.guid) == faction then
                    l.online[lower] = key
                else
                    l.otherFaction = l.otherFaction + 1
                end
            end
        else
            l.charsWhy = l.charsWhy or ("friend " .. i .. " has no name yet")
            l.charsSafe = false
        end
    end
end

local function ReadBNetFriends(l)
    if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendAccountInfo) then
        l.tagsWhy = "no Battle.net API"
        return
    end
    if BNConnected and not BNConnected() then l.tagsWhy = "Battle.net not connected" return end
    local wow, faction = BNET_CLIENT_WOW or "WoW", PlayerFaction()
    for i = 1, (BNGetNumFriends()) or 0 do
        local info = C_BattleNet.GetFriendAccountInfo(i)
        if not info then
            l.tagsWhy = l.tagsWhy or ("Battle.net friend " .. i .. " not loaded yet")
        else
            -- Some friends have no BattleTag at all (seen in game): they still sync, but
            -- their copies can't be matched later, so pruning leaves them alone.
            local tag = info.battleTag
            if not tag or tag == "" or ns.issecret(tag) then tag = NO_TAG end
            l.tags[tag] = true
            if tag ~= NO_TAG then l.tagByHash[Friends.TagHash(tag)] = tag end
            local g = info.gameAccountInfo
            local key = g and g.isOnline and g.clientProgram == wow and g.gameAccountID
                and (g.wowProjectID == nil or g.wowProjectID == WOW_PROJECT_ID) and BNetKey(g)
            if key then
                if faction and g.factionName == faction then
                    local f = { key = key, tag = tag, id = g.gameAccountID }
                    l.byGame[g.gameAccountID] = f
                    l.bnChars[key:lower()] = f
                else
                    l.otherFaction = l.otherFaction + 1
                end
            end
        end
    end
end

local function Lists()
    if lists then return lists end
    local l = {
        chars   = {}, -- lower key -> key: every character friend
        online  = {}, -- lower key -> key: character friends online now, same faction
        tags    = {}, -- BattleTag -> true: every Battle.net friend
        byGame  = {}, -- game account id -> { key, tag, id }: Battle.net friends in WoW Forever, same faction
        bnChars = {}, -- lower key -> same entry, by their current character
        tagByHash = {}, -- Friends.TagHash(BattleTag) -> BattleTag, for relayed copies
        otherFaction = 0, -- online friends skipped for their faction (or an unknown one)
    }
    ReadCharacterFriends(l)
    local ok, err = pcall(ReadBNetFriends, l)
    if not ok then l.tagsWhy = "Battle.net error: " .. tostring(err) end
    lists = l
    return l
end

local function Complete(l) return l.charsWhy == nil and l.tagsWhy == nil end

-- Already reached on the guild: a guildmate who synced with us there lately
local function OnGuild(key)
    local guild = Sync.Guild
    return guild ~= nil and Sync.IsEnabled(guild) and guild.IsMember(key) and Sync.Heard(guild, key)
end

---------------------------------------------------------------------------
-- Hiding "No player named ... is currently playing" for our own addon whispers
---------------------------------------------------------------------------
local recentWhispers = {} -- lower key -> GetTime()

local function Whisper(key, body)
    recentWhispers[key:lower()] = GetTime()
    Sync.Send(Friends, "WHISPER", key, body)
end

local notFoundPattern
if type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" then
    notFoundPattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0")
        :gsub("%%%%s", "(.+)") .. "$"
end

if notFoundPattern and ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        if type(msg) ~= "string" or ns.issecret(msg) then return false end
        local name = msg:match(notFoundPattern)
        local key = name and ns.KeyFromFullName(name)
        local at = key and recentWhispers[key:lower()]
        return at ~= nil and GetTime() - at < WHISPER_ERROR_WINDOW
    end)
end

---------------------------------------------------------------------------
-- Channel interface (Sync.lua)
---------------------------------------------------------------------------
function Friends.Available() return true end

-- -> character key and BattleTag (nil for character friends). Only friends we'd also
-- send to: online, same faction.
function Friends.Resolve(sender, dist)
    local l = Lists()
    if dist == "BNET" then
        local f = l.byGame[sender]
        if f then return f.key, f.tag end
    elseif dist == "WHISPER" and sender then
        local lower = sender:lower()
        local f = l.bnChars[lower]
        if f then return f.key, f.tag end
        return l.online[lower]
    end
end

function Friends.Broadcast(body)
    local l = Lists()
    for id, f in pairs(l.byGame) do
        if not OnGuild(f.key) then Sync.Send(Friends, "BNET", id, body) end
    end
    for lower, key in pairs(l.online) do
        if not l.bnChars[lower] and not OnGuild(key) then Whisper(key, body) end
    end
end

function Friends.Reply(sender, dist, body)
    if dist == "BNET" then Sync.Send(Friends, "BNET", sender, body) else Whisper(sender, body) end
end

local function RequestFriends()
    if C_FriendList and C_FriendList.ShowFriends then C_FriendList.ShowFriends() end
end

function Friends.OnEnabled() RequestFriends() end

---------------------------------------------------------------------------
-- Relaying (Sync.lua)
---------------------------------------------------------------------------
-- Two 32-bit string hashes, 16 hex digits. Lets a friend recognise one of their Battle.net
-- friends without the BattleTag itself being sent. Not cryptographic: a determined guesser
-- could still test likely tags against it.
local TWO32 = 4294967296
local function Hex32(n) return ("%04x%04x"):format(math.floor(n / 65536), n % 65536) end

function Friends.TagHash(btag)
    if not btag or btag == NO_TAG then return end
    local s = "GrudgeNote:" .. btag
    local a, b = 5381, 7
    for i = 1, #s do
        local c = s:byte(i)
        a = (a * 33 + c) % TWO32
        b = (b * 65599 + c) % TWO32
    end
    return Hex32(a) .. Hex32(b)
end

function Friends.OwnTagHash()
    if not BNGetInfo then return end
    local ok, _, btag = pcall(BNGetInfo)
    if ok and type(btag) == "string" and btag ~= "" and not ns.issecret(btag) then
        return Friends.TagHash(btag)
    end
end

-- Unlike Broadcast, this reaches guildmates too: they get the copies the guild doesn't relay
function Friends.SendToEach(bodyFor)
    local l = Lists()
    for id, f in pairs(l.byGame) do
        local body = bodyFor(f.key)
        if body then Sync.Send(Friends, "BNET", id, body) end
    end
    for lower, key in pairs(l.online) do
        if not l.bnChars[lower] then
            local body = bodyFor(key)
            if body then Whisper(key, body) end
        end
    end
end

function Friends.CanRelay(copy, toKey)
    if not copy.via.friends then return false end
    return not (toKey and copy.via.guild and OnGuild(toKey))
end

function Friends.AcceptRelay(ownerName, hash)
    local l = Lists()
    local tag = hash ~= "" and l.tagByHash[hash]
    if tag then return true, tag end
    if l.chars[ownerName:lower()] then return true end
end

function Friends.Status()
    local l = Lists()
    local chars, bnet = 0, 0
    for lower in pairs(l.online) do if not l.bnChars[lower] then chars = chars + 1 end end
    for _ in pairs(l.byGame) do bnet = bnet + 1 end
    local line = ("online: %d in game, %d on Battle.net"):format(chars, bnet)
    if l.otherFaction > 0 then line = line .. (", %d skipped (other faction)"):format(l.otherFaction) end
    if Complete(l) then return line .. ", lists: complete" end
    return line .. ", lists: loading (" .. (l.charsWhy or l.tagsWhy)
        .. (l.charsWhy and l.tagsWhy and ("; " .. l.tagsWhy) or "") .. ")"
end

Sync.RegisterChannel(Friends)
Sync.Friends = Friends

---------------------------------------------------------------------------
-- Pruning: copies whose owner is no longer a friend. Each copy is judged only by a list
-- that loaded completely (both load late, and anyone missing would look gone):
-- Battle.net copies (with a BattleTag) by the Battle.net list, the rest by the character list.
---------------------------------------------------------------------------
local function KeepCopy(l, copy)
    local onChars = copy.name ~= nil and l.chars[copy.name:lower()] ~= nil
    if copy.btag == NO_TAG then return true end -- can't tell who it was
    if copy.btag then
        return l.tagsWhy ~= nil or l.tags[copy.btag] == true or (l.charsSafe and onChars)
    end
    return not l.charsSafe or onChars
end

local function DropGoneFriends()
    if not ns.db or not ns.GetSetting(Friends.setting) then return end
    local l = Lists()
    Sync.Drop(Friends, function(copy) return KeepCopy(l, copy) end, "not on your friends list anymore")
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function Invalidate() lists = nil end

ns.OnGameEvent("FRIENDLIST_UPDATE", function()
    friendListSeen = true
    Invalidate()
    DropGoneFriends()
end)

for _, event in ipairs({ "BN_FRIEND_LIST_SIZE_CHANGED", "BN_CONNECTED" }) do
    ns.OnGameEvent(event, function()
        Invalidate()
        DropGoneFriends()
    end)
end

for _, event in ipairs({ "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE",
        "BN_FRIEND_ACCOUNT_OFFLINE", "BN_DISCONNECTED" }) do
    ns.OnGameEvent(event, Invalidate)
end

local started = false
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    if started or not ns.db then return end
    started = true
    RequestFriends()
    C_Timer.After(FRIENDLIST_GRACE, function()
        friendListGrace = true
        Invalidate()
        DropGoneFriends()
    end)
end)

-- For /gn apicheck: what the faction check sees for each online character friend
function Friends.DescribeFactions()
    local out = {}
    local n = C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetNumFriends() or 0
    for i = 1, n do
        local info = C_FriendList.GetFriendInfoByIndex(i)
        if info and info.connected then
            local guid, raceFile = info.guid, nil
            if guid then raceFile = select(4, GetPlayerInfoByGUID(guid)) end
            out[#out + 1] = ("%s: guid %s, race %s, faction %s"):format(tostring(info.name),
                guid and "yes" or "no", tostring(raceFile), tostring(FactionOfGUID(guid)))
        end
    end
    return out
end
