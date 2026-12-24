-- Quota.lua: what the rules still have to move, without opening a window.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns, Quota
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 1 })
	Sim.defineItem(2, { name = "Sword", price = 9 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28)
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Quota = ns.Quota
	Sim.messages = {}
end
local function rule(fields)
	fields.conditions = fields.conditions or { { "item", "=", 1 } }
	table.insert(ns.char.rules, fields)
	return fields
end
local function is(wanted) return function(other) return other == wanted end end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function sizes(stacks) local t = {}; for i, s in ipairs(stacks) do t[i] = s.n .. "/" .. s.count end return table.concat(t, " ") end

-- from the bags, by item and by stack
setup(); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 7)
local r = rule({ action = "bank" }); check("all", Quota.surplus(is(r))[1].want, math.huge)
r.keep = 5; check("all but", Quota.surplus(is(r))[1].want, 22)
r.keep, r.count = nil, 9; check("a number", Quota.surplus(is(r))[1].want, 9); r.count = 99; check("not more than there is", Quota.surplus(is(r))[1].want, 27)
r.action, r.count = "sell", 9; check("splits one stack", sizes(Quota.stacks(is(r))), "9/20"); r.count = 7; check("prefers a whole stack", sizes(Quota.stacks(is(r))), "7/7")
r.keep, r.count = 5, nil; check("keeps five", sizes(Quota.stacks(is(r))), "20/20 2/7")

-- one number for two kinds of an item
setup(); Sim.put(0, 1, 2, 1, "7"); Sim.put(0, 2, 2, 1, "8"); r = rule({ action = "bank", count = 1, conditions = { { "item", "=", 2 } } })
check("only one of two swords", #Quota.surplus(is(r)), 1)

-- into the bags
setup(); Sim.put(0, 1, 1, 3); r = rule({ action = "keep", keep = 10 })
local info = ns.Items.read(0, 1)
check("what is missing", Quota.missing({ { info = info, count = 50, rule = r } }, is(r))[1].want, 7); check("lacking", Quota.lacking(r), true)
r.keep = 3; check("nothing missing", #Quota.missing({ { info = info, count = 50, rule = r } }, is(r)), 0); check("not lacking", Quota.lacking(r), false)
r = rule({ action = "take", count = 8, once = true }); check("takes what there is", Quota.missing({ { info = info, count = 5, rule = r } }, is(r))[1].want, 5); check("and does not wait for more", r.count, 5)

-- keeping count
setup(); Sim.put(0, 1, 1, 20); r = rule({ action = "bank", count = 8, once = true })
check("not begun", Quota.done(r), false); Quota.moved(r, 3); check("five left", Quota.surplus(is(r))[1].want, 5); check("not done", Quota.done(r), false)
Quota.moved(r, 5); check("done", Quota.done(r), true)
ns.Visit.settle("bank"); check("removed", #ns.char.rules, 0); check("says done", said("Done, rule removed"), true)
r = rule({ action = "bank", count = 8, once = true }); Quota.unseen(r, 8); Sim.messages = {}; ns.Visit.settle("bank")
check("counts as moved", #ns.char.rules, 0); check("but is not called done", said("Done"), false); check("honest", said("has not confirmed"), true)
r = rule({ action = "bank", once = true }); Sim.put(0, 1, 1); Sim.put(0, 1, 2); check("waits for the item", Quota.done(r), false)

-- a mail without an answer is not sent a second time
setup(); SlashCmdList.BAGBRAIN("mail Bob " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 5)
Sim.openMail(); assert(Sim.run(function() return Sim.popup end)); Sim.latency = 30; Sim.answer(true)
assert(Sim.run(function() return said("Check whether it has arrived") end)); check("rule is gone", #ns.char.rules, 0); check("said so", said("has not confirmed"), true)
Sim.run(function() return Sim.inFlight() == 0 end); Sim.closeMail(); Sim.latency = 0.1; Sim.openMail(); Sim.run(function() return Sim.popup end, 3)
check("no second question", Sim.popup, nil); check("one mail", #Sim.sentMail, 1)

-- the same for the bank: not deposited a second time if the answer comes too late ...
local function banked() return (Sim.get(-1, 1) and select(2, Sim.get(-1, 1)) or 0) end
local function wait(seconds) local stop = Sim.now + seconds; Sim.run(function() return Sim.now >= stop end, seconds + 1) end
setup(); SlashCmdList.BAGBRAIN("bank deposit " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.latency = 30
Sim.openBank(); assert(Sim.run(function() return said("did not confirm") end, 20)); wait(1); check("rule is gone", #ns.char.rules, 0); check("honest", said("has not confirmed"), true)
wait(30); Sim.closeBank(); Sim.latency = 0.1; Sim.openBank(); wait(3); check("only five", banked(), 5)
-- ... but the rule stays if the server has refused
setup(); SlashCmdList.BAGBRAIN("bank deposit " .. select(2, GetItemInfo(1)) .. " 5"); Sim.put(0, 1, 1, 20); Sim.onRequest = function() return true end
Sim.openBank(); assert(Sim.run(function() return said("did not confirm") end, 20)); wait(1); check("refused: rule stays", ns.char.rules[1].count, 5)
Sim.onRequest = nil; Sim.closeBank(); Sim.openBank(); wait(3); check("done at the next visit", banked(), 5); check("now removed", #ns.char.rules, 0)

print(passed .. " checks passed")
