-- Pete's AutoRoll: Need on unknown recipes for your professions (and enchanting mats if you are an
-- enchanter), Greed on everything else, Pass when there is no bag room. Gear is Needed or
-- Greeded as gear rules say; the rules come from a connector addon (Pete's AutoRoll Connector: Pawn for
-- Pawn upgrades, Pete's AutoRoll Connector: Gear Judge for Sharpie's Gear Judge upgrades), loaded on demand (see
-- "Connectors" below) and registered through the global PetesAutoRoll API below.
local _, ns = ...
local API = {}
PetesAutoRoll = API
local PASS, NEED, GREED = 0, 1, 2
local ROLL_NAMES = { [PASS] = "|cffaaaaaaPass|r", [NEED] = "|cff00ff00Need|r", [GREED] = "|cffffd100Greed|r" }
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
-- The API other Pete's AutoRoll addons use
---------------------------------------------------------------------------------------------

-- rule(link, lastTry) is asked about each piece of gear that drops. It returns "need", reason
-- to Need it; "greed", reason to Greed it whatever later rules say; "wait" when data it needs
-- isn't loaded yet (asked again shortly, up to 5 s; lastTry is true on the final ask, so answer
-- with what you have); nothing for no opinion. The first rule saying "need" or "greed" wins.
-- Whether you can use the item at all is the game's call: a Need it doesn't allow becomes Greed.
function API.RegisterGearRule(rule) tinsert(gearRules, rule) end

-- "/par <name> <value>" runs fn(value); fn returns false when the value is no good,
-- and the usage line is printed. usage is that command's part of the usage line.
function API.RegisterCommand(name, fn, usage)
	commands[name] = fn
	tinsert(usages, usage)
end

-- fn() returns one or two sentences for the status line "/par <anything>" prints.
function API.RegisterStatus(fn) tinsert(statuses, fn) end

-- A line about the roll being decided (what a gear rule weighed), kept with it in the roll
-- log. Only for the roll in progress: notes from a try that ends in "wait" are dropped.
-- Color codes come off; item links stay.
local LOG_SIZE = 50
local notes -- the roll being decided: its notes
function API.RollNote(text)
	if notes and text then tinsert(notes, (tostring(text):gsub("|c%x%x%x%x%x%x%x%x([^|]*)|r", "%1"))) end
end

---------------------------------------------------------------------------------------------
-- Connectors
---------------------------------------------------------------------------------------------

-- A connector loads only on demand (## LoadOnDemand: 1) and names itself in its TOC with
-- ## X-PetesAutoRoll-Connector: <label>. Pete's AutoRoll loads one, as soon as its own saved
-- data is in (before PLAYER_LOGIN, which connectors may wait for): the one chosen on the
-- settings page (PetesAutoRollDB.connector), else the first by label that the game can load.
-- So a connector whose addon (Pawn, Sharpie's Gear Judge) is missing is never loaded, and two
-- never roll at once. A switch takes a reload: a loaded addon can't be unloaded.
local CONNECTOR_FIELD = "X-PetesAutoRoll-Connector"
local AddOns = C_AddOns or {}
local NumAddOns = AddOns.GetNumAddOns or GetNumAddOns
local AddOnInfo = AddOns.GetAddOnInfo or GetAddOnInfo
local AddOnMetadata = AddOns.GetAddOnMetadata or GetAddOnMetadata
local LoadAddOnFn = AddOns.LoadAddOn or LoadAddOn

-- The connectors installed: { { addon, label, loadable }, ... } by label. loadable is false
-- when the game can't load it (what it connects to is missing or switched off).
function ns.Connectors()
	local out = {}
	for i = 1, NumAddOns() or 0 do
		local name, _, _, loadable = AddOnInfo(i)
		local label = name and AddOnMetadata(name, CONNECTOR_FIELD)
		if label and label ~= "" then out[#out + 1] = { addon = name, label = label, loadable = loadable ~= false } end
	end
	sort(out, function(a, b) return a.label < b.label end)
	return out
end

-- ns.connector: the one loaded (or tried); ns.connectorFailure: why it didn't load.
local function LoadConnector()
	local list, pick = ns.Connectors(), nil
	for _, c in ipairs(list) do
		if c.addon == PetesAutoRollDB.connector then pick = c end
	end
	if not pick then
		for _, c in ipairs(list) do
			if c.loadable then pick = c break end
		end
	end
	if not pick then return end
	ns.connector = pick
	local ok, loaded, reason = pcall(LoadAddOnFn, pick.addon)
	if not (ok and loaded) then
		reason = ok and reason or "failed"
		ns.connectorFailure = _G["ADDON_" .. tostring(reason)] or tostring(reason or "failed")
		print(format("|cff33ccffPete's AutoRoll|r: %s couldn't be loaded (%s), so gear isn't judged. Pick another on the settings page (/par).",
			pick.addon, ns.connectorFailure))
	end
end

-- One sentence for the status line and the settings page.
function ns.ConnectorStatus()
	local c = ns.connector
	if not c then
		return #ns.Connectors() == 0 and "No gear connector installed: gear is Greeded."
			or "No gear connector can load: gear is Greeded."
	end
	if ns.connectorFailure then return format("%s couldn't be loaded (%s): gear is Greeded.", c.addon, ns.connectorFailure) end
	return format("Gear judged by %s.", c.label)
end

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
	if not PetesAutoRollDB.enabled then return end
	notes = {}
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
			local known = recipeName and PetesAutoRollDB.known[myKey][recipeName] or false
			local tip = C_TooltipInfo and C_TooltipInfo.GetHyperlink(link)
			if not known and #(tip and tip.lines or {}) < 2 and tries < 10 then return Retry() end -- tooltip not loaded yet
			for _, line in ipairs(tip and tip.lines or {}) do
				if line.leftText == ITEM_SPELL_KNOWN then known = true end
			end
			if not known then roll, reason = NEED, "new recipe" end
		end
	-- Rule 3: gear, as the gear rules say
	elseif isGear then
		for _, rule in ipairs(gearRules) do
			local want, why = rule(link, tries >= 10)
			if want == "wait" and tries < 10 then return Retry() end
			if want == "need" or want == "greed" then roll, reason = want == "need" and NEED or GREED, why break end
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
	-- The roll log (PetesAutoRollDB.log): the last LOG_SIZE rolls, oldest first. "/par log".
	local log = PetesAutoRollDB.log or {}
	PetesAutoRollDB.log = log
	tinsert(log, { time = time(), link = link, roll = roll, reason = reason, notes = notes })
	while #log > LOG_SIZE do tremove(log, 1) end
	notes = nil
	print(format("|cff33ccffPete's AutoRoll|r: %s on %s%s", ROLL_NAMES[roll], link, reason and (" (" .. reason .. ")") or ""))
end

frame:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_LOADED" and arg1 == "PetesAutoRoll" then
		PetesAutoRollDB = PetesAutoRollDB or {}
		if PetesAutoRollDB.enabled == nil then PetesAutoRollDB.enabled = true end
		PetesAutoRollDB.known = PetesAutoRollDB.known or {}
		PetesAutoRollDB.known[myKey] = PetesAutoRollDB.known[myKey] or {}
		LoadConnector()
	elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
		-- Your own profession window is open: remember every recipe you know.
		-- (Forever doesn't let addons open professions themselves, so this is the only time the list is readable.)
		local linked = C_TradeSkillUI.IsTradeSkillLinked and C_TradeSkillUI.IsTradeSkillLinked()
		local guild = C_TradeSkillUI.IsTradeSkillGuild and C_TradeSkillUI.IsTradeSkillGuild()
		if not linked and not guild then
			for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
				local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
				if info and info.learned and info.name then PetesAutoRollDB.known[myKey][info.name] = true end
			end
		end
	elseif event == "NEW_RECIPE_LEARNED" then
		local info = C_TradeSkillUI.GetRecipeInfo(arg1)
		local name = (info and info.name) or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(arg1))
		if name then PetesAutoRollDB.known[myKey][name] = true end
	elseif event == "START_LOOT_ROLL" then
		Decide(arg1, 0)
	elseif event == "CONFIRM_LOOT_ROLL" and myRolls[arg1] == arg2 then
		-- Bind-on-pickup confirmation for a roll Pete's AutoRoll made itself
		ConfirmLootRoll(arg1, arg2)
		StaticPopup_Hide("CONFIRM_LOOT_ROLL")
	end
end)

SLASH_PETESAUTOROLL1 = "/par"
SLASH_PETESAUTOROLL2 = "/petesautoroll"
SlashCmdList.PETESAUTOROLL = function(msg)
	local cmd, value = strsplit(" ", strlower(strtrim(msg or "")))
	if cmd == "" then ns.OpenOptions() return end
	if cmd == "log" then
		local log, n = PetesAutoRollDB.log or {}, tonumber(value) or 10
		if #log == 0 then print("|cff33ccffPete's AutoRoll|r: no rolls in the log yet.") return end
		print(format("|cff33ccffPete's AutoRoll|r: the last %d of %d rolls (/par log <number> for more):", math.min(n, #log), #log))
		for i = math.max(1, #log - n + 1), #log do
			local e = log[i]
			print(format("%s %s on %s%s", date("%H:%M", e.time), ROLL_NAMES[e.roll] or tostring(e.roll), e.link,
				e.reason and (" (" .. e.reason .. ")") or ""))
			for _, line in ipairs(e.notes or {}) do print("      " .. line) end
		end
		return
	end
	if cmd == "on" or cmd == "off" then
		PetesAutoRollDB.enabled = cmd == "on"
	elseif not commands[cmd] or commands[cmd](value) == false then
		print("|cff33ccffPete's AutoRoll|r: /par (settings page) | on | off | log [number]" .. (#usages > 0 and " | " .. table.concat(usages, " | ") or ""))
	end
	local parts = { format("|cff33ccffPete's AutoRoll|r is %s.", PetesAutoRollDB.enabled and "|cff00ff00on|r" or "|cffff0000off|r"),
		ns.ConnectorStatus() }
	for _, status in ipairs(statuses) do tinsert(parts, status()) end
	local numKnown = 0
	for _ in pairs(PetesAutoRollDB.known[myKey]) do numKnown = numKnown + 1 end
	tinsert(parts, format("%d known recipes remembered%s.", numKnown, numKnown == 0 and " (open each profession window once)" or ""))
	print(table.concat(parts, " "))
end
