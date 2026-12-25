-- Sorting a guild bank tab, see "Guild bank sorting" in docs/SPEC.md. Bags 101, 102 are tabs.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, row = Test.check, Test.said, Test.row
local ns
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade" })
	Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon" })
	Sim.defineItem(3, { name = "Apple", stack = 5, type = "Food" })
	Sim.setBag(0, 12)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = 5 })
	ns = Test.load()
end
local function open(tab) Sim.guildTab = tab or 1; Sim.openGuildBank(); QueryGuildBankTab(Sim.guildTab); Sim.run(function() return Sim.inFlight() == 0 end) end
local function wait() assert(Sim.run(function() return not ns.GuildSort.active() and Sim.inFlight() == 0 end, 300), "did not finish") end -- a full tab takes a while
local function sort(tab) open(tab); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); if Sim.popup then Sim.answer(true) end; wait() end
local function mess(tab)
	Sim.put(100 + tab, 3, 1, 15); Sim.put(100 + tab, 10, 2); Sim.put(100 + tab, 40, 1, 12); Sim.put(100 + tab, 98, 3, 2); Sim.put(100 + tab, 50, 3, 1)
end
local SORTED = "2x1 3x3 1x20 1x7 - -"

setup(); mess(1); open(); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort")
check("asks first", Sim.popup.which, "BAGBRAIN_SORT_GUILD"); check("nothing moved", Sim.stats.requests, 0)
Sim.answer(false); check("cancelled", ns.GuildSort.active(), false); check("untouched", row(101, 3), "- - 1x15")
sort(); check("sorted", row(101, 6), SORTED); check("tail empty", Sim.get(101, 98), nil); check("report", said("sorted ("), true)
check("no refusals", Sim.stats.rejected + Sim.stats.busy, 0); check("bags untouched", Sim.stats.requests > 0 and row(0, 2), "- -")
sort(); check("again: nothing", said("already sorted"), true)

setup(); mess(2); sort(2); check("limited tab", row(102, 6), SORTED); check("limit unused", Sim.guildTabs[2].remaining, 5); check("only this tab", row(101, 3), "- - -")

setup(); mess(2); Sim.countMoves = true; sort(2); check("stops", said("counts the moves"), true); check("after one", Sim.stats.requests, 1)

setup(); mess(1); Sim.guildTabs[1].canDeposit = false; sort(); check("no permission", said("Not sorted"), true); check("no moves", Sim.stats.requests, 0)

setup(); mess(1); open(); SlashCmdList.BAGBRAIN("sort"); Sim.guildTab = 2; Sim.messages = {}; Sim.answer(true); check("other tab", said("Not sorted"), true)

local function started() mess(1); open(); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); Sim.answer(true); assert(Sim.run(function() return Sim.stats.requests > 0 end)) end
setup(); started(); Sim.guildTab = 2; wait(); check("tab switched", said("another tab"), true)
setup(); started(); Sim.closeGuildBank(); wait(); check("closed", said("was closed"), true)
setup(); started(); Sim.messages = {}; SlashCmdList.BAGBRAIN("stop"); check("stop", ns.GuildSort.active(), false); check("one message", #Sim.messages, 1)
setup(); Sim.onRequest = function() return true end; mess(1); local since = Sim.now; sort(); Sim.onRequest = nil; check("refused", said("cannot be moved"), true); check("tried once", Sim.stats.requests, 1); check("after five seconds", Sim.now - since < 8, true)

-- a stack that fits only in part is split, and a slow answer is asked for
setup(); local splits, split = 0, SplitGuildBankItem; SplitGuildBankItem = function(tab, slot, n) splits = splits + 1; check("only what fits", n, 5); return split(tab, slot, n) end
Sim.put(101, 1, 1, 15); Sim.put(101, 2, 1, 12); sort(); SplitGuildBankItem = split; check("one split", splits, 1); check("merged", row(101, 3), "1x20 1x7 -")
setup(); started(); Sim.latency = 4; wait(); Sim.put(101, 30, 2); SlashCmdList.BAGBRAIN("sort"); Sim.answer(true); assert(Sim.run(function() return Sim.moving() > 0 end)); Sim.guildQueries = 0; Test.wait(3.5); check("asks every second", Sim.guildQueries, 3)

setup(); Sim.put(0, 2, 1, 3); Sim.put(0, 5, 2); SlashCmdList.BAGBRAIN("sort"); Sim.run(function() return not ns.Sort.active() end); check("bags still sort", row(0, 2), "2x1 1x3")

-- the same as for the bags: says that it pauses, and which item is not known yet
setup(); mess(1); open(); Sim.setCombat(true); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); Sim.answer(true); Test.wait(20); check("no move in combat", Sim.stats.requests, 0); check("says so once", #Sim.messages, 1); check("why", said("pauses until the fight is over"), true)
Sim.setCombat(false); wait(); check("continued", row(101, 6), SORTED)
setup(); mess(1); Sim.defineItem(4, { name = "Late", uncached = true }); Sim.put(101, 5, 4); open(); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); Sim.answer(true); local from = Sim.now; wait(); check("no data", said("the game has no data for"), true); check("names it", said("[Late]") or said("item:4"), true); check("after five seconds", Sim.now - from < 7, true)

-- others in the guild change the tab: plans again; what they are holding is left alone
setup(); started(); Sim.put(101, 20, 2); Sim.put(101, 3); Sim.put(101, 90, 1, 4); wait(); check("sorted all the same", said("sorted ("), true); check("no gaps", row(101, 9):find("%- %d"), nil)

-- Random tabs: nothing lost, nothing refused, sorted, idle the second time.
math.randomseed(2)
for round = 1, 30 do
	setup(); Sim.latency = ({ 0.02, 0.1, 0.4 })[math.random(3)]; Sim.updateDelay = round % 3 == 0 and 0.1 or nil
	for id = 1, 20 do Sim.defineItem(id, { name = "N" .. math.random(9), quality = math.random(0, 4), type = "T" .. math.random(3), stack = ({ 1, 5, 20 })[math.random(3)] }) end
	local fill = round % 5 == 0 and 1 or math.random() / 3
	for slot = 1, 98 do if math.random() < fill then local id = math.random(20); Sim.put(101, slot, id, math.random((select(8, GetItemInfo(id))))) end end
	local before = Sim.totals(); sort(1); if not (said("sorted (") or said("nothing left")) then error("round " .. round .. ": " .. Sim.lastMessage) end
	local after = Sim.totals(); for id = 1, 20 do if before[id] ~= after[id] then error("round " .. round .. ": item " .. id .. " changed") end end
	if Sim.stats.rejected + Sim.stats.busy > 0 then error("round " .. round .. ": refused") end
	if row(101, 98):find("%- %d") then error("round " .. round .. ": gap") end
	Sim.closeGuildBank(); sort(1); if not said("nothing left") then error("round " .. round .. ": not stable") end
	Test.pass()
end

Test.done()
