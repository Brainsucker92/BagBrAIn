-- Sells one kind of item at the vendor, and only when the player asks for it:
-- /bb vendor sell <item link>. Nothing is ever sold by itself.
local _, ns = ...
local Vendor = {}
ns.Vendor = Vendor
local Items, Rules = ns.Items, ns.Rules

local MAX_STACKS = 12 -- the vendor buys back only the last 12
local TIMEOUT = 5

local selling -- { items = {...}, sold = {...}, left = number, deadline = time }
local visit = 0 -- stacks sold since the vendor window was opened

function Vendor.busy() return selling ~= nil end

local function report()
	local money = 0
	for _, item in ipairs(selling.sold) do
		money = money + item.info.price * item.count
		ns.print("Sold %s x%d", item.info.link, item.count)
	end
	if #selling.sold > 0 then ns.print("Earned %s.", GetCoinTextureString(money)) end
	for _, item in ipairs(selling.items) do ns.print("Not sold: %s", item.info.link) end
	if selling.left > 0 then
		ns.print("%d more to sell. Close and open the vendor, then repeat the command.", selling.left)
	end
	selling = nil
end

-- Returns why the item in this slot must not be sold, or nil.
local function refusal(info, bag, slot, worn)
	if info.price <= 0 then return "vendors do not buy it" end
	return Rules.refusal(info, bag, slot, worn)
end

-- Sells every stack of the linked item that is in the bags.
function Vendor.sell(text)
	local link, another = text:match("(item:[%-%d:]+)(.*)")
	if not link or another:find("item:", 1, true) then return ns.print("Usage: /bb vendor sell <item link>, one item at a time") end
	-- Without a vendor window, UseContainerItem would use the item instead.
	if not ns.merchantOpen then return ns.print("Open a vendor first.") end
	if selling then return ns.print("Still selling.") end
	if ns.Sort.active() then return ns.print("Still sorting, try again when it is done.") end
	if CursorHasItem() or SpellIsTargeting() then return ns.print("Put down what is on the cursor first.") end

	local wanted = Items.info(link)
	local items, left, worn, reason = {}, 0, Rules.worn(), nil
	Items.each(ns.BAGS, function(bag, slot, info, count, locked)
		if not wanted or info.key ~= wanted.key then return end
		local no = locked and "it is locked" or refusal(info, bag, slot, worn)
		if no then
			reason = no
		elseif visit + #items < MAX_STACKS then
			table.insert(items, { bag = bag, slot = slot, info = info, count = count })
		else
			left = left + 1
		end
	end)
	if #items == 0 and left == 0 then
		return ns.print("Not sold: %s", reason or "this item is not in your bags")
	end
	selling = { items = items, sold = {}, left = left, deadline = GetTime() + TIMEOUT }
	-- Not marked as ns.acting: the player has decided this, so the history records it.
	for _, item in ipairs(items) do UseContainerItem(item.bag, item.slot) end
end

-- A sale counts only when the slot is empty.
local function check()
	for i = #selling.items, 1, -1 do
		local item = selling.items[i]
		if GetContainerItemID(item.bag, item.slot) ~= item.info.id then
			table.remove(selling.items, i)
			table.insert(selling.sold, 1, item)
			visit = visit + 1
		end
	end
	if #selling.items == 0 or GetTime() > selling.deadline then report() end
end

ns.on("MERCHANT_SHOW", function() visit = 0 end)

CreateFrame("Frame"):SetScript("OnUpdate", function() if selling then check() end end)
