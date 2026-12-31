-- Merging stacks without sorting, see "Stacking" in docs/SPEC.md. Bag 101 is a guild bank tab.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, bb, row, wait = Test.check, Test.said, Test.bb, Test.row, Test.wait
local ns
local function setup() ns = Test.places() end
local function active() return ns.Sort.active() or ns.GuildSort.active() end
local function finish(timeout) assert(Sim.run(function() return not active() and Sim.inFlight() == 0 end, timeout), "did not finish") end

setup() -- merges into the largest stack, everything else stays where it is
Sim.put(0, 2, 1, 5); Sim.put(0, 4, 2); Sim.put(0, 5, 1, 12); Sim.put(0, 7, 4, 3); Sim.put(0, 8, 1, 8); Sim.put(0, 10, 4, 20); Sim.put(0, 12, 2)
bb("stack"); finish()
check("stacked", row(0, 12), "- - - 2x1 1x20 - 4x3 1x5 - 4x20 - 2x1"); check("report", said("Bags stacked ("), true)
local requests = Sim.stats.requests
bb("stack"); check("again: nothing", said("Bags already stacked, nothing left to do"), true); check("no requests", Sim.stats.requests, requests)

setup() -- abbreviations: st is still stop
Sim.put(0, 2, 1, 5); Sim.put(0, 5, 1, 12); bb("st"); check("st", said("Not sorting"), true); check("nothing moved", Sim.stats.requests, 0)
bb("sta"); check("sta", ns.Sort.active(), true); bb("sort"); check("one at a time", said("Still stacking"), true)
bb("stop"); check("stopped", said("Stacking stopped"), true)

setup() -- the bank while it is open
Sim.put(-1, 3, 1, 5); Sim.put(5, 2, 3, 4); Sim.put(-1, 9, 3, 5); Sim.put(-1, 20, 1, 6); Sim.put(0, 2, 1, 5); Sim.put(0, 4, 1, 5)
Sim.openBank(); bb("stack"); finish()
check("bank", row(-1, 20), "- - - - - - - - 3x9 - - - - - - - - - - 1x11"); check("bank bag", row(5, 4), "- - - -")
check("bags untouched", row(0, 4), "- 1x5 - 1x5"); check("bank report", said("Bank stacked"), true)

setup() -- combat, and a stack the server refuses
Sim.put(0, 2, 1, 5); Sim.put(0, 5, 1, 12); Sim.setCombat(true); bb("stack"); wait(5); check("no move", Sim.stats.requests, 0); check("says so", said("Stacking pauses"), true)
Sim.setCombat(false); finish(); check("continued", row(0, 5), "- - - - 1x17")
Sim.put(0, 2, 1, 1); Sim.onRequest = function() return true end; bb("stack"); finish(14); Sim.onRequest = nil; check("names it", said("Stacking stopped: ") and said("[Cloth]") and said("cannot be moved"), true)

setup() -- the question about the mails goes first
Sim.put(0, 1, 2); Sim.put(0, 3, 1, 5); Sim.put(0, 5, 1, 5); bb("mail Bankalt " .. Test.link(2)); Sim.openMail(); wait(1)
check("asked", Sim.popup ~= nil, true); bb("stack"); wait(3); check("waits", said("Stacking waits until"), true); check("nothing yet", row(0, 5), "2x1 - 1x5 - 1x5")
Sim.answer(false); finish(); check("then stacked", said("Bags stacked"), true)

setup() -- a guild bank tab: asks, splits what fits only in part, moves nothing else
Sim.put(101, 3, 1, 15); Sim.put(101, 5, 2); Sim.put(101, 8, 1, 12); Sim.openGuildBank(); QueryGuildBankTab(1); wait(1)
bb("stack"); check("asks", Sim.popup.text:find("Stack tab 1", 1, true) ~= nil, true); check("button", StaticPopupDialogs[Sim.popup.which].button1, "Stack")
check("nothing moved yet", Sim.stats.requests, 0); Sim.answer(true); finish()
check("tab", row(101, 8), "- - 1x20 - 2x1 - - 1x7"); check("tab report", said("Tab 1 of the guild bank stacked"), true)
bb("sort"); check("sorting asks its own question", Sim.popup.text:find("Sort tab 1", 1, true) ~= nil, true); check("its button", StaticPopupDialogs[Sim.popup.which].button1, "Sort")
Sim.answer(true); finish(); check("sorted", row(101, 4), "2x1 1x20 1x7 -")

-- Random bags: nothing lost, at most one partial stack of each item, full stacks and single items in place.
math.randomseed(3)
for round = 1, 200 do
	setup(); Sim.latency = ({ 0.02, 0.1, 0.4 })[math.random(3)]; Sim.updateDelay = round % 3 == 0 and 0.1 or nil
	local fill, fixed = math.random(), {}
	for bag = 0, 2 do
		Sim.setBag(bag, 16, bag == 2 and Test.HERB or 0)
		for slot = 1, 16 do
			if math.random() < fill then
				local id = bag == 2 and 3 or math.random(4)
				local count = id == 2 and 1 or math.random(20)
				Sim.put(bag, slot, id, count)
				if id == 2 or count == 20 then table.insert(fixed, { bag, slot, id, count }) end
			end
		end
	end
	local before = Sim.totals(); bb("stack"); finish(300)
	if not (said("Bags stacked") or said("nothing left")) then error("round " .. round .. ": " .. Sim.lastMessage) end
	local after, partial = Sim.totals(), {}
	for id = 1, 4 do if before[id] ~= after[id] then error("round " .. round .. ": item " .. id .. " changed") end end
	for _, f in ipairs(fixed) do local id, count = Sim.get(f[1], f[2]); if id ~= f[3] or count ~= f[4] then error("round " .. round .. ": moved") end end
	for bag = 0, 2 do for slot = 1, 16 do
		local id, count = Sim.get(bag, slot)
		if id and id ~= 2 and count < 20 then if partial[id] then error("round " .. round .. ": not merged") end; partial[id] = true end
	end end
	if Sim.stats.rejected + Sim.stats.busy > 0 then error("round " .. round .. ": refused") end
	Test.pass()
end
Test.done()
