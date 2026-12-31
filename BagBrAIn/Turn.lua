-- Decides which job may move items now, see "Job" and "Turn" in GLOSSARY.md.
--
-- Rule jobs go before sorting: sorting plans anew before every move, so it can stop
-- anywhere, and afterwards it also sorts what the rules have brought.
--
-- A job asks before it starts something. What it has started it finishes without
-- asking again. So two jobs never wait for each other.
local _, ns = ...
local Turn = {}
ns.Turn = Turn

local NOTICE = 1 -- say what sorting waits for after this time; most visits are over sooner

local jobs = {}

-- job:
--   sorting  true for sorting and stacking, nil for a rule job
--   doing    only for sorting: returns "Sorting" or "Stacking"
--   active   returns whether it has something left to do, even if it is waiting
--   holds    returns whether it has its turn, so that all others have to wait. Without
--            it the job only leads others, which hold the turn themselves.
--   stop     ends it, returns false if there was nothing to stop; nil if it cannot be stopped
--   left     optional, called with the kind of place the player has left, see Visit.lua, and
--            the reason as text. A job there ends, and its moves get their outcome.
--   over     returns what the others wait for, to complete "wait until ..."
function Turn.join(job)
	table.insert(jobs, job)
	return job
end

-- The job that this one has to wait for, or nil. Without a job: any that is going on.
-- First the one that has its turn, because it is what the wait is really about.
local function blocker(job)
	for _, other in ipairs(jobs) do
		if other ~= job and other.holds and other.holds() then return other end
	end
	if job and not job.sorting then return end
	for _, other in ipairs(jobs) do
		if other.active() and not (job and other.sorting) then return other end
	end
end

-- Says once in every longer wait what sorting is waiting for.
local function notice(job, other)
	local now = GetTime()
	if not job.asked or now - job.asked > NOTICE then job.since, job.told = now, nil end -- a new wait
	job.asked = now
	if not job.told and now - job.since >= NOTICE then
		job.told = true
		ns.print("%s waits until %s.", job.doing(), other.over())
	end
end

-- Whether this job may start to move something.
function Turn.mine(job)
	local other = blocker(job)
	if not other then job.asked = nil
	elseif job.sorting then notice(job, other) end
	return not other
end

-- Returns what to wait for until nothing is going on any more, or nil.
function Turn.busy()
	local job = blocker()
	return job and job.over()
end

-- Only for Visit.lua: the player has left this place.
function Turn.leave(kind, reason)
	for _, job in ipairs(jobs) do if job.left then job.left(kind, reason) end end
end

-- Stops everything that can be stopped. Returns false if there was nothing.
function Turn.stop()
	local stopped = false
	for _, job in ipairs(jobs) do
		if job.stop and job.active() and job.stop() ~= false then stopped = true end
	end
	return stopped
end
