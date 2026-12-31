-- Plans where everything belongs. Pure calculation, touches no game state.
--
-- slots:   list of { id, bag, slot, family }, in the order they are to be filled
-- content: slot id -> { info, count }, nothing for empty slots
-- goal:    same form as content, after sorting
local _, ns = ...
local Layout = {}
ns.Layout = Layout

function Layout.same(a, b)
	if not a or not b then return not a and not b end
	return a.info.key == b.info.key and a.count == b.count
end
local same = Layout.same

local function fits(stack, family)
	return not stack or family == 0 or bit.band(stack.info.family, family) ~= 0
end

local function before(a, b)
	local x, y = a.info, b.info
	if x.quality ~= y.quality then return x.quality > y.quality end
	if x.type ~= y.type then return x.type < y.type end
	if x.subtype ~= y.subtype then return x.subtype < y.subtype end
	if x.level ~= y.level then return x.level > y.level end
	if x.name ~= y.name then return x.name < y.name end
	if x.id ~= y.id then return x.id < y.id end
	if a.count ~= b.count then return a.count > b.count end
	return x.key < y.key -- same item with different enchants or gems
end

-- All stacks as they are after merging, in sorting order.
local function mergedStacks(slots, content)
	local stacks, totals = {}, {}
	for _, slot in ipairs(slots) do
		local stack = content[slot.id]
		if stack then
			local key = stack.info.key
			if stack.info.stack == 1 then
				table.insert(stacks, { info = stack.info, count = stack.count })
			elseif totals[key] then
				totals[key].count = totals[key].count + stack.count
			else
				totals[key] = { info = stack.info, count = stack.count }
			end
		end
	end
	for _, total in pairs(totals) do
		local left = total.count
		while left > 0 do
			local count = math.min(left, total.info.stack)
			table.insert(stacks, { info = total.info, count = count })
			left = left - count
		end
	end
	table.sort(stacks, before)
	return stacks
end

-- Makes room for a stack in a special-purpose group, if necessary by moving
-- another one to a different group it fits as well. Without this a stack that
-- has a choice could take the only place of one that has none, and the normal
-- bags could overflow.
local function assign(stack, groups, tried)
	for _, group in ipairs(groups) do
		if not tried[group] and fits(stack, group.family) then
			tried[group] = true
			if #group.stacks < #group.slots then
				table.insert(group.stacks, stack)
				return true
			end
			for i, other in ipairs(group.stacks) do
				if assign(other, groups, tried) then
					group.stacks[i] = stack
					return true
				end
			end
		end
	end
	return false
end

-- The result depends only on which items there are, not on where they are.
-- That is why sorting sorted bags does nothing.
function Layout.goal(slots, content)
	local general, groups, byFamily = { family = 0, slots = {}, stacks = {} }, {}, {}
	for _, slot in ipairs(slots) do
		local group = general
		if slot.family ~= 0 then
			group = byFamily[slot.family]
			if not group then
				group = { family = slot.family, slots = {}, stacks = {} }
				byFamily[slot.family] = group
				table.insert(groups, group)
			end
		end
		table.insert(group.slots, slot)
	end
	for _, stack in ipairs(mergedStacks(slots, content)) do
		if not assign(stack, groups, {}) then table.insert(general.stacks, stack) end
	end
	table.insert(groups, general)
	local goal = {}
	for _, group in ipairs(groups) do
		table.sort(group.stacks, before)
		for i, stack in ipairs(group.stacks) do
			-- nil only if an item was looted while the bags were being read
			if group.slots[i] then goal[group.slots[i].id] = stack end
		end
	end
	return goal
end

-- merges --------------------------------------------------------------------
-- Pours the smallest partial stacks into the largest. Returns the merges that can
-- run now and whether any partial stacks are left, including those in busy slots.
local function planMerges(slots, content, busy)
	local partial, keys, moves, open = {}, {}, {}, false
	for _, slot in ipairs(slots) do
		local stack = content[slot.id]
		if stack and stack.count < stack.info.stack then
			local key = stack.info.key
			if not partial[key] then partial[key] = {}; table.insert(keys, key) end
			table.insert(partial[key], { slot = slot, stack = stack, order = #partial[key] })
		end
	end
	for _, key in ipairs(keys) do
		local list, free = partial[key], {}
		if #list > 1 then
			open = true
			for _, entry in ipairs(list) do if not busy[entry.slot.id] then table.insert(free, entry) end end
			table.sort(free, function(a, b)
				if a.stack.count ~= b.stack.count then return a.stack.count > b.stack.count end
				return a.order < b.order
			end)
			for i = 1, math.floor(#free / 2) do
				table.insert(moves, { from = free[#free + 1 - i].slot, to = free[i].slot })
			end
		end
	end
	return moves, open
end

-- swaps ---------------------------------------------------------------------
-- Every swap brings the item at "from" to its final slot "to".
local function planSwaps(slots, content, goal, busy)
	local sources, used, moves, open = {}, {}, {}, false
	for _, slot in ipairs(slots) do
		local stack = content[slot.id]
		if not same(stack, goal[slot.id]) then
			open = true
			if stack and not busy[slot.id] then
				local key = stack.info.key .. "x" .. stack.count
				sources[key] = sources[key] or {}
				table.insert(sources[key], slot)
			end
		end
	end
	-- First the swaps that put both items into place, then the others.
	for pass = 1, 2 do
		for _, slot in ipairs(slots) do
			local want, have = goal[slot.id], content[slot.id]
			if want and not used[slot.id] and not busy[slot.id] and not same(have, want) then
				for _, source in ipairs(sources[want.info.key .. "x" .. want.count] or {}) do
					if not used[source.id] and fits(have, source.family)
						and (pass == 2 or same(have, goal[source.id])) then
						used[slot.id], used[source.id] = true, true
						table.insert(moves, { from = source, to = slot })
						break
					end
				end
			end
		end
	end
	-- Items that have to change places between three or more kinds of special bags
	-- can block each other. Park one of them in an empty normal slot.
	if open and #moves == 0 and not next(busy) then
		local empty
		for _, slot in ipairs(slots) do
			if slot.family == 0 and not content[slot.id] then empty = slot break end
		end
		for _, slot in ipairs(slots) do
			if empty and content[slot.id] and slot.family ~= 0 and not same(content[slot.id], goal[slot.id]) then
				table.insert(moves, { from = slot, to = empty })
				break
			end
		end
	end
	return moves, open
end

-- Returns the moves that can run at the same time now, and whether anything is
-- left to do at all. Slots in busy are not touched. Without a goal stacks are only merged.
function Layout.moves(slots, content, goal, busy)
	local moves, open = planMerges(slots, content, busy)
	if open or not goal then return moves, open end
	return planSwaps(slots, content, goal, busy)
end

-- What the two slots of a move contain once the server has carried it out.
function Layout.result(move, content)
	local a, b = content[move.from.id], content[move.to.id]
	if b and a.info.key == b.info.key and b.count < b.info.stack then
		local n = math.min(a.count, b.info.stack - b.count)
		local rest = a.count - n
		return rest > 0 and { info = a.info, count = rest } or nil, { info = b.info, count = b.count + n }
	end
	return b, a
end
