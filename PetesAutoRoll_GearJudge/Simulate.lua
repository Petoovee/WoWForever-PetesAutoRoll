-- Pete's AutoRoll Connector: Gear Judge: Gear Judge's judgement of an item for a character that
-- isn't the one logged in (a party member who doesn't run Gear Judge), from an inspect.
--
-- Gear Judge only judges the logged-in character: its scoring reads "player" everywhere, often
-- through file-local copies of the game's functions that nothing outside it can reach. So this
-- runs Gear Judge's own parts with the character's data handed in, as Gear Judge's EvaluateUpgrade
-- does with a saved gear set (the "baselineGear" path its Roster plugin uses):
--   - the profile: the class module's own GetSpec, with the character's level, talents, tree
--     points, gear and (for a leveling role) group role;
--   - the weights: the class's row at the character's level (Gear Judge's leveling curve, the
--     gear blend and the 50-59 drift), then Gear Judge's weight pipeline (talent hooks, hit and
--     expertise caps, assumed buffs);
--   - the score: Gear Judge's whole-character score of the gear (set bonuses, projected enchants
--     and gems, weapon bonuses) with and without the item, its hit and expertise cap
--     corrections and the tank defense floor. The upgrade is the difference in % of the score.
-- For the length of one call, the parts of Gear Judge that read the logged-in character are
-- pointed at the character instead: MSC fields (CurrentClass, BonusContext, the stat readers)
-- are swapped and put back, the class module's and the leveling functions' environments answer
-- "player" questions with the character's data, and Gear Judge's caches are swapped for
-- private ones, so nothing of one character leaks into the other's scores.
--
-- What it can't know, and how it stands in:
--   - stats not on the gear (base stats by race and level, talents that add stats): the gear's
--     totals stand for the character's stats (Gear Judge's assumed buffs go on top);
--   - hit chance from talents and racials (the game tells only the logged-in character's): the
--     gear's hit and the assumed buffs';
--   - dodge and parry (tanks' avoidance caps): not counted;
--   - the bags: a one-hander replacing a two-hander is judged without an off-hand from the bags.
-- Mirrors Sharpie's Gear Judge 3.10.0 (Forever); see "After a Gear Judge update" in the notes.
local _, ns = ...
local MSC = _G.MSC
local Sim = {}
ns.Sim = Sim

local GEAR_TOTAL_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
local TWO_HAND = { INVTYPE_2HWEAPON = true, INVTYPE_STAFF = true, INVTYPE_POLEARM = true }
local TWIN = { [11] = 12, [12] = 11, [13] = 14, [14] = 13, [16] = 17, [17] = 16 }
local EXPERTISE = "ITEM_MOD_EXPERTISE_RATING_SHORT"
local DEFENSE = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"
-- AttackPowerPerStrength, AttackPowerPerAgility, RangedAttackPowerPerAgility (Gear Judge's AP_PER)
local AP_PER = { WARRIOR = { 2, 0, 1 }, PALADIN = { 2, 0, 0 }, SHAMAN = { 2, 0, 0 }, DRUID = { 2, 0, 0 },
	ROGUE = { 1, 1, 2 }, HUNTER = { 1, 1, 2 } }
local STAT_KEY = { str = "ITEM_MOD_STRENGTH_SHORT", agi = "ITEM_MOD_AGILITY_SHORT", sta = "ITEM_MOD_STAMINA_SHORT",
	int = "ITEM_MOD_INTELLECT_SHORT", spi = "ITEM_MOD_SPIRIT_SHORT" }
local SCHOOL_KEY = { [2] = "ITEM_MOD_HOLY_DAMAGE_SHORT", [3] = "ITEM_MOD_FIRE_DAMAGE_SHORT", [4] = "ITEM_MOD_NATURE_DAMAGE_SHORT",
	[5] = "ITEM_MOD_FROST_DAMAGE_SHORT", [6] = "ITEM_MOD_SHADOW_DAMAGE_SHORT", [7] = "ITEM_MOD_ARCANE_DAMAGE_SHORT" }
-- Gear Judge's gear power tables (GetGearPower)
local GP_RATING = { ITEM_MOD_DODGE_RATING_SHORT = 12, ITEM_MOD_PARRY_RATING_SHORT = 15, ITEM_MOD_BLOCK_RATING_SHORT = 5,
	ITEM_MOD_EXPERTISE_RATING_SHORT = 10 }
local GP_HIT = { ITEM_MOD_HIT_RATING_SHORT = true, ITEM_MOD_HIT_SPELL_RATING_SHORT = true,
	ITEM_MOD_HIT_MELEE_RATING_SHORT = true, ITEM_MOD_HIT_RANGED_RATING_SHORT = true }
local GP_CRIT = { ITEM_MOD_CRIT_RATING_SHORT = true, ITEM_MOD_SPELL_CRIT_RATING_SHORT = true,
	ITEM_MOD_CRIT_MELEE_RATING_SHORT = true, ITEM_MOD_CRIT_RANGED_RATING_SHORT = true }
local GP_PLAIN = {
	ITEM_MOD_AGILITY_SHORT = true, ITEM_MOD_STRENGTH_SHORT = true, ITEM_MOD_INTELLECT_SHORT = true, ITEM_MOD_SPIRIT_SHORT = true,
	ITEM_MOD_STAMINA_SHORT = true, ITEM_MOD_ATTACK_POWER_SHORT = true, ITEM_MOD_RANGED_ATTACK_POWER_SHORT = true,
	ITEM_MOD_SPELL_HEALING_DONE_SHORT = true, ITEM_MOD_MANA_REGENERATION_SHORT = true, ITEM_MOD_HEALTH_REGENERATION_SHORT = true,
	ITEM_MOD_BLOCK_VALUE_SHORT = true, ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = true, ITEM_MOD_ARMOR_SHORT = true,
	ITEM_MOD_HOLY_DAMAGE_SHORT = true, ITEM_MOD_FIRE_DAMAGE_SHORT = true, ITEM_MOD_NATURE_DAMAGE_SHORT = true,
	ITEM_MOD_FROST_DAMAGE_SHORT = true, ITEM_MOD_SHADOW_DAMAGE_SHORT = true, ITEM_MOD_ARCANE_DAMAGE_SHORT = true,
}
-- Armor a class can wear: {below level 40, from level 40}. 1 cloth, 2 leather, 3 mail, 4 plate.
local CLASS_ARMOR = { WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 },
	ROGUE = { 2, 2 }, DRUID = { 2, 2 }, PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 } }
local SHIELD_CLASSES = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local RELIC_CLASS = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }
-- Leveling roles a group role points to: inside a dungeon its dungeon row first, elsewhere
-- (a group questing in the open world) its solo row first; the class has the first it knows.
-- A damage role picks none: Gear Judge has several damage rows per class, talents choose.
local GROUP_ROLE = {
	dungeon = {
		TANK = { "Leveling_TankDungeon", "Leveling_Tank", "Leveling_Bear" },
		HEALER = { "Leveling_HealerDungeon", "Leveling_Healer" },
	},
	solo = {
		TANK = { "Leveling_Tank", "Leveling_Bear", "Leveling_TankDungeon" },
		HEALER = { "Leveling_Healer", "Leveling_HealerDungeon" },
	},
}

---------------------------------------------------------------------------------------------
-- Every class module, kept before Gear Judge drops them at login
---------------------------------------------------------------------------------------------

-- Gear Judge registers all nine class modules while it loads and keeps only the logged-in
-- character's at PLAYER_LOGIN (MSC.PendingModules = nil). Pete's AutoRoll loads this connector
-- before PLAYER_LOGIN, with Gear Judge loaded first as its dependency.
local modules = {}
for name, module in pairs(type(MSC) == "table" and MSC.PendingModules or {}) do
	if type(module) == "table" then modules[tostring(name):upper()] = module end
end
if MSC and MSC.CurrentClass and MSC.CurrentClass.Name then modules[MSC.CurrentClass.Name:upper()] = MSC.CurrentClass end

-- The talent key Gear Judge reads (MSC.TalentSpellIDs) for each trait spell, per class.
local talentKeys = {}
function Sim.TalentKey(class, spellID)
	local map = talentKeys[class]
	if not map then
		map = {}
		for key, id in pairs(MSC and MSC.TalentSpellIDs and MSC.TalentSpellIDs[class] or {}) do map[id] = key end
		talentKeys[class] = map
	end
	return map[spellID]
end

-- Can it work at all? (Gear Judge present with the parts used here, and the class's module kept.)
function Sim.Ready(class)
	return type(MSC) == "table" and MSC.IsForever and type(MSC.GetTotalCharacterScore) == "function"
		and type(MSC.ApplyWeightPipeline) == "function" and type(MSC.GetComparisonSlot) == "function"
		and modules[class] ~= nil
end

---------------------------------------------------------------------------------------------
-- The character's stats, from its gear
---------------------------------------------------------------------------------------------

-- Gear Judge's GetGearStatTotals for the character's gear: the worn items' stats and set
-- bonuses' stats added up. nil while an item isn't scanned yet.
local function GearTotals(links)
	local totals, setCounts = {}, {}
	for _, slot in ipairs(GEAR_TOTAL_SLOTS) do
		local link = links[slot]
		if link then
			local stats = MSC.GetRawItemStats(link)
			if not MSC.StatCache[link] then return nil end
			for k, v in pairs(stats) do
				if type(v) == "number" then totals[k] = (totals[k] or 0) + v end
			end
			local itemID = tonumber(link:match("item:(%d+)"))
			local setID = itemID and MSC.ItemSetMap and MSC.ItemSetMap[itemID]
			if setID then setCounts[setID] = (setCounts[setID] or 0) + 1 end
		end
	end
	for setID, count in pairs(setCounts) do
		for need, bonus in pairs(MSC.SetBonusScores and MSC.SetBonusScores[setID] or {}) do
			if count >= need and type(bonus) == "table" and bonus.stats then
				for k, v in pairs(bonus.stats) do totals[k] = (totals[k] or 0) + v end
			end
		end
	end
	return totals
end

-- Gear Judge's judging stats (GetJudgingStats) for the character: the gear's totals stand
-- for its unbuffed stats, then Gear Judge's assumed buffs go on top as they do for you.
local function JudgingStats(class, totals)
	local function T(k) return tonumber(totals[k]) or 0 end
	local u = {}
	for s, key in pairs(STAT_KEY) do u[s] = T(key) end
	local per = AP_PER[class] or { 1, 0, 0 }
	u.ap = T("ITEM_MOD_ATTACK_POWER_SHORT") + u.str * per[1] + u.agi * per[2]
	u.rap = T("ITEM_MOD_RANGED_ATTACK_POWER_SHORT") + T("ITEM_MOD_ATTACK_POWER_SHORT") + u.agi * per[3]
	u.spSchool, u.sp = {}, 0
	local generic = T("ITEM_MOD_SPELL_POWER_SHORT") + T("ITEM_MOD_SPELL_DAMAGE_DONE_SHORT")
	for school = 2, 7 do
		u.spSchool[school] = generic + T(SCHOOL_KEY[school])
		u.sp = math.max(u.sp, u.spSchool[school])
	end
	u.heal = T("ITEM_MOD_SPELL_POWER_SHORT") + T("ITEM_MOD_SPELL_HEALING_DONE_SHORT")
	u.armor = T("RESISTANCE0_NAME") + T("ITEM_MOD_ARMOR_SHORT") + 2 * u.agi
	u.mana = 15 * u.int
	u.buffHitPct, u.buffSpellHitPct = 0, 0
	local j = {}
	for k, v in pairs(u) do j[k] = v end
	j.assumedHitPct, j.assumedSpellHitPct = 0, 0
	local be = MSC.BuffEngine
	local a = be and be.GetAssumedBuffSum and be:GetAssumedBuffSum()
	if a then
		local d = {}
		for s in pairs(STAT_KEY) do
			j[s] = (u[s] + a.flat[s]) * a.mult[s]
			d[s] = j[s] - u[s]
		end
		j.ap = (u.ap + a.ap + d.str * per[1] + d.agi * per[2]) * a.apMult
		j.rap = (u.rap + a.rap + d.agi * per[3]) * a.rapMult
		j.spSchool, j.sp = {}, 0
		for school = 2, 7 do
			j.spSchool[school] = (u.spSchool[school] or 0) + a.sp + a.spSchool[school]
			j.sp = math.max(j.sp, j.spSchool[school])
		end
		j.heal = u.heal + a.heal
		j.armor = u.armor + a.armor + 2 * d.agi
		j.mana = u.mana + a.mana + 15 * d.int
		j.assumedHitPct, j.assumedSpellHitPct = a.hit, a.spellHit
	end
	return j
end

-- Gear Judge's GetGearPower for the character's gear and class.
local function GearPower(links, class, w, leveling)
	if not w then return nil end
	local function W(k) return tonumber(w[k]) or 0 end
	local hitW = math.max(W("ITEM_MOD_HIT_RATING_SHORT"), W("ITEM_MOD_HIT_SPELL_RATING_SHORT")) / 10
	local critW = math.max(W("ITEM_MOD_CRIT_RATING_SHORT"), W("ITEM_MOD_SPELL_CRIT_RATING_SHORT")) / 14
	local spW = W("ITEM_MOD_SPELL_POWER_SHORT") + W("ITEM_MOD_SPELL_HEALING_DONE_SHORT")
	local spDmgW = math.max(W("ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"), W("ITEM_MOD_SPELL_POWER_SHORT"))
	local dpsW = W("ITEM_MOD_DAMAGE_PER_SECOND_SHORT")
	local ohW = w["MSC_WEAPON_DPS_OH"] and W("MSC_WEAPON_DPS_OH") or 0.5 * dpsW
	local hunter = class == "HUNTER"
	local noRanged = class == "WARRIOR" or class == "ROGUE"
	local power = 0
	for _, slot in ipairs(GEAR_TOTAL_SLOTS) do
		local link = links[slot]
		if link and not (noRanged and slot == 18) then
			if (tonumber(link:match("item:%-?%d+:(%-?%d*)") or "") or 0) ~= 0 then
				link = link:gsub("(item:%-?%d+:)%-?%d*", "%10", 1)
			end
			local stats = MSC.GetRawItemStats(link)
			if not MSC.StatCache[link] then return nil end
			local proc = type(stats._AUTO_PROC) == "table" and stats._AUTO_PROC or nil
			local est = type(stats._PROC_ESTIMATE) == "table" and stats._PROC_ESTIMATE.ap or 0
			local estKey = (slot == 18) and "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" or "ITEM_MOD_ATTACK_POWER_SHORT"
			for k, v in pairs(stats) do
				if type(v) == "number" then
					if proc and proc.stat == k then v = v - (proc.val or 0) end
					if k == estKey then v = v - est end
					if GP_HIT[k] then power = power + v * hitW
					elseif GP_CRIT[k] then power = power + v * critW
					elseif GP_RATING[k] then power = power + v * W(k) / GP_RATING[k]
					elseif k == "ITEM_MOD_SPELL_POWER_SHORT" then power = power + v * spW
					elseif k == "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" then power = power + v * spDmgW
					elseif GP_PLAIN[k] then power = power + v * W(k) end
				end
			end
			local dps = tonumber(stats.MSC_WEAPON_DPS)
			if not dps then
				dps = (tonumber(stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or 0)
					- ((proc and proc.stat == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT") and (proc.val or 0) or 0)
			end
			if leveling then
				-- (a leveling gear point leaves the weapon out)
			elseif hunter then
				if slot == 18 then power = power + dps * dpsW end
			elseif slot == 16 then power = power + dps * dpsW
			elseif slot == 17 then power = power + dps * ohW end
		end
	end
	return power
end

---------------------------------------------------------------------------------------------
-- Pointing Gear Judge at the character
---------------------------------------------------------------------------------------------

-- The functions that read "player" through globals (not file-local copies): the class
-- module's methods and Gear Judge's leveling-row functions. While the character is judged,
-- they see an environment where "player" is the character.
local function EnvFunctions(module)
	local list = {}
	for _, fn in pairs(module) do
		if type(fn) == "function" then list[#list + 1] = fn end
	end
	for _, name in ipairs({ "GetLevelingRow", "LevelingDrift", "LevelingDriftShare" }) do
		if type(MSC[name]) == "function" then list[#list + 1] = MSC[name] end
	end
	return list
end

local function PlayerEnv(c)
	local env = {
		UnitLevel = function(unit, ...)
			if unit == "player" then return c.level end
			return UnitLevel(unit, ...)
		end,
		UnitClass = function(unit, ...)
			if unit == "player" then return c.className or c.class, c.class, c.classID end
			return UnitClass(unit, ...)
		end,
		UnitRace = function(unit, ...)
			if unit == "player" then return c.raceName or c.race, c.race end
			return UnitRace(unit, ...)
		end,
		GetInventoryItemLink = function(unit, slot, ...)
			if unit == "player" then return c.links[slot] end
			return GetInventoryItemLink(unit, slot, ...)
		end,
		GetInventoryItemID = function(unit, slot, ...)
			if unit == "player" then
				local link = c.links[slot]
				return link and tonumber(link:match("item:(%-?%d+)")) or nil
			end
			return GetInventoryItemID(unit, slot, ...)
		end,
	}
	return setmetatable(env, { __index = _G, __newindex = _G })
end

-- What is worked out for a character (its gear's totals, weights, private caches), kept beside
-- its data rather than in it, so none of it goes into the saved data. Weak: a character's
-- state goes with its data (a new inspect is a new table).
local runtime = setmetatable({}, { __mode = "k" })
local function State(c)
	local st = runtime[c]
	if not st then
		st = { caches = { processed = {}, slot = {} } }
		runtime[c] = st
	end
	return st
end

-- Runs fn() with Gear Judge pointed at character c (see the top of the file) and puts
-- everything back afterwards, also when fn fails. Returns fn's results, or nil, "ERROR".
local function As(c, fn)
	local st = State(c)
	local module = modules[c.class]
	local saved, envs = {}, {}
	local function Set(key, value)
		saved[#saved + 1] = { key, MSC[key] }
		MSC[key] = value
	end
	local orig = {}
	for _, key in ipairs({ "GetRaidBlend", "GetForeverDefenseTarget", "GetRingRole", "ApplyForeverExpertise",
		"GetGearHitRating" }) do orig[key] = MSC[key] end
	local totals = st.totals
	local judging = JudgingStats(c.class, totals)
	local _, myClass = UnitClass("player")

	local ok, a, b, d = pcall(function()
		Set("CurrentClass", module)
		Set("BonusContext", { race = c.race, level = c.level, ap = judging.ap, talentRanks = c.ranks })
		Set("ProcessedStatCache", st.caches.processed)
		Set("SlotCache", st.caches.slot)
		Set("OffSpecKey", nil) -- your off-spec's PvP profile would make theirs PvP
		Set("GetForeverLevel", function() return c.level end)
		Set("GetTabPointsSpent", function(tab) return c.points and c.points[tab] or 0 end)
		Set("GetBuildRole", function() return st.buildRole or {} end)
		Set("IsGearingForPvP", function() return false end)
		Set("IsPvPTalentBuild", function() return false end)
		Set("IsPvPWeightsActive", function() return false end)
		Set("GetRaidBlend", function(level) return orig.GetRaidBlend(level or c.level) end)
		Set("GetForeverDefenseTarget", function(level) return orig.GetForeverDefenseTarget(level or c.level) end)
		Set("GetForeverAgiPerCrit", function(level)
			local t = MSC.ForeverCritPerStat and MSC.ForeverCritPerStat[c.class]
			local L = math.max(1, math.min(60, math.floor(level or c.level)))
			return (t and t.agi and t.agi[L]) or 20
		end)
		Set("GetForeverIntPerSpellCrit", function(level)
			local t = MSC.ForeverCritPerStat and MSC.ForeverCritPerStat[c.class]
			local L = math.max(1, math.min(60, math.floor(level or c.level)))
			return (t and t.int and t.int[L]) or 60
		end)
		Set("GetGearStatTotals", function() return totals end)
		Set("GetJudgingStats", function() return judging end)
		-- hit % from the gear and the assumed buffs (talents' and racials' aren't known)
		Set("GetForeverHitPercent", function(_, kind)
			local gear = orig.GetGearHitRating and orig.GetGearHitRating(kind or "MELEE") or 0
			local fromRating = (gear or 0) / 10
			local modifier = (kind == "SPELL") and judging.assumedSpellHitPct or judging.assumedHitPct
			return fromRating + modifier, fromRating, modifier
		end)
		Set("GetPlayerStat", function(_, stat)
			local function T(k) return tonumber(totals[k]) or 0 end
			if stat == "HIT" then return (MSC:GetForeverHitPercent("MELEE")) end
			if stat == "SPELL_HIT" then return (MSC:GetForeverHitPercent("SPELL")) end
			if stat == "CRIT" then return T("ITEM_MOD_CRIT_RATING_SHORT") end
			if stat == "SPELL_CRIT" then return T("ITEM_MOD_SPELL_CRIT_RATING_SHORT") end
			if stat == "DEFENSE" then return 5 * c.level + T(DEFENSE) / 2.36 end
			if stat == "HEALING" then return judging.heal end
			if stat == "SPELL_POWER" then return judging.spSchool[2] or 0 end
			return 0
		end)
		Set("GetForeverExpertiseBase", function()
			if c.class == "ROGUE" then return (c.ranks.WEAP_EXPERTISE or 0) * 1 end
			return 0
		end)
		Set("GetRingRole", function(_, spec) return orig.GetRingRole(c.class, spec) end)
		-- Gear Judge's expertise step reads your class for its Hunter check: answer it for theirs
		Set("ApplyForeverExpertise", function(weights, raw, spec, activeCaps)
			local s = spec
			if myClass == "HUNTER" and c.class ~= "HUNTER" then s = tostring(spec or "") .. " Melee" end
			orig.ApplyForeverExpertise(weights, raw, s, activeCaps)
			if c.class == "HUNTER" and myClass ~= "HUNTER" and not tostring(spec or ""):find("Melee")
				and not tonumber((raw or weights)[EXPERTISE]) then
				-- as Gear Judge does for a ranged Hunter: no expertise weight, and no cap curve
				weights[EXPERTISE] = nil
				if MSC.ForeverExpertiseState then MSC.ForeverExpertiseState[weights] = nil end
			end
		end)
		Set("ApplyForeverUncrushable", function() end) -- reads your dodge and parry
		Set("CanDualWield", function()
			if c.class == "WARRIOR" or c.class == "ROGUE" or c.class == "HUNTER" then return true end
			if c.class == "SHAMAN" then return (c.ranks.DUAL_WIELD or 0) > 0 end
			return false
		end)
		Set("GetGearPower", function(w, leveling) return GearPower(c.links, c.class, w, leveling) end)
		local env = PlayerEnv(c)
		for _, f in ipairs(EnvFunctions(module)) do
			envs[#envs + 1] = { f, getfenv(f) }
			setfenv(f, env)
		end
		return fn(module)
	end)
	for i = #envs, 1, -1 do setfenv(envs[i][1], envs[i][2]) end
	for i = #saved, 1, -1 do MSC[saved[i][1]] = saved[i][2] end
	if not ok then
		local handler = geterrorhandler and geterrorhandler()
		if handler and not Sim.reported then Sim.reported = true; handler(a) end
		return nil, "ERROR"
	end
	return a, b, d
end

---------------------------------------------------------------------------------------------
-- Profile and weights
---------------------------------------------------------------------------------------------

-- The class's leveling role for the character's group role, when it has one (Gear Judge picks
-- leveling roles from talents; a Talents plugin build forces one the same way).
local function InDungeon()
	local inside, kind = IsInInstance()
	return inside and kind == "party" or false
end

local function BuildRole(module, role, dungeon)
	for _, r in ipairs(GROUP_ROLE[dungeon and "dungeon" or "solo"][role or ""] or {}) do
		if module.LowLevelRoles and module.LowLevelRoles[r] then return { leveling = r } end
	end
	return {}
end

-- A weapon in the off hand (Warrior's GetSpec asks your gear through a file-local function)
local function DualWielding(c)
	local oh = c.links[17]
	return oh and select(6, C_Item.GetItemInfoInstant(oh)) == 2
end

local function PickSpec(c, module)
	-- a profile named outright (c.spec: your own Gear Judge profile, for "/par gjcheck")
	if c.spec and ((module.Weights and module.Weights[c.spec]) or (module.LevelingWeights and module.LevelingWeights[c.spec])) then
		return c.spec
	end
	local key = module.GetSpec and module:GetSpec() or "Default"
	if c.class == "WARRIOR" and type(key) == "string" then
		local dw = DualWielding(c)
		local function Rank(k) return c.ranks[k] or 0 end
		local suffix = key:match("^Leveling_DW(_%d+_%d+)$") or key:match("^Leveling(_%d+_%d+)$")
		if suffix and (key == "Leveling_DW" .. suffix or key == "Leveling" .. suffix) then
			local forced = State(c).buildRole and State(c).buildRole.leveling
			local isDW = (forced ~= "Leveling" and (Rank("DW_SPEC") > 0 or Rank("RAGING_BLOWS") > 0 or dw))
				or (Rank("DW_SPEC") > 0 and dw)
			key = (isDW and "Leveling_DW" or "Leveling") .. suffix
		elseif key == "FURY_DW" or key == "FURY_2H" then
			key = dw and "FURY_DW" or "FURY_2H"
		end
	end
	return key
end

local function BuildWeights(c, module)
	local key = PickSpec(c, module)
	local raw
	if module.Weights and module.Weights[key] then
		raw = module.Weights[key]
	elseif module.LevelingWeights and module.LevelingWeights[key] then
		raw = MSC:GetLevelingRow(module, key)
	end
	if not raw then return nil end
	local weights = MSC:ApplyWeightPipeline(raw, key)
	return weights, key
end

---------------------------------------------------------------------------------------------
-- Can they use it?
---------------------------------------------------------------------------------------------

-- Gear Judge's usability check (IsItemUsable) for the character's class and level: weapon
-- types the class module allows, armor up to its heaviest, shields and relics, and the
-- tooltip's "Classes:" line.
local function Usable(c, module, link)
	local _, _, _, _, _, _, _, _, _, _, _, classID, subClassID = GetItemInfo(link)
	if classID == 2 and module.ValidWeapons and not module.ValidWeapons[subClassID] then return false end
	if classID == 4 then
		if subClassID == 6 then return SHIELD_CLASSES[c.class] == true end
		if RELIC_CLASS[subClassID] then return RELIC_CLASS[subClassID] == c.class end
		local armor = CLASS_ARMOR[c.class] or { 1, 1 }
		if subClassID and subClassID > 0 and subClassID <= 4 and subClassID > armor[c.level >= 40 and 2 or 1] then return false end
	end
	local tip = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
	local allowed = ITEM_CLASSES_ALLOWED and ITEM_CLASSES_ALLOWED:gsub("%%s", "")
	for _, line in ipairs(tip and tip.lines or {}) do
		local text = line.leftText
		if type(text) == "string" and allowed and text:find(allowed, 1, true) and c.className
			and not text:find(c.className, 1, true) then
			return false
		end
	end
	return true
end

---------------------------------------------------------------------------------------------
-- The judgement
---------------------------------------------------------------------------------------------

-- Is every item ready to be read: the client has it and Gear Judge has scanned it?
local function Scanned(link)
	if not GetItemInfo(link) then
		local id = tonumber(link:match("item:(%d+)"))
		if id and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
		return false
	end
	MSC.GetRawItemStats(link)
	return MSC.StatCache[link] ~= nil
end

-- Character c, as an inspect gives it (see Inspect.lua): class (file name), className
-- (localized), race (file name), level, links (by slot), ranks (Gear Judge talent key ->
-- rank), points (per tree), role (group role), and spec when a Gear Judge profile is named
-- outright. Its weights are kept (beside it) until Gear Judge's scoring, its role, the
-- dungeon-or-not or the named profile changes.
local function Prepare(c)
	for _, slot in ipairs(GEAR_TOTAL_SLOTS) do
		local link = c.links[slot]
		if link and not Scanned(link) then return nil, "NOT_CACHED" end
	end
	local st = State(c)
	st.totals = st.totals or GearTotals(c.links)
	if not st.totals then return nil, "NOT_CACHED" end
	local dungeon = InDungeon()
	st.buildRole = BuildRole(modules[c.class], c.role, dungeon)
	local rev = MSC.ScoringRevision or 0
	local sig = tostring(c.role) .. "|" .. tostring(dungeon) .. "|" .. tostring(c.spec)
	if st.weights and st.weightsRev == rev and st.weightsSig == sig then return st end
	wipe(st.caches.processed); wipe(st.caches.slot)
	local weights, key = As(c, function(module) return BuildWeights(c, module) end)
	if not weights then return nil, key == "ERROR" and "ERROR" or "NO_PROFILE" end
	st.weights, st.spec, st.weightsRev, st.weightsSig = weights, key, rev, sig
	local module = modules[c.class]
	st.specName = module.PrettyNames and module.PrettyNames[key] or key
	return st
end

-- How much link would upgrade character c, as Gear Judge would judge it: a result table
-- { upgradePct, upgrade, slot, spec, specName } or nil and a reason, as
-- SharpiesGearJudgeAPI.ScoreItem gives them (NOT_CACHED, NOT_EQUIPPABLE, NOT_USABLE, ERROR,
-- NOT_READY), plus SHIELD_TANK (a shield tank isn't told a two-hander is an upgrade).
function Sim.Score(c, link)
	if not Sim.Ready(c.class) then return nil, "NOT_READY" end
	if not Scanned(link) then return nil, "NOT_CACHED" end
	local equipLoc = select(9, GetItemInfo(link))
	if not equipLoc or equipLoc == "" or equipLoc == "INVTYPE_NON_EQUIP" or equipLoc == "INVTYPE_NON_EQUIP_IGNORE"
		or equipLoc == "INVTYPE_BAG" then
		return nil, "NOT_EQUIPPABLE"
	end
	local st, why = Prepare(c)
	if not st then return nil, why end
	if not Usable(c, modules[c.class], link) then return nil, "NOT_USABLE" end
	local weights, spec = st.weights, st.spec
	return As(c, function()
		local gear = {}
		for slot, l in pairs(c.links) do gear[slot] = l end
		local slot = MSC.GetComparisonSlot(link, equipLoc, weights, spec, gear)
		if not slot then return nil, "NOT_EQUIPPABLE" end
		local result = { slot = slot, spec = spec, specName = st.specName }
		if gear[slot] == link or (TWIN[slot] and gear[TWIN[slot]] == link) then
			result.upgrade, result.upgradePct = 0, 0
			return result
		end
		local old, oldTotals = MSC:GetTotalCharacterScore(gear, weights, spec)
		local new = {}
		for s, l in pairs(gear) do new[s] = l end
		new[slot] = link
		local wearing2H = gear[16] and TWO_HAND[select(9, GetItemInfo(gear[16])) or ""]
		if slot == 16 and TWO_HAND[equipLoc] then
			new[17] = nil
		elseif slot == 17 and wearing2H then
			new[16] = nil -- (Gear Judge would pair a main hand from your bags; theirs aren't known)
		end
		local score, newTotals = MSC:GetTotalCharacterScore(new, weights, spec)
		score = score + (MSC.ForeverHitCapCorrection(weights, MSC.HitRatingOf(oldTotals), MSC.HitRatingOf(newTotals), true) or 0)
		if MSC.ForeverExpertiseCorrection then
			score = score + (MSC.ForeverExpertiseCorrection(weights, MSC.ExpertiseRatingOf(oldTotals),
				MSC.ExpertiseRatingOf(newTotals), true) or 0)
		end
		-- the tank defense floor (Gear Judge's safety caps, from the gear)
		for _, rule in ipairs(MSC.SAFETY_CAPS and MSC.SAFETY_CAPS[c.class] or {}) do
			local upper = tostring(spec or ""):upper()
			if rule.stat == "DEFENSE_FLOOR" and (weights[DEFENSE] or 0) > 0 and not (upper:find("_AOE") or upper:find("FARM")) then
				local floor = MSC.GetDefenseFloor and MSC:GetDefenseFloor(rule) or rule.base
				local current = c.level * 5 + math.floor((oldTotals[DEFENSE] or 0) / 2.36)
				local future = current + ((newTotals[DEFENSE] or 0) - (oldTotals[DEFENSE] or 0)) / 2.36
				if current >= floor and future < floor - 0.1 then score = score - rule.penalty end
			end
		end
		if slot == 16 and TWO_HAND[equipLoc] and SHIELD_CLASSES[c.class] and not wearing2H then
			local upper = tostring(spec or ""):upper()
			if upper:find("TANK") or upper:find("PROT") then
				if score > old then score = old end
				result.shieldTank = true
			end
		end
		result.upgrade = score - old
		if old > 0 then result.upgradePct = result.upgrade / old * 100 end
		return result
	end)
end

-- Forget what was worked out for a character (its gear or data changed in place).
function Sim.Forget(c) runtime[c] = nil end

---------------------------------------------------------------------------------------------
-- Reading a character's talents from the game
---------------------------------------------------------------------------------------------

-- Talent ranks by Gear Judge's talent keys, and points per tree, from a trait config (an
-- inspect's, or your own). Forever puts the three trees side by side in one tree: x < 4000
-- is tree 1, < 8000 tree 2, the rest tree 3.
function Sim.ReadTalents(configID, class)
	local ranks, purchased, active = {}, { 0, 0, 0 }, { 0, 0, 0 }
	local config = C_Traits and C_Traits.GetConfigInfo and C_Traits.GetConfigInfo(configID)
	for _, treeID in ipairs(config and config.treeIDs or {}) do
		for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
			local node = C_Traits.GetNodeInfo(configID, nodeID)
			if node and node.posX then
				local tree = node.posX < 4000 and 1 or node.posX < 8000 and 2 or 3
				purchased[tree] = purchased[tree] + (node.ranksPurchased or 0)
				active[tree] = active[tree] + (node.activeRank or 0)
				local rank = math.max(node.ranksPurchased or 0, node.activeRank or 0)
				local entryID = node.activeEntry and node.activeEntry.entryID
				if rank > 0 and entryID then
					local entry = C_Traits.GetEntryInfo(configID, entryID)
					local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
					local key = def and def.spellID and Sim.TalentKey(class, def.spellID)
					if key then ranks[key] = math.max(ranks[key] or 0, rank) end
				end
			end
		end
	end
	local points = purchased[1] + purchased[2] + purchased[3] > 0 and purchased or active
	return ranks, points
end

-- You, as an inspect would give you: for judging yourself the same way as the party.
function Sim.Me()
	local className, class, classID = UnitClass("player")
	local raceName, race = UnitRace("player")
	local links = {}
	for _, slot in ipairs(GEAR_TOTAL_SLOTS) do links[slot] = GetInventoryItemLink("player", slot) end
	local configID = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
	local ranks, points = {}, { 0, 0, 0 }
	if configID then ranks, points = Sim.ReadTalents(configID, class) end
	return { class = class, className = className, classID = classID, race = race, raceName = raceName,
		level = UnitLevel("player"), links = links, ranks = ranks, points = points,
		role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player") or nil }
end
