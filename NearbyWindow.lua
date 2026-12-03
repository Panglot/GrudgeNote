-- Nearby lists (design: docs/dev-notes.md): small damage-meter style windows that
-- show ns.Nearby entries. One class, one instance per list (WINDOWS at the bottom).
--
-- Rows are secure buttons, so a left-click targets the player. Secure buttons can't change
-- what they target, show, hide or move in combat (Blizzard rule), so in combat the rows
-- keep the players they show (their text still updates) and everything else waits for
-- PLAYER_REGEN_ENABLED. The window counts as protected too (it holds secure buttons):
-- showing, hiding, moving and resizing it also wait for the end of combat.

local _, ns = ...
local V = ns.Visuals

local NearbyWindow = {}
ns.NearbyWindow = NearbyWindow

local HEADER_H = 20
local ROW_H = 18
local ICON_SIZE = 14
local MAX_ROWS = 40 -- rows created once per window; the height decides how many show
local MIN_W, MAX_W = 170, 420
local DEFAULT_W, DEFAULT_ROWS = 260, 8
local DEFAULT_H = HEADER_H + DEFAULT_ROWS * ROW_H + 4
-- Default spot: bottom right, above the right end of the action bars. Fractions of the
-- screen, so it lands the same at any resolution or UI scale. Lists stack upward by
-- their `stack` number (0 = lowest) with STACK_GAP between them.
local DEFAULT_RIGHT, DEFAULT_BOTTOM = 0.153, 0.144
local STACK_GAP = 4
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
local FADED_ALPHA = 0.45
local GREY = "|cff9d9d9d"

-- List styles (setting nearbySkin). Add a style here and it shows up in the options and the
-- title bar menu. bg / header: RGBA of the window and title bar backgrounds. border: a
-- backdrop drawn `outset` pixels outside the window, so it never covers the rows.
local SKINS = {
    minimal = {
        label = "Minimalist",
        tooltip = "Dark see-through background with a solid title bar.",
        bg = { 0, 0, 0, 0.55 },
        header = { 0.1, 0.1, 0.1, 0.9 },
    },
    transparent = {
        label = "Transparent",
        tooltip = "No background behind the rows: only the title bar and the rows show.",
        bg = { 0, 0, 0, 0 },
        header = { 0.1, 0.1, 0.1, 0.9 },
    },
    wow = {
        label = "WoW",
        tooltip = "Gold border like the game's own windows.",
        bg = { 0, 0, 0, 0.7 },
        header = { 0.15, 0.12, 0.05, 0.85 },
        border = {
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",
            edgeSize = 16,
        },
        outset = 5,
    },
}
local SKIN_ORDER = { "minimal", "transparent", "wow" }
local DEFAULT_SKIN = "transparent"

-- For the options panel: { { value, label, tooltip }, ... } in SKIN_ORDER
function NearbyWindow.SkinChoices()
    local choices = {}
    for _, id in ipairs(SKIN_ORDER) do
        choices[#choices + 1] = { value = id, label = SKINS[id].label, tooltip = SKINS[id].tooltip }
    end
    return choices
end

local windows = {} -- id -> window, in creation order in `order`
local order = {}

local function Setting(key) return ns.db.settings[key] end

local function ClassColor(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ShowRowTooltip(row)
    local entry = row.entry
    if not entry then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(entry.name, ClassColor(entry.class))
    local info = {}
    if entry.level then info[#info + 1] = "Level " .. (entry.level > 0 and entry.level or "??") end
    if entry.className then info[#info + 1] = entry.className end
    if #info > 0 then GameTooltip:AddLine(table.concat(info, " "), 1, 1, 1) end
    if entry.guild then GameTooltip:AddLine("<" .. entry.guild .. ">", 0.25, 1, 0.25) end
    if ns.AddMarkTooltipLines then ns.AddMarkTooltipLines(GameTooltip, entry.key) end
    if not entry.inRange then
        GameTooltip:AddLine(("Out of sight for %ds"):format(GetTime() - entry.lastSeen), 0.6, 0.6, 0.6)
    end
    GameTooltip:AddLine("Left-click: target. Right-click: mark.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function OpenRowMenu(row)
    local entry = row.entry
    if not entry or not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(row, function(_, root)
        if root.CreateTitle then root:CreateTitle(entry.name) end
        ns.AddMarkEntries(root, entry.key)
    end)
end

local function CreateRow(w, index)
    local row = CreateFrame("Button", nil, w.body, "SecureActionButtonTemplate")
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", w.body, "TOPLEFT", 0, -(index - 1) * ROW_H)
    row:SetPoint("RIGHT", w.body, "RIGHT")
    -- Both, so the click works whatever the "cast on key down" setting is; the secure
    -- template only acts on the one that matches it
    row:RegisterForClicks("AnyUp", "AnyDown")
    row:SetAttribute("type1", "macro")

    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetTexture(BAR_TEXTURE)
    row.bar:SetPoint("TOPLEFT", 0, -1)
    row.bar:SetPoint("BOTTOMRIGHT", 0, 1)

    row.glow = V.CreateGlow(row, "BORDER", 0)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", 3, 0)

    row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row.right:SetWordWrap(false)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 3, 0)
    row.name:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.1)

    row:SetScript("OnEnter", ShowRowTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:HookScript("OnClick", function(self, button, down)
        if button == "RightButton" and not down then OpenRowMenu(self) end
    end)
    row:Hide()
    return row
end

-- Draws `entry` on the row. Plain regions only, so this also works in combat.
local function Paint(row, entry)
    row.entry = entry
    if not entry then return end
    local style = entry.kind and ns.GetStyle(entry.kind, entry.isShared)

    local r, g, b = ClassColor(entry.class)
    if r and Setting("nearbyShowClass") then
        row.bar:SetVertexColor(r * 0.55, g * 0.55, b * 0.55, 0.85)
    else
        row.bar:SetVertexColor(0.25, 0.25, 0.25, 0.85)
    end

    if style and style.icon then
        row.icon:SetTexture(style.icon)
        row.icon:Show()
    else
        row.icon:Hide()
    end

    local name = entry.name
    if Setting("nearbyShowLevel") and entry.level then
        name = name .. " " .. GREY .. (entry.level > 0 and entry.level or "??") .. "|r"
    end
    row.name:SetText(name) -- always white: the icon and glow show the mark

    local right = {}
    if Setting("nearbyShowGuild") and entry.guild then right[#right + 1] = entry.guild end
    if Setting("nearbyShowSeen") and not entry.inRange then
        right[#right + 1] = ("%ds"):format(GetTime() - entry.lastSeen)
    end
    row.right:SetText(GREY .. table.concat(right, "  ") .. "|r")

    if style then
        local s = ns.db.settings
        local alpha = math.min(1, s.glowIntensity * style.glowWeight)
        local width = V.TextWidth(row.name, 60) * 1.4
        V.ShowGlow(row.glow, row.name, width, ROW_H * 1.6, style.glow, alpha, s.pulseSpeed)
        row.glow:ClearAllPoints()
        row.glow:SetPoint("CENTER", row.name, "LEFT", width / 2.8, 0)
    else
        V.HideGlow(row.glow)
    end

    row:SetAlpha(entry.inRange and 1 or FADED_ALPHA)
end

-- Points the row's secure click at the entry. Out of combat only.
local function Assign(row, entry)
    local macro = entry and ("/targetexact " .. entry.name) or nil
    if row:GetAttribute("macrotext1") ~= macro then row:SetAttribute("macrotext1", macro) end
    row.key = entry and entry.key
    Paint(row, entry)
    row:SetShown(entry ~= nil)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local Window = {}
Window.__index = Window

function Window:Layout()
    local saved = ns.db.nearbyWindows[self.id]
    if not saved then
        saved = { w = DEFAULT_W, h = DEFAULT_H }
        ns.db.nearbyWindows[self.id] = saved
    end
    self.frame:ClearAllPoints()
    if saved.point then
        self.frame:SetPoint(saved.point, UIParent, saved.point, saved.x, saved.y)
    else
        local width, height = UIParent:GetSize()
        self.frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -width * DEFAULT_RIGHT,
            height * DEFAULT_BOTTOM + self.stack * (DEFAULT_H + STACK_GAP))
    end
    self.frame:SetSize(saved.w, saved.h)
end

function Window:ResetLayout()
    if InCombatLockdown() then
        ns.Print("the nearby lists can't be moved in combat")
        return
    end
    ns.db.nearbyWindows[self.id] = nil
    self:Layout()
    self:Render()
end

function Window:SaveLayout()
    local saved = ns.db.nearbyWindows[self.id]
    local point, _, _, x, y = self.frame:GetPoint(1)
    saved.point, saved.x, saved.y = point, x, y
    saved.w, saved.h = self.frame:GetSize()
end

function Window:VisibleRows()
    return math.max(1, math.min(MAX_ROWS, math.floor((self.frame:GetHeight() - HEADER_H - 4) / ROW_H)))
end

-- Who this list shows: its side (enemies / allies) and the show ticks per mark kind
-- (settings nearby_<id>_<kind>, "unmarked" for players without a mark).
function Window:ShowKey(kind)
    return ("nearby_%s_%s"):format(self.id, kind or "unmarked")
end

function Window:Accepts(entry)
    return self.side(entry) and Setting(self:ShowKey(entry.kind)) == true
end

-- Visibility: two settings per list.
--   open       the list is on. A closed list never shows.
--   hideEmpty  an open list hides while it is empty and comes back when someone shows up.
-- An open list stays visible for GRACE seconds after it was opened or "Hide when empty"
-- was turned on (so it doesn't vanish while you set it up), and while the mouse is over it.
local GRACE = 10

function Window:IsOpen() return Setting(self.openSetting) == true end

function Window:Wanted()
    if not self:IsOpen() then return false end
    if not Setting(self.hideEmptySetting) or self.count > 0 then return true end
    if GetTime() < (self.graceUntil or 0) then return true end
    return self.frame:IsShown() and self.frame:IsMouseOver()
end

function Window:StartGrace()
    self.graceUntil = GetTime() + GRACE
end

function Window:UpdateVisibility()
    ns.Nearby.SetDemand(self.id, self:IsOpen()) -- detection runs while the list is open
    local wanted = self:Wanted()
    if wanted == self.frame:IsShown() then return end
    if InCombatLockdown() then self.pending = true return end
    self.frame:SetShown(wanted)
end

function Window:UpdateHeader()
    local text = ("%s |cffb0b0b0(%d)|r"):format(self.title, self.count)
    if InCombatLockdown() then text = text .. " |cffff8040paused in combat|r" end
    self.header.text:SetText(text)
end

-- Full redraw: which players the rows show. Out of combat only; in combat the rows
-- keep their players and only repaint.
function Window:Render()
    local list = ns.Nearby.List(self.accepts)
    self.count = #list
    self:UpdateHeader()
    if InCombatLockdown() then
        self.pending = true
        self:Repaint()
        self:UpdateVisibility()
        return
    end

    local visible = self:VisibleRows()
    self.scroll = math.max(0, math.min(self.scroll, self.count - visible))
    for i, row in ipairs(self.rows) do
        Assign(row, i <= visible and list[i + self.scroll] or nil)
    end
    local more = self.count - visible - self.scroll
    self.more:SetText(more > 0 and ("+%d more (scroll)"):format(more) or "")
    self.empty:SetShown(self.count == 0)
    self:UpdateVisibility()
end

-- Text, colors and fading of the rows as they are (combat safe).
function Window:Repaint()
    for _, row in ipairs(self.rows) do
        if row.key then Paint(row, ns.Nearby.Get(row.key) or row.entry) end
    end
end

function Window:Scroll(delta)
    if InCombatLockdown() then return end
    self.scroll = math.max(0, self.scroll - delta)
    self:Render()
end

-- Open / close: /gn nearby, the minimap button, the X, the options
function Window:Toggle()
    if InCombatLockdown() then
        ns.Print("the nearby lists can't be opened or closed in combat")
        return
    end
    ns.SetSetting(self.openSetting, not self:IsOpen())
end

function Window:ApplyLock()
    local locked = Setting("nearbyLocked")
    self.grip:SetShown(not locked)
end

-- Textures and a non-secure border frame only, so this is combat safe
function Window:ApplySkin()
    local skin = SKINS[Setting("nearbySkin")] or SKINS[DEFAULT_SKIN]
    self.bg:SetColorTexture(unpack(skin.bg))
    self.header.bg:SetColorTexture(unpack(skin.header))
    local outset = skin.outset or 0
    if skin.border then
        self.border:ClearAllPoints()
        self.border:SetPoint("TOPLEFT", -outset, outset)
        self.border:SetPoint("BOTTOMRIGHT", outset, -outset)
        self.border:SetBackdrop(skin.border)
        self.border:Show()
    else
        self.border:Hide()
    end
    -- Keep the border on screen (the window is protected: after combat, see
    -- PLAYER_REGEN_ENABLED) and the "+N more" line below it
    if not InCombatLockdown() then self.frame:SetClampRectInsets(-outset, outset, outset, -outset) end
    self.more:ClearAllPoints()
    self.more:SetPoint("TOPRIGHT", self.frame, "BOTTOMRIGHT", -2, -1 - outset)
end

local function OpenHeaderMenu(w)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(w.header, function(_, root)
        if root.CreateTitle then root:CreateTitle(w.title) end
        local function Toggle(key) ns.SetSetting(key, not Setting(key)) end
        local function Tick(label, key)
            root:CreateCheckbox(label, function() return Setting(key) end, function() Toggle(key) end)
        end
        Tick("Show unmarked", w:ShowKey(nil))
        for _, kind in ipairs(ns.KIND_ORDER) do
            local style = ns.STYLES[kind]
            Tick(("Show marked as |cff%s%s|r"):format(style.menuColor, style.label), w:ShowKey(kind))
        end
        root:CreateDivider()
        local styles = root:CreateButton("Style")
        for _, id in ipairs(SKIN_ORDER) do
            styles:CreateRadio(SKINS[id].label, function() return Setting("nearbySkin") == id end,
                function() ns.SetSetting("nearbySkin", id) end)
        end
        Tick("Hide when empty", w.hideEmptySetting)
        Tick("Lock position and size", "nearbyLocked")
        root:CreateButton("Reset size and position", function() w:ResetLayout() end)
        root:CreateButton("Close", function() w:Toggle() end)
        root:CreateButton("Settings", function() ns.OpenSettings() end)
    end)
end

local function CreateFrames(w)
    local f = CreateFrame("Frame", "GrudgeNoteNearby_" .. w.id, UIParent)
    w.frame = f
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, HEADER_H + ROW_H + 4, MAX_W, HEADER_H + MAX_ROWS * ROW_H + 4)
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) w:Scroll(delta) end)
    f:Hide()

    w.bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    w.bg:SetAllPoints()

    -- Style border (ApplySkin). Above the rows, below the resize grip; no mouse.
    w.border = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    w.border:SetFrameLevel(f:GetFrameLevel() + 8)
    w.border:Hide()

    -- Header: drag to move (when unlocked), right-click for the menu
    local header = CreateFrame("Button", nil, f)
    w.header = header
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_H)
    header:RegisterForClicks("RightButtonUp")
    header:RegisterForDrag("LeftButton")
    header.bg = header:CreateTexture(nil, "BACKGROUND")
    header.bg:SetAllPoints()
    header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header.text:SetPoint("LEFT", 6, 0)
    header.text:SetPoint("RIGHT", -22, 0)
    header.text:SetJustifyH("LEFT")
    header.text:SetWordWrap(false)
    header:SetScript("OnClick", function() OpenHeaderMenu(w) end)
    header:SetScript("OnDragStart", function()
        if Setting("nearbyLocked") or InCombatLockdown() then return end
        f:StartMoving()
    end)
    header:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        w:SaveLayout()
    end)
    header:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(w.title, 1, 0.82, 0)
        GameTooltip:AddLine("Drag: move. Right-click: lock, close, settings.", 1, 1, 1)
        GameTooltip:AddLine("Scroll over the list to see more players.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", GameTooltip_Hide)

    local close = CreateFrame("Button", nil, header, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("RIGHT", 1, 0)
    close:SetScript("OnClick", function() w:Toggle() end)

    w.body = CreateFrame("Frame", nil, f)
    w.body:SetPoint("TOPLEFT", 0, -HEADER_H - 2)
    w.body:SetPoint("BOTTOMRIGHT", 0, 2)

    w.empty = w.body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    w.empty:SetPoint("TOP", 0, -6)
    w.empty:SetText(w.emptyText)

    w.more = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall") -- placed by ApplySkin

    -- Resize grip (when unlocked)
    local grip = CreateFrame("Button", nil, f)
    w.grip = grip
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", 0, 0)
    grip:SetFrameLevel(f:GetFrameLevel() + 10)
    grip:SetNormalTexture(GRIP .. "Up")
    grip:SetHighlightTexture(GRIP .. "Highlight")
    grip:SetPushedTexture(GRIP .. "Down")
    grip:SetScript("OnMouseDown", function()
        if InCombatLockdown() then return end
        f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        w:SaveLayout()
        w:Render()
    end)

    w.rows = {}
    for i = 1, MAX_ROWS do w.rows[i] = CreateRow(w, i) end
end

-- opts: id, title, side(entry) (which players belong to this list), emptyText, openSetting,
-- hideEmptySetting,
-- stack (default spot: 0 = lowest, 1 = above it...). Show ticks: settings nearby_<id>_<kind> (defaults in Core.lua).
function NearbyWindow.Create(opts)
    local w = setmetatable({}, Window)
    for k, v in pairs(opts) do w[k] = v end
    w.accepts = function(entry) return w:Accepts(entry) end
    w.count, w.scroll = 0, 0
    CreateFrames(w)
    w:Layout()
    w:ApplyLock()
    w:ApplySkin()
    windows[w.id] = w
    order[#order + 1] = w
    w:Render()
    return w
end

---------------------------------------------------------------------------
-- The two lists. Add a list here: it gets its own window, position and settings.
---------------------------------------------------------------------------
local WINDOWS = {
    {
        id = "enemies",
        title = "Enemies nearby",
        side = function(entry) return ns.Nearby.IsEnemy(entry) end,
        emptyText = "No enemies nearby",
        openSetting = "nearbyEnemyOpen",
        hideEmptySetting = "nearbyEnemyHideEmpty",
        stack = 1,
    },
    {
        id = "allies",
        title = "Allies nearby",
        side = function(entry) return ns.Nearby.IsAlly(entry) end,
        emptyText = "No allies nearby",
        openSetting = "nearbyAllyOpen",
        hideEmptySetting = "nearbyAllyHideEmpty",
        stack = 0,
    },
}

local function ForEach(method)
    return function() for _, w in ipairs(order) do w[method](w) end end
end

local function Create()
    if InCombatLockdown() then
        -- Secure rows can't be created in combat (/reload mid-fight): wait for it to end
        local f = CreateFrame("Frame")
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
        f:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            for _, opts in ipairs(WINDOWS) do NearbyWindow.Create(opts) end
        end)
        return
    end
    for _, opts in ipairs(WINDOWS) do NearbyWindow.Create(opts) end
end

ns.On("READY", Create)
ns.On("NEARBY_CHANGED", ForEach("Render"))
ns.On("MARKS_CHANGED", ForEach("Render"))
ns.On("PEERS_CHANGED", ForEach("Render"))
ns.On("SETTINGS_CHANGED", function(key)
    for _, w in ipairs(order) do
        if key == nil or key == "nearbyLocked" then w:ApplyLock() end
        if key == nil or key == "nearbySkin" then w:ApplySkin() end
        if (key == w.openSetting or key == w.hideEmptySetting) and Setting(key) then w:StartGrace() end
        w:Render()
    end
end)
ns.OnGameEvent("PLAYER_REGEN_DISABLED", ForEach("UpdateHeader"))
ns.OnGameEvent("PLAYER_REGEN_ENABLED", function()
    for _, w in ipairs(order) do
        w.pending = false
        w:ApplySkin()
        w:Render()
    end
end)

-- "Seen Xs ago" counts up between scans; the grace time and mouse-over end
C_Timer.NewTicker(1, function()
    for _, w in ipairs(order) do
        if w.frame:IsShown() then w:Repaint() end
        w:UpdateVisibility()
    end
end)

-- /gn nearby [allies]
function ns.ToggleNearby(id)
    local w = windows[id or "enemies"]
    if w then w:Toggle() end
end
