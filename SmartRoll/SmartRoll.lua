-- SmartRoll: Need on unknown recipes for your professions (and enchanting mats if you are an
-- enchanter), Greed on everything else, Pass when there is no bag room. Gear is Needed when a
-- gear rule wants it and it's your armor type; the rules come from other addons
-- (SmartRoll_Pawn: Pawn upgrades), registered through the global SmartRoll API at the end.
local _, ns = ...
local API = {}
SmartRoll = API
local PASS, NEED, GREED = 0, 1, 2
local ROLL_NAMES = { [PASS] = "|cffaaaaaaPass|r", [NEED] = "|cff00ff00Need|r", [GREED] = "|cffffd100Greed|r" }
-- Armor subclass per class: {below level 40, from level 40}. 1 cloth, 2 leather, 3 mail, 4 plate.
local CLASS_ARMOR = {
	WARRIOR = { 3, 4 }, PALADIN = { 3, 4 }, HUNTER = { 2, 3 }, SHAMAN = { 2, 3 },
	ROGUE = { 2, 2 }, DRUID = { 2, 2 }, PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 },
}
-- Vanilla dusts, essences, shards and Nexus Crystal (backup for the Enchanting item subclass check)
local ENCHANT_MATS = {}
for _, id in ipairs({ 10940, 11083, 11137, 11176, 16204, 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175,
	16202, 16203, 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725 }) do ENCHANT_MATS[id] = true end
local ENCHANTING_SKILL_LINE = 333
-- Recipe item subclass -> profession skill line
local RECIPE_SKILL_LINE = { [1] = 165, [2] = 197, [3] = 202, [4] = 164, [5] = 185, [6] = 171, [7] = 129, [8] = 333, [9] = 356 }
local myRolls = {}
local myKey = UnitName("player") .. "-" .. GetRealmName() -- known recipes are saved per character
local gearRules, commands, usages, statuses = {}, {}, {}, {}

---------------------------------------------------------------------------------------------
-- The API other SmartRoll addons use
---------------------------------------------------------------------------------------------

-- The armor subclass a class wears at a level (1 cloth, 2 leather, 3 mail, 4 plate).
function API.ArmorFor(classFile, level)
	local armor = CLASS_ARMOR[classFile] or { 1, 1 }
	return level >= 40 and armor[2] or armor[1]
end

-- Is this cloth, leather, mail or plate armor (cloaks are cloth for everyone, so no)?
function API.IsArmorType(equipLoc, classID, subclassID)
	return classID == 4 and subclassID >= 1 and subclassID <= 4 and equipLoc ~= "INVTYPE_CLOAK"
end

-- rule(link) is asked about each piece of gear in your armor type (or with none) that drops.
-- It returns "need", reason to Need it; "wait" when its item data isn't loaded yet (asked again
-- shortly, up to 5 s); nothing for no opinion. The first rule saying "need" wins.
function API.RegisterGearRule(rule) tinsert(gearRules, rule) end

-- "/smartroll <name> <value>" runs fn(value); fn returns false when the value is no good,
-- and the usage line is printed. usage is that command's part of the usage line.
function API.RegisterCommand(name, fn, usage)
	commands[name] = fn
	tinsert(usages, usage)
end

-- fn() returns one or two sentences for the status line "/smartroll <anything>" prints.
function API.RegisterStatus(fn) tinsert(statuses, fn) end

---------------------------------------------------------------------------------------------
-- Rolling
---------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("START_LOOT_ROLL")
frame:RegisterEvent("CONFIRM_LOOT_ROLL")
frame:RegisterEvent("TRADE_SKILL_SHOW")
frame:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
frame:RegisterEvent("NEW_RECIPE_LEARNED")

local function Decide(rollID, tries)
	if not SmartRollDB.enabled then return end
	local _, _, count, _, _, canNeed, canGreed = GetLootRollItemInfo(rollID)
	local link = GetLootRollItemLink(rollID)
	if not link then return end -- roll already over
	local _, _, _, _, _, _, _, stackSize, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
	local function Retry() C_Timer.After(0.5, function() Decide(rollID, tries + 1) end) end
	if not classID and tries < 10 then return Retry() end -- item data not cached yet (roll timers are 60s+)
	local isGear = equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
	local itemID = C_Item.GetItemInfoInstant(link)
	local roll, reason = GREED, nil

	local myProfessions = {} -- skill line IDs you have, e.g. 165 = Leatherworking
	for _, profIndex in pairs({ GetProfessions() }) do myProfessions[select(7, GetProfessionInfo(profIndex))] = true end

	-- Rule 1: enchanting materials when you are an enchanter
	if ENCHANT_MATS[itemID] or (classID == 7 and subclassID == 12) then
		if myProfessions[ENCHANTING_SKILL_LINE] then roll, reason = NEED, "enchanting material" end
	-- Rule 2: recipes for a profession you have, that you don't already know
	elseif classID == 9 then
		if myProfessions[RECIPE_SKILL_LINE[subclassID] or 0] then
			-- Known if it's in the list saved from your profession windows ("Pattern: X" teaches recipe "X"),
			-- or the tooltip says "Already known"
			local recipeName = strmatch(C_Item.GetItemInfo(link) or "", "^[^:]+:%s*(.+)$")
			local known = recipeName and SmartRollDB.known[myKey][recipeName] or false
			local tip = C_TooltipInfo and C_TooltipInfo.GetHyperlink(link)
			if not known and #(tip and tip.lines or {}) < 2 and tries < 10 then return Retry() end -- tooltip not loaded yet
			for _, line in ipairs(tip and tip.lines or {}) do
				if line.leftText == ITEM_SPELL_KNOWN then known = true end
			end
			if not known then roll, reason = NEED, "new recipe" end
		end
	-- Rule 3: gear in your armor type (or with no armor type) that a gear rule wants
	elseif isGear then
		local myArmor = API.ArmorFor(select(2, UnitClass("player")), UnitLevel("player"))
		if not API.IsArmorType(equipLoc, classID, subclassID) or subclassID == myArmor then
			for _, rule in ipairs(gearRules) do
				local want, why = rule(link)
				if want == "wait" and tries < 10 then return Retry() end
				if want == "need" then roll, reason = NEED, why break end
			end
		end
	end
	if roll == NEED and not canNeed then roll, reason = GREED, "can't Need this" end

	-- Rule 4: Greed only if there is room in your bags (an empty slot, or a stack it fits onto)
	if roll == GREED then
		local hasRoom = false
		for bag = 0, NUM_BAG_SLOTS do
			local free, family = C_Container.GetContainerNumFreeSlots(bag)
			if family == 0 and free > 0 then hasRoom = true end
			for slot = 1, (stackSize or 1) > 1 and C_Container.GetContainerNumSlots(bag) or 0 do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if info and info.itemID == itemID and info.stackCount + (count or 1) <= stackSize then hasRoom = true end
			end
		end
		if not hasRoom then roll, reason = PASS, "bags full" end
		if roll == GREED and not canGreed then roll, reason = PASS, "can't Greed this" end
	end

	myRolls[rollID] = roll
	RollOnLoot(rollID, roll)
	print(format("|cff33ccffSmartRoll|r: %s on %s%s", ROLL_NAMES[roll], link, reason and (" (" .. reason .. ")") or ""))
end

frame:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_LOADED" and arg1 == "SmartRoll" then
		SmartRollDB = SmartRollDB or {}
		if SmartRollDB.enabled == nil then SmartRollDB.enabled = true end
		SmartRollDB.known = SmartRollDB.known or {}
		SmartRollDB.known[myKey] = SmartRollDB.known[myKey] or {}
	elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
		-- Your own profession window is open: remember every recipe you know.
		-- (Forever doesn't let addons open professions themselves, so this is the only time the list is readable.)
		local linked = C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked()
		local guild = C_TradeSkillUI.IsTradeSkillGuild and C_TradeSkillUI.IsTradeSkillGuild()
		if not linked and not guild then
			for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
				local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
				if info and info.learned and info.name then SmartRollDB.known[myKey][info.name] = true end
			end
		end
	elseif event == "NEW_RECIPE_LEARNED" then
		local info = C_TradeSkillUI.GetRecipeInfo(arg1)
		local name = (info and info.name) or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(arg1))
		if name then SmartRollDB.known[myKey][name] = true end
	elseif event == "START_LOOT_ROLL" then
		Decide(arg1, 0)
	elseif event == "CONFIRM_LOOT_ROLL" and myRolls[arg1] == arg2 then
		-- Bind-on-pickup confirmation for a roll SmartRoll made itself
		ConfirmLootRoll(arg1, arg2)
		StaticPopup_Hide("CONFIRM_LOOT_ROLL")
	end
end)

SLASH_SMARTROLL1 = "/smartroll"
SlashCmdList.SMARTROLL = function(msg)
	local cmd, value = strsplit(" ", strlower(strtrim(msg or "")))
	if cmd == "" then ns.OpenOptions() return end
	if cmd == "on" or cmd == "off" then
		SmartRollDB.enabled = cmd == "on"
	elseif not commands[cmd] or commands[cmd](value) == false then
		print("|cff33ccffSmartRoll|r: /smartroll (settings page) | on | off" .. (#usages > 0 and " | " .. table.concat(usages, " | ") or ""))
	end
	local parts = { format("|cff33ccffSmartRoll|r is %s.", SmartRollDB.enabled and "|cff00ff00on|r" or "|cffff0000off|r") }
	for _, status in ipairs(statuses) do tinsert(parts, status()) end
	local numKnown = 0
	for _ in pairs(SmartRollDB.known[myKey]) do numKnown = numKnown + 1 end
	tinsert(parts, format("%d known recipes remembered%s.", numKnown, numKnown == 0 and " (open each profession window once)" or ""))
	print(table.concat(parts, " "))
end
