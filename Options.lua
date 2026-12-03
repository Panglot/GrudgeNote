-- Options panel (Esc > Options > AddOns > Grudge Note). Changes apply live.
-- The layout is data driven: add an item to SECTIONS to get a new control.

local ADDON, ns = ...
local W = ns.Widgets

local function Percent(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end

-- Sound slot width: its Test button ends where the right column's sliders end
local SOUND_W = 604

local SECTIONS = {
    {
        title = "General",
        items = {
            { type = "checkbox", key = "showMinimap", label = "Show minimap button",
              tooltip = "You can always open the lists with /gn or from the addon compartment." },
            { type = "checkbox", key = "announceMarks", label = "Chat message when you mark someone",
              tooltip = "\"Name marked Toxic\" / \"Name mark removed\" in chat when you change a mark." },
        },
    },
    {
        title = "Glow",
        note = "Applies to nameplates, the target / focus frame and the nearby lists.",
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
        flow = true, -- the checkbox sits next to the slider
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
            { type = "dropdown", key = "tooltipMode", label = "Player tooltip", choices = {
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
        note = "Right-click a list's title bar to choose who it shows, its style, lock it or reset its size.",
        order = { "checkrow", "dropdown", "slider" }, -- lists and display first, style, then timing
        items = {
            { type = "slider", key = "nearbyFadeTime", wide = true,
              label = "Keep players listed after leaving sight",
              min = 10, max = 300, step = 5, format = function(v) return ("%d sec"):format(v) end,
              tooltip = "Players out of sight stay in the list, dimmed, for this long. Turning the "
                  .. "camera away also hides them from sight, so too short makes the list jumpy." },
            { type = "dropdown", key = "nearbySkin", label = "Lists style", choices = ns.NearbyWindow.SkinChoices() },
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
            -- Lock position and size: in each list's title bar menu only
            { type = "checkrow", label = "Display", wide = true, columns = 2, columnWidth = 320, checks = {
                { key = "nearbyShowLevel", label = "Show level" },
                { key = "nearbyShowClass", label = "Class-colored bars" },
                { key = "nearbyShowGuild", label = "Show guild" },
                { key = "nearbyShowSeen", label = "Seconds since last seen",
                  tooltip = "For players out of sight." },
            } },
        },
    },
    {
        title = "Sound alerts",
        note = "A sound when a marked player comes into sight. Comes from the nearby lists' detection.",
        order = { "checkrow", "slider", "dropdown", "sublabel", "sound" }, -- the General switches first
        items = (function()
            local items = {
                { type = "slider", key = "alertVolume", label = "Volume", min = 0.05, max = 1, step = 0.05,
                  format = Percent, tooltip = "Loudness of the alerts, on top of the channel's own volume." },
                { type = "slider", key = "alertToxicRepeatInterval", label = "Toxic repeat every",
                  min = 10, max = 120, step = 5, format = function(v) return ("%d sec"):format(v) end,
                  tooltip = "Used when \"Repeat for Toxic players\" is on." },
                { type = "dropdown", key = "alertChannel", label = "Sound channel", choices = {
                    { value = "Master", label = "Master",
                      tooltip = "Follows only the game's master volume. Plays even with sound effects off." },
                    { value = "SFX", label = "Effects",
                      tooltip = "Follows the game's sound effects volume, and is muted with sound effects." },
                } },
                { type = "checkrow", label = "General", wide = true, columns = 3, columnWidth = 640 / 3,
                  checks = {
                    { key = "alertsEnabled", label = "Enable sound alerts",
                      tooltip = "Turns all alert sounds on or off." },
                    { key = "alertShared", label = "Also for shared marks",
                      tooltip = "Alerts for marks from your guild's and friends' lists too." },
                    { key = "alertToxicRepeat", label = "Repeat for Toxic players",
                      tooltip = "Keeps alerting while a Toxic player stays in sight." },
                } },
                { type = "sublabel", label = "Sounds" },
            }
            for _, side in ipairs(ns.Alerts.SIDES) do
                for _, kind in ipairs(ns.KIND_ORDER) do
                    items[#items + 1] = { type = "sound", width = SOUND_W,
                        label = ns.ColoredLabel(ns.STYLES[kind]) .. " " .. side.label:lower(),
                        key = ns.Alerts.SlotKey(side.id, kind), soundKey = ns.Alerts.SoundKey(side.id, kind),
                        current = function() return ns.Alerts.SoundFor(side.id, kind) end,
                        onTest = function() ns.Alerts.Test(side.id, kind) end }
                end
            end
            return items
        end)(),
    },
}

local COL_W, SLIDER_H, CHECK_H, LABELED_H = 320, 50, 30, 52 -- row heights incl. the gap below

-- Checkboxes: two per row, but three when the count is odd (3 fits one row, 5 is 3 + 2),
-- so a section never ends on a lone box
local function CheckboxColumns(count)
    return (count >= 3 and count % 2 == 1) and 3 or 2
end

-- Control types: factory, columns per row (a number, or a function of how many of this
-- type the section has), row height, x offset
local CONTROLS = {
    slider   = { make = W.Slider,   columns = 2, height = SLIDER_H, x = 4 },
    dropdown = { make = W.Dropdown, columns = 2, height = LABELED_H, x = 4 },
    checkbox = { make = W.Checkbox, columns = CheckboxColumns, height = CHECK_H,  x = 0 },
    sound    = { make = W.SoundSlot, columns = 1, height = CHECK_H, x = 0 },
    checkrow = { make = W.CheckboxRow, columns = 2, height = LABELED_H, x = 0 },
    sublabel = { make = W.SubLabel, columns = 1, height = 26, x = 0 }, -- label sits 6px down
}
-- Order of control types within a section; a section can set its own `order`
local CONTROL_ORDER = { "slider", "dropdown", "sublabel", "checkrow", "checkbox", "sound" }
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

StaticPopupDialogs.GRUDGENOTE_RESET_SETTINGS = {
    text = "Reset all Grudge Note settings to their defaults?\nYour marks and lists are not affected.",
    button1 = OKAY,
    button2 = CANCEL,
    OnAccept = function()
        ns.ResetSettings()
        RefreshWidgets()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Places one control type of a section in a grid starting at yOffset (below header).
-- A row is as tall as the type's height, or its tallest control's layoutHeight.
local function PlaceGrid(parent, header, items, kind, yOffset)
    local c = CONTROLS[kind]
    local count = 0
    for _, item in ipairs(items) do
        if item.type == kind then count = count + 1 end
    end
    local columns = type(c.columns) == "function" and c.columns(count) or c.columns
    local colW = COL_W * 2 / columns -- the two-column width shared out
    local y, col, rowH = yOffset, 0, 0
    local function EndRow()
        y, col, rowH = y - rowH, 0, 0
    end
    for _, item in ipairs(items) do
        if item.type == kind then
            -- wide: takes a whole row (starts a new one if needed), for long labels
            if item.wide then
                if col > 0 then EndRow() end
                item.width = item.width or (colW * (columns - 1) + 280)
            end
            local w = c.make(parent, item)
            w:SetPoint("TOPLEFT", header, "TOPLEFT", c.x + col * colW, y)
            widgets[#widgets + 1] = w
            rowH = math.max(rowH, w.layoutHeight or c.height)
            col = col + (item.wide and columns or 1)
            if col >= columns then EndRow() end
        end
    end
    if col > 0 then EndRow() end
    return y
end

-- Returns the section header and the section's height
-- Section with flow = true: items in their own order, two per row whatever their type
-- (wide items take a row), each centered in its row's height. For mixing types side by
-- side, like a slider with a checkbox next to it.
local function PlaceFlow(parent, header, items, yOffset)
    local rows, row = {}, nil
    for _, item in ipairs(items) do
        if item.wide or not row or #row == 2 then
            row = {}
            rows[#rows + 1] = row
        end
        row[#row + 1] = item
        if item.wide then row = nil end
    end
    local y = yOffset
    for _, r in ipairs(rows) do
        local rowH = 0
        for _, item in ipairs(r) do rowH = math.max(rowH, CONTROLS[item.type].height) end
        for col, item in ipairs(r) do
            local c = CONTROLS[item.type]
            local w = c.make(parent, item)
            w:SetPoint("TOPLEFT", header, "TOPLEFT", c.x + (col - 1) * COL_W, y - (rowH - c.height) / 2)
            widgets[#widgets + 1] = w
        end
        y = y - rowH
    end
    return y
end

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
    if section.flow then
        y = PlaceFlow(parent, header, section.items, y)
    else
        for _, kind in ipairs(section.order or CONTROL_ORDER) do
            y = PlaceGrid(parent, header, section.items, kind, y)
        end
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

    -- Top right: a "?" for the How to use window, then Defaults (like the game's own).
    -- The "?" is a plain panel button, so the template centers its label. W.Button is 22
    -- high; 24 wide is what looks square in game (set by eye).
    local defaults = W.Button(content, "Defaults", 100, function()
        StaticPopup_Show("GRUDGENOTE_RESET_SETTINGS")
    end)
    defaults:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, -8)

    local help = W.Button(content, "?", 24, function() ns.ShowHelp() end)
    help:SetPoint("RIGHT", defaults, "LEFT", -6, 0)
    W.SetTooltip(help, "How to use", "Opens the guide to marking, the lists and syncing.")


    local prevHeader, prevHeight
    for _, section in ipairs(SECTIONS) do
        local header, height = BuildSection(content, section)
        if prevHeader then
            header:SetPoint("TOPLEFT", prevHeader, "TOPLEFT", 0, -(prevHeight + 18))
        else
            header:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -22)
        end
        prevHeader, prevHeight = header, height
    end

    -- Invisible marker under the last section: where the scrollable content ends
    local bottomMark = CreateFrame("Frame", nil, content)
    bottomMark:SetSize(1, 1)
    bottomMark:SetPoint("TOPLEFT", prevHeader, "TOPLEFT", 0, -prevHeight)

    panel:SetScript("OnShow", function()
        RefreshWidgets()
        local top, bottom = content:GetTop(), bottomMark:GetBottom()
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
