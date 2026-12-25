-- Rules of a character and of the account, see "Rules" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns
-- Logs in: empty bags and bank, the saved data stays.
local function play(name)
	Sim.reset()
	Sim.player = name
	for id, itemName in ipairs({ "Cloth", "Fel Iron Bar", "Sword" }) do Sim.defineItem(id, { name = itemName, stack = id == 3 and 1 or 20, price = 1 }) end
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.setGuildTab(1, { canDeposit = true, remaining = -1 })
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Sim.hover()
end
local function new(db) BagBrAInDB = db; play("Kate") end
local function bb(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function link(id) return (select(2, GetItemInfo(id))) end
local function wait(seconds) local stop = Sim.now + seconds; Sim.run(function() return Sim.now >= stop end) end
local function visit() Sim.openBank(); wait(3); Sim.closeBank() end
local function banked(id) return (Sim.totals()[id] or 0) - GetItemCount(id) end
-- All rules as text: "bank:1 bank:2*", * for account rules
local function rules()
	local t = {}
	for i, entry in ipairs(ns.Rules.all()) do t[i] = entry.rule.action .. ":" .. entry.rule.conditions[1][3] .. (entry.account and "*" or "") end
	return table.concat(t, " ")
end

new() -- a rule belongs to the character that makes it
bb("b d cloth a"); check("unknown name", rules(), ""); bb("b d " .. link(1) .. " always"); check("own", rules(), "bank:1")
play("Bob"); check("not for Bob", rules(), ""); Sim.put(0, 1, 1, 5); visit(); check("nothing happens", banked(1), 0)
play("Kate"); check("still there", rules(), "bank:1"); Sim.put(0, 1, 1, 5); visit(); check("deposited", banked(1), 5)

new() -- account: for all characters
Sim.put(0, 1, 1, 5); bb("b s cloth 2 ac"); check("account", rules(), "keep:1*"); check("marked", said("1. stock 2 item=" .. link(1) .. " (account)"), true)
play("Bob"); check("also Bob", rules(), "keep:1*"); Sim.put(0, 1, 1, 5); visit(); check("acts for Bob", banked(1), 3)
bb("b d " .. link(1) .. " always"); check("own rule first", rules(), "bank:1 keep:1*"); visit(); check("own rule wins", banked(1), 5)
bb("b r " .. link(1) .. " 4 account"); check("replaces only in its group", rules(), "bank:1 reserve:1*")
play("Kate"); check("Kate sees the account rule", rules(), "reserve:1*")

new() -- done once for the account: gone for everybody
bb("b d " .. link(1) .. " account"); play("Bob"); Sim.put(0, 1, 1, 5); visit(); check("once", banked(1), 5); check("gone", rules(), ""); play("Kate"); check("for Kate, too", rules(), "")
bb("b d " .. link(1) .. " once"); bb("b d " .. link(1) .. " account"); bb("b d " .. link(2) .. " always account"); bb("b d " .. link(3))
for id = 1, 3 do Sim.put(0, id, id) end; visit(); check("two done at once, right ones removed", rules(), "bank:2* bank:1*") -- the own rule for 1 has hidden the other
Sim.put(0, 1, 1); visit(); check("then the other", rules(), "bank:2*")

new() -- the guild bank opens the tab for account rules as well
bb("g d " .. link(1) .. " account"); play("Bob"); Sim.put(0, 1, 1, 5); Sim.openGuildBank(); wait(3); check("guild", (Sim.get(101, 1)), 1); check("guild: done", rules(), "")

new() -- numbers
bb("b d " .. link(1) .. " a ac"); bb("b d " .. link(2) .. " a ac"); bb("b d " .. link(3) .. " a"); bb("r a never item=1"); bb("r a account never item=2")
check("order", rules(), "bank:3 never:1 bank:2* bank:1* never:2*")
bb("r l"); check("list", said("2. never item=" .. link(1) .. "\n") and said("5. never item=" .. link(2) .. " (account)"), true)
bb("r m 5 3"); check("move", rules(), "bank:3 never:1 never:2* bank:2* bank:1*"); bb("r m 2 1"); check("move own", rules(), "never:1 bank:3 never:2* bank:2* bank:1*")
bb("r m 5 1"); check("not between the groups", rules(), "never:1 bank:3 never:2* bank:2* bank:1*"); check("says why", said("always come before"), true)
bb("r r 4"); check("remove", rules(), "never:1 bank:3 never:2* bank:1*"); bb("r r 5"); check("no such rule", said("no rule 5"), true)
Sim.put(0, 1, 3); Sim.put(0, 2, 2); bb("r p"); check("preview", said("3. never item=" .. link(2) .. " (account)\n") and said(link(2) .. " x1"), true)

-- between the groups
bb("r character 3"); check("to the character", rules(), "never:1 bank:3 never:2 bank:1*"); bb("r c 1"); check("already", said("already applies to this character only"), true)
bb("r ac 1"); check("to the account", rules(), "bank:3 never:2 bank:1* never:1*"); bb("r account all"); check("all", rules(), "bank:1* never:1* bank:3* never:2*")
bb("r c all"); check("and back", rules(), "bank:1 never:1 bank:3 never:2"); bb("r c"); check("needs a number", said("without a number"), true); bb("r c 9"); check("wrong number", said("no rule 9"), true)

-- the list itself: the others hold the rule, its number may change
new()
local Rules = ns.Rules
local function add(id, account, first) local rule = { action = "bank", conditions = { { "item", "=", id } } }; Rules.add(rule, account, first); return rule end
check("next number", Rules.nextNumber(false) .. Rules.nextNumber(true), "11"); local one, two = add(1), add(2); local all1, all2 = add(1, true), add(2, true)
check("next numbers", Rules.nextNumber(false) .. Rules.nextNumber(true) .. Rules.nextNumber(false, true) .. Rules.nextNumber(true, true), "3513")
check("number", (Rules.number(all1)), 3); check("entry", select(2, Rules.number(all1)).account, true); local first = add(3, true, true); check("in front of its group", rules(), "bank:1 bank:2 bank:3* bank:1* bank:2*"); check("number has changed", (Rules.number(all1)), 4)
check("removed", Rules.remove(one), true); check("only this one", rules(), "bank:2 bank:3* bank:1* bank:2*"); check("only once", Rules.remove(one), false); check("nothing else", #Rules.all(), 4); check("gone", Rules.number(one), nil)
check("moved", Rules.move(all2, first), true); check("to its place", rules(), "bank:2 bank:2* bank:3* bank:1*"); check("other group", Rules.move(two, all1), false); check("one is gone", Rules.move(one, two) or Rules.move(two, one), false); check("all as before", rules(), "bank:2 bank:2* bank:3* bank:1*")
check("switched", #Rules.transfer(two, true), 1); check("to the end", rules(), "bank:2* bank:3* bank:1* bank:2*"); check("not one that is gone", #Rules.transfer(one, true) + #Rules.transfer(one, false), 0); check("already there", #Rules.transfer(two, true), 0)

-- data saved before there were rules for characters; mail to this character stays
local function item(action, id, more) local r = more or {}; r.action, r.conditions = action, { { "item", "=", id } }; return r end
new({ version = 1, rules = { item("stock", 1, { keep = 1 }), item("mail", 2, { to = "kate", once = true }), item("bank", 3, { keep = 5 }) } })
check("old data", rules(), "keep:1* mail:2* bank:3*"); bb("r c all"); check("moved", rules(), "keep:1 bank:3 mail:2*"); check("told", said("Moved 2, now for this character only") and said("because it mails to this character"), true)
play("Bob"); check("Bob still has the mail", rules(), "mail:2*")

new() -- together with names of items
Sim.put(0, 1, 2, 9); Sim.put(0, 2, 3)
for text, want in pairs({ ["b s fel iron bar 20 account"] = "keep:2*", ["b s fel iron bar 20 ac"] = "keep:2*", ["b d fel iron bar a"] = "bank:2", ["b d fel iron bar always account"] = "bank:2*", ["b d ac"] = "", ["m Bob sword ac k 1"] = "mail:3*" }) do
	ns.char.rules, ns.db.rules = {}, {}; bb(text); check(text, rules(), want)
end
bb("b d fel iron bar a"); check("a is always", ns.char.rules[1].once, nil)

print(passed .. " checks passed")
