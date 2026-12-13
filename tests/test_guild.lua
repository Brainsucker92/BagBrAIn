-- Guild bank, see "Guild bank" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns
local HERB = 32
local function setup()
	Sim.reset()
	Sim.latency = 0.1
	BagBrAInDB = nil
	Sim.defineItem(1, { name = "Cloth", stack = 20 })
	Sim.defineItem(2, { name = "Sword", quality = 3 })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = HERB })
	Sim.defineItem(4, { name = "Bound", bind = ITEM_SOULBOUND })
	Sim.defineItem(5, { name = "Letter", quest = true })
	Sim.setBag(0, 8)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = false, remaining = 2 })
	ns = Sim.load("BagBrAIn", "BagBrAIn")
	Sim.openGuildBank()
end
local function bb(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function link(id) return (select(2, GetItemInfo(id))) end
local function finish() assert(Sim.run(function() return not ns.Guild.busy() and Sim.inFlight() == 0 end)) end
local function guild(verb, id, number) bb("guild " .. verb .. " " .. link(id) .. " " .. (number or "")); finish() end
local function row(bag, n)
	local t = {}
	for slot = 1, n do local id, count = Sim.get(bag, slot); t[slot] = id and id .. "x" .. count or "-" end
	return table.concat(t, " ")
end

setup() -- nothing happens by itself
Sim.put(0, 1, 1, 5); Sim.put(101, 1, 2); local stop = Sim.now + 3; Sim.run(function() return Sim.now > stop end); check("nothing by itself", Sim.stats.requests, 0)

setup() -- deposit: everything, onto stacks only if all of it fits there
Sim.put(0, 1, 1, 5); Sim.put(0, 3, 1, 20); Sim.put(0, 4, 2); Sim.put(101, 1, 2); Sim.put(101, 2, 1, 15)
guild("deposit", 1)
check("tab", row(101, 4), "2x1 1x20 1x20 -"); check("bags", row(0, 4), "- - - 2x1"); check("report", said("Deposited " .. link(1) .. " x25"), true)
check("no complaint", said("Stopped"), false); check("two moves", Sim.stats.requests, 2); check("not recorded", #ns.char.history, 0)

setup() -- one at a time, and nothing reported before the answer
Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 20); bb("guild deposit " .. link(1)); check("one request", Sim.inFlight(), 1); check("silent", #Sim.messages, 0)
bb("guild deposit " .. link(1)); check("not twice", said("Still moving"), true); bb("sort"); finish()
Sim.run(function() return not ns.Sort.active() end); check("all", row(101, 3), "1x20 1x20 -"); check("no clash", Sim.stats.busy + Sim.stats.rejected, 0)

setup() -- a number; the number may come first
Sim.put(0, 1, 1, 20); Sim.put(0, 2, 1, 7); guild("deposit", 1, 7); check("the stack of that size", row(0, 2), "1x20 -")
guild("deposit", 1, 4); check("split", row(0, 1) .. " " .. row(101, 2), "1x16 1x11 -")
bb("guild deposit 2 " .. link(1)); finish(); check("number first", row(0, 1), "1x14")
guild("deposit", 1, 50); check("says how many there were", said("there were only 14"), true); check("rest", row(101, 3), "1x13 1x14 -")

setup() -- a full tab: fills what is there, then stops
for slot = 1, 98 do Sim.put(101, slot, 2) end
Sim.put(101, 5, 1, 12); Sim.put(101, 9, 1, 17); Sim.put(0, 1, 1, 20); guild("deposit", 1)
check("filled", select(2, Sim.get(101, 5)) + select(2, Sim.get(101, 9)), 40); check("left", row(0, 1), "1x9"); check("says full", said("tab is full"), true); check("says moved", said("x11"), true)
check("nothing swapped", Sim.stats.rejected, 0)

setup() -- what is not deposited
Sim.equipped = { [16] = 2 }; bb("rule add keep 20 item=1")
for slot, case in ipairs({ { 4, "bound to you" }, { 5, "bound to you" }, { 2, "equipped" }, { 1, "rule 1 says keep" } }) do
	Sim.put(0, slot, case[1]); guild("deposit", case[1]); check("refused: " .. case[2], said(case[2]), true); check("still there", Sim.get(0, slot), case[1])
end
guild("deposit", 3); check("not there", said("not in your bags"), true); check("no request", Sim.stats.requests, 0)

setup() -- withdraw: one stack, a number, all
Sim.put(101, 1, 1, 8); Sim.put(101, 2, 1, 20); Sim.put(101, 3, 1, 20); Sim.put(101, 4, 2)
guild("withdraw", 2); check("one sword", row(0, 2), "2x1 -"); guild("withdraw", 1); check("one stack", row(0, 3), "2x1 1x20 -"); check("in one move", Sim.stats.requests, 2)
guild("withdraw", 1, 3); check("number", row(0, 3), "2x1 1x20 1x3"); guild("withdraw", 1, "all"); check("all", row(101, 4), "- - - -"); check("all here", Sim.totals()[1], 48)
check("bags", row(0, 5), "2x1 1x20 1x20 1x8 -"); check("report", said("Withdrew " .. link(1) .. " x25"), true)

setup() -- herbs go to the herb bag, other things do not
Sim.setBag(1, 2, HERB); Sim.put(101, 1, 3, 5); Sim.put(101, 2, 1, 5); guild("withdraw", 3); guild("withdraw", 1)
check("herb bag", row(1, 2), "3x5 -"); check("normal bag", row(0, 2), "1x5 -"); check("accepted", Sim.stats.rejected, 0)

setup() -- permissions and the daily limit
Sim.guildTab = 2; Sim.put(0, 1, 2); for slot = 1, 5 do Sim.put(102, slot, 1, 20) end
guild("deposit", 2); check("may not deposit", said("may not deposit"), true)
guild("withdraw", 1, "all"); check("two a day", Sim.guildTabs[2].remaining, 0); check("got", Sim.get(0, 2) and Sim.get(0, 3), 1); check("says why", said("anything more") and said("x40"), true)
check("server never asked in vain", Sim.stats.rejected, 0)
Sim.guildTabs[2].hidden = true; guild("withdraw", 1); check("hidden", said("cannot see"), true)

setup() -- full bags
for slot = 1, 8 do Sim.put(0, slot, 2) end; Sim.put(101, 1, 1, 5); guild("withdraw", 1); check("bags full", said("bags are full"), true); check("still in the tab", row(101, 1), "1x5")

setup() -- closing, changing the tab, stopping
local function three() for slot = 1, 3 do Sim.put(0, slot, 1, 20) end; bb("guild deposit " .. link(1)) end
three(); Sim.closeGuildBank(); check("closed", said("was closed"), true); check("over", ns.Guild.busy(), false); finish()
check("must be open", (guild("deposit", 1)), nil); check("says so", said("Open the guild bank"), true)
setup(); three(); Sim.guildTab = 2; finish(); check("tab changed", said("another tab") and said("x20"), true); check("only one", row(101, 2), "1x20 -")
setup(); three(); bb("stop"); finish(); check("stopped", said("as you asked") and said("x20"), true); bb("stop"); check("back to sorting", said("Not sorting"), true)
Sim.guildTab = 3; guild("deposit", 1); check("no such tab", said("Open a tab"), true)

setup() -- the server refuses or does not answer
Sim.onRequest = function() return true end; Sim.put(0, 1, 1, 5); guild("deposit", 1)
check("refused", said("did not confirm") and said("Nothing moved"), true); check("asked again for the tab", Sim.guildQueries, 1); check("kept", row(0, 1), "1x5")

setup() -- updates one after the other, and somebody else is using the tab
Sim.updateDelay = 0.4; Sim.put(0, 1, 1, 15); Sim.put(0, 2, 1, 15); guild("deposit", 1); check("late updates", row(101, 3), "1x15 1x15 -")
Sim.updateDelay = nil; Sim.put(0, 1, 2); bb("guild deposit " .. link(2)); Sim.put(101, 3, 1, 9); finish()
check("slot taken by another player: nothing lost", Sim.totals()[2], 1); check("told", said("did not confirm"), true)

setup() -- the cursor is left alone; an item from the guild bank is not mistaken for one from the bags
Sim.put(0, 1, 1, 5); Sim.put(0, 2, 2); PickupContainerItem(0, 2); guild("deposit", 1); check("cursor", said("on the cursor"), true); check("still held", CursorHasItem(), 1)
ClearCursor(); Sim.put(101, 1, 1, 5); PickupGuildBankItem(1, 1); DeleteCursorItem(); finish(); Sim.put(0, 2, nil); Sim.fire("BAG_UPDATE", 0); check("no wrong entry", #ns.char.history, 0)

setup() -- usage
for _, text in ipairs({ "guild", "guild deposit", "guild withdraw cloth", "guild deposit " .. link(1) .. " 0", "guild deposit " .. link(1) .. " some", "guild deposit " .. link(1) .. link(2) }) do
	bb(text); check("usage: " .. text, said("/bb guild deposit <item link>"), true)
end

-- Random moves: nothing lost, nothing refused by the server, exactly what was asked for.
math.randomseed(2)
for round = 1, 300 do
	setup()
	Sim.setBag(1, 4, HERB)
	if round % 3 == 0 then Sim.updateDelay = 0.1 end
	for _, bag in ipairs({ 0, 101 }) do
		for slot = 1, bag == 0 and 8 or 98 do
			local id = math.random(3)
			if math.random() < 0.8 then Sim.put(bag, slot, id, id == 2 and 1 or math.random(20)) end
		end
	end
	local id, verb, number = math.random(3), math.random(2) == 1 and "deposit" or "withdraw", math.random(30)
	local before, had = Sim.totals(), GetItemCount(id)
	guild(verb, id, number)
	local after, moved = Sim.totals(), math.abs(GetItemCount(id) - had)
	for i = 1, 3 do if before[i] ~= after[i] then error("round " .. round .. ": item " .. i .. " changed") end end
	if Sim.stats.rejected + Sim.stats.busy > 0 then error("round " .. round .. ": rejected or busy") end
	if moved > number then error("round " .. round .. ": moved too much") end
	if moved > 0 and not said("x" .. moved) then error("round " .. round .. ": wrong report") end
	if moved < number and not (said("there were only") or said("full") or said("not in")) then error("round " .. round .. ": no reason") end
	passed = passed + 1
end
print(passed .. " checks passed")
