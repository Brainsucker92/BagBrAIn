-- Sorts the open tab of the guild bank, after asking: it is shared with the guild.
--
-- Only moves within the tab, one at a time, and the next one only after the slots
-- show the result. We expect the server not to count such moves against the daily
-- withdrawal limit; if it does, sorting stops after the first.
local _, ns = ...
local GuildSort = {}
ns.GuildSort = GuildSort
local Slots, Tabs, Layout, Turn = ns.Slots, ns.Tabs, ns.Layout, ns.Turn
local same = Layout.same

local PAUSE = 0.2  -- between looking at the tab
local REMIND = 1   -- ask for the tab again if a move does not show
local TIMEOUT = 5

local job -- { tab, lost, load, ready, move, count, progress }, see Tabs.lua for lost and load
local turn -- see Turn.lua
local frame = CreateFrame("Frame")
frame:Hide()

local function finish(text, ...)
	job = nil
	frame:Hide()
	ns.print(text, ...)
end

local function execute(move, content)
	local a, b = content[move.from.id], content[move.to.id]
	-- A stack that does not fit completely is split, so that the rest stays.
	local room = b and a.info.key == b.info.key and b.count < b.info.stack and b.info.stack - b.count
	if not Slots.move(move.from, move.to, room and a.count > room and room or nil) then return end
	move.a, move.b = a, b
	move.afterA, move.afterB = Layout.result(move, content)
	move.at, move.asked, move.remaining = GetTime(), GetTime(), Tabs.remaining(job.tab)
	job.move = move
end

local function step()
	local now, tab = GetTime(), job.tab
	if job.lost() then return finish("Sorting stopped: another tab was opened.") end

	-- Before the first move, and again if the rules have opened another tab. They do that only
	-- while no move is under way.
	if not (job.ready and Tabs.current() == tab) then
		job.progress = now
		if not Turn.mine(turn) then return end
		if not job.load or Tabs.current() ~= tab then job.load = Tabs.open(tab) end
		job.ready = job.load()
		if job.ready == false then finish("Sorting stopped: tab %d of the guild bank cannot be read.", tab) end
		return
	end

	local slots = Slots.tab(tab)
	local content, locked = Slots.content(slots)
	if not content then
		if now - job.progress > TIMEOUT then finish("Sorting stopped: the game has no data for an item yet.") end
		return
	end

	local move = job.move
	if move then
		local from, to = content[move.from.id], content[move.to.id]
		if not next(locked) and same(from, move.afterA) and same(to, move.afterB) then
			job.move, job.count, job.progress = nil, job.count + 1, now
			local left = Tabs.remaining(tab)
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
	if ns.inCombat or InCombatLockdown() or Slots.cursorBusy() then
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

local asking -- { tab, lost } while the question is open
local function start()
	local tab = asking.tab
	if job then return ns.print("Still sorting.") end
	-- if the rules have opened another tab, this one is opened again after that
	if not ns.Visit.at("guild") or asking.lost() and Tabs.current() ~= tab then
		return ns.print("Not sorted: open tab %d of the guild bank again.", tab)
	end
	job, since = { tab = tab, lost = Tabs.watch(), count = 0 }, 0
	frame:Show()
	step()
end

StaticPopupDialogs["BAGBRAIN_SORT_GUILD"] = {
	text = "%s", button1 = "Sort", button2 = "Cancel", timeout = 0, hideOnEscape = 1, whileDead = 1,
	OnAccept = start,
}

function GuildSort.ask()
	if job then return ns.print("Still sorting.") end
	local tab = Tabs.current()
	local problem = Tabs.forbids("sort", tab)
	if problem then return ns.print("Not sorted: %s.", problem) end
	asking = { tab = tab, lost = Tabs.watch() }
	StaticPopup_Show("BAGBRAIN_SORT_GUILD",
		("Sort tab %d of the guild bank? It is shared with your guild, and this cannot be undone."):format(tab))
end

function GuildSort.active() return job ~= nil end

turn = Turn.join({
	sorting = true, active = GuildSort.active,
	holds = function() return job ~= nil and job.move ~= nil end,
	stop = function() finish("Sorting stopped.") end,
	left = function(kind, reason)
		if kind ~= "guild" then return end
		StaticPopup_Hide("BAGBRAIN_SORT_GUILD")
		if job then finish("Sorting stopped: %s.", reason) end
	end,
	over = function() return "the guild bank tab is sorted" end,
})
