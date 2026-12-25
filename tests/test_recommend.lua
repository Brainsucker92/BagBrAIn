-- /bb recommend, see "Recommending" in docs/SPEC.md.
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
	math.randomseed(1)
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 5, type = "Trade Goods", subtype = "Cloth" })
	Sim.defineItem(2, { name = "Junk", quality = 0, price = 7 })
	Sim.defineItem(3, { name = "Silk", stack = 20, price = 6, type = "Trade Goods", subtype = "Cloth" })
	Sim.defineItem(4, { name = "Letter", quest = true, price = 1 })
	Sim.defineItem(5, { name = "Rock", quality = 0 })
	Sim.setBag(0, 16)
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Sim.hover()
end
local function f(more)
	local t = { v = 1, quality = 1, type = "Trade Goods", subtype = "Cloth", equip = "", bind = "none", level = 1,
		required = 0, charLevel = 80, class = "MAGE", price = 5, stack = 20, owned = 1, usable = true }
	for k, v in pairs(more or {}) do t[k] = v end
	return t
end
local function record(history, n, id, label, to, more)
	for _ = 1, n do table.insert(history, { id = id, label = label, to = to, count = 1, time = 1, f = f(more) }) end
end
local function other() ns.db.chars["Bob-Realm"] = { history = {} }; return ns.db.chars["Bob-Realm"].history end
local function recommend(word)
	Sim.messages = {}
	SlashCmdList.BAGBRAIN("rec " .. (word or ""))
	assert(Sim.run(function() return not ns.Recommend.active() end, 30), "did not finish")
	return table.concat(Sim.messages, "\n")
end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end

setup() -- nothing recorded: nothing to say
Sim.put(0, 1, 1); recommend(); check("nothing", said("No recommendations"), true)

setup() -- the history of the item itself
Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); recommend(); check("once is not enough", said("No recommendations"), true)
record(ns.char.history, 1, 1, "bank"); recommend(); check("twice", said("put into the bank (100%): you did this 2 of 2 times"), true); check("nothing moved", Sim.stats.requests, 0)
record(ns.char.history, 2, 1, "sell"); recommend(); check("mixed: silent", said("No recommendations"), true)

setup() -- other characters need more; mail names whom, never oneself
Sim.put(0, 1, 1); record(other(), 2, 1, "mail", "Kate"); recommend(); check("two of others", said("No recommendations"), true)
record(ns.db.chars["Bob-Realm"].history, 1, 1, "mail", "Kate"); recommend(); check("three of others", said("mail to Kate"), true)
setup(); Sim.put(0, 1, 1); record(ns.char.history, 2, 1, "mail", "Tester"); recommend(); check("not to oneself", said("No recommendations"), true)

setup() -- it is mailed to this character: it has arrived, whoever gets similar items
Sim.put(0, 1, 1); record(other(), 8, 1, "mail", "Tester"); record(ns.db.chars["Bob-Realm"].history, 9, 3, "mail", "Kate")
recommend(); check("already here", said("No recommendations"), true)

setup() -- mailing to someone else is something else, and only the mails to the named one count
Sim.put(0, 1, 1); for _, to in ipairs({ "Kate", "Bob", "Ann", "Joe" }) do record(ns.char.history, 1, 1, "mail", to) end
recommend(); check("a different one each time", said("No recommendations"), true)
record(ns.char.history, 12, 1, "mail", "Kate"); recommend(); check("mostly Kate", said("mail to Kate (81%): you did this 13 of 16 times"), true)

setup() -- keep is not reported; a rule covers the item; protected items are left alone
Sim.put(0, 1, 1); record(ns.char.history, 3, 1, "keep"); recommend(); check("keep", said("No recommendations"), true)
setup(); Sim.put(0, 1, 1); record(ns.char.history, 3, 1, "sell"); SlashCmdList.BAGBRAIN("b d cloth always"); recommend(); check("rule", said("No recommendations"), true)
setup(); Sim.put(0, 1, 4); record(ns.char.history, 3, 4, "trash"); recommend(); check("quest item", said("No recommendations"), true)

setup() -- destroying: sell instead if a vendor pays for it
Sim.put(0, 1, 2); record(ns.char.history, 3, 2, "trash"); recommend(); check("sell, not destroy", said("-> sell (100%)"), true)
setup(); Sim.put(0, 1, 5); record(ns.char.history, 3, 5, "trash"); recommend(); check("destroy", said("-> destroy (100%)"), true)

setup() -- a new item is judged by the model, learned from similar ones
record(ns.char.history, 40, 1, "bank"); record(ns.char.history, 40, 2, "sell", nil, { quality = 0, type = "Miscellaneous", subtype = "Junk", stack = 1, price = 7 })
Sim.put(0, 1, 3); recommend(); check("not without guess", said("No recommendations"), true)
recommend("guess"); check("marked", said("guess: "), true); check("silk like cloth", said("put into the bank"), true); check("reason", said("you did this 40 times with Cloth"), true)
check("learning takes several frames", #ns.char.history, 80)

local function mailed(to, n, more) -- history in which cloth is mailed and junk is sold
	setup(); record(other(), n, 1, "mail", to); record(ns.char.history, 60, 2, "sell", nil, { quality = 0, type = "Miscellaneous", subtype = "Junk", stack = 1, price = 7 })
	if more then record(ns.char.history, more, 1, "mail", "Kate") end
	Sim.put(0, 1, 3); recommend("guess")
end
mailed("Kate", 60); check("guess: whom", said("mail to Kate"), true); check("guess: how often", said("Cloth was mailed to Kate 60 times"), true)
mailed("Tester", 50, 10); check("guess: similar ones come here", said("No recommendations"), true)

setup() -- too little history for the model
record(ns.char.history, 40, 1, "bank"); Sim.put(0, 1, 3); recommend("g"); check("too few", said("40 of 50 entries"), true)

setup() -- the model learns over several frames
record(ns.char.history, 80, 1, "bank"); Sim.put(0, 1, 3); SlashCmdList.BAGBRAIN("rec guess"); Sim.step(); check("not at once", ns.Recommend.active(), true)
SlashCmdList.BAGBRAIN("rec"); check("busy", said("Still thinking"), true); assert(Sim.run(function() return not ns.Recommend.active() end, 30))

setup() -- r is still rule
Sim.messages = {}; SlashCmdList.BAGBRAIN("r l"); check("r = rule", said("There are no rules"), true)

print(passed .. " checks passed")
