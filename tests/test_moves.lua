-- Moves.lua: what becomes of a move means the same at every place, see "Outcome" in
-- GLOSSARY.md and principle 3 in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns
local LATE = 12 -- longer than any job waits
local function setup()
	Sim.reset(); BagBrAInDB = nil; Sim.latency = 0.1
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 5 }); Sim.defineItem(2, { name = "Sword", price = 9 })
	Sim.setBag(0, 16); Sim.setBag(-1, 28); Sim.setGuildTab(1, { canDeposit = true, remaining = -1 })
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Sim.hover()
	Sim.messages = {}
end
local function wait(seconds) local stop = Sim.now + seconds; Sim.run(function() return Sim.now >= stop end, seconds + 1) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function carried(id) local n = 0; for slot = 1, 16 do local i, count = Sim.get(0, slot); if i == id then n = n + count end end return n end
local function link(id) return (select(2, GetItemInfo(id))) end

-- outcomes -------------------------------------------------------------------
-- before() is called right before the first move is sent.
local function refuse() Sim.onRequest = function() return true end; Sim.mailFails = true end
local function delay() Sim.latency = LATE end
local places = {
	bank = { command = "bank deposit ", open = Sim.openBank, close = Sim.closeBank },
	guild = { command = "guild deposit ", open = Sim.openGuildBank, close = Sim.closeGuildBank },
	vendor = { command = "vendor sell ", open = Sim.openMerchant, close = Sim.closeMerchant },
	mail = { command = "mail Bob ", open = Sim.openMail, close = Sim.closeMail },
}
local function visit(place, before, stay)
	local p = places[place]
	Sim.messages = {}; Sim.latency = 0.1; Sim.onRequest, Sim.mailFails = nil, false
	local start = ns.Transfer.start
	ns.Transfer.start = function(job) if before then before() end return start(job) end -- the tab of the guild bank has arrived by then
	if place == "vendor" and before then before() end
	p.open()
	if place == "mail" and Sim.run(function() return Sim.popup end, 3) then
		if before then before() end
		Sim.answer(true)
	end
	wait(stay or LATE + 3); p.close(); wait(stay and LATE or 1)
	ns.Transfer.start = start
end

for _, place in ipairs({ "bank", "guild", "vendor", "mail" }) do
	-- Five of 25, one time. The stack of five saves the splitting.
	local function five() setup(); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 1, 20); SlashCmdList.BAGBRAIN(places[place].command .. link(1) .. " 5") end
	five(); visit(place); check(place .. " confirmed: rule gone", #ns.char.rules, 0); check(place .. " confirmed: done", said("Done, rule removed"), true)
	check(place .. " confirmed: five", carried(1), 20); check(place .. " confirmed: not by hand", #ns.char.history, 0)

	five(); visit(place, refuse); check(place .. " refused: nothing moved", carried(1), 25); check(place .. " refused: still five", ns.char.rules[1] and ns.char.rules[1].count, 5)
	visit(place); check(place .. " refused: at the next visit", carried(1), 20); check(place .. " refused: then done", said("Done, rule removed"), true)

	five(); visit(place, delay); check(place .. " unseen: counts as moved", #ns.char.rules, 0); check(place .. " unseen: says so", said("has not confirmed"), true)
	check(place .. " unseen: not called done", said("Done"), false); check(place .. " unseen: not by hand", #ns.char.history, 0)
	visit(place); check(place .. " unseen: not twice", carried(1), 20)

	-- All of it, one time. No number can be exceeded, so the rule stays until nothing is left.
	local function all() setup(); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 1, 20); SlashCmdList.BAGBRAIN(places[place].command .. link(1)) end
	all(); visit(place, refuse); check(place .. " all, refused: rule stays", #ns.char.rules, 1); check(place .. " all, refused: not done", said("Done"), false)
	all(); visit(place, delay); check(place .. " all, unseen: nothing lost", #ns.char.rules == 1 or carried(1) == 0, true); check(place .. " all, unseen: not by hand", #ns.char.history, 0)
	visit(place); check(place .. " all, unseen: the rest", carried(1), 0); check(place .. " all, unseen: rule gone", #ns.char.rules, 0)
end

-- no answer while the items are still there: the rule stays, also if it has already begun
for _, place in ipairs({ "bank", "guild", "vendor", "mail" }) do
	setup(); Sim.put(0, 1, 2); Sim.put(0, 2, 2); SlashCmdList.BAGBRAIN(places[place].command .. link(2)); ns.char.rules[1].started = true
	visit(place, function() Sim.latency = 100 end)
	check(place .. " begun, no answer: rule stays", #ns.char.rules, 1); check(place .. " begun, no answer: not done", said("ule removed"), false)
	Sim.put(0, 1); Sim.put(0, 2); visit(place); check(place .. " nothing left: gone", #ns.char.rules, 0); check(place .. " nothing left: done", said("Done, rule removed"), true)
end

-- The window is closed before the answer. What the vendor takes can still be seen afterwards.
for place, last in pairs({ bank = "has not confirmed", guild = "has not confirmed", vendor = "Done, rule removed" }) do
	setup(); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 1, 20); SlashCmdList.BAGBRAIN(places[place].command .. link(1) .. " 5")
	visit(place, function() Sim.latency = 3 end, 2)
	check(place .. " closed: rule gone", #ns.char.rules, 0); check(place .. " closed: says", said(last), true); check(place .. " closed: not by hand", #ns.char.history, 0)
	visit(place); check(place .. " closed: not twice", carried(1), 20)
end

-- the vendor tells the two apart
setup(); Sim.put(0, 1, 2); SlashCmdList.BAGBRAIN("vendor sell " .. link(2)); visit("vendor", refuse)
check("refused: not sold", said("Not sold: " .. link(2)), true); check("refused: is an answer", said("has not confirmed"), false)
setup(); Sim.put(0, 1, 2); SlashCmdList.BAGBRAIN("vendor sell " .. link(2)); visit("vendor", delay)
check("unseen: does not claim it", said("Not sold"), false); check("unseen: says what", said("has not confirmed the sale of " .. link(2)), true); check("unseen: no income", said("Earned"), false)

-- A withdrawal without an answer that never happened must not look like a deposit by hand.
setup(); Sim.put(-1, 1, 1, 5); SlashCmdList.BAGBRAIN("bank withdraw " .. link(1) .. " 5"); visit("bank", function() Sim.latency = 9; Sim.onRequest = function() return true end end)
check("nothing withdrawn", carried(1), 0); check("nothing invented", #ns.char.history, 0)

-- the module by itself --------------------------------------------------------
local moved, unseen, banked
local function start(fields)
	setup(); moved, unseen, banked = 0, 0, 0
	ns.Quota.moved = function(_, n) moved = moved + n end; ns.Quota.unseen = function(_, n) unseen = unseen + n end
	ns.History.bankedByRule = function(_, n) banked = banked + n end
	Sim.put(0, 1, 1, 20); Sim.bankOpen = true -- otherwise its slots cannot be read
	local move = { rule = {}, info = ns.Items.info(link(1)), n = 5, place = "bank", out = true, from = { bag = 0, slot = 1 }, to = { bag = -1, slot = 1 } }
	for key, value in pairs(fields or {}) do move[key] = value end
	return ns.Moves.start(move)
end
local m = start(); check("open", ns.Moves.check(m, 6), nil); check("nobody told", moved + unseen + banked, 0)
Sim.put(0, 1, 1, 15); check("half an answer", ns.Moves.check(m, 6), nil); Sim.put(-1, 1, 1, 5)
check("confirmed", ns.Moves.check(m, 6), "confirmed"); check("told", moved, 5); check("the history as well", banked, 5)
check("same again", ns.Moves.check(m, 6), "confirmed"); ns.Moves.conclude(m, "unseen"); check("told once", moved + unseen, 5); check("once as well", banked, 5)
m = start(); wait(7); check("refused", ns.Moves.check(m, 6), "refused"); check("not counted", moved + unseen + banked, 0)
m = start(); Sim.put(0, 1, 1, 15); wait(7); check("unseen", ns.Moves.check(m, 6), "unseen"); check("counted", unseen, 5); check("recorded as ours", banked, 5)
m = start({ out = false }); ns.Moves.conclude(m, "confirmed"); check("withdrawn", banked, -5)
m = start({ out = false }); ns.Moves.conclude(m, "unseen"); check("perhaps withdrawn", banked, 0); check("still counted", unseen, 5)

-- In the guild bank somebody else may put something there at the same time.
local function shared(place, bag)
	local slot = place == "guild" and ns.Slots.tab(1)[1] or { bag = -1, slot = 1 }
	local move = start({ place = place, to = slot })
	Sim.openGuildBank(); QueryGuildBankTab(1); wait(1)
	Sim.put(0, 1, 1, 15); Sim.put(bag, 1, 1, 8) -- five of ours and three more
	return ns.Moves.check(move, 6)
end
check("guild bank: any change", shared("guild", 101), "confirmed"); check("bank: only the exact one", shared("bank", -1), nil)

print(passed .. " checks passed")
