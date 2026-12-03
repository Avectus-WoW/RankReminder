-------------------------------------------------------------------------------
--  RankReminder - Core
--  Reads the spellbook (highest known rank per spell, unlearned ranks and the
--  level they unlock at), reads the 180 action slots, and works out per slot:
--    * outdated  - the slot holds a lower rank than the spellbook's highest
--    * trainable - a higher rank than you know is trainable at your level
--  Everything is keyed by action slot, so it works with any bar addon
--  (Blizzard, EllesmereUI, Bartender4, ElvUI, Dominos): they all place spells
--  into the same game action slots.
--
--  Fully event driven: every event only marks what is stale, and one refresh
--  runs on the next frame for everything that fired in this one.
-------------------------------------------------------------------------------
local ADDON, ns = ...

local RR = {}
ns.RR = RR
_G.RankReminder = RR

local pairs, ipairs, next, select, type, tonumber, pcall, wipe = pairs, ipairs, next, select, type, tonumber, pcall, wipe
local C_SpellBook, C_Spell = C_SpellBook, C_Spell

local PLAYER = (Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
local ITEM_TYPE = Enum.SpellBookItemType or {}
local TYPE_SPELL, TYPE_FUTURE = ITEM_TYPE.Spell, ITEM_TYPE.FutureSpell
local IsLowRank = C_SpellBook.IsSpellBookItemLowRank

RR.MAX_SLOT = 180

local issecret = issecretvalue or function() return false end
local function Plain(v, kind)
    if v ~= nil and not issecret(v) and type(v) == (kind or "number") then return v end
end
ns.Plain = Plain

RR.families   = {} -- spell name -> { name, icon, ranks = {[rank]=id}, future = {[rank]=level|false}, topID, topRank, trainRank, trainLevel }
RR.familyOfID = {} -- known spell id -> family name
RR.rankOfID   = {} -- known spell id -> rank number
RR.states     = {} -- action slot -> state (see BuildState)
RR.playerLevel = UnitLevel("player") or 1
RR.inCombat = false

local BRAND = "|cff4fc3f7RankReminder:|r "
function RR.Print(msg) DEFAULT_CHAT_FRAME:AddMessage(BRAND .. msg) end

-------------------------------------------------------------------------------
--  Saved variables
-------------------------------------------------------------------------------
local DEFAULTS = {
    glow = true,           -- red outline on old ranks (never in combat)
    marker = true,         -- yellow "!" when a new rank is trainable
    markerInCombat = true, -- keep the "!" up during combat
    tooltip = true,        -- extra lines in action button tooltips
    chatOnLevel = true,    -- list newly trainable ranks on level up
    onlyOnBars = false,    -- options list: only spells placed on a bar
    spellbookButton = true, -- update-all button on the spellbook
}

function RR.InitDB()
    RankReminderDB = type(RankReminderDB) == "table" and RankReminderDB or {}
    for k, v in pairs(DEFAULTS) do
        if RankReminderDB[k] == nil then RankReminderDB[k] = v end
    end
    local c = type(RankReminderCharDB) == "table" and RankReminderCharDB or {}
    RankReminderCharDB = c
    -- Both ignore lists are per spec group: each spec has its own bar profile.
    c.ignoreSpell = c.ignoreSpell or {} -- [specGroup][name] = true
    c.ignoreSlot = c.ignoreSlot or {}   -- [specGroup][slot] = spell name
    c.trainer = c.trainer or {}         -- [name][rank] = required level (seen at a trainer)
    -- 1.0 kept spell ignores for the whole character ([name] = true): keep
    -- them for both specs.
    local flat
    for k, v in pairs(c.ignoreSpell) do
        if type(k) == "string" and v == true then
            flat = flat or {}
            flat[k] = true
            c.ignoreSpell[k] = nil
        end
    end
    if flat then
        for g = 1, 2 do
            local t = c.ignoreSpell[g] or {}
            c.ignoreSpell[g] = t
            for name in pairs(flat) do t[name] = true end
        end
    end
    RR.db, RR.char = RankReminderDB, c
end

-------------------------------------------------------------------------------
--  Spec group (dual spec). Each spec has its own bars (and usually its own
--  bar addon profile), so ignores are kept per spec.
-------------------------------------------------------------------------------
local function QueryGroup(fn)
    if type(fn) ~= "function" then return end
    local ok, g = pcall(fn)
    g = ok and Plain(g)
    if g and g >= 1 then return g end
end

-- Asks the game. The classic dual spec call and the modern one can disagree
-- (the modern one may always answer 1), so a group other than 1 from either wins.
function RR.ReadSpecGroup()
    local a = QueryGroup(_G.GetActiveTalentGroup)
    local b = QueryGroup(C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup)
    if a and a ~= 1 then return a end
    if b and b ~= 1 then return b end
    return a or b or 1
end

RR.specGroup = 1
function RR.SpecGroup() return RR.specGroup end

-- Returns true when the active spec group changed.
function RR.UpdateSpecGroup(g)
    g = Plain(g) or RR.ReadSpecGroup()
    if g == RR.specGroup then return false end
    RR.specGroup = g
    return true
end

local function SpecTable(key, g, create)
    local all = RR.char and RR.char[key]
    if not all then return end
    g = g or RR.specGroup
    local t = all[g]
    if not t and create then
        t = {}
        all[g] = t
    end
    return t
end

function RR.IsSpellIgnored(name, g)
    local t = SpecTable("ignoreSpell", g)
    return t ~= nil and t[name] == true
end

function RR.IsSlotIgnored(slot, name, g)
    local t = SpecTable("ignoreSlot", g)
    return t ~= nil and t[slot] == name
end

function RR.SetSpellIgnored(name, on)
    SpecTable("ignoreSpell", nil, true)[name] = on and true or nil
    RR.Request("slots")
end

function RR.SetSlotIgnored(slot, name, on)
    local t = SpecTable("ignoreSlot", nil, true)
    if on then t[slot] = name elseif t[slot] == name then t[slot] = nil end
    RR.MarkSlot(slot)
end

-- How many ignores a spec group has (for the options window).
function RR.IgnoreCounts(g)
    local spells, slots = 0, 0
    for _ in pairs(SpecTable("ignoreSpell", g) or {}) do spells = spells + 1 end
    for _ in pairs(SpecTable("ignoreSlot", g) or {}) do slots = slots + 1 end
    return spells, slots
end

-- Copies the other spec's spell ignores into this one (slot ignores stay:
-- the other spec's bars are laid out differently).
function RR.CopySpellIgnores(from)
    local src = SpecTable("ignoreSpell", from)
    if not src or from == RR.specGroup then return 0 end
    local dst, n = SpecTable("ignoreSpell", nil, true), 0
    for name in pairs(src) do
        if not dst[name] then n = n + 1 end
        dst[name] = true
    end
    RR.Request("slots")
    return n
end

-------------------------------------------------------------------------------
--  Spellbook
-------------------------------------------------------------------------------
local function RankOf(text)
    text = Plain(text, "string")
    if not text or text == "" then return nil end
    return tonumber(text:match("(%d+)"))
end

local function SpellRank(id)
    local ok, sub = pcall(C_Spell.GetSpellSubtext, id)
    return ok and RankOf(sub) or nil
end

-- The level an unlearned rank unlocks at, from whichever API this client has.
local function LevelLearned(slot, id)
    local f = C_SpellBook.GetSpellBookItemLevelLearned
    if f then
        local ok, l = pcall(f, slot, PLAYER)
        l = ok and Plain(l)
        if l and l > 0 then return l end
    end
    f = C_Spell.GetSpellLevelLearned or _G.GetSpellLevelLearned
    if f and id then
        local ok, l = pcall(f, id)
        l = ok and Plain(l)
        if l and l > 0 then return l end
    end
    return false
end

local function Family(name, icon)
    local fam = RR.families[name]
    if not fam then
        fam = { name = name, icon = icon, ranks = {}, future = {} }
        RR.families[name] = fam
    end
    return fam
end

function RR.ScanSpellbook()
    wipe(RR.families)
    wipe(RR.familyOfID)
    wipe(RR.rankOfID)
    for line = 1, (C_SpellBook.GetNumSpellBookSkillLines() or 0) do
        local li = C_SpellBook.GetSpellBookSkillLineInfo(line)
        -- offSpecID: the other spec's lines, listed but not castable
        if li and not li.offSpecID then
            for slot = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(slot, PLAYER)
                local t = info and info.itemType
                if info and not info.isPassive and (t == TYPE_SPELL or (TYPE_FUTURE and t == TYPE_FUTURE)) then
                    -- actionID is the base id (what a bar holds); spellID can be an override
                    local id = Plain(info.actionID) or Plain(info.spellID)
                    local name = Plain(info.name, "string")
                    if id and name then
                        local fam = Family(name, info.iconID)
                        local rank = RankOf(info.subName) or SpellRank(id) or RR.DataRank(id)
                        if t == TYPE_SPELL then
                            RR.familyOfID[id] = name
                            if rank then
                                RR.rankOfID[id] = rank
                                fam.ranks[rank] = id
                            end
                            if not (IsLowRank and IsLowRank(slot, PLAYER)) then
                                fam.icon = info.iconID or fam.icon
                                fam.unrankedTop = id
                            end
                        elseif rank then
                            local lvl = LevelLearned(slot, id)
                            if lvl or fam.future[rank] == nil then fam.future[rank] = lvl end
                        end
                    end
                end
            end
        end
    end
    -- Highest known rank per family. A family with only future ranks is not
    -- one you know yet: dropped.
    for name, fam in pairs(RR.families) do
        local top
        for r in pairs(fam.ranks) do
            if not top or r > top then top = r end
        end
        fam.topRank = top
        fam.topID = top and fam.ranks[top] or fam.unrankedTop
        if not fam.topID then RR.families[name] = nil end
    end
    RR.UpdateAllTrainable()
end

-------------------------------------------------------------------------------
--  Bundled trainer data (RankData.lua): this class's ranks by spell id
-------------------------------------------------------------------------------
local classData, dataByID
local function ClassData()
    if classData == nil then
        local _, token = UnitClass("player")
        classData = (ns.RankData and token and ns.RankData[token]) or false
        dataByID = {}
        if classData then
            for name, ranks in pairs(classData) do
                for r, e in ipairs(ranks) do
                    if e[2] ~= 0 then dataByID[e[2]] = { name = name, rank = r } end
                end
            end
        end
    end
    return classData, dataByID
end

-- The bundled ranks of a family: by the id of any rank you know, else by name.
local function DataRanks(fam)
    local data, byID = ClassData()
    if not data then return nil end
    for _, id in pairs(fam.ranks) do
        local hit = byID[id]
        if hit then return data[hit.name] end
    end
    local hit = fam.topID and byID[fam.topID]
    return data[hit and hit.name or fam.name]
end

-- A rank number for a spell id the spellbook gave no rank text for.
function RR.DataRank(id)
    local _, byID = ClassData()
    local hit = byID and byID[id]
    return hit and hit.rank or nil
end

-- Every rank above what you know with the level it is learned at. Sources,
-- later ones winning: bundled data (trainer-sold ranks only), the
-- spellbook's unlearned ranks, and what your trainer actually listed.
local merged = {}
local function MergedRanks(fam)
    wipe(merged)
    local top = fam.topRank
    if not top then return merged end
    local data = DataRanks(fam)
    if data then
        for r, e in ipairs(data) do
            if r > top and not e[3] then merged[r] = e[1] end
        end
    end
    -- The spellbook can list book-only ranks (Ahn'Qiraj tomes) as future spells
    -- too; the data's not-sold flag wins over it.
    for r, lvl in pairs(fam.future) do
        local e = data and data[r]
        if lvl and r > top and not (e and e[3]) then merged[r] = lvl end
    end
    local seen = RR.char and RR.char.trainer[fam.name]
    if seen then
        for r, lvl in pairs(seen) do
            if r > top then merged[r] = lvl end
        end
    end
    return merged
end

-- Spells replaced outright by another (RankData.lua): Cure Poison -> Abolish
-- Poison, Purify -> Cleanse, ... [old id] = { new id, level, not-sold flag }.
local replacedBy
local function Replacement(id)
    if replacedBy == nil then
        local _, token = UnitClass("player")
        replacedBy = (ns.ReplacedBy and token and ns.ReplacedBy[token]) or false
    end
    return replacedBy and replacedBy[id] or nil
end

local function SpellName(id)
    local ok, n = pcall(C_Spell.GetSpellName, id)
    return ok and Plain(n, "string") or nil
end

local function UpdateTrainable(fam)
    local level = RR.playerLevel
    local tr, tl, nr, nl
    for r, lvl in pairs(MergedRanks(fam)) do
        if lvl <= level then
            if not tr or r > tr then tr, tl = r, lvl end
        elseif not nr or r < nr then
            nr, nl = r, lvl
        end
    end
    fam.trainRank, fam.trainLevel = tr, tl
    fam.nextRank, fam.nextLevel = nr, nl
    fam.trainName, fam.nextName = nil, nil
    local rep = fam.topID and Replacement(fam.topID)
    fam.replacedBy = rep and RR.familyOfID[rep[1]] or nil
    -- A replacement you do not know yet, sold by the trainer.
    if rep and not fam.replacedBy and not rep[3] then
        local name = SpellName(rep[1]) or "a better spell"
        if rep[2] <= level then
            fam.trainName = name
            if not tr then fam.trainLevel = rep[2] end
        elseif not nr then
            fam.nextName, fam.nextLevel = name, rep[2]
        end
    end
end

-- "Rank 3" or "Abolish Poison": what you can train now / next for a spell.
function RR.TrainLabel(fam)
    return fam.trainRank and ("Rank " .. fam.trainRank) or fam.trainName
end

function RR.NextLabel(fam)
    return fam.nextRank and ("Rank " .. fam.nextRank) or fam.nextName
end

-------------------------------------------------------------------------------
--  Action slots
-------------------------------------------------------------------------------
local function BuildState(slot, id, st)
    local name = RR.familyOfID[id] or SpellName(id)
    local fam = name and RR.families[name]
    -- Replaced by a spell you know (Cure Poison with Abolish Poison known):
    -- an old rank of that spell. The slot keeps its own name, so "Ignore
    -- spell" on Cure Poison keeps Cure Poison.
    local rep = Replacement(id)
    local repName = rep and RR.familyOfID[rep[1]]
    local repFam = repName and RR.families[repName]
    if not (fam or repFam) then return nil end -- not a player spellbook spell (pet, item, profession...)

    local rank = RR.rankOfID[id] or SpellRank(id) or RR.DataRank(id)
    local outdated = false
    if repFam then
        outdated = true
    elseif fam.topID and fam.topID ~= id then
        if rank and fam.topRank then
            outdated = rank < fam.topRank
        elseif IsLowRank then
            local s, bank = C_SpellBook.FindSpellBookSlotForSpell(id)
            outdated = s ~= nil and bank == PLAYER and IsLowRank(s, PLAYER) == true
        end
    end

    local ignSpell = RR.IsSpellIgnored(name)
    local ignSlot = RR.IsSlotIgnored(slot, name)
    -- The slot's previous table is refilled: no garbage per refresh.
    st = st or {}
    local top = repFam or fam
    st.slot, st.id, st.name, st.rank = slot, id, name, rank
    st.topID, st.topRank = top.topID, top.topRank
    st.replacedBy = repFam and repFam.name or nil
    st.rawOutdated = outdated
    st.outdated = outdated and not ignSpell and not ignSlot
    -- Nothing to train for a spell already replaced by one you know.
    local trainable = fam and not repFam and not ignSpell
    st.trainRank = trainable and fam.trainRank or nil
    st.trainLabel = trainable and RR.TrainLabel(fam) or nil
    st.trainLevel = fam and fam.trainLevel
    st.ignoredSpell, st.ignoredSlot = ignSpell, ignSlot
    return st
end

local function RefreshSlot(slot)
    local kind, id = GetActionInfo(slot)
    -- Secret in combat: keep what was read before the fight.
    if issecret(kind) or issecret(id) then return end
    if kind == "spell" and type(id) == "number" then
        RR.states[slot] = BuildState(slot, id, RR.states[slot])
    else
        RR.states[slot] = nil
    end
end
RR.RefreshSlot = RefreshSlot

function RR.RefreshSlots()
    for slot = 1, RR.MAX_SLOT do RefreshSlot(slot) end
end

-- Trainable ranks depend on the spellbook, your level and trainer data only.
function RR.UpdateAllTrainable()
    for _, fam in pairs(RR.families) do UpdateTrainable(fam) end
end

-------------------------------------------------------------------------------
--  Slot names (the game's default page layout)
-------------------------------------------------------------------------------
local PAGE_NAMES = {
    [1] = "Action Bar 1", [2] = "Action Bar 1 (page 2)",
    [3] = "Right Bar", [4] = "Right Bar 2",
    [5] = "Bottom Right Bar", [6] = "Bottom Left Bar",
    [7] = "Bar 1 - form/stance 1", [8] = "Bar 1 - form/stance 2",
    [9] = "Bar 1 - form/stance 3", [10] = "Bar 1 - form/stance 4",
    [11] = "Bar 1 - bonus page", [12] = "Bar 1 - extra page",
    [13] = "Bar 6", [14] = "Bar 7", [15] = "Bar 8",
}

function RR.SlotLabel(slot)
    local page = math.floor((slot - 1) / 12) + 1
    local index = (slot - 1) % 12 + 1
    return string.format("%s #%d", PAGE_NAMES[page] or ("Page " .. page), index)
end

-------------------------------------------------------------------------------
--  Trainer: remember the level every rank is listed at
-------------------------------------------------------------------------------
function RR.ScanTrainer()
    if not (GetNumTrainerServices and GetTrainerServiceInfo) then return end
    if IsTradeskillTrainer and IsTradeskillTrainer() then return end
    local changed = false
    for i = 1, (GetNumTrainerServices() or 0) do
        local name, sub, category = GetTrainerServiceInfo(i)
        local rank = RankOf(sub)
        name = Plain(name, "string")
        if name and rank and category ~= "header" then
            local lvl = GetTrainerServiceLevelReq and Plain(GetTrainerServiceLevelReq(i))
            if (not lvl or lvl == 0) and category == "available" then lvl = RR.playerLevel end
            if lvl and lvl > 0 then
                local t = RR.char.trainer[name] or {}
                RR.char.trainer[name] = t
                if t[rank] ~= lvl then t[rank] = lvl; changed = true end
            end
        end
    end
    if changed then
        RR.UpdateAllTrainable()
        RR.Request("slots")
    end
end

-------------------------------------------------------------------------------
--  Refresh scheduling: at most one refresh per frame, doing only what was asked
--    book      re-read the spellbook (waits for combat to end), then all slots
--    slots     re-read all 180 action slots
--    sweep     look for new bar buttons (cheap: known bars and libraries)
--    fullsweep the same plus one walk of every frame (login, /rankreminder rescan)
--    data      a display setting changed: redraw everything
--  RR.MarkSlot(slot) re-reads one slot. A request with nothing (paging) only
--  redraws the buttons whose slot changed.
-------------------------------------------------------------------------------
local want = { book = false, slots = false, sweep = false, full = false, data = false }
local dirty = {} -- slots to re-read
local scheduled, announce = false, false
local lastTrainable = {}
RR.version = 0   -- bumped whenever what a button should show may have changed

local function Announce()
    local list = {}
    for name, fam in pairs(RR.families) do
        local label = RR.TrainLabel(fam)
        if label and label ~= lastTrainable[name] and not RR.IsSpellIgnored(name) then
            list[#list + 1] = fam.trainRank and (name .. " (" .. label .. ")") or (label .. " (replaces " .. name .. ")")
        end
    end
    if #list > 0 then
        table.sort(list)
        RR.Print("New ranks trainable: |cffffd100" .. table.concat(list, ", ") .. "|r")
    end
end

local function RememberTrainable()
    wipe(lastTrainable)
    for name, fam in pairs(RR.families) do lastTrainable[name] = RR.TrainLabel(fam) end
end

local function Flush()
    scheduled = false
    if not RR.db then return end
    local changed = false
    if want.sweep then
        ns.SweepButtons(want.full)
        want.sweep, want.full = false, false
    end
    -- Nothing that matters is learned in combat (forms and overrides fire
    -- SPELLS_CHANGED a lot): the book is read when the fight ends.
    if want.book and not InCombatLockdown() then
        want.book = false
        -- A missed spec event would leave the other spec's ignores active.
        if RR.UpdateSpecGroup() then want.data = true end
        RR.ScanSpellbook()
        if announce then
            announce = false
            if RR.db.chatOnLevel then Announce() end
        end
        RememberTrainable()
        want.slots = true
    end
    if want.slots then
        want.slots = false
        wipe(dirty)
        RR.RefreshSlots()
        changed = true
    elseif next(dirty) then
        for slot in pairs(dirty) do RefreshSlot(slot) end
        wipe(dirty)
        changed = true
    end
    if want.data then
        want.data = false
        changed = true
    end
    if changed then
        RR.version = RR.version + 1
        if ns.SpellbookRefresh then ns.SpellbookRefresh() end
    end
    ns.UpdateAllButtons()
    if ns.OptionsRefresh then ns.OptionsRefresh() end
end

local function Kick()
    if not scheduled then
        scheduled = true
        C_Timer.After(0, Flush)
    end
end

function RR.Request(...)
    for i = 1, select("#", ...) do
        local what = select(i, ...)
        if what == "fullsweep" then
            want.sweep, want.full = true, true
        else
            want[what] = true
        end
    end
    Kick()
end

function RR.MarkSlot(slot)
    dirty[slot] = true
    Kick()
end

-------------------------------------------------------------------------------
--  Update all: swap every old rank on the bars for the highest one
-------------------------------------------------------------------------------
local pendingUpdate = false
local PickupSpell = C_Spell.PickupSpell or _G.PickupSpell
local GetSpellName = C_Spell.GetSpellName

-- The spell ID on the cursor, or nil when it holds anything else.
local function CursorSpell()
    local kind, _, _, id = GetCursorInfo()
    if kind ~= "spell" then return nil end
    return Plain(id)
end

-- Is `id` this spell, or another rank of it (same family or same name)?
local function SameSpell(id, wantID, wantFamily)
    if not id then return false end
    if id == wantID then return true end
    local fam = RR.familyOfID[id] or GetSpellName(id)
    return fam ~= nil and fam == wantFamily
end

-- Swaps one slot's old rank for the highest one. Every step is checked, and
-- the cursor is only cleared when it holds what we expect: never a spell the
-- slot had that we didn't mean to take off. Returns "ok", "skip" (nothing
-- changed) or "stuck" (something unexpected is left on the cursor).
local function SwapSlot(slot, st)
    -- The slot must still hold exactly the spell the scan saw.
    local kind, id = GetActionInfo(slot)
    if kind ~= "spell" or Plain(id) ~= st.id then return "skip" end

    -- The new spell's family: a replacing spell (Abolish Poison) has its own.
    local newFamily = st.replacedBy or st.name
    local oldFamily = RR.familyOfID[st.id] or st.name

    PickupSpell(st.topID)
    local newID = CursorSpell()
    if not SameSpell(newID, st.topID, newFamily) then
        -- The pickup failed (spellbook mid-change, e.g. right after a spec
        -- switch). Nothing was taken off the bar; the cursor was empty before
        -- (UpdateAll checks), so whatever is on it now came from the pickup.
        if GetCursorInfo() then ClearCursor() end
        return "skip"
    end

    PlaceAction(slot)
    -- Judged by the cursor, not the slot: the slot's contents may not read
    -- back changed in the same frame. The slot is checked afterwards
    -- (VerifySwapped).
    local onCursor = CursorSpell()
    if onCursor == newID then
        -- Not placed: the new rank came from the spellbook, dropping it loses nothing.
        ClearCursor()
        return "skip"
    end
    if not GetCursorInfo() then
        -- Placed, and the old rank went nowhere (a rank you no longer know,
        -- like Swipe Rank 4 once Rank 5 replaced it, may not come back onto
        -- the cursor). VerifySwapped makes sure the slot isn't left empty.
        return "ok"
    end
    if SameSpell(onCursor, st.id, oldFamily) then
        ClearCursor() -- the old rank, swapped out
        return "ok"
    end
    return "stuck"
end

-- Puts the highest rank into a slot the swap left empty. Only ever fills an
-- empty slot, out of combat, with an empty cursor. True when it's there.
local function Refill(slot, topID, family)
    if InCombatLockdown() or GetCursorInfo() or GetActionInfo(slot) then return false end
    PickupSpell(topID)
    if not SameSpell(CursorSpell(), topID, family) then
        if GetCursorInfo() then ClearCursor() end
        return false
    end
    PlaceAction(slot)
    -- Anything left is our own pickup (the slot was empty): drop it.
    if GetCursorInfo() then ClearCursor() end
    return true
end

-- After a run: every slot we swapped must hold a spell. One the game emptied
-- (seen with a spell that can't be downranked, swapped on the other spec's
-- bars) gets the highest rank back; if even that fails, the player is told.
local function VerifySwapped(swapped, attempt)
    local lost = {}
    for slot, entry in pairs(swapped) do
        if GetActionInfo(slot) then
            swapped[slot] = nil -- holds a spell: fine
        elseif not (attempt == 1 and Refill(slot, entry.topID, entry.family)) then
            lost[#lost + 1] = entry.label .. " (" .. RR.SlotLabel(slot) .. ")"
            swapped[slot] = nil
        end
        -- A refilled slot stays in the list and is checked on the next pass.
    end
    if attempt == 1 and next(swapped) then
        C_Timer.After(0.5, function() VerifySwapped(swapped, 2) end)
    end
    if #lost > 0 then
        RR.Print("|cffff5555The game emptied a slot while upranking and it couldn't be refilled:|r "
            .. table.concat(lost, ", ") .. ". Please put the spell back by hand.")
    end
end

function RR.UpdateAll()
    if InCombatLockdown() then
        pendingUpdate = true
        RR.Print("In combat - your bars will be upranked when combat ends.")
        return
    end
    if GetCursorInfo() then
        RR.Print("Your cursor is holding something - drop it and try again.")
        return
    end
    pendingUpdate = false
    RR.ScanSpellbook()
    RR.RefreshSlots()
    local count, kept, skipped = 0, 0, 0
    local swapped = {}
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st and st.rawOutdated then
            if st.outdated and st.topID then
                local result = SwapSlot(slot, st)
                if result == "ok" then
                    count = count + 1
                    swapped[slot] = { topID = st.topID, family = st.replacedBy or st.name,
                                      label = st.replacedBy or st.name }
                elseif result == "skip" then
                    skipped = skipped + 1
                else
                    -- Never clear something we can't account for: stop and
                    -- leave it on the cursor for the player to place.
                    RR.Print("Stopped at " .. RR.SlotLabel(slot) .. ": your cursor holds something unexpected. Place it on a bar, then try again.")
                    break
                end
            else
                kept = kept + 1
            end
        end
    end
    local msg = count == 1 and "Upranked 1 action slot." or ("Upranked " .. count .. " action slots.")
    if kept > 0 then msg = msg .. " (" .. kept .. " ignored slot" .. (kept == 1 and "" or "s") .. " left as is.)" end
    if skipped > 0 then
        msg = msg .. " " .. skipped .. " slot" .. (skipped == 1 and "" or "s") .. " couldn't be changed right now and were left alone; try again in a moment."
    end
    RR.Print(msg)
    -- A moment later (a slot can read back late), then once more after a refill.
    if next(swapped) then C_Timer.After(0.5, function() VerifySwapped(swapped, 1) end) end
    RR.Request("slots")
end

-------------------------------------------------------------------------------
--  Tooltip text for an action slot (used by the tooltip hook)
-------------------------------------------------------------------------------
function RR.TooltipLines(slot)
    local st = RR.states[slot]
    if not st then return end
    local lines = {}
    if st.outdated then
        if st.replacedBy then
            lines[#lines + 1] = { st.replacedBy .. " replaces this spell and is in your spellbook", 1, 0.3, 0.3 }
        else
            lines[#lines + 1] = { string.format("New rank available in your spellbook: Rank %d (this button: Rank %s)",
                st.topRank or 0, st.rank or "?"), 1, 0.3, 0.3 }
        end
    elseif st.rawOutdated then
        lines[#lines + 1] = { "Older spell kept on purpose (ignored in RankReminder)", 0.6, 0.6, 0.6 }
    end
    if st.trainRank then
        lines[#lines + 1] = { string.format("Rank %d is trainable now (level %d) - visit your trainer", st.trainRank, st.trainLevel or 0), 1, 0.82, 0 }
    elseif st.trainLabel then
        lines[#lines + 1] = { string.format("%s replaces this spell and is trainable now (level %d) - visit your trainer", st.trainLabel, st.trainLevel or 0), 1, 0.82, 0 }
    end
    return lines
end

-------------------------------------------------------------------------------
--  /rankreminder debug [spell]: what the addon sees, for bug reports
-------------------------------------------------------------------------------
function RR.Debug(query)
    RR.ScanSpellbook()
    RR.RefreshSlots()
    local nFam, nSlots, nOld = 0, 0, 0
    for _ in pairs(RR.families) do nFam = nFam + 1 end
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st then
            nSlots = nSlots + 1
            if st.outdated then nOld = nOld + 1 end
        end
    end
    local _, total, withOverlay = ns.DebugButtons(nil)
    local data = ClassData()
    RR.Print(string.format("spec group %d (talent group %s, spec group api %s)", RR.specGroup,
        tostring((QueryGroup(_G.GetActiveTalentGroup))),
        tostring((QueryGroup(C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup)))))
    RR.Print(string.format("level %d, spec %d, %d spells known, %d bar slots with spells (%d old), %d buttons tracked (%d with overlay), class data %s",
        RR.playerLevel, RR.SpecGroup(), nFam, nSlots, nOld, total, withOverlay, data and "loaded" or "MISSING"))
    if not query or query == "" then return end

    local fam
    for name, f in pairs(RR.families) do
        if name:lower() == query then fam = f break end
    end
    if not fam then
        RR.Print("No known spell named '" .. query .. "'.")
        return
    end
    local ranks = {}
    for r, id in pairs(fam.ranks) do ranks[#ranks + 1] = r .. "=" .. id end
    table.sort(ranks)
    RR.Print(string.format("%s: top rank %s (id %s), known ranks [%s]", fam.name,
        tostring(fam.topRank), tostring(fam.topID), table.concat(ranks, " ")))
    local list = DataRanks(fam)
    if list then
        local parts = {}
        for r, e in ipairs(list) do parts[#parts + 1] = string.format("R%d@%d%s", r, e[1], e[3] and "*" or "") end
        RR.Print("  bundled: " .. table.concat(parts, " ") .. "  (* = not sold by trainer)")
    else
        RR.Print("  bundled: no data for this spell")
    end
    RR.Print(string.format("  trainable now: %s   next: %s",
        RR.TrainLabel(fam) and (RR.TrainLabel(fam) .. " (level " .. fam.trainLevel .. ")") or "none",
        RR.NextLabel(fam) and (RR.NextLabel(fam) .. " at level " .. fam.nextLevel) or "none"))
    local rep = fam.topID and Replacement(fam.topID)
    if rep then
        RR.Print(string.format("  replaced by: %s (id %d, level %d)%s", SpellName(rep[1]) or "?", rep[1], rep[2],
            RR.familyOfID[rep[1]] and " - known" or ""))
    end
    -- The raw spellbook entries with this name: how the client lists the
    -- spell's ranks (one entry per rank, or one that tracks the top rank).
    for line = 1, (C_SpellBook.GetNumSpellBookSkillLines() or 0) do
        local li = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if li then
            for slot = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(slot, PLAYER)
                if info and Plain(info.name, "string") == fam.name then
                    RR.Print(string.format("  book %d%s: actionID %s spellID %s '%s' type %s lowRank=%s",
                        slot, li.offSpecID and " (off spec)" or "", tostring((Plain(info.actionID))),
                        tostring((Plain(info.spellID))), tostring((Plain(info.subName, "string")) or ""),
                        tostring(info.itemType), tostring(IsLowRank and IsLowRank(slot, PLAYER))))
                end
            end
        end
    end
    for slot = 1, RR.MAX_SLOT do
        local st = RR.states[slot]
        if st and st.name == fam.name then
            local cs, cbank = C_SpellBook.FindSpellBookSlotForSpell(st.id)
            RR.Print(string.format("  slot %d holds id %d: in spellbook %s", slot, st.id,
                cs and (tostring(cs) .. (cbank == PLAYER and "" or " (other bank)")) or "no"))
            RR.Print(string.format("  slot %d (%s): id %d rank %s outdated=%s ignored=%s/%s",
                slot, RR.SlotLabel(slot), st.id, tostring(st.rank), tostring(st.rawOutdated),
                tostring(st.ignoredSpell), tostring(st.ignoredSlot)))
            for _, line in ipairs((ns.DebugButtons(slot))) do RR.Print("    " .. line) end
        end
    end
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
local events = CreateFrame("Frame")

local function Register(event)
    if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then return end
    pcall(events.RegisterEvent, events, event)
end

local loggedIn = false
local handlers = {}

handlers.ADDON_LOADED = function(name)
    if name == ADDON then
        RR.InitDB()
    elseif loggedIn then
        -- A bar addon loaded late may have made buttons: look for them
        -- (known bars and libraries only; Blizzard load-on-demand addons fire this a lot).
        RR.Request("sweep")
    end
end

handlers.PLAYER_LOGIN = function()
    loggedIn = true
    RR.playerLevel = UnitLevel("player") or RR.playerLevel
    RR.UpdateSpecGroup()
    ns.HookTooltip()
    ns.HookButtonLibraries()
end

-- Fresh state after login, reload and every loading screen.
handlers.PLAYER_ENTERING_WORLD = function()
    RR.inCombat = InCombatLockdown()
    RR.playerLevel = UnitLevel("player") or RR.playerLevel
    RR.UpdateSpecGroup()
    RR.Request("book", "fullsweep")
end

-- Rank learned, talent learned, spec switched: the spellbook changed.
handlers.SPELLS_CHANGED = function() RR.Request("book") end
handlers.LEARNED_SPELL_IN_SKILL_LINE = handlers.SPELLS_CHANGED
handlers.LEARNED_SPELL_IN_TAB = handlers.SPELLS_CHANGED
handlers.PLAYER_TALENT_UPDATE = handlers.SPELLS_CHANGED

-- Dual spec: the other spec's slots, spells and ignores swap in, and bar
-- addons (Bartender4 / ElvUI via LibDualSpec, EllesmereUI, Dominos) switch
-- profile, which can rebuild or re-page their buttons. Re-read everything,
-- look for buttons again and redraw them all; one more pass a moment later
-- catches bars a profile builds after the event.
local function SpecChanged(newGroup)
    RR.UpdateSpecGroup(newGroup)
    RR.Request("book", "slots", "sweep", "data")
    C_Timer.After(1, function() RR.Request("slots", "sweep", "data") end)
end
handlers.ACTIVE_TALENT_GROUP_CHANGED = function(curr) SpecChanged(curr) end
handlers.PLAYER_SPECIALIZATION_CHANGED = function(unit)
    if unit == nil or unit == "player" then SpecChanged() end
end

handlers.PLAYER_LEVEL_UP = function(level)
    level = Plain(level)
    RR.playerLevel = level or UnitLevel("player") or RR.playerLevel
    announce = true
    RR.Request("book")
end

-- A slot's contents changed: re-read just that one (0 or none: all of them).
handlers.ACTIONBAR_SLOT_CHANGED = function(slot)
    slot = Plain(slot)
    if slot and slot >= 1 and slot <= RR.MAX_SLOT then
        RR.MarkSlot(slot)
    else
        RR.Request("slots")
    end
end

-- Paging: slot contents are unchanged, only which slot a button shows.
local function Paged() RR.Request() end
handlers.ACTIONBAR_PAGE_CHANGED = Paged
handlers.UPDATE_BONUS_ACTIONBAR = Paged
handlers.UPDATE_SHAPESHIFT_FORM = Paged
handlers.UPDATE_VEHICLE_ACTIONBAR = Paged
handlers.UPDATE_OVERRIDE_ACTIONBAR = Paged
handlers.UPDATE_POSSESS_BAR = Paged

handlers.PLAYER_REGEN_DISABLED = function()
    RR.inCombat = true
    RR.version = RR.version + 1
    ns.UpdateAllButtons() -- hide the outlines now
end

handlers.PLAYER_REGEN_ENABLED = function()
    RR.inCombat = false
    RR.version = RR.version + 1
    if pendingUpdate then RR.UpdateAll() end
    RR.Request() -- runs a spellbook read that combat held back
end

handlers.TRAINER_SHOW = function() RR.ScanTrainer() end
handlers.TRAINER_UPDATE = handlers.TRAINER_SHOW

events:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if h then h(...) end
end)
for event in pairs(handlers) do Register(event) end
