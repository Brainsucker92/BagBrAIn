-- The stacks that a vendor or a mail takes, from the plan until they go. A vendor and a mail
-- take only whole stacks, so what is to go in part is split before. That takes a moment, and the
-- question to the player even longer. So everything is looked at again before it goes, and said
-- here if something has to stay.
local _, ns = ...
local Stacks = {}
ns.Stacks = Stacks
local Items, Actions, Quota, Moves, Split = ns.Items, ns.Actions, ns.Quota, ns.Moves, ns.Split

local TIMEOUT = 10 -- how long to wait for a split
local DONE = { vendor = "sold", mail = "mailed" }

local function say(stack, reason, n)
	ns.print("Not %s, %s: %s x%d", DONE[stack.place], reason, stack.info.link, n or stack.n)
end

-- What the rules want to give away at this place now, as a list of stacks: info, rule and n, how
-- many are to go. Everything else in them is known only here until Stacks.ready.
function Stacks.plan(place)
	local stacks = Quota.stacks(function(rule) return Actions.gives(rule, place) end)
	for _, stack in ipairs(stacks) do stack.place = place end
	return stacks
end

-- Whether the split has arrived in the new slot. Returns nil while that is open.
local function arrived(stack)
	local info, count, locked = Items.read(stack.target.bag, stack.target.slot)
	if info and info.key == stack.info.key and count == stack.n and not locked then
		if stack.from then
			stack.from.count, stack.from.changed = stack.from.count - stack.n, GetTime()
			stack.from = nil -- it has its own stack now
		end
		stack.bag, stack.slot, stack.count, stack.target = stack.target.bag, stack.target.slot, stack.n, nil
		return true
	end
	if GetTime() >= stack.deadline then return false end
end

-- Whether the slot still has to change because of the last split of a stack for several.
local function settling(stack)
	return stack.from and stack.from.changed and GetTime() < stack.from.changed + TIMEOUT
end

-- Whether the stack still is what it was when it was planned, and may go. Returns nil, or why not and
-- whether the stack itself has changed. attached: it is on a mail already, so it is locked.
local function problem(stack, attached)
	local info, count, locked = Items.read(stack.bag, stack.slot)
	if not info or info.key ~= stack.info.key or count ~= stack.count or locked and not attached then
		return "it has been moved or changed", true
	end
	return (Quota.refusal(stack, info, stack)), false
end

-- Leaves out what has to stay by now, because of the number to keep.
local function reduce(stacks)
	local still = Quota.still(stacks)
	local first, stay = {}, {} -- by kind of item: the stack to name it, and how many stay
	for i = #stacks, 1, -1 do
		local stack = stacks[i]
		local n, key = still[stack], stack.info.key
		if n < stack.n then
			first[key], stay[key] = stack, (stay[key] or 0) + stack.n - n
			stack.n = n
			if n == 0 then table.remove(stacks, i) end
		end
	end
	for key, stack in pairs(first) do say(stack, ("you keep %d of them"):format(stack.rule.keep), stay[key]) end
end

-- Call this again and again until it returns true. Then everything that is left in the list
-- may go right now, and each is a whole stack: bag, slot, count. What must not go has been taken
-- off the list.
function Stacks.ready(stacks)
	for i, stack in ipairs(stacks) do
		if stack.target then
			local there = arrived(stack)
			if there == nil then return false end
			if not there then
				say(stack, "the stack could not be split")
				table.remove(stacks, i)
				return false
			end
		end
	end
	for i = #stacks, 1, -1 do
		local stack = stacks[i]
		if stack.from then stack.count = stack.from.count end
		local reason, changed = problem(stack)
		if reason then
			if changed and settling(stack) then return false end
			say(stack, reason)
			table.remove(stacks, i)
		end
	end
	reduce(stacks)
	for i, stack in ipairs(stacks) do
		if stack.n < stack.count then
			stack.target, stack.deadline = Split.off(stack.info, stack.bag, stack.slot, stack.n, ns.BAGS), GetTime() + TIMEOUT
			if not stack.target then
				say(stack, "there is no free slot for splitting the stack")
				table.remove(stacks, i)
			end
			return false
		end
		stack.from = nil -- what is left of a stack for several
	end
	return true
end

-- Whether all of them may still go, after Stacks.ready. They can be attached to a mail already.
function Stacks.valid(stacks)
	local still = Quota.still(stacks)
	for _, stack in ipairs(stacks) do if problem(stack, true) or still[stack] < stack.n then return false end end
	return true
end

-- Call this right before the stack goes. Returns the move, see Moves.lua.
function Stacks.start(stack)
	return Moves.start({ entry = stack, info = stack.info, n = stack.count, place = stack.place, out = true,
		from = { bag = stack.bag, slot = stack.slot } })
end
