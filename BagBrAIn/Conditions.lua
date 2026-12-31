-- What the conditions of the rules mean. All other files ask here, none of them has a list of its
-- own. A new condition needs only an entry here, and boxes in GroupUI.lua if it is to be in the
-- window. A condition is saved as { field, op, value }, for example { "quality", "<=", 2 }.
local _, ns = ...
local Conditions = {}
ns.Conditions = Conditions
local Items = ns.Items

-- The word, the label for the window, and other words for the same. The first quality is 0.
local QUALITIES = { { "grey", "Poor (grey)", "gray", "poor" }, { "white", "Common (white)", "common" }, { "green", "Uncommon (green)", "uncommon" },
	{ "blue", "Rare (blue)", "rare" }, { "epic", "Epic (purple)", "purple" }, { "legendary", "Legendary", "orange" }, { "artifact", "Artifact" }, { "heirloom", "Heirloom" } }
local BINDS = { { "none", "not bound" }, { "soulbound", "soulbound" }, { "account", "account bound" }, { "quest", "quest item" },
	{ "pickup", "on pickup" }, { "equip", "on equip" }, { "use", "on use" } }

-- The place of a word in one of these lists, or nil.
local function placeOf(list, word)
	word = word:lower()
	for place, entry in ipairs(list) do
		for i, other in ipairs(entry) do if i ~= 2 and other == word then return place end end
	end
end

local function parsePrice(text)
	text = text:gsub("%s", "")
	local number = tonumber(text)
	if number then return number end
	local gold, silver, copper = text:match("(%d+)g"), text:match("(%d+)s"), text:match("(%d+)c")
	if text:gsub("%d+[gsc]", "") ~= "" then return end -- something else than 1g20s5c
	return (tonumber(gold) or 0) * 10000 + (tonumber(silver) or 0) * 100 + (tonumber(copper) or 0)
end

-- How many of the item the player carries, all stacks together. While the rules are carried out it
-- is the number from before: otherwise a rule for many would no longer match the last few of them.
local held -- item ID -> number, or nil if it is counted anew each time
local function carried(id)
	if not held then return GetItemCount(id) end
	held[id] = held[id] or GetItemCount(id)
	return held[id]
end
-- Only for Visit.lua: a round through the rules begins (true), or all it has started is done.
function Conditions.hold(on) held = on and {} or nil end

local function quoted(value) return value:find(" ") and '"' .. value .. '"' or value end

-- name     as the player writes it
-- read     read(info, bag, slot): what it looks at. bag is nil for the guild bank
-- parse    parse(text): the value to compare with, or nil if the text makes no sense
-- text     text(value): the value as the player can write it, without it as it is
-- numeric  can also be compared with <, >, <= and >=
-- part     a part of what is there is enough
-- choices  for the menu in the window: the values there are, each { text, label }
Conditions.list = {
	{ name = "item", read = function(info) return info.id end,
		parse = function(text) return tonumber(text:match("item:(%d+)") or text) end,
		text = function(id) return ns.Names.link(id) or id end },
	{ name = "quality", numeric = true, choices = QUALITIES, read = function(info) return info.quality end,
		parse = function(text) local place = placeOf(QUALITIES, text); return place and place - 1 or tonumber(text) end,
		text = function(quality) return QUALITIES[quality + 1] and QUALITIES[quality + 1][1] or quality end },
	{ name = "type", read = function(info) return info.type:lower() end, parse = string.lower, text = quoted },
	{ name = "subtype", read = function(info) return info.subtype:lower() end, parse = string.lower, text = quoted },
	{ name = "level", numeric = true, read = function(info) return info.level end, parse = tonumber },
	{ name = "name", part = true, read = function(info) return info.name:lower() end, parse = string.lower, text = quoted },
	{ name = "bind", choices = BINDS, -- needs a tooltip, so it is read only on demand
		read = function(info, bag, slot) return (Items.tooltip(bag, slot, info.link)) end,
		parse = function(text) return placeOf(BINDS, text) and text:lower() end },
	{ name = "price", numeric = true, read = function(info) return info.price end, parse = parsePrice, text = function(price) return GetCoinTextureString(price) end },
	{ name = "count", numeric = true, read = function(info) return carried(info.id) end, parse = tonumber },
}

local byName = {}
for _, entry in ipairs(Conditions.list) do byName[entry.name] = entry end

function Conditions.isField(name) return byName[name] ~= nil end

-- All of them for the help: "item, quality, ..."
function Conditions.names()
	local names = {}
	for i, entry in ipairs(Conditions.list) do names[i] = entry.name end
	return table.concat(names, ", ")
end

function Conditions.choices(name) return byName[name].choices end

local COMPARE = {
	["<"] = function(a, b) return a < b end, [">"] = function(a, b) return a > b end,
	["<="] = function(a, b) return a <= b end, [">="] = function(a, b) return a >= b end,
}

-- Makes a condition out of what the player has written or chosen, such as "quality", "<=",
-- "green". Returns it, or nil and what is wrong.
function Conditions.make(name, op, text)
	local entry = byName[name]
	if entry.part and op == "~" then op = "=" end
	if op ~= "=" and not (entry.numeric and COMPARE[op]) then return nil, name .. " cannot be used with " .. op .. "." end
	local value = text ~= "" and entry.parse(text)
	if not value then return nil, "Cannot read the value of " .. name .. "." end
	return { name, op, value }
end

function Conditions.text(condition)
	local name, op, value = unpack(condition)
	local text = byName[name].text
	return name .. op .. (text and text(value) or value)
end

-- Whether all of them match the item in this slot. bag is nil for the guild bank.
function Conditions.match(conditions, info, bag, slot)
	for _, condition in ipairs(conditions) do
		local entry, op, value = byName[condition[1]], condition[2], condition[3]
		local actual = entry.read(info, bag, slot)
		if entry.part then
			if not actual:find(value, 1, true) then return false end
		elseif op == "=" then
			if actual ~= value then return false end
		elseif not COMPARE[op](actual, value) then
			return false
		end
	end
	return #conditions > 0
end

-- The conditions of a rule for one item, and the way back: the item, or nil for a group, and
-- whether that is the only condition.
function Conditions.forItem(id) return { { "item", "=", id } } end
function Conditions.item(conditions)
	for _, condition in ipairs(conditions) do if condition[1] == "item" then return condition[3], #conditions == 1 end end
	return nil, false
end
