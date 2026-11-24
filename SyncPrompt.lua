-- One-time popup asking who to sync lists with: on first install, and after the update
-- that added sync. The answer sets syncGuild / syncFriends; until it's given, sync stays
-- silent (Sync.lua checks ns.SyncPromptAnswered), so nobody shares a list without being asked.
--
-- /gn syncprompt shows it again (testing). Raise PROMPT_VERSION to ask everyone again,
-- e.g. when friends sync ships.

local _, ns = ...
local W = ns.Widgets

local PROMPT_VERSION    = 1
local FRIENDS_AVAILABLE = false -- friends sync is phase 5 (docs/sync-plan.md)
local SHOW_DELAY        = 5     -- seconds after login

local CHOICES = {
    { label = "Guild",           guild = true,  friends = false },
    { label = "Friends",         guild = false, friends = true },
    { label = "Guild + friends", guild = true,  friends = true },
    { label = "No one",          guild = false, friends = false },
}

local TEXT = "Grudge Note can share your marks with other players who use it, and show "
    .. "their marks as |cffd91ae6Shared|r marks. Your own lists are never changed by others."
    .. "\n\nWho do you want to sync with?"
local FOOTER = "Change this any time in Options > AddOns > Grudge Note > Sharing."
local FOOTER_FRIENDS_SOON = "Friends sync comes in a later version: if you pick it now, it "
    .. "starts working then.\n" .. FOOTER

function ns.SyncPromptAnswered()
    return (ns.db.syncPrompt or 0) >= PROMPT_VERSION
end

local frame

local function Describe(on) return on and "|cff40ff40on|r" or "|cffff5555off|r" end

local function Choose(choice)
    ns.db.syncPrompt = PROMPT_VERSION -- first, so the settings below can start syncing
    ns.SetSetting("syncFriends", choice.friends)
    ns.SetSetting("syncGuild", choice.guild)
    frame:Hide()
    ns.Print(("sync with guild %s, with friends %s%s. Change it in Options > Sharing."):format(
        Describe(choice.guild), Describe(choice.friends),
        (choice.friends and not FRIENDS_AVAILABLE) and " (friends: coming soon)" or ""))
end

local function Create()
    local f = CreateFrame("Frame", "GrudgeNoteSyncPrompt", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(440, 236)
    f:SetPoint("CENTER", 0, 120)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.CloseButton then f.CloseButton:Hide() end -- a choice is required

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Grudge Note: sync your lists?")

    local text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 20, -36)
    text:SetWidth(400)
    text:SetJustifyH("LEFT")
    text:SetSpacing(2)
    text:SetText(TEXT)

    local BTN_W, GAP = 190, 10
    for i, choice in ipairs(CHOICES) do
        local label = choice.label
        if choice.friends and not FRIENDS_AVAILABLE then label = label .. " (soon)" end
        local b = W.Button(f, label, BTN_W, function() Choose(choice) end)
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        b:SetPoint("TOPLEFT", text, "BOTTOMLEFT", col * (BTN_W + GAP), -16 - row * 28)
    end

    local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footer:SetPoint("BOTTOMLEFT", 20, 14)
    footer:SetWidth(400)
    footer:SetJustifyH("LEFT")
    footer:SetText(FRIENDS_AVAILABLE and FOOTER or FOOTER_FRIENDS_SOON)
    return f
end

function ns.ShowSyncPrompt()
    frame = frame or Create()
    frame:Show()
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
