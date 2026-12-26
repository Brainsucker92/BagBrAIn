-- When a one-time rule is done, and what is said if it is not: see "Rules" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb = Test.check, Test.said, Test.link, Test.bb
local ns
-- Logs in with empty bags and an empty bank. The saved data stays.
local function play(name, realm)
	Sim.reset(); Sim.latency = 0.1; Sim.player, Sim.realm = name, realm or Sim.realm
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade", price = 1 }); Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon", price = 9 })
	Sim.setBag(0, 16); Sim.setBag(-1, 28); for tab = 1, 2 do Sim.setGuildTab(tab, { canDeposit = true, remaining = -1 }) end
	ns = Test.load(); Sim.hover(); Sim.messages = {}
end
local function new() BagBrAInDB = nil; play("Kate") end
local function plain() return (table.concat(Sim.messages, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", "")) end
local function told(text) return plain():find(text, 1, true) ~= nil end
local places = {
	bank = { "bank deposit ", Sim.openBank, Sim.closeBank }, guild = { "guild deposit ", Sim.openGuildBank, Sim.closeGuildBank },
	vendor = { "vendor sell ", Sim.openMerchant, Sim.closeMerchant }, mail = { "mail Bob ", Sim.openMail, Sim.closeMail },
}
local ORDER = { "bank", "guild", "vendor", "mail" }
local function visit(place, seconds)
	Sim.messages = {}; places[place][2](); if place == "mail" and Sim.run(function() return Sim.popup end, 2) then Sim.answer(true) end
	if seconds then Test.wait(seconds) else Test.finish(); Test.wait(1) end; places[place][3](); Test.wait(0.5)
end
local function order(place) return places[place][1] .. link(1) end
local function rules() return #ns.Rules.all() end
local function begun() ns.Quota.moved({ rule = ns.Rules.all()[1].rule, n = math.huge }, 5) end -- by this character

-- A rule for all characters is done when everybody who has begun has finished.
for _, place in ipairs(ORDER) do
	local name = place .. ": "
	new(); Sim.put(0, 1, 1, 20); bb(order(place) .. " account"); begun()
	play("Mia"); visit(place); check(name .. "nothing to do with Mia", rules(), 1); check(name .. "nothing said", plain(), "")
	Sim.put(0, 1, 1, 10); visit(place); check(name .. "Mia as well", GetItemCount(1), 0); check(name .. "stays for Kate", rules(), 1); check(name .. "not called done", told("Done, rule removed"), false)
	check(name .. "says who is missing", told("Done here. The rule stays until Kate has finished as well: "), true); visit(place); check(name .. "once", plain(), "")
	play("Kate"); Sim.put(0, 1, 1, 20); visit(place); check(name .. "the rest", GetItemCount(1), 0); check(name .. "now it is done", rules(), 0); check(name .. "says so", told("Done, rule removed"), true)
	new(); bb(order(place) .. " account"); begun(); play("Mia"); begun(); play("Zoe", place ~= "mail" and "Other" or nil); begun(); visit(place) -- Bob is not on the other realm
	check(name .. "both are named", told(place == "mail" and "until Kate, Mia have finished" or "until Kate-Realm, Mia-Realm have finished"), true)
	new(); Sim.put(0, 1, 1, 5); bb(order(place) .. " 5 account"); begun(); play("Mia"); visit(place); check(name .. "a number that is used up is done for all", rules(), 0)
end
new(); Sim.setBag(-1, 1); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 20); bb("bank deposit cloth account"); visit("bank"); check("the bank is full", GetItemCount(1), 20); play("Mia"); visit("bank"); check("Kate's rule is still there", rules(), 1)

-- A rule that Mia takes over for herself does not wait for Kate any more, and one that she gives to the account waits for her.
new(); Sim.put(0, 1, 1, 20); bb("bank deposit " .. link(1) .. " account"); begun(); play("Mia"); bb("rule character 1"); Sim.put(0, 1, 1, 5); visit("bank"); check("only for Mia: done", rules(), 0); check("and called so", told("Done, rule removed"), true)
new(); Sim.put(0, 1, 1, 20); bb("bank deposit " .. link(1)); begun(); bb("rule account 1"); play("Mia"); Sim.put(0, 1, 1, 5); visit("bank"); check("for all now: waits for Kate", told("until Kate has finished"), true)

-- Something is left, but another rule goes first now: not done.
for _, place in ipairs(ORDER) do
	new(); Sim.put(0, 1, 1, 20); bb(order(place)); begun(); ns.Request.save({ what = "never", id = 1 }); visit(place)
	check(place .. ": hidden, stays", rules(), 2); check(place .. ": hidden, nothing said", plain(), ""); bb("rule remove 1"); visit(place); check(place .. ": hidden no more", GetItemCount(1) + rules(), 0)
	new(); Sim.put(0, 1, 1, 20, nil, ITEM_SOULBOUND); bb(order(place)); begun(); visit(place)
	if place ~= "bank" and place ~= "vendor" then check(place .. ": what must not go is not waited for", rules(), 0) end
end

-- Withdrawing: what is not there is not waited for, whatever has become of the moves.
local function fetch(place, rest) new(); Sim.put(place == "bank" and -1 or 102, 1, 1, 3); bb(place .. " withdraw " .. link(1) .. " 5" .. (rest or "")); Sim.messages = {} end
for name, rest in pairs({ bank = "", guild = "", ["guild tab 2"] = " tab 2" }) do
	local place = name:match("%a+"); name = name .. ": "
	fetch(place, rest); visit(place); check(name .. "three of five", GetItemCount(1), 3); check(name .. "done", rules(), 0)
	fetch(place, rest); local move = ns.Slots.move
	ns.Slots.move = function(...) Sim.latency = 30; local ok = move(...); Sim.latency = 0.1; return ok end
	visit(place, 12); ns.Slots.move = move; check(name .. "no answer: gone", rules(), 0); check(name .. "no answer: honest", told("has not confirmed everything"), true)
	fetch(place, rest); Sim.setBag(0, 1); Sim.setBag(0, 2); Sim.put(0, 1, 2); visit(place); check(name .. "no room: the three stay wanted", ns.char.rules[1] and ns.char.rules[1].count, 3)
end
fetch("guild"); Sim.put(101, 1, 1, 1); Sim.guildTabs[1].silent = true; visit("guild"); check("one tab not read: nothing is given up", ns.char.rules[1].count, 2); check("nor said to be missing", told("is not in"), false)

-- What is not found: why.
for name, where in pairs({ bank = "the bank", guild = "the guild bank", ["guild tab 2"] = "tab 2 of the guild bank" }) do
	local place, tab = name:match("%a+"), name:match("tab.*") or ""
	new(); bb(place .. " withdraw " .. link(1) .. " 5 " .. tab); visit(place); check(name .. ": not there", plain():match("[^\n]*$"), "BagBrAIn: [Cloth] is not in " .. where); check(name .. ": waits", ns.char.rules[1].count, 5)
	new(); bb("rule add keep type=Trade"); bb(place .. " withdraw " .. link(1) .. " 5 account " .. tab); Sim.put(place == "bank" and -1 or 102, 1, 1, 20); visit(place)
	check(name .. ": another rule", plain(), "BagBrAIn: [Cloth] is not taken out of " .. where .. ", another rule goes first: keep type=trade"); check(name .. ": waits as well", ns.db.rules[1].count, 5)
end

-- Rules saved before: who had begun was not written down for the account.
new(); Sim.put(0, 1, 1, 5); bb("bank deposit cloth"); bb("vendor sell cloth account"); ns.char.rules[1].started, ns.db.rules[1].started = true, true
play("Kate"); visit("bank"); check("own rule, begun: done", #ns.char.rules, 0); visit("vendor"); check("of the account: waits", #ns.db.rules, 1); Sim.put(0, 1, 1, 5); visit("vendor"); check("until somebody has something", rules(), 0)

Test.done()
