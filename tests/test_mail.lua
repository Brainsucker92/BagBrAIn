-- Mail, see "Mail" in docs/SPEC.md.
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
local function visit(yes) Sim.messages = {}; Sim.openMail(); finish(); if yes ~= nil then Sim.answer(yes); finish() end end

setup() -- nothing to mail: no question
Sim.put(0, 1, 1, 5); visit(); check("no popup", Sim.popup, nil); check("silent", #Sim.messages, 0)

setup() -- asks once, then sends
bb("mail Bankalt " .. link(1)); check("rule", ns.Rules.text(ns.char.rules[1]), "mail Bankalt item=" .. link(1))
Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); Sim.put(0, 3, 1, 20); visit()
check("asks first", Sim.popup and Sim.popup.text:find("Bankalt: 2", 1, true) ~= nil and Sim.popup.text:find("60c", 1, true) ~= nil, true); check("shows the items", said("For Bankalt: " .. link(1) .. " x20"), true); check("nothing sent", Sim.stats.requests, 0)
Sim.answer(true); finish(); check("sent", #Sim.sentMail, 1); check("to", Sim.sentMail[1].to .. " " .. Sim.sentMail[1].subject, "Bankalt Cloth +1"); check("gone", row(0, 3), "- 2x1 -"); check("report", said("Mailed to Bankalt: " .. link(1) .. " x5"), true); check("by rule: not recorded", #history, 0)
Sim.closeMail(); check("no complaint", said("stopped"), false)

setup() -- not now
bb("mail Bankalt " .. link(1)); Sim.put(0, 1, 1, 5); visit(false); check("nothing sent", #Sim.sentMail, 0); Sim.closeMail(); visit(true); check("next time", #Sim.sentMail, 1)

setup() -- twelve per mail, several recipients, one question
bb("mail Bob " .. link(2)); bb("mail Bankalt " .. link(1)); Sim.setBag(1, 16)
for slot = 1, 11 do Sim.put(0, slot, 1, 20) end; for slot = 1, 3 do Sim.put(1, slot, 1, 20) end; Sim.put(0, 12, 2); visit(true)
check("three mails", #Sim.sentMail, 3); check("twelve, rest, other", Sim.sentMail[1].count + Sim.sentMail[2].count * 100 + Sim.sentMail[3].count * 10000, Sim.sentMail[2].to == "Bob" and 20112 or 10212); check("all gone", next(Sim.totals()), nil); check("postage", Sim.purse, 100000 - 15 * 30)

setup() -- all but a number
bb("mail Bankalt " .. link(1) .. " keep 20"); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 15); Sim.put(0, 3, 1, 8); visit(true); check("exactly twenty stay", GetItemCount(1), 20)

setup() -- not to oneself, not bound, quest or conjured
bb("mail tester " .. link(1)); Sim.put(0, 1, 1); visit(); check("not to oneself", Sim.popup, nil); Sim.closeMail()
bb("rule add mail Bob type=Trade"); bb("rule remove 1"); Sim.put(0, 1, 6); Sim.put(0, 2, 5); Sim.put(0, 3, 6948); visit(); check("nothing to send", Sim.popup, nil); Sim.closeMail()
Sim.defineItem(7, { name = "Conjured Water", conjured = true, type = "Trade" }); Sim.put(0, 4, 7); Sim.put(0, 5, 1, 3); visit(true); check("conjured stays", Sim.get(0, 4), 7); check("told", said("Cannot be mailed: " .. link(7)), true); check("the other is sent", Sim.sentMail[1].count, 1); check("cursor empty", CursorHasItem(), nil)

setup() -- the server refuses: stops, the items are free again
bb("mail Nobody " .. link(1)); bb("mail Bob " .. link(2)); Sim.put(0, 1, 1); Sim.put(0, 2, 2); Sim.mailFails = true; visit(true)
check("says so", said("refused the mail to Nobody"), true); check("none sent", #Sim.sentMail, 0); check("all here", row(0, 2), "1x1 2x1"); check("free", (select(3, GetContainerItemInfo(0, 1))), nil); check("nothing attached", GetSendMailItemLink(1), nil)

setup() -- no answer: does not send twice
bb("mail Bob " .. link(1)); Sim.put(0, 1, 1); Sim.latency = 30; Sim.openMail(); Sim.run(function() return Sim.popup end); Sim.answer(true); Sim.run(function() return not ns.Mail.busy() end); check("no answer", said("Check whether it has arrived"), true); check("one request", Sim.stats.requests, 1)

setup() -- the player's own mail is left alone
bb("mail Bob " .. link(1)); Sim.put(0, 1, 1); Sim.put(0, 2, 2); PickupContainerItem(0, 2); ClickSendMailItemButton(1); visit(); check("no question", Sim.popup, nil); check("told", said("your own mail first"), true); check("still attached", GetSendMailItemLink(1) ~= nil, true)
ClearSendMail(); Sim.mailMoney = 500; visit(); check("money in the mail", Sim.popup, nil)

setup() -- changes between question and answer
bb("mail Bob " .. link(1)); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 1, 7); visit(); Sim.put(0, 1, 2); Sim.put(0, 3, 1, 9); Sim.answer(true); finish()
check("only what was agreed", row(0, 3), "2x1 - 1x9"); check("told", said("has been moved"), true)

setup(); bb("mail Bob " .. link(1)); Sim.put(0, 1, 1, 5); visit(); Sim.put(0, 1, 1, 9); Sim.answer(true); finish(); check("other number: not sent", #Sim.sentMail, 0); check("nothing left to do", ns.Mail.busy(), false)

setup() -- closing the mailbox
bb("mail Bob " .. link(1)); Sim.put(0, 1, 1); visit(); Sim.closeMail(); check("popup gone", Sim.popup, nil)
Sim.openMail(); finish(); Sim.answer(true); Sim.step(); Sim.closeMail(); finish(); check("not sent", #Sim.sentMail, 0); check("told", said("mailbox was closed"), true); check("idle", ns.Mail.busy(), false)

setup() -- stopping, postage, a new rule while the question is open
bb("mail Bob " .. link(1)); Sim.put(0, 1, 1); Sim.openMail(); finish(); Sim.answer(true); Sim.step(); bb("stop"); finish(); check("stopped", #Sim.sentMail, 0); check("says so", said("as you asked"), true); check("free again", (select(3, GetContainerItemInfo(0, 1))), nil)
Sim.closeMail(); Sim.purse = 29; visit(); check("too poor", said("postage"), true); check("no popup", Sim.popup, nil)
Sim.purse = 1000; Sim.closeMail(); visit(); Sim.put(0, 2, 2); bb("mail Bob " .. link(2)); finish(); check("asks again", Sim.popup.text:find("Bob: 2", 1, true) ~= nil, true); Sim.answer(true); finish(); check("both", Sim.sentMail[1].count, 2)

setup() -- sorting waits while a mail is prepared
bb("mail Bob " .. link(1)); Sim.put(0, 4, 1); Sim.put(0, 6, 2); Sim.openMail(); finish(); Sim.answer(true); Sim.step(); bb("sort"); finish(); check("sent and sorted", row(0, 2), "2x1 -"); check("one mail", #Sim.sentMail, 1); check("clean", clean(), 0)

setup() -- usage
bb("mail Bob xyz"); check("unknown name", said("No item found") and #ns.char.rules, 0)
for _, text in ipairs({ "mail", "mail Bob", "mail " .. link(1), "mail Bob " .. link(1) .. " 5" }) do bb(text); check("usage: " .. text, said("/bb mail <name> <item link>"), true); check("no rule", #ns.char.rules, 0) end
setup() -- once: removed only after the mail has been sent
bb("mail Bankalt " .. link(1) .. " once"); Sim.put(0, 1, 1, 5); visit(false); check("refused: stays", #ns.char.rules, 1)
Sim.closeMail(); visit(true); check("once: sent", #Sim.sentMail, 1); check("once: removed", #ns.char.rules, 0)

setup() -- keep is exact: the case from the game, 20 + 20 + 3 bars
for slot, n in ipairs({ 20, 20, 3 }) do Sim.put(0, slot, 1, n) end
bb("mail Bankalt " .. link(1) .. " keep 4 once"); visit(); check("keep: shows 19", said("For Bankalt: " .. link(1) .. " x19"), true); check("keep: not split before the answer", Sim.stats.requests, 0)
Sim.answer(true); finish(); check("keep 4", GetItemCount(1), 4); check("keep: one mail", #Sim.sentMail .. "/" .. Sim.sentMail[1].count, "1/2"); check("keep: done", #ns.char.rules, 0); check("keep: not recorded", #history, 0); check("keep: clean", clean(), 0)

setup() -- a number is exact, a stack of that size is taken as it is
Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 7); bb("mail Bankalt " .. link(1) .. " 7 once"); visit(true)
check("seven", row(0, 2), "1x20 -"); check("no split", Sim.stats.requests, 1); check("number: done", #ns.char.rules, 0)
bb("mail Bankalt " .. link(1) .. " 8 once"); visit(true); check("eight", GetItemCount(1), 12); check("eight: done", #ns.char.rules, 0)
bb("mail Bankalt " .. link(1) .. " 99 once"); visit(true); check("more than there is", GetItemCount(1), 0); check("99: done", #ns.char.rules, 0)

setup() -- closed while the mail is on its way: not sent twice
Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 20); bb("mail Bankalt " .. link(1) .. " 20 once"); Sim.openMail(); finish(); Sim.answer(true)
Sim.run(function() return Sim.inFlight() > 0 end); Sim.fire("MAIL_CLOSED"); finish(); visit(); check("no second mail", Sim.popup, nil); check("twenty left", GetItemCount(1), 20); check("closed: done", #ns.char.rules, 0)

setup() -- no free slot for splitting: says so and waits
Sim.put(0, 1, 1, 20); for slot = 2, 12 do Sim.put(0, slot, 2) end
bb("mail Bankalt " .. link(1) .. " 5 once"); visit(true); check("no slot", said("no free slot"), true); check("no slot: stays", #ns.char.rules, 1); check("no slot: nothing sent", #Sim.sentMail, 0)

for _, text in ipairs({ " 0", " 5 always", " 5 keep 5" }) do setup(); SlashCmdList.BAGBRAIN("mail Bankalt " .. link(1) .. text); check("usage" .. text, #ns.char.rules, 0) end

-- exact numbers for several recipients do not replace each other
local function mailed()
	local t = {}
	for _, mail in ipairs(Sim.sentMail) do t[#t + 1] = mail.to .. ":" .. mail.count end
	return table.concat(t, " ")
end
local function three()
	bb("mail Adabert " .. link(1) .. " 1 once"); bb("mail Sellbert " .. link(1) .. " 3 once"); bb("mail Zorabert " .. link(1) .. " 1 once")
end
local function sharedVisit() Sim.openMail(); finish(); Sim.answer(true); finish() end
for _, delay in ipairs({ false, 0.4 }) do
	setup(); three(); check("three rules", #ns.char.rules, 3); check("in order", ns.char.rules[1].to, "Adabert"); check("last", ns.char.rules[3].to, "Zorabert")
	Sim.updateDelay = delay or nil
	Sim.put(0, 1, 1, 12); Sim.messages = {}; sharedVisit()
	check("all three", mailed(), "Adabert:1 Sellbert:1 Zorabert:1"); check("five gone", GetItemCount(1), 7); check("rules done", #ns.char.rules, 0)
	check("amounts", said("Mailed to Sellbert: " .. link(1) .. " x3"), true); check("clean", clean(), 0)
end
setup(); three(); Sim.put(0, 1, 1, 5); sharedVisit(); check("exactly enough", GetItemCount(1), 0); check("done", #ns.char.rules, 0)
setup(); three(); Sim.put(0, 1, 1, 1); Sim.put(0, 2, 1, 2); sharedVisit(); check("too few: none left", GetItemCount(1), 0)
check("one rule waits", #ns.char.rules, 1); check("the one that got nothing", ns.char.rules[1].to, "Zorabert")
setup(); bb("mail Adabert " .. link(1) .. " 1 once"); bb("mail adabert " .. link(1) .. " 2 once"); check("same recipient replaces", #ns.char.rules, 1); check("new number", ns.char.rules[1].count, 2)
setup(); three(); bb("mail Bob " .. link(1) .. " once"); check("all of them replaces", #ns.char.rules, 1)

-- the server's limit: the same mail is tried again
local function refuse(times)
	setup(); bb("mail Bob " .. link(1) .. " 1 once"); Sim.put(0, 1, 1, 5)
	Sim.mailFails, Sim.failTimes, Sim.mailError = true, times, ERR_MAIL_DATABASE_ERROR
	Sim.openMail(); finish(); Sim.messages = {}; Sim.answer(true)
end
refuse(2); assert(Sim.run(function() return not ns.Mail.busy() end, 100))
check("sent after waiting", #Sim.sentMail, 1); check("one item", GetItemCount(1), 4); check("done", #ns.char.rules, 0); check("told", said("Trying again in 30"), true)
refuse(); assert(Sim.run(function() return not ns.Mail.busy() end, 400)); check("gives up", said("still refuses"), true)
check("five tries", Sim.stats.requests, 6); check("nothing lost", GetItemCount(1), 5); check("rule stays", #ns.char.rules, 1); check("nothing attached", GetSendMailItemLink(1), nil)
refuse(); assert(Sim.run(function() return said("Trying again") end, 20)); SlashCmdList.BAGBRAIN("stop"); check("stop while waiting", ns.Mail.busy(), false); check("kept", GetItemCount(1), 5)
refuse(); assert(Sim.run(function() return said("Trying again") end, 20)); Sim.closeMail(); check("closed while waiting", ns.Mail.busy(), false); check("rule kept", #ns.char.rules, 1)

-- two split portions in one mail
setup(); bb("mail Adabert " .. link(1) .. " 1 once"); bb("mail Sellbert " .. link(1) .. " 2 once")
bb("mail Adabert " .. link(4) .. " 2 once"); bb("mail Sellbert " .. link(4) .. " 3 once")
Sim.put(0, 1, 1, 12); Sim.put(0, 2, 4, 12); Sim.messages = {}; Sim.openMail(); finish(); Sim.answer(true); finish()
check("both mails", mailed(), "Adabert:2 Sellbert:2"); check("cloth", GetItemCount(1), 9); check("potions", GetItemCount(4), 7); check("all done", #ns.char.rules, 0)

print(passed .. " checks passed")
