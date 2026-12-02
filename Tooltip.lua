-- Adds a line to the player tooltip for marked players. Setting "tooltipMode":
--   who  (default)  "[icon] Toxic"   or for a shared mark   "[icon] Shared Aggressive (Niko +2)"
--   kind            the same without who marked it
--   full            your mark plus one line per shared kind, with every name
--   off             nothing
-- Your own mark wins over shared ones, except in "full", which shows everything.

local _, ns = ...

local ICON = "|T%s:14:14|t "

local function FirstName(key) return (ns.SplitKey(key)) end

local function FirstNames(keys)
    local names = {}
    for i, key in ipairs(keys) do names[i] = FirstName(key) end
    return table.concat(names, ", ")
end

-- "Niko" or "Niko +2"
local function Who(keys)
    local first = FirstName(keys[1])
    return #keys > 1 and ("%s +%d"):format(first, #keys - 1) or first
end

local function AddLine(tooltip, style, text)
    tooltip:AddLine((style.icon and ICON:format(style.icon) or "") .. text,
        style.text[1], style.text[2], style.text[3])
end

local function AddMarkLines(tooltip, key)
    local mode = ns.GetSetting("tooltipMode")
    if mode == "off" then return end
    local own = ns.GetMark(key)
    local shared = ns.GetSetting("showShared") and ns.Peers.GetShared(key) or nil

    if mode == "full" then
        if own then AddLine(tooltip, ns.GetStyle(own), ns.STYLES[own].label .. " (you)") end
        if shared then
            for _, kind in ipairs(ns.KIND_ORDER) do
                local keys = shared.votes[kind]
                if keys then
                    AddLine(tooltip, ns.GetStyle(kind, true),
                        "Shared " .. ns.STYLES[kind].label .. ": " .. FirstNames(keys))
                end
            end
        end
    elseif own then
        AddLine(tooltip, ns.GetStyle(own), ns.STYLES[own].label)
    elseif shared then
        local text = "Shared " .. ns.STYLES[shared.kind].label
        if mode == "who" then text = text .. " (" .. Who(shared.votes[shared.kind]) .. ")" end
        AddLine(tooltip, ns.GetStyle(shared.kind, true), text)
    end
end

ns.AddMarkTooltipLines = AddMarkLines -- also used by the nearby list rows

local function OnUnitTooltip(tooltip)
    if not ns.db or not tooltip or not tooltip.GetUnit then return end
    local _, unit = tooltip:GetUnit()
    if unit == nil or ns.issecret(unit) then return end
    local key = ns.KeyForUnit(unit) -- nil for NPCs and names the game keeps hidden
    if key then AddMarkLines(tooltip, key) end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnUnitTooltip)
else
    GameTooltip:HookScript("OnTooltipSetUnit", OnUnitTooltip)
end
