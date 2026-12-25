-- Sells what the rules say when a vendor window is opened. There are such rules
-- only for items that the player has named: /bb vendor sell <item link>.
local _, ns = ...
local Vendor = {}
ns.Vendor = Vendor
local Items, Moves, Visit = ns.Items, ns.Moves, ns.Visit

local MAX_STACKS = 12 -- the vendor buys back only the last 12
local TIMEOUT = 5

local selling -- { items, left = number, and by outcome: confirmed, refused, unseen }
local visit = 0 -- stacks sold since the vendor window was opened

function Vendor.busy() return selling ~= nil end
ns.Turn.join({ active = Vendor.busy, holds = Vendor.busy, over = function() return "the items are sold" end })

local function report()
	local money = 0
	for _, item in ipairs(selling.confirmed) do
		money = money + item.info.price * item.count
		ns.print("Sold %s x%d", item.info.link, item.count)
	end
	if #selling.confirmed > 0 then ns.print("Earned %s.", GetCoinTextureString(money)) end
	for _, item in ipairs(selling.refused) do ns.print("Not sold: %s", item.info.link) end
	for _, item in ipairs(selling.unseen) do ns.print("The server has not confirmed the sale of %s x%d", item.info.link, item.count) end
	if selling.left > 0 then ns.print("%d more to sell. Open the vendor again to continue.", selling.left) end
	selling = nil
	Visit.settle("vendor") -- the window may be closed already
end

-- All requests are sent at once: without a vendor window, UseContainerItem would
-- use the items instead.
local function sell(items, left)
	if not ns.merchantOpen then return end
	for i = #items, 1, -1 do -- splitting took a moment
		local info, count, locked = Items.read(items[i].bag, items[i].slot)
		if not info or info.key ~= items[i].info.key or count ~= items[i].count or locked then
			ns.print("Not sold, it has been moved or changed: %s", items[i].info.link)
			table.remove(items, i)
		end
	end
	selling = { items = items, left = left, confirmed = {}, refused = {}, unseen = {} }
	for _, item in ipairs(items) do
		item.move = Moves.start({ rule = item.rule, info = item.info, n = item.count, place = "vendor", out = true,
			from = { bag = item.bag, slot = item.slot } })
	end
	ns.act(function() for _, item in ipairs(items) do UseContainerItem(item.bag, item.slot) end end)
end

local function phases()
	local items, left
	return { function()
		if not items then
			items, left = ns.Quota.stacks(function(rule, info) return ns.Actions.gives(rule, "vendor") and info.price > 0 end), 0
			while #items > MAX_STACKS - visit do
				table.remove(items)
				left = left + 1
			end
			if #items == 0 and left == 0 then return end
		end
		if ns.Split.prepare(items, "sold") then return true end
		sell(items, left)
	end }
end

local function check()
	for i = #selling.items, 1, -1 do
		local item = selling.items[i]
		local outcome = Moves.check(item.move, TIMEOUT)
		if outcome then
			table.remove(selling.items, i)
			table.insert(selling[outcome], 1, item)
			if outcome ~= "refused" then visit = visit + 1 end -- perhaps the vendor has it
		end
	end
	if #selling.items == 0 then report() end
end

ns.on("MERCHANT_SHOW", function() visit = 0 end)
Visit.register("vendor", "MERCHANT_SHOW", "MERCHANT_CLOSED", phases)

CreateFrame("Frame"):SetScript("OnUpdate", function() if selling then check() end end)
