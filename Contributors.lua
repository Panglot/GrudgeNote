-- Contributors window: everyone whose list is in your shared marks, with a checkbox each.
-- Unticking a player excludes their list (Peers.SetExcluded): it keeps syncing, but its
-- marks no longer count, so one player marking everyone can't flood the shared lists.
-- Most marks first, so such a player is at the top.

local _, ns = ...
local W = ns.Widgets
local Peers = ns.Peers

local WIDTH, HEIGHT, PAD = 620, 400, 16
local ROW_H = 24
-- Column x positions inside a row (checkbox at 0)
local NAME_X    = 28
local COUNT_X   = 200 -- first kind count; one column per kind, COUNT_W apart
local COUNT_W   = 74
local UPDATED_X = COUNT_X + #ns.KIND_ORDER * COUNT_W + 12

local window

-- Contributors as { owner, copy, counts, total }, most marks first
local function SortedContributors()
    local list = {}
    for owner, copy in Peers.Each() do
        list[#list + 1] = { owner = owner, copy = copy, counts = Peers.CountByKind(copy),
            total = Peers.CountMarks(copy) }
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return tostring(a.copy.name):lower() < tostring(b.copy.name):lower()
    end)
    return list
end

local function Via(copy)
    local via = {}
    for c in pairs(copy.via) do via[#via + 1] = c end
    table.sort(via)
    return table.concat(via, " + ")
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function ShowRowTooltip(row)
    local c = row.item
    if not c then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:SetText(ns.DisplayName(c.copy.name or "?"), 1, 1, 1)
    GameTooltip:AddLine(("%d marks, shared through %s"):format(c.total, Via(c.copy)), nil, nil, nil, true)
    if c.copy.relayed then
        GameTooltip:AddLine("Passed on by another player, the owner wasn't online with you.", nil, nil, nil, true)
    end
    GameTooltip:AddLine(Peers.IsExcluded(c.owner)
        and "Excluded: their marks don't count in your shared lists. Tick to include them again."
        or "Untick to hide their marks from your shared lists.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function CreateRow(content, index)
    local row = CreateFrame("Frame", nil, content)
    row:SetSize(content:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_H)
    row:EnableMouse(true)

    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.08)
    hover:Hide()

    row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.check:SetSize(24, 24)
    row.check:SetPoint("LEFT", 2, 0)
    if row.check.Text then row.check.Text:Hide() end
    row.check:SetScript("OnClick", function(self)
        if row.item then Peers.SetExcluded(row.item.owner, not self:GetChecked()) end
    end)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", NAME_X, 0)
    row.name:SetWidth(COUNT_X - NAME_X - 6)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)

    row.counts = {}
    for i in ipairs(ns.KIND_ORDER) do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("LEFT", COUNT_X + (i - 1) * COUNT_W, 0)
        fs:SetWidth(COUNT_W - 8)
        fs:SetJustifyH("RIGHT")
        row.counts[i] = fs
    end

    row.updated = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.updated:SetPoint("LEFT", UPDATED_X, 0)
    row.updated:SetPoint("RIGHT", -4, 0)
    row.updated:SetJustifyH("LEFT")
    row.updated:SetWordWrap(false)

    local function Enter() hover:Show() ShowRowTooltip(row) end
    local function Leave() hover:Hide() GameTooltip:Hide() end
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    row.check:HookScript("OnEnter", Enter)
    row.check:HookScript("OnLeave", Leave)
    return row
end

-- Excluded rows are dimmed, so the state reads at a glance
local function FillRow(row, item)
    row.item = item
    local included = not Peers.IsExcluded(item.owner)
    row.check:SetChecked(included)
    row.name:SetText(ns.DisplayName(item.copy.name or "?"))
    for i, kind in ipairs(ns.KIND_ORDER) do
        local n = item.counts[kind] or 0
        row.counts[i]:SetText(n)
        local color = n > 0 and ns.GetStyle(kind, true).text or { 0.5, 0.5, 0.5 }
        row.counts[i]:SetTextColor(color[1], color[2], color[3])
    end
    row.updated:SetText(ns.FormatAgo(item.copy.seen) .. (item.copy.relayed and ", passed on" or ""))
    local alpha = included and 1 or 0.45
    row.name:SetAlpha(alpha)
    row.updated:SetAlpha(alpha)
    for _, fs in ipairs(row.counts) do fs:SetAlpha(alpha) end
    row:Show()
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Refresh()
    if not window or not window:IsShown() then return end
    local items = SortedContributors()
    for i, item in ipairs(items) do
        window.rows[i] = window.rows[i] or CreateRow(window.content, i)
        FillRow(window.rows[i], item)
    end
    for i = #items + 1, #window.rows do
        window.rows[i].item = nil
        window.rows[i]:Hide()
    end
    window.content:SetHeight(math.max(1, #items * ROW_H))
    window.empty:SetShown(#items == 0)
    local excluded = Peers.CountExcluded()
    window.status:SetText(("%d player%s share%s a list with you%s"):format(#items, #items == 1 and "" or "s",
        #items == 1 and "s" or "", excluded > 0 and (", " .. excluded .. " excluded") or ""))
end

local function CreateHeader(parent, text, x, width, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", x, 0)
    if width then
        fs:SetWidth(width)
        fs:SetJustifyH("RIGHT")
    end
    fs:SetText(text)
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    return fs
end

local function CreateWindow()
    local f = CreateFrame("Frame", "GrudgeNoteContributorsFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER", 0, 20)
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
    f.title:SetText("Grudge Note: shared list contributors")

    local info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", PAD, -34)
    info:SetPoint("RIGHT", -PAD, 0)
    info:SetJustifyH("LEFT")
    info:SetText("Untick a player to hide their marks from your shared lists, for example someone "
        .. "who marks everyone. Their list keeps syncing, so you can tick them again any time.")

    -- Column headers, lined up with the row contents (rows start 4 px inside the box)
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", PAD + 4, -70)
    header:SetSize(WIDTH - PAD * 2 - 28, 14)
    CreateHeader(header, "Player", NAME_X)
    for i, kind in ipairs(ns.KIND_ORDER) do
        CreateHeader(header, ns.STYLES[kind].label, COUNT_X + (i - 1) * COUNT_W, COUNT_W - 8,
            ns.GetStyle(kind, true).text)
    end
    CreateHeader(header, "Updated", UPDATED_X)

    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", PAD, -88)
    box:SetPoint("BOTTOMRIGHT", -PAD, 64)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)

    local scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    f.content = CreateFrame("Frame", nil, scroll)
    f.content:SetSize(WIDTH - PAD * 2 - 28, 1)
    scroll:SetScrollChild(f.content)
    f.rows = {}

    f.empty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    f.empty:SetPoint("TOP", 0, -14)
    f.empty:SetText("No shared lists yet.")

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.status:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -8)
    f.status:SetJustifyH("LEFT")

    local all = W.Button(f, "Include all", 100, Peers.IncludeAll)
    all:SetPoint("BOTTOMLEFT", PAD, 12)
    local close = W.Button(f, CLOSE, 90, function() f:Hide() end)
    close:SetPoint("BOTTOMRIGHT", -PAD, 12)

    f:SetScript("OnShow", Refresh)
    return f
end

function ns.OpenContributors()
    if not ns.db then return end
    window = window or CreateWindow()
    window:Show()
    window:Raise()
    Refresh()
end

ns.On("PEERS_CHANGED", Refresh)
