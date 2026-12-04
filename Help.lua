-- "How to use" window, opened from the options panel. Holds the long explanation so the
-- options stay short; the text scrolls, so it can grow. Add a section to SECTIONS.

local _, ns = ...
local W = ns.Widgets

local WIDTH, HEIGHT, PAD = 560, 460, 16
local GOLD = "|cffffd100"

local function Heading(text) return GOLD .. text .. "|r" end

local function Build()
    local kinds = ns.FormatKinds(ns.ColoredLabel, ", ", " or ")
    local sharedKinds = ns.FormatKinds(function(s, kind) return ns.ColoredLabel(ns.GetStyle(kind, true)) end,
        ", ", " and ")
    local SECTIONS = {
        {
            "Mark players as " .. kinds .. " and spot them at a glance: their nameplate, target "
                .. "and focus frame get colored, glowing and tagged with an icon, and their tooltip "
                .. "shows the mark.",
        },
        {
            Heading("How to mark"),
            "- Right-click a player (target, party, raid, friends list, chat name) and pick a mark.",
            "- Or open the lists from the minimap button and type a name (First Second).",
            "- Remove a mark the same way, or with the X in the list window.",
        },
        {
            Heading("Guild and friends sync"),
            "- Everyone in your guild who runs Grudge Note can share their own lists, and so can "
                .. "in-game and Battle.net friends on your faction who have you on their list too. Marks from "
                .. "others show up as Shared, in their own colors: " .. sharedKinds .. ".",
            "- Your own lists are never changed by others, and your own mark always wins.",
            "- If several players marked someone differently, the votes are weighted: Toxic counts 4, "
                .. "Aggressive 2, Friendly 1. The highest total wins, a tie goes to the friendlier mark.",
            "- The list window's \"Shared lists\" button shows all shared marks. Hover a name to see "
                .. "who marked it.",
            "- Someone marking everyone? In the shared lists, click \"Contributors\" and untick them: "
                .. "their marks stop counting for you. Tick them again any time.",
            "- Changes arrive within seconds. If you were offline, you catch up a few seconds after logging in.",
            "- Turn it on or off, or hide shared marks, in the Sharing section of the options.",
        },
        {
            Heading("Nearby lists and sound alerts"),
            "- Two small lists show the enemies and allies around you. Marked players have their "
                .. "icon and glow and come first. Left-click a name to target that player, right-click "
                .. "to mark them, right-click a list's title bar to choose who it shows.",
            "- Turn a list on or off in the options, or Shift-click (enemies) / Ctrl-click (allies) "
                .. "the minimap button. With \"Hide when empty\", an open list hides while nobody is "
                .. "in it and comes back by itself.",
            "- A sound plays when a marked player comes near: one sound per mark for enemies and "
                .. "one for allies. Pick them in the options, with a Test button.",
            "- Players are found through their nameplates (and your target), so turn on enemy and "
                .. "friendly nameplates (V, Shift+V). The nameplate distance is the range.",
            "- Nameplates also go away when you turn the camera from a player. That's why players "
                .. "out of sight stay listed, dimmed, for a while, and coming back into sight then "
                .. "doesn't sound again.",
            "- In combat, and in dungeons, raids and battlegrounds, the game hides names from "
                .. "addons. Players who come near then are added when combat ends.",
            "- In combat the lists are paused (a game rule for buttons that target): you can still "
                .. "click the players they show, but they update, move and resize after combat.",
        },
        {
            Heading("Sharing as text"),
            "- Export in the list window gives a text string you can send to anyone.",
            "- Import pastes one in: Merge adds to your lists, Replace swaps them out.",
        },
        {
            Heading("Slash commands"),
            "/gn  lists   |   " .. ns.FormatKinds(function(_, k) return "/gn " .. k:sub(1, 1) end, ", ")
                .. ", /gn remove  mark your target   |   /gn list   |   /gn config",
            "/gn export, /gn import   |   /gn sync  status, /gn sync on | off | now",
            "/gn nearby, /gn nearby allies  open or close the lists   |   /gn sounds  hear every alert sound",
        },
        {
            "|cff808080In combat or instances the game may hide player names from addons. Marks show up "
                .. "again once the name is readable.|r",
        },
    }
    local parts = {}
    for _, section in ipairs(SECTIONS) do parts[#parts + 1] = table.concat(section, "\n") end

    local f = CreateFrame("Frame", "GrudgeNoteHelpFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("FULLSCREEN_DIALOG") -- above the options panel
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, f:GetName()) -- Escape closes it

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Grudge Note: how to use")

    local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", PAD, -34)
    scroll:SetPoint("BOTTOMRIGHT", -PAD - 22, 44)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - PAD * 2 - 26, 1)
    scroll:SetScrollChild(content)

    local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT")
    text:SetWidth(content:GetWidth())
    text:SetJustifyH("LEFT")
    text:SetSpacing(3)
    text:SetText(table.concat(parts, "\n\n"))
    content:SetHeight(text:GetStringHeight() + 8)

    local close = W.Button(f, "Close", 100, function() f:Hide() end)
    close:SetPoint("BOTTOM", 0, 12)
    return f
end

local frame
function ns.ShowHelp()
    frame = frame or Build()
    frame:Show()
end
