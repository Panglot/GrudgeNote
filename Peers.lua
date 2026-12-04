-- Peers: copies of other players' lists (docs/dev-notes.md).
--
-- Each copy belongs to one owner (a random id per install, so alts count once) and only
-- that owner changes it. Copies are replaced or patched, never merged with each other,
-- and never touch the personal list.
--
-- Saved as GrudgeNoteDB.peers[owner] = {
--   name  = "First-Second",   -- the owner's character that last sent this list (shown in the UI);
--                               for a relayed copy the owner's name the relaying player had
--   rev   = 17,               -- the owner's list revision this copy matches
--   btag  = "Name#1234",      -- Battle.net friends only: who to look for when pruning
--   via   = { guild = true }, -- channels we got it through ("guild", "friends"); none left = copy deleted
--   seen  = <server time>,
--   relayed = true,           -- last update came from another player, not the owner (Sync.lua)
--   tagHash = "0a1b...",      -- hash of the owner's BattleTag, from their hello (relaying)
--   marks = { [lower key] = { key = "First-Second", kind = "toxic" } },
-- }
--
-- The player can exclude owners (GrudgeNoteDB.excluded[owner] = true): their copy keeps
-- syncing and is still passed on, but its marks don't count in shared marks.
--
-- Fires "PEERS_CHANGED" whenever shared marks may have changed.

local _, ns = ...
local Peers = {}
ns.Peers = Peers

local MAX_MARKS = 5000 -- per copy: protects saved data from a broken or hostile sender
local Now = GetServerTime or time

-- lower key -> { key, kind, votes = { [kind] = { names } } }; rebuilt on demand
local shared

local function All() return ns.db.peers end

local function Changed()
    shared = nil
    ns.Fire("PEERS_CHANGED")
end

function Peers.IsValidOwner(owner)
    return type(owner) == "string" and owner:match("^%x%x%x%x%x%x%x%x$") ~= nil
end

function Peers.Get(owner) return All()[owner] end

-- for owner, copy in Peers.Each() do ... end
function Peers.Each() return pairs(All()) end

function Peers.Count()
    local n = 0
    for _ in pairs(All()) do n = n + 1 end
    return n
end

-- The copy's marks as entries { key, kind }, for passing the whole copy on
function Peers.Entries(copy)
    local list = {}
    for _, m in pairs(copy.marks) do list[#list + 1] = { key = m.key, kind = m.kind } end
    return list
end

function Peers.CountMarks(copy)
    local n = 0
    for _ in pairs(copy.marks) do n = n + 1 end
    return n
end

-- -> { [kind] = count } of the copy's marks
function Peers.CountByKind(copy)
    local counts = {}
    for _, m in pairs(copy.marks) do counts[m.kind] = (counts[m.kind] or 0) + 1 end
    return counts
end

---------------------------------------------------------------------------
-- Excluded owners: the player hides someone's list from their shared marks
---------------------------------------------------------------------------
function Peers.IsExcluded(owner) return ns.db.excluded[owner] == true end

function Peers.SetExcluded(owner, on)
    if not Peers.IsValidOwner(owner) or Peers.IsExcluded(owner) == (on and true or false) then return end
    ns.db.excluded[owner] = on and true or nil
    Changed()
end

-- Includes every owner with a copy again (excluded owners without a copy stay excluded)
function Peers.IncludeAll()
    local changed = false
    for owner in pairs(All()) do
        if Peers.IsExcluded(owner) then
            ns.db.excluded[owner] = nil
            changed = true
        end
    end
    if changed then Changed() end
end

function Peers.CountExcluded()
    local n = 0
    for owner in pairs(All()) do
        if Peers.IsExcluded(owner) then n = n + 1 end
    end
    return n
end

-- Applies a list or changes from `owner`, received from character `name` on `channel`.
--   entries: { { key, kind } } (kind nil = removed)
--   full:    the entries are the whole list, replace the copy
--   since:   (not full) the revision the changes start from
--   btag:    optional BattleTag of the owner (Battle.net friends)
--   relayed: the list came from another player passing it on, not from the owner
-- Returns false when the changes don't connect to our copy: the caller should ask again.
function Peers.Apply(owner, name, channel, rev, since, full, entries, btag, relayed)
    local copy = All()[owner]
    if not full then
        if not copy or copy.rev < since then return false end
        if copy.rev >= rev then return true end -- nothing new
    end
    if not copy then
        copy = { marks = {}, via = {} }
        All()[owner] = copy
    end
    -- `at` is when we first got this mark from this owner (lists sort newest first);
    -- an unchanged mark keeps its time, also across a full replace.
    local old = copy.marks
    if full then copy.marks = {} end
    local now = Now()
    for _, e in ipairs(entries) do
        local lower = e.key:lower()
        local prev = old[lower]
        copy.marks[lower] = e.kind and {
            key = e.key, kind = e.kind,
            at = (prev and prev.kind == e.kind and prev.at) or now,
        } or nil
    end
    copy.rev, copy.name, copy.seen = rev, name, now
    copy.relayed = relayed or nil
    if btag then copy.btag = btag end
    copy.via[channel] = true
    if Peers.CountMarks(copy) > MAX_MARKS then All()[owner] = nil end
    Changed()
    return true
end

-- Clears `channel` from every copy for which keep(copy) is false. Copies with no channel
-- left are deleted. keep = nil drops the channel from all copies.
-- Returns the deleted copies.
function Peers.Prune(channel, keep)
    local changed, deleted = false, {}
    for owner, copy in pairs(All()) do
        if copy.via[channel] and not (keep and keep(copy)) then
            copy.via[channel] = nil
            if not next(copy.via) then
                All()[owner] = nil
                deleted[#deleted + 1] = copy
            end
            changed = true
        end
    end
    if changed then Changed() end
    return deleted
end

---------------------------------------------------------------------------
-- Shared marks: all copies combined by weighted vote
---------------------------------------------------------------------------

-- votes: { [kind] = { names } } -> winning kind. Each vote counts its kind's voteWeight
-- (ns.STYLES); the highest total wins and a tie goes to the better kind.
function Peers.Vote(votes)
    local best, bestTotal
    for _, kind in ipairs(ns.KIND_ORDER) do -- worst first, so ">=" lets the better kind win ties
        local names = votes[kind]
        if names then
            local total = #names * (ns.STYLES[kind].voteWeight or 1)
            if not bestTotal or total >= bestTotal then best, bestTotal = kind, total end
        end
    end
    return best
end

-- Adds one copy's marks to `shared` as votes
local function AddVotes(copy)
    for lower, m in pairs(copy.marks) do
        if ns.STYLES[m.kind] then
            local s = shared[lower]
            if not s then
                s = { key = m.key, votes = {}, times = {} }
                shared[lower] = s
            end
            s.votes[m.kind] = s.votes[m.kind] or {}
            table.insert(s.votes[m.kind], copy.name or "?")
            s.times[m.kind] = math.max(s.times[m.kind] or 0, m.at or 0)
        end
    end
end

local function Rebuild()
    shared = {}
    for owner, copy in pairs(All()) do
        if not Peers.IsExcluded(owner) then AddVotes(copy) end
    end
    for _, s in pairs(shared) do
        s.kind = Peers.Vote(s.votes)
        s.at = s.times[s.kind] -- latest vote for the winning kind
        s.times = nil
    end
end

-- -> { key, kind, votes } or nil
function Peers.GetShared(key)
    if not key then return end
    if not shared then Rebuild() end
    return shared[key:lower()]
end

-- Shared marks whose vote result is `kind`, newest first
function Peers.GetSortedShared(kind)
    if not shared then Rebuild() end
    local list = {}
    for _, s in pairs(shared) do
        if s.kind == kind then list[#list + 1] = s end
    end
    table.sort(list, function(a, b) return ns.NewestFirst(a.at, a.key, b.at, b.key) end)
    return list
end
