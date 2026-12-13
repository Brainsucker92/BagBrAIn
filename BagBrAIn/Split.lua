-- Splits the stack under the mouse: /bb split 5 puts 5 of it in a free slot.
local _, ns = ...
local Split = {}
ns.Split = Split
local Items, Transfer = ns.Items, ns.Transfer

local ON_ITS_WAY = 2 -- an empty target slot does not show that an item is coming

local last -- target of the previous split: { bag, slot, time }

-- Returns bag and slot of the item button under the mouse, or nil. As with the
-- buttons of the game, the ID of a button is its slot and that of its parent the
-- bag. Other frames have IDs as well, so the tooltip has to show the same item.
local function hovered()
	local button = GetMouseFocus()
	local parent = button and button:GetParent()
	if not parent then return end
	local bag, slot = parent:GetID(), button:GetID()
	if (button:GetName() or ""):match("^BankFrameItem%d+$") then bag = BANK_CONTAINER end
	local _, link = GameTooltip:GetItem()
	local id = link and tonumber(link:match("item:(%d+)"))
	if id and GetContainerItemID(bag, slot) == id then return bag, slot end
end

local function contains(list, value)
	for _, other in ipairs(list) do if other == value then return true end end
end

-- A free slot, if possible in the same bag, otherwise special-purpose bags first.
local function freeSlot(info, bag, bags)
	local found
	for _, place in ipairs(Transfer.bagPlaces(bags)) do
		local taken = last and last.bag == place.bag and last.slot == place.slot and GetTime() - last.time < ON_ITS_WAY
		if not taken and not GetContainerItemLink(place.bag, place.slot)
			and (place.family == 0 or bit.band(info.family, place.family) ~= 0) then
			if place.bag == bag then return place end
			found = found or place
		end
	end
	return found
end

-- Starts moving n items from this slot to a free one in these bags. Returns the
-- target { bag, slot }, or nil if there is no free slot or the game refuses.
function Split.off(info, bag, slot, n, bags)
	local target = freeSlot(info, bag, bags)
	if not target then return end
	ns.acting = true
	SplitContainerItem(bag, slot, n)
	local started = CursorHasItem()
	if started then
		PickupContainerItem(target.bag, target.slot)
		if CursorHasItem() then
			ClearCursor()
			started = false
		end
	end
	ns.acting = false
	if not started then return end
	last = { bag = target.bag, slot = target.slot, time = GetTime() }
	return target
end

function Split.command(text)
	local n = tonumber(text:match("^%d+$"))
	if not n or n < 1 then return ns.print("/bb split <number> - split this number off the stack under the mouse") end
	if ns.Sort.active() or Transfer.busy() or ns.Vendor.busy() or ns.Mail.busy() or ns.Visit.active() then
		return ns.print("Not split: items are still being moved.")
	end
	if CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then
		return ns.print("Not split: there is something on the cursor.")
	end
	local bag, slot = hovered()
	local inBank = bag and contains(ns.BANK, bag)
	if not bag or not inBank and not contains(ns.BAGS, bag) then
		return ns.print("Not split: move the mouse over a stack in your bags or bank first.")
	end
	local info, count, locked = Items.read(bag, slot)
	if not info or locked then return ns.print("Not split: the stack is locked, try again.") end
	if count <= n then return ns.print("Not split: there are only %d in this stack of %s.", count, info.link) end
	if not Split.off(info, bag, slot, n, inBank and ns.BANK or ns.BAGS) then
		ns.print("Not split: there is no free slot in your %s.", inBank and "bank" or "bags")
	end
end
