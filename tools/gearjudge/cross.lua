-- MODE=real: the stand-in player is CLASS at LEVEL; print Gear Judge's own upgradePct for the candidates.
-- MODE=sim:  the stand-in player is a level 40 Mage; print the simulated upgradePct of a CLASS LEVEL party member.
-- Both use the same gear and candidates, so the two outputs should match.
local MODE, CLASS, LEVEL = os.getenv("MODE"), os.getenv("CLASS"), tonumber(os.getenv("LEVEL"))
if MODE == "real" then
	SGJ_CLASS_ENV = true
end
dofile("harness.lua")
local MSC = _G.MSC
local ns = {}
assert(loadfile(arg[2] .. "/Simulate.lua"))("PetesAutoRoll_GearJudge", ns)
local Sim = ns.Sim
MSC:ForceInit()
MSC.Scanner.Scan = function(link)
	local it = ITEMS[ITEM_ID_OF(link)]
	if not it then return nil end
	local s = {} for k, v in pairs(it.stats) do s[k] = v end
	return { Stats = s, UseEffects = {}, Procs = {}, Meta = {} }
end
local function Item(id, name, equipLoc, classID, sub, stats) ITEMS[id] = { name = name, equipLoc = equipLoc, classID = classID, subClassID = sub, stats = stats } return "item:" .. id end
local K = { int = "ITEM_MOD_INTELLECT_SHORT", spi = "ITEM_MOD_SPIRIT_SHORT", sta = "ITEM_MOD_STAMINA_SHORT", sp = "ITEM_MOD_SPELL_POWER_SHORT",
	hit = "ITEM_MOD_HIT_RATING_SHORT", crit = "ITEM_MOD_CRIT_RATING_SHORT", agi = "ITEM_MOD_AGILITY_SHORT", str = "ITEM_MOD_STRENGTH_SHORT",
	ap = "ITEM_MOD_ATTACK_POWER_SHORT", def = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", dps = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
	heal = "ITEM_MOD_SPELL_HEALING_DONE_SHORT", mp5 = "ITEM_MOD_MANA_REGENERATION_SHORT", exp = "ITEM_MOD_EXPERTISE_RATING_SHORT",
	armor = "RESISTANCE0_NAME", dodge = "ITEM_MOD_DODGE_RATING_SHORT", block = "ITEM_MOD_BLOCK_VALUE_SHORT" }
local function S(t) local o = {} for k, v in pairs(t) do o[K[k]] = v end return o end
-- armor subclass per class at this level
local ARMOR = { WARRIOR = LEVEL >= 40 and 4 or 3, PALADIN = LEVEL >= 40 and 4 or 3, HUNTER = LEVEL >= 40 and 3 or 2, SHAMAN = LEVEL >= 40 and 3 or 2,
	ROGUE = 2, DRUID = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1 }
local sub = ARMOR[CLASS]
local melee = ({ WARRIOR = true, ROGUE = true, PALADIN = true, HUNTER = true })[CLASS]
local base = melee and { str = 8, agi = 8, sta = 8, ap = 10 } or { int = 8, spi = 5, sta = 6, sp = 6 }
local function Plus(t, extra) local o = {} for k, v in pairs(t) do o[k] = v end for k, v in pairs(extra or {}) do o[k] = (o[k] or 0) + v end return o end
local worn = {
	[1] = Item(1001, "Head", "INVTYPE_HEAD", 4, sub, S(Plus(base, { armor = 200 }))),
	[2] = Item(1002, "Neck", "INVTYPE_NECK", 4, 0, S(base)),
	[3] = Item(1003, "Shoulder", "INVTYPE_SHOULDER", 4, sub, S(Plus(base, { armor = 180 }))),
	[5] = Item(1005, "Chest", "INVTYPE_CHEST", 4, sub, S(Plus(base, { armor = 300, hit = 10 }))),
	[6] = Item(1006, "Waist", "INVTYPE_WAIST", 4, sub, S(base)),
	[7] = Item(1007, "Legs", "INVTYPE_LEGS", 4, sub, S(Plus(base, { armor = 250 }))),
	[8] = Item(1008, "Feet", "INVTYPE_FEET", 4, sub, S(base)),
	[9] = Item(1009, "Wrist", "INVTYPE_WRIST", 4, sub, S(base)),
	[10] = Item(1010, "Hands", "INVTYPE_HAND", 4, sub, S(base)),
	[11] = Item(1011, "Ring A", "INVTYPE_FINGER", 4, 0, S(base)),
	[12] = Item(1012, "Ring B", "INVTYPE_FINGER", 4, 0, S(Plus(base, { crit = 14 }))),
	[13] = Item(1013, "Trinket", "INVTYPE_TRINKET", 4, 0, S(base)),
	[15] = Item(1015, "Cloak", "INVTYPE_CLOAK", 4, 1, S(base)),
	[16] = Item(1016, "MainHand", "INVTYPE_WEAPON", 2, CLASS == "PRIEST" and 4 or (CLASS == "ROGUE" and 15) or 7, S(Plus(base, { dps = 20 }))),
	[17] = Item(1017, "OffHand", CLASS == "WARRIOR" and "INVTYPE_SHIELD" or "INVTYPE_HOLDABLE", 4, CLASS == "WARRIOR" and 6 or 0, S(Plus(base, { armor = 400 }))),
}
local candidates = {
	Item(2001, "Better Head", "INVTYPE_HEAD", 4, sub, S(Plus(base, { armor = 220, sta = 6, str = 4, agi = 4, int = 4 }))),
	Item(2002, "Hit Ring", "INVTYPE_FINGER", 4, 0, S({ hit = 20, sta = 5 })),
	Item(2003, "Crit Hands", "INVTYPE_HAND", 4, sub, S(Plus(base, { crit = 14 }))),
	Item(2004, "Worse Legs", "INVTYPE_LEGS", 4, sub, S({ sta = 4, armor = 100 })),
	Item(2005, "Big Two-Hander", "INVTYPE_2HWEAPON", 2, CLASS == "PRIEST" and 10 or 1, S(Plus(base, { dps = 45, str = 12, int = 10 }))),
	Item(2006, "Heal Trinket", "INVTYPE_TRINKET", 4, 0, S({ heal = 30, mp5 = 4 })),
	Item(2007, "Tank Neck", "INVTYPE_NECK", 4, 0, S({ def = 15, sta = 12, dodge = 12 })),
	Item(2008, "Expertise Wrist", "INVTYPE_WRIST", 4, sub, S(Plus(base, { exp = 15 }))),
	Item(2009, "AP Cloak", "INVTYPE_CLOAK", 4, 1, S({ ap = 30, agi = 6 })),
}
local data = { class = CLASS, className = CLASS:sub(1, 1) .. CLASS:sub(2):lower(), race = "Human", raceName = "Human", level = LEVEL,
	links = {}, ranks = {}, points = { 0, 0, 0 } }
for s, l in pairs(worn) do data.links[s] = l end
local API = _G.SharpiesGearJudgeAPI
local out = {}
if MODE == "real" then
	for s, l in pairs(worn) do PLAYER.links[s] = l end
	for _, link in ipairs(candidates) do
		local r, why = API.ScoreItem(link)
		out[#out + 1] = ("%-16s %s %s"):format(ITEMS[ITEM_ID_OF(link)].name, r and r.upgradePct and ("%+.4f"):format(r.upgradePct) or tostring(why), r and r.spec or "-")
	end
else
	-- the mage player wears something, so its own caches are in use
	PLAYER.links[1] = Item(3001, "Mage Hood", "INVTYPE_HEAD", 4, 1, S({ int = 10 }))
	local before = API.ScoreItem(candidates[1])
	for _, link in ipairs(candidates) do
		local r, why = Sim.Score(data, link)
		out[#out + 1] = ("%-16s %s %s"):format(ITEMS[ITEM_ID_OF(link)].name, r and r.upgradePct and ("%+.4f"):format(r.upgradePct) or tostring(why), r and r.spec or "-")
	end
	-- nothing leaked into the logged-in character
	local after = API.ScoreItem(candidates[1])
	assert(MSC.CurrentClass.Name == PLAYER.class and MSC.BonusContext == nil, "fields restored")
	assert(getfenv(MSC.GetLevelingRow) == _G, "environment restored")
	assert((before and before.upgradePct) == (after and after.upgradePct), "player's score unchanged")
end
for _, l in ipairs(out) do print(l) end
