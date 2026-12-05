-- Pete's AutoRoll Connector: Pawn: Need on gear Pawn rates as an upgrade of at least PetesAutoRollDB.pct percent
-- (default 5), in any armor you can wear: on Forever, Pawn counts cloth upgrades for a druid too.
-- With "Greed when someone in the party gains much more" on (PetesAutoRollDB.yield), it Greeds
-- instead when a party member's upgrade beats yours by PetesAutoRollDB.yieldPct percentage points or
-- more (default 10), or the item fills an empty slot of theirs and not of yours. When it fills an
-- empty slot for both of you, upgrade % can't say, so it goes by how strong the item is next to
-- each of your average equipped pieces (ns.Strength), with the same points gap. Their upgrades
-- come from Party.lua's saved inspects. Settings live in Pete's AutoRoll's PetesAutoRollDB.
local _, ns = ...
local API = PetesAutoRoll

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, name)
	if name ~= "PetesAutoRoll_Pawn" then return end
	PetesAutoRollDB = PetesAutoRollDB or {}
	PetesAutoRollDB.pct = PetesAutoRollDB.pct or 5
	PetesAutoRollDB.yieldPct = PetesAutoRollDB.yieldPct or 10
	if PetesAutoRollDB.partyReport == nil then PetesAutoRollDB.partyReport = true end
	frame:UnregisterEvent("ADDON_LOADED")
end)

-- Your best upgrade from link over your Pawn scales (0.12 = +12%): math.huge for an empty slot,
-- nil for no upgrade; and the scale it's best on. Returns nil, true when the item isn't in the
-- game's cache yet.
function ns.MyUpgrade(link)
	local item = PawnGetItemData(link)
	if not item then return nil, true end
	local best, scale = nil, nil
	for _, upgrade in ipairs(PawnIsItemAnUpgrade(item) or {}) do
		if not best or upgrade.PercentUpgrade > best then best, scale = upgrade.PercentUpgrade, upgrade.ScaleName end
	end
	-- Pawn reports an empty slot as PawnBigUpgradeThreshold (100 = +10000%)
	if best and PawnBigUpgradeThreshold and best >= PawnBigUpgradeThreshold then return math.huge, nil, scale end
	return best, nil, scale
end

local function Pct(pct) return pct == math.huge and "empty slot" or format("+%.0f%%", pct * 100) end

API.RegisterGearRule(function(link, lastTry)
	local mine, loading, myScale = ns.MyUpgrade(link)
	if loading then return "wait" end
	if not mine or mine * 100 < PetesAutoRollDB.pct then return end
	if PetesAutoRollDB.yield and IsInGroup() and not IsInRaid() then
		local rows, missing = ns.RateParty(link)
		local gap = PetesAutoRollDB.yieldPct / 100
		if mine ~= math.huge then
			-- Theirs is a much bigger upgrade, or an empty slot
			if missing and not lastTry then return "wait" end
			local top = nil
			for _, row in ipairs(rows or {}) do
				if not top or row.pct > top.pct then top = row end
			end
			if top and (top.pct == math.huge or top.pct - mine >= gap) then
				return "greed", format("%s: %s, you: %s", top.who, Pct(top.pct), Pct(mine))
			end
		else
			-- Empty for you and for them: whoever it's much stronger for, next to the gear they wear
			local strength, myMissing = ns.Strength(link, myScale, ns.EquippedLinks("player"))
			if (missing or myMissing) and not lastTry then return "wait" end
			local top = nil
			for _, row in ipairs(rows or {}) do
				if row.pct == math.huge and row.strength and (not top or row.strength > top.strength) then top = row end
			end
			if top and strength and top.strength - strength >= gap then
				return "greed", format("both empty slots, %s: %.1fx their average piece, you: %.1fx", top.who, top.strength, strength)
			end
		end
	end
	return "need", "Pawn " .. Pct(mine)
end)

-- Settings page rows (Party.lua adds the report rows under this header) and slash commands
API.Options.AddStepper("pct", 5, "Need on upgrades of at least %s%%")
API.Options.AddHeader("Party (not raids)")
API.Options.AddCheck("yield", "Greed when someone in the party gains much more",
	"Even when an item is a big enough upgrade for you to Need, Greed instead when a party member gains a lot more from it, so they can Need it. Example: cloth with Intellect and Spirit is +8% for your druid but +30% for a mage still in greens. If it fills an empty slot for both of you, it goes by how strong the item is next to each of your average pieces.")
API.Options.AddStepper("yieldPct", 10, "Much more = %s percentage points more than you (or their empty slot)")
API.RegisterCommand("pct", function(value)
	if not tonumber(value) then return false end
	PetesAutoRollDB.pct = tonumber(value)
end, "pct <number>")
API.RegisterCommand("yield", function(value)
	if value ~= "on" and value ~= "off" then return false end
	PetesAutoRollDB.yield = value == "on"
end, "yield on | yield off")
API.RegisterCommand("yieldpct", function(value)
	if not tonumber(value) then return false end
	PetesAutoRollDB.yieldPct = tonumber(value)
end, "yieldpct <number>")
API.RegisterStatus(function()
	return format("Need on Pawn upgrades of %s%% or more. Greed when a party member gains %s points more: %s.",
		PetesAutoRollDB.pct, PetesAutoRollDB.yieldPct, PetesAutoRollDB.yield and "|cff00ff00on|r" or "|cffff0000off|r")
end)
