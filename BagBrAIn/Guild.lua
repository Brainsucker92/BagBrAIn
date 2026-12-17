-- When the guild bank is opened: goes through the tabs named in the rules,
-- deposits there and fetches what is missing for rules such as "fetch 20".
--
-- The guild bank is shared and withdrawals are limited per day. So there is only
-- one move at a time, and each moves as much as possible.
local _, ns = ...
local Items, Rules, Transfer, Visit = ns.Items, ns.Rules, ns.Transfer, ns.Visit

local SLOTS = 98   -- per tab
local TABS = 6     -- at most
local SETTLE = 0.3 -- after the tab has arrived
local TIMEOUT = 5

local arrived = false
ns.on("GUILDBANKBAGSLOTS_CHANGED", function() arrived = true end)

local function bags() return Transfer.bagPlaces(ns.BAGS) end
local function isDeposit(tab) return function(rule) return rule.action == "guild" and (rule.tab or 1) == tab end end
-- A fetch rule without a tab takes from any tab.
local function isFetch(rule, tab) return rule.action == "fetch" and (rule.tab == nil or rule.tab == tab) end
local function anyTab(rule) return rule.action == "fetch" and not rule.tab end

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

-- The tasks for fetching, once the tab can be read. search collects what the whole
-- visit has found, see conclude.
local function missing(tab, search)
	local stacks, worn = {}, Rules.worn()
	for slot = 1, SLOTS do
		local link = GetGuildBankItemLink(tab, slot)
		local info = link and Items.info(link)
		if info then
			local _, count = GetGuildBankItemInfo(tab, slot)
			local _, rule = Rules.find(info, nil, nil, worn)
			table.insert(stacks, { info = info, count = count, rule = rule })
		end
	end
	local tasks = Visit.missing(stacks, function(rule) return isFetch(rule, tab) end, anyTab)
	for _, stack in ipairs(stacks) do
		if stack.rule and isFetch(stack.rule, tab) then search.found[stack.rule] = true end
	end
	for _, task in ipairs(tasks) do table.insert(search.tasks, task) end
	search.read[tab] = true
	return tasks
end

local function isEmpty(tab)
	for slot = 1, SLOTS do if GetGuildBankItemLink(tab, slot) then return false end end
	return true
end

-- Whether this tab has to be opened at all.
local function needed(tab)
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if isFetch(rule, tab) and rule.count ~= 0 then
			local first = rule.conditions[1]
			if rule.count or #rule.conditions > 1 or first[1] ~= "item" or GetItemCount(first[3]) < rule.keep then return true end
		end
	end
	return #Visit.surplus(isDeposit(tab)) > 0
end

-- A tab that has not arrived from the server looks empty, and an item put into an
-- "empty" slot could push another one out. So nothing is done before the server
-- has answered, and a tab that looks empty is asked for twice.
-- named: a rule asks for this very tab, otherwise it is only searched.
local function visitTab(tab, named, search)
	local state, asked, tries = "new", 0, 0
	local function ask()
		arrived, asked, tries = false, GetTime(), tries + 1
		QueryGuildBankTab(tab)
	end
	return function()
		if state == "new" then
			if not needed(tab) then return end
			if tab > GetNumGuildBankTabs() then
				if named then ns.print("The guild bank has no tab %d.", tab) end
				return
			end
			if not named and not select(3, GetGuildBankTabInfo(tab)) then return end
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
				search.incomplete = true
				return
			end
		elseif state == "ready" then
			state = "deposited"
			start("deposit", tab, Visit.surplus(isDeposit(tab)))
		else
			start("withdraw", tab, missing(tab, search))
			return
		end
		return true
	end
end

-- After the last tab. One-time withdrawals: what was not there is not waited for,
-- what could not be moved is. Nothing changes if not every tab could be read.
local function conclude(search)
	if search.incomplete then return end
	local left = {}
	for _, task in ipairs(search.tasks) do left[task.rule] = (left[task.rule] or 0) + task.want end
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if rule.action == "fetch" and rule.count and rule.count > 0 then
			if search.found[rule] then
				rule.count = math.min(rule.count, left[rule] or 0)
			elseif rule.once and (not rule.tab or search.read[rule.tab]) and rule.conditions[1][1] == "item" then
				local id = rule.conditions[1][3]
				ns.print("%s is not in %s", select(2, GetItemInfo(id)) or ns.Names.link(id) or id,
					rule.tab and "tab " .. rule.tab .. " of the guild bank" or "the guild bank")
			end
		end
	end
end

local function phases()
	local named, list, searching = {}, {}, false
	for _, entry in ipairs(Rules.all()) do
		local rule = entry.rule
		if anyTab(rule) then searching = true
		elseif rule.action == "guild" or rule.action == "fetch" then named[rule.tab or 1] = true end
	end
	local order = {}
	for tab = 1, TABS do if searching or named[tab] then table.insert(order, tab) end end
	for tab in pairs(named) do if tab > TABS then table.insert(order, tab) end end
	local open = GetCurrentGuildBankTab() -- searched first
	table.sort(order, function(a, b)
		if searching and (a == open) ~= (b == open) then return a == open end
		return a < b
	end)
	local search = { tasks = {}, found = {}, read = {} }
	for _, tab in ipairs(order) do table.insert(list, visitTab(tab, named[tab], search)) end
	table.insert(list, function() conclude(search) end)
	return list
end

Visit.register("guild", "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", phases,
	function() Transfer.cancel("guild", "the guild bank was closed") end)
