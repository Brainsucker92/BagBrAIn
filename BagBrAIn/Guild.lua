-- When the guild bank is opened: goes through the tabs named in the rules,
-- deposits there and fetches what is missing for rules such as "fetch 20".
--
-- The guild bank is shared and withdrawals are limited per day. So there is only
-- one move at a time, and each moves as much as possible.
local _, ns = ...
local Items, Rules, Transfer, Visit = ns.Items, ns.Rules, ns.Transfer, ns.Visit

local SLOTS = 98   -- per tab
local SETTLE = 0.3 -- after the tab has arrived
local TIMEOUT = 5

local arrived = false
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() arrived = true end)

local function bags() return Transfer.bagPlaces(ns.BAGS) end
local function isDeposit(tab) return function(rule) return rule.action == "guild" and (rule.tab or 1) == tab end end
local function isFetch(rule, tab) return rule.action == "fetch" and (rule.tab or 1) == tab end

-- Returns why this tab does not allow it, or nil.
local function forbidden(verb, tab)
	if GetCurrentGuildBankTab() ~= tab then return "another tab was opened" end
	local _, _, viewable, canDeposit, limit, remaining = GetGuildBankTabInfo(tab)
	if not viewable then return "you cannot see tab " .. tab end
	if verb == "deposit" then
		return not canDeposit and "you may not deposit in tab " .. tab or nil
	end
	-- remaining is negative if there is no limit
	if limit == 0 or remaining == 0 then return "you may not withdraw anything more from tab " .. tab .. " today" end
end

local function start(verb, tab, tasks)
	if #tasks == 0 then return end
	local function slots()
		local places = {}
		for slot = 1, SLOTS do places[slot] = { tab = tab, slot = slot, family = 0 } end
		return places
	end
	local deposit = verb == "deposit"
	Transfer.start({
		verb = verb, kind = "guild", where = "tab " .. tab, limit = 1, fill = false, tasks = tasks,
		from = deposit and bags or slots, to = deposit and slots or bags,
		forbidden = function() return forbidden(verb, tab) end,
		remind = function() QueryGuildBankTab(tab) end,
	})
end

-- The tasks for fetching, once the tab can be read.
local function missing(tab)
	local tasks, known, carried, worn = {}, {}, Visit.carried(), Rules.worn()
	for slot = 1, SLOTS do
		local link = GetGuildBankItemLink(tab, slot)
		local info = link and Items.info(link)
		if info and not known[info.key] then
			known[info.key] = true
			local _, rule = Rules.find(info, nil, nil, worn)
			local n = rule and isFetch(rule, tab) and rule.keep - (carried[info.key] or 0) or 0
			if n > 0 then table.insert(tasks, { info = info, want = n, rule = rule }) end
		end
	end
	return tasks
end

local function isEmpty(tab)
	for slot = 1, SLOTS do if GetGuildBankItemLink(tab, slot) then return false end end
	return true
end

-- Whether this tab has to be opened at all.
local function needed(tab)
	for _, rule in ipairs(ns.db.rules) do
		if isFetch(rule, tab) then
			local first = rule.conditions[1]
			if #rule.conditions > 1 or first[1] ~= "item" or GetItemCount(first[3]) < rule.keep then return true end
		end
	end
	return #Visit.surplus(isDeposit(tab)) > 0
end

-- A tab that has not arrived from the server looks empty, and an item put into an
-- "empty" slot could push another one out. So nothing is done before the server
-- has answered, and a tab that looks empty is asked for twice.
local function visitTab(tab)
	local state, asked, tries = "new", 0, 0
	local function ask()
		arrived, asked, tries = false, GetTime(), tries + 1
		QueryGuildBankTab(tab)
	end
	return function()
		if state == "new" then
			if not needed(tab) then return end
			if tab > GetNumGuildBankTabs() then ns.print("The guild bank has no tab %d.", tab) return end
			if GetCurrentGuildBankTab() ~= tab then SetCurrentGuildBankTab(tab) end
			ask()
			state = "asked"
		elseif GetCurrentGuildBankTab() ~= tab then
			if state == "asked" then ns.print("Stopped: another tab was opened") end
			Visit.stop()
			return
		elseif state == "asked" then
			if arrived and GetTime() - asked >= SETTLE then
				if isEmpty(tab) and tries < 2 then ask() else state = "ready" end
			elseif GetTime() - asked > TIMEOUT then
				ns.print("Nothing moved: tab %d of the guild bank cannot be read.", tab)
				return
			end
		elseif state == "ready" then
			state = "deposited"
			start("deposit", tab, Visit.surplus(isDeposit(tab)))
		else
			start("withdraw", tab, missing(tab))
			return
		end
		return true
	end
end

local function phases()
	local tabs, list = {}, {}
	for _, rule in ipairs(ns.db.rules) do
		if rule.action == "guild" or rule.action == "fetch" then tabs[rule.tab or 1] = true end
	end
	local order = {}
	for tab in pairs(tabs) do table.insert(order, tab) end
	table.sort(order)
	for _, tab in ipairs(order) do table.insert(list, visitTab(tab)) end
	return list
end

Visit.register("guild", "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", phases,
	function() Transfer.cancel("guild", "the guild bank was closed") end)
