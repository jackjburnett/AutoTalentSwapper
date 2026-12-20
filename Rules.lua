local _, addon = ...

addon.environments = {
    { key = "arena2", label = "2v2 Arenas" },
    { key = "arena3", label = "3v3 Arenas & Solo Shuffle" },
    { key = "dungeon", label = "Dungeons & Mythic+" },
    { key = "raid", label = "Raids" },
    { key = "bg", label = "Battlegrounds & Rated" },
    { key = "epic", label = "Epic Battlegrounds" },
    { key = "world", label = "Open World" },
}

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
    if kind == "arena" then
        if C_PvP.IsSoloShuffle() then return "arena3" end
        for i = 1, GetMaxBattlefieldID() do
            local status, _, size = GetBattlefieldStatus(i)
            if status == "active" then
                if size == 2 then return "arena2" end
                if size == 3 then return "arena3" end
            end
        end
        -- The active queue can arrive after PLAYER_ENTERING_WORLD.
    elseif kind == "pvp" then
        if C_PvP.IsRatedBattleground() or C_PvP.IsRatedSoloRBG() then return "bg" end
        if epicMaps[mapID] or (capacity or 0) >= 40 then return "epic" end
        if mapID and mapID > 0 then return "bg" end
    elseif kind == "party" then
        return "dungeon"
    elseif kind == "raid" then
        return "raid"
    elseif kind == "none" then
        return "world"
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

function addon.Target()
    local spec, key = addon.Spec(), addon.Environment()
    if not spec or not key then return end
    local id = addon.Assignment(spec, key)
    if not id then return end

    -- Validate the saved ID against this spec. A deleted loadout must never
    -- silently redirect to a new one with the same name or position.
    for _, option in ipairs(addon.Loadouts(spec)) do
        if option.id == id then
            return { spec = spec, key = key, id = id, name = option.name, mode = addon.db.mode }
        end
    end
end
