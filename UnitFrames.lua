-- Target / focus frame styling for marked players:
--   name bar tint, name recolor + glow, mark icon on the portrait.
-- Only recolors Blizzard regions and adds our own textures: nothing protected is moved or hidden.
-- Nothing is drawn behind the portrait: portrait addons (e.g. BetterBlizzFrames) restyle it,
-- so its draw order can't be relied on.

local _, ns = ...
local V = ns.Visuals

local NAME_GLOW_W, NAME_GLOW_H = 1.5, 30 -- width factor of name, height px
local ICON_SIZE = 20

-- To support another unit frame, add a row here.
local FRAMES = {
    { unit = "target", frameName = "TargetFrame", event = "PLAYER_TARGET_CHANGED" },
    { unit = "focus",  frameName = "FocusFrame",  event = "PLAYER_FOCUS_CHANGED", setting = "styleFocus" },
}

---------------------------------------------------------------------------
-- Frame parts: modern layout first, then the classic layout
---------------------------------------------------------------------------
local function Path(root, ...)
    local t = root
    for i = 1, select("#", ...) do
        if type(t) ~= "table" then return end
        t = t[select(i, ...)]
    end
    return t
end

local function FindParts(frame)
    local name = frame:GetName() or ""
    local main = Path(frame, "TargetFrameContent", "TargetFrameContentMain")
    return {
        name     = Path(main, "Name") or frame.name or _G[name .. "TextureFrameName"],
        bar      = Path(main, "ReputationColor") or frame.nameBackground or _G[name .. "NameBackground"],
        portrait = Path(frame, "TargetFrameContainer", "Portrait") or frame.portrait or _G[name .. "Portrait"],
    }
end

function ns.GetUnitFrameParts(frameName)
    local frame = _G[frameName]
    return frame and FindParts(frame)
end

---------------------------------------------------------------------------
-- Setup (once per frame)
---------------------------------------------------------------------------
local function Setup(entry)
    if entry.ui then return entry.ui end
    local frame = _G[entry.frameName]
    if not frame then return end

    local parts = FindParts(frame)
    local ui = { parts = parts }

    -- our overlay layer above Blizzard's art (follows the frame's visibility)
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetAllPoints(frame)
    holder:SetFrameLevel(frame:GetFrameLevel() + 20)

    if parts.name then
        ui.nameColor  = V.ColorOverride(parts.name, "SetTextColor", "GetTextColor")
        ui.nameVertex = V.ColorOverride(parts.name, "SetVertexColor", "GetVertexColor")
        ui.nameGlow   = V.CreateGlow(holder, "ARTWORK")
    end
    if parts.bar then
        ui.barColor = V.ColorOverride(parts.bar, "SetVertexColor", "GetVertexColor")
    end
    if parts.portrait then
        ui.icon = holder:CreateTexture(nil, "OVERLAY")
        ui.icon:SetSize(ICON_SIZE, ICON_SIZE)
        ui.icon:SetPoint("CENTER", parts.portrait, "BOTTOMLEFT", 8, 8)
        ui.icon:Hide()
    end

    entry.ui = ui
    return ui
end

---------------------------------------------------------------------------
-- Apply
---------------------------------------------------------------------------
local function StyleFor(entry)
    local s = ns.db.settings
    if entry.setting and not s[entry.setting] then return end
    local key = ns.KeyForUnit(entry.unit)
    if not key then return end
    local kind, isShared = ns.GetDisplayMark(key)
    return kind and ns.GetStyle(kind, isShared)
end

local function Apply(entry)
    if not ns.db then return end
    local ui = Setup(entry)
    if not ui then return end

    local s = ns.db.settings
    local p = ui.parts
    local style = StyleFor(entry)
    local alpha = style and math.min(1, s.glowIntensity * style.glowWeight) or 0

    -- name bar tint
    if ui.barColor then
        ui.barColor:Set(style and s.targetTint and style.glow or nil)
    end

    -- name recolor + glow
    if ui.nameColor then
        local on = style and s.targetName
        ui.nameColor:Set(on and style.text or nil)
        ui.nameVertex:Set(on and V.WHITE or nil)
        if on then
            local w = V.TextWidth(p.name, 80)
            V.ShowGlow(ui.nameGlow, p.name, w * NAME_GLOW_W * s.glowSize, NAME_GLOW_H * s.glowSize,
                style.glow, alpha, s.pulseSpeed)
        else
            V.HideGlow(ui.nameGlow)
        end
    end

    -- mark icon
    if ui.icon then
        if style and s.targetIcon and style.icon then
            ui.icon:SetTexture(style.icon)
            ui.icon:Show()
        else
            ui.icon:Hide()
        end
    end
end

local function ApplyAll()
    for _, entry in ipairs(FRAMES) do Apply(entry) end
end

ns.On("READY", ApplyAll)
ns.On("MARKS_CHANGED", ApplyAll)
ns.On("PEERS_CHANGED", ApplyAll)
ns.On("SETTINGS_CHANGED", ApplyAll)
ns.OnGameEvent("PLAYER_REGEN_ENABLED", ApplyAll) -- names readable again after combat
for _, entry in ipairs(FRAMES) do
    ns.OnGameEvent(entry.event, function() Apply(entry) end)
end
