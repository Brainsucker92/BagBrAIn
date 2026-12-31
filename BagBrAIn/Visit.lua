-- Knows when the player visits a bank, guild bank, vendor or mailbox, and carries out the
-- rules there. Each place registers phases, which run one after the other.
local _, ns = ...
local Visit = {}
ns.Visit = Visit
local Rules, Conditions, Quota, Turn, Contents, History = ns.Rules, ns.Conditions, ns.Quota, ns.Turn, ns.Contents, ns.History

local DELAY = 0.5 -- the window and its contents need a moment

local EVENTS = {
	bank = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "the bank was closed" },
	guild = { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "the guild bank was closed" },
	vendor = { "MERCHANT_SHOW", "MERCHANT_CLOSED", "the vendor window was closed" },
	mail = { "MAIL_SHOW", "MAIL_CLOSED", "the mailbox was closed" },
}

local places = {} -- kind -> { phases, opened }
local open = {}   -- kind -> true
local queue       -- { kind, phases, at, begun, again }: the round that is going on or about to begin

-- phases() returns a list of functions for one round through the rules. A phase that returns true
-- is not finished and is called again in the next frame. Rules can come at any moment; then there
-- is another round after this one, so a place does not have to care whether it has missed them.
-- Only the player ends a round before its last phase, by leaving or stopping it. opened() is
-- optional.
function Visit.register(kind, phases, opened) places[kind] = { phases = phases, opened = opened } end

-- Whether the player is at the "bank", "guild" bank, "vendor" or "mail" box, or at any of
-- them without kind.
function Visit.at(kind)
	if kind then return open[kind] == true end
	return next(open) ~= nil
end

local function begin(kind)
	local phases = places[kind].phases()
	table.insert(phases, function() Visit.settle(kind) end)
	queue = { kind = kind, phases = phases, at = GetTime() + DELAY }
end

-- opening and closing ----------------------------------------------------------
-- Everybody who has to know is told here, in this order. So nothing depends on which file
-- was loaded first.
local function enter(kind)
	open[kind] = true
	Contents.opened(kind)
	History.opened(kind)
	if places[kind].opened then places[kind].opened() end
	begin(kind)
end

local function leave(kind, reason)
	if not open[kind] then return end -- the event can come twice
	open[kind] = nil
	if queue and queue.kind == kind then queue = nil end
	Turn.leave(kind, reason) -- every move under way gets its outcome,
	History.closed(kind)     -- so now it is certain what was not done by hand,
	Visit.settle(kind)       -- and which rules are done
end

for kind, event in pairs(EVENTS) do
	ns.on(event[1], function() enter(kind) end)
	ns.on(event[2], function() leave(kind, event[3]) end)
end

-- After a rule was changed: carries it out now if the player is already there.
function Visit.again(kind)
	if not open[kind] then return end
	if queue and queue.kind == kind and queue.begun then queue.again = true else begin(kind) end
end

function Visit.stop() queue = nil end
function Visit.active() return queue ~= nil end

local turn = Turn.join({
	active = Visit.active, stop = Visit.stop,
	over = function() return "the rules have been carried out" end,
})

local holding = false -- whether the numbers carried are held, see Conditions.hold
CreateFrame("Frame"):SetScript("OnUpdate", function()
	-- Mails go only after the player has agreed, when the round itself is long over.
	if holding and not queue and not Turn.busy() then
		holding = false
		Conditions.hold(false)
	end
	if not queue or GetTime() < queue.at then return end
	if not Turn.mine(turn) then return end
	if ns.Slots.cursorBusy() then return end
	local current = queue
	local phase = current.phases[1]
	if not phase then
		queue = nil
		if current.again then begin(current.kind) end
		return
	end
	if not current.begun then
		current.begun, holding = true, true
		Conditions.hold(true)
	end
	if not phase() then table.remove(current.phases, 1) end
end)

-- rules with "once" ----------------------------------------------------------
-- Removes the rules that were to be carried out once at this place and are done.
-- What could not be moved, e.g. because the bank is full, stays for the next visit.
function Visit.settle(kind)
	local all = Rules.all()
	for i = #all, 1, -1 do -- the last one first: the rules before it still hide items from it
		local rule = all[i].rule
		local done, others
		if rule.once and ns.Actions.of(rule).place == kind then done, others = Quota.settle(rule) end
		if done then
			Rules.remove(rule)
			ns.print(rule.unseen and "Rule removed, although the server has not confirmed everything: %s" or "Done, rule removed: %s", Rules.text(rule))
		elseif others then
			local realm = "-" .. GetRealmName()
			for k, key in ipairs(others) do if key:sub(-#realm) == realm then others[k] = key:sub(1, -#realm - 1) end end
			ns.print("Done here. The rule stays until %s %s finished as well: %s", table.concat(others, ", "), #others == 1 and "has" or "have", Rules.text(rule))
		end
	end
end
