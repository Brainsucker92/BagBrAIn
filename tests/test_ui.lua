-- The window: it has to lead to the same rules as the commands.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, pass = Test.check, Test.wait
local ns
local function setup()
	Sim.reset()
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, price = 5 })
	Sim.defineItem(2, { name = "Sword", price = 100 })
	Sim.setBag(0, 16)
	Sim.put(0, 1, 1, 5)
	ns = Test.load(); Sim.hover()
	SlashCmdList.BAGBRAIN("")
end
local function drag(bag, slot) PickupContainerItem(bag, slot); BagBrAInSlot.scripts.OnReceiveDrag(BagBrAInSlot) end
local function type_(name, text) _G["BagBrAIn" .. name]:SetText(text) end
local function add(action, texts)
	drag(0, 1)
	ns.RuleUI.select(action)
	for name, text in pairs(texts or {}) do type_(name, text) end
	ns.RuleUI.add()
end
local function rule() return ns.char.rules[1] end

setup()
check("open", BagBrAInWindow:IsShown(), 1)
SlashCmdList.BAGBRAIN(""); check("closed", BagBrAInWindow:IsShown(), nil)
SlashCmdList.BAGBRAIN(""); check("escape closes", UISpecialFrames[1], "BagBrAInWindow")
BagBrAInAction.init(); check("menu", #Sim.menu, 9)

ns.RuleUI.add(); check("needs an item", #ns.char.rules, 0)
drag(0, 1); check("item goes back", CursorHasItem(), nil)

setup(); add("bank deposit"); check("deposit", rule().action, "bank"); check("once", rule().once, true)
setup(); add("bank deposit", { Keep = "3" }); check("keep", rule().keep, 3)
setup(); BagBrAInAlways:SetChecked(true); add("bank deposit", { Amount = "3" }); check("number and always", #ns.char.rules, 0)
setup(); add("bank deposit", { Amount = "3", Keep = "3" }); check("number and keep", #ns.char.rules, 0)
setup(); add("bank stock"); check("stock needs number", #ns.char.rules, 0)
setup(); add("bank stock", { Amount = "10" }); check("stock", rule().action, "keep"); check("n", rule().keep, 10); check("always", rule().once, nil)
setup(); add("bank reserve", { Amount = "10" }); check("reserve", rule().action, "reserve")
setup(); add("bank withdraw"); check("withdraw needs number", #ns.char.rules, 0)
setup(); add("bank withdraw", { Amount = "2" }); check("withdraw", rule().action, "take")
setup(); add("guild deposit", { Tab = "2" }); check("guild", rule().action, "guild"); check("tab", rule().tab, 2)
setup(); add("guild withdraw", { Amount = "2" }); check("fetch", rule().action, "fetch")
setup(); add("vendor sell"); check("sell", rule().action, "sell")
setup(); add("mail"); check("mail needs name", #ns.char.rules, 0)
setup(); add("mail", { To = "Bob" }); check("mail", rule().to, "Bob")
setup(); add("vendor sell", { Tab = "4" }); check("hidden field ignored", rule().tab, nil)
setup(); BagBrAInAccount:SetChecked(true); add("vendor sell"); check("account", #ns.db.rules, 1)

-- the list: rows, search, order, remove
setup()
SlashCmdList.BAGBRAIN("r a bank name=aaa"); SlashCmdList.BAGBRAIN("r a bank name=bbb"); ns.UI.refresh()
local function rows()
	local found = {}
	for _, f in ipairs(Sim.frames()) do if f.remove and f:IsShown() then table.insert(found, f) end end
	return found
end
check("two rows", #rows(), 2)
type_("Find", "bbb"); check("search", #rows(), 1); check("keeps its number", rows()[1].text:GetText():find("^2%. ") ~= nil, true)
Sim.click(rows()[1].up); check("moved", ns.char.rules[1].conditions[1][3], "bbb")
Sim.messages = {}; type_("Find", ""); Sim.click(rows()[1].up); check("the first stays", ns.char.rules[1].conditions[1][3], "bbb"); check("up: says why", Sim.messages[1]:find("the first rule already", 1, true) ~= nil, true)
Sim.messages = {}; Sim.click(rows()[2].down); check("the last stays", ns.char.rules[2].conditions[1][3], "aaa"); check("down: says why", Sim.messages[1]:find("the last rule already", 1, true) ~= nil, true); type_("Find", "bbb")
Sim.click(rows()[1].remove); check("removed", #ns.char.rules, 1); check("row gone", #rows(), 0)

-- a row belongs to its rule, also if the numbers have changed since it was drawn
local function names() -- the rules of this character, then * and those of the account
	local t = {}
	for _, list in ipairs({ ns.char.rules, ns.db.rules }) do for _, r in ipairs(list) do t[#t + 1] = r.conditions[1][3] end; t[#t + 1] = "*" end
	return table.concat(t, " ", 1, #t - 1)
end
local function drawn() -- three rows, then the first rule is done before they are drawn again
	setup(); Sim.messages = {}
	for _, name in ipairs({ "aaa", "bbb", "ccc" }) do SlashCmdList.BAGBRAIN("r a bank name=" .. name) end
	ns.UI.refresh(); local list = rows(); table.remove(ns.char.rules, 1); Sim.messages = {}
	return list
end
local function told(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
Sim.click(drawn()[2].remove); check("removes the rule it shows", names(), "ccc *"); check("and says which", told("name=bbb"), true)
Sim.click(drawn()[3].up); check("moves the rule it shows", names(), "ccc bbb *"); Sim.click(drawn()[2].down); check("down as well", names(), "ccc bbb *")
Sim.click(drawn()[2].scope); check("switches the rule it shows", names(), "ccc * bbb")
for _, name in ipairs({ "remove", "up", "down", "scope" }) do
	Sim.click(drawn()[1][name]); check(name .. " of a rule that is gone", names(), "bbb ccc *"); check(name .. " says so", told("not there any more"), true)
end
local list = drawn(); Sim.put(0, 2, 2); ns.char.rules[1].conditions[1][3] = "sword"; list[2].scripts.OnEnter(list[2])
check("tooltip of the rule it shows", GameTooltip.lines[2]:find("Sword") ~= nil, true)
list[1].scripts.OnEnter(list[1]); check("tooltip of a rule that is gone", #GameTooltip.lines, 1)

-- suggestions
setup()
for _ = 1, 2 do table.insert(ns.char.history, { id = 1, label = "mail", to = "Kate", time = 1, count = 1, f = { v = 1 } }) end
ns.UI.show("suggestions"); ns.SuggestUI.check()
assert(Sim.run(function() return not ns.Recommend.active() end, 10))
local use
for _, f in ipairs(Sim.frames()) do if f.use and f:IsShown() then use = f end end
check("listed", use ~= nil, true)
Sim.click(use.use); check("only fills the form", #ns.char.rules, 0)
ns.RuleUI.add(); check("then adds", rule().to, "Kate")
ns.UI.show("rules"); for _, name in ipairs({ "Amount", "Keep", "Tab" }) do type_(name, "3") end; BagBrAInAlways:SetChecked(true); BagBrAInAccount:SetChecked(true)
Sim.click(use.use); check("nothing left from before", BagBrAInAmount:GetText() .. BagBrAInKeep:GetText() .. BagBrAInTab:GetText(), ""); check("once", BagBrAInAlways:GetChecked(), nil); check("only here", BagBrAInAccount:GetChecked(), nil)

-- the form says by itself what is usually done with the item
local function take() for _, f in ipairs(Sim.frames()) do if f.advice then return f.take, f.advice:GetText() end end end
local function advice() return (select(2, take())) end
local function did(label, to, id) table.insert(ns.char.history, { id = id or 1, label = label, to = to, time = #ns.char.history * 3600 + 1, count = 1, f = { v = 1 } }) end
setup(); check("no item, no suggestion", advice(), ""); check("nor a button", take():IsShown(), nil)
did("mail", "Kate"); ns.RuleUI.select("vendor sell"); drag(0, 1)
check("dropped: suggested", advice(), "Suggestion: mail to Kate, you did this 1 of 1 times"); check("the form stays", BagBrAInAction.value, "vendor sell"); check("no rule from it", #ns.char.rules, 0)
take().scripts.OnEnter(take()); check("tooltip: all of it", GameTooltip.lines[2]:find("mail to Kate (100%)", 1, true) ~= nil, true)
Sim.click(take()); check("use: fills the form", BagBrAInAction.value .. " " .. BagBrAInTo:GetText(), "mail Kate"); check("use: saves nothing", #ns.char.rules, 0)
ns.RuleUI.add(); check("then adds it", rule().to, "Kate"); check("the next item: empty again", advice(), ""); check("without a button", take():IsShown(), nil)
drag(0, 1); check("also with a rule", advice():find("^Suggestion: mail") ~= nil, true)
Sim.click(BagBrAInSlot); check("slot emptied", advice(), "")
setup(); drag(0, 1); check("nothing known: says so", advice(), "No suggestion: never handled before"); check("nothing to use", take():IsShown(), nil)
setup(); did("auction"); drag(0, 1); check("auction", advice(), "No suggestion: usually put up for auction")
setup(); did("bank"); did("sell"); drag(0, 1); check("unclear", advice(), "No suggestion: not clear from what you did before")
setup(); did("bank"); ns.Recommend.reject((ns.Recommend.item(1))); drag(0, 1); check("rejected", advice(), "No suggestion: you have rejected it")
setup(); Sim.defineItem(3, { name = "Rock", quality = 0 }); Sim.put(0, 2, 3); did("trash", nil, 3); drag(0, 2)
check("destroy: said", advice(), "Suggestion: destroy, you destroyed it 1 of 1 times"); check("but there is no rule for it", take():IsShown(), nil)
setup(); did("bank", nil, 2); ns.RuleUI.fill("bank deposit", 2, "item:2"); check("not in the bags", advice(), "No suggestion: only for items in your bags")
Sim.put(0, 2, 2); for _, f in ipairs(Sim.frames()) do if f.text == "Choose item" and f.scripts.OnClick then Sim.click(f) break end end
for _, f in ipairs(Sim.frames()) do if f.entry and f.entry.id == 2 and f:IsShown() then Sim.click(f) break end end
check("chosen from the list as well", advice(), "Suggestion: put into the bank, you did this 1 of 1 times")

-- the tab looks by itself, and says why there is nothing
local function status() for _, text in ipairs({ "No recommendations for 1 item: 1 new.", "No recommendations for 2 items: 2 new.", "Thinking...", "1 recommendation for 1 item." }) do if Sim.shows(text) then return text end end end
local function wait() assert(Sim.run(function() return not ns.Recommend.active() end, 60)) end
local looks
local function open(history) -- opens the tab and counts how often it looks at the bags
	setup(); looks = 0
	for _, e in ipairs(history or {}) do table.insert(ns.char.history, e) end
	local start = ns.Recommend.start
	ns.Recommend.start = function(...) looks = looks + 1; return start(...) end
	ns.UI.show("suggestions")
end
local function put(slot, id, count) Sim.put(0, slot, id, count); Sim.fire("BAG_UPDATE", 0) end
local function reopen() ns.UI.show("rules"); ns.UI.show("suggestions"); wait() end
open(); check("starts by itself", ns.Recommend.active(), true); wait()
check("says why not", status(), "No recommendations for 1 item: 1 new.")

-- but only if something has changed
reopen(); pass(2); check("same bags", looks, 1); check("still says it", status(), "No recommendations for 1 item: 1 new.")
PickupContainerItem(0, 1); PickupContainerItem(0, 5); pass(2); check("moved within the bags", Sim.get(0, 5), 1); check("is no change", looks, 1)
put(2, 1, 3); pass(2); check("more of an item", looks, 2)
put(3, 2, 1); pass(2); check("another item", looks, 3); check("the new result", status(), "No recommendations for 2 items: 2 new.")
put(3); put(4, 2, 1); pass(2); check("changed and back", looks, 3)
ns.UI.show("rules"); put(4); pass(2); check("not while another tab is shown", looks, 3); check("nor speaks there", status(), nil)
ns.UI.show("suggestions"); wait(); check("but after that", looks, 4); check("one item left", status(), "No recommendations for 1 item: 1 new.")
SlashCmdList.BAGBRAIN("b d cloth always"); reopen(); check("a new rule", looks, 5); reopen(); check("once", looks, 5)
ns.SuggestUI.check(); wait(); check("the button always looks", looks, 6)
BagBrAInGuess:SetChecked(true); BagBrAInGuess.scripts.OnClick(BagBrAInGuess); wait(); check("guess looks again", looks, 7)
check("too few for guesses", Sim.shows("Too little recorded for guesses: 0 of 50 entries."), true)
Sim.messages = {}; ns.SuggestUI.check(); ns.SuggestUI.check(); check("twice is fine", #Sim.messages, 0); wait()

setup(); SlashCmdList.BAGBRAIN("rec"); ns.UI.show("suggestions"); check("waits for the command", status(), "Thinking..."); pass(2)
check("then looks", status(), "No recommendations for 1 item: 1 new.")

-- a guess takes long: what changes in the meantime counts
local function sold(n) -- n sales of swords, and once cloth into the bank
	local list = { { id = 1, label = "bank", time = 1, count = 1, f = { v = 1, quality = 1, type = "Trade Goods", subtype = "Cloth", equip = "", bind = "none", level = 1, required = 0, charLevel = 80, price = 5, stack = 20, owned = 1, usable = true } } }
	for i = 1, n do list[i + 1] = { id = 99, label = "sell", time = i * 3600, count = 1, f = list[1].f } end
	return list
end
local row
local function findRow() row = nil; for _, f in ipairs(Sim.frames()) do if f.reject and f:IsShown() then row = f end end return row end
open(sold(400)); wait(); put(2, 2, 1); BagBrAInGuess:SetChecked(true); BagBrAInGuess.scripts.OnClick(BagBrAInGuess); Sim.step()
check("still learning", ns.Recommend.active(), true); check("the list stays", findRow() ~= nil, true)
Sim.click(row.reject); put(2); wait(); check("rejected in the meantime: gone", findRow(), nil); check("up to date", Sim.shows("No recommendations for 1 item: 1 rejected."), true)

-- rejecting a suggestion
open({ { id = 1, label = "bank", time = 1, count = 1, f = { v = 1 } } }); wait(); findRow()
check("reject", row.reject:GetText(), "Reject")
Sim.click(row.reject); check("saved", #ns.char.rejected, 1); check("stays in its place", row:IsShown(), 1); check("says so", row.text:GetText():find("^Rejected: ") ~= nil, true)
check("cannot be used", row.use:IsShown(), nil); check("undo", row.reject:GetText(), "Undo"); check("no rule", #ns.char.rules, 0)
Sim.click(row.reject); check("undone", #ns.char.rejected, 0); check("can be used again", row.use:IsShown(), 1); check("as before", row.text:GetText():find("Rejected") == nil, true)
row.reject.scripts.OnEnter(row.reject); check("explains", #GameTooltip.lines > 0, true)
reopen(); check("undone: no change", looks, 1)
Sim.click(row.reject); Sim.fire("BAG_UPDATE", 0); pass(2); check("does not disappear by itself", row:IsShown(), 1)
reopen(); check("looks again", looks, 2); check("gone", row:IsShown(), nil)

-- after deleting the history nothing of it is shown any more
open({ { id = 1, label = "bank", time = 1, count = 1, f = { v = 1 } } }); wait(); check("one suggestion", findRow() ~= nil, true)
SlashCmdList.BAGBRAIN("history delete yes"); reopen(); check("history deleted: gone", findRow(), nil); check("history deleted: says why", status(), "No recommendations for 1 item: 1 new.")

-- the minimap button
setup(); ns.UI.toggle()
Sim.click(BagBrAInButton, "LeftButton"); check("click opens", BagBrAInWindow:IsShown(), 1)
Sim.mouseX, Sim.mouseY = 100, 200
BagBrAInButton.scripts.OnDragStart(BagBrAInButton); BagBrAInButton.scripts.OnUpdate(BagBrAInButton, 0.1)
BagBrAInButton.scripts.OnDragStop(BagBrAInButton)
check("dragged to the top", ns.db.button.angle, 90); check("drag ends", BagBrAInButton.scripts.OnUpdate, nil)

-- never touch goes to the front of its group
setup(); add("vendor sell"); add("never"); check("never first", rule().action, "never"); check("older rule stays behind", #ns.char.rules, 2)
setup(); SlashCmdList.BAGBRAIN("r a bank name=clo"); add("never"); check("before groups", rule().action, "never"); check("both", #ns.char.rules, 2)

-- switching between this character and all
setup(); add("vendor sell"); ns.UI.refresh()
check("mine", rows()[1].scope:GetText(), "me")
Sim.click(rows()[1].scope); check("to account", #ns.db.rules, 1)
ns.UI.refresh(); check("shows all", rows()[1].scope:GetText(), "all")
Sim.click(rows()[1].scope); check("back", #ns.char.rules, 1)
ns.UI.refresh(); rows()[1].scripts.OnEnter(rows()[1]); check("tooltip", GameTooltip.lines[2]:find("Cloth") ~= nil, true)

-- group rules
local function pick(menu, label)
	Sim.menu = {}; menu.init()
	for _, info in ipairs(Sim.menu) do if info.text == label then info.func() return end end
	error("no entry " .. label)
end
local pane
local function addGroup()
	for _, f in ipairs(Sim.frames()) do
		if f.text == "Add rule" and f.shown ~= false and f.scripts.OnClick and f.parent == pane then Sim.click(f) return end
	end
	error("no button")
end
local function preview() ns.UI.refresh() end
local function matched()
	local n = 0
	for _, f in ipairs(Sim.frames()) do if f.parent == pane and f.icon and f:IsShown() then n = n + 1 end end
	return n
end
local function group()
	setup()
	Sim.defineItem(3, { name = "Silk Cloth", type = "Trade Goods", subtype = "Metal & Stone", price = 250 })
	Sim.put(0, 2, 3)
	ns.UI.show("group"); pane = BagBrAInGroupAction.parent
end
group(); preview(); check("needs condition", matched(), 0); addGroup(); check("nothing added", #ns.char.rules, 0)
pick(BagBrAInGroupType, "Trade Goods"); preview(); check("type matches", matched(), 1); check("nothing added yet", #ns.char.rules, 0)
pick(BagBrAInGroupSubtype, "Metal & Stone"); pick(BagBrAInGroupAction, "Put into the bank"); type_("GroupKeep", "2")
addGroup(); check("group rule", rule().action, "bank"); check("keep", rule().keep, 2); check("conditions", #rule().conditions, 2)
check("subtype with spaces", rule().conditions[2][3], "metal & stone")
addGroup(); check("a second click", #ns.char.rules, 1); check("says why", Sim.shows("You have this rule already, it is number 1."), true)
type_("GroupKeep", "3"); addGroup(); check("a different one", #ns.char.rules, 2); BagBrAInGroupAccount:SetChecked(true); addGroup(); check("and for the account", #ns.db.rules, 1)
pick(BagBrAInGroupType, "Armor"); check("subtype reset", BagBrAInGroupSubtype.value, "")
group(); pick(BagBrAInGroupQuality, "Common (white)"); pick(BagBrAInGroupCompare, "or lower")
type_("GroupName", "silk"); type_("GroupMinPrice", "2s 50c"); type_("GroupMaxLevel", "80")
preview(); check("all conditions", matched(), 1); addGroup(); check("four", #rule().conditions, 4)
group(); for name, text in pairs({ MinPrice = "2s", MaxPrice = "3s", MinLevel = "1", MaxLevel = "80", Name = "silk" }) do type_("Group" .. name, text) end; addGroup()
local made = {}; for i, c in ipairs(rule().conditions) do made[i] = table.concat(c) end
check("from and to", table.concat(made, " "), "name=silk level>=1 level<=80 price>=200 price<=300"); preview(); check("in between", matched(), 1); type_("GroupMaxPrice", "x"); preview(); check("says what is wrong", Sim.shows("Cannot read the value of price."), true)
group(); pick(BagBrAInGroupAction, "Mail to"); type_("GroupName", "silk"); addGroup(); check("needs recipient", #ns.char.rules, 0)
type_("GroupTo", "Bob"); BagBrAInGroupAccount:SetChecked(true); addGroup(); check("account mail", ns.db.rules[1].to, "Bob")
group(); pick(BagBrAInGroupAction, "Stock in bags"); type_("GroupName", "silk"); addGroup(); check("needs number", #ns.char.rules, 0)
type_("GroupNumber", "5"); addGroup(); check("stock", rule().keep, 5)
pick(BagBrAInGroupAction, "Never touch"); addGroup(); check("never in front", rule().action, "never")

-- taking out of the bank: what matches there, not in the bags
group(); Sim.defineItem(8, { name = "Silk Bag", type = "Trade Goods" }); Sim.setBag(-1, 28); Sim.put(-1, 1, 3, 1); Sim.put(-1, 2, 8)
pick(BagBrAInGroupAction, "Take out of the bank"); type_("GroupName", "silk"); preview(); check("bank never seen", Sim.shows("Matches in the bank as last seen: 0"), true)
check("no number", BagBrAInGroupNumber:IsShown() and true or false, false)
Sim.openBank(); preview(); check("open bank", Sim.shows("Matches in the bank: 2"), true); check("both shown", matched(), 2)
Sim.closeBank(); preview(); check("closed again", Sim.shows("Matches in the bank as last seen: 2"), true); check("still shown", matched(), 2)
addGroup(); check("take saved", ns.Rules.text(rule()), "take name=silk")
pick(BagBrAInGroupAction, "Put into the bank"); preview(); check("the bags again", Sim.shows("Matches in your bags: 1"), true)

-- which earlier rules really go first
local function notes()
	for _, f in ipairs(Sim.frames()) do if f.parent == pane and f.icon and f:IsShown() then return f.text:GetText() end end
end
group(); SlashCmdList.BAGBRAIN("r a account bank name=silk"); pick(BagBrAInGroupAction, "Keep in bags"); type_("GroupName", "silk")
preview(); check("account rule comes later", notes():find("goes first"), nil)
BagBrAInGroupAccount:SetChecked(true); Sim.click(BagBrAInGroupAccount); preview(); check("account rule goes first", notes():find("goes first") ~= nil, true)
group(); SlashCmdList.BAGBRAIN("r a bank name=silk"); type_("GroupName", "silk"); preview(); check("never goes before it", notes():find("goes first"), nil)
BagBrAInGroupAccount:SetChecked(true); Sim.click(BagBrAInGroupAccount); preview(); check("but not for the account", notes():find("rule 1 goes first") ~= nil, true)
ns.UI.show("rules"); SlashCmdList.BAGBRAIN("r r 1"); ns.UI.show("group"); check("up to date when opened again", notes():find("goes first"), nil)
pick(BagBrAInGroupAction, "Put into the bank"); preview(); check("not protected", notes():find("protected"), nil)
Sim.sets = { { name = "PvP", items = { [16] = 3 } } }; Sim.fire("EQUIPMENT_SETS_CHANGED"); preview(); check("in an equipment set now", notes():find("protected: equipment set") ~= nil, true); Sim.sets = {}; Sim.fire("EQUIPMENT_SETS_CHANGED"); preview()
SlashCmdList.BAGBRAIN("r a bank name=silk"); preview(); check("a new rule while it is shown", notes():find("rule 1 goes first") ~= nil, true); SlashCmdList.BAGBRAIN("r r 1"); preview(); check("and gone again", notes():find("goes first"), nil)

-- the window knows none of its tabs: a new one only has to be added
Sim.reset(); BagBrAInDB = nil; Sim.setBag(0, 16); ns = Test.load()
local calls = { build = 0, shown = 0, refresh = 0 }
local tab = { name = "new", title = "New" }
for name in pairs(calls) do tab[name] = function(frame) calls[name] = calls[name] + 1; if name == "build" then tab.given = frame end end end
ns.UI.addTab(tab); check("not before the window is opened", calls.build, 0); ns.UI.show(); check("the first tab", BagBrAInSlot.parent:IsShown(), 1); check("built", calls.build, 1); check("not shown", calls.shown + calls.refresh, 0); pass(2); check("nor refreshed", calls.refresh, 0)
ns.UI.say("old"); Sim.click(BagBrAInWindow.tabs.new); check("opened", calls.shown, 1); check("its frame", tab.given:IsShown(), 1); check("the others are hidden", BagBrAInSlot.parent:IsShown(), nil); check("the line is empty", Sim.shows("old"), false)
check("refreshed at once", calls.refresh, 1); pass(2); check("and twice a second", calls.refresh >= 4 and calls.refresh <= 5, true); ns.UI.toggle(); local before = calls.refresh; pass(2); ns.UI.refresh(); check("not while closed", calls.refresh, before)
ns.UI.show("new"); check("opened again", calls.shown, 2); check("built once", calls.build, 1)

-- choosing the item from a list
local function choices()
	local found = {}
	for _, f in ipairs(Sim.frames()) do if f.entry and f:IsShown() and f.parent:IsShown() then table.insert(found, f) end end
	return found
end
setup()
Sim.defineItem(4, { name = "Apple", stack = 20 }); Sim.defineItem(5, { name = "Ore", stack = 20 })
Sim.setBag(-1, 28); Sim.put(-1, 1, 4, 7); Sim.put(-1, 2, 4, 3)
Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.put(101, 1, 5, 9)
Sim.put(0, 2, 2)
local function wait() Test.wait(3) end
BagBrAInSlot.scripts.OnClick(BagBrAInSlot)
check("empty slot opens the list", #choices(), 2); check("sorted", choices()[1].entry.name, "Cloth"); check("count", choices()[1].entry.count, 5)
type_("PickFind", "swo"); check("search", #choices(), 1); type_("PickFind", "")
ns.RuleUI.select("bank withdraw"); check("source follows", BagBrAInSource.value, "bank"); check("bank not seen", #choices(), 0)
Sim.openBank(); wait(); Sim.closeBank(); ns.UI.refresh()
check("bank", #choices(), 1); check("summed", choices()[1].entry.count, 10)
check("the rules are hidden", BagBrAInFind.parent:IsShown(), nil); Sim.click(choices()[1]); check("list closed", #choices(), 0); check("the rules are back", BagBrAInFind.parent:IsShown(), 1); check("in the slot", BagBrAInSlot.link:find("Apple") ~= nil, true)
type_("Amount", "4"); ns.RuleUI.add(); check("withdraw rule", rule().action, "take"); check("apple", rule().conditions[1][3], 4)
Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); wait(); Sim.closeGuildBank()
ns.RuleUI.select("guild withdraw"); BagBrAInSlot.scripts.OnClick(BagBrAInSlot)
check("guild", choices()[1].entry.name, "Ore"); check("guild count", choices()[1].entry.count, 9)
ns.RuleUI.select("vendor sell"); check("back to bags", BagBrAInSource.value, "bags"); check("bag items", #choices(), 2)

-- your other characters as recipients
local function chars()
	setup()
	local db = ns.db.chars
	db["Sellbert-Realm"] = {}; db["Adabert-Realm"] = { faction = "Horde" }; db["Allybert-Realm"] = { faction = "Alliance" }; db["Selma-Other"] = {}
end
local function offered()
	local list, names = BagBrAInToAlts, {}
	if not list:IsShown() then return "" end
	for _, row in ipairs(list.rows) do if row:IsShown() then names[#names + 1] = row.name end end
	return table.concat(names, " ")
end
chars(); ns.RuleUI.select("mail"); local to = BagBrAInTo
to:SetFocus(); check("all alts, no other realm or faction", offered(), "Adabert Sellbert")
to:SetText("se"); check("narrowed", offered(), "Sellbert")
to.scripts.OnTabPressed(to); check("tab takes it", to:GetText(), "Sellbert"); check("list gone", offered(), "")
to:SetText(""); to:SetFocus(); Sim.click(BagBrAInToAlts.rows[1]); check("click takes it", to:GetText(), "Adabert")
to:SetText("Friend"); to:SetFocus(); check("others can be typed", offered(), "")
-- in commands the beginning of a name is enough
chars(); drag(0, 1); local item = BagBrAInSlot.link
SlashCmdList.BAGBRAIN("mail sell " .. item .. " 1"); check("completed", rule().to, "Sellbert")
ns.db.chars["Selfmade-Realm"] = {}; ns.char.rules = {}
SlashCmdList.BAGBRAIN("mail sel " .. item .. " 1"); check("ambiguous: nothing", #ns.char.rules, 0)
SlashCmdList.BAGBRAIN("mail Friend " .. item .. " 1"); check("others unchanged", rule().to, "Friend")


-- everything the player can enter, choose or press explains itself
setup(); ns.UI.show("rules")
local function hover(f) GameTooltip.lines = {}; f:GetScript("OnEnter")(f); return table.concat(GameTooltip.lines, "\n") end
local explained, tabs = 0, {}
for _, tab in pairs(BagBrAInWindow.tabs) do tabs[tab] = true end
for _, f in ipairs(Sim.frames()) do
	if (f.kind == "EditBox" or f.kind == "CheckButton" or f.template == "UIDropDownMenuTemplate" or f.template == "UIPanelButtonTemplate") and not tabs[f] then
		local name = f:GetName() or f.text
		if not f:GetScript("OnEnter") then error("no tooltip: " .. tostring(name)) end
		hover(f)
		if #GameTooltip.lines < 2 or #GameTooltip.lines[2] < 10 then error("says too little: " .. tostring(name)) end
		explained = explained + 1
	end
end
check("many of them", explained > 40, true)
for _, kinds in ipairs({ ns.Request.kinds, ns.Request.groupKinds }) do -- a new action needs its texts, too
	for _, kind in ipairs(kinds) do
		local texts = ns.Help.ACTIONS[kind.action]
		check(kind.action .. " is explained", texts and texts.does ~= nil, true); check(kind.action .. ": number", not kind.fields.amount or texts.number ~= nil, true)
	end
end
ns.RuleUI.select("bank stock"); check("number of the chosen action", hover(BagBrAInAmount):find("always want to carry", 1, true) ~= nil, true)
ns.RuleUI.select("vendor sell"); check("another one", hover(BagBrAInAmount):find("Sell exactly", 1, true) ~= nil, true); check("action", hover(BagBrAInAction):find("vendor", 1, true) ~= nil, true)
check("empty slot", hover(BagBrAInSlot):find("Drag it here", 1, true) ~= nil, true); drag(0, 1); check("filled slot", hover(BagBrAInSlot), "Click to empty the slot")

Test.done()
