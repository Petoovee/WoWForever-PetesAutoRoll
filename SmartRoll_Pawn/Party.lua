-- SmartRoll_Pawn party report: party members are inspected in the background out of combat (on joining
-- and every 30s for anyone whose data is stale). When a roll starts, the item is rated from those
-- saved inspects with the Pawn scale for each member's spec (group role first, then talents), and every member's upgrade % is printed
-- to your own chat window. No inspect happens on the roll itself. With "/smartroll announce on",
-- one line naming the biggest upgrade also goes to party chat, when it is at least
-- SmartRollDB.announcePct (default 1%) or an empty slot.
local API = SmartRoll
local SLOTS = {
	INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
	INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
	INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
	INVTYPE_2HWEAPON = { 16, 17 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
	INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
local REFRESH_AFTER = 120 -- background refresh re-inspects members whose data is older than this (seconds)
local queue, inspecting = {}, nil

-- The talent tree a Pawn spec lives in: the same number, except druids, where Feral Damage (2) and
-- Feral Tank (3) share tree 2 and Restoration (4) is tree 3.
local function TreeOf(classID, spec)
	if classID == 11 then return spec == 4 and 3 or spec == 3 and 2 or spec end
	return spec
end

-- Their Pawn spec. Talent points alone can't separate a feral cat from a bear (or a holy-specced
-- paladin who's tanking), so the group role decides: of the class's Pawn specs with the role they
-- have set, the one whose tree has the most points (the inspected spec wins ties). With no role
-- set, or one no spec of theirs fits (a hunter as tank), it's the tree with the most points.
local function SpecFor(unit, data)
	local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
	local best, most = nil, -1
	for spec, info in ipairs(PawnLocal.Specs[data.classID] or {}) do
		if info.Role == role then
			local pts = (data.points and data.points[TreeOf(data.classID, spec)] or 0) + (spec == data.specIndex and 0.5 or 0)
			if pts > most then best, most = spec, pts end
		end
	end
	return best or data.specIndex
end

-- Raw Pawn value of an item for one scale.
-- Returns nil when the item isn't in the game's cache yet.
local function Value(link, scale)
	local item = link and PawnGetItemData(link)
	if not item or not item.Stats then return nil end
	return PawnGetItemValue(item.Stats, item.Level, item.SocketBonusStats, scale, false, true, true) or 0
end

local function Report(link, tries)
	local _, _, _, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID = C_Item.GetItemInfo(link)
	local slots = equipLoc and SLOTS[equipLoc]
	if not slots or not PawnGetItemData then return end -- not gear, or Pawn missing
	if not PawnGetItemData(link) then
		if (tries or 0) < 10 then C_Timer.After(0.5, function() Report(link, (tries or 0) + 1) end) end
		return
	end
	local rows = {}
	local best = nil
	for _, upgrade in ipairs(PawnIsItemAnUpgrade(PawnGetItemData(link)) or {}) do
		best = math.max(best or 0, upgrade.PercentUpgrade)
	end
	-- Pawn reports an empty slot as PawnBigUpgradeThreshold (100 = +10000%): rank it like a party member's empty slot.
	local empty = best and PawnBigUpgradeThreshold and best >= PawnBigUpgradeThreshold
	tinsert(rows, { pct = empty and math.huge or best or -1, who = UnitName("player"), text = "You: " .. (empty and "|cff00ff00empty slot|r"
		or best and format("|cff00ff00+%.0f%%|r", best * 100) or "no upgrade") })

	local missing = false -- some equipped item isn't in the game's item cache yet
	for i = 1, GetNumSubgroupMembers() do
		local unit = "party" .. i
		local name, data = UnitName(unit), SmartRollDB.party[UnitGUID(unit) or ""]
		if not data then
			tinsert(rows, { pct = -3, who = name, text = name .. ": |cff888888not inspected yet|r" })
		else
			-- Their spec's Pawn scale, from their group role and the talents the inspect reported
			local scaleName, specID = nil, SpecFor(unit, data)
			for thisName, scale in pairs(PawnCommon.Scales) do
				if specID and scale.Provider == "Classic" and scale.ClassID == data.classID and scale.SpecID == specID then scaleName = thisName end
			end
			local newValue = scaleName and Value(link, scaleName) or 0
			local result, pct
			if not scaleName then
				result, pct = "|cff888888spec unknown|r", -3
			elseif API.IsArmorType(equipLoc, classID, subclassID) and subclassID ~= API.ArmorFor(data.class, data.level) then
				result, pct = "not their armor type", -2
			elseif newValue <= 0 then
				result, pct = "can't use", -2
			else
				-- Compare against the slot it would replace: the weaker of two rings/trinkets/one-handers,
				-- both hands for a two-hander. A shield in the off hand isn't replaced by a one-hander.
				local current = nil
				for _, slot in ipairs(slots) do
					local equipped = data.links[slot]
					local otherLoc = equipped and select(4, C_Item.GetItemInfoInstant(equipped))
					local skip = equipLoc == "INVTYPE_WEAPON" and slot == 17 and otherLoc ~= "INVTYPE_WEAPON" and otherLoc ~= "INVTYPE_WEAPONOFFHAND"
					local v = equipped and Value(equipped, scaleName) or 0
					if equipped and Value(equipped, scaleName) == nil then missing = true end
					if not skip then
						if equipLoc == "INVTYPE_2HWEAPON" then current = (current or 0) + v
						else current = current and math.min(current, v) or v end
					end
				end
				if not current or current <= 0 then
					result, pct = "|cff00ff00empty slot|r", math.huge
				else
					pct = (newValue - current) / current
					result = pct > 0 and format("|cff00ff00+%.0f%%|r", pct * 100) or "no upgrade"
				end
			end
			local age = time() - data.time
			local spec = PawnLocal.Specs[data.classID] and PawnLocal.Specs[data.classID][specID]
			tinsert(rows, { pct = pct, who = name, text = format("%s (%s%s %d): %s%s%s", name, spec and (spec.Name .. " ") or "",
				data.className, data.level, result, (minLevel or 0) > data.level and format(" |cffff8800(needs %d)|r", minLevel) or "",
				age > REFRESH_AFTER and format(" |cff888888[gear %dm old]|r", age / 60) or "") })
		end
	end
	if missing and (tries or 0) < 10 then -- asking Pawn above makes the client load them; try again shortly
		C_Timer.After(1, function() Report(link, (tries or 0) + 1) end)
		return
	end
	sort(rows, function(a, b) return a.pct > b.pct end)
	if SmartRollDB.partyReport then
		print("|cff33ccffSmartRoll|r " .. link .. ":")
		for _, row in ipairs(rows) do print("   " .. row.text) end
	end
	local top = rows[1]
	if SmartRollDB.partyAnnounce and top and top.pct > 0 and top.pct * 100 >= (SmartRollDB.announcePct or 1) then
		-- Party chat takes no color codes, only the item link. Chat can be locked right after a
		-- boss (combat, encounter): wait for it to open, up to 30 s, while still in a party.
		-- Everyone tied at the top (several empty slots, or the same %) is named, in report order.
		local names = {}
		for _, row in ipairs(rows) do
			if row.pct == top.pct then names[#names + 1] = row.who end
		end
		local msg = format("SmartRoll: %s - biggest upgrade: %s (%s)", link, table.concat(names, ", "),
			top.pct == math.huge and "empty slot" or format("+%.0f%%", top.pct * 100))
		local function Send(wait)
			if not IsInGroup() or IsInRaid() then return end
			if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
				if wait < 30 then C_Timer.After(1, function() Send(wait + 1) end) end
				return
			end
			C_ChatInfo.SendChatMessage(msg, "PARTY")
		end
		Send(0)
	end
end

local function NextInspect()
	-- CheckInteractDistance is blocked in combat; the queue waits and the 30 s ticker resumes it.
	if inspecting or InCombatLockdown() then return end
	local unit = tremove(queue, 1)
	if not unit then return end
	local guid = UnitGUID(unit)
	if guid and CanInspect(unit) and CheckInteractDistance(unit, 1) and not (InspectFrame and InspectFrame:IsShown()) then
		inspecting = { unit = unit, guid = guid }
		NotifyInspect(unit)
		C_Timer.After(3, function() -- no answer: give up on this one
			if inspecting and inspecting.guid == guid then inspecting = nil; NextInspect() end
		end)
	else
		NextInspect() -- out of range or offline: keep the last data we have
	end
end

local function QueueParty() -- members never inspected, or whose data is older than REFRESH_AFTER
	for i = 1, GetNumSubgroupMembers() do
		local data = SmartRollDB.party[UnitGUID("party" .. i) or ""]
		local wanted = not data or time() - data.time > REFRESH_AFTER
		if wanted and not tContains(queue, "party" .. i) then tinsert(queue, "party" .. i) end
	end
	NextInspect()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("START_LOOT_ROLL")
frame:RegisterEvent("INSPECT_READY")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		SmartRollDB.party = SmartRollDB.party or {}
		for guid, data in pairs(SmartRollDB.party) do -- forget gear older than a week
			if time() - data.time > 7 * 86400 then SmartRollDB.party[guid] = nil end
		end
		C_Timer.NewTicker(30, function()
			if SmartRollDB.partyReport and IsInGroup() and not IsInRaid() and not InCombatLockdown() then QueueParty() end
		end)
	elseif event == "START_LOOT_ROLL" and (SmartRollDB.partyReport or SmartRollDB.partyAnnounce) and IsInGroup() and not IsInRaid() then
		local link = GetLootRollItemLink(arg1) -- report from the saved inspects; no inspecting mid-fight
		if link then Report(link) end
	elseif event == "GROUP_ROSTER_UPDATE" and SmartRollDB.partyReport and IsInGroup() and not IsInRaid() and not InCombatLockdown() then
		QueueParty()
	elseif event == "INSPECT_READY" and inspecting and arg1 == inspecting.guid then
		local unit = inspecting.unit
		C_Timer.After(0.3, function() -- give the client a moment to fill in the item links
			if UnitGUID(unit) == arg1 then
				local className, classFile, classID = UnitClass(unit)
				local data = { time = time(), level = UnitLevel(unit), class = classFile, className = className, classID = classID, links = {} }
				for _, slot in ipairs(GEAR_SLOTS) do data.links[slot] = GetInventoryItemLink(unit, slot) end
				-- Their spec = the talent tree with the most points, read before ClearInspectPlayer clears it.
				-- Forever puts the three trees side by side in one modern talent tree: x < 4000 is tree 1,
				-- < 8000 tree 2, the rest tree 3, the same order as Pawn's spec numbers (Warrior: Arms, Fury, Prot) except druids, fixed below.
				-- GetInspectSpecialization is no use here: Forever has one specialization per class.
				local configID = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
				local config = C_Traits and C_Traits.GetConfigInfo and C_Traits.GetConfigInfo(configID)
				local purchased, active = { 0, 0, 0 }, { 0, 0, 0 }
				for _, treeID in ipairs(config and config.treeIDs or {}) do
					for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
						local node = C_Traits.GetNodeInfo(configID, nodeID)
						if node and node.posX then
							local tree = node.posX < 4000 and 1 or node.posX < 8000 and 2 or 3
							purchased[tree] = purchased[tree] + (node.ranksPurchased or 0)
							active[tree] = active[tree] + (node.activeRank or 0)
						end
					end
				end
				-- Some inspect data only fills in activeRank, so use that when nothing shows as purchased
				local points = purchased[1] + purchased[2] + purchased[3] > 0 and purchased or active
				local most = 0
				for tree = 1, 3 do
					if points[tree] > most then most, data.specIndex = points[tree], tree end
				end
				-- Pawn splits druid Feral into 2 (Damage) and 3 (Tank), so Restoration is 4.
				-- Feral stays Damage here; SpecFor makes it Tank when their group role says so.
				if classID == 11 and data.specIndex == 3 then data.specIndex = 4 end
				data.points = points -- per tree, for SpecFor
				if next(data.links) then SmartRollDB.party[arg1] = data end -- empty = inspect came back blank
			end
			ClearInspectPlayer()
			inspecting = nil
			C_Timer.After(0.5, NextInspect) -- small gap so the server doesn't throttle inspects
		end)
	end
end)

-- Settings page rows (below Upgrades.lua's Need threshold) and slash commands
API.Options.AddHeader("Party (not raids)")
API.Options.AddCheck("partyReport", "Party report in my chat",
	"When a roll starts in a party, print every member's upgrade % for the item to your own chat window. Each member is rated with the Pawn scale for their group role and talents.")
API.Options.AddCheck("partyAnnounce", "Announce the biggest upgrade in party chat",
	"When a roll starts in a party, post one line to party chat naming who gains the most from the item. Nothing is posted when no one upgrades.")
API.Options.AddStepper("announcePct", 1, "Announce only upgrades of at least %s%% (empty slots always)")

local function OnOff(key)
	return function(value)
		if value ~= "on" and value ~= "off" then return false end
		SmartRollDB[key] = value == "on"
	end
end
API.RegisterCommand("party", OnOff("partyReport"), "party on | party off")
API.RegisterCommand("announce", OnOff("partyAnnounce"), "announce on | announce off")
API.RegisterCommand("announcepct", function(value)
	if not tonumber(value) then return false end
	SmartRollDB.announcePct = tonumber(value)
end, "announcepct <number>")
API.RegisterStatus(function()
	return format("Party report %s. Party chat announce %s (from %s%%).",
		SmartRollDB.partyReport and "|cff00ff00on|r" or "|cffff0000off|r",
		SmartRollDB.partyAnnounce and "|cff00ff00on|r" or "|cffff0000off|r", SmartRollDB.announcePct or 1)
end)
