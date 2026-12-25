-- What the rules still have to move, see "Quota" in GLOSSARY.md: plans it from what is
-- there, keeps count of what has been moved, and knows when a rule is done. The other
-- files only report what happened. Nothing here touches the game.
local _, ns = ...
local Quota = {}
ns.Quota = Quota
local Items, Rules, Actions = ns.Items, ns.Rules, ns.Actions

-- The number of a rule is for all items it matches together, for example two swords
-- with different enchants. So a plan has to know what it has already given out.
local function budget()
	local planned = {}
	return {
		planned = planned, -- rule -> number, only for rules that have one
		left = function(rule) return rule.count and rule.count - (planned[rule] or 0) or math.huge end,
		take = function(rule, n) if rule.count then planned[rule] = (planned[rule] or 0) + n end end,
	}
end

-- planning -------------------------------------------------------------------
-- How many of each kind of item are in the bags (or in the bank), by key.
function Quota.carried(bags)
	local carried = {}
	Items.each(bags or ns.BAGS, function(_, _, info, count) carried[info.key] = (carried[info.key] or 0) + count end)
	return carried
end

-- Tasks for Transfer.lua: everything whose rule passes the filter, except the
-- number that the rule says to keep.
function Quota.surplus(filter)
	local tasks, known, carried, worn = {}, {}, Quota.carried(), Rules.worn()
	local quota = budget()
	local inBank
	local function bankedOf(key)
		inBank = inBank or Quota.carried(ns.BANK)
		return inBank[key] or 0
	end
	local function ruleOf(info, bag, slot)
		local _, rule, protected = Rules.find(info, bag, slot, worn)
		if rule and not protected and filter(rule) then return rule end
	end
	local function allow(info, place) return ruleOf(info, place.bag, place.slot) ~= nil end
	Items.each(ns.BAGS, function(bag, slot, info)
		local rule = not known[info.key] and ruleOf(info, bag, slot)
		if rule then
			known[info.key] = true
			local want = Actions.of(rule).out(rule, carried[info.key], function() return bankedOf(info.key) end)
			if rule.count then
				want = math.max(math.min(want, carried[info.key], quota.left(rule)), 0)
				quota.take(rule, want)
			end
			if want > 0 then table.insert(tasks, { info = info, want = want, rule = rule, allow = allow }) end
		end
	end)
	return tasks
end

-- The same for vendor and mail, stack by stack: a list of { bag, slot, info, count,
-- n, rule }. n is how many of the stack are to go, see Split.prepare. If several
-- rules share a stack, each gets an entry, with the same from = { count }.
-- Locked stacks cannot be moved now and are left out, unless evenLocked is true.
function Quota.stacks(filter, evenLocked)
	local all, stacks, left, worn = {}, {}, Quota.carried(), Rules.worn()
	local shared, keys = {}, {} -- key -> { rules, stacks }, for numbers to several recipients
	local quota = budget()
	Items.each(ns.BAGS, function(bag, slot, info, count, locked)
		if locked and not evenLocked then return end
		local sharing, rules = Rules.sharing(info, bag, slot, worn), {}
		for _, found in ipairs(sharing) do if not found.protected then table.insert(rules, found.rule) end end
		local rule = rules[1]
		if not rule then return end
		if #sharing > 1 then
			local group = shared[info.key]
			if not group then
				group = { rules = rules, stacks = {} }
				shared[info.key] = group
				table.insert(keys, info.key)
			end
			table.insert(group.stacks, { bag = bag, slot = slot, info = info, from = { count = count }, free = count })
		elseif filter(rule, info) then
			table.insert(all, { bag = bag, slot = slot, info = info, count = count, rule = rule, order = #all })
		end
	end)
	table.sort(all, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.order < b.order
	end)
	local function another(i, n) -- a later stack of exactly this size saves the splitting
		for k = i + 1, #all do if all[k].info.key == all[i].info.key and all[k].count == n then return true end end
	end
	for i, stack in ipairs(all) do
		local key, rule = stack.info.key, stack.rule
		local n = math.min(stack.count, Actions.of(rule).out(rule, left[key]), quota.left(rule))
		if n == stack.count or n > 0 and not another(i, n) then
			stack.n = n
			left[key] = left[key] - n
			quota.take(rule, n)
			table.insert(stacks, stack)
		end
	end
	for _, key in ipairs(keys) do
		local group = shared[key]
		for _, rule in ipairs(group.rules) do
			local need = filter(rule, group.stacks[1].info) and quota.left(rule) or 0
			while need > 0 do
				-- a stack of exactly this size, otherwise the largest one
				local best
				for _, source in ipairs(group.stacks) do
					if source.free == need then best = source break end
					if source.free > 0 and (not best or source.free > best.free) then best = source end
				end
				if not best then break end
				local n = math.min(need, best.free)
				table.insert(stacks, { bag = best.bag, slot = best.slot, info = best.info, count = best.from.count,
					from = best.from, n = n, rule = rule })
				best.free, need = best.free - n, need - n
				quota.take(rule, n)
			end
		end
	end
	return stacks
end

-- The opposite: tasks for what the bank or guild bank has to give. stacks is a list
-- of { info, count, rule } of what is there, isWanted(rule) whether the rule applies.
-- searching(rule): more may be elsewhere, so its count must not be reduced yet.
function Quota.missing(stacks, isWanted, searching)
	local tasks, known, carried, available, quota = {}, {}, Quota.carried(), {}, budget()
	for _, stack in ipairs(stacks) do
		local key = stack.info.key
		available[key] = (available[key] or 0) + stack.count
		if stack.rule and isWanted(stack.rule) and not known[key] then
			known[key] = true
			table.insert(tasks, { info = stack.info, rule = stack.rule })
		end
	end
	for i = #tasks, 1, -1 do
		local task = tasks[i]
		local rule, there = task.rule, available[task.info.key]
		if rule.count then
			task.want = math.min(there, quota.left(rule))
			quota.take(rule, task.want)
		else
			task.want = Actions.of(rule).into(rule, carried[task.info.key] or 0, there)
		end
		if task.want <= 0 then table.remove(tasks, i) end
	end
	-- Fewer there than asked for: that is all, do not wait for somebody to bring more.
	for rule, n in pairs(quota.planned) do
		if not (searching and searching(rule)) then Quota.atMost(rule, n) end
	end
	return tasks
end

-- keeping count --------------------------------------------------------------
-- The server has confirmed that this rule has moved n items.
function Quota.moved(rule, n)
	rule.started = true
	if rule.count then rule.count = rule.count - n end
end

-- Nobody can see any more whether these n items were moved, because the window was
-- closed or the server does not answer. They count as moved: better move too few the
-- next time than too many. Without a number there cannot be too many: the rule stays until
-- nothing is left, and that can be seen.
function Quota.unseen(rule, n)
	if rule.count then rule.unseen = true end
	Quota.moved(rule, n)
end

-- There are only n items for this rule. The rest is not waited for.
function Quota.atMost(rule, n) if rule.count then rule.count = math.min(rule.count, n) end end

-- For rules that bring items into the bags: whether something is still missing, as far
-- as that is known without looking for it. Only for a single item it is certain.
function Quota.lacking(rule)
	if rule.count then return rule.count > 0 end
	local first = rule.conditions[1]
	return #rule.conditions > 1 or first[1] ~= "item" or GetItemCount(first[3]) < rule.keep
end

-- Whether a rule with once has nothing left to do.
function Quota.done(rule)
	local function this(other) return other == rule end
	local action = Actions.of(rule)
	if Actions.impossible(rule) then return false end -- another character has to do it
	if not action.out then return not Quota.lacking(rule) end
	if action.fills then
		if Quota.lacking(rule) then return false end
	elseif not rule.started then
		return false -- the player does not have the item yet, so the rule waits
	end
	if action.byStack then return #Quota.stacks(this, true) == 0 end -- a locked stack is still there
	return #Quota.surplus(this) == 0
end
