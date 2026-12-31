-- Stacking by itself after a profession, see "Stacking" in docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim, Test = require("wowsim"), require("helper")
local check, said, bb, row, wait = Test.check, Test.said, Test.bb, Test.row, Test.wait
local ns
-- Two partial stacks of cloth, and herbs for the professions.
local function setup(options, db)
	ns = Test.places(db)
	Sim.put(0, 1, 1, 5); Sim.put(0, 3, 1, 12); Sim.put(0, 5, 2); Sim.put(0, 7, 3, 20)
	Sim.recipes[1] = { spell = 101, reagents = { { 4, 1 } } }
	if options then bb("stack auto " .. options) end
	Sim.messages = {}
end
local function mill(spell) CastSpellByName(spell or "Milling"); UseContainerItem(0, 7) end
local LOOSE, STACKED = "1x5 - 1x12 - 2x1", "- - 1x17 - 2x1"

setup(); mill(); DoTradeSkill(1); wait(10); check("off at first", row(0, 5), LOOSE)

setup("milling on"); mill(); wait(1); check("not at once", row(0, 5), LOOSE); wait(3); check("after milling", row(0, 5), STACKED)
check("silent", #Sim.messages, 0); check("the herbs stay", row(0, 7):sub(-5), " 3x15")
Sim.put(0, 1, 1, 1); DoTradeSkill(1); wait(5); check("not after crafting", Sim.get(0, 1), 1)

for option, spell in pairs({ prospecting = "Prospecting", disenchanting = "Disenchant" }) do
	setup(option .. " on"); mill(); wait(5); check(option .. ": not after milling", row(0, 5), LOOSE)
	mill(spell); wait(5); check(option, row(0, 5), STACKED)
end
setup("craft on"); DoTradeSkill(1); wait(5); check("after crafting", row(0, 5), STACKED)
setup("craft on"); CastSpellByName("Bandage"); UseContainerItem(0, 7); wait(5); check("not after other spells", row(0, 5), LOOSE)
setup("on"); bb("history off"); mill(); wait(5); check("also without recording", row(0, 5), STACKED)

-- waits until all pieces are made and the loot has been taken
setup("on"); Sim.casting = "Milling"; mill(); wait(10); check("still casting", row(0, 5), LOOSE); Sim.casting = nil; wait(4); check("then", row(0, 5), STACKED)
setup("on"); mill(); wait(0.5); Sim.fire("LOOT_OPENED"); wait(10); check("loot window", row(0, 5), LOOSE); Sim.fire("LOOT_CLOSED"); wait(1); check("a moment", row(0, 5), LOOSE); wait(3); check("loot taken", row(0, 5), STACKED)

-- never in the way of the player
setup("on"); mill(); wait(0.5); Sim.setCombat(true); wait(10); check("combat", row(0, 5), LOOSE); check("says nothing", #Sim.messages, 0); Sim.setCombat(false); wait(3); check("after combat", row(0, 5), STACKED)
setup("on"); mill(); wait(0.5); PickupContainerItem(0, 5); wait(10); check("cursor", row(0, 5), LOOSE); check("still held", CursorHasItem(), 1); ClearCursor(); wait(3); check("after that", row(0, 5), STACKED)
setup("on"); Sim.openMail(); wait(1); mill(); wait(0.5); PickupContainerItem(0, 5); ClickSendMailItemButton(1); wait(15); check("attached to a mail", row(0, 5), LOOSE); check("no complaint", #Sim.messages, 0)
ClearSendMail(); Sim.closeMail(); wait(3); check("mailbox closed", row(0, 5), STACKED)

setup("on"); Sim.put(-1, 1, 1, 3); Sim.put(-1, 3, 1, 3); Sim.openBank(); wait(1); mill(); wait(5) -- only ever the bags
check("bags at the bank", row(0, 5), STACKED); check("bank untouched", row(-1, 3), "1x3 - 1x3")

-- the player asks for something meanwhile
setup("on"); mill(); wait(0.5); bb("stop"); check("stop", said("Stacking stopped"), true); wait(10); check("forgotten", row(0, 5), LOOSE); bb("stop"); check("nothing to stop", said("Not sorting"), true)
setup("on"); Sim.latency = 0.5; mill(); assert(Sim.run(function() return ns.Sort.active() end, 10)); bb("sort"); wait(10)
check("sorting takes over", row(0, 3), "2x1 1x17 3x15"); check("and reports", said("Bags sorted"), true)
setup("on"); mill(); wait(0.5); bb("stack auto off"); wait(10); check("switched off meanwhile", row(0, 5), LOOSE)

-- the command
setup(); bb("stack auto"); check("shows nothing", said("automatically after: nothing"), true); check("and how", said("/bb stack auto [<what>] on, off"), true)
bb("sta a mi c on"); check("several, abbreviated", said("automatically after: craft, milling."), true)
bb("stack auto on"); check("all", said("after: craft, milling, prospecting, disenchanting."), true)
bb("stack auto craft off"); check("one off", said("after: milling, prospecting, disenchanting."), true)
for _, text in ipairs({ "stack auto milling", "stack auto fishing on", "stack x" }) do bb(text); check(text, said("What: craft"), true); check(text .. ": unchanged", ns.db.autoStack.craft, nil) end
check("nothing moved", Sim.stats.requests, 0)
setup(nil, BagBrAInDB); mill(); wait(5); check("still on after the next login", row(0, 5), STACKED)

-- the window and the command show and change the same
setup(); ns.UI.show("stacking"); check("box off", BagBrAInStackmilling:GetChecked(), nil)
BagBrAInStackmilling:SetChecked(true); BagBrAInStackmilling:GetScript("OnClick")(BagBrAInStackmilling); bb("stack auto"); check("box switches it on", said("after: milling."), true)
bb("stack auto craft on"); bb("stack auto milling off"); ns.UI.refresh(); check("command shown", BagBrAInStackcraft:GetChecked(), 1); check("and off", BagBrAInStackmilling:GetChecked(), nil)
BagBrAInStackcraft:SetChecked(false); BagBrAInStackcraft:GetScript("OnClick")(BagBrAInStackcraft); check("box switches it off", next(ns.db.autoStack), nil)
for _, f in ipairs(Sim.frames()) do if f.text == "Stack now" then f:GetScript("OnClick")(f) end end
wait(3); check("stack now", row(0, 5), STACKED)

-- the minimap button with Shift
setup(); local shift = IsShiftKeyDown; IsShiftKeyDown = function() return 1 end
BagBrAInButton:GetScript("OnClick")(BagBrAInButton, "RightButton"); IsShiftKeyDown = shift; wait(3); check("shift-right-click", row(0, 5), STACKED)
Test.done()
