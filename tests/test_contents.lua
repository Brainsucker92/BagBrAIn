-- Contents.lua: what is in the bank and guild bank is remembered as it was last seen, see
-- "Contents" in GLOSSARY.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, link, bb, wait = Test.check, Test.said, Test.link, Test.bb, Test.wait
local ns
local function setup()
	ns = Test.places(); Sim.setGuildTab(3, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(4, { canDeposit = true, remaining = -1 })
end
-- What is remembered as "1x20 3x5", by ID. Without a number: "1x?"
local function seen(place)
	local ids, t = {}, {}; local found = ns.Contents.of(place)
	for id in pairs(found) do ids[#ids + 1] = id end; table.sort(ids)
	for i, id in ipairs(ids) do t[i] = id .. "x" .. (found[id].count or "?") end
	return table.concat(t, " ")
end

setup() -- the bags are looked at now, the others only while they are open
Sim.put(0, 1, 1, 5); Sim.put(0, 2, 1, 6); Sim.put(-1, 1, 4, 20); Sim.put(5, 1, 3, 2); check("bags", seen("bags"), "1x11"); check("bank: not yet", seen("bank"), "")
check("name", ns.Contents.of("bags")[1].name .. ns.Contents.of("bags")[1].stack, "Cloth20"); Sim.openBank(); check("at once", seen("bank"), "3x2 4x20"); Sim.closeBank(); check("kept", seen("bank"), "3x2 4x20")
Sim.put(-1, 1, 4, 7); check("as last seen", seen("bank"), "3x2 4x20"); Sim.openBank(); check("seen again", seen("bank"), "3x2 4x7"); Sim.closeBank()

-- however soon the bank is closed after a rule was carried out
for _, delay in ipairs({ 0, 0.1, 0.3, 0.6 }) do
	setup(); bb("bank deposit " .. link(1)); Sim.put(0, 1, 1, 5); Sim.put(-1, 3, 4, 1); Sim.openBank(); assert(Sim.run(function() return said("Deposited") end, 10))
	if delay > 0 then wait(delay) end; Sim.closeBank(); check("closed after " .. delay, seen("bank"), "1x5 4x1")
end

setup() -- a rule goes through all tabs, faster than anybody could look
Sim.put(101, 1, 1, 20); Sim.put(102, 1, 2); Sim.put(103, 1, 3, 9); Sim.put(104, 1, 4, 5); Sim.put(104, 2, 1, 2); Sim.defineItem(8, { name = "Gem", stack = 20 })
bb("guild withdraw " .. link(8) .. " 5"); Sim.openGuildBank(); Test.finish(); Sim.closeGuildBank(); check("all tabs", seen("guild"), "1x22 2x1 3x9 4x5")
bb("guild withdraw potion 2"); check("found by name", ns.char.rules[1].conditions[1][3], 4)

setup() -- the player leafs through the tabs; one that looks empty erases nothing
Sim.put(101, 1, 1, 20); Sim.put(102, 1, 4, 5); Sim.openGuildBank(); QueryGuildBankTab(1); wait(0.2); SetCurrentGuildBankTab(2); QueryGuildBankTab(2); wait(0.2); Sim.closeGuildBank()
check("both", seen("guild"), "1x20 4x5"); Sim.put(101, 1); Sim.guildTab = 1; Sim.openGuildBank(); QueryGuildBankTab(1); wait(1); Sim.closeGuildBank(); check("empty: kept", seen("guild"), "1x20 4x5")

setup() -- an item the client does not know yet is noted as soon as it does
Sim.defineItem(8, { name = "Gem", stack = 20, uncached = true }); Sim.put(-1, 1, 8, 3); Sim.put(-1, 2, 1, 4); Sim.put(101, 1, 8, 6); Sim.openBank(); wait(1); check("not known", seen("bank"), "1x4")
Sim.defineItem(8, { name = "Gem", stack = 20 }); wait(1); check("now it is", seen("bank"), "1x4 8x3"); Sim.closeBank()

setup() -- saved by an older version, without numbers
ns.char.names = { bank = { [1] = { "Cloth", 20 } }, guild = { { [4] = { "Potion", 20 } }, { [4] = { "Potion", 20, 6 }, [3] = { "Herb", 20 } } } }
check("bank", seen("bank"), "1x?"); check("guild bank", seen("guild"), "3x? 4x6")

-- what the player puts into the bank: the difference between opening and closing
local function net(id) local item = ns.Contents.deposited()[id]; return item and item.count or 0 end
local function carry(from, to) PickupContainerItem(from[1], from[2]); PickupContainerItem(to[1], to[2]); wait(0.5) end
setup(); check("never opened", net(1), 0); Sim.put(0, 1, 1, 5); Sim.put(0, 2, 4, 3); Sim.put(-1, 9, 4, 2); Sim.openBank(); check("nothing yet", net(1), 0)
carry({ 0, 1 }, { -1, 1 }); check("deposited", net(1), 5); carry({ 0, 2 }, { -1, 2 }); carry({ -1, 2 }, { 0, 2 }); check("and taken out again", net(4), 0)
Sim.put(0, 1, 1, 9); Sim.fire("BAG_UPDATE", 0); wait(0.1); check("looted meanwhile: rather too few", net(1), -4); Sim.closeBank(); check("still there after closing", net(1), -4); Sim.openBank(); check("begins again", net(1), 0)

Test.done()
