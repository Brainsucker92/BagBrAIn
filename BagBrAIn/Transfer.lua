-- Moves items between the bags and the bank or guild bank. Bank.lua and Guild.lua
-- decide what to move, this file how. Nothing is ever dropped on a slot where it
-- does not fit completely: that could swap two items.
local _, ns = ...
local Transfer = {}
ns.Transfer = Transfer
local Slots, Quota, Moves = ns.Slots, ns.Quota, ns.Moves

local ASK = 2      -- remind the server if there is no answer after this time
local TIMEOUT = 6  -- then give up

-- job, as passed to Transfer.start:
--   verb       "deposit" or "withdraw"
--   from, to   functions that return the lists of slots, see Slots.lua
--   kind       "bank" or "guild"
--   where      name of the bank for messages
--   tasks      from Quota.surplus or Quota.missing
--   limit      how many moves at the same time, at most one per task
--   fill       true: fill existing stacks first; false: as few moves as possible
--   forbidden  optional, returns why nothing (more) can be moved
--   remind     optional, called if the server does not answer
local job

function Transfer.busy() return job ~= nil end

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
local function findSource(task, want, slots)
	local best, bestCount, reason
	for _, slot in ipairs(slots) do
		local info, count, locked = Slots.read(slot)
		if info and info.key == task.info.key and not inUse(slot) then
			local refusal, known = Quota.refusal(task, info, slot)
			if refusal then
				if not known then reason = refusal end
			elseif locked then
				reason = "it is locked"
			elseif not best or bestCount ~= want and (count == want or count > bestCount) then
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

-- Starts the next move of a task, which still has to move want items, or closes it. Returns
-- whether a move was started.
local function nextMove(task, want, pending)
	if want <= 0 then return close(task) end
	local deposit = job.verb == "deposit"
	local from, count = findSource(task, want, job.from())
	if not from then
		return close(task, count)
	end
	local info = Slots.read(from)
	local to, n = findTarget(info, job.to(), math.min(count, want))
	if not to then
		if pending > 0 then return end -- a slot can still become free or filled
		return close(task, deposit and job.where .. " is full" or "your bags are full (one slot is kept free)")
	end

	local move = Moves.start({ entry = task, info = info, n = n, place = job.kind, out = deposit, from = from, to = to })
	if not Slots.move(from, to, n < count and n or nil) then return close(task, "the item cannot be moved") end
	task.move = move
	return true
end

local function check(task)
	local move = task.move
	local outcome = Moves.check(move, TIMEOUT)
	if outcome == "confirmed" then
		task.moved, task.move = task.moved + move.n, nil
	elseif outcome then
		task.move = nil
		close(task, "the server did not confirm the last move")
	elseif GetTime() - move.time > ASK and not move.reminded then
		move.reminded = true
		if job.remind then job.remind() end
	end
end

local function step()
	local pending, idle = 0, false
	for _, task in ipairs(job.tasks) do
		if task.move then check(task) end
		if task.move then pending = pending + 1 elseif not task.done then idle = true end
	end
	if pending == job.limit or pending > 0 and not idle then return end
	local reason = job.stop and "as you asked" or job.forbidden and job.forbidden()
		or Slots.cursorBusy() and "there is something on the cursor"
	local open = {}
	for _, task in ipairs(job.tasks) do if not task.done then table.insert(open, task) end end
	local still, waiting = Quota.still(open), false
	for _, task in ipairs(open) do
		if not reason and not task.move and pending < job.limit and nextMove(task, still[task], pending) then
			pending = pending + 1
		end
		if not task.done and still[task] > 0 then waiting = true end
	end
	if pending == 0 and (reason or not waiting) then finish(waiting and reason or nil) end
end

CreateFrame("Frame"):SetScript("OnUpdate", function() if job then step() end end)

-- A move that is under way can no longer be checked when the window is closed, but the
-- server normally still carries it out.
local function left(kind, reason)
	if not job or job.kind ~= kind then return end
	for _, task in ipairs(job.tasks) do
		if task.move then Moves.conclude(task.move, "unseen") end
	end
	finish(reason)
end

ns.Turn.join({
	active = Transfer.busy, holds = Transfer.busy, left = left,
	stop = function() job.stop = true end, -- after the moves that are under way
	over = function() return "the items have been moved" end,
})

function Transfer.start(newJob)
	job = newJob
	for _, task in ipairs(job.tasks) do task.moved = 0 end
	step()
end
