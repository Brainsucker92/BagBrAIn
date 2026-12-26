-- What the rules still have to move, see "Quota" in GLOSSARY.md: plans it from what is
-- there, keeps count of what has been moved, and knows when a rule is done or why it is not. The
-- other files only report what they have seen and what happened. Nothing here touches the game.
local _, ns = ...
local Quota = {}
ns.Quota = Quota
local Items, Rules, Actions, Conditions = ns.Items, ns.Rules, ns.Actions, ns.Conditions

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

-- how many -------------------------------------------------------------------
-- How many of each item are in the bags (or in the bank): by key, which tells enchanted copies
-- apart, and by ID for all copies together.
local function count(bags)
	local counts = {}
	Items.each(bags, function(_, _, info, n)
		counts[info.key], counts[info.id] = (counts[info.key] or 0) + n, (counts[info.id] or 0) + n
	end)
	return counts
end

-- Only here is it calculated how many a rule wants to move, from what is there: due(entry, carried)
-- with the counts of the bags. What is given away is counted for each copy, so that "keep 1" does
-- not give away the enchanted one. For what the player wants to have, any copy will do.
local function calculator()
	local inBank
	return function(entry, carried)
		local rule, info, action = entry.rule, entry.info, Actions.of(entry.rule)
		local function banked()
			inBank = inBank or count(ns.BANK)
			return inBank[info.key] or 0
		end
		if not entry.into then return action.out(rule, carried[info.key] or 0, banked) end
		return rule.count and math.huge or action.into(rule, carried[info.id] or 0, banked)
	end
end

-- whether a plan still holds -------------------------------------------------
-- Between the plan and a move the player may have removed the rule, put another one in front
-- of it, saved an equipment set, moved the item, used some or got more. So the jobs ask right before
-- every move: Quota.still how many, and Quota.refusal whether from this slot.

-- For a list of tasks or stacks, in the order they are to go: how many of each may go right now, as
-- entry -> number. Never more than its n.
function Quota.still(entries)
	local numbers, carried, due = {}, count(ns.BAGS), calculator()
	for _, entry in ipairs(entries) do
		local n, info = math.max(math.min(due(entry, carried), entry.n), 0), entry.info
		numbers[entry] = n
		if entry.into then
			carried[info.id] = (carried[info.id] or 0) + n
		else
			carried[info.key] = (carried[info.key] or 0) - n
		end
	end
	return numbers
end

-- Returns why the rule of this entry must not move the item in this slot, or nil. bag is nil
-- for the guild bank.
local function objection(entry, info, bag, slot)
	for _, found in ipairs(Rules.sharing(info, bag, slot, Rules.worn())) do
		if found.rule == entry.rule or entry.rules and entry.rules[found.rule] then
			if entry.into or not found.protected then return end -- fetching is always allowed
			return ("it is protected (%s)"):format(found.protected)
		end
	end
	return Rules.number(entry.rule) and "the rule does not apply any more" or "the rule has been removed"
end

-- For a task or a stack: returns why it must not take the item in this slot, or nil. Also returns
-- whether that was already so when a task was planned: then it is no news for the player.
function Quota.refusal(entry, info, slot)
	local reason = objection(entry, info, slot.bag, slot.slot)
	return reason, reason and entry.known and entry.known[reason] or false
end

-- planning -------------------------------------------------------------------
-- Leaves out the tasks that have nothing to do.
local function busy(tasks)
	local numbers = Quota.still(tasks)
	for i = #tasks, 1, -1 do if numbers[tasks[i]] <= 0 then table.remove(tasks, i) end end
	return tasks
end

-- Tasks for Transfer.lua: everything whose rule passes the filter, except the number that
-- the rule says to keep. Each is { info, rule, n }, for all stacks of this item together. n is how
-- many it may move at most, what it has moved is taken off. How many it really has to move
-- changes with what the player does: ask Quota.still. The rest is only for this file.
function Quota.surplus(filter)
	local tasks, known, carried, worn, quota = {}, {}, count(ns.BAGS), Rules.worn(), budget()
	local function ruleOf(info, bag, slot)
		local _, rule, protected = Rules.find(info, bag, slot, worn)
		if rule and not protected and filter(rule) then return rule end
	end
	Items.each(ns.BAGS, function(bag, slot, info)
		local rule = not known[info.key] and ruleOf(info, bag, slot)
		if rule then
			local task = { info = info, rule = rule, n = math.huge, rules = {}, known = {} }
			if rule.count then
				task.n = math.max(math.min(carried[info.key], quota.left(rule)), 0)
				quota.take(rule, task.n)
			end
			known[info.key] = task
			table.insert(tasks, task)
		end
	end)
	Items.each(ns.BAGS, function(bag, slot, info) -- the stacks of an item can be bound differently
		local task = known[info.key]
		if not task then return end
		local rule = ruleOf(info, bag, slot)
		if rule then task.rules[rule] = true else task.known[objection(task, info, bag, slot)] = true end
	end)
	return busy(tasks)
end

-- The same for vendor and mail, stack by stack, only for Stacks.lua: a list of { bag, slot, info,
-- count, n, rule }. n is how many of the stack are to go, see Stacks.ready. If several
-- rules share a stack, each gets an entry, with the same from = { count }.
-- Locked stacks cannot be moved now and are left out, unless evenLocked is true.
function Quota.stacks(filter, evenLocked)
	local all, stacks, left, due, worn = {}, {}, count(ns.BAGS), calculator(), Rules.worn()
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
		local n = math.min(stack.count, due(stack, left), quota.left(rule))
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

-- searching ------------------------------------------------------------------
-- What the rules want to have out of the bank, or out of the guild bank tab by tab. A one-time rule
-- takes what there is and does not wait for somebody to bring the rest. That is known only when
-- every place it can take from has been seen, so this keeps the book for all of them.
--   look(stacks, wanted, more)  a place has been seen. stacks: a list of { info, count, rule } of
--             what is there; wanted(rule): whether the rule takes from here; more(rule), if given:
--             whether it can also take from places that come later. Returns the tasks for here
--   unread(wanted)  a place could not be read, for the same rules: nobody knows what is there
--   close()   there are no more places
function Quota.search()
	local search, seen = {}, {} -- seen: rule -> { tasks, hidden, unread }
	local function each(wanted, visit)
		for _, entry in ipairs(Rules.all()) do
			local rule = entry.rule
			if wanted(rule) then
				seen[rule] = seen[rule] or { tasks = {} }
				visit(rule, seen[rule])
			end
		end
	end

	-- The last place for this rule. What could not be moved is still wanted, what is not there is not.
	local function conclude(rule, found)
		seen[rule] = nil
		if found.unread or (rule.count or 0) <= 0 then return end
		if #found.tasks > 0 then
			local left = 0
			for _, task in ipairs(found.tasks) do left = left + task.n end
			rule.count = math.min(rule.count, left)
			return
		end
		local id = Conditions.item(rule.conditions)
		if not id then return end
		local where = Actions.of(rule).place == "bank" and "the bank" or rule.tab and "tab " .. rule.tab .. " of the guild bank" or "the guild bank"
		if found.hidden then
			ns.print("%s is not taken out of %s, another rule goes first: %s", ns.Names.link(id) or id, where, Rules.text(found.hidden))
		else
			ns.print("%s is not in %s", ns.Names.link(id) or id, where)
		end
	end

	function search.look(stacks, wanted, more)
		local tasks, known, available, quota = {}, {}, {}, budget()
		for _, stack in ipairs(stacks) do
			local key = stack.info.key
			available[key] = (available[key] or 0) + stack.count
			if stack.rule and wanted(stack.rule) then
				if not known[key] then
					known[key] = { info = stack.info, rule = stack.rule, rules = {}, known = {}, into = true }
					table.insert(tasks, known[key])
				end
				known[key].rules[stack.rule] = true
			end
		end
		for _, stack in ipairs(stacks) do
			local task = known[stack.info.key]
			if task and not task.rules[stack.rule] then task.known["the rule does not apply any more"] = true end
		end
		for _, task in ipairs(tasks) do
			task.n = math.min(available[task.info.key], quota.left(task.rule))
			quota.take(task.rule, task.n)
		end
		each(wanted, function(rule, found)
			for _, task in ipairs(tasks) do if task.rule == rule then table.insert(found.tasks, task) end end
			for _, stack in ipairs(stacks) do
				if stack.rule and stack.rule ~= rule and Conditions.item(rule.conditions) == stack.info.id then found.hidden = stack.rule end
			end
			if not (more and more(rule)) then conclude(rule, found) end
		end)
		return busy(tasks)
	end

	function search.unread(wanted) each(wanted, function(_, found) found.unread = true end) end

	function search.close()
		for _, entry in ipairs(Rules.all()) do
			if seen[entry.rule] then conclude(entry.rule, seen[entry.rule]) end
		end
	end
	return search
end

-- keeping count --------------------------------------------------------------
-- A rule for the account can be begun by one character and carried out by another, so
-- rule.started is a list: [ns.charKey] = true for everybody who has something left, as far as they
-- know. It used to be only true, and for the account nobody can tell any more who that was.
ns.on("PLAYER_LOGIN", function()
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if rule.started == true then rule.started = not entry.account and { [ns.charKey] = true } or nil end
	end
end)

-- The server has confirmed that n items of this task or stack have been moved.
function Quota.moved(entry, n)
	local rule = entry.rule
	entry.n = entry.n - n
	if rule.count then rule.count = rule.count - n end
	if rule.once then
		rule.started = rule.started or {}
		rule.started[ns.charKey] = true
	end
end

-- Nobody can see any more whether these n items were moved, because the window was
-- closed or the server does not answer. They count as moved: better move too few the
-- next time than too many. Without a number there cannot be too many: the rule stays until
-- nothing is left, and that can be seen.
function Quota.unseen(entry, n)
	if entry.rule.count then entry.rule.unseen = true end
	Quota.moved(entry, n)
end

-- For rules that bring items into the bags: whether something is still missing, as far
-- as that is known without looking for it. Only for a single item it is certain.
function Quota.lacking(rule)
	if rule.count then return rule.count > 0 end
	local id, alone = Conditions.item(rule.conditions)
	return not alone or calculator()({ rule = rule, info = { id = id }, into = true }, count(ns.BAGS)) > 0
end

-- Whether the bags still hold something for this rule. Another rule can go first by now: then it
-- cannot move them, but it is not done either.
local function leftover(rule)
	local carried, due = count(ns.BAGS), calculator()
	for _, item in ipairs(Rules.matching(rule)) do
		if not item.protected and due({ rule = rule, info = item.info }, carried) > 0 then return true end
	end
	return false
end

-- Asked after every visit about a rule with once. Returns whether it is done and can be removed. If
-- only this character has just finished with it, also returns the keys of those who have not.
function Quota.settle(rule)
	if Actions.impossible(rule) or Actions.absent(rule) then return false end -- another character has to do it
	if not Actions.of(rule).out then return not Quota.lacking(rule) end
	if rule.count and rule.count <= 0 then return true end
	-- Who does not have the item yet has not begun, and the rule waits.
	local started = rule.started
	if not started or not started[ns.charKey] or leftover(rule) then return false end
	started[ns.charKey] = nil
	local others, _, entry = {}, Rules.number(rule)
	if entry and entry.account then -- the player can have given it to this character since
		for key in pairs(started) do table.insert(others, key) end
	end
	table.sort(others)
	return #others == 0, others
end
