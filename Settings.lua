local addonName, addon = ...
local panel, specMenu, mode, hint, prepOnly
-- Only the settings panel uses this choice. Swap rules always use addon.Spec().
local editedSpec
local dropdowns = {}

local function text(font, x, y, value)
    local label = panel:CreateFontString(nil, "ARTWORK", font)
    label:SetPoint("TOPLEFT", x, -y)
    label:SetPoint("TOPRIGHT", -24, -y)
    label:SetJustifyH("LEFT")
    label:SetText(value)
    return label
end

local function dropdown(label, y, heading)
    if heading then
        text("GameFontNormalLarge", 16, y + 4, label)
    else
        text("GameFontHighlight", 24, y + 7, label)
    end
    local button = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    button:SetPoint("TOPLEFT", panel, "TOP", -36, -y)
    button:SetPoint("TOPRIGHT", -24, -y)
    return button
end

local function updateHint()
    if addon.db.mode == "auto" then
        hint:SetText("Swaps without asking. Save your current build first to avoid losing unnamed talents.")
    else
        hint:SetText("Ask before switching to the assigned loadout. Choose No to skip this visit.")
    end
end

local function chooseMode(value)
    addon.db.mode = value
    updateHint()
end

local function modeSelected(value)
    return addon.db.mode == value
end

local function addRuleMenu(environment, y)
    local button = dropdown(environment.label, y)
    dropdowns[#dropdowns + 1] = button
    button:SetDefaultText("None")
    button:SetupMenu(function(_, root)
        local spec = editedSpec
        local key = environment.key
        local current = spec and addon.Assignment(spec, key)
        local function isSelected(id)
            return (spec and addon.Assignment(spec, key) or 0) == id
        end
        local function choose(id)
            if not spec or spec ~= editedSpec then return end
            local rules = addon.db.rules
            rules[spec] = rules[spec] or {}
            rules[spec][key] = id ~= 0 and id or nil
        end

        root:SetScrollMode(360)
        root:CreateRadio("None", isSelected, choose, 0)
        local found = false
        for _, option in ipairs(addon.Loadouts(spec)) do
            root:CreateRadio(option.name, isSelected, choose, option.id)
            if option.id == current then found = true end
        end
        if current and not found then
            root:CreateRadio("Unavailable loadout", isSelected, choose, current):SetEnabled(false)
        end
    end)
end

local function refreshRules()
    prepOnly:SetEnabled(editedSpec ~= nil)
    prepOnly:SetChecked(editedSpec and addon.Assignment(editedSpec, "dungeonPrepOnly") == true or false)
    for _, button in ipairs(dropdowns) do
        button:SetEnabled(editedSpec ~= nil)
        button:GenerateMenu()
    end
end

local function addPreparationCheckbox(y)
    prepOnly = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    prepOnly:SetSize(24, 24)
    prepOnly:SetPoint("TOPLEFT", 24, -y)
    text("GameFontHighlight", 52, y + 5, "Only when a Mythic+ keystone is slotted")
    text("GameFontHighlightSmall", 52, y + 25, "WoW may still require a cast. Other players' keys may not be detected.")
    prepOnly:SetScript("OnClick", function(self)
        if not editedSpec then return end
        local rules = addon.db.rules
        rules[editedSpec] = rules[editedSpec] or {}
        rules[editedSpec].dungeonPrepOnly = self:GetChecked() or nil
    end)
end

local function specSelected(id)
    return id == editedSpec
end

local function chooseSpec(id)
    editedSpec = id
    refreshRules()
end

local function buildSpecMenu(_, root)
    local _, _, classID = UnitClass("player")
    local active = addon.Spec()
    for index = 1, C_SpecializationInfo.GetNumSpecializationsForClassID(classID) do
        local id, name = C_SpecializationInfo.GetSpecializationInfo(index)
        if id and id > 0 and name then
            local label = id == active and (name .. " (active)") or name
            root:CreateRadio(label, specSelected, chooseSpec, id)
        end
    end
end

function addon.RefreshSettings()
    if not panel:IsVisible() then return end
    editedSpec = editedSpec or addon.Spec()
    specMenu:GenerateMenu()
    refreshRules()
    mode:GenerateMenu()
    updateHint()
end

function addon.SetupSettings()
    panel = CreateFrame("Frame")
    panel:Hide()
    text("GameFontNormalLarge", 16, 16, addonName)
    local author = C_AddOns.GetAddOnMetadata(addonName, "Author")
    text("GameFontHighlightSmall", 16, 38, "by " .. author)

    mode = dropdown("Swap mode (all specs)", 64)
    mode:SetupMenu(function(_, root)
        root:CreateRadio("Suggest", modeSelected, chooseMode, "suggest")
        root:CreateRadio("Automatic", modeSelected, chooseMode, "auto")
    end)
    hint = text("GameFontHighlightSmall", 24, 102, "")
    specMenu = dropdown("Specialization", 140, true)
    specMenu:SetDefaultText("Choose a specialization")
    specMenu:SetupMenu(buildSpecMenu)
    text("GameFontHighlightSmall", 24, 176,
        "Edit loadouts without changing your active specialization. None leaves your talents alone.")
    local y = 204
    for _, environment in ipairs(addon.environments) do
        addRuleMenu(environment, y)
        if environment.key == "dungeon" then
            addPreparationCheckbox(y + 30)
            y = y + 48
        end
        y = y + 40
    end
    local footerY = y + 16
    text("GameFontHighlightSmall", 24, footerY,
        "Close settings to apply. Use /ats status to inspect the current rule or /ats check to retry.")
    text("GameFontHighlightSmall", 24, footerY + 26,
        "Swaps require being out of combat, before a Mythic+ key starts or during PvP preparation.")

    panel:SetScript("OnShow", function()
        addon.SetEditing(true)
        editedSpec = addon.Spec()
        addon.RefreshSettings()
    end)
    panel:SetScript("OnHide", function()
        addon.SetEditing(false)
    end)
    local category = Settings.RegisterCanvasLayoutCategory(panel, addonName)
    Settings.RegisterAddOnCategory(category)
    local function openSettings()
        Settings.OpenToCategory(category:GetID())
    end

    SLASH_AUTOTALENTSWAPPER1 = "/ats"
    SLASH_AUTOTALENTSWAPPER2 = "/autotalentswapper"
    SlashCmdList.AUTOTALENTSWAPPER = function(command)
        if command:lower():match("^%s*check%s*$") then
            addon.Recheck()
        elseif command:lower():match("^%s*status%s*$") then
            addon.Status()
        else
            openSettings()
        end
    end

    EventUtil.ContinueOnAddOnLoaded("Blizzard_PlayerSpells", function()
        local button = CreateFrame("Button", nil, PlayerSpellsFrame.TalentsFrame, "UIPanelButtonTemplate")
        button:SetPoint("TOPRIGHT", PlayerSpellsFrame, "BOTTOMRIGHT", -8, -3)
        button:SetSize(170, 24)
        button:SetText("AutoTalentSwapped")
        button:SetScript("OnClick", openSettings)
    end)
end
