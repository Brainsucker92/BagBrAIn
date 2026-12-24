-- Slots.lua: bags and guild bank through the same functions.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns, Slots
local HERB = 32
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20 })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = HERB })
	Sim.setBag(0, 4); Sim.setBag(1, 2, HERB); Sim.setBag(-1, 28)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = -1 })
	ns = Sim.load("BagBrAIn", "BagBrAIn"); Slots = ns.Slots
	Sim.guildTab = 1
end
local function load(tab)
	local loaded = Slots.load(tab)
	local result
	Sim.run(function() result = loaded(); return result ~= nil end, 20)
	return result
end
local function rest() Sim.run(function() return Sim.inFlight() == 0 end) end

setup()
local bags = Slots.bags(ns.BAGS)
check("number", #bags, 6); check("special bags first", bags[1].bag, 1); check("then the others", bags[3].bag, 0)
local seen, double = {}, 0
for _, list in ipairs({ bags, Slots.bags(ns.BANK), Slots.tab(1), Slots.tab(2) }) do
	for _, slot in ipairs(list) do if seen[slot.id] then double = double + 1 end seen[slot.id] = true end
end
check("every id once", double, 0); check("a whole tab", #Slots.tab(1), 98)
Sim.put(0, 1, 1); Sim.put(0, 2, 3)
check("herb fits", Slots.fits(bags[1], (Slots.read(bags[4]))), true); check("cloth does not", Slots.fits(bags[1], (Slots.read(bags[3]))), false)

-- the same move for each kind of slot
for name, ends in pairs({ bags = { { 0, 1 }, { 0, 4 } }, deposit = { { 0, 1 }, { 101, 7 } }, withdraw = { { 101, 7 }, { 0, 3 } }, tab = { { 101, 7 }, { 101, 8 } } }) do
	setup(); Sim.openGuildBank(); Sim.put(ends[1][1], ends[1][2], 1, 5); check(name .. " loaded", load(1), true)
	local function at(p) return p[1] > 100 and Slots.tab(1)[p[2]] or { bag = p[1], slot = p[2] } end
	local from, to = at(ends[1]), at(ends[2])
	check(name .. " empty", Slots.read(to), nil); check(name .. " started", Slots.move(from, to, 2), true)
	check(name .. " locked", select(3, Slots.read(from)), true); check(name .. " cursor", Slots.cursorBusy(), false); rest()
	check(name .. " rest", select(2, Slots.read(from)), 3); check(name .. " moved", select(2, Slots.read(to)), 2)
	check(name .. " all", Slots.move(from, to), true); rest(); check(name .. " merged", select(2, Slots.read(to)), 5); check(name .. " empty now", Slots.read(from), nil)
end

-- refused by the game: nothing stays on the cursor, and the player's own moves are recorded again
setup(); check("nothing there", Slots.move({ bag = 0, slot = 1 }, { bag = 0, slot = 2 }), false); check("cursor", Slots.cursorBusy(), false); check("recording", ns.acting, false)
local ok, problem = pcall(ns.act, function() error("broken") end)
check("the error is not hidden", not ok and problem:find("broken") ~= nil, true); check("recording after an error", ns.acting, false)
Sim.put(0, 1, 1, 5); PickupContainerItem(0, 1); check("item on the cursor", Slots.cursorBusy(), true); ClearCursor(); check("free again", Slots.cursorBusy(), false)

-- contents, and an item the client does not know yet
setup(); Sim.put(0, 1, 1, 5); local content, locked = Slots.content(Slots.bags({ 0 })); check("content", content[201].count, 5); check("nothing locked", next(locked), nil)

-- a tab that looks empty is asked for twice, one that never comes is not read
setup(); Sim.openGuildBank(); Sim.put(101, 1, 1); Sim.guildQueries = 0; check("full tab", load(1), true); check("one query", Sim.guildQueries, 1)
Sim.guildTab = 2; Sim.guildQueries = 0; check("empty tab", load(2), true); check("two queries", Sim.guildQueries, 2)
Sim.guildTabs[1].silent = true; Sim.guildTab = 1; check("no answer", load(1), false)

print(passed .. " checks passed")
