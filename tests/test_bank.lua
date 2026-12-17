-- Bank, see "Bank" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns, history
local HERB = 32
local function setup(db)
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = db
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade", price = 1 })
	Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon", price = 9 })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = HERB, type = "Trade" })
	Sim.defineItem(4, { name = "Potion", stack = 20, type = "Potion", price = 1 })
	Sim.defineItem(5, { name = "Letter", quest = true, type = "Trade", price = 1 })
	Sim.defineItem(6, { name = "Bound", type = "Trade", bind = ITEM_SOULBOUND, price = 1 })
	Sim.defineItem(6948, { name = "Hearthstone", type = "Trade", bind = ITEM_SOULBOUND, price = 1 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.setBag(5, 4, HERB)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = 2 })
	ns = Sim.load("BagBrAIn", "BagBrAIn"); history = ns.char.history
end
-- The rules in these tests are permanent unless the text says once.
local function bb(text)
	Sim.messages = {}
	local place = text:match("^bank ") or text:match("^guild ") or text:match("^vendor ") or text:match("^mail ")
	SlashCmdList.BAGBRAIN(place and not text:find(" once$") and text .. " always" or text)
end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function link(id) return (select(2, GetItemInfo(id))) end
local function busy() return ns.Visit.active() or ns.Transfer.busy() or ns.Vendor.busy() or ns.Mail.busy() or ns.Sort.active() or Sim.inFlight() > 0 end
local function finish() assert(Sim.run(function() return not busy() end)) end
local function row(bag, n)
	local t = {}
	for slot = 1, n do local id, count = Sim.get(bag, slot); t[slot] = id and id .. "x" .. count or "-" end
	return table.concat(t, " ")
end
local function clean() return Sim.stats.rejected + Sim.stats.busy end
local function visit() Sim.messages = {}; Sim.openBank(); finish(); Sim.closeBank() end

setup() -- without rules a visit does nothing
Sim.put(0, 1, 1, 5); visit(); check("no rules, no requests", Sim.stats.requests, 0); check("silent", #Sim.messages, 0)

setup() -- specified anywhere, carried out at every visit
bb("bank deposit " .. link(1)); check("away from the bank", said("bank item="), true); check("nothing yet", Sim.stats.requests, 0)
Sim.put(0, 1, 1, 5); visit(); check("first visit", row(0, 1) .. " " .. row(-1, 1), "- 1x5"); check("report", said("Deposited " .. link(1) .. " x5"), true)
Sim.put(0, 3, 1, 7); visit(); check("second visit", row(-1, 1), "1x12"); check("by rule: not recorded", #history, 0)
visit(); check("nothing to do: silent", #Sim.messages, 0)
local db = BagBrAInDB; setup(db); Sim.put(0, 1, 1, 5); visit(); check("after a reload", row(-1, 1), "1x5")

setup() -- at the bank: carried out at once
Sim.put(0, 1, 1, 5); Sim.openBank(); finish(); bb("bank deposit " .. link(1)); finish(); check("at once", row(-1, 1), "1x5")

setup() -- all but a number
bb("bank deposit " .. link(1) .. " keep 20"); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 20); Sim.put(0, 3, 1, 10)
visit(); check("twenty stay", GetItemCount(1), 20); check("thirty go", said("x30"), true)
Sim.put(0, 1, nil); Sim.put(0, 2, nil); Sim.put(0, 3, nil); visit(); check("does not fetch", GetItemCount(1), 0)

setup() -- always carry a number
bb("bank withdraw " .. link(4) .. " 20"); Sim.put(0, 1, 4, 6); Sim.put(-1, 1, 4, 10); Sim.put(-1, 2, 4, 20); visit(); check("filled up", row(0, 2), "4x20 -")
Sim.put(0, 5, 4, 12); visit(); check("surplus goes back", GetItemCount(4), 20); local n = Sim.stats.requests; visit(); check("exactly right", Sim.stats.requests, n)
check("silent", #Sim.messages, 0); Sim.put(0, 1, nil); Sim.put(0, 5, nil); for slot = 1, 28 do Sim.put(-1, slot, nil) end; Sim.put(-1, 1, 4, 3); visit(); check("what there is", GetItemCount(4), 3); visit(); check("no complaint every time", #Sim.messages, 0)

setup() -- a new command for the same item replaces the old one and comes first
bb("rule add never type=Trade"); bb("bank deposit " .. link(1)); bb("bank withdraw " .. link(1) .. " 5"); check("says so", said("Replaced: bank item="), true)
check("two rules", #ns.char.rules, 2); check("first", ns.Rules.text(ns.char.rules[1]), "stock 5 item=" .. link(1))

setup() -- rules for groups; protected items stay, stacks are filled first
bb("rule add never item=3"); bb("rule add bank type=Trade")
Sim.put(0, 1, 1, 15); Sim.put(0, 2, 2); Sim.put(0, 3, 3, 5); Sim.put(0, 4, 5); Sim.put(0, 5, 6948); Sim.put(0, 6, 1, 20); Sim.put(-1, 3, 1, 12); visit()
check("bags", row(0, 6), "- 2x1 3x5 5x1 6948x1 -"); check("bank", row(-1, 4), "1x20 1x7 1x20 -"); check("clean", clean(), 0)
bb("bank deposit " .. link(6948)); check("tells why not", said("protected: hearthstone"), true)
Sim.equipped = { [16] = 2 }; bb("bank deposit " .. link(2)); check("worn", said("protected: equipped"), true); visit(); check("worn stays", Sim.get(0, 2), 2)

setup() -- different items at the same time; sorting waits for it
bb("rule add bank quality>=0"); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); Sim.put(0, 3, 3, 5); Sim.put(0, 4, 4, 5); Sim.put(0, 5, 4, 5)
Sim.openBank(); Sim.run(ns.Transfer.busy); check("four at once", Sim.inFlight(), 4); bb("sort"); finish()
check("herb bag", row(5, 1), "3x5"); check("bags empty", row(0, 5), "- - - - -"); check("sorted afterwards", row(-1, 4), "2x1 4x10 1x5 -"); check("clean", clean(), 0)

setup() -- a sort that is under way is finished first; the cursor is left alone
bb("bank deposit " .. link(1)); Sim.put(0, 5, 1, 5); Sim.put(0, 7, 2); bb("sort"); Sim.openBank(); finish(); check("both", row(0, 2) .. " " .. row(-1, 1), "2x1 - 1x5"); Sim.closeBank()
Sim.put(0, 5, 1, 5); PickupContainerItem(0, 1); Sim.openBank(); check("waits", Sim.run(function() return not busy() end, 3), false); check("held", CursorHasItem(), 1); ClearCursor(); finish(); check("then goes on", row(-1, 1), "1x10")

setup() -- a full bank and full bags
bb("rule add bank quality>=0"); for slot = 1, 28 do Sim.put(-1, slot, 2) end; for slot = 1, 4 do Sim.put(5, slot, 3, 20) end
Sim.put(-1, 7, 1, 15); Sim.put(0, 1, 1, 12); Sim.put(0, 2, 4, 3); visit()
check("filled", row(0, 2), "1x7 4x3"); check("cloth", said(link(1) .. ": the bank is full"), true); check("potion", said(link(4) .. ": the bank is full"), true)
setup(); bb("bank withdraw " .. link(1) .. " 5"); for slot = 1, 12 do Sim.put(0, slot, 2) end; Sim.put(-1, 1, 1, 5); visit(); check("bags full", said("your bags are full"), true)

setup() -- closing, stopping, refusing
local function many() bb("rule add bank quality>=0"); for slot = 1, 3 do Sim.put(0, slot, 1, 20) end; Sim.put(0, 4, 4, 3); Sim.openBank(); Sim.run(ns.Transfer.busy) end
many(); Sim.closeBank(); check("closed", said("the bank was closed"), true); check("over", ns.Transfer.busy() or ns.Visit.active(), false)
setup(); many(); Sim.fire("GUILDBANKFRAME_CLOSED"); check("not the guild bank", ns.Transfer.busy(), true); bb("stop"); finish(); check("stopped", said("as you asked"), true); check("one each", Sim.get(0, 2) and not Sim.get(0, 4), true); check("stays stopped", said("Not sorting"), false)
setup(); Sim.onRequest = function(id) return id == 1 end; many(); finish(); check("refused", said(link(1) .. ": the server did not confirm"), true); check("other one moved", Sim.get(0, 4), nil)
setup(); bb("bank deposit " .. link(1)); Sim.put(0, 1, 1); Sim.openBank(); Sim.closeBank(); finish(); check("closed at once", Sim.stats.requests, 0)

setup() -- by rule and by hand in one visit: only the part by hand is recorded
bb("bank deposit " .. link(1)); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 4, 5); Sim.openBank(); finish()
PickupContainerItem(0, 2); PickupContainerItem(-1, 9); finish(); Sim.closeBank(); check("one entry", #history, 1); check("the potions", history[1].id, 4)

setup() -- usage
bb("bank deposit xyz"); check("unknown name", said("No item found") and #ns.char.rules, 0)
for _, text in ipairs({ "bank", "bank deposit", "bank withdraw " .. link(1), "bank deposit " .. link(1) .. " 5", "bank deposit " .. link(1) .. " tab 2", "bank deposit " .. link(1) .. link(2), "bank withdraw " .. link(1) .. " 5 keep 3" }) do
	bb(text); check("usage: " .. text, said("/bb bank withdraw <item link>"), true); check("no rule", #ns.char.rules, 0)
end

-- Random: nothing lost, nothing refused, everything where the rules want it.
math.randomseed(3)
for round = 1, 300 do
	setup()
	if round % 3 == 0 then Sim.updateDelay = 0.1 end
	Sim.setBag(1, 4, HERB)
	bb("bank withdraw " .. link(4) .. " 10"); bb("rule add bank type=Trade")
	local fill = math.random()
	for _, bag in ipairs({ 0, 1, -1, 5 }) do
		for slot = 1, ({ [0] = 12, [1] = 4, [-1] = 28, [5] = 4 })[bag] do
			local id = (bag == 1 or bag == 5) and 3 or math.random(4)
			if math.random() < fill then Sim.put(bag, slot, id, id == 2 and 1 or math.random(20)) end
		end
	end
	local before = Sim.totals()
	visit()
	if not said("full") and (GetItemCount(4) ~= math.min(10, before[4] or 0) or GetItemCount(1) + GetItemCount(3) > 0) then error("round " .. round .. ": wrong result") end
	local after = Sim.totals()
	for id = 1, 4 do if before[id] ~= after[id] then error("round " .. round .. ": item " .. id .. " changed") end end
	if clean() > 0 then error("round " .. round .. ": rejected or busy") end
	if #history > 0 then error("round " .. round .. ": recorded") end
	passed = passed + 1
end
setup() -- once: the second visit leaves the item alone
bb("bank deposit " .. link(1) .. " keep 5 once"); check("text", ns.Rules.text(ns.char.rules[1]), "bank keep 5 item=" .. link(1) .. " once")
visit(); check("no item yet: waits", #ns.char.rules, 1); check("silent", #Sim.messages, 0)
Sim.put(0, 1, 1, 12); visit(); check("deposited", row(-1, 1) .. " " .. row(0, 1), "1x7 1x5"); check("removed", #ns.char.rules, 0); check("says so", said("rule removed"), true)
Sim.put(0, 2, 1, 9); visit(); check("not again", row(0, 2), "1x5 1x9")

setup() -- once in front of a permanent rule, which must not act at the same visit
bb("bank deposit " .. link(1)); bb("bank withdraw " .. link(1) .. " 8 once"); check("both", #ns.char.rules, 2)
Sim.put(-1, 1, 1, 20); visit(); check("fetched", row(0, 1), "1x8"); check("permanent left", #ns.char.rules == 1 and ns.char.rules[1].action, "bank")
visit(); check("permanent again", row(0, 1) .. " " .. row(-1, 1), "- 1x20")
bb("bank deposit " .. link(1) .. " once"); bb("bank deposit " .. link(1) .. " keep 3 once"); check("once replaces once", #ns.char.rules, 2)
bb("bank deposit " .. link(1)); check("permanent replaces both", #ns.char.rules, 1)

setup() -- once and the bank is closed in between: goes on at the next visit
bb("bank deposit " .. link(1) .. " once"); for slot = 1, 3 do Sim.put(0, slot, 1, 20) end
Sim.openBank(); Sim.run(function() return Sim.get(-1, 1) end); Sim.step(); Sim.closeBank(); finish(); check("stays", #ns.char.rules, 1)
visit(); check("rest", GetItemCount(1), 0); check("then removed", #ns.char.rules, 0)

setup() -- withdrawing once takes out so many pieces, whatever is in the bags already
Sim.put(0, 1, 1, 8); Sim.put(-1, 1, 1, 20); Sim.put(-1, 2, 1, 20); bb("bank withdraw " .. link(1) .. " 25 once"); check("take", ns.Rules.text(ns.char.rules[1]), "take 25 item=" .. link(1) .. " once")
visit(); check("25 more", GetItemCount(1), 33); check("take: done", #ns.char.rules, 0); visit(); check("take: not again", GetItemCount(1), 33)
bb("bank withdraw " .. link(1) .. " 99 once"); visit(); check("fewer there: all", GetItemCount(1), 48); check("fewer there: done", #ns.char.rules, 0)
bb("bank withdraw " .. link(1) .. " 5 once"); visit(); check("none there: waits", #ns.char.rules, 1); Sim.put(-1, 1, 1, 9); visit(); check("then takes", GetItemCount(1), 53); check("then done", #ns.char.rules, 0)

setup() -- in front of a permanent deposit; without a number one piece that does not stack
bb("bank deposit " .. link(2)); Sim.put(-1, 1, 2); Sim.put(-1, 2, 2, 1, "9:0:0:0:0:0:0"); SlashCmdList.BAGBRAIN("bank withdraw " .. link(2)); visit()
check("one sword", GetItemCount(2), 1); visit(); check("back again", GetItemCount(2), 0)
SlashCmdList.BAGBRAIN("bank withdraw " .. link(1)); check("stackable needs a number", #ns.char.rules, 1)

setup() -- interrupted, bags full: the rest at the next visit, 45 in total
for slot = 1, 5 do Sim.put(-1, slot, 1, 20) end; bb("bank withdraw " .. link(1) .. " 45 once")
Sim.openBank(); Sim.run(function() return GetItemCount(1) > 0 end); Sim.step(); Sim.closeBank(); finish(); check("take: stays", #ns.char.rules, 1); visit(); check("45 in total", GetItemCount(1), 45); check("take: then done", #ns.char.rules, 0)

setup() -- without a word it is once; always and once together are a mistake
SlashCmdList.BAGBRAIN("bank deposit " .. link(1)); check("default is once", ns.char.rules[1].once, true)
SlashCmdList.BAGBRAIN("bank deposit " .. link(1) .. " keep 2 always"); check("always", #ns.char.rules == 1 and ns.char.rules[1].once, nil)
Sim.put(0, 1, 1, 5); visit(); visit(); check("always stays", #ns.char.rules, 1)
SlashCmdList.BAGBRAIN("bank deposit " .. link(2) .. " once always"); check("both words", #ns.char.rules, 1)

setup() -- a number of pieces, also if they are not all the same, over several visits
bb("bank deposit " .. link(1) .. " 25 once"); check("number in the text", ns.Rules.text(ns.char.rules[1]), "bank 25 item=" .. link(1) .. " once")
for slot = 1, 2 do Sim.put(0, slot, 1, 20) end; visit(); check("25 of 40", GetItemCount(1), 15); check("number: done", #ns.char.rules, 0)
bb("bank deposit " .. link(1) .. " 30 once"); visit(); check("fewer than asked: all", GetItemCount(1), 0); check("fewer: done", #ns.char.rules, 0)
bb("bank deposit " .. link(1) .. " 30 once"); for slot = 1, 3 do Sim.put(0, slot, 1, 20) end
Sim.openBank(); Sim.run(function() return GetItemCount(1) < 60 end); Sim.step(); Sim.closeBank(); finish(); visit(); check("interrupted: 30 in total", GetItemCount(1), 30); check("interrupted: done", #ns.char.rules, 0)
for _, text in ipairs({ " 0 once", " 5 always", " 5 keep 5 once" }) do SlashCmdList.BAGBRAIN("bank deposit " .. link(1) .. text); check("usage" .. text, #ns.char.rules, 0) end

setup() -- withdrawing leaves one slot free, also with several items on their way at once
for slot = 1, 9 do Sim.put(0, slot, 2) end
for slot, id in ipairs({ 1, 4 }) do for k = 0, 2 do Sim.put(-1, slot + 2 * k, id, 20) end; bb("bank withdraw " .. link(id) .. " 60 once") end
visit(); check("one slot free", (GetContainerNumFreeSlots(0)), 1); check("the others used", GetItemCount(1) + GetItemCount(4), 40); check("says why", said("one slot is kept free"), true); check("free slot: stay", #ns.char.rules, 2)
for slot = 1, 9 do Sim.put(0, slot) end; visit(); check("rest when there is room", GetItemCount(1) + GetItemCount(4), 120); check("free slot: done", #ns.char.rules, 0)

setup() -- the last free slot: existing stacks are still filled, a herb bag may become full
for slot = 1, 10 do Sim.put(0, slot, 2) end; Sim.put(0, 11, 1, 12); Sim.put(-1, 1, 1, 20); bb("bank withdraw " .. link(1) .. " 20 once"); visit()
check("filled up", row(0, 12):sub(-6), "1x20 -"); check("twelve left", row(-1, 1), "1x12")
Sim.setBag(1, 1, HERB); Sim.put(-1, 2, 3, 5); bb("bank withdraw " .. link(3) .. " 5 once"); visit(); check("herb bag full", row(1, 1), "3x5")

setup() -- reserve: a constant number in the bank, from both sides
local function stock(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end
local function banked(id) return (Sim.totals()[id] or 0) - GetItemCount(id) end
stock("bank reserve " .. link(1) .. " 30"); check("stock", ns.Rules.text(ns.char.rules[1]), "reserve 30 item=" .. link(1)); check("permanent", ns.char.rules[1].once, nil)
for slot = 1, 2 do Sim.put(0, slot, 1, 20) end; visit(); check("reserve: filled", banked(1), 30); check("reserve: rest stays", GetItemCount(1), 10)
visit(); check("reserve: right, silent", #Sim.messages, 0)
Sim.put(-1, 9, 1, 15); visit(); check("reserve: too many", banked(1), 30); check("reserve: in the bags", GetItemCount(1), 25)
for slot = 1, 28 do Sim.put(-1, slot) end; visit(); check("reserve: all there is", banked(1), 25); Sim.put(0, 1, 1, 20); visit(); check("reserve: later the rest", banked(1), 30); check("reserve: fifteen stay", GetItemCount(1), 15); check("reserve: not recorded", #history, 0)
bb("bank withdraw " .. link(1) .. " 5 once"); visit(); check("reserve: once goes first", GetItemCount(1), 20); visit(); check("reserve: applies again", banked(1), 30)

setup() -- reserve: protected items stay, one slot stays free, as a rule for a group, mistakes
Sim.equipped = { [16] = 2 }; Sim.put(0, 1, 2); stock("b r " .. link(2) .. " 1"); visit(); check("reserve: protected", GetItemCount(2), 1)
Sim.equipped = {}; for slot = 1, 11 do Sim.put(0, slot, 4, 20) end; stock("bank reserve " .. link(1) .. " 5"); Sim.put(-1, 1, 1, 20); visit(); check("reserve: free slot", (GetContainerNumFreeSlots(0)), 1)
setup(); bb("rule add reserve 10 type=Trade"); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 3, 20); visit(); check("reserve: each kind", banked(1) + banked(3) * 100, 1010)
setup(); for _, text in ipairs({ "bank reserve " .. link(1), "bank reserve " .. link(1) .. " 0", "bank reserve " .. link(1) .. " 5 keep 2", "rule add reserve type=Trade" }) do stock(text); check("stock mistake", #ns.char.rules, 0) end

setup() -- stock: a constant number in the bags
stock("b s " .. link(1) .. " 20"); check("stock", ns.Rules.text(ns.char.rules[1]), "stock 20 item=" .. link(1)); check("stock permanent", ns.char.rules[1].once, nil)
Sim.put(-1, 1, 1, 20); Sim.put(-1, 2, 1, 20); Sim.put(0, 1, 1, 5); visit(); check("too few", GetItemCount(1), 20)
Sim.put(0, 2, 1, 13); visit(); check("too many", GetItemCount(1), 20); visit(); check("right: silent", #Sim.messages, 0); check("stock stays", #ns.char.rules, 1)
bb("bank withdraw " .. link(1) .. " 7"); check("withdraw always is the same", ns.Rules.text(ns.char.rules[1]), "stock 7 item=" .. link(1))
setup(); stock("bank stock " .. link(1)); bb("rule add stock type=Trade"); check("needs a number", #ns.char.rules, 0); bb("rule add stock 5 type=Trade"); check("as a rule", ns.char.rules[1].action .. ns.char.rules[1].keep, "keep5")
setup({ rules = { { action = "stock", keep = 5, conditions = { { "item", "=", 1 } } } } }); check("from the test version", ns.Rules.all()[1].rule.action, "keep")

setup() -- stock does not put away protected items, but still fetches them
Sim.sets = { { name = "Fire", items = { [16] = 2 } } }; for slot = 1, 3 do Sim.put(0, slot, 2) end
stock("bank stock " .. link(2) .. " 1"); check("stock: told at once", said("equipment set"), true); visit(); check("stock: set stays", GetItemCount(2), 3)
for slot = 1, 3 do Sim.put(0, slot) end; Sim.put(-1, 1, 2); visit(); check("stock: set fetched", GetItemCount(2), 1)
Sim.sets = {}; Sim.put(0, 5, 2); visit(); check("stock: no set, put away", GetItemCount(2), 1)

print(passed .. " checks passed")
