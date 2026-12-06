-- The gear rule and the report of PetesAutoRoll_GearJudge/GearJudge.lua, with stand-ins for the
-- simulation, the inspects and Gear Judge's party request. arg[1] = GearJudge.lua
local clock, timers, printed, chat, fails = 0, {}, {}, {}, 0
local function Check(c, what) io.write((c and "ok   " or "FAIL ") .. what .. "\n"); if not c then fails = fails + 1 end end
function GetTime() return clock end
C_Timer = { After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end }
local function Run(s)
	local stop = clock + s
	while true do
		table.sort(timers, function(a, b) return a.at < b.at end)
		local t = timers[1]
		if not t or t.at > stop then break end
		table.remove(timers, 1); clock = t.at; t.fn()
	end
	clock = stop
end
format, tinsert, sort = string.format, table.insert, table.sort
function print(s) printed[#printed + 1] = s end
local frames = {}
function CreateFrame() local f = { ev = {} } function f:RegisterEvent(e) self.ev[e] = true end function f:SetScript(_, fn) self.fn = fn end frames[#frames + 1] = f return f end
local function Fire(e, ...) for _, f in ipairs(frames) do if f.ev[e] then f.fn(f, e, ...) end end end
function UnitName() return "Me" end
local party = { "Mage", "Rogue", "Newbie" }
function GetNumSubgroupMembers() return #party end
function GetUnitName(unit) return party[tonumber(unit:match("%d+"))] end
function IsInGroup() return true end
function IsInRaid() return false end
C_ChatInfo = { SendChatMessage = function(m) chat[#chat + 1] = m end }
C_Item = { GetItemInfoInstant = function() return 1, "", "", "INVTYPE_HEAD" end }
function GetLootRollItemLink(id) return id end
local rules, commands = {}, {}
local noop = function() end
PetesAutoRoll = { RegisterGearRule = function(r) rules[#rules + 1] = r end, RegisterStatus = noop,
	RegisterCommand = function(n, f) commands[n] = f end, Options = { AddHeader = noop, AddCheck = noop, AddStepper = noop } }
PetesAutoRollDB = {}

-- Gear Judge: my real %, and real answers from "Mage" only (1 s later)
local myReal, mageAnswer = {}, {}
SharpiesGearJudgeAPI = {
	IsReady = function() return true end,
	GetSpec = function() return "X", "Fire: Leveling" end,
	ScoreItem = function(link) return { upgradePct = myReal[link] or 0, upgrade = 1, specName = "Fire: Leveling" } end,
	RequestScores = function(link, channel, target, cb)
		cb("Me", { status = "OK", upgradePct = myReal[link] })
		if mageAnswer[link] then C_Timer.After(1, function() cb("Mage", { status = "OK", upgradePct = mageAnswer[link] }) end) end
		return "1"
	end,
	RegisterCallback = noop,
}
-- the simulation: per character and item
local sim = { me = {}, Rogue = {}, Mage = {} }
local ME = { who = "me" }
local ns = {
	Sim = {
		Me = function() return ME end,
		Score = function(c, link)
			local v = sim[c.who][link]
			if v == "loading" then return nil, "NOT_CACHED" end
			if v == nil then return nil, "NOT_USABLE" end
			return { upgradePct = v, upgrade = v, specName = c.who == "me" and "Fire: Leveling" or "Combat" }
		end,
	},
	Inspect = { Data = function(unit)
		local name = GetUnitName(unit)
		if name == "Newbie" then return nil end
		return { who = name }
	end },
}
assert(loadfile(arg[1]))("PetesAutoRoll_GearJudge", ns)
local rule = rules[1]
PetesAutoRollDB.gjYield = true

-- 1. a real answer beats yours: Greed, compared with your real number
myReal.a, mageAnswer.a, sim.me.a, sim.Rogue.a = 3, 9, 2.5, 1
Check(rule("a", false) == "wait", "waits for the answers")
Run(3.1)
local want, why = rule("a", false)
Check(want == "greed" and why == "Mage: +9.0%, you: +3.0%", "real answer against your real %: " .. tostring(why))

-- 2. a simulated member beats your simulated %: Greed, marked simulated
myReal.b, mageAnswer.b, sim.me.b, sim.Rogue.b = 3, 3.5, 2, 8
rule("b", false); Run(3.1)
want, why = rule("b", false)
Check(want == "greed" and why == "Rogue: +8.0%, you: +2.0% (simulated)", "simulated against your simulated %: " .. tostring(why))

-- 3. like with like: the Rogue's simulated 4 is only 1 over your simulated 3 (not over your real 1.5)
myReal.c, mageAnswer.c, sim.me.c, sim.Rogue.c = 1.5, 1, 3, 4
rule("c", false); Run(3.1)
Check(rule("c", false) == "need", "no Greed when the lead is small like with like")

-- 4. someone's gear still loading: wait, then decide on the last try
myReal.d, sim.me.d, sim.Rogue.d = 3, 3, "loading"
rule("d", false); Run(3.1)
Check(rule("d", false) == "wait", "waits while a member's items load")
Check(rule("d", true) == "need", "decides on the last try")

-- 5. the report: every member, real, simulated, not inspected
PetesAutoRollDB.partyReport, PetesAutoRollDB.partyAnnounce = true, true
myReal.e, mageAnswer.e, sim.me.e, sim.Rogue.e = 2, 1, 2.2, 6
printed = {}
Fire("START_LOOT_ROLL", "e")
Run(5)
local all = table.concat(printed, "\n")
Check(all:find("Mage: |cff00ff00%+1.0%%") ~= nil, "report: a real answer")
Check(all:find("Rogue %(Combat%): |cff00ff00%+6.0%%|r |cff888888%(simulated%)") ~= nil, "report: a simulated member with their profile")
Check(all:find("Newbie: |cff888888not inspected yet") ~= nil, "report: someone not inspected yet")
Check(all:find("You %(Fire: Leveling%): |cff00ff00%+2.0%%|r |cff888888%(simulated: %+2.2%%, Fire: Leveling%)") ~= nil, "report: yours, with your simulated % and its profile beside it")
Check(chat[1] and chat[1]:find("biggest upgrade: Rogue %(%+6.0%%, Gear Judge%)"), "announce: " .. tostring(chat[1]))
Check(commands.gjcheck ~= nil, "the check command is there")

-- 6. with your group role set you're judged as the party is: simulated, as your role
local myRole = "TANK"
function UnitGroupRolesAssigned() return myRole end
myReal.f, mageAnswer.f, sim.me.f, sim.Rogue.f = 6, 1, 3, 4.5
rule("f", false); Run(3.1)
want, why = rule("f", false)
Check(want == "need" and why == "Gear Judge +3.0% as Fire: Leveling", "your role: Need on your simulated %, not Gear Judge's 6: " .. tostring(why))
myReal.g, mageAnswer.g, sim.me.g, sim.Rogue.g = 9, 1, 3, 6
rule("g", false); Run(3.1)
want, why = rule("g", false)
Check(want == "greed" and why == "Rogue: +6.0%, you: +3.0% (simulated)", "your role: compared as your role: " .. tostring(why))
sim.me.h, myReal.h = 0.5, 8
Check(rule("h", true) == nil, "your role: below the Need threshold as your role, whatever Gear Judge says")
myRole = "NONE"
myReal.i, mageAnswer.i, sim.me.i, sim.Rogue.i = 3, 1, 9, 2
rule("i", false); Run(3.1)
want, why = rule("i", false)
Check(want == "need" and why == "Gear Judge +3.0%", "no role: Gear Judge's own number: " .. tostring(why))
io.write(fails .. " failed\n" .. (fails > 0 and all or "") .. "\n")
os.exit(fails == 0 and 0 or 1)
