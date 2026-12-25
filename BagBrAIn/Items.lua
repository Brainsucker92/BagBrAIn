-- What we know about an item, from its link or from the slot it is in.
local _, ns = ...
local Items = {}
ns.Items = Items

local cache = {}

-- Returns the fixed properties of an item, or nil while the client has not
-- loaded them yet. Two items with the same key are interchangeable.
function Items.info(link)
	local info = cache[link]
	if info then return info end
	local itemString = link:match("item:[%-%d:]+")
	local id = itemString and tonumber(itemString:match("item:(%d+)"))
	if not id then return end
	local name, _, quality, level, required, itemType, subtype, stack, equip, _, price = GetItemInfo(link)
	if not name then return end
	info = {
		id = id, link = link, name = name, quality = quality, level = level or 0, required = required or 0,
		type = itemType or "", subtype = subtype or "", stack = math.max(stack or 1, 1), equip = equip or "", price = price or 0,
	}
	-- Only the ID decides whether things stack; enchants and gems tell equipment apart.
	info.key = info.stack > 1 and "item:" .. id or itemString
	-- For a bag, GetItemFamily returns what it can hold, not where it fits.
	local isBag = equip == "INVTYPE_BAG" or equip == "INVTYPE_QUIVER"
	info.family = isBag and 0 or GetItemFamily(link) or 0
	cache[link] = info
	return info
end

-- tooltip -------------------------------------------------------------------
local TOOLTIP = "BagBrAInTooltip"
local tooltip = CreateFrame("GameTooltip", TOOLTIP, nil, "GameTooltipTemplate")

local BINDS = {}
local function bindText(text, bind) if text then BINDS[text] = bind end end
bindText(ITEM_SOULBOUND, "soulbound")
bindText(ITEM_ACCOUNTBOUND, "account")
bindText(ITEM_BIND_TO_ACCOUNT, "account")
bindText(ITEM_BIND_QUEST, "quest")
bindText(ITEM_BIND_ON_PICKUP, "pickup")
bindText(ITEM_BIND_ON_EQUIP, "equip")
bindText(ITEM_BIND_ON_USE, "use")

local function isRed(line)
	if not line or not line:IsShown() or not line:GetText() then return false end
	local r, g, b = line:GetTextColor()
	return r > 0.9 and g < 0.2 and b < 0.2
end

-- Returns how the item is bound and whether the character can use it (nothing in
-- its tooltip is red). Without a slot, link describes the item in general.
function Items.tooltip(bag, slot, link)
	tooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
	tooltip:ClearLines()
	if bag == BANK_CONTAINER then -- SetBagItem does not know the bank's own slots
		tooltip:SetInventoryItem("player", BankButtonIDToInvSlotID(slot))
	elseif bag then
		tooltip:SetBagItem(bag, slot)
	else
		tooltip:SetHyperlink(link)
	end
	local bind, usable = "none", true
	for i = 2, tooltip:NumLines() do
		local left = _G[TOOLTIP .. "TextLeft" .. i]
		local found = left and BINDS[left:GetText() or ""]
		if found and bind == "none" then bind = found end
		if isRed(left) or isRed(_G[TOOLTIP .. "TextRight" .. i]) then usable = false end
	end
	tooltip:Hide()
	return bind, usable
end

-- slots ---------------------------------------------------------------------
-- Returns nil for an empty slot, otherwise info, count, locked, link.
-- info is false while the client has not loaded the item yet.
function Items.read(bag, slot)
	local link = GetContainerItemLink(bag, slot)
	if not link then return end
	local _, count, locked = GetContainerItemInfo(bag, slot)
	return Items.info(link) or false, count or 1, locked and true or false, link
end

-- Calls visit(bag, slot, info, count, locked) for every item the client knows. Returns
-- whether these are all.
function Items.each(bags, visit)
	local all = true
	for _, bag in ipairs(bags) do
		for slot = 1, GetContainerNumSlots(bag) or 0 do
			local info, count, locked = Items.read(bag, slot)
			if info then visit(bag, slot, info, count, locked) end
			if info == false then all = false end
		end
	end
	return all
end
