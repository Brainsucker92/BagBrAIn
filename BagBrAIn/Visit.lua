-- Carries out the rules when the player visits a bank, guild bank, vendor or
-- mailbox. Each place registers phases, which run one after the other.
local _, ns = ...
local Visit = {}
ns.Visit = Visit
local Items, Rules = ns.Items, ns.Rules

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

-- Returns false if there was nothing to stop.
function Visit.stop()
	local had = queue ~= nil
	queue = nil
	return had
end

function Visit.active() return queue ~= nil end

CreateFrame("Frame"):SetScript("OnUpdate", function()
	if not queue or GetTime() < queue.at then return end
	if ns.Sort.active() or ns.Transfer.busy() or ns.Vendor.busy() or ns.Mail.busy() then return end
	if CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then return end
	local phase = queue.phases[1]
	if not phase then queue = nil return end
	local current = queue
	if not phase() then table.remove(current.phases, 1) end
end)

-- what the rules say about the bags ------------------------------------------
-- How many of each kind of item are in the bags, by key.
function Visit.carried()
	local carried = {}
	Items.each(ns.BAGS, function(_, _, info, count) carried[info.key] = (carried[info.key] or 0) + count end)
	return carried
end

-- Tasks for Transfer.lua: everything whose rule passes the filter, except the
-- number that the rule says to keep.
function Visit.surplus(filter)
	local tasks, known, carried, worn = {}, {}, Visit.carried(), Rules.worn()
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
			if want > 0 then table.insert(tasks, { info = info, want = want, rule = rule, allow = allow }) end
		end
	end)
	return tasks
end

-- The same for vendor and mail, which take only whole stacks: a list of
-- { bag, slot, info, count, rule }. Never leaves less than the number to keep.
function Visit.stacks(filter)
	local all, stacks, left, worn = {}, {}, Visit.carried(), Rules.worn()
	Items.each(ns.BAGS, function(bag, slot, info, count, locked)
		local _, rule, protected = Rules.find(info, bag, slot, worn)
		if rule and not protected and not locked and filter(rule, info) then
			table.insert(all, { bag = bag, slot = slot, info = info, count = count, rule = rule, order = #all })
		end
	end)
	table.sort(all, function(a, b)
		if a.count ~= b.count then return a.count > b.count end
		return a.order < b.order
	end)
	for _, stack in ipairs(all) do
		local key = stack.info.key
		if left[key] - stack.count >= (stack.rule.keep or 0) then
			left[key] = left[key] - stack.count
			table.insert(stacks, stack)
		end
	end
	return stacks
end

-- rules with "once" ----------------------------------------------------------
local PLACE = { bank = "bank", keep = "bank", guild = "guild", fetch = "guild", sell = "vendor", mail = "mail" }

local function isDone(rule)
	local function this(other) return other == rule end
	if rule.action == "keep" or rule.action == "fetch" then
		if GetItemCount(rule.conditions[1][3]) < rule.keep then return false end
		return rule.action == "fetch" or #Visit.surplus(this) == 0
	end
	-- Not started: the player does not have the item yet, so the rule waits.
	if not rule.started then return false end
	local wholeStacks = rule.action == "sell" or rule.action == "mail"
	return #(wholeStacks and Visit.stacks or Visit.surplus)(this) == 0
end

-- Removes the rules that were to be carried out once at this place and are done.
-- What could not be moved, e.g. because the bank is full, stays for the next visit.
function Visit.settle(kind)
	for i = #ns.db.rules, 1, -1 do
		local rule = ns.db.rules[i]
		if rule.once and PLACE[rule.action] == kind and isDone(rule) then
			table.remove(ns.db.rules, i)
			ns.print("Done, rule removed: %s", Rules.text(rule))
		end
	end
end
