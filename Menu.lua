-- Right-click unit menu entries.

local _, ns = ...

-- tag -> true if the menu only ever opens for other players,
--        false if it can open for NPCs too (unit is then verified as a player)
local MENU_TAGS = {
    MENU_UNIT_ENEMY_PLAYER = true,
    MENU_UNIT_PLAYER       = true,
    MENU_UNIT_FRIEND       = true,
    MENU_UNIT_PARTY        = true,
    MENU_UNIT_RAID_PLAYER  = true,
    MENU_UNIT_BN_FRIEND    = true,
    MENU_UNIT_TARGET       = false,
    MENU_UNIT_FOCUS        = false,
}

-- "Mark as ..." and "Remove mark" entries for `key`. Also used by the nearby list rows.
function ns.AddMarkEntries(root, key)
    local current = ns.GetMark(key)
    for _, kind in ipairs(ns.KIND_ORDER) do
        if current ~= kind then
            local style = ns.STYLES[kind]
            root:CreateButton(("|cff%sMark as %s|r"):format(style.menuColor, style.label), function()
                ns.SetMark(key, kind)
            end)
        end
    end
    if current then
        root:CreateButton("Remove mark", function() ns.SetMark(key, nil) end)
    end
end

local function BuildEntries(root, ctx, isPlayerMenu)
    if not ns.db then return end
    local key = ns.KeyFromMenuContext(ctx, isPlayerMenu)
    if not key then return end

    root:CreateDivider()
    if root.CreateTitle then root:CreateTitle("Grudge Note") end
    ns.AddMarkEntries(root, key)
end

if Menu and Menu.ModifyMenu then
    for tag, isPlayerMenu in pairs(MENU_TAGS) do
        pcall(Menu.ModifyMenu, tag, function(_, root, ctx) BuildEntries(root, ctx, isPlayerMenu) end)
    end
end
