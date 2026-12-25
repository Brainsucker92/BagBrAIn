-- Which job may move items when several want to, see "Turns" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, row, wait = Test.check, Test.said, Test.link, Test.row, Test.wait
local ns
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade", price = 1 })
	Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon", price = 9 })
	Sim.defineItem(3, { name = "Apple", stack = 5, type = "Food", price = 1 })
	Sim.defineItem(4, { name = "Potion", stack = 20, type = "Potion", price = 1 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = -1 })
	ns = Test.load()
end
local function bb(text) SlashCmdList.BAGBRAIN(text) end
local function times(text) local n = 0; for _, m in ipairs(Sim.messages) do if m:find(text, 1, true) then n = n + 1 end end return n end
local function untilSaid(text, seconds) return Sim.run(function() return said(text) end, seconds) end

-- sorting and mail must not wait for each other -------------------------------
local function twoMails()
	setup(); bb("mail Ann " .. link(1)); bb("mail Bob " .. link(4)); Sim.put(0, 3, 1, 5); Sim.put(0, 7, 4, 5); Sim.put(0, 9, 2)
	Sim.openMail(); assert(Sim.run(function() return Sim.popup end)); Sim.messages = {}
end
twoMails(); Sim.answer(true); bb("sort")
check("sort right after Send", untilSaid("Bags sorted", 20), true); check("both sent", #Sim.sentMail, 2); check("sorted", row(0, 3), "2x1 - -")
twoMails(); Sim.answer(true); assert(Sim.run(function() return #Sim.sentMail == 1 end)); bb("sort")
check("sort between two mails", untilSaid("Bags sorted", 20), true); check("both sent", #Sim.sentMail, 2)

-- a refused mail: sorting waits for the next try and says so, once
twoMails(); Sim.mailFails, Sim.failTimes, Sim.mailError = true, 1, ERR_MAIL_DATABASE_ERROR; Sim.answer(true)
assert(untilSaid("Trying again", 20)); bb("sort"); wait(5)
check("nothing sorted yet", Sim.get(0, 9), 2); check("says what it waits for", times("Sorting waits until the mails are sent"), 1)
check("goes on", untilSaid("Bags sorted", 60), true); check("both sent", #Sim.sentMail, 2); check("said once", times("Sorting waits"), 1)

-- the question about the mails is part of the job
twoMails(); bb("sort"); wait(5)
check("waits for the answer", Sim.get(0, 3), 1); check("says so", times("Sorting waits until you have answered the question about the mails"), 1)
Sim.answer(true); check("goes on", untilSaid("Bags sorted", 20), true); check("both sent", #Sim.sentMail, 2)
twoMails(); bb("sort"); wait(1); Sim.answer(false); check("not now", untilSaid("Bags sorted", 20), true); check("none sent", #Sim.sentMail, 0); check("sorted", row(0, 3), "2x1 4x5 1x5")
twoMails(); bb("sort"); wait(1); Sim.closeMail(); check("mailbox closed", untilSaid("Bags sorted", 20), true)
twoMails(); bb("sort"); wait(2); bb("stop"); check("stopped", said("Sorting stopped"), true); Sim.messages = {}; wait(5); check("the question stays", Sim.popup ~= nil, true)
Sim.answer(true); wait(5); check("sent", #Sim.sentMail, 2); check("not sorted", Sim.get(0, 9), 2)
bb("sort"); check("again", untilSaid("Bags sorted", 20), true)

-- a rule goes before sorting --------------------------------------------------
local function mess() for slot = 1, 12 do Sim.put(0, slot, slot % 2 == 0 and 2 or 4, slot % 2 == 0 and 1 or 20 - slot) end end
setup(); Sim.latency = 0.3; mess(); bb("bank deposit " .. link(4)); bb("sort"); wait(0.1); check("sorting", Sim.inFlight() > 0, true)
local from = Sim.now; Sim.messages = {}; Sim.openBank(); assert(Sim.run(function() return ns.Transfer.busy() end, 20))
check("the bank does not wait for the whole sort", Sim.now - from < 1, true); check("still sorting", ns.Sort.active(), true)
check("sorted in the end", untilSaid("Bags sorted", 60), true); check("deposit first", said("Deposited"), true); check("bags", row(0, 7), "2x1 2x1 2x1 2x1 2x1 2x1 -")
check("no refusals", Sim.stats.rejected + Sim.stats.busy, 0)
-- nothing to do there: not a word about it
setup(); mess(); bb("sort"); Sim.messages = {}; Sim.openBank(); check("sorted", untilSaid("Bags sorted", 60), true); check("quiet", #Sim.messages, 1)

-- one move at a time in the guild bank ----------------------------------------
-- Only a slow server answers a move so late that the rules could start another one.
-- A rule for another tab: sorting goes back to its own tab afterwards.
for ruled = 1, 2 do local resorted = 0
for offset = 0, 40 do
	setup(); Sim.latency = 1.5; Sim.put(0, 1, 2); Sim.put(0, 2, 3, 4)
	Sim.put(101, 3, 1, 15); Sim.put(101, 10, 2); Sim.put(101, 40, 1, 12); Sim.put(101, 98, 3, 2); Sim.put(101, 50, 3, 1)
	Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); bb("sort"); Sim.answer(true)
	wait(0.3 + offset * 0.15); bb("guild deposit " .. link(3) .. " tab " .. ruled); Sim.messages = {}
	local most, during = 0, ns.GuildSort.active()
	assert(Sim.run(function()
		most = math.max(most, Sim.moving())
		return not ns.GuildSort.active() and not ns.Transfer.busy() and not ns.Visit.active()
	end, 200))
	offset = "tab " .. ruled .. ", " .. offset
	check("one at a time " .. offset, most, 1); check("no refusals " .. offset, Sim.stats.rejected + Sim.stats.busy, 0)
	check("deposited " .. offset, Sim.get(0, 2), nil)
	if during then resorted = resorted + 1; check("sorted with it " .. offset, row(101, 5), ruled == 1 and "2x1 3x5 3x2 1x20 1x7" or "2x1 3x3 1x20 1x7 -"); check("back in its tab " .. offset, Sim.guildTab, 1) end
	check("nobody opened another tab " .. offset, said("another tab"), false)
end
check("while sorting", resorted > 20, true)
end

-- the player opens another tab: then everything ends, also what is waiting
local function both() -- a rule works in tab 2, and tab 1 is to be sorted after that
	setup(); for slot = 1, 3 do Sim.put(0, slot, 1, 20) end; Sim.put(101, 9, 2); Sim.put(101, 12, 1, 5); Sim.setGuildTab(3, { canDeposit = true, remaining = -1 })
	Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); wait(1); bb("sort"); Sim.latency = 0.5; bb("guild deposit " .. link(1) .. " tab 2"); Sim.answer(true)
	assert(Sim.run(function() return ns.Transfer.busy() end, 20)); check("rule first", Sim.guildTab .. tostring(ns.GuildSort.active()), "2true"); Sim.messages = {}
end
both(); check("goes back", untilSaid("Tab 1 of the guild bank sorted", 30), true); check("in order", row(101, 2), "2x1 1x5"); check("all deposited", row(102, 3), "1x20 1x20 1x20"); check("shown again", Sim.guildTab, 1)
for _, tab in ipairs({ 3, 1 }) do both(); Sim.guildTab = tab; wait(5); check("rule stops " .. tab, times("Stopped: another tab was opened"), 1); check("sorting stops " .. tab, times("Sorting stopped: another tab was opened"), 1); check("idle " .. tab, ns.Turn.busy(), nil); check("left there " .. tab, Sim.guildTab, tab) end

-- the question about sorting was asked before the rules opened another tab
setup(); Sim.put(101, 9, 2); Sim.put(101, 12, 1, 5); Sim.defineItem(5, { name = "Gem", stack = 20 }); bb("guild withdraw " .. link(5) .. " 5")
Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); bb("sort"); wait(1.2); check("searching", Sim.guildTab, 2); Sim.messages = {}; Sim.answer(true); check("sorts the tab it has asked for", untilSaid("Tab 1 of the guild bank sorted", 30), true)

-- two sorts take turns as well, and a server that does not answer blocks nobody
setup(); mess(); bb("sort"); Sim.put(101, 3, 1, 15); Sim.put(101, 10, 2); Sim.put(101, 40, 1, 12)
Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); bb("sort"); Sim.answer(true)
check("bags", untilSaid("Bags sorted", 60), true); check("tab", untilSaid("Tab 1 of the guild bank sorted", 60), true); check("tab in order", row(101, 3), "2x1 1x20 1x7")
setup(); mess(); bb("bank deposit " .. link(1)); Sim.latency = 1000; bb("sort"); Sim.latency = 0.1
for slot = 12, 1, -1 do if not select(3, GetContainerItemInfo(0, slot)) then Sim.put(0, slot, 1, 5) break end end -- one that is not on its way
Sim.messages = {}; Sim.openBank()
check("gives up", untilSaid("Sorting stopped", 30), true); check("then the rules", Sim.run(ns.Transfer.busy, 5), true)

-- splitting by hand -----------------------------------------------------------
twoMails(); wait(0.5); Sim.hover(0, 3); bb("split 2"); check("would break the mail", said("Not split: wait until you have answered"), true); check("whole", select(2, Sim.get(0, 3)), 5)

Test.done()
