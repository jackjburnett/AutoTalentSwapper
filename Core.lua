local addonName, addon = ...
local popup = "AUTOTALENTSWAPPER_CONFIRM"
local talents = C_ClassTalents
local pending, offered, handled, timer
local inWorld = false
local editing = false
local schedule

local function message(text)
    print("|cff50d7c5AutoTalentSwapper|r  " .. text)
end

local function sameRule(a, b)
    return a and b and a.spec == b.spec and a.key == b.key
        and a.id == b.id and a.mode == b.mode and a.name == b.name and a.prepOnly == b.prepOnly
end

local function dismiss()
    if offered then
        offered = nil
        StaticPopup_Hide(popup)
    end
end

local function isBG(key)
    return key == "bg" or key == "epic"
end

local function locked(target)
    local key = target.key
    if InCombatLockdown() then return "In combat." end
    if UnitIsDeadOrGhost("player") then return "Dead or ghost." end
    if key == "dungeon" then
        if C_ChallengeMode.IsChallengeModeActive() then return "Mythic+ is active." end
        -- Mythic difficulty alone also covers runs without a keystone.
        if target.prepOnly and not C_ChallengeMode.HasSlottedKeystone() then
            return "Waiting for a slotted Mythic+ keystone."
        end
    end
    if isBG(key) then
        local state, match = C_PvP.GetActiveMatchState(), Enum.PvPMatchState
        -- During the countdown, let CanEditTalents make the final decision.
        if state == match.Waiting or state == match.StartUp then return end
        if state == match.Engaged or state == match.PostRound or state == match.Complete then
            return "Battleground preparation has ended."
        end
    end
    if (isBG(key) or key == "arena2" or key == "arena3") and C_PvP.HasMatchStarted() then
        return "PvP match has started."
    end
end

local function selected(target)
    if talents.GetLastSelectedSavedConfigID(target.spec) ~= target.id or talents.GetStarterBuildActive() then
        return false
    end
    -- Another addon may have applied a build without updating the saved selection.
    local active = talents.GetActiveConfigID()
    return active and C_Traits.GenerateImportString(active) == C_Traits.GenerateImportString(target.id)
end

function addon.Status()
    local _, kind = GetInstanceInfo()
    if kind == "none" then
        message("Outside an instance. Your talents will stay as they are.")
        return
    end
    local _, spec = addon.Spec()
    local key = addon.Environment()
    local label = kind or "Unknown"
    for _, env in ipairs(addon.environments) do
        if env.key == key then label = env.label end
    end
    if key == "bg" then
        if C_PvP.IsRatedSoloRBG() or C_PvP.IsSoloRBG() then label = "Blitz"
        elseif C_PvP.IsRatedBattleground() then label = "Rated battleground"
        else label = "Battleground" end
    end
    local target, reason = addon.Target()
    message(table.concat({ spec or "No spec", label, addon.db.mode, target and target.name or "None" }, " / "))
    if not target then
        message(reason or "No loadout assigned.")
        return
    end
    local active = talents.GetActiveConfigID()
    local restriction = locked(target)
    if pending then message("Waiting for a talent swap to finish.")
    elseif restriction then message(restriction)
    elseif not active then message("Talent data is still loading.")
    elseif C_Traits.ConfigHasStagedChanges(active) then message("Unapplied talent changes.")
    elseif C_Traits.GenerateImportString(target.id) == "" then message("Loadout data unavailable.")
    elseif selected(target) then message("Already selected.")
    elseif editing then message("Close the settings panel to check this rule.")
    elseif offered then message("Waiting for confirmation.")
    else
        local allowed, errorText = talents.CanEditTalents()
        message(allowed and "Ready. Use /ats check to retry." or errorText or "Talent changes unavailable.")
    end
end

-- RollbackConfig discards every staged edit. Record the exact changes made by
-- LoadConfig so a later interruption cannot discard a player's newer choices.
local function stagedChanges(configID)
    local changes = {}
    for group, nodes in ipairs({ C_Traits.GetStagedChanges(configID) }) do
        for _, id in ipairs(nodes) do
            local node = C_Traits.GetNodeInfo(configID, id)
            if not node then return end
            local entry = node.activeEntry and node.activeEntry.entryID or 0
            changes[#changes + 1] = table.concat({
                group, id, node.ranksPurchased, node.currentRank, entry,
            }, ":")
        end
    end
    if #changes == 0 then return end
    table.sort(changes)
    return table.concat(changes, ";")
end

local function cleanUpFailure(target)
    if pending ~= target then return end
    if InCombatLockdown() then return end -- Resume on PLAYER_REGEN_ENABLED.
    pending = nil
    local active = target.active
    if addon.Spec() == target.spec and talents.GetActiveConfigID() == active
        and C_Traits.ConfigHasStagedChanges(active) then
        if target.staged and target.staged == stagedChanges(active) and C_Traits.RollbackConfig(active) then
            message(target.failure .. " Undid the pending talent changes.")
        else
            message(target.failure .. " Review the pending changes in Talents.")
        end
    else
        message(target.failure)
    end
    schedule()
end

local function fail(reason)
    local target = pending
    if target.failure then return end
    target.failure = reason or "Swap interrupted."
    -- Let Blizzard finish processing CONFIG_COMMIT_FAILED first.
    C_Timer.After(0, function() cleanUpFailure(target) end)
end

-- The active spec config receives the commit. The saved loadout has its own
-- ID, which Blizzard records separately after the change succeeds.
local function finish(target)
    if pending ~= target or target.failure then return end
    if addon.Spec() ~= target.spec or talents.GetActiveConfigID() ~= target.active then
        pending = nil
        return
    end
    if C_Traits.ConfigHasStagedChanges(target.active) then return end
    local applied = C_Traits.GenerateImportString(target.active)
    if applied == "" or applied ~= target.build then return end

    pending = nil
    talents.UpdateLastSelectedSavedConfigID(target.spec, target.id)
    if target.starter then talents.SetStarterBuildActive(false) end
    local action = target.mode == "auto" and "Automatically switched to " or "Switched to "
    message(action .. "|cffffd100" .. target.name .. "|r.")
    schedule()
end

local function apply(target)
    -- A suggestion may have been open while changing zones, rules or talents.
    if not inWorld or pending or not sameRule(target, addon.Target()) or selected(target) then return end
    local active = talents.GetActiveConfigID()
    local restriction = locked(target)
    if not active or restriction or C_Traits.ConfigHasStagedChanges(active) then
        if target.prepOnly and restriction then handled = nil end
        message(restriction or "Swap skipped. Check for restrictions or unapplied talent changes.")
        return
    end
    local allowed, reason = talents.CanEditTalents()
    if not allowed then
        message(reason)
        return
    end

    target.active = active
    target.starter = talents.GetStarterBuildActive()
    target.build = C_Traits.GenerateImportString(target.id)
    if target.build == "" then
        message("Loadout data is unavailable. Try again with /ats check.")
        return
    end
    pending = target
    local result, err = talents.LoadConfig(target.id, true)
    if pending ~= target then return end
    if result == Enum.LoadConfigResult.Error then
        -- We started without edits. Only unwind changes from this failed call.
        pending = nil
        if talents.GetActiveConfigID() == active and C_Traits.ConfigHasStagedChanges(active) then
            C_Traits.RollbackConfig(active)
        end
        message(err or "WoW could not load " .. target.name .. ".")
        schedule()
        return
    end
    if result == Enum.LoadConfigResult.NoChangesNecessary or result == Enum.LoadConfigResult.Ready then
        finish(target)
    end
    if pending == target then
        target.staged = stagedChanges(active)
        C_Timer.After(10, function()
            if pending == target then
                fail("Could not confirm the switch to " .. target.name .. ".")
            end
        end)
    end
end

StaticPopupDialogs[popup] = {
    text = "Would you like to swap to |cffffd100%s|r?",
    button1 = YES,
    button2 = NO,
    timeout = 0,
    hideOnEscape = true,
    OnAccept = function(_, target)
        if target == offered then
            offered = nil
            apply(target)
        end
    end,
    OnCancel = function() offered = nil end,
}

local function evaluate(retries)
    timer = nil
    if not inWorld or pending or editing then return end
    local target, unavailable = addon.Target()
    local bg = target and isBG(target.key)
    if not target and unavailable then
        local _, kind = GetInstanceInfo()
        bg = kind == "pvp" or (kind ~= "none" and C_PvP.IsBattleground())
    end
    retries = retries or (bg and 10 or 3)
    if not sameRule(target, offered) then dismiss() end
    if not target then
        if bg and unavailable then
            if retries > 0 then schedule(1, retries - 1) else message(unavailable) end
        else
            handled = nil
        end
        return
    end
    if locked(target) then
        if offered and offered.prepOnly then handled = nil end
        dismiss()
        if bg and retries > 0 and C_PvP.GetActiveMatchState() == Enum.PvPMatchState.Inactive then
            schedule(1, retries - 1)
        end
        return
    end
    if sameRule(target, handled) then
        if offered and selected(target) then dismiss() end
        return
    end

    local active = talents.GetActiveConfigID()
    if bg and (not active or C_Traits.GenerateImportString(target.id) == "") then
        if retries > 0 then schedule(1, retries - 1) else message("Battleground loadout data unavailable.") end
        return
    end
    if selected(target) then
        dismiss()
        -- The instance can restore a different build shortly after zoning in.
        if bg and retries > 0 then schedule(1, retries - 1) else handled = target end
        return
    end
    local allowed, reason = talents.CanEditTalents()
    if not active or not allowed then
        if retries > 0 then
            schedule(1, retries - 1)
        elseif reason and reason ~= "" then
            message(reason)
        end
        return
    end
    handled = target
    if C_Traits.ConfigHasStagedChanges(active) then
        message("Swap skipped to preserve unapplied talent changes. Use /ats check when ready.")
    elseif target.mode == "auto" then
        apply(target)
    else
        offered = target
        if not StaticPopup_Show(popup, target.name, nil, target) then
            offered, handled = nil, nil
            if retries > 0 then schedule(1, retries - 1) end
        end
    end
end

-- Coalesce the burst of queue, zone and spec events during loading screens.
schedule = function(delay, retries)
    -- Frequent queue updates must not keep pushing the first check back.
    if timer then return end
    timer = C_Timer.NewTimer(delay or 0.4, function() evaluate(retries) end)
end

function addon.Recheck()
    dismiss()
    handled = nil
    schedule()
end

function addon.SetEditing(value)
    editing = value
    if editing then
        if offered then
            dismiss()
            handled = nil
        end
    else
        schedule()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
local worldEvents = {
    "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_STATE_CHANGED", "PVP_MATCH_ACTIVE",
    "PLAYER_ENTERING_BATTLEGROUND", "PLAYER_JOINED_PVP_MATCH", "ACTIVE_COMBAT_CONFIG_CHANGED",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET", "CHALLENGE_MODE_COMPLETED",
    "CHALLENGE_MODE_KEYSTONE_SLOTTED", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    "PLAYER_SPECIALIZATION_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_ALIVE", "PLAYER_UNGHOST", "TRAIT_CONFIG_LIST_UPDATED",
    "TRAIT_CONFIG_UPDATED", "CONFIG_COMMIT_FAILED",
}

events:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= addonName then return end
        self:UnregisterEvent(event)
        AutoTalentSwapperDB = AutoTalentSwapperDB or { mode = "suggest", rules = {} }
        addon.db = AutoTalentSwapperDB
        addon.SetupSettings()
        for _, name in ipairs(worldEvents) do self:RegisterEvent(name) end
    elseif event == "TRAIT_CONFIG_UPDATED" then
        if pending and arg == pending.active then finish(pending) end
        if offered or (inWorld and C_PvP.IsBattleground() and arg == talents.GetActiveConfigID()) then
            schedule()
        end
        addon.RefreshSettings()
    elseif event == "CONFIG_COMMIT_FAILED" then
        if pending and (arg == pending.active or arg == pending.id) then fail() end
    elseif event == "PLAYER_REGEN_ENABLED" and pending and pending.failure then
        cleanUpFailure(pending)
    elseif event == "CHALLENGE_MODE_KEYSTONE_SLOTTED" then
        schedule(0)
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
        if offered and offered.prepOnly then schedule(0) end
    elseif event == "PLAYER_LEAVING_WORLD" then
        inWorld = false
        if timer then timer:Cancel(); timer = nil end
        dismiss()
    elseif event == "PLAYER_REGEN_DISABLED" or event == "CHALLENGE_MODE_START" then
        if offered then
            dismiss()
            handled = nil
        end
    elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
        if arg ~= "player" then return end
        if pending and pending.spec ~= addon.Spec() then pending = nil end
        addon.RefreshSettings()
        addon.Recheck()
    else
        if event == "PLAYER_ENTERING_WORLD" then
            inWorld = true
            handled = nil
        elseif event == "TRAIT_CONFIG_LIST_UPDATED" then
            addon.RefreshSettings()
        end
        schedule()
    end
end)
