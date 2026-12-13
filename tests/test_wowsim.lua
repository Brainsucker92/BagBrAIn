-- Checks that the simulator behaves like the client, see docs/SPEC.md.
package.path = "tests/?.lua;" .. package.path
local Sim = require("wowsim")
local passed = 0
local function check(name, got, want)
	if got ~= want then error(name .. ": got " .. tostring(got) .. ", expected " .. tostring(want), 2) end
	passed = passed + 1
end
local function settle() assert(Sim.run(function() return Sim.inFlight() == 0 end)) end
local function setup()
	Sim.reset()
	Sim.defineItem(1, { name = "Sword", price = 50 })
	Sim.defineItem(2, { name = "Cloth", stack = 20, price = 2 })
	Sim.defineItem(3, { name = "Herb", stack = 20, family = 32 })
	Sim.setBag(0, 16); Sim.setBag(1, 4, 32); Sim.setBag(-1, 28)
end

setup() -- swap: cursor is empty, both slots are locked until the answer
Sim.put(0, 1, 1); Sim.put(0, 2, 2, 5)
PickupContainerItem(0, 1); check("cursor holds item", CursorHasItem(), 1)
PickupContainerItem(0, 2); check("cursor empty after swap", CursorHasItem(), nil)
check("source locked", (select(3, GetContainerItemInfo(0, 1))), 1)
check("target locked", (select(3, GetContainerItemInfo(0, 2))), 1)
check("not moved yet", Sim.get(0, 1), 1)
PickupContainerItem(0, 2); check("locked item stays", CursorHasItem(), nil); check("busy counted", Sim.stats.busy, 1)
settle(); check("swapped", Sim.get(0, 1), 2); check("unlocked", (select(3, GetContainerItemInfo(0, 1))), nil)

setup() -- merge with remainder
Sim.put(0, 1, 2, 15); Sim.put(0, 2, 2, 10)
PickupContainerItem(0, 1); PickupContainerItem(0, 2); settle()
check("merged", select(2, Sim.get(0, 2)), 20); check("remainder", select(2, Sim.get(0, 1)), 5)

setup() -- split
Sim.put(0, 1, 2, 10); SplitContainerItem(0, 1, 4); PickupContainerItem(0, 3); settle()
check("split rest", select(2, Sim.get(0, 1)), 6); check("split part", select(2, Sim.get(0, 3)), 4)

setup() -- special-purpose bag
Sim.put(0, 1, 1); Sim.put(0, 2, 3, 3)
PickupContainerItem(0, 1); PickupContainerItem(1, 1); settle()
check("sword rejected", Sim.get(1, 1), nil); check("sword kept", Sim.get(0, 1), 1); check("rejected", Sim.stats.rejected, 1)
PickupContainerItem(0, 2); PickupContainerItem(1, 1); settle(); check("herb accepted", Sim.get(1, 1), 3)

setup() -- vendor, destroying, bank access
Sim.put(0, 1, 2, 10); UseContainerItem(0, 1); check("no vendor, no sale", Sim.inFlight(), 0)
Sim.merchantOpen = true; UseContainerItem(0, 1); settle(); check("sold", Sim.money, 20); check("gone", Sim.get(0, 1), nil)
Sim.put(0, 2, 1); PickupContainerItem(0, 2); DeleteCursorItem(); settle(); check("destroyed", Sim.get(0, 2), nil)
check("bank closed", GetContainerNumSlots(-1), 0); Sim.bankOpen = true; check("bank open", GetContainerNumSlots(-1), 28)

setup() -- events, hooks, OnUpdate
local events, hooked, elapsed = {}, 0, 0
local f = CreateFrame("Frame"); f:RegisterEvent("BAG_UPDATE")
f:SetScript("OnEvent", function(_, e, bag) events[#events + 1] = e .. bag end)
f:SetScript("OnUpdate", function(_, dt) elapsed = elapsed + dt end)
hooksecurefunc("PickupContainerItem", function() hooked = hooked + 1 end)
Sim.put(0, 1, 1); PickupContainerItem(0, 1); PickupContainerItem(0, 5); settle()
check("one update for one bag", table.concat(events, ","), "BAG_UPDATE0"); check("hook", hooked, 2); check("OnUpdate", elapsed > 0, true)
check("nothing lost", Sim.totals()[1], 1)
setup() -- hooks are removed by a reset
local before = hooked; Sim.put(0, 1, 1); PickupContainerItem(0, 1); check("hook gone", hooked, before)

setup() -- a herb bag does not fit into a herb bag
Sim.defineItem(4, { name = "Herb Bag", equip = "INVTYPE_BAG", family = 32 })
Sim.put(0, 1, 4); PickupContainerItem(0, 1); PickupContainerItem(1, 1); settle(); check("bag rejected", Sim.get(0, 1), 4)

setup() -- drop on the vendor window, buy back
Sim.put(0, 3, 2, 10); Sim.merchantOpen = true; PickupContainerItem(0, 3); PickupMerchantItem(0); settle()
check("dropped and sold", Sim.money, 20); check("buyback count", (select(4, GetBuybackItemInfo(1))), 10)
BuybackItem(1); settle(); check("bought back", select(2, Sim.get(0, 1)), 10); check("paid", Sim.money, 0)

setup() -- mail
Sim.put(0, 1, 2, 10); PickupContainerItem(0, 1); ClickSendMailItemButton(1); check("attached", (select(3, GetSendMailItem(1))), 10)
Sim.mailFails = true; SendMail("Bob", "x", ""); settle(); check("failed mail keeps item", Sim.get(0, 1), 2)
Sim.mailFails = false; SendMail("Bob", "x", ""); settle(); check("mailed", Sim.get(0, 1), nil)

setup() -- tooltip
Sim.defineItem(5, { name = "Letter", quest = true, red = true }); Sim.put(0, 1, 5)
local tip = CreateFrame("GameTooltip", "TestTip"); tip:SetOwner(UIParent); tip:ClearLines(); tip:SetBagItem(0, 1)
check("tooltip lines", tip:NumLines(), 3); check("tooltip bind", TestTipTextLeft2:GetText(), ITEM_BIND_QUEST)
print(passed .. " checks passed")
