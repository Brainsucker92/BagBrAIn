-- Moves items between the bags and the bank or guild bank. Bank.lua and Guild.lua
-- decide what to move, this file how. Nothing is ever dropped on a slot where it
-- does not fit completely: that could swap two items.
local _, ns = ...
local Transfer = {}
ns.Transfer = Transfer
local Slots, Quota = ns.Slots, ns.Quota

local ASK = 2      -- remind the server if there is no answer after this time
local TIMEOUT = 6  -- then give up

-- job, as passed to Transfer.start:
--   verb       "deposit" or "withdraw"
--   from, to   functions that return the lists of slots, see Slots.lua
--   kind       "bank" or "guild"
--   where      name of the bank for messages
--   tasks      list of { info, want, rule, allow }: want is a number or math.huge,
--              allow(info, slot) returns whether this stack may go
--   limit      how many moves at the same time, at most one per task
--   fill       true: fill existing stacks first; false: as few moves as possible
--   forbidden  optional, returns why nothing (more) can be moved
--   remind     optional, called if the server does not answer
--   moved      optional, called with info and number after each confirmed move
local job

function Transfer.busy() return job ~= nil end

ns.Turn.join({
	active = Transfer.busy, holds = Transfer.busy,
	stop = function() job.stop = true end, -- after the moves that are under way
	over = function() return "the items have been moved" end,
})

-- An empty slot shows no lock while an item is on its way to it.
local function inUse(slot)
	for _, task in ipairs(job.tasks) do
		local move = task.move
		for _, used in ipairs(move and { move.from, move.to } or {}) do
			if used.id == slot.id then return true end
		end
	end
	return false
end

-- planning -------------------------------------------------------------------
-- The stack to take next: one of exactly the wanted size, otherwise the largest.
-- Without one, returns nil and, if known, why.
local function findSource(task, slots)
	local best, bestCount, reason
	for _, slot in ipairs(slots) do
		local info, count, locked = Slots.read(slot)
		if info and info.key == task.info.key and not inUse(slot) then
			if task.allow and not task.allow(info, slot) then
				-- another rule applies to this stack, or it is protected
			elseif locked then
				reason = "it is locked"
			elseif not best or bestCount ~= task.want and (count == task.want or count > bestCount) then
				best, bestCount = slot, count
			end
		end
	end
	if best then return best, bestCount end
	return nil, reason
end

-- Where count items go, and how many of them fit. A withdrawal leaves one normal
-- bag slot free, because splitting a stack needs one.
local function findTarget(info, slots, count)
	local empty, partial, room
	local free = 0 -- normal slots
	for _, slot in ipairs(slots) do
		local other, otherCount, locked = Slots.read(slot)
		if inUse(slot) then
			-- something is on its way to or from here
		elseif other == nil then
			if slot.family == 0 then free = free + 1 end
			if not empty and Slots.fits(slot, info) then empty = slot end
		elseif other and other.key == info.key and not locked and otherCount < info.stack then
			local space = info.stack - otherCount
			if space >= count then return slot, count end
			if not room or space > room then partial, room = slot, space end
		end
	end
	if empty and empty.family == 0 and free < 2 and job.verb == "withdraw" then empty = nil end
	if empty and not (job.fill and partial) then return empty, count end
	return partial, room
end

-- carrying out ---------------------------------------------------------------
local function finish(reason)
	local done, total = job, 0
	job = nil
	for _, task in ipairs(done.tasks) do
		total = total + task.moved
		if task.moved > 0 then
			ns.print("%s %s x%d", done.verb == "deposit" and "Deposited" or "Withdrew", task.info.link, task.moved)
		end
	end
	for _, task in ipairs(done.tasks) do
		if task.reason and #done.tasks > 1 then
			ns.print("%s: %s", task.info.link, task.reason)
		else
			reason = reason or task.reason
		end
	end
	if reason then ns.print("%s: %s", total > 0 and "Stopped" or "Nothing moved", reason) end
end

local function close(task, reason) task.done, task.reason = true, reason end

-- Starts the next move of a task or closes it. Returns whether a move was started.
local function nextMove(task, pending)
	if task.want <= 0 then return close(task) end
	local deposit = job.verb == "deposit"
	local from, count = findSource(task, job.from())
	if not from then
		return close(task, count)
	end
	local info = Slots.read(from)
	local to, n = findTarget(info, job.to(), math.min(count, task.want))
	if not to then
		if pending > 0 then return end -- a slot can still become free or filled
		return close(task, deposit and job.where .. " is full" or "your bags are full (one slot is kept free)")
	end

	local _, toCount = Slots.read(to)
	if not Slots.move(from, to, n < count and n or nil) then return close(task, "the item cannot be moved") end
	task.move = { from = from, to = to, n = n, fromCount = count, toCount = toCount or 0, time = GetTime() }
	return true
end

-- In bags and bank only we change something, so there the result has to be exact.
-- In the guild bank somebody else can be faster; any change is enough.
local function answered(task, slot, before, after)
	local info, count, locked = Slots.read(slot)
	if info == false or locked then return false end
	count = info and info.key == task.info.key and count or 0
	if slot.bag then return count == after end
	return count ~= before
end

-- The stack lies there as before: the server has refused, so nothing was moved.
local function refused(task, move)
	local info, count, locked = Slots.read(move.from)
	return info and info.key == task.info.key and count == move.fromCount and not locked
end

local function check(task)
	local move = task.move
	if answered(task, move.from, move.fromCount, move.fromCount - move.n)
		and answered(task, move.to, move.toCount, move.toCount + move.n) then
		task.moved, task.want, task.move = task.moved + move.n, task.want - move.n, nil
		Quota.moved(task.rule, move.n)
		if job.moved then job.moved(task.info, move.n) end
		return
	end
	local waited = GetTime() - move.time
	if waited > TIMEOUT then
		if not refused(task, move) then Quota.unseen(task.rule, move.n) end
		task.move = nil
		close(task, "the server did not confirm the last move")
	elseif waited > ASK and not move.reminded then
		move.reminded = true
		if job.remind then job.remind() end
	end
end

local function step()
	local pending, open = 0, 0
	for _, task in ipairs(job.tasks) do
		if task.move then check(task) end
		if task.move then pending = pending + 1 end
	end
	local reason = job.stop and "as you asked" or job.forbidden and job.forbidden()
		or Slots.cursorBusy() and "there is something on the cursor"
	for _, task in ipairs(job.tasks) do
		if not reason and not task.done and not task.move and pending < job.limit and nextMove(task, pending) then
			pending = pending + 1
		end
		if not task.done and task.want > 0 then open = open + 1 end
	end
	if pending == 0 and (reason or open == 0) then finish(open > 0 and reason or nil) end
end

CreateFrame("Frame"):SetScript("OnUpdate", function() if job then step() end end)

-- For when the window was closed. A move that is under way can no longer be checked,
-- but the server normally still carries it out.
function Transfer.cancel(kind, reason)
	if not job or job.kind ~= kind then return end
	for _, task in ipairs(job.tasks) do
		if task.move then Quota.unseen(task.rule, task.move.n) end
	end
	finish(reason)
end

function Transfer.start(newJob)
	job = newJob
	for _, task in ipairs(job.tasks) do task.moved = 0 end
	step()
end
