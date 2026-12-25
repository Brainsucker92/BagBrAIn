-- Splitting the stack under the mouse, see "Splitting" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, bb, row = Test.check, Test.said, Test.bb, Test.row
local ns
local HERB = 32
local function setup()
	Sim.reset()
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20 })
	Sim.defineItem(2, { name = "Sword" })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = HERB })
	Sim.setBag(0, 4); Sim.setBag(1, 4); Sim.setBag(2, 2, HERB); Sim.setBag(-1, 4); Sim.setBag(5, 2)
	ns = Test.load()
	Sim.hover()
end
local function wait() assert(Sim.run(function() return Sim.inFlight() == 0 end)) end

setup() -- same bag first
Sim.put(1, 2, 1, 20); Sim.hover(1, 2); bb("split 5"); wait()
check("split", row(1, 4), "1x5 1x15 - -"); check("silent", #Sim.messages, 0); check("cursor", CursorHasItem(), nil); check("not recorded", #ns.char.history, 0)

Sim.hover(1, 2); bb("split"); wait(); check("without a number: one", row(1, 4), "1x5 1x14 1x1 -")

setup() -- same bag full: another one, but never a bag it does not fit in
Sim.put(0, 1, 1, 20); for slot = 2, 4 do Sim.put(0, slot, 2) end
Sim.hover(0, 1); bb("split 19"); wait(); check("other bag", row(0, 1) .. " " .. row(1, 1), "1x1 1x19")
for slot = 2, 4 do Sim.put(1, slot, 2) end
Sim.hover(1, 1); bb("split 3"); wait(); check("no slot", said("no free slot in your bags"), true); check("unchanged", row(1, 1) .. " " .. row(2, 2), "1x19 - -")
Sim.put(1, 1, 3, 10); Sim.hover(1, 1); bb("split 3"); wait(); check("herb bag", row(2, 1), "3x3"); check("rejected", Sim.stats.rejected, 0)

setup() -- twice in a row, before the server has answered: not into the same slot
Sim.put(0, 3, 1, 20); Sim.put(0, 4, 3, 20)
Sim.hover(0, 3); bb("split 5"); bb("split 5"); check("locked", said("locked"), true)
Sim.hover(0, 4); bb("split 6"); wait(); check("both", row(0, 4), "1x5 3x6 1x15 3x14")

setup() -- the bank, with its own buttons and with those of a bag addon
Sim.put(-1, 3, 1, 10); Sim.put(5, 1, 1, 10); Sim.openBank()
Sim.hover(-1, 3, "BankFrameItem3"); bb("split 4"); check("not during a visit", said("Not split: wait until the rules have been carried out"), true)
Sim.run(function() return not ns.Visit.active() end); bb("split 4"); wait(); check("bank", row(-1, 3), "1x4 - 1x6")
Sim.hover(-1, 3); bb("split 1"); wait(); check("bag addon", row(-1, 3), "1x4 1x1 1x5")
Sim.hover(5, 1); bb("split 2"); wait(); check("bank bag", row(5, 2), "1x8 1x2"); check("bags untouched", row(0, 4), "- - - -")

setup() -- nothing is moved
Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2)
local function refuses(name, text, reason) bb(text); check(name, said(reason), true); check(name .. ": no request", Sim.stats.requests, 0); check(name .. ": cursor", CursorHasItem(), nil) end
refuses("no item", "split 2", "move the mouse")
Sim.hover(0, 1); refuses("all of it", "split 5", "only 5"); refuses("more", "split 9", "only 5")
for _, text in ipairs({ "split 0", "split -1", "split 1.5", "split x" }) do refuses(text, text, "/bb split [<number>]") end
Sim.hover(0, 2); refuses("single item", "split 1", "only 1")
Sim.hover(0, 3); refuses("empty slot", "split 1", "move the mouse")
Sim.hover(0, 1, nil, 2); refuses("another frame", "split 2", "move the mouse")
Sim.hover(0, 1); PickupContainerItem(0, 2); bb("split 2"); check("cursor in use", said("on the cursor"), true); check("still held", CursorHasItem(), 1)

Test.done()
