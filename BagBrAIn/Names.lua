-- Finds items by name, also those in the bank while it is closed, see Contents.lua.
local _, ns = ...
local Names = {}
ns.Names = Names
local Contents = ns.Contents

local SHOWN = 10 -- at most so many suggestions

ns.on("PLAYER_LOGIN", function() ns.char.faction = UnitFactionGroup("player") end)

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

-- finding --------------------------------------------------------------------
-- What is in the bags, the bank and the guild bank, the given place first.
local function lists(place)
	local result = { Contents.of(place) }
	for _, other in ipairs({ "bags", "bank", "guild" }) do if other ~= place then table.insert(result, Contents.of(other)) end end
	return result
end

local function remembered(id)
	for _, list in ipairs(lists("bank")) do if list[id] then return list[id] end end
end

-- Also for items that the client has not loaded, unlike the link from GetItemInfo.
local function linkOf(id, item)
	return (select(2, GetItemInfo(id))) or ("|cffffffff|Hitem:%d:0:0:0:0:0:0:0:0|h[%s]|h|r"):format(id, item.name)
end

-- The link and the stack size of an item, or nil if neither the client knows it nor it was
-- ever seen in the bank or guild bank.
function Names.link(id)
	local _, link = GetItemInfo(id)
	if link then return link end
	local item = remembered(id)
	return item and linkOf(id, item)
end
function Names.stack(id)
	local stack = select(8, GetItemInfo(id))
	if stack then return stack end
	local item = remembered(id)
	return item and item.stack
end

-- What is in "bags", "bank" or "guild", sorted by name, as { id, name, link, count }.
-- Bank and guild bank are as last seen. count is nil if it was not saved.
function Names.list(place)
	local list = {}
	for id, item in pairs(Contents.of(place)) do
		table.insert(list, { id = id, name = item.name, link = linkOf(id, item), count = item.count })
	end
	table.sort(list, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	return list
end

-- Returns the link of the item with this name. A part of the name is enough if only
-- one item contains it, unless exact is true. Otherwise returns nil and why, as a list of
-- lines.
function Names.find(text, place, exact)
	text = text:lower()
	local all = lists(place)
	for _, whole in ipairs({ true, false }) do
		for _, list in ipairs(all) do
			local ids = {}
			for id, item in pairs(list) do
				local name = item.name:lower()
				if name == text or not whole and name:find(text, 1, true) then table.insert(ids, id) end
			end
			if #ids == 1 and (whole or not exact) then return linkOf(ids[1], list[ids[1]]) end
			if #ids > 0 then
				table.sort(ids, function(a, b)
					if list[a].name ~= list[b].name then return list[a].name < list[b].name end
					return a < b
				end)
				local lines = { #ids == 1 and "Please write the full name, or shift-click the item:" or "Several items match. Write more of the name, or shift-click one:" }
				for i = 1, math.min(#ids, SHOWN) do table.insert(lines, "    " .. linkOf(ids[i], list[ids[i]])) end
				if #ids > SHOWN then table.insert(lines, ("    and %d more"):format(#ids - SHOWN)) end
				return nil, lines
			end
		end
		-- The game knows the full names of items it has seen recently.
		local _, link = GetItemInfo(text)
		if whole and link then return link end
	end
	return nil, { ('No item found for "%s". To find what is in the bank or guild bank, BagBrAIn has to see it once: open it.'):format(text) }
end
