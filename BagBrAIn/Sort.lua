-- Carries out the plan of Layout.lua, as the server answers.
local _, ns = ...
local Sort = {}
ns.Sort = Sort
local Items, Layout, Turn = ns.Items, ns.Layout, ns.Turn
local same = Layout.same

local FALLBACK = 0.5 -- look again after this time even without an event
local GRACE = 0.5    -- an unlocked slot may be updated a little later
local STUCK = 10     -- give up after this time without any progress
-- Moves under way at the same time. Every move causes about six events, and every
-- addon that watches the bags works on each of them. The answers to many moves
-- arrive in the same frame, so a high limit can freeze the game.
local LIMIT = 4

-- job.pending: moves the server has not answered yet, each with the contents of
-- both slots before (a, b) and after (afterA, afterB) the move.
local job, dirty, wait = nil, false, 0
local turn -- see Turn.lua
local frame = CreateFrame("Frame")
frame:Hide()

local function finish(text, ...)
	job = nil
	frame:Hide()
	ns.print(text, ...)
end

local function scan(bags)
	local slots, content, locked = {}, {}, {}
	for _, bag in ipairs(bags) do
		local _, family = GetContainerNumFreeSlots(bag)
		for slot = 1, GetContainerNumSlots(bag) or 0 do
			local id = (bag + 2) * 100 + slot
			table.insert(slots, { id = id, bag = bag, slot = slot, family = family or 0 })
			local info, count, isLocked, link = Items.read(bag, slot)
			if info == false then return nil, link end
			if info then content[id] = { info = info, count = count } end
			locked[id] = isLocked or nil
		end
	end
	return slots, content, locked
end

-- Removes answered moves from the list. For the others, content is changed to
-- what it will be: the two slots of a move need not be updated at the same time,
-- and planning with one half of a swap would see an item twice or not at all.
local function settle(content, locked)
	local now, pending, busy = GetTime(), {}, {}
	for id in pairs(locked) do busy[id] = true end
	for _, move in ipairs(job.pending) do
		local from, to = move.from.id, move.to.id
		local a, b = content[from], content[to]
		local open = true
		if not locked[from] and not locked[to] then
			move.unlocked = move.unlocked or now
			if same(a, move.afterA) and same(b, move.afterB) then
				open, job.progress, job.count = false, now, job.count + 1
			elseif now - move.unlocked >= GRACE then
				open = false
				if same(a, move.a) and same(b, move.b) then
					job.rejected = move.a.info.link
				else -- something else happened to these slots, e.g. loot
					job.progress = now
				end
			end
		else
			move.unlocked = nil
		end
		if open then
			table.insert(pending, move)
			busy[from], busy[to] = true, true
		end
	end
	for _, move in ipairs(pending) do
		content[move.from.id], content[move.to.id] = move.afterA, move.afterB
	end
	job.pending = pending
	return busy
end

local function execute(move, content)
	ns.acting = true
	PickupContainerItem(move.from.bag, move.from.slot)
	local started = CursorHasItem()
	if started then
		PickupContainerItem(move.to.bag, move.to.slot)
		if CursorHasItem() then
			ClearCursor()
			started = false
		end
	end
	ns.acting = false
	if started then
		move.a, move.b = content[move.from.id], content[move.to.id]
		move.afterA, move.afterB = Layout.result(move, content)
		table.insert(job.pending, move)
	end
end

local function step()
	local now = GetTime()
	-- Rules are changing the bags: look again when they are done.
	local mine = Turn.mine(turn)
	if #job.pending == 0 and not mine then
		job.progress = now
		return
	end
	local slots, content, locked = scan(job.bags)
	if not slots then
		if now - job.progress > STUCK then finish("Sorting stopped: the game has no data for %s yet.", content) end
		return
	end
	local busy = settle(content, locked)
	if #job.pending == 0 and not mine then return end
	local goal = Layout.goal(slots, content)
	local moves, open = Layout.moves(slots, content, goal, busy)

	if not open and #job.pending == 0 then
		local name = job.bank and "Bank" or "Bags"
		if job.count == 0 then return finish("%s already sorted, nothing left to do.", name) end
		return finish("%s sorted (%d moves).", name, job.count)
	end

	-- Waiting for the player is not being stuck. An item or spell on the cursor
	-- would be used on the slot we click, so never act while there is one.
	local combat = ns.inCombat or InCombatLockdown()
	if combat or CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then
		if combat and not job.paused then
			job.paused = true
			ns.print("Sorting pauses until the fight is over.")
		end
		if #job.pending == 0 then job.progress = now end
		return
	end
	job.paused = nil

	if now - job.progress > STUCK then
		local move = job.pending[1]
		local blocked = Layout.moves(slots, content, goal, {})[1]
		local link = move and move.a.info.link or job.rejected or blocked and content[blocked.from.id].info.link
		return finish("Sorting stopped: %s cannot be moved.", link or "an item")
	end
	if not mine then return end -- only the moves under way are finished
	for _, move in ipairs(moves) do
		if #job.pending >= LIMIT then break end
		execute(move, content)
	end
end

frame:SetScript("OnUpdate", function(_, elapsed)
	wait = wait + elapsed
	if dirty or wait >= FALLBACK then
		wait = 0
		step()
		dirty = false -- also drops the events our own moves have just caused
	end
end)

local function changed() dirty = true end
for _, event in ipairs({ "ITEM_LOCK_CHANGED", "BAG_UPDATE", "PLAYERBANKSLOTS_CHANGED", "PLAYER_REGEN_ENABLED" }) do
	ns.on(event, changed)
end
ns.on("BANKFRAME_CLOSED", function()
	if job and job.bank then finish("Sorting stopped: the bank was closed.") end
end)

-- Sorts the bank or the open guild bank tab while one of them is open, otherwise the bags.
function Sort.start()
	if ns.guildOpen then return ns.GuildSort.ask() end
	if job then return ns.print("Still sorting.") end
	job = { bank = ns.bankOpen, bags = ns.bankOpen and ns.BANK or ns.BAGS, pending = {}, progress = GetTime(), count = 0 }
	dirty, wait = false, 0
	frame:Show()
	step()
end

function Sort.active() return job ~= nil end

turn = Turn.join({
	sorting = true, active = Sort.active,
	holds = function() return job ~= nil and #job.pending > 0 end,
	stop = function() finish("Sorting stopped.") end,
	over = function() return job.bank and "the bank is sorted" or "the bags are sorted" end,
})
