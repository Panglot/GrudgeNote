-- Share strings: plain, human-readable text so people can see what they import.
--
--   GrudgeNote:1;a,Fenn-Silvermoon,1763800000,Dobromir-Silvermoon;f,Mira-Silvermoon,1763801234,
--   ^ format version  ^ one entry per ";" : kind code, player, marked at (unix time), marked by
--
-- Whitespace is ignored on import, so line breaks added by chat apps don't matter.
-- Strings from before the rename (prefix "PlayerMarks", same format) still import,
-- so people can move their lists over with an export from the old addon.

local _, ns = ...
local Share = {}
ns.Share = Share

local PREFIX = "GrudgeNote"
local LEGACY_PREFIXES = { "PlayerMarks" }
local VERSION = 1

function Share.Export()
    local parts = { PREFIX .. ":" .. VERSION }
    for _, kind in ipairs(ns.KIND_ORDER) do
        local code = ns.STYLES[kind].code
        for _, key in ipairs(ns.GetSortedKeys(kind)) do
            local e = ns.GetEntry(key)
            parts[#parts + 1] = table.concat({ code, key, tostring(e.at or 0), e.by or "" }, ",")
        end
    end
    return table.concat(parts, ";")
end

-- Returns entries ({ key, kind, at, by }) and the number of unreadable items,
-- or nil + error message if the text isn't a share string at all.
function Share.Decode(text)
    text = (text or ""):gsub("%s+", "")
    if text == "" then return nil, "paste a Grudge Note string" end

    local version, body = text:match("^" .. PREFIX .. ":(%d+);?(.*)$")
    for _, legacy in ipairs(LEGACY_PREFIXES) do
        if version then break end
        version, body = text:match("^" .. legacy .. ":(%d+);?(.*)$")
    end
    if not version then return nil, "this is not a Grudge Note string" end
    if tonumber(version) > VERSION then return nil, "made by a newer Grudge Note, update the addon" end

    local entries, seen, bad = {}, {}, 0
    for item in body:gmatch("[^;]+") do
        local code, key, at, by = item:match("^(%a),([^,]+),(%d*),([^,]*)$")
        local kind = code and ns.KindFromCode(code)
        if kind and ns.IsValidKey(key) and not seen[key:lower()] then
            seen[key:lower()] = true
            entries[#entries + 1] = {
                key = key,
                kind = kind,
                at = tonumber(at) or 0,
                by = ns.IsValidKey(by) and by or nil,
            }
        else
            bad = bad + 1
        end
    end
    return entries, bad
end

-- "12 players: 2 Toxic, 6 Aggressive, 4 Friendly"
function Share.Describe(entries)
    local counts = {}
    for _, e in ipairs(entries) do counts[e.kind] = (counts[e.kind] or 0) + 1 end
    local parts = {}
    for _, kind in ipairs(ns.KIND_ORDER) do
        if counts[kind] then parts[#parts + 1] = counts[kind] .. " " .. ns.STYLES[kind].label end
    end
    return ("%d player%s%s"):format(#entries, #entries == 1 and "" or "s",
        #parts > 0 and (": " .. table.concat(parts, ", ")) or "")
end
