-- luacheck config for RankReminder (WoW Forever, Interface 16001)
-- Run from this folder:  luacheck .
std = "lua51"
max_line_length = false
exclude_files = { ".luacheckrc", "tools/", "Libs/" }

-- Globals this addon defines (saved variables, slash commands, public API)
globals = {
    "RankReminder",
    "RankReminderDB",
    "RankReminderCharDB",
    "SLASH_RANKREMINDER1",
    "SLASH_RANKREMINDER2",
    "SlashCmdList",
    "UISpecialFrames",
    "RankReminder_OnAddonCompartmentClick",
}

-- WoW API and FrameXML globals the addon reads. Add new ones here as the
-- code starts using them; anything not listed is flagged as a typo/leak.
read_globals = {
    -- Lua extensions
    "issecretvalue", "strtrim", "tinsert", "wipe", "hooksecurefunc",

    -- Namespaces
    "C_EventUtils", "C_SpecializationInfo", "C_Spell", "C_SpellBook", "C_Timer", "Enum",

    -- Frames and UI
    "CreateFrame", "EnumerateFrames", "IsShiftKeyDown", "UIParent", "GameTooltip", "GameTooltip_Hide",
    "DEFAULT_CHAT_FRAME", "STANDARD_TEXT_FONT",

    -- Actions and cursor
    "GetActionInfo", "PlaceAction", "ClearCursor", "GetCursorInfo", "InCombatLockdown",

    -- Player, talents, trainers
    "UnitLevel", "UnitClass", "GetActiveTalentGroup",
    "GetNumTrainerServices", "GetTrainerServiceInfo", "GetTrainerServiceLevelReq", "IsTradeskillTrainer",

    -- Settings (game menu > Options > AddOns)
    "Settings", "SettingsPanel", "HideUIPanel", "InterfaceOptions_AddCategory", "C_AddOns",

    -- Libraries
    "LibStub",
}
