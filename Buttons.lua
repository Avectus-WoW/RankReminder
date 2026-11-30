-------------------------------------------------------------------------------
--  RankReminder - Buttons
--  Finds the action buttons of any bar addon and draws on them:
--    * Blizzard bars and addons built on ActionBarButtonTemplate
--      (EllesmereUI's EABButtonN, Dominos, ...): the action comes from the
--      template's CalculateAction / action attribute.
--    * LibActionButton-1.0 (Bartender4) and its ElvUI fork: buttons come from
--      the library's registry and its OnButtonUpdate callback.
--    * Anything else with an action slot is picked up by one sweep of all
--      frames at login (and when a bar addon loads late).
--  The overlay is a child frame of the button, so it hides, fades and moves
--  with it. Nothing here touches the secure button itself.
-------------------------------------------------------------------------------
local _, ns = ...
local RR = ns.RR
local Plain = ns.Plain
local pairs, ipairs, pcall, type, tonumber = pairs, ipairs, pcall, type, tonumber

local buttons = {}  -- tracked button -> true
local overlays = {} -- button -> overlay frame
local needOverlay = false

local LAB_MAJORS = { "LibActionButton-1.0", "LibActionButton-1.0-ElvUI" }
local BLIZZARD_BARS = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton", "MultiBar5Button",
    "MultiBar6Button", "MultiBar7Button",
}

-------------------------------------------------------------------------------
--  Which action slot a button shows right now
-------------------------------------------------------------------------------
local function ButtonSlot(btn)
    -- LibActionButton: _state_type / _state_action follow its paging
    local stype = rawget(btn, "_state_type")
    if stype ~= nil then
        if stype == "action" then return Plain(tonumber(rawget(btn, "_state_action"))) end
        return nil
    end
    -- ActionBarButtonTemplate: page aware
    if type(btn.CalculateAction) == "function" then
        local ok, a = pcall(btn.CalculateAction, btn)
        a = ok and Plain(a)
        if a and a > 0 then return a end
    end
    local a = Plain(rawget(btn, "action"))
    if a and a > 0 then return a end
    local ok, attr = pcall(btn.GetAttribute, btn, "action")
    attr = ok and Plain(tonumber(attr))
    if attr and attr > 0 then return attr end
end
ns.ButtonSlot = ButtonSlot

-------------------------------------------------------------------------------
--  Overlay: red outline + yellow "!"
-------------------------------------------------------------------------------
local EDGE = 2

local function MakeOverlay(btn)
    local o = CreateFrame("Frame", nil, btn)
    o:SetAllPoints(btn)
    -- Above bar addons' own glow and border frames (EllesmereUI uses up to +15).
    o:SetFrameLevel(btn:GetFrameLevel() + 20)
    o:EnableMouse(false)

    local glow = CreateFrame("Frame", nil, o)
    glow:SetAllPoints(o)
    local function Edge()
        local t = glow:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetColorTexture(1, 0.1, 0.1, 1)
        return t
    end
    local top, bottom, left, right = Edge(), Edge(), Edge(), Edge()
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(EDGE)
    bottom:SetPoint("BOTTOMLEFT"); bottom:SetPoint("BOTTOMRIGHT"); bottom:SetHeight(EDGE)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(EDGE)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(EDGE)
    -- soft inner glow so the outline reads on any button skin
    local inner = glow:CreateTexture(nil, "OVERLAY", nil, 6)
    inner:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    inner:SetBlendMode("ADD")
    inner:SetVertexColor(1, 0.15, 0.15, 0.9)
    inner:SetPoint("CENTER")
    inner:SetSize(btn:GetWidth() * 1.8, btn:GetHeight() * 1.8)
    glow:Hide()
    o.glow = glow

    local mark = o:CreateFontString(nil, "OVERLAY")
    mark:SetFont(STANDARD_TEXT_FONT, 16, "THICKOUTLINE")
    mark:SetText("!")
    mark:SetTextColor(1, 0.85, 0)
    mark:SetPoint("BOTTOMLEFT", 3, 1)
    mark:Hide()
    o.mark = mark

    overlays[btn] = o
    return o
end

-- What each button last drew: the slot it showed and RR.version at the time.
-- A redraw with the same slot and version has nothing to change (LibActionButton
-- fires OnButtonUpdate constantly, paging events hit every button).
local drawnSlot, drawnVersion = {}, {}

local function UpdateButton(btn)
    local db = RR.db
    if not db then return end
    local slot = ButtonSlot(btn) or 0
    if drawnVersion[btn] == RR.version and drawnSlot[btn] == slot then return end
    local st = RR.states[slot]
    local glow = db.glow and st and st.outdated and not RR.inCombat
    local mark = db.marker and st and st.trainLabel and (db.markerInCombat or not RR.inCombat)
    local o = overlays[btn]
    if not o then
        -- Every tracked button gets its overlay out of combat, so a bar that
        -- pages in combat (forms, stances, modifiers) can still show the "!".
        if InCombatLockdown() then
            if glow or mark then needOverlay = true end
            return
        end
        o = MakeOverlay(btn)
    end
    o.glow:SetShown(glow and true or false)
    o.mark:SetShown(mark and true or false)
    drawnSlot[btn], drawnVersion[btn] = slot, RR.version
end
ns.UpdateButton = UpdateButton

function ns.UpdateAllButtons()
    needOverlay = false
    for btn in pairs(buttons) do UpdateButton(btn) end
end

-- Debug: every tracked button showing this slot, with what was drawn on it.
function ns.DebugButtons(slot)
    local out, total, withOverlay = {}, 0, 0
    for btn in pairs(buttons) do
        total = total + 1
        local o = overlays[btn]
        if o then withOverlay = withOverlay + 1 end
        if slot and ButtonSlot(btn) == slot then
            out[#out + 1] = string.format("%s visible=%s glow=%s mark=%s level=%d/%d",
                btn:GetName() or "?", tostring(btn:IsVisible()),
                tostring(o and o.glow:IsShown()), tostring(o and o.mark:IsShown()),
                btn:GetFrameLevel(), o and o:GetFrameLevel() or -1)
        end
    end
    return out, total, withOverlay
end

-- slot -> sorted names of the visible buttons showing it (for the options
-- window), in one pass over the buttons.
function ns.SlotButtonMap(into)
    wipe(into)
    for btn in pairs(buttons) do
        if btn:IsVisible() then
            local slot = ButtonSlot(btn)
            if slot then
                local list = into[slot] or {}
                into[slot] = list
                list[#list + 1] = btn:GetName() or "button"
            end
        end
    end
    for _, list in pairs(into) do table.sort(list) end
    return into
end

-------------------------------------------------------------------------------
--  Tracking
-------------------------------------------------------------------------------
-- Per-button paging (secure state drivers rewrite "action" on the button,
-- e.g. EllesmereUI and Dominos): redraw that button on the next frame.
local queued, queueRunning = {}, false
local function RunQueue()
    queueRunning = false
    for btn in pairs(queued) do
        queued[btn] = nil
        UpdateButton(btn)
    end
end
local function QueueButton(btn)
    queued[btn] = true
    if not queueRunning then
        queueRunning = true
        C_Timer.After(0, RunQueue)
    end
end

local function OnAttributeChanged(btn, name)
    if name == "action" or name == "actionpage" or (type(name) == "string" and name:find("^state")) then
        QueueButton(btn)
    end
end

local function Track(btn, isLAB)
    if buttons[btn] then return end
    buttons[btn] = true
    if not isLAB then
        btn:HookScript("OnAttributeChanged", OnAttributeChanged)
    end
    QueueButton(btn)
end
ns.TrackButton = Track

local function IsForbidden(f)
    return f.IsForbidden and f:IsForbidden()
end

local function IsActionButton(f)
    if IsForbidden(f) then return false end
    local ot = f.GetObjectType and f:GetObjectType()
    if ot ~= "CheckButton" and ot ~= "Button" then return false end
    if rawget(f, "_state_type") ~= nil then return true end -- LibActionButton
    -- Pet, stance and possess buttons number their own slots, not action slots.
    local name = f:GetName()
    if name and (name:find("Pet") or name:find("Stance") or name:find("Possess") or name:find("Shapeshift")) then
        return false
    end
    if not (rawget(f, "icon") or rawget(f, "Icon")) then return false end
    if Plain(rawget(f, "action")) then return true end
    local ok, attr = pcall(f.GetAttribute, f, "action")
    return ok and attr ~= nil and Plain(tonumber(attr)) ~= nil
end

local function LABRegistry(lib, fn)
    local reg = lib.buttonRegistry or lib.activeButtons
    if type(reg) == "table" then
        for k, v in pairs(reg) do
            local btn = type(k) == "table" and k or v
            if type(btn) == "table" and btn.GetObjectType then fn(btn) end
        end
    end
end

local function TrackLAB(b) Track(b, true) end

-- Cheap: known bar names and LibActionButton registries. full also walks
-- every frame once (login, /rankreminder rescan) for any other bar addon.
function ns.SweepButtons(full)
    ns.HookButtonLibraries() -- a bar addon loaded late may bring the library
    for _, prefix in ipairs(BLIZZARD_BARS) do
        for i = 1, 12 do
            local b = _G[prefix .. i]
            if b and not IsForbidden(b) then Track(b) end
        end
    end
    for i = 1, RR.MAX_SLOT do -- EllesmereUI, Dominos
        local b = _G["EABButton" .. i]
        if b then Track(b) end
        b = _G["DominosActionButton" .. i]
        if b and not IsForbidden(b) then Track(b) end
    end
    if LibStub then
        for _, major in ipairs(LAB_MAJORS) do
            local lib = LibStub(major, true)
            if lib then LABRegistry(lib, TrackLAB) end
        end
    end
    if not full then return end
    -- Everything else (Dominos, custom bars, ...)
    local f = EnumerateFrames()
    while f do
        local ok, is = pcall(IsActionButton, f)
        if ok and is then Track(f, rawget(f, "_state_type") ~= nil) end
        f = EnumerateFrames(f)
    end
end

-- LibActionButton tells us when a button is created or changes what it shows.
local labHooked = {}
function ns.HookButtonLibraries()
    if not LibStub then return end
    for _, major in ipairs(LAB_MAJORS) do
        local lib = LibStub(major, true)
        if lib and not labHooked[lib] and lib.RegisterCallback then
            labHooked[lib] = true
            local owner = {}
            lib.RegisterCallback(owner, "OnButtonCreated", function(_, btn) Track(btn, true) end)
            lib.RegisterCallback(owner, "OnButtonUpdate", function(_, btn)
                if not buttons[btn] then Track(btn, true) else QueueButton(btn) end
            end)
        end
    end
end

-------------------------------------------------------------------------------
--  Tooltip: every bar addon shows action tooltips through SetAction
-------------------------------------------------------------------------------
local hooked = false
function ns.HookTooltip()
    if hooked or not GameTooltip.SetAction then return end
    hooked = true
    hooksecurefunc(GameTooltip, "SetAction", function(tt, slot)
        if not (RR.db and RR.db.tooltip) then return end
        slot = Plain(slot)
        local lines = slot and RR.TooltipLines(slot)
        if not lines or #lines == 0 then return end
        for _, l in ipairs(lines) do tt:AddLine(l[1], l[2], l[3], l[4], true) end
        tt:Show()
    end)
end

-- Needed overlays that combat held back get built when it ends.
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function()
    if needOverlay then ns.UpdateAllButtons() end
end)
