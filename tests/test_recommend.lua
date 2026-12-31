-- /bb recommend, see "Recommending" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said = Test.check, Test.said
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
	ns = Test.load(); Sim.hover()
end
local function f(more)
	local t = { v = 1, quality = 1, type = "Trade Goods", subtype = "Cloth", equip = "", bind = "none", level = 1,
		required = 0, charLevel = 80, class = "MAGE", price = 5, stack = 20, owned = 1, usable = true }
	for k, v in pairs(more or {}) do t[k] = v end
	return t
end
local clock = 0
local function record(history, n, id, label, to, more, apart) -- each one an hour after the other
	for _ = 1, n do
		clock = clock + (apart or 3600)
		table.insert(history, { id = id, label = label, to = to, count = 1, time = clock, f = f(more) })
	end
end
local function other() ns.db.chars["Bob-Realm"] = { history = {} }; return ns.db.chars["Bob-Realm"].history end
local function recommend(word)
	Sim.messages = {}
	SlashCmdList.BAGBRAIN("rec " .. (word or ""))
	assert(Sim.run(function() return not ns.Recommend.active() end, 30), "did not finish")
	return table.concat(Sim.messages, "\n")
end

setup() -- nothing recorded: nothing to say
Sim.put(0, 1, 1); recommend(); check("nothing", said("No recommendations"), true)

setup() -- the history of the item itself
Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); recommend(); check("once", said("put into the bank (100%): you did this 1 of 1 times"), true)
record(ns.char.history, 1, 1, "bank"); recommend(); check("twice", said("put into the bank (100%): you did this 2 of 2 times"), true); check("nothing moved", Sim.stats.requests, 0)
record(ns.char.history, 2, 1, "sell"); recommend(); check("mixed: silent", said("No recommendations"), true)

setup() -- stored in the bank many times, then put up for auction or used in a profession
Sim.put(0, 1, 1); record(ns.char.history, 9, 1, "bank"); record(ns.char.history, 1, 1, "auction"); recommend(); check("auction: only counted", said("No recommendations for 1 item: 1 for auction."), true)
Sim.put(0, 2, 2); record(ns.char.history, 1, 2, "sell"); recommend(); check("the others are listed", said("1 recommendation for 2 items. The others: 1 for auction."), true)
setup(); Sim.put(0, 1, 1); record(ns.char.history, 9, 1, "bank"); record(ns.char.history, 2, 1, "craft"); recommend(); check("profession: only counted", said("No recommendations for 1 item: 1 for a profession."), true)
setup(); record(ns.char.history, 60, 1, "craft"); record(ns.char.history, 60, 2, "sell", nil, { quality = 0, type = "Miscellaneous", subtype = "Junk", stack = 1, price = 7 })
Sim.put(0, 1, 3); recommend("guess"); check("the model learns it, but does not say it", said("No recommendations for 1 item: 1 new."), true)

setup() -- other characters need more; mail names whom, never oneself
Sim.put(0, 1, 1); record(other(), 1, 1, "mail", "Kate"); recommend(); check("one of others", said("No recommendations"), true)
record(ns.db.chars["Bob-Realm"].history, 1, 1, "mail", "Kate"); recommend(); check("two of others", said("mail to Kate"), true)

setup() -- several stacks at one visit are one time
Sim.put(0, 1, 1); record(other(), 8, 1, "mail", "Kate", nil, 1); recommend(); check("one visit", said("No recommendations"), true)
record(ns.db.chars["Bob-Realm"].history, 3, 1, "mail", "Kate"); recommend(); check("four visits", said("your characters did this 4 of 4 times"), true)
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
Sim.put(0, 1, 2); record(ns.char.history, 3, 2, "trash"); recommend(); check("sell, not destroy", said("-> sell (100%): you destroyed it 3 of 3 times"), true)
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

setup() -- the model does not judge items whose history is not clear
record(ns.char.history, 40, 1, "bank"); record(ns.char.history, 40, 2, "sell", nil, { quality = 0, type = "Miscellaneous", subtype = "Junk", stack = 1, price = 7 })
record(other(), 1, 3, "keep"); Sim.put(0, 1, 3); recommend(); check("unclear", said("No recommendations for 1 item: 1 unclear."), true)
recommend("guess"); check("unclear, not guessed", said("No recommendations for 1 item: 1 unclear."), true)

setup() -- why there is nothing: every item is counted once, under one reason
for id, slot in pairs({ [1] = 1, [2] = 2, [3] = 3, [4] = 4, [5] = 5 }) do Sim.put(0, slot, id) end
Sim.put(0, 6, 1) -- a second stack
record(ns.char.history, 1, 1, "keep"); record(ns.char.history, 1, 2, "bank"); record(ns.char.history, 1, 2, "sell"); record(ns.char.history, 1, 4, "sell"); SlashCmdList.BAGBRAIN("b d silk always")
recommend(); check("reasons", said("No recommendations for 5 items: 1 with a rule, 1 kept, 1 protected, 1 unclear, 1 new."), true)
setup(); recommend(); check("empty bags", said("No recommendations, your bags are empty."), true)
setup(); Sim.put(0, 1, 1); record(other(), 3, 1, "mail", "Tester"); recommend(); check("arrived counts as kept", said("1 item: 1 kept."), true)

-- rejecting: ask(guess) returns the first recommendation and the summary
local function ask(guess)
	local first, summary
	ns.Recommend.start(guess, function(found, text) first, summary = found[1], text end)
	assert(Sim.run(function() return not ns.Recommend.active() end, 30))
	return first, summary
end
setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank")
ns.Recommend.reject((ask())); check("rejected: gone", ask(), nil); check("and says so", select(2, ask()), "No recommendations for 1 item: 1 rejected.")
record(ns.char.history, 2, 1, "bank"); check("two more are not enough", ask(), nil)
record(ns.char.history, 1, 1, "bank"); recommend(); check("comes back", said("put into the bank (80%): you did this 4 of 4 times, rejected once"), true)
ns.Recommend.reject((ask())); check("gone again", ask(), nil)
record(ns.char.history, 16, 1, "bank"); recommend(); check("takes longer each time", said("(80%): you did this 20 of 20 times, rejected 2 times"), true)

setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); record(other(), 30, 1, "bank")
ns.Recommend.reject((ask())); check("a strong habit of all as well", ask(), nil)
local tester = ns.char
ns.char = { history = {}, rules = {}, rejected = {} }; check("counts for all characters", ask(), nil)
ns.char = ns.db.chars["Bob-Realm"]; ns.char.rules, ns.char.rejected = {}, {}; check("not against the habit of another one", ask().label, "bank")
ns.char = tester

setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); ns.Recommend.reject((ask()))
record(ns.char.history, 4, 1, "sell"); check("speaks only against that action", ask().label, "sell")
setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "mail", "Kate"); ns.Recommend.reject((ask()))
record(ns.char.history, 4, 1, "mail", "Bob"); check("and that recipient", ask().to, "Bob")

setup(); Sim.put(0, 1, 2); record(ns.char.history, 1, 2, "trash"); ns.Recommend.reject((ask())); check("sell instead of destroy", ask(), nil)

setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); local undone = ask()
ns.Recommend.reject(undone); ns.Recommend.unreject(undone); check("undo", ask().label, "bank"); check("nothing left", #ns.char.rejected, 0)
ns.Recommend.reject((ask())); SlashCmdList.BAGBRAIN("history delete yes"); check("deleted with the history", #ns.char.rejected, 0)
setup(); Sim.put(0, 1, 1); record(ns.char.history, 1, 1, "bank"); SlashCmdList.BAGBRAIN("history off"); ns.Recommend.reject((ask())); check("also without recording", ask(), nil)

mailed("Kate", 60); ns.Recommend.reject((ask(true))); check("a guess", select(2, ask(true)), "No recommendations for 1 item: 1 rejected.")
check("not asked for a guess", select(2, ask()), "No recommendations for 1 item: 1 new.")

-- Ink and engineering parts have the same type; only the profession bags tell them apart.
-- Bolt and Pipe are for engineering, Red, Blue and Green Ink for inscription, Gear for neither.
local PARTS = { stack = 20, price = 5, type = "Trade Goods", subtype = "Parts" }
local function parts(engineering, ink)
	setup()
	for id, item in pairs({ [11] = { "Bolt", 128 }, [12] = { "Pipe", 128 }, [13] = { "Red Ink", 16 }, [14] = { "Blue Ink", 16 }, [15] = { "Green Ink", 16 }, [16] = { "Gear", 0 } }) do
		local d = { name = item[1], family = item[2] }
		for k, v in pairs(PARTS) do d[k] = v end
		Sim.defineItem(id, d)
	end
	record(other(), engineering, 11, "mail", "Engineer", PARTS); record(ns.db.chars["Bob-Realm"].history, ink, 13, "mail", "Scribe", PARTS)
end
parts(60, 8); Sim.put(0, 1, 14); recommend("guess"); check("ink to the scribe", said("Parts was mailed to Scribe 8 times"), true)
parts(8, 60); Sim.put(0, 1, 12); recommend("guess"); check("parts to the engineer", said("Parts was mailed to Engineer 8 times"), true)
parts(60, 0); Sim.put(0, 1, 14); recommend("guess"); check("ink not to the engineer", said("mail to"), false)
parts(60, 8); Sim.put(0, 1, 16); recommend("guess"); check("for no profession: as before", said("Parts was mailed to Engineer 60 times"), true)
setup(); record(other(), 60, 99, "mail", "Kate", PARTS); Sim.defineItem(14, { name = "Blue Ink", family = 16, stack = 20, price = 5, type = "Trade Goods", subtype = "Parts" })
Sim.put(0, 1, 14); recommend("guess"); check("unknown to the client: as before", said("Parts was mailed to Kate 60 times"), true)

parts(60, 0); record(ns.char.history, 60, 13, "bank", nil, PARTS) -- the model learns it, too
Sim.put(0, 1, 14); Sim.put(0, 2, 12); recommend("guess")
check("ink into the bank", table.concat(Sim.messages, "\n"):match("Blue Ink[^\n]*bank") ~= nil, true); check("a pipe in the mail", table.concat(Sim.messages, "\n"):match("Pipe[^\n]*mail to Engineer") ~= nil, true)

-- what the model has learned is used again
mailed("Kate", 60); local learned, new = 0, ns.Brain.new
ns.Brain.new = function(...) learned = learned + 1; return new(...) end
check("same guess", ask(true).to, "Kate"); check("not learned again", learned, 0)
Sim.put(0, 2, 1); UseContainerItem(0, 2); check("one more entry", #ns.char.history, 61); ask(true); check("changes little", learned, 0)
Sim.put(0, 3, 2); Sim.put(0, 4, 5); UseContainerItem(0, 3); UseContainerItem(0, 4); ask(true); check("many do", learned, 1)
ask(true); check("only once", learned, 1)
SlashCmdList.BAGBRAIN("history delete yes"); ask(true); check("deleted: forgotten", learned, 2)

-- the last list is right until something it was made from has changed
local list, text -- of the last answer
local function answer(found, summary) list, text = found, summary end
local function get(guess) list = nil; ns.Recommend.get(guess or false, answer); Sim.run(function() return not ns.Recommend.active() end, 30); return list end
local function same(name, want, guess) local before = list; check(name, get(guess) == before, want) end
local function put(slot, id, count) Sim.put(0, slot, id, count); Sim.fire("BAG_UPDATE", 0) end
setup(); put(1, 1, 5); record(ns.char.history, 1, 1, "bank"); get(); check("a list", list[1].label, "bank"); same("nothing changed", true)
put(1); put(9, 1, 5); same("somewhere else", true); put(9, 1, 6); same("one more", false); same("and then", true); put(2, 2); same("another item", false)
SlashCmdList.BAGBRAIN("r a never item=2"); same("a rule", false); same("still there", true); SlashCmdList.BAGBRAIN("r r 1"); same("removed", false)
ns.Recommend.reject(list[1]); ns.Recommend.unreject(list[1]); same("undone", true); ns.Recommend.reject(list[1]); same("rejected", false); check("gone", #list, 0)
same("with guesses", false, true); same("again", true, true); same("without", false)
Sim.openMerchant(); UseContainerItem(0, 2); Sim.run(function() return Sim.inFlight() == 0 end); put(2, 2); same("sold by hand, and bought another", false); check("counts", list[1].label, "sell")
SlashCmdList.BAGBRAIN("history delete yes"); same("history deleted", false); check("nothing to say", #list, 0); check("why", text, "No recommendations for 2 items: 2 new.")
list = nil; ns.Recommend.start(false, answer); Sim.step(); Sim.step(); check("start always looks", list ~= nil, true)

-- also what is protected now, and which recommendations were rejected, not only how many
setup(); put(1, 2); record(ns.char.history, 1, 2, "mail", "Kate"); get(); check("a sword to mail", list[1].to, "Kate"); Sim.put(0, 1, 2, 1, nil, ITEM_SOULBOUND); same("bound meanwhile", false); check("stays", text, "No recommendations for 1 item: 1 protected."); same("still bound", true)
setup(); put(1, 1); record(ns.char.history, 1, 1, "bank"); get(); local info = GetContainerItemQuestInfo; GetContainerItemQuestInfo = function() return nil, 77 end; same("a quest needs it", false); check("stays as well", #list, 0); GetContainerItemQuestInfo = info
setup(); put(1, 1); put(2, 2); record(ns.char.history, 1, 1, "bank"); record(ns.char.history, 1, 2, "bank"); get(); local one, two = list[1], list[2]; ns.Recommend.reject(one); get(); check("one left", #list, 1)
ns.Recommend.unreject(one); ns.Recommend.reject(two); same("the other one instead", false); check("only the first", #list .. " " .. list[1].id, "1 " .. one.id)

-- while it is shown only the bags count
check("quiet", ns.Recommend.bagsChanged(), false); Sim.fire("BAG_UPDATE", 0); check("only sorted", ns.Recommend.bagsChanged(), false); put(3, 3); check("bags changed", ns.Recommend.bagsChanged(), true)
get(); check("seen", ns.Recommend.bagsChanged(), false); SlashCmdList.BAGBRAIN("r a never item=2"); check("not the rules", ns.Recommend.bagsChanged(), false)

-- what changes while the model is learning counts, and who asks then waits
local function learning()
	setup(); Sim.put(0, 1, 3); list = nil
	record(other(), 60, 1, "mail", "Kate"); record(ns.char.history, 60, 2, "sell", nil, { quality = 0, type = "Miscellaneous", subtype = "Junk", stack = 1, price = 7 })
end
learning(); ns.Recommend.start(true, answer); Sim.step(); check("learning", ns.Recommend.active(), true); Sim.put(0, 1, 5); Sim.put(0, 2, 1); Sim.fire("BAG_UPDATE", 0)
check("no answer yet", list, nil); Sim.run(function() return not ns.Recommend.active() end, 30); check("the bags as they are now", text:find("for 2 items") ~= nil, true); check("cloth", list[1].id, 1)
learning(); SlashCmdList.BAGBRAIN("rec guess"); Sim.step(); Sim.messages = {}; ns.Recommend.get(false, answer); ns.Recommend.get(true, answer)
check("waits for the command", list, nil); check("without a word", #Sim.messages, 0); Sim.run(function() return not ns.Recommend.active() end, 30)
check("the command has answered", said("These are only suggestions"), true); check("then the other one, as asked last", list[1].line:find("^guess") ~= nil, true)

learning(); local first; ns.Recommend.start(true, function() first = true end); Sim.step(); ns.Recommend.start(false, answer); Sim.run(function() return not ns.Recommend.active() end, 30)
check("asked again: only the last answer", first, nil); check("without guessing", text, "No recommendations for 1 item: 1 new.")

setup() -- too little history for the model
record(ns.char.history, 40, 1, "bank"); Sim.put(0, 1, 3); recommend("g"); check("too few", said("40 of 50 entries"), true)

setup() -- the model learns over several frames
record(ns.char.history, 80, 1, "bank"); Sim.put(0, 1, 3); SlashCmdList.BAGBRAIN("rec guess"); Sim.step(); check("not at once", ns.Recommend.active(), true)
SlashCmdList.BAGBRAIN("rec"); check("busy", said("Still thinking"), true); assert(Sim.run(function() return not ns.Recommend.active() end, 30))

setup() -- r is still rule
Sim.messages = {}; SlashCmdList.BAGBRAIN("r l"); check("r = rule", said("There are no rules"), true)

-- Learning takes many frames. What depends on the slot of an item is read before that.
for _, moves in ipairs({ false, true }) do
	setup(); Sim.latency = 0.1; record(ns.char.history, 200, 1, "mail", "Kate"); Sim.put(0, 3, 4); Sim.put(0, 5, 3); Sim.messages = {}; SlashCmdList.BAGBRAIN("rec guess")
	if moves then Sim.put(0, 5); Sim.put(0, 3, 3); Sim.put(0, 5, 4); Sim.fire("BAG_UPDATE", 0) end -- as if sorted
	assert(ns.Recommend.active(), "too fast"); assert(Sim.run(function() return not ns.Recommend.active() end, 60))
	local name = moves and "sorted meanwhile: " or "not sorted: "; check(name .. "nothing for the quest item", said("[Letter]"), false); check(name .. "but for the other", said("[Silk]|h|r -> mail to Kate"), true)
end

-- An item that has become part of an equipment set is protected, also in a list that is shown.
setup(); Sim.put(0, 1, 2); record(ns.char.history, 3, 2, "sell"); local shown
local function get() shown = nil; ns.Recommend.get(false, function(list, text) shown = #list .. " " .. text end); assert(Sim.run(function() return shown end, 30)); return shown end
check("suggested", get():sub(1, 1), "1"); check("the same again", get():sub(1, 1), "1")
Sim.sets = { { name = "PvP", items = { [16] = 2 } } }; Sim.fire("EQUIPMENT_SETS_CHANGED"); check("noticed", ns.Recommend.bagsChanged(), true); check("now protected", get(), "0 No recommendations for 1 item: 1 protected.")
Sim.sets = { { name = "PvP", items = { [16] = 2, [17] = 77 } } }; Sim.fire("EQUIPMENT_SETS_CHANGED"); check("something else in the set", ns.Recommend.bagsChanged(), false)
Sim.sets = {}; check("allowed again", get():sub(1, 1), "1")

-- Herbs are milled five at a time: only the rest goes into the bank.
local function herbs(n) Sim.put(0, 1, 21, math.min(n, 20)); Sim.put(0, 2, n > 20 and 21 or nil, n - 20); return ask() end
local function done(history, label, count, owned, to) record(history, 1, 21, label, to, { owned = owned }); history[#history].count = count end
local function field() setup(); Sim.defineItem(21, { name = "Herb", stack = 20, family = 32 }) end
field(); done(ns.char.history, "bank", 3, 0)
check("a rest", herbs(4).label, "bank"); check("enough to mill", herbs(5), nil); check("says why", select(2, herbs(5)), "No recommendations for 1 item: 1 unclear."); check("the sum of the stacks counts", herbs(23), nil)
done(ns.char.history, "craft", 40, 43); check("milled: to be milled again", select(2, herbs(40)), "No recommendations for 1 item: 1 for a profession."); check("the rest still goes into the bank", herbs(3).label, "bank")
field(); done(ns.char.history, "bank", 3, 20); check("many carried, few deposited", herbs(20).label, "bank")
field(); done(ns.char.history, "mail", 20, 40, "Kate"); check("mail: a rest as well", herbs(2).to, "Kate"); check("and many", herbs(30).to, "Kate")
field(); done(ns.char.history, "bank", 30, 0); done(ns.char.history, "bank", 3, 0); ns.Recommend.reject(herbs(30)); check("rejected with many", herbs(30), nil); check("not for a rest", herbs(3).label, "bank")
ns.Recommend.reject(herbs(3)); check("rejected as well", herbs(3), nil)
field(); done(ns.char.history, "bank", 3, 0); table.insert(ns.char.rejected, { id = 21, label = "bank", weight = 1, time = 0 }); check("rejected before the number was saved", herbs(3).label, "bank")
setup(); record(ns.char.history, 1, 1, "bank"); Sim.put(0, 1, 1, 20); check("no herb: the number does not matter", ask().label, "bank")

Test.done()
