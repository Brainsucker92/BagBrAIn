-- Finds items by name, also those in the bank while it is closed: the names of what
-- is there are saved at every visit.
local _, ns = ...
local Names = {}
ns.Names = Names
local Items = ns.Items

local WAIT = 0.5  -- changes often come in groups
local SHOWN = 10  -- at most so many suggestions
local SLOTS = 98  -- per guild bank tab

-- ns.char.names.bank and .guild[tab]: item ID -> { name, stack size, number there }
ns.on("PLAYER_LOGIN", function()
	ns.char.names = ns.char.names or { bank = {}, guild = {} }
	ns.char.faction = UnitFactionGroup("player")
end)

-- your other characters ------------------------------------------------------
-- Those on this realm that can be mailed to: they have logged in with BagBrAIn and
-- are not of the other faction, as far as that is known. Sorted by name.
function Names.alts()
	local alts, me, realm, faction = {}, UnitName("player"), GetRealmName(), UnitFactionGroup("player")
	for key, char in pairs(ns.db.chars) do
		local name, where = key:match("^([^-]+)%-(.+)$")
		if where == realm and name ~= me and (not char.faction or char.faction == faction) then table.insert(alts, name) end
	end
	table.sort(alts)
	return alts
end

-- The alts whose name starts with the text. An exact name is the only result.
function Names.matching(text)
	local found = {}
	text = text:lower()
	for _, name in ipairs(Names.alts()) do
		if name:lower() == text then return { name } end
		if name:lower():sub(1, #text) == text then table.insert(found, name) end
	end
	return found
end

-- remembering ----------------------------------------------------------------
local bankAt, guildAt -- when to look

local function bankChanged() if ns.bankOpen then bankAt = GetTime() + WAIT end end
for _, event in ipairs({ "BANKFRAME_OPENED", "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED" }) do ns.on(event, bankChanged) end
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() guildAt = GetTime() + WAIT end)

local function note(found, id, name, stack, count)
	found[id] = found[id] or { name, stack, 0 }
	found[id][3] = found[id][3] + count
end

local function inBags(bags)
	local found = {}
	Items.each(bags, function(_, _, info, count) note(found, info.id, info.name, info.stack, count) end)
	return found
end

-- A bank or tab that looks empty may not have arrived from the server.
local function readBank()
	local found = inBags(ns.BANK)
	if next(found) then ns.char.names.bank = found end
end

local function readGuild()
	local tab, found = GetCurrentGuildBankTab(), {}
	for slot = 1, SLOTS do
		local link = GetGuildBankItemLink(tab, slot)
		local info = link and Items.info(link)
		if info then note(found, info.id, info.name, info.stack, select(2, GetGuildBankItemInfo(tab, slot)) or 1) end
	end
	if next(found) then ns.char.names.guild[tab] = found end
end

CreateFrame("Frame"):SetScript("OnUpdate", function()
	if bankAt and GetTime() >= bankAt then
		bankAt = nil
		if ns.bankOpen then readBank() end
	end
	if guildAt and GetTime() >= guildAt then
		guildAt = nil
		if ns.guildOpen then readGuild() end
	end
end)

-- finding --------------------------------------------------------------------
-- Lists of what is in the bags, the bank and the guild bank, the given place first.
local function lists(place)
	local bags, names = inBags(ns.BAGS), ns.char.names
	local result = {}
	local function add(kind)
		if kind == "bags" then table.insert(result, bags) end
		if kind == "bank" then table.insert(result, names.bank) end
		if kind == "guild" then
			local all = {}
			for _, tab in pairs(names.guild) do for id, item in pairs(tab) do all[id] = item end end
			table.insert(result, all)
		end
	end
	add(place)
	for _, kind in ipairs({ "bags", "bank", "guild" }) do if kind ~= place then add(kind) end end
	return result
end

-- Also for items that the client has not loaded, unlike the link from GetItemInfo.
local function linkOf(id, item)
	return (select(2, GetItemInfo(id))) or ("|cffffffff|Hitem:%d:0:0:0:0:0:0:0:0|h[%s]|h|r"):format(id, item[1])
end

local function remembered(id)
	for _, list in ipairs(lists("bank")) do if list[id] then return list[id] end end
end
-- What is in "bags", "bank" or "guild", sorted by name, as { id, name, link, count }.
-- Bank and guild bank are as last seen. count is nil if it was not saved yet.
function Names.list(place)
	local found = {}
	if place == "bags" then
		found = inBags(ns.BAGS)
	elseif place == "bank" then
		found = ns.char.names.bank
	else
		for _, tab in pairs(ns.char.names.guild) do
			for id, item in pairs(tab) do
				if item[3] then note(found, id, item[1], item[2], item[3]) else found[id] = found[id] or { item[1], item[2], 0 } end
			end
		end
	end
	local list = {}
	for id, item in pairs(found) do
		local count = item[3] and item[3] > 0 and item[3] or nil
		table.insert(list, { id = id, name = item[1], link = linkOf(id, item), count = count })
	end
	table.sort(list, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	return list
end

function Names.link(id)
	local item = remembered(id)
	return item and linkOf(id, item)
end
function Names.stack(id)
	local item = remembered(id)
	return select(8, GetItemInfo(id)) or item and item[2]
end

-- Returns the link of the item with this name. A part of the name is enough if only
-- one item contains it, unless exact is true. Otherwise prints why and returns nil.
function Names.find(text, place, exact)
	text = text:lower()
	local all = lists(place)
	for _, whole in ipairs({ true, false }) do
		for _, list in ipairs(all) do
			local ids = {}
			for id, item in pairs(list) do
				local name = item[1]:lower()
				if name == text or not whole and name:find(text, 1, true) then table.insert(ids, id) end
			end
			if #ids == 1 and (whole or not exact) then return linkOf(ids[1], list[ids[1]]) end
			if #ids > 0 then
				table.sort(ids, function(a, b)
					if list[a][1] ~= list[b][1] then return list[a][1] < list[b][1] end
					return a < b
				end)
				ns.print(#ids == 1 and "Please write the full name, or shift-click the item:" or "Several items match. Write more of the name, or shift-click one:")
				for i = 1, math.min(#ids, SHOWN) do ns.print("    %s", linkOf(ids[i], list[ids[i]])) end
				if #ids > SHOWN then ns.print("    and %d more", #ids - SHOWN) end
				return
			end
		end
		-- The game knows the full names of items it has seen recently.
		local _, link = GetItemInfo(text)
		if whole and link then return link end
	end
	ns.print('No item found for "%s". To find what is in the bank or guild bank, BagBrAIn has to see it once: open it.', text)
end
