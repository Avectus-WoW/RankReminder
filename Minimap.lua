-------------------------------------------------------------------------------
--  RankReminder - Minimap button
--  A LibDataBroker launcher on the minimap through LibDBIcon (both embedded in
--  Libs), so button-collector addons and minimap skins pick it up too.
--    Click         open or close the RankReminder window
--    Shift-click   uprank every old rank on your bars
--    Right-click   the settings page (Options > AddOns > RankReminder)
-------------------------------------------------------------------------------
local ADDON, ns = ...
local RR = ns.RR

local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
local VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")) or "?"
local ICON = "Interface\\Icons\\Spell_ChargePositive"

local function MinimapDB()
    if type(RR.db.minimap) ~= "table" then RR.db.minimap = { hide = false } end
    return RR.db.minimap
end

function RR.IsMinimapShown()
    return RR.db ~= nil and not MinimapDB().hide
end

function RR.SetMinimapShown(show)
    if not RR.db then return end
    MinimapDB().hide = not show
    if not DBIcon then return end
    if show then DBIcon:Show(ADDON) else DBIcon:Hide(ADDON) end
end

function RR.OpenSettingsPage()
    local category = RR.settingsCategory
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category.GetID and category:GetID() or category.ID)
    else
        RR.OpenOptions()
    end
end

-- Old ranks on the bars, and spells with a rank you could train now.
local function Counts()
    local old, trainable = 0, 0
    for _, st in pairs(RR.states) do
        if st.outdated then old = old + 1 end
    end
    for name, fam in pairs(RR.families or {}) do
        if RR.TrainLabel(fam) and not RR.IsSpellIgnored(name) then trainable = trainable + 1 end
    end
    return old, trainable
end

local function OnTooltipShow(tt)
    tt:AddDoubleLine("RankReminder", "v" .. VERSION, 1, 0.82, 0, 0.53, 0.53, 0.53)
    local old, trainable = Counts()
    tt:AddDoubleLine("Old ranks on your bars", old, 0.8, 0.8, 0.8, old > 0 and 1 or 0.3, old > 0 and 0.3 or 1, 0.3)
    tt:AddDoubleLine("Spells with a trainable rank", trainable, 0.8, 0.8, 0.8, 1, 0.82, 0)
    tt:AddLine(" ")
    tt:AddLine("Click: open or close the RankReminder window", 0, 0.8, 1)
    if InCombatLockdown() then
        tt:AddLine("Shift-click: uprank your bars (waits until combat ends)", 1, 0.5, 0.25)
    elseif old == 0 then
        tt:AddLine("Shift-click: uprank your bars (nothing to uprank)", 0.5, 0.5, 0.5)
    else
        tt:AddLine("Shift-click: uprank your bars", 0, 0.8, 1)
    end
    tt:AddLine("Right-click: settings", 0, 0.8, 1)
    tt:AddLine("Drag: move this button", 0, 0.8, 1)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if not (LDB and DBIcon and RR.db) then return end
    local launcher = LDB:NewDataObject(ADDON, {
        type = "launcher",
        text = ADDON,
        icon = ICON,
        OnClick = function(_, button)
            if button == "RightButton" then
                RR.OpenSettingsPage()
            elseif IsShiftKeyDown() then
                RR.UpdateAll()
            else
                RR.ToggleOptions()
            end
        end,
        OnTooltipShow = OnTooltipShow,
    })
    DBIcon:Register(ADDON, launcher, MinimapDB())
end)
