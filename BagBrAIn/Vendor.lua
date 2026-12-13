-- Sells what the rules say when a vendor window is opened. There are such rules
-- only for items that the player has named: /bb vendor sell <item link>.
local _, ns = ...
local Vendor = {}
ns.Vendor = Vendor
local Visit = ns.Visit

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
	if selling.left > 0 then ns.print("%d more to sell. Open the vendor again to continue.", selling.left) end
	selling = nil
	Visit.settle("vendor") -- the window may be closed already
end

-- All requests are sent at once: without a vendor window, UseContainerItem would
-- use the items instead.
local function sell()
	if not ns.merchantOpen then return end
	local items = Visit.stacks(function(rule, info) return rule.action == "sell" and info.price > 0 end)
	if #items == 0 then return end
	local left = 0
	while #items > MAX_STACKS - visit do
		table.remove(items)
		left = left + 1
	end
	selling = { items = items, sold = {}, left = left, deadline = GetTime() + TIMEOUT }
	ns.acting = true
	for _, item in ipairs(items) do UseContainerItem(item.bag, item.slot) end
	ns.acting = false
end

-- A sale counts only when the slot is empty.
local function check()
	for i = #selling.items, 1, -1 do
		local item = selling.items[i]
		if GetContainerItemID(item.bag, item.slot) ~= item.info.id then
			table.remove(selling.items, i)
			table.insert(selling.sold, 1, item)
			visit = visit + 1
			item.rule.started = true
			ns.History.sold(item.info.id, item.count)
		end
	end
	if #selling.items == 0 or GetTime() > selling.deadline then report() end
end

ns.on("MERCHANT_SHOW", function() visit = 0 end)
Visit.register("vendor", "MERCHANT_SHOW", "MERCHANT_CLOSED", function() return { sell } end)

CreateFrame("Frame"):SetScript("OnUpdate", function() if selling then check() end end)
