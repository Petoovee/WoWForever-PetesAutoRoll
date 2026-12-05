-- Pete's AutoRoll settings page (Esc > Options > AddOns > Pete's AutoRoll, or /par).
-- Every control writes PetesAutoRollDB directly; the page re-reads it each time it opens.
-- Other Pete's AutoRoll addons add their rows with PetesAutoRoll.Options; rows stack top to bottom
-- in the order they are added, and the known-recipes line goes last.
local _, ns = ...
local API = PetesAutoRoll
local PCT_STEPS = { 1, 2, 3, 5, 7, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100 }
local O = {}
API.Options = O

local panel = CreateFrame("Frame", "PetesAutoRollOptions")
panel.name = "Pete's AutoRoll"
panel:Hide()

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Pete's AutoRoll")
local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetText("Automatic Need / Greed / Pass. Gear upgrades and party reports come from Pete's AutoRoll Connector: Pawn or Pete's AutoRoll Connector: Gear Judge.")

local y = -60 -- where the next row goes
local refreshers = {} -- re-read PetesAutoRollDB when the page opens

-- A section title, with a little room above it.
function O.AddHeader(text)
	y = y - 10
	local head = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	head:SetPoint("TOPLEFT", 16, y)
	head:SetText(text)
	y = y - 20
end

-- A checkbox for the true/false setting PetesAutoRollDB[key].
function O.AddCheck(key, label, tip)
	local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	cb:SetPoint("TOPLEFT", 16, y)
	local text = cb.Text or cb.text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:ClearAllPoints()
	text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	text:SetFontObject("GameFontHighlight")
	text:SetText(label)
	cb:SetScript("OnClick", function(self) PetesAutoRollDB[key] = self:GetChecked() and true or false end)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label, 1, 1, 1)
		GameTooltip:AddLine(tip, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	tinsert(refreshers, function() cb:SetChecked(PetesAutoRollDB[key] and true or false) end)
	y = y - 30
end

-- [-] [+] label: a percentage setting PetesAutoRollDB[key], stepped through PCT_STEPS.
-- label is a format string with one %s for the number.
function O.AddStepper(key, default, label)
	local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local function Step(d)
		local i = #PCT_STEPS
		for n, s in ipairs(PCT_STEPS) do if s >= (PetesAutoRollDB[key] or default) then i = n break end end
		PetesAutoRollDB[key] = PCT_STEPS[math.min(math.max(i + d, 1), #PCT_STEPS)]
		text:SetText(format(label, PetesAutoRollDB[key]))
	end
	local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	minus:SetSize(24, 24)
	minus:SetPoint("TOPLEFT", 42, y)
	minus:SetText("-")
	minus:SetScript("OnClick", function() Step(-1) end)
	local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	plus:SetSize(24, 24)
	plus:SetPoint("LEFT", minus, "RIGHT", 2, 0)
	plus:SetText("+")
	plus:SetScript("OnClick", function() Step(1) end)
	text:SetPoint("LEFT", plus, "RIGHT", 8, 0)
	tinsert(refreshers, function() text:SetText(format(label, PetesAutoRollDB[key] or default)) end)
	y = y - 30
end

O.AddCheck("enabled", "Roll automatically",
	"Need on unknown recipes for your professions, enchanting mats if you enchant, and gear upgrades (with Pete's AutoRoll Connector: Pawn or Pete's AutoRoll Connector: Gear Judge). Greed on everything else. Pass when your bags are full.")

-- Which connector judges gear: one tick per connector installed. A switch takes a reload.
O.AddHeader("Gear judged by")
do
	local ticks = {}
	local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	local reload = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	local function Refresh()
		-- The saved choice while it is installed, else the one loaded.
		local want = ns.connector and ns.connector.addon
		for _, cb in ipairs(ticks) do
			if cb.addon == PetesAutoRollDB.connector then want = cb.addon end
		end
		for _, cb in ipairs(ticks) do cb:SetChecked(cb.addon == want) end
		local switching = want ~= nil and want ~= (ns.connector and ns.connector.addon)
		note:SetText(switching and "Reload to switch." or ns.ConnectorStatus())
		reload:SetShown(switching)
	end
	for _, c in ipairs(ns.Connectors()) do
		local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		cb:SetSize(26, 26)
		cb:SetPoint("TOPLEFT", 16, y)
		cb.addon = c.addon
		local text = cb.Text or cb.text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:ClearAllPoints()
		text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
		text:SetFontObject("GameFontHighlight")
		text:SetText(format("%s  |cff888888%s%s|r", c.label, c.addon, c.loadable and "" or ", can't load"))
		cb:SetScript("OnClick", function()
			PetesAutoRollDB.connector = c.addon
			Refresh()
		end)
		tinsert(ticks, cb)
		y = y - 26
	end
	note:SetPoint("TOPLEFT", 20, y - 4)
	note:SetJustifyH("LEFT")
	reload:SetSize(80, 22)
	reload:SetPoint("LEFT", note, "RIGHT", 10, 0)
	reload:SetText("Reload")
	reload:SetScript("OnClick", function() ReloadUI() end)
	reload:Hide()
	tinsert(refreshers, Refresh)
	y = y - 30
end

local recipes = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
recipes:SetJustifyH("LEFT")

panel:SetScript("OnShow", function()
	for _, refresh in ipairs(refreshers) do refresh() end
	recipes:SetPoint("TOPLEFT", 16, y - 10) -- below every row added so far
	local known = PetesAutoRollDB.known and PetesAutoRollDB.known[UnitName("player") .. "-" .. GetRealmName()] or {}
	local n = 0
	for _ in pairs(known) do n = n + 1 end
	recipes:SetText(format("%d known recipes remembered for this character.%s", n,
		n == 0 and "\nOpen each of your profession windows once so Pete's AutoRoll knows what you already have." or ""))
end)

local category = Settings.RegisterCanvasLayoutCategory(panel, "Pete's AutoRoll")
Settings.RegisterAddOnCategory(category)
function ns.OpenOptions() Settings.OpenToCategory(category:GetID()) end
