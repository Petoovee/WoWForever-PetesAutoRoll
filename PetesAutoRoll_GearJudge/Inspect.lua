-- Pete's AutoRoll Connector: Gear Judge: what the party wears, for judging their upgrades when they
-- don't run Gear Judge (Simulate.lua). Party members (not raids) are inspected in the background
-- out of combat: on joining, and every 30 s for anyone whose data is older than 2 minutes.
-- Nothing is inspected when a roll starts. Saved per GUID in PetesAutoRollDB.gjParty for a week:
-- time, level, class (file name), className, classID, race (file name), raceName, links (by slot),
-- ranks (Gear Judge talent key -> rank), points (per talent tree).
-- (The same inspecting as Pete's AutoRoll Connector: Pawn's Party.lua, which keeps its own copy;
-- only one connector is loaded.)
local _, ns = ...
local Sim = ns.Sim
local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
local REFRESH_AFTER = 120
local queue, inspecting = {}, nil
local Inspect = {}
ns.Inspect = Inspect

local function DB()
	PetesAutoRollDB.gjParty = PetesAutoRollDB.gjParty or {}
	return PetesAutoRollDB.gjParty
end

-- A party member's saved data, with their group role as it is now; nil when not inspected.
function Inspect.Data(unit)
	local data = DB()[UnitGUID(unit) or ""]
	if data then data.role = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit) or nil end
	return data
end

-- Item links someone wears, by slot. An inspect can report a worn item's ID before its link:
-- pending counts those slots, and with fill they get a bare "item:ID", so the item isn't taken
-- for an empty slot.
local function EquippedLinks(unit, fill)
	local links, pending = {}, 0
	for _, slot in ipairs(GEAR_SLOTS) do
		links[slot] = GetInventoryItemLink(unit, slot)
		local id = not links[slot] and GetInventoryItemID(unit, slot)
		if id then
			pending = pending + 1
			if fill then links[slot] = "item:" .. id end
		end
	end
	return links, pending
end

-- Inspected whenever something uses their gear: the gear rule's yielding, the report, the announce.
local function Wanted()
	local db = PetesAutoRollDB
	return (db.gjYield or db.partyReport or db.partyAnnounce) and IsInGroup() and not IsInRaid() and not InCombatLockdown()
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
		C_Timer.After(3, function() -- no answer: give up on this one (unless it answered and is being read)
			if inspecting and inspecting.guid == guid and not inspecting.answered then inspecting = nil; NextInspect() end
		end)
	else
		NextInspect() -- out of range or offline: keep the last data
	end
end

local function QueueParty()
	for i = 1, GetNumSubgroupMembers() do
		local data = DB()[UnitGUID("party" .. i) or ""]
		local stale = not data or time() - data.time > REFRESH_AFTER
		if stale and not tContains(queue, "party" .. i) then tinsert(queue, "party" .. i) end
	end
	NextInspect()
end

local function Read(unit, guid, tries)
	if UnitGUID(unit) == guid then
		-- Wait (up to 3 s) for every worn item's link; a missing one would read as an empty slot
		local links, pending = EquippedLinks(unit, tries >= 10)
		if pending > 0 and tries < 10 then
			C_Timer.After(0.3, function() Read(unit, guid, tries + 1) end)
			return
		end
		local className, class, classID = UnitClass(unit)
		local raceName, race = UnitRace(unit)
		local configID = Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID or -1
		local ranks, points = Sim.ReadTalents(configID, class)
		local data = { time = time(), level = UnitLevel(unit), class = class, className = className, classID = classID,
			race = race, raceName = raceName, links = links, ranks = ranks, points = points }
		if next(links) then DB()[guid] = data end -- empty: the inspect came back blank
		-- have the client load their items now, not when a roll starts
		for _, link in pairs(links) do
			local id = tonumber(link:match("item:(%d+)"))
			if id and not GetItemInfo(link) and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
		end
	end
	ClearInspectPlayer()
	inspecting = nil
	C_Timer.After(0.5, NextInspect) -- a small gap so the server doesn't throttle inspects
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("INSPECT_READY")
frame:RegisterEvent("GROUP_ROSTER_UPDATE")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "PLAYER_LOGIN" then
		for guid, data in pairs(DB()) do -- forget gear older than a week
			if type(data) ~= "table" or not data.time or time() - data.time > 7 * 86400 then DB()[guid] = nil end
		end
		C_Timer.NewTicker(30, function() if Wanted() then QueueParty() end end)
	elseif event == "GROUP_ROSTER_UPDATE" and Wanted() then
		QueueParty()
	elseif event == "INSPECT_READY" and inspecting and arg1 == inspecting.guid and not inspecting.answered then
		inspecting.answered = true
		local unit, guid = inspecting.unit, arg1
		-- give the client a moment to fill in the item links (talents are read before ClearInspectPlayer)
		C_Timer.After(0.3, function() Read(unit, guid, 0) end)
	end
end)
