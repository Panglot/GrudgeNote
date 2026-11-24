-- /gn debug: prints what the addon can see about a unit and its nameplate.
-- Secret (hidden by the game) values print as <secret> instead of erroring.

local _, ns = ...
local issecret = ns.issecret

local function Show(v)
    if issecret(v) then return "|cffff5555<secret>|r" end
    if v == nil then return "|cff808080nil|r" end
    return tostring(v)
end

local function Line(label, ...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = Show((select(i, ...))) end
    ns.Print(label .. ": " .. table.concat(parts, ", "))
end

function ns.DebugUnit(unit)
    unit = unit or "target"
    local exists = UnitExists(unit)
    if not issecret(exists) and not exists then ns.Print("debug: no " .. unit) return end

    ns.Print("---- debug " .. unit .. " ----")
    Line("UnitIsPlayer", UnitIsPlayer(unit))
    Line("UnitFullName", UnitFullName(unit))
    Line("UnitIsEnemy / CanAttack", UnitIsEnemy("player", unit), UnitCanAttack("player", unit))
    local key = ns.KeyForUnit(unit)
    Line("key / your mark / shown (kind, shared)", key, key and ns.GetMark(key), key and ns.GetDisplayMark(key))

    for _, frameName in ipairs({ "TargetFrame", "FocusFrame" }) do
        local parts = ns.GetUnitFrameParts(frameName)
        if not parts then
            ns.Print(frameName .. ": NOT FOUND")
        else
            local function Found(region) return region and "found" or "|cffff5555missing|r" end
            ns.Print(("%s parts: name %s, name bar %s, portrait %s"):format(
                frameName, Found(parts.name), Found(parts.bar), Found(parts.portrait)))
        end
    end

    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate then ns.Print("plate: none (nameplate not visible, or protected)") return end
    Line("plate forbidden", plate:IsForbidden())
    if plate:IsForbidden() then return end
    Line("plate unit (ours/blizz/frame)", plate.pmUnit, plate.namePlateUnitToken,
        plate.UnitFrame and plate.UnitFrame.unit)
    Line("plate style", plate.pmStyle)

    local fs = ns.GetNameFS(plate)
    if not fs then ns.Print("name text: NOT FOUND on plate.UnitFrame") return end
    Line("name text shown / text", fs:IsShown(), fs:GetText())
    Line("text color", fs:GetTextColor())
    if fs.GetVertexColor then Line("vertex color", fs:GetVertexColor()) end
    local d = plate.pmDecor
    Line("glow shown", d and d.outer:IsShown())
end
