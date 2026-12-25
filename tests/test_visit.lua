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

-- using an item is recorded only where a right click uses it
local function use() ns.char.history = {}; UseContainerItem(0, 1); return labels() end
for _, window in ipairs({ { "TRADE_SHOW", "TRADE_CLOSED" }, { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }, { "MAIL_SHOW", "MAIL_CLOSED" }, { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" } }) do
	setup(); Sim.put(0, 1, 4, 5); Sim.fire(window[1]); check(window[1] .. ": not used", use(), ""); Sim.fire(window[2]); check(window[2] .. ": used", use(), "keep 4x1")
end

Test.done()
