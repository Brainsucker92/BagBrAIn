-- The player's rules: an ordered list, the first match wins.
-- A rule is { action, keep or to, conditions = { { field, op, value }, ... } }.
local _, ns = ...
local Rules = {}
ns.Rules = Rules
local Items = ns.Items

local HEARTHSTONE = 6948
local ACTIONS = { never = true, keep = true, bank = true, mail = true }
local QUALITIES = { poor = 0, grey = 0, gray = 0, common = 1, white = 1, uncommon = 2, green = 2, rare = 3, blue = 3,
	epic = 4, purple = 4, legendary = 5, orange = 5, artifact = 6, heirloom = 7 }
local QUALITY_NAMES = { [0] = "grey", "white", "green", "blue", "epic", "legendary", "artifact", "heirloom" }
local BINDS = { none = true, soulbound = true, account = true, quest = true, pickup = true, equip = true, use = true }

ns.on("PLAYER_LOGIN", function()
	ns.db.rules = ns.db.rules or {}
end)

-- matching ------------------------------------------------------------------
local function compare(a, op, b)
	if op == "=" then return a == b end
	if op == "<" then return a < b end
	if op == ">" then return a > b end
	if op == "<=" then return a <= b end
	return a >= b
end

-- What a condition looks at. bind needs a tooltip, so it is read only on demand.
local FIELDS = {
	item = function(info) return info.id end,
	quality = function(info) return info.quality end,
	level = function(info) return info.level end,
	price = function(info) return info.price end,
	type = function(info) return info.type:lower() end,
	subtype = function(info) return info.subtype:lower() end,
	name = function(info) return info.name:lower() end,
	bind = function(_, bag, slot) return (Items.tooltip(bag, slot)) end,
}

local function matches(rule, info, bag, slot)
	for _, condition in ipairs(rule.conditions) do
		local field, op, value = unpack(condition)
		local actual = FIELDS[field](info, bag, slot)
		if field == "name" then
			if not actual:find(value, 1, true) then return false end
		elseif not compare(actual, op, value) then
			return false
		end
	end
	return #rule.conditions > 0
end

-- built-in protection -------------------------------------------------------
-- The IDs of equipped items and equipment sets. A second copy of such an item is
-- protected as well: better keep one too many than sell the wrong one.
function Rules.worn()
	local worn = {}
	for slot = 0, 19 do
		local id = GetInventoryItemID("player", slot)
		if id then worn[id] = "equipped" end
	end
	for i = 1, GetNumEquipmentSets() do
		local name = GetEquipmentSetInfo(i)
		for _, id in pairs(name and GetEquipmentSetItemIDs(name) or {}) do
			worn[id] = worn[id] or "equipment set"
		end
	end
	return worn
end

-- Returns why the item must not be sold or mailed, or nil.
function Rules.protected(info, bag, slot, worn)
	if info.id == HEARTHSTONE then return "hearthstone" end
	local isQuest, questId = GetContainerItemQuestInfo(bag, slot)
	if isQuest or questId or Items.tooltip(bag, slot) == "quest" then return "quest item" end
	return worn[info.id]
end

-- Returns the number of the first matching rule, the rule, and the reason if
-- the built-in protection forbids its action.
function Rules.find(info, bag, slot, worn)
	for i, rule in ipairs(ns.db.rules) do
		if matches(rule, info, bag, slot) then
			return i, rule, rule.action == "mail" and Rules.protected(info, bag, slot, worn) or nil
		end
	end
end

-- Returns why the player's command must not give this item away, or nil.
function Rules.refusal(info, bag, slot, worn)
	local protected = Rules.protected(info, bag, slot, worn)
	if protected then return "protected: " .. protected end
	local number, rule = Rules.find(info, bag, slot, worn)
	if rule and (rule.action == "never" or rule.action == "keep") then
		return ("rule %d says %s"):format(number, rule.action)
	end
end

-- text to rule --------------------------------------------------------------
local function parsePrice(text)
	local number = tonumber(text)
	if number then return number end
	local gold, silver, copper = text:match("(%d+)g"), text:match("(%d+)s"), text:match("(%d+)c")
	if text:gsub("%d+[gsc]", "") ~= "" then return end -- something else than 1g20s5c
	return (tonumber(gold) or 0) * 10000 + (tonumber(silver) or 0) * 100 + (tonumber(copper) or 0)
end

local PARSERS = {
	item = function(text) return tonumber(text:match("item:(%d+)") or text) end,
	quality = function(text) return QUALITIES[text:lower()] or tonumber(text) end,
	level = tonumber,
	price = parsePrice,
	type = string.lower, subtype = string.lower, name = string.lower,
	bind = function(text) text = text:lower(); return BINDS[text] and text or nil end,
}
local NUMERIC = { quality = true, level = true, price = true }

-- Takes one value off the front of the text: an item link, "quoted" or a word.
local function takeValue(text)
	for _, pattern in ipairs({ "^(|c%x+|H.-|h.-|h|r)%s*(.*)$", "^(|H.-|h.-|h)%s*(.*)$", '^"([^"]*)"%s*(.*)$', "^(%S+)%s*(.*)$" }) do
		local value, rest = text:match(pattern)
		if value then return value, rest end
	end
end

-- Example: keep 20 item=[Link]   bank quality<=green type=Armor level<100
-- Returns the rule, or nil and what is wrong.
function Rules.parse(text)
	local action, rest = text:match("^%s*(%a+)%s*(.*)$")
	action = action and action:lower()
	if action == "sell" then return nil, "there are no rules for selling, use /bb vendor sell <item link>" end
	if not ACTIONS[action or ""] then return nil, "the action must be never, keep, bank or mail" end
	local rule = { action = action, conditions = {} }
	if action == "keep" then
		local number, after = rest:match("^(%d+)%s+(.*)$")
		if number then rule.keep, rest = tonumber(number), after end
	elseif action == "mail" then
		rule.to, rest = rest:match("^([^%s=<>~]+)%s+(.*)$")
		if not rule.to then return nil, "mail needs a recipient" end
	end
	while rest ~= "" do
		local field, op, after = rest:match("^(%a+)%s*([<>=~]+)%s*(.*)$")
		field = field and field:lower()
		if not PARSERS[field or ""] then return nil, "cannot read '" .. rest .. "'" end
		if field == "name" and op == "~" then op = "=" end
		if op ~= "=" and not (NUMERIC[field] and (op == "<" or op == ">" or op == "<=" or op == ">=")) then
			return nil, field .. " cannot be used with " .. op
		end
		local word, remaining = takeValue(after)
		local value = word and word ~= "" and PARSERS[field](word)
		if not value then return nil, "cannot read the value of " .. field end
		table.insert(rule.conditions, { field, op, value })
		rest = remaining
	end
	if #rule.conditions == 0 then return nil, "a rule needs at least one condition" end
	return rule
end

function Rules.text(rule)
	local parts = { rule.action }
	if rule.keep or rule.to then table.insert(parts, tostring(rule.keep or rule.to)) end
	for _, condition in ipairs(rule.conditions) do
		local field, op, value = unpack(condition)
		if field == "quality" then value = QUALITY_NAMES[value] or value end
		if field == "item" then value = select(2, GetItemInfo(value)) or value end
		if field == "price" then value = GetCoinTextureString(value) end
		if type(value) == "string" and field ~= "item" and field ~= "price" and value:find(" ") then value = '"' .. value .. '"' end
		table.insert(parts, field .. op .. value)
	end
	return table.concat(parts, " ")
end

-- preview -------------------------------------------------------------------
-- Returns rule number -> list of { info, count, protected }, without acting.
function Rules.preview()
	local result, worn = {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		local number, _, protected = Rules.find(info, bag, slot, worn)
		if number then
			result[number] = result[number] or {}
			table.insert(result[number], { info = info, count = count, protected = protected })
		end
	end)
	return result
end
