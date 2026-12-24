-- Sorting a guild bank tab, see "Guild bank sorting" in docs/SPEC.md. Bags 101, 102 are tabs.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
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
	ns = Sim.load("BagBrAIn", "BagBrAIn")
end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function open(tab) Sim.guildTab = tab or 1; Sim.openGuildBank(); QueryGuildBankTab(Sim.guildTab); Sim.run(function() return Sim.inFlight() == 0 end) end
local function wait() assert(Sim.run(function() return not ns.GuildSort.active() and Sim.inFlight() == 0 end), "did not finish") end
local function sort(tab) open(tab); Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); if Sim.popup then Sim.answer(true) end; wait() end
local function row(bag, n)
	local t = {}
	for slot = 1, n do local id, count = Sim.get(bag, slot); t[slot] = id and id .. "x" .. count or "-" end
	return table.concat(t, " ")
end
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
setup(); Sim.onRequest = function() return true end; mess(1); sort(); Sim.onRequest = nil; check("refused", said("cannot be moved"), true)

setup(); Sim.put(0, 2, 1, 3); Sim.put(0, 5, 2); SlashCmdList.BAGBRAIN("sort"); Sim.run(function() return not ns.Sort.active() end); check("bags still sort", row(0, 2), "2x1 1x3")

print(passed .. " checks passed")
