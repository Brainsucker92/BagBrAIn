-- Rules, vendor and the recording of the player's choices, see docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns, history
local function load() ns = Sim.load("BagBrAIn", "BagBrAIn"); history = ns.char.history end
local function setup(db)
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = db
	Sim.defineItem(1, { name = "Rat Tail", quality = 0, price = 5, stack = 5 })
	Sim.defineItem(2, { name = "Linen Cloth", stack = 20, price = 2, type = "Trade Goods", subtype = "Cloth", level = 5 })
	Sim.defineItem(3, { name = "Old Sword", quality = 2, price = 12000, type = "Weapon", level = 20, bind = ITEM_BIND_ON_EQUIP })
	Sim.defineItem(4, { name = "Worthless", quality = 0 })
	Sim.defineItem(5, { name = "Letter", quality = 0, price = 1, quest = true })
	Sim.defineItem(6, { name = "Potion", stack = 20, price = 10, red = true })
	Sim.defineItem(6948, { name = "Hearthstone", quality = 1, price = 1, bind = ITEM_SOULBOUND })
	Sim.setBag(0, 16)
	load()
end
local function bb(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function settle(seconds) local stop = Sim.now + (seconds or 1); Sim.run(function() return Sim.now >= stop end) end
local function link(id) return (select(2, GetItemInfo(id))) end
local function last() return history[#history] or {} end

-- rules ---------------------------------------------------------------------
setup()
local function parse(text) local rule, problem = ns.Rules.parse(text); return rule and ns.Rules.text(rule) or problem end
check("no rules at first", #ns.db.rules, 0)
check("no rules for selling", parse("sell quality=grey"):find("/bb vendor sell", 1, true) ~= nil, true)
check("link", parse("keep 20 item=" .. link(6)), "keep 20 item=" .. link(6))
check("quotes, operators", parse('bank type="Trade Goods" quality <= green level<100 price>=1g20s'), 'bank type="trade goods" quality<=green level<100 price>=12000c')
check("mail", parse("mail Bankalt subtype=Cloth"), "mail Bankalt subtype=cloth")
check("never", parse("never name~sword"), "never name=sword")
for _, bad in ipairs({ "", "burn quality=grey", "bank", "mail type=Cloth", "bank colour=red", "bank quality=shiny", "bank type<Armor",
	"bank price=1x", "bank bind=tight", 'bank name=""', "bank quality=grey nonsense", "bank level=" }) do
	check("rejected: " .. bad, (ns.Rules.parse(bad)), nil)
end

setup() -- each condition, first match wins
Sim.put(0, 1, 3)
local function found(text)
	ns.db.rules = { (assert(ns.Rules.parse(text))) }
	local info = ns.Items.read(0, 1)
	return ns.Rules.find(info, 0, 1, {}) == 1
end
for _, yes in ipairs({ "item=3", "quality=green", "quality>white", "type=weapon", "level=20", "level>=20", "name=SWORD", "bind=equip", "price=1g20s", "quality=2 level<21" }) do
	check(yes, found("bank " .. yes), true)
end
for _, no in ipairs({ "item=2", "quality<green", "type=armor", "level>20", "name=axe", "bind=soulbound", "price<1g", "quality=2 level>21" }) do
	check(no, found("bank " .. no), false)
end

setup() -- commands; the list is saved
bb("rule add bank quality=grey"); bb("rule add keep name=rat"); check("appended", #ns.db.rules, 2)
bb("rule move 2 1"); check("moved", ns.db.rules[1].action, "keep")
bb("rule add mail Bob item=2"); check("not yet", said("cannot carry out mail"), true)
bb("rule remove 9"); check("unknown number", said("no rule 9"), true); check("still three", #ns.db.rules, 3)
local db = BagBrAInDB; setup(db); check("saved list", #ns.db.rules, 3)
bb("rule remove 1"); bb("rule remove 1"); bb("rule remove 1"); db = BagBrAInDB
setup(db); check("saved", #ns.db.rules, 0); bb("rule list"); check("says so", said("no rules"), true)
for _, text in ipairs({ "", "rule", "rule preview", "rule move", "rule move 1", "rule remove", "rule add", "history", "stop", "button" }) do bb(text); check("answer: " .. text, #Sim.messages > 0 or text == "button", true) end

setup() -- preview acts on nothing
Sim.put(0, 1, 1, 3); Sim.put(0, 2, 5); bb("rule add mail Bob quality=grey"); bb("rule preview")
check("lists match", said("[Rat Tail]|h|r x3"), true); check("names protection", said("protected: quest item"), true)
check("nothing done", Sim.stats.requests, 0); check("cursor", CursorHasItem(), nil)

-- vendor --------------------------------------------------------------------
local function sell(id) bb("vendor sell " .. link(id)) end

setup() -- nothing is sold by itself
for slot = 1, 5 do Sim.put(0, slot, slot) end
Sim.openMerchant(); settle(3); check("nothing sold", Sim.stats.requests, 0)

setup() -- all stacks of the named item, nothing else
Sim.put(0, 1, 1, 3); Sim.put(0, 2, 2, 7); Sim.put(0, 5, 1, 5)
sell(1); settle(); check("no vendor", said("Open a vendor"), true); check("not used", Sim.stats.requests, 0)
Sim.openMerchant(); sell(1); Sim.step(); check("not reported before the answer", #Sim.messages, 0); settle()
check("money", Sim.money, 40); check("report", said("Earned 40c"), true); check("item named", said("[Rat Tail]"), true); check("cloth kept", Sim.get(0, 2), 2)
check("recorded as the player's choice", #history, 2); check("label", last().label, "sell")
BuybackItem(1); settle(); check("bought back", #history, 1)
sell(3); check("not in the bags", said("not in your bags"), true)
for _, text in ipairs({ "vendor", "vendor sell", "vendor sell grey", "vendor sell " .. link(1) .. link(2) }) do
	local requests = Sim.stats.requests; bb(text); check("usage: " .. text, said("/bb vendor sell <item link>"), true); check("no sale", Sim.stats.requests, requests)
end

setup() -- what is never sold
Sim.defineItem(7, { name = "Set Hat", price = 9 })
Sim.equipped = { [16] = 3 }; Sim.sets = { { name = "Fire", items = { [1] = 7 } } }
bb("rule add never item=1"); bb("rule add keep 20 item=6"); bb("rule add bank item=2"); Sim.openMerchant()
for slot, case in ipairs({ { 3, "equipped" }, { 7, "equipment set" }, { 6948, "hearthstone" }, { 5, "quest item" }, { 4, "do not buy" }, { 1, "rule 1 says never" }, { 6, "rule 2 says keep" } }) do
	Sim.put(0, slot, case[1]); sell(case[1]); settle(); check("refused: " .. case[2], said(case[2]), true); check("still there", Sim.get(0, slot), case[1])
end
Sim.put(0, 9, 2); sell(2); settle(); check("bank rule does not prevent it", Sim.get(0, 9), nil)

setup() -- same item, other enchant: only the linked one
Sim.put(0, 1, 3, 1, "9:0:0:0:0:0:0"); Sim.put(0, 2, 3); Sim.openMerchant(); bb("vendor sell " .. GetContainerItemLink(0, 1)); settle()
check("linked one sold", Sim.get(0, 1), nil); check("other one kept", Sim.get(0, 2), 3)

setup() -- at most 12 per visit, also with several commands
for slot = 1, 11 do Sim.put(0, slot, 1) end; for slot = 12, 14 do Sim.put(0, slot, 6) end
Sim.openMerchant(); sell(1); bb("vendor sell " .. link(6)); check("one after the other", said("Still selling"), true); settle()
sell(6); settle(); check("twelve", Sim.totals()[6], 2); check("all can be bought back", GetNumBuybackItems(), 12); check("two more", said("2 more to sell"), true)
Sim.closeMerchant(); Sim.openMerchant(); sell(6); settle(); check("next visit", Sim.totals()[6], nil)

setup() -- no answer: says what was not sold
Sim.latency = 100; Sim.put(0, 1, 1); Sim.openMerchant(); sell(1); settle(6); check("not sold", said("Not sold: " .. link(1)), true); check("no income", said("Earned"), false)

setup() -- selling and sorting do not mix, the cursor is left alone
Sim.put(0, 9, 1); Sim.put(0, 12, 3); Sim.openMerchant(); bb("sort"); sell(1); check("still sorting", said("Still sorting"), true); settle(3)
sell(1); bb("sort"); settle(3); check("sold, then sorted", Sim.totals()[1], nil); check("in place", Sim.get(0, 1), 3); check("no clash", Sim.stats.busy, 0)
Sim.put(0, 5, 1); PickupContainerItem(0, 1); sell(1); check("cursor", said("on the cursor"), true); ClearCursor()

-- recording -----------------------------------------------------------------
setup() -- destroying
Sim.put(0, 1, 3); PickupContainerItem(0, 1); ClearCursor(); settle(); check("only picked up", #history, 0)
PickupContainerItem(0, 1); DeleteCursorItem(); check("not before the answer", #history, 0); settle()
check("trash", last().label, "trash"); check("id", last().id, 3)
local f = last().f
check("features", table.concat({ f.v, f.quality, f.type, f.bind, f.level, f.price, f.owned, f.charLevel, f.class, tostring(f.usable) }, " "), "1 2 Weapon equip 20 12000 1 80 MAGE true")
Sim.put(0, 1, 2, 10); SplitContainerItem(0, 1, 4); DeleteCursorItem(); settle(); check("part of a stack", last().count, 4)

setup() -- selling by hand, buying back
Sim.openMerchant(); settle(); Sim.put(0, 1, 2, 10); Sim.put(0, 2, 6, 3)
UseContainerItem(0, 1); settle(); check("sell", last().label .. last().count, "sell10")
PickupContainerItem(0, 2); PickupMerchantItem(0); settle(); check("dropped on vendor", #history, 2); check("red is unusable", last().f.usable, false)
BuybackItem(1); settle(); check("bought back", #history, 1); check("the right one", last().id, 6)
Sim.put(0, 5, 4); UseContainerItem(0, 5); settle(); check("no price, no sale", #history, 1)

setup() -- mail
Sim.put(0, 1, 2, 10); PickupContainerItem(0, 1); ClickSendMailItemButton(1)
Sim.mailFails = true; SendMail("bankalt", "x", ""); settle(); check("failed mail", #history, 0)
Sim.mailFails = false; SendMail("bankalt", "x", ""); settle(); check("mail", last().label .. " " .. last().to .. " " .. last().count, "mail Bankalt 10")

setup() -- bank: only what stays there
Sim.setBag(-1, 28); Sim.put(0, 1, 2, 10); Sim.put(0, 2, 3); Sim.openBank()
PickupContainerItem(0, 1); PickupContainerItem(-1, 1); settle(); PickupContainerItem(0, 2); PickupContainerItem(-1, 2); settle()
PickupContainerItem(-1, 2); PickupContainerItem(0, 2); settle(); check("not while open", #history, 0)
Sim.closeBank(); Sim.closeBank(); check("one entry", #history, 1); check("bank", last().label .. last().id .. "x" .. last().count, "bank2x10")

setup() -- sorting is not recorded
Sim.put(0, 9, 3); Sim.put(0, 1, 2, 3); bb("sort"); settle(3); check("sorting", #history, 0)

setup() -- using: once a day per item
Sim.put(0, 1, 6, 5); Sim.actions[1] = 6
UseContainerItem(0, 1); UseContainerItem(0, 1); UseAction(1); UseAction(2); check("used once", #history, 1); check("keep", last().label, "keep")
Sim.date = Sim.date + 90000; UseAction(1); check("next day", #history, 2)
Sim.date = Sim.date + 90000; Sim.fire("MAIL_SHOW"); UseContainerItem(0, 1); check("attaching is not using", #history, 2)
Sim.fire("MAIL_CLOSED"); UseContainerItem(0, 1); check("after the mailbox", #history, 3)

setup() -- carrying for a week: once
Sim.put(0, 1, 3); settle(61); Sim.date = Sim.date + 6 * 86400; settle(61); check("six days", #history, 0)
Sim.date = Sim.date + 2 * 86400; settle(61); check("a week", #history, 1); check("carried", last().label, "keep")
Sim.date = Sim.date + 9 * 86400; settle(61); check("only once", #history, 1)

setup() -- limit, switching off, deleting
for i = 1, 2000 do history[i] = { id = i } end
Sim.put(0, 1, 6); UseContainerItem(0, 1); check("limit", #history, 2000); check("oldest gone", history[1].id, 2)
bb("history off"); Sim.put(0, 2, 3); PickupContainerItem(0, 2); DeleteCursorItem(); settle(); check("off", last().label, "keep")
bb("history delete"); check("asks first", #history, 2000); bb("history delete yes"); check("deleted", #history, 0)
db = BagBrAInDB; setup(db); check("stays off", ns.char.recording, false)
print(passed .. " checks passed")
