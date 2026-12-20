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
        and a.id == b.id and a.mode == b.mode and a.name == b.name
end

local function dismiss()
    if offered then
        offered = nil
        StaticPopup_Hide(popup)
    end
end

local function locked(key)
    if InCombatLockdown() or UnitIsDeadOrGhost("player") then return true end
    if key == "dungeon" then return C_ChallengeMode.IsChallengeModeActive() end
    if key == "arena2" or key == "arena3" or key == "bg" or key == "epic" then
        return C_PvP.HasMatchStarted()
    end
    return false
end

local function selected(target)
    if talents.GetLastSelectedSavedConfigID(target.spec) ~= target.id or talents.GetStarterBuildActive() then
        return false
    end
    -- Another addon may have applied a build without updating the saved selection.
    local active = talents.GetActiveConfigID()
    return active and C_Traits.GenerateImportString(active) == C_Traits.GenerateImportString(target.id)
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
    if not active or locked(target.key) or C_Traits.ConfigHasStagedChanges(active) then
        message("Swap skipped. Check for restrictions or unapplied talent changes.")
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
    local target = addon.Target()
    if not sameRule(target, offered) then dismiss() end
    if not target then
        handled = nil
        return
    end
    if locked(target.key) then
        dismiss()
        return
    end
    if selected(target) then
        dismiss()
        handled = target
        return
    end
    if sameRule(target, handled) then return end

    local active = talents.GetActiveConfigID()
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
    if timer then timer:Cancel() end
    timer = C_Timer.NewTimer(delay or 0.4, function() evaluate(retries or 3) end)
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
    "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_STATE_CHANGED",
    "CHALLENGE_MODE_START", "CHALLENGE_MODE_RESET", "CHALLENGE_MODE_COMPLETED",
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
        if offered then schedule() end
        addon.RefreshSettings()
    elseif event == "CONFIG_COMMIT_FAILED" then
        if pending and (arg == pending.active or arg == pending.id) then fail() end
    elseif event == "PLAYER_REGEN_ENABLED" and pending and pending.failure then
        cleanUpFailure(pending)
    elseif event == "PLAYER_LEAVING_WORLD" then
        inWorld = false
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
