-- Quota.lua: what the rules still have to move, without opening a window.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, wait = Test.check, Test.said, Test.wait
local ns, Quota
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 1 })
	Sim.defineItem(2, { name = "Sword", price = 9 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28)
	ns = Test.load(); Quota = ns.Quota
	Sim.messages = {}
end
local function rule(fields)
	fields.conditions = fields.conditions or { { "item", "=", 1 } }
	table.insert(ns.char.rules, fields)
	return fields
end
local function is(wanted) return function(other) return other == wanted end end
local function first(tasks) return Quota.still(tasks)[tasks[1]] end -- how many of the first one
local function sizes(stacks) local t = {}; for i, s in ipairs(stacks) do t[i] = s.n .. "/" .. s.count end return table.concat(t, " ") end

-- from the bags, by item and by stack
setup(); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 7)
local r = rule({ action = "bank" }); check("all", first(Quota.surplus(is(r))), math.huge)
r.keep = 5; check("all but", first(Quota.surplus(is(r))), 22)
r.keep, r.count = nil, 9; check("a number", first(Quota.surplus(is(r))), 9); r.count = 99; check("not more than there is", first(Quota.surplus(is(r))), 27)
r.action, r.count = "sell", 9; check("splits one stack", sizes(Quota.stacks(is(r))), "9/20"); r.count = 7; check("prefers a whole stack", sizes(Quota.stacks(is(r))), "7/7")
r.keep, r.count = 5, nil; check("keeps five", sizes(Quota.stacks(is(r))), "20/20 2/7")

-- one number for two kinds of an item
setup(); Sim.put(0, 1, 2, 1, "7"); Sim.put(0, 2, 2, 1, "8"); r = rule({ action = "bank", count = 1, conditions = { { "item", "=", 2 } } })
check("only one of two swords", #Quota.surplus(is(r)), 1)

-- how many now: in the order of the list, never more than planned if there is a number, and all copies count for what is wanted
setup(); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 7); r = rule({ action = "bank", keep = 5 }); local plan = Quota.surplus(is(r)); Sim.put(0, 1); check("two left to give", first(plan), 2); Sim.put(0, 2); check("none", first(plan), 0); Sim.put(0, 3, 1, 20); check("got more", first(plan), 15)
r.keep, r.count = nil, 9; plan = Quota.surplus(is(r)); Quota.moved(plan[1], 4); check("five of nine", first(plan), 5); check("for the rule as well", r.count, 5)
r.count, r.keep = nil, 5; Sim.put(0, 1, 1, 10); plan = Quota.stacks(is(r)); check("two stacks", sizes(plan), "20/20 5/10"); Sim.put(0, 1, 1, 3); check("the first one first", Quota.still(plan)[plan[1]] .. " " .. Quota.still(plan)[plan[2]], "18 0")
setup(); Sim.put(0, 1, 2, 1, "7"); r = rule({ action = "keep", keep = 3, conditions = { { "item", "=", 2 } } }); local plain, other = ns.Items.info(Test.link(2)), ns.Items.read(0, 1)
plan = Quota.search().look({ { info = plain, count = 1, rule = r }, { info = other, count = 4, rule = r } }, is(r)); check("two copies", Quota.still(plan)[plan[1]] .. " " .. Quota.still(plan)[plan[2]], "1 1"); check("lacking one kind or the other", Quota.lacking(r), true)
Sim.put(0, 2, 2); Sim.put(0, 3, 2); check("nothing to fetch", first(plan), 0); check("nor to look for", Quota.lacking(r), false)

-- into the bags
setup(); Sim.put(0, 1, 1, 3); r = rule({ action = "keep", keep = 10 })
local info = ns.Items.read(0, 1)
check("what is missing", first(Quota.search().look({ { info = info, count = 50, rule = r } }, is(r))), 7); check("lacking", Quota.lacking(r), true)
r.keep = 3; check("nothing missing", #Quota.search().look({ { info = info, count = 50, rule = r } }, is(r)), 0); check("not lacking", Quota.lacking(r), false)
r = rule({ action = "take", count = 8, once = true }); check("takes what there is", first(Quota.search().look({ { info = info, count = 5, rule = r } }, is(r))), 5); check("and does not wait for more", r.count, 5)

-- keeping count
setup(); Sim.put(0, 1, 1, 20); r = rule({ action = "bank", count = 8, once = true })
check("not begun", Quota.settle(r), false); Quota.moved({ rule = r, n = 8 }, 3); check("five left", first(Quota.surplus(is(r))), 5); check("not done", Quota.settle(r), false)
Quota.moved({ rule = r, n = 5 }, 5); check("done", Quota.settle(r), true)
ns.Visit.settle("bank"); check("removed", #ns.char.rules, 0); check("says done", said("Done, rule removed"), true)
r = rule({ action = "bank", count = 8, once = true }); Quota.unseen({ rule = r, n = 8 }, 8); Sim.messages = {}; ns.Visit.settle("bank")
check("counts as moved", #ns.char.rules, 0); check("but is not called done", said("Done"), false); check("honest", said("has not confirmed"), true)
r = rule({ action = "bank", once = true }); Sim.put(0, 1, 1); Sim.put(0, 1, 2); check("waits for the item", Quota.settle(r), false)

-- a mail without an answer is not sent a second time
setup(); SlashCmdList.BAGBRAIN("mail Bob " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 5)
Sim.openMail(); assert(Sim.run(function() return Sim.popup end)); Sim.latency = 30; Sim.answer(true)
assert(Sim.run(function() return said("Check whether it has arrived") end)); check("rule is gone", #ns.char.rules, 0); check("said so", said("has not confirmed"), true)
Sim.run(function() return Sim.inFlight() == 0 end); Sim.closeMail(); Sim.latency = 0.1; Sim.openMail(); Sim.run(function() return Sim.popup end, 3)
check("no second question", Sim.popup, nil); check("one mail", #Sim.sentMail, 1)

-- the same for the bank: not deposited a second time if the answer comes too late ...
local function banked() return (Sim.get(-1, 1) and select(2, Sim.get(-1, 1)) or 0) end
setup(); SlashCmdList.BAGBRAIN("bank deposit " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.latency = 30
Sim.openBank(); assert(Sim.run(function() return said("did not confirm") end, 20)); wait(1); check("rule is gone", #ns.char.rules, 0); check("honest", said("has not confirmed"), true)
wait(30); Sim.closeBank(); Sim.latency = 0.1; Sim.openBank(); wait(3); check("only five", banked(), 5)
-- ... but the rule stays if the server has refused
setup(); SlashCmdList.BAGBRAIN("bank deposit " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.onRequest = function() return true end
Sim.openBank(); assert(Sim.run(function() return said("did not confirm") end, 20)); wait(1); check("refused: rule stays", ns.char.rules[1].count, 5)
Sim.onRequest = nil; Sim.closeBank(); Sim.openBank(); wait(3); check("done at the next visit", banked(), 5); check("now removed", #ns.char.rules, 0)

Test.done()
