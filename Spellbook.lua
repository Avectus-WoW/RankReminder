-------------------------------------------------------------------------------
--  RankReminder - Spellbook sidecar
--  A tab docked to the outside of the spellbook window: click to uprank every
--  old rank on your bars, right-click for the options. Its tooltip lists what
--  is out of date and which ranks are trainable; a red count shows how many
--  slots are old.
--    * EllesmereUI classic spellbook (EUI_ClassicSpellbook): one more tab in
--      the school tab strip down the right edge, below the last school.
--    * Classic SpellBookFrame: the same, below SpellBookSkillLineTabN.
--    * Blizzard Talents & Spellbook (PlayerSpellsFrame): docked outside the
--      right edge, shown while the Spellbook page is up.
-------------------------------------------------------------------------------
local _, ns = ...
local RR = ns.RR
local ipairs, pairs = ipairs, pairs

local ICON = "Interface\\Icons\\Spell_ChargePositive"
local TAB_ART = "Interface\\SpellBook\\SpellBook-SkillLineTab"
local TAB_GAP = 17 -- the classic books space their 32px tabs 49px apart

local sidecars = {} -- host frame -> sidecar button
local pending = false

-------------------------------------------------------------------------------
--  What is out of date
-------------------------------------------------------------------------------
local function Summary()
    local bySpell, order, kept, old = {}, {}, 0, 0
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st and st.outdated then
            old = old + 1
            local e = bySpell[st.name]
            if not e then
                e = { name = st.name, top = st.topRank, replacedBy = st.replacedBy, slots = {}, ranks = {} }
                bySpell[st.name] = e
                order[#order + 1] = e
            end
            e.slots[#e.slots + 1] = st
            if st.rank then e.ranks[st.rank] = true end
        elseif st and st.rawOutdated then
            kept = kept + 1
        end
    end
    table.sort(order, function(a, b) return a.name < b.name end)
    local train = {}
    for name, fam in pairs(RR.families) do
        if RR.TrainLabel(fam) and not RR.IsSpellIgnored(name) then train[#train + 1] = fam end
    end
    table.sort(train, function(a, b) return a.name < b.name end)
    return order, old, kept, train
end

local function RankList(set)
    local list = {}
    for r in pairs(set) do list[#list + 1] = r end
    table.sort(list)
    for i, r in ipairs(list) do list[i] = tostring(r) end
    return #list > 0 and table.concat(list, ", ") or "?"
end

local MAX_SLOTS_LISTED = 3

local function ShowTooltip(b)
    local order, old, kept, train = Summary()
    local tt = GameTooltip
    tt:SetOwner(b, "ANCHOR_RIGHT")
    tt:SetText("RankReminder", 1, 1, 1)
    if old == 0 then
        tt:AddLine("Every spell on your bars is at its highest rank.", 0.4, 0.87, 0.4, true)
    else
        tt:AddLine(string.format("%d action slot%s out of date:", old, old == 1 and "" or "s"), 1, 0.82, 0)
        for _, e in ipairs(order) do
            local name = #e.slots > 1 and (e.name .. "  |cffaaaaaax" .. #e.slots .. "|r") or e.name
            local change = e.replacedBy and ("replaced by " .. e.replacedBy)
                or ("Rank " .. RankList(e.ranks) .. "  >  Rank " .. (e.top or "?"))
            tt:AddDoubleLine(name, change, 1, 0.35, 0.35, 1, 1, 1)
            for i, st in ipairs(e.slots) do
                if i > MAX_SLOTS_LISTED then
                    tt:AddLine(string.format("    and %d more", #e.slots - MAX_SLOTS_LISTED), 0.6, 0.6, 0.6)
                    break
                end
                tt:AddLine("    " .. RR.SlotLabel(st.slot), 0.6, 0.6, 0.6)
            end
        end
    end
    if kept > 0 then
        tt:AddLine(string.format("%d ignored slot%s kept at a lower rank", kept, kept == 1 and "" or "s"), 0.6, 0.6, 0.6)
    end
    if #train > 0 then
        tt:AddLine(" ")
        tt:AddLine("Trainable now:", 1, 0.82, 0)
        for _, fam in ipairs(train) do
            tt:AddDoubleLine(fam.name, RR.TrainLabel(fam), 1, 1, 1, 1, 0.82, 0)
        end
    end
    tt:AddLine(" ")
    if old > 0 then
        if InCombatLockdown() then
            tt:AddLine("Click: update all ranks when combat ends", 0.4, 0.87, 0.4)
        else
            tt:AddLine("Click: update all ranks", 0.4, 0.87, 0.4)
        end
    end
    tt:AddLine("Right-click: options", 0.4, 0.87, 0.4)
    tt:Show()
end

-------------------------------------------------------------------------------
--  The sidecar tab
-------------------------------------------------------------------------------
local function Paint(b)
    local show = RR.db and RR.db.spellbookButton
    b:SetShown(show and (not b.visibleWhen or b.visibleWhen()) and true or false)
    if not show then return end
    if b.place then b.place(b) end
    local old = 0
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st and st.outdated then old = old + 1 end
    end
    b.count:SetText(old > 0 and old or "")
    b.icon:SetDesaturated(old == 0)
    if GameTooltip:IsOwned(b) then ShowTooltip(b) end
end

local function MakeSidecar(host, parent)
    local b = CreateFrame("Button", nil, parent or host)
    b:SetSize(32, 32)
    b:SetFrameLevel((parent or host):GetFrameLevel() + 20)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture(TAB_ART)
    bg:SetSize(64, 64)
    bg:SetPoint("TOPLEFT", -3, 11)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexture(ICON)

    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Buttons\\UI-Quickslot-Depress")

    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -1, 2)
    b.count:SetTextColor(1, 0.3, 0.3)

    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            RR.ToggleOptions()
        else
            RR.UpdateAll()
        end
        if GameTooltip:IsOwned(self) then ShowTooltip(self) end
    end)
    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnShow", Paint)

    sidecars[host] = b
    return b
end

-- Below the last shown school tab (tabs is a list of the book's tab buttons).
local function BelowTabs(b, host, tabs, x, y)
    local last
    for _, tab in ipairs(tabs) do
        if tab:IsShown() then last = tab end
    end
    b:ClearAllPoints()
    if last then
        b:SetPoint("TOP", last, "BOTTOM", 0, -TAB_GAP)
    else
        b:SetPoint("TOPLEFT", host, "TOPRIGHT", x, y)
    end
end

-------------------------------------------------------------------------------
--  Hosts
-------------------------------------------------------------------------------
local function AttachEllesmere()
    local book = _G.EUI_ClassicSpellbook
    if not book or sidecars[book] then return end
    local b = MakeSidecar(book)
    b.place = function(self) BelowTabs(self, book, book.tabs or {}, -32, -65) end
    -- The book rebuilds its tabs as it opens.
    book:HookScript("OnShow", function() C_Timer.After(0, function() Paint(b) end) end)
    Paint(b)
end

local function AttachClassic()
    local book = _G.SpellBookFrame
    if not book or sidecars[book] or _G.PlayerSpellsFrame then return end
    local b = MakeSidecar(book)
    local tabs = {}
    for i = 1, 8 do
        local tab = _G["SpellBookSkillLineTab" .. i]
        if tab then tabs[#tabs + 1] = tab end
    end
    b.place = function(self) BelowTabs(self, book, tabs, -32, -65) end
    book:HookScript("OnShow", function() Paint(b) end)
    Paint(b)
end

local function AttachPlayerSpells()
    local frame = _G.PlayerSpellsFrame
    local page = frame and frame.SpellBookFrame
    if not page or sidecars[page] then return end
    -- Parented to the window (so it is not clipped by the page) and shown
    -- with the Spellbook page.
    local b = MakeSidecar(page, frame)
    b:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60)
    b.visibleWhen = function() return page:IsVisible() end
    page:HookScript("OnShow", function() Paint(b) end)
    page:HookScript("OnHide", function() b:Hide() end)
    Paint(b)
end

function ns.AttachSpellbook()
    if not RR.db then return end
    -- Frames are made only out of combat; the fight's end tries again.
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    AttachEllesmere()
    AttachClassic()
    AttachPlayerSpells()
end

function ns.SpellbookRefresh()
    for _, b in pairs(sidecars) do Paint(b) end
end

-------------------------------------------------------------------------------
--  Events: the books load on demand or are built at login
-------------------------------------------------------------------------------
local hookedEUI = false
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, name)
    if event == "PLAYER_REGEN_ENABLED" then
        if pending then ns.AttachSpellbook() end
        return
    end
    if event == "ADDON_LOADED" and name ~= "Blizzard_PlayerSpells" and name ~= "EllesmereUIForeverEssentials" then
        return
    end
    -- EllesmereUI builds its book when the feature is turned on.
    local eui = _G.EllesmereUI and _G.EllesmereUI._ClassicSpellbook
    if not hookedEUI and eui and type(eui.Apply) == "function" then
        hookedEUI = true
        hooksecurefunc(eui, "Apply", function() ns.AttachSpellbook() end)
    end
    ns.AttachSpellbook()
end)
