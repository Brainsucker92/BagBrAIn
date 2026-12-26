-- The player's rules: an ordered list, the first match wins. It consists of the rules
-- of this character (ns.char.rules), followed by those of the account (ns.db.rules).
-- A rule is { action, keep, to, tab, once, count, conditions = { { field, op, value }, ... } }.
-- With once, Visit.lua removes the rule after it has been carried out; started
-- is set by the first confirmed move. count is how many are still to be moved,
-- nil for all. Only rules for single items can have it. where is the place the recipient was
-- named for, see Recipients.lua; rules saved before 2026-12-25 do not have it.
-- What the actions mean is in Actions.lua.
local _, ns = ...
local Rules = {}
ns.Rules = Rules
local Items, Actions, Recipients = ns.Items, ns.Actions, ns.Recipients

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
	-- Also if it was saved without, or the character has changed its realm or faction since.
	for _, rule in ipairs(ns.char.rules) do if rule.to then rule.where = Recipients.place() end end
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

-- The number of a rule in this group that says the same as this one, or nil.
function Rules.twin(rule, account)
	for number, entry in ipairs(Rules.all()) do
		if entry.account == (account or false) and not Actions.absent(entry.rule) and Rules.text(entry.rule) == Rules.text(rule) then return number end
	end
end

-- The text of a rule for a list, with whom it applies to: "bank item=[Cloth] (account)"
function Rules.entryText(entry)
	if not entry.account then return Rules.text(entry.rule) end
	local absent = Actions.absent(entry.rule)
	return ("%s (account%s)"):format(Rules.text(entry.rule), absent and ", " .. absent or "")
end

-- The same text again means that the rules are the same, in the same order.
function Rules.state()
	local texts = {}
	for _, entry in ipairs(Rules.all()) do table.insert(texts, Rules.entryText(entry)) end
	return table.concat(texts, "\n")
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
-- all of them without a rule. Returns the moved rules and those left where they are because
-- they could never be carried out here: they mail to this character, or to somebody who is not
-- here.
function Rules.transfer(rule, toAccount)
	local from, to = groupOf(not toAccount), groupOf(toAccount)
	local moved, left = {}, {}
	for _, other in ipairs(from) do
		if not rule or other == rule then
			local useless = not toAccount and (Actions.impossible(other) or Actions.absent(other))
			table.insert(useless and left or moved, other)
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

-- What can change about an item in the bags and matters for the protection: whether a quest
-- needs it, how it is bound, and why it counts as worn. Everything the protection looks at
-- beside the item and the rule has to come from here, see Rules.bags.
local function circumstances(info, bag, slot, worn)
	local isQuest, questId = GetContainerItemQuestInfo(bag, slot)
	local bind = Items.tooltip(bag, slot)
	return (isQuest or questId or bind == "quest") and true or false, bind, worn[info.id]
end

-- Looks at the item in this slot now. Returns a function that can be asked later, wherever
-- the item is then: why it must not leave the bags by a rule, or nil. Of the rule only the
-- action, and for mail the recipient, are needed.
function Rules.protection(info, bag, slot, worn)
	local quest, bind, wornAs = circumstances(info, bag, slot, worn)
	return function(rule)
		if info.id == HEARTHSTONE then return "hearthstone" end
		if quest then return "quest item" end
		local refuses = Actions.of(rule).refuses
		return refuses and refuses(info, bind) or wornAs or Actions.impossible(rule)
	end
end

-- The same text again means that the rules see the same in the bags: the same items, as many of
-- each and as protected as before, no matter where they are. It reads every slot, so look first
-- whether Rules.bagEvents has gone up.
function Rules.bags()
	local counts, parts, worn = {}, {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		local quest, bind, wornAs = circumstances(info, bag, slot, worn)
		local kind = ("%d %s %s %s"):format(info.id, quest and "quest" or "", bind, wornAs or "")
		counts[kind] = (counts[kind] or 0) + count
	end)
	for kind, count in pairs(counts) do table.insert(parts, kind .. " x" .. count) end
	table.sort(parts)
	return table.concat(parts, "\n")
end

-- Goes up with everything that can change what the rules see in the bags.
Rules.bagEvents = 0
for _, event in ipairs({ "BAG_UPDATE", "EQUIPMENT_SETS_CHANGED" }) do
	ns.on(event, function() Rules.bagEvents = Rules.bagEvents + 1 end)
end
local function protected(rule, info, bag, slot, worn) return Rules.protection(info, bag, slot, worn)(rule) end

-- Whether the rule can take the item out of the bags.
local function canTake(rule) return Actions.of(rule).out ~= nil end

-- Returns the number of the first matching rule, the rule, and the reason if
-- the built-in protection forbids its action. bag is nil for the guild bank.
function Rules.find(info, bag, slot, worn)
	local own = #ns.char.rules
	for i = 1, own + #ns.db.rules do
		local rule = ns.char.rules[i] or ns.db.rules[i - own]
		if matches(rule, info, bag, slot) and not Actions.absent(rule) then
			return i, rule, bag and canTake(rule) and protected(rule, info, bag, slot, worn) or nil
		end
	end
end

-- Rules that send an exact number to different people apply side by side.
local function counted(rule) return rule.to and rule.once and rule.count ~= nil end

-- All rules that act on this item: the first match, and if that one sends an
-- exact number, the following ones that do so as well. Returns a list of { rule, protected }.
-- bag is nil for the guild bank.
function Rules.sharing(info, bag, slot, worn)
	local found = {}
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if matches(rule, info, bag, slot) and not Actions.absent(rule) then
			if #found > 0 and not (counted(found[1].rule) and counted(rule)) then break end
			table.insert(found, { rule = rule, protected = bag and canTake(rule) and protected(rule, info, bag, slot, worn) or nil })
		end
	end
	return found
end

-- conditions as text --------------------------------------------------------
local function parsePrice(text)
	text = text:gsub("%s", "")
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

function Rules.isField(field) return PARSERS[field] ~= nil end

-- Makes a condition out of what the player has written or chosen, such as "quality", "<=",
-- "green". Returns it, or nil and what is wrong.
function Rules.condition(field, op, text)
	if field == "name" and op == "~" then op = "=" end
	if op ~= "=" and not (NUMERIC[field] and (op == "<" or op == ">" or op == "<=" or op == ">=")) then
		return nil, field .. " cannot be used with " .. op .. "."
	end
	local value = text ~= "" and PARSERS[field](text)
	if not value then return nil, "Cannot read the value of " .. field .. "." end
	return { field, op, value }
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
		if field == "item" then value = ns.Names.link(value) or value end
		if field == "price" then value = GetCoinTextureString(value) end
		if type(value) == "string" and field ~= "item" and field ~= "price" and value:find(" ") then value = '"' .. value .. '"' end
		table.insert(parts, field .. op .. value)
	end
	if rule.once then table.insert(parts, "once") end
	return table.concat(parts, " ")
end

-- rules for single items ----------------------------------------------------
-- Puts a rule for one item, its only condition, first and removes the previous one for this item,
-- otherwise the new one would never be reached. Returns the removed rules.
-- A rule with once replaces only another such rule: the permanent one behind it
-- applies again when it is done. Rules of the other group (character or account) are
-- not touched, nor are rules that do not apply here. Numbers for different recipients do not
-- replace each other, and are served in the order they were given.
function Rules.setForItem(rule, account)
	local removed = {}
	local id = rule.conditions[1][3]
	local rules = groupOf(account)
	local position = 1
	for i = #rules, 1, -1 do
		local old = rules[i]
		local conditions = old.conditions
		local sameItem = #conditions == 1 and conditions[1][1] == "item" and conditions[1][3] == id and not Actions.absent(old)
		if sameItem and counted(rule) and counted(old) and Recipients.key(old.to) ~= Recipients.key(rule.to) then
			position = math.max(position, i + 1)
		elseif sameItem and (old.once or not rule.once) then
			table.insert(removed, 1, table.remove(rules, i))
			if position > i then position = position - 1 end
		end
	end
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
				protected = canTake(rule) and protected(rule, info, bag, slot, worn) or nil })
		end
	end)
	return result
end

-- Returns rule -> list of { info, count, protected }, without acting.
function Rules.preview()
	local result, worn = {}, Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count)
		for _, found in ipairs(Rules.sharing(info, bag, slot, worn)) do
			result[found.rule] = result[found.rule] or {}
			table.insert(result[found.rule], { info = info, count = count, protected = found.protected })
		end
	end)
	return result
end
