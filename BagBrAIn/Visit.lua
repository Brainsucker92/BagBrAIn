-- Carries out the rules when the player visits a bank, guild bank, vendor or
-- mailbox. Each place registers phases, which run one after the other.
local _, ns = ...
local Visit = {}
ns.Visit = Visit
local Rules, Quota, Turn = ns.Rules, ns.Quota, ns.Turn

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
	if ns.Slots.cursorBusy() then return end
	local phase = queue.phases[1]
	if not phase then queue = nil return end
	local current = queue
	if not phase() then table.remove(current.phases, 1) end
end)

-- rules with "once" ----------------------------------------------------------
local PLACE = { bank = "bank", keep = "bank", take = "bank", guild = "guild", fetch = "guild", sell = "vendor", mail = "mail" }

-- Removes the rules that were to be carried out once at this place and are done.
-- What could not be moved, e.g. because the bank is full, stays for the next visit.
function Visit.settle(kind)
	local all = Rules.all()
	for i = #all, 1, -1 do -- backwards, so that the other places in the list stay right
		local rule = all[i].rule
		if rule.once and PLACE[rule.action] == kind and Quota.done(rule) then
			table.remove(all[i].list, all[i].index)
			ns.print(rule.unseen and "Rule removed, although the server has not confirmed everything: %s" or "Done, rule removed: %s", Rules.text(rule))
		end
	end
end
