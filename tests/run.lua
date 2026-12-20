-- Run with Lua 5.1 from the repository root. The addon itself needs no libraries.
local addon, state, events, panel, shortcut, popup, advanced, prepOnly
local menus, timers, messages, labels = {}, {}, {}, {}
local log = print
local checks = 0
local function check(condition, description)
    assert(condition, description)
    checks = checks + 1
end

function print(line) messages[#messages + 1] = line end
function GetInstanceInfo()
    return "Zone", state.kind, 0, "", state.capacity, nil, nil, state.map
end
function GetMaxBattlefieldID() return 2 end
function GetBattlefieldStatus(i)
    if i == 1 then return "queued", "Arena", 3 end
    if state.queuedOnly then return "queued", "Battleground", 0 end
    return "active", "Arena", state.size
end
function InCombatLockdown() return state.combat end
function UnitIsDeadOrGhost() return state.dead end
C_PvP = {
    IsBattleground = function() return state.battleground or state.kind == "pvp" end,
    IsRatedBattleground = function() return state.rated end,
    IsRatedSoloRBG = function() return state.blitz end,
    IsSoloRBG = function() return state.soloRBG end,
    IsSoloShuffle = function() return state.shuffle end,
    IsRatedSoloShuffle = function() return state.ratedShuffle end,
    GetActiveMatchState = function() return state.matchState or (state.started and 3 or 2) end,
    HasMatchStarted = function() return state.started end,
}
C_ChallengeMode = {
    IsChallengeModeActive = function() return state.key end,
    HasSlottedKeystone = function() return state.slotted == true end,
}
function UnitClass(unit)
    assert(unit == "player")
    return "Mage", "MAGE", 8
end
local mageSpecs = { "Arcane", "Fire", "Frost" }
C_SpecializationInfo = {
    GetNumSpecializationsForClassID = function(classID)
        assert(classID == 8)
        return #mageSpecs
    end,
    GetSpecialization = function() return state.spec - 61 end,
    GetSpecializationInfo = function(index)
        return index + 61, assert(mageSpecs[index])
    end,
}
local result = { Error = 0, NoChangesNecessary = 1, LoadInProgress = 2, Ready = 3 }
local match = { Inactive = 0, Waiting = 1, StartUp = 2, Engaged = 3, PostRound = 4, Complete = 5 }
Enum = { LoadConfigResult = result, PvPMatchState = match }
C_ClassTalents = {
    GetActiveConfigID = function() return state.active or 100 end,
    GetConfigIDsBySpecID = function(spec)
        if spec == 64 then return state.ids end
        if spec == 63 then return { 13 } end
        return {}
    end,
    GetLastSelectedSavedConfigID = function() return state.selected end,
    GetStarterBuildActive = function() return state.starter end,
    SetStarterBuildActive = function(value) state.starter = value end,
    CanEditTalents = function() return not state.blocked, "Blocked" end,
    LoadConfig = function(id, autoApply)
        assert(autoApply)
        state.calls = state.calls + 1
        state.request = id
        if state.result == result.Error or state.stageOnLoad then state.staged = true end
        return state.result, "Load failed"
    end,
    UpdateLastSelectedSavedConfigID = function(spec, id)
        assert(spec == state.spec)
        state.selected = id
    end,
}
C_Traits = {
    GetConfigInfo = function(id) return { name = "Set " .. id } end,
    ConfigHasStagedChanges = function() return state.staged end,
    GetStagedChanges = function(id)
        assert(id == 100)
        if state.staged then return state.nodes or { 5, 6 }, { 7 }, { 8 } end
    end,
    GetNodeInfo = function(_, id)
        local rank = id == 5 and state.rank or 1
        return { ranksPurchased = rank, currentRank = rank,
            activeEntry = { entryID = id == 8 and state.choice or id } }
    end,
    RollbackConfig = function(id)
        assert(id == 100 and not state.combat)
        state.rollbacks = (state.rollbacks or 0) + 1
        state.staged = false
        return true
    end,
    GenerateImportString = function(id) return "build" .. (id == 100 and state.applied or id) end,
}

local function noop() end
C_Timer = {}
function C_Timer.NewTimer(delay, fn)
    local timer = { callback = fn, delay = delay, Cancel = function(self) self.cancelled = true end }
    timers[#timers + 1] = timer
    return timer
end
C_Timer.After = C_Timer.NewTimer
local function tick()
    local due = timers
    timers = {}
    for _, t in ipairs(due) do
        if not t.cancelled then
            if t.delay == 10 then state.timeout = t.callback else t.callback() end
        end
    end
end

StaticPopupDialogs, SlashCmdList, YES, NO = {}, {}, "Yes", "No"
function StaticPopup_Show(id, name, _, data)
    popup = { dialog = StaticPopupDialogs[id], data = data, name = name }
    return popup
end
function StaticPopup_Hide() popup = nil end
local function answer(yes)
    local p = popup
    popup = nil
    if yes then p.dialog.OnAccept(nil, p.data) else p.dialog.OnCancel() end
end

local widget = {
    RegisterEvent = noop, UnregisterEvent = noop, SetPoint = noop, SetSize = noop,
    ClearAllPoints = noop,
    SetShown = function(self, shown) self.shown = shown end,
    SetJustifyH = noop, SetDefaultText = noop, SetScrollMode = noop,
    SetEnabled = function(self, enabled) self.enabled = enabled end,
    SetChecked = function(self, checked) self.checked = checked end,
    GetChecked = function(self) return self.checked end,
    SetText = function(self, text) self.text = text end,
    SetScript = function(self, name, fn) self[name] = fn end,
    IsVisible = function(self) return self.shown end,
    Hide = function(self) self.shown = false; if self.OnHide then self.OnHide() end end,
    CreateFontString = function()
        local label = CreateFrame("Label")
        labels[#labels + 1] = label
        return label
    end,
    SetupMenu = function(self, fn) self.generate = fn end,
    SetSelectionText = function(self, fn) self.selectionText = fn end,
    GenerateMenu = function(self)
        self.items, self.current = {}, nil
        self.generate(self, self)
        self.display = self.selectionText and self.selectionText() or self.current
    end,
    CreateRadio = function(self, label, selected, choose, id)
        self.items[label] = function()
            choose(id)
            self:GenerateMenu()
        end
        if selected(id) then self.current = label end
        return self
    end,
}
function CreateFrame(kind)
    local frame = setmetatable({ shown = true }, { __index = widget })
    if not events then events = frame end
    if kind == "DropdownButton" then menus[#menus + 1] = frame end
    if kind == "CheckButton" then
        if not advanced then advanced = frame else prepOnly = frame end
    end
    if kind == "Button" then shortcut = frame end
    return frame
end
Settings = {
    RegisterCanvasLayoutCategory = function(frame, title)
        panel = frame
        return { GetID = function() return title end }
    end,
    RegisterAddOnCategory = noop,
    OpenToCategory = function(title)
        assert(title == "AutoTalentSwapper")
        panel.shown = true
        panel:OnShow()
    end,
}
PlayerSpellsFrame = { TalentsFrame = {} }
EventUtil = { ContinueOnAddOnLoaded = function(_, fn) fn() end }
local function fire(event, arg) events:OnEvent(event, arg) end
local function enter(kind)
    state.kind = kind
    fire("PLAYER_ENTERING_WORLD")
    tick()
end
local function togglePrepOnly()
    assert(prepOnly.enabled ~= false)
    prepOnly:SetChecked(not prepOnly:GetChecked())
    prepOnly:OnClick()
end
local function toggleAdvanced()
    assert(advanced.enabled ~= false)
    advanced:SetChecked(not advanced:GetChecked())
    advanced:OnClick()
end

addon = {}
local metadata = {}
C_AddOns = {
    GetAddOnMetadata = function(name, field)
        assert(name == "AutoTalentSwapper")
        return metadata[field]
    end,
}
state = { spec = 64, ids = { 11, 12 }, applied = 11, selected = 11, calls = 0, result = result.LoadInProgress }
for file in io.lines("AutoTalentSwapper.toc") do
    file = file:gsub("%s+$", "")
    local field, value = file:match("^## ([%w%-]+): (.+)$")
    if field then metadata[field] = value end
    if file:match("%.lua$") then
        assert(loadfile(file))("AutoTalentSwapper", addon)
    end
end
AutoTalentSwapperDB = { mode = "suggest", rules = {
    [62] = { arena3 = 17, shuffle = 18, bg = 17, blitz = 18 },
    [64] = { arena3 = 12, bg = 12 },
} }
fire("ADDON_LOADED", "AutoTalentSwapper")
local fresh = { rules = {} }
addon.InitializeRules(fresh)
check(fresh.advanced == false, "new characters start in basic mode")
local grouped = { rules = { [64] = { dungeon = 12, raid = 11, arenas = 12, battlegrounds = 11 } } }
addon.InitializeRules(grouped)
check(grouped.advanced == false, "shared and grouped assignments do not activate advanced mode")
for _, key in ipairs({ "arena2", "arena3", "shuffle", "bg", "blitz", "epic", "dungeonPrepOnly" }) do
    local legacy = { rules = { [63] = { [key] = key == "dungeonPrepOnly" and true or 13 } } }
    addon.InitializeRules(legacy)
    check(legacy.advanced == true, "preserve existing advanced rule on an inactive spec: " .. key)
    legacy.advanced = false
    addon.InitializeRules(legacy)
    check(legacy.advanced == false, "preserve an explicit basic selection despite " .. key)
end
fresh.advanced = true
addon.InitializeRules(fresh)
check(fresh.advanced == true, "preserve advanced mode even without assignments")
check(metadata.Author == "Karvel", "TOC author")
check(labels[2].text == "by Karvel", "show only the short author byline")
check(not addon.Assignment(64, "shuffle"), "existing 3v3 choice does not set Solo Shuffle")
check(addon.Assignment(62, "shuffle") == 18, "preserve an explicit Solo Shuffle choice")
check(not addon.Assignment(64, "blitz"), "existing Battlegrounds choice does not set RBG Blitz")
check(addon.Assignment(62, "blitz") == 18, "preserve an explicit RBG Blitz choice")
enter("party")
check(not popup and state.calls == 0, "None by default")
shortcut:OnClick()
check(panel.shown and #menus == 10 and menus[1].current == "Suggest", "settings shortcut and defaults")
check(addon.db.advanced and advanced:GetChecked() and prepOnly.shown, "existing PvP assignments open advanced settings")
local specs, dungeon = menus[2], menus[3]
local keys = { "dungeon", "raid", "arena2", "arena3", "shuffle", "bg", "blitz", "epic" }
local names = { "Dungeons", "Raids", "2v2 Arenas", "3v3 Arenas", "Solo Shuffle", "Battlegrounds", "RBG Blitz", "Epic Battlegrounds" }
for i, env in ipairs(addon.environments) do
    check(env.key == keys[i] and env.label == names[i], "environment label and order " .. i)
end
check(specs.current == "Frost (active)" and specs.items.Fire, "defaults to active specialization")
check(prepOnly and not prepOnly:GetChecked(), "dungeon preparation restriction is opt-in")
check(menus[6].current == "Set 12" and menus[7].current == "None", "3v3 stays assigned while Shuffle starts at None")
check(menus[8].current == "Set 12" and menus[9].current == "None", "Battlegrounds stays assigned while Blitz starts at None")
for i = 3, 10 do
    if i ~= 6 and i ~= 8 then check(menus[i].current == "None", "unassigned dropdown " .. i) end
    menus[i].items["Set 12"]()
end
specs.items.Fire()
for i = 3, 10 do
    local menu = menus[i]
    check(menu.current == "None" and menu.items["Set 13"] and not menu.items["Set 12"],
        "only inactive specialization loadouts in dropdown " .. i)
end
dungeon.items["Set 13"]()
fire("TRAIT_CONFIG_LIST_UPDATED")
check(specs.current == "Fire" and dungeon.current == "Set 13", "keep edited specialization on refresh")
check(addon.Assignment(63, "dungeon") == 13 and addon.Assignment(64, "dungeon") == 12,
    "save inactive assignment independently")
dungeon.items.None()
check(not addon.Assignment(63, "dungeon") and addon.Assignment(64, "dungeon") == 12,
    "None only clears the edited specialization")
dungeon.items["Set 13"]()
local target = addon.Target()
check(state.spec == 64 and addon.Spec() == 64 and state.calls == 0, "editing never changes active specialization")
check(target.spec == 64 and target.id == 12, "only active specialization determines the target")
panel:Hide()
shortcut:OnClick()
check(specs.current == "Frost (active)" and dungeon.current == "Set 12" and not dungeon.items["Set 13"],
    "reopening the panel restores active specialization")
specs.items.Fire()
check(dungeon.current == "Set 13", "inactive specialization assignment persists after reopening")
togglePrepOnly()
check(addon.db.rules[63].dungeonPrepOnly and not addon.db.rules[64].dungeonPrepOnly,
    "preparation restriction is stored only for the edited spec")
specs.items["Frost (active)"]()
check(not prepOnly:GetChecked(), "returning to active spec restores its unrestricted dungeon rule")
specs.items.Fire()
check(prepOnly:GetChecked(), "inactive spec retains its preparation restriction")
panel:Hide()
tick()
check(popup and popup.name == "Set 12" and state.calls == 0, "suggest only")
answer(false)
fire("ZONE_CHANGED_NEW_AREA")
fire("PLAYER_REGEN_ENABLED")
tick()
check(not popup and state.calls == 0, "declined for this visit")
enter("raid")
state.kind = "party"
answer(true)
check(state.calls == 0, "stale popup rejected")
enter("party")
answer(true)
check(state.request == 12 and state.selected == 11 and #messages == 0, "wait for commit")
fire("TRAIT_CONFIG_UPDATED", 100)
check(state.selected == 11, "unrelated update not a commit")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
check(state.selected == 12 and #messages == 1, "committed suggestion")
tick()
state.timeout()
check(#messages == 1, "obsolete timeout ignored")

state.kind = "arena"
check(not addon.Environment(), "ignore queued bracket")
state.size = 2
check(addon.Environment() == "arena2", "2v2")
state.size = 3
check(addon.Environment() == "arena3", "3v3")
state.shuffle, state.size = true, 0
check(addon.Environment() == "shuffle", "Solo Shuffle without a reported bracket")
state.shuffle, state.ratedShuffle, state.size = false, true, 3
check(addon.Environment() == "shuffle", "rated Solo Shuffle takes priority over a 3v3 bracket")
state.ratedShuffle = false
state.kind, state.map = "pvp", 489
check(addon.Environment() == "bg", "normal BG")
for _, id in ipairs({ 30, 628, 1191, 2118, 2799 }) do
    state.map = id
    check(addon.Environment() == "epic", "epic BG " .. id)
end
state.rated = true
check(addon.Environment() == "bg", "rated precedence")
state.rated, state.capacity, state.map = false, 40, 999
check(addon.Environment() == "epic", "large BG fallback")
state.kind = "scenario"
check(not addon.Environment(), "unsupported instance")

SlashCmdList.AUTOTALENTSWAPPER("")
menus[1].items.Automatic()
menus[10].items.None()
state.selected, state.applied = 11, 11
enter("raid")
check(state.calls == 1, "defer swaps while editing settings")
panel:Hide()
enter("pvp")
check(addon.Environment() == "epic" and not addon.Assignment(64, "epic") and state.calls == 1,
    "None clears the epic battleground assignment")
state.map, state.capacity = 489, 10
state.combat = true
enter("raid")
check(state.calls == 1, "combat")
state.combat = false
fire("PLAYER_REGEN_ENABLED")
tick()
check(state.calls == 2 and not popup, "automatic on leaving combat")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
check(messages[2]:find("Automatically switched to") and messages[2]:find("Set 12"), "automatic notification")
enter("raid")
check(state.calls == 2, "already selected")
state.selected, state.applied = 11, 11
state.started, state.key = true, true
enter("party")
enter("pvp")
enter("arena")
check(state.calls == 2, "active key or match")
state.staged = true
enter("raid")
check(state.calls == 2, "preserve edits")
state.staged, state.ids = false, { 11 }
enter("raid")
check(state.calls == 2, "deleted loadout")
state.ids, state.spec = { 11, 12 }, 63
fire("PLAYER_SPECIALIZATION_CHANGED", "player")
tick()
check(state.calls == 2, "isolated spec")
state.spec, state.blocked = 64, true
enter("raid")
check(state.calls == 2, "CanEditTalents restriction")
state.blocked = false
tick()
check(state.calls == 3, "transient restriction retry")
fire("CONFIG_COMMIT_FAILED", 100)
tick()
check(state.selected == 11 and messages[#messages]:find("interrupted"), "failed commit")
state.result = result.Error
enter("raid")
check(state.selected == 11 and messages[#messages]:find("Load failed") and not state.staged, "immediate failure")
state.result = result.LoadInProgress
enter("raid")
tick()
state.timeout()
tick()
check(state.selected == 11 and messages[#messages]:find("Could not confirm"), "timeout")
state.starter, state.result, state.applied = true, result.NoChangesNecessary, 12
enter("raid")
check(state.selected == 12 and not state.starter, "instant selection and starter transition")

state.result, state.selected, state.applied = result.LoadInProgress, 11, 11
addon.db.rules[64].dungeon = 11
state.key = false
enter("raid")
local calls = state.calls
fire("PLAYER_LEAVING_WORLD")
enter("party")
check(state.calls == calls, "no overlapping requests")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()
check(state.request == 11 and state.calls == calls + 1, "recheck new environment after pending commit")
state.applied = 11
fire("TRAIT_CONFIG_UPDATED", 100)
addon.db.mode = "suggest"
state.kind, state.shuffle, state.size, state.started = "arena", false, nil, false
enter("arena")
check(not popup, "wait for arena team size")
state.size = 2
fire("UPDATE_BATTLEFIELD_STATUS")
tick()
check(popup and popup.data.key == "arena2", "arena bracket received late")
state.combat = true
fire("PLAYER_REGEN_DISABLED")
check(not popup, "dismiss suggestion during combat")
state.combat = false
fire("PLAYER_REGEN_ENABLED")
tick()
check(popup ~= nil, "suggest after combat")
state.started = true
fire("PVP_MATCH_STATE_CHANGED")
tick()
check(not popup, "suggestion removed when match starts")
state.selected, state.applied = 12, 11
enter("raid")
check(popup ~= nil, "stale selection does not suppress a real change")
answer(false)
SlashCmdList.AUTOTALENTSWAPPER("check")
tick()
check(popup ~= nil, "manual recheck after declining")
state.result = result.Ready
calls = state.calls
answer(true)
check(state.calls == calls + 1 and state.applied == 11, "Ready alone does not confirm a build")
local count = #messages
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
check(#messages == count + 1, "confirm Ready after active update")

-- An interrupted raid swap can leave the requested build staged
-- against the previous loadout. Never discard edits made since that request.
addon.db.mode, addon.db.rules[64].raid = "auto", 12
state.result, state.selected, state.applied = result.LoadInProgress, 11, 11
state.stageOnLoad, state.rollbacks = true, 0
enter("raid")
fire("CONFIG_COMMIT_FAILED", 99)
tick()
check(state.staged and state.rollbacks == 0, "unrelated failure ignored")
state.nodes = { 6, 5 }
fire("CONFIG_COMMIT_FAILED", 100)
tick()
check(not state.staged and state.rollbacks == 1, "undo interrupted swap independent of node order")
check(state.selected == 11 and state.applied == 11, "original build and selection retained")
check(messages[#messages]:find("Undid"), "chat confirms cleanup")
state.timeout()
tick()
check(state.rollbacks == 1, "obsolete timeout cannot undo twice")

enter("raid")
state.combat = true
fire("CONFIG_COMMIT_FAILED", 12)
tick()
check(state.staged, "wait for combat to end")
state.combat = false
fire("PLAYER_REGEN_ENABLED")
check(not state.staged and state.rollbacks == 2, "undo after combat")

enter("raid")
fire("CONFIG_COMMIT_FAILED", 100)
state.choice = 9
tick()
check(state.staged and state.rollbacks == 2, "preserve a different choice on the same node")
state.staged, state.choice = false, nil
enter("raid")
tick()
state.rank = 2
state.timeout()
tick()
check(state.staged and state.rollbacks == 2, "preserve rank edits on timeout")
state.staged, state.rank = false, nil
enter("raid")
tick()
state.timeout()
tick()
check(not state.staged and state.rollbacks == 3, "clean up unchanged edits on timeout")
enter("raid")
fire("CONFIG_COMMIT_FAILED", 100)
state.active = 101
tick()
check(state.staged and state.rollbacks == 3, "leave a different active config alone")
state.active, state.staged = 100, false
enter("raid")
fire("CONFIG_COMMIT_FAILED", 100)
state.staged = false
tick()
check(state.rollbacks == 3, "Blizzard already cleared the edits")
state.stageOnLoad = false
enter("raid")
state.staged = true
fire("CONFIG_COMMIT_FAILED", 100)
tick()
check(state.staged and state.rollbacks == 3, "do not undo unrecognized edits")
state.staged, state.stageOnLoad = false, true
addon.db.mode = "suggest"
enter("raid")
answer(true)
fire("CONFIG_COMMIT_FAILED", 100)
tick()
check(not state.staged and state.rollbacks == 4, "also undo interrupted accepted suggestions")

-- Start a fresh visit with only PvP assignments. A queue alone is not a match.
fire("PLAYER_LEAVING_WORLD")
state = { spec = 64, ids = { 11, 12 }, applied = 11, selected = 11, calls = 0,
    result = result.LoadInProgress, queuedOnly = true, matchState = match.Inactive }
addon.db.rules[64] = { bg = 12, arena2 = 12, arena3 = 12 }
addon.db.mode = "suggest"
enter("none")
fire("UPDATE_BATTLEFIELD_STATUS")
tick()
check(addon.Environment() == nil and not popup and state.calls == 0, "queues alone do not trigger PvP rules")

state.kind, state.size, state.queuedOnly = "arena", 2, false
state.map, state.matchState = 489, match.StartUp
for _, flag in ipairs({ "rated", "battleground" }) do
    state[flag] = true
    check(addon.Environment() == "bg", "Blizzard BG flag overrides arena instance type: " .. flag)
    state[flag] = false
end
for _, flag in ipairs({ "blitz", "soloRBG" }) do
    state[flag] = true
    check(addon.Environment() == "blitz", "Blitz overrides arena instance type for " .. flag)
    state[flag] = false
end

state.ids = { 11 }
enter("pvp")
check(not popup and state.calls == 0, "wait for saved BG loadout")
state.ids = { 11, 12 }
tick()
check(popup and popup.data.key == "bg" and popup.name == "Set 12", "BG loadout arrives without a new event")
answer(false)
fire("PLAYER_JOINED_PVP_MATCH")
tick()
check(not popup and state.calls == 0, "late PvP join event respects declined suggestion")

state.ids, state.rated, state.blitz = { 11, 12, 14 }, true, true
enter("pvp")
check(addon.Environment() == "blitz" and not addon.Target() and not popup, "unassigned Blitz ignores rated BG rule")
shortcut:OnClick()
menus[9].items["Set 14"]()
panel:Hide()
tick()
check(popup and popup.data.key == "blitz" and popup.name == "Set 14", "Blitz suggests its own assignment")
state.matchState = match.Engaged
fire("PVP_MATCH_STATE_CHANGED")
tick()
check(not popup and state.calls == 0, "active Blitz match closes the suggestion")
state.blitz, state.soloRBG = false, true
addon.db.mode = "auto"
enter("pvp")
check(addon.Environment() == "blitz" and state.calls == 0, "solo flag wins over rated BG and blocks active Blitz swaps")
shortcut:OnClick()
menus[9].items.None()
panel:Hide()
state.matchState = match.StartUp
enter("pvp")
check(not addon.Target() and state.calls == 0 and addon.Assignment(64, "bg") == 12,
    "clearing Blitz leaves Battlegrounds intact and never falls back to it")
state.rated, state.soloRBG = false, false
count = #messages
SlashCmdList.AUTOTALENTSWAPPER("status")
tick()
check(table.concat(messages, " ", count + 1):find("Set 12", 1, true), "BG status shows assigned loadout")
check(not panel.shown and not popup and state.calls == 0, "status never initiates a swap")

state.matchState, state.started = match.Engaged, false
enter("pvp")
check(state.calls == 0, "Engaged blocks swaps even when HasMatchStarted is false")
state.matchState, state.started = match.StartUp, true
enter("pvp")
check(state.calls == 1 and state.request == 12, "StartUp allows an editable BG swap despite HasMatchStarted")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()
check(state.selected == 12 and state.calls == 1, "BG swap completes once")

addon.db.rules[64].blitz = 14
state.matchState, state.blitz = match.Inactive, true
state.applied, state.selected = 11, 11
enter("pvp")
check(state.calls == 1, "wait for previous match state to clear")
state.matchState, state.blocked = match.Waiting, true
tick()
check(state.calls == 1, "CanEditTalents still gates Blitz during preparation")
state.blocked = false
tick()
check(state.calls == 2 and state.request == 14, "Blitz retries its own loadout during preparation")
state.applied = 14
fire("TRAIT_CONFIG_UPDATED", 100)
fire("PLAYER_JOINED_PVP_MATCH")
tick()
check(state.calls == 2, "late match event cannot repeat a completed swap")
state.blitz, state.rated = false, true
state.applied, state.selected = 12, 12
enter("pvp")
state.applied, state.selected = 11, 11
tick()
check(state.calls == 3 and state.request == 12, "detect a different active build restored during rated BG entry")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()
state.applied, state.selected, state.blocked = 11, 11, true
enter("pvp")
state.matchState, state.blocked = match.Engaged, false
tick()
check(state.calls == 3, "stop retries when the gates open")
state.matchState, state.started, state.ids = match.StartUp, false, { 11 }
enter("pvp")
for _ = 1, 12 do tick() end
check(state.calls == 3 and messages[#messages]:find("unavailable") and #timers == 0,
    "missing BG loadout reports a bounded failure")
state.ids = { 11, 12 }
fire("ACTIVE_COMBAT_CONFIG_CHANGED", 100)
fire("PVP_MATCH_ACTIVE")
fire("PLAYER_ENTERING_BATTLEGROUND")
tick()
check(state.calls == 4, "new active configuration restarts checks without multiple requests")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()

-- Older saved variables may still contain a world rule. Neither this rule
-- nor lingering match flags should restore a build on leaving an instance.
addon.db.rules[64] = { world = 11, bg = 11, dungeon = 11 }
for _, mode in ipairs({ "auto", "suggest" }) do
    addon.db.mode = mode
    if mode == "suggest" then
        enter("party")
        check(popup and popup.data.key == "dungeon", "instance offer before returning to the world")
    end
    fire("PLAYER_LEAVING_WORLD")
    enter("none")
    check(addon.Environment() == nil and not addon.Target() and not popup and state.calls == 4,
        mode .. " ignores the old world assignment after zoning out")
    state.queuedOnly, state.battleground, state.rated = true, true, true
    fire("UPDATE_BATTLEFIELD_STATUS")
    tick()
    check(addon.Environment() == nil and not popup and state.calls == 4,
        mode .. " ignores stale battleground flags outside an instance")
    SlashCmdList.AUTOTALENTSWAPPER("check")
    tick()
    check(not popup and state.calls == 4 and state.selected == 12,
        mode .. " manual check cannot swap outside an instance")
    state.queuedOnly, state.battleground, state.rated = false, false, false
end

-- A slotted keystone is the preparation window, before the challenge starts.
fire("PLAYER_LEAVING_WORLD")
state = { spec = 64, ids = { 11, 12 }, applied = 11, selected = 11, calls = 0, result = result.LoadInProgress }
addon.db.rules[64] = { dungeon = 12 }
shortcut:OnClick()
togglePrepOnly()
check(addon.db.rules[64].dungeonPrepOnly and addon.db.mode == "suggest", "enabling preparation keeps Suggest")
panel:Hide()
enter("party")
check(not popup and state.calls == 0, "no dungeon suggestion before slotting a key")
SlashCmdList.AUTOTALENTSWAPPER("check")
tick()
check(not popup and state.calls == 0, "manual check respects missing key")
SlashCmdList.AUTOTALENTSWAPPER("status")
check(messages[#messages]:find("slotted Mythic+", 1, true), "status explains why the dungeon rule is waiting")
state.slotted = true
fire("CHALLENGE_MODE_KEYSTONE_SLOTTED")
tick()
check(popup and popup.name == "Set 12" and state.calls == 0, "slotted key offers the dungeon loadout")
state.slotted = false
answer(true)
check(state.calls == 0, "removed key invalidates an open suggestion")
state.slotted = true
fire("CHALLENGE_MODE_KEYSTONE_SLOTTED")
tick()
check(popup ~= nil, "replacing a removed key allows a fresh suggestion")
state.slotted = false
fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
tick()
check(not popup, "closing the font with no slotted key dismisses the suggestion")
state.slotted = true
fire("CHALLENGE_MODE_KEYSTONE_SLOTTED")
tick()
check(popup ~= nil, "a new key can prompt after the font was closed")
state.key = true
fire("CHALLENGE_MODE_START")
tick()
check(not popup and state.calls == 0, "starting the challenge dismisses the suggestion")
SlashCmdList.AUTOTALENTSWAPPER("check")
tick()
check(not popup and state.calls == 0, "manual check cannot suggest during an active challenge")

shortcut:OnClick()
check(prepOnly:GetChecked(), "preparation restriction persists across settings visits")
menus[1].items.Automatic()
panel:Hide()
fire("CHALLENGE_MODE_KEYSTONE_SLOTTED")
tick()
check(not popup and state.calls == 0, "a slotted key cannot trigger an automatic swap during an active challenge")
state.key, state.slotted = false, false
enter("party")
check(not popup and state.calls == 0, "automatic mode waits for a key")
state.slotted = true
fire("CHALLENGE_MODE_KEYSTONE_SLOTTED")
tick()
check(not popup and state.calls == 1 and state.request == 12 and addon.db.mode == "auto",
    "slotted key uses Automatic without prompting")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()
shortcut:OnClick()
togglePrepOnly()
check(not addon.db.rules[64].dungeonPrepOnly and addon.db.rules[63].dungeonPrepOnly and addon.db.mode == "auto",
    "disabling preparation leaves other specs and Automatic unchanged")
panel:Hide()

-- A 3v3 bracket is also reported for Solo Shuffle. Each has a separate rule.
fire("PLAYER_LEAVING_WORLD")
state = { spec = 64, ids = { 11, 12, 14 }, applied = 11, selected = 11, calls = 0,
    result = result.LoadInProgress, size = 3, shuffle = true }
shortcut:OnClick()
menus[1].items.Suggest()
menus[6].items["Set 12"]()
menus[7].items["Set 14"]()
panel:Hide()
enter("arena")
check(popup and popup.name == "Set 14" and popup.data.key == "shuffle", "Solo Shuffle uses its own loadout")
state.started = true
fire("PVP_MATCH_STATE_CHANGED")
tick()
check(not popup and state.calls == 0, "round start closes the Shuffle suggestion")
shortcut:OnClick()
menus[1].items.Automatic()
panel:Hide()
enter("arena")
check(state.calls == 0, "no automatic Solo Shuffle swap during a round")
shortcut:OnClick()
menus[7].items.None()
panel:Hide()
state.started = false
enter("arena")
check(not addon.Target() and not popup and state.calls == 0, "Shuffle None never falls back to 3v3")
state.shuffle = false
enter("arena")
check(state.calls == 1 and state.request == 12, "clearing Shuffle leaves the regular 3v3 rule intact")
state.applied = 12
fire("TRAIT_CONFIG_UPDATED", 100)
tick()

-- Choosing a basic PvP assignment updates its detailed rules. Toggling alone leaves them intact.
fire("PLAYER_LEAVING_WORLD")
state = { spec = 64, ids = { 11, 12, 14 }, applied = 11, selected = 11, calls = 0,
    result = result.LoadInProgress, kind = "arena", size = 2 }
local frost = { dungeon = 12, raid = 14, dungeonPrepOnly = true, arena2 = 11, arena3 = 14,
    shuffle = 11, bg = 12, blitz = 11, epic = 12 }
local function arenaChoices(rules, id)
    return rules.arenas == id and rules.arena2 == id and rules.arena3 == id and rules.shuffle == id
end
local function battlegroundChoices(rules, id)
    return rules.battlegrounds == id and rules.bg == id and rules.blitz == id and rules.epic == id
end
addon.db.rules[64] = frost
addon.db.mode = "suggest"
shortcut:OnClick()
toggleAdvanced()
check(addon.db.advanced == false and not prepOnly.shown, "basic mode hides Mythic+ Only")
for i = 3, 10 do
    check(menus[i].shown == (i <= 6), "basic dropdown visibility " .. i)
end
local arenas, battlegrounds = menus[5], menus[6]
check(menus[3].current == "Set 12" and menus[4].current == "Set 14", "both modes share dungeon and raid choices")
check(arenas.current == "None" and battlegrounds.current == "None", "grouped PvP assignments start at None")
check(arenas.display == "Advanced Setup" and battlegrounds.display == "Advanced Setup",
    "both mixed groups show Advanced Setup while None remains selected")
check(menus[3].display == "Set 12" and menus[4].display == "Set 14", "mixed groups leave PvE labels alone")
check(not addon.Target(), "unassigned basic Arenas ignores the advanced bracket")
state.kind, state.map = "pvp", 489
check(not addon.Target(), "unassigned basic Battlegrounds ignores the advanced BG choice")
check(frost.arena2 == 11 and frost.arena3 == 14 and frost.shuffle == 11
    and frost.bg == 12 and frost.blitz == 11 and frost.epic == 12,
    "switching to basic mode leaves existing detailed rules intact")
arenas.items["Set 12"]()
check(arenas.display == "Set 12" and battlegrounds.display == "Advanced Setup",
    "choosing one group clears only its own Advanced Setup label")
check(arenaChoices(frost, 12) and frost.bg == 12 and frost.blitz == 11 and frost.epic == 12,
    "Arenas updates only the three arena rules")
battlegrounds.items["Set 14"]()
check(battlegrounds.display == "Set 14", "uniform Battlegrounds shows the selected set")
check(battlegroundChoices(frost, 14) and arenaChoices(frost, 12),
    "Battlegrounds updates all three BG rules without changing arenas")
specs.items.Fire()
check(not advanced:GetChecked() and arenas.current == "None" and battlegrounds.current == "None",
    "basic mode is character-wide but grouped rules are per spec")
check(arenas.display == "None" and battlegrounds.display == "None", "uniform empty groups display None")
arenas.items["Set 13"]()
battlegrounds.items["Set 13"]()
local fireRules = addon.db.rules[63]
check(arenaChoices(fireRules, 13) and battlegroundChoices(fireRules, 13)
    and arenaChoices(frost, 12) and battlegroundChoices(frost, 14),
    "editing Fire groups updates Fire alone, including all detailed assignments")
specs.items["Frost (active)"]()
check(arenas.current == "Set 12" and battlegrounds.current == "Set 14", "restore the selected spec's basic choices")
local function checkRule(key, id)
    local resolved = addon.Target()
    check(resolved and resolved.key == key and resolved.id == id, "resolve " .. key .. " to Set " .. id)
end
checkRule("bg", 14)
state.blitz = true
checkRule("blitz", 14)
state.blitz, state.map = false, 30
checkRule("epic", 14)
state.kind = "arena"
checkRule("arena2", 12)
state.size = 3
checkRule("arena3", 12)
state.shuffle = true
checkRule("shuffle", 12)
arenas.items.None()
check(arenas.display == "None", "clearing all arena choices displays None")
check(not addon.Target() and arenaChoices(frost, nil) and battlegroundChoices(frost, 14),
    "Arenas None clears the group and all three arena choices")
arenas.items["Set 12"]()
state.kind, state.shuffle = "pvp", false
battlegrounds.items.None()
check(battlegrounds.display == "None", "clearing all BG choices displays None")
check(not addon.Target() and battlegroundChoices(frost, nil) and arenaChoices(frost, 12),
    "Battlegrounds None clears the group and all three BG choices")
battlegrounds.items["Set 14"]()
panel:Hide()
enter("party")
check(popup and popup.data.key == "dungeon" and not popup.data.prepOnly and frost.dungeonPrepOnly,
    "basic mode ignores stored Mythic+ Only without erasing it")
answer(false)
state.key = true
enter("party")
check(not popup and state.calls == 0, "basic mode still respects an active keystone")
state.key = false
shortcut:OnClick()
check(not advanced:GetChecked() and arenas.current == "Set 12" and battlegrounds.current == "Set 14",
    "reopening settings retains basic mode and assignments")
toggleAdvanced()
check(addon.db.advanced and prepOnly.shown and prepOnly:GetChecked() and addon.Target().prepOnly,
    "advanced mode restores Mythic+ Only")
for i, id in ipairs({ 12, 12, 12, 14, 14, 14 }) do
    local menu = menus[i + 4]
    check(menu.shown and menu.current == "Set " .. id, "advanced dropdown reflects group choice for " .. keys[i + 2])
end
state.kind = "arena"
menus[6].items["Set 14"]()
check(frost.arena2 == 12 and frost.shuffle == 12 and frost.arenas == 12, "advanced 3v3 changes only its own rule")
checkRule("arena3", 14)
menus[5].items.None()
state.size = 2
check(not addon.Target() and frost.arenas == 12, "advanced None ignores the saved basic arena assignment")
state.kind = "pvp"
menus[9].items["Set 11"]()
check(frost.bg == 14 and frost.epic == 14 and frost.battlegrounds == 14, "advanced Blitz changes only its own rule")
menus[10].items.None()
check(not addon.Target() and frost.battlegrounds == 14, "advanced None ignores the saved basic BG assignment")
toggleAdvanced()
check(arenas.current == "Set 12" and battlegrounds.current == "Set 14", "advanced edits preserve basic selections")
check(arenas.display == "Advanced Setup" and battlegrounds.display == "Advanced Setup",
    "mixed rules change only the displayed labels of assigned groups")
specs.items.Fire()
check(arenas.display == "Set 13" and battlegrounds.display == "Set 13",
    "switching specs removes both Advanced Setup labels for uniform choices")
specs.items["Frost (active)"]()
check(arenas.display == "Advanced Setup" and battlegrounds.display == "Advanced Setup",
    "returning to the edited spec restores both mixed group labels")
toggleAdvanced()
check(menus[5].display == "None" and menus[6].display == "Set 14" and menus[9].display == "Set 11"
    and menus[10].display == "None", "advanced rows display their individual choices")
menus[6].items["Set 12"]()
toggleAdvanced()
check(arenas.display == "Advanced Setup" and arenas.current == "Set 12"
    and not frost.arena2 and frost.arena3 == 12 and frost.shuffle == 12,
    "a single None among otherwise identical choices counts as mixed")
check(not frost.arena2 and frost.arena3 == 12 and frost.blitz == 11 and not frost.epic,
    "returning to basic mode does not reapply the groups")
checkRule("epic", 14)
state.kind = "arena"
checkRule("arena2", 12)
arenas.items["Set 12"]()
check(arenas.display == "Set 12" and battlegrounds.display == "Advanced Setup",
    "reselecting the current arena choice clears the mixed display")
check(arenaChoices(frost, 12) and frost.blitz == 11 and not frost.epic,
    "reselecting the same Arenas choice overwrites only arena customizations")
battlegrounds.items["Set 14"]()
check(battlegrounds.display == "Set 14", "reselecting the current BG choice clears the mixed display")
check(battlegroundChoices(frost, 14) and arenaChoices(frost, 12),
    "reselecting the same Battlegrounds choice overwrites BG customizations")
check(frost.dungeon == 12 and frost.raid == 14 and frost.dungeonPrepOnly and arenaChoices(fireRules, 13)
    and battlegroundChoices(fireRules, 13), "group changes preserve PvE rules and other specializations")
menus[1].items.Automatic()
panel:Hide()
state.matchState, state.blitz = match.Engaged, true
enter("pvp")
check(state.calls == 0, "basic grouped BG still blocks active Blitz")
state.matchState = match.StartUp
enter("pvp")
check(state.calls == 1 and state.request == 14, "basic grouped BG auto applies during Blitz preparation")
state.applied = 14
fire("TRAIT_CONFIG_UPDATED", 100)
tick()
shortcut:OnClick()
menus[1].items.Suggest()
panel:Hide()
state.blitz, state.shuffle = false, true
enter("arena")
check(popup and popup.name == "Set 12", "basic Arenas suggests the grouped choice for Solo Shuffle")
answer(true)
check(state.calls == 2 and state.request == 12, "accepted basic suggestion loads the assigned set")
log(checks .. " checks passed")
