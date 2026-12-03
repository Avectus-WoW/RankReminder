-- Offline logic test for RankReminder Core.lua with a mocked WoW API.
-- usage: luajit test_core.lua <addon dir>
local dir = arg[1]

-- Spellbook: Moonfire R1 (8921), R2 (8924) known; Wrath R1 only; a passive.
local book = {
    { name = "Moonfire", sub = "Rank 1", id = 8921, low = true },
    { name = "Moonfire", sub = "Rank 2", id = 8924, low = false },
    { name = "Wrath", sub = "Rank 1", id = 5176, low = false },
    { name = "Cure Poison", sub = "", id = 8946, low = false },
}
local actions = { [1] = { "spell", 8924 }, [2] = { "spell", 8921 }, [3] = { "spell", 5176 }, [75] = { "spell", 8921 },
    [10] = { "spell", 8946 } }
local NAMES = { [2893] = "Abolish Poison", [9754] = "Swipe" } -- spells the client knows the name of but you have not learned
local LEVEL = 16
local CLASS = "DRUID"

-- Mocks ---------------------------------------------------------------------
_G.Enum = { SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1, FutureSpell = 2 } }
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.issecretvalue = function() return false end
_G.UnitLevel = function() return LEVEL end
_G.UnitClass = function() return "Druid", CLASS end
_G.InCombatLockdown = function() return false end
-- Cursor: holds a spell ID or nothing. PlaceAction swaps like the game does:
-- the cursor's spell goes in and the slot's old action comes out onto it.
-- pickupFails / emptyPlacePicksUp model the worst case (spellbook mid-change
-- after a spec switch): the pickup does nothing and placing with an empty
-- cursor lifts the slot's spell off the bar.
local cursor
local pickupFails, emptyPlacePicksUp = false, false
_G.GetCursorInfo = function() if cursor then return "spell", 1, 0, cursor end end
_G.ClearCursor = function() cursor = nil end
_G.C_Spell = {
    GetSpellName = function(id) for _, s in ipairs(book) do if s.id == id then return s.name end end return NAMES[id] end,
    GetSpellSubtext = function(id) for _, s in ipairs(book) do if s.id == id then return s.sub end end end,
    PickupSpell = function(id) if not pickupFails then cursor = id end end,
}
-- placeEatsUnknown models what happened in game: placing over a rank you no
-- longer know (Swipe Rank 4 once Rank 5 replaced it) empties the slot and
-- the cursor instead of swapping.
local placeEatsUnknown = false
local function InBook(id) for _, s in ipairs(book) do if s.id == id then return true end end end
_G.PlaceAction = function(slot)
    local old = actions[slot]
    if cursor and old and placeEatsUnknown and not InBook(old[2]) then
        actions[slot], cursor = nil, nil
        return
    end
    if cursor then
        actions[slot] = { "spell", cursor }
        cursor = old and old[2] or nil
    elseif emptyPlacePicksUp and old then
        actions[slot] = nil
        cursor = old[2]
    end
end
_G.C_SpellBook = {
    GetNumSpellBookSkillLines = function() return 1 end,
    GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
    GetSpellBookItemInfo = function(slot)
        local s = book[slot]
        return s and { actionID = s.id, spellID = s.id, name = s.name, subName = s.sub, itemType = 1, isPassive = false, iconID = 1 }
    end,
    IsSpellBookItemLowRank = function(slot) return book[slot].low end,
    FindSpellBookSlotForSpell = function(id) for i, s in ipairs(book) do if s.id == id then return i, 0 end end end,
}
_G.GetActionInfo = function(slot) local a = actions[slot]; if a then return a[1], a[2] end end
_G.C_Timer = { After = function(_, fn) fn() end }
local printed = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
local frames = {}
_G.CreateFrame = function()
    local f = { RegisterEvent = function() end, SetScript = function(self, k, fn) self[k] = fn end }
    frames[#frames + 1] = f
    return f
end
local GROUP = 1
_G.GetActiveTalentGroup = function() return GROUP end
_G.C_SpecializationInfo = { GetActiveSpecGroup = function() return 1 end } -- modern call stuck at 1
_G.C_EventUtils = { IsEventValid = function() return true end }

-- Load the addon files with a shared namespace -------------------------------
local ns = {}
local function load(file)
    local chunk = assert(loadfile(dir .. "/" .. file))
    chunk("RankReminder", ns)
end
load("RankData.lua")
load("Core.lua")
ns.UpdateAllButtons = function() end
ns.SweepButtons = function() end
ns.DebugButtons = function() return {}, 0, 0 end

local RR = ns.RR
RR.InitDB()

local fails = 0
local function check(cond, msg)
    print((cond and "PASS  " or "FAIL  ") .. msg)
    if not cond then fails = fails + 1 end
end

RR.ScanSpellbook()
RR.RefreshSlots()
local mf = RR.families["Moonfire"]
check(mf and mf.topRank == 2 and mf.topID == 8924, "Moonfire top rank is 2 (8924)")
check(mf.trainRank == 3 and mf.trainLevel == 16, "Moonfire Rank 3 trainable at level 16 (got " .. tostring(mf.trainRank) .. ")")
check(mf.nextRank == 4 and mf.nextLevel == 22, "next Moonfire rank is 4 at 22")
check(RR.states[1] and RR.states[1].trainRank == 3 and not RR.states[1].outdated, "slot 1 (R2): trainable '!', not outdated")
check(RR.states[2] and RR.states[2].outdated, "slot 2 (R1): outdated outline")
check(RR.states[75] and RR.states[75].outdated, "slot 75 (form page, R1): outdated on a paged-out page")
local wr = RR.families["Wrath"]
check(wr and wr.trainRank == 3 and wr.nextRank == 4 and wr.nextLevel == 22, "Wrath: skips to highest trainable (R3 @14), next R4 @22")

LEVEL = 15; RR.playerLevel = 15; RR.UpdateAllTrainable(); RR.RefreshSlots()
check(RR.families["Moonfire"].trainRank == nil, "at level 15 Moonfire R3 is not trainable yet")
LEVEL = 16; RR.playerLevel = 16; RR.UpdateAllTrainable()

-- Ignores
RR.SetSlotIgnored(2, "Moonfire", true)
RR.RefreshSlots()
check(not RR.states[2].outdated and RR.states[2].rawOutdated, "ignored slot 2 keeps its old rank quietly")
check(RR.states[2].trainRank == 3, "ignored slot still shows the '!'")
RR.SetSpellIgnored("Moonfire", true)
RR.RefreshSlots()
check(not RR.states[1].trainRank and not RR.states[75].outdated, "ignore spell clears both marks")
RR.SetSpellIgnored("Moonfire", false)
RR.SetSlotIgnored(2, "Moonfire", false)

-- A failed pickup (spec switch, spellbook mid-change) must never take a
-- spell off the bar, even if placing with an empty cursor lifts it.
pickupFails, emptyPlacePicksUp = true, true
RR.UpdateAll()
check(actions[2] and actions[2][2] == 8921 and actions[75] and actions[75][2] == 8921,
    "failed pickup: old ranks stay on the bar (nothing deleted)")
check(cursor == nil, "failed pickup: cursor left empty")
pickupFails, emptyPlacePicksUp = false, false

-- A slot that changed since the scan is left alone.
RR.RefreshSlots()
actions[2] = { "spell", 5176 } -- the bar addon swapped it after the read
RR.UpdateAll()
check(actions[2][2] == 5176, "a slot holding another spell now is skipped, not overwritten")
actions[2] = { "spell", 8921 }

-- Update all upranks slots 2 and 75 (including the inactive form page)
RR.UpdateAll()
check(cursor == nil, "update all leaves the cursor empty")
check(actions[2][2] == 8924 and actions[75][2] == 8924, "update all upranks slot 2 and paged slot 75")
check(actions[1][2] == 8924 and actions[3][2] == 5176, "update all leaves current ranks alone")

-- Tooltip line
RR.RefreshSlots()
local lines = RR.TooltipLines(1)
check(lines and lines[1] and lines[1][1]:find("Rank 3 is trainable"), "tooltip says Rank 3 is trainable")

-- Replacement spells: Cure Poison -> Abolish Poison (trainer, level 26)
RR.ScanSpellbook(); RR.RefreshSlots()
local cp = RR.families["Cure Poison"]
check(RR.states[10] and not RR.states[10].outdated and not RR.states[10].trainLabel, "Cure Poison at 16: not old, nothing trainable yet")
check(cp.nextName == "Abolish Poison" and cp.nextLevel == 26, "Cure Poison: Abolish Poison next at 26")
LEVEL = 26; RR.playerLevel = 26; RR.UpdateAllTrainable(); RR.RefreshSlots()
check(RR.states[10].trainLabel == "Abolish Poison" and not RR.states[10].outdated, "at 26: '!' says Abolish Poison is trainable")
lines = RR.TooltipLines(10)
check(lines[1] and lines[1][1]:find("Abolish Poison replaces this spell and is trainable"), "tooltip names the replacement to train")
book[#book + 1] = { name = "Abolish Poison", sub = "", id = 2893, low = false } -- learned it
RR.ScanSpellbook(); RR.RefreshSlots()
local st10 = RR.states[10]
check(st10.outdated and st10.replacedBy == "Abolish Poison" and st10.topID == 2893, "Abolish Poison known: Cure Poison slot is old")
check(st10.name == "Cure Poison" and not st10.trainLabel, "slot keeps its own name; no '!' once replaced")
check(RR.TooltipLines(10)[1][1]:find("Abolish Poison replaces this spell and is in your spellbook"), "tooltip says the replacement is in the book")
RR.SetSpellIgnored("Cure Poison", true); RR.RefreshSlots()
check(not RR.states[10].outdated and RR.states[10].rawOutdated, "Ignore spell on Cure Poison keeps it on the bar")
RR.SetSpellIgnored("Cure Poison", false)
RR.UpdateAll()
check(actions[10][2] == 2893, "update all swaps Cure Poison for Abolish Poison")
LEVEL = 16; RR.playerLevel = 16; table.remove(book); RR.ScanSpellbook(); RR.RefreshSlots()

-- Scheduling: paging redraws buttons only; one slot change re-reads one slot;
-- a spellbook change in combat waits for the fight to end.
local reads, scans = 0, 0
local realGAI, realScan = _G.GetActionInfo, RR.ScanSpellbook
_G.GetActionInfo = function(slot) reads = reads + 1 return realGAI(slot) end
RR.ScanSpellbook = function() scans = scans + 1 return realScan() end
RR.Request()
check(reads == 0 and scans == 0, "paging request reads no slots and no spellbook")
reads = 0; RR.MarkSlot(5)
check(reads == 1, "a one-slot change reads exactly one slot (read " .. reads .. ")")
reads = 0; RR.Request("slots")
check(reads == RR.MAX_SLOT, "a slots request reads all 180")
_G.InCombatLockdown = function() return true end
scans = 0; RR.Request("book")
check(scans == 0, "spellbook read is held back in combat")
_G.InCombatLockdown = function() return false end
RR.Request()
check(scans == 1, "held-back spellbook read runs when combat ends")
local v = RR.version; RR.Request()
check(RR.version == v, "paging does not bump the redraw version")
RR.Request("data")
check(RR.version == v + 1, "a display setting bumps the redraw version")

-- Dual spec: each spec has its own bars, so ignores are per spec
local function Fire(event, ...) frames[1].OnEvent(frames[1], event, ...) end
RR.SetSpellIgnored("Moonfire", true)
RR.SetSlotIgnored(3, "Wrath", true)
RR.Request("slots")
check(RR.states[1].ignoredSpell and RR.states[3].ignoredSlot, "spec 1: Moonfire and slot 3 ignored")
GROUP = 2; Fire("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
check(RR.SpecGroup() == 2, "spec switch picks up group 2 (classic call wins over a modern call stuck at 1)")
check(not RR.states[1].ignoredSpell and RR.states[1].trainRank == 3, "spec 2: Moonfire not ignored, '!' back")
check(not RR.states[3].ignoredSlot, "spec 2: slot 3 ignore stays with spec 1")
check(RR.version > v + 1, "spec switch redraws every button")
local spells, slots = RR.IgnoreCounts(1)
check(spells == 1 and slots == 1, "spec 1 keeps 1 spell and 1 slot ignore")
check(RR.CopySpellIgnores(1) == 1 and RR.IsSpellIgnored("Moonfire") and not RR.IsSlotIgnored(3, "Wrath"),
    "copy brings spec 1's spell ignores over, not its slot ignores")
RR.SetSpellIgnored("Moonfire", false)
GROUP = 1; Fire("ACTIVE_TALENT_GROUP_CHANGED", 1, 2)
check(RR.states[1].ignoredSpell and RR.states[3].ignoredSlot, "back on spec 1: its ignores are back")
GROUP = 2
RR.Request("book")
check(RR.SpecGroup() == 2 and not RR.states[1].ignoredSpell, "a missed spec event is caught on the next spellbook read")
GROUP = 1; RR.Request("book")

-- 1.0 saved spell ignores (per character) carry over to both specs
_G.RankReminderCharDB = { ignoreSpell = { ["Wrath"] = true }, ignoreSlot = {} }
RR.InitDB()
check(RR.IsSpellIgnored("Wrath", 1) and RR.IsSpellIgnored("Wrath", 2) and RR.char.ignoreSpell.Wrath == nil,
    "old per-character spell ignores move to both specs")

-- State tables are reused across refreshes
local before = RR.states[1]
RR.Request("slots")
check(RR.states[1] == before, "slot state table is reused, not reallocated")

-- A spell that can't be downranked (only Swipe Rank 5 is in the book; the
-- other spec's bar still holds Rank 4). The game empties the slot when Rank 5
-- is placed over it: the run must refill it with Rank 5, not leave it empty.
book[#book + 1] = { name = "Swipe", sub = "Rank 5", id = 9908, low = false }
actions[20] = { "spell", 9754 }
RR.ScanSpellbook(); RR.RefreshSlots()
check(RR.states[20] and RR.states[20].outdated and RR.states[20].topID == 9908, "Swipe Rank 4 on the bar reads old")
placeEatsUnknown = true
RR.UpdateAll()
placeEatsUnknown = false
check(actions[20] and actions[20][2] == 9908, "slot the game emptied is refilled with Rank 5 (got "
    .. tostring(actions[20] and actions[20][2]) .. ")")
check(cursor == nil, "cursor empty after the refill")

-- And when even the refill can't place it, the player is told which slot.
local printed = {}
local realPrint = RR.Print
RR.Print = function(msg) printed[#printed + 1] = msg end
actions[20] = { "spell", 9754 }
RR.RefreshSlots()
local realPlace = _G.PlaceAction
_G.PlaceAction = function(slot) if actions[slot] then actions[slot] = nil end cursor = nil end -- eats everything
RR.UpdateAll()
_G.PlaceAction = realPlace
RR.Print = realPrint
local told = false
for _, m in ipairs(printed) do if m:find("couldn't be refilled") and m:find("Swipe") then told = true end end
check(told, "a slot that stays empty is reported by name")
table.remove(book); actions[20] = nil

-- Ahn'Qiraj book ranks: Starfire 7 (25298) is never trainable, even when the
-- spellbook lists it as a future spell.
check(ns.RankData.DRUID["Starfire"][7][3] == 1, "Starfire Rank 7 is flagged book-only")
RR.families["Starfire"] = { name = "Starfire", ranks = { [6] = 9876 }, future = { [7] = 60 }, topID = 9876, topRank = 6 }
LEVEL = 60; RR.playerLevel = 60; RR.UpdateAllTrainable()
local sf = RR.families["Starfire"]
check(sf.trainRank == nil and sf.nextRank == nil, "Starfire 7 (AQ book) is not trainable at 60, future spell or not")
RR.families["Starfire"] = nil; LEVEL = 16; RR.playerLevel = 16; RR.UpdateAllTrainable()

print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
