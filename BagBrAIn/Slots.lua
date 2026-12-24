-- The slots of the bags, the bank and the guild bank, read and moved in the same way.
--
-- A slot is { id, bag, slot, family } or, in the guild bank, { id, tab, slot, family }.
-- No two slots have the same id.
local _, ns = ...
local Slots = {}
ns.Slots = Slots
local Items = ns.Items

local PER_TAB = 98
local SETTLE = 0.3 -- after a tab of the guild bank has arrived
local TIMEOUT = 5  -- for a tab to arrive

-- lists of slots -------------------------------------------------------------
-- All slots of these bags, special-purpose bags first.
function Slots.bags(bags)
	local slots, normal = {}, {}
	for _, bag in ipairs(bags) do
		local _, family = GetContainerNumFreeSlots(bag)
		family = family or 0
		for slot = 1, GetContainerNumSlots(bag) or 0 do
			table.insert(family ~= 0 and slots or normal, { id = (bag + 2) * 100 + slot, bag = bag, slot = slot, family = family })
		end
	end
	for _, slot in ipairs(normal) do table.insert(slots, slot) end
	return slots
end

local tabs = {} -- they never change
function Slots.tab(tab)
	if not tabs[tab] then
		tabs[tab] = {}
		for slot = 1, PER_TAB do tabs[tab][slot] = { id = 10000 + tab * 100 + slot, tab = tab, slot = slot, family = 0 } end
	end
	return tabs[tab]
end

-- reading --------------------------------------------------------------------
-- Like Items.read: nil for an empty slot, otherwise info, count, locked, link. info is
-- false while the client has not loaded the item yet.
function Slots.read(slot)
	if slot.bag then return Items.read(slot.bag, slot.slot) end
	local link = GetGuildBankItemLink(slot.tab, slot.slot)
	if not link then return end
	local _, count, locked = GetGuildBankItemInfo(slot.tab, slot.slot)
	return Items.info(link) or false, count or 1, locked and true or false, link
end

-- Returns what Layout.lua needs: id -> { info, count }, and id -> true for locked
-- slots. Or nil and the link of an item that the client has not loaded yet.
function Slots.content(slots)
	local content, locked = {}, {}
	for _, slot in ipairs(slots) do
		local info, count, isLocked, link = Slots.read(slot)
		if info == false then return nil, link end
		if info then content[slot.id] = { info = info, count = count } end
		if isLocked then locked[slot.id] = true end
	end
	return content, locked
end

function Slots.fits(slot, info) return slot.family == 0 or bit.band(info.family, slot.family) ~= 0 end

-- A tab of the guild bank looks empty until the server has sent it, and an item put
-- into such an "empty" slot could push another one out. Asks for the tab and returns
-- a function: nil while waiting, true once the tab can be read, false if it did not come.
local arrived = false
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() arrived = true end)
function Slots.load(tab)
	local asked, tries = 0, 0
	local function ask()
		arrived, asked, tries = false, GetTime(), tries + 1
		QueryGuildBankTab(tab)
	end
	ask()
	return function()
		if arrived and GetTime() - asked >= SETTLE then
			if tries > 1 then return true end
			for _, slot in ipairs(Slots.tab(tab)) do if Slots.read(slot) ~= nil then return true end end
			ask() -- it looks empty: better ask twice
		elseif GetTime() - asked > TIMEOUT then
			return false
		end
	end
end

-- moving ---------------------------------------------------------------------
-- Whether an item or spell is on the cursor. It would be used on the slot we click.
-- CursorHasItem alone is not enough: it is nil for what comes from the guild bank.
function Slots.cursorBusy() return (CursorHasItem() or GetCursorInfo() or SpellIsTargeting()) and true or false end

local function pickup(slot, count)
	if slot.bag then
		if count then SplitContainerItem(slot.bag, slot.slot, count) else PickupContainerItem(slot.bag, slot.slot) end
	else
		if count then SplitGuildBankItem(slot.tab, slot.slot, count) else PickupGuildBankItem(slot.tab, slot.slot) end
	end
end

-- Starts moving a stack, or count pieces of it. Returns false if the game refuses; then
-- nothing is left on the cursor. The move is done when both slots show the result.
function Slots.move(from, to, count)
	local started
	ns.act(function()
		pickup(from, count)
		started = GetCursorInfo() ~= nil
		if started then
			pickup(to)
			started = GetCursorInfo() == nil
		end
		if not started then ClearCursor() end
	end)
	return started
end
