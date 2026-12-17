-- Items given by name, see "Rules" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local ns
local function load() ns = Sim.load("BagBrAIn", "BagBrAIn"); Sim.hover() end
local function setup()
	Sim.reset()
	BagBrAInDB = nil
	for id, name in pairs({ "Runecloth", "Runecloth Bag", "Hula Girl Doll", "Carrot on a Stick", "Elixir 5", "Fel Iron Bar", "Formula: Keep Always" }) do
		Sim.defineItem(id, { name = name, stack = id == 3 and 1 or 20, price = 1 })
	end
	Sim.setBag(0, 12); Sim.setBag(-1, 28)
	Sim.setGuildTab(1, { canDeposit = true, remaining = -1 }); Sim.setGuildTab(2, { canDeposit = true, remaining = -1 })
	load()
end
local function bb(text) Sim.messages = {}; SlashCmdList.BAGBRAIN(text) end
local function said(text) return table.concat(Sim.messages, "\n"):find(text, 1, true) ~= nil end
local function wait(seconds) local stop = Sim.now + seconds; Sim.run(function() return Sim.now >= stop end) end
local function visit() Sim.messages = {}; Sim.openBank(); wait(3); Sim.closeBank() end
local function visitGuild(tab) Sim.guildTab = tab or 1; Sim.openGuildBank(); QueryGuildBankTab(Sim.guildTab); wait(3); Sim.closeGuildBank() end
-- The rule as "action number id ..."
local function rule()
	local r = ns.char.rules[1]
	if not r then return "none" end
	return table.concat({ r.action, r.count or "-", r.keep or "-", r.conditions[1][3], r.once and "once" or "always" }, " ")
end
local function gives(text, want) ns.char.rules = {}; bb(text); check(text, rule(), want) end

setup() -- withdrawing something that is only in the bank, with the bank closed
Sim.put(-1, 4, 1, 20); Sim.put(-1, 5, 3); bb("b w runecloth 5"); check("not seen yet", rule(), "none"); check("says so", said("has to see it once"), true)
visit(); gives("b w runecloth 5", "take 5 - 1 once"); visit(); check("withdrawn", GetItemCount(1), 5); check("done", rule(), "none")
gives("b w hula girl doll", "take 1 - 3 once") -- does not stack: no number needed

-- still known after the next login, although the client has not loaded the items
Sim.defineItem(3, { name = "Hula Girl Doll", uncached = true }); Sim.defineItem(1, { name = "Runecloth", stack = 20, uncached = true })
load(); gives("b w hula girl doll", "take 1 - 3 once"); check("shown by name", said("[Hula Girl Doll]"), true); bb("r l"); check("also in the list", said("[Hula Girl Doll]"), true)
ns.char.rules = {}; bb("b w runecloth"); check("stackable needs a number", rule(), "none")

setup() -- names with spaces, numbers and options on both sides
for id = 1, 7 do Sim.put(0, id, id, 1) end
gives("b w hula girl doll 1", "take 1 - 3 once"); gives("b w 5 fel iron bar", "take 5 - 6 once"); gives("b w  fel   iron  bar  5", "take 5 - 6 once")
gives("b d carrot on a stick keep 1", "bank - 1 4 once"); gives("b d k 1 carrot on a stick a", "bank - 1 4 always"); gives("B D FEL IRON BAR ALWAYS", "bank - - 6 always")
gives("g d fel iron bar t 2 k 3", "guild - 3 6 once"); check("tab", ns.char.rules[1].tab, 2); gives("b s runecloth 20", "keep - 20 1 always")
gives("m Kate fel iron bar 3", "mail 3 - 6 once"); check("recipient", ns.char.rules[1].to, "Kate"); gives("b d 7", "none"); gives("b d keep 7", "none")
gives('b w "elixir 5" 2', "take 2 - 5 once"); gives('b d "formula: keep always"', "bank - - 7 once"); gives("b d elixir 5", "bank 5 - 5 once")

-- a part of the name, if it is clear; the full name wins over a longer one
gives("b d hula", "bank - - 3 once"); gives("b d runecloth", "bank - - 1 once"); gives("b d runecloth b", "bank - - 2 once")
gives("b d rune", "none"); check("lists both", said("[Runecloth]") and said("[Runecloth Bag]"), true); check("only these", #Sim.messages, 3)
gives("b d xyz", "none"); check("unknown", said('No item found for "xyz"'), true); gives("b d (", "none"); gives("b d %a", "none")

-- selling needs the full name
gives("v s hula", "none"); check("asks for it", said("full name") and said("[Hula Girl Doll]"), true); gives("v s hula girl doll", "sell - - 3 once"); gives("v s fel iron bar 5", "sell 5 - 6 once")

-- not a command, links, mouse
gives("b x hula", "none"); check("help", said("/bb bank deposit"), true); gives("b hula", "none"); gives("b d", "none"); gives("v s", "none"); gives("m hula", "none")
gives("b d " .. select(2, GetItemInfo(6)), "bank - - 6 once"); Sim.hover(0, 3); gives("b d mo", "bank - - 3 once"); gives("b d mouseover keep 1", "bank - 1 3 once"); Sim.hover()

setup() -- where it looks first
Sim.put(-1, 1, 2, 1); visit(); Sim.put(0, 1, 1, 1)
gives("b w rune 1", "take 1 - 2 once"); gives("b d rune", "bank - - 1 once")
Sim.put(0, 1); gives("b d runecloth bag", "bank - - 2 once") -- not in the bags: for later

setup() -- guild bank: every tab is remembered; one that looks empty erases nothing
Sim.put(101, 1, 1, 20); Sim.put(102, 1, 6, 20); visitGuild(1); visitGuild(2)
gives("g w runecloth 5", "fetch 5 - 1 once"); gives("g w fel iron 5 t 2", "fetch 5 - 6 once")
Sim.guildTabs[1].silent = true; Sim.guildTab = 1; Sim.openGuildBank(); Sim.fire("GUILDBANKBAGSLOTS_CHANGED"); wait(1); Sim.closeGuildBank(); gives("g w runecloth 5", "fetch 5 - 1 once")
Sim.guildTabs[1].silent = nil; visitGuild(1); check("fetched", GetItemCount(1), 5)

setup() -- many matches: not more than ten lines
for id = 20, 35 do Sim.defineItem(id, { name = "Gem " .. id }); Sim.put(-1, id - 19, id) end; visit()
gives("b w gem", "none"); check("ten and a rest", #Sim.messages, 12); check("rest", said("and 6 more"), true)

print(passed .. " checks passed")
