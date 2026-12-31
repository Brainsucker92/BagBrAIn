-- Visit.lua: a place is opened and closed once for everybody, and in the right order. See
-- "Visit" in GLOSSARY.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb, wait = Test.check, Test.said, Test.link, Test.bb, Test.wait
local ns
local function setup() ns = Test.places() end
local function labels() local t = {}; for i, e in ipairs(ns.char.history) do t[i] = e.label .. " " .. e.id .. "x" .. e.count end return table.concat(t, ", ") end

-- where the player is
local places = { bank = { Sim.openBank, Sim.closeBank }, guild = { Sim.openGuildBank, Sim.closeGuildBank }, vendor = { Sim.openMerchant, Sim.closeMerchant }, mail = { Sim.openMail, Sim.closeMail } }
setup(); check("nowhere", ns.Visit.at(), false)
for kind, place in pairs(places) do
	for other in pairs(places) do check(kind .. ": not yet at " .. other, ns.Visit.at(other), false) end
	place[1](); check("at " .. kind, ns.Visit.at(kind), true); check(kind .. " is somewhere", ns.Visit.at(), true)
	place[2](); check("left " .. kind, ns.Visit.at(kind), false); check(kind .. " left: nowhere", ns.Visit.at(), false)
end

-- The bank is closed while a deposit by rule cannot be told apart from loot: it must not look
-- like a deposit by hand.
for _, seconds in ipairs({ 1, 8 }) do
	setup(); Sim.put(0, 1, 1, 20); bb("bank deposit " .. link(1)); Sim.openBank()
	local loot = CreateFrame("Frame"); loot:RegisterEvent("BAG_UPDATE"); loot:SetScript("OnEvent", function() if not Sim.get(0, 1) then Sim.put(0, 1, 1, 5) end end)
	wait(seconds); Sim.closeBank(); wait(1); check("in the bank", select(2, Sim.get(-1, 1)), 20); check("closed after " .. seconds .. ": not by hand", labels(), "")
end

-- The rule counts what was under way before it is decided whether it is done.
setup(); Sim.put(0, 1, 1, 20); Sim.latency = 3; bb("bank deposit " .. link(1) .. " 20"); Sim.messages = {}; Sim.openBank(); wait(1); Sim.closeBank()
check("rule gone at once", #ns.char.rules, 0); check("honest", said("has not confirmed"), true); check("told why", said("the bank was closed"), true)

-- by hand: recorded once, also if the game says twice that the bank was closed
setup(); Sim.put(0, 1, 1, 5); Sim.openBank(); PickupContainerItem(0, 1); PickupContainerItem(-1, 1); wait(0.5); Sim.closeBank(); check("by hand", labels(), "bank 1x5")
Sim.fire("BANKFRAME_CLOSED"); check("only once", labels(), "bank 1x5"); Sim.openBank(); Sim.closeBank(); check("nothing new", labels(), "bank 1x5")

-- sorting the bank ends as well, whoever has the turn
setup(); Sim.put(-1, 5, 1, 5); Sim.put(-1, 7, 2); Sim.latency = 1; Sim.openBank(); bb("sort"); wait(0.2); Sim.messages = {}; Sim.closeBank(); check("sorting stops", said("Sorting stopped: the bank was closed."), true); check("idle", ns.Turn.busy(), nil)

-- A command while the rules are being carried out: the round is finished, then there is another
-- one. Whenever it comes, both are done, and nothing wrong is said about the first one.
local function game(latency) -- 20 cloth and 20 potions in the first of six tabs, in the bank and, with a sword, in the bags
	setup(); Sim.latency = latency; for tab = 3, 6 do Sim.setGuildTab(tab, { canDeposit = true, remaining = -1 }) end
	Sim.put(101, 1, 1, 20); Sim.put(101, 2, 4, 20); Sim.put(-1, 1, 1, 20); Sim.put(-1, 2, 4, 20)
end
local function has() return GetItemCount(1) .. " cloth, " .. GetItemCount(4) .. " potions, " .. #ns.char.rules .. " rules" end
for _, latency in ipairs({ 0.1, 0.8 }) do
	for after = 0, 7, 0.5 do
		local when = ", " .. latency .. ", " .. after
		game(latency); Sim.openGuildBank(); bb("guild withdraw " .. link(1) .. " 50"); wait(after); SlashCmdList.BAGBRAIN("guild withdraw " .. link(4) .. " 5"); Test.finish(); check("guild bank" .. when, has(), "20 cloth, 5 potions, 0 rules"); check("nothing wrong said" .. when, said("is not in"), false)
		game(latency); Sim.put(106, 1, 4, 3); Sim.openGuildBank(); bb("guild withdraw " .. link(1) .. " 50"); wait(after); SlashCmdList.BAGBRAIN("guild withdraw " .. link(4) .. " 50"); Test.finish(); check("in two tabs" .. when, has(), "20 cloth, 23 potions, 0 rules"); check("nor here" .. when, said("is not in"), false)
		game(latency); Sim.openBank(); bb("bank withdraw " .. link(1) .. " 5"); wait(after); SlashCmdList.BAGBRAIN("bank withdraw " .. link(4) .. " 5"); Test.finish(); check("bank" .. when, has(), "5 cloth, 5 potions, 0 rules")
		game(latency); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 4, 20); Sim.openMerchant(); bb("vendor sell " .. link(1) .. " 5"); wait(after); SlashCmdList.BAGBRAIN("vendor sell " .. link(4) .. " 5"); Test.finish(); check("vendor" .. when, has(), "15 cloth, 15 potions, 0 rules")
		game(latency); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 4, 20); Sim.openMail(); bb("mail Bob " .. link(1) .. " 5"); wait(after); SlashCmdList.BAGBRAIN("mail Bob " .. link(4) .. " 5"); wait(2)
		check("asks for both" .. when, Sim.popup.text:find("Bob: 2") ~= nil, true); Sim.answer(true); Test.finish(); check("mail" .. when, has(), "15 cloth, 15 potions, 0 rules")
	end
end
game(0.1); Sim.put(0, 1, 1, 20); Sim.put(0, 2, 4, 20); Sim.openMail(); bb("mail Bob " .. link(1)); wait(0.3); SlashCmdList.BAGBRAIN("mail Bob " .. link(4)); wait(3); check("before it has begun: one round for both", select(2, table.concat(Sim.messages, "\n"):gsub("For Bob:", "")), 2)
game(0.1); Sim.openGuildBank(); bb("guild withdraw " .. link(1) .. " 50"); wait(1.5); SlashCmdList.BAGBRAIN("guild withdraw " .. link(3) .. " 5"); Test.finish()
check("what is really not there is said", select(2, table.concat(Sim.messages, "\n"):gsub("Herb%]|h|r is not in the guild bank", "")), 1); check("only that", said("[Cloth]|h|r is not"), false)
game(0.1); Sim.put(0, 1, 2); for slot = 1, 98 do Sim.put(102, slot, 3, 20) end; Sim.openGuildBank(); bb("guild withdraw " .. link(1) .. " 50"); wait(0.6); SlashCmdList.BAGBRAIN("guild deposit " .. link(2) .. " tab 2"); Test.finish()
check("tried once", select(2, table.concat(Sim.messages, "\n"):gsub("tab 2 is full", "")), 1)
for name, stop in pairs({ stop = function() bb("stop") end, closing = Sim.closeGuildBank, ["another tab"] = function() SetCurrentGuildBankTab(5); QueryGuildBankTab(5) end }) do
	game(0.1); Sim.openGuildBank(); bb("guild withdraw " .. link(1) .. " 50"); wait(1.5); SlashCmdList.BAGBRAIN("guild withdraw " .. link(4) .. " 5"); stop(); Test.finish(); wait(5); check(name .. " ends that as well", GetItemCount(4), 0)
end

-- using an item is recorded only where a right click uses it
local function use() ns.char.history = {}; UseContainerItem(0, 1); return labels() end
for _, window in ipairs({ { "TRADE_SHOW", "TRADE_CLOSED" }, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" }, { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" } }) do
	setup(); Sim.put(0, 1, 4, 5); Sim.fire(window[1]); check(window[1] .. ": not used", use(), ""); Sim.fire(window[2]); check(window[2] .. ": used", use(), "keep 4x1")
end

-- Conditions on the number carried: small rests into the bank, the others in the mail.
local function rests(...) -- the stacks of herbs in the bags, and both rules
	setup(); Sim.latency = 0.3; Sim.setBag(1, 16); Sim.setBag(2, 16)
	for i, n in ipairs({ ... }) do Sim.put(i > 16 and 2 or 1, (i - 1) % 16 + 1, 3, n) end
	bb("rule add bank type=Trade count<5"); bb("rule add mail Bob type=Trade count>=5"); Sim.messages = {}
end
local function atBank() Sim.openBank(); Test.finish(); Sim.closeBank(); wait(1) end
rests(2, 2); atBank(); check("a rest", GetItemCount(3), 0)
rests(3, 2); atBank(); check("two stacks, but five", GetItemCount(3), 5); check("nothing to say", #Sim.messages, 0)
rests(20, 3); atBank(); check("the small stack stays as well", GetItemCount(3), 23)
rests(20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 20, 3); Sim.openMail(); Test.finish(); Sim.answer(true); Test.finish()
check("the last few go with the others", GetItemCount(3), 0); check("in two mails", #Sim.sentMail, 2); check("no complaint", said("Not mailed"), false)
Sim.setBag(1, 16); Sim.put(1, 1, 3, 2); wait(0.1); bb("rule preview"); check("then it is counted anew", said("2. mail"), true); check("for the bank", #ns.Rules.preview()[ns.char.rules[1]], 1)
rests(20, 20, 3); bb("rule remove 1"); bb("rule remove 1"); bb("rule add bank type=Trade count>5"); atBank(); check("many into the bank: all of them", GetItemCount(3), 0); check("without a complaint", said("does not apply"), false)
rests(20, 3); Sim.openBank(); Test.finish(); Sim.put(0, 1); Sim.put(1, 1); bb("bank deposit " .. link(1)); Test.finish(); check("the next round counts anew", GetItemCount(3), 0); Sim.closeBank()

Test.done()
