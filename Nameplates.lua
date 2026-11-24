-- Nameplate styling: colored, scaled name + two-layer glow + optional icon and pulse.

local _, ns = ...
local issecret = ns.issecret
local V = ns.Visuals

local OUTER_W, OUTER_H = 1.7, 38 -- outer glow: width factor of name, height px
local CORE_W, CORE_H = 1.15, 22  -- inner glow
local ICON_SIZE = 16

local function GetNameFS(plate)
    local uf = plate and plate.UnitFrame
    return uf and (uf.name or uf.Name or uf.NameText)
end

-- Unit token of a plate. We track it ourselves from NAME_PLATE_UNIT_ADDED because
-- plate.namePlateUnitToken is not reliably set (that broke live refreshes before).
local function GetPlateUnit(plate)
    return plate.pmUnit or plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
end

---------------------------------------------------------------------------
-- Decorations (created once per plate frame, plates are recycled)
---------------------------------------------------------------------------
local function GetDecor(plate)
    if not plate.pmDecor then
        local icon = plate:CreateTexture(nil, "OVERLAY")
        icon:SetSize(ICON_SIZE, ICON_SIZE)
        plate.pmDecor = {
            outer = V.CreateGlow(plate, "BACKGROUND", 0),
            core  = V.CreateGlow(plate, "BACKGROUND", 1),
            icon  = icon,
        }
    end
    return plate.pmDecor
end

local function HideDecor(plate)
    local d = plate.pmDecor
    if not d then return end
    V.HideGlow(d.outer)
    V.HideGlow(d.core)
    d.icon:Hide()
end

---------------------------------------------------------------------------
-- Name text. Blizzard colors names with SetTextColor and SetVertexColor (enemy names
-- use the vertex color, which multiplies over the text color), so override both.
---------------------------------------------------------------------------
local function SetName(plate, fs, style, scale)
    if not fs.pmColor then
        fs.pmColor = V.ColorOverride(fs, "SetTextColor", "GetTextColor")
        fs.pmVertex = V.ColorOverride(fs, "SetVertexColor", "GetVertexColor")
    end
    fs.pmColor:Set(style and style.text)
    fs.pmVertex:Set(style and V.WHITE)

    if not fs.SetTextScale then return end
    if style then
        if not plate.pmScale then
            local s = fs.GetTextScale and fs:GetTextScale()
            plate.pmScale = (s and not issecret(s)) and s or 1
        end
        fs:SetTextScale(plate.pmScale * scale)
    elseif plate.pmScale then
        fs:SetTextScale(plate.pmScale)
        plate.pmScale = nil
    end
end

---------------------------------------------------------------------------
-- Apply
---------------------------------------------------------------------------
local function ApplyStyle(plate)
    if not plate or plate:IsForbidden() then return end
    local fs = GetNameFS(plate)
    if not fs then return end

    local style = plate.pmStyle and ns.GetStyle(plate.pmStyle, plate.pmShared)
    if not style then
        HideDecor(plate)
        if fs.pmColor then SetName(plate, fs, nil) end
        return
    end

    local s = ns.db.settings
    SetName(plate, fs, style, s.nameScale)

    local d = GetDecor(plate)
    local w = V.TextWidth(fs) * s.nameScale
    local alpha = math.min(1, s.glowIntensity * style.glowWeight)
    V.ShowGlow(d.outer, fs, w * OUTER_W * s.glowSize, OUTER_H * s.glowSize, style.glow, alpha, s.pulseSpeed)
    V.ShowGlow(d.core, fs, w * CORE_W * s.glowSize, CORE_H * s.glowSize, style.glow, alpha * 0.9, s.pulseSpeed)

    if s.showIcon and style.icon then
        d.icon:SetTexture(style.icon)
        d.icon:ClearAllPoints()
        d.icon:SetPoint("RIGHT", fs, "CENTER", -w / 2 - 3, 0)
        d.icon:Show()
    else
        d.icon:Hide()
    end
end

local function UpdatePlate(plate, unit)
    if not ns.db or not plate or plate:IsForbidden() then return end
    local key = ns.KeyForUnit(unit)
    -- key is nil when the name is secret (combat/instances): keep whatever was set before
    if key then plate.pmStyle, plate.pmShared = ns.GetDisplayMark(key) end
    ApplyStyle(plate)
end

local function RefreshAllPlates()
    if not ns.db then return end
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = GetPlateUnit(plate)
        if unit then UpdatePlate(plate, unit) else ApplyStyle(plate) end
    end
end
ns.RefreshAllPlates = RefreshAllPlates
ns.GetNameFS = GetNameFS
ns.GetPlateUnit = GetPlateUnit

ns.On("READY", RefreshAllPlates)
ns.On("MARKS_CHANGED", RefreshAllPlates)
ns.On("PEERS_CHANGED", RefreshAllPlates)
ns.On("SETTINGS_CHANGED", RefreshAllPlates)
ns.OnGameEvent("PLAYER_REGEN_ENABLED", RefreshAllPlates) -- names readable again after combat

ns.OnGameEvent("NAME_PLATE_UNIT_ADDED", function(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or plate:IsForbidden() then return end
    plate.pmUnit = unit
    plate.pmStyle, plate.pmShared = nil, nil
    UpdatePlate(plate, unit)
end)

ns.OnGameEvent("NAME_PLATE_UNIT_REMOVED", function(unit)
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    if not plate or plate:IsForbidden() then return end
    plate.pmUnit = nil
    plate.pmStyle, plate.pmShared = nil, nil
    ApplyStyle(plate) -- clears decorations and restores the name
end)

-- Blizzard re-lays out the name on updates (text, scale), so re-apply after it does
if CompactUnitFrame_UpdateName then
    hooksecurefunc("CompactUnitFrame_UpdateName", function(frame)
        local unit = frame and frame.unit
        if type(unit) == "string" and unit:find("^nameplate") then
            local plate = C_NamePlate.GetNamePlateForUnit(unit)
            if plate and plate.pmStyle then ApplyStyle(plate) end
        end
    end)
end
