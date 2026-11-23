-- One-time import from PlayerMarks, this addon's name before 0.5.0.
--
-- Release zips ship a tiny "PlayerMarks" helper addon (bundled/PlayerMarks) that only
-- loads the old saved variable PlayerMarksDB. Grudge Note lists it in ## OptionalDeps,
-- so that data is already loaded when Grudge Note starts. An old full PlayerMarks
-- install works the same way. Each source is imported once per account.
--
-- To migrate from another source later, add an entry to SOURCES.

local _, ns = ...

local SOURCES = {
    { name = "PlayerMarks", getDB = function() return PlayerMarksDB end },
}

-- Old saved marks -> MergeEntries list. v1 stored ["Name-Realm"] = "kind",
-- v2 stores { kind, at, by }. Unknown kinds, bad keys and tombstones are skipped.
local function ToEntries(marks)
    local list = {}
    if type(marks) ~= "table" then return list end
    for key, entry in pairs(marks) do
        if type(entry) == "string" then entry = { kind = entry } end
        if type(entry) == "table" and entry.kind and ns.STYLES[entry.kind]
            and type(key) == "string" and ns.IsValidKey(key) then
            list[#list + 1] = {
                key = key,
                kind = entry.kind,
                at = tonumber(entry.at) or 0,
                by = type(entry.by) == "string" and ns.IsValidKey(entry.by) and entry.by or nil,
            }
        end
    end
    return list
end

-- Settings only come over into a fresh Grudge Note, never over the player's own choices
local function CopySettings(old)
    if type(old.settings) == "table" then
        for key, default in pairs(ns.DEFAULTS.settings) do
            local value = old.settings[key]
            if value ~= nil and type(value) == type(default) then ns.db.settings[key] = value end
        end
    end
    if type(old.minimap) == "table" and type(old.minimap.angle) == "number" then
        ns.db.minimap.angle = old.minimap.angle
    end
    ns.Fire("SETTINGS_CHANGED")
end

local function Import(source)
    local old = source.getDB()
    if type(old) ~= "table" then return end

    local done = ns.db.migrations
    if type(done) ~= "table" then done = {}; ns.db.migrations = done end
    if done[source.name] then return end

    local fresh = next(ns.db.marks) == nil
    local stats = ns.MergeEntries(ToEntries(old.marks))
    if fresh then CopySettings(old) end
    done[source.name] = time()

    ns.Print(("imported your %s lists: %d new, %d updated, %d unchanged."):format(
        source.name, stats.added, stats.updated, stats.same + stats.older))
    ns.Print(("You can now delete the %s folder from Interface\AddOns."):format(source.name))
end

ns.On("READY", function()
    for _, source in ipairs(SOURCES) do Import(source) end
end)
