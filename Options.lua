-- Options panel (Esc > Options > AddOns > Grudge Note). Changes apply live.
-- The layout is data driven: add an item to SECTIONS to get a new control.

local ADDON, ns = ...
local W = ns.Widgets

local function Percent(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end

local SECTIONS = {
    {
        title = "Glow",
        note = "Applies to nameplates and the target / focus frame.",
        items = {
            { type = "slider", key = "glowIntensity", label = "Glow intensity", min = 0, max = 1, step = 0.05,
              format = Percent, tooltip = "How bright the glow is. 0% turns the glow off." },
            { type = "slider", key = "glowSize", label = "Glow size", min = 0.5, max = 2.5, step = 0.05,
              format = Percent, tooltip = "How far the glow spreads." },
            { type = "slider", key = "pulseSpeed", label = "Pulse speed", min = 0, max = 3, step = 0.25,
              format = function(v) return v == 0 and "Off" or ("%.2f / sec"):format(v) end,
              tooltip = "Makes the glow breathe in and out. Set to Off for a steady glow." },
        },
    },
    {
        title = "Nameplates",
        items = {
            { type = "slider", key = "nameScale", label = "Name size", min = 1, max = 1.6, step = 0.05,
              format = Percent, tooltip = "Enlarges the name text of marked players on their nameplate." },
            { type = "checkbox", key = "showIcon", label = "Mark icon next to the name",
              tooltip = ns.FormatKinds(function(s) return s.iconName .. " for " .. s.label end, ", ") .. "." },
        },
    },
    {
        title = "Target & focus frame",
        items = {
            { type = "checkbox", key = "targetTint", label = "Tint the name bar",
              tooltip = "Colors the strip behind the name in the mark's color." },
            { type = "checkbox", key = "targetName", label = "Recolor name + glow",
              tooltip = "Same look as on the nameplates." },
            { type = "checkbox", key = "targetIcon", label = "Mark icon on the portrait",
              tooltip = "The mark icon in the corner of the portrait." },
            { type = "checkbox", key = "styleFocus", label = "Also style the focus frame" },
        },
    },
    {
        title = "Sharing",
        note = "Sync shares your own lists with guildmates and friends who also run Grudge Note.",
        items = {
            { type = "choice", key = "tooltipMode", label = "Player tooltip", choices = {
                { value = "who", label = "Kind + who",
                  tooltip = "Toxic, or Shared Aggressive (Niko +2) for marks from other players." },
                { value = "kind", label = "Kind only", tooltip = "Toxic, or Shared Aggressive." },
                { value = "full", label = "Full breakdown",
                  tooltip = "Your mark plus every shared mark with all the names." },
                { value = "off", label = "Off", tooltip = "No line in the tooltip." },
            } },
            { type = "checkbox", key = "syncGuild", label = "Sync with guild",
              tooltip = "Share your lists with your guild and see theirs. Same as /gn sync on | off." },
            { type = "checkbox", key = "syncFriends", label = "Sync with friends",
              tooltip = "Share with in-game and Battle.net friends on your faction who have you on their "
                  .. "list too. Same as /gn sync friends on | off." },
            { type = "checkbox", key = "showShared", label = "Show shared marks",
              tooltip = "Show marks from other players' lists. Turn off to see only your own." },
        },
    },
    {
        title = "Nearby lists",
        note = "Right-click a list's title bar to choose who it shows, lock it or reset its size.",
        items = {
            { type = "slider", key = "nearbyFadeTime", wide = true,
              label = "Keep players listed after leaving sight",
              min = 10, max = 300, step = 5, format = function(v) return ("%d sec"):format(v) end,
              tooltip = "Players out of sight stay in the list, dimmed, for this long. Turning the "
                  .. "camera away also hides them from sight, so too short makes the list jumpy." },
            { type = "checkrow", label = "Enemies list", checks = {
                { key = "nearbyEnemyOpen", label = "Show",
                  tooltip = "Turns the enemies list on or off. Also Shift-click the minimap button, or /gn nearby." },
                { key = "nearbyEnemyHideEmpty", label = "Hide when empty",
                  tooltip = "The enemies list hides while nobody is in it and comes back when someone is. "
                      .. "It stays up while your mouse is over it." },
            } },
            { type = "checkrow", label = "Allies list", checks = {
                { key = "nearbyAllyOpen", label = "Show",
                  tooltip = "Turns the allies list on or off. Also Ctrl-click the minimap button, or /gn nearby allies." },
                { key = "nearbyAllyHideEmpty", label = "Hide when empty",
                  tooltip = "The allies list hides while nobody is in it and comes back when someone is. "
                      .. "It stays up while your mouse is over it." },
            } },
            { type = "checkbox", key = "nearbyLocked", label = "Lock position and size",
              tooltip = "The lists can't be moved or resized." },
            { type = "checkbox", key = "nearbyShowLevel", label = "Show level" },
            { type = "checkbox", key = "nearbyShowClass", label = "Class-colored bars" },
            { type = "checkbox", key = "nearbyShowGuild", label = "Show guild" },
            { type = "checkbox", key = "nearbyShowSeen", label = "Seconds since last seen",
              tooltip = "For players out of sight." },
        },
    },
    {
        title = "Sound alerts",
        note = "A sound when a marked player comes into sight. Comes from the nearby lists' detection.",
        items = (function()
            local items = {
                { type = "slider", key = "alertVolume", label = "Volume", min = 0.05, max = 1, step = 0.05,
                  format = Percent, tooltip = "Loudness of the alerts, on top of the channel's own volume." },
                { type = "slider", key = "alertToxicRepeatInterval", label = "Toxic repeat every",
                  min = 10, max = 120, step = 5, format = function(v) return ("%d sec"):format(v) end,
                  tooltip = "Used when \"Repeat for Toxic players\" is on." },
                { type = "choice", key = "alertChannel", label = "Sound channel", choices = {
                    { value = "Master", label = "Master",
                      tooltip = "Follows only the game's master volume. Plays even with sound effects off." },
                    { value = "SFX", label = "Effects",
                      tooltip = "Follows the game's sound effects volume, and is muted with sound effects." },
                } },
                { type = "checkbox", key = "alertsEnabled", label = "Sound alerts",
                  tooltip = "Turns all alert sounds on or off." },
                { type = "checkbox", key = "alertShared", label = "Also for shared marks",
                  tooltip = "Alerts for marks from your guild's and friends' lists too." },
                { type = "checkbox", key = "alertToxicRepeat", label = "Repeat for Toxic players",
                  tooltip = "Keeps alerting while a Toxic player stays in sight." },
            }
            for _, side in ipairs(ns.Alerts.SIDES) do
                for _, kind in ipairs(ns.KIND_ORDER) do
                    items[#items + 1] = { type = "sound",
                        label = ns.ColoredLabel(ns.STYLES[kind]) .. " " .. side.label:lower(),
                        key = ns.Alerts.SlotKey(side.id, kind), soundKey = ns.Alerts.SoundKey(side.id, kind),
                        current = function() return ns.Alerts.SoundFor(side.id, kind) end,
                        onTest = function() ns.Alerts.Test(side.id, kind) end }
                end
            end
            return items
        end)(),
    },
    {
        title = "General",
        items = {
            { type = "checkbox", key = "showMinimap", label = "Show minimap button",
              tooltip = "You can always open the lists with /gn or from the addon compartment." },
            { type = "checkbox", key = "announceMarks", label = "Chat message when you mark someone",
              tooltip = "\"Name marked Toxic\" / \"Name mark removed\" in chat when you change a mark." },
        },
    },
}

-- One line only: the full explanation lives in the "How to use" window (Help.lua)
local DESCRIPTION = "Mark players as " .. ns.FormatKinds(ns.ColoredLabel, ", ", " or ")
    .. " and spot them at a glance. Share list with guildmates and friends."

local COL_W, SLIDER_H, CHECK_H, CHOICE_H = 320, 58, 30, 52

-- Control types: factory, columns per row, row height, x offset
local CONTROLS = {
    slider   = { make = W.Slider,   columns = 2, height = SLIDER_H, x = 4 },
    choice   = { make = W.Choice,   columns = 1, height = CHOICE_H, x = 0 },
    checkbox = { make = W.Checkbox, columns = 2, height = CHECK_H,  x = 0 },
    sound    = { make = W.SoundSlot, columns = 1, height = CHECK_H, x = 0 },
    checkrow = { make = W.CheckboxRow, columns = 1, height = CHOICE_H, x = 0 },
}
local CONTROL_ORDER = { "slider", "choice", "checkrow", "checkbox", "sound" } -- order within a section
local CONTENT_W = 640

local panel = CreateFrame("Frame")
panel.name = "Grudge Note"
local widgets = {}

local function GetVersion()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return getMeta and getMeta(ADDON, "Version") or ""
end

local function RefreshWidgets()
    for _, w in ipairs(widgets) do w:Refresh() end
end

-- Places one control type of a section in a grid starting at yOffset (below header).
local function PlaceGrid(parent, header, items, kind, yOffset)
    local c = CONTROLS[kind]
    local n = 0
    for _, item in ipairs(items) do
        if item.type == kind then
            -- wide: takes a whole row (starts a new one if needed), for long labels
            if item.wide then
                n = math.ceil(n / c.columns) * c.columns
                item.width = item.width or (COL_W * (c.columns - 1) + 280)
            end
            local w = c.make(parent, item)
            local col, row = n % c.columns, math.floor(n / c.columns)
            w:SetPoint("TOPLEFT", header, "TOPLEFT", c.x + col * COL_W, yOffset - row * c.height)
            widgets[#widgets + 1] = w
            n = n + (item.wide and c.columns or 1)
        end
    end
    return yOffset - math.ceil(n / c.columns) * c.height
end

-- Returns the section header and the section's height
local function BuildSection(parent, section)
    local header = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header:SetText(section.title)
    local y = -28
    if section.note then
        local note = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        note:SetPoint("TOPLEFT", header, "TOPLEFT", 0, -22)
        note:SetText(section.note)
        y = y - 14
    end
    for _, kind in ipairs(CONTROL_ORDER) do
        y = PlaceGrid(parent, header, section.items, kind, y)
    end
    return header, -y
end

local function Build()
    local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -28, 4)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 900) -- refined to the real height on show
    scroll:SetScrollChild(content)

    local title = content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText("Grudge Note |cff808080v" .. GetVersion() .. "|r")

    local help = W.Button(content, "How to use", 120, function() ns.ShowHelp() end)
    help:SetPoint("LEFT", title, "RIGHT", 16, 0)

    local desc = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetWidth(CONTENT_W - 32)
    desc:SetJustifyH("LEFT")
    desc:SetSpacing(2)
    desc:SetText(DESCRIPTION)

    local prevHeader, prevHeight
    for _, section in ipairs(SECTIONS) do
        local header, height = BuildSection(content, section)
        if prevHeader then
            header:SetPoint("TOPLEFT", prevHeader, "TOPLEFT", 0, -(prevHeight + 18))
        else
            header:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -22)
        end
        prevHeader, prevHeight = header, height
    end

    local reset = W.Button(content, "Reset to defaults", 150, function()
        ns.ResetSettings()
        RefreshWidgets()
    end)
    reset:SetPoint("TOPLEFT", prevHeader, "TOPLEFT", 0, -(prevHeight + 12))

    local lists = W.Button(content, "Open lists", 120, function() ns.ToggleListWindow() end)
    lists:SetPoint("LEFT", reset, "RIGHT", 8, 0)

    panel:SetScript("OnShow", function()
        RefreshWidgets()
        local top, bottom = content:GetTop(), reset:GetBottom()
        if top and bottom then content:SetHeight(top - bottom + 20) end
    end)
    RefreshWidgets()
end

ns.On("READY", Build)

-- Register with whichever options system this client has
if Settings and Settings.RegisterCanvasLayoutCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

function ns.OpenSettings()
    if InCombatLockdown() then ns.Print("settings can't be opened in combat") return end
    if ns.settingsCategory and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel) -- first call sometimes only opens the frame
    end
end
