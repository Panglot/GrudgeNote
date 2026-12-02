-- Draggable minimap button (no libraries). Left-click: lists, right-click: settings,
-- Shift-click / Ctrl-click: nearby enemies / allies list on or off.
-- Also wires the addon compartment entry declared in the .toc, where the client supports it.

local _, ns = ...

local ICON = "Interface\\AddOns\\GrudgeNote\\Media\\icon"
local button

local function HandleClick(mouseButton)
    if IsShiftKeyDown() then ns.ToggleNearby("enemies")
    elseif IsControlKeyDown() then ns.ToggleNearby("allies")
    elseif mouseButton == "RightButton" then ns.OpenSettings()
    else ns.ToggleListWindow() end
end

local function UpdatePosition()
    local angle = math.rad(ns.db.minimap.angle)
    local radius = Minimap:GetWidth() / 2 + 5
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    ns.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    UpdatePosition()
end

local function CreateButton()
    local b = CreateFrame("Button", "GrudgeNoteMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("AnyUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture(ICON)
    icon:SetPoint("TOPLEFT", 7, -6)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, mouseButton) HandleClick(mouseButton) end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", OnDragUpdate)
        GameTooltip:Hide()
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Grudge Note", 1, 0.82, 0)
        GameTooltip:AddLine("Left-click: show lists", 1, 1, 1)
        GameTooltip:AddLine("Right-click: settings", 1, 1, 1)
        GameTooltip:AddLine("Shift-click: enemies nearby list on / off", 1, 1, 1)
        GameTooltip:AddLine("Ctrl-click: allies nearby list on / off", 1, 1, 1)
        GameTooltip:AddLine("Drag: move button", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function UpdateVisibility()
    button:SetShown(ns.GetSetting("showMinimap"))
end

ns.On("READY", function()
    button = CreateButton()
    UpdatePosition()
    UpdateVisibility()
end)

ns.On("SETTINGS_CHANGED", function(key)
    if button and (key == nil or key == "showMinimap") then UpdateVisibility() end
end)

-- Addon compartment (## AddonCompartmentFunc in the .toc); ignored by clients without it.
function GrudgeNote_OnAddonCompartmentClick(_, mouseButton)
    HandleClick(mouseButton)
end
