-- Loads Sharpie's Gear Judge's real Forever files (its SharpiesGearJudge_Forever.toc) into a stand-in game,
-- for tools/gearjudge/cross.lua. arg[1] = Gear Judge's folder. Not a game: just enough for its scoring.
SGJ_DIR = arg[1]
local Magic
local function MagicCall() return Magic end
Magic = setmetatable({}, {
	__index = function() return Magic end, __call = MagicCall,
	__add = function() return 0 end, __sub = function() return 0 end, __mul = function() return 0 end,
	__div = function() return 0 end, __unm = function() return 0 end, __concat = function(a, b) return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "") end,
	__tostring = function() return "Magic" end, __len = function() return 0 end,
})
MAGIC = Magic
setmetatable(_G, { __index = function(_, k) return Magic end })

-- the stand-in player
PLAYER = { name = "Me", class = "MAGE", className = "Mage", classID = 8, race = "Human", raceName = "Human", level = 40, links = {} }
ITEMS = {} -- id -> { name, equipLoc, classID, subClassID, stats, quality, ilvl, reqLevel }
local function IDOf(link) return tonumber(tostring(link):match("item:(%-?%d+)")) end
ITEM_ID_OF = IDOf

function GetTime() return 100 end
function time() return 1800000000 end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function tContains(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
strmatch, strfind, strsub, strlower, strupper, strtrim = string.match, string.find, string.sub, string.lower, string.upper, function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
format, tinsert, tremove, sort = string.format, table.insert, table.remove, table.sort
function strsplit(sep, s, n) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = p end return unpack(out) end
function issecretvalue() return false end
function hooksecurefunc(a, b, c)
	local t, name, fn = _G, a, b
	if type(a) == "table" then t, name, fn = a, b, c end
	local orig = t[name]
	t[name] = function(...) local r = { orig(...) } fn(...) return unpack(r) end
end
function UnitLevel(u) if u == "player" then return PLAYER.level end return 1 end
function UnitClass(u) if u == "player" then return PLAYER.className, PLAYER.class, PLAYER.classID end return "Warrior", "WARRIOR", 1 end
function UnitRace(u) return PLAYER.raceName, PLAYER.race end
function UnitName(u) return PLAYER.name end
function UnitGUID(u) return "Player-1-1" end
function UnitFactionGroup() return "Alliance" end
function UnitStat(u, i) return 0, 50, 0, 0 end
function UnitAttackPower() return 100, 0, 0 end
function UnitRangedAttackPower() return 0, 0, 0 end
function UnitArmor() return 0, 300 end
function UnitPowerMax() return 1000 end
function UnitDefense() return 200, 0 end
function GetSpellBonusDamage() return 0 end
function GetSpellBonusHealing() return 0 end
function GetHitModifier() return 0 end
function GetSpellHitModifier() return 0 end
function GetCritChance() return 5 end
function GetSpellCritChance() return 5 end
function GetCombatRating() return 0 end
function GetCombatRatingBonus() return 0 end
function GetDodgeChance() return 5 end
function GetParryChance() return 5 end
function GetBlockChance() return 0 end
function GetShapeshiftForm() return 0 end
function GetInventoryItemLink(u, slot) if u == "player" then return PLAYER.links[slot] end return nil end
function GetInventoryItemID(u, slot) local l = GetInventoryItemLink(u, slot) return l and IDOf(l) end
function GetItemInfo(link)
	local id = IDOf(link); local it = id and ITEMS[id]
	if not it then return nil end
	local full = "|cff1eff00|Hitem:" .. id .. "::::::::" .. PLAYER.level .. ":::::|h[" .. it.name .. "]|h|r"
	return it.name, full, it.quality or 2, it.ilvl or 40, it.reqLevel or 35, it.classID == 2 and "Weapon" or "Armor", "x", 1, it.equipLoc,
		134400, 100, it.classID, it.subClassID
end
function GetItemInfoInstant(link)
	local id = IDOf(link); local it = id and ITEMS[id]
	if not it then return id end
	return id, "", "", it.equipLoc, 134400, it.classID, it.subClassID
end
C_Item = { GetItemInfo = GetItemInfo, GetItemInfoInstant = GetItemInfoInstant, GetItemStats = function() return {} end,
	RequestLoadItemDataByID = function() end, IsEquippableItem = function() return true end }
GetItemStats = function() return {} end
C_Timer = { After = function() end, NewTicker = function() return { Cancel = function() end } end, NewTimer = function() return { Cancel = function() end } end }
C_AddOns = { GetAddOnMetadata = function() return "3.10.0" end, IsAddOnLoaded = function() return false end }
SGJ_Settings = { GearForRaiding = false, AssumeRaidBuffs = false, AssumeWorldBuffs = false, EnchantMode = 1, GemMode = 1 }
SharpiesGearJudgeDB = {}
NUM_BAG_SLOTS = 4
ITEM_CLASSES_ALLOWED = "Classes: %s"
function GetLocale() return "enUS" end
function GetBuildInfo() return "1.60.1", "71139", "Dec 1 2026", 16001 end
WOW_PROJECT_ID, WOW_PROJECT_CLASSIC = 2, 2

-- talents: none (both ways read them the same, from the trait tree)
function GetNumTalentTabs() return 0 end
function GetNumTalents() return 0 end
C_ClassTalents = { GetActiveConfigID = function() return nil end }
C_Traits = { GetConfigInfo = function() return nil end, GetTreeNodes = function() return {} end }
function UnitGroupRolesAssigned() return "NONE" end
C_TooltipInfo = { GetHyperlink = function() return { lines = {} } end }
local function noop() end
MSC_ScannerTooltip = { SetOwner = noop, ClearLines = noop, SetHyperlink = noop, NumLines = function() return 0 end }

C_Container = { GetContainerNumSlots = function() return 0 end, GetContainerItemLink = function() return nil end }
if os.getenv("SGJ_CLASS") then
	local c = os.getenv("SGJ_CLASS")
	PLAYER.class, PLAYER.className = c, c:sub(1, 1) .. c:sub(2):lower()
	PLAYER.classID = ({ WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 })[c]
	PLAYER.level = tonumber(os.getenv("SGJ_LEVEL")) or PLAYER.level
end

-- load the TOC
MSC_NS = {}
local toc = SGJ_DIR .. "/SharpiesGearJudge_Forever.toc"
local loaded = {}
for line in io.lines(toc) do
	if not line:match("^%s*#") and line:match("%.lua%s*$") then
		local path = line:gsub("\\", "/"):gsub("%s+$", "")
		local chunk, err = loadfile(SGJ_DIR .. "/" .. path)
		if not chunk then error(err) end
		local ok, e = pcall(chunk, "SharpiesGearJudge", MSC_NS)
		if not ok then print("LOAD ERROR " .. path .. ": " .. tostring(e)) else loaded[#loaded + 1] = path end
	end
end
print(("loaded %d files"):format(#loaded))
