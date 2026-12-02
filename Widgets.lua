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

-- Gold label with a row of checkboxes under it, each bound to its own setting
-- (laid out like W.Choice). opts: label, checks = { { key, label, tooltip }, ... }, width (per box)
function W.CheckboxRow(parent, opts)
    local holder = CreateFrame("Frame", nil, parent)
    local boxW = opts.width or 200
    holder:SetSize(boxW * #opts.checks, 50)

    local label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", 4, 0)
    label:SetText(opts.label)

    local boxes = {}
    for i, check in ipairs(opts.checks) do
        local cb = W.Checkbox(holder, check)
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", (i - 1) * boxW, -18)
        boxes[i] = cb
    end

    function holder:Refresh()
        for _, cb in ipairs(boxes) do cb:Refresh() end
    end
    return holder
end

-- One alert slot: on/off checkbox with a label, a button that opens the sound choices
-- (grouped by family) and a Test button.
-- opts: label, key (on/off setting), soundKey (setting holding the catalog key), onTest()
--   current() (optional): the sound actually used, when it can differ from the setting
function W.SoundSlot(parent, opts)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(600, 28)

    local cb = W.Checkbox(holder, { label = opts.label, key = opts.key })
    cb:SetPoint("LEFT")

    local pick = W.Button(holder, "", 190, nil)
    pick:SetPoint("LEFT", 230, 0)
    pick:SetScript("OnClick", function(self)
        if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
        local function Current() return opts.current and opts.current() or ns.GetSetting(opts.soundKey) end
        -- Picking plays the sound and keeps the menu open, to click through the choices
        local function Radio(parent, label, key)
            parent:CreateRadio(label, function() return Current() == key end, function()
                ns.SetSetting(opts.soundKey, key)
                holder:Refresh()
                opts.onTest()
                return MenuResponse and MenuResponse.Refresh
            end)
        end
        MenuUtil.CreateContextMenu(self, function(_, root)
            for _, family in ipairs(ns.Sounds.FAMILIES) do
                root:CreateTitle(family.label)
                for _, sound in ipairs(ns.Sounds.List()) do
                    if sound.family == family.id then Radio(root, sound.label, sound.key) end
                end
            end
            root:CreateDivider()
            local list = ns.Sounds.More()
            if #list > 0 then
                local more = root:CreateButton(("More game sounds (%d)"):format(#list))
                if more.SetScrollMode then more:SetScrollMode(400) end
                for _, sound in ipairs(list) do Radio(more, sound.label, sound.key) end
            end
        end)
    end)

    local test = W.Button(holder, "Test", 60, function() opts.onTest() end)
    test:SetPoint("LEFT", pick, "RIGHT", 6, 0)

    function holder:Refresh()
        cb:Refresh()
        pick:SetText(ns.Sounds.Label(opts.current and opts.current() or ns.GetSetting(opts.soundKey)))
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

-- Gives button `b` a gold check left of its label (`label`: a FontString, defaults to the
-- button's own text), shown by b:SetSelected(on). Marks the current choice in a group.
-- y nudges it to the label's visual middle (the check sits high in its texture).
function W.AddSelectedCheck(b, label, size, y)
    label = label or b:GetFontString()
    size = size or 16
    local check = b:CreateTexture(nil, "OVERLAY")
    check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    check:SetSize(size, size)
    check:SetPoint("RIGHT", label, "LEFT", 0, y or -1)
    check:Hide()
    function b:SetSelected(on)
        check:SetShown(on and true or false)
    end
end

-- Hover tooltip: a white title and a wrapped body. Hooks, so it adds to existing handlers.
function W.SetTooltip(frame, title, body)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        if body then GameTooltip:AddLine(body, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

-- Small square button with a text label (like "?"). Fits next to a frame's close button.
-- opts (optional):
--   panel   the red panel button (same as W.Button) instead of the game's gold-framed
--           square button--   fontSize, labelX, labelY (nudges the label to the visual middle of the box)
--   bold    the game has no bold font, so the label is drawn a second time 1px to the
--           right, which thickens its strokes
--   outline, shadow  false drops the label's dark outline / drop shadow (both on by default)
--   static  no hover, press or click effects; mouse events like tooltips still work
function W.SquareButton(parent, label, size, onClick, opts)
    opts = opts or {}
    size = size or 20
    local b
    if opts.panel then
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetText("")
        if opts.static then
            -- The template swaps its art to the pressed look in these scripts
            b:SetScript("OnMouseDown", nil)
            b:SetScript("OnMouseUp", nil)
            local hl = b:GetHighlightTexture()
            if hl then hl:SetAlpha(0) end
        end
    else
        b = CreateFrame("Button", nil, parent)
        b:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
        if not opts.static then
            b:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
            b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        end
    end
    b:SetSize(size, size)

    -- Each copy: an outlined layer behind and a plain gold layer in front, so with bold the
    -- outline of one copy never covers the gold of the other
    local layers = {} -- { fontString, xShift }
    local function AddLayer(outline, sublevel, shift)
        local text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetDrawLayer("OVERLAY", sublevel)
        text:SetFont((text:GetFont()), opts.fontSize or 14, outline)
        text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        text:SetText(label)
        layers[#layers + 1] = { text, shift }
    end
    for shift = 0, opts.bold and 1 or 0 do
        if opts.outline ~= false then AddLayer("OUTLINE", 1, shift) end
        AddLayer("", 2, shift)
    end
    if opts.shadow == false then
        for _, layer in ipairs(layers) do layer[1]:SetShadowOffset(0, 0) end
    end
    local x, y = opts.labelX or 0, opts.labelY or 0
    local function Place(dx, dy)
        for _, layer in ipairs(layers) do
            layer[1]:ClearAllPoints()
            layer[1]:SetPoint("CENTER", x + dx + layer[2], y + dy)
        end
    end
    Place(0, 0)
    if not opts.static then
        b:SetScript("OnMouseDown", function() Place(-1, -1) end)
        b:SetScript("OnMouseUp", function() Place(0, 0) end)
        if onClick then b:SetScript("OnClick", onClick) end
    end
    return b
end

-- Standard panel button, only bigger, with a title and an optional line of text under it.
-- opts: width, height, text, subtext, onClick,
--   art = { { texture, texCoord = {l, r, t, b}, point, x, y, size }, ... } drawn behind
--   the button face, or over it with artInFront. faceAlpha (0..1) lets art behind show
--   through the face, artAlpha fades the art,
--   highlightAlpha (strength of the hover tint).
-- b:SetSelected(on) shows a check left of the title (W.AddSelectedCheck).
function W.BigButton(parent, opts)
    local b = W.Button(parent, "", opts.width, opts.onClick)
    b:SetHeight(opts.height or 52)

    -- The template's own textures (face and borders), before any art is added
    local highlight = b:GetHighlightTexture()
    for _, region in ipairs({ b:GetRegions() }) do
        if region:IsObjectType("Texture") and region ~= highlight then
            region:SetAlpha(opts.faceAlpha or 1)
        end
    end

    -- The template's glow is drawn for a 22px button and smears at this size: replace it
    -- with an even tint inside the border
    if highlight then highlight:SetTexture(nil) end
    local tint = b:CreateTexture(nil, "HIGHLIGHT")
    tint:SetPoint("TOPLEFT", 3, -3)
    tint:SetPoint("BOTTOMRIGHT", -3, 3)
    tint:SetColorTexture(1, 1, 1, opts.highlightAlpha or 0.1)
    tint:SetBlendMode("ADD")
    b:SetHighlightTexture(tint)

    for _, a in ipairs(opts.art or {}) do
        -- On top of the face (under the text), or under it to show through a faded face
        local t = opts.artInFront and b:CreateTexture(nil, "ARTWORK")
            or b:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetTexture(a.texture)
        if a.texCoord then t:SetTexCoord(unpack(a.texCoord)) end
        t:SetSize(a.size, a.size)
        t:SetPoint(a.point, a.x or 0, a.y or 0)
        t:SetAlpha(opts.artAlpha or 1)
    end

    local title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetText(opts.text)
    local sub
    if opts.subtext then
        sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        sub:SetText(opts.subtext)
    end

    local function Place(dx, dy)
        title:ClearAllPoints()
        title:SetPoint("CENTER", dx, (sub and 7 or 0) + dy)
        if sub then
            sub:ClearAllPoints()
            sub:SetPoint("TOP", title, "BOTTOM", 0, -3)
        end
    end
    Place(0, 0)
    b:HookScript("OnMouseDown", function() Place(1, -1) end)
    b:HookScript("OnMouseUp", function() Place(0, 0) end)

    -- Not the hover tint: kept on, it pales the face
    W.AddSelectedCheck(b, title, 22, 1)

    return b
end
