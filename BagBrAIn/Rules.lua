-- The player's rules: an ordered list, the first match wins. It consists of the rules
-- of this character (ns.char.rules), followed by those of the account (ns.db.rules).
-- A rule is { action, keep, to, tab, once, count, conditions = { { field, op, value }, ... } }.
-- With once, Visit.lua removes the rule after it has been carried out; started
-- is set by the first confirmed move. count is how many are still to be moved,
-- nil for all. Only rules for single items can have it.
--
-- never        no automatic handling
-- keep [n]     stays in the bags; with n the bank takes what is more and gives
--              what is missing. The player knows "keep n" as "stock n".
-- reserve n    the bank always has n: the bags give what is missing and take what
--              is more
-- sell, bank, guild [tab n], mail <name>, each also with "keep n": all but n
-- fetch n [tab n]   the guild bank gives what is missing, without tab from any tab
-- take         the bank gives count pieces, only with once; for the guild bank
--              that is fetch with a count instead of keep
local _, ns = ...
local Rules = {}
ns.Rules = Rules
local Items = ns.Items

local HEARTHSTONE = 6948
local ACTIONS = { never = true, keep = true, reserve = true, sell = true, bank = true, guild = true, mail = true, fetch = true }
local GIVES = { sell = true, bank = true, guild = true, mail = true } -- the item leaves the bags
local BOUND = { soulbound = true, account = true, quest = true }
local QUALITIES = { poor = 0, grey = 0, gray = 0, common = 1, white = 1, uncommon = 2, green = 2, rare = 3, blue = 3,
	epic = 4, purple = 4, legendary = 5, orange = 5, artifact = 6, heirloom = 7 }
local QUALITY_NAMES = { [0] = "grey", "white", "green", "blue", "epic", "legendary", "artifact", "heirloom" }
local BINDS = { none = true, soulbound = true, account = true, quest = true, pickup = true, equip = true, use = true }

ns.on("PLAYER_LOGIN", function()
	ns.db.rules = ns.db.rules or {}
	ns.char.rules = ns.char.rules or {}
	for _, entry in ipairs(Rules.all()) do
		if entry.rule.action == "stock" then entry.rule.action = "keep" end -- saved by a test version
	end
end)

-- Returns all rules that apply to this character, in order. The position in this list
-- is the number the player sees. Each entry is { rule, list, index }, with the list the
-- rule is saved in and its place there.
function Rules.all()
	local all = {}
	for _, list in ipairs({ ns.char.rules, ns.db.rules }) do
		for index, rule in ipairs(list) do table.insert(all, { rule = rule, list = list, index = index }) end
	end
	return all
end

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
	bind = function(info, bag, slot) return (Items.tooltip(bag, slot, info.link)) end,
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

-- Returns why this action must not be done with the item, or nil.
function Rules.protected(action, info, bag, slot, worn)
	if info.id == HEARTHSTONE then return "hearthstone" end
	local isQuest, questId = GetContainerItemQuestInfo(bag, slot)
	if isQuest or questId or Items.tooltip(bag, slot) == "quest" then return "quest item" end
	if (action == "guild" or action == "mail") and BOUND[Items.tooltip(bag, slot)] then return "bound to you" end
	if action == "sell" and info.price <= 0 then return "vendors do not buy it" end
	return worn[info.id]
end

-- Whether the rule can take the item out of the bags.
local function canTake(rule)
	return GIVES[rule.action] or rule.action == "reserve" or rule.action == "keep" and rule.keep
end

-- Returns the number of the first matching rule, the rule, and the reason if
-- the built-in protection forbids its action. bag is nil for the guild bank.
function Rules.find(info, bag, slot, worn)
	local own = #ns.char.rules
	for i = 1, own + #ns.db.rules do
		local rule = ns.char.rules[i] or ns.db.rules[i - own]
		if matches(rule, info, bag, slot) then
			return i, rule, bag and canTake(rule) and Rules.protected(rule.action, info, bag, slot, worn) or nil
		end
	end
end

-- Rules that send an exact number to different people apply side by side.
local function counted(rule) return rule.action == "mail" and rule.once and rule.count ~= nil end

-- All rules that act on this item: the first match, and if that one sends an exact
-- number, the following ones that do so as well. Returns the rules and their numbers.
function Rules.sharing(info, bag, slot)
	local rules, numbers = {}, {}
	for number, entry in ipairs(Rules.all()) do
		if matches(entry.rule, info, bag, slot) then
			if #rules > 0 and not (counted(rules[1]) and counted(entry.rule)) then break end
			table.insert(rules, entry.rule)
			table.insert(numbers, number)
		end
	end
	return rules, numbers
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
	local isStock = action == "stock"
	if isStock then action = "keep" end
	if not ACTIONS[action or ""] then return nil, "the action must be never, keep, stock, reserve, sell, bank, guild, fetch or mail" end
	local rule = { action = action, conditions = {} }
	if action == "mail" then
		rule.to, rest = rest:match("^([^%s=<>~]+)%s+(.*)$")
		if not rule.to then return nil, "mail needs a recipient" end
	elseif action == "keep" or action == "reserve" or action == "fetch" then
		local number, after = rest:match("^(%d+)%s+(.*)$")
		if number then rule.keep, rest = tonumber(number), after end
		if (action ~= "keep" or isStock) and not number then return nil, (isStock and "stock" or action) .. " needs a number" end
	end
	if action == "guild" or action == "fetch" then
		local tab, after = rest:match("^tab%s+(%d+)%s+(.*)$")
		rule.tab, rest = tonumber(tab or action == "guild" and 1 or nil), after or rest
		if rule.tab and rule.tab < 1 then return nil, "there is no tab 0" end
	end
	if GIVES[action] then
		local number, after = rest:match("^keep%s+(%d+)%s+(.*)$")
		if number then rule.keep, rest = tonumber(number), after end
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
	-- Whole groups such as all grey items are never sold by themselves.
	if action == "sell" and not (#rule.conditions == 1 and rule.conditions[1][1] == "item") then
		return nil, "only single items can be sold, use /bb vendor sell <item link>"
	end
	return rule
end

function Rules.text(rule)
	local parts = { rule.action == "keep" and rule.keep and "stock" or rule.action }
	if rule.to then table.insert(parts, rule.to) end
	if rule.keep and not GIVES[rule.action] then table.insert(parts, rule.keep) end
	if rule.count then table.insert(parts, rule.count) end
	if rule.tab then table.insert(parts, "tab " .. rule.tab) end
	if rule.keep and GIVES[rule.action] then table.insert(parts, "keep " .. rule.keep) end
	for _, condition in ipairs(rule.conditions) do
		local field, op, value = unpack(condition)
		if field == "quality" then value = QUALITY_NAMES[value] or value end
		if field == "item" then value = select(2, GetItemInfo(value)) or ns.Names.link(value) or value end
		if field == "price" then value = GetCoinTextureString(value) end
		if type(value) == "string" and field ~= "item" and field ~= "price" and value:find(" ") then value = '"' .. value .. '"' end
		table.insert(parts, field .. op .. value)
	end
	if rule.once then table.insert(parts, "once") end
	return table.concat(parts, " ")
end

-- rules for single items ----------------------------------------------------
-- Puts a rule for one item first and removes the previous one for this item,
-- otherwise the new one would never be reached. Returns the removed rule.
-- A rule with once replaces only another such rule: the permanent one behind it
-- applies again when it is done. Rules of the other group (character or account) are
-- not touched. Numbers for different recipients do not replace each other, and are
-- served in the order they were given.
function Rules.setForItem(rule, id, account)
	local removed
	local rules = account and ns.db.rules or ns.char.rules
	local position = 1
	for i = #rules, 1, -1 do
		local old = rules[i]
		local conditions = old.conditions
		local sameItem = #conditions == 1 and conditions[1][1] == "item" and conditions[1][3] == id
		if sameItem and counted(rule) and counted(old) and old.to:lower() ~= rule.to:lower() then
			position = math.max(position, i + 1)
		elseif sameItem and (old.once or not rule.once) then
			removed = table.remove(rules, i)
			if position > i then position = position - 1 end
		end
	end
	rule.conditions = { { "item", "=", id } }
	table.insert(rules, position, rule)
	return removed
end

-- Moves rules from the account to this character or back, to the end of the list there.
-- number is nil for all. Returns the moved rules and those left out because they mail
-- to this character and could never be carried out here.
function Rules.transfer(number, toAccount)
	local from, to = ns.db.rules, ns.char.rules
	if toAccount then from, to = to, from end
	local moved, left, me = {}, {}, UnitName("player"):lower()
	for position, entry in ipairs(Rules.all()) do
		if entry.list == from and (not number or position == number) then
			local toMe = not number and not toAccount and entry.rule.to and entry.rule.to:lower() == me
			table.insert(toMe and left or moved, entry.rule)
		end
	end
	for _, rule in ipairs(moved) do
		for i = #from, 1, -1 do if from[i] == rule then table.remove(from, i) end end
		table.insert(to, rule)
	end
	return moved, left
end

-- preview -------------------------------------------------------------------
-- The items in the bags that a rule not yet added would match. Each entry is
-- { info, count, rule, protected }, with the number of an existing rule that matches.
function Rules.matching(rule)
	local result, worn = {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		if matches(rule, info, bag, slot) then
			table.insert(result, { info = info, count = count, rule = (Rules.find(info, bag, slot, worn)),
				protected = canTake(rule) and Rules.protected(rule.action, info, bag, slot, worn) or nil })
		end
	end)
	return result
end

-- Returns rule number -> list of { info, count, protected }, without acting.
function Rules.preview()
	local result, worn = {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		local _, _, protected = Rules.find(info, bag, slot, worn)
		local _, numbers = Rules.sharing(info, bag, slot)
		for _, number in ipairs(numbers) do
			result[number] = result[number] or {}
			table.insert(result[number], { info = info, count = count, protected = protected })
		end
	end)
	return result
end
