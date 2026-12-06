-- Offline check of Pete's AutoRoll's connector loading and its settings-page section.
-- arg[1]: the PetesAutoRoll folder.
local fails = 0
local function Check(c, what) io.write((c and "ok   " or "FAIL ") .. what .. "\n"); if not c then fails = fails + 1 end end
local printed = {}
tremove = table.remove
format, tinsert, sort, strsplit, strlower, strtrim, strmatch = string.format, table.insert, table.sort, nil, string.lower, function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end, string.match
function print(s) printed[#printed + 1] = s end
function UnitName() return "Me" end
function strsplit(sep, s) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = p end return unpack(out) end
function GetRealmName() return "Realm" end
-- a frame that takes any method
local frames = {}
local function Frame()
	local f = { ev = {}, scripts = {}, shown = true }
	return setmetatable(f, { __index = function(t, k)
		if k == "Text" or k == "text" or k == "addon" then return nil end
		if k == "RegisterEvent" then return function(self, e) self.ev[e] = true end end
		if k == "SetScript" then return function(self, n, fn) self.scripts[n] = fn end end
		if k == "SetText" then return function(self, x) self.text = x end end
		if k == "SetChecked" then return function(self, x) self.checked = x end end
		if k == "SetShown" then return function(self, x) self.shown = x end end
		if k == "Hide" then return function(self) self.shown = false end end
		if k == "CreateFontString" then return function() local fs = Frame() frames[#frames + 1] = fs return fs end end
		return function() end
	end })
end
function CreateFrame() local f = Frame() frames[#frames + 1] = f return f end
Settings = { RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end, RegisterAddOnCategory = function() end }
SlashCmdList = {}
local function Fire(e, ...) for _, f in ipairs(frames) do if f.ev[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, ...) end end end

local function Setup(addons, saved)
	frames, printed = {}, {}
	local loaded = {}
	C_AddOns = {
		GetNumAddOns = function() return #addons end,
		GetAddOnInfo = function(i) local a = addons[i] return a.name, a.name, "", a.loadable end,
		GetAddOnMetadata = function(name, field) for _, a in ipairs(addons) do if a.name == name then return a[field] end end end,
		LoadAddOn = function(name)
			for _, a in ipairs(addons) do
				if a.name == name then
					if not a.loadable then return false, "DEP_MISSING" end
					loaded[#loaded + 1] = name
					return true
				end
			end
			return false, "MISSING"
		end,
	}
	_G.ADDON_DEP_MISSING = "Dependency missing"
	PetesAutoRollDB = saved
	local ns = {}
	for _, file in ipairs({ "PetesAutoRoll.lua", "Options.lua" }) do assert(loadfile(arg[1] .. "/" .. file))("PetesAutoRoll", ns) end
	Fire("ADDON_LOADED", "PetesAutoRoll")
	return ns, loaded
end
local F = "X-PetesAutoRoll-Connector"
local PAWN = { name = "PetesAutoRoll_Pawn", [F] = "Pawn", loadable = true }
local GJ = { name = "PetesAutoRoll_GearJudge", [F] = "Gear Judge", loadable = true }
local CORE = { name = "PetesAutoRoll", loadable = true }

local ns, loaded = Setup({ CORE, PAWN, GJ }, nil)
Check(#loaded == 1 and loaded[1] == "PetesAutoRoll_GearJudge", "none chosen, both loadable: the first by label, only it")
Check(ns.ConnectorStatus() == "Gear judged by Gear Judge.", ns.ConnectorStatus())

local gjMissing = { name = GJ.name, [F] = GJ[F], loadable = false }
ns, loaded = Setup({ CORE, PAWN, gjMissing }, nil)
Check(#loaded == 1 and loaded[1] == "PetesAutoRoll_Pawn" and #printed == 0, "none chosen, Gear Judge missing: Pawn's, no error")

ns, loaded = Setup({ CORE, PAWN, GJ }, { connector = "PetesAutoRoll_Pawn" })
Check(#loaded == 1 and loaded[1] == "PetesAutoRoll_Pawn", "the chosen one is loaded")

ns, loaded = Setup({ CORE, PAWN, gjMissing }, { connector = "PetesAutoRoll_GearJudge" })
Check(#loaded == 0 and printed[1] and printed[1]:find("couldn't be loaded %(Dependency missing%)"), "chosen but can't load: said once: " .. tostring(printed[1]))
Check(ns.ConnectorStatus():find("couldn't be loaded") ~= nil, ns.ConnectorStatus())

ns, loaded = Setup({ CORE }, nil)
Check(#loaded == 0 and #printed == 0 and ns.ConnectorStatus():find("No gear connector installed"), "none installed: quiet")

ns, loaded = Setup({ CORE, { name = PAWN.name, [F] = "Pawn", loadable = false } }, nil)
Check(#loaded == 0 and #printed == 0 and ns.ConnectorStatus():find("can load"), "none loadable: quiet, nothing loaded")

-- the settings page: ticks, switching
ns, loaded = Setup({ CORE, PAWN, GJ }, nil)
local panel, ticks
for _, f in ipairs(frames) do if f.scripts.OnShow then panel = f end end
ticks = {}
for _, f in ipairs(frames) do if f.addon then ticks[#ticks + 1] = f end end
panel.scripts.OnShow()
Check(#ticks == 2 and ticks[1].checked == true and ticks[2].checked == false, "page: the loaded one ticked")
local note
for _, f in ipairs(frames) do if f.text == "Gear judged by Gear Judge." then note = f end end
Check(note ~= nil, "page: says which one judges")
ticks[2].scripts.OnClick(ticks[2])
Check(PetesAutoRollDB.connector == "PetesAutoRoll_Pawn" and ticks[2].checked and not ticks[1].checked and note.text == "Reload to switch.", "page: a switch saved, reload asked")
ticks[1].scripts.OnClick(ticks[1])
Check(note.text == "Gear judged by Gear Judge.", "page: back to the loaded one: no reload")
PetesAutoRollDB.connector = "PetesAutoRoll_Gone"
panel.scripts.OnShow()
Check(note.text == "Gear judged by Gear Judge." and ticks[1].checked, "page: a saved one since uninstalled counts as the loaded one")
-- the status line
printed = {}
SlashCmdList.PETESAUTOROLL("status")
Check(table.concat(printed, "\n"):find("Gear judged by Gear Judge") ~= nil, "status line names it")
-- the roll log: every roll with its reason and the rule's notes, the last 50
ns, loaded = Setup({ CORE }, nil)
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = fn end }
local function RunTimers() while #timers > 0 do table.remove(timers, 1)() end end
local rolled = {}
function GetLootRollItemInfo() return nil, nil, 1, nil, nil, true, true end
function GetLootRollItemLink(id) return "|cff1eff00|Hitem:" .. id .. "|h[Thing " .. id .. "]|h|r" end
C_Item = { GetItemInfo = function() return "Thing", nil, 2, 1, 1, "", "", 1, "INVTYPE_HEAD", nil, nil, 4, 1 end,
	GetItemInfoInstant = function(link) return tonumber(link:match("item:(%d+)")) end }
function GetProfessions() return end
function RollOnLoot(id, roll) rolled[id] = roll end
NUM_BAG_SLOTS = 0
C_Container = { GetContainerNumFreeSlots = function() return 5, 0 end, GetContainerNumSlots = function() return 0 end }
function time() return 1800000000 end
function date() return "12:00" end
local waited = false
PetesAutoRoll.RegisterGearRule(function(link)
	if not waited then waited = true; PetesAutoRoll.RollNote("from a try that waited"); return "wait" end
	PetesAutoRoll.RollNote("you: |cff00ff00+3.0%|r (Need from 2%)")
	return "need", "Gear Judge +3.0%"
end)
Fire("START_LOOT_ROLL", 7)
RunTimers()
local log = PetesAutoRollDB.log
Check(rolled[7] == 1 and log and #log == 1 and log[1].roll == 1 and log[1].reason == "Gear Judge +3.0%", "a roll goes into the log")
Check(#log[1].notes == 1 and log[1].notes[1] == "you: +3.0% (Need from 2%)", "its notes, colors off, none from the try that waited: " .. tostring(log[1].notes[1]))
Check(log[1].link:find("|Hitem:7|h", 1, true) ~= nil, "the item link kept")
for i = 100, 160 do Fire("START_LOOT_ROLL", i) RunTimers() end
Check(#PetesAutoRollDB.log == 50 and PetesAutoRollDB.log[50].link:find("item:160") and PetesAutoRollDB.log[1].link:find("item:111"), "the last 50 kept")
printed = {}
SlashCmdList.PETESAUTOROLL("log 2")
Check(#printed == 5 and printed[1]:find("the last 2 of 50") and printed[3]:find("      you: %+3.0%%"), "/par log 2: " .. table.concat(printed, " / "))
io.write(fails .. " failed\n")
os.exit(fails == 0 and 0 or 1)
