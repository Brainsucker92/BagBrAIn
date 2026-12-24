-- Moves items between the bags and the bank or guild bank. Bank.lua and Guild.lua
-- decide what to move, this file how. Nothing is ever dropped on a slot where it
-- does not fit completely: that could swap two items.
local _, ns = ...
local Transfer = {}
ns.Transfer = Transfer
local Items = ns.Items

local ASK = 2      -- remind the server if there is no answer after this time
local TIMEOUT = 6  -- then give up

-- A place is { bag, slot, family } or { tab, slot, family }, tab for the guild bank.
--
-- job, as passed to Transfer.start:
--   verb       "deposit" or "withdraw"
--   from, to   functions that return the lists of places
--   kind       "bank" or "guild"
--   where      name of the bank for messages
--   tasks      list of { info, want, rule, allow }: want is a number or math.huge,
--              allow(info, place) returns whether this stack may go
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

-- places ---------------------------------------------------------------------
-- All slots of these bags, special-purpose bags first.
function Transfer.bagPlaces(bags)
	local places, normal = {}, {}
	for _, bag in ipairs(bags) do
		local _, family = GetContainerNumFreeSlots(bag)
		family = family or 0
		for slot = 1, GetContainerNumSlots(bag) or 0 do
			table.insert(family ~= 0 and places or normal, { bag = bag, slot = slot, family = family })
		end
	end
	for _, place in ipairs(normal) do table.insert(places, place) end
	return places
end

local function read(place)
	if place.bag then return Items.read(place.bag, place.slot) end
	local link = GetGuildBankItemLink(place.tab, place.slot)
	if not link then return end
	local _, count, locked = GetGuildBankItemInfo(place.tab, place.slot)
	return Items.info(link) or false, count, locked and true or false, link
end

local function isLocked(place)
	if place.bag then return (select(3, GetContainerItemInfo(place.bag, place.slot))) end
	return (select(3, GetGuildBankItemInfo(place.tab, place.slot)))
end

local function pickup(place, count)
	if place.bag then
		if count then SplitContainerItem(place.bag, place.slot, count) else PickupContainerItem(place.bag, place.slot) end
	else
		if count then SplitGuildBankItem(place.tab, place.slot, count) else PickupGuildBankItem(place.tab, place.slot) end
	end
end

-- An empty slot shows no lock while an item is on its way to it.
local function inUse(place)
	for _, task in ipairs(job.tasks) do
		local move = task.move
		for _, used in ipairs(move and { move.from, move.to } or {}) do
			if used.bag == place.bag and used.tab == place.tab and used.slot == place.slot then return true end
		end
	end
	return false
end

-- planning -------------------------------------------------------------------
-- The stack to take next: one of exactly the wanted size, otherwise the largest.
-- Without one, returns nil and, if known, why.
local function findSource(task, places)
	local best, bestCount, reason
	for _, place in ipairs(places) do
		local info, count, locked = read(place)
		if info and info.key == task.info.key and not inUse(place) then
			if task.allow and not task.allow(info, place) then
				-- another rule applies to this stack, or it is protected
			elseif locked then
				reason = "it is locked"
			elseif not best or bestCount ~= task.want and (count == task.want or count > bestCount) then
				best, bestCount = place, count
			end
		end
	end
	if best then return best, bestCount end
	return nil, reason
end

-- Where count items go, and how many of them fit. A withdrawal leaves one normal
-- bag slot free, because splitting a stack needs one.
local function findTarget(info, places, count)
	local empty, partial, room
	local free = 0 -- normal slots
	for _, place in ipairs(places) do
		local other, otherCount, locked = read(place)
		if inUse(place) then
			-- something is on its way to or from here
		elseif other == nil then
			if place.family == 0 then free = free + 1 end
			if not empty and (place.family == 0 or bit.band(info.family, place.family) ~= 0) then empty = place end
		elseif other and other.key == info.key and not locked and otherCount < info.stack then
			local space = info.stack - otherCount
			if space >= count then return place, count end
			if not room or space > room then partial, room = place, space end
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
	local info = read(from)
	local to, n = findTarget(info, job.to(), math.min(count, task.want))
	if not to then
		if pending > 0 then return end -- a slot can still become free or filled
		return close(task, deposit and job.where .. " is full" or "your bags are full (one slot is kept free)")
	end

	local _, toCount = read(to)
	ns.acting = true
	-- Not CursorHasItem: it is nil for what comes from the guild bank.
	pickup(from, n < count and n or nil)
	local started = GetCursorInfo() ~= nil
	if started then
		pickup(to)
		started = GetCursorInfo() == nil
	end
	if not started then ClearCursor() end
	ns.acting = false
	if not started then return close(task, "the item cannot be moved") end
	task.move = { from = from, to = to, n = n, fromCount = count, toCount = toCount or 0, time = GetTime() }
	return true
end

-- In bags and bank only we change something, so there the result has to be exact.
-- In the guild bank somebody else can be faster; any change is enough.
local function answered(task, place, before, after)
	local info, count = read(place)
	if info == false or isLocked(place) then return false end
	count = info and info.key == task.info.key and count or 0
	if place.bag then return count == after end
	return count ~= before
end

local function check(task)
	local move = task.move
	if answered(task, move.from, move.fromCount, move.fromCount - move.n)
		and answered(task, move.to, move.toCount, move.toCount + move.n) then
		task.moved, task.want, task.move = task.moved + move.n, task.want - move.n, nil
		task.rule.started = true
		if task.rule.count then task.rule.count = task.rule.count - move.n end
		if job.moved then job.moved(task.info, move.n) end
		return
	end
	local waited = GetTime() - move.time
	if waited > TIMEOUT then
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
		or (CursorHasItem() or GetCursorInfo() or SpellIsTargeting()) and "there is something on the cursor"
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
-- but the server normally still carries it out. With a limited number it counts as
-- done: better deposit too few than too many.
function Transfer.cancel(kind, reason)
	if not job or job.kind ~= kind then return end
	for _, task in ipairs(job.tasks) do
		local rule = task.rule
		if task.move and rule.count then rule.started, rule.count = true, rule.count - task.move.n end
	end
	finish(reason)
end

function Transfer.start(newJob)
	job = newJob
	for _, task in ipairs(job.tasks) do task.moved = 0 end
	step()
end
