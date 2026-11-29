-- SmartRoll_Pawn: Need on gear Pawn rates as an upgrade of at least SmartRollDB.pct percent
-- (default 5). SmartRoll asks only about gear in your armor type, and still Greeds when the
-- roll doesn't allow Need. Settings live in SmartRoll's SmartRollDB, next to SmartRoll's own.
local API = SmartRoll

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, _, name)
	if name ~= "SmartRoll_Pawn" then return end
	SmartRollDB = SmartRollDB or {}
	SmartRollDB.pct = SmartRollDB.pct or 5
	if SmartRollDB.partyReport == nil then SmartRollDB.partyReport = true end
	frame:UnregisterEvent("ADDON_LOADED")
end)

API.RegisterGearRule(function(link)
	local item = PawnGetItemData(link)
	if not item then return "wait" end -- not in the game's item cache yet
	local best = nil
	for _, upgrade in ipairs(PawnIsItemAnUpgrade(item) or {}) do
		if not best or upgrade.PercentUpgrade > best then best = upgrade.PercentUpgrade end
	end
	if best and best * 100 >= SmartRollDB.pct then return "need", format("Pawn +%.0f%%", best * 100) end
end)

API.Options.AddStepper("pct", 5, "Need on upgrades of at least %s%%")
API.RegisterCommand("pct", function(value)
	if not tonumber(value) then return false end
	SmartRollDB.pct = tonumber(value)
end, "pct <number>")
API.RegisterStatus(function() return format("Need on Pawn upgrades of %s%% or more.", SmartRollDB.pct) end)
