-- Window with one column per mark kind. Two views:
--   mine:   your own list, with an add-by-name input and remove buttons
--   shared: marks from other players' synced lists (Peers), read-only, with who marked
--           them in the row tooltip, and a Contributors button to exclude players' lists

local _, ns = ...
local W = ns.Widgets

local COL_W, COL_GAP, PAD = 240, 16, 14
local ROW_H = 20
local HEIGHT = 420
local REMOVE_TEXTURE = "Interface\\Buttons\\UI-StopButton"

local window
local mode = "mine" -- or "shared"

-- Tooltip for a shared mark: one line per kind with who marked it, worst kind first
local function ShowVotes(owner, s)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(s.key, 1, 1, 1)
    for _, kind in ipairs(ns.KIND_ORDER) do
        local names = s.votes[kind]
        if names then
            GameTooltip:AddLine(ns.ColoredLabel(ns.GetStyle(kind, true)) .. ": " .. table.concat(names, ", "),
                1, 1, 1, true)
        end
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function FormatKey(key)
    local name, realm = ns.SplitKey(key)
    if not realm then return name end
    return name .. "|cff808080-" .. realm .. "|r"
end

local function CreateRow(col, index)
    local row = CreateFrame("Frame", nil, col.content)
    row:SetSize(col.content:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_H)
    row:EnableMouse(true)

    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.08)
    hover:Hide()

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.text:SetPoint("LEFT", 6, 0)
    row.text:SetPoint("RIGHT", -24, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)

    local remove = CreateFrame("Button", nil, row)
    row.remove = remove
    remove:SetSize(14, 14)
    remove:SetPoint("RIGHT", -4, 0)
    remove:SetNormalTexture(REMOVE_TEXTURE)
    remove:SetAlpha(0.55)
    remove:SetScript("OnClick", function() if row.key then ns.SetMark(row.key, nil) end end)
    remove:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove " .. (row.key or ""))
        GameTooltip:Show()
    end)
    remove:SetScript("OnLeave", function(self)
        self:SetAlpha(0.55)
        hover:Hide()
        GameTooltip:Hide()
    end)

    row:SetScript("OnEnter", function(self)
        hover:Show()
        if self.shared then ShowVotes(self, self.shared) end
    end)
    row:SetScript("OnLeave", function()
        hover:Hide()
        GameTooltip:Hide()
    end)
    return row
end

---------------------------------------------------------------------------
-- Columns
---------------------------------------------------------------------------
local EMPTY_TEXT = {
    mine    = "No players yet.\nRight-click a player to mark them.",
    shared  = "No shared marks yet.\nLists arrive when guildmates or friends\nwith Grudge Note are online with you,\nup to a minute after login.",
    syncOff = "No shared marks: sync is off.\nTurn it on in Options > Sharing.",
}

local function EmptyText()
    if mode == "mine" then return EMPTY_TEXT.mine end
    for _, ch in ns.Sync.Channels() do
        if ns.Sync.IsEnabled(ch) then return EMPTY_TEXT.shared end
    end
    return EMPTY_TEXT.syncOff
end

local function RefreshColumn(col)
    local shared = mode == "shared"
    local items = shared and ns.Peers.GetSortedShared(col.kind) or ns.GetSortedKeys(col.kind)
    for i, item in ipairs(items) do
        local row = col.rows[i] or CreateRow(col, i)
        col.rows[i] = row
        row.shared = shared and item or nil
        row.key = shared and item.key or item
        row.text:SetText(FormatKey(row.key))
        row.remove:SetShown(not shared)
        row:Show()
    end
    for i = #items + 1, #col.rows do
        col.rows[i].key, col.rows[i].shared = nil, nil
        col.rows[i]:Hide()
    end
    col.content:SetHeight(math.max(1, #items * ROW_H))
    col.header:SetText(("%s%s |cffb0b0b0(%d)|r"):format(shared and "Shared " or "",
        ns.STYLES[col.kind].label, #items))
    col.header:SetTextColor(unpack(ns.GetStyle(col.kind, shared).text))
    col.empty:SetText(EmptyText())
    col.empty:SetShown(#items == 0)
    col.input:SetShown(not shared)
    col.add:SetShown(not shared)
end

local function CreateColumn(parent, kind, index)
    local style = ns.STYLES[kind]
    local col = CreateFrame("Frame", nil, parent)
    col.kind, col.rows = kind, {}
    col:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + (index - 1) * (COL_W + COL_GAP), -34)
    col:SetSize(COL_W, HEIGHT - 34 - 44)

    col.header = col:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    col.header:SetPoint("TOPLEFT", 2, 0)
    col.header:SetTextColor(unpack(style.text))

    local input
    local function Submit()
        local key, err = ns.ParseInputName(input:GetText())
        if not key then ns.Print(err) return end
        ns.SetMark(key, kind)
        input:SetText("")
    end
    input = W.Input(col, COL_W - 66, "First Second", Submit)
    col.input = input
    input:SetPoint("TOPLEFT", col.header, "BOTTOMLEFT", 6, -10)
    local add = W.Button(col, "Add", 54, Submit)
    add:SetPoint("LEFT", input, "RIGHT", 6, 0)
    col.add = add

    local listBg = col:CreateTexture(nil, "BACKGROUND")
    listBg:SetColorTexture(0, 0, 0, 0.35)
    listBg:SetPoint("TOPLEFT", input, "BOTTOMLEFT", -6, -10)
    listBg:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT")

    local scroll = CreateFrame("ScrollFrame", nil, col, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", listBg, "TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", listBg, "BOTTOMRIGHT", -24, 4)

    col.content = CreateFrame("Frame", nil, scroll)
    col.content:SetSize(COL_W - 24, 1)
    scroll:SetScrollChild(col.content)

    col.empty = col:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    col.empty:SetPoint("TOP", listBg, "TOP", 0, -14)

    return col
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function SharedTitle()
    local excluded = ns.Peers.CountExcluded()
    if excluded == 0 then return "Grudge Note: shared lists" end
    return ("Grudge Note: shared lists |cffb0b0b0(%d player%s excluded)|r"):format(excluded,
        excluded == 1 and "" or "s")
end

local function Refresh()
    if not window or not window:IsShown() then return end
    window.title:SetText(mode == "shared" and SharedTitle() or "Grudge Note")
    window.toggle:SetText(mode == "shared" and "My lists" or "Shared lists")
    window.contributors:SetShown(mode == "shared")
    for _, col in ipairs(window.columns) do RefreshColumn(col) end
end

local function CreateWindow()
    local kinds = #ns.KIND_ORDER
    local f = CreateFrame("Frame", "GrudgeNoteListFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(PAD * 2 + kinds * COL_W + (kinds - 1) * COL_GAP, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, f:GetName()) -- Escape closes it

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("TOP", 0, -5)

    f.columns = {}
    for i, kind in ipairs(ns.KIND_ORDER) do
        f.columns[i] = CreateColumn(f, kind, i)
    end

    local settings = W.Button(f, "Settings", 90, function() ns.OpenSettings() end)
    settings:SetPoint("BOTTOMRIGHT", -PAD, 12)

    f.contributors = W.Button(f, "Contributors", 110, function() ns.OpenContributors() end)
    f.contributors:SetPoint("RIGHT", settings, "LEFT", -6, 0)
    W.SetTooltip(f.contributors, "Contributors",
        "Everyone whose list is in your shared marks. Untick a player to hide their marks, "
        .. "for example someone who marks everyone.")

    local import = W.Button(f, "Import", 90, function() ns.OpenImport() end)
    import:SetPoint("BOTTOMLEFT", PAD, 12)
    local export = W.Button(f, "Export", 90, function() ns.OpenExport() end)
    export:SetPoint("LEFT", import, "RIGHT", 6, 0)

    f.toggle = W.Button(f, "Shared lists", 110, function()
        mode = mode == "shared" and "mine" or "shared"
        Refresh()
    end)
    f.toggle:SetPoint("BOTTOM", 0, 12)

    f:SetScript("OnShow", Refresh)
    return f
end

function ns.ToggleListWindow()
    if not ns.db then return end
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
end

ns.On("MARKS_CHANGED", Refresh)
ns.On("PEERS_CHANGED", Refresh)
ns.On("SETTINGS_CHANGED", Refresh) -- sync turned on / off changes the empty text
