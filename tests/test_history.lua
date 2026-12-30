-- History.record: what has been done with an item, by this character or by all. How the
-- entries get there is checked in test_rules.lua.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check = Test.check
local ns, History
local function setup()
	Sim.reset(); BagBrAInDB = nil
	Sim.defineItem(1, { name = "Ink", family = 16 }); Sim.defineItem(2, { name = "Quiver", family = 1 }); Sim.setBag(0, 4)
	ns = Test.load(); History = ns.History
	ns.db.chars["Bob-Realm"] = { history = {}, rejected = {} }; ns.db.chars["New-Realm"] = {} -- the last one has just been made
end
local function entry(char, time, id, label, to, features) table.insert(char.history, { id = id, label = label, to = to, time = time, count = 1, f = features or { v = 1, equip = "" } }) end
local function text(everyone, id) -- "mail Kate 2, bank 1 of 3"
	local actions, total = History.record(everyone).done(id); local t = {}
	for i, a in ipairs(actions) do t[i] = a.label .. (a.to and " " .. a.to or "") .. " " .. a.n end
	return table.concat(t, ", ") .. " of " .. total
end

setup(); local me, bob = ns.char, ns.db.chars["Bob-Realm"]
check("nothing", text(false, 1), " of 0"); check("nothing by all", text(true, 1), " of 0")
entry(me, 0, 1, "mail", "Kate"); entry(me, 0, 1, "bank"); entry(me, 0, 2, "sell"); entry(me, 7200, 1, "mail", "Kate"); entry(bob, 0, 1, "mail", "Ann")
check("mine", text(false, 1), "mail Kate 2, bank 1 of 3"); check("another item", text(false, 2), "sell 1 of 1")
check("of all", select(2, History.record(true).done(1)), 4)

-- several stacks are one time, but all of them are examples
setup(); me = ns.char
for time = 0, 1500, 300 do entry(me, time, 1, "bank") end; check("one after the other: once", text(false, 1), "bank 1 of 1"); check("six examples", #History.record().examples, 6)
entry(me, 2100, 1, "bank"); check("ten minutes later: again", text(false, 1), "bank 2 of 2"); entry(me, 2101, 1, "mail", "Bob"); entry(me, 2102, 1, "mail", "Kate"); check("something else in between", text(false, 1), "bank 2, mail Bob 1, mail Kate 1 of 4")
entry(ns.db.chars["Bob-Realm"], 2103, 1, "bank"); check("each character by itself", select(2, History.record(true).done(1)), 5)

-- the bank is only a store for what is put up for auction or used in a profession later
setup(); me = ns.char; bob = ns.db.chars["Bob-Realm"]
for day = 1, 5 do entry(me, day * 86400, 1, "bank"); entry(bob, day * 86400, 1, "bank") end
entry(me, 6 * 86400, 1, "auction"); entry(me, 6 * 86400, 2, "bank"); check("only stored", text(false, 1), "auction 1 of 1"); check("not as examples either", #History.record().examples, 2)
check("another item", text(false, 2), "bank 1 of 1"); check("each character by itself", text(true, 1):find("bank 5") ~= nil, true)
entry(me, 7 * 86400, 1, "bank"); check("since then", text(false, 1), "auction 1, bank 1 of 2"); entry(me, 8 * 86400, 1, "craft"); check("stored again", text(false, 1), "auction 1, craft 1 of 2")
entry(me, 9 * 86400, 2, "mail", "Kate"); check("mail leaves it as it was", text(false, 2), "bank 1, mail Kate 1 of 2")

-- entries with other features help only the character itself
setup(); me = ns.char; entry(me, 0, 1, "bank", nil, { v = 0, equip = "" }); table.insert(me.history, { id = 1, label = "bank", time = 9999, count = 1 })
check("old ones count", text(false, 1), "bank 2 of 2"); check("but not for all", text(true, 1), " of 0"); check("nor as examples", #History.record(true).examples, 0)

-- the profession bags are asked for, not saved
setup(); me = ns.char; entry(me, 0, 1, "bank"); entry(me, 0, 2, "bank", nil, { v = 1, equip = "INVTYPE_QUIVER" })
local times = History.record(true).times; check("family", times[1].family, 16); check("not what it holds", times[2].family, 0); check("not saved", me.history[1].family, nil)

-- rejections
setup(); me, bob = ns.char, ns.db.chars["Bob-Realm"]
local state = History.state(); local first = History.reject(1, "mail", "Kate", 2); History.reject(1, "mail", "Kate", 3); table.insert(bob.rejected, { id = 1, label = "mail", to = "Kate", weight = 10, time = 0 })
local function rejected(everyone, to) local r = History.record(everyone).rejected(1, { label = "mail", to = to }); return r and r.count .. "/" .. r.weight or nil end
check("mine rejected", rejected(false, "Kate"), "2/5"); check("rejected by all", rejected(true, "Kate"), "3/15"); check("only this one", rejected(true, "Bob"), nil); check("state changed", History.state() == state, false)
History.unreject(first); check("one taken back", rejected(false, "Kate"), "1/3")

-- on and off
setup(); entry(ns.char, 0, 1, "bank"); ns.char.carried[1] = 5; check("on", (History.recording()), true); check("one entry", select(2, History.recording()), 1)
History.setRecording(false); check("off", (History.recording()), false); check("no longer carried", next(ns.char.carried), nil); check("entry kept", select(2, History.recording()), 1)
state = History.state(); History.clear(); check("cleared", select(2, History.recording()), 0); check("changed as well", History.state() == state, false)

Test.done()
