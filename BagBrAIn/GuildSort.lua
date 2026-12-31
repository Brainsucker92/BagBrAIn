-- Sorts or stacks the open tab of the guild bank, after asking: it is shared with the guild.
-- How is in Sort.lua, here is what is special about a tab.
--
-- Only moves within the tab, one at a time, and the next one only after the slots
-- show the result. We expect the server not to count such moves against the daily
-- withdrawal limit; if it does, sorting stops after the first.
local _, ns = ...
local GuildSort = {}
ns.GuildSort = GuildSort
local Slots, Tabs, Sort = ns.Slots, ns.Tabs, ns.Sort

local REMIND = 1  -- ask for the tab again if a move does not show
local TIMEOUT = 5
local POPUP = "BAGBRAIN_SORT_GUILD"

-- job: { tab, lost, stacking }, and load and loaded; for lost and load see Tabs.lua
local tab = Sort.join({
	slots = function(job) return Slots.tab(job.tab) end,
	name = function(job) return ("Tab %d of the guild bank"):format(job.tab) end,
	over = function(job) return "the guild bank tab is " .. Sort.words(job).done end,
	at = function() return "guild" end,
	left = function(kind) if kind == "guild" then StaticPopup_Hide(POPUP) end end,
	limit = 1, tick = 0.2, unknown = TIMEOUT, strict = true, splits = true,

	-- Opens the tab before the first move, and again if the rules have opened another one.
	-- They do that only while no move is under way.
	ready = function(job, mine)
		if job.lost() then return false, "another tab was opened" end
		if job.loaded and Tabs.current() == job.tab then return true end
		if not mine then return end
		if not job.load or Tabs.current() ~= job.tab then job.load = Tabs.open(job.tab) end
		job.loaded = job.load()
		if job.loaded == false then return false, ("tab %d of the guild bank cannot be read"):format(job.tab) end
	end,

	overdue = function(move, now) return now - move.at > TIMEOUT end,
	sent = function(job, move) move.asked, move.remaining = move.at, Tabs.remaining(job.tab) end,
	waiting = function(job, move, now)
		if now - move.asked < REMIND then return end
		move.asked = now
		QueryGuildBankTab(job.tab)
	end,
	answered = function(job, move)
		local left = Tabs.remaining(job.tab)
		if left >= 0 and left < move.remaining then return "this server counts the moves against your daily withdrawals" end
	end,
})

local asking -- { tab, lost, stacking } while the question is open
StaticPopupDialogs[POPUP] = {
	text = "%s", button1 = "Sort", button2 = "Cancel", timeout = 0, hideOnEscape = 1, whileDead = 1,
	OnAccept = function()
		-- if the rules have opened another tab, this one is opened again after that
		if not ns.Visit.at("guild") or asking.lost() and Tabs.current() ~= asking.tab then
			return ns.print("Not %s: open tab %d of the guild bank again.", Sort.words(asking).done, asking.tab)
		end
		tab.start({ tab = asking.tab, lost = Tabs.watch(), stacking = asking.stacking })
	end,
}

-- stacking: only merge the stacks
function GuildSort.ask(stacking)
	if tab.active() then return tab.start() end -- says so
	local open = Tabs.current()
	local problem = Tabs.forbids("sort", open)
	local wanted = { tab = open, lost = Tabs.watch(), stacking = stacking }
	if problem then return ns.print("Not %s: %s.", Sort.words(wanted).done, problem) end
	asking = wanted
	local verb = stacking and "Stack" or "Sort"
	StaticPopupDialogs[POPUP].button1 = verb
	StaticPopup_Show(POPUP, ("%s tab %d of the guild bank? It is shared with your guild, and this cannot be undone."):format(verb, open))
end

GuildSort.active = tab.active
