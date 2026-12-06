-- The simulation's profile from a group role: dungeon row inside a dungeon, solo row outside.
-- arg[1] Gear Judge's folder, arg[2] the connector folder.
dofile("harness.lua")
local inside = false
rawset(_G, "IsInInstance", function() return inside, inside and "party" or "none" end)
local MSC = _G.MSC
local ns = {}
assert(loadfile(arg[2] .. "/Simulate.lua"))("PetesAutoRoll_GearJudge", ns)
local Sim = ns.Sim
MSC:ForceInit()
MSC.Scanner.Scan = function(link)
	local it = ITEMS[ITEM_ID_OF(link)]
	return it and { Stats = it.stats, UseEffects = {}, Procs = {}, Meta = {} }
end
ITEMS[1] = { name = "Helm", equipLoc = "INVTYPE_HEAD", classID = 4, subClassID = 3, stats = { ITEM_MOD_STAMINA_SHORT = 5 } }
ITEMS[2] = { name = "New Helm", equipLoc = "INVTYPE_HEAD", classID = 4, subClassID = 3, stats = { ITEM_MOD_STAMINA_SHORT = 9, ITEM_MOD_STRENGTH_SHORT = 4 } }
local fails = 0
local function Check(c, what) print((c and "ok   " or "FAIL ") .. what) if not c then fails = fails + 1 end end
local function Spec(role, spec)
	local c = { class = "PALADIN", className = "Paladin", race = "Human", level = 30, links = { [1] = "item:1" }, ranks = {}, points = { 0, 0, 0 }, role = role, spec = spec }
	local r, why = Sim.Score(c, "item:2")
	return r and r.spec or why
end
inside = true
Check(Spec("TANK") == "Leveling_TankDungeon_21_40", "tank in a dungeon: " .. tostring(Spec("TANK")))
Check(Spec("HEALER") == "Leveling_HealerDungeon_21_40", "healer in a dungeon: " .. tostring(Spec("HEALER")))
inside = false
Check(Spec("TANK") == "Leveling_Tank_21_40", "tank outside: " .. tostring(Spec("TANK")))
Check(Spec("HEALER") == "Leveling_Healer_21_40", "healer outside: " .. tostring(Spec("HEALER")))
Check(Spec("DAMAGER") == "Leveling_21_40", "damage role: talents decide: " .. tostring(Spec("DAMAGER")))
Check(Spec(nil) == "Leveling_21_40", "no role: talents decide")
Check(Spec("TANK", "Leveling_Healer_21_40") == "Leveling_Healer_21_40", "a profile named outright is used")
-- the same character table, the role changed: rebuilt
local c = { class = "PALADIN", className = "Paladin", race = "Human", level = 30, links = { [1] = "item:1" }, ranks = {}, points = { 0, 0, 0 }, role = "TANK" }
inside = true
local a = Sim.Score(c, "item:2").spec
c.role = "HEALER"
local b = Sim.Score(c, "item:2").spec
inside = false
local d = Sim.Score(c, "item:2").spec
Check(a == "Leveling_TankDungeon_21_40" and b == "Leveling_HealerDungeon_21_40" and d == "Leveling_Healer_21_40", "kept weights follow the role and the place")
print(fails .. " failed")
