-- Window with one column per mark kind: add-by-name input + scrollable list with remove buttons.

local _, ns = ...
local W = ns.Widgets

local COL_W, COL_GAP, PAD = 240, 16, 14
local ROW_H = 20
local HEIGHT = 420
local REMOVE_TEXTURE = "Interface\\Buttons\\UI-StopButton"

local window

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

    row:SetScript("OnEnter", function() hover:Show() end)
    row:SetScript("OnLeave", function() hover:Hide() end)
    return row
end

---------------------------------------------------------------------------
-- Columns
---------------------------------------------------------------------------
local function RefreshColumn(col)
    local keys = ns.GetSortedKeys(col.kind)
    for i, key in ipairs(keys) do
        local row = col.rows[i] or CreateRow(col, i)
        col.rows[i] = row
        row.key = key
        row.text:SetText(FormatKey(key))
        row:Show()
    end
    for i = #keys + 1, #col.rows do
        col.rows[i].key = nil
        col.rows[i]:Hide()
    end
    col.content:SetHeight(math.max(1, #keys * ROW_H))
    col.header:SetText(("%s |cffb0b0b0(%d)|r"):format(ns.STYLES[col.kind].label, #keys))
    col.empty:SetShown(#keys == 0)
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
    input = W.Input(col, COL_W - 66, "Name or Name-Realm", Submit)
    input:SetPoint("TOPLEFT", col.header, "BOTTOMLEFT", 6, -10)
    local add = W.Button(col, "Add", 54, Submit)
    add:SetPoint("LEFT", input, "RIGHT", 6, 0)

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
    col.empty:SetText("No players yet.\nRight-click a player to mark them.")

    return col
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Refresh()
    if not window or not window:IsShown() then return end
    for _, col in ipairs(window.columns) do RefreshColumn(col) end
end

local function CreateWindow()
    local kinds = #ns.KIND_ORDER
    local f = CreateFrame("Frame", "PlayerMarksListFrame", UIParent, "BasicFrameTemplateWithInset")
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

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("PlayerMarks")

    f.columns = {}
    for i, kind in ipairs(ns.KIND_ORDER) do
        f.columns[i] = CreateColumn(f, kind, i)
    end

    local settings = W.Button(f, "Settings", 90, function() ns.OpenSettings() end)
    settings:SetPoint("BOTTOMRIGHT", -PAD, 12)

    local import = W.Button(f, "Import", 90, function() ns.OpenImport() end)
    import:SetPoint("BOTTOMLEFT", PAD, 12)
    local export = W.Button(f, "Export", 90, function() ns.OpenExport() end)
    export:SetPoint("LEFT", import, "RIGHT", 6, 0)

    f:SetScript("OnShow", Refresh)
    return f
end

function ns.ToggleListWindow()
    if not ns.db then return end
    window = window or CreateWindow()
    window:SetShown(not window:IsShown())
end

ns.On("MARKS_CHANGED", Refresh)
