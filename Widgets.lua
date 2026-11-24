-- Small self-contained UI factories shared by the list window and the options panel.
-- Built from plain frames so they don't depend on templates that vary between clients.

local _, ns = ...
local W = {}
ns.Widgets = W

local GOLD = { 1, 0.82, 0 }

-- Slider bound to a setting.
-- opts: label, key, min, max, step, format(value) -> string, tooltip
function W.Slider(parent, opts)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(opts.width or 280, 42)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT")
    label:SetText(opts.label)

    local valueText = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    valueText:SetPoint("TOPRIGHT")

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetOrientation("HORIZONTAL")
    slider:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
    slider:SetPoint("RIGHT", holder, "RIGHT")
    slider:SetHeight(18)
    slider:SetHitRectInsets(0, 0, -4, -4)
    slider:SetMinMaxValues(opts.min, opts.max)
    slider:SetValueStep(opts.step)
    slider:SetObeyStepOnDrag(true)
    local THUMB = 32
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    slider:GetThumbTexture():SetSize(THUMB, THUMB)

    -- The thumb's center only travels between THUMB/2 from each end, so the track
    -- (and the fill measured on it) is inset by that much to line up with the knob.
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(0, 0, 0, 0.6)
    track:SetPoint("LEFT", THUMB / 2, 0)
    track:SetPoint("RIGHT", -THUMB / 2, 0)
    track:SetHeight(6)

    local fill = slider:CreateTexture(nil, "BORDER")
    fill:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.75)
    fill:SetPoint("LEFT", track, "LEFT")
    fill:SetHeight(6)

    local function Show(value)
        valueText:SetText(opts.format and opts.format(value) or tostring(value))
        local width = slider:GetWidth() - THUMB
        local pct = (value - opts.min) / (opts.max - opts.min)
        if width > 0 and pct > 0 then
            fill:SetWidth(width * pct)
            fill:Show()
        else
            fill:Hide()
        end
    end

    slider:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value / opts.step + 0.5) * opts.step
        Show(value)
        if not holder.updating then ns.SetSetting(opts.key, value) end
    end)
    slider:SetScript("OnSizeChanged", function() Show(slider:GetValue()) end)

    if opts.tooltip then
        slider:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(opts.label, 1, 1, 1)
            GameTooltip:AddLine(opts.tooltip, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        slider:SetScript("OnLeave", GameTooltip_Hide)
    end

    function holder:Refresh()
        local value = ns.GetSetting(opts.key)
        self.updating = true
        slider:SetValue(value)
        self.updating = false
        Show(value)
    end

    return holder
end

-- Checkbox bound to a setting. opts: label, key, tooltip
function W.Checkbox(parent, opts)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)

    local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
    label:SetText(opts.label)
    if cb.Text then cb.Text:Hide() end

    cb:SetScript("OnClick", function(self)
        ns.SetSetting(opts.key, self:GetChecked() and true or false)
    end)

    if opts.tooltip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(opts.label, 1, 1, 1)
            GameTooltip:AddLine(opts.tooltip, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", GameTooltip_Hide)
    end

    function cb:Refresh()
        self:SetChecked(ns.GetSetting(opts.key) and true or false)
    end

    return cb
end

-- Row of options bound to a setting, exactly one selected (radio buttons).
-- opts: label, key, choices = { { value, label, tooltip }, ... }, width (per option)
function W.Choice(parent, opts)
    local holder = CreateFrame("Frame", nil, parent)
    local optW = opts.width or 150
    holder:SetSize(optW * #opts.choices, 50)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 4, 0)
    label:SetText(opts.label)

    local buttons = {}
    for i, choice in ipairs(opts.choices) do
        local cb = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", (i - 1) * optW, -18)
        if cb.Text then cb.Text:Hide() end
        local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
        text:SetText(choice.label)
        cb:SetScript("OnClick", function()
            ns.SetSetting(opts.key, choice.value)
            holder:Refresh()
        end)
        if choice.tooltip then
            cb:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(choice.label, 1, 1, 1)
                GameTooltip:AddLine(choice.tooltip, nil, nil, nil, true)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", GameTooltip_Hide)
        end
        cb.value = choice.value
        buttons[i] = cb
    end

    function holder:Refresh()
        local current = ns.GetSetting(opts.key)
        for _, cb in ipairs(buttons) do cb:SetChecked(cb.value == current) end
    end

    return holder
end

-- Single-line input with grey placeholder text. onSubmit(text) on Enter.
function W.Input(parent, width, placeholder, onSubmit)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)

    local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText(placeholder)

    local function UpdateHint()
        hint:SetShown(box:GetText() == "" and not box:HasFocus())
    end
    box:HookScript("OnTextChanged", UpdateHint)
    box:HookScript("OnEditFocusGained", UpdateHint)
    box:HookScript("OnEditFocusLost", UpdateHint)

    box:SetScript("OnEnterPressed", function(self) onSubmit(self:GetText()) end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

function W.Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end
