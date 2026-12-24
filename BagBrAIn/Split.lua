-- Splits the stack under the mouse: /bb split 5 puts 5 of it in a free slot,
-- /bb split a single one.
local _, ns = ...
local Split = {}
ns.Split = Split
local Items, Transfer = ns.Items, ns.Transfer

local ON_ITS_WAY = 2 -- an empty target slot does not show that an item is coming

local TIMEOUT = 10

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

-- For the stacks from Visit.stacks, before they are sold or mailed: splits off what
-- is to go if it is only a part. Call it again until it no longer returns true.
-- Stacks that cannot be split are taken off the list; done: "sold" or "mailed".
function Split.prepare(stacks, done)
	for i, stack in ipairs(stacks) do
		local problem
		if stack.target then
			local info, count, locked = Items.read(stack.target.bag, stack.target.slot)
			if info and info.key == stack.info.key and count == stack.n and not locked then
				if stack.from then
					stack.from.count, stack.from.changed = stack.from.count - stack.n, GetTime()
					stack.from = nil -- it has its own stack now
				end
				stack.bag, stack.slot, stack.count, stack.target = stack.target.bag, stack.target.slot, stack.n, nil
			elseif GetTime() < stack.deadline then
				return true
			else
				problem = "the stack could not be split"
			end
		elseif stack.n < (stack.from and stack.from.count or stack.count) then
			if stack.from then stack.count = stack.from.count end
			local info, count, locked = Items.read(stack.bag, stack.slot)
			if info and info.key == stack.info.key and count == stack.count and not locked then
				stack.target, stack.deadline = Split.off(info, stack.bag, stack.slot, stack.n, ns.BAGS), GetTime() + TIMEOUT
				if stack.target then return true end
				problem = "there is no free slot for splitting the stack"
			elseif stack.from and stack.from.changed and GetTime() < stack.from.changed + TIMEOUT then
				return true -- the last split has not arrived in this slot yet
			else
				problem = "it has been moved or changed"
			end
		elseif stack.from then
			stack.count, stack.from = stack.n, nil -- what is left of the shared stack
		end
		if problem then
			ns.print("Not %s, %s: %s x%d", done, problem, stack.info.link, stack.n)
			table.remove(stacks, i)
			return true
		end
	end
end

function Split.command(text)
	local n = text == "" and 1 or tonumber(text:match("^%d+$"))
	if not n or n < 1 then return ns.print("/bb split [<number>] - split this number off the stack under the mouse, without a number 1") end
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
