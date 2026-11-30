-------------------------------------------------------------------------------
--  RankReminder - Options window and slash commands
--  /rankreminder, /rreminder          open the window
--  /rankreminder update               uprank every old rank on your bars
--  /rankreminder rescan               look for bar buttons again
-------------------------------------------------------------------------------
local ADDON, ns = ...
local RR = ns.RR

local ROW_H = 24
local WIDTH, HEIGHT = 640, 564
local frame, scroll, content, searchBox, summary, copyBtn
local rows, data = {}, {}
local slotButtons = {} -- slot -> names of the visible buttons showing it, rebuilt per render

local SlotLabel = RR.SlotLabel

-------------------------------------------------------------------------------
--  List data: one row per spell, then one row per action slot holding it
-------------------------------------------------------------------------------
local function BuildData()
    wipe(data)
    local bySpell = {}
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st then
            local t = bySpell[st.name] or {}
            bySpell[st.name] = t
            t[#t + 1] = st
        end
    end
    local q = searchBox and searchBox:GetText():lower() or ""
    -- Spells you know, plus bar spells that left your spellbook when a
    -- replacement was learned (their slots still need upranking).
    local fams = {}
    for name, fam in pairs(RR.families) do fams[name] = fam end
    for name, list in pairs(bySpell) do
        if not fams[name] then
            local st = list[1]
            fams[name] = { name = name, topID = st.id, replacedBy = st.replacedBy,
                icon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(st.id) }
        end
    end
    local names = {}
    for name in pairs(fams) do
        if (not RR.db.onlyOnBars or bySpell[name])
           and (q == "" or name:lower():find(q, 1, true)) then
            names[#names + 1] = name
        end
    end
    table.sort(names)
    local old, trainable = 0, 0
    for _, name in ipairs(names) do
        local fam = fams[name]
        data[#data + 1] = { kind = "spell", fam = fam }
        if RR.TrainLabel(fam) and not RR.IsSpellIgnored(name) then trainable = trainable + 1 end
        for _, st in ipairs(bySpell[name] or {}) do
            data[#data + 1] = { kind = "slot", st = st }
            if st.outdated then old = old + 1 end
        end
    end
    return old, trainable
end

-------------------------------------------------------------------------------
--  Rows
-------------------------------------------------------------------------------
local function RowTooltip(row)
    local d = row.data
    if not d then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if d.kind == "spell" then
        if d.fam.topID then GameTooltip:SetSpellByID(d.fam.topID) end
    else
        GameTooltip:SetAction(d.st.slot)
    end
    GameTooltip:Show()
end

local function CreateRow(i)
    local r = CreateFrame("Frame", nil, content)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", content, "RIGHT")
    r:EnableMouse(true)
    r:SetScript("OnEnter", RowTooltip)
    r:SetScript("OnLeave", GameTooltip_Hide)

    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()

    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(20, 20)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    r.check = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
    r.check:SetSize(22, 22)
    r.check:SetPoint("RIGHT", -2, 0)
    r.check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if r.data and r.data.kind == "spell" then
            GameTooltip:SetText("Ignore spell", 1, 1, 1)
            GameTooltip:AddLine("No old-rank outline and no trainable ! for this spell on any bar. Only for your current spec.", nil, nil, nil, true)
        else
            GameTooltip:SetText("Ignore slot", 1, 1, 1)
            GameTooltip:AddLine("Keep this rank in this slot on purpose (downranking). Only for your current spec's bars, and only while this spell is in the slot.", nil, nil, nil, true)
        end
        GameTooltip:Show()
    end)
    r.check:SetScript("OnLeave", GameTooltip_Hide)
    r.check:SetScript("OnClick", function(self)
        local d = r.data
        if not d then return end
        local on = self:GetChecked() and true or false
        if d.kind == "spell" then
            RR.SetSpellIgnored(d.fam.name, on)
        else
            RR.SetSlotIgnored(d.st.slot, d.st.name, on)
        end
    end)

    r.checkLabel = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.checkLabel:SetPoint("RIGHT", r.check, "LEFT", 0, 0)
    r.checkLabel:SetWidth(90)
    r.checkLabel:SetJustifyH("RIGHT")

    r.status = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.status:SetPoint("RIGHT", r.checkLabel, "LEFT", -8, 0)
    r.status:SetWidth(170)
    r.status:SetJustifyH("RIGHT")

    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.text:SetPoint("RIGHT", r.status, "LEFT", -6, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)

    rows[i] = r
    return r
end

local function FillRow(r, d)
    r.data = d
    r.text:ClearAllPoints()
    r.text:SetPoint("RIGHT", r.status, "LEFT", -6, 0)
    if d.kind == "spell" then
        local fam = d.fam
        r.bg:SetColorTexture(1, 1, 1, 0.07)
        r.icon:SetTexture(fam.icon)
        r.icon:Show()
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetFontObject("GameFontNormal")
        r.text:SetText(fam.name .. (fam.topRank and ("  |cffaaaaaaRank " .. fam.topRank .. "|r") or ""))
        local ignored = RR.IsSpellIgnored(fam.name)
        if ignored then
            r.status:SetText("|cff888888ignored|r")
        elseif fam.replacedBy then
            r.status:SetText("|cffff5555replaced by " .. fam.replacedBy .. "|r")
        elseif RR.TrainLabel(fam) then
            r.status:SetText("|cffffd100! " .. RR.TrainLabel(fam) .. " trainable now|r")
        elseif RR.NextLabel(fam) then
            r.status:SetText(string.format("|cffaaaaaa%s at level %d|r", RR.NextLabel(fam), fam.nextLevel))
        elseif fam.topRank then
            r.status:SetText("|cff66dd66up to date|r")
        else
            r.status:SetText("")
        end
        r.checkLabel:SetText("Ignore spell")
        r.check:SetChecked(ignored)
    else
        local st = d.st
        r.bg:SetColorTexture(0, 0, 0, 0)
        r.icon:Hide()
        r.text:SetPoint("LEFT", r, "LEFT", 34, 0)
        r.text:SetFontObject("GameFontHighlightSmall")
        local where = SlotLabel(st.slot)
        local btns = slotButtons[st.slot]
        if btns then where = where .. "  |cff888888(" .. table.concat(btns, ", ", 1, math.min(#btns, 2)) .. ")|r" end
        r.text:SetText(string.format("|cff888888Slot %d|r  %s", st.slot, where))
        local rank = st.rank and ("Rank " .. st.rank) or "unranked"
        if st.outdated then
            r.status:SetText("|cffff5555" .. rank .. " - old rank|r")
        elseif st.rawOutdated then
            r.status:SetText("|cff888888" .. rank .. " - kept on purpose|r")
        else
            r.status:SetText("|cff66dd66" .. rank .. "|r")
        end
        r.checkLabel:SetText("Ignore slot")
        r.check:SetChecked(st.ignoredSlot)
    end
    r:Show()
end

local function Render()
    ns.SlotButtonMap(slotButtons)
    local old, trainable = BuildData()
    for i, d in ipairs(data) do FillRow(rows[i] or CreateRow(i), d) end
    for i = #data + 1, #rows do
        rows[i]:Hide()
        rows[i].data = nil
    end
    content:SetHeight(math.max(1, #data * ROW_H))
    local g = RR.SpecGroup()
    summary:SetText(string.format("%s spec (ignores below are for this spec)  -  |cffff5555%d|r old rank%s on your bars  -  |cffffd100%d|r spell%s with a trainable rank",
        g == 1 and "Primary" or (g == 2 and "Secondary" or ("Spec " .. g)),
        old, old == 1 and "" or "s", trainable, trainable == 1 and "" or "s"))
    local other = g == 1 and 2 or 1
    local n = RR.IgnoreCounts(other) -- spell ignores
    copyBtn.other = other
    copyBtn:SetEnabled(n > 0)
end

function ns.OptionsRefresh()
    if frame and frame:IsShown() then Render() end
end

-------------------------------------------------------------------------------
--  Window
-------------------------------------------------------------------------------
local function Check(parent, label, key, x, y, tip)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetPoint("TOPLEFT", x, y)
    local t = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", c, "RIGHT", 2, 0)
    t:SetText(label)
    c:SetChecked(RR.db[key])
    c:SetScript("OnClick", function(self)
        RR.db[key] = self:GetChecked() and true or false
        RR.Request("data")
    end)
    if tip then
        c:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tip, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", GameTooltip_Hide)
    end
    return c
end

local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function CreateWindow()
    frame = CreateFrame("Frame", "RankReminderOptions", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    tinsert(UISpecialFrames, "RankReminderOptions")

    local title = frame.TitleText or frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if not frame.TitleText then title:SetPoint("TOP", 0, -5) end
    title:SetText("RankReminder")

    Check(frame, "Red outline on old ranks", "glow", 14, -30,
        "Outlines action buttons that hold a lower rank than your spellbook's highest. Never shown in combat.")
    Check(frame, "Yellow ! when a rank is trainable", "marker", 214, -30,
        "Marks the lower left corner of a button when a higher rank can be trained at your level.")
    Check(frame, "Show ! in combat", "markerInCombat", 444, -30)
    Check(frame, "Tooltip notes", "tooltip", 14, -54,
        "Adds a line to action button tooltips about a newer rank in the spellbook or at the trainer.")
    Check(frame, "Chat message on level up", "chatOnLevel", 214, -54,
        "Lists the ranks that became trainable when you level up.")
    Check(frame, "Only spells on my bars", "onlyOnBars", 444, -54)
    Check(frame, "Spellbook sidecar button", "spellbookButton", 14, -78,
        "A tab on the side of your spellbook: click to update all ranks, hover to see what is out of date.")

    searchBox = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    searchBox:SetSize(150, 20)
    searchBox:SetPoint("TOPLEFT", 22, -108)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function() ns.OptionsRefresh() end)
    searchBox:SetScript("OnEscapePressed", searchBox.ClearFocus)
    local hint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 4, 0)
    hint:SetText("Search spells")
    searchBox:HookScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)

    local update = Button(frame, "Update all ranks", 130, function() RR.UpdateAll() end)
    update:SetPoint("TOPRIGHT", -16, -106)
    update:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Update all ranks", 1, 1, 1)
        GameTooltip:AddLine("Swaps every old rank on your current spec's bars for the highest rank you know. Ignored slots and spells are left alone. For your other spec's bars, switch spec and run it again.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    update:SetScript("OnLeave", GameTooltip_Hide)
    local rescan = Button(frame, "Rescan", 80, function() RR.Request("book", "fullsweep") end)
    rescan:SetPoint("RIGHT", update, "LEFT", -6, 0)

    copyBtn = Button(frame, "Copy other spec's ignores", 170, function(self)
        local n = RR.CopySpellIgnores(self.other)
        RR.Print(string.format("Copied %d spell ignore%s from your other spec.", n, n == 1 and "" or "s"))
    end)
    copyBtn:SetPoint("RIGHT", rescan, "LEFT", -6, 0)
    copyBtn:SetScript("OnEnter", function(self)
        local spells, slots = RR.IgnoreCounts(self.other)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Copy other spec's ignores", 1, 1, 1)
        GameTooltip:AddLine(string.format("Adds the other spec's %d ignored spell%s to this spec. Its %d slot ignore%s stay with it, since each spec has its own bar layout.",
            spells, spells == 1 and "" or "s", slots, slots == 1 and "" or "s"), nil, nil, nil, true)
        GameTooltip:Show()
    end)
    copyBtn:SetScript("OnLeave", GameTooltip_Hide)

    summary = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetPoint("TOPLEFT", 18, -136)
    summary:SetPoint("RIGHT", -18, 0)
    summary:SetJustifyH("LEFT")

    scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -154)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 46, 1)
    scroll:SetScrollChild(content)

    frame:SetScript("OnShow", function() RR.Request("sweep") end)
end

function RR.ToggleOptions()
    if not RR.db then return end
    if not frame then CreateWindow() end
    frame:SetShown(not frame:IsShown())
end

function RR.OpenOptions()
    if not RR.db then return end
    if not frame then CreateWindow() end
    frame:Show()
    frame:Raise()
end

-------------------------------------------------------------------------------
--  Game menu > Options > AddOns > RankReminder: a page that launches the window
-------------------------------------------------------------------------------
local function CreateSettingsPage()
    local page = CreateFrame("Frame")
    page.name = "RankReminder"

    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
    title:SetText("RankReminder" .. (version and ("  |cff888888v" .. version .. "|r") or ""))

    local desc = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    desc:SetPoint("RIGHT", page, "RIGHT", -16, 0)
    desc:SetJustifyH("LEFT")
    desc:SetText("Outlines action buttons holding an old spell rank in red, marks spells with a trainable rank with a yellow !, and upranks your bars on demand.\n\nSpells, the bar slots they sit on and the ignore options for downranking are in the RankReminder window. Ignores are kept per spec, since each spec has its own bars; display options are shared.")

    local open = Button(page, "Open RankReminder", 180, function()
        -- The game's options window would sit over ours; close it first.
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        RR.OpenOptions()
    end)
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -16)

    local update = Button(page, "Update all ranks now", 180, function() RR.UpdateAll() end)
    update:SetPoint("LEFT", open, "RIGHT", 8, 0)

    local slash = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    slash:SetPoint("TOPLEFT", open, "BOTTOMLEFT", 0, -14)
    slash:SetText("/rankreminder or /rreminder opens the window   -   /rankreminder update upranks your bars")

    local minimap = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    minimap:SetSize(26, 26)
    minimap:SetPoint("TOPLEFT", slash, "BOTTOMLEFT", -4, -14)
    local minimapLabel = minimap:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    minimapLabel:SetPoint("LEFT", minimap, "RIGHT", 4, 1)
    minimapLabel:SetText("Show the minimap button")
    minimap:SetHitRectInsets(0, -(minimapLabel:GetStringWidth() + 8), 0, 0)
    minimap:SetScript("OnClick", function(self) RR.SetMinimapShown(self:GetChecked()) end)
    minimap:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show the minimap button", 1, 1, 1)
        GameTooltip:AddLine("Click it to open the RankReminder window, shift-click to uprank your bars, " ..
            "right-click for this page. It's also in the addon compartment either way.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    minimap:SetScript("OnLeave", GameTooltip_Hide)
    page:SetScript("OnShow", function() minimap:SetChecked(RR.IsMinimapShown()) end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(page, page.name)
        Settings.RegisterAddOnCategory(category)
        RR.settingsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(page)
    end
end
CreateSettingsPage()

-- Minimap addon compartment (## AddonCompartmentFunc in the TOC).
function RankReminder_OnAddonCompartmentClick()
    RR.ToggleOptions()
end

-------------------------------------------------------------------------------
--  Slash commands
-------------------------------------------------------------------------------
SLASH_RANKREMINDER1 = "/rankreminder"
SLASH_RANKREMINDER2 = "/rreminder"
SlashCmdList.RANKREMINDER = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "update" then
        RR.UpdateAll()
    elseif msg == "rescan" then
        RR.Request("book", "fullsweep")
        RR.Print("Rescanning spellbook and action buttons.")
    elseif msg == "minimap" then
        RR.SetMinimapShown(not RR.IsMinimapShown())
        RR.Print("The minimap button is " .. (RR.IsMinimapShown() and "shown" or "hidden") .. ".")
    elseif msg:find("^debug") then
        RR.Debug(strtrim(msg:sub(6)))
    elseif msg == "help" then
        RR.Print("/rankreminder - options   |   /rankreminder update - uprank your bars   |   /rankreminder rescan   |   /rankreminder minimap - show/hide the minimap button   |   /rankreminder debug <spell>")
    else
        RR.ToggleOptions()
    end
end
