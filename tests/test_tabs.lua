-- Tabs.lua: the open tab of the guild bank, see "Open Tab" in GLOSSARY.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check = Test.check
local ns, Tabs
local function setup(tab) ns = Test.places(); Tabs = ns.Tabs; Sim.guildTab = tab or 1; Sim.openGuildBank() end
local function open(tab)
	local loaded, result = Tabs.open(tab), nil
	Sim.run(function() result = loaded(); return result ~= nil end, 20)
	return result
end

setup(2); check("open tab", Tabs.current(), 2); Sim.closeGuildBank(); check("closed: none", Tabs.current(), nil)

-- a tab that looks empty is asked for twice, one that never comes is not read
setup(); Sim.put(101, 1, 1); Sim.guildQueries = 0; check("full tab", open(1), true); check("one query", Sim.guildQueries, 1)
Sim.guildQueries = 0; check("empty tab", open(2), true); check("two queries", Sim.guildQueries, 2); check("is shown", Tabs.current(), 2)
Sim.guildTabs[1].silent = true; check("no answer", open(1), false)

-- who has opened another tab
setup(); local lost = Tabs.watch(); check("nobody", lost(), false); open(2); check("we have", lost(), false); check("still we", Tabs.watch()(), false)
Sim.guildTab = 1; check("the player has", lost(), true); check("and will have", lost(), true); local later = Tabs.watch(); check("before that", later(), false)
Sim.guildTab = 2; Tabs.open(2); check("opened by the player first", later(), true); Tabs.open(1); check("a new one", Tabs.watch()(), false)

-- permissions
setup()
local function forbids(def) Sim.setGuildTab(1, def); local t = {}; for i, what in ipairs({ "see", "deposit", "withdraw", "sort" }) do t[i] = Tabs.forbids(what, 1) and "no" or "yes" end return table.concat(t, " ") end
check("everything", forbids({ canDeposit = true, remaining = -1 }), "yes yes yes yes"); check("no more today", forbids({ canDeposit = true, remaining = 0 }):sub(1, 10), "yes yes no")
check("only withdraw", forbids({ canDeposit = false, remaining = 5 }), "yes no yes no"); check("none left", Tabs.remaining(1), 5); check("no such tab", Tabs.forbids("see", 6), "you cannot see tab 6")

Test.done()
