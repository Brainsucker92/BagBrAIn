-- The player's rules: an ordered list, the first match wins. It consists of the rules
-- of this character (ns.char.rules), followed by those of the account (ns.db.rules).
-- A rule is { action, keep, to, tab, once, count, conditions = { { field, op, value }, ... } }.
-- With once, Visit.lua removes the rule after it has been carried out; started
-- is set by the first confirmed move. count is how many are still to be moved,
-- nil for all. Only rules for single items can have it.
-- What the actions mean is in Actions.lua.
local _, ns = ...
local Rules = {}
ns.Rules = Rules
local Items, Actions = ns.Items, ns.Actions

local HEARTHSTONE = 6948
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

-- the list -------------------------------------------------------------------
-- Only this file changes the two lists. The others get the rules themselves and give them
-- back, not their numbers: a number is right only until a rule is added or removed, and a
-- one-time rule can be done at any moment.
local function groupOf(account) return account and ns.db.rules or ns.char.rules end

-- Returns the list the rule is saved in and its place there, or nil if it is gone.
local function placeOf(rule)
	for _, list in ipairs({ ns.char.rules, ns.db.rules }) do
		for index, other in ipairs(list) do if other == rule then return list, index end end
	end
end

-- Returns all rules that apply to this character, in order. The position in this list
-- is the number the player sees. Each entry is { rule, account }, with account true if the
-- rule applies to all characters.
function Rules.all()
	local all = {}
	for _, rule in ipairs(ns.char.rules) do table.insert(all, { rule = rule, account = false }) end
	for _, rule in ipairs(ns.db.rules) do table.insert(all, { rule = rule, account = true }) end
	return all
end

-- Returns the number of this rule now and its entry from Rules.all, or nil if it is gone.
function Rules.number(rule)
	for number, entry in ipairs(Rules.all()) do if entry.rule == rule then return number, entry end end
end

-- The number a new rule would get: behind the others of its group, or before them.
function Rules.nextNumber(account, first)
	return (account and #ns.char.rules or 0) + (first and 1 or #groupOf(account) + 1)
end

-- Adds a rule there.
function Rules.add(rule, account, first)
	local list = groupOf(account)
	table.insert(list, first and 1 or #list + 1, rule)
end

-- Returns whether the rule was still there.
function Rules.remove(rule)
	local list, index = placeOf(rule)
	if list then table.remove(list, index) end
	return list ~= nil
end

-- Moves a rule to the place where the other one is now. Returns false if that is not
-- possible, because one of them is gone or they are not in the same group.
function Rules.move(rule, other)
	local list, index = placeOf(rule)
	local otherList, target = placeOf(other)
	if not list or list ~= otherList then return false end
	table.insert(list, target, table.remove(list, index))
	return true
end

-- Moves a rule from the account to this character or back, to the end of the list there, or
-- all of them without a rule. Returns the moved rules and those left out because they mail
-- to this character and could never be carried out here.
function Rules.transfer(rule, toAccount)
	local from, to = groupOf(not toAccount), groupOf(toAccount)
	local moved, left, me = {}, {}, UnitName("player"):lower()
	for _, other in ipairs(from) do
		if not rule or other == rule then
			local toMe = not rule and not toAccount and other.to and other.to:lower() == me
			table.insert(toMe and left or moved, other)
		end
	end
	for _, other in ipairs(moved) do
		Rules.remove(other)
		table.insert(to, other)
	end
	return moved, left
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

-- Returns why this action (its name) must not be done with the item, or nil.
function Rules.protected(action, info, bag, slot, worn)
	if info.id == HEARTHSTONE then return "hearthstone" end
	local isQuest, questId = GetContainerItemQuestInfo(bag, slot)
	local bind = Items.tooltip(bag, slot)
	if isQuest or questId or bind == "quest" then return "quest item" end
	local refuses = Actions.get(action).refuses
	return refuses and refuses(info, bind) or worn[info.id]
end

-- Whether the rule can take the item out of the bags.
local function canTake(rule) return Actions.of(rule).out ~= nil end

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
local function counted(rule) return rule.to and rule.once and rule.count ~= nil end

-- All rules that act on this item: the first match, and if that one sends an exact
-- number, the following ones that do so as well.
function Rules.sharing(info, bag, slot)
	local rules = {}
	for _, entry in ipairs(Rules.all()) do
		if matches(entry.rule, info, bag, slot) then
			if #rules > 0 and not (counted(rules[1]) and counted(entry.rule)) then break end
			table.insert(rules, entry.rule)
		end
	end
	return rules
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

local function actionNames()
	local names = {}
	for _, action in ipairs(Actions.list) do if not action.internal then table.insert(names, action.name) end end
	return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names]
end

-- Example: keep 20 item=[Link]   bank quality<=green type=Armor level<100
-- Returns the rule, or nil and what is wrong.
function Rules.parse(text)
	local name, rest = text:match("^%s*(%a+)%s*(.*)$")
	local action = name and Actions.get(name:lower())
	if not action or action.internal then return nil, "the action must be " .. actionNames() end
	local rule = { action = action.saved or action.name, conditions = {} }
	if action.to then
		rule.to, rest = rest:match("^([^%s=<>~]+)%s+(.*)$")
		if not rule.to then return nil, action.name .. " needs a recipient" end
	end
	if action.number then
		local number, after = rest:match("^(%d+)%s+(.*)$")
		if number then rule.keep, rest = tonumber(number), after end
		if action.number == "needed" and not number then return nil, action.name .. " needs a number" end
	end
	if action.tab then
		local tab, after = rest:match("^tab%s+(%d+)%s+(.*)$")
		rule.tab, rest = tab and tonumber(tab) or action.defaultTab, after or rest
		if rule.tab and rule.tab < 1 then return nil, "there is no tab 0" end
	end
	if action.allBut then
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
	if action.single and not (#rule.conditions == 1 and rule.conditions[1][1] == "item") then return nil, action.single end
	return rule
end

function Rules.text(rule)
	local action = Actions.of(rule)
	local parts = { action.name }
	if rule.to then table.insert(parts, rule.to) end
	if rule.keep and not action.allBut then table.insert(parts, rule.keep) end
	if rule.count then table.insert(parts, rule.count) end
	if rule.tab then table.insert(parts, "tab " .. rule.tab) end
	if rule.keep and action.allBut then table.insert(parts, "keep " .. rule.keep) end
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
	local rules = groupOf(account)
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

-- Returns rule -> list of { info, count, protected }, without acting.
function Rules.preview()
	local result, worn = {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		local _, _, protected = Rules.find(info, bag, slot, worn)
		for _, rule in ipairs(Rules.sharing(info, bag, slot)) do
			result[rule] = result[rule] or {}
			table.insert(result[rule], { info = info, count = count, protected = protected })
		end
	end)
	return result
end
