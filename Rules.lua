local _, addon = ...

addon.environments = {
    { key = "dungeon", label = "Dungeons" },
    { key = "raid", label = "Raids" },
    { key = "arena2", label = "2v2 Arenas" },
    { key = "arena3", label = "3v3 Arenas" },
    { key = "shuffle", label = "Solo Shuffle" },
    { key = "bg", label = "Battlegrounds" },
    { key = "blitz", label = "RBG Blitz" },
    { key = "epic", label = "Epic Battlegrounds" },
}

addon.basicEnvironments = {
    addon.environments[1], -- Dungeons
    addon.environments[2], -- Raids
    { key = "arenas", label = "Arenas" },
    { key = "battlegrounds", label = "Battlegrounds" },
}

local groups = {
    arena2 = "arenas", arena3 = "arenas", shuffle = "arenas",
    bg = "battlegrounds", blitz = "battlegrounds", epic = "battlegrounds",
}

function addon.InitializeRules(db)
    if db.advanced ~= nil then return end
    -- Preserve the behaviour of existing individual PvP or Mythic+ rules.
    db.advanced = false
    for _, rules in pairs(db.rules) do
        if rules.dungeonPrepOnly then db.advanced = true; return end
        for key in pairs(groups) do
            if rules[key] then db.advanced = true; return end
        end
    end
end

function addon.RuleKey(key)
    if addon.db.advanced then return key end
    return groups[key] or key
end

-- GetInstanceInfo returns map instance IDs, distinct from UI map IDs.
local epicMaps = {
    [30] = true,   -- Alterac Valley
    [628] = true,  -- Isle of Conquest
    [1191] = true, -- Ashran
    [2118] = true, -- Battle for Wintergrasp
    [2799] = true, -- Slayer's Rise
}

function addon.Environment()
    local _, kind, _, _, capacity, _, _, mapID = GetInstanceInfo()
    -- PvP flags can linger briefly after leaving a match.
    if kind == "none" then return end
    local battleground = C_PvP.IsBattleground()
    if battleground or kind == "pvp" or kind == "arena" then
        -- Blitz can also be flagged as a rated battleground.
        if C_PvP.IsRatedSoloRBG() or C_PvP.IsSoloRBG() then return "blitz" end
        if C_PvP.IsRatedBattleground() then return "bg" end
        if battleground or kind == "pvp" then
            if epicMaps[mapID] or (capacity or 0) >= 40 then return "epic" end
            if mapID and mapID > 0 then return "bg" end
            return
        end
    end
    if kind == "arena" then
        if C_PvP.IsSoloShuffle() or C_PvP.IsRatedSoloShuffle() then return "shuffle" end
        for i = 1, GetMaxBattlefieldID() do
            local status, _, size = GetBattlefieldStatus(i)
            if status == "active" then
                if size == 2 then return "arena2" end
                if size == 3 then return "arena3" end
            end
        end
        -- The active queue can arrive after PLAYER_ENTERING_WORLD.
    elseif kind == "party" then
        return "dungeon"
    elseif kind == "raid" then
        return "raid"
    end
end

function addon.Spec()
    local index = C_SpecializationInfo.GetSpecialization()
    if index and index > 0 then
        local id, name = C_SpecializationInfo.GetSpecializationInfo(index)
        if id and id > 0 then return id, name end
    end
end

function addon.Loadouts(spec)
    local options = {}
    if spec then
        for _, id in ipairs(C_ClassTalents.GetConfigIDsBySpecID(spec)) do
            local info = C_Traits.GetConfigInfo(id)
            if info and info.name and info.name ~= "" then
                options[#options + 1] = { id = id, name = info.name }
            end
        end
    end
    return options
end

function addon.Assignment(spec, key)
    local rules = addon.db.rules[spec]
    return rules and rules[key]
end

function addon.HasMixedAssignments(spec, key)
    local rules = addon.db.rules[spec]
    if not rules or addon.db.advanced then return false end

    local first
    for member, group in pairs(groups) do
        if group == key then
            -- None is a choice too, including when it's the first one checked.
            local id = rules[member] or 0
            if first ~= nil and id ~= first then return true end
            first = id
        end
    end
    return false
end

function addon.SetAssignment(spec, key, id)
    local rules = addon.db.rules[spec] or {}
    addon.db.rules[spec] = rules
    rules[key] = id

    -- Only a deliberate group selection replaces individual choices.
    -- Selecting None passes nil and clears the same assignments.
    if not addon.db.advanced then
        for member, group in pairs(groups) do
            if group == key then rules[member] = id end
        end
    end
end

function addon.Target()
    local spec, key = addon.Spec(), addon.Environment()
    if not spec or not key then return nil, "No specialization or supported environment detected." end
    -- Keep the real activity for match restrictions, even with a shared loadout.
    local id = addon.Assignment(spec, addon.RuleKey(key))
    if not id then return end

    -- Validate the saved ID against this spec. A deleted loadout must never
    -- silently redirect to a new one with the same name or position.
    for _, option in ipairs(addon.Loadouts(spec)) do
        if option.id == id then
            return {
                spec = spec, key = key, id = id, name = option.name, mode = addon.db.mode,
                prepOnly = addon.db.advanced and key == "dungeon" and addon.db.rules[spec].dungeonPrepOnly == true,
            }
        end
    end
    return nil, "Assigned loadout is unavailable."
end
