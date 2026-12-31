-- Rules, vendor and the recording of the player's choices, see docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb, settle = Test.check, Test.said, Test.link, Test.always, Test.wait
local ns, history
local function load() ns = Test.load(); history = ns.char.history end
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
local function last() return history[#history] or {} end

-- rules ---------------------------------------------------------------------
setup()
local function ruleOf(text) local request, problem = ns.Reader.group(text); if not request then return nil, problem end return ns.Request.rule(request) end
local function parse(text) local rule, problem = ruleOf(text); return rule and ns.Rules.text(rule) or problem end
check("no rules at first", #ns.char.rules, 0)
check("guild", parse("guild tab 2 keep 5 type=Cloth"), "guild tab 2 keep 5 type=cloth"); check("guild, first tab", parse("guild type=Cloth"), "guild tab 1 type=cloth")
check("fetch", parse("fetch 20 tab 3 item=6"), "fetch 20 tab 3 item=" .. link(6)); check("mail, keep", parse("mail Bob keep 5 item=2"), "mail Bob keep 5 item=" .. link(2)); check("bank, keep", parse("bank keep 5 type=Cloth"), "bank keep 5 type=cloth")
check("link", parse("keep 20 item=" .. link(6)), "stock 20 item=" .. link(6))
check("quotes, operators", parse('bank type="Trade Goods" quality <= green level<100 price>=1g20s'), 'bank type="trade goods" quality<=green level<100 price>=12000c')
check("mail", parse("mail Bankalt subtype=Cloth"), "mail Bankalt subtype=cloth")
check("never", parse("never name~sword"), "never name=sword")
for _, bad in ipairs({ "", "burn quality=grey", "sell quality=grey", "sell item=1 quality=grey", "fetch item=1", "guild tab 0 item=1", "bank", "mail type=Cloth", "bank colour=red", "bank quality=shiny", "bank type<Armor",
	"bank price=1x", "bank bind=tight", 'bank name=""', "bank quality=grey nonsense", "bank level=" }) do
	check("rejected: " .. bad, (ruleOf(bad)), nil)
end

setup() -- each condition, first match wins
Sim.put(0, 1, 3)
local function found(text)
	ns.char.rules = { (assert(ruleOf(text))) }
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
bb("rule add bank quality=grey"); bb("rule add keep name=rat"); check("appended", #ns.char.rules, 2)
bb("rule move 2 1"); check("moved", ns.char.rules[1].action, "keep")
bb("rule add mail Bob item=2")
bb("rule remove 9"); check("unknown number", said("no rule 9"), true); check("still three", #ns.char.rules, 3)
local db = BagBrAInDB; setup(db); check("saved list", #ns.char.rules, 3)
bb("rule remove 1"); bb("rule remove 1"); bb("rule remove 1"); db = BagBrAInDB
setup(db); check("saved", #ns.char.rules, 0); bb("rule list"); check("says so", said("no rules"), true)
for _, text in ipairs({ "help", "rule", "rule preview", "rule move", "rule move 1", "rule remove", "rule add", "history", "stop", "button" }) do bb(text); check("answer: " .. text, #Sim.messages > 0 or text == "button", true) end

setup() -- preview acts on nothing
Sim.put(0, 1, 1, 3); Sim.put(0, 2, 5); bb("rule add mail Bob quality=grey"); bb("rule preview")
check("lists match", said("[Rat Tail]|h|r x3"), true); check("names protection", said("protected: quest item"), true)
check("nothing done", Sim.stats.requests, 0); check("cursor", CursorHasItem(), nil)

-- vendor --------------------------------------------------------------------
local function visit() Sim.messages = {}; Sim.openMerchant(); settle(2) end
local function sell(id, more) bb("vendor sell " .. link(id) .. " " .. (more or "")) end

setup() -- only items the player has named, greys are not sold as a group
for slot = 1, 5 do Sim.put(0, slot, slot) end; visit(); check("nothing sold", Sim.stats.requests, 0); check("silent", #Sim.messages, 0)
bb("rule add sell quality=grey"); check("no groups", said("Only single items"), true); check("no rule", #ns.char.rules, 0)

setup() -- specified anywhere, sold at every visit
Sim.put(0, 1, 1, 3); Sim.put(0, 2, 2, 7); Sim.put(0, 5, 1, 5); sell(1); check("rule", ns.Rules.text(ns.char.rules[1]), "sell item=" .. link(1)); check("nothing yet", Sim.stats.requests, 0)
visit(); check("money", Sim.money, 40); check("report", said("Earned 40c"), true); check("cloth kept", Sim.get(0, 2), 2); check("by rule: not recorded", #history, 0)
Sim.closeMerchant(); Sim.put(0, 1, 1, 1); visit(); check("again", Sim.money, 45); check("not used without a vendor", Sim.stats.busy, 0)
BuybackItem(1); settle(2); check("bought back, not sold again at once", GetItemCount(1), 5)

setup() -- at the vendor: at once; all but a number
Sim.put(0, 1, 2, 20); Sim.put(0, 2, 2, 15); Sim.put(0, 3, 2, 4); visit(); sell(2, "keep 10"); settle(2); check("ten stay", GetItemCount(2), 10); check("paid for 29", Sim.money, 58)
Sim.closeMerchant(); sell(2, "3 once"); visit(); check("three sold", GetItemCount(2), 7); check("vendor: done", #ns.char.rules, 1)

setup() -- closed while splitting: nothing is sold or used; no slot for splitting
Sim.put(0, 1, 2, 20); sell(2, "5 once"); Sim.openMerchant(); Sim.run(function() return Sim.inFlight() > 0 end); Sim.closeMerchant(); settle(2)
check("closed: nothing sold", GetItemCount(2), 20); check("closed: stays", #ns.char.rules, 1); visit(); check("five sold", GetItemCount(2), 15); check("sold: done", #ns.char.rules, 0)
for slot = 2, 16 do Sim.put(0, slot, 3) end; Sim.closeMerchant(); sell(2, "5 once"); visit(); check("no slot", said("no free slot"), true); check("not sold", GetItemCount(2), 15)

setup() -- what is never sold
Sim.defineItem(7, { name = "Set Hat", price = 9 })
Sim.equipped = { [16] = 3 }; Sim.sets = { { name = "Fire", items = { [1] = 7 } } }
for slot, case in ipairs({ { 3, "equipped" }, { 7, "equipment set" }, { 6948, "hearthstone" }, { 5, "quest item" }, { 4, "do not buy" } }) do
	Sim.put(0, slot, case[1]); sell(case[1]); check("told at once: " .. case[2], said(case[2]), true)
end
visit(); check("nothing sold", Sim.stats.requests, 0)

setup() -- at most 12 per visit
sell(1); for slot = 1, 15 do Sim.put(0, slot, 1) end; visit(); check("twelve", Sim.totals()[1], 3); check("all can be bought back", GetNumBuybackItems(), 12); check("three more", said("3 more to sell"), true)
Sim.closeMerchant(); visit(); check("next visit", Sim.totals()[1], nil)

setup() -- no answer: does not claim that it was not sold
sell(1); Sim.latency = 100; Sim.put(0, 1, 1); Sim.messages = {}; Sim.openMerchant(); settle(7); check("no answer", said("has not confirmed the sale of " .. link(1)), true); check("not claimed", said("Not sold"), false); check("no income", said("Earned"), false)

setup() -- sorting, closing at once, stopping
sell(1); Sim.put(0, 9, 1); Sim.put(0, 12, 3); bb("sort"); visit(); check("sorted, then sold", Sim.totals()[1], nil); check("clean", Sim.stats.busy, 0); Sim.closeMerchant()
Sim.put(0, 5, 1); Sim.openMerchant(); Sim.step(); Sim.closeMerchant(); settle(2); check("closed at once: not used", Sim.get(0, 5), 1); Sim.openMerchant(); bb("stop"); settle(2); check("stopped", Sim.get(0, 5), 1)

setup(); bb("vendor sell grey"); check("unknown name", said("No item found") and #ns.char.rules, 0)
for _, text in ipairs({ "vendor", "vendor sell", "vendor sell " .. link(1) .. link(2), "vendor sell " .. link(1) .. " 5 keep 2" }) do
	setup(); bb(text); check("usage: " .. text, said("/bb vendor sell <item link>"), true); check("no rule", #ns.char.rules, 0)
end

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

setup() -- buying back something sold by rule leaves the player's entry alone
Sim.openMerchant(); settle(); Sim.put(0, 1, 2, 10); UseContainerItem(0, 1); settle(); Sim.closeMerchant(); Sim.put(0, 2, 2, 10); sell(2); Sim.openMerchant(); settle(2); check("rule sale not recorded", #history, 1)
BuybackItem(2); settle(); check("entry stays", #history, 1); BuybackItem(1); settle(); check("entry goes", #history, 0)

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

setup() -- auctions: only those the server has created, all of one item together
Sim.put(0, 1, 2, 20); Sim.openAuctions(); PickupContainerItem(0, 1); ClickAuctionSellItemButton()
Sim.auctionFails = true; StartAuction(1, 1, 1, 5, 1); settle(); check("not created", #history, 0)
Sim.auctionFails = false; StartAuction(1, 1, 1, 5, 3); settle(); check("one entry for three auctions", #history, 1); check("auction", last().label .. last().id .. "x" .. last().count, "auction2x15"); check("features of the auction", last().f.price, 2)
Sim.closeAuctions(); Sim.fire("CHAT_MSG_SYSTEM", ERR_AUCTION_STARTED); check("no auction house, no auction", last().count, 15)
Sim.date = Sim.date + 600; Sim.openAuctions(); PickupContainerItem(0, 1); ClickAuctionSellItemButton(); StartAuction(1, 1, 1, 5, 1); settle(); check("later: another entry", #history, 2)

setup() -- milling and the like: clicking an item for a spell does not use it
Sim.put(0, 1, 2, 20); Sim.put(0, 2, 3); Sim.targeting = 51005; Sim.step(); UseContainerItem(0, 1); check("not before the answer", #history, 0); settle()
check("milled", last().label .. last().id .. "x" .. last().count, "craft2x5"); check("nothing else", #history, 1)
Sim.targeting = 51005; Sim.step(); PickupContainerItem(0, 1); settle(); check("left click, added up", #history .. " " .. last().count, "1 10")
CastSpellByName("Milling"); UseItemByName(Sim.itemName(2)); settle(); check("macro", #history .. " " .. last().count, "1 15")
CastSpellByName("Milling"); SpellTargetItem("item:2:0:0"); settle(); check("a button of another addon", #history .. " " .. last().count, "1 20"); Sim.put(0, 1, 2, 20)
Sim.targeting = 101; Sim.step(); UseContainerItem(0, 2); settle(); check("enchanted: nothing used up", #history, 1)
Sim.castFails = true; Sim.targeting = 13262; Sim.step(); UseContainerItem(0, 2); settle(); check("interrupted", #history, 1)
Sim.castFails = false; Sim.targeting = 13262; Sim.step(); UseContainerItem(0, 2); settle(); check("disenchanted", last().label .. last().id .. "x" .. last().count, "craft3x1")
Sim.put(0, 3, 6); UseContainerItem(0, 3); check("used as before", last().label, "keep")

setup() -- recipes: the reagents, for every piece
Sim.put(0, 1, 2, 20); Sim.put(0, 2, 6, 5); Sim.recipes[7] = { spell = 100, reagents = { { 2, 2 }, { 6, 1 } } }
DoTradeSkill(7, 3); check("not made yet", #history, 0); settle(); check("two reagents", #history, 2); check("first", history[1].label .. history[1].id .. "x" .. history[1].count, "craft2x6"); check("second", history[2].id .. "x" .. history[2].count, "6x3")
Sim.fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Bandage"); Sim.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Fireball"); check("others do not count", history[1].count, 6)
bb("history off"); DoTradeSkill(7, 1); settle(); check("off", history[1].count .. " " .. #history, "6 2")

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
setup() -- sell once, also if the window is closed before the answer
sell(1, "once"); Sim.put(0, 1, 1, 5); Sim.openMerchant(); Sim.run(ns.Vendor.busy); Sim.closeMerchant(); settle(6); check("sold once", Sim.money, 25); check("sell rule gone", #ns.char.rules, 0)

Test.done()
