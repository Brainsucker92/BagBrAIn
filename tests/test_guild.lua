-- Guild bank, see "Guild bank" in docs/SPEC.md. Bags 101 and 102 are its tabs.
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
local function visit() Sim.messages = {}; Sim.openGuildBank(); finish(); Sim.closeGuildBank() end

setup() -- without rules a visit does nothing, not even looking
Sim.put(0, 1, 1, 5); visit(); check("no requests", Sim.stats.requests + Sim.guildQueries, 0)

setup() -- specified anywhere, carried out at the visit
bb("guild deposit " .. link(1)); check("first tab", ns.Rules.text(ns.char.rules[1]), "guild tab 1 item=" .. link(1))
Sim.put(0, 1, 1, 5); Sim.put(0, 3, 1, 20); Sim.put(0, 4, 2); Sim.put(101, 1, 2); Sim.put(101, 2, 1, 15); visit()
check("tab", row(101, 4), "2x1 1x20 1x20 -"); check("bags", row(0, 4), "- - - 2x1"); check("report", said("Deposited " .. link(1) .. " x25"), true); check("not recorded", #history, 0)
visit(); check("nothing to do: silent", #Sim.messages, 0)

setup() -- a tab that has not arrived looks empty: never push anything out of it
bb("guild deposit " .. link(1)); Sim.latency = 1.5; for slot = 1, 5 do Sim.put(101, slot, 2) end; Sim.put(0, 1, 1, 5); visit()
check("next to the others", row(101, 6), "2x1 2x1 2x1 2x1 2x1 1x5"); check("clean", clean(), 0)
setup(); bb("guild deposit " .. link(1)); Sim.latency = 1.5; Sim.put(101, 1, 2); Sim.put(0, 1, 1, 5); Sim.openGuildBank(); Sim.run(function() return Sim.guildQueries == 1 end); Sim.fire("GUILDBANKBAGSLOTS_CHANGED"); finish()
check("answer for another tab", row(101, 2), "2x1 1x5"); check("clean, too", clean(), 0)
setup(); bb("guild deposit " .. link(1)); Sim.guildTabs[1].silent = true; Sim.put(0, 1, 1, 5); visit(); check("no answer, nothing moved", Sim.stats.requests, 0); check("says so", said("cannot be read"), true)
setup(); bb("guild deposit " .. link(1)); Sim.put(0, 1, 1, 5); visit(); check("really empty", row(101, 1), "1x5")

setup() -- several tabs, all but a number
bb("guild deposit " .. link(1) .. " tab 2 keep 5"); bb("guild deposit " .. link(2)); check("with tab", ns.Rules.text(ns.char.rules[2]), "guild tab 2 keep 5 item=" .. link(1))
Sim.put(0, 1, 1, 12); Sim.put(0, 2, 2); Sim.guildTab = 2; visit(); check("tab 1", row(101, 1), "2x1"); check("tab 2", row(102, 1), "1x7"); check("five stay", GetItemCount(1), 5)
Sim.openGuildBank(); Sim.guildTab = 2; bb("guild deposit " .. link(3)); check("the open tab", ns.char.rules[1].tab, 2)
setup(); bb("guild deposit " .. link(1) .. " tab 4"); Sim.put(0, 1, 1); visit(); check("no such tab", said("no tab 4"), true)

setup() -- fetching up to a number, never putting back
bb("guild withdraw " .. link(1) .. " 25"); check("fetch", ns.Rules.text(ns.char.rules[1]), "fetch 25 item=" .. link(1))
Sim.put(0, 1, 1, 3); Sim.put(101, 1, 1, 20); Sim.put(101, 2, 1, 20); visit(); check("twenty-five", GetItemCount(1), 25); Sim.put(0, 9, 1, 20); visit(); check("more is fine", GetItemCount(1), 45); local q = Sim.guildQueries; visit(); check("does not even ask", Sim.guildQueries, q)

setup() -- permissions and the daily limit
bb("guild withdraw " .. link(1) .. " 100 tab 2"); for slot = 1, 5 do Sim.put(102, slot, 1, 20) end; visit(); check("two a day", GetItemCount(1), 40); check("says why", said("anything more from tab 2"), true); check("never asked in vain", clean(), 0)
setup(); Sim.guildTabs[1].canDeposit = false; bb("guild deposit " .. link(1)); Sim.put(0, 1, 1); visit(); check("may not deposit", said("may not deposit in tab 1"), true); check("kept", clean() + Sim.stats.requests, 0)

setup() -- bound and protected items
bb("guild deposit " .. link(6)); Sim.put(0, 1, 6); Sim.put(0, 2, 5); bb("rule add guild type=Trade"); check("preview says why", said("protected: quest item"), true); bb("rule preview"); check("bound", said("protected: bound to you"), true); visit(); check("nothing moved", Sim.stats.requests, 0)

setup() -- a full tab: fills what is there, then stops
bb("guild deposit " .. link(1)); for slot = 1, 98 do Sim.put(101, slot, 2) end; Sim.put(101, 5, 1, 12); Sim.put(101, 9, 1, 17); Sim.put(0, 1, 1, 20); visit()
check("left", row(0, 1), "1x9"); check("says full", said("tab 1 is full") and said("x11"), true); check("nothing swapped", clean(), 0)

setup() -- one at a time; closing, changing the tab, stopping
local function three() bb("guild deposit " .. link(1)); for slot = 1, 3 do Sim.put(0, slot, 1, 20) end; Sim.openGuildBank(); Sim.run(ns.Transfer.busy) end
three(); check("one request", Sim.inFlight(), 1); Sim.closeGuildBank(); check("closed", said("was closed"), true); finish()
setup(); three(); Sim.guildTab = 2; finish(); check("tab changed", said("another tab"), true); check("only one", row(101, 2), "1x20 -"); check("stays with the player's tab", Sim.guildTab, 2)
setup(); three(); bb("stop"); finish(); check("stopped", said("as you asked"), true); check("only one, too", row(101, 2), "1x20 -")

setup() -- the server refuses; somebody else takes the slot
bb("guild deposit " .. link(1)); Sim.put(101, 9, 2); Sim.onRequest = function() return true end; Sim.put(0, 1, 1, 5); visit(); check("refused", said("did not confirm"), true); check("kept", row(0, 1), "1x5")
Sim.onRequest = nil; Sim.messages = {}; Sim.openGuildBank(); Sim.run(ns.Transfer.busy); Sim.put(101, 1, 2); finish(); check("nothing lost", Sim.totals()[1], 5)

setup() -- an item from the guild bank is not mistaken for one from the bags
Sim.put(0, 2, 2); Sim.openGuildBank(); QueryGuildBankTab(1); finish(); PickupContainerItem(0, 2); ClearCursor(); Sim.put(101, 1, 1, 5); PickupGuildBankItem(1, 1); DeleteCursorItem(); finish(); Sim.put(0, 2, nil); Sim.fire("BAG_UPDATE", 0); check("no wrong entry", #history, 0)

setup() -- usage
for _, text in ipairs({ "guild", "guild deposit", "guild withdraw " .. link(1), "guild deposit " .. link(1) .. " 5", "guild deposit " .. link(1) .. " tab 0", "guild deposit " .. link(1) .. " some" }) do
	bb(text); check("usage: " .. text, said("/bb guild deposit <item link>"), true); check("no rule", #ns.char.rules, 0)
end

-- Random visits: nothing lost, nothing refused, everything where the rules want it.
math.randomseed(2)
for round = 1, 200 do
	setup()
	Sim.setBag(1, 4, HERB)
	if round % 3 == 0 then Sim.updateDelay = 0.1 end
	for _, bag in ipairs({ 0, 101 }) do
		for slot = 1, bag == 0 and 12 or 98 do
			local id = math.random(4)
			if math.random() < 0.8 then Sim.put(bag, slot, id, id == 2 and 1 or math.random(20)) end
		end
	end
	local keep, number = math.random(30), math.random(60)
	bb("guild deposit " .. link(1) .. " keep " .. keep); bb("guild withdraw " .. link(3) .. " " .. number)
	local before, cloth, herbs = Sim.totals(), GetItemCount(1), GetItemCount(3)
	visit()
	local after = Sim.totals()
	for i = 1, 4 do if before[i] ~= after[i] then error("round " .. round .. ": item " .. i .. " changed") end end
	if clean() > 0 then error("round " .. round .. ": rejected or busy") end
	if not said("full") and (GetItemCount(1) ~= math.min(cloth, keep) or GetItemCount(3) ~= math.max(herbs, math.min(number, before[3]))) then error("round " .. round .. ": wrong result") end
	passed = passed + 1
end
setup() -- once
bb("guild deposit " .. link(1) .. " tab 2 once"); Sim.put(0, 1, 1, 5); visit(); check("once: there", row(102, 1), "1x5"); check("once: removed", #ns.char.rules, 0)
bb("guild withdraw " .. link(1) .. " 3 tab 2 once"); visit(); check("once: fetched", GetItemCount(1), 3); check("once: removed again", #ns.char.rules, 0)

setup() -- withdrawing once: so many pieces in addition
Sim.put(0, 1, 1, 8); Sim.put(101, 1, 1, 20); bb("guild withdraw " .. link(1) .. " 5 once"); visit(); check("five more", GetItemCount(1), 13); check("five: done", #ns.char.rules, 0)
bb("guild withdraw " .. link(1) .. " 50 once"); visit(); check("all there is", GetItemCount(1), 28); check("all: done", #ns.char.rules, 0)

setup() -- one of several swords, two of them enchanted differently
Sim.put(0, 1, 2); Sim.put(0, 2, 2, 1, "9:0:0:0:0:0:0"); Sim.put(0, 3, 2, 1, "7:0:0:0:0:0:0")
bb("guild deposit " .. link(2) .. " 1 once"); visit(); check("one sword", GetItemCount(2), 2); check("one sword: done", #ns.char.rules, 0); check("one request", Sim.stats.requests, 1)
bb("guild deposit " .. link(2) .. " once"); visit(); check("the others", GetItemCount(2), 0)

-- withdrawing without a tab: every tab is searched
local function tabs(n) for tab = 3, n do Sim.setGuildTab(tab, { canDeposit = true, remaining = -1 }) end end
setup(); tabs(4); bb("guild withdraw " .. link(1) .. " 12 once"); Sim.put(104, 7, 1, 20); visit()
check("entered while closed: found", GetItemCount(1), 12)
check("rest stays", select(2, Sim.get(104, 7)), 8); check("found: done", #ns.char.rules, 0); check("clean split", clean(), 0)

setup(); tabs(3); bb("guild withdraw " .. link(1) .. " 25 once"); Sim.put(101, 1, 1, 20); Sim.put(103, 1, 1, 20); visit()
check("spread over tabs", GetItemCount(1), 25); check("spread: done", #ns.char.rules, 0)

setup(); tabs(3); bb("guild withdraw " .. link(1) .. " 100 once"); Sim.put(101, 1, 1, 20); Sim.put(103, 1, 1, 20); visit()
check("more than there is", GetItemCount(1), 40); check("more: done", #ns.char.rules, 0)

setup(); bb("guild withdraw " .. link(1) .. " 5 once"); visit()
check("nowhere: says so", said("is not in the guild bank"), true); check("nowhere: stays", ns.char.rules[1].count, 5)
setup(); bb("guild withdraw " .. link(1) .. " 5 tab 2 once"); Sim.put(101, 1, 1, 20); visit()
check("not in the named tab", said("is not in tab 2"), true); check("named: stays", ns.char.rules[1].count, 5); check("other tab untouched", GetItemCount(1), 0)

setup(); bb("guild withdraw " .. link(1) .. " 100 once"); for slot = 1, 3 do Sim.put(102, slot, 1, 20) end; visit()
check("daily limit", GetItemCount(1), 40); check("limit: what is there stays wanted", ns.char.rules[1].count, 20)

setup(); bb("guild withdraw " .. link(1) .. " 30 once"); Sim.guildTabs[2].silent = true; Sim.put(101, 1, 1, 20); visit()
check("unreadable tab: rest stays", ns.char.rules[1].count, 10)

setup(); tabs(3); Sim.guildTabs[2].hidden = true; bb("guild withdraw " .. link(1) .. " 5 once"); Sim.put(102, 1, 1, 20); Sim.put(103, 1, 1, 20); visit()
check("hidden tab skipped", select(2, Sim.get(102, 1)), 20); check("next one", GetItemCount(1), 5); check("silently", said("cannot see"), false)

setup(); tabs(3); Sim.guildTab = 3; bb("guild withdraw " .. link(1) .. " 5 once"); Sim.put(101, 1, 1, 20); Sim.put(103, 1, 1, 20); visit()
check("open tab first", select(2, Sim.get(103, 1)), 15); check("the others are not opened", Sim.guildTab, 3)

setup(); tabs(3); bb("guild withdraw " .. link(1) .. " 30"); Sim.put(101, 1, 1, 20); Sim.put(103, 1, 1, 20); visit()
check("always, all tabs", GetItemCount(1), 30); check("always: stays", #ns.char.rules, 1)

setup(); Sim.openGuildBank(); Sim.put(102, 1, 1, 20); bb("guild withdraw " .. link(1) .. " 12 once"); finish()
check("while open", GetItemCount(1), 12); check("cursor empty", GetCursorInfo(), nil)

setup(); bb("rule add fetch 7 item=" .. link(1)); check("rule add without tab", ns.char.rules[1].tab, nil)

-- abbreviations: the same rule as the full command
local L = link(1)
for short, full in pairs({
	["b d " .. L] = "bank deposit " .. L, ["B W " .. L .. " 5"] = "bank withdraw " .. L .. " 5", ["b dep " .. L .. " k 5 a"] = "bank deposit " .. L .. " keep 5 always",
	["g d " .. L .. " t 2 k 3"] = "guild deposit " .. L .. " tab 2 keep 3", ["g w " .. L .. " 4 t 2 a"] = "guild withdraw " .. L .. " 4 tab 2 always",
	["v s " .. L .. " 3"] = "vendor sell " .. L .. " 3", ["m Kate " .. L .. " k 4"] = "mail Kate " .. L .. " keep 4",
}) do
	local texts = {}
	for i, text in ipairs({ short, full }) do setup(); SlashCmdList.BAGBRAIN(text); texts[i] = ns.Rules.text(ns.char.rules[1]) end
	check(full, texts[1], texts[2])
end
for _, text in ipairs({ "b x " .. L, "b " .. L, "b d " .. L .. " z", "v d " .. L }) do setup(); SlashCmdList.BAGBRAIN(text); check("not a command: " .. text, #ns.char.rules, 0) end
setup(); SlashCmdList.BAGBRAIN("r a bank type=Trade"); check("rule add", #ns.char.rules, 1); Sim.messages = {}; SlashCmdList.BAGBRAIN("r l"); check("rule list", said("1. bank"), true); SlashCmdList.BAGBRAIN("r r 1"); check("rule remove", #ns.char.rules, 0)
for text, answer in pairs({ s = "already sorted", so = "already sorted", sp = "move the mouse over a stack", st = "Not sorting", h = "Recording is", help = "/bb sort -", xyz = "/bb sort -" }) do
	Sim.messages = {}; SlashCmdList.BAGBRAIN(text); check("short " .. text, said(answer), true)
end
SlashCmdList.BAGBRAIN("bu"); check("button", ns.db.button.hidden, true)

setup() -- one bag slot stays free
for slot = 1, 10 do Sim.put(0, slot, 2) end; for slot = 1, 3 do Sim.put(101, slot, 1, 20) end
bb("guild withdraw " .. link(1) .. " 60 once"); visit(); check("guild: one slot free", (GetContainerNumFreeSlots(0)), 1); check("guild: twenty", GetItemCount(1), 20); check("guild: stays", #ns.char.rules, 1)

-- mo or mouseover: the item under the mouse
local function hover(id) Sim.hover(0, 1, nil, id) end
for text, rule in pairs({
	["b d mo"] = "bank item=" .. L .. " once", ["bank withdraw MouseOver 5"] = "take 5 item=" .. L .. " once", ["b s 20 mo"] = "stock 20 item=" .. L, ["g d mo t 2 k 3 a"] = "guild tab 2 keep 3 item=" .. L,
	["v s mo 3"] = "sell 3 item=" .. L .. " once", ["m Kate mo"] = "mail Kate item=" .. L .. " once", ["mail Mo mo k 4"] = "mail Mo keep 4 item=" .. L .. " once",
}) do
	setup(); Sim.hover(); Sim.messages = {}; SlashCmdList.BAGBRAIN(text); check("nothing under the mouse: " .. text, #ns.char.rules, 0); check("says so: " .. text, said("no item under the mouse") and #Sim.messages, 1)
	hover(1); SlashCmdList.BAGBRAIN(text); check("mouse: " .. text, ns.char.rules[1] and ns.Rules.text(ns.char.rules[1]), rule)
end
setup(); hover(2); SlashCmdList.BAGBRAIN("m Mo " .. L); check("recipient called Mo", ns.Rules.text(ns.char.rules[1]), "mail Mo item=" .. L .. " once")
Sim.defineItem(9, { name = "Mo mouseover" }); SlashCmdList.BAGBRAIN("b d " .. link(9)); check("item called Mo", ns.Rules.text(ns.char.rules[1]), "bank item=" .. link(9) .. " once")
for _, text in ipairs({ "b d", "v s", "v s 3", "m Kate", "m mo", "b mo", "b d mo mo", "b d mo " .. L, "b d mo cloth", "b w" }) do setup(); hover(1); SlashCmdList.BAGBRAIN(text); check("not a command: " .. text, #ns.char.rules, 0) end
Sim.hover()

print(passed .. " checks passed")
