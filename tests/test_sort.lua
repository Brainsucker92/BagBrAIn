-- Sorting, see "Sorting (0.1)" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, row = Test.check, Test.row
local ns
local HERB, GEM, ORE = 32, 512, 1024
local function setup(db)
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = db
	Sim.defineItem(1, { name = "Sword", quality = 3, level = 100, type = "Weapon" })
	Sim.defineItem(2, { name = "Cloth", stack = 20, type = "Trade Goods", subtype = "Cloth" })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = HERB, type = "Trade Goods", subtype = "Herb" })
	Sim.defineItem(4, { name = "Herb Bag", equip = "INVTYPE_BAG", family = HERB, type = "Container" })
	Sim.defineItem(5, { name = "Junk", quality = 0 })
	Sim.setBag(0, 16)
end
local function start() ns = Test.load(); SlashCmdList.BAGBRAIN("sort") end
local function finish(timeout) return Sim.run(function() return not ns.Sort.active() end, timeout) end
local function sort() start(); assert(finish(), "sorting did not end"); check("nothing in flight", Sim.inFlight(), 0) end
local function said(text) return Sim.lastMessage:find(text, 1, true) ~= nil end

setup() -- order, merging, no gaps
Sim.put(0, 3, 5); Sim.put(0, 5, 2, 15); Sim.put(0, 9, 2, 12); Sim.put(0, 12, 1); Sim.put(0, 16, 2, 4)
sort(); check("sorted", row(0, 6), "1x1 2x20 2x11 5x1 - -"); check("report", said("Bags sorted"), true)
local requests = Sim.stats.requests
SlashCmdList.BAGBRAIN("sort"); check("second click", said("nothing left to do"), true); check("no requests", Sim.stats.requests, requests)
check("idle", ns.Sort.active(), false)

setup() -- the button does the same
Sim.put(0, 3, 1); ns = Test.load(); BagBrAInButton:GetScript("OnClick")(BagBrAInButton, "RightButton"); finish()
check("button", Sim.get(0, 1), 1)

setup() -- special-purpose bags first, but not for a bag of that kind
Sim.setBag(1, 4, HERB)
Sim.put(0, 1, 3, 5); Sim.put(0, 2, 4); Sim.put(0, 4, 3, 18)
sort(); check("herbs in herb bag", row(1, 3), "3x20 3x3 -"); check("herb bag outside", row(0, 2), "4x1 -"); check("nothing rejected", Sim.stats.rejected, 0)

setup() -- items that fit two kinds of bags do not take the place of those that fit one
Sim.defineItem(10, { name = "A both", quality = 4, family = HERB + GEM }); Sim.defineItem(11, { name = "B herb", family = HERB })
Sim.setBag(0, 1); Sim.setBag(1, 1, HERB); Sim.setBag(2, 1, GEM)
Sim.put(0, 1, 1); Sim.put(1, 1, 11); Sim.put(2, 1, 10)
start(); check("full bags already fine", said("nothing left to do"), true)

setup() -- three kinds of bags blocking each other: one item is parked
Sim.defineItem(10, { name = "A", family = HERB + GEM }); Sim.defineItem(11, { name = "B", family = GEM + ORE })
Sim.defineItem(12, { name = "C", family = ORE + HERB })
Sim.setBag(0, 2); Sim.setBag(1, 1, HERB); Sim.setBag(2, 1, GEM); Sim.setBag(3, 1, ORE)
Sim.put(1, 1, 10); Sim.put(2, 1, 11); Sim.put(3, 1, 12)
sort(); check("four moves", Sim.stats.requests, 4); check("done", said("sorted"), true); check("parked item back", row(0, 2), "- -"); check("no rejection", Sim.stats.rejected, 0)

setup() -- same item with different enchants: a fixed order, so the second sort is idle
Sim.put(0, 1, 1, 1, "9:0:0:0:0:0:0"); Sim.put(0, 2, 1, 1, "5:0:0:0:0:0:0"); Sim.put(0, 4, 1, 1, "7:0:0:0:0:0:0")
sort(); SlashCmdList.BAGBRAIN("sort"); check("enchants", said("nothing left to do"), true)

setup() -- a slot that is right is left alone, a swap that fixes both is preferred, everything in parallel
for i = 1, 8 do Sim.defineItem(100 + i, { name = "Item " .. i }) end
for i, n in ipairs({ 2, 1, 4, 3, 6, 5, 7, 8 }) do Sim.put(0, i, 100 + n) end
start(); check("three swaps at once", Sim.inFlight(), 3); finish()
check("three requests", Sim.stats.requests, 3); check("one round trip", Sim.now < 0.2, true)

setup() -- merges run at the same time, too
for i = 1, 4 do Sim.put(0, i, 2, 10) end; Sim.put(0, 5, 1)
start(); check("only merges first", Sim.inFlight(), 2); finish(); check("merged", row(0, 4), "1x1 2x20 2x20 -")

setup() -- never many moves at once: their events would freeze a game with many addons
for i = 1, 16 do Sim.defineItem(100 + i, { name = ("Item %02d"):format(i) }); Sim.put(0, 17 - i, 100 + i) end
start(); local most = Sim.inFlight()
while ns.Sort.active() do Sim.step(); most = math.max(most, Sim.inFlight()) end
check("at most four at once", most, 4); check("all eight swaps", Sim.stats.requests, 8); check("in order", Sim.get(0, 16), 116)

setup() -- bank while it is open, bags untouched; closing it stops
Sim.setBag(-1, 28); Sim.setBag(5, 8)
Sim.put(-1, 4, 2, 5); Sim.put(5, 3, 1); Sim.put(0, 7, 1)
ns = Test.load(); Sim.openBank(); SlashCmdList.BAGBRAIN("sort"); finish()
check("bank", row(-1, 3), "1x1 2x5 -"); check("bags untouched", Sim.get(0, 7), 1); check("bank report", said("Bank sorted"), true)
Sim.put(-1, 9, 1); SlashCmdList.BAGBRAIN("sort"); Sim.closeBank()
check("bank closed", said("the bank was closed"), true); check("stopped", ns.Sort.active(), false)

setup() -- loot while sorting
Sim.put(0, 5, 2, 15); Sim.put(0, 9, 2, 12); Sim.put(0, 12, 1); start(); Sim.step()
Sim.put(0, 2, 2, 3); Sim.put(0, 1, 5); Sim.fire("BAG_UPDATE", 0); finish()
check("loot sorted in", row(0, 5), "1x1 2x20 2x10 5x1 -")

setup() -- combat
Sim.put(0, 3, 1); Sim.put(0, 1, 5); Sim.put(0, 9, 2, 3); Sim.setCombat(true); start(); check("no move in combat", Sim.stats.requests, 0)
check("says so", said("pauses"), true)
check("waits", finish(30), false); check("still nothing", Sim.stats.requests, 0)
Sim.setCombat(false); finish(); check("continued", row(0, 4), "1x1 2x3 5x1 -")

setup() -- the player's cursor is left alone
Sim.put(0, 3, 1); Sim.put(0, 6, 5); ns = Test.load(); PickupContainerItem(0, 6); SlashCmdList.BAGBRAIN("sort")
check("waits for cursor", finish(15), false); check("still held", CursorHasItem(), 1)
ClearCursor(); finish(); check("after cursor", row(0, 3), "1x1 5x1 -")
Sim.put(0, 8, 1); Sim.targeting = true; requests = Sim.stats.requests; SlashCmdList.BAGBRAIN("sort"); Sim.step()
check("spell waiting for a target", Sim.stats.requests, requests)

setup() -- what something else has locked is not touched
Sim.put(0, 5, 1); Sim.put(0, 6, 5); Sim.put(0, 9, 2, 3); ns = Test.load(); Sim.openMail(); PickupContainerItem(0, 6); ClickSendMailItemButton(1); check("locked", select(3, GetContainerItemInfo(0, 6)), 1)
Sim.messages = {}; SlashCmdList.BAGBRAIN("sort"); finish(5); check("left alone", Sim.stats.busy, 0); check("the others are sorted", row(0, 2), "1x1 2x3"); ClearSendMail(); Sim.closeMail(); finish(); check("then this one", row(0, 4), "1x1 2x3 5x1 -")

setup() -- the server refuses one item: the others are sorted, then it is named
Sim.put(0, 3, 1); Sim.put(0, 6, 5); Sim.put(0, 9, 2, 3); Sim.onRequest = function(id) return id == 1 end
start(); check("gives up", finish(14), true); check("after 10 seconds", Sim.now > 10, true)
check("names the item", said("[Sword]") and said("cannot be moved"), true)
check("keeps the rest", Sim.totals()[2], 3)

setup() -- no answer at all
Sim.latency = 1000; Sim.put(0, 3, 1); start(); check("no answer", finish(14), true); check("names it", said("[Sword]"), true)

setup() -- slow server: no request twice
Sim.latency = 3; Sim.put(0, 3, 1); Sim.put(0, 6, 5); sort(); check("slow", row(0, 3), "1x1 5x1 -"); check("busy", Sim.stats.busy, 0)
check("two requests", Sim.stats.requests, 2)

setup() -- the two slots of a swap are updated one after the other: no move is wasted
Sim.setBag(1, 16); Sim.updateDelay = 0.3
for i = 0, 31 do
	Sim.defineItem(100 + i, { name = ("Item %02d"):format(i) })
	Sim.put(i < 16 and 0 or 1, i % 16 + 1, 100 + (i * 13 + 5) % 32)
end
sort(); check("each move puts an item into place", Sim.stats.requests < 32, true); check("in order", Sim.get(1, 16), 131)

setup() -- item data arrives late
Sim.defineItem(6, { name = "Late", uncached = true }); Sim.put(0, 4, 6); start(); Sim.step(); check("waits for data", ns.Sort.active(), true)
Sim.defineItem(6, { name = "Late" }); finish(); check("sorted later", Sim.get(0, 1), 6)

-- Random bags: nothing lost, nothing rejected, sorted, idle the second time.
math.randomseed(1)
local families = { 0, 0, 0, HERB, GEM, ORE, HERB + GEM, GEM + ORE }
for round = 1, 400 do
	setup()
	Sim.latency = ({ 0.02, 0.1, 0.4 })[math.random(3)]
	Sim.updateDelay = round % 3 == 0 and 0.1 or nil
	for id = 1, 40 do
		Sim.defineItem(id, { name = "N" .. math.random(20), quality = math.random(0, 4), level = math.random(3), type = "T" .. math.random(3),
			stack = ({ 1, 1, 5, 20 })[math.random(4)], family = families[math.random(#families)] })
	end
	local bags = { [0] = 0, 0, families[math.random(3, 6)], families[math.random(3, 6)], families[math.random(3, 6)] }
	local fill = math.random()
	if round % 4 == 0 then fill = 1 end
	for bag = 0, 4 do
		local size = math.random(4, 24)
		Sim.setBag(bag, size, bags[bag])
		for slot = 1, size do
			for _ = 1, 60 do
				local id = math.random(40)
				if math.random() < fill and (bags[bag] == 0 or bit.band(GetItemFamily(id), bags[bag]) ~= 0) then
					local max = select(8, GetItemInfo(id))
					Sim.put(bag, slot, id, math.random(3) == 1 and max or math.random(max))
					break
				elseif fill < 1 then break end
			end
		end
	end
	local before = Sim.totals()
	sort()
	if not (said("Bags sorted") or said("nothing left")) then error("round " .. round .. ": " .. Sim.lastMessage) end
	local after = Sim.totals()
	for id = 1, 40 do if before[id] ~= after[id] then error("round " .. round .. ": item " .. id .. " changed") end end
	if Sim.stats.rejected + Sim.stats.busy > 0 then error("round " .. round .. ": rejected or busy") end
	local first = {}
	for bag = 0, 4 do first[bag] = row(bag, 24) end
	SlashCmdList.BAGBRAIN("sort")
	if not said("nothing left") then error("round " .. round .. ": not stable") end
	for bag = 0, 4 do
		local gap = false
		for slot = 1, GetContainerNumSlots(bag) do
			if not Sim.get(bag, slot) then gap = true elseif gap then error("round " .. round .. ": gap") end
		end
	end
	Test.pass()
end
Test.done()
