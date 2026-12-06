-- Pete's AutoRoll Connector: Gear Judge: Pete's AutoRoll's gear rules from Sharpie's Gear Judge, in place
-- of Pete's AutoRoll Connector: Pawn. It Needs gear Gear Judge rates as an upgrade of at least
-- PetesAutoRollDB.gjPct percent (default 1). Gear Judge's % is of the whole character, not of
-- the slot like Pawn's, so its numbers are smaller and its settings are its own (gj...).
--
-- In a party (not a raid), every member is judged for the item:
--   - members running Gear Judge judge it themselves: the item goes to the party with Gear
--     Judge's own request (SharpiesGearJudgeAPI.RequestScores) and their answer is their own
--     Gear Judge's number;
--   - the rest are judged here from their last inspect (Inspect.lua), with Gear Judge's own
--     parts run for their class, level, talents and gear (Simulate.lua): close to what their
--     Gear Judge would say, not exactly it.
-- You roll for the role you play: with a group role set, you are judged as the party is, on
-- your role's Gear Judge profile (a dungeon one inside a dungeon, a solo one outside; a damage
-- role leaves it to your talents), for Need as well; with none set, by Gear Judge's own number
-- on the profile it judges you by. Party members' roles pick theirs the same way.
-- Comparisons are like with like: an answer from someone's own Gear Judge against yours from
-- yours, a simulated one against you simulated the same way. They give:
--   - "Greed when someone in the party gains much more" (PetesAutoRollDB.gjYield): Greed
--     instead of Need when a member's upgrade beats yours by gjYieldPct points (default 2);
--   - the party report in your chat and the party chat announce, the same settings
--     (partyReport, partyAnnounce) as Pete's AutoRoll Connector: Pawn's; announce from gjAnnouncePct.
-- "/par gjcheck" judges you the simulated way for the gear in your bags, beside Gear Judge's
-- own numbers, to see how close the simulation comes.
--
-- Pete's AutoRoll loads it on demand when it is the chosen connector, once PetesAutoRollDB is in
-- (before PLAYER_LOGIN: Simulate.lua keeps Gear Judge's class modules before it drops them).
local _, ns = ...
local API = PetesAutoRoll
local SGJ = SharpiesGearJudgeAPI
local Sim, Inspect = ns.Sim, ns.Inspect
local WAIT = 3 -- seconds to wait for the party's answers (they come within about 2)
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_NON_EQUIP = true, INVTYPE_BAG = true,
	INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_TABARD = true, INVTYPE_BODY = true }
local REASON = { NOT_USABLE = "can't use", NOT_EQUIPPABLE = "not gear", NOT_CACHED = "items not loaded",
	NOT_READY = "Gear Judge still loading", ERROR = "Gear Judge error", NO_PROFILE = "no Gear Judge profile",
	SHIELD_TANK = "shield tank" }
local PREFIX = "|cff33ccffPete's AutoRoll|r"
local SIMULATED = " |cff888888(simulated)|r"

---------------------------------------------------------------------------------------------
-- Asking
---------------------------------------------------------------------------------------------

local ROLES = { TANK = true, HEALER = true, DAMAGER = true }

-- The role you're playing in the group, when one is set.
local function MyRole()
	local role = IsInGroup() and UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
	return ROLES[role or ""] and role or nil
end

-- You, judged the simulated way, as the party is: your data is kept until Gear Judge's scores
-- change (your gear, talents, level); your role is read each time.
local me
if SGJ.RegisterCallback then SGJ.RegisterCallback("SCORES_CHANGED", function() me = nil end) end
local function MeSimulated(link)
	me = me or Sim.Me()
	me.role = MyRole()
	local r, why = Sim.Score(me, link)
	if r then return r.upgradePct or ((r.upgrade or 0) > 0 and math.huge or 0), nil, r end
	return nil, why
end

-- Your upgrade from link, in percent of your whole character (math.huge when Gear Judge gives
-- points but no percent: a character scoring 0), as you're judged for a roll: with a group
-- role set, as the role you're playing (you roll for the role you play): simulated on that
-- role's Gear Judge profile, a dungeon one inside a dungeon, a solo one outside, the way the
-- party is judged; with none set, Gear Judge's own number on the profile it judges you by.
-- Returns pct, why (nil, reason when it can't say), the result (specName), byRole.
local function MyUpgrade(link)
	if not SGJ.IsReady() then return nil, "NOT_READY" end
	if MyRole() then
		local pct, why, r = MeSimulated(link)
		-- (the simulation not working at all: Gear Judge's own number after all)
		if pct or (why ~= "NOT_READY" and why ~= "ERROR" and why ~= "NO_PROFILE") then return pct, why, r, true end
	end
	local r, why = SGJ.ScoreItem(link)
	if not r then return nil, why end
	if r.upgradePct then return r.upgradePct, nil, r end
	return (r.upgrade or 0) > 0 and math.huge or 0, nil, r
end

local function Pct(pct) return pct == math.huge and "empty character" or format("%+.1f%%", pct) end

local function PartyOnly() return IsInGroup() and not IsInRaid() end

-- The channel the party's addon messages go on: an instance group's own, else the party's.
local function Channel()
	if LE_PARTY_CATEGORY_HOME and LE_PARTY_CATEGORY_INSTANCE and not IsInGroup(LE_PARTY_CATEGORY_HOME)
		and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	end
	return "PARTY"
end

-- One request per item, shared by the gear rule and the report: { at, answers = { [who] =
-- result }, n }. Asked again after 30 s (a later drop of the same item).
local asks = {}
local function Ask(link)
	local a = asks[link]
	if a and GetTime() - a.at < 30 then return a end
	a = { at = GetTime(), answers = {}, n = 0 }
	asks[link] = a
	local me = UnitName("player")
	-- Gear Judge calls back once straight away with your own answer: that one is left out
	-- here (MyUpgrade asks for it). Every other call is a party member's answer.
	if SGJ.RequestScores then
		SGJ.RequestScores(link, Channel(), nil, function(who, result)
			if who == me or type(result) ~= "table" then return end
			if not a.answers[who] then a.n = a.n + 1 end
			a.answers[who] = result
		end)
	end
	return a
end

-- Everyone has answered, or the wait is over (members without Gear Judge never answer).
local function Done(a)
	return a.n >= GetNumSubgroupMembers() or GetTime() - a.at >= WAIT
end

local function ResultText(pct, why)
	if pct then return pct > 0 and format("|cff00ff00%s|r", Pct(pct)) or "no upgrade" end
	return "|cff888888" .. (REASON[why] or why or "?") .. "|r"
end

-- Every party member as a row { who, pct, mine, simulated, text }: pct their upgrade, mine
-- yours judged the same way (yours from Gear Judge against their Gear Judge's answer, yours
-- simulated against their simulated one). missing: an item or someone's gear is still loading.
-- byRole: mine is already simulated (as your role), so it stands against both.
local function Party(link, a, mineReal, byRole)
	local rows, matched, missing = {}, {}, false
	local mineSim, mineSimWhy, mineSimResult
	if byRole then mineSim = mineReal end
	for i = 1, GetNumSubgroupMembers() do
		local unit = "party" .. i
		local name = GetUnitName(unit, true) or UnitName(unit) or ("party" .. i)
		local r = a and a.answers[name]
		if r then
			matched[name] = true
			local pct = r.status == "OK" and r.upgradePct or nil
			rows[#rows + 1] = { who = name, pct = pct, mine = mineReal,
				text = name .. ": " .. ResultText(pct, r.status ~= "OK" and r.status or nil) }
		else
			local data = Inspect.Data(unit)
			if not data then
				rows[#rows + 1] = { who = name, text = name .. ": |cff888888not inspected yet|r" }
			else
				local s, why = Sim.Score(data, link)
				if why == "NOT_CACHED" then missing = true end
				if mineSim == nil and mineSimWhy == nil then
					mineSim, mineSimWhy, mineSimResult = MeSimulated(link)
					if mineSimWhy == "NOT_CACHED" then missing = true end
				end
				local pct = s and (s.upgradePct or ((s.upgrade or 0) > 0 and math.huge or 0)) or nil
				if s and s.shieldTank then why = "SHIELD_TANK" end
				local label = s and s.specName and format("%s (%s)", name, s.specName) or name
				rows[#rows + 1] = { who = name, pct = pct, mine = mineSim or mineReal, simulated = true,
					text = label .. ": " .. ResultText(pct, why) .. SIMULATED }
			end
		end
	end
	-- answers whose sender's name matched no party unit (realm names can differ in form)
	for who, r in pairs(a and a.answers or {}) do
		if not matched[who] then
			local pct = r.status == "OK" and r.upgradePct or nil
			rows[#rows + 1] = { who = who, pct = pct, mine = mineReal, text = who .. ": " .. ResultText(pct, r.status ~= "OK" and r.status or nil) }
		end
	end
	return rows, missing, mineSim, mineSimResult
end

local function ByPct(x, y) return (x.pct or -math.huge) > (y.pct or -math.huge) end

---------------------------------------------------------------------------------------------
-- The gear rule
---------------------------------------------------------------------------------------------

-- What the rule weighed, for Pete's AutoRoll's roll log ("/par log")
local function Note(text) if API.RollNote then API.RollNote(text) end end

local function Rule(link, lastTry)
	local mine, why, r, byRole = MyUpgrade(link)
	if not mine then
		if why == "NOT_CACHED" or why == "NOT_READY" then
			if not lastTry then return "wait" end
		end
		Note("Gear Judge: " .. (REASON[why] or why or "?"))
		return -- can't use it, not gear: Pete's AutoRoll Greeds as usual
	end
	local as = r and r.specName and format(" as %s%s", r.specName, byRole and ", your role" or "") or ""
	Note(format("you: %s%s (Need from %s%%)", Pct(mine), as, PetesAutoRollDB.gjPct))
	if mine < PetesAutoRollDB.gjPct then return end
	if PetesAutoRollDB.gjYield and PartyOnly() and mine ~= math.huge then
		local a = Ask(link)
		if not Done(a) and not lastTry then return "wait" end
		local rows, missing = Party(link, a, mine, byRole)
		if missing and not lastTry then return "wait" end
		for _, row in ipairs(rows) do
			Note(row.text .. ((row.simulated and row.mine and not byRole) and format(", you simulated: %s", Pct(row.mine)) or ""))
		end
		-- the biggest lead over you, each compared like with like
		local top, lead
		for _, row in ipairs(rows) do
			if row.pct and row.mine and row.mine ~= math.huge then
				local gap = row.pct == math.huge and math.huge or row.pct - row.mine
				if not lead or gap > lead then top, lead = row, gap end
			end
		end
		if top and lead >= PetesAutoRollDB.gjYieldPct then
			return "greed", format("%s: %s, you: %s%s", top.who, Pct(top.pct), Pct(top.mine), (top.simulated or byRole) and " (simulated)" or "")
		end
	end
	return "need", "Gear Judge " .. Pct(mine) .. (byRole and r and r.specName and (" as " .. r.specName) or "")
end

---------------------------------------------------------------------------------------------
-- The party report and announce
---------------------------------------------------------------------------------------------

local function Announce(msg, wait)
	if not PartyOnly() then return end
	-- Chat can be locked right after a boss (combat, encounter): wait for it, up to 30 s.
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
		if wait < 30 then C_Timer.After(1, function() Announce(msg, wait + 1) end) end
		return
	end
	C_ChatInfo.SendChatMessage(msg, "PARTY")
end

local function Report(link, a, tries)
	local mine, why, r, byRole = MyUpgrade(link)
	local rows, missing, mineSim, mineSimResult = Party(link, a, mine, byRole)
	if (not Done(a) or missing or why == "NOT_CACHED" or why == "NOT_READY") and tries < 20 then
		C_Timer.After(0.5, function() Report(link, a, tries + 1) end)
		return
	end
	local you = "You"
	if r and r.specName then you = format("You (%s%s)", r.specName, byRole and ", your role" or "") end
	local anySimulated = false
	for _, row in ipairs(rows) do anySimulated = anySimulated or row.simulated end
	local extra = ""
	if byRole then
		extra = SIMULATED
	elseif anySimulated and mineSim then
		extra = format(" |cff888888(simulated: %s%s)|r", Pct(mineSim),
			mineSimResult and mineSimResult.specName and (", " .. mineSimResult.specName) or "")
	end
	tinsert(rows, { who = UnitName("player"), pct = mine, text = you .. ": " .. ResultText(mine, why) .. extra })
	sort(rows, ByPct)
	if PetesAutoRollDB.partyReport then
		print(PREFIX .. " " .. link .. " (Gear Judge, % of the whole character):")
		for _, row in ipairs(rows) do print("   " .. row.text) end
	end
	local top = rows[1]
	if PetesAutoRollDB.partyAnnounce and top and top.pct and top.pct > 0
		and top.pct >= (PetesAutoRollDB.gjAnnouncePct or 1) then
		-- Party chat takes no color codes, only the item link. Everyone tied at the top is named.
		local names = {}
		for _, row in ipairs(rows) do
			if row.pct == top.pct then names[#names + 1] = row.who end
		end
		Announce(format("Pete's AutoRoll: %s - biggest upgrade: %s (%s, Gear Judge)", link, table.concat(names, ", "),
			Pct(top.pct)), 0)
	end
end

local function OnRoll(rollID)
	if not ((PetesAutoRollDB.partyReport or PetesAutoRollDB.partyAnnounce) and PartyOnly()) then return end
	local link = GetLootRollItemLink(rollID)
	if not link then return end
	local equipLoc = select(4, C_Item.GetItemInfoInstant(link))
	if not equipLoc or NOT_GEAR[equipLoc] then return end
	Report(link, Ask(link), 0)
end

---------------------------------------------------------------------------------------------
-- The check: you, simulated, against Gear Judge
---------------------------------------------------------------------------------------------

-- Every piece of gear in your bags, judged both ways on the profile Gear Judge judges you by
-- (whatever your group role); the items load first, so it may take two tries.
local function Check()
	local data = Sim.Me()
	data.role, data.spec = nil, (SGJ.GetSpec())
	local count, diffs, waiting, worst = 0, 0, 0, nil
	print(PREFIX .. ": the simulation against Gear Judge, for you and the gear in your bags:")
	for bag = 0, NUM_BAG_SLOTS or 4 do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local link = C_Container.GetContainerItemLink(bag, slot)
			local equipLoc = link and select(4, C_Item.GetItemInfoInstant(link))
			if equipLoc and not NOT_GEAR[equipLoc] then
				local real, whyReal = SGJ.ScoreItem(link)
				local sim, whySim = Sim.Score(data, link)
				if whyReal == "NOT_CACHED" or whySim == "NOT_CACHED" then
					waiting = waiting + 1
				elseif real and real.upgradePct and sim and sim.upgradePct then
					local d = sim.upgradePct - real.upgradePct
					count, diffs = count + 1, diffs + math.abs(d)
					if not worst or math.abs(d) > math.abs(worst) then worst = d end
					print(format("   %s: Gear Judge %s, simulated %s%s", link, Pct(real.upgradePct), Pct(sim.upgradePct),
						(sim.specName ~= real.specName) and format(" |cffff8800(profile %s, not %s)|r", tostring(sim.specName), tostring(real.specName)) or ""))
				end
			end
		end
	end
	if count > 0 then
		print(format("   %d items: off by %.2f points on average, %.2f at most.", count, diffs / count, math.abs(worst)))
	else
		print("   No gear in your bags both could judge.")
	end
	if waiting > 0 then print(format("   %d items still loading: run it again in a moment.", waiting)) end
end

---------------------------------------------------------------------------------------------
-- Settings, commands, status
---------------------------------------------------------------------------------------------

local function Number(key)
	return function(value)
		if not tonumber(value) then return false end
		PetesAutoRollDB[key] = tonumber(value)
	end
end

local function OnOff(key)
	return function(value)
		if value ~= "on" and value ~= "off" then return false end
		PetesAutoRollDB[key] = value == "on"
	end
end

local function OnOffText(on) return on and "|cff00ff00on|r" or "|cffff0000off|r" end

local function Start()
	local db = PetesAutoRollDB
	db.gjPct = db.gjPct or 1
	db.gjYieldPct = db.gjYieldPct or 2
	db.gjAnnouncePct = db.gjAnnouncePct or 1
	if db.partyReport == nil then db.partyReport = true end

	API.RegisterGearRule(Rule)

	local O = API.Options
	O.AddHeader("Sharpie's Gear Judge (its % is of your whole character)")
	O.AddStepper("gjPct", 1, "Need on upgrades of at least %s%%")
	O.AddHeader("Party (not raids)")
	O.AddCheck("gjYield", "Greed when someone in the party gains much more",
		"Even when an item is a big enough upgrade for you to Need, Greed instead when a party member gains a lot more from it, so they can Need it. Members running Sharpie's Gear Judge judge it themselves; the rest are judged from their gear and talents (inspected in the background), close to what their Gear Judge would say.")
	O.AddStepper("gjYieldPct", 2, "Much more = %s percentage points more than you")
	O.AddCheck("partyReport", "Party report in my chat",
		"When a roll starts in a party, print everyone's upgrade % for the item to your own chat window: from their own Sharpie's Gear Judge, or simulated from their gear and talents.")
	O.AddCheck("partyAnnounce", "Announce the biggest upgrade in party chat",
		"When a roll starts in a party, post one line to party chat naming who gains the most from the item. Nothing is posted when no one upgrades.")
	O.AddStepper("gjAnnouncePct", 1, "Announce only upgrades of at least %s%%")

	API.RegisterCommand("pct", Number("gjPct"), "pct <number>")
	API.RegisterCommand("yield", OnOff("gjYield"), "yield on | yield off")
	API.RegisterCommand("yieldpct", Number("gjYieldPct"), "yieldpct <number>")
	API.RegisterCommand("party", OnOff("partyReport"), "party on | party off")
	API.RegisterCommand("announce", OnOff("partyAnnounce"), "announce on | announce off")
	API.RegisterCommand("announcepct", Number("gjAnnouncePct"), "announcepct <number>")
	API.RegisterCommand("gjcheck", function() Check() end, "gjcheck")
	API.RegisterStatus(function()
		local _, specName = SGJ.GetSpec()
		return format("Need on Gear Judge upgrades of %s%% or more%s. Greed when a party member gains %s points more: %s."
			.. " Party report %s. Party chat announce %s (from %s%%).",
			db.gjPct, specName and (" (judged as " .. specName .. ")") or "", db.gjYieldPct, OnOffText(db.gjYield),
			OnOffText(db.partyReport), OnOffText(db.partyAnnounce), db.gjAnnouncePct)
	end)

	local frame = CreateFrame("Frame")
	frame:RegisterEvent("START_LOOT_ROLL")
	frame:SetScript("OnEvent", function(_, _, rollID) OnRoll(rollID) end)
end

Start()
