-- Sorting: carries out the plan of Layout.lua, as the server answers. It is the same for the
-- bags, the bank and a tab of the guild bank. Stacking is the same without the swaps. What
-- is different is in a place, see Sort.join: the one for bags and bank is at the end of this
-- file, the other in GuildSort.lua.
local _, ns = ...
local Sort = {}
ns.Sort = Sort
local Slots, Layout, Turn = ns.Slots, ns.Layout, ns.Turn
local same = Layout.same

local STUCK = 10 -- give up after this time without any progress

-- For messages, see Sort.words.
local SORTING = { doing = "Sorting", done = "sorted" }
local STACKING = { doing = "Stacking", done = "stacked" }

-- How to call what this job does. job.stacking: only merge stacks, leave the rest in place.
-- job.quiet: the player has not asked for it just now, so say only what goes wrong
function Sort.words(job) return job.stacking and STACKING or SORTING end
local words = Sort.words

-- Returns { start, active } for a place. start(job) begins to sort or stack what the job describes;
-- the functions of the place get the same job.
-- place:
--   slots(job)   the slots to sort
--   name(job)    of them, for messages
--   over(job)    what others wait for, see Turn.join
--   at(job)      where the player has to stay, see Visit.at, or nil
--   limit        how many moves at the same time
--   tick         look again after this time
--   events       true: also as soon as something in the bags has changed
--   unknown      give up after this time if the client does not know an item
--   overdue(move, now)  whether a move without a visible result is over
--   strict       true: stop if a move is refused, otherwise sort the others first
--   splits       true: the game does not merge a stack that fits only in part, so split it
-- and optional:
--   ready(job, mine)    whether the slots can be read: nil for not yet, false and why if they
--                       never will. mine: whether it has its turn, see Turn.mine
--   sent(job, move), waiting(job, move, now)  after sending a move, and as long as it is open
--   answered(job, move) after a move: why sorting has to stop, or nil
--   left(kind)          the player has left a place, also if nothing is sorted
function Sort.join(place)
	-- job.pending: moves the server has not answered yet, each with the contents of both
	-- slots before (a, b) and after (afterA, afterB) the move.
	local job, dirty, since = nil, false, 0
	local turn
	local frame = CreateFrame("Frame")
	frame:Hide()

	local function finish(text, ...)
		job = nil
		frame:Hide()
		if text then ns.print(text, ...) end
	end
	local function stop(reason) finish("%s stopped: %s.", words(job).doing, reason) end

	-- Removes answered moves from the list. For the others, content is changed to what it
	-- will be: the two slots of a move need not be updated at the same time, and planning
	-- with one half of a swap would see an item twice or not at all. Returns the slots that
	-- must not be touched, or nil and why sorting has to stop.
	local function settle(content, locked)
		local now, pending, busy = GetTime(), {}, {}
		for id in pairs(locked) do busy[id] = true end
		for _, move in ipairs(job.pending) do
			local from, to = move.from.id, move.to.id
			local a, b = content[from], content[to]
			local free = not locked[from] and not locked[to]
			move.unlocked = free and (move.unlocked or now) or nil
			if free and same(a, move.afterA) and same(b, move.afterB) then
				job.progress, job.count = now, job.count + 1
				local problem = place.answered and place.answered(job, move)
				if problem then return nil, problem end
			elseif not place.overdue(move, now) then
				if place.waiting then place.waiting(job, move, now) end
				table.insert(pending, move)
				busy[from], busy[to] = true, true
			elseif same(a, move.a) and same(b, move.b) then
				job.refused = move.a.info.link
				if place.strict then return nil, job.refused .. " cannot be moved" end
			else -- something else happened to these slots, e.g. loot
				job.progress = now
			end
		end
		for _, move in ipairs(pending) do
			content[move.from.id], content[move.to.id] = move.afterA, move.afterB
		end
		job.pending = pending
		return busy
	end

	local function execute(move, content)
		local a, b = content[move.from.id], content[move.to.id]
		local room = place.splits and b and a.info.key == b.info.key and b.count < b.info.stack and b.info.stack - b.count
		if not Slots.move(move.from, move.to, room and a.count > room and room or nil) then return end
		move.a, move.b, move.at = a, b, GetTime()
		move.afterA, move.afterB = Layout.result(move, content)
		if place.sent then place.sent(job, move) end
		table.insert(job.pending, move)
	end

	local function step()
		local now, mine = GetTime(), Turn.mine(turn)
		local ready, problem = true, nil
		if place.ready then ready, problem = place.ready(job, mine) end
		if ready == false then return stop(problem) end
		-- Rules are moving something: look again when they are done.
		if not ready or #job.pending == 0 and not mine then
			job.progress = now
			return
		end
		local slots = place.slots(job)
		local content, locked = Slots.content(slots)
		if not content then
			if now - job.progress > place.unknown then stop(("the game has no data for %s yet"):format(locked)) end
			return
		end
		local busy, reason = settle(content, locked)
		if not busy then return stop(reason) end
		if #job.pending == 0 and not mine then return end
		local goal = not job.stacking and Layout.goal(slots, content) or nil
		local moves, open = Layout.moves(slots, content, goal, busy)

		if not open and #job.pending == 0 then
			if job.quiet then return finish() end
			if job.count == 0 then return finish("%s already %s, nothing left to do.", place.name(job), words(job).done) end
			return finish("%s %s (%d moves).", place.name(job), words(job).done, job.count)
		end

		-- Waiting for the player is not being stuck.
		local combat = ns.inCombat or InCombatLockdown()
		if combat or Slots.cursorBusy() then
			if combat and not job.paused then
				job.paused = true
				if not job.quiet then ns.print("%s pauses until the fight is over.", words(job).doing) end
			end
			if #job.pending == 0 then job.progress = now end
			return
		end
		job.paused = nil

		if now - job.progress > STUCK then
			local move = job.pending[1]
			local blocked = Layout.moves(slots, content, goal, {})[1]
			local link = move and move.a.info.link or job.refused or blocked and content[blocked.from.id].info.link
			return stop((link or "an item") .. " cannot be moved")
		end
		if not mine then return end -- only the moves under way are finished
		for _, move in ipairs(moves) do
			if #job.pending >= place.limit then break end
			execute(move, content)
		end
	end

	frame:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if dirty or since >= place.tick then
			since = 0
			step()
			dirty = false -- also drops the events our own moves have just caused
		end
	end)
	for _, event in ipairs(place.events and { "ITEM_LOCK_CHANGED", "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYER_REGEN_ENABLED" } or {}) do
		ns.on(event, function() dirty = true end)
	end

	local run = {}
	function run.active() return job ~= nil end
	function run.start(newJob)
		if job and job.quiet and newJob and job.bank == newJob.bank then -- it only becomes what the player wants
			job.stacking, job.quiet, job.paused = newJob.stacking, newJob.quiet, nil
			return
		end
		if job then return ns.print("Still %s.", words(job).doing:lower()) end
		job = newJob
		job.pending, job.progress, job.count = {}, GetTime(), 0
		dirty, since = false, 0
		frame:Show()
		step()
	end

	turn = Turn.join({
		sorting = true, active = run.active,
		doing = function() return words(job).doing end,
		holds = function() return job ~= nil and #job.pending > 0 end,
		stop = function() finish("%s stopped.", words(job).doing) end,
		left = function(kind, reason)
			if place.left then place.left(kind) end
			if job and place.at(job) == kind then stop(reason) end
		end,
		over = function() return place.over(job) end,
	})
	return run
end

-- the bags and the bank ------------------------------------------------------
local GRACE = 0.5 -- an unlocked slot may be updated a little later

local bags = Sort.join({
	slots = function(job) return Slots.bags(job.bank and ns.BANK or ns.BAGS) end,
	name = function(job) return job.bank and "Bank" or "Bags" end,
	over = function(job) return (job.bank and "the bank is " or "the bags are ") .. words(job).done end,
	at = function(job) return job.bank and "bank" or nil end,
	-- Every move causes about six events, and every addon that watches the bags works on
	-- each of them. The answers to many moves arrive in the same frame, so a high limit can
	-- freeze the game.
	limit = 4,
	tick = 0.5, events = true, -- the time is only for when an event is missing
	unknown = STUCK,
	overdue = function(move, now) return move.unlocked ~= nil and now - move.unlocked >= GRACE end,
})

-- Sorts the bank or the open guild bank tab while one of them is open, otherwise the bags.
-- stacking: only merge the stacks there
function Sort.start(stacking)
	if ns.Visit.at("guild") then return ns.GuildSort.ask(stacking) end
	bags.start({ bank = ns.Visit.at("bank"), stacking = stacking })
end

-- Merges the stacks in the bags, wherever the player is. For AutoStack.lua.
function Sort.stackQuietly() bags.start({ bank = false, stacking = true, quiet = true }) end

Sort.active = bags.active
