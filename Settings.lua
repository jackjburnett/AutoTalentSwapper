local addonName, addon = ...
local panel, specMenu, mode, hint, advanced, prepOnly, prepLabel, ruleHint, footer
-- Only the settings panel uses this choice. Swap rules always use addon.Spec().
local editedSpec
local dropdowns = {}

local function placeText(label, x, y)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", x, -y)
    label:SetPoint("TOPRIGHT", -24, -y)
end

local function text(font, x, y, value)
    local label = panel:CreateFontString(nil, "ARTWORK", font)
    placeText(label, x, y)
    label:SetJustifyH("LEFT")
    label:SetText(value)
    return label
end

local function placeDropdown(button, y)
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", panel, "TOP", -36, -y)
    button:SetPoint("TOPRIGHT", -24, -y)
end

local function dropdown(label, y, heading)
    local caption = heading and text("GameFontNormalLarge", 16, y + 4, label)
        or text("GameFontHighlight", 24, y + 7, label)
    local button = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    placeDropdown(button, y)
    return button, caption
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

local function addRuleMenu()
    local button, label = dropdown("", 0)
    local row = { button = button, label = label }
    dropdowns[#dropdowns + 1] = row
    button:SetDefaultText("None")
    button:SetSelectionText(function()
        if addon.HasMixedAssignments(editedSpec, row.key) then return "Advanced Setup" end
        -- Returning nil lets Blizzard display the selected loadout as usual.
    end)
    button:SetupMenu(function(_, root)
        local spec = editedSpec
        local key = row.key
        if not key then return end
        local current = spec and addon.Assignment(spec, key)
        local function isSelected(id)
            return (spec and addon.Assignment(spec, key) or 0) == id
        end
        local function choose(id)
            if not spec or spec ~= editedSpec or key ~= row.key then return end
            addon.SetAssignment(spec, key, id ~= 0 and id or nil)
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

local firstRowY = 220

local function refreshRules()
    local expanded = addon.db.advanced
    local environments = expanded and addon.environments or addon.basicEnvironments
    advanced:SetChecked(expanded)
    ruleHint:SetText(expanded
        and "Edit loadouts without changing your active specialization. None leaves your talents alone."
        or "Choosing a PvP loadout or None replaces all advanced choices for that group.")
    prepOnly:SetShown(expanded)
    prepLabel:SetShown(expanded)
    prepOnly:SetEnabled(editedSpec ~= nil)
    prepOnly:SetChecked(expanded and editedSpec and addon.Assignment(editedSpec, "dungeonPrepOnly") or false)
    local y = firstRowY
    for i, row in ipairs(dropdowns) do
        local environment = environments[i]
        row.key = environment and environment.key
        row.button:SetShown(environment ~= nil)
        row.label:SetShown(environment ~= nil)
        if environment then
            placeText(row.label, 24, y + 7)
            placeDropdown(row.button, y)
            row.label:SetText(environment.label)
            row.button:SetEnabled(editedSpec ~= nil)
            row.button:GenerateMenu()
            if expanded and row.key == "dungeon" then y = y + 28 end
            y = y + 38
        end
    end
    placeText(footer, 24, y + 16)
end

local function checkbox(label, y, onClick)
    local button = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    button:SetSize(24, 24)
    button:SetPoint("TOPLEFT", 24, -y)
    button:SetScript("OnClick", onClick)
    return button, text("GameFontHighlight", 52, y + 5, label)
end

local function addPreparationCheckbox()
    prepOnly, prepLabel = checkbox("Mythic+ Only", firstRowY + 30, function(self)
        if not editedSpec or not addon.db.advanced then return end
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
    hint = text("GameFontHighlightSmall", 24, 98, "")
    advanced = checkbox("Advanced options", 119, function(self)
        addon.db.advanced = self:GetChecked() == true
        refreshRules()
    end)
    specMenu = dropdown("Specialization", 156, true)
    specMenu:SetDefaultText("Choose a specialization")
    specMenu:SetupMenu(buildSpecMenu)
    ruleHint = text("GameFontHighlightSmall", 24, 192, "")
    addPreparationCheckbox()
    for _ = 1, #addon.environments do addRuleMenu() end
    footer = text("GameFontHighlightSmall", 24, 0,
        "Close settings to apply. Use /ats status to inspect the current rule or /ats check to retry.")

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
