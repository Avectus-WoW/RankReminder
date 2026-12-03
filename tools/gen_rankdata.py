"""Generate RankReminder/RankData.lua from talentsforever.com data.json (CC BY 4.0)."""
# Usage: curl -L -o data.json https://talentsforever.com/data.json
#        python gen_rankdata.py data.json ../RankData.lua
import json
import sys

src, out = sys.argv[1], sys.argv[2]
d = json.load(open(src, encoding="utf-8"))
sd = d["spell_desc"]

# nt: 1 portal trainer (still a trainer), 2 tome/quest/drop, 3 comes with a talent, 4 not sold, unknown
NOT_TRAINER = {2, 3, 4}

# Ranks taught only by class books (Ruins of Ahn'Qiraj, Blackrock Spire) (Requires Level 60), not
# sold by any trainer. talentsforever only read the Mage trainer in game, so it
# lists these as trainer ranks for every other class. Same set as Classic's AQ
# books (mythicsim-forever-engine PR #183 confirms it for Forever).
BOOK_ONLY = {
    25289, 25286, 25288,  # Warrior: Battle Shout 7, Heroic Strike 9, Revenge 6
    25291, 25290, 25292,  # Paladin: Blessing of Might 7, Blessing of Wisdom 6, Holy Light 9
    25296, 25295, 25294,  # Hunter: Aspect of the Hawk 7, Serpent Sting 9, Multi-Shot 5
    25300, 25347, 25302,  # Rogue: Backstab 9, Deadly Poison 5, Feint 5
    25314, 25316, 25315,  # Priest: Greater Heal 5, Prayer of Healing 5, Renew 10
    25357, 25359, 25361,  # Shaman: Healing Wave 10, Grace of Air Totem 3, Strength of Earth Totem 5
    25345, 25306, 25304,  # Mage: Arcane Missiles 8, Fireball 12, Frostbolt 11
    25307, 25309, 25311,  # Warlock: Shadow Bolt 10, Immolate 8, Corruption 7
    25297, 25299, 25298,  # Druid: Healing Touch 11, Rejuvenation 11, Starfire 7
    # Upper Blackrock Spire drops added in patch 1.12.0 (trainer-sold only from
    # TBC's 2.0.1): Book of Ferocious Bite V (The Beast), Manual of Eviscerate IX
    # (Blackhand Assassins). Forever's Ferocious Bite has a new rank 1, so 31018
    # is its Rank 6.
    31018,                # Druid: Ferocious Bite 6 (Classic Rank 5)
    31016,                # Rogue: Eviscerate 9
}

TOKENS = {
    "Warrior": "WARRIOR", "Paladin": "PALADIN", "Hunter": "HUNTER", "Rogue": "ROGUE",
    "Priest": "PRIEST", "Shaman": "SHAMAN", "Mage": "MAGE", "Warlock": "WARLOCK", "Druid": "DRUID",
}

def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'

lines = []
lines.append("-------------------------------------------------------------------------------")
lines.append("--  RankReminder - bundled trainer data (generated, do not edit by hand)")
lines.append("--  Data from talentsforever.com (https://talentsforever.com), licensed under")
lines.append("--  CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/).")
lines.append("--  Source: https://talentsforever.com/data.json, generated " + d["generated"] + ".")
lines.append("--  Modified: per class, each ranked spell's ranks as { level, spellID, flag },")
lines.append("--  where flag is set for ranks the class trainer does not sell (tome, quest,")
lines.append("--  drop, talent; AQ and BRS book ranks added by hand). No endorsement by the")
lines.append("--  source author or Blizzard is implied.")
lines.append("-------------------------------------------------------------------------------")
lines.append("local _, ns = ...")
lines.append("ns.RankData = {")

stats = {"spells": 0, "ranks": 0, "noid": 0, "flagged": 0}
for cls, book in d["spellbooks"].items():
    token = TOKENS[cls]
    rank_counts = {}
    for tab in book["tabs"]:
        for name, sub in tab["spells"]:
            if sub.startswith("Rank "):
                rank_counts[name] = max(rank_counts.get(name, 0), int(sub.split()[1]))
    lines.append("    " + token + " = {")
    for name in sorted(book["levels"]):
        levels = book["levels"][name]
        n = rank_counts.get(name, 0)
        if n < 2 or n != len(levels):
            continue  # unranked or single-rank: nothing to upgrade
        entries = []
        for r in range(1, n + 1):
            info = sd.get(f"{cls}|{name}|Rank {r}", {})
            sid = info.get("id") or 0
            flag = 1 if (info.get("nt") in NOT_TRAINER or info.get("ns") or sid in BOOK_ONLY) else 0
            stats["ranks"] += 1
            stats["noid"] += 0 if sid else 1
            stats["flagged"] += flag
            entries.append("{%d,%d%s}" % (levels[r - 1], sid, ",1" if flag else ""))
        stats["spells"] += 1
        lines.append("        [%s] = { %s }," % (lua_str(name), ", ".join(entries)))
    lines.append("    },")
lines.append("}")

# Spells another spell replaces outright (same job, better version): the old
# one on a bar counts as an old rank once the new one is known.
REPLACED_BY = {
    "Druid": [("Cure Poison", "Abolish Poison"), ("Bear Form", "Dire Bear Form")],
    "Paladin": [("Purify", "Cleanse")],
    "Priest": [("Cure Disease", "Abolish Disease")],
}

def unranked(cls, name):
    for key in (f"{cls}|{name}|", f"{cls}|{name}|Shapeshift", f"{cls}|{name}|Rank 1"):
        if key in sd:
            return sd[key]
    raise SystemExit(f"missing spell data: {cls} {name}")

lines.append("-- [old spell id] = { new spell id, level, flag (new one not sold by trainer) }")
lines.append("ns.ReplacedBy = {")
for cls, pairs in REPLACED_BY.items():
    lines.append("    " + TOKENS[cls] + " = {")
    for old, new in pairs:
        o, n = unranked(cls, old), unranked(cls, new)
        level = int(n["lv"].rsplit(" ", 1)[1])
        flag = 1 if (n.get("nt") in NOT_TRAINER or n.get("ns")) else 0
        lines.append("        [%d] = { %d, %d%s }, -- %s -> %s" % (o["id"], n["id"], level, ",1" if flag else "", old, new))
        stats["replaced"] = stats.get("replaced", 0) + 1
    lines.append("    },")
lines.append("}")

seen = {int(x) for x in __import__("re").findall(r"\{\d+,(\d+)", "\n".join(lines))}
missing = sorted(BOOK_ONLY - seen)
if missing:
    print("BOOK_ONLY ids not in the data (ok if the rank is gone):", missing)

with open(out, "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(lines) + "\n")
print(stats)
