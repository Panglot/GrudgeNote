-- Import / export window: a text box plus mode-specific buttons.

local _, ns = ...
local W = ns.Widgets
local Share = ns.Share

local WIDTH, HEIGHT, PAD = 480, 340, 16
local dialog

local function SetStatus(text, r, g, b)
    dialog.status:SetText(text)
    dialog.status:SetTextColor(r or 1, g or 0.82, b or 0)
end

---------------------------------------------------------------------------
-- Import actions
---------------------------------------------------------------------------
local function Merge()
    local stats = ns.MergeEntries(dialog.parsed)
    local msg = ("import: %d added, %d changed"):format(stats.added, stats.updated)
    if stats.same > 0 then msg = msg .. (", %d already marked"):format(stats.same) end
    if stats.older > 0 then msg = msg .. (", %d skipped (you changed them more recently)"):format(stats.older) end
    ns.Print(msg)
    dialog:Hide()
end

StaticPopupDialogs.PLAYERMARKS_REPLACE = {
    text = "Replace ALL your marks with the %s imported players?\nYour current lists will be cleared.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        ns.ReplaceEntries(dialog.parsed)
        ns.Print(("import: lists replaced (%s)"):format(Share.Describe(dialog.parsed)))
        dialog:Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function Replace()
    StaticPopup_Show("PLAYERMARKS_REPLACE", #dialog.parsed)
end

local function ParseInput()
    local entries, badOrErr = Share.Decode(dialog.edit:GetText())
    dialog.parsed = entries and #entries > 0 and entries or nil
    dialog.merge:SetEnabled(dialog.parsed ~= nil)
    dialog.replace:SetEnabled(dialog.parsed ~= nil)

    if not entries then
        SetStatus(badOrErr, 1, 0.4, 0.4)
    elseif #entries == 0 then
        SetStatus("the string contains no players", 1, 0.4, 0.4)
    else
        local text = "Found " .. Share.Describe(entries)
        if badOrErr > 0 then text = text .. (" (%d unreadable, ignored)"):format(badOrErr) end
        SetStatus(text, 0.4, 1, 0.4)
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateDialog()
    local f = CreateFrame("Frame", "PlayerMarksShareFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    tinsert(UISpecialFrames, f:GetName())

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("TOP", 0, -5)

    f.info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.info:SetPoint("TOPLEFT", PAD, -34)
    f.info:SetPoint("RIGHT", -PAD, 0)
    f.info:SetJustifyH("LEFT")

    local box = CreateFrame("Frame", nil, f)
    box:SetPoint("TOPLEFT", PAD, -56)
    box:SetPoint("BOTTOMRIGHT", -PAD, 66)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)

    local scroll = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)

    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(WIDTH - PAD * 2 - 32)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(0)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        if f.mode == "export" then
            if userInput then -- keep the export text intact
                self:SetText(f.exportText)
                self:HighlightText()
            end
        else
            ParseInput()
        end
    end)
    scroll:SetScrollChild(edit)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() edit:SetFocus() end)
    f.edit = edit

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.status:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -8)
    f.status:SetPoint("RIGHT", -PAD, 0)
    f.status:SetJustifyH("LEFT")

    f.close = W.Button(f, CLOSE, 90, function() f:Hide() end)
    f.close:SetPoint("BOTTOMRIGHT", -PAD, 12)
    f.replace = W.Button(f, "Replace", 90, Replace)
    f.replace:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    f.merge = W.Button(f, "Merge", 90, Merge)
    f.merge:SetPoint("RIGHT", f.replace, "LEFT", -6, 0)

    f.merge:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Merge", 1, 1, 1)
        GameTooltip:AddLine("Adds the imported players to your lists. If a player is on both, the most recent change wins.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    f.merge:SetScript("OnLeave", GameTooltip_Hide)
    f.replace:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Replace", 1, 1, 1)
        GameTooltip:AddLine("Clears your lists and uses only the imported players.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    f.replace:SetScript("OnLeave", GameTooltip_Hide)

    f:SetScript("OnHide", function() StaticPopup_Hide("PLAYERMARKS_REPLACE") end)
    return f
end

local function Open(mode)
    if not ns.db then return end
    dialog = dialog or CreateDialog()
    dialog.mode = mode
    dialog.parsed = nil
    local importing = mode == "import"
    dialog.merge:SetShown(importing)
    dialog.replace:SetShown(importing)

    if importing then
        dialog.title:SetText("PlayerMarks - Import")
        dialog.info:SetText("Paste a PlayerMarks string below (Ctrl+V).")
        dialog.edit:SetText("")
        ParseInput()
        SetStatus("")
    else
        dialog.exportText = Share.Export()
        local total = ns.CountMarks()
        dialog.title:SetText("PlayerMarks - Export")
        dialog.info:SetText("Copy the text below (Ctrl+C) and send it to your friends or guild.")
        dialog.edit:SetText(dialog.exportText)
        SetStatus(("%d player%s exported"):format(total, total == 1 and "" or "s"))
    end

    dialog:Show()
    dialog.edit:SetFocus()
    dialog.edit:HighlightText()
end

function ns.OpenImport() Open("import") end
function ns.OpenExport() Open("export") end
