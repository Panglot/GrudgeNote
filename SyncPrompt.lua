-- One-time popup asking who to sync lists with: on first install, and after the update
-- that added sync. The answer sets syncGuild / syncFriends; until it's given, sync stays
-- silent (Sync.lua checks ns.SyncPromptAnswered), so nobody shares a list without being asked.
--
-- Closing it with X keeps an earlier answer; with no answer yet, X means "No one".
-- /gn syncprompt shows it again (testing). Raise PROMPT_VERSION to ask everyone again
-- (2: friends sync shipped, so everyone chooses again). Layout changes don't need that.

local _, ns = ...
local W = ns.Widgets

local PROMPT_VERSION = 2
local SHOW_DELAY     = 5 -- seconds after login

local WIDTH, PAD = 440, 20
local CONTENT_W  = WIDTH - 2 * PAD

-- The featured choice, drawn as the big button
local ALL = { label = "All", subtext = "Both guild and friends", guild = true, friends = true }

-- The rest, in one row under it
local CHOICES = {
    { label = "Guild", guild = true, friends = false,
      tooltip = "Only players in your guild." },
    { label = "Friends", guild = false, friends = true,
      tooltip = "In-game and Battle.net friends who have you on their list too." },
    { label = "No one", guild = false, friends = false,
      tooltip = "Don't share your marks and don't receive shared marks." },
}
local NO_ONE = CHOICES[3]

local HELP = "Grudge Note can share your marks with other players who use it, and show "
    .. "their marks as |cffd91ae6Shared|r marks.\n\nYour own lists are never changed by others."
    .. "\n\nFriends: in-game and Battle.net friends who have you on their list too."
    .. "\n\nChange this any time in Options > AddOns > Grudge Note > Sharing."

-- Big button: faded faction crests drawn over the red face. The PvP crest textures have
-- empty space on the right and bottom, so CREST_COORDS crops to the emblem; the emblem
-- still sits high in it, so CREST_Y moves it down to the button's middle.
local ALL_HEIGHT   = 54
local CREST_COORDS = { 0, 0.6875, 0, 0.6875 }
local CREST_Y      = -6
local ALL_STYLE = {
    artInFront = true,
    faceAlpha  = 1,
    artAlpha   = 1,
    art = {
        { texture = "Interface\\TargetingFrame\\UI-PVP-Alliance", texCoord = CREST_COORDS,
          point = "LEFT", x = 10, y = CREST_Y, size = ALL_HEIGHT - 6 },
        { texture = "Interface\\TargetingFrame\\UI-PVP-Horde", texCoord = CREST_COORDS,
          point = "RIGHT", x = -10, y = CREST_Y, size = ALL_HEIGHT - 6 },
    },
}

-- Title bar buttons. The X texture has a thin empty margin (its box is about 6/7 of it);
-- the "?" is a red panel button, whose art fills it. These sizes give both boxes about 22px.
local CLOSE_SIZE = 26
local HELP_SIZE  = 28
local CLOSE_X    = -3 -- moves the X left over the end of the title bar's border, which
                      -- would otherwise show in the gap between the X and the "?"
local HELP_GAP   = 1 -- space to the X; bigger = further apart (the X's margin adds ~2px)
local HELP_Y     = 1 -- y offset from the X's middle, to line the two boxes up
-- panel: same red as the other buttons; static: hover only shows the tooltip;
-- no outline or shadow, so the "?" reads like the X
-- The X's red button art (RedButton-*) has no blank variant (each has a big symbol drawn
-- in), so the "?" is a panel button. Exact match would need our own .tga art.
local HELP_LABEL = { panel = true, static = true, bold = true,
    outline = false, shadow = false, fontSize = 16, labelX = -1, labelY = -1 }

function ns.SyncPromptAnswered()
    return (ns.db.syncPrompt or 0) >= PROMPT_VERSION
end

local frame
local choiceButtons = {} -- choice -> button, to mark the current answer

local function Describe(on) return on and "|cff40ff40on|r" or "|cffff5555off|r" end

local function Choose(choice)
    ns.db.syncPrompt = PROMPT_VERSION -- first, so the settings below can start syncing
    ns.SetSetting("syncFriends", choice.friends)
    ns.SetSetting("syncGuild", choice.guild)
    frame:Hide()
    ns.Print(("sync with guild %s, with friends %s. Change it in Options > Sharing."):format(
        Describe(choice.guild), Describe(choice.friends)))
end

-- X: keeps an earlier answer, otherwise counts as "No one"
local function Dismiss()
    if ns.SyncPromptAnswered() then frame:Hide() else Choose(NO_ONE) end
end

local function IsCurrent(choice)
    return ns.SyncPromptAnswered()
        and choice.guild == (ns.GetSetting("syncGuild") and true or false)
        and choice.friends == (ns.GetSetting("syncFriends") and true or false)
end

local function RefreshSelection()
    for choice, b in pairs(choiceButtons) do b:SetSelected(IsCurrent(choice)) end
end

local function Create()
    local f = CreateFrame("Frame", "GrudgeNoteSyncPrompt", UIParent, "BasicFrameTemplateWithInset")
    f:SetWidth(WIDTH)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local close = f.CloseButton or _G[f:GetName() .. "CloseButton"]
    if close then
        close:SetScript("OnClick", Dismiss)
        close:SetSize(CLOSE_SIZE, CLOSE_SIZE)
        local point, rel, relPoint, x, y = close:GetPoint(1)
        if point then
            close:ClearAllPoints()
            close:SetPoint(point, rel, relPoint, (x or 0) + CLOSE_X, y or 0)
        end
    end

    -- "?" next to the X, with the full explanation on hover
    local help = W.SquareButton(f, "?", HELP_SIZE, nil, HELP_LABEL)
    if close then
        help:SetPoint("RIGHT", close, "LEFT", -HELP_GAP, HELP_Y)
    else
        help:SetPoint("TOPRIGHT", -28, -2)
    end
    W.SetTooltip(help, "What is syncing?", HELP)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Grudge Note: sync your lists?")

    local question = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    question:SetPoint("TOPLEFT", PAD, -40)
    question:SetText("Who do you want to sync with?")

    local all = W.BigButton(f, {
        width = CONTENT_W, height = ALL_HEIGHT,
        text = ALL.label, subtext = ALL.subtext,
        artInFront = ALL_STYLE.artInFront, faceAlpha = ALL_STYLE.faceAlpha,
        artAlpha = ALL_STYLE.artAlpha, art = ALL_STYLE.art,
        onClick = function() Choose(ALL) end,
    })
    all:SetPoint("TOPLEFT", question, "BOTTOMLEFT", 0, -14)
    choiceButtons[ALL] = all

    local GAP = 8
    local btnW = (CONTENT_W - GAP * (#CHOICES - 1)) / #CHOICES
    for i, choice in ipairs(CHOICES) do
        local b = W.Button(f, choice.label, btnW, function() Choose(choice) end)
        b:SetPoint("TOPLEFT", all, "BOTTOMLEFT", (i - 1) * (btnW + GAP), -10)
        W.SetTooltip(b, choice.label, choice.tooltip)
        W.AddSelectedCheck(b)
        choiceButtons[choice] = b
    end

    -- Height from content: question, big button, button row, with their gaps
    f:SetHeight(40 + question:GetStringHeight() + 14 + all:GetHeight() + 10 + 22 + 18)
    return f
end

function ns.ShowSyncPrompt()
    frame = frame or Create()
    frame:Show()
    RefreshSelection()
end

-- Never pops up in combat: waits for it to end
local function ShowWhenSafe()
    if ns.SyncPromptAnswered() then return end
    if InCombatLockdown() then
        local waiting = true
        ns.OnGameEvent("PLAYER_REGEN_ENABLED", function()
            if not waiting then return end
            waiting = false
            ShowWhenSafe()
        end)
        return
    end
    ns.ShowSyncPrompt()
end

local started = false
ns.OnGameEvent("PLAYER_ENTERING_WORLD", function()
    if started or not ns.db then return end
    started = true
    if not ns.SyncPromptAnswered() then C_Timer.After(SHOW_DELAY, ShowWhenSafe) end
end)
