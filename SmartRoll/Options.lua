-- SmartRoll settings page (Esc > Options > AddOns > SmartRoll, or /smartroll).
-- Every control writes SmartRollDB directly; the page re-reads it each time it opens.
-- Other SmartRoll addons add their rows with SmartRoll.Options; rows stack top to bottom
-- in the order they are added, and the known-recipes line goes last.
local _, ns = ...
local API = SmartRoll
local PCT_STEPS = { 1, 2, 3, 5, 7, 10, 15, 20, 25, 30, 40, 50 }
local O = {}
API.Options = O

local panel = CreateFrame("Frame", "SmartRollOptions")
panel.name = "SmartRoll"
panel:Hide()

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("SmartRoll")
local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
sub:SetText("Automatic Need / Greed / Pass. Gear upgrades and party reports come from SmartRoll_Pawn.")

local y = -60 -- where the next row goes
local refreshers = {} -- re-read SmartRollDB when the page opens

-- A section title, with a little room above it.
function O.AddHeader(text)
	y = y - 10
	local head = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	head:SetPoint("TOPLEFT", 16, y)
	head:SetText(text)
	y = y - 20
end

-- A checkbox for the true/false setting SmartRollDB[key].
function O.AddCheck(key, label, tip)
	local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	cb:SetPoint("TOPLEFT", 16, y)
	local text = cb.Text or cb.text or cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	text:ClearAllPoints()
	text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
	text:SetFontObject("GameFontHighlight")
	text:SetText(label)
	cb:SetScript("OnClick", function(self) SmartRollDB[key] = self:GetChecked() and true or false end)
	cb:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(label, 1, 1, 1)
		GameTooltip:AddLine(tip, nil, nil, nil, true)
		GameTooltip:Show()
	end)
	cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
	tinsert(refreshers, function() cb:SetChecked(SmartRollDB[key] and true or false) end)
	y = y - 30
end

-- [-] [+] label: a percentage setting SmartRollDB[key], stepped through PCT_STEPS.
-- label is a format string with one %s for the number.
function O.AddStepper(key, default, label)
	local text = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	local function Step(d)
		local i = #PCT_STEPS
		for n, s in ipairs(PCT_STEPS) do if s >= (SmartRollDB[key] or default) then i = n break end end
		SmartRollDB[key] = PCT_STEPS[math.min(math.max(i + d, 1), #PCT_STEPS)]
		text:SetText(format(label, SmartRollDB[key]))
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
	tinsert(refreshers, function() text:SetText(format(label, SmartRollDB[key] or default)) end)
	y = y - 30
end

O.AddCheck("enabled", "Roll automatically",
	"Need on unknown recipes for your professions, enchanting mats if you enchant, and gear upgrades in your armor type (with SmartRoll_Pawn). Greed on everything else. Pass when your bags are full.")

local recipes = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
recipes:SetJustifyH("LEFT")

panel:SetScript("OnShow", function()
	for _, refresh in ipairs(refreshers) do refresh() end
	recipes:SetPoint("TOPLEFT", 16, y - 10) -- below every row added so far
	local known = SmartRollDB.known and SmartRollDB.known[UnitName("player") .. "-" .. GetRealmName()] or {}
	local n = 0
	for _ in pairs(known) do n = n + 1 end
	recipes:SetText(format("%d known recipes remembered for this character.%s", n,
		n == 0 and "\nOpen each of your profession windows once so SmartRoll knows what you already have." or ""))
end)

local category = Settings.RegisterCanvasLayoutCategory(panel, "SmartRoll")
Settings.RegisterAddOnCategory(category)
function ns.OpenOptions() Settings.OpenToCategory(category:GetID()) end
