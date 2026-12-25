-- What the tests have in common. wowsim.lua is the game, this is how a test plays it.
local Sim = require("wowsim")
local Test = {}

local passed = 0
local ns -- of the addon as it was loaded last

function Test.check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end

-- Counts a check that a test has made by itself, for example in many random rounds.
function Test.pass() passed = passed + 1 end

-- At the end of every test file.
function Test.done() print(passed .. " checks passed") end

-- The player logs in. Returns the table the files of the addon share. missing: see Sim.load.
function Test.load(missing)
	ns = Sim.load("BagBrAIn", "BagBrAIn", missing)
	return ns
end

-- commands and messages ------------------------------------------------------
function Test.bb(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end

-- The same, but what is to be done at a place is permanent unless the text says once.
function Test.always(text)
	local place = text:match("^bank ") or text:match("^guild ") or text:match("^vendor ") or text:match("^mail ")
	Test.bb(place and not text:find(" once$") and text .. " always" or text)
end

function Test.said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end

-- items ----------------------------------------------------------------------
function Test.link(id) return (select(2, GetItemInfo(id))) end

-- The first n slots of a bag as text: "1x20 - 2x1"
function Test.row(bag, n)
	local t = {}
	for slot = 1, n do local id, count = Sim.get(bag, slot); t[slot] = id and id .. "x" .. count or "-" end
	return table.concat(t, " ")
end

-- time -----------------------------------------------------------------------
function Test.wait(seconds)
	seconds = seconds or 1
	local stop = Sim.now + seconds
	Sim.run(function() return Sim.now >= stop end, seconds + 1)
end

-- Whether something is still going on at the place the player visits. A question to the
-- player is not: nothing goes on until it is answered.
function Test.busy() return ns.Visit.active() or not Sim.popup and ns.Turn.busy() ~= nil or Sim.inFlight() > 0 end
function Test.finish() assert(Sim.run(function() return not Test.busy() end), "did not finish") end

-- a game for the tests of the places -----------------------------------------
-- Bags, bank and two tabs of the guild bank, all empty. Returns the same as Test.load.
Test.HERB = 32 -- the kind of bag for item 3
function Test.places(db)
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = db
	Sim.defineItem(1, { name = "Cloth", stack = 20, type = "Trade", price = 1 })
	Sim.defineItem(2, { name = "Sword", quality = 3, type = "Weapon", price = 9 })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = Test.HERB, type = "Trade" })
	Sim.defineItem(4, { name = "Potion", stack = 20, type = "Potion", price = 1 })
	Sim.defineItem(5, { name = "Letter", quest = true, type = "Trade", price = 1 })
	Sim.defineItem(6, { name = "Bound", type = "Trade", bind = ITEM_SOULBOUND, price = 1 })
	Sim.defineItem(6948, { name = "Hearthstone", type = "Trade", bind = ITEM_SOULBOUND, price = 1 })
	Sim.setBag(0, 12); Sim.setBag(-1, 28); Sim.setBag(5, 4, Test.HERB)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = 2 })
	return Test.load()
end

return Test
