-- Carries out the rules when the player visits a bank, guild bank, vendor or
-- mailbox. Each place registers phases, which run one after the other.
local _, ns = ...
local Visit = {}
ns.Visit = Visit
local Items, Rules, Turn = ns.Items, ns.Rules, ns.Turn

local DELAY = 0.5 -- the window and its contents need a moment

local places = {} -- kind -> { open, phases }
local queue       -- { kind, phases, at }

local function begin(kind)
	local phases = places[kind].phases()
	table.insert(phases, function() Visit.settle(kind) end)
	queue = { kind = kind, phases = phases, at = GetTime() + DELAY }
end

-- phases() returns a list of functions. A phase that returns true is not finished
-- and is called again in the next frame. closed() is called when the window closes.
function Visit.register(kind, openEvent, closeEvent, phases, closed)
	places[kind] = { open = false, phases = phases }
	ns.on(openEvent, function() places[kind].open = true; begin(kind) end)
	ns.on(closeEvent, function()
		places[kind].open = false
		if queue and queue.kind == kind then queue = nil end
		if closed then closed() end
		Visit.settle(kind)
	end)
end

-- After a rule was changed: carries it out now if the player is already there.
function Visit.again(kind) if places[kind].open then begin(kind) end end

function Visit.stop() queue = nil end
function Visit.active() return queue ~= nil end

local turn = Turn.join({
	active = Visit.active, stop = Visit.stop,
	over = function() return "the rules have been carried out" end,
})

CreateFrame("Frame"):SetScript("OnUpdate", function()
	if not queue or GetTime() < queue.at then return end
	if not Turn.mine(turn) then return end
	if CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then return end
	local phase = queue.phases[1]
	if not phase then queue = nil return end
	local current = queue
	if not phase() then table.remove(current.phases, 1) end
end)

-- what the rules say about the bags ------------------------------------------
-- How many of each kind of item are in the bags (or in the bank), by key.
function Visit.carried(bags)
	local carried = {}
	Items.each(bags or ns.BAGS, function(_, _, info, count) carried[info.key] = (carried[info.key] or 0) + count end)
	return carried
end

-- Tasks for Transfer.lua: everything whose rule passes the filter, except the
-- number that the rule says to keep.
function Visit.surplus(filter)
	local tasks, known, carried, worn = {}, {}, Visit.carried(), Rules.worn()
	local banked
	local planned = {} -- rule -> number; two swords with different enchants are two tasks
	local function ruleOf(info, bag, slot)
		local _, rule, protected = Rules.find(info, bag, slot, worn)
		if rule and not protected and filter(rule) then return rule end
	end
	local function allow(info, place) return ruleOf(info, place.bag, place.slot) ~= nil end
	Items.each(ns.BAGS, function(bag, slot, info)
		local rule = not known[info.key] and ruleOf(info, bag, slot)
		if rule then
			known[info.key] = true
			local want = rule.keep and carried[info.key] - rule.keep or math.huge
			if rule.action == "reserve" then
				banked = banked or Visit.carried(ns.BANK)
				want = rule.keep - (banked[info.key] or 0)
			end
			if rule.count then
				want = math.min(want, carried[info.key], rule.count - (planned[rule] or 0))
				planned[rule] = (planned[rule] or 0) + math.max(want, 0)
			end
			if want > 0 then table.insert(tasks, { info = info, want = want, rule = rule, allow = allow }) end
		end
	end)
	return tasks
end

-- The same for vendor and mail, stack by stack: a list of { bag, slot, info, count,
-- n, rule }. n is how many of the stack are to go, see Split.prepare. If several
-- rules share a stack, each gets an entry, with the same from = { count }.
function Visit.stacks(filter)
	local all, stacks, left, worn = {}, {}, Visit.carried(), Rules.worn()
	local shared, keys = {}, {} -- key -> { rules, stacks }, for numbers to several recipients
	local planned = {} -- rule -> number, for rules with a count
	Items.each(ns.BAGS, function(bag, slot, info, count, locked)
		local _, rule, protected = Rules.find(info, bag, slot, worn)
		if not rule or protected or locked then return end
		local rules = Rules.sharing(info, bag, slot)
		if #rules > 1 then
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
		local n = math.min(stack.count, left[key] - (rule.keep or 0), rule.count and rule.count - (planned[rule] or 0) or math.huge)
		if n == stack.count or n > 0 and not another(i, n) then
			stack.n = n
			left[key], planned[rule] = left[key] - n, (planned[rule] or 0) + n
			table.insert(stacks, stack)
		end
	end
	for _, key in ipairs(keys) do
		local group = shared[key]
		for _, rule in ipairs(group.rules) do
			local need = filter(rule, group.stacks[1].info) and rule.count - (planned[rule] or 0) or 0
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
				best.free, need, planned[rule] = best.free - n, need - n, (planned[rule] or 0) + n
			end
		end
	end
	return stacks
end

-- The opposite: tasks for what the bank or guild bank has to give. stacks is a list
-- of { info, count, rule } of what is there, isWanted(rule) whether the rule applies.
-- searching(rule): more may be elsewhere, so its count must not be reduced yet.
function Visit.missing(stacks, isWanted, searching)
	local tasks, known, carried, available, planned = {}, {}, Visit.carried(), {}, {}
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
			task.want = math.min(there, rule.count - (planned[rule] or 0))
			planned[rule] = (planned[rule] or 0) + task.want
		elseif rule.action == "reserve" then
			task.want = there - rule.keep
		else
			task.want = rule.keep - (carried[task.info.key] or 0)
		end
		if task.want <= 0 then table.remove(tasks, i) end
	end
	-- Fewer there than asked for: that is all, do not wait for somebody to bring more.
	for rule, n in pairs(planned) do
		if not (searching and searching(rule)) then rule.count = n end
	end
	return tasks
end

-- rules with "once" ----------------------------------------------------------
local PLACE = { bank = "bank", keep = "bank", take = "bank", guild = "guild", fetch = "guild", sell = "vendor", mail = "mail" }

local function isDone(rule)
	local function this(other) return other == rule end
	if rule.action == "take" or rule.action == "fetch" and rule.count then return rule.count <= 0 end
	if rule.action == "keep" or rule.action == "fetch" then
		if GetItemCount(rule.conditions[1][3]) < rule.keep then return false end
		return rule.action == "fetch" or #Visit.surplus(this) == 0
	end
	-- Not started: the player does not have the item yet, so the rule waits.
	if not rule.started then return false end
	local byStack = rule.action == "sell" or rule.action == "mail"
	return #(byStack and Visit.stacks or Visit.surplus)(this) == 0
end

-- Removes the rules that were to be carried out once at this place and are done.
-- What could not be moved, e.g. because the bank is full, stays for the next visit.
function Visit.settle(kind)
	local all = Rules.all()
	for i = #all, 1, -1 do -- backwards, so that the other places in the list stay right
		local rule = all[i].rule
		if rule.once and PLACE[rule.action] == kind and isDone(rule) then
			table.remove(all[i].list, all[i].index)
			ns.print("Done, rule removed: %s", Rules.text(rule))
		end
	end
end
