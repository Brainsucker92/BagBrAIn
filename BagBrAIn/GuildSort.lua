-- Sorts the open tab of the guild bank, after asking: it is shared with the guild.
--
-- Only moves within the tab, one at a time, and the next one only after the slots
-- show the result. We expect the server not to count such moves against the daily
-- withdrawal limit; if it does, sorting stops after the first.
local _, ns = ...
local GuildSort = {}
ns.GuildSort = GuildSort
local Items, Layout, Turn = ns.Items, ns.Layout, ns.Turn
local same = Layout.same

local SLOTS = 98
local SETTLE = 0.3 -- after the tab has arrived
local PAUSE = 0.2  -- between looking at the tab
local REMIND = 1   -- ask for the tab again if a move does not show
local TIMEOUT = 5

local job, arrived = nil, false
local turn -- see Turn.lua
local frame = CreateFrame("Frame")
frame:Hide()

local function finish(text, ...)
	job = nil
	frame:Hide()
	ns.print(text, ...)
end

-- Returns why this tab cannot be sorted, or nil.
local function forbidden(tab)
	local _, _, viewable, canDeposit, limit = GetGuildBankTabInfo(tab)
	if not viewable or not canDeposit or limit == 0 then
		return "you may not both deposit and withdraw in tab " .. tab
	end
end

local function remaining(tab) return select(6, GetGuildBankTabInfo(tab)) end

-- Returns slots and contents, or nil while the client lacks data about an item.
local function scan(tab)
	local slots, content, locked = {}, {}, false
	for slot = 1, SLOTS do
		slots[slot] = { id = slot, bag = tab, slot = slot, family = 0 }
		local link = GetGuildBankItemLink(tab, slot)
		if link then
			local info = Items.info(link)
			if not info then return end
			local _, count, isLocked = GetGuildBankItemInfo(tab, slot)
			content[slot] = { info = info, count = count }
			locked = locked or isLocked and true
		end
	end
	return slots, content, locked
end

local function execute(move, content)
	local tab, from, to = job.tab, move.from.slot, move.to.slot
	local a, b = content[from], content[to]
	ns.acting = true
	-- A stack that does not fit completely is split, so that the rest stays.
	if b and a.info.key == b.info.key and b.count < b.info.stack and a.count > b.info.stack - b.count then
		SplitGuildBankItem(tab, from, b.info.stack - b.count)
	else
		PickupGuildBankItem(tab, from)
	end
	local started = GetCursorInfo() ~= nil
	if started then
		PickupGuildBankItem(tab, to)
		if GetCursorInfo() then
			ClearCursor()
			started = false
		end
	end
	ns.acting = false
	if not started then return end
	move.a, move.b = a, b
	move.afterA, move.afterB = Layout.result(move, content)
	move.at, move.asked, move.remaining = GetTime(), GetTime(), remaining(tab)
	job.move = move
end

local function step()
	local now, tab = GetTime(), job.tab
	if GetCurrentGuildBankTab() ~= tab then return finish("Sorting stopped: another tab was opened.") end

	if not job.ready then
		if arrived and now - job.asked >= SETTLE then
			job.ready, job.progress = true, now
		elseif now - job.asked > TIMEOUT then
			finish("Sorting stopped: tab %d of the guild bank cannot be read.", tab)
		end
		return
	end

	local slots, content, locked = scan(tab)
	if not slots then
		if now - job.progress > TIMEOUT then finish("Sorting stopped: the game has no data for an item yet.") end
		return
	end

	local move = job.move
	if move then
		local from, to = content[move.from.id], content[move.to.id]
		if not locked and same(from, move.afterA) and same(to, move.afterB) then
			job.move, job.count, job.progress = nil, job.count + 1, now
			local left = remaining(tab)
			if left >= 0 and left < move.remaining then
				return finish("Sorting stopped: this server counts the moves against your daily withdrawals.")
			end
		elseif now - move.at > TIMEOUT then
			if same(from, move.a) and same(to, move.b) then
				return finish("Sorting stopped: %s cannot be moved.", move.a.info.link)
			end
			job.move = nil -- someone else changed these slots: plan again
		else
			if now - move.asked >= REMIND then
				move.asked = now
				QueryGuildBankTab(tab)
			end
			return
		end
	end

	if not Turn.mine(turn) then
		job.progress = now
		return
	end
	local moves, open = Layout.moves(slots, content, Layout.goal(slots, content), {})
	if not open then
		if job.count == 0 then return finish("Tab %d is already sorted, nothing left to do.", tab) end
		return finish("Tab %d of the guild bank sorted (%d moves).", tab, job.count)
	end

	-- as for the bags: never act while the player is busy
	if ns.inCombat or InCombatLockdown() or CursorHasItem() or GetCursorInfo() or SpellIsTargeting() then
		job.progress = now
		return
	end
	if moves[1] then execute(moves[1], content) end
	if now - job.progress > TIMEOUT * 2 then finish("Sorting stopped: nothing can be moved.") end
end

local since = 0
frame:SetScript("OnUpdate", function(_, elapsed)
	since = since + elapsed
	if job and since >= PAUSE then
		since = 0
		step()
	end
end)

ns.on("GUILDBANKBAGSLOTS_CHANGED", function() arrived = true end)
ns.on("GUILDBANKFRAME_CLOSED", function()
	StaticPopup_Hide("BAGBRAIN_SORT_GUILD")
	if job then finish("Sorting stopped: the guild bank was closed.") end
end)

local function start(tab)
	if job then return ns.print("Still sorting.") end
	if not ns.guildOpen or GetCurrentGuildBankTab() ~= tab then
		return ns.print("Not sorted: open tab %d of the guild bank again.", tab)
	end
	job, arrived, since = { tab = tab, asked = GetTime(), count = 0 }, false, 0
	QueryGuildBankTab(tab)
	frame:Show()
end

local asking -- the tab in the question
StaticPopupDialogs["BAGBRAIN_SORT_GUILD"] = {
	text = "%s", button1 = "Sort", button2 = "Cancel", timeout = 0, hideOnEscape = 1, whileDead = 1,
	OnAccept = function() start(asking) end,
}

function GuildSort.ask()
	if job then return ns.print("Still sorting.") end
	local tab = GetCurrentGuildBankTab()
	local problem = forbidden(tab)
	if problem then return ns.print("Not sorted: %s.", problem) end
	asking = tab
	StaticPopup_Show("BAGBRAIN_SORT_GUILD",
		("Sort tab %d of the guild bank? It is shared with your guild, and this cannot be undone."):format(tab))
end

function GuildSort.active() return job ~= nil end

turn = Turn.join({
	sorting = true, active = GuildSort.active,
	holds = function() return job ~= nil and job.move ~= nil end,
	stop = function() finish("Sorting stopped.") end,
	over = function() return "the guild bank tab is sorted" end,
})
