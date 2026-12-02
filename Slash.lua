-- /gn commands

local _, ns = ...

local function PrintList()
    local n = 0
    for _, kind in ipairs(ns.KIND_ORDER) do
        for _, key in ipairs(ns.GetSortedKeys(kind)) do
            ns.Print(key .. ": " .. ns.STYLES[kind].label)
            n = n + 1
        end
    end
    if n == 0 then ns.Print("list is empty") end
end

-- /gn dev: hidden test and troubleshooting commands (also in docs/dev-notes.md)
local DEV_COMMANDS = {
    "/gn debug  - what the addon sees about your target",
    "/gn apicheck  - API availability, name formats, Battle.net friends",
    "/gn commtest guild | whisper <name> | bnet <tag>  - sync message test (burst, stats)",
    "/gn syncprompt  - show the sync popup",
    "/gn previewshared  - your marks in the shared colors",
    "/gn nearby debug  - nearby events in chat",
    "/gn nearby dump  - who is in the nearby lists",
    "/gn nearby testenemies  - same-faction players count as enemies",
    "/gn sounds find <text> [n]  - play game sounds by name part",
    "/gn sounds names <text>  - list those names",
    "/gn sounds <NAME | id>  - play one game sound",
}

local function PrintDev()
    ns.Print("test commands:")
    for _, line in ipairs(DEV_COMMANDS) do ns.Print("  " .. line) end
end

local function PrintHelp()
    ns.Print("/gn  - show lists")
    ns.Print("/gn " .. ns.FormatKinds(function(_, k) return k:sub(1, 1) end, " | ")
        .. " | remove  - mark / unmark your target")
    ns.Print("/gn list  - print all marks | /gn config  - settings")
    ns.Print("/gn export | /gn import  - share lists as text")
    ns.Print("/gn sync  - sync status | /gn sync on | off | now  (guild)")
    ns.Print("/gn sync friends on | off  - friends sync")
    ns.Print("/gn nearby | nearby allies  - nearby lists | /gn sounds  - hear the alert sounds")
end

-- short aliases for kinds: first letter and full name
local function KindFromArg(arg)
    for _, kind in ipairs(ns.KIND_ORDER) do
        if arg == kind or arg == kind:sub(1, 1) then return kind end
    end
end

SLASH_GRUDGENOTE1 = "/gn"
SLASH_GRUDGENOTE2 = "/grudge"
SlashCmdList.GRUDGENOTE = function(msg)
    if not ns.db then return end
    local arg = (msg or ""):lower():match("^%s*(%S*)")

    if arg == "" or arg == "show" then ns.ToggleListWindow() return end
    if arg == "list" then PrintList() return end
    if arg == "config" or arg == "options" then ns.OpenSettings() return end
    if arg == "help" then PrintHelp() return end
    if arg == "dev" then PrintDev() return end
    if arg == "debug" then ns.DebugUnit("target") return end
    if arg == "apicheck" then ns.ApiCheck() return end
    if arg == "sounds" then ns.Sounds.Command((msg or ""):match("^%s*%S*%s*(.-)%s*$")) return end
    if arg == "nearby" then
        local sub = (msg or ""):lower():match("^%s*%S*%s*(%S*)")
        if sub == "allies" then ns.ToggleNearby("allies")
        elseif not ns.Nearby.DebugCommand(sub) then ns.ToggleNearby("enemies") end
        return
    end
    if arg == "syncprompt" then ns.ShowSyncPrompt() return end -- test: show the sync popup
    if arg == "previewshared" then -- test switch while tuning the shared colors
        local on = not ns.GetSetting("previewSharedColors")
        ns.SetSetting("previewSharedColors", on)
        ns.Print("your marks now use the " .. (on and "SHARED" or "normal") .. " colors (/gn previewshared to switch)")
        return
    end
    if arg == "sync" then
        local sub, third = (msg or ""):lower():match("^%s*%S*%s*(%S*)%s*(%S*)")
        if sub == "friends" and (third == "on" or third == "off") then
            ns.Sync.SetEnabled("friends", third == "on")
        elseif sub == "on" then ns.Sync.SetGuild(true)
        elseif sub == "off" then ns.Sync.SetGuild(false)
        elseif sub == "now" then ns.Sync.Now()
        else ns.Sync.PrintStatus() end
        return
    end
    if arg == "commtest" then
        ns.CommTest((msg or ""):match("^%s*%S*%s*(.-)%s*$")) -- keep the case of names
        return
    end
    if arg == "export" then ns.OpenExport() return end
    if arg == "import" then ns.OpenImport() return end

    local kind = KindFromArg(arg)
    if not kind and arg ~= "remove" then PrintHelp() return end

    local key = ns.KeyForUnit("target")
    if not key then ns.Print("target a player first (name unavailable right now?)") return end
    ns.SetMark(key, kind)
end
